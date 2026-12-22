import AppKit
import Observation
import ServiceManagement
import SwiftUI
import WidewallCore
import struct WidewallCore.Settings

/// A short message at the bottom of the window.
struct Toast: Identifiable {
    let id = UUID()
    var text: String
    var isProblem = false
    var undo: (() -> Void)?
}

/// The state of the app: library, rotations, settings, the desk and what stands on it.
@Observable @MainActor
final class AppModel {
    private(set) var paths: AppPaths
    var library: [Wallpaper]
    var rotations: [Rotation]
    var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            try? settingsStore.save(settings)
            // Only what changes the picture on the desk puts it there again.
            if desk(screens, settings) != desk(screens, oldValue) { applier.reapply() }
            if settings.wallpaperFolder != oldValue.wallpaperFolder { folderChanged() }
            if settings.lightRotation != oldValue.lightRotation || settings.darkRotation != oldValue.darkRotation
                || settings.paused != oldValue.paused { engine.schedule() }
            if settings.hotkeys != oldValue.hotkeys { registerHotkeys() }
        }
    }
    /// What belongs on the desk (also kept in current.json, so it comes back after a restart).
    var current: Wallpaper?
    /// The last wallpapers, newest at the end (for "previous").
    var history = History()
    /// The connected displays.
    var screens: [ScreenSpec] = []
    /// Per display the file that stands there now.
    var shown: [String: URL] = [:]
    var toast: Toast?
    /// The open part of the window.
    var tab = MainTab.desk
    /// The last thing that went wrong. Shows up in the window and in the menu bar.
    var lastError: String? { didSet { if let lastError { toast = Toast(text: lastError, isProblem: true) } } }

    /// Apple's own wallpapers from /System/Library/Desktop Pictures.
    var appleItems: [AppleItem] = []
    var isScanning = false
    /// Pixel sizes of the pictures in the library, by path.
    private(set) var sizes: [String: CGSize] = [:]
    /// Someone who never used Widewall or SpreadPaper: decided at launch, before the first start sets any flag.
    var needsOnboarding = false

    @ObservationIgnored let applier: Applier
    @ObservationIgnored lazy var engine = RotationEngine(model: self)
    @ObservationIgnored lazy var stage = Stage(model: self)
    @ObservationIgnored lazy var thumbs = ThumbStore(dir: paths.thumbs)
    /// Discover keeps its results when you switch to another tab.
    @ObservationIgnored lazy var discover = DiscoverStore(model: self)
    let otherApps = OtherApps()
    @ObservationIgnored private let libraryStore: JSONStore<[Wallpaper]>
    @ObservationIgnored private let rotationStore: JSONStore<[Rotation]>
    @ObservationIgnored private let settingsStore: JSONStore<Settings>
    @ObservationIgnored private let currentStore: JSONStore<Wallpaper?>
    @ObservationIgnored private var settling: Task<Void, Never>?
    /// The displays that last stood still, to tell another desk from displays that wake up one by one.
    @ObservationIgnored private var settled: [String] = []
    /// When the wallpaper last changed before this start.
    @ObservationIgnored private(set) var currentSince: Date?

    /// A sandbox model (--data) reads and writes only its own folder and never changes the desktop, the login items or the screen saver.
    @ObservationIgnored let isSandbox: Bool

    init(paths base: AppPaths = .live, sandbox: Bool = false) {
        isSandbox = sandbox
        settingsStore = JSONStore(url: base.settings, empty: Settings())
        let s = settingsStore.load()
        var paths = base
        if let folder = s.wallpaperFolder { paths.wallpapers = URL(fileURLWithPath: folder, isDirectory: true) }
        self.paths = paths
        libraryStore = JSONStore(url: paths.library, empty: [])
        rotationStore = JSONStore(url: paths.rotations, empty: [])
        currentStore = JSONStore(url: paths.current, empty: nil)
        library = libraryStore.load()
        rotations = rotationStore.load()
        settings = s
        current = currentStore.load()
        var holder: AppModel?
        applier = Applier(renders: paths.renders, settings: { holder?.settings ?? s }, screens: { holder?.readScreens() ?? [] })
        holder = self
        applier.dryRun = sandbox
        // What is on the desk is a copy: its name follows the library.
        if let w = library.first(where: { $0.id == current?.id }) { current?.name = w.name }
        currentSince = (try? FileManager.default.attributesOfItem(atPath: paths.current.path))?[.modificationDate] as? Date
        let d = UserDefaults.standard
        needsOnboarding = CommandLine.arguments.contains("--onboarding")
            || (!sandbox && !d.bool(forKey: "didFinishOnboarding") && !d.bool(forKey: "didImportSpreadPaper") && library.isEmpty && current == nil)
    }

    func start() {
        screens = readScreens()
        rememberDesk()
        settled = screens.map(\.name).sorted()
        applier.onScreens = { [weak self] in self?.screensChanged() }
        applier.onShown = { [weak self] in self?.shown = $0 }
        applier.onAppear = { [weak self] in self?.stage.sets += 1 }
        applier.onLetGo = { [weak self] in self?.letGo() }
        applier.startObserving()
        let before = current
        if let c = before, !applier.letGo(c) { history.push(c.id); stage.show(c); Task { await setNow(c, remember: false, sweeping: false) } } else { stage.showMacWallpaper(after: before) }
        engine.start()
        otherApps.start()
        if !isSandbox { registerHotkeys() }
        Task { if !isSandbox { await importSpreadPaperOnce() }; await rescan() }
        Task.detached(priority: .utility) {
            let items = AppleCatalog.list()
            await MainActor.run { self.appleItems = items }
        }
        if !isSandbox {
            // A new version of the app: update the screen saver right away.
            if settings.screensaver.enabled { try? SaverInstaller.install(); SaverInstaller.migrateFromFormerNames() }
            if Legacy.takeLoginItem() { try? SMAppService.mainApp.register() }
        }
        // Only looked at in Discover: keep at most 500 MB, the oldest go first.
        let previews = paths.previews
        Task.detached(priority: .background) { pruneCache(previews, keepBytes: 500_000_000) }
    }

    func say(_ text: String, undo: (() -> Void)? = nil) { toast = Toast(text: text, undo: undo) }

    // MARK: - Setting

    func set(_ w: Wallpaper) { Task { await setNow(w) } }

    /// True when it stands on the desk.
    @discardableResult
    func setNow(_ w: Wallpaper, remember: Bool = true, sweeping: Bool = true) async -> Bool {
        do {
            // Overtaken by a newer request: that one updates the state, not this one.
            guard try await applier.apply(w, sweeping: sweeping) else { return false }
            let before = current
            current = w
            lastError = nil
            if remember { history.push(w.id) }
            // Only a change: the date of this file tells since when it stands there.
            if w != before { try? currentStore.save(w) }
            if let s = setup, s.wallpaper != w.id { changeSetup(s.id) { $0.wallpaper = w.id } }
            // The stage follows, unless something else is being looked at.
            if stage.wallpaper == nil || stage.wallpaper?.id == before?.id || stage.wallpaper?.id == w.id { stage.follow(w) }
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// Another wallpaper was chosen outside Widewall. It stays, and the window shows it.
    private func letGo() {
        let ours = current
        current = nil
        try? currentStore.save(nil)
        if stage.wallpaper?.id == ours?.id { stage.showMacWallpaper(after: ours) }
    }

    /// Back to the previous one from the history.
    func previous() {
        guard let id = history.back(), let w = library.first(where: { $0.id == id }) else { return }
        Task { await setNow(w, remember: false) }
    }

    func setMode(_ mode: Mode) {
        guard var c = current, c.mode != mode else { return }
        c.mode = mode
        update(c)
    }

    // MARK: - The desk

    /// The connected displays. A sandbox can have its own in displays.json, to look at desks that are not here.
    func readScreens() -> [ScreenSpec] {
        if isSandbox, let d = try? Data(contentsOf: paths.support.appendingPathComponent("displays.json")), let s = try? JSONDecoder().decode([ScreenSpec].self, from: d) { return s }
        return ScreenReader.current(settings: settings)
    }

    var setup: Setup? { WidewallCore.setup(for: screens, in: settings.setups) }

    var layout: CanvasLayout { desk(screens, settings) }

    func changeSetup(_ id: UUID, _ change: (inout Setup) -> Void) {
        if let i = settings.setups.firstIndex(where: { $0.id == id }) { change(&settings.setups[i]) }
    }

    func deleteSetup(_ s: Setup) {
        guard let i = settings.setups.firstIndex(where: { $0.id == s.id }) else { return }
        settings.setups.remove(at: i)
        // The desk that is in use starts again from the standard one.
        rememberDesk()
        say("\(s.name) deleted") { [weak self] in
            guard let self else { return }
            settings.setups.removeAll { $0.frames.keys == s.frames.keys }
            settings.setups.insert(s, at: min(i, settings.setups.count))
        }
    }

    /// Displays Widewall has not seen together before become a new setup.
    private func rememberDesk() {
        guard !screens.isEmpty, setup == nil else { return }
        settings.setups.append(Setup(name: newSetupName(for: screens, taken: settings.setups.map(\.name)), screens: screens, gapMM: settings.gapMM, align: settings.align))
    }

    /// Displays came or went. The picture is put right at once; the desk is only remembered when it stays like this
    /// (waking up, displays come back one by one).
    private func screensChanged() {
        screens = readScreens()
        stage.followScreens()
        applier.reapply()
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            rememberDesk()
            let displays = screens.map(\.name).sorted()
            guard let now = setup, displays != settled else { return }
            settled = displays
            say("\(now.name), \(screens.count) \(screens.count == 1 ? "display" : "displays")")
            // Nothing of ours on the desk: something was chosen outside Widewall, and that stays.
            guard let c = current else { return }
            if settings.switchSetups, let id = now.wallpaper, id != c.id, let w = library.first(where: { $0.id == id }) { await setNow(w) }
            else { changeSetup(now.id) { $0.wallpaper = c.id } }
        }
    }

    // MARK: - Favorites and never again

    func toggleFavorite() {
        guard let c = library.first(where: { $0.id == current?.id }) ?? current else { return }
        setFavorite(c, !c.favorite)
    }

    func setFavorite(_ w: Wallpaper, _ on: Bool) {
        var w = library.first(where: { $0.id == w.id }) ?? w
        w.favorite = on
        // An Apple wallpaper only joins the library once you do something with it; then it stays.
        store(w)
        if current?.id == w.id { current = w; try? currentStore.save(w) }
        stage.refresh(w)
    }

    /// "Never show again": out of every rotation, and on to the next one when it is on the desk.
    func never() { if let c = current { setNever(c) } }

    func setNever(_ w: Wallpaper) {
        if !library.contains(where: { $0.id == w.id }) { library.append(w) }
        let before = rotations, wasCurrent = current?.id == w.id
        markNever(w.id, library: &library, rotations: &rotations)
        saveLibrary(); saveRotations()
        if wasCurrent { engine.next() }
        say("\(w.name) will never show again") { [weak self] in
            guard let self else { return }
            restore(w)
            for r in before { if let i = rotations.firstIndex(where: { $0.id == r.id }) { rotations[i].items = r.items } }
            rotationsChanged()
            if wasCurrent { set(w) }
        }
    }

    /// Back from "never show again".
    func restore(_ w: Wallpaper) {
        guard let i = library.firstIndex(where: { $0.id == w.id }) else { return }
        library[i].never = false
        saveLibrary()
        say("\(w.name) is back in your library")
    }

    /// Everything that was hidden comes back, the search results too.
    func restoreAll() {
        let hidden = Set(library.filter(\.never).map(\.id)), results = settings.hiddenResults
        for i in library.indices { library[i].never = false }
        settings.hiddenResults = []
        saveLibrary()
        say("\(hidden.count + results.count) wallpapers are back") { [weak self] in
            guard let self else { return }
            for i in library.indices where hidden.contains(library[i].id) { library[i].never = true }
            settings.hiddenResults = results
            saveLibrary()
        }
    }

    // MARK: - Library

    /// Keeps a wallpaper in the library, without putting it on the desk.
    func store(_ w: Wallpaper) {
        if let i = library.firstIndex(where: { $0.id == w.id }) { library[i] = w } else { library.append(w) }
        saveLibrary()
    }

    /// Keeps it, and puts it on the desk again when it was there already.
    func update(_ w: Wallpaper) {
        store(w)
        if current?.id == w.id { set(w) }
    }

    /// Reads the wallpaper folder again. What you changed about known wallpapers stays.
    func rescan() async {
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }
        while true {
            let folder = paths.wallpapers, screens = screens, existing = library, store = JSONStore(url: paths.aside, empty: [Wallpaper]())
            let found = await Task.detached(priority: .utility) { Scanner.scan(roots: [folder], screens: screens, existing: existing, aside: store.load()) }.value
            // A heart or another folder while it was reading: once more, or that would be lost.
            guard library == existing, paths.wallpapers == folder else { continue }
            if found != library { library = found; saveLibrary() }
            break
        }
        // The picture on the desk was moved: from now on it comes from its new place.
        if let w = library.first(where: { $0.id == current?.id }), var c = current, c.files != w.files {
            c.files = w.files; c.darkFiles = w.darkFiles; c.key = w.key
            await setNow(c, remember: false, sweeping: false)
        }
        await readSizes()
    }

    private func readSizes() async {
        let missing = Set(library.flatMap { $0.files.values }).subtracting(sizes.keys)
        guard !missing.isEmpty else { return }
        let read = await Task.detached(priority: .utility) {
            missing.reduce(into: [String: CGSize]()) { $0[$1] = try? Renderer.imageSize(URL(fileURLWithPath: $1)) }
        }.value
        sizes.merge(read) { _, new in new }
    }

    /// The pixel size of a source.
    func imageSize(_ path: String) -> CGSize? { sizes[path] ?? (try? Renderer.imageSize(URL(fileURLWithPath: path))) }

    /// After a download: scan again and return the new wallpaper.
    /// With two files (512 Pixels, light and dark) the second one becomes the dark version.
    func adoptDiscovered(_ files: [URL], name: String?) async -> Wallpaper? {
        guard let first = files.first else { return nil }
        // A scan that is already running (at launch, for example) would miss the new file.
        while isScanning { try? await Task.sleep(for: .milliseconds(100)) }
        await rescan()
        guard var w = library.first(where: { $0.files.count == 1 && $0.primaryFile == first.standardizedFileURL.path }) else { return nil }
        if files.count > 1 { w.darkFiles = ["*": files[1].standardizedFileURL.path] }
        if let name { w.name = name }
        store(w)
        return w
    }

    /// Copies pictures or videos from Finder into the wallpaper folder.
    func add(_ files: [URL]) async {
        let fm = FileManager.default, folder = paths.wallpapers
        var added: [URL] = []
        for f in files where Scanner.extensions.contains(f.pathExtension.lowercased()) {
            var to = folder.appendingPathComponent(f.lastPathComponent), n = 2
            // The same file twice stays one; another file with this name gets a number.
            while fm.fileExists(atPath: to.path), !fm.contentsEqual(atPath: f.path, andPath: to.path) {
                to = folder.appendingPathComponent("\(f.deletingPathExtension().lastPathComponent) \(n).\(f.pathExtension)"); n += 1
            }
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                if !fm.fileExists(atPath: to.path) { try fm.copyItem(at: f, to: to) }
                added.append(to)
            } catch { lastError = "Couldn’t add \(f.lastPathComponent): \(error.localizedDescription)" }
        }
        guard let first = added.first else {
            if lastError == nil { lastError = "Widewall can use pictures and videos (JPEG, PNG, HEIC, TIFF, WebP, MOV, MP4)." }
            return
        }
        while isScanning { try? await Task.sleep(for: .milliseconds(100)) }
        await rescan()
        guard let w = library.first(where: { $0.primaryFile == first.standardizedFileURL.path }) else {
            lastError = "\(first.lastPathComponent) can’t be read as a picture."
            return
        }
        stage.show(w, visiting: true)
        say(added.count == 1 ? "\(w.name) added from Finder" : "\(added.count) wallpapers added from Finder")
    }

    /// Folders inside the wallpaper folder.
    var folders: [URL] {
        let skip: Set<String> = ["_upscale", "Discovered", "Ontdekt", "Spreads"]
        let urls = (try? FileManager.default.contentsOfDirectory(at: paths.wallpapers, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true && !skip.contains($0.lastPathComponent) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// The wallpaper folder was changed in Settings: what came from the old one goes aside, and the new one is read.
    private func folderChanged() {
        let old = paths.wallpapers, store = JSONStore(url: paths.aside, empty: [Wallpaper]())
        paths.wallpapers = settings.wallpaperFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? AppPaths.defaultWallpapers
        let new = changeFolder(library, aside: store.load(), from: old, to: paths.wallpapers)
        // First it has to be on disk over there, then it can go here.
        if (try? store.save(new.aside)) != nil { library = new.library; saveLibrary() }
        Task { await rescan() }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.directoryURL = paths.wallpapers
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.wallpaperFolder = url.path
    }

    // MARK: - Rotations

    /// In or out of a rotation.
    func toggle(_ w: Wallpaper, in id: UUID) {
        guard let i = rotations.firstIndex(where: { $0.id == id }) else { return }
        if !library.contains(where: { $0.id == w.id }) { store(w) }
        if rotations[i].items.contains(w.id) { rotations[i].items.removeAll { $0 == w.id } } else { rotations[i].items.append(w.id) }
        rotationsChanged()
    }

    func rotation(dark: Bool) -> Rotation? { rotations.first { $0.id == (dark ? settings.darkRotation : settings.lightRotation) } }

    func setRotation(_ id: UUID?, dark: Bool) {
        if dark { settings.darkRotation = id } else { settings.lightRotation = id }
    }

    /// Keeps the rotations and plans the next change again.
    func rotationsChanged() { saveRotations(); engine.schedule() }

    func saveLibrary() { try? libraryStore.save(library) }
    func saveRotations() { try? rotationStore.save(rotations) }

    // MARK: - Shortcuts and import

    func registerHotkeys() {
        var map: [String: () -> Void] = [:]
        for s in Shortcut.allCases { if let k = settings.hotkeys[s.rawValue] { map[k] = { [weak self] in self?.run(s) } } }
        let failed = Hotkeys.register(map)
        if !failed.isEmpty { lastError = "\(failed.count == 1 ? "Shortcut" : "Shortcuts") \(failed.joined(separator: ", ")) \(failed.count == 1 ? "is" : "are") already in use." }
    }

    private func run(_ s: Shortcut) {
        switch s {
        case .next: engine.next()
        case .previous: engine.previous()
        case .favorite: toggleFavorite()
        case .never: never()
        case .normal: setMode(.normal)
        case .spread: setMode(.spread)
        case .perScreen: setMode(.perScreen)
        case .saver: SaverInstaller.startNow()
        // The same as opening the app from Finder: macOS brings the window.
        case .open: NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func openAtLogin(_ on: Bool) {
        guard !isSandbox else { return }
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { lastError = "That didn’t work: \(error.localizedDescription) You can also change it in System Settings, under General, Login Items." }
    }

    /// First start: the SpreadPaper sources go to Wallpaper/Spreads and its presets into the library. Once.
    private func importSpreadPaperOnce() async {
        let key = "didImportSpreadPaper"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let container = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.cattlea.SpreadPaper/Data/Library/Application Support/SpreadPaper")
        let spreads = paths.spreads, canvas = layout.size
        do {
            let imported = try await Task.detached(priority: .utility) {
                try SpreadPaperImport.migrate(container: container, to: spreads, canvasMM: canvas)
            }.value
            let known = Set(library.compactMap(\.primaryFile))
            library += imported.filter { !known.contains($0.primaryFile ?? "") }
            saveLibrary()
            // Nothing came over while SpreadPaper is there (macOS can still refuse access): try again next time.
            let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.cattlea.SpreadPaper") != nil
            if !imported.isEmpty || !installed { UserDefaults.standard.set(true, forKey: key) }
        } catch {
            lastError = "Couldn’t import from SpreadPaper: \(error.localizedDescription)"
        }
    }
}
