import AppKit
import Observation
import SwiftUI
import WidewallCore

/// What stands on the stage in the window: your own desk, with a wallpaper on it that you can still change before you set it.
@Observable @MainActor
final class Stage {
    @ObservationIgnored private unowned let model: AppModel
    /// The wallpaper for the desk.
    private(set) var wallpaper: Wallpaper?
    /// One that is only passing by: a tile in the library, an hour of the day.
    private(set) var visitor: Wallpaper?
    /// A search result that is not on this Mac yet.
    private(set) var item: DiscoverItem?
    private(set) var images: [String: CGImage] = [:]
    /// Small versions, for the glow and the mirror.
    private(set) var small: [String: CGImage] = [:]
    private(set) var sizes: [String: CGSize] = [:]
    private(set) var hue: Double?
    /// Counts the times a wallpaper landed on the real desk: the streak on the stage starts at the same moment.
    var sets = 0
    /// The display you picked in Per Display.
    var selected: String?
    var dragging = false
    /// The desk while you drag a gap (it only counts when you let go), and the draft in the setup editor.
    var trial: Setup?
    /// While you drag a gap or a display: the desk and the drawing as they were at the start.
    var held: (setup: Setup, geometry: StageGeometry)?
    /// The setup editor is open, with `trial` as its draft.
    private(set) var editing = false
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(model: AppModel) { self.model = model }

    var shown: Wallpaper? { visitor ?? wallpaper }
    var layout: CanvasLayout { trial.map { CanvasLayout(screens: model.screens, setup: $0) } ?? model.layout }
    var isDark: Bool { shown?.darkFiles != nil && Appearance.isDark }

    /// Where the picture lies around every display, in canvas mm.
    var frames: [String: PictureFrame] { shown.map { pictureFrames($0, layout: layout, imageSizes: sizes, isDark: isDark) } ?? [:] }
    var report: [ScreenSharpness] { shown.map { sharpnessReport($0, layout: layout, imageSizes: sizes, isDark: isDark) } ?? [] }

    // MARK: - What is on it

    func show(_ w: Wallpaper, visiting: Bool = false) {
        if visiting { visitor = w } else { wallpaper = w; visitor = nil }
        item = nil
        load(w)
    }

    /// The desk changed by itself (a rotation, Next, the menu bar).
    func follow(_ w: Wallpaper) {
        wallpaper = w
        if visitor == nil { load(w) }
    }

    /// Name, heart or rotation changed somewhere else.
    func refresh(_ w: Wallpaper) {
        if wallpaper?.id == w.id { wallpaper?.favorite = w.favorite; wallpaper?.name = w.name }
        if visitor?.id == w.id { visitor?.favorite = w.favorite; visitor?.name = w.name }
    }

    /// Whatever was passing by goes; the wallpaper for the desk is back.
    func leave() {
        guard visitor != nil else { return }
        visitor = nil; item = nil
        if let w = wallpaper { load(w) }
    }

    /// The visitor stays: it becomes the wallpaper for the desk.
    func settle() {
        if let v = visitor, item == nil { wallpaper = v; visitor = nil }
    }

    /// Nothing on the desk is from Widewall (any more): show what macOS has now. `ours` = what stood there before.
    func showMacWallpaper(after ours: Wallpaper? = nil) {
        // Once Widewall itself set a wallpaper, desktopImageURL keeps giving that one. The store of macOS knows better.
        let store = try? Data(contentsOf: SaverStore.storeURL)
        let files = Dictionary(ScreenReader.identities().compactMap { s, id -> (String, String)? in
            let last = store.flatMap { data in ScreenReader.uuid(of: s).flatMap { DesktopStore.latest(for: $0, in: data) } }
            return (last.map(\.file) ?? NSWorkspace.shared.desktopImageURL(for: s)?.path).map { (id, $0) }
        }) { a, _ in a }
            .filter { !FileManager.default.isDirectory($0.value) }
        if let w = macWallpaper(files, ours: ours, screens: model.screens) { show(w) }
    }

    private func load(_ w: Wallpaper) {
        loading?.cancel()
        // A dark version that is gone leaves the light one standing, just like on the desk.
        let dark = (Appearance.isDark ? w.darkFiles : nil)?.filter { FileManager.default.fileExists(atPath: $0.value) } ?? [:]
        let paths = Array(Set(w.files.merging(dark) { $1 }.values)), model = model
        loading = Task { [weak self] in
            for path in paths where !path.hasPrefix("remote:") && self?.images[path].map({ $0.width <= 512 }) ?? true {
                // The thumbnail is there at once, the sharp one follows.
                if self?.images[path] == nil, let t = await model.thumbs.thumbnail(path: path, key: w.files.count == 1 && w.darkFiles == nil ? w.key : nil) {
                    let size = model.sizes[path]
                    let px = await Task.detached { size ?? (try? Renderer.imageSize(URL(fileURLWithPath: path))) }.value
                    guard !Task.isCancelled else { return }
                    self?.place(t, at: path, size: px)
                }
                let full = await Task.detached(priority: .userInitiated) { ThumbStore.decode(URL(fileURLWithPath: path), maxPixel: 2600) }.value
                guard !Task.isCancelled else { return }
                if let full { self?.images[path] = full }
            }
            // Only what is in use stays in memory.
            guard let self, !Task.isCancelled else { return }
            let keep = Set([wallpaper, visitor].compactMap { $0 }.flatMap { Array($0.files.values) + Array(($0.darkFiles ?? [:]).values) })
            for path in images.keys where !keep.contains(path) { images[path] = nil; small[path] = nil }
            tint(paths.count == 1 ? paths[0] : mainPath(w))
        }
    }

