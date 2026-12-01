import Foundation
import Testing
@testable import Bellcote

struct LinkPolicyTests {
    private func url(_ s: String) -> URL { URL(string: s)! }

    @Test func chatLinksOpenOnlyForSafeSchemes() {
        for s in ["https://example.com/a", "http://example.com", "mailto:a@example.com", "tel:+905551112233"] {
            #expect(LinkPolicy.decision(for: url(s), isMainFrame: true, isLinkClick: true) == .openExternally, "\(s)")
        }
        for s in ["file:///Applications/Calculator.app", "x-apple.systempreferences:com.apple.preference",
                  "vnc://192.168.1.2", "ssh://host", "javascript:alert(1)", "https:///nohost"] {
            #expect(LinkPolicy.decision(for: url(s), isMainFrame: true, isLinkClick: true) == .block, "\(s)")
        }
    }

    @Test func linksInsideWhatsAppStayInTheApp() {
        #expect(LinkPolicy.decision(for: url("https://web.whatsapp.com/"), isMainFrame: true, isLinkClick: true) == .allow)
        // Other WhatsApp pages (FAQ, terms) still open in the browser, as before.
        #expect(LinkPolicy.decision(for: url("https://faq.whatsapp.com/1"), isMainFrame: true, isLinkClick: true) == .openExternally)
    }

    @Test func mainFrameCannotLeaveWhatsApp() {
        #expect(LinkPolicy.decision(for: url("https://web.whatsapp.com/"), isMainFrame: true, isLinkClick: false) == .allow)
        #expect(LinkPolicy.decision(for: url("https://mmg.whatsapp.net/v/t62"), isMainFrame: true, isLinkClick: false) == .allow)
        #expect(LinkPolicy.decision(for: url("about:blank"), isMainFrame: true, isLinkClick: false) == .allow)
        #expect(LinkPolicy.decision(for: url("blob:https://web.whatsapp.com/1234"), isMainFrame: true, isLinkClick: false) == .allow)
        for s in ["https://evil.example/login", "https://web.whatsapp.com.evil.example/", "https://notwhatsapp.com/",
                  "http://web.whatsapp.com/", "file:///etc/hosts", "data:text/html,hi"] {
            #expect(LinkPolicy.decision(for: url(s), isMainFrame: true, isLinkClick: false) == .block, "\(s)")
        }
    }

    @Test func subframesAreLeftAlone() {
        #expect(LinkPolicy.decision(for: url("https://www.youtube.com/embed/x"), isMainFrame: false, isLinkClick: false) == .allow)
    }

    @Test func appPageNeedsHTTPSAndExactHost() {
        #expect(LinkPolicy.isAppPage(url("https://WEB.whatsapp.com/")))
        #expect(!LinkPolicy.isAppPage(url("http://web.whatsapp.com/")))
        #expect(!LinkPolicy.isAppPage(url("https://web.whatsapp.com.evil.example/")))
    }
}
