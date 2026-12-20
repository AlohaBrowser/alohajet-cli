import Testing
@testable import BrowserTools

/// ALOHAJET_SEARCH_RESUBMIT: the page script that tells a search from a post. Its behaviour on a real page
/// (GET search, role=search, POST with a keywords field and a loose Search button exempt; a post-creating
/// POST form, a login form and "Place order" guarded) was checked in headless Chrome.
@Suite struct SearchResubmitTests {

    @Test func theScriptNamesTheControlAndKeepsPostsGuarded() {
        let js = SearchResubmit.script(alohaId: "12-ab\"c\\")
        #expect(js.contains(#"[aloha-id="12-abc"]"#), "quotes and backslashes cannot leave the selector")
        #expect(js.contains("closest('[role=search]')"))
        #expect(js.contains("input[type=password]"), "a form asking for a password is never exempt")
        #expect(js.contains("(form.getAttribute('method') || 'get').toLowerCase() === 'get'"))
        #expect(js.contains("catch (e) { return false; }"), "an error keeps the guard")
        // Clicks that submit nothing (run 10: a second "View profile" link, a facet link, an expand
        // button, a filter checkbox were refused as duplicate submissions).
        #expect(js.contains("if (tag === 'a' && type !== 'submit') return true;"))
        #expect(js.contains("(type === 'checkbox' || type === 'radio')"))
        #expect(js.contains("el.hasAttribute('aria-expanded')"))
    }
}
