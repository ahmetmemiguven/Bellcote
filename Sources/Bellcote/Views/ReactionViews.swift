import SwiftUI

/// Puts a message's reactions right below its bubble. Not over its edge as in WhatsApp: the message list's glass
/// container draws the bubbles' glass on top of everything else.
struct ReactionBadge: ViewModifier {
    let msg: ChatMessage
    var onReact: ((String) -> Void)? = nil

    func body(content: Content) -> some View {
        if let reactions = msg.reactions {
            VStack(alignment: msg.outgoing ? .trailing : .leading, spacing: 3) {
                content
                Text(verbatim: reactions.label)
                    .font(.caption)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.12)))
                    .accessibilityElement()
                    .accessibilityLabel(AccessibilityText.reactions(reactions))
                    .messageMenu { if let onReact { ReactMenu(onReact: onReact) } }
                    .padding(.horizontal, 10)
            }
        } else {
            content
        }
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
