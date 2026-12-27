import Foundation

// MARK: - The shape of a page snapshot
//
// A big page is shown as an outline: where its sections and tables are, how big each one is, and
// its first lines. Everything here is read back from the serializer's own markdown, line by line,
// so the outline, `page_grep` and `page_read` all number the same lines the same way, and none
// of them needs the DOM again.
//
// WHAT A HEADING LOOKS LIKE IN THAT MARKDOWN. A short heading renders as `## Laptops`. A longer
// one usually does not: the walker promotes any heading with more than 15 characters of text to
// an interactive element, so it renders as `[Laptops and tablets] {aloha-id="7959-1f3a" h2}`
// (`interactiveTrailer` in DomSerializer.swift). Keyed on `#` alone, the outline would miss most
// real headings, so the trailer's tag counts as well.
//
// Landmarks (`[nav "Main"]`, `[main]`) print an opening line and no closing one, so they can
// only say where a region STARTS; they stand in for sections only on a page with no headings.
// Tables have no boundaries either: a block of `|` rows, with the link and button lines of their
// cells printed between the rows.
//
// A code block's lines are code (``fencedLineMask``): a `# comment` in a listing is no heading, a
// `|` line of an ASCII diagram no row. Its controls are still the page's elements and are counted.
// Only a read that asked for code blocks has any: on any other no line is code.

/// The sections, tables and element counts of one snapshot's lines.
struct PageStructure: Equatable {
    struct Section: Equatable {
        enum Kind: Equatable {
            /// `## Laptops`
            case heading
            /// `[Laptops and tablets] {aloha-id="7959-1f3a" h2}`: a heading the walker promoted.
            case promotedHeading
            /// `[nav "Main"]`, on a page with no headings.
            case landmark
        }

        /// 1-based: the `§N` that `page_read section=` names.
        let number: Int
        /// 1-based line of the heading or landmark.
        let line: Int
        /// The section's last line, inclusive.
        let endLine: Int
        /// 1...6 for a heading; 1 for a landmark.
        let level: Int
        /// The heading's own words, or the landmark's line.
        let title: String
        /// Characters in the section, newlines included.
        let chars: Int
        let kind: Kind

        var approxTokens: Int { chars / 4 }

        /// The section as the outline, a search and a read name it: in the form its line has in
        /// the snapshot, so that searching for the text shown finds the line. A promoted heading
        /// prints as `[Laptops and tablets] {aloha-id="…" h2}`, never as `## Laptops and tablets`,
        /// so it is shown as `[Laptops and tablets] (h2)`.
        func displayTitle(limit: Int) -> String {
            let words = PageOutline.clip(title, limit)
            switch kind {
            case .heading: return String(repeating: "#", count: level) + " " + words
            case .promotedHeading: return "[\(words)] (h\(level))"
            case .landmark: return words
            }
        }
    }

    struct Table: Equatable {
        /// 1-based: the `TN` that `page_read section=` names.
        let number: Int
        let startLine: Int
        let endLine: Int
        /// The row the columns were read from: the one above a `| --- |` separator, else the
        /// block's first row.
        let headerLine: Int
        let columns: [String]
        /// Rows in the block, separators not counted, nor the header row when a separator marks
        /// it as one: 200 products under a header are 200 rows.
        let rows: Int
        /// Where a row of the same shape comes next, when the block ended at its gap limit
        /// rather than at a heading or the end of the page: the table very likely goes on there,
        /// and `rows` counts only the part above.
        let continuesAt: Int?

        /// `170 rows`, and where the table may go on: what the outline and a read both say.
        var rowsSummary: String {
            "\(rows) \(rows == 1 ? "row" : "rows")"
                + (continuesAt.map { "; more rows of the same shape from L\($0)" } ?? "")
        }
    }

    struct ElementCounts: Equatable {
        var links = 0
        var buttons = 0
        var inputs = 0
        var selects = 0
        var other = 0
    }

    let lineCount: Int
    /// Headings, or landmarks when the page has no headings (``sectionsAreLandmarks``).
    let sections: [Section]
    let sectionsAreLandmarks: Bool
    let tables: [Table]
    let elements: ElementCounts
    /// Whether any line is code: a heading search over the lines then finds code comments too.
    let hasCodeBlocks: Bool

