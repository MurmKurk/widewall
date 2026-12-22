import CoreGraphics
import Foundation
import Testing
@testable import WidewallCore

private let laptop = ScreenSpec(id: "Built-in-3024x1964", name: "Built-in", px: .init(width: 3024, height: 1964), mm: .init(width: 302, height: 196), originX: 3840, isMain: false, isBuiltin: true)
private let left = ScreenSpec(id: "Wide-2560x1080", name: "Wide", px: .init(width: 2560, height: 1080), mm: .init(width: 800, height: 335), originX: -2560, isMain: false, originY: 0, pointHeight: 1080)
private let right = ScreenSpec(id: "Fine-3840x2160", name: "Fine", px: .init(width: 3840, height: 2160), mm: .init(width: 697, height: 392), originX: 0, isMain: true, originY: 0, pointHeight: 1080)

@Test func aNewSetupStandsLikeTheOldLayout() {
    // Existing users keep the same picture: same gap, same alignment.
    let old = CanvasLayout(screens: [left, right], gapMM: 18, align: .top)
    let new = CanvasLayout(screens: [left, right], setup: Setup(name: "Home desk", screens: [left, right], gapMM: 18, align: .top))
    #expect(new.size == old.size)
    expectClose(new.rects[left.id]!, old.rects[left.id]!, 0.001)
    expectClose(new.rects[right.id]!, old.rects[right.id]!, 0.001)
    #expect(new.screens.map(\.id) == [left.id, right.id])
    #expect(new.lift > 60)
}

@Test func aLaptopStandsOnTheDesk() {
    var l = laptop; l.originX = 1920; l.pointHeight = 982; l.originY = 0
    let s = Setup(name: "x", screens: [right, l], gapMM: 18, align: .top)
    #expect(s.frames[l.id]!.minY == 16)
    #expect(s.frames[right.id]!.minY > 60)
}

@Test func setupIsFoundForTheSameDisplays() {
    let home = Setup(name: "Home desk", screens: [left, right]), go = Setup(name: "On the go", screens: [laptop])
    #expect(setup(for: [right, left], in: [go, home])?.name == "Home desk")
    #expect(setup(for: [laptop], in: [go, home])?.name == "On the go")
    #expect(setup(for: [right], in: [go, home]) == nil)
    // Another resolution on the same monitor is still the same desk.
    var scaled = right; scaled.id = "Fine-5120x2880"
    #expect(setup(for: [scaled, left], in: [go, home])?.name == "Home desk")
}

@Test func setupNamesSayWhatTheyAre() {
    #expect(newSetupName(for: [laptop], taken: []) == "On the go")
    #expect(newSetupName(for: [left, right], taken: []) == "Home desk")
    #expect(newSetupName(for: [left, right], taken: ["Home desk"]) == "Desk 2")
    #expect(newSetupName(for: [left], taken: ["Home desk", "Desk 2"]) == "Desk 3")
}

@Test func gapsSideBySideAndAboveEachOther() throws {
    var s = Setup(name: "x", screens: [left, right], gapMM: 18, align: .top)
    let seam = try #require(s.seams.first)
    #expect(s.seams.count == 1 && !seam.stacked && seam.a == left.id && seam.b == right.id && abs(seam.gap - 18) < 0.001)
    let before = s.frames[left.id]!
    s.setGap(seam, to: 23.4)
    #expect(abs(s.seams[0].gap - 23.4) < 0.001)
    #expect(s.frames[left.id]! == before)
    s.setGap(s.seams[0], to: 900)
    #expect(s.seams[0].gap == 400)
    s.setGap(s.seams[0], to: -3)
    #expect(s.seams[0].gap == 0)

    var above = left; above.originX = 0; above.originY = 1080
    var stack = Setup(name: "x", screens: [above, right], gapMM: 18, align: .top)
    let v = try #require(stack.seams.first)
    #expect(stack.seams.count == 1 && v.stacked && v.a == right.id && v.b == above.id && abs(v.gap - 18) < 0.001)
    stack.setGap(v, to: 40)
    #expect(abs(stack.frames[above.id]!.minY - stack.frames[right.id]!.maxY - 40) < 0.001)
}

