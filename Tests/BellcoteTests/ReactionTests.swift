import Foundation
import Testing
import WebKit
@testable import Bellcote

/// Runs the bridge on a small page with WhatsApp Web's reaction markup as seen live in 2026-12: the corner
/// button, the React button that exists only under the pointer, and the tray of six emoji.
@MainActor
struct ReactionTests {
    private static let page = """
    <div id="side"></div>
    <div id="main"><header><span dir="auto" title="Ann">Ann</span></header>
    <div data-testid="conversation-panel-messages" style="height:300px;overflow-y:auto">
      <div role="row"><div data-id="m1"><div><div><div data-testid="msg-container"><span data-testid="selectable-text">hi</span><div data-testid="msg-meta">09:38</div></div></div></div></div></div>
      <div role="row"><div data-id="m2"><div><div><div data-testid="msg-container"><span data-testid="selectable-text">yo</span><div data-testid="msg-meta">09:39</div></div></div></div></div></div>
    </div></div>
    <script>
    window.mine = {};
    const quick = ['👍', '❤️', '😂', '😮', '😢', '🙏'];
    window.show = (id, emoji, count) => {
      const el = document.querySelector('[data-id="' + id + '"]');
      const old = el.querySelector('[data-testid="reaction-bubble"]'); if (old) old.remove();
      if (!emoji.length) return;
      const b = document.createElement('button');
      b.setAttribute('data-testid', 'reaction-bubble');
      b.innerHTML = emoji.map((e) => '<div data-testid="reaction-bubble-item"><img alt="' + e + '"></div>').join('') + (count ? '<span>' + count + '</span>' : '');
      el.firstElementChild.appendChild(b);
    };
    for (const el of document.querySelectorAll('[data-id]')) {
      const id = el.getAttribute('data-id');
      el.addEventListener('mouseover', () => {
        if (el.querySelector('[data-testid="reaction-entry-point"]') || window.noButton) return;
        const open = document.createElement('div');
        open.setAttribute('role', 'button'); open.setAttribute('data-testid', 'reaction-entry-point'); open.textContent = 'R';
        el.appendChild(open);
        open.addEventListener('click', () => setTimeout(() => {
          const tray = document.createElement('div');
          tray.setAttribute('role', 'dialog');
          tray.innerHTML = quick.map((e) => '<button aria-pressed="' + (mine[id] === e) + '"><img alt="' + e + '" width="22" height="22"></button>').join('') + '<button aria-label="React to message">+</button>';
          document.body.appendChild(tray);
          tray.querySelectorAll('button[aria-pressed]').forEach((b, i) => b.addEventListener('click', () => {
            if (window.deaf) { tray.remove(); return; }
            mine[id] = mine[id] === quick[i] ? undefined : quick[i];
            show(id, mine[id] ? [mine[id]] : [], 0);
            setTimeout(() => tray.remove(), window.closeDelay || 0);
          }));
        }, window.openDelay || 0));
      });
      el.addEventListener('mouseout', () => { const o = el.querySelector('[data-testid="reaction-entry-point"]'); if (o) o.remove(); });
    }
    show('m2', ['👍', '❤️'], 5);
    </script>
    """

