import Foundation
import Testing
@testable import WidewallCore

/// One wallpaper choice the way macOS 27 writes it down.
private func choice(_ file: String?, at seconds: Double) -> [String: Any] {
    let config: [String: Any] = file.map { ["type": "imageFile", "url": ["relative": URL(fileURLWithPath: $0).absoluteString]] } ?? ["assetID": "A1"]
    return ["Desktop": ["LastSet": Date(timeIntervalSince1970: seconds), "Content": ["Choices": [[
        "Provider": file == nil ? "com.apple.wallpaper.choice.aerials" : "com.apple.wallpaper.choice.image",
        "Configuration": try! PropertyListSerialization.data(fromPropertyList: config, format: .binary, options: 0)]]]]]
}

private func store(_ spaces: [[String: [String: Any]]], global: [String: [String: Any]] = [:], everywhere: [String: Any] = ["Idle": [String: Any]()]) -> Data {
    let root: [String: Any] = ["SystemDefault": choice("/x/default.png", at: 9_999), "AllSpacesAndDisplays": everywhere, "Displays": global,
                               "Spaces": Dictionary(uniqueKeysWithValues: spaces.enumerated().map { ("S\($0)", ["Displays": $1] as [String: Any]) })]
    return try! PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
}

@Test func theLastChoiceForADisplayCountsOnAnySpace() throws {
    let data = store([["D1": choice("/a/old one.png", at: 10), "D2": choice("/a/other display.png", at: 50)],
                      ["D1": choice("/a/new one.png", at: 20)]], global: ["D1": choice("/a/older.png", at: 5)])
    let last = try #require(DesktopStore.latest(for: "D1", in: data))
    #expect(last.file == "/a/new one.png")
    #expect(last.set == Date(timeIntervalSince1970: 20))
    #expect(DesktopStore.latest(for: "D3", in: data) == nil)
}

@Test func aMovingAppleWallpaperHasNoFile() throws {
    let last = try #require(DesktopStore.latest(for: "D1", in: store([["D1": choice(nil, at: 20)]])))
    #expect(last.file == nil)
}

/// One picture for all displays and Spaces at once has a place of its own.
@Test func aChoiceForAllDisplaysCountsForEach() throws {
    let data = store([["D1": choice("/a/old.png", at: 20)]], everywhere: choice("/a/everywhere.png", at: 30))
    #expect(DesktopStore.latest(for: "D1", in: data)?.file == "/a/everywhere.png")
    #expect(DesktopStore.latest(for: "D2", in: data)?.file == "/a/everywhere.png")
}

/// One of Apple's moving wallpapers as desktop and screen saver together is written down in another place.
@Test func aWallpaperThatIsAlsoTheScreenSaverCounts() {
    let linked: [String: Any] = ["Type": "linked", "Linked": choice(nil, at: 40)["Desktop"]!]
    let data = store([["D1": choice("/a/old.png", at: 20)]], global: ["D1": linked])
    #expect(DesktopStore.latest(for: "D1", in: data) == .init(set: Date(timeIntervalSince1970: 40), file: nil))
}

/// Renders of the app under its earlier names are ours too. A download with a time in its name is not.
@Test func knowsItsOwnRenders() {
    #expect(isOwnRender("/x/Backdrop/renders/LG ULTRAFINE-3840x2160-1797716272866.png"))
    #expect(!isOwnRender("/x/Downloads/wallpaper-1797716272866.png"))
    #expect(!isOwnRender("/x/renders/city.png"))
}

/// Whatever is chosen outside Widewall after it, wins. An older choice, or our own picture, does not.
@Test func aChoiceMadeAfterOursWins() {
    let since = Date(timeIntervalSince1970: 100), ours = { (p: String) in p.hasPrefix("/ours/") }
    func last(_ file: String?, _ at: Double) -> DesktopStore.Choice { .init(set: Date(timeIntervalSince1970: at), file: file) }
    #expect(overruled(last("/theirs/a.png", 101), since: since, ours: ours))
    #expect(overruled(last(nil, 101), since: since, ours: ours))
    #expect(!overruled(last("/theirs/a.png", 99), since: since, ours: ours))
    #expect(!overruled(last("/ours/a.png", 101), since: since, ours: ours))
    #expect(!overruled(nil, since: since, ours: ours))
}

/// The renders tell when we last put something on a display, also after a restart.
@Test func rendersTellWhenWeLastSetADisplay() {
    let names = ["LG ULTRAFINE-3840x2160-1797716272866.png", "LG ULTRAFINE-3840x2160-1797716272000.png", "DELL-1920x1080#2-1797716272500.png", "notes.txt", "x.png"]
    #expect(setTimes(renders: names) == ["LG ULTRAFINE-3840x2160": Date(timeIntervalSince1970: 1_797_716_272.866),
                                         "DELL-1920x1080#2": Date(timeIntervalSince1970: 1_797_716_272.5)])
}

/// A TV on AirPlay can be called "Living/Kitchen". In a file name that slash would be a folder that is not there, and no display got its wallpaper.
@Test func aSlashInTheNameOfADisplayIsNoFolder() {
    let name = renderName("TV Living/Kitchen-3840x2160", 1_797_716_272_866)
    #expect(!name.contains("/"))
    #expect(setTimes(renders: [name]).keys.first == "TV Living/Kitchen-3840x2160")
    #expect(renderName("LG ULTRAFINE-3840x2160", 1_797_716_272_866) == "LG ULTRAFINE-3840x2160-1797716272866.png")
}
