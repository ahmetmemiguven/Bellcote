import SwiftUI

// MARK: - Search results

struct SearchResultsList: View {
    let items: [SearchResult]
    let selection: Int
    let status: SearchStatus
    var onOpen: (SearchResult) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    statusRow
                    // Offset as identity: a chat and a contact can share a name.
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        SearchResultRow(item: item, selected: index == selection)
                            .anchorPreference(key: SelectedRowKey.self, value: .bounds) { index == selection ? $0 : nil }
                            .id(index)
                            .onTapGesture { onOpen(item) }
                            .accessibilityAction { onOpen(item) }
                    }
                }
                // One glass shape behind all rows that slides to the selected one. Inside the rows, a shared
                // container drew it over the selected row's own text.
                .backgroundPreferenceValue(SelectedRowKey.self) { anchor in
                    GeometryReader { proxy in
                        if items.indices.contains(selection) {
                            SearchSelection(row: anchor.map { .init(index: selection, frame: proxy[$0]) })
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .reportsSearchHeight()
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .onChange(of: selection) {
                proxy.scrollTo(selection)
                // Focus stays in the search field, so announce the selected row to VoiceOver.
                if items.indices.contains(selection) {
                    announce(AccessibilityText.searchSelection(
                        title: items[selection].title, index: selection, count: items.count))
                }
            }
            .onChange(of: status) {
                if status == .done { announce(AccessibilityText.searchResults(count: items.count)) }
                if status == .failed { announce(String(localized: "Search failed")) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle()) // keep clicks from reaching the transparent web view below
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    @ViewBuilder private var statusRow: some View {
        switch status {
        case .loading:
            ProgressView().controlSize(.small).padding(.vertical, 12)
                .accessibilityLabel("Searching")
        case .failed:
            message(String(localized: "Search failed"))
        case .done where items.isEmpty:
            message(String(localized: "No results"))
        default:
            EmptyView()
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.vertical, 16)
    }
}

struct SearchResultRow: View {
    let item: SearchResult
    let selected: Bool

    @Environment(\.colorSchemeContrast) private var contrast

    private var subtitle: String {
        if !item.subtitle.isEmpty { return item.subtitle }
        return item.kind == .contact ? String(localized: "Contact") : ""
    }

    var body: some View {
        HStack(spacing: 10) {
            AvatarView(chat: ChatSummary(title: item.title, avatar: item.avatar, pinned: false, unread: 0))
                .frame(width: 34, height: 34)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Contrast.secondary(contrast))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .overlay {
            if selected && contrast == .increased {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.7), lineWidth: 1.5)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AccessibilityText.searchRow(title: item.title, subtitle: subtitle))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The selected row's frame, for the glass behind the list.
private struct SelectedRowKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// Tinted glass; a solid fill under Reduce Transparency.
private struct SearchSelection: View {
    /// Nil while the lazy list hasn't built the row: the glass waits at its last place and slides from there.
    let row: Row?

    struct Row: Equatable {
        let index: Int
        let frame: CGRect
    }

    @State private var lastRow: Row?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        let opacity = contrast == .increased ? 0.4 : 0.22
        ZStack(alignment: .topLeading) {
            if let place = row ?? lastRow {
                Color.clear
                    .background { if reduceTransparency { shape.fill(Color.green.opacity(opacity)) } }
                    .glassEffect(reduceTransparency ? .identity : .regular.tint(.green.opacity(opacity * 2)), in: shape)
                    .frame(width: place.frame.width, height: place.frame.height)
                    .offset(x: place.frame.minX, y: place.frame.minY)
                    // Only to another row: when the rows themselves move (the loading row), it stays on its row.
                    .animation(reduceMotion ? nil : Motion.morph(reduceMotion: false), value: place.index)
            }
        }
        .onChange(of: row, initial: true) { if let row { lastRow = row } }
        .accessibilityHidden(true)
    }
}
