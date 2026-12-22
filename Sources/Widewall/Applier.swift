import AppKit
import WidewallCore

enum ApplyError: LocalizedError {
    case nothingToSet(String)
    var errorDescription: String? {
        switch self { case .nothingToSet(let n): "\(n) can’t be set: the file is missing or unreadable." }
    }
}

/// Puts a wallpaper on the real displays, and puts it back after a Space change, sleep, a display change or a new appearance.
@MainActor
final class Applier {
    let renders: URL
    private let settings: () -> Settings
    private let screens: () -> [ScreenSpec]
    /// What really stands there (not what is still on its way).
    var current: Wallpaper? { gate.shown }
    /// What belongs on each display, and the circumstances it was made for.
    private(set) var shown: [String: URL] = [:] { didSet { onShown?(shown) } }
    private var shownFingerprint = ""
    private var gate = ApplyGate<Wallpaper>()
    private var observers: [NSObjectProtocol] = []
    /// When each display last got a picture from us. After a restart the names of the renders tell, and for a file that was set as it is, the settings.
    private lazy var setAt = setTimes(renders: (try? FileManager.default.contentsOfDirectory(atPath: renders.path)) ?? [])
        .merging(UserDefaults.standard.dictionary(forKey: "setAt") as? [String: Date] ?? [:]) { max($0, $1) }
    private var storeWatch: (any DispatchSourceFileSystemObject)?
    /// A sandbox run (--data) renders everything but never touches the real desktop.
    var dryRun = false
    private let sweep = Sweep()
    private let live = LiveWall()
    /// The moment the new wallpaper starts to appear, for the streak on the stage in the window.
    var onAppear: (() -> Void)?
    /// Another file stands on a display.
    var onShown: (([String: URL]) -> Void)?
    /// Displays came or went. The model answers with `reapply()` or another wallpaper.
    var onScreens: (() -> Void)?
    /// Something else was chosen outside Widewall.
    var onLetGo: (() -> Void)?

    init(renders: URL, settings: @escaping () -> Settings, screens: @escaping () -> [ScreenSpec]) {
        self.renders = renders; self.settings = settings; self.screens = screens
    }

