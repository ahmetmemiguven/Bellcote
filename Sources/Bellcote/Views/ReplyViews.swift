import AppKit
import SwiftUI

// MARK: - Swipe to reply

/// Click-and-drag isn't used: it conflicts with text selection and dragging media to Finder. Scroll
/// events are watched only while the pointer is over this row; vertical scrolling goes to the list,
/// while a horizontally locked gesture and its momentum are swallowed.
struct SwipeToReply: ViewModifier {
    let outgoing: Bool
    /// Whether the pointer rests on the row.
    let showsActions: Bool
    var react: MessageActionBar.React?
    let onReply: () -> Void

    @State private var swipe = ReplySwipe()
    @State private var hovering = false
    @State private var monitor: Any?
    @State private var owning = false
    @State private var swallowMomentum = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(x: swipe.offset)
            // The arrow and the action bar are built only while they show. Kept in the tree at opacity 0 they were two
            // more glass views per row, and a long chat redrew all of them on every scrolled frame.
            .background(alignment: .leading) {
                if swipe.offset > 0 {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(swipe.armed ? Color.green : Color.secondary)
                        .frame(width: 26, height: 26)
                        .glassEffect(.regular, in: Circle())
                        .scaleEffect(swipe.armed ? 1.1 : 0.8)
                        .opacity(Double(min(1, swipe.offset / ReplySwipe.threshold)))
                        .offset(x: swipe.offset - 30)
                        .accessibilityHidden(true)
                }
            }
            // An overlay, so the bubbles don't narrow. It stays inside the row, whose hover shows it.
            .overlay(alignment: outgoing ? .leading : .trailing) {
                ZStack {
                    if barShown {
                        MessageActionBar(onReply: onReply, react: react)
                            .padding(outgoing ? .trailing : .leading, 4)
                            .transition(.opacity)
                            .accessibilityHidden(react?.open != true)
                    }
                }
                .animation(.easeOut(duration: 0.12), value: barShown)
                .alignmentGuide(.leading) { outgoing ? $0[.trailing] : $0[.leading] }
                .alignmentGuide(.trailing) { outgoing ? $0[.trailing] : $0[.leading] }
            }
            .onHover { inside in
                hovering = inside
                if inside { install() } else if !owning && !swallowMomentum { remove() }
            }
            .onDisappear { remove() }
            .accessibilityAction(named: "Reply", onReply)
    }

    private var barShown: Bool { showsActions && swipe.offset == 0 }

    private func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            handle(event) ? nil : event
        }
    }

    private func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        if !event.momentumPhase.isEmpty {
            let swallow = swallowMomentum
            if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
                swallowMomentum = false
                if !hovering { remove() }
            }
            return swallow
        }
        // Mouse wheel events have no phase; leave them alone.
        guard !event.phase.isEmpty else { return false }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            swallowMomentum = false
            owning = hovering
            guard owning else { remove(); return false }
            swipe.begin()
        }
        // A gesture whose start this row didn't see (e.g. the row scrolled under the pointer) isn't ours.
        guard owning else { return false }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            owning = false
            let wasHorizontal = swipe.axis == .horizontal
            let fire = swipe.end() && event.phase.contains(.ended)
            swallowMomentum = wasHorizontal
            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.75)) {
                swipe = ReplySwipe()
            }
            if fire { onReply() }
            if !hovering && !swallowMomentum { remove() }
            return wasHorizontal
        }
        // With natural scrolling the deltas follow the finger; without it they're inverted.
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let wasArmed = swipe.armed
        let consumed = swipe.move(dx: event.scrollingDeltaX * sign,
                                  dy: event.scrollingDeltaY)
        if swipe.armed != wasArmed {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        return consumed
    }
}

struct OptionalSwipeToReply: ViewModifier {
    let outgoing: Bool
    let showsActions: Bool
    var react: MessageActionBar.React?
    let onReply: (() -> Void)?

    func body(content: Content) -> some View {
        if let onReply {
            content.modifier(SwipeToReply(outgoing: outgoing, showsActions: showsActions, react: react, onReply: onReply))
        } else {
            content
        }
    }
}

// MARK: - Reply bar

/// A view of its own, because only this reads the reply: the message list isn't lazy, so a reply that reached it built
/// every drawn bubble again, in the first frames of the bar's animation.
struct ReplyBarHost: View {
    let state: AppState
    let onCancel: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let target = state.currentReply {
            ReplyBar(target: target, onCancel: onCancel)
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .reportsContentHeight()
                .transition(.opacity)
        }
    }
}

extension AppState {
    /// Sets or clears the reply with the card animation. Here and not as `.animation(value:)` on the chat view, which
    /// would have to read the reply.
    func setReply(_ target: ReplyTarget?) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduceMotion ? nil : Motion.morph(reduceMotion: false)) { replyTarget = target }
    }
}

struct ReplyBar: View {
    let target: ReplyTarget
    let onCancel: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(.green)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(target.author)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(target.isOwn ? Color.green : SenderColor.color(for: target.author))
                    .lineLimit(1)
                Text(target.excerpt)
                    .font(.caption)
                    .foregroundStyle(Contrast.secondary(contrast))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(-10) // a larger target in the same room
            .help("Cancel reply (Esc)")
            .accessibilityLabel("Cancel reply")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .glassCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Replying to \(target.author): \(target.excerpt)"))
    }
}

/// Whether the chat list is being scrolled. Read only in event handlers: it isn't observed, so changing it
/// redraws nothing (an environment value made every row redraw at each scroll phase change).
@MainActor enum ChatScroll {
    static var isScrolling = false
}
