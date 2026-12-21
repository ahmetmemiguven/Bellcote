import Foundation
import AppAccess
import Observation

@MainActor @Observable final class AppState {
    static let maxBubbles = 12
    static let maxDrafts = 50

    @ObservationIgnored private let defaults: UserDefaults
    /// The bridge doesn't resend an unchanged list, so the last one received during search is applied
    /// when search ends.
    @ObservationIgnored private var pendingChats: [ChatSummary]?

    // MARK: Bridge data

    var chats: [ChatSummary] = []
    var current: String?
    var currentKey: String?
    @ObservationIgnored private var currentKeyTitle: String?
    var loggedIn = false
    var showsQR = false
    /// True while a page rebuilt after the screen-off pause signs back in; the chat list is the old one.
    var resuming = false
    /// The top bar shows the chat strip only for a live page; while resuming it shows the loading row.
    var showsChatStrip: Bool { loggedIn && !resuming }
    /// True while "Log Out of WhatsApp" runs, so the button can't start it twice.
    var loggingOut = false
    /// Set to show a pane when the Customization window opens (e.g. General for the log out sheet).
    var settingsCategoryRequest: SettingsCategory?
    var loading = LoadingProgress()
    /// When the bridge last sent the chat list (it also sends it every 30 s unchanged), and how many of
    /// its passes hung and were given up. Only for Copy Diagnostic Info, so not observed.
    @ObservationIgnored var lastChatListAt: Date?
    @ObservationIgnored var chatListStalls = 0
    var messages: [ChatMessage] = []
    var messagesChat: String?

    /// Who is typing, by chat key. Kept out of `chats` so a change doesn't redraw the menu bar icon.
    private(set) var typing: [String: TypingStatus] = [:]
    @ObservationIgnored private var typingExpiry: Task<Void, Never>?
    /// The bridge repeats the list every 4 s while someone types; without it the page is gone or stuck.
    nonisolated static let typingLifetime: Duration = .seconds(10)

    var webChangedParts: [SelectorHealth.Part] = []
    var webChanged: Bool { !webChangedParts.isEmpty }
    @ObservationIgnored private var health = SelectorHealth()

    var focusRequest = 0
    /// Goes up each time the popover opens.
    var popoverOpens = 0
    var searchFocusRequest = 0

    var drafts: [String: String] = [:]
    private var mentionPicksByChat: [String: [String]] = [:]
    var replyTarget: ReplyTarget?
    var currentReply: ReplyTarget? {
        guard let target = replyTarget, target.chatKey == (currentKey ?? current) else { return nil }
        return target
    }

    // MARK: Search

    var searchActive = false
    var searchQuery = ""
    var searchResults: [SearchResult] = []
    var searchStatus: SearchStatus = .idle
    var searchSelection = 0

    // MARK: Preferences (stored in UserDefaults)

