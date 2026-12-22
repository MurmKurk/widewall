import CoreGraphics
import CryptoKit
import Foundation

/// The lists in the library.
public enum LibrarySection: String, CaseIterable, Identifiable, Sendable {
    case all, mine, spreads, apple, favorites, rotations, discover
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .all: "All"
        case .mine: "Mine"
        case .spreads: "Spreads"
        case .apple: "Apple"
        case .favorites: "Favorites"
        case .rotations: "Rotations"
        case .discover: "Discover"
        }
    }
}

/// Which wallpapers are in a list. "Never" is in none of them. Apple, Rotations and Discover have their own sources.
public func filterLibrary(_ lib: [Wallpaper], section: LibrarySection, folder: String?, query: String) -> [Wallpaper] {
    let q = query.trimmingCharacters(in: .whitespaces)
    return lib.filter { w in
        guard !w.never else { return false }
        if !q.isEmpty, !w.name.localizedCaseInsensitiveContains(q) { return false }
        switch section {
        case .all: return true
        case .mine:
            guard w.source == .mine else { return false }
            guard let folder else { return true }
            let prefix = folder.hasSuffix("/") ? folder : folder + "/"
            return w.files.values.contains { $0.hasPrefix(prefix) }
        case .spreads: return w.mode == .spread || w.source == .spreads
        case .favorites: return w.favorite
        case .apple: return w.source == .apple
        case .rotations, .discover: return false
        }
    }
}

public extension Wallpaper {
    /// A local Apple picture as wallpaper, with a fixed id (so "now" and favorites stay right).
    static func apple(_ item: AppleItem) -> Wallpaper? {
        guard item.isLocal else { return nil }
        let d = Array(Insecure.MD5.hash(data: Data(item.file.path.utf8)))
        let id = UUID(uuid: (d[0], d[1], d[2], d[3], d[4], d[5], d[6], d[7], d[8], d[9], d[10], d[11], d[12], d[13], d[14], d[15]))
        let key = (try? WallpaperKey.of(item.file)) ?? WallpaperKey(path: item.file.path, size: 0, mtime: 0)
        return Wallpaper(id: id, name: item.name, files: ["*": item.file.path], key: key, mode: .normal, source: .apple)
    }
}

/// File name of a thumbnail: changes along with the file.
public func thumbName(_ key: WallpaperKey) -> String {
    let h = Insecure.SHA1.hash(data: Data("\(key.path)|\(key.size)|\(key.mtime)".utf8))
    return h.map { String(format: "%02x", $0) }.joined() + ".jpg"
}

public struct ScreenSharpness: Equatable, Sendable {
    public var screenID: String
    public var screenName: String
    /// How many times the picture is enlarged on this display.
    public var factor: Double
    public var level: Sharpness
    public var source: String
}

/// How sharp it gets on every display. A display that takes the file as it is, is sharp.
public func sharpnessReport(_ w: Wallpaper, layout: CanvasLayout, imageSizes: [String: CGSize], isDark: Bool) -> [ScreenSharpness] {
    let actions = plan(w, layout: layout, imageSizes: imageSizes, isDark: isDark)
    return layout.screens.compactMap { s in
        switch actions[s.id] {
        case .direct(let path)?:
            return ScreenSharpness(screenID: s.id, screenName: s.name, factor: 1, level: .sharp, source: path)
        case .render(let source, let crop, _)?:
            let (f, level) = sharpness(screenPx: s.px, source: crop)
            return ScreenSharpness(screenID: s.id, screenName: s.name, factor: f, level: level, source: source)
        case nil:
            return nil
        }
    }
}

/// What to do about a picture that is not sharp everywhere.
public enum SharpAdvice: Equatable, Sendable {
    case fine
    /// It has the pixels for these displays, but it is zoomed in too far.
    case zoomOut([String], to: CGFloat)
    /// Only a picture of at least this many pixels wide helps.
    case larger([String], width: CGFloat)
}

