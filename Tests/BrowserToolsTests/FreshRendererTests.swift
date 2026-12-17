import Testing
@testable import BrowserTools

/// ALOHAJET_FRESH_RENDERER: the switch, and that a live tab handle can end its renderer.
@Suite struct FreshRendererTests {

    @Test func switchIsOffUnlessSet() {
        #expect(!FreshRenderer.isEnabled(environment: [:]))
        #expect(!FreshRenderer.isEnabled(environment: ["ALOHAJET_FRESH_RENDERER": "0"]))
        #expect(FreshRenderer.isEnabled(environment: ["ALOHAJET_FRESH_RENDERER": "1"]))
    }

    @Test func aLiveTabHandleCanEndItsRenderer() {
        #expect((CDPTabHandle.self as Any.Type) is RendererCrashing.Type)
    }
}
