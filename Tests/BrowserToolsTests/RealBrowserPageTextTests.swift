import Foundation
import Testing
import CDP
import ToolABI
@testable import BrowserTools

// WORDS A READ USED TO LOSE, in a real headless Chromium, on reads with and without code blocks
// and with and without the DOM pre-clean:
// - inline code in a label, a row, an item, a link's or a button's name, and a long token of
//   inline code in a sentence;
// - the one text of a paragraph, a heading, a term or a description beside a link or an inline
//   element;
// - the texts beside inline elements in a row or an item, which printed again below its line, the
//   space before punctuation right after inline code, and the code in a label beside its field;
// - the marker of an inline element marked current in a row or an item, and the words of a label
//   that no field's line names;
// - the texts around a link or a control in a row or an item, which say where it goes, a label
//   around a field the page named itself, and inline elements beyond inline formatting.
// Each word prints once, in the page's order, and a link keeps its id in its place. Unit half:
// `PageTextTests`.
//
// The pages fit one screen: on a longer one a link at the window's bottom edge read as its words
// with no id, before this change as after it.
//
// Skipped without a browser, like `RealBrowserE2ETests`; `ALOHAJET_REQUIRE_BROWSER=1` makes a
// missing browser a failure.

private nonisolated let pageTextBrowserIsAvailable = ChromeLauncher().isAvailable
private nonisolated let pageTextBrowserIsRequired = ProcessInfo.processInfo.environment["ALOHAJET_REQUIRE_BROWSER"] == "1"

private let inlineCodeHTML = """
<!doctype html><html><head><title>Inline code</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Inline code</h1>
<table>
<tr><th>Name</th><th>Default</th></tr>
<tr><td>sep</td><td>defaults to <code>True</code></td></tr>
<tr><td><code>path_arg</code></td><td>the file to read</td></tr>
<tr><th>Use <code>th_code</code> here</th><td>keys</td></tr>
</table>
<ul>
<li>Run <code>make_install</code> first</li>
<li>Run <code>build_all_targets</code> before anything else in the build</li>
</ul>
<label><input type="checkbox"> Enable <code>strict_mode</code></label>
<dl><dt>Flag <code>--quiet</code></dt><dd>Print <code>all_out</code> output</dd></dl>
<h4>Short <code>h4c</code></h4>
<h2>The <code>open_fn()</code> function</h2>
<p>See <a href="#x1">the <code>fetch_api</code> API</a> for details.</p>
<div><a href="#x2">the <code>loose_code</code> guide</a></div>
<p><button type="button">Run <code>npm_test</code></button></p>
<span>Use the <code>--force_flag</code> option with care please</span>
<p>Doing <code><span>Derived</span> <span>=</span> <span>NewType('Derived',</span> <span>Original)</span></code> will make it.</p>
<figure><figcaption>Output of <code>ls_la</code></figcaption></figure>
<p>Keys <kbd>Ctrl</kbd>, output <samp>sample_out</samp>, var <var>n_var</var> too.</p>
<div onclick="void 0" style="cursor: pointer">Open <b>bold_word</b> card</div>
<p><a href="#ic"><span aria-hidden="true">icon_lig</span> Next_w</a></p>
<p><button type="button" style="cursor: pointer"><span aria-hidden="true">copy_lig</span> Copy_w</button></p>
<p>Linkp_w <a href="#ic2">Linked_w <code aria-hidden="true">icon_code</code></a> tail_w</p>
<table><tr><td>Cell_aw <code aria-hidden="true">cell_aria</code></td></tr></table>
<details style="cursor: pointer"><summary><img role="button" tabindex="0" aria-label="Toggle help" alt="" width="10" height="10"></summary><p role="tooltip">hidden_tip words</p> <span>hidden_inline</span></details>
</body></html>
"""

private let besideLinkHTML = """
<!doctype html><html><head><title>Beside links</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Beside links</h1>
<ul><li>Item <a href="#d16">li link</a></li></ul>
<table><tr><td>Cell <a href="#d17">td link</a></td><td>other</td></tr></table>
<p>See <a href="#d1">the docs</a></p>
<p><a href="#d2">The guide</a> explains more</p>
<p>Links: <a href="#d3">one</a> <a href="#d4">two</a> <a href="#d5">three</a></p>
<p>Notice <em>also</em> <a href="#d6">the notes</a></p>
<p>Price: <b>$5</b></p>
<dl>
<dt>Term <a href="#d7">dt link</a></dt><dd>Desc <a href="#d8">dd link</a></dd>
<dt><a href="#d9">only link</a> trailing</dt><dd>Several <a href="#d10">first</a> <a href="#d11">second</a> <a href="#d12">third</a></dd>
</dl>
<h2>About <a href="#d13">us</a></h2>
<h3><a href="#d14">Linked</a> heading</h3>
<p>Read <a href="#d15">the manual</a> today</p>
<figure><figcaption>Photo by <a href="#d18">Ann</a></figcaption></figure>
<p>Hello world</p>
<p title="tip">Titled <span style="display:inline-block;width:8px;height:8px"></span></p>
<p><span>Changed in version 2.4: </span>The copy is now made on every call.</p>
<ul><li><p>Paraword <a href="#d19">pi link</a></p></li><li><p><code>usr_code</code> - usr time</p></li></ul>
<details><summary>More_w</summary><p>Hidden_own <a href="#d20">h_link</a></p><p>Hidden_two <code>hid_code</code></p></details>
</body></html>
"""

/// The cases next to a promoted text wrapper (a `<span>` or a heading over fifteen characters,
/// which the read prints as a label of its own), where earlier changes printed words twice.
private let promotedHTML = """
<!doctype html><html><head><title>Promoted</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Promoted</h1>
<p>Opening <a href="#e1">link</a> <span>another long promoted span text</span></p>
<ul><li>Short <a href="#e2">here</a></li><li>A long list item that is promoted <a href="#e3">with a link</a></li></ul>
<h2>Long heading text promoted <a href="#e4">anchor</a></h2>
<dl><dt>Term <code>code_in_term</code> <span>a promoted span inside term</span></dt><dd>description</dd></dl>
<figure><figcaption>Caption <span>promoted span inside caption</span> <a href="#e5">source</a></figcaption></figure>
<h3>Heading <code>h3_code</code> <a href="#e6">permalink</a></h3>
<div><p><span>Changed in version 3.8: </span><code><span>ast.PyCF_ALLOW_TOP_LEVEL_AWAIT</span></code></p></div>
<p>Use <code><span>long_promoted_token_x</span></code></p>
<ul><li><p>If it exited (if <code><span>WIFEXITED_flag(status)</span></code> is true), return it.</p></li>
<li><p>Call <code><span>bullet_promoted_token</span></code></p></li></ul>
<table><tr><td>Pass <code><span>cell_promoted_token_name</span></code></td><td>other</td></tr></table>
</body></html>
"""

/// Inline code that holds a link, in a promoted item and in an item that prints as a bullet (the
/// shape of an API reference's list of adapters), an `<abbr>` with its expansion inside a link,
/// and a link whose title says its text with the code marked.
private let nestedHTML = """
<!doctype html><html><head><title>Nested</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Nested</h1>
<ul><li><a href="#f1"><code>as_ref_fn</code></a> converts from <code><a href="#f2">Option</a>&lt;inner_type&gt;</code> to <code><a href="#f3">Option</a>&lt;outer_type&gt;</code></li></ul>
<ul><li><a href="#g1" title="method as_mut_fn"><code>as_mut_fn</code></a> converts from <code><a href="#g2" title="shared reference">&amp;</a><a href="#g3" title="enum Option">Option</a>&lt;ref_type&gt;</code> to
<code><a href="#g4" title="enum Option">Option</a>&lt;<a href="#g5" title="shared reference">&amp;</a>deref_type::<a href="#g6" title="Deref Target">Target</a>&gt;</code></li></ul>
<p>Returns <code><a href="#f4">Vec</a>&lt;item_type&gt;</code> here.</p>
<div><a href="#f5" title="Template: Series"><abbr title="View this template">view_mark</abbr></a></div>
<p>Abbr <a href="#f6" title="See series"><abbr title="Expanded form">abbr_word</abbr></a> end.</p>
<div><a href="#h1" title="Iterating over `opt_type`">Iterating over <code>opt_type</code></a></div>
</body></html>
"""

/// An item that is one paragraph holding controls the walker prints, a clickable card whose
/// paragraph holds inline code, and cells whose paragraphs hold a link or inline code.
private let paragraphsHTML = """
<!doctype html><html><head><title>Paragraphs</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Paragraphs</h1>
<ul>
<li><p>Run <span role="button" tabindex="0">btn_r</span> then go</p></li>
<li><p>See <em role="link" tabindex="0">em_link</em> and <a href="#k1">a_link</a></p></li>
<li><p>Pick <small onclick="void 0">small_click</small> or not</p></li>
<li><p>Copy <span role="button" tabindex="0">npm_i</span></p></li>
<li><p>Wrapped <label><input type="checkbox"> chk_label</label></p></li>
</ul>
<div onclick="void 0" style="cursor: pointer"><h3>Card_title</h3><p>card body <code>card_code</code></p><a href="#k2">card_more</a></div>
<table>
<tr><td><p>cellp_word <a href="#k3">cl9</a></p></td><td>v1</td></tr>
<tr><td><p>Second <code>sc_code</code></p><p>two_paras <a href="#k4">tp10</a></p></td><td>v2</td></tr>
<tr><th><p>head_para <code>hp_code</code></p></th><td>v3</td></tr>
</table>
</body></html>
"""

/// Fields named by a label that holds inline code, a label around a list box, and an item whose
/// label, with its inline code, is longer than a control's label holds.
private let labelsHTML = """
<!doctype html><html><head><title>Labels</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Labels</h1>
<label><input type="text"> Name <code>lbl_code</code></label><br>
<label for="k5">Pick <code>for_code</code></label><input id="k5" type="text"><br>
<label>Prefix <code>pre_code</code> <select><option>s1</option></select></label>
<ul><li><label>Theme_w <select><option>t1</option></select></label> |</li></ul>
<table><tr><td><label>Cell_w <code>cl_code</code> <select><option>t2</option></select></label></td></tr></table>
<table><tr><th><label>Th_w <select><option>t3</option></select></label></th></tr></table>
<p><label>Para_w <code>pl_code</code> <select><option>p1</option></select></label></p>
<dl><dt><label>Term_w <select><option>d1</option></select></label></dt><dd>dd_w</dd></dl>
<label>Upload_w <code>file_code</code> <button type="button">Browse_b</button></label>
<label><select><option>o_sfx</option></select> Suffix_w <code>sfx_code</code></label>
<ul><li>The <code>TypeIs_x</code> form requires the narrowed type to be a subtype of the input type, while <code>TypeGuard_x</code> does not. The main reason is to allow for things like narrowing <code>list_object_x</code> to <code>list_str_x</code> even though the latter is not a subtype of the former.</li></ul>
</body></html>
"""

/// A term whose own text comes before a promoted wrapper and a pilcrow link, and a description
/// beside a pilcrow the page shows only on hover.
private let orderHTML = """
<!doctype html><html><head><title>Order</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }
a.pilcrow { visibility: hidden; } dd:hover > a.pilcrow { visibility: visible; }</style></head><body>
<h1>Order</h1>
<dl><dt>Entry: <span class="w"><span role="link" tabindex="0">START-DT alpha bravo charlie delta END-DT</span></span> <a href="#k6">&#182;</a></dt><dd>dd body</dd></dl>
<dl><dt>Security considerations:</dt><dd>see <a href="#k7">Section 17</a><a href="#k8" class="pilcrow">&#182;</a></dd></dl>
</body></html>
"""

/// Field labels longer than a field's name holds, with inline elements in them: wrapping a box,
/// naming one by `for`, and holding inline code.
private let longLabelsHTML = """
<!doctype html><html><head><title>Long labels</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Long labels</h1>
<label>Tell us about <b>your_d1 project</b>, including the team size, the main goals you want to reach this year, the tools you already use every day, the budget you have set aside, middleword_d1 and anything else that would help us understand what you need from the service before we call you back tailword_d1 <textarea></textarea></label>
<label for="d2">Describe the problem you saw in as much detail as you can, with the steps that bring it about, what you <em>expected_d2</em> to happen, what happened instead, the browser and the operating system you used, middleword_d2 and whether it happens every time or only now and then tailword_d2</label><input id="d2" type="text">
<label>Name the <code>d3_code</code> setting and say in full what it should hold, why the default does not fit the way your team works today, what you tried before, middleword_d3 and who else should know tailword_d3 <input type="text"></label>
<label>Short_d4 label with <code>d4_code</code> words that run to about one hundred and fifty characters in all, more or less, for the test <input type="text"></label>
</body></html>
"""

