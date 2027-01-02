import AppKit
import SwiftUI

struct NativeChatView: View {
    let state: AppState
    let web: WebController

    @State private var dropTargeted = false
    /// The drop overlay. Apart from `dropTargeted`: a drop that asks first hides it in the same update that
    /// shows the card, so the overlay's glass shrinks into the card's.
    @State private var dropOverlayShown = false
    @Namespace private var dropGlass
    /// The chat view's size and where the card's row starts in it: the overlay is drawn from that row,
    /// inside the card's glass container, over the whole view below the strip.
    @State private var chatSize: CGSize = .zero
    @State private var confirmRowTop: CGFloat = 0
    @State private var older = OlderMessages()
    /// Holds the chat, not a flag: on a chat switch the new chat's first layout (starting at the top)
    /// can arrive before onChange resets it.
    @State private var scrolledChat: String?
    /// The open chat's loaded rows; `window` says which of them are drawn.
    @State private var shownRows: [ChatMessage] = []
    /// The chat `shownRows` belongs to; nil from a chat switch until its rows are drawn.
    @State private var shownChat: String?
    /// The open chat changed: the strip's animation runs, and the new rows wait for it (see `syncRows`).
    @State private var switchedAt: CFTimeInterval = 0
    @State private var rowsTask: Task<Void, Never>?
    @State private var scrollIdle = true
    @State private var nearTop = false
    /// The rows that dropped out above the window, oldest first. An empty space as high as they were takes their
    /// place, so the list doesn't move: when its content got shorter, SwiftUI undid every fix of the offset.
    @State private var gap: [String] = []
    @State private var rowHeights = RowHeights()
    @State private var position = ScrollPosition()
    @State private var scroller = ListScroller()
    /// The rows drawn: the newest ones, more as the user scrolls up (see `RowWindow`).
    @State private var window = RowWindow()
    @State private var nearBottom = true
    /// Keeps the list at the newest message until the user scrolls away. "Read more" stops it, or the end of the
    /// longer text would scroll its start off the screen.
    @State private var landing = EndLanding()
    /// The list's visible height (not read by body, so it redraws nothing).
    @State private var listHeight: CGFloat = 0
    /// The sticky date and the "Scroll to latest" button. Only their own small views read it, so a change
    /// redraws them and not the rows.
    @State private var chrome = ChatListChrome()
    /// The user scrolled away from the newest message and stopped there. Set from the user's own scrolling, not
    /// from the geometry: while a chat first loads, the list isn't at the bottom yet but must still follow.
    @State private var userScrolledUp = false
    /// Separators above the top edge, by message id (not read by body).
    @State private var separatorsAbove: Set<String> = []
    /// The message that arrived while the typing capsule showed; its bubble takes over the capsule's glass.
    @State private var typingHandoff: String?
    /// After a handoff the bridge may still report typing for a moment; the capsule waits for a new status.
    @State private var typingSuppressed = false
    @Namespace private var glassNamespace

    private var media: MediaStore { web.media }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var chatReady: Bool { state.chatReady }
    private var rowsReady: Bool { chatReady && shownChat == state.messagesChat }
    private var noChat: Bool { state.current == nil && state.opening == nil }