@Test func thirdDisplayMovesAlongWithItsGap() {
    var third = right; third.id = "Third"; third.originX = 1920
    var s = Setup(name: "x", screens: [left, right, third], gapMM: 18, align: .top)
    #expect(s.seams.count == 2)
    let far = s.frames["Third"]!.minX
    s.setGap(s.seams[0], to: 28)
    #expect(abs(s.frames["Third"]!.minX - far - 10) < 0.001)
    #expect(abs(s.seams[1].gap - 18) < 0.001)
}

@Test func movingADisplaySnapsToItsNeighbours() {
    let s = Setup(name: "x", screens: [left, right], gapMM: 18, align: .top)
    let r = s.frames[right.id]!, l = s.frames[left.id]!
    // 4 mm away from the same lower edge: snaps to it. Alt (snap 0) leaves it where it is.
    let near = CGPoint(x: r.minX + 60, y: l.minY + 4)
    #expect(s.moved(right.id, to: near, snap: 6).frames[right.id]!.origin == CGPoint(x: r.minX + 60, y: l.minY))
    #expect(s.moved(right.id, to: near, snap: 0).frames[right.id]!.origin == near)
    // Two displays can't stand in the same place: it is pushed out on the nearest side.
    let pushed = s.moved(right.id, to: CGPoint(x: l.maxX - 30, y: l.minY), snap: 0).frames[right.id]!
    #expect(pushed.minX >= l.maxX)
    // Below the desk does not exist.
    #expect(s.moved(right.id, to: CGPoint(x: r.minX, y: -50), snap: 0).frames[right.id]!.minY == 0)
}

@Test func setupSurvivesSavingAndOldSettingsLoad() throws {
    var st = Settings()
    st.setups = [Setup(name: "Home desk", screens: [left, right])]
    let back = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(st))
    #expect(back.setups == st.setups)
    #expect(try JSONDecoder().decode(Settings.self, from: Data("{\"gapMM\": 21}".utf8)).setups.isEmpty)
}

@Test func deskUsesTheSizesOfTheSetup() {
    var st = Settings()
    var home = Setup(name: "Home desk", screens: [left, right])
    home.frames[right.id]!.size = CGSize(width: 600, height: 340)
    st.setups = [home]
    let layout = desk([left, right], st)
    #expect(layout.rects[right.id]!.size == CGSize(width: 600, height: 340))
    #expect(layout.screens.first { $0.id == right.id }!.mm == CGSize(width: 600, height: 340))
    // No setup yet: the default one.
    #expect(desk([left, right], Settings()).size == CanvasLayout(screens: [left, right]).size)
}

@Test func stageFollowsTheDesign() {
    // Values from the design: 52 band, 98 free on top, at most 1.3 points per mm.
    let layout = CanvasLayout(screens: [left, right], setup: Setup(name: "x", screens: [left, right]))
    let g = StageGeometry(size: CGSize(width: 1440, height: 600), layout: layout)
    #expect(g.deskY == 548)
    let l = g.rect(layout.rects[left.id]!), r = g.rect(layout.rects[right.id]!)
    #expect(l.minX >= 40 - 0.001 && r.maxX <= 1400 + 0.001)
    #expect(abs(l.minX - (1440 - r.maxX)) < 0.001)
    #expect(min(l.minY, r.minY) >= 98 - 0.001)
    #expect(abs(r.width / r.height - 697 / 392) < 0.001)
    #expect(abs(g.deskY - r.maxY - (layout.lift + layout.size.height - layout.rects[right.id]!.maxY) * g.scale) < 0.001)
    #expect(StageGeometry(size: CGSize(width: 20, height: 20), layout: layout).scale == 0.12)
}

@Test func standsUnderDisplaysOnly() {
    var above = left; above.originX = 0; above.originY = 1080
    let layout = CanvasLayout(screens: [above, right], setup: Setup(name: "x", screens: [above, right], gapMM: 18, align: .top))
    let parts = stands(layout)
    // Neck and foot of the lower display; the upper one hangs above it.
    #expect(parts.count == 2)
    #expect(parts.allSatisfy { $0.rect.minX >= layout.rects[right.id]!.minX && $0.rect.maxX <= layout.rects[right.id]!.maxX })
    let foot = parts.first { $0.kind == .foot }!
    #expect(abs(foot.rect.width - 230) < 0.001 && foot.rect.height == 6)
}

