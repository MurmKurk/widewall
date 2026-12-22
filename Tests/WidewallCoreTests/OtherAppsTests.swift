import Testing
@testable import WidewallCore

@Test func recognisesOtherWallpaperApps() {
    let found = OtherWallpaperApps.conflicting(running: ["com.apple.finder", "nl.murmweb.livewall", "com.cattlea.SpreadPaper", "nl.murmweb.widewall"])
    #expect(found.map(\.name) == ["SpreadPaper", "Livewall"])
}

@Test func knowsAllThree() {
    #expect(Set(OtherWallpaperApps.known.map(\.bundleID)) == ["com.cattlea.SpreadPaper", "com.HobbyistSoftware.mmw", "nl.murmweb.livewall"])
}
