import Foundation
import UniformTypeIdentifiers

// MARK: - Drop plan

struct DropPlan: Equatable {
    /// Lower than WhatsApp's limit because files cross the bridge as base64 chunks.
    static let maxFileBytes: Int64 = 100 * 1024 * 1024
    static let maxTotalBytes: Int64 = 200 * 1024 * 1024
    /// WhatsApp accepts at most 30 media at once; documents use the same limit.
    static let maxFiles = 30

    enum Rejection: Equatable {
        case directory, unreadable, tooLarge, tooMany, totalTooLarge
    }

    var media: [URL] = []
    var documents: [URL] = []
    var asDocuments = false
    var rejected: [Rejected] = []

    struct Rejected: Equatable {
        let url: URL
        let reason: Rejection
    }

    var isEmpty: Bool { media.isEmpty && documents.isEmpty }
    var files: [URL] { media + documents }

    struct FileFacts {
        let isDirectory: Bool
        let size: Int64?
        let type: UTType?
    }

    static func facts(for url: URL) -> FileFacts {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentTypeKey])
        let readable = FileManager.default.isReadableFile(atPath: url.path)
        let bytes: Int? = values?.fileSize
        return FileFacts(isDirectory: values?.isDirectory ?? false,
                         size: readable ? bytes.map { Int64($0) } : nil,
                         type: values?.contentType ?? UTType(filenameExtension: url.pathExtension))
    }

    static func isMedia(_ type: UTType?) -> Bool {
        guard let type else { return false }
        return type.conforms(to: .image) || type.conforms(to: .movie) || type.conforms(to: .video)
    }

    static func make(_ urls: [URL], asDocuments: Bool = false,
                     facts: (URL) -> FileFacts = DropPlan.facts(for:)) -> DropPlan {
        var plan = DropPlan()
        plan.asDocuments = asDocuments
        var total: Int64 = 0
        var seen = Set<URL>()
        for url in urls where url.isFileURL {
            let key = url.standardizedFileURL
            guard seen.insert(key).inserted else { continue }
            let f = facts(url)
            if f.isDirectory { plan.rejected.append(Rejected(url: url, reason: .directory)); continue }
            guard let size = f.size else { plan.rejected.append(Rejected(url: url, reason: .unreadable)); continue }
            if size > maxFileBytes { plan.rejected.append(Rejected(url: url, reason: .tooLarge)); continue }
            if plan.media.count + plan.documents.count >= maxFiles { plan.rejected.append(Rejected(url: url, reason: .tooMany)); continue }
            if total + size > maxTotalBytes { plan.rejected.append(Rejected(url: url, reason: .totalTooLarge)); continue }
            total += size
            if !asDocuments && isMedia(f.type) { plan.media.append(url) } else { plan.documents.append(url) }
        }
        return plan
    }

    var rejectionSummary: String? {
        guard let first = rejected.first else { return nil }
        let reason: String
        switch first.reason {
        case .directory: reason = String(localized: "folders can't be sent")
        case .unreadable: reason = String(localized: "the file couldn't be read")
        case .tooLarge: reason = String(localized: "the file is larger than 100 MB")
        case .tooMany: reason = String(localized: "at most \(Self.maxFiles) files at a time")
        case .totalTooLarge: reason = String(localized: "the total size is over 200 MB")
        }
        let name = first.url.lastPathComponent
        if rejected.count == 1 {
            return String(localized: "\(name) wasn't sent: \(reason)", comment: "A dropped file was rejected: file name, then the reason.")
        }
        return String(localized: "\(rejected.count) files weren't sent (\(name): \(reason))", comment: "Dropped files were rejected: count, then the first file's name and reason.")
    }
}

// MARK: - Upload chunks

enum UploadChunks {
    static let size = 2 * 1024 * 1024

    static func ranges(total: Int, chunk: Int = size) -> [Range<Int>] {
        guard total > 0, chunk > 0 else { return [0..<0] }
        return stride(from: 0, to: total, by: chunk).map { $0..<min($0 + chunk, total) }
    }
}
