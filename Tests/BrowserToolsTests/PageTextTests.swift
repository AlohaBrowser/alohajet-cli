import Foundation
import Testing
import ToolABI
@testable import BrowserTools

// WORDS A READ USED TO LOSE, unit level, over the node shapes the walker now sends (taken from a
// real read of each case). The walker keeps an element's own text beside an element it shows
// (`aloha-own-text`), counts inline code in a row's, an item's, a control's and a sentence's
// text, and counts the words of an element inside a link. The serializer prints each word once:
// - an element's own text alone makes no line, so its line is the one it printed before;
// - a row, an item or a control whose line holds the words of an element under it takes that
//   element, which used to print those words again on a line of its own;
// - a promoted wrapper inside inline code, which the walk never reaches, prints in its sentence.
// The real-browser half is `RealBrowserPageTextTests`.

private func node(
    _ id: String, _ tag: String,
    text: String? = nil,
    comprehensive: String? = nil,
    attributes: [String: String] = [:],
    interactive: Bool = false,
    highlighted: Bool? = nil,
    visible: Bool = true,
    children: [String] = []
) -> DomNode {
    DomNode(
        id: id,
        element: DomElement(tagName: tag, attributes: attributes, textContent: text),
        content: DomContent(comprehensiveText: comprehensive ?? text),
        interactivity: DomInteractivity(isInteractive: interactive, isHighlighted: highlighted ?? interactive, isTopElement: true),
        positioning: DomPositioning(distanceToViewportBorder: 0, isInViewport: visible, isVisible: visible),
        children: children)
}

/// A text node; `own` marks one the walker used to drop as its element's own text.
private func textNode(_ id: String, _ text: String, own: Bool = false) -> DomNode {
    DomNode(id: id, nodeType: "TEXT_NODE",
            element: DomElement(tagName: "text", attributes: own ? ["aloha-own-text": "1"] : [:], textContent: text),
            content: DomContent(comprehensiveText: ""))
}

private func link(_ id: String, _ text: String) -> DomNode {
    node(id, "a", text: text, attributes: ["href": "#\(id)"], interactive: true)
}

private func lines(_ out: String) -> [String] {
    out.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
}

/// How many times `word` stands in `out` as a word of its own.
private func count(_ word: String, in out: String) -> Int {
    let pattern = try! NSRegularExpression(pattern: "(?<![\\w-])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\w-])")
    return pattern.numberOfMatches(in: out, range: NSRange(out.startIndex..., in: out))
}

private let readOptions: [DomSerializeOptions] = [DomSerializeOptions(), DomSerializeOptions(codeBlocks: true)]

@Suite("page text: words beside links and inline code print once")
struct PageTextTests {

    /// `<p>See <a>the docs</a></p>`, `<h3>Heading <code>h3_code</code> <a>permalink</a></h3>`,
    /// `<dd>Desc <a>dd link</a></dd>`: the element's own text and the link are one line, in order,
    /// the link with its id.
    @Test func ownTextBesideALinkIsItsLine() {
        let paragraph = [
            node("p", "p", text: "See", children: ["t", "a"]),
            textNode("t", "See", own: true),
            link("a", "the docs"),
        ]
        let heading = [
            node("h", "h3", text: "Heading h3_code", children: ["t", "c", "a"]),
            textNode("t", "Heading", own: true),
            node("c", "code", text: "h3_code", children: ["ct"]),
            textNode("ct", "h3_code"),
            link("a", "permalink"),
        ]
        let description = [
            node("dl", "dl", text: "Term Desc", children: ["dt", "dd"]),
            node("dt", "dt", text: "Term"),
            node("dd", "dd", text: "Desc", children: ["t", "a"]),
            textNode("t", "Desc", own: true),
            link("a", "dd link"),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(paragraph, options)
            #expect(lines(out) == [#"See [the docs] {aloha-id="a" a}"#], "\(out)")
            out = serializeFullMarkdown(heading, options)
            #expect(lines(out) == [#"### Heading h3_code [permalink] {aloha-id="a" a}"#], "\(out)")
            out = serializeFullMarkdown(description, options)
            #expect(lines(out) == ["Term", #"Desc [dd link] {aloha-id="a" a}"#], "\(out)")
        }
    }

