import Foundation
import ToolABI

// MARK: - DOM serialization model

public struct DomElement: Sendable {
    public var tagName: String
    public var attributes: [String: String]
    public var textContent: String?
    public var childText: String?
    /// WHERE THE ELEMENT STANDS, as the in-page walker computed it against the LIVE document:
    /// `/body/div[3]/form/input[2]`, one segment per ancestor, an index only where the parent
    /// has several children of that tag (`getSiblingIndex` in the walker counts same-tag
    /// siblings, so the index is `nth-of-type`). Top-document only: the walker sends none for a
    /// node inside an iframe or a shadow root, whose path would not resolve on this document.
    ///
    /// The walker has always shipped this (`element.xpath` in its payload); `parseDomNode`
    /// dropped it, so the receipt's durable selector could only ever be an id, a test hook, a
    /// name, an input type or a stable class -- and measured over 273 mined WebArena
    /// trajectories (llmdex, 2026-09-13) that left most clicks with no selector at all. `nil`
    /// when the walker gave none, so nothing else changes.
    public var xpath: String?
    public init(tagName: String, attributes: [String: String] = [:], textContent: String? = nil, childText: String? = nil,
                xpath: String? = nil) {
        self.tagName = tagName
        self.attributes = attributes
        self.textContent = textContent
        self.childText = childText
        self.xpath = xpath
    }
}

public struct DomInputData: Sendable {
    public var type: String?
    public var placeholder: String?
    public var required: Bool
    public var disabled: Bool?
    /// WHAT THE FIELD ACTUALLY CONTAINS. The in-page walker has always captured it
    /// (`extractInputData`), `parseDomNode` never read `inputData` at all, and the serializer
    /// therefore rendered `input("From")` whether the box was empty, held `01/01/2023`, or held
    /// `1/1/23`.
    ///
    /// So an agent could not verify anything it typed, on any site. Measured on WebArena rows
    /// 705-713, whose `program_html` gold is the field's exact value
    /// (`document.querySelector('[id="sales_report_from"]').value`, exact_match "1/1/2023"): the
    /// model was graded on a string it was structurally unable to read. Its context showed the
    /// same `input("From")` line on steps 3 through 11 while it typed, saw no change, and typed
    /// again. A taught rule in that same context instructs "THEN READ THE FIELD BACK AND LEAVE
    /// WHAT IT SHOWS" -- an instruction the serializer made impossible to follow.
    ///
    /// `<select>` has always rendered its current selection. This is the same courtesy for the
    /// controls whose whole purpose is to hold a value.
    public var value: String?
    /// Set at parse time for a field whose contents must never be serialized into a model's
    /// context: a password box, or one a site marks as a credential/payment field. The value is
    /// replaced by a marker, so the model still learns the field is FILLED without being handed
    /// what is in it.
    public var isSecret: Bool
    /// WHETHER A CHECKBOX OR RADIO IS TICKED, nil for every other kind of field. The walker has
    /// always read `input.checked`; nothing carried it, so a checkbox rendered
    /// `input(checkbox, "on", value="on")` ticked or not -- and "on" is only the value the form
    /// would submit. On the-internet's /checkboxes (W4, 2026-10-18) the model asked for seven
    /// screenshots and still could not tell which box was ticked (11 rounds for a 4-round task).
    public var checked: Bool?
    /// A tri-state checkbox ("select all" over a partial selection): the page set
    /// `input.indeterminate`, and the box reads "partly checked" whatever `checked` says.
    public var indeterminate: Bool
    public init(type: String? = nil, placeholder: String? = nil, required: Bool = false,
                disabled: Bool? = nil, value: String? = nil, isSecret: Bool = false, checked: Bool? = nil,
                indeterminate: Bool = false) {
        self.type = type
        self.placeholder = placeholder
        self.required = required
        self.disabled = disabled
        self.value = value
        self.isSecret = isSecret
        self.checked = checked
        self.indeterminate = indeterminate
    }
}

public struct DomSelectOption: Sendable {
    public var text: String?
    public var value: String?
    public var selected: Bool
    /// The `<optgroup label>` the option sits under, nil outside a group.
    public var group: String?
    public init(text: String? = nil, value: String? = nil, selected: Bool = false, group: String? = nil) {
        self.text = text
        self.value = value
        self.selected = selected
        self.group = group
    }
}

public struct DomOptionData: Sendable {
    public var options: [DomSelectOption]
    public var multiple: Bool
    public init(options: [DomSelectOption] = [], multiple: Bool = false) {
        self.options = options
        self.multiple = multiple
    }
}

/// One piece of a code block as the walker read it (`preformattedSegmentsOf` in
/// DomTreeScript.swift): the block's text exactly as the page holds it, or a control inside it --
/// its id, and its own text as shown, for when it does not print as a control.
public enum PreformattedSegment: Sendable, Equatable {
    case text(String)
    case control(id: String, text: String)
}

public struct DomContent: Sendable {
    public var comprehensiveText: String?
    public var inputData: DomInputData?
    public var optionData: DomOptionData?
    /// The text of the outermost visible `<pre>`, in order, when the node is one: it prints as one
    /// fenced code block (``preformattedBlock``). Nil for every other node.
    ///
    /// A typed field rather than an `aloha-*` attribute: segments are a list, and an attribute
    /// holding JSON would have to be parsed again wherever a node's attributes are read.
    public var preformatted: [PreformattedSegment]?
    public init(comprehensiveText: String? = nil, inputData: DomInputData? = nil, optionData: DomOptionData? = nil,
                preformatted: [PreformattedSegment]? = nil) {
        self.comprehensiveText = comprehensiveText
        self.inputData = inputData
        self.optionData = optionData
        self.preformatted = preformatted
    }
}

/// Identity of the element that visually covers an interactive node at its click point,
/// as determined by the in-page hit-test (`document.elementFromPoint`, pointer-events aware).
/// Present only on interactive nodes the serializer found occluded; `nil` otherwise.
public struct OccluderRef: Sendable, Equatable {
    /// The covering element's `aloha-id`, when it is itself a tracked node the agent can act on.
    public var alohaId: String?
    public var tag: String
    public var role: String?
    public var text: String?
    /// How many interactive nodes this cover hides (the walk counts them per cover).
    public var coveredCount: Int?
    /// How many controls the cover itself holds. A backdrop holds none and should be closed; a
    /// panel, drawer or dialog holding controls is part of the page and should be USED.
    public var controlCount: Int?
    public init(alohaId: String? = nil, tag: String, role: String? = nil, text: String? = nil,
                coveredCount: Int? = nil, controlCount: Int? = nil) {
        self.alohaId = alohaId
        self.tag = tag
        self.role = role
        self.text = text
        self.coveredCount = coveredCount
        self.controlCount = controlCount
    }
}

/// One scroll axis of a scrollable container, in CSS pixels.
public struct ScrollAxis: Sendable, Equatable {
    public var offset: Int
    public var scrollSize: Int
    public var clientSize: Int
    public init(offset: Int, scrollSize: Int, clientSize: Int) {
        self.offset = offset
        self.scrollSize = scrollSize
        self.clientSize = clientSize
    }
}

/// Scroll state of a container the walker found scrollable. `vertical`/`horizontal` are present
/// only for the axes that actually overflow. `centeredChild` holds the trimmed text of the child
/// sitting at the container's center when it looks like a value-selector wheel (e.g. "22:00"),
/// giving the agent the current selection in addition to the scroll position.
public struct ScrollDescriptor: Sendable, Equatable {
    public var vertical: ScrollAxis?
    public var horizontal: ScrollAxis?
    public var centeredChild: String?
    public init(vertical: ScrollAxis? = nil, horizontal: ScrollAxis? = nil, centeredChild: String? = nil) {
        self.vertical = vertical
        self.horizontal = horizontal
        self.centeredChild = centeredChild
    }
}

public struct DomInteractivity: Sendable {
    public var isInteractive: Bool
    public var isInput: Bool
    public var isSelect: Bool
    public var isHighlighted: Bool
    public var isTopElement: Bool
    public var isFileInput: Bool
    /// What covers this interactive node, when the hit-test found it occluded. Drives the
    /// `[occluded …]` annotation.
    public var occludedBy: OccluderRef?
    public init(isInteractive: Bool = false, isInput: Bool = false, isSelect: Bool = false, isHighlighted: Bool = false, isTopElement: Bool = false, isFileInput: Bool = false, occludedBy: OccluderRef? = nil) {
        self.isInteractive = isInteractive
        self.isInput = isInput
        self.isSelect = isSelect
        self.isHighlighted = isHighlighted
        self.isTopElement = isTopElement
        self.isFileInput = isFileInput
        self.occludedBy = occludedBy
    }
}

public struct DomPositioning: Sendable {
    public var distanceToViewportBorder: Int
    public var isInViewport: Bool
    public var isVisible: Bool
    /// Scroll geometry when this element is a scrollable container; drives the `[scrollable …]`
    /// annotation.
    public var scroll: ScrollDescriptor?
    public init(distanceToViewportBorder: Int = 0, isInViewport: Bool = true, isVisible: Bool = true, scroll: ScrollDescriptor? = nil) {
        self.distanceToViewportBorder = distanceToViewportBorder
        self.isInViewport = isInViewport
        self.isVisible = isVisible
        self.scroll = scroll
    }
}

public struct DomNode: Sendable {
    public var id: String
    public var nodeType: String?
    public var element: DomElement
    public var content: DomContent
    public var interactivity: DomInteractivity
    public var positioning: DomPositioning
    public var children: [String]
    /// A statement that this node stands for a region the page walker was REFUSED access
    /// to — a cross-origin frame, or a closed shadow root, both of which read back null to
    /// page JavaScript — pre-rendered as the `[sealed: …]` suffix its line carries.
    ///
    /// Pre-rendered rather than structured because two producers write it and only one of
    /// them knows very much: the in-page walker can say no more than which boundary it hit,
    /// while the host runtime — which alone can look past a closed shadow root — adds the
    /// region's origin and whatever it identified about it.
    ///
    /// The serializer reads it for two jobs, and the SECOND IS LOAD-BEARING. The obvious one
    /// is rendering the suffix. The one easy to miss is that it RESCUES THE NODE FROM BEING
    /// DROPPED: two keep tests (the early filter in ``renderInteractiveNode`` and
    /// ``nodeIsKeptInteractive``) would otherwise discard a node that is neither
    /// highlighted-and-on-top nor carrying text — exactly the shape of an `<iframe>` whose
    /// content the walker could not read — putting it straight back into the silence the
    /// marker exists to break. Visibility is still required in both, on the same grounds as
    /// the occlusion and scrollable rules beside them: a `display: none` frame occupies no
    /// pixels and must not be offered as clickable. So removing this field means replacing
    /// two things, not one.
    public var sealedMarker: String?
    public init(
        id: String,
        nodeType: String? = nil,
        element: DomElement,
        content: DomContent = DomContent(),
        interactivity: DomInteractivity = DomInteractivity(),
        positioning: DomPositioning = DomPositioning(),
        children: [String] = [],
        sealedMarker: String? = nil
    ) {
        self.id = id
        self.nodeType = nodeType
        self.element = element
        self.content = content
        self.interactivity = interactivity
        self.positioning = positioning
        self.children = children
        self.sealedMarker = sealedMarker
    }
}

// MARK: - DOM pre-cleaning
//
// A purely subtractive pass over the parsed tree, targeting the categories that dominate
// raw page bytes: stylesheet and script bodies, inline vector geometry, comment nodes, and
// presentational/framework attributes. OFF by default; the serialization path runs it only
// when the caller opts in.

/// Tags whose entire subtree is dropped: none contributes readable content, all of them
/// inflate the serialization.
let cleanDomDroppedTags: Set<String> = ["style", "script", "noscript", "svg"]

/// Everything not matched here is preserved, so the attributes a reader needs — `href`,
/// `src`, `alt`, `aria-label`, and the interactive/aria attributes the serializer consults
/// — survive untouched.
public func cleanDomDropsAttribute(_ name: String) -> Bool {
    let lowered = name.lowercased()
    return lowered == "class" || lowered == "style" || lowered.hasPrefix("data-")
}

/// Whether a value would serialize an inline `data:` URI. Such values embed entire assets
/// (images, fonts) as base64 and are never useful to a reading agent, so a clean-DOM pass
/// drops the attribute carrying one rather than emit kilobytes of opaque payload.
public func cleanDomIsDataUri(_ value: String) -> Bool {
    value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("data:")
}

public func cleanDomIsHidden(_ node: DomNode) -> Bool {
    !node.positioning.isVisible || cleanDomIsMarkedHidden(node)
}

/// The subset of ``cleanDomIsHidden`` that a subtree INHERITS: the author's explicit
/// hide markers. Split out because the layout signal does not inherit and this does.
///
/// `hidden` / `aria-hidden="true"` / inline `display:none` state something about a
/// region, so everything beneath goes with it. `isVisible == false` states only that
/// THIS element's own border box measured zero — which is routinely true of a container
/// whose visible children are floated, absolutely positioned, or simply measured before
/// layout settled. The live CDP walker reports exactly that for `<body>` on an ordinary
/// page (verified against a real Chromium: `body` invisible, its `h1`/`p`/`button`
/// visible), and since `body` is the walk's ROOT, treating the layout signal as
/// inherited deleted every node on the page and serialized an empty document.
func cleanDomIsMarkedHidden(_ node: DomNode) -> Bool {
    let attrs = node.element.attributes
    if attrs["hidden"] != nil { return true }
    if attrs["aria-hidden"]?.lowercased() == "true" { return true }
    guard let style = attrs["style"] else { return false }
    let compact = style.lowercased().replacingOccurrences(of: " ", with: "")
    return compact.contains("display:none") || compact.contains("visibility:hidden")
}

