import Foundation
import ToolABI

/// One read of one tab's page, split into numbered lines: what `page_grep` searches, what
/// `page_read` reads, and what the outline describes.
struct PageSnapshot {
    /// Counts up from 1 for each read of the same tab in the same session, so a result can say
    /// which view its line numbers belong to.
    let version: Int
    let url: String
    let title: String?
    /// The page markdown split on `"\n"`: line `n` is `lines[n - 1]`.
    let lines: [String]
    /// Characters / 4, the estimate the observation cap uses.
    let approxTokens: Int
    /// The page's fingerprint (``AgentBrowserBridge/snapshotFingerprint()``) taken right after the
    /// read, or nil when the tab could not give one. Compared before a search to tell whether the
    /// page moved since.
    let fingerprint: String?
    /// The options the page was serialized with, so a fresh snapshot of a page that moved reads
    /// it the same way.
    let serializeOptions: DomSerializeOptions
    let structure: PageStructure

    init(version: Int, url: String, title: String?, text: String, fingerprint: String?,
         serializeOptions: DomSerializeOptions) {
        self.version = version
        self.url = url
        self.title = title
        self.lines = text.components(separatedBy: "\n")
        self.approxTokens = text.count / 4
        self.fingerprint = fingerprint
        self.serializeOptions = serializeOptions
        self.structure = PageStructure(lines: lines, codeBlocks: serializeOptions.codeBlocks)
    }
}

/// The latest page snapshot of every tab a session has read, for `page_grep` and `page_read`.
///
/// KEYED BY SESSION AND TAB, like `SubmittedForms`: one process may host several sessions (the
/// MCP server, an app running several chats), and a session must never search another one's
/// page. The tab id is the one the tab carries AFTER the read -- a tab opened in this session is
/// addressed by a provisional id until the read attaches it, and a snapshot filed under that id
/// would never be found again.
///
/// BOUNDED, least recently used first out: a long session reads hundreds of pages and only the
/// latest view of each open tab is worth keeping. A close drops the tab's entry at once.
///
/// Main-actor isolated, like every tool that reads or writes it, so it needs no lock.
final class PageSnapshotStore {
    static let defaultCapacity = 64
    /// How many keys' version counters are remembered after their snapshot is gone: enough that
    /// a tab whose entry aged out does not restart at v1 while the model still holds a v3.
    static let versionMemory = 1_024

    let capacity: Int
    private var entries: [String: PageSnapshot] = [:]
    /// Keys, least recently used first.
    private var recency: [String] = []
    private var lastVersion: [String: Int] = [:]
    private var versionOrder: [String] = []

    init(capacity: Int = PageSnapshotStore.defaultCapacity) {
        // Below the counter memory, which is what lets `store` always find a counter to drop.
        self.capacity = min(max(1, capacity), Self.versionMemory / 2)
    }

    private func key(_ scope: String, _ tabId: String) -> String { scope + "\u{1F}" + tabId }

    /// Files a new snapshot for the tab, one version past the last, and returns it.
    @discardableResult
    func store(scope: String, tabId: String, url: String, title: String?, text: String,
               fingerprint: String?, serializeOptions: DomSerializeOptions) -> PageSnapshot {
        let full = key(scope, tabId)
        let version = (lastVersion[full] ?? 0) + 1
        if lastVersion[full] == nil {
            versionOrder.append(full)
            // A counter whose snapshot is still held goes to the back rather than out: it is the
            // one the model is reading. The store holds far fewer snapshots than this remembers,
            // so the loop always finds one to drop.
            while versionOrder.count > Self.versionMemory, let oldest = versionOrder.first {
                versionOrder.removeFirst()
                if entries[oldest] == nil {
                    lastVersion.removeValue(forKey: oldest)
                } else {
                    versionOrder.append(oldest)
                }
            }
        }
        lastVersion[full] = version
        let snapshot = PageSnapshot(
            version: version, url: url, title: title, text: text,
            fingerprint: fingerprint, serializeOptions: serializeOptions)
        entries[full] = snapshot
        touch(full)
        while recency.count > capacity, let oldest = recency.first {
            recency.removeFirst()
            entries.removeValue(forKey: oldest)
        }
        return snapshot
    }

