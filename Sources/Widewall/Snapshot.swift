#if DEBUG
import AppKit
import SwiftUI
import WidewallCore

/// Takes a picture of a window of Widewall, light or dark, for checks of the design. These are the real windows,
/// with real glass, blur and title bars, but they hang behind the wallpaper: nobody sees them.
@MainActor
enum Snapshot {
    static var asked: Bool { CommandLine.arguments.contains("--snapshot") }
    private static func arg(_ k: String) -> String? { CommandLine.arguments.first { $0.hasPrefix("--\(k)=") }.map { String($0.dropFirst(k.count + 3)) } }

    /// `main` (with --tab=, --edit, --select=display, --mode=, --query=, --wallpaper=, --width=, --height=), `menu`, or `settings` (with --tab=General).
    /// All of them with --do= and --wait=.
    static func write(_ name: String, model: AppModel, to url: URL) async {
        let look = NSAppearance(named: url.lastPathComponent.contains("dark") ? .darkAqua : .aqua)
        NSApp.appearance = look
        try? await Task.sleep(for: .seconds(1))
        let window: NSWindow
        switch name {
        case "settings":
            let menu = NSApp.mainMenu?.items.first?.submenu
            if let i = menu?.items.firstIndex(where: { $0.keyEquivalent == "," }) { menu?.performActionForItem(at: i) }
            try? await Task.sleep(for: .seconds(1))
            guard let w = NSApp.windows.first(where: { $0.toolbar?.items.isEmpty == false }) else { return print("no settings window") }
            window = w
            if let t = arg("tab"), let i = w.toolbar?.items.first(where: { $0.label == t }), let a = i.action { NSApp.sendAction(a, to: i.target, from: i) }
        case "measure":
            // The codes on every display, each in a picture of its own. With --photo= that photo is read, and what it says is printed.
            model.stage.editDesk()
            DeskMeasure.shared.start(model)
            try? await Task.sleep(for: .seconds(1.5))
            for w in NSApp.windows where w.isVisible && NSScreen.screens.contains(where: { $0.frame == w.frame }) { capture(w, to: url.deletingPathExtension().appendingPathExtension("\(Int(w.frame.width)).png")) }
            if let f = arg("photo"), let d = try? Data(contentsOf: URL(fileURLWithPath: f)) {
                print("problem:", await DeskMeasure.shared.read(d) ?? "none", "toast:", model.toast?.text ?? "-")
                for f in (model.stage.trial?.frames ?? [:]).sorted(by: { $0.key < $1.key }) { print(f.key, f.value) }
            }
            return
        case "menu":
            window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
            let host = NSHostingView(rootView: MenuPanel().clipShape(.rect(cornerRadius: 12)).environment(model))
            window.contentView = host; window.backgroundColor = .clear; window.isOpaque = false
            window.setContentSize(host.fittingSize); window.orderFrontRegardless()
        default:
            guard let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) else { return print("no main window", NSApp.windows.map { "\($0.identifier?.rawValue ?? "-") \($0.className) \($0.isVisible) \($0.frame)" }) }
            window = w
            if let t = arg("tab").flatMap(MainTab.init) { model.tab = t }
            window.setFrame(NSRect(x: window.frame.minX, y: window.frame.minY, width: Double(arg("width") ?? "") ?? 1440, height: Double(arg("height") ?? "") ?? 900), display: true)
        }
        try? await Task.sleep(for: .seconds(2))
        if let m = arg("mode").flatMap(Mode.init) { model.stage.edit(keep: false) { $0.mode = m } }
        if let q = arg("query") { model.discover.query = q; try? await Task.sleep(for: .seconds(1)) }
        if CommandLine.arguments.contains("--edit") { model.stage.editDesk() }
        if let s = arg("select") { model.stage.selected = model.screens.first { $0.name == s }?.id }
        if let n = arg("wallpaper"), let w = model.library.first(where: { $0.name == n }) { model.stage.show(w, visiting: model.tab == .library) }
        for step in (arg("do") ?? "").split(separator: ";") { await act(step.split(separator: " ").map(String.init), in: window, model) }
        try? await Task.sleep(for: .seconds(Double(arg("wait") ?? "") ?? 2.5))
        let stage = model.stage
        print(model.tab, stage.shown?.name ?? "-", stage.shown?.mode.rawValue ?? "-", "selected:", stage.selected ?? "-", "zoom:", stage.zoom, "found:", stage.item?.id ?? "-")
        capture(window, to: url)
    }

    /// Through the WindowServer: cacheDisplay leaves out glass and images.
    private static func capture(_ window: NSWindow, to url: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l\(window.windowNumber)", url.path]
        try? p.run(); p.waitUntilExit()
    }

    /// `--do="click 215 26; drag 600 500 680 500; key a; wait 1"`: the mouse and the keyboard for this window alone, from its top left corner.
    /// For checks of the memory: `scroll 4000`, `next 10`, `close` and `mem`, which prints how many MB are in use.
    /// For checks of what stays: `folder /path` and `displays one.json`.
    private static func act(_ step: [String], in window: NSWindow, _ model: AppModel) async {
        let n = step.dropFirst().compactMap(Double.init)
        func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double) {
            if let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: window.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
        }
        switch step.first {
        case "click": mouse(.leftMouseDown, n[0], n[1]); try? await Task.sleep(for: .milliseconds(60)); mouse(.leftMouseUp, n[0], n[1])
        case "drag":
            mouse(.leftMouseDown, n[0], n[1])
            for i in 1...12 {
                try? await Task.sleep(for: .milliseconds(20))
                mouse(.leftMouseDragged, n[0] + (n[2] - n[0]) * Double(i) / 12, n[1] + (n[3] - n[1]) * Double(i) / 12)
            }
            if step.last != "hold" { mouse(.leftMouseUp, n[2], n[3]) }
        case "key":
            let c = step[1] == "return" ? "\r" : step[1] == "esc" ? "\u{1b}" : step[1], code: UInt16 = step[1] == "return" ? 36 : step[1] == "esc" ? 53 : 0
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                        context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code), !window.performKeyEquivalent(with: e) { window.sendEvent(e) }
        case "scroll":
            func largest(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(largest) }
            guard let s = window.contentView.map(largest)?.max(by: { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }) else { break }
            for _ in 0..<20 { s.contentView.scroll(to: NSPoint(x: 0, y: s.contentView.bounds.minY + n[0] / 20)); s.reflectScrolledClipView(s.contentView); try? await Task.sleep(for: .milliseconds(120)) }
        case "next": for _ in 0..<Int(n[0]) { model.engine.next(); try? await Task.sleep(for: .milliseconds(700)) }
        case "close": window.performClose(nil); await model.thumbs.forget()
        // Another wallpaper folder, and other displays (a file next to displays.json).
        case "folder": model.settings.wallpaperFolder = step[1]
        case "displays":
            let now = model.paths.support.appendingPathComponent("displays.json")
            try? FileManager.default.removeItem(at: now)
            try? FileManager.default.copyItem(at: model.paths.support.appendingPathComponent(step[1]), to: now)
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        case "mem":
            var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
            print("mem", info.phys_footprint / 1_000_000, "MB")
        default: break
        }
        try? await Task.sleep(for: .seconds(step.first == "wait" ? n[0] : 0.6))
    }

    /// Every window of this run stays behind the wallpaper, also the ones SwiftUI opens, and looks like the one in front.
    static func hideWindows() {
        func replace(_ s: Selector, in c: AnyClass = NSWindow.self, _ make: (IMP) -> Any) {
            guard let m = class_getInstanceMethod(c, s) else { return }
            method_setImplementation(m, imp_implementationWithBlock(make(method_getImplementation(m))))
        }
        let under = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 10)
        for s in [#selector(NSWindow.makeKeyAndOrderFront(_:)), #selector(NSWindow.orderFront(_:))] {
            replace(s) { old in
                let f = unsafeBitCast(old, to: (@convention(c) (NSWindow, Selector, Any?) -> Void).self)
                return { (w: NSWindow, sender: Any?) in w.level = under; f(w, s, sender) } as @convention(block) (NSWindow, Any?) -> Void
            }
        }
        let front = #selector(NSWindow.orderFrontRegardless), order = #selector(NSWindow.order(_:relativeTo:))
        replace(front) { old in
            let f = unsafeBitCast(old, to: (@convention(c) (NSWindow, Selector) -> Void).self)
            return { (w: NSWindow) in w.level = under; f(w, front) } as @convention(block) (NSWindow) -> Void
        }
        replace(order) { old in
            let f = unsafeBitCast(old, to: (@convention(c) (NSWindow, Selector, Int, Int) -> Void).self)
            return { (w: NSWindow, place: Int, other: Int) in w.level = under; f(w, order, place, other) } as @convention(block) (NSWindow, Int, Int) -> Void
        }
        for s in [#selector(getter: NSWindow.isKeyWindow), #selector(getter: NSWindow.isMainWindow)] {
            replace(s) { _ in { (_: NSWindow) in true } as @convention(block) (NSWindow) -> Bool }
        }
        // Out of sight, macOS draws a window once a second. This one has to move for a recording.
        replace(#selector(getter: NSWindow.occlusionState)) { _ in { (_: NSWindow) in NSWindow.OcclusionState.visible.rawValue } as @convention(block) (NSWindow) -> UInt }
        // Otherwise a click on a picture only counts as "bring this window to the front".
        replace(#selector(getter: NSApplication.isActive), in: NSApplication.self) { _ in { (_: NSApplication) in true } as @convention(block) (NSApplication) -> Bool }
    }
}
#endif
