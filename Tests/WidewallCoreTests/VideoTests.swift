import AVFoundation
import Foundation
import Testing
@testable import WidewallCore

/// A small video: one second, red on the left half and blue on the right.
private func makeVideo(_ size: CGSize = CGSize(width: 320, height: 90)) async throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
    writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
    for i in 0..<10 {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, nil, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer!), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!), space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: size.width / 2, height: size.height))
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1); ctx.fill(CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: size.height))
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 10))
    }
    input.markAsFinished()
    await writer.finishWriting()
    return url
}

@Test func videoIsAWallpaperToo() async throws {
    let url = try await makeVideo()
    #expect(isVideo(url.path) && isVideo("/a/B.MOV") && !isVideo("/a/b.jpg"))
    #expect(try Renderer.imageSize(url) == CGSize(width: 320, height: 90))
    // The still that macOS gets is cut the same way as a photo: the right half is blue.
    let half = try Renderer.image(source: url, crop: CGRect(x: 170, y: 0, width: 140, height: 90), outputPx: CGSize(width: 70, height: 45))
    #expect(half.width == 70 && half.height == 45)
    var px = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.draw(half, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    #expect(px[2] > 180 && px[0] < 80)
}

@Test func videoNeverGoesStraightToMacOS() {
    // macOS cannot show a movie as desktop picture: it always gets a rendered still, also when the size fits exactly.
    let s = ScreenSpec(id: "A", name: "A", px: CGSize(width: 320, height: 90), mm: CGSize(width: 320, height: 90), originX: 0, isMain: true)
    let w = Wallpaper(name: "v", files: ["*": "/v.mp4"], key: .init(path: "/v.mp4", size: 1, mtime: 1), mode: .normal, source: .mine)
    let a = plan(w, layout: CanvasLayout(screens: [s]), imageSizes: ["/v.mp4": CGSize(width: 320, height: 90)], isDark: false)
    guard case .render? = a["A"] else { Issue.record("not rendered"); return }
}

@Test func scannerFindsVideos() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try FileManager.default.moveItem(at: try await makeVideo(CGSize(width: 1280, height: 360)), to: dir.appendingPathComponent("Slow Sea.mp4"))
    let found = Scanner.scan(roots: [dir], screens: [], existing: [])
    #expect(found.map(\.name) == ["Slow Sea"] && found.first?.mode == .spread)
}
