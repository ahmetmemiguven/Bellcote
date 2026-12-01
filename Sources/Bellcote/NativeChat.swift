import AppKit
import SwiftUI

struct NativeChatView: View {
    let state: AppState
    let web: WebController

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
    @State private var dropTargeted = false
    @State private var older = OlderMessages()
    /// Holds the chat, not a flag: on a chat switch the new chat's first layout (starting at the top)
    /// can arrive before onChange resets it.
    @State private var scrolledChat: String?
    /// The rows on screen. Older rows that arrive while the list is being scrolled wait in `heldRows`
    /// until the gesture ends: inserted mid-bounce, the scroll view ignored any position fix and showed
    /// the oldest rows, then jumped back.
    @State private var shownRows: [ChatMessage] = []
    @State private var heldRows: [ChatMessage]?
    @State private var scrollIdle = true
    @State private var nearTop = false
    /// Set when rows go in above; the next content height change scrolls down by the height they added.
    @State private var keepOffset = false
    @State private var position = ScrollPosition()
    /// The rows drawn: the newest ones, more as the user scrolls up (see `RowWindow`).
    @State private var window = RowWindow()
    /// The user reached the top of the drawn rows while scrolling; more are drawn when the scroll stops.
    @State private var revealPending = false
    @State private var nearBottom = true
    /// The list's visible height (not read by body, so it redraws nothing).
    @State private var listHeight: CGFloat = 0

    private var media: MediaStore { web.media }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var chatReady: Bool { state.chatReady }

