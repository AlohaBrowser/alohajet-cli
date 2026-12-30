import Foundation
import Testing
import ToolABI
@testable import BrowserTools

// The outline is read back from the serializer's own markdown, so these feed it lines in exactly
// the shapes `serializeFullMarkdown` writes: `## text` headings, `[text] {aloha-id="ID" h2}` for a
// heading the walker promoted, `| a | b |` rows with a `| --- |` line only under a header row,
// and landmark opening lines with no closing line.

func pageSnapshot(_ lines: [String], version: Int = 1, codeBlocks: Bool = false) -> PageSnapshot {
    PageSnapshot(version: version, url: "https://shop.example/catalog", title: "Catalog",
                 text: lines.joined(separator: "\n"), fingerprint: nil, serializeOptions: DomSerializeOptions(codeBlocks: codeBlocks))
}

/// `count` lines of filler prose, each `width` characters.
func fillerLines(_ count: Int, _ prefix: String = "filler", width: Int = 60) -> [String] {
    (1...max(1, count)).map { index in
        let head = "\(prefix) \(index) "
        return head + String(repeating: "x", count: max(0, width - head.count))
    }
}

@Suite("page structure")
struct PageStructureTests {

    @Test func markdownHeadingsAndPromotedHeadingsAreBothSections() {
        let lines = [
            "# Products",
            "Intro text",
            "[Laptops and tablets for work] {aloha-id=\"7f00-1a2b\" h2}",
            "- item one",
            "  [Ultrabooks under two kilos] [aria: EXPANDED] {aloha-id=\"7f00-3c4d\" h3} [scrollable 20%]",
            "text",
            "## Phones",
            "text",
        ]
        let structure = PageStructure(lines: lines)
        #expect(!structure.sectionsAreLandmarks)
        #expect(structure.sections.map(\.title) == ["Products", "Laptops and tablets for work", "Ultrabooks under two kilos", "Phones"])
        #expect(structure.sections.map(\.level) == [1, 2, 3, 2])
        #expect(structure.sections.map(\.line) == [1, 3, 5, 7])
        // A section runs to the line before the next heading of the same or a higher level.
        #expect(structure.sections.map(\.endLine) == [8, 6, 6, 8])
        #expect(structure.sections.map(\.number) == [1, 2, 3, 4])
    }

    @Test func aLinkOrAProseLineIsNotAHeading() {
        let lines = [
            "[main menu] {aloha-id=\"7f00-0001\" a}",
            "#1 best seller",
            "Read the [guide] {aloha-id=\"7f00-0002\" a} first.",
            "####### seven hashes",
        ]
        let structure = PageStructure(lines: lines)
        #expect(structure.sections.isEmpty)
    }

    @Test func sectionSizesCountTheirCharacters() {
        let lines = ["# A", String(repeating: "y", count: 399), "# B", "z"]
        let structure = PageStructure(lines: lines)
        // "# A\n" + 399 y + "\n" = 404 characters, so ~101 tokens.
        #expect(structure.sections[0].chars == 404)
        #expect(structure.sections[0].approxTokens == 101)
        #expect(structure.sections[1].chars == 6)
    }

    @Test func aPageWithNoHeadingsUsesItsLandmarks() {
        let lines = [
            "[header]",
            "Logo",
            "[nav \"Primary\"]",
            "[Home] {aloha-id=\"7f00-0001\" a}",
            "[main role=\"main\"]",
            "Body text",
            "[footer]",
            "Copyright",
        ]
        let structure = PageStructure(lines: lines)
        #expect(structure.sectionsAreLandmarks)
        #expect(structure.sections.map(\.title) == ["[header]", "[nav \"Primary\"]", "[main role=\"main\"]", "[footer]"])
        #expect(structure.sections.map(\.endLine) == [2, 4, 6, 8])
    }

    @Test func headingsWinOverLandmarks() {
        let structure = PageStructure(lines: ["[nav]", "# Title", "[main]", "text"])
        #expect(!structure.sectionsAreLandmarks)
        #expect(structure.sections.map(\.title) == ["Title"])
    }