    var body: some View {
        // The messages run under the chat strip (a view of its own, above this one) and under the controls.
        messageList
            .modifier(AskBeforeOpeningLinks(media: media))
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: PopoverController.stripHeight)
                    WebChangedRow(state: state, web: web)
                }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) { controls }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(.named(Self.chatSpace))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { chatSize = $0 }
        .contentShape(Rectangle()) // keep clicks from reaching the transparent web view below
        .dropDestination(for: URL.self) { urls, _ in
            handleDrop(urls)
        } isTargeted: { targeted in
            dropTargeted = targeted
            if targeted {
                dropOverlayShown = true
            } else {
                // The drop itself may come just after; `handleDrop` hides the overlay with the card then.
                DispatchQueue.main.async { if !dropTargeted { dropOverlayShown = false } }
            }
        }
        .animation(Motion.morph(reduceMotion: reduceMotion), value: dropOverlayShown)
        .animation(cardAnimation, value: media.pendingLink)
        .animation(cardAnimation, value: media.pendingSend?.id)
    }

    /// Cards, the reply bar and the compose box, over the end of the message list.
    private var controls: some View {
        VStack(spacing: 0) {
            // The containers stay while their card comes and goes, so its glass can animate in and out.
            GlassEffectContainer { linkConfirmation }
            GlassEffectContainer { dropAndSendConfirmation }
                .zIndex(1) // the overlay drawn from here covers the rows below it
            uploadStatus
            GlassEffectContainer { ReplyBarHost(state: state, onCancel: cancelReply) }
            ChatComposer(state: state, web: web, openPendingLink: openPendingLink,
                         confirmPendingSend: { if let pending = media.pendingSend { confirmPendingSend(pending) } },
                         chooseFiles: chooseFiles(asDocuments:),
                         pasteFiles: pasteFiles)
        }
    }

    private var cardAnimation: Animation? {
        reduceMotion ? nil : Motion.morph(reduceMotion: false)
    }

    // MARK: Messages

    private var messageList: some View {
        ScrollView {
            // Not lazy: LazyVStack estimates the height of rows it hasn't drawn. With mixed rows (text, media
            // whose thumbnail lands later) each scroll adjustment drew other rows and changed the estimate,
            // the content height flipped between two values every frame and SwiftUI locked up (on fast chat
            // switches and when sending).
            // One container for the bubbles' glass: drawn one by one, it took nearly half the CPU time of a scroll.
            // Spacing 0, so neighbouring bubbles don't melt together.
            GlassEffectContainer(spacing: 0) {
                VStack(spacing: RowHeights.stackSpacing) {
                    if noChat {
                        placeholder(String(localized: "Choose a chat above"))
                    } else if rowsReady, shownRows.isEmpty {
                        placeholder(String(localized: "No messages yet"))
                    }
                    if shownChat != nil && !shownRows.isEmpty {
                        olderHeader
                    }
                    if shownChat != nil {
                        if !gap.isEmpty {
                            Color.clear.frame(height: max(0, rowHeights.height(of: gap) - RowHeights.stackSpacing))
                        }
                        let drawn = Self.rows(drawnRows, chat: shownRows)
                        StillRows(live: rowsReady, rows: drawn, typingHandoff: typingHandoff) {
                            // Sender names are computed once while building the rows. When the list shrinks SwiftUI can redraw
                            // an old row with its old index; indexing state.messages with it went out of bounds and crashed.
                            // A stack of its own: `equatable` makes the rows one view, which spaced them by default.
                            VStack(spacing: RowHeights.spacing) {
                                ForEach(drawn, id: \.msg.id) { row in
                                    let takesTyping = row.msg.id == typingHandoff
                                    StillRow(row: row, takesTyping: takesTyping) {
                                        let msg = row.msg
                                        #if DEBUG
                                        let _ = ScrollBench.countRow()
                                        #endif
                                        // One view per message, so its height can be followed when a thumbnail lands.
                                        VStack(spacing: RowHeights.stackSpacing) {
                                            if let label = row.dayLabel {
                                                SystemRow(text: label)
                                                    .accessibilityAddTraits(.isHeader)
                                                    // Reports only when the separator crosses the top edge, not every frame.
                                                    .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < 0 } action: { above in
                                                        separatorMoved(msg.id, above: above)
                                                    }
                                            }
                                            if msg.system {
                                                SystemRow(text: msg.text)
                                            } else if let attachment = msg.attachment, attachment.kind.hasOwnLayout {
                                                MediaMessageRow(
                                                    msg: msg,
                                                    attachment: attachment,
                                                    showSender: row.showSender,
                                                    store: media,
                                                    outgoing: state.outgoingBubbleTint.bubbleStyle(glassTint: state.glassTint),
                                                    onAction: { web.perform($0, on: msg) },
                                                    saveTitle: SaveFolder.menuTitle(for: state.saveFolder),
                                                    opensInApp: state.opensMediaInApp,
                                                    loadFile: { [web] in await web.localFile(for: msg.id, attachment: attachment, forDrag: true) },
                                                    onReply: msg.canReply ? { startReply(to: msg) } : nil,
                                                    onReact: msg.canReact ? { [web] in web.react($0, to: msg) } : nil,
                                                    onCellAction: { index, action in web.perform(action, on: msg.albumCell(index)) },
                                                    readMore: { [web] in landing.stop(); return await web.readMore(msg) },
                                                    readAll: { [web] in landing.stop(); return await web.readMore(msg, all: true) }
                                                )
                                            } else {
                                                MessageBubble(msg: msg,
                                                              outgoing: state.outgoingBubbleTint.bubbleStyle(glassTint: state.glassTint),
                                                              showSender: row.showSender,
                                                              onReply: { startReply(to: msg) },
                                                              onReact: { [web] in web.react($0, to: msg) },
                                                              readMore: { [web] all in landing.stop(); return await web.readMore(msg, all: all) },
                                                              voice: msg.attachment?.kind == .audio ? web.voice : nil,
                                                              loadFile: { [web] in
                                                                  guard let attachment = msg.attachment else { return nil }
                                                                  return await web.localFile(for: msg.id, attachment: attachment)
                                                              },
                                                              saveTitle: SaveFolder.menuTitle(for: state.saveFolder),
                                                              onAction: { web.perform($0, on: msg) },
                                                              takesTyping: takesTyping,
                                                              glassNamespace: glassNamespace)
                                            }
                                        }
                                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowResized(msg.id, to: $0) }
                                    }
                                    .equatable()
                                }
                            }
                        }
                        .equatable()
                    }
                    if let typing = shownTyping {
                        TypingBubble(status: typing, namespace: glassNamespace)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(ListScrollerMarker(scroller: scroller).accessibilityHidden(true))
            .reportsContentHeight()
            .allowsHitTesting(rowsReady || noChat)
            .accessibilityHidden(!rowsReady && !noChat)
            // Only the opacity animates, not the rows that change in the same update.
            .animation(.easeOut(duration: 0.15)) { $0.opacity(rowsReady || noChat ? 1 : 0) }
        }
        .overlay(alignment: .top) {
            if !noChat, !rowsReady { LateSpinner().padding(.top, 50).id(state.openChat?.id) }
        }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .scrollPosition($position)
        .overlay(alignment: .top) { StripBacking().ignoresSafeArea() }
        .overlay(alignment: .top) {
            GlassEffectContainer { StickyDateHost(chrome: chrome) }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 6)
        }
        .overlay(alignment: .bottomTrailing) {
            ScrollToLatestHost(chrome: chrome, enabled: chatReady) { scrollToLatest() }
                .padding(12)
        }
        // With newer rows left out below, the end of the list isn't the newest message.
        .onScrollGeometryChange(for: Bool.self) { [hidden = window.hasHiddenBelow(shownRows)] geo in
            hidden || geo.distanceToEnd > max(geo.containerSize.height, 200)
        } action: { _, away in
            chrome.awayFromLatest = away
        }
        .onChange(of: state.currentTyping) { _, typing in
            typingSuppressed = false
            if typing != nil { typingHandoff = nil } // the new capsule has the glass ID alone
        }
        .onChange(of: shownTyping != nil) { _, shown in
            // The capsule goes in below the last row: follow it down, as a new message would. Also when it comes
            // back after a message took it over, or it would sit behind the compose box.
            guard shown, !userScrolledUp, scrollIdle else { return }
            landing.stop() // the capsule scrolls in instead of jumping
            follow()
        }
        // Older rows went in above: move down by exactly the height they added, so what was on screen stays
        // put. Scrolling to the previous first row instead jumped up a whole batch when rows came in batches.
        .onScrollGeometryChange(for: OffsetAndHeight.self) { geo in
            OffsetAndHeight(offset: geo.distanceFromStart, height: geo.contentSize.height,
                            landing: .init(height: geo.contentSize.height, openHeight: geo.containerSize.height,
                                           topInset: geo.contentInsets.top, distanceToEnd: geo.distanceToEnd))
        } action: { old, new in
            let wasLanding = landing.active
            let needsScroll = landing.needsScroll(old: old.landing, new: new.landing)
            if scroller.isKeeping { return } // see keepRows
            // In the same frame as the bar or card that takes the room, and without drawing the rows again.
            if landing.active, let shift = new.landing.followShift(from: old.landing), scroller.shift(by: shift) {
                return
            }
            if needsScroll {
                scrollToEnd()
                return
            }
            if wasLanding, !landing.active { userScrolledUp = true } // moved without a scroll phase
            // At the end again, by the user or by a follow: a card that takes room keeps it there.
            if !landing.active, new.landing.distanceToEnd <= EndLanding.tolerance, !window.hasHiddenBelow(shownRows) {
                landing.begin()
                userScrolledUp = false
            }
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { _, height in
            listHeight = height
        }
        .onScrollPhaseChange { old, phase in
            scrollIdle = phase == .idle
            #if DEBUG
            ScrollBench.note("phase-\(phase)")
            #endif
            if phase == .idle, old == .interacting || old == .decelerating { userScrolledUp = !nearBottom }
            // Only the user's own scrolling shows the date, not a jump to the newest message.
            if phase == .interacting || phase == .decelerating {
                updateSticky()
                chrome.showSticky()
            } else if phase == .idle { chrome.hideStickySoon() }
            ChatScroll.isScrolling = !scrollIdle
            if phase == .interacting {
                landing.stop()
                scrolledChat = state.messagesChat
                older.gestureBegan()
                if nearTop { arrange() }
            }
            if phase == .idle { arrange() }
        }
        .onChange(of: state.popoverOpens) {
            if scrollIdle { arrange() }
        }
        .onScrollGeometryChange(for: Bool.self) { [hidden = window.hasHiddenBelow(shownRows)] geo in
            !hidden && geo.distanceToEnd <= 60
        } action: { _, bottom in
            nearBottom = bottom
            if bottom { chrome.newWhileAway = 0; userScrolledUp = false }
        }
        // Rows left out below come back before the user reaches them. The value carries the content height, so a
        // fast scroll that is still near the end after rows went in brings the next ones.
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            geo.distanceToEnd <= geo.containerSize.height * RowWindow.scrollLead ? geo.contentSize.height : -1
        } action: { _, near in
            if near >= 0 { arrange() }
        }
        // The same above, where a fast scroll uses up what was drawn while the list was still.
        .onScrollGeometryChange(for: Bool.self) { [gapHeight] geo in
            geo.distanceFromStart - gapHeight
                <= geo.containerSize.height * (gapHeight > 0 ? RowWindow.gapLead : RowWindow.scrollLead)
        } action: { _, near in
            if near { arrange() }
        }
        // Older rows go in well before the user reaches them. Not while the list is pulled past its start: the
        // scroll view brings it back by itself then, so they wait until it has.
        .onScrollGeometryChange(for: TopReach.self) { [gapHeight] geo in
            guard geo.distanceFromStart >= 0 else { return .past }
            return OlderMessages.shouldAutoLoad(userScrolled: true,
                                                offsetY: geo.distanceFromStart - gapHeight,
                                                contentHeight: geo.contentSize.height,
                                                containerHeight: geo.containerSize.height) ? .near : .far
        } action: { _, reach in
            nearTop = reach != .far
            if reach == .near { arrange() }
        }
        .onChange(of: state.messages) { if shownChat == state.messagesChat { apply(state.messages) } else { syncRows() } }
        .onChange(of: window) { updateSticky() }
        // Only a real new message follows to the bottom, not the newest rows dropping out and coming back.
        .onChange(of: shownRows) { old, new in
            updateSticky()
            let oldIDs = MessageListChange.messageIDs(old), newIDs = MessageListChange.messageIDs(new)
            // Another chat's rows: its first layout may come after the chat switch's scroll, so land at the bottom.
            if oldIDs.isEmpty || MessageListChange.isReplacement(old: oldIDs, new: newIDs) {
                scrollToEnd()
                return
            }
            guard MessageListChange.isAppend(old: oldIDs, new: newIDs) else { return }
            landing.stop() // from here on a new message scrolls in below
            // Scrolled up, a message from someone else doesn't pull the list down: it is counted on the
            // "Scroll to latest" button instead. One the user sent always follows.
            guard follows(new) else {
                let known = Set(oldIDs)
                chrome.newWhileAway += new.filter { !known.contains($0.id) && !$0.outgoing && !$0.system }.count
                return
            }
            follow()
        }
        .onChange(of: state.openChat?.id) { switchedAt = CACurrentMediaTime() }
        .onChange(of: state.chatReady) { syncRows() }
        .onChange(of: state.current) {
            // The old chat's rows only fade out now (see `rowsReady`): taking them down costs a few frames too.
            if state.current == nil {
                shownChat = nil
                shownRows = []
                window = RowWindow()
                gap = []
            }
            syncRows()
        }
        .onChange(of: state.messagesChat) {
            landing.begin()
            scrolledChat = nil
            chrome.newWhileAway = 0
            userScrolledUp = false
            typingHandoff = nil
            typingSuppressed = false
            scroller.stopKeeping()
            older.show(state.messagesChat)
            scrollToEnd()
            syncRows()
        }
        .onDisappear {
            rowsTask?.cancel()
            ChatScroll.isScrolling = false
            web.voice.pause() // the search results take the place of its pause button
        }
        .onAppear {
            ChatScroll.isScrolling = false
            landing.begin()
            window = RowWindow()
            // Without an open chat its messages can still be there for a moment.
            shownRows = chatReady ? state.messages : []
            shownChat = chatReady ? state.messagesChat : nil
            window.update(old: [], new: shownRows)
            #if DEBUG
            ScrollBench.rowTops = { rowHeights.tops(drawnRows.map(\.id)) }
            ScrollBench.rowCount = drawnRows.count
            #endif
            scrollToEnd()
        }
    }

    /// One height for the button and the spinner, or each load moved the whole list by the difference.
    private var olderHeader: some View {
        olderStatus.frame(minHeight: RowHeights.headerRow)
    }

    @ViewBuilder private var olderStatus: some View {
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
        scrolledChat = state.messagesChat // the rows that come are drawn without a scroll first
        if window.hasHidden(shownRows) { arrange() } else { loadOlder(retry: false) }
    }

    private var drawnRows: [ChatMessage] { Array(window.drawn(shownRows)) }

    /// Keeps enough rows drawn above and below the screen, and not many more: one small step at a time, each in a
    /// frame of its own. Forty rows at once held up the main thread for a third of a second, and rows that went in
    /// below together with rows going out above made the offset fix miss. With every loaded row drawn, it asks
    /// WhatsApp for more near the top: one load per scroll gesture, only after the user scrolled this chat.
    private func arrange() {
        rowHeights.gap = gapHeight
        // Not while the list is pulled past its start: the scroll view brings it back by itself.
        guard rowsReady, listHeight > 0, !scroller.arranging, !scroller.isKeeping, let place = scroller.place, place.offset >= 0 else { return }
        let lead = listHeight * (scrollIdle ? RowWindow.idleLead : RowWindow.scrollLead)
        let count = scrollIdle ? RowWindow.idleStep : RowWindow.step
        // Earlier into the empty space, which a fast flick must not reach.
        if place.offset - rowHeights.gap < (gap.isEmpty ? lead : max(lead, listHeight * RowWindow.gapLead)), window.hasHidden(shownRows) {
            if gap.isEmpty {
                keepRows()
                window.reveal(shownRows, count: count)
            } else {
                // Back into the space they left.
                let back = min(RowWindow.idleStep, gap.count)
                window.reveal(shownRows, count: back)
                gap.removeLast(back)
            }
            stepped("reveal")
            return
        }
        // These go in under the screen, so nothing moves.
        if place.below < lead, window.extendDown(shownRows, count: count) {
            stepped("extend-down")
            return
        }
        if scrollIdle {
            let keep = rowHeights.near(listHeight * RowWindow.trimLead, of: place.offset, screen: listHeight, drawn: drawnRows.map(\.id))
            if keep.lowerBound >= RowWindow.trimStep {
                gap += drawnRows.prefix(keep.lowerBound).map(\.id)
                window.trimAbove(shownRows, keeping: drawnRows.count - keep.lowerBound)
                stepped("trim-above")
                return
            }
            if drawnRows.count - keep.upperBound >= RowWindow.trimStep {
                window.trimBelow(shownRows, keeping: keep.upperBound)
                stepped("trim-below")
                return
            }
        }
        let chat = state.messagesChat
        guard nearTop, !window.hasHidden(shownRows), scrolledChat != nil, scrolledChat == chat else { return }
        guard older.beginAuto(for: chat) else { return }
        #if DEBUG
        ScrollBench.note("load")
        #endif
        startLoad(for: chat)
    }

    /// By the content's edge, not a marker row: while the rows animate, a marker is still on its way.
    private func scrollToEnd() { position.scrollTo(edge: .bottom) }

    /// Scrolls down to what just went in at the end. After the layout, or it goes to where the end was before.
    private func follow() {
        DispatchQueue.main.async {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { scrollToEnd() }
        }
    }

    /// Rows are about to go in or out above the screen: the list moves by what they add to its height.
    private func keepRows() {
        scroller.keepPlace {
            // Every row that changed in this layout is in that height.
            rowHeights.covered = true
            DispatchQueue.main.async { rowHeights.covered = false }
            // A layout that took longer than the step: the next one is still to come.
            if !scroller.arranging { stepped("kept") }
            #if DEBUG
            ScrollBench.offsetFixes.append(CACurrentMediaTime())
            #endif
        } unchanged: {
            arrange()
        }
    }

    private var gapHeight: CGFloat { rowHeights.height(of: gap) }

    /// The next step waits for a later frame than the one this step is laid out in.
    private func stepped(_ name: String) {
        scroller.arranging = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            scroller.arranging = false
            arrange()
        }
        #if DEBUG
        ScrollBench.note(name)
        ScrollBench.rowCount = drawnRows.count
        #endif
    }

    /// Draws the rows of a chat that was just opened: once the strip has settled, and only the newest few. Laying
    /// out rows blocks the main thread, which also runs the strip's animation. The rest come
    /// in small steps (`arrange`).
    private func syncRows() {
        rowsTask?.cancel()
        guard chatReady, shownChat != state.messagesChat else { return }
        rowsTask = Task { @MainActor in
            let wait = switchedAt + Motion.stripSettle - CACurrentMediaTime()
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, chatReady else { return }
            // Only now: back in the old chat before the switch was done, its rows are still there and report nothing again.
            chrome.stickyLabel = nil
            separatorsAbove = []
            rowHeights.reset()
            scroller.stopKeeping()
            gap = []
            shownChat = state.messagesChat
            landing.begin()
            window.showNewest(state.messages, count: RowWindow.first)
            shownRows = state.messages
            #if DEBUG
            ScrollBench.rowCount = drawnRows.count
            ScrollBench.totalRows = shownRows.count
            #endif
            // Then a few screens above, a few rows at a time.
            try? await Task.sleep(for: .seconds(0.5))
            if !Task.isCancelled { arrange() }
        }
    }

    /// Takes a change of the open chat's rows. Older rows that WhatsApp loaded wait outside the window, above its
    /// floor, until `arrange` draws them. `keepRows` is called before the rows change, because the new height is
    /// reported before onChange runs.
    private func apply(_ rows: [ChatMessage]) {
        let oldTop = Self.top(of: drawnRows, chat: shownRows)
        let oldIDs = drawnRows.map(\.id)
        rowHeights.gap = gapHeight
        let onScreen = scroller.place.flatMap { place in
            rowHeights.near(0, of: place.offset, screen: listHeight, drawn: oldIDs).first
        }
        let appended = MessageListChange.isAppend(old: MessageListChange.messageIDs(shownRows),
                                                  new: MessageListChange.messageIDs(rows))
        let hiddenBelow = window.hasHiddenBelow(shownRows)
        window.update(old: shownRows, new: rows)
        // A new message the list follows scrolls to the bottom (see onChange of shownRows); with the newest rows
        // left out, the bottom of the list wouldn't be the new message, so draw the newest rows again. Scrolled up,
        // the rows the user reads stay; the new ones come back below as they scroll down (`extendDown`).
        if appended && hiddenBelow && follows(rows) {
            window.showNewest(rows)
            gap = []
        } else {
            // The space above the window stands for the loaded rows right above it.
            let gone = gap.count
            let above = Set(rows[..<window.start(in: rows)].map(\.id))
            gap.removeAll { !above.contains($0) }
            if gap.count != gone || Self.top(of: Array(window.drawn(rows)), chat: rows) != oldTop {
                keepRows()
                // The first row may lose its day separator to the older ones. With a few of them the content still
                // gets longer, and the offset fix holds.
                if gap.isEmpty { window.reveal(rows) }
            } else if let onScreen, MessageListChange.addsAbove(onScreen, old: oldIDs, new: window.drawn(rows).map(\.id)) {
                // WhatsApp fills in messages between the ones already drawn too.
                keepRows()
                #if DEBUG
                ScrollBench.note("filled-in")
                #endif
            }
        }
        // Their message arrives while the typing capsule shows: the new bubble takes over the capsule's glass and
        // grows out of it, in the same transaction so the glass morphs.
        if appended, shownTyping != nil, let last = rows.last, !last.outgoing, !last.system,
           last.attachment.map({ !$0.kind.hasOwnLayout }) ?? true {
            withAnimation(Motion.morph(reduceMotion: reduceMotion)) {
                typingHandoff = last.id
                typingSuppressed = true
                shownRows = rows
            } completion: {
                // The list can't scroll past its old end while the bubble still grows out of the capsule.
                if !userScrolledUp, typingHandoff == last.id { follow() }
            }
            // After the morph the bubble gives the ID back, so a new capsule has it alone; if the bridge keeps
            // reporting the same status while they type on, the capsule comes back.
            let id = last.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if typingHandoff == id { typingHandoff = nil; typingSuppressed = false }
            }
        } else {
            // Their photo or sticker takes the capsule's place, and it comes back if they type on. A message the
            // user sent leaves it alone.
            if appended, shownTyping != nil, let last = rows.last, !last.outgoing, !last.system {
                typingSuppressed = true
                let chat = state.messagesChat
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if state.messagesChat == chat, typingHandoff == nil { typingSuppressed = false }
                }
            }
            shownRows = rows
        }
        DispatchQueue.main.async { arrange() }
        #if DEBUG
        ScrollBench.rowCount = drawnRows.count
        ScrollBench.totalRows = rows.count
        #endif
    }

    /// What the list starts with, down to its first message. Older rows change it even while they aren't drawn:
    /// the first drawn message loses its day separator to an older one of the same day.
    private static func top(of drawn: [ChatMessage], chat: [ChatMessage]) -> [String] {
        let count = (drawn.firstIndex { !$0.system } ?? -1) + 1
        return rows(Array(drawn.prefix(count)), chat: chat).map { ($0.dayLabel == nil ? "" : "day ") + $0.msg.id }
    }

    /// The typing capsule: only at the real end of the list, and not right after it handed over to a message.
    private var shownTyping: TypingStatus? {
        guard rowsReady, !typingSuppressed, !shownRows.isEmpty, !window.hasHiddenBelow(shownRows) else { return nil }
        return state.currentTyping
    }

    /// Whether a new message pulls the list down to it: unless the user scrolled up, or when they sent it.
    private func follows(_ rows: [ChatMessage]) -> Bool {
        // Scrolled up less than a screen the button doesn't show, so the list still follows.
        !userScrolledUp || !chrome.awayFromLatest || rows.last?.outgoing == true
    }

    private func scrollToLatest() {
        chrome.newWhileAway = 0
        userScrolledUp = false
        scroller.stopKeeping()
        if window.hasHiddenBelow(shownRows) {
            window.showNewest(shownRows)
            gap = []
            #if DEBUG
            ScrollBench.rowCount = drawnRows.count
            #endif
            // The newest rows are laid out first, then the list goes to them.
            DispatchQueue.main.async { scrollToEnd() }
        } else {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { scrollToEnd() }
        }
    }

    /// A thumbnail landed in a row above the screen: what is on screen stays put, also during a scroll. Not at the
    /// newest message, where the list follows its end.
    private func rowResized(_ id: String, to height: CGFloat) {
        let keeps = !landing.active && !scroller.isKeeping
        rowHeights.gap = gapHeight
        if let place = scroller.place { rowHeights.offset = place.offset }
        let before = rowHeights.offset
        if let offset = rowHeights.changed(id, to: height, drawn: drawnRows.map(\.id), keeps: keeps) {
            #if DEBUG
            ScrollBench.note("resized")
            #endif
            _ = scroller.shift(by: offset - before)
        }
    }

    private func separatorMoved(_ id: String, above: Bool) {
        if above { separatorsAbove.insert(id) } else { separatorsAbove.remove(id) }
        updateSticky()
    }

    private func updateSticky() {
        let next = Self.stickyLabel(shown: shownRows, window: window, above: separatorsAbove)
        if next != chrome.stickyLabel { chrome.stickyLabel = next }
    }

    /// The day of the topmost visible message: the last drawn separator above the top edge, or the day that began
    /// in the rows not drawn. `above` can still hold rows that lost their separator to an older message of the same
    /// day, so only rows that have one now count. Labels come from `rows`, so the pill reads like the separators.
    static func stickyLabel(shown: [ChatMessage], window: RowWindow, above: Set<String>, now: Date = .now,
                            calendar: Calendar = .current, locale: Locale = DayDivider.appLocale) -> String? {
        let drawn = rows(Array(window.drawn(shown)), chat: shown, now: now, calendar: calendar, locale: locale)
        if let last = drawn.last(where: { $0.dayLabel != nil && above.contains($0.msg.id) }) { return last.dayLabel }
        guard window.hasHidden(shown), drawn.first?.dayLabel == nil else { return nil }
        let hidden = Array(shown[..<window.start(in: shown)])
        return rows(hidden, chat: shown, now: now, calendar: calendar, locale: locale)
            .last { $0.dayLabel != nil }?.dayLabel
    }

    private func loadOlder(retry: Bool) {
        let chat = state.messagesChat
        guard older.begin(for: chat, retry: retry) else { return }
        #if DEBUG
        ScrollBench.note("load")
        #endif
        startLoad(for: chat)
    }

    private func startLoad(for chat: String?) {
        web.loadOlder { result in
            older.finish(result, for: chat)
            #if DEBUG
            ScrollBench.note("loaded")
            #endif
        }
    }

    struct OffsetAndHeight: Equatable {
        /// From the first message, as `ScrollPosition.scrollTo(y:)` counts it: without the top inset.
        let offset: CGFloat
        let height: CGFloat
        let landing: EndLanding.Metrics
    }

    enum TopReach { case far, near, past }

    struct Row: Equatable {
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
        // The message above the window too, so its first row keeps its height when rows come and go above it.
        var previous: ChatMessage?
        // The day of the last dated message above the window, so a day that started above it gets no
        // second separator at the window's top.
        var shownDay: DateComponents?
        if let chat, let first = messages.first?.id, let start = chat.firstIndex(where: { $0.id == first }) {
            if start > 0 { previous = chat[start - 1] }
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
        // The recorder is in the place where WhatsApp takes files.
        if web.recorder.isActive { NSSound.beep(); return false }
        if case .sending = media.upload { NSSound.beep(); return false }
        let earlier = media.pendingSend.flatMap { $0.isStale(current: chat, currentKey: state.currentKey) ? nil : $0 }
        let plan = DropPlan.make((earlier?.plan.files ?? []) + urls,
                                 asDocuments: asDocuments ?? earlier?.plan.asDocuments ?? false)
        PastedImageFiles.shared.discard(plan.rejected.map(\.url)) // a pasted image left out of the card
        guard !plan.isEmpty else {
            NSSound.beep()
            if let notice = plan.rejectionSummary { media.upload = .failed(notice) }
            return false
        }
        if state.confirmBeforeSending {
            media.upload = .idle
            // One update: the overlay's glass becomes the card's.
            withAnimation(cardAnimation) {
                dropOverlayShown = false
                media.pendingSend = PendingSend(plan: plan, chat: chat, chatKey: state.currentKey)
            }
        } else {
            // The card's files are in this plan. Not `cancelPendingSend`: that deletes pasted images before they are read.
            media.pendingSend = nil
            Task { await web.sendFiles(plan, to: chat) }
        }
        return true
    }

    /// Pasted images and files take the same way as dropped ones, with the same confirmation card.
    private func pasteFiles(from pasteboard: NSPasteboard, isRepeat: Bool) -> Bool {
        guard state.accessPolicy.allowsChatActions, let content = PastedContent.read(pasteboard) else { return false }
        if isRepeat { return true } // ⌘V held down adds the image once
        guard chatReady, let chat = state.current else { NSSound.beep(); return true }
        switch content {
        case .files(let urls):
            _ = handleDrop(urls)
        case .images(let images):
            let chatKey = state.currentKey
            let name = String(localized: "Pasted image", comment: "File name of an image pasted into a chat.")
            Task {
                let urls = await Task.detached(priority: .userInitiated) {
                    PastedImageFiles.shared.write(images, name: name)
                }.value
                guard !urls.isEmpty else { NSSound.beep(); return }
                // The chat may have changed while a large image was written.
                guard state.current == chat, state.currentKey == chatKey else {
                    PastedImageFiles.shared.discard(urls)
                    NSSound.beep()
                    media.upload = .failed(String(localized: "The chat changed, so the files weren't added"))
                    return
                }
                if !handleDrop(urls) { PastedImageFiles.shared.discard(urls) }
            }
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

    private static let chatSpace = "nativeChat"

    /// Morphs only when a card follows a drop, and not with Reduce Motion.
    private var dropGlassID: String? {
        state.confirmBeforeSending && !reduceMotion ? "dropToCard" : nil
    }

    /// The send card's row, with the drop overlay drawn from it over the whole view: both in one glass container.
    private var dropAndSendConfirmation: some View {
        ZStack(alignment: .top) {
            sendConfirmation
            Color.clear
                .frame(height: 0)
                .overlay(alignment: .top) {
                    // A bubble dragged out of the popover must not trigger our own drop zone.
                    if dropOverlayShown && !media.draggingOut {
                        DropOverlay(chat: state.current, enabled: chatReady,
                                    // A card already up keeps its glass: two views must not share one ID.
                                    glassID: media.pendingSend == nil ? dropGlassID : nil,
                                    glassNamespace: dropGlass)
                            .frame(width: chatSize.width, height: max(0, chatSize.height - PopoverController.stripHeight))
                            .offset(y: PopoverController.stripHeight - confirmRowTop)
                            .transition(.opacity)
                    }
                }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.chatSpace)).minY } action: {
            confirmRowTop = $0
        }
    }

    @ViewBuilder private var sendConfirmation: some View {
        if let pending = media.pendingSend {
            SendConfirmCard(
                pending: pending,
                onCancel: { cancelPendingSend() },
                onSend: { confirmPendingSend(pending) },
                glassID: dropGlassID,
                glassNamespace: dropGlass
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
        media.cancelPendingSend()
    }

    private func cancelPendingSend() {
        media.cancelPendingSend()
        state.focusRequest += 1
    }

    private func confirmPendingSend(_ pending: PendingSend) {
        guard media.pendingSend?.id == pending.id else { return }
        if web.recorder.isActive { NSSound.beep(); return } // the card stays for after the recording
        media.pendingSend = nil
        guard chatReady, !pending.isStale(current: state.current, currentKey: state.currentKey) else {
            NSSound.beep()
            PastedImageFiles.shared.discard(pending.plan.files)
            media.upload = .failed(String(localized: "The chat changed, so the files weren't sent"))
            return
        }
        Task { await web.sendFiles(pending.plan, to: pending.chat) }
    }

}

/// The list runs under the strip and the controls. `containerSize` is only the open part between them, and
/// `contentOffset` is measured from the popover's top: at the first message it is minus the top inset.
extension ScrollGeometry {
    var distanceFromStart: CGFloat { contentOffset.y + contentInsets.top }
    var distanceToEnd: CGFloat { contentSize.height - distanceFromStart - containerSize.height }
}

/// State of the list's floating glass: written from scroll callbacks, read only by `StickyDateHost` and
/// `ScrollToLatestHost`, so the list's own body never depends on it.
/// Leaves the rows as they are while none of them changed, such as when older ones were loaded but not drawn yet,
/// and while `live` is false. On a chat switch the old rows are fading out; working them out again for every change
/// of the chat's state took several frames of the strip's animation.
private struct StillRows<Content: View>: View, Equatable {
    let live: Bool
    let rows: [NativeChatView.Row]
    let typingHandoff: String?
    @ViewBuilder let content: () -> Content

    var body: some View { content() }

    nonisolated static func == (old: Self, new: Self) -> Bool {
        !new.live || (old.live && old.typingHandoff == new.typingHandoff && old.rows == new.rows)
    }
}

/// Clicking a link in a message asks first instead of opening it straight away. A modifier of its own, so the action
/// is made once: a new one on every change of the chat view told every drawn row that its environment had changed.
private struct AskBeforeOpeningLinks: ViewModifier {
    let media: MediaStore

    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            media.pendingLink = url
            return .handled
        })
    }
}

