import CoreGraphics
import Foundation
import Testing
@testable import WidewallCore

@Test func findsSetsAndModes() throws {
    let root = tempDir()
    let fm = FileManager.default
    for d in ["4K display", "Ultrawide", "Loose", "_upscale", ".hidden"] { try fm.createDirectory(at: root.appendingPathComponent(d), withIntermediateDirectories: true) }
    makePNG(root.appendingPathComponent("4K display/x.png"), 3840, 2160)
    makePNG(root.appendingPathComponent("Ultrawide/x.png"), 2560, 1080)
    makePNG(root.appendingPathComponent("Loose/breed.png"), 7680, 2160)
    makePNG(root.appendingPathComponent("Loose/gewoon.png"), 3840, 2160)
    makePNG(root.appendingPathComponent("_upscale/skip.png"), 100, 100)
    makePNG(root.appendingPathComponent(".hidden/skip.png"), 100, 100)

    let lib = Scanner.scan(roots: [root], screens: [uw, k4], existing: [])
    #expect(lib.count == 3)
    let set = try #require(lib.first { $0.name == "X" })
    #expect(set.mode == .perScreen)
    #expect(set.files["4K"]?.hasSuffix("4K display/x.png") == true && set.files["UW"]?.hasSuffix("Ultrawide/x.png") == true)
    #expect(lib.first { $0.name == "Breed" }?.mode == .spread)
    #expect(lib.first { $0.name == "Gewoon" }?.mode == .normal)
    #expect(lib.allSatisfy { $0.source == .mine })

    var fav = lib; let i = fav.firstIndex { $0.name == "Breed" }!; fav[i].favorite = true
    let again = Scanner.scan(roots: [root], screens: [uw, k4], existing: fav)
    #expect(again.first { $0.name == "Breed" }?.favorite == true)
    #expect(again.first { $0.name == "Breed" }?.id == fav[i].id)
}

@Test func defaultModeThreshold() {
    #expect(defaultMode(imagePx: .init(width: 2800, height: 1000)) == .normal)
    #expect(defaultMode(imagePx: .init(width: 2810, height: 1000)) == .spread)
}

@Test func sourceFollowsFolder() {
    let root = tempDir()
    try? FileManager.default.createDirectory(at: root.appendingPathComponent("Spreads"), withIntermediateDirectories: true)
    try? FileManager.default.createDirectory(at: root.appendingPathComponent("Ontdekt"), withIntermediateDirectories: true)
    makePNG(root.appendingPathComponent("Spreads/a.png"), 64, 18)
    makePNG(root.appendingPathComponent("Ontdekt/b.png"), 64, 36)
    let lib = Scanner.scan(roots: [root], screens: [uw, k4], existing: [])
    #expect(lib.first { $0.name == "A" }?.source == .spreads)
    #expect(lib.first { $0.name == "B" }?.source == .discovered)
}

@Test func discoveredFolderHasEnglishName() {
    let root = tempDir()
    try? FileManager.default.createDirectory(at: root.appendingPathComponent("Discovered"), withIntermediateDirectories: true)
    makePNG(root.appendingPathComponent("Discovered/c.png"), 64, 36)
    let lib = Scanner.scan(roots: [root], screens: [uw, k4], existing: [])
    #expect(lib.first { $0.name == "C" }?.source == .discovered)
}

@Test func darkVariantIsNotAlsoALooseWallpaper() throws {
    let root = tempDir()
    let day = root.appendingPathComponent("dag.png"), night = root.appendingPathComponent("nacht.png")
    makePNG(day, 7680, 2160); makePNG(night, 7680, 2160)
    var w = try #require(Scanner.scan(roots: [root], screens: [uw, k4], existing: []).first { $0.name == "Dag" })
    w.darkFiles = ["*": night.standardizedFileURL.path]
    let lib = Scanner.scan(roots: [root], screens: [uw, k4], existing: [w])
    #expect(lib.map(\.name) == ["Dag"])
    // When the light one is gone, the dark one is an ordinary wallpaper again.
    try FileManager.default.removeItem(at: day)
    #expect(Scanner.scan(roots: [root], screens: [uw, k4], existing: [w]).map(\.name) == ["Nacht"])
}

