import Foundation

/// One card from the 512 Pixels archive: name, thumbnail and one or more full pictures (light/dark).
public struct PixelsItem: Hashable, Identifiable, Sendable {
    public let name: String
    public let thumb: URL
    public let files: [URL]
    public var id: URL { files.first ?? thumb }
}

public enum Pixels512 {
    public static let page = URL(string: "https://512pixels.net/projects/default-mac-wallpapers-in-5k/")!

    public static func parse(html: String) -> [PixelsItem] {
        let cards = html.components(separatedBy: "<figure class=\"wallpaper-card\"").dropFirst()
        return cards.compactMap { raw in
            let card = raw.components(separatedBy: "</figure>").first ?? raw
            guard let thumb = first(#"<img[^>]*\ssrc="([^"]+)""#, in: card).flatMap(URL.init(string:)),
                  let name = first(#"<span class="wallpaper-name">([^<]+)</span>"#, in: card) else { return nil }
            let files = all(#"<a href="([^"]+)" class="wallpaper-dl""#, in: card).compactMap(URL.init(string:))
            guard !files.isEmpty else { return nil }
            return PixelsItem(name: decodeEntities(name.trimmingCharacters(in: .whitespaces)), thumb: thumb, files: files)
        }
    }

    private static func all(_ pattern: String, in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
    }
    private static func first(_ pattern: String, in s: String) -> String? { all(pattern, in: s).first }
    private static func decodeEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#8217;", with: "’")
    }
}
