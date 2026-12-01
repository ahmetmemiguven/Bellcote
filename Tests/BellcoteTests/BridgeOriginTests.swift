import Testing
@testable import Bellcote

struct BridgeOriginTests {
    @Test func acceptsWhatsAppMainFrame() {
        #expect(WebController.isTrustedBridgeSender(isMainFrame: true, scheme: "https", host: "web.whatsapp.com"))
        #expect(WebController.isTrustedBridgeSender(isMainFrame: true, scheme: "HTTPS", host: "Web.WhatsApp.com"))
    }

    @Test func rejectsSubframes() {
        #expect(!WebController.isTrustedBridgeSender(isMainFrame: false, scheme: "https", host: "web.whatsapp.com"))
    }

    @Test func rejectsOtherOriginsAndPlainHTTP() {
        #expect(!WebController.isTrustedBridgeSender(isMainFrame: true, scheme: "http", host: "web.whatsapp.com"))
        #expect(!WebController.isTrustedBridgeSender(isMainFrame: true, scheme: "https", host: "evil.example"))
        #expect(!WebController.isTrustedBridgeSender(isMainFrame: true, scheme: "https", host: "web.whatsapp.com.evil.example"))
        #expect(!WebController.isTrustedBridgeSender(isMainFrame: true, scheme: "https", host: ""))
    }
}
