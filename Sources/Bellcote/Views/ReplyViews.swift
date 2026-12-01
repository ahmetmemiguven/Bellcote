import AppKit
import SwiftUI

// MARK: - Swipe to reply

/// Click-and-drag isn't used: it conflicts with text selection and dragging media to Finder. Scroll
/// events are watched only while the pointer is over this row; vertical scrolling goes to the list,
/// while a horizontally locked gesture and its momentum are swallowed.
struct SwipeToReply: ViewModifier {
    let outgoing: Bool
    let onReply: () -> Void

    @State private var swipe = ReplySwipe()
    @State private var hovering = false
    @State private var buttonHovered = false
    @State private var buttonVisible = false
    @State private var monitor: Any?
    @State private var owning = false
    @State private var swallowMomentum = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(x: swipe.offset)
            // The arrow and the button are built only while they show. Kept in the tree at opacity 0 they were two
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
            // An overlay, so the bubbles don't narrow. It stays while the pointer moves from the bubble to it
            // (hideButtonSoon waits for that).
            .overlay(alignment: outgoing ? .leading : .trailing) {
                if buttonVisible && swipe.offset == 0 {
                    Button(action: onReply) {
                        Image(systemName: "arrowshape.turn.up.left")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .help("Reply")
                    .padding(outgoing ? .trailing : .leading, 4)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        buttonHovered = inside
                        if !inside { hideButtonSoon() }
                    }
                    // Removed while under the pointer, it never reports the exit.
                    .onDisappear { buttonHovered = false }
                    .offset(x: outgoing ? -26 : 26)
                    .transition(.opacity)
                    .accessibilityHidden(true)
                }
            }
            .onHover { inside in
                hovering = inside
                // Rows sliding under a still pointer during a scroll don't show their button: each one would be
                // built and dropped again a moment later.
                if inside { buttonVisible = !ChatScroll.isScrolling; install() } else {
                    hideButtonSoon()
                    if !owning && !swallowMomentum { remove() }
                }
            }
            .animation(.easeOut(duration: 0.12), value: buttonVisible)
            .onDisappear { remove() }
            .accessibilityAction(named: "Reply", onReply)
    }

    private func hideButtonSoon() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            if !hovering && !buttonHovered { buttonVisible = false }
        }
    }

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
    let onReply: (() -> Void)?

    func body(content: Content) -> some View {
        if let onReply {
            content.modifier(SwipeToReply(outgoing: outgoing, onReply: onReply))
        } else {
            content
        }
    }
}

// MARK: - Reply bar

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
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("Cancel reply (Esc)")
            .accessibilityLabel("Cancel reply")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
        .contrastBorder(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Replying to \(target.author): \(target.excerpt)"))
    }
}

/// Whether the chat list is being scrolled. Read only in event handlers: it isn't observed, so changing it
/// redraws nothing (an environment value made every row redraw at each scroll phase change).
@MainActor enum ChatScroll {
    static var isScrolling = false
}
