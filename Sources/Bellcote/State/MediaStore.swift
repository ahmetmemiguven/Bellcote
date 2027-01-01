import AppKit
import ImageIO
import Observation

@MainActor @Observable final class MediaStore {
    static let maxThumbnails = 120

    enum UploadStatus: Equatable {
        case idle
        case sending(count: Int)
        case failed(String)

        var isSending: Bool {
            if case .sending = self { return true }
            return false
        }
    }

    private(set) var thumbnails: [String: NSImage] = [:]
    @ObservationIgnored private var thumbnailOrder: [String] = []

    private(set) var localFiles: [String: URL] = [:]
    private(set) var downloading: Set<String> = []
    private(set) var fetching: Set<String> = []
    private(set) var draggingOut = false
    var upload: UploadStatus = .idle
    var pendingSend: PendingSend?
    /// A link clicked in a message, waiting for the user to confirm it opens.
    var pendingLink: URL?

    func thumbnail(_ key: String) -> NSImage? {
        key.isEmpty ? nil : thumbnails[key]
    }

    @ObservationIgnored private var decoding: Set<String> = []
    @ObservationIgnored private var generation = 0

    func addThumbnail(key: String, dataURL: String) {
        guard !key.isEmpty, thumbnails[key] == nil,
              let image = Self.image(fromDataURL: dataURL) else { return }
        insert(image, for: key)
    }

    /// Decodes off the main thread and adds on the main thread, so opening a photo-heavy chat doesn't
    /// stall the popover and SwiftUI doesn't decode while drawing.
    func enqueueThumbnail(key: String, dataURL: String) {
        guard !key.isEmpty, thumbnails[key] == nil, !decoding.contains(key) else { return }
        decoding.insert(key)
        let token = generation
        Task.detached(priority: .userInitiated) { [weak self] in
            let decoded = Self.decodedImage(fromDataURL: dataURL)
            await MainActor.run {
                guard let self, self.generation == token else { return }
                self.decoding.remove(key)
                guard let decoded, self.thumbnails[key] == nil else { return }
                self.insert(NSImage(cgImage: decoded.image, size: decoded.size), for: key)
            }
        }
    }

    private func insert(_ image: NSImage, for key: String) {
        thumbnails[key] = image
        thumbnailOrder.append(key)
        while thumbnailOrder.count > Self.maxThumbnails {
            thumbnails[thumbnailOrder.removeFirst()] = nil
        }
    }

    nonisolated static func image(fromDataURL s: String) -> NSImage? {
        guard let data = data(fromDataURL: s) else { return nil }
        return NSImage(data: data)
    }

    nonisolated static func data(fromDataURL s: String) -> Data? {
        guard s.hasPrefix("data:image/"), let comma = s.firstIndex(of: ","),
              s[..<comma].hasSuffix(";base64") else { return nil }
        return Data(base64Encoded: String(s[s.index(after: comma)...]))
    }

    struct DecodedImage: @unchecked Sendable {
        let image: CGImage
        let size: NSSize
    }

    /// Decodes the pixels into memory right away (`ShouldCacheImmediately`), so no JPEG is decoded
    /// on the main thread while drawing.
    nonisolated static func decodedImage(fromDataURL s: String) -> DecodedImage? {
        guard let data = data(fromDataURL: s),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(
                source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        return DecodedImage(image: image, size: NSSize(width: image.width, height: image.height))
    }

    /// A saved document that is still there. One whose volume doesn't answer is forgotten, so it is downloaded
    /// again and the next click doesn't wait for that volume too.
    func localFile(named name: String, within limit: Duration = .seconds(8), // an external disk may have to spin up
                   exists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) async -> URL? {
        guard !name.isEmpty, let url = localFiles[name] else { return nil }
        let path = url.path
        guard let found = await SystemCall.run(within: limit, { exists(path) }) else {
            localFiles = localFiles.filter { $0.value != url }
            return nil
        }
        return found ? url : nil
    }

    func register(_ url: URL, as name: String? = nil) {
        let key = name ?? url.lastPathComponent
        guard !key.isEmpty else { return }
        localFiles[key] = url
    }

    func setDownloading(_ name: String, _ on: Bool) {
        if on { downloading.insert(name) } else { downloading.remove(name) }
    }

    func setFetching(_ key: String, _ on: Bool) {
        if on { fetching.insert(key) } else { fetching.remove(key) }
    }

    func isFetching(messageID: String) -> Bool {
        fetching.contains(MediaCache.folderName(for: messageID))
    }

    func beginDragOut() {
        guard !draggingOut else { return }
        draggingOut = true
        Task { @MainActor [weak self] in
            while NSEvent.pressedMouseButtons & 1 != 0 {
                try? await Task.sleep(for: .milliseconds(200))
            }
            // The drop is handled just after the mouse is released; wait a little longer.
            try? await Task.sleep(for: .milliseconds(500))
            self?.draggingOut = false
        }
    }

    /// Drops the confirmation card, along with the temporary files of images pasted into it.
    func cancelPendingSend() {
        if let pendingSend { PastedImageFiles.shared.discard(pendingSend.plan.files) }
        pendingSend = nil
    }

    func reset() {
        generation += 1
        decoding = []
        thumbnails = [:]
        thumbnailOrder = []
        localFiles = [:]
        downloading = []
        fetching = []
        upload = .idle
        cancelPendingSend()
    }
}

struct PendingSend: Equatable, Identifiable {
    let id = UUID()
    let plan: DropPlan
    /// The bridge needs an exact title match.
    let chat: String
    let chatKey: String?

    func isStale(current: String?, currentKey: String?) -> Bool {
        current != chat || (chatKey != nil && currentKey != nil && chatKey != currentKey)
    }
}
