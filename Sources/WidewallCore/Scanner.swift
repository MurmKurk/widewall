import CoreGraphics
import Foundation

/// A picture wider than 2.8:1 is Spread by default, otherwise Normal.
public func defaultMode(imagePx: CGSize) -> Mode {
    imagePx.width / max(imagePx.height, 1) > 2.8 ? .spread : .normal
}

public enum Scanner {
    public static let extensions: Set<String> = ["jpg", "jpeg", "png", "heic", "tif", "tiff", "webp", "mov", "mp4", "m4v"]

    /// Reads folders into wallpapers. What was changed about known wallpapers stays (same path).
    /// Only what is gone from the disk leaves the library, never what can't be read at this moment.
    /// `aside`: what was known in other folders. When it turns up here, it is still the same wallpaper.
    public static func scan(roots: [URL], screens: [ScreenSpec], existing: [Wallpaper], aside: [Wallpaper] = []) -> [Wallpaper] {
        let fm = FileManager.default
        var found: [(url: URL, px: CGSize)] = []
        // Folders that are not there now or give no access.
        var unreadable: [String] = []
        for root in roots {
            // macOS does not look inside a link: read the folder it points to, under the address of the link.
            let target = root.resolvingSymlinksInPath(), real = target.standardizedFileURL.path, here = root.standardizedFileURL.path
            func address(_ url: URL) -> String {
                let p = url.standardizedFileURL.path
                return p == real || p.hasPrefix(real + "/") ? here + p.dropFirst(real.count) : p
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: real, isDirectory: &isDir), isDir.boolValue, fm.isReadableFile(atPath: real),
                  let e = fm.enumerator(at: target, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                        errorHandler: { url, _ in unreadable.append(address(url) + "/"); return true }) else {
                unreadable.append(here + "/"); continue
            }
            for case let url as URL in e {
                if url.lastPathComponent == "_upscale" { e.skipDescendants(); continue }
                guard extensions.contains(url.pathExtension.lowercased()),
                      let px = try? Renderer.imageSize(url) else { continue }
                found.append((URL(fileURLWithPath: address(url), isDirectory: false), px))
            }
        }

        let foundPaths = Set(found.map(\.url.path)), anyCase = Set(foundPaths.map { $0.lowercased() })
        var result: [Wallpaper] = []
        var consumed = Set<String>()
        /// Not read, but not gone either: half a file, a folder without access, or a place outside these folders (Apple).
        /// Found under other capitals means it moved: macOS still answers to the old name.
        func unseen(_ p: String) -> Bool {
            !anyCase.contains(p.lowercased()) && (fm.fileExists(atPath: p) || unreadable.contains { p.hasPrefix($0) })
        }

        // 0. What moved gets its new address first: the same name, size and date, while nothing is left at the old one.
        func mark(_ k: WallpaperKey) -> String { "\((k.path as NSString).lastPathComponent.lowercased()) \(k.size) \(k.mtime)" }
        let ids = Set(existing.map(\.id)), aside = aside.filter { !ids.contains($0.id) }
        let known = Set(existing.flatMap { Array($0.files.values) + Array(($0.darkFiles ?? [:]).values) })
        var gone = Dictionary(grouping: Set(existing.map(\.key).filter { !foundPaths.contains($0.path) && !unseen($0.path) } + aside.map(\.key)), by: mark)
        var moved: [String: String] = [:]
        for f in found where !known.contains(f.url.path) {
            if let key = try? WallpaperKey.of(f.url), let old = gone[mark(key)]?.popLast() { moved[old.path] = f.url.path }
        }
        let existing = (existing + aside.filter { moved[$0.key.path] != nil }).map { w in
            var w = w
            let from = w.key.path
            w.files = w.files.mapValues { moved[$0] ?? $0 }
            guard let to = moved[from] else { return w }
            w.key.path = to
            // No size and date are known of its other files (a partner, the dark version): they went the same way, if they are there.
            let tail = String(from.reversed()).commonPrefix(with: String(to.reversed())).count
            let old = String(from.dropLast(tail)), new = String(to.dropLast(tail))
            func along(_ p: String) -> String {
                let there = p.hasPrefix(old) ? new + p.dropFirst(old.count) : p
                return !foundPaths.contains(p) && foundPaths.contains(there) ? there : p
            }
            w.files = w.files.mapValues(along)
            w.darkFiles = w.darkFiles?.mapValues(along)
            return w
        }

        // 1. Everything whose files are all still there stays. Only single pictures that were read go on to step 3, for a fresh key.
        let singles = Set(existing.filter { $0.files.count == 1 }.flatMap(\.files.values))
        for w in existing {
            let paths = Set(w.files.values)
            guard paths.allSatisfy({ foundPaths.contains($0) || unseen($0) }) else { continue }
            // The dark version of a wallpaper is not a wallpaper of its own.
            consumed.formUnion(Set((w.darkFiles ?? [:]).values).subtracting(paths))
            if w.files.count == 1, paths.isSubset(of: foundPaths) { continue }
            result.append(w)
            // The halves of a pair are not either. What a combination was made of by hand is.
            if w.isPair { consumed.formUnion(paths.subtracting(singles)) }
        }
        let kept = Set(result.map(\.id)), rest = existing.filter { !kept.contains($0.id) }

        // 2. New sets: the same file name in folders where every picture has exactly the size of one display.
        let folderScreen: [String: String] = {
            var byFolder: [String: [CGSize]] = [:]
            for f in found { byFolder[f.url.deletingLastPathComponent().path, default: []].append(f.px) }
            var out: [String: String] = [:]
            for (folder, sizes) in byFolder {
                let ids = Set(sizes.map { size in screens.first { $0.px == size }?.id ?? "" })
                if ids.count == 1, let id = ids.first, !id.isEmpty { out[folder] = id }
            }
            return out
        }()
        var groups: [String: [String: URL]] = [:]   // name -> screen ID -> file
        for f in found where !consumed.contains(f.url.path) {
            guard let sid = folderScreen[f.url.deletingLastPathComponent().path] else { continue }
            groups[name(of: f.url), default: [:]][sid] = f.url
        }
        for (n, byScreen) in groups where byScreen.count >= 2 {
            let files = byScreen.mapValues(\.path), paths = Set(files.values)
            let first = byScreen.sorted { $0.key < $1.key }.first!.value
            guard let key = try? WallpaperKey.of(first) else { continue }
            consumed.formUnion(paths)
            // Made by hand before.
            if result.contains(where: { Set($0.files.values) == paths }) { continue }
            var w = Wallpaper(name: niceName(n), files: files, key: key, mode: .perScreen, source: source(of: first))
            let halves = rest.filter { $0.files.count == 1 && paths.contains($0.primaryFile ?? "") }
            if let old = rest.first(where: { $0.isPair && !paths.isDisjoint(with: $0.files.values) }) {
                w = old; w.files = files; w.key = key
            } else if let old = halves.first(where: \.favorite) ?? halves.first {
                w.goOn(as: old)   // It was here before its partner came.
            }
            result.append(w)
        }

        // 3. Single pictures.
        for f in found where !consumed.contains(f.url.path) {
            guard let key = try? WallpaperKey.of(f.url) else { continue }
            if var old = rest.first(where: { $0.files.count == 1 && $0.primaryFile == f.url.path }) {
                old.key = key
                result.append(old)
            } else {
                var w = Wallpaper(name: niceName(name(of: f.url)), files: ["*": f.url.path], key: key, mode: defaultMode(imagePx: f.px), source: source(of: f.url))
                // Half of a pair, and its partner is gone.
                if let pair = rest.first(where: { p in p.isPair && p.files.values.contains(f.url.path) && !result.contains { $0.id == p.id } }) { w.goOn(as: pair) }
                result.append(w)
            }
        }
        // Names from before readable names existed: still exactly the file name.
        for i in result.indices {
            if let p = result[i].primaryFile, result[i].name == name(of: URL(fileURLWithPath: p)) { result[i].name = niceName(result[i].name) }
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func name(of url: URL) -> String { url.deletingPathExtension().lastPathComponent }

    static func source(of url: URL) -> Source {
        let parts = url.pathComponents
        if parts.contains("Discovered") || parts.contains("Ontdekt") { return .discovered }
        if parts.contains("Spreads") { return .spreads }
        return .mine
    }
}

extension Wallpaper {
    /// One picture made for several displays: the same file name in several places.
    var isPair: Bool {
        let paths = Set(files.values)
        return paths.count > 1 && Set(paths.map { Scanner.name(of: URL(fileURLWithPath: $0, isDirectory: false)) }).count == 1
    }

    /// Other files, but for the person at the desk it is still the same wallpaper.
    mutating func goOn(as old: Wallpaper) { id = old.id; name = old.name; favorite = old.favorite; never = old.never }
}

/// "Apple-Park-Black-Mac-BasicAppleGuy" -> "Apple Park Black". A name with spaces was typed by a person and stays.
public func niceName(_ file: String) -> String {
    guard !file.contains(" ") else { return file }
    var words = file.split(whereSeparator: { "-_".contains($0) }).map(String.init)
    let noise = /(?i)mac|basicappleguy|[4568]k|\d{3,5}x\d{3,5}/
    if let i = words.firstIndex(where: { $0.wholeMatch(of: noise) != nil }), i > 0 { words.removeSubrange(i...) }
    let name = words.map { word in
        word.replacingOccurrences(of: "(?<=[a-z0-9])(Mac|[4568]K)$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?<=[a-z]{2})(?=[A-Z0-9])", with: " ", options: .regularExpression)
    }.filter { !$0.isEmpty }.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    return name.isEmpty ? file : name
}
