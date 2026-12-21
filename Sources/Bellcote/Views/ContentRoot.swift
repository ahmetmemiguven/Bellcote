import SwiftUI

// MARK: - Content root

struct ContentRoot: View {
    let state: AppState
    let web: WebController
    let opener: SearchOpener
    var onContentHeight: (CGFloat) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Both views are on screen during the transition; only the active one's height is reported,
    /// so the total doesn't jump.
    @State private var chatHeight: CGFloat = 0
    @State private var searchHeight: CGFloat = 0

    private var currentChat: ChatSummary? {
        guard let key = state.currentKey else { return nil }
        return state.chats.first { $0.key == key }
    }

    private var transition: AnyTransition {
        Motion.transition(state.animationCharacter, reduceMotion: reduceMotion)
    }

    var body: some View {
        ZStack {
            if state.searchActive {
                SearchResultsList(
                    items: state.searchItems,
                    selection: state.searchSelection,
                    status: state.searchStatus,
                    onOpen: { opener.open($0) }
                )
                .transition(transition)
            } else {
                VStack(spacing: 0) {
                    if state.webChanged {
                        WebChangedBanner(parts: state.webChangedParts, onReload: { web.reload() })
                            .reportsContentHeight()
                    }
                    if let current = state.current {
                        ChatHeader(state: state, title: current, chat: currentChat)
                            .reportsContentHeight()
                    }
                    NativeChatView(state: state, web: web)
                }
                .transition(transition)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Motion.morph(state.animationCharacter, reduceMotion: reduceMotion),
                   value: state.searchActive)
        .onPreferenceChange(ContentHeightKey.self) { height in
            chatHeight = height
            reportHeight()
        }
        .onPreferenceChange(SearchHeightKey.self) { height in
            searchHeight = height
            reportHeight()
        }
        .onChange(of: state.searchActive) { reportHeight() }
    }

    private func reportHeight() {
        onContentHeight(state.searchActive ? searchHeight : chatHeight)
    }
}

/// Measures the ScrollView's content, not its frame; otherwise the height feeds back on itself.
struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value += nextValue()
    }
}

extension View {
    func reportsContentHeight() -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(key: ContentHeightKey.self, value: proxy.size.height)
            }
        )
    }
}

struct SearchHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value += nextValue()
    }
}

extension View {
    func reportsSearchHeight() -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(key: SearchHeightKey.self, value: proxy.size.height)
            }
        )
    }
}
