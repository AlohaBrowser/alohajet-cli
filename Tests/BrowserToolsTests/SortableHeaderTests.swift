import Testing
import Foundation
@testable import BrowserTools

// SORTABLE COLUMN HEADERS (`ALOHAJET_SORTABLE_HEADERS`), the serializer half. OM2W run
// 49320408720 ("the nearest vet within 50 miles of 75228") failed on AKC VetNet because its
// results table's "Distance" header -- a bare `<th>` with an Angular click listener and a sort
// icon -- read as plain text, `| Name ascending | Information | Distance indicator |`, the words
// being the icons' `alt`s: nothing to click, and Name stayed the sort the judge saw. The walker
// (flag on) marks the header's click target `aloha-sort` with its state and its name; here that
// mark reads in the header row with the id, and without it nothing changes. The walker half, in
// a real Chromium: `RealBrowserSortableHeaderTests`.

private func node(
    _ id: String,
    tag: String,
    attributes: [String: String] = [:],
    text: String? = nil,
    nodeType: String? = nil,
    kept: Bool = false,
    children: [String] = []
) -> DomNode {
    DomNode(
        id: id,
        nodeType: nodeType,
        element: DomElement(tagName: tag, attributes: attributes, textContent: text),
        content: DomContent(comprehensiveText: text),
        interactivity: kept ? DomInteractivity(isInteractive: true, isHighlighted: true, isTopElement: true) : DomInteractivity(),
        positioning: DomPositioning(distanceToViewportBorder: 0, isInViewport: true, isVisible: true),
        children: children
    )
}

private func sorted(_ state: String, _ label: String) -> [String: String] {
    ["aloha-sort": state, "aloha-sort-label": label]
}

@Suite struct SortableHeaderTests {

    /// The VetNet row as the walker hands it over with the flag on: Name is the sort in force,
    /// Distance can be sorted by, Information is a plain header and gets no id.
    @Test func theVetNetHeaderRowReadsWithIdsAndTheSortInForce() {
        let table = node("t", tag: "table", children: ["hr", "r1"])
        let hr = node("hr", tag: "tr", children: ["thName", "thInfo", "thDist"])
        let thName = node("thName", tag: "th", attributes: sorted("ascending", "Name"), text: "Name ascending", kept: true)
        let thInfo = node("thInfo", tag: "th", text: "Information")
        let thDist = node("thDist", tag: "th", attributes: sorted("sortable", "Distance"), text: "Distance indicator", kept: true)
        let r1 = node("r1", tag: "tr", children: ["c1", "c2", "c3"])
        let c1 = node("c1", tag: "td", text: "Casa Linda Animal Clinic")
        let c2 = node("c2", tag: "td", text: "(214) 328 - 5445")
        let c3 = node("c3", tag: "td", text: "2 miles")
        let out = serializeFullMarkdown([table, hr, thName, thInfo, thDist, r1, c1, c2, c3])
        #expect(out == """
            | [Name ▲ sorted ascending] {aloha-id="thName" th} | Information | [Distance ↕ sortable] {aloha-id="thDist" th} |
            | --- | --- | --- |
            | Casa Linda Animal Clinic | (214) 328 - 5445 | 2 miles |
            """)
    }

    @Test func aDescendingHeaderSaysSo() {
        let hr = node("hr", tag: "tr", children: ["th"])
        let th = node("th", tag: "th", attributes: sorted("descending", "Price"), text: "Price", kept: true)
        #expect(serializeFullMarkdown([hr, th]) == "| [Price ▼ sorted descending] {aloha-id=\"th\" th} |\n| --- |")
    }

    /// A header holding a link: the id is the link's (what a click should reach), said once in
    /// the row; neither the link's own line nor the sort icon's alt follows it.
    @Test func anInnerLinkCarriesTheIdInTheRowAndTheIconIsFolded() {
        let hr = node("hr", tag: "tr", children: ["th"])
        let th = node("th", tag: "th", text: "Date descending", children: ["lnk", "icon"])
        let lnk = node("lnk", tag: "a", attributes: ["href": "#date"].merging(sorted("descending", "Date")) { $1 },
                       text: "Date", kept: true)
        let icon = node("icon", tag: "img", text: "descending")
        let out = serializeFullMarkdown([hr, th, lnk, icon])
        #expect(out == "| [Date ▼ sorted descending] {aloha-id=\"lnk\" a} |\n| --- |")
    }

    /// The same nodes without the walker's mark -- the flag off -- read exactly as they always
    /// did: the cell text with the icon's alt, and the icon on a line of its own.
    @Test func withoutTheMarkTheRowReadsAsBefore() {
        let hr = node("hr", tag: "tr", children: ["thName", "thDist"])
        let thName = node("thName", tag: "th", text: "Name ascending", children: ["i1"])
        let i1 = node("i1", tag: "img", text: "ascending")
        let thDist = node("thDist", tag: "th", text: "Distance indicator", children: ["i2"])
        let i2 = node("i2", tag: "img", text: "indicator")
        let out = serializeFullMarkdown([hr, thName, i1, thDist, i2])
        #expect(out == "| Name ascending | Distance indicator |\n| --- | --- |\n![ascending]\n![indicator]")
    }

    /// A header that is a control for another reason (an `onclick` the walker already saw) and
    /// carries no mark keeps today's shape: plain cell, then its own line.
    @Test func anUnmarkedClickableHeaderKeepsItsOwnLine() {
        let hr = node("hr", tag: "tr", children: ["th"])
        let th = node("th", tag: "th", text: "Name", kept: true)
        let lines = serializeFullMarkdown([hr, th]).components(separatedBy: "\n")
        #expect(lines.first == "| Name |", "\(lines)")
        #expect(lines.contains("[Name] {aloha-id=\"th\" th}"), "\(lines)")
    }

    /// A sortable header that also holds a control of its own (a filter box) is not folded into
    /// the row, so the filter keeps its line; the header still reads with its state.
    @Test func aHeaderHoldingAnotherControlKeepsItsLineAndTheControls() {
        let hr = node("hr", tag: "tr", children: ["th"])
        let th = node("th", tag: "th", attributes: sorted("sortable", "City"), text: "City", kept: true, children: ["filter"])
        let filter = node("filter", tag: "button", text: "Filter", kept: true)
        let out = serializeFullMarkdown([hr, th, filter])
        #expect(out.contains("[City ↕ sortable] {aloha-id=\"th\" th}"), "\(out)")
        #expect(out.contains("[Filter] {aloha-id=\"filter\" button}"), "\(out)")
    }

    @Test func theStateWordsFollowTheMark() {
        #expect(sortableHeaderText(node("a", tag: "th", attributes: sorted("ascending", "Name"))) == "Name ▲ sorted ascending")
        #expect(sortableHeaderText(node("b", tag: "th", attributes: sorted("descending", "Name"))) == "Name ▼ sorted descending")
        #expect(sortableHeaderText(node("c", tag: "th", attributes: sorted("sortable", "Name"))) == "Name ↕ sortable")
        #expect(sortableHeaderText(node("d", tag: "th", attributes: ["aloha-sort": "sortable"])) == "↕ sortable")
        #expect(sortableHeaderText(node("e", tag: "th")) == nil)
    }
}
