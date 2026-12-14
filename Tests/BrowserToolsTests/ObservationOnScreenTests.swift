import Foundation
import Testing
@testable import BrowserTools

/// The observation cap with `ALOHAJET_READ_ONSCREEN_FIRST` keeps what is on screen first. Ported
/// from alohajet's dbdevx `OM2WObservationOnScreenTests` (the markdown-level half; the walker half
/// there runs on a fake DOM this package does not carry), adapted to this package's marker.
///
/// The head+tail cut keeps the top of the document and its end. On a long page those are the site
/// header and footer, so a 2,500-token cap spent its budget on links the agent could not see and
/// cut what it was looking at, and kept the same text wherever the page was scrolled. With the
/// flag the read passes the ids on screen now, and the cap funds the occlusion legend, then those
/// lines, then the other actionable lines in page order, then prose. Lines still print in page
/// order. Flag off: the head+tail cut, byte for byte (`ObservationCapTests` pins it).
///
/// Every literal here is invented.
@Suite("Observation cap keeps what is on screen first")
struct ObservationOnScreenTests {

    // MARK: - Markdown fixture

    /// 150 header/footer links (`h0`…`h149`, long enough to spend the actionable budget on their own),
    /// then a trailing listbox of 30 options (`o0`…`o29`).
    private static let page: String = {
        var lines = ["# Example booking form", "Where are you going?"]
        for i in 0..<150 {
            let n = String(format: "%03d", i)
            lines.append("- [Site section \(n) with a label long enough to pad it](/s/\(n)) {aloha-id=\"h\(i)\" a}")
        }
        lines.append("Pick a place from the list")
        for i in 0..<30 {
            let n = String(format: "%02d", i)
            lines.append("  - [Example place \(n), a suggestion in the open list] {aloha-id=\"o\(i)\" option}")
        }
        return lines.joined(separator: "\n")
    }()

    private static let optionIds = Set((0..<30).map { "o\($0)" })
    private static let middleLinkIds = Set((100..<130).map { "h\($0)" })

    private func capped(_ onScreen: Set<String>, markdown: String = page, cap: Int = 2500, legendLines: Int = 0) -> String {
        AgentDOMService.cappedObservation(markdown: markdown, tokenCount: 0, cap: cap, onScreenFirst: true,
                                          onScreen: onScreen, legendLines: legendLines).markdown
    }

    // MARK: - The open list survives the cap

