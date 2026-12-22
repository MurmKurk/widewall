import AppKit
import AVFoundation
import ImageIO
import WidewallCore

/// A window right in front of the wallpaper: behind the icons and widgets, on every Space, and never in the way of a click.
final class WallWindow: NSWindow {
    let root = CALayer()

    init(on screen: NSScreen, above: Int) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + above)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        animationBehavior = .none
        // Hide (⌘H) is about the window of the app, not about the desk.
        canHide = false
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        root.frame = view.bounds
        root.masksToBounds = true
        root.contentsScale = screen.backingScaleFactor
        view.layer = root
        view.wantsLayer = true
        contentView = view
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func fadeOut(_ duration: Double = 0.25) {
        NSAnimationContext.runAnimationGroup { $0.duration = duration; animator().alphaValue = 0 } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.orderOut(nil) }
        }
    }
}

/// One streak of light runs over all displays, slips behind the gap between them, and leaves the new wallpaper behind it.
/// Everything is worked out in millimetres on the desk, so the streak really is one line.
@MainActor
final class Sweep {
    static let duration = 1.15
    static let timing: (Float, Float, Float, Float) = (0.5, 0.05, 0.3, 1)
    /// Where the streak starts and ends, in canvas widths: right before the first display, so it comes at once, and past the last one with its glow.
    static let from: CGFloat = -0.15, to: CGFloat = 1.43
    /// The light around the bright line, in canvas widths: a short edge in front, a long glow behind.
    static let light: [(at: CGFloat, alpha: CGFloat)] = [(-0.5, 0), (-0.15, 0.1), (-0.075, 0.28), (0, 0.95), (0.03, 0.28), (0.09, 0)]

    private var windows: [String: WallWindow] = [:]

    /// Returns when the new pictures cover every display. The windows stay until `clear()`.
    func run(_ files: [String: URL], layout: CanvasLayout, began: () -> Void) async {
        let screens = ScreenReader.identities().filter { files[$0.id] != nil && layout.rects[$0.id] != nil }
        let size = Int(screens.map { max($0.screen.frame.width, $0.screen.frame.height) * $0.screen.backingScaleFactor }.max() ?? 0)
        // Decoded before anything moves.
        let pictures = await Task.detached(priority: .userInitiated) { files.compactMapValues { Self.picture($0, maxPixel: size) } }.value
        guard pictures.count == files.count, layout.size.width > 0, CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { began(); return }

        let start = CACurrentMediaTime() + 0.05
        for (screen, id) in screens {
            guard let picture = pictures[id], let rect = layout.rects[id] else { continue }
            let window = windows[id] ?? WallWindow(on: screen, above: 2)
            window.alphaValue = 1
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let k = window.root.bounds.width / rect.width
            let next = CALayer()
            next.frame = window.root.bounds
            next.contentsGravity = .resizeAspectFill
            next.contents = picture
            let veil = beam([(-2, 1), (-0.02, 1), (0.02, 0), (2, 0)], rect: rect, layout: layout, k: k, start: start)
            next.mask = veil
            window.root.addSublayer(next)
            window.root.addSublayer(beam(Self.light, rect: rect, layout: layout, k: k, start: start))
            CATransaction.commit()
            window.orderFront(nil)
            windows[id] = window
        }
        began()
        try? await Task.sleep(for: .seconds(Self.duration + 0.07))
    }

    /// The real wallpaper is there: the windows can go.
    func clear() {
        for w in windows.values { w.fadeOut() }
        windows = [:]
    }

    /// A slanted band of white, 4 canvas widths wide, that runs from left to right over the whole desk.
    private func beam(_ stops: [(at: CGFloat, alpha: CGFloat)], rect: CGRect, layout: CanvasLayout, k: CGFloat, start: CFTimeInterval) -> CAGradientLayer {
        let total = layout.size.width, g = CAGradientLayer()
        g.bounds = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        g.startPoint = CGPoint(x: 0, y: 0.5); g.endPoint = CGPoint(x: 1, y: 0.5)
        g.colors = stops.map { CGColor(gray: 1, alpha: $0.alpha) }
        g.locations = stops.map { NSNumber(value: 0.5 + $0.at / 4) }
        g.setAffineTransform(CGAffineTransform(rotationAngle: -12 * .pi / 180).scaledBy(x: 4 * total * k / 1000, y: 4 * (total + layout.size.height) * k / 1000))
        func x(_ f: CGFloat) -> CGFloat { (f * total - rect.minX) * k }
        g.position = CGPoint(x: x(Self.to), y: (rect.maxY - layout.size.height / 2) * k)
        let run = CABasicAnimation(keyPath: "position.x")
        run.fromValue = x(Self.from); run.toValue = x(Self.to)
        run.duration = Self.duration
        run.timingFunction = CAMediaTimingFunction(controlPoints: Self.timing.0, Self.timing.1, Self.timing.2, Self.timing.3)
        run.beginTime = start
        run.fillMode = .both
        run.isRemovedOnCompletion = false
        g.add(run, forKey: "run")
        return g
    }

