import CoreServices
import Foundation

/// Marks files that arrive from WhatsApp with the quarantine flag, as Safari does for downloads.
/// Bellcote isn't sandboxed, so without it an app or installer someone sends you would open without
/// Gatekeeper's check and the "downloaded from the internet" warning. Copies made later (Save,
/// drag to Finder) keep the flag.
enum Quarantine {
    /// No origin or data URL is recorded: WhatsApp's media links carry access tokens.
    static func properties(agentName: String, agentBundleID: String, date: Date) -> [String: Any] {
        [
            kLSQuarantineAgentNameKey as String: agentName,
            kLSQuarantineAgentBundleIdentifierKey as String: agentBundleID,
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String,
            kLSQuarantineTimeStampKey as String: date,
        ]
    }

    static func isQuarantined(_ url: URL) -> Bool {
        ((try? url.resourceValues(forKeys: [.quarantinePropertiesKey]))?.quarantineProperties) != nil
    }

    /// Adds the flag unless the file already has one (WebKit may set it on its own downloads).
    @discardableResult
    static func mark(_ url: URL, date: Date = .now) -> Bool {
        if isQuarantined(url) { return true }
        var values = URLResourceValues()
        values.quarantineProperties = properties(agentName: "Bellcote", agentBundleID: AppIdentity.bundleID, date: date)
        var target = url
        do {
            try target.setResourceValues(values)
            return true
        } catch {
            return false
        }
    }
}