    private final class Inbox: NSObject, WKScriptMessageHandler {
        var items: [String: [String: Any]] = [:]
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any], dict["type"] as? String == "messages" else { return }
            items = [:]
            for item in dict["items"] as? [[String: Any]] ?? [] { items[item["id"] as? String ?? ""] = item }
        }
        func reactions(_ id: String) -> MessageReactions? { MessageReactions.parse(items[id] ?? [:]) }
    }

    private func loaded() async throws -> (WKWebView, Inbox) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let inbox = Inbox()
        config.userContentController.add(inbox, name: "bellcote")
        for source in [Bridge.script, BridgeMedia.script] {
            config.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 400), configuration: config)
        web.loadHTMLString(Self.page, baseURL: nil)
        try await wait { inbox.items["m2"] != nil }
        return (web, inbox)
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        try #require(condition())
    }

    private func react(_ web: WKWebView, _ id: String, _ emoji: String, title: String = "Ann") async throws -> String {
        try await web.callAsyncJavaScript("return await window.__wbMedia.react(title, id, emoji);",
                                          arguments: ["title": title, "id": id, "emoji": emoji],
                                          contentWorld: .page) as? String ?? "nil"
    }

    @Test func reactionsAreReadWithTheirNumber() async throws {
        let (_, inbox) = try await loaded()
        #expect(inbox.reactions("m1") == nil)
        #expect(inbox.reactions("m2") == MessageReactions(emoji: ["👍", "❤️"], count: 5))
        #expect(inbox.items["m2"]?["text"] as? String == "yo")
    }

    @Test func reactingShowsAndTheSameEmojiTakesItBack() async throws {
        let (web, inbox) = try await loaded()
        #expect(try await react(web, "m1", "❤") == "ok") // with or without the emoji variation selector
        try await wait { inbox.reactions("m1") == MessageReactions(emoji: ["❤️"], count: 1) }
        #expect(try await react(web, "m1", "❤️") == "ok")
        try await wait { inbox.items["m1"] != nil && inbox.reactions("m1") == nil }
    }

    /// A slow tray must not take the next message's emoji.
    @Test func aSlowTrayStillReachesItsOwnMessage() async throws {
        let (web, inbox) = try await loaded()
        _ = try await web.callAsyncJavaScript("window.openDelay = 2300;", contentWorld: .page)
        #expect(try await react(web, "m1", "👍") == "ok")
        #expect(try await react(web, "m2", "😂") == "ok")
        try await wait { inbox.reactions("m1")?.emoji == ["👍"] && inbox.reactions("m2")?.emoji == ["😂"] }
    }

    @Test func aTrayThatStaysOpenIsNotAFailure() async throws {
        let (web, inbox) = try await loaded()
        _ = try await web.callAsyncJavaScript("window.closeDelay = 6000;", contentWorld: .page)
        #expect(try await react(web, "m1", "👍") == "ok")
        try await wait { inbox.reactions("m1")?.emoji == ["👍"] }
        #expect(try await react(web, "m2", "😂") == "busy") // the old tray ignores Esc on this page
    }

    /// Esc could close the chat once the tray is gone.
    @Test func aSuccessfulReactionSendsNoEsc() async throws {
        let (web, _) = try await loaded()
        _ = try await web.callAsyncJavaScript(
            "window.esc = 0; window.closeDelay = 300; document.addEventListener('keydown', (e) => { if (e.key === 'Escape') esc++; });",
            contentWorld: .page)
        #expect(try await react(web, "m1", "👍") == "ok")
        #expect(try await web.callAsyncJavaScript("return esc;", contentWorld: .page) as? Int == 0)
    }

    @Test func aTrayThatClosesWithoutReactingIsNotASuccess() async throws {
        let (web, inbox) = try await loaded()
        _ = try await web.callAsyncJavaScript("window.deaf = true;", contentWorld: .page)
        #expect(try await react(web, "m1", "👍") == "unchanged")
        #expect(inbox.reactions("m1") == nil)
    }

    /// WhatsApp fills an old row only while it is in view and empties it as soon as the list scrolls back.
    @Test func aReactionToAnEmptiedRowIsShown() async throws {
        let (web, inbox) = try await loaded()
        _ = try await web.callAsyncJavaScript("""
            const list = document.querySelector('[data-testid="conversation-panel-messages"]');
            const spacer = document.createElement('div'); spacer.style.height = '2000px'; list.appendChild(spacer);
            const el = document.querySelector('[data-id=m1]'), box = el.querySelector('[data-testid=msg-container]'), slot = box.parentElement;
            box.remove();
            el.closest('[role=row]').scrollIntoView = () => slot.appendChild(box);
            Object.defineProperty(list, 'scrollTop', { get: () => 0, set: () => { box.remove(); show('m1', [], 0); } });
            """, contentWorld: .page)
        #expect(try await react(web, "m1", "👍") == "ok")
        try await Task.sleep(for: .milliseconds(600))
        #expect(inbox.reactions("m1")?.emoji == ["👍"])
        #expect(inbox.items["m1"]?["text"] as? String == "hi")
    }

    @Test func aKeycapsDigitIsNotTheNumber() async throws {
        let (web, inbox) = try await loaded()
        _ = try await web.callAsyncJavaScript("show('m1', ['1️⃣'], 3); show('m2', ['5️⃣'], 0);", contentWorld: .page)
        try await wait { inbox.reactions("m1") == MessageReactions(emoji: ["1️⃣"], count: 3)
            && inbox.reactions("m2") == MessageReactions(emoji: ["5️⃣"], count: 1) }
    }

    @Test func anEmptiedRowKeepsItsTextAndGetsNewReactions() async throws {
        let (web, inbox) = try await loaded()
        _ = try await web.callAsyncJavaScript(
            "document.querySelector('[data-id=m2] [data-testid=msg-container]').remove(); show('m2', ['😂'], 9);", contentWorld: .page)
        try await wait { inbox.reactions("m2") == MessageReactions(emoji: ["😂"], count: 9) }
        #expect(inbox.items["m2"]?["text"] as? String == "yo")
        #expect(inbox.items["m2"]?["kind"] as? String == "msg")
        _ = try await web.callAsyncJavaScript("show('m2', [], 0);", contentWorld: .page) // taken back
        try await wait { inbox.items["m2"] != nil && inbox.reactions("m2") == nil }
    }

    @Test func nothingHappensInAnotherChatOrWithoutTheButton() async throws {
        let (web, inbox) = try await loaded()
        #expect(try await react(web, "m1", "👍", title: "Bob") == "wrong-chat")
        #expect(try await react(web, "gone", "👍") != "ok")
        _ = try await web.callAsyncJavaScript("window.noButton = true;", contentWorld: .page)
        #expect(try await react(web, "m1", "👍") == "no-react-button")
        #expect(inbox.reactions("m1") == nil)
    }

    @Test func labelNamesTheNumberOnlyWhenItSaysMore() {
        #expect(MessageReactions(emoji: ["👍"], count: 1).label == "👍")
        #expect(MessageReactions(emoji: ["👍", "❤️"], count: 2).label == "👍❤️")
        #expect(MessageReactions(emoji: ["👍"], count: 3).label == "👍 3")
        #expect(MessageReactions.parse(["reactions": [String]()]) == nil)
    }
}
