import AppKit
import SwiftUI

// MARK: - Bubble strip

/// The open chat comes first and is the chat's header: a glass capsule with its name and a close button.
/// The name is cut to `OpenChatTitle.limit` characters and shows in full while the pointer rests on it.
/// It stays at the left edge while the other chats scroll beside it.
struct BubbleStrip: View {
    let state: AppState
    var onClose: () -> Void
    var onSelect: (ChatSummary) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition(edge: .leading)
    @State private var capsuleWidth: CGFloat = 0
    @State private var nameExpanded = false
    @State private var expandTask: Task<Void, Never>?

    private static let margin: CGFloat = 10
    nonisolated private static let space = "chatStrip"

    private var morph: Animation { Motion.strip(reduceMotion: reduceMotion) }

    var body: some View {
        let items = state.stripItems
        let openID = items.first(where: \.isOpen)?.id
        ScrollView(.horizontal, showsIndicators: false) {
            ZStack(alignment: .leading) {
                // One glass for whichever chat is open, which only changes its width. A capsule per chat meant that
                // one glass faded out while another faded in, which flickered. It stays put while the chats scroll.
                if let open = items.first, open.isOpen {
                    StripCapsule(title: open.chat.title, expanded: nameExpanded, typing: state.openChatTyping)
                        .visualEffect { content, proxy in
                            let scrolled = proxy.frame(in: .named(Self.space)).minX - proxy.frame(in: .scrollView(axis: .horizontal)).minX
                            return content.offset(x: StripScroll.pinOffset(scrolled: scrolled))
                        }
                        .transition(.opacity)
                }
                row(items)
                    // With Reduce Motion nothing travels: the old strip crossfades into the new one.
                    .id(reduceMotion ? openID : nil)
                    .transition(.opacity)
            }
            .padding(.horizontal, Self.margin)
            .padding(.vertical, 6)
            .coordinateSpace(.named(Self.space))
            .animation(morph, value: openID)
            .animation(morph, value: nameExpanded)
        }
        // Chats slide under the + button instead of being cut in front of it, and fade as they do.
        .scrollClipDisabled()
        .scrollPosition($position)
        .onChange(of: openID) {
            expandTask?.cancel()
            nameExpanded = false
            withAnimation(reduceMotion ? nil : morph) { position.scrollTo(edge: .leading) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Chats")
    }

    /// Opens after a short rest, so the ✕ doesn't move away from a pointer on its way to it, and closes only when
    /// the pointer leaves the whole capsule.
    private func hoverName(_ inside: Bool) {
        expandTask?.cancel()
        guard inside else { return }
        expandTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { nameExpanded = true }
        }
    }

    private func row(_ items: [StripItem]) -> some View {
        let capsuleEnd = items.first?.isOpen == true ? Self.margin + capsuleWidth : nil
        return HStack(spacing: 8) {
            ForEach(items) { item in
                let isOpen = item.isOpen
                ChatBubble(item: item, badgeStyle: state.unreadBadgeStyle,
                           typing: isOpen ? state.openChatTyping : state.typing[item.chat.key],
                           nameExpanded: isOpen && nameExpanded,
                           onHoverName: { if isOpen { hoverName($0) } }, onClose: onClose, onSelect: { onSelect(item.chat) })
                    .onHover { inside in
                        guard isOpen, !inside else { return }
                        expandTask?.cancel()
                        nameExpanded = false
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if isOpen { capsuleWidth = $0 } }
                    .visualEffect { content, proxy in
                        let x = proxy.frame(in: .scrollView(axis: .horizontal)).minX
                        let scrolled = proxy.frame(in: .named(Self.space)).minX - x
                        return content
                            .offset(x: isOpen ? StripScroll.pinOffset(scrolled: scrolled) : 0)
                            .opacity(isOpen ? 1 : StripScroll.opacity(x: x, scrolled: scrolled, capsuleEnd: capsuleEnd)
                                * StripScroll.edgeOpacity(x: x, width: proxy.size.width,
                                                          visible: proxy.bounds(of: .scrollView(axis: .horizontal))?.width))
                    }
                    .zIndex(isOpen ? 1 : 0)
            }
        }
    }
}

/// How the strip's chats follow its horizontal scroll.
enum StripScroll {
    /// Keeps the open chat on its capsule, also when the strip is pulled past its start.
    nonisolated static func pinOffset(scrolled: CGFloat) -> CGFloat { scrolled }

    /// Another chat fades out as it scrolls under the capsule. Only as far as the strip is scrolled, so a chat
    /// that travels across the capsule on a switch stays visible.
    nonisolated static func opacity(x: CGFloat, scrolled: CGFloat, capsuleEnd: CGFloat?) -> Double {
        guard let capsuleEnd else { return 1 }
        let covered = min(capsuleEnd - x, scrolled)
        return Double(1 - min(max(covered / 24, 0), 1))
    }

