import SwiftUI

/// Between the messages and the chat strip: messages blur and fade towards the popover's top, so a photo
/// doesn't clash with the chat names. Solid under Reduce Transparency.
struct StripBacking: View {
    /// The fade goes on a little below the strip.
    private static let fade: CGFloat = 34

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let strip = PopoverController.stripHeight
        ZStack(alignment: .top) {
            if reduceTransparency {
                Rectangle()
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .frame(height: strip)
            } else {
                Rectangle()
                    .fill(.regularMaterial)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                                 .init(color: .black, location: 0.6),
                                                 .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(height: strip + Self.fade)
                    .allowsHitTesting(false)
            }
            // A message under the strip takes no pointer: no hover buttons behind the chats.
            Color.clear
                .frame(height: strip)
                .contentShape(Rectangle())
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}
