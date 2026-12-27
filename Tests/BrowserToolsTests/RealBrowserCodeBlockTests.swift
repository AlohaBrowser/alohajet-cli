import Foundation
import Testing
import CDP
import ToolABI
@testable import BrowserTools

// CODE BLOCKS IN A REAL READ, in a real headless Chromium: a highlighter's spans, tabs, a
// contents listing whose links keep their ids in their lines, a scroll box, a copy button and a
// hidden line-number gutter, code in a list item and in a table, a nested, a hidden and a fenced
// `<pre>`, lines made by `<br>` and by block boxes, and page text that starts like a fence; then
// the edges: controls laid out as lines, shadow roots, faded text, a link over several lines,
// named blocks, a link around a block; and the words beside a block: a tight list's items, a
// term and a heading holding code, links named other than their text, a block's name and state, a
// block with no height, nested slots and a frame; and the words around a block print once: in a
// paragraph or a caption on the way down to it, in a heading, a term or a caption that opens with
// it, and beside a `<pre>` that prints no block; and a block in a box with no size, in a shadow
// root, laid out in rows, a control's words and an image in a block, a label and a clickable box
// around one; and only a read that asks for code blocks gets them. Unit half: `CodeBlockTests`.
//
// Skipped without a browser, like `RealBrowserE2ETests`; `ALOHAJET_REQUIRE_BROWSER=1` makes a
// missing browser a failure.

private nonisolated let codeBlockBrowserIsAvailable = ChromeLauncher().isAvailable
private nonisolated let codeBlockBrowserIsRequired = ProcessInfo.processInfo.environment["ALOHAJET_REQUIRE_BROWSER"] == "1"

private let codeBlocksHTML = """
<!doctype html><html><head><title>Code blocks</title>
<style>
pre.wide { overflow-x: auto; width: 220px; }
.gutter { user-select: none; color: #888; }
.row { display: flex; }
</style></head><body>
<h1>Code blocks</h1>
<h2>Highlighted</h2>
<div class="highlight"><pre><span></span><span class="kn">import</span><span class="w"> </span><span class="nn">os</span>
<span class="k">def</span><span class="w"> </span><span class="nf">size</span><span class="p">(</span><span class="n">path</span><span class="p">):</span>
<span class="w">    </span><span class="k">return</span> <span class="n">os</span><span class="o">.</span><span class="n">stat</span><span class="p">(</span><span class="n">path</span><span class="p">)</span>  <span class="c1"># OK</span>
<span class="n">size</span><span class="p">(</span><span class="s2">"notes.txt"</span><span class="p">)</span>  <span class="c1"># Returns the size in bytes</span>
</pre></div>
<h2>Tabs</h2>
<pre>loop:
\tstep one
\t\tstep two</pre>
<h2>Contents</h2>
<pre>Table of Contents

   <a href="#s1">1</a>.  Overview .................................... <a href="#p3">3</a>
   <a href="#s2">2</a>.  Message format .............................. <a href="#p7">7</a>
</pre>
<h2>Wide</h2>
<pre class="wide">settings = {"name": "example", "retries": 3, "timeout_seconds": 30, "verbose": true}
done = True</pre>
<h2>Copy</h2>
<pre><span class="gutter" aria-hidden="true">1 </span>first()
<span class="gutter" aria-hidden="true">2 </span>second()<button type="button">Copy</button></pre>
<h2>Steps</h2>
<ul><li>Install it first:<pre>pip install example-package
example --version</pre></li></ul>
<h2>Listing</h2>
<table><tr><td><pre>1
2</pre></td><td><pre>x = 1
y = 2</pre></td></tr></table>
<h2>Nested</h2>
<pre>outer first
<pre>inner one
inner two</pre>outer last</pre>
<h2>Hidden</h2>
<pre style="display:none">hidden listing</pre>
<h2>Fences</h2>
<pre>```js
let a = 1
```
````
four
````</pre>
<h2>Breaks</h2>
<pre><code><span class="line">alpha = 1<br></span><span class="line">beta = 2<br></span></code></pre>
<pre><code><span class="row">gamma = 3</span><span class="row">delta = 4</span></code></pre>
<p>```this paragraph is not a fence</p>
<h2>After</h2>
<p>The last paragraph.</p>
</body></html>
"""

private let codeBlockEdgesHTML = """
<!doctype html><html><head><title>Code block edges</title>
<style>
pre.lines a { display: block; }
pre.copy { position: relative; }
pre.copy button { position: absolute; right: 0; top: 0; }
.pilcrow { visibility: hidden; }
.icon { display: inline-block; width: 16px; height: 16px; }
</style></head><body>
<h1>Edges</h1>
<h2>Items</h2>
<ul><li><p>The opening bytes:<a class="pilcrow" href="#p1">¶</a></p><div><pre>range=0-99</pre></div></li></ul>
<h2>Line links</h2>
<pre class="lines"><a href="#L1">int a = 1;</a><a href="#L2">int b = 2;</a></pre>
<h2>Placed copy</h2>
<pre class="copy"><button type="button">Copy</button>first line
second line</pre>
<pre><button type="button" style="float: right">Run</button>alpha
beta</pre>
<h2>Shadow</h2>
<pre>before
<x-tok></x-tok>
after</pre>
<pre>one <x-wrap><b>slotted</b></x-wrap> two</pre>
<h2>Faded</h2>
<pre style="opacity: 0">transparent listing</pre>
<pre>shown <span style="opacity: 0">faded</span> end</pre>
<h2>Long link</h2>
<pre><a href="#ex">first line of the linked example
second line of the linked example
third line of the linked example</a>
after the link</pre>
<h2>Named</h2>
<pre role="textbox" tabindex="0" aria-label="Command">run --fast</pre>
<a href="#code"><pre>code in a link
second</pre></a>
<h2>Only a button</h2>
<pre><button type="button" class="icon" aria-label="Copy to clipboard"></button><span style="display: none">hidden code</span></pre>
<h2>After</h2>
<p>The end.</p>
<script>
customElements.define("x-tok", class extends HTMLElement {
  constructor() { super(); this.attachShadow({ mode: "open" }).innerHTML = 'shadow text <a href="#sh">shlink</a>'; }
});
customElements.define("x-wrap", class extends HTMLElement {
  constructor() { super(); this.attachShadow({ mode: "open" }).innerHTML = "(<slot></slot>)"; }
});
</script>
</body></html>
"""