    @Test func aTableWithAHeaderRowTakesItsColumnsFromTheRowAboveTheSeparator() {
        let lines = [
            "Before",
            "| Name | SKU | Qty |",
            "| --- | --- | --- |",
            "| Widget | W-1 | 3 |",
            "| Gadget | G-2 | 0 |",
            "After",
        ]
        let tables = PageStructure(lines: lines).tables
        #expect(tables.count == 1)
        #expect(tables[0].startLine == 2)
        #expect(tables[0].endLine == 5)
        #expect(tables[0].headerLine == 2)
        #expect(tables[0].columns == ["Name", "SKU", "Qty"])
        #expect(tables[0].rows == 2, "neither the separator nor the header row it marks is a row")
        #expect(tables[0].continuesAt == nil)
    }

    /// A key/value table with a <th> on every row prints a separator under every row: none of
    /// them is the table's header, so every one is a row.
    @Test func aTableWhoseEveryRowIsAHeaderRowCountsThemAll() {
        let tables = PageStructure(lines: ["| Price | $5 |", "| --- | --- |", "| Weight | 2 kg |", "| --- | --- |"]).tables
        #expect(tables.count == 1)
        #expect(tables[0].rows == 2)
    }

    @Test func aTableWithoutASeparatorTakesItsColumnsFromItsFirstRow() {
        let tables = PageStructure(lines: ["| a | b |", "| c | d |", "| e | f |"]).tables
        #expect(tables.count == 1)
        #expect(tables[0].headerLine == 1)
        #expect(tables[0].columns == ["a", "b"])
        #expect(tables[0].rows == 3)
    }

    /// The link and button lines of a row's cells print between the rows and never end the table;
    /// up to three plain lines do not either, a fourth does.
    @Test func linesBetweenRowsDoNotSplitATableUntilFourPlainOnesInARow() {
        let lines = [
            "| Name | Price |",
            "| --- | --- |",
            "| Widget | $3 |",
            "[Buy] {aloha-id=\"7f00-0001\" button}",
            "[Details] {aloha-id=\"7f00-0002\" a}",
            "[Compare] {aloha-id=\"7f00-0003\" a}",
            "| Gadget | $4 |",
            "one", "two", "three", "four",
            "| Other | table |",
            "| more | rows |",
        ]
        let tables = PageStructure(lines: lines).tables
        #expect(tables.count == 2)
        #expect(tables[0].startLine == 1)
        #expect(tables[0].endLine == 7)
        #expect(tables[0].rows == 2)
        // Cut off by the plain lines, with a row of the same shape after them: not reported as
        // complete.
        #expect(tables[0].continuesAt == 12)
        #expect(tables[0].rowsSummary == "2 rows; more rows of the same shape from L12")
        #expect(tables[1].startLine == 12)
        #expect(tables[1].number == 2)
    }

    /// An admin grid: a name link in one cell, and Edit, Delete and a button in another, each
    /// printing a line of its own under the row, with the stock figure printed again as well.
    /// Counted as a gap, those lines ended the table after its first row.
    @Test func aRowsOwnLinesNeverEndTheTable() {
        var lines = ["| Name | Stock | Actions |", "| --- | --- | --- |"]
        for row in 1...300 {
            lines.append("| Product name \(row) | \(row % 9) | Edit Delete Watch |")
            lines.append("[Product name \(row)] {aloha-id=\"7f00-\(row)a\" a}")
            lines.append("\(row % 9)")
            lines.append("[Edit] {aloha-id=\"7f00-\(row)b\" a}")
            lines.append("[Delete] {aloha-id=\"7f00-\(row)c\" a}")
            lines.append("[Watch] {aloha-id=\"7f00-\(row)d\" button}")
        }
        lines.append("Showing 300 products")
        let tables = PageStructure(lines: lines).tables
        #expect(tables.count == 1)
        #expect(tables[0].startLine == 1)
        #expect(tables[0].endLine == 2 + 299 * 6 + 1)
        #expect(tables[0].rows == 300)
        #expect(tables[0].continuesAt == nil)
    }

    @Test func aHeadingEndsATable() {
        let lines = ["| a | b |", "| c | d |", "## Next", "| e | f |", "| g | h |"]
        let tables = PageStructure(lines: lines).tables
        #expect(tables.map(\.startLine) == [1, 4])
        #expect(tables[0].continuesAt == nil, "a heading is where the table ends, not where it was cut")
    }

