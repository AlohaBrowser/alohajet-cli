import Foundation
import ToolABI

/// A JAVASCRIPT DIALOG BLOCKS ITS PAGE (`ALOHAJET_DIALOG_GUARD`, off by default).
///
/// While an `alert`, `confirm`, `prompt` or `beforeunload` dialog is open the renderer waits on
/// it: every `Runtime.evaluate` on the tab hangs until the CDP backstop, so the tab "fails to
/// wake" on every later call, and only a navigation (which dismisses the dialog) revives it.
/// Nothing in this package answered `Page.javascriptDialogOpening`, so a page that opened one
/// stayed frozen for the rest of the task.
///
/// With the switch on, every tab session the tabs model attaches (``CDPTabSession``) subscribes
/// to the event and enables `Page` on attach, and answers each dialog at once from the event path
/// with `Page.handleJavaScriptDialog`: an `alert` or `beforeunload` is accepted, a `confirm` or
/// `prompt` is dismissed (the agent never confirms an action it did not choose). A dialog already
/// open when the session attaches is reported by Chrome on `Page.enable`, so the same handler
/// closes it. Each one is written to stderr as one `[dialog-guard]` line (and to ``logSink`` when
/// a host sets one), and the next tool result for that tab carries one line saying what happened
/// (``note(_:)``), after which the record is cleared.
///
/// Off, no session subscribes, `Page` is enabled only where it always was, and no result changes.
public enum PageDialogGuard {
    /// `ALOHAJET_DIALOG_GUARD=1` (or true/yes/on). Read by the tabs model when it is built.
    public nonisolated static func isEnabled() -> Bool {
        enabled(getenv("ALOHAJET_DIALOG_GUARD").map { String(cString: $0) })
    }

    nonisolated static func enabled(_ raw: String?) -> Bool {
        guard let raw else { return false }
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "yes", "on": return true
        default: return false
        }
    }

    /// Where a host sends the diagnostic line besides stderr (alohajet: its app log). `nil` by
    /// default.
    public static var logSink: (@MainActor (String) -> Void)?

    static let openingEvent = "Page.javascriptDialogOpening"
    /// The longest the message is kept, in the note and the log line.
    static let messageLimit = 300
    /// Bounds on the guard's own CDP calls, so a wedged endpoint cannot hold an attach.
    static let enableDeadlineMilliseconds: Double = 5_000
    static let handleDeadlineMilliseconds: Double = 5_000

    /// Whether a dialog of `type` is accepted. `alert` has only OK; accepting `beforeunload` lets
    /// the navigation the agent asked for go ahead. `confirm`, `prompt` and anything unknown are
    /// dismissed: cancel never performs an action the agent did not choose.
    static func accepts(_ type: String) -> Bool {
        type == "alert" || type == "beforeunload"
    }

    /// The message on one line, cut to ``messageLimit`` characters.
    static func clipped(_ message: String) -> String {
        let oneLine = message.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        guard oneLine.count > messageLimit else { return oneLine }
        return String(oneLine.prefix(messageLimit)) + "\u{2026}"
    }

    /// The one line the next tool result for the dialog's tab carries.
    static func note(_ record: PageDialogRecord) -> String {
        "A page dialog opened (\(record.type)): \"\(record.message)\". "
            + "It was \(record.accepted ? "accepted" : "dismissed") automatically."
    }

    /// The diagnostic line: `[dialog-guard] <type> on <host>: "<message>" -> <action>`.
    static func logLine(_ record: PageDialogRecord, failure: String?) -> String {
        let host = URL(string: record.url)?.host ?? (record.url.isEmpty ? "?" : record.url)
        let action = record.accepted ? "accept" : "dismiss"
        let outcome = failure.map { "\(action) failed: \($0)" } ?? (record.accepted ? "accepted" : "dismissed")
        return "[dialog-guard] \(record.type) on \(host): \"\(record.message)\" -> \(outcome)"
    }

    static func log(_ record: PageDialogRecord, failure: String?) {
        let line = logLine(record, failure: failure)
        writeToStandardError(line + "\n")
        logSink?(line)
    }

    /// `result` with the note of the dialog last closed on `tab` appended, and that record
    /// cleared; `result` itself when there is none (always, with the switch off).
    static func appendingNote(to result: RawToolResult, tab: TabHandle?) -> RawToolResult {
        guard let record = (tab as? CDPTabHandle)?.session.takePendingDialog() else { return result }
        var noted = result
        noted.output = result.output.isEmpty ? note(record) : result.output + "\n" + note(record)
        return noted
    }

    /// ``appendingNote(to:tab:)`` for the tab in use: for a host's own page tools (alohajet's
    /// `page_run_script`, `page_scroll`, ...), which act on that tab and build their results
    /// outside this package.
    public static func appendingNote(to result: RawToolResult, context: ToolExecutionContext) -> RawToolResult {
        guard let tabs = context.services?.tabsService?.window?.tabs,
              let tabId = inUseTabId(session: context.services?.session, tabs: tabs) else { return result }
        return appendingNote(to: result, tab: tabs.tab(tabId))
    }
}

/// One JavaScript dialog the guard closed: what it was, where, and what was done.
struct PageDialogRecord: Equatable, Sendable {
    let type: String
    /// Already ``PageDialogGuard/clipped(_:)``.
    let message: String
    let url: String
    let accepted: Bool
    let at: Date
}