/// Pre-clean a parsed DOM forest before serialization. Surviving nodes keep their
/// parent/child links, with references to dropped children removed, so the serializer walks
/// the same (lighter) tree.
public func cleanDomTree(_ nodes: [DomNode]) -> [DomNode] {
    // Walking from the roots (rather than filtering the flat array) is what prevents an
    // orphaned subtree under a dropped parent from leaking back in.
    var byId: [String: DomNode] = [:]
    for node in nodes { byId[node.id] = node }

    /// Dropped along with everything beneath it — all three cases describe a whole region.
    func dropsSubtree(_ node: DomNode) -> Bool {
        node.nodeType == "COMMENT_NODE"
            || cleanDomDroppedTags.contains(node.element.tagName.lowercased())
            || cleanDomIsMarkedHidden(node)
    }

    let childIds = Set(nodes.flatMap(\.children))
    let rootIds = nodes.filter { !childIds.contains($0.id) }.map(\.id)

    var keep = Set<String>()
    var visited = Set<String>()
    var stack = rootIds
    while let id = stack.popLast() {
        guard let node = byId[id], !visited.contains(id) else { continue }
        visited.insert(id)
        if dropsSubtree(node) { continue }
        // A zero-box container is dropped ON ITS OWN, but the descent continues: its
        // children are judged by their own boxes. A genuinely `display:none` subtree
        // measures zero all the way down, so every node in it still drops; a wrapper
        // that merely measures zero no longer takes its visible content with it.
        if !node.positioning.isVisible {
            stack.append(contentsOf: node.children)
            continue
        }
        keep.insert(id)
        stack.append(contentsOf: node.children)
    }

    // A kept node's children. A zero-box container dropped on its own above a code block hands
    // its kept children to its parent, in its place: left with no parent, they were roots, read
    // after everything before the page's top container closed -- `<li>Install it <span
    // style="display: contents"><pre>…` printed the block above `[main]`, and the item, finding
    // no block under it, its words twice. Any other dropped container leaves its children roots,
    // as before.
    func keptChildren(_ node: DomNode) -> [String] {
        node.children.flatMap { id -> [String] in
            if keep.contains(id) { return [id] }
            guard let child = byId[id], !dropsSubtree(child), holdsCodeBlock(child, byId) else { return [] }
            return keptChildren(child)
        }
    }

    var result: [DomNode] = []
    for node in nodes where keep.contains(node.id) {
        var cleaned = node
        cleaned.children = keptChildren(node)
        cleaned.element.attributes = node.element.attributes.filter { name, value in
            !cleanDomDropsAttribute(name) && !cleanDomIsDataUri(value)
        }
        result.append(cleaned)
    }
    return result
}

// MARK: - Site-embedded structured data

// Many commerce and content pages publish their canonical facts as machine-readable
// JSON the renderer also consumes — schema.org JSON-LD in <script type="application/ld+json">,
// the framework hydration payload in <script id="__NEXT_DATA__">, and the Shopify
// /products.json feed. Reading that directly sidesteps the blind-selector problem: a
// product's name/price never lands in the visual serialization because it is painted by a
// component the DOM walk does not surface as text.
//
// OFF by default; the read path collects the raw JSON only when the caller opts in.

public struct SiteJsonProduct: Equatable, Sendable {
    public var name: String
    public var price: String?
    public var currency: String?
    public var availability: String?
    public init(name: String, price: String? = nil, currency: String? = nil, availability: String? = nil) {
        self.name = name
        self.price = price
        self.currency = currency
        self.availability = availability
    }
}

/// Reduce a schema.org availability value to a short token. The value is usually a URL
/// (`https://schema.org/InStock`) but pages also write the bare term, so we keep only the
/// final path segment and trust the page's own spelling otherwise.
public func siteJsonNormalizeAvailability(_ raw: String) -> String? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if let slash = trimmed.lastIndex(where: { $0 == "/" || $0 == "#" }) {
        let tail = String(trimmed[trimmed.index(after: slash)...])
        return tail.isEmpty ? trimmed : tail
    }
    return trimmed
}

/// Render a JSON scalar as its plain string, so a `price` that a page writes as either
/// `"19.99"` or `19.99` reads the same in the summary. Booleans/objects/arrays/null yield `nil`.
private func siteJsonScalarString(_ value: Any?) -> String? {
    switch value {
    case let s as String:
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    case let n as NSNumber:
        // Distinguish a real boolean (CFBoolean) from a numeric value.
        #if canImport(Darwin)
        if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
        #else
        if n.objCType.pointee == CChar(99) /* 'c' */ { return nil }
        #endif
        if n.doubleValue == n.doubleValue.rounded() && abs(n.doubleValue) < 1e15 {
            return String(n.intValue)
        }
        return n.stringValue
    default:
        return nil
    }
}

/// The `@type` of a JSON-LD node, which may be a single string or an array of strings.
private func siteJsonTypes(_ node: [String: Any]) -> [String] {
    if let one = node["@type"] as? String { return [one] }
    if let many = node["@type"] as? [Any] { return many.compactMap { $0 as? String } }
    return []
}

/// Pull a product's price + currency from a schema.org `offers` value, which may be a single
/// Offer object, an array of Offers, or an AggregateOffer carrying `lowPrice`/`priceCurrency`.
private func siteJsonOffer(_ offers: Any?) -> (price: String?, currency: String?, availability: String?) {
    func fromObject(_ o: [String: Any]) -> (String?, String?, String?) {
        let price = siteJsonScalarString(o["price"]) ?? siteJsonScalarString(o["lowPrice"])
        let currency = siteJsonScalarString(o["priceCurrency"])
        let availability = (o["availability"] as? String).flatMap(siteJsonNormalizeAvailability)
        return (price, currency, availability)
    }
    if let o = offers as? [String: Any] { return fromObject(o) }
    if let arr = offers as? [Any] {
        for case let o as [String: Any] in arr {
            let (p, c, a) = fromObject(o)
            if p != nil || c != nil || a != nil { return (p, c, a) }
        }
    }
    return (nil, nil, nil)
}

private func siteJsonProduct(from node: [String: Any]) -> SiteJsonProduct? {
    let types = siteJsonTypes(node).map { $0.lowercased() }
    let looksLikeProduct = types.contains { $0.hasSuffix("product") }
    guard let name = siteJsonScalarString(node["name"]), looksLikeProduct || node["offers"] != nil else {
        return nil
    }
    let (price, currency, availability) = siteJsonOffer(node["offers"])
    return SiteJsonProduct(name: name, price: price, currency: currency, availability: availability)
}

/// Walk a JSON-LD payload collecting products, in document order. Pages nest these freely:
/// a top-level array of nodes, a single node, an `ItemList` whose `itemListElement` holds
/// `ListItem`/`Product` entries, and the `@graph` envelope — all four shapes are descended.
private func siteJsonCollect(_ value: Any, into out: inout [SiteJsonProduct]) {
    if let arr = value as? [Any] {
        for element in arr { siteJsonCollect(element, into: &out) }
        return
    }
    guard let node = value as? [String: Any] else { return }

    if let graph = node["@graph"] {
        siteJsonCollect(graph, into: &out)
    }

    let types = siteJsonTypes(node).map { $0.lowercased() }
    if types.contains(where: { $0.hasSuffix("itemlist") }),
       let items = node["itemListElement"] as? [Any] {
        // A ListItem wraps the real entity in `item`; a bare Product may also appear directly.
        for element in items {
            siteJsonCollect((element as? [String: Any])?["item"] ?? element, into: &out)
        }
    }

    if let product = siteJsonProduct(from: node) {
        out.append(product)
    }
}

/// Parse Shopify's `/products.json` feed (`{ "products": [ { title, variants:[{price}] } ] }`)
/// into product facts. Shopify prices are strings in the shop's currency, which the feed does
/// not name, so currency is left unset.
private func siteJsonShopifyProducts(_ value: Any) -> [SiteJsonProduct] {
    guard let root = value as? [String: Any], let products = root["products"] as? [Any] else { return [] }
    return products.compactMap { entry in
        guard let product = entry as? [String: Any],
              let title = siteJsonScalarString(product["title"]) else { return nil }
        let price = (product["variants"] as? [Any])
            .flatMap { $0.first as? [String: Any] }
            .flatMap { siteJsonScalarString($0["price"]) }
        return SiteJsonProduct(name: title, price: price)
    }
}

/// One line per product, e.g. `- Acme Widget — 19.99 USD — InStock`, dropping any missing
/// field so the line carries only what the page actually published.
private func siteJsonProductLine(_ product: SiteJsonProduct) -> String {
    var parts: [String] = [product.name]
    if let price = product.price {
        parts.append(product.currency.map { "\(price) \($0)" } ?? price)
    }
    if let availability = product.availability {
        parts.append(availability)
    }
    return "- " + parts.joined(separator: " — ")
}

/// The compact structured block prepended to an observation, built from the raw JSON the page
/// published. Returns `nil` when nothing usable is found, so the observation stays exactly as
/// it would be with extraction off.
///
/// Malformed JSON in any single source is skipped, not fatal — pages routinely ship one broken
/// block among several good ones.
///
/// `codeBlocks` is the read's (``DomSerializeOptions/codeBlocks``): on a read that prints code
/// blocks a line of the block that starts like a fence is escaped, as any page text is.
public func siteJsonStructuredBlock(
    jsonLdScripts: [String],
    nextData: String? = nil,
    shopifyProductsJson: String? = nil,
    codeBlocks: Bool = false
) -> String? {
    func decode(_ raw: String?) -> Any? {
        guard let raw, let data = raw.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              !data.isEmpty else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    var products: [SiteJsonProduct] = []
    for script in jsonLdScripts {
        if let decoded = decode(script) { siteJsonCollect(decoded, into: &products) }
    }
    if let decoded = decode(nextData) { siteJsonCollect(decoded, into: &products) }
    if let decoded = decode(shopifyProductsJson) { products.append(contentsOf: siteJsonShopifyProducts(decoded)) }

    // De-duplicate on the full fact (name + price + currency + availability), preserving order,
    // since the same product is often present in both an ItemList and a standalone Product node.
    var seen = Set<String>()
    var unique: [SiteJsonProduct] = []
    for product in products {
        let key = "\(product.name)\u{1F}\(product.price ?? "")\u{1F}\(product.currency ?? "")\u{1F}\(product.availability ?? "")"
        if seen.insert(key).inserted { unique.append(product) }
    }
    guard !unique.isEmpty else { return nil }

    // Page text like any other: a name holding a line that starts like a fence opens none.
    let block = (["[site data]"] + unique.map(siteJsonProductLine)).joined(separator: "\n")
    return codeBlocks ? escapingCodeFences(block) : block
}

let inlineTextTags: Set<String> = ["legend", "h1", "h2", "h3", "h4", "h5", "h6", "figcaption", "caption", "dt", "p"]
let structureTags: Set<String> = ["header", "footer", "aside", "main", "article", "section", "nav", "fieldset"]

public func normalizeWhitespace(_ raw: String?) -> String {
    let collapsed = (raw ?? "").replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return stripLoneSurrogates(collapsed)
}

public func collectDescendantText(_ node: DomNode, _ nodesById: [String: DomNode], _ visited: inout Set<String>) -> String {
    var collected: [String] = []
    for childId in node.children {
        guard visited.insert(childId).inserted, let child = nodesById[childId] else { continue }
        let isTextCarrier = child.nodeType == "TEXT_NODE"
            || inlineTextTags.contains(child.element.tagName.lowercased())
            || (child.interactivity.isHighlighted && child.interactivity.isTopElement)
        let text = isTextCarrier
            ? normalizeWhitespace(child.content.comprehensiveText ?? child.element.textContent ?? "")
            : collectDescendantText(child, nodesById, &visited)
        if !text.isEmpty { collected.append(text) }
    }
    return collected.joined(separator: " ")
}

public func textDuplicatesDescendants(_ text: String, _ node: DomNode, _ nodesById: [String: DomNode]) -> Bool {
    guard !node.children.isEmpty else { return false }
    var visited = Set<String>()
    let descendantText = collectDescendantText(node, nodesById, &visited)
    guard !descendantText.isEmpty else { return false }
    return normalizeWhitespace(text) == normalizeWhitespace(descendantText)
}

/// The node's comprehensive text when it holds more than whitespace, else the raw
/// `textContent` the walker recorded.
func elementText(_ node: DomNode) -> String {
    if let comprehensive = node.content.comprehensiveText,
       !comprehensive.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return comprehensive
    }
    return node.element.textContent ?? ""
}

public func truncateText(_ raw: String?, _ maxLength: Int = 3000) -> String {
    let text = stripLoneSurrogates(raw ?? "")
    let count = text.count
    if count <= maxLength { return text }
    let hidden = count - maxLength
    if hidden > 100 {
        let marker = "... [content truncated, \(hidden) chars hidden] ..."
        let budget = maxLength - marker.count
        if budget <= 0 { return String(text.prefix(maxLength)) }
        let head = budget / 2
        let tail = budget - head
        let chars = Array(text)
        let start = String(chars[0..<head])
        let end = String(chars[(count - tail)...])
        return "\(start)\(marker)\(end)"
    }
    return text
}

public func truncateLabel(_ raw: String, _ maxLength: Int = 20) -> String {
    guard raw.count > maxLength else { return raw }
    return "\(raw.prefix(maxLength - 3))..."
}

// MARK: - Structural-markdown read observation
//
// The READ observation (serializeFullMarkdown → renderFullNode) renders page CONTENT as
// clean, id-free markdown (headings `#`, list items `- `, table rows `| a | b |`, paragraphs)
// while every ACTIONABLE element keeps a trailing `{aloha-id="ID" tag}` marker so navigation
// never degrades (tab.click(id) / findByText still resolve).

let fullContentTextCap = 1000
/// Shortest standalone content-leaf text worth surfacing. Below this it's almost always UI chrome
/// (a separator ".", a stray glyph), never a price or label the reader needs -- unless it is a
/// NUMBER (``isShortNumber``): TodoMVC's `<strong>1</strong> item left` read "item left", and a
/// cart badge's "1" is the one sign an add worked. A short leaf inside a sentence is read with its
/// sentence (``inlineSentenceTags``), not on its own.
let contentLeafMinChars = 3
let interactiveLabelCap = 120

/// The trailing actionable marker appended to every interactive element's line, e.g.
/// ` {aloha-id="7959-1f3a9c2b" button}`. The literal `aloha-id="…"` token is a contract: id capture
/// in `findAlohaIdsInMarkdown` reads it back.
public func interactiveTrailer(_ node: DomNode, _ tag: String) -> String {
    " {aloha-id=\"\(node.id)\" \(tag)}"
}

let selectOptionsVisibleCap = 1000
let selectSelectedBeyondCap = 50

public func renderSelectOptions(_ id: String, _ options: [DomSelectOption], _ multiple: Bool) -> String {
    if options.isEmpty { return "[options: empty]" }
    func label(_ option: DomSelectOption) -> String {
        truncateLabel(normalizeWhitespace(option.text ?? option.value), 20)
    }
    let visible = options.prefix(selectOptionsVisibleCap)
    let selectedBeyondCap = options.enumerated().dropFirst(selectOptionsVisibleCap).filter(\.element.selected)
    let selectedBeyondShown = selectedBeyondCap.prefix(selectSelectedBeyondCap)

    // An option under an `<optgroup>` is read under its group's label, said once where the group
    // starts: `Europe: [id.0] Tallinn, [id.1] Riga, Asia: [id.2] Osaka, [id.3] Riga` -- the two
    // Rigas were indistinguishable before.
    var currentGroup: String?
    var rendered = visible.enumerated().map { index, option in
        let group = option.group.map { truncateLabel(normalizeWhitespace($0), 20) }.flatMap { $0.isEmpty ? nil : $0 }
        let header = group != nil && group != currentGroup ? "\(group!): " : ""
        currentGroup = group
        return header + "[\(id).\(index)] \(option.selected ? "*" : "")\(label(option))"
    }
    rendered += selectedBeyondShown.map { "[\(id).\($0.offset)] *\(label($0.element))" }

    let moreCount = options.count - visible.count - selectedBeyondShown.count
    let beyondOmitted = selectedBeyondCap.count - selectedBeyondShown.count
    if moreCount > 0 { rendered.append("... (+\(moreCount) more)") }
    if beyondOmitted > 0 { rendered.append("... (+\(beyondOmitted) selected beyond cap omitted)") }
    let multiLabel = multiple ? " (multi)" : ""
    return "[options: \(rendered.joined(separator: ", "))\(multiLabel)]"
}

