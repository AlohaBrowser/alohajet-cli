import Foundation
import Testing
import ToolABI
@testable import BrowserTools

// A PDF has no DOM, so the interactive read of a PDF tab is empty. A browser that has
// `HeadlessExperimental.getPdfText` (AlohaBrowser Headless) hands back the document's text,
// and the read carries it; one that answers `-32601` (upstream Chromium, Chrome for Testing)
// leaves the agent a sentence saying so instead of an empty page.

private func frame(_ id: String, _ url: String, mimeType: String, children: [JSValue] = []) -> JSValue {
    var node: [(String, JSValue)] = [
        ("frame", .object([("id", .string(id)), ("url", .string(url)), ("mimeType", .string(mimeType))]))
    ]
    if !children.isEmpty { node.append(("childFrames", .array(children))) }
    return .object(node)
}

private func pdfText(_ pages: [String], title: String? = nil) -> MockCDP.PdfTextReply {
    var result: [(String, JSValue)] = [
        ("pageCount", .number(Double(pages.count))), ("pages", .array(pages.map { .string($0) }))
    ]
    if let title { result.append(("title", .string(title))) }
    return .text(.object(result))
}

@MainActor private final class PdfReadSession: ChatModeSession {
    var active: String?
    func sessionNetworkDir() -> String? { nil }
    func registerNetworkRecordingTab(_ tab: TabHandle) {}
    func unregisterNetworkRecordingTab(_ tabId: String) {}
    func setActiveBrowserTab(_ tabId: String?) { active = tabId }
    func getActiveBrowserTabId() -> String? { active }
    func clearActiveBrowserTabIfMatches(_ tabId: String) { if active == tabId { active = nil } }
}

@MainActor
private func handle(_ fixture: PageToolsCDPFixture) throws -> CDPTabHandle {
    try #require(fixture.tabsService.window!.tabs.tab(fixture.tabId) as? CDPTabHandle)
}

@Suite("PDF text in the read") @MainActor struct PdfTextReadTests {
    @Test func aPageWithNoPdfAddsNothingAndAsksForNoText() async throws {
        let fixture = try await makePageToolsCDPFixture()
        defer { Task { await fixture.client.close() } }
        fixture.cdp.frameTreeReply = frame("F1", "https://example.com/", mimeType: "text/html")

        #expect(try await handle(fixture).pdfTextSection() == nil)
        #expect(!fixture.cdp.received("HeadlessExperimental.getPdfText"))
    }

