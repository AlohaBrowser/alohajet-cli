import Foundation
import ToolABI

/// The executable `page_grep` tool: finds lines in the page in use, the way grep finds them in a
/// file, over the same line-numbered snapshot `page_read` reads and the outline describes.
///
/// WHY. A big page shown whole is paid for on every remaining round, and most of it is never
/// looked at again; shown as an outline, it needs a way to reach the one row or button the task
/// is about. A search that returns that line, its neighbours, the section it is in and, in a
/// table, the header row that says what each column means, is that way -- at a fraction of a
/// re-read.
@MainActor public final class PageGrepExecutorTool: ExecutorTool {
    public let name = "page_grep"

    public init() {}

    static let defaultContext = 2
    static let maxContext = 10
    static let defaultMaxMatches = 30
    static let maxMaxMatches = 100

    public func execute(_ input: WorkflowValue?, _ context: ToolExecutionContext) async throws -> RawToolResult {
        guard let pattern = PageToolInput.string(input, "pattern"), !pattern.isEmpty else {
            return RawToolResult(output: "page_grep requires a \"pattern\": the text to find on the page.", isError: true)
        }
        let isRegex = PageToolInput.bool(input, "regex") ?? false
        let contextLines = clampedInt(input, "context", 0...Self.maxContext, default: Self.defaultContext)
        let maxMatches = clampedInt(input, "max_matches", 1...Self.maxMaxMatches, default: Self.defaultMaxMatches)
        // Checked before the page is touched: a pattern that cannot match costs no read.
        let matcher: PageGrep.Matcher
        switch PageGrep.matcher(pattern, regex: isRegex) {
        case let .success(made): matcher = made
        case let .failure(refusal): return RawToolResult(output: refusal.message, isError: true)
        }

        switch await resolveInUseTab(name, context) {
        case let .failure(errorResult):
            return errorResult
        case let .success(tab):
            switch try await currentPageSnapshot(name, tab, context) {
            case let .failure(errorResult):
                return tab.naming(errorResult)
            case let .success(lookup):
                let matches: [PageGrep.Match]
                switch await PageGrep.matches(in: lookup.snapshot.lines, matcher, signal: context.signal) {
                case let .found(found):
                    matches = found
                case .tooSlow:
                    let refusal = PageGrep.tooSlowRefusal(pattern)
                    return tab.naming(RawToolResult(
                        output: [lookup.note, refusal].compactMap { $0 }.joined(separator: "\n"), isError: true))
                case .stopped:
                    return tab.naming(RawToolResult(output: executionStoppedError, isError: true))
                }
                let body = PageGrep.render(
                    lookup.snapshot, pattern: pattern, matcher: matcher, matches: matches,
                    context: contextLines, maxMatches: maxMatches, tabId: tab.id)
                let output = [lookup.note, body].compactMap { $0 }.joined(separator: "\n")
                return tab.naming(RawToolResult(output: output))
            }
        }
    }
}

enum PageGrep {
    /// The whole output, header and notes included, stays under these: a host cuts a result over
    /// 200 lines or 50,000 characters, keeping its head and tail -- the matches in the middle are
    /// what that cut would drop.
    static let maxOutputLines = 150
    static let maxOutputChars = 12_000
    /// One line of output, clipped around the match: a `<select>` prints all its options on one
    /// line, and a search for one option must not return all of them.
    static let maxLineChars = 400
    /// Room kept for the lines that are not page lines: the header, the fence, the "more" line
    /// and a staleness note.
    static let reservedLines = 6
    static let reservedChars = 700

    /// How long the matching of one search may take, all lines together.
    static let timeLimit: Duration = .seconds(2)

    struct Refusal: Error, Equatable {
        let message: String
    }

    /// A matching line: its 1-based number and where on it the pattern matched.
    typealias Match = (line: Int, range: Range<String.Index>)

    nonisolated enum Matcher: Sendable {
        case literal(String)
        case regex(NSRegularExpression)

        /// Where the pattern first matches `line`, or nil; `giveUp` is asked now and then during
        /// a long match and stops it when it says so, leaving nil.
        func firstMatch(in line: String, giveUp: () -> Bool = { false }) -> Range<String.Index>? {
            switch self {
            case let .literal(needle):
                return line.range(of: needle, options: [.caseInsensitive])
            case let .regex(expression):
                let whole = NSRange(line.startIndex..<line.endIndex, in: line)
                var found: NSRange?
                // `.reportProgress` calls back during a match as well as after it: the one way
                // to stop an expression that backtracks without end, which `firstMatch` cannot.
                // Linux's Foundation takes the block as escaping; it still runs it only during
                // this call, so `giveUp` may be used inside it.
                withoutActuallyEscaping(giveUp) { giveUp in
                    expression.enumerateMatches(in: line, options: [.reportProgress], range: whole) { match, _, stop in
                        if let match {
                            found = match.range
                            stop.pointee = true
                        } else if giveUp() {
                            stop.pointee = true
                        }
                    }
                }
                guard let found else { return nil }
                return Range(found, in: line) ?? line.startIndex..<line.startIndex
            }
        }
    }

