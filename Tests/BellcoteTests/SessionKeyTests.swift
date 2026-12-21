import Security
import Testing
@testable import Bellcote

struct SessionKeyTests {
    @Test func explainsOnlyWhenMacOSWouldAsk() {
        #expect(SessionKey.willAsk(errSecAuthFailed))
        #expect(!SessionKey.willAsk(errSecInteractionNotAllowed))
        #expect(!SessionKey.willAsk(errSecSuccess))
        #expect(!SessionKey.willAsk(errSecItemNotFound))
        #expect(!SessionKey.willAsk(errSecNotAvailable))
    }

    @Test func namesTheKeyLikeWebKit() {
        #expect(SessionKey.account.hasPrefix("com.apple.WebKit.WebCrypto.master+"))
        #expect(SessionKey.nameIfAccessWillBeAsked(account: "bellcote-test-no-such-key") == nil)
    }
}
