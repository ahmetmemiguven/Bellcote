import AppKit
import Testing
@testable import Bellcote

struct AvatarCacheTests {
    /// 1×1 PNG.
    private static let pixel =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="

    @Test func decodesDataURLsAndRejectsEverythingElse() {
        #expect(AvatarCache.image(fromDataURL: Self.pixel) != nil)
        #expect(AvatarCache.image(fromDataURL: "") == nil)
        #expect(AvatarCache.image(fromDataURL: "https://example.com/a.png") == nil)
        #expect(AvatarCache.image(fromDataURL: "data:image/png;base64") == nil)
        #expect(AvatarCache.image(fromDataURL: "data:image/png;base64,!!!") == nil)
    }
}