    enum MatchOutcome {
        case found([Match])
        /// The time limit ran out first.
        case tooSlow
        /// The turn was stopped.
        case stopped
    }

    /// Every match in `lines`, found OFF the main actor, within ``timeLimit`` and the turn's
    /// abort.
    ///
    /// WHY. A regular expression comes from the model, and the engine backtracks: `(a+)+$` over
    /// one line of 27 `a`s and a `!` takes seconds, each more character doubles it, and a page
    /// line can be a thousand characters long. On the main actor that would freeze the tool
    /// server, or the app hosting it, for as long as it ran.
    static func matches(in lines: [String], _ matcher: Matcher, signal: AbortSignal?,
                        timeLimit: Duration = PageGrep.timeLimit) async -> MatchOutcome {
        let stop = MatchStop()
        let token = signal?.onAbort { stop.set() }
        defer { if let token { signal?.removeAbortListener(token) } }
        let deadline = ContinuousClock.now + timeLimit
        let found = await Task.detached(priority: .userInitiated) {
            PageGrep.findMatches(lines, matcher, deadline: deadline, stop: { stop.isSet })
        }.value
        if signal?.aborted == true { return .stopped }
        return found.map { .found($0) } ?? .tooSlow
    }

    /// The matches in `lines`, or nil when `deadline` passed or `stop` said so before the last
    /// line was searched.
    nonisolated static func findMatches(
        _ lines: [String], _ matcher: Matcher, deadline: ContinuousClock.Instant, stop: () -> Bool
    ) -> [Match]? {
        var found: [Match] = []
        var givenUp = false
        func giveUp() -> Bool {
            if !givenUp, stop() || ContinuousClock.now >= deadline { givenUp = true }
            return givenUp
        }
        for (index, line) in lines.enumerated() {
            if giveUp() { return nil }
            if let range = matcher.firstMatch(in: line, giveUp: giveUp) { found.append((index + 1, range)) }
        }
        return givenUp ? nil : found
    }

    static func tooSlowRefusal(_ pattern: String) -> String {
        "page_grep: the expression \"\(PageOutline.clip(pattern, 120))\" took too long to match on this page "
            + "and was stopped. Simplify it -- a repeat inside a repeat, such as (a+)+, can take forever -- "
            + "or pass regex:false to search for the text as written."
    }

