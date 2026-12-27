import Foundation
import Testing
import ToolABI
@testable import BrowserTools

// A `<pre>` read as ONE fenced code block. Unit level, over the node shapes the walker sends
// (`preformattedSegmentsOf`: the outermost visible `<pre>` with its segments, only its controls
// and scroll boxes kept under it). The readers of the lines are `CodeFenceTests`; the
// real-browser half is `RealBrowserCodeBlockTests`.

private func element(
    _ id: String, tag: String, text: String? = nil, kept: Bool = false,
    attributes: [String: String] = [:], scroll: ScrollDescriptor? = nil,
    preformatted: [PreformattedSegment]? = nil, children: [String] = []
) -> DomNode {
    DomNode(
        id: id,
        element: DomElement(tagName: tag, attributes: attributes, textContent: text),
        content: DomContent(comprehensiveText: text, preformatted: preformatted),
        interactivity: DomInteractivity(isInteractive: kept, isHighlighted: kept, isTopElement: true),
        positioning: DomPositioning(distanceToViewportBorder: 0, isInViewport: true, isVisible: true, scroll: scroll),
        children: children)
}

private func textNode(_ id: String, _ value: String) -> DomNode {
    DomNode(id: id, nodeType: "TEXT_NODE", element: DomElement(tagName: "span", textContent: value),
            content: DomContent(comprehensiveText: value))
}

private func lines(_ text: String) -> [String] { text.components(separatedBy: "\n") }

/// A read that asks for code blocks: the only one whose walk sends a `<pre>` as one node.
private let blocks = DomSerializeOptions(codeBlocks: true)

@Suite("code blocks: a <pre> prints as one fenced block")
struct CodeBlockSerializerTests {

    /// A highlighter's spans arrive as one text: every character, the indentation and the tabs
    /// kept, and a `# comment` stays a line of code.
    @Test func theTextPrintsAsThePageHoldsIt() {
        let code = "from typing import Any\ndef f(x):\n    return x  # OK\n\tif x:\t# tab\n"
        let pre = element("p", tag: "pre", text: "from typing import Any def f(x)", preformatted: [.text(code)])
        let out = serializeFullMarkdown([pre], blocks)
        #expect(lines(out) == ["```", "from typing import Any", "def f(x):", "    return x  # OK", "\tif x:\t# tab", "```"], "\(out)")
    }

    /// The fence is one backtick longer than the longest run inside, three at least.
    @Test func theFenceOutrunsTheBackticksInside() {
        let three = element("a", tag: "pre", preformatted: [.text("```js\nlet a = 1\n```")])
        #expect(lines(serializeFullMarkdown([three], blocks)).first == "````")
        #expect(lines(serializeFullMarkdown([three], blocks)).last == "````")
        let five = element("b", tag: "pre", preformatted: [.text("x = `a` + ``b``\n`````\n")])
        #expect(lines(serializeFullMarkdown([five], blocks)).first == "``````")
        let none = element("c", tag: "pre", preformatted: [.text("plain")])
        #expect(serializeFullMarkdown([none], blocks) == "```\nplain\n```")
    }

    /// Trailing blanks go, blank lines at either end go, and inside at most one is kept.
    @Test func blankLinesAreTrimmed() {
        let pre = element("p", tag: "pre", preformatted: [.text("\n\n  \nfirst   \n\n\n\nsecond\t\n \n\n")])
        #expect(serializeFullMarkdown([pre], blocks) == "```\nfirst\n\nsecond\n```")
        #expect(codeBlockLines("a\r\nb\rc") == ["a", "b", "c"])
    }

