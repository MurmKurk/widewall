import CoreGraphics
import Foundation

public enum Mode: String, Codable, CaseIterable, Sendable {
    case normal, spread, perScreen
}

public enum Source: String, Codable, Sendable {
    case mine, spreads, apple, discovered
}

/// Recognises a file by path, size and date. Another file, another key.
public struct WallpaperKey: Codable, Hashable, Sendable {
    public var path: String
    public var size: Int64
    public var mtime: Double

    public init(path: String, size: Int64, mtime: Double) {
        self.path = path; self.size = size; self.mtime = mtime
    }

    public static func of(_ url: URL) throws -> WallpaperKey {
        let a = try FileManager.default.attributesOfItem(atPath: url.path)
        let size = (a[.size] as? NSNumber)?.int64Value ?? 0
        let mtime = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return WallpaperKey(path: url.path, size: size, mtime: mtime)
    }
}

/// One wallpaper in the library. A set (a picture of its own for each display) is one wallpaper too.
public struct Wallpaper: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// Screen ID -> path; "*" = the same picture for every display (or the source of a spread).
    public var files: [String: String]
    /// The dark version, with the same keys as `files`.
    public var darkFiles: [String: String]?
    public var key: WallpaperKey
    public var mode: Mode
    public var spread: Placement
    public var perScreen: [String: Placement]
    public var favorite: Bool
    public var never: Bool
    public var source: Source

    public init(id: UUID = UUID(), name: String, files: [String: String], darkFiles: [String: String]? = nil,
                key: WallpaperKey, mode: Mode, spread: Placement = .init(), perScreen: [String: Placement] = [:],
                favorite: Bool = false, never: Bool = false, source: Source) {
        self.id = id; self.name = name; self.files = files; self.darkFiles = darkFiles; self.key = key
        self.mode = mode; self.spread = spread; self.perScreen = perScreen
        self.favorite = favorite; self.never = never; self.source = source
    }

    /// The main file: "*", or else the first one by key.
    public var primaryFile: String? { files["*"] ?? files.sorted { $0.key < $1.key }.first?.value }
}

public struct Settings: Codable, Equatable, Sendable {
    public var gapMM: Double = 18
    public var align: VerticalAlign = .top
    /// Sizes from before setups existed, by screen ID. A new setup starts with them.
    public var mmOverride: [String: CGSize] = [:]
    public var lightRotation: UUID?
    public var darkRotation: UUID?
    public var hotkeys: [String: String] = ["next": "⌃⌥⌘→", "previous": "⌃⌥⌘←", "favorite": "⌃⌥⌘F"]
    public var paused: Bool = false
    public var screensaver = ScreensaverSettings()
    /// The folder with the wallpapers. nil = ~/Pictures/Wallpaper.
    public var wallpaperFolder: String?
    /// Every desk Widewall has seen, each with its own displays.
    public var setups: [Setup] = []
    /// Bring back what stood on a desk when its displays are connected again.
    public var switchSetups = true
    /// Search results you never want to see again.
    public var hiddenResults: [String] = []

    public init() {}
}

// Missing fields (a file from an older version) get their standard value, so the file is not set aside as broken.
extension Wallpaper {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        files = try c.decode([String: String].self, forKey: .files)
        darkFiles = try c.decodeIfPresent([String: String].self, forKey: .darkFiles)
        key = try c.decode(WallpaperKey.self, forKey: .key)
        mode = try c.decodeIfPresent(Mode.self, forKey: .mode) ?? .normal
        spread = try c.decodeIfPresent(Placement.self, forKey: .spread) ?? Placement()
        perScreen = try c.decodeIfPresent([String: Placement].self, forKey: .perScreen) ?? [:]
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        never = try c.decodeIfPresent(Bool.self, forKey: .never) ?? false
        source = try c.decodeIfPresent(Source.self, forKey: .source) ?? .mine
    }
}

extension Settings {
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gapMM = try c.decodeIfPresent(Double.self, forKey: .gapMM) ?? gapMM
        align = try c.decodeIfPresent(VerticalAlign.self, forKey: .align) ?? align
        mmOverride = try c.decodeIfPresent([String: CGSize].self, forKey: .mmOverride) ?? mmOverride
        lightRotation = try c.decodeIfPresent(UUID.self, forKey: .lightRotation)
        darkRotation = try c.decodeIfPresent(UUID.self, forKey: .darkRotation)
        hotkeys = try c.decodeIfPresent([String: String].self, forKey: .hotkeys) ?? hotkeys
        paused = try c.decodeIfPresent(Bool.self, forKey: .paused) ?? paused
        screensaver = try c.decodeIfPresent(ScreensaverSettings.self, forKey: .screensaver) ?? screensaver
        wallpaperFolder = try c.decodeIfPresent(String.self, forKey: .wallpaperFolder)
        setups = try c.decodeIfPresent([Setup].self, forKey: .setups) ?? setups
        switchSetups = try c.decodeIfPresent(Bool.self, forKey: .switchSetups) ?? switchSetups
        hiddenResults = try c.decodeIfPresent([String].self, forKey: .hiddenResults) ?? hiddenResults
    }
}
