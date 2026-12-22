import SwiftUI
import WidewallCore

/// Under the stage on Discover: search, and see every result on your own desk before you download it.
struct DiscoverPane: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Bindable var store: DiscoverStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                SearchBox(prompt: "Search wallpapers, like fog or desert", text: $store.query, height: 32).frame(minWidth: 160, maxWidth: 420)
                Segmented(title: "Sources", selection: $store.source, options: DiscoverSource.allCases) { Text($0.label) }
                Group {
                    toggle("Sharp on every display", $store.sharp)
                    if model.screens.count > 1 { toggle("Wide enough to spread", $store.wide) }
                }
                // 512 Pixels does not say how large its pictures are.
                .disabled(store.source == .pixels)
                Menu {
                    Picker("Sort by", selection: $store.sort) { ForEach(DiscoverSort.allCases) { Text($0.label).tag($0) } }.pickerStyle(.inline)
                    Toggle("Anime", isOn: $store.anime)
                } label: { Image(systemName: "line.3.horizontal.decrease") }
                    .menuStyle(.button).buttonStyle(FlatButton(height: 30, padding: 9)).menuIndicator(.hidden).fixedSize()
                    .disabled(store.source == .pixels).help("Sort and more").accessibilityLabel("Sort and more")
                if let n = store.total, !store.offline {
                    Text(n == 1 ? "1 wallpaper" : "\(n.formatted()) wallpapers").foregroundStyle(Theme.ink2).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            results
        }
        .padding(.horizontal, 20).padding(.top, 16)
        .frame(height: 332, alignment: .top)
        .background(Theme.panel)
        .task(id: store.filters) {
            // The results are still there when you come back to this tab.
            if store.loaded == store.filters { return }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { await store.reload() }
        }
    }

    private func toggle(_ title: String, _ on: Binding<Bool>) -> some View {
        Button(title) { on.wrappedValue.toggle() }.buttonStyle(FlatButton(picked: on.wrappedValue, height: 30)).fixedSize()
            .accessibilityAddTraits(on.wrappedValue ? .isSelected : [])
    }

    @ViewBuilder
    private var results: some View {
        if store.offline {
            Empty(symbol: "wifi.slash", title: "You’re offline", text: "Searching needs the internet. Everything in your library still works.") {
                Button("Open Library") { model.tab = .library }.buttonStyle(FlatButton())
            }
        } else if store.items.isEmpty, !store.loading, store.loaded != nil || store.problem != nil {
            Text(store.problem ?? "Nothing matches. Try one broader word, like “mountain”, or turn off a filter.")
                .foregroundStyle(Theme.ink2).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { geo in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(rows(store.items, width: geo.size.width - 8, spacing: 12) { PictureTile<EmptyView>.width($0.pixelSize, height: 88) }, id: \.first?.id) { row in
                            HStack(alignment: .top, spacing: 12) {
                                ForEach(row) { item in
                                    tile(item).task { if item.id == store.items.last?.id { await store.loadMore() } }
                                }
                            }
                        }
                        if store.items.isEmpty { placeholders(geo.size.width) }
                    }
                    .padding(4).padding(.bottom, 20)
                }
                .scrollIndicators(.automatic)
            }
            .padding(.horizontal, -4)
        }
    }

    private func placeholders(_ width: CGFloat) -> some View {
        HStack(spacing: 12) { ForEach(0..<max(1, Int(width / 220)), id: \.self) { _ in RoundedRectangle(cornerRadius: 6).fill(Theme.fill).frame(width: 208, height: 88) } }
            .accessibilityLabel("Searching")
    }

    private func tile(_ item: DiscoverItem) -> some View {
        let width = PictureTile<EmptyView>.width(item.pixelSize, height: 88), kept = store.inLibrary(item)
        return VStack(alignment: .leading, spacing: 5) {
            PictureTile(remote: item.thumb, width: width, height: 88, picked: model.stage.item == item, label: "\(item.name), \(caption(item, kept))") { EmptyView() }
                .onTapGesture { model.stage.preview(item) }
                .accessibilityAction { model.stage.preview(item) }
                .contextMenu {
                    Button("Keep") { Task { await model.stage.keep(item) } }
                    if let page = item.page { Button("Open on \(item.site)") { openURL(page) } }
                    Divider()
                    Button("Never Show Again") { store.hide(item) }
                }
            HStack(spacing: 8) {
                Text(caption(item, kept)).foregroundStyle(Theme.ink2).lineLimit(1)
                Spacer(minLength: 0)
                if let px = item.pixelSize { fit(px) }
            }
            .font(Theme.small).frame(width: width)
        }
    }

    private func caption(_ item: DiscoverItem, _ kept: Bool) -> String {
        (item.pixelSize.map { "\(Int($0.width)) × \(Int($0.height))" } ?? item.name) + (kept ? ", in library" : "")
    }

    /// Per display a little box: full when the picture is sharp there, half when soft.
    private func fit(_ px: CGSize) -> some View {
        let probe = Wallpaper(name: "", files: ["*": "x"], key: WallpaperKey(path: "x", size: 0, mtime: 0), mode: store.wide ? .spread : .normal, source: .discovered)
        let levels = sharpnessReport(probe, layout: model.layout, imageSizes: ["x": px], isDark: false).map(\.level)
        return HStack(spacing: 1) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, l in
                Rectangle().strokeBorder(lineWidth: 1).frame(width: 9, height: 9)
                    .overlay(alignment: .bottom) { Rectangle().frame(height: l == .sharp ? 9 : l == .soft ? 5 : 0) }
            }
        }
        .foregroundStyle(levels.contains(.sharp) ? Theme.ink : Theme.soft)
        .accessibilityElement().accessibilityLabel("Sharp on \(levels.filter { $0 == .sharp }.count) of \(levels.count) displays")
    }
}