private let codeBlockWordsHTML = """
<!doctype html><html><head><title>Words beside code</title>
<style>
pre.scroll { max-height: 40px; overflow: auto; }
</style></head><body>
<h1>Words</h1>
<h2>Steps</h2>
<ol>
<li><strong>Install</strong>: run this command<pre><code>npm install example-package
</code></pre></li>
<li>Configure it with the options below:<ul><li>first option here</li><li>second option here</li></ul><pre><code>example --configure
</code></pre></li>
<li>Start the server and <a href="#check">check the log</a><pre><code>example serve
</code></pre></li>
<li><em>Optional</em> clean up when done<pre><code>example clean
</code></pre></li>
</ol>
<ul><li><p>Values:</p><table><tr><th>K</th><th>V</th></tr><tr><td>a</td><td>1</td></tr></table><pre>print(a)</pre></li></ul>
<h2>Terms</h2>
<dl><dt>Usage: <span>call it <pre>run(1)</pre> and more</span></dt><dd>The term's text.</dd></dl>
<dl><dt>Returns</dt><dd>The value: <pre>v = 1</pre></dd></dl>
<h3>Title <span>with code <pre>t = 5</pre></span></h3>
<h2>Names</h2>
<pre>ref [<a href="#t" title="&quot;Timing Side Channels in Practice&quot;">TIMING</a>] end
see <a href="#s4" aria-label="Section four">4</a>. Handshake
before<a href="#nl">
next
</a>after</pre>
<pre class="scroll" title="Example listing">s1
s2
s3
s4
s5
s6</pre>
<pre><div role="group" aria-expanded="false" onclick="void 0" style="cursor: pointer">folded line 1
folded line 2</div>tail</pre>
<h2>Hidden</h2>
<ul><li>An item with a listing it hides<pre style="height: 0; margin: 0">ZEROHEIGHT code</pre></li></ul>
<h2>Slots</h2>
<pre>start <x-outer></x-outer> end</pre>
<h2>Frame</h2>
<pre>frame: <iframe srcdoc="<a href='#if'>frame link</a>" style="height: 40px"></iframe> end</pre>
<h2>After</h2>
<p>The end.</p>
<script>
customElements.define("x-inner", class extends HTMLElement {
  constructor() { super(); this.attachShadow({ mode: "open" }).innerHTML = "[<slot></slot>]"; }
});
customElements.define("x-outer", class extends HTMLElement {
  constructor() { super(); this.attachShadow({ mode: "open" }).innerHTML = "<x-inner>NESTED</x-inner>"; }
});
</script>
</body></html>
"""

private let codeBlockAroundHTML = """
<!doctype html><html><head><title>Lines around code</title></head><body>
<h1>Around</h1>
<h2>Paragraph in an item</h2>
<ul id="items"></ul>
<h2>Caption in an item</h2>
<ul><li><figcaption>Listing one shows it<pre>a = 1</pre></figcaption></li></ul>
<h2>Opening blocks</h2>
<h3><pre>x = 1</pre> Title words</h3>
<dl><dt><pre>y = 2</pre> term words</dt><dd>The term's text.</dd></dl>
<figure><figcaption><pre>z = 3</pre> Listing two</figcaption></figure>
<h2>Item opening</h2>
<ul><li><div><pre>w = 4</pre> words after the block</div></li></ul>
<h2>Hidden art</h2>
<ul><li>Example words for this item <div aria-hidden="true"><pre>decorative art</pre></div></li></ul>
<h2>After</h2>
<p>The end.</p>
<script>
const paragraph = document.createElement("p");
paragraph.append("Run this command first: ");
const block = document.createElement("pre");
block.textContent = "npm install thing";
paragraph.append(block, " then go");
const item = document.createElement("li");
item.append(paragraph);
document.getElementById("items").append(item);
</script>
</body></html>
"""

private let codeBlockBehindDialogHTML = """
<!doctype html><html><head><title>Dialog</title></head><body>
<h1>Behind</h1>
<ul><li>Words of an item behind the dialog <pre>behind = 1</pre></li></ul>
<pre># setup comment
run_setup()</pre>
<div role="dialog" aria-modal="true" style="position: fixed; top: 0; left: 0; width: 400px; height: 200px; background: white">
<p>The dialog's own words.</p><button type="button">Close</button></div>
</body></html>
"""

private let codeBlockZeroBoxHTML = """
<!doctype html><html><head><title>Zero boxes</title><style>x-island { display: contents; }</style></head><body>
<header><a href="#home">Home</a></header>
<main>
<h1>Guide</h1>
<p>The guide's first paragraph.</p>
<ol><li>Install it with this command <x-island><pre>npm i some-pkg</pre></x-island></li>
<li>Then start it <x-island><pre>npm start</pre></x-island></li></ol>
<ul><li>Float item words here <div><pre style="float: left">float_code = 2</pre></div></li></ul>
<p style="clear: both">After the list.</p>
</main>
</body></html>
"""

