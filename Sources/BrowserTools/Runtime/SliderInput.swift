import Foundation
import ToolABI

// MARK: - page_type sets a native slider (ALOHAJET_SLIDER_INPUT)
//
// WHY. `page_type` refuses `<input type=range>` (it is not a text field), and a slider is how many sites
// set a distance, a price or a mileage range: 20 of run 7's tasks had native range inputs in their reads
// ("Max Slider", value="50000"). With no tool that sets one, the agent drags at coordinates, presses
// arrow keys or writes scripts: on Healthgrades (8244409b) it spent ~30 steps on a distance slider and
// never set it.
//
// WHAT. With the switch on, `page_type` on a native range input sets its value: the number in `text`,
// clamped to min/max and snapped to step, through the native value setter (so React-style pages see it),
// then `input` and `change` events -- what a user's drag ends with. The receipt says the value the
// slider now holds and its range. Any other element: `page_type` as before.
//
// CUSTOM SLIDERS (ALOHAJET_SLIDER_ARIA). Most sites draw their own slider: a `role=slider` handle on a track,
// no input at all. In OM2W run 14 (llmdex 51076020288 + 51076024758) the agent spent ~45 of 60 steps on
// Steam's review-playtime slider (c801d1c9: two `role=slider` handles, 0-100) -- arrow keys on the wrong
// element, clicks at coordinates, scripts -- and never set it; 5 tasks fought a slider, 2 failed. With this
// switch, `page_type` on a `role=slider` handle (or an element holding / inside one) sets it: Home / End for
// the ends, Page keys to get close, arrows to land, aria-valuenow re-read after each key (a React-style
// slider renders a moment later); the key events carry `keyCode` too, which older widget libraries (jQuery
// UI) read. When no key moves it, the handle is dragged along its track with pointer and mouse events. The
// receipt says the value it holds now, its range, and how it got there. Checked in headless Chrome on four
// kinds of mock slider (repro-fedex2/tools/aria_slider_check.mjs) and on Steam's live playtime slider
// (aria_slider_steam.mjs: first handle 0 -> 100 by keyboard).
//
// OFF BY DEFAULT. `ALOHAJET_SLIDER_INPUT=1` turns on native sliders, `ALOHAJET_SLIDER_ARIA=1` custom ones.
public enum SliderInput {

    public static let environmentKey = "ALOHAJET_SLIDER_INPUT"
    public static let ariaEnvironmentKey = "ALOHAJET_SLIDER_ARIA"

    public static func isEnabled() -> Bool { flag(environmentKey) }

    /// Whether `page_type` also sets custom `role=slider` widgets.
    public static func isAriaEnabled() -> Bool { flag(ariaEnvironmentKey) }

