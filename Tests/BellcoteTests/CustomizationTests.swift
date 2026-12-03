import AppKit
import Foundation
import Testing
@testable import Bellcote

struct GlassTintTests {
    @Test func hexRoundTrips() {
        let rgb = TintRGB(hex: "#B3263A")
        #expect(rgb?.hex == "#B3263A")
        #expect(TintRGB(hex: "2a6fdb")?.hex == "#2A6FDB")
    }

    @Test func invalidHexIsRejected() {
        #expect(TintRGB(hex: "") == nil)
        #expect(TintRGB(hex: "#12345") == nil)
        #expect(TintRGB(hex: "#GGGGGG") == nil)
    }

    @Test func hexClampsOutOfRangeComponents() {
        #expect(TintRGB(red: 1.4, green: -0.2, blue: 0.5).hex == "#FF0080")
    }

    @Test func storedValueResolvesPresetOrHex() {
        #expect(GlassTint.rgb(for: nil) == nil)
        #expect(GlassTint.rgb(for: "") == nil)
        #expect(GlassTint.rgb(for: "ocean") == TintRGB(hex: "#2A6FDB"))
        #expect(GlassTint.rgb(for: "#102030") == TintRGB(hex: "#102030"))
        #expect(GlassTint.rgb(for: "bilinmeyen") == nil)
        #expect(GlassTint.preset(for: "violet")?.name == "Violet")
        #expect(GlassTint.preset(for: "#102030") == nil)
    }

    @Test func presetIdsAreUniqueAndNotHex() {
        let ids = GlassTint.presets.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ids.allSatisfy { !$0.hasPrefix("#") })
    }
}

struct ThemeAppearanceTests {
    @Test func themeMapsToAppKitAppearance() {
        #expect(ThemeMode.system.appearanceName == nil)
        #expect(ThemeMode.light.appearanceName == .aqua)
        #expect(ThemeMode.dark.appearanceName == .darkAqua)
    }

    @Test func everyOptionHasALabel() {
        #expect(ThemeMode.allCases.allSatisfy { !$0.displayName.isEmpty })
        #expect(NotificationMode.allCases.allSatisfy { !$0.displayName.isEmpty && !$0.detail.isEmpty })
        #expect(AnimationCharacter.allCases.allSatisfy { !$0.displayName.isEmpty && !$0.detail.isEmpty })
        // The provider's page takes its title from the provider.
        #expect(SettingsCategory.allCases.filter { $0 != .provider }.allSatisfy { !$0.title.isEmpty && !$0.symbol.isEmpty })
    }
}

@MainActor
struct CustomizationStateTests {
    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: UUID().uuidString)!
    }

    @Test func themeAndTintPersist() {
        let defaults = freshDefaults()
        let state = AppState(defaults: defaults)
        state.themeMode = .dark
        state.glassTint = "crimson"
        var reloaded = AppState(defaults: defaults)
        #expect(reloaded.themeMode == .dark)
        #expect(reloaded.glassTint == "crimson")

        state.glassTint = nil
        reloaded = AppState(defaults: defaults)
        #expect(reloaded.glassTint == nil)
    }


    @Test func rootGlassIsFoundInHierarchy() {
        let root = NSView()
        let container = NSView()
        let glass = NSGlassEffectView()
        container.addSubview(glass)
        root.addSubview(container)
        #expect(AppearanceSync.rootGlass(in: root) === glass)
        #expect(AppearanceSync.rootGlass(in: NSView()) == nil)
    }
}

struct GlassDensityTests {
    @Test func onlyTheBottomUsesClearGlassAndOnlyTheTopHalfAddsBacking() {
        #expect(GlassDensity.clear.usesClearGlass)
        #expect(!GlassDensity(percent: 5).usesClearGlass)
        #expect(GlassDensity.clear.frostOpacity == 0)
        #expect(GlassDensity.regular.frostOpacity == 0)
        #expect(GlassDensity.frosted.frostOpacity == 0.3)
        #expect(GlassDensity(percent: 75).frostOpacity == 0.15)
        // Light mode always gets a backing so black text never sits straight on a dark wallpaper.
        for percent in stride(from: 0.0, through: 100, by: 10) {
            let density = GlassDensity(percent: percent)
            #expect(density.frostOpacity(light: true) > density.frostOpacity(light: false))
            #expect(density.frostOpacity(light: true) < 1)
            #expect(!density.detail.isEmpty)
        }
    }

