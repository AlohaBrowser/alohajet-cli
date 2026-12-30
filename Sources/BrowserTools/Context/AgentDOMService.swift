import Foundation
import ToolABI

// MARK: - Browser tab abstraction

/// A rectangle on the page, in viewport coordinates.
public nonisolated struct ElementBounds: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var top: Double
    public var right: Double
    public var bottom: Double
    public var left: Double

    public init(x: Double, y: Double, width: Double, height: Double, top: Double, right: Double, bottom: Double, left: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.top = top
        self.right = right
        self.bottom = bottom
        self.left = left
    }

    /// `nil` unless all eight numeric fields are present.
    public init?(json: JSValue) {
        guard let x = json.number("x"), let y = json.number("y"),
              let width = json.number("width"), let height = json.number("height"),
              let top = json.number("top"), let right = json.number("right"),
              let bottom = json.number("bottom"), let left = json.number("left") else {
            return nil
        }
        self.init(x: x, y: y, width: width, height: height, top: top, right: right, bottom: bottom, left: left)
    }
}

/// A CDP-style debugger the service drives to dispatch synthetic input and DOM
/// commands. Implemented by the native shell.
public protocol TabDebugger: Sendable {
    nonisolated func simulateMouseClick(_ x: Int, _ y: Int, _ button: String, _ count: Int, _ signal: AbortSignal?) async throws
    /// Sends a raw CDP command in `domain.method` form with JSON `params`.
    @discardableResult
    nonisolated func sendCommand(_ domain: String, _ method: String, _ params: JSValue) async throws -> JSValue
}

/// The renderable layer backing a tab. Implemented by the native shell.
public protocol TabLayer: Sendable {
    nonisolated func executeJavaScript(_ script: String) async throws -> JSValue
    nonisolated func isDestroyed() -> Bool
}

/// The current agent cursor position, when known.
public nonisolated struct AgentMousePosition: Equatable, Sendable {
    public var x: Double?
    public var y: Double?
    public init(x: Double?, y: Double?) {
        self.x = x
        self.y = y
    }
}

public nonisolated struct ViewportCaptureMetadata: Sendable {
    public var base64: String
    public var imageWidth: Int
    public var imageHeight: Int
    public init(base64: String, imageWidth: Int, imageHeight: Int) {
        self.base64 = base64
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
    }
}

/// The browser tab the service operates on. Implemented by the native shell;
/// this boundary keeps all DOM/interaction logic platform-independent.
public protocol BrowserTab: AnyObject, Sendable {
    nonisolated var id: String { get }
    nonisolated var layer: TabLayer { get }
    nonisolated func getLayer() -> TabLayer
    nonisolated func getAgentMousePosition() -> AgentMousePosition?
    nonisolated func waitForNextAnimationFrames(_ count: Int) async throws
    nonisolated func getViewportBase64() async throws -> String?
    nonisolated func getViewportBase64WithMetadata(_ format: String?, _ scale: Double) async throws -> ViewportCaptureMetadata?
}

/// Animates the agent cursor toward `bounds` and performs a click flourish.
/// Supplied by the native shell.
public protocol AgentCursorAnimator: Sendable {
    nonisolated func animateAgentCursorClick(_ tab: BrowserTab, _ bounds: ElementBounds, _ label: String, scaleOnClick: Bool, cursorLabelKind: String?) async
}

/// Factory for a tab's debugger. Supplied by the native shell.
public protocol TabDebuggerFactory: Sendable {
    nonisolated func makeDebugger(_ tab: BrowserTab) -> TabDebugger
}

/// Builds the page-side DOM-extraction script. Supplied by the native shell.
public protocol DomTreeScriptProvider: Sendable {
    nonisolated func buildDomTreeScript(highlight: Bool, focusInteractive: Bool) -> String
    /// The same script, reading each `<pre>` as one code block when `codeBlocks` is set
    /// (``buildAgentDomTreeScript(highlight:focusInteractive:codeBlocks:)``).
    nonisolated func buildDomTreeScript(highlight: Bool, focusInteractive: Bool, codeBlocks: Bool) -> String
}

public extension DomTreeScriptProvider {
    /// A provider that knows nothing of code blocks walks a `<pre>` node by node, which the
    /// serializer reads as it did before blocks.
    nonisolated func buildDomTreeScript(highlight: Bool, focusInteractive: Bool, codeBlocks: Bool) -> String {
        buildDomTreeScript(highlight: highlight, focusInteractive: focusInteractive)
    }
}

// MARK: - Options & result types

public nonisolated struct ClickElementOptions: Sendable {
    public var doubleClick: Bool?
    public var rightClick: Bool?
    public var tripleClick: Bool?
    public var signal: AbortSignal?
    public var cursorLabelKind: String?

    public init(doubleClick: Bool? = nil, rightClick: Bool? = nil, tripleClick: Bool? = nil, signal: AbortSignal? = nil, cursorLabelKind: String? = nil) {
        self.doubleClick = doubleClick
        self.rightClick = rightClick
        self.tripleClick = tripleClick
        self.signal = signal
        self.cursorLabelKind = cursorLabelKind
    }
}

public nonisolated struct ClickResult: Sendable {
    public var isOnTop: Bool
    public var message: String
    public var element: DomNode?
    public init(isOnTop: Bool, message: String, element: DomNode?) {
        self.isOnTop = isOnTop
        self.message = message
        self.element = element
    }
}

/// The result of an absolute-coordinate click.
public nonisolated struct ClickAtResult: Equatable, Sendable {
    public var success: Bool
    public var message: String
    public init(success: Bool, message: String) {
        self.success = success
        self.message = message
    }
}

public nonisolated struct ClickablePoint: Sendable {
    public var isClickable: Bool
    public var x: Double?
    public var y: Double?
    public var location: String?
    public var coveringElement: String?
    public init(isClickable: Bool, x: Double? = nil, y: Double? = nil, location: String? = nil, coveringElement: String? = nil) {
        self.isClickable = isClickable
        self.x = x
        self.y = y
        self.location = location
        self.coveringElement = coveringElement
    }
}

public nonisolated struct FocusResult: Equatable, Sendable {
    public var success: Bool
    public var message: String
    public init(success: Bool, message: String) {
        self.success = success
        self.message = message
    }
}

public nonisolated struct ScrollToElementOptions: Sendable {
    public var returnBounds: Bool
    public var force: Bool
    public var signal: AbortSignal?
    public init(returnBounds: Bool = false, force: Bool = false, signal: AbortSignal? = nil) {
        self.returnBounds = returnBounds
        self.force = force
        self.signal = signal
    }
}

public nonisolated struct ScrollToElementResult: Sendable {
    public var message: String
    public var scrollDistance: Double
    public var bounds: ElementBounds?
    public init(message: String, scrollDistance: Double, bounds: ElementBounds? = nil) {
        self.message = message
        self.scrollDistance = scrollDistance
        self.bounds = bounds
    }
}

public nonisolated struct KeyStroke: Sendable {
    public var key: String
    public var modifiers: [String]
    public init(key: String, modifiers: [String] = []) {
        self.key = key
        self.modifiers = modifiers
    }
}

/// The result of a file-upload action.
public nonisolated struct UploadResult: Equatable, Sendable {
    public var success: Bool
    public var error: String?
    public var attachedTo: String?
    public init(success: Bool, error: String? = nil, attachedTo: String? = nil) {
        self.success = success
        self.error = error
        self.attachedTo = attachedTo
    }
}

public nonisolated struct InteractMarkdownDiagnostics: Sendable {
    public var domElementCount: Int
    public var markdownLength: Int
    public var tokenCount: Int
    public var totalTimeMs: Double
    public var domExtractionTimeMs: Double
    public var serializationTimeMs: Double
    public var screenshotTimeMs: Double
    public var domError: String?
    public var serializeError: String?
    public var screenshotError: String?
}

public nonisolated struct InteractMarkdownResult: Sendable {
    public var markdown: String
    public var screenshot: String?
    public var diagnostics: InteractMarkdownDiagnostics
    /// The page after the legend and whitespace pass, BEFORE the observation cap and without the
    /// form-field trailer. See ``ToolABI/InteractMarkdownResult/snapshotMarkdown``.
    public var snapshotMarkdown: String = ""
    /// The form-field trailer appended to `markdown`, alone; empty when there is none.
    public var formFieldTrailer: String = ""
}

private extension ClickElementOptions {
    var mouseButton: String { rightClick == true ? "right" : "left" }
    /// A triple click outranks a double one, as the flags are not mutually exclusive.
    var clickCount: Int { tripleClick == true ? 3 : (doubleClick == true ? 2 : 1) }
}

// MARK: - AgentDOMService

/// Drives DOM inspection and synthetic interaction on a single browser tab.
///
/// The service caches an extracted DOM tree, resolves elements by id (with a
/// short-prefix fallback), computes clickable points, performs click/focus/
/// upload/keystroke actions with CDP and DOM fallbacks, and renders the tab to
/// markdown. Cancellation flows through an ``AbortSignal`` honored at every
/// suspension point.
public final class AgentDOMService {
    /// How long the read id-box overlay is held on screen after a snapshot is
    /// serialized, so a read is visible rather than an imperceptible flash.
    static let readHighlightLingerNanos: UInt64 = 900_000_000

    public let tab: BrowserTab
    private let debuggerInstance: TabDebugger
    private let cursorAnimator: AgentCursorAnimator
    private let domScriptProvider: DomTreeScriptProvider
    /// Where ``uploadFilesById`` reads bytes from when the caller passes none of its own.
    /// A host that composes this service against its own filesystem wires it once here
    /// instead of threading it through every call site.
    private let uploadContext: UploadStaging?

    public private(set) var dom: [DomNode] = []
    /// The raw JSON form of the most recent DOM, used for bounds fallbacks.
    private var domRaw: [JSValue] = []

    // MARK: Sealed regions
    //
    // The walker runs as injected page JavaScript and so inherits page JavaScript's
    // limits exactly: a cross-origin frame's document reads back null, and a closed
    // shadow root reads back null, both silently. Whole subtrees therefore vanish from
    // the element list, indistinguishable from empty space. Only the browser protocol
    // can see past either boundary, and only the agent runtime speaks it — hence this
    // one injected folding seam rather than more code in here.

    /// Given the nodes the walker produced, returns the list with regions the walker
    /// was forbidden to read folded in — marked in place where the walker at least saw
    /// the frame, appended where it could not know one existed.
    public var sealedRegionProvider: (([DomNode]) async -> [DomNode])?

    private let isDevEnvironment: Bool

    public init(
        tab: BrowserTab,
        debuggerFactory: TabDebuggerFactory,
        cursorAnimator: AgentCursorAnimator,
        domScriptProvider: DomTreeScriptProvider,
        uploadContext: UploadStaging? = nil,
        isDevEnvironment: Bool = false
    ) {
        self.tab = tab
        self.debuggerInstance = debuggerFactory.makeDebugger(tab)
        self.cursorAnimator = cursorAnimator
        self.domScriptProvider = domScriptProvider
        self.uploadContext = uploadContext
        self.isDevEnvironment = isDevEnvironment
    }

    // MARK: Abort helpers

    public func throwIfAborted(_ signal: AbortSignal?) throws {
        if signal?.aborted == true { throw AbortSignalError("Operation aborted") }
    }

    public func isAbortError(_ error: Error) -> Bool {
        error is AbortSignalError || (error as? NamedError)?.name == "AbortError"
    }

    /// Waits `ms` milliseconds, resolving early (by throwing) if `signal` aborts.
    public func abortableDelay(_ ms: Int, _ signal: AbortSignal?) async throws {
        try throwIfAborted(signal)
        guard let signal else {
            try await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
            return
        }
        try await raceAbort(signal) {
            try await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
        }
    }