    static func flag(_ key: String) -> Bool {
        guard let raw = getenv(key) else { return false }
        switch String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "yes", "on": return true
        default: return false
        }
    }

    /// A JSON string literal (quotes, backslashes, U+2028/2029 and `</` escaped).
    static func literal(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s], options: [])) ?? Data("[\"\"]".utf8)
        let array = String(decoding: data, as: UTF8.self)
        return String(array.dropFirst().dropLast())
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(of: "\u{2029}", with: "\\u2029")
            .replacingOccurrences(of: "</", with: "<\\/")
    }

    /// The fixed script: `{range: false}` for anything but a slider it may set; else sets it. `native`: a
    /// native range input; `aria`: a custom `role=slider` handle (``ariaSource``).
    static func script(alohaId: String, text: String, native: Bool = true, aria: Bool = false) -> String {
        """
        (async function (id, text, NATIVE, ARIA) {
        \(aria ? ariaSource : "")
          // Through open shadow roots and same-origin frames: cars.com's sliders sit inside a web
          // component (run 8, fcf4952d: "Element ... not found").
          var sel = '[aloha-id="' + String(id).replace(/["\\\\]/g, '') + '"]';
          function deep(root, depth) {
            if (!root || depth > 6) return null;
            var hit = null;
            try { hit = root.querySelector(sel); } catch (e) {}
            if (hit) return hit;
            var all = [];
            try { all = root.querySelectorAll('*'); } catch (e) {}
            for (var i = 0; i < all.length; i++) {
              var n = all[i];
              if (n.shadowRoot) { var s = deep(n.shadowRoot, depth + 1); if (s) return s; }
              var tag = String(n.tagName).toLowerCase();
              if (tag === 'iframe' || tag === 'frame') {
                var d = null; try { d = n.contentDocument; } catch (e) {}
                if (d) { var f = deep(d, depth + 1); if (f) return f; }
              }
            }
            return null;
          }
          var el = deep(document, 0);
          if (!el) return { range: false };
          if (el.tagName !== 'INPUT' || String(el.type).toLowerCase() !== 'range') {
            return ARIA ? await ariaSlider(el, text) : { range: false };
          }
          if (!NATIVE) return { range: false };
          if (el.disabled) return { range: true, ok: false, why: 'disabled' };
          var want = parseFloat(String(text).replace(/[^0-9.\\-]/g, ''));
          var min = el.min === '' ? 0 : parseFloat(el.min), max = el.max === '' ? 100 : parseFloat(el.max);
          var step = (el.step === '' || el.step === 'any') ? 0 : parseFloat(el.step);
          if (!isFinite(want)) return { range: true, ok: false, why: 'not a number', min: min, max: max, value: el.value };
          var v = Math.min(max, Math.max(min, want));
          if (step > 0 && isFinite(step)) v = min + Math.round((v - min) / step) * step;
          var win = (el.ownerDocument && el.ownerDocument.defaultView) || window;
          var setter = Object.getOwnPropertyDescriptor(win.HTMLInputElement.prototype, 'value').set;
          setter.call(el, String(v));
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
          return { range: true, ok: true, value: el.value, min: min, max: max, asked: want };
        })(\(literal(alohaId)), \(literal(text)), \(native ? "true" : "false"), \(aria ? "true" : "false"))
        """
    }

    /// The custom-slider routine (the same as repro-fedex2/tools/aria_slider.js, checked there in Chrome).
    static let ariaSource = #"""
    async function ariaSlider(el, text) {
      const s = (el.getAttribute && el.getAttribute('role') === 'slider') ? el
        : (el.querySelector && el.querySelector('[role=slider]')) || (el.closest && el.closest('[role=slider]'));
      if (!s) return { range: false };
      const num = a => parseFloat(s.getAttribute(a));
      const now = () => parseFloat(s.getAttribute('aria-valuenow'));
      const min = num('aria-valuemin'), max = num('aria-valuemax');
      if (!isFinite(min) || !isFinite(max) || !isFinite(now()) || max <= min)
        return { range: true, aria: true, ok: false, why: 'the slider does not report aria-valuenow, -valuemin and -valuemax', value: s.getAttribute('aria-valuenow') };
      if (s.getAttribute('aria-disabled') === 'true') return { range: true, aria: true, ok: false, why: 'disabled', min, max, value: now() };
      const asked = parseFloat(String(text).replace(/[^0-9.\-]/g, ''));
      if (!isFinite(asked)) return { range: true, aria: true, ok: false, why: 'not a number', min, max, value: now() };
      const want = Math.min(max, Math.max(min, asked));
      const start = now();
      const sleep = ms => new Promise(r => setTimeout(r, ms));
      const CODES = { Home: 36, End: 35, PageUp: 33, PageDown: 34, ArrowLeft: 37, ArrowUp: 38, ArrowRight: 39, ArrowDown: 40 };
      const key = k => {
        for (const type of ['keydown', 'keyup']) {
          const ev = new KeyboardEvent(type, { key: k, code: k, bubbles: true, cancelable: true });
          Object.defineProperty(ev, 'keyCode', { get: () => CODES[k] });
          Object.defineProperty(ev, 'which', { get: () => CODES[k] });
          s.dispatchEvent(ev);
        }
      };
      const settle = async before => {
        for (let i = 0; i < 8; i++) { await sleep(25); if (now() !== before) return; }
      };
      try { s.focus(); } catch (e) {}
      let via = 'keyboard', stepSize = 0;
      if (want <= min || want >= max) { const b = now(); key(want <= min ? 'Home' : 'End'); await settle(b); }
      let usePage = true, stalls = 0;
      for (let i = 0; i < 400 && now() !== want; i++) {
        const cur = now(), up = want > cur;
        const far = usePage && Math.abs(want - cur) > (max - min) * 0.15;
        key(far ? (up ? 'PageUp' : 'PageDown') : (up ? 'ArrowRight' : 'ArrowLeft'));
        await settle(cur);
        const after = now();
        if (after === cur) {
          if (far) { usePage = false; continue; }
          if (++stalls >= 2) break;
          continue;
        }
        stalls = 0;
        if (!far) stepSize = Math.abs(after - cur);
        if (up ? after > want : after < want) {
          if (!far && Math.abs(after - want) > Math.abs(cur - want)) { key(up ? 'ArrowLeft' : 'ArrowRight'); await settle(after); }
          if (!far) break;
          usePage = false;
        }
      }
      if (now() === start && start !== want) {
        via = 'drag';
        let track = s.parentElement;
        for (let a = s.parentElement, d = 0; a && d < 4; a = a.parentElement, d++) {
          if (a.getBoundingClientRect().width >= s.getBoundingClientRect().width * 3) { track = a; break; }
        }
        const tr = track.getBoundingClientRect(), th = s.getBoundingClientRect();
        const x0 = th.left + th.width / 2, y = th.top + th.height / 2;
        const x1 = tr.left + (want - min) / (max - min) * tr.width;
        const fire = (target, type, x) => {
          const init = { bubbles: true, cancelable: true, clientX: x, clientY: y, button: 0, buttons: type.endsWith('up') ? 0 : 1, pointerId: 1, pointerType: 'mouse', isPrimary: true };
          target.dispatchEvent(type.startsWith('pointer') ? new PointerEvent(type, init) : new MouseEvent(type, init));
        };
        fire(s, 'pointerdown', x0); fire(s, 'mousedown', x0);
        for (let k = 1; k <= 12; k++) { const x = x0 + (x1 - x0) * k / 12; fire(document, 'pointermove', x); fire(document, 'mousemove', x); await sleep(10); }
        fire(document, 'pointerup', x1); fire(document, 'mouseup', x1);
        await settle(start);
      }
      const value = now();
      const tolerance = Math.max(stepSize, (max - min) / 200);
      return { range: true, aria: true, ok: Math.abs(value - want) <= tolerance + 1e-9 && value !== start || value === want,
               value, min, max, asked, via, moved: value !== start };
    }
    """#

    /// The receipt for a script result; nil when the element is not a native range input.
    static func receipt(alohaId: String, _ value: JSValue?) -> (output: String, isError: Bool)? {
        guard case .bool(true)? = value?["range"] else { return nil }
        func s(_ k: String) -> String {
            switch value?[k] {
            case .string(let x)?: return x
            case .number(let n)?: return n == n.rounded() ? String(Int(n)) : String(n)
            default: return "?"
            }
        }
        guard case .bool(true)? = value?["ok"] else {
            return ("Slider \"\(alohaId)\" was not set: \(s("why")) (range \(s("min"))–\(s("max")), now \(s("value"))). "
                    + "Pass the number to set in text.", true)
        }
        let note = s("value") == s("asked") ? "" : " (asked \(s("asked")); that is the slider's nearest allowed value)"
        // A custom slider says how it got there: the keyboard, or a drag along its track.
        let how: String = {
            guard case .bool(true)? = value?["aria"] else { return "" }
            return s("via") == "drag" ? " by dragging its handle" : " with the keyboard"
        }()
        return ("Set slider \"\(alohaId)\" to \(s("value"))\(note)\(how), range \(s("min"))–\(s("max")). "
                + "If the filter panel has an Apply or Update button, press it; then read the page to check the results.", false)
    }
}
