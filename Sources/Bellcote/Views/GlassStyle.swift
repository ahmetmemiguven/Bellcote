import SwiftUI

// MARK: - Glass style

/// The glass and solid surfaces shared by bubbles, cards and the controls drawn over media.
enum GlassStyle {
    /// Under Reduce Transparency a bubble has no glass; `bubbleSurface` puts a solid fill there instead.
    static func bubble(_ glass: Glass, reduceTransparency: Bool) -> Glass {
        reduceTransparency ? .identity : glass
    }

    /// Controls over photos and videos: clear glass, so the picture stays visible through them.
    static func media(reduceTransparency: Bool) -> Glass {
        reduceTransparency ? .regular : .clear
    }

    // MARK: Solid fills

    /// Opaque, with at least 4.5:1 against black text in light mode and white text in dark mode for any tint.
    static func solidFill(tint: TintRGB?, dark: Bool) -> TintRGB {
        let base = dark ? 0.14 : 0.91
        guard let tint else { return TintRGB(red: base, green: base, blue: base) }
        // Less tint in dark mode: a white or yellow one would bring the fill too close to the white text.
        let amount = dark ? 0.28 : OutgoingBubbleTint.opacity
        func mix(_ value: Double) -> Double { base + (value - base) * amount }
        return TintRGB(red: mix(tint.red), green: mix(tint.green), blue: mix(tint.blue))
    }

    /// `solidFill` following light and dark mode; the tint may be a dynamic color (system green, the accent).
    static func solidColor(tint: NSColor?) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            var rgb: TintRGB?
            appearance.performAsCurrentDrawingAppearance { rgb = tint.flatMap { TintRGB(Color(nsColor: $0)) } }
            return solidFill(tint: rgb, dark: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua).nsColor
        })
    }
}

/// A bubble's glass, and the solid fill that replaces it under Reduce Transparency.
struct BubbleStyle {
    let glass: Glass
    let fill: Color

    static let incoming = BubbleStyle(glass: .regular, fill: GlassStyle.solidColor(tint: nil))
    static let outgoingGreen = OutgoingBubbleTint.green.bubbleStyle(glassTint: nil)
}

private struct BubbleSurface<S: Shape>: ViewModifier {
    let style: BubbleStyle
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content
            .glassEffect(GlassStyle.bubble(style.glass, reduceTransparency: reduceTransparency), in: shape)
            .background { if reduceTransparency { shape.fill(style.fill) } }
    }
}

/// Link blue falls below 4.5:1 on a tinted solid fill; links are underlined, so they can take the text color there.
private struct SolidBubbleLinks: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.tint(reduceTransparency ? Color.primary : nil)
    }
}

// MARK: - Cards

extension Shape where Self == ConcentricRectangle {
    /// Cards near the popover's edge: their corners follow the popover's, never tighter than 12 pt.
    static var popoverCard: ConcentricRectangle { .rect(corners: .concentric(minimum: 12), isUniform: true) }
}

/// A card's or banner's glass. It must sit in a `GlassEffectContainer` that stays while the card comes and goes.
/// The glass materializes and the content follows.
private struct GlassCard<S: Shape>: ViewModifier {
    let glass: Glass
    let shape: S
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentShown = false

    func body(content: Content) -> some View {
        let fadesIn = Motion.style(reduceMotion: reduceMotion) == .smooth
        content
            .opacity(contentShown || !fadesIn ? 1 : 0)
            .glassEffect(glass, in: shape)
            .glassEffectTransition(Motion.glassTransition(reduceMotion: reduceMotion))
            .contrastBorder(shape)
            .onAppear {
                withAnimation(fadesIn ? .smooth(duration: 0.25).delay(0.1) : nil) { contentShown = true }
            }
    }
}

// MARK: - Over media

/// A clear-glass control over a photo or video, on a soft dim so its glyph reads on bright pictures.
/// It has its own container: in the message list's, glass samples what is behind the whole list instead of the
/// picture. Dark in both modes, because light clear glass washes out a white glyph. Under Reduce Transparency the
/// glass is regular and the glyph follows light and dark mode.
private struct MediaControl<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        GlassEffectContainer {
            content
                .foregroundStyle(reduceTransparency ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
                .glassEffect(GlassStyle.media(reduceTransparency: reduceTransparency), in: shape)
        }
        .environment(\.colorScheme, reduceTransparency ? colorScheme : .dark)
        .background {
            if !reduceTransparency {
                RadialGradient(colors: [.black.opacity(0.3), .clear], center: .center, startRadius: 8, endRadius: 40)
                    .frame(width: 80, height: 80)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func bubbleSurface(_ style: BubbleStyle, in shape: some Shape) -> some View {
        modifier(BubbleSurface(style: style, shape: shape))
    }

    func solidBubbleLinks() -> some View {
        modifier(SolidBubbleLinks())
    }

    func glassCard(_ glass: Glass = .regular, in shape: some Shape = .popoverCard) -> some View {
        modifier(GlassCard(glass: glass, shape: shape))
    }

    func mediaControl(in shape: some Shape = Circle()) -> some View {
        modifier(MediaControl(shape: shape))
    }
}
