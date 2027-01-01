import AppKit
import ImageIO
import UniformTypeIdentifiers

/// What ⌘V in the compose box sends as files. `nil` from `read` means an ordinary text paste.
enum PastedContent: Equatable {
    case files([URL])
    case images([PastedImage])

    /// Files copied in Finder win over the names Finder adds as text. Text wins over an image, because
    /// Office apps add a picture of the text they copy. An image's own address is not text: browsers add it.
    /// A cell that holds only an address looks the same, but its HTML has no image in it.
    static func read(_ pasteboard: NSPasteboard) -> PastedContent? {
        let files = pasteboard.readObjects(forClasses: [NSURL.self],
                                           options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty { return .files(files) }
        if let text = pasteboard.string(forType: .string) {
            if !isPlaceholderOrAddress(text) { return nil }
            if let html = pasteboard.string(forType: .html),
               html.range(of: "<img", options: .caseInsensitive) == nil { return nil }
        }
        let images = (pasteboard.pasteboardItems ?? []).compactMap(PastedImage.init(item:))
        return images.isEmpty ? nil : .images(images)
    }

    static func isPlaceholderOrAddress(_ text: String) -> Bool {
        // U+FFFC stands for the picture itself in rich text.
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FFFC}")))
        if text.isEmpty { return true }
        guard text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return false }
        return ["http://", "https://", "data:image/", "blob:"].contains { text.lowercased().hasPrefix($0) }
    }
}

struct PastedImage: Equatable, Sendable {
    let data: Data
    let type: UTType

    /// Sent as they are, best first. Anything else (TIFF from most Mac apps) becomes a PNG.
    private static let sentAsIs: [UTType] = [.gif, .png, .jpeg]

    init(data: Data, type: UTType) {
        self.data = data
        self.type = type
    }

    init?(item: NSPasteboardItem) {
        let offered = item.types.compactMap { UTType($0.rawValue) }.filter { $0.conforms(to: .image) }
        for type in Self.sentAsIs.filter(offered.contains) + offered {
            // Some apps offer a format ImageIO can't read (SVG) before one it can.
            if let data = item.data(forType: NSPasteboard.PasteboardType(type.identifier)),
               Self.source(data) != nil {
                self.init(data: data, type: type)
                return
            }
        }
        return nil
    }

    private static func source(_ data: Data) -> CGImageSource? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }
        return source
    }

    /// The file's bytes and extension; `nil` when the data isn't an image ImageIO can read.
    func encoded() -> (data: Data, fileExtension: String)? {
        guard let source = Self.source(data) else { return nil }
        if Self.sentAsIs.contains(type), let ext = type.preferredFilenameExtension { return (data, ext) }
        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImageFromSource(destination, source, 0, nil)
        return CGImageDestinationFinalize(destination) ? (png as Data, "png") : nil
    }
}

/// Temporary files for pasted images, which the send path needs as files. Each goes once it is sent or
/// cancelled; `clear` at launch and at logout takes whatever a crash or a quit left behind.
struct PastedImageFiles: Sendable {
    let root: URL

    static let shared = PastedImageFiles(root: FileManager.default.temporaryDirectory
        .appendingPathComponent("Bellcote-pasted", isDirectory: true))

    /// One folder per image, so several can share the readable name.
    func write(_ images: [PastedImage], name: String) -> [URL] {
        images.compactMap { image in
            guard let file = image.encoded() else { return nil }
            let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let url = folder.appendingPathComponent(name).appendingPathExtension(file.fileExtension)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try file.data.write(to: url)
                return url
            } catch {
                try? FileManager.default.removeItem(at: folder)
                return nil
            }
        }
    }

    /// Deletes the pasted images among `urls`; the user's own files are left alone.
    func discard(_ urls: [URL]) {
        let rootPath = root.standardizedFileURL.path
        for folder in urls.map({ $0.deletingLastPathComponent().standardizedFileURL })
        where folder.deletingLastPathComponent().path == rootPath {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    func clear() { try? FileManager.default.removeItem(at: root) }
}
