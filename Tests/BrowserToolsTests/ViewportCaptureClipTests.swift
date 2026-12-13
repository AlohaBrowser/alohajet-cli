import Foundation
import Testing
import ToolABI
import CDP
@testable import BrowserTools

// The viewport capture is what a run's step trace keeps of each tool step, and what a judge is
// later shown. Sent with no `clip`, it was seen on a headless Chromium to come back as the page
// moved down by its scroll offset, white above it, for a whole run; captures of the same tab that
// named their rectangle were right. So the capture names the visual viewport, at the page's
// scroll position.
//
// These cases fail the moment the clip is dropped, or is taken from anywhere but where the
// page is scrolled to.

@Suite("The viewport capture names its rectangle")
struct ViewportCaptureClipTests {

    @Test("the capture is clipped to the visual viewport the endpoint reports")
    @MainActor
    func captureIsClippedToTheVisualViewport() async throws {
        let fixture = try await makePageToolsCDPFixture()
        fixture.cdp.screenshotData = "QUJD"

        let handle = try #require(
            fixture.tabsService.window!.tabs.tab(fixture.tabId) as? CDPTabHandle,
            "the fixture tab is not CDP-backed")
        let metadata = try await handle.browserTab.getViewportBase64WithMetadata(nil, 1)
        #expect(metadata?.base64 == "data:image/jpeg;base64,QUJD")

        let capture = try #require(
            fixture.cdp.commands(for: "Page.captureScreenshot").last, "no capture was sent")
        let clip = try #require(capture.params["clip"], "the capture named no rectangle")
        // The fake browser's layout metrics: a 1024x768 visual viewport, not scrolled.
        #expect(clip["x"]?.doubleValue == 0)
        #expect(clip["y"]?.doubleValue == 0)
        #expect(clip["width"]?.doubleValue == 1024)
        #expect(clip["height"]?.doubleValue == 768)
        #expect(clip["scale"]?.doubleValue == 1)
    }

    @Test("the rectangle is where the page is scrolled to")
    func clipFollowsTheScrollPosition() throws {
        let metrics: JSValue = .object([
            ("cssVisualViewport", .object([
                ("pageX", .number(12)), ("pageY", .number(1157)),
                ("clientWidth", .number(1265)), ("clientHeight", .number(857))
            ]))
        ])
        let clip = try #require(CDPBrowserTab.visualViewportClip(metrics))
        #expect(clip["x"]?.doubleValue == 12)
        #expect(clip["y"]?.doubleValue == 1157)
        #expect(clip["width"]?.doubleValue == 1265)
        #expect(clip["height"]?.doubleValue == 857)
        #expect(clip["scale"]?.doubleValue == 1)
    }

    @Test("no rectangle is named when the endpoint reports no visual viewport with a size")
    func noClipWithoutAVisualViewport() {
        #expect(CDPBrowserTab.visualViewportClip(nil) == nil)
        #expect(CDPBrowserTab.visualViewportClip(.object([])) == nil)
        let flat: JSValue = .object([
            ("cssVisualViewport", .object([("clientWidth", .number(1024)), ("clientHeight", .number(0))]))
        ])
        #expect(CDPBrowserTab.visualViewportClip(flat) == nil)
    }
}
