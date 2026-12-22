import SwiftUI
import WidewallCore

/// In the band under the desk on Rotations: the hours, and the time you are looking at.
struct HourMarks: View {
    @Environment(\.accent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Binding var hour: Int
    static let pad: CGFloat = 40

    var body: some View {
        GeometryReader { geo in
            let w = (geo.size.width - 2 * Self.pad) / 24
            ZStack(alignment: .topLeading) {
                ForEach(Array(stride(from: 0, to: 24, by: 3)), id: \.self) { h in
                    Text(String(format: "%02d", h)).font(Theme.strong).monospacedDigit()
                        .position(x: Self.pad + (CGFloat(h) + 0.5) * w, y: 26)
                }
                .accessibilityHidden(true)
                Text(String(format: "%02d:00", hour)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(accent.text).padding(.horizontal, 12).frame(height: 28).background(accent.fill, in: .capsule)
                    .shadow(color: .black.opacity(0.2), radius: 5, y: 3)
                    .position(x: Self.pad + (CGFloat(hour) + 0.5) * w, y: 26)
                    .animation(reduce ? nil : Motion.curve(0.25), value: hour)
                    .focusable().focusEffectDisabled()
                    .onKeyPress(.leftArrow) { hour = (hour + 23) % 24; return .handled }
                    .onKeyPress(.rightArrow) { hour = (hour + 1) % 24; return .handled }
                    .accessibilityElement().accessibilityLabel("Time of day").accessibilityValue(String(format: "%02d:00", hour))
                    .accessibilityAdjustableAction { hour = (hour + ($0 == .increment ? 1 : 23)) % 24 }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in hour = min(23, max(0, Int((v.location.x - Self.pad) / w))) })
        }
        .frame(height: StageGeometry.band)
    }
}

/// Under the stage on Rotations: what your desk really shows at every hour, and the two rotations that decide it.
struct RotationsPane: View {
    @Environment(AppModel.self) private var model
    @Binding var hour: Int
    @Binding var plan: [Wallpaper?]

    /// Everything the day depends on.
    private struct Cause: Equatable {
        var light: UUID?, dark: UUID?, paused: Bool, current: UUID?, count: Int
        var rotations: [Rotation]
    }

    private var cause: Cause {
        // The draw itself (bag, cursor) changes when the plan is made; that is no reason to make it again.
        let bare = model.rotations.map { r in var r = r; r.bag = ShuffleBag(); r.cursor = 0; return r }
        return Cause(light: model.settings.lightRotation, dark: model.settings.darkRotation, paused: model.settings.paused,
                     current: model.current?.id, count: model.library.count, rotations: bare)
    }

    var body: some View {
        VStack(spacing: 0) {
            strip.padding(.horizontal, HourMarks.pad)
            HStack(alignment: .top, spacing: 48) {
                RotationSection(dark: false)
                RotationSection(dark: true)
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 20)
        }
        .background(Theme.panel)
        .task(id: cause) { plan = model.engine.plan(); look() }
        .onChange(of: hour) { look() }
    }

    private func look() {
        guard plan.indices.contains(hour), let w = plan[hour] else { return }
        if w.id == model.stage.wallpaper?.id { model.stage.leave() } else { model.stage.show(w, visiting: true) }
    }

    private var strip: some View {
        HStack(spacing: 1) {
            ForEach(0..<24, id: \.self) { h in
                let w = plan.indices.contains(h) ? plan[h] : nil
                Button { hour = h } label: {
                    TileImage(path: w?.primaryFile, key: w?.key).opacity(h == hour ? 1 : 0.62).id(w?.id).frame(maxWidth: .infinity).frame(height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(String(format: "%02d:00", h)), \(w?.name ?? "nothing")")
            }
        }
        .frame(height: 46)
    }
}

/// One of the two rotations: by light or dark appearance.
private struct RotationSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accent) private var accent
    var dark: Bool
    @State private var renaming = false
    @State private var name = ""

