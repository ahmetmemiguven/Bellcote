import Foundation

// MARK: - Customization model

enum SettingsCategory: String, CaseIterable, Identifiable {
    /// Settings panes in the sidebar's Settings section; the provider's page sits above them, the help pages below.
    static var settings: [SettingsCategory] { allCases.filter { !help.contains($0) && $0 != .provider } }

    /// Pages in the sidebar's Help section.
    static var help: [SettingsCategory] { [.guide, .about] }

    /// The access provider's page, listed only when the provider has one.
    static func providerSection(hasProviderPage: Bool) -> [SettingsCategory] { hasProviderPage ? [.provider] : [] }

    /// Title and symbol come from the provider's `ProviderPage`.
    case provider
    case appearance
    case notifications
    case chatsMedia
    case keyboard
    case account
    case guide
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .provider: return ""
        case .appearance: return String(localized: "Appearance")
        case .notifications: return String(localized: "Notifications")
        case .chatsMedia: return String(localized: "Chats & Media")
        case .keyboard: return String(localized: "Keyboard")
        case .account: return String(localized: "Account & System")
        case .guide: return String(localized: "How to Use")
        case .about: return String(localized: "About & Support")
        }
    }

    var symbol: String {
        switch self {
        case .provider: return "puzzlepiece.extension"
        case .appearance: return "paintpalette"
        case .notifications: return "bell.badge"
        case .chatsMedia: return "bubble.left.and.bubble.right"
        case .keyboard: return "keyboard"
        case .account: return "person.crop.circle"
        case .guide: return "book"
        case .about: return "info.circle"
        }
    }
}


// MARK: - Save folder

enum SaveFolder {
    static var downloads: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    /// The chosen folder: through its security-scoped bookmark first (it follows a moved or renamed
    /// folder, and a sandboxed build can only reach a user-chosen folder this way), then the stored
    /// path (settings saved before bookmarks existed), then Downloads.
    static func resolve(path: String?, bookmark: Data?,
                        isDirectory: (String) -> Bool = SaveFolder.directoryExists) -> URL {
        if let bookmark, let url = resolveBookmark(bookmark)?.url, isUsable(url, isDirectory: isDirectory) {
            return url
        }
        guard let path, !path.isEmpty, isDirectory(path) else { return downloads }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    enum Answer: Equatable {
        case ready(URL)
        /// The folder's volume doesn't answer.
        case silent(name: String)

        var url: URL? { if case .ready(let url) = self { url } else { nil } }
    }

    struct Check: Sendable {
        var url: URL
        var path: String?
        var bookmark: Data?
        var missing: Bool
    }

    /// `resolve`, plus what the settings should hold from now on. It can wait for the disk or the network.
    static func check(path: String?, bookmark: Data?) -> Check {
        var path = path, bookmark = bookmark
        // Settings from before bookmarks existed hold only a path: bookmark it while it still exists.
        if bookmark == nil, let path, directoryExists(path) {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            if !isDownloads(url), !isInTrash(url) { bookmark = makeBookmark(for: url) }
        }
        if let data = bookmark, let (url, stale) = resolveBookmark(data), isUsable(url) {
            if stale, let fresh = makeBookmark(for: url) { bookmark = fresh }
            let stored = path.map { URL(fileURLWithPath: $0).standardizedFileURL.resolvingSymlinksInPath().path }
            if url.standardizedFileURL.resolvingSymlinksInPath().path != stored { path = url.path }
            return Check(url: url, path: path, bookmark: bookmark, missing: false)
        }
        let url = resolve(path: path, bookmark: nil)
        return Check(url: url, path: path, bookmark: bookmark, missing: path.map { !directoryExists($0) } ?? false)
    }

    /// A folder that still exists and is not in the Trash: a bookmark follows a folder into the Trash,
    /// and files saved there would be lost when it is emptied.
    static func isUsable(_ url: URL, isDirectory: (String) -> Bool = SaveFolder.directoryExists) -> Bool {
        isDirectory(url.path) && !isInTrash(url)
    }

    static func isInTrash(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        if path.contains("/.Trashes/") { return true }
        guard let trash = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask,
                                                       appropriateFor: url, create: false) else { return false }
        let trashPath = trash.standardizedFileURL.resolvingSymlinksInPath().path
        return path == trashPath || path.hasPrefix(trashPath + "/")
    }

