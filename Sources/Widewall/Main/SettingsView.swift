import ServiceManagement
import SwiftUI
import WidewallCore

struct SettingsView: View {
    @State var tab = "General"

    var body: some View {
        TabView(selection: $tab) {
            Tab("General", systemImage: "slider.horizontal.2.square", value: "General") { General() }
            Tab("Displays", systemImage: "display.2", value: "Displays") { Displays() }
            Tab("Shortcuts", systemImage: "keyboard", value: "Shortcuts") { Shortcuts() }
            Tab("Screen Saver", systemImage: "photo.tv", value: "Screen Saver") { Saver() }
        }
        .frame(width: 720)
        .containerBackground(Theme.panel, for: .window)
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, 16) }
        .font(Theme.body).foregroundStyle(Theme.ink).tint(Theme.ink)
        .noInitialFocus()
    }
}

/// One setting: what it is, what it does, and the control.
private struct Row<Control: View>: View {
    var title: String
    var text: String?
    var first = false
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.strong)
                if let text { Text(text).foregroundStyle(Theme.ink2).lineLimit(2).truncationMode(.middle) }
            }
            Spacer(minLength: 0)
            control
        }
        .frame(minHeight: 66)
        .overlay(alignment: .top) { if !first { Rectangle().fill(Theme.line).frame(height: 1) } }
    }
}

private struct Switch: View {
    var title: String
    @Binding var on: Bool
    var body: some View { Toggle(title, isOn: $on).toggleStyle(InkSwitch(bare: true)).fixedSize() }
}

// MARK: - General

private struct General: View {
    @Environment(AppModel.self) private var model
    @AppStorage("showInMenuBar") private var inMenuBar = true
    @AppStorage("showSharpness") private var sharpness = true
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        let hidden = model.library.filter(\.never).count + model.settings.hiddenResults.count
        VStack(spacing: 0) {
            Row(title: "Open at login", text: SMAppService.mainApp.status == .requiresApproval
                ? "Allow it in System Settings, under General, Login Items." : "Rotations only run while Widewall is open.", first: true) {
                Switch(title: "Open at login", on: Binding(get: { atLogin }, set: { model.openAtLogin($0); atLogin = SMAppService.mainApp.status == .enabled }))
            }
            Row(title: "Show in the menu bar", text: "When off, open Widewall from Applications.") { Switch(title: "Show in the menu bar", on: $inMenuBar) }
            Row(title: "Warn when an image is soft", text: "Shows on every display on your desk whether the image has enough pixels.") { Switch(title: "Warn when an image is soft", on: $sharpness) }
            Row(title: "Wallpaper folder", text: (model.paths.wallpapers.path as NSString).abbreviatingWithTildeInPath + ". Your files never move.") {
                if model.settings.wallpaperFolder != nil { Button("Reset") { model.settings.wallpaperFolder = nil }.buttonStyle(FlatButton()) }
                Button("Change…") { model.chooseFolder() }.buttonStyle(FlatButton())
            }
            Row(title: "Wallpapers you never want to see", text: hidden == 0 ? "Nothing is hidden" : hidden == 1 ? "1 wallpaper is hidden" : "\(hidden) wallpapers are hidden") {
                Button("Restore All") { model.restoreAll() }.buttonStyle(FlatButton()).disabled(hidden == 0)
            }
        }
        .padding(.horizontal, 56).padding(.top, 14).padding(.bottom, 24)
    }
}

// MARK: - Displays

