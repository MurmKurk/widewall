import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Vision

/// Measures how the displays stand from one photo. Every display shows four codes of a known size in mm;
/// from their corners follows how each display lies in the photo, and so how far apart they really are.
public enum DeskPhoto {
    public enum Problem: LocalizedError, Equatable {
        /// These displays (index) are not or hardly in the photo.
        case notVisible([Int])
        case unclear
        public var errorDescription: String? {
            switch self {
            case .notVisible: "Not every display is in the photo. Take one step back and try again."
            case .unclear: "The photo is not clear enough to measure. Hold still, straight in front of the displays."
            }
        }
    }

    /// Where the four codes sit on a display, in mm from the top left.
    static func spots(_ mm: CGSize) -> [CGRect] {
        let side = min(110, min(mm.width, mm.height) * 0.3), inset = side / 5
        return [inset, mm.height - inset - side].flatMap { y in
            [inset, mm.width - inset - side].map { x in CGRect(x: x, y: y, width: side, height: side) }
        }
    }

    /// A white display-size picture with the four codes.
    public static func codes(display: Int, px: CGSize, mm: CGSize) -> CGImage? {
        guard let c = CGContext(data: nil, width: Int(px.width), height: Int(px.height), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(origin: .zero, size: px))
        c.interpolationQuality = .none
        let kx = px.width / mm.width, ky = px.height / mm.height, ci = CIContext()
        for (i, r) in spots(mm).enumerated() {
            let f = CIFilter.qrCodeGenerator()
            f.message = Data("ww:\(display):\(i)".utf8); f.correctionLevel = "H"
            // The generator adds one white module around the code; without it the corners are exact.
            guard let o = f.outputImage, let code = ci.createCGImage(o, from: o.extent.insetBy(dx: 1, dy: 1)) else { return nil }
            c.draw(code, in: CGRect(x: r.minX * kx, y: px.height - r.maxY * ky, width: r.width * kx, height: r.height * ky))
        }
        return c.makeImage()
    }

    /// The corners of every code in the photo (pixels, y down). Vision misses small codes in a large photo, so it also looks at overlapping parts.
    private static func find(_ photo: CGImage, count: Int) throws -> [String: [CGPoint]] {
        let full = CGRect(x: 0, y: 0, width: photo.width, height: photo.height)
        let w = full.width * 0.45, h = full.height * 0.45
        let parts = [0, 0.275, 0.55].flatMap { y in [0, 0.275, 0.55].map { x in CGRect(x: x * full.width, y: y * full.height, width: w, height: h).integral } }
        var found: [String: [CGPoint]] = [:]
        for part in [full] + parts where found.count < count {
            guard let image = photo.cropping(to: part) else { continue }
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            try VNImageRequestHandler(cgImage: image).perform([request])
            for o in request.results ?? [] {
                guard let text = o.payloadStringValue, text.hasPrefix("ww:"), found[text] == nil else { continue }
                found[text] = [o.topLeft, o.topRight, o.bottomLeft, o.bottomRight].map {
                    CGPoint(x: part.minX + $0.x * part.width, y: part.minY + (1 - $0.y) * part.height)
                }
            }
        }
        return found
    }

    /// The top left corner of every display in mm (y down), seen from the first one. `sizes` in the order of the codes; the photo upright.
    public static func measure(_ photo: CGImage, sizes: [CGSize]) throws -> [CGPoint] {
        let found = try find(photo, count: sizes.count * 4)
        var seen = [(mm: [CGPoint], photo: [CGPoint])](repeating: ([], []), count: sizes.count)
        for d in sizes.indices {
            for (i, r) in spots(sizes[d]).enumerated() {
                guard let corners = found["ww:\(d):\(i)"] else { continue }
                seen[d].mm += [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)]
                // Around one: better conditioned than thousands of pixels.
                seen[d].photo += corners.map { CGPoint(x: $0.x / CGFloat(photo.width), y: $0.y / CGFloat(photo.width)) }
            }
        }
        // Three of the four codes per display: two on one side say too little about the other side.
        let missing = sizes.indices.filter { seen[$0].mm.count < 12 }
        guard missing.isEmpty else { throw Problem.notVisible(missing) }