    /// `codeBlocks` is the read's (``DomSerializeOptions/codeBlocks``).
    init(lines: [String], codeBlocks: Bool = false) {
        lineCount = lines.count
        var prefix = [0]
        prefix.reserveCapacity(lines.count + 1)
        for line in lines { prefix.append(prefix[prefix.count - 1] + line.count + 1) }
        func chars(_ start: Int, _ end: Int) -> Int { prefix[end] - prefix[start - 1] }

        var headings: [(line: Int, level: Int, title: String, promoted: Bool)] = []
        var landmarks: [(line: Int, title: String)] = []
        var counts = ElementCounts()
        let fenced = codeBlocks ? fencedLineMask(lines) : [Bool](repeating: false, count: lines.count)
        hasCodeBlocks = fenced.contains(true)
        for (index, line) in lines.enumerated() {
            if fenced[index] {
                // Code: no heading, no landmark.
            } else if let heading = PageStructure.heading(line) {
                headings.append((index + 1, heading.level, heading.title, !line.hasPrefix("#")))
            } else if PageStructure.isLandmark(line) {
                landmarks.append((index + 1, line.trimmingCharacters(in: .whitespaces)))
            }
            for tag in PageStructure.trailerTags(line) {
                switch tag {
                case "a": counts.links += 1
                case "button": counts.buttons += 1
                case "input", "textarea": counts.inputs += 1
                case "select": counts.selects += 1
                default: counts.other += 1
                }
            }
        }
        elements = counts

        if !headings.isEmpty {
            // A section runs to the line before the next heading of the same or a higher level.
            // One pass with a stack of the headings still open.
            var ends = Array(repeating: lines.count, count: headings.count)
            var open: [Int] = []
            for (k, heading) in headings.enumerated() {
                while let top = open.last, headings[top].level >= heading.level {
                    ends[top] = heading.line - 1
                    open.removeLast()
                }
                open.append(k)
            }
            sections = headings.enumerated().map { k, heading in
                Section(number: k + 1, line: heading.line, endLine: ends[k], level: heading.level,
                        title: heading.title, chars: chars(heading.line, ends[k]),
                        kind: heading.promoted ? .promotedHeading : .heading)
            }
            sectionsAreLandmarks = false
        } else {
            sections = landmarks.enumerated().map { k, landmark in
                let end = k + 1 < landmarks.count ? landmarks[k + 1].line - 1 : lines.count
                return Section(number: k + 1, line: landmark.line, endLine: end, level: 1,
                               title: landmark.title, chars: chars(landmark.line, end), kind: .landmark)
            }
            sectionsAreLandmarks = !landmarks.isEmpty
        }
        tables = PageStructure.tables(lines, fenced: fenced)
    }

    /// The innermost section holding `line`: the last one that starts at or before it. A later
    /// heading would have ended every section it is inside, so that one always contains it.
    func section(containing line: Int) -> Section? {
        sections.last { $0.line <= line && line <= $0.endLine }
    }

    func table(containing line: Int) -> Table? {
        tables.first { $0.startLine <= line && line <= $0.endLine }
    }

    // MARK: Line classifiers

    /// `## Laptops`, or a line whose first marker is an `h1`..`h6` trailer.
    static func heading(_ line: String) -> (level: Int, title: String)? {
        if line.hasPrefix("#") {
            let hashes = line.prefix { $0 == "#" }.count
            let rest = line.dropFirst(hashes)
            if hashes <= 6, rest.hasPrefix(" ") {
                let title = rest.trimmingCharacters(in: .whitespaces)
                if !title.isEmpty { return (hashes, title) }
            }
            return nil
        }
        let trimmed = line.drop { $0 == " " }
        guard trimmed.hasPrefix("["), let trailer = firstTrailer(line),
              trailer.tag.count == 2, trailer.tag.hasPrefix("h"),
              let level = Int(trailer.tag.dropFirst()), (1...6).contains(level)
        else { return nil }
        let label = bracketLabel(String(line[line.startIndex..<trailer.start]).trimmingCharacters(in: .whitespaces))
        return label.isEmpty ? nil : (level, label)
    }

