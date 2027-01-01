import AppKit
import SwiftUI

/// The compose box and the @ list above it. Apart from `NativeChatView` because only this reads the draft:
/// the message list isn't lazy, so a key press that reached it built every drawn bubble again.
/// Others focus the box through `AppState.focusRequest`.
struct ChatComposer: View {
    let state: AppState
    let web: WebController
    let openPendingLink: () -> Void
    let confirmPendingSend: () -> Void
    let chooseFiles: (_ asDocuments: Bool) -> Void
    /// Takes images and files from the pasteboard; false leaves a text paste to the text field.
    let pasteFiles: (_ pasteboard: NSPasteboard, _ isRepeat: Bool) -> Bool

    private var draft: Binding<String> {
        Binding(get: { state.draft(for: state.currentKey) },
                set: { state.setDraft($0, for: state.currentKey) })
    }
    @State private var sending = false
    /// Members matching the "@query" being typed, from WhatsApp's own @ list.
    @State private var mentionNames: [String] = []
    @State private var mentionSelection = 0
    /// The draft at which Esc closed the list; it reopens once the draft changes.
    @State private var mentionDismissedAt: String?
    @FocusState private var composerFocused: Bool

    private var media: MediaStore { web.media }
    private var chatReady: Bool { state.chatReady }

    // No stack: both lay out as rows of the chat view's own VStack.
    @ViewBuilder var body: some View {
        mentionList
        composer
            .task(id: mentionLookupID) { await lookUpMentions() }
            // Another chat's members must not be offered here while this chat's lookup is pending.
            .onChange(of: state.currentKey) { mentionNames = [] }
            .onChange(of: state.focusRequest) { composerFocused = true }
            // The text field comes back only after this update.
            .onChange(of: web.recorder.isActive) { _, active in
                if !active { DispatchQueue.main.async { composerFocused = true } }
            }
            // Returning from search rebuilds the view, so a focus request at that moment never reaches onChange.
            .onAppear { DispatchQueue.main.async { composerFocused = true } }
    }