    @Test func aTableCutShortBeforeADifferentRowIsNotSaidToGoOn() {
        let lines = ["| a | b |", "| c | d |", "one", "two", "three", "four", "| x | y | z |", "| u | v | w |"]
        let tables = PageStructure(lines: lines).tables
        #expect(tables.count == 2)
        #expect(tables[0].continuesAt == nil, "the next row has another shape")
    }

    @Test func aSingleRowIsNotATable() {
        #expect(PageStructure(lines: ["| only | row |", "text"]).tables.isEmpty)
    }

    @Test func elementsAreCountedByTheirTrailerTag() {
        let lines = [
            "[Home] {aloha-id=\"7f00-0001\" a} and [About] {aloha-id=\"7f00-0002\" a}",
            "[Go] {aloha-id=\"7f00-0003\" button}",
            "input(\"Search\") {aloha-id=\"7f00-0004\" input}",
            "textarea(\"Body\") {aloha-id=\"7f00-0005\" textarea}",
            "select \"Any\" [options: Any, New] {aloha-id=\"7f00-0006\" select}",
            "[Card title that is long] {aloha-id=\"7f00-0007\" div}",
        ]
        let counts = PageStructure(lines: lines).elements
        #expect(counts == PageStructure.ElementCounts(links: 2, buttons: 1, inputs: 2, selects: 1, other: 1))
    }

    /// A heading the walker promoted is shown the way its line reads, so a search for the text
    /// shown finds it.
    @Test func eachSectionIsShownInTheFormItsLineHas() {
        let lines = ["# Products", "[Laptops and tablets] {aloha-id=\"7f00-1a2b\" h2}", "[main]"]
        let structure = PageStructure(lines: lines)
        #expect(structure.sections.map(\.kind) == [.heading, .promotedHeading])
        #expect(structure.sections[0].displayTitle(limit: 90) == "# Products")
        #expect(structure.sections[1].displayTitle(limit: 90) == "[Laptops and tablets] (h2)")
        #expect(lines[1].contains("[Laptops and tablets]"))
        let regions = PageStructure(lines: ["[nav \"Primary\"]", "x", "[main]"])
        #expect(regions.sections[0].kind == .landmark)
        #expect(regions.sections[0].displayTitle(limit: 90) == "[nav \"Primary\"]")
    }

    @Test func theEnclosingSectionIsTheInnermostOne() {
        let structure = PageStructure(lines: ["# A", "a", "## B", "b", "# C", "c"])
        #expect(structure.section(containing: 2)?.title == "A")
        #expect(structure.section(containing: 4)?.title == "B")
        #expect(structure.section(containing: 6)?.title == "C")
        #expect(PageStructure(lines: ["intro", "# A"]).section(containing: 1) == nil)
    }
}

@Suite("page outline")
struct PageOutlineRenderTests {

    /// The outline's `Sections` block alone: the first lines below it may show any heading.
    private func sectionsBlock(_ outline: String) -> String {
        guard let start = outline.range(of: "Sections"),
              let end = outline.range(of: "\nElements:", range: start.upperBound..<outline.endIndex)
        else { return "" }
        return String(outline[start.lowerBound..<end.lowerBound])
    }

    private func bigCatalog() -> [String] {
        var lines = fillerLines(40, "intro")
        lines.append("# Products")
        lines.append(contentsOf: fillerLines(10, "products"))
        lines.append("[Laptops and tablets] {aloha-id=\"7f00-1a2b\" h2}")
        lines.append("| Name | SKU | Qty | Price |")
        lines.append("| --- | --- | --- | --- |")
        for row in 1...170 { lines.append("| Laptop \(row) | L-\(row) | \(row % 7) | $\(900 + row) |") }
        lines.append("## Phones")
        lines.append(contentsOf: fillerLines(200, "phones"))
        return lines
    }

