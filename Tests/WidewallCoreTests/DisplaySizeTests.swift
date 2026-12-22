import CoreGraphics
import Foundation
import Testing
@testable import WidewallCore

private func bytes(_ hex: String) -> Data {
    Data(stride(from: 0, to: hex.count, by: 2).map { i in
        let a = hex.index(hex.startIndex, offsetBy: i)
        return UInt8(hex[a..<hex.index(a, offsetBy: 2)], radix: 16)!
    })
}
/// The first 128 bytes a 32-inch 4K monitor sends. macOS calls it 701.7 x 400.5 mm (not even 16:9), the monitor itself says 697 x 392.
private let monitor = bytes("00ffffffffffff001e6d9d5c15cd5b070523010380462878ea21a5aa534da6250e5054210800d1c0614045400101010101010101010108e80030f2705a80b0588a00b9882100001e" + String(repeating: "00", count: 56))

@Test func edidGivesTheExactSize() throws {
    let e = try #require(EDID(monitor))
    #expect(e.vendor == 7789 && e.model == 23709 && e.serial == 123456789)
    #expect(e.mm == CGSize(width: 697, height: 392))
}

@Test func edidWithoutTimingOrTooShortIsNothing() {
    #expect(EDID(Data([0, 255, 255])) == nil)
    var other = monitor; other[0] = 7
    #expect(EDID(other) == nil)
    var noTiming = monitor; noTiming[54] = 0; noTiming[55] = 0
    #expect(EDID(noTiming) == nil)
}

@Test func exactSizeWinsOnlyWhenItIsPlausible() {
    let macOS = CGSize(width: 701.7, height: 400.5), points = CGSize(width: 1920, height: 1080)
    #expect(resolveMM(reported: macOS, points: points, override: nil, exact: CGSize(width: 697, height: 392)) == CGSize(width: 697, height: 392))
    // Some TVs put the aspect ratio (16 x 9) or another nonsense size there.
    #expect(resolveMM(reported: macOS, points: points, override: nil, exact: CGSize(width: 160, height: 90)) == macOS)
    #expect(resolveMM(reported: .zero, points: points, override: nil, exact: CGSize(width: 697, height: 392)) == CGSize(width: 697, height: 392))
    #expect(resolveMM(reported: macOS, points: points, override: CGSize(width: 1, height: 2), exact: CGSize(width: 697, height: 392)) == CGSize(width: 1, height: 2))
}