    /// Runs `operation`, racing it against an abort. Throws if `signal` is
    /// already aborted, or once it aborts before `operation` completes.
    public func raceAbort<T: Sendable>(_ signal: AbortSignal?, _ operation: @Sendable @escaping () async throws -> T) async throws -> T {
        try throwIfAborted(signal)
        guard let signal else { return try await operation() }
        let waiter = AbortWaiter<T>(signal: signal)
        return try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask { try await waiter.wait() }
            defer {
                waiter.cancel()
                group.cancelAll()
            }
            guard let result = try await group.next() else {
                throw AbortSignalError("Operation aborted")
            }
            return result
        }
    }

    private func executeJavaScript(_ script: String, _ signal: AbortSignal?) async throws -> JSValue {
        let layer = tab.layer
        return try await raceAbort(signal) { try await layer.executeJavaScript(script) }
    }

    public func getDebugger() -> TabDebugger { debuggerInstance }

    // MARK: Script builders

    public func buildFindElementGlobalScript(_ selectorExpression: String) -> String {
        """

              const selector = \(selectorExpression);

              function findInShadow(root, selector) {
                const el = root.querySelector(selector);
                if (el) return el;
                for (const child of root.querySelectorAll('*')) {
                  if (child.shadowRoot) {
                    const found = findInShadow(child.shadowRoot, selector);
                    if (found) return found;
                  }
                }
                return null;
              }

              function findElementGlobal(selector, root = document, parentIframe = null) {
                const el = findInShadow(root, selector);
                if (el) return { element: el, parentIframe };

                const iframes = root.querySelectorAll('iframe');
                for (const frame of iframes) {
                  try {
                    if (frame.contentDocument) {
                      const found = findElementGlobal(selector, frame.contentDocument, frame);
                      if (found.element) return found;
                    }
                  } catch (_) {
                  }
                }

                return { element: null, parentIframe: null };
              }
        """
    }

    // MARK: DOM extraction

    /// Caches both the typed and raw forms. Nothing is written to disk: an earlier build
    /// dumped the raw DOM to `dom.json`, which put page content somewhere nobody asked for it.
    ///
    /// `codeBlocks` reads each `<pre>` as one code block (`DomContent.preformatted`), for a read
    /// this package's serializer prints. Off unless asked: a host whose own pass over the nodes
    /// (``sealedRegionProvider``) or serializer does not carry `preformatted` would lose every
    /// `<pre>`'s text.
    @discardableResult
    public func getDOM(highlight: Bool = true, focusInteractive: Bool = false, codeBlocks: Bool = false,
                       signal: AbortSignal? = nil) async throws -> [DomNode] {
        try throwIfAborted(signal)
        let script = domScriptProvider.buildDomTreeScript(
            highlight: highlight, focusInteractive: focusInteractive, codeBlocks: codeBlocks)
        let layer = tab.layer
        let result = try await raceAbort(signal) { try await layer.executeJavaScript(script) }
        try throwIfAborted(signal)
        domRaw = result.arrayValue ?? []
        dom = domRaw.compactMap { parseDomNode($0) }
        // Fold in the regions page JavaScript was forbidden to read, so an unreadable
        // part of the page is LEGIBLE rather than absent. `domRaw` is deliberately left
        // alone: it exists only as a bounds fallback keyed by id, and a sealed region
        // has no raw entry to fall back to by construction.
        if let sealedRegionProvider {
            try throwIfAborted(signal)
            dom = await sealedRegionProvider(dom)
        }
        return dom
    }

    /// Returns the cached DOM, extracting it (without highlighting) when empty.
    public func ensureDomCache(_ signal: AbortSignal?) async throws -> [DomNode] {
        if !dom.isEmpty { return dom }
        return try await getDOM(highlight: false, focusInteractive: false, signal: signal)
    }

    // MARK: Bounds

    /// Scrolls the element with `alohaId` into view (when offscreen), optionally
    /// adds a debug glow, and returns its bounds.
    public func evalFindElementBounds(alohaId: String?, addDebugGlow: Bool = true, signal: AbortSignal?) async throws -> ElementBounds? {
        let elementExpression = alohaId
            .flatMap { $0.isEmpty ? nil : $0 }
            .map { "document.querySelector('[aloha-id=\"\($0)\"]')" } ?? "null"
        let glowBlock = addDebugGlow ? """

              try {
                el.style.outline = '2px solid rgba(255,0,255,0.8)';
                el.style.outlineOffset = '2px';
                setTimeout(() => { try { el.style.outline = ''; el.style.outlineOffset=''; } catch{} }, 1200);
              } catch {}

        """ : ""
        let script = """
        (() => {
              function boundsFor(el) {
                if (!el) return null;
                const r = el.getBoundingClientRect();
                return { x: r.x, y: r.y, width: r.width, height: r.height, top: r.top, right: r.right, bottom: r.bottom, left: r.left };
              }
              const el = \(elementExpression);
              if (!el) return null;
              try {
                const r = el.getBoundingClientRect();
                const vh = window.innerHeight || document.documentElement.clientHeight || 0;
                const vw = window.innerWidth || document.documentElement.clientWidth || 0;
                const isInViewport = r.top >= 0 && r.left >= 0 && r.bottom <= vh && r.right <= vw && r.height > 0 && r.width > 0;
                if (!isInViewport) {
                  el.scrollIntoView({ behavior: 'smooth', block: 'center' });
                }
              } catch {}
              \(glowBlock)
              return boundsFor(el);
            })()
        """
        let layer = tab.layer
        let result = try await raceAbort(signal) { try await layer.executeJavaScript(script) }
        if case .object = result { return ElementBounds(json: result) }
        return nil
    }

    public func scrollIntoViewAndGetBounds(_ id: String, _ signal: AbortSignal?) async throws -> ElementBounds? {
        guard let node = try await findElementById(id, signal) else { return nil }
        let alohaId = node.element.attributes["aloha-id"]
        return try await evalFindElementBounds(alohaId: alohaId, signal: signal)
    }

    public func getCurrentElementBounds(_ id: String, _ signal: AbortSignal?) async throws -> ElementBounds? {
        try await scrollIntoViewAndGetBounds(id, signal)
    }

    // MARK: Clicking

    /// Clicks the element with `id`, animating the cursor and choosing between a
    /// CDP coordinate click and a shadow-aware DOM click depending on
    /// clickability and editor heuristics.
    public func clickElement(_ id: String, _ label: String?, _ options: ClickElementOptions = ClickElementOptions()) async throws -> ClickResult {
        let prefix = "[ClickElement]"
        let signal = options.signal
        try throwIfAborted(signal)
        guard let node = try await findElementById(id, signal) else {
            return ClickResult(isOnTop: false, message: "Element \(id) not found", element: nil)
        }
        let scroll = try await scrollToElement(id, label ?? "Agent", ScrollToElementOptions(returnBounds: true, signal: signal))
        try throwIfAborted(signal)
        guard let bounds = scroll.bounds else {
            return ClickResult(isOnTop: false, message: "Element \(id) not found", element: node)
        }
        let point = try await findClickablePoint(id, signal)
        try throwIfAborted(signal)
        rootLogger.info("\(prefix) findClickablePoint: isClickable=\(point.isClickable), location=\(point.location ?? "nil"), coords=(\(point.x.map { String($0) } ?? "nil"), \(point.y.map { String($0) } ?? "nil")), coveringElement=\(point.coveringElement ?? "none")")

        let escapedId = id.replacingOccurrences(of: "\"", with: "\\\"")
        let domClickScript = """

                (() => {
                  const selector = '[aloha-id="\(escapedId)"]';

                  function findInShadow(root, selector) {
                    const direct = root.querySelector(selector);
                    if (direct) return { element: direct, rootType: 'document' };
                    for (const child of root.querySelectorAll('*')) {
                      if (child.shadowRoot) {
                        const found = findInShadow(child.shadowRoot, selector);
                        if (found.element) return { element: found.element, rootType: 'shadow' };
                      }
                    }
                    return { element: null, rootType: 'none' };
                  }

                  const found = findInShadow(document, selector);
                  if (!found.element) {
                    return { clicked: false, found: false, rootType: 'none' };
                  }

                  found.element.click();
                  if (found.element.getAttribute('contenteditable') === 'true' || found.element.isContentEditable) {
                    found.element.focus();
                  }
                  return { clicked: true, found: true, rootType: found.rootType };
                })()

        """

        func performDomClick() async throws -> JSValue {
            try await executeJavaScript(domClickScript, signal)
        }

        if !point.isClickable {
            rootLogger.info("\(prefix) PATH: dom_fallback_fully_covered → element covered by \"\(point.coveringElement ?? "unknown")\", trying DOM click (shadow-aware) first")
            await cursorAnimator.animateAgentCursorClick(tab, bounds, label ?? "", scaleOnClick: true, cursorLabelKind: options.cursorLabelKind)
            try await abortableDelay(50, signal)
            let domResult = try await performDomClick()
            try throwIfAborted(signal)
            let clicked = domResult.bool("clicked") ?? false
            rootLogger.info("\(prefix) dom fallback result: clicked=\(clicked), found=\(domResult.bool("found") ?? false), rootType=\(domResult.string("rootType") ?? "")")
            if !clicked {
                return try await cdpFallbackClick(prefix, id, bounds, node, options, signal, pathTag: "dom_fallback_missing_target")
            }
            return ClickResult(isOnTop: true, message: "Clicked element \(id) (DOM fallback via \(domResult.string("rootType") ?? "") root)", element: node)
        }

        let isContentEditable = node.element.attributes["contenteditable"] == "true"
        if isContentEditable {
            let devLabel = isDevEnvironment ? "\(label ?? "") (fallback - this text is only in dev)" : (label ?? "")
            await cursorAnimator.animateAgentCursorClick(tab, bounds, devLabel, scaleOnClick: true, cursorLabelKind: options.cursorLabelKind)
            try await abortableDelay(50, signal)
            let domResult = try await performDomClick()
            try throwIfAborted(signal)
            if !(domResult.bool("clicked") ?? false) {
                return try await cdpFallbackClick(prefix, id, bounds, node, options, signal, pathTag: "recommended_dom_fallback_missing_target")
            }
            return ClickResult(isOnTop: true, message: "Clicked element \(id)", element: node)
        }

        let clickX = Int(point.x!.rounded())
        let clickY = Int(point.y!.rounded())
        await cursorAnimator.animateAgentCursorClick(tab, bounds, label ?? "", scaleOnClick: true, cursorLabelKind: options.cursorLabelKind)
        try await abortableDelay(50, signal)
        do {
            try await debuggerInstance.simulateMouseClick(clickX, clickY, options.mouseButton, options.clickCount, signal)
            try throwIfAborted(signal)
            if node.element.attributes["contenteditable"] == "true" {
                let focusScript = """

                      (() => {
                        const el = document.querySelector('[aloha-id="\(escapedId)"]');
                        if (el && (el.getAttribute('contenteditable') === 'true' || el.isContentEditable)) {
                          const isFocused = document.activeElement === el || el.contains(document.activeElement);
                          if (!isFocused) {
                            el.focus();
                          }
                        }
                      })()

                """
                _ = try await executeJavaScript(focusScript, signal)
            }
            return ClickResult(isOnTop: true, message: "Clicked element \(id)", element: node)
        } catch {
            if isAbortError(error) { throw error }
            rootLogger.info("\(prefix) PATH: xy_debugger_click_failed → id=\"\(id)\", error=\(describeError(error))")
            return ClickResult(isOnTop: false, message: "Failed to click element \(id)", element: node)
        }
    }

    private func cdpFallbackClick(
        _ prefix: String,
        _ id: String,
        _ bounds: ElementBounds,
        _ node: DomNode,
        _ options: ClickElementOptions,
        _ signal: AbortSignal?,
        pathTag: String
    ) async throws -> ClickResult {
        let x = Int((bounds.left + bounds.width / 2).rounded())
        let y = Int((bounds.top + bounds.height / 2).rounded())
        rootLogger.info("\(prefix) PATH: \(pathTag) → trying CDP fallback at (\(x), \(y))")
        do {
            try await debuggerInstance.simulateMouseClick(x, y, options.mouseButton, options.clickCount, signal)
            return ClickResult(isOnTop: true, message: "Clicked element \(id) (CDP fallback at \(x),\(y) after DOM fallback target missing)", element: node)
        } catch {
            if isAbortError(error) { throw error }
            return ClickResult(isOnTop: false, message: "Failed to click element \(id): DOM fallback could not find element and CDP fallback failed", element: node)
        }
    }

    /// Clicks at absolute viewport coordinates, animating the cursor first. An
    /// abort propagates; any other failure is captured in the result.
    public func clickAtAbsolute(_ x: Double, _ y: Double, _ label: String, _ options: ClickElementOptions = ClickElementOptions()) async throws -> ClickAtResult {
        let signal = options.signal
        do {
            try throwIfAborted(signal)
            let bounds = ElementBounds(
                x: Double(max(0, Int((x - 1).rounded()))),
                y: Double(max(0, Int((y - 1).rounded()))),
                width: 2,
                height: 2,
                top: Double(max(0, Int((y - 1).rounded()))),
                right: Double(max(0, Int((x + 1).rounded()))),
                bottom: Double(max(0, Int((y + 1).rounded()))),
                left: Double(max(0, Int((x - 1).rounded())))
            )
            await cursorAnimator.animateAgentCursorClick(tab, bounds, label, scaleOnClick: true, cursorLabelKind: options.cursorLabelKind)
            try await abortableDelay(50, signal)
            try await debuggerInstance.simulateMouseClick(
                Int(x.rounded()), Int(y.rounded()), options.mouseButton, options.clickCount, signal)
            return ClickAtResult(success: true, message: "Clicked at absolute coordinates")
        } catch {
            if isAbortError(error) { throw error }
            return ClickAtResult(success: false, message: "Failed to click at absolute coordinates: \(describeError(error))")
        }
    }

    /// Clicks at the agent's current cursor position, failing when none is set.
    public func clickAtCurrentCursorPosition(_ label: String, _ options: ClickElementOptions = ClickElementOptions()) async throws -> ClickAtResult {
        guard let position = tab.getAgentMousePosition(), let x = position.x, let y = position.y else {
            return ClickAtResult(success: false, message: "No cursor position available. The agent must hover over an element first before clicking at the cursor position.")
        }
        return try await clickAtAbsolute(x, y, label, options)
    }

    // MARK: Select

    /// Selects (or toggles, for multi-selects) the option at `index` on the
    /// select element with `id`.
    public func selectOption(_ id: String, _ index: Int, _ signal: AbortSignal?) async throws -> Bool {
        do {
            try throwIfAborted(signal)
            let selectBounds = try await scrollIntoViewAndGetBounds(id, signal)
            await animateCursorToBounds(selectBounds, "Select")
            try throwIfAborted(signal)
            guard let node = try await findElementById(id, signal) else {
                throw SimpleError("Could not find element with id: \(id)")
            }
            guard let optionData = node.content.optionData, !optionData.options.isEmpty else {
                throw SimpleError("Element is not a select element or has no options")
            }
            if index < 0 || index >= optionData.options.count {
                throw SimpleError("Option index \(index) is out of range (0-\(optionData.options.count - 1))")
            }
            guard let alohaId = node.element.attributes["aloha-id"] else {
                throw SimpleError("Element missing internal id to select in the page")
            }
            let alohaIdJson = JSValue.string(alohaId).stringify()
            let isMulti = optionData.multiple ? "true" : "false"
            let finder = buildFindElementGlobalScript("'[aloha-id=\"' + \(alohaIdJson).replace(/\"/g, '\\\"') + '\"]'")
            let script = """

                    (function() {
                      try {
                        \(finder)

                        const { element: selectElement } = findElementGlobal(selector, document);
                        if (!selectElement) return { success: false, error: 'Select element not found' };
                        const idx = \(index);
                        const isMulti = \(isMulti);
                        const options = selectElement && selectElement.options ? Array.from(selectElement.options) : [];
                        const opt = options[idx];
                        if (!opt) return { success: false, error: 'Option not found at index' };
                        if (isMulti) {
                          opt.selected = !opt.selected;
                        } else {
                          selectElement.value = opt.value;
                        }
                        const view = selectElement.ownerDocument && selectElement.ownerDocument.defaultView
                          ? selectElement.ownerDocument.defaultView
                          : window;
                        selectElement.dispatchEvent(new view.Event('input', { bubbles: true }));
                        selectElement.dispatchEvent(new view.Event('change', { bubbles: true }));
                        return { success: true };
                      } catch (e) {
                        return { success: false, error: String(e && e.message ? e.message : e) };
                      }
                    })();

            """
            let layer = tab.getLayer()
            let result = try await raceAbort(signal) { try await layer.executeJavaScript(script) }
            if result.bool("success") == true { return true }
            throw SimpleError(result.string("error") ?? "Selection failed")
        } catch {
            if isAbortError(error) { throw error }
            return false
        }
    }

    // MARK: Focus

    /// Focuses the element with `id`, falling back to pointer activation for
    /// rich-text editors when programmatic focus fails.
    public func focusElement(_ id: String, _ signal: AbortSignal?) async throws -> FocusResult {
        do {
            try throwIfAborted(signal)
            _ = try await scrollIntoViewAndGetBounds(id, signal)
            try throwIfAborted(signal)
            guard let node = try await findElementById(id, signal) else {
                return FocusResult(success: false, message: "Element \(id) not found")
            }
            guard let alohaId = node.element.attributes["aloha-id"] else {
                return FocusResult(success: false, message: "Element \(id) is missing aloha-id")
            }
            let alohaIdJson = JSValue.string(alohaId).stringify()
            let finder = buildFindElementGlobalScript("'[aloha-id=\"' + \(alohaIdJson).replace(/\"/g, '\\\"') + '\"]'")
            let script = """

                    (function() {
                      \(finder)

                      const { element: el } = findElementGlobal(selector, document);
                      if (!el) return { success: false, error: 'Element not found with aloha-id' };
                      el.scrollIntoView({ block: 'center', behavior: 'instant' });
                      const hadTabIndex = el.hasAttribute('tabindex');
                      const oldTabIndex = el.getAttribute('tabindex');
                      function isFocused() {
                        return document.activeElement === el || el.contains(document.activeElement);
                      }
                      el.focus();
                      if (!isFocused()) {
                        el.setAttribute('tabindex', '-1');
                        el.focus();
                      }
                      const focused = isFocused();
                      if (!hadTabIndex) el.removeAttribute('tabindex');
                      else el.setAttribute('tabindex', oldTabIndex);
                      if (!focused) return { success: false, error: 'Failed to focus element' };
                      return { success: true };
                    })();

            """
            let layer = tab.getLayer()
            let result = try await raceAbort(signal) { try await layer.executeJavaScript(script) }
            if result.bool("success") == true {
                return FocusResult(success: true, message: "Focused element \(id)")
            }
            if shouldUsePointerActivationForFocus(node) {
                let activation = try await activateElementWithPointer(id, node, signal)
                if activation.success {
                    return FocusResult(success: true, message: "Focused element \(id) with pointer activation")
                }
                let primary = result.string("error") ?? "Failed to focus element \(id)"
                return FocusResult(success: false, message: "\(primary); \(activation.message)")
            }
            return FocusResult(success: false, message: result.string("error") ?? "Failed to focus element \(id)")
        } catch {
            if isAbortError(error) { throw error }
            return FocusResult(success: false, message: "Failed to focus element \(id): \(describeError(error))")
        }
    }

    /// Whether an element should be focused via a pointer click rather than
    /// `.focus()` (rich-text editors and contenteditable surfaces).
    public func shouldUsePointerActivationForFocus(_ node: DomNode) -> Bool {
        let attributes = node.element.attributes
        let className = (attributes["class"] ?? "").lowercased()
        let role = (attributes["role"] ?? "").lowercased()
        let contentEditable = (attributes["contenteditable"] ?? "").lowercased()
        let ariaMultiline = (attributes["aria-multiline"] ?? "").lowercased()
        if contentEditable == "true"
            || attributes["data-slate-editor"] == "true"
            || (role == "textbox" && ariaMultiline == "true") {
            return true
        }
        return className.contains("ql-editor")
            || className.contains("prosemirror")
            || className.contains("cm-editor")
            || className.contains("codemirror")
    }

    /// Activates an element by computing a click point and dispatching a CDP
    /// click, falling back to the element's bounds center when no clickable
    /// point exists.
    public func activateElementWithPointer(_ id: String, _ node: DomNode, _ signal: AbortSignal?) async throws -> FocusResult {
        try throwIfAborted(signal)
        let point = try await findClickablePoint(id, signal)
        try throwIfAborted(signal)
        var bounds = try await getCurrentElementBounds(id, signal)
        let x: Double
        let y: Double
        if point.isClickable, let pointX = point.x, let pointY = point.y {
            x = pointX
            y = pointY
        } else {
            bounds = bounds ?? positioningBounds(for: id)
            guard let resolved = bounds else {
                return FocusResult(success: false, message: "Pointer activation failed: element has no bounds")
            }
            x = resolved.left + resolved.width / 2
            y = resolved.top + resolved.height / 2
        }
        let animateBounds = bounds ?? boundsAroundPoint(x, y)
        await cursorAnimator.animateAgentCursorClick(tab, animateBounds, "Focus", scaleOnClick: true, cursorLabelKind: nil)
        try await abortableDelay(50, signal)
        do {
            try await debuggerInstance.simulateMouseClick(Int(x.rounded()), Int(y.rounded()), "left", 1, signal)
            try await abortableDelay(80, signal)
            return FocusResult(success: true, message: "Pointer activation succeeded")
        } catch {
            if isAbortError(error) { throw error }
            return FocusResult(success: false, message: "Pointer activation failed: \(describeError(error))")
        }
    }

    public func boundsAroundPoint(_ x: Double, _ y: Double) -> ElementBounds {
        let left = Double(max(0, Int((x - 1).rounded())))
        let top = Double(max(0, Int((y - 1).rounded())))
        return ElementBounds(
            x: left,
            y: top,
            width: 2,
            height: 2,
            top: top,
            right: Double(Int((x + 1).rounded())),
            bottom: Double(Int((y + 1).rounded())),
            left: left
        )
    }

    private func positioningBounds(for id: String) -> ElementBounds? {
        for raw in domRaw where raw.string("id") == id {
            if let positioning = raw["positioning"], let boundsValue = positioning["bounds"] {
                return ElementBounds(json: boundsValue)
            }
        }
        return nil
    }

    // MARK: Scroll

    /// Scrolls the element with `id` into view, returning its bounds adjusted
    /// for any enclosing iframe offset when requested.
    public func scrollToElement(_ id: String, _ label: String?, _ options: ScrollToElementOptions = ScrollToElementOptions()) async throws -> ScrollToElementResult {
        do {
            try throwIfAborted(options.signal)
            let nodes = try await ensureDomCache(options.signal)
            try throwIfAborted(options.signal)
            let alohaId = nodes.first { $0.id == id }?.element.attributes["aloha-id"]
            guard let alohaId else {
                return ScrollToElementResult(message: "Element not found with this ID, make sure you found a real ID.", scrollDistance: 0)
            }
            let escapedAlohaId = alohaId.replacingOccurrences(of: "\"", with: "\\\"")
            let finder = buildFindElementGlobalScript("'[aloha-id=\"\(escapedAlohaId)\"]'")
            let includeBounds = options.returnBounds ? "true" : "false"
            let forceFlag = options.force ? "true" : "false"
            let script = """

                  (async function() {
                    try {
                      \(finder)
                      const includeBounds = \(includeBounds);

                      const { element, parentIframe } = findElementGlobal(selector, document);
                      if (!element) {
                        return { success: false, error: 'Element not found with aloha-id' };
                      }

                      const rect = element.getBoundingClientRect();

                      const iframeOffset = { x: 0, y: 0 };
                      if (parentIframe) {
                        const iframeRect = parentIframe.getBoundingClientRect();
                        iframeOffset.x = iframeRect.left;
                        iframeOffset.y = iframeRect.top;
                      }

                      const adjustedRect = {
                        x: rect.x + iframeOffset.x,
                        y: rect.y + iframeOffset.y,
                        width: rect.width,
                        height: rect.height,
                        top: rect.top + iframeOffset.y,
                        right: rect.right + iframeOffset.x,
                        bottom: rect.bottom + iframeOffset.y,
                        left: rect.left + iframeOffset.x
                      };

                      const vh = window.innerHeight || document.documentElement.clientHeight || 0;
                      const vw = window.innerWidth || document.documentElement.clientWidth || 0;
                      const isInViewport = adjustedRect.top >= 0 && adjustedRect.left >= 0 && adjustedRect.bottom <= vh && adjustedRect.right <= vw && adjustedRect.height > 0 && adjustedRect.width > 0;

                      if (isInViewport && !\(forceFlag)) {
                        const bounds = adjustedRect;
                        return { success: true, scrollDistance: 0, bounds };
                      }

                      const initialScrollY = window.scrollY || window.pageYOffset || 0;
                      element.scrollIntoView({ block: 'center', behavior: 'smooth' });
                      await new Promise(resolve => setTimeout(resolve, 1000));
                      const finalScrollY = window.scrollY || window.pageYOffset || 0;

                      const r2 = element.getBoundingClientRect();
                      const adjustedR2 = {
                        x: r2.x + iframeOffset.x,
                        y: r2.y + iframeOffset.y,
                        width: r2.width,
                        height: r2.height,
                        top: r2.top + iframeOffset.y,
                        right: r2.right + iframeOffset.x,
                        bottom: r2.bottom + iframeOffset.y,
                        left: r2.left + iframeOffset.x
                      };

                      const bounds = adjustedR2;

                      return {
                        success: true,
                        scrollDistance: Math.abs(finalScrollY - initialScrollY),
                        bounds
                      };
                    } catch (error) {
                      return { success: false, error: String(error && error.message ? error.message : error) };
                    }
                  })();

            """
            let layer = tab.layer
            let result = try await raceAbort(options.signal) { try await layer.executeJavaScript(script) }
            try throwIfAborted(options.signal)
            if result.bool("success") == true {
                // Show the agent cursor for the explicit hover / scroll verbs (the
                // internal pre-click scroll passes a different label, so it does not
                // double-animate on top of the click's own cursor move).
                let bounds = result["bounds"].flatMap(ElementBounds.init(json:))
                if label == "Hover" || label == "Scroll" {
                    await animateCursorToBounds(bounds, label ?? "")
                }
                return ScrollToElementResult(
                    message: "Scrolled to element\(label.map { ": \($0)" } ?? "").",
                    scrollDistance: result.number("scrollDistance") ?? 0,
                    bounds: options.returnBounds ? bounds : nil
                )
            }
            throw SimpleError("Scroll failed: \(result.string("error") ?? "unknown error")")
        } catch {
            if isAbortError(error) { throw error }
            throw SimpleError("Failed to execute scroll script: \(describeError(error))")
        }
    }

    /// Animates the visible agent cursor to the centre of `bounds` as a plain
    /// move (no click scale), so the non-click verbs (hover / scroll / select)
    /// show the mouse marker the way click and focus already do.
    private func animateCursorToBounds(_ bounds: ElementBounds?, _ label: String) async {
        guard let bounds else { return }
        await cursorAnimator.animateAgentCursorClick(tab, bounds, label, scaleOnClick: false, cursorLabelKind: nil)
    }

    public func removeHighlights() async {
        do {
            _ = try await tab.getLayer().executeJavaScript("""

                    (() => {
                      const container = document.getElementById('alohajet-highlight-container');
                      if (container) {
                        container.remove();
                      }
                    })()

            """)
        } catch {}
    }

    // MARK: Element lookup

    /// Finds a DOM node by exact id, then by exact `aloha-id`. A partial or
    /// misremembered id is a miss, deliberately: over hashed ids a prefix match
    /// returns a confidently wrong element, and a wrong-element click reports success.
    public func findElementById(_ id: String, _ signal: AbortSignal?) async throws -> DomNode? {
        let nodes = try await ensureDomCache(signal)
        return matchNode(nodes, id)
    }

    private func matchNode(_ nodes: [DomNode], _ id: String) -> DomNode? {
        if let exact = nodes.first(where: { $0.id == id }) { return exact }
        if let byAlohaId = nodes.first(where: { $0.element.attributes["aloha-id"] == id }) { return byAlohaId }
        return nil
    }

    // MARK: Upload by id

    /// Uploads staged files into the file input associated with `id`, attaching
    /// them through CDP when reachable and falling back to a JS DataTransfer /
    /// drag-drop dispatch.
    public func uploadFilesById(_ id: String, _ filePaths: [String], _ signal: AbortSignal?, _ staging: UploadStaging?) async throws -> UploadResult {
        do {
            try throwIfAborted(signal)
            // An explicit argument wins; otherwise the context this service was composed
            // with. A host that wired one at construction does not re-derive it per call.
            guard let staging = staging ?? uploadContext else {
                rootLogger.warn("[AgentDOMService] uploadFilesById refused: no upload staging available")
                return UploadResult(
                    success: false,
                    error: "File upload failed at the staging stage: no upload staging is available.")
            }
            let staged = try await staging.stage(filePaths, maxTotalBytes: maxUploadTotalBytes, signal: signal)
            if !filePaths.isEmpty && staged.cdpPaths.isEmpty && staged.files.isEmpty {
                return UploadResult(
                    success: false,
                    error: "File upload failed at the staging stage: no files could be read.")
            }
            let layer = tab.getLayer()
            let pageDebugger = debuggerInstance
            let node = try await findElementById(id, signal)
            try throwIfAborted(signal)
            let alohaId = node?.element.attributes["aloha-id"] ?? id
            let tagName = (node?.element.tagName ?? "").lowercased()
            let inputType = (node?.element.attributes["type"] ?? "").lowercased()
            let escapedAlohaId = alohaId.replacingOccurrences(of: "\"", with: "\\\"")

            let resolution = try await raceAbort(signal) {
                try await layer.executeJavaScript("""

                        (() => {
                          const target = document.querySelector('[aloha-id="\(escapedAlohaId)"]');
                          if (!target) return { status: 'missing' };
                          const input = (target.matches && target.matches('input[type="file"]'))
                            ? target
                            : (target.querySelector ? target.querySelector('input[type="file"]') : null);
                          if (!input) return { status: 'foreign', tag: (target.tagName || '').toLowerCase() };

                          const stale = document.querySelectorAll('[data-aloha-upload-target]');
                          for (const el of stale) el.removeAttribute('data-aloha-upload-target');

                          input.setAttribute('data-aloha-upload-target', '1');
                          const name = input === target
                            ? ''
                            : (input.getAttribute('aloha-id') || input.id || input.getAttribute('name') || 'input[type=file]');
                          return { status: 'ok', name };
                        })()

                """)
            }
            switch resolution.string("status") {
            case "ok":
                break
            case "foreign":
                let tag = resolution.string("tag") ?? "element"
                return UploadResult(
                    success: false,
                    error: "File upload failed at the element resolution stage: element \"\(id)\" is a <\(tag)>, "
                        + "not a file input, and contains none. Re-read the page and pass the aloha-id of the "
                        + "[uploadable] file input.")
            default:
                return UploadResult(
                    success: false,
                    error: "File upload failed at the element resolution stage: no element with aloha-id "
                        + "\"\(id)\" is on this page. Re-read the page (manage_tabs action \"read\") and "
                        + "upload to the id that read prints.")
            }
            let attachedTo = resolution.string("name").flatMap { $0.isEmpty ? nil : $0 }

            var cdpDispatched = false
            var cdpAttachCount: Int?
            do {
                var candidateSelectors: [String] = ["[data-aloha-upload-target=\"1\"]"]
                if tagName == "input" && inputType == "file" {
                    candidateSelectors.append("[aloha-id=\"\(escapedAlohaId)\"]")
                }
                candidateSelectors.append("[aloha-id=\"\(escapedAlohaId)\"] input[type=\"file\"]")

                let root = try await raceAbort(signal) {
                    try await pageDebugger.sendCommand("DOM", "getDocument", .object([
                        ("depth", .number(Double(-1))),
                        ("pierce", .bool(true))
                    ]))
                }
                let rootNodeId = root["root"]?.number("nodeId") ?? root.number("nodeId")

                var resolvedNodeId: Double?
                if let rootNodeId {
                    for selector in candidateSelectors {
                        do {
                            try throwIfAborted(signal)
                            let queryResult = try await raceAbort(signal) {
                                try await pageDebugger.sendCommand("DOM", "querySelector", .object([
                                    ("nodeId", .number(rootNodeId)),
                                    ("selector", .string(selector))
                                ]))
                            }
                            if let nodeId = queryResult.number("nodeId"), nodeId != 0 {
                                resolvedNodeId = nodeId
                                break
                            }
                        } catch {}
                    }
                }
                if let resolvedNodeId {
                    let attachResult = try await raceAbort(signal) {
                        try await pageDebugger.sendCommand("DOM", "setFileInputFiles", .object([
                            ("nodeId", .number(resolvedNodeId)),
                            ("files", .array(staged.cdpPaths.map { JSValue.string($0) }))
                        ]))
                    }
                    cdpDispatched = true
                    // Propagate the {ok,count} envelope a host's CDP may answer with instead
                    // of discarding it — it is one of the two honest attach signals.
                    if attachResult.bool("ok") == true, let count = attachResult.number("count") {
                        cdpAttachCount = Int(count)
                    }
                }
            } catch {}

            if cdpDispatched, let landed = await attachedFileCount(escapedAlohaId, signal), landed > 0 {
                return UploadResult(success: true, attachedTo: attachedTo)
            }

            let files = staged.files
            if !files.isEmpty {
                let fileDataJson = JSValue.array(files.map { file -> JSValue in
                    .object([("name", .string(file.name)), ("mime", .string(file.mime)), ("b64", .string(file.base64))])
                }).stringify()
                _ = try await raceAbort(signal) {
                    try await layer.executeJavaScript("""

                          (() => {
                            const input = document.querySelector('[data-aloha-upload-target="1"]');
                            if (!input) return;
                            const filesData = \(fileDataJson);
                            const dt = new DataTransfer();
                            for (const f of filesData) {
                              const bytes = Uint8Array.from(atob(f.b64), c => c.charCodeAt(0));
                              dt.items.add(new File([bytes], f.name, { type: f.mime }));
                            }
                            input.files = dt.files;
                            input.dispatchEvent(new Event('input', { bubbles: true }));
                            input.dispatchEvent(new Event('change', { bubbles: true }));
                          })()

                    """)
                }
            }

            try throwIfAborted(signal)

            let attachedCount = await attachedFileCount(escapedAlohaId, signal) ?? cdpAttachCount ?? 0
            if attachedCount > 0 {
                return UploadResult(success: true, attachedTo: attachedTo)
            }

            // The dispatch did not actually populate the input — name the stage that failed
            // rather than reporting a false success banner.
            let stage = cdpDispatched
                ? "FileList assignment (the browser rejected the attached files)"
                : "FileList assignment (the input's files list was not populated)"
            return UploadResult(success: false, error: "File upload failed at the \(stage) stage.")
        } catch {
            if isAbortError(error) { throw error }
            return UploadResult(success: false, error: describeError(error))
        }
    }

    private func attachedFileCount(_ escapedAlohaId: String, _ signal: AbortSignal?) async -> Int? {
        let layer = tab.getLayer()
        let readBack = try? await raceAbort(signal) {
            try await layer.executeJavaScript("""

                  (() => {
                    const marked = document.querySelector('[data-aloha-upload-target="1"]');
                    const target = document.querySelector('[aloha-id="\(escapedAlohaId)"]');
                    const input = marked
                      || (target && target.matches && target.matches('input[type="file"]') ? target : null)
                      || (target && target.querySelector ? target.querySelector('input[type="file"]') : null);
                    if (!input || !input.files) return { ok: false, count: 0, names: [] };
                    const names = Array.from(input.files).map(f => f.name);
                    return { ok: input.files.length > 0, count: input.files.length, names };
                  })()

            """)
        }
        return uploadedFileCount(readBack)
    }

    /// Reads the file count out of a post-dispatch read-back result. Accepts either the
    /// `{ ok, count, names }` envelope the read-back script emits (and that a host's CDP
    /// `setFileInputFiles` may reply with) or a bare number, so the same honesty check
    /// works across the CDP and JS-fallback paths.
    private func uploadedFileCount(_ value: JSValue?) -> Int? {
        guard let value else { return nil }
        if let n = value.intValue { return n }
        if let c = value.number("count") { return Int(c) }
        return nil
    }

    // MARK: Site JSON

    /// Gathers the page's own embedded structured data — JSON-LD, the `__NEXT_DATA__` hydration
    /// payload, and (best-effort) the Shopify `/products.json` feed — and parses it off the page
    /// thread. `nil` when the page exposes no usable product data or the snippet fails, so the
    /// caller prepends nothing. `codeBlocks` is the read's (``siteJsonStructuredBlock``).
    private func collectSiteJsonBlock(_ signal: AbortSignal?, codeBlocks: Bool) async -> String? {
        let script = """
        (async () => {
              const out = { jsonLd: [], nextData: null, shopify: null };
              try {
                const scripts = document.querySelectorAll('script[type="application/ld+json"]');
                for (const s of scripts) {
                  const text = (s.textContent || '').trim();
                  if (text) out.jsonLd.push(text);
                }
              } catch (e) {}
              try {
                const nd = document.getElementById('__NEXT_DATA__');
                if (nd) {
                  const text = (nd.textContent || '').trim();
                  if (text) out.nextData = text;
                }
              } catch (e) {}
              try {
                const base = location.origin;
                if (base && /^https?:/.test(base)) {
                  const res = await fetch(base + '/products.json?limit=50', { credentials: 'omit' });
                  if (res && res.ok) {
                    const ct = (res.headers.get('content-type') || '').toLowerCase();
                    if (ct.includes('json')) {
                      const text = await res.text();
                      if (text && text.trim().startsWith('{')) out.shopify = text;
                    }
                  }
                }
              } catch (e) {}
              return out;
            })()
        """
        guard let result = try? await executeJavaScript(script, signal) else { return nil }
        return siteJsonStructuredBlock(
            jsonLdScripts: (result.array("jsonLd") ?? []).compactMap(\.stringValue),
            nextData: result.string("nextData"),
            shopifyProductsJson: result.string("shopify"),
            codeBlocks: codeBlocks)
    }

    // MARK: Markdown

    public func getFullMarkdown() async throws -> String {
        let nodes = try await getDOM(highlight: false)
        return serializeFullMarkdown(nodes)
    }

    /// The per-observation token cap from `ALOHAJET_MAX_OBS_TOKENS` (unset/0 = off).
    /// Bounds a SINGLE page observation so one huge DOM can't blow a small model's
    /// context window on its own — compaction handles cross-turn accumulation, this
    /// handles a single oversized message.
    static func maxObservationTokens() -> Int? {
        if let raw = getenv("ALOHAJET_MAX_OBS_TOKENS"),
           let value = Int(String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines)),
           value > 0 {
            return value
        }
        // Cheap-model flag (ALOHAJET_COMPACT_TOOLS): when no explicit cap is set, default the
        // page observation to a SMALL budget. The compact path already narrows the tools and
        // system prompt; the `<active_tab>` page snapshot is then the last big per-turn cost
        // (measured ~5k tok/turn vs a lean agent's ~200). The head-biased markdown is needed
        // mainly for interaction targets (aloha-ids) — which a smaller snapshot still carries.
        if let raw = getenv("ALOHAJET_COMPACT_TOOLS") {
            let v = String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if ["1", "true", "yes", "on"].contains(v) { return 2500 }
        }
        return nil
    }

    /// Caps an observation's markdown to `cap` tokens (nil/≤0 → returned unchanged).
    /// Uses the real `tokenCount` when the BPE encoder produced one, else a char/4
    /// estimate, so the cap fires even when the encoder can't load in this build. Keeps
    /// a head-biased head+tail slice around a middle marker — top-of-page context plus
    /// the page's trailing interactive elements. Returns the (possibly truncated)
    /// markdown and the token count to report for it.
    /// The page's typable fields, named with the id to type into.
    ///
    /// WHY THIS EXISTS. An agent that cannot see a field cannot fill it, and on Postmill's
    /// submit form the body textarea is missing from the rendered markdown on 588 of 1355
    /// observations (43%) -- measured on llmdex runs 34314082894 and 34276664037, on the SAME
    /// urls that render it on the other 767, so it is not page structure. What the model sees
    /// in its place is the neighbouring hint text:
    ///
    ///     Body                                     Body
    ///     textarea("Body") {aloha-id=...}     vs    Markdown allowed.
    ///
    /// It then types the post body into the "Markdown allowed." span, `page_type` refuses it
    /// correctly, and -- because the submit was issued in the same round -- the post is created
    /// with an empty body. WebArena tasks 627 reps 0 and 1 lost their body exactly that way.
    ///
    /// THE WALK ALREADY HAD THE FIELD. In 14 of 14, 16 of 16 and 3 of 3 attempts across three
    /// runs, an observation whose markdown lacked the body textarea coexisted with a `page_type`
    /// refusal naming a body id FROM THE SAME RENDER (same generation prefix). So the walker
    /// id'd the element and the SERIALIZER dropped it; widening the walker's visibility gate
    /// could not have helped.
    ///
    /// SO THIS READS `nodes`, NOT THE DOM. It costs no query: the walk has already visited every
    /// element and this is the array it returned. A document-wide `querySelectorAll` per call
    /// turned nav-33 at concurrency 16 into 25 timed-out attempts with a median wall of 382 s
    /// against 126 s; per observation would be the same mistake.
    ///
    /// `[not in the view above]` marks a field whose id does not appear in `view`, the rendered
    /// markdown AFTER the token cap. That is the model's actual view, so the marker answers the
    /// question it claims to -- "can you find this id above?" -- and covers both ways a field
    /// goes missing: the serializer dropping its line (112 of 114 on run 34340506674) and the cap
    /// trimming it (the other 2). An earlier version keyed the marker on the walker's
    /// `isHighlighted` flag, which fired only on fields that are never highlighted at all and
    /// never once on the body textarea the whole exercise is about.
    ///
    /// NO `<select>`. The heading says "pass one of these ids to page_type", and a select is a
    /// page_select target. Listing them turned the inventory into a menu, and the model reached
    /// for the only select Postmill's submit form offers -- `submission[userFlag]`, advertised
    /// 215 and 308 times across two runs while the forum select rendered zero -- and tried to
    /// choose the forum on it: `No option with label "sports"`, 160 and 193 times per run. If a
    /// task ever needs a select the view does not show, the answer is a second line with the
    /// right verb, not this one relabelled.
    ///
    /// Only text-accepting fields, matching `page_type`'s own `eligible()`: no hidden inputs, no
    /// checkboxes or radios, no passwords -- which is also where honeypots and CSRF tokens live,
    /// and Postmill's submit form carries a `submission[email]` trap.
    ///
    /// AND NOTHING THE PAGE HAS HIDDEN WITH CSS. `type=hidden` is only the honest kind of hidden;
    /// `submission[email]` is a visible-type `<input>` that the page's stylesheet removes from the
    /// layout, and listing it under "pass one of these ids to page_type" is an invitation to fill
    /// the trap. The walker's `isVisible` (offsetWidth and offsetHeight above zero, not
    /// `display: none`, not `visibility: hidden`, not `aria-hidden`) is the same test the
    /// serializer applies before it renders a control, so a field this trailer names is one a
    /// human could see too. A field that is merely below the fold keeps `isVisible` and is still
    /// listed -- being out of the viewport is the case the trailer exists for.
    ///
    /// Bounded: at most one `contains` per emitted line, and the loop stops at twelve.
    static func formFieldTrailer(_ nodes: [DomNode], renderedInto view: String) -> String {
        let nonText: Set<String> = [
            "hidden", "checkbox", "radio", "submit", "button", "reset",
            "file", "image", "range", "color", "password",
        ]
        var lines: [String] = []
        for node in nodes {
            let tag = node.element.tagName.lowercased()
            guard tag == "textarea" || tag == "input" else { continue }
            if node.id.isEmpty { continue }
            // `type` and `placeholder` are ATTRIBUTES: `DomElement` carries only tagName,
            // attributes, textContent and childText, and the walker copies every attribute of
            // an interactive element. `inputData.type` is deliberately partial (nil for `text`)
            // and is not what `page_type`'s eligibility check looks at.
            let attrs = node.element.attributes
            if tag == "input", nonText.contains((attrs["type"] ?? "").lowercased()) { continue }
            if !node.positioning.isVisible { continue }
            let raw = attrs["name"] ?? attrs["aria-label"] ?? attrs["placeholder"] ?? ""
            let name = raw.isEmpty ? "" : " (" + String(raw.prefix(40)) + ")"
            let hidden = view.contains(node.id) ? "" : notInViewMarker
            lines.append("  " + node.id + name + " " + tag + hidden)
            if lines.count >= 12 { break }
        }
        if lines.isEmpty { return "" }
        return "FORM FIELDS ON THIS PAGE \u{2014} pass one of these ids to page_type:\n"
            + lines.joined(separator: "\n")
    }

    /// The marker ``formFieldTrailer(_:renderedInto:)`` puts on a field whose id the view lacks.
    static let notInViewMarker = "  [not in the view above]"

    /// `trailer` with every field's `[not in the view above]` marker recomputed against `view`.
    ///
    /// The trailer is built against the markdown the read returned. A caller that shows the model
    /// something else in its place -- an outline of a big page -- has to re-ask the same question
    /// of what it shows, or the marker would claim a field is visible when it is not. Each field
    /// line is `  ID (name) tag`, the id first, so this reads the id back from the line it wrote
    /// and asks only `view.contains(id)`, as the builder does. Lines it does not recognise, the
    /// heading among them, pass through untouched.
    static func remarkFormFieldTrailer(_ trailer: String, against view: String) -> String {
        guard !trailer.isEmpty else { return trailer }
        return trailer.components(separatedBy: "\n").map { line -> String in
            guard line.hasPrefix("  ") else { return line }
            let bare = line.hasSuffix(notInViewMarker) ? String(line.dropLast(notInViewMarker.count)) : line
            guard let id = bare.dropFirst(2).split(separator: " ", maxSplits: 1).first, !id.isEmpty else { return line }
            return view.contains(String(id)) ? bare : bare + notInViewMarker
        }.joined(separator: "\n")
    }

    /// `codeBlocks` is the read's (``DomSerializeOptions/codeBlocks``): only a read that asked for
    /// code blocks has any, and any other read is cut as it was before blocks.
    static func cappedObservation(markdown: String, tokenCount: Int, cap: Int?, codeBlocks: Bool = false)
        -> (markdown: String, tokenCount: Int)
    {
        guard let cap, cap > 0 else { return (markdown, tokenCount) }
        let estTokens = tokenCount > 0 ? tokenCount : (markdown.count + 3) / 4
        guard estTokens > cap else { return (markdown, tokenCount) }
        let charBudget = max(400, Int(Double(markdown.count) * Double(cap) / Double(max(1, estTokens))))
        let headChars = min(markdown.count, (charBudget * 4) / 5)
        let tailChars = max(0, min(markdown.count - headChars, charBudget - headChars))
        var head = String(markdown.prefix(headChars))
        var tail = tailChars > 0 ? String(markdown.suffix(tailChars)) : ""
        guard markdown.count - head.count - tail.count > 0 else { return (markdown, tokenCount) }
        // A CUT INSIDE A CODE BLOCK is made at a line's end, and the block is closed where the
        // head stops and opened again where the tail starts: a head that stopped mid-block left
        // the block open over the truncation note, and the tail's closing fence then read as the
        // opening of a block running to the end. See ``fenceSafeCut``.
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false)
        let fences = codeBlocks ? codeFences(lines.map(String.init)) : []
        var fenced = [Bool](repeating: false, count: lines.count)
        var headClose = ""
        var tailOpen = ""
        if !fences.isEmpty {
            for fence in fences {
                for index in fence.open...(fence.close ?? lines.count - 1) { fenced[index] = true }
            }
            let cut = fenceSafeCut(lineLengths: lines.map(\.count), fences: fences,
                                   headChars: head.count, tailChars: tail.count)
            head = String(markdown.prefix(cut.headChars))
            tail = cut.tailChars > 0 ? String(markdown.suffix(cut.tailChars)) : ""
            // A line cut inside says how much of it is not shown, as page_read does.
            headClose = (cut.headLineLeft.map { "\u{2026} [\(PageOutline.grouped($0)) more characters on this line]" } ?? "")
                + (cut.closeTicks.map { "\n" + String(repeating: "`", count: $0) } ?? "")
            tailOpen = (cut.openTicks.map { String(repeating: "`", count: $0) + "\n" } ?? "")
                + (cut.tailLineLeft.map { "[\(PageOutline.grouped($0)) earlier characters on this line] \u{2026}" } ?? "")
        }
        let hiddenChars = markdown.count - head.count - tail.count
        // A TAIL THAT STARTS INSIDE A LINE of page text starts with whatever that line holds there:
        // backticks then open a block that runs to the end. Escaped like any page text that looks
        // like a fence (``escapingCodeFences``).
        var shownTail = tail
        if codeBlocks, !tail.isEmpty, tailOpen.isEmpty, markdown.dropLast(tail.count).last.map({ $0 != "\n" }) ?? false {
            let firstLine = String(tail.prefix { $0 != "\n" })
            shownTail = escapingCodeFences(firstLine) + tail.dropFirst(firstLine.count)
        }
        // HOW MANY TABLE ROWS WENT MISSING, said outright.
        //
        // The cap keeps the head and the TAIL, so a truncated page still ends in its footer and
        // reads as complete. On a grid that is exactly wrong: the head holds the first rows, the
        // tail holds the footer, and the rows between them -- the answer -- are what is dropped.
        // Run 33948730992, task 184 ("give me the name of the products that have 0 units left"):
        // the model filtered the grid correctly in ONE navigation
        // (filters[qty][from]=0, filters[qty][to]=0, paging[pageSize]=200), then answered from the
        // 8-9 rows that survived the cap. Three reps truncated at slightly different points and
        // returned three different product lists, none right, none aware it was reading part of a
        // table. A row count is the one thing that turns "some text is hidden" into "your list is
        // incomplete". Prose keeps the old wording, so a page that was merely long is not accused
        // of hiding a list it never had.
        //
        // A `|` line inside a code block is code (an ASCII diagram, a markdown example), not a
        // row: an RFC's diagrams would have claimed a table was cut.
        let hiddenSlice = markdown.dropFirst(head.count).dropLast(tail.count)
        var firstHiddenLine = 0
        if !fences.isEmpty {
            var lineEnd = lines.first?.count ?? 0
            while firstHiddenLine + 1 < lines.count, lineEnd < head.count {
                firstHiddenLine += 1
                lineEnd += lines[firstHiddenLine].count + 1
            }
        }
        let hiddenRows = hiddenSlice.split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
            .filter { index, line in
                let number = firstHiddenLine + index
                return !(number < fenced.count && fenced[number]) && line.trimmingCharacters(in: .whitespaces).hasPrefix("|")
            }
            .count
        let rowNote = hiddenRows > 0
            ? " INCLUDING \(hiddenRows) TABLE ROW\(hiddenRows == 1 ? "" : "S") \u{2014} the list you can see is INCOMPLETE,"
              + " so do not answer from it: narrow the filter, sort so the rows you need come"
              + " first, or reduce the page size until the whole table fits"
            : " scroll or read a specific section for detail"
        // A cut moved to keep a code block whole hides more or less than the plain cut: the tokens
        // said to be hidden are then those of the characters hidden.
        let hiddenTokens = fences.isEmpty ? estTokens - cap
            : Int((Double(hiddenChars) * Double(estTokens) / Double(max(1, markdown.count))).rounded())
        let capped = head + headClose
            + "\n\n… [observation truncated: ~\(hiddenTokens) tokens / \(hiddenChars) chars hidden to fit the context budget;\(rowNote)] …\n\n"
            + tailOpen + shownTail
        return (capped, cap)
    }

    /// Reading fix: collapse junk whitespace WITHOUT destroying the renderer's leading
    /// structural indent (list items / nested interactive elements indent by ~2 spaces per
    /// nesting level; headings, table rows and paragraphs are flush-left). Per line: keep the
    /// leading-space indent, collapse internal whitespace runs, drop trailing; then squeeze 3+
    /// blank lines to one. A code block's lines (``fencedLineMask``) are the code's own spacing --
    /// indentation, tabs, aligned columns -- and only lose trailing blanks. Only a read that asked
    /// for code blocks (`codeBlocks`) has any: on any other every line is tidied.
    static func tidiedWhitespace(_ markdown: String, codeBlocks: Bool = false) -> String {
        let lines = markdown.components(separatedBy: "\n")
        let fenced = codeBlocks ? fencedLineMask(lines) : [Bool](repeating: false, count: lines.count)
        return lines
            .enumerated()
            .map { index, line in
                if fenced[index] {
                    return line.lastIndex(where: { $0 != " " && $0 != "\t" }).map { String(line[...$0]) } ?? ""
                }
                let indent = line.prefix { $0 == " " }
                let rest = line.dropFirst(indent.count)
                    .replacingOccurrences(of: "[ \t]+", with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
                return rest.isEmpty ? "" : String(indent) + rest
            }
            .joined(separator: "\n")
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
    }

    /// Where ``cappedObservation`` cuts a page that holds code blocks. A cut that falls inside a
    /// block moves to a line's end within the part kept -- the head keeps fewer characters, the
    /// tail starts later -- and the block is closed after the head (`closeTicks`) and opened again
    /// before the tail (`openTicks`), with the block's own fence. When nothing of the block's code
    /// would be left on that side, the cut moves past the whole block instead: no empty block.
    /// A cut outside every block stays where it was.
    ///
    /// A LONG LINE IS CUT INSIDE. When a line of more than ``longCodeLine`` characters holds all
    /// the code the cut would keep on that side, or the part of a line the cut would keep is more
    /// than the whole lines it keeps and more than ``longCodeLine`` characters, the cut stays in
    /// that line and says how many of its characters are left out
    /// (`headLineLeft`, `tailLineLeft`): a page of one long line in a `<pre>` (raw JSON, a minified
    /// file) read as nothing but the truncation note, and a license line above a minified file
    /// stood in for the whole file.
    static func fenceSafeCut(lineLengths: [Int], fences: [CodeFence], headChars: Int, tailChars: Int)
        -> (headChars: Int, tailChars: Int, closeTicks: Int?, openTicks: Int?, headLineLeft: Int?, tailLineLeft: Int?)
    {
        guard !lineLengths.isEmpty else { return (headChars, tailChars, nil, nil, nil, nil) }
        var starts: [Int] = []
        starts.reserveCapacity(lineLengths.count)
        var offset = 0
        for length in lineLengths {
            starts.append(offset)
            offset += length + 1
        }
        let total = offset - 1
        let lastLine = lineLengths.count - 1
        // The line holding the character at `position`, the newline that ends it included.
        func line(at position: Int) -> Int {
            var low = 0
            var high = lastLine
            while low < high {
                let mid = (low + high + 1) / 2
                if starts[mid] <= position { low = mid } else { high = mid - 1 }
            }
            return low
        }
        func fence(holding line: Int) -> CodeFence? {
            fences.first { $0.open <= line && line <= ($0.close ?? lastLine) }
        }
        // A line of ordinary length is kept whole or not at all: a sliver of it reads as nothing.
        func cutsInside(partial: Int, whole: Int, line: Int) -> Bool {
            partial > 0 && ((whole == 0 && lineLengths[line] > longCodeLine) || (partial > whole && partial > longCodeLine))
        }

        var head = headChars
        var closeTicks: Int?
        var headLineLeft: Int?
        if head > 0 {
            let last = line(at: head - 1)
            if let block = fence(holding: last) {
                let whole = head >= starts[last] + lineLengths[last]
                if !(whole && last == block.close) {
                    let keptWhole = whole ? last : last - 1
                    // The code kept whole, and the part of a code line the cut keeps.
                    let wholeCode = keptWhole > block.open ? starts[keptWhole] + lineLengths[keptWhole] - starts[block.open + 1] : 0
                    let partial = whole || last == block.open || last == block.close ? 0 : head - starts[last]
                    if cutsInside(partial: partial, whole: wholeCode, line: last) {
                        headLineLeft = lineLengths[last] - partial
                        closeTicks = block.ticks
                    } else if keptWhole <= block.open {
                        head = max(0, starts[block.open] - 1)
                    } else {
                        head = starts[keptWhole] + lineLengths[keptWhole]
                        closeTicks = block.ticks
                    }
                }
            }
        }
        var tail = tailChars
        var openTicks: Int?
        var tailLineLeft: Int?
        if tail > 0 {
            let start = total - tail
            let first = line(at: start)
            if let block = fence(holding: first) {
                let fromLineStart = start == starts[first]
                if !(fromLineStart && first == block.open) {
                    let keptWhole = fromLineStart ? first : first + 1
                    let codeEnd = block.close ?? lastLine + 1
                    let wholeCode = keptWhole < codeEnd ? starts[codeEnd - 1] + lineLengths[codeEnd - 1] - starts[keptWhole] : 0
                    let partial = fromLineStart || first == block.open || first == block.close
                        ? 0 : starts[first] + lineLengths[first] - start
                    if cutsInside(partial: partial, whole: wholeCode, line: first) {
                        tailLineLeft = start - starts[first]
                        openTicks = block.ticks
                    } else if let close = block.close, keptWhole >= close {
                        tail = close < lastLine ? total - starts[close + 1] : 0
                    } else if keptWhole > lastLine {
                        tail = 0
                    } else {
                        tail = total - starts[keptWhole]
                        openTicks = block.ticks
                    }
                }
            }
        }
        return (head, tail, closeTicks, openTicks, headLineLeft, tailLineLeft)
    }

    /// Characters of one code line past which ``fenceSafeCut`` cuts inside it rather than drop it
    /// for the shorter whole lines beside it: the most the read printed of any text before blocks.
    static let longCodeLine = fullContentTextCap

    /// Extracts the DOM and serializes it to markdown, optionally capturing a
    /// screenshot, returning timing diagnostics and any per-stage errors.
    public func getInteractMarkdown(
        includeScreenshot: Bool = false,
        highlight: Bool = false,
        serializeOptions: DomSerializeOptions = DomSerializeOptions(),
        signal: AbortSignal? = nil
    ) async throws -> InteractMarkdownResult {
        try throwIfAborted(signal)
        let startTime = monotonicMs()
        do {
            let domStart = monotonicMs()
            var nodes: [DomNode] = []
            var domError: String?
            do {
                nodes = try await getDOM(
                    highlight: highlight, focusInteractive: false, codeBlocks: serializeOptions.codeBlocks, signal: signal)
            } catch {
                if isAbortError(error) { throw error }
                domError = describeError(error, includeName: true)
                nodes = []
            }
            try throwIfAborted(signal)
            let domExtractionTimeMs = monotonicMs() - domStart

            let serializeStart = monotonicMs()
            var markdown = ""
            var serializeError: String?
            do {
                try throwIfAborted(signal)
                // AN OPEN POPUP BELONGS WHERE ITS OWNER IS. A portal-rendering widget appends
                // its dropdown to the end of `<body>`, so the options the model must choose from
                // land after the footer instead of under the combobox that opened them; see
                // `reattachOpenPopups`. Before `cleanDomTree` so the popup travels with its owner
                // through pruning, and a no-op on a page with nothing open.
                let placedNodes = reattachOpenPopups(nodes)
                let serializeNodes = serializeOptions.cleanDom ? cleanDomTree(placedNodes) : placedNodes
                markdown = serializeFullMarkdown(serializeNodes, serializeOptions)
                try throwIfAborted(signal)
            } catch {
                if isAbortError(error) { throw error }
                serializeError = describeError(error, includeName: true)
            }
            let serializationTimeMs = monotonicMs() - serializeStart

            // Site-JSON extraction (OFF by default): when enabled, read the page's own
            // structured data and prepend a compact product summary so facts the visual
            // serialization misses (component-painted name/price) still reach the model.
            if serializeOptions.extractSiteJson {
                if let block = await collectSiteJsonBlock(signal, codeBlocks: serializeOptions.codeBlocks), !block.isEmpty {
                    markdown = block + "\n\n" + markdown
                }
                try throwIfAborted(signal)
            }

            markdown = Self.tidiedWhitespace(markdown, codeBlocks: serializeOptions.codeBlocks)

            // Occlusion legend: name each covering overlay ONCE at the top (the per-node
            // [occ:id] markers reference it), so the model sees "one banner covers the
            // page → dismiss it" instead of a repeated verbose suffix.
            let occLegend = occlusionLegend(nodes)
            if !occLegend.isEmpty {
                markdown = occLegend.joined(separator: "\n") + "\n" + markdown
            }

            try throwIfAborted(signal)
            // The whole page, kept before the cap cuts its middle: a snapshot built from the
            // capped text would be blind to exactly the rows a search over it is meant to reach.
            let snapshotMarkdown = markdown
            var tokenCount = estimateTokenCount(markdown)

            // P0: cap this single observation to ALOHAJET_MAX_OBS_TOKENS so one huge
            // page can't blow a small model's context window (e.g. Qwen3-32B = 40_960)
            // on its own. Off when unset/0. See `cappedObservation` for the policy.
            let cappedObs = Self.cappedObservation(
                markdown: markdown, tokenCount: tokenCount, cap: Self.maxObservationTokens(),
                codeBlocks: serializeOptions.codeBlocks)
            markdown = cappedObs.markdown
            tokenCount = cappedObs.tokenCount
            // APPENDED AFTER THE CAP, deliberately. The trailer is the part of an observation
            // a form task cannot proceed without, so it must not be what the cap trims; it is
            // bounded at twelve lines instead. See `formFieldTrailer`.
            let fields = Self.formFieldTrailer(nodes, renderedInto: markdown)
            if !fields.isEmpty { markdown += "\n" + fields }

            var screenshot: String?
            var screenshotError: String?
            let screenshotStart = monotonicMs()
            if includeScreenshot {
                do {
                    try await raceAbort(signal) { try await self.tab.waitForNextAnimationFrames(1) }
                    screenshot = try await raceAbort(signal) { try await self.tab.getViewportBase64() }
                } catch {
                    if isAbortError(error) { throw error }
                    screenshotError = describeError(error, includeName: true)
                }
            }
            let screenshotTimeMs = includeScreenshot ? monotonicMs() - screenshotStart : 0
            let totalTimeMs = monotonicMs() - startTime

            let diagnostics = InteractMarkdownDiagnostics(
                domElementCount: nodes.count,
                markdownLength: markdown.count,
                tokenCount: tokenCount,
                totalTimeMs: totalTimeMs,
                domExtractionTimeMs: domExtractionTimeMs,
                serializationTimeMs: serializationTimeMs,
                screenshotTimeMs: screenshotTimeMs,
                domError: domError,
                serializeError: serializeError,
                screenshotError: screenshotError
            )
            let vizPreview = markdown.prefix(300).replacingOccurrences(of: "\n", with: " ⏎ ")
            rootLogger.info("[viz] read: highlighted \(nodes.count) interactive elements; markdown \(markdown.count) chars; preview: \(vizPreview)")
            // Snapshot is already serialized; this delay only keeps the id boxes
            // visible on screen so a read isn't just an imperceptible flash. // @allow
            try? await Task.sleep(nanoseconds: Self.readHighlightLingerNanos)
            await removeHighlights()
            return InteractMarkdownResult(
                markdown: markdown, screenshot: screenshot, diagnostics: diagnostics,
                snapshotMarkdown: snapshotMarkdown, formFieldTrailer: fields)
        } catch {
            await removeHighlights()
            throw error
        }
    }

    // MARK: Keystrokes

    private static let keyModifierBit: [String: Int] = [
        "alt": 1, "control": 2, "meta": 4, "shift": 8
    ]

    private struct KeyDescriptor {
        var key: String
        var code: String
        var keyCode: Int
        var text: String?
        var unmodifiedText: String?
    }

    private static let modifierKeyDescriptors: [String: KeyDescriptor] = [
        "control": KeyDescriptor(key: "Control", code: "ControlLeft", keyCode: 17),
        "shift": KeyDescriptor(key: "Shift", code: "ShiftLeft", keyCode: 16),
        "alt": KeyDescriptor(key: "Alt", code: "AltLeft", keyCode: 18),
        "meta": KeyDescriptor(key: "Meta", code: "MetaLeft", keyCode: 91)
    ]

    private static let specialKeyDescriptors: [String: KeyDescriptor] = [
        "Enter": KeyDescriptor(key: "Enter", code: "Enter", keyCode: 13, text: "\r", unmodifiedText: "\r"),
        "Tab": KeyDescriptor(key: "Tab", code: "Tab", keyCode: 9, text: "\t", unmodifiedText: "\t"),
        " ": KeyDescriptor(key: " ", code: "Space", keyCode: 32, text: " ", unmodifiedText: " "),
        ".": KeyDescriptor(key: ".", code: "Period", keyCode: 190, text: ".", unmodifiedText: "."),
        "@": KeyDescriptor(key: "@", code: "Digit2", keyCode: 50, text: "@", unmodifiedText: "@"),
        "Backspace": KeyDescriptor(key: "Backspace", code: "Backspace", keyCode: 8),
        "Delete": KeyDescriptor(key: "Delete", code: "Delete", keyCode: 46),
        "Escape": KeyDescriptor(key: "Escape", code: "Escape", keyCode: 27),
        "ArrowLeft": KeyDescriptor(key: "ArrowLeft", code: "ArrowLeft", keyCode: 37),
        "ArrowUp": KeyDescriptor(key: "ArrowUp", code: "ArrowUp", keyCode: 38),
        "ArrowRight": KeyDescriptor(key: "ArrowRight", code: "ArrowRight", keyCode: 39),
        "ArrowDown": KeyDescriptor(key: "ArrowDown", code: "ArrowDown", keyCode: 40),
        "PageUp": KeyDescriptor(key: "PageUp", code: "PageUp", keyCode: 33),
        "PageDown": KeyDescriptor(key: "PageDown", code: "PageDown", keyCode: 34),
        "Home": KeyDescriptor(key: "Home", code: "Home", keyCode: 36),
        "End": KeyDescriptor(key: "End", code: "End", keyCode: 35)
    ]

    private func modifierBit(_ name: String) -> Int {
        Self.keyModifierBit[name.lowercased()] ?? 0
    }

    /// Emulates a single keystroke (with optional modifiers) through CDP,
    /// pressing/releasing modifiers around the key and choosing the appropriate
    /// key-event sequence. Failures are swallowed.
    public func emulateKeyStroke(_ label: String?, _ stroke: KeyStroke, _ signal: AbortSignal?, dispatchViaCdp: Bool = true) async throws {
        if signal?.aborted == true { throw AbortSignalError("Operation aborted before keystroke") }
        guard dispatchViaCdp else { return }
        do {
            let combinedModifiers = stroke.modifiers.reduce(0) { $0 | modifierBit($1) }
            let modifierWithoutShift = (combinedModifiers & ~8) != 0

            let special = Self.specialKeyDescriptors[stroke.key]
            let isSpecial = special != nil
            let isSingleChar = !isSpecial && stroke.key.count == 1
            let descriptor: KeyDescriptor
            if let special {
                descriptor = special
            } else {
                let upper = stroke.key.uppercased()
                let keyCode = Int(upper.unicodeScalars.first?.value ?? 0)
                descriptor = KeyDescriptor(key: stroke.key, code: "Key\(upper)", keyCode: keyCode, text: stroke.key, unmodifiedText: stroke.key)
            }

            if !stroke.modifiers.isEmpty {
                var running = 0
                for modifier in stroke.modifiers {
                    guard let descr = Self.modifierKeyDescriptors[modifier] else { continue }
                    running |= modifierBit(modifier)
                    try await sendKeyEvent("rawKeyDown", windowsVirtualKeyCode: descr.keyCode, code: descr.code, key: descr.key, modifiers: running)
                    try await Task.sleep(nanoseconds: 3_000_000)
                }
            }

            let isDotOrAt = stroke.key == "." || stroke.key == "@"
            if isSpecial && (stroke.key == "Enter" || stroke.key == "Tab" || stroke.key == " " || isDotOrAt) {
                try await sendKeyEvent(
                    modifierWithoutShift || !isDotOrAt ? "rawKeyDown" : "keyDown",
                    windowsVirtualKeyCode: descriptor.keyCode,
                    code: descriptor.code,
                    key: descriptor.key,
                    modifiers: combinedModifiers
                )
                if !modifierWithoutShift {
                    try await Task.sleep(nanoseconds: 4_000_000)
                    try await sendCharEvent(windowsVirtualKeyCode: descriptor.keyCode, text: descriptor.text ?? "", unmodifiedText: descriptor.unmodifiedText ?? "", modifiers: combinedModifiers)
                }
                try await Task.sleep(nanoseconds: 3_000_000)
                try await sendKeyEvent("keyUp", windowsVirtualKeyCode: descriptor.keyCode, code: descriptor.code, key: descriptor.key, modifiers: combinedModifiers)
            } else if isSingleChar {
                if modifierWithoutShift {
                    try await sendKeyEvent("rawKeyDown", windowsVirtualKeyCode: descriptor.keyCode, code: descriptor.code, key: descriptor.key, modifiers: combinedModifiers)
                    try await Task.sleep(nanoseconds: 3_000_000)
                    try await sendKeyEvent("keyUp", windowsVirtualKeyCode: descriptor.keyCode, code: descriptor.code, key: descriptor.key, modifiers: combinedModifiers)
                } else {
                    try await sendKeyEvent("keyDown", windowsVirtualKeyCode: descriptor.keyCode, code: descriptor.code, key: descriptor.key, modifiers: combinedModifiers)
                    try await Task.sleep(nanoseconds: 3_000_000)
                    try await sendCharEvent(text: descriptor.text ?? "", unmodifiedText: descriptor.unmodifiedText ?? "", modifiers: combinedModifiers)
                    try await Task.sleep(nanoseconds: 3_000_000)
                    try await sendKeyEvent("keyUp", windowsVirtualKeyCode: descriptor.keyCode, code: descriptor.code, key: descriptor.key, modifiers: combinedModifiers)
                }
            } else {
                try await sendKeyEvent("rawKeyDown", windowsVirtualKeyCode: descriptor.keyCode, code: descriptor.code, key: descriptor.key, modifiers: combinedModifiers)
                try await Task.sleep(nanoseconds: 3_000_000)
                try await sendKeyEvent("keyUp", windowsVirtualKeyCode: descriptor.keyCode, code: descriptor.code, key: descriptor.key, modifiers: combinedModifiers)
            }

            if !stroke.modifiers.isEmpty {
                var running = combinedModifiers
                for modifier in stroke.modifiers.reversed() {
                    guard let descr = Self.modifierKeyDescriptors[modifier] else { continue }
                    running &= ~modifierBit(modifier)
                    try await sendKeyEvent("keyUp", windowsVirtualKeyCode: descr.keyCode, code: descr.code, key: descr.key, modifiers: running)
                    try await Task.sleep(nanoseconds: 3_000_000)
                }
            }

            if signal?.aborted == true {
                throw AbortSignalError("Operation aborted during keystroke delay")
            }
            try await Task.sleep(nanoseconds: 3_000_000)
            if signal?.aborted == true {
                throw AbortSignalError("Operation aborted during keystroke delay")
            }
        } catch {}
    }

    private func sendKeyEvent(_ type: String, windowsVirtualKeyCode: Int, code: String, key: String, modifiers: Int) async throws {
        try await debuggerInstance.sendCommand("Input", "dispatchKeyEvent", .object([
            ("type", .string(type)),
            ("windowsVirtualKeyCode", .number(windowsVirtualKeyCode)),
            ("code", .string(code)),
            ("key", .string(key)),
            ("modifiers", .number(modifiers))
        ]))
    }

    private func sendCharEvent(windowsVirtualKeyCode: Int? = nil, text: String, unmodifiedText: String, modifiers: Int) async throws {
        var members: [(String, JSValue)] = [("type", .string("char"))]
        if let windowsVirtualKeyCode {
            members.append(("windowsVirtualKeyCode", .number(windowsVirtualKeyCode)))
        }
        members.append(("text", .string(text)))
        members.append(("unmodifiedText", .string(unmodifiedText)))
        members.append(("modifiers", .number(modifiers)))
        try await debuggerInstance.sendCommand("Input", "dispatchKeyEvent", .object(members))
    }

    /// Dispatches a browser edit command (e.g. `selectAll`), falling back to a
    /// Cmd-A keystroke when the CDP command path fails.
    public func performBrowserCommand(_ label: String?, _ command: String, _ signal: AbortSignal?) async throws {
        if signal?.aborted == true { throw AbortSignalError("Operation aborted before browser command") }
        do {
            try await debuggerInstance.sendCommand("Input", "dispatchKeyEvent", .object([
                ("type", .string("keyDown")),
                ("commands", .array([.string(command)]))
            ]))
            if signal?.aborted == true { throw AbortSignalError("Operation aborted during command delay") }
            try await Task.sleep(nanoseconds: 50_000_000)
            if signal?.aborted == true { throw AbortSignalError("Operation aborted during command delay") }
            try await debuggerInstance.sendCommand("Input", "dispatchKeyEvent", .object([
                ("type", .string("keyUp"))
            ]))
        } catch {
            if command == "selectAll" {
                try await emulateKeyStroke(label, KeyStroke(key: "a", modifiers: ["meta"]), signal)
            }
        }
    }

    // MARK: Clickable point

    /// Computes the best clickable point for the element with `id`, probing a
    /// priority list of points and handling zero-size checkbox/radio inputs via
    /// their labels.
    public func findClickablePoint(_ id: String, _ signal: AbortSignal?) async throws -> ClickablePoint {
        guard let node = try await findElementById(id, signal) else {
            return ClickablePoint(isClickable: false)
        }
        guard let alohaId = node.element.attributes["aloha-id"] else {
            return ClickablePoint(isClickable: false)
        }
        let escapedAlohaId = alohaId.replacingOccurrences(of: "\"", with: "\\\"")
        let script = clickablePointScript(escapedAlohaId)
        let layer = tab.layer
        let result = try await raceAbort(signal) { try await layer.executeJavaScript(script) }
        if case .object = result {
            return ClickablePoint(
                isClickable: result.bool("isClickable") ?? false,
                x: result.number("x"),
                y: result.number("y"),
                location: result.string("location"),
                coveringElement: result.string("coveringElement")
            )
        }
        return ClickablePoint(isClickable: false, coveringElement: "unknown")
    }

    private func clickablePointScript(_ escapedAlohaId: String) -> String {
        return """

              (() => {
                function findInShadow(root, selector) {
                  const direct = root.querySelector(selector)
                  if (direct) return direct
                  for (const child of root.querySelectorAll('*')) {
                    if (child.shadowRoot) {
                      const found = findInShadow(child.shadowRoot, selector)
                      if (found) return found
                    }
                  }
                  return null
                }

                function findElementGlobal(selector, root = document, offsetX = 0, offsetY = 0) {
                  const local = findInShadow(root, selector)
                  if (local) {
                    return { element: local, offsetX, offsetY }
                  }
                  const iframes = root.querySelectorAll('iframe')
                  for (const frame of iframes) {
                    try {
                      if (frame.contentDocument) {
                        const frameRect = frame.getBoundingClientRect()
                        const found = findElementGlobal(
                          selector,
                          frame.contentDocument,
                          offsetX + frameRect.left,
                          offsetY + frameRect.top
                        )
                        if (found) return found
                      }
                    } catch {}
                  }
                  return null
                }

                const found = findElementGlobal('[aloha-id="\(escapedAlohaId)"]')
                if (!found) return { isClickable: false, x: null, y: null, location: null }
                const el = found.element

                const rect = el.getBoundingClientRect()
                const pointOffsetX = found.offsetX
                const pointOffsetY = found.offsetY
                const ownerWindow = el.ownerDocument.defaultView || window

                if (rect.width <= 0 || rect.height <= 0) {
                  if (el.tagName === 'INPUT') {
                    const input = el;
                    const inputType = (input.type || '').toLowerCase();
                    if (inputType === 'checkbox' || inputType === 'radio') {
                      const forId = input.id;
                      const label = (input.labels && input.labels[0]) ||
                        (forId ? document.querySelector('label[for="' + (CSS?.escape ? CSS.escape(forId) : forId.replace(/"/g, '\\"')) + '"]') : null) ||
                        input.closest('label');
                      if (label) {
                        const labelRect = label.getBoundingClientRect();
                        if (labelRect.width > 0 && labelRect.height > 0) {
                          return {
                            isClickable: true,
                            x: labelRect.left + labelRect.width / 2 + pointOffsetX,
                            y: labelRect.top + labelRect.height / 2 + pointOffsetY,
                            location: 'label-center'
                          }
                        }
                      }
                    }
                  }
                  return { isClickable: false, x: null, y: null, location: null, coveringElement: 'zero-size' }
                }

                const vw = ownerWindow.innerWidth
                const vh = ownerWindow.innerHeight
                const padding = 5

                // Keep this geometry in sync with probeOccluder in DomTreeScript.swift: the
                // read's occlusion probe samples the same points so its "fully covered" verdict
                // matches this path's "no free point" verdict.
                const points = [
                  { x: rect.left + rect.width / 2, y: rect.top + rect.height / 2, name: 'center' },
                  { x: rect.left + rect.width * 0.25, y: rect.top + rect.height * 0.25, name: 'top-left' },
                  { x: rect.left + rect.width * 0.75, y: rect.top + rect.height * 0.25, name: 'top-right' },
                  { x: rect.left + rect.width * 0.25, y: rect.top + rect.height * 0.75, name: 'bottom-left' },
                  { x: rect.left + rect.width * 0.75, y: rect.top + rect.height * 0.75, name: 'bottom-right' },
                  { x: rect.left + padding, y: rect.top + rect.height / 2, name: 'left-edge' },
                  { x: rect.right - padding, y: rect.top + rect.height / 2, name: 'right-edge' },
                  { x: rect.left + rect.width / 2, y: rect.top + padding, name: 'top-edge' },
                  { x: rect.left + rect.width / 2, y: rect.bottom - padding, name: 'bottom-edge' },
                ];

                let firstBlocker = null

                const isCheckboxOrRadio = el.tagName === 'INPUT' &&
                  (el.type === 'checkbox' || el.type === 'radio')

                for (const point of points) {
                  const outOfViewport = point.x < 0 || point.y < 0 || point.x > vw || point.y > vh
                  if (outOfViewport) continue

                  const topEl = el.ownerDocument.elementFromPoint(point.x, point.y)
                  if (!topEl) continue

                  const isSelf = topEl === el
                  const isChild = el.contains(topEl)
                  const isParentMatch = !!topEl.closest('[aloha-id="\(escapedAlohaId)"]')

                  if (isSelf || isChild || isParentMatch) {
                    return {
                      isClickable: true,
                      x: point.x + pointOffsetX,
                      y: point.y + pointOffsetY,
                      location: point.name
                    }
                  }

                  if (isCheckboxOrRadio) {
                    const labelOnTop = topEl.tagName === 'LABEL' ? topEl : topEl.closest('label')
                    if (labelOnTop) {
                      const labelControlsInput =
                        labelOnTop.control === el ||
                        (el.id && labelOnTop.htmlFor === el.id) ||
                        labelOnTop.contains(el)
                      if (labelControlsInput) {
                        return {
                          isClickable: true,
                          x: point.x + pointOffsetX,
                          y: point.y + pointOffsetY,
                          location: 'label-on-top'
                        }
                      }
                    }
                  }

                  if (!firstBlocker) {
                    firstBlocker = topEl.getAttribute('aloha-id') || topEl.tagName.toLowerCase()
                  }
                }

                return {
                  isClickable: false,
                  x: null,
                  y: null,
                  location: null,
                  coveringElement: firstBlocker
                }
              })()

        """
    }

    // MARK: Helpers

    private func describeError(_ error: Error, includeName: Bool = false) -> String {
        if let abort = error as? AbortSignalError {
            return includeName ? "\(abort.name): \(abort.message)" : abort.message
        }
        return "\(error)"
    }
}

