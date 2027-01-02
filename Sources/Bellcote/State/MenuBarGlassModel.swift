import AppKit

/// Whether the menu bar glass runs. Without it the status item draws the icon itself and the popover has no glass flow.
enum MenuBarGlassPolicy {
    /// The pill's panel is on no screen, so macOS sends it no frames.
    static func stranded(panel: CGRect, screens: [CGRect]) -> Bool {
        !screens.contains { $0.intersects(panel) }
    }

    static func effects(reduceMotion: Bool, reduceTransparency: Bool) -> Bool { !reduceMotion && !reduceTransparency }

    @MainActor static var effectsNow: Bool {
        #if DEBUG
        // `-PlainMenuBar YES` shows what Reduce Motion and Reduce Transparency leave.
        if UserDefaults.standard.bool(forKey: "PlainMenuBar") { return false }
        #endif
        let workspace = NSWorkspace.shared
        return effects(reduceMotion: workspace.accessibilityDisplayShouldReduceMotion,
                       reduceTransparency: workspace.accessibilityDisplayShouldReduceTransparency)
    }

    /// The pill replaces the real icon with a blank one. Each display's menu bar has its own copy of the icon but
    /// there is only one panel, so with several displays the other copies would be empty.
    static func pill(effects: Bool, displays: Int) -> Bool { effects && displays == 1 }
}

/// A spring that keeps its speed when the target changes on the way.
struct GlassSpring: Equatable {
    var value: CGFloat
    var target: CGFloat
    var velocity: CGFloat = 0

    init(_ value: CGFloat) {
        self.value = value
        target = value
    }

    /// Exact solution over `dt`, so a dropped frame doesn't change the path.
    mutating func step(_ dt: CGFloat, response: CGFloat, damping: CGFloat) {
        let w = 2 * .pi / response
        let x = value - target
        let decay = exp(-damping * w * dt)
        if damping >= 1 {
            let c = velocity + w * x
            value = target + (x + c * dt) * exp(-w * dt)
            velocity = (velocity - c * w * dt) * exp(-w * dt)
        } else {
            let wd = w * (1 - damping * damping).squareRoot()
            let c = (velocity + damping * w * x) / wd
            let (s, k) = (sin(wd * dt), cos(wd * dt))
            value = target + decay * (x * k + c * s)
            velocity = decay * (velocity * k - (x * wd + damping * w * c) * s)
        }
    }

    func settled(_ tolerance: CGFloat = 0.2) -> Bool {
        abs(value - target) < tolerance && abs(velocity) < tolerance * 20
    }

    mutating func finish() {
        value = target
        velocity = 0
    }
}

enum MenuBarGlassLayout {
    static let avatar: CGFloat = 18
    static let pillHeight: CGFloat = 26
    static let inset: CGFloat = 4
    static let textGap: CGFloat = 6
    static let textInset: CGFloat = 10
    /// Shapes closer than this melt into each other.
    static let melt: CGFloat = 16
    static let dropDepth: CGFloat = 64

    /// `avatars` is 0 when the logo is shown instead of a stack.
    static func pillWidth(avatars: Int, textWidth: CGFloat) -> CGFloat {
        let images = AvatarStackLayout.width(count: max(1, avatars), size: avatar)
        return inset + images + (textWidth > 0 ? textGap + textWidth + textInset : inset)
    }
}