    var themeMode: ThemeMode {
        didSet { defaults.set(themeMode.rawValue, forKey: "themeMode") }
    }
    var glassTint: String? {
        didSet {
            if let glassTint { defaults.set(glassTint, forKey: "glassTint") }
            else { defaults.removeObject(forKey: "glassTint") }
        }
    }
    var glassDensity: GlassDensity {
        didSet { defaults.set(glassDensity.percent, forKey: "glassDensityPercent") }
    }
    var stripOrder: StripOrder {
        didSet { defaults.set(stripOrder.rawValue, forKey: "stripOrder") }
    }
    var unreadBadgeStyle: UnreadBadgeStyle {
        didSet { defaults.set(unreadBadgeStyle.rawValue, forKey: "unreadBadgeStyle") }
    }
    var outgoingBubbleTint: OutgoingBubbleTint {
        didSet { defaults.set(outgoingBubbleTint.rawValue, forKey: "outgoingBubbleTint") }
    }
    var notificationMode: NotificationMode {
        didSet { defaults.set(notificationMode.rawValue, forKey: "notificationMode") }
    }
    /// Notification Center banners for new messages, in addition to the menu bar icon. Off by default.
    var systemNotifications: Bool {
        didSet { defaults.set(systemNotifications, forKey: "systemNotifications") }
    }
    var notificationPreviews: Bool {
        didSet { defaults.set(notificationPreviews, forKey: "notificationPreviews") }
    }
    /// The menu bar icon widens for a few seconds to show a new message, in every notification mode.
    var menuBarPreview: Bool {
        didSet { defaults.set(menuBarPreview, forKey: "menuBarPreview") }
    }
    /// Seconds, one of `MessagePreview.durations`.
    var menuBarPreviewSeconds: Int {
        didSet { defaults.set(menuBarPreviewSeconds, forKey: "menuBarPreviewSeconds") }
    }
    /// How long a new message stays next to the icon; nil when the preview is off.
    var menuBarPreviewDuration: Int? { menuBarPreview ? menuBarPreviewSeconds : nil }
    var hapticPattern: HapticPattern {
        didSet { defaults.set(hapticPattern.rawValue, forKey: "hapticPattern") }
    }
    var hapticStrength: HapticStrength {
        didSet { defaults.set(hapticStrength.rawValue, forKey: "hapticStrength") }
    }
    var hapticOnlyWhenClosed: Bool {
        didSet { defaults.set(hapticOnlyWhenClosed, forKey: "hapticOnlyWhenClosed") }
    }
    var animationCharacter: AnimationCharacter {
        didSet { defaults.set(animationCharacter.rawValue, forKey: "animationCharacter") }
    }
    var confirmBeforeSending: Bool {
        didSet { defaults.set(confirmBeforeSending, forKey: "confirmBeforeSending") }
    }
    var opensMediaInApp: Bool {
        didSet { defaults.set(opensMediaInApp, forKey: "opensMediaInApp") }
    }
    var globalShortcut: GlobalShortcut {
        didSet { defaults.set(globalShortcut.rawValue, forKey: "globalShortcut") }
    }
    var globalShortcutUnavailable = false
    var showsLoadingPercent: Bool {
        didSet { defaults.set(showsLoadingPercent, forKey: "showsLoadingPercent") }
    }
    /// Closes WhatsApp Web while the screen is off, locked or switched to another user (PagePausePolicy).
    var pausesWhenAway: Bool {
        didSet { defaults.set(pausesWhenAway, forKey: "pausesWhenAway") }
    }
    /// Set by the access provider (AppDelegate); not persisted, so every launch asks the provider again.
    var access: AccessState = .open
    var accessPolicy: AccessPolicy { .for(access) }
    var saveFolderPath: String? {
        didSet {
            resolvedSaveFolder = nil
            // No path means Downloads, so a bookmark left behind must not bring the old folder back.
            if saveFolderPath == nil {
                if saveFolderBookmark != nil { saveFolderBookmark = nil }
                defaults.removeObject(forKey: "saveFolderBookmark")
            }
            if let saveFolderPath { defaults.set(saveFolderPath, forKey: "saveFolderPath") }
            else { defaults.removeObject(forKey: "saveFolderPath") }
        }
    }
    var saveFolderBookmark: Data? {
        didSet {
            resolvedSaveFolder = nil
            if let saveFolderBookmark { defaults.set(saveFolderBookmark, forKey: "saveFolderBookmark") }
            else { defaults.removeObject(forKey: "saveFolderBookmark") }
        }
    }
    /// The last resolved folder, so reading `saveFolder` (several times per render) does not resolve the
    /// bookmark again while that folder is still usable.
    @ObservationIgnored private var resolvedSaveFolder: URL?
    var saveFolder: URL {
        if let cached = resolvedSaveFolder, SaveFolder.isUsable(cached) { return cached }
        let url = SaveFolder.resolve(path: saveFolderPath, bookmark: saveFolderBookmark)
        resolvedSaveFolder = url
        return url
    }

    /// nil or Downloads goes back to Downloads; any other folder is stored as a path and a bookmark.
    func chooseSaveFolder(_ url: URL?) {
        guard let url, !SaveFolder.isDownloads(url) else {
            saveFolderBookmark = nil
            saveFolderPath = nil
            return
        }
        saveFolderBookmark = SaveFolder.makeBookmark(for: url)
        saveFolderPath = url.path
        resolvedSaveFolder = url
    }