/// Packs tiles of different widths into rows, so a long list only builds the rows you see.
func rows<T>(_ items: [T], width: CGFloat, spacing: CGFloat, measure: (T) -> CGFloat) -> [[T]] {
    var out: [[T]] = [], row: [T] = [], x: CGFloat = 0
    for i in items {
        let w = measure(i)
        if !row.isEmpty, x + w > width { out.append(row); row = []; x = 0 }
        row.append(i); x += w + spacing
    }
    if !row.isEmpty { out.append(row) }
    return out
}

struct SearchBox: View {
    var prompt: String
    @Binding var text: String
    var height: CGFloat = 28
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.ink2)).textFieldStyle(.plain).focused($focused)
                .onExitCommand { text = ""; focused = false }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.ink2) }.buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10).frame(height: height)
        .background(Theme.fill, in: .rect(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.ink, lineWidth: focused ? 2 : 0) }
        .accessibilityLabel(prompt)
    }
}

/// A place with nothing in it yet: what belongs here, and how it gets there.
struct Empty<Actions: View>: View {
    var symbol: String?
    var title: String
    var text: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 8) {
            if let symbol { Image(systemName: symbol).font(.system(size: 32, weight: .regular)).padding(.bottom, 2) } else { DashedDesk().frame(width: 76, height: 40) }
            Text(title).font(.system(size: 17, weight: .semibold))
            Text(text).foregroundStyle(Theme.ink2).multilineTextAlignment(.center).frame(maxWidth: 360)
            HStack(spacing: 8) { actions }.padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DashedDesk: View {
    var body: some View {
        Path { p in
            for r in [CGRect(x: 1.5, y: 14, width: 18, height: 13), CGRect(x: 23, y: 4, width: 24, height: 17), CGRect(x: 50.5, y: 2, width: 24, height: 17)] {
                p.addRoundedRect(in: r, cornerSize: CGSize(width: 2, height: 2))
            }
        }
        .stroke(style: StrokeStyle(lineWidth: 2.2, dash: [4, 4])).accessibilityHidden(true)
    }
}
