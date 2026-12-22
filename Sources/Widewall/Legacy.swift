import Foundation
import WidewallCore

/// Brings data over from the names this app had before (Backdrop, and Behang before that).
/// Runs once per launch and does nothing when the earlier data is already there.
enum Legacy {
    static func run() { _ = once }

    private static let once: Void = {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        migrateSupportFolder(in: base)
        carryOverDefaults()
    }()

    /// The one-time flags lived under the old bundle id. Without them the first launch would import again and ask to open at login again.
    private static func carryOverDefaults() {
        let now = UserDefaults.standard
        guard !now.bool(forKey: "didCarryOverDefaults"), let old = UserDefaults(suiteName: "nl.murmweb.behang") else { return }
        for key in ["didImportSpreadPaper", "debugInterval"] {
            if now.object(forKey: key) == nil, let v = old.object(forKey: key) { now.set(v, forKey: key) }
        }
        now.set(true, forKey: "didCarryOverDefaults")
    }

    /// True once, when the app under its earlier name opened at login: then Widewall takes that over.
    static func takeLoginItem() -> Bool {
        let now = UserDefaults.standard
        guard !now.bool(forKey: "didTakeLoginItem") else { return false }
        now.set(true, forKey: "didTakeLoginItem")
        return UserDefaults(suiteName: "nl.murmweb.behang")?.bool(forKey: "didRegisterLoginItemBackdrop") ?? false
    }
}