/// Sentences of text and inline code in a cell and an item, a text wrapper the walker promotes
/// in a cell, and one under an item it promotes.
private let sentencesHTML = """
<!doctype html><html><head><title>Sentences</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Sentences</h1>
<table><tr><td><div>Use_p1 <code>tdiv_code</code> here_p1</div></td><td>xcell_p1</td></tr></table>
<ul><li><div>Start_p2 <code>lidiv_code</code> tail_p2</div></li></ul>
<table><tr><td><span>Span_p3 <code>tspan_code</code> words_p3</span></td><td>y_p3</td></tr></table>
<ul><li><span>Item_p4 <code>lispan_code</code> words_p4</span> more_p4</li></ul>
<table><tr><td><div>See_p5 <code>link_code</code> <a href="#p5">docs_p5</a></div></td><td>z_p5</td></tr></table>
<table><tr><td><p>Use_g1 <code>g1_code</code> or <a href="#g1">g1_link</a> here</p></td><td>g1_x</td></tr></table>
<table><tr><td><p>Own_g3 <code>g3_code</code> <a href="#g3">g3_link</a></p></td><td>g3_x</td></tr></table>
<table><tr><th scope="row">First_p6</th><td>20<span>&#160;</span>February_p6 1991<span class="noprint"><span>;</span><span> </span>35 yr_p6 ago</span><span style="display:none"><span>&#160;</span>(<span>1991-02-20</span>)</span></td></tr>
<tr><th scope="row">Preview_p6</th><td>Release_p6 / 10 November<span class="noprint"><span>;</span><span> </span>43 dy_p6 ago</span></td></tr></table>
</body></html>
"""

/// Labels around a button: one the walker names by the label's text (an icon alone, a title
/// alone), one whose name is the page's own, and one with text of its own.
private let buttonLabelsHTML = """
<!doctype html><html><head><title>Button labels</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Button labels</h1>
<div><label>Closew_b1 <button type="button"><svg width="10" height="10"></svg></button></label></div>
<p><label>Expand_b2 <button type="button"><svg width="10" height="10"></svg></button></label></p>
<div><label><span>Spanned_b3</span> <button type="button"><svg width="10" height="10"></svg></button></label></div>
<div><label>Titled_b4 <button type="button" title="Tip_b4"><svg width="10" height="10"></svg></button></label></div>
<div><label>Codey_b5 <code>code_b5</code> <button type="button"><svg width="10" height="10"></svg></button></label></div>
<div><label>Hasaria_b6 <button type="button" aria-label="Arialbl_b6"><svg width="10" height="10"></svg></button></label></div>
<div><label>Texted_b7 <button type="button">Go_b7</button></label></div>
</body></html>
"""

/// Inline code and a text wrapper the walker promotes, one `<div>` down in a cell or an item.
private let blockDownHTML = """
<!doctype html><html><head><title>Block down</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Block down</h1>
<table><tr><td><div><span>Inner_q1 <code>dspan_code</code> words_q1</span></div></td><td>z_q1</td></tr></table>
<table><tr><td><div><div><span>Inner_q2 <code>ddspan_code</code> words_q2</span></div></div></td><td>z_q2</td></tr></table>
<table><tr><td><div><span>Inner_q3 <code>lkspan_code</code> words_q3</span> <a href="#q3">lk_q3</a></div></td><td>z_q3</td></tr></table>
<table><tr><td><div><b>Bold_q4</b> <code>bdiv_code</code></div></td><td>z_q4</td></tr></table>
<ul><li><div><span>Sp_q5</span> <code>lsdiv_code</code></div></li><li>other_q5</li></ul>
</body></html>
"""

/// Controls in an item, a row and a heading whose line says their words: a card with an inline
/// element, a clickable span and paragraph holding code, a `role="button"`.
private let controlsInLinesHTML = """
<!doctype html><html><head><title>Controls in lines</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Controls in lines</h1>
<ul><li><div onclick="void 0" style="cursor:pointer">Click_c1 <b>bold_c1</b> card_c1</div></li></ul>
<ul><li><span onclick="void 0" style="cursor:pointer">Click_c2 <code>code_c2</code> span_c2</span></li></ul>
<ul><li><div role="button" tabindex="0">Role_c3 <code>code_c3</code> btn_c3</div></li></ul>
<ul><li><p onclick="void 0" style="cursor:pointer">Para_c4 <code>code_c4</code> click_c4</p></li></ul>
<table><tr><td><div role="button" tabindex="0">Cellrole_c5 <code>code_c5</code> tail_c5</div></td></tr></table>
<h3><div role="button" tabindex="0">Headbtn_c6 <code>code_c6</code></div></h3>
</body></html>
"""

/// Labels whose field prints no line -- a button the page disabled, marked `aria-disabled` or
/// inert, a button named by `for`, a meter -- holding inline code or a key, and one around a button
/// that prints, for contrast.
private let unprintedFieldLabelsHTML = """
<!doctype html><html><head><title>Unprinted fields</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Unprinted fields</h1>
<div><label>Discode_n1 <code>dis_code_n1</code> <button type="button" disabled><svg width="10" height="10"></svg></button></label></div>
<div><label>Ariad_n2 <code>aria_code_n2</code> <button type="button" aria-disabled="true"><svg width="10" height="10"></svg></button></label></div>
<div><label>Inert_n3 <code>inert_code_n3</code> <button type="button" inert><svg width="10" height="10"></svg></button></label></div>
<div><label>Press_n4 <kbd>kbd_n4</kbd> <button type="button" disabled><svg width="10" height="10"></svg></button></label></div>
<div><label for="n5">Forlab_n5 <code>for_code_n5</code></label> <button id="n5" type="button" disabled><svg width="10" height="10"></svg></button></div>
<div><label>Meter_n6 <code>meter_code_n6</code> <meter value="0.5"></meter></label></div>
<div><label>Enab_n7 <code>enab_code_n7</code> <button type="button"><svg width="10" height="10"></svg></button></label></div>
</body></html>
"""

/// Lines past the cap whose new words fall in what the cut shows: an item and a heading that open
/// with inline code, a paragraph whose link holds code, and one whose link holds a bold word.
private func numbered(_ prefix: String) -> String {
    (0..<240).map { prefix + String(format: "%03d", $0) }.joined(separator: " ")
}

private let cutLinesHTML = """
<!doctype html><html><head><title>Cut lines</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Cut lines</h1>
<ul><li>Start_b01 <code>inserted_code_words_b01</code> \(numbered("l"))</li></ul>
<h3>Start_b02 <code>inserted_code_words_b02</code> \(numbered("h"))</h3>
<p>Start_b03 <a href="#b03"><code>inserted_code_words_b03</code> linkword</a> \(numbered("p"))</p>
<p>Start_b04 <a href="#b04">the <b>inserted_bold_words_b04</b> link</a> \(numbered("q"))</p>
</body></html>
"""

/// Paragraphs of a long text of their own beside twenty links, before them and after them.
private func links(_ name: String) -> String {
    (0..<20).map { "<a href=\"#\(name)\($0)\">\(name)link\(String(format: "%02d", $0))</a>" }.joined(separator: " ")
}

private let ownTextLinksHTML = """
<!doctype html><html><head><title>Own text and links</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Own text and links</h1>
<p>Own_o1 \((0..<300).map { "o" + String(format: "%03d", $0) }.joined(separator: " ")) \(links("o1"))</p>
<p>\(links("o2")) \((0..<300).map { "e" + String(format: "%03d", $0) }.joined(separator: " ")) End_o2</p>
</body></html>
"""

/// Items that are one paragraph of a long text of its own and twenty-five links, the text first or
/// last, shorter than the cap or past it, or of forty links alone; a cell and an item of two
/// paragraphs past the cap, the first a long text of its own and links.
private func ownWords(_ prefix: String, _ count: Int) -> String {
    (0..<count).map { prefix + String(format: "%03d", $0) }.joined(separator: " ")
}

private func names(_ prefix: String, _ count: Int = 25) -> String {
    (0..<count).map { "<a href=\"#\(prefix)\($0)\">\(prefix)Name\(String(format: "%02d", $0))</a>" }.joined(separator: " ")
}

private let longItemParagraphsHTML = """
<!doctype html><html><head><title>Long item paragraphs</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Long item paragraphs</h1>
<ul><li><p>\(ownWords("i", 120)) \(names("i"))</p></li></ul>
<ul><li><p>\(names("h")) \(ownWords("h", 300))</p></li></ul>
<ul><li><p>\(ownWords("g", 300)) \(names("g"))</p></li></ul>
<ul><li><p>\(names("k", 40))</p></li></ul>
<table><tr><td><p>\(ownWords("c", 240)) \(names("c", 5))</p></td><td>other_c</td></tr></table>
<ul><li><p>\(ownWords("d", 250)) \(names("d", 10))</p><p>\(ownWords("e", 30))</p></li></ul>
</body></html>
"""

/// Paragraphs past the cap with a link whose title says its words, around inline code or an
/// italic word, beside a link inline code made longer, or beside twenty-four links and a long text
/// of their own.
private let titledLinksHTML = """
<!doctype html><html><head><title>Titled links</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Titled links</h1>
<p>Start_t1 one <a href="#t1" title="Foo bar baz">Foo <code>bar</code> baz</a> <a href="#t1b"><code>inserted_long_code_t1</code> x_t1</a> two \(numbered("p"))</p>
<p><a href="#t2" title="the fetch API">the <code>fetch</code> API</a> \(names("f", 24)) \(ownWords("f", 300))</p>
<p><a href="#t3" title="Star Trek">the <i>Star Trek</i> franchise</a> \(names("s", 24)) \(ownWords("s", 300))</p>
</body></html>
"""

/// Labels around inline code or a key and a field under an `aria-hidden` box, which the walk
/// leaves out: a button in a `<span>` or a `<div>`, a text box.
private let hiddenFieldLabelsHTML = """
<!doctype html><html><head><title>Hidden fields</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Hidden fields</h1>
<div><label>Ahs_m1 <code>code_m1</code> <span aria-hidden="true"><button type="button"><svg width="10" height="10"></svg></button></span></label></div>
<div><label>Kah_m2 <kbd>kbd_m2</kbd> <span aria-hidden="true"><button type="button"><svg width="10" height="10"></svg></button></span></label></div>
<div><label>Iah_m3 <code>code_m3</code> <span aria-hidden="true"><input type="text"></span></label></div>
<div><label>Dah_m4 <code>code_m4</code> <div aria-hidden="true"><button type="button"><svg width="10" height="10"></svg></button></div></label></div>
</body></html>
"""

/// Paragraphs past the cap of one long text of their own beside a control under inline
/// formatting: after it, before it, three of them in a `<strong>`.
private let nestedControlsHTML = """
<!doctype html><html><head><title>Nested controls</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; } .btn { cursor: pointer; }</style></head><body>
<h1>Nested controls</h1>
<p>\(ownWords("na", 200)) <b><span onclick="void 0" class="btn">Ctl_na</span></b></p>
<p>\(ownWords("nb", 200)) <em><span role="button" tabindex="0">Ctl_nb</span></em></p>
<p><b><span onclick="void 0" class="btn">Ctl_nc</span></b> \(ownWords("nc", 200))</p>
<p>\(ownWords("nd", 250)) <strong><span role="button" tabindex="0">One_nd</span> <span role="button" tabindex="0">Two_nd</span> <span role="button" tabindex="0">Three_nd</span></strong></p>
</body></html>
"""

/// Items that are one paragraph past the cap, of a long text of its own, a label around a list box
/// or a button, and twenty links.
private let cutItemLabelsHTML = """
<!doctype html><html><head><title>Cut item labels</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Cut item labels</h1>
<ul><li><p>\(ownWords("la", 120)) <label>Sortby_la <select><option>sel_la</option></select></label> \(names("la", 20))</p></li></ul>
<ul><li><p>\(ownWords("lb", 120)) <label>Act_lb <button type="button">Go_lb</button></label> \(names("lb", 20))</p></li></ul>
<ul><li><p><label>First_lc <select><option>opt_lc</option></select></label> \(ownWords("lc", 120)) \(names("lc", 20))</p></li></ul>
</body></html>
"""

/// Headings past the label's cap whose own text sits between a link and a permalink or a second
/// link.
private let linkedHeadingsHTML = """
<!doctype html><html><head><title>Linked headings</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Linked headings</h1>
<h3 id="ha"><a href="#a">Hlink_ha</a> \(ownWords("ha", 40))<a class="headerlink" href="#ha">¶</a></h3>
<h2><a href="#b">Hlink_hb</a> \(ownWords("hb", 100)) <a href="#c">Hlink_hc</a></h2>
<h3 id="hd"><a href="#d">Hlink_hd</a> \(ownWords("hd", 200))<a class="headerlink" href="#hd">¶</a></h3>
</body></html>
"""

