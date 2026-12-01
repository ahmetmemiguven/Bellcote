import SwiftUI

// MARK: - Chat header

struct ChatHeader: View {
    let title: String
    let chat: ChatSummary?

    private var avatarChat: ChatSummary {
        chat ?? ChatSummary(title: title, avatar: "", pinned: false, unread: 0)
    }

    var body: some View {
        HStack(spacing: 10) {
            AvatarView(chat: avatarChat)
                .frame(width: 28, height: 28)
                .clipShape(Circle())
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isHeader)
    }
}
