import Foundation
import ToolABI

/// The executable `manage_tabs` tool. Returns the per-action text output unwrapped — the
/// executor wraps it in the tool-result envelope.
@MainActor public final class ManageTabsExecutorTool: ExecutorTool {
    public let name = "manage_tabs"

    public init() {}

    public func execute(_ input: WorkflowValue?, _ context: ToolExecutionContext) async throws -> RawToolResult {
        guard let tabsWindow = context.services?.tabsService?.window else {
            return RawToolResult(output: "Tabs service not available.", isError: true)
        }
        guard let session = context.services?.session else {
            return RawToolResult(output: "Browser session not available.", isError: true)
        }

        let tabId = Self.string(input, "tab_id") ?? Self.legacySpelled(input, "tabId")
        let url = Self.string(input, "url")
        // AN OMITTED `action` WITH A `url` HAS ONE MEANING, so do it instead of spending a round
        // to discover the schema. Measured across the last 40 run directories: 13 `Unknown action:` results
        // over 5 of the 5 rows carrying a trace — every row paid it, the worst five times — and the model
        // recovered by trial and error, typically on its third round. On the cheap rung a wasted round is
        // ~800 reasoning tokens and a step off the budget.
        //
        // `tab_id` is NOT inferred: read, close and use all take one, so choosing among them would be a
        // real guess and would silently do the wrong thing. Only the unambiguous case is filled in.
        let requested = Self.string(input, "action") ?? ""
        let action = canonicalManageTabsAction(requested.isEmpty && url != nil ? "open" : requested)
        let webExtractionOptions = context.services?.webExtractionOptions ?? .baseline
        let ctx = ManageTabsActionContext(
            sessionId: context.sessionId,
            toolCallId: context.toolCallId,
            session: session,
            abortSignal: context.signal,
            webExtractionOptions: webExtractionOptions,
            answerPageTracker: AnswerPageTracker.current(for: context.services)
        )

        let result: TabToolResult
        switch action {
        case "list":
            // Titles and URLs in the model are caches, and only the tools that touched a
            // tab ever wrote to them: a page the agent navigated listed under the OLD
            // page's title, and a tab nobody read listed as "Untitled". One
            // `Target.getTargets` for the window fixes every row, adds the tabs the model
            // has not seen, such as one a click opened, and drops the ones that closed.
            if let live = tabsWindow.tabs as? BrowserTabSyncing {
                await live.syncTabsWithBrowser()
            }
            result = manageTabsList(tabsWindow, session, askingChat: context.sessionId)
        case "read":
            // READ WITHOUT A tab_id READS THE TAB IN USE -- the one every page tool addresses, so
            // there is nothing to guess. A model that had only that tab's page in mind (after a
            // replay, after a click) listed the tabs first to learn its id: one round for nothing.
            guard let tabId = tabId ?? inUseTabId(session: session, tabs: tabsWindow.tabs) else {
                return RawToolResult(
                    output: "No tab is in use, so read needs a tab_id: call list for the ids, or open a page.",
                    isError: true)
            }
            // The baseline default is `true`, so an omitted argument keeps the prior
            // `!= false` behavior.
            let includeScreenshot = resolveIncludeScreenshot(
                explicit: Self.bool(input, "include_screenshot"),
                default: webExtractionOptions.defaultIncludeScreenshot)
            result = await manageTabsRead(tabId, tabsWindow, ctx, includeScreenshot)
        case "open":
            guard let url else {
                return RawToolResult(output: "url is required for open action", isError: true)
            }
            // Anything that is not "user" is the agent, collapsed here rather than compared
            // again downstream: an unrecognized value must not land half-way, opening an agent
            // tab that is then not taken into use. A tab opened FOR the user never is — the
            // page tools address the agent's own tabs.
            let controlledBy = Self.string(input, "controlled_by") == "user" ? "user" : "agent"
            let use = controlledBy == "agent"
                && (Self.bool(input, "use") ?? Self.legacyBool(input, "focus")) != false
            // `open` returns the page too: two actions that return the same thing must not
            // disagree about what "the page" includes.
            let openIncludeScreenshot = resolveIncludeScreenshot(
                explicit: Self.bool(input, "include_screenshot"),
                default: webExtractionOptions.defaultIncludeScreenshot)
            result = await manageTabsOpen(url, tabsWindow, ctx, use, controlledBy, openIncludeScreenshot)
        case "close":
            guard let tabId else {
                return RawToolResult(output: "tab_id is required for the close action", isError: true)
            }
            result = await manageTabsClose(tabId, tabsWindow, ctx)
        case "use":
            guard let tabId else {
                return RawToolResult(output: "tab_id is required for the use action", isError: true)
            }
            result = await manageTabsUse(tabId, tabsWindow, ctx)
        case "unuse":
            result = manageTabsUnuse(ctx)
        default:
            // NAME THE VALID ACTIONS AND THE SHAPE. `Unknown action: ` with an empty action told the
            // caller neither what was missing nor what was allowed, which is why recovery took rounds
            // instead of one retry.
            let valid = "list, read, open, close, use, unuse"
            let got = requested.isEmpty ? "no action was given" : "got \(requested)"
            return RawToolResult(
                output: "manage_tabs needs \"action\" — one of: \(valid). \(got). "
                    + "To open a page use {\"action\":\"open\",\"url\":\"…\"}; "
                    + "to read one use {\"action\":\"read\",\"tab_id\":\"…\"}.",
                isError: true)
        }

        return RawToolResult(
            output: result.output ?? "", isError: result.isError ? true : nil,
            metadata: result.tabIdentity?.metadata,
            images: result.images)
    }

