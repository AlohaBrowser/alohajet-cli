import Testing
import Foundation
import ToolABI
import CDP
@testable import BrowserTools

// MARK: - A JavaScript dialog blocks its page (ALOHAJET_DIALOG_GUARD)
//
// OM2W stand runs: a tab "fails to wake" (18 s deadline) and every later call on it fails; on
// FedEx's rate page right after the destination ZIP suggestion is clicked, and a goto revives it.
// That is what a page blocked by an alert / confirm / beforeunload looks like, and nothing here
// answered `Page.javascriptDialogOpening`. With the guard on, each session closes its dialogs
// from the event path and the next result for that tab says so, once.

@Suite("Page dialog guard: decisions and text")
struct PageDialogGuardTextTests {
    @Test func alertAndBeforeunloadAreAcceptedConfirmAndPromptDismissed() {
        #expect(PageDialogGuard.accepts("alert"))
        #expect(PageDialogGuard.accepts("beforeunload"))
        #expect(!PageDialogGuard.accepts("confirm"))
        #expect(!PageDialogGuard.accepts("prompt"))
        #expect(!PageDialogGuard.accepts("something-new"))
    }

    @Test func theSwitchReadsTheUsualSpellings() {
        #expect(PageDialogGuard.enabled("1"))
        #expect(PageDialogGuard.enabled(" On "))
        #expect(PageDialogGuard.enabled("true"))
        #expect(!PageDialogGuard.enabled(nil))
        #expect(!PageDialogGuard.enabled("0"))
        #expect(!PageDialogGuard.enabled(""))
    }

    @Test func theMessageIsOneLineAndCut() {
        #expect(PageDialogGuard.clipped("Leave\nthis page?") == "Leave this page?")
        let long = String(repeating: "x", count: 400)
        let cut = PageDialogGuard.clipped(long)
        #expect(cut.count == PageDialogGuard.messageLimit + 1)
        #expect(cut.hasSuffix("\u{2026}"))
    }

    @Test func theNoteAndTheLogLine() {
        let record = PageDialogRecord(
            type: "confirm", message: "Leave this page?", url: "https://www.fedex.com/en-us/online/rating.html",
            accepted: false, at: Date())
        #expect(PageDialogGuard.note(record)
                == "A page dialog opened (confirm): \"Leave this page?\". It was dismissed automatically.")
        #expect(PageDialogGuard.logLine(record, failure: nil)
                == "[dialog-guard] confirm on www.fedex.com: \"Leave this page?\" -> dismissed")
        let alert = PageDialogRecord(type: "alert", message: "Hi", url: "", accepted: true, at: Date())
        #expect(PageDialogGuard.note(alert) == "A page dialog opened (alert): \"Hi\". It was accepted automatically.")
        #expect(PageDialogGuard.logLine(alert, failure: "timeout") == "[dialog-guard] alert on ?: \"Hi\" -> accept failed: timeout")
    }
}

@Suite("Page dialog guard on a tab")
@MainActor
struct PageDialogGuardTabTests {
    struct Fixture {
        let cdp: MockCDP
        let client: CDPClient
        let tabsService: TabsService
        let tabIds: [String]
    }

    /// `count` website tabs, the first in use, built with the guard `on` or off.
    private func makeFixture(guardOn: Bool, tabs count: Int = 1) async throws -> Fixture {
        let cdp = MockCDP()
        let channel = cdp.channel()
        let client = CDPClient(channel: channel)
        try await client.connect()
        let tabsService = await makeCDPBrowserTabsService(client: client, seed: false)
        let tabs = try #require(tabsService.window).tabs
        let model = try #require(tabs as? CDPTabsModel)
        model.wakeBudget = .mockBrowser
        model.dialogGuard = guardOn
        var ids: [String] = []
        for index in 0..<count {
            let tab = tabs.createTab(TabCreateSpec(
                tabType: "website", url: "https://example.com/\(index)", owner: .chat("test-session")))
            ids.append(tab.id)
        }
        tabs.setActiveTabId(ids[0])
        return Fixture(cdp: cdp, client: client, tabsService: tabsService, tabIds: ids)
    }

    private func handle(_ fixture: Fixture, _ index: Int = 0) throws -> CDPTabHandle {
        let window = try #require(fixture.tabsService.window)
        return try #require(window.tabs.tab(fixture.tabIds[index]) as? CDPTabHandle)
    }

    private func dialog(_ type: String, _ message: String, url: String = "https://example.com/0") -> JSValue {
        .object([("type", .string(type)), ("message", .string(message)), ("url", .string(url)),
                 ("hasBrowserHandler", .bool(false)), ("defaultPrompt", .string(""))])
    }

