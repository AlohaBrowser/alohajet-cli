import Testing
import Foundation
import ToolABI
@testable import BrowserTools

/// ALOHAJET_READ_FILTER_SUMMARY and ALOHAJET_SLIDER_INPUT: the filters trailer built from walked nodes,
/// and the slider receipt.
@Suite(.serialized) struct FilterSummaryTests {

    private func input(_ id: String, type: String, checked: Bool? = nil, value: String? = nil,
                       attrs: [String: String] = [:], text: String? = nil, visible: Bool = true) -> DomNode {
        var a = attrs
        a["type"] = type
        return DomNode(id: id, element: DomElement(tagName: "input", attributes: a),
                       content: DomContent(comprehensiveText: text, inputData: DomInputData(type: type, value: value, checked: checked)),
                       positioning: DomPositioning(isVisible: visible))
    }

    private func label(_ id: String, _ text: String, children: [String]) -> DomNode {
        DomNode(id: id, element: DomElement(tagName: "label", textContent: text),
                content: DomContent(comprehensiveText: text), children: children)
    }

    #if !os(Windows)
    @Test func switchesAreOffUnlessSet() {
        unsetenv(FilterSummary.environmentKey); unsetenv(SliderInput.environmentKey)
        #expect(!FilterSummary.isEnabled())
        #expect(!SliderInput.isEnabled())
        setenv(FilterSummary.environmentKey, "1", 1); setenv(SliderInput.environmentKey, "on", 1)
        #expect(FilterSummary.isEnabled())
        #expect(SliderInput.isEnabled())
        unsetenv(FilterSummary.environmentKey); unsetenv(SliderInput.environmentKey)
    }
    #endif

    /// 515f2e58: the "M.2 2280" checkbox (styled away, its label visible) is listed with its state.
    @Test func checkboxesChipsDropdownsAndSlidersAreListedOnFirst() {
        let nodes: [DomNode] = [
            label("L1", "M.2 2280", children: ["c1"]),
            input("c1", type: "checkbox", checked: false, visible: false),
            label("L2", "New", children: ["c2"]),
            input("c2", type: "checkbox", checked: true, visible: false),
            DomNode(id: "chip", element: DomElement(tagName: "button", attributes: ["aria-pressed": "true"], textContent: "Samsung"),
                    content: DomContent(comprehensiveText: "Samsung")),
            DomNode(id: "sort", element: DomElement(tagName: "select", attributes: ["aria-label": "Sort by"]),
                    content: DomContent(optionData: DomOptionData(options: [
                        DomSelectOption(text: "Best Match", selected: true), DomSelectOption(text: "Price Low to High")]))),
            input("rng", type: "range", value: "40", attrs: ["min": "5", "max": "100", "aria-label": "Distance"]),
            DomNode(id: "p", element: DomElement(tagName: "p", textContent: "Some text")),
        ]
        let out = FilterSummary.trailer(nodes, renderedInto: "view mentions c2 and sort")
        let lines = out.split(separator: "\n").map(String.init)
        #expect(lines.first?.hasPrefix("FILTERS AND SORT ON THIS PAGE") == true)
        #expect(lines[1].contains("[on] New — c2") && !lines[1].contains("not in the view"))
        #expect(lines[2].contains("[on] Samsung — chip") && lines[2].contains("[not in the view above]"))
        #expect(out.contains("dropdown Sort by: Best Match — sort"))
        // A dropdown is named without its options.
        let wrapped = FilterSummary.trailer([
            DomNode(id: "lab", element: DomElement(tagName: "label", textContent: "State AK AL AR"),
                    content: DomContent(comprehensiveText: "State AK AL AR"), children: ["st"]),
            DomNode(id: "st", element: DomElement(tagName: "select", textContent: "AK AL AR"),
                    content: DomContent(comprehensiveText: "AK AL AR", optionData: DomOptionData(options: [
                        DomSelectOption(text: "AK"), DomSelectOption(text: "AL", selected: true), DomSelectOption(text: "AR")]))),
        ], renderedInto: "")
        #expect(wrapped.contains("dropdown State: AL — st"))
        #expect(out.contains("slider Distance: 40 (5–100) — rng"))
        #expect(out.contains("[off] M.2 2280 — c1"))
        #expect(out.firstRange(of: "[on] New")!.lowerBound < out.firstRange(of: "[off] M.2 2280")!.lowerBound, "on first, off last")
        #expect(!out.contains("Some text"))
    }

    @Test func aPageWithoutControlsGetsNoTrailerAndTheListIsBounded() {
        #expect(FilterSummary.trailer([DomNode(id: "p", element: DomElement(tagName: "p", textContent: "x"))], renderedInto: "") == "")
        let many = (0..<50).flatMap { i in [label("l\(i)", "Brand \(i)", children: ["b\(i)"]), input("b\(i)", type: "checkbox", checked: false)] }
        let out = FilterSummary.trailer(many, renderedInto: "")
        #expect(out.split(separator: "\n").count == 1 + FilterSummary.maxLines + 1)
        #expect(out.hasSuffix("(20 more not listed)"))
    }

