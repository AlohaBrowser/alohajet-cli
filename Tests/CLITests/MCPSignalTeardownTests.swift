import Foundation
#if canImport(Glibc)
import Glibc
#endif
import Dispatch
import CDP
import ToolABI
import Testing

// A signalled `alohajet mcp --launch` must DIE. Not "kill the browser and keep
// breathing" — die. `--launch` is the lane whose browser the server OWNS: the default
// lane joins the shared browser, which outlives every command on purpose and is ended
// by `alohajet quit` alone, so there is nothing there for a signal to reap.
//
// The acceptance test this replaces checked the browser and the profile were gone and
// went green while the server itself hung forever: `browser.terminate()` ran, and the
// next line, `fflush(NULL)`, deadlocked on the `FILE` lock the stdin reader holds inside
// `getdelim` for as long as the host stays quiet. An MCP host that signals its server
// rather than closing the pipe waited on a process that was never going to exit. So the
// assertion below is the EXIT — status and wall clock — with the browser and profile
// checks kept, and it is run for both endings a host can produce: a signal, and EOF.

/// The browser this suite runs: `ALOHAJET_BROWSER`, else a system Chrome. Without one the suite
/// is skipped, as `RealBrowserE2ETests` is — otherwise the CLI downloads Chrome for Testing
/// inside the 90 s answer budget below, once per case, into each case's throwaway home (196 MB
/// on linux-arm64, which outlasts that budget). `ALOHAJET_REQUIRE_BROWSER=1` runs it anyway,
/// and then a browser that does not come up is a failure.
private nonisolated let browserExecutable = ProcessInfo.processInfo.environment["ALOHAJET_BROWSER"] ?? ChromeLauncher.defaultExecutablePath
private nonisolated let browserIsAvailable = ChromeLauncher(executablePath: browserExecutable).isAvailable
private nonisolated let browserIsRequired = ProcessInfo.processInfo.environment["ALOHAJET_REQUIRE_BROWSER"] == "1"

@Suite("mcp signal teardown", .serialized,
       .enabled(if: browserIsAvailable || browserIsRequired, Comment(rawValue: "no browser at \(browserExecutable)")))
struct MCPSignalTeardownTests {

    @Test func sigtermExitsAndTakesTheBrowserWithIt() async throws {
        try await teardown(ending: .signal(SIGTERM), expectedStatus: 128 + SIGTERM)
    }

    @Test func sigintExitsAndTakesTheBrowserWithIt() async throws {
        try await teardown(ending: .signal(SIGINT), expectedStatus: 128 + SIGINT)
    }

    @Test func closingStdinExitsAndTakesTheBrowserWithIt() async throws {
        try await teardown(ending: .eof, expectedStatus: 0)
    }

    private enum Ending {
        case signal(Int32)
        case eof
    }

