import CoreGraphics
import DockProgress
import Foundation
import Observation
import WidewallCore

enum DiscoverSource: String, CaseIterable {
    case all, wallhaven, pixels
    var label: String { switch self { case .all: "All sources"; case .wallhaven: "wallhaven.cc"; case .pixels: "512pixels.net" } }
}

/// One result in Discover, from wallhaven or 512 Pixels.
struct DiscoverItem: Identifiable, Hashable {
    var id: String
    var name: String
    var site: String
    var page: URL?
    /// Thumbnail in the real shape.
    var thumb: URL
    /// The full pictures; 512 Pixels sometimes has a light and a dark one.
    var files: [URL]
    /// Known for wallhaven; for 512 Pixels only when the full picture is in.
    var pixelSize: CGSize?

    init(_ r: WallhavenResult) {
        id = "wh-" + r.id; name = "wallhaven \(r.id)"; site = "wallhaven.cc"; page = URL(string: "https://wallhaven.cc/w/\(r.id)")
        thumb = r.thumbs.original; files = [r.path]; pixelSize = r.pixelSize
    }

    init(_ p: PixelsItem) {
        id = "px-" + p.id.absoluteString; name = p.name; site = "512pixels.net"; page = Pixels512.page
        thumb = p.thumb; files = p.files; pixelSize = nil
    }

    /// Key of this picture on the stage, as long as there is no file.
    var key: String { "remote:" + id }
}

/// Searching and downloading for Discover.
@Observable @MainActor
final class DiscoverStore {
    @ObservationIgnored private unowned let model: AppModel
    var query = ""
    var source = DiscoverSource.all
    /// Only pictures with enough pixels for every display.
    var sharp = true
    /// Only pictures wide enough to run across displays.
    var wide: Bool
    var anime = false
    var sort = DiscoverSort.favorites

    private(set) var items: [DiscoverItem] = []
    private(set) var total: Int?
    private(set) var loading = false
    private(set) var offline = false
    /// One line in the grid when it does not work; never a dialog.
    private(set) var problem: String?
    /// How far each running download is (0...1), by item id. Also drawn on the Dock icon.
    private(set) var progress: [String: Double] = [:]
    /// The filters the results belong to.
    private(set) var loaded: [String]?
    private var page = 1
    private var lastPage = 1
    private var token = 0

