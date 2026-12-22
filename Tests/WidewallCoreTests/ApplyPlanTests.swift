import Foundation
import CoreGraphics
import Testing
@testable import WidewallCore

private let layout = CanvasLayout(screens: [uw, k4])
private func wp(_ files: [String: String], _ mode: Mode, source: Source = .mine, dark: [String: String]? = nil) -> Wallpaper {
    Wallpaper(name: "t", files: files, darkFiles: dark, key: .init(path: "/x", size: 0, mtime: 0), mode: mode, source: source)
}

@Test func opMaatSetIsDirect() {
    let w = wp(["UW": "/uw.png", "4K": "/4k.png"], .perScreen)
    let p = plan(w, layout: layout, imageSizes: ["/uw.png": uw.px, "/4k.png": k4.px], isDark: false)
    #expect(p == ["UW": .direct(path: "/uw.png"), "4K": .direct(path: "/4k.png")])
}

@Test func appleHeicNormalIsDirectEverywhere() {
    let w = wp(["*": "/Sonoma.heic"], .normal, source: .apple)
    let p = plan(w, layout: layout, imageSizes: ["/Sonoma.heic": .init(width: 6016, height: 6016)], isDark: false)
    #expect(p == ["UW": .direct(path: "/Sonoma.heic"), "4K": .direct(path: "/Sonoma.heic")])
}

@Test func spreadRendersBothScreens() throws {
    let w = wp(["*": "/ridge.png"], .spread)
    let p = plan(w, layout: layout, imageSizes: ["/ridge.png": .init(width: 1800, height: 763)], isDark: false)
    guard case let .render(src, crop, out) = try #require(p["4K"]) else { Issue.record("no render"); return }
    #expect(src == "/ridge.png" && out == k4.px)
    expectClose(crop, CGRect(x: 970.4, y: 144.75, width: 829.6, height: 473.5), 0.05)
    guard case let .render(_, cropU, outU) = try #require(p["UW"]) else { Issue.record("no render"); return }
    #expect(outU == uw.px)
    expectClose(cropU, CGRect(x: 0, y: 144.75, width: 949.12, height: 400.43), 0.05)
}

@Test func normalExactFitIsDirectElseRender() {
    let w = wp(["*": "/a.png"], .normal)
    let p = plan(w, layout: layout, imageSizes: ["/a.png": k4.px], isDark: false)
    #expect(p["4K"] == .direct(path: "/a.png"))
    guard case .render(_, _, let out) = p["UW"] else { Issue.record("UW moet renderen"); return }
    #expect(out == uw.px)
}

@Test func movedNormalIsRendered() {
    var w = wp(["*": "/a.png"], .normal)
    w.perScreen["4K"] = Placement(zoom: 1.5)
    let p = plan(w, layout: layout, imageSizes: ["/a.png": k4.px], isDark: false)
    guard case .render = p["4K"] else { Issue.record("verschoven moet renderen"); return }
}

@Test func extraScreenGetsMainImage() {
    let third = ScreenSpec(id: "3", name: "Derde", px: .init(width: 1920, height: 1080), mm: .init(width: 527, height: 296), originX: 1920, isMain: false)
    let w = wp(["UW": "/uw.png", "4K": "/4k.png"], .perScreen)
    let p = plan(w, layout: CanvasLayout(screens: [uw, k4, third]), imageSizes: ["/uw.png": uw.px, "/4k.png": k4.px], isDark: false)
    guard case let .render(src, _, out) = p["3"] else { Issue.record("third display is missing"); return }
    #expect(src == "/4k.png" && out == third.px)
}

@Test func darkFilesWhenDark() {
    let w = wp(["*": "/day.png"], .spread, dark: ["*": "/night.png"])
    let sizes = ["/day.png": CGSize(width: 3840, height: 1080), "/night.png": CGSize(width: 3840, height: 1080)]
    guard case let .render(src, _, _) = plan(w, layout: layout, imageSizes: sizes, isDark: true)["UW"] else { Issue.record("no render"); return }
    #expect(src == "/night.png")
}

@Test func missingSizeSkipsScreen() {
    let w = wp(["*": "/weg.png"], .spread)
    #expect(plan(w, layout: layout, imageSizes: [:], isDark: false).isEmpty)
}