    private func teardown(ending: Ending, expectedStatus: Int32) async throws {
        // This test writes to a child it has just signalled, so the write can land on a
        // pipe whose reader is already gone. On Linux the default SIGPIPE disposition
        // then kills the TEST process — reported as "Exited with unexpected signal code
        // 13", taking the whole CLITests target with it — and `try?` cannot catch a
        // signal. Darwin never showed it, and neither did CI, because the package did
        // not compile on Linux until now and so these tests had never once run there.
        signal(SIGPIPE, SIG_IGN)

        let binary = try alohajetBinary.get()
        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("alohajet-mcp-signal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var completed = false
        let started = DispatchTime.now().uptimeNanoseconds
        let browserStderr = sandbox.appendingPathComponent("browser.stderr")
        let browserPID = sandbox.appendingPathComponent("browser.pid")
        let cliStderr = sandbox.appendingPathComponent("cli.stderr")
        func phase(_ name: String) {
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000
            diagnostic("ending=\(ending) phase=\(name) elapsed=\(elapsed)s")
        }
        defer {
            phase(completed ? "complete" : "failed-retained-at=\(sandbox.path)")
            if completed {
                try? FileManager.default.removeItem(at: sandbox)
            } else {
                // Only files created by this fixture; never look for a host log.
                for url in [cliStderr, browserStderr] {
                    let tail = ((try? Data(contentsOf: url)) ?? Data()).suffix(4_096)
                    diagnostic("\(url.lastPathComponent): \(String(decoding: tail, as: UTF8.self))")
                }
            }
        }

        let stdin = Pipe(), stdout = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = ["--launch", "mcp"]
        var environment = ProcessInfo.processInfo.environment
        // The launched browser's throwaway profile lands here, which is how the checks
        // below can name it. Only honoured because the CLI reads `$TMPDIR` — see
        // `ToolABI.temporaryDirectory`.
        // Chrome appends com.google.Chrome.XXXXXX/SingletonSocket to TMPDIR.
        // Keep that AF_UNIX path short even when /tmp canonicalizes to /private/tmp;
        // the longer diagnostic sandbox must not contribute to the socket path.
        // mkdtemp atomically creates a fresh 0700 directory without reading host data.
        var template = Array("/tmp/ajm-XXXXXX".utf8CString)
        let browserTemp = try template.withUnsafeMutableBufferPointer { buffer -> URL in
            guard let path = mkdtemp(buffer.baseAddress!) else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            return URL(fileURLWithPath: String(cString: path), isDirectory: true)
        }
        phase("browser-temp=\(browserTemp.path)")
        defer {
            if completed {
                // Profile disappearance is asserted before removing this root.
                // Remove only the exact mkdtemp child, never its canonical /tmp parent.
                do { try FileManager.default.removeItem(at: browserTemp) }
                catch { Issue.record("could not remove owned browser temp: \(error)") }
            } else {
                phase("browser-temp-retained-at=\(browserTemp.path)")
            }
        }
        environment["TMPDIR"] = browserTemp.path
        // A home of its own (see `runCLI`): with the real one the CLI kept its HTTP storage
        // in the user's `~/Library/HTTPStorages/alohajet` (measured).
        let home = sandbox.appendingPathComponent("home", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        environment["HOME"] = home.path
        environment["CFFIXED_USER_HOME"] = home.path
        for key in ["BASH_ENV", "ENV", "ZDOTDIR"] { environment.removeValue(forKey: key) }
        // exec preserves the actual browser PID/signals. Redirect at its owned launch
        // boundary so production cleanup cannot unlink the sole diagnostic copy.
        // The fixture opens only about:blank, with a throwaway profile.
        if browserIsAvailable {
            let wrapper = sandbox.appendingPathComponent("chrome-with-diagnostics")
            func quoted(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'" }
            let script = "#!/bin/sh\numask 077\nprintf '%s\\n' \"$$\" > \(quoted(browserPID.path))\nexec \(quoted(browserExecutable)) \"$@\" 2> \(quoted(browserStderr.path))\n"
            try script.write(to: wrapper, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: wrapper.path)
            environment["ALOHAJET_BROWSER"] = wrapper.path
        }
        process.environment = environment
        process.standardInput = stdin
        process.standardOutput = stdout
        FileManager.default.createFile(atPath: cliStderr.path, contents: nil,
                                       attributes: [.posixPermissions: 0o600])
        let stderrSink = try FileHandle(forWritingTo: cliStderr)
        defer { try? stderrSink.close() }
        process.standardError = stderrSink
        try process.run()
        phase("cli-started-pid=\(process.processIdentifier)")
        let progress = FixtureProgress(process: process, browserPID: browserPID, started: started)
        defer {
            progress.stop()
            // Also reap our own CLI on an early #require failure.
            if process.isRunning {
                process.terminate()
                if !waitForExit(process, within: 10) {
                    kill(process.processIdentifier, SIGKILL)
                    _ = waitForExit(process, within: 2)
                }
            }
            if !completed { stopOwnedBrowser(pidFile: browserPID) }
            phase(process.isRunning ? "cli-still-running" : "cli-exit-status=\(process.terminationStatus)")
        }

        let reader = LineReader(stdout.fileHandleForReading)
        func send(_ json: String) { try? stdin.fileHandleForWriting.write(contentsOf: Data((json + "\n").utf8)) }

        phase("initialize-send")
        send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#)
        _ = try #require(await reader.line(within: 15), "no answer to initialize")

        phase("initialize-received")

        // The browser is built on the first tools/call, and only then is the signal
        // reaper installed. A server with no browser has nothing to hang on.
        phase("tools-call-send")
        send(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"manage_tabs","arguments":{"action":"open","url":"about:blank"}}}"#)
        let answer = try #require(await reader.line(within: 90), "no answer to tools/call")
        phase("tools-call-received")
        // Not a skip: without a browser the suite is skipped above, by the trait.
        if answer.contains("Could not reach a browser") {
            process.terminate()
            _ = await exited(process, within: 10)
            Issue.record("no browser came up: \(answer)")
            return
        }

        let profiles = launchedProfiles(in: browserTemp)
        #expect(!profiles.isEmpty, "the tools/call launched no browser profile under \(sandbox.path)")

        phase("ending-send")
        switch ending {
        case .signal(let number): kill(process.processIdentifier, number)
        case .eof: try? stdin.fileHandleForWriting.close()
        }

        // THE ASSERTION. Twenty seconds is two orders of magnitude over the measured
        // teardown (0.15s signalled, 0.25s at EOF) and still finite, which "hangs
        // forever" is not. The margin is for the EOF ending, which reaps the browser
        // gracefully — `terminate()` alone may spend 7s escalating on a loaded machine.
        guard await exited(process, within: 20) else {
            kill(process.processIdentifier, SIGKILL)
            Issue.record("alohajet mcp did not exit within 20s of \(ending)")
            return
        }
        phase("exit-observed-status=\(process.terminationStatus)")
        #expect(process.terminationStatus == expectedStatus)
        let profilesGone = launchedProfiles(in: browserTemp).isEmpty
        #expect(profilesGone, "the throwaway profile outlived the server")
        let browserGone = !ownedBrowserIsAlive(pidFile: browserPID)
        #expect(browserGone, "the owned browser process outlived the server")
        completed = !profiles.isEmpty && process.terminationStatus == expectedStatus && profilesGone && browserGone
    }

    private func launchedProfiles(in sandbox: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: sandbox.path)) ?? []
        return names.filter { $0.hasPrefix("alohajet-cdp-") }
            .map { sandbox.appendingPathComponent($0, isDirectory: true) }
    }

