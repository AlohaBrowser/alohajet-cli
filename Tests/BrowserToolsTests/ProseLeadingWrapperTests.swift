import Foundation
import Testing
import CDP
import ToolABI
@testable import BrowserTools

// A PROMOTED TEXT WRAPPER THAT OPENS A PROSE BLOCK PRINTS ABOVE THE BLOCK, NOT BELOW IT.
//
// The walker promotes a `<span>` carrying more than 15 characters to "interactive", so it reads
// back as a `[label] {aloha-id … span}` line of its own; `proseLine` leaves such a wrapper out of
// the block's sentence and the walker prints it. It used to print it AFTER the block, so in a
// reference manual
//
//     <p><span class="versionmodified">Changed in version 2.4: </span>The copy is now ...</p>
//
// read as the paragraph, then `[Changed in version 2.4:]` directly above the NEXT entry's
// signature -- and an agent took the note for that entry's. A wrapper with nothing of the line
// before it now prints first. Only the order moves: every line is the one printed before. A
// heading's line never moves (a section starts at it), and a control or a note at the END of a
// block stays below it however its words compare with the block's.

private func node(
    _ id: String, _ tag: String,
    text: String? = nil,
    comprehensive: String? = nil,
    ownText: String? = nil,
    attributes: [String: String] = [:],
    nodeType: String? = nil,
    interactive: Bool = false,
    children: [String] = []
) -> DomNode {
    DomNode(
        id: id,
        nodeType: nodeType,
        element: DomElement(tagName: tag, attributes: attributes, textContent: text, childText: ownText),
        content: DomContent(comprehensiveText: comprehensive ?? text),
        interactivity: DomInteractivity(isInteractive: interactive, isHighlighted: interactive, isTopElement: interactive),
        positioning: DomPositioning(distanceToViewportBorder: 0, isInViewport: true, isVisible: true),
        children: children)
}

private func textNode(_ id: String, _ text: String) -> DomNode {
    node(id, "text", text: text, nodeType: "TEXT_NODE")
}

/// A promoted wrapper as the live walker reports one: highlighted and on top, its text on the
/// element itself and no text-node children.
private func wrapper(_ id: String, _ text: String) -> DomNode {
    node(id, "span", text: text, interactive: true)
}

/// A clickable `<span>` as the live walker reports one: a wrapper that carries the attributes
/// making it a control.
private func control(_ id: String, _ text: String, role: String) -> DomNode {
    node(id, "span", text: text, attributes: ["role": role, "tabindex": "0"], interactive: true)
}

private func lines(_ out: String) -> [String] {
    out.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
}

@Suite struct ProseLeadingWrapperTests {

