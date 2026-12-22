import CoreGraphics
import Foundation

/// What has to happen on one display.
public enum ScreenAction: Equatable, Sendable {
    /// The file fits already: set it as it is (keeps an Apple HEIC dynamic).
    case direct(path: String)
    /// Crop, and scale to the real size of the display.
    case render(source: String, crop: CGRect, outputPx: CGSize)
}

public extension Wallpaper {
    /// The file for one of `screens`. A display without a picture of its own gets the one of the main display.
    func file(for s: ScreenSpec, in screens: [ScreenSpec], isDark: Bool = false) -> String? {
        let files = isDark ? darkFiles ?? files : files
        return files.forScreen(s) ?? files["*"] ?? screens.first(where: \.isMain).flatMap { files.forScreen($0) } ?? files.sorted { $0.key < $1.key }.first?.value
    }
}

/// Decides per display what comes on it. `imageSizes` = path -> pixel size; a source without a size (gone or unreadable) is skipped.
public func plan(_ w: Wallpaper, layout: CanvasLayout, imageSizes: [String: CGSize], isDark: Bool) -> [String: ScreenAction] {
    // A dark version that is gone leaves the light one standing.
    let files = isDark ? w.files.merging((w.darkFiles ?? [:]).filter { imageSizes[$0.value] != nil }) { $1 } : w.files
    let main = layout.screens.first(where: \.isMain) ?? layout.screens.first
    let mainFile = files["*"] ?? main.flatMap { files.forScreen($0) } ?? files.sorted { $0.key < $1.key }.first?.value
    var out: [String: ScreenAction] = [:]

    func normal(_ path: String, on s: ScreenSpec, placement: Placement?) -> ScreenAction? {
        guard let size = imageSizes[path] else { return nil }
        let p = placement ?? Placement()
        if w.source == .apple && w.mode == .normal { return .direct(path: path) }
        if size == s.px && p == Placement() && !isVideo(path) { return .direct(path: path) }
        let crop = sourceRect(imagePx: size, frameMM: s.mm, targetMM: CGRect(origin: .zero, size: s.mm), placement: p)
        return .render(source: path, crop: crop, outputPx: s.px)
    }

    switch w.mode {
    case .spread:
        guard let src = mainFile, let size = imageSizes[src] else { return [:] }
        for s in layout.screens {
            guard let target = layout.rects[s.id] else { continue }
            let crop = sourceRect(imagePx: size, frameMM: layout.size, targetMM: target, placement: w.spread)
            out[s.id] = .render(source: src, crop: crop, outputPx: s.px)
        }
    case .normal:
        guard let src = mainFile else { return [:] }
        for s in layout.screens { out[s.id] = normal(src, on: s, placement: w.perScreen.forScreen(s)) }
    case .perScreen:
        for s in layout.screens {
            // A display without a picture of its own gets the one of the main display, in Normal.
            guard let src = files.forScreen(s) ?? mainFile else { continue }
            out[s.id] = normal(src, on: s, placement: w.perScreen.forScreen(s))
        }
    }
    return out.compactMapValues { $0 }
}

/// Where the whole picture lies around each display, in canvas mm: for the stage, which draws the desk with the picture on it.
public func pictureFrames(_ w: Wallpaper, layout: CanvasLayout, imageSizes: [String: CGSize], isDark: Bool) -> [String: PictureFrame] {
    var out: [String: PictureFrame] = [:]
    for (id, action) in plan(w, layout: layout, imageSizes: imageSizes, isDark: isDark) {
        guard let r = layout.rects[id], let s = layout.screens.first(where: { $0.id == id }) else { continue }
        let path = switch action { case .direct(let p): p; case .render(let p, _, _): p }
        guard let px = imageSizes[path] else { continue }
        if w.mode == .spread {
            out[id] = PictureFrame(path: path, rect: imageFrameMM(imagePx: px, frameMM: layout.size, placement: w.spread))
        } else {
            let f = imageFrameMM(imagePx: px, frameMM: s.mm, placement: w.perScreen.forScreen(s) ?? Placement())
            out[id] = PictureFrame(path: path, rect: f.offsetBy(dx: r.minX, dy: r.minY))
        }
    }
    return out
}

public struct PictureFrame: Equatable, Sendable {
    public var path: String
    public var rect: CGRect
}
