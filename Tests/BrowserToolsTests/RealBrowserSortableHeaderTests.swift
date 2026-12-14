import Foundation
import Testing
import CDP
import ToolABI
@testable import BrowserTools

// SORTABLE COLUMN HEADERS (`ALOHAJET_SORTABLE_HEADERS`), the walker half, in a real headless
// Chromium. The fixture is AKC VetNet's results table (OM2W run 49320408720) plus the other
// shapes a click-to-sort header takes: `aria-sort`, a sort icon span, a header that sets its
// own `cursor: pointer`, and a plain header that must stay plain text. The VetNet header is
// Angular's: a bare `<th>` whose click listener leaves no attribute, holding an `<img
// alt="indicator" src=".../column-sort-indicator.svg">`. Serializer half: `SortableHeaderTests`.
//
// Skipped without a browser, like `RealBrowserE2ETests`; `ALOHAJET_REQUIRE_BROWSER=1` makes a
// missing browser a failure.

private nonisolated let sortBrowserIsAvailable = ChromeLauncher().isAvailable
private nonisolated let sortBrowserIsRequired = ProcessInfo.processInfo.environment["ALOHAJET_REQUIRE_BROWSER"] == "1"

private let vetsHTML = """
<!doctype html><html><head><meta charset="utf-8"><title>Vets</title>
<style>
th { padding: 6px; text-align: left; }
th.clicky { cursor: pointer; }
.icon { display: inline-block; width: 10px; height: 10px; }
</style></head><body>
<h1>Search Results</h1>
<table id="vets">
<thead><tr>
<th id="h-name" aria-sort="ascending">Name</th>
<th id="h-city">City <span class="icon sort-icon"></span></th>
<th id="h-rating" class="clicky">Rating</th>
<th id="h-info">Information</th>
<th id="h-dist">Distance <img class="icon" alt="indicator" src="column-sort-indicator.svg"></th>
</tr></thead>
<tbody>
<tr><td>Casa Linda Animal Clinic</td><td>Dallas</td><td>4</td><td>(214) 328-5445</td><td>2 miles</td></tr>
<tr><td>Banfield Pet Hospital</td><td>Mesquite</td><td>5</td><td>(972) 270-0777</td><td>3 miles</td></tr>
</tbody></table>
<p id="result">Sorted by name</p>
<script>
document.getElementById("h-dist").addEventListener("click", function () {
  var icon = this.querySelector("img");
  icon.alt = "ascending";
  icon.src = "sorted-ascending.svg";
  document.getElementById("h-name").setAttribute("aria-sort", "none");
  document.getElementById("result").textContent = "Sorted by distance";
});
</script>
</body></html>
"""

@MainActor
private func readLines(_ output: String) -> [String] {
    guard let start = output.range(of: "<interactive_page_markdown>"),
          let end = output.range(of: "</interactive_page_markdown>") else { return [] }
    return output[start.upperBound..<end.lowerBound].split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
}

/// The id in the cell that starts with `label` inside a header row line.
@MainActor
private func headerId(_ label: String, in line: String) -> String? {
    guard let cell = line.range(of: "[\(label)") else { return nil }
    let rest = line[cell.upperBound...]
    guard let marker = rest.range(of: "{aloha-id=\"") else { return nil }
    let tail = rest[marker.upperBound...]
    return tail.firstIndex(of: "\"").map { String(tail[..<$0]) }
}

@Suite("end to end, real browser: sortable table headers", .serialized,
       .enabled(if: sortBrowserIsAvailable || sortBrowserIsRequired))
struct RealBrowserSortableHeaderTests {

    /// Flag on: every sortable header reads in its row with an id and its state, the plain one
    /// does not, the icons' alts are not printed again, and a click on the Distance id is a
    /// click on the header -- the page's own listener sorts, and the re-read says so.
    @Test func sortableHeadersGetIdsAndAClickSorts() async throws {
        try #require(sortBrowserIsAvailable)
        setenv("ALOHAJET_SORTABLE_HEADERS", "1", 1)
        defer { unsetenv("ALOHAJET_SORTABLE_HEADERS") }
        let server = LocalPageServer(html: vetsHTML)
        try server.start()
        defer { server.stop() }
        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "\(opened.output)")
            let lines = readLines(opened.output)
            let row = try #require(lines.first { $0.contains("Information") && $0.hasPrefix("|") }, "\(opened.output)")
            #expect(row.contains("[Name ▲ sorted ascending] {aloha-id=\""), "\(row)")
            #expect(row.contains("[City ↕ sortable] {aloha-id=\""), "\(row)")
            #expect(row.contains("[Rating ↕ sortable] {aloha-id=\""), "\(row)")
            #expect(row.contains("[Distance ↕ sortable] {aloha-id=\""), "\(row)")
            #expect(row.contains("| Information |"), "the plain header stays text:\n\(row)")
            #expect(!row.contains("[Information"), "\(row)")
            #expect(!lines.contains("![indicator]"), "\(opened.output)")
            #expect(lines.contains("| Casa Linda Animal Clinic | Dallas | 4 | (214) 328-5445 | 2 miles |"), "\(opened.output)")

            let distance = try #require(headerId("Distance", in: row), "\(row)")
            let clicked = await session.run("page_click", arguments: ["aloha_id": distance])
            #expect(clicked.isError != true, "\(clicked.output)")
            let reread = await session.run("manage_tabs", arguments: ["action": "read"])
            let after = readLines(reread.output)
            #expect(after.contains("Sorted by distance"), "the header's own listener ran:\n\(reread.output)")
            let afterRow = try #require(after.first { $0.contains("Information") && $0.hasPrefix("|") }, "\(reread.output)")
            #expect(afterRow.contains("[Distance ▲ sorted ascending] {aloha-id=\""), "\(afterRow)")
            #expect(afterRow.contains("[Name ↕ sortable] {aloha-id=\""), "\(afterRow)")
        }
    }

    /// Flag off: the header row reads exactly as it did -- text only, the icon's alt in the cell.
    @Test func withTheFlagOffTheHeaderRowIsText() async throws {
        try #require(sortBrowserIsAvailable)
        unsetenv("ALOHAJET_SORTABLE_HEADERS")
        let server = LocalPageServer(html: vetsHTML)
        try server.start()
        defer { server.stop() }
        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "\(opened.output)")
            let lines = readLines(opened.output)
            let row = try #require(lines.first { $0.contains("Information") && $0.hasPrefix("|") }, "\(opened.output)")
            #expect(row == "| Name | City | Rating | Information | Distance indicator |", "\(row)")
        }
    }
}
