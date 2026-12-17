import Foundation

// MARK: - A page script its caller gave up on is stopped, not left running (ALOHAJET_STOP_OVERRUN)
//
// Every deadline in this package stops WAITING for a `Runtime.evaluate`; none stopped the script. A
// page runs one script at a time on its main thread, so an abandoned one -- a DOM walk of a 275,000
// element page (dblp: 36 s), a walk slowed by the page's own hooks (FedEx: 27-31 s), a model-written
// `page_run_script` loop -- kept the page from answering anything else, the next calls queued
// behind it and timed out too, and the tab "failed to wake" for the rest of the task.
//
// With the switch on, ``CDPClient`` remembers each page-script command (``stoppableMethods``) whose
// caller gave up (its task was cancelled, as every deadline here does, or the backstop fired), and
// while one is still outstanding on a session it checks whether the page answers a no-op evaluate
// within ``probeNanos``. If it does, the page is free (the abandoned command is waiting on a promise,
// not running) and nothing is done. If it does not, `Runtime.terminateExecution` stops whatever is
// running there, and the check repeats -- one stop is not enough when a second abandoned script is
// queued behind the first (measured: the queued one then ran its full 60 s). The page itself keeps
// working after a stop. The loop ends when no abandoned command is left on the session, after
// ``maxSeconds``, or when the connection closes.
//
// Why the check comes first: `Runtime.terminateExecution` stops the CURRENT OR NEXT script, so sent
// to an idle page it would stop one of the site's own handlers.
//
// OFF BY DEFAULT. `ALOHAJET_STOP_OVERRUN=1` turns it on; off, nothing is tracked or sent.

public enum OverrunStop {

    public static let environmentKey = "ALOHAJET_STOP_OVERRUN"

    public static func isEnabled(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        guard let raw = environment[environmentKey]?.trimmingCharacters(in: .whitespaces).lowercased() else {
            return false
        }
        return ["1", "true", "yes", "on"].contains(raw)
    }

    /// The commands that run script on the page's main thread.
    static let stoppableMethods: Set<String> = ["Runtime.evaluate", "Runtime.callFunctionOn"]

    /// How long the page has to answer the no-op check before it counts as busy.
    static let probeNanos: UInt64 = 1_000_000_000

    /// The pause after a stop before the next check.
    static let pauseNanos: UInt64 = 200_000_000

    /// The longest one session is watched.
    static let maxSeconds: TimeInterval = 60
}
