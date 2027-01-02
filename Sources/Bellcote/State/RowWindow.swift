import Foundation

/// Which rows of the open chat the list draws: from `floor` (the oldest drawn row) to `ceiling` (the newest
/// drawn row, or the newest row of the chat). The list isn't lazy (see NativeChatView), so every drawn row
/// costs on every scrolled frame; with a few hundred rows (glass bubbles, stickers, files) scrolling dropped
/// to 20–40 frames a second.
///
/// The window starts with the newest `initial` rows. As the user scrolls, rows come in above (`reveal`) and below
/// (`extendDown`) a few at a time, and once the scroll is still, rows far from the screen drop out on both sides.
/// Rows loaded from WhatsApp stay above the floor at first and are drawn the same way.
struct RowWindow: Equatable {
    static let initial = 50
    /// A chat just opened draws only this many, a screen or two. All `initial` rows at once held up the main
    /// thread for 0.4 s, in the middle of the strip's animation.
    static let first = 24
    /// Rows per layout during a scroll. A new row takes about 4 ms to build, and every drawn row a little to move;
    /// 40 at once froze the list.
    static let step = 4
    /// Rows per layout while the list is still, where a late frame doesn't show.
    static let idleStep = 8
    /// Screens of rows drawn above and below the visible ones: while the list is still, enough for a flick; during a
    /// scroll, rows go in only when there are fewer than this left.
    static let idleLead: CGFloat = 2.5
    static let scrollLead: CGFloat = 0.5
    /// The same where rows that dropped out left an empty space.
    static let gapLead: CGFloat = 1.5
    /// Rows further away than this drop out, once there are `trimStep` of them.
    static let trimLead: CGFloat = 3.5
    static let trimStep = 12

    /// The oldest drawn row. Nil until the first rows arrive, then pinned to a row id, so a new message
    /// grows the window instead of pushing its top row out (which moved what the user was reading).
    private(set) var floor: String?
    /// The newest drawn row while the newest rows are left out; nil draws through the newest row.
    private(set) var ceiling: String?

    func start(in rows: [ChatMessage]) -> Int {
        if let floor, let index = rows.firstIndex(where: { $0.id == floor }) { return index }
        return max(0, rows.count - Self.initial)
    }

    /// Index of the newest drawn row (or -1 for no rows).
    func end(in rows: [ChatMessage]) -> Int {
        if let ceiling, let index = rows.lastIndex(where: { $0.id == ceiling }), index >= start(in: rows) {
            return index
        }
        return rows.count - 1
    }

    func drawn(_ rows: [ChatMessage]) -> ArraySlice<ChatMessage> {
        guard !rows.isEmpty else { return [] }
        return rows[start(in: rows)...end(in: rows)]
    }

    /// Rows above the drawn ones.
    func hasHidden(_ rows: [ChatMessage]) -> Bool {
        start(in: rows) > 0
    }

    /// Rows below the drawn ones: the bottom of the list isn't the newest message.
    func hasHiddenBelow(_ rows: [ChatMessage]) -> Bool {
        !rows.isEmpty && end(in: rows) < rows.count - 1
    }

    /// Follows the list from `old` to `new`.
    mutating func update(old: [ChatMessage], new: [ChatMessage]) {
        guard !new.isEmpty else { floor = nil; ceiling = nil; return }
        let oldIDs = MessageListChange.messageIDs(old), newIDs = MessageListChange.messageIDs(new)
        if old.isEmpty || MessageListChange.isReplacement(old: oldIDs, new: newIDs) {
            showNewest(new)
            return
        }
        let oldStart = start(in: old)
        let oldDrawn = old.isEmpty ? [] : Array(old[oldStart...end(in: old)])
        let newSet = Set(new.map(\.id))
        // Older rows came in above: the floor is a message from now on. A notice can move up with them, to the very
        // start of the chat, and would draw them all at once.
        if MessageListChange.isFrontInsert(old: oldIDs, new: newIDs), oldDrawn.first?.system == true,
           let message = oldDrawn.first(where: { !$0.system && newSet.contains($0.id) }) {
            floor = message.id
        } else if floor.map({ !newSet.contains($0) }) ?? true {
            // The floor row is gone (deleted, or WhatsApp dropped it): keep the first drawn row that's left.
            floor = oldDrawn.first(where: { newSet.contains($0.id) })?.id ?? new[max(0, new.count - Self.initial)].id
        }
        if let ceiling, !newSet.contains(ceiling) {
            self.ceiling = oldDrawn.last(where: { newSet.contains($0.id) })?.id
        }
    }

    /// Draws up to `count` more of the rows above. False when every row is drawn already.
    @discardableResult
    mutating func reveal(_ rows: [ChatMessage], count: Int = Self.step) -> Bool {
        let s = start(in: rows)
        guard s > 0 else { return false }
        floor = rows[max(0, s - count)].id
        return true
    }

    /// Draws up to `count` more of the rows below. They go in under the screen, so nothing moves.
    @discardableResult
    mutating func extendDown(_ rows: [ChatMessage], count: Int = Self.step) -> Bool {
        guard hasHiddenBelow(rows) else { return false }
        let next = end(in: rows) + count
        ceiling = next >= rows.count - 1 ? nil : rows[next].id
        return true
    }

    /// Keeps the newest `count` of the drawn rows. It moves the content, so the caller keeps the offset.
    @discardableResult
    mutating func trimAbove(_ rows: [ChatMessage], keeping count: Int) -> Bool {
        let s = start(in: rows), e = end(in: rows)
        guard !rows.isEmpty, count > 0, e - s + 1 > count else { return false }
        floor = rows[e - count + 1].id
        return true
    }

    /// The newest `count` rows, as for a chat that was just opened.
    mutating func showNewest(_ rows: [ChatMessage], count: Int = Self.initial) {
        ceiling = nil
        floor = rows.isEmpty ? nil : rows[max(0, rows.count - count)].id
    }

    /// Keeps the oldest `count` of the drawn rows. Never in the same step as rows going in above: the offset fix
    /// adds the height change, which must be the added rows alone.
    @discardableResult
    mutating func trimBelow(_ rows: [ChatMessage], keeping count: Int) -> Bool {
        let s = start(in: rows), e = end(in: rows)
        guard !rows.isEmpty, count > 0, e - s + 1 > count else { return false }
        ceiling = rows[s + count - 1].id
        return true
    }
}
