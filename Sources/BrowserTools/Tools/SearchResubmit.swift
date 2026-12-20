import Foundation

// MARK: - A search can be run again (ALOHAJET_SEARCH_RESUBMIT)
//
// WHY. The duplicate-submit guard (``SubmittedForms``) refuses a click that would submit a form
// byte-identical to one this session already submitted -- the fix for a forum post created three times.
// It reads every form value on the page, so it cannot tell a post from a SEARCH. In OM2W run 9 (llmdex
// 50595303504 + 50595318670) it refused 22 re-runs of searches -- Super Lawyers' directory search,
// ZipRecruiter's and Amazon's job search, AKC's groomer finder, Merriam-Webster -- and those refusals
// were twice as common in the failing runs of flipping tasks as in their passing runs (0.32 vs 0.14).
// Running a search again creates nothing.
//
// WHAT. With the switch on, a click is exempt from the guard when the clicked control submits a search:
// it sits in a `role=search` landmark; or its form is a GET form, or names itself or a field search /
// query / keyword(s) / q / find -- and asks for no password; or, outside any form, the control itself
// reads Search / Find / Go / Apply / Update / Show N results. POST forms -- posting, ordering,
// messaging -- stay guarded.
//
// OFF BY DEFAULT. `ALOHAJET_SEARCH_RESUBMIT=1` turns it on.
public enum SearchResubmit {

    public static let environmentKey = "ALOHAJET_SEARCH_RESUBMIT"

    public static func isEnabled() -> Bool {
        guard let raw = getenv(environmentKey) else { return false }
        switch String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "yes", "on": return true
        default: return false
        }
    }

    /// The fixed script: true when the control `alohaId` submits a search (see above), else false.
    static func script(alohaId: String) -> String {
        let escaped = alohaId.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
        return """
        (function () {
          try {
            var el = document.querySelector('[aloha-id="\(escaped)"]');
            if (!el) return false;
            var SEARCHY = /(^|[^a-z])(search|query|keywords?|find)([^a-z]|$)|(^|[\\s_-])q($|[\\s_-])/i;
            function named(n) {
              if (!n || !n.getAttribute) return '';
              return [n.getAttribute('role'), n.getAttribute('type'), n.getAttribute('name'), n.id,
                      n.getAttribute('aria-label'), n.getAttribute('placeholder'), n.getAttribute('action'),
                      String(n.className || '')].filter(function (x) { return !!x; }).join(' ');
            }
            if (el.closest && el.closest('[role=search]')) return true;
            var form = el.form || (el.closest && el.closest('form'));
            if (form) {
              if (form.querySelector('input[type=password]')) return false;
              if (String(form.getAttribute('method') || 'get').toLowerCase() === 'get') return true;
              if (SEARCHY.test(named(form))) return true;
              var fields = form.querySelectorAll('input, textarea');
              for (var i = 0; i < fields.length; i++) { if (SEARCHY.test(named(fields[i]))) return true; }
              return false;
            }
            var label = String(el.innerText || el.value || el.getAttribute('aria-label') || '').trim();
            return /^(search|find|go|apply|apply filters|update|update results|(show|see|view)( all)?( [\\d,]+)? (results?|matches|jobs|homes|listings))$/i.test(label)
              || SEARCHY.test(named(el));
          } catch (e) { return false; }
        })()
        """
    }
}
