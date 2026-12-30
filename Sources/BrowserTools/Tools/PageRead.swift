import Foundation
import ToolABI

/// The executable `page_read` tool: reads lines of the page in use by number, or one section or
/// table whole, from the line-numbered snapshot the outline describes and `page_grep` searches.
///
/// The model gets a big page as an outline -- `§3 L52-200 ~3.0k ## Laptops`, `T1 L120-460: 170
/// rows` -- and reads the part it needs, the way it would read a range of a source file it has
/// grepped, instead of the whole page again.
@MainActor public final class PageReadExecutorTool: ExecutorTool {
    public let name = "page_read"

    public init() {}

    public func execute(_ input: WorkflowValue?, _ context: ToolExecutionContext) async throws -> RawToolResult {
        let section = PageToolInput.string(input, "section")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let from = PageToolInput.number(input, "from").map(intSaturating)
        let to = PageToolInput.number(input, "to").map(intSaturating)
        // EITHER from OR section, refused here rather than in the schema: a top-level combinator
        // there makes a provider reject the whole request (see `objectSchema`).
        let target: PageRead.Target
        if let section, !section.isEmpty {
            target = .section(section)
        } else if let from {
            guard from >= 1 else {
                return RawToolResult(output: "page_read: from must be 1 or more (lines are numbered from 1); got \(from).", isError: true)
            }
            if let to, to < from {
                return RawToolResult(output: "page_read: to (\(to)) must not be before from (\(from)).", isError: true)
            }
            target = .lines(from: from, to: to)
        } else {
            return RawToolResult(
                output: "page_read needs either \"from\" (a line number, with an optional \"to\") or \"section\" "
                    + "(\"§3\" or \"T1\" from the outline, or words from a heading).",
                isError: true)
        }

        switch await resolveInUseTab(name, context) {
        case let .failure(errorResult):
            return errorResult
        case let .success(tab):
            switch try await currentPageSnapshot(name, tab, context) {
            case let .failure(errorResult):
                return tab.naming(errorResult)
            case let .success(lookup):
                // Line numbers from an older view now point somewhere else: when a range was asked
                // for, say where the sections are now so the next call can aim again.
                var listSections = false
                if case .lines = target, lookup.origin != .stored { listSections = true }
                let read = PageRead.render(lookup.snapshot, target, listSections: listSections, tabId: tab.id)
                let output = [lookup.note, read.output].compactMap { $0 }.joined(separator: "\n")
                return tab.naming(RawToolResult(output: output, isError: read.isError ? true : nil))
            }
        }
    }
}

enum PageRead {
    enum Target: Equatable {
        case lines(from: Int, to: Int?)
        /// `§3`, `T1`, or words of a heading.
        case section(String)
    }

    /// One call's share. A host cuts a result over 200 lines or 50,000 characters and keeps its
    /// head and tail, which for a range of lines is the start and the end with the middle gone --
    /// so the read stops short of that and says where to continue.
    static let maxOutputLines = 150
    static let maxOutputChars = 16_000
    /// Lines read when `to` is not given.
    static let defaultSpan = 150
    /// The longest single line returned. A `<select>` prints all its options on one line.
    static let maxLineChars = 2_000
    static let reservedLines = 6
    static let reservedChars = 700
    /// How many sections and tables a refreshed read lists before its lines.
    static let listedSections = 20
    static let listedTables = 5

    /// `tabId`: the tab the snapshot is of, named in the header -- the tab in use, which need not
    /// be the tab whose outline the model is holding.
    static func render(_ snapshot: PageSnapshot, _ target: Target, listSections: Bool = false,
                       tabId: String? = nil) -> (output: String, isError: Bool) {
        let structure = snapshot.structure
        let lineCount = snapshot.lines.count
        let source = PageGrep.snapshotName(snapshot, tabId: tabId)
        let first: Int
        let last: Int
        var label = ""
        // The section's heading is the page's own text, so it goes inside the fence, as the
        // first line there; outside it, only the number.
        var titleLine: String?
        switch target {
        case let .lines(from, to):
            guard from <= lineCount else {
                return ("page_read: from=\(from) is past the end — \(source) has "
                    + "\(PageOutline.grouped(lineCount)) lines.", true)
            }
            first = max(1, from)
            last = max(first, min(lineCount, to ?? (from + defaultSpan - 1)))
        case let .section(name):
            switch resolve(name, in: structure) {
            case let .section(section):
                first = section.line
                last = section.endLine
                label = " (§\(section.number))"
                titleLine = "§\(section.number) \(section.displayTitle(limit: 120)) (L\(section.line))"
            case let .table(table):
                first = table.startLine
                last = table.endLine
                label = " (T\(table.number): \(table.rowsSummary))"
            case nil:
                return (notFound(name, snapshot, tabId: tabId), true)
            }
        }

        var body: [String] = []
        if let titleLine { body.append(titleLine) }
        if listSections { body.append(contentsOf: sectionList(structure)) }
        let width = String(lineCount).count
        let lineBudget = maxOutputLines - reservedLines
        var used = body.reduce(0) { $0 + $1.count + 1 }
        let charBudget = maxOutputChars - reservedChars
        var shownLast = first - 1
        for number in first...last {
            let text = snapshot.lines[number - 1]
            let clipped = text.count > maxLineChars
                ? String(text.prefix(maxLineChars)) + "… [\(PageOutline.grouped(text.count - maxLineChars)) more characters on this line]"
                : text
            let line = PageOutline.numberedLine(number, clipped, width: width)
            guard body.count + 1 <= lineBudget, used + line.count + 1 <= charBudget else { break }
            body.append(line)
            used += line.count + 1
            shownLast = number
        }
        // A first line too long for the budget alone still comes back, clipped harder, so a read
        // always moves forward.
        if shownLast < first {
            let line = PageOutline.numberedLine(first, PageOutline.clip(snapshot.lines[first - 1], charBudget - used - 20), width: width)
            body.append(line)
            shownLast = first
        }

        var output = "\(source), lines \(first)-\(shownLast) of \(PageOutline.grouped(lineCount))\(label)\n"
            + wrapPageMarkdown(body.joined(separator: "\n"))
        if shownLast < last {
            output += "\n… continue with page_read from=\(shownLast + 1)"
            if case .section = target { output += " (this part ends at line \(last))" }
        } else if case let .lines(_, to) = target, let to, to > lineCount {
            output += "\n(the snapshot ends at line \(lineCount))"
        }
        return (output, false)
    }

