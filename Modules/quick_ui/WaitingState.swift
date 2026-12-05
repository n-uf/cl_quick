// The UI module (Modules/quick_ui): "Waiting on you", what the list itself remembers: whether it is open, which row is chosen and
// opened, the page, "Show all", and which opened rows show their whole request. Plain values and pure functions, so the keyboard
// and the paging are checked without a window; the view holds one as @State and the logic never needs to know it.

import Foundation

/// The keys the list answers while it is open: ↑ ↓ choose, Return opens the session (never Allow), Space opens or closes the
/// detail, Esc closes the list; ⌘↩ Allow and ⌘⌫ Deny (an opened permission row whose whole request is on screen), S shows all the
/// lines of the opened request, ⌫ clears a finished or failed row. No letter and no bare key allows or denies. On a session's question:
/// 1 to 4 pick the open question's option (the session's own numbers), Tab opens the next question (or the typed field), ⌘↩ sends the
/// answers once every question has one, C copies a question that can't be answered here. A bare digit, Tab and C are the list's only
/// while it has the keyboard (⌘ and ⌃ digits stay the chat's).
public enum WaitingKey: Equatable, CaseIterable {
    case up, down, open, toggle, escape, allow, deny, showAll, clear
    case pick(Int), nextQuestion, copy

    /// Every key, for the checks (the picks are the digits 1 to 4).
    public static var allCases: [WaitingKey] {
        [.up, .down, .open, .toggle, .escape, .allow, .deny, .showAll, .clear, .pick(1), .pick(2), .pick(3), .pick(4), .nextQuestion, .copy]
    }
}

/// Whether a key press acts: a held key does not repeat, only ↑ ↓ do (a held Return, Space, S, ⌫, Esc or chord acts once, by its first
/// press). The catcher asks it for every key it reads.
public func waitingKeyActs(_ key: WaitingKey, isRepeat: Bool) -> Bool { !isRepeat || key == .up || key == .down }

/// What a key asks the app to do besides changing the state. `allow` and `deny` carry the row's id and the digest of the request as the
/// row was drawn when the key was pressed (the same pair a click on the key hands back).
/// `send` is a question's Send: the row's id, the digest drawn and one answer for each question. `copy` is Copy question on the row (the
/// app writes the clipboard, never the module).
public enum WaitingEffect: Equatable { case open(String), toggled(String), closed, allow(String, String), deny(String, String), clear(String),
                                              send(String, String, [WaitingAnswer]), copy(String) }

/// A warned request's Allow, held: whose request (id and the digest drawn when ⌘↩ went down) and when it went down.
public struct WaitingHold: Equatable {
    public var id: String
    public var digest: String
    public var since: Date
    public init(id: String, digest: String, since: Date) { self.id = id; self.digest = digest; self.since = since }
}

/// The keys the chosen row shows on its own keys (only keys that work right now).
public struct WaitingKeyHints: Equatable {
    public enum Allow: Equatable { case none, chord, hold }
    /// ↩ on Open.
    public var open = false
    /// ⌘↩ on Allow, or "hold ⌘↩" for a warned request.
    public var allow = Allow.none
    /// ⌘⌫ on Deny.
    public var deny = false
    /// How far the held Allow has filled (0...1), nil when it is not held.
    public var fill: Double?
    /// ⌘↩ on Send (a question whose every part has an answer).
    public var send = false
    /// The digits that pick an option of the open question work for the first `pick` options (0: none); the options draw their numbers.
    public var pick = 0
    /// C on Copy question (a question that can only be read here).
    public var copy = false
    public static let none = WaitingKeyHints()
    public init() {}
}

/// One item of the hint line under the list: the key and what it does ("⌘↩", "Allow").
public struct WaitingHintItem: Equatable {
    public var key: String
    public var words: String
    public init(_ key: String, _ words: String) { self.key = key; self.words = words }
}