    /// Its own text beside an element that prints nothing is no line of its own: the element's line
    /// is the one it printed before the walker kept that text -- its whole text, a title too --
    /// and the text does not print again below it.
    @Test func ownTextAloneKeepsTheLineItHad() {
        let titled = [
            node("p", "p", text: "tip Titled", attributes: ["title": "tip"], children: ["t", "box"]),
            textNode("t", "Titled", own: true),
            node("box", "span", text: ""),
        ]
        for options in readOptions {
            let out = serializeFullMarkdown(titled, options)
            #expect(lines(out) == ["tip Titled"], "\(out)")
        }
        // A promoted wrapper opening it still prints above it, the line unchanged.
        let changed = [
            node("p", "p", text: "Changed in version 2.4: The copy is now made on every call.", children: ["vm", "t"]),
            node("vm", "span", text: "Changed in version 2.4:", interactive: true),
            textNode("t", "The copy is now made on every call.", own: true),
        ]
        for options in readOptions {
            let out = serializeFullMarkdown(changed, options)
            #expect(lines(out) == [#"[Changed in version 2.4:] {aloha-id="vm" span}"#,
                                   "Changed in version 2.4: The copy is now made on every call."], "\(out)")
        }
    }

    /// A row's line holds a cell's inline code, and an item's line its item's: the code's own node
    /// prints no line of its own below it.
    @Test func codeInARowOrAnItemPrintsOnce() {
        let row = [
            node("table", "table", text: "sep defaults to True", children: ["tr"]),
            node("tr", "tr", text: "sep defaults to True", children: ["d1", "d2"]),
            node("d1", "td", text: "sep"),
            node("d2", "td", text: "defaults to True", children: ["c"]),
            node("c", "code", text: "True", children: ["ct"]),
            textNode("ct", "True"),
        ]
        let item = [
            node("ul", "ul", text: "Run make_install first", children: ["li"]),
            node("li", "li", text: "Run make_install first", children: ["t1", "c", "t2"]),
            textNode("t1", "Run"),
            node("c", "code", text: "make_install", children: ["ct"]),
            textNode("ct", "make_install"),
            textNode("t2", "first"),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(row, options)
            #expect(lines(out) == ["| sep | defaults to True |"], "\(out)")
            out = serializeFullMarkdown(item, options)
            #expect(lines(out).first == "- Run make_install first", "\(out)")
            #expect(count("make_install", in: out) == 1, "\(out)")
        }
    }

    /// `<a>Read <b>more</b> here</a>`: the link's name holds the words of the `<b>`, which the
    /// walker counts as words of the link (`aloha-words`); it prints no line of its own.
    @Test func wordsInsideAControlPrintOnce() {
        let nodes = [
            node("div", "div", text: "Read more here", children: ["a"]),
            node("a", "a", text: "Read more here", attributes: ["href": "#x"], interactive: true, children: ["b"]),
            node("b", "b", text: "more", attributes: ["aloha-words": "1"], interactive: true, highlighted: false),
        ]
        for options in readOptions {
            let out = serializeFullMarkdown(nodes, options)
            #expect(lines(out) == [#"[Read more here] {aloha-id="a" a}"#], "\(out)")
        }
        // A clickable card: what is inside it only by its cursor is its words too.
        let card = [
            node("div", "div", text: "Open bold_word card", attributes: ["onclick": "void 0"], interactive: true, children: ["b"]),
            node("b", "b", text: "bold_word", attributes: ["aloha-words": "1"], interactive: true, highlighted: false),
        ]
        for options in readOptions {
            let out = serializeFullMarkdown(card, options)
            #expect(lines(out) == [#"[Open bold_word card] {aloha-id="div" div}"#], "\(out)")
        }
        // A control the page names (`aria-label`) is not labelled by the words inside it: they keep
        // their line, even when the name says them, or says them inside a longer word.
        let named = [
            node("div", "div", text: "Notifications Docs", children: ["a"]),
            node("a", "a", text: "Notifications Docs", attributes: ["href": "#n", "aria-label": "Change notification settings, Docs"],
                 interactive: true, children: ["s1", "s2"]),
            node("s1", "span", text: "Notifications", attributes: ["aloha-words": "1"], interactive: true, highlighted: false),
            node("s2", "span", text: "Docs", attributes: ["aloha-words": "1"], interactive: true, highlighted: false),
        ]
        for options in readOptions {
            let out = serializeFullMarkdown(named, options)
            #expect(count("Notifications", in: out) == 1 && count("Docs", in: out) == 2, "\(out)")
        }
    }

    /// Inline code that holds a link (`<code><a>Option</a>&lt;ref_type&gt;</code>`): the item's line
    /// holds the code's own words, which print no line of their own below it; the link prints as
    /// itself. An `<abbr>` inside a link is words of the link's name with its expansion after it,
    /// as its line of its own reads: the name holds them, and that line is not printed.
    @Test func codeHoldingALinkAndAnAbbrInALinkPrintOnce() {
        let item = [
            node("ul", "ul", text: "<ref_type>", children: ["li"]),
            node("li", "li", text: "<ref_type>", children: ["c"]),
            node("c", "code", text: "<ref_type>", children: ["oa", "ct"]),
            link("oa", "Option"),
            textNode("ct", "<ref_type>"),
        ]
        let abbr = [
            node("div", "div", text: "Template: Series view_mark (View this template)", children: ["a"]),
            node("a", "a", text: "Template: Series view_mark (View this template)",
                 attributes: ["href": "#t", "title": "Template: Series"], interactive: true, children: ["ab"]),
            node("ab", "abbr", text: "view_mark", comprehensive: "View this template view_mark",
                 attributes: ["title": "View this template", "aloha-words": "1"], interactive: true, highlighted: false, children: ["at"]),
            textNode("at", "view_mark"),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(item, options)
            #expect(lines(out) == ["- <ref_type>", #"  [Option] {aloha-id="oa" a}"#], "\(out)")
            out = serializeFullMarkdown(abbr, options)
            #expect(lines(out) == [#"[Template: Series view_mark (View this template)] {aloha-id="a" a}"#], "\(out)")
        }
    }

    /// A promoted wrapper in inline code beside nothing but a note that opens the paragraph, or
    /// beside the paragraph's own text: every read printed it as itself, with its id, and the
    /// paragraph's line is it, once -- not the paragraph's whole text above it again.
    @Test func aPromotedTokenInInlineCodeAloneKeepsItsId() {
        let note = [
            node("p", "p", text: "Changed in version 3.8: ast.PyCF_ALLOW_TOP_LEVEL_AWAIT", children: ["s", "c"]),
            node("s", "span", text: "Changed in version 3.8:", interactive: true),
            node("c", "code", text: "ast.PyCF_ALLOW_TOP_LEVEL_AWAIT", children: ["w"]),
            node("w", "span", text: "ast.PyCF_ALLOW_TOP_LEVEL_AWAIT", interactive: true),
        ]
        let own = [
            node("p", "p", text: "Use long_promoted_token_x", children: ["t", "c"]),
            textNode("t", "Use", own: true),
            node("c", "code", text: "long_promoted_token_x", children: ["w"]),
            node("w", "span", text: "long_promoted_token_x", interactive: true),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(note, options)
            #expect(count("ast.PyCF_ALLOW_TOP_LEVEL_AWAIT", in: out) == 1 && count("3.8:", in: out) == 1, "\(out)")
            #expect(out.contains(#"[ast.PyCF_ALLOW_TOP_LEVEL_AWAIT] {aloha-id="w" span}"#), "\(out)")
            out = serializeFullMarkdown(own, options)
            #expect(lines(out) == [#"Use [long_promoted_token_x] {aloha-id="w" span}"#], "\(out)")
        }
    }

    /// An item that is one paragraph reads as the paragraph's line after its bullet: the
    /// paragraph's own text and its link once, the link with its id.
    @Test func anItemThatIsOneParagraphIsItsLine() {
        let nodes = [
            node("ul", "ul", text: "Paraword pi link", children: ["li"]),
            node("li", "li", text: "Paraword", children: ["p"]),
            node("p", "p", text: "Paraword", children: ["t", "a"]),
            textNode("t", "Paraword", own: true),
            link("a", "pi link"),
        ]
        for options in readOptions {
            let out = serializeFullMarkdown(nodes, options)
            #expect(lines(out) == [#"- Paraword [pi link] {aloha-id="a" a}"#], "\(out)")
        }
    }

    /// A text wrapper the walker promoted inside a cell's inline code is words of the cell
    /// (`aloha-words`): the row says them, and the wrapper prints no line of its own.
    @Test func aPromotedTokenInACellsCodeIsTheRowsWords() {
        let nodes = [
            node("table", "table", text: "Pass cell_token_name_here", children: ["tr"]),
            node("tr", "tr", text: "Pass cell_token_name_here", children: ["d"]),
            node("d", "td", text: "Pass cell_token_name_here", children: ["c"]),
            node("c", "code", text: "cell_token_name_here", children: ["w"]),
            node("w", "span", text: "cell_token_name_here", attributes: ["aloha-words": "1"], interactive: true),
        ]
        for options in readOptions {
            let out = serializeFullMarkdown(nodes, options)
            #expect(lines(out) == ["| Pass cell_token_name_here |"], "\(out)")
        }
    }

    /// A line cut short ("content truncated") no longer shows every word under it: the inner
    /// words it would take print on their lines, as before, and none is lost from the read.
    @Test func aCutLineTakesNoWords() {
        let filler = Array(repeating: "filler", count: 40).joined(separator: " ")
        let label = "tok_x start \(filler) tok_x \(filler) end"
        let nodes = [
            node("div", "div", text: label, children: ["a"]),
            node("a", "a", text: label, attributes: ["href": "#x"], interactive: true, children: ["c1", "t", "c2", "e"]),
            node("c1", "code", text: "tok_x", attributes: ["aloha-words": "1"], interactive: true, highlighted: false, children: ["c1t"]),
            textNode("c1t", "tok_x"),
            textNode("t", "start \(filler)"),
            node("c2", "code", text: "tok_x", attributes: ["aloha-words": "1"], interactive: true, highlighted: false, children: ["c2t"]),
            textNode("c2t", "tok_x"),
            textNode("e", "\(filler) end"),
        ]
        for options in readOptions {
            let out = serializeFullMarkdown(nodes, options)
            #expect(out.contains("[content truncated"), "\(out)")
            #expect(count("tok_x", in: out) >= 2, "\(out)")
        }
    }

    /// A token of inline code long enough for the walker to promote prints in its sentence: the
    /// walk never reaches it, its code taken by the sentence's line.
    @Test func aPromotedTokenInInlineCodeStaysInItsSentence() {
        let nodes = [
            node("p", "p", text: "Doing Derived = NewType('Derived', Original) will make it.", children: ["t1", "c", "t2"]),
            textNode("t1", "Doing"),
            node("c", "code", text: "Derived = NewType('Derived', Original)", children: ["s1", "s2", "s3", "s4"]),
            node("s1", "span", text: "Derived", children: ["s1t"]),
            textNode("s1t", "Derived"),
            node("s2", "span", text: "="),
            node("s3", "span", text: "NewType('Derived',", interactive: true),
            node("s4", "span", text: "Original)", children: ["s4t"]),
            textNode("s4t", "Original)"),
            textNode("t2", "will make it."),
        ]
        for options in readOptions {
            let out = serializeFullMarkdown(nodes, options)
            #expect(lines(out) == ["Doing Derived = NewType('Derived', Original) will make it."], "\(out)")
        }
        // A control there keeps its id.
        var withControl = nodes
        withControl[6] = node("s3", "span", text: "NewType('Derived',", attributes: ["role": "button", "tabindex": "0"], interactive: true)
        let out = serializeFullMarkdown(withControl, DomSerializeOptions())
        #expect(lines(out) == [#"Doing Derived = [NewType('Derived',] {aloha-id="s3" span} Original) will make it."#], "\(out)")
    }

    /// An item that is one paragraph holding a control the paragraph's own line leaves to the walk
    /// (`<span role="button">`) reads as one line, the control in its place with its id: the walk
    /// never reaches what is under a paragraph the item's line takes. A control there holding an
    /// element the walk prints (a label around its box) keeps the item as it read before, the box
    /// with its line and its id.
    @Test func anItemsParagraphKeepsItsControls() {
        let nodes = [
            node("ul", "ul", text: "Run then go", children: ["li"]),
            node("li", "li", text: "Run then go", children: ["p"]),
            node("p", "p", text: "Run then go", children: ["t1", "b", "t2"]),
            textNode("t1", "Run"),
            node("b", "span", text: "btn_r", attributes: ["role": "button", "tabindex": "0"], interactive: true),
            textNode("t2", "then go"),
        ]
        let boxed = [
            node("ul", "ul", text: "Wrapped chk_label", children: ["li"]),
            node("li", "li", text: "Wrapped chk_label", children: ["p"]),
            node("p", "p", text: "Wrapped", children: ["t", "l"]),
            textNode("t", "Wrapped", own: true),
            node("l", "label", text: "chk_label", interactive: true, children: ["box"]),
            node("box", "input", text: "", attributes: ["type": "text", "aria-label": "chk_label"], interactive: true),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(nodes, options)
            #expect(lines(out) == [#"- Run [btn_r] {aloha-id="b" span} then go"#], "\(out)")
            out = serializeFullMarkdown(boxed, options)
            #expect(lines(out).contains(#"  input("chk_label") {aloha-id="box" input}"#) && count("Wrapped", in: out) == 1, "\(out)")
        }
    }

    /// A cell's paragraph beside a link or inline code: the row says the paragraph's words, and
    /// the paragraph's line below it prints its link alone, with its id -- or nothing.
    @Test func aCellsParagraphPrintsItsWordsInTheRow() {
        let nodes = [
            node("table", "table", text: "cellp_word v1 Second sc_code", children: ["tr1", "tr2"]),
            node("tr1", "tr", text: "cellp_word v1", children: ["d1", "d2"]),
            node("d1", "td", text: "cellp_word", children: ["p1"]),
            node("p1", "p", text: "cellp_word", children: ["t1", "a"]),
            textNode("t1", "cellp_word", own: true),
            link("a", "cl9"),
            node("d2", "td", text: "v1"),
            node("tr2", "tr", text: "Second sc_code", children: ["d3"]),
            node("d3", "td", text: "Second sc_code", children: ["box"]),
            node("box", "div", text: "Second sc_code", children: ["p2"]),
            node("p2", "p", text: "Second sc_code", children: ["t2", "c"]),
            textNode("t2", "Second", own: true),
            node("c", "code", text: "sc_code", children: ["ct"]),
            textNode("ct", "sc_code"),
        ]
        for options in readOptions {
            let out = serializeFullMarkdown(nodes, options)
            #expect(lines(out) == ["| cellp_word | v1 |", #"[cl9] {aloha-id="a" a}"#, "| Second sc_code |"], "\(out)")
        }
    }

    /// A cell's paragraph of several texts and inline code goes whole when the row says all of
    /// it, and stays whole when the row does not: it lost its code to the row and printed the
    /// texts around the holes, "Included in the method, defaults to". Beside a link, which prints
    /// apart, such texts stay too: the row says them around the link's place.
    @Test func aCellsParagraphOfTextsAndCodeGoesOrStaysWhole() {
        let said = "Included in the init_code method, defaults to true_code."
        func table(_ row: String) -> [DomNode] {
            [
                node("table", "table", text: "fld_name " + row, children: ["tr"]),
                node("tr", "tr", text: "fld_name " + row, children: ["d1", "d2"]),
                node("d1", "td", text: "fld_name", children: ["p1"]),
                node("p1", "p", text: "fld_name", children: ["c1"]),
                node("c1", "code", text: "fld_name", children: ["c1t"]),
                textNode("c1t", "fld_name"),
                node("d2", "td", text: row, children: ["p2"]),
                node("p2", "p", text: said, children: ["t1", "c2", "t2", "c3", "t3"]),
                textNode("t1", "Included in the "),
                node("c2", "code", text: "init_code", children: ["c2t"]),
                textNode("c2t", "init_code"),
                textNode("t2", " method, defaults to "),
                node("c3", "code", text: "true_code", children: ["c3t"]),
                textNode("c3t", "true_code"),
                textNode("t3", "."),
            ]
        }
        for options in readOptions {
            var out = serializeFullMarkdown(table(said), options)
            #expect(lines(out) == ["| fld_name | \(said) |"], "\(out)")
            // The row lacks the paragraph's last words: the paragraph prints all of its line.
            out = serializeFullMarkdown(table("Included in the init_code method,"), options)
            #expect(out.contains("Included in the init_code method, defaults to true_code"), "\(out)")
            // A `<div>` around a paragraph: the paragraph goes, and so do the div's own text and
            // its inline code, which the row says: the walk printed the text again below it.
            let box = [
                node("table", "table", text: "Box text box_code para_word p_code", children: ["tr"]),
                node("tr", "tr", text: "Box text box_code para_word p_code", children: ["d"]),
                node("d", "td", text: "Box text box_code para_word p_code", children: ["div"]),
                node("div", "div", text: "Box text box_code para_word p_code", children: ["bt", "bc", "bp"]),
                textNode("bt", "Box text "),
                node("bc", "code", text: "box_code", children: ["bct"]),
                textNode("bct", "box_code"),
                node("bp", "p", text: "para_word p_code", children: ["bpt", "bpc"]),
                textNode("bpt", "para_word "),
                node("bpc", "code", text: "p_code", children: ["bpct"]),
                textNode("bpct", "p_code"),
            ]
            out = serializeFullMarkdown(box, options)
            #expect(lines(out) == ["| Box text box_code para_word p_code |"], "\(out)")
            let linked = [
                node("table", "table", text: "Undecided (see Aliases_link for more information)", children: ["tr"]),
                node("tr", "tr", text: "Undecided (see Aliases_link for more information)", children: ["d"]),
                node("d", "td", text: "Undecided (see Aliases_link for more information)", children: ["p"]),
                node("p", "p", text: "Undecided (see Aliases_link for more information)", children: ["lt1", "la", "lt2"]),
                textNode("lt1", "Undecided (see "),
                link("la", "Aliases_link"),
                textNode("lt2", " for more information)"),
            ]
            out = serializeFullMarkdown(linked, options)
            #expect(out.contains(#"Undecided (see [Aliases_link] {aloha-id="la" a} for more information)"#), "\(out)")
        }
    }

    /// A clickable card whose paragraph holds inline code: the duplicate check compares each text
    /// as every read had it (`aloha-plain`), so the card is no copy of the lines under it and
    /// keeps its line and its id. Without that text it would be one, and its line would go.
    @Test func aCardWhoseParagraphHoldsCodeKeepsItsLine() {
        let card = [
            node("div", "div", text: "Card_title card body card_code card_more", attributes: ["onclick": "void 0"],
                 interactive: true, children: ["h", "p", "a"]),
            node("h", "h3", text: "Card_title", interactive: true, highlighted: false),
            node("p", "p", text: "card body card_code", attributes: ["aloha-plain": "card body"], interactive: true,
                 highlighted: false, children: ["c"]),
            node("c", "code", text: "card_code", attributes: ["aloha-words": "1", "aloha-plain": ""], interactive: true,
                 highlighted: false),
            link("a", "card_more"),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(card, options)
            #expect(lines(out).first == #"[Card_title card body card_code card_more] {aloha-id="div" div}"#, "\(out)")
            var unmarked = card
            unmarked[2].element.attributes = [:]
            unmarked[3].element.attributes = ["aloha-words": "1"]
            out = serializeFullMarkdown(unmarked, options)
            #expect(!out.contains("{aloha-id=\"div\" div}"), "\(out)")
        }
    }

    /// A label inline code made longer is cut where it was cut without the code (`aloha-plain`): one
    /// that printed whole prints whole; one past the cap hides as much as it did.
    @Test func aLabelLongerByItsCodeIsCutWhereItWas() {
        let plain = Array(repeating: "word", count: 40).joined(separator: " ")
        let code = Array(repeating: "tok_code", count: 5).joined(separator: " ")
        let whole = [
            node("ul", "ul", text: plain, children: ["li"]),
            node("li", "li", text: plain + " " + code, attributes: ["aloha-plain": plain], interactive: true),
        ]
        let long = plain + " " + plain
        let cut = [
            node("ul", "ul", text: long, children: ["li"]),
            node("li", "li", text: long + " " + code, attributes: ["aloha-plain": long], interactive: true),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(whole, options)
            #expect(!out.contains("content truncated") && count("tok_code", in: out) == 5, "\(out)")
            out = serializeFullMarkdown(cut, options)
            #expect(out.contains("[content truncated, \(long.count - interactiveLabelCap) chars hidden]"), "\(out)")
        }
    }

    /// A term's own text before a wrapper the walk prints, the rest of its line after it: the own
    /// text prints above the wrapper and the rest below it, in the page's order. A description
    /// beside a link the page shows only on hover is one sentence.
    @Test func ownTextBeforeAWrapperAndBesideAHiddenPilcrowKeepsThePagesOrder() {
        let term = [
            node("dl", "dl", text: "Entry:", children: ["dt"]),
            node("dt", "dt", text: "Entry:", children: ["t", "w", "a"]),
            textNode("t", "Entry:", own: true),
            node("w", "span", text: "START-DT alpha bravo END-DT", interactive: true),
            link("a", "\u{00B6}"),
        ]
        let description = [
            node("dl", "dl", text: "see Section 17", children: ["dd"]),
            node("dd", "dd", text: "see", children: ["t", "a", "mark"]),
            textNode("t", "see", own: true),
            link("a", "Section 17"),
            node("mark", "a", text: "\u{00B6}", attributes: ["href": "#p1", "class": "pilcrow"], visible: false),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(term, options)
            #expect(lines(out) == ["Entry:", #"[START-DT alpha bravo END-DT] {aloha-id="w" span}"#, #"[\#u{00B6}] {aloha-id="a" a}"#], "\(out)")
            out = serializeFullMarkdown(description, options)
            #expect(lines(out) == [#"see [Section 17] {aloha-id="a" a}"#], "\(out)")
        }
    }

    /// A label whose field's name says its words (`aloha-field` "named") takes its inline code,
    /// which prints no line of its own. A label around a list box the page gave no name
    /// ("select") prints its words above the box, its code in them, once.
    @Test func aLabelsWordsPrintOnce() {
        let named = [
            node("l", "label", text: "Name lbl_code", attributes: ["aloha-field": "named"], children: ["i", "c"]),
            node("i", "input", text: "", attributes: ["type": "text", "aria-label": "Name lbl_code"], interactive: true),
            node("c", "code", text: "lbl_code", children: ["ct"]),
            textNode("ct", "lbl_code"),
        ]
        var label = node("l", "label", text: "Prefix pre_code", attributes: ["aloha-field": "select"], children: ["c", "s"])
        label.element.childText = "Prefix"
        let select = [
            label,
            node("c", "code", text: "pre_code", children: ["ct"]),
            textNode("ct", "pre_code"),
            node("s", "select", text: "s1", interactive: true),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(named, options)
            #expect(lines(out) == [#"input("Name lbl_code") {aloha-id="i" input}"#], "\(out)")
            out = serializeFullMarkdown(select, options)
            #expect(lines(out) == ["Prefix pre_code", #"select {aloha-id="s" select}"#], "\(out)")
        }
    }

    /// An item holding a code block whose opening paragraph is its own text beside an anchor the
    /// page shows only on hover: that text is the item's line, once.
    @Test func anItemsOpeningParagraphWithItsOwnText() {
        let list = node("ul", "ul", children: ["li"])
        let item = node("li", "li", text: "The opening bytes of the file:", children: ["para", "box"])
        let para = node("para", "p", text: "The opening bytes of the file:", children: ["t", "mark"])
        let own = textNode("t", "The opening bytes of the file:", own: true)
        let mark = node("mark", "a", text: "¶", attributes: ["href": "#p1"], visible: false)
        let box = node("box", "div", children: ["pre"])
        let pre = DomNode(
            id: "pre", element: DomElement(tagName: "pre", textContent: "range=0-99"),
            content: DomContent(comprehensiveText: "range=0-99", preformatted: [.text("range=0-99\n")]),
            interactivity: DomInteractivity(isInteractive: false, isHighlighted: false, isTopElement: true),
            positioning: DomPositioning(distanceToViewportBorder: 0, isInViewport: true, isVisible: true),
            children: [])
        let out = serializeFullMarkdown([list, item, para, own, mark, box, pre], DomSerializeOptions(codeBlocks: true))
        #expect(lines(out) == ["- The opening bytes of the file:", "```", "range=0-99", "```"], "\(out)")
    }

    /// A label whose field's name is cut short ("content truncated") says words the field's line
    /// hides: the label prints its own words, as every read did, and the hidden ones are not lost.
    @Test func aLabelWhoseFieldsNameIsCutPrintsItsOwnWords() {
        let filler = Array(repeating: "filler", count: 30).joined(separator: " ")
        let words = "Tell us about your_project, \(filler) middle_word \(filler) tail_word"
        let nodes = [
            node("l", "label", text: words, attributes: ["aloha-field": "named"], children: ["t1", "c", "t2", "ta"]),
            textNode("t1", "Tell us about"),
            node("c", "code", text: "your_project", children: ["ct"]),
            textNode("ct", "your_project"),
            textNode("t2", ", \(filler) middle_word \(filler) tail_word"),
            node("ta", "textarea", text: "", attributes: ["aria-label": words], interactive: true),
        ]
        for options in readOptions {
            let out = serializeFullMarkdown(nodes, options)
            #expect(out.contains("[content truncated"), "\(out)")
            #expect(count("middle_word", in: out) == 1, "\(out)")
            for word in ["Tell", "your_project", "tail_word"] {
                #expect(count(word, in: out) >= 1, "\(word)\n\(out)")
            }
        }
    }

    /// A sentence in a cell or an item -- a `<div>` of text and inline code -- prints in the row's
    /// or the item's line, once: the line holds its words, and its own line below said them
    /// again, the code too. So does a text wrapper the walker promoted there, or one under a
    /// promoted item, whose text the code made longer (`aloha-plain`).
    @Test func aSentenceInACellOrAnItemPrintsItsCodeOnce() {
        func sentence(_ id: String, _ first: String, _ code: String, _ last: String) -> [DomNode] {
            [
                node(id, "div", text: "\(first) \(code) \(last)", attributes: ["aloha-plain": "\(first) \(last)"],
                     children: ["\(id)t1", "\(id)c", "\(id)t2"]),
                textNode("\(id)t1", "\(first) "),
                node("\(id)c", "code", text: code, children: ["\(id)ct"]),
                textNode("\(id)ct", code),
                textNode("\(id)t2", " \(last)"),
            ]
        }
        let cell = [
            node("table", "table", text: "Use_w tdiv_code here_w xcell", children: ["tr"]),
            node("tr", "tr", text: "Use_w tdiv_code here_w xcell", children: ["d1", "d2"]),
            node("d1", "td", text: "Use_w tdiv_code here_w", attributes: ["aloha-plain": "Use_w here_w"], children: ["div"]),
            node("d2", "td", text: "xcell"),
        ] + sentence("div", "Use_w", "tdiv_code", "here_w")
        let item = [
            node("ul", "ul", text: "Start_w lidiv_code tail_w", children: ["li"]),
            node("li", "li", text: "Start_w lidiv_code tail_w", attributes: ["aloha-plain": "Start_w tail_w"], children: ["div"]),
        ] + sentence("div", "Start_w", "lidiv_code", "tail_w")
        let promoted = [
            node("table", "table", text: "Span_w3 tspan_code words_w3 y3", children: ["tr"]),
            node("tr", "tr", text: "Span_w3 tspan_code words_w3 y3", children: ["d1", "d2"]),
            node("d1", "td", text: "Span_w3 tspan_code words_w3", attributes: ["aloha-plain": "Span_w3 words_w3"], children: ["s"]),
            node("s", "span", text: "Span_w3 tspan_code words_w3", attributes: ["aloha-plain": "Span_w3 words_w3"], interactive: true),
            node("d2", "td", text: "y3"),
        ]
        let promotedItem = [
            node("ul", "ul", text: "Item_w4 lispan_code words_w4 more_w4", children: ["li"]),
            node("li", "li", text: "Item_w4 lispan_code words_w4 more_w4", attributes: ["aloha-plain": "Item_w4 words_w4 more_w4"],
                 interactive: true, children: ["s"]),
            node("s", "span", text: "Item_w4 lispan_code words_w4", attributes: ["aloha-plain": "Item_w4 words_w4"],
                 interactive: true, highlighted: false),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(cell, options)
            #expect(lines(out) == ["| Use_w tdiv_code here_w | xcell |"], "\(out)")
            out = serializeFullMarkdown(item, options)
            #expect(lines(out) == ["- Start_w lidiv_code tail_w"], "\(out)")
            out = serializeFullMarkdown(promoted, options)
            #expect(lines(out) == ["| Span_w3 tspan_code words_w3 | y3 |"], "\(out)")
            out = serializeFullMarkdown(promotedItem, options)
            for word in ["Item_w4", "lispan_code", "words_w4", "more_w4"] {
                #expect(count(word, in: out) == 1, "\(word)\n\(out)")
            }
            #expect(out.contains(#"{aloha-id="li" li}"#), "\(out)")
        }
    }

    /// A label around a list box or a button, neither of whose lines says the label's words: its
    /// own text, which the walker keeps (`aloha-own-text`), prints once, in the page's order --
    /// after the box when it follows the box, and not again below an item's or a row's line that
    /// says it already. Around a button its words print above it, its code in them.
    @Test func aLabelBesideItsBoxOrButtonPrintsItsWordsOnceInOrder() {
        let after = [
            node("l", "label", text: "Suffix_w sfx_code", attributes: ["aloha-field": "select"], children: ["s", "t", "c"]),
            node("s", "select", text: "o1", interactive: true),
            textNode("t", "Suffix_w", own: true),
            node("c", "code", text: "sfx_code", children: ["ct"]),
            textNode("ct", "sfx_code"),
        ]
        let item = [
            node("ul", "ul", text: "Theme_w |", children: ["li"]),
            node("li", "li", text: "Theme_w |", children: ["l"]),
            node("l", "label", text: "Theme_w", attributes: ["aloha-field": "select"], children: ["t", "s"]),
            textNode("t", "Theme_w", own: true),
            node("s", "select", text: "t1", interactive: true),
        ]
        let cell = [
            node("table", "table", text: "Cell_w cl_code", children: ["tr"]),
            node("tr", "tr", text: "Cell_w cl_code", children: ["d"]),
            node("d", "td", text: "Cell_w cl_code", attributes: ["aloha-plain": "Cell_w"], children: ["l"]),
            node("l", "label", text: "Cell_w cl_code", attributes: ["aloha-field": "select", "aloha-plain": "Cell_w"],
                 children: ["t", "c", "s"]),
            textNode("t", "Cell_w", own: true),
            node("c", "code", text: "cl_code", children: ["ct"]),
            textNode("ct", "cl_code"),
            node("s", "select", text: "t2", interactive: true),
        ]
        let button = [
            node("l", "label", text: "Upload_w filec", attributes: ["aloha-field": "button"], children: ["t", "c", "b"]),
            textNode("t", "Upload_w", own: true),
            node("c", "code", text: "filec", children: ["ct"]),
            textNode("ct", "filec"),
            node("b", "button", text: "Browse_b", interactive: true),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(after, options)
            #expect(lines(out) == [#"select {aloha-id="s" select}"#, "Suffix_w sfx_code"], "\(out)")
            out = serializeFullMarkdown(item, options)
            #expect(lines(out).first == "- Theme_w |" && count("Theme_w", in: out) == 1, "\(out)")
            #expect(out.contains(#"select {aloha-id="s" select}"#), "\(out)")
            out = serializeFullMarkdown(cell, options)
            #expect(lines(out).first == "| Cell_w cl_code |" && count("Cell_w", in: out) == 1 && count("cl_code", in: out) == 1, "\(out)")
            #expect(out.contains(#"select {aloha-id="s" select}"#), "\(out)")
            out = serializeFullMarkdown(button, options)
            #expect(lines(out) == ["Upload_w filec", #"[Browse_b] {aloha-id="b" button}"#], "\(out)")
        }
    }

    /// A cell's paragraph of one own text and inline code beside a link: the row says its words,
    /// and its line below prints the link alone, with its id -- the code's text is no text of the
    /// paragraph's own. A sentence of several texts around a link prints whole below the row, the
    /// link in place and the code in it: the row reads as every read had it, its code left to
    /// that line, which said it again.
    @Test func aCellsSentenceBesideALinkPrintsItsCodeOnce() {
        let own = [
            node("table", "table", text: "Own_w own_code", children: ["tr"]),
            node("tr", "tr", text: "Own_w own_code", children: ["d"]),
            node("d", "td", text: "Own_w own_code", attributes: ["aloha-plain": "Own_w"], children: ["p"]),
            node("p", "p", text: "Own_w own_code", attributes: ["aloha-plain": "Own_w"], children: ["t", "c", "a"]),
            textNode("t", "Own_w", own: true),
            node("c", "code", text: "own_code", children: ["ct"]),
            textNode("ct", "own_code"),
            link("a", "own_link"),
        ]
        let several = [
            node("table", "table", text: "Use_w g1_code or here_w", children: ["tr"]),
            node("tr", "tr", text: "Use_w g1_code or here_w", children: ["d"]),
            node("d", "td", text: "Use_w g1_code or here_w", attributes: ["aloha-plain": "Use_w or here_w"], children: ["p"]),
            node("p", "p", text: "Use_w g1_code or here_w", attributes: ["aloha-plain": "Use_w or here_w"],
                 children: ["t1", "c", "t2", "a", "t3"]),
            textNode("t1", "Use_w "),
            node("c", "code", text: "g1_code", children: ["ct"]),
            textNode("ct", "g1_code"),
            textNode("t2", " or "),
            link("a", "g1_link"),
            textNode("t3", " here_w"),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(own, options)
            #expect(lines(out) == ["| Own_w own_code |", #"[own_link] {aloha-id="a" a}"#], "\(out)")
            out = serializeFullMarkdown(several, options)
            #expect(lines(out) == ["| Use_w or here_w |", #"Use_w g1_code or [g1_link] {aloha-id="a" a} here_w"#], "\(out)")
        }
    }

    /// A sentence in a cell whose punctuation the walker kept as an element of its own
    /// (Wikipedia's infobox: `<td>10 November<span><span>;</span><span> </span>43 days ago</span>
    /// </td>`): the row's line says it whole, and the punctuation prints no line of its own.
    @Test func aCellsSentencePrintsNoPunctuationAlone() {
        let nodes = [
            node("table", "table", text: "Preview_w Release_w / 10 November ; 43 days_w ago", children: ["tr"]),
            node("tr", "tr", text: "Preview_w Release_w / 10 November ; 43 days_w ago", children: ["h", "d"]),
            node("h", "th", text: "Preview_w"),
            node("d", "td", text: "Release_w / 10 November ; 43 days_w ago", children: ["s"]),
            node("s", "span", text: "; 43 days_w ago", children: ["semi", "gap", "t"]),
            node("semi", "span", text: ";"),
            node("gap", "span", text: " "),
            textNode("t", "43 days_w ago"),
        ]
        for options in readOptions {
            let out = serializeFullMarkdown(nodes, options)
            #expect(lines(out).contains("| Preview_w | Release_w / 10 November ; 43 days_w ago |"), "\(out)")
            #expect(!lines(out).contains { $0.trimmingCharacters(in: .whitespaces) == ";" }, "\(out)")
            #expect(count("days_w", in: out) == 1, "\(out)")
        }
    }

    /// Inline code or a text wrapper the walker promoted, one `<div>` down in a cell or an item,
    /// prints once: the row's or the item's line says it, and it prints no line of its own below.
    @Test func codeOneBlockDownInACellOrAnItemPrintsOnce() {
        let wrapper = [
            node("table", "table", text: "Inner_w5 dspan_code words_w5 z5", children: ["tr"]),
            node("tr", "tr", text: "Inner_w5 dspan_code words_w5 z5", children: ["d1", "d2"]),
            node("d1", "td", text: "Inner_w5 dspan_code words_w5", attributes: ["aloha-plain": "Inner_w5 words_w5"], children: ["div"]),
            node("div", "div", text: "Inner_w5 dspan_code words_w5", attributes: ["aloha-plain": "Inner_w5 words_w5"], children: ["s"]),
            node("s", "span", text: "Inner_w5 dspan_code words_w5", attributes: ["aloha-plain": "Inner_w5 words_w5"], interactive: true),
            node("d2", "td", text: "z5"),
        ]
        let code = [
            node("ul", "ul", text: "Bold_w6 bdiv_code", children: ["li"]),
            node("li", "li", text: "Bold_w6 bdiv_code", attributes: ["aloha-plain": "Bold_w6"], children: ["div"]),
            node("div", "div", text: "Bold_w6 bdiv_code", attributes: ["aloha-plain": "Bold_w6"], children: ["b", "c"]),
            node("b", "b", text: "Bold_w6", children: ["bt"]),
            textNode("bt", "Bold_w6"),
            node("c", "code", text: "bdiv_code", children: ["ct"]),
            textNode("ct", "bdiv_code"),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(wrapper, options)
            #expect(lines(out) == ["| Inner_w5 dspan_code words_w5 | z5 |"], "\(out)")
            out = serializeFullMarkdown(code, options)
            #expect(lines(out).first == "- Bold_w6 bdiv_code" && count("bdiv_code", in: out) == 1, "\(out)")
        }
    }

    /// A control in an item or a heading whose line says its words -- a `<div role="button">`, a
    /// `<span onclick>` -- keeps its line and its id: its text as every read had it, before inline
    /// code and its inner words joined it, said other words than the line, and it printed. It
    /// prints that text still, so its code, which the line says, prints once. A control whose
    /// words the line said before as now goes, as it went.
    @Test func aControlInALineThatSaysItsWordsKeepsItsId() {
        let role = [
            node("ul", "ul", text: "Role_w7 code_w7 btn_w7", children: ["li"]),
            node("li", "li", text: "Role_w7 code_w7 btn_w7", interactive: true, children: ["div"]),
            node("div", "div", text: "Role_w7 code_w7 btn_w7",
                 attributes: ["role": "button", "tabindex": "0", "aloha-plain": "Role_w7 btn_w7"], interactive: true),
        ]
        let click = [
            node("h", "h3", text: "Click_w8 code_w8 span_w8", interactive: true, children: ["s"]),
            node("s", "span", text: "Click_w8 code_w8 span_w8", attributes: ["onclick": "void 0", "aloha-plain": "Click_w8 span_w8"],
                 interactive: true, children: ["c"]),
            node("c", "code", text: "code_w8", attributes: ["aloha-words": "1", "aloha-plain": ""], interactive: true, highlighted: false),
        ]
        let same = [
            node("ul", "ul", text: "Same_w9 card_w9", children: ["li"]),
            node("li", "li", text: "Same_w9 card_w9", interactive: true, children: ["div"]),
            node("div", "div", text: "Same_w9 card_w9", attributes: ["role": "button", "tabindex": "0"], interactive: true),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(role, options)
            #expect(lines(out).contains { $0.hasSuffix(#"[Role_w7 btn_w7] {aloha-id="div" div}"#) }, "\(out)")
            #expect(count("code_w7", in: out) == 1, "\(out)")
            out = serializeFullMarkdown(click, options)
            #expect(lines(out).contains { $0.hasSuffix(#"[Click_w8 span_w8] {aloha-id="s" span}"#) }, "\(out)")
            #expect(count("code_w8", in: out) <= 2 && count("Click_w8", in: out) == 2, "\(out)")
            out = serializeFullMarkdown(same, options)
            #expect(count("Same_w9", in: out) == 1 && !out.contains(#"{aloha-id="div" div}"#), "\(out)")
        }
    }

    /// A label the walker says its field names (`named`) whose field prints no line -- a button the
    /// page disabled -- reads as every read had it: its inline code prints, which no line says
    /// otherwise. Around a button that prints, the button's line says the label's words once.
    @Test func aLabelWhoseFieldPrintsNoLineKeepsItsCode() {
        let disabled = [
            node("l", "label", text: "Discode_w10 dis_code", attributes: ["aloha-field": "named"], children: ["c", "b"]),
            node("c", "code", text: "dis_code", children: ["ct"]),
            textNode("ct", "dis_code"),
            node("b", "button", text: "", attributes: ["disabled": ""]),
        ]
        let shown = [
            node("l", "label", text: "Shown_w10 shown_code", attributes: ["aloha-field": "named"], children: ["c", "b"]),
            node("c", "code", text: "shown_code", children: ["ct"]),
            textNode("ct", "shown_code"),
            node("b", "button", text: "", attributes: ["aria-label": "Shown_w10 shown_code"], interactive: true),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(disabled, options)
            #expect(count("dis_code", in: out) == 1, "\(out)")
            out = serializeFullMarkdown(shown, options)
            #expect(lines(out) == [#"[Shown_w10 shown_code] {aloha-id="b" button}"#], "\(out)")
        }
    }

    /// A label or a line cut short shows every word it showed before inline code, a link's inner
    /// words or an element's own text joined it, with the new words among them: an item whose code
    /// opens it, a paragraph whose link holds code, and a long own text beside a paragraph's links,
    /// every one of which every read printed with its id.
    @Test func aCutLineShowsWhatItShowedWithItsNewWords() {
        let words = (0..<240).map { String(format: "l%03d", $0) }.joined(separator: " ")
        func item(_ text: String, plain: String?) -> [DomNode] {
            [node("ul", "ul", text: text, children: ["li"]),
             node("li", "li", text: text, attributes: plain.map { ["aloha-plain": $0] } ?? [:], interactive: true)]
        }
        func paragraph(_ name: String, plain: String?) -> [DomNode] {
            [node("p", "p", text: "Start_w11 " + words, children: ["t1", "a", "t2"]),
             textNode("t1", "Start_w11"),
             node("a", "a", text: name, attributes: ["href": "#a"].merging(plain.map { ["aloha-plain": $0] } ?? [:]) { $1 },
                  interactive: true),
             textNode("t2", words)]
        }
        let ids = (0..<20).map { String(format: "k%02d", $0) }
        let ownText = "Own_w11 " + (0..<300).map { String(format: "o%03d", $0) }.joined(separator: " ")
        func links(own: Bool) -> [DomNode] {
            [node("p", "p", text: own ? ownText : "", children: (own ? ["t"] : []) + ids)]
                + (own ? [textNode("t", ownText, own: true)] : []) + ids.map { link($0, "link_" + $0) }
        }
        for options in readOptions {
            let itemBefore = serializeFullMarkdown(item("Start_w11 " + words, plain: nil), options)
            let itemNow = serializeFullMarkdown(item("Start_w11 ins_code_w11 " + words, plain: "Start_w11 " + words), options)
            #expect(itemBefore.contains("[content truncated, "), "\(itemBefore)")
            #expect(itemNow == itemBefore.replacingOccurrences(of: "Start_w11 ", with: "Start_w11 ins_code_w11 "), "\(itemNow)")
            let paragraphBefore = serializeFullMarkdown(paragraph("linkword", plain: nil), options)
            let paragraphNow = serializeFullMarkdown(paragraph("ins_code_w11 linkword", plain: "linkword"), options)
            #expect(paragraphBefore.contains("[content truncated, "), "\(paragraphBefore)")
            #expect(paragraphNow == paragraphBefore.replacingOccurrences(of: "[linkword]", with: "[ins_code_w11 linkword]"),
                    "\(paragraphNow)")
            let linksBefore = serializeFullMarkdown(links(own: false), options)
            let linksNow = serializeFullMarkdown(links(own: true), options)
            for id in ids {
                #expect(linksBefore.contains(#"{aloha-id="\#(id)" a}"#), "\(linksBefore)")
                #expect(linksNow.contains(#"[link_\#(id)] {aloha-id="\#(id)" a}"#), "lost \(id)\n\(linksNow)")
            }
            #expect(linksNow.hasPrefix("Own_w11 o000") && linksNow.contains("[content truncated, ") && linksNow.count <= fullContentTextCap,
                    "\(linksNow)")
        }
    }

    /// A cell or an item past the cap whose paragraph is a long text of its own beside links: every
    /// read printed that text in the cell's or the item's line, cut there, and the links on the
    /// paragraph's line below it. They read so still -- an item that is one paragraph too, whose one
    /// line cut at the cap hid what one of the two showed -- every word and every link with its id,
    /// once.
    @Test func aCutCellOrItemKeepsItsParagraphsTextAndLinksAsTheyWere() {
        let ids = (0..<25).map { String(format: "n%02d", $0) }
        func paragraph(_ own: String, ownFirst: Bool, kept: Bool, links: [String]) -> [DomNode] {
            var paragraph = node("p", "p", text: own, children: kept ? (ownFirst ? ["t"] + links : links + ["t"]) : links)
            paragraph.element.childText = own
            return [paragraph] + (kept ? [textNode("t", own, own: true)] : []) + links.map { link($0, "Name_" + $0) }
        }
        func item(_ own: String, ownFirst: Bool, kept: Bool) -> [DomNode] {
            [node("ul", "ul", text: own, children: ["li"]), node("li", "li", text: own, children: ["p"])]
                + paragraph(own, ownFirst: ownFirst, kept: kept, links: ids)
        }
        func cell(_ own: String, kept: Bool) -> [DomNode] {
            [node("table", "table", text: own + " z_w14", children: ["tr"]),
             node("tr", "tr", text: own + " z_w14", children: ["d1", "d2"]),
             node("d1", "td", text: own, children: ["p"]),
             node("d2", "td", text: "z_w14")]
                + paragraph(own, ownFirst: true, kept: kept, links: Array(ids.prefix(5)))
        }
        func items(_ own: String, kept: Bool) -> [DomNode] {
            let second = (0..<30).map { String(format: "s%03d", $0) }.joined(separator: " ")
            var other = node("p2", "p", text: second)
            other.element.childText = second
            return [node("ul", "ul", text: own + " " + second, children: ["li"]),
                    node("li", "li", text: own + " " + second, children: ["p", "p2"]), other]
                + paragraph(own, ownFirst: true, kept: kept, links: Array(ids.prefix(10)))
        }
        for (words, ownFirst) in [(120, true), (300, false), (300, true), (240, true)] {
            let own = (0..<words).map { String(format: "o%03d", $0) }.joined(separator: " ")
            for options in readOptions {
                var shapes = [(item(own, ownFirst: ownFirst, kept: false), item(own, ownFirst: ownFirst, kept: true))]
                if words == 240 { shapes += [(cell(own, kept: false), cell(own, kept: true)), (items(own, kept: false), items(own, kept: true))] }
                for (was, now) in shapes {
                    let before = serializeFullMarkdown(was, options)
                    let after = serializeFullMarkdown(now, options)
                    for id in ids where before.contains(#"{aloha-id="\#(id)" a}"#) {
                        #expect(after.contains(#"[Name_\#(id)] {aloha-id="\#(id)" a}"#), "lost \(id)\n\(after)")
                    }
                    #expect(lostWords(before, after).isEmpty, "lost \(lostWords(before, after))\n\(after)")
                    for word in own.split(separator: " ").map(String.init) {
                        #expect(count(word, in: after) <= 1, "\(word) printed \(count(word, in: after)) times\n\(after)")
                    }
                }
            }
        }
    }

    /// A link whose name now says fewer words than every read had it said -- its title, which says
    /// its words, said once; a word the page hides gone -- in a line past the cap: the line still
    /// shows every other word and every link it showed, with its id. So does an item's label.
    @Test func aCutLineShowsWhatItShowedBesideANameThatLostWords() {
        let ids = (1..<25).map { String(format: "n%02d", $0) }
        let own = (0..<300).map { String(format: "o%03d", $0) }.joined(separator: " ")
        func titled(_ name: String, before: String, kept: Bool) -> [DomNode] {
            var paragraph = node("p", "p", text: own, children: ["a"] + ids + (kept ? ["t"] : []))
            paragraph.element.childText = own
            let first = kept
                ? node("a", "a", text: name, attributes: ["href": "#a", "title": name, "aloha-plain": before], interactive: true)
                : node("a", "a", text: before, attributes: ["href": "#a", "title": name], interactive: true)
            return [paragraph, first] + ids.map { link($0, "Name_" + $0) } + (kept ? [textNode("t", own, own: true)] : [])
        }
        let words = "two " + (0..<240).map { String(format: "p%03d", $0) }.joined(separator: " ")
        func sentence(kept: Bool) -> [DomNode] {
            let first = kept
                ? node("a1", "a", text: "Foo bar baz", attributes: ["href": "#a1", "title": "Foo bar baz", "aloha-plain": "Foo bar baz Foo baz"],
                       interactive: true)
                : node("a1", "a", text: "Foo bar baz Foo baz", attributes: ["href": "#a1", "title": "Foo bar baz"], interactive: true)
            let second = kept
                ? node("a2", "a", text: "inserted_long_code_w12 x_w12", attributes: ["href": "#a2", "aloha-plain": "x_w12"], interactive: true)
                : link("a2", "x_w12")
            return [node("p", "p", text: "Start_w12 one " + words, children: ["t1", "a1", "a2", "t2"]),
                    textNode("t1", "Start_w12 one"), first, second, textNode("t2", words)]
        }
        let items = "Start_w12 " + (0..<240).map { String(format: "l%03d", $0) }.joined(separator: " ")
        func item(kept: Bool) -> [DomNode] {
            let text = kept ? items.replacingOccurrences(of: "Start_w12 ", with: "Start_w12 ins_code_w12 ") : "icon_w12 " + items
            return [node("ul", "ul", text: text, children: ["li"]),
                    node("li", "li", text: text, attributes: kept ? ["aloha-plain": "icon_w12 " + items] : [:], interactive: true)]
        }
        for options in readOptions {
            for (name, before) in [("the fetch API", "the fetch API the API"), ("the Star Trek franchise", "Star Trek the franchise")] {
                let was = serializeFullMarkdown(titled(name, before: before, kept: false), options)
                let now = serializeFullMarkdown(titled(name, before: before, kept: true), options)
                for id in ["a"] + ids {
                    #expect(was.contains(#"{aloha-id="\#(id)" a}"#), "\(was)")
                    #expect(now.contains(#"{aloha-id="\#(id)" a}"#), "lost \(id)\n\(now)")
                }
            }
            var was = serializeFullMarkdown(sentence(kept: false), options)
            var now = serializeFullMarkdown(sentence(kept: true), options)
            #expect(was.contains("[content truncated, "), "\(was)")
            #expect(lostWords(was, now).subtracting(["foo", "baz"]).isEmpty, "lost \(lostWords(was, now))\n\(now)")
            was = serializeFullMarkdown(item(kept: false), options)
            now = serializeFullMarkdown(item(kept: true), options)
            #expect(was.contains("[content truncated, "), "\(was)")
            #expect(lostWords(was, now).subtracting(["icon_w12"]).isEmpty, "lost \(lostWords(was, now))\n\(now)")
        }
    }

    /// A label the walker says its field names (`named`) and holds, whose field the walk sent no node
    /// for -- under an `aria-hidden` box -- reads as every read had it: its inline code prints. One
    /// naming its field by `for` gives its words to the field's line, as before.
    @Test func aLabelWhoseHeldFieldTheWalkLeftOutKeepsItsCode() {
        let held = [
            node("l", "label", text: "Ahs_w13 c_w13", attributes: ["aloha-field": "named", "aloha-field-inside": "1"], children: ["c"]),
            node("c", "code", text: "c_w13", children: ["ct"]),
            textNode("ct", "c_w13"),
        ]
        let byFor = [
            node("d", "div", text: "Forl_w13 f_w13", children: ["l", "i"]),
            node("l", "label", text: "Forl_w13 f_w13", attributes: ["aloha-field": "named"], children: ["c"]),
            node("c", "code", text: "f_w13", children: ["ct"]),
            textNode("ct", "f_w13"),
            node("i", "input", text: "", attributes: ["type": "text", "aria-label": "Forl_w13 f_w13"], interactive: true),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(held, options)
            #expect(count("c_w13", in: out) == 1, "\(out)")
            out = serializeFullMarkdown(byFor, options)
            #expect(lines(out) == [#"input("Forl_w13 f_w13") {aloha-id="i" input}"#], "\(out)")
        }
    }

    /// A paragraph past the cap whose one text is its own beside a control under inline formatting
    /// -- `<p>long text <b><span onclick>Act</span></b></p>`, the control first or last, or three of
    /// them in a `<strong>` -- shows every word every read showed at its cut, and each control with
    /// its id. Every read printed that text alone as the line, cut, and the controls below it.
    @Test func aLongOwnTextBesideANestedControlShowsWhatItShowed() {
        func paragraph(_ words: Int, _ controls: [String], first: Bool, kept: Bool) -> [DomNode] {
            let own = ownWords("oa", words)
            var paragraph = node("p", "p", text: own, children: kept ? (first ? ["b", "t"] : ["t", "b"]) : ["b"])
            paragraph.element.childText = own
            return [paragraph, node("b", "b", text: controls.map { "Ctl_" + $0 }.joined(separator: " "), children: controls)]
                + (kept ? [textNode("t", own, own: true)] : [])
                + controls.map { node($0, "span", text: "Ctl_" + $0, attributes: ["onclick": "void 0"], interactive: true) }
        }
        for options in readOptions {
            for (words, controls, first) in [(200, ["c1"], false), (200, ["c1"], true), (250, ["c1", "c2", "c3"], false)] {
                let was = serializeFullMarkdown(paragraph(words, controls, first: first, kept: false), options)
                let now = serializeFullMarkdown(paragraph(words, controls, first: first, kept: true), options)
                #expect(was.contains("[content truncated, "), "\(was)")
                #expect(lostWords(was, now).isEmpty, "lost \(lostWords(was, now))\n\(now)")
                for id in controls {
                    #expect(count(#"[Ctl_\#(id)] {aloha-id="\#(id)" span}"#, in: now) == 1, "\(id)\n\(now)")
                }
                for word in ownWords("oa", words).split(separator: " ").map(String.init) {
                    #expect(count(word, in: now) <= 1, "\(word) printed \(count(word, in: now)) times\n\(now)")
                }
            }
        }
    }

    /// An item that is one paragraph past the cap, with a label around a list box or a button (a
    /// label apart, whose own text the walker keeps) and links: the item's line says the label's
    /// words, as every read had it, and the paragraph's line below it, its box and its links with
    /// their ids, does not say them again.
    @Test func aCutItemsParagraphPrintsTheWordsOfALabelApartOnce() {
        let ids = (0..<20).map { String(format: "n%02d", $0) }
        let own = ownWords("oa", 120)
        func item(field: String, labelFirst: Bool, kept: Bool) -> [DomNode] {
            let words = labelFirst ? "Lab_w12 " + own : own + " Lab_w12"
            var paragraph = node("p", "p", text: words, children: (kept ? (labelFirst ? ["l", "t"] : ["t", "l"]) : ["l"]) + ids)
            paragraph.element.childText = own
            let box = field == "select"
                ? node("f", "select", text: "sel_w12", interactive: true)
                : node("f", "button", text: "Go_w12", interactive: true)
            return [node("ul", "ul", text: words, children: ["li"]), node("li", "li", text: words, children: ["p"]), paragraph,
                    node("l", "label", text: "Lab_w12", attributes: kept ? ["aloha-field": field] : [:], children: kept ? ["lt", "f"] : ["f"]),
                    box]
                + (kept ? [textNode("t", own, own: true), textNode("lt", "Lab_w12", own: true)] : [])
                + ids.map { link($0, "Name_" + $0) }
        }
        for options in readOptions {
            for (field, labelFirst) in [("select", false), ("button", false), ("select", true)] {
                let was = serializeFullMarkdown(item(field: field, labelFirst: labelFirst, kept: false), options)
                let now = serializeFullMarkdown(item(field: field, labelFirst: labelFirst, kept: true), options)
                #expect(count("Lab_w12", in: was) == 1, "\(was)")
                #expect(count("Lab_w12", in: now) == 1, "\(now)")
                #expect(lostWords(was, now).isEmpty, "lost \(lostWords(was, now))\n\(now)")
                for id in ids + ["f"] {
                    #expect(now.contains(#"{aloha-id="\#(id)" "#), "lost \(id)\n\(now)")
                }
            }
        }
    }

    /// A heading the walker promoted to a label, past the label's cap, whose own text sits between
    /// a link and a permalink or a second link: its label says that text, cut, as every read had
    /// it, and the text prints no line of its own; the links print below it, each with its id.
    @Test func aPromotedHeadingsOwnTextIsItsLabels() {
        func heading(_ tag: String, _ words: Int, kept: Bool) -> [DomNode] {
            let own = ownWords("ha", words)
            var heading = node("h", tag, text: own, interactive: true, children: kept ? ["a1", "t", "a2"] : ["a1", "a2"])
            heading.element.childText = own
            return [heading, link("a1", "Hlink_z01"), link("a2", "¶")] + (kept ? [textNode("t", own, own: true)] : [])
        }
        for options in readOptions {
            for (tag, words) in [("h3", 40), ("h2", 100), ("h3", 200)] {
                let was = serializeFullMarkdown(heading(tag, words, kept: false), options)
                let now = serializeFullMarkdown(heading(tag, words, kept: true), options)
                #expect(was.contains("[content truncated, "), "\(was)")
                #expect(now == was, "\(now)")
            }
        }
    }

    /// A cell whose paragraph or term sits under a `<blockquote>`, a `<section>` or a `<dl>`, its own
    /// text beside a link, short or past the cap: the row says that text, as every read had it, and
    /// the paragraph's line below it says the link, with its id, and not the text again.
    @Test func aCellsParagraphUnderABlockPrintsItsWordsOnce() {
        func cell(_ wrapper: String, _ own: String, kept: Bool) -> [DomNode] {
            let tag = wrapper == "dl" ? "dt" : "p"
            var paragraph = node("p", tag, text: own, children: kept ? ["t", "a"] : ["a"])
            paragraph.element.childText = own
            let around = node("w", wrapper, text: own + (wrapper == "dl" ? " dd_x10" : ""),
                              children: wrapper == "dl" ? ["p", "dd"] : ["p"])
            return [node("table", "table", text: own + " c2_x08", children: ["tr"]),
                    node("tr", "tr", text: own + " c2_x08", children: ["d1", "d2"]),
                    node("d1", "td", text: around.element.textContent, children: ["w"]),
                    node("d2", "td", text: "c2_x08"),
                    around, paragraph, link("a", "Blink_x08")]
                + (wrapper == "dl" ? [node("dd", "dd", text: "dd_x10")] : [])
                + (kept ? [textNode("t", own, own: true)] : [])
        }
        for options in readOptions {
            for wrapper in ["blockquote", "section", "dl"] {
                for own in ["Bq_x08 own_x08 words_x08", ownWords("ta", 230)] {
                    let was = serializeFullMarkdown(cell(wrapper, own, kept: false), options)
                    let now = serializeFullMarkdown(cell(wrapper, own, kept: true), options)
                    #expect(lostWords(was, now).isEmpty, "lost \(lostWords(was, now))\n\(now)")
                    #expect(now.contains(#"[Blink_x08] {aloha-id="a" a}"#), "\(now)")
                    for word in own.split(separator: " ").map(String.init) {
                        #expect(count(word, in: now) <= 1, "\(word) printed \(count(word, in: now)) times\n\(now)")
                    }
                }
            }
        }
    }

    /// A cell past the cap whose paragraph or term -- under a `<section>`, a `<blockquote>` or a
    /// `<dl>` or not, words of the cell before it or after it -- is a long text of its own beside a
    /// control under inline formatting: every read printed that text in the row, cut there, and
    /// again on the paragraph's own line, cut there, the control below it. Each word that either cut
    /// showed prints still, and the control once, with its id.
    @Test func aCutCellsParagraphOfItsOwnTextBesideANestedControlKeepsItsLine() {
        func cell(_ wrapper: String?, _ tag: String, before: String, after: String, kept: Bool) -> [DomNode] {
            let own = ownWords("pa", 260)
            var paragraph = node("p", tag, text: own, children: kept ? ["t", "b"] : ["b"])
            paragraph.element.childText = own
            let text = [before, own, wrapper == "dl" ? "dd_x14" : "", after].filter { !$0.isEmpty }.joined(separator: " ")
            var cell = node("d", "td", text: text, children: [wrapper == nil ? "p" : "w"])
            cell.element.childText = [before, after].filter { !$0.isEmpty }.joined(separator: " ")
            var nodes = [node("table", "table", text: text, children: ["tr"]), node("tr", "tr", text: text, children: ["d"]), cell,
                         paragraph, node("b", "b", text: "Ctl_x14", children: ["c"]),
                         node("c", "span", text: "Ctl_x14", attributes: ["onclick": "void 0"], interactive: true)]
            if let wrapper {
                let words = own + (wrapper == "dl" ? " dd_x14" : "")
                nodes.append(node("w", wrapper, text: words, children: wrapper == "dl" ? ["p", "dd"] : ["p"]))
                if wrapper == "dl" { nodes.append(node("dd", "dd", text: "dd_x14")) }
            }
            return nodes + (kept ? [textNode("t", own, own: true)] : [])
        }
        let shapes: [(String?, String, String, String)] = [
            (nil, "p", ownWords("ca", 100), ""), ("section", "p", ownWords("ca", 120), ""),
            ("dl", "dt", ownWords("ca", 60), ""), ("blockquote", "p", "", ownWords("ta", 120)),
        ]
        for options in readOptions {
            for (wrapper, tag, before, after) in shapes {
                let was = serializeFullMarkdown(cell(wrapper, tag, before: before, after: after, kept: false), options)
                let now = serializeFullMarkdown(cell(wrapper, tag, before: before, after: after, kept: true), options)
                #expect(was.contains("[content truncated, "), "\(was)")
                #expect(lostWords(was, now).isEmpty, "\(wrapper ?? tag): lost \(lostWords(was, now).sorted())\n\(now)")
                #expect(count(#"[Ctl_x14] {aloha-id="c" span}"#, in: now) == 1, "\(wrapper ?? tag)\n\(now)")
            }
        }
    }

    /// A cell or an item past the cap whose paragraph holds inline code among its texts and links:
    /// the line reads as every read had it, cut where it was, and the code prints once, in the
    /// paragraph's line below it.
    @Test func aCutCellOrItemLeavesItsCodeToTheParagraph() {
        let ids = (0..<5).map { String(format: "n%02d", $0) }
        let own = ownWords("te", 230)
        func paragraph() -> [DomNode] {
            [node("p", "p", text: "Start_w10 tcode_w10 " + own, attributes: ["aloha-plain": "Start_w10 " + own],
                  children: ["t1", "c", "t2"] + ids),
             textNode("t1", "Start_w10"), node("c", "code", text: "tcode_w10", children: ["ct"]), textNode("ct", "tcode_w10"),
             textNode("t2", own)] + ids.map { link($0, "Name_" + $0) }
        }
        func cell(kept: Bool) -> [DomNode] {
            let text = kept ? "Start_w10 tcode_w10 " + own : "Start_w10 " + own
            return [node("table", "table", text: text, children: ["tr"]), node("tr", "tr", text: text, children: ["d"]),
                    node("d", "td", text: text, attributes: kept ? ["aloha-plain": "Start_w10 " + own] : [:], children: ["p"])]
                + paragraph()
        }
        func item(kept: Bool) -> [DomNode] {
            let text = (kept ? "Start_w10 tcode_w10 " + own : "Start_w10 " + own) + " second_w10"
            var second = node("p2", "p", text: "second_w10")
            second.element.childText = "second_w10"
            return [node("ul", "ul", text: text, children: ["li"]),
                    node("li", "li", text: text, attributes: kept ? ["aloha-plain": "Start_w10 " + own + " second_w10"] : [:],
                         children: ["p", "p2"]), second]
                + paragraph()
        }
        for options in readOptions {
            for (was, now) in [(cell(kept: false), cell(kept: true)), (item(kept: false), item(kept: true))] {
                let before = serializeFullMarkdown(was, options)
                let after = serializeFullMarkdown(now, options)
                #expect(before.contains("[content truncated, "), "\(before)")
                #expect(count("tcode_w10", in: after) == 1, "\(after)")
                #expect(lostWords(before, after).isEmpty, "lost \(lostWords(before, after))\n\(after)")
                for id in ids {
                    #expect(after.contains(#"[Name_\#(id)] {aloha-id="\#(id)" a}"#), "lost \(id)\n\(after)")
                }
            }
        }
    }

    /// A label whose text and the text every read had (``plainText``) are too far apart to lay one
    /// over the other inside the search's bound reads as every read had it, cut where it was.
    @Test func aCutTooFarFromItsPlainTextIsThePlainCut() {
        // The text no longer has the plain text's first 1,500 characters: each of them is looked
        // for to the text's end.
        let kept = ownWords("ka", 500)
        let plain = (0..<375).map { String(format: "%04d", $0) }.joined(separator: "") + " " + kept
        let text = kept + " ins_code"
        #expect(truncateShowingPlain(text, plain: plain, 1000, growing: true) == truncateText(plain, 1000))
    }

    /// A control or a link inside a wrapper -- a `<label>` around its box, a `<span>` that is a
    /// button or one the walker promoted for its text -- under inline formatting beside the own
    /// text of a paragraph or a term, alone or in a cell past the cap: every read printed the
    /// wrapper and what it holds below the line, each with its id. They print there still, each
    /// once, and every word every read printed prints.
    @Test func aControlInAWrapperUnderFormattingBesideOwnTextKeepsItsLine() {
        var box = node("f", "input", text: "on Chk_u1", attributes: ["type": "checkbox", "aria-label": "Chk_u1"], interactive: true)
        box.content.inputData = DomInputData(type: "checkbox", checked: false)
        let shapes: [(wrapper: DomNode, field: DomNode)] = [
            (node("w", "label", text: "Chk_u1", attributes: ["aloha-field": "named", "aloha-field-inside": "1"],
                  interactive: true, children: ["f"]), box),
            (node("w", "span", text: "Act_u2", attributes: ["role": "button", "tabindex": "0"], interactive: true, children: ["f"]),
             link("f", "Inner_u2")),
            (node("w", "span", text: "This is a long promoted span text with inside it", interactive: true, children: ["f"]),
             link("f", "link_u3")),
            (node("w", "span", text: "Pick_u4", attributes: ["onclick": "void 0"], interactive: true, children: ["f"]),
             node("f", "select", text: "Opt_u4", interactive: true)),
            (node("w", "span", text: "Menu_u5", attributes: ["role": "button", "tabindex": "0"], interactive: true, children: ["f"]),
             node("f", "button", text: "Inner_u5", interactive: true)),
        ]
        // The block `p` (a paragraph or a term) holds its own text `t`, then `<b>` (and `<i>` under
        // it, two deep) around the wrapper; in a cell past the cap or not.
        func page(_ shape: (wrapper: DomNode, field: DomNode), _ tag: String, words: Int, deep: Bool, cell: Bool,
                  kept: Bool) -> [DomNode] {
            let own = ownWords("pa", words)
            let inner = normalizeWhitespace(shape.wrapper.element.textContent ?? "") + " "
                + normalizeWhitespace(shape.field.element.textContent ?? "")
            var block = node("p", tag, text: own + " " + inner, children: kept ? ["t", "b"] : ["b"])
            block.element.childText = own
            var nodes = [block, node("b", "b", text: inner, children: [deep ? "i" : "w"]), shape.wrapper, shape.field]
            if deep { nodes.append(node("i", "i", text: inner, children: ["w"])) }
            if kept { nodes.append(textNode("t", own, own: true)) }
            let top = tag == "dt" ? "dl" : "p"
            if tag == "dt" { nodes.append(node("dl", "dl", text: own + " " + inner, children: ["p"])) }
            guard cell else { return nodes }
            let before = ownWords("ca", 100)
            var td = node("d", "td", text: before + " " + own + " " + inner, children: [top])
            td.element.childText = before
            return nodes + [node("table", "table", text: before, children: ["tr"]), node("tr", "tr", text: before, children: ["d"]), td]
        }
        for options in readOptions {
            for (index, shape) in shapes.enumerated() {
                for (tag, words, deep, cell) in [("p", 20, false, false), ("p", 250, true, false), ("dt", 20, false, false),
                                                  ("p", 250, false, true), ("dt", 250, true, true)] {
                    let was = serializeFullMarkdown(page(shape, tag, words: words, deep: deep, cell: cell, kept: false), options)
                    let now = serializeFullMarkdown(page(shape, tag, words: words, deep: deep, cell: cell, kept: true), options)
                    let name = "u\(index + 1) \(tag) \(words)\(deep ? " deep" : "")\(cell ? " cell" : "")"
                    #expect(lostWords(was, now).isEmpty, "\(name): lost \(lostWords(was, now).sorted())\n\(now)")
                    #expect(lines(was).filter { $0.contains(#"{aloha-id="f" "#) }.count == 1, "\(name)\n\(was)")
                    #expect(lines(now).filter { $0.contains(#"{aloha-id="f" "#) }.count == 1, "\(name)\n\(now)")
                    func wrappers(_ out: String) -> Int { out.components(separatedBy: #"{aloha-id="w" "#).count - 1 }
                    #expect(wrappers(now) == wrappers(was), "\(name)\n\(was)\n--\n\(now)")
                }
            }
        }
    }
}

/// A table of rows, each `(name, cell nodes, the cell's id)`: one row of a name cell and a cell.
private func table(_ rows: [(name: String, cell: [DomNode], id: String)]) -> [DomNode] {
    var nodes = [node("table", "table", children: rows.indices.map { "tr\($0)" })]
    for (index, row) in rows.enumerated() {
        nodes.append(node("tr\(index)", "tr", children: ["n\(index)", row.id]))
        nodes.append(node("n\(index)", "td", text: row.name))
        nodes += row.cell
    }
    return nodes
}

/// A cell or an item `id` of `tag` holding `before`, an inline `inner` element and `after`, as the
/// walker sends it: the element's text is all three (`comprehensive`), and its texts and the inline
/// element are nodes of their own.
private func around(_ id: String, _ tag: String, _ before: String, _ inner: String, _ innerText: String, _ after: String,
                    comprehensive: String? = nil, attributes: [String: String] = [:]) -> [DomNode] {
    let text = comprehensive ?? "\(before) \(innerText) \(after)"
    return [
        node(id, tag, text: text, attributes: attributes, children: ["\(id)b", "\(id)c", "\(id)a"]),
        textNode("\(id)b", before),
        node("\(id)c", inner, text: innerText, attributes: inner == "code" ? ["aloha-plain": ""] : [:], children: ["\(id)ct"]),
        textNode("\(id)ct", innerText),
        textNode("\(id)a", after),
    ]
}

/// The page as both reads take it: as the walker sent it and after the DOM pre-clean.
private func cleanAndNot(_ nodes: [DomNode]) -> [[DomNode]] { [nodes, cleanDomTree(nodes)] }

/// A block of one text, which the walker sends no node under (its own text, `childText`).
private func textBlock(_ id: String, _ tag: String, _ text: String) -> DomNode {
    var element = node(id, tag, text: text)
    element.element.childText = text
    return element
}

// THE WORDS OF A ROW, AN ITEM AND A LABEL PRINT ONCE, AS THE PAGE SETS THEM. A cell's or an item's
// line is all of its text, and the walk printed each text beside an inline element in it again on
// a line of its own below that line: `<li>J: use <code>flag_j</code> here</li>` read
// "- J: use flag_j here", then "J: use" and "here"; the same with `<b>`, `<em>`, `<kbd>` or a
// `<span>`. The walker joined the texts with a space, so a cell read "light or dark ." for
// `<code>dark</code>.`. And a label beside its field, whose words the field's line says, read
// without its code. An inline element marked current that a row's or an item's line takes keeps
// its marker in that line, and a label no field's line names keeps its words beside its code. A
// cell or an item that holds a link or a control, or a list of links between its words or beside
// something else that prints a line of its own, keeps the texts, the paragraphs and the terms
// around it below its line, where they say where each link goes. Node shapes taken from a real
// read of each case.
@Suite("page text: the words of a row, an item and a label print once, as the page sets them")
struct RowItemAndLabelTextTests {

    /// The texts beside inline code in a cell and in an item print in the row's and the item's line
    /// alone, not again below it.
    @Test func textsBesideInlineCodeInARowOrAnItemPrintOnce() {
        var notes = [
            node("d", "td", text: "The colour theme, light or dark .",
                 attributes: ["aloha-plain": "The colour theme, or .", "aloha-shown": "The colour theme, light or dark."],
                 children: ["t1", "c1", "t2", "c2"]),
            textNode("t1", "The colour theme,"),
            node("c1", "code", text: "light", attributes: ["aloha-plain": ""], children: ["c1t"]),
            textNode("c1t", "light"),
            textNode("t2", "or"),
            node("c2", "code", text: "dark", attributes: ["aloha-plain": ""], children: ["c2t"]),
            textNode("c2t", "dark"),
        ]
        notes[0].element.childText = "The colour theme, or ."
        let rows = table([
            (name: "theme", cell: notes, id: "d"),
            (name: "retries", cell: around("r", "td", "before", "code", "X_c", "after", attributes: ["aloha-plain": "before after"]), id: "r"),
        ])
        let list = [node("ul", "ul", children: ["li", "li2"]), node("li2", "li", text: "Plain item two")]
            + around("li", "li", "J: use", "code", "flag_j", "here", attributes: ["aloha-plain": "J: use here"])
        for options in readOptions {
            for nodes in cleanAndNot(rows) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["| theme | The colour theme, light or dark. |", "| retries | before X_c after |"], "\(out)")
            }
            for nodes in cleanAndNot(list) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["- J: use flag_j here", "- Plain item two"], "\(out)")
            }
        }
    }

    /// The same with any inline element in a cell or an item -- `<kbd>`, `<samp>`, `<var>`,
    /// `<em>`, `<strong>`, `<b>`, `<i>`, a `<span>` of text -- and with two of them, one inside
    /// the other.
    @Test func textsBesideAnyInlineElementInARowOrAnItemPrintOnce() {
        for tag in ["kbd", "samp", "var", "em", "strong", "b", "i", "span", "code"] {
            let rows = table([(name: tag, cell: around("d", "td", "press_w", tag, "inner_\(tag)", "then go_w"), id: "d")])
            let list = [node("ul", "ul", children: ["li"])] + around("li", "li", "press_w", tag, "inner_\(tag)", "then go_w")
            for options in readOptions {
                for nodes in cleanAndNot(rows) {
                    let out = serializeFullMarkdown(nodes, options)
                    #expect(lines(out) == ["| \(tag) | press_w inner_\(tag) then go_w |"], "\(tag)\n\(out)")
                }
                for nodes in cleanAndNot(list) {
                    let out = serializeFullMarkdown(nodes, options)
                    #expect(lines(out) == ["- press_w inner_\(tag) then go_w"], "\(tag)\n\(out)")
                }
            }
        }
        // `<td>use <b><code>nested_b</code></b> always</td>`: the code under the `<b>` too.
        let nested = table([(name: "nested", cell: [
            node("d", "td", text: "use nested_b always", attributes: ["aloha-plain": "use always"], children: ["t1", "b", "t2"]),
            textNode("t1", "use"),
            node("b", "b", text: "nested_b", children: ["c"]),
            node("c", "code", text: "nested_b", attributes: ["aloha-plain": ""], children: ["ct"]),
            textNode("ct", "nested_b"),
            textNode("t2", "always"),
        ], id: "d")])
        for options in readOptions {
            let out = serializeFullMarkdown(nested, options)
            #expect(lines(out) == ["| nested | use nested_b always |"], "\(out)")
        }
    }

    /// The same with an inline element beyond inline formatting that prints no line of its own: a
    /// term defined (`<dfn>`), an old tag that only sets how words look (`<acronym>`, `<strike>`,
    /// `<nobr>`), a result (`<output>`), an anchor with no address, an element of the page's own
    /// (`<user-name>`, `<relative-time>`), and a ruby with its reading in it. One the walk keeps as a
    /// control prints its own line, and the texts around it print around it, as they did.
    @Test func textsBesideOtherInlineElementsInARowOrAnItemPrintOnce() {
        for tag in ["dfn", "acronym", "strike", "nobr", "output", "a", "user-name", "relative-time"] {
            let rows = table([(name: tag, cell: around("d", "td", "press_w", tag, "inner_w", "then go_w"), id: "d")])
            let list = [node("ul", "ul", children: ["li"])] + around("li", "li", "press_w", tag, "inner_w", "then go_w")
            for options in readOptions {
                for nodes in cleanAndNot(rows) {
                    let out = serializeFullMarkdown(nodes, options)
                    #expect(lines(out) == ["| \(tag) | press_w inner_w then go_w |"], "\(tag)\n\(out)")
                }
                for nodes in cleanAndNot(list) {
                    let out = serializeFullMarkdown(nodes, options)
                    #expect(lines(out) == ["- press_w inner_w then go_w"], "\(tag)\n\(out)")
                }
            }
        }
        // `<li>Ruby <ruby>漢<rt>kan</rt></ruby> end</li>`.
        let ruby = [
            node("ul", "ul", children: ["li"]),
            node("li", "li", text: "Ruby \u{6F22} kan end", children: ["t1", "r", "t2"]),
            textNode("t1", "Ruby"),
            node("r", "ruby", text: "\u{6F22} kan", children: ["rt0", "rt"]),
            textNode("rt0", "\u{6F22}"),
            node("rt", "rt", text: "kan", children: ["rtt"]),
            textNode("rtt", "kan"),
            textNode("t2", "end"),
        ]
        // `<td>Tap <my-button>go_w</my-button> now</td>`, the element a control of the page's own.
        let control = table([(name: "control", cell: [
            node("d", "td", text: "Tap go_w now", children: ["t1", "m", "t2"]),
            textNode("t1", "Tap"),
            node("m", "my-button", text: "go_w", interactive: true),
            textNode("t2", "now"),
        ], id: "d")])
        for options in readOptions {
            for nodes in cleanAndNot(ruby) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["- Ruby \u{6F22} kan end"], "\(out)")
            }
            for nodes in cleanAndNot(control) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["| control | Tap go_w now |", "Tap", #"[go_w] {aloha-id="m" my-button}"#, "now"], "\(out)")
            }
        }
    }

    /// A cell of texts alone (`<td>line one<br>line two</td>`) and the texts of a `<div>` in a cell
    /// or an item print in its line once.
    @Test func textsAloneOrInABlockInARowOrAnItemPrintOnce() {
        let lines2 = table([(name: "br", cell: [
            node("d", "td", text: "line one line two", children: ["t1", "t2"]),
            textNode("t1", "line one"),
            textNode("t2", "line two"),
        ], id: "d")])
        let boxes = table([(name: "div", cell: [
            node("d", "td", text: "First div Second div", children: ["v1", "v2"]),
            node("v1", "div", text: "First div", children: ["v1t"]),
            textNode("v1t", "First div"),
            node("v2", "div", text: "Second div", children: ["v2t"]),
            textNode("v2t", "Second div"),
        ], id: "d")])
        let item = [
            node("ul", "ul", children: ["li"]),
            node("li", "li", text: "Item div", children: ["v"]),
            node("v", "div", text: "Item div", children: ["vt"]),
            textNode("vt", "Item div"),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(lines2, options)
            #expect(lines(out) == ["| br | line one line two |"], "\(out)")
            out = serializeFullMarkdown(boxes, options)
            #expect(lines(out) == ["| div | First div Second div |"], "\(out)")
            out = serializeFullMarkdown(item, options)
            #expect(lines(out) == ["- Item div"], "\(out)")
        }
    }

    /// A link beside the texts and the code of a cell or an item keeps its line and its id, and the
    /// texts print around it below the row's or the item's line, as they did: there each link stands
    /// in its sentence. The line takes the inline code alone, as before. A cell whose code is all of
    /// it reads as it did.
    @Test func aLinkBesideTextsAndCodeKeepsTheTextsAroundIt() {
        func cell(_ id: String, _ tag: String) -> [DomNode] {
            [
                node(id, tag, text: "see for opt_c now", attributes: ["aloha-plain": "see for now"],
                     children: ["\(id)t1", "\(id)a", "\(id)t2", "\(id)c", "\(id)t3"]),
                textNode("\(id)t1", "see"),
                link("\(id)a", "docs_w"),
                textNode("\(id)t2", "for"),
                node("\(id)c", "code", text: "opt_c", attributes: ["aloha-plain": ""], children: ["\(id)ct"]),
                textNode("\(id)ct", "opt_c"),
                textNode("\(id)t3", "now"),
            ]
        }
        let rows = table([
            (name: "linkcode", cell: cell("d", "td"), id: "d"),
            (name: "whole", cell: [
                node("w", "td", text: "whole_cell", children: ["wc"]),
                node("wc", "code", text: "whole_cell", attributes: ["aloha-plain": ""], children: ["wct"]),
                textNode("wct", "whole_cell"),
            ], id: "w"),
        ])
        let list = [node("ul", "ul", children: ["li"])] + cell("li", "li")
        for options in readOptions {
            for nodes in cleanAndNot(rows) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["| linkcode | see for opt_c now |", "see", #"[docs_w] {aloha-id="da" a}"#, "for", "now",
                                       "| whole | whole_cell |"], "\(out)")
            }
            for nodes in cleanAndNot(list) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["- see for opt_c now", "see", #"  [docs_w] {aloha-id="lia" a}"#, "for", "now"], "\(out)")
            }
        }
    }

    /// Links and controls in a cell or an item, and the texts between them, which say where each
    /// link goes -- the words around it in a sentence, the heading of its group -- print below the
    /// row's or the item's line in the page's order, as they did, not the line and then the links
    /// alone: `<td>64-bit <a>Linux</a>; 32-bit <a>Windows</a> 10</td>`, `<li>converts from
    /// <a>&</a> <a>Option</a> to the value</li>`, a cell of lines in `<div>`s with a `<strong>`
    /// heading above each link, a button in a `<div>` of a cell.
    @Test func linksAndControlsInACellOrAnItemKeepTheWordsAroundThem() {
        let platform: [DomNode] = [
            node("p", "td", text: "64-bit ; 32-bit 10", children: ["p1", "pa", "p2", "pb", "p3"]),
            textNode("p1", "64-bit"), link("pa", "Linux"), textNode("p2", "; 32-bit"), link("pb", "Windows"), textNode("p3", "10"),
        ]
        func line(_ id: String, _ inner: DomNode, _ more: [DomNode]) -> [DomNode] {
            [node(id, "div", text: inner.element.textContent, children: [inner.id]), inner] + more
        }
        let groups: [DomNode] = [node("g", "td", text: "Fruits Roots", children: ["g1", "g2", "g3", "g4"])]
            + line("g1", node("g1s", "strong", text: "Fruits", children: ["g1t"]), [textNode("g1t", "Fruits")])
            + line("g2", link("g2a", "apple"), [])
            + line("g3", node("g3s", "strong", text: "Roots", children: ["g3t"]), [textNode("g3t", "Roots")])
            + line("g4", link("g4a", "carrot"), [])
        let press: [DomNode] = [
            node("b", "td", text: "Press to start", children: ["bd"]),
            node("bd", "div", text: "Press to start", children: ["b1", "bt", "b2"]),
            textNode("b1", "Press"), node("bt", "button", text: "Go_btn", interactive: true), textNode("b2", "to start"),
        ]
        let rows = table([(name: "platform", cell: platform, id: "p"), (name: "groups", cell: groups, id: "g"),
                          (name: "press", cell: press, id: "b")])
        let list: [DomNode] = [
            node("ul", "ul", children: ["li"]),
            node("li", "li", text: "converts from to the value", children: ["l1", "la", "lb", "l2"]),
            textNode("l1", "converts from"), link("la", "&"), link("lb", "Option"), textNode("l2", "to the value"),
        ]
        for options in readOptions {
            for nodes in cleanAndNot(rows) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [
                    "| platform | 64-bit ; 32-bit 10 |", "64-bit", #"[Linux] {aloha-id="pa" a}"#, "; 32-bit",
                    #"[Windows] {aloha-id="pb" a}"#, "10",
                    "| groups | Fruits Roots |", "Fruits", #"[apple] {aloha-id="g2a" a}"#, "Roots", #"[carrot] {aloha-id="g4a" a}"#,
                    "| press | Press to start |", "Press", #"[Go_btn] {aloha-id="bt" button}"#, "to start",
                ], "\(out)")
            }
            for nodes in cleanAndNot(list) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["- converts from to the value", "converts from", #"  [&] {aloha-id="la" a}"#,
                                       #"  [Option] {aloha-id="lb" a}"#, "to the value"], "\(out)")
            }
        }
    }

    /// A list or a table in a cell or an item prints its links in the lines of its own items and
    /// rows, beside no text of the cell or the item: the texts of the cell or the item still print
    /// in its line alone. `<li>Use <code>mode_c</code> as one of:<ul><li><a>fast_l</a></li></ul>
    /// </li>` printed "Use" and "as one of:" again above the list.
    @Test func aListOrATableInACellOrAnItemLeavesItsTextsToItsLine() {
        let list: [DomNode] = [
            node("ul", "ul", children: ["li"]),
            node("li", "li", text: "Use mode_c as one of:", attributes: ["aloha-plain": "Use as one of:"],
                 children: ["l1", "lc", "l2", "sub"]),
            textNode("l1", "Use"),
            node("lc", "code", text: "mode_c", attributes: ["aloha-plain": ""], children: ["lct"]),
            textNode("lct", "mode_c"),
            textNode("l2", "as one of:"),
            node("sub", "ul", children: ["si"]),
            node("si", "li", text: "fast_l", children: ["sa"]),
            link("sa", "fast_l"),
        ]
        let rows = table([(name: "nested", cell: [
            node("d", "td", text: "Cell K with inner", children: ["d1", "dk", "d2", "it"]),
            textNode("d1", "Cell"),
            node("dk", "kbd", text: "K", children: ["dkt"]),
            textNode("dkt", "K"),
            textNode("d2", "with"),
            node("it", "table", children: ["itr"]),
            node("itr", "tr", children: ["itd"]),
            node("itd", "td", text: "inner", children: ["itt", "ita"]),
            textNode("itt", "inner"),
            link("ita", "in_link"),
        ], id: "d")])
        for options in readOptions {
            for nodes in cleanAndNot(list) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out).first == "- Use mode_c as one of:", "\(out)")
                #expect(!lines(out).contains("Use") && !lines(out).contains("as one of:"), "\(out)")
                #expect(lines(out).filter { $0.contains(#"[fast_l] {aloha-id="sa" a}"#) }.count == 1, "\(out)")
            }
            for nodes in cleanAndNot(rows) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out).first == "| nested | Cell K with inner |", "\(out)")
                for word in ["Cell", "K", "with"] { #expect(count(word, in: out) == 1, "\(word)\n\(out)") }
                #expect(lines(out).filter { $0.contains(#"[in_link] {aloha-id="ita" a}"#) }.count == 1, "\(out)")
            }
        }
    }

    /// A label around a field the page named in its own words (`aria-label`), or around a list box,
    /// whose line names its choice, keeps its own text (`aloha-own-text`): in an item or a cell, whose
    /// line says it, it prints there once, not again below that line. In a paragraph or a term the
    /// label's text prints in that line, in front of the field, once.
    @Test func aLabelAroundAFieldThePageNamedPrintsOnce() {
        /// `<label>words <input aria-label=name></label>`, as the walker sends it.
        func label(_ id: String, _ words: String, field name: String, tag: String = "input") -> [DomNode] {
            var field = node("\(id)f", tag, text: tag == "select" ? "Oslo" : "", attributes: ["aria-label": name], interactive: true)
            if tag == "input" { field.content.inputData = DomInputData(type: "email") }
            var element = node(id, "label", text: words, children: ["\(id)t", "\(id)f"])
            element.element.childText = words
            return [element, textNode("\(id)t", words, own: true), field]
        }
        let list: [DomNode] = [node("ul", "ul", children: ["i1", "i2"]),
                               node("i1", "li", text: "Zip Postal code", children: ["il"]),
                               node("i2", "li", text: "City", children: ["sl"])]
            + label("il", "Zip", field: "Postal code") + label("sl", "City", field: "City", tag: "select")
        let rows = table([(name: "cell", cell: [node("d", "td", text: "Cell zip Cell postal code", children: ["dl"])]
                            + label("dl", "Cell zip", field: "Cell postal code"), id: "d")])
        let prose: [DomNode] = [node("body", "div", children: ["p", "dl"]),
                                node("p", "p", text: "Phone Mobile", children: ["pl"]),
                                node("dl", "dl", children: ["dt", "dd"]),
                                node("dt", "dt", text: "Other Different", children: ["tl"]),
                                node("dd", "dd", text: "desc")]
            + label("pl", "Phone", field: "Mobile") + label("tl", "Other", field: "Different")
        for options in readOptions {
            for nodes in cleanAndNot(list) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out).first == "- Zip Postal code", "\(out)")
                #expect(lines(out).contains(#"  input(email, "Postal code") {aloha-id="ilf" input}"#), "\(out)")
                #expect(lines(out).contains("- City"), "\(out)")
                #expect(count("Zip", in: out) == 1 && count("City", in: out) == 1, "\(out)")
            }
            for nodes in cleanAndNot(rows) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["| cell | Cell zip Cell postal code |", #"input(email, "Cell postal code") {aloha-id="dlf" input}"#],
                        "\(out)")
            }
            for nodes in cleanAndNot(prose) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out).contains(#"Phone input(email, "Mobile") {aloha-id="plf" input}"#), "\(out)")
                #expect(lines(out).contains(#"Other input(email, "Different") {aloha-id="tlf" input}"#), "\(out)")
                #expect(count("Phone", in: out) == 1 && count("Other", in: out) == 1, "\(out)")
            }
        }
    }

    /// What a row's line does not say still prints below it: a cell cut short shows its texts as
    /// it did, and a text whose words the line does not hold prints. A text wrapper the walker
    /// promoted in a cell keeps its line and its id.
    @Test func whatARowDoesNotSayStillPrints() {
        let long = ownWords("lw", 250)
        let cut = table([(name: "cut", cell: around("d", "td", long, "code", "cut_code", "tail_w"), id: "d")])
        let named = table([(name: "named", cell: around("d", "td", "first_w", "b", "bold_w", "last_w", comprehensive: "Other words"), id: "d")])
        var promoted = table([(name: "promoted", cell: [
            node("d", "td", text: "A long promoted span text here", children: ["s"]),
            node("s", "span", text: "A long promoted span text here", interactive: true),
        ], id: "d")])
        promoted.append(node("x", "td", text: "other_w"))
        promoted[1].children.append("x")
        for options in readOptions {
            var out = serializeFullMarkdown(cut, options)
            #expect(lines(out).count == 4 && lines(out)[0].contains("[content truncated, "), "\(out)")
            #expect(Array(lines(out).dropFirst(2)) == ["cut_code", "tail_w"], "\(out)")
            out = serializeFullMarkdown(named, options)
            #expect(lines(out) == ["| named | Other words |", "first_w", "bold_w", "last_w"], "\(out)")
            out = serializeFullMarkdown(promoted, options)
            #expect(lines(out).contains(#"[A long promoted span text here] {aloha-id="s" span}"#), "\(out)")
        }
    }

    /// Punctuation the page sets right after a word (`aloha-shown`) takes no space before it in a
    /// row, an item, a link's name and a label: "light or dark.", not "light or dark .". A space
    /// the page has stays (the walker sends no such text), and a line cut short is cut as before.
    @Test func punctuationThePageSetsAfterAWordTakesNoSpace() {
        let rows = table([
            (name: "punct", cell: around("d", "td", "ends with", "em", "emph_w", ", then cc; done",
                                         comprehensive: "ends with emph_w , then cc; done",
                                         attributes: ["aloha-shown": "ends with emph_w, then cc; done"]), id: "d"),
            (name: "space", cell: around("s", "td", "keep", "code", "sp_c", ". spaced"), id: "s"),
        ])
        let item = [node("ul", "ul", children: ["li"]),
                    node("li", "li", text: "Pick one_c , two_c or three_c .", attributes: ["aloha-shown": "Pick one_c, two_c or three_c."])]
        let links = [
            node("p", "div", children: ["a"]),
            node("a", "a", text: "Press Esc , then go", attributes: ["href": "#k", "aloha-shown": "Press Esc, then go"], interactive: true),
        ]
        let label = [
            node("l", "label", text: "Size px_c :", attributes: ["aloha-field": "select", "aloha-shown": "Size px_c:"], children: ["s"]),
            node("s", "select", text: "o1", interactive: true),
        ]
        // A text that is not the one the walker sent with it -- a control's stand-in, its text as
        // every read had it -- reads as it is.
        let other = [node("ul", "ul", children: ["li"]),
                     node("li", "li", text: "Some words_w .", attributes: ["aloha-shown": "Other words_w."])]
        let long = ownWords("pw", 300)
        let cut = [node("ul", "ul", children: ["li"]),
                   node("li", "li", text: long + " .", attributes: ["aloha-shown": long + "."])]
        for options in readOptions {
            var out = serializeFullMarkdown(rows, options)
            #expect(lines(out) == ["| punct | ends with emph_w, then cc; done |", "| space | keep sp_c . spaced |"], "\(out)")
            out = serializeFullMarkdown(item, options)
            #expect(lines(out) == ["- Pick one_c, two_c or three_c."], "\(out)")
            out = serializeFullMarkdown(links, options)
            #expect(lines(out) == [#"[Press Esc, then go] {aloha-id="a" a}"#], "\(out)")
            var labelled = label
            labelled[0].element.childText = "Size :"
            out = serializeFullMarkdown(labelled, options)
            #expect(lines(out).first == "Size px_c:", "\(out)")
            out = serializeFullMarkdown(other, options)
            #expect(lines(out) == ["- Some words_w ."], "\(out)")
            out = serializeFullMarkdown(cut, options)
            #expect(lines(out) == ["- " + truncateText(long + " .", fullContentTextCap)], "\(out)")
        }
    }

    /// A label beside its field (`for`) or around it, in a line that says its words -- the field's
    /// name, a paragraph's, an item's -- keeps its line and its id with its whole text, its code in
    /// it: "[Enable checks]" stood above `input("Enable strict_mode checks")`. A label whose words
    /// the line said before as now goes, as it went.
    @Test func aLabelKeepsItsCodeInItsLine() {
        var box = node("i", "input", text: "on Enable strict_mode checks",
                       attributes: ["type": "checkbox", "aria-label": "Enable strict_mode checks"], interactive: true)
        box.content.inputData = DomInputData(type: "checkbox", checked: false)
        let beside = [
            node("p", "p", text: "Enable strict_mode checks", children: ["l", "i"]),
            node("l", "label", text: "Enable strict_mode checks", attributes: ["aloha-field": "named", "aloha-plain": "Enable checks"],
                 interactive: true),
            box,
        ]
        var inner = node("i", "input", text: "Turn on fast_path now",
                         attributes: ["type": "checkbox", "aria-label": "Turn on fast_path now"], interactive: true)
        inner.content.inputData = DomInputData(type: "checkbox", checked: false)
        let around = [
            node("p", "p", text: "Turn on fast_path now", children: ["l"]),
            node("l", "label", text: "Turn on fast_path now",
                 attributes: ["aloha-field": "named", "aloha-field-inside": "1", "aloha-plain": "Turn on now"],
                 interactive: true, children: ["i"]),
            inner,
        ]
        var bold = node("i", "input", text: "Very bold option",
                        attributes: ["type": "checkbox", "aria-label": "Very bold option"], interactive: true)
        bold.content.inputData = DomInputData(type: "checkbox", checked: false)
        let plain = [
            node("p", "p", text: "Very bold option", children: ["l", "i"]),
            node("l", "label", text: "Very bold option", attributes: ["aloha-field": "named"], interactive: true),
            bold,
        ]
        for options in readOptions {
            for nodes in cleanAndNot(beside) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [#"[Enable strict_mode checks] {aloha-id="l" label}"#,
                                       #"input(checkbox, unchecked, "Enable strict_mode checks") {aloha-id="i" input}"#], "\(out)")
            }
            for nodes in cleanAndNot(around) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out).contains(#"[Turn on fast_path now] {aloha-id="l" label}"#), "\(out)")
                #expect(lines(out).contains(#"input(checkbox, unchecked, "Turn on fast_path now") {aloha-id="i" input}"#), "\(out)")
            }
            let out = serializeFullMarkdown(plain, options)
            #expect(lines(out) == [#"input(checkbox, unchecked, "Very bold option") {aloha-id="i" input}"#], "\(out)")
        }
    }

    /// An inline element marked current (`aria-current`) in a cell or an item, whose words the
    /// row's or the item's line says, keeps its marker in that line, right after its words: it
    /// prints no line of its own, and its line was the one that said which page, step or day is in
    /// force. Where its words stand twice, the marker goes after the ones where the element stands;
    /// what closes its text stays before the marker; and so for inline code, an element inside
    /// another, a paragraph or a sentence in a cell, and beside the marker of a cell marked itself.
    @Test func anInlineElementMarkedCurrentKeepsItsMarkerInItsLine() {
        /// `<tag aria-current=value>text</tag>`, as the walker sends it.
        func current(_ id: String, _ tag: String, _ text: String, _ value: String) -> [DomNode] {
            [node(id, tag, text: text, attributes: ["aria-current": value], children: ["\(id)t"]), textNode("\(id)t", text)]
        }
        /// An item or a cell of texts and elements, in order, its text all of theirs.
        func holding(_ id: String, _ tag: String, _ parts: [[DomNode]], attributes: [String: String] = [:]) -> [DomNode] {
            let text = parts.map { $0[0].element.textContent ?? "" }.joined(separator: " ")
            return [node(id, tag, text: text, attributes: attributes, children: parts.map { $0[0].id })] + parts.flatMap { $0 }
        }
        let deep: [DomNode] = [node("l6b", "b", text: "deep here", children: ["l6i", "l6t"])] + current("l6i", "i", "deep", "step")
            + [textNode("l6t", "here")]
        let other: [DomNode] = [node("l7d", "code", text: "other", children: ["l7dt"]), textNode("l7dt", "other")]
        var list: [DomNode] = [node("ul", "ul", children: ["l1", "l2", "l3", "l4", "l5", "l6", "l7"])]
        list += holding("l1", "li", [current("l1s", "span", "2", "page")])
        list += holding("l2", "li", [[textNode("l2a", "Step")], current("l2s", "span", "two", "step"), [textNode("l2b", "now")]])
        list += holding("l3", "li", [[textNode("l3a", "2 of")], current("l3s", "span", "2", "page")])
        list += holding("l4", "li", [current("l4s", "span", "2", "page"), [textNode("l4a", "of 2")]])
        list += holding("l5", "li", [[textNode("l5a", "Page")], current("l5b", "b", "(3)", "page"), [textNode("l5c", "next")]])
        list += holding("l6", "li", [[textNode("l6a", "Go")], deep])
        list += holding("l7", "li", [current("l7c", "code", "step_code", "step"), [textNode("l7a", "and")], other])
        // The walker sends no node of an item's own text when the item's line is that text: its
        // own text says where the element stands.
        var opening = holding("l8", "li", [current("l8s", "span", "2", "page")])
        opening[0].element.textContent = "2 of 2"
        opening[0].element.childText = "2 of"
        opening[0].content.comprehensiveText = "2 of 2"
        var closing = holding("l9", "li", [current("l9s", "span", "2", "page")])
        closing[0].element.textContent = "2 of 2"
        closing[0].element.childText = "of 2"
        closing[0].content.comprehensiveText = "2 of 2"
        list[0].children += ["l8", "l9"]
        list += opening + closing
        let para: [DomNode] = [node("d5p", "p", text: "Para cur cell", children: ["d5a", "d5s", "d5b"]), textNode("d5a", "Para", own: true)]
            + current("d5s", "span", "cur", "true") + [textNode("d5b", "cell")]
        var row: [DomNode] = [node("table", "table", children: ["tr"]), node("tr", "tr", children: ["d1", "d2", "d3", "d4", "d5"])]
        row += holding("d1", "td", [[textNode("d1t", "28")]])
        row += holding("d2", "td", [current("d2s", "span", "29", "date")])
        row += holding("d3", "td", [[textNode("d3a", "Day")], current("d3s", "strong", "5", "date"), [textNode("d3b", "of month")]])
        row += holding("d4", "td", [[textNode("d4a", "Week")], current("d4s", "em", "9", "step"), [textNode("d4b", "starts")]],
                       attributes: ["aria-current": "date"])
        row += holding("d5", "td", [para])
        for options in readOptions {
            for nodes in cleanAndNot(list) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [
                    "- 2 [aria: CURRENT PAGE]",
                    "- Step two [aria: CURRENT STEP] now",
                    "- 2 of 2 [aria: CURRENT PAGE]",
                    "- 2 [aria: CURRENT PAGE] of 2",
                    "- Page (3) [aria: CURRENT PAGE] next",
                    "- Go deep [aria: CURRENT STEP] here",
                    "- step_code [aria: CURRENT STEP] and other",
                    "- 2 of 2 [aria: CURRENT PAGE]",
                    "- 2 [aria: CURRENT PAGE] of 2",
                ], "\(out)")
            }
            for nodes in cleanAndNot(row) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [
                    "| 28 | 29 [aria: CURRENT DATE] | Day 5 [aria: CURRENT DATE] of month "
                        + "| Week 9 [aria: CURRENT STEP] starts [aria: CURRENT DATE] | Para cur [aria: CURRENT] cell |",
                ], "\(out)")
            }
        }
    }

    /// An element marked current whose words a cell's or an item's line does not take prints its
    /// own line with its marker, as it did: one of no words (a glyph), and one in a line cut short.
    @Test func anElementMarkedCurrentTheLineDoesNotTakeKeepsItsOwnLine() {
        let long = ownWords("cw", 250)
        let list = [
            node("ul", "ul", children: ["g", "c"]),
            node("g", "li", text: "Dot \u{2022}\u{2022} here", children: ["ga", "gs", "gb"]),
            textNode("ga", "Dot"),
            node("gs", "span", text: "\u{2022}\u{2022}", attributes: ["aria-current": "page"], children: ["gst"]),
            textNode("gst", "\u{2022}\u{2022}"),
            textNode("gb", "here"),
            node("c", "li", text: long + " last_cw", children: ["ca", "cs"]),
            textNode("ca", long),
            node("cs", "span", text: "last_cw", attributes: ["aria-current": "step"], children: ["cst"]),
            textNode("cst", "last_cw"),
        ]
        for options in readOptions {
            for nodes in cleanAndNot(list) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out).first == "- Dot \u{2022}\u{2022} here", "\(out)")
                #expect(lines(out).contains("\u{2022}\u{2022} [aria: CURRENT PAGE]"), "\(out)")
                #expect(lines(out).contains { $0.hasPrefix("- cw000") && $0.contains("[content truncated, ") }, "\(out)")
                #expect(lines(out).contains("last_cw [aria: CURRENT STEP]"), "\(out)")
            }
        }
    }

    /// A label that is no control and that no field's line names -- one beside a button, whose
    /// line is its own text, one of a field the page named itself, one of no field -- holds its own
    /// text beside its inline code (the walker keeps it, `aloha-own-text`): its line is its whole
    /// text, its code in it, which it lost ("cfg" for `<label for>Button <code>cfg</code></label>`),
    /// and in a row, an item or a paragraph around it, it prints in that line once. A label beside
    /// a list box reads the same in a row: its words printed again below the row.
    @Test func aLabelNoFieldNamesKeepsItsWordsAndItsCode() {
        /// `<label>words <tag>inner</tag></label>` as the walker sends it.
        func label(_ id: String, _ words: String, _ tag: String, _ inner: String, field: String? = nil) -> [DomNode] {
            var attributes: [String: String] = tag == "code" ? ["aloha-plain": words] : [:]
            if let field { attributes["aloha-field"] = field }
            var element = node(id, "label", text: "\(words) \(inner)", attributes: attributes, children: ["\(id)t", "\(id)c"])
            element.element.childText = words
            return [element, textNode("\(id)t", words, own: true),
                    node("\(id)c", tag, text: inner, attributes: tag == "code" ? ["aloha-plain": ""] : [:], children: ["\(id)ct"]),
                    textNode("\(id)ct", inner)]
        }
        func button(_ id: String, _ text: String) -> DomNode { node(id, "button", text: text, interactive: true) }
        let top = [node("body", "div", children: ["l", "b", "o"])] + label("l", "Button", "code", "cfg") + [button("b", "Go")]
            + label("o", "Orphan", "em", "orph")
        let row = [
            node("table", "table", children: ["tr", "tr2"]),
            node("tr", "tr", children: ["d1", "d2"]),
            node("d1", "td", text: "Cell button cbx", children: ["cl"]),
            node("d2", "td", text: "Go", children: ["cb"]),
            button("cb", "Go"),
            node("tr2", "tr", children: ["s1", "s2"]),
            node("s1", "td", text: "Cell size csz", children: ["sl"]),
            node("s2", "td", text: "S"),
        ] + label("cl", "Cell button", "code", "cbx") + label("sl", "Cell size", "code", "csz", field: "select")
        let item = [
            node("ul", "ul", children: ["li"]),
            node("li", "li", text: "Item button ibx", children: ["il", "ib"]),
            button("ib", "Go"),
        ] + label("il", "Item button", "em", "ibx")
        let paragraph = [node("p", "p", text: "Para button pbx Go", children: ["pl", "pb"]), button("pb", "Go")]
            + label("pl", "Para button", "code", "pbx")
        for options in readOptions {
            for nodes in cleanAndNot(top) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["Button cfg", #"[Go] {aloha-id="b" button}"#, "Orphan orph"], "\(out)")
            }
            for nodes in cleanAndNot(row) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["| Cell button cbx | Go |", #"[Go] {aloha-id="cb" button}"#, "| Cell size csz | S |"], "\(out)")
            }
            for nodes in cleanAndNot(item) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["- Item button ibx", #"  [Go] {aloha-id="ib" button}"#], "\(out)")
            }
            for nodes in cleanAndNot(paragraph) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [#"Para button pbx [Go] {aloha-id="pb" button}"#], "\(out)")
            }
        }
    }

    /// A label whose field's line says its words (`aloha-field` `named`) and whose own text the
    /// walker keeps beside an inline element of it (`aloha-own-text`): in a paragraph or a term the
    /// line says the label's words in place, the code with them, in front of the field -- not the
    /// code alone ("c" for `<p><label for>Path <code>c</code></label> <input></p>`); alone, or in an
    /// item, the label prints nothing of its own and the field's line says its words, once.
    @Test func aLabelWhoseFieldSaysItsWordsKeepsThemBesideItsCode() {
        /// `<label>words <code>code</code></label>` naming the field `field`, as the walker sends it.
        func label(_ id: String, _ words: String, _ code: String, field: String) -> [DomNode] {
            var element = node(id, "label", text: "\(words) \(code)", attributes: ["aloha-field": "named"], children: ["\(id)t", "\(id)c"])
            element.element.childText = words
            return [element, textNode("\(id)t", words, own: true),
                    node("\(id)c", "code", text: code, attributes: ["aloha-plain": ""], children: ["\(id)ct"]),
                    textNode("\(id)ct", code)]
        }
        func field(_ id: String, _ name: String) -> DomNode {
            var input = node(id, "input", text: "", attributes: ["aria-label": name], interactive: true)
            input.content.inputData = DomInputData(type: "email")
            return input
        }
        let paragraph = [node("p", "p", text: "Path path_c", children: ["pl", "pf"]), field("pf", "Path path_c")]
            + label("pl", "Path", "path_c", field: "pf")
        let term = [node("dl", "dl", children: ["dt", "dd"]), node("dt", "dt", text: "Term term_c", children: ["tl"]),
                    node("dd", "dd", text: "", children: ["tf"]), field("tf", "Term term_c")]
            + label("tl", "Term", "term_c", field: "tf")
        let alone = [node("body", "div", children: ["al", "af"]), field("af", "Wrap wrap_c")] + label("al", "Wrap", "wrap_c", field: "af")
        let item = [node("ul", "ul", children: ["li"]), node("li", "li", text: "Item item_c", children: ["il", "if"]),
                    field("if", "Item item_c")] + label("il", "Item", "item_c", field: "if")
        for options in readOptions {
            for nodes in cleanAndNot(paragraph) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [#"Path path_c input(email, "Path path_c") {aloha-id="pf" input}"#], "\(out)")
            }
            for nodes in cleanAndNot(term) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["Term term_c", #"input(email, "Term term_c") {aloha-id="tf" input}"#], "\(out)")
            }
            for nodes in cleanAndNot(alone) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [#"input(email, "Wrap wrap_c") {aloha-id="af" input}"#], "\(out)")
            }
            for nodes in cleanAndNot(item) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["- Item item_c", #"  input(email, "Item item_c") {aloha-id="if" input}"#], "\(out)")
            }
        }
    }

    /// A control that says no words in the line of its item or its cell and stands before or after
    /// every word of it -- a task list's checkbox, a field -- leaves the texts beside its inline code
    /// to that line: `<li><input type="checkbox"> Add <code>--json</code> output</li>` printed "Add"
    /// and "output" again below the item. A control between words, or one whose words the line
    /// says, keeps the texts around it below the line, as they were.
    @Test func aControlAtTheEdgeOfAnItemOrACellLeavesItsTextsToItsLine() {
        func box(_ id: String, name: String? = nil) -> DomNode {
            var input = node(id, "input", text: "", attributes: name.map { ["type": "checkbox", "aria-label": $0] } ?? ["type": "checkbox"],
                             interactive: true)
            input.content.inputData = DomInputData(type: "checkbox", checked: false)
            return input
        }
        let task = [
            node("ul", "ul", children: ["li"]),
            node("li", "li", text: "Add json_c output", attributes: ["aloha-plain": "Add output"], children: ["lb", "l1", "lc", "l2"]),
            box("lb"), textNode("l1", "Add"),
            node("lc", "code", text: "json_c", attributes: ["aloha-plain": ""], children: ["lct"]), textNode("lct", "json_c"),
            textNode("l2", "output"),
        ]
        let rows = table([(name: "field", cell: [
            node("d", "td", text: "key_k words area", children: ["da", "dk", "dw"]),
            node("da", "textarea", text: "", attributes: ["aria-label": "area"], interactive: true),
            node("dk", "kbd", text: "key_k", children: ["dkt"]), textNode("dkt", "key_k"),
            textNode("dw", "words"),
        ], id: "d")])
        let middle = [
            node("ul", "ul", children: ["li"]),
            node("li", "li", text: "Mid mid_c tail", children: ["m1", "mb", "mc", "m2"]),
            textNode("m1", "Mid"), box("mb", name: "box"),
            node("mc", "code", text: "mid_c", attributes: ["aloha-plain": ""], children: ["mct"]), textNode("mct", "mid_c"),
            textNode("m2", "tail"),
        ]
        let worded = [
            node("ul", "ul", children: ["li"]),
            node("li", "li", text: "Run run_c now", children: ["r1", "rc", "r2", "rb"]),
            textNode("r1", "Run"),
            node("rc", "code", text: "run_c", attributes: ["aloha-plain": ""], children: ["rct"]), textNode("rct", "run_c"),
            textNode("r2", "now"), node("rb", "button", text: "Copy", interactive: true),
        ]
        for options in readOptions {
            for nodes in cleanAndNot(task) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["- Add json_c output", #"  input(checkbox, unchecked) {aloha-id="lb" input}"#], "\(out)")
            }
            for nodes in cleanAndNot(rows) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out).first == "| field | key_k words area |", "\(out)")
                #expect(count("key_k", in: out) == 1 && count("words", in: out) == 1, "\(out)")
                #expect(lines(out).filter { $0.contains(#"{aloha-id="da" textarea}"#) }.count == 1, "\(out)")
            }
            for nodes in cleanAndNot(middle) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out).first == "- Mid mid_c tail", "\(out)")
                #expect(lines(out).contains("Mid") && lines(out).contains("tail"), "\(out)")
                #expect(count("mid_c", in: out) == 1, "\(out)")
            }
            for nodes in cleanAndNot(worded) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["- Run run_c now", "Run", "now", #"  [Copy] {aloha-id="rb" button}"#], "\(out)")
            }
        }
    }

    /// A paragraph or a term in a cell or an item that the walker sent no node under prints its text
    /// in the line of the cell or the item alone, where nothing in it prints apart: `<td><p>One</p>
    /// <p>Two</p></td>` read "| One Two |", then "One" and "Two", and `<li><p>Only</p></li>` "- Only",
    /// then "Only". A heading in an item keeps its line, which starts its section in the outline, and
    /// a paragraph whose words the line does not say prints.
    @Test func aParagraphOfTextAloneInACellOrAnItemPrintsOnce() {
        /// A block of one text, which the walker sends no node of (its own text, `childText`).
        func block(_ id: String, _ tag: String, _ text: String) -> DomNode {
            var element = node(id, tag, text: text)
            element.element.childText = text
            return element
        }
        let rows = table([(name: "paras", cell: [
            node("d", "td", text: "One_p Two_p", children: ["p1", "p2"]), block("p1", "p", "One_p"), block("p2", "p", "Two_p"),
        ], id: "d")])
        let list = [
            node("ul", "ul", children: ["i1", "i2", "i3", "i4"]),
            node("i1", "li", text: "para_w para_c more_w", children: ["a1", "a2"]),
            node("a1", "p", text: "para_w para_c", children: ["a1t", "a1c"]), textNode("a1t", "para_w", own: true),
            node("a1c", "code", text: "para_c", attributes: ["aloha-plain": ""], children: ["a1ct"]), textNode("a1ct", "para_c"),
            block("a2", "p", "more_w"),
            node("i2", "li", text: "only_w", children: ["b1"]), block("b1", "p", "only_w"),
            node("i3", "li", text: "Head_h desc_h", children: ["h1", "h2"]), block("h1", "h3", "Head_h"), block("h2", "p", "desc_h"),
            node("i4", "li", text: "Item words", children: ["o1"]), block("o1", "p", "Other words_o"),
        ]
        for options in readOptions {
            for nodes in cleanAndNot(rows) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["| paras | One_p Two_p |"], "\(out)")
            }
            for nodes in cleanAndNot(list) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["- para_w para_c more_w", "- only_w", "- Head_h desc_h", "### Head_h", "- Item words", "Other words_o"],
                        "\(out)")
            }
        }
    }

    /// A term beside a link in an item still prints on a line of its own above its link, as every
    /// read printed it. An index's `<li><dl><dt>Date header field</dt><dd><p><a>Section 6.6.1</a>
    /// </p></dd><dt>deflate</dt>…</dl></li>` says its terms run together in the item's line; only
    /// the lines of the terms say which link goes with which term, and without them the links read
    /// bare below the item. Node shapes from a real read of such an index, under the item of its
    /// letter.
    @Test func aTermBesideALinkInAnItemPrintsAboveItsLink() {
        let terms = "Date_t deflate_t DELETE_t"
        let index = [
            node("ul", "ul", children: ["li"]),
            node("li", "li", text: terms, interactive: true, highlighted: false, children: ["lp", "sub"]),
            node("lp", "p", text: "D_l", children: ["la"]), link("la", "D_l"),
            node("sub", "ul", text: terms, children: ["si"]),
            node("si", "li", text: terms, interactive: true, highlighted: false, children: ["dl"]),
            node("dl", "dl", text: terms, children: ["t1", "d1", "t2", "d2", "t3", "d3"]),
            textBlock("t1", "dt", "Date_t"),
            node("d1", "dd", text: "S661_l", children: ["d1p"]), node("d1p", "p", text: "S661_l", children: ["d1s"]),
            node("d1s", "strong", text: "S661_l", children: ["d1e"]), node("d1e", "em", text: "S661_l", children: ["a1"]),
            link("a1", "S661_l"),
            textBlock("t2", "dt", "deflate_t"),
            node("d2", "dd", text: "S8412_l", children: ["d2p"]), node("d2p", "p", text: "S8412_l", children: ["a2"]),
            link("a2", "S8412_l"),
            textBlock("t3", "dt", "DELETE_t"),
            node("d3", "dd", text: "S935_l", children: ["d3p"]), node("d3p", "p", text: "S935_l", children: ["a3"]),
            link("a3", "S935_l"),
        ]
        for options in readOptions {
            for nodes in cleanAndNot(index) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [
                    "- \(terms)", #"[D_l] {aloha-id="la" a}"#, "  - \(terms)",
                    "Date_t", #"[S661_l] {aloha-id="a1" a}"#,
                    "deflate_t", #"[S8412_l] {aloha-id="a2" a}"#,
                    "DELETE_t", #"[S935_l] {aloha-id="a3" a}"#,
                ], "\(out)")
            }
        }
    }

    /// A paragraph or a term of text beside a link in a cell still prints on a line of its own above
    /// its link, as every read printed it: `<td><p>Alpha</p><p><a>S3</a></p><p>Beta</p><p><a>S4</a>
    /// </p></td>` says "Alpha Beta" in the row, and only the paragraphs' lines say which link goes
    /// with which; so does a `<dl>` of terms and links in a cell.
    @Test func aParagraphBesideALinkInACellPrintsAboveItsLink() {
        let row = [
            node("table", "table", children: ["tr"]), node("tr", "tr", children: ["n", "d", "f"]), node("n", "td", text: "terms"),
            node("d", "td", text: "Alpha_p Beta_p", children: ["p1", "p2", "p3", "p4"]),
            textBlock("p1", "p", "Alpha_p"), node("p2", "p", text: "S3_l", children: ["a3"]), link("a3", "S3_l"),
            textBlock("p3", "p", "Beta_p"), node("p4", "p", text: "S4_l", children: ["a4"]), link("a4", "S4_l"),
            node("f", "td", text: "Alpha_f Beta_f", children: ["fdl"]),
            node("fdl", "dl", text: "Alpha_f Beta_f", children: ["ft1", "fd1", "ft2", "fd2"]),
            textBlock("ft1", "dt", "Alpha_f"), node("fd1", "dd", text: "S11_l", children: ["fa1"]), link("fa1", "S11_l"),
            textBlock("ft2", "dt", "Beta_f"), node("fd2", "dd", text: "S12_l", children: ["fa2"]), link("fa2", "S12_l"),
        ]
        for options in readOptions {
            for nodes in cleanAndNot(row) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [
                    "| terms | Alpha_p Beta_p | Alpha_f Beta_f |",
                    "Alpha_p", #"[S3_l] {aloha-id="a3" a}"#, "Beta_p", #"[S4_l] {aloha-id="a4" a}"#,
                    "Alpha_f", #"[S11_l] {aloha-id="fa1" a}"#, "Beta_f", #"[S12_l] {aloha-id="fa2" a}"#,
                ], "\(out)")
            }
        }
    }

    /// A paragraph of text alone in a cell or an item where nothing prints apart among its words
    /// still prints in its line alone -- beside a cell that holds links in the same row, beside a
    /// task list's checkbox at the edge of its item, above a list of links in its item, whose items
    /// print lines of their own -- while the paragraphs of the cell that holds links print above them.
    @Test func aParagraphBesideNoLinkInACellOrAnItemStillPrintsOnce() {
        var box = node("cb", "input", text: "", attributes: ["type": "checkbox", "disabled": ""], interactive: true)
        box.content.inputData = DomInputData(type: "checkbox", checked: false)
        let page = [
            node("table", "table", children: ["tr"]), node("tr", "tr", children: ["c1", "c2"]),
            node("c1", "td", text: "One_p Two_p", children: ["o1", "o2"]), textBlock("o1", "p", "One_p"), textBlock("o2", "p", "Two_p"),
            node("c2", "td", text: "Alpha_p Beta_p", children: ["q1", "q2", "q3", "q4"]),
            textBlock("q1", "p", "Alpha_p"), node("q2", "p", text: "S_l", children: ["qa"]), link("qa", "S_l"),
            textBlock("q3", "p", "Beta_p"), node("q4", "p", text: "T_l", children: ["qb"]), link("qb", "T_l"),
            node("ul", "ul", children: ["i1", "i2", "i3"]),
            node("i1", "li", text: "Only_p", children: ["b1"]), textBlock("b1", "p", "Only_p"),
            node("i2", "li", text: "Done_p", children: ["cb", "b2"]), box, textBlock("b2", "p", "Done_p"),
            node("i3", "li", text: "Fruits_p", children: ["b3", "sub"]), textBlock("b3", "p", "Fruits_p"),
            node("sub", "ul", text: "apple_l", children: ["si"]), node("si", "li", text: "apple_l", children: ["ap"]),
            link("ap", "apple_l"),
        ]
        for options in readOptions {
            for nodes in cleanAndNot(page) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [
                    "| One_p Two_p | Alpha_p Beta_p |",
                    "Alpha_p", #"[S_l] {aloha-id="qa" a}"#, "Beta_p", #"[T_l] {aloha-id="qb" a}"#,
                    "- Only_p",
                    "- Done_p", #"  input(checkbox, unchecked) [DISABLED] {aloha-id="cb" input}"#,
                    "- Fruits_p", "  - apple_l", #"    [apple_l] {aloha-id="ap" a}"#,
                ], "\(out)")
            }
        }
    }

    /// A term between lists of links in a cell or an item still prints on a line of its own right
    /// above its list, as every read printed it: `<td><p>Linux:</p><ul><li><a>deb</a></li></ul>
    /// <p>Windows:</p><ul><li><a>msi</a></li></ul></td>` says "Linux: Windows:" in the row, without
    /// the links, and only the lines of the terms say which links each one groups. So do the cell's
    /// own texts between such lists, an index's terms whose `<dd>` holds a list of sections, and a
    /// paragraph after the list in an item. Node shapes from a real read of each.
    @Test func aTermBetweenListsOfLinksPrintsAboveItsList() {
        var own = node("o", "td", text: "Mac_o: Win_o:", children: ["ot1", "ou1", "ot2", "ou2"])
        own.element.childText = "Mac_o: Win_o:"
        let rows = table([
            (name: "get", cell: [
                node("d", "td", text: "Linux_p Windows_p", children: ["p1", "u1", "p2", "u2"]),
                textBlock("p1", "p", "Linux_p"),
                node("u1", "ul", text: "deb_l rpm_l", children: ["l1", "l2"]),
                node("l1", "li", text: "deb_l", children: ["a1"]), link("a1", "deb_l"),
                node("l2", "li", text: "rpm_l", children: ["a2"]), link("a2", "rpm_l"),
                textBlock("p2", "p", "Windows_p"),
                node("u2", "ul", text: "msi_l", children: ["l3"]), node("l3", "li", text: "msi_l", children: ["a3"]), link("a3", "msi_l"),
            ], id: "d"),
            (name: "own", cell: [
                own, textNode("ot1", "Mac_o:"),
                node("ou1", "ul", text: "dmg_l", children: ["ol1"]), node("ol1", "li", text: "dmg_l", children: ["oa1"]), link("oa1", "dmg_l"),
                textNode("ot2", "Win_o:"),
                node("ou2", "ul", text: "exe_l", children: ["ol2"]), node("ol2", "li", text: "exe_l", children: ["oa2"]), link("oa2", "exe_l"),
            ], id: "o"),
        ])
        let terms = "Alpha_t Beta_t"
        let index = [
            node("ul", "ul", children: ["li"]),
            node("li", "li", text: terms, interactive: true, highlighted: false, children: ["lp", "sub"]),
            node("lp", "p", text: "K_l", children: ["la"]), link("la", "K_l"),
            node("sub", "ul", text: terms, children: ["si"]),
            node("si", "li", text: terms, interactive: true, highlighted: false, children: ["dl"]),
            node("dl", "dl", text: terms, children: ["t1", "d1", "t2", "d2"]),
            textBlock("t1", "dt", "Alpha_t"),
            node("d1", "dd", text: "S1_l S2_l", children: ["d1u"]), node("d1u", "ul", text: "S1_l S2_l", children: ["d1a", "d1b"]),
            node("d1a", "li", text: "S1_l", children: ["s1"]), link("s1", "S1_l"),
            node("d1b", "li", text: "S2_l", children: ["s2"]), link("s2", "S2_l"),
            textBlock("t2", "dt", "Beta_t"),
            node("d2", "dd", text: "S3_l", children: ["d2u"]), node("d2u", "ul", text: "S3_l", children: ["d2a"]),
            node("d2a", "li", text: "S3_l", children: ["s3"]), link("s3", "S3_l"),
        ]
        let tail = [
            node("tl", "ul", children: ["ti"]),
            node("ti", "li", text: "Head_p Tail_p", children: ["hp", "hu", "tp"]),
            textBlock("hp", "p", "Head_p"),
            node("hu", "ul", text: "x_l", children: ["hl"]), node("hl", "li", text: "x_l", children: ["xa"]), link("xa", "x_l"),
            textBlock("tp", "p", "Tail_p"),
        ]
        for options in readOptions {
            for nodes in cleanAndNot(rows) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [
                    "| get | Linux_p Windows_p |",
                    "Linux_p", "- deb_l", #"  [deb_l] {aloha-id="a1" a}"#, "- rpm_l", #"  [rpm_l] {aloha-id="a2" a}"#,
                    "Windows_p", "- msi_l", #"  [msi_l] {aloha-id="a3" a}"#,
                    "| own | Mac_o: Win_o: |",
                    "Mac_o:", "- dmg_l", #"  [dmg_l] {aloha-id="oa1" a}"#, "Win_o:", "- exe_l", #"  [exe_l] {aloha-id="oa2" a}"#,
                ], "\(out)")
            }
            for nodes in cleanAndNot(index) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [
                    "- \(terms)", #"[K_l] {aloha-id="la" a}"#, "  - \(terms)",
                    "Alpha_t", "    - S1_l", #"      [S1_l] {aloha-id="s1" a}"#, "    - S2_l", #"      [S2_l] {aloha-id="s2" a}"#,
                    "Beta_t", "    - S3_l", #"      [S3_l] {aloha-id="s3" a}"#,
                ], "\(out)")
            }
            for nodes in cleanAndNot(tail) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == ["- Head_p Tail_p", "Head_p", "  - x_l", #"    [x_l] {aloha-id="xa" a}"#, "Tail_p"], "\(out)")
            }
        }
    }

    /// A paragraph above a list of links, with no word of its cell after the list, still prints in
    /// the row alone: the list stands at the edge of the cell, beside one group. So do paragraphs
    /// between lists of text alone, whose words the row says in the page's order.
    @Test func aParagraphAtTheEdgeOfAListOfLinksOrBetweenListsOfTextPrintsOnce() {
        let rows = table([
            (name: "fruit", cell: [
                node("f", "td", text: "Fruits_p", children: ["fp", "fu"]), textBlock("fp", "p", "Fruits_p"),
                node("fu", "ul", text: "apple_l pear_l", children: ["fl1", "fl2"]),
                node("fl1", "li", text: "apple_l", children: ["fa1"]), link("fa1", "apple_l"),
                node("fl2", "li", text: "pear_l", children: ["fa2"]), link("fa2", "pear_l"),
            ], id: "f"),
            (name: "notes", cell: [
                node("n", "td", text: "Pros_p fast_i Cons_p loud_i", children: ["np1", "nu1", "np2", "nu2"]),
                textBlock("np1", "p", "Pros_p"), node("nu1", "ul", text: "fast_i", children: ["ni1"]), textBlock("ni1", "li", "fast_i"),
                textBlock("np2", "p", "Cons_p"), node("nu2", "ul", text: "loud_i", children: ["ni2"]), textBlock("ni2", "li", "loud_i"),
            ], id: "n"),
        ])
        for options in readOptions {
            for nodes in cleanAndNot(rows) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [
                    "| fruit | Fruits_p |",
                    "- apple_l", #"  [apple_l] {aloha-id="fa1" a}"#, "- pear_l", #"  [pear_l] {aloha-id="fa2" a}"#,
                    "| notes | Pros_p fast_i Cons_p loud_i |", "- fast_i", "- loud_i",
                ], "\(out)")
            }
        }
    }

    /// A term above a list of links at the edge of its cell or item still prints on a line of its
    /// own right above the list, as every read printed it, when something else in the cell prints a
    /// line of its own: a list of text alone, an image, a heading, a code block read as text, an
    /// abbreviation's expansion, a paragraph of signs alone. The links printed right below that
    /// line -- below "- fixed_a", as items of its list -- and nothing said which term heads them.
    /// Paragraphs alone above such a list still print in the row alone, right above it. Node shapes
    /// from a real read of each.
    @Test func aTermBesideALineOfItsOwnPrintsAboveItsListOfLinks() {
        func links(_ id: String, _ texts: [String]) -> [DomNode] {
            [node(id, "ul", text: texts.joined(separator: " "), children: texts.indices.map { "\(id)i\($0)" })]
                + texts.indices.flatMap { [node("\(id)i\($0)", "li", text: texts[$0], children: ["\(id)a\($0)"]), link("\(id)a\($0)", texts[$0])] }
        }
        let rows = table([
            (name: "rel", cell: [
                node("a", "td", text: "Notes_a: fixed_a Get_a:", children: ["ap1", "au1", "ap2", "au2"]),
                textBlock("ap1", "p", "Notes_a:"), node("au1", "ul", text: "fixed_a", children: ["afi"]), textBlock("afi", "li", "fixed_a"),
                textBlock("ap2", "p", "Get_a:"),
            ] + links("au2", ["dmg_a", "zip_a"]), id: "a"),
            (name: "img", cell: [
                node("b", "td", text: "Shot_b pic_b Get_b:", children: ["bp1", "bg", "bp2", "bu"]),
                textBlock("bp1", "p", "Shot_b"), node("bg", "img", text: "pic_b", attributes: ["alt": "pic_b"]),
                textBlock("bp2", "p", "Get_b:"),
            ] + links("bu", ["store_b"]), id: "b"),
            (name: "sec", cell: [
                node("c", "td", text: "Alpha_c Head_c Beta_c", children: ["cp1", "ch", "cp2", "cu"]),
                textBlock("cp1", "p", "Alpha_c"), textBlock("ch", "h4", "Head_c"), textBlock("cp2", "p", "Beta_c"),
            ] + links("cu", ["S_c"]), id: "c"),
            (name: "abbr", cell: [
                node("h", "td", text: "Al_h LN_h Be_h", children: ["hp1", "hp2", "hu"]),
                node("hp1", "p", text: "Al_h LN_h", children: ["ht", "hab"]), textNode("ht", "Al_h", own: true),
                node("hab", "abbr", text: "Long name LN_h", attributes: ["title": "Long name"], children: ["habt"]), textNode("habt", "LN_h"),
                textBlock("hp2", "p", "Be_h"),
            ] + links("hu", ["S_h"]), id: "h"),
            (name: "signs", cell: [
                node("s", "td", text: "Al_s \u{2605}\u{2605} Be_s", children: ["sp1", "sp2", "sp3", "su"]),
                textBlock("sp1", "p", "Al_s"), textBlock("sp2", "p", "\u{2605}\u{2605}"), textBlock("sp3", "p", "Be_s"),
            ] + links("su", ["S_s"]), id: "s"),
            (name: "three", cell: [
                node("g", "td", text: "Alpha_g Beta_g Gamma_g", children: ["gp1", "gp2", "gp3", "gu"]),
                textBlock("gp1", "p", "Alpha_g"), textBlock("gp2", "p", "Beta_g"), textBlock("gp3", "p", "Gamma_g"),
            ] + links("gu", ["S_g"]), id: "g"),
        ])
        // A read without code blocks sends the code block as an element of text, its words in the cell's.
        let code = table([(name: "code", cell: [
            node("d", "td", text: "Install_d: npm i pkg_d Docs_d:", children: ["dp1", "dpre", "dp2", "du"]),
            textBlock("dp1", "p", "Install_d:"), textBlock("dpre", "pre", "npm i pkg_d"), textBlock("dp2", "p", "Docs_d:"),
        ] + links("du", ["guide_d"]), id: "d")])
        let items = [
            node("ul", "ul", children: ["e0", "e"]), textBlock("e0", "li", "Lead_e"),
            node("e", "li", text: "No_e fx_e As_e", children: ["ep1", "eu1", "ep2", "eu2"]),
            textBlock("ep1", "p", "No_e"), node("eu1", "ul", text: "fx_e", children: ["ei"]), textBlock("ei", "li", "fx_e"),
            textBlock("ep2", "p", "As_e"),
        ] + links("eu2", ["dm_e"]) + [
            node("ul2", "ul", children: ["f0", "f"]), textBlock("f0", "li", "Lead_f"),
            node("f", "li", text: "Rq_f mc_f Gt_f", children: ["fdl"]),
            node("fdl", "dl", text: "Rq_f mc_f Gt_f", children: ["ft1", "fd1", "ft2", "fd2"]),
            textBlock("ft1", "dt", "Rq_f"), node("fd1", "dd", text: "mc_f", children: ["fu1"]),
            node("fu1", "ul", text: "mc_f", children: ["fi"]), textBlock("fi", "li", "mc_f"),
            textBlock("ft2", "dt", "Gt_f"), node("fd2", "dd", text: "dg_f", children: ["fu2"]),
        ] + links("fu2", ["dg_f"])
        for options in readOptions {
            for nodes in cleanAndNot(rows) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [
                    "| rel | Notes_a: fixed_a Get_a: |", "Notes_a:", "- fixed_a",
                    "Get_a:", "- dmg_a", #"  [dmg_a] {aloha-id="au2a0" a}"#, "- zip_a", #"  [zip_a] {aloha-id="au2a1" a}"#,
                    "| img | Shot_b pic_b Get_b: |", "Shot_b", "![pic_b]", "Get_b:", "- store_b", #"  [store_b] {aloha-id="bua0" a}"#,
                    "| sec | Alpha_c Head_c Beta_c |", "Alpha_c", "#### Head_c", "Beta_c", "- S_c", #"  [S_c] {aloha-id="cua0" a}"#,
                    "| abbr | Al_h LN_h Be_h |", "LN_h (Long name)", "Be_h", "- S_h", #"  [S_h] {aloha-id="hua0" a}"#,
                    "| signs | Al_s \u{2605}\u{2605} Be_s |", "Al_s", "\u{2605}\u{2605}", "Be_s", "- S_s", #"  [S_s] {aloha-id="sua0" a}"#,
                    "| three | Alpha_g Beta_g Gamma_g |", "- S_g", #"  [S_g] {aloha-id="gua0" a}"#,
                ], "\(out)")
            }
            for nodes in cleanAndNot(items) {
                let out = serializeFullMarkdown(nodes, options)
                #expect(lines(out) == [
                    "- Lead_e", "- No_e fx_e As_e", "No_e", "  - fx_e", "As_e", "  - dm_e", #"    [dm_e] {aloha-id="eu2a0" a}"#,
                    "- Lead_f", "- Rq_f mc_f Gt_f", "Rq_f", "  - mc_f", "Gt_f", "  - dg_f", #"    [dg_f] {aloha-id="fu2a0" a}"#,
                ], "\(out)")
            }
        }
        for nodes in cleanAndNot(code) {
            let out = serializeFullMarkdown(nodes, DomSerializeOptions())
            #expect(lines(out) == [
                "| code | Install_d: npm i pkg_d Docs_d: |", "Install_d:", "npm i pkg_d", "Docs_d:", "- guide_d",
                #"  [guide_d] {aloha-id="dua0" a}"#,
            ], "\(out)")
        }
    }

    /// A bracket that opens, which the page sets right against what follows it (`aloha-opens`), takes
    /// no space after it in a line built from the nodes under an element -- a heading's, a
    /// paragraph's -- as punctuation that closes takes none before it: `<h2>Head (<code>x</code>).
    /// </h2>` read "## Head ( x).". A space the page sets after it stays, and a bracket that opens a
    /// text keeps the space before it. A cell or an item whose text is one link reads its text as
    /// the page sets it (`aloha-shown`), as the link's line does.
    @Test func anOpeningBracketTakesNoSpaceAfterIt() {
        /// A text node, ending with a bracket the page sets right against what follows it or not.
        func text(_ id: String, _ value: String, opens: Bool = false) -> DomNode {
            DomNode(id: id, nodeType: "TEXT_NODE",
                    element: DomElement(tagName: "text", attributes: opens ? ["aloha-opens": "1"] : [:], textContent: value),
                    content: DomContent(comprehensiveText: ""))
        }
        let heading = [
            node("h", "h2", text: "Head ( head_c ).", children: ["h1", "hc", "h2"]),
            text("h1", "Head (", opens: true), node("hc", "code", text: "head_c", children: ["hct"]), textNode("hct", "head_c"),
            textNode("h2", ")."),
        ]
        let paragraph = [
            node("p", "p", text: "Para [ em_w ] end. Call fn_c (args) now", children: ["p1", "pe", "p2", "pc", "p3"]),
            text("p1", "Para [", opens: true), node("pe", "em", text: "em_w", children: ["pet"]), textNode("pet", "em_w"),
            textNode("p2", "] end. Call"), node("pc", "code", text: "fn_c", children: ["pct"]), textNode("pct", "fn_c"),
            textNode("p3", "(args) now"),
        ]
        let spaced = [
            node("p", "p", text: "Pad ( pad_c ) end", children: ["s1", "sc", "s2"]),
            text("s1", "Pad ("), node("sc", "code", text: "pad_c", children: ["sct"]), textNode("sct", "pad_c"), textNode("s2", ") end"),
        ]
        let rows = table([(name: "link", cell: [
            node("d", "td", text: "Cell ( cell_c )", attributes: ["aloha-shown": "Cell (cell_c)"], children: ["da"]),
            node("da", "a", text: "Cell (cell_c)", attributes: ["href": "#c"], interactive: true),
        ], id: "d")])
        let item = [
            node("ul", "ul", children: ["li"]),
            node("li", "li", text: "Item item_c .", attributes: ["aloha-shown": "Item item_c."], children: ["la"]),
            node("la", "a", text: "Item item_c.", attributes: ["href": "#i"], interactive: true),
        ]
        for options in readOptions {
            var out = serializeFullMarkdown(heading, options)
            #expect(lines(out) == ["## Head (head_c)."], "\(out)")
            out = serializeFullMarkdown(paragraph, options)
            #expect(lines(out) == ["Para [em_w] end. Call fn_c (args) now"], "\(out)")
            out = serializeFullMarkdown(spaced, options)
            #expect(lines(out) == ["Pad ( pad_c) end"], "\(out)")
            out = serializeFullMarkdown(rows, options)
            #expect(lines(out) == ["| link | Cell (cell_c) |", #"[Cell (cell_c)] {aloha-id="da" a}"#], "\(out)")
            out = serializeFullMarkdown(item, options)
            #expect(lines(out) == ["- Item item_c.", #"  [Item item_c.] {aloha-id="la" a}"#], "\(out)")
        }
    }
}

