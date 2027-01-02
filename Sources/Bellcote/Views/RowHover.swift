import SwiftUI

/// Only one message shows its hover buttons at a time. When the pointer moves fast, AppKit can skip a row's exit
/// event; the next row to show its buttons then takes them from the one before.
@MainActor final class HoverOwner {
    static let messages = HoverOwner()

    private var owner: UUID?
    private var end: (() -> Void)?

    func claim(_ id: UUID, end: @escaping () -> Void) {
        let previous = owner == id ? nil : self.end
        owner = id
        self.end = end
        previous?()
    }

    func release(_ id: UUID) {
        guard owner == id else { return }
        owner = nil
        end = nil
    }
}

/// Turns `shown` on once the pointer has rested here for a moment, and off as soon as it leaves. Rows the pointer
/// only crosses change no state: building and dropping glass for each of them froze the list. A row that slides
/// under the pointer waits until the scroll ends.
private struct HoverDwell: ViewModifier {
    @Binding var shown: Bool
    let owner: HoverOwner?
    let waitsForScroll: Bool
    // Neither is read in `body`, so changing them redraws nothing.
    @State private var wait: Task<Void, Never>?
    @State private var id = UUID()

    static let delay: Duration = .milliseconds(70)

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                wait?.cancel()
                guard inside else { end(); return }
                wait = Task { @MainActor in
                    repeat {
                        try? await Task.sleep(for: Self.delay)
                        if Task.isCancelled { return }
                    } while waitsForScroll && ChatScroll.isScrolling
                    owner?.claim(id) { shown = false }
                    if !shown { shown = true }
                }
            }
            .onDisappear {
                wait?.cancel()
                end()
            }
    }

    private func end() {
        owner?.release(id)
        if shown { shown = false }
    }
}

extension View {
    func hoverDwell(_ shown: Binding<Bool>, owner: HoverOwner? = nil, waitsForScroll: Bool = true) -> some View {
        modifier(HoverDwell(shown: shown, owner: owner, waitsForScroll: waitsForScroll))
    }
}

/// Reply and React in one capsule beside a bubble, so neither covers the other.
struct MessageActionBar: View {
    struct React {
        let open: Bool
        let toggle: () -> Void
    }

    let onReply: () -> Void
    var react: React?

    var body: some View {
        HStack(spacing: 0) {
            button("arrowshape.turn.up.left", String(localized: "Reply"), action: onReply)
            if let react {
                button(react.open ? "xmark" : "face.smiling",
                       react.open ? String(localized: "Close") : String(localized: "React"), action: react.toggle)
            }
        }
        .glassEffect(.regular, in: Capsule())
        .contrastBorder(Capsule())
    }

    private func button(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// A message's place in the list, at its own side, with everything hovering it offers: the action bar, the reaction
/// picker and its reactions below it. The same for text and media.
struct MessageRowActions<Content: View>: View {
    let msg: ChatMessage
    let onReply: (() -> Void)?
    let onReact: ((String) -> Void)?
    @ViewBuilder let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var reactionGlass
    @State private var hovering = false
    @State private var pickerOpen = false
    @State private var pending: String?
    @State private var closing: Task<Void, Never>?

    private static var closeDelay: Duration { .milliseconds(600) }

    /// Room for the action bar beside the widest bubble (4 + 2 × 24), so it stays inside the row.
    private static var sideRoom: CGFloat { 52 }

    private var morph: Animation { Motion.morph(reduceMotion: reduceMotion) }

    private var react: MessageActionBar.React? {
        guard onReact != nil else { return nil }
        return .init(open: pickerOpen) { withAnimation(morph) { pickerOpen.toggle() } }
    }

    var body: some View {
        HStack(spacing: 0) {
            if msg.outgoing { Spacer(minLength: Self.sideRoom) }
            VStack(alignment: msg.outgoing ? .trailing : .leading, spacing: 4) {
                content
                    .modifier(OptionalSwipeToReply(outgoing: msg.outgoing, showsActions: hovering || pickerOpen,
                                                   react: react, onReply: onReply))
                    .modifier(ReactionBadge(msg: msg, onReact: onReact, pending: pending, hidden: pickerOpen,
                                            glassID: reactionGlass))
                if pickerOpen {
                    ReactionPicker(msg: msg, glassID: reactionGlass, onPick: pick)
                        .padding(.horizontal, 4)
                }
            }
            if !msg.outgoing { Spacer(minLength: Self.sideRoom) }
        }
        .contentShape(Rectangle())
        .hoverDwell($hovering, owner: .messages)
        .onChange(of: hovering) { _, inside in
            closing?.cancel()
            guard !inside, pickerOpen else { return }
            // Opening the picker can move the row under the pointer, and the way to it can leave the row for a
            // moment: close only when the pointer stays away.
            closing = Task { @MainActor in
                try? await Task.sleep(for: Self.closeDelay)
                if !Task.isCancelled { withAnimation(morph) { pickerOpen = false } }
            }
        }
        .onDisappear { closing?.cancel() }
        .onChange(of: msg.reactions) { pending = nil }
        .task(id: pending) {
            // WhatsApp Web may not report the reaction (or it toggled one off): stop showing the guess.
            guard pending != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { pending = nil }
        }
    }

    /// The picker folds into the badge under the bubble, which shows the emoji until WhatsApp Web confirms it.
    private func pick(_ emoji: String) {
        withAnimation(morph) {
            if msg.reactions == nil { pending = emoji }
            pickerOpen = false
        }
        onReact?(emoji)
    }
}
