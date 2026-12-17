import Foundation

// MARK: - A dead tab's renderer process, ended before it is reopened (ALOHAJET_FRESH_RENDERER)
//
// A tab whose page hung its own main thread is reopened by the host's tab recovery in a new tab. When
// Chrome is at its renderer-process limit (a memory-constrained container), a new tab of the same site
// is put in the SAME renderer process -- hung from birth -- and closing the dead tab does not help while
// another tab keeps that process alive. Measured locally with `--renderer-process-limit=1`: the
// reopened tab never answered, before or after the dead tab was closed; after `Page.crash` on the dead
// tab and closing it, a new tab answered in 2 ms. With Chrome's default limit the new tab gets its own
// process anyway, and ending the dead one costs nothing.
//
// OFF BY DEFAULT. `ALOHAJET_FRESH_RENDERER=1` lets the host end the dead tab's renderer before reopening.

/// A tab whose renderer process can be ended.
public protocol RendererCrashing {
    /// Ends the tab's renderer process. Best-effort; returns once sent or after a short bound.
    func crashRenderer() async
}

public nonisolated enum FreshRenderer {

    public static let environmentKey = "ALOHAJET_FRESH_RENDERER"

    public static func isEnabled(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        guard let raw = environment[environmentKey]?.trimmingCharacters(in: .whitespaces).lowercased() else {
            return false
        }
        return ["1", "true", "yes", "on"].contains(raw)
    }
}