/// Cells whose paragraph or term, its own text beside a link, sits under a `<blockquote>`, a
/// `<dl>` or a `<section>`, short or past the cap.
private let wrappedCellsHTML = """
<!doctype html><html><head><title>Wrapped cells</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Wrapped cells</h1>
<table><tr><td><blockquote><p>Bq_ca own_ca words_ca <a href="#ca">Blink_ca</a></p></blockquote></td><td>c2_ca</td></tr></table>
<table><tr><td><dl><dt>Dt_cb own_cb words_cb <a href="#cb">Dlink_cb</a></dt><dd>dd_cb</dd></dl></td></tr></table>
<table><tr><td><section><p>\(ownWords("cc", 230)) <a href="#cc">Slink_cc</a></p></section></td></tr></table>
</body></html>
"""

/// Links whose title says the words of their text without its inline code, its bold or its italic.
private let titlesWithoutCodeHTML = """
<!doctype html><html><head><title>Titles without code</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Titles without code</h1>
<p>See <a href="#ta" title="the API_ta">the <code>fetch_ta</code> API_ta</a> now_ta.</p>
<p>See <a href="#tb" title="Foo_tb baz_tb">Foo_tb <b>bar_tb</b> baz_tb</a> now_tb.</p>
<p>The <a href="#tc" title="Quux_tc series_tc">Quux_tc <i>Gamma_tc</i> series_tc</a> ran_tc.</p>
<ul><li><a href="#td" title="Read_td docs_td">Read_td <code>code_td</code> docs_td</a></li></ul>
</body></html>
"""

/// A cell and an item past the cap whose paragraph holds inline code among its texts and links.
private let cutCodeCellsHTML = """
<!doctype html><html><head><title>Cut code cells</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Cut code cells</h1>
<table><tr><td><p>Start_ka <code>kcode_ka</code> \(ownWords("ka", 230)) \(names("ka", 5))</p></td></tr></table>
<ul><li><p>Start_kb <code>kcode_kb</code> \(ownWords("kb", 230)) \(names("kb", 5))</p><p>second_kb</p></li></ul>
</body></html>
"""

/// Cells past the cap whose paragraph or term, under a `<section>`, a `<dl>` or a `<blockquote>` or
/// not, is a long text of its own beside a control under inline formatting, words of the cell
/// before it or after it.
private let cutCellNestedControlsHTML = """
<!doctype html><html><head><title>Cut cell controls</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; } .btn { cursor: pointer; }</style></head><body>
<h1>Cut cell controls</h1>
<table><tr><td>\(ownWords("qa", 100)) <p>\(ownWords("pa", 260)) <b><span onclick="void 0" class="btn">Ctl_pa</span></b></p></td></tr></table>
<table><tr><td>\(ownWords("qb", 100)) <section><p>\(ownWords("pb", 260)) <b><span onclick="void 0" class="btn">Ctl_pb</span></b></p></section></td></tr></table>
<table><tr><td>\(ownWords("qc", 60)) <dl><dt>\(ownWords("pc", 260)) <b><span onclick="void 0" class="btn">Ctl_pc</span></b></dt><dd>dd_pc</dd></dl></td></tr></table>
<table><tr><td><blockquote><p>\(ownWords("pd", 260)) <em><span role="button" tabindex="0">Ctl_pd</span></em></p></blockquote> \(ownWords("qd", 120))</td></tr></table>
</body></html>
"""

/// A link whose title says its text without its inline code beside a name the page gives it too
/// (`aria-describedby`), or around words in `<span>`s, and a link of 450 words and 150 pieces of inline code, over the cap of the
/// text a read takes with its code and under it without.
private let namedLinksHTML = """
<!doctype html><html><head><title>Named links</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Named links</h1>
<p>See <a href="#na" title="Api_na now_na" aria-describedby="dna">Api_na <code>fetch_na</code> now_na</a> <span id="dna">Described_na</span> end_na.</p>
<p>Use <a href="#nc" title="Api_nc now_nc"><span>Api_nc</span> <code>fetch_nc</code> <span>now_nc</span></a> end_nc.</p>
<div><a href="#nb">\((0..<150).map { "\(ownWords("nb", 3 * $0 + 3).split(separator: " ").suffix(3).joined(separator: " ")) <code>kc\(String(format: "%03d", $0))</code>" }.joined(separator: " "))</a></div>
</body></html>
"""

/// Links whose title says their text without its inline code, beside a name the page gives them
/// (`aria-describedby`, `aria-labelledby`), their words in spans that take the link's pointer cursor.
private let titledNamedLinksHTML = """
<!doctype html><html><head><title>Titled named links</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Titled named links</h1>
<p><a href="#j12" title="the API_j12" aria-describedby="dj12"><span style="cursor:pointer">the</span> <code>fetch_j12</code> <span style="cursor:pointer">API_j12</span></a></p><span id="dj12">Desc_j12 words_j12</span>
<h2 id="hj08">Section_j08 heading_j08</h2><p><a href="#j08" title="Read more_j08" aria-labelledby="hj08 lj08"><span id="lj08">Read <code>mc_j08</code> more_j08</span></a></p>
</body></html>
"""

/// Controls and links inside a wrapper -- a `<label>` around its box, a `<span>` that is a button
/// or one the read promotes for its text -- under inline formatting beside the own text of a
/// paragraph or a term, alone or in a cell past the cap. A sign-up form's consent box opens it.
private let wrappedControlsHTML = """
<!doctype html><html><head><title>Wrapped controls</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; } .btn { cursor: pointer; }</style></head><body>
<h1>Wrapped controls</h1>
<p>By creating an account you accept the terms_m05. <strong><label><input type="checkbox" name="tos"> I accept_m05</label></strong></p>
<p>\(ownWords("ta", 250)) <b><label><input type="checkbox"> Chk_l01</label></b></p>
<p>\(ownWords("tq", 30)) <b><span role="button" tabindex="0">Act_l10 <a href="#l10">Inner_l10</a></span></b></p>
<p>\(ownWords("xe", 20)) <b><span onclick="void 0" class="btn">Pick_m04 <select><option>Opt_m04</option></select></span></b></p>
<p>\(ownWords("xj", 20)) <b><span role="button" tabindex="0">Menu_m10 <button>Inner_m10</button></span></b></p>
<p>\(ownWords("xa", 20)) <b><span>This is a long promoted span text with <a href="#m01">a link_m01</a> inside it</span></b></p>
<table><tr><td>\(ownWords("tk", 100)) <p>\(ownWords("tl", 250)) <b><span onclick="void 0" class="btn">Pick_l07 <input type="checkbox" aria-label="Box_l07"></span></b></p></td></tr></table>
<table><tr><td>\(ownWords("to", 60)) <dl><dt>\(ownWords("tp", 250)) <b><label><input type="checkbox"> Chk_l09</label></b></dt><dd>dd_l09</dd></dl></td></tr></table>
<table><tr><td>\(ownWords("tr", 100)) <p>\(ownWords("ts", 250)) <b><span role="button" tabindex="0">Act_l11 <a href="#l11">Inner_l11</a></span></b></p></td></tr></table>
<table><tr><td>\(ownWords("tt", 100)) <p>\(ownWords("tu", 250)) <b><span onclick="void 0" class="btn">Wrap_l12 <button>Btn_l12</button></span></b></p></td></tr></table>
<table><tr><td>\(ownWords("aq", 100)) <p>\(ownWords("ar", 250)) <b><label><input type="checkbox"> Chk_i08</label></b></p></td></tr></table>
<table><tr><td>\(ownWords("te", 100)) <p>\(ownWords("tf", 250)) <em><label><input type="radio" name="r"> Radio_l04</label></em></p></td></tr></table>
<table><tr><td>\(ownWords("tm", 120)) <section><p>\(ownWords("tn", 250)) <i><label><input type="checkbox"> Chk_l08</label></i></p></section></td></tr></table>
</body></html>
"""

/// More of them: several in one paragraph, one before the paragraph's text or between two texts,
/// two formatting elements deep, beside a link, after words of the formatting around it, and in a
/// term and its description, a heading, a caption, a quote, a section, an item and cells past the
/// cap -- a list item, a description, a heading, a quote, a section's term.
private let wrappedControlVariantsHTML = """
<!doctype html><html><head><title>Wrapped control variants</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; } .btn { cursor: pointer; }</style></head><body>
<h1>Wrapped control variants</h1>
<p>\(ownWords("va", 20)) <b><label><input type="checkbox"> Chk_v01a</label></b> <strong><label><input type="checkbox"> Chk_v01b</label></strong> <em><span role="button" tabindex="0">Act_v01c <a href="#v01">Inner_v01c</a></span></em></p>
<p><b><label><input type="checkbox"> Chk_v02</label></b> \(ownWords("vb", 20))</p>
<p>\(ownWords("vc", 12)) <strong><label><input type="checkbox"> Chk_v03</label></strong> \(ownWords("vd", 12))</p>
<p>\(ownWords("ve", 20)) <b><i><label><input type="checkbox"> Chk_v04</label></i></b></p>
<dl><dt>\(ownWords("vf", 15)) <b><label><input type="checkbox"> Chk_v09</label></b></dt><dd>\(ownWords("vg", 15)) <em><span role="button" tabindex="0">Act_v09 <a href="#v09">Inner_v09</a></span></em></dd></dl>
<h4>\(ownWords("vh", 10)) <b><label><input type="checkbox"> Chk_v10</label></b></h4>
<figure><figcaption>\(ownWords("vi", 15)) <b><label><input type="checkbox"> Chk_v29</label></b></figcaption></figure>
<blockquote><p>\(ownWords("vj", 20)) <b><label><input type="checkbox"> Chk_v11</label></b></p></blockquote>
<section><p>\(ownWords("vk", 20)) <em><span onclick="void 0" class="btn">Pick_v12 <select><option>Opt_v12</option></select></span></em></p></section>
<p>\(ownWords("vl", 8)) <a href="#v13">Link_v13</a> \(ownWords("vm", 8)) <b><label><input type="checkbox"> Chk_v13</label></b> \(ownWords("vn", 8))</p>
<p>\(ownWords("vo", 10)) <b>Note_v16 first: <label><input type="checkbox"> Chk_v16</label> then_v16 words</b></p>
<p>\(ownWords("vp", 250)) <b><label><input type="checkbox"> Chk_v17a</label></b> <i><span role="button" tabindex="0">Act_v17b <a href="#v17">Inner_v17b</a></span></i></p>
<ul><li>\(ownWords("vq", 100)) <p>\(ownWords("vr", 250)) <b><span onclick="void 0" class="btn">Wrap_v28 <button>Btn_v28</button></span></b></p></li></ul>
<table><tr><td>\(ownWords("vs", 100)) <ul><li>\(ownWords("vt", 250)) <b><label><input type="checkbox"> Chk_v18</label></b></li></ul></td></tr></table>
<table><tr><td>\(ownWords("vu", 100)) <dl><dt>term_v19</dt><dd>\(ownWords("vv", 250)) <b><label><input type="checkbox"> Chk_v19</label></b></dd></dl></td></tr></table>
<table><tr><td>\(ownWords("vw", 100)) <h4>\(ownWords("vx", 250)) <b><label><input type="checkbox"> Chk_v20</label></b></h4></td></tr></table>
<table><tr><td>\(ownWords("vy", 100)) <blockquote><p>\(ownWords("vz", 250)) <b><label><input type="checkbox"> Chk_v21</label></b></p></blockquote></td></tr></table>
<table><tr><td>\(ownWords("wa", 100)) <p>\(ownWords("wb", 250)) <b><em><span onclick="void 0" class="btn">Pick_v22 <input type="checkbox" aria-label="Box_v22"></span></em></b></p></td></tr></table>
<table><tr><td>\(ownWords("wc", 60)) <section><dl><dt>\(ownWords("wd", 250)) <b><i><label><input type="checkbox"> Chk_v27</label></i></b></dt><dd>dd_v27</dd></dl></section></td></tr></table>
<form><p>By signing up you agree to our <a href="#t">Terms_v23</a> and <a href="#pp">Privacy_v23 Policy</a>. <strong><label><input type="checkbox" required> I agree_v23</label></strong></p><button type="button">Sign up_v23</button></form>
</body></html>
"""