    private var composer: some View {
        GlassEffectContainer(spacing: 8) {
            if web.recorder.isActive {
                VoiceRecorderBar(recorder: web.recorder, onSend: web.sendRecording)
            } else {
                textComposer
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .padding(.top, 4)
        .reportsContentHeight()
        .background(PasteCatcher(onPaste: pasteFiles).accessibilityHidden(true))
        .disabled(!chatReady)
    }

    /// With nothing typed the send button records a voice message instead, as in WhatsApp.
    private var recordsInstead: Bool {
        !sending && draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var textComposer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button { chooseFiles(false) } label: {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .help("Add photos or videos")
            .accessibilityLabel("Add photos or videos")

            Button { chooseFiles(true) } label: {
                Image(systemName: "paperclip")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .help("Add documents (photos keep their original size)")
            .accessibilityLabel("Add documents")

            TextField("Type a message", text: draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...5)
                .focused($composerFocused)
                .onSubmit(send)
                .onKeyPress(.upArrow) { moveMention(-1) }
                .onKeyPress(.downArrow) { moveMention(1) }
                .onKeyPress(.tab) { pickHighlightedMention() }
                .onKeyPress(.escape) {
                    guard mentionsShown else { return .ignored }
                    mentionDismissedAt = draft.wrappedValue
                    return .handled
                }
                .onKeyPress(.return, phases: .down) { press in
                    // An input method (e.g. Japanese) is composing: this Return ends the word, it sends nothing.
                    if let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.hasMarkedText() {
                        return .ignored
                    }
                    if !press.modifiers.contains(.shift), pickHighlightedMention() == .handled { return .handled }
                    // The composer keeps focus while a card is up, so Return confirms the card here; a typed
                    // draft stays for the next Return.
                    if !press.modifiers.contains(.shift), media.pendingSend != nil {
                        confirmPendingSend()
                        return .handled
                    }
                    if !press.modifiers.contains(.shift), media.pendingLink != nil {
                        openPendingLink()
                        return .handled
                    }
                    if press.modifiers.contains(.shift) {
                        draft.wrappedValue += "\n" // macOS sometimes reports Shift+Return as a plain Return
                        return .handled
                    }
                    send()
                    return .handled
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 18))
                .contrastBorder(RoundedRectangle(cornerRadius: 18))
                .accessibilityLabel(state.current.map { String(localized: "Message to \($0)") }
                                    ?? String(localized: "Type a message"))

            if recordsInstead {
                Button { web.startRecording() } label: {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(media.upload.isSending)
                .help("Record a voice message")
                .accessibilityLabel("Record a voice message")
            } else {
                Button(action: send) {
                    Image(systemName: sending ? "ellipsis" : "arrow.up")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .tint(.green)
                .disabled(!canSend)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Send (⌘↩)")
                .accessibilityLabel(sending ? String(localized: "Sending") : String(localized: "Send"))
            }
        }
    }

    private var canSend: Bool {
        chatReady && !sending && !draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        let text = draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend, let chat = state.current else { return }
        let draftKey = state.currentKey ?? chat
        let reply = state.currentReply
        let mentions = Mentions.isGroup(state.currentKey)
            ? Mentions.present(state.mentionPicks(for: draftKey), in: text) : []
        sending = true
        web.send(text, to: chat, replyTo: reply?.messageID, mentions: mentions) { result in
            sending = false
            switch result {
            case .ok:
                if state.replyTarget == reply { state.replyTarget = nil }
                if state.draft(for: draftKey).trimmingCharacters(in: .whitespacesAndNewlines) == text {
                    state.setDraft("", for: draftKey)
                }
            case .mentionNotFound:
                NSSound.beep()
                media.upload = .failed(String(localized: "Couldn't send: a tagged person wasn't found in this group · check the names"))
            case .failed:
                NSSound.beep()
                media.upload = .failed(reply != nil
                    ? String(localized: "Couldn't send this reply · cancel the reply to send it as a normal message")
                    : String(localized: "Couldn't send the message"))
            }
            composerFocused = true
        }
    }
}

// MARK: - Mentions

private extension ChatComposer {
    /// The "@query" at the end of the draft, in a group chat, unless Esc closed it.
    var mentionQuery: String? {
        let text = draft.wrappedValue
        guard chatReady, !sending, Mentions.isGroup(state.currentKey), text != mentionDismissedAt else { return nil }
        return Mentions.activeQuery(in: text)?.query
    }

    /// The last lookup's names, narrowed to the current query at once, so a keystroke never leaves
    /// a stale name to pick while the next lookup runs.
    var shownMentionNames: [String] {
        guard let query = mentionQuery else { return [] }
        return mentionNames.filter { Mentions.matches($0, query: query) }
    }

    var mentionsShown: Bool { !shownMentionNames.isEmpty }

    @ViewBuilder var mentionList: some View {
        if mentionsShown {
            MentionList(names: shownMentionNames, selection: min(mentionSelection, shownMentionNames.count - 1),
                        onPick: pickMention)
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .reportsContentHeight()
                .transition(.opacity)
        }
    }

    /// Changes whenever the members to look up change. The lookup task hangs on the compose box:
    /// on a Group that is empty while no list shows, it never ran.
    var mentionLookupID: String? {
        mentionQuery.map { "\(state.currentKey ?? "")|\($0)" }
    }

    /// Debounced: each lookup types into WhatsApp's hidden compose box and reads its @ list.
    func lookUpMentions() async {
        guard let query = mentionQuery, let chat = state.current else {
            mentionNames = []
            return
        }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        guard let names = await web.mentionCandidates(query, in: chat), !Task.isCancelled else { return }
        mentionNames = names
        mentionSelection = 0
    }

    func moveMention(_ step: Int) -> KeyPress.Result {
        guard mentionsShown else { return .ignored }
        let count = shownMentionNames.count
        mentionSelection = (min(mentionSelection, count - 1) + step + count) % count
        return .handled
    }

    func pickHighlightedMention() -> KeyPress.Result {
        let names = shownMentionNames
        guard !names.isEmpty else { return .ignored }
        pickMention(names[min(mentionSelection, names.count - 1)])
        return .handled
    }

    func pickMention(_ name: String) {
        let key = state.currentKey
        state.addMentionPick(name, for: key)
        draft.wrappedValue = Mentions.complete(draft.wrappedValue, with: name)
        mentionNames = []
        composerFocused = true
    }
}
