import Foundation
import Testing
import ToolABI
@testable import BrowserTools

// The read path with page outlines on and off, over a page whose markdown the test sets.

@Suite("manage_tabs read with page outlines")
@MainActor
struct PageOutlineReadPathTests {

    /// With the option off the read is the read it always was, byte for byte, and nothing is
    /// filed -- even for a long page whose conformer reports the whole text separately.
    @Test func offTheReadIsUnchangedAndNothingIsStored() async {
        let page = longPage()
        let rig = OutlineRig(page: ScriptedPage(page: page, trailer: sampleFormFieldTrailer))
        let output = await rig.read(outline: false)
        let row = renderedTabRow(rig.tab, rig.window, rig.actionContext(outline: false))
        #expect(output == row + "\n" + interactiveViewParagraph + "\n\n" + wrapInteractivePageMarkdown(page + "\n" + sampleFormFieldTrailer))
        #expect(rig.stored == nil)

        // And a conformer that knows nothing of the new fields reads the same.
        let legacy = OutlineRig(page: ScriptedPage(markdown: page + "\n" + sampleFormFieldTrailer, separated: false))
        #expect(await legacy.read(outline: false) == output)
    }

    /// A page holding a code block, or a line escaped so it opens none, says how one reads, after
    /// the view's description; every other page reads as it did, one with three backticks in the
    /// middle of a sentence too. Only a read that asked for code blocks says it: on any other a
    /// line that starts with three backticks is page text, as it was before blocks.
    @Test func aPageWithCodeSaysHowItReads() async {
        for (page, says) in [
            ("# Code\n```\nx = 1\n```\nAfter the block.", true),
            ("# Ticks\n\\```js is page text", true),
            ("# Ticks\nTo start a block, type ``` and then the language name.", false),
        ] {
            for codeBlocks in [true, false] {
                let rig = OutlineRig(page: ScriptedPage(page: page))
                let output = await rig.read(outline: false, codeBlocks: codeBlocks)
                let row = renderedTabRow(rig.tab, rig.window, rig.actionContext(outline: false, codeBlocks: codeBlocks))
                #expect(output == row + "\n" + interactiveViewParagraph + (says && codeBlocks ? codeBlockSentence : "") + "\n\n"
                        + wrapInteractivePageMarkdown(page), "\(output)")
            }
        }
        #expect(codeBlockSentence.contains("\\```"))
    }

    @Test func aSmallPageIsShownWholeAndStillStored() async {
        let page = "# Small\nJust a few lines.\n[More] {aloha-id=\"7f00-0003\" a}"
        let rig = OutlineRig(page: ScriptedPage(page: page))
        let on = await rig.read(outline: true)
        let off = await OutlineRig(page: ScriptedPage(page: page)).read(outline: false)
        #expect(on == off, "a page under the threshold reads exactly as with the option off")
        let stored = rig.stored
        #expect(stored?.version == 1)
        #expect(stored?.lines == page.components(separatedBy: "\n"))
        #expect(stored?.fingerprint == rig.tab.fingerprint)
        #expect(stored?.url == "https://shop.example/catalog")
    }

    @Test func aLongPageIsShownAsItsOutline() async throws {
        let page = longPage()
        let rig = OutlineRig(page: ScriptedPage(page: page, trailer: sampleFormFieldTrailer))
        let output = await rig.read(outline: true)
        #expect(output.contains(interactiveViewParagraph + outlineModeSentence + "\n\n"))
        #expect(output.contains("<interactive_page_markdown>\nThis page is too long to show whole ("))
        #expect(!output.contains("too long to show whole (~"))
        #expect(output.contains("lines; snapshot v1)."))
        #expect(output.contains("§1 L1-"))
        #expect(output.contains("T1 L6-"))
        #expect(!output.contains("MIDDLE-OF-THE-PAGE-MARKER"), "the middle is reached by page_grep, not shown")
        #expect(output.count < 12_000)
        #expect(output.components(separatedBy: "\n").count < 200)
        // The fields, marked against what is shown: the search box is in the first lines, the
        // notes field nowhere.
        #expect(output.contains("  7f00-0002 (q) input\n"))
        #expect(output.contains("  7f00-0099 (notes) textarea  [not in the view above]"))
        let stored = try #require(rig.stored)
        #expect(stored.lines.contains("MIDDLE-OF-THE-PAGE-MARKER rare widget"))
        #expect(!stored.lines.contains { $0.hasPrefix("FORM FIELDS") }, "the trailer is not part of the snapshot")
    }

    /// The cap keeps a page's head and tail and drops the middle. A page it cut is shown as an
    /// outline whatever its size, so the model is never shown the cut page with a search over a
    /// snapshot that disagrees with it.
    @Test func aPageTheCapCutIsShownAsItsOutline() async {
        let page = "# Report\n" + fillerLines(200, "row", width: 40).joined(separator: "\n")
        let capped = "# Report\n… [observation truncated: ~900 tokens hidden] …\nrow 200"
        let rig = OutlineRig(page: ScriptedPage(markdown: capped, snapshot: page))
        let output = await rig.read(outline: true)
        #expect(output.contains("This page is too long to show whole"))
        #expect(!output.contains("observation truncated"))
    }

    @Test func theSnapshotIsFiledUnderTheIdTheTabHasAfterTheRead() async {
        let rig = OutlineRig(page: ScriptedPage(page: "# Opened\ntext"), id: "tab-provisional", attachedId: "TARGET-7")
        _ = await rig.read(outline: true)
        #expect(rig.tab.id == "TARGET-7")
        #expect(pageSnapshotStore.snapshot(scope: rig.sessionId, tabId: "TARGET-7") != nil)
        #expect(pageSnapshotStore.snapshot(scope: rig.sessionId, tabId: "tab-provisional") == nil)
    }

    @Test func eachReadIsTheNextVersion() async {
        let rig = OutlineRig(page: ScriptedPage(page: longPage()))
        _ = await rig.read(outline: true)
        let second = await rig.read(outline: true)
        #expect(second.contains("lines; snapshot v2)."))
        #expect(rig.stored?.version == 2)
    }

    /// page_grep and page_read answer about the tab in use. An outline of any other tab says to
    /// take it first, so its §N and line numbers are not looked up in another page.
    @Test func anOutlineOfATabNotInUseSaysToTakeItFirst() async {
        let rig = OutlineRig(page: ScriptedPage(page: longPage()))
        let note = "This tab is not the one in use, and page_grep and page_read read the tab in use: "
            + "first call manage_tabs with action \"use\" and tab_id \"TAB-1\"."
        rig.session.active = "OTHER-TAB"
        #expect(await rig.read(outline: true).contains(note))
        rig.session.active = "TAB-1"
        #expect(!(await rig.read(outline: true)).contains("not the one in use"))
    }

    /// `open` takes the tab into use after its read: its outline needs no such line. With
    /// `use: false` it does, under the id the tab attached under.
    @Test func anOpenedTabsOutlineFollowsWhetherItWasTakenIntoUse() async {
        let rig = OutlineRig(page: ScriptedPage(page: "# Other\ntext"))
        rig.window.model.openedPage = ScriptedPage(page: longPage())
        let ctx = rig.actionContext(outline: true)
        let used = await manageTabsOpen("https://shop.example/big", rig.window, ctx, true, "agent", false)
        #expect(used.output?.contains("This page is too long to show whole") == true)
        #expect(used.output?.contains("not the one in use") == false)
        #expect(rig.session.active == used.tabId)

        let background = await manageTabsOpen("https://shop.example/big", rig.window, ctx, false, "agent", false)
        let id = background.tabId ?? ""
        #expect(id.hasPrefix("TARGET-OPENED-"))
        #expect(background.output?.contains("and tab_id \"\(id)\".") == true)
    }

    @Test func closingTheTabDropsItsSnapshot() async {
        let rig = OutlineRig(page: ScriptedPage(page: "# Page\ntext"))
        _ = await rig.read(outline: true)
        #expect(rig.stored != nil)
        let closed = await manageTabsClose("TAB-1", rig.window, rig.actionContext(outline: true))
        #expect(!closed.isError, "\(closed.output ?? "")")
        #expect(pageSnapshotStore.snapshot(scope: rig.sessionId, tabId: "TAB-1") == nil)
    }
}

