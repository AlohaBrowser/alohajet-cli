import Foundation
import ToolABI

// MARK: - Wait for the page to answer a click before reading it
//
// A page-changing action (`page_click`, `page_select`, a `page_type` that submits, `page_press_keys`)
// is followed by ``AgentBrowserBridge/settledPage(after:generationBefore:graceMs:pollMs:)``, which
// waits at most 250 ms and only for the URL or the document to change. A filter, a sort or a
// "show more" that fetches its results and re-renders in place changes neither, so the page the
// model gets back is the one from BEFORE the answer arrived: the old list, or a loading state.
// The model then reads stale results, clicks again, or answers from the wrong rows.
//
// The replay runner already settles its own writes on the requests a step starts
// (`PageRequestWatch.swift`: github.com search -- fetch answered at 577 ms, results at 719 ms, a
// DOM-quiet rule alone called the page settled mid-fetch). This is the same rule for the agent's
// own page tools: start a ``PageRequestWatching`` just before the action, and after the usual
// settle wait until no counted request (document / fetch / XHR) is in flight AND the page
// structure has held still for ``quietMs``; a second wave of requests the answer triggers is
// waited for the same way. Bounded by ``ceilingMs`` from the action.
//
// OFF BY DEFAULT. `ALOHAJET_CLICK_SETTLE=1` turns it on. Off, ``begin(_:)`` returns nil and every
// call site is exactly what it was.
public enum ClickSettle {

    public static let environmentKey = "ALOHAJET_CLICK_SETTLE"

    /// The longest the extra wait may run, counted from the action.
    static let ceilingMs: Double = 4000
    /// How long the page structure must hold still once nothing is in flight.
    static let quietMs: Double = 300
    static let pollMs: UInt64 = 100

    public static func isEnabled() -> Bool {
        guard let raw = getenv(environmentKey) else { return false }
        switch String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "yes", "on": return true
        default: return false
        }
    }

    /// Starts the request watch, to be called just BEFORE the action. nil when the switch is off
    /// or the tab cannot be watched; a nil watch makes the settle exactly the old one.
    static func begin(_ tab: CDPTabHandle) async -> PageRequestWatching? {
        guard isEnabled() else { return nil }
        return await tab.startPageRequestWatch()
    }

    /// Waits until `inFlight` reads zero and `fingerprint` has returned the same value for
    /// ``quietMs``, repeating when requests start again, bounded by ``ceilingMs`` since `start`.
    /// A fingerprint the page cannot answer ends the structural wait (nothing to compare).
    static func waitQuiet(
        start: Date,
        inFlight: () -> Int,
        fingerprint: () async -> String?,
        aborted: () -> Bool,
        ceilingMs: Double = ceilingMs,
        quietMs: Double = quietMs,
        pollMs: UInt64 = pollMs,
        now: () -> Date = Date.init,
        pause: (UInt64) async -> Void = { try? await Task.sleep(nanoseconds: $0 * 1_000_000) }
    ) async {
        func elapsedMs() -> Double { now().timeIntervalSince(start) * 1000 }
        func sleep() async { await pause(pollMs) }
        repeat {
            while inFlight() > 0, elapsedMs() < ceilingMs, !aborted() { await sleep() }
            guard var previous = await fingerprint() else { return }
            var unchangedSince = now()
            while elapsedMs() < ceilingMs, !aborted() {
                await sleep()
                if inFlight() > 0 { break }
                guard let current = await fingerprint() else { return }
                if current != previous {
                    previous = current
                    unchangedSince = now()
                } else if now().timeIntervalSince(unchangedSince) * 1000 >= quietMs {
                    return
                }
            }
        } while inFlight() > 0 && elapsedMs() < ceilingMs && !aborted()
    }
}

extension AgentBrowserBridge {
    /// ``settledPage(after:generationBefore:graceMs:pollMs:)``, then -- when `watch` is non-nil --
    /// the wait ``ClickSettle`` describes, and the URL read again (a list that answers a filter
    /// often rewrites the address once its results land). The watch is stopped on the way out.
    func settledPage(after urlBefore: String, generationBefore: String, watch: PageRequestWatching?,
                     startedAt: Date) async -> SettledPage {
        let first = await settledPage(after: urlBefore, generationBefore: generationBefore)
        guard let watch else { return first }
        defer { watch.stop() }
        await ClickSettle.waitQuiet(
            start: startedAt,
            inFlight: { watch.inFlight() },
            fingerprint: { await self.pageFingerprint() },
            aborted: { self.backend.isAborted })
        guard let now = await liveURL() else { return first }
        return SettledPage(url: now, newDocument: first.newDocument)
    }
}
