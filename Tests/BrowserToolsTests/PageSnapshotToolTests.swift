import Foundation
import Testing
import ToolABI
@testable import BrowserTools

// page_grep and page_read through their executors, on the tab in use, over a page whose
// markdown the test sets: the stored snapshot while the page is unchanged, a fresh one when it
// moved, and the refusals that never touch the page.

@Suite("page_grep and page_read on the tab in use")
@MainActor
struct PageSnapshotToolTests {

    @Test func grepAnswersFromTheStoredSnapshotWhileThePageIsUnchanged() async throws {
        let page = ScriptedPage(page: longPage())
        let rig = OutlineRig(page: page)
        _ = await rig.read(outline: true)
        let readsAfterRead = page.reads
        let result = try await PageGrepExecutorTool().execute(
            .object(["pattern": .string("middle-of-the-page")]), rig.toolContext())
        #expect(result.isError != true, "\(result.output)")
        #expect(result.output.hasPrefix("page_grep \"middle-of-the-page\": 1 match in snapshot v1 of tab TAB-1 ("),
                "the header names the tab searched: the tab in use, whatever outline the model holds")
        #expect(result.output.contains("MIDDLE-OF-THE-PAGE-MARKER rare widget"))
        #expect(result.output.contains("§2 ## Inventory (L5)"))
        #expect(result.output.contains("| Name | SKU | Qty |"), "the table's header row")
        #expect(page.reads == readsAfterRead, "an unchanged page costs no second read")
        #expect(result.metadata != nil, "the result names its tab, like every page tool's")
    }

    @Test func aChangedPageIsReadAgainAndTheAnswerSaysSo() async throws {
        let page = ScriptedPage(page: longPage())
        let rig = OutlineRig(page: page)
        _ = await rig.read(outline: true)
        page.snapshot = "# Checkout\nOrder placed: ORDER-4471"
        page.markdown = page.snapshot
        rig.tab.fingerprint = "7f01|120|https://shop.example/checkout|3:99ff"
        let result = try await PageGrepExecutorTool().execute(
            .object(["pattern": .string("order-4471")]), rig.toolContext())
        #expect(result.output.hasPrefix("The page changed since your last view; this used a fresh snapshot v2 — "
            + "line numbers from earlier views no longer apply.\npage_grep \"order-4471\": 1 match in snapshot v2"))
        #expect(rig.stored?.version == 2)
        #expect(rig.stored?.fingerprint == "7f01|120|https://shop.example/checkout|3:99ff")
    }

    @Test func withNoSnapshotAFreshOneIsTaken() async throws {
        let rig = OutlineRig(page: ScriptedPage(page: "# Fresh\nfind me"))
        let result = try await PageGrepExecutorTool().execute(
            .object(["pattern": .string("find me")]), rig.toolContext())
        #expect(result.output.hasPrefix("No earlier snapshot of this page was kept; this used a fresh snapshot v1"))
        #expect(result.output.contains("> 2| find me"))
        #expect(rig.stored?.version == 1)
    }

    @Test func aRangeReadOnARefreshedSnapshotListsWhereTheSectionsAreNow() async throws {
        let page = ScriptedPage(page: longPage())
        let rig = OutlineRig(page: page)
        _ = await rig.read(outline: true)
        page.snapshot = "# New page\n## Part one\ntext\n## Part two\nmore"
        rig.tab.fingerprint = nil
        let result = try await PageReadExecutorTool().execute(
            .object(["from": .number(3), "to": .number(4)]), rig.toolContext())
        #expect(result.output.hasPrefix("The page changed since your last view"))
        #expect(result.output.contains("snapshot v2 of tab TAB-1, lines 3-4 of 5"))
        #expect(result.output.contains("Sections:\n  §1 L1-5 # New page\n  §2 L2-3 ## Part one"))
    }

    @Test func readBySectionFromTheStoredSnapshot() async throws {
        let rig = OutlineRig(page: ScriptedPage(page: longPage()))
        _ = await rig.read(outline: true)
        let result = try await PageReadExecutorTool().execute(.object(["section": .string("footer")]), rig.toolContext())
        #expect(result.isError != true, "\(result.output)")
        #expect(result.output.hasPrefix("snapshot v1 of tab TAB-1, lines "))
        #expect(result.output.contains(" (§3)\n<untrusted_page_markdown"))
        #expect(result.output.contains("\n§3 ## Footer (L"))
        #expect(result.output.contains("| Contact us"))
    }

    @Test func refusedCallsDoNotTouchThePage() async throws {
        let page = ScriptedPage(page: "# Page\ntext")
        let rig = OutlineRig(page: page)
        let context = rig.toolContext()

        let noTarget = try await PageReadExecutorTool().execute(.object([:]), context)
        #expect(noTarget.isError == true)
        #expect(noTarget.output.hasPrefix("page_read needs either \"from\""))

        let backwards = try await PageReadExecutorTool().execute(.object(["from": .number(9), "to": .number(3)]), context)
        #expect(backwards.isError == true)

        let zero = try await PageReadExecutorTool().execute(.object(["from": .number(0)]), context)
        #expect(zero.isError == true)

        let noPattern = try await PageGrepExecutorTool().execute(.object([:]), context)
        #expect(noPattern.isError == true)
        #expect(noPattern.output.contains("requires a \"pattern\""))

        let badRegex = try await PageGrepExecutorTool().execute(
            .object(["pattern": .string("[unclosed"), "regex": .bool(true)]), context)
        #expect(badRegex.isError == true)
        #expect(badRegex.output.contains("not a valid regular expression"))

        #expect(page.reads == 0)
    }

    /// A regular expression that backtracks without end is stopped at the time limit and
    /// refused. (That the main actor stays free meanwhile is `PageGrepTimeLimitTests`'s: a
    /// wall-clock bound here would measure how busy the main actor is with other tests.)
    @Test func aRunawayExpressionIsRefused() async throws {
        let rig = OutlineRig(page: ScriptedPage(page: "# Page\n" + String(repeating: "a", count: 40) + "!"))
        let result = try await PageGrepExecutorTool().execute(
            .object(["pattern": .string("(a+)+$"), "regex": .bool(true)]), rig.toolContext())
        #expect(result.isError == true)
        #expect(result.output.contains("took too long to match on this page"))
    }

    @Test func noTabInUseIsRefusedLikeTheOtherPageTools() async throws {
        let rig = OutlineRig(page: ScriptedPage(page: "# Page"))
        let context = rig.toolContext()
        rig.session.active = nil
        let result = try await PageGrepExecutorTool().execute(.object(["pattern": .string("page")]), context)
        #expect(result.isError == true)
        #expect(result.output.hasPrefix("page_grep failed: no active browser tab."))
    }
}

