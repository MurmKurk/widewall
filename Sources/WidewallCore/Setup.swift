import CoreGraphics
import Foundation

/// One desk: which displays, how large they really are and where they stand. Widewall recognises it by its displays.
public struct Setup: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// Screen ID -> the picture area in mm. x = left edge, y = lower edge above the desk (y up).
    public var frames: [String: CGRect]
    /// The last wallpaper on this desk, so it comes back together with the displays.
    public var wallpaper: UUID?

    /// The starting point: displays the way macOS has them, `gapMM` apart, the lowest one 120 mm above the desk.
    /// A laptop stands on the desk itself, next to the monitors or under them.
    public init(name: String, screens: [ScreenSpec], gapMM: CGFloat = 18, align: VerticalAlign = .top) {
        id = UUID(); self.name = name
        let monitors = screens.filter { !$0.isBuiltin }
        let canvas = CanvasLayout(screens: monitors, gapMM: gapMM, align: align)
        var frames = canvas.rects.mapValues { r in
            CGRect(x: r.minX, y: 120 + canvas.size.height - r.maxY, width: r.width, height: r.height)
        }
        for laptop in screens where laptop.isBuiltin {
            func points(_ s: ScreenSpec) -> CGFloat { s.pointHeight * s.px.width / max(s.px.height, 1) }
            var x: CGFloat = 0
            if !monitors.isEmpty {
                let left = monitors.map(\.originX).min()!, right = monitors.map { $0.originX + points($0) }.max()!
                if laptop.originX + points(laptop) <= left + 1 { x = -gapMM - laptop.mm.width }
                else if laptop.originX >= right - 1 { x = canvas.size.width + gapMM }
                else {
                    x = (canvas.size.width - laptop.mm.width) / 2
                    let lift = max(0, 16 + laptop.mm.height + gapMM - 120)
                    frames = frames.mapValues { $0.offsetBy(dx: 0, dy: lift) }
                }
            }
            frames[laptop.id] = CGRect(origin: CGPoint(x: x, y: 16), size: laptop.mm)
        }
        self.frames = frames
    }
}

/// The open space between two displays: `a` stands left of `b`, or (stacked) right under it.
public struct Seam: Equatable, Sendable, Identifiable {
    public var a: String
    public var b: String
    public var stacked: Bool
    public var gap: CGFloat
    public var id: String { a + "|" + b }
}

public extension Setup {
    static let maxGap: CGFloat = 400

    /// The smallest rectangle around all displays (mm, y up from the desk).
    var box: CGRect { frames.values.reduce(.null) { $0.union($1) } }

    var seams: [Seam] {
        let list = frames.sorted { ($0.value.minX, $0.key) < ($1.value.minX, $1.key) }
        var out: [Seam] = [], column: [(key: String, value: CGRect)] = [], right: CGFloat?
        for d in list {
            if let r = right, d.value.minX >= r - 0.5, let a = column.max(by: { $0.value.maxX < $1.value.maxX }) {
                out.append(Seam(a: a.key, b: d.key, stacked: false, gap: d.value.minX - r))
                column = []
            }
            column.append(d)
            right = max(right ?? -.infinity, d.value.maxX)
        }
        for u in list {
            let below = list.filter { q in
                q.key != u.key && min(q.value.maxX, u.value.maxX) - max(q.value.minX, u.value.minX) > 8 && q.value.maxY <= u.value.minY + 0.5
            }.max { $0.value.maxY < $1.value.maxY }
            if let below { out.append(Seam(a: below.key, b: u.key, stacked: true, gap: u.value.minY - below.value.maxY)) }
        }
        return out
    }

    /// Everything on the far side of the gap moves along, so the other gaps stay the same.
    mutating func setGap(_ seam: Seam, to mm: CGFloat) {
        guard let b = frames[seam.b] else { return }
        let d = min(Self.maxGap, max(0, mm)) - seam.gap
        for (id, f) in frames {
            if seam.stacked {
                if f.minY >= b.minY - 0.01, f.minX < b.maxX, f.maxX > b.minX { frames[id] = f.offsetBy(dx: 0, dy: d) }
            } else if f.minX >= b.minX - 0.01 {
                frames[id] = f.offsetBy(dx: d, dy: 0)
            }
        }
    }

