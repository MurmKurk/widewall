import Foundation
import CoreGraphics
import Testing
@testable import WidewallCore

// MARK: - Settings

@Test func screensaverSettingsDefaultWhenMissing() throws {
    let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"gapMM": 18}"#.utf8))
    #expect(s.screensaver == ScreensaverSettings())
    #expect(s.screensaver.enabled == false && s.screensaver.mode == .wallpaper)
    #expect(s.screensaver.seconds == 30 && s.screensaver.motion == true && s.screensaver.clock == false)
}

@Test func screensaverSettingsPartialKeepDefaults() throws {
    let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"screensaver": {"mode": "rotation", "clock": true}}"#.utf8))
    #expect(s.screensaver.mode == .rotation && s.screensaver.clock == true && s.screensaver.seconds == 30 && s.screensaver.motion)
}

// MARK: - The wallpaper store of macOS

private let saver = URL(fileURLWithPath: "/Users/x/Library/Screen Savers/Widewall.saver")

private func aerials() -> [String: Any] {
    ["Content": ["Choices": [["Configuration": try! PropertyListSerialization.data(fromPropertyList: ["assetID": "A1"], format: .binary, options: 0),
                              "Files": [Any](), "Provider": "com.apple.wallpaper.choice.aerials"]],
                 "Shuffle": "$null"],
     "LastSet": Date(timeIntervalSince1970: 0), "Type": "idle"]
}

private func desktop() -> [String: Any] {
    ["Content": ["Choices": [["Configuration": Data([1, 2, 3]), "Files": [Any](), "Provider": "com.apple.wallpaper.choice.image"]]],
     "Type": "desktop"]
}

private func storeData() -> Data {
    let root: [String: Any] = [
        "AllSpacesAndDisplays": ["Desktop": desktop(), "Idle": aerials(), "Type": "individual"],
        "SystemDefault": ["Desktop": desktop(), "Idle": aerials(), "Type": "individual"],
        "Displays": ["D1": ["Desktop": desktop(), "Idle": aerials(), "Type": "individual"]],
        "Spaces": ["S1": ["Displays": ["D1": ["Desktop": desktop(), "Idle": aerials()]], "Default": ["Idle": aerials()]]],
    ]
    return try! PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
}

private func idleProviders(_ data: Data) -> [String] {
    var out: [String] = []
    func walk(_ n: Any) {
        if let d = n as? [String: Any] {
            if let idle = d["Idle"] as? [String: Any], let c = idle["Content"] as? [String: Any],
               let ch = c["Choices"] as? [[String: Any]], let p = ch.first?["Provider"] as? String { out.append(p) }
            d.values.forEach(walk)
        } else if let a = n as? [Any] { a.forEach(walk) }
    }
    walk(try! PropertyListSerialization.propertyList(from: data, format: nil))
    return out
}

@Test func selectSetsEveryIdleChoiceToTheSaver() throws {
    let (data, previous) = try SaverStore.select(saver, in: storeData())
    let providers = idleProviders(data)
    #expect(providers.count == 5)
    #expect(providers.allSatisfy { $0 == "com.apple.wallpaper.choice.screen-saver" })
    #expect(SaverStore.isSelected(saver, in: data))
    #expect(!SaverStore.isSelected(saver, in: storeData()))
    #expect(previous != nil)
}

@Test func selectWritesModuleURLConfiguration() throws {
    let (data, _) = try SaverStore.select(saver, in: storeData())
    let root = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    let idle = try #require((root["AllSpacesAndDisplays"] as? [String: Any])?["Idle"] as? [String: Any])
    let choice = try #require(((idle["Content"] as? [String: Any])?["Choices"] as? [[String: Any]])?.first)
    let raw = try #require(choice["Configuration"] as? Data)
    let config = try #require(try PropertyListSerialization.propertyList(from: raw, format: nil) as? [String: Any])
    #expect((config["module"] as? [String: String])?["relative"] == "file:///Users/x/Library/Screen%20Savers/Widewall.saver/")
}

@Test func selectLeavesDesktopAlone() throws {
    let (data, _) = try SaverStore.select(saver, in: storeData())
    let root = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    let d = try #require(((root["Displays"] as? [String: Any])?["D1"] as? [String: Any])?["Desktop"] as? [String: Any])
    let ch = try #require(((d["Content"] as? [String: Any])?["Choices"] as? [[String: Any]])?.first)
    #expect(ch["Provider"] as? String == "com.apple.wallpaper.choice.image")
    #expect(ch["Configuration"] as? Data == Data([1, 2, 3]))
}

@Test func selectTwiceKeepsTheOriginalPrevious() throws {
    let (once, previous) = try SaverStore.select(saver, in: storeData())
    let (_, again) = try SaverStore.select(saver, in: once)
    #expect(previous != nil)
    #expect(again == nil, "al Widewall: niets nieuws om te onthouden")
}