// MARK: - DOM node parsing

func parseDomNode(_ value: JSValue) -> DomNode? {
    guard let id = value.string("id") else { return nil }
    let elementValue = value["element"]
    var attributes: [String: String] = [:]
    if case let .object(attrMembers)? = elementValue?["attributes"] {
        for (key, attr) in attrMembers {
            if let stringValue = attr.stringValue { attributes[key] = stringValue }
        }
    }
    // The walker's position for the element (see `DomElement.xpath`); an empty string is what it
    // sends for a node it could not path, and that is `nil` here.
    let xpath = elementValue?.string("xpath").flatMap { $0.isEmpty ? nil : $0 }
    let element = DomElement(
        tagName: elementValue?.string("tagName") ?? "",
        attributes: attributes,
        textContent: elementValue?.string("textContent"),
        childText: elementValue?.string("childText"),
        xpath: xpath)

    var content = DomContent()
    if let contentValue = value["content"] {
        content.comprehensiveText = contentValue.string("comprehensiveText")
        // A code block's text and the controls in it (see `DomContent.preformatted`).
        if let segments = contentValue.array("preformatted") {
            content.preformatted = segments.compactMap { segment -> PreformattedSegment? in
                if let text = segment.stringValue { return .text(text) }
                guard let id = segment.string("id"), !id.isEmpty else { return nil }
                return .control(id: id, text: segment.string("t") ?? "")
            }
        }
        if let optionValue = contentValue["optionData"], case .object = optionValue {
            let options = (optionValue.array("options") ?? []).map { option in
                DomSelectOption(
                    text: option.string("text"),
                    value: option.string("value"),
                    selected: option.bool("selected") ?? false,
                    group: option.string("group").flatMap { $0.isEmpty ? nil : $0 })
            }
            content.optionData = DomOptionData(options: options, multiple: optionValue.bool("multiple") ?? false)
        }
        // THE FIELD'S CONTENTS, which this function had been dropping since it was written. The
        // walker sends `content.inputData` with a `value`; nothing read it, so every `<input>`
        // serialized identically whether it was empty or full and no agent could confirm a thing
        // it typed. See `DomInputData.value` for the measurement.
        //
        // DELIBERATELY PARTIAL. `type` is stored ONLY when it is not the default `text`: `date`
        // (ISO by spec), `datetime-local`, `month`, `number`, `email`, `tel`, `url` each tell the
        // agent what the field will accept, while printing `text` on every ordinary box would be
        // noise on every page. `placeholder` is the format the page itself advertises (the greyed
        // `MM/DD/YYYY` a human can see). `required` and `disabled` stay unparsed: storing
        // `disabled` would silently change `isElementDisabled` across the whole serializer.
        if let inputValue = contentValue["inputData"], case .object = inputValue {
            let rawType = (inputValue.string("type") ?? "").lowercased()
            let value = inputValue.string("value")
            let placeholder = inputValue.string("placeholder")
            // Secrets never leave the page: see `isSecretInputField`. A secret renders as
            // `value=(hidden)`, so the model learns the field is FILLED and nothing more.
            let secret = isSecretInputField(
                type: rawType,
                autocomplete: inputValue.string("autocomplete") ?? "",
                attributes: attributes,
                placeholder: placeholder,
                value: value)
            let storedType = (rawType.isEmpty || rawType == "text") ? nil : rawType
            // A checkbox's or radio's state is `input.checked`, not its value (see
            // `DomInputData.checked`).
            let checked = (rawType == "checkbox" || rawType == "radio") ? (inputValue.bool("checked") ?? false) : nil
            content.inputData = DomInputData(
                type: storedType,
                placeholder: placeholder,
                value: value,
                isSecret: secret,
                checked: checked,
                indeterminate: checked != nil && inputValue.bool("indeterminate") == true)
        }
    }

    var interactivity = DomInteractivity()
    if let interactivityValue = value["interactivity"] {
        interactivity.isInteractive = interactivityValue.bool("isInteractive") ?? false
        interactivity.isInput = interactivityValue.bool("isInput") ?? false
        interactivity.isSelect = interactivityValue.bool("isSelect") ?? false
        interactivity.isHighlighted = interactivityValue.bool("isHighlighted") ?? false
        interactivity.isTopElement = interactivityValue.bool("isTopElement") ?? false
        interactivity.isFileInput = interactivityValue.bool("isFileInput") ?? false
        if let occluder = interactivityValue["occludedBy"], case .object = occluder {
            interactivity.occludedBy = OccluderRef(
                alohaId: occluder.string("alohaId"),
                tag: occluder.string("tag") ?? "",
                role: occluder.string("role"),
                text: occluder.string("text"),
                coveredCount: occluder.number("coveredCount").map { Int($0) },
                controlCount: occluder.number("controlCount").map { Int($0) }
            )
        }
    }

    var positioning = DomPositioning()
    if let positioningValue = value["positioning"] {
        positioning.distanceToViewportBorder = positioningValue.number("distanceToViewportBorder").map { Int($0) } ?? 0
        positioning.isInViewport = positioningValue.bool("isInViewport") ?? true
        positioning.isVisible = positioningValue.bool("isVisible") ?? true
        if let scrollValue = positioningValue["scroll"], case .object = scrollValue {
            func axis(_ axisValue: JSValue?, _ offsetKey: String, _ sizeKey: String, _ clientKey: String) -> ScrollAxis? {
                guard let axisValue, case .object = axisValue else { return nil }
                return ScrollAxis(
                    offset: axisValue.number(offsetKey).map { Int($0) } ?? 0,
                    scrollSize: axisValue.number(sizeKey).map { Int($0) } ?? 0,
                    clientSize: axisValue.number(clientKey).map { Int($0) } ?? 0)
            }
            positioning.scroll = ScrollDescriptor(
                vertical: axis(scrollValue["vertical"], "scrollTop", "scrollHeight", "clientHeight"),
                horizontal: axis(scrollValue["horizontal"], "scrollLeft", "scrollWidth", "clientWidth"),
                centeredChild: scrollValue.string("centeredChild"))
        }
    }

    return DomNode(
        id: id,
        nodeType: value.string("nodeType"),
        element: element,
        content: content,
        interactivity: interactivity,
        positioning: positioning,
        children: (value.array("children") ?? []).compactMap(\.stringValue)
    )
}