    /// nil for pictures that hold several versions (Apple's light and dark ones): macOS picks one of those itself.
    nonisolated private static func picture(_ url: URL, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(src) == 1 else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }
}

/// A video as wallpaper. One player per file, and on every display the part of the picture that belongs there.
/// It stops when nobody can see it: displays asleep, everything covered by windows, or Low Power Mode.
@MainActor
final class LiveWall {
    private struct Show { var player: AVQueuePlayer; var looper: AVPlayerLooper }
    private var shows: [String: Show] = [:]
    private var windows: [WallWindow] = []
    private var observers: [NSObjectProtocol] = []
    private var asleep = false

    func play(_ actions: [String: ScreenAction]) {
        stop()
        for (screen, id) in ScreenReader.identities() {
            guard case .render(let path, let crop, _)? = actions[id], isVideo(path), let size = try? Renderer.imageSize(URL(fileURLWithPath: path)) else { continue }
            let window = WallWindow(on: screen, above: 1)
            let picture = AVPlayerLayer(player: show(path).player)
            picture.videoGravity = .resize
            picture.frame = CGRect(origin: .zero, size: size).applying(filling(window.root.bounds.size, with: crop))
            window.root.addSublayer(picture)
            window.orderFront(nil)
            windows.append(window)
        }
        guard !windows.isEmpty else { return }
        observe()
        update()
    }

    func stop() {
        for w in windows { w.fadeOut(0.1) }
        for s in shows.values { s.player.pause(); s.looper.disableLooping(); s.player.removeAllItems() }
        for o in observers { NotificationCenter.default.removeObserver(o); NSWorkspace.shared.notificationCenter.removeObserver(o) }
        windows = []; shows = [:]; observers = []
    }

    private func show(_ path: String) -> Show {
        if let s = shows[path] { return s }
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        let s = Show(player: player, looper: AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: URL(fileURLWithPath: path))))
        shows[path] = s
        return s
    }

    private func update() {
        let seen = !asleep && !ProcessInfo.processInfo.isLowPowerModeEnabled && windows.contains { $0.occlusionState.contains(.visible) }
        for s in shows.values { if seen { s.player.play() } else { s.player.pause() } }
    }

    private func observe() {
        let ws = NSWorkspace.shared.notificationCenter, nc = NotificationCenter.default
        for (name, sleeps) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false),
                               (NSWorkspace.sessionDidResignActiveNotification, true), (NSWorkspace.sessionDidBecomeActiveNotification, false)] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.asleep = sleeps; self?.update() }
            })
        }
        for name in [NSWindow.didChangeOcclusionStateNotification, .NSProcessInfoPowerStateDidChange] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.update() } })
        }
    }
}

/// Lines that run on from one display to the next, over everything on them. They move along while you drag in the setup editor,
/// so you see on the glass itself when the desk is right: straight lines, a round circle.
@MainActor
final class Guides {
    private var windows: [String: (window: WallWindow, lines: [CAShapeLayer])] = [:]
    var on: Bool { !windows.isEmpty }

    func show(_ layout: CanvasLayout, seams: [Seam]) {
        let path = CGMutablePath(), far = layout.size.width + layout.size.height
        for (at, r) in seams.compactMap({ crossing($0, in: layout) }) {
            for (dx, dy) in [(far, 0), (far, far), (far, -far)] { path.move(to: CGPoint(x: at.x - dx, y: at.y - dy)); path.addLine(to: CGPoint(x: at.x + dx, y: at.y + dy)) }
            for r in [r, r / 2] { path.addEllipse(in: CGRect(x: at.x - r, y: at.y - r, width: 2 * r, height: 2 * r)) }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (screen, id) in ScreenReader.identities() {
            guard let rect = layout.rects[id] else { continue }
            let d = windows[id] ?? open(screen)
            var t = filling(d.window.root.bounds.size, with: rect)
            for l in d.lines { l.path = path.copy(using: &t) }
            windows[id] = d
        }
        CATransaction.commit()
    }

    func hide() {
        for d in windows.values { d.window.fadeOut() }
        windows = [:]
    }

    private func open(_ screen: NSScreen) -> (window: WallWindow, lines: [CAShapeLayer]) {
        let w = WallWindow(on: screen, above: 0)
        w.level = .statusBar
        // A dark edge under the orange line: it shows on any picture.
        let lines = [(CGColor(gray: 0, alpha: 0.45), 4.0), (CGColor(srgbRed: 1, green: 0.42, blue: 0.2, alpha: 1), 1.5)].map { color, width in
            let l = CAShapeLayer()
            l.frame = w.root.bounds; l.fillColor = nil; l.strokeColor = color; l.lineWidth = width
            w.root.addSublayer(l)
            return l
        }
        w.orderFrontRegardless()
        return (w, lines)
    }
}