/// Builds a row again only when the row itself changed. The list isn't lazy, so without this every change of it (a
/// few older rows going in, one new message) built every drawn bubble again. What a row reads from the app's state
/// is observed here, so a new tint still reaches it.
private struct StillRow<Content: View>: View, Equatable {
    let row: NativeChatView.Row
    let takesTyping: Bool
    @ViewBuilder let content: () -> Content

    var body: some View { content() }

    nonisolated static func == (old: Self, new: Self) -> Bool {
        old.row == new.row && old.takesTyping == new.takesTyping
    }
}

/// A spinner that shows only when the wait is long enough to notice.
private struct LateSpinner: View {
    @State private var shown = false

    var body: some View {
        ProgressView()
            .controlSize(.small)
            .opacity(shown ? 1 : 0)
            .task {
                try? await Task.sleep(for: .milliseconds(500))
                withAnimation(.easeIn(duration: 0.2)) { shown = true }
            }
    }
}

@Observable @MainActor final class ChatListChrome {
    /// About a screen above the newest message. Changes only at the threshold.
    var awayFromLatest = false
    /// Messages from others that arrived while the user was scrolled up (they don't pull the list down).
    var newWhileAway = 0
    /// The topmost visible message's day, shown while the user scrolls.
    var stickyLabel: String?
    private(set) var stickyShown = false
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    func showSticky() {
        hideTask?.cancel()
        if !stickyShown { stickyShown = true }
    }

