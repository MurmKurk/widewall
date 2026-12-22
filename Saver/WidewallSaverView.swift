import AppKit
import ImageIO
import QuartzCore
import ScreenSaver

/// Widewall as screen saver: on every display exactly the wallpaper that is on it now, or the rotation that plays now.
///
/// macOS 27 loads the saver once (WallpaperAgent starts it ahead of time) and keeps it running from then on,
/// without a start or stop per session. So the view looks for itself every second:
/// - nobody touched the Mac for long enough (or Start in Widewall): a session runs, the rotation counts from that moment;
/// - otherwise the picture stays the wallpaper of now, so the next session opens with it.
/// Reads only: a saver may read the whole disk, but write nothing.
@objc(WidewallSaverView)
final class WidewallSaverView: ScreenSaverView {
    private let support = URL(fileURLWithPath: realHome()).appendingPathComponent("Library/Application Support/Widewall")
    private var settings = Settings()
    private var playlist: [Wallpaper] = []
    /// The picture that stands ready: index in the rotation, 0 = the wallpaper of now.
    private var slide = -1
    private var shownDesktop: URL?
    private var session: Date?
    private var shownLayer: CALayer?
    private var clockLayer: CATextLayer?
    private var dateLayer: CATextLayer?
    private var idleTime: (value: TimeInterval?, read: Date) = (nil, .distantPast)
    private let work = DispatchQueue(label: "nl.murmweb.widewall.saver", qos: .userInitiated)

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        animationTimeInterval = 1
    }

    override func startAnimation() {
        super.startAnimation()
        loadSettings()
        rebuildClock()
        tick()
    }

    override func animateOneFrame() { tick() }

    override var hasConfigureSheet: Bool { false }

    // MARK: - Every second

    private func tick() {
        updateClock()
        let now = Date()
        let start = isPreview ? nil : saverSessionStart(now: now, idle: idleSeconds(), idleTime: currentIdleTime(now), manual: manualStart())

        guard let start else {
            // No session: have what is on the desktop now standing ready.
            session = nil
            showDesktopIfChanged()
            return
        }
        if start != session {
            session = start
            loadSettings()
            buildPlaylist()
            rebuildClock()
            showDesktopIfChanged(force: slide != 0)
        }
        guard settings.screensaver.mode == .rotation, playlist.count > 1 else {
            showDesktopIfChanged()
            return
        }
        guard let due = saverSlide(start: start, now: now, seconds: settings.screensaver.seconds, count: playlist.count),
              due != slide else { return }
        if due == 0 { showDesktopIfChanged(force: true) } else { showSlide(due) }
    }

    private func idleSeconds() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// "Start Screen Saver when inactive" from macOS (ByHost preferences), read once a minute.
    private func currentIdleTime(_ now: Date) -> TimeInterval? {
        if now.timeIntervalSince(idleTime.read) < 60 { return idleTime.value }
        let dir = URL(fileURLWithPath: realHome()).appendingPathComponent("Library/Preferences/ByHost")
        let file = (try? FileManager.default.contentsOfDirectory(atPath: dir.path))?
            .first { $0.hasPrefix("com.apple.screensaver.") && $0.hasSuffix(".plist") }
        let value = file.flatMap { NSDictionary(contentsOf: dir.appendingPathComponent($0))?["idleTime"] as? NSNumber }
        idleTime = (value?.doubleValue ?? 1200, now)
        return idleTime.value
    }

    /// When Start in Widewall was chosen.
    private func manualStart() -> Date? {
        guard let text = try? String(contentsOf: support.appendingPathComponent(saverStartFile), encoding: .utf8),
              let t = TimeInterval(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    private func loadSettings() {
        settings = JSONStore(url: support.appendingPathComponent("settings.json"), empty: Settings()).load()
    }

    private func buildPlaylist() {
        playlist = []
        guard settings.screensaver.mode == .rotation, let id = activeRotation(settings: settings, isDark: isDark) else { return }
        let library = JSONStore(url: support.appendingPathComponent("library.json"), empty: [Wallpaper]()).load()
        let rotations = JSONStore(url: support.appendingPathComponent("rotations.json"), empty: [Rotation]()).load()
        guard let rotation = rotations.first(where: { $0.id == id }) else { return }
        let current = JSONStore(url: support.appendingPathComponent("current.json"), empty: Wallpaper?.none).load()
        let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        playlist = saverPlaylist(pool: pool(rotation, library: library), current: current?.id).compactMap { byID[$0] }
    }

    // MARK: - Pictures

    /// Picture 0: the file macOS has as the wallpaper of this display now.
    private func showDesktopIfChanged(force: Bool = false) {
        let screen = myScreen()
        guard let url = screen.flatMap({ NSWorkspace.shared.desktopImageURL(for: $0) }) else { return }
        guard force || url != shownDesktop || slide != 0 else { return }
        slide = 0
        shownDesktop = url
        let target = pixelSize(of: screen)
        work.async { [weak self] in
            let img = Self.load(url, maxPixel: max(target.width, target.height))
            DispatchQueue.main.async { if self?.slide == 0 { self?.show(img) } }
        }
    }

    private func showSlide(_ index: Int) {
        guard let screen = myScreen() else { return }
        slide = index
        shownDesktop = nil
        let w = playlist[index % playlist.count]
        let layout = desk(ScreenReader.current(settings: settings), settings)
        let id = ScreenReader.id(of: screen)
        let target = pixelSize(of: screen)
        let dark = isDark
        work.async { [weak self] in
            let img = Self.render(w, screenID: id, layout: layout, isDark: dark, maxPixel: max(target.width, target.height))
            DispatchQueue.main.async { if self?.slide == index { self?.show(img) } }
        }
    }

    nonisolated private static func render(_ w: Wallpaper, screenID: String, layout: CanvasLayout, isDark: Bool, maxPixel: CGFloat) -> CGImage? {
        var sizes: [String: CGSize] = [:]
        for path in Set(Array(w.files.values) + Array((w.darkFiles ?? [:]).values)) {
            if let s = try? Renderer.imageSize(URL(fileURLWithPath: path)) { sizes[path] = s }
        }
        switch plan(w, layout: layout, imageSizes: sizes, isDark: isDark)[screenID] {
        case .direct(let path):
            return load(URL(fileURLWithPath: path), maxPixel: maxPixel)
        case .render(let source, let crop, let outputPx):
            return try? Renderer.image(source: URL(fileURLWithPath: source), crop: crop, outputPx: outputPx)
        case nil:
            return nil
        }
    }

    nonisolated private static func load(_ url: URL, maxPixel: CGFloat) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: Int(maxPixel.rounded(.up)),
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    private func show(_ image: CGImage?) {
        guard let image, let root = layer else { return }
        let next = CALayer()
        next.frame = root.bounds
        next.contents = image
        next.contentsGravity = .resizeAspectFill
        next.masksToBounds = true
        next.opacity = 0
        if let clock = clockLayer { root.insertSublayer(next, below: clock) } else { root.addSublayer(next) }

        let fade = reduceMotion ? 0.6 : 1.6
        CATransaction.begin()
        CATransaction.setAnimationDuration(fade)
        next.opacity = 1
        CATransaction.commit()

        if settings.screensaver.motion, !reduceMotion {
            // Zoom in slowly: in a rotation over the time of the picture, otherwise back and forth.
            let zoom = CABasicAnimation(keyPath: "transform.scale")
            zoom.fromValue = 1.0
            zoom.toValue = 1.06
            zoom.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            if settings.screensaver.mode == .rotation, playlist.count > 1 {
                zoom.duration = Double(max(5, settings.screensaver.seconds)) + fade
                zoom.fillMode = .forwards
                zoom.isRemovedOnCompletion = false
            } else {
                zoom.duration = 45
                zoom.autoreverses = true
                zoom.repeatCount = .infinity
            }
            next.add(zoom, forKey: "zoom")
        }

        let old = shownLayer
        shownLayer = next
        DispatchQueue.main.asyncAfter(deadline: .now() + fade + 0.2) { old?.removeFromSuperlayer() }
    }

    // MARK: - Clock

    private func rebuildClock() {
        clockLayer?.removeFromSuperlayer()
        dateLayer?.removeFromSuperlayer()
        clockLayer = nil
        dateLayer = nil
        guard settings.screensaver.clock, !isPreview, isMain(myScreen()), let root = layer else { return }
        let scale = window?.backingScaleFactor ?? 2
        let margin: CGFloat = 72
        let time = CATextLayer()
        time.font = NSFont.systemFont(ofSize: 128, weight: .thin)
        time.fontSize = 128
        time.frame = CGRect(x: margin, y: margin + 44, width: 640, height: 150)
        let date = CATextLayer()
        date.font = NSFont.systemFont(ofSize: 26, weight: .medium)
        date.fontSize = 26
        date.frame = CGRect(x: margin + 8, y: margin, width: 640, height: 40)
        for t in [time, date] {
            t.contentsScale = scale
            t.foregroundColor = NSColor.white.cgColor
            t.shadowColor = NSColor.black.cgColor
            t.shadowOpacity = 0.45
            t.shadowRadius = 14
            t.shadowOffset = .zero
            t.zPosition = 10
            root.addSublayer(t)
        }
        date.opacity = 0.85
        clockLayer = time
        dateLayer = date
        updateClock()
    }

    private static let timeFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = .current; f.setLocalizedDateFormatFromTemplate("Hm"); return f
    }()
    private static let dateFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = .current; f.setLocalizedDateFormatFromTemplate("EEEEdMMMM"); return f
    }()

    private func updateClock() {
        guard let clockLayer, let dateLayer else { return }
        let now = Date()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clockLayer.string = Self.timeFormat.string(from: now)
        dateLayer.string = Self.dateFormat.string(from: now)
        CATransaction.commit()
    }

    // MARK: - Display

    private func myScreen() -> NSScreen? {
        if let s = window?.screen { return s }
        return NSScreen.screens.first { $0.frame.size == bounds.size } ?? NSScreen.main
    }

    private func isMain(_ screen: NSScreen?) -> Bool {
        guard let screen, let id = ScreenReader.displayID(of: screen) else { return false }
        return CGDisplayIsMain(id) != 0
    }

    private func pixelSize(of screen: NSScreen?) -> CGSize {
        guard !isPreview, let screen else {
            let s = window?.backingScaleFactor ?? 2
            return CGSize(width: bounds.width * s, height: bounds.height * s)
        }
        return ScreenReader.pixels(of: screen)
    }
}