/// Whether a field's contents may never be serialized into a model's context.
///
/// Three kinds of field qualify. A credential or payment field by the page's OWN marking:
/// `type=password`, an `autocomplete` token naming a password or a `cc-` payment detail, or
/// `autocomplete="one-time-code"` -- the token the HTML spec assigns to an SMS or authenticator
/// code, which is as much a credential as the password it stands in for. A field the page-side
/// predicate (`__alohaIsSensitiveField`) already masked before the value crossed the wire. And a
/// SHORT NUMERIC CODE named as one: a field whose name, id, aria-label or placeholder says CVV,
/// CVC, OTP, PIN, SSN, "security code" or "verification code", when the field is also numeric in
/// kind (`type=number|tel`, `inputmode=numeric|tel|decimal`), short (`maxlength` of twelve or
/// fewer) or holding a short run of digits. Sites that do not set `autocomplete` on a card's
/// security code -- most of them -- name the box one of these, and a three-digit CVV in a model's
/// context is a leaked card detail however the box was declared.
///
/// The name match is on whole words (`[]_-./:` count as separators), so "Pinterest" and
/// "shipping" do not match `pin`, while `card[cvv]` and `pin_code` do. The numeric gate is what
/// keeps a text box that merely MENTIONS a code -- a search field named `otp-search` holding a
/// sentence -- readable: a secret is withheld, never invented.
func isSecretInputField(type rawType: String, autocomplete rawAutocomplete: String,
                        attributes: [String: String], placeholder: String?, value: String?) -> Bool {
    let type = rawType.lowercased()
    if type == "password" { return true }
    let autocomplete = rawAutocomplete.lowercased()
    if autocomplete.contains("password") || autocomplete.hasPrefix("cc-") || autocomplete == "one-time-code" {
        return true
    }
    if value == sensitiveFieldMaskText { return true }
    // A key, a token, a secret, a recovery code or a seed phrase, by the field's own words or by
    // the shape of its value: the page-side predicate's rule (`__alohaIsSensitiveField`).
    let named = [attributes["name"], attributes["id"], attributes["aria-label"], placeholder, attributes["placeholder"]]
        .compactMap { $0 }
        .joined(separator: " ")
        .replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        .lowercased()
        .replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
    if (" " + named + " ").range(of: secretFieldWords, options: .regularExpression) != nil { return true }
    if let value, value.trimmingCharacters(in: .whitespaces).range(of: secretValueShapes, options: .regularExpression) != nil {
        return true
    }
    let joined = [attributes["name"], attributes["id"], attributes["aria-label"], placeholder, attributes["placeholder"]]
        .compactMap { $0 }
        .joined(separator: " ")
        .lowercased()
    let hay = String(joined.map { "[]_-./:".contains($0) ? Character(" ") : $0 })
    let codeWords = #"\b(cvv2?|cvc2?|otp|pin|ssn)\b|security code|verification code|one[ -]?time (code|password|passcode)"#
    guard hay.range(of: codeWords, options: .regularExpression) != nil else { return false }
    let inputMode = (attributes["inputmode"] ?? "").lowercased()
    let numericKind = type == "number" || type == "tel" || ["numeric", "tel", "decimal"].contains(inputMode)
    let short = (Int(attributes["maxlength"] ?? "") ?? Int.max) <= 12
    let digitsOnly: Bool = {
        guard let value else { return false }
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && trimmed.count <= 12
            && trimmed.allSatisfy { $0.isNumber || $0 == " " || $0 == "-" }
    }()
    return numericKind || short || digitsOnly
}

