import SwiftUI

// MARK: - Link confirmation card

/// Asks before a link from a message opens in the browser. Return opens it, Esc cancels.
struct LinkConfirmCard: View {
    let url: URL
    var isDefault = true
    let onCancel: () -> Void
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open this link?").fontWeight(.semibold)
                    Text(url.absoluteString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            } icon: {
                Image(systemName: "link")
            }
            .font(.callout)

            HStack(spacing: 8) {
                if let host = url.host() {
                    Text(host)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .buttonStyle(.glass)
                Button("Open", action: onOpen)
                    .keyboardShortcut(isDefault ? .defaultAction : nil)
                    .buttonStyle(.glassProminent)
                    .tint(.green)
            }
        }
        .padding(12)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18))
        .contrastBorder(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Link confirmation")
    }
}
