import AppAccess
import SwiftUI

// MARK: - Top bar

struct TopBar: View {
    let state: AppState
    let coordinator: SearchCoordinator
    let opener: SearchOpener
    /// Closes the open chat (the ✕ on its capsule, ⌘W).
    var onClose: () -> Void
    var onSelect: (ChatSummary) -> Void
    var onRetry: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassSpace

    private var transition: AnyTransition {
        Motion.transition(reduceMotion: reduceMotion)
    }

    var body: some View {
        GlassEffectContainer(spacing: 4) {
            bar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Motion.morph(reduceMotion: reduceMotion),
                   value: state.searchActive)
        .background(searchShortcut)
        .background(chatShortcuts)
    }

    private var bar: some View {
        HStack(spacing: 0) {
            if state.showsChatStrip {
                ZStack {
                    if state.searchActive {
                        SearchField(state: state, coordinator: coordinator, opener: opener,
                                    glassSpace: glassSpace)
                            .transition(transition)
                    } else if state.chats.isEmpty && state.chatListEmpty && state.current == nil {
                        Text("No chats", comment: "Top bar: WhatsApp Web shows no chats (all archived, or a new account).")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.primary.opacity(0.75))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .transition(transition)
                    } else if state.chats.isEmpty && state.current == nil {
                        ChatsLoadingText(couldNotRead: state.webChangedParts.contains(.chatList), onReload: onRetry)
                            .frame(maxWidth: .infinity)
                            .transition(transition)
                    } else {
                        BubbleStrip(state: state, onClose: onClose, onSelect: onSelect)
                            .frame(maxWidth: .infinity)
                            .transition(transition)
                    }
                }
                .frame(maxWidth: .infinity)
                searchButton
            } else {
                if state.showsQR {
                    Text("Scan the QR code with your phone to sign in")
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                } else {
                    LoadingStatus(loading: state.loading, showsPercent: state.showsLoadingPercent,
                                  onRetry: onRetry)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchButton: some View {
        Button {
            if state.searchActive {
                coordinator.exitSearch()
            } else {
                state.beginSearch()
            }
        } label: {
            Image(systemName: state.searchActive ? "xmark" : "plus")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 22, height: 22)
                .contentTransition(reduceMotion ? ContentTransition.identity : ContentTransition.symbolEffect(.replace))
                .glassCircle(id: GlassID.search, in: glassSpace)
        }
        .buttonStyle(.plain)
        .help(state.searchActive ? String(localized: "Close search (⌘F or Esc)") : String(localized: "Search chats (⌘F)"))
        .accessibilityLabel(state.searchActive ? String(localized: "Close search") : String(localized: "Search chats"))
        .padding(.trailing, 10)
    }

    private var searchShortcut: some View {
        Button {
            guard state.loggedIn else { return }
            if state.searchActive {
                coordinator.exitSearch()
            } else {
                state.beginSearch()
            }
        } label: {
            Text(verbatim: "")
        }
        .keyboardShortcut("f", modifiers: .command)
        .disabled(!state.accessPolicy.allowsChatActions)
        .buttonStyle(.plain)
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private var chatShortcuts: some View {
        ZStack {
            ForEach(1...KeyboardNav.maxDigit, id: \.self) { digit in
                Button { openChat(digit: digit) } label: { Text(verbatim: "") }
                    .keyboardShortcut(KeyEquivalent(Character(String(digit))), modifiers: .command)
            }
        }
        .disabled(!state.accessPolicy.allowsChatActions)
        .buttonStyle(.plain)
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private func openChat(digit: Int) {
        guard state.loggedIn,
              let chat = KeyboardNav.chat(forDigit: digit, in: state.stripChats) else { return }
        if state.searchActive { coordinator.exitSearch() }
        onSelect(chat)
    }
}

struct SearchField: View {
    let state: AppState
    let coordinator: SearchCoordinator
    let opener: SearchOpener
    let glassSpace: Namespace.ID

    @FocusState private var focused: Bool

    /// Only user typing reaches the coordinator; `endSearch()` resetting the query doesn't.
    private var query: Binding<String> {
        Binding(
            get: { state.searchQuery },
            set: { newValue in
                guard newValue != state.searchQuery else { return }
                state.searchQuery = newValue
                state.searchSelection = 0
                coordinator.queryChanged(newValue)
            }
        )
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search chats or contacts", text: query)
                .textFieldStyle(.plain)
                .focused($focused)
                .accessibilityLabel("Search chats or contacts")
                .accessibilityHint("Choose a result with the up and down arrows, open it with Return, close with Esc")
                .onSubmit { opener.openSelected() }
                .onKeyPress(.upArrow) { state.moveSelection(by: -1); return .handled }
                .onKeyPress(.downArrow) { state.moveSelection(by: 1); return .handled }
                .onKeyPress(.escape) { coordinator.exitSearch(); return .handled }
                .onExitCommand { coordinator.exitSearch() }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular.interactive(), in: Capsule())
        .glassEffectID(GlassID.field, in: glassSpace)
        .glassEffectTransition(.matchedGeometry)
        .contrastBorder(Capsule())
        .padding(.horizontal, 10)
        // The field appears together with search, so a focus request at that moment never reaches onChange.
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onChange(of: state.searchFocusRequest) { focused = true }
    }
}

enum GlassID: String, Hashable, Sendable {
    case search, field
}

private extension View {
    /// Instead of `.buttonStyle(.glass)`, so the shape joins the container via `glassEffectID` and
    /// morphs with the search field.
    func glassCircle(id: GlassID, in namespace: Namespace.ID) -> some View {
        padding(5)
            .contentShape(Circle())
            .glassEffect(.regular.interactive(), in: Circle())
            .glassEffectID(id, in: namespace)
            .glassEffectTransition(.matchedGeometry)
            .contrastBorder(Circle())
    }
}

/// Signed in but no chats yet. The list sometimes never arrives until WhatsApp Web is reloaded (⌘R), so after
/// a while the text offers that reload itself.
private struct ChatsLoadingText: View {
    let couldNotRead: Bool
    let onReload: () -> Void
    @State private var slow = false

    static let slowAfter: Duration = .seconds(15)

    var body: some View {
        HStack(spacing: 12) {
            // Don't say "loading" forever when the list never arrives: the page may have changed.
            Text(couldNotRead ? String(localized: "Couldn't read the chat list")
                 : slow ? String(localized: "Taking too long?")
                 : String(localized: "Loading chats…"))
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary.opacity(0.75))
                .lineLimit(1)
            if slow || couldNotRead {
                Button {
                    slow = false
                    onReload()
                } label: {
                    Text("Reload", comment: "Button: reload WhatsApp Web when the chat list doesn't appear.")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .contentShape(Capsule())
                        .glassEffect(.regular.interactive(), in: Capsule())
                }
                .buttonStyle(.plain)
                .help(String(localized: "Reload WhatsApp Web (⌘R)"))
            }
        }
        // Restarts after each reload, since `slow` goes back to false.
        .task(id: slow) {
            guard !slow else { return }
            try? await Task.sleep(for: Self.slowAfter)
            if !Task.isCancelled { slow = true }
        }
    }
}
