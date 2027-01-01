import Foundation
import Testing
import WebKit
@testable import Bellcote

/// Two chats share a name, and the page checks which of them is open by its ID before it sends.
@MainActor
struct SendGuardTests {
    private static let page = """
    <div id="side"></div>
    <div id="pane-side">
      <div role="listitem" id="one"><span title="Alex">Alex</span></div>
      <div role="listitem" id="two"><span title="Alex">Alex</span></div>
    </div>
    <div id="main"><header><span dir="auto" title="Alex">Alex</span></header>
      <footer><div contenteditable="true" role="textbox"></div><button aria-label="Send">Send</button></footer></div>
    <script>
    for (const id of ['one', 'two']) {
      const row = document.getElementById(id);
      row.__reactFiber$test = { key: 'chat-' + id + '@c.us', return: null };
    }
    window.sent = [];
    const box = document.querySelector('footer div');
    document.querySelector('footer button').addEventListener('click', () => { sent.push(box.textContent); box.textContent = ''; });
    window.pick = (id) => { for (const r of document.querySelectorAll('#pane-side [role=listitem]')) r.setAttribute('aria-selected', String(r.id === id)); };
    </script>
    """

    private func loaded() async throws -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(
            WKUserScript(source: Bridge.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 400), configuration: config)
        web.loadHTMLString(Self.page, baseURL: nil)
        for _ in 0..<100 {
            if try await run(web, "return String(!!(window.pick && window.__bellcote));") == "true" { return web }
            try await Task.sleep(for: .milliseconds(50))
        }
        try #require(Bool(false), "the page did not load")
        return web
    }

    private func run(_ web: WKWebView, _ script: String) async throws -> String {
        try await web.callAsyncJavaScript(script, contentWorld: .page) as? String ?? "nil"
    }

    @Test func insertRefusesTheOtherChatOfTheSameName() async throws {
        let web = try await loaded()
        let insert = "return await window.__bellcote.insert('Alex', 'hi', [], 'one@c.us');"
        _ = try await run(web, "pick('two'); return '';")
        #expect(try await run(web, insert) == "wrong-chat")
        _ = try await run(web, "pick(''); return '';") // the open chat's row isn't in the list
        #expect(try await run(web, insert) == "wrong-chat")
        _ = try await run(web, "pick('one'); return '';")
        #expect(try await run(web, insert) != "wrong-chat")
    }

    @Test func submitChecksTheChatAgain() async throws {
        let web = try await loaded()
        let submit = "box.textContent = 'hi'; return await window.__bellcote.submit('Alex', 'one@c.us') + ' ' + sent.length;"
        #expect(try await run(web, "pick('two'); " + submit) == "wrong-chat 0")
        #expect(try await run(web, "pick('one'); " + submit) == "ok 1")
    }

    /// The compose box sends without an ID, as before.
    @Test func withoutAnIDTheNameDecides() async throws {
        let web = try await loaded()
        #expect(try await run(web, "pick('two'); box.textContent = 'hi'; return await window.__bellcote.submit('Alex', '');") == "ok")
    }
}
