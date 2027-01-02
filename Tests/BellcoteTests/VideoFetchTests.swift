import Foundation
import Testing
import WebKit
@testable import Bellcote

/// Runs both bridge scripts on a small page with a WhatsApp-like message list and media viewer. Video elements are
/// given an address and a length by hand; `fetch` returns the address as the file. The live page is not involved.
@MainActor
struct VideoFetchTests {
    private static let page = """
    <div id="main"><header><span dir="auto" title="Ann">Ann</span></header>
    <div data-testid="conversation-panel-messages" style="height:300px;overflow-y:auto"></div></div>
    <div id="viewer"></div>
    <script>
    const list = document.querySelector('[data-testid="conversation-panel-messages"]');
    const lengths = { a: '0:10', b: '1:05' }, seconds = { a: 10.4, b: 65.2 };
    function add(id) {
      const row = document.createElement('div');
      row.setAttribute('role', 'row');
      row.innerHTML = '<div data-id="' + id + '"><div data-testid="msg-container" style="height:200px">' +
        '<div data-testid="video-content" style="height:150px"><span>' + lengths[id] + '</span></div>' +
        '<div data-testid="msg-meta"><span>23:37</span></div></div></div>';
      row.querySelector('[data-testid="video-content"]').addEventListener('click', () => window.onOpen(id));
      list.appendChild(row);
      return row;
    }
    function show(id, left) {
      const v = document.createElement('video');
      Object.defineProperty(v, 'currentSrc', { get: () => 'blob:' + id });
      Object.defineProperty(v, 'duration', { get: () => seconds[id] });
      v.style.cssText = 'position:fixed;top:0;width:300px;height:300px;left:' + (left || 0) + 'px';
      document.getElementById('viewer').appendChild(v);
      return v;
    }
    function closeButton() {
      const x = document.createElement('button');
      x.setAttribute('aria-label', 'Close'); x.textContent = 'x';
      x.addEventListener('click', () => { if (!window.stuck) document.getElementById('viewer').innerHTML = ''; });
      document.getElementById('viewer').appendChild(x);
    }
    window.onOpen = (id) => { show(id); closeButton(); };
    window.fetch = async (src) => ({ blob: async () => new Blob([src]) });
    const rowA = add('a'), rowB = add('b');
    </script>
    """

    private final class Inbox: NSObject, WKScriptMessageHandler {
        var ids: [String] = []
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any], dict["type"] as? String == "messages" else { return }
            ids = (dict["items"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        }
    }

    private func loaded() async throws -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let inbox = Inbox()
        config.userContentController.add(inbox, name: "bellcote")
        for script in [Bridge.script, BridgeMedia.script] {
            config.userContentController.addUserScript(
                WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 400), configuration: config)
        web.loadHTMLString(Self.page, baseURL: nil)
        for _ in 0..<200 where !inbox.ids.contains("b") { try await Task.sleep(for: .milliseconds(50)) }
        try #require(inbox.ids.contains("b"))
        return web
    }

    /// The address of the file that came back, or the bridge's error.
    private func fetch(_ web: WKWebView, _ id: String, after setup: String = "") async throws -> String {
        let value = try await web.callAsyncJavaScript("""
            \(setup)
            const r = await window.__wbMedia.fetchMedia(id, 'video', '');
            if (typeof r === 'string') return r;
            return atob(await window.__wbMedia.readHeld(r.token, 0, r.size));
            """, arguments: ["id": id], contentWorld: .page)
        return try #require(value as? String)
    }

    @Test func theClickedVideoIsRead() async throws {
        let web = try await loaded()
        #expect(try await fetch(web, "a") == "blob:a")
        #expect(try await fetch(web, "b") == "blob:b")
    }

    /// While older messages load, WhatsApp drops the newest rows from the page; the list still shows them.
    @Test func aVideoWhoseRowIsOffThePageIsWaitedFor() async throws {
        let web = try await loaded()
        #expect(try await fetch(web, "b", after: "rowB.remove(); setTimeout(() => list.appendChild(rowB), 700);") == "blob:b")
        #expect(try await fetch(web, "unknown") == "no-message")
    }

    /// The video opened before is still beside the screen, or on it until the right one has loaded.
    @Test func anotherVideoInTheViewerIsNotTaken() async throws {
        let web = try await loaded()
        let beside = "window.onOpen = (id) => { show('a', -900); closeButton(); setTimeout(() => show(id), 600); };"
        #expect(try await fetch(web, "b", after: beside) == "blob:b")
        let before = "window.onOpen = (id) => { const old = show('a'); closeButton(); setTimeout(() => { old.remove(); show(id); }, 600); };"
        #expect(try await fetch(web, "b", after: before) == "blob:b")
    }

    @Test func aViewerThatWouldNotCloseIsNotRead() async throws {
        let web = try await loaded()
        let stuck = "window.stuck = true; show('a'); closeButton(); window.onOpen = (id) => setTimeout(() => show(id), 600);"
        // Same length, so only the address tells them apart.
        #expect(try await fetch(web, "b", after: "seconds.a = seconds.b; " + stuck) == "blob:b")
    }

    /// Retrying the video a stuck viewer already shows.
    @Test func aStuckViewerWithTheRightVideoIsRead() async throws {
        let web = try await loaded()
        #expect(try await fetch(web, "b", after: "window.stuck = true; show('b'); closeButton(); window.onOpen = () => {};") == "blob:b")
    }

    @Test func aCaptionIsNotALength() async throws {
        let web = try await loaded()
        let caption = "rowB.querySelector('[data-testid=video-content]').innerHTML = ''; " +
            "rowB.querySelector('[data-testid=msg-meta]').insertAdjacentHTML('beforebegin', '<span>1:30</span>');"
        #expect(try await fetch(web, "b", after: caption) == "blob:b")
    }

    /// 1:05 long, sent at 11:05.
    @Test func aLengthInsideTheTimeStillCounts() async throws {
        let web = try await loaded()
        let setup = "rowB.querySelector('[data-testid=msg-meta]').innerHTML = '<span>11:05</span>'; " +
            "window.onOpen = (id) => { const old = show('a'); closeButton(); setTimeout(() => { old.remove(); show(id); }, 600); };"
        #expect(try await fetch(web, "b", after: setup) == "blob:b")
    }

    /// The row goes while the video is still being downloaded, and comes back later.
    @Test func aRowThatLeavesDuringTheDownloadIsFoundAgain() async throws {
        let web = try await loaded()
        let setup = "const d = document.createElement('button'); d.dataset.testid = 'media-state-download'; " +
            "rowB.querySelector('[data-testid=msg-container]').appendChild(d); " +
            "setTimeout(() => { rowB.remove(); d.remove(); }, 300); setTimeout(() => list.appendChild(rowB), 1200);"
        #expect(try await fetch(web, "b", after: setup) == "blob:b")
    }

    /// Right after a chat switch the new chat must not be scrolled for the old chat's message.
    @Test func anotherChatIsNotScrolled() async throws {
        let web = try await loaded()
        let setup = "rowB.remove(); document.querySelector('header span').title = 'Bob'; " +
            "document.querySelector('header span').textContent = 'Bob'; window.__start = Date.now();"
        #expect(try await fetch(web, "b", after: setup) == "no-message")
        let took = try await web.callAsyncJavaScript("return Date.now() - window.__start;", contentWorld: .page) as? Int
        #expect((took ?? .max) < 3000)
    }
}