    static func makeBookmark(for url: URL) -> Data? {
        try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Resolves a bookmark and starts access to its folder once; access is kept for the app's life,
    /// because saving can happen at any time.
    static func resolveBookmark(_ data: Data) -> (url: URL, stale: Bool)? {
        var stale = false
        // No UI and no mounting: an unplugged or network volume must not block or mount anything.
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        accessLock.lock()
        defer { accessLock.unlock() }
        onResolve?()
        if !accessed.contains(url.path) {
            accessed.insert(url.path)
            _ = url.startAccessingSecurityScopedResource()
        }
        return (url, stale)
    }

    private static let accessLock = NSLock()
    nonisolated(unsafe) private static var accessed: Set<String> = []
    /// Called when a bookmark is resolved; tests use it to check that reads come from the cache.
    @TaskLocal static var onResolve: (@Sendable () -> Void)?

    static func directoryExists(_ path: String) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &dir) && dir.boolValue
    }

    static func isDownloads(_ folder: URL) -> Bool {
        folder.standardized.path == downloads.standardized.path // text only; views call it
    }

    static func menuTitle(for folder: URL) -> String {
        isDownloads(folder) ? String(localized: "Save to Downloads")
            : String(localized: "Save to “\(folder.lastPathComponent)” Folder", comment: "Context menu command; the argument is a folder name.")
    }

    static func displayName(for folder: URL) -> String {
        isDownloads(folder) ? String(localized: "Downloads", comment: "The Downloads folder.") : folder.lastPathComponent
    }
}

// MARK: - Keyboard shortcut reference

enum ShortcutReference {
    struct Item: Identifiable, Equatable {
        let keys: String
        let action: String
        var id: String { keys }
    }

    static let popover: [Item] = [
        Item(keys: "⌘1 … ⌘\(KeyboardNav.maxDigit)", action: String(localized: "Opens the Nth chat in the strip")),
        Item(keys: "⌘F", action: String(localized: "Opens search, or closes it if it's open (the strip turns into a search field)")),
        Item(keys: "↑ ↓", action: String(localized: "Moves through search results")),
        Item(keys: "↩", action: String(localized: "Sends the typed message or the files on the confirmation card; in search, opens the selected result")),
        Item(keys: "⌘↩", action: String(localized: "Sends the typed message")),
        Item(keys: "Esc", action: String(localized: "Closes the viewer or search, cancels the confirmation card or the reply, otherwise closes the popover")),
        Item(keys: "⌘,", action: String(localized: "Opens this window")),
    ]
}

extension ThemeMode {
    var displayName: String {
        switch self {
        case .system: return String(localized: "System", comment: "Appearance option: follow the system.")
        case .light: return String(localized: "Light", comment: "Appearance option: light mode.")
        case .dark: return String(localized: "Dark", comment: "Appearance option: dark mode.")
        }
    }
}

extension NotificationMode {
    var displayName: String {
        switch self {
        case .badge: return String(localized: "Badge / count")
        case .label: return String(localized: "Icon + sender")
        case .fill: return String(localized: "Icon fill")
        case .avatar: return String(localized: "Contact avatars")
        }
    }

    var detail: String {
        switch self {
        case .badge: return String(localized: "The icon stays the same, with the unread count next to it.")
        case .label: return String(localized: "When a message arrives, the sender's name appears next to the icon for a few seconds.")
        case .fill: return String(localized: "The icon switches to the accent color while there are unread messages.")
        case .avatar: return String(localized: "Avatars of the people who just wrote stack up in place of the icon.")
        }
    }
}

extension HapticPattern {
    var displayName: String {
        switch self {
        case .off: return String(localized: "Off")
        case .single: return String(localized: "Single tap", comment: "Haptic feedback pattern.")
        case .double: return String(localized: "Double tap", comment: "Haptic feedback pattern.")
        case .triple: return String(localized: "Triple tap", comment: "Haptic feedback pattern.")
        case .long: return String(localized: "Long", comment: "Haptic feedback pattern.")
        }
    }
}

