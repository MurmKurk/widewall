import Foundation
import Testing
@testable import WidewallCore

private func hex(_ c: RGB) -> String { String(format: "#%02X%02X%02X", Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded())) }

/// The exact colours of the design, light and dark.
@Test(arguments: [(275.0, "#4C55BC", "#A9B8FF"), (36, "#AB3511", "#FCA48C"), (205, "#007A8E", "#56D2DF"),
                  (328, "#913990", "#E4A4E2"), (165, "#007D4B", "#73D4AC"), (12, "#AA2E4A", "#FCA0AB")])
func accentMatchesTheDesign(hue: Double, light: String, dark: String) {
    #expect(hex(accent(hue: hue, dark: false)) == light)
    #expect(hex(accent(hue: hue, dark: true)) == dark)
}

@Test func textOnTheAccentIsAlwaysReadable() {
    for hue in stride(from: 0.0, to: 360, by: 3) {
        #expect(contrast(accent(hue: hue, dark: false), RGB(1, 1, 1)) >= 4.5, "light \(hue)")
        #expect(contrast(accent(hue: hue, dark: true), RGB(20 / 255, 22 / 255, 26 / 255)) >= 4.5, "dark \(hue)")
    }
}

private func pixels(_ list: [(RGB, Int)]) -> [UInt8] {
    list.flatMap { c, n in (0..<n).flatMap { _ in [UInt8(c.r * 255), UInt8(c.g * 255), UInt8(c.b * 255), 255] } }
}

@Test func theStrongestColourWinsNotTheLargestSurface() throws {
    // 80 dull brown-grey pixels against 20 bright blue ones: the eye sees blue.
    let h = try #require(strongestHue(rgba: pixels([(RGB(0.42, 0.40, 0.37), 80), (RGB(0.15, 0.30, 0.95), 20)])))
    #expect(abs(h - 266) < 8)
}

@Test func aFewStrayPixelsDoNotDecide() throws {
    let h = try #require(strongestHue(rgba: pixels([(RGB(0.2, 0.45, 0.75), 97), (RGB(1, 0.1, 0.1), 3)])))
    #expect(h > 230 && h < 270)
}

@Test func greyPictureHasNoHue() {
    #expect(strongestHue(rgba: pixels([(RGB(0.5, 0.5, 0.5), 60), (RGB(0.1, 0.1, 0.1), 40)])) == nil)
}