private struct Displays: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 0) {
            drawing
            Text("Your setups").font(Theme.strong).padding(.top, 18).padding(.bottom, 10)
            ForEach(model.settings.setups) { s in row(s) }
            Row(title: "Switch setups automatically", text: "Plug in and Widewall brings back what you had on those displays.") {
                Switch(title: "Switch setups automatically", on: $model.settings.switchSetups)
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 40).padding(.top, 18).padding(.bottom, 18)
    }

    private var drawing: some View {
        let layout = model.layout, k = min(600 / max(layout.size.width, 1), 128 / max(layout.size.height, 1))
        return ZStack(alignment: .topLeading) {
            ForEach(layout.screens, id: \.id) { s in
                let r = layout.rects[s.id] ?? .zero
                RoundedRectangle(cornerRadius: 4).fill(Theme.panel).strokeBorder(Theme.ink, lineWidth: 2)
                    .overlay { Text(r.width * k > 92 ? "\(inches(r.size)), \(Int(r.width.rounded())) mm" : inches(r.size)).font(Theme.strong).monospacedDigit() }
                    .frame(width: r.width * k, height: r.height * k).offset(x: r.minX * k, y: r.minY * k)
            }
        }
        .frame(width: layout.size.width * k, height: layout.size.height * k, alignment: .topLeading)
        .frame(maxWidth: .infinity).frame(height: 176, alignment: .center)
        .background(alignment: .bottom) { Theme.desk.frame(height: 14) }.background(Theme.wall)
        .clipShape(.rect(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }

    private func row(_ s: Setup) -> some View {
        let here = s.id == model.setup?.id
        return HStack(spacing: 8) {
            HStack(spacing: 14) {
                DeskGlyph(layout: SetupMenu.drawing(s), size: CGSize(width: 62, height: 28), line: 1.5)
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.name).font(Theme.strong)
                    Text(s.frames.sorted { $0.value.minX < $1.value.minX }.map { ScreenSpec.screenName(ofID: $0.key) }.joined(separator: ", ")).foregroundStyle(Theme.ink2).lineLimit(1)
                }
                Spacer(minLength: 0)
                if here { Text("Now").foregroundStyle(Theme.ink2) }
            }
            .padding(.horizontal, 10).frame(height: 48).background(here ? Theme.fill2 : .clear, in: .rect(cornerRadius: 7))
            .accessibilityElement(children: .combine)
            if here { Button("Edit…") { NSApp.activate(); openWindow(id: "main"); model.stage.editDesk() }.buttonStyle(FlatButton()) }
            Button("Delete") { model.deleteSetup(s) }.buttonStyle(FlatButton()).accessibilityLabel("Delete \(s.name)")
        }
        .padding(.vertical, 4)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

// MARK: - Shortcuts

private struct Shortcuts: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Select a shortcut and press the keys you want. They work in every app.").foregroundStyle(Theme.ink2).padding(.bottom, 12)
            ForEach(Shortcut.allCases) { s in
                HotkeyRow(shortcut: s, value: Binding(get: { model.settings.hotkeys[s.rawValue] ?? "" }, set: { model.settings.hotkeys[s.rawValue] = $0.isEmpty ? nil : $0 }))
            }
        }
        .padding(.horizontal, 56).padding(.top, 18).padding(.bottom, 24)
    }
}

/// Click, then press the shortcut. Esc cancels, Delete clears. Needs at least one modifier so it never steals plain typing.
private struct HotkeyRow: View {
    @Environment(AppModel.self) private var model
    var shortcut: Shortcut
    @Binding var value: String
    @State private var recording = false
    @State private var monitor: Any?
    @State private var hint: String?

    var body: some View {
        HStack(spacing: 10) {
            Text(shortcut.label)
            Spacer()
            if let hint { Text(hint).fontWeight(.medium).foregroundStyle(Theme.blurry) }
            Button { recording ? stop() : start() } label: {
                Text(recording ? "Press keys" : value.isEmpty ? "Record Shortcut" : value).foregroundStyle(recording ? Theme.onInk : value.isEmpty ? Theme.ink2 : Theme.ink).frame(width: 144)
            }
            .buttonStyle(FlatButton(picked: recording, height: 30))
            .accessibilityLabel("\(shortcut.label): \(value.isEmpty ? "no shortcut" : value)")
            Button { value = ""; hint = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.ink2).frame(width: 28, height: 28).contentShape(.rect) }
                .buttonStyle(.plain).opacity(value.isEmpty || recording ? 0 : 1).disabled(value.isEmpty || recording).accessibilityLabel("Clear shortcut for \(shortcut.label)")
        }
        .frame(minHeight: 43)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true; hint = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            switch e.keyCode {
            case 53: stop(); return nil                                   // Esc
            case 51, 117: if e.modifierFlags.isDisjoint(with: [.command, .option, .control]) { value = ""; stop(); return nil }   // Delete
            default: break
            }
            var mods: UInt32 = 0
            let f = e.modifierFlags
            if f.contains(.command) { mods |= 256 }
            if f.contains(.shift) { mods |= 512 }
            if f.contains(.option) { mods |= 2048 }
            if f.contains(.control) { mods |= 4096 }
            guard let text = HotkeySpec.format(keyCode: UInt32(e.keyCode), modifiers: mods) else {
                hint = mods == 0 || mods == 512 ? "Add ⌃, ⌥ or ⌘" : "That key can’t be used"
                return nil
            }
            if let other = Shortcut.allCases.first(where: { $0 != shortcut && model.settings.hotkeys[$0.rawValue] == text }) { hint = "In use: \(other.label)" }
            else { hint = nil; value = text; stop() }
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

// MARK: - Screen saver

private struct Saver: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var selected = SaverInstaller.isSelected
    @State private var drift = false

