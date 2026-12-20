import Testing
import Foundation
@testable import CDP
import ToolABI

/// ALOHAJET_STOP_OVERRUN: a page script whose caller gave up is stopped when the page is busy with
/// it, and left alone when the page is free (the script is only waiting on a promise).
@Suite struct OverrunStopTests {

    /// A fake page. A `Runtime.evaluate` of "work" occupies it: when `busy`, it holds the main
    /// thread, so every later evaluate (the no-op check) queues behind it until a
    /// `Runtime.terminateExecution` ends it with an error; when not `busy`, it only awaits a
    /// promise that never settles, and later evaluates answer at once.
    actor FakePage: CDPMessageChannel {
        private let busy: Bool
        private var running: Int?
        private var queued: [Int] = []
        private(set) var terminates = 0
        private(set) var checks = 0
        private var inbox: [String] = []
        private var waiter: CheckedContinuation<String, Error>?
        private var closed = false

        init(busy: Bool) { self.busy = busy }

        func open() async {}

        func send(_ text: String) async throws {
            guard let message = JSValue.parse(text), let id = message["id"]?.intValue,
                  let method = message["method"]?.stringValue else { return }
            switch method {
            case "Runtime.evaluate" where message["params"]?["expression"]?.stringValue == "work":
                running = id
            case "Runtime.evaluate":
                checks += 1
                if busy, running != nil { queued.append(id) } else { answer(id) }
            case "Runtime.terminateExecution":
                terminates += 1
                answer(id)
                if busy, let stopped = running {
                    running = nil
                    deliver(JSValue.object([
                        ("id", .number(Double(stopped))),
                        ("error", .object([("code", .number(-32000)), ("message", .string("Execution was terminated"))]))
                    ]).stringify())
                    queued.forEach(answer)
                    queued = []
                }
            default:
                answer(id)
            }
        }

        private func answer(_ id: Int) {
            deliver(JSValue.object([("id", .number(Double(id))), ("result", .object([]))]).stringify())
        }

        func receive() async throws -> String {
            if !inbox.isEmpty { return inbox.removeFirst() }
            if closed { throw CDPError.connectionClosed }
            return try await withCheckedThrowingContinuation { continuation in
                if !inbox.isEmpty { continuation.resume(returning: inbox.removeFirst()) } else { waiter = continuation }
            }
        }

        func close() async {
            closed = true
            let pending = waiter
            waiter = nil
            pending?.resume(throwing: CDPError.connectionClosed)
        }

        private func deliver(_ frame: String) {
            if let w = waiter { waiter = nil; w.resume(returning: frame) } else { inbox.append(frame) }
        }
    }

    /// Starts the "work" evaluate on `session-1` and gives up on it, as a deadline does.
    private func abandonWork(_ client: CDPClient, sessionId: String? = "session-1") async {
        let work = Task {
            if let sessionId {
                _ = try? await client.send(method: "Runtime.evaluate", params: ["expression": .string("work")], sessionId: sessionId)
            } else {
                _ = try? await client.send(method: "Runtime.evaluate", params: ["expression": .string("work")])
            }
        }
        try? await Task.sleep(nanoseconds: 100_000_000)
        work.cancel()
        _ = await work.value
    }

    /// Polls `condition` for up to `seconds`.
    private func eventually(_ seconds: Double = 10, _ condition: () async -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if await condition() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return await condition()
    }

    @Test func switchIsOffUnlessSet() {
        #expect(!OverrunStop.isEnabled(environment: [:]))
        #expect(OverrunStop.isEnabled(environment: ["ALOHAJET_STOP_OVERRUN": "1"]))
    }

    @Test func aBusyPageIsStoppedOnceAndTheAbandonedScriptIsDone() async throws {
        let page = FakePage(busy: true)
        let client = CDPClient(channel: page, callTimeout: 60)
        await client.setStopsOverruns(true)
        try await client.connect()
        defer { Task { await client.close() } }

        await abandonWork(client)
        #expect(await eventually { await client.abandonedCount == 0 }, "the stop must end the abandoned script")
        // The fake page answers the abandoned call while the stop command is still returning, so the
        // client's counter can trail the page's by a moment: wait for both (CI 50635731179 caught it).
        #expect(await eventually { await page.terminates == 1 })
        #expect(await eventually { await client.overrunStops == 1 })
        #expect(await page.terminates == 1, "stopped once, not again")
        // And the page answers again.
        let after = try await client.send(method: "Runtime.evaluate", params: ["expression": .string("1")], sessionId: "session-1")
        #expect(after["code"] == nil)
    }

    /// The abandoned evaluate is only awaiting a promise: the page answers the check, so nothing is
    /// stopped -- a stop sent to an idle page would end the site's next script instead.
    @Test func aFreePageIsNotStopped() async throws {
        let page = FakePage(busy: false)
        let client = CDPClient(channel: page, callTimeout: 60)
        await client.setStopsOverruns(true)
        try await client.connect()
        defer { Task { await client.close() } }

        await abandonWork(client)
        #expect(await eventually { await page.checks >= 1 })
        try? await Task.sleep(nanoseconds: 500_000_000)
        #expect(await page.terminates == 0)
        #expect(await client.overrunStops == 0)
    }

    @Test func switchOffSendsNothing() async throws {
        let page = FakePage(busy: true)
        let client = CDPClient(channel: page, callTimeout: 60)
        await client.setStopsOverruns(false)
        try await client.connect()
        defer { Task { await client.close() } }

        await abandonWork(client)
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        #expect(await page.terminates == 0)
        #expect(await page.checks == 0)
    }

    /// A browser-level command has no page to stop.
    @Test func aCommandWithoutASessionIsNotWatched() async throws {
        let page = FakePage(busy: true)
        let client = CDPClient(channel: page, callTimeout: 60)
        await client.setStopsOverruns(true)
        try await client.connect()
        defer { Task { await client.close() } }

        await abandonWork(client, sessionId: nil)
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        #expect(await page.terminates == 0)
        #expect(await client.abandonedCount == 0)
    }
}
