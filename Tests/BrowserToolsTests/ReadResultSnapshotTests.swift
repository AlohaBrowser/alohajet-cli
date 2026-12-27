import Foundation
import Testing
import ToolABI
@testable import BrowserTools

// What a read result carries beside the markdown the model is shown: the whole page before any
// cap, and the form-field trailer alone.

@Suite("the read result's whole page and form-field trailer")
@MainActor
struct ReadResultSnapshotTests {

    /// Re-marking a trailer against another view gives exactly the trailer built against it.
    @Test func remarkingATrailerMatchesBuildingItAgainstTheNewView() {
        func field(_ id: String, _ tag: String, _ name: String) -> DomNode {
            DomNode(
                id: id,
                element: DomElement(tagName: tag, attributes: ["name": name]),
                interactivity: DomInteractivity(isInteractive: true, isInput: true, isHighlighted: true),
                positioning: DomPositioning(isVisible: true))
        }
        let nodes = [field("3f5c-0001", "input", "title"), field("3f5c-0002", "textarea", "body"), field("3f5c-0003", "input", "tags")]
        let first = "input {aloha-id=\"3f5c-0001\" input}\ntextarea {aloha-id=\"3f5c-0002\" textarea}"
        let second = "only {aloha-id=\"3f5c-0003\" input} here"
        let built = AgentDOMService.formFieldTrailer(nodes, renderedInto: first)
        #expect(AgentDOMService.remarkFormFieldTrailer(built, against: second)
            == AgentDOMService.formFieldTrailer(nodes, renderedInto: second))
        #expect(AgentDOMService.remarkFormFieldTrailer(built, against: first) == built)
        #expect(AgentDOMService.remarkFormFieldTrailer("", against: second) == "")
    }

    /// Through the real DOM service and the CDP snapshotting that maps its result across the
    /// module boundary: the whole page comes back without the trailer, and the trailer alone.
    @Test func theCDPReadReturnsThePageAndTheTrailerApart() async throws {
        let fixture = try await makePageToolsCDPFixture()
        fixture.cdp.domTreeReply = [
            .object([
                ("id", .string("root")), ("nodeType", .string("element")),
                ("element", .object([("tagName", .string("body")), ("attributes", .object([]))])),
                ("content", .object([("comprehensiveText", .string("Order lookup"))])),
                ("interactivity", .object([("isInteractive", .bool(false))])),
                ("positioning", .object([("isInViewport", .bool(true)), ("isVisible", .bool(true))])),
                ("children", .array([.string("title-1"), .string("7f00-ord1")])),
            ]),
            .object([
                ("id", .string("title-1")), ("nodeType", .string("element")),
                ("element", .object([("tagName", .string("h1")), ("attributes", .object([])), ("textContent", .string("Order lookup"))])),
                ("content", .object([("comprehensiveText", .string("Order lookup"))])),
                ("interactivity", .object([("isInteractive", .bool(false))])),
                ("positioning", .object([("isInViewport", .bool(true)), ("isVisible", .bool(true))])),
                ("children", .array([])),
            ]),
            .object([
                ("id", .string("7f00-ord1")), ("nodeType", .string("element")),
                ("element", .object([
                    ("tagName", .string("input")),
                    ("attributes", .object([("aloha-id", .string("7f00-ord1")), ("type", .string("text")), ("name", .string("order"))])),
                ])),
                ("interactivity", .object([("isInteractive", .bool(true)), ("isInput", .bool(true))])),
                ("positioning", .object([("isInViewport", .bool(true)), ("isVisible", .bool(true))])),
                ("children", .array([])),
            ]),
        ]
        let tab = try #require(fixture.tabsService.window?.tabs.tab(fixture.tabId))
        _ = try await tab.wake(nil)
        let dom = try #require(tab.agentDOM)
        let result = try await dom.getInteractMarkdown(false, false, serializeOptions: DomSerializeOptions(), signal: nil)
        await fixture.client.close()
        #expect(result.formFieldTrailer.hasPrefix("FORM FIELDS ON THIS PAGE"), "\(result.markdown)")
        #expect(result.formFieldTrailer.contains("7f00-ord1 (order) input"))
        #expect(!result.snapshotMarkdown.contains("FORM FIELDS"))
        #expect(result.snapshotMarkdown.contains("Order lookup"))
        #expect(result.markdown == result.snapshotMarkdown + "\n" + result.formFieldTrailer)
    }
}