public func hasAccessibleNameAttribute(_ node: DomNode) -> Bool {
    let attributes = node.element.attributes
    return attributes["aria-label"]?.isEmpty == false || attributes["aria-placeholder"]?.isEmpty == false
}

public func appendAnchorMetadata(_ rendered: String, _ node: DomNode, _ tag: String, _ includeUrls: Bool) -> String {
    guard tag == "a" else { return rendered }
    let attributes = node.element.attributes
    var result = rendered
    if includeUrls, let href = attributes["href"], !href.isEmpty {
        result += " href=\"\(href)\""
    }
    if attributes["target"] == "_blank" { result += " [new tab]" }
    if attributes["download"] != nil { result += " [download]" }
    return result
}

public func isElementDisabled(_ node: DomNode) -> Bool {
    let attributes = node.element.attributes
    return node.content.inputData?.disabled == true
        || attributes.keys.contains("disabled")
        || attributes["aria-disabled"] == "true"
}

private func appendAriaAttributes(_ rendered: String, _ node: DomNode, _ tag: String) -> String {
    let attrs = node.element.attributes
    func quoted(_ name: String) -> String? {
        guard let value = attrs[name], !value.isEmpty else { return nil }
        return "\(name)=\"\(value)\""
    }
    var collected = quotedAriaAttributeNames.compactMap(quoted)
    if attrs["contenteditable"] == "true" { collected.append("contenteditable") }
    if let dataState = quoted("data-state") { collected.append(dataState) }
    if tag == "label", let forAttr = quoted("for") { collected.append(forAttr) }
    guard !collected.isEmpty else { return rendered }
    return rendered + " " + collected.joined(separator: " ")
}

/// Rendered as `name="value"` in this order, ahead of the flag-shaped attributes.
private let quotedAriaAttributeNames = [
    "role", "aria-label", "aria-placeholder", "aria-checked", "aria-expanded",
    "aria-selected", "aria-pressed", "aria-current", "aria-haspopup"
]

private func appendAriaStateMarkers(_ rendered: String, _ node: DomNode) -> String {
    let attrs = node.element.attributes
    var markers: [String] = []
    switch attrs["aria-expanded"] ?? nativeDisclosureState(node) {
    case "true": markers.append(" [aria: EXPANDED]")
    case "false": markers.append(" [aria: COLLAPSED]")
    default: break
    }
    // A custom checkbox / radio / switch (`role="checkbox"` + `aria-checked`) states it like a
    // native one does (`input(checkbox, checked)`).
    switch attrs["aria-checked"] {
    case "true": markers.append(" [aria: CHECKED]")
    case "false": markers.append(" [aria: NOT CHECKED]")
    case "mixed": markers.append(" [aria: PARTLY CHECKED]")
    default: break
    }
    if attrs["aria-selected"] == "true" { markers.append(" [aria: SELECTED]") }
    if attrs["aria-pressed"] == "true" { markers.append(" [aria: PRESSED]") }
    if attrs["aria-invalid"] == "true" { markers.append(" [aria: INVALID]") }
    if attrs["aria-busy"] == "true" { markers.append(" [aria: LOADING]") }
    markers.append(ariaCurrentMarker(node))
    return rendered + markers.joined()
}

/// A `<details>` summary's open state, as `aria-expanded` would say it: the walker's
/// `aloha-details` (the parent's `open`). A closed section's text is still in the read, so the
/// summary says the section is closed; the page's own `aria-expanded` wins when it has one.
private func nativeDisclosureState(_ node: DomNode) -> String? {
    switch node.element.attributes["aloha-details"] {
    case "open": return "true"
    case "closed": return "false"
    default: return nil
    }
}

/// THE ONE IN FORCE among several like items: the page of a pager, the step of a checkout, the
/// section of a menu, the day of a calendar (`aria-current`). Every sibling state attribute had a
/// marker and this one reached the read not at all -- the live read prints no raw attributes --
/// so a pager read `[1] [2] [3]` with nothing saying which page the tab is on, and a stepper read
/// as three equal steps. Any value other than `false` (or empty) means "current" (ARIA); the five
/// tokens the spec names are said, and anything else reads as plain CURRENT -- the page's own
/// string never reaches the marker. Empty for an element that is not current.
func ariaCurrentMarker(_ node: DomNode) -> String {
    guard let raw = node.element.attributes["aria-current"]?
        .trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
          !raw.isEmpty, raw != "false" else { return "" }
    return ariaCurrentTokens.contains(raw) ? " [aria: CURRENT \(raw.uppercased())]" : " [aria: CURRENT]"
}

private let ariaCurrentTokens: Set<String> = ["page", "step", "location", "date", "time"]

private func openInteractiveTag(_ node: DomNode, _ tag: String) -> String {
    var c = "<\(tag) aloha-id=\"\(node.id)\""
    switch tag {
    case "input":
        guard let inputData = node.content.inputData else { break }
        var attrs: [String] = []
        if let placeholder = inputData.placeholder, !placeholder.isEmpty {
            attrs.append("placeholder=\"\(placeholder)\"")
        }
        if inputData.required { attrs.append("required=true") }
        if let state = checkState(inputData) { attrs.append(state.replacingOccurrences(of: " ", with: "-")) }
        c += " " + attrs.joined(separator: " ")
    case "select" where node.content.optionData != nil:
        c += " name=\"\(node.element.attributes["name"] ?? "")\""
    case "option" where node.content.optionData?.options.contains(where: \.selected) == true:
        c += " selected"
    default:
        break
    }
    return c
}

/// The overlay's own aloha-id, or `nil` when it has none.
///
/// It used to fall back to the covering element's TAG NAME, which put `[occ:div]` into the slot an
/// aloha-id occupies, under a legend reading "dismiss it to interact with [occ:div]-marked elements".
/// A tag name addresses nothing, and every unidentified `<div>` overlay on a page shared one key, so
/// the legend described the first and marked all of them. An overlay with no id is reported as
/// covered and named by its text instead.
func occlusionKey(_ occ: OccluderRef) -> String? {
    occ.alohaId.flatMap { $0.isEmpty ? nil : $0 }
}

func occlusionMarker(_ node: DomNode) -> String {
    // `occludedBy` is set only by the hit-test probe when the element is fully covered, so it is
    // the authoritative signal here — independent of the lenient `isTopElement` heuristic, which
    // a sibling overlay can slip past.
    guard let occ = node.interactivity.occludedBy else { return "" }
    // Short, deduplicated reference: the overlay is described ONCE in the occlusion legend
    // `getInteractMarkdown` prepends (keyed by this same id), instead of repeating a ~60-char
    // "[occluded by … dismiss to interact]" suffix on every covered element.
    guard let key = occlusionKey(occ) else { return " [occluded]" }
    return " [occ:\(key)]"
}

/// At most this many popups are reattached per page. A page with more open dropdowns than this
/// is either pathological or mid-animation, and moving dozens of subtrees would reorder the
/// document more than it clarifies it.
public let maxReattachedPopups = 4

/// Renders an OPEN POPUP where its owner is, not where the DOM happens to keep it.
///
/// Serialization follows the tree, so an element's place in the text is its place in the document.
/// Every portal-rendering widget breaks that correspondence: it appends its dropdown to the end of
/// `<body>`, so a list that sits directly under a combobox ON SCREEN lands hundreds of lines away
/// in the text, after the footer, reading as unrelated page furniture.
///
/// MEASURED, on WebArena run 33889241270 tasks 647/649. Postmill's submit form has
/// `<select id="submission_forum" name="submission[forum]" required>` whose first option is
/// `<option value="">Choose one...</option>` -- empty -- and select2 hides that select behind a
/// span. The model filled the title and body correctly, clicked the combobox (which opened the
/// dropdown), never picked a forum, then clicked `[Create submission]` five times. Each click
/// LANDED: HTML5 validation refused the submit because the required select was empty, and a
/// validation refusal is drawn as a NATIVE BUBBLE, not a DOM node -- so the page came back
/// byte-identical and the receipt truthfully said the page had not navigated. Nothing was posted.
///
/// The options were in the snapshot the whole time, with ids, 500 lines below the form:
///
///     [footer]
///     [Postmill] {aloha-id="3f5c-47f776b" a}
///     [Choose one? allentown arlingtonva Art...] [aria: EXPANDED] {aloha-id="3f5c-79af7df5" ul}
///       [Choose one?] {aloha-id="3f5c-49adca1f" li}
///       [allentown]   {aloha-id="3f5c-49adca3e" li}
///
/// OWNERSHIP IS TAKEN FROM ARIA, not from a library's class names: an element with
/// `aria-expanded="true"` naming another element in `aria-controls`/`aria-owns` IS the
/// relationship, and it is what select2, Radix, Headless UI and every hand-rolled combobox already
/// publish for screen readers. So this fixes the class, not Postmill.
///
/// Pure, and a no-op on any page with no open popup: without an `aria-expanded="true"` owner that
/// names a resolvable target, the input array is returned unchanged.
public func reattachOpenPopups(_ nodes: [DomNode]) -> [DomNode] {
    var nodeIdByDomId: [String: String] = [:]
    for node in nodes {
        guard let domId = node.element.attributes["id"], !domId.isEmpty else { continue }
        if nodeIdByDomId[domId] == nil { nodeIdByDomId[domId] = node.id }
    }
    guard !nodeIdByDomId.isEmpty else { return nodes }

    var indexById: [String: Int] = [:]
    for (offset, node) in nodes.enumerated() { indexById[node.id] = offset }
    var parentOf: [String: String] = [:]
    for node in nodes {
        for child in node.children { parentOf[child] = node.id }
    }
    // Bounded: a malformed tree that made `parentOf` cyclic must not hang a page read.
    func isAncestor(_ candidate: String, of start: String) -> Bool {
        var cursor = parentOf[start]
        var hops = 0
        while let current = cursor, hops < 256 {
            if current == candidate { return true }
            cursor = parentOf[current]
            hops += 1
        }
        return false
    }

    var out = nodes
    var moved = 0
    for owner in nodes {
        if moved >= maxReattachedPopups { break }
        guard owner.element.attributes["aria-expanded"] == "true" else { continue }
        let named = owner.element.attributes["aria-controls"] ?? owner.element.attributes["aria-owns"] ?? ""
        // `aria-controls` is a token LIST; the popup is the first token that resolves.
        let target = named.split(separator: " ").map(String.init)
            .first(where: { nodeIdByDomId[$0] != nil })
        guard let target, let popupId = nodeIdByDomId[target], popupId != owner.id,
              let ownerIndex = indexById[owner.id] else { continue }
        // Already inside its owner: the DOM and the screen agree, nothing to do.
        if isAncestor(owner.id, of: popupId) { continue }
        // And never pull an ANCESTOR of the owner underneath it -- that builds a cycle and the
        // serializer would walk it forever.
        if isAncestor(popupId, of: owner.id) { continue }
        if let currentParent = parentOf[popupId], let parentIndex = indexById[currentParent] {
            out[parentIndex].children.removeAll { $0 == popupId }
        }
        out[ownerIndex].children.append(popupId)
        parentOf[popupId] = owner.id
        moved += 1
    }
    return out
}

/// The topic words the click tool's consent hider keys on (`CONSENT_TOPIC` in
/// `ClickReceipts.swift`, seven languages), so the legend and the hider agree on what a consent
/// prompt is. "privacy" alone qualifies for neither: a settings modal reading "privacy
/// preferences" is a panel.
let consentTopicPattern = "cookie|cookies|consent|gdpr|tracking|we value your privacy|datenschutz"
    + "|einwilligung|confidentialit|privacidad"
    + "|\u{043A}\u{0443}\u{043A}\u{0438}|\u{0441}\u{043E}\u{0433}\u{043B}\u{0430}\u{0441}"

/// Whether a cover's text reads like a cookie or consent notice.
func readsLikeConsentNotice(_ text: String?) -> Bool {
    guard let text, !text.isEmpty else { return false }
    return text.range(of: consentTopicPattern, options: [.regularExpression, .caseInsensitive]) != nil
}

/// One legend line per distinct overlay covering the page, built from the same
/// `occludedBy` data the per-node `[occ:id]` markers reference. Empty when nothing is
/// occluded. Lets the model see "one banner covers everything → dismiss it" at a glance.
public func occlusionLegend(_ nodes: [DomNode]) -> [String] {
    var lines: [String] = []
    var seen = Set<String>()
    for node in nodes {
        guard let occ = node.interactivity.occludedBy else { continue }
        let key = occlusionKey(occ)
        let marker = key.map { "[occ:\($0)]" } ?? "[occluded]"
        // A COVER THAT HOLDS CONTROLS IS A PANEL, NOT A LAYER TO DISMISS. Measured on a product
        // page (2026-09-20): the sticky panel holding the colour swatches and the Add button was
        // reported as an overlay to "dismiss/close"; the model clicked it four times trying to
        // close it and never pressed Add. A backdrop or a cookie wall holds no controls and hides
        // many nodes -- that one is closed. The two numbers the walk now records tell them apart.
        // EXCEPT A COOKIE OR CONSENT WALL. It holds controls too -- Accept, Reject, Manage -- and
        // by the control count alone it would be described as a panel whose controls the model
        // should use. This agent answers no consent prompt (policy: no new cookies): the click
        // tool hides the prompt on contact, whether the click lands on one of its controls or on
        // an element it covers, and nothing is accepted or rejected. The legend says that, so
        // the model neither hunts for a close button nor presses Accept.
        let isConsent = (occ.controlCount ?? 0) > 0 && readsLikeConsentNotice(occ.text)
        let isPanel = (occ.controlCount ?? 0) > 0 && !isConsent
        let kind = isConsent ? "consent prompt" : (isPanel ? "panel" : "overlay")
        var d = "\(marker) = \(kind) <\(occ.tag.isEmpty ? "element" : occ.tag.lowercased())>"
        if let role = occ.role, !role.isEmpty { d += " role=\"\(role)\"" }
        if let raw = occ.text?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            let safe = raw.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ")
            d += " \"\(truncateText(safe, 60))\""
        }
        if isConsent {
            d += " — a cookie/consent prompt, not a panel to use: this agent answers none of them (policy: no new"
                + " cookies). The click tool hides it on contact — click any \(marker)-marked element beneath it,"
                + " or any of its own controls, and the prompt is hidden without accepting or rejecting anything."
                + " Do not look for a close button; continue with the task."
        } else if isPanel {
            let controls = occ.controlCount ?? 0
            let covered = occ.coveredCount ?? 1
            d += " — a panel with \(controls) control\(controls == 1 ? "" : "s") of its own, sitting in front of"
                + " \(covered) element\(covered == 1 ? "" : "s") marked \(marker) below. It is part of the page,"
                + " not something to dismiss: use ITS controls (listed under it), and only close it if the"
                + " task needs what is beneath."
        } else {
            d += key == nil
                ? " — no aloha-id to address it by; dismiss it to interact with [occluded]-marked elements below"
                : " — dismiss/close it to interact with \(marker)-marked elements below"
        }
        guard seen.insert(d).inserted else { continue }
        lines.append(d)
    }
    guard !lines.isEmpty else { return [] }
    return ["--- overlays covering the page (dismiss to interact) ---"] + lines + ["---"]
}

