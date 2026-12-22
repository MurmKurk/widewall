import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import WidewallCore

/// Check by hand: WIDEWALL_IMPORT_CHECK=1 puts all real SpreadPaper presets on a contact sheet.
@Test(.enabled(if: ProcessInfo.processInfo.environment["WIDEWALL_IMPORT_CHECK"] == "1"))
func importContactSheet() throws {
    let sp = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Containers/com.cattlea.SpreadPaper/Data/Library/Application Support/SpreadPaper")
    let data = try Data(contentsOf: sp.appendingPathComponent("spreadpaper_presets.json"))
    let dir = tempDir()
    try SpreadPaperImport.copySources(from: sp, to: dir)
    var sizes: [String: CGSize] = [:], byPath: [String: CGSize] = [:]
    for f in try FileManager.default.contentsOfDirectory(atPath: dir.path) {
        let s = try Renderer.imageSize(dir.appendingPathComponent(f)); sizes[f] = s; byPath[dir.appendingPathComponent(f).path] = s
    }
    let layout = CanvasLayout(screens: [uw, k4])
    let ws = try SpreadPaperImport.convert(presetsJSON: data, sourceDir: dir, imageSizes: sizes, canvasMM: layout.size)
    let k: CGFloat = 0.5   // px per mm on the sheet
    let cellW = Int(layout.size.width * k) + 20, cellH = Int(layout.size.height * k) + 40
    let cols = 2, rows = (ws.count * 2 + cols - 1) / cols
    let ctx = CGContext(data: nil, width: cellW * cols, height: cellH * rows, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(gray: 0.15, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: cellW * cols, height: cellH * rows))
    var i = 0
    for w in ws { for dark in [false, true] {
        if dark && w.darkFiles == nil { continue }
        let actions = plan(w, layout: layout, imageSizes: byPath, isDark: dark)
        let ox = CGFloat((i % cols) * cellW + 10), top = CGFloat((i / cols) * cellH + 10)
        for s in layout.screens {
            guard case let .render(source, crop, _)? = actions[s.id], let r = layout.rects[s.id] else { continue }
            let out = dir.appendingPathComponent("_\(i)-\(s.id).png")
            try Renderer.render(source: URL(fileURLWithPath: source), crop: crop,
                                outputPx: CGSize(width: (r.width * k).rounded(), height: (r.height * k).rounded()), to: out)
            let img = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(out as CFURL, nil)!, 0, nil)!
            let y = CGFloat(cellH * rows) - top - r.minY * k - CGFloat(img.height)
            ctx.draw(img, in: CGRect(x: ox + r.minX * k, y: y, width: CGFloat(img.width), height: CGFloat(img.height)))
        }
        print("cel \(i): \(w.name)\(dark ? " (donker)" : "") offsetY \(String(format: "%.1f", w.spread.offset.height)) mm zoom \(String(format: "%.2f", w.spread.zoom))")
        i += 1
    } }
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("renders/_import-check.png")
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, ctx.makeImage()!, nil); #expect(CGImageDestinationFinalize(d))
}
