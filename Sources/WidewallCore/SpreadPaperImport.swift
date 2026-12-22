import CoreGraphics
import Foundation

/// Turns the presets of SpreadPaper into Widewall wallpapers.
/// SpreadPaper worked in points (4480 × 1080 pt, both displays 1080 pt high), Widewall in mm.
/// So the horizontal split changes on purpose; the vertical offset comes along as a share of the slack.
public enum SpreadPaperImport {
    static let canvasPt = CGSize(width: 4480, height: 1080)

    private struct Variant: Decodable {
        var imageFilename: String
        var offsetY: Double
        var scale: Double
        var previewScale: Double
        var hour: Int
    }

    private struct Preset: Decodable {
        var id: String
        var name: String
        var imageFilename: String
        var offsetY: Double
        var scale: Double
        var previewScale: Double
        var timeVariants: [Variant]
    }

    /// "UUID_name.jpg" → "name.jpg".
    public static func cleanFilename(_ f: String) -> String {
        let parts = f.split(separator: "_", maxSplits: 1)
        if parts.count == 2, UUID(uuidString: String(parts[0])) != nil { return String(parts[1]) }
        return f
    }

    /// "abstract-waves-3840x1080-26731.jpg" → "abstract waves"; "hf_20260918_203244_…" → "Higgsfield 18-09 20:32".
    public static func displayName(_ file: String) -> String {
        let base = (file as NSString).deletingPathExtension
        if let m = base.wholeMatch(of: /hf_\d{4}(\d{2})(\d{2})_(\d{2})(\d{2})\d{2}_.*/) {
            return "Higgsfield \(m.2)-\(m.1) \(m.3):\(m.4)"
        }
        let trimmed = base.replacing(/-\d+x\d+(-\d+)?$/, with: "")
        return trimmed.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
    }

    public static func convert(presetsJSON: Data, sourceDir: URL, imageSizes: [String: CGSize], canvasMM: CGSize) throws -> [Wallpaper] {
        let presets = try JSONDecoder().decode([Preset].self, from: presetsJSON)
        var used: [String: Int] = [:]
        var out: [Wallpaper] = []
        for p in presets {
            let variants = p.timeVariants.sorted { $0.hour < $1.hour }
            let light = variants.first
            let file = cleanFilename(light?.imageFilename ?? p.imageFilename)
            let offsetPt = (light?.offsetY ?? p.offsetY) / max(light?.previewScale ?? p.previewScale, 1e-9)
            let scale = light?.scale ?? p.scale
            let path = sourceDir.appendingPathComponent(file).path

            var placement = Placement()
            if let px = imageSizes[file] {
                // Zoom: how much larger than "fill" the picture was in SpreadPaper.
                let fillPt = max(canvasPt.width / px.width, canvasPt.height / px.height)
                placement.zoom = max(1, scale / fillPt)
                // The offset as a share of the slack (−1…1), then back to mm.
                let slackPt = (px.height * scale - canvasPt.height) / 2
                let fraction = slackPt > 0.5 ? min(1, max(-1, offsetPt / slackPt)) : 0
                let s = max(canvasMM.width / px.width, canvasMM.height / px.height) * placement.zoom
                let slackMM = max(0, (px.height * s - canvasMM.height) / 2)
                placement.offset = CGSize(width: 0, height: fraction * slackMM)
            }

            var dark: [String: String]?
            if variants.count >= 2, let last = variants.last {
                let df = cleanFilename(last.imageFilename)
                if df != file { dark = ["*": sourceDir.appendingPathComponent(df).path] }
            }

            var name = p.name == "Untitled" || p.name.isEmpty ? displayName(file) : p.name
            used[name, default: 0] += 1
            if let n = used[name], n > 1 { name += " \(n)" }

            let key = (try? WallpaperKey.of(URL(fileURLWithPath: path))) ?? WallpaperKey(path: path, size: 0, mtime: 0)
            out.append(Wallpaper(id: UUID(uuidString: p.id) ?? UUID(), name: name, files: ["*": path], darkFiles: dark,
                                 key: key, mode: .spread, spread: placement, source: .spreads))
        }
        return out
    }

    /// First start: copies the sources to `to` and converts the presets, with those copies as source.
    /// No SpreadPaper (no presets file): nothing. A file that cannot be read: an error, so it can try again later.
    public static func migrate(container: URL, to spreads: URL, canvasMM: CGSize) throws -> [Wallpaper] {
        let presets = container.appendingPathComponent("spreadpaper_presets.json")
        guard FileManager.default.fileExists(atPath: presets.path) else { return [] }
        let data = try Data(contentsOf: presets)
        try copySources(from: container, to: spreads)
        var sizes: [String: CGSize] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: spreads.path) {
            if let px = try? Renderer.imageSize(spreads.appendingPathComponent(name)) { sizes[name] = px }
        }
        return try convert(presetsJSON: data, sourceDir: spreads, imageSizes: sizes, canvasMM: canvasMM)
    }

    /// Copies the source pictures with clean names. What is there already is skipped. The original stays.
    public static func copySources(from: URL, to: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: to, withIntermediateDirectories: true)
        for name in try fm.contentsOfDirectory(atPath: from.path) {
            guard Scanner.extensions.contains((name as NSString).pathExtension.lowercased()) else { continue }
            let dest = to.appendingPathComponent(cleanFilename(name))
            if fm.fileExists(atPath: dest.path) { continue }
            try fm.copyItem(at: from.appendingPathComponent(name), to: dest)
        }
    }
}