private let codeBlockShadowHostHTML = """
<!doctype html><html><head><title>Shadow hosts</title></head><body>
<h1>Shadow hosts</h1>
<x-copy role="button" tabindex="0"></x-copy>
<div id="clickable" onclick="void 0" style="cursor: pointer"></div>
<span id="span"></span>
<h2 id="heading"></h2>
<p id="para"></p>
<ul><li>Install it from the sample in a shadow root <x-sample></x-sample></li></ul>
<p>After.</p>
<script>
customElements.define("x-copy", class extends HTMLElement {
  constructor() { super(); this.attachShadow({ mode: "open" }).innerHTML = "<pre>copy_code --all\\nsecond_line</pre>"; }
});
customElements.define("x-sample", class extends HTMLElement {
  constructor() { super(); this.attachShadow({ mode: "open" }).innerHTML = "<div><pre>sample_code = 1</pre></div>"; }
});
document.getElementById("clickable").attachShadow({ mode: "open" }).innerHTML = "<pre>host_div_code = 1\\nhost_div_two = 2</pre>";
document.getElementById("span").attachShadow({ mode: "open" }).innerHTML = "<pre>shadow_span_code = 1234567890\\nline_two_here = 2</pre>";
document.getElementById("heading").attachShadow({ mode: "open" }).innerHTML = "Heading text <pre>shadow_heading_code = 1</pre>";
document.getElementById("para").attachShadow({ mode: "open" }).innerHTML = "Paragraph words <pre>host_p_code = 1</pre> more words";
</script>
</body></html>
"""

private let codeBlockRowLinesHTML = """
<!doctype html><html><head><title>Row lines</title>
<style>
.line { display: flex; }
.ln { margin-right: 0.4em; padding: 0 0.4em; color: #7f7f7f; }
.grid { display: grid; grid-template-columns: 2em auto; }
.column { display: flex; flex-direction: column; }
.wrap { display: flex; flex-wrap: wrap; width: 120px; }
.wrap span { width: 100px; }
</style></head><body>
<h1>Row lines</h1>
<pre><code><span class="line"><span class="ln">1</span><span class="cl">package main
</span></span><span class="line"><span class="ln">2</span><span class="cl">
</span></span><span class="line"><span class="ln">3</span><span class="cl">import "fmt"
</span></span></code></pre>
<pre><span class="grid"><span>1</span><span>gamma()</span><span>2</span><span>delta()</span></span></pre>
<pre><span class="column"><span>col_one</span><span>col_two</span></span></pre>
<pre><span class="wrap"><span>wrap_one</span><span>wrap_two</span></span></pre>
<pre><span class="line"><code>first_line = 1
second_line = 2</code><button type="button">Copy</button></span></pre>
<pre><table><tr><td>cell_1</td><td>cell_2</td><td>cell_3 </td><td>cell_4</td></tr><tr><td>cell_5</td><td>cell_6</td></tr></table></pre>
<pre><span style="display: table-row"><span style="display: table-cell">tc_a</span><span style="display: table-cell">tc_b</span></span></pre>
<pre><table>
<tbody>
<tr>
<td class="ln">1</td>
<td>table_line_one()</td>
</tr>
<tr>
<td class="ln">2</td> <td>table_line_two()</td>
</tr>
</tbody>
</table></pre>
<pre><span style="display: table-row">
  <span style="display: table-cell">ti_a</span>
  <span style="display: table-cell">ti_b</span>
</span></pre>
<pre><span class="line">
<span class="ln">7</span>
<span class="cl">flex_line_one</span>
</span><span class="line">
<span class="ln">8</span>
<span class="cl">flex_line_two</span>
</span><span class="grid">
<span>9</span> <span>grid_line()</span>
</span></pre>
<p>End.</p>
</body></html>
"""

private let codeBlockControlWordsHTML = """
<!doctype html><html><head><title>Control words</title></head><body>
<h1>Control words</h1>
<pre>call <a href="#f"><code>helper_fn</code>()</a> now
see <a href="#g"><code>other_name</code></a> too</pre>
<pre><a href="#n">link_start <button type="button">inner_btn</button> link_end</a> tail_text</pre>
<pre>va <a href="#va">va_out <span onclick="void 0" style="cursor: pointer">va_span</span> va_end</a> va_tail</pre>
<pre>vb <a href="#vb">vb_out <span tabindex="0">vb_span</span> vb_end</a></pre>
<pre>vc <a href="#vc">vc_out <abbr title="An abbreviation" tabindex="0">vc_abbr</abbr> vc_end</a></pre>
<pre>vd <a href="#vd"><code tabindex="0">vd_code</code>()</a> vd_tail</pre>
<pre>ve <a href="#ve"><span tabindex="0">ve_whole</span></a> ve_tail</pre>
<pre>a <img alt="icon_word" width="10" height="10" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"> b
c <img alt="hidden_icon" style="display: none" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"> d</pre>
<p>End.</p>
</body></html>
"""

private let codeBlockCoveredControlHTML = """
<!doctype html><html><head><title>Covered control</title></head><body style="margin: 0">
<h1>Covered control</h1>
<div style="height: 60vh"></div>
<pre>cv <a href="#cv">cv_out <span tabindex="0">cv_span</span> cv_end</a> cv_tail</pre>
<div style="height: 60vh"></div>
<div role="dialog" aria-label="Cookie consent" style="position: fixed; bottom: 0; left: 0; right: 0; height: 50vh; background: #eee; z-index: 3">
<p>We use cookies.</p><button type="button">Accept</button>
</div>
</body></html>
"""

private let codeBlockLabelHTML = """
<!doctype html><html><head><title>Label and card</title></head><body>
<h1>Label</h1>
<label>Config file <pre>key = value</pre><input type="text" value="abc"></label>
<label>Words of a label with no field <pre>label_code = 1</pre></label>
<div onclick="void 0" style="cursor: pointer"><h3>Card title here</h3><pre>card_code = 1</pre><a href="#more">More</a><button type="button">Run</button></div>
<p>End.</p>
</body></html>
"""

private let codeBlockAskedHTML = """
<!doctype html><html><head><title>Asked</title></head><body>
<h1>Asked</h1>
<pre id="listing"><span class="k">import</span> <span class="n">os</span>
<span class="k">def</span> <span class="nf">size</span>(<span class="n">path</span>):
    <span class="k">return</span> <span class="n">os</span>.<span class="n">stat</span>(<span class="n">path</span>)</pre>
<p>After the code.</p>
</body></html>
"""

