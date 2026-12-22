import Foundation
import Testing
@testable import WidewallCore

@Test func historyGoesBackAndCapsAt20() {
    var h = History()
    let ids = (0..<25).map { _ in UUID() }
    for id in ids { h.push(id) }
    #expect(h.items.count == 20)
    #expect(h.back() == ids[23])
    #expect(h.back() == ids[22])
    h.push(ids[22])   // the same once more: no double
    #expect(h.items.last == ids[22] && h.items.filter { $0 == ids[22] }.count == 1)
    var empty = History()
    empty.push(ids[0])
    #expect(empty.back() == nil)
}

@Test func neverRemovesFromRotations() {
    let a = Wallpaper(name: "a", files: ["*": "/a"], key: .init(path: "/a", size: 0, mtime: 0), mode: .normal, source: .mine)
    let b = Wallpaper(name: "b", files: ["*": "/b"], key: .init(path: "/b", size: 0, mtime: 0), mode: .normal, source: .mine)
    var lib = [a, b]
    var rots = [Rotation(name: "r", items: [a.id, b.id], interval: .m5, order: .shuffle)]
    markNever(a.id, library: &lib, rotations: &rots)
    #expect(lib[0].never)
    #expect(rots[0].items == [b.id])
}

@Test func hotkeyParsing() {
    let n = HotkeySpec.parse("⌃⌥⌘→")
    #expect(n?.keyCode == 0x7C && n?.modifiers == 4096 + 2048 + 256)
    #expect(HotkeySpec.parse("⌃⌥⌘←")?.keyCode == 0x7B)
    #expect(HotkeySpec.parse("⌃⌥⌘F")?.keyCode == 0x03)
    let sp = HotkeySpec.parse("⇧⌘P"); #expect(sp?.modifiers == 768, "\(String(describing: sp))")
    #expect(HotkeySpec.parse("⌘") == nil)
}

@Test func hotkeyFormatIsTheReverseOfParse() {
    #expect(HotkeySpec.format(keyCode: 0x7C, modifiers: 4096 | 2048 | 256) == "⌃⌥⌘→")
    #expect(HotkeySpec.format(keyCode: 0x03, modifiers: 256 | 512) == "⇧⌘F")
    #expect(HotkeySpec.format(keyCode: 0x03, modifiers: 0) == nil)          // a bare key would steal typing
    #expect(HotkeySpec.format(keyCode: 0x7F, modifiers: 256) == nil)        // not a key we can register
    for s in ["⌃⌥⌘→", "⌘SPACE", "⌥⇧7"] {
        let p = HotkeySpec.parse(s)!
        #expect(HotkeySpec.parse(HotkeySpec.format(keyCode: p.keyCode, modifiers: p.modifiers)!) == p)
    }
}

/// Shift alone is how you type a capital: a shortcut must not take that away.
@Test func hotkeyNeedsMoreThanShift() {
    #expect(HotkeySpec.format(keyCode: 0x00, modifiers: 512) == nil)
    #expect(HotkeySpec.parse("⇧A") == nil)
    #expect(HotkeySpec.format(keyCode: 0x00, modifiers: 512 | 256) == "⇧⌘A")
    #expect(HotkeySpec.format(keyCode: 0x33, modifiers: 4096 | 2048) == "⌃⌥⌫")
}
