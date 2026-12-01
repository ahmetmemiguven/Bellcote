import Foundation

/// Bridge reply: `{status, results: [{title, avatar, subtitle, kind}]}`.
struct SearchResponse: Equatable {
    var status: String
    var results: [SearchResult]

    static func parse(_ value: Any?) -> SearchResponse {
        guard let dict = value as? [String: Any],
              let status = dict["status"] as? String else {
            return SearchResponse(status: "error", results: [])
        }
        let rows = dict["results"] as? [[String: Any]] ?? []
        let results = rows.compactMap { row -> SearchResult? in
            guard let title = row["title"] as? String, !title.isEmpty else { return nil }
            let kind = (row["kind"] as? String).flatMap(SearchResult.Kind.init(rawValue:)) ?? .chat
            return SearchResult(title: title,
                                avatar: row["avatar"] as? String ?? "",
                                subtitle: row["subtitle"] as? String ?? "",
                                kind: kind)
        }
        return SearchResponse(status: status, results: results)
    }
}

@MainActor final class SearchCoordinator {
    private let state: AppState
    private let debounce: Duration
    private let search: @MainActor (String) async -> SearchResponse
    private let clear: @MainActor () -> Void

    /// Bumped on every query or cancel; only the latest response is applied.
    private var sequence = 0
    private var lastQueryNonBlank = false
    private var pageSearchIssued = false
    private(set) var pending: Task<Void, Never>?

    init(state: AppState, debounce: Duration = .milliseconds(300),
         search: @escaping @MainActor (String) async -> SearchResponse,
         clear: @escaping @MainActor () -> Void) {
        self.state = state
        self.debounce = debounce
        self.search = search
        self.clear = clear
    }

    func queryChanged(_ query: String) {
        sequence += 1
        pending?.cancel()
        pending = nil

        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            state.searchResults = []
            state.searchStatus = .idle
            if lastQueryNonBlank || pageSearchIssued {
                clear()
                pageSearchIssued = false
            }
            lastQueryNonBlank = false
            return
        }

        lastQueryNonBlank = true
        state.searchStatus = .loading
        let mySequence = sequence
        pending = Task { [weak self] in
            if let delay = self?.debounce, delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard let self, !Task.isCancelled, mySequence == self.sequence else { return }
            self.pageSearchIssued = true
            let response = await self.search(query)
            guard mySequence == self.sequence else { return }
            self.apply(response)
        }
    }

    func cancel() {
        sequence += 1
        pending?.cancel()
        pending = nil
        if pageSearchIssued {
            clear()
            pageSearchIssued = false
        }
        lastQueryNonBlank = false
        state.searchResults = []
        state.searchStatus = .idle
    }

    /// Releases the page search first (only then does the bridge resume the chat list feed),
    /// then closes the search state.
    func exitSearch() {
        cancel()
        state.endSearch()
    }

    private func apply(_ response: SearchResponse) {
        if response.status == "ok" {
            state.searchResults = response.results
            state.searchStatus = .done
            state.searchSelection = 0
        } else {
            state.searchResults = []
            state.searchStatus = .failed
        }
    }
}
