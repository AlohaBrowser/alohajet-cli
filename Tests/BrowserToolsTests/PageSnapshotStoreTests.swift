import Foundation
import Testing
import ToolABI
@testable import BrowserTools

@Suite("page snapshot store")
struct PageSnapshotStoreTests {

    @discardableResult
    private func file(_ store: PageSnapshotStore, _ scope: String, _ tabId: String, _ text: String = "# Page\ntext") -> PageSnapshot {
        store.store(scope: scope, tabId: tabId, url: "https://site.example/\(tabId)", title: tabId,
                    text: text, fingerprint: "g|10|u|1:ab", serializeOptions: DomSerializeOptions())
    }

    @Test func versionsCountUpPerTabAndPerSession() {
        let store = PageSnapshotStore()
        #expect(file(store, "chat-a", "tab-1").version == 1)
        #expect(file(store, "chat-a", "tab-1").version == 2)
        #expect(file(store, "chat-a", "tab-2").version == 1)
        #expect(file(store, "chat-b", "tab-1").version == 1, "another session's reads are its own")
        #expect(store.snapshot(scope: "chat-a", tabId: "tab-1")?.version == 2)
    }

    @Test func aSnapshotKeepsItsLinesTokensAndOptions() {
        let store = PageSnapshotStore()
        store.store(scope: "s", tabId: "t", url: "https://site.example/", title: "Site",
                    text: "line one\nline two\n", fingerprint: nil,
                    serializeOptions: DomSerializeOptions(includeUrls: true, cleanDom: true))
        let snapshot = store.snapshot(scope: "s", tabId: "t")
        #expect(snapshot?.lines == ["line one", "line two", ""])
        #expect(snapshot?.approxTokens == 18 / 4)
        #expect(snapshot?.url == "https://site.example/")
        #expect(snapshot?.title == "Site")
        #expect(snapshot?.fingerprint == nil)
        #expect(snapshot?.serializeOptions.includeUrls == true)
        #expect(snapshot?.serializeOptions.cleanDom == true)
    }

    @Test func sessionsNeverSeeEachOthersPages() {
        let store = PageSnapshotStore()
        file(store, "chat-a", "tab-1", "secret page")
        #expect(store.snapshot(scope: "chat-b", tabId: "tab-1") == nil)
    }

    @Test func theLeastRecentlyUsedEntryGoesFirst() {
        let store = PageSnapshotStore(capacity: 3)
        file(store, "s", "t1")
        file(store, "s", "t2")
        file(store, "s", "t3")
        // Reading t1 makes it the most recently used, so t2 is the oldest now.
        #expect(store.snapshot(scope: "s", tabId: "t1") != nil)
        file(store, "s", "t4")
        #expect(store.count == 3)
        #expect(store.snapshot(scope: "s", tabId: "t2") == nil)
        #expect(store.snapshot(scope: "s", tabId: "t1") != nil)
        #expect(store.snapshot(scope: "s", tabId: "t3") != nil)
        #expect(store.snapshot(scope: "s", tabId: "t4") != nil)
    }

    @Test func theDefaultBoundIsSixtyFour() {
        let store = PageSnapshotStore()
        for index in 1...70 { file(store, "s", "t\(index)") }
        #expect(store.count == 64)
        #expect(store.snapshot(scope: "s", tabId: "t6") == nil)
        #expect(store.snapshot(scope: "s", tabId: "t7") != nil)
    }

    /// A tab whose entry aged out must not restart at v1 while the model still holds its v2 line
    /// numbers.
    @Test func aTabThatAgedOutKeepsCounting() {
        let store = PageSnapshotStore(capacity: 1)
        file(store, "s", "t1")
        file(store, "s", "t1")
        file(store, "s", "t2")
        #expect(store.snapshot(scope: "s", tabId: "t1") == nil)
        #expect(file(store, "s", "t1").version == 3)
    }

    @Test func evictingATabForgetsItsPageAndItsCount() {
        let store = PageSnapshotStore()
        file(store, "s", "t1")
        file(store, "s", "t1")
        file(store, "s", "t2")
        store.evict(scope: "s", tabId: "t1")
        #expect(store.snapshot(scope: "s", tabId: "t1") == nil)
        #expect(store.snapshot(scope: "s", tabId: "t2") != nil)
        #expect(store.count == 1)
        #expect(file(store, "s", "t1").version == 1)
    }
}

// MARK: - Has the page moved?

@Suite("the snapshot fingerprint")
@MainActor
struct SnapshotFingerprintTests {
    /// The agent's pointer is drawn into the page on a click and removed about two seconds later;
    /// counted, it would make the first search after every click re-read an unchanged page.
    @Test func leavesTheAgentsOwnPaintOutOfTheCount() async {
        let backend = PageToolsRecordingBackend()
        backend.evaluateResult = .string("7f00|97|https://x.example/|2:4ba14844")
        let bridge = AgentBrowserBridge(backend: backend)
        #expect(await bridge.snapshotFingerprint() == "7f00|97|https://x.example/|2:4ba14844")
        #expect(backend.capturedScripts.count == 1)
        let script = backend.capturedScripts[0]
        for id in ["ai-mouse-marker", "ai-click-effect", "alohajet-highlight-container"] {
            #expect(script.contains("\"\(id)\""), "\(id) is not subtracted")
        }
        #expect(script.contains("[aloha-id]"))
        #expect(!script.contains("collectDomTree("), "no DOM walk")
    }

    @Test func isNilWhenThePageCannotAnswer() async {
        let empty = PageToolsRecordingBackend()
        empty.evaluateResult = .string("")
        #expect(await AgentBrowserBridge(backend: empty).snapshotFingerprint() == nil)
    }
}