public func sharpAdvice(_ report: [ScreenSharpness], zoom: CGFloat, imageWidth: CGFloat) -> SharpAdvice {
    let bad = report.filter { $0.level != .sharp }
    guard let worst = bad.map({ 1 / $0.factor }).min() else { return .fine }
    func enough(_ s: ScreenSharpness) -> CGFloat { (zoom / s.factor / sharpFrom * 100).rounded(.down) / 100 }
    let saved = bad.filter { enough($0) >= 1 }
    if let to = saved.map(enough).min() { return .zoomOut(saved.map(\.screenName), to: to) }
    return .larger(bad.map(\.screenName), width: (imageWidth * sharpFrom / worst / 100).rounded(.up) * 100)
}

/// Another wallpaper folder. What came from the old one goes aside; what was put aside from the new one comes back under its
/// own ID, so hearts, positions and rotations fit again. What lies outside both (Apple) stays.
public func changeFolder(_ library: [Wallpaper], aside: [Wallpaper], from old: URL, to new: URL) -> (library: [Wallpaper], aside: [Wallpaper]) {
    func lies(_ w: Wallpaper, in folder: URL) -> Bool { w.files.values.contains { $0.hasPrefix(folder.standardizedFileURL.path + "/") } }
    let leaving = library.filter { lies($0, in: old) && !lies($0, in: new) }, gone = Set(leaving.map(\.id))
    let staying = library.filter { !gone.contains($0.id) }, here = Set(staying.map(\.id))
    return (staying + aside.filter { lies($0, in: new) && !here.contains($0.id) }, aside.filter { !lies($0, in: new) && !gone.contains($0.id) } + leaving)
}

/// What macOS shows now, by screen ID, as a wallpaper to start from. Renders of Widewall itself are thrown away sooner or later:
/// a display that still has `ours` gets the picture its render was made of.
public func macWallpaper(_ shown: [String: String], ours: Wallpaper?, screens: [ScreenSpec]) -> Wallpaper? {
    var w = Wallpaper(name: "Your macOS wallpaper", files: shown, key: WallpaperKey(path: "", size: 0, mtime: 0), mode: .perScreen, source: .apple)
    for s in screens {
        guard let path = shown[s.id], isOwnRender(path), let source = ours?.file(for: s, in: screens) else { continue }
        w.files[s.id] = source
        w.perScreen[s.id] = ours?.perScreen.forScreen(s)
    }
    guard let first = w.primaryFile else { return nil }
    w.key.path = first
    // The same picture everywhere was not chosen per display.
    if Set(w.files.values).count == 1, w.perScreen.isEmpty { w.files = ["*": first]; w.mode = .normal }
    return w
}

/// `w` on one display; the others keep what they have. What is in the library never changes by this: only a draft goes on as the
/// same one, anything else becomes a new wallpaper.
public func combination(_ now: Wallpaper, with w: Wallpaper, on s: ScreenSpec, screens: [ScreenSpec], library: [Wallpaper]) -> Wallpaper {
    let parts = screens.map { (display: $0, from: $0.id == s.id ? w : now) }
    func files(dark: Bool) -> [String: String] {
        Dictionary(parts.compactMap { p in p.from.file(for: p.display, in: screens, isDark: dark).map { (p.display.id, $0) } }) { a, _ in a }
    }
    func name(_ part: Wallpaper, _ path: String) -> String {
        if part.files.count == 1 { return part.name }
        // A picture of its own, or half of a pair.
        let known = library.first { $0.files["*"] == path } ?? library.first { $0.isPair && $0.files.values.contains(path) }
        return known?.name ?? niceName(Scanner.name(of: URL(fileURLWithPath: path)))
    }
    var set = Wallpaper(name: "", files: files(dark: false), key: now.key, mode: .perScreen, source: .mine)
    if now.files["*"] == nil, now.source == .mine, !library.contains(where: { $0.id == now.id }) { set.id = now.id }
    if w.darkFiles != nil || now.darkFiles != nil { set.darkFiles = files(dark: true) }
    set.perScreen = Dictionary(parts.map { ($0.display.id, $0.from.perScreen.forScreen($0.display) ?? Placement()) }) { a, _ in a }
    set.name = Set(parts.compactMap { p in set.files[p.display.id].map { name(p.from, $0) } }).sorted().joined(separator: " + ")
    if let first = set.primaryFile, let key = try? WallpaperKey.of(URL(fileURLWithPath: first)) { set.key = key }
    return set
}
