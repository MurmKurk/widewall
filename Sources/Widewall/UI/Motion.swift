import SwiftUI

/// The only place with animation values. Everything can be interrupted halfway and leaves the way it came in.
/// With Reduce Motion on, nothing moves: changes only fade.
enum Motion {
    /// The one curve of the design: leaves fast, lands softly. Used for everything that moves.
    static func curve(_ duration: Double) -> Animation { .timingCurve(0.22, 0.9, 0.24, 1, duration: duration) }
    /// Default move. A mode change (Normal to Spread) takes 0.5 s, see `mode`.
    static let move: Animation = curve(0.4)
    static let mode: Animation = curve(0.5)
    static let fade: Animation = .easeOut(duration: 0.18)

    static func move(reduce: Bool) -> Animation { reduce ? fade : move }
}
