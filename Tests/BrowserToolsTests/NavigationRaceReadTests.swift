import Foundation
import Testing
import ToolABI
@testable import BrowserTools

// A page can navigate while `open` or `read` is reading it: its own redirect, or the browser
// reloading the tab right after it loaded. The DOM read then fails with `-32000 "Inspected target
// navigated or closed"`, and the result used to carry no page at all, only that error, while a
// read a second later showed the page. The read settles the tab on its new document and reads it
// once more. Any other failure, and a tab that does not settle, return the first read as it was; a
// second race returns its own error, and an abort while the tab settles stops the read. A navigation
// that lands on an address the read gate refuses is not read: the result says the gate's reason, as
// a read of that tab does. page_grep and page_read, which read the page when it moved since its
// last read, do the same.

private let navigationRace = "remote(code: -32000, message: \"Inspected target navigated or closed\")"

@MainActor private final class NavigatingDocument {
    var title: String
    var url: String
    init(title: String, url: String) {
        self.title = title
        self.url = url
    }
}

/// Fails the first `racingReads` reads with `failure`, moving the document to where the
/// navigation lands as it does; later reads return the document.
@MainActor private final class NavigatingDOM: AgentDOMSnapshotting {
    let document: NavigatingDocument
    let failure: String
    var racingReads: Int
    let landsOn: (title: String, url: String)
    private(set) var reads = 0

    init(_ document: NavigatingDocument, failure: String, racingReads: Int, landsOn: (title: String, url: String)) {
        self.document = document
        self.failure = failure
        self.racingReads = racingReads
        self.landsOn = landsOn
    }

    func getInteractMarkdown(_ includeScreenshot: Bool, _ b: Bool, includeUrls: Bool) async throws -> ToolABI.InteractMarkdownResult {
        reads += 1
        if racingReads > 0 {
            racingReads -= 1
            document.title = landsOn.title
            document.url = landsOn.url
            return ToolABI.InteractMarkdownResult(markdown: "", screenshot: nil, diagnostics: .init(domError: failure))
        }
        return ToolABI.InteractMarkdownResult(markdown: "# \(document.title)", screenshot: nil, diagnostics: .init())
    }
}

@MainActor private final class NavigatingTab: TabHandle {
    let id: String
    var title: String?
    var url: String
    let attribution: TabAttribution
    let tabType = "website"
    var faviconUrl: String? { nil }
    let dom: NavigatingDOM
    /// What each wake answers, in order; the last answer repeats.
    var wakeResults: [WakeResult]
    /// Runs as each wake starts, with its number (1 for the first).
    var onWake: ((Int) -> Void)?
    private(set) var wakes = 0

    init(id: String, url: String, owner: TabOwner, dom: NavigatingDOM, wakeResults: [WakeResult]) {
        self.id = id
        self.url = url
        self.attribution = TabAttribution(owner: owner)
        self.dom = dom
        self.wakeResults = wakeResults
    }

    var agentDOM: AgentDOMSnapshotting? { dom }
    func wake(_ signal: AbortSignal?) async throws -> WakeResult {
        wakes += 1
        onWake?(wakes)
        return wakeResults[min(wakes, wakeResults.count) - 1]
    }
    func viewportBounds() -> TabViewportBounds? { nil }
    func startNetworkRecording(logPath: String) {}
}

/// The listing copies the browser's title and address onto every handle, as the CDP tabs model
/// does.
@MainActor private final class NavigatingTabs: TabsModel, BrowserTabSyncing {
    let document: NavigatingDocument
    let makeDOM: () -> NavigatingDOM
    let wakeResults: [WakeResult]
    var handles: [NavigatingTab] = []
    var activeTabId: String?

    init(document: NavigatingDocument, wakeResults: [WakeResult], makeDOM: @escaping () -> NavigatingDOM) {
        self.document = document
        self.wakeResults = wakeResults
        self.makeDOM = makeDOM
    }

    func syncTabsWithBrowser() async {
        for handle in handles {
            handle.title = document.title
            handle.url = document.url
        }
    }

    func setActiveTabId(_ id: String?) { activeTabId = id }
    var tabsById: [String: TabHandle] { Dictionary(uniqueKeysWithValues: handles.map { ($0.id, $0) }) }
    var orderedTabs: [TabHandle] { handles }
    func tab(_ id: String) -> TabHandle? { handles.first { $0.id == id } }
    func createTab(_ spec: TabCreateSpec) -> TabHandle {
        let handle = NavigatingTab(id: "nav-tab", url: spec.url, owner: spec.owner, dom: makeDOM(), wakeResults: wakeResults)
        handles.append(handle)
        return handle
    }
    func closeTab(_ id: String, skipConfirm: Bool) async {}
    func getTabContext(windowId: String, tab: TabHandle, signal: AbortSignal?) async throws -> TabReadContext? { nil }
}

