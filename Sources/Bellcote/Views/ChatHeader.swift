import SwiftUI

// MARK: - Chat header

struct ChatHeader: View {
    let state: AppState
    let title: String
    let chat: ChatSummary?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var avatarChat: ChatSummary {
        chat ?? ChatSummary(title: title, avatar: "", pinned: false, unread: 0)
    }

    var body: some View {
        let typing = state.currentTyping
        let character = state.animationCharacter
        HStack(spacing: 10) {
            AvatarView(chat: avatarChat)
                .frame(width: 28, height: 28)
                .clipShape(Circle())
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
            // Beside the name, not under it: a second line would resize the popover each time.
            if let typing {
                Text(typing.label)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 90, alignment: .leading)
                    .transition(Motion.transition(character, reduceMotion: reduceMotion))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .animation(Motion.morph(character, reduceMotion: reduceMotion), value: typing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(typing?.label ?? "")
        .accessibilityAddTraits(.isHeader)
    }
}
