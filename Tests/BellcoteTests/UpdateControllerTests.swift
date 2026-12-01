import Foundation
import Testing
@testable import Bellcote

struct UpdateControllerTests {
    private let feed = "https://github.com/ahmetmemiguven/Bellcote/releases/latest/download/appcast.xml"

    @Test func needsKeyAndHTTPSFeed() {
        #expect(UpdateController.isConfigured(info: ["SUFeedURL": feed, "SUPublicEDKey": "abc="]))
        #expect(!UpdateController.isConfigured(info: ["SUFeedURL": feed]))
        #expect(!UpdateController.isConfigured(info: ["SUFeedURL": feed, "SUPublicEDKey": "  "]))
        #expect(!UpdateController.isConfigured(info: ["SUPublicEDKey": "abc="]))
        #expect(!UpdateController.isConfigured(info: ["SUFeedURL": "http://example.com/a.xml", "SUPublicEDKey": "abc="]))
    }

    @Test func identityMatchesBuildScript() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let build = try String(contentsOf: root.appendingPathComponent("build.sh"), encoding: .utf8)
        let cask = try String(contentsOf: root.appendingPathComponent("Casks/bellcote.rb"), encoding: .utf8)
        // build.sh's default (BUNDLE_ID can override it for other builds).
        #expect(build.contains("BUNDLE_ID=\"${BUNDLE_ID:-\(AppIdentity.defaultBundleID)}\""))
        #expect(cask.contains("uninstall quit: \"\(AppIdentity.defaultBundleID)\""))
    }
}