    private var title: String { dark ? "Dark" : "Light" }
    private var rotation: Rotation? { model.rotation(dark: dark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) { controls(titled: true); controls(titled: false) }.frame(height: 30)
            if let r = rotation { tiles(r) } else { off }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .alert("Rename Rotation", isPresented: $renaming) {
            TextField("Name", text: $name)
            Button("Rename") { change { $0.name = name.isEmpty ? $0.name : name } }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// In a narrow window the sun or moon says it alone, and a long name gives way.
    private func controls(titled: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: dark ? "moon.fill" : "sun.max.fill").font(.system(size: 13, weight: .bold))
            if titled { Text(title).font(Theme.strong) }
            Toggle("\(title) rotation", isOn: Binding(get: { rotation != nil }, set: { turn($0) })).toggleStyle(InkSwitch(bare: true)).padding(.leading, 4)
            Spacer(minLength: 0)
            if let r = rotation { nameMenu(r); every(r); order(r) }
        }
    }

    private var off: some View {
        let other = model.rotation(dark: !dark)
        return Text(other == nil ? "Off. Your desk keeps its wallpaper." : "Off. The \(dark ? "light" : "dark") rotation runs day and night.")
            .foregroundStyle(Theme.ink2).frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
    }

    // MARK: Which rotation

    private var lastKey: String { "lastRotation\(title)" }

    private func turn(_ on: Bool) {
        if !on { UserDefaults.standard.set(rotation?.id.uuidString, forKey: lastKey); model.setRotation(nil, dark: dark); return }
        let last = UserDefaults.standard.string(forKey: lastKey).flatMap(UUID.init), other = model.rotation(dark: !dark)?.id
        let r = model.rotations.first { $0.id == last } ?? model.rotations.first { $0.name == title } ?? model.rotations.first { $0.id != other }
        if let r { model.setRotation(r.id, dark: dark) } else { create() }
    }

    private func create(folder: URL? = nil) {
        // A new one starts with your favorites, so there is something to see at once.
        let r = Rotation(name: folder?.lastPathComponent ?? (model.rotations.contains { $0.name == title } ? "\(title) \(model.rotations.count + 1)" : title),
                         items: folder == nil ? model.library.filter { $0.favorite && !$0.never }.map(\.id) : [], folder: folder?.path, interval: folder == nil ? .h1 : .daily0700, order: .shuffle)
        model.rotations.append(r)
        model.saveRotations()
        model.setRotation(r.id, dark: dark)
    }

    private func change(_ edit: (inout Rotation) -> Void) {
        guard let i = model.rotations.firstIndex(where: { $0.id == rotation?.id }) else { return }
        edit(&model.rotations[i])
        model.rotationsChanged()
    }