    private static let landmarkTags = ["header", "footer", "aside", "main", "article", "section", "nav", "fieldset"]

    /// The opening line the serializer prints for a landmark: `[nav]`, `[main role="main"]`,
    /// `[nav "Primary"]`. A link whose label merely starts with the word (`[main menu]`) does not
    /// match: after the tag comes `]`, ` role="` or ` "`, nothing else.
    static func isLandmark(_ line: String) -> Bool {
        guard line.hasPrefix("[") else { return false }
        let body = line.dropFirst()
        for tag in landmarkTags where body.hasPrefix(tag) {
            let after = body.dropFirst(tag.count)
            if after.hasPrefix("]") || after.hasPrefix(" role=\"") || after.hasPrefix(" \"") { return true }
        }
        return false
    }

    /// The tags of every `{aloha-id="ID" tag}` marker in `line`, in order.
    static func trailerTags(_ line: String) -> [String] {
        guard line.contains("{aloha-id=\"") else { return [] }
        var tags: [String] = []
        var from = line.startIndex
        while let trailer = nextTrailer(line, from: from) {
            tags.append(trailer.tag)
            from = trailer.end
        }
        return tags
    }

    private static func firstTrailer(_ line: String) -> (tag: String, start: String.Index, end: String.Index)? {
        guard line.contains("{aloha-id=\"") else { return nil }
        return nextTrailer(line, from: line.startIndex)
    }

    /// The next well-formed `{aloha-id="ID" tag}` at or after `from`; malformed ones are skipped.
    private static func nextTrailer(_ line: String, from: String.Index) -> (tag: String, start: String.Index, end: String.Index)? {
        let opener = "{aloha-id=\""
        var cursor = from
        while let open = line.range(of: opener, range: cursor..<line.endIndex) {
            cursor = open.upperBound
            guard let idEnd = line[open.upperBound...].firstIndex(of: "\"") else { return nil }
            let afterId = line.index(after: idEnd)
            guard afterId < line.endIndex, line[afterId] == " " else { continue }
            let tagStart = line.index(after: afterId)
            guard let close = line[tagStart...].firstIndex(of: "}") else { return nil }
            let tag = line[tagStart..<close]
            guard !tag.isEmpty, tag.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { continue }
            // The space before the brace is the serializer's, not the label's.
            let start = open.lowerBound > line.startIndex && line[line.index(before: open.lowerBound)] == " "
                ? line.index(before: open.lowerBound) : open.lowerBound
            return (String(tag), start, line.index(after: close))
        }
        return nil
    }

    /// `[Laptops and tablets] [aria: EXPANDED]` -> `Laptops and tablets`: the words inside the
    /// first bracket group, matched by depth so a label holding brackets survives. Anything that
    /// does not open with a bracket is returned as it is.
    static func bracketLabel(_ text: String) -> String {
        guard text.hasPrefix("[") else { return text }
        var depth = 0
        for index in text.indices {
            switch text[index] {
            case "[": depth += 1
            case "]":
                depth -= 1
                if depth == 0 {
                    return String(text[text.index(after: text.startIndex)..<index]).trimmingCharacters(in: .whitespaces)
                }
            default: break
            }
        }
        return text
    }

    static func isTableRow(_ line: String) -> Bool {
        line.drop { $0 == " " || $0 == "\t" }.hasPrefix("|")
    }

    /// `| --- | :---: |`: every cell dashes, with an optional colon either side.
    static func isSeparatorRow(_ line: String) -> Bool {
        // Asked of every row, several times: a row with a letter in it is ruled out at that
        // letter, before any splitting.
        var dashes = false
        for byte in line.utf8 {
            switch byte {
            case UInt8(ascii: "-"): dashes = true
            case UInt8(ascii: "|"), UInt8(ascii: ":"), UInt8(ascii: " "), UInt8(ascii: "\t"): continue
            default: return false
            }
        }
        guard dashes else { return false }
        let cells = tableCells(line)
        return !cells.isEmpty && cells.allSatisfy { cell in
            cell.count >= 3 && cell.contains("-") && cell.allSatisfy { $0 == "-" || $0 == ":" }
        }
    }