    /// A wait with a deadline, POLLED — the same shape as `ChromeLauncher.waitForExit`,
    /// and for the same reason twice over. `waitUntilExit()` blocks, and a server that
    /// never exits is precisely the defect under test, so the wait has to be able to give
    /// up. And `waitUntilExit()` is itself unreliable here: measured, on roughly one full
    /// `swift test` in ten, it never returned for a child that had ALREADY exited —
    /// captured at the deadline as `isRunning=false kill0=false status=0`, i.e. the
    /// process was gone and reaped while the wait sat there. Foundation loses the
    /// termination wakeup when many `Process`es are spawned and reaped at once, which is
    /// exactly what the rest of this suite does. `isRunning` reads the reaped state
    /// directly and cannot miss it.
    private func waitForExit(_ process: Process, within seconds: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while process.isRunning {
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return true
    }

    /// ``waitForExit(_:within:)`` for the test's own waits, SUSPENDED rather than asleep.
    /// They run on the cooperative pool, three threads wide on a hosted macOS runner, and
    /// a 20 s `Thread.sleep` there is a third of every async test's capacity gone. Only
    /// the cleanup in a `defer`, which cannot await, still blocks.
    private func exited(_ process: Process, within seconds: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while process.isRunning {
            if Date() >= deadline { return false }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return true
    }

    private func ownedBrowserPID(pidFile: URL) -> Int32? {
        (try? String(contentsOf: pidFile, encoding: .utf8))
            .flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .flatMap { $0 > 0 ? $0 : nil }
    }

    private func ownedBrowserIsAlive(pidFile: URL) -> Bool {
        guard let pid = ownedBrowserPID(pidFile: pidFile) else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    /// On failure, signal only the PID recorded by our exec wrapper. Retain both
    /// owned roots for diagnosis; never search host processes or temporary roots.
    private func stopOwnedBrowser(pidFile: URL) {
        guard let pid = ownedBrowserPID(pidFile: pidFile), ownedBrowserIsAlive(pidFile: pidFile) else { return }
        kill(pid, SIGTERM)
        let deadline = Date().addingTimeInterval(2)
        while ownedBrowserIsAlive(pidFile: pidFile), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if ownedBrowserIsAlive(pidFile: pidFile) { kill(pid, SIGKILL) }
    }

}

/// Newline-delimited reads off a pipe, with a deadline. A blocking `read` on the test
/// thread would wedge the run on the very failure this file exists to catch, so the
/// reading happens on a thread and the test polls what has landed.
private final class LineReader: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private var lines: [String] = []

    init(_ handle: FileHandle) {
        Thread { [self] in
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { return }
                lock.lock()
                buffer.append(chunk)
                while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                    lines.append(String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self))
                    buffer.removeSubrange(buffer.startIndex...newline)
                }
                lock.unlock()
            }
        }.start()
    }

    func line(within seconds: TimeInterval) async -> String? {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            if let next = takeLine() { return next }
            try? await Task.sleep(nanoseconds: 10_000_000)
        } while Date() < deadline
        return nil
    }

    private func takeLine() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return lines.isEmpty ? nil : lines.removeFirst()
    }
}

