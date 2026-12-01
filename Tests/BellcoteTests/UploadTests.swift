import Foundation
import JavaScriptCore
import Testing
@testable import Bellcote

struct UploadTests {
    /// A syntax error in the media script silently removes `window.__wbMedia`,
    /// and every send then fails with "no-bridge".
    @Test func mediaScriptIsValidJavaScript() {
        let ctx = JSGlobalContextCreate(nil)
        defer { JSGlobalContextRelease(ctx) }
        let source = JSStringCreateWithUTF8CString(BridgeMedia.script)
        defer { JSStringRelease(source) }
        var exception: JSValueRef?
        #expect(JSCheckScriptSyntax(ctx, source, nil, 0, &exception))
        #expect(exception == nil)
    }

    /// The preview is opened through the Attach menu's file picker first (WhatsApp Web's input.click() call
    /// is caught); a synthetic drop and paste are fallbacks.
    @Test func previewIsOpenedThroughTheFilePickerFirst() throws {
        let script = BridgeMedia.script
        let pick = try #require(script.range(of: "await pickFiles(files, media)"))
        let drop = try #require(script.range(of: "await dropFiles(dt)"))
        #expect(pick.lowerBound < drop.lowerBound)
        #expect(script.contains("input.files = dt.files"))
        #expect(script.contains("proto.click = grab"))
    }

    /// Video bubbles (live, 2026-11) have no data-icon: they are found by video-content, and the frame comes
    /// from background-image. Without this, a video shows as "Media".
    @Test func videoBubblesAreRecognizedWithoutDataIcons() {
        let script = BridgeMedia.script
        #expect(script.contains(#"[data-testid="video-content"]"#))
        #expect(script.contains("img = posterImage(box)"))
    }

    @Test func detailedOutcomesMapByTheirFirstWord() {
        #expect(WebController.uploadMessage(for: "no-preview input:no-attach,drop,paste")
                == WebController.uploadMessage(for: "no-preview"))
        #expect(WebController.uploadMessage(for: "no-preview vanished")
                == WebController.uploadMessage(for: "no-preview"))
        #expect(WebController.uploadMessage(for: "preview-busy") == WebController.uploadMessage(for: "no-preview"))
        #expect(WebController.uploadMessage(for: "not-sent") == "Sending didn't finish")
        #expect(WebController.uploadMessage(for: "") == "Couldn't send the files")
    }

    // MARK: Confirm before sending

    @Test @MainActor func confirmBeforeSendingIsOnByDefaultAndPersists() {
        let name = "UploadTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let state = AppState(defaults: defaults)
        #expect(state.confirmBeforeSending)
        state.confirmBeforeSending = false
        #expect(!AppState(defaults: defaults).confirmBeforeSending)
    }

    @Test func pendingSendGoesStaleWhenTheChatChanges() {
        let plan = DropPlan(media: [URL(fileURLWithPath: "/tmp/a.jpg")])
        let pending = PendingSend(plan: plan, chat: "Ali", chatKey: "1@c.us")
        #expect(!pending.isStale(current: "Ali", currentKey: "1@c.us"))
        #expect(!pending.isStale(current: "Ali", currentKey: nil))
        #expect(pending.isStale(current: "Veli", currentKey: "1@c.us"))
        #expect(pending.isStale(current: "Ali", currentKey: "2@c.us")) // another chat with the same name
        #expect(pending.isStale(current: nil, currentKey: nil))
    }

    @Test @MainActor func resetDropsAPendingSend() {
        let store = MediaStore()
        store.pendingSend = PendingSend(plan: DropPlan(documents: [URL(fileURLWithPath: "/tmp/b.pdf")]),
                                        chat: "Ali", chatKey: nil)
        store.reset()
        #expect(store.pendingSend == nil)
    }

    @Test @MainActor func summaryCountsFilesAndBytes() {
        let plan = DropPlan(media: [URL(fileURLWithPath: "/tmp/a.jpg")],
                            documents: [URL(fileURLWithPath: "/tmp/b.pdf")])
        #expect(SendConfirmCard.summary(for: plan, size: { _ in nil }) == "2 files")
        let one = DropPlan(media: [URL(fileURLWithPath: "/tmp/a.jpg")])
        let text = SendConfirmCard.summary(for: one, size: { _ in 2_000_000 })
        // Without the compiled catalog, the plural key formats as "1 files"; the app shows "1 file".
        #expect(text.hasPrefix("1 file"))
        #expect(text.components(separatedBy: " · ").count == 2)
    }
}