    static func tableCells(_ line: String) -> [String] {
        var body = Substring(line.trimmingCharacters(in: .whitespaces))
        guard body.hasPrefix("|") else { return [] }
        body = body.dropFirst()
        if body.hasSuffix("|") { body = body.dropLast() }
        return body.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Plain lines allowed between two rows before the block ends.
    static let maxTableGap = 3
    /// Lines of any kind allowed between two rows: a row whose cells hold a dozen links prints a
    /// dozen lines under itself.
    static let maxTableGapLines = 24

    /// Runs of `|` rows, and the lines a row's own cells print under it.
    ///
    /// WHAT COMES BETWEEN TWO ROWS. The serializer prints the row, then walks into its cells:
    /// every link and button in them prints its own `[Edit] {aloha-id="…" a}` line, and a cell's
    /// text can print again as a line of its own. An admin grid with a name link, Edit, Delete
    /// and a button per row prints four lines between every two rows -- counted as a gap, that
    /// ended the table after its first row, and the outline reported "2 rows" for 300. So a line
    /// carrying an element marker, or holding nothing but text of the row above, does not count:
    /// only up to three other lines may stand between two rows, and at most
    /// ``maxTableGapLines`` lines of any kind. A heading always ends a table.
    ///
    /// A block cut off by those limits with a row of the same shape soon after is not reported
    /// as a complete table: it says where that row is (``Table/continuesAt``).
    ///
    /// A block of fewer than two rows is not a table.
    ///
    /// A code block is never a row (`fenced`, ``fencedLineMask``). Right under a row it counts as
    /// one plain line however long it is: code in a cell prints as a block below its row, and the
    /// table goes on after it, to a row of the same shape. A block anywhere else ends the table.
    static func tables(_ lines: [String], fenced: [Bool]? = nil) -> [Table] {
        let fenced = fenced ?? fencedLineMask(lines)
        func isRow(_ index: Int) -> Bool { !fenced[index] && isTableRow(lines[index]) }
        var tables: [Table] = []
        var index = 0
        while index < lines.count {
            guard isRow(index) else { index += 1; continue }
            let start = index
            var last = index
            var lastRow = lines[index]
            var lastRowAt = index
            var plain = 0
            var gapLines = 0
            var cutAt: Int?
            var probe = index + 1
            while probe < lines.count {
                let line = lines[probe]
                if fenced[probe] {
                    var after = probe
                    while after < lines.count, fenced[after] { after += 1 }
                    // Only a block hanging right under a row -- nothing but the row's own lines
                    // between -- is code in a cell; one after words of the page's own is an
                    // example below the table, and ends it. So does a table of another shape, or
                    // with a header of its own, right after the block: a header row after one
                    // that was none. In a key/value table every row is a header row (a <th> on
                    // each), and the next one is just its next row.
                    func isHeader(_ row: Int) -> Bool {
                        row + 1 < lines.count && !fenced[row + 1] && isSeparatorRow(lines[row + 1])
                    }
                    let anotherTable = after < lines.count && isTableRow(lines[after])
                        && (tableCells(lines[after]).count != tableCells(lastRow).count || (isHeader(after) && !isHeader(lastRowAt)))
                    if plain > 0 || anotherTable { cutAt = probe; break }
                    gapLines += 1
                    plain += 1
                    if gapLines > maxTableGapLines { cutAt = probe; break }
                    probe = after
                    continue
                }
                if isTableRow(line) {
                    last = probe
                    if !isSeparatorRow(line) {
                        lastRow = line
                        lastRowAt = probe
                    }
                    plain = 0
                    gapLines = 0
                } else if heading(line) != nil {
                    break
                } else {
                    gapLines += 1
                    if firstTrailer(line) == nil && !echoes(line, row: lastRow) { plain += 1 }
                    if plain > maxTableGap || gapLines > maxTableGapLines { cutAt = probe; break }
                }
                probe += 1
            }
            let rowIndices = (start...last).filter(isRow)
            let dataRows = rowIndices.filter { !isSeparatorRow(lines[$0]) }
            if dataRows.count >= 2 {
                let headed = dataRows.filter { $0 + 1 <= last && isRow($0 + 1) && isSeparatorRow(lines[$0 + 1]) }
                let header = headed.first ?? dataRows[0]
                // The header row names the columns; it is not one of the rows. Unless every row
                // is a header row -- a key/value table with a <th> on each row -- which has none.
                let rows = !headed.isEmpty && headed.count < dataRows.count ? dataRows.count - 1 : dataRows.count
                tables.append(Table(
                    number: tables.count + 1, startLine: start + 1, endLine: last + 1,
                    headerLine: header + 1, columns: tableCells(lines[header]), rows: rows,
                    continuesAt: cutAt.flatMap { continuation(of: lastRow, in: lines, from: $0, fenced: fenced) }))
            }
            index = last + 1
        }
        return tables
    }

    /// Whether a plain line under a row is that row's own text printed again: a cell's text, or
    /// part of it, on a line of its own.
    static func echoes(_ line: String, row: String) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces)
        return !text.isEmpty && row.contains(text)
    }

    /// The 1-based line of the next row shaped like `row` -- as many cells, and not a header row
    /// of its own -- within ``maxTableGapLines`` lines of `from` and before any heading. Lines of
    /// code are neither.
    static func continuation(of row: String, in lines: [String], from: Int, fenced: [Bool]? = nil) -> Int? {
        let fenced = fenced ?? fencedLineMask(lines)
        let cells = tableCells(row).count
        var probe = from
        while probe < lines.count, probe - from <= maxTableGapLines {
            let line = lines[probe]
            if fenced[probe] { probe += 1; continue }
            if heading(line) != nil { return nil }
            if isTableRow(line) {
                let isHeader = probe + 1 < lines.count && !fenced[probe + 1] && isSeparatorRow(lines[probe + 1])
                guard !isSeparatorRow(line), !isHeader, tableCells(line).count == cells else { return nil }
                return probe + 1
            }
            probe += 1
        }
        return nil
    }
}

