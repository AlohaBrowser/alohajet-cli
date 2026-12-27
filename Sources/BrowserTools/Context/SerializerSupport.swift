import Foundation

// MARK: - Token estimation

func replacingFirstUnderscoreWithSpace(_ value: String) -> String {
    guard let range = value.range(of: "_") else { return value }
    return value.replacingCharacters(in: range, with: " ")
}

public func estimateTokenCount(_ text: String?) -> Int {
    guard let text, !text.isEmpty else { return 0 }
    return Int(ceil(Double(text.count) / 4.0))
}

private func groupedDecimal(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.groupingSeparator = ","
    formatter.locale = Locale(identifier: "en_US")
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}

public func formatTokenCount(_ value: Double) -> String {
    groupedDecimal(Int(ceil(value)))
}

public func formatCompactTokenCount(_ value: Int) -> String {
    guard value >= 1000 else { return groupedDecimal(value) }
    let thousands = Double(value) / 1000.0
    if thousands.truncatingRemainder(dividingBy: 1) == 0 {
        return "\(Int(thousands))k"
    }
    return "\(String(format: "%.1f", thousands))k"
}

// MARK: - String utilities

public func stripLoneSurrogates(_ raw: String?) -> String {
    guard let raw, !raw.isEmpty else { return "" }
    let highSurrogates: ClosedRange<UInt32> = 0xD800...0xDBFF
    let lowSurrogates: ClosedRange<UInt32> = 0xDC00...0xDFFF
    let scalars = Array(raw.unicodeScalars)
    var result = String.UnicodeScalarView()
    for (index, scalar) in scalars.enumerated() {
        let paired: Bool
        if highSurrogates.contains(scalar.value) {
            paired = scalars.indices.contains(index + 1) && lowSurrogates.contains(scalars[index + 1].value)
        } else if lowSurrogates.contains(scalar.value) {
            paired = scalars.indices.contains(index - 1) && highSurrogates.contains(scalars[index - 1].value)
        } else {
            paired = true
        }
        if paired { result.append(scalar) }
    }
    return String(result)
}

public func escapeRegExp(_ raw: String) -> String {
    let special: Set<Character> = [".", "*", "+", "?", "^", "$", "{", "}", "(", ")", "|", "[", "]", "\\"]
    return raw.map { special.contains($0) ? "\\\($0)" : String($0) }.joined()
}

// MARK: - Regex helpers

func regexMatches(_ text: String, _ pattern: String, caseInsensitive: Bool = false) -> [String] {
    let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
    guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
    let ns = text as NSString
    let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
    return matches.map { ns.substring(with: $0.range) }
}

func regexFirstGroup(_ text: String, _ pattern: String, caseInsensitive: Bool = false) -> String? {
    let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
    guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
    let ns = text as NSString
    guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), match.numberOfRanges > 1 else { return nil }
    let range = match.range(at: 1)
    guard range.location != NSNotFound else { return nil }
    return ns.substring(with: range)
}

func fullMatch(_ text: String, _ pattern: String, caseInsensitive: Bool = false) -> Bool {
    let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
    guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return false }
    let ns = text as NSString
    guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return false }
    return match.range.location == 0 && match.range.length == ns.length
}

func containsMatch(_ text: String, _ pattern: String, caseInsensitive: Bool = false) -> Bool {
    let options: String.CompareOptions = caseInsensitive ? [.regularExpression, .caseInsensitive] : [.regularExpression]
    return text.range(of: pattern, options: options) != nil
}


// MARK: - Code fences

/// A fenced code block in the read's markdown: the 0-based lines of its opening and closing
/// fences, and how many backticks open it.
struct CodeFence: Equatable {
    let open: Int
    /// Nil when no line closes it: the block then runs to the last line.
    let close: Int?
    let ticks: Int
}

/// The code blocks of the read's lines, found the one way every reader of those lines must find
/// them: a line that starts at column 0 with three or more backticks and holds no other backtick
/// opens a block, and the next line of nothing but backticks, at least as many, closes it. Page
/// text can neither open nor close one: the serializer puts a backslash in front of any other
/// line that starts with three backticks (``escapingCodeFences``).
///
/// Only on a read that asks for code blocks (``DomSerializeOptions/codeBlocks``): on any other
/// read no line is escaped, and no reader looks for a block, so its lines read as they did before
/// blocks.
func codeFences(_ lines: [String]) -> [CodeFence] {
    var fences: [CodeFence] = []
    var open: (line: Int, ticks: Int)?
    for (index, line) in lines.enumerated() where line.hasPrefix("```") {
        let ticks = line.prefix { $0 == "`" }.count
        let rest = line.dropFirst(ticks)
        if let current = open {
            if ticks >= current.ticks, rest.allSatisfy({ $0 == " " || $0 == "\t" }) {
                fences.append(CodeFence(open: current.line, close: index, ticks: current.ticks))
                open = nil
            }
        } else if !rest.contains("`") {
            open = (index, ticks)
        }
    }
    if let current = open { fences.append(CodeFence(open: current.line, close: nil, ticks: current.ticks)) }
    return fences
}

/// For each line, whether it is code: inside a fenced block, its two fence lines included. A
/// `# comment` there is not a heading, a `|` line not a table row, and its spacing is the code's.
func fencedLineMask(_ lines: [String]) -> [Bool] {
    var mask = [Bool](repeating: false, count: lines.count)
    for fence in codeFences(lines) {
        for index in fence.open...(fence.close ?? lines.count - 1) { mask[index] = true }
    }
    return mask
}

/// Page text that starts like a code fence -- three backticks after nothing but blanks -- with a
/// backslash in front of the backticks, so no line outside a code block can open or close one
/// (``codeFences``): a paragraph reading "```not a fence" would otherwise hide every heading and
/// table after it from the outline. The blanks count because the read's whitespace pass may take
/// a tab or a no-break space away and leave the backticks at the start of the line. Applied on a
/// read that asks for code blocks only: any other read prints page text as it did before blocks.
func escapingCodeFences(_ text: String) -> String {
    guard text.contains("```") else { return text }
    return text.components(separatedBy: "\n").map { line in
        guard let start = line.firstIndex(where: { !$0.unicodeScalars.allSatisfy(CharacterSet.whitespaces.contains) }),
              line[start...].hasPrefix("```") else { return line }
        return String(line[..<start]) + "\\" + String(line[start...])
    }.joined(separator: "\n")
}

/// Whether a read holds a code block, or page text escaped so it opens none
/// (``escapingCodeFences``): such a read says how those lines read. Three backticks in the middle
/// of a sentence are neither.
func readHoldsCodeFenceLines(_ markdown: String) -> Bool {
    guard markdown.contains("```") else { return false }
    let lines = markdown.components(separatedBy: "\n")
    return !codeFences(lines).isEmpty || lines.contains { line in
        line.drop { $0.unicodeScalars.allSatisfy(CharacterSet.whitespaces.contains) }.hasPrefix("\\```")
    }
}
