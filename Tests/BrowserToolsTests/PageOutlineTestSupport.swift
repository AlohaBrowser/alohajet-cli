import Foundation
import Testing
import ToolABI
@testable import BrowserTools

// Fakes for the read path with page outlines on and for the two snapshot tools: a page whose
// markdown the test sets, on a tab in a tabs model with no browser behind it.

/// A page whose read returns what the test says: the markdown the model would be shown, the whole
/// page before any cap, and the form-field trailer. `separated: false` is a conformer that knows
/// nothing of the last two.
@MainActor final class ScriptedPage: AgentDOMSnapshotting {
    var markdown: String
    var snapshot: String
    var trailer: String
    var separated: Bool
    private(set) var reads = 0

    init(markdown: String, snapshot: String? = nil, trailer: String = "", separated: Bool = true) {
        self.markdown = markdown
        self.snapshot = snapshot ?? markdown
        self.trailer = trailer
        self.separated = separated
    }

    /// A page shown whole: what `getInteractMarkdown` returns when no cap cut it.
    convenience init(page: String, trailer: String = "") {
        self.init(markdown: trailer.isEmpty ? page : page + "\n" + trailer, snapshot: page, trailer: trailer)
    }

    func getInteractMarkdown(_ includeScreenshot: Bool, _ b: Bool, includeUrls: Bool) async throws -> ToolABI.InteractMarkdownResult {
        reads += 1
        guard separated else { return ToolABI.InteractMarkdownResult(markdown: markdown, screenshot: nil, diagnostics: .init()) }
        return ToolABI.InteractMarkdownResult(
            markdown: markdown, screenshot: nil, diagnostics: .init(),
            snapshotMarkdown: snapshot, formFieldTrailer: trailer)
    }
}

/// A tab that changes its id when it is first woken, as a tab this session opened does when the
/// read attaches it, and that answers the fingerprint probe with whatever the test set.
@MainActor final class ScriptedTab: TabHandle, PageFingerprintReading {
    var id: String
    private let attachedId: String?
    var title: String? = "Catalog"
    var url = "https://shop.example/catalog"
    let attribution: TabAttribution
    let tabType = "website"
    var faviconUrl: String? { nil }
    let page: ScriptedPage
    var fingerprint: String? = "7f00|900|https://shop.example/catalog|40:1a2b"

    init(id: String, attachedId: String? = nil, owner: String, page: ScriptedPage) {
        self.id = id
        self.attachedId = attachedId
        self.attribution = TabAttribution(owner: .chat(owner))
        self.page = page
    }

    var agentDOM: AgentDOMSnapshotting? { page }
    func wake(_ signal: AbortSignal?) async throws -> WakeResult {
        if let attachedId { id = attachedId }
        return WakeResult(ok: true)
    }
    func viewportBounds() -> TabViewportBounds? { nil }
    func startNetworkRecording(logPath: String) {}
    func currentPageFingerprint(_ signal: AbortSignal?) async -> String? { fingerprint }
}

@MainActor final class ScriptedTabs: TabsModel {
    var handles: [ScriptedTab] = []
    var activeTabId: String?
    /// The page a tab opened by `manage_tabs open` shows.
    var openedPage: ScriptedPage?
    func setActiveTabId(_ id: String?) { activeTabId = id }
    var tabsById: [String: TabHandle] { Dictionary(uniqueKeysWithValues: handles.map { ($0.id, $0) }) }
    var orderedTabs: [TabHandle] { handles }
    func tab(_ id: String) -> TabHandle? { handles.first { $0.id == id } }
    /// A tab with a provisional id that its first wake replaces, as a real open's does.
    func createTab(_ spec: TabCreateSpec) -> TabHandle {
        guard let openedPage, case let .chat(owner) = spec.owner else { fatalError("not used") }
        let tab = ScriptedTab(id: "tab-opened-\(handles.count)", attachedId: "TARGET-OPENED-\(handles.count)",
                              owner: owner, page: openedPage)
        tab.url = spec.url
        handles.append(tab)
        return tab
    }
    func closeTab(_ id: String, skipConfirm: Bool) async { handles.removeAll { $0.id == id } }
    func getTabContext(windowId: String, tab: TabHandle, signal: AbortSignal?) async throws -> TabReadContext? { nil }
}

@MainActor final class ScriptedWindow: TabsWindow, TabsService {
    let id = "window"
    let model = ScriptedTabs()
    var tabs: TabsModel { model }
    var window: TabsWindow? { self }
}

