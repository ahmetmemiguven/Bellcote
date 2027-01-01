import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Media messages

struct MediaMessageRow: View {
    let msg: ChatMessage
    let attachment: MessageMedia
    let showSender: Bool
    let store: MediaStore
    var outgoingGlass: Glass = .regular.tint(.green.opacity(0.35))
    var onAction: (FileAction) -> Void = { _ in }
    var saveTitle: String = SaveFolder.menuTitle(for: SaveFolder.downloads)
    var opensInApp = false
    var loadFile: MediaFileLoader? = nil
    var onReply: (() -> Void)? = nil
    var onReact: ((String) -> Void)? = nil
    var onCellAction: ((Int, FileAction) -> Void)? = nil
    /// Loads the next part of a caption WhatsApp Web cut.
    var readMore: () async -> String? = { nil }
    /// Loads the whole caption.
    var readAll: () async -> String? = { nil }

    private var caption: String {
        msg.media ? "" : msg.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        HStack(spacing: 0) {
            if msg.outgoing { Spacer(minLength: 48) }
            VStack(alignment: msg.outgoing ? .trailing : .leading, spacing: 4) {
                if showSender {
                    Text(msg.sender)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SenderColor.color(for: msg.sender))
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                }
                content
                if !caption.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(MessageLinks.attributed(caption))
                            .font(.body)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        if msg.truncated { ReadMoreButton(load: readMore) }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .glassEffect(msg.outgoing ? outgoingGlass : .regular,
                                 in: RoundedRectangle(cornerRadius: 16))
                    .messageMenu {
                        if let onReply { Button("Reply", action: onReply) }
                        if let onReact { ReactMenu(onReact: onReact) }
                        MessageTextItems(text: caption, truncated: msg.truncated, readAll: readAll)
                    }
                }
            }
            .modifier(OptionalSwipeToReply(outgoing: msg.outgoing, onReply: onReply))
            .modifier(ReactionBadge(msg: msg, onReact: onReact))
            if !msg.outgoing { Spacer(minLength: 48) }
        }
    }

    @ViewBuilder private var content: some View {
        switch attachment.kind {
        case .photo where attachment.isAlbum:
            AlbumTile(msg: msg, attachment: attachment, store: store, saveTitle: saveTitle,
                      onCellAction: onCellAction ?? { _, action in onAction(action) },
                      onReply: onReply, onReact: onReact)
        case .photo, .video:
            PhotoTile(msg: msg, attachment: attachment, image: store.thumbnail(attachment.thumbKey),
                      fetching: store.isFetching(messageID: msg.id), opensInApp: opensInApp)
                .onTapGesture { onAction(.open) }
                .modifier(TileHoverActions(saveTitle: saveTitle, onAction: onAction))
                .messageMenu { MediaContextMenu(kind: attachment.kind, saveTitle: saveTitle, onAction: onAction,
                                                onReply: onReply, onReact: onReact, opensInApp: opensInApp) }
                .mediaDraggable(kind: attachment.kind, store: store, load: loadFile)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onAction(.open) }
                .accessibilityAction(named: Text(saveTitle)) { onAction(.save) }
                .accessibilityAction(named: "Show in Finder") { onAction(.reveal) }
                .accessibilityActions { if let onReact { ReactActions(onReact: onReact) } }
        case .sticker:
            StickerTile(msg: msg, image: store.thumbnail(attachment.thumbKey))
                .messageMenu {
                    if let onReply { Button("Reply", action: onReply) }
                    if let onReact { ReactMenu(onReact: onReact) }
                }
                .accessibilityActions { if let onReact { ReactActions(onReact: onReact) } }
        default:
            FileCard(msg: msg, attachment: attachment,
                     preview: store.thumbnail(attachment.thumbKey),
                     downloading: store.downloading.contains(attachment.fileName),
                     outgoingGlass: outgoingGlass,
                     onAction: onAction)
                .messageMenu { MediaContextMenu(kind: .document, saveTitle: saveTitle, onAction: onAction, onReply: onReply, onReact: onReact) }
                .mediaDraggable(kind: .document, store: store, load: loadFile)
                .accessibilityActions { if let onReact { ReactActions(onReact: onReact) } }
        }
    }
}

// MARK: Time and ticks pill

struct MetaPill: View {
    enum Style { case dark, glass }
    let msg: ChatMessage
    var style: Style = .dark

