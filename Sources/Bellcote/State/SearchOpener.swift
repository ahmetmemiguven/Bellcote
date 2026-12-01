import Foundation

@MainActor final class SearchOpener {
    typealias Open = @MainActor (String, @escaping @MainActor (Bool) -> Void) -> Void

    private let state: AppState
    private let coordinator: SearchCoordinator
    private let openChat: Open
    private let openSearchResult: Open
    private let saveLastChat: @MainActor (String) -> Void
    private let focusComposer: @MainActor () -> Void
    private let beep: @MainActor () -> Void

    private(set) var opening = false

    init(state: AppState, coordinator: SearchCoordinator,
         openChat: @escaping Open, openSearchResult: @escaping Open,
         saveLastChat: @escaping @MainActor (String) -> Void,
         focusComposer: @escaping @MainActor () -> Void,
         beep: @escaping @MainActor () -> Void) {
        self.state = state
        self.coordinator = coordinator
        self.openChat = openChat
        self.openSearchResult = openSearchResult
        self.saveLastChat = saveLastChat
        self.focusComposer = focusComposer
        self.beep = beep
    }

    func openSelected() {
        let items = state.searchItems
        guard items.indices.contains(state.searchSelection) else { return }
        open(items[state.searchSelection])
    }

    func open(_ item: SearchResult) {
        guard !opening else { return }
        opening = true
        let blank = state.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let route = blank ? openChat : openSearchResult
        route(item.title) { [weak self] ok in
            guard let self else { return }
            self.opening = false
            guard ok else { self.beep(); return }
            // The popover may have closed meanwhile, which already ended search.
            if self.state.searchActive { self.coordinator.exitSearch() }
            self.saveLastChat(item.title)
            self.focusComposer()
        }
    }
}
