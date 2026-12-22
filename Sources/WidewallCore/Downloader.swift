import Foundation

public enum DownloadError: LocalizedError, Equatable {
    case rateLimited
    case http(Int)

    public var errorDescription: String? {
        switch self {
        case .rateLimited: "the site asked to slow down, try again in a moment"
        case .http(let code): "the site returned error \(code)"
        }
    }
}

/// One short line about what went wrong with a download.
public func downloadProblem(_ error: Error) -> String {
    if let e = error as? DownloadError { return e.errorDescription ?? "" }
    if error is URLError { return "no connection, try again in a moment" }
    return error.localizedDescription
}

/// Reports how far one download is (0...1) while it runs. Only when the server tells the file size.
private final class ProgressReporter: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void
    private var observation: NSKeyValueObservation?
    init(_ onProgress: @escaping @Sendable (Double) -> Void) { self.onProgress = onProgress }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.progress.observe(\.fractionCompleted) { [onProgress] p, _ in onProgress(min(1, max(0, p.fractionCompleted))) }
    }
}

public enum Downloader {
    /// Downloads to a hidden `.part` file and renames it only when everything is in. If it fails, nothing is left behind.
    /// `progress` gets 0...1 while the file comes in.
    public static func fetch(_ url: URL, into dir: URL, name: String, session: URLSession = .shared,
                             progress: (@Sendable (Double) -> Void)? = nil) async throws -> URL {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let reporter = progress.map(ProgressReporter.init)
        let (tmp, response) = try await session.download(from: url, delegate: reporter)
        defer { try? FileManager.default.removeItem(at: tmp) }
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 429 { throw DownloadError.rateLimited }
            guard (200..<300).contains(http.statusCode) else { throw DownloadError.http(http.statusCode) }
        }
        let part = dir.appendingPathComponent(".\(name).part")
        let final = dir.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: part)
        try FileManager.default.moveItem(at: tmp, to: part)
        if FileManager.default.fileExists(atPath: final.path) {
            _ = try FileManager.default.replaceItemAt(final, withItemAt: part)
        } else {
            try FileManager.default.moveItem(at: part, to: final)
        }
        return final
    }
}
