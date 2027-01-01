import JavaScriptCore
import Testing
@testable import Bellcote

struct PageTitleTests {
    /// A page whose real title is `native`, with the script installed; `sent` collects the bridge messages.
    private func page() -> JSContext {
        let js = JSContext()!
        js.evaluateScript("""
        var native = 'WhatsApp', sent = [], window = this;
        function Document() {}
        Object.defineProperty(Document.prototype, 'title', {
          configurable: true, get() { return native; }, set(v) { native = v; } });
        var document = new Document();
        window.webkit = { messageHandlers: { bellcote: { postMessage: (m) => sent.push(m.type + ':' + m.title) } } };
        """)
        js.evaluateScript(PageTitle.script)
        return js
    }

    @Test func aNewTitleIsSentAndTheRealOneStays() {
        let js = page()
        #expect(js.evaluateScript("document.title")?.toString() == "WhatsApp")
        js.evaluateScript("document.title = '(43) WhatsApp'; document.title = '(43) WhatsApp'; document.title = '(44) WhatsApp'")
        #expect(js.evaluateScript("sent.join('|')")?.toString() == "title:(43) WhatsApp|title:(44) WhatsApp")
        #expect(js.evaluateScript("document.title")?.toString() == "(44) WhatsApp")
        #expect(js.evaluateScript("native")?.toString() == "WhatsApp")
        #expect(js.exception == nil)
    }

    @Test func thePageGetsTheScriptOnEveryLoad() {
        #expect(WebController.userScriptSources(startQuiet: true).contains(PageTitle.script))
        #expect(WebController.userScriptSources(startQuiet: false).contains(PageTitle.script))
    }

    /// Without it WebKit suspends a hidden page whose title never changed, and alerts come minutes late.
    @Test @MainActor func theHiddenPageIsNeverSuspended() {
        #expect(WebController.pageConfiguration().preferences.inactiveSchedulingPolicy == .throttle)
    }
}
