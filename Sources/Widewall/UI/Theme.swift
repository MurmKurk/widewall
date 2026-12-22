import AppKit
import SwiftUI
import WidewallCore

/// Colors from the Widewall design: gray, black and white. The wallpaper brings the rest.
/// Every value is a light/dark pair, so views never check the color scheme themselves.
enum Theme {
    private static func ns(_ rgb: UInt32, _ alpha: CGFloat) -> NSColor {
        NSColor(srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: alpha)
    }
    static func dynamic(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }
    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color { dynamic(ns(light, 1), ns(dark, 1)) }
    private static func overlay(_ light: CGFloat, _ dark: CGFloat) -> Color { dynamic(ns(0x14161A, light), ns(0xFFFFFF, dark)) }

    static let wall = pair(0xDDE0E4, 0x17191C)
    static let desk = pair(0xCDD1D5, 0x101113)
    static let panel = pair(0xF5F6F7, 0x212428)
    static let raise = pair(0xFFFFFF, 0x34383D)
    /// Raise on top of Fill: in dark those two are the same gray.
    static let raiseOnFill = pair(0xFFFFFF, 0x545A61)
    static let knob = pair(0xFFFFFF, 0xC4C9CF)
    static let ink = pair(0x14161A, 0xF4F5F6)
    static let ink2 = pair(0x4E545C, 0xAEB4BB)
    /// Text on ink.
    static let onInk = pair(0xFFFFFF, 0x14161A)
    static let line = overlay(0.14, 0.13)
    static let fill = overlay(0.07, 0.09)
    static let fill2 = overlay(0.12, 0.16)
    /// "Soft": an image that is a little too small for a display. 6.7:1 on Panel in light, 8.9:1 in dark.
    static let soft = pair(0x8A4300, 0xFFB45C)
    /// "Blurry": far too small, and errors. 6.9:1 in light, 7.3:1 in dark.
    static let blurry = pair(0xA61B1B, 0xFF9389)

    /// Foot of a stand, top to bottom.
    static let metal = LinearGradient(stops: [.init(color: pair(0xE9ECEF, 0x8A9097), location: 0), .init(color: pair(0xA7ADB4, 0x4A4F56), location: 0.6),
                                              .init(color: pair(0x7E858C, 0x2D3136), location: 1)], startPoint: .top, endPoint: .bottom)
    /// Neck of a stand, a round tube: left to right.
    static let tube = LinearGradient(stops: [.init(color: pair(0x7C838A, 0x2A2E32), location: 0), .init(color: pair(0xD3D7DB, 0x6C737A), location: 0.34),
                                             .init(color: pair(0xB2B8BE, 0x4C5258), location: 0.62), .init(color: pair(0x6E757C, 0x24272B), location: 1)],
                                     startPoint: .leading, endPoint: .trailing)
    static let bezel = LinearGradient(stops: [.init(color: Color(nsColor: ns(0x2B2E32, 1)), location: 0), .init(color: Color(nsColor: ns(0x08090A, 1)), location: 0.22),
                                              .init(color: Color(nsColor: ns(0x050506, 1)), location: 0.8), .init(color: Color(nsColor: ns(0x1B1D20, 1)), location: 1)],
                                      startPoint: UnitPoint(x: 0.33, y: 0), endPoint: UnitPoint(x: 0.67, y: 1))

    /// Hanken Grotesk, weight 600: for the name of a wallpaper and the big headlines. The rest of the app is the system font.
    /// Falls back to the system font by itself if the file is missing.
    static func display(_ size: CGFloat) -> Font { .custom("Hanken Grotesk", size: size).weight(.semibold) }

    static let body = Font.system(size: 13)
    static let strong = Font.system(size: 13, weight: .semibold)
    static let small = Font.system(size: 12)

    static func level(_ l: Sharpness) -> Color { switch l { case .sharp: ink; case .soft: soft; case .blurry: blurry } }
}

/// The one colour of the app. It comes from the wallpaper on the stage and only marks what is picked or dragged.
struct Accent: Equatable {
    var hue: Double?

    var fill: Color {
        guard let hue else { return Theme.ink }
        return Theme.dynamic(Self.ns(accent(hue: hue, dark: false)), Self.ns(accent(hue: hue, dark: true)))
    }
    var text: Color { Theme.onInk }

    private static func ns(_ c: RGB) -> NSColor { NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1) }
}

extension EnvironmentValues {
    @Entry var accent = Accent()
}
