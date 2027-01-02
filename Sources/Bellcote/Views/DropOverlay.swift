import SwiftUI

struct DropOverlay: View {
    let chat: String?
    let enabled: Bool
    /// Shared with `SendConfirmCard`: on a drop that asks first, this glass shrinks into the card.
    /// Nil when it won't morph (no card, or Reduce Motion); then it dematerializes.
    var glassID: String?
    var glassNamespace: Namespace.ID?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var glow = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20)
        VStack(spacing: 8) {
            Image(systemName: enabled ? "arrow.down.doc" : "nosign")
                .font(.system(size: 30, weight: .regular))
            Text(enabled ? String(localized: "Drop to send") : String(localized: "Open a chat first"))
                .font(.headline)
            if enabled, let chat {
                Text(chat)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { if reduceTransparency { shape.fill(GlassStyle.solidColor(tint: enabled ? .systemGreen : nil)) } }
        // Inside the glass: over it, the chat view's glass container drew the glass on top of the border.
        .overlay {
            shape
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(enabled ? Color.green : Color.secondary)
                .shadow(color: .green.opacity(enabled && glow ? 0.7 : 0.25), radius: glow ? 10 : 4)
        }
        .glassEffect(reduceTransparency ? .identity : .regular.tint(.green.opacity(enabled ? 0.18 : 0.05)), in: shape)
        .modifier(SharedGlassID(id: glassID, namespace: glassNamespace))
        .glassEffectTransition(glassID != nil ? .matchedGeometry
                               : (reduceMotion ? .identity : .materialize))
        .padding(10)
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { glow = true }
        }
        .accessibilityElement(children: .combine)
    }
}