    /// Two entries of a reference manual: the version note of the first stays with the first.
    @Test func aLeadingNotePrintsAboveItsParagraphNotAboveTheNextEntry() {
        let nodes = [
            node("body", "body", children: ["dl1", "dl2"]),
            node("dl1", "dl", children: ["dt1", "dd1"]),
            node("dt1", "dt", children: ["dt1t"]), textNode("dt1t", "frob(value)"),
            node("dd1", "dd", children: ["p1", "note"]),
            node("p1", "p", children: ["p1t"]), textNode("p1t", "Return a frobbed copy of value."),
            node("note", "div", children: ["p2"]),
            node("p2", "p", comprehensive: "Changed in version 2.4: The copy is now made on every call.",
                 children: ["vm", "p2t"]),
            wrapper("vm", "Changed in version 2.4:"),
            textNode("p2t", "The copy is now made on every call."),
            node("dl2", "dl", children: ["dt2", "dd2"]),
            node("dt2", "dt", children: ["dt2t"]), textNode("dt2t", "widen(value)"),
            node("dd2", "dd", children: ["p3"]),
            node("p3", "p", children: ["p3t"]), textNode("p3t", "Return value widened."),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            "frob(value)",
            "Return a frobbed copy of value.",
            #"[Changed in version 2.4:] {aloha-id="vm" span}"#,
            "The copy is now made on every call.",
            "widen(value)",
            "Return value widened.",
        ])
    }

    /// Text before the wrapper: it is not leading, and stays where it was, below the line.
    @Test func aWrapperAfterTextStaysBelowTheLine() {
        let nodes = [
            node("p", "p", children: ["t1", "w", "t2"]),
            textNode("t1", "Plain words come first"),
            wrapper("w", "and a long promoted wrapper"),
            textNode("t2", "then the rest."),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            "Plain words come first then the rest.",
            #"[and a long promoted wrapper] {aloha-id="w" span}"#,
        ])
    }

    /// An inline link is a part of the line too: a wrapper after it is not leading.
    @Test func aWrapperAfterAnInlineLinkStaysBelowTheLine() {
        let nodes = [
            node("p", "p", children: ["a", "w", "t"]),
            node("a", "a", text: "Settings", interactive: true),
            wrapper("w", "a long promoted wrapper"),
            textNode("t", "explains the rest."),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            #"[Settings] {aloha-id="a" a} explains the rest."#,
            #"[a long promoted wrapper] {aloha-id="w" span}"#,
        ])
    }

    /// Two wrappers before any text: both print above the line, in document order. Children
    /// that add nothing to the line (an empty text node) do not stop a wrapper from leading.
    @Test func twoLeadingWrappersPrintAboveTheLineInOrder() {
        let nodes = [
            node("p", "p", children: ["blank", "w1", "w2", "t"]),
            textNode("blank", "  "),
            wrapper("w1", "Deprecated since version 3.1:"),
            wrapper("w2", "Use the newer helper instead."),
            textNode("t", "This helper will be removed."),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            #"[Deprecated since version 3.1:] {aloha-id="w1" span}"#,
            #"[Use the newer helper instead.] {aloha-id="w2" span}"#,
            "This helper will be removed.",
        ])
    }

    // A HEADING NEVER MOVES ITS LINE. The outline, page_read and page_grep start a section at
    // its heading line, so a wrapper printed above a heading would fall into the section before.

    /// A promoted wrapper opening a heading prints below the heading line, as it always did.
    @Test func aWrapperOpeningAHeadingStaysBelowIt() {
        let nodes = [
            node("h", "h3", children: ["w", "t"]),
            wrapper("w", "Section number eleven"),
            textNode("t", "Limits"),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            "### Limits",
            #"[Section number eleven] {aloha-id="w" span}"#,
        ])
    }

    /// A section's hide toggle opening its heading, as the live walker reports it: the toggle
    /// stays in the heading's section, not the one before.
    @Test func aToggleOpeningAHeadingStaysInTheHeadingsSection() throws {
        let nodes = [
            node("body", "body", children: ["h1", "intro", "h2", "after"]),
            node("h1", "h1", text: "Guide", ownText: "Guide"),
            node("intro", "p", text: "Intro paragraph of the guide.", ownText: "Intro paragraph of the guide."),
            node("h2", "h2", text: "Install now", ownText: "Install now", children: ["hide", "t1", "code", "t2"]),
            control("hide", "Hide", role: "button"),
            textNode("t1", "Install"),
            node("code", "code", children: ["ct"]), textNode("ct", "pkg"),
            textNode("t2", "now"),
            node("after", "p", text: "Install section body.", ownText: "Install section body."),
        ]
        let out = lines(serializeFullMarkdown(nodes))
        #expect(out == [
            "# Guide",
            "Intro paragraph of the guide.",
            "## Install pkg now",
            #"[Hide] {aloha-id="hide" span}"#,
            "Install section body.",
        ])
        let structure = PageStructure(lines: out)
        let section = try #require(structure.section(containing: 4))
        #expect(section.line == 3)
    }

    /// A heading whose title word sits in a span with a tooltip, then a permalink: the line of
    /// the span -- the tooltip and the heading's own title word -- stays in the heading's section.
    @Test func aTitledSpanBeforeAPermalinkStaysInTheHeadingsSection() throws {
        let nodes = [
            node("body", "body", children: ["p1", "h", "p2"]),
            node("p1", "p", text: "Opening paragraph of the page.", ownText: "Opening paragraph of the page."),
            node("h", "h2", text: "API", children: ["w", "a"]),
            node("w", "span", text: "Long tooltip text for heading API", ownText: "API", interactive: true),
            node("a", "a", text: "\u{00B6}", ownText: "\u{00B6}", attributes: ["class": "headerlink", "href": "#api"],
                 interactive: true),
            node("p2", "p", text: "Closing paragraph of the page.", ownText: "Closing paragraph of the page."),
        ]
        let out = lines(serializeFullMarkdown(nodes))
        #expect(out == [
            "Opening paragraph of the page.",
            #"## [\#u{00B6}] {aloha-id="a" a}"#,
            #"[Long tooltip text for heading API] {aloha-id="w" span}"#,
            "Closing paragraph of the page.",
        ])
        let structure = PageStructure(lines: out)
        let section = try #require(structure.section(containing: 3))
        #expect(section.line == 2)
        #expect(section.endLine == 4)
    }

    /// A block whose only content is the wrapper has no line of its own to go below: it reads
    /// from its own text as before, and the walker's dedup still drops the repeated label.
    @Test func aBlockHoldingOnlyTheWrapperIsUnchanged() {
        let nodes = [
            node("p", "p", comprehensive: "Added in version 3.8.", children: ["w"]),
            wrapper("w", "Added in version 3.8."),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == ["Added in version 3.8."])
    }

    // A PARAGRAPH READ FROM ITS OWN TEXT. The walker drops a paragraph's one text node when it
    // repeats the paragraph's text, so `<p><span>Changed in version 2.4: </span>The copy ...</p>`
    // reaches the serializer as the `<p>` (its text: the note, then the sentence) holding only the
    // wrapper. The line is that text; the wrapper opens it when the text starts with its words.

    @Test func aNoteOverAParagraphReadFromItsOwnTextPrintsAboveIt() {
        let nodes = [
            node("p", "p", comprehensive: "Changed in version 2.4: The copy is now made on every call.",
                 ownText: "The copy is now made on every call.", children: ["vm"]),
            wrapper("vm", "Changed in version 2.4:"),
            node("next", "dt", children: ["nt"]), textNode("nt", "widen(value)"),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            #"[Changed in version 2.4:] {aloha-id="vm" span}"#,
            "Changed in version 2.4: The copy is now made on every call.",
            "widen(value)",
        ])
    }

    /// The same, the wrapper under inline formatting: the walker reaches it there too.
    @Test func aNoteUnderInlineFormattingOverItsOwnTextPrintsAboveIt() {
        let nodes = [
            node("p", "p", comprehensive: "Changed in version 3.7: Plain sentence.", ownText: "Plain sentence.",
                 children: ["b"]),
            node("b", "strong", children: ["vm"]),
            wrapper("vm", "Changed in version 3.7:"),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            #"[Changed in version 3.7:] {aloha-id="vm" span}"#,
            "Changed in version 3.7: Plain sentence.",
        ])
    }

    /// A wrapper the text does not START with stays below, as does every wrapper after it.
    @Test func aTrailingWrapperInABlockReadFromItsOwnTextStaysBelow() {
        let nodes = [
            node("p", "p", comprehensive: "Changed in version 3.7: Plain sentence. Removed in version 3.9: twice",
                 children: ["w1", "w2"]),
            wrapper("w1", "Changed in version 3.7:"),
            wrapper("w2", "Removed in version 3.9: twice"),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            #"[Changed in version 3.7:] {aloha-id="w1" span}"#,
            "Changed in version 3.7: Plain sentence. Removed in version 3.9: twice",
            #"[Removed in version 3.9: twice] {aloha-id="w2" span}"#,
        ])
    }

    // WHAT COMES AT THE END OF A BLOCK READ FROM ITS OWN TEXT STAYS BELOW IT. The collector
    // leaves a control's words out of its block's text, so a text that starts with a control's
    // label starts with the block's own words, not the control; and a note repeating the words
    // that open the paragraph matches its start as well as its end. Each block below is as the
    // live walker reports it: its one text node dropped, the control or note its only child.

    /// A "Read more" button after a paragraph that opens with "Read more".
    @Test func aTrailingButtonRepeatingTheOpeningWordsStaysBelow() {
        let nodes = [
            node("body", "body", children: ["p", "next"]),
            node("p", "p", text: "Read more about the return policy before you order.",
                 ownText: "Read more about the return policy before you order.", children: ["more"]),
            control("more", "Read more", role: "button"),
            node("next", "p", text: "Next paragraph.", ownText: "Next paragraph."),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            "Read more about the return policy before you order.",
            #"[Read more] {aloha-id="more" span}"#,
            "Next paragraph.",
        ])
    }

    /// A clickable span with a link role, after a paragraph that opens with its label.
    @Test func aTrailingLinkRoleSpanRepeatingTheOpeningWordsStaysBelow() {
        let nodes = [
            node("body", "body", children: ["p", "next"]),
            node("p", "p", text: "Show details for this order below.",
                 ownText: "Show details for this order below.", children: ["show"]),
            control("show", "Show details", role: "link"),
            node("next", "p", text: "Next paragraph.", ownText: "Next paragraph."),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            "Show details for this order below.",
            #"[Show details] {aloha-id="show" span}"#,
            "Next paragraph.",
        ])
    }

    /// A copy button at the end of a term, after words that open with its label.
    @Test func aTrailingCopyButtonInATermStaysBelowIt() {
        let nodes = [
            node("dl", "dl", children: ["dt", "dd"]),
            node("dt", "dt", text: "Copy the command to install it.", ownText: "Copy the command to install it.",
                 children: ["copy"]),
            control("copy", "Copy", role: "button"),
            node("dd", "dd", text: "Definition here.", ownText: "Definition here."),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            "Copy the command to install it.",
            #"[Copy] {aloha-id="copy" span}"#,
            "Definition here.",
        ])
    }

    /// A promoted note at the end of a paragraph that opens with the same words: they are in
    /// the text twice, so the start says nothing of where the note stands. That alone keeps it
    /// below, the block's own text unknown as well.
    @Test func aTrailingNoteRepeatingTheOpeningWordsStaysBelow() {
        for ownText in ["Changed in version 2.4: see the note.", nil] {
            let nodes = [
                node("body", "body", children: ["p", "next"]),
                node("p", "p", text: "Changed in version 2.4: see the note. Changed in version 2.4:",
                     ownText: ownText, children: ["vm"]),
                wrapper("vm", "Changed in version 2.4:"),
                node("next", "p", text: "Last paragraph.", ownText: "Last paragraph."),
            ]
            #expect(lines(serializeFullMarkdown(nodes)) == [
                "Changed in version 2.4: see the note. Changed in version 2.4:",
                #"[Changed in version 2.4:] {aloha-id="vm" span}"#,
                "Last paragraph.",
            ])
        }
    }

    /// A control the walker sent no attribute for (its handler set from script): the block's own
    /// text starts with its label, so the label is not taken for the control's.
    @Test func aTrailingControlWithNoAttributeStaysBelow() {
        let nodes = [
            node("body", "body", children: ["p", "next"]),
            node("p", "p", text: "Read more about the return policy before you order.",
                 ownText: "Read more about the return policy before you order.", children: ["more"]),
            node("more", "span", text: "Read more about the return policy", interactive: true),
            node("next", "p", text: "Next paragraph.", ownText: "Next paragraph."),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            "Read more about the return policy before you order.",
            #"[Read more about the return policy] {aloha-id="more" span}"#,
            "Next paragraph.",
        ])
    }

    /// A control's attributes keep it below on their own, where the block's own text is not
    /// known: a role, a `tabindex`, or a tag the walker never promotes for its text.
    @Test func aControlStaysBelowByItsAttributesAlone() {
        for more in [
            control("more", "Read more of the policy", role: "button"),
            node("more", "span", text: "Read more of the policy", attributes: ["tabindex": "-1"], interactive: true),
            node("more", "div", text: "Read more of the policy", interactive: true),
        ] {
            let nodes = [
                node("p", "p", text: "Read more of the policy before you order.", children: ["more"]),
                more,
            ]
            #expect(lines(serializeFullMarkdown(nodes)) == [
                "Read more of the policy before you order.",
                #"[Read more of the policy] {aloha-id="more" \#(more.element.tagName)}"#,
            ])
        }
    }

    /// A wrapper that IS the whole block: its label is dropped as a repeat of the line and only
    /// what is inside it prints -- words that come after the line's first ones -- so nothing moves.
    @Test func aWrapperThatIsTheWholeBlockLeavesItsInsideBelowTheLine() {
        let nodes = [
            node("cap", "figcaption", comprehensive: "Source of this chart:", children: ["w"]),
            node("w", "span", text: "Source of this chart:", interactive: true, children: ["a"]),
            node("a", "a", text: "the survey", interactive: true),
        ]
        #expect(lines(serializeFullMarkdown(nodes)) == [
            "Source of this chart:",
            #"[the survey] {aloha-id="a" a}"#,
        ])
    }
}