extension HapticStrength {
    var displayName: String {
        switch self {
        case .light: return String(localized: "Soft", comment: "Haptic feedback strength.")
        case .normal: return String(localized: "Normal")
        case .strong: return String(localized: "Strong", comment: "Haptic feedback strength.")
        }
    }
}

extension AnimationCharacter {
    var displayName: String {
        switch self {
        case .a: return String(localized: "A: Calm bounce and shimmer")
        case .b: return String(localized: "B: Fluid slide")
        }
    }

    var detail: String {
        switch self {
        case .a: return String(localized: "New items settle into place with a light spring, and the glass shimmers briefly.")
        case .b: return String(localized: "No bounce; items sharpen out of a blur and slide in smoothly.")
        }
    }
}

extension GlassDensity {
    /// Describes the range the slider is in.
    var detail: String {
        if percent < 15 { return String(localized: "Lets the most wallpaper through; suits plain wallpapers.") }
        if percent < 70 { return String(localized: "The default Liquid Glass.") }
        return String(localized: "Adds a translucent backing over the glass; text stays readable on any wallpaper.")
    }

    /// The system glass has only two looks; the clear one is used at the very bottom of the slider.
    var usesClearGlass: Bool { percent < 1 }

    var frostOpacity: Double { frostOpacity(light: false) }

    /// Text is black in light mode, so a dark wallpaper seen through the glass made it unreadable.
    /// In light mode every density gets a light backing; the clearer the glass, the thinner it is.
    /// Linear between the former options: 0 % clear, 50 % regular, 100 % frosted.
    func frostOpacity(light: Bool) -> Double {
        let stops: (Double, Double, Double) = light ? (0.2, 0.5, 0.8) : (0, 0, 0.3)
        if percent <= 50 { return stops.0 + (stops.1 - stops.0) * percent / 50 }
        return stops.1 + (stops.2 - stops.1) * (percent - 50) / 50
    }
}

extension StripOrder {
    var displayName: String {
        switch self {
        case .pinnedFirst: return String(localized: "Pinned first")
        case .unreadFirst: return String(localized: "Unread first")
        }
    }

    var detail: String {
        switch self {
        case .pinnedFirst: return String(localized: "Pinned chats stay on the left, followed by your most recent chats.")
        case .unreadFirst: return String(localized: "Chats with new messages move to the front and go back to their place once read.")
        }
    }

    func apply(to chats: [ChatSummary]) -> [ChatSummary] {
        switch self {
        case .pinnedFirst:
            return chats
        case .unreadFirst:
            return chats.filter { $0.unread > 0 } + chats.filter { $0.unread == 0 }
        }
    }
}

extension UnreadBadgeStyle {
    var displayName: String {
        switch self {
        case .count: return String(localized: "Count", comment: "Unread badge style: show the number.")
        case .dot: return String(localized: "Dot", comment: "Unread badge style.")
        case .hidden: return String(localized: "Hidden", comment: "Unread badge style.")
        }
    }

    func badgeText(unread: Int) -> String? {
        guard unread > 0 else { return nil }
        switch self {
        case .count: return unread > 99 ? "99+" : "\(unread)"
        case .dot: return ""
        case .hidden: return nil
        }
    }
}

extension OutgoingBubbleTint {
    var displayName: String {
        switch self {
        case .green: return String(localized: "Green")
        case .glassTint: return String(localized: "Glass tint")
        case .neutral: return String(localized: "Neutral")
        }
    }

    static let opacity: Double = 0.35

    enum Resolved: Equatable {
        case systemGreen
        case custom(TintRGB)
        case accent
        case untinted
    }

    func resolved(glassTint stored: String?) -> Resolved {
        switch self {
        case .green: return .systemGreen
        case .glassTint: return GlassTint.rgb(for: stored).map(Resolved.custom) ?? .accent
        case .neutral: return .untinted
        }
    }
}

// MARK: - Support links

/// Opened in the browser only; the app makes no request to these URLs and adds no tracking parameters.
enum SupportLinks {
    /// A build can name its own web pages in Info.plist; such a build links to them instead of the repository.
    struct Pages: Equatable {
        let website: URL
        let privacy: URL
        let support: URL
    }