    var body: some View {
        let label = HStack(spacing: 3) {
            Text(msg.time)
            if msg.outgoing { StatusIcon(status: msg.status) }
        }
        .font(.caption2.weight(.medium))
        .fixedSize()
        .padding(.horizontal, 7)
        .padding(.vertical, 3)

        switch style {
        case .dark:
            label
                .foregroundStyle(.white)
                .background(Capsule().fill(.black.opacity(0.45)))
        case .glass:
            label
                .foregroundStyle(.primary)
                .glassEffect(.regular, in: Capsule())
        }
    }
}

// MARK: Album

struct AlbumTile: View {
    let msg: ChatMessage
    let attachment: MessageMedia
    let store: MediaStore
    var saveTitle: String = SaveFolder.menuTitle(for: SaveFolder.downloads)
    let onCellAction: (Int, FileAction) -> Void
    var onReply: (() -> Void)? = nil
    var onReact: ((String) -> Void)? = nil

    static let side: CGFloat = (PhotoTile.maxWidth - 3) / 2

    private var cells: [String] { Array(attachment.albumThumbs.prefix(4)) }
    private var overflow: Int { max(0, attachment.albumCount - cells.count) }

    var body: some View {
        // Not lazy: lazy stacks in the chat list locked up on height estimates.
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            ForEach(Array(stride(from: 0, to: cells.count, by: 2)), id: \.self) { start in
                GridRow {
                    cell(index: start, key: cells[start])
                    if start + 1 < cells.count { cell(index: start + 1, key: cells[start + 1]) }
                }
            }
        }
        .frame(width: PhotoTile.maxWidth)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .bottomTrailing) {
            MetaPill(msg: msg).padding(6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(attachment.label)
    }

    private func cell(index: Int, key: String) -> some View {
        let isLast = index == cells.count - 1 && overflow > 0
        let fetching = store.isFetching(messageID: msg.albumCell(index).id)
        return ZStack {
            if let image = store.thumbnail(key) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: Self.side, height: Self.side)
                    .clipped()
            } else {
                Rectangle().fill(.clear)
                    .frame(width: Self.side, height: Self.side)
                    .glassEffect(.regular, in: Rectangle())
                    .overlay {
                        Image(systemName: "photo")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(.secondary)
                    }
            }
            if isLast {
                Rectangle().fill(.black.opacity(0.45))
                Text(verbatim: "+\(overflow)")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
            }
            if fetching {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(.black.opacity(0.45)))
            }
        }
        .frame(width: Self.side, height: Self.side)
        .contentShape(Rectangle())
        .onTapGesture { onCellAction(index, .open) }
        .messageMenu {
            MediaContextMenu(kind: .photo, saveTitle: saveTitle,
                             onAction: { onCellAction(index, $0) }, onReply: onReply, onReact: onReact)
        }
        .help(isLast ? String(localized: "Open photo (+\(overflow) more in WhatsApp)") : String(localized: "Open photo"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Photo \(index + 1) of \(attachment.albumCount)"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onCellAction(index, .open) }
        .accessibilityAction(named: Text(saveTitle)) { onCellAction(index, .save) }
        .accessibilityAction(named: "Show in Finder") { onCellAction(index, .reveal) }
        .accessibilityActions { if let onReact { ReactActions(onReact: onReact) } }
    }
}

// MARK: Photo and video

struct PhotoTile: View {
    let msg: ChatMessage
    let attachment: MessageMedia
    let image: NSImage?
    var fetching = false
    var opensInApp = false

    static let maxWidth: CGFloat = 230
    static let heightRange: ClosedRange<CGFloat> = 110...280

    static func size(for image: NSImage?) -> CGSize {
        guard let image, image.size.width > 0, image.size.height > 0 else {
            return CGSize(width: maxWidth, height: 160)
        }
        let h = maxWidth * image.size.height / image.size.width
        return CGSize(width: maxWidth, height: min(max(h, heightRange.lowerBound), heightRange.upperBound))
    }

    var body: some View {
        let size = Self.size(for: image)
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                Rectangle().fill(.clear)
                    .frame(width: size.width, height: size.height)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        Image(systemName: attachment.symbol)
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(.secondary)
                    }
            }
            if fetching {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(.black.opacity(0.45)))
                    .transition(.opacity)
            } else if attachment.kind == .video {
                Image(systemName: "play.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(.black.opacity(0.45)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .bottomTrailing) {
            MetaPill(msg: msg).padding(6)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .animation(.easeOut(duration: 0.15), value: fetching)
        .help(MediaOpenRoute.tileHelp(kind: attachment.kind, inApp: opensInApp))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(attachment.label), \(msg.time)"))
        .accessibilityValue(fetching ? String(localized: "Downloading") : "")
    }
}