// MARK: - The threshold, from the environment

/// `ALOHAJET_PAGE_OUTLINE_MIN_TOKENS` and the observation cap, read the way a read reads them.
///
/// Every test here sets the variable, reads it back and restores it with no suspension in
/// between: the suite runs on the main actor, where the read path runs too, so no other test can
/// read the environment while it is changed. The cap variables are only read, never set -- the
/// whole suite's pages depend on them.
@Suite("the outline threshold from the environment", .serialized)
@MainActor
struct PageOutlineThresholdEnvironmentTests {

    private let name = "ALOHAJET_PAGE_OUTLINE_MIN_TOKENS"

    private func withMinTokens<T>(_ value: String?, _ body: () -> T) -> T {
        let saved = getenv(name).map { String(cString: $0) }
        if let value { setenv(name, value, 1) } else { unsetenv(name) }
        defer { if let saved { setenv(name, saved, 1) } else { unsetenv(name) } }
        return body()
    }

    @Test func theMinimumIsReadFromTheEnvironment() {
        #expect(withMinTokens("1234") { pageOutlineMinTokens() } == 1_234)
        #expect(withMinTokens(" 800 ") { pageOutlineMinTokens() } == 800)
        #expect(withMinTokens(nil) { pageOutlineMinTokens() } == 3_000)
        #expect(withMinTokens("lots") { pageOutlineMinTokens() } == 3_000)
        #expect(withMinTokens("-5") { pageOutlineMinTokens() } == 3_000)
    }

    @Test func theThresholdIsTheLowerOfTheMinimumAndTheCapInForce() {
        let cap = AgentDOMService.maxObservationTokens()
        let limits = withMinTokens("1234") { PageOutline.Limits.fromEnvironment() }
        #expect(limits == PageOutline.Limits(minTokens: 1_234, capTokens: cap))
        #expect(limits.threshold == min(1_234, cap ?? .max))
    }
}