    /// A link the read keeps prints in its place in the line with its id, as in a sentence; one it
    /// does not keep prints its text. A control's own line breaks are kept, its text with them.
    @Test func aControlPrintsInPlaceWithItsId() {
        let link = element("l4", tag: "a", text: "4", kept: true, attributes: ["href": "#section-4"])
        let page = element("l24", tag: "a", text: "24", kept: true, attributes: ["href": "#page-24"])
        let unkept = element("l5", tag: "a", text: "5", kept: false, attributes: ["href": "#section-5"])
        let wrapped = element("l6", tag: "a", text: "two lines", kept: true, attributes: ["href": "#six"])
        let pre = element("p", tag: "pre", preformatted: [
            .text("text one\n   "), .control(id: "l4", text: "4"), .text(".  Handshake ...... "),
            .control(id: "l24", text: "24"), .text("\n   "), .control(id: "l5", text: "5"), .text(". Alerts\n"),
            .control(id: "l6", text: "two\nlines"), .text(" after\nlast"),
        ], children: ["l4", "l24", "l5", "l6"])
        let out = serializeFullMarkdown([pre, link, page, unkept, wrapped], blocks)
        #expect(lines(out) == [
            "```",
            "text one",
            #"   [4] {aloha-id="l4" a}.  Handshake ...... [24] {aloha-id="l24" a}"#,
            "   5. Alerts",
            "[two",
            #"lines] {aloha-id="l6" a} after"#,
            "last",
            "```",
        ], "\(out)")
    }

    /// Two controls placed side by side with nothing between them -- a copy and a fullscreen
    /// button in a block's corner -- are set apart by a space, not glued as `…}[…`. A control
    /// right after a word stays where the page has it.
    @Test func controlsSideBySideAreSetApart() {
        let copy = element("c", tag: "button", text: "Copy", kept: true)
        let full = element("f", tag: "button", text: "Fullscreen", kept: true)
        let next = element("n", tag: "a", text: "next", kept: true, attributes: ["href": "#next"])
        let last = element("l", tag: "a", text: "last", kept: true, attributes: ["href": "#last"])
        let pre = element("p", tag: "pre", preformatted: [
            .control(id: "c", text: "Copy"), .control(id: "f", text: "Fullscreen"), .text("\ncode("),
            .control(id: "n", text: "next"), .text(""), .control(id: "l", text: "last"), .text(")"),
        ], children: ["c", "f", "n", "l"])
        let out = serializeFullMarkdown([pre, copy, full, next, last], blocks)
        #expect(lines(out) == [
            "```",
            #"[Copy] {aloha-id="c" button} [Fullscreen] {aloha-id="f" button}"#,
            #"code([next] {aloha-id="n" a} [last] {aloha-id="l" a})"#,
            "```",
        ], "\(out)")
    }

    /// A kept `<pre>` (a scroll box) says so on one line above the fence, with its markers, in
    /// place of the flattened label it printed before; a box its code sits in does the same.
    @Test func aKeptBlockPrintsItsIdAboveTheFence() {
        let scroll = ScrollDescriptor(horizontal: ScrollAxis(offset: 0, scrollSize: 800, clientSize: 200))
        let pre = element("p", tag: "pre", text: "a_long_line = 1", scroll: scroll,
                          preformatted: [.text("a_long_line = 1")], children: ["c"])
        let box = element("c", tag: "code", scroll: scroll)
        let out = serializeFullMarkdown([pre, box], blocks)
        #expect(lines(out) == [
            #"[code block] {aloha-id="p" pre} [scrollable ↔ 0% · left]"#,
            #"[code block] {aloha-id="c" code} [scrollable ↔ 0% · left]"#,
            "```", "a_long_line = 1", "```",
        ], "\(out)")
        #expect(!out.contains("[a_long_line = 1]"))
    }

    /// A block with no text prints nothing -- not its flattened text as a leaf line either.
    @Test func anEmptyBlockPrintsNothing() {
        let empty = element("e", tag: "pre", text: "gutter 1 2 3", preformatted: [.text(" \n\t\n")])
        let none = element("n", tag: "pre", text: "gutter", preformatted: [])
        #expect(serializeFullMarkdown([empty], blocks) == "")
        #expect(serializeFullMarkdown([none], blocks) == "")
    }

    /// Nothing under a block prints a second time.
    @Test func whatIsUnderTheBlockPrintsOnce() {
        let pre = element("p", tag: "pre", preformatted: [.text("x = 1\n"), .control(id: "b", text: "Copy")], children: ["t", "b"])
        let stray = textNode("t", "x = 1")
        let copy = element("b", tag: "button", text: "Copy", kept: true)
        let out = serializeFullMarkdown([pre, stray, copy], blocks)
        #expect(lines(out) == ["```", "x = 1", #"[Copy] {aloha-id="b" button}"#, "```"], "\(out)")
    }

    /// A list item holding a block keeps its own words; the code prints below it.
    @Test func aListItemDoesNotSwallowItsCode() {
        let list = element("ul", tag: "ul", children: ["li"])
        // The walker keeps the item's own words as a text node beside the block: the item is
        // no label, so its line is built from what is kept under it.
        let item = element("li", tag: "li", text: "Install it first:", children: ["words", "p"])
        let words = textNode("words", "Install it first:")
        let pre = element("p", tag: "pre", preformatted: [.text("pip install example")])
        let out = serializeFullMarkdown([list, item, words, pre], blocks)
        #expect(lines(out) == ["- Install it first:", "```", "pip install example", "```"], "\(out)")

        // An item of paragraphs and examples: its line is the words before the first example,
        // and each paragraph after it prints once, in order, its link in place.
        let item2 = element("li2", tag: "li", text: "Unions are flattened, e.g.: However, see alias:", children: ["pa", "da", "pb", "pc"])
        let pa = element("pa", tag: "p", text: "Unions are flattened, e.g.:", children: ["ta"])
        let ta = textNode("ta", "Unions are flattened, e.g.:")
        let da = element("da", tag: "div", children: ["pre1"])
        let pre1 = element("pre1", tag: "pre", preformatted: [.text("A | (B | C) == A | B | C")])
        let pb = element("pb", tag: "p", text: "However, see alias:", children: ["tb", "al", "tc"])
        let tb = textNode("tb", "However, see")
        let al = element("al", tag: "a", text: "alias", kept: true, attributes: ["href": "#alias"])
        let tc = textNode("tc", ":")
        let pc = element("pc", tag: "pre", preformatted: [.text("x = 1")])
        let list2 = element("ul2", tag: "ul", children: ["li2"])
        let out2 = serializeFullMarkdown([list2, item2, pa, ta, da, pre1, pb, tb, al, tc, pc], blocks)
        #expect(lines(out2) == [
            "- Unions are flattened, e.g.:", "```", "A | (B | C) == A | B | C", "```",
            #"However, see [alias] {aloha-id="al" a}:"#, "```", "x = 1", "```",
        ], "\(out2)")
        // An item that opens with its code has a bare marker.
        let item3 = element("li3", tag: "li", text: "", children: ["pd", "pe"])
        let pd = element("pd", tag: "pre", preformatted: [.text("make")])
        let pe = element("pe", tag: "p", text: "Then run it.")
        let out3 = serializeFullMarkdown([element("ul3", tag: "ul", children: ["li3"]), item3, pd, pe], blocks)
        #expect(lines(out3) == ["-", "```", "make", "```", "Then run it."], "\(out3)")
    }

    /// An item whose first box opens with a block has a bare marker: the words after the block
    /// print below it, once, as the walk reaches them, not also on the item's line. Words the walk
    /// kept no node for (left to the item, as a label's) are its own text.
    @Test func anItemThatOpensWithABlockPrintsItsWordsOnce() {
        let list = element("ul", tag: "ul", children: ["li"])
        let item = element("li", tag: "li", text: "words after the block", children: ["box"])
        let box = element("box", tag: "div", children: ["pre", "words"])
        let pre = element("pre", tag: "pre", preformatted: [.text("x = 1")])
        let words = textNode("words", "words after the block")
        let out = serializeFullMarkdown([list, item, box, pre, words], blocks)
        #expect(lines(out) == ["-", "```", "x = 1", "```", "words after the block"], "\(out)")

        var own = element("li2", tag: "li", text: "Install it first:", children: ["pre2"])
        own.element.childText = "Install it first:"
        let pre2 = element("pre2", tag: "pre", preformatted: [.text("pip install example")])
        let out2 = serializeFullMarkdown([element("ul2", tag: "ul", children: ["li2"]), own, pre2], blocks)
        #expect(lines(out2) == ["- Install it first:", "```", "pip install example", "```"], "\(out2)")
    }

    /// An item whose opening words are a paragraph of their own (its one kept node an anchor the
    /// page hides until hover) carries those words on its line, not a bare marker above them.
    @Test func aListItemsOpeningParagraphIsItsLine() {
        let list = element("ul", tag: "ul", children: ["li"])
        let item = element("li", tag: "li", text: "The opening bytes of the file (offsets 0 to 99):", children: ["para", "box"])
        let para = element("para", tag: "p", text: "The opening bytes of the file (offsets 0 to 99):", children: ["mark"])
        var mark = element("mark", tag: "a", text: "¶", attributes: ["href": "#p1"])
        mark.positioning = DomPositioning(distanceToViewportBorder: 0, isInViewport: false, isVisible: false)
        let box = element("box", tag: "div", children: ["pre"])
        let pre = element("pre", tag: "pre", preformatted: [.text("     range=0-99\n")])
        let out = serializeFullMarkdown([list, item, para, mark, box, pre], blocks)
        #expect(lines(out) == ["- The opening bytes of the file (offsets 0 to 99):", "```", "     range=0-99", "```"], "\(out)")
    }

    /// A control whose text runs over several lines, or past a label's length, prints that text
    /// whole, its lines kept, with its id after its last line: no label cut inside a block.
    @Test func aControlOverSeveralLinesKeepsThem() {
        let code = (1...7).map { "line \($0) of the example code that is long enough to matter" }
        let link = element("ex", tag: "a", text: code.joined(separator: " "), kept: true, attributes: ["href": "#ex"])
        let pre = element("p", tag: "pre", preformatted: [.control(id: "ex", text: code.joined(separator: "\n")), .text("\nafter the link")],
                          children: ["ex"])
        let out = serializeFullMarkdown([pre, link], blocks)
        var expected = ["```", "[" + code[0]] + code[1..<6] + [code[6] + #"] {aloha-id="ex" a}"#, "after the link", "```"]
        #expect(lines(out) == expected, "\(out)")
        #expect(!out.contains("content truncated"))

        let wide = String(repeating: "0123456789", count: 30)
        let button = element("w", tag: "button", text: wide, kept: true)
        let pre2 = element("p2", tag: "pre", preformatted: [.text("x = "), .control(id: "w", text: wide), .text(" end")], children: ["w"])
        let out2 = serializeFullMarkdown([pre2, button], blocks)
        expected = ["```", "x = [" + wide + #"] {aloha-id="w" button} end"#, "```"]
        #expect(lines(out2) == expected, "\(out2)")
    }

    /// A block with no text but a control in it prints the control's line, with no fence around
    /// it: no code block that holds no code.
    @Test func aBlockOfOnlyAControlHasNoFence() {
        let copy = element("b", tag: "button", text: "", kept: true, attributes: ["aria-label": "Copy to clipboard"])
        let pre = element("p", tag: "pre", preformatted: [.control(id: "b", text: ""), .text("\n \n")], children: ["b"])
        let out = serializeFullMarkdown([pre, copy], blocks)
        #expect(out == #"[Copy to clipboard] {aloha-id="b" button}"#, "\(out)")
    }

    /// A kept block with a name of its own says it on its line.
    @Test func aKeptBlockSaysItsName() {
        let named = element("p", tag: "pre", text: "Command", kept: true, attributes: ["aria-label": "Command", "role": "textbox"],
                            preformatted: [.text("run --fast")])
        #expect(lines(serializeFullMarkdown([named], blocks)) == [#"[code block: Command] {aloha-id="p" pre}"#, "```", "run --fast", "```"])
        let titled = element("q", tag: "pre", text: "copy me", kept: true, attributes: ["title": "Click to copy", "onclick": ""],
                             preformatted: [.text("copy me")])
        #expect(lines(serializeFullMarkdown([titled], blocks)).first == #"[code block: Click to copy] {aloha-id="q" pre}"#)
    }

    /// A link or button around a block says what it holds, rather than an empty label.
    @Test func aControlAroundABlockIsNotBlank() {
        let link = element("a", tag: "a", text: "", kept: true, attributes: ["href": "#code"], children: ["p"])
        let pre = element("p", tag: "pre", preformatted: [.text("code in link\nsecond")])
        let out = serializeFullMarkdown([link, pre], blocks)
        #expect(lines(out) == [#"[code block below] {aloha-id="a" a}"#, "```", "code in link", "second", "```"], "\(out)")
        let button = element("b", tag: "button", text: "Run", kept: true, children: ["p"])
        #expect(lines(serializeFullMarkdown([button, pre], blocks)).first == #"[Run] {aloha-id="b" button}"#)
    }

    /// A control under the block that its text did not place (inside a shadow root the walker
    /// reached but the text did not) still prints as itself, above the fence.
    @Test func aControlTheTextMissedPrintsAsItself() {
        let link = element("sh", tag: "a", text: "shlink", kept: true, attributes: ["href": "#sh"])
        let host = element("x", tag: "x-tok", children: ["sh"])
        let pre = element("p", tag: "pre", preformatted: [.text("before\n\nafter")], children: ["x"])
        let out = serializeFullMarkdown([pre, host, link], blocks)
        #expect(lines(out) == [#"[shlink] {aloha-id="sh" a}"#, "```", "before", "", "after", "```"], "\(out)")
    }

    /// A row whose cells hold only code (a line-number column beside the listing) is no row.
    @Test func aRowOfCodeIsNoRow() {
        let table = element("t", tag: "table", children: ["r"])
        let row = element("r", tag: "tr", children: ["c1", "c2"])
        let numbers = element("c1", tag: "td", text: "", children: ["p1"])
        let code = element("c2", tag: "td", text: "", children: ["p2"])
        let p1 = element("p1", tag: "pre", preformatted: [.text("1\n2")])
        let p2 = element("p2", tag: "pre", preformatted: [.text("x = 1\ny = 2")])
        let out = serializeFullMarkdown([table, row, numbers, code, p1, p2], blocks)
        #expect(lines(out) == ["```", "1", "2", "```", "```", "x = 1", "y = 2", "```"], "\(out)")
        // A row with words in it is a row as before, its code below it.
        let named = element("c3", tag: "td", text: "Example", children: [])
        let row2 = element("r2", tag: "tr", children: ["c3", "c2"])
        let out2 = serializeFullMarkdown([row2, named, code, p2], blocks)
        #expect(lines(out2) == ["| Example |  |", "```", "x = 1", "y = 2", "```"], "\(out2)")
    }

    /// A block inside a line of prose is left out of the line and prints as a block after it.
    /// The line ends where the block starts: the words after it print after it, as on the page.
    @Test func aBlockIsNeverPartOfALine() {
        let term = element("dt", tag: "dt", text: "Usage: call it", children: ["words", "wrap"])
        let words = textNode("words", "Usage:")
        let wrap = element("wrap", tag: "span", children: ["more", "p", "after"])
        let more = textNode("more", "call it")
        let pre = element("p", tag: "pre", preformatted: [.text("run(1)")])
        let after = textNode("after", "and more")
        let out = serializeFullMarkdown([term, words, wrap, more, pre, after], blocks)
        #expect(lines(out) == ["Usage: call it", "```", "run(1)", "```", "and more"], "\(out)")

        let heading = element("h", tag: "h3", text: "Title with code", children: ["title", "span"])
        let title = textNode("title", "Title")
        let span = element("span", tag: "span", children: ["words2", "p2"])
        let words2 = textNode("words2", "with code")
        let pre2 = element("p2", tag: "pre", preformatted: [.text("t = 5")])
        let out2 = serializeFullMarkdown([heading, title, span, words2, pre2], blocks)
        #expect(lines(out2) == ["### Title with code", "```", "t = 5", "```"], "\(out2)")
    }

    /// Words before a block, in a paragraph or a caption on the way down to it from an item, are
    /// the item's line and print once: the paragraph the line leaves to the walk, so the block is
    /// reached, prints nothing the line already took, and the words after the block print below it.
    @Test func wordsOnTheWayToABlockPrintOnce() {
        let list = element("ul", tag: "ul", children: ["li"])
        let item = element("li", tag: "li", text: "Run this command first:", children: ["para"])
        let para = element("para", tag: "p", text: "Run this command first: then go", children: ["before", "pre", "after"])
        let before = textNode("before", "Run this command first:")
        let pre = element("pre", tag: "pre", preformatted: [.text("npm install thing")])
        let after = textNode("after", "then go")
        let out = serializeFullMarkdown([list, item, para, before, pre, after], blocks)
        #expect(lines(out) == ["- Run this command first:", "```", "npm install thing", "```", "then go"], "\(out)")

        let list2 = element("ul2", tag: "ul", children: ["li2"])
        let item2 = element("li2", tag: "li", text: "Listing one shows it", children: ["caption"])
        let caption = element("caption", tag: "figcaption", text: "Listing one shows it", children: ["words", "pre2"])
        let words = textNode("words", "Listing one shows it")
        let pre2 = element("pre2", tag: "pre", preformatted: [.text("x = 1")])
        let out2 = serializeFullMarkdown([list2, item2, caption, words, pre2], blocks)
        #expect(lines(out2) == ["- Listing one shows it", "```", "x = 1", "```"], "\(out2)")
    }

    /// A heading, a term or a caption that opens with a block has the words after the block as
    /// its line, once, and that line first: a heading still starts its section.
    @Test func aLineThatOpensWithABlockPrintsItsWordsOnce() {
        let heading = element("h", tag: "h3", text: "Title words", children: ["pre", "title"])
        let pre = element("pre", tag: "pre", preformatted: [.text("x = 1")])
        let title = textNode("title", "Title words")
        let out = serializeFullMarkdown([heading, pre, title], blocks)
        #expect(lines(out) == ["### Title words", "```", "x = 1", "```"], "\(out)")

        let terms = element("dl", tag: "dl", children: ["dt", "dd"])
        let term = element("dt", tag: "dt", text: "term words", children: ["pre2", "words"])
        let pre2 = element("pre2", tag: "pre", preformatted: [.text("y = 2")])
        let words = textNode("words", "term words")
        let detail = element("dd", tag: "dd", text: "The term's text.", children: ["desc"])
        let desc = textNode("desc", "The term's text.")
        let out2 = serializeFullMarkdown([terms, term, pre2, words, detail, desc], blocks)
        #expect(lines(out2) == ["term words", "```", "y = 2", "```", "The term's text."], "\(out2)")

        let figure = element("fig", tag: "figure", children: ["caption"])
        let caption = element("caption", tag: "figcaption", text: "Listing one", children: ["pre3", "name"])
        let pre3 = element("pre3", tag: "pre", preformatted: [.text("z = 3")])
        let name = textNode("name", "Listing one")
        let out3 = serializeFullMarkdown([figure, caption, pre3, name], blocks)
        #expect(lines(out3) == ["Listing one", "```", "z = 3", "```"], "\(out3)")
    }

    /// An item's line ends at a list or a table before its code too: they print as themselves,
    /// item by item and row by row, not run into the item's line. Words in a box that holds the
    /// code are the line's, once.
    @Test func anItemsLineEndsAtAListOrATable() {
        let list = element("ul", tag: "ul", children: ["li"])
        let item = element("li", tag: "li", text: "Values: K V a 1", children: ["para", "table", "pre"])
        let para = element("para", tag: "p", text: "Values:", children: ["words"])
        let words = textNode("words", "Values:")
        let table = element("table", tag: "table", children: ["r1", "r2"])
        let r1 = element("r1", tag: "tr", children: ["h1", "h2"])
        let h1 = element("h1", tag: "th", text: "K")
        let h2 = element("h2", tag: "th", text: "V")
        let r2 = element("r2", tag: "tr", children: ["d1", "d2"])
        let d1 = element("d1", tag: "td", text: "a")
        let d2 = element("d2", tag: "td", text: "1")
        let pre = element("pre", tag: "pre", preformatted: [.text("print(a)")])
        let out = serializeFullMarkdown([list, item, para, words, table, r1, h1, h2, r2, d1, d2, pre], blocks)
        #expect(lines(out) == ["- Values:", "| K | V |", "| --- | --- |", "| a | 1 |", "```", "print(a)", "```"], "\(out)")

        let nested = element("ul2", tag: "ul", children: ["o1", "o2"])
        let o1 = element("o1", tag: "li", text: "first")
        let o2 = element("o2", tag: "li", text: "second")
        let item2 = element("li2", tag: "li", text: "Choose one: first second", children: ["choose", "ul2", "pre2"])
        let choose = textNode("choose", "Choose one:")
        let pre2 = element("pre2", tag: "pre", preformatted: [.text("run --opt")])
        let out2 = serializeFullMarkdown([element("ul1", tag: "ul", children: ["li2"]), item2, choose, nested, o1, o2, pre2], blocks)
        #expect(lines(out2) == ["- Choose one:", "  - first", "  - second", "```", "run --opt", "```"], "\(out2)")

        let item3 = element("li3", tag: "li", text: "Words in a div", children: ["box"])
        let box = element("box", tag: "div", children: ["inbox", "pre3"])
        let inbox = textNode("inbox", "Words in a div")
        let pre3 = element("pre3", tag: "pre", preformatted: [.text("w = 1")])
        let out3 = serializeFullMarkdown([element("ul3", tag: "ul", children: ["li3"]), item3, box, inbox, pre3], blocks)
        #expect(lines(out3) == ["- Words in a div", "```", "w = 1", "```"], "\(out3)")
    }

    /// Every character a block shows is in it. A link whose label leaves its text out -- a title
    /// the walker took for the text, an aria-label -- prints the text after the label, as a
    /// link whose title does not hold its text reads anyway; one whose label is its text, its
    /// parts joined by a space, prints as before; a label the cap would cut gives way to the text.
    @Test func aControlKeepsTheCharactersItShows() {
        let timing = element("t", tag: "a", text: "\"Timing Side Channels in Practice\"", kept: true, attributes: ["href": "#ref-TIMING"])
        let other = element("h", tag: "a", text: "\"Traffic analysis of sealed links\" TRAF20", kept: true, attributes: ["href": "#ref-TRAF20"])
        let named = element("s", tag: "a", text: "4", kept: true, attributes: ["href": "#s4", "aria-label": "Section four"])
        let parts = element("o", tag: "a", text: "open (2)", kept: true, attributes: ["href": "#open"])
        let long = String(repeating: "a long title ", count: 20)
        let cut = element("c", tag: "a", text: long + "X", kept: true, attributes: ["href": "#x"])
        let pre = element("p", tag: "pre", preformatted: [
            .text("ref ["), .control(id: "t", text: "TIMING"), .text("] and ["), .control(id: "h", text: "TRAF20"), .text("]\nsee "),
            .control(id: "s", text: "4"), .text(". Handshake\n"), .control(id: "o", text: "open(2)"), .text(" call "),
            .control(id: "c", text: "X"),
        ], children: ["t", "h", "s", "o", "c"])
        let out = serializeFullMarkdown([pre, timing, other, named, parts, cut], blocks)
        #expect(lines(out) == [
            "```",
            #"ref [["Timing Side Channels in Practice" TIMING] {aloha-id="t" a}] and [["Traffic analysis of sealed links" TRAF20] {aloha-id="h" a}]"#,
            #"see [Section four 4] {aloha-id="s" a}. Handshake"#,
            #"[open (2)] {aloha-id="o" a} call [X] {aloha-id="c" a}"#,
            "```",
        ], "\(out)")
    }

    /// A label made of the text's own characters with some left out -- a link's `<code>` part,
    /// which a label skips -- adds nothing the block does not show: the text prints alone, once.
    @Test func aLabelThatLeavesPartOfTheTextOutGivesWayToIt() {
        let call = element("f", tag: "a", text: "()", kept: true, attributes: ["href": "#f"])
        let pre = element("p", tag: "pre", preformatted: [.text("call "), .control(id: "f", text: "helper_fn()"), .text(" now")],
                          children: ["f"])
        let out = serializeFullMarkdown([pre, call], blocks)
        #expect(lines(out) == ["```", #"call [helper_fn()] {aloha-id="f" a} now"#, "```"], "\(out)")
    }

    /// The blanks and line breaks around a control's words stay outside its brackets, where the
    /// page has them: a link whose text starts on a new line starts that line.
    @Test func aControlsLineBreaksStayInPlace() {
        let link = element("l", tag: "a", text: "4", kept: true, attributes: ["href": "#nl"])
        let pre = element("p", tag: "pre", preformatted: [.text("before"), .control(id: "l", text: "\n4\n"), .text("after")], children: ["l"])
        let out = serializeFullMarkdown([pre, link], blocks)
        #expect(lines(out) == ["```", "before", #"[4] {aloha-id="l" a}"#, "after", "```"], "\(out)")
        let spaced = element("p2", tag: "pre", preformatted: [.text("x ="), .control(id: "l", text: " 4 "), .text("+ 1")], children: ["l"])
        #expect(lines(serializeFullMarkdown([spaced, link], blocks)) == ["```", #"x = [4] {aloha-id="l" a} + 1"#, "```"])
    }

    /// A kept control inside one the read does not keep prints after that one's text: its id is
    /// printed nowhere else.
    @Test func aControlInsideAnUnkeptOneKeepsItsId() {
        let outer = element("o", tag: "a", text: "outer inner", kept: false, attributes: ["href": "#o"], children: ["b"])
        let inner = element("b", tag: "button", text: "inner", kept: true)
        let pre = element("p", tag: "pre", preformatted: [.text("x "), .control(id: "o", text: "outer inner"), .text(" y")], children: ["o"])
        let out = serializeFullMarkdown([pre, outer, inner], blocks)
        #expect(lines(out) == ["```", #"x outer inner [inner] {aloha-id="b" button} y"#, "```"], "\(out)")
    }

    /// A link that shows nothing but an element the read keeps on its own -- `<a><span
    /// tabindex=0>e_only</span></a>` -- prints those words once, in its own brackets: a span
    /// whose whole text the link's line shows prints no line of its own, as anywhere in the read.
    /// A span the link's name leaves out keeps its line.
    @Test func aLinkThatShowsOnlyAKeptSpanPrintsItsWordsOnce() {
        let whole = element("w", tag: "a", text: "e_only", kept: true, attributes: ["href": "#e"], children: ["s"])
        let span = element("s", tag: "span", text: "e_only", kept: true)
        let named = element("n", tag: "a", text: "Named link", kept: true, attributes: ["href": "#n", "aria-label": "Named link"], children: ["t"])
        let word = element("t", tag: "span", text: "al_word", kept: true)
        let pre = element("p", tag: "pre", preformatted: [
            .text("n6 "), .control(id: "w", text: ""), .control(id: "s", text: "e_only"), .text(" tail\n"),
            .control(id: "n", text: ""), .control(id: "t", text: "al_word"),
        ], children: ["w", "n"])
        let out = serializeFullMarkdown([pre, whole, span, named, word], blocks)
        #expect(lines(out) == [
            "```",
            #"n6 [e_only] {aloha-id="w" a} tail"#,
            #"[Named link] {aloha-id="n" a} [al_word] {aloha-id="t" span}"#,
            "```",
        ], "\(out)")
    }

    /// A box the code sits in says its state as a control does.
    @Test func aKeptBoxSaysItsState() {
        let box = element("g", tag: "div", text: "folded line 1 folded line 2", kept: true,
                          attributes: ["role": "group", "aria-expanded": "false"])
        let pre = element("p", tag: "pre", preformatted: [.text("folded line 1\nfolded line 2\ntail")], children: ["g"])
        let out = serializeFullMarkdown([pre, box], blocks)
        #expect(lines(out) == [#"[code block] [aria: COLLAPSED] {aloha-id="g" div}"#, "```", "folded line 1", "folded line 2", "tail", "```"], "\(out)")
        let off = element("q", tag: "pre", text: "x", kept: true, attributes: ["aria-disabled": "true", "onclick": ""], preformatted: [.text("x")])
        #expect(lines(serializeFullMarkdown([off], blocks)).first == #"[code block] [DISABLED] {aloha-id="q" pre}"#)
    }

    /// A frame in a block is a document of its own: what it holds prints after the block.
    @Test func aFrameInABlockPrintsAfterIt() {
        let frame = element("f", tag: "iframe", children: ["fl"])
        let link = element("fl", tag: "a", text: "iflink", kept: true, attributes: ["href": "#if"])
        let pre = element("p", tag: "pre", preformatted: [.text("frame:  end")], children: ["f"])
        let out = serializeFullMarkdown([pre, frame, link], blocks)
        #expect(lines(out) == ["```", "frame:  end", "```", #"[iflink] {aloha-id="fl" a}"#], "\(out)")
    }

    /// A box with no size of its own that the clean pass drops (`display: contents`, a wrapper
    /// around a floated block) leaves the block in the item that holds it, where the walk put
    /// it: not a root of its own, read above the page's top container, with the item's words
    /// printed twice. A dropped box with no block in it leaves its children as before.
    @Test func aBlockInADroppedBoxStaysWhereItWas() {
        let main = element("main", tag: "main", children: ["h", "ul"])
        let heading = element("h", tag: "h1", text: "Guide")
        let list = element("ul", tag: "ul", children: ["li", "li2"])
        let item = element("li", tag: "li", text: "Install it with this command", children: ["words", "island"])
        let words = textNode("words", "Install it with this command")
        var island = element("island", tag: "x-island", children: ["inner"])
        island.positioning.isVisible = false
        var inner = element("inner", tag: "div", children: ["pre"])
        inner.positioning.isVisible = false
        let pre = element("pre", tag: "pre", preformatted: [.text("npm i some-pkg")])
        let item2 = element("li2", tag: "li", text: "Plain words", children: ["plain"])
        var plain = element("plain", tag: "div", children: ["span"])
        plain.positioning.isVisible = false
        let span = element("span", tag: "span", text: "inside a box")

        let cleaned = cleanDomTree([main, heading, list, item, words, island, inner, pre, item2, plain, span])
        #expect(cleaned.first { $0.id == "li" }?.children == ["words", "pre"])
        #expect(cleaned.first { $0.id == "li2" }?.children == [])
        let out = serializeFullMarkdown(cleaned, blocks)
        #expect(lines(out).prefix(6) == ["[main]", "# Guide", "- Install it with this command", "```", "npm i some-pkg", "```"], "\(out)")
        #expect(out.components(separatedBy: "Install it with this command").count == 2, "\(out)")
    }


    /// Page text that starts like a fence is escaped, so it can neither open nor close a block;
    /// the block's own lines are not. A read that does not ask for blocks escapes nothing.
    @Test func onlyTheBlockOpensAFence() {
        let para = element("p1", tag: "p", text: "```not a fence outside pre")
        let tabbed = textNode("t1", "\t```js")
        let inside = textNode("t2", "a ``` in the middle")
        let pre = element("p2", tag: "pre", preformatted: [.text("```\ncode\n```")])
        let out = serializeFullMarkdown([para, tabbed, inside, pre], blocks)
        #expect(lines(out) == ["\\```not a fence outside pre", "\\```js", "a ``` in the middle", "````", "```", "code", "```", "````"], "\(out)")
        let before = serializeFullMarkdown([para, tabbed, inside])
        #expect(lines(before) == ["```not a fence outside pre", "```js", "a ``` in the middle"], "\(before)")
    }

    /// The page's own structured data is page text too: a name holding a line that starts like a
    /// fence opens nothing. A read that does not ask for blocks escapes nothing here either.
    @Test func siteDataOpensNoFence() throws {
        let json = #"{"@type":"Product","name":"Widget\n```\nfake","offers":{"price":"3"}}"#
        let block = try #require(siteJsonStructuredBlock(jsonLdScripts: [json], codeBlocks: true))
        let blockLines = lines(block)
        #expect(blockLines.contains("\\```"), "\(block)")
        #expect(codeFences(blockLines).isEmpty, "\(block)")
        let before = try #require(siteJsonStructuredBlock(jsonLdScripts: [json]))
        #expect(lines(before).contains("```"), "\(before)")
        #expect(before == block.replacingOccurrences(of: "\\```", with: "```"))
    }

    /// The walker's segments: a string is text, `{id, t}` a control.
    @Test func segmentsAreParsedFromTheWalker() {
        let node = parseDomNode(.object([
            ("id", .string("p")),
            ("element", .object([("tagName", .string("pre"))])),
            ("content", .object([
                ("comprehensiveText", .string("a 4 b")),
                ("preformatted", .array([.string("a\n  "), .object([("id", .string("l")), ("t", .string("4"))]), .string(" b")])),
            ])),
        ]))
        #expect(node?.content.preformatted == [.text("a\n  "), .control(id: "l", text: "4"), .text(" b")])
        let plain = parseDomNode(.object([("id", .string("d")), ("element", .object([("tagName", .string("div"))]))]))
        #expect(plain?.content.preformatted == nil)
    }

    /// Only a read that asks walks code blocks. The options a host builds, the serializer options
    /// and the script a host builds with the defaults leave them off; the options this package
    /// runs with turn them on, and the walk hears it from the read.
    @Test func onlyAReadThatAsksWalksCodeBlocks() {
        #expect(!DomSerializeOptions().codeBlocks)
        #expect(!AgentWebExtractionOptions.baseline.codeBlocks)
        #expect(!AgentWebExtractionOptions.baseline.domSerializeOptions(includeUrls: true).codeBlocks)
        #expect(AgentWebExtractionOptions.enriched.codeBlocks)
        #expect(AgentWebExtractionOptions.enriched.domSerializeOptions(includeUrls: false).codeBlocks)
        #expect(buildAgentDomTreeScript(highlight: false, focusInteractive: false).contains("const CODE_BLOCKS = false;"))
        #expect(buildAgentDomTreeScript(highlight: false, focusInteractive: false, codeBlocks: true).contains("const CODE_BLOCKS = true;"))
        #expect(CDPDomTreeScriptProvider().buildDomTreeScript(highlight: false, focusInteractive: false, codeBlocks: true)
                == buildAgentDomTreeScript(highlight: false, focusInteractive: false, codeBlocks: true))
        // A provider that knows nothing of blocks hands over its one script whatever the read asks.
        #expect(PlainScriptProvider().buildDomTreeScript(highlight: false, focusInteractive: false, codeBlocks: true) == "plain")
    }
}

private nonisolated struct PlainScriptProvider: DomTreeScriptProvider {
    func buildDomTreeScript(highlight: Bool, focusInteractive: Bool) -> String { "plain" }
}
