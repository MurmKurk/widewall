import Foundation

/// The last 20 wallpapers that were set, for "previous".
public struct History: Codable, Equatable, Sendable {
    public private(set) var items: [UUID] = []
    public static let limit = 20
    public init() {}

    public mutating func push(_ id: UUID) {
        items.removeAll { $0 == id }
        items.append(id)
        if items.count > Self.limit { items.removeFirst(items.count - Self.limit) }
    }

    /// Takes the current one off and gives the one before it. nil when there is none.
    public mutating func back() -> UUID? {
        guard items.count >= 2 else { return nil }
        items.removeLast()
        return items.last
    }
}

/// "Never show again": marks it and takes it out of every rotation.
public func markNever(_ id: UUID, library: inout [Wallpaper], rotations: inout [Rotation]) {
    if let i = library.firstIndex(where: { $0.id == id }) { library[i].never = true }
    for i in rotations.indices { rotations[i].items.removeAll { $0 == id } }
}

/// A shortcut like "⌃⌥⌘→": Carbon key code and modifiers.
public struct HotkeySpec: Equatable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32

    static let mods: [Character: UInt32] = ["⌘": 256, "⇧": 512, "⌥": 2048, "⌃": 4096]
    static let keys: [String: UInt32] = [
        "→": 0x7C, "←": 0x7B, "↓": 0x7D, "↑": 0x7E, "SPACE": 0x31, "⌫": 0x33,
        "A": 0x00, "S": 0x01, "D": 0x02, "F": 0x03, "H": 0x04, "G": 0x05, "Z": 0x06, "X": 0x07, "C": 0x08, "V": 0x09,
        "B": 0x0B, "Q": 0x0C, "W": 0x0D, "E": 0x0E, "R": 0x0F, "Y": 0x10, "T": 0x11, "1": 0x12, "2": 0x13, "3": 0x14,
        "4": 0x15, "6": 0x16, "5": 0x17, "9": 0x19, "7": 0x1A, "8": 0x1C, "0": 0x1D, "O": 0x1F, "U": 0x20, "I": 0x22,
        "P": 0x23, "L": 0x25, "J": 0x26, "K": 0x28, "N": 0x2D, "M": 0x2E,
    ]

    /// The other way round: a recorded key press as text ("⌃⌥⌘→"). nil without a modifier or for a key we cannot register.
    public static func format(keyCode: UInt32, modifiers: UInt32) -> String? {
        guard let key = keys.first(where: { $0.value == keyCode })?.key else { return nil }
        let symbols = [("⌃", UInt32(4096)), ("⌥", 2048), ("⇧", 512), ("⌘", 256)].filter { modifiers & $0.1 != 0 }.map(\.0).joined()
        // Shift alone is how you type a capital.
        return modifiers & ~512 == 0 ? nil : symbols + key
    }

    public static func parse(_ s: String) -> HotkeySpec? {
        var m: UInt32 = 0
        var rest = Substring(s)
        while let c = rest.first, let v = mods[c] { m |= v; rest = rest.dropFirst() }
        guard m & ~512 != 0, let code = keys[rest.uppercased()] else { return nil }
        return HotkeySpec(keyCode: code, modifiers: m)
    }
}
