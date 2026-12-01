import Foundation

enum ThemeMode: String, CaseIterable {
    case system, light, dark
}

enum NotificationMode: String, CaseIterable {
    case badge
    case label
    case fill
    case avatar
}

enum AnimationCharacter: String, CaseIterable {
    case a
    case b
}

/// Default ⌃⌥W avoids system shortcuts (⌃⌥Space switches the input source, ⌥⌘W closes windows in apps).
enum GlobalShortcut: String, CaseIterable {
    case controlOptionW
    case controlOptionCommandW
    case controlOptionB
    case off

    static let `default`: GlobalShortcut = .controlOptionW

    var displayName: String {
        switch self {
        case .controlOptionW: return "⌃⌥W"
        case .controlOptionCommandW: return "⌃⌥⌘W"
        case .controlOptionB: return "⌃⌥B"
        case .off: return String(localized: "Off")
        }
    }

    /// Carbon virtual key code (`kVK_ANSI_*`); nil when disabled.
    var keyCode: UInt32? {
        switch self {
        case .controlOptionW, .controlOptionCommandW: return 0x0D  // kVK_ANSI_W
        case .controlOptionB: return 0x0B                          // kVK_ANSI_B
        case .off: return nil
        }
    }

    var carbonModifiers: UInt32 {
        let control: UInt32 = 1 << 12, option: UInt32 = 1 << 11, command: UInt32 = 1 << 8
        switch self {
        case .controlOptionW, .controlOptionB: return control | option
        case .controlOptionCommandW: return control | option | command
        case .off: return 0
        }
    }
}

/// How dense the popover's glass is, 0–100 %: 0 is clear glass, 50 the default Liquid Glass, 100 frosted.
struct GlassDensity: Equatable {
    var percent: Double {
        didSet { percent = Self.clamp(percent) }
    }

    init(percent: Double) { self.percent = Self.clamp(percent) }

    static let clear = GlassDensity(percent: 0)
    static let regular = GlassDensity(percent: 50)
    static let frosted = GlassDensity(percent: 100)

    /// The three options this setting had before it was a slider.
    init?(legacy: String) {
        switch legacy {
        case "clear": self = .clear
        case "regular": self = .regular
        case "frosted": self = .frosted
        default: return nil
        }
    }

    private static func clamp(_ value: Double) -> Double { value.isFinite ? min(100, max(0, value)) : 50 }
}

enum StripOrder: String, CaseIterable {
    case pinnedFirst
    case unreadFirst
}

enum UnreadBadgeStyle: String, CaseIterable {
    case count
    case dot
    case hidden
}

enum OutgoingBubbleTint: String, CaseIterable {
    case green
    case glassTint
    case neutral
}

enum HapticPattern: String, CaseIterable {
    case off, single, double, triple, long
}

enum HapticStrength: String, CaseIterable {
    case light, normal, strong
}
