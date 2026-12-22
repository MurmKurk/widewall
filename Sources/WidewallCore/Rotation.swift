import Foundation

public enum Interval: String, Codable, CaseIterable, Sendable {
    case off, m5, m15, m30, h1, h3, daily0700, atLogin

    public var label: String {
        switch self {
        case .off: "Off"
        case .m5: "Every 5 minutes"
        case .m15: "Every 15 minutes"
        case .m30: "Every 30 minutes"
        case .h1: "Every hour"
        case .h3: "Every 3 hours"
        case .daily0700: "Every day at 07:00"
        case .atLogin: "At login"
        }
    }
}

public enum Order: String, Codable, Sendable {
    case shuffle, sequential
}

/// Shuffle without repeats: only when everything has been shown it shuffles again.
public struct ShuffleBag: Codable, Hashable, Sendable {
    public var remaining: [UUID] = []
    var last: UUID?
    public init() {}

    /// Decides the next `count` ahead of time, so the hour ruler can show them.
    mutating func fill(_ count: Int, from pool: [UUID], rng: inout some RandomNumberGenerator) {
        let p = Set(pool)
        remaining.removeAll { !p.contains($0) }
        while remaining.count < count, !pool.isEmpty {
            var round = pool.shuffled(using: &rng)
            // Never the same picture twice in a row where two rounds meet.
            if round.count > 1, round[0] == remaining.last ?? last { round.swapAt(0, round.count - 1) }
            remaining += round
        }
    }

    /// The next one is never `avoid` (what is on the desk now), unless there is nothing else.
    mutating func skip(_ avoid: UUID?, from pool: [UUID], rng: inout some RandomNumberGenerator) {
        guard let avoid, pool.count > 1 else { return }
        fill(1, from: pool, rng: &rng)
        // Only this one left: the next round has others.
        if remaining.allSatisfy({ $0 == avoid }) { fill(remaining.count + 1, from: pool, rng: &rng) }
        if remaining.first == avoid, let i = remaining.firstIndex(where: { $0 != avoid }) { remaining.swapAt(0, i) }
    }

    public mutating func next(from pool: [UUID], avoiding current: UUID? = nil, rng: inout some RandomNumberGenerator) -> UUID? {
        fill(1, from: pool, rng: &rng)
        skip(current, from: pool, rng: &rng)
        guard !remaining.isEmpty else { return nil }
        last = remaining.removeFirst()
        return last
    }
}

public struct Rotation: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var items: [UUID]
    /// A whole folder: new files in it join by themselves.
    public var folder: String?
    public var interval: Interval
    public var order: Order
    public var bag: ShuffleBag
    public var cursor: Int

    public init(id: UUID = UUID(), name: String, items: [UUID] = [], folder: String? = nil,
                interval: Interval, order: Order) {
        self.id = id; self.name = name; self.items = items; self.folder = folder
        self.interval = interval; self.order = order; self.bag = ShuffleBag(); self.cursor = 0
    }

    /// The next wallpaper, never `current` when there is another one. `nil` when nothing is left in it.
    public mutating func advance(library: [Wallpaper], avoiding current: UUID? = nil, rng: inout some RandomNumberGenerator) -> UUID? {
        let p = pool(self, library: library)
        guard !p.isEmpty else { return nil }
        switch order {
        case .shuffle:
            return bag.next(from: p, avoiding: current, rng: &rng)
        case .sequential:
            if p.count > 1, p[cursor % p.count] == current { cursor += 1 }
            let id = p[cursor % p.count]
            cursor = (cursor + 1) % p.count
            return id
        }
    }
}

extension Rotation {
    /// What the next `count` changes will show, in order. It really comes in this order.
    public mutating func forecast(_ count: Int, library: [Wallpaper], avoiding current: UUID? = nil, rng: inout some RandomNumberGenerator) -> [UUID] {
        let p = pool(self, library: library)
        guard !p.isEmpty else { return [] }
        switch order {
        case .sequential:
            let start = p.count > 1 && p[cursor % p.count] == current ? cursor + 1 : cursor
            return (0..<count).map { p[(start + $0) % p.count] }
        case .shuffle:
            bag.fill(count, from: p, rng: &rng)
            bag.skip(current, from: p, rng: &rng)
            return Array(bag.remaining.prefix(count))
        }
    }
}