#if canImport(JavaScriptCore)
import JavaScriptCore

/// The parts of an element's text the walker keeps (`keptTextParts`, sliced out of the shipped
/// walker): a link's title that says the words its text says without its inline code or its
/// formatting -- `<a title="the API">the <code>fetch</code> API</a>` -- names it once, by its text.
@Suite struct KeptTextPartsTests {
    private func kept(_ parts: [String], newWords: Bool, plain: String, under: String = "") -> [String] {
        let source = sliceJSFunction(named: "keptTextParts", from: buildAgentDomTreeScript(highlight: false, focusInteractive: true))
        guard let context = JSContext(), !source.isEmpty else { return [] }
        context.exceptionHandler = { _, exception in Issue.record("JS exception: \(exception?.toString() ?? "unknown")") }
        context.evaluateScript("const keptTextParts = \(source);")
        context.setObject(parts, forKeyedSubscript: "parts" as NSString)
        context.setObject(plain, forKeyedSubscript: "plain" as NSString)
        context.setObject(under, forKeyedSubscript: "under" as NSString)
        let value = context.evaluateScript("JSON.stringify(keptTextParts(parts, \(newWords), plain, under))")
        let json = value?.toString() ?? "[]"
        return (try? JSONDecoder().decode([String].self, from: Data(json.utf8))) ?? []
    }

