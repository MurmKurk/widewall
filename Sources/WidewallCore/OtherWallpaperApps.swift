/// Other apps that set wallpapers too. Two of them at once get in each other's way.
public enum OtherWallpaperApps {
    public struct App: Sendable, Equatable {
        public var bundleID: String
        public var name: String
    }

    public static let known: [App] = [
        App(bundleID: "com.cattlea.SpreadPaper", name: "SpreadPaper"),
        App(bundleID: "com.HobbyistSoftware.mmw", name: "Multi Monitor Wallpaper"),
        App(bundleID: "nl.murmweb.livewall", name: "Livewall"),
    ]

    /// Which known apps are running, in a fixed order.
    public static func conflicting(running: [String]) -> [App] {
        let ids = Set(running)
        return known.filter { ids.contains($0.bundleID) }
    }
}