/// What stands on the desk at half past every hour of the coming day. The index is the hour; hours already gone are tomorrow's.
/// `dark` nil (or the same rotation as `light`) means nothing changes when the appearance does.
public func dayPlan(now: Date, current: UUID?, next: Date?, light: inout Rotation?, dark: inout Rotation?, isLight: (Int) -> Bool,
                    library: [Wallpaper], calendar: Calendar = .current, rng: inout some RandomNumberGenerator) -> [UUID?] {
    var out = [UUID?](repeating: current, count: 24)
    let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
    let two = light != nil && dark != nil && light?.id != dark?.id
    // 5 minutes is the shortest interval: 288 changes a day.
    let days = light?.forecast(300, library: library, avoiding: current, rng: &rng) ?? [], nights = dark?.forecast(300, library: library, avoiding: current, rng: &rng) ?? []
    var day = 0, night = 0, shown = current, fire = next
    var bright = isLight(calendar.component(.hour, from: now))

    func change(at time: Date) {
        let useDay = two ? bright : light != nil
        if useDay { if day < days.count { shown = days[day]; day += 1 } } else if night < nights.count { shown = nights[night]; night += 1 }
        fire = (useDay ? light : dark).flatMap { nextFire(after: time, interval: $0.interval, calendar: calendar) }
    }

    for step in 0..<24 {
        let start = hourStart.addingTimeInterval(Double(step) * 3600), hour = calendar.component(.hour, from: start)
        if two, step > 0, isLight(hour) != bright { bright.toggle(); change(at: start) }
        let half = max(now, start.addingTimeInterval(1800))
        while let f = fire, f <= half { change(at: f) }
        out[hour] = shown
        while let f = fire, f < start.addingTimeInterval(3600) { change(at: f) }
    }
    return out
}

/// The wallpapers that take part now: picked one by one or all under the folder, without "never" and without files that are gone.
public func pool(_ r: Rotation, library: [Wallpaper]) -> [UUID] {
    let fm = FileManager.default
    func usable(_ w: Wallpaper) -> Bool {
        !w.never && w.files.values.allSatisfy { fm.fileExists(atPath: $0) }
    }
    if let folder = r.folder {
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        return library.filter { w in usable(w) && w.files.values.contains { $0.hasPrefix(prefix) } }.map(\.id)
    }
    let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    return r.items.compactMap { id in byID[id].flatMap { usable($0) ? $0.id : nil } }
}

/// When the rotation changes again. `nil` = no timer (off, or only at login).
public func nextFire(after date: Date, interval: Interval, calendar: Calendar = .current) -> Date? {
    switch interval {
    case .off, .atLogin: return nil
    case .m5: return date.addingTimeInterval(5 * 60)
    case .m15: return date.addingTimeInterval(15 * 60)
    case .m30: return date.addingTimeInterval(30 * 60)
    case .h1: return date.addingTimeInterval(60 * 60)
    case .h3: return date.addingTimeInterval(3 * 60 * 60)
    case .daily0700:
        return calendar.nextDate(after: date, matching: DateComponents(hour: 7, minute: 0, second: 0), matchingPolicy: .nextTime)
    }
}

/// Light and dark: two places. When only one is chosen, it always counts.
public func activeRotation(settings: Settings, isDark: Bool) -> UUID? {
    isDark ? (settings.darkRotation ?? settings.lightRotation) : (settings.lightRotation ?? settings.darkRotation)
}

extension Rotation {
    // Missing fields (an older version) get their default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id),
                  name: try c.decodeIfPresent(String.self, forKey: .name) ?? "Rotation",
                  items: try c.decodeIfPresent([UUID].self, forKey: .items) ?? [],
                  folder: try c.decodeIfPresent(String.self, forKey: .folder),
                  interval: try c.decodeIfPresent(Interval.self, forKey: .interval) ?? .h1,
                  order: try c.decodeIfPresent(Order.self, forKey: .order) ?? .shuffle)
        bag = try c.decodeIfPresent(ShuffleBag.self, forKey: .bag) ?? ShuffleBag()
        cursor = try c.decodeIfPresent(Int.self, forKey: .cursor) ?? 0
    }
}