    static func string(_ input: WorkflowValue?, _ key: String) -> String? {
        guard case let .object(fields)? = input, case let .string(value)? = fields[key] else { return nil }
        return value
    }

    static func bool(_ input: WorkflowValue?, _ key: String) -> Bool? {
        guard case let .object(fields)? = input, case let .bool(value)? = fields[key] else { return nil }
        return value
    }

    /// Reads a parameter under its un-advertised legacy name, counting the hit. Counted on
    /// read and not on use: a `tabId` in a call whose action ignores it is still evidence the
    /// old spelling is in circulation. See the shim note below ``manageTabsLegacyWireHits``.
    static func legacySpelled(_ input: WorkflowValue?, _ key: String) -> String? {
        guard let value = string(input, key) else { return nil }
        manageTabsLegacyWireHits[key, default: 0] += 1
        return value
    }

    /// ``legacySpelled`` for a boolean: `open`'s background flag used to be `focus`, and a
    /// replayed `focus: false` that goes unread opens a tab that takes over every later page
    /// call — the opposite of what the caller asked for, with no error anywhere.
    static func legacyBool(_ input: WorkflowValue?, _ key: String) -> Bool? {
        guard let value = bool(input, key) else { return nil }
        manageTabsLegacyWireHits[key, default: 0] += 1
        return value
    }
}

// MARK: - Legacy wire compatibility — TEMPORARY, one release

// This tool used to spell its tab parameter `tabId`, its selection actions `focus` / `unfocus`,
// and `open`'s background flag `focus: false`; the spelling here (`tab_id`, `use` / `unuse`,
// `use: false`) is the one that survives. But a compacted transcript and a resumed session both
// replay whatever spelling they were RECORDED with, so refusing the old one makes the model
// spend retries on a call that worked when it made it. The synonyms are therefore accepted and
// deliberately NOT advertised: the schema names the canonical spelling only, so nothing new ever
// learns them.
//
// RETIRED ON EVIDENCE, NOT ON A GUESS: when ``manageTabsLegacyWireHits`` stays empty across a
// release, every transcript still in circulation has been re-recorded in the current spelling,
// and the three call sites (`legacySpelled` and `legacyBool` above, `canonicalManageTabsAction`
// below) go with it.

/// How often each un-advertised legacy spelling — `"tabId"`, `"focus"`, `"unfocus"` — has been
/// accepted in this process. Never reset, so a host can read it at shutdown.
///
/// `@MainActor` is written out because the module's default isolation did not reach this global:
/// without the attribute every reference from another module is rejected as unisolated shared
/// mutable state.
@MainActor public private(set) var manageTabsLegacyWireHits: [String: Int] = [:]

/// Translates a legacy action synonym to the canonical one, counting it on the way through.
private func canonicalManageTabsAction(_ requested: String) -> String {
    switch requested {
    case "focus", "unfocus":
        manageTabsLegacyWireHits[requested, default: 0] += 1
        return requested == "focus" ? "use" : "unuse"
    default:
        return requested
    }
}

/// Baseline `default` is `true`, so an omitted argument still yields a screenshot; a
/// text-first policy passes `default: false` and the model must ask for one explicitly.
func resolveIncludeScreenshot(explicit: Bool?, default fallback: Bool) -> Bool {
    explicit ?? fallback
}

/// How a read's code blocks read, said after the view's description on a page that holds one: a
/// `<pre>` is one fenced block, each control in it in its place in the line with its id, and page
/// text that would look like a fence is escaped. Only a read that asked for code blocks says it
/// (``DomSerializeOptions/codeBlocks``): any other prints neither a block nor an escape.
let codeBlockSentence = " A ``` fenced block is the page's code as it shows it, each control in it carrying its {aloha-id} marker in place in the line; a line starting with \\``` is page text, not a fence."

