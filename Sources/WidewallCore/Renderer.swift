import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum RenderError: Error {
    case unreadable(URL)
    case emptyCrop
    case scaleFailed
    case writeFailed(URL)
}

/// Cuts a part out of a source, scales it to the real size of the display and writes a PNG.
public enum Renderer {
    public static func imageSize(_ url: URL) throws -> CGSize {
        if isVideo(url.path) { let f = try videoFrame(url); return CGSize(width: f.width, height: f.height) }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int
        else { throw RenderError.unreadable(url) }
        // EXIF orientation 5...8 swaps width and height.
        if let o = p[kCGImagePropertyOrientation] as? Int, o >= 5 { return CGSize(width: h, height: w) }
        return CGSize(width: w, height: h)
    }

    public static func render(source: URL, crop: CGRect, outputPx: CGSize, to out: URL) throws {
        try writePNG(try image(source: source, crop: crop, outputPx: outputPx), to: out)
    }

    /// The same crop as `render`, but in memory (for the screen saver, which may not write).
    public static func image(source: URL, crop: CGRect, outputPx: CGSize) throws -> CGImage {
        if isVideo(source.path) {
            guard let part = try videoFrame(source).cropping(to: crop.integral) else { throw RenderError.emptyCrop }
            return try scaled(part, to: outputPx)
        }
        guard let src = CGImageSourceCreateWithURL(source as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { throw RenderError.unreadable(source) }
        let full = try imageSize(source)
        var image: CGImage
        var rect = crop
        if crop.width > outputPx.width * 2 {
            // Much smaller: decode smaller right away (less memory and time), still 2x the output.
            let factor = (outputPx.width * 2) / crop.width
            let maxSide = Int((max(full.width, full.height) * factor).rounded(.up))
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceThumbnailMaxPixelSize: maxSide,
                                         kCGImageSourceCreateThumbnailWithTransform: true,
                                         kCGImageSourceShouldCacheImmediately: true]
            guard let t = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { throw RenderError.unreadable(source) }
            let k = CGFloat(t.width) / full.width
            image = t
            rect = CGRect(x: crop.minX * k, y: crop.minY * k, width: crop.width * k, height: crop.height * k)
        } else if let o = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])?[kCGImagePropertyOrientation] as? Int, o != 1 {
            // A rotated photo (EXIF): decode at full size with the rotation, or the crop would not match imageSize.
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceThumbnailMaxPixelSize: Int(max(full.width, full.height)),
                                         kCGImageSourceCreateThumbnailWithTransform: true]
            guard let t = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { throw RenderError.unreadable(source) }
            image = t
        } else {
            guard let i = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: false] as CFDictionary)
            else { throw RenderError.unreadable(source) }
            image = i
        }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let r = rect.integral.intersection(bounds)
        guard !r.isEmpty, let cropped = image.cropping(to: r) else { throw RenderError.emptyCrop }
        return try scaled(cropped, to: outputPx)
    }

    private static func rgbSpace(of image: CGImage) -> CGColorSpace {
        if let cs = image.colorSpace, cs.model == .rgb, !CGColorSpaceUsesExtendedRange(cs) { return cs }
        return CGColorSpace(name: CGColorSpace.sRGB)!
    }

    /// With CoreGraphics and not vImage: on macOS 27 vImageScale keeps a full picture in memory after every change of size.
    private static func scaled(_ image: CGImage, to size: CGSize) throws -> CGImage {
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: rgbSpace(of: image), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw RenderError.scaleFailed }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(origin: .zero, size: size))
        guard let out = ctx.makeImage() else { throw RenderError.scaleFailed }
        return out
    }

    /// Writes to `<name>.tmp` first and renames when it is done.
    static func writePNG(_ image: CGImage, to url: URL) throws {
        let tmp = URL(fileURLWithPath: url.path + ".tmp")
        try? FileManager.default.removeItem(at: tmp)
        guard let dest = CGImageDestinationCreateWithURL(tmp as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw RenderError.writeFailed(url) }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw RenderError.writeFailed(url) }
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
        } else {
            try FileManager.default.moveItem(at: tmp, to: url)
        }
    }
}
