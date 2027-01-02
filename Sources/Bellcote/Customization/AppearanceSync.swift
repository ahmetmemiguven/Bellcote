import AppKit
import SwiftUI

// MARK: - Appearance sync

extension ThemeMode {
    var appearanceName: NSAppearance.Name? {
        switch self {
        case .system: return nil
        case .light: return .aqua
        case .dark: return .darkAqua
        }
    }
}

extension TintRGB {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    init?(_ color: Color) {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(red: Double(c.redComponent), green: Double(c.greenComponent), blue: Double(c.blueComponent))
    }
}

extension GlassDensity {
    var glass: Glass { usesClearGlass ? .clear : .regular }
    var style: NSGlassEffectView.Style { usesClearGlass ? .clear : .regular }
}

extension OutgoingBubbleTint {
    func glass(glassTint: String?) -> Glass {
        switch resolved(glassTint: glassTint) {
        case .systemGreen: return .regular.tint(.green.opacity(Self.opacity))
        case .custom(let rgb): return .regular.tint(rgb.color.opacity(Self.opacity))
        case .accent: return .regular.tint(Color.accentColor.opacity(Self.opacity))
        case .untinted: return .regular
        }
    }

    func bubbleStyle(glassTint: String?) -> BubbleStyle {
        let tint: NSColor? = switch resolved(glassTint: glassTint) {
        case .systemGreen: .systemGreen
        case .custom(let rgb): rgb.nsColor
        case .accent: .controlAccentColor
        case .untinted: nil
        }
        return BubbleStyle(glass: glass(glassTint: glassTint), fill: GlassStyle.solidColor(tint: tint))
    }
}

/// `updateLayer` also runs on appearance changes, so the color and opacity follow light/dark by themselves.
final class FrostView: NSView {
    var density: GlassDensity = .regular {
        didSet { needsDisplay = true }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let light = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua
        layer?.backgroundColor = NSColor.windowBackgroundColor
            .withAlphaComponent(density.frostOpacity(light: light)).cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@MainActor final class AppearanceSync {
    private let state: AppState
    private let glassRoots: @MainActor () -> [NSView]
    /// Called after the glass tint changes (not on the first apply).
    var onTintChange: (() -> Void)?
    private var appliedTint: String??

    init(state: AppState, glassRoots: @escaping @MainActor () -> [NSView]) {
        self.state = state
        self.glassRoots = glassRoots
        apply()
        observe()
    }

    private func observe() {
        withObservationTracking {
            _ = state.themeMode
            _ = state.glassTint
            _ = state.glassDensity
        } onChange: { [weak self] in
            // onChange fires before the change lands; read the new value on the next main-queue turn.
            DispatchQueue.main.async {
                guard let self else { return }
                self.apply()
                self.observe()
            }
        }
    }

    private func apply() {
        if let applied = appliedTint, applied != state.glassTint { onTintChange?() }
        appliedTint = .some(state.glassTint)
        NSApp.appearance = state.themeMode.appearanceName.flatMap(NSAppearance.init(named:))
        let tint = GlassTint.rgb(for: state.glassTint)?.nsColor.withAlphaComponent(GlassTint.opacity)
        for root in glassRoots() {
            if let glass = Self.rootGlass(in: root) {
                glass.tintColor = tint
                glass.style = state.glassDensity.style
            }
            Self.firstView(of: FrostView.self, in: root)?.density = state.glassDensity
        }
    }

    static func rootGlass(in view: NSView) -> NSGlassEffectView? {
        firstView(of: NSGlassEffectView.self, in: view)
    }

    /// Also searches `NSGlassEffectView.contentView`, which isn't among the subviews.
    static func firstView<T: NSView>(of type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        var children = view.subviews
        if let content = (view as? NSGlassEffectView)?.contentView, !children.contains(content) {
            children.append(content)
        }
        for sub in children {
            if let match = firstView(of: type, in: sub) { return match }
        }
        return nil
    }
}