/// Maps a vertical scroll axis to a directional phrase the model can act on, with a 4px
/// tolerance at each end.
func scrollPositionPhrase(_ axis: ScrollAxis) -> String {
    let maxOffset = axis.scrollSize - axis.clientSize
    if axis.offset <= 4 { return "top" }
    if axis.offset >= maxOffset - 4 { return "bottom" }
    // Past the midpoint there is more above than below, so point the agent the shorter way.
    return axis.offset * 2 > maxOffset ? "more above" : "more below"
}

/// Horizontal analogue of `scrollPositionPhrase`.
func scrollPositionPhraseH(_ axis: ScrollAxis) -> String {
    let maxOffset = axis.scrollSize - axis.clientSize
    if axis.offset <= 4 { return "left" }
    if axis.offset >= maxOffset - 4 { return "right" }
    return axis.offset * 2 > maxOffset ? "more left" : "more right"
}

/// The `[scrollable …]` suffix for a container the walker found scrollable: the scroll fraction
/// per overflowing axis and a direction hint, plus — for value-selector wheels — the centered
/// child so the agent sees the current selection. Replaces a blind run of values with a directed
/// readout it can step toward a target. Empty for non-scrollable nodes, so callers append it
/// unconditionally (same contract as `occlusionMarker`).
func scrollMarker(_ node: DomNode) -> String {
    guard let s = node.positioning.scroll else { return "" }
    func fraction(_ axis: ScrollAxis) -> Int {
        guard axis.scrollSize > axis.clientSize else { return 0 }
        return Int((Double(axis.offset) / Double(axis.scrollSize - axis.clientSize) * 100).rounded())
    }
    var parts: [String] = []
    if let v = s.vertical {
        parts.append("\u{2195} \(fraction(v))% \u{00B7} \(scrollPositionPhrase(v))")
    }
    if let h = s.horizontal {
        parts.append("\u{2194} \(fraction(h))% \u{00B7} \(scrollPositionPhraseH(h))")
    }
    guard !parts.isEmpty else { return "" }
    var out = " [scrollable " + parts.joined(separator: " ") + "]"
    if let centered = s.centeredChild?.trimmingCharacters(in: .whitespacesAndNewlines), !centered.isEmpty {
        // Neutralize characters that would break the marker's own delimiters when this
        // page-controlled text is quoted back into the observation.
        let safe = centered
            .replacingOccurrences(of: "]", with: " ")
            .replacingOccurrences(of: "\"", with: "'")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        let t = truncateText(safe, 40)
        if !t.isEmpty { out += " [scroll selector \u{00B7} centered: \"\(t)\"]" }
    }
    return out
}

private func interactiveLabel(_ node: DomNode) -> String {
    if let ariaLabel = node.element.attributes["aria-label"], !ariaLabel.isEmpty {
        return truncateText(normalizeWhitespace(ariaLabel), interactiveLabelCap)
    }
    if let ariaPlaceholder = node.element.attributes["aria-placeholder"], !ariaPlaceholder.isEmpty {
        return truncateText(normalizeWhitespace(ariaPlaceholder), interactiveLabelCap)
    }
    let text = normalizeWhitespace(elementText(node))
    return text.isEmpty ? "" : truncateText(text, interactiveLabelCap)
}

/// A control's label, or what it holds when its one text is a code block inside it: a link or a
/// button around an example has no words of its own, and its label leaves the code out (the block
/// prints right below it), so `[code block below]` rather than an empty `[]`.
private func controlLabel(_ node: DomNode, _ nodesById: [String: DomNode]) -> String {
    let label = interactiveLabel(node)
    return label.isEmpty && holdsCodeBlock(node, nodesById) ? "code block below" : label
}

/// How much of a field's contents to show. A date, a title or a search term fits; a 5,000-char
/// post body would otherwise double the observation on its own. Past the cap the text is cut and
/// the real length named, so the model can tell "my long body is in there" without paying for it.
let inputValueCap = 120

/// Compact, human-readable form of an `<input>` control, e.g. `input(date, placeholder="MM/DD/YYYY",
/// "From", value="01/01/2023")`.
///
/// `value=` is rendered only when the field is NON-EMPTY, which is what keeps this from taxing
/// every page: a form of blank boxes serializes exactly as it did before, and a field only earns
/// its extra characters once it has contents worth confirming.
private func renderInputControl(_ node: DomNode) -> String {
    var parts: [String] = []
    let data = node.content.inputData
    if let type = data?.type, !type.isEmpty { parts.append(type) }
    if let placeholder = data?.placeholder, !placeholder.isEmpty {
        parts.append("placeholder=\"\(normalizeWhitespace(placeholder))\"")
    }
    if data?.required == true { parts.append("required") }
    // A checkbox or radio says whether it is ticked, and does not print the value its form would
    // submit: `value="on"` (every unlabelled checkbox's label too) reads like a state and is not
    // one. See `DomInputData.checked`.
    if let data, let state = checkState(data) {
        parts.append(state)
        // A box's label is the page's label for it (`aria-label`, the walker's association with
        // its `<label>`, a `title`), never its text: an input has none, and the fallback is its
        // VALUE -- "on" unless the page set one, `input(checkbox, unchecked, "yes")` for an
        // unlabelled `value="yes"` box (W6 client review).
        let label = checkLabel(node)
        if !label.isEmpty { parts.append("\"\(label)\"") }
        return "input(\(parts.joined(separator: ", ")))"
    }
    let label = interactiveLabel(node)
    if !label.isEmpty { parts.append("\"\(label)\"") }
    if let rendered = renderInputValue(data) { parts.append(rendered) }
    return "input(\(parts.joined(separator: ", ")))"
}

func isCheckOrRadioType(_ type: String?) -> Bool {
    type == "checkbox" || type == "radio"
}

/// A checkbox's or radio's state as the read says it -- "checked", "unchecked", or "partly
/// checked" for a tri-state box -- or nil for any other field.
func checkState(_ data: DomInputData) -> String? {
    guard let checked = data.checked, isCheckOrRadioType(data.type) else { return nil }
    if data.indeterminate { return "partly checked" }
    return checked ? "checked" : "unchecked"
}

/// The label a checkbox or radio is read by: the page's own (`aria-label`, which the walker fills
/// from the box's `<label>`; `aria-placeholder`; `title`), else the element's text unless that is
/// only the box's VALUE ("on", or `value="yes"` on an unlabelled box) -- nothing then.
private func checkLabel(_ node: DomNode) -> String {
    for name in ["aria-label", "aria-placeholder", "title"] {
        if let text = node.element.attributes[name].map(normalizeWhitespace), !text.isEmpty {
            return truncateText(text, interactiveLabelCap)
        }
    }
    let text = normalizeWhitespace(elementText(node))
    let value = normalizeWhitespace(node.content.inputData?.value ?? node.element.attributes["value"] ?? "on")
    if text.isEmpty || text == "on" || text == value { return "" }
    return truncateText(text, interactiveLabelCap)
}

/// `value="..."` for a filled field, `value=(hidden)` for a secret one, nil for an empty one.
func renderInputValue(_ data: DomInputData?) -> String? {
    guard let data, let raw = data.value else { return nil }
    let text = normalizeWhitespace(raw)
    guard !text.isEmpty else { return nil }
    if data.isSecret { return "value=(hidden)" }
    if text.count > inputValueCap {
        let head = String(text.prefix(inputValueCap))
        return "value=\"\(head)\u{2026}\" (\(text.count) chars)"
    }
    return "value=\"\(text)\""
}

/// Renders an interactive element as compact markdown plus its actionable trailer, so the
/// model reads page-shaped text yet every id survives for `tab.click(id)` / `findByText`.
func emitInViewportElement(_ node: DomNode, _ depth: Int, _ nodesById: [String: DomNode], _ options: DomSerializeOptions = DomSerializeOptions()) -> String {
    let tag = node.element.tagName.lowercased()
    if tag == "code" { return "" }
    // Dedup a promoted text wrapper whose ENTIRE label is already carried by an interactive
    // descendant that renders its own line (e.g. `<h1><a>Post title</a></h1>` would emit
    // `[Post title]{h1}` AND `[Post title]{a}`). The descendant keeps the aloha-id, so drop
    // the wrapper's duplicate line. An EXACT text match is required, so a wrapper with its
    // own text ("Submitted by <a>user</a>") and genuinely-actionable tags (a/button/…) are
    // untouched. This is the shared choke point of both render paths.
    //
    // Nor is one holding a code block: its label leaves the code out (it prints as a block), so
    // its descendants never carry it whole. A clickable card of a heading, an example and two
    // controls keeps its line and its id.
    if dedupWrapperTags.contains(tag), !isToggleProxy(node) {
        let dupText = normalizeWhitespace(node.content.comprehensiveText ?? node.element.textContent ?? "")
        if !dupText.isEmpty,
           textDuplicatesDescendants(dupText, node, nodesById),
           hasInteractiveDescendant(node, nodesById),
           !holdsCodeBlock(node, nodesById) {
            return ""
        }
    }
    var c: String
    switch tag {
    case "a":
        let label = controlLabel(node, nodesById)
        if options.includeUrls, let href = node.element.attributes["href"], !href.isEmpty {
            c = "[\(label)](\(href))"
        } else {
            c = "[\(label)]"
        }
        // includeUrls=false: the href is already folded into the markdown link above.
        c = appendAnchorMetadata(c, node, tag, false)
    case "input":
        c = renderInputControl(node)
    case "select":
        let current = node.content.optionData?.options.first(where: { $0.selected }).map { normalizeWhitespace($0.text ?? $0.value ?? "") } ?? ""
        c = current.isEmpty ? "select" : "select \"\(truncateLabel(current, 40))\""
    case "textarea":
        let label = interactiveLabel(node)
        // A TEXTAREA'S CONTENTS. `<input>` renders `value=` and `<select>` always rendered its
        // selection; the one control whose entire purpose is to hold a long piece of text was
        // the one printing only its label, so an agent could not read back a single character
        // of a post body it had just typed. Measured on run 34345778871: `textarea("Body")` was
        // rendered 55 times, never once with its contents, while
        // `unverified_write_share_of_answers` stood at 0.67.
        //
        // The walk has always carried the value (`extractInputData` has a `textarea` branch),
        // so this reads what is already in hand. `renderInputValue` owns the whole policy --
        // the cap, the "(N chars)" tail and `value=(hidden)` for a secret -- and an EMPTY
        // textarea still renders exactly as it did before.
        var textareaParts: [String] = []
        if !label.isEmpty { textareaParts.append("\"\(label)\"") }
        if let rendered = renderInputValue(node.content.inputData) { textareaParts.append(rendered) }
        c = textareaParts.isEmpty ? "textarea" : "textarea(\(textareaParts.joined(separator: ", ")))"
    default:
        let label = controlLabel(node, nodesById)
        c = "[\(label)]"
        // A LABEL STANDING IN FOR A HIDDEN BOX (the walker's `hiddenToggleOf`: a checkbox or radio
        // behind a widget of the page's own) says the box's state; a click on it toggles the box.
        if tag == "label", let data = node.content.inputData, let state = checkState(data), let type = data.type {
            c += " [\(type): \(state)]"
        }
    }
    if node.interactivity.isFileInput { c += " [uploadable]" }
    if isElementDisabled(node) { c += " [DISABLED]" }
    c = appendAriaStateMarkers(c, node)
    if tag == "select", let optionData = node.content.optionData {
        c += " " + renderSelectOptions(node.id, optionData.options, optionData.multiple)
    }
    c += interactiveTrailer(node, tag)
    return String(repeating: " ", count: min(depth, 4) * 2) + c
}

func emitOutOfViewElement(_ node: DomNode, _ depth: Int, _ nodesById: [String: DomNode], _ options: DomSerializeOptions = DomSerializeOptions()) -> String {
    let tag = node.element.tagName.lowercased()
    if tag == "code" { return "" }
    let text = node.content.comprehensiveText ?? node.element.textContent
    let isHeading = tag.hasPrefix("h") && tag.count == 2
    let isButton = tag == "button"
    let isInteractive = node.interactivity.isInteractive || node.interactivity.isInput || node.interactivity.isSelect
    let hasText = !(text ?? "").isEmpty
    if !hasText && !isHeading && !isButton && !isInteractive && tag != "nav" {
        return ""
    }
    var c = "<\(tag) aloha-id=\"\(node.id)\""
    if tag == "input" {
        if let placeholder = node.content.inputData?.placeholder, !placeholder.isEmpty {
            c += " placeholder=\"\(placeholder)\""
        }
        if let data = node.content.inputData, let state = checkState(data) {
            c += " " + state.replacingOccurrences(of: " ", with: "-")
        }
    }
    c = appendAriaAttributes(c, node, tag)
    c += " />"
    if isElementDisabled(node) { c += " [DISABLED]" }
    c = appendAriaStateMarkers(c, node)
    c = appendAnchorMetadata(c, node, tag, options.includeUrls)
    if tag == "select", let optionData = node.content.optionData {
        c += " " + renderSelectOptions(node.id, optionData.options, optionData.multiple)
    }
    if !hasAccessibleNameAttribute(node) {
        let bodyText = elementText(node)
        if !bodyText.isEmpty && !textDuplicatesDescendants(bodyText, node, nodesById) {
            let truncated = truncateText(bodyText, 50)
            if !truncated.isEmpty { c += " " + truncated }
        }
    }
    return String(repeating: " ", count: min(depth, 6)) + c
}

func emitNearViewportElement(_ node: DomNode, _ depth: Int, _ nodesById: [String: DomNode], _ options: DomSerializeOptions = DomSerializeOptions()) -> String {
    let tag = node.element.tagName.lowercased()
    if tag == "code" { return "" }
    var c = openInteractiveTag(node, tag)
    c = appendAriaAttributes(c, node, tag)
    c += " />"
    if node.interactivity.isFileInput { c += " [uploadable]" }
    if isElementDisabled(node) { c += " [DISABLED]" }
    c = appendAriaStateMarkers(c, node)
    c = appendAnchorMetadata(c, node, tag, options.includeUrls)
    if tag == "select", let optionData = node.content.optionData {
        c += " " + renderSelectOptions(node.id, optionData.options, optionData.multiple)
    }
    if !hasAccessibleNameAttribute(node) {
        let text = elementText(node)
        if !text.isEmpty && !textDuplicatesDescendants(text, node, nodesById) {
            let truncated = truncateText(text, 50)
            if !truncated.isEmpty { c += " " + truncated }
        }
    }
    return String(repeating: " ", count: min(depth, 6)) + c
}