    private func mainPath(_ w: Wallpaper) -> String? { model.screens.first(where: \.isMain).flatMap { w.files.forScreen($0) } ?? w.primaryFile }

    private func place(_ image: CGImage, at path: String, size: CGSize?) {
        images[path] = image
        small[path] = shrink(image, to: 160)
        sizes[path] = size ?? CGSize(width: image.width, height: image.height)
        if shown.flatMap(mainPath) == path { tint(path) }
    }

    /// The accent of the app comes from the picture.
    private func tint(_ path: String?) {
        guard let image = path.flatMap({ small[$0] }) else { return }
        var px = [UInt8](repeating: 0, count: 96 * 54 * 4)
        CGContext(data: &px, width: 96, height: 54, bitsPerComponent: 8, bytesPerRow: 96 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: 96, height: 54))
        withAnimation(.easeInOut(duration: 0.45)) { hue = strongestHue(rgba: px) }
    }

    private func shrink(_ image: CGImage, to width: Int) -> CGImage? {
        let height = max(1, width * image.height / image.width)
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        ctx?.interpolationQuality = .high
        ctx?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx?.makeImage()
    }

    // MARK: - Changing it

    /// `keep`: also in the library. While dragging that waits until you let go.
    func edit(keep: Bool = true, _ change: (inout Wallpaper) -> Void) {
        guard var w = shown else { return }
        change(&w)
        if visitor != nil { visitor = w } else { wallpaper = w }
        if keep { keepEdits() }
    }

    func keepEdits() {
        if let w = shown, model.library.contains(where: { $0.id == w.id }) { model.store(w) }
    }

    /// Drags the picture under the displays. Returns false when it ran into its edge.
    func drag(_ screen: String?, by mm: CGSize) -> Bool {
        guard let w = shown else { return true }
        let old: Placement, new: Placement
        if w.mode == .spread {
            guard let px = frames.values.first.flatMap({ sizes[$0.path] }) else { return true }
            old = w.spread; new = old.dragged(byMM: mm, imagePx: px, frameMM: layout.size)
            edit(keep: false) { $0.spread = new }
        } else {
            guard let s = layout.screens.first(where: { $0.id == screen }), let px = frames[s.id].flatMap({ sizes[$0.path] }) else { return true }
            old = w.perScreen.forScreen(s) ?? Placement(); new = old.dragged(byMM: mm, imagePx: px, frameMM: s.mm)
            edit(keep: false) { $0.perScreen[s.id] = new }
        }
        return abs(new.offset.width - old.offset.width) + abs(new.offset.height - old.offset.height) > 0.01 || abs(mm.width) + abs(mm.height) < 0.01
    }

    /// The display that position and zoom are about when the picture does not run across all of them.
    var active: ScreenSpec? { layout.screens.first { $0.id == selected } ?? layout.screens.first(where: \.isMain) ?? layout.screens.first }

    /// The zoom of what the slider is about: the whole picture, or the active display.
    var zoom: CGFloat {
        get {
            guard let w = shown else { return 1 }
            return w.mode == .spread ? w.spread.zoom : active.flatMap { w.perScreen.forScreen($0) }?.zoom ?? 1
        }
        set { zoom(to: newValue, on: nil) }
    }

    func zoom(to z: CGFloat, on screen: String?, keep: Bool = false) {
        let z = min(3, max(1, z))
        guard let s = layout.screens.first(where: { $0.id == screen }) ?? active else { return }
        edit(keep: keep) { w in
            if w.mode == .spread { w.spread.zoom = z } else { var p = w.perScreen.forScreen(s) ?? Placement(); p.zoom = z; w.perScreen[s.id] = p }
        }
    }

    func center() {
        guard let s = active else { return }
        edit { w in if w.mode == .spread { w.spread = Placement() } else { w.perScreen[s.id] = Placement() } }
    }

    // MARK: - The setup editor

    /// Another resolution gives a display another ID: what is picked and the draft in the editor go along.
    func followScreens() {
        if let old = selected { selected = model.screens.first { $0.id == old || $0.name == ScreenSpec.screenName(ofID: old) }?.id }
        if let t = trial?.renamed(for: model.screens), t.frames.count == trial?.frames.count { trial = t }
    }

    func editDesk() { leave(); trial = model.setup?.renamed(for: model.screens); editing = trial != nil }

    /// Letting go. In the editor the draft stays a draft; on the stage it counts at once.
    func release() {
        held = nil
        guard !editing, let s = trial else { return }
        model.changeSetup(s.id) { $0 = s }
        trial = nil
    }

    /// Changes the draft, or the setup itself when the editor is closed.
    func change(_ edit: (inout Setup) -> Void) {
        if editing { if var s = trial { edit(&s); trial = s } } else if let s = model.setup { model.changeSetup(s.id, edit) }
    }

    func stopEditing(save: Bool) {
        if save, var s = trial {
            s.name = s.name.trimmingCharacters(in: .whitespaces)
            if s.name.isEmpty { s.name = newSetupName(for: model.screens, taken: model.settings.setups.filter { $0.id != s.id }.map(\.name)) }
            model.changeSetup(s.id) { $0 = s }
            model.say("\(s.name) saved. Widewall will remember it.")
        }
        trial = nil; editing = false
    }

    /// Picks a wallpaper for the desk; with a display picked in Per Display, only for that one.
    func pick(_ w: Wallpaper) {
        guard let now = shown, now.mode == .perScreen, layout.screens.count > 1, let s = active else { show(w); return }
        show(combination(now, with: w, on: s, screens: layout.screens, library: model.library))
    }

    // MARK: - Setting and keeping

    /// Puts what is on the stage on the real desk.
    func set() async {
        // What you asked for, also when you look at something else while it comes in.
        var asked = shown
        if let i = item { asked = await keep(i) }
        guard let w = asked else { return }
        if visitor?.id == w.id { settle() }
        if w.source != .apple || w.files["*"] != nil { model.store(w) }
        if await model.setNow(w) { model.say("Wallpaper set on \(layout.screens.count) \(layout.screens.count == 1 ? "display" : "displays")") }
    }

    /// Shows a search result on the desk: first the thumbnail, then the full picture.
    func preview(_ i: DiscoverItem) {
        loading?.cancel()
        let key = i.key, store = model.discover
        item = i
        visitor = Wallpaper(name: i.name, files: ["*": key], key: WallpaperKey(path: key, size: 0, mtime: 0),
                            mode: i.pixelSize.map { defaultMode(imagePx: $0) } ?? .normal, source: .discovered)
        loading = Task { [weak self] in
            if let data = try? await store.thumbnail(i), let t = await Task.detached(operation: { decodeImage(data, maxPixel: 1200) }).value, !Task.isCancelled {
                self?.place(t, at: key, size: i.pixelSize)
            }
            guard let first = i.files.first, !Task.isCancelled else { return }
            guard let file = try? await store.preview(first) else {
                if !Task.isCancelled { self?.model.lastError = "The full picture didn’t load. You can still keep it." }
                return
            }
            let (full, px) = await Task.detached(priority: .userInitiated) { (ThumbStore.decode(file, maxPixel: 2600), try? Renderer.imageSize(file)) }.value
            guard !Task.isCancelled, let self, item == i else { return }
            if let full { images[key] = full; if small[key] == nil { small[key] = shrink(full, to: 160) } }
            if let px { sizes[key] = px; if i.pixelSize == nil { visitor?.mode = defaultMode(imagePx: px) } }
            tint(key)
        }
    }

    /// Downloads a search result into the library. What you did with it on the stage stays.
    @discardableResult
    func keep(_ i: DiscoverItem) async -> Wallpaper? {
        let edited = item == i ? visitor : nil
        do {
            let files = try await model.discover.download(i)
            guard var w = await model.adoptDiscovered(files, name: i.site == "512pixels.net" ? i.name : nil) else {
                model.lastError = "It came in, but it is not in your library. Try again."
                return nil
            }
            let here = item == i
            if let v = here ? visitor : edited {
                w.mode = v.mode; w.spread = v.spread; w.perScreen = v.perScreen
                model.store(w)
            }
            if here {
                // The picture is already on the stage: it only gets its real address.
                if let p = w.primaryFile { images[p] = images[i.key]; small[p] = small[i.key]; sizes[p] = model.imageSize(p) }
                show(w, visiting: true)
            }
            model.say("\(w.name) kept in your library")
            return w
        } catch {
            model.lastError = "Download failed: \(downloadProblem(error))"
            return nil
        }
    }
}

/// A picture from bytes, no larger than `maxPixel`.
nonisolated func decodeImage(_ data: Data, maxPixel: Int) -> CGImage? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(src, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        kCGImageSourceCreateThumbnailWithTransform: true,
    ] as CFDictionary)
}

extension FileManager {
    func isDirectory(_ path: String) -> Bool {
        var d: ObjCBool = false
        return fileExists(atPath: path, isDirectory: &d) && d.boolValue
    }
}
