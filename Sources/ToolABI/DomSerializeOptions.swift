import Foundation

// Lives in ToolABI, with the DOM model, because
// `AgentDOMSnapshotting.getInteractMarkdown` takes it across the module boundary.

public struct DomSerializeOptions: Sendable {
    public var includeUrls: Bool
    /// Pre-clean the DOM (drop boilerplate / chrome) before serialization. Baseline OFF.
    public var cleanDom: Bool
    /// Extract embedded site JSON (JSON-LD / framework data) as a structured block. Baseline OFF.
    public var extractSiteJson: Bool
    /// Read each `<pre>` as one fenced code block: the walk reads its text whole and keeps only
    /// the controls in it, and page text that starts like a fence is escaped. Baseline OFF -- the
    /// walk reads a `<pre>` node by node, and the read is the one before code blocks -- because
    /// the block's text rides on a node field (`preformatted`) that a host's own pass over the
    /// nodes may not carry.
    public var codeBlocks: Bool

    public init(
        includeUrls: Bool = false,
        cleanDom: Bool = false,
        extractSiteJson: Bool = false,
        codeBlocks: Bool = false
    ) {
        self.includeUrls = includeUrls
        self.cleanDom = cleanDom
        self.extractSiteJson = extractSiteJson
        self.codeBlocks = codeBlocks
    }
}