    /// Puts one display somewhere else. Within `snap` mm it lines up with the edges and centres of the others,
    /// and two displays never overlap: it is pushed out the short way.
    func moved(_ id: String, to origin: CGPoint, snap: CGFloat) -> Setup {
        guard var f = frames[id] else { return self }
        let others = frames.filter { $0.key != id }.sorted { $0.key < $1.key }.map(\.value)
        f.origin = CGPoint(x: origin.x, y: max(0, origin.y))
        func nearest(_ v: CGFloat, _ options: [CGFloat]) -> CGFloat {
            options.filter { abs($0 - v) < snap }.min { abs($0 - v) < abs($1 - v) } ?? v
        }
        f.origin.x = nearest(f.minX, others.flatMap { [$0.minX, $0.maxX - f.width, $0.midX - f.width / 2] })
        f.origin.y = nearest(f.minY, others.flatMap { [$0.minY, $0.maxY - f.height, $0.midY - f.height / 2] }.filter { $0 >= 0 })
        for _ in 0..<8 {
            guard let o = others.first(where: { $0.insetBy(dx: 0.1, dy: 0.1).intersects(f) }) else { break }
            var ways = [CGVector(dx: o.minX - f.maxX, dy: 0), CGVector(dx: o.maxX - f.minX, dy: 0), CGVector(dx: 0, dy: o.maxY - f.minY)]
            if o.minY - f.height >= 0 { ways.append(CGVector(dx: 0, dy: o.minY - f.maxY)) }
            let w = ways.min { abs($0.dx) + abs($0.dy) < abs($1.dx) + abs($1.dy) }!
            f = f.offsetBy(dx: w.dx, dy: w.dy)
        }
        if others.contains(where: { $0.insetBy(dx: 0.1, dy: 0.1).intersects(f) }) { return self }
        var out = self
        out.frames[id] = f
        return out
    }

    /// Another size for one display. Its top edge stays, and what stands right of it moves along, so the gaps stay the same.
    mutating func resize(_ id: String, to size: CGSize) {
        guard let f = frames[id], size.width > 0, size.height > 0 else { return }
        for (other, o) in frames where o.minX >= f.maxX - 0.5 { frames[other] = o.offsetBy(dx: size.width - f.width, dy: 0) }
        frames[id] = CGRect(x: f.minX, y: max(0, f.maxY - size.height), width: size.width, height: size.height)
    }

    /// Measured top left corners (mm, y down, from any origin). The highest display keeps its height above the desk.
    mutating func place(_ corners: [(id: String, at: CGPoint)]) {
        guard let highest = corners.min(by: { $0.at.y < $1.at.y }), let top = frames[highest.id]?.maxY else { return }
        let left = corners.map(\.at.x).min() ?? 0
        for c in corners {
            guard let f = frames[c.id] else { continue }
            frames[c.id]!.origin = CGPoint(x: c.at.x - left, y: max(0, top - (c.at.y - highest.at.y) - f.height))
        }
    }

    /// The same desk under the IDs the displays have now (another resolution gives a display another ID).
    func renamed(for screens: [ScreenSpec]) -> Setup {
        var out = self
        out.frames = [:]
        for s in screens { if let f = frames.forScreen(s) { out.frames[s.id] = f } }
        return out
    }
}

/// Where two displays can be compared: the middle of the gap, halfway the edges that face each other. A circle of `radius` fits on both.
public func crossing(_ seam: Seam, in layout: CanvasLayout) -> (at: CGPoint, radius: CGFloat)? {
    guard let a = layout.rects[seam.a], let b = layout.rects[seam.b] else { return nil }
    if seam.stacked {
        let left = max(a.minX, b.minX), right = min(a.maxX, b.maxX)
        return (CGPoint(x: (left + right) / 2, y: (b.maxY + a.minY) / 2), max(30, min(right - left, a.height, b.height) * 0.4))
    }
    let top = max(a.minY, b.minY), bottom = min(a.maxY, b.maxY)
    return (CGPoint(x: (a.maxX + b.minX) / 2, y: (top + bottom) / 2), max(30, min(bottom - top, a.width, b.width) * 0.4))
}

/// The remembered setup for exactly these displays.
public func setup(for screens: [ScreenSpec], in setups: [Setup]) -> Setup? {
    let ids = Set(screens.map(\.id))
    return setups.first { Set($0.frames.keys) == ids }
        ?? setups.first { s in s.frames.count == screens.count && screens.allSatisfy { s.frames.forScreen($0) != nil } }
}

public func newSetupName(for screens: [ScreenSpec], taken: [String]) -> String {
    let first = screens.allSatisfy(\.isBuiltin) ? "On the go" : "Home desk"
    if !taken.contains(first) { return first }
    return (2...).lazy.map { "Desk \($0)" }.first { !taken.contains($0) }!
}

