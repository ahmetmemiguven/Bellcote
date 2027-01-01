import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Drag to Finder

/// Downloads on drop if needed (file promise; Finder waits). Hands out a copy, so the cached file stays put.
typealias MediaFileLoader = @Sendable () async -> URL?

struct MediaDragFailed: Error {}

private func sentFile(_ load: MediaFileLoader) async throws -> SentTransferredFile {
    guard let url = await load() else { throw MediaDragFailed() }
    return SentTransferredFile(url, allowAccessingOriginalFile: false)
}

struct VideoDragItem: Transferable {
    let load: MediaFileLoader
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .movie) { try await sentFile($0.load) }
    }
}

struct ImageDragItem: Transferable {
    let load: MediaFileLoader
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .image) { try await sentFile($0.load) }
    }
}

struct FileDragItem: Transferable {
    let load: MediaFileLoader
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { try await sentFile($0.load) }
    }
}

extension View {
    @ViewBuilder func mediaDraggable(kind: MediaKind, store: MediaStore, load: MediaFileLoader?) -> some View {
        if let load {
            switch kind {
            case .video: draggable({ () -> VideoDragItem in store.beginDragOut(); return VideoDragItem(load: load) }())
            case .photo: draggable({ () -> ImageDragItem in store.beginDragOut(); return ImageDragItem(load: load) }())
            case .document: draggable({ () -> FileDragItem in store.beginDragOut(); return FileDragItem(load: load) }())
            default: self
            }
        } else {
            self
        }
    }
}

// MARK: - Context menu

struct MediaContextMenu: View {
    let kind: MediaKind
    var saveTitle: String = SaveFolder.menuTitle(for: SaveFolder.downloads)
    let onAction: (FileAction) -> Void
    var onReply: (() -> Void)? = nil
    var onReact: ((String) -> Void)? = nil
    var opensInApp = false

    var body: some View {
        if let onReply { Button("Reply", action: onReply) }
        if let onReact { ReactMenu(onReact: onReact) }
        if onReply != nil || onReact != nil { Divider() }
        Button(MediaOpenRoute.menuTitle(kind: kind, inApp: opensInApp)) { onAction(.open) }
        if kind != .document {
            Button(saveTitle) { onAction(.save) }
        }
        Button("Save As…") { onAction(.saveAs) }
        Divider()
        Button("Show in Finder") { onAction(.reveal) }
    }
}
