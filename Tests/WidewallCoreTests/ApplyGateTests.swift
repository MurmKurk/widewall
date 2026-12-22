import Testing
@testable import WidewallCore

@Test func overtakenApplyIsNotLatest() {
    var g = ApplyGate<String>()
    let b = g.begin("B")
    let c = g.begin("C")
    #expect(!g.isLatest(b))
    #expect(g.isLatest(c))
    #expect(g.requested == "C")
}

@Test func reapplyUsesWhatWasAskedNotWhatFinished() {
    var g = ApplyGate<String>()
    let a = g.begin("A"); g.finished(a, "A")
    _ = g.begin("B")              // still busy
    #expect(g.requested == "B")   // a display change has to set B, not A
    #expect(g.shown == "A")
}

@Test func failedApplyFallsBackToWhatIsShown() {
    var g = ApplyGate<String>()
    let a = g.begin("A"); g.finished(a, "A")
    let b = g.begin("B"); g.failed(b)
    #expect(g.requested == "A")
}

@Test func stampsNeverRepeat() {
    var g = ApplyGate<String>()
    let s1 = g.stamp(now: 1000), s2 = g.stamp(now: 1000), s3 = g.stamp(now: 999)
    #expect(s1 == 1000 && s2 == 1001 && s3 == 1002)
}

/// Only between asking and finishing: what is chosen elsewhere in that time is older than the request.
@Test func knowsWhenARequestIsOnItsWay() {
    var g = ApplyGate<String>()
    #expect(!g.isBusy)
    let a = g.begin("A")
    #expect(g.isBusy)
    let b = g.begin("B"); g.finished(a, "A")
    #expect(g.isBusy)
    g.finished(b, "B")
    #expect(!g.isBusy)
    g.failed(g.begin("C"))
    #expect(!g.isBusy)
}

@Test func lettingGoLeavesNothingToPutBack() {
    var g = ApplyGate<String>()
    g.finished(g.begin("A"), "A")
    g.letGo()
    #expect(g.requested == nil && g.shown == nil)
}

/// A Space, display or appearance that changes while a request is on its way must not overtake that request.
@Test func puttingItBackWaitsForTheRequestOnItsWay() {
    var g = ApplyGate<String>()
    let idle = g.postpone(), nothing = g.takePostponed()
    #expect(!idle && !nothing)
    let a = g.begin("A"), busy = g.postpone(), early = g.takePostponed()
    #expect(busy && !early)
    let b = g.begin("B"); g.finished(a, "A")
    let overtaken = g.takePostponed()
    g.finished(b, "B")
    let after = g.takePostponed(), once = g.takePostponed()
    #expect(!overtaken && after && !once)
}