    /// The tab's latest snapshot, which also makes it the most recently used.
    func snapshot(scope: String, tabId: String) -> PageSnapshot? {
        let full = key(scope, tabId)
        guard let snapshot = entries[full] else { return nil }
        touch(full)
        return snapshot
    }

    /// Forgets the tab: a closed tab's id is never reused, so neither its page nor its count
    /// is worth keeping.
    func evict(scope: String, tabId: String) {
        let full = key(scope, tabId)
        entries.removeValue(forKey: full)
        recency.removeAll { $0 == full }
        lastVersion.removeValue(forKey: full)
        versionOrder.removeAll { $0 == full }
    }

    var count: Int { entries.count }

    /// Test seam only: forget everything.
    func reset() {
        entries.removeAll()
        recency.removeAll()
        lastVersion.removeAll()
        versionOrder.removeAll()
    }

    private func touch(_ full: String) {
        recency.removeAll { $0 == full }
        recency.append(full)
    }
}

/// The process's store, shared by every session as `submittedForms` is; the session id in each
/// key keeps them apart.
let pageSnapshotStore = PageSnapshotStore()

// MARK: - Has the page moved since?

/// A tab that can say, cheaply and without a DOM walk, whether its page is still the one a
/// snapshot was taken of. Probed with `as?`, like the other tab seams: a tab with no way to tell
/// keeps its snapshot until the next read replaces it.
protocol PageFingerprintReading: AnyObject {
    func currentPageFingerprint(_ signal: AbortSignal?) async -> String?
}

extension CDPTabHandle: PageFingerprintReading {
    func currentPageFingerprint(_ signal: AbortSignal?) async -> String? {
        await AgentBrowserBridge(backend: CDPAgentBridgeBackend(tab: self, signal: signal ?? AbortSignal()))
            .snapshotFingerprint()
    }
}

extension AgentBrowserBridge {
    /// The elements this package paints into a page itself: the agent's pointer and its click
    /// ripple, and the id boxes a read draws.
    static let agentPaintIds = ["ai-mouse-marker", "ai-click-effect", "alohajet-highlight-container"]

    /// ``pageFingerprint()``, in the same `generation|count|href|ids:hash` form, with the agent's
    /// own paint left out of the element count.
    ///
    /// WHY NOT `pageFingerprint` ITSELF. A click draws the agent's pointer into the page and
    /// removes it about two seconds after the last action. A snapshot taken right after the click
    /// counts the pointer; the search a model makes a few seconds later does not find it -- and
    /// with the plain count every first search after a click would throw away a snapshot that
    /// still describes the page, re-read it, and tell the model its line numbers no longer apply.
    /// `pageFingerprint` keeps its own count: the click receipts compare it across the click.
    func snapshotFingerprint() async -> String? {
        let paint = Self.agentPaintIds.map { "\"\($0)\"" }.joined(separator: ", ")
        let script = """
        (function() {
          try {
            var generation = String(window.__alohaDocGeneration || "");
            var count = document.querySelectorAll("*").length;
            [\(paint)].forEach(function(id) {
              var painted = document.getElementById(id);
              if (painted) count -= 1 + painted.querySelectorAll("*").length;
            });
            var here = String(window.location && window.location.href || "");
            var ids = document.querySelectorAll("[aloha-id]");
            var hash = 0x811c9dc5;
            for (var i = 0; i < ids.length; i++) {
              var id = ids[i].getAttribute("aloha-id") || "";
              for (var j = 0; j < id.length; j++) {
                hash ^= id.charCodeAt(j);
                hash = Math.imul(hash, 0x01000193) >>> 0;
              }
              hash ^= 0x7c;
              hash = Math.imul(hash, 0x01000193) >>> 0;
            }
            return generation + "|" + count + "|" + here + "|" + ids.length + ":" + hash.toString(16);
          } catch (e) { return ""; }
        })()
        """
        let value: JSValue?
        do { value = try await backend.evaluateViaCdp(script) } catch { return nil }
        guard let text = value?.stringValue, !text.isEmpty else { return nil }
        return text
    }
}
