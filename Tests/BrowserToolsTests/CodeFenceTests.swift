import Foundation
import Testing
import ToolABI
@testable import BrowserTools

// The readers of the read's lines treat a fenced code block's lines as code: the outline, the
// whitespace pass and the observation cap; and page text that only looks like a fence is escaped.
// The lines here are written in the shapes a code block prints in. All of it only on a read that
// asks for code blocks: any other reads its lines as it did before them.

private func lines(_ text: String) -> [String] { text.components(separatedBy: "\n") }

@Suite("code blocks: the read's lines know which are code")
struct CodeFenceLineTests {

    @Test func theMaskCoversEachBlockAndItsFences() {
        let page = ["# Title", "```", "# comment", "```", "text", "````", "```", "inner", "```", "````", "after"]
        #expect(fencedLineMask(page) == [false, true, true, true, false, true, true, true, true, true, false])
        #expect(codeFences(page) == [CodeFence(open: 1, close: 3, ticks: 3), CodeFence(open: 5, close: 9, ticks: 4)])
    }

    /// A longer closer closes; a shorter run of backticks, or one with words, does not; an
    /// opener with a backtick after it is no opener; an unclosed block runs to the end.
    @Test func whatOpensAndWhatCloses() {
        #expect(fencedLineMask(["```", "a", "`````", "b"]) == [true, true, true, false])
        #expect(fencedLineMask(["````", "```", "```x", "````  "]) == [true, true, true, true])
        #expect(fencedLineMask(["```js`", "a"]) == [false, false])
        #expect(fencedLineMask(["\\```", "a", " ```", "b"]) == [false, false, false, false])
        #expect(fencedLineMask(["a", "```", "b", "c"]) == [false, true, true, true])
        #expect(fencedLineMask([]) == [])
    }

    /// Page text that starts like a fence, after nothing but blanks, gets a backslash: no line
    /// but a code block's own can open or close one. Backticks inside a line stay as they are. A
    /// read that does not ask for code blocks prints the line as it did before them.
    @Test func pageTextThatLooksLikeAFenceIsEscaped() {
        #expect(escapingCodeFences("```not a fence\n\t```js\na ``` in the middle") == "\\```not a fence\n\t\\```js\na ``` in the middle")
        #expect(escapingCodeFences("  ```x\n\u{00A0}```y\nplain") == "  \\```x\n\u{00A0}\\```y\nplain")
        #expect(escapingCodeFences("no fence here") == "no fence here")
        let paragraph = DomNode(
            id: "p", element: DomElement(tagName: "p", textContent: "```bash"),
            content: DomContent(comprehensiveText: "```bash"),
            positioning: DomPositioning(distanceToViewportBorder: 0, isInViewport: true, isVisible: true))
        let out = serializeFullMarkdown([paragraph], DomSerializeOptions(codeBlocks: true))
        #expect(out == "\\```bash", "\(out)")
        #expect(fencedLineMask(lines(out)) == [false])
        #expect(serializeFullMarkdown([paragraph]) == "```bash")
    }
}

@Suite("code blocks: the outline reads code as code")
struct CodeBlockStructureTests {

    /// No heading, landmark or table row comes from a block's lines; its controls still count.
    @Test func headingsLandmarksAndRowsInsideABlockAreCode() {
        let page = [
            "# Guide",
            "intro",
            "```",
            "# OK",
            "## also a comment",
            "[nav]",
            "[Revealed type] {aloha-id=\"x-1\" h2}",
            "| a | b |",
            "| --- | --- |",
            "| 1 | 2 |",
            "   [4] {aloha-id=\"x-2\" a}. Handshake",
            "```",
            "## Next",
            "text",
        ]
        let structure = PageStructure(lines: page, codeBlocks: true)
        #expect(structure.sections.map(\.title) == ["Guide", "Next"])
        #expect(structure.sections.map(\.endLine) == [14, 14])
        #expect(structure.sections.map(\.line) == [1, 13])
        #expect(structure.tables.isEmpty)
        #expect(structure.elements.links == 1)
        #expect(structure.elements.other == 1)
        #expect(structure.hasCodeBlocks)
        #expect(!PageStructure(lines: ["# A", "| a | b |", "| 1 | 2 |"], codeBlocks: true).hasCodeBlocks)
        // A read that did not ask for blocks has none: its lines read as they did before them.
        let before = PageStructure(lines: page)
        #expect(!before.hasCodeBlocks)
        #expect(before.sections.map(\.title) == ["Guide", "OK", "also a comment", "Revealed type", "Next"])
        #expect(before.tables.count == 1)
    }