    private func setDesktop(_ url: URL, for screen: NSScreen) throws {
        guard !dryRun else { return }
        try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: true,
        ])
    }

    private func fingerprint(_ layout: CanvasLayout, dark: Bool) -> String {
        layout.screens.map { "\($0.id)\(layout.rects[$0.id] ?? .zero)" }.joined(separator: "|") + "|dark\(dark)"
    }

    /// Returns false when a newer request overtook this one: then it is not on the displays.
    /// `sweeping`: a streak of light carries the new wallpaper across all displays.
    @discardableResult
    func apply(_ w: Wallpaper, sweeping: Bool = false) async throws -> Bool {
        let gen = gate.begin(w)
        defer { if gate.takePostponed() { reapply() } }
        do {
            return try await perform(w, gen, sweeping: sweeping && !dryRun && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        } catch {
            gate.failed(gen)
            guard gate.isLatest(gen) else { return false }
            sweep.clear()
            throw error
        }
    }

    private func perform(_ w: Wallpaper, _ gen: Int, sweeping: Bool) async throws -> Bool {
        let layout = desk(screens(), settings())
        // Every display is off or gone: it comes on as soon as one is back.
        guard !layout.screens.isEmpty else { live.stop(); shown = [:]; gate.finished(gen, w); return true }
        let dark = Appearance.isDark
        let paths = Set(Array(w.files.values) + Array(w.darkFiles?.values ?? [:].values))
        let renders = self.renders

        let actions: [String: ScreenAction] = await Task.detached(priority: .userInitiated) {
            var sizes: [String: CGSize] = [:]
            for p in paths { if let size = try? Renderer.imageSize(URL(fileURLWithPath: p)) { sizes[p] = size } }
            return plan(w, layout: layout, imageSizes: sizes, isDark: dark)
        }.value
        guard !actions.isEmpty else { throw ApplyError.nothingToSet(w.name) }

        let stamp = gate.stamp(now: Int(Date().timeIntervalSince1970 * 1000))
        let urls: [String: URL] = try await withThrowingTaskGroup(of: (String, URL).self) { group in
            for (id, action) in actions {
                group.addTask(priority: .userInitiated) {
                    switch action {
                    case .direct(let path):
                        return (id, URL(fileURLWithPath: path))
                    case .render(let source, let crop, let outputPx):
                        try FileManager.default.createDirectory(at: renders, withIntermediateDirectories: true)
                        let out = renders.appendingPathComponent(renderName(id, stamp))
                        try Renderer.render(source: URL(fileURLWithPath: source), crop: crop, outputPx: outputPx, to: out)
                        return (id, out)
                    }
                }
            }
            var r: [String: URL] = [:]
            for try await (id, url) in group { r[id] = url }
            return r
        }
        // A newer request started in the meantime: that one wins.
        guard gate.isLatest(gen) else { discard(urls); return false }

        if sweeping {
            await sweep.run(urls, layout: layout) { onAppear?() }
            guard gate.isLatest(gen) else { discard(urls); return false }
        } else {
            sweep.clear(); onAppear?()
        }
        live.stop()
        try put(urls)
        if !dryRun { live.play(actions) }
        gate.finished(gen, w)
        shown = urls
        shownFingerprint = fingerprint(layout, dark: w.darkFiles != nil && dark)
        cleanup(keeping: urls)
        // macOS needs 0.2 to 0.5 s to show the new picture; until then the sweep keeps standing in front of it.
        if sweeping {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                if let self, gate.isLatest(gen) { sweep.clear() }
            }
        }
        return true
    }

    private func put(_ urls: [String: URL]) throws {
        defer { if !dryRun { UserDefaults.standard.set(setAt, forKey: "setAt") } }
        for (screen, id) in ScreenReader.identities() { if let url = urls[id] { setAt[id] = Date(); try setDesktop(url, for: screen) } }
    }

    /// A wallpaper chosen in System Settings or by another app after ours always wins:
    /// Widewall takes its hands off, also from the other displays, until it sets a wallpaper again. Returns true when that happened.
    /// `before`: what stood there before a restart, when `shown` is still empty.
    func letGo(_ before: Wallpaper? = nil) -> Bool {
        guard !dryRun, !gate.isBusy, let data = try? Data(contentsOf: SaverStore.storeURL) else { return false }
        let ours = Set(shown.values.map(\.path) + (before.map { Array($0.files.values) + Array(($0.darkFiles ?? [:]).values) } ?? []))
        guard ScreenReader.identities().contains(where: { screen, id in
            guard let since = setAt[id], let display = ScreenReader.uuid(of: screen) else { return false }
            return overruled(DesktopStore.latest(for: display, in: data), since: since) { ours.contains($0) || isOwnRender($0) }
        }) else { return false }
        live.stop()
        gate.letGo()
        shown = [:]; setAt = [:]
        UserDefaults.standard.removeObject(forKey: "setAt")
        onLetGo?()
        return true
    }

    /// A request that was overtaken only clears its own renders. Deleting everything that is not shown
    /// would throw away the fresh renders of the newer request before it can set them.
    private func discard(_ urls: [String: URL]) {
        let showing = Set(shown.values)
        for u in urls.values where u.deletingLastPathComponent().standardizedFileURL == renders.standardizedFileURL && !showing.contains(u) {
            try? FileManager.default.removeItem(at: u)
        }
    }

    /// Deletes old renders: per display only what stands there now stays.
    private func cleanup(keeping urls: [String: URL]) {
        let keep = Set(shown.values.map(\.lastPathComponent)).union(urls.values.map(\.lastPathComponent))
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: renders.path) else { return }
        for n in names where n.hasSuffix(".png") || n.hasSuffix(".tmp") {
            if !keep.contains(n) { try? FileManager.default.removeItem(at: renders.appendingPathComponent(n)) }
        }
    }

    /// Puts the current wallpaper back. Cheap when only the Space changed; renders again when displays or appearance changed.
    func reapply() {
        // What was asked for, and only after it is through: otherwise a display change turns a rotation one step back.
        guard let w = gate.requested, !gate.postpone(), !letGo() else { return }
        let layout = desk(screens(), settings())
        let changed = fingerprint(layout, dark: w.darkFiles != nil && Appearance.isDark) != shownFingerprint || w.id != gate.shown?.id
            || shown.values.contains { !FileManager.default.fileExists(atPath: $0.path) } || layout.screens.contains { shown[$0.id] == nil }
        if changed {
            Task { try? await apply(w) }
        } else {
            // Always set again: desktopImageURL(for:) returns an outdated value within this process.
            try? put(shown)
        }
    }

    /// Listens to everything that can make macOS lose the picture.
    func startObserving() {
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reapply() }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onScreens?() }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reapply() }
        })
        // macOS writes every choice down in this folder. Seen right away, so a moving wallpaper never stands in front of another one.
        let folder = dryRun ? -1 : open(SaverStore.storeURL.deletingLastPathComponent().path, O_EVTONLY)
        guard folder >= 0 else { return }
        let watch = DispatchSource.makeFileSystemObjectSource(fileDescriptor: folder, eventMask: .write, queue: .main)
        watch.setEventHandler { [weak self] in MainActor.assumeIsolated { _ = self?.letGo() } }
        watch.resume()
        storeWatch = watch
    }
}
