import Foundation
import ToolABI

// MARK: - One page walk, used in every place that needs it (ALOHAJET_ONE_WALK)
//
// A page read is ONE synchronous `Runtime.evaluate` of the DOM walker. On most pages it takes 1-2.5 s;
// on a page whose own scripts hook DOM getters (FedEx's rate page once both addresses are filled: a
// stack trace captured on every hooked access) it took 27-31 s locally. The 15 s read deadline only
// stops WAITING for it: the walk runs on in the page, and while it runs the page answers nothing.
//
// The step tracer made that permanent. After every tool call it took its own walk of the page the tool
// had just read (and the full accessibility tree), abandoned after 5 s but never stopped in the page,
// so a second ~30 s walk queued behind the first and the page was never idle again. Measured on the
// local FedEx repro with the real tools, after the destination pick:
//
//                           tracer walks too    tracer reuses the tool's page
//   each manage_tabs read   40-42 s             29-30 s
//   page between steps      busy throughout     answers
//   page_navigate goto      35 s                11 s
//   step screenshot         27-29 s late        0.3-0.5 s
//
// With the switch on:
//   * a walk asked for while the same walk is still running on the tab JOINS it instead of queuing a
//     second one behind it (``AgentDOMService/getDOM(highlight:focusInteractive:signal:)``);
//   * the step tracer takes the page from the tool's own result when the result carries one
//     (``pageMarkdown(in:)``), does not walk again after a read that already ran out of time
//     (``pageReadTimedOut(in:)``), takes the screenshot on its own
//     (``StepTraceTab/captureTraceScreenshot()``), and skips the accessibility tree.
//
// OFF BY DEFAULT. `ALOHAJET_ONE_WALK=1` turns it on; off, every caller walks as before.

public nonisolated enum OneWalk {

    public static let environmentKey = "ALOHAJET_ONE_WALK"

    public static func isEnabled(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        guard let raw = environment[environmentKey]?.trimmingCharacters(in: .whitespaces).lowercased() else {
            return false
        }
        return ["1", "true", "yes", "on"].contains(raw)
    }

    static let pageOpenTag = "<interactive_page_markdown>\n"
    static let pageCloseTag = "\n</interactive_page_markdown>"

    /// The page markdown a tool result carries (what ``wrapInteractivePageMarkdown(_:)`` wrapped): the
    /// LAST one when there are several, since that is the page the action left behind. Nil when the
    /// result carries no page or an empty one.
    public static func pageMarkdown(in output: String) -> String? {
        guard let open = output.range(of: pageOpenTag, options: .backwards) else { return nil }
        let rest = output[open.upperBound...]
        guard let close = rest.range(of: pageCloseTag) else { return nil }
        let page = String(rest[..<close.lowerBound])
        return page.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : page
    }

    /// Whether the tool's own page read ran out of time (`(Interactive markdown empty: operation
    /// exceeded deadline ...)`): the walk may still be running in the page, and another one would only
    /// queue behind it.
    public static func pageReadTimedOut(in output: String) -> Bool {
        guard let note = output.range(of: "(Interactive markdown empty:") else { return false }
        let tail = output[note.upperBound...].prefix(200)
        return tail.contains("exceeded deadline")
    }
}

/// One tab's walk in flight. A walk asked for while the same walk (the same script) is still running
/// would only queue behind it in the page -- the walk is one synchronous evaluate -- so the second
/// caller gets the first walk's task and waits for its result instead. A caller that gives up stops
/// waiting; the walk itself runs to its own deadline, as it always did. Main-actor, like the service.
final class WalkGate {
    private var inFlight: (script: String, token: Int, task: Task<JSValue, Error>)?
    private var nextToken = 0

    /// Whether a walk is running now.
    var isWalking: Bool { inFlight != nil }

    /// The running walk of `script`, or a new one that `run` performs.
    func walk(_ script: String, _ run: @escaping @Sendable () async throws -> JSValue) -> Task<JSValue, Error> {
        if let running = inFlight, running.script == script { return running.task }
        nextToken += 1
        let token = nextToken
        let task = Task<JSValue, Error> { [weak self] in
            defer { if self?.inFlight?.token == token { self?.inFlight = nil } }
            return try await run()
        }
        inFlight = (script, token, task)
        return task
    }
}
