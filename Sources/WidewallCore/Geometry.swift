import CoreGraphics
import Foundation

/// One physical display: real pixels, real size in mm and its place in the macOS arrangement.
public struct ScreenSpec: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var px: CGSize
    public var mm: CGSize
    public var originX: CGFloat
    public var isMain: Bool
    /// Bottom edge in macOS points (y up from the main display's bottom edge), and the height in points.
    /// They tell which displays sit side by side and which sit above each other. Zero height = unknown.
    public var originY: CGFloat
    public var pointHeight: CGFloat
    /// The display of a laptop.
    public var isBuiltin: Bool

    public init(id: String, name: String, px: CGSize, mm: CGSize, originX: CGFloat, isMain: Bool,
                originY: CGFloat = 0, pointHeight: CGFloat = 0, isBuiltin: Bool = false) {
        self.id = id; self.name = name; self.px = px; self.mm = mm; self.originX = originX; self.isMain = isMain
        self.originY = originY; self.pointHeight = pointHeight; self.isBuiltin = isBuiltin
    }

    /// Stable key per display (the CGDirectDisplayID can change after a restart).
    public static func makeID(name: String, px: CGSize) -> String {
        "\(name)-\(Int(px.width))x\(Int(px.height))"
    }

    /// "LG ULTRAFINE-3840x2160" -> "LG ULTRAFINE". Other keys ("*") stay as they are.
    public static func screenName(ofID id: String) -> String {
        id.replacing(/-\d+x\d+(#\d+)?$/, with: "")
    }

    /// Two identical monitors would share an ID. In the given order the first keeps it, the next ones get "#2", "#3".
    public static func uniqueIDs(_ ids: [String]) -> [String] {
        var seen: [String: Int] = [:]
        return ids.map { id in
            seen[id, default: 0] += 1
            let n = seen[id]!
            return n == 1 ? id : "\(id)#\(n)"
        }
    }

    /// Displays that sit side by side in macOS share a row; a display below another starts a new row.
    /// Two displays share a row when their heights overlap by at least half of the smaller one. Rows run top to bottom, displays left to right.
    static func rows(_ screens: [ScreenSpec]) -> [[ScreenSpec]] {
        func sameRow(_ a: ScreenSpec, _ b: ScreenSpec) -> Bool {
            let overlap = min(a.originY + a.pointHeight, b.originY + b.pointHeight) - max(a.originY, b.originY)
            return overlap >= min(a.pointHeight, b.pointHeight) / 2
        }
        var rows: [[ScreenSpec]] = []
        for s in screens.sorted(by: { ($0.originY + $0.pointHeight, $1.originX) > ($1.originY + $1.pointHeight, $0.originX) }) {
            if let i = rows.firstIndex(where: { row in row.contains { sameRow($0, s) } }) { rows[i].append(s) } else { rows.append([s]) }
        }
        return rows.map { $0.sorted { $0.originX < $1.originX } }
    }
}

extension Dictionary where Key == String {
    /// The value for a display. At another resolution (another ID) the same display counts by name.
    public func forScreen(id: String, name: String) -> Value? {
        if let v = self[id] { return v }
        return first { $0.key != "*" && ScreenSpec.screenName(ofID: $0.key) == name }?.value
    }

    public func forScreen(_ s: ScreenSpec) -> Value? { forScreen(id: s.id, name: s.name) }
}

public enum VerticalAlign: String, Codable, CaseIterable, Sendable {
    case top, middle, bottom
}

/// The spread canvas in millimetres: displays laid out the way they sit on the desk, with a gap between them.
/// Displays side by side form a row, in macOS order; rows stack with the same gap and are centred on each other.
/// Origin top left, y down.
public struct CanvasLayout: Equatable, Sendable {
    public let screens: [ScreenSpec]
    public let size: CGSize
    public let rects: [String: CGRect]
    /// The lower edge of the canvas above the desk, in mm. Only for drawing.
    public let lift: CGFloat

    init(screens: [ScreenSpec], size: CGSize, rects: [String: CGRect], lift: CGFloat) {
        self.screens = screens; self.size = size; self.rects = rects; self.lift = lift
    }

    public init(screens: [ScreenSpec], gapMM: CGFloat = 18, align: VerticalAlign = .top) {
        let rows = ScreenSpec.rows(screens)
        var rects: [String: CGRect] = [:]
        var widths: [CGFloat] = [], heights: [CGFloat] = []
        for row in rows {
            let height = row.map(\.mm.height).max() ?? 0
            var x: CGFloat = 0
            for (i, s) in row.enumerated() {
                if i > 0 { x += gapMM }
                let y: CGFloat
                switch align {
                case .top: y = 0
                case .middle: y = (height - s.mm.height) / 2
                case .bottom: y = height - s.mm.height
                }
                rects[s.id] = CGRect(x: x, y: y, width: s.mm.width, height: s.mm.height)
                x += s.mm.width
            }
            widths.append(x); heights.append(height)
        }
        let width = widths.max() ?? 0
        var top: CGFloat = 0
        for (r, row) in rows.enumerated() {
            let shift = (width - widths[r]) / 2
            for s in row { if let rect = rects[s.id] { rects[s.id] = rect.offsetBy(dx: shift, dy: top) } }
            top += heights[r] + gapMM
        }
        self.screens = rows.flatMap { $0 }
        self.size = CGSize(width: width, height: max(0, top - gapMM))
        self.rects = rects
        self.lift = 0
    }
}

/// How a picture lies in its frame: offset in mm from the middle, zoom from "fill".
public struct Placement: Codable, Hashable, Sendable {
    public var offset: CGSize
    public var zoom: CGFloat

    public init(offset: CGSize = .zero, zoom: CGFloat = 1) {
        self.offset = offset; self.zoom = zoom
    }
}

/// mm per source pixel and the top left corner of the picture in the frame (clamped, so the frame is always filled).
private func fit(imagePx: CGSize, frameMM: CGSize, placement: Placement) -> (scale: CGFloat, origin: CGPoint, size: CGSize) {
    let s = max(frameMM.width / imagePx.width, frameMM.height / imagePx.height) * max(placement.zoom, 1)
    let img = CGSize(width: imagePx.width * s, height: imagePx.height * s)
    var o = CGPoint(x: (frameMM.width - img.width) / 2 + placement.offset.width,
                    y: (frameMM.height - img.height) / 2 + placement.offset.height)
    o.x = min(0, max(frameMM.width - img.width, o.x))
    o.y = min(0, max(frameMM.height - img.height, o.y))
    return (s, o, img)
}

/// The part of the source (in source pixels) under `targetMM` when the picture fills `frameMM`.
/// Spread: frame = canvas, target = rect of a display. Normal: frame = target = the display.
public func sourceRect(imagePx: CGSize, frameMM: CGSize, targetMM: CGRect, placement: Placement) -> CGRect {
    let f = fit(imagePx: imagePx, frameMM: frameMM, placement: placement)
    return CGRect(x: (targetMM.minX - f.origin.x) / f.scale, y: (targetMM.minY - f.origin.y) / f.scale,
                  width: targetMM.width / f.scale, height: targetMM.height / f.scale)
}

/// Where the whole source picture lies in the frame (mm).
public func imageFrameMM(imagePx: CGSize, frameMM: CGSize, placement: Placement) -> CGRect {
    let f = fit(imagePx: imagePx, frameMM: frameMM, placement: placement)
    return CGRect(origin: f.origin, size: f.size)
}

public enum Sharpness: String, Codable, Sendable {
    case sharp, soft, blurry
}

/// How many times the source is enlarged on this display. Sharp as long as it has 70% of the pixels, blurry under 40%.
public func sharpness(screenPx: CGSize, source: CGRect) -> (Double, Sharpness) {
    let factor = Double(screenPx.width / max(source.width, 0.0001))
    return (factor, 1 / factor >= sharpFrom ? .sharp : 1 / factor >= 0.4 ? .soft : .blurry)
}

/// The share of its own pixels a display needs to look sharp.
public let sharpFrom = 0.7

public extension Placement {
    /// Moves by `byMM`, clamped so the frame stays filled.
    func dragged(byMM d: CGSize, imagePx: CGSize, frameMM: CGSize) -> Placement {
        let s = max(frameMM.width / imagePx.width, frameMM.height / imagePx.height) * max(zoom, 1)
        let slackX = max(0, (imagePx.width * s - frameMM.width) / 2)
        let slackY = max(0, (imagePx.height * s - frameMM.height) / 2)
        var p = self
        p.offset = CGSize(width: min(slackX, max(-slackX, offset.width + d.width)),
                          height: min(slackY, max(-slackY, offset.height + d.height)))
        return p
    }
}

/// The physical size of a display: set by hand, then what the monitor itself says, then macOS, else an estimate (0.28 mm per point).
/// Some monitors send nonsense (16 x 9 mm), so their own size only counts within 5% of what macOS has.
public func resolveMM(reported: CGSize, points: CGSize, override: CGSize?, exact: CGSize? = nil) -> CGSize {
    if let o = override, o.width > 0, o.height > 0 { return o }
    if let e = exact, e.width > 0, e.height > 0 {
        let base = reported.width > 0 && reported.height > 0 ? reported : e
        if abs(e.width / base.width - 1) < 0.05, abs(e.height / base.height - 1) < 0.05 { return e }
    }
    if reported.width > 0, reported.height > 0 { return reported }
    return CGSize(width: points.width * 0.28, height: points.height * 0.28)
}

/// Turns millimetres on the desk or pixels of a picture (y down) into points on a display (y up), so that exactly `part` fills it.
/// Width and height each have their own scale: the pixels of a display are not always square.
public func filling(_ view: CGSize, with part: CGRect) -> CGAffineTransform {
    let x = view.width / part.width, y = view.height / part.height
    return CGAffineTransform(a: x, b: 0, c: 0, d: -y, tx: -part.minX * x, ty: part.maxY * y)
}
