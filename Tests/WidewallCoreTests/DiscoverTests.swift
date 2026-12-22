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