@MainActor final class ScriptedSession: ChatModeSession {
    var active: String?
    func sessionNetworkDir() -> String? { nil }
    func registerNetworkRecordingTab(_ tab: TabHandle) {}
    func unregisterNetworkRecordingTab(_ tabId: String) {}
    func setActiveBrowserTab(_ tabId: String?) { active = tabId }
    func getActiveBrowserTabId() -> String? { active }
    func clearActiveBrowserTabIfMatches(_ tabId: String) { if active == tabId { active = nil } }
}

/// One browser, one tab, one session id of its own -- the store is process-wide and these tests
/// run side by side. The tab is the session's own, so it may close it.
@MainActor struct OutlineRig {
    let sessionId: String
    let window = ScriptedWindow()
    let session = ScriptedSession()
    let tab: ScriptedTab

    init(page: ScriptedPage, id: String = "TAB-1", attachedId: String? = nil) {
        let scope = "outline-\(UUID().uuidString)"
        sessionId = scope
        tab = ScriptedTab(id: id, attachedId: attachedId, owner: scope, page: page)
        window.model.handles = [tab]
    }

    func actionContext(outline: Bool, codeBlocks: Bool = false) -> ManageTabsActionContext {
        ManageTabsActionContext(
            sessionId: sessionId, toolCallId: "call-1", session: session, abortSignal: nil,
            webExtractionOptions: AgentWebExtractionOptions(pageOutline: outline, codeBlocks: codeBlocks))
    }

    func toolContext(outline: Bool = true) -> ToolExecutionContext {
        session.active = tab.id
        return ToolExecutionContext(
            sessionId: sessionId, toolCallId: "call-2", signal: AbortSignal(), mode: .foreground, turnId: nil,
            session: PageToolsNoopExecutorSession(), isBackground: { false }, getSandbox: { nil }, env: [:],
            services: NativeToolServices(
                tabsService: window, session: session,
                webExtractionOptions: AgentWebExtractionOptions(pageOutline: outline)),
            suspend: { _ in nil })
    }

    func read(outline: Bool, codeBlocks: Bool = false) async -> String {
        let result = await manageTabsRead(tab.id, window, actionContext(outline: outline, codeBlocks: codeBlocks), false)
        return result.output ?? ""
    }

    var stored: PageSnapshot? { pageSnapshotStore.snapshot(scope: sessionId, tabId: tab.id) }
}

let interactiveViewParagraph = "Interactive view: the page rendered as structural markdown — # headings, - list items, [text](href) links, | a | b | table rows, and plain paragraphs. Content is clean and id-free; every actionable element (link, button, input, select, landmark) carries a trailing {aloha-id=\"ID\" tag} marker. Use that id with page_click, page_type, page_select and get_text; to act on a row or a card, use the id on its own link or button trailer. The page tools address the tab currently in use — manage_tabs open and manage_tabs use both set it. Cross-origin iframe internals (payment widgets, embedded auth) cannot be inspected and carry no inner ids; do not read payment values back out."

let outlineModeSentence = " This page was too long to show whole, so below is its outline and first lines; page_grep finds any text or element on it and page_read shows any of its lines or sections."

/// A page of about `tokens` estimated tokens: a heading, a table and prose, with one marker line
/// in the middle that only a search over the whole snapshot can reach.
func longPage(tokens: Int = 6_000) -> String {
    var lines = ["# Catalog", "Welcome to the catalog.", "[Sign in] {aloha-id=\"7f00-0001\" a}",
                 "input(\"Search\") {aloha-id=\"7f00-0002\" input}",
                 "## Inventory", "| Name | SKU | Qty |", "| --- | --- | --- |"]
    var row = 0
    while lines.joined(separator: "\n").count < tokens * 4 / 2 {
        row += 1
        lines.append("| Item \(row) | SKU-\(row) | \(row % 5) |")
    }
    lines.append("MIDDLE-OF-THE-PAGE-MARKER rare widget")
    while lines.joined(separator: "\n").count < tokens * 4 {
        row += 1
        lines.append("| Item \(row) | SKU-\(row) | \(row % 5) |")
    }
    lines.append("## Footer")
    lines.append("Contact us")
    return lines.joined(separator: "\n")
}

let sampleFormFieldTrailer = "FORM FIELDS ON THIS PAGE \u{2014} pass one of these ids to page_type:\n"
    + "  7f00-0002 (q) input\n"
    + "  7f00-0099 (notes) textarea  [not in the view above]"
