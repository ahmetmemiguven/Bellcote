#if DEBUG
import AppKit
import UniformTypeIdentifiers

/// DEBUG only: fills the popover with fixed sample chats for README and website screenshots,
/// without a WhatsApp account. Turned on with the launch argument `-DemoMode YES`; see
/// docs/SCREENSHOTS.md. In demo mode `WebController` creates no web view, so nothing touches the
/// network or the WebKit data store, and preferences go to a separate defaults suite.
enum DemoMode {
    static let isOn: Bool = {
        let args = ProcessInfo.processInfo.arguments
        guard let flag = args.firstIndex(of: "-DemoMode"), flag + 1 < args.count else { return false }
        return ["yes", "true", "1"].contains(args[flag + 1].lowercased())
    }()

    /// Keeps demo runs from changing the real preferences, and gives every run the same start.
    static let defaults = UserDefaults(suiteName: AppIdentity.bundleID + ".demo") ?? .standard
}

/// Plays the part of the WhatsApp Web bridge with fixed data: the chat list, each chat's messages,
/// the thumbnails, search and sending (sent messages are only added to the list).
@MainActor final class DemoSession {
    private let state: AppState
    private let media: MediaStore
    private var chats: [ChatSummary] = []
    private var conversations: [String: [ChatMessage]] = [:]
    private var sentCount = 0
    private var longTexts: [String: String] = [:]
    private var sentFiles: [String: URL] = [:]

    init(state: AppState, media: MediaStore) {
        self.state = state
        self.media = media
    }

    var unreadChats: Int { chats.filter { $0.unread > 0 }.count }

    func start() {
        for name in ["photo-sunset", "photo-mountains", "photo-beach", "photo-night", "sticker-sun", "doc-plan"] {
            if let url = Self.dataURL(name) { media.addThumbnail(key: name, dataURL: url) }
        }
        build()
        if let showcase = chats.first(where: { $0.jid == Self.tripID }) {
            show(showcase)
        }
    }

    /// The next sample chat in turn gets a new incoming message and one more unread, like a real
    /// notification from WhatsApp Web. The chat open in the popover is skipped.
    func simulateIncoming() -> IncomingNotification? {
        let candidates = chats.filter { $0.title != state.messagesChat }
        guard !candidates.isEmpty else { return nil }
        let chat = candidates[incomingCount % candidates.count]
        let samples = Self.incomingSamples
        let body = samples[incomingCount % samples.count]
        incomingCount += 1
        conversations[chat.jid, default: []].append(
            text("demo-in-\(incomingCount)", in: body, Self.clock.string(from: .now)))
        chats = chats.map {
            $0.jid == chat.jid
                ? ChatSummary(title: $0.title, avatar: $0.avatar, pinned: $0.pinned, unread: $0.unread + 1, jid: $0.jid)
                : $0
        }
        let current = chats.first { $0.title == state.messagesChat }
        state.applyChatList(chats, current: current?.title, currentID: current?.jid, loggedIn: true)
        return IncomingNotification(id: "demo-in-\(incomingCount)", title: chat.title, body: body, tag: chat.jid)
    }

    private var incomingCount = 0

    private static var incomingSamples: [String] {
        [
            String(localized: "On my way, 10 min", comment: "Sample incoming message in the Customization preview."),
            String(localized: "The meeting is at 3 PM", comment: "Sample incoming message in the Customization preview."),
            String(localized: "The photos turned out really nice", comment: "Sample incoming message in the Customization preview."),
            String(localized: "Are we meeting tonight?", comment: "Sample incoming message in the Customization preview."),
        ]
    }

    // MARK: Bridge calls

    func open(title: String, key: String) -> Bool {
        guard let chat = chats.first(where: { (!key.isEmpty && $0.jid == key) || $0.title == title }) else {
            return false
        }
        show(chat)
        return true
    }

    func close() {
        state.applyChatList(chats, current: nil, currentID: nil, loggedIn: true)
        state.messagesChat = nil
        state.messages = []
    }

