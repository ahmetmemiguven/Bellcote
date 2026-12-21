import Foundation
import Security

/// WebKit's key for the WhatsApp session, in the login keychain. WebKit creates and uses it; Bellcote only
/// checks whether macOS would ask for access to it, to explain that window and have it shown once. It never
/// keeps the key.
/// macOS asks when the app's signature isn't the one that made the key, for example a build from source.
enum SessionKey {
    static var account: String { "com.apple.WebKit.WebCrypto.master+" + AppIdentity.bundleID }

    /// The key's name in the keychain, as macOS shows it, when macOS would ask for access; otherwise nil.
    static func nameIfAccessWillBeAsked(account: String = account) -> String? {
        guard willAsk(readStatus(account: account)) else { return nil }
        var result: CFTypeRef?
        let query = [kSecClass: kSecClassGenericPassword, kSecAttrAccount: account,
                     kSecReturnAttributes: true] as CFDictionary
        SecItemCopyMatching(query, &result)
        return (result as? [CFString: Any])?[kSecAttrLabel] as? String ?? "Bellcote WebCrypto Master Key"
    }

    /// Without interaction a key of another signature gives errSecAuthFailed (measured on macOS 26). A locked
    /// keychain is another matter: macOS then asks to unlock it, which this explanation doesn't fit. No key yet
    /// is fine: WebKit makes one without asking.
    static func willAsk(_ status: OSStatus) -> Bool { status == errSecAuthFailed }

    /// Tries to read the key with macOS's window turned off, and drops the result.
    private static func readStatus(account: String) -> OSStatus {
        // Deprecated, but the only switch that also covers the access window of login keychain items.
        var allowed = DarwinBoolean(true)
        SecKeychainGetUserInteractionAllowed(&allowed)
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(allowed.boolValue) }
        return read(account: account)
    }

    /// Reads the key with macOS's window allowed, and drops the result. Returns once the user has answered.
    static func askForAccess(account: String = account) {
        _ = read(account: account)
    }

    private static func read(account: String) -> OSStatus {
        var result: CFTypeRef?
        return SecItemCopyMatching([kSecClass: kSecClassGenericPassword, kSecAttrAccount: account,
                                    kSecReturnData: true] as CFDictionary, &result)
    }
}