@MainActor private final class NavigatingWindow: TabsWindow, TabsService {
    let id = "window"
    let model: NavigatingTabs
    var tabs: TabsModel { model }
    var window: TabsWindow? { self }
    init(_ model: NavigatingTabs) { self.model = model }
}

@MainActor private final class RaceSession: ChatModeSession {
    var active: String?
    func sessionNetworkDir() -> String? { nil }
    func registerNetworkRecordingTab(_ tab: TabHandle) {}
    func unregisterNetworkRecordingTab(_ tabId: String) {}
    func setActiveBrowserTab(_ tabId: String?) { active = tabId }
    func getActiveBrowserTabId() -> String? { active }
    func clearActiveBrowserTabIfMatches(_ tabId: String) { if active == tabId { active = nil } }
}

private let openedURL = "https://shop.example/start"
private let landedTitle = "Welcome back"
private let landedURL = "https://shop.example/home"

@MainActor private func navigatingBrowser(
    failure: String = navigationRace, racingReads: Int = 1, landsOn: String = landedURL,
    wakeResults: [WakeResult] = [WakeResult(ok: true)], abortSignal: AbortSignal? = nil
) -> (NavigatingTabs, NavigatingWindow, ManageTabsActionContext) {
    let document = NavigatingDocument(title: "Start", url: openedURL)
    let model = NavigatingTabs(document: document, wakeResults: wakeResults) {
        NavigatingDOM(document, failure: failure, racingReads: racingReads, landsOn: (landedTitle, landsOn))
    }
    return (model, NavigatingWindow(model),
            ManageTabsActionContext(sessionId: "s", toolCallId: "c", session: RaceSession(), abortSignal: abortSignal))
}

/// What a DOM read that failed for a reason other than a navigation leaves in its diagnostics: a
/// page script error, a lost connection (this one's text says "navigated or closed" too), a
/// session that is gone, and a crashed renderer.
private nonisolated let otherReadFailures = [
    "SimpleBrowserError(message: \"TypeError: undefined is not an object\")",
    "WebSocket connection closed: navigated or closed",
    "notConnected",
    "remote(code: -32000, message: \"Target crashed\")",
]

/// Addresses a navigation can land on that the read gate refuses: a local file, a blank tab, an
/// address with credentials in it, and a browser page.
private nonisolated let refusedLandings = [
    "file:///tmp/notes.html",
    "about:blank",
    "https://user:secret@shop.example/home",
    "chrome://settings/",
]

/// The gate's reason for `url`, the one a read of a tab at that address returns.
private func gateReason(_ url: String) throws -> String {
    guard case let .rejected(reason) = validateTabUrl(TabUrlInput(url: url)) else {
        throw CocoaError(.featureUnsupported, userInfo: [NSDebugDescriptionErrorKey: "the gate lets \(url) through"])
    }
    return reason
}

@Suite("a read the page's navigation interrupted is read again")
@MainActor struct NavigationRaceReadTests {