func emitFarViewportElement(_ node: DomNode, _ depth: Int, _ nodesById: [String: DomNode], _ options: DomSerializeOptions = DomSerializeOptions()) -> String {
    let tag = node.element.tagName.lowercased()
    if tag == "code" { return "" }
    var c = openInteractiveTag(node, tag)
    c = appendAriaAttributes(c, node, tag)
    c += " />"
    if node.interactivity.isFileInput { c += " [uploadable]" }
    if isElementDisabled(node) { c += " [DISABLED]" }
    c = appendAriaStateMarkers(c, node)
    c = appendAnchorMetadata(c, node, tag, options.includeUrls)
    if tag == "select", let optionData = node.content.optionData {
        c += " " + renderSelectOptions(node.id, optionData.options, optionData.multiple)
    }
    if !hasAccessibleNameAttribute(node) {
        let text = elementText(node)
        if !text.isEmpty && !textDuplicatesDescendants(text, node, nodesById) {
            let truncated = truncateText(text, 20)
            if !truncated.isEmpty { c += " " + truncated }
        }
    }
    return String(repeating: " ", count: min(depth, 6)) + c
}

/// Tags that get PROMOTED to "interactive" purely because they carry text (the
/// text-content promotion in the DOM walker), so they emit a `[label]` line. When such a
/// wrapper's entire label is already carried by an interactive descendant, both lines
/// duplicate the same text — this set marks the wrappers eligible to be deduped away.
private let dedupWrapperTags: Set<String> = [
    "h1", "h2", "h3", "h4", "h5", "h6", "span", "li", "p", "strong", "em", "small", "label", "div"
]

private let actionableTags: Set<String> = ["a", "button", "input", "select", "textarea", "summary"]

/// The descendant that keeps the aloha-id when a pure text wrapper around it is deduped.
private func hasInteractiveDescendant(_ node: DomNode, _ nodesById: [String: DomNode]) -> Bool {
    for childId in node.children {
        guard let child = nodesById[childId] else { continue }
        if actionableTags.contains(child.element.tagName.lowercased()) { return true }
        if hasInteractiveDescendant(child, nodesById) { return true }
    }
    return false
}

func renderInteractiveNode(_ node: DomNode, _ depth: Int, _ nodesById: [String: DomNode], _ options: DomSerializeOptions = DomSerializeOptions()) -> String {
    let indent = String(repeating: " ", count: min(depth, 6))
    let attributes = node.element.attributes
    if node.nodeType == "TEXT_NODE" {
        if node.positioning.distanceToViewportBorder > 0 || !node.positioning.isInViewport || !node.positioning.isVisible {
            return ""
        }
        let text = truncateText(node.element.textContent ?? node.element.childText ?? "", 200)
        return text.isEmpty ? "" : indent + text
    }
    let tag = node.element.tagName.lowercased()
    let role = attributes["role"].flatMap { $0.isEmpty ? nil : " role=\"\($0)\"" } ?? ""
    if structureTags.contains(tag) && !node.children.isEmpty {
        var c = "<\(tag) aloha-id=\"\(node.id)\"" + role
        if let ariaLabel = attributes["aria-label"], !ariaLabel.isEmpty {
            c += " aria-label=\"\(ariaLabel)\""
        }
        if tag == "fieldset" {
            if let name = attributes["name"], !name.isEmpty {
                c += " name=\"\(name)\""
            }
            if isElementDisabled(node) { c += " [DISABLED]" }
        }
        return indent + c + " />"
    }
    if inlineTextTags.contains(tag) && node.positioning.isVisible {
        let text = truncateText(node.content.comprehensiveText ?? node.element.textContent ?? "", 200)
        if !text.isEmpty {
            return indent + "<\(tag) aloha-id=\"\(node.id)\"" + role + " /> " + text
        }
    }
    // A label standing in for a box the page hides (the walker's `hiddenToggleOf`) is kept as
    // the box is: it is what a click toggles.
    let isCheckOrRadio = (tag == "input" || tag == "label")
        && (node.content.inputData?.type == "checkbox" || node.content.inputData?.type == "radio")
    let isTop = node.interactivity.isTopElement || isCheckOrRadio
    // An interactive element the hit-test found covered is KEPT and annotated rather than
    // silently dropped, so the model can see it and dismiss whatever overlays it. Decorative /
    // non-interactive occluded nodes still fall through to the drop below.
    let occludedInteractive = node.interactivity.occludedBy != nil
        && node.interactivity.isInteractive
        && node.positioning.isVisible
    // A scrollable container is often a plain non-interactive div that the keep test would drop;
    // keep it so its tag and `[scrollable …]` readout reach the model alongside its aloha-id.
    let scrollableKept = node.positioning.scroll != nil && node.positioning.isVisible
    // A sealed region is kept for the same reason an occluded element is: an <iframe>
    // carrying no text would otherwise be dropped right back into the silent gap the marker
    // exists to break. Visibility is required as in the two rules above — a display:none
    // tracking frame occupies no pixels and must not be offered as clickable.
    let sealedKept = node.sealedMarker != nil && node.positioning.isVisible
    if (!node.interactivity.isHighlighted || !isTop) && !occludedInteractive && !scrollableKept && !sealedKept { return "" }
    let distance = abs(node.positioning.distanceToViewportBorder)
    let line: String
    if distance == 0 {
        line = emitInViewportElement(node, depth, nodesById, options)
    } else if distance > 0 && distance < 3000 {
        line = emitNearViewportElement(node, depth, nodesById, options)
    } else if distance >= 3000 && distance < 5000 {
        line = emitFarViewportElement(node, depth, nodesById, options)
    } else {
        line = ""
    }
    if line.isEmpty { return "" }
    return line + occlusionMarker(node) + scrollMarker(node) + (node.sealedMarker ?? "")
}

private func headingPrefix(_ tag: String) -> String? {
    guard tag.count == 2, tag.hasPrefix("h"), let n = Int(tag.dropFirst()), n >= 1, n <= 6 else { return nil }
    return String(repeating: "#", count: n)
}

private func contentText(_ node: DomNode) -> String {
    let raw = node.content.comprehensiveText ?? node.element.textContent ?? ""
    return truncateText(normalizeWhitespace(raw), fullContentTextCap)
}

/// Tags whose own line is suppressed because the walker renders their content via children
/// (list containers descend to `<li>`; table containers descend to `<tr>`; cells are folded
/// into their row).
private let structuralContainerTags: Set<String> = ["ul", "ol", "table", "thead", "tbody", "tfoot", "th", "td", "colgroup", "col"]

/// A header row (cells are `<th>`) is followed by a `| --- |` separator.
private func renderTableRow(_ node: DomNode, _ nodesById: [String: DomNode]) -> String {
    var cells: [String] = []
    var sawTh = false
    for childId in node.children {
        guard let cell = nodesById[childId], cell.positioning.isVisible else { continue }
        let cellTag = cell.element.tagName.lowercased()
        guard cellTag == "th" || cellTag == "td" else { continue }
        if cellTag == "th" { sawTh = true }
        cells.append(contentText(cell) + ariaCurrentMarker(cell))
    }
    guard !cells.isEmpty else { return "" }
    // A row whose cells hold nothing but code -- a highlighter's line-number column beside the
    // listing -- is no row: its code blocks print below where it stood.
    if cells.allSatisfy(\.isEmpty), holdsCodeBlock(node, nodesById) { return "" }
    let row = "| " + cells.joined(separator: " | ") + " |"
    guard sawTh else { return row }
    let separator = "| " + Array(repeating: "---", count: cells.count).joined(separator: " | ") + " |"
    return row + "\n" + separator
}

/// Whether a node renders as a kept interactive element (gets an actionable `{aloha-id …}` trailer).
/// A `<label>` standing in for a checkbox or radio the page hides behind a widget of its own (the
/// walker's `hiddenToggleOf`): a control, not a text wrapper -- never deduped against its text.
func isToggleProxy(_ node: DomNode) -> Bool {
    node.element.tagName.lowercased() == "label" && isCheckOrRadioType(node.content.inputData?.type)
}

func nodeIsKeptInteractive(_ node: DomNode) -> Bool {
    let tag = node.element.tagName.lowercased()
    let isCheckOrRadio = tag == "input" && (node.content.inputData?.type == "checkbox" || node.content.inputData?.type == "radio")
    let isTop = node.interactivity.isTopElement || isCheckOrRadio
    let occludedInteractive = node.interactivity.occludedBy != nil
        && node.interactivity.isInteractive
        && node.positioning.isVisible
    let scrollableKept = node.positioning.scroll != nil && node.positioning.isVisible
    // A sealed region is always an <iframe> — the only two places that set `sealedMarker`
    // both produce one — so it reaches the serializer through the two branches that admit
    // an iframe: here, and the early keep test in `renderInteractiveNode`. The structural
    // landmark branch of `renderFullNode` is gated on structureTags (header, footer,
    // aside, main, article, section, nav, fieldset) and can never see one, so it appends
    // no sealed marker. That asymmetry is deliberate; verified by instrumenting that
    // branch to shout and running every suite, including real Chrome — it never fired.
    let sealedKept = node.sealedMarker != nil && node.positioning.isVisible
    return (node.interactivity.isHighlighted && isTop) || occludedInteractive || scrollableKept || sealedKept
}

/// Lowercased letters+digits only, so the same title text matches whether or not
/// punctuation/whitespace differ.
private func dedupKey(_ s: String) -> String {
    String(String.UnicodeScalarView(s.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains)))
}

/// Value symbols that make a short string worth keeping even under the min-length gate — a "£5"
/// price or "20%" must survive while a bare vote-count "0" is dropped (a non-zero short number is
/// kept, ``isShortNumber``).
private let valueSymbols: Set<Character> = ["£", "$", "€", "¥", "₽", "₹", "%"]

/// A content-bearing leaf that `renderFullNode` would otherwise drop — a non-highlighted element
/// with no content branch, e.g. `<div class="price">£89.95</div>`. Its text is surfaced **once**,
/// and only when it is a leaf among the KEPT nodes (never an aggregating container like
/// `<ul>`/`<table>`, whose text is just its children joined).
///
/// `emittedAncestorKeys` holds the dedup keys of the *emitted* ancestor lines (the enclosing card).
/// Dedup is EXACT key membership, not substring containment: a title is dropped because it equals an
/// emitted ancestor's text, while a price like "£399" is never equal to the title and so is always
/// kept — even when the ancestor's label was truncated or the price is a substring of the title.
private func contentLeafLine(_ node: DomNode, _ listLevel: Int, _ nodesById: [String: DomNode], _ emittedAncestorKeys: Set<String>) -> String? {
    guard node.nodeType != "TEXT_NODE" else { return nil }   // text nodes are handled by renderFullNode
    guard node.positioning.isInViewport, node.positioning.isVisible else { return nil }
    let tag = node.element.tagName.lowercased()
    if structuralContainerTags.contains(tag) { return nil }
    if structureTags.contains(tag) { return nil }
    // Leaf among kept nodes only: if any child resolves to a kept node, that child carries the text.
    if node.children.contains(where: { nodesById[$0] != nil }) { return nil }
    let text = normalizeWhitespace(elementText(node))
    guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
    let hasValueSymbol = text.contains(where: { valueSymbols.contains($0) })
    guard text.count >= contentLeafMinChars || hasValueSymbol || isShortNumber(text) else { return nil }
    let key = dedupKey(text)
    if !key.isEmpty, emittedAncestorKeys.contains(key) { return nil }
    let indent = String(repeating: " ", count: min(max(listLevel, 0), 4) * 2)
    // AN IMAGE'S TEXT IS ITS ALT (or title): read as an image, `![alt]`, so it is never taken
    // for the caption, heading or paragraph beside it -- a figure printed its alt and its
    // `<figcaption>` as two identical-looking lines.
    if tag == "img" { return indent + "![" + truncateText(text, fullContentTextCap) + "]" }
    if let expanded = abbreviationLine(node, nodesById) { return indent + truncateText(expanded, fullContentTextCap) + ariaCurrentMarker(node) }
    return indent + truncateText(text, fullContentTextCap) + ariaCurrentMarker(node)
}

/// An `<abbr title>` read as the page shows it, its expansion after it: "DCN (Distribution
/// Center North)". The walker's own texts for it (`comprehensiveText`, `textContent`) are the
/// title glued in front of the abbreviation ("Distribution Center North DCN"); in a sentence the
/// title was dropped. What it SHOWS is its text nodes: the kept ones in `nodesById`, else the
/// walker's `childText`. Nil for any other element, an abbr without a title, or one whose title
/// only repeats its text.
private func abbreviationLine(_ node: DomNode, _ nodesById: [String: DomNode]) -> String? {
    guard node.element.tagName.lowercased() == "abbr",
          let title = node.element.attributes["title"].map(normalizeWhitespace), !title.isEmpty else { return nil }
    func shownText(_ n: DomNode) -> [String] {
        n.children.compactMap { nodesById[$0] }.flatMap { child -> [String] in
            child.nodeType == "TEXT_NODE"
                ? [normalizeWhitespace(child.element.textContent ?? child.element.childText ?? "")]
                : shownText(child)
        }
    }
    var shown = shownText(node).filter { !$0.isEmpty }.joined(separator: " ")
    if shown.isEmpty { shown = normalizeWhitespace(node.element.childText ?? "") }
    guard !shown.isEmpty else { return nil }
    if dedupKey(shown) == dedupKey(title) { return shown }
    return "\(shown) (\(title))"
}

/// A preformatted text's lines, each with its runs of spaces collapsed (indentation kept as one
/// space per run) and trailing blanks dropped, at most one empty line in a row.
func preformattedText(_ raw: String) -> String {
    var lines: [String] = []
    for line in raw.split(separator: "\n", omittingEmptySubsequences: false) {
        let collapsed = line.replacingOccurrences(of: "[ \t\r]+", with: " ", options: .regularExpression)
        let trimmed = String(collapsed.reversed().drop(while: { $0 == " " }).reversed())
        if trimmed.isEmpty, lines.last?.isEmpty ?? true { continue }
        lines.append(trimmed)
    }
    while lines.last?.isEmpty == true { lines.removeLast() }
    return stripLoneSurrogates(lines.joined(separator: "\n"))
}

// MARK: - Code blocks