    @Test func aTitleThatSaysTheTextWithoutItsCodeNamesItOnce() {
        #expect(kept(["the API", "the fetch API"], newWords: true, plain: "the API") == ["the fetch API"])
        #expect(kept(["Foo baz", "Foo bar baz"], newWords: true, plain: "Foo baz") == ["Foo bar baz"])
        #expect(kept(["Quux x07 series", "Quux x07 Gamma series"], newWords: true, plain: "Quux x07 series")
            == ["Quux x07 Gamma series"])
        // A title that says other words, or the read's words with more beside them, stays.
        #expect(kept(["Read the docs", "the fetch API"], newWords: true, plain: "Read the docs the API")
            == ["Read the docs", "the fetch API"])
        #expect(kept(["the API", "the fetch API"], newWords: true, plain: "the API now") == ["the API", "the fetch API"])
        // Beside a name the page gives it too, the title says the text under it as a plain read has
        // it, not its whole text.
        #expect(kept(["Described_x15", "the API x15", "the fetch_x15 API x15"], newWords: true,
                     plain: "Described_x15 the API x15", under: "the API x15") == ["Described_x15", "the fetch_x15 API x15"])
        // Beside a name the page gives it too, with words under it a plain read skips (spans that
        // take the link's pointer cursor), the title says the plain read after that name.
        #expect(kept(["Desc_x17 words_x17", "the API_x17", "the fetch_x17 API_x17"], newWords: true,
                     plain: "Desc_x17 words_x17 the API_x17", under: "") == ["Desc_x17 words_x17", "the fetch_x17 API_x17"])
        #expect(kept(["Section_x18 heading_x18", "Read mc_x18 more_x18", "Read more_x18"], newWords: true,
                     plain: "Section_x18 heading_x18 Read more_x18", under: "") == ["Section_x18 heading_x18", "Read mc_x18 more_x18"])
        // A title the plain read does not say whole after that name stays.
        #expect(kept(["Desc_x19", "the API_x19", "the fetch_x19 API_x19"], newWords: true, plain: "Desc_x19 the API_x19 now_x19", under: "")
            == ["Desc_x19", "the API_x19", "the fetch_x19 API_x19"])
        #expect(kept(["Desc_x20", "the API_x20", "the fetch_x20 API_x20"], newWords: true, plain: "Other_x20 the API_x20", under: "")
            == ["Desc_x20", "the API_x20", "the fetch_x20 API_x20"])
        // Every read's own: a part another part holds goes, nothing else.
        #expect(kept(["the API", "the fetch API"], newWords: false, plain: "") == ["the API", "the fetch API"])
        #expect(kept(["Docs", "x Docs"], newWords: false, plain: "") == ["x Docs"])
    }
}
#endif

/// `count` words: `prefix` and a number of three digits.
private func ownWords(_ prefix: String, _ count: Int) -> String {
    (0..<count).map { prefix + String(format: "%03d", $0) }.joined(separator: " ")
}

/// The words `before` printed more times than `now` does, lowercased: its ids, the cut's marker
/// and the parts of words beside it aside.
private func lostWords(_ before: String, _ now: String) -> Set<String> {
    func words(_ out: String) -> [String: Int] {
        let bare = out.replacingOccurrences(of: #"\{aloha-id="[^"]*" [a-z0-9]+\}"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\w*\.\.\. \[content truncated, \d+ chars hidden\] \.\.\.\w*"#, with: " ", options: .regularExpression)
        var counts: [String: Int] = [:]
        let pattern = try! NSRegularExpression(pattern: #"\w+"#)
        for match in pattern.matches(in: bare, range: NSRange(bare.startIndex..., in: bare)) {
            counts[String(bare[Range(match.range, in: bare)!]).lowercased(), default: 0] += 1
        }
        return counts
    }
    let was = words(before), now = words(now)
    return Set(was.filter { now[$0.key, default: 0] < $0.value }.keys)
}
