import CoreGraphics
import Foundation
import Testing
@testable import WidewallCore

private func wp(_ name: String, _ path: String, mode: Mode = .normal, source: Source = .mine, fav: Bool = false, never: Bool = false) -> Wallpaper {
    var w = Wallpaper(name: name, files: ["*": path], key: .init(path: path, size: 1, mtime: 1), mode: mode, source: source)
    w.favorite = fav; w.never = never
    return w
}

@Test func sectionsFilter() {
    let lib = [wp("Bergen", "/W/natuur/bergen.jpg"), wp("Porsche", "/W/Spreads/p.jpg", mode: .spread, source: .spreads),
               wp("Breed", "/W/breed.jpg", mode: .spread), wp("Hart", "/W/stad/hart.jpg", fav: true), wp("Weg", "/W/weg.jpg", never: true),
               wp("Ontdekt", "/W/Ontdekt/x.jpg", source: .discovered)]
    #expect(filterLibrary(lib, section: .all, folder: nil, query: "").map(\.name) == ["Bergen", "Porsche", "Breed", "Hart", "Ontdekt"])
    #expect(filterLibrary(lib, section: .mine, folder: nil, query: "").map(\.name) == ["Bergen", "Breed", "Hart"])
    #expect(filterLibrary(lib, section: .mine, folder: "/W/stad", query: "").map(\.name) == ["Hart"])
    #expect(filterLibrary(lib, section: .spreads, folder: nil, query: "").map(\.name) == ["Porsche", "Breed"])
    #expect(filterLibrary(lib, section: .favorites, folder: nil, query: "").map(\.name) == ["Hart"])
    #expect(filterLibrary(lib, section: .all, folder: nil, query: "porS").map(\.name) == ["Porsche"])
}

@Test func appleItemBecomesStableWallpaper() {
    let item = AppleItem(name: "Sonoma", file: URL(fileURLWithPath: "/S/Sonoma.heic"), thumbnail: nil, isLocal: true, isDynamic: true)
    let a = Wallpaper.apple(item), b = Wallpaper.apple(item)
    #expect(a?.id == b?.id && a?.source == .apple && a?.mode == .normal && a?.files["*"] == "/S/Sonoma.heic")
    #expect(Wallpaper.apple(AppleItem(name: "x", file: URL(fileURLWithPath: "/S/x.madesktop"), thumbnail: nil, isLocal: false, isDynamic: false)) == nil)
}

@Test func thumbNameChangesWithFile() {
    let a = thumbName(.init(path: "/a.jpg", size: 1, mtime: 1))
    #expect(a == thumbName(.init(path: "/a.jpg", size: 1, mtime: 1)))
    #expect(a != thumbName(.init(path: "/a.jpg", size: 1, mtime: 2)))
    #expect(a.hasSuffix(".jpg"))
}

@Test func sharpnessReport() {
    let layout = CanvasLayout(screens: [uw, k4])
    let w = wp("Porsche", "/p.jpg", mode: .spread)
    let r = sharpnessReport(w, layout: layout, imageSizes: ["/p.jpg": CGSize(width: 3840, height: 1080)], isDark: false)
    #expect(r.first { $0.screenID == "4K" }?.level == .soft)
    #expect(r.first { $0.screenID == "UW" }?.level == .sharp)
    let big = sharpnessReport(w, layout: layout, imageSizes: ["/p.jpg": CGSize(width: 10240, height: 2700)], isDark: false)
    #expect(big.allSatisfy { $0.level == .sharp })
}