/// Texts beside inline elements in cells and items, punctuation right after inline code, and
/// labels beside or around their field whose words hold inline code.
private let rowsItemsLabelsHTML = """
<!doctype html><html><head><title>Rows and labels</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<h1>Rows</h1>
<table><tr><th>Name</th><th>Default</th><th>Notes</th></tr>
<tr><td>theme</td><td><code>light</code></td><td>The colour theme, <code>light</code> or <code>dark</code>.</td></tr>
<tr><td>retries</td><td>3</td><td>before <code>X</code> after</td></tr>
<tr><td>keys</td><td>press <kbd>Ctrl_k</kbd>, then <samp>ok_s</samp> or <var>n_v</var>; <em>em_w</em> <strong>st_w</strong> <b>b_w</b> <i>i_w</i> <span>sp_w</span> end_w</td></tr>
<tr><td>spaced</td><td>keep <code>sp_c</code> . spaced_w</td><td>see_w <a href="#r1">docs_r1</a> for_w <code>opt_c</code> now_w</td></tr>
<tr><td>lines</td><td>line_a one<br>line_b two</td><td><div>First div</div><div>Second div</div></td></tr>
<tr><td>brackets</td><td>call (<code>fn_c</code>) here_p</td><td>pad ( <code>pad_c</code> ) end_p</td></tr>
</table>
<ul><li>J: use <code>flag_j</code> here</li><li>Plain item two</li><li>Pick <code>one_c</code>, <code>two_c</code> or <code>three_c</code>.</li><li>say \u{201C}<code>hi_q</code>\u{201D} now_q</li></ul>
<p>Note_n<a href="#n6">[<span>6</span>]</a></p>
<p><label for="x">Enable <code>strict_mode</code> checks</label> <input id="x" type="checkbox"></p>
<label><input type="checkbox"> Turn on <code>fast_path</code> now</label>
<p><label><input type="checkbox"> Wrap in <code>para_wrap</code> p</label></p>
<p><a href="#k">Press <kbd>Esc</kbd>, then go</a></p>
</body></html>
"""

/// Inline elements marked current in cells and items, and labels that no field's line names --
/// beside a button, of no field -- whose words hold inline code, alone and in a row, an item and a
/// paragraph.
private let currentAndLabelsHTML = """
<!doctype html><html><head><title>Current and labels</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<ul><li><a href="#p1">1</a></li><li><span aria-current="page">2</span></li><li>Go <span aria-current="step">s_two</span> now</li></ul>
<ul><li>7 of <span aria-current="page">7</span></li><li><span aria-current="page">8</span> of 8</li></ul>
<table><tr><td>28</td><td><span aria-current="date">29</span></td><td>Day <strong aria-current="date">5</strong> of month_d</td></tr></table>
<label for="b2">Button <code>cfg_c</code></label><button id="b2">Go</button>
<table><tr><td><label for="b3">Cell button <code>cbx_c</code></label></td><td><button id="b3">Run</button></td></tr></table>
<ul><li><label for="s1">Item size <kbd>K_k</kbd></label> <select id="s1"><option>Small</option></select></li></ul>
<p><label for="b4">Para button <code>pbx_c</code></label> <button id="b4">Ok</button></p>
<label>Orphan <em>orph_e</em></label>
</body></html>
"""

/// Links and a button in cells and items between texts, which say where each link goes, a list of
/// links in an item, labels around fields the page named in its own words, and inline elements
/// beyond inline formatting in cells and items.
private let contextLabelsInlineHTML = """
<!doctype html><html><head><title>Context, labels and inline elements</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<table><tr><th>Platform</th><td>64-bit <a href="#l">Linux</a>, <a href="#m">macOS</a>; 32-bit <a href="#w">Windows</a> 10</td></tr>
<tr><td><div><strong>Fruits</strong></div><div><a href="#ap">apple</a></div><div><strong>Roots</strong></div><div><a href="#ca">carrot</a></div></td><td><div>Press <button>Go_btn</button> to start</div></td></tr></table>
<ul><li><a href="#n">nm_l</a> sets <code>x_c</code> on</li>
<li>Use <code>mode_c</code> as one of:<ul><li><a href="#f">fast_l</a></li></ul></li>
<li><label>Item email <input type="email" aria-label="Item email"></label></li>
<li><label>Zip <input type="text" aria-label="Postal code"></label></li>
<li>A <dfn>dfn_w</dfn> rule</li><li>The <acronym title="x">ASAP</acronym> rule</li>
<li>Ruby <ruby>\u{6F22}<rt>kan</rt></ruby> end</li></ul>
<table><tr><td><label>Cell email <input type="email" aria-label="Cell email"></label></td><td>By <user-name>octo_cat</user-name> on <output>out_val</output> today</td><td>An <a id="x">idanchor</a> word</td></tr></table>
<dl><dt><label>Term email <input type="email" aria-label="Term email"></label></dt><dd>desc</dd></dl>
<p><label>Email <input type="email" aria-label="Email"></label></p>
</body></html>
"""

/// Labels around or beside a field whose line says their words, beside a button, a hint, a link or
/// an inline element; controls at the edge of an item or a cell; paragraphs in a cell or an item;
/// cells and items whose text is one link; and brackets around inline code.
private let fieldsEdgesBracketsHTML = """
<!doctype html><html><head><title>Fields, edges and brackets</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<p><label>Search_a <input aria-label="Search_a"> <button>Go_a</button></label></p>
<p><label>Qty_b <input type="number" aria-label="Qty_b"> <span>pcs_b</span></label></p>
<p><label>Pw_c <input type="password" aria-label="Pw_c"> <a href="#f">forgot_c</a></label></p>
<p><label>Name_d <input aria-label="Name_d"> <small>hint_d</small></label></p>
<p><label>Pick_e <b>two_e</b> <input aria-label="Pick_e two_e"></label></p>
<p><label for="i_f">Path_f <code>code_f</code></label> <input id="i_f"></p>
<dl><dt><label for="i_g">Term_g <kbd>key_g</kbd></label></dt><dd><input id="i_g"></dd></dl>
<label for="i_h">Range_h <var>var_h</var></label><input id="i_h" type="range">
<ul><li><input type="checkbox" disabled> Add_i <code>json_i</code> output_i</li><li><label>Count_t <input type="number" aria-label="Count_t"> <span>pcs_t</span></label></li></ul>
<table><tr><td><textarea aria-label="area_j"></textarea> <kbd>key_j</kbd> words_j</td><td>Mid_k <input type="checkbox" aria-label="box_k"> <code>code_k</code> tail_k</td></tr>
<tr><td><p>One_l</p><p>Two_l</p></td><td><a href="#m">Cell_m (<code>code_m</code>)</a></td></tr></table>
<ul><li><p>para_n <code>code_n</code></p><p>more_n</p></li><li><p>only_o</p></li><li><a href="#p">Item_p <code>code_p</code>.</a></li></ul>
<p><label><input type="checkbox"> Agree_q to <code>code_q</code>.</label></p>
<h2>Head_r (<code>code_r</code>).</h2>
<p>Para_s [<em>em_s</em>] end_s.</p>
<p>Pad_v ( <code>code_v</code> ) end_v, see_w (<a href="#w">link_w</a>) now_w.</p>
</body></html>
"""

/// An index of terms and links in an item, as a specification's index sets it, and a cell of
/// paragraphs that alternate terms with links, beside a cell of paragraphs of text alone.
private let termsBesideLinksHTML = """
<!doctype html><html><head><title>Terms beside links</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<ul><li><p><a href="#d">D_x</a></p><ul><li><dl><dt>Date_a header</dt><dd><p><strong><em><a href="#a">Section_a</a></em></strong></p></dd>
<dt>deflate_b (Coding)</dt><dd><p><a href="#b">Section_b</a></p></dd><dt>DELETE_c method</dt><dd><p><a href="#c">Section_c</a></p></dd></dl></li></ul></li></ul>
<table><tr><td><p>Alpha_d</p><p><a href="#e">S_d</a></p><p>Beta_e</p><p><a href="#f">S_e</a></p></td><td><p>One_f</p><p>Two_f</p></td></tr></table>
</body></html>
"""

/// Terms between lists of links: paragraphs and own texts in a cell, an index whose `<dd>`s hold
/// lists of sections, a paragraph after a list in an item; and a paragraph above one list of links
/// in a cell and in an item, which stands at the edge of its cell or item.
private let termsAboveListsHTML = """
<!doctype html><html><head><title>Terms above lists</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<table><tr><td>Get_a</td><td><p>Linux_a:</p><ul><li><a href="#a1">deb_a</a></li><li><a href="#a2">rpm_a</a></li></ul><p>Windows_b:</p><ul><li><a href="#b">msi_b</a></li></ul></td></tr>
<tr><td>Own_c</td><td>Mac_c:<ul><li><a href="#c">dmg_c</a></li></ul>Win_d:<ul><li><a href="#d">exe_d</a></li></ul></td></tr></table>
<ul><li><p><a href="#k">K_e</a></p><ul><li><dl><dt>Alpha_e term</dt><dd><ul><li><a href="#e1">Section_e1</a></li><li><a href="#e2">Section_e2</a></li></ul></dd>
<dt>Beta_f term</dt><dd><ul><li><a href="#f">Section_f</a></li></ul></dd></dl></li></ul></li></ul>
<ul><li><p>Head_g</p><ul><li><a href="#g">x_g</a></li></ul><p>Tail_g</p></li></ul>
<table><tr><td>Single_h</td><td><p>Fruits_h:</p><ul><li><a href="#h1">apple_h</a></li><li><a href="#h2">pear_h</a></li></ul></td></tr></table>
<ul><li><p>Veg_i:</p><ul><li><a href="#i">leek_i</a></li></ul></li></ul>
</body></html>
"""

/// Terms above a list of links at the edge of a cell or an item, with something else in it that
/// prints a line of its own: a list of text alone, an image, a heading, a code block, an index's
/// `<dd>` of a list of text; and paragraphs alone above one list of links in a cell.
private let termsBesideLinesOfTheirOwnHTML = """
<!doctype html><html><head><title>Terms beside lines of their own</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<table><tr><td>Rel_a</td><td><p>Notes_a:</p><ul><li>fixed_a</li></ul><p>Get_a:</p><ul><li><a href="#a1">dmg_a</a></li><li><a href="#a2">zip_a</a></li></ul></td></tr>
<tr><td>Img_b</td><td><p>Shot_b</p><img alt="pic_b" width="40" height="20" src="data:image/gif;base64,R0lGODlhAQABAAAAACw="><p>Get_b:</p><ul><li><a href="#b">store_b</a></li></ul></td></tr>
<tr><td>Sec_c</td><td><p>Alpha_c</p><h4>Head_c</h4><p>Beta_c</p><ul><li><a href="#c">S_c</a></li></ul></td></tr>
<tr><td>Code_d</td><td><p>Install_d:</p><pre>npm i pkg_d</pre><p>Docs_d:</p><ul><li><a href="#d">guide_d</a></li></ul></td></tr></table>
<ul><li>Lead_e</li><li><p>No_e</p><ul><li>fx_e</li></ul><p>As_e</p><ul><li><a href="#e">dm_e</a></li></ul></li></ul>
<ul><li>Lead_f</li><li><dl><dt>Rq_f</dt><dd><ul><li>mc_f</li></ul></dd><dt>Gt_f</dt><dd><ul><li><a href="#f">dg_f</a></li></ul></dd></dl></li></ul>
<table><tr><td>Three_g</td><td><p>Alpha_g</p><p>Beta_g</p><p>Gamma_g</p><ul><li><a href="#g">S_g</a></li></ul></td></tr></table>
</body></html>
"""

/// Lists of links before the words of a cell or an item, with or without lists after them, and a
/// task list's checkbox before the words of an item.
private let linksBeforeTheirWordsHTML = """
<!doctype html><html><head><title>Links before their words</title><style>* { margin: 0; padding: 0; } body { font-size: 10px; line-height: 12px; }</style></head><body>
<table><tr><td>Row_p</td><td><ul><li><a href="#p1">x_p</a></li></ul><p>Alpha_p:</p><ul><li><a href="#p2">y_p</a></li></ul></td></tr>
<tr><td>Row_q</td><td><ul><li><a href="#q1">x_q</a></li></ul><p>After_q</p></td></tr>
<tr><td>Row_r</td><td><ul><li><a href="#r1">x_r</a></li></ul><p>Al_r</p><p>Be_r:</p><ul><li><a href="#r2">y_r</a></li></ul></td></tr></table>
<ul><li><ul><li><a href="#s1">x_s</a></li></ul><p>Alpha_s:</p><ul><li><a href="#s2">y_s</a></li></ul></li><li>other_s</li></ul>
<ul><li><dl><dd><ul><li><a href="#t1">x_t</a></li></ul></dd><dt>Te_t</dt><dd><ul><li><a href="#t2">y_t</a></li></ul></dd></dl></li><li>other_t</li></ul>
<ul><li><input type="checkbox" disabled> Add_u <code>json_u</code> output_u</li></ul>
<ul><li><span role="checkbox" tabindex="0" aria-checked="false" style="display:inline-block;width:10px;height:10px"></span> Add_v <code>json_v</code> output_v</li><li>other_v</li></ul>
<ul><li><label><input type="checkbox" disabled></label> Add_w <code>json_w</code> output_w</li><li>other_w</li></ul>
<table><tr><td><a href="#x1">^</a> Use_x <code>json_x</code> flag_x</td></tr>
<tr><td><a href="/">&#8962;</a> / Docs / <span aria-current="page">Install_y</span></td><td>Edited_y</td></tr></table>
</body></html>
"""

