import CoreGraphics
import Foundation

/// The order in Discover, and what wallhaven calls it.
public enum DiscoverSort: String, CaseIterable, Identifiable, Sendable {
    case favorites, topWeek, topMonth, topYear, newest, random

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .favorites: "Most favorited"
        case .topWeek: "Top this week"
        case .topMonth: "Top this month"
        case .topYear: "Top this year"
        case .newest: "Newest"
        case .random: "Random"
        }
    }

    /// (sorting, topRange) for `WallhavenQuery`.
    public var query: (sorting: String, topRange: String?) {
        switch self {
        case .favorites: ("favorites", nil)
        case .topWeek: ("toplist", "1w")
        case .topMonth: ("toplist", "1M")
        case .topYear: ("toplist", "1y")
        case .newest: ("date_added", nil)
        case .random: ("random", nil)
        }
    }
}

/// The file name in the Discovered folder: the name from the download URL, without its query.
/// The website chooses it, and `%2F` in it becomes a real slash. Only the last piece counts, without dots in front, so it never leaves the folder.
public func discoveredFileName(_ url: URL) -> String {
    let name = url.lastPathComponent.split(separator: "/").last?.drop { $0 == "." } ?? ""
    return name.isEmpty ? "wallpaper" : String(name)
}

/// The website chooses the addresses too: `file:` would read this Mac.
public func isFromTheWeb(_ urls: [URL]) -> Bool { urls.allSatisfy { $0.scheme?.lowercased() == "https" } }
