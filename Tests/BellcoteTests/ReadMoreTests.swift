import Foundation
import Testing
import WebKit
@testable import Bellcote

/// Runs the bridge script on a small page that cuts long texts the way WhatsApp Web's own component does:
/// an ellipsis, a button with the `caption-read-more-button` test ID, 3072 more characters per click, and the
/// text is cut again whenever the row is rebuilt or the message is edited. The live page is not involved.
@MainActor
struct ReadMoreTests {
    private static let page = """
    <div id="main"><header><span dir="auto" title="Ann">Ann</span></header>
    <div data-testid="conversation-panel-messages" style="height:300px;overflow-y:auto"></div></div>
    <script>
    const list = document.querySelector('[data-testid="conversation-panel-messages"]');
    const texts = {};
    function fill(id, inQuote) {
      const row = document.querySelector('[data-id="' + id + '"]').parentElement;
      row.querySelector('.slot').innerHTML = '<div data-testid="msg-container">' +
        (inQuote ? '<div data-testid="quoted-message"><span data-testid="selectable-text">q</span><div class="read-more-button">Read more</div></div>' : '') +
        '<div data-pre-plain-text="[09:38, 17.11.2026] Ann: "><span data-testid="selectable-text"><span class="t"></span></span><span class="b"></span></div><div data-testid="msg-meta"><span class="e"></span>09:38</div></div>';
      let limit = 768;
      const draw = () => {
        const cut = texts[id].length - limit > limit * 0.1;
        row.querySelector('.t').textContent = cut ? texts[id].slice(0, limit) + '…' : texts[id];
        row.querySelector('.b').innerHTML = cut ? ' <div role="button" data-testid="caption-read-more-button" class="read-more-button">Read more</div>' : '';
        const b = row.querySelector('.b [role=button]');
        if (b) b.addEventListener('click', () => { if (window.stuck) return; limit += 3072; draw(); });
      };
      draw();
      row.edit = (text) => { texts[id] = text; limit = 768; draw(); };
    }
    function empty(id) { document.querySelector('[data-id="' + id + '"]').parentElement.querySelector('.slot').innerHTML = ''; }
    function add(id, text, inQuote) {
      texts[id] = text;
      const row = document.createElement('div');
      row.setAttribute('role', 'row');
      row.innerHTML = '<div data-id="' + id + '"></div><div class="slot"></div>';
      list.appendChild(row);
      fill(id, inQuote);
    }
    const long = (n) => Array.from({ length: n }, (_, i) => String.fromCharCode(97 + i % 26)).join('');
    add('short', 'hello', true);
    add('long', long(2000));
    add('huge', long(9000));
    </script>
    """

