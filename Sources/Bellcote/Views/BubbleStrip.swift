import AppKit
import SwiftUI

// MARK: - Bubble strip

struct BubbleStrip: View {
    let state: AppState
    var onSelect: (ChatSummary) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(state.stripChats.enumerated()), id: \.element.id) { index, chat in
                    let shortcut = KeyboardNav.shortcutLabel(forIndex: index)
                    let selected = chat.key == state.currentKey
                    let typing = state.typing[chat.key]
                    ChatBubble(chat: chat, selected: selected, badgeStyle: state.unreadBadgeStyle,
                               typing: typing != nil, character: state.animationCharacter)
                        .onTapGesture { onSelect(chat) }
                        .help(shortcut.map { "\(chat.title) (\($0))" } ?? chat.title)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(chat.title)
                        .accessibilityValue(AccessibilityText.bubbleValue(chat, shortcut: shortcut, typing: typing))
                        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                        .accessibilityHint("Opens the chat")
                        .accessibilityAction { onSelect(chat) }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Chats")
    }
}

struct ChatBubble: View {
    let chat: ChatSummary
    let selected: Bool
    var badgeStyle: UnreadBadgeStyle = .count
    var typing = false
    var character: AnimationCharacter = .b

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 3) {
            ZStack(alignment: .topTrailing) {
                AvatarView(chat: chat)
                    .frame(width: 44, height: 44)
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .stroke(selected ? Contrast.selectionRing(contrast) : Color.clear,
                                    lineWidth: contrast == .increased ? 3.5 : 2.5)
                            .padding(-3)
                    )
                    .overlay(alignment: .bottomTrailing) {
                        if typing {
                            TypingBadge(character: character)
                                .offset(x: 5, y: 3)
                                .transition(Motion.transition(character, reduceMotion: reduceMotion))
                        }
                    }
                    .animation(Motion.morph(character, reduceMotion: reduceMotion), value: typing)

                if let badge = badgeStyle.badgeText(unread: chat.unread) {
                    if badge.isEmpty {
                        Circle()
                            .fill(Contrast.badgeFill(contrast))
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 1))
                            .contrastBorder(Circle())
                            .offset(x: 2, y: -1)
                            .accessibilityLabel("Unread messages")
                    } else {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Contrast.badgeFill(contrast)))
                            .contrastBorder(Capsule())
                            .offset(x: 6, y: -4)
                    }
                } else if chat.pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(Contrast.secondary(contrast))
                        .offset(x: 4, y: -2)
                }
            }
            Text(chat.shortName)
                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .frame(width: 54)
        }
        .padding(.top, 4)
        .contentShape(Rectangle())
    }
}

struct AvatarView: View {
    let chat: ChatSummary

    var body: some View {
        if let image = AvatarCache.image(fromDataURL: chat.avatar) {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        ZStack {
            Circle().fill(Color.gray.opacity(0.4))
            Text(chat.initials)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
        }
    }
}

enum AvatarCache {
    private static var cache: [String: NSImage] = [:]

    static func image(fromDataURL s: String) -> NSImage? {
        guard s.hasPrefix("data:") else { return nil }
        if let hit = cache[s] { return hit }
        guard let comma = s.firstIndex(of: ","),
              let data = Data(base64Encoded: String(s[s.index(after: comma)...])),
              let image = NSImage(data: data) else { return nil }
        if cache.count > 200 { cache.removeAll() }
        cache[s] = image
        return image
    }

    /// Avatars decode again from their data URLs on the next draw.
    static func removeAll() { cache.removeAll() }
}