public enum WaitingMetrics {
    /// Rows on a page.
    public static let pageSize = 5
    /// The lines a permission request's box shows before "Show all N lines" (any other text is shown whole).
    public static let boxLines = 6
    /// Open: one width on every row, at the row's right edge on its first line.
    public static let openWidth: CGFloat = 54
    /// The height of every key on a row: Open, Review, Deny and Allow.
    public static let openHeight: CGFloat = 22
    /// Words-only keys (Show all, Clear, the page keys): smaller.
    public static let smallKeyHeight: CGFloat = 20
    /// The row's inner gap at the left and the right.
    public static let rowInset: CGFloat = 10
    public static let line1: CGFloat = 26
    public static let line2: CGFloat = 22
    public static let line3: CGFloat = 18
    /// A warned request's Allow needs ⌘↩ held this long.
    public static let holdSeconds: TimeInterval = 0.6
    /// The quiet line when ⌘↩ or ⌘⌫ is pressed before every line of the request is shown.
    public static let readFirst = "Read it all first. Allow and Deny work once every line is shown."
}

/// What a filter chip stands for: the kinds of wait, grouped as the strip names them. A paused turn counts as finished.
public enum WaitingGroup: CaseIterable, Hashable {
    case ok, question, finished, failed

    public static func of(_ k: WaitingRowValue.Kind) -> WaitingGroup {
        switch k { case .permission: return .ok; case .question: return .question; case .finished, .paused: return .finished; case .failed: return .failed }
    }
    /// What needs the person: the list shows only these until a chip is chosen.
    public static let needYou: Set<WaitingGroup> = [.ok, .question]
    public static let every = Set(WaitingGroup.allCases)

    /// The chip's words (the short ones are for a strip too narrow for them).
    public var label: String {
        switch self { case .ok: return "Needs your OK"; case .question: return "Question"; case .finished: return "Finished"; case .failed: return "Failed" }
    }
    public var shortLabel: String {
        switch self { case .ok: return "OK"; case .question: return "Ask"; case .finished: return "Done"; case .failed: return "Failed" }
    }
}

/// One filter chip: a kind of wait that is there, and how many.
public struct WaitingChip: Equatable, Identifiable {
    public var group: WaitingGroup
    public var count: Int
    public var id: WaitingGroup { group }
}

/// The chips the strip shows, one per kind present, what needs the person first (the counts are the logic's: the strip value).
public func waitingChips(_ v: WaitingStripValue) -> [WaitingChip] {
    let all = max(v.waiting, v.needYou)
    let questions = min(max(v.questions, 0), v.needYou), asks = v.needYou - questions
    let failed = min(max(v.failed, 0), max(0, all - v.needYou)), ended = max(0, all - v.needYou - failed)
    return [WaitingChip(group: .ok, count: asks), WaitingChip(group: .question, count: questions),
            WaitingChip(group: .finished, count: ended), WaitingChip(group: .failed, count: failed)].filter { $0.count > 0 }
}

public struct WaitingListState: Equatable {
    /// Closing the list puts the filter back to the default (what needs the person, or every kind when nothing does: `opened`), so
    /// every opening starts there and a chip the person clicked is forgotten.
    public var open: Bool { didSet { if oldValue && !open { chosen = nil; auto = WaitingGroup.needYou; offByClick = []; hold = nil; quiet = nil } } }
    /// The kinds the person chose with the chips (a click wins until the list closes: nothing puts it back by itself); nil: the default
    /// (`auto`).
    public var chosen: Set<WaitingGroup>?
    /// The default view, while no chip was clicked: only what needs the person (`WaitingGroup.needYou`), or every kind when nothing does,
    /// so an open list is never empty while sessions wait. `opened` sets it as the list opens; `reconcile` moves it to every kind when
    /// the last ask or question goes (an open list on the default switches to the finished rows), never back: an ask that arrives
    /// while the finished rows show is added on top and they stay.
    public private(set) var auto: Set<WaitingGroup> = WaitingGroup.needYou
    /// The kinds the person turned off with a click on this opening (turned on again, a kind leaves it): while one of them still has
    /// rows, a view they emptied that way stays as they left it, and no default comes back by itself.
    private var offByClick: Set<WaitingGroup> = []
    /// The ids of the rows the list last saw (toggleChip, reconcile): a permission or question row not among them is a new ask.
    public private(set) var known: Set<String> = []
    /// The digest of each row's request as the list last saw it: a row whose request was replaced (the same id, another digest) shows a
    /// request nobody has read yet.
    private var digests: [String: String] = [:]
    /// A held ⌘↩ and a quiet line belong to one chosen, opened row: moving the ring or opening another row drops them.
    public var selected: String? { didSet { if selected != oldValue { hold = nil; quiet = nil } } }
    public var expanded: String? { didSet { if expanded != oldValue { hold = nil; quiet = nil } } }
    /// Opened rows whose request box shows every line (not only `WaitingMetrics.boxLines`).
    public var fullShown: Set<String>
    public var page: Int
    public var showAll: Bool
    /// Rows whose Allow or Deny was clicked: they say "Sending…" at once, so a second click can't send twice, until the logic's own
    /// value takes over.
    public var clicked: Set<String>
    /// ⌘↩ is held on a warned request (it allows once it has been held `WaitingMetrics.holdSeconds`).
    public var hold: WaitingHold?
    /// One quiet line under the opened request's box about a chord that couldn't work; the next key or a change of the row clears it.
    public var quiet: String?
    /// What has been picked or typed in each question row's form (by row id; a request replaced in its row, or a row that leaves, takes
    /// its form with it). Nothing in it is sent until Send.
    public var forms: [String: WaitingForm] = [:]