    @Test func openReturnsThePageTheNavigationLandedOn() async throws {
        let (model, window, ctx) = navigatingBrowser()

        let result = await manageTabsOpen(openedURL, window, ctx, true, "agent", false)
        let output = result.output ?? ""
        let tab = try #require(model.handles.first)

        #expect(!result.isError, "\(output)")
        #expect(output.contains("# \(landedTitle)"), "\(output)")
        #expect(!output.contains("Interactive markdown empty"), "\(output)")
        #expect(output.components(separatedBy: "\n").first
            == "Opened: \(landedTitle) [\(landedURL)] (tab-id: nav-tab) — your tab, in use")
        #expect(tab.dom.reads == 2)
        // The wake that gated the first read, and the one that settled the new document.
        #expect(tab.wakes == 2)
    }

    @Test func readReturnsThePageTheNavigationLandedOn() async throws {
        let (model, window, ctx) = navigatingBrowser()
        let tab = try #require(model.createTab(TabCreateSpec(tabType: "website", url: openedURL, owner: .chat("s"))) as? NavigatingTab)
        ctx.session.setActiveBrowserTab(tab.id)

        let result = await manageTabsRead(tab.id, window, ctx, false)
        let output = result.output ?? ""

        #expect(!result.isError, "\(output)")
        #expect(output.contains("# \(landedTitle)"), "\(output)")
        #expect(result.url == landedURL)
        #expect(tab.dom.reads == 2)
    }

    @Test func aReadThatDidNotRaceIsReadOnce() async throws {
        let (model, window, ctx) = navigatingBrowser(racingReads: 0)

        let result = await manageTabsOpen(openedURL, window, ctx, true, "agent", false)
        let tab = try #require(model.handles.first)

        #expect(result.output?.contains("# Start") == true, "\(result.output ?? "")")
        #expect(tab.dom.reads == 1)
        #expect(tab.wakes == 1)
    }

    @Test(arguments: otherReadFailures)
    func aReadThatFailedForAnotherReasonIsNotReadAgain(_ failure: String) async throws {
        let (model, window, ctx) = navigatingBrowser(failure: failure)

        let result = await manageTabsOpen(openedURL, window, ctx, true, "agent", false)
        let tab = try #require(model.handles.first)

        #expect(result.output?.contains("(Interactive markdown empty: \(failure))") == true, "\(result.output ?? "")")
        #expect(tab.dom.reads == 1)
        #expect(tab.wakes == 1)
    }

    @Test func aTabThatDoesNotSettleKeepsTheFirstRead() async throws {
        let (model, window, ctx) = navigatingBrowser(
            wakeResults: [WakeResult(ok: true), WakeResult(ok: false, message: "Tab \"nav-tab\" is unavailable.")])

        let result = await manageTabsOpen(openedURL, window, ctx, true, "agent", false)
        let tab = try #require(model.handles.first)

        #expect(result.output?.contains("(Interactive markdown empty: \(navigationRace))") == true, "\(result.output ?? "")")
        #expect(tab.dom.reads == 1)
        #expect(tab.wakes == 2)
    }

    @Test func anAbortWhileTheTabSettlesStopsTheRead() async throws {
        let controller = AbortController()
        let (model, window, ctx) = navigatingBrowser(abortSignal: controller.signal)
        let tab = try #require(model.createTab(TabCreateSpec(tabType: "website", url: openedURL, owner: .chat("s"))) as? NavigatingTab)
        ctx.session.setActiveBrowserTab(tab.id)
        // The turn is interrupted while the tab settles on the page the navigation landed on.
        tab.onWake = { wake in if wake == 2 { controller.abort() } }

        let result = await manageTabsRead(tab.id, window, ctx, false)

        #expect(result.isError)
        #expect(result.output == executionStoppedError, "\(result.output ?? "")")
        #expect(tab.dom.reads == 1)
        #expect(tab.wakes == 2)
    }

    @Test func aSecondRaceIsReturnedNotChased() async throws {
        let (model, window, ctx) = navigatingBrowser(racingReads: 5)

        let result = await manageTabsOpen(openedURL, window, ctx, true, "agent", false)
        let tab = try #require(model.handles.first)

        #expect(result.output?.contains("(Interactive markdown empty: \(navigationRace))") == true, "\(result.output ?? "")")
        #expect(tab.dom.reads == 2)
    }

    /// THE GATE JUDGES THE PAGE THE NAVIGATION LANDED ON. It ran before the first read, on the
    /// page that is gone; a read of the page the tab moved to without it would hand the model what
    /// a read of that tab refuses -- a local file's text.
    @Test func anOpenThatLandsOnALocalFileSaysTheGateNotTheFile() async throws {
        let (model, window, ctx) = navigatingBrowser(landsOn: "file:///tmp/notes.html")

        let result = await manageTabsOpen(openedURL, window, ctx, true, "agent", false)
        let output = result.output ?? ""
        let tab = try #require(model.handles.first)

        #expect(!result.isError, "\(output)")
        #expect(output.components(separatedBy: "\n").first
            == "Opened: \(landedTitle) [[non-web URL hidden]] (tab-id: nav-tab) — your tab, in use")
        #expect(output.contains(urlFileProtocolReason), "\(output)")
        #expect(!output.contains("# \(landedTitle)"), "\(output)")
        #expect(!output.contains("Interactive view"), "\(output)")
        #expect(!output.contains("Interactive markdown empty"), "\(output)")
        #expect(tab.dom.reads == 1)
        #expect(tab.wakes == 2)
    }

    @Test(arguments: refusedLandings)
    func aReadThatLandsWhereTheGateRefusesIsRefused(_ landing: String) async throws {
        let (model, window, ctx) = navigatingBrowser(landsOn: landing)
        let tab = try #require(model.createTab(TabCreateSpec(tabType: "website", url: openedURL, owner: .chat("s"))) as? NavigatingTab)
        ctx.session.setActiveBrowserTab(tab.id)

        let result = await manageTabsRead(tab.id, window, ctx, false)

        #expect(result.isError)
        #expect(result.output == (try gateReason(landing)), "\(result.output ?? "")")
        #expect(tab.dom.reads == 1)
        #expect(tab.wakes == 2)
    }

    @Test(arguments: refusedLandings)
    func anOpenThatLandsWhereTheGateRefusesSaysWhy(_ landing: String) async throws {
        let (model, window, ctx) = navigatingBrowser(landsOn: landing)

        let result = await manageTabsOpen(openedURL, window, ctx, true, "agent", false)
        let output = result.output ?? ""
        let tab = try #require(model.handles.first)

        #expect(output.hasSuffix("\n" + (try gateReason(landing))), "\(output)")
        #expect(!output.contains("# \(landedTitle)"), "\(output)")
        #expect(tab.dom.reads == 1)
    }

    @Test func onlyANavigationCountsAsARace() {
        #expect(isBenignNavigationRaceMessage(navigationRace))
        #expect(isBenignNavigationRaceMessage("Execution context was destroyed, most likely because of a navigation."))
        #expect(!isBenignNavigationRaceMessage("notConnected"))
        #expect(!isBenignNavigationRaceMessage("WebSocket connection closed: navigated or closed"))
        #expect(!isBenignNavigationRaceMessage("Target crashed"))
        #expect(!isBenignNavigationRaceMessage("TypeError: undefined is not an object"))
    }
}