    /// A chat fades out by as much of it as is past the strip's right end.
    nonisolated static func edgeOpacity(x: CGFloat, width: CGFloat, visible: CGFloat?) -> Double {
        guard let visible, width > 0 else { return 1 }
        return Double(1 - min(max((x + width - visible) / width, 0), 1))
    }
}

struct ChatBubble: View {
    let item: StripItem
    var badgeStyle: UnreadBadgeStyle = .count
    var typing: TypingStatus?
    var nameExpanded = false
    var onHoverName: (Bool) -> Void = { _ in }
    var onClose: () -> Void
    var onSelect: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var chat: ChatSummary { item.chat }

    var body: some View {
        let open = item.isOpen
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                HStack(spacing: 9) {
                    avatar
                    if open {
                        name.transition(Motion.nameReveal(reduceMotion: reduceMotion))
                    }
                }
                .contentShape(Rectangle())
                .onHover(perform: onHoverName)
                .help(item.shortcut.map { "\(chat.title) (\($0))" } ?? chat.title)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(chat.title)
                .accessibilityValue(AccessibilityText.bubbleValue(chat, shortcut: item.shortcut, typing: typing))
                .accessibilityAddTraits(open ? [.isButton, .isSelected, .isHeader] : .isButton)
                .accessibilityHint("Opens the chat")
                .accessibilityAction { onSelect() }
                if open {
                    closeButton.transition(Motion.nameReveal(reduceMotion: reduceMotion))
                }
            }
            .padding(.leading, open ? 6 : 0)
            .padding(.trailing, open ? 8 : 0)
            .padding(.vertical, open ? 6 : 0)
            if !open {
                Text(chat.shortName)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .frame(width: 54)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
        // One height for both forms, so a switch never moves the strip up or down.
        .frame(height: 62)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .animation(Motion.morph(reduceMotion: reduceMotion), value: typing)
    }

    private var name: some View { OpenChatName(title: chat.title, expanded: nameExpanded, typing: typing) }

    /// Closes the chat on WhatsApp Web too; the popover then opens without a chat until one is picked.
    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 40, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A larger target in the room of a 24 pt button.
        .padding(.horizontal, -8)
        .padding(.vertical, -12)
        .keyboardShortcut("w", modifiers: .command)
        .help(String(localized: "Close chat (⌘W)"))
        .accessibilityLabel(String(localized: "Close chat"))
    }

    private var avatar: some View {
        let size: CGFloat = item.isOpen ? 40 : 44
        return ZStack(alignment: .topTrailing) {
            AvatarView(chat: chat)
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(alignment: .bottomTrailing) {
                    // The capsule says it in words under the name.
                    if typing != nil && !item.isOpen {
                        TypingBadge()
                            .offset(x: 5, y: 3)
                            .transition(Motion.transition(reduceMotion: reduceMotion))
                    }
                }
                .animation(Motion.morph(reduceMotion: reduceMotion), value: typing)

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
    }
}

/// The open chat's glass. In its own container: the top bar's would draw this glass over the name.
/// It lays out an invisible copy of the open chat's contents, so its width goes straight from one chat's to the next.
private struct StripCapsule: View {
    let title: String
    let expanded: Bool
    let typing: TypingStatus?

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 9) {
                Color.clear.frame(width: 40, height: 40)
                OpenChatName(title: title, expanded: expanded, typing: typing)
            }
            Color.clear.frame(width: 24, height: 24)
        }
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .hidden()
        .background {
            GlassEffectContainer {
                Color.clear.bubbleSurface(.incoming, in: Capsule())
            }
            .contrastBorder(Capsule())
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

enum OpenChatTitle {
    static let limit = 13

    static func short(_ title: String) -> String {
        guard title.count > limit else { return title }
        return title.prefix(limit).trimmingCharacters(in: .whitespaces) + "…"
    }
}

private struct OpenChatName: View {
    let title: String
    let expanded: Bool
    let typing: TypingStatus?

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        MaxWidthLayout(maxWidth: expanded ? 270 : 190) {
            VStack(alignment: .leading, spacing: 1) {
                Text(expanded ? title : OpenChatTitle.short(title))
                    .font(.headline)
                    // A very long name takes a second line, in the place of the typing status.
                    .lineLimit(expanded ? 2 : 1)
                    .minimumScaleFactor(expanded ? 0.75 : 1)
                if let typing, !expanded {
                    Text(typing.label)
                        .font(.caption)
                        .foregroundStyle(Contrast.secondary(contrast))
                        .lineLimit(1)
                        .transition(Motion.transition(reduceMotion: reduceMotion))
                }
            }
        }
    }
}

/// Takes its content's own width up to a limit, also inside a horizontal scroll view (where `frame(maxWidth:)`
/// gets no width to limit).
private struct MaxWidthLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: maxWidth, height: proposal.height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                              proposal: ProposedViewSize(width: maxWidth, height: bounds.height))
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