    @Test func listsSectionsTablesElementsAndFirstLines() {
        let snapshot = pageSnapshot(bigCatalog(), version: 3)
        let outline = PageOutline.render(snapshot)
        let lines = outline.components(separatedBy: "\n")
        #expect(lines[0].hasPrefix("This page is too long to show whole (\(PageOutline.grouped(snapshot.lines.count)) lines; snapshot v3). Below are its outline and first lines."))
        #expect(!lines[0].contains("tokens"), "the header gives the page's lines, not an estimate of its tokens")
        #expect(lines[0].contains("page_grep") && lines[0].contains("page_read"))
        #expect(outline.contains("Sections (lines, size):"))
        #expect(outline.contains("  §1 L41-"))
        #expect(outline.contains("  # Products"))
        #expect(outline.contains("    [Laptops and tablets] (h2)"), "a level-2 heading is indented one step")
        #expect(outline.contains("Tables:\n  T1 L53-224: 170 rows; columns: Name | SKU | Qty | Price"))
        #expect(outline.contains("Elements: 0 links, 0 buttons, 0 inputs, 0 selects, 1 other clickable"))
        #expect(outline.contains("First lines (L1-"))
        #expect(outline.contains("\n    1| intro 1 "))
    }

    @Test func staysWithinTheBudget() {
        let snapshot = pageSnapshot(bigCatalog())
        let outline = PageOutline.render(snapshot)
        #expect(outline.count <= PageOutline.Budget.standard.maxChars)
        #expect(outline.components(separatedBy: "\n").count <= PageOutline.Budget.standard.maxLines)

        let tight = PageOutline.Budget(maxChars: 1_500, maxLines: 30, maxFirstLines: 80, maxHeadings: 60, maxTables: 10)
        let small = PageOutline.render(snapshot, budget: tight)
        #expect(small.count <= 1_500)
        #expect(small.components(separatedBy: "\n").count <= 30)
    }

    /// With an observation cap below the outline's own size, the outline shrinks to it: a page
    /// over the cap is shown as its outline, and that must not be bigger than the cap allows.
    @Test func underASmallCapTheOutlineFitsTheCap() {
        let snapshot = pageSnapshot(bigCatalog())
        let budget = PageOutline.Budget.fitting(capTokens: 500)
        #expect(budget.maxChars == 2_000)
        let outline = PageOutline.render(snapshot, budget: budget)
        #expect(outline.count <= 2_000)
        #expect(outline.contains("Sections (lines, size):"))
        #expect(outline.contains("T1 L53-224"))
        #expect(PageOutline.Budget.fitting(capTokens: nil) == .standard)
        #expect(PageOutline.Budget.fitting(capTokens: 2_500) == .standard, "a cap above the outline's size changes nothing")
        #expect(PageOutline.Budget.fitting(capTokens: Int.max) == .standard)
    }

    @Test func theThresholdIsTheLowerOfTheMinimumAndTheCap() {
        let off = PageOutline.Limits(minTokens: 3_000, capTokens: nil)
        #expect(off.threshold == 3_000)
        #expect(off.budget == .standard)
        let compact = PageOutline.Limits(minTokens: 3_000, capTokens: 2_500)
        #expect(compact.threshold == 2_500)
        #expect(compact.budget == .standard)
        let small = PageOutline.Limits(minTokens: 3_000, capTokens: 500)
        #expect(small.threshold == 500)
        #expect(small.budget.maxChars == 2_000)
        let lowMinimum = PageOutline.Limits(minTokens: 200, capTokens: 500)
        #expect(lowMinimum.threshold == 200)
        #expect(lowMinimum.budget.maxChars == 2_000)
    }