/// A `<pre>` as ONE fenced code block: its lines as the page shows them -- every character, the
/// indentation and the tabs -- and each control in it printed in its place in the line, exactly
/// as a control in a sentence prints (``proseLine``), so a link in an RFC's contents keeps its id
/// and its line: `   [1] {aloha-id="…" a}. Introduction ........ [6] {aloha-id="…" a}`. A
/// control the read does not keep prints its text. A control's own line breaks are kept, so the
/// lines after it stay where they were. Every character the block shows is in it: a control
/// whose text is more than a label holds -- lines of their own, or more than
/// ``interactiveLabelCap`` characters -- prints that text whole in its brackets, and one whose
/// label leaves its text out prints the text after the label (``blockControlLabel``).
///
/// Each line loses its trailing blanks; blank lines at either end go, and inside at most one in a
/// row is kept. Nothing is cut: a listing read with its middle missing is a different program,
/// and the observation cap, page_read and page_grep are what keep a long page in bounds.
///
/// The fence is one backtick longer than the longest run of backticks inside (three at least), so
/// code that itself holds a fence (a markdown example) cannot close it. It carries no language:
/// the page rarely says one the read could trust.
///
/// The block itself, when it is kept (a scroll box, a covered or clickable element), and any box
/// the code sits in that is kept print one line each above the fence: `[code block] {aloha-id="…"
/// pre} [scrollable ↔ 0% · left]`, with the element's name when it has one (``codeBlockHeader``).
/// A control under the block that its text did not place prints there too, as itself. A block
/// with no text prints nothing but the lines of the controls in it, with no fence: a copy button
/// over an empty terminal animation is a button, not a code block. Every node under the block is
/// reported in `consumed`: the walker must not print any of it again.
///
/// A kept element inside a control prints after it, as itself; but a kept wrapper that is all a
/// control shows -- `<a><span tabindex=0>e_only</span></a>`, which the link's line reads
/// `[e_only]` -- prints no line of its own, as the read drops such a wrapper anywhere
/// (``serializeFullMarkdown``'s `shownTextKeys`): its words print once.
func preformattedBlock(
    _ node: DomNode,
    _ segments: [PreformattedSegment],
    _ nodesById: [String: DomNode],
    _ options: DomSerializeOptions,
    _ consumed: inout Set<String>
) -> String {
    var controls = Set<String>()
    for case let .control(id, _) in segments { controls.insert(id) }
    // Lines above the fence, in the order the walk meets them: the kept block and the boxes its
    // code sits in (`box`), and controls its text did not place.
    var headers: [(line: String, box: Bool)] = []
    if nodeIsKeptInteractive(node) { headers.append((codeBlockHeader(node), true)) }
    // A kept element under a control (a button inside a link) prints right after it.
    var nested: [String: [DomNode]] = [:]
    // The control around a control the walker read apart (a span with a tab stop in a link).
    var enclosing: [String: String] = [:]
    var seen = Set<String>()
    func take(_ id: String, under control: String?) {
        // A frame in the block is a document of its own, which its text does not hold: the
        // walker prints it after the block, as it prints any frame.
        guard let child = nodesById[id], child.element.tagName.lowercased() != "iframe", seen.insert(id).inserted else { return }
        if controls.contains(id) {
            if let control { enclosing[id] = control }
            for grandchild in child.children { take(grandchild, under: id) }
            return
        }
        if nodeIsKeptInteractive(child) {
            if let control {
                nested[control, default: []].append(child)
            } else if isPlainControl(child), case let line = emitInViewportElement(child, 0, nodesById, options), !line.isEmpty {
                headers.append((inlineControl(child, line), false))
            } else {
                headers.append((codeBlockHeader(child), true))
            }
        }
        for grandchild in child.children { take(grandchild, under: control) }
    }
    for id in node.children { take(id, under: nil) }
    consumed.formUnion(seen)

    var raw = ""
    var controlLines: [String] = []
    var hasCode = false
    // Where the last control placed in the text ends: one placed right there, with nothing
    // between, takes a space first (`[Copy] {…} [Fullscreen] {…}`, not `{…}[Fullscreen]`).
    var placedEnd: Int?
    // The words a control's line shows, by control, when the block gives it none of its own: all
    // it shows are the elements inside it.
    var shownKeys: [String: String] = [:]
    func textKey(_ node: DomNode) -> String {
        dedupKey(normalizeWhitespace(node.content.comprehensiveText ?? node.element.textContent ?? ""))
    }
    // A kept wrapper whose whole text the line of a control around it shows.
    func shownAbove(_ node: DomNode) -> Bool {
        guard node.interactivity.isHighlighted, dedupWrapperTags.contains(node.element.tagName.lowercased()),
              !isToggleProxy(node), case let key = textKey(node), !key.isEmpty else { return false }
        var around = enclosing[node.id]
        while let control = around {
            if shownKeys[control] == key { return true }
            around = enclosing[control]
        }
        return false
    }
    for segment in segments {
        switch segment {
        case let .text(text):
            raw += text
            if !hasCode, text.contains(where: { !$0.isWhitespace }) { hasCode = true }
        case let .control(id, text):
            if !hasCode, text.contains(where: { !$0.isWhitespace }) { hasCode = true }
            if let inside = nodesById[id], shownAbove(inside) { continue }
            // The blanks and line breaks around a control's words stay where they are, outside
            // its brackets: a link whose text starts on a new line starts that line.
            let first = text.firstIndex(where: { !$0.isWhitespace }) ?? text.endIndex
            let last = text.lastIndex(where: { !$0.isWhitespace }).map(text.index(after:)) ?? first
            let body = String(text[first..<last])
            // A kept element under it (a button inside a link) prints right after it, and after
            // its text when it prints as text: its id is printed nowhere else.
            let inner = (nested[id] ?? []).compactMap { inner -> String? in
                let line = emitInViewportElement(inner, 0, nodesById, options)
                return line.isEmpty ? nil : " " + inlineControl(inner, line)
            }.joined()
            if let control = nodesById[id], nodeIsKeptInteractive(control),
               case let line = emitInViewportElement(control, 0, nodesById, options), !line.isEmpty {
                let shown = blockControlLabel(control, body, nodesById).flatMap { relabeled(control, $0, nodesById, options) }
                let placed = inlineControl(control, shown ?? line) + inner
                if body.isEmpty, case let key = textKey(control), !key.isEmpty, dedupKey(placed).contains(key) { shownKeys[id] = key }
                controlLines.append(placed)
                if first == text.startIndex, placedEnd == raw.utf8.count { raw += " " }
                raw += String(text[..<first]) + placed
                placedEnd = raw.utf8.count
                raw += String(text[last...])
                continue
            }
            raw += String(text[..<last]) + inner
            if !inner.isEmpty { placedEnd = raw.utf8.count }
            raw += String(text[last...])
        }
    }
    guard hasCode else { return (headers.filter { !$0.box }.map(\.line) + controlLines).joined(separator: "\n") }
    let lines = codeBlockLines(raw)
    guard !lines.isEmpty else { return "" }
    let fence = String(repeating: "`", count: max(3, longestBacktickRun(lines) + 1))
    return (headers.map(\.line) + [fence] + lines + [fence]).joined(separator: "\n")
}

private func inlineControl(_ node: DomNode, _ line: String) -> String {
    line + occlusionMarker(node) + scrollMarker(node) + (node.sealedMarker ?? "")
}

/// `[code block] {aloha-id="…" pre}` and the element's markers: the line that keeps the id of a
/// block, or of a box its code sits in, that the read keeps. An element with a name of its own --
/// `<pre role="textbox" aria-label="Command">`, `<pre title="Click to copy">` -- says it:
/// `[code block: Command] {aloha-id="…" pre}`. Its state reads as a control's does: a folded
/// region `[code block] [aria: COLLAPSED] {aloha-id="…" div}`.
private func codeBlockHeader(_ node: DomNode) -> String {
    let name = ["aria-label", "aria-placeholder", "title"].lazy
        .compactMap { node.element.attributes[$0].map(normalizeWhitespace) }
        .first { !$0.isEmpty }
    let label = name.map { "code block: " + truncateText($0, interactiveLabelCap) } ?? "code block"
    var line = "[\(label)]"
    if isElementDisabled(node) { line += " [DISABLED]" }
    line = appendAriaStateMarkers(line, node)
    return line + inlineControl(node, interactiveTrailer(node, node.element.tagName.lowercased()))
}

/// The tags and roles of an element that prints as a control in a code block's lines (the
/// walker's `PRE_CONTROL_TAGS` and widget roles), not as a box the code sits in.
private let plainControlTags: Set<String> = ["a", "button", "input", "select", "textarea", "summary", "label", "option"]

private func isPlainControl(_ node: DomNode) -> Bool {
    guard node.positioning.scroll == nil else { return false }
    if plainControlTags.contains(node.element.tagName.lowercased()) { return true }
    guard let role = node.element.attributes["role"]?.trimmingCharacters(in: .whitespaces).lowercased() else { return false }
    return controlRoles.contains(role)
}

/// What a control in a code block holds in its brackets when its label is not what the block
/// needs, or nil for its label as it prints anywhere (``emitInViewportElement``):
/// - Text more than a label holds -- lines of its own, or more than ``interactiveLabelCap``
///   characters (a link around a whole example) -- is printed whole, every line and character of
///   it: `[line 1\nline 2] {aloha-id="…" a}`. A label would join the lines and cut the middle.
/// - A label that leaves the text out -- a name from `aria-label`, or a `title` that holds the
///   text in other case, which the walker then takes for the text -- is followed by the text, as
///   the label of a link whose title does not hold its text already reads: an RFC's `[TIMING]`
///   prints `["Remote Timing Attacks Are Practical" TIMING] {aloha-id="…" a}`, and `<a
///   aria-label="Section four">4</a>` prints `[Section four 4]`. A label the cap would cut gives
///   way to the text alone: a block holds no cut.
/// - A label made of the text's own characters with some left out -- a link's `<code>` part,
///   which a label skips: `<a><code>helper_fn</code>()</a>` is labelled "()" -- adds nothing the
///   block does not show, and gives way to the text alone: `[helper_fn()]`, not `[() helper_fn()]`.
/// A control with no text of its own here (an icon button, a field) keeps its label.
private func blockControlLabel(_ node: DomNode, _ body: String, _ nodesById: [String: DomNode]) -> String? {
    guard !body.isEmpty else { return nil }
    if body.contains(where: \.isNewline) || body.count > interactiveLabelCap { return body }
    let tag = node.element.tagName.lowercased()
    guard tag != "input", tag != "select", tag != "textarea" else { return nil }
    let label = controlLabel(node, nodesById)
    if label.isEmpty || label.contains("[content truncated") { return body }
    // Blanks aside: the label joins the words of a link's parts with a space (`<b>open</b>(2)`
    // reads "open (2)"), and the block's rule is about the characters shown.
    func characters(_ text: String) -> String { String(text.filter { !$0.isWhitespace }) }
    let named = characters(label)
    let shown = characters(body)
    if named.contains(shown) { return nil }
    var rest = shown[...]
    for character in named {
        guard let at = rest.firstIndex(of: character) else { return label + " " + body }
        rest = rest[rest.index(after: at)...]
    }
    return body
}

/// A control's line, as it prints anywhere, with `label` in its brackets in place of its own:
/// every marker and the trailer stay exactly as the control prints them. Nil for a control that
/// prints no brackets (a field).
private func relabeled(
    _ node: DomNode, _ label: String, _ nodesById: [String: DomNode], _ options: DomSerializeOptions
) -> String? {
    let standIn = "\u{E000}"
    var stand = node
    stand.element.attributes["aria-label"] = nil
    stand.element.attributes["aria-placeholder"] = nil
    stand.content.comprehensiveText = standIn
    stand.element.textContent = standIn
    let line = emitInViewportElement(stand, 0, nodesById, options)
    guard let at = line.range(of: "[" + standIn + "]") else { return nil }
    return line.replacingCharacters(in: at, with: "[" + label + "]")
}

/// A code block's text as lines: line endings made `\n`, trailing blanks dropped, no blank line at
/// either end and none doubled.
func codeBlockLines(_ raw: String) -> [String] {
    let text = stripLoneSurrogates(raw)
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
    var lines: [String] = []
    for line in text.components(separatedBy: "\n") {
        let kept = line.lastIndex(where: { !$0.isWhitespace }).map { String(line[...$0]) } ?? ""
        if kept.isEmpty, lines.last?.isEmpty ?? true { continue }
        lines.append(kept)
    }
    while lines.last?.isEmpty == true { lines.removeLast() }
    return lines
}

private func longestBacktickRun(_ lines: [String]) -> Int {
    var longest = 0
    for line in lines where line.contains("`") {
        var run = 0
        for character in line {
            run = character == "`" ? run + 1 : 0
            longest = max(longest, run)
        }
    }
    return longest
}

/// The text a paragraph prints as its line when nothing under it prints anything (``renderFullNode``
/// falls back to its text): a visible `<p>` (or another tag printed as a plain line of text, a
/// heading aside) with no kept control, block or visible node below it. Nil for anything else.
private func openingParagraphText(_ node: DomNode, _ nodesById: [String: DomNode]) -> String? {
    let tag = node.element.tagName.lowercased()
    guard node.nodeType != "TEXT_NODE", node.positioning.isVisible, inlineTextTags.contains(tag), headingPrefix(tag) == nil,
          !nodeIsKeptInteractive(node), node.content.preformatted == nil else { return nil }
    func printsNothing(_ id: String) -> Bool {
        guard let child = nodesById[id] else { return true }
        return !child.positioning.isVisible && !nodeIsKeptInteractive(child) && child.content.preformatted == nil
            && child.children.allSatisfy(printsNothing)
    }
    guard node.children.allSatisfy(printsNothing) else { return nil }
    let text = contentText(node)
    return text.isEmpty ? nil : text
}

/// What ends the line of a list item holding a code block, besides the block: a list or a table
/// before it prints as itself, row by row and item by item.
private let blocksBesideCode: Set<String> = ["ul", "ol", "dl", "table"]

/// Whether a node is a code block or holds one among the kept nodes under it.
func holdsCodeBlock(_ node: DomNode, _ nodesById: [String: DomNode]) -> Bool {
    if node.content.preformatted != nil { return true }
    return node.children.contains { nodesById[$0].map { holdsCodeBlock($0, nodesById) } ?? false }
}

/// A count, a page number, a badge: digits, optionally with a sign or a separator ("1", "12",
/// "-3", "2/9"). Kept by the short-leaf gate in ``contentLeafLine`` -- except a bare zero, the
/// vote / notification count chrome every listing carries ("0"); a zero that means something
/// ("0 items left") sits in its sentence and is read with it.
func isShortNumber(_ text: String) -> Bool {
    text.contains(where: \.isNumber) && text.allSatisfy { $0.isNumber || "+-.,/:".contains($0) }
        && text.contains(where: { $0.isNumber && $0 != "0" })
}

/// A short text that is a bare zero ("0", "00") or a glyph with no letter and no digit ("--",
/// "»"), and carries no value symbol: chrome when it stands alone.
func isBareZeroOrGlyph(_ text: String) -> Bool {
    if text.contains(where: \.isLetter) || text.contains(where: { valueSymbols.contains($0) }) { return false }
    let digits = text.filter(\.isNumber)
    if digits.isEmpty { return true }
    return digits.allSatisfy { $0 == "0" } && text.allSatisfy { $0.isNumber || "+-.,/:".contains($0) }
}

