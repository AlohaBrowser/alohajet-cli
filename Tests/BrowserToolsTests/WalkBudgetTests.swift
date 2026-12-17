import Testing
import Foundation
@testable import BrowserTools
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif

/// ALOHAJET_WALK_BUDGET: the switch, the constant the walker gets, and -- where JavaScriptCore is
/// available -- `walkChildrenInto` / `walkCutLine` sliced out of the shipped walker.
///
/// Measured locally with the real tools: a 342,006-element page (dblp's CVPR 2022 page has 274,957)
/// read empty after 82-96 s per read without the budget and in 2.0-2.3 s with it (the window around
/// the visible area, one line for the 4,489 entries below); a 30,696-element page whose own script
/// slows every getAttribute read empty after 16 s without it and in 7.3 s with it.
@Suite struct WalkBudgetTests {

    @Test func switchIsOffUnlessSet() {
        #expect(!WalkBudget.isEnabled(environment: [:]))
        #expect(WalkBudget.isEnabled(environment: ["ALOHAJET_WALK_BUDGET": "1"]))
    }

    @Test func theWalkerGetsNullWhenOffAndTheBudgetWhenOn() {
        #expect(WalkBudget.scriptLiteral(enabled: false) == "null")
        #expect(WalkBudget.scriptLiteral(enabled: true) == "{ largeElements: 25000, screens: 3, maxMs: 6000 }")
        let script = buildAgentDomTreeScript(highlight: false, focusInteractive: true)
        #expect(script.contains("const WALK_BUDGET = "))
        #expect(script.contains("function walkChildrenInto(descriptor, nodes, walk, xpath, contextPath, dedupe) {"))
        // Every child loop goes through it, so a cut subtree never lands in `children` as an object.
        #expect(!script.contains("const childId = walkNode(child"))
    }

    #if canImport(JavaScriptCore)
    /// Runs `expression` over the sliced helpers with stand-ins for the walker's state. A "child" here
    /// is what `walkNode` returned for it: an id string, null, or `{ walkCut: why }`.
    private func evaluate(_ expression: String) -> JSValue? {
        let script = buildAgentDomTreeScript(highlight: false, focusInteractive: true)
        guard let context = JSContext() else {
            Issue.record("no JSContext")
            return nil
        }
        context.exceptionHandler = { _, exception in
            Issue.record("JS exception: \(exception?.toString() ?? "unknown")")
        }
        context.evaluateScript("""
            const WALK_BUDGET = { largeElements: 25000, screens: 3, maxMs: 6000 };
            let walkCutCount = 0;
            const nodeMap = {};
            const orderedIds = [];
            function alohaIdFor(descriptor) { return "cut-" + walkCutCount; }
            \(sliceJSFunction(named: "walkCutLine", from: script))
            \(sliceJSFunction(named: "walkChildrenInto", from: script))
            function children(results, dedupe) {
              const d = { children: [] };
              walkChildrenInto(d, results, (r) => r, "/body/ul", [], dedupe);
              return d.children.map((id) => nodeMap[id] ? nodeMap[id].text : id);
            }
            """)
        return context.evaluateScript(expression)
    }

    @Test func aRunOfCutSiblingsIsOneLine() {
        let out = evaluate("""
            JSON.stringify(children(["a", null, "b", { walkCut: "below" }, null, { walkCut: "below" }, { walkCut: "below" }], false))
            """)?.toString() ?? ""
        #expect(out.contains("\"a\",\"b\",\"[3 more items below this point not in this read"))
        #expect(out.contains("Scroll down and read the page again"))
    }

    @Test func aCutAboveAndACutBelowAreTwoLines() {
        let out = evaluate("""
            JSON.stringify(children([{ walkCut: "above" }, { walkCut: "above" }, "visible", { walkCut: "below" }], false))
            """)?.toString() ?? ""
        #expect(out.contains("[2 more items above this point"))
        #expect(out.contains("Scroll up"))
        #expect(out.contains("\"visible\""))
        #expect(out.contains("[1 more item below this point"))
    }

    @Test func aWalkOutOfTimeSaysSo() {
        let out = evaluate("""
            JSON.stringify(children(["first", { walkCut: "late" }, { walkCut: "late" }], false))
            """)?.toString() ?? ""
        #expect(out.contains("[2 more items here not read: reading this page took longer than 6 s."))
    }

    /// No cut, no change: the ids in order, the caller's dedupe kept.
    @Test func withoutACutTheChildrenAreAsBefore() {
        #expect(evaluate("JSON.stringify(children(['a', null, 'b', 'a'], false))")?.toString() == "[\"a\",\"b\",\"a\"]")
        #expect(evaluate("JSON.stringify(children(['a', null, 'b', 'a'], true))")?.toString() == "[\"a\",\"b\"]")
    }
    #endif
}
