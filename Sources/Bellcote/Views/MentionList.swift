import SwiftUI

/// Group members matching the "@query" being typed, shown above the composer.
/// ↑/↓ move the highlight, Return or Tab picks, Esc closes (handled by the composer).
struct MentionList: View {
    let names: [String]
    let selection: Int
    let onPick: (String) -> Void

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(names.enumerated()), id: \.element) { index, name in
                Button { onPick(name) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "at")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Contrast.secondary(contrast))
                        Text(name)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .background(index == selection ? Color.accentColor.opacity(0.22) : .clear,
                                in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(index == selection ? .isSelected : [])
                .accessibilityHint("Mentions this person in the message")
            }
        }
        .padding(4)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
        .contrastBorder(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Group members")
    }
}
