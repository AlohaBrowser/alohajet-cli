import Foundation

// MARK: - A page read with a budget (ALOHAJET_WALK_BUDGET)
//
// The walker read every element of the page in one synchronous evaluate, with no upper bound. dblp's
// CVPR 2022 proceedings page has 274,957 elements: the walk took 36 s in the page and its result was
// 245 MB of JSON; a 342,006-element page took 64 s and 291 MB. Past the 15 s read deadline that is an
// empty read every time, and the page answers nothing while it runs.
//
// With the switch on, the walker:
//   * on a VERY LARGE page (more than ``largeElements`` elements) leaves out every subtree that lies
//     more than ``screens`` screen heights above or below the visible area -- the read becomes a
//     window around what is on screen, as a person sees it, and scrolling moves the window;
//   * on ANY page stops walking once ``maxMilliseconds`` are spent, and leaves the rest out;
//   * puts ONE line in the read where a run of siblings was left out, saying how many, which way, and
//     what to do (scroll and read again). A page under the threshold that walks in time reads exactly
//     as before.
//
// OFF BY DEFAULT. `ALOHAJET_WALK_BUDGET=1` turns it on; off, the walker reads every element.

public nonisolated enum WalkBudget {

    public static let environmentKey = "ALOHAJET_WALK_BUDGET"

    public static func isEnabled(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        guard let raw = environment[environmentKey]?.trimmingCharacters(in: .whitespaces).lowercased() else {
            return false
        }
        return ["1", "true", "yes", "on"].contains(raw)
    }

    /// A page with more elements than this is read as a window around the visible area. The pages the
    /// agent usually reads have a few thousand (a large retail results page: 8,000-15,000).
    public static let largeElements = 25_000

    /// How far the window reaches above and below the visible area, in screen heights.
    public static let screens = 3

    /// The walk stops here on any page: under the 15 s read deadline with room for the result's
    /// transfer and a slower machine.
    public static let maxMilliseconds = 6_000

    /// The walker's `WALK_BUDGET` constant: the budget as a JS object literal, or `null` when off.
    static func scriptLiteral(enabled: Bool = isEnabled()) -> String {
        guard enabled else { return "null" }
        return "{ largeElements: \(largeElements), screens: \(screens), maxMs: \(maxMilliseconds) }"
    }
}