@Test func restorePutsThePreviousChoiceBack() throws {
    let (selected, previous) = try SaverStore.select(saver, in: storeData())
    let restored = try SaverStore.restore(try #require(previous), in: selected)
    #expect(idleProviders(restored).allSatisfy { $0 == "com.apple.wallpaper.choice.aerials" })
    #expect(!SaverStore.isSelected(saver, in: restored))
}

@Test func unreadableStoreThrows() {
    #expect(throws: (any Error).self) { try SaverStore.select(saver, in: Data("not a plist".utf8)) }
}

// MARK: - Order during the screen saver

@Test func playlistStartsAtTheCurrentWallpaper() {
    let ids = (0..<4).map { _ in UUID() }
    #expect(saverPlaylist(pool: ids, current: ids[2]) == [ids[2], ids[3], ids[0], ids[1]])
}

@Test func playlistWithoutCurrentKeepsPoolOrder() {
    let ids = (0..<3).map { _ in UUID() }
    #expect(saverPlaylist(pool: ids, current: UUID()) == ids)
    #expect(saverPlaylist(pool: ids, current: nil) == ids)
    #expect(saverPlaylist(pool: [], current: nil).isEmpty)
}

// MARK: - Crop in memory

@Test func renderImageInMemory() throws {
    let d = tempDir(); let src = d.appendingPathComponent("rb.png")
    makePNG(src, 400, 200) { x in x < 200 ? (255, 0, 0) : (0, 0, 255) }
    let img = try Renderer.image(source: src, crop: CGRect(x: 200, y: 0, width: 200, height: 200), outputPx: .init(width: 100, height: 100))
    #expect(img.width == 100 && img.height == 100)
}

// MARK: - When the screen saver began (macOS gives savers no start or stop per session any more)

private let t0 = Date(timeIntervalSince1970: 1_000_000)

@Test func sessionStartsAfterIdleTime() {
    // Nothing touched for 700 s, screen saver after 600 s: it began 600 s after the last touch.
    let start = saverSessionStart(now: t0, idle: 700, idleTime: 600, manual: nil)
    #expect(start == t0.addingTimeInterval(-100))
}

@Test func noSessionWhileStillUnderIdleTime() {
    #expect(saverSessionStart(now: t0, idle: 300, idleTime: 600, manual: nil) == nil)
    #expect(saverSessionStart(now: t0, idle: 0.5, idleTime: 600, manual: nil) == nil)
}

@Test func idleTimeZeroMeansNeverByItself() {
    #expect(saverSessionStart(now: t0, idle: 5000, idleTime: 0, manual: nil) == nil)
    #expect(saverSessionStart(now: t0, idle: 5000, idleTime: nil, manual: nil) == nil)
}

@Test func manualStartCountsUntilTheUserMoves() {
    let pressed = t0.addingTimeInterval(-20)
    // The click on Start was the last touch.
    #expect(saverSessionStart(now: t0, idle: 20.3, idleTime: 600, manual: pressed) == pressed)
    // Then the mouse moved: that session is over.
    #expect(saverSessionStart(now: t0, idle: 3, idleTime: 600, manual: pressed) == nil)
}

@Test func oldManualStampLosesToIdleStart() {
    let pressed = t0.addingTimeInterval(-5000)
    let start = saverSessionStart(now: t0, idle: 700, idleTime: 600, manual: pressed)
    #expect(start == t0.addingTimeInterval(-100))
}

@Test func slideFollowsTheClock() {
    let start = t0
    #expect(saverSlide(start: start, now: t0.addingTimeInterval(9), seconds: 10, count: 4) == 0)
    #expect(saverSlide(start: start, now: t0.addingTimeInterval(10), seconds: 10, count: 4) == 1)
    #expect(saverSlide(start: start, now: t0.addingTimeInterval(45), seconds: 10, count: 4) == 0)
    #expect(saverSlide(start: start, now: t0.addingTimeInterval(-3), seconds: 10, count: 4) == 0)
    #expect(saverSlide(start: start, now: t0.addingTimeInterval(99), seconds: 10, count: 1) == 0)
}

@Test func slideStopsAfterThreeHours() {
    // Display long off: no more rendering a 4K picture every few seconds.
    #expect(saverSlide(start: t0, now: t0.addingTimeInterval(3 * 3600 + 15), seconds: 10, count: 4) == nil)
}

// MARK: - Installing

@Test func theSaverOutOfADownloadedAppIsNotHeldBack() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let parts = ["", "Contents", "Contents/MacOS", "Contents/MacOS/Widewall"], code = parts[3]
    let bundled = dir.appendingPathComponent("Bundled.saver"), installed = dir.appendingPathComponent("Installed.saver")
    try FileManager.default.createDirectory(at: bundled.appendingPathComponent(parts[2]), withIntermediateDirectories: true)
    try Data("code".utf8).write(to: bundled.appendingPathComponent(code))
    let flag = Array("0083;00000000;Safari;".utf8)
    for p in parts { #expect(setxattr(bundled.appendingPathComponent(p).path, "com.apple.quarantine", flag, flag.count, 0, 0) == 0) }

    try copyApprovedSaver(bundled, to: installed)

    for p in parts { #expect(getxattr(installed.appendingPathComponent(p).path, "com.apple.quarantine", nil, 0, 0, 0) == -1, "\(p)") }
    #expect(try Data(contentsOf: installed.appendingPathComponent(code)) == Data("code".utf8))
}
