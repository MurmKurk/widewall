import SwiftUI
import WidewallCore

/// Under the stage on Library: everything you have. Select one and it stands on your desk, up there.
struct LibraryPane: View {
    @Environment(AppModel.self) private var model

    enum Collection: Hashable { case all, favorites, light, dark, mine, apple, hidden, folder(URL) }
    enum Sort: String, CaseIterable { case newest, name, size; var label: String { rawValue.capitalized } }

    @State private var collection = Collection.all
    @State private var sort = Sort.newest
    @State private var query = ""
    @State private var folders: [URL] = []
    @State private var selection: UUID?
    @State private var list: [Wallpaper] = []
    @State private var perRow = 5
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            nav.frame(width: 208)
            Rectangle().fill(Theme.line).frame(width: 1)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text(title(collection)).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    SearchBox(prompt: "Search library", text: $query).frame(minWidth: 60, maxWidth: 180)
                    Segmented(title: "Sort by", selection: $sort, options: Sort.allCases) { Text($0.label) }
                    Button("Add Images…") { chooseImages(for: model) }.buttonStyle(FlatButton())
                }
                .padding(.horizontal, 20).padding(.top, 14)
                if list.isEmpty { empty } else { grid }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if let w = picked {
                Rectangle().fill(Theme.line).frame(width: 1)
                Details(w: w).frame(width: 336)
            }
        }
        .frame(maxHeight: .infinity)
        .background(Theme.panel)
        .onAppear { folders = model.folders; refresh() }
        .onChange(of: collection) { selection = nil; model.stage.leave(); refresh() }
        .onChange(of: [query, sort.rawValue]) { refresh() }
        .onChange(of: model.library) { refresh() }
        .onChange(of: model.rotations) { refresh() }
        .onChange(of: model.appleItems.count) { refresh() }
    }

    private var picked: Wallpaper? { selection.flatMap { id in model.library.first { $0.id == id } ?? list.first { $0.id == id } } }

    // MARK: Collections

    private func items(_ c: Collection) -> [Wallpaper] {
        let lib = model.library
        switch c {
        case .all: return lib.filter { !$0.never }
        case .favorites: return lib.filter { $0.favorite && !$0.never }
        case .light, .dark:
            guard let r = model.rotation(dark: c == .dark) else { return [] }
            if let f = r.folder { return items(.folder(URL(fileURLWithPath: f))) }
            let ids = Set(r.items)
            return lib.filter { ids.contains($0.id) && !$0.never }
        case .mine: return lib.filter { $0.source == .mine && !$0.never }
        case .hidden: return lib.filter(\.never)
        case .apple: return model.appleItems.compactMap(Wallpaper.apple).map { a in lib.first { $0.id == a.id } ?? a }.filter { !$0.never }
        case .folder(let url):
            let prefix = url.path + "/"
            return lib.filter { w in !w.never && w.files.values.contains { $0.hasPrefix(prefix) } }
        }
    }

    private func refresh() {
        let q = query.trimmingCharacters(in: .whitespaces)
        let found = items(collection).filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }
        switch sort {
        case .newest: list = found.sorted { $0.key.mtime > $1.key.mtime }
        case .name: list = found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .size:
            let area = { (w: Wallpaper) in w.primaryFile.flatMap { model.sizes[$0] }.map { $0.width * $0.height } ?? 0 }
            list = found.map { ($0, area($0)) }.sorted { $0.1 > $1.1 }.map(\.0)
        }
    }

    private func title(_ c: Collection) -> String {
        switch c {
        case .all: "All wallpapers"
        case .favorites: "Favorites"
        case .light: "Light rotation"
        case .dark: "Dark rotation"
        case .mine: "Added by you"
        case .apple: "From Apple"
        case .hidden: "Never shown again"
        case .folder(let u): u.lastPathComponent
        }
    }

    private func symbol(_ c: Collection) -> String {
        switch c {
        case .all: "photo"
        case .favorites: "heart"
        case .light: "sun.max"
        case .dark: "moon"
        case .mine: "square.and.arrow.down"
        case .apple: "apple.logo"
        case .hidden: "eye.slash"
        case .folder: "folder"
        }
    }

    private var nav: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach([Collection.all, .favorites, .light, .dark, .mine, .apple, .hidden], id: \.self) { row($0) }
                if !folders.isEmpty {
                    Text("Folders").font(Theme.small).foregroundStyle(Theme.ink2).padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 4)
                    ForEach(folders, id: \.path) { row(.folder($0)) }
                }
            }
            .padding(.leading, 14).padding(.trailing, 10).padding(.top, 16).padding(.bottom, 20)
        }
        .scrollIndicators(.never)
    }

    private func row(_ c: Collection) -> some View {
        Button { collection = c } label: {
            HStack(spacing: 0) {
                Image(systemName: symbol(c)).font(.system(size: 12, weight: .semibold)).frame(width: 16).padding(.trailing, 9)
                Text(title(c)).lineLimit(1)
                Spacer(minLength: 6)
                Text("\(items(c).count)").fontWeight(.regular).foregroundStyle(Theme.ink2).monospacedDigit()
            }
        }
        .buttonStyle(RowButton(picked: collection == c))
        .accessibilityAddTraits(collection == c ? .isSelected : [])
    }

    // MARK: Pictures

    private var grid: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(rows(list, width: geo.size.width - 40, spacing: 12, measure: width), id: \.first?.id) { row in
                            HStack(alignment: .top, spacing: 12) { ForEach(row) { w in tile(w).id(w.id) } }
                        }
                    }
                    .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 24)
                }
                .onChange(of: selection) { if let selection { withAnimation(Motion.move) { proxy.scrollTo(selection) } } }
            }
            .onAppear { perRow = max(1, Int(geo.size.width / 190)) }
            .onChange(of: geo.size.width) { perRow = max(1, Int(geo.size.width / 190)) }
        }
        .focusable().focused($focused).focusEffectDisabled()
        .onKeyPress(.leftArrow) { step(-1) }
        .onKeyPress(.rightArrow) { step(1) }
        .onKeyPress(.upArrow) { step(-perRow) }
        .onKeyPress(.downArrow) { step(perRow) }
        .onKeyPress(.return) { if let w = picked, !w.never { use(w) }; return .handled }
        .onKeyPress(.escape) { selection = nil; model.stage.leave(); return .handled }
    }

    private func width(_ w: Wallpaper) -> CGFloat { PictureTile<EmptyView>.width(w.primaryFile.flatMap { model.sizes[$0] }, height: 96, widest: 3) }

    private func step(_ d: Int) -> KeyPress.Result {
        guard !list.isEmpty else { return .ignored }
        let i = list.firstIndex { $0.id == selection } ?? -1
        look(list[min(list.count - 1, max(0, i + d))])
        return .handled
    }

    private func look(_ w: Wallpaper) {
        selection = w.id
        model.stage.show(w, visiting: true)
    }

    private func use(_ w: Wallpaper) { model.stage.show(w); model.tab = .desk }

    private func tile(_ w: Wallpaper) -> some View {
        let here = w.id == model.current?.id
        return VStack(alignment: .leading, spacing: 6) {
            PictureTile(path: w.primaryFile, key: w.key, width: width(w), height: 96, picked: selection == w.id, dimmed: w.never, label: w.name + (here ? ", on your desk" : "")) {
                ZStack(alignment: .bottomLeading) {
                    Color.clear
                    if here { DeskTag() }
                    if w.primaryFile.map(isVideo) == true {
                        Image(systemName: "play.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 22, height: 22).background(.black.opacity(0.62), in: .circle).padding(5)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).accessibilityLabel("Video")
                    }
                }
            }
            .onTapGesture(count: 2) { if !w.never { use(w) } }
            .simultaneousGesture(TapGesture().onEnded { focused = true; look(w) })
            .accessibilityAction { look(w) }
            .contextMenu { WallpaperMenu(w: w) }
            HStack(spacing: 6) {
                Text(w.name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if w.favorite { Image(systemName: "heart.fill").accessibilityLabel("Favorite") }
                if model.rotation(dark: false)?.items.contains(w.id) == true { Image(systemName: "sun.max.fill").accessibilityLabel("In light rotation") }
                if model.rotation(dark: true)?.items.contains(w.id) == true { Image(systemName: "moon.fill").accessibilityLabel("In dark rotation") }
            }
            .font(Theme.small).imageScale(.small).frame(width: width(w))
        }
    }

    @ViewBuilder
    private var empty: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            Empty(title: "Nothing called “\(q)”", text: "Try another word, or look in All wallpapers.") { EmptyView() }
        } else {
            switch collection {
            case .all where model.isScanning: Empty(title: "Reading your wallpapers", text: "This takes a moment the first time.") { EmptyView() }
            case .all:
                Empty(title: "Your library is empty", text: "Keep a wallpaper in Discover, or drag images here from Finder.") {
                    Button("Open Discover") { model.tab = .discover }.buttonStyle(FlatButton(primary: true))
                    Button("Add Images…") { chooseImages(for: model) }.buttonStyle(FlatButton())
                }
            case .favorites: Empty(title: "No favorites yet", text: "Select the heart on a wallpaper to find it back here.") { EmptyView() }
            case .light, .dark:
                let n = collection == .dark ? "Dark" : "Light"
                Empty(title: "No \(n.lowercased()) rotation yet", text: "Switch on \(n) rotation in the details of a wallpaper.") { EmptyView() }
            case .hidden: Empty(title: "Nothing here", text: "Wallpapers you never want to see again end up in this list.") { EmptyView() }
            case .apple: Empty(title: "No Apple wallpapers on this Mac", text: "Download them in System Settings, under Wallpaper.") {
                Button("Open System Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension")!) }.buttonStyle(FlatButton())
            }
            case .mine, .folder:
                Empty(title: "Nothing added by you yet", text: "Drag images here from Finder, or select Add Images.") {
                    Button("Add Images…") { chooseImages(for: model) }.buttonStyle(FlatButton())
                }
            }
        }
    }
}

