import Foundation

// MARK: - Message media

enum MediaKind: String, Equatable, CaseIterable {
    case photo, video, sticker, document, audio, other

    var hasOwnLayout: Bool {
        switch self {
        case .photo, .video, .sticker, .document: return true
        case .audio, .other: return false
        }
    }
}

/// The thumbnail arrives in a separate "thumb" message and lives in `MediaStore`, so message
/// updates don't compare large data.
struct MessageMedia: Equatable {
    let kind: MediaKind
    let fileName: String
    let fileSize: String
    let thumbKey: String
    var albumThumbs: [String] = []
    var albumCount: Int = 0
    /// Length of a voice message in seconds, as WhatsApp shows it; 0 when unknown.
    var duration: TimeInterval = 0

    var isAlbum: Bool { albumCount > 1 && !albumThumbs.isEmpty }

    init(kind: MediaKind, fileName: String = "", fileSize: String = "", thumbKey: String = "",
         albumThumbs: [String] = [], albumCount: Int = 0, duration: TimeInterval = 0) {
        self.kind = kind
        self.fileName = fileName
        self.fileSize = fileSize
        self.thumbKey = thumbKey
        self.albumThumbs = albumThumbs
        self.albumCount = albumCount
        self.duration = duration
    }

    func albumCell(_ index: Int) -> MessageMedia {
        MessageMedia(kind: .photo, thumbKey: index < albumThumbs.count ? albumThumbs[index] : "")
    }

    static func parse(_ d: [String: Any]) -> MessageMedia? {
        guard let raw = d["mediaKind"] as? String, let kind = MediaKind(rawValue: raw) else { return nil }
        return MessageMedia(kind: kind,
                            fileName: (d["fileName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                            fileSize: (d["fileSize"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                            thumbKey: d["thumb"] as? String ?? "",
                            albumThumbs: d["albumThumbs"] as? [String] ?? [],
                            albumCount: (d["albumCount"] as? NSNumber)?.intValue ?? 0,
                            duration: max(0, (d["duration"] as? NSNumber)?.doubleValue ?? 0))
    }

    var typeLabel: String { Self.typeLabel(for: fileName) }

    static func typeLabel(for name: String) -> String {
        let ext = (name as NSString).pathExtension
        guard !ext.isEmpty, ext.count <= 5, ext.allSatisfy({ $0.isLetter || $0.isNumber }) else { return "" }
        return ext.uppercased()
    }

    var detailLine: String {
        let type = typeLabel
        if fileSize.isEmpty { return type }
        if type.isEmpty || fileSize.localizedCaseInsensitiveContains(type) { return fileSize }
        return "\(fileSize) · \(type)"
    }

    var label: String {
        switch kind {
        case .photo: return albumCount > 1 ? String(localized: "\(albumCount) photos") : String(localized: "Photo")
        case .video: return String(localized: "Video")
        case .sticker: return String(localized: "Sticker")
        case .document: return fileName.isEmpty ? String(localized: "Document") : fileName
        case .audio: return String(localized: "Voice message")
        case .other: return String(localized: "Media")
        }
    }

    var symbol: String {
        switch kind {
        case .photo: return "photo"
        case .video: return "play.rectangle"
        case .sticker: return "face.smiling"
        case .document: return "doc"
        case .audio: return "waveform"
        case .other: return "paperclip"
        }
    }
}
