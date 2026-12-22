import Foundation

/// What the screen saver shows.
public enum ScreensaverMode: String, Codable, CaseIterable, Sendable {
    /// Exactly the wallpaper that is on every display now.
    case wallpaper
    /// The rotation that plays now, picture by picture, starting at the current one.
    case rotation
}

public struct ScreensaverSettings: Codable, Equatable, Sendable {
    public var enabled = false
    public var mode: ScreensaverMode = .wallpaper
    /// Seconds per picture with `.rotation`.
    public var seconds = 30
    /// Zoom in slowly. With Reduce Motion on the picture stands still.
    public var motion = true
    /// Clock and date on the main display.
    public var clock = false

    public init() {}

    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? enabled
        mode = try c.decodeIfPresent(ScreensaverMode.self, forKey: .mode) ?? mode
        seconds = try c.decodeIfPresent(Int.self, forKey: .seconds) ?? seconds
        motion = try c.decodeIfPresent(Bool.self, forKey: .motion) ?? motion
        clock = try c.decodeIfPresent(Bool.self, forKey: .clock) ?? clock
    }

    public static let secondChoices = [10, 30, 60, 300]
}

/// Copies the screen saver out of the app. In a downloaded app every file is marked as coming from the internet, and macOS holds back
/// a screen saver with that mark, although the person has already approved the app it is part of.
public func copyApprovedSaver(_ source: URL, to target: URL) throws {
    let fm = FileManager.default
    try fm.copyItem(at: source, to: target)
    let inside = fm.enumerator(at: target, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
    for file in [target] + inside { removexattr(file.path, "com.apple.quarantine", XATTR_NOFOLLOW) }
}

/// The order during the screen saver: the current wallpaper first, then the rest of the rotation.
public func saverPlaylist(pool: [UUID], current: UUID?) -> [UUID] {
    guard let c = current, let i = pool.firstIndex(of: c) else { return pool }
    return Array(pool[i...] + pool[..<i])
}

/// When the screen saver began, or `nil` when it is not on now.
/// macOS 27 keeps the saver loaded and reports no start or stop, so this follows from how long nobody touched the Mac:
/// `idle` seconds without input, `idleTime` = "start after" from the settings (0 or nil = never by itself),
/// `manual` = the moment Start was chosen in Widewall.
public func saverSessionStart(now: Date, idle: TimeInterval, idleTime: TimeInterval?, manual: Date?) -> Date? {
    let lastTouch = now.addingTimeInterval(-idle)
    // The click on Start is itself the last touch; any move after it ends the session.
    if let manual, manual >= lastTouch.addingTimeInterval(-1.5), manual <= now { return manual }
    if let t = idleTime, t > 0, idle >= t { return lastTouch.addingTimeInterval(t) }
    return nil
}

/// Which picture of the rotation belongs now. `nil` after three hours: the display is long off by then and nothing needs rendering.
public func saverSlide(start: Date, now: Date, seconds: Int, count: Int) -> Int? {
    let elapsed = now.timeIntervalSince(start)
    if elapsed > 3 * 3600 { return nil }
    guard count > 1, elapsed > 0 else { return 0 }
    return Int(elapsed) / max(5, seconds) % count
}

/// The file in the folder of Widewall where Start writes the moment (seconds since 1970).
public let saverStartFile = "schermbeveiliging-start"

public enum SaverStoreError: Error {
    case unreadable
}

/// Reads and changes the choice of screen saver in the wallpaper store of macOS
/// (`~/Library/Application Support/com.apple.wallpaper/Store/Index.plist`).
/// Every "Idle" branch (all displays, per display, per Space) gets the same choice; "Desktop" stays untouched.
public enum SaverStore {
    public static let provider = "com.apple.wallpaper.choice.screen-saver"

    public static var storeURL: URL {
        URL(fileURLWithPath: realHome()).appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")
    }

    public static func moduleURL(_ saver: URL) -> String {
        URL(fileURLWithPath: saver.path, isDirectory: true).absoluteString
    }

    /// Makes Widewall the screen saver. `previous` is the choice before it (to put back), or `nil` when Widewall was selected already.
    public static func select(_ saver: URL, in data: Data) throws -> (data: Data, previous: Data?) {
        let root = try read(data)
        let config = try PropertyListSerialization.data(fromPropertyList: ["module": ["relative": moduleURL(saver)]], format: .binary, options: 0)
        let ours: [String: Any] = ["Choices": [["Configuration": config, "Files": [Any](), "Provider": provider]], "Shuffle": "$null"]
        var previous: [String: Any]?
        let out = rewriteIdle(root) { content in
            if previous == nil, !isOurs(content, saver) { previous = content }
            return ours
        }
        let prev = try previous.map { try PropertyListSerialization.data(fromPropertyList: $0, format: .binary, options: 0) }
        return (try PropertyListSerialization.data(fromPropertyList: out, format: .binary, options: 0), prev)
    }

    /// Puts the choice from before Widewall back on every Idle branch.
    public static func restore(_ previous: Data, in data: Data) throws -> Data {
        let root = try read(data)
        guard let content = try PropertyListSerialization.propertyList(from: previous, format: nil) as? [String: Any]
        else { throw SaverStoreError.unreadable }
        let out = rewriteIdle(root) { _ in content }
        return try PropertyListSerialization.data(fromPropertyList: out, format: .binary, options: 0)
    }

    /// Is Widewall on every Idle branch?
    public static func isSelected(_ saver: URL, in data: Data) -> Bool {
        guard let root = try? read(data) else { return false }
        var any = false, all = true
        _ = rewriteIdle(root) { content in
            any = true
            if !isOurs(content, saver) { all = false }
            return content
        }
        return any && all
    }

    // MARK: - Internal

    private static func read(_ data: Data) throws -> [String: Any] {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { throw SaverStoreError.unreadable }
        return root
    }

    private static func isOurs(_ content: [String: Any], _ saver: URL) -> Bool {
        guard let choice = (content["Choices"] as? [[String: Any]])?.first,
              choice["Provider"] as? String == provider,
              let data = choice["Configuration"] as? Data,
              let config = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let module = (config["module"] as? [String: Any])?["relative"] as? String
        else { return false }
        return module == moduleURL(saver)
    }

    /// Walks the whole tree and replaces the `Content` of every `Idle` branch.
    private static func rewriteIdle(_ node: Any, _ change: ([String: Any]) -> [String: Any]) -> Any {
        if var dict = node as? [String: Any] {
            for (k, v) in dict {
                if k == "Idle", var idle = v as? [String: Any], let content = idle["Content"] as? [String: Any] {
                    idle["Content"] = change(content)
                    idle["LastSet"] = Date()
                    dict[k] = idle
                } else {
                    dict[k] = rewriteIdle(v, change)
                }
            }
            return dict
        }
        if let array = node as? [Any] { return array.map { rewriteIdle($0, change) } }
        return node
    }
}

/// The real home folder, also in the sandbox of the screen saver (where NSHomeDirectory points at a container).
public func realHome() -> String {
    if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
    return NSHomeDirectory()
}
