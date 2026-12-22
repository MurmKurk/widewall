import CoreGraphics
import Foundation
import Testing
@testable import WidewallCore

/// A display described the way macOS reports it: frame in points, y up from the main display's bottom edge.
private func display(_ id: String, mm: CGSize, x: CGFloat, y: CGFloat, h: CGFloat, w: CGFloat = 1920, main: Bool = false) -> ScreenSpec {
    ScreenSpec(id: id, name: id, px: .init(width: w * 2, height: h * 2), mm: mm, originX: x, isMain: main, originY: y, pointHeight: h)
}

private let monitor = display("M", mm: .init(width: 600, height: 340), x: 0, y: 800, h: 1080, main: true)
private let laptop = display("L", mm: .init(width: 300, height: 200), x: 200, y: 0, h: 800, w: 1440)

@Test func displaysSideBySideShareOneRow() {
    // Same top edge, one a bit lower: still a single row, laid out exactly as before the rows existed.
    let left = display("A", mm: .init(width: 500, height: 300), x: -1920, y: 100, h: 1000)
    let right = display("B", mm: .init(width: 500, height: 300), x: 0, y: 0, h: 1080, main: true)
    let c = CanvasLayout(screens: [right, left])
    #expect(c.screens.map(\.id) == ["A", "B"])
    #expect(abs(c.size.width - 1018) < 0.001 && abs(c.size.height - 300) < 0.001)
    #expect(c.rects["A"] == CGRect(x: 0, y: 0, width: 500, height: 300))
    #expect(c.rects["B"] == CGRect(x: 518, y: 0, width: 500, height: 300))
}

@Test func aDisplayBelowAnotherGetsItsOwnRowAndTheSameGap() {
    let c = CanvasLayout(screens: [laptop, monitor], gapMM: 18)
    #expect(c.screens.map(\.id) == ["M", "L"])                       // top row first
    #expect(abs(c.size.width - 600) < 0.001)                         // the wider row sets the width
    #expect(abs(c.size.height - (340 + 18 + 200)) < 0.001)
    #expect(c.rects["M"] == CGRect(x: 0, y: 0, width: 600, height: 340))
    #expect(c.rects["L"] == CGRect(x: 150, y: 358, width: 300, height: 200))   // centred under the monitor
}

@Test func twoOnTopAndOneBelow() {
    let a = display("A", mm: .init(width: 400, height: 250), x: 0, y: 1080, h: 1080)
    let b = display("B", mm: .init(width: 400, height: 250), x: 1920, y: 1080, h: 1080)
    let c = display("C", mm: .init(width: 300, height: 200), x: 900, y: 0, h: 800)
    let layout = CanvasLayout(screens: [c, b, a], gapMM: 10)
    #expect(layout.screens.map(\.id) == ["A", "B", "C"])
    #expect(abs(layout.size.width - 810) < 0.001 && abs(layout.size.height - 460) < 0.001)
    #expect(layout.rects["C"] == CGRect(x: 255, y: 260, width: 300, height: 200))
}

@Test func touchingButStackedDisplaysAreSeparateRows() {
    let top = display("T", mm: .init(width: 500, height: 300), x: 0, y: 1080, h: 1080)
    let bottom = display("B", mm: .init(width: 500, height: 300), x: 0, y: 0, h: 1080)
    let c = CanvasLayout(screens: [bottom, top], gapMM: 12)
    #expect(abs(c.size.height - 612) < 0.001 && abs(c.size.width - 500) < 0.001)
}

@Test func unknownPointHeightsKeepASingleRow() {
    // Specs built without a frame height (older callers, tests) must lay out as one row.
    #expect(CanvasLayout(screens: [uw, k4]).rects.count == 2)
    #expect(abs(CanvasLayout(screens: [uw, k4]).size.height - 400.5) < 0.001)
}

@Test func identicalMonitorsGetDistinctIDs() {
    #expect(ScreenSpec.uniqueIDs(["A-1x1", "B-1x1", "A-1x1", "A-1x1"]) == ["A-1x1", "B-1x1", "A-1x1#2", "A-1x1#3"])
    #expect(ScreenSpec.uniqueIDs(["A-1x1", "B-1x1"]) == ["A-1x1", "B-1x1"])
    #expect(ScreenSpec.screenName(ofID: "LG ULTRAFINE-3840x2160#2") == "LG ULTRAFINE")
}
