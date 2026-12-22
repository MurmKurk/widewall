import AppKit
import WidewallCore

/// Installs the Widewall screen saver and selects it in macOS (or puts the previous choice back).
@MainActor
enum SaverInstaller {
    static var bundled: URL? { Bundle.main.url(forResource: "Widewall", withExtension: "saver") }
    static var installed: URL {
        URL(fileURLWithPath: realHome()).appendingPathComponent("Library/Screen Savers/Widewall.saver")
    }
    /// The same saver under the names the app had before.
    static var legacy: [URL] {
        formerAppNames.map { URL(fileURLWithPath: realHome()).appendingPathComponent("Library/Screen Savers/\($0).saver") }
    }

    enum Problem: LocalizedError {
        case notBundled, noPrevious
        var errorDescription: String? {
            switch self {
            case .notBundled: "This copy of Widewall doesn’t include the screen saver. Rebuild the app."
            case .noPrevious: "No previous screen saver was saved. Choose one in System Settings > Screen Saver."
            }
        }
    }

    /// Is Widewall the screen saver in macOS now?
    static var isSelected: Bool {
        guard let data = try? Data(contentsOf: SaverStore.storeURL) else { return false }
        return SaverStore.isSelected(installed, in: data)
    }

    /// Copies the saver out of the app when it is missing or older.
    static func install() throws {
        guard let bundled else { throw Problem.notBundled }
        let fm = FileManager.default
        if fm.fileExists(atPath: installed.path), version(of: installed) == version(of: bundled) { return }
        try fm.createDirectory(at: installed.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: installed.path) { try fm.trashItem(at: installed, resultingItemURL: nil) }
        try copyApprovedSaver(bundled, to: installed)
        // An old version that is already loaded would stay in memory, and without a restart of WallpaperAgent the screen stays black.
        if NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.ScreenSaver.Engine").isEmpty {
            run("/usr/bin/killall", "legacyScreenSaver")
            run("/usr/bin/killall", "WallpaperAgent")
        }
    }

    /// If a saver under an earlier name was selected, select this one in the same places. The saved previous choice stays as it was.
    static func migrateFromFormerNames() {
        let fm = FileManager.default
        let old = legacy.filter { fm.fileExists(atPath: $0.path) }
        // Never point macOS at a saver that is not there.
        guard !old.isEmpty, fm.fileExists(atPath: installed.path) else { return }
        if let data = try? Data(contentsOf: SaverStore.storeURL), old.contains(where: { SaverStore.isSelected($0, in: data) }),
           let (out, _) = try? SaverStore.select(installed, in: data) {
            try? out.write(to: SaverStore.storeURL, options: .atomic)
        }
        for url in old { try? fm.trashItem(at: url, resultingItemURL: nil) }
        run("/usr/bin/killall", "WallpaperAgent")
    }

    /// Selects Widewall on every display and keeps what was there in `previous`.
    static func select(rememberIn previous: URL) throws {
        try install()
        let data = try Data(contentsOf: SaverStore.storeURL)
        let (out, before) = try SaverStore.select(installed, in: data)
        if let before { try before.write(to: previous, options: .atomic) }
        try out.write(to: SaverStore.storeURL, options: .atomic)
        run("/usr/bin/killall", "WallpaperAgent")
    }

    /// Puts the choice from before Widewall back.
    static func restore(from previous: URL) throws {
        guard let before = try? Data(contentsOf: previous) else { throw Problem.noPrevious }
        let data = try Data(contentsOf: SaverStore.storeURL)
        try SaverStore.restore(before, in: data).write(to: SaverStore.storeURL, options: .atomic)
        run("/usr/bin/killall", "WallpaperAgent")
    }

    static func startNow() {
        // The saver cannot see when it starts; this moment makes it open with the wallpaper of now.
        let stamp = AppPaths.live.support.appendingPathComponent(saverStartFile)
        try? String(Date().timeIntervalSince1970).write(to: stamp, atomically: true, encoding: .utf8)
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app"),
                                           configuration: NSWorkspace.OpenConfiguration())
    }

    /// When it starts is set in System Settings > Lock Screen.
    static func openLockScreenSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func version(of bundle: URL) -> String? {
        (NSDictionary(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")) as? [String: Any])?["CFBundleVersion"] as? String
    }

    private static func run(_ tool: String, _ args: String...) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }
}
