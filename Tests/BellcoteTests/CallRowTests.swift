import Foundation
import Testing
import WebKit
@testable import Bellcote

/// Runs the bridge on a small page with a call's row (markup from the live page, 2026-12) and a fake sound output.
@MainActor
struct CallRowTests {
    private static let page = """
    <div id="main"><header><span dir="auto" title="Ann">Ann</span></header>
    <div data-testid="conversation-panel-messages">
    <div role="row"><div data-id="call"><div data-testid="msg-container"><div role="button">
    <div data-testid="call-log-system-message"><div>
    <div data-testid="call-log-icon-chip"><svg><title>wds-ic-call-video-received-filled</title></svg></div>
    <div><div>Missed video call</div><span><span>Click to call back</span></span></div></div>
    <div><div data-testid="msg-meta"><span dir="auto">22:16</span></div></div></div></div></div></div></div>
    <div role="row"><div data-id="photo"><div data-testid="msg-container">
    <div data-testid="msg-meta"><span dir="auto">22:17</span></div></div></div></div>
    </div></div>
    <script>
    window.starts = 0; window.broken = false;
    window.fetch = async () => { if (broken) throw new Error('offline'); return { arrayBuffer: async () => null }; };
    window.AudioContext = function () {
      this.state = 'running';
      this.decodeAudioData = async () => ({ duration: 0.4 });
      this.createBufferSource = () => ({ connect() {}, start() { starts++; } });
      this.createGain = () => ({ gain: {}, connect() {} });
    };
    const sound = (name) => new Audio('https://example.invalid/' + name + '.mp3');
    const sleep = (ms) => new Promise((ok) => setTimeout(ok, ms));
    </script>
    """

    private final class Inbox: NSObject, WKScriptMessageHandler {
        var items: [String: [String: Any]] = [:]
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any], dict["type"] as? String == "messages" else { return }
            items = [:]
            for item in dict["items"] as? [[String: Any]] ?? [] { items[item["id"] as? String ?? ""] = item }
        }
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
        for _ in 0..<200 where inbox.items["photo"] == nil { try await Task.sleep(for: .milliseconds(50)) }
        try #require(inbox.items["photo"] != nil)
        return (web, inbox)
    }

    private func starts(_ web: WKWebView, after script: String) async throws -> Int? {
        try await web.callAsyncJavaScript(script + " await sleep(100); return starts;", contentWorld: .page) as? Int
    }

    @Test func aCallIsANoticeWithItsTitleAndTime() async throws {
        let (_, inbox) = try await loaded()
        #expect(inbox.items["call"]?["text"] as? String == "Missed video call · 22:16")
        #expect(inbox.items["call"]?["kind"] as? String == "system")
        #expect(inbox.items["call"]?["media"] as? Bool == false)
        #expect(inbox.items["photo"]?["kind"] as? String == "msg")
        #expect(inbox.items["photo"]?["media"] as? Bool == true) // other rows without text stay media
    }

    @Test func aSoundThatIsPlayingIsNotStartedAgain() async throws {
        let (web, _) = try await loaded()
        #expect(try await starts(web, after: "window.a = sound('a'); a.play(); a.play(); await sleep(50); a.play();") == 1)
        #expect(try await starts(web, after: "sound('b').play();") == 2)
        #expect(try await starts(web, after: "await sleep(500); a.play();") == 3)
    }

    @Test func aSoundThatFailedToLoadIsTriedAgain() async throws {
        let (web, _) = try await loaded()
        #expect(try await starts(web, after: "broken = true; window.c = sound('c'); c.play();") == 0)
        #expect(try await starts(web, after: "broken = false; c.play();") == 1)
    }
}
