import Foundation

/// Produces the page-side document walker injected via the tab layer. It walks
/// the live document, decides which nodes are interactive / visible / topmost,
/// assigns each kept node a stable hashed `aloha-id` (also written back onto the
/// element as an attribute so it can be relocated by `[aloha-id="..."]`), and
/// returns a flat `metadata` array grouped into element / positioning /
/// interactivity / content. The returned id is derived in one place
/// (`alohaIdFor`) by hashing either an authored name (`#id`, `[data-testid]`) or
/// the node's frame-scoped xpath, so it stays stable across walks of the same page.
///
/// `focusInteractive` maps to the in-page `collectAllInteractive` flag: when
/// `true` every interactive node is kept/highlighted; when `false` only
/// interactive nodes lacking their own comprehensive text are highlighted.
/// `highlight` is accepted for call-site symmetry; the overlay it controls is
/// torn down separately by the caller.
///
/// `codeBlocks` reads each `<pre>` the page shows as one code block: its node carries
/// `content.preformatted`, its text as the page shows it with the controls in it, and
/// nothing under it but those controls is returned. Only a serializer that prints
/// `preformatted` (``preformattedBlock``) may ask for it: one that does not gets a
/// `<pre>` with no text at all. Off, the walk reads a `<pre>` node by node, as every
/// walk did before code blocks; nothing of them runs.
nonisolated public func buildAgentDomTreeScript(highlight: Bool, focusInteractive: Bool, codeBlocks: Bool = false) -> String {
    let collectAllInteractive = focusInteractive
    let debug = false
    _ = highlight
    return #"""
(() => {
    const DEBUG = \#(debug);
    const CODE_BLOCKS = \#(codeBlocks);
    \#(ClickEffectProbe.ambientWatchJS)
    \#(sensitiveFieldPredicateJS)
    const collectDomTree = (collectAllInteractive = true, debug = false) => {
  const DEBUG = debug;

  const SEMANTIC_STRUCTURE_TAGS = new Set(["header", "footer", "aside", "main", "article", "fieldset", "section", "nav"]);

  const comprehensiveTextCache = new WeakMap();
  const descendantTextCache = new WeakMap();
  // The same two texts as every read had them before inline code and a control's inner words
  // joined them (`plain`): the tests that size an element by its words keep measuring these.
  const plainComprehensiveTextCache = new WeakMap();
  const plainDescendantTextCache = new WeakMap();
  const interactiveCache = new WeakMap();
  // Elements `isInteractive` takes for interactive by a pointer cursor alone, inside an
  // interactive ancestor: the `<code>` of `<a>the <code>fetch</code> API</a>` takes the link's
  // cursor.
  const cursorOnlyInteractive = new WeakSet();
  // Elements whose text holds words a `plain` read leaves out (inline code, a control's inner
  // words): only these are read a second time, plain.
  const holdsNewWords = new WeakSet();
  // Elements whose plain text found no words but read every text under them (the fallback of
  // `getComprehensiveText`): that text holds every word already.
  const plainReadsAll = new WeakSet();
  // Elements whose descendants' text, inline code and all, the cap cut (`getFirstDescendantText`).
  const cutWithNewWords = new WeakSet();
  // The descendants' text and the element's text as the page sets them, where that differs from
  // the text joined part by part: no space before punctuation the page sets right after the word
  // before it (`setAgainst`, `aloha-shown`). Only for a text the read prints whole (1000
  // characters and 100 over): a line cut short reads the text as sent, and a long text is built
  // again for every element around it.
  const shownDescendantTextCache = new WeakMap();
  const shownComprehensiveTextCache = new WeakMap();
  const SHOWN_TEXT_MAX = 1100;
  const codeBlockCache = new WeakMap();
  const caches = {
    boundingRects: new WeakMap(),
    computedStyles: new WeakMap(),
    scrollProperties: new WeakMap(),
    elementVisibility: new WeakMap(),
    elementData: new WeakMap(),
    clearCache: () => {
      caches.boundingRects = new WeakMap();
      caches.computedStyles = new WeakMap();
      caches.scrollProperties = new WeakMap();
      caches.elementVisibility = new WeakMap();
      caches.elementData = new WeakMap();
    }
  };

  const INTERACTIVE_TAGS = new Set(["a", "button", "input", "select", "textarea", "details", "summary", "label", "option", "optgroup", "fieldset", "legend"]);
  const INTERACTIVE_CURSORS = new Set([
    "pointer", "context-menu", "help", "crosshair", "cell", "alias", "copy",
    "text", "vertical-text",
    "move", "grab", "grabbing", "all-scroll",
    "col-resize", "row-resize", "n-resize", "e-resize", "s-resize", "w-resize",
    "ne-resize", "nw-resize", "se-resize", "sw-resize", "ew-resize", "ns-resize", "nesw-resize", "nwse-resize",
    "zoom-in", "zoom-out"
  ]);
  const DISABLED_CURSORS = new Set(["not-allowed", "no-drop", "wait", "progress"]);
  const HIGHLIGHT_LABEL_TAGS = new Set(["a", "button", "input", "select", "textarea", "textarea-shape", "details", "summary"]);
  const LEAF_NODE_TAGS = new Set(["a", "button", "input", "select", "textarea", "summary", "details", "label", "option"]);
  const INTERACTIVE_ROLES = new Set(["button", "link", "menuitem", "menuitemradio", "menuitemcheckbox", "radio", "checkbox", "tab", "switch", "slider", "spinbutton", "combobox", "searchbox", "textbox", "listbox", "option", "scrollbar"]);
  const DISABLED_ATTRIBUTES = new Set(["disabled", "readonly", "aria-disabled", "aria-readonly", "hidden", "inert"]);
  const ALWAYS_ACCEPTED_TAGS = new Set(["body", "div", "main", "article", "section", "nav", "header", "footer"]);
  const NEVER_ACCEPTED_TAGS = new Set(["script", "style", "link", "meta", "noscript", "template"]);
  const TEXT_CONTAINER_TAGS = new Set(["a", "button", "label", "option", "li", "p", "summary", "dt", "dd", "th", "td", "h1", "h2", "h3", "h4", "h5", "h6"]);
  // The text containers the read prints as a line built from the nodes kept under them (the
  // serializer's `proseLine`), not as a label of their own text.
  const LINE_TEXT_TAGS = new Set(["p", "dt", "dd", "h1", "h2", "h3", "h4", "h5", "h6"]);
  const EVENT_HANDLER_ATTRS = ["onclick", "onmousedown", "onmouseup", "ondblclick", "oncontextmenu", "onmouseenter", "onmouseleave", "onmouseover", "onmouseout", "onkeydown", "onkeyup", "onchange", "oninput", "onfocus", "onblur", "onpointerdown", "onpointerup", "onpointermove", "onpointerenter", "onpointerleave", "onpointerover", "onpointerout", "onpointercancel", "ontouchstart", "ontouchend", "ontouchmove", "ontouchcancel"];
  const DROPZONE_CLASS_HINTS = ["dropzone", "drop-zone", "file-drop", "file-upload", "upload-area", "drag-drop", "file-dropzone", "upload-zone", "drop-area"];
  const DRAG_EVENT_ATTRS = ["ondragover", "ondragenter", "ondragleave", "ondrop"];

  function truncateText(text, maxLength = 3000) {
    const length = text?.length || 0;
    if (length <= maxLength) return text || "";
    {
      const hidden = length - maxLength;
      if (hidden > 100) {
        const marker = `... [content truncated, ${hidden} chars hidden] ...`;
        const budget = maxLength - marker.length;
        const headLength = Math.floor(budget / 2);
        const tailLength = budget - headLength;
        const head = text?.substring(0, headLength) || "";
        const tail = text?.substring(length - tailLength) || "";
        return `${head}${marker}${tail}`;
      } else return text || "";
    }
  }

  function findDescendantAriaLabel(element) {
    if (!element || !element.children || element.children.length === 0 || element.children.length > 30) return null;
    const queue = Array.from(element.children);
    for (let i = 0; i < queue.length; i++) {
      const child = queue[i];
      const label = child.getAttribute("aria-label");
      if (label && label.trim()) return label.trim();
      const grandChildren = child.children;
      if (grandChildren && grandChildren.length)
        for (let j = 0; j < grandChildren.length; j++) queue.push(grandChildren[j]);
    }
    return null;
  }

  // THE NAME THE PAGE ALREADY GAVE THIS CONTROL. A form control has no text of its own, so
  // `interactiveLabel` finds nothing for it and the serializer renders a bare `input()`; the
  // control's `<label>` is emitted as its own line instead, leaving the model to pair the two by
  // position. Measured on WebArena run 33868469638: across 371 Magento admin observations, 564
  // unnamed `input()` against 1,159 named ones and 1,956 labels standing on their own line -- one
  // guess per label, every read.
  //
  // Postmill's submit form is what that guessing costs. Its labels FOLLOW their controls (a CSS
  // ordering choice), so on tasks 647/649 the model typed the title into `#submission_url` and the
  // body into `#submission_title`, left the required title empty, and every submit was refused --
  // 337 refusal notes naming `submission[title]`, and nothing ever posted.
  //
  // Resolution order is the accessible-name order the HTML spec already defines: an explicit
  // `label[for=id]`, then a `<label>` wrapping the control, then `aria-labelledby`. Written into
  // `aria-label` so ONE assignment fixes every consumer -- `input("Title")`, `findByText`, the
  // click receipts -- rather than teaching each of them the lookup.
  function findAssociatedLabelText(element) {
    if (!element) return null;
    const clean = (raw) => {
      const text = (raw || "").replace(/\s+/g, " ").trim();
      return text ? text : null;
    };
    try {
      // `element.labels` IS the association the HTML spec defines: it covers an explicit
      // `label[for=id]` AND a `<label>` wrapping the control, in one property, with no id
      // escaping and no document query of our own. Undefined on anything that cannot be
      // labelled, which the guard treats as "no name".
      const own = element.labels;
      if (own && own.length) {
        for (let i = 0; i < own.length; i++) {
          const text = clean(own[i].textContent);
          if (text) return text;
        }
      }
      const referenced = element.getAttribute ? element.getAttribute("aria-labelledby") : null;
      if (referenced) {
        const parts = [];
        const tokens = referenced.split(/\s+/);
        for (let i = 0; i < tokens.length; i++) {
          if (!tokens[i]) continue;
          const target = element.ownerDocument.getElementById(tokens[i]);
          const text = target && clean(target.textContent);
          if (text) parts.push(text);
        }
        if (parts.length) return clean(parts.join(" "));
      }
    } catch (e) {}
    return null;
  }

  // A LABEL WHOSE FIELD'S LINE SAYS NONE OF ITS WORDS, shown: a list box the page gave no name of
  // its own, whose line names its choice ("select"), or a button inside the label, whose line is
  // its own text or name, or which prints no line ("button"). Null for any other field, which its
  // label's words name -- a button with neither too (an icon alone, a title alone) that the walk
  // prints (`printsAsControl`): it names it by the label's text (`findAssociatedLabelText`), and
  // its line says the label's words. `wrapped`: only a field inside the label.
  function fieldApartOf(label, wrapped) {
    const control = label && label.control;
    if (!control || !isElementVisible(control)) return null;
    const inside = label.contains(control);
    if (wrapped && !inside) return null;
    const tag = control.tagName.toLowerCase();
    if (tag === "button") {
      if (!inside) return null;
      const words = (label.textContent || "").replace(/\s+/g, " ").trim();
      const namedByLabel = !control.getAttribute("aria-label") && !control.textContent && !!words
        && findAssociatedLabelText(control) === words && printsAsControl(control);
      return namedByLabel ? null : "button";
    }
    if (tag !== "select") return null;
    return !control.getAttribute("aria-label") && !control.getAttribute("aria-labelledby") ? "select" : null;
  }

  // Whether a label's field takes the label's words for its name, and the walk prints it as a
  // control (`printsAsControl`): the field's line says them (`aloha-field` `named`). Never one whose
  // line says none of them (`fieldApartOf`).
  function namesItsField(label) {
    const control = label && label.control;
    if (!control || !isElementVisible(control) || fieldApartOf(label, false)) return false;
    const words = (label.textContent || "").replace(/\s+/g, " ").trim();
    const unnamed = !control.getAttribute("aria-label") && !control.getAttribute("aria-labelledby");
    return control.tagName.toLowerCase() !== "select" && unnamed && !control.textContent && !!words
      && findAssociatedLabelText(control) === words && printsAsControl(control);
  }

  // Whether the line of a label's field says `text`, the label's one text, in the field's name: the
  // name the page gave the field (`aria-label`), or for a field of no text of its own the text of
  // its label (`findAssociatedLabelText`), which names it before an `aria-labelledby` does. A list
  // box's line names its choice, never itself.
  function fieldLineSays(label, text) {
    const control = label && label.control;
    if (!control || !isElementVisible(control) || isSelectElement(control) || !printsAsControl(control)) return false;
    const name = control.getAttribute("aria-label") || (control.textContent ? "" : findAssociatedLabelText(control) || "");
    const wordsOf = (value) => value.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(Boolean);
    const said = wordsOf(name), own = wordsOf(text || "");
    for (let start = 0; own.length && start + own.length <= said.length; start++) {
      if (own.every((word, k) => said[start + k] === word)) return true;
    }
    return false;
  }

  // Whether the walk prints a label's field as a control, by its name: a form field always (the
  // walk's `isFormElement`), any other only when it is one (`isInteractive`), and only one the walk
  // reaches (`walkReaches`). A disabled, `aria-disabled` or inert button, a meter, a progress bar,
  // a field under an `aria-hidden` box print no line, and the label's words left to their name
  // printed nowhere.
  function printsAsControl(control) {
    return walkReaches(control) && (isTextInput(control) || isMultilineInput(control) || isSelectElement(control)
      || isFileInputLike(control) || isInteractive(control));
  }

  // Whether the walk reaches an element: neither it nor an element it stands under is one the walk
  // leaves out with all it holds (`isElementAccepted`, `aria-hidden`), through the shadow roots on
  // the way.
  function walkReaches(element) {
    for (let at = element; at; at = at.parentNode || at.host) {
      if (at.nodeType !== Node.ELEMENT_NODE) continue;
      if (!isElementAccepted(at) || at.getAttribute("aria-hidden") === "true") return false;
    }
    return true;
  }

  function getElementData(element) {
    if (!element) return null;
    if (caches.elementData.has(element)) return caches.elementData.get(element) || null;
    const rect = element.getBoundingClientRect();
    const style = window.getComputedStyle(element);
    const el = element;
    const data = {
      rect,
      style,
      offsetWidth: el.offsetWidth || 0,
      offsetHeight: el.offsetHeight || 0,
      isVisible:
        (el.offsetWidth || 0) > 0 &&
        (el.offsetHeight || 0) > 0 &&
        style.visibility !== "hidden" &&
        style.display !== "none" &&
        element.getAttribute("aria-hidden") !== "true",
      tagName: element.tagName ? element.tagName.toLowerCase() : null
    };
    caches.elementData.set(element, data);
    return data;
  }

  function getBoundingRect(element) {
    const data = getElementData(element);
    return data ? data.rect : null;
  }

  function getComputedStyleCached(element) {
    const data = getElementData(element);
    return data ? data.style : null;
  }

  const nodeMap = {};
  // Document order, kept apart from nodeMap because `for...in` does not preserve it: an
  // aloha-id whose hex happens to be all digits ("38397819") is a canonical array index,
  // and JS enumerates those first and numerically ascending, ahead of every other key.
  // The read's element order IS the page's structure, so hoisting ~2% of refs to the top
  // of every read silently mis-describes the page.
  const orderedIds = [];
  const takenAlohaIds = new Set();

  // THE ONLY PLACE AN ALOHA-ID COMES FROM. Read `identity` top to bottom; the first rung
  // that answers is what gets hashed:
  //   1. a name the page's authors declared (#id, [data-testid]) — survives a re-render
  //      that moves the element among its siblings;
  //   2. the element's position — frame/shadow scope + xpath. Survives a walk of an
  //      unchanged page, and changes when the element moves.
  // Same input, same id, on every walk. That is what lets an id from an earlier read still
  // address the same element, and what lets the stuck-loop guard see a repeated click as a
  // repeat instead of as a new action. It is not free: e364d24 measured this observation at
  // 2534 tokens against 2316 for the base36 walk counter it replaced, so a /f/books read
  // costs +218 tokens (+9.4%) every step. A loop that ends at round three pays that back.
  // The body's id was the constant hashString("|/body") on every page and every tab, on the
  // reasoning that an id need only be unique within its walk and resolvable within its page
  // (an iframe's body is never walked as a body). `documentGeneration` below retires that: the
  // page an id was minted for is now part of it, because "resolvable within its page" is not a
  // property the CALLER can check and it was being asked to.
  // Memoised on the descriptor because the highlight labels a node sixty lines before the
  // walk registers it; one memo is what lets both read one id without reordering the walk.
  // WHICH DOCUMENT these ids belong to. The identity above names a position and a frame, and
  // nothing in it names the page: `/forums` and `/submit/dataisbeautiful` both hash
  // `|/body/div[1]/a[2]` to the same string. Two consequences, both measured on WebArena run
  // 33843492855 (672 `not found` errors over 22 of 33 traces; those traces averaged 167 steps
  // against 57 for the rest):
  //   * an id minted on the previous page is INDISTINGUISHABLE from one minted for this page,
  //     so where the xpath happens to exist here too the click lands on a different element
  //     and nothing reports it;
  //   * where it does not exist, `not found` is the whole of what the caller learns, which
  //     reads like a typo and invites the blind retry those step counts are made of.
  // The generation prefix closes both: ids from another document can no longer collide with
  // this one's, and `requireElement` can say an id belongs to a previous render instead of
  // merely failing to find it. Memoised on `window`, so every walk of THIS document agrees and
  // the stability across re-walks documented above is unchanged; a navigation or a reload
  // builds a new window, hence a new generation, which is exactly when old ids stop meaning
  // anything. With no window — the JSContext the derivation tests run in — there is no document
  // to scope to and the bare hash is kept. The post-action fingerprint (`PageBridge.swift`)
  // reads the same `__alohaDocGeneration`, which until now was never seeded.
  // A SAME-DOCUMENT NAVIGATION IS A NEW PAGE TOO. pushState, a hash route, an SPA transition:
  // `window` survives all of them, so a generation memoised on `window` alone would outlive the
  // document it was minted for and an id from the old route would resolve on the new one. The
  // href the generation was minted for rides along; when the page's href no longer matches it,
  // the generation rotates. Hash included: on a hash-routed app `#/cart` and `#/checkout` are
  // different pages with different elements at the same positions.
  function documentGeneration() {
    try {
      if (typeof window === "undefined" || !window) return "";
      const here = String((window.location && window.location.href) || "");
      if (!window.__alohaDocGeneration || window.__alohaDocGenerationHref !== here) {
        const seed = here + "|" + Date.now() + "|" + Math.random();
        window.__alohaDocGeneration = hashString(seed).slice(0, 4);
        window.__alohaDocGenerationHref = here;
      }
      return String(window.__alohaDocGeneration || "");
    } catch (e) {
      return "";
    }
  }

  function alohaIdFor(descriptor, element) {
    if (descriptor.alohaId) return descriptor.alohaId;
    const identity = scopeKey(descriptor.contextPath) + (authoredIdentity(element) || descriptor.xpath);
    const generation = documentGeneration();
    const hashed = hashString(identity);
    return (descriptor.alohaId = uniqueAlohaId(generation ? `${generation}-${hashed}` : hashed));
  }

  // What the page says this element IS, when it says anything durable. getAttribute("id"),
  // not element.id: HTMLFormElement's named getter shadows the property, so
  // <form><input name="id"></form> makes form.id return the input, not a string.
  function authoredIdentity(element) {
    if (!element || !element.getAttribute) return null;
    const authored = element.getAttribute("id");
    if (authored && !looksGenerated(authored)) return `#${authored}`;
    const testId = element.getAttribute("data-testid") || element.getAttribute("data-test");
    return testId && !looksGenerated(testId) ? `@${testId}` : null;
  }

  // Refuse a name the framework minted this render. #ember1234, #mui-5 and #radix-:r1: are
  // renumbered on remount, so hashing one would make the id LESS stable than the position it
  // replaced — on exactly the pages this change exists for.
  // KNOWN CEILING: two regexes, not a framework list. Widen if real ids start churning between walks.
  function looksGenerated(value) {
    return !/^[A-Za-z][\w-]*$/.test(value) || /\d{3,}$/.test(value) || /[-_]\d+$/.test(value);
  }

  // Which document the identity is relative to. Without it these are exact-string duplicates,
  // not unlucky hash collisions: iframe children are walked with parentXPath "/body" — the
  // same literal the top document uses — with the iframe's own <body> skipped, and a shadow
  // child is walked with its host's own xpath, the same path its light siblings get. A
  // duplicate does not merely leave two elements matching [aloha-id="…"]; nodeMap[id] hands
  // the map to the later node and re-parents the earlier one's children onto it.
  function scopeKey(contextPath) {
    return (contextPath || []).map((s) => s.selector || `shadow${s.index}`).join(">") + "|";
  }

  // hashString is 32 bits, Math.abs-folded, over inputs that share long prefixes, and duplicate
  // #id attributes are legal in practice. An undetected collision hands nodeMap to the later
  // node while querySelector hands the click to the earlier one. "-", never "." (aloha.click
  // splits an id on its last dot for a select-option index) and never "," (get_text splits a
  // batch of ids on commas).
  function uniqueAlohaId(base) {
    let id = base;
    for (let n = 2; takenAlohaIds.has(id); n++) id = `${base}-${n}`;
    takenAlohaIds.add(id);
    return id;
  }

  function clearStaleAlohaIds(root) {
    if (!root || !root.querySelectorAll) return;
    for (const stale of root.querySelectorAll("[aloha-id]")) stale.removeAttribute("aloha-id");
    for (const host of root.querySelectorAll("*")) {
      if (host.shadowRoot) clearStaleAlohaIds(host.shadowRoot);
    }
    for (const frame of root.querySelectorAll("iframe")) {
      try { if (frame.contentDocument) clearStaleAlohaIds(frame.contentDocument); } catch (e) {}
    }
  }

  function hashString(input) {
    let hash = 0;
    for (let i = 0; i < input.length; i++) hash = ((hash << 5) - hash + input.charCodeAt(i)) | 0;
    return `${Math.abs(hash).toString(16).slice(0, 10)}`;
  }

  const OVERLAY_ROOT_ID = "alohajet-highlight-container";
  const highlightedElements = new Set();
  let scrollListenersAttached = false;
  let updateScheduled = false;

  function attachScrollListeners() {
    if (scrollListenersAttached) return;
    scrollListenersAttached = true;
    const onChange = () => scheduleHighlightUpdate();
    window.addEventListener("scroll", onChange, true);
    window.addEventListener("resize", onChange);
  }

  function scheduleHighlightUpdate() {
    if (!updateScheduled) {
      updateScheduled = true;
      requestAnimationFrame(() => {
        updateScheduled = false;
        updateAllHighlights();
      });
    }
  }

  function updateAllHighlights() {
    if (highlightedElements.size !== 0)
      for (const entry of highlightedElements) updateHighlightPosition(entry);
  }

  function updateHighlightPosition(entry) {
    const element = entry.element;
    if (!element || !element.isConnected) return;
    const rects = element.getClientRects();
    const offset = { x: 0, y: 0 };
    if (entry.parentIframe) {
      const iframeRect = entry.parentIframe.getBoundingClientRect();
      offset.x = iframeRect.left;
      offset.y = iframeRect.top;
    }
    for (let i = 0; i < entry.overlays.length; i++) {
      const overlay = entry.overlays[i];
      if (i < rects.length) {
        const rect = rects[i];
        const top = rect.top + offset.y;
        const left = rect.left + offset.x;
        overlay.element.style.top = `${top}px`;
        overlay.element.style.left = `${left}px`;
        overlay.element.style.width = `${rect.width}px`;
        overlay.element.style.height = `${rect.height}px`;
        overlay.element.style.display = rect.width === 0 || rect.height === 0 ? "none" : "block";
      } else overlay.element.style.display = "none";
    }
    const label = entry.label;
    if (label && rects.length > 0) {
      const rect = rects[0];
      const top = rect.top + offset.y;
      const left = rect.left + offset.x;
      let labelTop = top - entry.labelHeight - 2;
      let labelLeft = left + rect.width - entry.labelWidth - 2;
      if (labelTop < offset.y) {
        labelTop = top + 2;
        if (labelLeft < offset.x) labelLeft = left + 2;
        else if (labelLeft + entry.labelWidth > window.innerWidth) {
          labelLeft = window.innerWidth - entry.labelWidth - 2;
          labelLeft = Math.max(left + 2, labelLeft);
        }
      } else if (labelLeft < offset.x) labelLeft = offset.x;
      else if (labelLeft + entry.labelWidth > window.innerWidth) labelLeft = window.innerWidth - entry.labelWidth - 2;
      labelTop = Math.max(offset.y, labelTop);
      label.style.top = `${labelTop}px`;
      label.style.left = `${labelLeft}px`;
      label.style.display = "block";
    } else if (label) label.style.display = "none";
  }

  function isVisibleAndTop(element) {
    if (!element) return false;
    const inViewport = isInViewport(element, 0);
    const top = isTopElement(element);
    return inViewport && top;
  }

  function highlightElement(element, label, parentIframe = null) {
    if (!element) return false;
    const overlays = [];
    let labelEl = null;
    let labelWidth = 20;
    let labelHeight = 16;
    try {
      let container = document.getElementById(OVERLAY_ROOT_ID);
      if (!container) {
        container = document.createElement("div");
        container.id = OVERLAY_ROOT_ID;
        container.style.cssText =
          "position:fixed;pointer-events:none;top:0;left:0;width:100%;height:100%;z-index:2147483647;background-color:transparent";
        document.body.appendChild(container);
      }
      if (isVisibleAndTop(element) === false) return false;
      const rects = element.getClientRects();
      if (!rects || rects.length === 0) return false;
      const palette = ["#8B0000", "#4B0082", "#00008B"];
      const colorIndex = Math.floor(Math.random() * palette.length);
      const color = palette[colorIndex];
      const borderColor = color + "B1";
      const offset = { x: 0, y: 0 };
      if (parentIframe) {
        const iframeRect = parentIframe.getBoundingClientRect();
        offset.x = iframeRect.left;
        offset.y = iframeRect.top;
      }
      for (const rect of rects) {
        if (rect.width === 0 || rect.height === 0) continue;
        const overlay = document.createElement("div");
        overlay.style.position = "fixed";
        overlay.style.border = `1px solid ${borderColor}`;
        overlay.style.pointerEvents = "none";
        overlay.style.boxSizing = "border-box";
        const top = rect.top + offset.y;
        const left = rect.left + offset.x;
        overlay.style.top = `${top}px`;
        overlay.style.left = `${left}px`;
        overlay.style.width = `${rect.width}px`;
        overlay.style.height = `${rect.height}px`;
        container.appendChild(overlay);
        overlays.push({ element: overlay, initialRect: rect });
      }
      const firstRect = rects[0];
      labelEl = document.createElement("div");
      labelEl.className = "alohajet-highlight-label";
      labelEl.style.position = "fixed";
      labelEl.style.background = color;
      labelEl.style.color = "white";
      labelEl.style.fontWeight = "bold";
      labelEl.style.padding = "2px 3px";
      labelEl.style.borderRadius = "4px";
      labelEl.style.fontSize = "13px";
      labelEl.textContent = `${label}`;
      labelWidth = labelEl.offsetWidth > 0 ? labelEl.offsetWidth : labelWidth;
      labelHeight = labelEl.offsetHeight > 0 ? labelEl.offsetHeight : labelHeight;
      const firstTop = firstRect.top + offset.y;
      const firstLeft = firstRect.left + offset.x;
      let labelTop = firstTop - labelHeight - 2;
      let labelLeft = firstLeft + firstRect.width - labelWidth - 2;
      if (labelTop < offset.y) {
        labelTop = firstTop + 2;
        if (labelLeft < offset.x) labelLeft = firstLeft + 2;
        else if (labelLeft + labelWidth > window.innerWidth) {
          labelLeft = window.innerWidth - labelWidth + 4;
          labelLeft = Math.max(firstLeft + 2, labelLeft);
        }
      } else if (labelLeft < offset.x) labelLeft = offset.x;
      else if (labelLeft + labelWidth > window.innerWidth) labelLeft = window.innerWidth - labelWidth - 2;
      labelTop = Math.max(offset.y, labelTop);
      labelEl.style.top = `${labelTop}px`;
      labelEl.style.left = `${labelLeft}px`;
      container.appendChild(labelEl);
      const entry = {
        element,
        parentIframe,
        overlays,
        label: labelEl,
        labelWidth,
        labelHeight
      };
      highlightedElements.add(entry);
      attachScrollListeners();
      scheduleHighlightUpdate();
      return true;
    } finally {
    }
  }

  function getSiblingIndex(element) {
    const parent = element.parentElement;
    if (!parent) return 0;
    const tagName = element.tagName;
    let count = 0;
    let indexOfElement = 0;
    let sibling = parent.firstElementChild;
    for (; sibling; ) {
      if (sibling.tagName === tagName && sibling.id !== OVERLAY_ROOT_ID) {
        count++;
        if (sibling === element) indexOfElement = count;
      }
      sibling = sibling.nextElementSibling;
    }
    return count <= 1 ? 0 : indexOfElement;
  }

  function hasVisibleTextRect(textNode) {
    try {
      const range = document.createRange();
      range.selectNodeContents(textNode);
      const rects = range.getClientRects();
      if (!rects || rects.length === 0) return false;
      let hasVisibleRect = false;
      for (let i = 0; i < rects.length; i++) {
        const rect = rects[i];
        if (rect.width > 0 && rect.height > 0) {
          hasVisibleRect = true;
          break;
        }
      }
      if (!hasVisibleRect) return false;
      const parent = textNode.parentElement;
      if (!parent) return false;
      const style = getComputedStyleCached(parent);
      return style ? style.display !== "none" && style.visibility !== "hidden" && parseFloat(style.opacity) > 0 : false;
    } catch {
      return false;
    }
  }

  function isElementAccepted(element) {
    if (!element || !element.tagName) return false;
    const tag = element.tagName.toLowerCase();
    return ALWAYS_ACCEPTED_TAGS.has(tag) ? true : !NEVER_ACCEPTED_TAGS.has(tag);
  }

  function isElementVisible(element) {
    if (!element) return false;
    if (caches.elementVisibility.has(element)) return caches.elementVisibility.get(element);
    const data = getElementData(element);
    const visible = data ? data.isVisible : false;
    caches.elementVisibility.set(element, visible);
    return visible;
  }

  function isInteractive(element) {
    if (!element || element.nodeType !== Node.ELEMENT_NODE) return false;
    if (interactiveCache.has(element)) return !!interactiveCache.get(element);
    const disabledCursors = DISABLED_CURSORS;

    function hasInteractiveCursor(el) {
      if (el.tagName.toLowerCase() === "html") return false;
      const style = getComputedStyleCached(el);
      return style ? INTERACTIVE_CURSORS.has(style.cursor) : false;
    }

    const cursorIsInteractive = hasInteractiveCursor(element);
    const tag = element.tagName.toLowerCase();
    const interactiveTags = INTERACTIVE_TAGS;

    function hasInteractiveAncestor(el) {
      try {
        let ancestor = el.parentElement;
        let depth = 0;
        for (; ancestor && depth < 8; ) {
          const ancestorTag = ancestor.tagName ? ancestor.tagName.toLowerCase() : "";
          if (INTERACTIVE_TAGS.has(ancestorTag)) return true;
          const role = ancestor.getAttribute && ancestor.getAttribute("role");
          if (
            (role && INTERACTIVE_ROLES.has(role)) ||
            (ancestor.hasAttribute && ancestor.hasAttribute("onclick")) ||
            typeof ancestor.onclick == "function"
          )
            return true;
          ancestor = ancestor.parentElement;
          depth++;
        }
      } catch {}
      return false;
    }

    const style = getComputedStyleCached(element);
    if (interactiveTags.has(tag)) {
      for (const attr of DISABLED_ATTRIBUTES) {
        const value = element.getAttribute(attr);
        if (attr === "aria-disabled" || attr === "aria-readonly") {
          if (value === "true") return false;
        } else if (element.hasAttribute(attr)) return false;
      }
      const el = element;
      let disabled = false;
      let readOnly = false;
      if (tag === "input") {
        const input = element;
        disabled = input.disabled;
        readOnly = input.readOnly;
      } else if (tag === "textarea") {
        const textarea = element;
        disabled = textarea.disabled;
        readOnly = textarea.readOnly;
      } else if (tag === "button" || tag === "select") disabled = element.disabled;
      if (disabled || readOnly || el.inert) return false;
      if (tag === "a") {
        const role = element.getAttribute("role");
        const href = element.getAttribute("href");
        const tabindex = element.getAttribute("tabindex");
        const hasValidTabindex = tabindex !== null && !Number.isNaN(parseInt(tabindex, 10));
        if (href !== null || (role && (INTERACTIVE_ROLES.has(role) || role === "link" || role === "option")) || hasValidTabindex) {
          interactiveCache.set(element, true);
          return true;
        }
      }
      if (tag === "label") {
        const label = element;
        const control = label.control || (label.getAttribute("for") ? document.getElementById(label.getAttribute("for")) : null);
        if (control && control.tagName?.toLowerCase() === "input") {
          const inputType = (control.type || "").toLowerCase();
          if (inputType === "checkbox" || inputType === "radio") {
            const rects = element.getClientRects();
            if (rects && rects.length > 0) {
              for (const rect of rects)
                if (rect.width > 0 && rect.height > 0) {
                  interactiveCache.set(element, true);
                  return true;
                }
            }
          }
        }
      }
      // A details' summary toggles it whatever its cursor (the UA sheet gives it none): without
      // this an unstyled "Return policy" read as plain text with no id to open it by.
      return cursorIsInteractive ? true : tag === "input" || tag === "select" || tag === "textarea" || tag === "button" || isDetailsSummary(element);
    }
    const role = element.getAttribute("role");
    if (role === "switch" || role === "checkbox" || role === "radio")
      return !(
        element.getAttribute("aria-disabled") === "true" ||
        element.hasAttribute("disabled") ||
        (style && style.cursor === "not-allowed")
      );
    const ariaChecked = element.getAttribute("aria-checked");
    const ariaPressed = element.getAttribute("aria-pressed");
    if (ariaChecked !== null || ariaPressed !== null)
      return !(
        element.getAttribute("aria-disabled") === "true" ||
        element.hasAttribute("disabled") ||
        (style && style.cursor === "not-allowed")
      );
    if (style && (disabledCursors.has(style.cursor) || style.pointerEvents === "none" || parseFloat(style.opacity) < 0.3)) return false;
    if (
      element.classList &&
      (element.classList.contains("button") ||
        element.classList.contains("dropdown-toggle") ||
        element.classList.contains("toggle") ||
        element.classList.contains("switch") ||
        element.getAttribute("data-toggle") === "dropdown" ||
        element.getAttribute("aria-haspopup") === "true")
    ) {
      if (element.getAttribute("aria-disabled") === "true" || element.hasAttribute("disabled") || (style && style.cursor === "not-allowed"))
        return false;
      const tabindex = element.getAttribute("tabindex");
      const hasValidTabindex = tabindex !== null && !Number.isNaN(parseInt(tabindex, 10));
      return !!(cursorIsInteractive || hasValidTabindex);
    }
    if (interactiveTags.has(tag) || (role && INTERACTIVE_ROLES.has(role)) || isContentEditableHost(element))
      return !(element.getAttribute("aria-disabled") === "true" || (style && style.cursor === "not-allowed"));
    if (
      element.getAttribute("draggable") === "true" ||
      isFileInputLike(element) ||
      EVENT_HANDLER_ATTRS.some((attr) => (element.hasAttribute(attr) ? true : typeof element[attr] == "function"))
    )
      return true;
    if (hasInteractiveAncestor(element)) {
      const tabindex = element.getAttribute("tabindex");
      if (cursorIsInteractive) cursorOnlyInteractive.add(element);
      return !(tabindex !== null && !Number.isNaN(parseInt(tabindex, 10))) && !cursorIsInteractive ? false : cursorIsInteractive;
    }
    interactiveCache.set(element, false);
    return false;
  }

  // A CODE BLOCK IS READ ONCE, AS ITSELF. A `<pre>` walked node by node came out one token per
  // line: every newline, indent and one-character token ("(", ":", "=") between the highlighter's
  // spans was dropped, a `# comment` read as a heading, a longer comment became a clickable label,
  // and each link in an RFC's contents split its line in three (py-typing: "(" 461 -> 83 on the
  // page). So the outermost visible `<pre>` is read here, as the page shows it, into segments: its
  // text exactly as written (nothing trimmed, nothing collapsed), and a `{id, t}` for every
  // control inside it, which the read prints in place in its line with its id. The serializer
  // prints the whole as one fenced block (`preformattedBlock` in DomSerializer.swift).
  //
  // ONLY WHEN THE CALLER ASKS (`CODE_BLOCKS`). A serializer that does not print `preformatted`
  // would lose every `<pre>`'s text, so with it off no `<pre>` prints as a code block
  // (`printsAsCodeBlock`), no element holds one (`holdsVisiblePre`), and every step below that
  // reads, keeps or drops a node for a block is passed by: the walk is the one before blocks.
  //
  // What is read mirrors what is shown, as `innerText` has it: a subtree marked `aria-hidden` or
  // `hidden`, or `display: none`, is skipped (a line-number gutter is usually the first), and so
  // is an icon's `<svg>`; a text counts when its parent is rendered and not `visibility: hidden`
  // (a newline has no box of its own to measure); `<br>` and an element laid out as a block, a
  // flex or grid box, a list item or a table row start a new line (Docusaurus and Hugo give each
  // code line its own box); a shadow root is read where it shows, through its slots. Not an item
  // of a row (`placeInRow`), which the page lays out beside the one before it. An image shown
  // reads as its alt text, which innerText leaves out but every other line of the read keeps.
  //
  // A CONTROL is an interactive element inside the block: a link, a button, a field, an element
  // with a widget role, or any other one whose text stays on one line. An interactive or
  // scrollable element whose text runs over several lines -- `<code tabindex=0>` scrolling the
  // whole listing, a clickable region of lines -- is a box the code sits in, not a control: it is
  // read through like any other element, and keeps its id on a line above the fence.
  const PRE_LINE_DISPLAYS = new Set(["block", "flex", "grid", "list-item", "table", "flow-root", "table-row",
    "table-row-group", "table-header-group", "table-footer-group", "table-caption"]);
  // The boxes that lay out nothing for a text of blanks alone right in them, whatever its
  // `white-space`: a flex or grid box, and a table and its parts but the cell and the caption.
  const NO_BLANK_TEXT_DISPLAYS = new Set(["flex", "inline-flex", "grid", "inline-grid", "table", "inline-table",
    "table-row-group", "table-header-group", "table-footer-group", "table-row", "table-column-group", "table-column"]);
  const PRE_CONTROL_TAGS = new Set(["a", "button", "input", "select", "textarea", "summary", "label", "option"]);
  const PRE_FIELD_TAGS = new Set(["input", "select", "textarea"]);

  // Where an item of a box that lays its items out side by side -- a flex row, a grid of more
  // than one column -- sits: "first" in the box, which starts or ends no line of its own;
  // "beside" the item before it, on the same row; "below" it, on a row a wrap or the grid's next
  // row starts. Null for an element of any other box. A flex or grid item is laid out as a block
  // whatever its display, so without this Chroma's line, `<span class="line" style="display:
  // flex"><span class="ln">1</span><span class="cl">package main</span>`, read as two lines (as
  // innerText reads it): every number on a line of its own, above its code.
  function placeInRow(el, style) {
    if (style.position === "absolute" || style.position === "fixed") return null;
    const parent = el.assignedSlot ? el.assignedSlot.parentElement : el.parentElement || (el.parentNode && el.parentNode.host);
    const box = parent ? getComputedStyleCached(parent) : null;
    if (!box) return null;
    const flexRow = (box.display === "flex" || box.display === "inline-flex") && !String(box.flexDirection).startsWith("column");
    const gridRow = (box.display === "grid" || box.display === "inline-grid")
      && String(box.gridTemplateColumns || "").replace(/\[[^\]]*\]/g, " ").trim().split(/\s+/).length > 1;
    if (!flexRow && !gridRow) return null;
    let before = el.previousElementSibling;
    for (; before; before = before.previousElementSibling) {
      const shown = getComputedStyleCached(before);
      if (shown && shown.display !== "none" && shown.position !== "absolute" && shown.position !== "fixed") break;
    }
    if (!before) return "first";
    // The read goes on after the last line of an item over several lines, which the page has
    // below the row's top: an item beside it (a copy button by a listing) is a line of its own.
    if (/\n[^]/.test(before.textContent || "")) return null;
    const rect = getBoundingRect(el);
    const prior = getBoundingRect(before);
    if (!rect || !prior) return null;
    return prior.height === 0 || rect.top < prior.bottom - 0.5 ? "beside" : "below";
  }

  // Whether the read keeps an element on its own, with its id: the serializer's
  // `nodeIsKeptInteractive` -- highlighted and on top (its own click handler or tab stop), or
  // actionable under a cover (a cookie bar, a dialog), or a scroll box.
  function keptOnItsOwn(walked) {
    if (walked.isHighlighted && walked.isTopElement) return true;
    return !!walked.isVisible && !!((walked.__occluderEl && walked.isInteractive) || walked.scroll);
  }

  // Inside a control (`nested`) only a control by its tag or role is one, or an element the read
  // keeps on its own (`keptOnItsOwn`), which prints its words in its own brackets after the
  // control's. Any other element there takes the control's pointer cursor, which the walk counts
  // as interactive -- the `<code>` of `<a><code>helper_fn</code>()</a>` is the link's words. So
  // is a `<code>` the read keeps (a tab stop, a test id): it never prints a line of its own
  // (`emitInViewportElement`), so read apart its words only moved past the link's bracket.
  function isPreControl(element, walked, nested) {
    if (!walked) return false;
    const tag = element.tagName.toLowerCase();
    if (tag === "iframe" || (nested && tag === "code")) return false;
    if (walked.isInteractive) {
      if (PRE_CONTROL_TAGS.has(tag)) return true;
      const role = (element.getAttribute("role") || "").trim().toLowerCase();
      if (role && INTERACTIVE_ROLES.has(role)) return true;
    }
    if (nested) return keptOnItsOwn(walked);
    return !!walked.isInteractive && !(element.textContent || "").includes("\n");
  }

  function preformattedSegmentsOf(pre) {
    // `out.atLineStart`: whether what was read so far ends a line, so a block box adds a break
    // only where there is none. `out.segments` is null inside a control: its words are its text.
    const put = (out, text) => {
      if (!text) return;
      out.text += text;
      out.atLineStart = text.endsWith("\n");
    };
    const breakLine = (out) => {
      if (!out.atLineStart) put(out, "\n");
    };
    // The gap between two items of a row: a space, unless a blank already ends what was read.
    const endsBlank = (out) => {
      const last = out.text || (out.segments.length ? out.segments[out.segments.length - 1] : "");
      const text = typeof last === "string" ? last : last.t;
      return !text || /\s$/.test(text);
    };
    const space = (out) => {
      if (!endsBlank(out)) put(out, " ");
    };
    // Whether a table cell comes after another of its row, one the read shows: innerText puts a
    // tab between the two.
    const followsCell = (el) => {
      for (let before = el.previousElementSibling; before; before = before.previousElementSibling) {
        if (before.getAttribute("aria-hidden") === "true" || before.hasAttribute("hidden")) continue;
        const shown = getComputedStyleCached(before);
        if (shown && shown.display !== "none") return shown.display === "table-cell";
      }
      return false;
    };
    // What an element shows, in order: a shadow root's nodes when it has one (the light children
    // show only through its slots), and a slot's assigned nodes, or its fallback when it has none.
    // A slot's nodes are read only when they are the block's own: a `<pre>` inside a shadow root
    // whose code comes from the host's light children is left to the walker, which prints them.
    // Own as the page composes it, through shadow roots: a slot two shadow roots down shows the
    // light child of a host that sits in the block, which `pre.contains` does not see.
    const insidePre = (node) => {
      for (let at = node; at; at = at.parentNode || at.host) if (at === pre) return true;
      return false;
    };
    const shownChildren = (el, tag) => {
      if (el.shadowRoot) return el.shadowRoot.childNodes;
      if (tag === "slot" && typeof el.assignedNodes === "function") {
        const assigned = el.assignedNodes({ flatten: true });
        if (assigned.length) return assigned.filter(insidePre);
      }
      return el.childNodes;
    };
    function read(node, out) {
      if (node.nodeType === Node.TEXT_NODE) {
        // Its parent's box decides, or the shadow host's for a text at the top of a shadow root.
        // Opacity does not: innerText keeps a faded text, and it is not inherited, so asking the
        // parent alone dropped a faded span's words but kept those of a `<b>` inside it.
        const parent = node.parentElement || (node.parentNode && node.parentNode.host) || null;
        const style = parent ? getComputedStyleCached(parent) : null;
        if (!style || style.visibility === "hidden" || style.visibility === "collapse") return;
        // Blanks alone right in a flex or grid box, or in a table, a row or a row group, are none
        // of its items: the page lays out nothing for them, `white-space: pre` or not (a line
        // break between a line's number and its code split the line in two, and in a table put
        // every cell on a line of its own).
        const text = node.textContent || "";
        if (NO_BLANK_TEXT_DISPLAYS.has(style.display) && /^[ \t\n\r\f]*$/.test(text)) return;
        put(out, text);
        return;
      }
      if (node.nodeType !== Node.ELEMENT_NODE) return;
      const el = node;
      const tag = el.tagName ? el.tagName.toLowerCase() : "";
      if (NEVER_ACCEPTED_TAGS.has(tag) || tag === "svg" || el.getAttribute("aria-hidden") === "true" || el.hasAttribute("hidden")) return;
      const style = getComputedStyleCached(el);
      if (!style || style.display === "none") return;
      if (tag === "br") {
        put(out, "\n");
        return;
      }
      // The cells of a row share its line, a tab between two (`tc_1\ttc_2`, not `tc_1tc_2`),
      // unless a blank already ends what was read.
      if (out.segments && style.display === "table-cell" && followsCell(el) && !endsBlank(out)) put(out, "\t");
      // Inside a control only its words count: its line breaks are its own newlines and `<br>`s.
      // A box laid out as a line of its own -- a block, and so also one taken out of the flow by
      // `position: absolute` or a float, which the browser lays out as a block -- starts and ends a
      // line, a control as much as any other element: a link per code line, a copy button placed
      // in the block's corner.
      // An item of a row breaks no line: one beside the item before it takes a space, one on a
      // row below starts a line, and the row's own box ends it.
      const lineBox = !!out.segments && PRE_LINE_DISPLAYS.has(style.display);
      const row = lineBox ? placeInRow(el, style) : null;
      const open = (out) => {
        if (row === "beside") space(out);
        else if (lineBox && row !== "first") breakLine(out);
      };
      const close = (out) => {
        if (lineBox && !row) breakLine(out);
      };
      // A control inside a control (a button in a link) is none of its words: it follows it, as
      // itself (`out.nested`), so its words print once, in its own brackets.
      if (out.segments || out.nested) {
        const id = el.getAttribute("aloha-id");
        const walked = id ? nodeMap[id] : null;
        if (isPreControl(el, walked, !!out.nested)) {
          // A field's text is its value, which the read prints its own way, or not at all.
          const control = { id, t: "" };
          const inner = { text: "", atLineStart: false, segments: null, nested: out.nested || [] };
          if (out.nested) out.nested.push(control);
          if (!PRE_FIELD_TAGS.has(tag)) for (const child of shownChildren(el, tag)) read(child, inner);
          control.t = inner.text;
          if (out.nested) return;
          open(out);
          if (out.text) out.segments.push(out.text);
          out.text = "";
          out.segments.push(control);
          for (const nested of inner.nested) {
            if (!endsBlank(out)) out.segments.push(" ");
            out.segments.push(nested);
          }
          const last = out.segments[out.segments.length - 1];
          out.atLineStart = typeof last !== "string" && last.t.endsWith("\n");
          close(out);
          return;
        }
      }
      open(out);
      // An image says its alt text in its place, as it does in a line of the page.
      if (tag === "img") {
        const alt = (el.getAttribute("alt") || "").trim();
        if (alt && style.visibility !== "hidden" && style.visibility !== "collapse") put(out, alt);
      }
      for (const child of shownChildren(el, tag)) read(child, out);
      close(out);
    }
    const out = { text: "", atLineStart: true, segments: [] };
    for (const child of pre.childNodes) read(child, out);
    if (out.text) out.segments.push(out.text);
    return out.segments;
  }

  // Whether a `<pre>` prints as a code block: the one test for it, so that the block the walk
  // reads (`preformatted`), the labels that leave its code out and the wrappers that are no label
  // for it are the same blocks. Visible, the outermost, and in no subtree the walk leaves out
  // (`aria-hidden`). An open dialog does not hide one: the read drops only the bare text nodes
  // of the page behind it, and its labels and lines still print, so a cookie bar or a chat
  // window marked as a dialog made every block on the page read as words, a comment as a heading.
  function printsAsCodeBlock(pre) {
    if (!CODE_BLOCKS) return false;
    if (codeBlockCache.has(pre)) return codeBlockCache.get(pre);
    let prints = isElementVisible(pre) && !(pre.parentElement && pre.parentElement.closest("pre"));
    for (let at = pre.parentNode; prints && at; at = at.parentNode || at.host)
      if (at.nodeType === Node.ELEMENT_NODE && at.getAttribute("aria-hidden") === "true") prints = false;
    codeBlockCache.set(pre, prints);
    return prints;
  }

  // Every element a code block in an open shadow root sits under, through the shadow roots on
  // the way, which a search of the element's own tree does not see: found once, when a read
  // first asks.
  let shadowBlockHolders = null;
  function holdsShadowBlock(element) {
    if (!shadowBlockHolders) {
      shadowBlockHolders = new Set();
      const visit = (root) => {
        for (const el of root.querySelectorAll("*")) {
          if (!el.shadowRoot) continue;
          for (const pre of el.shadowRoot.querySelectorAll("pre")) {
            if (!printsAsCodeBlock(pre)) continue;
            for (let at = pre.parentNode || pre.host; at && !shadowBlockHolders.has(at); at = at.parentNode || at.host)
              shadowBlockHolders.add(at);
          }
          visit(el.shadowRoot);
        }
      };
      try { visit(document); } catch {}
    }
    return shadowBlockHolders.has(element);
  }

  // Whether `element` holds a `<pre>` the read prints as a code block, in its own tree or in a
  // shadow root under it (`<x-copy role="button">` around a shadow `<pre>`): such an element is
  // a wrapper around the block, never a label for it.
  function holdsVisiblePre(element) {
    if (!CODE_BLOCKS) return false;
    try {
      const blocks = element.getElementsByTagName("pre");
      for (let i = 0; i < blocks.length; i++) if (printsAsCodeBlock(blocks[i])) return true;
      return holdsShadowBlock(element);
    } catch {}
    return false;
  }

  // INLINE CODE IS WORDS OF ITS LINE. A `<code>` in a sentence -- "defaults to <code>True</code>",
  // "Run <code>make</code> first" -- is read like an `<em>`: a label, a row's cell or an item that
  // left it out read "defaults to ." (py-typing's field table). Code in a `<pre>`, or a `<code>`
  // that keeps its line breaks, is a listing: no label's words, as every read had it. Nor is code
  // the page hides from the words around it (`aria-hidden`: an icon in a link's name).
  function isInlineCode(el) {
    if (el.closest && el.closest('[aria-hidden="true"]')) return false;
    for (let at = el.parentNode; at; at = at.parentNode || at.host)
      if (at.nodeType === Node.ELEMENT_NODE && at.tagName && at.tagName.toLowerCase() === "pre") return false;
    try {
      const ws = (getComputedStyleCached(el) || {}).whiteSpace || "";
      if (/^pre|break-spaces/.test(ws) && (el.textContent || "").includes("\n")) return false;
    } catch {}
    return true;
  }

  // PUNCTUATION THE PAGE SETS AGAINST A WORD TAKES NO SPACE BESIDE IT. An element's text is its
  // texts joined with a space, so `The theme, <code>light</code> or <code>dark</code>.` read
  // "light or dark ." in a cell, an item, a label or a link's name, and a footnote's
  // `[<span>6</span>]` read "[ 6 ]". Whether `textNode` opens with punctuation that closes (".",
  // ")") or `previous`, the text before it under `root`, ends with a bracket that opens, and the
  // page sets the two side by side: nothing between them but the edges of inline boxes -- no white
  // space, no line break, no block, and no text the read leaves out (a link the text of a label
  // skips). A space the page has stays.
  const CLINGING_START = /^[.,;:!?)\]}%\u2019\u201D\u00BB]/;
  const OPENING_END = /[(\[{\u2018\u201C\u00AB]$/;
  function setAgainst(textNode, previous, root) {
    const text = textNode.textContent || "", prior = previous.textContent || "";
    if (/^\s/.test(text) || /\s$/.test(prior) || !(CLINGING_START.test(text) || OPENING_END.test(prior))) return false;
    const inline = (el) => {
      const display = (getComputedStyleCached(el) || {}).display || "inline";
      return display.startsWith("inline") || display === "contents";
    };
    let at = textNode;
    while (!at.previousSibling) {
      at = at.parentNode;
      if (!at || at === root || at.nodeType !== Node.ELEMENT_NODE || !inline(at)) return false;
    }
    let before = at.previousSibling;
    while (before !== previous) {
      if (!before || before.nodeType !== Node.ELEMENT_NODE || !inline(before)) return false;
      before = before.lastChild;
    }
    return true;
  }

  // Whether `textNode` ends with a bracket or a quote that opens and the page sets the text after
  // it right against it (`setAgainst`, the other way): nothing between them but the edges of
  // inline boxes. A line built from the nodes under an element (`proseLine`) takes no space after
  // it then (`aloha-opens`): `<h2>Head (<code>x</code>).</h2>` read "## Head ( x).". A space the
  // page has stays: `( <code>x</code> )`, and a token of code beside a text node of white space.
  function opensAgainstNext(textNode) {
    const text = textNode.textContent || "";
    if (/\s$/.test(text) || !OPENING_END.test(text)) return false;
    const inline = (el) => {
      const display = (getComputedStyleCached(el) || {}).display || "inline";
      return display.startsWith("inline") || display === "contents";
    };
    let at = textNode;
    while (!at.nextSibling) {
      at = at.parentNode;
      if (!at || at.nodeType !== Node.ELEMENT_NODE || !inline(at)) return false;
    }
    let after = at.nextSibling;
    while (after && after.nodeType === Node.ELEMENT_NODE && inline(after)) after = after.firstChild;
    return !!after && after.nodeType === Node.TEXT_NODE && /^\S/.test(after.textContent || "");
  }

  // A CONTROL'S INNER WORDS ARE ITS NAME. An element inside a link takes the link's pointer
  // cursor, which `isInteractive` counts, and the name of the link left it out as a control of
  // its own: `<a>Read <b>more</b> here</a>` was "[Read here]", `<a>the <code>fetch</code> API</a>`
  // "[the API]". One that is interactive by nothing but that cursor, with no sign of a control
  // of its own (`hasInteractiveSignals`: a handler, a tab stop, a role, a test id), and that
  // shows in the line as words do -- inline, and shown -- is words. A block in it keeps out, as
  // before (a card's heading), and so does what the page does not show: the `<p role="tooltip">`
  // of a closed `<details>`, which has boxes but no pixels. Nor what the page hides from a
  // control's name (`aria-hidden`): an icon font's ligature, `<span aria-hidden>arrow_forward</span>
  // Next`, is a glyph on the page, and the link stays "[Next]".
  function isWordsOfControl(el) {
    if (!cursorOnlyInteractive.has(el) || hasInteractiveSignals(el)) return false;
    if (el.closest && el.closest('[aria-hidden="true"]')) return false;
    const style = getComputedStyleCached(el) || {};
    const display = style.display || "inline";
    if (!(display.startsWith("inline") || display === "contents")) return false;
    if (style.visibility === "hidden" || style.visibility === "collapse") return false;
    try {
      if (typeof el.checkVisibility === "function" && !el.checkVisibility({ visibilityProperty: true })) return false;
    } catch {}
    return true;
  }

  // THE PARTS OF AN ELEMENT'S TEXT IT KEEPS (`getComprehensiveText`). Different collectors (direct
  // text nodes, getFirstDescendantText, aria) can each add a text where one is a SUBSTRING of
  // another — e.g. the direct text "Submitted by" plus the first-descendant text "Submitted by
  // t3_… 3 years ago". The exact-match `seen` set misses that overlap, so the join reads
  // "Submitted by Submitted by t3_…". Drop any part fully contained in a longer part; the longer
  // one already carries it.
  // With the words a plain read leaves out (`newWords`), a part can say another's words in other
  // marks: a link's title "Iterating over `Option`" and its text "Iterating over
  // <code>Option</code>", which read "Iterating over" alone before and was dropped as a
  // substring. A part whose words, side by side, another part says goes too -- of two that say
  // the same, the later. So does one that says the words of the element's text as a plain read
  // has it -- its whole text (`plainRead`), or the text under it alone (`plainUnder`,
  // `getFirstDescendantText`) beside a name the page gives it too (`aria-describedby`) -- which
  // another part says with words put in among them: a link's title "the API" beside its text
  // "the <code>fetch</code> API" named it "the API the fetch API". Beside such a name, with the
  // words under it in spans a plain read skips (spans that take the link's pointer cursor), the
  // plain read is that name, then the title: the title says the whole text past the name.
  function keptTextParts(parts, newWords, plainRead, plainUnder) {
    const wordsOf = (text) => text.toLowerCase().split(/[^\p{L}\p{N}_]+/u).filter(Boolean);
    const partWords = newWords ? parts.map(wordsOf) : [];
    const plainWords = newWords ? [wordsOf(plainRead || ""), wordsOf(plainUnder || "")] : [];
    const saysRun = (run, whole) => {
      for (let start = 0; start + run.length <= whole.length; start++) {
        let k = 0;
        while (k < run.length && whole[start + k] === run[k]) k++;
        if (k === run.length) return true;
      }
      return false;
    };
    const saysInOrder = (run, whole) => {
      let k = 0;
      for (const word of whole) if (k < run.length && word === run[k]) k++;
      return k === run.length;
    };
    return parts.filter(function (p, i) {
      const pl = p.toLowerCase();
      if (parts.some(function (q) { return q.length > p.length && q.toLowerCase().indexOf(pl) !== -1; })) return false;
      if (!newWords || partWords[i].length === 0) return true;
      const words = partWords[i];
      if (partWords.some(function (q, j) {
        return j !== i && (q.length > words.length || (q.length === words.length && j < i)) && saysRun(words, q);
      })) return false;
      const same = (a, b) => a.length === b.length && a.every(function (word, k) { return word === b[k]; });
      const isPlainRead = plainWords.some(function (plain) {
        if (same(words, plain)) return true;
        // The whole plain read past the parts before this one that open it: the names the page
        // gives the element.
        let rest = plain;
        for (let j = 0; j < i && rest.length > words.length; j++) {
          const q = partWords[j];
          if (q.length > 0 && q.length < rest.length && q.every(function (word, k) { return word === rest[k]; })) rest = rest.slice(q.length);
        }
        return same(words, rest);
      });
      return !(isPlainRead && partWords.some(function (q, j) { return j !== i && q.length > words.length && saysInOrder(words, q); }));
    });
  }

  // `plain`: the text as every read had it before inline code and a control's inner words
  // joined it (both left out).
  function getFirstDescendantText(element, plain = false) {
    if (!element || element.nodeType !== Node.ELEMENT_NODE) return "";
    const skipTags = new Set(["script", "style", "template", "noscript"]);
    const cache = plain ? plainDescendantTextCache : descendantTextCache;
    const cached = cache.get(element);
    if (cached !== void 0) return cached;
    const parts = [];
    let collectedLength = 0;
    const maxLength = 3000;
    const maxNodes = 2000;
    let visited = 0;
    let newWords = false;
    // The parts the page sets right after the text before them (`setAgainst`), and the text node
    // the last part came from, when it was the last part.
    const against = new Set();
    let lastText = null;
    let lastTextAt = -1;

    function visit(node) {
      if (!node || collectedLength >= maxLength || visited++ >= maxNodes) return;
      if (node.nodeType === Node.TEXT_NODE) {
        const textNode = node;
        const text = (textNode.textContent || "").trim();
        if (text && hasVisibleTextRect(textNode)) {
          if (!plain && lastText && lastTextAt === parts.length - 1 && setAgainst(textNode, lastText, element)) against.add(parts.length);
          parts.push(text);
          lastText = textNode;
          lastTextAt = parts.length - 1;
          collectedLength += text.length;
        }
        return;
      }
      if (node.nodeType !== Node.ELEMENT_NODE) return;
      const el = node;
      const tag = el.tagName ? el.tagName.toLowerCase() : "";
      if (skipTags.has(tag)) return;
      if (tag === "code") {
        if (plain || !isInlineCode(el)) return;
        newWords = true;
      }
      // A code block inside prints as itself (`preformattedSegmentsOf`): a wrapper's label, a
      // list item's or a cell's text, never carries it again. Only one that prints: the text of
      // a `<pre>` that prints no block (no width or no height, under `aria-hidden`) is read
      // where it was.
      if (tag === "pre" && el !== element && printsAsCodeBlock(el)) return;
      if (tag === "img") {
        const alt = el.getAttribute("alt");
        if (alt && alt.trim()) {
          parts.push(alt.trim());
          collectedLength += alt.length;
        }
        return;
      }
      if (tag === "svg") {
        const titleEl = el.querySelector("title");
        if (titleEl && titleEl.textContent) {
          const title = titleEl.textContent.trim();
          if (title) {
            parts.push(title);
            collectedLength += title.length;
          }
        }
        const ariaLabel = el.getAttribute("aria-label");
        if (ariaLabel && ariaLabel.trim()) {
          parts.push(ariaLabel.trim());
          collectedLength += ariaLabel.length;
        }
        return;
      }
      let expansion = "";
      if (el !== element && isInteractive(el)) {
        if (plain || !isWordsOfControl(el)) return;
        newWords = true;
        // An `<abbr>` in it reads as the page shows it, its expansion after it, as the line of
        // its own it prints reads (`abbreviationLine`): "v (View this template)".
        if (tag === "abbr") {
          const title = (el.getAttribute("title") || "").replace(/\s+/g, " ").trim();
          const shown = (el.textContent || "").replace(/\s+/g, " ").trim();
          if (title && shown && title.toLowerCase() !== shown.toLowerCase()) expansion = "(" + title + ")";
        }
      }
      const children = el.childNodes;
      for (let i = 0; i < children.length && collectedLength < maxLength; i++) visit(children[i]);
      if (expansion) {
        parts.push(expansion);
        collectedLength += expansion.length;
      }
    }

    visit(element);
    const result = parts.join(" ").replace(/\s+/g, " ").trim();
    cache.set(element, result);
    if (against.size && result.length <= SHOWN_TEXT_MAX) {
      const shown = parts.map((part, i) => (i > 0 && !against.has(i) ? " " : "") + part).join("").replace(/\s+/g, " ").trim();
      if (shown !== result) shownDescendantTextCache.set(element, shown);
    }
    if (newWords) holdsNewWords.add(element);
    if (newWords && (collectedLength >= maxLength || visited > maxNodes)) cutWithNewWords.add(element);
    return result;
  }

  // The element's text as every read had it before inline code and a control's inner words
  // joined it, given its text now (`full`).
  function plainTextOf(element, full) {
    return holdsNewWords.has(element) ? getComprehensiveText(element, true) : full;
  }

  function getAriaLabelledByText(element) {
    try {
      const labelledBy = element.getAttribute && element.getAttribute("aria-labelledby");
      if (!labelledBy) return "";
      const ids = labelledBy.split(/\s+/).filter((id) => id.trim());
      const parts = [];
      for (let i = 0; i < ids.length; i++) {
        const id = ids[i];
        const referenced = document.getElementById(id);
        if (referenced) {
          const text = referenced.textContent ? referenced.textContent.trim() : "";
          if (text) parts.push(text);
        }
      }
      return parts.join(" ");
    } catch {
      return "";
    }
  }

  function getNestedAriaLabels(element) {
    try {
      if ((element.childElementCount || 0) > 120) return "";
      const labelled = element.querySelectorAll("[aria-label], [aria-labelledby]");
      const parts = [];
      const seen = new Set();
      const maxLabels = 50;
      for (let i = 0; i < labelled.length && i < maxLabels; i++) {
        const el = labelled[i];
        if (el.getAttribute && el.getAttribute("aria-hidden") === "true") continue;
        let text = "";
        const ariaLabel = el.getAttribute && el.getAttribute("aria-label");
        if (ariaLabel && ariaLabel.trim()) text = ariaLabel.trim();
        else {
          const labelledByText = getAriaLabelledByText(el);
          if (labelledByText && labelledByText.trim()) text = labelledByText.trim();
        }
        if (text) {
          const lower = text.toLowerCase();
          if (!seen.has(lower)) {
            seen.add(lower);
            parts.push(text);
          }
        }
      }
      return parts.join(" ");
    } catch {
      return "";
    }
  }

  function getFormValue(element) {
    try {
      const tag = element.tagName ? element.tagName.toLowerCase() : "";
      if (tag === "input" || tag === "textarea") {
        return __alohaIsSensitiveField(element) ? \#(sensitiveFieldMaskJS) : (element.value || "");
      }
      if (tag === "select") {
        const select = element;
        if (select.selectedIndex >= 0) {
          const option = select.options[select.selectedIndex];
          return (option && (option.text || option.textContent || "")) || "";
        }
        return "";
      }
    } catch {}
    return "";
  }

  // `plain`: as every read had it before inline code and a control's inner words joined it
  // (`getFirstDescendantText`).
  function getComprehensiveText(element, plain = false) {
    if (!element) return "";
    const cache = plain ? plainComprehensiveTextCache : comprehensiveTextCache;
    const cached = cache.get(element);
    if (cached !== void 0) return cached;
    try {
      const tag = element.tagName ? element.tagName.toLowerCase() : "";
      if (tag === "style" || tag === "script") return "";
      if (tag === "code" && (plain || !isInlineCode(element))) return "";
    } catch {}
    // Whether a text read here holds words a plain read leaves out (`holdsNewWords`).
    let newWords = !plain && !!element.tagName && element.tagName.toLowerCase() === "code";
    const marks = (el) => {
      if (!plain && holdsNewWords.has(el)) newWords = true;
    };
    const parts = [];
    const seen = new Set();
    function add(text) {
      if (!text || typeof text != "string") return;
      const trimmed = text.trim();
      if (!trimmed) return;
      const lower = trimmed.toLowerCase();
      if (!seen.has(lower)) {
        seen.add(lower);
        parts.push(trimmed);
      }
    }
    try {
      const labelledBy = element.getAttribute && element.getAttribute("aria-labelledby");
      if (labelledBy) {
        const ids = labelledBy.split(/\s+/).filter((id) => id.trim());
        const maxIds = 5;
        for (let i = 0; i < ids.length && i < maxIds; i++) {
          const referenced = document.getElementById(ids[i]);
          if (referenced) {
            add(getComprehensiveText(referenced, plain));
            marks(referenced);
          }
        }
      }
    } catch {}
    try {
      const ariaLabel = element.getAttribute && element.getAttribute("aria-label");
      if (ariaLabel) add(ariaLabel);
    } catch {}
    try {
      const describedBy = element.getAttribute && element.getAttribute("aria-describedby");
      if (describedBy) {
        const ids = describedBy.split(/\s+/).filter((id) => id.trim());
        const maxIds = 5;
        for (let i = 0; i < ids.length && i < maxIds; i++) {
          const referenced = document.getElementById(ids[i]);
          if (referenced) {
            add(getComprehensiveText(referenced, plain));
            marks(referenced);
          }
        }
      }
    } catch {}
    try {
      const tag = element.tagName ? element.tagName.toLowerCase() : "";
      if (tag === "input") {
        const input = element;
        // A credential field's VALUE never joins the text the model reads. Everything
        // else about the field — its label, placeholder, type — still does.
        if (input.value && !__alohaIsSensitiveField(input)) add(input.value);
        if (input.placeholder) add(input.placeholder);
        if ((input.type === "checkbox" || input.type === "radio") && input.labels)
          for (let i = 0; i < input.labels.length; i++) add(input.labels[i].textContent || "");
      } else if (tag === "textarea") {
        const textarea = element;
        if (textarea.value && !__alohaIsSensitiveField(textarea)) add(textarea.value);
        if (textarea.placeholder) add(textarea.placeholder);
      } else if (tag === "select") {
        const select = element;
        if (select.selectedIndex >= 0) {
          const selected = select.options[select.selectedIndex];
          if (selected) add(selected.text || selected.textContent || "");
        }
        const maxOptions = 50;
        for (let i = 0; i < select.options.length && i < maxOptions; i++) {
          const option = select.options[i];
          add(option.text || option.textContent || "");
        }
      } else if (tag === "option") {
        const option = element;
        add(option.text || option.textContent || "");
        if (option.value && option.value !== option.text) add(option.value);
      }
    } catch {}
    try {
      const attrs = ["alt", "title", "aria-placeholder", "data-label", "data-text", "data-tooltip"];
      for (let i = 0; i < attrs.length; i++) {
        const value = element.getAttribute && element.getAttribute(attrs[i]);
        if (value) add(value);
      }
    } catch {}
    // The element's own text nodes, then the first descendant text -- and when the latter
    // already says the former's words in order, the latter alone: `<span>You have <b>2</b> new
    // <em>alerts</em></span>` read "You have new You have 2 new alerts" (W6 client review).
    let directText = "";
    let descendantText = "";
    try {
      directText = Array.from(element.childNodes)
        .filter((node) => node.nodeType === Node.TEXT_NODE)
        .map((node) => (node.textContent || "").trim())
        .filter((text) => !!text)
        .join(" ");
    } catch {}
    try {
      descendantText = getFirstDescendantText(element, plain) || "";
      marks(element);
    } catch {}
    const wordsInOrder = (part, whole) => {
      const want = part.toLowerCase().split(/\s+/).filter(Boolean);
      const have = whole.toLowerCase().split(/\s+/).filter(Boolean);
      let i = 0;
      for (const w of have) if (i < want.length && w === want[i]) i++;
      return want.length > 0 && i === want.length;
    };
    // Cut at the cap with its inline code, the text under the element no longer says the
    // element's own text in order, which the text without its code says: the element reads as a
    // plain read has it (below), or its name said its words twice.
    const cutApart = !plain && !!directText && cutWithNewWords.has(element) && !wordsInOrder(directText, descendantText)
      && wordsInOrder(directText, getFirstDescendantText(element, true) || "");
    if (directText && !(descendantText && wordsInOrder(directText, descendantText))) add(directText);
    if (descendantText) add(descendantText);
    try {
      const nestedLabels = getNestedAriaLabels(element);
      if (nestedLabels) add(nestedLabels);
    } catch {}
    try {
      const el = element;
      if (el.shadowRoot) {
        const shadowParts = [];
        const shadowChildren = Array.from(el.shadowRoot.childNodes);
        const maxShadowChildren = 100;
        for (let i = 0; i < shadowChildren.length && i < maxShadowChildren; i++) {
          const node = shadowChildren[i];
          if (node.nodeType === Node.ELEMENT_NODE) {
            const childEl = node;
            const childTag = childEl.tagName ? childEl.tagName.toLowerCase() : "";
            if (childTag === "style" || childTag === "script") continue;
            if (childTag === "code" && (plain || !isInlineCode(childEl))) continue;
            // A code block at the top of the shadow root prints as itself, not in its host's text.
            if (childTag === "pre" && printsAsCodeBlock(childEl)) continue;
            shadowParts.push(getComprehensiveText(childEl, plain));
            marks(childEl);
          } else if (node.nodeType === Node.TEXT_NODE) {
            const text = (node.textContent || "").trim();
            if (text) shadowParts.push(text);
          }
        }
        const shadowText = shadowParts.join(" ").replace(/\s+/g, " ").trim();
        if (shadowText) add(shadowText);
      }
    } catch {}
    // The parts of the element's text as the page sets them, where they differ from its texts
    // joined with a space (`setAgainst`): the text under it, and the text of every node of an
    // element that holds nothing but controls (`<td><a>Cell (<code>x</code>)</a></td>`, a
    // paragraph around a checkbox's label), which read "Cell ( x )" in its row while the link's
    // own line read "[Cell (x)]".
    const shownParts = new Map();
    if (parts.length === 0)
      try {
        const fallbackParts = [];
        const fallbackAgainst = new Set();
        let lastText = null;
        let lastTextAt = -1;
        const collect = (node) => {
          if (node.nodeType === Node.TEXT_NODE) {
            const text = (node.textContent || "").trim();
            if (text) {
              if (!plain && lastText && lastTextAt === fallbackParts.length - 1 && setAgainst(node, lastText, element))
                fallbackAgainst.add(fallbackParts.length);
              fallbackParts.push(text);
              lastText = node;
              lastTextAt = fallbackParts.length - 1;
            }
            return;
          }
          if (node.nodeType !== Node.ELEMENT_NODE) return;
          const el = node;
          const tag = el.tagName ? el.tagName.toLowerCase() : "";
          if (tag === "script" || tag === "style" || tag === "template" || tag === "noscript") return;
          if (tag === "pre" && el !== element && printsAsCodeBlock(el)) return;
          if (tag === "img") {
            const alt = el.getAttribute("alt");
            if (alt && alt.trim()) fallbackParts.push(alt.trim());
            return;
          }
          if (tag === "svg") {
            const titleEl = el.querySelector("title");
            if (titleEl && titleEl.textContent) {
              const title = titleEl.textContent.trim();
              if (title) fallbackParts.push(title);
            }
            const ariaLabel = el.getAttribute("aria-label");
            if (ariaLabel && ariaLabel.trim()) fallbackParts.push(ariaLabel.trim());
            return;
          }
          const children = el.childNodes;
          for (let i = 0; i < children.length; i++) collect(children[i]);
        };
        collect(element);
        const fallbackText = fallbackParts.join(" ").replace(/\s+/g, " ").trim();
        if (fallbackText) add(fallbackText);
        if (fallbackAgainst.size && fallbackText.length <= SHOWN_TEXT_MAX)
          shownParts.set(fallbackText, fallbackParts.map((part, i) => (i > 0 && !fallbackAgainst.has(i) ? " " : "") + part)
            .join("").replace(/\s+/g, " ").trim());
        if (plain) plainReadsAll.add(element);
      } catch {}
    // A text a plain read takes from every text under the element, the words of its inner
    // controls too, stays that text: `<div onclick><h3>Title</h3><a>More</a></div>` keeps "Title
    // More", which the heading alone, now words of the box, would cut to "Title".
    let plainRead = "";
    if (newWords) {
      const plainText = getComprehensiveText(element, true);
      if (plainReadsAll.has(element) || cutApart) {
        cache.set(element, plainText);
        return plainText;
      }
      plainRead = plainText;
    }
    const kept = keptTextParts(parts, newWords, plainRead, newWords ? getFirstDescendantText(element, true) : "");
    const result = kept.join(" ").replace(/\s+/g, " ").trim();
    cache.set(element, result);
    // The same text with the descendants' text as the page sets it (`setAgainst`).
    const shownUnder = plain || result.length > SHOWN_TEXT_MAX ? void 0 : shownDescendantTextCache.get(element);
    if (shownUnder !== void 0 && descendantText.trim()) shownParts.set(descendantText.trim(), shownUnder);
    if (!plain && shownParts.size && result.length <= SHOWN_TEXT_MAX) {
      const shown = kept.map((part) => (shownParts.has(part) ? shownParts.get(part) : part)).join(" ").replace(/\s+/g, " ").trim();
      if (shown !== result) shownComprehensiveTextCache.set(element, shown);
    }
    if (newWords) holdsNewWords.add(element);
    return result;
  }

  function attachComprehensiveText(node, element) {
    try {
      const comprehensiveText = getComprehensiveText(element);
      node.comprehensiveText = comprehensiveText;
      node.textSources = {
        ariaLabel: (element.getAttribute && (element.getAttribute("aria-label") || "")) || "",
        ariaLabelledby: getAriaLabelledByText(element),
        formValue: getFormValue(element),
        placeholder: (element.getAttribute && (element.getAttribute("placeholder") || "")) || "",
        ariaPlaceholder: (element.getAttribute && (element.getAttribute("aria-placeholder") || "")) || "",
        alt: (element.getAttribute && (element.getAttribute("alt") || "")) || "",
        title: (element.getAttribute && (element.getAttribute("title") || "")) || "",
        textContent: (element.textContent || "").trim(),
        descendantText: getFirstDescendantText(element)
      };
    } catch {}
  }

  let cachedModalContainers;

  const VIEWPORT_EDGE_SLACK = 1;

  function isRectOnScreen(rect) {
    if (rect.width <= 0 || rect.height <= 0) return false;
    return !(
      rect.bottom < VIEWPORT_EDGE_SLACK ||
      rect.top > window.innerHeight - VIEWPORT_EDGE_SLACK ||
      rect.right < VIEWPORT_EDGE_SLACK ||
      rect.left > window.innerWidth - VIEWPORT_EDGE_SLACK
    );
  }

  function rectsIncludeOnScreen(rects) {
    for (const rect of rects) if (isRectOnScreen(rect)) return true;
    return false;
  }

  function getVisibleModalContainers() {
    if (cachedModalContainers) return cachedModalContainers;
    let containers = [];
    try {
      const candidates = Array.from(
        document.querySelectorAll(
          '[data-baseweb="modal"], [data-baseweb="drawer"], [role="dialog"], [aria-modal="true"], [aria-label="dialog"], [data-animated-popover-backdrop]'
        )
      );
      for (const candidate of candidates) {
        const rects = candidate.getClientRects();
        if (!rects || rects.length === 0) continue;
        if (rectsIncludeOnScreen(rects)) containers.push(candidate);
      }
    } catch {
      containers = [];
    }
    cachedModalContainers = containers;
    return cachedModalContainers;
  }

  function isTopElement(element) {
    const rects = element.getClientRects();
    if (!rects || rects.length === 0) return false;
    const hasVisibleRect = rectsIncludeOnScreen(rects);
    if (element.ownerDocument !== window.document) return true;
    if (element.getRootNode() instanceof ShadowRoot) return true;
    if (!hasVisibleRect) return true;
    const centerX = rects[Math.floor(rects.length / 2)].left + rects[Math.floor(rects.length / 2)].width / 2;
    const centerY = rects[Math.floor(rects.length / 2)].top + rects[Math.floor(rects.length / 2)].height / 2;
    try {
      const topElementAtPoint = document.elementFromPoint(centerX, centerY);
      if (!topElementAtPoint) return false;
      let current = topElementAtPoint;
      for (; current && current !== document.documentElement; ) {
        if (current === element) return true;
        current = current.parentElement;
      }
      const tag = element.tagName.toLowerCase();
      if (
        tag === "input" ||
        tag === "button" ||
        tag === "select" ||
        tag === "textarea" ||
        element.getAttribute("role") === "switch" ||
        element.getAttribute("role") === "checkbox" ||
        element.getAttribute("role") === "radio" ||
        element.hasAttribute("aria-checked") ||
        element.hasAttribute("aria-pressed")
      ) {
        if (topElementAtPoint.contains(element)) return true;
        const elementParent = element.parentElement;
        const topParent = topElementAtPoint.parentElement;
        if ((elementParent && elementParent === topParent) || (elementParent?.parentElement && elementParent.parentElement === topParent?.parentElement))
          return true;
        if (tag === "input") {
          const id = element.getAttribute("id");
          if (id) {
            let current2 = topElementAtPoint;
            for (; current2 && current2 !== document.documentElement; ) {
              if (current2.tagName.toLowerCase() === "label" && current2.getAttribute("for") === id) return true;
              current2 = current2.parentElement;
            }
          }
          let ancestor = element.parentElement;
          for (; ancestor && ancestor !== document.documentElement; ) {
            if (ancestor.tagName.toLowerCase() === "label") {
              if (ancestor.contains(topElementAtPoint)) return true;
              break;
            }
            ancestor = ancestor.parentElement;
          }
        }
      }
      return false;
    } catch {
      return true;
    }
  }

  // Hit-test probe: returns the element visually covering `element`, or null if `element` is
  // reachable at any sampled point. An occluder is reported ONLY when EVERY in-viewport sampled
  // point is intercepted by a foreign element (none reaches `element`) — the dual of the click
  // path's "any free point => clickable". document.elementFromPoint is pointer-events aware: a
  // `pointer-events:none` (transparent, non-clickable) overlay is skipped and never counts as an
  // occluder, while a transparent BUT clickable interceptor is returned. Opacity is irrelevant by
  // construction. The sampled geometry is kept identical to clickablePointScript in
  // AgentDOMService.swift (center + four 25% quadrants + four 5px edge midpoints) so the read's
  // reachable-set matches the click's: a partially exposed element the click can still reach is
  // never reported as occluded, while a full-cover overlay (modal / cookie wall) covers every
  // point and is still reported. Keep the two point lists in sync.
  function probeOccluder(element) {
    try {
      if (element.ownerDocument !== window.document) return null;
      if (element.getRootNode() instanceof ShadowRoot) return null;
      const rects = element.getClientRects();
      if (!rects || rects.length === 0) return null;
      const rect = rects[Math.floor(rects.length / 2)];
      if (rect.width <= 0 || rect.height <= 0) return null;
      // NOT A CLICK TARGET, NOT "COVERED". A visually-hidden control -- a skip link clipped to a
      // pixel, an sr-only input -- sits under whatever is drawn at its corner, and reporting THAT
      // as an occlusion named the page's own product panel as an overlay to dismiss (Zara,
      // 2026-09-20). Anything a pointer could not land on is left out of the probe.
      if (rect.width < 4 || rect.height < 4) return null;
      try {
        const cs = getComputedStyleCached(element);
        if (cs) {
          const clip = String(cs.clip || "");
          const clipPath = String(cs.clipPath || "");
          if (/rect\(\s*0px,?\s*0px,?\s*0px,?\s*0px\s*\)/.test(clip)) return null;
          if (/inset\(\s*(50|100)%/.test(clipPath) || /circle\(\s*0/.test(clipPath)) return null;
        }
      } catch {}
      const pad = 5;
      const points = [
        [rect.left + rect.width / 2, rect.top + rect.height / 2],
        [rect.left + rect.width * 0.25, rect.top + rect.height * 0.25],
        [rect.left + rect.width * 0.75, rect.top + rect.height * 0.25],
        [rect.left + rect.width * 0.25, rect.top + rect.height * 0.75],
        [rect.left + rect.width * 0.75, rect.top + rect.height * 0.75],
        [rect.left + pad, rect.top + rect.height / 2],
        [rect.right - pad, rect.top + rect.height / 2],
        [rect.left + rect.width / 2, rect.top + pad],
        [rect.left + rect.width / 2, rect.bottom - pad]
      ];
      let cover = null;
      let sampled = 0;
      for (const point of points) {
        const px = point[0];
        const py = point[1];
        if (px < 0 || py < 0 || px > window.innerWidth || py > window.innerHeight) continue;
        sampled++;
        const hit = document.elementFromPoint(px, py);
        // An empty hit-test means nothing intercepts this point: the element is reachable here, so
        // it cannot be fully covered.
        if (!hit) return null;
        if (hit === element || element.contains(hit)) return null;
        if (hit.contains && hit.contains(element)) return null;
        let current = hit;
        for (; current && current !== document.documentElement; ) {
          if (current === element) return null;
          current = current.parentElement;
        }
        const hitTag = (hit.tagName || "").toLowerCase();
        // Clicking a <label for=this> (or a wrapping <label>) delegates to this element — the hit
        // is the element's own control surface, not an occluder.
        if (hitTag === "label") {
          const labelFor = hit.getAttribute("for");
          if ((labelFor && labelFor === element.id) || hit.contains(element)) return null;
        }
        // An INTERACTIVE sibling sharing this element's container is most likely the intended click
        // target (a custom <select>, an overlaid <a>/<button>), not an occluding overlay — a real
        // modal/backdrop is a NON-interactive container, so it is still reported as the cover.
        const hitRole = (hit.getAttribute && hit.getAttribute("role")) || "";
        const hitInteractive =
          hitTag === "a" || hitTag === "button" || hitTag === "input" || hitTag === "select" ||
          hitTag === "textarea" || hitTag === "label" ||
          hitRole === "button" || hitRole === "link" || hitRole === "menuitem" ||
          hitRole === "tab" || hitRole === "option" || hitRole === "checkbox" || hitRole === "radio";
        const sharesContainer =
          !!element.parentElement &&
          (hit.parentElement === element.parentElement ||
            (!!element.parentElement.parentElement && hit.parentElement === element.parentElement.parentElement));
        if (hitInteractive && sharesContainer) continue;
        if (!cover) cover = hit;
      }
      if (sampled === 0) return null;
      return cover;
    } catch {
      return null;
    }
  }

  // A scrollable container hides part of its content behind its own clip box; the flat text read
  // gives no sign of that, so a custom scroll region (a date/time wheel, an overflow list) reads as
  // an undifferentiated run of values with no position. getScrollDescriptor annotates such a
  // container with its overflow geometry and, for value-selector wheels, the child currently sitting
  // at the container's center. Computed style and bounding rects come from the same per-element cache
  // the walker already populated, so this adds no extra layout; the result is memoized in
  // caches.scrollProperties (reset per walk by clearCache, so it never goes stale).
  function getScrollDescriptor(element) {
    if (caches.scrollProperties.has(element)) return caches.scrollProperties.get(element);
    let result = null;
    try {
      const style = getComputedStyleCached(element);
      if (!style) {
        caches.scrollProperties.set(element, null);
        return null;
      }
      const oy = style.overflowY;
      const ox = style.overflowX;
      // The four scroll metrics are read once and carried on the result; reading them is a
      // layout-read, not a write, so it does not invalidate the cached rects of other elements.
      const sh = element.scrollHeight | 0;
      const ch = element.clientHeight | 0;
      const sw = element.scrollWidth | 0;
      const cw = element.clientWidth | 0;
      const BUF = 4; // tolerate sub-pixel rounding between scroll/client measurements
      const vScrollable = (oy === "scroll" || oy === "auto") && sh > ch + BUF;
      const hScrollable = (ox === "scroll" || ox === "auto") && sw > cw + BUF;
      if (vScrollable || hScrollable) {
        result = {
          vertical: vScrollable ? { scrollTop: element.scrollTop | 0, scrollHeight: sh, clientHeight: ch } : null,
          horizontal: hScrollable ? { scrollLeft: element.scrollLeft | 0, scrollWidth: sw, clientWidth: cw } : null,
          centeredChild: null
        };
        // Only resolve the centered child when the container looks like a value-selector wheel:
        // declared scroll-snap (the strong, intent-declared signal) or a short list of similar,
        // short-text children (the fallback for JS-driven wheels without snap CSS). Ordinary scroll
        // regions and the page body never pay for the per-child scan below.
        const snap = (style.scrollSnapType || "").trim();
        const looksLikeSelector = (snap && snap !== "none") || isShortSimilarChildList(element);
        if (looksLikeSelector && vScrollable) result.centeredChild = nearestCenteredChildText(element);
      }
    } catch {}
    caches.scrollProperties.set(element, result);
    return result;
  }

  // "Looks like a value selector": a short-to-medium list of homogeneous, short-text children. A
  // wheel picker is a handful of like-tagged rows ("21:30", "22:00", a day number), not a long feed.
  // This is a tagName/text check over direct children only — no geometry, so it is cheap.
  function isShortSimilarChildList(element) {
    const kids = element.children;
    if (!kids) return false;
    const count = kids.length;
    if (count < 3 || count > 60) return false;
    const sample = Math.min(count, 8);
    const tagCounts = {};
    let shortText = 0;
    for (let i = 0; i < sample; i++) {
      const kid = kids[i];
      const tag = (kid.tagName || "").toLowerCase();
      if (tag) tagCounts[tag] = (tagCounts[tag] || 0) + 1;
      const text = (kid.textContent || "").trim();
      if (text.length <= 12) shortText++;
    }
    let topTagCount = 0;
    for (const tag in tagCounts) if (tagCounts[tag] > topTagCount) topTagCount = tagCounts[tag];
    const majorityHomogeneous = topTagCount * 2 > sample;
    const majorityShort = shortText * 2 > sample;
    return majorityHomogeneous && majorityShort;
  }

  // Trimmed text of the direct child whose box center is nearest the container's viewport center —
  // i.e. the currently "selected" value in a snap/wheel selector. Iterates direct children only
  // (capped), reusing cached rects, so it forces no new layout for already-walked children.
  function nearestCenteredChildText(element) {
    const cr = getBoundingRect(element);
    if (!cr) return null;
    const cy = cr.top + cr.height / 2;
    let best = null;
    let bestDist = Infinity;
    const kids = element.children;
    const MAX = 60;
    for (let i = 0; i < kids.length && i < MAX; i++) {
      const kr = getBoundingRect(kids[i]);
      if (!kr || kr.height <= 0) continue;
      const kc = kr.top + kr.height / 2;
      if (kc < cr.top - 2 || kc > cr.bottom + 2) continue;
      const d = Math.abs(kc - cy);
      if (d < bestDist) {
        bestDist = d;
        best = kids[i];
      }
    }
    if (!best) return null;
    const t = (best.textContent || "").trim().replace(/\s+/g, " ");
    return t ? t.slice(0, 40) : null;
  }

  function isInViewport(node, margin) {
    if (margin === -1) return true;
    let rects = null;
    if (node.nodeType === Node.TEXT_NODE)
      try {
        const range = document.createRange();
        range.selectNodeContents(node);
        rects = range.getClientRects();
        if (!rects || rects.length === 0) {
          const rect = range.getBoundingClientRect();
          rects = rect && rect.width > 0 && rect.height > 0 ? [rect] : null;
        }
      } catch {
        rects = null;
      }
    else {
      const element = node;
      try {
        rects = typeof element.getClientRects == "function" ? element.getClientRects() : null;
      } catch {
        rects = null;
      }
      if (!rects || rects.length === 0) {
        const rect = getBoundingRect(element);
        return !rect || rect.width === 0 || rect.height === 0
          ? false
          : !(rect.bottom < -margin || rect.top > window.innerHeight + margin || rect.right < -margin || rect.left > window.innerWidth + margin);
      }
    }
    if (!rects || rects.length === 0) return false;
    for (const rect of Array.from(rects))
      if (
        !(rect.width === 0 || rect.height === 0) &&
        !(rect.bottom < -margin || rect.top > window.innerHeight + margin || rect.right < -margin || rect.left > window.innerWidth + margin)
      )
        return true;
    return false;
  }

  // The summary that toggles its `<details>`: the parent's first `<summary>` child.
  function isDetailsSummary(element) {
    try {
      const parent = element && element.parentElement;
      if (!parent || !element.tagName || element.tagName.toLowerCase() !== "summary") return false;
      if (!parent.tagName || parent.tagName.toLowerCase() !== "details") return false;
      for (const child of parent.children) if (child.tagName && child.tagName.toLowerCase() === "summary") return child === element;
    } catch {}
    return false;
  }

  function isLikelyInteractive(element) {
    if (!element || element.nodeType !== Node.ELEMENT_NODE) return false;
    const tag = element.tagName.toLowerCase();
    return !!(
      HIGHLIGHT_LABEL_TAGS.has(tag) ||
      isTextInput(element) ||
      isMultilineInput(element) ||
      isSelectElement(element) ||
      element.hasAttribute("onclick") ||
      element.hasAttribute("role") ||
      element.hasAttribute("tabindex") ||
      element.hasAttribute("data-action") ||
      element.getAttribute("contenteditable") == "true" ||
      element.hasAttribute("aria-expanded") ||
      element.hasAttribute("aria-selected") ||
      element.hasAttribute("aria-pressed") ||
      element.hasAttribute("aria-current") ||
      element.hasAttribute("aria-haspopup") ||
      element.hasAttribute("aria-invalid") ||
      element.hasAttribute("aria-busy") ||
      element.hasAttribute("aria-controls") ||
      isFileInputLike(element)
    );
  }

  function hasInteractiveSignals(element) {
    if (!element || element.nodeType !== Node.ELEMENT_NODE) return false;
    const tag = element.tagName.toLowerCase();
    const role = element.getAttribute("role");
    if (
      tag === "iframe" ||
      LEAF_NODE_TAGS.has(tag) ||
      (role && INTERACTIVE_ROLES.has(role)) ||
      element.hasAttribute("aria-checked") ||
      element.hasAttribute("aria-pressed") ||
      element.isContentEditable ||
      element.getAttribute("contenteditable") === "true" ||
      element.hasAttribute("data-testid") ||
      element.hasAttribute("data-cy") ||
      element.hasAttribute("data-test") ||
      element.hasAttribute("onclick") ||
      typeof element.onclick == "function"
    )
      return true;
    const tabindex = element.getAttribute("tabindex");
    if (tabindex !== null) {
      const parsed = parseInt(tabindex, 10);
      if (!Number.isNaN(parsed) && parsed >= 0) return true;
    }
    const className = element.className || "";
    if (
      (typeof className == "string" && /\b(link|listitem|list-item|entry|row|clickable)\b/i.test(className)) ||
      isFileInputLike(element)
    )
      return true;
    try {
      const getEventListeners = window.getEventListeners;
      if (typeof getEventListeners == "function") {
        const listeners = getEventListeners(element);
        const events = ["mousedown", "mouseup", "keydown", "keyup", "submit", "change", "input", "focus", "blur"];
        for (const event of events) if (listeners[event] && listeners[event].length > 0) return true;
      } else if (
        [
          "onclick",
          "onmousedown",
          "onmouseup",
          "onmouseenter",
          "onmouseleave",
          "onmouseover",
          "onmouseout",
          "ondblclick",
          "oncontextmenu",
          "onpointerdown",
          "onpointerup",
          "onpointerover",
          "onpointerout",
          "onkeydown",
          "onkeyup",
          "onsubmit",
          "onchange",
          "oninput",
          "onfocus",
          "onblur"
        ].some((attr) => element.hasAttribute(attr))
      )
        return true;
    } catch {}
    return false;
  }

  function isContentEditableHost(element) {
    if (!element || element.nodeType !== Node.ELEMENT_NODE) return false;
    if (!element.isContentEditable) return false;
    const parent = element.parentElement;
    return !(parent && parent.isContentEditable);
  }

  function isFileInputLike(element) {
    if (!element || element.nodeType !== Node.ELEMENT_NODE) return false;
    try {
      const tag = element.tagName.toLowerCase();
      const type = element.getAttribute && element.getAttribute("type");
      if (tag === "input" && type && type.toLowerCase() === "file") return true;
    } catch {}
    const fileInputs = element.querySelectorAll('input[type="file"]');
    if (fileInputs.length > 0)
      for (const fileInput of fileInputs) {
        const style = getComputedStyleCached(fileInput);
        if (
          style &&
          (style.display === "none" ||
            style.visibility === "hidden" ||
            fileInput.classList.contains("hidden") ||
            fileInput.hasAttribute("hidden"))
        )
          return true;
      }
    const classList = element.classList;
    if (classList) {
      for (let i = 0; i < DROPZONE_CLASS_HINTS.length; i++)
        if (classList.contains(DROPZONE_CLASS_HINTS[i])) {
          const text = element.textContent?.toLowerCase() || "";
          if (text.includes("drop") || text.includes("upload") || text.includes("file") || text.includes("drag")) return true;
        }
      if (classList.contains("border-dashed") || classList.contains("dashed")) {
        const text = element.textContent?.toLowerCase() || "";
        if (text.includes("drop") && (text.includes("upload") || text.includes("file"))) return true;
      }
    }
    try {
      const getEventListeners = window.getEventListeners;
      if (typeof getEventListeners == "function") {
        const listeners = getEventListeners(element);
        let dragListenerCount = 0;
        if (listeners.dragover?.length) dragListenerCount++;
        if (listeners.dragenter?.length) dragListenerCount++;
        if (listeners.dragleave?.length) dragListenerCount++;
        if (listeners.drop?.length) dragListenerCount++;
        if (dragListenerCount >= 2) {
          const text = element.textContent?.toLowerCase() || "";
          if (text.includes("drop") || text.includes("upload") || text.includes("file")) return true;
        }
      } else {
        let dragAttrCount = 0;
        for (let i = 0; i < DRAG_EVENT_ATTRS.length; i++) if (element.hasAttribute(DRAG_EVENT_ATTRS[i])) dragAttrCount++;
        if (dragAttrCount >= 2) {
          const text = element.textContent?.toLowerCase() || "";
          if (text.includes("drop") || text.includes("upload") || text.includes("file")) return true;
        }
      }
    } catch {}
    return false;
  }

  function isTextInput(element) {
    if (!element || element.nodeType !== Node.ELEMENT_NODE) return false;
    const tag = element.tagName.toLowerCase();
    const role = element.getAttribute("role");
    return !!(
      tag === "input" ||
      tag === "textarea" ||
      (role && new Set(["searchbox", "combobox", "spinbutton", "slider", "textbox"]).has(role))
    );
  }

  function isMultilineInput(element) {
    if (!element || element.nodeType !== Node.ELEMENT_NODE) return false;
    const tag = element.tagName.toLowerCase();
    const role = element.getAttribute("role");
    return tag === "textarea" || (role === "textbox" && element.getAttribute("aria-multiline") === "true");
  }

  function isSelectElement(element) {
    return !element || element.nodeType !== Node.ELEMENT_NODE ? false : element.tagName.toLowerCase() === "select";
  }

  // Whether a one-character text node is worth a line of the read: a letter or a digit, or a
  // separator that sits between two numbers ("4/5", "10:30", "3-4") -- the text right before it
  // ends in a digit and the text right after it starts with one.
  function keepsShortText(textNode, text) {
    if (/[\p{L}\p{N}]/u.test(text)) return true;
    if (!/^[\/:\-\u2013.,\u00d7]$/u.test(text)) return false;
    const before = (textNode.previousSibling && textNode.previousSibling.textContent || "").trim();
    const after = (textNode.nextSibling && textNode.nextSibling.textContent || "").trim();
    return /\p{N}$/u.test(before) && /^\p{N}/u.test(after);
  }

  // A checkbox or radio the page hides behind a widget of its own (react-checkbox-tree, demoqa:
  // `<label><input type=checkbox style="display:none"><span class=rct-checkbox>…</span>Home</label>`)
  // has no line in the read, and neither has its state. Its visible LABEL stands in for it: the
  // label carries the box's type and state (`inputData`) and is what a click toggles.
  function hiddenToggleOf(element) {
    try {
      if (!element || element.tagName.toLowerCase() !== "label") return null;
      const control = element.control || element.querySelector("input[type=checkbox], input[type=radio]");
      if (!control || control.tagName.toLowerCase() !== "input") return null;
      const type = (control.type || "").toLowerCase();
      if (type !== "checkbox" && type !== "radio") return null;
      if (isElementVisible(control)) return null;
      return control;
    } catch { return null; }
  }

  function extractInputData(element) {
    if (!element) return null;
    const tag = element.tagName.toLowerCase();
    const role = element.getAttribute("role");
    let data = {
      type: "text",
      value: "",
      placeholder: "",
      required: false,
      disabled: false,
      readonly: false,
      multiline: false,
      checked: false
    };
    if (tag === "input") {
      const input = element;
      data = {
        type: input.type || "text",
        value: __alohaIsSensitiveField(input) ? \#(sensitiveFieldMaskJS) : (input.value || ""),
        placeholder: input.placeholder || "",
        // Read on the Swift side to decide whether the value may be serialized at all. A site
        // marks its own credential and payment fields here, and that marking is worth more than
        // any guess we could make from the name or the placeholder.
        autocomplete: (input.getAttribute && input.getAttribute("autocomplete")) || "",
        required: input.required || false,
        disabled: input.disabled || false,
        readonly: input.readOnly || false,
        multiline: false,
        checked: input.checked || false,
        // A tri-state box ("select all" over a partial selection) is neither: the page sets
        // `indeterminate` by script and `checked` keeps its last value.
        indeterminate: input.indeterminate || false
      };
      const style = getComputedStyleCached(element);
      if (style && (style.cursor === "not-allowed" || style.cursor === "no-drop")) data.disabled = true;
    } else if (tag === "textarea") {
      const textarea = element;
      data = {
        type: "textarea",
        value: __alohaIsSensitiveField(textarea) ? \#(sensitiveFieldMaskJS) : (textarea.value || ""),
        placeholder: textarea.placeholder || "",
        autocomplete: (textarea.getAttribute && textarea.getAttribute("autocomplete")) || "",
        required: textarea.required || false,
        disabled: textarea.disabled || false,
        readonly: textarea.readOnly || false,
        multiline: true,
        checked: false
      };
      const style = getComputedStyleCached(element);
      if (style && (style.cursor === "not-allowed" || style.cursor === "no-drop")) data.disabled = true;
    } else if (role) {
      const multiline = element.getAttribute("aria-multiline") === "true";
      const ariaChecked = element.getAttribute("aria-checked");
      data = {
        type: role,
        value: element.getAttribute("aria-valuenow") || element.textContent || "",
        placeholder: element.getAttribute("aria-placeholder") || "",
        required: element.getAttribute("aria-required") === "true",
        disabled: element.getAttribute("aria-disabled") === "true",
        readonly: element.getAttribute("aria-readonly") === "true",
        multiline,
        checked: ariaChecked === "true" || ariaChecked === "mixed"
      };
      const style = getComputedStyleCached(element);
      if (style && (style.cursor === "not-allowed" || style.cursor === "no-drop")) data.disabled = true;
    }
    return data;
  }

  function maybeHighlightNode(node, element, parentIframe, inheritedHighlight) {
    let shouldConsider = false;
    if (node.isInteractive)
      if (inheritedHighlight) {
        if (hasInteractiveSignals(element)) shouldConsider = true;
        else shouldConsider = false;
      } else shouldConsider = true;
    else shouldConsider = false;
    if (shouldConsider && ((node.isInViewport = isInViewport(element, -1)), node.isInViewport)) {
      const lacksText = !(node.comprehensiveText || "").trim().length;
      if (collectAllInteractive || lacksText) {
        highlightElement(element, alohaIdFor(node, element), parentIframe);
        return true;
      } else return true;
    }
    return false;
  }

  function getTextNodeBounds(textNode) {
    try {
      const range = document.createRange();
      range.selectNodeContents(textNode);
      const rect = range.getBoundingClientRect();
      return (
        range.detach(),
        rect.width === 0 && rect.height === 0
          ? null
          : {
              x: rect.x,
              y: rect.y,
              width: rect.width,
              height: rect.height,
              top: rect.top,
              right: rect.right,
              bottom: rect.bottom,
              left: rect.left
            }
      );
    } catch {
      return null;
    }
  }

  function walkNode(node, parentIframe = null, inheritedHighlight = false, contextPath = [], parentXPath = null) {
    if (!node || node.id === OVERLAY_ROOT_ID) return null;

    if (node === document.body) {
      const body = node;
      const descriptor = {
        tagName: "body",
        attributes: {},
        xpath: "/body",
        contextPath: [...contextPath],
        children: [],
        textContent: "",
        isHighlighted: false,
        childText: Array.from(body.childNodes)
          .filter((child) => child.nodeType === Node.TEXT_NODE)
          .map((child) => child.textContent?.trim() || "")
          .join(" ")
          .trim()
      };
      for (const child of body.childNodes) {
        const childId = walkNode(child, parentIframe, false, contextPath, "/body");
        if (childId) descriptor.children.push(childId);
      }
      const id = alohaIdFor(descriptor, body);
      nodeMap[id] = descriptor;
      orderedIds.push(id);
      try {
        body.setAttribute("aloha-id", id);
        descriptor.attributes["aloha-id"] = id;
      } catch {}
      return id;
    }

    if (node.nodeType !== Node.ELEMENT_NODE && node.nodeType !== Node.TEXT_NODE) return null;

    if (node.nodeType === Node.TEXT_NODE) {
      const textNode = node;
      let text = (textNode.textContent || "").trim();
      const parent = textNode.parentElement;
      if (!parent || parent.tagName.toLowerCase() === "script") return null;
      // ONE TEXT SPLIT INTO SEVERAL NODES IS ONE TEXT. React writes `{"$"}{price}` as two text nodes,
      // so saucedemo's price div held "$" and "29.99": the one-character "$" was dropped below and the
      // read said "29.99". An element with no child elements and several text nodes is emitted once,
      // on its first text node, with the element's whole text.
      // A `<pre>` (or any white-space:pre* box) keeps its line breaks: collapsing them read a block
      // of code or a poem as one line. The text node says so (`aloha-pre`), and the read keeps them.
      let keepsLines = parent.tagName.toLowerCase() === "pre";
      if (!keepsLines && text.includes("\n"))
        try {
          const ws = (getComputedStyleCached(parent) || {}).whiteSpace || "";
          if (/^pre|break-spaces/.test(ws)) keepsLines = true;
        } catch {}
      // The text node the text ends with (`aloha-opens`).
      let endText = textNode;
      if (parent.children.length === 0) {
        const parts = Array.from(parent.childNodes)
          .filter((child) => child.nodeType === Node.TEXT_NODE && (child.textContent || "").trim());
        if (parts.length > 1) {
          if (parts[0] !== textNode) return null;
          text = keepsLines
            ? (parent.textContent || "").trim()
            : (parent.textContent || "").replace(/\s+/g, " ").trim();
          endText = parts[parts.length - 1];
        }
      }
      // A one-character text is a separator or a stray glyph ("|", "·", "×") -- unless it is a
      // letter or a digit: TodoMVC's `<strong>1</strong> item left` read "item left", and "Page
      // <b>2</b> of 9" lost its page -- or a separator BETWEEN two numbers: "Rating:
      // <span>4</span>/<span>5</span>" read "Rating: 4 5" (W6 client review).
      if (!text || (text.length <= 1 && !keepsShortText(textNode, text))) return null;

      try {
        const modals = getVisibleModalContainers();
        if (modals.length > 0) {
          let insideModal = false;
          for (const modal of modals)
            if (modal.contains(parent)) {
              insideModal = true;
              break;
            }
          if (!insideModal) return null;
        }
      } catch {}

      if (!hasVisibleTextRect(textNode)) return null;

      let ownText = false;
      try {
        const parentTag = parent.tagName ? parent.tagName.toLowerCase() : "";
        if (TEXT_CONTAINER_TAGS.has(parentTag) || isInteractive(parent)) {
          const directText = Array.from(parent.childNodes)
            .filter((child) => child.nodeType === Node.TEXT_NODE)
            .map((child) => (child.textContent || "").trim())
            .filter((child) => !!child)
            .join(" ")
            .replace(/\s+/g, " ")
            .trim();
          const fullText = (parent.textContent || "").trim().replace(/\s+/g, " ");
          const hasFewChildren = parent.children.length <= 1;
          // A parent holding a code block is no label: it is never promoted, so its line is built
          // from the nodes kept under it, and a text dropped here as its label's was lost --
          // "<li><strong>Install</strong>: run this<pre>…" read "- Install". A control's label,
          // a cell, whose row prints its text, and a `<label>` of a field, whose words name it in
          // the field's line, still carry it.
          const ownLine = () => CODE_BLOCKS && parentTag !== "td" && parentTag !== "th"
            && !(parentTag === "label" && parent.control) && !isInteractive(parent) && holdsVisiblePre(parent);
          // A paragraph, a heading, a term or a description is read as a line built from the
          // nodes under it as soon as one of them gives the line a word -- a link, an `<em>`, a
          // `<code>` -- and its one text, dropped here as its label's, was then lost: `<p>See
          // <a>the docs</a></p>` read "[the docs]", `<h4>Short <code>x</code></h4>` "#### x".
          // Beside an element that shows it stays, marked as the element's own text
          // (`aloha-own-text`): the line takes it in its place, and a line that takes nothing
          // else prints the element's own text, as before.
          //
          // Only where the page shows the element: what a closed `<details>` holds has boxes but
          // no pixels, and its paragraph's words were never the read's.
          //
          // A `<label>` that is no control of its own (a checkbox's or a radio's line is its text)
          // keeps it the same way when no field's line says it (`fieldLineSays`): dropped here it
          // was lost -- `<label for>Button <code>cfg</code></label>` beside its button read "cfg",
          // and so did a label of no field, or of one the page named itself in other words
          // (`aria-label`). Where the field's line says it, the text goes, as it went:
          // `<label>Email <input aria-label="Email"></label>` reads the field alone, and so does a
          // label that holds beside its field only what prints a line of its own (a button, a
          // link) or words the field's name leaves out (a hint, a unit), which print as they did:
          // `<label>Qty <input aria-label="Qty"> <span>pcs</span></label>` reads the field, then
          // "pcs". It stays beside an inline element of the label whose words the field's name
          // says too, whether the label names the field (`for`, around it) or the page does
          // (`aria-label`): dropped, that element's words stood alone in front of the field -- "c"
          // for `<p><label for>Path <code>c</code></label> <input></p>`, "r" for `<p><label>Range
          // <var>r</var> <input type="range"></label></p>` -- where the line around the label now
          // says its words in place, as it says those of a label of words alone.
          const shownChild = (child) => {
            const childTag = child.tagName.toLowerCase();
            if (childTag === "br" || childTag === "wbr" || NEVER_ACCEPTED_TAGS.has(childTag)) return false;
            if (child.getAttribute("aria-hidden") === "true") return false;
            return isElementVisible(child) || (getComputedStyleCached(child) || {}).display === "contents";
          };
          const printsOwnLine = (child) => isInteractive(child) || printsAsControl(child)
            || !!child.querySelector("a[href], button, input, select, textarea");
          const besideFieldWords = () => Array.from(parent.children).some((child) => child !== parent.control
            && !child.contains(parent.control) && shownChild(child) && !printsOwnLine(child)
            && fieldLineSays(parent, child.textContent));
          const keepsLabelText = () => !fieldLineSays(parent, text) || besideFieldWords();
          const besideShownElement = () => (LINE_TEXT_TAGS.has(parentTag) || (parentTag === "label" && keepsLabelText()))
            && !isInteractive(parent)
            && (typeof parent.checkVisibility !== "function" || parent.checkVisibility({ visibilityProperty: true }))
            && Array.from(parent.children).some(shownChild);
          // A `<label>` around a field whose line says none of its words (`fieldApartOf`: a list
          // box, a button) keeps its one text the same way: no field's name carries it, and dropped
          // here it was lost -- `<p><label>Sort by <select>…</select></label></p>` read the box
          // alone, and so did a label around a button anywhere. The line around it (a paragraph's,
          // an item's, a row's, the label's own) takes it in its place.
          const labelsApart = () => parentTag === "label" && !isInteractive(parent) && !!fieldApartOf(parent, true);
          if ((directText === text || (fullText === text && hasFewChildren)) && !ownLine()) {
            if (!besideShownElement() && !labelsApart()) return null;
            ownText = true;
          }
        }

        let ancestor = parent;
        let depth = 0;
        for (; ancestor && depth < 2; ) {
          if ((ancestor.tagName ? ancestor.tagName.toLowerCase() : "") === "a") {
            const directText = Array.from(ancestor.childNodes)
              .filter((child) => child.nodeType === Node.TEXT_NODE)
              .map((child) => (child.textContent || "").trim())
              .filter((child) => !!child)
              .join(" ")
              .replace(/\s+/g, " ")
              .trim();
            const fullText = (ancestor.textContent || "").trim().replace(/\s+/g, " ");
            if (directText === text || fullText === text) return null;
          }
          ancestor = ancestor.parentElement;
          depth++;
        }
      } catch {}

      const parentPath = parentXPath || "";
      const parentEl = textNode.parentElement;
      let textXPathSegment = "text()";
      if (parentEl) {
        const textIndex =
          Array.from(parentEl.childNodes)
            .filter((child) => {
              if (child.nodeType !== Node.TEXT_NODE) return false;
              const t = (child.textContent || "").trim();
              return t.length > 1 || (t.length === 1 && keepsShortText(child, t));
            })
            .indexOf(textNode) + 1;
        textXPathSegment = textIndex > 1 ? `text()[${textIndex}]` : "text()";
      }
      const xpath = `${parentPath || ""}/${textXPathSegment}`;
      const bounds = getTextNodeBounds(textNode);
      const descriptor = {
        type: "TEXT_NODE",
        text,
        xpath,
        contextPath: [...contextPath],
        bounds,
        isVisible: true,
        isInViewport: bounds ? isInViewport(textNode, -1) : false,
        isInteractive: false,
        isTopElement: false,
        isHighlighted: false,
        children: [],
        // A token of a code listing (`<pre>`/`<code>`, often one span per token) is the code's,
        // not page chrome: the read keeps a lone "0" there (`border-spacing: 0`).
        attributes: Object.assign(
          keepsLines && text.includes("\n") ? { "aloha-pre": "1" } : {},
          text.length < 3 && parent.closest && parent.closest("pre, code") ? { "aloha-code": "1" } : {},
          ownText ? { "aloha-own-text": "1" } : {},
          !keepsLines && opensAgainstNext(endText) ? { "aloha-opens": "1" } : {})
      };
      const id = alohaIdFor(descriptor, null);
      nodeMap[id] = descriptor;
      orderedIds.push(id);
      return id;
    }

    const element = node;
    const tag = element.tagName ? element.tagName.toLowerCase() : "";
    const isSemanticTag = SEMANTIC_STRUCTURE_TAGS.has(tag);

    if (!isElementAccepted(element)) {
      if (DEBUG && isSemanticTag) console.log("[DOM Debug] Semantic tag REJECTED by isElementAccepted:", tag);
      return null;
    }
    if (element.getAttribute("aria-hidden") === "true") {
      if (DEBUG && isSemanticTag) console.log("[DOM Debug] Semantic tag REJECTED by aria-hidden:", tag);
      return null;
    }
    if (element.tagName.toLowerCase() === "code") {
      const style = getComputedStyleCached(element);
      if (style && style.display === "none") return null;
    }
    if (DEBUG && isSemanticTag) console.log("[DOM Debug] Processing semantic tag:", tag);

    let textContent = ("" + (element.textContent || "")).trim();
    try {
      const ariaLabel = element.getAttribute && element.getAttribute("aria-label");
      const ariaLabelledby = getAriaLabelledByText(element);
      const dataTooltip = element.getAttribute && element.getAttribute("data-tooltip");
      const nestedLabels = getNestedAriaLabels(element);
      textContent = [textContent, ariaLabel || "", ariaLabelledby || "", dataTooltip || "", nestedLabels || ""]
        .map((piece) => (piece || "").trim())
        .join(" ");
    } catch {}

    const tagName = element.tagName ? element.tagName.toLowerCase() : "";
    const siblingIndex = getSiblingIndex(element);
    const indexSuffix = siblingIndex > 0 ? `[${siblingIndex}]` : "";
    const xpath = (parentXPath ? `${parentXPath}` : "") + `/${tagName}${indexSuffix}`;
    const descriptor = {
      tagName: element.tagName ? element.tagName.toLowerCase() : null,
      attributes: {},
      xpath,
      contextPath: [...contextPath],
      children: [],
      isInput: false,
      isTextarea: false,
      isSelect: false,
      isOption: false,
      isFileInput: false,
      inputData: null,
      optionData: null,
      isHighlighted: false,
      textContent,
      childText: Array.from(element.childNodes)
        .filter((child) => child.nodeType === Node.TEXT_NODE)
        .map((child) => child.textContent?.trim() || "")
        .join(" ")
        .trim()
    };
    if (isLikelyInteractive(element) || element.tagName.toLowerCase() === "iframe" || element.tagName.toLowerCase() === "body") {
      const attributeNames = element.getAttributeNames?.();
      if (attributeNames)
        for (let i = 0; i < attributeNames.length; i++) {
          const name = attributeNames[i];
          const value = element.getAttribute(name);
          if (value !== null) descriptor.attributes[name] = value;
        }
      try {
        if (!descriptor.attributes["aria-label"] && !element.textContent) {
          // The page's own association first; a descendant's aria-label is the weaker guess and
          // stays as the fallback it always was.
          const labelled = findAssociatedLabelText(element);
          const inferred = labelled || findDescendantAriaLabel(element);
          if (inferred) descriptor.attributes["aria-label"] = inferred;
        }
      } catch {}
    }
    // WHAT A NATIVE ELEMENT STATES THAT NO CAPTURED ATTRIBUTE CARRIES. A `<details>`' summary is
    // its toggle, and whether the section is open lives on the parent (`details.open`); the
    // closed section's text is still walked, so without this the read printed a closed answer
    // exactly like an open one. An `<abbr>`'s expansion is its `title`, which the read dropped
    // from a sentence ("handled by the DCN team"). Neither touches the id (`alohaIdFor` hashes
    // the xpath or the authored id, never attributes).
    try {
      const nativeTag = element.tagName.toLowerCase();
      if (isDetailsSummary(element)) descriptor.attributes["aloha-details"] = element.parentElement.open ? "open" : "closed";
      else if (nativeTag === "abbr") {
        const title = element.getAttribute("title");
        if (title && title.trim()) descriptor.attributes["title"] = title;
      }
    } catch {}

    const lowerTag = element.tagName.toLowerCase();
    if (isTextInput(element)) {
      descriptor.isInput = true;
      descriptor.inputData = extractInputData(element);
    }
    if (isMultilineInput(element)) {
      descriptor.isTextarea = true;
      descriptor.inputData = extractInputData(element);
    }
    if (isSelectElement(element)) {
      descriptor.isSelect = true;
      if (lowerTag === "select") {
        const select = element;
        descriptor.optionData = {
          options: Array.from(select.options || []).map((option) => ({
            value: option.value,
            text: option.textContent || "",
            selected: option.selected,
            // The `<optgroup label>` an option sits under: "Riga" under Europe and "Riga"
            // under Asia are two different choices.
            group: option.parentElement && option.parentElement.tagName && option.parentElement.tagName.toLowerCase() === "optgroup"
              ? (option.parentElement.label || option.parentElement.getAttribute("label") || "") : ""
          })),
          multiple: select.multiple || false
        };
      } else
        descriptor.optionData = {
          options: [],
          multiple: element.getAttribute("aria-multiselectable") === "true"
        };
    }
    if (lowerTag === "option") {
      descriptor.isOption = true;
      const option = element;
      descriptor.optionData = {
        value: option.value,
        text: truncateText(element.textContent || ""),
        selected: option.selected
      };
    }
    if (isFileInputLike(element)) descriptor.isFileInput = true;
    if (isContentEditableHost(element)) descriptor.isEditableHost = true;
    const hiddenToggle = lowerTag === "label" ? hiddenToggleOf(element) : null;
    if (hiddenToggle) {
      const data = extractInputData(hiddenToggle);
      descriptor.inputData = { type: data.type, value: "", placeholder: "", required: false, disabled: data.disabled,
        readonly: false, multiline: false, checked: data.checked, indeterminate: data.indeterminate };
    }

    let highlighted = false;
    descriptor.isVisible = isElementVisible(element);
    if (descriptor.isVisible) {
      descriptor.isTopElement = isTopElement(element);
      const isFormElement = descriptor.isInput || descriptor.isTextarea || descriptor.isSelect || descriptor.isFileInput;
      const role = element.getAttribute("role");
      const isMenuContainer = role === "menu" || role === "menubar" || role === "listbox";
      const isMenuItem = role === "option" || role === "menuitem" || role === "menuitemcheckbox" || role === "menuitemradio";
      const isToggleRole = role === "switch" || role === "checkbox" || role === "radio" || !!hiddenToggle;
      const hasCheckedState = element.hasAttribute("aria-checked") || element.hasAttribute("aria-pressed");
      descriptor.isInteractive = isFormElement || hiddenToggle ? true : isInteractive(element);
      // Words of the control around it (`isWordsOfControl`): its text is in that control's now, so
      // the read prints it there and not again on a line of its own (the serializer's
      // `wordsHeld`). Not part of the id (`alohaIdFor` never hashes attributes).
      try {
        if (descriptor.isInteractive && isWordsOfControl(element)) descriptor.attributes["aloha-words"] = "1";
      } catch {}
      // A LABEL'S FIELD, shown: whether the field's line says the label's words (`named`: its
      // name is this label's text, as `findAssociatedLabelText` gave it, and the walk prints it,
      // `printsAsControl`) or none of them (`select`, `button`: ``fieldApartOf``), so the read
      // prints the label's words once (the serializer's `labelLine`). A label that holds the field
      // it names says so (`aloha-field-inside`): the field's node is then under it.
      try {
        const control = lowerTag === "label" ? element.control : null;
        if (control && isElementVisible(control)) {
          const apart = fieldApartOf(element, false);
          if (apart) descriptor.attributes["aloha-field"] = apart;
          else if (namesItsField(element)) {
            descriptor.attributes["aloha-field"] = "named";
            if (element.contains(control)) descriptor.attributes["aloha-field-inside"] = "1";
          }
        }
      } catch {}
      // The genuine actionable signal, captured BEFORE the text-content promotion below. Only
      // truly actionable elements are probed for occlusion: a covered paragraph promoted to
      // "interactive" purely for emission is not something to annotate as "dismiss to interact".
      const genuinelyActionable = descriptor.isInteractive;
      if (descriptor.isInteractive)
        try {
          descriptor.textOfFirstDescendant = getFirstDescendantText(element);
        } catch {}
      attachComprehensiveText(descriptor, element);
      // A wrapper with no words but a code block's has no text of its own: the block prints them.
      if (CODE_BLOCKS && !descriptor.comprehensiveText && descriptor.textContent && holdsVisiblePre(element)) descriptor.textContent = "";
      descriptor.textContent = descriptor.comprehensiveText || descriptor.textContent;

      // The words that size the element: its text as it was before inline code and a control's
      // inner words joined it (`plainTextOf`), so that which element is promoted to a label of
      // its own, which is highlighted for lacking text, and which card is no label for the text
      // under it stay what they were. The read prints the whole text. Read only where a test
      // asks for it.
      let sizing;
      const sizingText = () => (sizing !== undefined ? sizing : (sizing = plainTextOf(element, descriptor.comprehensiveText || "")));

      // Never a line of code (a highlighter's span holding a long comment), nor an element
      // holding a code block (a list item whose label would swallow the code): both print as
      // part of the block.
      if (!descriptor.isInteractive) {
        const t = element.tagName.toLowerCase();
        if (["span", "li", "h1", "h2", "h3", "h4", "h5", "h6", "button"].includes(t) && sizingText().length > 15
          && !(CODE_BLOCKS && (element.closest("pre") || holdsVisiblePre(element)))) {
          descriptor.isInteractive = true;
          // One in inline code is words of the line the code is in, as the code is (`isInlineCode`):
          // a list item's or a cell's line says them now (`aloha-words`, as `isWordsOfControl`).
          try {
            const code = element.parentElement && element.parentElement.closest("code");
            if (code && isInlineCode(code)) descriptor.attributes["aloha-words"] = "1";
          } catch {}
        }
      }
      if (!descriptor.bounds) {
        const rect = getBoundingRect(element);
        if (rect)
          descriptor.bounds = {
            x: rect.x,
            y: rect.y,
            width: rect.width,
            height: rect.height,
            top: rect.top,
            right: rect.right,
            bottom: rect.bottom,
            left: rect.left
          };
      }
      if (descriptor.isInViewport === void 0) descriptor.isInViewport = isInViewport(element, -1);
      // Independently of the (lenient) isTopElement heuristic, hit-test whether an actionable
      // element is fully covered by something else — a real modal/overlay is typically a sibling
      // of the content, which isTopElement's same-parent leniency would wave through. The probe
      // reports an occluder only when every sampled point (the same geometry the click path uses)
      // is covered, so it never flags an element the click could still reach; the covering element
      // is resolved to a compact reference after the walk (aloha-ids are assigned then).
      // probeOccluder discards points outside the viewport, so no separate in-viewport gate.
      if (genuinelyActionable) {
        const cover = probeOccluder(element);
        if (cover) descriptor.__occluderEl = cover;
      }
      // Capture scroll geometry for any visible element. Unlike occlusion this is NOT gated on
      // actionability: a scroll container is usually a non-interactive div, which is exactly the
      // node that needs the annotation so the agent can target it and read its position.
      const scroll = getScrollDescriptor(element);
      if (scroll) descriptor.scroll = scroll;
      // The read's duplicate checks (the serializer's `textDuplicatesDescendants`) compare, and
      // a label's length is measured by, the same text: where it differs from the text the read
      // prints, it goes too (`aloha-plain`), so a card whose paragraph holds inline code is no
      // copy of the lines under it, and a label inline code made longer is cut where it was.
      // Not part of the id (`alohaIdFor` never hashes attributes).
      try {
        if (sizingText() !== (descriptor.comprehensiveText || "")) descriptor.attributes["aloha-plain"] = sizingText();
      } catch {}
      // The text as the page sets it, where its punctuation stands right after a word
      // (`setAgainst`): what the read prints for the element's text (`aloha-shown`). Every test
      // that compares or measures the text keeps the text joined part by part. Not for a text
      // longer than the read prints whole (`SHOWN_TEXT_MAX`).
      try {
        const shown = shownComprehensiveTextCache.get(element);
        if (shown && shown !== (descriptor.comprehensiveText || "") && (descriptor.comprehensiveText || "").length <= SHOWN_TEXT_MAX)
          descriptor.attributes["aloha-shown"] = shown;
      } catch {}
      const isInteractiveWithoutText = !!descriptor.isInteractive && !sizingText().trim().length;
      if (descriptor.isTopElement || isFormElement || isMenuContainer || isMenuItem || isToggleRole || hasCheckedState || isInteractiveWithoutText)
        highlighted = maybeHighlightNode(descriptor, element, parentIframe, inheritedHighlight);
      descriptor.isHighlighted = highlighted;
      // A highlighted container is sized after the walk (`transparent`).
      if (highlighted && sizingText() !== (descriptor.comprehensiveText || "")) descriptor.__sizingText = sizingText();
    } else {
      descriptor.isInteractive = false;
      descriptor.isHighlighted = false;
    }

    if (element.tagName) {
      const recurseTag = element.tagName.toLowerCase();
      if (recurseTag === "iframe")
        try {
          const iframe = element;
          const iframeDoc = iframe.contentDocument || iframe.contentWindow?.document;
          if (iframeDoc && iframeDoc.body) {
            let selector = "iframe";
            if (iframe.id) selector = `iframe#${iframe.id}`;
            else if (iframe.src) selector = `iframe[src="${iframe.src.replace(/[^\w-]/g, "\\$&")}"]`;
            else if (iframe.name) selector = `iframe[name="${iframe.name}"]`;
            const childContextPath = [...contextPath, { type: "iframe", selector }];
            for (const child of iframeDoc.body.childNodes) {
              const childId = walkNode(child, iframe, false, childContextPath, "/body");
              if (childId) descriptor.children.push(childId);
            }
          }
        } catch {}
      else if (
        element.isContentEditable ||
        element.getAttribute("contenteditable") === "true" ||
        element.id === "tinymce" ||
        element.classList.contains("mce-content-body") ||
        (recurseTag === "body" && element.getAttribute("data-id")?.startsWith("mce_"))
      )
        for (const child of element.childNodes) {
          const childId = walkNode(child, parentIframe, highlighted, contextPath, xpath);
          if (childId) descriptor.children.push(childId);
        }
      else {
        const el = element;
        if (el.shadowRoot) {
          descriptor.shadowRoot = true;
          const childContextPath = [...contextPath, { type: "shadowRoot", index: 0 }];
          for (const child of el.shadowRoot.childNodes) {
            const childId = walkNode(child, parentIframe, highlighted || inheritedHighlight, childContextPath, xpath);
            if (childId) descriptor.children.push(childId);
          }
        }
        for (const child of element.childNodes) {
          const childId = walkNode(child, parentIframe, highlighted || inheritedHighlight, contextPath, xpath);
          if (childId && !descriptor.children.includes(childId)) descriptor.children.push(childId);
        }
      }
    }

    if (descriptor.tagName === "a" && descriptor.children.length === 0 && !descriptor.attributes.href) {
      const rect = getBoundingRect(element);
      const el = element;
      if (!((rect && rect.width > 0 && rect.height > 0) || el.offsetWidth > 0 || el.offsetHeight > 0)) return null;
    }

    // The outermost visible `<pre>` reads its text whole, once its controls have their ids. Its
    // name goes with it, which the read prints when it keeps the block (a scroll box): only a
    // likely control has its attributes copied above.
    if (CODE_BLOCKS && tag === "pre")
      try {
        if (printsAsCodeBlock(element)) {
          descriptor.preformatted = preformattedSegmentsOf(element);
          for (const name of ["aria-label", "aria-placeholder", "title"]) {
            const value = element.getAttribute(name);
            if (value && descriptor.attributes[name] === undefined) descriptor.attributes[name] = value;
          }
        }
      } catch {}

    const id = alohaIdFor(descriptor, element);
    nodeMap[id] = descriptor;
    orderedIds.push(id);
    try {
      element.setAttribute("aloha-id", id);
      descriptor.attributes["aloha-id"] = id;
    } catch {}
    if (DEBUG && SEMANTIC_STRUCTURE_TAGS.has(descriptor.tagName || ""))
      console.log("[DOM Debug] Semantic tag ADDED to map:", descriptor.tagName, "id=" + id, "children=" + descriptor.children.length);
    return id;
  }

  // Everywhere the walk can reach, because that is everywhere resolveElement can: it searches the
  // top document, THEN shadow roots, THEN same-origin iframes. An element dropped from a later walk
  // keeps its attribute, and an id the model carries over from an earlier read finds that corpse
  // instead of nothing — a hidden zero-rect node clicked at (0,0) with a success receipt, which is
  // bcb8b75 reached by a second route. Derived ids make it likelier, not rarer: the same markup on
  // two pages of one site hashes to one id.
  clearStaleAlohaIds(document);
  caches.clearCache();
  const rootId = walkNode(document.body);
  // Resolve each occluded node's covering element to a compact reference now that every node
  // has its aloha-id assigned (so the occluder can be named, and made actionable when tracked).
  // HOW MANY NODES EACH COVER HIDES, and whether the cover is itself full of controls. A
  // backdrop or a cookie wall hides many nodes and holds no controls -- close it. A sticky
  // product panel, a drawer, a dialog with a form hides a few nodes and holds the controls the
  // task needs -- use it. The legend needs both numbers to say which is which.
  const coveredCountByEl = new Map();
  for (const occId in nodeMap) {
    const occNode = nodeMap[occId];
    if (!occNode || !occNode.__occluderEl) continue;
    coveredCountByEl.set(occNode.__occluderEl, (coveredCountByEl.get(occNode.__occluderEl) || 0) + 1);
  }
  const controlCountOf = (el) => {
    try {
      return Math.min(99, el.querySelectorAll(
        "a[href], button, input:not([type=hidden]), select, textarea, [role=button], [role=link], [role=tab], [role=menuitem], [role=option]"
      ).length);
    } catch { return 0; }
  };
  for (const occId in nodeMap) {
    const occNode = nodeMap[occId];
    if (!occNode || !occNode.__occluderEl) continue;
    const cover = occNode.__occluderEl;
    delete occNode.__occluderEl;
    const coveredCount = coveredCountByEl.get(cover) || 1;
    try {
      const isPageRoot = (el) =>
        !el || el === document.body || el === document.documentElement ||
        ["body", "html", "head", "main"].includes((el.tagName || "").toLowerCase());
      let named = cover;
      for (let hops = 0; named && !isPageRoot(named) && hops < 4; hops++) {
        const identity = named.getAttribute && (named.getAttribute("aloha-id") || named.id || named.getAttribute("aria-label") || named.getAttribute("role"));
        if (identity || (named.textContent || "").trim().length > 0) break;
        named = named.parentElement;
      }
      if (isPageRoot(named)) {
        // Covered by a bare/anonymous overlay that resolves up to the page root — name it
        // generically rather than quoting the entire page's text back to the model.
        occNode.occludedBy = { alohaId: null, tag: "overlay", role: null, text: null, coveredCount: coveredCount, controlCount: 0 };
      } else {
        occNode.occludedBy = {
          alohaId: (named.getAttribute && named.getAttribute("aloha-id")) || null,
          tag: (named.tagName || "").toLowerCase() || "overlay",
          role: (named.getAttribute && named.getAttribute("role")) || null,
          text: ((named.getAttribute && named.getAttribute("aria-label")) || named.textContent || "").trim().slice(0, 60) || null,
          coveredCount: coveredCount,
          controlCount: controlCountOf(named)
        };
      }
    } catch {}
  }
  if (DEBUG) {
    const semanticCounts = {};
    for (const id in nodeMap) {
      const descriptor = nodeMap[id];
      if (descriptor && SEMANTIC_STRUCTURE_TAGS.has(descriptor.tagName || ""))
        semanticCounts[descriptor.tagName || "unknown"] = (semanticCounts[descriptor.tagName || "unknown"] || 0) + 1;
    }
    console.log("[DOM Debug] Semantic tags in final map:", semanticCounts);
  }
  return { rootId, map: nodeMap, order: orderedIds };
};
    const { map, order } = collectDomTree(\#(collectAllInteractive), \#(debug));

    const debugStats = {
      totalNodes: 0,
      interactiveNodes: 0,
      highlightedNodes: 0,
      excludedNodes: 0,
      visibleNodes: 0,
      inViewportNodes: 0,
      topElementNodes: 0,
      nodesWithText: 0,
      byTagName: {},
      excludedByTag: {},
      interactiveByTag: {}
    };

    const parentOf = new Map();
    for (const id in map) {
      const node = map[id];
      if (!node || !Array.isArray(node.children)) continue;
      for (const childId of node.children) parentOf.set(childId, id);
    }
    // (A `transparent` container -- see below -- is highlighted and still does not swallow.)
    const hasHighlightedAncestor = (id) => {
      let p = parentOf.get(id);
      while (p) {
        const n = map[p];
        if (n && n.isHighlighted && !transparent.has(p)) return true;
        p = parentOf.get(p);
      }
      return false;
    };

    const SEMANTIC_STRUCTURE_TAGS = new Set([
      'header', 'footer', 'aside', 'main', 'article', 'section', 'nav', 'fieldset'
    ]);

    // A PAGE-SIZED CONTAINER IS NOT A CONTROL. A wrapper the walker found interactive only because
    // the page listens for clicks on it -- React puts `onclick` on its root `<div id="root">`, and a
    // delegated handler or a `cursor:pointer` wrapper does the same -- was highlighted like a
    // button, and every non-interactive node under a highlighted node is dropped below (the control's
    // label carries its text). For a control that is right; for a wrapper around the whole page it
    // dropped the page's content: saucedemo.com's inventory read showed the product links and "Add
    // to cart" buttons but no price and no description, all of it folded into the root's label and
    // cut to "[Open Menu Close Menu Swag Labs Produc... [content truncated, 1230 chars hidden] ...]"
    // (W4 seed saucedemo-sort-cheapest, 2026-10-18); demoqa's submission output reached the model
    // the same way. Only a wrapper that is not itself a link, button or form control and carries no
    // widget role is considered:
    //   - with four or more highlighted controls inside it (CONTAINER_CONTROLS) it is a REGION, not a
    //     control -- React's root, demoqa's whole form: it is not highlighted, renders no line of its
    //     own, and the text under it renders as content;
    //   - with two or three controls and more text than a label line shows whole (CONTAINER_TEXT_MIN)
    //     it may still be a clickable card, so it keeps its line and its id, but it no longer
    //     swallows the text under it (`transparent`).
    const CONTAINER_TEXT_MIN = 220;
    const CONTAINER_CONTROLS = 4;
    const WIDGET_ROLES = new Set(['button', 'link', 'menuitem', 'menuitemradio', 'menuitemcheckbox', 'radio', 'checkbox', 'tab',
      'switch', 'slider', 'spinbutton', 'combobox', 'searchbox', 'textbox', 'listbox', 'option', 'scrollbar', 'menu', 'menubar',
      'tablist', 'radiogroup', 'tree', 'treeitem', 'grid', 'gridcell', 'row', 'dialog', 'alertdialog']);
    const CONTROL_TAGS = new Set(['a', 'button', 'input', 'select', 'textarea', 'summary', 'label', 'option', 'details', 'iframe']);
    const controlsInside = (id, limit) => {
      let found = 0;
      const stack = (map[id].children || []).slice();
      while (stack.length && found < limit) {
        const child = map[stack.pop()];
        if (!child) continue;
        if (child.isHighlighted && child.isInteractive) found++;
        if (Array.isArray(child.children)) for (const grandchild of child.children) stack.push(grandchild);
      }
      return found;
    };
    //   - an editor (a contenteditable host) is never a region: it is the field page_type types
    //     into, and a message body holding four links lost its id (W5 client review);
    //   - a clickable table row (`<tr onclick>`) holding four or more controls keeps its line and
    //     id as a transparent container: the row is what opens the item, its buttons act on it.
    const transparent = new Set();
    for (const id in map) {
      const nodeData = map[id];
      if (!nodeData) continue;
      // Its words as they were before inline code and a control's inner words joined its text
      // (`sizingText`), when they differ: the walk's own note, not part of the node.
      const sizingText = nodeData.__sizingText !== undefined ? nodeData.__sizingText : (nodeData.comprehensiveText || '');
      delete nodeData.__sizingText;
      if (!nodeData.isHighlighted || nodeData.type === 'TEXT_NODE') continue;
      if (CONTROL_TAGS.has(nodeData.tagName || '') || nodeData.isInput || nodeData.isTextarea || nodeData.isSelect || nodeData.isFileInput) continue;
      if (nodeData.isEditableHost) continue;
      const role = String((nodeData.attributes && nodeData.attributes.role) || '').trim().toLowerCase();
      if (role && WIDGET_ROLES.has(role)) continue;
      const controls = controlsInside(id, CONTAINER_CONTROLS);
      if (controls >= CONTAINER_CONTROLS && nodeData.tagName === 'tr') transparent.add(id);
      else if (controls >= CONTAINER_CONTROLS) nodeData.isHighlighted = false;
      else if (controls >= 2 && sizingText.length > CONTAINER_TEXT_MIN) transparent.add(id);
    }

    // UNDER A CODE BLOCK (`preformatted`) only what prints in its lines or above it stays: a
    // control, a scroll box. Its text nodes and the highlighter's spans are the block's text
    // already. The block itself is never folded into a control's label: that label leaves the
    // code out (getFirstDescendantText), so the block is where the code is read. An `<iframe>` in
    // it is a document of its own, which the block's text does not hold: it stays, and prints
    // after the block as any frame does.
    const insideCodeBlock = new Set();
    if (CODE_BLOCKS) for (const id in map) {
      const nodeData = map[id];
      if (!nodeData || !nodeData.preformatted) continue;
      const stack = (nodeData.children || []).slice();
      while (stack.length) {
        const childId = stack.pop();
        const child = map[childId];
        if (insideCodeBlock.has(childId) || (child && child.tagName === 'iframe')) continue;
        insideCodeBlock.add(childId);
        if (child && Array.isArray(child.children)) for (const grandchild of child.children) stack.push(grandchild);
      }
    }

    const excludedNodes = new Set();
    for (const id in map) {
      const nodeData = map[id];
      if (!nodeData) continue;

      const tag = nodeData.tagName || (nodeData.type === 'TEXT_NODE' ? 'text' : 'unknown');

      if (DEBUG) {
        debugStats.totalNodes++;
        debugStats.byTagName[tag] = (debugStats.byTagName[tag] || 0) + 1;
        if (nodeData.isInteractive) {
          debugStats.interactiveNodes++;
          debugStats.interactiveByTag[tag] = (debugStats.interactiveByTag[tag] || 0) + 1;
        }
        if (nodeData.isHighlighted) debugStats.highlightedNodes++;
        if (nodeData.isVisible) debugStats.visibleNodes++;
        if (nodeData.isInViewport) debugStats.inViewportNodes++;
        if (nodeData.isTopElement) debugStats.topElementNodes++;
        if ((nodeData.comprehensiveText || '').trim().length > 0) debugStats.nodesWithText++;
      }

      if (CODE_BLOCKS && insideCodeBlock.has(id) && !nodeData.isInteractive && !nodeData.scroll) {
        excludedNodes.add(id);
        continue;
      }
      if (CODE_BLOCKS && nodeData.preformatted) continue;

      if (SEMANTIC_STRUCTURE_TAGS.has(tag)) {
        if (DEBUG) {
          console.log('[DOM Debug] Preserving semantic tag:', tag, 'id=' + id);
        }
        continue;
      }

      if (hasHighlightedAncestor(id) && !nodeData.isInteractive) {
        excludedNodes.add(id);
        if (DEBUG) {
          debugStats.excludedNodes++;
          debugStats.excludedByTag[tag] = (debugStats.excludedByTag[tag] || 0) + 1;
        }
      }
    }

    if (DEBUG) {
      console.log('[DOM Debug] Stats:', JSON.stringify(debugStats, null, 2));
      console.log('[DOM Debug] Interactive elements by tag:', debugStats.interactiveByTag);
      console.log('[DOM Debug] Excluded elements by tag:', debugStats.excludedByTag);
    }

    const resolvedChildrenCache = new Map();
    function getResolvedChildren(nodeId) {
      if (resolvedChildrenCache.has(nodeId)) return resolvedChildrenCache.get(nodeId);

      const nodeData = map[nodeId];
      if (!nodeData || !Array.isArray(nodeData.children)) {
        resolvedChildrenCache.set(nodeId, []);
        return [];
      }

      const resolved = [];
      for (const childId of nodeData.children) {
        if (excludedNodes.has(childId)) {

          resolved.push(...getResolvedChildren(childId));
        } else {
          resolved.push(childId);
        }
      }
      resolvedChildrenCache.set(nodeId, resolved);
      return resolved;
    }

    const RESOLVE_CACHE = new Map();
    function calculateDistanceToViewport(bounds) {
      if (!bounds) return Infinity;
      const viewportHeight = window.innerHeight || document.documentElement.clientHeight || 1080;
      if (bounds.top >= 0 && bounds.bottom <= viewportHeight) return 0;
      if (bounds.bottom < 0) return bounds.bottom;
      if (bounds.top > viewportHeight) return bounds.top - viewportHeight;
      return 0;
    }

    function determineViewportBorder(bounds) {
      if (!bounds) return 'none';
      const viewportHeight = window.innerHeight || document.documentElement.clientHeight || 1080;
      if (bounds.bottom < 0) return 'top';
      if (bounds.top > viewportHeight) return 'bottom';
      return 'none';
    }

    const metadata = [];
    for (const id of order) {
      const nodeData = map[id];
      if (!nodeData) continue;

      if (excludedNodes.has(id)) continue;

      const bounds = nodeData.bounds || null;
      const textContent =
        typeof nodeData.textContent === 'string'
          ? nodeData.textContent
          : typeof nodeData.text === 'string'
          ? nodeData.text
          : '';
      const comprehensiveText = nodeData.comprehensiveText
      const hasText = (comprehensiveText || '').trim().length > 0;

      const isFormElement = !!(nodeData.isInput || nodeData.isTextarea || nodeData.isSelect || nodeData.isFileInput);
      const isClickable = !!nodeData.isInteractive;

      const distanceToViewportBorder = calculateDistanceToViewport(bounds);
      const viewportBorder = determineViewportBorder(bounds);

      const children = getResolvedChildren(id);

      const tagName = nodeData.tagName || (nodeData.type === 'TEXT_NODE' ? 'text' : 'unknown');
      const href = (nodeData.attributes && nodeData.attributes.href) || '';
      metadata.push({
        nodeType: nodeData.type || 'ELEMENT_NODE',
        id: id,
        children,
        element: {
          tagName,
          // THE PATH ONLY WHERE IT RESOLVES IN THIS DOCUMENT. The walker paths an iframe's
          // content from that frame's own body, and a shadow child from its HOST's path, so
          // either path handed to `document.querySelector` on the top document finds nothing
          // or -- worse -- finds a different element. The consumer is the receipt's selector
          // ladder, which records a selector for a replayer that has only the top document, so
          // a scoped node reports no path and the ladder falls back to saying nothing.
          xpath: (nodeData.contextPath && nodeData.contextPath.length) ? '' : (nodeData.xpath || ''),
          attributes: nodeData.attributes || {},
          href,
          textContent,
          childText: nodeData.childText || ''
        },
        positioning: {
          bounds,
          distanceToViewportBorder,
          viewportBorder,
          isInViewport: !!nodeData.isInViewport,
          isVisible: !!nodeData.isVisible,
          scroll: nodeData.scroll || null
        },
        interactivity: {
          isClickable,
          isInput: !!nodeData.isInput,
          isFormElement,
          isTextarea: !!nodeData.isTextarea,
          isSelect: !!nodeData.isSelect,
          isFileInput: !!nodeData.isFileInput,
          isTopElement: !!nodeData.isTopElement,
          isInteractive: !!nodeData.isInteractive,
          isHighlighted: !!nodeData.isHighlighted,
          occludedBy: nodeData.occludedBy || null
        },
        content: {
          hasText,
          textOfFirstDescendant: nodeData.textOfFirstDescendant || '',
          inputData: nodeData.inputData || null,
          optionData: nodeData.optionData || null,
          comprehensiveText: comprehensiveText || '',
          // Only a walk that reads code blocks says `preformatted` at all.
          ...(CODE_BLOCKS ? { preformatted: nodeData.preformatted || null } : {})
        }
      });
    }

    if (DEBUG) {
      const interactiveElements = metadata.filter(m => m.interactivity.isInteractive);
      const highlightedElements = metadata.filter(m => m.interactivity.isHighlighted);
      const visibleElements = metadata.filter(m => m.positioning.isVisible);

      console.log('[DOM Debug] Final metadata summary:');
      console.log('  - Total metadata entries:', metadata.length);
      console.log('  - Interactive elements:', interactiveElements.length);
      console.log('  - Highlighted elements:', highlightedElements.length);
      console.log('  - Visible elements:', visibleElements.length);

      console.log('[DOM Debug] Sample interactive elements:');
      interactiveElements.slice(0, 10).forEach(el => {
        console.log('  -', el.element.tagName, 'id=' + el.id, 'text="' + (el.content.comprehensiveText || '').slice(0, 50) + '"',
          'visible=' + el.positioning.isVisible, 'inViewport=' + el.positioning.isInViewport,
          'isTop=' + el.interactivity.isTopElement, 'highlighted=' + el.interactivity.isHighlighted);
      });

      const buttons = metadata.filter(m => m.element.tagName === 'button');
      console.log('[DOM Debug] Buttons found:', buttons.length);
      buttons.slice(0, 5).forEach(el => {
        console.log('  - Button id=' + el.id, 'interactive=' + el.interactivity.isInteractive,
          'text="' + (el.content.comprehensiveText || '').slice(0, 30) + '"',
          'visible=' + el.positioning.isVisible, 'highlighted=' + el.interactivity.isHighlighted);
      });

      const links = metadata.filter(m => m.element.tagName === 'a');
      console.log('[DOM Debug] Links found:', links.length);
      links.slice(0, 5).forEach(el => {
        console.log('  - Link id=' + el.id, 'interactive=' + el.interactivity.isInteractive,
          'href="' + (el.element.href || '').slice(0, 30) + '"',
          'text="' + (el.content.comprehensiveText || '').slice(0, 30) + '"');
      });
    }

    return metadata;
  })()
"""#
}
