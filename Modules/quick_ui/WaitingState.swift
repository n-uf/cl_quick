// The UI module (Modules/quick_ui): "Waiting on you", what the list itself remembers: whether it is open, which row is chosen and
// opened, the page, "Show all", and which opened rows show their whole request. Plain values and pure functions, so the keyboard
// and the paging are checked without a window; the view holds one as @State and the logic never needs to know it.

import Foundation

/// The keys the list answers while it is open: ↑ ↓ choose, Return opens the session (never Allow), Space opens or closes the
/// detail, Esc closes the list.
public enum WaitingKey: Equatable { case up, down, open, toggle, escape }

/// What a key asks the app to do besides changing the state.
public enum WaitingEffect: Equatable { case open(String), toggled(String), closed }

public enum WaitingMetrics {
    /// Rows on a page.
    public static let pageSize = 5
    /// The lines a permission request's box shows before "Show all N lines" (any other text is shown whole).
    public static let boxLines = 6
    /// Open: one width on every row, at the row's right edge on its first line.
    public static let openWidth: CGFloat = 50
    /// The height of every key on a row: Open, Review, Deny and Allow.
    public static let openHeight: CGFloat = 22
    /// Words-only keys (Show all, Clear, the page keys): smaller.
    public static let smallKeyHeight: CGFloat = 20
    /// The row's inner gap at the left and the right.
    public static let rowInset: CGFloat = 10
    public static let line1: CGFloat = 26
    public static let line2: CGFloat = 22
    public static let line3: CGFloat = 18
}

public struct WaitingListState: Equatable {
    public var open: Bool
    public var selected: String?
    public var expanded: String?
    /// Opened rows whose request box shows every line (not only `WaitingMetrics.boxLines`).
    public var fullShown: Set<String>
    public var page: Int
    public var showAll: Bool
    /// Rows whose Allow or Deny was clicked: they say "Sending…" at once, so a second click can't send twice, until the logic's own
    /// value takes over.
    public var clicked: Set<String>

    public init(open: Bool = false, selected: String? = nil, expanded: String? = nil, fullShown: Set<String> = [], page: Int = 0,
                showAll: Bool = false, clicked: Set<String> = []) {
        self.open = open; self.selected = selected; self.expanded = expanded; self.fullShown = fullShown; self.page = page
        self.showAll = showAll; self.clicked = clicked
    }

    public static func pageCount(_ rows: Int) -> Int { max(1, (rows + WaitingMetrics.pageSize - 1) / WaitingMetrics.pageSize) }

    /// The rows on screen: the current page, or all of them.
    public func visible(_ rows: [WaitingRowValue]) -> [WaitingRowValue] {
        if showAll || rows.count <= WaitingMetrics.pageSize { return rows }
        let p = min(max(page, 0), Self.pageCount(rows.count) - 1)
        return Array(rows[(p * WaitingMetrics.pageSize)..<min(rows.count, (p + 1) * WaitingMetrics.pageSize)])
    }

    /// "1–5 of 7".
    public func range(_ rows: [WaitingRowValue]) -> String {
        if showAll || rows.count <= WaitingMetrics.pageSize { return "All \(rows.count)" }
        let p = min(max(page, 0), Self.pageCount(rows.count) - 1)
        return "\(p * WaitingMetrics.pageSize + 1)–\(min(rows.count, (p + 1) * WaitingMetrics.pageSize)) of \(rows.count)"
    }

    /// Rows that left or changed: a chosen or opened row that is gone is let go of; the page stays on the list, and on the page that holds
    /// the opened row (a new ask sorting first moves it down, and the row being read must not be pushed off the screen). Nothing left
    /// to list: the list closes (a row that comes later finds it closed, not open over the conversation).
    public mutating func reconcile(_ rows: [WaitingRowValue]) {
        let ids = Set(rows.map(\.id))
        if let s = selected, !ids.contains(s) { selected = nil }
        if let e = expanded, !ids.contains(e) { expanded = nil }
        fullShown = fullShown.filter(ids.contains)
        clicked = clicked.filter { id in rows.first { $0.id == id }?.actions == .ready }
        page = min(max(page, 0), Self.pageCount(rows.count) - 1)
        if let e = expanded, let at = rows.firstIndex(where: { $0.id == e }) { page = at / WaitingMetrics.pageSize }
        if rows.isEmpty { open = false; expanded = nil; selected = nil; fullShown = []; page = 0; showAll = false }
    }

    public mutating func toggleExpanded(_ id: String) {
        if expanded == id { expanded = nil; fullShown.remove(id) }
        else { if let e = expanded { fullShown.remove(e) }; expanded = id }
        selected = id
    }

