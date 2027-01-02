import AppKit
import QuickLookThumbnailing
import SwiftUI

// MARK: - Send confirmation card

struct SendConfirmCard: View {
    let pending: PendingSend
    let onCancel: () -> Void
    let onSend: () -> Void
    /// The drop overlay's glass, which shrinks into this card.
    var glassID: String?
    var glassNamespace: Namespace.ID?

    static let maxRows = 4

    var body: some View {
        let files = pending.plan.files
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(pending.chat).fontWeight(.semibold).lineLimit(1)
            } icon: {
                Image(systemName: "paperplane")
            }
            .font(.callout)
            .accessibilityLabel(String(localized: "To: \(pending.chat)"))

            VStack(spacing: 6) {
                ForEach(files.prefix(Self.maxRows), id: \.self) { url in
                    PendingFileRow(url: url)
                }
                if files.count > Self.maxRows {
                    Text(String(localized: "+\(files.count - Self.maxRows) more files"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if let notice = pending.plan.rejectionSummary {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                Text(Self.summary(for: pending.plan))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.glass)
                Button("Send", action: onSend)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.glassProminent)
                    .tint(.green)
            }
        }
        .padding(12)
        .glassCard()
        .modifier(SharedGlassID(id: glassID, namespace: glassNamespace))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Send confirmation")
    }

    static func summary(for plan: DropPlan, size: (URL) -> Int64? = PendingFileRow.byteCount) -> String {
        let total = plan.files.compactMap(size).reduce(0, +)
        var parts = [String(localized: "\(plan.files.count) files")]
        if total > 0 { parts.append(PendingFileRow.format(total)) }
        if plan.asDocuments { parts.append(String(localized: "sent as documents (original quality)")) }
        return parts.joined(separator: " · ")
    }
}

struct PendingFileRow: View {
    let url: URL
    @State private var thumbnail: NSImage?

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().scaledToFill()
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit()
                }
            }
            .frame(width: 36, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 1) {
                Text(url.lastPathComponent)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let bytes = Self.byteCount(url) {
                    Text(Self.format(bytes))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .task(id: url) { thumbnail = await Self.thumbnail(for: url) }
        .accessibilityElement(children: .combine)
    }

    static func byteCount(_ url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
    }

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func thumbnail(for url: URL) async -> NSImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 72, height: 72),
            scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }
}
