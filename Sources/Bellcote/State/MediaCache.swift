import Foundation

/// `~/Library/Caches/<bundle ID>/Media/<message>/<WhatsApp's file name>`. One folder per message keeps
/// WhatsApp's name, which shows in QuickTime, Save and drag and drop. File operations must stay off
/// the main thread (callers use `Task.detached`).
struct MediaCache: Sendable {
    static let maxBytes: Int64 = 1 << 30 // 1 GB
    static let maxAge: TimeInterval = 7 * 24 * 3600

    let root: URL

    static let shared = MediaCache(root: FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(AppIdentity.bundleID, isDirectory: true)
        .appendingPathComponent("Media", isDirectory: true))

    /// Drops WhatsApp's ordinal suffixes like "#3" (the page's `data-id` has none).
    static func folderName(for messageID: String) -> String {
        var id = messageID
        if let hash = id.lastIndex(of: "#"), id[id.index(after: hash)...].allSatisfy(\.isNumber) {
            id = String(id[..<hash])
        }
        let safe = String(id.unicodeScalars.map { scalar -> Character in
            let c = Character(scalar)
            return (c.isASCII && (c.isLetter || c.isNumber)) || c == "-" || c == "_" ? c : "_"
        })
        return String(safe.prefix(160))
    }

    static func safeFileName(_ name: String, fallback: String) -> String {
        var s = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix(".") { s.removeFirst() }
        return s.isEmpty ? fallback : String(s.prefix(200))
    }

    func folder(for messageID: String) -> URL {
        root.appendingPathComponent(Self.folderName(for: messageID), isDirectory: true)
    }

    func prepareTarget(for messageID: String, suggestedName: String) -> URL? {
        let dir = folder(for: messageID)
        let fm = FileManager.default
        try? fm.removeItem(at: dir)
        do { try fm.createDirectory(at: dir, withIntermediateDirectories: true) } catch { return nil }
        return dir.appendingPathComponent(Self.safeFileName(suggestedName, fallback: String(localized: "WhatsApp media", comment: "File name for a downloaded attachment that has no name.")))
    }

    /// A non-empty file can still be incomplete: if the app quit mid-download, a half video counted
    /// as cached and opened broken in QuickTime.
    static let completeMarker = ".complete"

    @discardableResult
    func markComplete(_ file: URL) -> Bool {
        let marker = file.deletingLastPathComponent().appendingPathComponent(Self.completeMarker)
        return FileManager.default.createFile(atPath: marker.path, contents: Data())
    }

    func existing(for messageID: String) -> URL? {
        let fm = FileManager.default
        let dir = folder(for: messageID)
        guard fm.fileExists(atPath: dir.appendingPathComponent(Self.completeMarker).path),
              let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return nil }
        for name in names where !name.hasPrefix(".") {
            let url = dir.appendingPathComponent(name)
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size > 0 else { continue }
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: dir.path)
            return url
        }
        return nil
    }

    struct Entry: Equatable {
        let url: URL
        let bytes: Int64
        let used: Date
    }

    static func pruneList(_ entries: [Entry], now: Date, maxBytes: Int64 = maxBytes,
                          maxAge: TimeInterval = maxAge, keep: URL? = nil) -> [URL] {
        var remove: [URL] = []
        var live: [Entry] = []
        for e in entries {
            if e.url != keep && now.timeIntervalSince(e.used) > maxAge { remove.append(e.url) } else { live.append(e) }
        }
        var total = live.reduce(Int64(0)) { $0 + $1.bytes }
        for e in live.sorted(by: { $0.used < $1.used }) where total > maxBytes && e.url != keep {
            remove.append(e.url)
            total -= e.bytes
        }
        return remove
    }

    func prune(keep: URL? = nil, now: Date = Date()) {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey],
                                                     options: [.skipsHiddenFiles]) else { return }
        let entries = dirs.map { dir -> Entry in
            let used = (try? dir.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return Entry(url: dir, bytes: Self.size(of: dir), used: used)
        }
        for url in Self.pruneList(entries, now: now, keep: keep) { try? fm.removeItem(at: url) }
    }

    func remove(_ messageID: String) {
        guard !Self.folderName(for: messageID).isEmpty else { return }
        try? FileManager.default.removeItem(at: folder(for: messageID))
    }

    func clear() {
        try? FileManager.default.removeItem(at: root)
    }

    /// Removes every message's folder but those named in `keys` (`folderName`).
    func clear(except keys: Set<String>) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { return }
        for name in names where !keys.contains(name) {
            try? fm.removeItem(at: root.appendingPathComponent(name))
        }
    }

    var bytes: Int64 { Self.size(of: root) }

    private static func size(of dir: URL) -> Int64 {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: dir, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in walker {
            let v = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
            total += Int64(v?.totalFileAllocatedSize ?? v?.fileSize ?? 0)
        }
        return total
    }
}
