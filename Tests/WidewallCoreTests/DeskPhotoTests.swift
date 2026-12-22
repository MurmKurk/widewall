import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Testing
@testable import WidewallCore

// A simulated phone: displays in 3D with the codes Widewall shows, seen from anywhere, with noise and blur.
private typealias V = SIMD3<Double>
private func cross(_ a: V, _ b: V) -> V { V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
private func dot(_ a: V, _ b: V) -> Double { (a * b).sum() }
private func unit(_ a: V) -> V { a / dot(a, a).squareRoot() }

private struct Shown { var mm: CGSize; var px: CGSize; var origin: CGPoint /* top left, y down */; var toe = 0.0 }

private func photo(_ displays: [Shown], eye: V, look: V, focal: Double, noise: Double, blur: Double) throws -> CGImage {
    let size = CGSize(width: 4032, height: 3024), ctx = CIContext()
    func project(_ p: V) -> CGPoint {
        let f = unit(look - eye), r = unit(cross(f, V(0, 1, 0))), u = cross(r, f), q = p - eye, z = dot(q, f)
        return CGPoint(x: size.width / 2 + focal * dot(q, r) / z, y: size.height / 2 + focal * dot(q, u) / z)
    }
    var out = CIImage(color: CIColor(red: 0.55, green: 0.52, blue: 0.5)).cropped(to: CGRect(origin: .zero, size: size))
    for (i, d) in displays.enumerated() {
        let p = CIFilter.perspectiveTransform()
        p.inputImage = CIImage(cgImage: try #require(DeskPhoto.codes(display: i, px: d.px, mm: d.mm)))
        func at(_ x: Double, _ y: Double) -> V {
            let e = d.mm.width - x, a = d.toe * .pi / 180   // a turned display pivots on its right edge
            return V(d.origin.x + d.mm.width - e * cos(a), -(d.origin.y + y), e * sin(a))
        }
        p.topLeft = project(at(0, 0)); p.topRight = project(at(d.mm.width, 0))
        p.bottomLeft = project(at(0, d.mm.height)); p.bottomRight = project(at(d.mm.width, d.mm.height))
        out = try #require(p.outputImage).composited(over: out)
    }
    if blur > 0 { out = out.clampedToExtent().applyingGaussianBlur(sigma: blur) }
    if noise > 0 {
        let v = { (x: Double, y: Double, z: Double) in CIVector(x: x, y: y, z: z, w: 0) }
        out = CIFilter.randomGenerator().outputImage!.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": v(noise, 0, 0), "inputGVector": v(0, noise, 0), "inputBVector": v(0, 0, noise), "inputAVector": v(0, 0, 0),
        ]).applyingFilter("CIAdditionCompositing", parameters: ["inputBackgroundImage": out])
    }
    return try #require(ctx.createCGImage(out, from: CGRect(origin: .zero, size: size)))
}

private let wide = Shown(mm: CGSize(width: 800, height: 335), px: CGSize(width: 2560, height: 1080), origin: CGPoint(x: 0, y: 41.7))
private let fine = Shown(mm: CGSize(width: 697, height: 392), px: CGSize(width: 3840, height: 2160), origin: CGPoint(x: 823.4, y: 0))

/// Real desk: gap 23.4 mm, the wide one hangs 41.7 mm lower. One handheld photo has to find both within 2 mm.
@Test(arguments: [(V(760, -200, 1500), V(760, -200, 0), 0.0, 2900.0, 0.0, 0.0), (V(300, -420, 1300), V(700, -200, 0), 0, 2700, 0.06, 1.2),
                  (V(760, -150, 1500), V(740, -200, 0), 12, 2800, 0.06, 1.2)])
private func onePhotoMeasuresTheDesk(eye: V, look: V, toe: Double, focal: Double, noise: Double, blur: Double) throws {
    var w = wide; w.toe = toe
    let img = try photo([w, fine], eye: eye, look: look, focal: focal, noise: noise, blur: blur)
    let spots = try DeskPhoto.measure(img, sizes: [wide.mm, fine.mm])
    #expect(abs(spots[1].x - spots[0].x - wide.mm.width - 23.4) < 2, "gap \(spots[1].x - spots[0].x - wide.mm.width)")
    #expect(abs(spots[0].y - spots[1].y - 41.7) < 2, "height \(spots[0].y - spots[1].y)")
}

@Test func threeDisplaysWithOneAbove() throws {
    let top = Shown(mm: CGSize(width: 597, height: 336), px: CGSize(width: 2560, height: 1440), origin: CGPoint(x: 850, y: -360))
    let img = try photo([wide, fine, top], eye: V(780, 60, 1900), look: V(760, -60, 0), focal: 2700, noise: 0.03, blur: 0.8)
    let p = try DeskPhoto.measure(img, sizes: [wide.mm, fine.mm, top.mm])
    #expect(abs(p[1].x - p[0].x - 823.4) < 2.5 && abs(p[1].y - p[0].y + 41.7) < 2.5)
    #expect(abs(p[2].x - p[1].x - 26.6) < 2.5 && abs(p[2].y - p[1].y + 360) < 2.5)
}

@Test func photoWithoutADisplaySaysWhichOne() throws {
    let img = try photo([wide], eye: V(400, -200, 1200), look: V(400, -200, 0), focal: 2700, noise: 0, blur: 0)
    #expect(throws: DeskPhoto.Problem.notVisible([1])) { try DeskPhoto.measure(img, sizes: [wide.mm, fine.mm]) }
}

@Test func measuredPlacesGoIntoTheSetup() {
    let a = ScreenSpec(id: "a", name: "a", px: wide.px, mm: wide.mm, originX: 0, isMain: true), b = ScreenSpec(id: "b", name: "b", px: fine.px, mm: fine.mm, originX: 2560, isMain: false)
    var s = Setup(name: "x", screens: [a, b])
    let base = s.frames["b"]!.minY
    s.place([("a", CGPoint(x: 0, y: 41.7)), ("b", CGPoint(x: 823.4, y: 0))])
    #expect(abs(s.seams[0].gap - 23.4) < 0.001)
    // The top edges differ by what the photo showed, and the highest display keeps its height above the desk.
    #expect(abs(s.frames["b"]!.maxY - s.frames["a"]!.maxY - 41.7) < 0.001)
    #expect(abs(s.frames["b"]!.minY - base) < 0.001)
}
