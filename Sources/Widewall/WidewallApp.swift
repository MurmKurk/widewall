import SwiftUI
import WidewallCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// `--data <folder>` runs against a folder of its own: for checks that must not touch the real desktop or data.
    let model: AppModel = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--data"), i + 1 < args.count else { return AppModel() }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("Wallpaper"), withIntermediateDirectories: true)
        return AppModel(paths: AppPaths(support: dir, wallpapers: dir.appendingPathComponent("Wallpaper")), sandbox: true)
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        // For checks from the terminal: Widewall --apply wallpaper.json sets it and quits.
        if let i = args.firstIndex(of: "--apply"), i + 1 < args.count {
            Task {
                do {
                    let data = try Data(contentsOf: URL(fileURLWithPath: args[i + 1]))
                    let w = try JSONDecoder().decode(Wallpaper.self, from: data)
                    model.screens = model.readScreens()
                    await model.setNow(w, sweeping: args.contains("--sweep"))
                    if let e = model.lastError { print("error: \(e)"); exit(1) }
                    if args.contains("--sweep") { try? await Task.sleep(for: .seconds(2)) }
                    for s in NSScreen.screens {
                        print("\(ScreenReader.id(of: s))\t\(NSWorkspace.shared.desktopImageURL(for: s)?.path ?? "-")")
                    }
                    exit(0)
                } catch { print("error: \(error)"); exit(1) }
            }
            return
        }
        model.start()
        #if DEBUG
        // For checks of the design: Widewall --data <folder> --snapshot main picture.png draws it and quits.
        if let i = args.firstIndex(of: "--snapshot"), i + 2 < args.count {
            Task { await Snapshot.write(args[i + 1], model: model, to: URL(fileURLWithPath: args[i + 2])); exit(0) }
            return
        }
        #endif
        watchWindows()
        // Opened by hand (Finder, Spotlight, the Dock): the window comes too. At login only the icon in the menu bar.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if args.contains("--show") || !(atLogin || args.contains("--data")) { Task { showMain() } }
    }

    /// Only SwiftUI can open its own window; the app hands over how.
    var openMain: (() -> Void)?
    private func showMain() {
        // First a normal app, or the menus at the top stay those of the app before.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(); openMain?()
    }

    /// Opened once more while it runs. AppKit counts the live wallpaper as a window too, so its own answer is no use here.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { showMain(); return false }

    /// Closing the window closes the window: the rotations and the shortcuts go on.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// While a window is open Widewall is a normal app with a Dock icon and a place in Cmd-Tab; with none open it goes back to the menu bar alone.
    private func watchWindows() {
        let names: [Notification.Name] = [NSWindow.didBecomeMainNotification, NSWindow.willCloseNotification,
                                          NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification]
        for name in names {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let closing = name == NSWindow.willCloseNotification ? note.object as? NSWindow : nil
                Task { @MainActor in self?.updateActivationPolicy(ignoring: closing) }
            }
        }
    }

    private func updateActivationPolicy(ignoring closing: NSWindow?) {
        let open = NSApp.windows.contains { $0 !== closing && $0.isVisible && !$0.isMiniaturized && $0.canBecomeMain && !($0 is NSPanel) }
        let wanted: NSApplication.ActivationPolicy = open ? .regular : .accessory
        if NSApp.activationPolicy() != wanted { NSApp.setActivationPolicy(wanted) }
        if !open { Task { await model.thumbs.forget() } }
    }
}

@main
struct WidewallApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @AppStorage("showInMenuBar") private var inMenuBar = true
    @Environment(\.openWindow) private var openWindow

    init() {
        #if DEBUG
        if Snapshot.asked { Snapshot.hideWindows() }
        #endif
        if !CommandLine.arguments.contains("--data") { Legacy.run() }
    }

    var body: some Scene {
        let _ = delegate.openMain = { openWindow(id: "main") }
        MenuBarExtra(isInserted: $inMenuBar) {
            MenuPanel().environment(delegate.model)
        } label: { Image(nsImage: Mark.menuBar) }
        .menuBarExtraStyle(.window)

        Window("Widewall", id: "main") {
            MainWindow()
                .frame(minWidth: 1100, minHeight: 680)
                .noInitialFocus().tallTitleBar()
                // The first click on a window in the background already picks the picture under it.
                .allowsWindowActivationEvents(true)
                .environment(delegate.model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 840)
        // At login only the icon in the menu bar, but the very first start shows itself. The rest is up to the delegate.
        .defaultLaunchBehavior(CommandLine.arguments.contains("--snapshot") || delegate.model.needsOnboarding || !inMenuBar ? .presented : .suppressed)
        .commands { Commands(model: delegate.model) }

        Settings {
            SettingsView().environment(delegate.model)
        }
        .windowResizability(.contentSize)
    }
}

/// The menus at the top of the screen. Everything you can do in the window is here too, with its shortcut.
private struct Commands: SwiftUI.Commands {
    var model: AppModel
    private static let views = Array(MainTab.allCases.enumerated())

    var body: some SwiftUI.Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Widewall") {
                let credits = NSMutableAttributedString(
                    string: "Open source, MIT license.\nMade with DockProgress. Wallpapers from wallhaven.cc and 512 Pixels stay with their makers.",
                    attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
                NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
            }
        }
        CommandGroup(replacing: .newItem) { Button("Add Images…") { chooseImages(for: model) }.keyboardShortcut("o") }
        CommandGroup(before: .toolbar) {
            ForEach(Self.views, id: \.element) { i, t in
                Toggle(t.label, isOn: Binding(get: { model.tab == t }, set: { _ in model.tab = t })).keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
            }
            Divider()
        }
        CommandMenu("Wallpaper") {
            let stage = model.stage, busy = stage.editing || model.needsOnboarding
            Group {
                Button("Set Wallpaper") { Task { await stage.set() } }.keyboardShortcut(.return).disabled(stage.shown == nil)
                Button("Next Wallpaper") { model.engine.next() }.keyboardShortcut("]").disabled(model.library.isEmpty)
                Button("Previous Wallpaper") { model.engine.previous() }.keyboardShortcut("[").disabled(model.history.items.count < 2)
                Divider()
                Picker("Placement", selection: Binding(get: { stage.shown?.mode ?? .normal }, set: { m in stage.edit { $0.mode = m } })) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline).disabled(stage.shown == nil)
                Divider()
                Button("Zoom In") { stage.zoom(to: stage.zoom + 0.05, on: nil, keep: true) }.keyboardShortcut("+")
                Button("Zoom Out") { stage.zoom(to: stage.zoom - 0.05, on: nil, keep: true) }.keyboardShortcut("-")
                Button("Center and Fit") { stage.center() }.keyboardShortcut("0")
                Divider()
                Button(stage.shown?.favorite == true ? "Remove from Favorites" : "Add to Favorites") { if let w = stage.shown { model.setFavorite(w, !w.favorite) } }
                    .keyboardShortcut("d").disabled(stage.shown == nil || stage.item != nil)
                Button("Never Show Again") { if let i = stage.item { model.discover.hide(i) } else if let w = stage.shown { model.setNever(w) } }
                    .keyboardShortcut(.delete).disabled(stage.shown == nil)
                Divider()
                Button("Edit \(model.setup?.name ?? "Desk")…") { stage.editDesk() }.keyboardShortcut("e").disabled(model.setup == nil)
            }
            .disabled(busy)
        }
    }
}
