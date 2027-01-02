import SwiftUI

/// Puts a message's reactions right below its bubble. Not over its edge as in WhatsApp: the message list's glass
/// container draws the bubbles' glass on top of everything else.
struct ReactionBadge: ViewModifier {
    let msg: ChatMessage
    var onReact: ((String) -> Void)? = nil
    /// The emoji just picked in `ReactionPicker`, shown until WhatsApp Web reports the message's reactions.
    var pending: String? = nil
    /// While the picker is open the badge is folded into it.
    var hidden = false
    /// Shared with `ReactionPicker`, so the picker's glass shrinks into the badge.
    var glassID: Namespace.ID? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var label: String? { msg.reactions?.label ?? pending }

    func body(content: Content) -> some View {
        if let label, !hidden {
            VStack(alignment: msg.outgoing ? .trailing : .leading, spacing: 3) {
                content
                Text(verbatim: label)
                    .font(.caption)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .bubbleSurface(.incoming, in: Capsule())
                    .reactionGlassID(msg.id, in: reduceMotion ? nil : glassID)
                    .contrastBorder(Capsule())
                    .accessibilityElement()
                    .accessibilityLabel(msg.reactions.map(AccessibilityText.reactions) ?? label)
                    .messageMenu { if let onReact { ReactMenu(onReact: onReact) } }
                    .padding(.horizontal, 10)
            }
        } else {
            content
        }
    }
}

private extension View {
    @ViewBuilder func reactionGlassID(_ id: String, in namespace: Namespace.ID?) -> some View {
        if let namespace { glassEffectID("reaction-\(id)", in: namespace) } else { self }
    }
}

// MARK: Inline picker

/// The quick reactions in a glass capsule right below the bubble, where the reactions go. Built only while it shows: glass for every
/// row cost scrolling time. On a pick it shrinks into the `ReactionBadge` (same `glassEffectID`).
struct ReactionPicker: View {
    let msg: ChatMessage
    let glassID: Namespace.ID
    let onPick: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(MessageReactions.quick, id: \.self) { emoji in
                PickerEmoji(emoji: emoji) { onPick(emoji) }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .bubbleSurface(.incoming, in: Capsule())
        .reactionGlassID(msg.id, in: reduceMotion ? nil : glassID)
        .glassEffectTransition(Motion.glassTransition(reduceMotion: reduceMotion))
        .contrastBorder(Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("React"))
        .transition(.opacity)
    }
}

private struct PickerEmoji: View {
    let emoji: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Text(verbatim: emoji)
                .font(.system(size: 17))
                .frame(width: 28, height: 26)
                .scaleEffect(hovering && !reduceMotion ? 1.25 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        .accessibilityLabel(String(localized: "React with \(emoji)", comment: "VoiceOver action on a message; the argument is an emoji."))
    }
}

/// The same choices as VoiceOver actions.
struct ReactActions: View {
    let onReact: (String) -> Void

    var body: some View {
        ForEach(MessageReactions.quick, id: \.self) { emoji in
            Button(String(localized: "React with \(emoji)", comment: "VoiceOver action on a message; the argument is an emoji.")) {
                onReact(emoji)
            }
        }
    }
}

/// The React submenu of a message's right-click menu.
struct ReactMenu: View {
    let onReact: (String) -> Void

    var body: some View {
        Menu("React") {
            ForEach(MessageReactions.quick, id: \.self) { emoji in
                Button { onReact(emoji) } label: { Text(verbatim: emoji) }
            }
        }
    }
}