struct ManageTabsActionContext {
    let sessionId: String
    let toolCallId: String
    let session: ChatModeSession
    let abortSignal: AbortSignal?
    /// Resolved at the CLI composition root; `.baseline` keeps an unwired call site at the
    /// exact prior behavior.
    var webExtractionOptions: AgentWebExtractionOptions = .baseline
    /// The calling chat's answer-page tracker (``AnswerPageTracker/current(for:)``): a read notes
    /// its page there, and a close of that page waits in it.
    var answerPageTracker: AnswerPageTracker = .current
}

/// Returns `nil` on success, or the error result the calling action should return.
func ensureTabAwake(_ tab: TabHandle, _ signal: AbortSignal?) async -> TabToolResult? {
    if let abortedBefore = abortedResultOrNull(signal?.aborted == true) { return abortedBefore }

    let wakeResult: WakeResult
    do {
        wakeResult = try await tab.wake(signal)
    } catch {
        if signal?.aborted == true || isAbortLikeError(error) {
            return TabToolResult(output: executionStoppedError, isError: true)
        }
        let message = (error as? AbortSignalError)?.message ?? "\(error)"
        return TabToolResult(output: "Tab \"\(tab.id)\" is unavailable because it failed to wake: \(message)", isError: true)
    }

    if let abortedAfter = abortedResultOrNull(signal?.aborted == true) { return abortedAfter }

    if wakeResult.ok { return nil }
    return TabToolResult(output: wakeResult.message ?? "", isError: true)
}

/// Whether a page read came back without the page because the page navigated while it ran
/// (``isBenignNavigationRaceMessage(_:)``). A DOM read that failed for any other reason is not.
func readLostToNavigation(_ result: ToolABI.InteractMarkdownResult) -> Bool {
    result.diagnostics.domError.map(isBenignNavigationRaceMessage) ?? false
}

/// What ``readSettlingNavigationRace(_:_:_:_:readAgain:)`` leaves the caller with.
enum NavigationRaceRead {
    /// The first read stands: it did not race, or the tab did not settle after it.
    case firstRead
    /// The page the navigation landed on, read once more.
    case readAgain(ToolABI.InteractMarkdownResult)
    /// The navigation landed on an address the read gate refuses (a local file, any other
    /// non-web scheme, a blank tab): the gate's reason, and no read of that page.
    case refused(reason: String)
    /// The turn was stopped while the tab settled or was read again.
    case stopped
}

/// A PAGE THAT NAVIGATED DURING ITS READ is read again, once, after the tab settles on its new
/// document. The load wait before `first` saw the page it was asked for; a navigation that starts
/// after it -- the page's own redirect, or the browser reloading the tab right after its first
/// load -- fails the read with the error the page tools already treat as a navigation race, and
/// `first` holds no page at all, only that error.
///
/// The settle is the wake that gated the first read, then the listing, so the tab's address is
/// the one it shows now. The read gate runs again on that address before `readAgain`: the gate
/// that ran before the first read judged the page that is gone, and the page tools never read a
/// tab the gate refuses. A tab that does not settle keeps the first read, and a second read that
/// races too is returned as it is, error and all: one more read, never a chase. A read that did
/// not race costs nothing here: the check looks at its diagnostics.
func readSettlingNavigationRace(
    _ first: ToolABI.InteractMarkdownResult, _ tab: TabHandle, _ tabs: TabsModel?, _ signal: AbortSignal?,
    readAgain: () async throws -> ToolABI.InteractMarkdownResult
) async rethrows -> NavigationRaceRead {
    guard readLostToNavigation(first) else { return .firstRead }
    guard await ensureTabAwake(tab, signal) == nil else {
        return signal?.aborted == true ? .stopped : .firstRead
    }
    if let live = tabs as? BrowserTabSyncing { await live.syncTabsWithBrowser() }
    if signal?.aborted == true { return .stopped }
    if case let .rejected(reason) = validateTabUrl(TabUrlInput(url: tab.url)) { return .refused(reason: reason) }
    let second = try await readAgain()
    if signal?.aborted == true { return .stopped }
    return .readAgain(second)
}

func tabIsInteractiveWeb(_ tab: TabHandle) -> Bool {
    isInteractiveWebTab(InteractiveTabDescriptor(tabType: tab.tabType, hasAgentDom: tab.agentDOM != nil))
}

/// One tab row per tab the agent is shown (``tabsShownToAgent(_:inUseTabId:)``), in the tabs
/// model's order, as `askingChat` is told it. The count says how many empty tabs it left out,
/// so the agent never tells the user a smaller number than the tab strip shows.
func manageTabsList(_ tabsWindow: TabsWindow, _ session: ChatModeSession?, askingChat: String) -> TabToolResult {
    let tabsModel = tabsWindow.tabs
    let inUse = inUseTabId(session: session, tabs: tabsModel)
    let shown = tabsShownToAgent(tabsModel, inUseTabId: inUse)
    let rows = shown.map { TabRow($0, inUseTabId: inUse) }
    let lines = rows.map { "- \(renderTabRow($0, askingChat: askingChat))" }
    let emptyTabsNotShown = tabsModel.orderedTabs.count - shown.count
    let countNote = emptyTabsNotShown == 0 ? ""
        : " (\(emptyTabsNotShown) empty \(emptyTabsNotShown == 1 ? "tab" : "tabs") not shown)"
    return TabToolResult(
        output: "\(rows.count) tab(s) open\(countNote):\n\n\(lines.joined(separator: "\n"))",
        tabs: rows)
}