// MARK: - The outline

/// The view of a page too long to show whole: its sections with their line ranges and sizes, its
/// tables, how many elements of each kind it has, and as many of its first lines as the budget
/// leaves room for. A pure function of the snapshot.
///
/// THE BUDGET IS A HARD ONE. A host cuts any tool result over 200 lines or 50,000 characters, and
/// what it keeps of a cut result is the head and the tail -- for an outline, the header and the
/// first lines, with the sections gone. So the whole outline stays at or under 150 lines and
/// about 2,000 tokens, leaving room for the tab row, the view paragraph and the form fields.
enum PageOutline {
    struct Budget: Equatable {
        var maxChars: Int
        var maxLines: Int
        /// The first-lines block takes what is left, but never more than this.
        var maxFirstLines: Int
        /// More headings than this and the deeper levels are left out.
        var maxHeadings: Int
        var maxTables: Int

        static let standard = Budget(maxChars: 8_000, maxLines: 150, maxFirstLines: 80, maxHeadings: 60, maxTables: 10)

        /// ``standard``, shrunk to fit an observation cap of `capTokens` (characters / 4) when
        /// one is set below it. A page over the cap is shown as its outline, and an outline
        /// bigger than the cap would be a bigger observation than the cap allows -- for a page
        /// just over a small cap, bigger than the page itself.
        static func fitting(capTokens: Int?) -> Budget {
            guard let capTokens, capTokens > 0, capTokens < standard.maxChars / 4 else { return standard }
            let chars = capTokens * 4
            return Budget(
                maxChars: chars, maxLines: standard.maxLines,
                maxFirstLines: max(1, standard.maxFirstLines * chars / standard.maxChars),
                maxHeadings: standard.maxHeadings,
                maxTables: max(1, standard.maxTables * chars / standard.maxChars))
        }
    }

    /// What a read with page outlines on needs to decide: show the page whole when its snapshot
    /// is at most `threshold` estimated tokens, else show its outline within `budget`.
    struct Limits: Equatable {
        let threshold: Int
        let budget: Budget

