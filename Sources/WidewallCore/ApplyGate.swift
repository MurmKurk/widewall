/// Knows which request to set a wallpaper is the newest. One that was overtaken does not count as set,
/// and putting it back (displays, appearance) uses what was asked, not what happened to finish last.
public struct ApplyGate<T> {
    /// The newest request.
    public private(set) var requested: T?
    /// What really stands there.
    public private(set) var shown: T?
    private var generation = 0
    private var settled = 0
    private var lastStamp = 0
    private var postponed = false

    public init() {}

    public mutating func begin(_ w: T) -> Int {
        generation += 1
        requested = w
        return generation
    }

    public func isLatest(_ token: Int) -> Bool { token == generation }

    /// A request is still on its way.
    public var isBusy: Bool { generation != settled }

    /// Something else was chosen outside Widewall: there is nothing of ours to put back.
    public mutating func letGo() { requested = nil; shown = nil }

    public mutating func finished(_ token: Int, _ w: T) {
        guard isLatest(token) else { return }
        shown = w; settled = token
    }

    /// Failed: back to what really stands there, so putting it back does not try the broken one again and again.
    public mutating func failed(_ token: Int) {
        guard isLatest(token) else { return }
        requested = shown; settled = token
    }

    /// Time stamp for the names of renders: always higher than the last one, also within the same millisecond.
    public mutating func stamp(now: Int) -> Int {
        lastStamp = max(now, lastStamp + 1)
        return lastStamp
    }

    /// Putting it back while a request is on its way would overtake that request. True: not now, `takePostponed()` tells when.
    public mutating func postpone() -> Bool {
        postponed = isBusy
        return postponed
    }

    /// True once, after the request that was on its way.
    public mutating func takePostponed() -> Bool {
        guard postponed, !isBusy else { return false }
        postponed = false
        return true
    }
}