    /// At launch: a bookmark that macOS marks stale is made again, and a folder that was moved gets
    /// its new path, so the settings show where files go.
    private func refreshSaveFolderBookmark() {
        // Settings from before bookmarks existed hold only a path: bookmark it while it still exists.
        if saveFolderBookmark == nil, let path = saveFolderPath, SaveFolder.directoryExists(path) {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            if !SaveFolder.isDownloads(url), !SaveFolder.isInTrash(url) {
                saveFolderBookmark = SaveFolder.makeBookmark(for: url)
            }
        }
        guard let data = saveFolderBookmark, let (url, stale) = SaveFolder.resolveBookmark(data),
              SaveFolder.isUsable(url) else { return }
        if stale, let fresh = SaveFolder.makeBookmark(for: url) { saveFolderBookmark = fresh }
        let resolvedPath = url.standardizedFileURL.resolvingSymlinksInPath().path
        let storedPath = saveFolderPath.map { URL(fileURLWithPath: $0).standardizedFileURL.resolvingSymlinksInPath().path }
        if resolvedPath != storedPath { saveFolderPath = url.path }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // The old "compact" / "native" values are no longer used.
        let theme = defaults.string(forKey: "themeMode").flatMap(ThemeMode.init(rawValue:))
        let mode = defaults.string(forKey: "notificationMode").flatMap(NotificationMode.init(rawValue:))
        let anim = defaults.string(forKey: "animationCharacter").flatMap(AnimationCharacter.init(rawValue:))
        themeMode = theme ?? .system
        glassTint = defaults.string(forKey: "glassTint")
        notificationMode = mode ?? .avatar
        animationCharacter = anim ?? .b
        globalShortcut = defaults.string(forKey: "globalShortcut").flatMap(GlobalShortcut.init(rawValue:))
            ?? .default
        glassDensity = (defaults.object(forKey: "glassDensityPercent") as? Double).map(GlassDensity.init(percent:))
            ?? defaults.string(forKey: "glassDensity").flatMap(GlassDensity.init(legacy:)) ?? .regular
        stripOrder = defaults.string(forKey: "stripOrder").flatMap(StripOrder.init(rawValue:)) ?? .pinnedFirst
        unreadBadgeStyle = defaults.string(forKey: "unreadBadgeStyle")
            .flatMap(UnreadBadgeStyle.init(rawValue:)) ?? .count
        outgoingBubbleTint = defaults.string(forKey: "outgoingBubbleTint")
            .flatMap(OutgoingBubbleTint.init(rawValue:)) ?? .green
        confirmBeforeSending = defaults.object(forKey: "confirmBeforeSending") as? Bool ?? true
        showsLoadingPercent = defaults.object(forKey: "showsLoadingPercent") as? Bool ?? true
        pausesWhenAway = defaults.object(forKey: "pausesWhenAway") as? Bool ?? true
        opensMediaInApp = defaults.object(forKey: "opensMediaInApp") as? Bool ?? true
        hapticPattern = defaults.string(forKey: "hapticPattern").flatMap(HapticPattern.init(rawValue:)) ?? .off
        hapticStrength = defaults.string(forKey: "hapticStrength")
            .flatMap(HapticStrength.init(rawValue:)) ?? .normal
        hapticOnlyWhenClosed = defaults.object(forKey: "hapticOnlyWhenClosed") as? Bool ?? true
        systemNotifications = defaults.object(forKey: "systemNotifications") as? Bool ?? false
        notificationPreviews = defaults.object(forKey: "notificationPreviews") as? Bool ?? true
        menuBarPreview = defaults.object(forKey: "menuBarPreview") as? Bool ?? true
        menuBarPreviewSeconds = MessagePreview.validDuration(
            defaults.object(forKey: "menuBarPreviewSeconds") as? Int ?? MessagePreview.defaultDuration)
        saveFolderPath = defaults.string(forKey: "saveFolderPath")
        saveFolderBookmark = defaults.data(forKey: "saveFolderBookmark")
        refreshSaveFolderBookmark()
    }

    // MARK: Derived values

    var stripChats: [ChatSummary] {
        let pinned = chats.filter { $0.pinned }
        let rest = chats.filter { !$0.pinned }
        var out = pinned + rest.prefix(max(0, Self.maxBubbles - pinned.count))
        for chat in rest where chat.unread > 0 && !out.contains(chat) {
            out.append(chat)
        }
        return stripOrder.apply(to: out)
    }

    var chatReady: Bool {
        current != nil && messagesChat == current
    }

