import Foundation
import Testing
@testable import Bellcote

@MainActor
private final class FakeBridge {
    var queries: [String] = []
    var clearCount = 0
    var response = SearchResponse(status: "ok", results: [])
    var suspendQuery: String?
    var suspended: CheckedContinuation<SearchResponse, Never>?

    func search(_ query: String) async -> SearchResponse {
        queries.append(query)
        if query == suspendQuery {
            return await withCheckedContinuation { suspended = $0 }
        }
        return response
    }
}

@MainActor
struct SearchCoordinatorTests {
    private func result(_ title: String) -> SearchResult {
        SearchResult(title: title, avatar: "", subtitle: "", kind: .chat)
    }

    private func make() -> (AppState, FakeBridge, SearchCoordinator) {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let fake = FakeBridge()
        let coordinator = SearchCoordinator(
            state: state, debounce: .zero,
            search: { await fake.search($0) },
            clear: { fake.clearCount += 1 })
        return (state, fake, coordinator)
    }

    @Test func parseReadsResults() {
        let value: [String: Any] = [
            "status": "ok",
            "results": [["title": "Ayşe", "avatar": "", "subtitle": "Kişi", "kind": "contact"]]
        ]
        let response = SearchResponse.parse(value)
        #expect(response.status == "ok")
        #expect(response.results == [SearchResult(title: "Ayşe", avatar: "", subtitle: "Kişi", kind: .contact)])
    }

    @Test func parseRejectsGarbage() {
        let response = SearchResponse.parse(42)
        #expect(response.status == "error")
        #expect(response.results == [])
    }

    @Test func nonOkBridgeStatusMarksFailed() async {
        for status in ["superseded", "not-visible", "not-settled", "no-search-box", "not-inserted"] {
            let parsed = SearchResponse.parse(["status": status, "results": [] as [Any]])
            #expect(parsed.status == status)
            let (state, fake, coordinator) = make()
            fake.response = parsed
            coordinator.queryChanged("ali")
            await coordinator.pending?.value
            #expect(state.searchStatus == .failed)
            #expect(state.searchResults == [])
        }
    }

    @Test func whitespaceQueryShowsRecentWithoutCall() async {
        let (state, fake, coordinator) = make()
        coordinator.queryChanged("   ")
        await coordinator.pending?.value
        #expect(fake.queries.isEmpty)
        #expect(fake.clearCount == 0)
        #expect(state.searchStatus == .idle)
    }

    @Test func blankingQueryClearsPageSearch() async {
        let (state, fake, coordinator) = make()
        fake.response = SearchResponse(status: "ok", results: [result("Ali")])
        coordinator.queryChanged("ali")
        await coordinator.pending?.value
        #expect(state.searchResults == [result("Ali")])
        coordinator.queryChanged("")
        #expect(fake.queries.count == 1)
        #expect(fake.clearCount == 1)
        #expect(state.searchResults == [])
        #expect(state.searchStatus == .idle)
    }

    @Test func queryPassedVerbatim() async {
        let (_, fake, coordinator) = make()
        coordinator.queryChanged("İş 😀")
        await coordinator.pending?.value
        #expect(fake.queries == ["İş 😀"])
    }

    @Test func staleResponseIsDropped() async {
        let (state, fake, coordinator) = make()
        fake.suspendQuery = "a"
        coordinator.queryChanged("a")
        let first = coordinator.pending
        while fake.suspended == nil { await Task.yield() }

        fake.response = SearchResponse(status: "ok", results: [result("B")])
        coordinator.queryChanged("b")
        await coordinator.pending?.value
        #expect(state.searchResults == [result("B")])

        fake.suspended?.resume(returning: SearchResponse(status: "ok", results: [result("A")]))
        await first?.value
        #expect(state.searchResults == [result("B")])
        #expect(state.searchStatus == .done)
    }

    @Test func cancelDropsInFlightResponse() async {
        let (state, fake, coordinator) = make()
        fake.suspendQuery = "ali"
        coordinator.queryChanged("ali")
        let first = coordinator.pending
        while fake.suspended == nil { await Task.yield() }

        coordinator.cancel()
        #expect(fake.clearCount == 1)
        fake.suspended?.resume(returning: SearchResponse(status: "ok", results: [result("Ali")]))
        await first?.value
        #expect(state.searchResults == [])
        #expect(state.searchStatus == .idle)
    }

    @Test func failureSetsFailed() async {
        let (state, fake, coordinator) = make()
        fake.response = SearchResponse(status: "no-search-box", results: [])
        coordinator.queryChanged("ali")
        await coordinator.pending?.value
        #expect(state.searchStatus == .failed)
        #expect(state.searchResults == [])
    }

    @Test func exitSearchReleasesPageSearchAndEndsSearch() async {
        let (state, fake, coordinator) = make()
        state.beginSearch()
        state.searchQuery = "ali"
        coordinator.queryChanged("ali")
        await coordinator.pending?.value
        coordinator.exitSearch()
        #expect(fake.clearCount == 1)
        #expect(state.searchActive == false)
        #expect(state.searchQuery == "")
        #expect(state.searchStatus == .idle)
    }

    @Test func exitSearchWithoutPageSearchDoesNotClear() {
        let (state, fake, coordinator) = make()
        state.beginSearch()
        coordinator.exitSearch()
        #expect(fake.clearCount == 0)
        #expect(state.searchActive == false)
    }
}
