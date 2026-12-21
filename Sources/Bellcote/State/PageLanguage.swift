import Foundation
import WebKit

/// Keeps the hidden WhatsApp Web page in a language the bridge can read. The bridge matches some of the
/// page's own words (unread, read, typing, the attach menu…) in English and Turkish only, and parts of the
/// page's text are shown to the user, so the page follows the app's language: Turkish, otherwise English.
///
/// WhatsApp Web keeps its language in several places (read from its scripts and checked signed out, 2026-12):
/// - the `wa_web_lang_pref` cookie, and `wa_lang_pref` on its sign-in page; the browser's language without them;
/// - the `Accept-Language` header, which alone picks the texts of the `/login/` page (its `<html lang>`
///   follows the cookie, so it can say "en" over German text);
/// - `WALangPhonePref` in localStorage. When it differs from the page, WhatsApp writes it into the cookie and
///   reloads, so a page that once ran in another language goes back to it.
/// After sign-in the phone's language is written to the cookie and localStorage, for the next load. So both
/// are set before WhatsApp's scripts run, and a changed cookie is put back at once.
enum PageLanguage {
    static let cookieName = "wa_web_lang_pref"
    static let cookieDomain = ".web.whatsapp.com"
    private static let signInCookieName = "wa_lang_pref"
    private static let signInCookieDomain = ".whatsapp.com"
    private static let lifetime: TimeInterval = 365 * 24 * 3600

    /// The app's language doesn't change while it runs.
    static let current = value()

    /// British English where the day comes first, so dates in the page keep the order the user knows.
    /// (12 or 24 hours follows the phone, not the language.)
    static func value(app: String? = Bundle.main.preferredLocalizations.first,
                      order: DayDivider.Order = DayDivider.localeOrder()) -> String {
        if app?.hasPrefix("tr") == true { return "tr_TR" }
        return order == .monthDay ? "en_US" : "en_GB"
    }

    static func request(for url: URL, value: String = current) -> URLRequest {
        var request = URLRequest(url: url)
        let tag = value.replacingOccurrences(of: "_", with: "-")
        request.setValue("\(tag),\(value.prefix(2));q=0.9", forHTTPHeaderField: "Accept-Language")
        return request
    }

    /// The language the page's texts are really in, from WhatsApp's own module; `<html lang>` without it.
    static let currentLanguageScript = """
        (() => { try { return String(require('IntlCurrentLocale').code); }
                 catch (e) { return document.documentElement.lang; } })()
        """

    /// Whether a page's language is the wanted one; an empty one says nothing.
    static func matches(pageLang: String, value: String = current) -> Bool {
        pageLang.isEmpty || pageLang.lowercased().hasPrefix(value.prefix(2).lowercased())
    }

    /// A page in the wrong language is loaded again at most once in ten minutes, so a page that keeps
    /// changing its language can't keep the user from the QR code or the chats.
    static func mayRetry(last: Date?, now: Date = .now) -> Bool {
        guard let last else { return true }
        return abs(now.timeIntervalSince(last)) > 600
    }

    static func cookies(value: String = current, now: Date = .now) -> [HTTPCookie] {
        // The sign-in page's cookie holds the bare language ("de").
        [(cookieName, value, cookieDomain), (signInCookieName, String(value.prefix(2)), signInCookieDomain)]
            .compactMap { name, value, domain in
                HTTPCookie(properties: [.name: name, .value: value, .domain: domain, .path: "/",
                                        .secure: "TRUE", .expires: now.addingTimeInterval(lifetime)])
            }
    }

    /// Runs at document start, before WhatsApp's own scripts.
    static func script(value: String = current) -> String {
        """
        (function () {
          if (window.__wbLanguage || location.hostname !== 'web.whatsapp.com') return;
          window.__wbLanguage = '\(value)';
          const native = Object.getOwnPropertyDescriptor(Document.prototype, 'cookie');
          const wanted = [['\(cookieName)', '\(value)', '\(cookieDomain)'],
                          ['\(signInCookieName)', '\(value.prefix(2))', '\(signInCookieDomain)']];
          const fix = () => {
            const now = native.get.call(document).split('; ');
            for (const [name, value, domain] of wanted) {
              if (now.includes(name + '=' + value)) continue;
              native.set.call(document, name + '=' + value + '; Path=/; Domain=' + domain
                + '; Secure; Max-Age=\(Int(lifetime))');
            }
          };
          try {
            localStorage.setItem('WALangPhonePref', JSON.stringify('\(value)'));
            if (localStorage.getItem('WALangUserPref')) localStorage.setItem('WALangUserPref', JSON.stringify('\(value)'));
          } catch (e) {}
          try {
            fix();
            Object.defineProperty(document, 'cookie', {
              configurable: true, enumerable: true,
              get: () => native.get.call(document),
              set: (text) => {
                native.set.call(document, text);
                if (/^\\s*wa_(web_)?lang_pref\\s*=/.test(String(text))) fix();
              }
            });
          } catch (e) {}
        })();
        """
    }

    /// Sets the cookies, then calls `completion`; also after 2 s without an answer, so a stuck cookie
    /// store can't keep WhatsApp from loading.
    @MainActor static func apply(to store: WKHTTPCookieStore, value: String = current,
                                 completion: @escaping @MainActor () -> Void) {
        let cookies = cookies(value: value)
        var pending: (@MainActor () -> Void)? = completion
        var left = cookies.count
        let finish: @MainActor () -> Void = {
            let call = pending
            pending = nil
            call?()
        }
        for cookie in cookies {
            store.setCookie(cookie) {
                MainActor.assumeIsolated {
                    left -= 1
                    if left == 0 { finish() }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated(finish) }
    }
}