    @Test func percentStaysInRange() {
        #expect(GlassDensity(percent: 140).percent == 100)
        #expect(GlassDensity(percent: -3).percent == 0)
        var density = GlassDensity.regular
        density.percent = .nan
        #expect(density.percent == 50)
    }
}

struct ChatsAndBubblesTests {
    private func chat(_ title: String, pinned: Bool = false, unread: Int = 0) -> ChatSummary {
        ChatSummary(title: title, avatar: "", pinned: pinned, unread: unread)
    }

    @Test func pinnedFirstKeepsOrder() {
        let chats = [chat("p", pinned: true), chat("a"), chat("b", unread: 2)]
        #expect(StripOrder.pinnedFirst.apply(to: chats).map(\.title) == ["p", "a", "b"])
    }

    @Test func unreadFirstIsStable() {
        let chats = [chat("p", pinned: true), chat("a", unread: 1), chat("b"), chat("c", unread: 5)]
        #expect(StripOrder.unreadFirst.apply(to: chats).map(\.title) == ["a", "c", "p", "b"])
    }

    @Test func badgeTextFollowsStyle() {
        #expect(UnreadBadgeStyle.count.badgeText(unread: 0) == nil)
        #expect(UnreadBadgeStyle.count.badgeText(unread: 4) == "4")
        #expect(UnreadBadgeStyle.count.badgeText(unread: 150) == "99+")
        #expect(UnreadBadgeStyle.dot.badgeText(unread: 3) == "")
        #expect(UnreadBadgeStyle.dot.badgeText(unread: 0) == nil)
        #expect(UnreadBadgeStyle.hidden.badgeText(unread: 3) == nil)
    }

    @Test func outgoingTintResolves() {
        #expect(OutgoingBubbleTint.green.resolved(glassTint: "ocean") == .systemGreen)
        #expect(OutgoingBubbleTint.glassTint.resolved(glassTint: "ocean") == .custom(TintRGB(hex: "#2A6FDB")!))
        #expect(OutgoingBubbleTint.glassTint.resolved(glassTint: nil) == .accent)
        #expect(OutgoingBubbleTint.neutral.resolved(glassTint: "ocean") == .untinted)
    }

    @Test func everyOptionHasALabel() {
        #expect(StripOrder.allCases.allSatisfy { !$0.displayName.isEmpty && !$0.detail.isEmpty })
        #expect(UnreadBadgeStyle.allCases.allSatisfy { !$0.displayName.isEmpty })
        #expect(OutgoingBubbleTint.allCases.allSatisfy { !$0.displayName.isEmpty })
        #expect(SettingsCategory.allCases.contains(.chatsMedia))
    }
}

struct SupportLinksTests {
    @Test func ownPagesNeedAllThreeHttpsURLs() {
        let full = ["BellcoteWebsiteURL": "https://example.com/app", "BellcotePrivacyURL": "https://example.com/app/privacy",
                    "BellcoteSupportURL": "https://example.com/app/support"]
        #expect(SupportLinks.pages(info: full)?.support.absoluteString == "https://example.com/app/support")
        #expect(SupportLinks.pages(info: nil) == nil)
        #expect(SupportLinks.pages(info: full.filter { $0.key != "BellcoteSupportURL" }) == nil)
        #expect(SupportLinks.pages(info: full.merging(["BellcotePrivacyURL": "http://example.com"]) { $1 }) == nil)
        // Tests run without the keys, so the repository links stay.
        #expect(SupportLinks.repository == SupportLinks.gitHub)
    }

    @Test func ownSupportPageReplacesTheIssueForm() {
        let page = URL(string: "https://example.com/app/support")!
        #expect(SelectorHealth.issueURL(parts: [.composer], appVersion: "1", osVersion: "26", supportPage: page) == page)
    }

    @Test func linksAreHttpsOnKnownHostsWithoutQuery() {
        let links: [(URL, String)] = [(SupportLinks.gitHub, "github.com")]
            + [SupportLinks.donation].compactMap { $0 }.map { ($0, "buymeacoffee.com") }
        for (url, host) in links {
            #expect(url.scheme == "https")
            #expect(url.host == host)
            #expect(url.query == nil)
        }
    }
}