struct TileHoverActions: ViewModifier {
    let saveTitle: String
    let onAction: (FileAction) -> Void
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if hovering {
                    HStack(spacing: 4) {
                        Button { onAction(.save) } label: {
                            Image(systemName: "arrow.down").frame(width: 14, height: 14)
                        }
                        .help(saveTitle)
                        .accessibilityLabel(saveTitle)
                        Button { onAction(.reveal) } label: {
                            Image(systemName: "folder").frame(width: 14, height: 14)
                        }
                        .help("Show in Finder")
                        .accessibilityLabel("Show in Finder")
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.small)
                    .padding(6)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .onHover { hovering = $0 && !ChatScroll.isScrolling }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

// MARK: Sticker

struct StickerTile: View {
    let msg: ChatMessage
    let image: NSImage?
    static let side: CGFloat = 128

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Image(systemName: "face.smiling")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .overlay(alignment: msg.outgoing ? .bottomTrailing : .bottomLeading) {
            MetaPill(msg: msg, style: .glass).offset(y: 6)
        }
        .padding(.bottom, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Sticker, \(msg.time)"))
    }
}

// MARK: File card

struct FileCard: View {
    let msg: ChatMessage
    let attachment: MessageMedia
    let preview: NSImage?
    let downloading: Bool
    var outgoingGlass: Glass = .regular.tint(.green.opacity(0.35))
    var onAction: (FileAction) -> Void

    @State private var hovering = false

    static let maxWidth: CGFloat = 260

    private var name: String { attachment.fileName.isEmpty ? String(localized: "Document") : attachment.fileName }

    private var icon: NSImage { Self.icon(forExtension: (attachment.fileName as NSString).pathExtension) }

    /// One image per file type: a new NSImage on every redraw made SwiftUI treat the icon as changed.
    @MainActor private static var icons: [String: NSImage] = [:]

    @MainActor static func icon(forExtension ext: String) -> NSImage {
        let key = ext.lowercased()
        if let cached = icons[key] { return cached }
        let image = NSWorkspace.shared.icon(for: UTType(filenameExtension: key) ?? .data)
        icons[key] = image
        return image
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let preview {
                Image(nsImage: preview)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 110)
                    .frame(maxWidth: .infinity)
                    .clipped()
            }
            HStack(alignment: .center, spacing: 10) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.callout.weight(.medium))
                        .lineLimit(2)
                        .truncationMode(.middle)
                    HStack(spacing: 6) {
                        if !attachment.detailLine.isEmpty {
                            Text(attachment.detailLine).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text(msg.time)
                        if msg.outgoing { StatusIcon(status: msg.status) }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                actions
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: Self.maxWidth)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .glassEffect(msg.outgoing ? outgoingGlass : .regular,
                     in: RoundedRectangle(cornerRadius: 16))
        .contentShape(RoundedRectangle(cornerRadius: 16))
        .onHover { hovering = $0 && !ChatScroll.isScrolling }
        .onTapGesture(count: 2) { onAction(.open) }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.easeOut(duration: 0.15), value: downloading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(name), \(attachment.detailLine), \(msg.time)"))
        .accessibilityAction(named: "Open") { onAction(.open) }
        .accessibilityAction(named: "Show in Finder") { onAction(.reveal) }
    }

    @ViewBuilder private var actions: some View {
        if downloading {
            ProgressView().controlSize(.small).frame(width: 28)
        } else if hovering {
            HStack(spacing: 4) {
                Button { onAction(.open) } label: {
                    Image(systemName: "arrow.up.forward").frame(width: 14, height: 14)
                }
                .help("Open")
                Button { onAction(.reveal) } label: {
                    Image(systemName: "folder").frame(width: 14, height: 14)
                }
                .help("Show in Finder")
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.small)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }
}

// MARK: - Upload status pill

struct UploadStatusPill: View {
    let status: MediaStore.UploadStatus

    var body: some View {
        switch status {
        case .idle:
            EmptyView()
        case .sending(let count):
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text(String(localized: "Sending \(count) files…"))
            }
            .pill()
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .lineLimit(2)
                .pill()
        }
    }
}

private extension View {
    func pill() -> some View {
        font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .glassEffect(.regular, in: Capsule())
    }
}
