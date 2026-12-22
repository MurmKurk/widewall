import SwiftUI
import WidewallCore

/// Under the stage on Desk: another wallpaper, its place, and whether every display gets enough pixels.
struct DeskPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .top, spacing: 40) {
            Strip().frame(minWidth: 280, maxWidth: .infinity, alignment: .topLeading)
            Position().frame(minWidth: 230, maxWidth: 316, alignment: .topLeading)
            Sharp().frame(minWidth: 290, maxWidth: 398, alignment: .topLeading)
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 22)
        .frame(minHeight: 252, alignment: .top)
        .background(Theme.panel)
    }
}

private struct Strip: View {
    @Environment(AppModel.self) private var model

    /// What is on the display (or desk) now first, then favorites, then the newest.
    private func cards(_ now: Wallpaper?) -> [Wallpaper] {
        let lib = model.library.filter { !$0.never }, first = now.map { [$0] } ?? []
        var seen = Set(first.map(\.id))
        let rest = (lib.filter(\.favorite) + lib.sorted { $0.key.mtime > $1.key.mtime }).filter { seen.insert($0.id).inserted }
        return Array((first + rest).prefix(12))
    }

    private var per: Bool { model.stage.shown?.mode == .perScreen }

    /// The picture a card stands for: in Per Display the one for that display.
    private func file(_ w: Wallpaper) -> String? {
        per ? model.stage.active.flatMap { w.file(for: $0, in: model.screens) } : w.primaryFile
    }

    /// The wallpaper in the library that is on the display (or desk) now.
    private var now: Wallpaper? {
        let lib = model.library.filter { !$0.never }, onDesk = model.stage.wallpaper?.id
        guard per, let path = model.stage.shown.flatMap(file) else { return lib.first { $0.id == onDesk } }
        return lib.first { $0.files["*"] == path } ?? lib.first { $0.id == onDesk } ?? lib.first { file($0) == path }
    }

    var body: some View {
        let now = now
        VStack(alignment: .leading, spacing: 14) {
            Text(per ? "Wallpaper on \(model.stage.active?.name ?? "this display")" : "Wallpapers").font(Theme.strong)
            // Two rows of what fits, and the door to the rest.
            GeometryReader { geo in
                Flow(spacing: 8, line: 8) {
                    ForEach(fitting(geo.size.width, cards(now))) { w in card(w, picked: w.id == now?.id) }
                    Button { model.tab = .library } label: {
                        VStack(spacing: 2) {
                            Text(model.library.count == 1 ? "1 wallpaper" : "\(model.library.filter { !$0.never }.count) wallpapers").fontWeight(.semibold)
                            Text("Open Library").fontWeight(.regular).foregroundStyle(Theme.ink2)
                        }
                        .frame(width: 111)
                    }
                    .buttonStyle(FlatButton(height: 76))
                }
            }
            .frame(height: 160)
        }
    }

    private func width(_ w: Wallpaper) -> CGFloat { PictureTile<EmptyView>.width(file(w).flatMap { model.sizes[$0] }, height: 76) }

    /// As many cards as fit on two rows together with the last tile.
    private func fitting(_ width: CGFloat, _ cards: [Wallpaper]) -> [Wallpaper] {
        var out: [Wallpaper] = [], row = 0, x: CGFloat = 0
        for w in cards {
            let d = self.width(w)
            var r = row, at = x
            if at > 0, at + d > width { r += 1; at = 0 }
            // The last tile (135) must still fit after it.
            if r > 1 || (r == 1 && at + d + 8 + 135 > width) { continue }
            out.append(w); row = r; x = at + d + 8
        }
        return out
    }

    private func card(_ w: Wallpaper, picked: Bool) -> some View {
        let path = file(w)
        return PictureTile(path: path, key: w.key.path == path ? w.key : nil, width: width(w), height: 76, picked: picked, label: w.name) {
            Heart(on: w.favorite) { model.setFavorite(w, !w.favorite) }.padding(4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .onTapGesture { model.stage.pick(w) }
        .accessibilityAction { model.stage.pick(w) }
        .contextMenu { WallpaperMenu(w: w) }
    }
}

private struct Position: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var stage = model.stage
        let name = stage.active?.name ?? ""
        VStack(alignment: .leading, spacing: 10) {
            Text("Position").font(Theme.strong).padding(.bottom, 2)
            HStack {
                Text(stage.shown?.mode == .spread || model.screens.count == 1 ? "Zoom" : "Zoom, \(name)").lineLimit(1)
                Spacer()
                Text("\(Int((stage.zoom * 100).rounded()))%").monospacedDigit()
            }
            ThinSlider(title: "Zoom", value: $stage.zoom, range: 1...3) { on in stage.dragging = on; if !on { stage.keepEdits() } }
            if let setup = stage.trial ?? model.setup {
                ForEach(setup.seams.prefix(3)) { seam in
                    HStack {
                        Text("\(seam.stacked ? "Gap under" : "Gap left of") \(ScreenSpec.screenName(ofID: seam.b))").lineLimit(1)
                        Spacer(minLength: 10)
                        NumberBox(title: "Gap", value: seam.gap) { mm in stage.change { $0.setGap(seam, to: mm) } }
                    }
                }
            }
            Button("Center and Fit") { stage.center() }.buttonStyle(FlatButton())
        }
        .disabled(stage.shown == nil)
    }
}

