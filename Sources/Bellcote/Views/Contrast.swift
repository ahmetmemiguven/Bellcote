import SwiftUI

// MARK: - Increase Contrast

enum Contrast {
    /// Darker green under Increase Contrast (#00692F, about 7:1 against white text).
    static func badgeFill(_ contrast: ColorSchemeContrast) -> Color {
        contrast == .increased ? Color(red: 0, green: 0.41, blue: 0.18) : .green
    }

    static func selectionRing(_ contrast: ColorSchemeContrast) -> Color {
        contrast == .increased ? Color(red: 0, green: 0.41, blue: 0.18) : .green
    }

    static func secondary(_ contrast: ColorSchemeContrast) -> HierarchicalShapeStyle {
        contrast == .increased ? .primary : .secondary
    }
}

private struct ContrastBorder<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.overlay {
            if contrast == .increased {
                shape.strokeBorder(Color.primary.opacity(0.55), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func contrastBorder<S: InsettableShape>(_ shape: S) -> some View {
        modifier(ContrastBorder(shape: shape))
    }
}