/// The text of `tab`'s tab row for the calling chat, rendered at the moment of the call.
func renderedTabRow(_ tab: TabHandle, _ tabsWindow: TabsWindow, _ ctx: ManageTabsActionContext) -> String {
    let row = TabRow(tab, inUseTabId: inUseTabId(session: ctx.session, tabs: tabsWindow.tabs))
    return renderTabRow(row, askingChat: ctx.sessionId)
}

/// The tab row, with the page below it.
func manageTabsRead(_ tabId: String, _ tabsWindow: TabsWindow, _ ctx: ManageTabsActionContext, _ includeScreenshot: Bool) async -> TabToolResult {
    // The browser's listing first, so a tab closed since the last one is not found and the
    // gate judges the address the tab shows now.
    if let live = tabsWindow.tabs as? BrowserTabSyncing { await live.syncTabsWithBrowser() }
    guard let tab = tabsWindow.tabs.tab(tabId) else {
        return TabToolResult(output: "Tab \"\(tabId)\" not found.", isError: true)
    }
    var result = await readPageBody(tab, tabsWindow, ctx, includeScreenshot)
    if !result.isError {
        // Rendered after the read: the title is the loaded page's, and the id the one the
        // tab attached under.
        result.output = "\(renderedTabRow(tab, tabsWindow, ctx))\n\(result.output ?? "")"
    }
    return result
}