    private func nameMenu(_ r: Rotation) -> some View {
        Menu {
            Picker("Rotation", selection: Binding(get: { r.id }, set: { model.setRotation($0, dark: dark) })) {
                ForEach(model.rotations) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.inline).labelsHidden()
            Divider()
            Button("New Rotation") { create() }
            Menu("Follow a Folder") { ForEach(model.folders, id: \.path) { f in Button(f.lastPathComponent) { create(folder: f) } } }
            Divider()
            Button("Rename…") { name = r.name; renaming = true }
            Button("Delete “\(r.name)”") { delete(r) }
        } label: {
            HStack(spacing: 6) { Text(r.name); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)) }
        }
        .menuStyle(.button).buttonStyle(FlatButton(height: 30)).menuIndicator(.hidden)
        .help("Choose another rotation").accessibilityLabel("\(title) rotation: \(r.name)")
    }

    private func delete(_ r: Rotation) {
        let before = model.settings, at = model.rotations.firstIndex(of: r) ?? 0
        if before.lightRotation == r.id { model.settings.lightRotation = nil }
        if before.darkRotation == r.id { model.settings.darkRotation = nil }
        model.rotations.removeAll { $0.id == r.id }
        model.rotationsChanged()
        model.say("\(r.name) deleted") {
            model.rotations.insert(r, at: min(at, model.rotations.count))
            model.settings.lightRotation = before.lightRotation; model.settings.darkRotation = before.darkRotation
            model.rotationsChanged()
        }
    }

    // MARK: How often, in what order

    private func every(_ r: Rotation) -> some View {
        Menu {
            Picker("Change", selection: Binding(get: { r.interval }, set: { v in change { $0.interval = v } })) {
                ForEach(Interval.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 6) { Text(r.interval.label); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)) }
        }
        .menuStyle(.button).buttonStyle(FlatButton(height: 30)).menuIndicator(.hidden).fixedSize()
        .help("How often the wallpaper changes").accessibilityLabel("Changes \(r.interval.label)")
    }

    private func order(_ r: Rotation) -> some View {
        Segmented(title: "\(title) order", selection: Binding(get: { r.order }, set: { v in change { $0.order = v } }), options: [Order.shuffle, .sequential]) {
            Text($0 == .shuffle ? "Shuffle" : "In order")
        }
    }

    // MARK: What is in it

    private func tiles(_ r: Rotation) -> some View {
        let byID = Dictionary(model.library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let members = r.folder == nil ? r.items.compactMap { byID[$0] }.filter { !$0.never } : inFolder(r)
        let extra = r.folder == nil ? model.library.filter { $0.favorite && !$0.never && !r.items.contains($0.id) }.prefix(6) : []
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
                ForEach(Array(members.enumerated()), id: \.element.id) { i, w in tile(w, r, index: i, count: members.count) }
                ForEach(extra) { w in tile(w, r, index: nil, count: members.count) }
                Button {
                    if let f = r.folder { NSWorkspace.shared.open(URL(fileURLWithPath: f)) } else { model.tab = .library }
                } label: { Text(r.folder == nil ? "Add from\nLibrary" : "Open\nFolder").multilineTextAlignment(.center).lineLimit(2).frame(width: 84) }
                    .buttonStyle(FlatButton(height: 64))
            }
            .padding(4)
        }
        .scrollIndicators(.never).frame(height: 72).padding(-4)
    }

    private func inFolder(_ r: Rotation) -> [Wallpaper] {
        guard let f = r.folder else { return [] }
        let prefix = f.hasSuffix("/") ? f : f + "/"
        return model.library.filter { w in !w.never && w.files.values.contains { $0.hasPrefix(prefix) } }
    }

    private func tile(_ w: Wallpaper, _ r: Rotation, index: Int?, count: Int) -> some View {
        let on = index != nil, fixed = r.folder != nil
        return PictureTile(path: w.primaryFile, key: w.key, width: 108, height: 64, dimmed: !on, label: "\(w.name)\(on ? ", in this rotation" : "")") {
            ZStack {
                Group {
                    if !on { Image(systemName: "plus") } else if r.order == .sequential, let index { Text("\(index + 1)") } else { Image(systemName: "checkmark") }
                }
                .font(.system(size: 12, weight: .bold)).monospacedDigit()
                .foregroundStyle(on ? accent.text : Theme.ink)
                .padding(.horizontal, 5).frame(minWidth: 22, minHeight: 22).background(on ? accent.fill : Theme.panel, in: .rect(cornerRadius: 4))
                .padding(5).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if let index, r.order == .sequential, !fixed {
                    HStack {
                        if index > 0 { arrow("chevron.left", "Earlier") { move(w, by: -1) } }
                        Spacer()
                        if index < count - 1 { arrow("chevron.right", "Later") { move(w, by: 1) } }
                    }
                    .padding(4).frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .onTapGesture { if !fixed { model.toggle(w, in: r.id) } }
        .accessibilityAction { if !fixed { model.toggle(w, in: r.id) } }
        .help(fixed ? w.name : on ? "Remove \(w.name)" : "Add \(w.name)")
        .contextMenu { WallpaperMenu(w: w) }
    }

    private func arrow(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 24, height: 24).background(.black.opacity(0.62), in: .rect(cornerRadius: 5))
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func move(_ w: Wallpaper, by d: Int) {
        change { r in
            guard let i = r.items.firstIndex(of: w.id), r.items.indices.contains(i + d) else { return }
            r.items.swapAt(i, i + d)
        }
    }
}
