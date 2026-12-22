import ImageIO
import SwiftUI
import WidewallCore

/// The panel under the icon in the menu bar: here you use Widewall every day.
struct MenuPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let now = model.current, keys = model.settings.hotkeys
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                MiniDesk(layout: model.layout, shown: model.shown, size: CGSize(width: 272, height: 88)).padding(.bottom, 8)
                Text(now?.name ?? "Nothing set yet").font(Theme.strong).lineLimit(1)
                Text(subtitle).foregroundStyle(Theme.ink2).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.top, 8)
            if let now {
                Segmented(title: "Placement", selection: Binding(get: { now.mode }, set: { model.setMode($0) }), options: Mode.allCases, fills: true) { Text($0.label) }
                    .padding(8)
            }
            OtherAppsNotice().padding(.horizontal, 10).padding(.bottom, 6)
            line
            row("Next Wallpaper", keys["next"]) { model.engine.next() }.disabled(model.library.isEmpty)
            row("Previous Wallpaper", keys["previous"]) { model.engine.previous() }.disabled(model.history.items.count < 2)
            row(now?.favorite == true ? "Remove from Favorites" : "Add to Favorites", keys["favorite"]) { model.toggleFavorite() }.disabled(now == nil)
            row("Never Show Again", keys["never"]) { model.never() }.disabled(now == nil)
            line
            if let r = model.engine.active, r.interval != .off {
                row(model.settings.paused ? "Resume “\(r.name)”" : "Pause “\(r.name)”", next) { model.engine.pause(!model.settings.paused) }
            }
            if model.settings.screensaver.enabled { row("Start Screen Saver", keys["saver"]) { SaverInstaller.startNow() } }
            if model.settings.screensaver.enabled || model.engine.active != nil { line }
            row("Open Widewall…", keys["open"]) { open() }
            if let s = model.setup { row("Edit \(s.name)…") { open(); model.stage.editDesk() } }
            row("Settings…", "⌘,") { NSApp.activate(); openSettings() }.keyboardShortcut(",")
            row("Quit Widewall", "⌘Q") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
        .padding(6).frame(width: 304)
        .font(Theme.body).foregroundStyle(Theme.ink)
        .background(Theme.panel.opacity(0.94))
        .environment(\.accent, Accent(hue: model.stage.hue))
    }

    /// "Home desk, spread across 2 displays"
    private var subtitle: String {
        guard let now = model.current else { return "Open Widewall to pick one" }
        let n = model.screens.count, displays = "\(n) \(n == 1 ? "display" : "displays")", desk = model.setup?.name ?? "This desk"
        if let e = model.lastError { return e }
        return switch now.mode {
        case .spread where n > 1: "\(desk), spread across \(displays)"
        case .perScreen where n > 1: "\(desk), Per Display on \(displays)"
        default: "\(desk), on \(displays)"
        }
    }

    /// When the rotation changes the wallpaper: "at 07:00", and the day when that is not today.
    private var next: String? {
        guard !model.settings.paused, let d = model.engine.nextDate else { return nil }
        return "next " + (Calendar.current.isDateInToday(d) ? "" : Calendar.current.isDateInTomorrow(d) ? "tomorrow " : "") + d.formatted(date: .omitted, time: .shortened)
    }

    private var line: some View { Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 5) }

    private func row(_ title: String, _ trailing: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack { Text(title).lineLimit(1); Spacer(minLength: 12); Text(trailing ?? "").opacity(0.7).monospacedDigit() }
        }
        .buttonStyle(RowButton(height: 26, hoverInk: true))
    }

    private func open() { NSApp.activate(); openWindow(id: "main") }
}

/// The desk in small, with what really stands on every display.
struct MiniDesk: View {
    var layout: CanvasLayout
    var shown: [String: URL]
    var size: CGSize
    /// Drawn as displays: a black edge around every picture.
    var edge: CGFloat = 0

    var body: some View {
        let k = min(size.width / max(layout.size.width, 1), size.height / max(layout.size.height, 1))
        ZStack(alignment: .topLeading) {
            ForEach(layout.screens, id: \.id) { s in
                let r = layout.rects[s.id] ?? .zero
                Thumb(url: shown[s.id], maxPixel: Int(max(r.width, r.height) * k * 2.5))
                    .frame(width: r.width * k, height: r.height * k).clipShape(.rect(cornerRadius: 2))
                    .background { RoundedRectangle(cornerRadius: 2 + edge).fill(Color(white: 0.035)).padding(-edge) }
                    .offset(x: r.minX * k, y: r.minY * k)
            }
        }
        .frame(width: layout.size.width * k, height: layout.size.height * k, alignment: .topLeading)
        .frame(width: size.width, height: size.height, alignment: .bottom)
        .accessibilityElement().accessibilityLabel("Your desk")
    }
}

/// A small version of a file on disk. A new one fades in over the old one.
struct Thumb: View {
    var url: URL?
    var maxPixel: Int
    @State private var image: CGImage?

    var body: some View {
        Color(white: 0.07).overlay {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFill().id(url).transition(.opacity) }
        }
        .clipped()
        .task(id: url) {
            guard let url else { return }
            let max = maxPixel
            let small = await Task.detached(priority: .userInitiated) { ThumbStore.decode(url, maxPixel: max) }.value
            if !Task.isCancelled { withAnimation(Motion.fade) { image = small } }
        }
    }
}