    var body: some View {
        @Bindable var model = model
        let on = model.settings.screensaver.enabled, rotates = model.settings.screensaver.mode == .rotation
        VStack(alignment: .leading, spacing: 0) {
            preview(on)
            Row(title: "Use Widewall as screen saver", text: on && !selected ? "macOS is using another screen saver now." : "It opens with exactly what stands on your displays.", first: true) {
                if on, !selected { Button("Use Widewall") { turn(true) }.buttonStyle(FlatButton()) }
                Switch(title: "Use Widewall as screen saver", on: Binding(get: { on }, set: { turn($0) }))
            }
            .padding(.top, 8)
            Group {
                Row(title: "Play the rotation", text: rotates ? nil : "Off: the wallpaper of the moment stays.") {
                    if rotates {
                        Segmented(title: "Each image", selection: $model.settings.screensaver.seconds, options: ScreensaverSettings.secondChoices) { s in
                            Text(s < 60 ? "\(s) s" : "\(s / 60) min")
                        }
                    }
                    Switch(title: "Play the rotation", on: Binding(get: { rotates }, set: { model.settings.screensaver.mode = $0 ? .rotation : .wallpaper }))
                }
                Row(title: "Move slowly", text: reduce ? "Reduce Motion is on in macOS, so the image stays still." : "Drifts through the image, so nothing burns in.") { Switch(title: "Move slowly", on: $model.settings.screensaver.motion) }
                Row(title: "Clock on the main display") { Switch(title: "Clock on the main display", on: $model.settings.screensaver.clock) }
            }
            .disabled(!on).opacity(on ? 1 : 0.4)
            Row(title: "When it starts is up to macOS") {
                Button("Lock Screen Settings…") { SaverInstaller.openLockScreenSettings() }.buttonStyle(FlatButton())
                Button("Start Now") { SaverInstaller.startNow() }.buttonStyle(FlatButton(primary: true)).disabled(!on || !selected)
            }
        }
        .padding(.horizontal, 56).padding(.top, 26).padding(.bottom, 20)
        .onAppear { selected = SaverInstaller.isSelected; drift = true }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in selected = SaverInstaller.isSelected }
    }

    private func preview(_ on: Bool) -> some View {
        MiniDesk(layout: model.layout, shown: on ? model.shown : [:], size: CGSize(width: 560, height: 142), edge: 3)
            .scaleEffect(drift && on && model.settings.screensaver.motion && !reduce ? 1.03 : 1)
            .animation(reduce ? nil : .easeInOut(duration: 12).repeatForever(autoreverses: true), value: drift)
            .frame(maxWidth: .infinity).frame(height: 176)
            .background(alignment: .bottom) { Theme.desk.frame(height: 12) }.background(Theme.wall)
            .clipShape(.rect(cornerRadius: 10))
    }

    private func turn(_ on: Bool) {
        guard !model.isSandbox else { model.settings.screensaver.enabled = on; return }
        do {
            if on { try SaverInstaller.select(rememberIn: model.paths.previousSaver) } else { try SaverInstaller.restore(from: model.paths.previousSaver) }
            model.settings.screensaver.enabled = on
        } catch { model.lastError = "The screen saver didn’t change: \(error.localizedDescription)" }
        // WallpaperAgent starts again and reads the choice; after that this is right.
        Task { try? await Task.sleep(for: .seconds(1.5)); selected = SaverInstaller.isSelected }
    }
}
