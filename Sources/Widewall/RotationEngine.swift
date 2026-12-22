import AppKit
import WidewallCore

/// Changes the wallpaper by the active rotation. Exactly one timer, and only when there is something to do.
@MainActor
final class RotationEngine {
    weak var model: AppModel?
    private var timer: Timer?
    private(set) var nextDate: Date?
    private var rng = SystemRandomNumberGenerator()
    private var observers: [NSObjectProtocol] = []
    private var lastRotation: UUID?

    init(model: AppModel) { self.model = model }

    /// For checks: `defaults write nl.murmweb.widewall debugInterval 10` makes every interval 10 seconds.
    private var debugInterval: TimeInterval? {
        let v = UserDefaults.standard.double(forKey: "debugInterval")
        return v > 0 ? v : nil
    }

    var active: Rotation? {
        guard let m = model, let id = activeRotation(settings: m.settings, isDark: Appearance.isDark) else { return nil }
        return m.rotations.first { $0.id == id }
    }

    func start() {
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.wake() }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.themeChanged() }
        })
        lastRotation = active?.id
        guard let m = model, let r = active, !m.settings.paused else { return schedule() }
        // Its time came while the Mac was off: change right away. Not over something that was chosen elsewhere (then nothing is current).
        let missed = m.current != nil && m.currentSince.flatMap { nextFire(after: $0, interval: r.interval) }.map { $0 <= Date() } ?? false
        if r.interval == .atLogin || missed { next() } else { schedule() }
    }

    /// Plans the next change. An existing timer goes first.
    func schedule() {
        timer?.invalidate(); timer = nil; nextDate = nil
        guard let m = model, !m.settings.paused, let r = active, r.interval != .off, r.interval != .atLogin else { return }
        let now = Date()
        guard let fire = debugInterval.map({ now.addingTimeInterval($0) }) ?? nextFire(after: now, interval: r.interval) else { return }
        nextDate = fire
        let t = Timer(fire: fire, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.next() }
        }
        t.tolerance = min(60, max(1, fire.timeIntervalSince(now) / 10))
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func next() {
        guard let m = model else { return }
        // A whole folder: look what is in it first, so new files take part right away.
        if active?.folder != nil {
            Task { await m.rescan(); self.step() }
        } else {
            step()
        }
    }

    private func step() {
        guard let m = model else { return }
        if let r = active, let i = m.rotations.firstIndex(where: { $0.id == r.id }) {
            let id = m.rotations[i].advance(library: m.library, avoiding: m.current?.id, rng: &rng)
            m.saveRotations()
            if let id, let w = m.library.first(where: { $0.id == id }) { m.set(w) }
        } else {
            // No rotation: anything from the library.
            let options = m.library.filter { !$0.never && $0.id != m.current?.id }
            if let w = options.randomElement(using: &rng) { m.set(w) }
        }
        schedule()
    }

    /// What stands on the desk at every hour of the coming day. Really: `next()` takes them in this order.
    func plan() -> [Wallpaper?] {
        guard let m = model else { return [] }
        let byID = Dictionary(m.library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), s = m.settings
        var light = m.rotations.first { $0.id == s.lightRotation }, dark = m.rotations.first { $0.id == s.darkRotation }
        let day = dayPlan(now: Date(), current: m.current?.id, next: s.paused ? nil : nextDate ?? active.flatMap { nextFire(after: Date(), interval: $0.interval) },
                          light: &light, dark: &dark, isLight: Appearance.isLight, library: m.library, rng: &rng)
        // The draw is kept, or the next change would shuffle again.
        for r in [light, dark].compactMap({ $0 }) { if let i = m.rotations.firstIndex(where: { $0.id == r.id }), m.rotations[i] != r { m.rotations[i] = r; m.saveRotations() } }
        return day.map { $0.flatMap { byID[$0] } }
    }

    func previous() {
        model?.previous()
        schedule()
    }

    func pause(_ on: Bool) {
        model?.settings.paused = on
        schedule()
    }

    private func wake() {
        // Missed its time: change right away.
        if let d = nextDate, d <= Date() { next() } else { schedule() }
    }

    private func themeChanged() {
        let now = active?.id
        if now != lastRotation { lastRotation = now; if model?.settings.paused == false, now != nil { next() } else { schedule() } }
    }
}