/// Elements that render NOTHING of their own in the read (no content branch) and so lose the
/// sentence they hold to the fragments under them: `<span class="todo-count"><strong>1</strong>
/// item left</span>` came back as "item left" (the 1 fell under the short-leaf gate), "Page
/// <b>2</b> of <b>9</b>" in a `<div>` as "Page" / "of". Such an element whose content is only
/// text and inline formatting -- no control, no block -- is read as ONE line, like a `<p>`.
private let inlineSentenceTags: Set<String> = ["span", "div", "small", "label", "dd", "cite", "em", "strong", "b", "i"]

/// Inline formatting that is part of the sentence around it.
private let inlineFormattingTags: Set<String> = [
    "b", "strong", "em", "i", "u", "s", "small", "sup", "sub", "mark", "abbr", "time", "data", "code",
    "span", "kbd", "del", "ins", "q", "cite", "var", "bdi", "bdo", "font", "tt", "big", "wbr"
]

/// Whether `node` holds one sentence of text and inline formatting (see ``inlineSentenceTags``):
/// at least one text node of its own with a letter or digit, at least one inline element, and
/// no control, block or other element anywhere under it.
private func isInlineSentence(_ node: DomNode, _ nodesById: [String: DomNode]) -> Bool {
    var ownText = false
    var inlineChild = false
    var links = 0
    for childId in node.children {
        guard let child = nodesById[childId] else { continue }
        if child.nodeType == "TEXT_NODE" {
            let text = child.element.textContent ?? child.element.childText ?? ""
            if text.contains(where: { $0.isLetter || $0.isNumber }) { ownText = true }
            continue
        }
        guard inlineOnly(child, nodesById, &links) else { return false }
        inlineChild = true
    }
    return ownText && inlineChild && links <= sentenceLinksMax
}

/// The links a sentence may hold and still read as one line, each in place with its id: "Step
/// <b>3</b> of <b>4</b>: <a>Edit</a>" read "Step" / "3" / "of" / "4" on four lines (W6 client
/// review). More links than this is a menu or a list of links, read link by link.
private let sentenceLinksMax = 2

private func inlineOnly(_ node: DomNode, _ nodesById: [String: DomNode], _ links: inout Int) -> Bool {
    if node.nodeType == "TEXT_NODE" { return true }
    let tag = node.element.tagName.lowercased()
    if tag == "a", nodeIsKeptInteractive(node) {
        links += 1
        return true
    }
    guard inlineFormattingTags.contains(tag), !nodeIsKeptInteractive(node) else { return false }
    return node.children.allSatisfy { id in nodesById[id].map { inlineOnly($0, nodesById, &links) } ?? true }
}

/// One-character separators the walker keeps between two numbers ("4/5", "10:30", "3-4"), joined
/// to both without a space.
private let numberSeparators: Set<Character> = ["/", ":", "-", "\u{2013}", ".", ",", "\u{00D7}"]

/// Punctuation that never takes a space before it when prose parts are rejoined.
private let clingingPunctuation: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]", "}", "%", "\u{2019}"]

/// Renders a PROSE block as ONE line in document order, keeping inline link/button text IN
/// PLACE with its `{aloha-id …}` trailer, and reporting every node id it consumed so the walker
/// does not re-emit the same sentence as loose fragments. Returns nil when the node has no
/// serializable children, in which case the caller falls back to `contentText`.
///
/// The walker's own `comprehensiveText` cannot carry prose: the in-page collector builds it from
/// the element's direct text nodes PLUS `getFirstDescendantText`, which deliberately stops at
/// every interactive descendant (right for a control's label, fatal for a sentence). So a
/// paragraph with inline `<a>`s came back as the sentence TWICE — once without `<b>`, once with —
/// and with every link's words deleted from both, then a third time as one line per fragment.
///
/// `leadingWrappers` receives, in document order, the children of the block after which the
/// walker prints the block's line: those holding a promoted text wrapper that OPENS the block
/// (see the wrapper branch below), so the wrapper's line prints above the block's, not below.
/// A heading never moves its line (``renderFullNode`` drops what it receives here).
///
/// The line ENDS at the first code block under it, and at the first node `endsLine` names: what
/// comes after prints after the block, where the page has it, so a term `Usage: <span>call it
/// <pre>…</pre> and more</span>` reads "Usage: call it", the block, then "and more". A line that
/// `opensPastBlock` passes a block that comes before anything of it: a heading, a term or a
/// caption that starts with its code has the words after the code as its line, printed above it
/// -- a heading still starts its section -- not its whole text, which its nodes print again.
///
/// `printed` holds the ids the walker printed already. An element on the way down to a block is
/// left to the walk (the walk reaches the block through it), after the line around it took its
/// words before the block: `<li><p>Run this: <pre>…</pre> then go</p></li>` reads "- Run this:"
/// in the item's line, and the paragraph, rendered next, has nothing left before the block.
private func proseLine(
    _ node: DomNode,
    _ nodesById: [String: DomNode],
    _ options: DomSerializeOptions,
    _ consumed: inout Set<String>,
    _ leadingWrappers: inout [String],
    printed: Set<String> = [],
    opensPastBlock: Bool = false,
    endsLine: (DomNode) -> Bool = { _ in false }
) -> String? {
    var parts: [String] = []
    var seen = Set<String>()    // recursion guard
    var taken = Set<String>()   // ids folded into this line — the walker must not print them again
    var leading: [String] = []                              // direct wrappers met before any part
    var wrappers: [(wrapper: DomNode, child: String)] = []  // every wrapper met, under which child
    func markTaken(_ node: DomNode) {
        for id in node.children where nodesById[id] != nil && !seen.contains(id) {
            seen.insert(id)
            taken.insert(id)
            if let grandchild = nodesById[id] { markTaken(grandchild) }
        }
    }
    var path: [String] = []     // the elements this line is inside of, down to the one visited
    var ended = false           // the line has met its end: nothing after it is part of it
    var metPrinted = false      // a node under it was printed already
    // A CODE BLOCK is never part of a line: it prints as its own block where the walker reaches
    // it, so neither it nor any element on the way down to it is taken, and the line ends there
    // -- or, when nothing of the line came before it and the line may open past it, goes on.
    func meetBlock() {
        for open in path { taken.remove(open) }
        if !opensPastBlock || !parts.isEmpty || metPrinted { ended = true }
    }
    func visit(_ id: String, under top: String?) {
        guard !ended, let child = nodesById[id], !seen.contains(id) else { return }
        seen.insert(id)
        if printed.contains(id) {
            metPrinted = true
            return
        }
        if child.content.preformatted != nil || endsLine(child) {
            meetBlock()
            return
        }
        taken.insert(id)
        if child.nodeType == "TEXT_NODE" {
            let text = normalizeWhitespace(child.element.textContent ?? child.element.childText ?? "")
            if !text.isEmpty { parts.append(text) }
            return
        }
        let childTag = child.element.tagName.lowercased()
        // An abbreviation in a sentence keeps its expansion: "the DCN (Distribution Center
        // North) team".
        if childTag == "abbr", !nodeIsKeptInteractive(child), let expanded = abbreviationLine(child, nodesById) {
            guard child.positioning.isVisible else { return }
            markTaken(child)
            parts.append(expanded)
            return
        }
        if nodeIsKeptInteractive(child) {
            // A PROMOTED text wrapper (a `<span>`/`<div>` "interactive" only because it carries
            // text) is left to the walker, which already dedups its redundant `{aloha-id}` label
            // line against the content line above it. Only a genuinely actionable element is
            // folded in here.
            //
            // One that OPENS the block -- nothing of the line comes before it -- is printed by
            // the walker above the line rather than below it. Below, it sat directly over the
            // NEXT entry and read as that entry's: in a reference manual, `<p><span>Changed in
            // version 2.4: </span>The result is now ...</p>` printed the paragraph, then
            // `[Changed in version 2.4:]` right above the next function's signature. When the
            // line is built here only a direct child counts: it is the only kind the walker
            // reaches (one under a folded element is never walked). The line itself is
            // unchanged; only its place moves.
            if dedupWrapperTags.contains(childTag), !isToggleProxy(child) {
                taken.remove(id)
                if top == nil, parts.isEmpty { leading.append(id) }
                wrappers.append((child, top ?? id))
                return
            }
            // A control holding a code block is the walker's too, block and all.
            if holdsCodeBlock(child, nodesById) {
                taken.remove(id)
                meetBlock()
                return
            }
            let line = emitInViewportElement(child, 0, nodesById, options)
            if !line.isEmpty {
                parts.append(line + occlusionMarker(child) + scrollMarker(child) + (child.sealedMarker ?? ""))
                return
            }
            // `emitInViewportElement` returns "" for `<code>` and for a wrapper whose label an
            // interactive descendant already carries — descend rather than swallow the subtree.
        }
        // An element whose text nodes the walk did not keep (a one-character "2" in "Page
        // <b>2</b> of 9") still carries that text itself.
        if !child.children.contains(where: { nodesById[$0] != nil }) {
            guard child.positioning.isVisible else { return }
            let own = normalizeWhitespace(elementText(child))
            if !own.isEmpty { parts.append(own) }
            return
        }
        path.append(id)
        for grandchild in child.children { visit(grandchild, under: top ?? id) }
        path.removeLast()
    }
    for childId in node.children { visit(childId, under: nil) }
    if parts.isEmpty {
        // Its words printed in the line of an element around it: nothing is left for its line,
        // and its own text (the caller's fallback) would print them again.
        if metPrinted { return "" }
        leadingWrappers.append(contentsOf: wrappersOpening(node, wrappers, nodesById))
        return nil
    }
    consumed.formUnion(taken)
    leadingWrappers.append(contentsOf: leading)
    // The whitespace that separated the original nodes is already gone (`normalizeWhitespace`),
    // so the parts are rejoined with a single space — except before clinging punctuation
    // ("… the community. It uses …", not "… the community . It …").
    var joined = ""
    var glued = false
    for part in parts {
        // A separator between two numbers joins them as the page shows them: "4/5", "10:30".
        let separator = part.count == 1 && numberSeparators.contains(part.first!) && joined.last?.isNumber == true
        if separator {
            joined += part
            glued = true
            continue
        }
        if glued, part.first?.isNumber == true {
            joined += part
            glued = false
            continue
        }
        glued = false
        if !joined.isEmpty, part.first.map(clingingPunctuation.contains) != true { joined += " " }
        joined += part
    }
    return truncateText(joined, fullContentTextCap)
}

/// For a block whose line is its OWN text (``proseLine`` found no part to build it from, as when
/// the walk kept only a wrapper because the paragraph's one text node repeats its text): the
/// children, in order, holding wrappers that open that text. Nothing is folded here, so every
/// child stays the walker's -- one under another element too -- and a wrapper comes first only when
/// the text starts with the words of every wrapper before it and its own, which the in-page
/// collector writes in document order. A child holding a wrapper that does not come first is never
/// returned, nor anything after it.
///
/// The text is the only clue to where a wrapper stands, so a wrapper comes first only when that clue
/// can be trusted:
/// - It is a wrapper the walker PROMOTED for its text (``isPromotedTextWrapper``). The collector
///   leaves a control's words out of its block's text, so text that starts with a control's label
///   is the block's own opening words, not the control: `<p>Read more about the return policy.
///   <span role="button">Read more</span></p>` would put the trailing button above the paragraph.
/// - Its words are in the text once, and the block's own text does not start with them. A
///   trailing note that repeats the paragraph's opening words (`<p>Changed in version 2.4: see
///   the note.<span>Changed in version 2.4:</span></p>`) matches the start as well as the end.
///   The second test also catches a control the walker sent no attribute for: its words are not
///   in the text, so the block's own words are what match.
///
/// Only a wrapper with nothing kept under it can come first here, so the walker prints its label and
/// nothing else, and its words are all of its text. And nothing is returned when the wrappers
/// ARE the whole text: the walker then drops the label as a repeat of the line.
private func wrappersOpening(
    _ block: DomNode,
    _ wrappers: [(wrapper: DomNode, child: String)],
    _ nodesById: [String: DomNode]
) -> [String] {
    let whole = dedupKey(contentText(block))
    let own = dedupKey(normalizeWhitespace(block.element.childText ?? ""))
    var rest = whole
    var leading = 0
    for (wrapper, _) in wrappers {
        guard !wrapper.children.contains(where: { nodesById[$0] != nil }), isPromotedTextWrapper(wrapper) else { break }
        let key = dedupKey(normalizeWhitespace(elementText(wrapper)))
        guard !key.isEmpty, rest.hasPrefix(key),
              whole.components(separatedBy: key).count == 2, !own.hasPrefix(key) else { break }
        rest.removeFirst(key.count)
        leading += 1
    }
    guard !rest.isEmpty else { return [] }
    var children: [String] = []
    var index = 0
    while index < leading {
        let child = wrappers[index].child
        guard let last = wrappers.lastIndex(where: { $0.child == child }), last < leading else { break }
        children.append(child)
        index = last + 1
    }
    return children
}

/// The tags the in-page walker promotes to "interactive" for carrying text alone (more than 15
/// characters; `button` aside, which is no wrapper). A kept wrapper of any other tag is a control.
private let textPromotedTags: Set<String> = ["span", "li", "h1", "h2", "h3", "h4", "h5", "h6"]

/// The roles that make the in-page collector take an element for a control (its
/// `INTERACTIVE_ROLES`), and so leave its words out of the text of the block around it.
private let controlRoles: Set<String> = [
    "button", "link", "menuitem", "menuitemradio", "menuitemcheckbox", "radio", "checkbox", "tab", "switch",
    "slider", "spinbutton", "combobox", "searchbox", "textbox", "listbox", "option", "scrollbar",
]

/// Whether a kept wrapper is one the walker promoted for its text rather than a control: a
/// promotable tag with none of the attributes that make an element clickable or focusable -- a
/// control role, a `tabindex`, an inline handler, `contenteditable`, a pressed, checked or popup
/// state. The walker sends an element's attributes when it carries a role, a `tabindex`, an
/// `onclick` or one of those states; a control it sends none for is caught by the text tests in
/// ``wrappersOpening``.
private func isPromotedTextWrapper(_ node: DomNode) -> Bool {
    guard textPromotedTags.contains(node.element.tagName.lowercased()) else { return false }
    let attributes = node.element.attributes
    if let role = attributes["role"], controlRoles.contains(role.trimmingCharacters(in: .whitespaces).lowercased()) {
        return false
    }
    if attributes.keys.contains(where: { $0.lowercased().hasPrefix("on") }) { return false }
    if let editable = attributes["contenteditable"], editable.lowercased() != "false" { return false }
    return !["tabindex", "aria-pressed", "aria-checked", "aria-haspopup"].contains { attributes[$0] != nil }
}

