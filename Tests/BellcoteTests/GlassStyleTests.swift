import Foundation
import SwiftUI
import Testing
@testable import Bellcote

struct GlassStyleTests {
    @Test func glassMaterializesUnlessMotionIsReduced() {
        #expect(Motion.glassKind(reduceMotion: false) == .materialize)
        #expect(Motion.glassKind(reduceMotion: true) == .identity)
    }

    @Test func reduceTransparencyDropsBubbleGlassAndClearMediaGlass() {
        #expect(GlassStyle.bubble(.regular, reduceTransparency: false) == .regular)
        #expect(GlassStyle.bubble(.regular, reduceTransparency: true) == .identity)
        #expect(GlassStyle.media(reduceTransparency: false) == .clear)
        #expect(GlassStyle.media(reduceTransparency: true) == .regular)
    }

    /// The tint can be any color the user picks, so the extremes count too. Primary text is 85% black or white.
    @Test(arguments: [nil, "#34C759", "#30D158", "#000000", "#FFFFFF", "#FFFF00", "#0000FF", "#FF0000", "#00FFFF"])
    func solidBubblesKeepTextLegible(hex: String?) {
        let tint = hex.flatMap(TintRGB.init(hex:))
        for dark in [false, true] {
            let fill = GlassStyle.solidFill(tint: tint, dark: dark)
            let ink = dark ? 1.0 : 0.0
            func over(_ c: Double) -> Double { ink * 0.85 + c * 0.15 }
            let text = TintRGB(red: over(fill.red), green: over(fill.green), blue: over(fill.blue))
            #expect(contrast(text, fill) >= 4.5, "tint \(hex ?? "none"), dark \(dark)")
        }
    }

    @Test func senderNamesStayLegibleOnSolidBubbles() {
        // Enough names to reach every palette color.
        let names = (0..<200).map { "Sender \($0)" }
        #expect(Set(names.map { SenderColor.color(for: $0) }).count == SenderColor.palette.count)
        for scheme in [ColorScheme.light, .dark] {
            var environment = EnvironmentValues()
            environment.colorScheme = scheme
            let fill = GlassStyle.solidFill(tint: nil, dark: scheme == .dark)
            for name in names {
                let c = SenderColor.color(for: name, solid: true).resolve(in: environment)
                let alpha = Double(c.opacity)
                func over(_ v: Float, _ base: Double) -> Double { Double(v) * alpha + base * (1 - alpha) }
                let text = TintRGB(red: over(c.red, fill.red), green: over(c.green, fill.green), blue: over(c.blue, fill.blue))
                #expect(contrast(text, fill) >= 4.5, "\(SenderColor.color(for: name)), \(scheme)")
            }
        }
    }

    private func contrast(_ a: TintRGB, _ b: TintRGB) -> Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func luminance(_ c: TintRGB) -> Double {
            0.2126 * linear(c.red) + 0.7152 * linear(c.green) + 0.0722 * linear(c.blue)
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}