/// Progress from a private timer queue remains visible when MainActor is occupied.
/// Only one actor probe may be pending, and stopping cancels further probes.
private final class FixtureProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    private var pending = false
    private var probe: Task<Void, Never>?
    private var lastAck: UInt64
    private let timer: DispatchSourceTimer

    init(process: Process, browserPID: URL, started: UInt64) {
        lastAck = started
        timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "mcp-fixture-progress"))
        timer.schedule(deadline: .now() + 5, repeating: 5)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.lock.lock()
            defer { self.lock.unlock() }
            guard !self.stopped else { return }
            let now = DispatchTime.now().uptimeNanoseconds
            let pid = (try? String(contentsOf: browserPID, encoding: .utf8))
                .flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            let browserAlive = pid.map { kill($0, 0) == 0 || errno == EPERM }
            diagnostic("progress elapsed=\(Double(now - started) / 1e9)s cliPID=\(process.processIdentifier) running=\(process.isRunning) ownBrowserPID=\(String(describing: pid)) alive=\(String(describing: browserAlive)) mainActorAckAge=\(Double(now - self.lastAck) / 1e9)s")
            if !self.pending {
                self.pending = true
                self.probe = Task { @MainActor [weak self] in
                    guard !Task.isCancelled else { return }
                    self?.acknowledge()
                }
            }
        }
        timer.resume()
    }

    private func acknowledge() {
        lock.lock()
        defer { lock.unlock() }
        guard !stopped else { return }
        lastAck = DispatchTime.now().uptimeNanoseconds
        pending = false
        probe = nil
    }

    func stop() {
        lock.lock()
        stopped = true
        let activeProbe = probe
        probe = nil
        lock.unlock()
        activeProbe?.cancel()
        timer.cancel()
    }
}

private func diagnostic(_ message: String) {
    writeToStandardError("[mcp-fixture] " + message + "\n")
}
