import Foundation
import Testing
@testable import WidewallCore

private func fixture(_ name: String) -> URL { Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil)! }

@Test func wallhavenSearchFitsTheDesk() {
    let layout = CanvasLayout(screens: [uw, k4])
    // Sharp on every display: 70% of the pixels of the finest display, over the whole canvas.
    let need = neededPixels(layout, mode: .spread)
    #expect(abs(need.width - 5833) <= 1 && abs(need.height - 1512) <= 1)
    #expect(neededPixels(layout, mode: .normal) == CGSize(width: 2688, height: 1512))

    let s = WallhavenQuery(wide: true, atleast: need).url.absoluteString
    #expect(s.hasPrefix("https://wallhaven.cc/api/v1/search?"))
    #expect(s.contains("purity=100") && s.contains("ratios=21x9,32x9,48x9") && s.contains("atleast=\(Int(need.width))x1512"))
    #expect(!s.contains("apikey"))
    let u = WallhavenQuery(wide: false, q: "bergen meer", page: 2).url.absoluteString
    #expect(!u.contains("ratios") && !u.contains("atleast") && u.contains("purity=100") && u.contains("q=bergen%20meer") && u.contains("page=2"))
}

@Test func wallhavenDecode() throws {
    let r = try Wallhaven.decode(Data(contentsOf: fixture("wallhaven.json")))
    #expect(r.items.count == 3 && r.total == 85)
    #expect(r.items[0].id == "qzvw3r" && r.items[0].resolution == "10240x2880")
    #expect(r.items[0].pixelSize == CGSize(width: 10240, height: 2880))
    #expect(r.items[0].path.absoluteString.hasPrefix("https://w.wallhaven.cc/full/"))
    #expect(r.items[0].thumbs.original.absoluteString.contains("th.wallhaven.cc/orig/"))
}

@Test func pixels512Parse() throws {
    let items = Pixels512.parse(html: try String(contentsOf: fixture("512.html"), encoding: .utf8))
    #expect(items.count == 2)
    #expect(items[0].name == "Golden Gate Bridge" && items[0].files.count == 1)
    #expect(items[0].thumb.absoluteString.hasSuffix("27-Golden-Gate-Bridge-thumb.jpg"))
    #expect(items[1].name == "Sonoma" && items[1].files.map(\.lastPathComponent) == ["14-Sonoma-Light.jpg", "14-Sonoma-Dark.jpg"])
}

@Test func appleCatalogFixture() {
    let items = AppleCatalog.list(root: fixture("apple"))
    #expect(items.count == 2)
    let local = items.first { $0.name == "Mac Blue" }
    #expect(local?.isLocal == true)
    let peak = items.first { $0.name == "Peak" }
    #expect(peak?.isLocal == false && peak?.isDynamic == true)
    #expect(peak?.thumbnail?.path == "/System/Library/Desktop Pictures/.thumbnails/Peak.heic")
}

@Test func appleCatalogLive() {
    let items = AppleCatalog.list()
    #expect(items.contains { $0.name == "Sonoma" && $0.isLocal })
    #expect(items.contains { !$0.isLocal })
}

// MARK: Downloader

final class StubProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        switch url.lastPathComponent {
        case "429":
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        case "fail":
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Length": "1000"])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(repeating: 7, count: 100))
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
        default:
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(repeating: 1, count: 64))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}

private func stubSession() -> URLSession {
    let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [StubProtocol.self]
    return URLSession(configuration: c)
}

@Test func downloadOk() async throws {
    let d = tempDir()
    let u = try await Downloader.fetch(URL(string: "https://x.test/ok")!, into: d, name: "a.jpg", session: stubSession())
    let bytes = try Data(contentsOf: u).count
    #expect(u.lastPathComponent == "a.jpg" && bytes == 64)
    let names = try FileManager.default.contentsOfDirectory(atPath: d.path)
    #expect(names == ["a.jpg"])
}

@Test func downloadFailureLeavesNothing() async {
    let d = tempDir()
    await #expect(throws: (any Error).self) {
        _ = try await Downloader.fetch(URL(string: "https://x.test/fail")!, into: d, name: "b.jpg", session: stubSession())
    }
    #expect((try? FileManager.default.contentsOfDirectory(atPath: d.path))?.isEmpty == true)
}

@Test func downloadRateLimited() async {
    let d = tempDir()
    await #expect(throws: DownloadError.rateLimited) {
        _ = try await Downloader.fetch(URL(string: "https://x.test/429")!, into: d, name: "c.jpg", session: stubSession())
    }
    #expect((try? FileManager.default.contentsOfDirectory(atPath: d.path))?.isEmpty == true)
}

@Test func downloadProblemsReadClearly() {
    #expect(downloadProblem(DownloadError.rateLimited) == "the site asked to slow down, try again in a moment")
    #expect(downloadProblem(DownloadError.http(503)) == "the site returned error 503")
    #expect(downloadProblem(URLError(.notConnectedToInternet)) == "no connection, try again in a moment")
    #expect(DownloadError.rateLimited.localizedDescription == "the site asked to slow down, try again in a moment")
}