// MARK: - page_grep and page_read, which read the page when it moved since its last read

/// A browser whose one tab is the tab in use, and a page tool call on it in a session of its own:
/// the snapshot store is process-wide and these tests run side by side.
@MainActor private func tabInUse(
    racingReads: Int = 1, landsOn: String = landedURL
) throws -> (NavigatingTab, ToolExecutionContext, scope: String) {
    let (model, window, ctx) = navigatingBrowser(racingReads: racingReads, landsOn: landsOn)
    let scope = "navigation-race-\(UUID().uuidString)"
    let tab = try #require(model.createTab(TabCreateSpec(tabType: "website", url: openedURL, owner: .chat(scope))) as? NavigatingTab)
    ctx.session.setActiveBrowserTab(tab.id)
    let context = ToolExecutionContext(
        sessionId: scope, toolCallId: "call-1", signal: AbortSignal(), mode: .foreground, turnId: nil,
        session: PageToolsNoopExecutorSession(), isBackground: { false }, getSandbox: { nil }, env: [:],
        services: NativeToolServices(
            tabsService: window, session: ctx.session,
            webExtractionOptions: AgentWebExtractionOptions(pageOutline: true)),
        suspend: { _ in nil })
    return (tab, context, scope)
}

@Suite("page_grep and page_read read the page again after a navigation interrupted the read")
@MainActor struct NavigationRaceSnapshotReadTests {

    @Test func grepSearchesThePageTheNavigationLandedOn() async throws {
        let (tab, context, scope) = try tabInUse()

        let result = try await PageGrepExecutorTool().execute(.object(["pattern": .string(landedTitle)]), context)

        #expect(result.isError != true, "\(result.output)")
        #expect(result.output.hasPrefix("No earlier snapshot of this page was kept; this used a fresh snapshot v1"), "\(result.output)")
        #expect(result.output.contains("# \(landedTitle)"), "\(result.output)")
        #expect(!result.output.contains("navigated or closed"), "\(result.output)")
        #expect(tab.dom.reads == 2)
        // The wake that gated the first read, and the one that settled the new document.
        #expect(tab.wakes == 2)
        #expect(pageSnapshotStore.snapshot(scope: scope, tabId: tab.id)?.url == landedURL)
    }

    @Test func pageReadReadsThePageTheNavigationLandedOn() async throws {
        let (tab, context, _) = try tabInUse()

        let result = try await PageReadExecutorTool().execute(.object(["from": .number(1)]), context)

        #expect(result.isError != true, "\(result.output)")
        #expect(result.output.contains("# \(landedTitle)"), "\(result.output)")
        #expect(tab.dom.reads == 2)
    }

