import Foundation

/// Decides what the hidden web view may load and which links may leave the app.
enum LinkPolicy {
    enum Decision: Equatable {
        /// Load it in the web view.
        case allow
        /// Cancel the load and open the URL in the user's default app (browser, Mail, FaceTime…).
        case openExternally
        /// Cancel the load and do nothing.
        case block
    }

    static let appHost = "web.whatsapp.com"

    /// Schemes a link from a chat may open outside the app. Anything else (`file:`, `x-apple…:`,
    /// other apps' custom schemes) could start a local app or reveal local files, so it is dropped.
    static let externalSchemes: Set<String> = ["http", "https", "mailto", "tel"]

    /// Hosts WhatsApp itself serves the page, its media and its redirects from.
    private static let whatsAppDomains = ["whatsapp.com", "whatsapp.net"]

    static func isAppPage(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.lowercased() == appHost
    }

    static func canOpenExternally(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), externalSchemes.contains(scheme) else { return false }
        if scheme == "http" || scheme == "https" { return !(url.host ?? "").isEmpty }
        return true
    }

    static func isWhatsAppOwned(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return whatsAppDomains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// - Parameters:
    ///   - isMainFrame: the load replaces the top-level page (not an iframe).
    ///   - isLinkClick: the user clicked a link (`WKNavigationType.linkActivated`).
    static func decision(for url: URL, isMainFrame: Bool, isLinkClick: Bool) -> Decision {
        if isLinkClick && !isAppPage(url) {
            return canOpenExternally(url) ? .openExternally : .block
        }
        // WhatsApp's own iframes (and their blank placeholders) keep working.
        guard isMainFrame else { return .allow }
        let scheme = url.scheme?.lowercased() ?? ""
        if isAppPage(url) || isWhatsAppOwned(url) || scheme == "about" || scheme == "blob" {
            return .allow
        }
        // A script or redirect must not swap WhatsApp for another site inside the app,
        // where it would look like Bellcote's own page.
        return .block
    }
}
