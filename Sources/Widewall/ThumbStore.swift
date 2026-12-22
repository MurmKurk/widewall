import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import WidewallCore

/// Thumbnails of 512 px, on disk in `thumbs/` (the name follows the WallpaperKey) with a small stock in memory.
actor ThumbStore {
    let dir: URL
    private var memory: [String: CGImage] = [:]
    private var order: [String] = []
    private let limit = 400

    init(dir: URL) { self.dir = dir }

    func thumbnail(path: String, key: WallpaperKey?) -> CGImage? {
        let name = thumbName(key ?? WallpaperKey(path: path, size: 0, mtime: 0))
        if let img = memory[name] { return img }
        let file = dir.appendingPathComponent(name)
        var img: CGImage?
        if let src = CGImageSourceCreateWithURL(file as CFURL, nil) { img = CGImageSourceCreateImageAtIndex(src, 0, nil) }
        if img == nil, let made = Self.decode(URL(fileURLWithPath: path), maxPixel: 512) {
            img = made
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let dest = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, made, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
                CGImageDestinationFinalize(dest)
            }
        }
        if let img {
            memory[name] = img; order.append(name)
            if order.count > limit { memory[order.removeFirst()] = nil }
        }
        return img
    }

    /// The window is closed: the stock in memory can go, the files stay.
    func forget() { memory = [:]; order = []; malloc_zone_pressure_relief(nil, 0) }

    nonisolated static func decode(_ url: URL, maxPixel: Int) -> CGImage? {
        if isVideo(url.path) {
            guard let f = try? videoFrame(url) else { return nil }
            let k = min(1, CGFloat(maxPixel) / CGFloat(max(f.width, f.height)))
            let size = CGSize(width: (CGFloat(f.width) * k).rounded(), height: (CGFloat(f.height) * k).rounded())
            return try? Renderer.image(source: url, crop: CGRect(x: 0, y: 0, width: f.width, height: f.height), outputPx: size)
        }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }
}