// MARK: - The same shape in a real headless Chromium

private nonisolated let leadingWrapperBrowserIsAvailable = ChromeLauncher().isAvailable
private nonisolated let leadingWrapperBrowserIsRequired = ProcessInfo.processInfo.environment["ALOHAJET_REQUIRE_BROWSER"] == "1"

/// A reference manual's three entries, the first two ending in a version note as such pages mark
/// it up: one over a plain sentence, one over a sentence holding a link.
private let referenceHTML = """
<!doctype html><html><head><meta charset="utf-8"><title>Reference</title></head><body>
<h1>Built-in helpers</h1>
<dl class="function"><dt id="frob"><span class="name">frob</span>(<em>value</em>)</dt>
<dd><p>Return a frobbed copy of value.</p>
<div class="versionchanged"><p><span class="versionmodified changed">Changed in version 2.4: </span>The copy is now made on every call, so changes to it never reach the caller.</p></div>
</dd></dl>
<dl class="function"><dt id="widen"><span class="name">widen</span>(<em>value</em>)</dt>
<dd><p>Return value widened to the next size.</p>
<div class="versionchanged"><p><span class="versionmodified changed">Changed in version 3.1: </span>As described in <a href="#sizes">the size table</a>, a value already at the largest size is returned unchanged.</p></div>
</dd></dl>
<dl class="function"><dt id="narrow"><span class="name">narrow</span>(<em>value</em>)</dt>
<dd><p>Return value narrowed to the previous size.</p></dd></dl>
</body></html>
"""