    enum Resolved {
        case section(PageStructure.Section)
        case table(PageStructure.Table)
    }

    /// `§3` -> section 3, `T1` -> table 1, anything else -> the first section whose title contains
    /// it, ignoring case. A title passed back as the outline shows it -- `## Laptops`,
    /// `[Laptops and tablets] (h2)` -- is reduced to its words first.
    static func resolve(_ name: String, in structure: PageStructure) -> Resolved? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("§") {
            guard let number = Int(trimmed.dropFirst().trimmingCharacters(in: .whitespaces)),
                  let section = structure.sections.first(where: { $0.number == number }) else { return nil }
            return .section(section)
        }
        if let initial = trimmed.first, initial == "T" || initial == "t",
           let number = Int(trimmed.dropFirst()) {
            guard let table = structure.tables.first(where: { $0.number == number }) else { return nil }
            return .table(table)
        }
        let needle = headingWords(trimmed).lowercased()
        guard !needle.isEmpty else { return nil }
        return structure.sections.first { $0.title.lowercased().contains(needle) }.map { .section($0) }
    }

    /// `## Laptops` -> `Laptops`; `[Laptops and tablets] (h2)` -> `Laptops and tablets`; any other
    /// text as it is.
    static func headingWords(_ text: String) -> String {
        var words = Substring(text)
        if words.hasPrefix("#") {
            let hashes = words.prefix { $0 == "#" }
            if hashes.count <= 6, words.dropFirst(hashes.count).hasPrefix(" ") {
                words = words.dropFirst(hashes.count)
            }
        } else if words.hasPrefix("["), let close = words.lastIndex(of: "]") {
            let after = words[words.index(after: close)...].trimmingCharacters(in: .whitespaces)
            let level = after.hasPrefix("(h") && after.hasSuffix(")") ? after.dropFirst(2).dropLast() : ""
            if after.isEmpty || (level.count == 1 && level.allSatisfy(\.isNumber)) {
                words = words[words.index(after: words.startIndex)..<close]
            }
        }
        return words.trimmingCharacters(in: .whitespaces)
    }

    static func notFound(_ name: String, _ snapshot: PageSnapshot, tabId: String? = nil) -> String {
        let structure = snapshot.structure
        var text = "page_read: no section or table matches \"\(PageOutline.clip(name, 80))\" in "
            + "\(PageGrep.snapshotName(snapshot, tabId: tabId))."
        if structure.sections.isEmpty && structure.tables.isEmpty {
            text += " This page has no headings, regions or tables; read it by line with from and to."
            return text
        }
        text += " Pass \"§N\" or \"TN\" from this list, or words from a heading:\n"
        text += wrapPageMarkdown(sectionList(structure).joined(separator: "\n"))
        return text
    }

    /// A short list of where the sections and tables are: what a refreshed read and a failed lookup
    /// both need to aim the next call.
    static func sectionList(_ structure: PageStructure) -> [String] {
        var lines: [String] = []
        if !structure.sections.isEmpty {
            lines.append("Sections:")
            for section in structure.sections.prefix(listedSections) {
                lines.append("  §\(section.number) L\(section.line)-\(section.endLine) \(section.displayTitle(limit: 80))")
            }
            if structure.sections.count > listedSections {
                lines.append("  … \(structure.sections.count - listedSections) more")
            }
        }
        if !structure.tables.isEmpty {
            lines.append("Tables:")
            for table in structure.tables.prefix(listedTables) {
                lines.append("  T\(table.number) L\(table.startLine)-\(table.endLine): \(table.rowsSummary)")
            }
            if structure.tables.count > listedTables {
                lines.append("  … \(structure.tables.count - listedTables) more")
            }
        }
        return lines
    }
}