/// What `read` returns below the tab row: the viewport line, then the page. `open` puts it
/// under its own row, so no result describes one tab twice.
///
/// `takenIntoUse`: the caller puts the tab in use right after this read (`open`), so it counts
/// as the tab in use already.
private func readPageBody(_ tab: TabHandle, _ tabsWindow: TabsWindow, _ ctx: ManageTabsActionContext, _ includeScreenshot: Bool, takenIntoUse: Bool = false) async -> TabToolResult {
    let tabsModel = tabsWindow.tabs
    if case let .rejected(reason) = validateTabUrl(TabUrlInput(url: tab.url)) {
        return TabToolResult(output: reason, isError: true)
    }

    if let abortedBeforeWake = abortedResultOrNull(ctx.abortSignal?.aborted == true) { return abortedBeforeWake }

    if let wakeFailure = await ensureTabAwake(tab, ctx.abortSignal) { return wakeFailure }

    // The title after the load, not the one the tab was born with. The load wait writes
    // it only on its polling leg, so a tab that finished via the lifecycle event arrives
    // here with no title.
    if let live = tabsModel as? BrowserTabSyncing { await live.syncTabsWithBrowser() }

    do {
        var url = tab.url
        // The id the caller should use from here on. A tab this session just opened was
        // addressed by the provisional id it was allocated with; now that it is attached,
        // its real Chrome target id is the one that outlives this process.
        let tabId = tab.id

        if tabIsInteractiveWeb(tab), let agentDOM = tab.agentDOM {
            let includeUrls = includeUrlsInMarkdownEnabled()

            if let abortedBeforeDom = abortedResultOrNull(ctx.abortSignal?.aborted == true) { return abortedBeforeDom }

            // Call the interactive DOM-build/serialize read directly with the turn's
            // abort signal, with no enclosing timeout/race. The underlying
            // `Runtime.evaluate` calls are each bounded by `CDPClient.send`'s
            // cancellation-aware backstop, so a wedged page cannot hang the turn, and
            // an interrupt unwinds the read via the abort signal.
            // At the baseline (every improvement off) this is exactly
            // `DomSerializeOptions(includeUrls: includeUrls)` — the prior call.
            let serializeOptions = ctx.webExtractionOptions.domSerializeOptions(includeUrls: includeUrls)
            let readPage: () async throws -> ToolABI.InteractMarkdownResult = {
                try await agentDOM.getInteractMarkdown(
                    includeScreenshot, false, serializeOptions: serializeOptions,
                    signal: ctx.abortSignal)
            }

            var interactResult = try await readPage()
            if let abortedAfterDom = abortedResultOrNull(ctx.abortSignal?.aborted == true) { return abortedAfterDom }

            // A page that navigated during the read is read again, once, on the document the
            // navigation landed on, if the read gate lets that address through; the row and the
            // address returned name that page (see `readSettlingNavigationRace`).
            switch try await readSettlingNavigationRace(interactResult, tab, tabsModel, ctx.abortSignal, readAgain: readPage) {
            case .firstRead:
                break
            case let .readAgain(landed):
                interactResult = landed
                url = tab.url
            case let .refused(reason):
                return TabToolResult(output: reason, isError: true)
            case .stopped:
                return TabToolResult(output: executionStoppedError, isError: true)
            }

            // A CAPTCHA the host cleared after the read leaves this result describing a
            // page that is no longer there, so the remediated page is read AGAIN — once,
            // and only when the host says the page actually changed. Probed rather than
            // required, like the other tab seams: nothing in this package conforms, so
            // with no host behind it this is one read, as it was.
            //
            // A remediation that passed can also have moved the tab to another document,
            // so the listing is taken again: the row the caller prints above this body,
            // and the address returned with it, name the page the second read describes.
            if let remediating = tab as? PageReadRemediating,
               await remediating.remediateAfterRead(ctx.abortSignal) {
                if let abortedAfterRemediation = abortedResultOrNull(ctx.abortSignal?.aborted == true) { return abortedAfterRemediation }
                interactResult = try await readPage()
                if let live = tabsModel as? BrowserTabSyncing { await live.syncTabsWithBrowser() }
                url = tab.url
            }

            var sections: [String] = []
            if let viewport = viewportLine(tab) { sections.append(viewport) }
            // THE PAGE'S MAIN HEADING, in receipt form, so a run that reads its answer from the
            // page leaves the mint a real selector for the read step (see `MainHeadingProbe`).
            if let cdpTab = tab as? CDPTabHandle {
                let headingLine = await makePageBridge(cdpTab, ctx.abortSignal ?? AbortSignal(), ctx.answerPageTracker).mainHeadingReceiptLine()
                if !headingLine.isEmpty { sections.append(headingLine) }
            }
            // Off unless a host asked for it, and then nil for a page small enough to show whole.
            let outline = ctx.webExtractionOptions.pageOutline
                ? await snapshotAndOutline(tab, interactResult, serializeOptions, ctx,
                                           inUse: takenIntoUse || isInUse(tab, tabsModel, ctx)) : nil
            // A page holding a code block (or page text escaped so it opens none) says how one
            // reads; every other page, and every page of a read that did not ask for blocks,
            // reads as it did.
            sections.append("Interactive view: the page rendered as structural markdown — # headings, - list items, [text](href) links, | a | b | table rows, and plain paragraphs. Content is clean and id-free; every actionable element (link, button, input, select, landmark) carries a trailing {aloha-id=\"ID\" tag} marker. Use that id with page_click, page_type, page_select and get_text; to act on a row or a card, use the id on its own link or button trailer. The page tools address the tab currently in use — manage_tabs open and manage_tabs use both set it. Cross-origin iframe internals (payment widgets, embedded auth) cannot be inspected and carry no inner ids; do not read payment values back out."
                + (serializeOptions.codeBlocks && readHoldsCodeFenceLines(interactResult.markdown) ? codeBlockSentence : "")
                + (outline == nil ? "" : " This page was too long to show whole, so below is its outline and first lines; page_grep finds any text or element on it and page_read shows any of its lines or sections."))

            if let outline {
                // Still inside the interactive page fence: a host that finds a page in a result by
                // that fence finds this one the same way.
                sections.append(wrapInteractivePageMarkdown(outline))
            } else if !interactResult.markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sections.append(wrapInteractivePageMarkdown(interactResult.markdown))
            } else if interactResult.diagnostics.domError != nil || interactResult.diagnostics.serializeError != nil {
                let reason = interactResult.diagnostics.domError ?? interactResult.diagnostics.serializeError ?? "unknown"
                sections.append("(Interactive markdown empty: \(reason))")
            }
            if let cdpTab = tab as? CDPTabHandle, let pdfText = await cdpTab.pdfTextSection() {
                sections.append(pdfText)
            }

            // The viewport screenshot rides the result. It used to be handed to a
            // session method nothing implemented, so the capture round-trip was paid
            // and the pixels dropped — `include_screenshot` advertised a capability
            // that ended in a no-op.
            var images: [ParsedDataUrlImage] = []
            if includeScreenshot, let screenshot = interactResult.screenshot, let image = parseDataUrlImage(screenshot) {
                images.append(image)
            }

            return TabToolResult(
                output: sections.joined(separator: "\n\n"), tabId: tabId,
                title: tab.title?.isEmpty == false ? tab.title : nil,
                url: url.isEmpty ? nil : url,
                faviconUrl: tab.faviconUrl?.isEmpty == false ? tab.faviconUrl : nil,
                images: images)
        }

        // Legacy non-interactive path.
        if let abortedBeforeContext = abortedResultOrNull(ctx.abortSignal?.aborted == true) { return abortedBeforeContext }

        let tabContext = try await tabsModel.getTabContext(windowId: tabsWindow.id, tab: tab, signal: ctx.abortSignal)
        if let abortedAfterContext = abortedResultOrNull(ctx.abortSignal?.aborted == true) { return abortedAfterContext }

        guard let tabContext else {
            return TabToolResult(output: "Failed to read tab content: \(tabId)", isError: true)
        }

        let data = tabContext.data ?? ""
        var sections: [String] = []
        if let viewport = viewportLine(tab) { sections.append(viewport) }
        if !data.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append(wrapPageMarkdown(data))
        }
        if tabContext.type == "web", let domainSpecificData = tabContext.domainSpecificData, !domainSpecificData.isEmpty {
            sections.append(wrapDomainSpecificData(domainSpecificData))
        }

        return TabToolResult(
            output: sections.joined(separator: "\n\n"), tabId: tabId,
            title: tab.title?.isEmpty == false ? tab.title : nil,
            url: url.isEmpty ? nil : url,
            faviconUrl: tab.faviconUrl?.isEmpty == false ? tab.faviconUrl : nil)
    } catch {
        return TabToolResult(output: "Failed to read tab content: \(tab.id) - \(error)", isError: true)
    }
}

