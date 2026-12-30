import Foundation
import ToolABI

// MARK: - The snapshot page_grep and page_read answer from
//
// Both tools act on the tab in use, like the other page tools, and answer from the line-numbered
// snapshot the tab's last read stored (`readPageBody`, with `pageOutline` on) -- so the line
// numbers and ids they print are the ones the model was shown. Not from a re-read: a DOM walk
// per search would cost a walk and its fixed highlight pause on every call.
//
// UNLESS THE PAGE MOVED. Each answer first compares the tab's page fingerprint (document
// generation, element count, URL, the ids on the page -- see `snapshotFingerprint`) with the one
// stored with the snapshot. A click, a typed Enter or a script that replaced the content makes
// the stored lines describe a page that is gone, and an answer from them would hand the model
// ids that no longer resolve. Then a fresh snapshot is taken with the same serialize options,
// filed as the next version, and the answer says so first: the line numbers the model holds from
// the older view no longer apply.

struct PageSnapshotLookup {
    enum Origin: Equatable {
        /// The snapshot the tab's last read stored, still current.
        case stored
        /// The page moved since `previousVersion`; this one was taken just now.
        case refreshed(previousVersion: Int)
        /// Nothing was stored for the tab; this one was taken just now.
        case fresh
    }

    let snapshot: PageSnapshot
    let origin: Origin

    /// The sentence that opens the answer when the snapshot is not the one the model last saw.
    var note: String? {
        switch origin {
        case .stored:
            return nil
        case .refreshed:
            return "The page changed since your last view; this used a fresh snapshot v\(snapshot.version)"
                + " — line numbers from earlier views no longer apply."
        case .fresh:
            return "No earlier snapshot of this page was kept; this used a fresh snapshot v\(snapshot.version)"
                + " — line numbers from any earlier view do not apply."
        }
    }
}

enum PageSnapshotLookupOutcome {
    case success(PageSnapshotLookup)
    case failure(RawToolResult)
}

/// The snapshot to answer from for `tab` in the calling session: the stored one while the page is
/// unchanged, otherwise a fresh one, filed in `store`. Throws only an abort.
func currentPageSnapshot(
    _ toolName: String, _ tab: TabHandle, _ context: ToolExecutionContext,
    store: PageSnapshotStore = pageSnapshotStore
) async throws -> PageSnapshotLookupOutcome {
    guard tabIsInteractiveWeb(tab), let agentDOM = tab.agentDOM else {
        return .failure(RawToolResult(
            output: "\(toolName) failed: the tab in use has no interactive page to search.", isError: true))
    }
    // The page this call is about, for the turn's answer receipt -- as every page tool notes it.
    if let cdpTab = tab as? CDPTabHandle {
        AnswerPageTracker.current(for: context.services).noteObservation(targetId: cdpTab.id)
    }
    let scope = context.sessionId
    let stored = store.snapshot(scope: scope, tabId: tab.id)
    let fingerprints = tab as? PageFingerprintReading
    if let stored {
        // A tab with no way to tell keeps its snapshot until the next read replaces it.
        guard let fingerprints else { return .success(PageSnapshotLookup(snapshot: stored, origin: .stored)) }
        let now = await fingerprints.currentPageFingerprint(context.signal)
        if !AgentBrowserBridge.pageMoved(before: stored.fingerprint, after: now) {
            return .success(PageSnapshotLookup(snapshot: stored, origin: .stored))
        }
    }

    let serializeOptions = stored?.serializeOptions
        ?? (context.services?.webExtractionOptions ?? .baseline).domSerializeOptions(includeUrls: includeUrlsInMarkdownEnabled())
    let readPage: () async throws -> ToolABI.InteractMarkdownResult = {
        try await agentDOM.getInteractMarkdown(false, false, serializeOptions: serializeOptions, signal: context.signal)
    }
    var read: ToolABI.InteractMarkdownResult
    do {
        read = try await readPage()
        // A page that navigated during the read is read again, once, on the document it landed
        // on, if the read gate lets that address through -- as `manage_tabs read` does.
        switch try await readSettlingNavigationRace(
            read, tab, context.services?.tabsService?.window?.tabs, context.signal, readAgain: readPage) {
        case .firstRead:
            break
        case let .readAgain(landed):
            read = landed
        case let .refused(reason):
            return .failure(RawToolResult(output: reason, isError: true))
        case .stopped:
            return .failure(RawToolResult(output: executionStoppedError, isError: true))
        }
    } catch {
        if context.signal.aborted || isAbortLikeError(error) { throw error }
        return .failure(RawToolResult(output: "\(toolName) failed: the page could not be read: \(error)", isError: true))
    }
    let text = read.snapshotMarkdown.isEmpty ? read.markdown : read.snapshotMarkdown
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        let reason = read.diagnostics.domError ?? read.diagnostics.serializeError
        return .failure(RawToolResult(
            output: "\(toolName) failed: the page has no text to search\(reason.map { " (\($0))" } ?? "").",
            isError: true))
    }
    let fingerprint = await fingerprints?.currentPageFingerprint(context.signal)
    let snapshot = store.store(
        scope: scope, tabId: tab.id, url: tab.url,
        title: tab.title?.isEmpty == false ? tab.title : nil,
        text: text, fingerprint: fingerprint, serializeOptions: serializeOptions)
    return .success(PageSnapshotLookup(
        snapshot: snapshot, origin: stored.map { .refreshed(previousVersion: $0.version) } ?? .fresh))
}

/// The number a caller passed for `key`, as an `Int` clamped into `range`, or `fallback` when it
/// passed none. A cap, so out-of-range values are clamped, not refused -- the choice `get_text`
/// makes for `max_chars` and `page_wait_for` for `timeout_ms`.
func clampedInt(_ input: WorkflowValue?, _ key: String, _ range: ClosedRange<Int>, default fallback: Int) -> Int {
    guard let raw = PageToolInput.number(input, key) else { return fallback }
    return min(max(intSaturating(raw), range.lowerBound), range.upperBound)
}
