import Foundation
import Testing
@testable import WidewallCore

private func sampleWallpaper(_ path: String) -> Wallpaper {
    Wallpaper(name: "Glas neon", files: ["*": path], key: WallpaperKey(path: path, size: 10, mtime: 1),
              mode: .spread, spread: Placement(offset: .init(width: 0, height: 12), zoom: 1.2), source: .mine)
}

@Test func roundTrip() throws {
    let d = tempDir(); let store = JSONStore<[Wallpaper]>(url: d.appendingPathComponent("library.json"), empty: [])
    var w = sampleWallpaper("/a.png"); w.favorite = true; w.perScreen = ["4K": Placement(offset: .init(width: 3, height: 4))]
    try store.save([w])
    let back = store.load()
    #expect(back.count == 1 && back[0].favorite && back[0].spread.zoom == 1.2 && back[0].perScreen["4K"]?.offset.height == 4)
    #expect(back[0].id == w.id)
    let left = try FileManager.default.contentsOfDirectory(atPath: d.path)
    #expect(left == ["library.json"])
}

@Test func missingFileGivesEmpty() {
    let store = JSONStore<[Wallpaper]>(url: tempDir().appendingPathComponent("library.json"), empty: [])
    #expect(store.load().isEmpty)
}

@Test func corruptFileIsKeptAside() throws {
    let d = tempDir(); let url = d.appendingPathComponent("library.json")
    try "{ half".write(to: url, atomically: true, encoding: .utf8)
    let store = JSONStore<[Wallpaper]>(url: url, empty: [])
    #expect(store.load().isEmpty)
    let names = try FileManager.default.contentsOfDirectory(atPath: d.path)
    let backup = names.first { $0.hasPrefix("library.corrupt-") && $0.hasSuffix(".json") }
    #expect(backup != nil)
    #expect(try String(contentsOf: d.appendingPathComponent(backup!), encoding: .utf8) == "{ half")
}

@Test func keyChangesWhenFileChanges() throws {
    let d = tempDir(); let f = d.appendingPathComponent("x.png")
    try Data([1, 2, 3]).write(to: f)
    let a = try WallpaperKey.of(f)
    try Data([1, 2, 3, 4]).write(to: f)
    let b = try WallpaperKey.of(f)
    #expect(a != b && a.path == f.path)
}

@Test func settingsDefaults() {
    let s = Settings()
    #expect(s.gapMM == 18 && s.align == .top && s.lightRotation == nil && s.mmOverride.isEmpty)
}

@Test func pruneCacheDropsOldestFirst() throws {
    let dir = tempDir(), fm = FileManager.default
    for (i, n) in ["oud", "midden", "nieuw"].enumerated() {
        let u = dir.appendingPathComponent(n + ".jpg")
        try Data(count: 100).write(to: u)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(1_000 + i))], ofItemAtPath: u.path)
    }
    pruneCache(dir, keepBytes: 150)
    #expect(try fm.contentsOfDirectory(atPath: dir.path) == ["nieuw.jpg"])
    pruneCache(dir.appendingPathComponent("does-not-exist"), keepBytes: 0)   // no folder: do nothing
}
