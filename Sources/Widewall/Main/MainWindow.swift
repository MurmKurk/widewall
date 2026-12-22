import SwiftUI
import UniformTypeIdentifiers
import WidewallCore

enum MainTab: String, CaseIterable, Identifiable {
    case desk, discover, rotations, library
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

/// The window: your own desk on top, to scale, and under it what you can do with it.
struct MainWindow: View {
    @Environment(AppModel.self) private var model
    /// The hour you look at in Rotations.
    @State private var hour = Calendar.current.component(.hour, from: Date())
    @State private var plan: [Wallpaper?] = []

    var body: some View {
        VStack(spacing: 0) {
            if model.needsOnboarding {
                FirstRun()
            } else if model.stage.editing {
                SetupEditor()
            } else {
                Header()
                OtherAppsNotice().padding(.horizontal, 20).padding(.vertical, 8)
                StageView(room: 98, gaps: model.tab != .rotations, hour: model.tab == .rotations ? hour : nil)
                    .overlay(alignment: .bottom) { if model.tab == .rotations { HourMarks(hour: $hour) } }
                    .overlay(alignment: .top) { StageBar(hour: hour) }
                    .frame(minHeight: 240, maxHeight: model.tab == .library ? 320 : .infinity)
                    .layoutPriority(model.tab == .library ? 0 : 1)
                pane.transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.panel)
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, 22) }
        .font(Theme.body).foregroundStyle(Theme.ink).tint(Theme.ink)
        .environment(\.accent, Accent(hue: model.stage.hue))
        .ignoresSafeArea()
        .dropDestination(for: URL.self) { urls, _ in
            Task { await model.add(urls) }
            return true
        }
        .onChange(of: model.tab) { model.stage.leave() }
        // The window opens: files may have come or gone.
        .task { await model.rescan() }
    }

    @ViewBuilder
    private var pane: some View {
        switch model.tab {
        case .desk: DeskPane()
        case .discover: DiscoverPane(store: model.discover)
        case .rotations: RotationsPane(hour: $hour, plan: $plan)
        case .library: LibraryPane()
        }
    }
}

/// The bar at the top: it takes the place of the title bar, next to the window buttons.
private struct Header: View {
    @Environment(AppModel.self) private var model
    @State private var menuOpen = false
    @State private var setting = false

    var body: some View {
        HStack(spacing: 20) {
            HStack(spacing: 2) {
                ForEach(MainTab.allCases) { t in
                    Button(t.label) { model.tab = t }.buttonStyle(TabButton(picked: model.tab == t))
                        .accessibilityAddTraits(model.tab == t ? .isSelected : [])
                }
            }
            Spacer(minLength: 0)
            if let setup = model.setup {
                Button { menuOpen.toggle() } label: {
                    HStack(spacing: 9) {
                        DeskGlyph(layout: model.layout, size: CGSize(width: 38, height: 16))
                        Text(setup.name)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    }
                }
                .buttonStyle(FlatButton())
                .popover(isPresented: $menuOpen, arrowEdge: .bottom) { SetupMenu { menuOpen = false } }
                .accessibilityLabel("Setup: \(setup.name)")
            }
            Button("Set Wallpaper") { Task { setting = true; await model.stage.set(); setting = false } }
                // In Discover "Keep" is the main action, and a window has only one.
                .buttonStyle(FlatButton(primary: model.stage.item == nil))
                .disabled(model.stage.shown == nil || setting)
        }
        .padding(.leading, 90).padding(.trailing, 14)
        .frame(height: 52)
        .background { Theme.panel.contentShape(.rect).gesture(WindowDragGesture()) }
    }
}

private struct TabButton: ButtonStyle {
    var picked: Bool

    func makeBody(configuration: Configuration) -> some View { Face(picked: picked, configuration: configuration) }

    private struct Face: View {
        var picked: Bool
        var configuration: Configuration
        @State private var hovered = false

        var body: some View {
            configuration.label.font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 12).frame(height: 28)
                .foregroundStyle(picked || hovered ? Theme.ink : Theme.ink2)
                .background(picked ? Theme.fill2 : hovered ? Theme.fill : .clear, in: .rect(cornerRadius: 7))
                .contentShape(.rect)
                .onHover { hovered = $0 }
                .animation(Motion.fade, value: hovered)
        }
    }
}

/// On the wall: how the picture lies over the displays, and one line about what you can do here.
private struct StageBar: View {
    @Environment(AppModel.self) private var model
    var hour: Int

    private var stage: Stage { model.stage }