/// Trying another folder and going back: hearts, positions and combinations are still there, under the same IDs, so the rotations fit too.
@Test func anotherFolderPutsTheOldOneAsideAndBringsItBack() {
    let old = URL(fileURLWithPath: "/W"), new = URL(fileURLWithPath: "/N")
    let apple = wp("Sonoma", "/System/Library/Desktop Pictures/Sonoma.heic", source: .apple)
    var heart = wp("Old", "/W/old/a.jpg")
    heart.favorite = true
    func set(_ name: String, _ uw: String, _ k4: String) -> Wallpaper {
        Wallpaper(name: name, files: ["UW": uw, "4K": k4], key: .init(path: uw, size: 1, mtime: 1), mode: .perScreen, source: .mine)
    }
    let half = set("Half", "/W/uw.png", apple.primaryFile!), both = set("Both", "/N/uw.png", "/W/4k.png"), fresh = wp("New", "/N/b.jpg")
    let there = changeFolder([heart, apple, half, both], aside: [], from: old, to: new)
    #expect(there.library == [apple, both] && there.aside == [heart, half])
    let back = changeFolder(there.library + [fresh], aside: there.aside, from: new, to: old)
    #expect(back.library == [apple, both, heart, half] && back.aside == [fresh])
    // A folder inside the old one: what is in it stays where it is.
    let inside = changeFolder([heart, half], aside: [], from: old, to: URL(fileURLWithPath: "/W/old"))
    #expect(inside.library == [heart] && inside.aside == [half])
}

private let pair = Wallpaper(name: "Porsche", files: ["UW": "/W/Ultrawide/p.png", "4K": "/W/4K/p.png"], key: .init(path: "/W/4K/p.png", size: 1, mtime: 1),
                             mode: .perScreen, perScreen: ["UW": Placement(zoom: 1.5)], favorite: true, source: .mine)

@Test func pickingForOneDisplayNeverChangesTheLibrary() {
    let dunes = wp("Dunes", "/W/dunes.jpg"), koi = wp("Koi", "/W/koi.jpg")
    let made = combination(pair, with: dunes, on: k4, screens: [uw, k4], library: [pair, dunes, koi])
    #expect(made.id != pair.id && !made.favorite && made.mode == .perScreen && made.source == .mine)
    #expect(made.files == ["UW": "/W/Ultrawide/p.png", "4K": "/W/dunes.jpg"])
    #expect(made.name == "Dunes + Porsche")
    // The other display keeps its place too.
    #expect(made.perScreen["UW"] == Placement(zoom: 1.5))
    // Still a draft: it goes on as the same one, until it is in the library.
    let more = combination(made, with: koi, on: k4, screens: [uw, k4], library: [pair, dunes, koi])
    #expect(more.id == made.id && more.files["4K"] == "/W/koi.jpg" && more.name == "Koi + Porsche")
    #expect(combination(made, with: koi, on: k4, screens: [uw, k4], library: [pair, dunes, koi, made]).id != made.id)
}

@Test func aPairGivesADisplayThePictureThatWasMadeForIt() {
    var night = wp("Night", "/W/day.jpg")
    night.darkFiles = ["*": "/W/night.jpg"]
    let left = combination(night, with: pair, on: uw, screens: [uw, k4], library: [pair, night])
    #expect(left.files == ["UW": "/W/Ultrawide/p.png", "4K": "/W/day.jpg"])
    #expect(left.darkFiles == ["UW": "/W/Ultrawide/p.png", "4K": "/W/night.jpg"])
    #expect(left.perScreen["UW"] == Placement(zoom: 1.5))
    let right = combination(night, with: pair, on: k4, screens: [uw, k4], library: [pair, night])
    #expect(right.files == ["UW": "/W/day.jpg", "4K": "/W/4K/p.png"])
}

/// What macOS shows now, as a wallpaper to go on with. Renders of Widewall itself are thrown away later, so those go back to their source.
@Test func whatMacOSShowsNeverHoldsOurOwnRenders() {
    let render = "/Users/me/Library/Application Support/Widewall/renders/UW-1797914192693.png", koi = wp("Koi", "/W/koi.jpg")
    let mixed = macWallpaper(["UW": render, "4K": "/Library/Lake.heic"], ours: koi, screens: [uw, k4])
    #expect(mixed?.files == ["UW": "/W/koi.jpg", "4K": "/Library/Lake.heic"] && mixed?.mode == .perScreen)
    // The same picture everywhere is not a choice per display: a click on another one is for the whole desk.
    let same = macWallpaper(["UW": "/Library/Lake.heic", "4K": "/Library/Lake.heic"], ours: koi, screens: [uw, k4])
    #expect(same?.files == ["*": "/Library/Lake.heic"] && same?.mode == .normal)
    #expect(macWallpaper([:], ours: nil, screens: [uw, k4]) == nil)
}