    /// Code in a cell prints as a block under its row; the table goes on after it.
    @Test func aTableGoesOnPastCodeInACell() {
        let page = [
            "| Option | Example |",
            "| --- | --- |",
            "| retries | |",
            "```",
            "retries = 3",
            "| not | a row |",
            "x",
            "y",
            "z",
            "```",
            "| timeout | |",
            "| verbose | |",
        ]
        let tables = PageStructure(lines: page, codeBlocks: true).tables
        #expect(tables.count == 1)
        #expect(tables.first?.rows == 3)
        #expect(tables.first?.endLine == 12)
    }

    /// An example between two tables, with words before and after it, ends the first table: it
    /// does not hang under a row, and the table after it is another one.
    @Test func anExampleBetweenTwoTablesEndsTheFirst() {
        let page = [
            "| Name | Default |",
            "| --- | --- |",
            "| retries | 3 |",
            "| timeout | 30 |",
            "Example:",
            "```",
            "config = load()",
            "config.retries = 5",
            "config.timeout = 10",
            "print(config)",
            "```",
            "The table below lists the environment variables.",
            "| Variable | Meaning | Since |",
            "| --- | --- | --- |",
            "| APP_HOME | home | 1.0 |",
            "| APP_LOG | log level | 1.2 |",
        ]
        let tables = PageStructure(lines: page, codeBlocks: true).tables
        #expect(tables.map(\.startLine) == [1, 13], "\(tables)")
        #expect(tables.map(\.endLine) == [4, 16], "\(tables)")
        #expect(tables.map(\.rows) == [2, 2], "\(tables)")
        #expect(tables.map(\.columns) == [["Name", "Default"], ["Variable", "Meaning", "Since"]], "\(tables)")
    }

    /// A block right under a row ends the table when what follows it is a table of another
    /// shape, or one with a header of its own.
    @Test func aBlockUnderARowBridgesOnlyToTheSameTable() {
        let shapes = ["| a | b |", "| --- | --- |", "| 1 | 2 |", "```", "x", "```", "| c | d | e |", "| --- | --- | --- |", "| 3 | 4 | 5 |"]
        #expect(PageStructure(lines: shapes, codeBlocks: true).tables.map(\.startLine) == [1, 7])
        let headed = ["| a | b |", "| --- | --- |", "| 1 | 2 |", "```", "x", "```", "| c | d |", "| --- | --- |", "| 3 | 4 |"]
        #expect(PageStructure(lines: headed, codeBlocks: true).tables.map(\.startLine) == [1, 7])
    }

    /// A key/value table with a header cell on every row has a separator under each row: one right
    /// after a block under such a row is the next row's, not another table's header.
    @Test func aBlockInATableOfHeaderRowsBridgesToItsNextRow() {
        let page = [
            "| Option | Description |", "| --- | --- |",
            "| alpha | First |", "| --- | --- |",
            "```", "alpha_example", "```",
            "| beta | Second |", "| --- | --- |",
            "| gamma | Third |", "| --- | --- |",
            "```", "gamma_example", "gamma_two", "```",
            "| delta | Fourth |", "| --- | --- |",
        ]
        let tables = PageStructure(lines: page, codeBlocks: true).tables
        #expect(tables.map(\.startLine) == [1], "\(tables)")
        #expect(tables.map(\.endLine) == [17], "\(tables)")
        #expect(tables.map(\.columns) == [["Option", "Description"]], "\(tables)")
        #expect(tables.map(\.rows) == [5], "\(tables)")
    }

    /// The heading pattern the outline offers finds code comments too on a page with code: it
    /// says so there, and only there.
    @Test func theHeadingHintNamesCodeLinesOnlyWhenThereAreSome() {
        var plain: [String] = []
        var withCode: [String] = []
        for chapter in 1...70 {
            plain.append("# Chapter \(chapter)")
            plain.append("text")
            withCode.append("# Chapter \(chapter)")
            withCode += ["```", "# a comment", "```"]
        }
        let outline = PageOutline.render(pageSnapshot(withCode, codeBlocks: true))
        #expect(outline.contains(#"^#|" h[1-6]\}"#))
        #expect(outline.contains("`#` lines inside ``` code blocks, which are code, not headings"), "\(outline)")
        #expect(!PageOutline.render(pageSnapshot(plain, codeBlocks: true)).contains("code blocks"))
        #expect(PageStructure(lines: withCode, codeBlocks: true).sections.count == 70)
        // A read that did not ask for blocks: every `#` line is a heading, and no hint.
        #expect(!PageOutline.render(pageSnapshot(withCode)).contains("code blocks"))
        #expect(PageStructure(lines: withCode).sections.count == 140)
    }
}

@Suite("code blocks: whitespace and the observation cap")
struct CodeBlockObservationTests {

