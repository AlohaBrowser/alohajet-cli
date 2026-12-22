import Foundation

// MARK: - The page's filters and sort, in every read (ALOHAJET_READ_FILTER_SUMMARY)
//
// WHY. Of Online-Mind2Web run 7's 73 majority failures (llmdex 50381141808 + 50381169619) about nine
// were "a filter the site offered was not used": the constraint was typed into the search box instead
// (Best Buy's "M.2 2280" form-factor checkbox for "internal M2 Samsung SSD", 515f2e58; brand / IPS on
// Google Shopping, 7fff8286; vegetarian / capsule on CVS, afcebfed). On four of the five main cases the
// agent's page reads never CONTAINED the filter options: the reads were cut by the observation cap
// (25 of 33 reads, 34 of 37) or the facets were chips and buttons, not checkbox lines. The agent cannot
// use a filter it never sees, and it cannot tell an applied filter from an offered one.
//
// WHAT. A bounded trailer, appended AFTER the cap like ``AgentDOMService/formFieldTrailer(_:renderedInto:)``
// and built from the walk's own nodes (no extra page query): every checkbox and radio with its state,
// chips and toggles with `aria-pressed` / `aria-checked` / `aria-selected`, dropdowns with their current
// choice, and sliders with their value and range. Controls that are ON come first, then dropdowns and
// sliders, then the ones that are OFF, at most ``maxLines``. `[not in the view above]` marks an id the
// capped view does not show, as the form-field trailer does.
//
// OFF BY DEFAULT. `ALOHAJET_READ_FILTER_SUMMARY=1` turns it on; off, a read is what it was.
public enum FilterSummary {

    public static let environmentKey = "ALOHAJET_READ_FILTER_SUMMARY"

    /// Read via `getenv` so a test's `setenv` is seen at once (as `readOnScreenFirstEnabled`).
    public static func isEnabled() -> Bool {
        guard let raw = getenv(environmentKey) else { return false }
        switch String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "yes", "on": return true
        default: return false
        }
    }

    public static let maxLines = 30
    static let maxLabelChars = 50

    enum Kind: Int, Comparable {
        case on = 0, choice = 1, off = 2
        static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
    }

    struct Entry {
        let kind: Kind
        let text: String
        let id: String
    }

    static func squash(_ s: String?) -> String {
        guard let s else { return "" }
        let t = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count > maxLabelChars ? String(t.prefix(maxLabelChars)) + "…" : t
    }

    /// A control's name: its own words, else its label's.
    static func label(_ node: DomNode, parentOf: [String: DomNode]) -> String {
        let a = node.element.attributes
        for candidate in [a["aria-label"], node.content.comprehensiveText, node.element.textContent, node.element.childText,
                          a["title"]] {
            let s = squash(candidate)
            if !s.isEmpty { return s }
        }
        var p = parentOf[node.id]
        for _ in 0..<3 {
            guard let parent = p else { break }
            let s = squash(parent.content.comprehensiveText ?? parent.element.textContent)
            if !s.isEmpty { return s }
            p = parentOf[parent.id]
        }
        return squash(a["name"] ?? a["value"])
    }

    /// A dropdown's name WITHOUT its options: a `<select>`'s own text is every option it holds ("ID State
    /// AK AL AR AS AZ ..." in run 8's reads). Its name attributes, else its label's text with the option
    /// texts taken out, else nothing.
    static func selectLabel(_ node: DomNode, options: [DomSelectOption], parentOf: [String: DomNode]) -> String {
        let a = node.element.attributes
        for candidate in [a["aria-label"], a["title"]] {
            let s = squash(candidate)
            if !s.isEmpty { return s }
        }
        if let parent = parentOf[node.id] {
            var text = parent.content.comprehensiveText ?? parent.element.textContent ?? ""
            for option in options {
                for piece in [option.text, option.value].compactMap({ $0 }) where !piece.isEmpty {
                    text = text.replacingOccurrences(of: piece, with: " ")
                }
            }
            let s = squash(text)
            if !s.isEmpty { return s }
        }
        return squash(a["name"] ?? a["id"])
    }

    static func entry(_ node: DomNode, parentOf: [String: DomNode]) -> Entry? {
        guard !node.id.isEmpty else { return nil }
        let a = node.element.attributes
        let tag = node.element.tagName.lowercased()
        let type = (a["type"] ?? node.content.inputData?.type ?? "").lowercased()
        let role = (a["role"] ?? "").lowercased()
        // Sliders: a native range input, or role=slider.
        if (tag == "input" && type == "range") || role == "slider" {
            let value = node.content.inputData?.value ?? a["aria-valuetext"] ?? a["aria-valuenow"] ?? a["value"] ?? "?"
            let lo = a["min"] ?? a["aria-valuemin"] ?? "", hi = a["max"] ?? a["aria-valuemax"] ?? ""
            let range = lo.isEmpty && hi.isEmpty ? "" : " (\(lo)–\(hi))"
            let settable = tag == "input" ? SliderInput.isEnabled() : SliderInput.isAriaEnabled()
            let how = settable ? "; set it with page_type text=<number>" : ""
            return Entry(kind: .choice, text: "slider \(label(node, parentOf: parentOf)): \(squash(value))\(range)\(how)", id: node.id)
        }
        if tag == "select", let options = node.content.optionData?.options, !options.isEmpty {
            let chosen = options.filter(\.selected).map { squash($0.text ?? $0.value) }.joined(separator: ", ")
            return Entry(kind: .choice, text: "dropdown \(selectLabel(node, options: options, parentOf: parentOf)): \(chosen.isEmpty ? "(none)" : chosen)", id: node.id)
        }
        var on: Bool?
        if tag == "input", type == "checkbox" || type == "radio" {
            on = node.content.inputData?.checked
        } else if ["checkbox", "radio", "switch", "menuitemcheckbox", "menuitemradio", "option", "tab"].contains(role) {
            on = (a["aria-checked"] ?? a["aria-selected"]).map { $0 == "true" }
        } else if let pressed = a["aria-pressed"] {
            on = pressed == "true"
        }
        guard let isOn = on else { return nil }
        let name = label(node, parentOf: parentOf)
        guard !name.isEmpty else { return nil }
        return Entry(kind: isOn ? .on : .off, text: (isOn ? "[on] " : "[off] ") + name, id: node.id)
    }

    /// The trailer, or "" when the page has no such control. `view` is the capped read.
    public static func trailer(_ nodes: [DomNode], renderedInto view: String) -> String {
        var parentOf: [String: DomNode] = [:]
        for node in nodes { for child in node.children { parentOf[child] = node } }
        var entries: [Entry] = []
        var seen = Set<String>()
        for node in nodes {
            // A styled-away checkbox is the usual custom facet; its label is what shows.
            let shown = node.positioning.isVisible || (parentOf[node.id]?.positioning.isVisible ?? false)
            guard shown, let e = entry(node, parentOf: parentOf), !seen.contains(e.text) else { continue }
            seen.insert(e.text)
            entries.append(e)
        }
        if entries.isEmpty { return "" }
        let kept = entries.enumerated().sorted { ($0.element.kind, $0.offset) < ($1.element.kind, $1.offset) }
            .prefix(maxLines).map(\.element)
        let lines = kept.map { e in
            "  \(e.text) \u{2014} \(e.id)" + (view.contains(e.id) ? "" : "  [not in the view above]")
        }
        let more = entries.count > kept.count ? "\n  (\(entries.count - kept.count) more not listed)" : ""
        return "FILTERS AND SORT ON THIS PAGE \u{2014} state now; click / select / type these ids:\n"
            + lines.joined(separator: "\n") + more
    }
}