    /// The pill stays a moment after the scroll stops.
    func hideStickySoon() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { self?.stickyShown = false }
        }
    }
}

private struct StickyDateHost: View {
    let chrome: ChatListChrome
    var body: some View { StickyDatePill(label: chrome.stickyShown ? chrome.stickyLabel : nil) }
}

private struct ScrollToLatestHost: View {
    let chrome: ChatListChrome
    let enabled: Bool
    let action: () -> Void
    var body: some View {
        ScrollToLatestButton(shown: chrome.awayFromLatest && enabled, newCount: chrome.newWhileAway, action: action)
    }
}

// MARK: - Reply and attachments

extension NativeChatView {
    func startReply(to msg: ChatMessage) {
        guard chatReady, !msg.system, let chat = state.current else { return }
        state.setReply(ReplyTarget.make(msg, chatKey: state.currentKey ?? chat, chatTitle: chat))
        state.focusRequest += 1
    }

    func cancelReply() {
        state.setReply(nil)
        state.focusRequest += 1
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
            state.focusRequest += 1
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
    let outgoing: BubbleStyle
    let showSender: Bool
    var onReply: () -> Void = {}
    var onReact: (String) -> Void = { _ in }
    /// Loads more of a cut message; true loads all of it.
    var readMore: (Bool) async -> String? = { _ in nil }
    /// Set for a voice message.
    var voice: VoicePlayer? = nil
    var loadFile: @MainActor () async -> URL? = { nil }
    var saveTitle = ""
    var onAction: (FileAction) -> Void = { _ in }
    /// Set on the message that arrived while the typing capsule showed: its glass takes over the capsule's.
    var takesTyping = false
    let glassNamespace: Namespace.ID

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var secondary: HierarchicalShapeStyle {
        Contrast.secondary(contrast, solid: reduceTransparency)
    }

    /// A trailing space or newline would push the time onto its own line, overlapping the last line.
    private var body_text: String { MessageTextItems.trimmed(msg.text) }

    @ViewBuilder private var messageText: some View {
        if let voice {
            VoiceMessageView(id: msg.id, length: msg.attachment?.duration ?? 0, player: voice, load: loadFile)
        } else if msg.media {
            Label(msg.attachment?.label ?? body_text, systemImage: msg.attachment?.symbol ?? "paperclip")
                .font(.body)
                .foregroundStyle(secondary)
        } else {
            Text(MessageLinks.attributed(body_text))
                .font(.body)
                .solidBubbleLinks()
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
        .foregroundStyle(secondary)
        .fixedSize()
    }

    var body: some View {
        MessageRowActions(msg: msg, onReply: onReply, onReact: msg.canReact ? onReact : nil) { bubble }
    }

    private var bubble: some View {
            VStack(alignment: .leading, spacing: 4) {
                if showSender {
                    Text(msg.sender)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SenderColor.color(for: msg.sender, solid: reduceTransparency))
                        .lineLimit(1)
                }
                if !msg.quote.isEmpty {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(.green)
                            .frame(width: 3)
                        Text(msg.quote)
                            .font(.caption)
                            .foregroundStyle(secondary)
                            .lineLimit(2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                ViewThatFits(in: .horizontal) {
                    if !msg.truncated {
                        HStack(alignment: .lastTextBaseline, spacing: 8) {
                            messageText.fixedSize()
                            meta
                        }
                    }
                    VStack(alignment: .trailing, spacing: 2) {
                        messageText
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(alignment: .lastTextBaseline, spacing: 8) {
                            if msg.truncated {
                                ReadMoreButton { await readMore(false) }
                                Spacer(minLength: 0)
                            }
                            meta
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .bubbleSurface(msg.outgoing ? outgoing : .incoming, in: RoundedRectangle(cornerRadius: 16))
            .glassEffectID(takesTyping ? TypingBubble.glassID : nil, in: glassNamespace)
            .contrastBorder(RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AccessibilityText.message(msg))
            .accessibilityValue(voice.map { AccessibilityText.voice($0.phase(of: msg.id), length: msg.attachment?.duration ?? 0) } ?? "")
            .accessibilityActions {
                ReactActions(onReact: onReact)
                if let voice {
                    Button(voice.phase(of: msg.id) == .playing ? "Pause" : "Play voice message") {
                        voice.toggle(msg.id, load: loadFile)
                    }
                    Button(saveTitle) { onAction(.save) }
                    Button("Show in Finder") { onAction(.reveal) }
                }
                if msg.truncated {
                    Button("Read more") { Task { if await readMore(false) == nil { NSSound.beep() } } }
                }
                if let link = firstLink {
                    Button("Open Link") { NSWorkspace.shared.open(link) }
                    Button("Copy Link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(link.absoluteString, forType: .string)
                    }
                }
            }
            .messageMenu {
                Button("Reply", action: onReply)
                ReactMenu(onReact: onReact)
                if voice != nil {
                    Divider()
                    Button(saveTitle) { onAction(.save) }
                    Button("Save As…") { onAction(.saveAs) }
                    Button("Show in Finder") { onAction(.reveal) }
                }
                if !msg.media {
                    MessageTextItems(text: body_text, truncated: msg.truncated) { await readMore(true) }
                }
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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(reduceTransparency ? .primary : .secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .bubbleSurface(.incoming, in: Capsule())
            .contrastBorder(Capsule())
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
    }
}

enum SenderColor {
    static let palette: [Color] = [.orange, .pink, .purple, .teal, .indigo, .mint, .red, .cyan, .brown]

    /// `solid`: on a bubble's solid fill (Reduce Transparency), where the lighter colors fall below 4.5:1.
    static func color(for name: String, solid: Bool) -> Color {
        solid ? color(for: name).mix(with: .primary, by: 0.45) : color(for: name)
    }

    static func color(for name: String) -> Color {
        var h: UInt32 = 5381
        for b in name.utf8 { h = (h &* 33) &+ UInt32(b) }
        return palette[Int(h % UInt32(palette.count))]
    }
}