    private var mode: Binding<Mode> {
        Binding(get: { stage.shown?.mode ?? .normal }, set: { m in stage.edit { $0.mode = m } })
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if stage.shown != nil {
                Segmented(title: "Placement", selection: mode, options: Mode.allCases, floating: true) { m in
                    HStack(spacing: 8) { ModeGlyph(mode: m); Text(m.label) }
                }
            }
            Spacer(minLength: 0)
            if let item = stage.item {
                preview(item)
            } else if let hint {
                Text(hint).foregroundStyle(Theme.ink2).lineLimit(1)
                    .padding(.horizontal, 10).frame(height: 28).background(Theme.panel, in: .rect(cornerRadius: 8))
            }
        }
        .padding(.horizontal, 14).padding(.top, 12)
        .animation(Motion.fade, value: stage.item)
    }

    private func preview(_ item: DiscoverItem) -> some View {
        let running = model.discover.progress[item.id], kept = model.discover.inLibrary(item)
        return HStack(spacing: 8) {
            Text("\(Text(item.name).fontWeight(.semibold))  \(Text("\(item.site), \(kept ? "in your library" : "not downloaded")").foregroundStyle(Theme.ink2))")
            Button("Never Show Again") { model.discover.hide(item) }.buttonStyle(FlatButton())
            Button { Task { if let w = await stage.keep(item), kept { stage.show(w); model.tab = .desk } } } label: {
                Text(running != nil ? "Downloading" : kept ? "Use on Desk" : "Keep").frame(minWidth: 72)
                    .overlay(alignment: .bottomLeading) {
                        if let running {
                            GeometryReader { g in Rectangle().fill(Accent(hue: stage.hue).fill).frame(width: (g.size.width + 24) * running, height: 4).offset(x: -12, y: g.size.height + 2) }
                        }
                    }
            }
            .buttonStyle(FlatButton(primary: true)).clipShape(.rect(cornerRadius: 7)).disabled(running != nil)
        }
        .lineLimit(1)
        .padding(4).padding(.leading, 8).background(Theme.panel, in: .rect(cornerRadius: 10))
    }

    private var hint: String? {
        guard let w = stage.shown else { return nil }
        switch model.tab {
        case .desk:
            if model.current == nil, w.source == .apple { return "This is your current macOS wallpaper" }
            if model.screens.count == 1 { return "Drag the image. Connect a display to spread it." }
            return switch w.mode {
            case .spread: "Drag the image. Drag a pill to set the gap."
            case .normal: "Select a display, then drag the image"
            case .perScreen: "Select a display, then drag its image"
            }
        case .rotations:
            let light = Appearance.isLight(at: hour), s = model.settings
            let on = activeRotation(settings: s, isDark: !light).flatMap { id in model.rotations.first { $0.id == id } }
            if s.paused { return "Paused, your desk keeps \(model.current?.name ?? "its wallpaper")" }
            guard let on else { return "\(light ? "Light" : "Dark") rotation is off, your desk keeps \(model.current?.name ?? "its wallpaper")" }
            return "\(light ? "Light" : "Dark") appearance: \(on.interval.phrase)"
        default: return nil
        }
    }
}

extension Interval {
    /// "new wallpaper every hour"
    var phrase: String {
        switch self {
        case .off: "the wallpaper stays"
        case .atLogin: "new wallpaper at login"
        default: "new wallpaper " + label.prefix(1).lowercased() + label.dropFirst()
        }
    }
}

/// The desks Widewall knows. It switches by itself; here you can look and edit.
struct SetupMenu: View {
    @Environment(AppModel.self) private var model
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.settings.setups) { s in
                let here = s.id == model.setup?.id
                HStack(spacing: 4) {
                    Button { if here { close(); model.stage.editDesk() } } label: {
                        HStack(spacing: 12) {
                            DeskGlyph(layout: Self.drawing(s), size: CGSize(width: 62, height: 28), line: 1.5)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.name).font(Theme.strong).lineLimit(1)
                                Text(subtitle(s)).font(Theme.body).foregroundStyle(Theme.ink2).lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(RowButton(picked: here, height: 50))
                    if here {
                        Button("Edit") { close(); model.stage.editDesk() }.buttonStyle(FlatButton())
                    } else {
                        Button { model.deleteSetup(s) } label: { Image(systemName: "trash") }.buttonStyle(FlatButton(padding: 8))
                            .help("Delete \(s.name)").accessibilityLabel("Delete \(s.name)")
                    }
                }
            }
            Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 6)
            Text("Widewall recognises your displays and switches by itself.")
                .foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 10).padding(.top, 2).padding(.bottom, 8)
        }
        .padding(6).frame(width: 336)
        .font(Theme.body).foregroundStyle(Theme.ink).background(Theme.panel)
    }

    private func subtitle(_ s: Setup) -> String {
        let n = "\(s.frames.count) \(s.frames.count == 1 ? "display" : "displays")"
        return model.library.first { $0.id == s.wallpaper }.map { "\(n), \($0.name)" } ?? n
    }

    /// A drawing of a setup whose displays are not here now.
    static func drawing(_ s: Setup) -> CanvasLayout {
        CanvasLayout(screens: s.frames.map { ScreenSpec(id: $0.key, name: "", px: $0.value.size, mm: $0.value.size, originX: $0.value.minX, isMain: false) }, setup: s)
    }
}

/// One line at the bottom, gone by itself. With Undo it stays a little longer.
struct ToastView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        ZStack {
            if let t = model.toast {
                HStack(spacing: 12) {
                    if t.isProblem { Image(systemName: "exclamationmark.triangle.fill").accessibilityLabel("Problem") }
                    Text(t.text).fontWeight(.medium).lineLimit(3)
                    if let undo = t.undo {
                        Button("Undo") { model.toast = nil; undo() }.buttonStyle(.plain).underline().fontWeight(.medium).keyboardShortcut("z")
                    }
                }
                .foregroundStyle(Theme.onInk)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Theme.ink, in: .rect(cornerRadius: 12))
                .shadow(color: .black.opacity(0.28), radius: 15, y: 10)
                .frame(maxWidth: 560)
                .transition(reduce ? .opacity : .offset(y: 10).combined(with: .opacity))
                .id(t.id)
                .task(id: t.id) {
                    AccessibilityNotification.Announcement(t.text).post()
                    try? await Task.sleep(for: .seconds(t.isProblem ? 7 : t.undo == nil ? 2.6 : 5))
                    if !Task.isCancelled, model.toast?.id == t.id { model.toast = nil }
                }
            }
        }
        .animation(Motion.move(reduce: reduce), value: model.toast?.id)
    }
}

/// Pictures or videos from Finder, by hand.
@MainActor
func chooseImages(for model: AppModel) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    panel.allowedContentTypes = [.image, .mpeg4Movie, .quickTimeMovie]
    panel.prompt = "Add"
    guard panel.runModal() == .OK else { return }
    let urls = panel.urls
    Task { await model.add(urls) }
}
