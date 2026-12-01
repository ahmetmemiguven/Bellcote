import SwiftUI

/// "How to Use" in the Customization window: topic chips on top, then the chosen topic's picture and
/// numbered steps.
struct HowToUsePane: View {
    let state: AppState
    @State private var topic: GuideTopic = .signIn
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var context: GuideTopic.Context {
        GuideTopic.Context(shortcut: state.globalShortcut,
                           shortcutUnavailable: state.globalShortcutUnavailable,
                           opensMediaInApp: state.opensMediaInApp)
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .leading), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(GuideTopic.allCases) { item in
                    TopicChip(topic: item, selected: item == topic) { topic = item }
                }
            }
            .padding(12)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))

            VStack(alignment: .leading, spacing: 10) {
                Text(topic.title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                // A ZStack crossfades the two cards in place instead of stacking them during the change.
                ZStack(alignment: .topLeading) {
                    TopicCard(topic: topic, context: context)
                        .id(topic)
                        .transition(.opacity)
                }
            }
        }
        .animation(reduceMotion ? nil : Motion.morph(state.animationCharacter, reduceMotion: false), value: topic)
    }
}

private struct TopicChip: View {
    let topic: GuideTopic
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(topic.title, systemImage: topic.symbol)
                .font(.callout)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.07)))
                .overlay(Capsule().strokeBorder(selected ? Color.accentColor.opacity(0.7) : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct TopicCard: View {
    let topic: GuideTopic
    let context: GuideTopic.Context

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DiagramView(diagram: topic.diagram(shortcut: context.shortcut))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
                .padding(10)
                .accessibilityHidden(true)

            ForEach(Array(topic.steps(context).enumerated()), id: \.offset) { index, step in
                Divider().padding(.horizontal, 10)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: "\(index + 1)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.accentColor))
                        .accessibilityHidden(true)
                    Text(step)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .accessibilityElement(children: .combine)
            }

            if topic.showsShortcutTable {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    ForEach(ShortcutReference.popover) { item in
                        GridRow {
                            KeyCap(text: item.keys)
                            Text(item.action)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.leading, 42)
                .padding([.trailing, .bottom], 12)
            }
        }
        .padding(.bottom, 4)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Start → middle → end, like "key → recording pill → typed text".
private struct DiagramView: View {
    let diagram: GuideDiagram

    var body: some View {
        HStack(spacing: 14) {
            start
            arrow
            HStack(spacing: 8) {
                Image(systemName: diagram.middle)
                    .foregroundStyle(Color.accentColor)
                Capsule().fill(Color.primary.opacity(0.35)).frame(width: 70, height: 4)
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.15)))
            arrow
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: diagram.end)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Capsule().fill(Color.primary.opacity(0.35)).frame(width: 84, height: 4)
                Capsule().fill(Color.primary.opacity(0.25)).frame(width: 56, height: 4)
            }
            .padding(10)
            .frame(width: 110, height: 60, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.15)))
        }
    }

    @ViewBuilder private var start: some View {
        Group {
            switch diagram.start {
            case .key(let text):
                Text(text)
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            case .symbol(let name):
                Image(systemName: name)
                    .font(.title3)
            }
        }
        .frame(width: 52, height: 48)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.2)))
    }

    private var arrow: some View {
        Image(systemName: "arrow.right")
            .foregroundStyle(.secondary)
    }
}
