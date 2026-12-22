import Foundation

public struct RGB: Equatable, Hashable, Sendable {
    public var r, g, b: Double
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
}

private func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
private func gamma(_ v: Double) -> Double { let c = min(1, max(0, v)); return c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055 }

/// WCAG contrast between two colours, 1 to 21.
public func contrast(_ a: RGB, _ b: RGB) -> Double {
    func luminance(_ c: RGB) -> Double { 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b) }
    let (x, y) = (luminance(a), luminance(b))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

/// The accent of the app in the hue of the wallpaper: oklch(.5 .16 h) in light, oklch(.8 .11 h) in dark.
/// Same lightness for every hue, so text on it is always readable.
public func accent(hue: Double, dark: Bool) -> RGB {
    let (l, c) = dark ? (0.8, 0.11) : (0.5, 0.16)
    let a = c * cos(hue * .pi / 180), b = c * sin(hue * .pi / 180)
    let L = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
    let M = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
    let S = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
    return RGB(gamma(4.0767416621 * L - 3.3077115913 * M + 0.2309699292 * S),
               gamma(-1.2684380046 * L + 2.6097574011 * M - 0.3413193965 * S),
               gamma(-0.0041960863 * L - 0.7034186147 * M + 1.7076147010 * S))
}

/// The hue (degrees, oklch) that stands out most in a small RGBA picture. nil for a picture without colour.
/// Colourful pixels count more than large dull surfaces, a handful of stray pixels does not decide.
public func strongestHue(rgba: [UInt8]) -> Double? {
    var bins = [(w: Double, a: Double, b: Double)](repeating: (0, 0, 0), count: 36)
    let count = rgba.count / 4
    guard count > 0 else { return nil }
    for i in 0..<count {
        let r = linear(Double(rgba[i * 4]) / 255), g = linear(Double(rgba[i * 4 + 1]) / 255), b = linear(Double(rgba[i * 4 + 2]) / 255)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let w = A * A + B * B
        let h = atan2(B, A) * 180 / .pi
        let k = Int((h < 0 ? h + 360 : h) / 10) % 36
        bins[k].w += w; bins[k].a += A * w; bins[k].b += B * w
    }
    guard bins.reduce(0, { $0 + $1.w }) / Double(count) > 0.0001 else { return nil }
    func around(_ k: Int) -> [Int] { [(k + 35) % 36, k, (k + 1) % 36] }
    let best = (0..<36).max { x, y in around(x).reduce(0) { $0 + bins[$1].w } < around(y).reduce(0) { $0 + bins[$1].w } }!
    let a = around(best).reduce(0) { $0 + bins[$1].a }, b = around(best).reduce(0) { $0 + bins[$1].b }
    let h = atan2(b, a) * 180 / .pi
    return h < 0 ? h + 360 : h
}
