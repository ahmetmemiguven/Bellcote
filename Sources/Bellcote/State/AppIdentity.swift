import Foundation

/// The bundle identifier, read from the running bundle so a build with another `BUNDLE_ID`
/// (build.sh) logs and stores under its own name. Tests run without an app bundle and get the default,
/// which must match CFBundleIdentifier in build.sh and the paths in the cask.
enum AppIdentity {
    static let defaultBundleID = "io.github.ahmetmemiguven.bellcote"
    static let bundleID = resolve(Bundle.main.bundleIdentifier)

    static func resolve(_ id: String?) -> String {
        guard let id, !id.isEmpty else { return defaultBundleID }
        return id
    }
}