    @ObservationIgnored private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.httpAdditionalHeaders = ["User-Agent": "Widewall/1.0 (macOS)"]
        return URLSession(configuration: c)
    }()

    init(model: AppModel) {
        self.model = model
        wide = model.screens.count > 1
    }

    /// Everything that starts a new search when it changes.
    var filters: [String] { [query, source.rawValue, sort.rawValue, "\(sharp)\(wide)\(anime)"] }

    /// Searches again with the filters of now.
    func reload() async {
        token += 1
        let t = token, asked = filters
        page = 1; lastPage = 1; problem = nil; offline = false; loading = true; loaded = nil
        defer { if t == token { loading = false } }
        do {
            var found: [DiscoverItem] = []
            var count = 0
            if source != .pixels {
                let r = try await fetchWallhaven(page: 1)
                found = r.items; count = r.total; lastPage = r.last
            }
            // 512 Pixels only tells how large a picture is once you have it, so the size filters leave it out.
            if source == .pixels || (source == .all && !wide) {
                let extra: [DiscoverItem]
                // With both sites on, wallhaven still counts when 512 Pixels is down.
                do { extra = try await fetchPixels() } catch where source == .all && !Task.isCancelled { extra = [] }
                count += extra.count
                if source == .pixels { found = extra } else {
                    for (i, item) in extra.enumerated() { found.insert(item, at: min(found.count, i * 5 + 2)) }
                }
            }
            guard t == token else { return }
            items = found.filter { !model.settings.hiddenResults.contains($0.id) }; total = count; loaded = asked
        } catch {
            // Another tab or the next letter stopped this search: that is no problem, and coming back searches again.
            guard t == token, !Task.isCancelled else { return }
            items = []; total = nil
            offline = [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotFindHost].contains((error as? URLError)?.code)
            problem = message(for: error)
        }
    }

    /// The next page of wallhaven, when there is one.
    func loadMore() async {
        guard source != .pixels, !loading, page < lastPage else { return }
        let t = token
        loading = true
        defer { if t == token { loading = false } }
        do {
            let r = try await fetchWallhaven(page: page + 1)
            guard t == token else { return }
            page += 1; lastPage = r.last
            let seen = Set(items.map(\.id)).union(model.settings.hiddenResults)
            items += r.items.filter { !seen.contains($0.id) }
        } catch {
            if t == token { problem = message(for: error) }
        }
    }

    private func fetchWallhaven(page: Int) async throws -> (items: [DiscoverItem], total: Int, last: Int) {
        let q = query.trimmingCharacters(in: .whitespaces)
        let search = WallhavenQuery(wide: wide, atleast: sharp ? neededPixels(model.layout, mode: wide ? .spread : .normal) : nil, q: q.isEmpty ? nil : q,
                                    categories: anime ? "010" : "100", sorting: sort.query.sorting, topRange: sort.query.topRange, page: page)
        let r = try Wallhaven.decode(try await load(search.url))
        return (fromTheWeb(r.items.map(DiscoverItem.init)), r.total, max(1, (r.total + 23) / 24))
    }

    private func fetchPixels() async throws -> [DiscoverItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return fromTheWeb(Pixels512.parse(html: String(decoding: try await load(Pixels512.page), as: UTF8.self)).map(DiscoverItem.init))
            .filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }
    }

    /// The results that may be used. In a test folder their pictures come from its own "web" folder as well.
    private func fromTheWeb(_ items: [DiscoverItem]) -> [DiscoverItem] {
        guard model.isSandbox else { return items.filter { isFromTheWeb($0.files + [$0.thumb]) } }
        let own = { [web = model.paths.support.appendingPathComponent("web")] (u: URL) in u.isFileURL ? u : web.appendingPathComponent(u.lastPathComponent) }
        return items.map { var i = $0; i.thumb = own(i.thumb); i.files = i.files.map(own); return i }
    }

    private func load(_ url: URL) async throws -> Data {
        // A test folder never goes online: its own "web" folder answers, and without one it is offline.
        if model.isSandbox, !url.isFileURL {
            guard let d = try? Data(contentsOf: model.paths.support.appendingPathComponent("web/\(url.lastPathComponent)")) else { throw URLError(.notConnectedToInternet) }
            return d
        }
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 429 { throw DownloadError.rateLimited }
            guard (200..<300).contains(http.statusCode) else { throw DownloadError.http(http.statusCode) }
        }
        return data
    }

    private func message(for error: Error) -> String {
        if case DownloadError.rateLimited = error { return "The site asked to slow down. Try again in a moment." }
        return "The site can’t be reached. Try again in a moment."
    }

    // MARK: - Files

    func localFile(_ url: URL) -> URL { model.paths.discovered.appendingPathComponent(discoveredFileName(url)) }

    func inLibrary(_ item: DiscoverItem) -> Bool {
        item.files.allSatisfy { FileManager.default.fileExists(atPath: localFile($0).path) }
    }

    /// The full picture for the preview: from the library when it is there, else from the cache.
    func preview(_ url: URL) async throws -> URL {
        let local = localFile(url), cached = model.paths.previews.appendingPathComponent(discoveredFileName(url))
        for f in [local, cached] where FileManager.default.fileExists(atPath: f.path) { return f }
        return try await Downloader.fetch(url, into: model.paths.previews, name: discoveredFileName(url), session: session)
    }

    func thumbnail(_ item: DiscoverItem) async throws -> Data { try await load(item.thumb) }

    private func setProgress(_ id: String, _ value: Double?) {
        progress[id] = value
        if progress.isEmpty { DockProgress.resetProgress() } else { DockProgress.progress = progress.values.reduce(0, +) / Double(progress.count) }
    }

    /// Into Wallpaper/Discovered. What is in the cache already moves over. A set of files counts as one download.
    func download(_ item: DiscoverItem) async throws -> [URL] {
        let id = item.id, folder = model.paths.discovered, count = Double(max(item.files.count, 1))
        setProgress(id, 0)
        defer { setProgress(id, nil) }
        let progress: @Sendable (Double) -> Void = { [weak self] f in Task { @MainActor in if self?.progress[id] != nil { self?.setProgress(id, f) } } }
        var out: [URL] = []
        for (index, url) in item.files.enumerated() {
            let local = localFile(url), base = Double(index)
            if !FileManager.default.fileExists(atPath: local.path) {
                let cached = model.paths.previews.appendingPathComponent(discoveredFileName(url))
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: cached.path) {
                    try FileManager.default.moveItem(at: cached, to: local)
                } else {
                    _ = try await Downloader.fetch(url, into: folder, name: discoveredFileName(url), session: session) { progress((base + $0) / count) }
                }
            }
            out.append(local)
        }
        return out
    }

    func hide(_ item: DiscoverItem) {
        model.settings.hiddenResults.append(item.id)
        let at = items.firstIndex(of: item)
        items.removeAll { $0.id == item.id }
        model.stage.leave()
        model.say("This wallpaper will never show again") { [weak self] in
            guard let self else { return }
            model.settings.hiddenResults.removeAll { $0 == item.id }
            items.insert(item, at: min(at ?? 0, items.count))
        }
    }
}