/// A help page with what must NOT move: a toggle and a titled span opening headings, a button
/// and a note at the end of paragraphs that open with the same words -- and one note that opens
/// its paragraph, which still does.
private let staysBelowHTML = """
<!doctype html><html><head><meta charset="utf-8"><title>Help</title></head><body>
<h1>Store help</h1>
<p>Intro paragraph of the help page.</p>
<h2><span role="button" tabindex="0">Hide</span>Returns <code>policy</code> details</h2>
<p>Read more about the return policy before you order.<span role="button" tabindex="0">Read more</span></p>
<p>Changed in version 2.4: refunds take five days.<span class="note">Changed in version 2.4:</span></p>
<h2><span class="title" title="Delivery times and carriers">Shipping</span> <a class="headerlink" href="#ship">&#182;</a></h2>
<p><span class="note">Changed in version 3.1: </span>Orders now ship on the next working day.</p>
<p>Last paragraph of the page.</p>
</body></html>
"""

@Suite("end to end, real browser: a leading note prints above its paragraph", .serialized,
       .enabled(if: leadingWrapperBrowserIsAvailable || leadingWrapperBrowserIsRequired))
struct RealBrowserProseLeadingWrapperTests {

    @Test func eachVersionNoteIsReadWithItsOwnEntry() async throws {
        try #require(leadingWrapperBrowserIsAvailable)
        let server = LocalPageServer(html: referenceHTML)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            let page = opened.output
            let all = page.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            func index(_ what: String, _ test: (String) -> Bool) throws -> Int {
                let found = all.indices.filter { test(all[$0]) }
                #expect(found.count == 1, "\(what) is not on exactly one line:\n\(page)")
                let first = found.first
                return try #require(first, "\(what) is missing:\n\(page)")
            }
            // A plain sentence: the walk keeps only the note, and the paragraph reads from its own text.
            let firstNote = try index("the first note") { $0.hasPrefix("[Changed in version 2.4:] {aloha-id=") && $0.hasSuffix(" span}") }
            let firstParagraph = try index("the first paragraph") { $0.contains("The copy is now made on every call") }
            let secondEntry = try index("the second entry") { $0.hasPrefix("widen") }
            #expect(firstNote + 1 == firstParagraph, "the note does not open its paragraph:\n\(page)")
            #expect(firstParagraph < secondEntry, "\(page)")
            // A sentence holding a link: the paragraph is built from its parts.
            let secondNote = try index("the second note") { $0.hasPrefix("[Changed in version 3.1:] {aloha-id=") && $0.hasSuffix(" span}") }
            let secondParagraph = try index("the second paragraph") { $0.hasPrefix("As described in [the size table] {aloha-id=") }
            let thirdEntry = try index("the third entry") { $0.hasPrefix("narrow") }
            #expect(secondEntry < secondNote, "\(page)")
            #expect(secondNote + 1 == secondParagraph, "the note does not open its paragraph:\n\(page)")
            #expect(secondParagraph < thirdEntry, "\(page)")
        }
    }

    @Test func aHeadingsWrappersAndATrailingControlStayBelow() async throws {
        try #require(leadingWrapperBrowserIsAvailable)
        let server = LocalPageServer(html: staysBelowHTML)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            let page = opened.output
            let all = page.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            func index(_ what: String, _ test: (String) -> Bool) throws -> Int {
                let found = all.indices.filter { test(all[$0]) }
                #expect(found.count == 1, "\(what) is not on exactly one line:\n\(page)")
                let first = found.first
                return try #require(first, "\(what) is missing:\n\(page)")
            }
            func control(_ label: String) -> (String) -> Bool {
                { $0.hasPrefix("[\(label)] {aloha-id=") && $0.hasSuffix(" span}") }
            }
            // A toggle opening a heading: below the heading, inside its section.
            let intro = try index("the intro") { $0 == "Intro paragraph of the help page." }
            let returns = try index("the returns heading") { $0 == "## Returns policy details" }
            let hide = try index("the hide toggle", control("Hide"))
            #expect(intro < returns && returns < hide, "\(page)")
            // A button after a paragraph that opens with its label: below the paragraph.
            let readParagraph = try index("the return paragraph") { $0 == "Read more about the return policy before you order." }
            let readMore = try index("the read more button", control("Read more"))
            #expect(hide < readParagraph && readParagraph + 1 == readMore, "\(page)")
            // A note after a paragraph that opens with its words: below the paragraph.
            let refunds = try index("the refunds paragraph") { $0.hasPrefix("Changed in version 2.4: refunds take five days.") }
            let refundsNote = try index("the refunds note", control("Changed in version 2.4:"))
            #expect(readMore < refunds && refunds + 1 == refundsNote, "\(page)")
            // A titled span holding the heading's title word: below the heading line.
            let shipping = try index("the shipping heading") { $0.hasPrefix("## [\u{00B6}] {aloha-id=") }
            let shippingTitle = try index("the shipping title") { $0.hasPrefix("[Delivery times and carriers Shipping] {aloha-id=") }
            #expect(refundsNote < shipping && shipping + 1 == shippingTitle, "\(page)")
            // A note that opens its paragraph still prints above it.
            let shipNote = try index("the shipping note", control("Changed in version 3.1:"))
            let shipParagraph = try index("the shipping paragraph") { $0.hasPrefix("Changed in version 3.1: Orders now ship") }
            let last = try index("the last paragraph") { $0 == "Last paragraph of the page." }
            #expect(shippingTitle < shipNote && shipNote + 1 == shipParagraph && shipParagraph < last, "\(page)")
        }
    }
}