    @Test func theSliderReceiptSaysWhatTheSliderHolds() throws {
        let set: JSValue = .object([("range", .bool(true)), ("ok", .bool(true)), ("value", .string("50")),
                                    ("min", .number(5)), ("max", .number(100)), ("asked", .number(50))])
        let r = try #require(SliderInput.receipt(alohaId: "rng", set))
        #expect(!r.isError)
        #expect(r.output.hasPrefix("Set slider \"rng\" to 50, range 5–100."))
        let snapped: JSValue = .object([("range", .bool(true)), ("ok", .bool(true)), ("value", .string("100")),
                                        ("min", .number(5)), ("max", .number(100)), ("asked", .number(150))])
        #expect(try #require(SliderInput.receipt(alohaId: "rng", snapped)).output.contains("(asked 150; that is the slider's nearest allowed value)"))
        #expect(SliderInput.receipt(alohaId: "t", .object([("range", .bool(false))])) == nil, "not a slider: page_type as before")
        #expect(SliderInput.receipt(alohaId: "t", nil) == nil)
        let bad: JSValue = .object([("range", .bool(true)), ("ok", .bool(false)), ("why", .string("not a number")),
                                    ("min", .number(0)), ("max", .number(10)), ("value", .string("3"))])
        #expect(try #require(SliderInput.receipt(alohaId: "rng", bad)).isError)
    }

    @Test func theSliderScriptCarriesItsArgumentsAsData() {
        let js = SliderInput.script(alohaId: "a\"b", text: "50 miles</script>")
        #expect(js.contains(#"("a\"b", "50 miles<\/script>", true, false)"#))
        #expect(js.contains("Object.getOwnPropertyDescriptor(win.HTMLInputElement.prototype, 'value').set"))
        #expect(js.contains("n.shadowRoot"), "the slider is looked up through open shadow roots")
        #expect(js.contains("new Event('change', { bubbles: true })"))
        #expect(!js.contains("async function ariaSlider"), "custom sliders only with ALOHAJET_SLIDER_ARIA")
    }

    /// ALOHAJET_SLIDER_ARIA (c801d1c9, Steam's two-handle playtime slider): the routine checked in Chrome on four
    /// mock sliders and on Steam's live one is in the script, keys carry keyCode for jQuery UI, drag is the fallback.
    @Test func aCustomSliderIsSetByKeysThenByDrag() {
        let js = SliderInput.script(alohaId: "h", text: "100", native: false, aria: true)
        #expect(js.contains("async function ariaSlider(el, text)"))
        #expect(js.contains("return ARIA ? await ariaSlider(el, text) : { range: false };"))
        #expect(js.contains("Object.defineProperty(ev, 'keyCode'"), "older widget libraries read keyCode only")
        #expect(js.contains("new PointerEvent(type, init)"), "a slider that ignores keys is dragged")
        #expect(js.hasSuffix(#"("h", "100", false, true)"#))
    }

    @Test func theReceiptSaysHowACustomSliderWasSet() throws {
        let keys: JSValue = .object([("range", .bool(true)), ("aria", .bool(true)), ("ok", .bool(true)), ("value", .number(100)),
                                     ("min", .number(0)), ("max", .number(100)), ("asked", .number(100)), ("via", .string("keyboard"))])
        #expect(try #require(SliderInput.receipt(alohaId: "h", keys)).output.hasPrefix("Set slider \"h\" to 100 with the keyboard, range 0–100."))
        let drag: JSValue = .object([("range", .bool(true)), ("aria", .bool(true)), ("ok", .bool(true)), ("value", .number(42)),
                                     ("min", .number(0)), ("max", .number(50)), ("asked", .number(42)), ("via", .string("drag"))])
        #expect(try #require(SliderInput.receipt(alohaId: "c", drag)).output.contains("to 42 by dragging its handle, range 0–50."))
    }

    #if !os(Windows)
    @Test func theFilterListSaysACustomSliderCanBeTypedOnlyWithTheSwitch() {
        let handle = DomNode(id: "h", element: DomElement(tagName: "span", attributes: [
            "role": "slider", "aria-label": "Playtime", "aria-valuenow": "0", "aria-valuemin": "0", "aria-valuemax": "100"]))
        unsetenv(SliderInput.ariaEnvironmentKey)
        #expect(FilterSummary.trailer([handle], renderedInto: "").contains("slider Playtime: 0 (0–100) — h"))
        #expect(!FilterSummary.trailer([handle], renderedInto: "").contains("page_type"))
        setenv(SliderInput.ariaEnvironmentKey, "1", 1)
        #expect(FilterSummary.trailer([handle], renderedInto: "").contains("slider Playtime: 0 (0–100); set it with page_type text=<number> — h"))
        unsetenv(SliderInput.ariaEnvironmentKey)
    }
    #endif
}