        /// `ALOHAJET_PAGE_OUTLINE_MIN_TOKENS`, lowered to the observation cap when one is set
        /// below it -- a page the cap would cut is never shown whole -- and an outline no bigger
        /// than that cap.
        init(minTokens: Int, capTokens: Int?) {
            threshold = min(minTokens, capTokens ?? .max)
            budget = .fitting(capTokens: capTokens)
        }

        /// From the environment, read at the call so a change is seen on the next read.
        static func fromEnvironment() -> Limits {
            Limits(minTokens: pageOutlineMinTokens(), capTokens: AgentDOMService.maxObservationTokens())
        }
    }

    /// The longest heading title or table header listed, in characters.
    static let maxTitleChars = 90
    static let maxColumnsChars = 160
    /// The longest first line shown. A `<select>` prints all its options on one line.
    static let maxFirstLineChars = 300

    /// `notInUseTabId`: the outlined tab's id when it is not the tab in use. page_grep and
    /// page_read answer about the tab in use only, so the outline says to take this one first --
    /// otherwise the §N and line numbers it gives would be looked up in another page.
    static func render(_ snapshot: PageSnapshot, budget: Budget = .standard, notInUseTabId: String? = nil) -> String {
        let structure = snapshot.structure
        let lineCount = snapshot.lines.count
        var out: [String] = []
        out.append("This page is too long to show whole (\(grouped(lineCount)) lines; snapshot v\(snapshot.version)). Below are its outline and first lines. "
            + "Find text or elements with page_grep; read lines or a section with page_read. "
            + "Ids shown by either work with page_click, page_type, page_select and get_text.")
        if let notInUseTabId {
            out.append("This tab is not the one in use, and page_grep and page_read read the tab in use: "
                + "first call manage_tabs with action \"use\" and tab_id \"\(notInUseTabId)\".")
        }

        // The tables and the element counts are small and bounded; the sections take what the
        // structure's share of the budget leaves, and the first lines take the rest.
        var tableLines: [String] = []
        if !structure.tables.isEmpty {
            tableLines.append("Tables:")
            for table in structure.tables.prefix(budget.maxTables) {
                let columns = clip(table.columns.map { clip($0, 40) }.joined(separator: " | "), maxColumnsChars)
                tableLines.append("  T\(table.number) L\(table.startLine)-\(table.endLine): \(table.rowsSummary); columns: \(columns)")
            }
            if structure.tables.count > budget.maxTables {
                tableLines.append("  … \(structure.tables.count - budget.maxTables) more tables; page_read section=\"T\(budget.maxTables + 1)\" reads the next")
            }
        }
        let e = structure.elements
        let elementsLine = "Elements: \(e.links) links, \(e.buttons) buttons, \(e.inputs) inputs, \(e.selects) selects"
            + (e.other > 0 ? ", \(e.other) other clickable" : "")

        let reserveForFirstLines = min(2_000, budget.maxChars / 4)
        let sectionBudget = budget.maxChars - reserveForFirstLines
            - chars(out) - chars(tableLines) - elementsLine.count - 1
        out.append(contentsOf: sectionLines(structure, budget: budget, charBudget: sectionBudget))
        out.append(contentsOf: tableLines)
        out.append(elementsLine)

        // First lines: as many as fit what is left, at most `maxFirstLines`.
        let width = String(lineCount).count
        var remainingChars = budget.maxChars - chars(out)
        let remainingLines = budget.maxLines - out.count - 1
        var first: [String] = []
        for (index, line) in snapshot.lines.prefix(min(budget.maxFirstLines, max(0, remainingLines))).enumerated() {
            let numbered = numberedLine(index + 1, clip(line, maxFirstLineChars), width: width)
            guard numbered.count + 1 <= remainingChars - 30 else { break }
            remainingChars -= numbered.count + 1
            first.append(numbered)
        }
        if !first.isEmpty {
            out.append("First lines (L1-\(first.count)):")
            out.append(contentsOf: first)
        }
        return out.joined(separator: "\n")
    }

