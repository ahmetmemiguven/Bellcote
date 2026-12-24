import AppKit
import UniformTypeIdentifiers
import WebKit
import os

private let mediaLog = Logger(subsystem: AppIdentity.bundleID, category: "media")

enum FileAction: Equatable {
    case open
    case openExternally
    case save
    case saveAs
    case reveal
}

/// A timeout and the download result can race; the second call is ignored.
final class Once<T> {
    private var body: ((T) -> Void)?
    init(_ body: @escaping (T) -> Void) { self.body = body }
    func callAsFunction(_ value: T) {
        let b = body
        body = nil
        b?(value)
    }
}

struct PendingFileAction {
    let name: String
    let started: Date
    let completion: Once<URL?>
}

struct PendingMediaFetch {
    let token: UUID
    let messageID: String
    var target: URL?
    let completion: Once<URL?>
}

// MARK: - Media

extension WebController {
    func sendFiles(_ plan: DropPlan, to title: String) async {
        guard state.accessPolicy.allowsChatActions else { return }
        #if DEBUG
        if let demo {
            demo.sendFiles(plan, to: title)
            media.upload = plan.rejectionSummary.map { .failed($0) } ?? .idle
            state.focusRequest += 1
            return
        }
        #endif
        media.upload = .sending(count: plan.files.count)
        await closeLeftoverRecorder()
        // A quote left in the compose box must not stick to the files; if it can't be cleared, nothing is sent.
        var failure: String? = await clearReply() ? nil : "stale-quote"
        for (group, asDocument) in [(plan.media, false), (plan.documents, true)] where !group.isEmpty && failure == nil {
            let outcome = await sendGroup(group, to: title, asDocument: asDocument)
            mediaLog.notice("sendFiles: \(outcome, privacy: .public) (\(group.count) files)")
            guard outcome == "ok" else { failure = outcome; break }
            for url in group { media.register(url) }
        }
        if let failure {
            NSSound.beep()
            media.upload = .failed(Self.uploadMessage(for: failure))
        } else if let notice = plan.rejectionSummary {
            media.upload = .failed(notice)
        } else {
            media.upload = .idle
        }
        state.focusRequest += 1
    }

    private func sendGroup(_ urls: [URL], to title: String, asDocument: Bool) async -> String {
        var ids: [String] = []
        func fail(_ why: String) async -> String {
            _ = await evaluate("return window.__wbMedia ? window.__wbMedia.discard(ids) : false;", ["ids": ids])
            return why
        }
        for url in urls {
            let id = UUID().uuidString
            let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? ""
            let began = await evaluate(
                "return window.__wbMedia ? window.__wbMedia.begin(id, name, type) : false;",
                ["id": id, "name": url.lastPathComponent, "type": type])
            guard began as? Bool == true else { return await fail("no-bridge") }
            ids.append(id)
            guard let data = await Self.read(url) else { return await fail("unreadable") }
            for range in UploadChunks.ranges(total: data.count) {
                let chunk = data.subdata(in: range).base64EncodedString()
                let ok = await evaluate("return window.__wbMedia ? window.__wbMedia.append(id, chunk) : false;",
                                        ["id": id, "chunk": chunk])
                guard ok as? Bool == true else { return await fail("append-failed") }
            }
        }
        let result = await evaluate(
            "return window.__wbMedia ? await window.__wbMedia.send(title, ids, asDocument) : 'no-bridge';",
            ["title": title, "ids": ids, "asDocument": asDocument])
        return result as? String ?? "error"
    }

