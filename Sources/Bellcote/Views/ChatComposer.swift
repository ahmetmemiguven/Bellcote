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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// The mic/send button and the recorder take one glass shape in turn (`actionGlassID`).
    @Namespace private var composerGlass

    private var media: MediaStore { web.media }
    private var chatReady: Bool { state.chatReady }

    // No stack: both lay out as rows of the chat view's own VStack.
    @ViewBuilder var body: some View {
        GlassEffectContainer { mentionList }
            .animation(Motion.morph(reduceMotion: reduceMotion), value: mentionsShown)
        composer
            .task(id: mentionLookupID) { await lookUpMentions() }
            // Another chat's members must not be offered here while this chat's lookup is pending.
            .onChange(of: state.currentKey) { mentionNames = [] }
            .onChange(of: state.focusRequest) { if !composerFocused { focusBox() } }
            .onChange(of: composerFocused) { _, focused in if focused { keepDraft() } }
            // While a picked chat opens the box is off, and a focus request then is lost.
            .onChange(of: state.opening == nil) { _, done in if done { DispatchQueue.main.async { focusBox() } } }
            // The text field comes back only after this update.
            .onChange(of: web.recorder.isActive) { _, active in
                if !active { DispatchQueue.main.async { focusBox() } }
            }
            // Returning from search rebuilds the view, so a focus request at that moment never reaches onChange.
            .onAppear { DispatchQueue.main.async { focusBox() } }
    }

    private func focusBox() {
        composerFocused = true
        keepDraft()
    }

    /// A text field that gets the focus selects its whole text, and the next key would replace the draft: the caret
    /// goes to its end instead. The field gets the focus a moment after it was asked for, so this looks a few times.
    private func keepDraft() {
        for delay in [0, 0.03, 0.08, 0.15] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                let text = draft.wrappedValue
                guard composerFocused, !text.isEmpty,
                      let editor = NSApp.windows.lazy.compactMap({ $0.firstResponder as? NSTextView })
                          .first(where: { $0.string == text }) else { return }
                let length = (text as NSString).length
                if editor.selectedRange() == NSRange(location: 0, length: length) {
                    editor.setSelectedRange(NSRange(location: length, length: 0))
                }
            }
        }
    }

    private var composer: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                if web.recorder.isActive {
                    VoiceRecorderBar(recorder: web.recorder, onSend: web.sendRecording,
                                     glassID: actionGlassID, glassNamespace: composerGlass)
                } else {
                    textComposer
                    actionButton
                }
            }
        }
        .animation(Motion.morph(reduceMotion: reduceMotion), value: web.recorder.isActive)
        .animation(Motion.morph(reduceMotion: reduceMotion), value: recordsInstead)
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .padding(.top, 4)
        .reportsContentHeight()
        .background(PasteCatcher(onPaste: pasteFiles).accessibilityHidden(true))
        .disabled(!chatReady)
    }

    /// With Reduce Motion the shapes only crossfade: no shared ID, so nothing morphs across the bar.
    private var actionGlassID: String? {
        Motion.style(reduceMotion: reduceMotion) == .crossfade ? nil : "composerAction"
    }

    private var glassTransition: GlassEffectTransition {
        Motion.glassTransition(reduceMotion: reduceMotion)
    }

    /// With nothing typed the send button records a voice message instead, as in WhatsApp.
    private var recordsInstead: Bool {
        !sending && draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var textComposer: some View {
        Group {
            Button { chooseFiles(false) } label: {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .help("Add photos or videos")
            .accessibilityLabel("Add photos or videos")
            .glassEffectTransition(glassTransition)

            Button { chooseFiles(true) } label: {
                Image(systemName: "paperclip")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .help("Add documents (photos keep their original size)")
            .accessibilityLabel("Add documents")
            .glassEffectTransition(glassTransition)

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
                .glassEffectTransition(glassTransition)
                .contrastBorder(RoundedRectangle(cornerRadius: 18))
                .accessibilityLabel(state.current.map { String(localized: "Message to \($0)") }
                                    ?? String(localized: "Type a message"))

        }
    }

    /// Mic with nothing typed, send otherwise: one glass circle whose icon crossfades and whose tint turns green.
    /// When recording starts the same glass grows into the recorder (`VoiceRecorderBar` takes its ID).
    private var actionButton: some View {
        let records = recordsInstead
        let icon = records ? "mic.fill" : (sending ? "ellipsis" : "arrow.up")
        return Button { records ? web.startRecording() : send() } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                .foregroundStyle(records ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
                .frame(width: 22, height: 22)
                .padding(6)
                .background {
                    if reduceTransparency {
                        Circle().fill(records ? GlassStyle.solidColor(tint: nil) : Color.green)
                    }
                }
                .glassEffect(reduceTransparency ? .identity
                             : (records ? Glass.regular : Glass.regular.tint(.green)).interactive(), in: Circle())
                .glassEffectID(actionGlassID, in: composerGlass)
                .glassEffectTransition(glassTransition)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(records ? media.upload.isSending : !canSend)
        .keyboardShortcut(records ? nil : KeyboardShortcut(.return, modifiers: .command))
        .help(records ? String(localized: "Record a voice message") : String(localized: "Send (⌘↩)"))
        .accessibilityLabel(records ? String(localized: "Record a voice message")
                            : (sending ? String(localized: "Sending") : String(localized: "Send")))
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
                if state.replyTarget == reply { state.setReply(nil) }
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
