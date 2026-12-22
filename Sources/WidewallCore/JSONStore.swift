import Foundation

/// Loads and saves one JSON file. Saving is atomic; a broken file is set aside, never overwritten.
public struct JSONStore<T: Codable>: Sendable where T: Sendable {
    public let url: URL
    public let empty: T

    public init(url: URL, empty: T) {
        self.url = url; self.empty = empty
    }

    public func load() -> T {
        guard let data = try? Data(contentsOf: url) else { return empty }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let base = url.deletingPathExtension().lastPathComponent
            let backup = url.deletingLastPathComponent()
                .appendingPathComponent("\(base).corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: backup)
            return empty
        }
    }

    public func save(_ value: T) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(value)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = URL(fileURLWithPath: url.path + ".tmp")
        try data.write(to: tmp)
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
        } else {
            try FileManager.default.moveItem(at: tmp, to: url)
        }
    }
}

/// Keeps a cache folder under `keepBytes`: the oldest files go first.
public func pruneCache(_ dir: URL, keepBytes: Int64) {
    let fm = FileManager.default
    let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
    guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { return }
    var files = urls.compactMap { u -> (URL, Int64, Date)? in
        guard let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { return nil }
        return (u, Int64(v.fileSize ?? 0), v.contentModificationDate ?? .distantPast)
    }
    files.sort { $0.2 < $1.2 }
    var total = files.reduce(0) { $0 + $1.1 }
    for (u, size, _) in files where total > keepBytes {
        try? fm.removeItem(at: u)
        total -= size
    }
}