    @Test func aTabShowingAPdfReadsItsTextPageByPage() async throws {
        let fixture = try await makePageToolsCDPFixture()
        defer { Task { await fixture.client.close() } }
        fixture.cdp.frameTreeReply = frame("F1", "https://example.com/r.pdf", mimeType: "application/pdf")
        fixture.cdp.pdfTextReplies["F1"] = pdfText(["Revenue\n", "  grew 12.4 percent  "], title: "Q3 report")

        let section = try #require(try await handle(fixture).pdfTextSection())

        #expect(section == """
            PDF document, 2 pages, title: Q3 report:
            --- page 1 ---
            Revenue
            --- page 2 ---
            grew 12.4 percent
            """)
        #expect(fixture.cdp.commands(for: "HeadlessExperimental.getPdfText").map { $0.params["frameId"]?.stringValue } == ["F1"])
    }

    @Test func aPdfInAnIframeIsNamedByItsAddress() async throws {
        let fixture = try await makePageToolsCDPFixture()
        defer { Task { await fixture.client.close() } }
        fixture.cdp.frameTreeReply = frame("F1", "https://example.com/contract", mimeType: "text/html", children: [
            frame("F2", "https://example.com/files/agreement", mimeType: "application/pdf")
        ])
        fixture.cdp.pdfTextReplies["F2"] = pdfText(["Monthly fee 17,950.00 USD"])

        let section = try #require(try await handle(fixture).pdfTextSection())

        #expect(section.hasPrefix("PDF document in an iframe (https://example.com/files/agreement), 1 page:"))
        #expect(section.contains("Monthly fee 17,950.00 USD"))
    }

    @Test func aPageWithoutATextLayerSaysItIsScanned() async throws {
        let fixture = try await makePageToolsCDPFixture()
        defer { Task { await fixture.client.close() } }
        fixture.cdp.frameTreeReply = frame("F1", "https://example.com/scan.pdf", mimeType: "application/pdf")
        fixture.cdp.pdfTextReplies["F1"] = pdfText(["", "text"])

        let section = try #require(try await handle(fixture).pdfTextSection())

        #expect(section.contains("--- page 1 ---\n(no text layer: a scanned page)\n--- page 2 ---\ntext"))
    }

    @Test func aBrowserWithoutTheMethodSaysItCannotExtract() async throws {
        let fixture = try await makePageToolsCDPFixture()
        defer { Task { await fixture.client.close() } }
        fixture.cdp.frameTreeReply = frame("F1", "https://example.com/contract", mimeType: "text/html", children: [
            frame("F2", "https://example.com/a.pdf", mimeType: "application/pdf"),
            frame("F3", "https://example.com/b.pdf", mimeType: "application/pdf"),
        ])
        fixture.cdp.methodsNotImplemented = ["HeadlessExperimental.getPdfText"]

        let section = try #require(try await handle(fixture).pdfTextSection())

        #expect(section == "PDF document in an iframe (https://example.com/a.pdf): this browser cannot extract the text of a PDF")
        #expect(fixture.cdp.commands(for: "HeadlessExperimental.getPdfText").count == 1)
    }

    @Test func aPdfTheBrowserCannotReadSaysWhyAndTheNextIsStillRead() async throws {
        let fixture = try await makePageToolsCDPFixture()
        defer { Task { await fixture.client.close() } }
        fixture.cdp.frameTreeReply = frame("F1", "https://example.com/", mimeType: "text/html", children: [
            frame("F2", "https://example.com/locked.pdf", mimeType: "application/pdf"),
            frame("F3", "https://example.com/open.pdf", mimeType: "application/pdf"),
        ])
        fixture.cdp.pdfTextReplies["F2"] = .error(code: -32000, message: "The PDF is password-protected")
        fixture.cdp.pdfTextReplies["F3"] = pdfText(["open text"])

        let section = try #require(try await handle(fixture).pdfTextSection())

        #expect(section.contains("PDF document in an iframe (https://example.com/locked.pdf): its text could not be read (The PDF is password-protected)"))
        #expect(section.contains("open text"))
    }

    @Test func theManageTabsReadCarriesThePdfText() async throws {
        let fixture = try await makePageToolsCDPFixture()
        defer { Task { await fixture.client.close() } }
        fixture.cdp.frameTreeReply = frame("F1", "https://example.com/r.pdf", mimeType: "application/pdf")
        fixture.cdp.pdfTextReplies["F1"] = pdfText(["Revenue grew 12.4 percent"])
        let services = NativeToolServices(tabsService: fixture.tabsService, session: PdfReadSession())

        let result = try await ManageTabsExecutorTool().execute(
            .object(["action": .string("read"), "tab_id": .string(fixture.tabId)]),
            makePageToolContext(services: services))

        #expect(result.isError != true)
        #expect(result.output.contains("PDF document, 1 page:\n--- page 1 ---\nRevenue grew 12.4 percent"))
    }
}

@Suite("PDF text rendering") struct PdfTextRenderingTests {
    private func result(_ pages: [String]) -> JSValue {
        .object([("pageCount", .number(Double(pages.count))), ("pages", .array(pages.map { .string($0) }))])
    }

    @Test func theBudgetCutsAPageAndNamesThePagesNotShown() {
        var budget = 5
        let text = renderPdfText(result(["abcdefgh", "two", "three"]), label: "PDF document", budget: &budget)

        #expect(text == """
            PDF document, 3 pages:
            --- page 1 ---
            abcde
            (page 1 cut here)
            (text cut here: pages 2–3 not shown)
            """)
        #expect(budget == 0)
    }

    @Test func aPageThatFitsExactlyIsNotMarkedCut() {
        var budget = 3
        let text = renderPdfText(result(["one", "two"]), label: "PDF document", budget: &budget)

        #expect(text == "PDF document, 2 pages:\n--- page 1 ---\none\n(text cut here: page 2 not shown)")
    }

    @Test func aSinglePageIsCountedInTheSingular() {
        var budget = 100
        #expect(renderPdfText(result(["x"]), label: "PDF document", budget: &budget).hasPrefix("PDF document, 1 page:"))
    }

    @Test func pdfFramesAreFoundAtAnyDepthInTreeOrder() {
        let tree = frame("A", "a", mimeType: "application/pdf", children: [
            frame("B", "b", mimeType: "text/html", children: [frame("C", "c", mimeType: "application/pdf")]),
            frame("D", "d", mimeType: "application/pdf"),
        ])
        #expect(pdfFrames(in: tree, isMain: true) == [
            PdfFrame(id: "A", url: "a", isMain: true),
            PdfFrame(id: "C", url: "c", isMain: false),
            PdfFrame(id: "D", url: "d", isMain: false),
        ])
    }
}
