import Foundation
import Testing
@testable import Bellcote

struct UserAgentTests {
    private func os(_ major: Int, _ minor: Int, _ patch: Int = 0) -> OperatingSystemVersion {
        OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch)
    }

    @Test func safariVersionFollowsMacOS() {
        #expect(WebController.safariVersion(os: os(26, 0)) == "26.0")
        #expect(WebController.safariVersion(os: os(26, 1, 2)) == "26.1")
        #expect(WebController.safariVersion(os: os(27, 3)) == "27.3")
    }

    @Test func applicationNameLooksLikeSafari() {
        let name = WebController.applicationNameForUserAgent(os: os(26, 2))
        #expect(name == "Version/26.2 Safari/605.1.15")
    }
}