    /// A case-insensitive literal, or a case-insensitive regular expression matched line by line.
    /// An expression that does not parse is refused with the parser's own words, so the caller can
    /// fix it in one retry.
    static func matcher(_ pattern: String, regex: Bool) -> Result<Matcher, Refusal> {
        guard regex else { return .success(.literal(pattern)) }
        do {
            return .success(.regex(try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])))
        } catch {
            // Foundation only says the value is invalid; Swift's own parser says why.
            var reason = "it is not a valid regular expression"
            do { _ = try Regex(pattern) } catch let parse { reason = "\(parse)" }
            return .failure(Refusal(message: "page_grep: the pattern \"\(pattern)\" is not a valid regular expression: "
                + "\(reason). Fix it, or pass regex:false to search for the text as written."))
        }
    }

    /// ``render(_:pattern:matcher:matches:context:maxMatches:tabId:)`` with the matches found
    /// here, on the caller's actor, within ``timeLimit``.
    static func render(_ snapshot: PageSnapshot, pattern: String, matcher: Matcher, context: Int, maxMatches: Int,
                       tabId: String? = nil) -> String {
        guard let matches = findMatches(snapshot.lines, matcher, deadline: .now + timeLimit, stop: { false }) else {
            return tooSlowRefusal(pattern)
        }
        return render(snapshot, pattern: pattern, matcher: matcher, matches: matches,
                      context: context, maxMatches: maxMatches, tabId: tabId)
    }

    /// `tabId`: the tab the snapshot is of, named in the header -- the tab in use, which need not
    /// be the tab whose outline the model is holding.
    static func render(_ snapshot: PageSnapshot, pattern: String, matcher: Matcher, matches: [Match],
                       context: Int, maxMatches: Int, tabId: String? = nil) -> String {
        let lines = snapshot.lines
        let lineCount = lines.count
        let quoted = "page_grep \"\(PageOutline.clip(pattern, 120))\""
        let source = snapshotName(snapshot, tabId: tabId)
        guard !matches.isEmpty else {
            let hint: String
            if case .regex = matcher {
                hint = "Try a shorter or different expression."
            } else {
                hint = "Try a shorter or different term, or regex:true with alternatives such as price|cost."
            }
            return "\(quoted): no matches in \(source) "
                + "(\(PageOutline.grouped(lineCount)) lines searched). \(hint)"
        }
        let header = "\(quoted): \(matches.count) \(matches.count == 1 ? "match" : "matches") in \(source) "
            + "(\(PageOutline.grouped(lineCount)) lines)"

        // The windows of the first `maxMatches` matches, overlapping and touching ones merged.
        var groups: [ClosedRange<Int>] = []
        for match in matches.prefix(maxMatches) {
            let window = max(1, match.line - context)...min(lineCount, match.line + context)
            if let last = groups.last, window.lowerBound <= last.upperBound + 1 {
                groups[groups.count - 1] = last.lowerBound...max(last.upperBound, window.upperBound)
            } else {
                groups.append(window)
            }
        }
        let matchRanges = Dictionary(matches.map { ($0.line, $0.range) }, uniquingKeysWith: { first, _ in first })

        let width = String(lineCount).count
        let lineBudget = maxOutputLines - reservedLines
        let charBudget = maxOutputChars - reservedChars
        var out: [String] = []
        var used = 0
        var shown = 0
        var full = false
        func add(_ line: String) -> Bool {
            guard out.count + 1 <= lineBudget, used + line.count + 1 <= charBudget else { full = true; return false }
            out.append(line)
            used += line.count + 1
            return true
        }
        groupLoop: for (index, group) in groups.enumerated() {
            if index > 0, !add("--") { break }
            // The section of the group's first MATCH: its first line is context, and a match on
            // a section's own heading has the previous section's last lines above it.
            let firstMatch = group.first { matchRanges[$0] != nil } ?? group.lowerBound
            if let section = snapshot.structure.section(containing: firstMatch) {
                if !add("§\(section.number) \(section.displayTitle(limit: 120)) (L\(section.line))") { break }
            }
            // Inside a table, its header row: a cell value means nothing without its column.
            if let table = snapshot.structure.table(containing: firstMatch), table.headerLine < group.lowerBound {
                let headerRow = PageOutline.clip(lines[table.headerLine - 1], maxLineChars)
                if !add(PageOutline.numberedLine(table.headerLine, headerRow, width: width)) { break }
            }
            for number in group {
                let text = lines[number - 1]
                let range = matchRanges[number]
                let shownText = clip(text, around: range, limit: maxLineChars)
                if !add(PageOutline.numberedLine(number, shownText, width: width, marker: range == nil ? " " : ">")) {
                    break groupLoop
                }
                if range != nil { shown += 1 }
            }
        }

        var result = header + "\n" + wrapPageMarkdown(out.joined(separator: "\n"))
        let notShown = matches.count - shown
        if notShown > 0 {
            result += "\n… \(notShown) more \(notShown == 1 ? "match" : "matches") not shown — "
                + "narrow the pattern or page_read a range"
                + (full ? "" : " (max_matches is \(maxMatches))")
        }
        return result
    }

    /// `snapshot v3`, or `snapshot v3 of tab ID` when the tab is known.
    static func snapshotName(_ snapshot: PageSnapshot, tabId: String?) -> String {
        "snapshot v\(snapshot.version)" + (tabId.map { " of tab \($0)" } ?? "")
    }

    /// `text` cut to `limit` characters around the match, `…` marking each cut side; the start of
    /// the line when there is no match.
    static func clip(_ text: String, around range: Range<String.Index>?, limit: Int) -> String {
        guard text.count > limit else { return text }
        guard let range else { return PageOutline.clip(text, limit) }
        let span = limit - 2
        let matchStart = text.distance(from: text.startIndex, to: range.lowerBound)
        let matchLength = text.distance(from: range.lowerBound, to: range.upperBound)
        let center = matchStart + matchLength / 2
        let end = min(text.count, max(0, center - span / 2) + span)
        let start = max(0, end - span)
        let slice = String(text.dropFirst(start).prefix(end - start))
        return (start > 0 ? "…" : "") + slice + (end < text.count ? "…" : "")
    }
}

/// The stop a search's matching is asked about from off the main actor: set by the turn's abort,
/// on the main actor.
private nonisolated final class MatchStop: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false

    func set() {
        lock.lock(); stopped = true; lock.unlock()
    }

    var isSet: Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped
    }
}