    /// Events reach the guard through the client's receive loop and a task, a moment later.
    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<400 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    private func waitFor(_ fixture: Fixture) async throws -> RawToolResult {
        fixture.cdp.alohaRawCallReplies = [(match: "__aloha.waitFor(", reply: .object([("success", .bool(true))]))]
        let services = NativeToolServices(tabsService: fixture.tabsService)
        return try await PageWaitForExecutorTool().execute(
            .object(["selector": .string(".ready")]), makePageToolContext(services: services))
    }

    @Test func eachTypeIsAnsweredOnItsOwnSessionWithTheRightAcceptFlag() async throws {
        let fixture = try await makeFixture(guardOn: true)
        defer { Task { await fixture.client.close() } }
        let sessionId = try await handle(fixture).session.ensureAttached()
        // Page is enabled on the session as part of the attach, so the events are delivered.
        let enable = try #require(fixture.cdp.commands(for: "Page.enable").first)
        #expect(enable.sessionId == sessionId)

        let cases: [(type: String, accept: Bool)] = [
            ("alert", true), ("confirm", false), ("prompt", false), ("beforeunload", true)
        ]
        for (index, item) in cases.enumerated() {
            fixture.cdp.emitEvent(method: "Page.javascriptDialogOpening",
                                  params: dialog(item.type, "m\(index)"), sessionId: sessionId)
            #expect(await eventually { fixture.cdp.commands(for: "Page.handleJavaScriptDialog").count == index + 1 })
            let answered = try #require(fixture.cdp.commands(for: "Page.handleJavaScriptDialog").last)
            #expect(answered.params.bool("accept") == item.accept, "\(item.type)")
            #expect(answered.sessionId == sessionId)
        }
    }

    @Test func aDialogAlreadyOpenWhenTheTabWakesIsClosed() async throws {
        let fixture = try await makeFixture(guardOn: true)
        defer { Task { await fixture.client.close() } }
        fixture.cdp.openDialogOnPageEnable = dialog("confirm", "Are you sure?")
        let woke = try await handle(fixture).wake(nil)
        #expect(woke.ok)
        #expect(await eventually { !fixture.cdp.commands(for: "Page.handleJavaScriptDialog").isEmpty })
        let answered = try #require(fixture.cdp.commands(for: "Page.handleJavaScriptDialog").first)
        #expect(answered.params.bool("accept") == false)
    }

    @Test func theNextResultForTheTabCarriesTheNoteOnce() async throws {
        let fixture = try await makeFixture(guardOn: true)
        defer { Task { await fixture.client.close() } }
        let tab = try handle(fixture)
        let sessionId = try await tab.session.ensureAttached()
        fixture.cdp.emitEvent(method: "Page.javascriptDialogOpening",
                              params: dialog("confirm", "Leave\nthis page?"), sessionId: sessionId)
        #expect(await eventually { tab.session.pendingDialog != nil })

        let first = try await waitFor(fixture)
        #expect(first.output.hasSuffix(
            "\nA page dialog opened (confirm): \"Leave this page?\". It was dismissed automatically."))
        let second = try await waitFor(fixture)
        #expect(!second.output.contains("A page dialog opened"))
        #expect(tab.session.pendingDialog == nil)
    }

    @Test func aDialogOnOneTabDoesNotNoteAnotherTabsResult() async throws {
        let fixture = try await makeFixture(guardOn: true, tabs: 2)
        defer { Task { await fixture.client.close() } }
        let inUse = try handle(fixture, 0)
        let other = try handle(fixture, 1)
        _ = try await inUse.session.ensureAttached()
        let otherSession = try await other.session.ensureAttached()
        fixture.cdp.emitEvent(method: "Page.javascriptDialogOpening",
                              params: dialog("alert", "Saved", url: "https://example.com/1"), sessionId: otherSession)
        #expect(await eventually { other.session.pendingDialog != nil })

        let result = try await waitFor(fixture)
        #expect(!result.output.contains("A page dialog opened"))
        #expect(inUse.session.pendingDialog == nil)
        #expect(other.session.pendingDialog != nil)

        let named = other.naming(RawToolResult(output: "read"))
        #expect(named.output == "read\nA page dialog opened (alert): \"Saved\". It was accepted automatically.")
    }

    @Test func withTheGuardOffNothingListensAndNothingIsNoted() async throws {
        let fixture = try await makeFixture(guardOn: false)
        defer { Task { await fixture.client.close() } }
        let tab = try handle(fixture)
        let sessionId = try await tab.session.ensureAttached()
        // Attaching alone enables nothing, as before.
        #expect(!fixture.cdp.received("Page.enable"))
        fixture.cdp.emitEvent(method: "Page.javascriptDialogOpening",
                              params: dialog("alert", "Hello"), sessionId: sessionId)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(!fixture.cdp.received("Page.handleJavaScriptDialog"))
        #expect(tab.session.pendingDialog == nil)
        let result = try await waitFor(fixture)
        #expect(!result.output.contains("A page dialog opened"))
    }
}
