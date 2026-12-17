import Testing
import Foundation
import ToolABI
@testable import BrowserTools

/// Covers ALOHAJET_ONE_WALK: the switch, the page a tool result carries, the timed-out read, and the
/// walk a second caller joins instead of queuing behind it.
@Suite("One walk")
struct OneWalkTests {

    @Test func switchIsOffUnlessSet() {
        #expect(!OneWalk.isEnabled(environment: [:]))
        #expect(!OneWalk.isEnabled(environment: ["ALOHAJET_ONE_WALK": "0"]))
        #expect(OneWalk.isEnabled(environment: ["ALOHAJET_ONE_WALK": "1"]))
        #expect(OneWalk.isEnabled(environment: ["ALOHAJET_ONE_WALK": " On "]))
    }

    @Test func pageIsTakenFromTheWrapperTheReadWrites() {
        let output = "Clicked element \"2s\" (single).\nInteractive view: ...\n"
            + wrapInteractivePageMarkdown("# Rates\n- From {aloha-id=\"a1\" input}")
        #expect(OneWalk.pageMarkdown(in: output) == "# Rates\n- From {aloha-id=\"a1\" input}")
    }

    @Test func theLastPageWinsWhenAResultCarriesTwo() {
        let output = wrapInteractivePageMarkdown("# Before") + "\n" + wrapInteractivePageMarkdown("# After")
        #expect(OneWalk.pageMarkdown(in: output) == "# After")
    }

    @Test func noPageInAReceiptAloneOrAnEmptyOne() {
        #expect(OneWalk.pageMarkdown(in: "Scrolled down 800px.") == nil)
        #expect(OneWalk.pageMarkdown(in: wrapInteractivePageMarkdown("   ")) == nil)
    }

    @Test func aReadThatRanOutOfTimeIsRecognised() {
        let timedOut = "Clicked.\n(Interactive markdown empty: operation exceeded deadline after 15000ms)"
        #expect(OneWalk.pageReadTimedOut(in: timedOut))
        #expect(!OneWalk.pageReadTimedOut(in: "(Interactive markdown empty: Error: Cannot find context)"))
        #expect(!OneWalk.pageReadTimedOut(in: "Clicked."))
    }

    @MainActor
    @Test func aSecondCallerJoinsTheRunningWalk() async throws {
        let gate = WalkGate()
        let runs = Counter()
        let release = Latch()
        let first = gate.walk("walk()") { await runs.bump(); await release.wait(); return .string("page") }
        let second = gate.walk("walk()") { await runs.bump(); return .string("other") }
        #expect(gate.isWalking)
        await release.open()
        #expect(try await first.value == .string("page"))
        #expect(try await second.value == .string("page"))
        #expect(await runs.value == 1)
        #expect(!gate.isWalking)
    }

    @MainActor
    @Test func aWalkAfterTheLastFinishedRunsAgain() async throws {
        let gate = WalkGate()
        let runs = Counter()
        _ = try await gate.walk("walk()") { await runs.bump(); return .number(1) }.value
        _ = try await gate.walk("walk()") { await runs.bump(); return .number(2) }.value
        #expect(await runs.value == 2)
    }

    @MainActor
    @Test func aDifferentScriptIsNotJoined() async throws {
        let gate = WalkGate()
        let release = Latch()
        let first = gate.walk("walk(highlight)") { await release.wait(); return .string("a") }
        let second = gate.walk("walk()") { .string("b") }
        #expect(try await second.value == .string("b"))
        await release.open()
        #expect(try await first.value == .string("a"))
    }

    @MainActor
    @Test func aFailedWalkFailsBothCallersAndClears() async {
        struct Timeout: Error {}
        let gate = WalkGate()
        let release = Latch()
        let first = gate.walk("walk()") { await release.wait(); throw Timeout() }
        let second = gate.walk("walk()") { .string("never") }
        await release.open()
        await #expect(throws: Timeout.self) { try await first.value }
        await #expect(throws: Timeout.self) { try await second.value }
        #expect(!gate.isWalking)
    }
}

private actor Counter {
    private(set) var value = 0
    func bump() { value += 1 }
}

private actor Latch {
    private var opened = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if opened { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func open() {
        opened = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}