    /// The bridge publishes messages through this handler; the last items are kept.
    private final class Inbox: NSObject, WKScriptMessageHandler {
        var items: [String: [String: Any]] = [:]
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any], dict["type"] as? String == "messages" else { return }
            items = [:]
            for item in dict["items"] as? [[String: Any]] ?? [] { items[item["id"] as? String ?? ""] = item }
        }
        func length(_ id: String) -> Int { (items[id]?["text"] as? String ?? "").count }
        func more(_ id: String) -> Bool? { items[id]?["more"] as? Bool }
    }

    private func loaded() async throws -> (WKWebView, Inbox) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let inbox = Inbox()
        config.userContentController.add(inbox, name: "bellcote")
        config.userContentController.addUserScript(
            WKUserScript(source: Bridge.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 400), configuration: config)
        web.loadHTMLString(Self.page, baseURL: nil)
        try await wait { inbox.items["huge"] != nil }
        return (web, inbox)
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        try #require(condition())
    }

    private func readMore(_ web: WKWebView, _ id: String, all: Bool = false) async throws -> [String: Any] {
        let value = try await web.callAsyncJavaScript("return await window.__bellcote.readMore(id, all);",
                                                      arguments: ["id": id, "all": all], contentWorld: .page)
        return try #require(value as? [String: Any])
    }

    private func run(_ web: WKWebView, _ script: String) async throws {
        _ = try await web.callAsyncJavaScript(script, contentWorld: .page)
    }

    @Test func onlyCutTextsAreMarkedAndTheLabelStaysOut() async throws {
        let (_, inbox) = try await loaded()
        #expect(inbox.more("short") == false) // the button inside its quote doesn't count
        #expect(inbox.items["short"]?["text"] as? String == "hello")
        #expect(inbox.more("long") == true)
        #expect(inbox.length("long") == 769)
    }

    @Test func eachPressShowsTheNextPartAndItSurvivesARebuiltRow() async throws {
        let (web, inbox) = try await loaded()
        #expect(try await readMore(web, "long")["status"] as? String == "ok")
        try await wait { inbox.length("long") == 2000 }
        #expect(inbox.more("long") == false)

        #expect((try await readMore(web, "huge")["text"] as? String)?.count == 3841)
        try await wait { inbox.length("huge") == 3841 }
        #expect(inbox.more("huge") == true)

        // The page cuts both again when it rebuilds the rows; the opened texts stay.
        try await run(web, "fill('long'); fill('huge'); add('new', 'x');")
        try await wait { inbox.items["new"] != nil }
        #expect(inbox.length("long") == 2000)
        #expect(inbox.length("huge") == 3841)
        // The next press continues from what is shown, not from the cut page.
        #expect((try await readMore(web, "huge")["text"] as? String)?.count == 6913)
    }

    @Test func allOpensTheWholeText() async throws {
        let (web, inbox) = try await loaded()
        #expect((try await readMore(web, "huge", all: true)["text"] as? String)?.count == 9000)
        try await wait { inbox.length("huge") == 9000 }
        #expect(inbox.more("huge") == false)
    }

    @Test func anEditedMessageDropsTheOpenedText() async throws {
        let (web, inbox) = try await loaded()
        _ = try await readMore(web, "long")
        try await wait { inbox.length("long") == 2000 }
        try await run(web, "texts['long'] = 'edited ' + long(2000); fill('long');")
        try await wait { (inbox.items["long"]?["text"] as? String)?.hasPrefix("edited") == true }
        #expect(inbox.length("long") == 769)
        #expect(inbox.more("long") == true)
    }

    /// The cut text is the same before and after such an edit.
    @Test(arguments: ["""
        document.querySelector('[data-id="long"]').parentElement.edit(texts['long'] + ' edited');
        """, """
        texts['long'] += ' edited'; fill('long');
        document.querySelector('[data-id="long"]').parentElement.querySelector('.e').textContent = 'Edited ';
        """])
    func anEditPastTheCutDropsTheOpenedText(edit: String) async throws {
        let (web, inbox) = try await loaded()
        _ = try await readMore(web, "long")
        try await wait { inbox.length("long") == 2000 }
        try await run(web, edit)
        try await wait { inbox.length("long") == 769 }
        #expect(inbox.more("long") == true)
        #expect((try await readMore(web, "long")["text"] as? String)?.hasSuffix(" edited") == true)
    }

    @Test func thePageGoesBackToItsBottom() async throws {
        let (web, _) = try await loaded()
        try await run(web, "list.scrollTop = list.scrollHeight;")
        _ = try await readMore(web, "huge", all: true)
        let gap = try await web.callAsyncJavaScript(
            "return list.scrollHeight - list.clientHeight - list.scrollTop;", contentWorld: .page) as? Double
        #expect(try #require(gap) < 2)
    }

    @Test func aPressWaitingForAnotherChatDoesNothing() async throws {
        let (web, _) = try await loaded()
        let value = try await web.callAsyncJavaScript("""
            let release;
            const lock = window.__wbScrollLock;
            lock.tail = new Promise((r) => { release = r; });
            const press = window.__bellcote.readMore('long', false);
            document.querySelector('header span').textContent = 'Bob';
            document.querySelector('header span').title = 'Bob';
            release();
            return (await press).status;
            """, contentWorld: .page)
        #expect(value as? String == "chat-changed")
    }

    @Test func anUnknownMessageIsNotSearchedFor() async throws {
        let (web, _) = try await loaded()
        let start = ContinuousClock.now
        #expect(try await readMore(web, "gone")["status"] as? String == "not-found")
        #expect(ContinuousClock.now - start < .seconds(3))
    }

    @Test func anEmptiedRowIsScrolledBackIn() async throws {
        let (web, _) = try await loaded()
        // Like the live page: an empty row fills once it is scrolled into view.
        try await run(web, """
            empty('long');
            const row = document.querySelector('[data-id="long"]').parentElement;
            row.scrollIntoView = () => fill('long');
            """)
        #expect((try await readMore(web, "long")["text"] as? String)?.count == 2000)
    }

    @Test func aButtonThatDoesNothingIsReported() async throws {
        let (web, inbox) = try await loaded()
        try await run(web, "window.stuck = true;")
        #expect(try await readMore(web, "long")["status"] as? String == "no-change")
        #expect(inbox.more("long") == true)
    }
}