    public init(open: Bool = false, selected: String? = nil, expanded: String? = nil, fullShown: Set<String> = [], page: Int = 0,
                showAll: Bool = false, clicked: Set<String> = [], chosen: Set<WaitingGroup>? = nil) {
        self.open = open; self.selected = selected; self.expanded = expanded; self.fullShown = fullShown; self.page = page
        self.showAll = showAll; self.clicked = clicked; self.chosen = chosen
    }

    public static func pageCount(_ rows: Int) -> Int { max(1, (rows + WaitingMetrics.pageSize - 1) / WaitingMetrics.pageSize) }

    // MARK: the filter

    /// The kinds the list shows now: what the person chose, else the default view (`auto`).
    public var effective: Set<WaitingGroup> { chosen ?? auto }
    /// The list shows exactly the kinds that need the person (asks and questions), whether by default or by the person's chips.
    public var showsOnlyNeedYou: Bool { effective == WaitingGroup.needYou }

    /// Whether any row asks the person (a permission or a question).
    static func needsYou(_ rows: [WaitingRowValue]) -> Bool { rows.contains { WaitingGroup.needYou.contains(WaitingGroup.of($0.kind)) } }

    /// The list opens (the strip's own click; a chip on a closed list opens it on that kind alone, `toggleChip`): the default view is
    /// what needs the person, and when nothing does, the finished, paused and failed rows (their chips lit) under a quiet line.
    /// An opening starts fresh: the first page, not "Show all", and the chosen and opened rows only if they are still listed.
    public mutating func opened(_ rows: [WaitingRowValue]) {
        seeDefault(rows)
        page = 0; showAll = false
        let ids = Set(filtered(rows).map(\.id))
        if let s = selected, !ids.contains(s) { selected = nil }
        if let e = expanded, !ids.contains(e) { expanded = nil }
        fullShown = fullShown.filter(ids.contains)
    }

    /// The default view of these rows (what a picture that starts open takes, with its page and the rest as it set them).
    public mutating func seeDefault(_ rows: [WaitingRowValue]) {
        auto = Self.needsYou(rows) ? WaitingGroup.needYou : WaitingGroup.every
        known = Set(rows.map(\.id))
        digests = rows.reduce(into: [:]) { if let d = $1.digest { $0[$1.id] = d } }
    }

    /// The quiet line on top of the rows when nothing needs the person ("Nothing needs you"); nil with an ask or a question waiting, or
    /// when no row shows (the empty line says it then).
    public func topLine(_ all: [WaitingRowValue]) -> String? { !Self.needsYou(all) && !filtered(all).isEmpty ? "Nothing needs you" : nil }

    /// What Clear all hides: the finished, paused and failed rows that are listed, never an ask or a question (one that lands on top of
    /// the finished rows stays).
    public func clearAllIDs(_ all: [WaitingRowValue]) -> [String] { filtered(all).filter(clearable).map(\.id) }

    /// Clear all shows only while a finished, paused or failed row is listed (an ask or a question alone has nothing for it to hide).
    public func canClearAll(_ all: [WaitingRowValue]) -> Bool { !clearAllIDs(all).isEmpty }

    /// The rows the filter lets through. Paging, the range and the keys all work on these.
    public func filtered(_ rows: [WaitingRowValue]) -> [WaitingRowValue] {
        rows.filter { effective.contains(WaitingGroup.of($0.kind)) }
    }

