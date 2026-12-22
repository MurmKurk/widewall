import Foundation
import ImageIO

/// An Apple wallpaper. `isLocal` = the picture is on the Mac already and can be set right away;
/// otherwise it is a `.madesktop` reference that macOS only downloads through System Settings.
public struct AppleItem: Hashable, Identifiable, Sendable {
    public let name: String
    public let file: URL
    public let thumbnail: URL?
    public let isLocal: Bool
    public let isDynamic: Bool
    public var id: String { file.path }
}

public enum AppleCatalog {
    public static let root = URL(fileURLWithPath: "/System/Library/Desktop Pictures")

    public static func list(root: URL = AppleCatalog.root) -> [AppleItem] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { return [] }
        var out: [AppleItem] = []
        for n in names where !n.hasPrefix(".") {
            let url = root.appendingPathComponent(n)
            let ext = url.pathExtension.lowercased()
            let name = url.deletingPathExtension().lastPathComponent
            if ext == "heic" || ext == "jpg" || ext == "png" {
                let count = CGImageSourceCreateWithURL(url as CFURL, nil).map(CGImageSourceGetCount) ?? 0
                out.append(AppleItem(name: name, file: url, thumbnail: url, isLocal: true, isDynamic: count > 1))
            } else if ext == "madesktop" {
                let plist = (try? Data(contentsOf: url))
                    .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:]
                let thumb = (plist["thumbnailPath"] as? String).map(URL.init(fileURLWithPath:))
                let dynamic = (plist["isDynamic"] as? Bool ?? false) || (plist["isSolar"] as? Bool ?? false)
                out.append(AppleItem(name: name, file: url, thumbnail: thumb, isLocal: false, isDynamic: dynamic))
            }
        }
        return out.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