    public mutating func showPage(_ delta: Int, _ rows: [WaitingRowValue]) {
        page = min(max(page + delta, 0), Self.pageCount(rows.count) - 1)
        expanded = nil; fullShown = []
    }

    public mutating func toggleShowAll() {
        showAll.toggle(); page = 0; expanded = nil; fullShown = []
    }

    /// Whether the whole request is on screen for this row: the row opened and its box shows every line.
    public func fullVisible(_ row: WaitingRowValue) -> Bool {
        guard expanded == row.id, let d = row.detail else { return false }
        return d.lineCount <= WaitingMetrics.boxLines || fullShown.contains(row.id)
    }

    /// Allow is on only once the whole request is on screen, for every permission row: the row's own line is cut at about 45 characters
    /// (a command that ends "npm publish" past the cut would otherwise get a live Allow), so the row must be opened and its box shown
    /// whole (with "Show all" when it is held to `boxLines` lines) first, whatever `needsFullView` says. The shown text has no scroll of
    /// its own (the list scrolls as one), so a request shown whole is all in the list; the view doesn't track how far it is scrolled.
    public func allowEnabled(_ row: WaitingRowValue) -> Bool { fullVisible(row) }
    /// What the row's actions say now: a click shows "Sending…" at once, before the logic's value arrives.
    public func effectiveActions(_ row: WaitingRowValue) -> WaitingRowValue.ActionState {
        row.actions == .ready && clicked.contains(row.id) ? .sending : row.actions
    }

    /// A key while the list is open. ↑ ↓ move the choice through the rows on screen, to the next page at its end; Return opens the
    /// chosen row's session; Space opens or closes its detail; Esc closes the list.
    public mutating func handle(_ key: WaitingKey, _ rows: [WaitingRowValue]) -> WaitingEffect? {
        guard open else { return nil }
        let shown = visible(rows)
        switch key {
        case .escape:
            open = false; expanded = nil; fullShown = []; return .closed
        case .down, .up:
            guard !shown.isEmpty else { return nil }
            let step = key == .down ? 1 : -1
            guard let at = shown.firstIndex(where: { $0.id == selected }) else {
                selected = (key == .down ? shown.first : shown.last)?.id; return nil
            }
            let to = at + step
            if shown.indices.contains(to) { selected = shown[to].id }
            else if !showAll, rows.count > WaitingMetrics.pageSize {
                let p = min(max(page, 0), Self.pageCount(rows.count) - 1) + step
                if p >= 0 && p < Self.pageCount(rows.count) {
                    page = p; expanded = nil; fullShown = []
                    let now = visible(rows); selected = (step > 0 ? now.first : now.last)?.id
                }
            }
            return nil
        case .open:
            guard let s = selected, rows.contains(where: { $0.id == s }) else { return nil }
            return .open(s)
        case .toggle:
            guard let s = selected, let row = rows.first(where: { $0.id == s }), row.detail != nil else { return nil }
            toggleExpanded(s); return .toggled(s)
        }
    }
}

/// What the strip says, naming what waits: a permission ask "needs your OK", a question "has a question", a session whose turn
/// ended "finished" (it waits for the next message), one that stopped on an error "failed".
/// "2 need your OK", "4 sessions finished", "1 needs your OK · 4 finished", "1 has a question · 3 finished · 1 failed".
/// What needs the person leads (the semibold part); the ended ones follow. Nothing waits: nil (no strip at all).
public func waitingStripText(_ v: WaitingStripValue) -> (lead: String, rest: String)? {
    guard v.waiting > 0 || v.needYou > 0 else { return nil }
    let all = max(v.waiting, v.needYou)
    let questions = min(max(v.questions, 0), v.needYou), asks = v.needYou - questions
    let failed = min(max(v.failed, 0), max(0, all - v.needYou)), ended = max(0, all - v.needYou - failed)
    var need: [String] = []
    if asks > 0 { need.append(asks == 1 ? "1 needs your OK" : "\(asks) need your OK") }
    if questions > 0 { need.append(questions == 1 ? "1 has a question" : "\(questions) have questions") }
    var done: [String] = []
    if ended > 0 { done.append(need.isEmpty && failed == 0 ? (ended == 1 ? "1 session finished" : "\(ended) sessions finished") : "\(ended) finished") }
    if failed > 0 { done.append("\(failed) failed") }
    if need.isEmpty { return (done.joined(separator: " · "), "") }
    return (need.joined(separator: " · "), done.isEmpty ? "" : " · " + done.joined(separator: " · "))
}

/// A folder path shortened for the row: the last two folders, "…/website/api".
public func waitingShortPath(_ path: String) -> String {
    let parts = path.split(separator: "/", omittingEmptySubsequences: true)
    if parts.count <= 2 { return path }
    return "…/" + parts.suffix(2).joined(separator: "/")
}