    @Test func aSecondRaceIsReturnedNotChased() async throws {
        let (tab, context, scope) = try tabInUse(racingReads: 5)

        let result = try await PageGrepExecutorTool().execute(.object(["pattern": .string(landedTitle)]), context)

        #expect(result.isError == true)
        #expect(result.output == "page_grep failed: the page has no text to search (\(navigationRace)).", "\(result.output)")
        #expect(tab.dom.reads == 2)
        #expect(pageSnapshotStore.snapshot(scope: scope, tabId: tab.id) == nil)
    }

    @Test(arguments: refusedLandings)
    func aSearchThatLandsWhereTheGateRefusesIsRefused(_ landing: String) async throws {
        let (tab, context, scope) = try tabInUse(landsOn: landing)

        let grep = try await PageGrepExecutorTool().execute(.object(["pattern": .string(landedTitle)]), context)

        #expect(grep.isError == true)
        #expect(grep.output == (try gateReason(landing)), "\(grep.output)")
        #expect(tab.dom.reads == 1)
        #expect(pageSnapshotStore.snapshot(scope: scope, tabId: tab.id) == nil)
    }
}

// MARK: - Through the real CDP tab, against a scripted browser

@MainActor private func openThroughCDP(_ fixture: PageToolsCDPFixture, _ url: String) async throws -> RawToolResult {
    let services = NativeToolServices(tabsService: fixture.tabsService, session: RaceSession())
    return try await ManageTabsExecutorTool().execute(
        .object(["action": .string("open"), "url": .string(url), "include_screenshot": .bool(false)]),
        makePageToolContext(services: services))
}

private func heading(_ text: String) -> [JSValue] {
    [
        .object([
            ("id", .string("root")), ("nodeType", .string("element")),
            ("element", .object([("tagName", .string("body")), ("attributes", .object([]))])),
            ("content", .object([("comprehensiveText", .string(text))])),
            ("interactivity", .object([("isInteractive", .bool(false))])),
            ("positioning", .object([("isInViewport", .bool(true)), ("isVisible", .bool(true))])),
            ("children", .array([.string("h-1")])),
        ]),
        .object([
            ("id", .string("h-1")), ("nodeType", .string("element")),
            ("element", .object([("tagName", .string("h1")), ("attributes", .object([])), ("textContent", .string(text))])),
            ("content", .object([("comprehensiveText", .string(text))])),
            ("interactivity", .object([("isInteractive", .bool(false))])),
            ("positioning", .object([("isInViewport", .bool(true)), ("isVisible", .bool(true))])),
            ("children", .array([])),
        ]),
    ]
}

@Suite("open over CDP reads the page again after a navigation interrupted the read")
@MainActor struct NavigationRaceCDPReadTests {

    @Test func theOpenCarriesThePageNotTheError() async throws {
        let fixture = try await makePageToolsCDPFixture()
        defer { Task { await fixture.client.close() } }
        let cdp = fixture.cdp
        cdp.pageUrl = openedURL
        cdp.pageTitle = "Start"
        cdp.domTreeReply = heading("Start")
        cdp.domTreeNavigationRaces = 1
        cdp.onDomTreeNavigationRace = { [weak cdp] in
            guard let cdp else { return }
            // The fixture's own tab is never created in the browser, so the open's is target-1.
            cdp.addTarget(id: "target-1", url: landedURL, title: landedTitle)
            cdp.pageUrl = landedURL
            cdp.pageTitle = landedTitle
            cdp.domTreeReply = heading(landedTitle)
        }

        let result = try await openThroughCDP(fixture, openedURL)
        let output = result.output
        let walks = cdp.commands(for: "Runtime.evaluate")
            .filter { ($0.params["expression"]?.stringValue ?? "").contains("collectDomTree(") }

        #expect(result.isError != true, "\(output)")
        #expect(output.contains(landedTitle), "\(output)")
        #expect(!output.contains("Interactive markdown empty"), "\(output)")
        #expect(output.components(separatedBy: "\n").first?.contains("[\(landedURL)]") == true, "\(output)")
        #expect(walks.count == 2)
    }

    @Test func aReadThatDidNotRaceIsReadOnce() async throws {
        let fixture = try await makePageToolsCDPFixture()
        defer { Task { await fixture.client.close() } }
        fixture.cdp.domTreeReply = heading("Start")

        let result = try await openThroughCDP(fixture, openedURL)
        let walks = fixture.cdp.commands(for: "Runtime.evaluate")
            .filter { ($0.params["expression"]?.stringValue ?? "").contains("collectDomTree(") }

        #expect(result.output.contains("Start"), "\(result.output)")
        #expect(walks.count == 1)
    }
}
