import Foundation
import Testing
import WebKit
@testable import Bellcote

@MainActor
struct PageLanguageTests {
    @Test func followsTheAppLanguageAndTheDateOrder() {
        #expect(PageLanguage.value(app: "tr", order: .dayMonth) == "tr_TR")
        #expect(PageLanguage.value(app: "en", order: .monthDay) == "en_US")
        #expect(PageLanguage.value(app: "en", order: .dayMonth) == "en_GB")
        #expect(PageLanguage.value(app: nil, order: .monthDay) == "en_US")
    }

    @Test func onlyAnotherLanguageIsAMismatch() {
        #expect(PageLanguage.matches(pageLang: "en", value: "en_GB"))
        #expect(PageLanguage.matches(pageLang: "tr-TR", value: "tr_TR"))
        #expect(PageLanguage.matches(pageLang: "", value: "tr_TR"))
        #expect(!PageLanguage.matches(pageLang: "de", value: "en_US"))
    }

    @Test func loadsAgainOnlyOnceInAWhile() {
        let now = Date.now
        #expect(PageLanguage.mayRetry(last: nil, now: now))
        #expect(!PageLanguage.mayRetry(last: now.addingTimeInterval(-5), now: now))
        #expect(PageLanguage.mayRetry(last: now.addingTimeInterval(-601), now: now))
    }

    @Test func asksForTheLanguageInTheRequest() {
        let url = URL(string: "https://web.whatsapp.com")!
        #expect(PageLanguage.request(for: url, value: "en_GB").value(forHTTPHeaderField: "Accept-Language") == "en-GB,en;q=0.9")
        #expect(PageLanguage.request(for: url, value: "tr_TR").value(forHTTPHeaderField: "Accept-Language") == "tr-TR,tr;q=0.9")
    }

    private func value(in store: WKHTTPCookieStore) async -> [String] {
        await store.allCookies().filter { $0.name == PageLanguage.cookieName }.map(\.value)
    }

    /// The page's own script changes or drops the cookie, as WhatsApp does with the phone's language.
    @Test func thePagePutsTheCookieBack() async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(
            WKUserScript(source: PageLanguage.script(value: "en_GB"), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = WKWebView(frame: .zero, configuration: config)
        let store = config.websiteDataStore.httpCookieStore
        await withCheckedContinuation { done in PageLanguage.apply(to: store, value: "en_GB") { done.resume() } }
        #expect(await value(in: store) == ["en_GB"])

        web.loadHTMLString("<p>page</p>", baseURL: URL(string: "https://web.whatsapp.com")) // fetches nothing
        for _ in 0..<60 where web.isLoading { try await Task.sleep(for: .milliseconds(50)) }
        func run(_ script: String) async throws -> String? {
            try await web.callAsyncJavaScript(script, contentWorld: .page) as? String
        }
        #expect(try await run("return localStorage.getItem('WALangPhonePref');") == "\"en_GB\"")
        for change in ["wa_web_lang_pref=de_DE; Max-Age=1000", "wa_web_lang_pref=; Max-Age=0"] {
            #expect(try await run("""
                document.cookie = '\(change); Path=/; Domain=.web.whatsapp.com; Secure';
                return document.cookie.split('; ').sort().join(' ');
                """) == "wa_lang_pref=en wa_web_lang_pref=en_GB", "after \(change)")
        }
        // Other cookies still work.
        #expect(try await run("document.cookie = 'other=1; Secure'; return document.cookie;")?.contains("other=1") == true)
        #expect(await value(in: store) == ["en_GB"])
    }

    @Test func thePageScriptLeavesOtherPagesAlone() async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: config)
        web.loadHTMLString("<p>page</p>", baseURL: URL(string: "https://example.com"))
        for _ in 0..<60 where web.isLoading { try await Task.sleep(for: .milliseconds(50)) }
        let state = try await web.callAsyncJavaScript(
            PageLanguage.script(value: "en_GB") + "\nreturn document.cookie + localStorage.length;", contentWorld: .page) as? String
        #expect(state == "0")
    }
}