    func send(_ text: String, to title: String, replyTo: String?) -> Bool {
        guard let chat = chats.first(where: { $0.title == title }) else { return false }
        let quoted = replyTo.flatMap { id in conversations[chat.jid]?.first { $0.id == id } }
        sentCount += 1
        let id = "demo-sent-\(sentCount)"
        // Long texts are cut like on WhatsApp Web, so "Read more" can be tried here.
        let cut = text.count > 768
        if cut { longTexts[id] = text }
        let message = ChatMessage(id: id, system: false, outgoing: true, text: cut ? String(text.prefix(768)) : text,
                                  media: false, time: Self.clock.string(from: .now), sender: "",
                                  quote: quoted.map(ReplyTarget.excerpt(of:)) ?? "", status: "sent", day: Self.today,
                                  truncated: cut)
        conversations[chat.jid, default: []].append(message)
        if state.messagesChat == chat.title { state.messages = conversations[chat.jid] ?? [] }
        return true
    }

    func readMore(_ id: String) -> String? {
        guard let text = longTexts[id], let title = state.messagesChat,
              let chat = chats.first(where: { $0.title == title }) else { return nil }
        conversations[chat.jid] = conversations[chat.jid]?.map { msg in
            guard msg.id == id else { return msg }
            return ChatMessage(id: id, system: false, outgoing: msg.outgoing, text: text, media: false, time: msg.time,
                               sender: msg.sender, quote: msg.quote, status: msg.status, day: msg.day)
        }
        state.messages = conversations[chat.jid] ?? []
        return text
    }

    /// The group's senders and the one-to-one demo contacts, filtered like WhatsApp's @ list.
    func mentionCandidates(_ query: String, in title: String) -> [String] {
        guard let chat = chats.first(where: { $0.title == title }), Mentions.isGroup(chat.jid) else { return [] }
        let senders = (conversations[chat.jid] ?? []).map(\.sender).filter { !$0.isEmpty }
        let people = chats.filter { !Mentions.isGroup($0.jid) }.map(\.title)
        var seen = Set<String>()
        return (senders + people).filter { seen.insert($0).inserted && Mentions.matches($0, query: query) }
            .prefix(8).map { $0 }
    }