@Test func wallpaperOutsideTheRootsSurvivesAScan() throws {
    let root = tempDir(), elsewhere = tempDir().appendingPathComponent("apple.png")
    makePNG(elsewhere, 3840, 2160)
    var apple = Wallpaper(name: "Sequoia", files: ["*": elsewhere.path], key: try WallpaperKey.of(elsewhere), mode: .normal, source: .apple)
    apple.favorite = true
    let lib = Scanner.scan(roots: [root], screens: [uw, k4], existing: [apple])
    #expect(lib.first { $0.id == apple.id }?.favorite == true)
}

@Test func missingRootDoesNotWipeTheLibrary() throws {
    let root = tempDir(), file = root.appendingPathComponent("x.png")
    makePNG(file, 7680, 2160)
    var w = try #require(Scanner.scan(roots: [root], screens: [uw, k4], existing: []).first)
    w.favorite = true
    try FileManager.default.removeItem(at: root)
    let lib = Scanner.scan(roots: [root], screens: [uw, k4], existing: [w])
    #expect(lib.map(\.id) == [w.id])
}

@Test func renamedFileKeepsItsSettings() throws {
    let root = tempDir(), sub = root.appendingPathComponent("oud")
    try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
    let file = sub.appendingPathComponent("x.png")
    makePNG(file, 7680, 2160)
    var w = try #require(Scanner.scan(roots: [root], screens: [uw, k4], existing: []).first)
    w.favorite = true; w.never = false; w.spread.zoom = 2
    let moved = root.appendingPathComponent("nieuw")
    try FileManager.default.moveItem(at: sub, to: moved)
    let lib = Scanner.scan(roots: [root], screens: [uw, k4], existing: [w])
    let again = try #require(lib.first)
    #expect(lib.count == 1 && again.id == w.id && again.favorite && again.spread.zoom == 2)
    #expect(again.primaryFile == moved.appendingPathComponent("x.png").standardizedFileURL.path)
}

/// File names from the internet read like names.
@Test(arguments: [("Apple-Park-Black-Mac-BasicAppleGuy", "Apple Park Black"), ("Abell3128_Mac", "Abell 3128"), ("AppleTigerWaves6K", "Apple Tiger Waves"),
                  ("lunar-tides-5120x4266-26444", "Lunar Tides"), ("gear-5-monkey-d-6001x3841-17522", "Gear 5 Monkey D"), ("20250905_Mac-2", "20250905"),
                  ("AnatomyBluePinkMac", "Anatomy Blue Pink"), ("Anna and Bram (spread)", "Anna and Bram (spread)"), ("Do more 7", "Do more 7"),
                  ("IMG_5616", "IMG 5616"), ("6K", "6K"), ("Machine", "Machine"), ("lumyni", "Lumyni"), ("14_M2MBP_NightMode", "14 M2MBP Night Mode")])
func fileNamesReadLikeNames(file: String, name: String) {
    #expect(niceName(file) == name)
    #expect(niceName(name) == name)
}

/// "Blue Hour + Slipface", made by hand for two displays, must not swallow the two wallpapers it is made of.
@Test func handMadeCombinationsLeaveTheirPartsAlone() throws {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    for n in ["Blue Hour", "Slipface"] {
        let ctx = CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        try Renderer.writePNG(ctx.makeImage()!, to: d.appendingPathComponent("\(n).png"))
    }
    let parts = Scanner.scan(roots: [d], screens: [], existing: [])
    #expect(parts.count == 2)
    let set = Wallpaper(name: "Both", files: ["A-1x1": parts[0].primaryFile!, "B-1x1": parts[1].primaryFile!], key: parts[0].key, mode: .perScreen, source: .mine)
    let again = Scanner.scan(roots: [d], screens: [], existing: parts + [set])
    #expect(Set(again.map(\.id)) == Set((parts + [set]).map(\.id)))
}

