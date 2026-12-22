import ServiceManagement
import SwiftUI
import WidewallCore

/// The first start: put the desk right, switch on the light, and give it a name.
/// Only people who never used Widewall (or SpreadPaper) see this.
struct FirstRun: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accent) private var accent
    @State private var step = 1
    @State private var busy = false
    @State private var atLogin = true

    private let names = ["Build", "Light", "Remember"]

    var body: some View {
        VStack(spacing: 0) {
            StageView(room: 190, gaps: step == 1)
                .overlay(alignment: .top) {
                    VStack(spacing: 8) {
                        Text(title).font(Theme.display(46)).tracking(-1.4)
                        Text(text).font(.system(size: 16)).foregroundStyle(Theme.ink2).multilineTextAlignment(.center).lineSpacing(3).frame(maxWidth: 420)
                    }
                    .padding(.top, 34).allowsHitTesting(false).id(step).transition(.opacity)
                }
                // There is no header here: the wall itself moves the window.
                .overlay(alignment: .top) { Color.clear.frame(height: 30).contentShape(.rect).gesture(WindowDragGesture()) }
            VStack(spacing: 0) {
                Group {
                    switch step {
                    case 1: SetupTools()
                    case 2: picks
                    default: remember
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 200, alignment: .top).padding(.horizontal, 40).padding(.top, 18)
                footer
            }
            .background(Theme.panel)
        }
        .animation(Motion.fade, value: step)
        .onAppear { model.stage.editDesk() }
    }

    private var title: String {
        switch step {
        case 1: "Build your desk"
        case 2: "Switch on the light"
        default: "\(model.setup?.name ?? "Your desk") is saved"
        }
    }

    private var text: String {
        let n = model.screens.count
        switch step {
        case 1: return n == 1 ? "This is your display, at its real size. Connect another one and it shows up here."
            : "Widewall found your \(n) displays. Put them where they really stand, or let one photo do it."
        case 2: return "This is your own desk, to scale. Pick a wallpaper and see it \(n == 1 ? "in place before you set it" : "run across every display")."
        default: return "\(n) \(n == 1 ? "display" : "displays"), \(model.stage.wallpaper?.name ?? "your wallpaper") across \(n == 1 ? "it" : "all of them")."
        }
    }

    private var footer: some View {
        ZStack {
            HStack(spacing: 26) {
                ForEach(1...3, id: \.self) { i in
                    HStack(spacing: 8) {
                        Text("\(i)").font(.system(size: 12, weight: .semibold)).foregroundStyle(i == step ? accent.text : Theme.ink)
                            .frame(width: 22, height: 22).background(i == step ? accent.fill : Theme.fill2, in: .circle)
                        Text(names[i - 1]).fontWeight(.semibold).foregroundStyle(i == step ? Theme.ink : Theme.ink2)
                    }
                }
            }
            .accessibilityElement().accessibilityLabel("Step \(step) of 3, \(names[step - 1])")
            HStack {
                if step > 1 { Button("Back") { if step == 2 { model.stage.editDesk() }; step -= 1 }.buttonStyle(BigButton()) }
                Spacer()
                Button(step == 1 ? "Continue" : step == 2 ? "Use This One" : "Open Widewall") { forward() }.buttonStyle(BigButton(primary: true))
                    .keyboardShortcut(.defaultAction).disabled(busy || step == 2 && model.stage.shown == nil)
            }
        }
        .padding(.horizontal, 40).frame(height: 76)
    }

    private func forward() {
        switch step {
        case 1:
            model.stage.stopEditing(save: true); model.toast = nil
            step = 2
            if model.stage.wallpaper == nil || model.current == nil, let first = starters.first { look(first) }
        case 2:
            busy = true
            Task { await model.stage.set(); model.toast = nil; busy = false; if model.current != nil { step = 3 } }
        default:
            if !model.isSandbox {
                UserDefaults.standard.set(true, forKey: "didFinishOnboarding")
                model.openAtLogin(atLogin)
            }
            withAnimation(Motion.fade) { model.needsOnboarding = false }
        }
    }

    // MARK: 2. Light

    private enum Starter: Identifiable, Equatable {
        case mine(Wallpaper), web(DiscoverItem)
        var id: String { switch self { case .mine(let w): w.id.uuidString; case .web(let i): i.id } }
    }

    /// Your own pictures first, the wide ones in front. With none: Apple's on this Mac, then what others like best. Five fit in the smallest window.
    private var starters: [Starter] {
        func wide(_ w: Wallpaper) -> CGFloat { w.primaryFile.flatMap { model.sizes[$0] }.map { $0.width / max($0.height, 1) } ?? 0 }
        let mine = model.library.filter { !$0.never }.sorted { wide($0) > wide($1) }, apple = model.appleItems.compactMap(Wallpaper.apple)
        return Array((mine.map(Starter.mine) + model.discover.items.map(Starter.web) + apple.map(Starter.mine)).prefix(5))
    }

    private func look(_ s: Starter) {
        switch s {
        case .mine(let w):
            // One picture across the whole desk: that is what you came for.
            var w = w
            if model.screens.count > 1, w.files["*"] != nil { w.mode = .spread }
            model.stage.show(w)
        case .web(let i): model.stage.preview(i); model.stage.edit { if model.screens.count > 1 { $0.mode = .spread } }
        }
    }

    private var picks: some View {
        VStack(spacing: 18) {
            Text("Wallpapers to start with").font(Theme.strong)
            HStack(alignment: .top, spacing: 14) {
                ForEach(starters) { s in
                    let picked = switch s { case .mine(let w): model.stage.item == nil && model.stage.shown?.id == w.id; case .web(let i): model.stage.item == i }
                    VStack(alignment: .leading, spacing: 10) {
                        switch s {
                        case .mine(let w):
                            PictureTile(path: w.primaryFile, key: w.key, width: 170, height: 92, picked: picked, label: w.name) { EmptyView() }
                            Text(w.name).fontWeight(.medium).lineLimit(1)
                        case .web(let i):
                            PictureTile(remote: i.thumb, width: 170, height: 92, picked: picked, label: i.name) { EmptyView() }
                            Text(i.site).fontWeight(.medium).lineLimit(1)
                        }
                    }
                    .frame(width: 170)
                    .onTapGesture { look(s) }
                }
                Button { chooseImages(for: model) } label: { Text("Add Images…").frame(width: 96) }.buttonStyle(FlatButton(height: 92))
            }
        }
        .task {
            // Nothing of your own yet: the most loved wide wallpapers from the web.
            if model.library.isEmpty { await model.discover.reload() }
            if model.stage.shown == nil, let first = starters.first { look(first) }
        }
    }

    // MARK: 3. Remember

    private var remember: some View {
        HStack(alignment: .top, spacing: 44) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Name this setup").font(Theme.strong)
                TextField("Name", text: Binding(get: { model.setup?.name ?? "" }, set: { n in if let id = model.setup?.id { model.changeSetup(id) { $0.name = n } } }))
                    .textFieldStyle(.plain).font(.system(size: 17, weight: .semibold)).padding(.horizontal, 14).frame(height: 44)
                    .background(Theme.fill, in: .rect(cornerRadius: 10)).accessibilityLabel("Name of this setup")
                Text("Unplug, go somewhere else, come back. Widewall recognises these displays and puts the same wallpaper back.")
                    .foregroundStyle(Theme.ink2).frame(maxWidth: 460, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("Keep it running").font(Theme.strong)
                Toggle(isOn: $atLogin) { Text("Open at login").font(Theme.strong) }.toggleStyle(InkSwitch()).padding(.horizontal, 14).frame(height: 44).background(Theme.fill, in: .rect(cornerRadius: 10))
                Text("Widewall lives in your menu bar. Rotations only run while it is open.").foregroundStyle(Theme.ink2)
            }
        }
        .frame(maxWidth: 1100)
    }
}

private struct BigButton: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 15, weight: .medium)).padding(.horizontal, 20).frame(height: 40)
            .foregroundStyle(primary ? Theme.onInk : Theme.ink).background(primary ? Theme.ink : Theme.fill2, in: .rect(cornerRadius: 9))
            .scaleEffect(configuration.isPressed ? 0.97 : 1).animation(Motion.fade, value: configuration.isPressed)
    }
}