/// The whole words that make a field a secret by its name, id, placeholder or label (see
/// `sensitiveFieldPredicateJS`): an API key or token, a secret, a recovery code, a seed phrase.
let secretFieldWords = #"\b(api ?key|api ?token|access ?(key|token)|secret ?key|private ?key|client ?secret|auth ?token|bearer|refresh ?token|token|secret|recovery ?(code|key|phrase)s?|backup ?codes?|seed ?(phrase|words?)|mnemonic)\b"#

/// The shapes of a well-known key's value: Stripe-style `sk_live_…`, OpenAI `sk-…`, GitHub
/// `ghp_…`, Slack `xoxb-…`, AWS `AKIA…`, Google `AIza…`.
let secretValueShapes = #"^((sk|pk|rk)[-_](live|test)[-_]|sk-[A-Za-z0-9_-]{16,}$|gh[pousr]_[A-Za-z0-9]{20,}$|xox[abposr]-|AKIA[0-9A-Z]{16}$|AIza[0-9A-Za-z_-]{30,}$)"#

// MARK: - Shared small types

nonisolated struct SimpleError: Error, CustomStringConvertible {
    let message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}

/// Suspends until its signal aborts (throwing) or it is cancelled. Resuming
/// happens exactly once so the continuation never leaks when the racing
/// operation finishes first.
final class AbortWaiter<T: Sendable> {
    private let signal: AbortSignal
    private var continuation: CheckedContinuation<T, Error>?
    private var resolved = false
    private var disposeToken: Int?
    private var cancelledBeforeStart = false

    init(signal: AbortSignal) {
        self.signal = signal
    }

    func wait() async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            if cancelledBeforeStart {
                continuation.resume(throwing: CancellationError())
                return
            }
            self.continuation = continuation
            disposeToken = signal.onAbort { [weak self] in
                self?.resume(throwing: AbortSignalError("Operation aborted"))
            }
        }
    }

    func cancel() {
        resume(throwing: CancellationError())
    }

    private func resume(throwing error: Error) {
        guard !resolved else { return }
        resolved = true
        let pending = continuation
        continuation = nil
        let token = disposeToken
        disposeToken = nil
        if pending == nil {
            cancelledBeforeStart = true
        }
        if let token { signal.removeAbortListener(token) }
        pending?.resume(throwing: error)
    }
}

nonisolated private func monotonicMs() -> Double {
    Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000
}