    @Test func anOutlineOfATabNotInUseSaysToTakeItFirst() {
        let snapshot = pageSnapshot(bigCatalog())
        let lines = PageOutline.render(snapshot, notInUseTabId: "TARGET-9").components(separatedBy: "\n")
        #expect(lines[1] == "This tab is not the one in use, and page_grep and page_read read the tab in use: "
            + "first call manage_tabs with action \"use\" and tab_id \"TARGET-9\".")
        #expect(!PageOutline.render(snapshot).contains("not the one in use"))
    }

    @Test func theFirstLinesBlockStopsAtEightyLines() {
        let snapshot = pageSnapshot(["# Title"] + fillerLines(500, "body", width: 20))
        let outline = PageOutline.render(snapshot)
        #expect(outline.contains("First lines (L1-80):"))
        #expect(outline.contains("\n   80| body 79 "), "line 1 is the title")
        #expect(!outline.contains("\n   81| "))
    }

    @Test func moreThanSixtyHeadingsKeepsTheShallowLevelsAndSaysHowManyWereLeftOut() {
        var lines: [String] = []
        for chapter in 1...10 {
            lines.append("# Chapter \(chapter)")
            for part in 1...4 {
                lines.append("## Part \(chapter).\(part)")
                for note in 1...2 { lines.append("### Note \(chapter).\(part).\(note)") ; lines.append("text") }
            }
        }
        let structure = PageStructure(lines: lines)
        #expect(structure.sections.count == 130)
        let outline = PageOutline.render(pageSnapshot(lines))
        let sections = sectionsBlock(outline)
        #expect(sections.contains("## Part 1.1"))
        #expect(!sections.contains("### Note"))
        #expect(outline.contains("… 80 more headings not listed"))
        #expect(outline.contains("^#|\" h[1-6]\\}"))
        // The numbers stay those of the full list, so page_read section="§N" means the same here
        // as in a page_grep result.
        #expect(outline.contains("  §2 L2-"))
        #expect(outline.contains("  §14 L"))
        #expect(!outline.contains("  §3 L"))
    }

    @Test func stillTooManyKeepsOnlyTheTopLevel() {
        var lines: [String] = []
        for chapter in 1...40 {
            lines.append("# Chapter \(chapter)")
            lines.append("## Part \(chapter)")
        }
        let outline = PageOutline.render(pageSnapshot(lines))
        let sections = sectionsBlock(outline)
        #expect(sections.contains("# Chapter 40"))
        #expect(!sections.contains("## Part"))
        #expect(outline.contains("… 40 more headings not listed"))
    }

    @Test func aPageWithoutHeadingsListsItsRegions() {
        let lines = ["[header]"] + fillerLines(30) + ["[main]"] + fillerLines(300) + ["[footer]", "bye"]
        let outline = PageOutline.render(pageSnapshot(lines))
        #expect(outline.contains("Sections (no headings; page regions instead) (lines, size):"))
        #expect(outline.contains("  §2 L32-"))
        #expect(outline.contains("[main]"))
    }

    @Test func aPageWithNoStructureSaysSo() {
        let outline = PageOutline.render(pageSnapshot(fillerLines(400)))
        #expect(outline.contains("Sections: none (the page has no headings or landmarks)"))
        #expect(!outline.contains("Tables:"))
    }

    @Test func numbersAreGroupedAndSizesCompact() {
        #expect(PageOutline.grouped(2140) == "2,140")
        #expect(PageOutline.grouped(38_200) == "38,200")
        #expect(PageOutline.grouped(999) == "999")
        #expect(PageOutline.grouped(1_234_567) == "1,234,567")
        #expect(PageOutline.compactTokens(9_100) == "9.1k")
        #expect(PageOutline.compactTokens(2_960) == "3.0k")
        #expect(PageOutline.compactTokens(850) == "850")
    }
}

// MARK: - Over the serializer's own output

/// The outline over lines `serializeFullMarkdown` really writes, not hand-made ones: what each
/// cell's links and buttons print under a row, and what a promoted heading looks like.
@Suite("page structure over serialized pages")
struct PageStructureOverSerializedPagesTests {

    private func visible() -> DomPositioning {
        DomPositioning(distanceToViewportBorder: 0, isInViewport: true, isVisible: true)
    }

    private func element(_ id: String, _ tag: String, text: String? = nil, children: [String] = []) -> DomNode {
        DomNode(id: id, element: DomElement(tagName: tag, textContent: text),
                content: DomContent(comprehensiveText: text), positioning: visible(), children: children)
    }

    private func clickable(_ id: String, _ tag: String, _ text: String) -> DomNode {
        DomNode(id: id, element: DomElement(tagName: tag, textContent: text),
                content: DomContent(comprehensiveText: text),
                interactivity: DomInteractivity(isInteractive: true, isHighlighted: true, isTopElement: true),
                positioning: visible())
    }

    private func text(_ id: String, _ value: String) -> DomNode {
        DomNode(id: id, nodeType: "TEXT_NODE", element: DomElement(tagName: "span", textContent: value),
                content: DomContent(comprehensiveText: value), positioning: visible())
    }