/// With `pageOutline` on: files this read as the tab's newest snapshot -- a small page too, so
/// `page_grep` and `page_read` can answer about it -- and returns what to show in place of the
/// page when it is too long to show whole: the outline, then the form fields marked against the
/// outline. nil means the page is shown exactly as it would be with the option off.
///
/// "Too long" is over `ALOHAJET_PAGE_OUTLINE_MIN_TOKENS`, or over the observation cap when one is
/// set and lower, or cut by that cap anyway. A page the cap would have cut is never shown cut: its
/// middle is the part an outline and a search over the whole snapshot are for. The outline itself
/// is held to that cap too (``PageOutline/Limits``).
///
/// Filed under `tab.id` read NOW, after the read: a tab opened in this call was addressed by a
/// provisional id until the read attached it. The fingerprint is taken after the read too: the
/// read stamps the ids it describes onto the page and the fingerprint covers them, so one taken
/// before would never match again. A later search compares against it to tell whether these line
/// numbers still describe the page.
///
/// `inUse`: whether page_grep and page_read, which answer about the tab in use, will answer
/// about this tab. When not, the outline says to take it first.
private func snapshotAndOutline(
    _ tab: TabHandle, _ result: ToolABI.InteractMarkdownResult,
    _ serializeOptions: DomSerializeOptions, _ ctx: ManageTabsActionContext, inUse: Bool
) async -> String? {
    // A host's own snapshotting may not separate the page from the trailer; then the markdown
    // it returned is the only text there is, and nothing can be said about a cap.
    let separated = !result.snapshotMarkdown.isEmpty
    let text = separated ? result.snapshotMarkdown : result.markdown
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    let fingerprint = await (tab as? PageFingerprintReading)?.currentPageFingerprint(ctx.abortSignal)
    let snapshot = pageSnapshotStore.store(
        scope: ctx.sessionId, tabId: tab.id, url: tab.url,
        title: tab.title?.isEmpty == false ? tab.title : nil,
        text: text, fingerprint: fingerprint, serializeOptions: serializeOptions)

    let trailer = separated ? result.formFieldTrailer : ""
    let cutByCap = separated && result.markdown != text + (trailer.isEmpty ? "" : "\n" + trailer)
    let limits = PageOutline.Limits.fromEnvironment()
    guard snapshot.approxTokens > limits.threshold || cutByCap else { return nil }

    let outline = PageOutline.render(snapshot, budget: limits.budget, notInUseTabId: inUse ? nil : tab.id)
    let fields = AgentDOMService.remarkFormFieldTrailer(trailer, against: outline)
    return fields.isEmpty ? outline : outline + "\n" + fields
}

/// Whether `tab` is the tab the page tools address, under whichever id the session holds for it:
/// the id a tab was taken into use by can be one it has since replaced on attach.
private func isInUse(_ tab: TabHandle, _ tabs: TabsModel, _ ctx: ManageTabsActionContext) -> Bool {
    guard let inUse = inUseTabId(session: ctx.session, tabs: tabs) else { return false }
    return inUse == tab.id || tabs.tab(inUse) === tab
}

private func viewportLine(_ tab: TabHandle) -> String? {
    guard let bounds = tab.viewportBounds(), bounds.width > 0, bounds.height > 0 else { return nil }
    return "Viewport: \(bounds.width)x\(bounds.height)"
}

