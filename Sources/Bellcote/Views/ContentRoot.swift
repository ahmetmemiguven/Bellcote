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

    private var transition: AnyTransition {
        Motion.transition(reduceMotion: reduceMotion)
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
                .padding(.top, PopoverController.stripHeight)
                .transition(transition)
            } else {
                Group {
                    if state.showsNoChat {
                        VStack(spacing: 0) {
                            WebChangedRow(state: state, web: web)
                            NoChatCard(empty: state.chatListEmpty)
                                .reportsContentHeight()
                        }
                        .padding(.top, PopoverController.stripHeight)
                    } else {
                        NativeChatView(state: state, web: web)
                    }
                }
                .transition(transition)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerShape(.rect(cornerRadius: GlassPopoverLayout.cornerRadius))
        .animation(Motion.morph(reduceMotion: reduceMotion),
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

/// The web-changed banner. Its container stays while the banner comes and goes, so its glass can animate.
struct WebChangedRow: View {
    let state: AppState
    let web: WebController

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GlassEffectContainer {
            if state.webChanged {
                WebChangedBanner(parts: state.webChangedParts, onReload: { web.reload() })
                    .reportsContentHeight()
                    .transition(.opacity)
            }
        }
        .animation(Motion.morph(reduceMotion: reduceMotion), value: state.webChanged)
    }
}

/// Shown when no chat is open after the user closed one, or when WhatsApp Web has no chats to show.
private struct NoChatCard: View {
    let empty: Bool

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: empty ? "tray" : "bubble.left.and.bubble.right")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(.secondary)
            Text(empty ? String(localized: "No chats to show")
                       : String(localized: "No chat open"))
                .font(.headline)
            Text(empty
                 ? String(localized: "Archived chats stay on WhatsApp. Start a chat with + above.")
                 : String(localized: "Pick a chat above, or search with +."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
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