    /// A promoted `<h2>`, then a grid of `rows` products: a name link, a stock figure, and Edit,
    /// Delete and Watch in the last cell.
    private func adminGrid(rows: Int) -> [String] {
        var nodes = [
            element("root", "div", children: ["heading", "table"]),
            clickable("heading", "h2", "Accessories and peripherals list"),
        ]
        var rowIds = ["head"]
        nodes.append(element("head", "tr", children: ["th1", "th2", "th3"]))
        nodes.append(element("th1", "th", text: "Name"))
        nodes.append(element("th2", "th", text: "Stock"))
        nodes.append(element("th3", "th", text: "Actions"))
        for row in 1...rows {
            let id = "r\(row)"
            rowIds.append(id)
            nodes.append(element(id, "tr", children: ["\(id)n", "\(id)s", "\(id)a"]))
            nodes.append(element("\(id)n", "td", text: "Product name \(row)", children: ["\(id)link"]))
            nodes.append(clickable("\(id)link", "a", "Product name \(row)"))
            nodes.append(element("\(id)s", "td", text: "\(row * 3)", children: ["\(id)stock"]))
            nodes.append(text("\(id)stock", "\(row * 3)"))
            nodes.append(element("\(id)a", "td", text: "Edit Delete Watch", children: ["\(id)e", "\(id)d", "\(id)w"]))
            nodes.append(clickable("\(id)e", "a", "Edit"))
            nodes.append(clickable("\(id)d", "a", "Delete"))
            nodes.append(clickable("\(id)w", "button", "Watch"))
        }
        nodes.append(element("table", "table", children: ["tbody"]))
        nodes.append(element("tbody", "tbody", children: rowIds))
        return serializeFullMarkdown(nodes).components(separatedBy: "\n")
    }

    @Test func aGridWithFourElementsPerRowIsOneTableOfAllItsRows() throws {
        let lines = adminGrid(rows: 40)
        // What the serializer printed: each row, then its own lines.
        let row7 = try #require(lines.firstIndex(of: "| Product name 7 | 21 | Edit Delete Watch |"))
        #expect(lines[row7 + 1] == "[Product name 7] {aloha-id=\"r7link\" a}")
        #expect(lines[(row7 + 1)...].prefix { !PageStructure.isTableRow($0) }.count >= 4,
                "four or more lines stand between two rows")

        let structure = PageStructure(lines: lines)
        #expect(structure.tables.count == 1)
        let table = try #require(structure.tables.first)
        #expect(table.rows == 40)
        #expect(table.columns == ["Name", "Stock", "Actions"])
        #expect(table.continuesAt == nil)
        #expect(table.endLine >= lines.lastIndex { $0.hasPrefix("| Product name 40 ") }.map { $0 + 1 } ?? .max)

        // A search deep in the grid carries the header row.
        let matcher = try PageGrep.matcher("Product name 33", regex: false).get()
        let out = PageGrep.render(pageSnapshot(lines), pattern: "Product name 33", matcher: matcher, context: 0, maxMatches: 30)
        #expect(out.contains("| | Name | Stock | Actions |"))
    }

    @Test func aPromotedHeadingIsASectionShownAsItsLineReads() throws {
        let lines = adminGrid(rows: 3)
        #expect(lines[0] == "[Accessories and peripherals list] {aloha-id=\"heading\" h2}")
        let structure = PageStructure(lines: lines)
        let section = try #require(structure.sections.first)
        #expect(section.kind == .promotedHeading)
        #expect(section.level == 2)
        let shown = section.displayTitle(limit: 90)
        #expect(shown == "[Accessories and peripherals list] (h2)")
        // The bracketed words the outline shows are on the heading's line as they are.
        let matcher = try PageGrep.matcher("[Accessories and peripherals list]", regex: false).get()
        let out = PageGrep.render(pageSnapshot(lines), pattern: "[Accessories and peripherals list]",
                                  matcher: matcher, context: 0, maxMatches: 30)
        #expect(out.contains(": 1 match in snapshot v1"))
        // And the form shown is accepted back by page_read.
        let read = PageRead.render(pageSnapshot(lines), .section(shown))
        #expect(read.output.hasPrefix("snapshot v1, lines 1-"))
    }
}
