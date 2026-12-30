import Foundation
import ToolABI

/// The order is the advertising order — ``getNativeAgentToolSchemas()`` maps over
/// this list, so it is also the order a `tools/list` response comes back in.
/// `manage_tabs` leads because it is the only one that can produce the aloha-ids
/// the other eight address.
public let nativeAgentToolNames: [String] = [
    "manage_tabs",
    "page_click",
    "page_type",
    "page_select",
    "get_text",
    "page_navigate",
    "page_press_keys",
    "page_wait_for",
    "page_upload"
]

/// In ``nativeAgentToolNames`` order. Deliberately nine and not more: the verbs the
/// underlying bridge exposes are a superset, and each one added is a permanent public
/// surface.
public func getNativeAgentTools() -> [ExecutorTool] {
    [
        ManageTabsExecutorTool(),
        PageClickExecutorTool(),
        PageTypeExecutorTool(),
        PageSelectExecutorTool(),
        GetTextExecutorTool(),
        PageNavigateExecutorTool(),
        PagePressKeysExecutorTool(),
        PageWaitForExecutorTool(),
        PageUploadExecutorTool()
    ]
}

// MARK: - Page outline tools

/// The two tools that read a page's line-numbered snapshot: `page_grep` finds lines, `page_read`
/// reads a range or a section. They exist for `AgentWebExtractionOptions.pageOutline`, which
/// shows a big page as an outline, and are advertised only where it is on: an outline that names
/// tools the model was not given is worse than the whole page.
///
/// KEPT OUT OF ``nativeAgentToolNames``. That list is the advertised roster, pinned at nine by
/// hosts and tests alike; with the option off nothing anywhere may change. A host that turns the
/// option on appends these, in this order, after the nine.
public let pageOutlineToolNames: [String] = ["page_grep", "page_read"]

/// ``getNativeAgentTools()``, plus the two snapshot tools when `includePageOutline` is true. A
/// session that looks tools up by name can register them unconditionally: an unadvertised tool
/// is only reached by a caller that names it.
public func getNativeAgentTools(includePageOutline: Bool) -> [ExecutorTool] {
    guard includePageOutline else { return getNativeAgentTools() }
    return getNativeAgentTools() + [PageGrepExecutorTool(), PageReadExecutorTool()]
}

/// Whether this package's MCP server shows a big page as an outline and serves page_grep and
/// page_read, the way a host sets `AgentWebExtractionOptions.pageOutline` from its own flags: on
/// unless `ALOHAJET_PAGE_OUTLINE` is 0, false, off or no (any case). Any other value, or none,
/// leaves it on. Read with `getenv` at call time.
public func pageOutlineEnabledInEnvironment() -> Bool {
    guard let raw = getenv("ALOHAJET_PAGE_OUTLINE") else { return true }
    switch String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "0", "false", "off", "no": return false
    default: return true
    }
}
