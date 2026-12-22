import Foundation
import CoreGraphics
import Testing
@testable import WidewallCore

let uw = ScreenSpec(id: "UW", name: "LG ULTRAWIDE", px: .init(width: 2560, height: 1080), mm: .init(width: 802.8, height: 338.7), originX: -2560, isMain: false)
let k4 = ScreenSpec(id: "4K", name: "LG ULTRAFINE", px: .init(width: 3840, height: 2160), mm: .init(width: 701.7, height: 400.5), originX: 0, isMain: true)

@Test func canvasTopAligned() {
    let c = CanvasLayout(screens: [k4, uw])
    #expect(abs(c.size.width - 1522.5) < 0.01 && abs(c.size.height - 400.5) < 0.01)
    expectClose(c.rects["UW"]!, CGRect(x: 0, y: 0, width: 802.8, height: 338.7), 0.001)
    #expect(abs(c.rects["4K"]!.minX - 820.8) < 0.01)
    #expect(c.screens.map(\.id) == ["UW", "4K"])
}

@Test func canvasMiddleAndBottom() {
    #expect(abs(CanvasLayout(screens: [uw, k4], align: .middle).rects["UW"]!.minY - 30.9) < 0.01)
    #expect(abs(CanvasLayout(screens: [uw, k4], align: .bottom).rects["UW"]!.minY - 61.8) < 0.01)
}

@Test func singleAndThreeScreens() {
    let one = CanvasLayout(screens: [k4])
    #expect(one.size == k4.mm)
    let third = ScreenSpec(id: "3", name: "Derde", px: .init(width: 1920, height: 1080), mm: .init(width: 527, height: 296), originX: 1920, isMain: false)
    let three = CanvasLayout(screens: [uw, k4, third])
    #expect(abs(three.size.width - (802.8 + 701.7 + 527 + 2 * 18)) < 0.01)
    #expect(abs(three.rects["3"]!.minX - (802.8 + 18 + 701.7 + 18)) < 0.01)
}

@Test func spreadCrop1800() {
    let c = CanvasLayout(screens: [uw, k4]); let img = CGSize(width: 1800, height: 763)
    let u = sourceRect(imagePx: img, frameMM: c.size, targetMM: c.rects["UW"]!, placement: .init())
    let k = sourceRect(imagePx: img, frameMM: c.size, targetMM: c.rects["4K"]!, placement: .init())
    expectClose(u, CGRect(x: 0, y: 144.75, width: 949.12, height: 400.43), 0.05)
    expectClose(k, CGRect(x: 970.4, y: 144.75, width: 829.6, height: 473.5), 0.05)
}

@Test func offsetIsClamped() {
    let c = CanvasLayout(screens: [uw, k4])
    let u = sourceRect(imagePx: .init(width: 1800, height: 763), frameMM: c.size, targetMM: c.rects["UW"]!,
                       placement: .init(offset: .init(width: 0, height: 500)))
    #expect(abs(u.minY) < 0.01)
}

/// A display is sharp from 70% of its own pixels, soft from 40%, blurry below (the thresholds of the design).
@Test func sharpnessLevels() {
    func level(_ width: Double) -> Sharpness { sharpness(screenPx: k4.px, source: CGRect(x: 0, y: 0, width: width, height: width * 9 / 16)).1 }
    #expect(level(4719) == .sharp)
    #expect(level(3840 * 0.71) == .sharp)
    #expect(level(3840 * 0.69) == .soft)
    #expect(level(3840 * 0.41) == .soft)
    #expect(level(3840 * 0.39) == .blurry)
    #expect(abs(sharpness(screenPx: k4.px, source: CGRect(x: 0, y: 0, width: 1769.8, height: 1010.13)).0 - 2.17) < 0.01)
}

