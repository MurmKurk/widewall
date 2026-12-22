import Foundation
import Testing
@testable import WidewallCore

private let ids = (0..<5).map { _ in UUID() }

/// Wallpapers that all point at a file that exists.
private func library(_ ids: [UUID]) -> [Wallpaper] {
    ids.map { Wallpaper(id: $0, name: "w", files: ["*": "/etc/hosts"], key: .init(path: "/etc/hosts", size: 1, mtime: 1), mode: .normal, source: .mine) }
}

@Test func shuffleWithoutRepeats() {
    var rng = SeededRNG(seed: 1); var bag = ShuffleBag()
    let first = (0..<5).compactMap { _ in bag.next(from: ids, rng: &rng) }
    #expect(Set(first).count == 5)
    #expect(bag.next(from: ids, rng: &rng) != nil)
}

@Test func removedItemNeverReturns() {
    var rng = SeededRNG(seed: 2); var bag = ShuffleBag()
    _ = bag.next(from: ids, rng: &rng)
    let smaller = Array(ids.dropLast())
    for _ in 0..<12 { #expect(bag.next(from: smaller, rng: &rng) != ids.last) }
    #expect(bag.next(from: [], rng: &rng) == nil)
}

@Test func nextFireTimes() {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
    let d0630 = cal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 6, minute: 30))!
    let d0710 = cal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 7, minute: 10))!
    #expect(nextFire(after: d0630, interval: .daily0700, calendar: cal) == cal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 7)))
    #expect(nextFire(after: d0710, interval: .daily0700, calendar: cal) == cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 7)))
    #expect(nextFire(after: d0630, interval: .m30, calendar: cal) == d0630.addingTimeInterval(1800))
    #expect(nextFire(after: d0630, interval: .m5, calendar: cal) == d0630.addingTimeInterval(300))
    #expect(nextFire(after: d0630, interval: .h3, calendar: cal) == d0630.addingTimeInterval(10800))
    #expect(nextFire(after: d0630, interval: .off, calendar: cal) == nil)
    #expect(nextFire(after: d0630, interval: .atLogin, calendar: cal) == nil)
    #expect(Interval.allCases.count == 8)
}

@Test func lightAndDarkSlot() {
    let l = UUID(), dk = UUID()
    var s = Settings(); s.lightRotation = l; s.darkRotation = dk
    #expect(activeRotation(settings: s, isDark: true) == dk)
    #expect(activeRotation(settings: s, isDark: false) == l)
    s.darkRotation = nil
    #expect(activeRotation(settings: s, isDark: true) == l)
}

@Test func folderPoolFollowsNewFilesAndSkipsNeverAndMissing() throws {
    let root = tempDir()
    makePNG(root.appendingPathComponent("a.png"), 64, 36)
    var lib = Scanner.scan(roots: [root], screens: [uw, k4], existing: [])
    let r = Rotation(name: "Map", folder: root.path, interval: .m30, order: .shuffle)
    #expect(pool(r, library: lib).count == 1)
    makePNG(root.appendingPathComponent("b.png"), 64, 36)
    makePNG(root.appendingPathComponent("c.png"), 64, 36)
    lib = Scanner.scan(roots: [root], screens: [uw, k4], existing: lib)
    #expect(pool(r, library: lib).count == 3)
    lib[lib.firstIndex { $0.name == "B" }!].never = true
    try FileManager.default.removeItem(at: root.appendingPathComponent("c.png"))
    #expect(pool(r, library: lib).map { id in lib.first(where: { w in w.id == id })!.name } == ["A"])
}

@Test func sequentialOrderWraps() {
    var rng = SeededRNG(seed: 3)
    let lib = ids.enumerated().map { i, id in Wallpaper(id: id, name: "\(i)", files: ["*": "/dev/null"], key: .init(path: "/dev/null", size: 0, mtime: 0), mode: .normal, source: .mine) }
    var r = Rotation(name: "Los", items: ids, interval: .m5, order: .sequential)
    let seq = (0..<6).compactMap { _ in r.advance(library: lib, rng: &rng) }
    #expect(seq == ids + [ids[0]])
}