private let codeBlockExampleHTML = """
<!doctype html><html><head><title>Example</title></head><body>
<h1>Example</h1>
<p>A block is written like this:</p>
<pre>```
# not a heading
print('hi')
```</pre>
<p>After the example.</p>
</body></html>
"""

/// The walk `script` returns on the tab's page, as the page hands it over.
@MainActor
private func walkedNodes(_ tab: CDPTabHandle, _ script: String) async throws -> [[String: Any]] {
    let backend = CDPAgentBridgeBackend(tab: tab, signal: AbortSignal())
    let json = try #require(try await backend.evaluateViaCdp("JSON.stringify(" + script + ")")?.stringValue)
    return try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
}

@MainActor
private func pageMarkdown(_ output: String) -> String {
    guard let start = output.range(of: "<interactive_page_markdown>\n"),
          let end = output.range(of: "\n</interactive_page_markdown>") else { return "" }
    return String(output[start.upperBound..<end.lowerBound])
}

@MainActor
private func idOf(_ label: String, in line: String) -> String? {
    guard let at = line.range(of: label + " {aloha-id=\"") else { return nil }
    let rest = line[at.upperBound...]
    return rest.firstIndex(of: "\"").map { String(rest[..<$0]) }
}

@Suite("end to end, real browser: code blocks", .serialized,
       .enabled(if: codeBlockBrowserIsAvailable || codeBlockBrowserIsRequired))
struct RealBrowserCodeBlockTests {