private func folder(_ url: URL) throws -> URL {
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// One picture from the folder and one from outside it, on two displays.
@Test func aCombinationWithAPictureFromOutsideStays() throws {
    let root = tempDir(), mine = root.appendingPathComponent("mine.png"), mac = tempDir().appendingPathComponent("mac.png")
    makePNG(mine, 64, 36); makePNG(mac, 64, 36)
    let single = try #require(Scanner.scan(roots: [root], screens: [uw, k4], existing: []).first)
    let both = Wallpaper(name: "Both", files: ["UW": single.primaryFile!, "4K": mac.path], key: single.key, mode: .perScreen, favorite: true, source: .mine)
    #expect(Set(Scanner.scan(roots: [root], screens: [uw, k4], existing: [single, both])) == [single, both])
}

/// The folder moved to another disk and a link stayed behind: the same wallpapers at the same address, and new ones come in.
@Test func aLinkedFolderIsReadThrough() throws {
    let base = tempDir(), root = base.appendingPathComponent("Wallpaper"), disk = base.appendingPathComponent("Disk")
    makePNG(try folder(root.appendingPathComponent("sub")).appendingPathComponent("a.png"), 64, 36)
    var a = try #require(Scanner.scan(roots: [root], screens: [uw, k4], existing: []).first)
    a.favorite = true
    try FileManager.default.moveItem(at: root, to: disk)
    try FileManager.default.createSymbolicLink(at: root, withDestinationURL: disk)
    makePNG(disk.appendingPathComponent("new.png"), 64, 36)
    let again = Scanner.scan(roots: [root], screens: [uw, k4], existing: [a])
    #expect(again.map(\.name) == ["A", "New"])
    #expect(again.first == a)
    #expect(again.last?.primaryFile == root.appendingPathComponent("new.png").standardizedFileURL.path)
}

/// Half a file (still coming in, or in iCloud while the Mac is offline) or a folder without access: what you did with it stays.
@Test func whatCanNotBeReadNowStaysAsItWas() throws {
    let fm = FileManager.default, root = tempDir(), half = root.appendingPathComponent("half.png"), locked = try folder(root.appendingPathComponent("locked"))
    makePNG(half, 64, 36); makePNG(locked.appendingPathComponent("b.png"), 64, 36)
    var lib = Scanner.scan(roots: [root], screens: [uw, k4], existing: [])
    for i in lib.indices { lib[i].favorite = true }
    let whole = try Data(contentsOf: half)
    try whole.prefix(20).write(to: half)
    try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
    let during = Scanner.scan(roots: [root], screens: [uw, k4], existing: lib)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
    try whole.write(to: half)
    #expect(lib.count == 2 && during == lib)
    let after = Scanner.scan(roots: [root], screens: [uw, k4], existing: during)
    #expect(after.map(\.id) == lib.map(\.id) && after.allSatisfy(\.favorite))
}

@Test func aPairWithAnUnreadableHalfStaysWhole() throws {
    let root = tempDir(), wide = try folder(root.appendingPathComponent("Ultrawide")).appendingPathComponent("x.png")
    makePNG(try folder(root.appendingPathComponent("4K")).appendingPathComponent("x.png"), 3840, 2160); makePNG(wide, 2560, 1080)
    let pair = Scanner.scan(roots: [root], screens: [uw, k4], existing: [])
    #expect(pair.count == 1 && pair[0].files.count == 2)
    try Data(contentsOf: wide).prefix(20).write(to: wide)
    #expect(Scanner.scan(roots: [root], screens: [uw, k4], existing: pair) == pair)
}

/// On a Mac "wide" and "Wide" are the same folder: another capital is a move, not a second copy.
@Test func aFolderRenamedInCapitalsKeepsItsSettings() throws {
    let root = tempDir(), old = try folder(root.appendingPathComponent("wide"))
    makePNG(old.appendingPathComponent("a.png"), 64, 36)
    var a = try #require(Scanner.scan(roots: [root], screens: [uw, k4], existing: []).first)
    a.favorite = true
    try FileManager.default.moveItem(at: old, to: root.appendingPathComponent("Wide"))
    let again = Scanner.scan(roots: [root], screens: [uw, k4], existing: [a])
    #expect(again.map(\.id) == [a.id] && again[0].favorite && again[0].primaryFile?.contains("/Wide/") == true)
}

/// By hand: one picture on both displays, or two pictures from different folders with the same file name.
@Test func combinationsWithOneNameLeaveTheirPartsAlone() throws {
    let root = tempDir()
    for d in ["Pack A", "Pack B"] { makePNG(try folder(root.appendingPathComponent(d)).appendingPathComponent("1.png"), 64, 36) }
    let parts = Scanner.scan(roots: [root], screens: [uw, k4], existing: [])
    #expect(parts.count == 2)
    let one = Wallpaper(name: "One", files: ["UW": parts[0].primaryFile!, "4K": parts[0].primaryFile!], key: parts[0].key, mode: .perScreen, source: .mine)
    let two = Wallpaper(name: "Two", files: ["UW": parts[0].primaryFile!, "4K": parts[1].primaryFile!], key: parts[0].key, mode: .perScreen, source: .mine)
    #expect(Set(Scanner.scan(roots: [root], screens: [uw, k4], existing: parts + [one, two]).map(\.id)) == Set((parts + [one, two]).map(\.id)))
}

/// The version for the other display comes in later. Together they are one wallpaper, and it is still the one you put a heart on.
@Test func aPictureThatGetsAPartnerKeepsItsHeart() throws {
    let root = tempDir()
    makePNG(try folder(root.appendingPathComponent("4K")).appendingPathComponent("x.png"), 3840, 2160)
    var x = try #require(Scanner.scan(roots: [root], screens: [uw, k4], existing: []).first)
    x.favorite = true
    makePNG(try folder(root.appendingPathComponent("Ultrawide")).appendingPathComponent("x.png"), 2560, 1080)
    let again = Scanner.scan(roots: [root], screens: [uw, k4], existing: [x])
    #expect(again.count == 1 && again[0].files.count == 2 && again[0].mode == .perScreen)
    #expect(again[0].id == x.id && again[0].favorite)
}

/// The folder of a pair gets another name: still the same wallpaper.
@Test func aPairThatMovedKeepsItsHeart() throws {
    let root = tempDir()
    makePNG(try folder(root.appendingPathComponent("4K")).appendingPathComponent("x.png"), 3840, 2160)
    makePNG(try folder(root.appendingPathComponent("Ultrawide")).appendingPathComponent("x.png"), 2560, 1080)
    var x = try #require(Scanner.scan(roots: [root], screens: [uw, k4], existing: []).first)
    x.favorite = true
    for (a, b) in [("4K", "Big"), ("Ultrawide", "ultrawide")] {
        try FileManager.default.moveItem(at: root.appendingPathComponent(a), to: root.appendingPathComponent(b))
    }
    let again = Scanner.scan(roots: [root], screens: [uw, k4], existing: [x])
    #expect(again.count == 1 && again[0].id == x.id && again[0].favorite)
    #expect(Set(again[0].files.values.map { URL(fileURLWithPath: $0).deletingLastPathComponent().lastPathComponent }) == ["Big", "ultrawide"])
}

/// One of its pictures goes to another folder: the combination goes along, and never turns into something else.
@Test func aCombinationFollowsAPictureThatMoved() throws {
    let root = tempDir()
    makePNG(root.appendingPathComponent("a.png"), 64, 36); makePNG(root.appendingPathComponent("b.png"), 3840, 2160)
    let parts = Scanner.scan(roots: [root], screens: [uw, k4], existing: [])
    let both = Wallpaper(name: "Both", files: ["UW": parts[0].primaryFile!, "4K": parts[1].primaryFile!], key: parts[1].key, mode: .perScreen, favorite: true, source: .mine)
    try FileManager.default.moveItem(at: root.appendingPathComponent("a.png"), to: try folder(root.appendingPathComponent("sub")).appendingPathComponent("a.png"))
    let again = Scanner.scan(roots: [root], screens: [uw, k4], existing: parts + [both])
    #expect(Set(again.map(\.id)) == Set((parts + [both]).map(\.id)))
    let moved = again.first { $0.id == both.id }
    #expect(moved?.favorite == true && moved?.files["UW"]?.hasSuffix("/sub/a.png") == true && moved?.files["4K"] == both.files["4K"])
    // The first picture is gone, and the other one gets a partner: that is a new pair, not this combination.
    try FileManager.default.removeItem(at: root.appendingPathComponent("sub"))
    try FileManager.default.moveItem(at: root.appendingPathComponent("b.png"), to: try folder(root.appendingPathComponent("4K")).appendingPathComponent("b.png"))
    makePNG(try folder(root.appendingPathComponent("Ultrawide")).appendingPathComponent("b.png"), 2560, 1080)
    let last = Scanner.scan(roots: [root], screens: [uw, k4], existing: again)
    #expect(last.count == 1 && last[0].files.count == 2 && last[0].id != both.id)
}

/// The whole wallpaper folder stands somewhere else now, and Settings points there: everything is still the same wallpaper.
@Test func aMovedLibraryKeepsItsHearts() throws {
    let old = tempDir(), new = tempDir().appendingPathComponent("Wallpapers")
    makePNG(old.appendingPathComponent("a.png"), 64, 36)
    makePNG(try folder(old.appendingPathComponent("4K")).appendingPathComponent("p.png"), 3840, 2160)
    makePNG(try folder(old.appendingPathComponent("Ultrawide")).appendingPathComponent("p.png"), 2560, 1080)
    var aside = Scanner.scan(roots: [old], screens: [uw, k4], existing: [])
    #expect(aside.count == 2)
    for i in aside.indices { aside[i].favorite = true }
    try FileManager.default.moveItem(at: old, to: new)
    let here = Scanner.scan(roots: [new], screens: [uw, k4], existing: [], aside: aside)
    #expect(Set(here.map(\.id)) == Set(aside.map(\.id)) && here.allSatisfy(\.favorite))
    #expect(here.allSatisfy { $0.files.values.allSatisfy { $0.hasPrefix(new.path) } })
    // A copy of a picture that is back already is a wallpaper of its own.
    try FileManager.default.copyItem(at: new.appendingPathComponent("a.png"), to: try folder(new.appendingPathComponent("copy")).appendingPathComponent("a.png"))
    let more = Scanner.scan(roots: [new], screens: [uw, k4], existing: here, aside: aside)
    #expect(more.count == 3 && Set(more.map(\.id)).count == 3)
}

@Test func theDarkVersionMovesAlong() throws {
    let root = tempDir(), first = try folder(root.appendingPathComponent("One")), then = root.appendingPathComponent("Two")
    makePNG(first.appendingPathComponent("day.png"), 64, 36); makePNG(first.appendingPathComponent("night.png"), 64, 36)
    var day = Scanner.scan(roots: [root], screens: [uw, k4], existing: []).first { $0.name == "Day" }!
    day.darkFiles = ["*": first.appendingPathComponent("night.png").path]
    try FileManager.default.moveItem(at: first, to: then)
    let again = Scanner.scan(roots: [root], screens: [uw, k4], existing: [day])
    #expect(again.map(\.id) == [day.id])
    #expect(again.first?.darkFiles?["*"]?.hasSuffix("/Two/night.png") == true)
}

@Test func aPairThatLosesItsPartnerKeepsItsHeart() throws {
    let root = tempDir(), wide = try folder(root.appendingPathComponent("Ultrawide")).appendingPathComponent("p.png")
    makePNG(try folder(root.appendingPathComponent("4K")).appendingPathComponent("p.png"), 3840, 2160); makePNG(wide, 2560, 1080)
    var pair = Scanner.scan(roots: [root], screens: [uw, k4], existing: [])[0]
    pair.favorite = true
    try FileManager.default.removeItem(at: wide)
    let left = Scanner.scan(roots: [root], screens: [uw, k4], existing: [pair])
    #expect(left.map(\.id) == [pair.id] && left[0].favorite)
    #expect(left[0].files["*"]?.hasSuffix("/4K/p.png") == true && left[0].mode == .normal)
}

/// Three displays, one picture gone, and the two that are left no longer make a pair: only one of them can go on as the old wallpaper.
@Test func twoHalvesNeverBecomeTheSameWallpaper() throws {
    let root = tempDir(), a = root.appendingPathComponent("A/p.png"), b = root.appendingPathComponent("B/p.png")
    makePNG(try folder(a.deletingLastPathComponent()).appendingPathComponent("p.png"), 64, 36); makePNG(try folder(b.deletingLastPathComponent()).appendingPathComponent("p.png"), 64, 36)
    let three = Wallpaper(name: "P", files: ["A": a.path, "B": b.path, "C": root.path + "/C/p.png"], key: try .of(a), mode: .perScreen, favorite: true, source: .mine)
    let left = Scanner.scan(roots: [root], screens: [uw, k4], existing: [three])
    #expect(left.count == 2 && Set(left.map(\.id)).count == 2 && left.filter(\.favorite).count == 1)
}

/// The wallpaper folder was copied, and the old one is still there: a pair comes along whole, not one half from each folder.
@Test func aCopiedLibraryKeepsItsPairsWhole() throws {
    let old = tempDir(), new = tempDir().appendingPathComponent("Wallpapers")
    makePNG(try folder(old.appendingPathComponent("Cars/4K")).appendingPathComponent("p.png"), 3840, 2160)
    makePNG(try folder(old.appendingPathComponent("Cars/Ultrawide")).appendingPathComponent("p.png"), 2560, 1080)
    let aside = Scanner.scan(roots: [old], screens: [uw, k4], existing: [])
    try FileManager.default.copyItem(at: old, to: new)
    let here = Scanner.scan(roots: [new], screens: [uw, k4], existing: [], aside: aside)
    #expect(here.map(\.id) == aside.map(\.id))
    #expect(here.first?.files.values.allSatisfy { $0.hasPrefix(new.path) } == true)
}
