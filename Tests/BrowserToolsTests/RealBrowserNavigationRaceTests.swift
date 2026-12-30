import Foundation
import Testing
import CDP
import ToolABI
@testable import BrowserTools

// A PAGE THAT NAVIGATES WHILE `open` READS IT, in a real headless Chromium.
//
// The load wait sees the page it was asked for; a navigation that starts after it -- the page's
// own redirect, or the browser reloading the tab right after its first load -- lands while the DOM
// walk is still running, and Chromium fails that walk with `-32000 "Inspected target navigated or
// closed"`. The open then returned the tab row and `(Interactive markdown empty: ...)` and no page,
// while a read a second later showed it.
//
// The fixture makes that window certain instead of rare: the walk's first `getComputedStyle` call
// tells the server (a synchronous request to `/walking`) and keeps the page busy until the test,
// which navigates the tab over CDP as soon as the server has heard it, has done so -- what the
// browser does to the tab when it reloads it.
//
// A navigation that lands on a local file is not read: the read gate, which ran before the first
// read on the page that is gone, judges the address the tab moved to, as a read of that tab would.
//
// Skipped without a browser, like `RealBrowserE2ETests`; `ALOHAJET_REQUIRE_BROWSER=1` makes a
// missing browser a failure.

private nonisolated let navigationRaceBrowserIsAvailable = ChromeLauncher().isAvailable
private nonisolated let navigationRaceBrowserIsRequired = ProcessInfo.processInfo.environment["ALOHAJET_REQUIRE_BROWSER"] == "1"

/// What the fixture's pages and the test tell each other through the server: how many DOM walks
/// the pages have started, and how many times the test has navigated the tab.
private nonisolated final class WalkSignals: @unchecked Sendable {
    private let lock = NSLock()
    private var walksStarted = 0
    private var navigationsSent = 0

    var walks: Int {
        lock.lock()
        defer { lock.unlock() }
        return walksStarted
    }

    func walkStarted() {
        lock.lock()
        walksStarted += 1
        lock.unlock()
    }

    func navigationSent() {
        lock.lock()
        navigationsSent += 1
        lock.unlock()
    }

    /// Whether the test has navigated the tab since the walk that started last.
    var navigatedSinceLastWalk: Bool {
        lock.lock()
        defer { lock.unlock() }
        return navigationsSent >= walksStarted
    }
}

/// A page whose DOM walk a navigation interrupts: the walk's first `getComputedStyle` call says so
/// (`/walking`), then keeps the page busy until the test has navigated the tab (`/navigated`) and
/// two seconds more, so the navigation lands while the walk runs. Ten seconds at most, inside the
/// walk's own 15 s bound.
private nonisolated func walkInterruptedPage(title: String) -> String {
    """
    <!doctype html>
    <html><head><title>\(title)</title></head>
    <body>
      <h1>\(title)</h1>
      <script>
        const realComputedStyle = window.getComputedStyle;
        let walked = false;
        const ask = (path) => {
          try { const r = new XMLHttpRequest(); r.open('GET', path, false); r.send(); return r.responseText; }
          catch (e) { return ''; }
        };
        window.getComputedStyle = function (element, pseudo) {
          if (!walked) {
            walked = true;
            ask('/walking');
            const start = Date.now();
            let navigatedAt = 0;
            while (Date.now() - start < 10000) {
              if (navigatedAt) {
                if (Date.now() - navigatedAt > 2000) break;
              } else if (ask('/navigated') === 'yes') {
                navigatedAt = Date.now();
              } else {
                const pause = Date.now() + 50;
                while (Date.now() < pause) {}
              }
            }
          }
          return realComputedStyle.call(window, element, pseudo);
        };
      </script>
    </body></html>
    """
}

private nonisolated let landedPage = """
<!doctype html>
<html><head><title>Landed page</title></head>
<body><h1>Landed page</h1><p>The page the navigation landed on.</p></body></html>
"""

/// `/start` and `/again` are interrupted, `/landed` is where a navigation lands.
private nonisolated func navigationRaceServer(_ signals: WalkSignals) -> LocalPageServer {
    LocalPageServer { path in
        if path.hasPrefix("/walking") {
            signals.walkStarted()
            return ""
        }
        if path.hasPrefix("/navigated") { return signals.navigatedSinceLastWalk ? "yes" : "no" }
        if path.hasPrefix("/landed") { return landedPage }
        if path.hasPrefix("/again") { return walkInterruptedPage(title: "Second start page") }
        return walkInterruptedPage(title: "Start page")
    }
}

/// Whether the pages started their `walk`-th DOM walk: false once `stop()` says to stop waiting,
/// or after 30 s, so a walk that never comes fails the test instead of hanging it.
@MainActor
private func waitForWalk(_ walk: Int, _ signals: WalkSignals, unless stop: () -> Bool = { false }) async throws -> Bool {
    let deadline = Date().addingTimeInterval(30)
    while signals.walks < walk {
        if stop() || Date() >= deadline { return false }
        try await Task.sleep(nanoseconds: 20_000_000)
    }
    return true
}

