import AppKit
import WidewallCore
import Observation
import SwiftUI

/// Knows whether SpreadPaper, Multi Monitor Wallpaper or Livewall runs. No timer: macOS tells.
@Observable @MainActor
final class OtherApps {
    private(set) var running: [OtherWallpaperApps.App] = []
    /// "Ignore": not again until the next start.
    var dismissed = false
    private(set) var stopping = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    func start() {
        refresh()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
    }

    func refresh() {
        running = OtherWallpaperApps.conflicting(running: NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if running.isEmpty { stopping = false }
    }

    /// Asks them to quit. Nothing is removed, and their login items stay.
    func stopAll() {
        stopping = true
        let ids = Set(running.map(\.bundleID))
        for app in NSWorkspace.shared.runningApplications where ids.contains(app.bundleIdentifier ?? "") {
            app.terminate()
        }
    }

    /// "SpreadPaper", "SpreadPaper and Livewall", "A, B and C".
    var names: String {
        let n = running.map(\.name)
        guard n.count > 1 else { return n.first ?? "" }
        return n.dropLast().joined(separator: ", ") + " and " + n.last!
    }
}

/// Another app sets wallpapers too: then this one keeps losing. One tap ends that.
struct OtherAppsNotice: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let o = model.otherApps
        if !o.running.isEmpty && !o.dismissed {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.soft)
                Text("\(o.names) \(o.running.count == 1 ? "sets" : "set") wallpapers too").fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if o.stopping { ProgressView().controlSize(.small) } else {
                    Button("Ignore") { o.dismissed = true }.buttonStyle(FlatButton(padding: 9))
                    Button("Quit") { o.stopAll() }.buttonStyle(FlatButton(primary: true, padding: 9)).help("Quit \(o.names)")
                }
            }
            .font(Theme.body)
            .padding(.leading, 10).padding(6).background(Theme.fill, in: .rect(cornerRadius: 10))
        }
    }
}