    var searchItems: [SearchResult] {
        if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return chats.map { SearchResult(title: $0.title, avatar: $0.avatar, subtitle: "", kind: .chat) }
        }
        return searchResults
    }

    // MARK: Actions

    /// The list freezes during search so the selection doesn't shift, and the latest list is kept; the
    /// open chat and login state still update. Skips redundant writes so views don't redraw.
    func applyChatList(_ chats: [ChatSummary], current: String?, currentID: String? = nil, loggedIn: Bool) {
        if searchActive {
            pendingChats = chats
        } else if self.chats != chats {
            self.chats = chats
        }
        if self.current != current { self.current = current }
        var key = (currentID?.isEmpty == false) ? currentID : current
        // If the ID briefly can't be read (the row left the list) but the chat is the same, keep the previous
        // ID, or the draft would seem lost. With several chats of the same name, the name doesn't say which
        // one, so nothing is kept or moved.
        let ambiguous = chats.filter { $0.title == current }.count > 1
        if !ambiguous, currentID?.isEmpty != false, current != nil, current == currentKeyTitle,
           let kept = currentKey {
            key = kept
        }
        currentKeyTitle = current
        if currentKey != key {
            // The chat's key changed from title to ID (its row appeared later); keep the draft being typed.
            if !ambiguous, let old = currentKey, let key, old == current, key != old,
               let text = drafts[old], drafts[key] == nil {
                drafts[key] = text
                drafts[old] = nil
            }
            currentKey = key
        }
        setLoggedIn(loggedIn)
    }

    func applyTyping(_ new: [String: TypingStatus], lifetime: Duration = AppState.typingLifetime) {
        typingExpiry?.cancel()
        typingExpiry = nil
        if typing != new { typing = new }
        guard !new.isEmpty else { return }
        typingExpiry = Task { [weak self] in
            try? await Task.sleep(for: lifetime)
            if !Task.isCancelled { self?.applyTyping([:]) }
        }
    }

    /// The open chat's status. The bridge falls back to the title when it can't read the chat's ID.
    var currentTyping: TypingStatus? {
        currentKey.flatMap { typing[$0] } ?? current.flatMap { typing[$0] }
    }

    func setLoggedIn(_ loggedIn: Bool) {
        guard self.loggedIn != loggedIn else { return }
        let loggedOut = self.loggedIn && !loggedIn
        self.loggedIn = loggedIn
        // After logout, leftover drafts may belong to another account. "Not logged in" on the startup
        // screen (never logged in) doesn't clear them.
        if loggedOut && !drafts.isEmpty { drafts = [:] }
        if loggedOut { mentionPicksByChat = [:] }
        if loggedOut { replyTarget = nil }
        if loggedOut { applyTyping([:]) }
    }

    /// The QR screen means the session is gone (logout here, on the phone, or expiry). A plain reload
    /// passes through "not logged in" too, so chats are cleared only here, not in `setLoggedIn`.
    func setShowsQR(_ qr: Bool) {
        guard showsQR != qr else { return }
        showsQR = qr
        if qr { clearAccountData() }
    }

    /// The signed-out account's chats, open chat and messages must not show for the next account.
    private func clearAccountData() {
        applyTyping([:])
        replyTarget = nil
        pendingChats = nil
        if !chats.isEmpty { chats = [] }
        current = nil
        currentKey = nil
        currentKeyTitle = nil
        if !messages.isEmpty { messages = [] }
        messagesChat = nil
    }

    func applyHealth(_ report: HealthReport) {
        health.record(report)
        let parts = health.brokenParts
        if webChangedParts != parts { webChangedParts = parts }
    }

    func resetHealth() {
        health.reset()
        if !webChangedParts.isEmpty { webChangedParts = [] }
    }

    func draft(for chat: String?) -> String {
        guard let chat else { return "" }
        return drafts[chat] ?? ""
    }

    /// Member names picked from the @ list for each chat's draft; only those still written as "@Name" are sent as mentions.
    func mentionPicks(for chat: String?) -> [String] {
        guard let chat else { return [] }
        return mentionPicksByChat[chat] ?? []
    }

    func addMentionPick(_ name: String, for chat: String?) {
        guard let chat, !(mentionPicksByChat[chat] ?? []).contains(name) else { return }
        mentionPicksByChat[chat, default: []].append(name)
    }

    func setDraft(_ text: String, for chat: String?) {
        guard let chat else { return }
        if text.isEmpty { mentionPicksByChat[chat] = nil }
        if text.isEmpty { drafts[chat] = nil } else { drafts[chat] = text }
        while drafts.count > Self.maxDrafts, let victim = drafts.keys.first(where: { $0 != chat }) {
            drafts[victim] = nil
            mentionPicksByChat[victim] = nil
        }
    }

    /// The app was locked: leave search, so its field cannot keep focus behind the lock card.
    func lockDown() {
        if searchActive { endSearch() }
    }

    func beginSearch() {
        searchActive = true
        searchSelection = 0
        searchFocusRequest += 1
    }

    func endSearch() {
        searchActive = false
        if let pending = pendingChats {
            pendingChats = nil
            if chats != pending { chats = pending }
        }
        searchQuery = ""
        searchResults = []
        searchStatus = .idle
        searchSelection = 0
    }

    func moveSelection(by delta: Int) {
        let count = searchItems.count
        guard count > 0 else { searchSelection = 0; return }
        searchSelection = min(max(searchSelection + delta, 0), count - 1)
    }
}