    /// Each dropped file becomes an outgoing photo (with its own thumbnail) or file card.
    func sendFiles(_ plan: DropPlan, to title: String) {
        guard let chat = chats.first(where: { $0.title == title }) else { return }
        let time = Self.clock.string(from: .now)
        for url in plan.media + plan.documents {
            sentCount += 1
            let id = "demo-sent-\(sentCount)"
            let attachment: MessageMedia
            if plan.media.contains(url), let data = try? Data(contentsOf: url),
               let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) {
                media.addThumbnail(key: id, dataURL: "data:image/\(url.pathExtension);base64,\(data.base64EncodedString())")
                attachment = MessageMedia(kind: .photo, thumbKey: id)
                sentFiles[id] = url
            } else {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map {
                    ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
                } ?? ""
                attachment = MessageMedia(kind: .document, fileName: url.lastPathComponent, fileSize: size)
            }
            let placeholder: MediaPlaceholder = attachment.kind == .photo ? .photo : .document
            conversations[chat.jid, default: []].append(
                ChatMessage(id: id, system: false, outgoing: true, text: placeholder.label, media: true,
                            time: time, sender: "", quote: "", status: "sent", attachment: attachment,
                            day: Self.today))
        }
        if state.messagesChat == chat.title { state.messages = conversations[chat.jid] ?? [] }
    }

    /// Your reaction joins the ones there; the same emoji again takes it back.
    func react(_ emoji: String, to id: String, in title: String) {
        guard let chat = chats.first(where: { $0.title == title }), var messages = conversations[chat.jid],
              let i = messages.firstIndex(where: { $0.id == id }) else { return }
        var all = messages[i].reactions?.emoji ?? []
        if all.contains(emoji) { all.removeAll { $0 == emoji } } else { all.append(emoji) }
        messages[i].reactions = all.isEmpty ? nil : MessageReactions(emoji: all, count: all.count)
        conversations[chat.jid] = messages
        if state.messagesChat == chat.title { state.messages = messages }
    }

    // MARK: Recording: nothing is heard, only the time runs

    private var recordTimer: Timer?
    private var levelTimer: Timer?
    private var recorded = 0

    func stopRecording() {
        recordTimer?.invalidate()
        recordTimer = nil
        levelTimer?.invalidate()
        levelTimer = nil
    }

    func recorderPage(report: @escaping @MainActor (String, Int) -> Void,
                      hear: @escaping @MainActor ([Double]) -> Void = { _ in }) -> VoiceRecorderPage {
        func run() {
            stopRecording()
            // Words and short pauses, as the page measures them.
            levelTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
                MainActor.assumeIsolated {
                    let loud = sin(Date.now.timeIntervalSinceReferenceDate * 2.2) > -0.6
                    hear((0..<2).map { _ in loud ? .random(in: 0.01...0.18) : .random(in: 0.002...0.005) })
                }
            }
            recordTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.recorded += 1
                    report("recording", self.recorded)
                }
            }
        }
        return VoiceRecorderPage(
            start: { [weak self] _ in self?.recorded = 0; run(); return "ok" },
            pause: { [weak self] in self?.stopRecording(); return "ok" },
            resume: { run(); return "ok" },
            send: { [weak self] title, replyTo in
                guard let self, let chat = self.chats.first(where: { $0.title == title }) else { return "wrong-chat" }
                self.stopRecording()
                self.sentCount += 1
                let quoted = replyTo.flatMap { id in self.conversations[chat.jid]?.first { $0.id == id } }
                self.conversations[chat.jid, default: []].append(
                    ChatMessage(id: "demo-sent-\(self.sentCount)", system: false, outgoing: true,
                                text: MediaPlaceholder.audio.label, media: true, time: Self.clock.string(from: .now),
                                sender: "", quote: quoted.map(ReplyTarget.excerpt(of:)) ?? "", status: "sent",
                                attachment: MessageMedia(kind: .audio, duration: TimeInterval(self.recorded)),
                                day: Self.today))
                if self.state.messagesChat == chat.title { self.state.messages = self.conversations[chat.jid] ?? [] }
                return "ok"
            },
            cancel: { [weak self] in self?.stopRecording() })
    }

    func search(_ query: String) -> SearchResponse {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = chats
            .filter { q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) }
            .map { SearchResult(title: $0.title, avatar: $0.avatar, subtitle: "", kind: .chat) }
        return SearchResponse(status: "ok", results: results)
    }

    /// Photos open from the bundled images (or the dropped file); the sample PDF and sticker have no file.
    func localFile(for attachment: MessageMedia) -> URL? {
        if attachment.kind == .audio { return Self.tone(seconds: attachment.duration) }
        guard attachment.kind == .photo, !attachment.thumbKey.isEmpty else { return nil }
        return Bundle.main.url(forResource: attachment.thumbKey, withExtension: "jpg", subdirectory: "Demo")
            ?? sentFiles[attachment.thumbKey]
    }

    /// The sample voice message: a quiet tone, written as a WAV file.
    private static func tone(seconds: TimeInterval) -> URL? {
        let rate = 16_000
        let count = Int(seconds * Double(rate))
        var data = Data()
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(Data("RIFF".utf8)); put(UInt32(36 + count * 2)); data.append(Data("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        data.append(Data("data".utf8)); put(UInt32(count * 2))
        for i in 0..<count { put(Int16(sin(Double(i) / Double(rate) * 2 * .pi * 330) * 2500)) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bellcote-demo-voice.wav")
        return (try? data.write(to: url)) == nil ? nil : url
    }

    private func show(_ chat: ChatSummary) {
        // Opening a chat reads it, as on WhatsApp Web.
        chats = chats.map {
            $0.jid == chat.jid
                ? ChatSummary(title: $0.title, avatar: $0.avatar, pinned: $0.pinned, unread: 0, jid: $0.jid)
                : $0
        }
        state.applyChatList(chats, current: chat.title, currentID: chat.jid, loggedIn: true)
        state.messagesChat = chat.title
        state.messages = conversations[chat.jid] ?? []
    }

    // MARK: Data

    private static let tripID = "demo-trip@g.us"

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private func build() {
        // The names and most messages are the Customization preview's samples, already translated.
        let names = MenuBarPreviewModel.sampleChats.map(\.title)
        let alex = names[0], family = names[1], emma = names[2], sam = names[3], team = names[4], zoe = names[5]
        let trip = String(localized: "Weekend Trip", comment: "Demo-mode group chat for screenshots.")

        func chat(_ title: String, _ id: String, avatar: String, pinned: Bool = false, unread: Int = 0) -> ChatSummary {
            ChatSummary(title: title, avatar: Self.dataURL(avatar) ?? "", pinned: pinned, unread: unread, jid: id)
        }
        chats = [
            chat(alex, "demo-alex@c.us", avatar: "avatar-alex", pinned: true),
            chat(family, "demo-family@g.us", avatar: "avatar-family", pinned: true, unread: 3),
            chat(trip, Self.tripID, avatar: "avatar-trip"),
            chat(emma, "demo-emma@c.us", avatar: "avatar-emma", unread: 2),
            chat(team, "demo-team@g.us", avatar: "avatar-team", unread: 5),
            chat(sam, "demo-sam@c.us", avatar: "avatar-sam"),
            chat(zoe, "demo-zoe@c.us", avatar: "avatar-zoe", unread: 1),
        ]

        let meetingTonight = String(localized: "Are we meeting tonight?", comment: "Sample incoming message in the Customization preview.")
        let sentFile = String(localized: "I just sent the file 📎", comment: "Sample incoming message in the Customization preview.")
        let thanks = String(localized: "Great, thanks!", comment: "Sample incoming message in the Customization preview.")
        let meetingAt3 = String(localized: "The meeting is at 3 PM", comment: "Sample incoming message in the Customization preview.")
        let onMyWay = String(localized: "On my way, 10 min", comment: "Sample incoming message in the Customization preview.")
        let nicePhotos = String(localized: "The photos turned out really nice", comment: "Sample incoming message in the Customization preview.")
        let newTheme = String(localized: "Hi! How's the new theme?", comment: "Sample incoming message in the Customization preview.")
        let glassTint = String(localized: "The glass tint looks great", comment: "Sample outgoing message in the Customization preview.")
        let cabin = String(localized: "I'll book the cabin for next weekend", comment: "Demo-mode chat message for screenshots.")

        conversations = [
            "demo-alex@c.us": [
                text("a1", in: newTheme, "10:41"),
                text("a2", out: glassTint, "10:42"),
                text("a3", in: meetingTonight, "10:44"),
            ],
            "demo-family@g.us": [
                attachment("f1", .photo, "16:20", from: zoe,
                           MessageMedia(kind: .photo, thumbKey: "photo-mountains",
                                        albumThumbs: ["photo-mountains", "photo-night", "photo-beach", "photo-sunset"],
                                        albumCount: 4)),
                text("f2", in: String(localized: "Look at this view!", comment: "Demo-mode chat message for screenshots."), "16:20", from: zoe).reacted(["❤️", "😮"], 4),
                text("f3", in: String(localized: "Mom wants to frame the first one", comment: "Demo-mode chat message for screenshots."), "16:24", from: alex),
                text("f4", out: String(localized: "I'll print it for her 🖼️", comment: "Demo-mode chat message for screenshots."), "16:26"),
                text("f5", in: thanks, "16:27", from: alex),
            ],
            Self.tripID: [
                text("t1", in: cabin, "09:12", from: sam),
                text("t2", out: String(localized: "Perfect, count me in 🙌", comment: "Demo-mode chat message for screenshots."),
                     "09:14", quote: cabin),
                attachment("t3", .document, "09:20", from: emma,
                           MessageMedia(kind: .document, fileName: String(localized: "Weekend-Plan.pdf", comment: "Demo-mode file name for screenshots; keep the .pdf extension."), fileSize: ByteCountFormatter.string(fromByteCount: 1_240_000, countStyle: .file),
                                        thumbKey: "doc-plan")),
                attachment("t4", .photo, "09:31", from: emma,
                           MessageMedia(kind: .photo, thumbKey: "photo-sunset",
                                        albumThumbs: ["photo-sunset", "photo-mountains", "photo-beach", "photo-night",
                                                      "photo-mountains", "photo-beach", "photo-sunset"],
                                        albumCount: 7)),
                text("t5", in: nicePhotos, "09:33", from: sam).reacted(["❤️"], 2),
                text("t6", out: String(localized: "Love the sunset one! 😍", comment: "Demo-mode chat message for screenshots."),
                     "09:35").reacted(["😂", "👍"], 2),
                attachment("t7", .sticker, "09:36", from: emma, MessageMedia(kind: .sticker, thumbKey: "sticker-sun")),
            ],
            "demo-emma@c.us": [
                text("e1", out: meetingTonight, "18:10"),
                text("e2", in: String(localized: "Yes! I booked a table for eight", comment: "Demo-mode chat message for screenshots."), "18:12"),
                text("e3", out: String(localized: "You're the best", comment: "Demo-mode chat message for screenshots."), "18:12"),
                attachment("e4", .photo, "18:14", from: "", MessageMedia(kind: .photo, thumbKey: "photo-sunset")),
                text("e5", in: String(localized: "The place by the sea, the one you like", comment: "Demo-mode chat message for screenshots."), "18:14"),
                text("e6", in: String(localized: "Take a jacket, we'll sit outside", comment: "Demo-mode chat message for screenshots."), "18:15"),
            ],
            "demo-team@g.us": [
                text("p1", in: String(localized: "Design review moved to Thursday", comment: "Demo-mode chat message for screenshots."), "10:52", from: alex),
                text("p2", out: String(localized: "Works for me 👍", comment: "Demo-mode chat message for screenshots."), "10:54"),
                attachment("p3", .document, "11:02", from: emma,
                           MessageMedia(kind: .document, fileName: String(localized: "Launch-Plan.pdf", comment: "Demo-mode file name for screenshots; keep the .pdf extension."),
                                        fileSize: ByteCountFormatter.string(fromByteCount: 860_000, countStyle: .file),
                                        thumbKey: "doc-plan")),
                text("p4", in: String(localized: "Here's the plan. Notes by tomorrow?", comment: "Demo-mode chat message for screenshots."), "11:03", from: emma),
                text("p5", out: String(localized: "Reading it now", comment: "Demo-mode chat message for screenshots."), "11:05"),
                text("p6", in: meetingAt3, "11:20", from: sam),
            ],
            "demo-sam@c.us": [
                text("s1", out: meetingTonight, "17:40"),
                text("s2", in: onMyWay, "17:42"),
                attachment("s3", .audio, "17:44", from: "", MessageMedia(kind: .audio, duration: 7)),
            ],
            "demo-zoe@c.us": [
                text("z1", in: nicePhotos, "20:15"),
            ],
        ]
    }

    private func text(_ id: String, in body: String, _ time: String, from sender: String = "") -> ChatMessage {
        ChatMessage(id: id, system: false, outgoing: false, text: body, media: false, time: time,
                    sender: sender, quote: "", status: "", day: Self.today)
    }

    private func text(_ id: String, out body: String, _ time: String, quote: String = "") -> ChatMessage {
        ChatMessage(id: id, system: false, outgoing: true, text: body, media: false, time: time,
                    sender: "", quote: quote, status: "read", day: Self.today)
    }

    private func attachment(_ id: String, _ placeholder: MediaPlaceholder, _ time: String, from sender: String,
                            _ media: MessageMedia) -> ChatMessage {
        ChatMessage(id: id, system: false, outgoing: false, text: placeholder.label, media: true, time: time,
                    sender: sender, quote: "", status: "", attachment: media, day: Self.today)
    }

    /// Today in the day.month.year form WhatsApp Web uses ("1.12.2026"), so demo chats get a "Today" separator.
    private static var today: String {
        let c = Calendar.current.dateComponents([.day, .month, .year], from: .now)
        return "\(c.day ?? 1).\(c.month ?? 1).\(c.year ?? 2026)"
    }

    /// Images live in Contents/Resources/Demo, which only `./build.sh --debug` copies.
    private static func dataURL(_ name: String) -> String? {
        for ext in ["png", "jpg"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Demo"),
                  let data = try? Data(contentsOf: url) else { continue }
            let mime = ext == "png" ? "image/png" : "image/jpeg"
            return "data:\(mime);base64,\(data.base64EncodedString())"
        }
        return nil
    }
}

private extension ChatMessage {
    func reacted(_ emoji: [String], _ count: Int) -> ChatMessage {
        var copy = self
        copy.reactions = MessageReactions(emoji: emoji, count: count)
        return copy
    }
}
#endif