/// Navigates the tab that shows one of the server's pages to `url`, over the browser's own CDP
/// connection, as the browser does when it reloads the tab, and lets the walking page go on.
@MainActor
private func navigateFixtureTab(
    _ session: BrowserToolSession, _ server: LocalPageServer, _ signals: WalkSignals, to url: String
) async throws {
    defer { signals.navigationSent() }
    let targets = try await session.client.send(method: "Target.getTargets", params: [:])
    let target = try #require(targets["targetInfos"]?.arrayValue?.first {
        $0["type"]?.stringValue == "page" && ($0["url"]?.stringValue ?? "").hasPrefix(server.url)
    }, "no tab shows the fixture: \(targets)")
    let targetId = try #require(target["targetId"]?.stringValue)
    let attached = try await session.client.send(
        method: "Target.attachToTarget", params: ["targetId": .string(targetId), "flatten": .bool(true)])
    let sessionId = try #require(attached["sessionId"]?.stringValue)
    _ = try await session.client.send(method: "Page.navigate", params: ["url": .string(url)], sessionId: sessionId)
    _ = try? await session.client.send(method: "Target.detachFromTarget", params: ["sessionId": .string(sessionId)])
}

@MainActor private final class OpenFinished {
    var value = false
}

@Suite("end to end, real browser: a page that navigates while open reads it", .serialized,
       .enabled(if: navigationRaceBrowserIsAvailable || navigationRaceBrowserIsRequired))
struct RealBrowserNavigationRaceTests {

    /// The open carries the page the navigation landed on, and its row names that page.
    @Test func theOpenReturnsThePageTheNavigationLandedOn() async throws {
        try #require(navigationRaceBrowserIsAvailable)
        let signals = WalkSignals()
        let server = navigationRaceServer(signals)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let open = Task { await session.run("manage_tabs", arguments: ["action": "open", "url": server.url + "start"]) }
            try #require(try await waitForWalk(1, signals), "the page's DOM walk never started: \(server.requestedPaths)")
            try await navigateFixtureTab(session, server, signals, to: server.url + "landed")
            let opened = await open.value
            let output = opened.output

            #expect(opened.isError != true, "open failed: \(output)")
            #expect(!output.contains("Interactive markdown empty"), "the open lost its page to the navigation:\n\(output)")
            #expect(output.contains("# Landed page"), "\(output)")
            #expect(output.contains("The page the navigation landed on."), "\(output)")
            #expect(output.hasPrefix("Opened: Landed page [\(server.url)landed]"), "\(output)")
            #expect(signals.walks == 1, "\(server.requestedPaths)")
        }
    }

    /// The browser moves the tab to a local file while the open reads it: the open says the read
    /// gate's reason and carries none of the file's text, and a read of the tab is refused the same
    /// way.
    @Test func aNavigationToALocalFileIsNotRead() async throws {
        try #require(navigationRaceBrowserIsAvailable)
        let signals = WalkSignals()
        let server = navigationRaceServer(signals)
        try server.start()
        defer { server.stop() }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("navigation-race-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("local.html")
        try """
            <!doctype html>
            <html><head><title>Local file</title></head>
            <body><h1>Local file heading</h1><p>local-file-marker-4242</p></body></html>
            """.write(to: file, atomically: true, encoding: .utf8)

        try await withHeadlessBrowser { session in
            let open = Task { await session.run("manage_tabs", arguments: ["action": "open", "url": server.url + "start"]) }
            try #require(try await waitForWalk(1, signals), "the page's DOM walk never started: \(server.requestedPaths)")
            try await navigateFixtureTab(session, server, signals, to: file.absoluteString)
            let opened = await open.value
            let output = opened.output

            #expect(output.hasPrefix("Opened: Local file [[non-web URL hidden]]"), "\(output)")
            #expect(output.contains(urlFileProtocolReason), "\(output)")
            #expect(!output.contains("local-file-marker-4242"), "the open read the local file:\n\(output)")
            #expect(!output.contains("Local file heading"), "the open read the local file:\n\(output)")
            #expect(!output.contains("Interactive markdown empty"), "\(output)")

            let tabId = try #require(tabIdentifier(opened), "\(opened)")
            let read = await session.run("manage_tabs", arguments: ["action": "read", "tab_id": tabId])
            #expect(read.isError == true, "\(read.output)")
            #expect(read.output.contains(urlFileProtocolReason), "\(read.output)")
            #expect(!read.output.contains("local-file-marker-4242"), "\(read.output)")
        }
    }

    /// A page that navigates again during the second read is not chased: the open returns the
    /// second read's error, as it returned the first one's before.
    ///
    /// The second navigation waits for the second walk, which a tab too slow to settle within the
    /// wake's budget (a loaded machine) never starts: that open returns the first read's error,
    /// the same answer this test is about, so the test takes either.
    @Test func aPageThatKeepsNavigatingStillShowsTheError() async throws {
        try #require(navigationRaceBrowserIsAvailable)
        let signals = WalkSignals()
        let server = navigationRaceServer(signals)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let finished = OpenFinished()
            let open = Task {
                let result = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url + "start"])
                finished.value = true
                return result
            }
            try #require(try await waitForWalk(1, signals), "the page's DOM walk never started: \(server.requestedPaths)")
            try await navigateFixtureTab(session, server, signals, to: server.url + "again")
            if try await waitForWalk(2, signals, unless: { finished.value }) {
                try await navigateFixtureTab(session, server, signals, to: server.url + "landed")
            }
            let opened = await open.value
            let output = opened.output

            #expect(output.contains("(Interactive markdown empty: "), "\(output)")
            #expect(output.contains("navigated or closed"), "\(output)")
            #expect(!output.contains("# Landed page"), "\(output)")
            #expect(!output.contains("# Second start page"), "\(output)")
            #expect(signals.walks <= 2, "\(server.requestedPaths)")
        }
    }
}
