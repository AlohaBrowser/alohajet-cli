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
// slider now holds and its range. Any other element: `page_type` as before. A `role=slider` widget is not
// a native input and is left to clicks and keys.
//
// OFF BY DEFAULT. `ALOHAJET_SLIDER_INPUT=1` turns it on.
public enum SliderInput {

    public static let environmentKey = "ALOHAJET_SLIDER_INPUT"

    public static func isEnabled() -> Bool {
        guard let raw = getenv(environmentKey) else { return false }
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

    /// The fixed script: `{range: false}` for anything but a native range input; else sets it.
    static func script(alohaId: String, text: String) -> String {
        """
        (function (id, text) {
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
          if (!el || el.tagName !== 'INPUT' || String(el.type).toLowerCase() !== 'range') return { range: false };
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
        })(\(literal(alohaId)), \(literal(text)))
        """
    }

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
        return ("Set slider \"\(alohaId)\" to \(s("value"))\(note), range \(s("min"))–\(s("max")). "
                + "If the filter panel has an Apply or Update button, press it; then read the page to check the results.", false)
    }
}
