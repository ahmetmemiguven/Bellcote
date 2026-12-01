import Testing
@testable import Bellcote

struct GuideTests {
    @Test func everyTopicHasATitleASymbolAndSteps() {
        for topic in GuideTopic.allCases {
            #expect(!topic.title.isEmpty)
            #expect(!topic.symbol.isEmpty)
            #expect(topic.steps(shortcut: .controlOptionW).count >= 2, "\(topic)")
            #expect(topic.steps(shortcut: .controlOptionW).allSatisfy { !$0.isEmpty })
        }
        let titles = GuideTopic.allCases.map(\.title)
        #expect(Set(titles).count == titles.count)
    }

    @Test func shortcutStepFollowsTheSetting() {
        let on = GuideTopic.keyboard.steps(shortcut: .controlOptionB)
        #expect(on.first?.contains(GlobalShortcut.controlOptionB.displayName) == true)
        let off = GuideTopic.keyboard.steps(shortcut: .off)
        #expect(off.first?.contains(GlobalShortcut.controlOptionB.displayName) == false)
        #expect(off.first != on.first)
        #expect(GuideTopic.keyboard.diagram(shortcut: .controlOptionB).start == .key("⌃⌥B"))
    }

    @Test func stepsFollowTheSettings() {
        let busy = GuideTopic.keyboard.steps(.init(shortcut: .controlOptionW, shortcutUnavailable: true))
        let free = GuideTopic.keyboard.steps(.init(shortcut: .controlOptionW))
        #expect(busy.first != free.first)
        let inApp = GuideTopic.media.steps(.init(opensMediaInApp: true))
        let outside = GuideTopic.media.steps(.init(opensMediaInApp: false))
        #expect(inApp != outside)
        #expect(inApp.count == outside.count)
    }

    @Test func guideSitsApartFromTheSettingsPanes() {
        #expect(SettingsCategory.help.contains(.guide))
        #expect(SettingsCategory.help.contains(.about))
        #expect(!SettingsCategory.settings.contains(.guide))
        #expect(!SettingsCategory.settings.contains(.about))
        #expect(SettingsCategory.settings.count == SettingsCategory.allCases.count - 3) // guide, about and the provider's page
    }
}

struct AppVersionTests {
    @Test func showsTheBuildOnlyWhenItDiffers() {
        #expect(AppVersion.display(info: ["CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "42"]) == "1.2.3 (42)")
        #expect(AppVersion.display(info: ["CFBundleShortVersionString": "1.0", "CFBundleVersion": "1.0"]) == "1.0")
        #expect(AppVersion.display(info: ["CFBundleShortVersionString": "1.0"]) == "1.0")
        #expect(AppVersion.display(info: [:]) == nil)
        #expect(AppVersion.display(info: nil) == nil)
    }
}