@Test func adviceSaysWhatHelps() {
    let layout = CanvasLayout(screens: [uw, k4])
    func advice(_ px: CGSize, zoom: CGFloat = 1) -> SharpAdvice {
        let w = Wallpaper(name: "x", files: ["*": "/p.jpg"], key: .init(path: "/p.jpg", size: 1, mtime: 1), mode: .spread, spread: .init(zoom: zoom), source: .mine)
        return sharpAdvice(sharpnessReport(w, layout: layout, imageSizes: ["/p.jpg": px], isDark: false), zoom: zoom, imageWidth: px.width)
    }
    #expect(advice(CGSize(width: 10240, height: 2880)) == .fine)
    // Sharp at 100%, too far zoomed in: zoom out.
    let z = advice(CGSize(width: 10240, height: 2880), zoom: 2.5)
    guard case .zoomOut(let names, let to) = z else { Issue.record("\(z)"); return }
    #expect(names == ["LG ULTRAFINE"] && to < 2.5 && to >= 1)
    #expect(advice(CGSize(width: 10240, height: 2880), zoom: to) == .fine)
    // Zooming out saves one display but not the other: say that first, about the one it saves.
    guard case .zoomOut(let saved, let half) = advice(CGSize(width: 4600, height: 1294), zoom: 1.6) else { Issue.record("no zoom advice"); return }
    #expect(saved == ["LG ULTRAWIDE"] && half > 1 && half < 1.6)
    guard case .larger(let left, _) = advice(CGSize(width: 4600, height: 1294), zoom: half) else { Issue.record("no advice after zooming out"); return }
    #expect(left == ["LG ULTRAFINE"])
    // Too few pixels at any zoom: name the width that would do, and that width really does.
    guard case .larger(let who, let width) = advice(CGSize(width: 3840, height: 1080)) else { Issue.record("no advice"); return }
    #expect(who == ["LG ULTRAFINE"] && Int(width) % 100 == 0)
    #expect(advice(CGSize(width: width, height: width * 1080 / 3840)) == .fine)
    #expect(advice(CGSize(width: width - 100, height: (width - 100) * 1080 / 3840)) != .fine)
}

@Test func normalOnOneScreen() {
    let r = sourceRect(imagePx: .init(width: 1800, height: 763), frameMM: k4.mm, targetMM: CGRect(origin: .zero, size: k4.mm), placement: .init())
    expectClose(r, CGRect(x: 231.59, y: 0, width: 1336.82, height: 763), 0.05)
}

@Test func dragMovesAndClamps() {
    let c = CanvasLayout(screens: [uw, k4]); let img = CGSize(width: 1800, height: 763)
    let p = Placement().dragged(byMM: .init(width: 0, height: 50), imagePx: img, frameMM: c.size)
    #expect(abs(p.offset.height - 50) < 0.01)
    let far = Placement().dragged(byMM: .init(width: 300, height: 900), imagePx: img, frameMM: c.size)
    #expect(far.offset.width == 0)                       // the width fits exactly: nothing to move
    #expect(abs(far.offset.height - 122.45) < 0.05)      // half of (645.4 - 400.5)
}

@Test func zoomBelowOneIsCover() {
    let c = CanvasLayout(screens: [uw, k4]); let img = CGSize(width: 1800, height: 763)
    let a = sourceRect(imagePx: img, frameMM: c.size, targetMM: c.rects["UW"]!, placement: .init(zoom: 0.5))
    let b = sourceRect(imagePx: img, frameMM: c.size, targetMM: c.rects["UW"]!, placement: .init())
    expectClose(a, b, 0.001)
}

@Test func physicalSizeFallbacks() {
    let pts = CGSize(width: 1920, height: 1080)
    #expect(resolveMM(reported: CGSize(width: 701.7, height: 400.5), points: pts, override: nil) == CGSize(width: 701.7, height: 400.5))
    #expect(abs(resolveMM(reported: .zero, points: pts, override: nil).width - 537.6) < 0.001)
    #expect(resolveMM(reported: CGSize(width: 701.7, height: 400.5), points: pts, override: CGSize(width: 600, height: 340)).height == 340)
}

/// 800 x 335 mm on 2560 x 1080 pixels: the pixels of this display are not square.
@Test func aPartFillsTheWholeDisplay() {
    let part = CGRect(x: 100, y: 50, width: 800, height: 335), t = filling(CGSize(width: 2560, height: 1080), with: part)
    let r = part.applying(t), top = CGPoint(x: 100, y: 50).applying(t)
    #expect(abs(r.minX) < 0.001 && abs(r.minY) < 0.001 && abs(r.width - 2560) < 0.001 && abs(r.height - 1080) < 0.001)
    #expect(abs(top.x) < 0.001 && abs(top.y - 1080) < 0.001)
}
