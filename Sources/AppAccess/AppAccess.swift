import SwiftUI

/// Whether the app may be used right now. Builds without an access provider are always `.open`.
public enum AccessState: String, Sendable, Equatable, CaseIterable {
    /// Full use.
    case open
    /// Not available yet: nothing is loaded and only the provider's card is shown.
    case notStarted
    /// No longer available: the session stays signed in, but chats are blurred behind the card.
    case ended
}

/// What the app does in each `AccessState`.
public struct AccessPolicy: Equatable, Sendable {
    /// Load WhatsApp Web in the hidden web view.
    public let loadsWhatsApp: Bool
    /// Show the provider's `lockCard()` in the popover and the Customization window.
    public let showsLockCard: Bool
    /// Blur the popover's chat content and hide it from hit testing and VoiceOver.
    public let blursContent: Bool
    /// Notification banners, menu bar previews, badges and haptics for new messages.
    public let deliversAlerts: Bool
    /// Opening, searching and switching chats (⌘1…⌘9, ⌘F, banners).
    public let allowsChatActions: Bool

    public init(loadsWhatsApp: Bool, showsLockCard: Bool, blursContent: Bool,
                deliversAlerts: Bool, allowsChatActions: Bool) {
        self.loadsWhatsApp = loadsWhatsApp
        self.showsLockCard = showsLockCard
        self.blursContent = blursContent
        self.deliversAlerts = deliversAlerts
        self.allowsChatActions = allowsChatActions
    }

    public static func `for`(_ state: AccessState) -> AccessPolicy {
        switch state {
        case .open:
            AccessPolicy(loadsWhatsApp: true, showsLockCard: false, blursContent: false,
                         deliversAlerts: true, allowsChatActions: true)
        case .notStarted:
            AccessPolicy(loadsWhatsApp: false, showsLockCard: true, blursContent: false,
                         deliversAlerts: false, allowsChatActions: false)
        case .ended:
            AccessPolicy(loadsWhatsApp: true, showsLockCard: true, blursContent: true,
                         deliversAlerts: false, allowsChatActions: false)
        }
    }
}

/// Decides the app's `AccessState` and draws the card shown while it is not `.open`.
@MainActor public protocol AccessProvider: AnyObject {
    var state: AccessState { get }
    /// Called on the main actor whenever `state` changes after `activate()`.
    var onChange: ((AccessState) -> Void)? { get set }
    /// Starts the provider; called once at launch.
    func activate()
    /// The card shown over the popover and at the top of the Customization window.
    func lockCard() -> AnyView
    /// A page of the provider's own in the Customization window, with its own sidebar entry (nil: none).
    func providerPage() -> ProviderPage?
    /// A section of the provider's own at the end of the Welcome window (nil: none).
    func onboardingSection() -> AnyView?
    /// A beta build, whose Welcome window also shows "What to Test".
    var isTestBuild: Bool { get }
}

public extension AccessProvider {
    func providerPage() -> ProviderPage? { nil }
    func onboardingSection() -> AnyView? { nil }
    var isTestBuild: Bool { false }
}

/// Opens the Welcome window, e.g. from the provider's card in the popover. The app wires `open`.
@MainActor public enum OnboardingRequest {
    public static var open: () -> Void = {}
}

/// A Customization page supplied by the access provider: its sidebar title, SF Symbol and content.
public struct ProviderPage {
    public let title: String
    public let symbol: String
    public let content: AnyView

    public init(title: String, symbol: String, content: AnyView) {
        self.title = title
        self.symbol = symbol
        self.content = content
    }
}

/// The default provider: always open, no card.
@MainActor public final class OpenAccess: AccessProvider {
    public let state: AccessState = .open
    public var onChange: ((AccessState) -> Void)?
    public init() {}
    public func activate() {}
    public func lockCard() -> AnyView { AnyView(EmptyView()) }
}

/// Keeps the transient popover open while a system sheet the provider started has focus. Such a sheet
/// can run in another process, so clicking into it deactivates the app. Holds are counted, so overlapping
/// ones can end in any order.
@MainActor public enum PopoverHold {
    /// Adds +1 or -1 to the app's hold count; the app wires it to `GlassPopover.providerHolds`.
    public static var adjust: (Int) -> Void = { _ in }

    /// Holds the popover open and returns the call that releases this hold (once).
    public static func begin() -> () -> Void {
        adjust(1)
        var released = false
        return {
            guard !released else { return }
            released = true
            adjust(-1)
        }
    }
}