        let toPhoto = seen.map { homography($0.mm, $0.photo) }, toMM = seen.map { homography($0.photo, $0.mm) }
        for i in sizes.indices {
            let error = zip(seen[i].mm, seen[i].photo).map { hypot(apply(toMM[i], $1).x - $0.x, apply(toMM[i], $1).y - $0.y) }.max() ?? 0
            guard error < 6 else { throw Problem.unclear }
        }
        func corners(_ s: CGSize) -> [CGPoint] { [.zero, CGPoint(x: s.width, y: 0), CGPoint(x: 0, y: s.height), CGPoint(x: s.width, y: s.height)] }
        /// How far display `b` lies from `a`, in the plane of `a`, by the two corners of `b` nearest to `a`.
        func shift(_ a: Int, _ b: Int) -> CGVector {
            let mid = CGPoint(x: sizes[a].width / 2, y: sizes[a].height / 2)
            let near = corners(sizes[b]).map { ($0, apply(toMM[a], apply(toPhoto[b], $0))) }
                .sorted { hypot($0.1.x - mid.x, $0.1.y - mid.y) < hypot($1.1.x - mid.x, $1.1.y - mid.y) }.prefix(2)
            return CGVector(dx: near.map { $0.1.x - $0.0.x }.reduce(0, +) / 2, dy: near.map { $0.1.y - $0.0.y }.reduce(0, +) / 2)
        }
        /// Both ways averaged: a display turned towards you is measured too wide in one plane and too narrow in the other.
        func offset(_ a: Int, _ b: Int) -> CGVector {
            let there = shift(a, b), back = shift(b, a)
            return CGVector(dx: (there.dx - back.dx) / 2, dy: (there.dy - back.dy) / 2)
        }
        /// The open space between two displays, by that offset.
        func space(_ a: Int, _ b: Int) -> CGFloat {
            let d = offset(a, b)
            return hypot(max(0, d.dx - sizes[a].width, -d.dx - sizes[b].width), max(0, d.dy - sizes[a].height, -d.dy - sizes[b].height))
        }
        // From the first display to its nearest neighbour, and on from there: displays right next to each other measure best.
        var place: [Int: CGPoint] = [0: .zero]
        while place.count < sizes.count {
            let links = place.keys.flatMap { a in sizes.indices.filter { place[$0] == nil }.map { (a: a, b: $0, space: space(a, $0)) } }
            let link = links.min { $0.space < $1.space }!, d = offset(link.a, link.b), from = place[link.a]!
            place[link.b] = CGPoint(x: from.x + d.dx, y: from.y + d.dy)
        }
        return sizes.indices.map { place[$0]! }
    }

    private static func apply(_ h: [CGFloat], _ p: CGPoint) -> CGPoint {
        let w = h[6] * p.x + h[7] * p.y + 1
        return CGPoint(x: (h[0] * p.x + h[1] * p.y + h[2]) / w, y: (h[3] * p.x + h[4] * p.y + h[5]) / w)
    }

    /// The perspective that maps `from` onto `to`, least squares over all points.
    private static func homography(_ from: [CGPoint], _ to: [CGPoint]) -> [CGFloat] {
        var m = [[CGFloat]](repeating: [CGFloat](repeating: 0, count: 9), count: 8)
        for (p, q) in zip(from, to) {
            for (row, t) in [([p.x, p.y, 1, 0, 0, 0, -q.x * p.x, -q.x * p.y], q.x), ([0, 0, 0, p.x, p.y, 1, -q.y * p.x, -q.y * p.y], q.y)] {
                for i in 0..<8 { for j in 0..<8 { m[i][j] += row[i] * row[j] }; m[i][8] += row[i] * t }
            }
        }
        for i in 0..<8 {
            m.swapAt(i, (i..<8).max { abs(m[$0][i]) < abs(m[$1][i]) }!)
            for j in 0..<8 where j != i {
                let f = m[j][i] / m[i][i]
                for k in i..<9 { m[j][k] -= f * m[i][k] }
            }
        }
        return (0..<8).map { m[$0][8] / m[$0][$0] }
    }
}
