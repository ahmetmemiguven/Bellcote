import Foundation
import Testing
import AppAccess
@testable import Bellcote

@MainActor
struct AppStateTests {
    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: UUID().uuidString)!
    }

    private func chat(_ title: String, pinned: Bool = false, unread: Int = 0) -> ChatSummary {
        ChatSummary(title: title, avatar: "", pinned: pinned, unread: unread)
    }

    @Test func accessStartsOpenAndIsNotPersisted() {
        let d = freshDefaults()
        let s = AppState(defaults: d)
        #expect(s.access == .open)
        s.access = .ended
        #expect(AppState(defaults: d).access == .open)
    }

    @Test func accessPolicyFollowsAccess() {
        let s = AppState(defaults: freshDefaults())
        s.access = .notStarted
        #expect(s.accessPolicy == .for(.notStarted))
    }

    @Test func opensMediaInAppDefaultsToTrue() {
        #expect(AppState(defaults: freshDefaults()).opensMediaInApp == true)
    }

    @Test func keepsOpenedMediaDefaultsToTrueAndPersists() {
        let defaults = freshDefaults()
        #expect(AppState(defaults: defaults).keepsOpenedMedia)
        AppState(defaults: defaults).keepsOpenedMedia = false
        #expect(!AppState(defaults: defaults).keepsOpenedMedia)
    }

    @Test func opensMediaInAppPersists() {
        let defaults = freshDefaults()
        AppState(defaults: defaults).opensMediaInApp = false
        #expect(AppState(defaults: defaults).opensMediaInApp == false)
    }

    @Test func menuBarPreviewDefaultsToFiveSecondsAndPersists() {
        let defaults = freshDefaults()
        let state = AppState(defaults: defaults)
        #expect(state.menuBarPreviewDuration == MessagePreview.defaultDuration)
        state.menuBarPreviewSeconds = 8
        #expect(AppState(defaults: defaults).menuBarPreviewDuration == 8)
        state.menuBarPreview = false
        #expect(AppState(defaults: defaults).menuBarPreviewDuration == nil)
        defaults.set(42, forKey: "menuBarPreviewSeconds")
        #expect(AppState(defaults: defaults).menuBarPreviewSeconds == MessagePreview.defaultDuration)
    }

    @Test func stripPutsPinnedFirstAndCapsAtTwelve() {
        let state = AppState(defaults: freshDefaults())
        let recent = (1...15).map { chat("r\($0)") }
        state.applyChatList(recent + [chat("p1", pinned: true), chat("p2", pinned: true)],
                            current: nil, loggedIn: true)
        let strip = state.stripChats
        #expect(strip.count == 12)
        #expect(strip[0].title == "p1")
        #expect(strip[1].title == "p2")
    }

    @Test func stripAppendsUnreadBeyondCap() {
        let state = AppState(defaults: freshDefaults())
        var recent = (1...15).map { chat("r\($0)") }
        recent[13] = chat("r14", unread: 3)
        state.applyChatList(recent, current: nil, loggedIn: true)
        let strip = state.stripChats
        #expect(strip.count == 13)
        #expect(strip.last?.title == "r14")
    }

    @Test func logoutClearsTheAccountsChats() {
        let state = AppState(defaults: freshDefaults())
        state.applyChatList([chat("a"), chat("b")], current: "a", currentID: "1@c.us", loggedIn: true)
        state.replyTarget = ReplyTarget(messageID: "m", chatKey: "1@c.us", author: "", excerpt: "", isOwn: false)
        state.messagesChat = "a"
        // The bridge's "login" message arrives before the next chat list.
        state.setLoggedIn(false)
        state.setShowsQR(true)
        #expect(state.chats.isEmpty)
        #expect(state.current == nil)
        #expect(state.currentKey == nil)
        #expect(state.messagesChat == nil)
        #expect(state.replyTarget == nil)
    }

    @Test func reloadWithoutQRKeepsTheChats() {
        let state = AppState(defaults: freshDefaults())
        state.applyChatList([chat("a")], current: "a", loggedIn: true)
        // A reload shows the startup screen (not logged in, no QR) before the chats come back.
        state.setLoggedIn(false)
        #expect(state.chats.map(\.title) == ["a"])
        #expect(state.current == "a")
    }

    @Test func logoutDuringSearchDropsTheFrozenList() {
        let state = AppState(defaults: freshDefaults())
        state.applyChatList([chat("a")], current: nil, loggedIn: true)
        state.beginSearch()
        state.applyChatList([chat("a"), chat("b")], current: nil, loggedIn: true)
        state.setLoggedIn(false)
        state.setShowsQR(true)
        state.endSearch()
        #expect(state.chats.isEmpty)
    }

    @Test func draftsAreClearedOnLogoutAndCapped() {
        let state = AppState(defaults: freshDefaults())
        state.applyChatList([chat("a")], current: "a", loggedIn: true)
        state.setDraft("x", for: "a")
        state.applyChatList([], current: nil, loggedIn: false)
        #expect(state.drafts.isEmpty)

        for i in 0..<(AppState.maxDrafts + 10) { state.setDraft("t", for: "c\(i)") }
        state.setDraft("keep", for: "open")
        #expect(state.drafts.count <= AppState.maxDrafts)
        #expect(state.draft(for: "open") == "keep")
    }

    @Test func draftsFollowChatIDNotTitle() {
        let state = AppState(defaults: freshDefaults())
        let a1 = ChatSummary(title: "Ali", avatar: "", pinned: false, unread: 0, jid: "1@c.us")
        let a2 = ChatSummary(title: "Ali", avatar: "", pinned: false, unread: 0, jid: "2@c.us")
        state.applyChatList([a1, a2], current: "Ali", currentID: "1@c.us", loggedIn: true)
        state.setDraft("birinciye", for: state.currentKey)
        state.applyChatList([a1, a2], current: "Ali", currentID: "2@c.us", loggedIn: true)
        #expect(state.draft(for: state.currentKey) == "")
        state.applyChatList([a1, a2], current: "Veli", currentID: nil, loggedIn: true)
        #expect(state.currentKey == "Veli")
    }

    @Test func draftMovesWhenKeyTurnsFromTitleToID() {
        let state = AppState(defaults: freshDefaults())
        state.applyChatList([], current: "Eski", currentID: nil, loggedIn: true)
        state.setDraft("yazıyorum", for: state.currentKey)
        let row = ChatSummary(title: "Eski", avatar: "", pinned: false, unread: 1, jid: "7@c.us")
        state.applyChatList([row], current: "Eski", currentID: "7@c.us", loggedIn: true)
        #expect(state.draft(for: state.currentKey) == "yazıyorum")
    }

    @Test func keyStaysWhenIDBrieflyMissing() {
        let state = AppState(defaults: freshDefaults())
        let row = ChatSummary(title: "Ali", avatar: "", pinned: false, unread: 0, jid: "1@c.us")
        state.applyChatList([row], current: "Ali", currentID: "1@c.us", loggedIn: true)
        state.setDraft("taslak", for: state.currentKey)
        state.applyChatList([], current: "Ali", currentID: nil, loggedIn: true)
        #expect(state.draft(for: state.currentKey) == "taslak")
        state.applyChatList([], current: "Veli", currentID: nil, loggedIn: true)
        #expect(state.currentKey == "Veli")
    }

    @Test func sameTitleChatsNeverShareDraftViaStickyKey() {
        let state = AppState(defaults: freshDefaults())
        let a1 = ChatSummary(title: "Ali", avatar: "", pinned: false, unread: 0, jid: "1@c.us")
        let a2 = ChatSummary(title: "Ali", avatar: "", pinned: false, unread: 0, jid: "2@c.us")
        state.applyChatList([a1, a2], current: "Ali", currentID: "1@c.us", loggedIn: true)
        state.setDraft("A1 taslağı", for: state.currentKey)
        state.applyChatList([a1, a2], current: "Ali", currentID: nil, loggedIn: true) // switched to A2, no ID
        #expect(state.draft(for: state.currentKey) == "")
    }

    @Test func startupWithoutLoginKeepsDrafts() {
        let state = AppState(defaults: freshDefaults())
        state.setDraft("x", for: "a")
        state.setLoggedIn(false)
        #expect(state.draft(for: "a") == "x")
    }

    @Test func preferencesPersist() {
        let defaults = freshDefaults()
        let state = AppState(defaults: defaults)
        state.animationCharacter = .a
        state.notificationMode = .avatar
        let reloaded = AppState(defaults: defaults)
        #expect(reloaded.animationCharacter == .a)
        #expect(reloaded.notificationMode == .avatar)

        let fresh = AppState(defaults: freshDefaults())
        #expect(fresh.animationCharacter == .b)
        #expect(fresh.notificationMode == .avatar)
    }

    @Test func oldDensityOptionBecomesAPercent() {
        let defaults = freshDefaults()
        defaults.set("frosted", forKey: "glassDensity")
        #expect(AppState(defaults: defaults).glassDensity.percent == 100)
        defaults.set("clear", forKey: "glassDensity")
        #expect(AppState(defaults: defaults).glassDensity.percent == 0)
    }

    @Test func chatAndGlassPreferencesPersist() {
        let defaults = freshDefaults()
        let state = AppState(defaults: defaults)
        state.glassDensity = GlassDensity(percent: 73)
        state.stripOrder = .unreadFirst
        state.unreadBadgeStyle = .dot
        state.outgoingBubbleTint = .neutral
        let reloaded = AppState(defaults: defaults)
        #expect(reloaded.glassDensity.percent == 73)
        #expect(reloaded.stripOrder == .unreadFirst)
        #expect(reloaded.unreadBadgeStyle == .dot)
        #expect(reloaded.outgoingBubbleTint == .neutral)

        let fresh = AppState(defaults: freshDefaults())
        #expect(fresh.glassDensity == .regular)
        #expect(fresh.stripOrder == .pinnedFirst)
        #expect(fresh.unreadBadgeStyle == .count)
        #expect(fresh.outgoingBubbleTint == .green)
    }

    @Test func unreadFirstMovesUnreadChatsToFrontOfStrip() {
        let state = AppState(defaults: freshDefaults())
        state.applyChatList([chat("p", pinned: true), chat("a"), chat("b", unread: 2)],
                            current: nil, loggedIn: true)
        #expect(state.stripChats.map(\.title) == ["p", "a", "b"])
        state.stripOrder = .unreadFirst
        #expect(state.stripChats.map(\.title) == ["b", "p", "a"])
    }

    @Test func chatListIgnoredWhileSearching() {
        let state = AppState(defaults: freshDefaults())
        state.applyChatList([chat("a"), chat("b")], current: nil, loggedIn: false)
        state.beginSearch()
        state.applyChatList([chat("x")], current: "x", loggedIn: true)
        #expect(state.chats.map(\.title) == ["a", "b"])
        #expect(state.current == "x")
        #expect(state.loggedIn == true)
    }

    @Test func bufferedChatListAppliedOnEndSearch() {
        let state = AppState(defaults: freshDefaults())
        state.applyChatList([chat("a")], current: nil, loggedIn: true)
        state.beginSearch()
        state.applyChatList([chat("x")], current: nil, loggedIn: true)
        #expect(state.chats.map(\.title) == ["a"])
        state.endSearch()
        #expect(state.chats.map(\.title) == ["x"])
        state.applyChatList([chat("y")], current: nil, loggedIn: true)
        state.beginSearch()
        state.endSearch()
        #expect(state.chats.map(\.title) == ["y"])
    }

    @Test func endSearchResetsEverything() {
        let state = AppState(defaults: freshDefaults())
        state.beginSearch()
        state.searchQuery = "ali"
        state.searchResults = [SearchResult(title: "Ali", avatar: "", subtitle: "", kind: .contact)]
        state.searchStatus = .done
        state.searchSelection = 1
        state.endSearch()
        #expect(state.searchActive == false)
        #expect(state.searchQuery == "")
        #expect(state.searchResults == [])
        #expect(state.searchStatus == .idle)
        #expect(state.searchSelection == 0)
    }

    @Test func searchItemsFallBackToRecent() {
        let state = AppState(defaults: freshDefaults())
        let chats = [chat("a"), chat("b", pinned: true)]
        state.applyChatList(chats, current: nil, loggedIn: true)
        state.beginSearch()
        state.searchQuery = "  "
        let expected = chats.map {
            SearchResult(title: $0.title, avatar: $0.avatar, subtitle: "", kind: .chat)
        }
        #expect(state.searchItems == expected)
    }

    @Test func moveSelectionClamps() {
        let state = AppState(defaults: freshDefaults())
        state.applyChatList([chat("a"), chat("b"), chat("c")], current: nil, loggedIn: true)
        state.beginSearch()
        state.moveSelection(by: -1)
        #expect(state.searchSelection == 0)
        state.moveSelection(by: 5)
        #expect(state.searchSelection == 2)
    }

    @Test func unreadCountParsesTitle() {
        #expect(WebController.unreadCount(from: "(3) WhatsApp") == 3)
        #expect(WebController.unreadCount(from: "WhatsApp") == 0)
        #expect(WebController.unreadCount(from: "(x) WhatsApp") == 0)
    }

    // MARK: Drafts (per chat)

    @Test func draftSurvivesSearch() {
        let state = AppState(defaults: freshDefaults())
        state.applyChatList([chat("A"), chat("B")], current: "A", loggedIn: true)
        let coordinator = SearchCoordinator(
            state: state, debounce: .zero,
            search: { _ in SearchResponse(status: "ok", results: []) },
            clear: {})
        state.setDraft("yarım mesaj", for: "A")
        state.beginSearch()
        coordinator.exitSearch()
        #expect(state.draft(for: "A") == "yarım mesaj")
    }

    @Test func draftIsPerChat() {
        let state = AppState(defaults: freshDefaults())
        state.applyChatList([chat("A"), chat("B")], current: "A", loggedIn: true)
        state.setDraft("A'ya", for: "A")
        state.applyChatList([chat("A"), chat("B")], current: "B", loggedIn: true)
        #expect(state.draft(for: state.current) == "")
        state.applyChatList([chat("A"), chat("B")], current: "A", loggedIn: true)
        #expect(state.draft(for: state.current) == "A'ya")
    }

    @Test func nilChatDraftIsEmptyAndIgnored() {
        let state = AppState(defaults: freshDefaults())
        state.setDraft("x", for: nil)
        #expect(state.draft(for: nil) == "")
        #expect(state.drafts.isEmpty)
    }

    // MARK: Preferences and derived values

    @Test func themeAndTintPersistAndTintCanBeCleared() {
        let defaults = freshDefaults()
        let state = AppState(defaults: defaults)
        #expect(state.themeMode == .system && state.glassTint == nil)
        state.themeMode = .dark
        state.glassTint = "#AA0000"
        let reloaded = AppState(defaults: defaults)
        #expect(reloaded.themeMode == .dark)
        #expect(reloaded.glassTint == "#AA0000")
        reloaded.glassTint = nil
        #expect(AppState(defaults: defaults).glassTint == nil)
    }

    @Test func unknownStoredPreferencesFallBackToDefaults() {
        let defaults = freshDefaults()
        defaults.set("compact", forKey: "themeMode")
        defaults.set("native", forKey: "notificationMode")
        defaults.set("z", forKey: "animationCharacter")
        let state = AppState(defaults: defaults)
        #expect(state.themeMode == .system)
        #expect(state.notificationMode == .avatar)
        #expect(state.animationCharacter == .b)
    }

    @Test func chatReadyOnlyWhenMessagesBelongToCurrentChat() {
        let state = AppState(defaults: freshDefaults())
        #expect(!state.chatReady)
        state.applyChatList([chat("A"), chat("B")], current: "A", loggedIn: true)
        #expect(!state.chatReady)
        state.messagesChat = "A"
        #expect(state.chatReady)
        state.applyChatList([chat("A"), chat("B")], current: "B", loggedIn: true)
        #expect(!state.chatReady)
    }

    @Test func unreadCountHandlesMultiDigitAndMalformedTitles() {
        #expect(WebController.unreadCount(from: "(128) WhatsApp") == 128)
        #expect(WebController.unreadCount(from: "") == 0)
        #expect(WebController.unreadCount(from: "(3 WhatsApp") == 0)
        #expect(WebController.unreadCount(from: "WhatsApp (3)") == 0)
    }
    @Test func hapticDefaultsAreOff() {
        let state = AppState(defaults: freshDefaults())
        #expect(state.hapticPattern == .off)
        #expect(state.hapticStrength == .normal)
        #expect(state.hapticOnlyWhenClosed == true)
    }

    @Test func hapticSettingsPersist() {
        let d = freshDefaults()
        let a = AppState(defaults: d)
        a.hapticPattern = .double; a.hapticStrength = .strong; a.hapticOnlyWhenClosed = false
        let b = AppState(defaults: d)
        #expect(b.hapticPattern == .double)
        #expect(b.hapticStrength == .strong)
        #expect(b.hapticOnlyWhenClosed == false)
    }

    @Test func unknownHapticValuesFallBack() {
        let d = freshDefaults()
        d.set("xyz", forKey: "hapticPattern"); d.set("xyz", forKey: "hapticStrength")
        let s = AppState(defaults: d)
        #expect(s.hapticPattern == .off)
        #expect(s.hapticStrength == .normal)
    }
}

struct PageZoomTests {
    @Test func signInScreenFitsThePopoverAndChatsStayUnzoomed() {
        #expect(WebController.pageZoom(loggedIn: true) == 1)
        let zoom = WebController.pageZoom(loggedIn: false)
        #expect(zoom < 1)
        #expect(PopoverHeight.width / zoom >= 580)
        #expect(WebController.pageZoom(loggedIn: false, width: 900) == 1)
    }
}
