import Foundation
import Testing
@testable import Bellcote

@MainActor
struct SystemNotificationTests {
    @Test func previewShowsTheMessageText() {
        let c = SystemNotificationContent.make(title: "Ayşe", body: "  See you at 8 \n", tag: "123@c.us", showsPreview: true)
        #expect(c.title == "Ayşe")
        #expect(c.body == "See you at 8")
        #expect(c.threadID == "123@c.us")
    }

    @Test func previewsOffHideTheText() {
        let c = SystemNotificationContent.make(title: "Ayşe", body: "secret", tag: "123@c.us", showsPreview: false)
        #expect(c.body != "secret")
        #expect(!c.body.isEmpty)
    }

    @Test func emptyBodyAndTagFallBack() {
        let c = SystemNotificationContent.make(title: "Family", body: "   ", tag: "", showsPreview: true)
        #expect(!c.body.isEmpty)
        #expect(c.threadID == "Family")
    }

    @Test func bannersAreOffByDefaultAndPersist() {
        let d = UserDefaults(suiteName: "SystemNotificationTests-\(UUID().uuidString)")!
        let a = AppState(defaults: d)
        #expect(a.systemNotifications == false)
        #expect(a.notificationPreviews == true)
        a.systemNotifications = true
        a.notificationPreviews = false
        let b = AppState(defaults: d)
        #expect(b.systemNotifications == true)
        #expect(b.notificationPreviews == false)
    }
}

struct NotificationSettingsLinkTests {
    @Test func linkOpensBellcotesOwnPage() {
        #expect(SystemNotifier.settingsURL(bundleID: "io.github.ahmetmemiguven.bellcote").absoluteString
                == "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=io.github.ahmetmemiguven.bellcote")
    }
}