    /// Whether a chip is on.
    public func isOn(_ g: WaitingGroup) -> Bool { effective.contains(g) }

    /// A click on a chip. On the open list it turns that kind on or off (the click wins until the list closes: turned off, it stays off,
    /// and a view with every kind off says "Nothing in this view"); on a closed list it opens the list showing that kind alone. The page
    /// and the opened row start again: they were on rows that may not show now.
    public mutating func toggleChip(_ g: WaitingGroup, _ rows: [WaitingRowValue]) {
        if !open { opened(rows); chosen = [g]; open = true }
        else {
            var s = effective
            if s.contains(g) { s.remove(g); offByClick.insert(g) } else { s.insert(g); offByClick.remove(g) }
            chosen = s
        }
        dropEmptyKinds(rows)
        known = Set(rows.map(\.id))          // (what is on the list now: reconcile tells a new ask from these)
        digests = rows.reduce(into: [:]) { if let d = $1.digest { $0[$1.id] = d } }
        page = 0; expanded = nil; fullShown = []; showAll = false
        let ids = Set(filtered(rows).map(\.id))
        if let s = selected, !ids.contains(s) { selected = nil }
    }

    /// A chosen kind that no row has any more has no chip: it is let go of. Nothing left chosen: the default view, unless a kind that
    /// still has rows was turned off by the person's click: then nothing shows ("Nothing in this view"), as they left it.
    mutating func dropEmptyKinds(_ all: [WaitingRowValue]) {
        guard let c = chosen, !c.isEmpty else { return }
        let has = { (g: WaitingGroup) in all.contains { WaitingGroup.of($0.kind) == g } }
        let kept = c.filter(has)
        chosen = kept.isEmpty ? (offByClick.contains(where: has) ? [] : nil) : kept
    }

    /// The words of an open list with nothing in it under the filter.
    public var emptyLine: String { showsOnlyNeedYou ? "Nothing needs you" : "Nothing in this view" }

    /// The rows on screen: the current page, or all of them (of the filtered rows).
    public func visible(_ all: [WaitingRowValue]) -> [WaitingRowValue] {
        let rows = filtered(all)
        if showAll || rows.count <= WaitingMetrics.pageSize { return rows }
        let p = min(max(page, 0), Self.pageCount(rows.count) - 1)
        return Array(rows[(p * WaitingMetrics.pageSize)..<min(rows.count, (p + 1) * WaitingMetrics.pageSize)])
    }

    /// "1–5 of 7" (of the filtered rows).
    public func range(_ all: [WaitingRowValue]) -> String {
        let rows = filtered(all)
        if showAll || rows.count <= WaitingMetrics.pageSize { return "All \(rows.count)" }
        let p = min(max(page, 0), Self.pageCount(rows.count) - 1)
        return "\(p * WaitingMetrics.pageSize + 1)–\(min(rows.count, (p + 1) * WaitingMetrics.pageSize)) of \(rows.count)"
    }

    /// Rows that left or changed: a chosen or opened row that is gone is let go of; the page stays on the list, and on the page that holds
    /// the opened row (a new ask sorting first moves it down, and the row being read must not be pushed off the screen). Nothing left
    /// to list: the list closes (a row that comes later finds it closed, not open over the conversation).
    public mutating func reconcile(_ all: [WaitingRowValue]) {
        see(all)
        // a chosen kind that no row has any more has no chip: it is let go of (nothing left chosen: the default view, unless the person
        // turned off a kind that still has rows: then the view stays empty, as they left it)
        dropEmptyKinds(all)
        // a new ask or question must not arrive hidden: with the filter on other kinds, its kind is added when such a row appears
        if var c = chosen {
            for r in all where !known.contains(r.id) { if r.kind == .permission { c.insert(.ok) } else if r.kind == .question { c.insert(.question) } }
            chosen = c
        }
        // the default view with nothing asking shows every kind (never an open list that looks empty while sessions wait); an ask that
        // comes later is added on top by the kinds already shown
        if chosen == nil && !Self.needsYou(all) { auto = WaitingGroup.every }
        known = Set(all.map(\.id))
        let rows = filtered(all)
        let ids = Set(rows.map(\.id))
        if let s = selected, !ids.contains(s) { selected = nil }
        if let e = expanded, !ids.contains(e) { expanded = nil }
        fullShown = fullShown.filter(ids.contains)
        clicked = clicked.filter { id in all.first { $0.id == id }?.actions == .ready }
        // a form belongs to a row that still asks, or is being answered: one that left (or can't be answered here any more) takes it with it
        forms = forms.filter { id, _ in all.first { $0.id == id }.map { $0.kind == .question && [.ready, .sending, .sent].contains($0.actions) } ?? false }
        // a held ⌘↩ is for the request it went down on: another digest (or no row) lets go of it
        if let h = hold, all.first(where: { $0.id == h.id })?.digest != h.digest { hold = nil }
        page = min(max(page, 0), Self.pageCount(rows.count) - 1)
        if let e = expanded, let at = rows.firstIndex(where: { $0.id == e }) { page = at / WaitingMetrics.pageSize }
        // (nothing waits at all closes the list; rows that the filter hides don't: the default view then lists the finished rows under
        // "Nothing needs you", and a view the person emptied says "Nothing in this view")
        if all.isEmpty { open = false; expanded = nil; selected = nil; fullShown = []; page = 0; showAll = false }
    }