    private nonisolated static func read(_ url: URL) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            try? Data(contentsOf: url, options: .mappedIfSafe)
        }.value
    }

    /// The script appends details to some outcomes ("no-preview input:no-attach,drop,paste"). Details go
    /// to the log only; the user message is chosen by the first word.
    nonisolated static func uploadMessage(for outcome: String) -> String {
        switch outcome.split(separator: " ").first.map(String.init) ?? outcome {
        case "wrong-chat": return String(localized: "The chat changed, so the files weren't sent")
        case "no-preview", "preview-busy": return String(localized: "WhatsApp's send screen didn't open")
        case "not-sent": return String(localized: "Sending didn't finish")
        case "unreadable": return String(localized: "Couldn't read the file")
        default: return String(localized: "Couldn't send the files")
        }
    }

    func evaluate(_ body: String, _ arguments: [String: Any]) async -> Any? {
        guard let webView else { return nil }
        return await withCheckedContinuation { continuation in
            webView.callAsyncJavaScript(body, arguments: arguments, in: nil, in: .page) { result in
                if case .success(let value) = result { continuation.resume(returning: value) }
                else { continuation.resume(returning: nil) }
            }
        }
    }

    // MARK: Open, Save, Save As, Show in Finder

    func perform(_ action: FileAction, on message: ChatMessage) {
        guard let attachment = message.attachment else { return }
        if let openInViewer,
           MediaOpenRoute.toViewer(action, kind: attachment.kind, enabled: state.opensMediaInApp),
           openInViewer(message) {
            return
        }
        mediaLog.notice("media: \(String(describing: action), privacy: .public) requested (\(attachment.kind.rawValue, privacy: .public))")
        Task { @MainActor in
            guard let url = await localFile(for: message.id, attachment: attachment) else {
                mediaLog.error("media: could not get the file (\(attachment.kind.rawValue, privacy: .public))")
                NSSound.beep()
                media.upload = .failed(Self.fetchFailureMessage(for: attachment.kind))
                return
            }
            mediaLog.notice("media: file ready, performing \(String(describing: action), privacy: .public)")
            switch action {
            case .open, .openExternally:
                Self.open(url, kind: attachment.kind)
            case .save:
                if attachment.kind == .document { Self.reveal(url); return }
                if let saved = await Self.copy(url, to: state.saveFolder) { Self.announceDownload(saved) }
            case .saveAs:
                Self.saveAs(url, startingIn: state.saveFolder)
            case .reveal:
                if attachment.kind == .document { Self.reveal(url); return }
                if let saved = await Self.copy(url, to: state.saveFolder) {
                    Self.announceDownload(saved)
                    Self.reveal(saved)
                }
            }
        }
    }

    func localFile(for messageID: String, attachment: MessageMedia) async -> URL? {
        #if DEBUG
        if let demo { return demo.localFile(for: attachment) }
        #endif
        switch attachment.kind {
        case .photo, .video, .audio:
            return await cachedMedia(messageID: messageID, kind: attachment.kind)
        case .document:
            return await downloadDocument(messageID: messageID, name: attachment.fileName)
        default:
            return nil
        }
    }

    /// The player for the open chat's voice messages.
    func makeVoicePlayer() -> VoicePlayer {
        let voice = VoicePlayer()
        voice.mayPlay = { [weak self] in self?.recorder.isActive != true }
        voice.onStart = { [weak self] id in
            guard let self, let msg = self.state.messages.first(where: { $0.id == id }), !msg.outgoing else { return }
            Task {
                let outcome = await self.evaluate(
                    "return window.__wbMedia ? await window.__wbMedia.voicePlayed(id) : 'no-bridge';", ["id": id])
                mediaLog.notice("voice: played, page says \(outcome as? String ?? "error", privacy: .public)")
            }
        }
        voice.onAbandon = { [weak self] in
            Task { _ = await self?.evaluate("return window.__wbMedia ? window.__wbMedia.abandonVoice() : false;", [:]) }
        }
        voice.onFailure = { [weak self] id, broken in
            NSSound.beep()
            // Otherwise the next try would get the same file from the cache.
            if broken { MediaCache.shared.remove(id) }
            self?.media.upload = .failed(Self.fetchFailureMessage(for: .audio))
        }
        return voice
    }

    nonisolated static func fetchFailureMessage(for kind: MediaKind) -> String {
        switch kind {
        case .video: return String(localized: "Couldn't download the video")
        case .photo: return String(localized: "Couldn't download the photo")
        case .audio: return String(localized: "Couldn't load the voice message")
        default: return String(localized: "Couldn't download the file")
        }
    }

    // MARK: Photo and video cache

    private func cachedMedia(messageID: String, kind: MediaKind) async -> URL? {
        let key = MediaCache.folderName(for: messageID)
        guard !key.isEmpty else { return nil }
        if let running = mediaFetches[key] { return await running.value }
        if let hit = await Task.detached(priority: .userInitiated, operation: {
            MediaCache.shared.existing(for: messageID)
        }).value {
            mediaLog.notice("media: found in cache")
            return hit
        }
        if let running = mediaFetches[key] { return await running.value }

        mediaLog.notice("media: not in cache, downloading from WhatsApp")
        let previous = mediaChain
        let task = Task { @MainActor [weak self] () -> URL? in
            _ = await previous?.value
            guard let self,
                  let url = await self.fetchMediaNow(messageID: messageID, kind: kind) else { return nil }
            _ = await Task.detached(priority: .userInitiated) { MediaCache.shared.markComplete(url) }.value
            return url
        }
        mediaFetches[key] = task
        mediaChain = task
        media.setFetching(key, true)
        let url = await task.value
        mediaFetches[key] = nil
        media.setFetching(key, false)
        if let url {
            let keep = url.deletingLastPathComponent()
            Task.detached(priority: .utility) { MediaCache.shared.prune(keep: keep) }
        }
        return url
    }

    private func fetchMediaNow(messageID: String, kind: MediaKind) async -> URL? {
        let token = UUID()
        let url: URL? = await withCheckedContinuation { continuation in
            let done = Once<URL?> { continuation.resume(returning: $0) }
            pendingMediaFetch = PendingMediaFetch(token: token, messageID: messageID, target: nil, completion: done)
            Task { @MainActor [weak self] in
                guard let self else { done(nil); return }
                let result = await self.evaluate(
                    "return window.__wbMedia ? await window.__wbMedia.fetchMedia(id, kind, '') : 'no-bridge';",
                    ["id": messageID, "kind": kind.rawValue])
                // Path 1: the page read the file from the viewer; pull it in chunks and write it to the cache.
                if let d = result as? [String: Any], d["ok"] as? String == "blob", let held = d["token"] as? String {
                    let size = (d["size"] as? NSNumber)?.intValue ?? 0
                    let mime = d["type"] as? String ?? ""
                    mediaLog.notice("media: reading from the viewer (\(size) bytes, \(mime, privacy: .public))")
                    let url = await self.pullHeld(held, size: size, mime: mime, messageID: messageID, kind: kind, fetch: token)
                    self.finishMediaFetch(token, url)
                    return
                }
                // Path 2: Download was pressed; the file arrives as a WKDownload.
                let outcome = result as? String ?? "error"
                mediaLog.notice("media: page result \(outcome, privacy: .public)")
                guard outcome.hasPrefix("ok") else { self.finishMediaFetch(token, nil); return }
                try? await Task.sleep(for: .seconds(20))
                if let p = self.pendingMediaFetch, p.token == token, p.target == nil {
                    mediaLog.error("media: pressed the button but the download did not start within 20 s")
                    self.finishMediaFetch(token, nil)
                }
            }
            // Large videos can take long, but the spinner must not spin forever.
            DispatchQueue.main.asyncAfter(deadline: .now() + 600) { [weak self] in
                self?.finishMediaFetch(token, nil)
            }
        }
        return url
    }

    private func pullHeld(_ held: String, size: Int, mime: String, messageID: String,
                          kind: MediaKind, fetch token: UUID) async -> URL? {
        func release() async {
            _ = await evaluate("return window.__wbMedia ? window.__wbMedia.releaseHeld(t) : false;", ["t": held])
        }
        let name = Self.cacheFileName(kind: kind, mime: mime, date: Date())
        guard size > 0, let target = await Task.detached(priority: .userInitiated, operation: {
            MediaCache.shared.prepareTarget(for: messageID, suggestedName: name)
        }).value else { await release(); return nil }
        if var p = pendingMediaFetch, p.token == token { p.target = target; pendingMediaFetch = p }
        guard FileManager.default.createFile(atPath: target.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: target) else { await release(); return nil }
        defer { try? handle.close() }
        let chunk = 1 << 20
        var offset = 0
        while offset < size {
            guard pendingMediaFetch?.token == token else { await release(); return nil }
            guard let b64 = await evaluate(
                "return window.__wbMedia ? await window.__wbMedia.readHeld(t, o, n) : null;",
                ["t": held, "o": offset, "n": chunk]) as? String, !b64.isEmpty else {
                mediaLog.error("media: could not read chunk (\(offset) / \(size))")
                await release(); return nil
            }
            let ok = await Task.detached(priority: .userInitiated) { () -> Int in
                guard let data = Data(base64Encoded: b64) else { return 0 }
                do { try handle.write(contentsOf: data) } catch { return 0 }
                return data.count
            }.value
            guard ok > 0 else { await release(); return nil }
            offset += ok
        }
        await release()
        if !Quarantine.mark(target) { mediaLog.error("media: could not set the quarantine flag") }
        mediaLog.notice("media: written to cache (\(offset) bytes)")
        return target
    }

    nonisolated static func cacheFileName(kind: MediaKind, mime: String, date: Date) -> String {
        // A voice message can be "audio/ogg; codecs=opus"; UTType knows only the part before the ";".
        let bare = mime.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        let (label, fallback) = switch kind {
        case .video: ("WhatsApp Video", "mp4")
        case .audio: ("WhatsApp Audio", "ogg")
        default: ("WhatsApp Image", "jpeg")
        }
        let ext = UTType(mimeType: bare)?.preferredFilenameExtension ?? fallback
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "\(label) \(f.string(from: date)).\(ext)"
    }

    private func finishMediaFetch(_ token: UUID, _ url: URL?) {
        guard let p = pendingMediaFetch, p.token == token else { return }
        pendingMediaFetch = nil
        if url == nil, let target = p.target {
            let dir = target.deletingLastPathComponent()
            Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: dir) }
        }
        p.completion(url)
    }

    /// Called from `download(_:decideDestinationUsing:…)`. While a document is also awaited, only an
    /// image or video download goes to the cache.
    func mediaDownloadTarget(response: URLResponse, suggestedFilename: String) -> URL? {
        guard var pending = pendingMediaFetch, pending.target == nil else { return nil }
        let mime = response.mimeType ?? ""
        let type = UTType(filenameExtension: (suggestedFilename as NSString).pathExtension)
        let visual = mime.hasPrefix("video/") || mime.hasPrefix("image/") ||
            type?.conforms(to: .movie) == true || type?.conforms(to: .image) == true
        guard visual || pendingFileAction == nil else { return nil }
        guard let target = MediaCache.shared.prepareTarget(for: pending.messageID,
                                                            suggestedName: suggestedFilename) else { return nil }
        pending.target = target
        pendingMediaFetch = pending
        mediaLog.notice("media: download started (\(mime, privacy: .public))")
        return target
    }

    func pruneMediaCache() {
        Task.detached(priority: .utility) { MediaCache.shared.prune() }
    }

    func clearMediaCache() {
        Task.detached(priority: .utility) { MediaCache.shared.clear() }
    }

    // MARK: Documents: save folder

    /// Documents download one at a time; a second click on the same document awaits the first. Which
    /// request a download belongs to is known only because a single document is awaited (see `downloadDidFinish`).
    private func downloadDocument(messageID: String, name: String) async -> URL? {
        if let url = media.localFile(named: name) { return url }
        let key = messageID.isEmpty ? name : messageID
        media.setDownloading(name, true)
        let url = await documentFetches.run(key) { [weak self] () -> URL? in
            guard let self else { return nil }
            if let url = self.media.localFile(named: name) { return url }
            return await self.downloadDocumentNow(messageID: messageID, name: name)
        }
        media.setDownloading(name, false)
        return url
    }

    private func downloadDocumentNow(messageID: String, name: String) async -> URL? {
        let url: URL? = await withCheckedContinuation { continuation in
            let done = Once<URL?> { continuation.resume(returning: $0) }
            pendingFileAction = PendingFileAction(name: name, started: Date(), completion: done)
            webView?.callAsyncJavaScript(
                "return window.__wbMedia ? window.__wbMedia.download(id, name) : 'no-bridge';",
                arguments: ["id": messageID, "name": name], in: nil, in: .page
            ) { [weak self] result in
                var outcome = "error"
                if case .success(let value) = result, let s = value as? String { outcome = s }
                mediaLog.notice("download: \(outcome, privacy: .public)")
                guard !outcome.hasPrefix("ok") else { return } // "ok", "ok name", "ok icon"
                DispatchQueue.main.async { self?.finishDocument(nil) }
            }
            // If the download never starts, the spinner must not spin forever.
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
                guard let self, self.pendingFileAction?.completion === done else { return }
                self.finishDocument(nil)
            }
        }
        return url
    }

    private func finishDocument(_ url: URL?) {
        guard let pending = pendingFileAction else { return }
        pendingFileAction = nil
        pending.completion(url)
    }

    // MARK: File operations

    nonisolated static func open(_ url: URL, kind: MediaKind) {
        DispatchQueue.main.async {
            let ws = NSWorkspace.shared
            guard kind == .video,
                  let player = ws.urlForApplication(withBundleIdentifier: "com.apple.QuickTimePlayerX") else {
                ws.open(url)
                return
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            ws.open([url], withApplicationAt: player, configuration: config) { _, error in
                if let error { mediaLog.error("media: QuickTime could not open it: \(error.localizedDescription, privacy: .public)") }
                // If QuickTime can't open it (unsupported format), try the default app.
                if error != nil { DispatchQueue.main.async { _ = NSWorkspace.shared.open(url) } }
            }
        }
    }

    nonisolated static func reveal(_ url: URL) {
        DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    nonisolated static func uniqueURL(in dir: URL, name: String) -> URL {
        var target = dir.appendingPathComponent(name)
        let base = target.deletingPathExtension().lastPathComponent
        let ext = target.pathExtension
        var n = 1
        while FileManager.default.fileExists(atPath: target.path) {
            let next = ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)"
            target = dir.appendingPathComponent(next)
            n += 1
        }
        return target
    }

    nonisolated static func copy(_ url: URL, to folder: URL) async -> URL? {
        await Task.detached(priority: .userInitiated) { () -> URL? in
            let target = uniqueURL(in: folder, name: url.lastPathComponent)
            do { try FileManager.default.copyItem(at: url, to: target) } catch { return nil }
            return target
        }.value
    }

    /// Makes the Downloads stack in the Dock bounce (the same notification Safari posts).
    nonisolated static func announceDownload(_ url: URL) {
        DistributedNotificationCenter.default().post(
            name: Notification.Name("com.apple.DownloadFileFinished"), object: url.path)
    }

    static func saveAs(_ url: URL, startingIn folder: URL) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = url.lastPathComponent
        panel.directoryURL = folder
        panel.canCreateDirectories = true
        NSApp.activate()
        panel.begin { result in
            guard result == .OK, let dest = panel.url else { return }
            Task.detached(priority: .userInitiated) {
                let fm = FileManager.default
                if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
                try? fm.copyItem(at: url, to: dest)
            }
        }
    }

    // MARK: WKDownloadDelegate (the target is recorded in `download(_:decideDestinationUsing:…)`)

    func downloadDidFinish(_ download: WKDownload) {
        guard let target = downloadTargets.removeValue(forKey: ObjectIdentifier(download)) else { return }
        if !Quarantine.mark(target.url) { mediaLog.error("download: could not set the quarantine flag") }
        if let p = pendingMediaFetch, p.target == target.url {
            mediaLog.notice("media: download finished")
            finishMediaFetch(p.token, target.url)
            return
        }
        media.register(target.url, as: target.name)
        media.register(target.url)
        guard let pending = pendingFileAction else { return }
        // WhatsApp's suggested name can differ slightly from the card's (shortened, spaces); with a single
        // pending action, accept one that started within the last minute.
        if pending.name == target.name || Date().timeIntervalSince(pending.started) < 60 {
            if !pending.name.isEmpty { media.register(target.url, as: pending.name) }
            finishDocument(target.url)
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let target = downloadTargets.removeValue(forKey: ObjectIdentifier(download))
        if let p = pendingMediaFetch, let target, p.target == target.url {
            mediaLog.error("media: download failed: \(error.localizedDescription, privacy: .public)")
            finishMediaFetch(p.token, nil)
            return
        }
        finishDocument(nil)
    }

    // MARK: Page reloaded

    /// Logging out reloads the page too, so no other account's media is left. Called from `webView(_:didCommit:)`.
    func resetMediaForNewPage() {
        media.reset()
        recorder.pageLost() // after the reset, which would clear its message
        downloadTargets = [:]
        finishDocument(nil)
        if let p = pendingMediaFetch { finishMediaFetch(p.token, nil) }
    }
}
