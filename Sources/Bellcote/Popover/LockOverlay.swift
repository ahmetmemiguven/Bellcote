import AppAccess
import AppKit
import SwiftUI

/// While the access policy blocks chat actions: hidden from VoiceOver, and disabled, so no control,
/// shortcut or text field underneath takes a key press.
struct AccessHidden<Content: View>: View {
    let state: AppState
    let content: Content

    var body: some View {
        let blocked = !state.accessPolicy.allowsChatActions
        content
            .accessibilityHidden(blocked)
            .disabled(blocked)
    }
}

/// The popover's root view. While locked it shows only the overlay to accessibility: the web view
/// underneath is merely transparent, and VoiceOver would otherwise read WhatsApp Web.
final class AccessRootView: NSView {
    weak var overlay: NSView?
    var isLocked: () -> Bool = { false }

    override func accessibilityChildren() -> [Any]? {
        if isLocked(), let overlay { return [overlay] }
        return super.accessibilityChildren()
    }
}

/// Covers the whole popover while the access policy shows the lock card: a within-window blur over
/// the strip, the web view and the native chats, with the access provider's card on top. It takes
/// every click, so nothing underneath can be used.
final class LockOverlay: NSView {
    private let blur = NSVisualEffectView()
    private let card: NSHostingView<AnyView>

    init(state: AppState, lockCard: @escaping () -> AnyView) {
        card = NSHostingView(rootView: AnyView(LockCardHost(state: state, lockCard: lockCard)))
        super.init(frame: .zero)
        // The overlay must never size the popover: with the default options an empty card reports a
        // zero ideal size and shrinks the window (PopoverController does the same for its content).
        card.sizingOptions = []
        blur.blendingMode = .withinWindow
        blur.material = .popover
        blur.state = .active
        for v in [blur, card] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
            NSLayoutConstraint.activate([
                v.topAnchor.constraint(equalTo: topAnchor),
                v.bottomAnchor.constraint(equalTo: bottomAnchor),
                v.leadingAnchor.constraint(equalTo: leadingAnchor),
                v.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Swallow clicks that miss the card instead of passing them to the chats underneath.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, frame.contains(point) else { return nil }
        return super.hitTest(point) ?? self
    }
}

private struct LockCardHost: View {
    let state: AppState
    let lockCard: () -> AnyView

    var body: some View {
        if state.accessPolicy.showsLockCard {
            lockCard()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