private struct Sharp: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let stage = model.stage, report = stage.report
        let path = report.min { $0.factor < $1.factor }?.source
        let advice = sharpAdvice(stage.shown?.mode == .perScreen ? report.filter { $0.screenID == stage.active?.id } : report,
                                 zoom: stage.zoom, imageWidth: path.flatMap { stage.sizes[$0]?.width } ?? 0)
        VStack(alignment: .leading, spacing: 11) {
            Text("Sharpness").font(Theme.strong).padding(.bottom, 1)
            ForEach(report, id: \.screenID) { s in
                HStack(spacing: 12) {
                    Text(s.screenName).lineLimit(1).frame(width: 104, alignment: .leading)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2).fill(Theme.fill2).frame(height: 8)
                            RoundedRectangle(cornerRadius: 2).fill(Theme.level(s.level)).frame(width: g.size.width * min(1, 1 / s.factor), height: 8)
                            // From here on you see no difference any more.
                            Rectangle().fill(Theme.ink).frame(width: 2, height: 14).offset(x: g.size.width * sharpFrom)
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(height: 8)
                    Text(s.level.word).fontWeight(.semibold).foregroundStyle(Theme.level(s.level)).frame(width: 62, alignment: .trailing)
                }
                .frame(height: 18)
                .accessibilityElement(children: .ignore).accessibilityLabel(s.screenName).accessibilityValue(s.level.word)
            }
            .animation(Motion.fade, value: report)
            Group {
                switch advice {
                case .fine: if !report.isEmpty { text("This image has enough pixels for every display.") }
                case .zoomOut(let names, let z):
                    text("Too much zoom for \(list(names)). At \(Int((z * 100).rounded()))% it is sharp again.")
                    Button("Zoom Out to \(Int((z * 100).rounded()))%") { stage.zoom(to: z, on: stage.active?.id, keep: true) }.buttonStyle(FlatButton())
                case .larger(let names, let width):
                    text("\(list(names)) \(names.count == 1 ? "stays" : "stay") \(report.contains { $0.level == .blurry } ? "blurry" : "soft"). An image of \(Int(width).formatted(.number.grouping(.never))) px wide or more fixes that.")
                    Button("Find a Larger Image") { model.tab = .discover }.buttonStyle(FlatButton())
                }
            }
        }
    }

    private func text(_ s: String) -> some View { Text(s).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 2) }
    private func list(_ names: [String]) -> String { names.count < 2 ? names.first ?? "" : names.dropLast().joined(separator: ", ") + " and " + names.last! }
}

/// What you can do with a wallpaper anywhere: right-click.
struct WallpaperMenu: View {
    @Environment(AppModel.self) private var model
    var w: Wallpaper

    var body: some View {
        if w.never {
            Button("Restore") { model.restore(w) }
        } else {
            Button("Set Wallpaper") { model.set(w) }
            Button("Use on Desk") { model.stage.show(w); model.tab = .desk }
            if model.screens.count > 1 {
                Menu("Only on") {
                    ForEach(model.screens, id: \.id) { s in Button(s.name) { onlyOn(s) } }
                }
            }
            Divider()
            Button(w.favorite ? "Remove from Favorites" : "Add to Favorites") { model.setFavorite(w, !w.favorite) }
            ForEach([false, true], id: \.self) { dark in
                if let r = model.rotation(dark: dark), r.folder == nil {
                    Button("\(r.items.contains(w.id) ? "Remove from" : "Add to") \(dark ? "Dark" : "Light") Rotation") { model.toggle(w, in: r.id) }
                }
            }
            Divider()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(w.files.values.map { URL(fileURLWithPath: $0) }) }
            Button("Never Show Again") { model.setNever(w) }
        }
    }

    private func onlyOn(_ s: ScreenSpec) {
        model.stage.leave()
        model.stage.edit(keep: false) { $0.mode = .perScreen }
        model.stage.selected = s.id
        model.stage.pick(w)
        model.tab = .desk
    }
}