/// While you drag a display, the drawing holds still: only the dragged one moves, exactly with the pointer.
@Test func theDrawingHoldsStillWhileADisplayMoves() throws {
    let was = Setup(name: "", screens: [uw, k4]), old = CanvasLayout(screens: [uw, k4], setup: was)
    let g = StageGeometry(size: CGSize(width: 1200, height: 500), layout: old)
    for (moved, still) in [("4K", "UW"), ("UW", "4K")] {
        var now = was
        now.frames[moved] = now.frames[moved]!.offsetBy(dx: moved == "UW" ? -70 : 70, dy: 55)
        let layout = CanvasLayout(screens: [uw, k4], setup: now), held = g.moved(from: was.box, to: now.box)
        let a = held.rect(layout.rects[still]!), b = g.rect(old.rects[still]!)
        #expect(abs(a.minX - b.minX) < 0.001 && abs(a.minY - b.minY) < 0.001 && abs(a.width - b.width) < 0.001)
        let c = held.rect(layout.rects[moved]!), d = g.rect(old.rects[moved]!)
        #expect(abs(c.minX - d.minX - (moved == "UW" ? -70 : 70) * g.scale) < 0.001 && abs(c.minY - d.minY + 55 * g.scale) < 0.001)
        #expect(held.deskY == g.deskY)
    }
}

@Test func anotherSizeKeepsTheGapsAndTheTopEdge() throws {
    var s = Setup(name: "", screens: [uw, k4])
    let gap = try #require(s.seams.first).gap, top = s.frames["UW"]!.maxY
    s.resize("UW", to: CGSize(width: 700, height: 300))
    #expect(s.frames["UW"]!.size == CGSize(width: 700, height: 300) && abs(s.frames["UW"]!.maxY - top) < 0.001)
    #expect(abs(try #require(s.seams.first).gap - gap) < 0.001)
}

/// The calibration lines cross in the middle of a gap, halfway the edges that face each other: there you compare two displays.
@Test func guidesCrossInTheMiddleOfAGap() throws {
    let s = Setup(name: "", screens: [uw, k4]), layout = CanvasLayout(screens: [uw, k4], setup: s)
    let a = layout.rects["UW"]!, b = layout.rects["4K"]!, seam = try #require(s.seams.first), c = try #require(crossing(seam, in: layout))
    #expect(abs(c.at.x - (a.maxX + b.minX) / 2) < 0.001)
    #expect(abs(c.at.y - (max(a.minY, b.minY) + min(a.maxY, b.maxY)) / 2) < 0.001)
    // The circle stays on both displays.
    #expect(c.radius > 50 && c.at.y - c.radius > max(a.minY, b.minY) && c.at.y + c.radius < min(a.maxY, b.maxY))
}

@Test func guidesCrossBetweenStackedDisplaysToo() throws {
    var s = Setup(name: "", screens: [uw, k4])
    s.frames["4K"]!.origin = CGPoint(x: s.frames["UW"]!.minX + 40, y: s.frames["UW"]!.maxY + 20)
    let layout = CanvasLayout(screens: [uw, k4], setup: s), seam = try #require(s.seams.first { $0.stacked })
    let c = try #require(crossing(seam, in: layout)), below = layout.rects[seam.a]!, above = layout.rects[seam.b]!
    #expect(abs(c.at.y - (above.maxY + below.minY) / 2) < 0.001)
    #expect(abs(c.at.x - (max(above.minX, below.minX) + min(above.maxX, below.maxX)) / 2) < 0.001)
}

/// Every display off or unplugged: an empty desk, not a crash.
@Test func aDeskWithoutDisplaysIsEmpty() {
    let layout = desk([], Settings())
    #expect(layout.screens.isEmpty && layout.size == .zero)
    #expect(plan(Wallpaper(name: "A", files: ["*": "/a.png"], key: .init(path: "/a.png", size: 1, mtime: 1), mode: .spread, source: .mine),
                 layout: layout, imageSizes: ["/a.png": CGSize(width: 64, height: 36)], isDark: false).isEmpty)
}