    /// The `Sections` block: every section when there are few, otherwise the shallower levels,
    /// and always within `charBudget`, saying how many it left out.
    static func sectionLines(_ structure: PageStructure, budget: Budget, charBudget: Int) -> [String] {
        guard !structure.sections.isEmpty else {
            return ["Sections: none (the page has no headings or landmarks)"]
        }
        var listed = structure.sections
        let minLevel = listed.map(\.level).min() ?? 1
        if !structure.sectionsAreLandmarks, listed.count > budget.maxHeadings {
            for depth in [1, 0] {
                listed = structure.sections.filter { $0.level <= minLevel + depth }
                if listed.count <= budget.maxHeadings { break }
            }
        }
        if listed.count > budget.maxHeadings { listed = Array(listed.prefix(budget.maxHeadings)) }

        var lines = [structure.sectionsAreLandmarks ? "Sections (no headings; page regions instead) (lines, size):" : "Sections (lines, size):"]
        var used = lines[0].count + 1
        var shown = 0
        // On a page with code the heading pattern below also finds its `#` comment lines: said, so
        // such a match is not taken for a heading.
        let codeNote = structure.hasCodeBlocks && !structure.sectionsAreLandmarks
            ? " (on this page also `#` lines inside ``` code blocks, which are code, not headings)" : ""
        // Leave room for the line that says what was left out.
        let noteRoom = 160 + codeNote.count
        for section in listed {
            let indent = String(repeating: " ", count: 2 + 2 * max(0, section.level - minLevel))
            let title = section.displayTitle(limit: maxTitleChars)
            let line = "  §\(section.number) L\(section.line)-\(section.endLine) ~\(compactTokens(section.approxTokens))\(indent)\(title)"
            if used + line.count + 1 > charBudget - noteRoom { break }
            lines.append(line)
            used += line.count + 1
            shown += 1
        }
        let leftOut = structure.sections.count - shown
        if leftOut > 0 {
            if structure.sectionsAreLandmarks {
                lines.append("  … \(leftOut) more regions not listed; page_read section=\"§N\" reads any of them")
            } else {
                lines.append("  … \(leftOut) more headings not listed; page_grep with regex:true and the pattern "
                    + "^#|\" h[1-6]\\} lists every heading\(codeNote), and page_read section=\"§N\" reads any of them")
            }
        }
        return lines
    }

    // MARK: Formatting

    /// `  127| text`, the number right-aligned to `width`.
    static func numberedLine(_ number: Int, _ text: String, width: Int, marker: Character = " ") -> String {
        let digits = String(number)
        let pad = String(repeating: " ", count: max(0, width - digits.count))
        return "\(marker) \(pad)\(digits)| \(text)"
    }

    static func clip(_ text: String, _ limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(max(0, limit - 1))) + "…"
    }

    /// `38,200`: thousands grouped with commas, whatever the locale.
    static func grouped(_ value: Int) -> String {
        let digits = String(abs(value))
        var out: [Character] = []
        for (offset, digit) in digits.reversed().enumerated() {
            if offset > 0, offset % 3 == 0 { out.append(",") }
            out.append(digit)
        }
        return (value < 0 ? "-" : "") + String(out.reversed())
    }

    /// `9.1k`, or the plain number under a thousand.
    static func compactTokens(_ tokens: Int) -> String {
        guard tokens >= 1_000 else { return String(tokens) }
        let tenths = (tokens + 50) / 100
        return "\(tenths / 10).\(tenths % 10)k"
    }

    private static func chars(_ lines: [String]) -> Int {
        lines.reduce(0) { $0 + $1.count + 1 }
    }
}

/// The largest page, in estimated tokens (characters / 4), that a read still shows whole when
/// `pageOutline` is on: `ALOHAJET_PAGE_OUTLINE_MIN_TOKENS`, default 3,000. Read with `getenv`
/// so a change is seen on the next read.
func pageOutlineMinTokens() -> Int {
    guard let raw = getenv("ALOHAJET_PAGE_OUTLINE_MIN_TOKENS"),
          let value = Int(String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines)),
          value >= 0
    else { return 3_000 }
    return value
}
