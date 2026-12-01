import AppKit
#if !NO_SPARKLE
import Sparkle
#endif

/// The only network request besides WhatsApp Web, and opt-in: build.sh sets `SUEnableAutomaticChecks`
/// to false, so Sparkle fetches `SUFeedURL` only on an explicit check or when the user enables
/// automatic checks. Without `SUPublicEDKey` (local builds) the updater is never started.
/// A build with BELLCOTE_NO_SPARKLE has no updater at all: `isCompiledIn` is false and the update UI
/// is left out.
@MainActor final class UpdateController {
    #if NO_SPARKLE
    nonisolated static let isCompiledIn = false

    init(bundle: Bundle = .main) {}

    var isAvailable: Bool { false }
    var canCheckForUpdates: Bool { false }
    var automaticallyChecks: Bool {
        get { false }
        set {}
    }
    func checkForUpdates() {}
    #else
    nonisolated static let isCompiledIn = true

    private let controller: SPUStandardUpdaterController?

    init(bundle: Bundle = .main) {
        if Self.isConfigured(info: bundle.infoDictionary ?? [:]) {
            controller = SPUStandardUpdaterController(startingUpdater: true,
                                                      updaterDelegate: nil,
                                                      userDriverDelegate: nil)
        } else {
            controller = nil
        }
    }

    var isAvailable: Bool { controller != nil }

    var canCheckForUpdates: Bool { controller?.updater.canCheckForUpdates ?? false }

    var automaticallyChecks: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }
    #endif

    nonisolated static func isConfigured(info: [String: Any]) -> Bool {
        let key = (info["SUPublicEDKey"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty, let feed = info["SUFeedURL"] as? String,
              let url = URL(string: feed), url.scheme == "https", url.host != nil else { return false }
        return true
    }
}