    var body: some View {
        VStack(spacing: 0) {
            messageList
                // Clicking a link in a message asks first instead of opening it straight away.
                .environment(\.openURL, OpenURLAction { url in
                    media.pendingLink = url
                    return .handled
                })
            linkConfirmation
            sendConfirmation
            uploadStatus
            replyBar
            mentionList
            composer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle()) // keep clicks from reaching the transparent web view below
        .dropDestination(for: URL.self) { urls, _ in
            handleDrop(urls)
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            // A bubble dragged out of the popover must not trigger our own drop zone.
            if dropTargeted && !media.draggingOut {
                DropOverlay(chat: state.current, enabled: chatReady)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: dropTargeted)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: media.pendingLink)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: currentReply)
        .task(id: mentionLookupID) { await lookUpMentions() }
        // Another chat's members must not be offered here while this chat's lookup is pending.
        .onChange(of: state.currentKey) { mentionNames = [] }
        .onChange(of: state.focusRequest) { composerFocused = true }
        // Returning from search rebuilds the view, so a focus request at that moment never reaches onChange.
        .onAppear { DispatchQueue.main.async { composerFocused = true } }
    }

    // MARK: Messages

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Not lazy: LazyVStack estimates the height of rows it hasn't drawn. With mixed rows (text, media
                // whose thumbnail lands later) each scroll adjustment drew other rows and changed the estimate,
                // the content height flipped between two values every frame and SwiftUI locked up (on fast chat
                // switches and when sending).
                VStack(spacing: 6) {
                    if state.current == nil {
                        placeholder(String(localized: "Choose a chat above"))
                    } else if !chatReady {
                        ProgressView().controlSize(.small).padding(.top, 40)
                    } else if shownRows.isEmpty {
                        placeholder(String(localized: "No messages yet"))
                    }
                    if chatReady && !shownRows.isEmpty {
                        olderHeader
                    }
                    if chatReady {
                        // Sender names are computed once while building the rows. When the list shrinks SwiftUI can redraw
                        // an old row with its old index; indexing state.messages with it went out of bounds and crashed.
                        ForEach(Self.rows(drawnRows, chat: shownRows), id: \.msg.id) { row in
                            let msg = row.msg
                            if let label = row.dayLabel {
                                SystemRow(text: label)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            if msg.system {
                                SystemRow(text: msg.text)
                            } else if let attachment = msg.attachment, attachment.kind.hasOwnLayout {
                                MediaMessageRow(
                                    msg: msg,
                                    attachment: attachment,
                                    showSender: row.showSender,
                                    store: media,
                                    outgoingGlass: state.outgoingBubbleTint.glass(glassTint: state.glassTint),
                                    onAction: { web.perform($0, on: msg) },
                                    saveTitle: SaveFolder.menuTitle(for: state.saveFolder),
                                    opensInApp: state.opensMediaInApp,
                                    loadFile: { [web] in await web.localFile(for: msg.id, attachment: attachment) },
                                    onReply: msg.canReply ? { startReply(to: msg) } : nil,
                                    onCellAction: { index, action in web.perform(action, on: msg.albumCell(index)) }
                                )
                            } else {
                                MessageBubble(msg: msg,
                                              outgoingGlass: state.outgoingBubbleTint.glass(glassTint: state.glassTint),
                                              showSender: row.showSender,
                                              onReply: { startReply(to: msg) })
                            }
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .reportsContentHeight()
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .scrollPosition($position)
            // Older rows went in above: move down by exactly the height they added, so what was on screen stays
            // put. Scrolling to the previous first row instead jumped up a whole batch when rows came in batches.
            .onScrollGeometryChange(for: OffsetAndHeight.self) { geo in
                OffsetAndHeight(offset: geo.contentOffset.y, height: geo.contentSize.height)
            } action: { old, new in
                guard keepOffset, new.height != old.height else { return }
                keepOffset = false
                let offset = max(0, old.offset + new.height - old.height)
                position.scrollTo(y: offset)
                // Now a long window drops its newest rows, far below the screen; nothing on screen moves. Not while
                // the end is close (a short chat that just loaded older rows): those rows are about to be shown.
                if offset + listHeight * 2.5 < new.height { window.trimBelow(shownRows) }
                #if DEBUG
                ScrollBench.offsetFixes.append(CACurrentMediaTime())
                #endif
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { _, height in
                listHeight = height
            }
            .onScrollPhaseChange { _, phase in
                scrollIdle = phase == .idle
                ChatScroll.isScrolling = !scrollIdle
                if phase == .interacting {
                    scrolledChat = state.messagesChat
                    older.gestureBegan(canArm: heldRows == nil)
                    if nearTop { autoLoad() }
                }
                guard phase == .idle else { return }
                if let rows = heldRows {
                    heldRows = nil
                    apply(rows)
                } else if revealPending {
                    revealPending = false
                    reveal()
                } else if nearBottom, window.extendDown(shownRows) {
                    // Stopped at the end of the drawn rows with newer ones left out: draw them (they go below).
                } else if nearBottom {
                    trimAtBottom(proxy)
                } else if !nearTop, !keepOffset, window.trimAbove(shownRows) {
                    // Far from the top after scrolling back down: the oldest drawn rows go. They are above the
                    // screen, so the offset is kept (see the content height change above).
                    keepOffset = true
                }
            }
            .onChange(of: state.popoverOpens) {
                if scrollIdle { trimAtBottom(proxy) }
            }
            .onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y + geo.containerSize.height >= geo.contentSize.height - 60
            } action: { _, bottom in
                nearBottom = bottom
            }
            // Rows left out below come back before the user reaches them. They go in under the screen, so
            // this works mid-scroll. The value carries the content height, so a fast scroll that is still near
            // the end after rows went in brings the next ones (a plain Bool stayed true and stopped there).
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.y + geo.containerSize.height * 2.5 >= geo.contentSize.height ? geo.contentSize.height : -1
            } action: { _, near in
                if near >= 0 { window.extendDown(shownRows) }
            }
            .onScrollGeometryChange(for: Bool.self) { geo in
                OlderMessages.shouldAutoLoad(userScrolled: true,
                                             offsetY: geo.contentOffset.y + geo.contentInsets.top,
                                             contentHeight: geo.contentSize.height,
                                             containerHeight: geo.containerSize.height)
            } action: { _, top in
                nearTop = top
                if top { autoLoad() }
            }
            .onChange(of: state.messages) { show(state.messages) }
            // Only a real new message follows to the bottom, not the newest rows dropping out and coming back.
            .onChange(of: shownRows) { old, new in
                let oldIDs = MessageListChange.messageIDs(old), newIDs = MessageListChange.messageIDs(new)
                // Another chat's rows: its first layout may come after the chat switch's scroll, so land at the bottom.
                if MessageListChange.isReplacement(old: oldIDs, new: newIDs) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                    return
                }
                guard MessageListChange.isAppend(old: oldIDs, new: newIDs) else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: state.messagesChat) {
                scrolledChat = nil
                keepOffset = false
                heldRows = nil
                revealPending = false
                older.show(state.messagesChat)
                proxy.scrollTo("bottom", anchor: .bottom)
            }
            .onDisappear { ChatScroll.isScrolling = false }
            .onAppear {
                ChatScroll.isScrolling = false
                window = RowWindow()
                window.update(old: [], new: state.messages)
                shownRows = state.messages
                #if DEBUG
                ScrollBench.rowCount = drawnRows.count
                #endif
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    @ViewBuilder private var olderHeader: some View {
        // Rows not drawn yet come before a load from WhatsApp.
        switch older.chat == state.messagesChat && !window.hasHidden(shownRows) ? older.phase : .idle {
        case .idle:
            Button(action: loadOlder) {
                Label("Earlier messages", systemImage: "arrow.up.circle")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.vertical, 4)
            .help("Loads older messages from WhatsApp")
        case .loading:
            ProgressView()
                .controlSize(.small)
                .padding(.vertical, 4)
                .accessibilityLabel("Loading earlier messages")
        case .reachedStart(let phoneOnly):
            Button { loadOlder(retry: true) } label: {
                Text(phoneOnly ? String(localized: "Older messages are only on your phone · Try again")
                               : String(localized: "No older messages found · Try again"))
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.vertical, 4)
        case .limit:
            Text("Bellcote shows no further back in this chat · Open WhatsApp for older messages")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.vertical, 4)
        }
    }

    private func loadOlder() {
        if window.hasHidden(shownRows) { reveal() } else { loadOlder(retry: false) }
    }

    private var drawnRows: [ChatMessage] { Array(window.drawn(shownRows)) }

    /// One load per scroll gesture, only after the user scrolled this chat. Rows already loaded but not drawn
    /// come first; they are drawn once the scroll stops, like loaded rows (see `show`).
    private func autoLoad() {
        let chat = state.messagesChat
        guard scrolledChat != nil, scrolledChat == chat else { return }
        if window.hasHidden(shownRows) {
            if scrollIdle { reveal() } else { revealPending = true }
            return
        }
        guard older.beginAuto(for: chat) else { return }
        startLoad(for: chat)
    }

    /// Back at the newest message: draw only the newest rows again. The rows go above the screen and the
    /// list stays at the bottom.
    private func trimAtBottom(_ proxy: ScrollViewProxy) {
        guard nearBottom, heldRows == nil, !window.hasHiddenBelow(shownRows), !keepOffset, window.trim(shownRows) else { return }
        proxy.scrollTo("bottom", anchor: .bottom)
        #if DEBUG
        ScrollBench.rowCount = drawnRows.count
        #endif
    }

    /// Draws more of the rows above. They go in above what is on screen, so the offset is kept (see `apply`).
    private func reveal() {
        guard window.reveal(shownRows) else { return }
        keepOffset = true
        #if DEBUG
        ScrollBench.rowCount = drawnRows.count
        #endif
    }

    private func show(_ rows: [ChatMessage]) {
        if !scrollIdle && MessageListChange.isFrontInsert(old: MessageListChange.messageIDs(shownRows), new: MessageListChange.messageIDs(rows)) {
            heldRows = rows
        } else {
            heldRows = nil
            apply(rows)
        }
    }

    /// Front inserts wait for the scroll to stop (see `show`): a position fix during the bounce at the top was
    /// ignored. The flag is set before the rows change, because the new height is reported before onChange runs.
    private func apply(_ rows: [ChatMessage]) {
        let oldDrawn = MessageListChange.messageIDs(drawnRows)
        let appended = MessageListChange.isAppend(old: MessageListChange.messageIDs(shownRows),
                                                  new: MessageListChange.messageIDs(rows))
        let hiddenBelow = window.hasHiddenBelow(shownRows)
        window.update(old: shownRows, new: rows)
        // A new message scrolls to the bottom (see onChange of shownRows); with the newest rows left out, the
        // bottom of the list wouldn't be the new message, so draw the newest rows again.
        if appended && hiddenBelow { window.showNewest(rows) }
        let newDrawn = MessageListChange.messageIDs(Array(window.drawn(rows)))
        if MessageListChange.isFrontInsert(old: oldDrawn, new: newDrawn) { keepOffset = true }
        shownRows = rows
        #if DEBUG
        ScrollBench.rowCount = drawnRows.count
        ScrollBench.totalRows = rows.count
        #endif
    }

    private func loadOlder(retry: Bool) {
        let chat = state.messagesChat
        guard older.begin(for: chat, retry: retry) else { return }
        startLoad(for: chat)
    }

    private func startLoad(for chat: String?) {
        web.loadOlder { result in
            older.finish(result, for: chat)
        }
    }

    struct OffsetAndHeight: Equatable {
        let offset: CGFloat
        let height: CGFloat
    }

    struct Row {
        let msg: ChatMessage
        let showSender: Bool
        /// A day separator drawn above the message, when its day differs from the message before.
        var dayLabel: String? = nil
    }

    /// A message without a date (a sticker, a photo without a caption) belongs to the day before it.
    /// `chat` is the whole loaded chat, not just the drawn window, so the date order stays the same
    /// while rows enter and leave the window.
    static func rows(_ messages: [ChatMessage], chat: [ChatMessage]? = nil, now: Date = .now,
                     calendar: Calendar = .current, locale: Locale = DayDivider.appLocale) -> [Row] {
        var out: [Row] = []
        out.reserveCapacity(messages.count)
        let order = DayDivider.order(of: (chat ?? messages).lazy.map(\.day).filter { !$0.isEmpty },
                                     now: now, calendar: calendar)
        var previous: ChatMessage?
        // The day of the last dated message above the window, so a day that started above it gets no
        // second separator at the window's top.
        var shownDay: DateComponents?
        if let chat, let first = messages.first?.id, let start = chat.firstIndex(where: { $0.id == first }) {
            shownDay = chat[..<start].reversed().lazy.filter { !$0.system }
                .compactMap { DayDivider.day($0.day, order: order, calendar: calendar) }.first
        }
        for msg in messages {
            let show = !msg.sender.isEmpty &&
                (previous == nil || previous?.sender != msg.sender || previous?.system == true)
            var label: String?
            if !msg.system, let day = DayDivider.day(msg.day, order: order, calendar: calendar), day != shownDay {
                shownDay = day
                label = DayDivider.label(for: day, now: now, calendar: calendar, locale: locale)
            }
            out.append(Row(msg: msg, showSender: show || (label != nil && !msg.sender.isEmpty), dayLabel: label))
            previous = msg
        }
        return out
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.top, 40)
    }

    // MARK: Drag and drop

    @ViewBuilder private var uploadStatus: some View {
        if media.upload != .idle {
            UploadStatusPill(status: media.upload)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .reportsContentHeight()
                .transition(.opacity)
                .task(id: media.upload) {
                    guard case .failed = media.upload else { return }
                    try? await Task.sleep(for: .seconds(4))
                    if case .failed = media.upload { media.upload = .idle }
                }
        }
    }

    private func handleDrop(_ urls: [URL], asDocuments: Bool? = nil) -> Bool {
        // Dropping our own bubble back (or any file from the cache) doesn't send it to the chat.
        let cache = MediaCache.shared.root.standardizedFileURL.path
        guard !media.draggingOut,
              !urls.contains(where: { $0.standardizedFileURL.path.hasPrefix(cache) }) else { return false }
        guard chatReady, let chat = state.current else { return false }
        if case .sending = media.upload { NSSound.beep(); return false }
        let earlier = media.pendingSend.flatMap { $0.isStale(current: chat, currentKey: state.currentKey) ? nil : $0 }
        let plan = DropPlan.make((earlier?.plan.files ?? []) + urls,
                                 asDocuments: asDocuments ?? earlier?.plan.asDocuments ?? false)
        guard !plan.isEmpty else {
            NSSound.beep()
            if let notice = plan.rejectionSummary { media.upload = .failed(notice) }
            return false
        }
        if state.confirmBeforeSending {
            media.upload = .idle
            media.pendingSend = PendingSend(plan: plan, chat: chat, chatKey: state.currentKey)
        } else {
            Task { await web.sendFiles(plan, to: chat) }
        }
        return true
    }

    @ViewBuilder private var linkConfirmation: some View {
        if let url = media.pendingLink {
            LinkConfirmCard(
                url: url,
                // Two default buttons at once would leave Return ambiguous; the send card keeps it.
                isDefault: media.pendingSend == nil,
                onCancel: { media.pendingLink = nil },
                onOpen: { openPendingLink() }
            )
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .reportsContentHeight()
            .transition(.opacity)
            .onChange(of: state.currentKey) { media.pendingLink = nil }
        }
    }

    private func openPendingLink() {
        guard let url = media.pendingLink else { return }
        media.pendingLink = nil
        NSWorkspace.shared.open(url)
    }

    @ViewBuilder private var sendConfirmation: some View {
        if let pending = media.pendingSend {
            SendConfirmCard(
                pending: pending,
                onCancel: { cancelPendingSend() },
                onSend: { confirmPendingSend(pending) }
            )
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .reportsContentHeight()
            .transition(.opacity)
            // If the chat changes while awaiting confirmation, the files must not go to the wrong person.
            .onChange(of: state.current) { dropIfStale() }
            .onChange(of: state.currentKey) { dropIfStale() }
        }
    }

    private func dropIfStale() {
        guard let pending = media.pendingSend,
              pending.isStale(current: state.current, currentKey: state.currentKey) else { return }
        media.pendingSend = nil
    }

    private func cancelPendingSend() {
        media.pendingSend = nil
        composerFocused = true
    }

    private func confirmPendingSend(_ pending: PendingSend) {
        guard media.pendingSend?.id == pending.id else { return }
        media.pendingSend = nil
        guard chatReady, !pending.isStale(current: state.current, currentKey: state.currentKey) else {
            NSSound.beep()
            media.upload = .failed(String(localized: "The chat changed, so the files weren't sent"))
            return
        }
        Task { await web.sendFiles(pending.plan, to: pending.chat) }
    }

    // MARK: Compose box

    private var composer: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                Button { chooseFiles(asDocuments: false) } label: {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .help("Add photos or videos")
                .accessibilityLabel("Add photos or videos")

                Button { chooseFiles(asDocuments: true) } label: {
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
                        if !press.modifiers.contains(.shift), pickHighlightedMention() == .handled { return .handled }
                        // The composer keeps focus while the link card is up, so Return confirms the link here.
                        if !press.modifiers.contains(.shift), media.pendingLink != nil, media.pendingSend == nil {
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
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .padding(.top, 4)
        .reportsContentHeight()
        .disabled(!chatReady)
    }

    private var canSend: Bool {
        chatReady && !sending && !draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        let text = draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend, let chat = state.current else { return }
        let draftKey = state.currentKey ?? chat
        let reply = currentReply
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

extension NativeChatView {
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

    /// Changes whenever the members to look up change. The lookup task hangs on the chat view itself:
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

// MARK: - Reply and attachments

extension NativeChatView {
    var currentReply: ReplyTarget? { state.currentReply }

    func startReply(to msg: ChatMessage) {
        guard chatReady, !msg.system, let chat = state.current else { return }
        state.replyTarget = ReplyTarget.make(msg, chatKey: state.currentKey ?? chat, chatTitle: chat)
        composerFocused = true
    }

    func cancelReply() {
        state.replyTarget = nil
        composerFocused = true
    }

    @ViewBuilder var replyBar: some View {
        if let target = currentReply {
            ReplyBar(target: target, onCancel: cancelReply)
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .reportsContentHeight()
                .transition(.opacity)
        }
    }

    func chooseFiles(asDocuments: Bool) {
        guard chatReady, let chat = state.current, !GlassPopover.holdOpen else { NSSound.beep(); return }
        let key = state.currentKey
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = String(localized: "Add")
        if asDocuments {
            panel.message = String(localized: "Choose files to send to \(chat) as documents (photos keep their original size)")
        } else {
            panel.message = String(localized: "Choose photos or videos to send to \(chat)")
            panel.allowedContentTypes = [.image, .movie]
            panel.directoryURL = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
        }
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        GlassPopover.holdOpen = true
        NSApp.activate()
        panel.begin { result in
            GlassPopover.holdOpen = false
            composerFocused = true
            guard result == .OK, !panel.urls.isEmpty else { return }
            guard state.current == chat, state.currentKey == key else {
                NSSound.beep()
                media.upload = .failed(String(localized: "The chat changed, so the files weren't added"))
                return
            }
            _ = handleDrop(panel.urls, asDocuments: asDocuments)
        }
    }
}

// MARK: - Rows

private struct MessageBubble: View {
    let msg: ChatMessage
    let outgoingGlass: Glass
    let showSender: Bool
    var onReply: () -> Void = {}

    @Environment(\.colorSchemeContrast) private var contrast

    /// A trailing space or newline would push the time onto its own line, overlapping the last line.
    private var body_text: String {
        let invisible = CharacterSet(charactersIn: "\u{200B}\u{200C}\u{200D}\u{200E}\u{200F}\u{2060}\u{FEFF}")
        return msg.text.trimmingCharacters(in: invisible.union(.whitespacesAndNewlines))
    }

    @ViewBuilder private var messageText: some View {
        if msg.media {
            Label(msg.attachment?.label ?? body_text, systemImage: msg.attachment?.symbol ?? "paperclip")
                .font(.body)
                .foregroundStyle(.secondary)
        } else {
            Text(MessageLinks.attributed(body_text))
                .font(.body)
                .textSelection(.enabled)
        }
    }

    private var firstLink: URL? {
        msg.media ? nil : MessageLinks.firstURL(in: body_text)
    }

    private var meta: some View {
        HStack(spacing: 3) {
            Text(msg.time)
            if msg.outgoing { StatusIcon(status: msg.status) }
        }
        .font(.caption2)
        .foregroundStyle(Contrast.secondary(contrast))
        .fixedSize()
    }

    var body: some View {
        HStack {
            if msg.outgoing { Spacer(minLength: 48) }
            VStack(alignment: .leading, spacing: 4) {
                if showSender {
                    Text(msg.sender)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SenderColor.color(for: msg.sender))
                        .lineLimit(1)
                }
                if !msg.quote.isEmpty {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(.green)
                            .frame(width: 3)
                        Text(msg.quote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .lastTextBaseline, spacing: 8) {
                        messageText.fixedSize()
                        meta
                    }
                    VStack(alignment: .trailing, spacing: 2) {
                        messageText
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        meta
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassEffect(msg.outgoing ? outgoingGlass : .regular,
                         in: RoundedRectangle(cornerRadius: 16))
            .contrastBorder(RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AccessibilityText.message(msg))
            .accessibilityActions {
                if let link = firstLink {
                    Button("Open Link") { NSWorkspace.shared.open(link) }
                    Button("Copy Link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(link.absoluteString, forType: .string)
                    }
                }
            }
            .contextMenu {
                Button("Reply", action: onReply)
                if let link = firstLink {
                    Button("Open Link") { NSWorkspace.shared.open(link) }
                    Button("Copy Link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(link.absoluteString, forType: .string)
                    }
                }
                if !msg.media && !body_text.isEmpty {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(body_text, forType: .string)
                    }
                }
            }
            .modifier(SwipeToReply(outgoing: msg.outgoing, onReply: onReply))
            if !msg.outgoing { Spacer(minLength: 48) }
        }
    }
}

struct StatusIcon: View {
    let status: String

    var body: some View {
        switch status {
        case "read":
            DoubleCheck().foregroundStyle(.blue)
        case "delivered":
            DoubleCheck()
        case "pending":
            Image(systemName: "clock")
        default:
            Image(systemName: "checkmark")
        }
    }
}

private struct DoubleCheck: View {
    var body: some View {
        ZStack {
            Image(systemName: "checkmark")
            Image(systemName: "checkmark").offset(x: 4)
        }
        .padding(.trailing, 4)
    }
}

private struct SystemRow: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .glassEffect(.regular, in: Capsule())
            .contrastBorder(Capsule())
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
    }
}

enum SenderColor {
    static let palette: [Color] = [.orange, .pink, .purple, .teal, .indigo, .mint, .red, .cyan, .brown]

    static func color(for name: String) -> Color {
        var h: UInt32 = 5381
        for b in name.utf8 { h = (h &* 33) &+ UInt32(b) }
        return palette[Int(h % UInt32(palette.count))]
    }
}