    /// All three keys must be https URLs, otherwise the build keeps the repository links.
    static func pages(info: [String: Any]?) -> Pages? {
        func url(_ key: String) -> URL? {
            guard let text = info?[key] as? String, let url = URL(string: text), url.scheme == "https" else { return nil }
            return url
        }
        guard let website = url("BellcoteWebsiteURL"), let privacy = url("BellcotePrivacyURL"),
              let support = url("BellcoteSupportURL") else { return nil }
        return Pages(website: website, privacy: privacy, support: support)
    }

    static let hosted = pages(info: Bundle.main.infoDictionary)
    static let gitHub = URL(string: "https://github.com/ahmetmemiguven/Bellcote")!

    /// nil when the build names its own pages: it shows no source links.
    static var repository: URL? { hosted == nil ? gitHub : nil }
    static var website: URL? { hosted?.website }
    static var privacy: URL { hosted?.privacy ?? URL(string: "https://github.com/ahmetmemiguven/Bellcote/blob/master/PRIVACY.md")! }
    #if NO_DONATION
    static let donation: URL? = nil
    #else
    static let donation: URL? = URL(string: "https://buymeacoffee.com/ahmetmemiguven")
    #endif
}

// MARK: - Glass tint

struct TintRGB: Equatable {
    var red: Double
    var green: Double
    var blue: Double

    var hex: String {
        func byte(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        red = Double((value >> 16) & 0xFF) / 255
        green = Double((value >> 8) & 0xFF) / 255
        blue = Double(value & 0xFF) / 255
    }

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

enum GlassTint {
    struct Preset: Identifiable, Equatable {
        let id: String
        let name: String
        let rgb: TintRGB
    }

    /// WhatsApp green is left out on purpose (design.md §8).
    static let presets: [Preset] = [
        Preset(id: "crimson", name: String(localized: "Crimson", comment: "Glass tint color."), rgb: TintRGB(hex: "#B3263A")!),
        Preset(id: "amber", name: String(localized: "Amber", comment: "Glass tint color."), rgb: TintRGB(hex: "#D9962B")!),
        Preset(id: "teal", name: String(localized: "Teal", comment: "Glass tint color."), rgb: TintRGB(hex: "#1F8A8A")!),
        Preset(id: "ocean", name: String(localized: "Ocean", comment: "Glass tint color."), rgb: TintRGB(hex: "#2A6FDB")!),
        Preset(id: "violet", name: String(localized: "Violet", comment: "Glass tint color."), rgb: TintRGB(hex: "#7B4FD6")!),
        Preset(id: "graphite", name: String(localized: "Graphite", comment: "Glass tint color."), rgb: TintRGB(hex: "#5A5F66")!),
    ]

    /// Low enough that the wallpaper shows through and text stays legible.
    static let opacity: Double = 0.35

    static func rgb(for stored: String?) -> TintRGB? {
        guard let stored, !stored.isEmpty else { return nil }
        if let preset = presets.first(where: { $0.id == stored }) { return preset.rgb }
        return TintRGB(hex: stored)
    }

    static func preset(for stored: String?) -> Preset? {
        presets.first { $0.id == stored }
    }
}

// MARK: - Demo chats

/// Sample chats for demo mode. (The name is from the removed Customization preview, which used them first.)
enum MenuBarPreviewModel {
    /// People's names stay in English in every language, like real contact names; group names are translated.
    static let sampleChats: [ChatSummary] = [
        ChatSummary(title: "Alex Morgan", avatar: "", pinned: true, unread: 0),
        ChatSummary(title: String(localized: "Family", comment: "Sample group chat in demo mode."), avatar: "", pinned: true, unread: 0),
        ChatSummary(title: "Emma Wilson", avatar: "", pinned: false, unread: 0),
        ChatSummary(title: "Sam Carter", avatar: "", pinned: false, unread: 0),
        ChatSummary(title: String(localized: "Project Team", comment: "Sample group chat in demo mode."), avatar: "", pinned: false, unread: 0),
        ChatSummary(title: "Zoe", avatar: "", pinned: false, unread: 0),
    ]
}
