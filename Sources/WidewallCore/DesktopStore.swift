import Foundation

/// The part of the wallpaper store of macOS that holds the picture of each display.
public enum DesktopStore {
    public struct Choice: Equatable, Sendable {
        public var set: Date
        /// nil: not a picture file, but a colour or one of Apple's moving wallpapers.
        public var file: String?
    }

    /// What was chosen last for this display (its UUID), on any Space.
    public static func latest(for display: String, in data: Data) -> Choice? {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        let spaces = (root["Spaces"] as? [String: Any] ?? [:]).values.compactMap { $0 as? [String: Any] }
        let places = ([root] + spaces).map { ($0["Displays"] as? [String: Any])?[display] } + [root["AllSpacesAndDisplays"]]
        // One moving wallpaper for desktop and screen saver together stands under "Linked".
        let newest = places.compactMap { $0 as? [String: Any] }.flatMap { place in ["Desktop", "Linked"].compactMap { place[$0] as? [String: Any] } }
            .compactMap { desktop in (desktop["LastSet"] as? Date).map { (set: $0, desktop: desktop) } }
            .max { $0.set < $1.set }
        guard let newest, let first = ((newest.desktop["Content"] as? [String: Any])?["Choices"] as? [[String: Any]])?.first else { return nil }
        let config = (first["Configuration"] as? Data).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        return Choice(set: newest.set, file: ((config?["url"] as? [String: Any])?["relative"] as? String).flatMap { URL(string: $0)?.path })
    }
}

/// Another app or System Settings put something else there after we did.
public func overruled(_ latest: DesktopStore.Choice?, since: Date, ours: (String) -> Bool) -> Bool {
    guard let latest, latest.set > since else { return false }
    return !(latest.file.map(ours) ?? false)
}

/// The name of the picture made for a display. A slash in the name of a display becomes a colon, the way the Finder does it.
public func renderName(_ display: String, _ stamp: Int) -> String { display.replacingOccurrences(of: "/", with: ":") + "-\(stamp).png" }

/// When each display last got a render, out of the names "<display>-<milliseconds>.png".
public func setTimes(renders names: [String]) -> [String: Date] {
    var out: [String: Date] = [:]
    for name in names {
        guard let m = name.wholeMatch(of: /(.+)-(\d{13})\.png/), let ms = Double(m.2) else { continue }
        let display = m.1.replacingOccurrences(of: ":", with: "/")
        out[display] = max(out[display] ?? .distantPast, Date(timeIntervalSince1970: ms / 1000))
    }
    return out
}

/// A picture this app made for a display, also under its earlier names.
public func isOwnRender(_ path: String) -> Bool {
    let url = URL(fileURLWithPath: path)
    return url.deletingLastPathComponent().lastPathComponent == "renders" && !setTimes(renders: [url.lastPathComponent]).isEmpty
}