/// The four reads: code blocks on and off, the DOM pre-clean on and off.
private let readOptions: [(name: String, options: DomSerializeOptions)] = [
    ("blocks+clean", DomSerializeOptions(cleanDom: true, codeBlocks: true)),
    ("blocks", DomSerializeOptions(codeBlocks: true)),
    ("clean", DomSerializeOptions(cleanDom: true)),
    ("plain", DomSerializeOptions()),
]

/// The page read four ways (``readOptions``), each with its ids as `{tag}`.
@MainActor
private func readsOf(_ html: String) async throws -> [(name: String, lines: [String])] {
    let server = LocalPageServer(html: html)
    try server.start()
    defer { server.stop() }
    return try await withHeadlessBrowser { session in
        let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
        #expect(opened.isError != true, "open failed: \(opened.output)")
        let tabId = try #require(tabIdentifier(opened))
        let tab = try #require(session.tabs?.tab(tabId) as? CDPTabHandle)
        var reads: [(name: String, lines: [String])] = []
        for (name, options) in readOptions {
            let read = try await tab.domService.getInteractMarkdown(
                includeScreenshot: false, highlight: false, serializeOptions: options)
            let text = read.snapshotMarkdown.isEmpty ? read.markdown : read.snapshotMarkdown
            let plain = text.replacingOccurrences(of: #"\{aloha-id="[^"]+" ([a-z0-9]+)\}"#, with: "{$1}", options: .regularExpression)
            reads.append((name, plain.components(separatedBy: "\n")))
        }
        return reads
    }
}

/// How many times `word` stands in the read as a word of its own.
private func count(_ word: String, in lines: [String]) -> Int {
    let escaped = NSRegularExpression.escapedPattern(for: word)
    let pattern = try! NSRegularExpression(pattern: "(?<![\\w-])" + escaped + "(?![\\w-])")
    return lines.reduce(0) { total, line in
        total + pattern.numberOfMatches(in: line, range: NSRange(line.startIndex..., in: line))
    }
}

@Suite("end to end, real browser: page text", .serialized,
       .enabled(if: pageTextBrowserIsAvailable || pageTextBrowserIsRequired))
struct RealBrowserPageTextTests {

    /// Inline code is words of the line it sits in: a cell's row, an item's line, a field's label,
    /// a link's and a button's name, a promoted text's label, a term and a heading. A long token
    /// of it in a sentence, which the read promotes to a label of its own, stays in its sentence.
    /// The code prints once: an item's or a row's line that now holds it takes its own line. So
    /// does the inline formatting in a clickable card, its name now.
    @Test func inlineCodeStaysInItsLine() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(inlineCodeHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for line in [
                "| sep | defaults to True |",
                "| path_arg | the file to read |",
                "| Use th_code here | keys |",
                "- Run make_install first",
                "  [Run build_all_targets before anything else in the build] {li}",
                "[Enable strict_mode] {label}",
                "Flag --quiet",
                "Print all_out output",
                "#### Short h4c",
                "## The open_fn() function",
                "See [the fetch_api API] {a} for details.",
                "[the loose_code guide] {a}",
                "[Run npm_test] {button}",
                "[Use the --force_flag option with care please] {span}",
                "Doing Derived = NewType('Derived', Original) will make it.",
                "Output of ls_la",
                "Keys Ctrl, output sample_out, var n_var too.",
                "[Open bold_word card] {div}",
            ] {
                #expect(lines.contains(line), "missing \(line)\n\(page)")
            }
            for word in ["True", "path_arg", "th_code", "make_install", "build_all_targets", "--quiet", "all_out", "h4c",
                         "open_fn()", "fetch_api", "loose_code", "npm_test", "--force_flag", "NewType('Derived',", "ls_la",
                         "sample_out", "n_var", "bold_word"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            // What a closed `<details>` holds is not its words.
            #expect(lines.contains { $0.hasPrefix("[Toggle help] {details}") }, "\(page)")
            // What the page hides from a control's name (`aria-hidden`, an icon font's ligature) is
            // not its words.
            for control in ["[Next_w] {a}", "[Copy_w] {button}", "[Linked_w] {a}"] {
                #expect(lines.contains { $0.contains(control) }, "missing \(control)\n\(page)")
            }
            for word in ["icon_lig", "copy_lig", "icon_code", "cell_aria"] {
                #expect(count(word, in: lines) == 0, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            // The field still carries its label's words, code and all, as it did.
            #expect(lines.contains { $0.hasPrefix("input(checkbox, unchecked, \"Enable strict_mode\")") }, "\(page)")
        }
    }

    /// The one text of a paragraph, a heading, a term or a description beside a link or an
    /// inline element prints in its line, in its place, the link with its id. What read whole
    /// before reads as before: a sentence around a link, an item and a cell (their text is in
    /// their line), a caption, a paragraph of text alone, one whose only other node prints
    /// nothing, and one whose words open with a promoted note. An item that is one paragraph
    /// reads as that paragraph's line, after its bullet, once.
    @Test func textBesideALinkStaysInItsLine() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(besideLinkHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for line in [
                "See [the docs] {a}",
                "[The guide] {a} explains more",
                "Links: [one] {a} [two] {a} [three] {a}",
                "Notice also [the notes] {a}",
                "Price: $5",
                "Term [dt link] {a}",
                "Desc [dd link] {a}",
                "[only link] {a} trailing",
                "## About [us] {a}",
                "### [Linked] {a} heading",
                "Read [the manual] {a} today",
                "- Item",
                "Photo by [Ann] {a}",
                "Hello world",
                "tip Titled",
                "[Changed in version 2.4:] {span}",
                "Changed in version 2.4: The copy is now made on every call.",
                "- Paraword [pi link] {a}",
                "- usr_code - usr time",
            ] {
                #expect(lines.contains(line), "missing \(line)\n\(page)")
            }
            // A description of three links is no sentence: its text, then each link, in order.
            let several = try #require(lines.firstIndex(of: "Several"), "\(page)")
            #expect(Array(lines[several...].prefix(4)) == ["Several", "[first] {a}", "[second] {a}", "[third] {a}"], "\(page)")
            #expect(lines.contains("  [li link] {a}"), "\(page)")
            #expect(lines.contains("| Cell | other |"), "\(page)")
            // What a closed `<details>` holds the page does not show.
            for word in ["Hidden_own", "Hidden_two"] {
                #expect(count(word, in: lines) == 0, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for word in ["See", "explains", "Links:", "Notice", "Price:", "Term", "Desc", "trailing", "About", "heading",
                         "Read", "today", "Photo", "Hello", "Titled", "Several", "Paraword", "usr_code", "usr"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// Beside a promoted text wrapper no word prints twice that printed once: a paragraph's text
    /// before a link and a promoted span, an item's, a long heading's, a term's and a caption's.
    /// A promoted wrapper in inline code beside nothing but a note or the paragraph's own text
    /// prints in the paragraph's line as itself, with its id, as it printed before. One in an
    /// item's or a cell's inline code is in that line's words, and prints no line of its own.
    @Test func wordsBesidePromotedTextPrintOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(promotedHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for line in [
                "Opening [link] {a}",
                "[another long promoted span text] {span}",
                "- Short",
                "  [here] {a}",
                "  [A long list item that is promoted] {li}",
                "  [with a link] {a}",
                "[Long heading text promoted] {h2}",
                "[anchor] {a}",
                "Term code_in_term",
                "[a promoted span inside term] {span}",
                "Caption [source] {a}",
                "[promoted span inside caption] {span}",
                "### Heading h3_code [permalink] {a}",
                "[Changed in version 3.8:] {span}",
                "[ast.PyCF_ALLOW_TOP_LEVEL_AWAIT] {span}",
                "Use [long_promoted_token_x] {span}",
            ] {
                #expect(lines.contains(line), "missing \(line)\n\(page)")
            }
            for word in ["Opening", "another", "Short", "here", "anchor", "Caption", "source", "caption", "h3_code",
                         "permalink", "code_in_term", "3.8:", "ast.PyCF_ALLOW_TOP_LEVEL_AWAIT", "Use", "long_promoted_token_x",
                         "WIFEXITED_flag(status)", "bullet_promoted_token", "cell_promoted_token_name"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// Inline code that holds a link: the link prints as itself, with its id, and the code's
    /// other words once, in the line around it. An `<abbr>` inside a link is words of the link's
    /// name, its expansion after it, as it reads on a line of its own, and prints no second line.
    /// A link's title that says its words, its code marked, is its name alone, as it was.
    @Test func codeHoldingALinkAndAnAbbrInALinkPrintOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(nestedHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for word in ["as_ref_fn", "inner_type", "outer_type", "as_mut_fn", "ref_type", "deref_type", "item_type",
                         "view_mark", "abbr_word", "Expanded", "Iterating", "opt_type"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for line in [
                "  [as_ref_fn] {a}",
                "  [method as_mut_fn] {a}",
                "  [Deref Target] {a}",
                "Returns [Vec] {a} <item_type> here.",
                "[Template: Series view_mark (View this template)] {a}",
                "Abbr [See series abbr_word (Expanded form)] {a} end.",
                "[Iterating over `opt_type`] {a}",
            ] {
                #expect(lines.contains(line), "missing \(line)\n\(page)")
            }
        }
    }

    /// An item that is one paragraph keeps the controls in that paragraph, each with its id, in
    /// its line, and a box a label in it holds. A clickable card whose paragraph holds inline
    /// code keeps its line and its id, as it read before. A cell's paragraph beside a link or
    /// inline code prints its words once, in the row, and the link with its id.
    @Test func paragraphsInItemsCardsAndCellsKeepTheirWordsOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(paragraphsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for control in ["[btn_r] {span}", "[em_link] {em}", "[a_link] {a}", "[small_click] {small}", "[npm_i] {span}",
                            "[cl9] {a}", "[tp10] {a}", "[card_more] {a}"] {
                #expect(lines.contains { $0.contains(control) }, "lost \(control)\n\(page)")
            }
            #expect(lines.contains("[Card_title card body card_code card_more] {div}"), "\(page)")
            // A control holding a box it labels: the box keeps its line and its id.
            #expect(lines.contains { $0.contains("input(checkbox, unchecked, \"chk_label\") {input}") }, "\(page)")
            for word in ["Run", "go", "See", "Pick", "not", "Copy", "cellp_word", "Second", "sc_code", "two_paras",
                         "head_para", "hp_code"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for row in ["| cellp_word | v1 |", "| Second sc_code two_paras | v2 |", "| head_para hp_code | v3 |"] {
                #expect(lines.contains(row), "missing \(row)\n\(page)")
            }
        }
    }

    /// A field's name that says its label's words, inline code and all, takes them: the code
    /// prints no second line. A label around a list box, which the box's line does not name,
    /// prints its words above it. An item whose label grew by its inline code prints whole, as
    /// it did without the code.
    @Test func labelsPrintTheirWordsOnceAndWhole() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(labelsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            #expect(lines.contains { $0.hasPrefix("input(\"Name lbl_code\")") }, "\(page)")
            #expect(lines.contains { $0.hasPrefix("input(\"Pick for_code\")") }, "\(page)")
            let prefix = try #require(lines.firstIndex(of: "Prefix pre_code"), "\(page)")
            #expect(lines.indices.contains(prefix + 1) && lines[prefix + 1].hasPrefix("select \"s1\""), "\(page)")
            // A label around a list box or a button, whose line does not say the label's words:
            // they print once wherever the label stands -- in an item, a cell, a paragraph, a term
            // -- and after the box when they follow it.
            let box = try #require(lines.firstIndex { $0.hasPrefix("select \"o_sfx\"") }, "\(page)")
            let suffix = try #require(lines.firstIndex(of: "Suffix_w sfx_code"), "\(page)")
            #expect(box < suffix, "\(page)")
            let upload = try #require(lines.firstIndex(of: "Upload_w file_code"), "\(page)")
            #expect(lines.indices.contains(upload + 1) && lines[upload + 1].hasPrefix("[Browse_b] {button}"), "\(page)")
            for word in ["lbl_code", "for_code", "Prefix", "pre_code", "TypeIs_x", "main", "reason", "allow", "things",
                         "Theme_w", "Cell_w", "cl_code", "Th_w", "Para_w", "pl_code", "Term_w", "Upload_w", "file_code",
                         "Browse_b", "Suffix_w", "sfx_code"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            #expect(!lines.contains { $0.contains("[content truncated") }, "\(page)")
        }
    }

    /// A field's label longer than the field's name holds (cut short, "content truncated") prints
    /// its own words, as every read did: the words the field's line hides are not lost. One the
    /// name holds whole prints in it alone.
    @Test func aLabelLongerThanItsFieldsNamePrintsItsWords() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(longLabelsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for word in ["middleword_d1", "middleword_d2", "middleword_d3", "expected_d2"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for word in ["your_d1", "tailword_d1", "tailword_d2", "d3_code", "tailword_d3"] {
                #expect(count(word, in: lines) >= 1, "lost \(word)\n\(page)")
            }
            for word in ["Short_d4", "d4_code"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// A sentence of text and inline code in a cell or an item prints in the row's or the item's
    /// line, its code once; so does a text wrapper promoted there, or under a promoted item. A
    /// sentence of several texts around a link prints whole below the row, the link in place with
    /// its id, and the row reads as it did, its code left to that line. A paragraph of one text
    /// and code beside a link prints its words in the row, the link below it.
    @Test func aSentenceInACellOrAnItemPrintsItsCodeOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(sentencesHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for word in ["tdiv_code", "lidiv_code", "tspan_code", "lispan_code", "Use_p1", "here_p1", "Start_p2", "tail_p2",
                         "Span_p3", "words_p3", "Item_p4", "words_p4", "more_p4", "link_code", "g1_code", "Own_g3", "g3_code"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for line in ["See_p5 link_code [docs_p5] {a}", "Use_g1 g1_code or [g1_link] {a} here", "| Own_g3 g3_code | g3_x |",
                         "[g3_link] {a}"] {
                #expect(lines.contains(line), "missing \(line)\n\(page)")
            }
            // Punctuation the walker kept as an element of its own prints in the row's line alone,
            // and so do the words beside it (Wikipedia's infobox: "; 35 years ago").
            #expect(!lines.contains { $0.trimmingCharacters(in: .whitespaces) == ";" }, "a line of \";\" alone\n\(page)")
            for word in ["yr_p6", "dy_p6"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// A term's own text that comes before a wrapper the walk prints stays above it, and the
    /// link after the wrapper below it, in the page's order. A description beside a pilcrow the
    /// page shows only on hover reads as one sentence, with the pre-clean and without it.
    @Test func ownTextBesideAWrapperOrAHiddenPilcrowKeepsThePagesOrder() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(orderHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            let entry = try #require(lines.firstIndex(of: "Entry:"), "\(page)")
            let span = try #require(lines.firstIndex { $0.hasPrefix("[START-DT") }, "\(page)")
            let mark = try #require(lines.firstIndex(of: "[¶] {a}"), "\(page)")
            #expect(entry < span && span < mark, "\(page)")
            #expect(count("Entry:", in: lines) == 1, "\(page)")
            #expect(lines.contains("see [Section 17] {a}"), "\(page)")
            #expect(count("see", in: lines) == 1, "\(page)")
        }
    }

    /// A label around a button the walker names by the label's text -- an icon alone, a title
    /// alone -- prints its words once, in the button's name, as it did. Around a button with a
    /// name or a text of its own, which says none of them, its words print beside it.
    @Test func aLabelAroundAButtonPrintsItsWordsOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(buttonLabelsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for control in ["[Closew_b1] {button}", "[Expand_b2] {button}", "[Spanned_b3] {button}", "[Titled_b4] {button}",
                            "[Codey_b5 code_b5] {button}", "[Arialbl_b6] {button}", "[Go_b7] {button}"] {
                #expect(lines.contains { $0.contains(control) }, "lost \(control)\n\(page)")
            }
            for word in ["Closew_b1", "Expand_b2", "Spanned_b3", "Titled_b4", "Codey_b5", "code_b5", "Hasaria_b6", "Arialbl_b6",
                         "Texted_b7", "Go_b7"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// Inline code, and a text wrapper the walker promotes whose text holds it, one `<div>` down in
    /// a cell or an item: the row's or the item's line says the code, once.
    @Test func codeOneBlockDownInACellOrAnItemPrintsOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(blockDownHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for word in ["dspan_code", "ddspan_code", "lkspan_code", "bdiv_code", "lsdiv_code"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for word in ["Inner_q1", "Inner_q2", "Inner_q3", "Bold_q4", "Sp_q5"] {
                #expect(count(word, in: lines) >= 1, "lost \(word)\n\(page)")
            }
            #expect(lines.contains { $0.contains("[lk_q3] {a}") }, "\(page)")
        }
    }

    /// A control in an item, a row or a heading whose line says its words keeps its line and its
    /// id, as it did; its code prints no more often than it did.
    @Test func aControlInALineThatSaysItsWordsKeepsItsId() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(controlsInLinesHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for (word, tag) in [("Click_c1", "div"), ("Click_c2", "span"), ("Role_c3", "div"), ("Para_c4", "p"),
                                ("Cellrole_c5", "div"), ("Headbtn_c6", "div")] {
                #expect(lines.contains { $0.contains(word) && $0.hasSuffix("{\(tag)}") }, "lost the \(tag) of \(word)\n\(page)")
            }
            for word in ["code_c3", "code_c5", "code_c6"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for word in ["bold_c1", "code_c2", "code_c4"] {
                #expect((1...2).contains(count(word, in: lines)), "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// A label whose field prints no line -- a button the page disabled, marked `aria-disabled` or
    /// inert, one it names by `for`, a meter -- prints its inline code or its key, as every read
    /// did, once: no field's line says it. Around a button that prints, the button's line says it.
    @Test func aLabelWhoseFieldPrintsNoLineKeepsItsCode() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(unprintedFieldLabelsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for word in ["dis_code_n1", "aria_code_n2", "inert_code_n3", "kbd_n4", "for_code_n5", "meter_code_n6", "enab_code_n7",
                         "Discode_n1", "Ariad_n2", "Inert_n3", "Press_n4", "Enab_n7"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            #expect(lines.contains { $0.contains("[Enab_n7 enab_code_n7] {button}") }, "\(page)")
        }
    }

    /// A line cut short whose new words -- inline code, a link's inner words -- fall in what the cut
    /// shows shows what it showed before, with them: the same start and end, as many characters
    /// hidden.
    @Test func aCutLineShowsWhatItShowedWithItsNewWords() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(cutLinesHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for line in [
                "  [Start_b01 inserted_code_words_b01 l000 l001 l002 l003 l004 l0... [content truncated, 1089 chars hidden] ...32 l233 l234 l235 l236 l237 l238 l239] {li}",
                "[Start_b02 inserted_code_words_b02 h000 h001 h002 h003 h004 h0... [content truncated, 1089 chars hidden] ...32 h233 h234 h235 h236 h237 h238 h239] {h3}",
            ] {
                #expect(lines.contains(line), "lost \(line)\n\(page)")
            }
            // The link's id, which the paragraph's line holds, is a character longer or shorter from
            // one read to the next: so is what the cut shows of the words after it.
            for (opening, start, end) in [
                ("Start_b03 [inserted_code_words_b03 linkword] {a} p000 p001", "p082 p083 p08", " chars hidden] ...144 p145 "),
                ("Start_b04 [the inserted_bold_words_b04 link] {a} q000 q001", "q082 q083 q08", " chars hidden] ...144 q145 "),
            ] {
                #expect(lines.contains { $0.hasPrefix(opening) && $0.contains(start) && $0.contains(end) }, "lost \(start)\n\(page)")
            }
        }
    }

    /// A paragraph's long text of its own beside its links, which every read left out, is cut where
    /// the links are not: every link prints with its id, as it did.
    @Test func aLongOwnTextKeepsTheLinksBesideIt() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(ownTextLinksHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for link in ["o1", "o2"].flatMap({ prefix in (0..<20).map { "[\(prefix)link\(String(format: "%02d", $0))] {a}" } }) {
                #expect(lines.contains { $0.contains(link) }, "lost \(link)\n\(page)")
            }
            #expect(count("Own_o1", in: lines) == 1 && count("End_o2", in: lines) == 1, "\(page)")
        }
    }

    /// An item that is one paragraph of a long text of its own and many links, or of links alone, and
    /// a cell or an item past the cap whose paragraph is a long text of its own beside links show
    /// every word every read printed in the item's or the row's line, once, and every link every read
    /// printed, with its id, once.
    @Test func anItemsLongParagraphShowsItsWordsAndItsLinks() async throws {
        try #require(pageTextBrowserIsAvailable)
        // What every read printed of each text: the item's or the row's line, cut at the cap.
        func shown(_ text: String) -> [String] {
            truncateText(text, fullContentTextCap).split(separator: " ").map(String.init).filter { $0.count == 4 }
        }
        let once = [ownWords("i", 120), ownWords("h", 300), ownWords("g", 300)].flatMap(shown)
            + shown(ownWords("c", 240) + " other_c").filter { $0.hasPrefix("c") }
            + shown(ownWords("d", 250) + " " + ownWords("e", 30)).filter { $0.hasPrefix("d") }
        for (name, lines) in try await readsOf(longItemParagraphsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            let links = ["i", "h", "g"].flatMap { prefix in (0..<25).map { "[\(prefix)Name\(String(format: "%02d", $0))] {a}" } }
                + (0..<5).map { "[cName\(String(format: "%02d", $0))] {a}" } + (0..<10).map { "[dName\(String(format: "%02d", $0))] {a}" }
            for link in links {
                #expect(count(link, in: lines) == 1, "\(link) printed \(count(link, in: lines)) times\n\(page)")
            }
            for word in once {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            // Every read printed the names of forty links in the item's line, and the links, cut, below.
            for word in (0..<40).map({ "kName" + String(format: "%02d", $0) }) {
                #expect((1...2).contains(count(word, in: lines)), "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            #expect(lines.contains("| \(truncateText(ownWords("c", 240), fullContentTextCap)) | other_c |"), "\(page)")
        }
    }

    /// A paragraph past the cap whose link's title says its words, its name said once now, shows every
    /// word and every link every read showed: the words at its cut, each link with its id.
    @Test func aCutLineBesideATitledLinkShowsWhatItShowed() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(titledLinksHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            // Every read showed p000 to p073 and p145 to p239 (a link's id is a character longer or
            // shorter from one read to the next: so is what the cut shows beside it).
            for word in (0...72).map({ String(format: "p%03d", $0) }) + (146..<240).map({ String(format: "p%03d", $0) }) {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for link in ["[Foo bar baz] {a}", "[inserted_long_code_t1 x_t1] {a}", "[the fetch API] {a}", "[the Star Trek franchise] {a}"]
                + ["f", "s"].flatMap({ prefix in (0..<24).map { "[\(prefix)Name\(String(format: "%02d", $0))] {a}" } }) {
                #expect(count(link, in: lines) == 1, "\(link) printed \(count(link, in: lines)) times\n\(page)")
            }
        }
    }

    /// A label around inline code or a key and a field the walk leaves out (under an `aria-hidden`
    /// box) prints its code or its key, as every read did, once: no field's line says it.
    @Test func aLabelWhoseFieldIsHiddenKeepsItsCode() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(hiddenFieldLabelsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for word in ["code_m1", "kbd_m2", "code_m3", "code_m4"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for word in ["Ahs_m1", "Kah_m2", "Iah_m3", "Dah_m4"] {
                #expect(count(word, in: lines) <= 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// A paragraph past the cap of one long text of its own beside a control under inline
    /// formatting shows every word every read showed at its cut, once, and each control once, with
    /// its id.
    @Test func aLongOwnTextBesideANestedControlShowsWhatItShowed() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(nestedControlsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            // Every read showed the first 79 words and the last 79 of a text of 200, its words on
            // both sides of the control's line.
            for (prefix, words) in [("na", 200), ("nb", 200), ("nc", 200), ("nd", 250)] {
                for index in Array(0...78) + Array((words - 79)..<words) {
                    let word = prefix + String(format: "%03d", index)
                    #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
                }
            }
            for control in ["[Ctl_na] {span}", "[Ctl_nb] {span}", "[Ctl_nc] {span}", "[One_nd] {span}", "[Two_nd] {span}", "[Three_nd] {span}"] {
                #expect(count(control, in: lines) == 1, "\(control) printed \(count(control, in: lines)) times\n\(page)")
            }
        }
    }

    /// An item that is one paragraph past the cap prints the words of a label around a list box or
    /// a button in it once, and keeps every link and the field, each with its id.
    @Test func aCutItemsParagraphPrintsTheWordsOfALabelApartOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(cutItemLabelsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for word in ["Sortby_la", "Act_lb", "First_lc", "Go_lb"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            #expect(lines.filter { $0.contains("{select}") }.count == 2, "\(page)")
            #expect(count("[Go_lb] {button}", in: lines) == 1, "\(page)")
            for link in ["la", "lb", "lc"].flatMap({ prefix in (0..<20).map { "[\(prefix)Name\(String(format: "%02d", $0))] {a}" } }) {
                #expect(count(link, in: lines) == 1, "\(link) printed \(count(link, in: lines)) times\n\(page)")
            }
        }
    }

    /// A heading past the label's cap whose own text sits between a link and a permalink or a
    /// second link prints that text in its label alone, as every read did, and each link below it
    /// with its id.
    @Test func aPromotedHeadingsOwnTextIsItsLabels() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(linkedHeadingsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for (prefix, words) in [("ha", 40), ("hb", 100), ("hd", 200)] {
                for index in 0..<words {
                    let word = prefix + String(format: "%03d", index)
                    #expect(count(word, in: lines) <= 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
                }
                // The label shows its first words and its last.
                for index in Array(0...5) + Array((words - 6)..<words) {
                    let word = prefix + String(format: "%03d", index)
                    #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
                }
            }
            for link in ["[Hlink_ha] {a}", "[Hlink_hb] {a}", "[Hlink_hc] {a}", "[Hlink_hd] {a}"] {
                #expect(count(link, in: lines) == 1, "\(link) printed \(count(link, in: lines)) times\n\(page)")
            }
            #expect(lines.filter { $0 == "[¶] {a}" }.count == 2, "\(page)")
        }
    }

    /// A cell whose paragraph or term sits under a `<blockquote>`, a `<dl>` or a `<section>` prints
    /// its own text once, in the row, and its link below it with its id.
    @Test func aCellsParagraphUnderABlockPrintsItsWordsOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(wrappedCellsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for word in ["Bq_ca", "own_ca", "words_ca", "Dt_cb", "own_cb", "words_cb", "c2_ca"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for index in 0..<230 {
                let word = "cc" + String(format: "%03d", index)
                #expect(count(word, in: lines) <= 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            // The row showed its first 79 words and its last 79.
            for index in Array(0...78) + Array(151..<230) {
                let word = "cc" + String(format: "%03d", index)
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for link in ["[Blink_ca] {a}", "[Dlink_cb] {a}", "[Slink_cc] {a}"] {
                #expect(count(link, in: lines) == 1, "\(link) printed \(count(link, in: lines)) times\n\(page)")
            }
        }
    }

    /// A link whose title says the words of its text without its inline code, its bold or its
    /// italic is named once, by its text, with its id.
    @Test func aTitleThatSaysTheTextWithoutItsCodeNamesTheLinkOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(titlesWithoutCodeHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for link in ["[the fetch_ta API_ta] {a}", "[Foo_tb bar_tb baz_tb] {a}", "[Quux_tc Gamma_tc series_tc] {a}"] {
                #expect(count(link, in: lines) == 1, "\(link) printed \(count(link, in: lines)) times\n\(page)")
            }
            for word in ["API_ta", "fetch_ta", "Foo_tb", "bar_tb", "baz_tb", "Quux_tc", "Gamma_tc", "series_tc"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            // An item that is the link says its words in its line, as every read did, and the link's
            // name once.
            for word in ["Read_td", "docs_td"] {
                #expect(count(word, in: lines) <= 2, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            #expect(lines.contains { $0.contains("{a}") && $0.contains("code_td") && $0.contains("Read_td") }, "\(page)")
        }
    }

    /// A cell or an item past the cap whose paragraph holds inline code among its texts and links
    /// prints the code once, in the paragraph's line below it, and every link with its id.
    @Test func aCutCellOrItemLeavesItsCodeToTheParagraph() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(cutCodeCellsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for word in ["kcode_ka", "kcode_kb"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for link in ["ka", "kb"].flatMap({ prefix in (0..<5).map { "[\(prefix)Name\(String(format: "%02d", $0))] {a}" } }) {
                #expect(count(link, in: lines) == 1, "\(link) printed \(count(link, in: lines)) times\n\(page)")
            }
        }
    }

    /// A cell past the cap whose paragraph or term is a long text of its own beside a control under
    /// inline formatting shows every word every read showed of it -- the row's cut and the
    /// paragraph's own line, cut there -- and the control once, with its id.
    @Test func aCutCellsParagraphOfItsOwnTextBesideANestedControlKeepsItsLine() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(cutCellNestedControlsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            // Every read showed the first 79 words and the last 79 of the paragraph's 260 on its own
            // line, and the row the first 79 of the cell's words.
            for prefix in ["pa", "pb", "pc", "pd"] {
                for index in Array(0...78) + Array(181..<260) {
                    let word = prefix + String(format: "%03d", index)
                    #expect(count(word, in: lines) >= 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
                }
                #expect(count("[Ctl_\(prefix)] {span}", in: lines) == 1, "Ctl_\(prefix)\n\(page)")
            }
            for prefix in ["qa", "qb", "qc"] {
                for index in 0..<50 {
                    let word = prefix + String(format: "%03d", index)
                    #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
                }
            }
        }
    }
    /// A link whose title says its text without its inline code, beside a name the page gives it
    /// too or around words in `<span>`s, is named once, by its text (and that name); a link whose text is over the cap of the text
    /// a read takes with its code and under it without is named as every read named it, once, its
    /// code below it.
    @Test func aLinkBesideAnotherNameOrPastTheCapWithItsCodeIsNamedOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(namedLinksHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for word in ["Api_na", "now_na", "fetch_na", "See", "end_na", "Api_nc", "now_nc", "fetch_nc", "Use", "end_nc"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            #expect(lines.contains { $0.contains("{a}") && $0.contains("fetch_na") && $0.contains("Described_na") }, "\(page)")
            #expect(lines.filter { $0.contains("{a}") && $0.contains("nb000") }.count == 1, "\(page)")
            for index in 0..<450 {
                let word = "nb" + String(format: "%03d", index)
                #expect(count(word, in: lines) <= 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for word in ["nb000", "nb001", "nb448", "nb449"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            for index in 0..<150 {
                let word = "kc" + String(format: "%03d", index)
                #expect(count(word, in: lines) >= 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// A control or a link inside a wrapper under inline formatting beside the own text of a
    /// paragraph or a term -- alone, in a cell past the cap, several of them, before or between
    /// that text, two formatting elements deep, in a term, a description, a heading, a caption, a
    /// quote, a section or an item -- prints its line once, with its id, the wrapper's line too, and
    /// every word every read printed prints.
    @Test func aControlInAWrapperUnderFormattingBesideOwnTextKeepsItsLine() async throws {
        try #require(pageTextBrowserIsAvailable)
        func box(_ name: String, _ type: String = "checkbox") -> [String] {
            ["[\(name)] {label}", "input(\(type), unchecked, \"\(name)\") {input}"]
        }
        func all(_ words: [(String, Int)]) -> [(String, [Int])] { words.map { ($0.0, Array(0..<$0.1)) } }
        func cut(_ prefixes: [String]) -> [(String, [Int])] { prefixes.map { ($0, Array(0...78) + Array(172..<250)) } }
        func row(_ prefixes: [String]) -> [(String, [Int])] { prefixes.map { ($0, Array(0...78)) } }
        var controls: [String] = box("I accept_m05") + box("Chk_l01")
        controls += ["[Act_l10] {span}", "[Inner_l10] {a}", "[Pick_m04] {span}", "select \"Opt_m04\""]
        controls += ["[Menu_m10] {span}", "[Inner_m10] {button}"]
        controls += ["[This is a long promoted span text with inside it] {span}", "[a link_m01] {a}"]
        controls += ["[Pick_l07 Box_l07] {span}", "input(checkbox, unchecked, \"Box_l07\") {input}"] + box("Chk_l09")
        controls += ["[Act_l11] {span}", "[Inner_l11] {a}", "[Wrap_l12] {span}", "[Btn_l12] {button}"]
        controls += box("Chk_i08") + box("Radio_l04", "radio") + box("Chk_l08")
        var words: [(String, [Int])] = all([("tq", 30), ("xe", 20), ("xj", 20), ("xa", 20), ("to", 60)])
        words += cut(["ta", "tl", "tp", "ts", "tu", "ar", "tf", "tn"]) + row(["tk", "tr", "tt", "aq", "te", "tm"])
        var variants: [String] = box("Chk_v01a") + box("Chk_v01b") + ["[Act_v01c] {span}", "[Inner_v01c] {a}"]
        variants += box("Chk_v02") + box("Chk_v03") + box("Chk_v04") + box("Chk_v09") + ["[Act_v09] {span}", "[Inner_v09] {a}"]
        variants += box("Chk_v10") + box("Chk_v29") + box("Chk_v11") + ["[Pick_v12] {span}", "select \"Opt_v12\"", "[Link_v13] {a}"]
        variants += box("Chk_v13") + box("Chk_v16") + box("Chk_v17a") + ["[Act_v17b] {span}", "[Inner_v17b] {a}"]
        variants += ["[Wrap_v28] {span}", "[Btn_v28] {button}"] + box("Chk_v18") + box("Chk_v19") + box("Chk_v20") + box("Chk_v21")
        variants += ["[Pick_v22 Box_v22] {span}", "input(checkbox, unchecked, \"Box_v22\") {input}"] + box("Chk_v27")
        variants += ["[Terms_v23] {a}", "[Privacy_v23 Policy] {a}", "[Sign up_v23] {button}"] + box("I agree_v23")
        var variantWords: [(String, [Int])] = all([("va", 20), ("vb", 20), ("vc", 12), ("vd", 12), ("ve", 20), ("vf", 15), ("vg", 15)])
        variantWords += all([("vh", 10), ("vi", 15), ("vj", 20), ("vk", 20), ("vl", 8), ("vm", 8), ("vn", 8), ("vo", 10), ("wc", 60)])
        variantWords += cut(["vp", "vr", "vz", "wb", "wd"]) + row(["vs", "vu", "vw", "vy", "wa"])
        variantWords += [("vq", Array(0..<6)), ("vt", Array(0..<6) + Array(172..<250)), ("vv", Array(172..<250))]
        variantWords += [("vx", Array(0..<6) + Array(172..<250))]
        let pages: [(html: String, lines: [String], words: [(String, [Int])], others: [String])] = [
            (wrappedControlsHTML, controls, words, ["terms_m05", "account"]),
            (wrappedControlVariantsHTML, variants, variantWords, ["Note_v16", "then_v16", "term_v19", "Policy", "signing"]),
        ]
        for (html, expected, words, others) in pages {
            for (name, lines) in try await readsOf(html) {
                let page = "[\(name)]\n" + lines.joined(separator: "\n")
                for line in expected {
                    #expect(lines.filter { $0.contains(line) }.count == 1, "\(line)\n\(page)")
                }
                for (prefix, indices) in words {
                    for index in indices {
                        let word = prefix + String(format: "%03d", index)
                        #expect(count(word, in: lines) >= 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
                    }
                }
                for word in others {
                    #expect(count(word, in: lines) >= 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
                }
            }
        }
    }

    /// A link whose title says its text without its inline code, beside a name the page gives it
    /// and around words in spans that take its pointer cursor, is named once: by that name and its
    /// text, its code in it.
    @Test func aTitledLinkBesideANameAndCursorSpansIsNamedOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(titledNamedLinksHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            #expect(lines.filter { $0.hasSuffix("{a}") }.count == 2, "\(page)")
            for word in ["the", "API_j12", "fetch_j12", "Read", "more_j08", "mc_j08"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            #expect(lines.contains { $0.hasSuffix("{a}") && $0.contains("Desc_j12 words_j12") && $0.contains("the fetch_j12 API_j12") }, "\(page)")
            #expect(lines.contains { $0.hasSuffix("{a}") && $0.contains("Section_j08 heading_j08") && $0.contains("Read mc_j08 more_j08") },
                    "\(page)")
        }
    }

    /// The texts beside inline code and any inline element in a cell or an item print in its line
    /// once, not again below it; punctuation the page sets against a word -- a period after it, a
    /// bracket or a quote around it -- takes no space beside it, and a space the page has stays; a
    /// link keeps its line and its id, and the texts of its cell print around it below the row, as
    /// they did; a label beside its box or around it keeps its code in its line.
    @Test func rowsItemsAndLabelsPrintTheirWordsOnceAsThePageSetsThem() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(rowsItemsLabelsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            #expect(Array(lines.prefix(15)) == [
                "# Rows",
                "| Name | Default | Notes |",
                "| --- | --- | --- |",
                "| theme | light | The colour theme, light or dark. |",
                "| retries | 3 | before X after |",
                "| keys | press Ctrl_k, then ok_s or n_v; em_w st_w b_w i_w sp_w end_w |",
                "| spaced | keep sp_c . spaced_w | see_w for_w opt_c now_w |",
                "see_w",
                "[docs_r1] {a}",
                "for_w",
                "now_w",
                "| lines | line_a one line_b two | First div Second div |",
                "| brackets | call (fn_c) here_p | pad ( pad_c ) end_p |",
                "- J: use flag_j here",
                "- Plain item two",
            ], "\(page)")
            for line in ["- Pick one_c, two_c or three_c.", "- say \u{201C}hi_q\u{201D} now_q", "[Enable strict_mode checks] {label}",
                         "input(checkbox, unchecked, \"Enable strict_mode checks\") {input}", "[Turn on fast_path now] {label}",
                         "[Wrap in para_wrap p] {label}", "[Press Esc, then go] {a}", "Note_n [[6]] {a}"] {
                #expect(lines.contains(line), "missing \(line)\n\(page)")
            }
            for word in ["colour", "before", "after", "Ctrl_k", "ok_s", "n_v", "em_w", "st_w", "b_w", "i_w", "sp_w", "end_w",
                         "sp_c", "spaced_w", "docs_r1", "opt_c", "line_a", "line_b", "First", "Second",
                         "use", "flag_j", "here", "Pick", "one_c", "two_c", "three_c", "Esc", "fn_c", "here_p", "pad_c", "end_p",
                         "hi_q", "now_q"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// Links and a control in a cell or an item keep the texts around them below the row's or the
    /// item's line, in the page's order: the words around a link in its sentence, the heading of its
    /// group. A list of links in an item leaves the item's texts to its line. A label around a field
    /// the page named in its own words prints once: in an item's or a cell's line, or not at all
    /// where the field's line says it. The words of a `<dfn>`, an `<acronym>`, a `<ruby>`, an
    /// element of the page's own, an `<output>` and an anchor with no address print once.
    @Test func linkContextLabelsAndInlineElementsPrintOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(contextLabelsInlineHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            #expect(Array(lines.prefix(20)) == [
                "| Platform | 64-bit , ; 32-bit 10 |",
                "| --- | --- |",
                "64-bit",
                "[Linux] {a}",
                "[macOS] {a}",
                "; 32-bit",
                "[Windows] {a}",
                "10",
                "| Fruits Roots | Press to start |",
                "Fruits",
                "[apple] {a}",
                "Roots",
                "[carrot] {a}",
                "Press",
                "[Go_btn] {button}",
                "to start",
                "- sets x_c on",
                "  [nm_l] {a}",
                "sets",
                "on",
            ], "\(page)")
            for line in ["- Use mode_c as one of:", "- Item email",
                         "  input(email, \"Item email\") {input}", "- Zip Postal code", "  input(\"Postal code\") {input}",
                         "- A dfn_w rule", "- The ASAP rule", "- Ruby \u{6F22} kan end", "| Cell email | By octo_cat on out_val today | An idanchor word |",
                         "input(email, \"Cell email\") {input}", "input(email, \"Term email\") {input}", "desc",
                         "input(email, \"Email\") {input}"] {
                #expect(lines.contains(line), "missing \(line)\n\(page)")
            }
            #expect(lines.contains { $0.hasSuffix("[fast_l] {a}") }, "\(page)")
            for word in ["x_c", "mode_c", "Zip", "dfn_w", "ASAP", "kan", "octo_cat", "out_val", "idanchor", "Term", "Email"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            // A label's words print in the item's or the row's line and in its field's, as they did:
            // never on a line of their own.
            for label in ["Item email", "Zip", "Cell email", "Term email", "Email"] {
                #expect(!lines.contains(label), "\(label) printed alone\n\(page)")
            }
        }
    }

    /// An inline element marked current in a cell or an item keeps its marker in the row's or the
    /// item's line, after its words; a label that no field's line names keeps its words beside its
    /// inline code, and prints once in a row, an item or a paragraph around it.
    @Test func currentElementsAndLabelsKeepTheirMarkersAndWords() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(currentAndLabelsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for line in ["- 2 [aria: CURRENT PAGE]", "- Go s_two [aria: CURRENT STEP] now", "- 7 of 7 [aria: CURRENT PAGE]",
                         "- 8 [aria: CURRENT PAGE] of 8",
                         "| 28 | 29 [aria: CURRENT DATE] | Day 5 [aria: CURRENT DATE] of month_d |", "Button cfg_c", "[Go] {button}",
                         "| Cell button cbx_c | Run |", "[Run] {button}", "- Item size K_k", "Para button pbx_c [Ok] {button}",
                         "Orphan orph_e"] {
                #expect(lines.contains(line), "missing \(line)\n\(page)")
            }
            #expect(lines.contains { $0.contains("select \"Small\"") }, "\(page)")
            for word in ["s_two", "29", "month_d", "Button", "cfg_c", "Cell", "cbx_c", "Item", "K_k", "Para", "pbx_c",
                         "Orphan", "orph_e"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// A label around a field the page named in the label's words reads the field alone when what
    /// else it holds prints a line of its own (a button, a link) or says words the name leaves out
    /// (a unit, a hint), which print as they did; beside an inline element whose words the field's
    /// name says, the label's words stay in the line around it, for `aria-label` and `for` alike,
    /// never the element's words alone. A control at the edge of an item or a cell, a paragraph in
    /// one, and a cell or an item whose text is one link print the words once; a bracket that opens
    /// or closes around inline code takes no space beside it, and a space the page sets after a
    /// bracket that opens stays.
    @Test func fieldsEdgesAndBracketsPrintTheirWordsOnce() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(fieldsEdgesBracketsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            #expect(Array(lines.prefix(9)) == [
                "input(\"Search_a\") {input} [Go_a] {button}",
                "input(number, \"Qty_b\") {input} pcs_b",
                "input(password, \"Pw_c\", value=(hidden)) {input} [forgot_c] {a}",
                "input(\"Name_d\") {input} hint_d",
                "Pick_e two_e input(\"Pick_e two_e\") {input}",
                "Path_f code_f input(\"Path_f code_f\") {input}",
                "Term_g key_g",
                "input(\"Term_g key_g\") {input}",
                "input(range, \"Range_h var_h\", value=\"50\") {input}",
            ], "\(page)")
            for line in ["- Add_i json_i output_i", "  input(checkbox, unchecked) [DISABLED] {input}", "- Count_t pcs_t",
                         "  input(number, \"Count_t\") {input}", "| key_j words_j area_j | Mid_k code_k tail_k box_k |",
                         "Mid_k", "tail_k", "| One_l Two_l | Cell_m (code_m) |", "[Cell_m (code_m)] {a}", "- para_n code_n more_n",
                         "- only_o", "- Item_p code_p.", "  [Item_p code_p.] {a}", "Agree_q to code_q.", "[Agree_q to code_q.] {label}",
                         "## Head_r (code_r).", "Para_s [em_s] end_s.", "Pad_v ( code_v) end_v, see_w ([link_w] {a}) now_w."] {
                #expect(lines.contains(line), "missing \(line)\n\(page)")
            }
            for word in ["Search_a", "Qty_b", "pcs_b", "Name_d", "hint_d", "Go_a", "forgot_c", "var_h", "Add_i", "json_i", "output_i",
                         "pcs_t", "key_j", "words_j", "One_l", "Two_l", "code_n", "more_n", "only_o", "em_s"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            // In the line around the label and in the field's name; in a row or an item and in its link's line.
            for word in ["Pick_e", "two_e", "Path_f", "code_f", "Term_g", "key_g", "Count_t", "code_m", "code_p"] {
                #expect(count(word, in: lines) == 2, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// A term or a paragraph beside a link in an item or a cell prints on a line of its own right
    /// above its link, where it says which link goes with which term; the line of the item or the
    /// row says the terms run together. A cell of text paragraphs alone prints them in its row once.
    @Test func termsBesideLinksPrintAboveTheirLinks() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(termsBesideLinksHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            for (term, link) in [("Date_a header", "[Section_a] {a}"), ("deflate_b (Coding)", "[Section_b] {a}"),
                                 ("DELETE_c method", "[Section_c] {a}"), ("Alpha_d", "[S_d] {a}"), ("Beta_e", "[S_e] {a}")] {
                let at = lines.firstIndex { $0.trimmingCharacters(in: .whitespaces) == link }
                #expect(at.map { $0 > 0 && lines[$0 - 1].trimmingCharacters(in: .whitespaces) == term } == true,
                        "\(term) is not right above \(link)\n\(page)")
            }
            #expect(lines.contains("| Alpha_d Beta_e | One_f Two_f |"), "\(page)")
            for word in ["One_f", "Two_f"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// A term between lists of links in a cell or an item prints on a line of its own right above
    /// its list, where it says which links it groups; the line of the row or the item says the terms
    /// alone. A paragraph after such a list prints below it. A paragraph above one list of links, at
    /// the edge of its cell or item, prints in its line once.
    @Test func termsBetweenListsOfLinksPrintAboveTheirLists() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(termsAboveListsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            let trimmed = lines.map { $0.trimmingCharacters(in: .whitespaces) }
            for (term, item) in [("Linux_a:", "- deb_a"), ("Windows_b:", "- msi_b"), ("Mac_c:", "- dmg_c"), ("Win_d:", "- exe_d"),
                                 ("Alpha_e term", "- Section_e1"), ("Beta_f term", "- Section_f"), ("Head_g", "- x_g")] {
                let at = trimmed.firstIndex(of: item)
                #expect(at.map { $0 > 0 && trimmed[$0 - 1] == term } == true, "\(term) is not right above \(item)\n\(page)")
            }
            let link = trimmed.firstIndex(of: "[x_g] {a}")
            #expect(link.map { $0 + 1 < trimmed.count && trimmed[$0 + 1] == "Tail_g" } == true, "Tail_g is not below its list\n\(page)")
            for line in ["| Get_a | Linux_a: Windows_b: |", "| Own_c | Mac_c: Win_d: |", "| Single_h | Fruits_h: |", "- Veg_i:"] {
                #expect(lines.contains(line), "missing \(line)\n\(page)")
            }
            for word in ["Fruits_h", "Veg_i"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// A term above a list of links at the edge of its cell or item prints on a line of its own right
    /// above the list when something else in the cell or the item prints a line of its own -- a list
    /// of text alone, an image, a heading, a code block -- where it says which term heads the links,
    /// not the line above it. Paragraphs alone above one list of links print in the row once.
    @Test func termsBesideLinesOfTheirOwnPrintAboveTheirLists() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(termsBesideLinesOfTheirOwnHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            let trimmed = lines.map { $0.trimmingCharacters(in: .whitespaces) }
            for (term, item) in [("Notes_a:", "- fixed_a"), ("Get_a:", "- dmg_a"), ("Get_b:", "- store_b"), ("Beta_c", "- S_c"),
                                 ("Docs_d:", "- guide_d"), ("No_e", "- fx_e"), ("As_e", "- dm_e"), ("Rq_f", "- mc_f"), ("Gt_f", "- dg_f")] {
                let at = trimmed.firstIndex(of: item)
                #expect(at.map { $0 > 0 && trimmed[$0 - 1] == term } == true, "\(term) is not right above \(item)\n\(page)")
            }
            for line in ["| Rel_a | Notes_a: fixed_a Get_a: |", "| Img_b | Shot_b pic_b Get_b: |", "| Sec_c | Alpha_c Head_c Beta_c |",
                         "- No_e fx_e As_e", "- Rq_f mc_f Gt_f", "| Three_g | Alpha_g Beta_g Gamma_g |", "- S_g"] {
                #expect(lines.contains(line), "missing \(line)\n\(page)")
            }
            for word in ["Alpha_g", "Beta_g", "Gamma_g"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
        }
    }

    /// A list of links before the words of a cell or an item prints below its line, where it reads
    /// as headed by those words; so the words print below the line too, in their place between the
    /// lists, each term right above its own list. A control that shows no words before them -- a task
    /// list's checkbox, one drawn by a role or a label, a link of an icon -- heads nothing: its cell's
    /// or its item's words print once, and a mark of the current page stays in its row.
    @Test func wordsAfterAListOfLinksPrintBetweenTheLists() async throws {
        try #require(pageTextBrowserIsAvailable)
        for (name, lines) in try await readsOf(linksBeforeTheirWordsHTML) {
            let page = "[\(name)]\n" + lines.joined(separator: "\n")
            let trimmed = lines.map { $0.trimmingCharacters(in: .whitespaces) }
            for (term, item) in [("Alpha_p:", "- y_p"), ("Be_r:", "- y_r"), ("Alpha_s:", "- y_s"), ("Te_t", "- y_t")] {
                let at = trimmed.firstIndex(of: item)
                #expect(at.map { $0 > 0 && trimmed[$0 - 1] == term } == true, "\(term) is not right above \(item)\n\(page)")
            }
            for (before, after) in [("- x_p", "Alpha_p:"), ("- x_q", "After_q"), ("- x_r", "Al_r"), ("- x_s", "Alpha_s:"), ("- x_t", "Te_t")] {
                let list = trimmed.firstIndex(of: before)
                let words = trimmed.lastIndex(of: after)
                #expect(list != nil && words != nil && list! < words!, "\(after) is not below \(before)\n\(page)")
            }
            for word in ["Add_u", "output_u", "Add_v", "output_v", "Add_w", "output_w", "Use_x", "flag_x", "Install_y"] {
                #expect(count(word, in: lines) == 1, "\(word) printed \(count(word, in: lines)) times\n\(page)")
            }
            #expect(lines.contains { $0.contains("Install_y [aria: CURRENT PAGE]") && $0.contains("Edited_y") },
                    "the current page's mark left its row\n\(page)")
        }
    }
}