    /// The read's whitespace pass leaves a block's spacing alone, trailing blanks aside; on a read
    /// that did not ask for blocks it tidies every line, as it did before them.
    @Test func theWhitespacePassLeavesCodeAlone() {
        let page = "text   with\tgaps  \n\tindent tab\n```\nif x:\n\treturn  1   \n    deep\t\n```\n  - item   two"
        #expect(AgentDOMService.tidiedWhitespace(page, codeBlocks: true)
                == "text with gaps\nindent tab\n```\nif x:\n\treturn  1\n    deep\n```\n  - item two")
        #expect(AgentDOMService.tidiedWhitespace(page) == "text with gaps\nindent tab\n```\nif x:\nreturn 1\n    deep\n```\n  - item two")
    }

    private func blockPage(rows: Bool) -> String {
        var page = ["# Listing"] + (1...40).map { "intro line \($0) with some words in it" }
        page.append("```")
        page += (1...400).map { rows ? "| \($0) | diagram cell |" : "    code line \($0) = value(\($0))" }
        page.append("```")
        page += (1...10).map { "closing line \($0) with some words in it" }
        return page.joined(separator: "\n")
    }

    /// A cut inside a block closes it where the head stops and opens it again where the tail
    /// starts, on whole lines, so the truncation note is never read as code and the tail's
    /// closing fence never as an opening one.
    @Test func aCutInsideABlockClosesAndReopensIt() {
        let page = blockPage(rows: false)
        let (out, _) = AgentDOMService.cappedObservation(markdown: page, tokenCount: 0, cap: 1500, codeBlocks: true)
        let outLines = lines(out)
        let note = try! #require(outLines.firstIndex { $0.contains("observation truncated") })
        let mask = fencedLineMask(outLines)
        #expect(!mask[note], "\(out)")
        #expect(outLines[note - 2] == "```", "the head closes the block:\n\(out)")
        #expect(outLines[note + 2] == "```", "the tail opens it again:\n\(out)")
        #expect(outLines[note - 3].hasPrefix("    code line "), "\(out)")
        #expect(outLines[note + 3].hasPrefix("    code line "), "\(out)")
        // Every kept code line is whole.
        for (index, line) in outLines.enumerated() where mask[index] && line != "```" {
            #expect(line.range(of: #"^    code line (\d+) = value\(\1\)$"#, options: .regularExpression) != nil, "\(line)")
        }
        #expect(codeFences(outLines).allSatisfy { $0.close != nil })
        #expect(outLines.last == "closing line 10 with some words in it")
    }

    /// `|` lines of code that the cut hides are not table rows.
    @Test func codeLinesAreNotCountedAsHiddenRows() {
        let (out, _) = AgentDOMService.cappedObservation(markdown: blockPage(rows: true), tokenCount: 0, cap: 1500, codeBlocks: true)
        #expect(out.contains("observation truncated"))
        #expect(!out.contains("TABLE ROW"), "\(out)")
        #expect(out.contains("scroll or read a specific section"))
        // A read that did not ask for blocks is cut as before them: no fence of its own, and the
        // `|` lines hidden are rows.
        let (before, _) = AgentDOMService.cappedObservation(markdown: blockPage(rows: true), tokenCount: 0, cap: 1500)
        #expect(before.contains("TABLE ROWS"), "\(before)")
        #expect(!before.contains("```\n\n… [observation truncated"), "\(before)")
    }

    /// A page that is one long line of code (raw JSON, a minified file) keeps a clipped part of
    /// that line on each side, said as such, in a closed block: not the truncation note alone.
    @Test func aBlockOfOneLongLineKeepsPartOfIt() throws {
        let value = String(repeating: "v", count: 300_000)
        let page = "```\n{\"k\":\"" + value + "\"}\n```"
        let (out, _) = AgentDOMService.cappedObservation(markdown: page, tokenCount: 0, cap: 8000, codeBlocks: true)
        let outLines = lines(out)
        let note = try! #require(outLines.firstIndex { $0.contains("observation truncated") }, "\(out.prefix(300))")
        #expect(!fencedLineMask(outLines)[note])
        #expect(codeFences(outLines).count == 2)
        #expect(codeFences(outLines).allSatisfy { $0.close != nil })
        #expect(outLines[0] == "```")
        #expect(outLines[1].hasPrefix("{\"k\":\"vvvv"), "\(outLines[1].prefix(80))")
        #expect(outLines[1].range(of: #"vvv… \[[0-9,]+ more characters on this line\]$"#, options: .regularExpression) != nil,
                "\(outLines[1].suffix(80))")
        #expect(outLines[1].count > 20_000)
        #expect(outLines[note - 2] == "```")
        #expect(outLines[note + 2] == "```")
        #expect(outLines[note + 3].range(of: #"^\[[0-9,]+ earlier characters on this line\] …vvv"#, options: .regularExpression) != nil,
                "\(outLines[note + 3].prefix(80))")
        #expect(outLines[note + 3].hasSuffix("vvv\"}"))
        #expect(outLines.last == "```")
        // The hidden part is what is said to be hidden.
        let shown = outLines[1].filter { $0 == "v" }.count + outLines[note + 3].filter { $0 == "v" }.count
        let hidden = try #require(out.range(of: #"/ ([0-9]+) chars hidden"#, options: .regularExpression)
            .map { String(out[$0]).filter(\.isNumber) }.flatMap { Int($0) })
        #expect(shown + hidden == 300_000, "\(shown) + \(hidden)")
        let tokens = try #require(out.range(of: #"~([0-9]+) tokens"#, options: .regularExpression)
            .map { String(out[$0]).filter(\.isNumber) }.flatMap { Int($0) })
        #expect(abs(tokens - hidden / 4) <= 2, "\(tokens) tokens for \(hidden) chars")

        // A short line ahead of the long one does not stand in for it either.
        let mixed = "intro\n```\n// header\n" + String(repeating: "x", count: 5000) + "\nlast\n```"
        let (cut, _) = AgentDOMService.cappedObservation(markdown: mixed, tokenCount: 0, cap: 400, codeBlocks: true)
        let cutLines = lines(cut)
        #expect(cutLines.prefix(3) == ["intro", "```", "// header"], "\(cut)")
        #expect(cutLines[3].hasPrefix("xxxx") && cutLines[3].hasSuffix("more characters on this line]"), "\(cut)")
        #expect(codeFences(cutLines).allSatisfy { $0.close != nil }, "\(cut)")
    }

    /// A line of ordinary length is kept whole or left out, wherever the cut falls: a cut that
    /// keeps no whole line of a block on one side moves past the block, not into a line of it.
    @Test func aShortCodeLineIsNeverCut() {
        var page = (1...60).map { "intro line \($0) with some words in it" }
        page.append("```")
        page += (1...200).map { "    code line \($0) = value(\($0))" }
        page.append("```")
        page += (1...5).map { "closing line \($0)" }
        let text = page.joined(separator: "\n")
        for cap in stride(from: 300, through: 1200, by: 5) {
            let (out, _) = AgentDOMService.cappedObservation(markdown: text, tokenCount: 0, cap: cap, codeBlocks: true)
            let outLines = lines(out)
            let mask = fencedLineMask(outLines)
            #expect(!out.contains("characters on this line]"), "cap \(cap):\n\(out)")
            for (index, line) in outLines.enumerated() where mask[index] && line != "```" {
                #expect(line.range(of: #"^    code line (\d+) = value\(\1\)$"#, options: .regularExpression) != nil, "cap \(cap): \(line)")
            }
            #expect(codeFences(outLines).allSatisfy { $0.close != nil }, "cap \(cap):\n\(out)")
        }
    }

    /// A tail that starts in the middle of a line of page text never opens a block, even when
    /// what is left of that line starts with backticks. A read that did not ask for blocks keeps
    /// the tail as it was.
    @Test func aTailStartingMidLineOpensNoBlock() {
        var page = (1...200).map { "intro line \($0) with a few words in it" }
        page.append("use the marker ```js to open a block, and more words after it")
        page += (1...5).map { "end line \($0)" }
        let text = page.joined(separator: "\n")
        var opened = 0
        var kept = 0
        for cap in 60...200 {
            let (out, _) = AgentDOMService.cappedObservation(markdown: text, tokenCount: 0, cap: cap, codeBlocks: true)
            let outLines = lines(out)
            #expect(codeFences(outLines).isEmpty, "cap \(cap):\n\(out)")
            if outLines.contains(where: { $0.hasPrefix("\\```js to open") }) { opened += 1 }
            let (before, _) = AgentDOMService.cappedObservation(markdown: text, tokenCount: 0, cap: cap)
            #expect(!before.contains("\\```"), "cap \(cap):\n\(before)")
            if lines(before).contains(where: { $0.hasPrefix("```js to open") }) { kept += 1 }
        }
        #expect(opened > 0, "no cap cut right before the backticks")
        #expect(kept == opened)
    }

    /// A cut that leaves none of a block's code on one side moves past the whole block.
    @Test func aCutThatKeepsNoCodeLeavesNoEmptyBlock() {
        let cut = AgentDOMService.fenceSafeCut(
            lineLengths: [5, 3, 4, 3, 5], fences: [CodeFence(open: 1, close: 3, ticks: 3)],
            headChars: 8, tailChars: 6)
        // "intro\n```\ncode\n```\nouter": the head stopped right after the opening fence and the
        // tail starts on the closing one.
        #expect(cut.headChars == 5)
        #expect(cut.closeTicks == nil)
        #expect(cut.tailChars == 5)
        #expect(cut.openTicks == nil)
    }
}