func renderFullNode(
    _ node: DomNode,
    _ depth: Int,
    _ nodesById: [String: DomNode],
    _ options: DomSerializeOptions = DomSerializeOptions(),
    _ consumed: inout Set<String>,
    _ leadingWrappers: inout [String],
    printed: Set<String> = []
) -> String {
    if node.nodeType == "TEXT_NODE" {
        if !node.positioning.isInViewport { return "" }
        // Preformatted text (`<pre>`, white-space:pre*) keeps its lines: the walker marks it.
        if node.element.attributes["aloha-pre"] != nil {
            return truncateText(preformattedText(node.element.textContent ?? ""), fullContentTextCap)
        }
        let text = truncateText(normalizeWhitespace(node.element.textContent ?? node.element.childText ?? ""), fullContentTextCap)
        // A LONE SHORT TEXT gets the content-leaf gate's zero rule (``contentLeafLine``): the
        // walker keeps one-character letters and digits so a sentence keeps its "1" or "A", and a
        // sentence reads them in place (``proseLine``); a text standing alone that is a bare zero
        // -- the vote / notification count every listing carries -- or a glyph with no letter
        // and no digit is chrome (W6 client review: `<div class="zero-badge">0</div>` read "0").
        if text.count < contentLeafMinChars, node.element.attributes["aloha-code"] == nil, isBareZeroOrGlyph(text) { return "" }
        return text.isEmpty ? "" : text
    }
    let tag = node.element.tagName.lowercased()

    // A code block prints whole, as itself, whatever else the `<pre>` is (``preformattedBlock``).
    if let segments = node.content.preformatted {
        return node.positioning.isVisible ? preformattedBlock(node, segments, nodesById, options, &consumed) : ""
    }

    // Interactive elements take priority: they always render with their actionable trailer so
    // navigation never degrades, even when they sit inside a heading / list item / cell.
    if nodeIsKeptInteractive(node) && !structureTags.contains(tag) {
        let line = emitInViewportElement(node, depth, nodesById, options)
        return line.isEmpty ? "" : line + occlusionMarker(node) + scrollMarker(node) + (node.sealedMarker ?? "")
    }

    if let prefix = headingPrefix(tag), node.positioning.isVisible {
        // A heading's line always prints FIRST, its wrappers below it as they always were. The
        // outline, page_read and page_grep start a section at its heading line, so a wrapper
        // printed above it fell into the section before: `<h2><span role="button">Hide</span>
        // Install ...</h2>` put `[Hide]` under the previous heading, and `<h2><span title="...">
        // API</span> <a>¶</a></h2>` the span holding the heading's own title word.
        var heldBelow: [String] = []
        let text = proseLine(node, nodesById, options, &consumed, &heldBelow, printed: printed, opensPastBlock: true) ?? contentText(node)
        return text.isEmpty ? "" : "\(prefix) \(text)"
    }

    // `depth` here is the list-nesting level supplied by the walker (1 inside the outermost
    // <ul>/<ol>), so the indent is `(level - 1)` clamped to [0, 4].
    if tag == "li" && node.positioning.isVisible {
        let indentLevel = min(max(depth - 1, 0), 4)
        let bullet = String(repeating: " ", count: indentLevel * 2) + "-"
        // AN ITEM HOLDING A CODE BLOCK is never a label (the walker does not promote it), so what
        // is under it prints below its line, in order, the code where it stands. Its line is
        // the words before the first block -- the code, or a list or a table, which print as
        // themselves below it: "- Unions of unions are flattened, e.g.:", the example's fence,
        // then the paragraph after it -- not the item's whole text, which every paragraph under
        // it would print again, nor a table's cells run into one line. Words the walk kept no
        // node for (the item's own text beside the block) are its own text nodes' (`childText`),
        // never its whole text: a box that opens with the block, `<li><div><pre>…</pre> words
        // </div></li>`, prints its words below the block as the walk reaches them.
        if holdsCodeBlock(node, nodesById) {
            func code(_ id: String) -> Bool { nodesById[id].map { holdsCodeBlock($0, nodesById) } ?? false }
            var heldBelow: [String] = []
            if let text = proseLine(node, nodesById, options, &consumed, &heldBelow, printed: printed,
                                    endsLine: { blocksBesideCode.contains($0.element.tagName.lowercased()) }) {
                return bullet + " " + text + ariaCurrentMarker(node)
            }
            // Its opening words a paragraph that prints its own text, no node under it giving the
            // line a word (its one kept node an anchor the page shows only on hover): that text
            // is the item's line, not a bare marker with the words below it.
            if let first = node.children.lazy.compactMap({ nodesById[$0] }).first,
               let text = openingParagraphText(first, nodesById) {
                func take(_ node: DomNode) {
                    consumed.insert(node.id)
                    for id in node.children { if let child = nodesById[id] { take(child) } }
                }
                take(first)
                return bullet + " " + text + ariaCurrentMarker(node)
            }
            let others = node.children.contains { nodesById[$0] != nil && !code($0) }
            let text = others ? "" : normalizeWhitespace(node.element.childText ?? "")
            return bullet + (text.isEmpty ? "" : " " + text) + ariaCurrentMarker(node)
        }
        let text = contentText(node)
        return bullet + " " + text + ariaCurrentMarker(node)
    }

    // Containers and cells render nothing on their own line; their content is folded into the row.
    if tag == "tr" {
        return renderTableRow(node, nodesById)
    }
    if structuralContainerTags.contains(tag) { return "" }

    // Structural landmarks (nav/main/header/…) keep a minimal line + trailer so their ids stay
    // clickable and occlusion/scroll keep keying off them.
    if structureTags.contains(tag) && node.children.count > 0 {
        var c = "[\(tag)"
        if let role = node.element.attributes["role"], !role.isEmpty { c += " role=\"\(role)\"" }
        if let ariaLabel = node.element.attributes["aria-label"], !ariaLabel.isEmpty { c += " \"\(normalizeWhitespace(ariaLabel))\"" }
        c += "]"
        if tag == "fieldset", isElementDisabled(node) { c += " [DISABLED]" }
        // Expose the aloha-id ONLY on a landmark that is genuinely actionable (a clickable
        // nav/header — rare). A PURE structural landmark keeps its line for page-shape context
        // but drops the id trailer: the agent never clicks a `[nav]` / `[header]` / `[article]`
        // container, yet those accounted for ~1/3 of a snapshot's id markers (~800 tok on a
        // forum listing). The node keeps its INTERNAL id, so occlusion / scroll / findByText
        // keying is unaffected — only the redundant on-screen marker is dropped.
        if node.interactivity.isInteractive || node.interactivity.isInput || node.interactivity.isSelect {
            c += interactiveTrailer(node, tag)
        }
        return c + occlusionMarker(node) + scrollMarker(node)
    }

    if inlineTextTags.contains(tag) && node.positioning.isVisible {
        let text = proseLine(node, nodesById, options, &consumed, &leadingWrappers, printed: printed, opensPastBlock: true) ?? contentText(node)
        return text.isEmpty ? "" : text
    }
    if inlineSentenceTags.contains(tag), node.positioning.isVisible, isInlineSentence(node, nodesById) {
        return (proseLine(node, nodesById, options, &consumed, &leadingWrappers, printed: printed) ?? "") + ariaCurrentMarker(node)
    }
    // AN ELEMENT MARKED CURRENT THAT RENDERS NOTHING OF ITS OWN -- a pager's `<span
    // aria-current="page">2</span>`, whose text node would print "2" on its own line with
    // nothing saying it is the page in force: its text, once, with the marker, and its text
    // nodes are folded into that line.
    let current = ariaCurrentMarker(node)
    if !current.isEmpty, node.positioning.isVisible, !node.children.isEmpty,
       node.children.allSatisfy({ nodesById[$0].map { $0.nodeType == "TEXT_NODE" } ?? true }) {
        let text = contentText(node)
        if !text.isEmpty {
            consumed.formUnion(node.children)
            return text + current
        }
    }
    return ""
}

public func serializeFullMarkdown(_ nodes: [DomNode], _ options: DomSerializeOptions = DomSerializeOptions()) -> String {
    var nodesById: [String: DomNode] = [:]
    for node in nodes { nodesById[node.id] = node }
    let childIds = Set(nodes.flatMap(\.children))
    let roots = nodes.filter { !childIds.contains($0.id) }
    var output: [String] = []
    var visited = Set<String>()
    // `listLevel` is the list-nesting depth (number of <ul>/<ol> ancestors), which drives `<li>`
    // indentation; other structural lines render flush-left and ignore it. `emittedAncestorKeys`
    // holds the dedup keys of ancestors that actually emitted a line (the enclosing "card"), so a
    // content leaf can skip reprinting text the card already showed — by EXACT key match, never
    // substring, so values like prices are never mistaken for the title.
    func walk(_ id: String, _ listLevel: Int, _ emittedAncestorKeys: Set<String>, _ shownTextKeys: Set<String>) {
        guard let node = nodesById[id], !visited.contains(id) else { return }
        visited.insert(id)
        let tag = node.element.tagName.lowercased()
        // Drop a PROMOTED text wrapper (span/div/p/h*/li/…) whose whole text an ancestor
        // already SHOWED as a content line — e.g. a byline `<span>` promoted to a label line
        // that just repeats the `<p>` content rendered above it. `shownTextKeys` holds ONLY
        // the keys of ancestors whose rendered line genuinely displayed the text, so a
        // landmark `[header]` line (which shows the tag, not its subtree text) never triggers
        // this. Genuinely-actionable tags (a/button/input) are NOT in `dedupWrapperTags`, so
        // their ids are never dropped; the wrapper's own interactive children still render.
        if node.interactivity.isHighlighted, node.nodeType != "TEXT_NODE", dedupWrapperTags.contains(tag), !isToggleProxy(node) {
            let key = dedupKey(normalizeWhitespace(node.content.comprehensiveText ?? node.element.textContent ?? ""))
            if !key.isEmpty, shownTextKeys.contains(key) {
                for childId in node.children { walk(childId, listLevel, emittedAncestorKeys, shownTextKeys) }
                return
            }
        }
        // A prose block renders its whole subtree into ONE line and reports those ids here, so
        // the walker does not print the same sentence again fragment by fragment.
        var consumed = Set<String>()
        var leadingWrappers: [String] = []
        // What the walker printed already keeps a line from printing it again around a code block
        // (``proseLine``): a read that does not ask for blocks reads as it did before them.
        let rendered = renderFullNode(node, listLevel, nodesById, options, &consumed, &leadingWrappers,
                                      printed: options.codeBlocks ? visited : [])
        visited.formUnion(consumed)
        // The node's own line waits until the children holding its LEADING promoted wrappers
        // (``proseLine``) have been walked, so their lines print above it. No child before the
        // last of them gave the line anything, and every child is still walked exactly as before
        // -- same keys, same order, same dedup -- so only the place of this one line changes.
        // A code block's lines are the only ones that may open a fence; on a read that asks for
        // blocks every other line that looks like one is escaped (``escapingCodeFences``), and on
        // any other read it prints as it did before blocks. A block with nothing to print has no
        // leaf line either: its text would be the code flattened.
        var ownLine: String?
        let isCodeBlock = node.content.preformatted != nil
        func pageText(_ line: String) -> String { options.codeBlocks ? escapingCodeFences(line) : line }
        if !rendered.isEmpty {
            ownLine = isCodeBlock ? rendered : pageText(rendered)
        } else if !isCodeBlock, let contentLine = contentLeafLine(node, listLevel, nodesById, emittedAncestorKeys) {
            ownLine = pageText(contentLine)
        }
        if leadingWrappers.isEmpty, let line = ownLine {
            output.append(line)
            ownLine = nil
        }
        var nextKeys = emittedAncestorKeys
        var nextShown = shownTextKeys
        if !rendered.isEmpty {
            let own = dedupKey(normalizeWhitespace(node.content.comprehensiveText ?? node.element.textContent ?? ""))
            if !own.isEmpty {
                nextKeys.insert(own)
                // Register as "shown" ONLY when the rendered line genuinely contains this text
                // (a content line or a promoted label) — never a landmark tag-line, whose
                // comprehensiveText is the whole subtree and would wrongly suppress content.
                if dedupKey(rendered).contains(own) { nextShown.insert(own) }
            }
        }
        let childListLevel = (tag == "ul" || tag == "ol") ? listLevel + 1 : listLevel
        for childId in node.children {
            walk(childId, childListLevel, nextKeys, nextShown)
            if childId == leadingWrappers.last, let line = ownLine {
                output.append(line)
                ownLine = nil
            }
        }
        if let line = ownLine { output.append(line) }
    }
    for root in roots {
        walk(root.id, 0, [], [])
    }
    return output.joined(separator: "\n")
}

public func buildOutOfViewSummary(_ nodes: [DomNode], _ direction: String, _ nodesById: [String: DomNode], _ options: DomSerializeOptions = DomSerializeOptions()) -> [String] {
    guard !nodes.isEmpty else { return [] }
    let priorityOrder = ["h1", "h2", "h3", "h4", "h5", "h6", "nav", "button", "input", "select", "textarea", "p", "a"]
    let priorityTags = Set(priorityOrder)
    let proseTags: Set<String> = ["p", "a"]
    let sorted = nodes.sorted { a, b in
        let aTag = a.element.tagName.lowercased()
        let bTag = b.element.tagName.lowercased()
        let aIndex = priorityOrder.firstIndex(of: aTag) ?? -1
        let bIndex = priorityOrder.firstIndex(of: bTag) ?? -1
        if aIndex != -1 && bIndex != -1 {
            if aIndex != bIndex { return aIndex < bIndex }
            return abs(a.positioning.distanceToViewportBorder) < abs(b.positioning.distanceToViewportBorder)
        }
        if aIndex != -1 { return true }
        if bIndex != -1 { return false }
        return abs(a.positioning.distanceToViewportBorder) < abs(b.positioning.distanceToViewportBorder)
    }
    let maxElements = 15
    let headingsAndControls = sorted.filter { node in
        let tag = node.element.tagName.lowercased()
        return priorityTags.contains(tag) && !proseTags.contains(tag)
    }
    let paragraphsAndLinks = sorted.filter { proseTags.contains($0.element.tagName.lowercased()) }
    let others = sorted.filter { !priorityTags.contains($0.element.tagName.lowercased()) }
    var picked = Array(headingsAndControls.prefix(8))
    if picked.count < maxElements {
        picked.append(contentsOf: paragraphsAndLinks.prefix(min(4, maxElements - picked.count)))
    }
    if picked.count < maxElements {
        picked.append(contentsOf: others.prefix(maxElements - picked.count))
    }
    let rendered = picked.map { emitOutOfViewElement($0, 0, nodesById, options) }
    let omitted = nodes.count - picked.count
    guard omitted > 0 else { return rendered }
    let scrollHint = direction == "above" ? "scroll up" : "scroll down"
    return rendered + ["... and \(omitted) more elements (\(scrollHint) to see all)"]
}