    /// Takes note of the requests the rows carry now. A request replaced in a row (the same id, another digest) has not been read: its
    /// row closes and its lines hide again, so no key (or click) takes it as the one that was read. Every key and every change of rows
    /// calls it first.
    public mutating func see(_ all: [WaitingRowValue]) {
        for r in all { if let old = digests[r.id], let new = r.digest, old != new { if expanded == r.id { expanded = nil }; fullShown.remove(r.id); forms[r.id] = nil } }
        digests = all.reduce(into: [:]) { if let d = $1.digest { $0[$1.id] = d } }
    }

    public mutating func toggleExpanded(_ id: String) {
        if expanded == id { expanded = nil; fullShown.remove(id) }
        else { if let e = expanded { fullShown.remove(e) }; expanded = id }
        selected = id
    }

    public mutating func showPage(_ delta: Int, _ all: [WaitingRowValue]) {
        page = min(max(page + delta, 0), Self.pageCount(filtered(all).count) - 1)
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

    // MARK: the answer keys

    /// A permission row the app can answer (the keys a click uses): a request of its own, not answered elsewhere, no note on it, and
    /// not clicked already.
    public func canAnswer(_ row: WaitingRowValue) -> Bool {
        row.kind == .permission && row.place != .elsewhere && row.note?.isEmpty != false && row.digest != nil && effectiveActions(row) == .ready
    }
    /// A request whose box is held to `boxLines` lines until "Show all".
    func capped(_ row: WaitingRowValue) -> Bool { row.kind == .permission && (row.detail?.lineCount ?? 0) > WaitingMetrics.boxLines }
    /// ⌫ clears a row that only reports (finished, paused, failed), never one that asks (a permission or a question).
    public func clearable(_ row: WaitingRowValue) -> Bool { row.kind == .finished || row.kind == .paused || row.kind == .failed }

    /// ⌘↩ or ⌘⌫: only on the chosen row when it is the opened one, a permission the app can answer, with its whole request on screen
    /// (the rule a click on Allow has). Before every line is shown, the chord does nothing but set the quiet line. A warned request's Allow
    /// only starts a hold (`tick` allows it once ⌘↩ has been held `holdSeconds`); Deny is one chord. The effect carries the digest the
    /// row has now, the one it was drawn with.
    private mutating func answer(_ key: WaitingKey, _ all: [WaitingRowValue], now: Date) -> WaitingEffect? {
        quiet = nil
        // a session's question: ⌘↩ is Send once every question has an answer; ⌘⌫ is nothing there
        if let s = selected, expanded == s, let q = filtered(all).first(where: { $0.id == s }), q.kind == .question {
            guard key == .allow, canSend(q) else { return nil }
            guard answers(q) != nil else { quiet = typedProblem(q) ?? WaitingFormWords.readFirst; return nil }
            return sendAnswer(s, all, moveRing: true)
        }
        guard let s = selected, expanded == s, let row = filtered(all).first(where: { $0.id == s }), canAnswer(row), let digest = row.digest else { return nil }
        guard fullVisible(row) else { hold = nil; quiet = WaitingMetrics.readFirst; return nil }
        if key == .allow, row.warning != nil {
            // every press starts the hold afresh (a release that was missed must not leave an old start: the next press would allow at once)
            hold = WaitingHold(id: s, digest: digest, since: now)
            return nil
        }
        return commit(key, s, digest, all)
    }

    /// The answer goes: the row says Sending… at once (so a second chord is for nothing) and the ring moves to the next row on screen.
    private mutating func commit(_ key: WaitingKey, _ id: String, _ digest: String, _ all: [WaitingRowValue]) -> WaitingEffect {
        clicked.insert(id)
        let shown = visible(all)
        if let at = shown.firstIndex(where: { $0.id == id }), at + 1 < shown.count { selected = shown[at + 1].id }
        hold = nil
        return key == .allow ? .allow(id, digest) : .deny(id, digest)
    }

    /// A step of the held ⌘↩ (the view calls it every frame while `hold` is set): `held` is whether ⌘ and ↩ are still down. Let go early,
    /// a row that moved, another row chosen or a changed request cancel it; held for `holdSeconds` on the same request it allows.
    public mutating func tick(_ all: [WaitingRowValue], now: Date, held: Bool) -> WaitingEffect? {
        guard let h = hold else { return nil }
        let row = filtered(all).first(where: { $0.id == h.id })
        guard open, held, selected == h.id, expanded == h.id, let row, canAnswer(row), row.warning != nil, fullVisible(row) else { hold = nil; return nil }
        guard row.digest == h.digest else { hold = nil; return nil }          // (the row is closed by `see` when its request is replaced: no line)
        guard now.timeIntervalSince(h.since) >= WaitingMetrics.holdSeconds else { return nil }
        return commit(.allow, h.id, h.digest, all)
    }

    /// How far the held Allow has filled (0...1); nil: nothing is held.
    public func holdFill(now: Date) -> Double? {
        guard let h = hold else { return nil }
        return min(1, max(0, now.timeIntervalSince(h.since) / WaitingMetrics.holdSeconds))
    }

    /// The keys to draw on this row's own keys: the chosen row only, only the keys that work right now.
    public func hints(for row: WaitingRowValue, now: Date = Date()) -> WaitingKeyHints {
        guard open, selected == row.id else { return .none }
        var h = WaitingKeyHints()
        h.open = true
        if expanded == row.id, canAnswer(row), fullVisible(row) {
            h.deny = true
            h.allow = row.warning == nil ? .chord : .hold
            h.fill = hold?.id == row.id ? holdFill(now: now) : nil
        }
        h.copy = canCopy(row)
        if expanded == row.id, canSend(row) {
            h.send = sendEnabled(row)
            h.pick = min(4, (row.questions?[min(form(row.id).current, (row.questions?.count ?? 1) - 1)].options.count) ?? 0)
        }
        return h
    }

    /// The hint line under the list: only what works now, for the chosen row. `canClear`: the host has a Clear (⌫ on a finished row).
    public func hintLine(_ all: [WaitingRowValue], canClear: Bool) -> [WaitingHintItem] {
        guard open else { return [] }
        let rows = filtered(all)
        guard let s = selected, let row = rows.first(where: { $0.id == s }) else { return rows.isEmpty ? [] : [WaitingHintItem("↑↓", "choose"), WaitingHintItem("Esc", "close list")] }
        var items: [WaitingHintItem] = []
        if expanded == row.id, row.kind == .question, canSend(row), let qs = row.questions {
            // a question the app can answer: the picks, the next question, Send once it is whole (a key that doesn't work now isn't named)
            let at = min(form(row.id).current, qs.count - 1), q = qs[at]
            let n = min(4, q.options.count)
            if form(row.id).focus != nil {
                // the typed field has the keyboard: its own keys (Return is a new line, Esc leaves the field before it closes the list)
                if sendEnabled(row) { items.append(WaitingHintItem("⌘↩", "Send")) }
                return items + [WaitingHintItem("↩", "new line (sent as a space)"), WaitingHintItem("Esc", "leave the field")]
            }
            if sendEnabled(row) {
                let one = qs.count == 1 ? answerWords(row, question: 0) : nil
                items.append(WaitingHintItem("⌘↩", one.map { $0.count <= 18 ? "Send “\($0)”" : "Send" } ?? "Send"))
            }
            if n > 0 { items.append(WaitingHintItem(n == 1 ? "1" : "1–\(n)", q.multiple ? "tick" : (answer(row, question: at) != nil ? "change" : "pick"))) }
            // Tab: the next question; with one question and no choices, the way into the typed field
            if qs.count > 1 { items.append(WaitingHintItem("Tab", "next question")) } else if q.options.isEmpty { items.append(WaitingHintItem("Tab", "type your answer")) }
            items.append(WaitingHintItem("↩", "Open session"))
        } else if expanded == row.id, row.detail != nil {
            if canAnswer(row) {
                if !fullVisible(row) { items.append(WaitingHintItem("S", "Show all \(row.detail?.lineCount ?? 0) lines")) }
                else {
                    items.append(WaitingHintItem(row.warning == nil ? "⌘↩" : "hold ⌘↩", "Allow"))
                    items.append(WaitingHintItem("⌘⌫", "Deny"))
                }
            } else if capped(row), !fullShown.contains(row.id) {
                items.append(WaitingHintItem("S", "Show all \(row.detail?.lineCount ?? 0) lines"))
            }
            if canCopy(row) { items.append(WaitingHintItem("C", "Copy question")) }
            items.append(WaitingHintItem("↩", "Open session"))
            // (the sketch's warned line, 1D, has no Space: the line is as wide as the list already)
            if row.warning == nil || !canAnswer(row) { items.append(WaitingHintItem("Space", row.kind == .permission ? "close request" : "close the row")) }
        } else {
            items.append(WaitingHintItem("↑↓", "choose"))
            if row.detail != nil { items.append(WaitingHintItem("Space", row.kind == .permission ? "read the request" : "open the row")) }
            if canCopy(row) { items.append(WaitingHintItem("C", "Copy question")) }
            items.append(WaitingHintItem("↩", "Open session"))
        }
        if canClear && clearable(row) { items.append(WaitingHintItem("⌫", "Clear")) }
        items.append(WaitingHintItem("Esc", "close list"))
        return items
    }

    /// A key while the list is open. ↑ ↓ move the choice through the rows on screen, to the next page at its end; Return opens the
    /// chosen row's session; Space opens or closes its detail; Esc closes the list.
    public mutating func handle(_ key: WaitingKey, _ all: [WaitingRowValue], now: Date = Date()) -> WaitingEffect? {
        guard open else { return nil }
        see(all)
        let rows = filtered(all)          // the keys move through what the filter shows
        let shown = visible(all)
        // any key but the answer keys lets go of a held ⌘↩ and of the quiet line
        if key != .allow && key != .deny { hold = nil; quiet = nil }
        switch key {
        case .allow, .deny:
            return answer(key, all, now: now)
        case .showAll:
            guard let s = selected, expanded == s, let row = rows.first(where: { $0.id == s }), capped(row), !fullShown.contains(s) else { return nil }
            fullShown.insert(s); return nil
        case .clear:
            guard let s = selected, let at = shown.firstIndex(where: { $0.id == s }), clearable(shown[at]) else { return nil }
            // the ring goes to the next row on screen (the one before it at the end), as the row leaves
            let next = at + 1 < shown.count ? shown[at + 1].id : (at > 0 ? shown[at - 1].id : nil)
            selected = next
            return .clear(s)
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
                    let now = visible(all); selected = (step > 0 ? now.first : now.last)?.id
                }
            }
            return nil
        case .pick(let n):
            // the digits are the open question's own numbers; only the opened row's form takes them, and nothing is sent by a pick
            guard let s = selected, expanded == s, let row = rows.first(where: { $0.id == s }), canSend(row), let qs = row.questions else { return nil }
            // (a Tab that asked the typed field for the keyboard has not been answered yet: a digit meanwhile is dropped, not a pick)
            guard form(s).focus == nil else { return nil }
            let at = min(form(s).current, qs.count - 1)
            guard n >= 1, n <= min(4, qs[at].options.count) else { return nil }
            pick(row, question: at, option: n - 1)
            return nil
        case .nextQuestion:
            guard let s = selected, expanded == s, let row = rows.first(where: { $0.id == s }), canSend(row) else { return nil }
            nextQuestion(row)
            return nil
        case .copy:
            guard let s = selected, let row = rows.first(where: { $0.id == s }), canCopy(row) else { return nil }
            return .copy(s)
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
