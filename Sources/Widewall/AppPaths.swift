import Foundation

/// Where Widewall keeps its files.
struct AppPaths: Sendable {
    var support: URL
    var wallpapers: URL

    static let live: AppPaths = {
        Legacy.run()
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return AppPaths(support: base.appendingPathComponent("Widewall"), wallpapers: defaultWallpapers)
    }()

    static var defaultWallpapers: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/Wallpaper")
    }

    var renders: URL { support.appendingPathComponent("renders") }
    var thumbs: URL { support.appendingPathComponent("thumbs") }
    var upscale: URL { wallpapers.appendingPathComponent("_upscale") }
    var library: URL { support.appendingPathComponent("library.json") }
    /// Wallpapers from folders that are not in use now.
    var aside: URL { support.appendingPathComponent("library-aside.json") }
    var rotations: URL { support.appendingPathComponent("rotations.json") }
    var settings: URL { support.appendingPathComponent("settings.json") }
    var current: URL { support.appendingPathComponent("current.json") }
    /// The screen saver from before Widewall, to put back.
    var previousSaver: URL { support.appendingPathComponent("schermbeveiliging-vorige.plist") }
    var spreads: URL { wallpapers.appendingPathComponent("Spreads") }
    var discovered: URL { wallpapers.appendingPathComponent("Discovered") }
    /// Full pictures that were only looked at in Discover; macOS may clean this folder up.
    var previews: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("nl.murmweb.widewall/preview")
    }
}
