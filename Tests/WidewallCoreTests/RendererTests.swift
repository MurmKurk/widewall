import Foundation
import CoreGraphics
import ImageIO
import Testing
@testable import WidewallCore

@Test func cropAndScale() throws {
    let d = tempDir(); let src = d.appendingPathComponent("rb.png"), out = d.appendingPathComponent("out.png")
    makePNG(src, 400, 200) { x in x < 200 ? (255, 0, 0) : (0, 0, 255) }
    try Renderer.render(source: src, crop: CGRect(x: 200, y: 0, width: 200, height: 200), outputPx: .init(width: 100, height: 100), to: out)
    #expect(try Renderer.imageSize(out) == CGSize(width: 100, height: 100))
    let p = pixel(out, 50, 50)
    #expect(p.2 > 240 && p.0 < 15)
    #expect(!FileManager.default.fileExists(atPath: out.path + ".tmp"))
}

@Test func leftHalfStaysRed() throws {
    let d = tempDir(); let src = d.appendingPathComponent("rb.png"), out = d.appendingPathComponent("out.png")
    makePNG(src, 400, 200) { x in x < 200 ? (255, 0, 0) : (0, 0, 255) }
    try Renderer.render(source: src, crop: CGRect(x: 0, y: 0, width: 150, height: 200), outputPx: .init(width: 300, height: 400), to: out)
    let p = pixel(out, 150, 200)
    #expect(p.0 > 240 && p.2 < 15)
}

@Test func keepsDisplayP3Profile() throws {
    let d = tempDir(); let src = d.appendingPathComponent("p3.png"), out = d.appendingPathComponent("out.png")
    makePNG(src, 64, 64, space: CGColorSpace(name: CGColorSpace.displayP3)!)
    try Renderer.render(source: src, crop: CGRect(x: 0, y: 0, width: 64, height: 64), outputPx: .init(width: 32, height: 32), to: out)
    let s = CGImageSourceCreateWithURL(out as CFURL, nil)!
    let img = CGImageSourceCreateImageAtIndex(s, 0, nil)!
    let name = (img.colorSpace?.name as String?) ?? ""
    #expect(name.contains("P3"))
}

@Test func hugeSourceIsFast() throws {
    let d = tempDir(); let src = d.appendingPathComponent("huge.png"), out = d.appendingPathComponent("out.png")
    makePNG(src, 16000, 4500) { x in (UInt8(x % 256), 80, 160) }
    let clock = ContinuousClock()
    let t = try clock.measure {
        try Renderer.render(source: src, crop: CGRect(x: 8000, y: 900, width: 4719, height: 2694), outputPx: .init(width: 3840, height: 2160), to: out)
    }
    #expect(t < .seconds(3), "duurde \(t)")
    #expect(try Renderer.imageSize(out) == CGSize(width: 3840, height: 2160))
}

@Test func strongDownscaleUsesSmallDecode() throws {
    let d = tempDir(); let src = d.appendingPathComponent("big.png"), out = d.appendingPathComponent("out.png")
    makePNG(src, 8000, 2000) { x in x < 4000 ? (255, 0, 0) : (0, 0, 255) }
    try Renderer.render(source: src, crop: CGRect(x: 4000, y: 0, width: 4000, height: 2000), outputPx: .init(width: 400, height: 200), to: out)
    let p = pixel(out, 200, 100)
    #expect(p.2 > 240 && p.0 < 15)
}

@Test func exifOrientationIsAppliedOnFullDecode() throws {
    // Ruwe pixels: links rood, rechts blauw. Oriëntatie 3 (180°) laat links blauw zien.
    let dir = tempDir(), png = dir.appendingPathComponent("raw.png"), jpg = dir.appendingPathComponent("gedraaid.jpg")
    makePNG(png, 400, 200) { x in x < 200 ? (220, 20, 20) : (20, 20, 220) }
    let src = CGImageSourceCreateWithURL(png as CFURL, nil)!
    let dest = CGImageDestinationCreateWithURL(jpg as CFURL, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImageFromSource(dest, src, 0, [kCGImagePropertyOrientation: 3] as CFDictionary)
    #expect(CGImageDestinationFinalize(dest))
    let out = dir.appendingPathComponent("out.png")
    // Output as large as the source: the full decode path.
    try Renderer.render(source: jpg, crop: CGRect(x: 0, y: 0, width: 400, height: 200), outputPx: CGSize(width: 400, height: 200), to: out)
    let left = pixel(out, 50, 100)
    #expect(left.2 > 150 && left.0 < 80, "the left side should be blue, it is \(left)")
}

/// The app stays open for weeks. vImage kept 80 MB per change on macOS 27: 1 GB an hour with a rotation every five minutes.
@Test func changingWallpapersLeavesNoMemoryBehind() async throws {
    let d = tempDir(), src = d.appendingPathComponent("big.png")
    makePNG(src, 6016, 3614) { x in (UInt8(x % 256), 80, 160) }
    let before = footprint()
    for _ in 1...6 {
        try Renderer.render(source: src, crop: CGRect(x: 0, y: 115, width: 6016, height: 3384), outputPx: .init(width: 3840, height: 2160), to: d.appendingPathComponent("a.png"))
        try Renderer.render(source: src, crop: CGRect(x: 0, y: 547, width: 6016, height: 2519), outputPx: .init(width: 2560, height: 1080), to: d.appendingPathComponent("b.png"))
    }
    // Other tests run at the same time: give their memory a moment to go.
    for _ in 1...50 where footprint() - before > 200_000_000 { try await Task.sleep(for: .milliseconds(100)) }
    #expect(footprint() - before < 200_000_000, "\((footprint() - before) / 1_000_000) MB stayed behind")
}

/// A picture that already has the size of the display must arrive untouched.
@Test func sameSizeKeepsEveryPixel() throws {
    let d = tempDir(), src = d.appendingPathComponent("fine.png"), out = d.appendingPathComponent("out.png")
    makePNG(src, 300, 100) { x in x % 2 == 0 ? (250, 10, 90) : (5, 200, 30) }
    try Renderer.render(source: src, crop: CGRect(x: 20, y: 10, width: 200, height: 80), outputPx: .init(width: 200, height: 80), to: out)
    #expect(pixel(out, 100, 40) == (250, 10, 90))
    #expect(pixel(out, 101, 40) == (5, 200, 30))
}

/// HDR pictures come in a color space that a normal 8 bit picture cannot have.
@Test func hdrPictureBecomesANormalOne() throws {
    let d = tempDir(), src = d.appendingPathComponent("hdr.exr"), out = d.appendingPathComponent("out.png")
    let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
    let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 16, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, bitmapInfo: info)!
    ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    let dest = CGImageDestinationCreateWithURL(src as CFURL, "com.ilm.openexr-image" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    #expect(CGImageDestinationFinalize(dest))
    try Renderer.render(source: src, crop: CGRect(x: 0, y: 0, width: 64, height: 64), outputPx: .init(width: 32, height: 32), to: out)
    let p = pixel(out, 16, 16)
    #expect(p.0 > 240 && p.1 < 15 && p.2 < 15, "red became \(p)")
}
