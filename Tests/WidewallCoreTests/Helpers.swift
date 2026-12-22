import Foundation
import CoreGraphics
import Testing

func expectClose(_ a: CGRect, _ b: CGRect, _ tol: CGFloat, sourceLocation: SourceLocation = #_sourceLocation) {
    let ok = abs(a.minX - b.minX) <= tol && abs(a.minY - b.minY) <= tol
        && abs(a.width - b.width) <= tol && abs(a.height - b.height) <= tol
    #expect(ok, "\(a) is not \(b) (±\(tol))", sourceLocation: sourceLocation)
}

/// Deterministic RNG for the shuffle tests (SplitMix64).
struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

func tempDir() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("widewall-test-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

/// What the test process holds in memory now, in bytes, the way Activity Monitor counts it.
func footprint() -> Int {
    var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return Int(info.phys_footprint)
}

import ImageIO
import UniformTypeIdentifiers

/// Writes a PNG of w×h; `color(x)` gives RGB (0...255) per column.
func makePNG(_ url: URL, _ w: Int, _ h: Int, space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!,
             color: (Int) -> (UInt8, UInt8, UInt8) = { _ in (128, 128, 128) }) {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let row = UnsafeMutablePointer<UInt8>.allocate(capacity: w * 4); defer { row.deallocate() }
    for x in 0..<w { let c = color(x); row[x*4] = c.0; row[x*4+1] = c.1; row[x*4+2] = c.2; row[x*4+3] = 255 }
    let base = ctx.data!.assumingMemoryBound(to: UInt8.self)
    for y in 0..<h { memcpy(base + y * ctx.bytesPerRow, row, w * 4) }
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
}

/// RGB of one pixel of a picture file (in the color space of the file itself, without color management).
func pixel(_ url: URL, _ x: Int, _ y: Int) -> (Int, Int, Int) {
    let src = CGImageSourceCreateWithURL(url as CFURL, nil)!
    let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
    let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: img.colorSpace!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    let p = ctx.data!.assumingMemoryBound(to: UInt8.self) + (img.height - 1 - y) * ctx.bytesPerRow + x * 4
    return (Int(p[0]), Int(p[1]), Int(p[2]))
}
