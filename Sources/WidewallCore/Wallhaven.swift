import CoreGraphics
import Foundation

/// The smallest picture that is sharp on every display of this desk.
public func neededPixels(_ layout: CanvasLayout, mode: Mode) -> CGSize {
    let s = layout.screens
    guard mode == .spread else {
        return CGSize(width: ((s.map(\.px.width).max() ?? 0) * sharpFrom).rounded(.up), height: ((s.map(\.px.height).max() ?? 0) * sharpFrom).rounded(.up))
    }
    let x = s.map { $0.px.width / max($0.mm.width, 1) }.max() ?? 0, y = s.map { $0.px.height / max($0.mm.height, 1) }.max() ?? 0
    return CGSize(width: (layout.size.width * x * sharpFrom).rounded(.up), height: (layout.size.height * y * sharpFrom).rounded(.up))
}

/// A search on the public wallhaven API. Always `purity=100` (safe pictures only), never a key.
public struct WallhavenQuery: Hashable, Sendable {
    /// Only pictures wide enough to run across displays (21:9 and wider).
    public var wide: Bool
    public var atleast: CGSize?
    public var q: String?
    /// "100" = general, "010" = anime.
    public var categories: String
    /// favorites, toplist, date_added, random
    public var sorting: String
    /// 1w, 1M, 1y with toplist
    public var topRange: String?
    public var page: Int

    public init(wide: Bool, atleast: CGSize? = nil, q: String? = nil, categories: String = "100", sorting: String = "favorites",
                topRange: String? = nil, page: Int = 1) {
        self.wide = wide; self.atleast = atleast; self.q = q; self.categories = categories; self.sorting = sorting
        self.topRange = topRange; self.page = page
    }

    public var url: URL {
        var c = URLComponents(string: "https://wallhaven.cc/api/v1/search")!
        var items = [URLQueryItem(name: "purity", value: "100"),
                     URLQueryItem(name: "categories", value: categories),
                     URLQueryItem(name: "sorting", value: sorting),
                     URLQueryItem(name: "page", value: String(page))]
        if wide { items.append(URLQueryItem(name: "ratios", value: "21x9,32x9,48x9")) }
        if let a = atleast { items.append(URLQueryItem(name: "atleast", value: "\(Int(a.width))x\(Int(a.height))")) }
        if let q, !q.isEmpty { items.append(URLQueryItem(name: "q", value: q)) }
        if sorting == "toplist", let topRange { items.append(URLQueryItem(name: "topRange", value: topRange)) }
        c.queryItems = items
        return c.url!
    }
}

public struct WallhavenResult: Decodable, Hashable, Identifiable, Sendable {
    public struct Thumbs: Decodable, Hashable, Sendable {
        public let large: URL
        public let original: URL
        public let small: URL
    }
    public let id: String
    public let resolution: String
    public let favorites: Int
    public let path: URL
    public let thumbs: Thumbs
    public let dimension_x: Int
    public let dimension_y: Int

    public var pixelSize: CGSize { CGSize(width: dimension_x, height: dimension_y) }
}

public enum Wallhaven {
    private struct Response: Decodable {
        struct Meta: Decodable { let total: Int }
        let data: [WallhavenResult]
        let meta: Meta
    }

    public static func decode(_ data: Data) throws -> (items: [WallhavenResult], total: Int) {
        let r = try JSONDecoder().decode(Response.self, from: data)
        return (r.data, r.meta.total)
    }
}
