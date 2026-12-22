import Foundation
import CoreGraphics
import Testing
@testable import WidewallCore

@Test func discoverSortingMapsToWallhaven() {
    #expect(DiscoverSort.favorites.query == ("favorites", nil))
    #expect(DiscoverSort.topMonth.query == ("toplist", "1M"))
    #expect(DiscoverSort.newest.query == ("date_added", nil))
    #expect(DiscoverSort.allCases.map(\.label) == ["Most favorited", "Top this week", "Top this month", "Top this year", "Newest", "Random"])
}

@Test func discoveredFileNameIsStable() {
    let u = URL(string: "https://w.wallhaven.cc/full/qz/wallhaven-qzvw3r.jpg")!
    #expect(discoveredFileName(u) == "wallhaven-qzvw3r.jpg")
    let p = URL(string: "https://example.com/wp/10-0_10.14-Mojave-Day.jpg?x=1")!
    #expect(discoveredFileName(p) == "10-0_10.14-Mojave-Day.jpg")
}

/// A website chooses the address. Whatever it says, the file lands in the folder and is not hidden.
@Test(arguments: ["https://a.nl/x/..%2F..%2FLibrary%2FLaunchAgents%2Fevil.plist", "https://a.nl/x/%2E%2E", "https://a.nl/x/..%2F", "https://a.nl/", "https://a.nl/x/.hidden.jpg"])
func discoveredFileStaysInItsFolder(address: String) throws {
    let folder = URL(fileURLWithPath: "/tmp/Discovered", isDirectory: true)
    let file = folder.appendingPathComponent(discoveredFileName(try #require(URL(string: address)))).standardizedFileURL
    #expect(file.deletingLastPathComponent().path == folder.standardizedFileURL.path)
    #expect(!file.lastPathComponent.hasPrefix("."))
}

@Test func onlyHttpsIsAPictureFromTheWeb() throws {
    func web(_ addresses: String...) throws -> Bool { isFromTheWeb(try addresses.map { try #require(URL(string: $0)) }) }
    let picture = "https://w.wallhaven.cc/full/qz/wallhaven-qzvw3r.jpg"
    #expect(try web(picture, "HTTPS://512pixels.net/a.jpg"))
    for other in ["file:///etc/hosts", "http://w.wallhaven.cc/a.jpg", "ftp://a.nl/a.jpg", "a.jpg"] { #expect(try !web(picture, other), "\(other)") }
}
