import AppKit
import IOKit
import WidewallCore

/// Reads the connected displays: real pixels, real millimetres and their place in macOS.
@MainActor
enum ScreenReader {
    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }

    /// How macOS names a display in its own files.
    static func uuid(of screen: NSScreen) -> String? {
        displayID(of: screen).flatMap { CGDisplayCreateUUIDFromDisplayID($0)?.takeRetainedValue() }.map { CFUUIDCreateString(nil, $0) as String }
    }

    static func pixels(of screen: NSScreen) -> CGSize {
        if let id = displayID(of: screen), let mode = CGDisplayCopyDisplayMode(id) {
            return CGSize(width: mode.pixelWidth, height: mode.pixelHeight)
        }
        let s = screen.backingScaleFactor
        return CGSize(width: screen.frame.width * s, height: screen.frame.height * s)
    }

    /// Every connected display with its ID. Two identical monitors get "#2" on the second, counted left to right, then top to bottom.
    static func identities() -> [(screen: NSScreen, id: String)] {
        let ordered = NSScreen.screens.sorted { ($0.frame.minX, -$0.frame.maxY) < ($1.frame.minX, -$1.frame.maxY) }
        let ids = ScreenSpec.uniqueIDs(ordered.map { ScreenSpec.makeID(name: $0.localizedName, px: pixels(of: $0)) })
        return Array(zip(ordered, ids))
    }

    static func id(of screen: NSScreen) -> String {
        identities().first { $0.screen == screen }?.id ?? ScreenSpec.makeID(name: screen.localizedName, px: pixels(of: screen))
    }

    static func current(settings: Settings) -> [ScreenSpec] {
        identities().map { screen, id in
            let px = pixels(of: screen), display = displayID(of: screen)
            // A display on its side: sizes are written down lying flat.
            func turned(_ s: CGSize) -> CGSize { (s.width > s.height) == (px.width > px.height) ? s : CGSize(width: s.height, height: s.width) }
            let mm = resolveMM(reported: display.map { turned(CGDisplayScreenSize($0)) } ?? .zero, points: screen.frame.size,
                               override: settings.mmOverride.forScreen(id: id, name: screen.localizedName), exact: display.flatMap(ownSize).map(turned))
            return ScreenSpec(id: id, name: screen.localizedName, px: px, mm: mm, originX: screen.frame.minX,
                              isMain: display.map { CGDisplayIsMain($0) != 0 } ?? false,
                              originY: screen.frame.minY, pointHeight: screen.frame.height, isBuiltin: display.map { CGDisplayIsBuiltin($0) != 0 } ?? false)
        }
    }

    /// The same displays at the size they report themselves, without what was set by hand.
    static func reported(_ screens: [ScreenSpec]) -> [ScreenSpec] {
        let own = current(settings: Settings())
        return screens.map { s in own.first { $0.id == s.id } ?? s }
    }

    private static var edids: (displays: [CGDirectDisplayID], list: [EDID]) = ([], [])

    /// The size the monitor itself reports. macOS rounds it to whole centimetres, which puts a spread up to 8 mm off.
    private static func ownSize(_ id: CGDirectDisplayID) -> CGSize? {
        let displays = NSScreen.screens.compactMap(displayID)
        if edids.displays != displays { edids = (displays, readEDIDs()) }
        return edids.list.first { $0.vendor == CGDisplayVendorNumber(id) && $0.model == CGDisplayModelNumber(id) && $0.serial == CGDisplaySerialNumber(id) }?.mm
    }

    private static func readEDIDs() -> [EDID] {
        // Apple silicon, then Intel.
        [("IOPortTransportStateDisplayPort", "EDID"), ("IODisplayConnect", "IODisplayEDID")].flatMap { service, key -> [EDID] in
            var found: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(service), &found) == KERN_SUCCESS else { return [] }
            defer { IOObjectRelease(found) }
            var out: [EDID] = []
            while case let entry = IOIteratorNext(found), entry != 0 {
                defer { IOObjectRelease(entry) }
                if let data = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data,
                   let e = EDID(data) { out.append(e) }
            }
            return out
        }
    }

    static func screen(withID id: String) -> NSScreen? {
        identities().first { $0.id == id }?.screen
    }
}

enum Appearance {
    static var isDark: Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }

    /// Whether macOS is light at this hour. Fixed appearance: always the same. Automatic follows the sun.
    /// shortcut: 7 to 19 stands in for sunrise and sunset, use the real times when Widewall ever knows the location.
    static func isLight(at hour: Int) -> Bool {
        if hour == Calendar.current.component(.hour, from: Date()) || !UserDefaults.standard.bool(forKey: "AppleInterfaceStyleSwitchesAutomatically") { return !isDark }
        return (7..<19).contains(hour)
    }
}
