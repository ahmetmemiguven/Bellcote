import Foundation
import JavaScriptCore
import Testing
import WebKit
@testable import Bellcote

/// `Bridge.noCalls` takes WebRTC away, so a ringing call can't make macOS ask about the local network.
struct NoCallsTests {
    /// WhatsApp's own check (2026-12) before it starts anything for a call.
    private static let whatsAppCheck =
        "window.RTCPeerConnection === void 0 ? 'missing_rtc_peer_connection' : 'can call'"

    @Test func whatsAppFindsNoWebRTCAndTheMicrophoneStays() throws {
        let ctx = try #require(JSContext())
        ctx.evaluateScript("""
            var window = globalThis;
            Object.defineProperty(window, 'RTCPeerConnection',
                                  { value: function () {}, writable: true, configurable: true, enumerable: false });
            var navigator = { mediaDevices: { getUserMedia: function () { return 'mic'; } } };
            """)
        #expect(ctx.evaluateScript(Self.whatsAppCheck)?.toString() == "can call")
        ctx.evaluateScript(Bridge.noCalls)
        ctx.evaluateScript(Bridge.noCalls) // a second run changes nothing
        #expect(ctx.exception == nil, "\(String(describing: ctx.exception))")
        #expect(ctx.evaluateScript(Self.whatsAppCheck)?.toString() == "missing_rtc_peer_connection")
        #expect(ctx.evaluateScript("navigator.mediaDevices.getUserMedia()")?.toString() == "mic")
    }

    /// The same in WebKit itself: the bridge runs before the page's first script.
    @Test @MainActor func thePageNeverSeesWebRTC() async throws {
        #expect(try await seen(with: []) == "can call") // otherwise this test proves nothing
        #expect(try await seen(with: [Bridge.script]) == "missing_rtc_peer_connection")
    }

    @MainActor private func seen(with scripts: [String]) async throws -> String? {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        for source in scripts {
            config.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let web = WKWebView(frame: .zero, configuration: config)
        web.loadHTMLString("<script>window.seen = \(Self.whatsAppCheck);</script>",
                           baseURL: URL(string: "https://web.whatsapp.com/"))
        for _ in 0..<100 {
            if let seen = try await web.evaluateJavaScript("window.seen || ''") as? String, !seen.isEmpty { return seen }
            try await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }
}
