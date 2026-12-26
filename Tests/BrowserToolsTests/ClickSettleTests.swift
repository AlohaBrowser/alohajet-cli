import Foundation
import Testing
@testable import BrowserTools

// ClickSettle.waitQuiet: the extra wait after a page-changing action. Driven by a scripted
// request count and fingerprint on a virtual clock that advances only when the wait pauses,
// so the timings are exact whatever else the machine is running.

private final class Script: @unchecked Sendable {
    let inFlightUntilMs: Double
    let fingerprintChangesUntilMs: Double
    let fingerprintAnswers: Bool
    let start = Date(timeIntervalSince1970: 0)
    var elapsedMs: Double = 0
    var reads = 0
    init(inFlightUntilMs: Double, fingerprintChangesUntilMs: Double, fingerprintAnswers: Bool = true) {
        self.inFlightUntilMs = inFlightUntilMs
        self.fingerprintChangesUntilMs = fingerprintChangesUntilMs
        self.fingerprintAnswers = fingerprintAnswers
    }
    func now() -> Date { start.addingTimeInterval(elapsedMs / 1000) }
    func pause(_ ms: UInt64) { elapsedMs += Double(ms) }
    func inFlight() -> Int { elapsedMs < inFlightUntilMs ? 1 : 0 }
    func fingerprint() -> String? {
        guard fingerprintAnswers else { return nil }
        reads += 1
        return elapsedMs < fingerprintChangesUntilMs ? "moving-\(reads)" : "still"
    }
}

/// Runs the wait with quiet 100 ms and 20 ms polls; returns the virtual time it took.
private func run(_ script: Script, ceilingMs: Double = 4000) async -> Double {
    await ClickSettle.waitQuiet(
        start: script.start,
        inFlight: { script.inFlight() },
        fingerprint: { script.fingerprint() },
        aborted: { false },
        ceilingMs: ceilingMs, quietMs: 100, pollMs: 20,
        now: { script.now() },
        pause: { script.pause($0) })
    return script.elapsedMs
}

@Test func clickSettleWaitsOutARequestInFlight() async {
    // The github shape: a fetch in flight while the page holds still, then the answer renders.
    let elapsed = await run(Script(inFlightUntilMs: 300, fingerprintChangesUntilMs: 0))
    #expect(elapsed >= 300 + 100)
    #expect(elapsed <= 300 + 100 + 40)
}

@Test func clickSettleWaitsForTheStructureToHoldStill() async {
    let elapsed = await run(Script(inFlightUntilMs: 0, fingerprintChangesUntilMs: 250))
    #expect(elapsed >= 250 + 100 - 20)
    #expect(elapsed <= 250 + 100 + 40)
}

@Test func clickSettleWaitsForASecondWaveOfRequests() async {
    // Requests stop, the page moves, then a second request starts while it is still moving.
    final class Waves: @unchecked Sendable {
        let script = Script(inFlightUntilMs: 100, fingerprintChangesUntilMs: 200)
        func inFlight() -> Int {
            let t = script.elapsedMs
            return (t < 100 || (t >= 160 && t < 400)) ? 1 : 0
        }
    }
    let waves = Waves()
    let s = waves.script
    await ClickSettle.waitQuiet(
        start: s.start, inFlight: { waves.inFlight() }, fingerprint: { s.fingerprint() }, aborted: { false },
        ceilingMs: 4000, quietMs: 100, pollMs: 20, now: { s.now() }, pause: { s.pause($0) })
    #expect(s.elapsedMs >= 400 + 100)
}

@Test func clickSettleCostsOnlyTheQuietWindowWhenNothingHappens() async {
    let elapsed = await run(Script(inFlightUntilMs: 0, fingerprintChangesUntilMs: 0))
    #expect(elapsed >= 100)
    #expect(elapsed <= 140)
}

@Test func clickSettleStopsAtTheCeiling() async {
    // A page that never answers (a long poll the classifier did not recognise) is bounded.
    let elapsed = await run(Script(inFlightUntilMs: 60_000, fingerprintChangesUntilMs: 0), ceilingMs: 300)
    #expect(elapsed >= 300)
    #expect(elapsed <= 340)
}

@Test func clickSettleEndsWhenThePageCannotAnswer() async {
    let elapsed = await run(Script(inFlightUntilMs: 0, fingerprintChangesUntilMs: 0, fingerprintAnswers: false))
    #expect(elapsed == 0)
}

@Test func clickSettleIsOffByDefault() {
    unsetenv(ClickSettle.environmentKey)
    #expect(ClickSettle.isEnabled() == false)
    setenv(ClickSettle.environmentKey, "1", 1)
    #expect(ClickSettle.isEnabled() == true)
    unsetenv(ClickSettle.environmentKey)
}