func manageTabsOpen(_ url: String, _ tabsWindow: TabsWindow, _ ctx: ManageTabsActionContext, _ use: Bool, _ controlledBy: String, _ includeScreenshot: Bool) async -> TabToolResult {
    let normalized: String
    switch validateOpenUrl(url) {
    case let .ok(value):
        normalized = value
    case let .rejected(reason):
        return TabToolResult(output: reason, isError: true)
    }

    if controlledBy == "user" {
        return await manageTabsOpenUserControlled(normalized, tabsWindow, ctx)
    }

    let newTab = tabsWindow.tabs.createTab(TabCreateSpec(
        tabType: "website",
        url: normalized,
        owner: .chat(ctx.sessionId)
    ))

    let session = ctx.session
    // Only when a caller asked for it: `sessionNetworkDir()` is nil unless a network log
    // directory was passed or ALOHAJET_NETWORK_LOG is set. Opening a tab is not consent to
    // have its requests, headers and response bodies written to disk.
    if let networkDir = session.sessionNetworkDir() {
        let networkLogPath = (networkDir as NSString).appendingPathComponent("\(newTab.id).jsonl")
        newTab.startNetworkRecording(logPath: networkLogPath)
        session.registerNetworkRecordingTab(newTab)
    }
    // ATOMIC open: the page's own markdown, in THIS result. Nothing pushes page state to the
    // caller, so an open that returned only a tab id left the page unread — and a hint in the
    // receipt naming `manage_tabs read <tab_id>` did not fix it (measured: the model read the hint
    // and kept clicking). What works is not being able to get it wrong: reuse the read path here,
    // so one call navigates AND returns the content, and a batch of five opens yields five pages.
    //
    // It also has to run BEFORE the receipt is written: the tab is allocated with a
    // provisional id and acquires its real Chrome target id only when this read attaches
    // it. Naming the tab any earlier prints an id that dies with this process — which is
    // exactly what `Tab ID: tab-XXXX` was, an id `manage_tabs list` had never heard of.
    let opened = await readPageBody(newTab, tabsWindow, ctx, includeScreenshot, takenIntoUse: use)
    let tabId = newTab.id
    if use { session.setActiveBrowserTab(tabId) }

    // The result's one row, rendered once the tab is taken into use, so "in use" is true of
    // it; the page below carries no row of its own.
    var outputLines = ["Opened: \(renderedTabRow(newTab, tabsWindow, ctx))"]
    if use {
        outputLines.append("This tab is now the one page_click, page_type, page_select, page_navigate, page_press_keys, page_wait_for and get_text address. The page below is a snapshot taken at open; nothing refreshes it for you. After any click, type or navigation, call manage_tabs read with this tab_id to see the current page. Pass use: false on open to skip taking it.")
    }
    if !opened.isError, let body = opened.output,
       !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        outputLines.append(body)
    } else if opened.isError, case let .rejected(reason) = validateTabUrl(TabUrlInput(url: newTab.url)),
              opened.output == reason {
        // The page navigated while it was read, to an address the read gate refuses: the gate's
        // reason says why no page follows, as a read of this tab says it.
        outputLines.append(reason)
    }

    return TabToolResult(
        output: outputLines.joined(separator: "\n"),
        tabId: tabId,
        title: newTab.title?.isEmpty == false ? newTab.title : nil,
        url: normalized,
        faviconUrl: newTab.faviconUrl?.isEmpty == false ? newTab.faviconUrl : nil,
        images: opened.images
    )
}

/// `controlled_by: "user"`: a tab opened FOR the user, not one the agent drives. It is created
/// the user's, the owner a tab that was already open has — so it gets no network recording,
/// is never taken into use, and `close` refuses it. That last one is a real difference from
/// an agent tab and the receipt says so.
func manageTabsOpenUserControlled(_ url: String, _ tabsWindow: TabsWindow, _ ctx: ManageTabsActionContext) async -> TabToolResult {
    let tab = tabsWindow.tabs.createTab(TabCreateSpec(tabType: "website", url: url, owner: .user))
    // The handle is allocation-only — the real browser target is created on first attach, and
    // nothing else ever attaches a user tab, so without the wake it stays a phantom the user
    // never sees. The open waits for the browser tab to EXIST: until then the handle has only
    // its provisional id, so a listing in that gap would adopt the same tab a second time, and
    // the row below would name an id `list` never shows. A failed creation is retried by the
    // wake. The wake's load is not awaited: a background tab is throttled, so
    // waiting it out would stall the open for the whole wake budget for a page the agent is
    // not going to read.
    try? await (tab as? CDPTabHandle)?.createInBrowser()
    Task { _ = try? await tab.wake(nil) }
    // No claim that it opens in the background: the desktop brings a new tab to the front.
    let lines = [
        "Opened: \(renderedTabRow(tab, tabsWindow, ctx))",
        "This tab is the user's: it has no network recording, and it is NOT "
            + "the tab the page tools address. You can read it; you cannot close it."
    ]
    return TabToolResult(
        output: lines.joined(separator: "\n"),
        tabId: tab.id,
        title: tab.title?.isEmpty == false ? tab.title : nil,
        url: url,
        faviconUrl: tab.faviconUrl?.isEmpty == false ? tab.faviconUrl : nil
    )
}

