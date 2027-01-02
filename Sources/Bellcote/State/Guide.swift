import Foundation

/// Topics of the "How to Use" page in the Settings window. The steps describe the app as it
/// works today; keep them in line with the README when a feature changes.
enum GuideTopic: String, CaseIterable, Identifiable {
    case signIn
    case chats
    case messages
    case media
    case menuBar
    case keyboard
    case account

    var id: String { rawValue }

    var title: String {
        switch self {
        case .signIn: return String(localized: "Signing in", comment: "How to Use topic.")
        case .chats: return String(localized: "Chats & search", comment: "How to Use topic.")
        case .messages: return String(localized: "Sending & replying", comment: "How to Use topic.")
        case .media: return String(localized: "Photos & files", comment: "How to Use topic.")
        case .menuBar: return String(localized: "The menu bar icon", comment: "How to Use topic.")
        case .keyboard: return String(localized: "Shortcuts", comment: "How to Use topic.")
        case .account: return String(localized: "Logging out", comment: "How to Use topic.")
        }
    }

    var symbol: String {
        switch self {
        case .signIn: return "qrcode"
        case .chats: return "bubble.left.and.bubble.right"
        case .messages: return "paperplane"
        case .media: return "photo.on.rectangle.angled"
        case .menuBar: return "menubar.rectangle"
        case .keyboard: return "keyboard"
        case .account: return "rectangle.portrait.and.arrow.right"
        }
    }

    /// The small "from → through → to" picture above the steps.
    func diagram(shortcut: GlobalShortcut) -> GuideDiagram {
        switch self {
        case .signIn: return GuideDiagram(start: .symbol("iphone"), middle: "qrcode", end: "bubble.left.and.bubble.right")
        case .chats: return GuideDiagram(start: .key("⌘F"), middle: "magnifyingglass", end: "text.bubble")
        case .messages: return GuideDiagram(start: .key("↩"), middle: "arrowshape.turn.up.left", end: "bubble.right")
        case .media: return GuideDiagram(start: .symbol("doc.on.doc"), middle: "arrow.down.to.line", end: "checkmark.rectangle")
        case .menuBar: return GuideDiagram(start: .symbol("menubar.rectangle"), middle: "person.2.circle", end: "bubble.left")
        case .keyboard:
            let key = shortcut == .off ? "⌘," : shortcut.displayName
            return GuideDiagram(start: .key(key), middle: "macwindow", end: "keyboard")
        case .account: return GuideDiagram(start: .symbol("rectangle.portrait.and.arrow.right"), middle: "qrcode", end: "iphone")
        }
    }

    /// The settings that change what a step says.
    struct Context: Equatable {
        var shortcut: GlobalShortcut = .controlOptionW
        var shortcutUnavailable = false
        var opensMediaInApp = true
    }

    func steps(shortcut: GlobalShortcut) -> [String] {
        steps(Context(shortcut: shortcut))
    }

    func steps(_ context: Context) -> [String] {
        let shortcut = context.shortcut
        switch self {
        case .signIn:
            return [
                String(localized: "Click the Bellcote icon in the menu bar. Until you sign in, the popover shows WhatsApp's QR code."),
                String(localized: "On your phone, open WhatsApp → Linked Devices and tap Link a Device."),
                String(localized: "Scan the code. Your chats appear in the strip once WhatsApp has loaded; the first sync can take a few minutes."),
                String(localized: "Your phone lists this Mac as Safari, because Bellcote runs WhatsApp Web in the background."),
            ]
        case .chats:
            return [
                String(localized: "The strip at the top shows pinned and recent chats, with a badge for unread messages. Click one to open it: it moves to the front and shows its name and a × to close it."),
                String(localized: "Click + or press ⌘F to turn the strip into a search field. Use ↑ ↓ and Return to open a result, and Esc to go back."),
                String(localized: "Scroll to the top of a chat, or click Earlier messages, to load older messages."),
            ]
        case .messages:
            return [
                String(localized: "Type in the box at the bottom and press Return to send. A draft stays with its chat while you switch."),
                String(localized: "Rest the pointer on a message to reply or react. You can also swipe a bubble to the right with two fingers, or right-click it."),
                String(localized: "The quoted message shows above the box. Esc cancels the reply."),
                String(localized: "With nothing typed, the send button is a microphone. Click it to record a voice message, then pause, delete or send it."),
            ]
        case .media:
            return [
                String(localized: "Drop photos, videos or files on the popover, or drag them onto the menu bar icon to open it first. You can also paste them with ⌘V."),
                String(localized: "A card shows who gets them. Return sends and Esc cancels; you can turn the card off in Chats & Media."),
                context.opensMediaInApp
                    ? String(localized: "Click a photo or video to open it in the viewer. Hover it for the Save button, or drag it to Finder.")
                    : String(localized: "Click a photo or video to open it in Preview or QuickTime Player. Turn on Open photos and videos in Bellcote in Chats & Media to use the viewer instead. You can also drag it to Finder."),
                String(localized: "Saved files go to Downloads, or to the folder you choose in Chats & Media. Right-click a photo, video or file for Open, Save, Save As and Show in Finder."),
            ]
        case .menuBar:
            return [
                String(localized: "New messages show on the menu bar icon. Notification Center banners are optional, in Settings → Notifications. The count resets when you open the popover."),
                String(localized: "Right-click the icon → Notification Mode to choose a badge, the sender's name, an icon fill or the latest senders' avatars."),
                String(localized: "With avatars, hover or scroll over the stack and click a face to open that chat."),
            ]
        case .keyboard:
            let first: String
            if shortcut == .off {
                first = String(localized: "The global shortcut is off. Choose one in Keyboard to open Bellcote from any app.")
            } else if context.shortcutUnavailable {
                first = String(localized: "\(shortcut.displayName) is in use by another app, so it doesn't open Bellcote. Choose another shortcut in Keyboard.")
            } else {
                first = String(localized: "Press \(shortcut.displayName) in any app to open or close the popover.")
            }
            return [
                first,
                String(localized: "These shortcuts work while the popover is open:"),
            ]
        case .account:
            return [
                String(localized: "Right-click the menu bar icon → Log Out of WhatsApp…, or use WhatsApp account in Account & System."),
                String(localized: "After you confirm, Bellcote logs out through WhatsApp itself, so this Mac also leaves Linked Devices on your phone."),
                String(localized: "The account's chats, drafts and media cache are removed from this Mac, and the QR code shows again."),
                String(localized: "To reconnect, scan the new code the same way as the first time."),
            ]
        }
    }

    /// The Shortcuts topic lists the popover's shortcuts under its steps.
    var showsShortcutTable: Bool { self == .keyboard }
}

struct GuideDiagram: Equatable {
    enum Start: Equatable {
        case key(String)
        case symbol(String)
    }

    let start: Start
    let middle: String
    let end: String
}
