import AVFoundation

/// Movies count as wallpapers too: Widewall plays them, and macOS gets the first frame as picture.
public let videoExtensions: Set<String> = ["mov", "mp4", "m4v"]

public func isVideo(_ path: String) -> Bool { videoExtensions.contains((path as NSString).pathExtension.lowercased()) }

/// The first frame of a video, upright.
public func videoFrame(_ url: URL) throws -> CGImage {
    final class Box: @unchecked Sendable { var image: CGImage? }
    let maker = AVAssetImageGenerator(asset: AVURLAsset(url: url)), box = Box(), done = DispatchSemaphore(value: 0)
    maker.appliesPreferredTrackTransform = true
    maker.requestedTimeToleranceBefore = .zero
    maker.requestedTimeToleranceAfter = .zero
    maker.generateCGImageAsynchronously(for: .zero) { image, _, _ in box.image = image; done.signal() }
    done.wait()
    guard let image = box.image else { throw RenderError.unreadable(url) }
    return image
}