@Test func otherResolutionStillFindsItsOwnImage() {
    // The 4K display is set to "More Space": other pixels, so another ID, but the same display.
    let scaled = ScreenSpec(id: ScreenSpec.makeID(name: "LG ULTRAFINE", px: .init(width: 5120, height: 2880)), name: "LG ULTRAFINE",
                            px: .init(width: 5120, height: 2880), mm: k4.mm, originX: 0, isMain: true)
    let wide = ScreenSpec(id: ScreenSpec.makeID(name: "LG ULTRAWIDE", px: uw.px), name: "LG ULTRAWIDE", px: uw.px, mm: uw.mm, originX: -2560, isMain: false)
    var w = wp(["LG ULTRAWIDE-2560x1080": "/uw.png", "LG ULTRAFINE-3840x2160": "/4k.png"], .perScreen)
    w.perScreen["LG ULTRAFINE-3840x2160"] = Placement(zoom: 1.5)
    let a = plan(w, layout: CanvasLayout(screens: [wide, scaled]), imageSizes: ["/uw.png": uw.px, "/4k.png": k4.px], isDark: false)
    guard case .render(let src, let crop, _) = a[scaled.id] else { Issue.record("no render for 4K"); return }
    #expect(src == "/4k.png")
    #expect(crop.width < 3840)   // zoom 1.5 is meegenomen
}

@Test func screenKeyLookupFallsBackToSameName() {
    #expect(ScreenSpec.screenName(ofID: "LG ULTRAFINE-3840x2160") == "LG ULTRAFINE")
    #expect(ScreenSpec.screenName(ofID: "*") == "*")
    let d = ["LG ULTRAFINE-3840x2160": 1]
    #expect(d.forScreen(id: "LG ULTRAFINE-5120x2880", name: "LG ULTRAFINE") == 1)
    #expect(d.forScreen(id: "LG ULTRAWIDE-2560x1080", name: "LG ULTRAWIDE") == nil)
}

/// What the stage in the app draws has to be exactly what lands on the displays.
@Test(arguments: Mode.allCases) func stagePictureMatchesTheRealCrop(mode: Mode) {
    let layout = CanvasLayout(screens: [uw, k4]), px = CGSize(width: 7680, height: 2160)
    let w = Wallpaper(name: "x", files: ["*": "/p.jpg"], key: .init(path: "/p.jpg", size: 1, mtime: 1), mode: mode,
                      spread: .init(offset: .init(width: 40, height: 10), zoom: 1.4), perScreen: ["4K": .init(offset: .init(width: -30, height: 0), zoom: 1.2)], source: .mine)
    let actions = plan(w, layout: layout, imageSizes: ["/p.jpg": px], isDark: false)
    let frames = pictureFrames(w, layout: layout, imageSizes: ["/p.jpg": px], isDark: false)
    #expect(frames.count == 2)
    for s in layout.screens {
        let f = frames[s.id]!, r = layout.rects[s.id]!
        #expect(f.path == "/p.jpg")
        guard case .render(_, let crop, _)? = actions[s.id] else { Issue.record("no crop"); return }
        let k = f.rect.width / px.width
        expectClose(CGRect(x: (r.minX - f.rect.minX) / k, y: (r.minY - f.rect.minY) / k, width: r.width / k, height: r.height / k), crop, 0.01)
    }
}

/// The dark version is gone: the light one stands there at night too, instead of nothing.
@Test func withoutItsDarkFileTheLightOneStays() {
    let w = Wallpaper(name: "A", files: ["*": "/day.jpg"], darkFiles: ["*": "/night.jpg"], key: .init(path: "/day.jpg", size: 1, mtime: 1), mode: .spread, source: .discovered)
    let layout = CanvasLayout(screens: [uw, k4]), px = CGSize(width: 6400, height: 2160)
    func sources(_ sizes: [String: CGSize]) -> Set<String> {
        Set(plan(w, layout: layout, imageSizes: sizes, isDark: true).values.map { if case .render(let s, _, _) = $0 { s } else { "" } })
    }
    #expect(sources(["/day.jpg": px]) == ["/day.jpg"])
    #expect(sources(["/day.jpg": px, "/night.jpg": px]) == ["/night.jpg"])
}