struct DeskTag: View {
    @Environment(\.accent) private var accent
    var body: some View {
        Text("On your desk").font(.system(size: 11, weight: .semibold)).foregroundStyle(accent.text)
            .padding(.horizontal, 7).frame(height: 20).background(accent.fill, in: .rect(cornerRadius: 5)).padding(5)
    }
}

/// One wallpaper: how large, from where, how sharp on every display, and in which rotation.
private struct Details: View {
    @Environment(AppModel.self) private var model
    var w: Wallpaper

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text(w.name).font(.system(size: 17, weight: .semibold)).lineLimit(2)
                    Spacer(minLength: 0)
                    if !w.never {
                        Button { model.setFavorite(w, !w.favorite) } label: { Image(systemName: w.favorite ? "heart.fill" : "heart").contentTransition(.symbolEffect(.replace)) }
                            .buttonStyle(FlatButton(picked: w.favorite, height: 30, padding: 8))
                            .help(w.favorite ? "Remove from Favorites" : "Add to Favorites").accessibilityLabel(w.favorite ? "Remove from Favorites" : "Add to Favorites")
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    if let px = w.primaryFile.flatMap(model.imageSize) { line("Size", "\(Int(px.width)) × \(Int(px.height))") }
                    line("Source", source)
                    ForEach(model.stage.shown?.id == w.id ? model.stage.report : [], id: \.screenID) { s in
                        GridRow {
                            Text(s.screenName).foregroundStyle(Theme.ink2).lineLimit(1)
                            HStack(spacing: 6) { SharpDot(level: s.level); Text(s.level.word).fontWeight(.semibold).foregroundStyle(Theme.level(s.level)) }
                        }
                    }
                }
                if w.never {
                    Text("Hidden from Discover, your library and every rotation.").foregroundStyle(Theme.ink2)
                    Button("Restore") { model.restore(w) }.buttonStyle(FlatButton(primary: true))
                } else {
                    Rectangle().fill(Theme.line).frame(height: 1)
                    VStack(spacing: 0) { membership(dark: false); membership(dark: true) }
                    HStack(spacing: 8) {
                        Button("Use on Desk") { model.stage.show(model.stage.shown?.id == w.id ? model.stage.shown! : w); model.tab = .desk }.buttonStyle(FlatButton(primary: true))
                        Button("Never Show Again") { model.setNever(w) }.buttonStyle(FlatButton())
                    }
                }
            }
            .padding(20).padding(.top, -4)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var source: String {
        switch w.source {
        case .apple: "Apple"
        case .discovered: w.primaryFile?.contains("/wallhaven-") == true ? "wallhaven.cc" : "512pixels.net"
        case .spreads: "SpreadPaper"
        case .mine: w.primaryFile.map { URL(fileURLWithPath: $0).deletingLastPathComponent().lastPathComponent } ?? "Finder"
        }
    }

    private func line(_ a: String, _ b: String) -> some View {
        GridRow { Text(a).foregroundStyle(Theme.ink2).frame(width: 96, alignment: .leading); Text(b).lineLimit(1).truncationMode(.middle) }
    }

    @ViewBuilder
    private func membership(dark: Bool) -> some View {
        let title = dark ? "Dark rotation" : "Light rotation"
        if let r = model.rotation(dark: dark) {
            if let f = r.folder {
                HStack { Text(title); Spacer(); Text(w.primaryFile?.hasPrefix(f + "/") == true ? "In “\(r.name)”" : "Follows “\(r.name)”").foregroundStyle(Theme.ink2).lineLimit(1) }.frame(height: 32)
            } else {
                Toggle(title, isOn: Binding(get: { r.items.contains(w.id) }, set: { _ in model.toggle(w, in: r.id) })).toggleStyle(InkSwitch()).frame(height: 32)
            }
        } else {
            HStack { Text(title); Spacer(); Text("Off").foregroundStyle(Theme.ink2) }.frame(height: 32)
        }
    }
}
