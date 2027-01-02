import SwiftUI

// MARK: - Increase Contrast

enum Contrast {
    /// Darker green under Increase Contrast (#00692F, about 7:1 against white text).
    static func badgeFill(_ contrast: ColorSchemeContrast) -> Color {
        contrast == .increased ? Color(red: 0, green: 0.41, blue: 0.18) : .green
    }

    /// `solid`: on a solid fill (Reduce Transparency), where secondary gray falls below 4.5:1.
    static func secondary(_ contrast: ColorSchemeContrast, solid: Bool = false) -> HierarchicalShapeStyle {
        contrast == .increased || solid ? .primary : .secondary
    }
}

private struct ContrastBorder<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.overlay {
            if contrast == .increased {
                // The inner half of a 2 pt stroke: `strokeBorder` needs an InsettableShape, which ConcentricRectangle isn't.
                shape.stroke(Color.primary.opacity(0.55), lineWidth: 2)
                    .clipShape(shape)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func contrastBorder<S: Shape>(_ shape: S) -> some View {
        modifier(ContrastBorder(shape: shape))
    }
}
