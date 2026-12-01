import Foundation
import Testing
@testable import Bellcote

@MainActor
private final class FakeOpen {
    var chatCalls: [String] = []
    var resultCalls: [String] = []
    var saved: [String] = []
    var focusCount = 0
    var beepCount = 0
    var clearCount = 0
    var completion: ((Bool) -> Void)?
}

@MainActor
struct SearchOpenerTests {
    private func make() -> (AppState, FakeOpen, SearchOpener) {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        state.applyChatList([ChatSummary(title: "Ayşe", avatar: "", pinned: false, unread: 0),
                             ChatSummary(title: "Mehmet", avatar: "", pinned: false, unread: 0)],
                            current: "Ayşe", loggedIn: true)
        let fake = FakeOpen()
        let coordinator = SearchCoordinator(
            state: state, debounce: .zero,
            search: { _ in SearchResponse(status: "ok", results: []) },
            clear: { fake.clearCount += 1 })
        let opener = SearchOpener(
            state: state, coordinator: coordinator,
            openChat: { title, done in fake.chatCalls.append(title); fake.completion = done },
            openSearchResult: { title, done in fake.resultCalls.append(title); fake.completion = done },
            saveLastChat: { fake.saved.append($0) },
            focusComposer: { fake.focusCount += 1 },
            beep: { fake.beepCount += 1 })
        return (state, fake, opener)
    }

    @Test func blankQueryOpensRecentChatViaOpenChat() {
        let (state, fake, opener) = make()
        state.beginSearch()
        state.moveSelection(by: 1)
        opener.openSelected()
        #expect(fake.chatCalls == ["Mehmet"])
        #expect(fake.resultCalls.isEmpty)
    }

    @Test func nonBlankQueryOpensViaOpenSearchResult() {
        let (state, fake, opener) = make()
        state.beginSearch()
        state.searchQuery = "zey"
        state.searchResults = [SearchResult(title: "Zeynep", avatar: "", subtitle: "", kind: .contact)]
        opener.openSelected()
        #expect(fake.resultCalls == ["Zeynep"])
        #expect(fake.chatCalls.isEmpty)
    }

    @Test func successExitsSearchSavesAndFocuses() {
        let (state, fake, opener) = make()
        state.beginSearch()
        state.searchQuery = "zey"
        let item = SearchResult(title: "Zeynep", avatar: "", subtitle: "", kind: .contact)
        opener.open(item)
        fake.completion?(true)
        #expect(state.searchActive == false)
        #expect(state.searchQuery == "")
        #expect(fake.saved == ["Zeynep"])
        #expect(fake.focusCount == 1)
        #expect(fake.beepCount == 0)
        #expect(opener.opening == false)
    }

    @Test func failureBeepsAndKeepsSearch() {
        let (state, fake, opener) = make()
        state.beginSearch()
        state.searchQuery = "zey"
        opener.open(SearchResult(title: "Zeynep", avatar: "", subtitle: "", kind: .contact))
        fake.completion?(false)
        #expect(fake.beepCount == 1)
        #expect(state.searchActive == true)
        #expect(fake.saved.isEmpty)
        #expect(opener.opening == false)
    }

    @Test func secondOpenWhileOpeningIsIgnored() {
        let (state, fake, opener) = make()
        state.beginSearch()
        opener.openSelected()
        opener.openSelected()
        #expect(fake.chatCalls.count == 1)
    }

    @Test func outOfRangeSelectionDoesNothing() {
        let (state, fake, opener) = make()
        state.beginSearch()
        state.searchQuery = "yok"
        state.searchResults = []
        opener.openSelected()
        #expect(fake.chatCalls.isEmpty && fake.resultCalls.isEmpty)
    }
}