    @Test func theOnScreenListKeepsEveryOptionId() {
        let pageOrder = capped([])
        #expect(AgentDOMService.alohaIds(in: pageOrder).isDisjoint(with: Self.optionIds),
                "the fixture no longer reproduces the cut")
        let out = capped(Self.optionIds)
        let kept = AgentDOMService.alohaIds(in: out)
        #expect(Self.optionIds.isSubset(of: kept), "options cut: \(Self.optionIds.subtracting(kept).sorted())")
        // The rest of the actionable budget still goes to the other lines, in page order.
        #expect(kept.contains("h0"), "\(out.prefix(400))")
    }

    /// A different screen keeps different lines: scrolling now changes what the cut shows.
    @Test func anotherScreenKeepsOtherLines() {
        let pageOrder = AgentDOMService.alohaIds(in: capped([]))
        #expect(!Self.middleLinkIds.isSubset(of: pageOrder), "the fixture no longer reproduces the cut")
        let atList = AgentDOMService.alohaIds(in: capped(Self.optionIds))
        let atMiddle = AgentDOMService.alohaIds(in: capped(Self.middleLinkIds))
        #expect(Self.middleLinkIds.isSubset(of: atMiddle), "cut: \(Self.middleLinkIds.subtracting(atMiddle).sorted())")
        #expect(atList != atMiddle)
    }

    /// Lines print in page order, whole -- never half a trailer -- with a marker in each gap.
    @Test func keptLinesStayInPageOrderAndWhole() {
        let source = Self.page.components(separatedBy: "\n")
        var cursor = 0
        for line in capped(Self.optionIds).components(separatedBy: "\n") where !line.contains("observation truncated") {
            guard let at = source[cursor...].firstIndex(of: line) else {
                Issue.record("out of order or cut: \(line)")
                return
            }
            cursor = at + 1
        }
    }

    /// One full marker, with this package's wording; the other gaps say so briefly.
    @Test func oneFullMarkerAndShortOnesInTheOtherGaps() {
        let lines = capped(Self.optionIds).components(separatedBy: "\n")
        let full = lines.filter { $0.hasPrefix("… [observation truncated: ~") }
        #expect(full.count == 1, "\(full)")
        #expect(full.first?.contains("chars hidden to fit the context budget; scroll or read a specific section for detail] …") == true,
                "\(full)")
        let others = lines.filter { $0.contains("observation truncated") && !$0.hasPrefix("… [observation truncated: ~") }
        #expect(others.allSatisfy { $0 == "… [observation truncated here too] …" }, "\(others)")
    }

    // MARK: - A cut table still says so

    /// THE ROW COUNT SURVIVES THE PORT. A grid whose rows are prose is what the line cut funds last,
    /// so it is exactly what gets cut; the marker must still say how many rows went and that the
    /// list is incomplete (run 33948730992, task 184 -- see `ObservationCapTests`), and it stands
    /// in the gap the rows left.
    @Test func aCutTableSaysHowManyRowsWentMissing() throws {
        var lines = ["# Products"]
        for i in 0..<40 { lines.append("- [Menu entry \(i) with a long enough label](/m/\(i)) {aloha-id=\"m\(i)\" a}") }
        lines.append("| Name | SKU | Qty |")
        lines.append("| --- | --- | --- |")
        for i in 0..<200 { lines.append("| Product \(i) | SKU-\(1000 + i) | 0 |") }
        lines.append("Footer text")
        let markdown = lines.joined(separator: "\n")
        let out = capped([], markdown: markdown, cap: 800)
        let outLines = out.components(separatedBy: "\n")
        let keptRows = outLines.filter { $0.hasPrefix("| Product ") }.count
        #expect(keptRows < 200, "the cap kept the whole table: the fixture is not tight")
        let marker = try #require(outLines.first { $0.hasPrefix("… [observation truncated: ~") }, "\(out)")
        #expect(marker.contains("INCLUDING \(200 - keptRows) TABLE ROWS"), "\(marker)")
        #expect(marker.contains("INCOMPLETE") && marker.contains("do not answer from it"), "\(marker)")
        // The marker stands where the rows went: right after the last row kept.
        if let at = outLines.firstIndex(where: { $0.hasPrefix("… [observation truncated: ~") }), at > 0 {
            #expect(outLines[at - 1].hasPrefix("|"), "\(outLines[at - 1])")
        }
    }

    // MARK: - The overlay legend is funded first

    /// The occlusion legend heads the read and names the overlay, the way past it. A legend funded
    /// after every on-screen line was kept only if the quarter of the budget left to prose still
    /// held it, so a tight cap cut it. The fixtures use such a cap.
    private static let legend = [
        "--- overlays covering the page (dismiss to interact) ---",
        "[occ:n1] = overlay <div> \"A box about example settings\" — dismiss/close it to interact with "
            + "[occ:n1]-marked elements below; its own controls: [Decline the example settings] "
            + "{aloha-id=\"c0\" button} · [Accept the example settings] {aloha-id=\"c1\" button}",
        "---",
    ]
    private static let coveredLinks: String = {
        var lines = ["# Example listing"]
        for i in 0..<200 {
            let n = String(format: "%03d", i)
            lines.append("- [Example entry \(n) with a label long enough to pad it](/e/\(n)) {aloha-id=\"e\(i)\" a} [occ:n1]")
        }
        return lines.joined(separator: "\n")
    }()
    private static let linkIds = Set((0..<200).map { "e\($0)" })

    @Test func theLegendIsFundedBeforeTheOnScreenLines() {
        let read = AgentDOMService.prependingOcclusionLegend(Self.legend, to: Self.coveredLinks)
        #expect(read.markdown == Self.legend.joined(separator: "\n") + "\n" + Self.coveredLinks)
        #expect(read.legendLines == Self.legend.count)
        let unfunded = capped(Self.linkIds, markdown: read.markdown, cap: 200)
        #expect(!AgentDOMService.alohaIds(in: unfunded).contains("c0"), "the fixture no longer reproduces the cut")
        let out = capped(Self.linkIds, markdown: read.markdown, cap: 200, legendLines: read.legendLines)
        #expect(out.contains(Self.legend[1]), "legend cut:\n\(out.prefix(600))")
        #expect(out.hasPrefix(Self.legend.joined(separator: "\n")), "\(out.prefix(600))")
        // The rest of the actionable budget still goes to the on-screen lines, in page order.
        let kept = AgentDOMService.alohaIds(in: out)
        #expect(kept.contains("e0") && kept.contains("e1"), "\(out.prefix(600))")
        #expect(!kept.contains("e199"), "the cap kept every link: the fixture is not tight")
    }

    /// A legend that carries no id at all -- this package's -- is funded first all the same.
    @Test func aLegendWithoutIdsIsFundedFirstToo() {
        let legend = [
            "--- overlays covering the page (dismiss to interact) ---",
            "[occ:n1] = overlay <div> \"A box about example settings\" — dismiss/close it to interact with "
                + "[occ:n1]-marked elements below",
            "---",
        ]
        let read = AgentDOMService.prependingOcclusionLegend(legend, to: Self.coveredLinks)
        let out = capped(Self.linkIds, markdown: read.markdown, cap: 200, legendLines: read.legendLines)
        #expect(out.contains(legend[1]), "legend cut:\n\(out.prefix(600))")
    }

    /// No legend: nothing changes.
    @Test func noLegendLeavesTheReadAndTheCutAsTheyWere() {
        let read = AgentDOMService.prependingOcclusionLegend([], to: Self.page)
        #expect(read.markdown == Self.page && read.legendLines == 0)
    }

    // MARK: - On screen

    /// On screen is visible with a box that meets the viewport; `isInViewport` alone is true for every
    /// element the walker returns.
    @Test func onScreenIsVisibleAndMeetsTheViewport() {
        func node(_ id: String, distance: Int, visible: Bool = true) -> DomNode {
            DomNode(id: id, nodeType: nil, element: DomElement(tagName: "a"), content: DomContent(),
                    interactivity: DomInteractivity(),
                    positioning: DomPositioning(distanceToViewportBorder: distance, isInViewport: true, isVisible: visible),
                    children: [])
        }
        let nodes = [node("on", distance: 0), node("above", distance: -300), node("below", distance: 1200),
                     node("hidden", distance: 0, visible: false)]
        #expect(AgentDOMService.onScreenAlohaIds(nodes) == ["on"])
    }

    @Test func alohaIdsReadsEveryTrailerOnALine() {
        let line = #"| [Name ▲ sorted ascending] {aloha-id="a1" th} | Info | [Distance ↕ sortable] {aloha-id="a2" th} |"#
        #expect(AgentDOMService.alohaIds(in: line) == ["a1", "a2"])
    }

    // MARK: - Flag off: byte-identical

    @Test func flagOffIsByteIdentical() {
        let plain = AgentDOMService.cappedObservation(markdown: Self.page, tokenCount: 0, cap: 2500)
        #expect(plain == AgentDOMService.cappedObservation(markdown: Self.page, tokenCount: 0, cap: 2500,
                                                           onScreenFirst: false, onScreen: Self.optionIds))
        // A legend read with the flag off is cut as it always was, whatever the legend's size says.
        let read = AgentDOMService.prependingOcclusionLegend(Self.legend, to: Self.coveredLinks)
        let legendPlain = AgentDOMService.cappedObservation(markdown: read.markdown, tokenCount: 0, cap: 200)
        #expect(legendPlain == AgentDOMService.cappedObservation(markdown: read.markdown, tokenCount: 0, cap: 200,
                                                                 onScreenFirst: false, onScreen: Self.linkIds,
                                                                 legendLines: read.legendLines))
        // The flag off is the head+tail slice: it can cut mid-line; the line cut never does.
        #expect(plain.markdown.contains("\n\n… [observation truncated:"))
    }

    /// Markdown with no actionable line falls back to the head+tail slice, flag or not.
    @Test func proseOnlyFallsBackToHeadAndTail() {
        let prose = (0..<400).map { "Paragraph line \($0) of a long article with nothing to click." }.joined(separator: "\n")
        let plain = AgentDOMService.cappedObservation(markdown: prose, tokenCount: 0, cap: 500)
        #expect(plain.markdown != prose)
        #expect(plain == AgentDOMService.cappedObservation(markdown: prose, tokenCount: 0, cap: 500, onScreenFirst: true))
    }
}