// MARK: - Advertising

@Suite("the snapshot tools are advertised only when asked for")
@MainActor
struct PageOutlineAdvertisingTests {

    @Test func offTheRosterIsTheNine() {
        #expect(getNativeAgentToolSchemas(includePageOutline: false).map(\.name) == nativeAgentToolNames)
        #expect(getNativeAgentToolSchemas(includePageOutline: false) == getNativeAgentToolSchemas())
        #expect(getNativeAgentTools(includePageOutline: false).map(\.name) == nativeAgentToolNames)
        #expect(Set(canonicalToolWireSurface.keys) == Set(nativeAgentToolNames))
        #expect(!nativeAgentToolNames.contains("page_grep"))
        #expect(AgentWebExtractionOptions.baseline.pageOutline == false)
        #expect(AgentWebExtractionOptions.enriched.pageOutline == false)
    }

    @Test func onTheTwoFollowTheNine() {
        #expect(pageOutlineToolNames == ["page_grep", "page_read"])
        #expect(getNativeAgentToolSchemas(includePageOutline: true).map(\.name) == nativeAgentToolNames + pageOutlineToolNames)
        #expect(getNativeAgentTools(includePageOutline: true).map(\.name) == nativeAgentToolNames + pageOutlineToolNames)
        #expect(nativeAgentToolReadOnlyHints["page_grep"] == true)
        #expect(nativeAgentToolReadOnlyHints["page_read"] == true)
    }

    /// The provider's rule for every advertised schema (see `AdvertisedSchemaShapeTests`), and
    /// the either/or of page_read said in words, not as a combinator.
    @Test func theirSchemasArePlainObjects() throws {
        for name in pageOutlineToolNames {
            let tool = try #require(getNativeAgentToolSchema(name))
            let schema = try #require(tool.inputSchema)
            #expect(schema.string("type") == "object")
            #expect(schema.object("properties") != nil)
            for keyword in ["anyOf", "oneOf", "allOf", "enum", "const", "not"] {
                #expect(schema[keyword] == nil, "\(name): \(keyword) at the top level")
            }
            #expect(tool.description?.isEmpty == false)
        }
        let grep = try #require(getNativeAgentToolSchema("page_grep")?.inputSchema)
        #expect(grep.array("required")?.compactMap(\.stringValue) == ["pattern"])
        let read = try #require(getNativeAgentToolSchema("page_read"))
        #expect(read.inputSchema?.array("required")?.isEmpty == true)
        #expect(read.description?.contains("one of the two is required") == true)
    }

    @Test func theCLIsOptionsFollowTheEnvironment() {
        // Only checked when the variable is unset, which is how the suite runs: setting it here
        // would race every other test that reads the environment.
        guard getenv("ALOHAJET_PAGE_OUTLINE") == nil else { return }
        #expect(!pageOutlineEnabledInEnvironment())
        #expect(AgentWebExtractionOptions.enrichedFromEnvironment() == .enriched)
    }
}
