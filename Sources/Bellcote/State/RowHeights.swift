import CoreGraphics

/// The heights of the chat's drawn rows, so that a row above the screen can grow or shrink without moving what the
/// user is reading: a photo takes its real height only once its thumbnail lands, often after the row went in.
/// A plain class that no view reads, so writing to it from scroll callbacks draws nothing again.
@MainActor final class RowHeights {
    /// The list's top padding and the "Earlier messages" row above the first message.
    static let header: CGFloat = 10 + headerRow + stackSpacing
    static let headerRow: CGFloat = 24
    /// Between two rows.
    static let spacing: CGFloat = 8
    /// Between the rows as a whole and what is above and below them, and between a day separator and its message.
    static let stackSpacing: CGFloat = 6

    /// The list's distance from its start: the first visible point below the strip.
    var offset: CGFloat = 0
    /// The empty space above the first drawn row, where other rows were.
    var gap: CGFloat = 0
    /// Rows just went in or out above, and the offset was kept by the change of the whole height. That covers
    /// every row that changed in the same layout.
    var covered = false
    private var heights: [String: CGFloat] = [:]

    /// Takes a row's new height. Returns where to scroll when the row is wholly above the screen, else nil.
    /// Several rows can change in one layout: each call builds on the offset the one before asked for.
    func changed(_ id: String, to height: CGFloat, drawn: [String], keeps: Bool) -> CGFloat? {
        let old = heights.updateValue(height, forKey: id)
        guard keeps, !covered, let old, old != height, let index = drawn.firstIndex(of: id) else { return nil }
        let above = drawn[..<index].reduce(Self.header + gap) { $0 + (heights[$1] ?? 0) + Self.spacing }
        guard above + old <= offset else { return nil }
        offset = max(0, offset + height - old)
        return offset
    }

    /// What these rows take in the list, with the spacing after each.
    func height(of rows: [String]) -> CGFloat {
        rows.reduce(0) { $0 + (heights[$1] ?? 0) + Self.spacing }
    }

    /// Which drawn rows are on screen or at most `distance` above or below it. Rows not measured yet count as nothing.
    func near(_ distance: CGFloat, of offset: CGFloat, screen: CGFloat, drawn: [String]) -> Range<Int> {
        var y = Self.header + gap, first = drawn.count, end = 0
        for (index, id) in drawn.enumerated() {
            let bottom = y + (heights[id] ?? 0)
            if bottom >= offset - distance, y <= offset + screen + distance {
                first = min(first, index)
                end = index + 1
            }
            y = bottom + Self.spacing
        }
        return first < end ? first..<end : 0..<drawn.count
    }

    #if DEBUG
    /// Top edges of the drawn rows, for `ScrollBench`.
    func tops(_ drawn: [String]) -> [(id: String, top: CGFloat)] {
        var y = Self.header + gap
        return drawn.map { id in
            defer { y += (heights[id] ?? 0) + Self.spacing }
            return (id, y)
        }
    }
    #endif

    func reset() {
        heights = [:]
        offset = 0
        gap = 0
        covered = false
    }
}
