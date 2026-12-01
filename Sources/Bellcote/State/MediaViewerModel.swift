import Foundation
import Observation
import UniformTypeIdentifiers

// MARK: - Media viewer model

struct ViewerItem: Identifiable, Equatable {
    let id: String
    let message: ChatMessage
    /// Empty from the album's 5th cell on (the bridge only gets thumbnails for the first four).
    let thumbKey: String
}

/// An album cell can turn out to be a video, so this looks at the file, not `MediaKind`.
enum ViewerContentKind: Equatable {
    case image, video

    static func of(_ url: URL) -> ViewerContentKind? {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return nil }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .audiovisualContent) { return .video }
        return nil
    }
}

enum ViewerLoad: Equatable {
    case loading
    case ready(URL, ViewerContentKind)
    case failed(String)
}

enum MediaGallery {
    /// The message ID behind an album cell ID: "<id>@<index>" → "<id>".
    static func messageID(of itemID: String) -> String {
        guard let at = itemID.lastIndex(of: "@"),
              !itemID[itemID.index(after: at)...].isEmpty,
              itemID[itemID.index(after: at)...].allSatisfy(\.isNumber) else { return itemID }
        return String(itemID[..<at])
    }

    /// The items the viewer pages through: only those of the clicked message. An album's cells,
    /// or just the photo or video itself; never other messages in the chat.
    static func items(for itemID: String, in messages: [ChatMessage]) -> [ViewerItem] {
        let owner = messageID(of: itemID)
        return items(from: messages.filter { $0.id == owner })
    }

    static func items(from messages: [ChatMessage]) -> [ViewerItem] {
        var items: [ViewerItem] = []
        for msg in messages {
            guard let media = msg.attachment else { continue }
            if media.isAlbum {
                for index in 0..<media.albumCount {
                    let cell = msg.albumCell(index)
                    items.append(ViewerItem(id: cell.id, message: cell,
                                            thumbKey: cell.attachment?.thumbKey ?? ""))
                }
            } else if media.kind == .photo || media.kind == .video {
                items.append(ViewerItem(id: msg.id, message: msg, thumbKey: media.thumbKey))
            }
        }
        return items
    }
}

enum MediaOpenRoute {
    static func toViewer(_ action: FileAction, kind: MediaKind, enabled: Bool) -> Bool {
        enabled && action == .open && (kind == .photo || kind == .video)
    }

    static func menuTitle(kind: MediaKind, inApp: Bool) -> String {
        kind == .video && !inApp ? String(localized: "Open in QuickTime") : String(localized: "Open", comment: "Context menu command that opens a photo, video or file.")
    }

    static func tileHelp(kind: MediaKind, inApp: Bool) -> String {
        guard kind == .video else { return String(localized: "Open photo") }
        return inApp ? String(localized: "Play video") : String(localized: "Play video in QuickTime")
    }
}

@MainActor @Observable final class MediaViewerModel {
    private(set) var items: [ViewerItem] = []
    private(set) var index = 0
    private(set) var chat: String?
    private(set) var load: ViewerLoad = .loading

    @ObservationIgnored private let loader: @MainActor (ViewerItem) async -> URL?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// Downloads run one at a time on the page; waiting this long while flipping keeps skipped items
    /// from clogging the queue.
    @ObservationIgnored private let settle: Duration

    init(settle: Duration = .milliseconds(150), loader: @escaping @MainActor (ViewerItem) async -> URL?) {
        self.settle = settle
        self.loader = loader
    }

    var isOpen: Bool { !items.isEmpty }
    var current: ViewerItem? { items.indices.contains(index) ? items[index] : nil }
    var position: String { items.count > 1 ? "\(index + 1)/\(items.count)" : "" }

    func open(messageID: String, messages: [ChatMessage], chat: String?) {
        let list = MediaGallery.items(for: messageID, in: messages)
        guard let found = list.firstIndex(where: { $0.id == messageID }) else { close(); return }
        self.chat = chat
        items = list
        show(found)
    }

    func next() {
        guard index + 1 < items.count else { return }
        show(index + 1, debounce: true)
    }

    func previous() {
        guard index > 0 else { return }
        show(index - 1, debounce: true)
    }

    func refresh(messages: [ChatMessage], chat: String?, loggedIn: Bool = true) {
        guard isOpen, let currentID = current?.id else { return }
        guard loggedIn, chat == self.chat else { close(); return }
        let list = MediaGallery.items(for: currentID, in: messages)
        // WhatsApp can drop old rows from the DOM; keep the last known list.
        guard let found = list.firstIndex(where: { $0.id == currentID }) else { return }
        items = list
        index = found
    }

    func close() {
        loadTask?.cancel()
        loadTask = nil
        items = []
        index = 0
        chat = nil
        load = .loading
    }

    static func failureText(for kind: MediaKind) -> String {
        kind == .video ? String(localized: "This video couldn't be opened in WhatsApp")
            : String(localized: "This photo couldn't be opened in WhatsApp")
    }

    private func show(_ newIndex: Int, debounce: Bool = false) {
        index = newIndex
        load = .loading
        loadTask?.cancel()
        guard let item = current else { return }
        let wait = debounce ? settle : .zero
        loadTask = Task { [weak self, loader] in
            if wait > .zero {
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled else { return }
            }
            let url = await loader(item)
            guard let self, self.current?.id == item.id, !Task.isCancelled else { return }
            if let url, let kind = ViewerContentKind.of(url) {
                self.load = .ready(url, kind)
            } else {
                self.load = .failed(Self.failureText(for: item.message.attachment?.kind ?? .photo))
            }
        }
    }
}
