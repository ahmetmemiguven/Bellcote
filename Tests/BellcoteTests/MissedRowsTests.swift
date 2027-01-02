import Foundation
import Testing
import WebKit
@testable import Bellcote

/// Runs the bridge script on a small page that draws messages the way WhatsApp Web does: only the rows near
/// the viewport have a bubble, and a message that arrives while the chat isn't at the bottom doesn't scroll it
/// (e.g. a reply sent from the phone below an unread message). The live page is not involved.
@MainActor
struct MissedRowsTests {
    private static let page = """
    <div id="main"><header><span dir="auto" title="Ann">Ann</span></header>
    <div data-testid="conversation-panel-messages" style="height:300px;overflow-y:auto"></div></div>
    <script>
    const list = document.querySelector('[data-testid="conversation-panel-messages"]');
    let waiting = [];
    let most = Infinity; // rows the page keeps; it drops the oldest beyond that
    const extra = {};
    let moves = 0;
    const atBottom = () => list.scrollHeight - list.scrollTop - list.clientHeight < 100;
    function add(id) {
      const row = document.createElement('div');
      row.setAttribute('role', 'row');
      row.style.height = '100px';
      row.innerHTML = '<div data-id="' + id + '"></div><div class="slot"></div>';
      list.appendChild(row);
    }
    function draw() {
      if (waiting.length && atBottom()) {
        for (const id of waiting.splice(0, 5)) add(id);
        while (list.children.length > most) { list.firstChild.remove(); list.scrollTop -= 100; }
      }
      for (const row of list.children) {
        const top = row.offsetTop - list.offsetTop - list.scrollTop;
        const near = top > -150 && top < 350;
        const slot = row.querySelector('.slot'), id = row.firstChild.dataset.id;
        if (near && !slot.firstChild && id !== 'notice') slot.innerHTML = '<div data-testid="msg-container"><span data-testid="selectable-text">' + id + '</span>' + (extra[id] || '') + '</div>';
        if (!near) slot.innerHTML = '';
      }
    }
    for (let i = 0; i < 20; i++) add('m' + i);
    list.scrollTop = list.scrollHeight;
    draw();
    setInterval(draw, 20);
    let last = list.scrollTop;
    setInterval(() => { if (list.scrollTop !== last) { last = list.scrollTop; moves++; } }, 10);
    </script>
    """

    private final class Inbox: NSObject, WKScriptMessageHandler {
        var ids: [String] = []
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any], dict["type"] as? String == "messages" else { return }
            ids = (dict["items"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        }
    }

    private func loaded() async throws -> (WKWebView, Inbox) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // Like the open popover: WebKit puts a page that is in no window to sleep.
        config.preferences.inactiveSchedulingPolicy = .none
        let inbox = Inbox()
        config.userContentController.add(inbox, name: "bellcote")
        for source in [Bridge.script, BridgeMedia.script] {
            config.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 400), configuration: config)
        web.loadHTMLString(Self.page, baseURL: nil)
        try await wait(inbox, last: "m19")
        return (web, inbox)
    }

    private func wait(_ inbox: Inbox, last id: String) async throws {
        // Generous: WebKit slows the timers of a page that is in no window.
        for _ in 0..<600 where inbox.ids.last != id { try await Task.sleep(for: .milliseconds(50)) }
        try #require(inbox.ids.last == id, "got \(inbox.ids.suffix(14))")
    }

    @discardableResult
    private func run(_ web: WKWebView, _ script: String) async throws -> Any? {
        try await web.callAsyncJavaScript(script, contentWorld: .page)
    }

    @Test func rowsLeftEmptyBelowTheScreenAreRead() async throws {
        let (web, inbox) = try await loaded()
        try await run(web, "for (let i = 0; i < 12; i++) add('new' + i); window.__bellcote.setActive(true);")
        try await wait(inbox, last: "new11")
        #expect(inbox.ids.suffix(12) == (0..<12).map { "new\($0)" })
    }

    @Test func rowsThePageHoldsBackUntilTheBottomAreRead() async throws {
        let (web, inbox) = try await loaded()
        try await run(web, "list.scrollTop -= 400; waiting = ['theirs', 'phone']; window.__bellcote.setActive(true);")
        try await wait(inbox, last: "phone")
        #expect(inbox.ids.suffix(3) == ["m19", "theirs", "phone"])
    }

    @Test func nothingScrollsWhileThePopoverIsClosedOrAMenuIsOpen() async throws {
        let (web, inbox) = try await loaded()
        try await run(web, "list.scrollTop -= 400; waiting = ['phone'];")
        try await Task.sleep(for: .seconds(4))
        #expect(!inbox.ids.contains("phone"))
        try await run(web, """
            const menu = document.createElement('div'); menu.setAttribute('role', 'menu'); menu.id = 'menu';
            menu.textContent = 'x'; document.body.appendChild(menu); window.__bellcote.setActive(true);
            """)
        try await Task.sleep(for: .seconds(4))
        #expect(!inbox.ids.contains("phone"))
        try await run(web, "document.getElementById('menu').remove();")
        try await wait(inbox, last: "phone")
    }

    @Test func aPhotoBeingDownloadedKeepsItsRow() async throws {
        let (web, inbox) = try await loaded()
        let result = try await run(web, """
            const button = '<button data-testid="media-state-download" style="width:20px;height:20px">d</button>';
            extra.m18 = '<div data-testid="image-thumb" role="button" style="width:90px;height:60px">p</div>' + button;
            list.children[18].querySelector('.slot').innerHTML = '';
            await new Promise((r) => setTimeout(r, 100));
            document.addEventListener('click', (e) => {
              if (e.target.closest('[data-testid="media-state-download"]')) setTimeout(() => {
                extra.m18 = extra.m18.replace(button, '');
                const b = document.querySelector('[data-testid="media-state-download"]');
                if (b) b.remove();
              }, 5000);
            }, true);
            window.__bellcote.setActive(true);
            setTimeout(() => { for (let i = 0; i < 12; i++) add('new' + i); }, 300);
            return await window.__wbMedia.fetchMedia('m18', 'photo', '');
            """) as? String
        // This page has no viewer, so getting as far as waiting for one means the photo was still there.
        #expect(result?.hasPrefix("no-viewer") == true, "got \(result ?? "nil")")
        try await wait(inbox, last: "new11")
    }

    @Test func rowsThePageDropsOnTheWayDownStayInTheList() async throws {
        let (web, inbox) = try await loaded()
        try await run(web, """
            most = 20; list.scrollTop -= 400;
            waiting = Array.from({ length: 30 }, (_, i) => 'u' + i);
            window.__bellcote.setActive(true);
            """)
        try await wait(inbox, last: "u29")
        #expect(inbox.ids.suffix(31) == ["m19"] + (0..<30).map { "u\($0)" })
    }

    @Test func aRowThatNeverFillsDoesNotKeepThePageScrolling() async throws {
        let (web, inbox) = try await loaded()
        try await run(web, "add('notice'); add('after'); window.__bellcote.setActive(true);")
        try await wait(inbox, last: "after")
        try await Task.sleep(for: .seconds(4))
        let before = try await run(web, "return moves;") as? Int
        try await Task.sleep(for: .seconds(7))
        let after = try await run(web, "return moves;") as? Int
        #expect(before != nil && before == after)
    }
}
