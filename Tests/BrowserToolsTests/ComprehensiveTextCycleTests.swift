import Testing
import Foundation

#if canImport(JavaScriptCore)
import JavaScriptCore
@testable import BrowserTools

/// `getComprehensiveText`, sliced verbatim out of the shipped walker, around a stand-in for the
/// computation it guards.
///
/// The walker follows aria-labelledby / aria-describedby (and shadow children) recursively and
/// caches an element's text only when it finishes, so a reference cycle recursed until the stack
/// overflowed. FedEx's rate page has one -- input#package-details__quantity-0 names its own id --
/// and every level read a field value the page hooks with a full stack capture: 27-31 s per walk
/// there, 1.9-2.2 s with the guard, the same text for all 5,428 nodes.
@Suite struct ComprehensiveTextCycleTests {

    private var guardSource: String {
        let script = buildAgentDomTreeScript(highlight: false, focusInteractive: true)
        return sliceJSFunction(named: "getComprehensiveText", from: script)
    }

    /// Runs `expression` with the guard over a stand-in computation: an element's text is its
    /// `name`, then the text of each element it `refs`, as the walker adds a referenced label's.
    private func evaluate(_ setup: String, _ expression: String) -> JSValue? {
        guard let context = JSContext() else {
            Issue.record("no JSContext")
            return nil
        }
        context.exceptionHandler = { _, exception in
            Issue.record("JS exception: \(exception?.toString() ?? "unknown")")
        }
        context.evaluateScript("""
            var computed = 0;
            const comprehensiveTextCache = new WeakMap();
            const comprehensiveTextActive = new Set();
            function computeComprehensiveText(element) {
              computed++;
              const parts = [element.name];
              for (const ref of element.refs || []) parts.push(getComprehensiveText(ref));
              const text = parts.filter(Boolean).join(" ");
              comprehensiveTextCache.set(element, text);
              return text;
            }
            \(guardSource)
            \(setup)
            """)
        return context.evaluateScript(expression)
    }

    @Test func theShippedWalkerGuardsTheComputation() {
        let script = buildAgentDomTreeScript(highlight: false, focusInteractive: true)
        #expect(script.contains("const comprehensiveTextActive = new Set();"))
        #expect(guardSource.contains("computeComprehensiveText(element)"))
        #expect(script.contains("function computeComprehensiveText(element) {"))
    }

    /// FedEx's shape: a field whose aria-describedby is its own id.
    @Test func anElementThatReferencesItselfIsReadOnce() {
        let text = evaluate("const field = { name: 'Quantity' }; field.refs = [field];",
                            "getComprehensiveText(field)")
        #expect(text?.toString() == "Quantity")
        #expect(evaluate("const field = { name: 'Quantity' }; field.refs = [field];",
                         "getComprehensiveText(field); computed")?.toInt32() == 1)
    }

    @Test func aLongerLoopEndsWhereItStarted() {
        let setup = "const a = { name: 'A' }, b = { name: 'B' }, c = { name: 'C' }; a.refs = [b]; b.refs = [c]; c.refs = [a];"
        #expect(evaluate(setup, "getComprehensiveText(a)")?.toString() == "A B C")
    }

    /// No cycle, no change: a chain reads as it always did, and a finished element comes from the
    /// cache.
    @Test func aChainWithoutACycleReadsAsBefore() {
        let setup = "const label = { name: 'Destination ZIP' }; const input = { name: '90028', refs: [label] };"
        #expect(evaluate(setup, "getComprehensiveText(input)")?.toString() == "90028 Destination ZIP")
        #expect(evaluate(setup, "getComprehensiveText(input); getComprehensiveText(input); getComprehensiveText(label); computed")?.toInt32() == 2)
    }

    /// The guard lets go of an element once it is computed, so a later walk of the same element
    /// (a fresh cache) computes it again.
    @Test func theGuardIsReleasedAfterEachElement() {
        let setup = "const field = { name: 'Weight' };"
        #expect(evaluate(setup, "getComprehensiveText(field); comprehensiveTextActive.size")?.toInt32() == 0)
    }
}
#endif