public extension CanvasLayout {
    /// The canvas of a setup: the smallest rectangle around all displays, the way they stand.
    init(screens: [ScreenSpec], setup: Setup) {
        let known: [(ScreenSpec, CGRect)] = screens.compactMap { s in setup.frames.forScreen(s).map { (s, $0) } }
            .sorted { ($0.1.minX, -$0.1.maxY) < ($1.1.minX, -$1.1.maxY) }
        let box = known.dropFirst().reduce(known.first?.1 ?? .zero) { $0.union($1.1) }
        self.init(screens: known.map { s, f in var c = s; c.mm = f.size; return c }, size: box.size,
                  rects: Dictionary(known.map { s, f in (s.id, CGRect(x: f.minX - box.minX, y: box.maxY - f.maxY, width: f.width, height: f.height)) },
                                    uniquingKeysWith: { a, _ in a }),
                  lift: box.minY)
    }
}

/// The desk as it stands now: the remembered setup, or the standard one when these displays are new.
public func desk(_ screens: [ScreenSpec], _ settings: Settings) -> CanvasLayout {
    CanvasLayout(screens: screens, setup: setup(for: screens, in: settings.setups)
        ?? Setup(name: "", screens: screens, gapMM: settings.gapMM, align: settings.align))
}

// MARK: - Drawing the desk

/// Where the desk stands in a view: everything to scale, the desk line at the bottom.
public struct StageGeometry: Equatable, Sendable {
    public static let band: CGFloat = 52
    public let scale: CGFloat
    /// Left edge of the canvas and the line the stands stand on.
    public let originX: CGFloat
    public let deskY: CGFloat
    private let top: CGFloat

    public init(size: CGSize, layout: CanvasLayout, room: CGFloat = 98) {
        let pad = min(40, size.width * 0.04), height = layout.lift + layout.size.height
        let fit = min((size.width - 2 * pad) / max(layout.size.width, 1), (size.height - Self.band - room) / max(height, 1), 1.3)
        scale = max(0.12, fit)
        originX = (size.width - layout.size.width * scale) / 2
        deskY = size.height - Self.band
        top = deskY - height * scale
    }

    private init(scale: CGFloat, originX: CGFloat, deskY: CGFloat, top: CGFloat) {
        self.scale = scale; self.originX = originX; self.deskY = deskY; self.top = top
    }

    /// The same drawing for a desk that changes while you drag: nothing jumps or zooms, only what you drag moves.
    public func moved(from was: CGRect, to now: CGRect) -> StageGeometry {
        StageGeometry(scale: scale, originX: originX + (now.minX - was.minX) * scale, deskY: deskY, top: top + (was.maxY - now.maxY) * scale)
    }

    /// Canvas mm (y down) to points.
    public func rect(_ mm: CGRect) -> CGRect {
        CGRect(x: originX + mm.minX * scale, y: top + mm.minY * scale, width: mm.width * scale, height: mm.height * scale)
    }
}

public struct StandPart: Equatable, Sendable {
    public enum Kind: Sendable { case neck, foot, base }
    public var kind: Kind
    /// In canvas mm, y down.
    public var rect: CGRect
}

/// The stands under the displays. A display right above another one hangs on the wall.
public func stands(_ layout: CanvasLayout) -> [StandPart] {
    let floor = layout.size.height + layout.lift
    return layout.screens.flatMap { s -> [StandPart] in
        guard let r = layout.rects[s.id] else { return [] }
        if s.isBuiltin { return [StandPart(kind: .base, rect: CGRect(x: r.minX - 5, y: r.maxY + 4, width: r.width + 10, height: 12))] }
        let held = layout.screens.contains { q in
            guard q.id != s.id, !q.isBuiltin, let o = layout.rects[q.id] else { return false }
            return o.minY >= r.maxY && abs(o.midX - r.midX) < (o.width + 60) / 2
        }
        if held { return [] }
        let neck = min(100, r.width * 0.17), foot = min(230, r.width * 0.36 + 30)
        return [StandPart(kind: .neck, rect: CGRect(x: r.midX - neck / 2, y: r.maxY + 4, width: neck, height: max(0, floor - r.maxY - 4))),
                StandPart(kind: .foot, rect: CGRect(x: r.midX - foot / 2, y: floor - 6, width: foot, height: 6))]
    }
}