/// The hour ruler shows what is coming, so what it shows has to be what really comes, also across a new shuffle.
@Test func forecastIsWhatReallyComes() {
    let lib = (0..<5).map { i in Wallpaper(name: "\(i)", files: ["*": "/bin/ls"], key: .init(path: "/bin/ls", size: 1, mtime: 1), mode: .normal, source: .mine) }
    var rng = SystemRandomNumberGenerator()
    for order in [Order.shuffle, .sequential] {
        var r = Rotation(name: "x", items: lib.map(\.id), interval: .h1, order: order)
        _ = r.advance(library: lib, rng: &rng)
        let coming = r.forecast(24, library: lib, rng: &rng)
        #expect(coming.count == 24)
        #expect((0..<24).map { _ in r.advance(library: lib, rng: &rng)! } == coming)
        #expect(zip(coming, coming.dropFirst()).allSatisfy { $0 != $1 }, "the same picture twice in a row")
    }
    var empty = Rotation(name: "x", interval: .h1, order: .shuffle)
    #expect(empty.forecast(24, library: lib, rng: &rng).isEmpty)
}

@Test func nextIsNeverThePictureThatIsAlreadyThere() {
    let lib = library(ids)
    for order in [Order.shuffle, .sequential] {
        var rng = SeededRNG(seed: 9)
        var r = Rotation(name: "r", items: ids, interval: .h1, order: order)
        for _ in 0..<20 {
            var peek = r, peekRNG = rng
            let first = peek.forecast(1, library: lib, avoiding: nil, rng: &peekRNG)[0]
            // The picture that would come next is already on the desk (picked by hand).
            #expect(r.forecast(3, library: lib, avoiding: first, rng: &rng)[0] != first)
            #expect(r.advance(library: lib, avoiding: first, rng: &rng) != first)
        }
    }
    // One picture only: that one, always.
    var rng = SeededRNG(seed: 1)
    var one = Rotation(name: "r", items: [ids[0]], interval: .h1, order: .shuffle)
    #expect(one.advance(library: lib, avoiding: ids[0], rng: &rng) == ids[0])
}

@Test func dayPlanTellsTheTruth() {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
    func at(_ day: Int, _ h: Int, _ m: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))! }
    let lib = library(ids), light = Rotation(name: "l", items: [ids[0], ids[1], ids[2]], interval: .h1, order: .sequential)
    var daily = Rotation(name: "d", items: [ids[3], ids[4]], interval: .daily0700, order: .sequential)
    daily.cursor = 1
    var rng = SeededRNG(seed: 3)

    // Every hour, changing at 20 past: at half past the hour the next one is there.
    var a: Rotation? = light, none: Rotation?
    let day = dayPlan(now: at(5, 10, 40), current: ids[2], next: at(5, 11, 20), light: &a, dark: &none, isLight: { _ in true }, library: lib, calendar: cal, rng: &rng)
    #expect(day.count == 24 && day[10] == ids[2] && day[11] == ids[0] && day[12] == ids[1] && day[13] == ids[2] && day[14] == ids[0])
    // 09:00 is already gone today, so it shows tomorrow's: 23 changes later than 10:40.
    #expect(day[9] == ids[(22) % 3])

    // Once a day: the same picture until 7 tomorrow.
    var d: Rotation? = daily
    var nothing: Rotation?
    let slow = dayPlan(now: at(5, 10, 40), current: ids[3], next: at(6, 7, 0), light: &d, dark: &nothing, isLight: { _ in true }, library: lib, calendar: cal, rng: &rng)
    #expect(slow[10] == ids[3] && slow[23] == ids[3] && slow[3] == ids[3] && slow[7] == ids[4] && slow[9] == ids[4])

    // Dark from 18:00: the dark rotation takes over right then, and light comes back at 8.
    var l: Rotation? = light, k: Rotation? = daily
    let both = dayPlan(now: at(5, 16, 40), current: ids[2], next: at(5, 17, 20), light: &l, dark: &k, isLight: { (8..<18).contains($0) }, library: lib, calendar: cal, rng: &rng)
    #expect(both[16] == ids[2] && both[17] == ids[0] && both[18] == ids[4] && both[23] == ids[4] && both[7] == ids[3] && both[8] == ids[1])
}
