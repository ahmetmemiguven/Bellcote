import Foundation

/// Which rows of the open chat the list draws: from `floor` (the oldest drawn row) to `ceiling` (the newest
/// drawn row, or the newest row of the chat). The list isn't lazy (see NativeChatView), so every drawn row
/// costs on every scrolled frame; with a few hundred rows (glass bubbles, stickers, files) scrolling dropped
/// to 20–40 frames a second.
///
/// The window starts with the newest `initial` rows. Scrolled to its top, it grows by `step` above; once
/// that has settled, past `maximum` rows the newest drop out below, far under the screen (`trimBelow`).
/// Scrolled back down, they come back below (`extendDown`), and at the bottom the window is cut back to
/// `initial` (`trim`). Rows loaded from WhatsApp while the whole list was drawn are drawn too: the user
/// asked for them.
struct RowWindow: Equatable {
    static let initial = 80
    static let step = 40
    static let maximum = 120
    /// Back at the bottom, a window of more rows than this is cut back to `initial`.
    static let trimAbove = 110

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
        // Older rows loaded while the whole list was drawn: the user asked for them, so draw them.
        if oldStart == 0, MessageListChange.isFrontInsert(old: oldIDs, new: newIDs) {
            floor = new[0].id
        } else if floor.map({ !newSet.contains($0) }) ?? true {
            // The floor row is gone (deleted, or WhatsApp dropped it): keep the first drawn row that's left.
            floor = oldDrawn.first(where: { newSet.contains($0.id) })?.id ?? new[max(0, new.count - Self.initial)].id
        }
        if let ceiling, !newSet.contains(ceiling) {
            self.ceiling = oldDrawn.last(where: { newSet.contains($0.id) })?.id
        }
    }

    /// Draws up to `step` more of the rows above. False when every row is drawn already.
    @discardableResult
    mutating func reveal(_ rows: [ChatMessage]) -> Bool {
        let s = start(in: rows)
        guard s > 0 else { return false }
        floor = rows[max(0, s - Self.step)].id
        return true
    }

    /// Draws up to `step` more of the rows below. They go in under the screen, so nothing moves.
    @discardableResult
    mutating func extendDown(_ rows: [ChatMessage]) -> Bool {
        guard hasHiddenBelow(rows) else { return false }
        let next = end(in: rows) + Self.step
        ceiling = next >= rows.count - 1 ? nil : rows[next].id
        return true
    }

    /// Cuts the rows above down to `maximum`. Call it only while the scroll is still: it moves the content,
    /// so the caller keeps the offset.
    @discardableResult
    mutating func trimAbove(_ rows: [ChatMessage]) -> Bool {
        guard !rows.isEmpty else { return false }
        let s = start(in: rows), e = end(in: rows)
        guard e - s + 1 > Self.maximum else { return false }
        floor = rows[e - Self.maximum + 1].id
        return true
    }

    /// Cuts a grown window back to the newest `initial` rows. Call it only while the list is at the bottom
    /// of the chat (nothing hidden below).
    @discardableResult
    mutating func trim(_ rows: [ChatMessage]) -> Bool {
        guard !hasHiddenBelow(rows) else { return false }
        let s = start(in: rows)
        guard rows.count - s > Self.trimAbove else { return false }
        floor = rows[rows.count - Self.initial].id
        return true
    }

    /// The newest `initial` rows, as for a chat that was just opened.
    mutating func showNewest(_ rows: [ChatMessage]) {
        ceiling = nil
        floor = rows.isEmpty ? nil : rows[max(0, rows.count - Self.initial)].id
    }

    /// Past `maximum` rows, the newest drop out. Call it after rows went in above and the offset was kept,
    /// never in the same step: the offset fix adds the height change, which must be the added rows alone.
    @discardableResult
    mutating func trimBelow(_ rows: [ChatMessage]) -> Bool {
        guard !rows.isEmpty else { return false }
        let s = start(in: rows), e = end(in: rows)
        guard e - s + 1 > Self.maximum else { return false }
        ceiling = rows[s + Self.maximum - 1].id
        return true
    }
}