func manageTabsClose(_ tabId: String, _ tabsWindow: TabsWindow, _ ctx: ManageTabsActionContext) async -> TabToolResult {
    guard let tab = tabsWindow.tabs.tab(tabId) else {
        return TabToolResult(output: "Tab \"\(tabId)\" not found.", isError: true)
    }
    // AN AGENT CLOSES ONLY THE TABS ITS OWN CHAT OWNS: the user's tabs and other chats' tabs
    // are refused. The owner is read once, at the moment of deciding, and the refusal names
    // the owner the decision read.
    let row = TabRow(tab, inUseTabId: inUseTabId(session: ctx.session, tabs: tabsWindow.tabs))
    guard row.attribution.mayClose(askingChat: ctx.sessionId) else {
        let whose = ownerWords(row.attribution, askingChat: ctx.sessionId)
        return TabToolResult(
            output: "Cannot close \"\(row.title)\": it is \(whose), not yours.", isError: true)
    }

    let title = tab.title
    let url = tab.url
    let faviconUrl = tab.faviconUrl

    ctx.session.unregisterNetworkRecordingTab(tabId)
    ctx.session.clearActiveBrowserTabIfMatches(tabId)
    // A closed tab's snapshot answers nothing any more, under either id it was addressed by.
    pageSnapshotStore.evict(scope: ctx.sessionId, tabId: tab.id)
    if tabId != tab.id { pageSnapshotStore.evict(scope: ctx.sessionId, tabId: tabId) }
    // The tab holding the agent's latest observation closes after the turn's answer receipts are
    // taken, when a runner asked for that (see `AnswerPageTracker`); to the agent it is closed now.
    // A deferred close still takes the tab out of use, as a close does, so the page tools do not
    // go on acting on a tab the agent was told is closed.
    if ctx.answerPageTracker.deferCloseIfObserved(tabId: tabId, targetId: (tab as? CDPTabHandle)?.id) {
        if let active = tabsWindow.tabs.activeTabId, tabsWindow.tabs.tab(active)?.id == tab.id {
            tabsWindow.tabs.setActiveTabId(nil)
        }
    } else {
        await tabsWindow.tabs.closeTab(tabId, skipConfirm: true)
    }

    // Rendered once the tab is closed and out of use, so a closed tab never reads "in use".
    return TabToolResult(
        output: "Closed: \(renderedTabRow(tab, tabsWindow, ctx))",
        tabId: tabId,
        title: title?.isEmpty == false ? title : nil,
        url: url.isEmpty ? nil : url,
        faviconUrl: faviconUrl?.isEmpty == false ? faviconUrl : nil
    )
}

func manageTabsUse(_ tabId: String, _ tabsWindow: TabsWindow, _ ctx: ManageTabsActionContext) async -> TabToolResult {
    // As `read` does: the listing first, so the gate judges the address the tab shows now.
    if let live = tabsWindow.tabs as? BrowserTabSyncing { await live.syncTabsWithBrowser() }
    guard let tab = tabsWindow.tabs.tab(tabId) else {
        return TabToolResult(output: "Tab \"\(tabId)\" not found.", isError: true)
    }

    if case let .rejected(reason) = validateTabUrl(TabUrlInput(url: tab.url)) {
        return TabToolResult(output: reason, isError: true)
    }

    if let abortedBeforeWake = abortedResultOrNull(ctx.abortSignal?.aborted == true) { return abortedBeforeWake }

    if let wakeFailure = await ensureTabAwake(tab, ctx.abortSignal) { return wakeFailure }

    ctx.session.setActiveBrowserTab(tab.id)
    return TabToolResult(
        output: "\(renderedTabRow(tab, tabsWindow, ctx))\nPage state is never pushed to you: call manage_tabs read with this tab_id whenever you need to see the current page.",
        tabId: tab.id,
        title: tab.title?.isEmpty == false ? tab.title : nil,
        url: tab.url.isEmpty ? nil : tab.url
    )
}

func manageTabsUnuse(_ ctx: ManageTabsActionContext) -> TabToolResult {
    let previousTabId = ctx.session.getActiveBrowserTabId()
    ctx.session.setActiveBrowserTab(nil)
    if let previousTabId {
        return TabToolResult(
            output: "No tab is in use now (was \"\(previousTabId)\").",
            previousTabId: previousTabId
        )
    }
    return TabToolResult(output: "No tab was in use.")
}

/// OFF by default: hrefs multiply the size of a link-dense page's markdown, and the page
/// tools address ids, not hrefs. `ALOHAJET_MARKDOWN_URLS=1` includes them. Read via
/// `getenv` so a test's `setenv` is observed immediately.
func includeUrlsInMarkdownEnabled() -> Bool {
    guard let raw = getenv("ALOHAJET_MARKDOWN_URLS") else { return false }
    switch String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "1", "true", "yes", "on": return true
    default: return false
    }
}
