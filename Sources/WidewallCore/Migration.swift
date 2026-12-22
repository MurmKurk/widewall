import Foundation

/// Names this app had before Widewall, newest first. Data under these names moves over once.
public let formerAppNames = ["Backdrop", "Behang"]

/// Copies the settings folder of an earlier app name to `new`, when `new` does not exist yet.
/// A copy, not a move: the earlier app keeps working until the person removes it.
/// Thumbnails and renders are rebuilt on demand, so they stay behind.
/// Returns the folder that was copied, or nil when there was nothing to do.
@discardableResult
public func migrateSupportFolder(in base: URL, to new: String = "Widewall", from olds: [String] = formerAppNames,
                                 fm: FileManager = .default) -> URL? {
    let target = base.appendingPathComponent(new)
    guard !fm.fileExists(atPath: target.path) else { return nil }
    for old in olds {
        let source = base.appendingPathComponent(old)
        guard fm.fileExists(atPath: source.path) else { continue }
        do {
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
            for name in try fm.contentsOfDirectory(atPath: source.path) where name != "thumbs" && name != "renders" {
                try fm.copyItem(at: source.appendingPathComponent(name), to: target.appendingPathComponent(name))
            }
            return source
        } catch {
            // A half copy would hide the earlier folder from the next launch.
            try? fm.removeItem(at: target)
            return nil
        }
    }
    return nil
}
