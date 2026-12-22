import Foundation
import Testing
@testable import WidewallCore

// A file from an older version lacks fields. That must never count as "broken".

@Test func settingsWithMissingKeysUseDefaults() throws {
    let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"gapMM": 25}"#.utf8))
    #expect(s.gapMM == 25 && s.align == .top && s.paused == false && s.hotkeys["next"] == "⌃⌥⌘→")
}

@Test func wallpaperWithMissingKeysUsesDefaults() throws {
    let json = #"{"id":"6F1D2E3C-0000-4000-8000-000000000001","name":"x","files":{"*":"/x.png"},"key":{"path":"/x.png","size":1,"mtime":0},"mode":"spread","source":"mine"}"#
    let w = try JSONDecoder().decode(Wallpaper.self, from: Data(json.utf8))
    #expect(w.favorite == false && w.never == false && w.perScreen.isEmpty && w.spread == Placement())
}

@Test func rotationWithMissingKeysUsesDefaults() throws {
    let json = #"{"id":"6F1D2E3C-0000-4000-8000-000000000002","name":"r","interval":"h1","order":"shuffle"}"#
    let r = try JSONDecoder().decode(Rotation.self, from: Data(json.utf8))
    #expect(r.items.isEmpty && r.cursor == 0 && r.folder == nil)
}

@Test func wallpaperFolderDefaultsToNilAndSurvivesARoundTrip() throws {
    #expect(try JSONDecoder().decode(Settings.self, from: Data("{}".utf8)).wallpaperFolder == nil)
    var s = Settings(); s.wallpaperFolder = "/Users/x/Pictures/Backgrounds"
    let back = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
    #expect(back.wallpaperFolder == "/Users/x/Pictures/Backgrounds")
}