    @Test func eachPreReadsAsOneFencedBlock() async throws {
        try #require(codeBlockBrowserIsAvailable)
        let server = LocalPageServer(html: codeBlocksHTML)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            let page = pageMarkdown(opened.output)
            let lines = page.components(separatedBy: "\n")

            // The highlighter's spans: every token and every space, the indent, the comments as
            // code -- not one token per line, no comment read as a heading or made clickable.
            #expect(page.contains("""
                ## Highlighted
                ```
                import os
                def size(path):
                    return os.stat(path)  # OK
                size("notes.txt")  # Returns the size in bytes
                ```
                """), "\(page)")
            #expect(!page.contains(" span}"), "\(page)")
            #expect(page.contains("## Tabs\n```\nloop:\n\tstep one\n\t\tstep two\n```"), "\(page)")

            // A contents listing: each entry one line, both links in it with their ids.
            let entry = #"^   \[2\] \{aloha-id="[^"]+" a\}\.  Message format \.+ \[7\] \{aloha-id="[^"]+" a\}$"#
            let entryLine = try #require(lines.first { $0.range(of: entry, options: .regularExpression) != nil }, "\(page)")
            #expect(lines.contains { $0.range(of: #"^   \[1\] \{aloha-id="[^"]+" a\}\.  Overview \.+ \[3\] \{aloha-id="[^"]+" a\}$"#, options: .regularExpression) != nil }, "\(page)")

            // A scroll box says so above its fence, in place of a flattened label of its code.
            let wide = try #require(lines.firstIndex { $0.hasPrefix("[code block] {aloha-id=\"") && $0.hasSuffix(" pre} [scrollable ↔ 0% · left]") }, "\(page)")
            #expect(Array(lines[(wide + 1)...(wide + 4)]) == ["```", #"settings = {"name": "example", "retries": 3, "timeout_seconds": 30, "verbose": true}"#, "done = True", "```"], "\(page)")
            #expect(!page.contains("[settings ="), "\(page)")

            // The copy button in its place with its id; the hidden gutter's numbers are not code.
            #expect(page.contains("## Copy\n```\nfirst()\n"), "\(page)")
            #expect(lines.contains { $0.range(of: #"^second\(\)\[Copy\] \{aloha-id="[^"]+" button\}$"#, options: .regularExpression) != nil }, "\(page)")

            // A list item keeps its words, the code prints below it; a table of code is no row.
            #expect(page.contains("- Install it first:\n```\npip install example-package\nexample --version\n```"), "\(page)")
            #expect(page.contains("## Listing\n```\n1\n2\n```\n```\nx = 1\ny = 2\n```"), "\(page)")
            #expect(!lines.contains { $0.hasPrefix("|") }, "\(page)")

            // The outer block holds the inner one's lines; a hidden block prints nothing.
            #expect(page.contains("```\nouter first\ninner one\ninner two\nouter last\n```"), "\(page)")
            #expect(!page.contains("hidden listing"), "\(page)")

            // Code holding fences gets a longer fence; lines from `<br>` and from block boxes.
            #expect(page.contains("## Fences\n`````\n```js\nlet a = 1\n```\n````\nfour\n````\n`````"), "\(page)")
            #expect(page.contains("```\nalpha = 1\nbeta = 2\n```\n```\ngamma = 3\ndelta = 4\n```"), "\(page)")

            // Page text that starts like a fence is escaped and opens nothing.
            #expect(lines.contains("\\```this paragraph is not a fence"), "\(page)")

            // The outline reads code as code: the headings are the page's, no table, and the
            // controls inside the blocks are counted.
            let structure = PageStructure(lines: lines, codeBlocks: true)
            #expect(structure.sections.map(\.title) == [
                "Code blocks", "Highlighted", "Tabs", "Contents", "Wide", "Copy", "Steps", "Listing",
                "Nested", "Hidden", "Fences", "Breaks", "After",
            ], "\(page)")
            #expect(structure.tables.isEmpty)
            #expect(structure.elements.links == 4)
            #expect(structure.elements.buttons == 1)
            #expect(codeFences(lines).count == 12)
            #expect(codeFences(lines).allSatisfy { $0.close != nil })

            // An id printed inside a block is one the page tools act on.
            let link = try #require(idOf("[2]", in: entryLine))
            let clicked = await session.run("page_click", arguments: ["aloha_id": link])
            #expect(clicked.isError != true, "\(clicked.output)")
            let tabId = try #require(tabIdentifier(opened))
            let tab = try #require(session.tabs?.tab(tabId) as? CDPTabHandle)
            let backend = CDPAgentBridgeBackend(tab: tab, signal: AbortSignal())
            let hash = try await backend.evaluateViaCdp("location.hash")?.stringValue ?? ""
            #expect(hash == "#s2", "\(clicked.output)")
        }
    }

    /// What the page lays out as a line of its own is one in the block too, whatever the element:
    /// a link per line, a copy button placed in a corner. Text in a shadow root is read where it
    /// shows, and faded text as innerText has it. A control spread over lines keeps them, a named
    /// block and a link around a block say what they are, an item's opening paragraph is its
    /// line, and a block holding nothing but a button prints the button alone.
    @Test func edgesReadAsShown() async throws {
        try #require(codeBlockBrowserIsAvailable)
        let server = LocalPageServer(html: codeBlockEdgesHTML)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            // The read the tools give, and the read with the DOM uncleaned: the hidden anchor of
            // a paragraph is only a node in the second.
            let tabId = try #require(tabIdentifier(opened))
            let tab = try #require(session.tabs?.tab(tabId) as? CDPTabHandle)
            let raw = try await tab.domService.getInteractMarkdown(
                includeScreenshot: false, highlight: false, serializeOptions: DomSerializeOptions(includeUrls: false, cleanDom: false, codeBlocks: true))
            for page in [pageMarkdown(opened.output), raw.snapshotMarkdown] {
                let lines = page.components(separatedBy: "\n")
                func matches(_ pattern: String) -> Bool {
                    page.range(of: pattern, options: .regularExpression) != nil
                }
                let id = #"\{aloha-id="[^"]+" "#

                // An item's opening paragraph is its line, its anchor shown only on hover aside.
                #expect(page.contains("## Items\n- The opening bytes:\n```\nrange=0-99\n```\n## Line links"), "\(page)")

                // A link laid out as a block is a line; so is a button placed out of the text's flow.
                #expect(matches(#"## Line links\n```\n\[int a = 1;\] "# + id + #"a\}\n\[int b = 2;\] "# + id + #"a\}\n```"#), "\(page)")
                #expect(matches(#"## Placed copy\n```\n\[Copy\] "# + id + #"button\}\nfirst line\nsecond line\n```\n```\n\[Run\] "#
                    + id + #"button\}\nalpha\nbeta\n```"#), "\(page)")

                // A shadow root's text and link are read in their place, a slot's text where it is put.
                #expect(matches(#"## Shadow\n```\nbefore\nshadow text \[shlink\] "# + id + #"a\}\nafter\n```\n```\none \(slotted\) two\n```"#),
                        "\(page)")
                #expect(!page.contains("[code block]"), "\(page)")

                // Opacity hides nothing from the text, as from innerText: which blocks show is the page's.
                #expect(page.contains("## Faded\n```\ntransparent listing\n```\n```\nshown faded end\n```"), "\(page)")

                // A link over three lines keeps them, its id after the last.
                #expect(matches(#"## Long link\n```\n\[first line of the linked example\nsecond line of the linked example\n"#
                    + #"third line of the linked example\] "# + id + #"a\}\nafter the link\n```"#), "\(page)")
                #expect(!page.contains("content truncated"), "\(page)")

                // A named block says its name; a link around a block says what it holds.
                #expect(matches(#"## Named\n\[code block: Command\] "# + id + #"pre\}\n```\nrun --fast\n```\n\[code block below\] "#
                    + id + #"a\}\n```\ncode in a link\nsecond\n```"#), "\(page)")

                // No fence around a button alone.
                #expect(matches(#"## Only a button\n\[Copy to clipboard\] "# + id + #"button\}\n## After"#), "\(page)")
                #expect(!page.contains("hidden code"), "\(page)")
                #expect(codeFences(lines).allSatisfy { $0.close != nil })
            }
        }
    }

    /// The words beside a block stay where the page has them: an item's own words, a term's and
    /// a heading's before the block, in their line, and the words after it below it; a list or a
    /// table before the code prints as itself. Every character a block shows is in it, a link
    /// named other than its text included, and its line breaks are where the page has them. A
    /// kept block says its name and its state; a block the page lays out with no height is no
    /// block; a slot two shadow roots down is read; a frame prints after the block.
    @Test func wordsBesideABlockStay() async throws {
        try #require(codeBlockBrowserIsAvailable)
        let server = LocalPageServer(html: codeBlockWordsHTML)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            let page = pageMarkdown(opened.output)
            let lines = page.components(separatedBy: "\n")
            func matches(_ pattern: String) -> Bool {
                page.range(of: pattern, options: .regularExpression) != nil
            }
            let id = #"\{aloha-id="[^"]+" "#

            // A tight list: each item's own words, its link in place, then its code.
            #expect(page.contains("## Steps\n- Install: run this command\n```\nnpm install example-package\n```\n- Configure it with the options below:\n"),
                    "\(page)")
            #expect(matches(#"\n    \[first option here\] "# + id + #"li\}\n    \[second option here\] "# + id + #"li\}\n```\nexample --configure\n```\n"#),
                    "\(page)")
            #expect(matches(#"\n- Start the server and \[check the log\] "# + id + #"a\}\n```\nexample serve\n```\n- Optional clean up when done\n```\nexample clean\n```\n"#),
                    "\(page)")
            #expect(page.contains("- Values:\n| K | V |\n| --- | --- |\n| a | 1 |\n```\nprint(a)\n```\n## Terms"), "\(page)")

            // A term's words before its block in its line, the words after it below it.
            #expect(page.contains("## Terms\nUsage: call it\n```\nrun(1)\n```\nand more\n"), "\(page)")
            #expect(page.contains("The value:\n```\nv = 1\n```\n### Title with code\n```\nt = 5\n```\n"), "\(page)")

            // Every character the block shows, each link with its id; a link's line breaks in place.
            #expect(matches(#"## Names\n```\nref \[\["Timing Side Channels in Practice" TIMING\] "# + id + #"a\}\] end\n"#
                + #"see \[Section four 4\] "# + id + #"a\}\. Handshake\nbefore\n\[next\] "# + id + #"a\}\nafter\n```\n"#), "\(page)")

            // A kept block says its name; a box the code sits in says its state.
            #expect(matches(#"\n\[code block: Example listing\] "# + id + #"pre\} \[scrollable ↕ 0% · top\]\n```\ns1\n"#), "\(page)")
            #expect(matches(#"\n\[code block\] \[aria: COLLAPSED\] "# + id + #"div\}\n```\nfolded line 1\nfolded line 2\ntail\n```\n"#), "\(page)")

            // A listing the page gives no height is no block: the item's label carries it, as before.
            #expect(matches(#"## Hidden\n  \[An item with a listing it hides ZEROHEIGHT code\] "# + id + #"li\}\n"#), "\(page)")
            #expect(!page.contains("```\nZEROHEIGHT"), "\(page)")

            // A slot two shadow roots down is the block's text; a frame prints after the block.
            #expect(page.contains("## Slots\n```\nstart [NESTED] end\n```\n"), "\(page)")
            #expect(matches(#"## Frame\n```\nframe:  end\n```\n\[frame link\] "# + id + #"a\}\n## After"#), "\(page)")
            #expect(codeFences(lines).allSatisfy { $0.close != nil })
            let structure = PageStructure(lines: lines, codeBlocks: true)
            #expect(structure.sections.map(\.title) == ["Words", "Steps", "Terms", "Title with code", "Names", "Hidden", "Slots", "Frame", "After"],
                    "\(page)")
        }
    }

    /// The words around a block print once. Words before it in a paragraph or a caption inside an
    /// item are the item's line, and the words after it print below it; a heading, a term or a
    /// caption that opens with its code has the words after the code as its line, above the
    /// block; an item whose box opens with it has a bare marker, the words below the block. A
    /// `<pre>` the read prints no block for, under `aria-hidden`, leaves the item around it a
    /// label, as before: its words in the label, its id kept. A block behind an open dialog (a
    /// cookie bar, a chat window) prints as a block: the page's labels and lines still print
    /// there, and its code read as words made a heading of a comment.
    @Test func wordsAroundABlockPrintOnce() async throws {
        try #require(codeBlockBrowserIsAvailable)
        let server = LocalPageServer(html: codeBlockAroundHTML)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            let page = pageMarkdown(opened.output)
            let id = #"\{aloha-id="[^"]+" "#

            #expect(page.contains("- Run this command first:\n```\nnpm install thing\n```\nthen go\n"), "\(page)")
            #expect(page.contains("- Listing one shows it\n```\na = 1\n```\n## Opening blocks"), "\(page)")
            #expect(page.contains("""
                ## Opening blocks
                ### Title words
                ```
                x = 1
                ```
                term words
                ```
                y = 2
                ```
                The term's text.
                Listing two
                ```
                z = 3
                ```
                ## Item opening
                -
                ```
                w = 4
                ```
                words after the block
                ## Hidden art
                """), "\(page)")
            #expect(page.range(of: #"## Hidden art\n  \[Example words for this item decorative art\] "# + id + #"li\}\n## After"#,
                               options: .regularExpression) != nil, "\(page)")
            for words in ["Run this command first:", "then go", "Listing one shows it", "Title words", "term words", "Listing two",
                          "words after the block", "Example words for this item"] {
                #expect(page.components(separatedBy: words).count == 2, "\(words): \(page)")
            }
        }

        let behind = LocalPageServer(html: codeBlockBehindDialogHTML)
        try behind.start()
        defer { behind.stop() }
        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": behind.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            let page = pageMarkdown(opened.output)
            #expect(page.contains("""
                # Behind
                - Words of an item behind the dialog
                ```
                behind = 1
                ```
                ```
                # setup comment
                run_setup()
                ```
                The dialog's own words.
                """), "\(page)")
            #expect(page.components(separatedBy: "behind = 1").count == 2, "\(page)")
            #expect(PageStructure(lines: page.components(separatedBy: "\n"), codeBlocks: true).sections.map(\.title) == ["Behind"],
                    "\(page)")
        }
    }

    /// A box with no size of its own around a block -- `display: contents`, a wrapper around a
    /// floated block -- leaves the block in the item that holds it, in the read the tools give
    /// (the clean pass drops such a box) as in the one without that pass: the item's words once,
    /// then its code, inside the page's top container.
    @Test func aBlockInAZeroBoxStaysInItsItem() async throws {
        try #require(codeBlockBrowserIsAvailable)
        let server = LocalPageServer(html: codeBlockZeroBoxHTML)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            let tabId = try #require(tabIdentifier(opened))
            let tab = try #require(session.tabs?.tab(tabId) as? CDPTabHandle)
            let raw = try await tab.domService.getInteractMarkdown(
                includeScreenshot: false, highlight: false, serializeOptions: DomSerializeOptions(includeUrls: false, cleanDom: false, codeBlocks: true))
            for page in [pageMarkdown(opened.output), raw.snapshotMarkdown] {
                #expect(page.contains("""
                    [main]
                    # Guide
                    The guide's first paragraph.
                    - Install it with this command
                    ```
                    npm i some-pkg
                    ```
                    - Then start it
                    ```
                    npm start
                    ```
                    - Float item words here
                    ```
                    float_code = 2
                    ```
                    After the list.
                    """), "\(page)")
                for words in ["Install it with this command", "Then start it", "Float item words here"] {
                    #expect(page.components(separatedBy: words).count == 2, "\(words): \(page)")
                }
            }
        }
    }

    /// A block in a shadow root prints once, as a block, whatever its host prints: a control
    /// host says what it holds, a span or a heading host is no label for it, an item holding it
    /// is no label either, and a paragraph host's words leave the code out.
    @Test func aBlockInAShadowRootPrintsOnce() async throws {
        try #require(codeBlockBrowserIsAvailable)
        let server = LocalPageServer(html: codeBlockShadowHostHTML)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            let tabId = try #require(tabIdentifier(opened))
            let tab = try #require(session.tabs?.tab(tabId) as? CDPTabHandle)
            let raw = try await tab.domService.getInteractMarkdown(
                includeScreenshot: false, highlight: false, serializeOptions: DomSerializeOptions(includeUrls: false, cleanDom: false, codeBlocks: true))
            for page in [pageMarkdown(opened.output), raw.snapshotMarkdown] {
                func matches(_ pattern: String) -> Bool {
                    page.range(of: pattern, options: .regularExpression) != nil
                }
                let id = #"\{aloha-id="[^"]+" "#
                #expect(matches(#"# Shadow hosts\n\[code block below\] "# + id + #"x-copy\}\n```\ncopy_code --all\nsecond_line\n```\n"#
                    + #"\[code block below\] "# + id + #"div\}\n```\nhost_div_code = 1\nhost_div_two = 2\n```\n"#
                    + #"```\nshadow_span_code = 1234567890\nline_two_here = 2\n```\n## Heading text\n```\nshadow_heading_code = 1\n```\n"#),
                        "\(page)")
                #expect(page.contains("- Install it from the sample in a shadow root\n```\nsample_code = 1\n```\nAfter."), "\(page)")
                for words in ["copy_code", "second_line", "host_div_code", "host_div_two", "shadow_span_code", "line_two_here",
                              "shadow_heading_code", "host_p_code", "sample_code", "Install it from the sample", "Paragraph words"] {
                    #expect(page.components(separatedBy: words).count == 2, "\(words): \(page)")
                }
            }
        }
    }

    /// The items of a box laid out as a row -- a flex row, a grid of two columns -- share one
    /// line, as the page shows them: a highlighter's line number and its code, a space between.
    /// An item the page puts on a row below, by a column box or a wrap, starts a line of its own,
    /// and so does one beside an item over several lines: the page has it by the first of them.
    /// The cells of a table row share their row's line, a tab between them, as innerText has it.
    /// A blank between the items of a row, or right in a table, its body or a row, is no item:
    /// the page lays out nothing for it.
    @Test func itemsOfARowShareALine() async throws {
        try #require(codeBlockBrowserIsAvailable)
        let server = LocalPageServer(html: codeBlockRowLinesHTML)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            let page = pageMarkdown(opened.output)
            #expect(page.contains("""
                # Row lines
                ```
                1 package main
                2
                3 import "fmt"
                ```
                ```
                1 gamma()
                2 delta()
                ```
                ```
                col_one
                col_two
                ```
                ```
                wrap_one
                wrap_two
                ```
                ```
                first_line = 1
                second_line = 2
                """), "\(page)")
            #expect(page.range(of: #"\nsecond_line = 2\n\[Copy\] \{aloha-id="[^"]+" button\}\n```\n```\n"#, options: .regularExpression) != nil,
                    "\(page)")
            #expect(page.contains("```\ncell_1\tcell_2\tcell_3 cell_4\ncell_5\tcell_6\n```\n```\ntc_a\ttc_b\n```\n"
                + "```\n1\ttable_line_one()\n2\ttable_line_two()\n```\n```\nti_a\tti_b\n```\n"
                + "```\n7 flex_line_one\n8 flex_line_two\n9 grid_line()\n```\nEnd."), "\(page)")
        }
    }

    /// A control in a block prints what it shows once: a link whose label leaves its `<code>`
    /// part out prints its text, and a control inside another prints after it, as itself, its
    /// words not also in the outer one's brackets -- a button, and an element the read keeps on
    /// its own (a click handler, a tab stop), also under a bar that covers the block. A `<code>`
    /// with a tab stop, which prints no line of its own, stays the link's words, and so does a
    /// span that is all a link shows. An image shown says its alt text in place.
    @Test func aControlInABlockPrintsItsWordsOnce() async throws {
        try #require(codeBlockBrowserIsAvailable)
        let server = LocalPageServer(html: codeBlockControlWordsHTML)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            let page = pageMarkdown(opened.output)
            let id = #"\{aloha-id="[^"]+" "#
            #expect(page.range(of: #"# Control words\n```\ncall \[helper_fn\(\)\] "# + id + #"a\} now\nsee \[other_name\] "# + id + #"a\} too\n```\n"#
                + #"```\n\[link_start link_end\] "# + id + #"a\} \[inner_btn\] "# + id + #"button\} tail_text\n```\n"#
                + #"```\nva \[va_out va_end\] "# + id + #"a\} \[va_span\] "# + id + #"span\} va_tail\n```\n"#
                + #"```\nvb \[vb_out vb_end\] "# + id + #"a\} \[vb_span\] "# + id + #"span\}\n```\n"#
                + #"```\nvc \[vc_out vc_end\] "# + id + #"a\} \[An abbreviation vc_abbr\] "# + id + #"abbr\}\n```\n"#
                + #"```\nvd \[vd_code\(\)\] "# + id + #"a\} vd_tail\n```\n"#
                + #"```\nve \[ve_whole\] "# + id + #"a\} ve_tail\n```\n"#
                + #"```\na icon_word b\nc  d\n```\nEnd\."#,
                options: .regularExpression) != nil, "\(page)")
            for words in ["helper_fn", "inner_btn", "va_span", "vb_span", "vc_abbr", "vd_code", "ve_whole"] {
                #expect(page.components(separatedBy: words).count == 2, "\(words): \(page)")
            }
        }

        let covered = LocalPageServer(html: codeBlockCoveredControlHTML)
        try covered.start()
        defer { covered.stop() }
        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": covered.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            let page = pageMarkdown(opened.output)
            let id = #"\{aloha-id="[^"]+" "#
            let occ = #" \[occ:[^\]]+\]"#
            #expect(page.range(of: #"```\ncv \[cv_out cv_end\] "# + id + "a\\}" + occ + #" \[cv_span\] "# + id + "span\\}" + occ + #" cv_tail\n```"#,
                               options: .regularExpression) != nil, "\(page)")
            #expect(page.components(separatedBy: "cv_span").count == 2, "\(page)")
        }
    }

    /// A label's words name its field, around a block as anywhere: they print in the field's
    /// line, not also as a line of their own above the block. A label of no field keeps them. A
    /// clickable box around a block keeps its line and its id, though its words but the code are
    /// all its controls' and its heading's.
    @Test func aLabelNamesItsFieldAndACardKeepsItsId() async throws {
        try #require(codeBlockBrowserIsAvailable)
        let server = LocalPageServer(html: codeBlockLabelHTML)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            let page = pageMarkdown(opened.output)
            #expect(page.range(of: #"# Label\n```\nkey = value\n```\ninput\("Config file key = value", value="abc"\) \{aloha-id="[^"]+" input\}\n"#
                               + #"Words of a label with no field\n```\nlabel_code = 1\n```\n"#
                               + #"\[Card title here More Run\] \{aloha-id="[^"]+" div\}\n### Card title here\n```\ncard_code = 1\n```\n"#
                               + #"\[More\] \{aloha-id="[^"]+" a\}\n\[Run\] \{aloha-id="[^"]+" button\}\nEnd\."#,
                               options: .regularExpression) != nil, "\(page)")
        }
    }

    /// Only a read that asks for code blocks gets them. The script a host builds with the
    /// defaults walks a `<pre>` node by node, as every walk did before blocks: no node says
    /// `preformatted`, and each of the highlighter's spans is a node of its own -- a host whose own
    /// pass over the nodes knows nothing of blocks would otherwise get a `<pre>` with no text. A
    /// read with the default options prints no fence. This package's own read asks, and prints
    /// the block whole.
    @Test func onlyAReadThatAsksGetsCodeBlocks() async throws {
        try #require(codeBlockBrowserIsAvailable)
        let server = LocalPageServer(html: codeBlockAskedHTML)
        try server.start()
        defer { server.stop() }

        try await withHeadlessBrowser { session in
            let opened = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(opened.isError != true, "open failed: \(opened.output)")
            #expect(pageMarkdown(opened.output).contains("""
                # Asked
                ```
                import os
                def size(path):
                    return os.stat(path)
                ```
                After the code.
                """), "\(opened.output)")
            let tabId = try #require(tabIdentifier(opened))
            let tab = try #require(session.tabs?.tab(tabId) as? CDPTabHandle)

            let hostNodes = try await walkedNodes(tab, buildAgentDomTreeScript(highlight: false, focusInteractive: false))
            #expect(!hostNodes.contains { ($0["content"] as? [String: Any])?.keys.contains("preformatted") ?? false })
            let hostPre = try #require(hostNodes.first { ($0["element"] as? [String: Any])?["tagName"] as? String == "pre" })
            let preXPath = try #require((hostPre["element"] as? [String: Any])?["xpath"] as? String)
            let tokens = hostNodes.compactMap { node -> String? in
                guard let element = node["element"] as? [String: Any], element["tagName"] as? String == "span",
                      (element["xpath"] as? String)?.hasPrefix(preXPath + "/") == true else { return nil }
                return (element["textContent"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            #expect(tokens == ["import", "os", "def", "size", "path", "return", "os", "stat", "path"], "\(tokens)")

            let blockNodes = try await walkedNodes(tab, buildAgentDomTreeScript(highlight: false, focusInteractive: false, codeBlocks: true))
            let blockPre = try #require(blockNodes.first { ($0["element"] as? [String: Any])?["tagName"] as? String == "pre" })
            #expect((blockPre["content"] as? [String: Any])?["preformatted"] as? [String]
                    == ["import os\ndef size(path):\n    return os.stat(path)"])
            #expect((blockPre["children"] as? [String])?.isEmpty == true)

            let plain = try await tab.domService.getInteractMarkdown(
                includeScreenshot: false, highlight: false, serializeOptions: DomSerializeOptions())
            #expect(!plain.markdown.contains("```"), "\(plain.markdown)")
            #expect(plain.markdown.contains("# Asked\nimport\nos\ndef\nsize\npath\n"), "\(plain.markdown)")
            #expect(plain.markdown.contains("After the code."), "\(plain.markdown)")
        }
    }

    /// A read that does not ask for code blocks takes no line for code anywhere: a `<pre>` holding
    /// a markdown example prints its lines as the read before blocks did, three backticks and all,
    /// with no backslash and no word on how code blocks read. A read that asks prints the example
    /// as one block, in a longer fence, and says how blocks read.
    @Test func aReadThatDoesNotAskTakesNoLineForCode() async throws {
        try #require(codeBlockBrowserIsAvailable)
        let server = LocalPageServer(html: codeBlockExampleHTML)
        try server.start()
        defer { server.stop() }

        let plain = AgentWebExtractionOptions(cleanDom: true, defaultIncludeScreenshot: false, batchHints: true)
        #expect(!plain.codeBlocks)
        let session = try await BrowserToolSession.launch(headless: true, port: nil, webExtractionOptions: plain)
        let unasked = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
        await session.shutdown()
        #expect(unasked.isError != true, "open failed: \(unasked.output)")
        #expect(pageMarkdown(unasked.output).contains("""
            A block is written like this:
            ```
            # not a heading
            print('hi')
            ```
            After the example.
            """), "\(unasked.output)")
        #expect(!unasked.output.contains("\\```"), "\(unasked.output)")
        #expect(!unasked.output.contains(codeBlockSentence), "\(unasked.output)")

        try await withHeadlessBrowser { session in
            let asked = await session.run("manage_tabs", arguments: ["action": "open", "url": server.url])
            #expect(asked.isError != true, "open failed: \(asked.output)")
            #expect(pageMarkdown(asked.output).contains("""
                A block is written like this:
                ````
                ```
                # not a heading
                print('hi')
                ```
                ````
                After the example.
                """), "\(asked.output)")
            #expect(asked.output.contains(codeBlockSentence), "\(asked.output)")
        }
    }
}
