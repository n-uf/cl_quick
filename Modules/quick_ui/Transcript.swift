// The UI module (Modules/quick_ui): the chat's text as it scrolls: an NSScrollView over an NSTableView of one column without any of a
// table's own look, both made and held here, so the scroll controller (ChatScroll.swift) is handed them and never looks for them. What the
// rows show is TranscriptRows.swift's; each is a SwiftUI view in a hosting view of its own (QCRowHost). The rules:
//   - ONLY WHAT CHANGED: with each new value every row is asked whether it changed, and only one that did is drawn and measured again. While an
//     answer streams that is its last row. A row's height is what its own layout found (QCRowPlaces), told to the table for that row alone.
//   - ONLY WHAT IS SEEN: the table holds the rows in view and lets go of the others. A row let go keeps its hosting view, out of the
//     window: nothing of it is laid out or drawn, and what the person opened or picked in it is there when it comes back.
//   - THE WORDS OF AN ANSWER ON ITS WAY come here past the window's root (QCTextFeed): nothing around the text is read, laid out or drawn
//     for them.
//   - WHERE THINGS ARE is the table's rows and the places in them (`places`), for a row that was never in view too: ▲ ▼, find and the edge
//     handles reach it.
//   - TWO KINDS OF ROW STAY IN THE WINDOW out of view, in the table itself at their row's place and in no cell (`QCRowHost.stays`): one with an
//     html block's page (InlinePage.swift), for as long as it is in the chat, since a page is photographed after it went out of view and
//     would lose its picture and its scroll place with the window; and the one whose text has the keyboard, while it has it, so a selection
//     is still there, and still copied, after a scroll away from it.
//   - Nothing here moves by itself: every change is made whole, with no animation, before the call returns.

import AppKit
import SwiftUI
import cl_ui

/// The chat's text in the window.
struct QCTranscript: NSViewRepresentable {
    var chat: QCChatValue
    let parts: QCChatParts
    /// The message, or the answer, that is lit, and the answers whose first line is above the view (QCChatScroll).
    let flash: UUID?
    let flashAnswer: UUID?
    let above: Set<UUID>

    func makeNSView(context: Context) -> QCTranscriptView { QCTranscriptView(parts: parts) }
    func updateNSView(_ view: QCTranscriptView, context: Context) {
        view.wear(context.environment.face, still: context.environment.accessibilityReduceMotion)
        view.show(self)
    }
    /// As much room as there is. (Said here, so that AppKit doesn't look for constraints in every row to work out a size.)
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: QCTranscriptView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

/// Where a turn's parts are in the whole text, from its top. Nil: it has none (no answer yet, no keys under it).
struct QCTurnPlace: Equatable {
    let id: UUID
    var question: QCSpan?
    var answer: QCSpan?
    var footer: QCSpan?
    /// Where the answer ends, the row of its keys with it.
    var end: CGFloat? { answer.map { footer?.end ?? $0.end } }
}

final class QCTranscriptView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    let scrollView = QCTranscriptScroll()
    private let table = QCTranscriptTable()
    private let parts: QCChatParts
    private var scroll: QCChatScroll { parts.scroll }
    private var value: QCTranscript?

    /// The rows, in order, and the hosting view of each that shows something.
    private var rows: [(id: QCRowID, content: QCRowContent)] = []
    private var hosts: [QCRowID: QCRowHost] = [:]
    private var look = QCRowLook()
    /// The row the pointer is on (or rows, for the moment between two), by its turn.
    private var pointed: [UUID: Set<QCRowID>] = [:]
    /// An answer's blocks and how they are cut, kept while its text is the same.
    private var cuts: [UUID: (answer: String, blocks: [QuickChatBlock], ranges: [Range<Int>])] = [:]
    /// Set while the rows are changed here: a height a row tells meanwhile is known already.
    private var changing = false

    init(parts: QCChatParts) {
        self.parts = parts
        super.init(frame: .zero)
        table.style = .plain
        table.headerView = nil
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.gridStyleMask = []
        table.rowSizeStyle = .custom
        table.usesAutomaticRowHeights = false
        table.allowsColumnResizing = false
        table.allowsColumnReordering = false
        table.allowsEmptySelection = true
        table.allowsTypeSelect = false
        table.focusRingType = .none
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("chat")))
        table.dataSource = self
        table.delegate = self
        table.tiled = { [weak self] in self?.placeStaying() }
        table.setAccessibilityLabel("Conversation")
        // as a SwiftUI ScrollView has them: a scroller that shows when there is something to scroll, no insets of the title bar's (the panel's is
        // hidden, over the chat), no fill of its own
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.horizontalScrollElasticity = .none
        scrollView.contentView.drawsBackground = false
        scrollView.verticalLineScroll = 10
        scrollView.documentView = table
        scrollView.tiled = { [weak self] in if let self, self.lookNow != self.look { self.needsLayout = true } }
        addSubview(scrollView)
        // (told at once, before the table lets go of the rows that went out of view)
        scrollView.contentView.postsBoundsChangedNotifications = true
        moves.add(NSView.boundsDidChangeNotification, of: scrollView.contentView, queue: nil) { [weak self] in self?.keepSelection() }
    }
    required init?(coder: NSCoder) { fatalError("not from a nib") }
    private let moves = QCObservers()

    override var isFlipped: Bool { true }
    /// The window's own fill behind the text. (Opaque, so that AppKit, which works out after every change of layout where a press may drag the
    /// window, doesn't ask each view of each row.)
    override var isOpaque: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = palette.ink.window.cgColor }

    /// The chat's face, as the window around says it: the fill behind the text, and each row's own (QCRowLook).
    private(set) var palette = QCPalette.std
    /// Takes the face: the fill fades into the new one as the rest of the window does (at once with Reduce motion, `still`), and the
    /// rows are drawn in it at the next layout.
    func wear(_ face: FaceTheme, still: Bool) {
        let new = QCPalette.of(face)
        guard new != palette else { return }
        if new.face != palette.face, !still, window != nil, let layer, let curve = MotionScale.animation(.standard, reduceMotion: still) {
            let fade = CABasicAnimation(keyPath: "backgroundColor")
            fade.fromValue = palette.ink.window.cgColor
            fade.toValue = new.ink.window.cgColor
            fade.duration = curve.duration
            fade.timingFunction = CAMediaTimingFunction(controlPoints: Float(curve.c1.x), Float(curve.c1.y), Float(curve.c2.x), Float(curve.c2.y))
            layer.add(fade, forKey: "face")
        }
        palette = new
        needsDisplay = true
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        parts.feed.transcript = self
        scroll.attach(scrollView, transcript: self)
        needsLayout = true
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); needsLayout = true }

    // MARK: What it shows

    /// Counts what is drawn anew, for the checks: a row's view made, or handed what it shows.
    private(set) var drawn = 0
    /// The rows that are in the window now (for the checks).
    var held: [QCRowID] { rows.map(\.id).filter { hosts[$0]?.window != nil } }
    var rowCount: Int { rows.count }
    func host(_ id: QCRowID) -> QCRowHost? { hosts[id] }
    var lastWords: String { value?.chat.turns.last?.answer ?? "" }

    /// More words of the last answer came (QCTextFeed): they are shown when the window is laid out next, which nothing but this asks for.
    func wordsCame() {
        guard value != nil else { return }
        words = true
        needsLayout = true
    }
    private var words = false

    func show(_ shown: QCTranscript) {
        // (the window is drawn again for what is around the text too, with the turns as they were when it was last read: the last one's
        // words may be further by now)
        var v = shown
        if let now = parts.feed.last(), now.turn.id == v.chat.turns.last?.id {
            v.chat.turns[v.chat.turns.count - 1] = now.turn
            v.chat.scrollTick = now.tick
        }
        words = false
        let before = value
        value = v
        let tall = table.frame.height
        update()
        guard let before else { return }
        if before.chat.followTick != v.chat.followTick { scroll.follow() }
        if before.chat.scrollTick != v.chat.scrollTick { scroll.contentChanged(grew: table.frame.height > tall) }
        reveal(v.chat.turns.lazy.compactMap { t in t.marks.reveal.map { (t.id, $0) } }.first, was: before.chat.turns.lazy.compactMap(\.marks.reveal).first)
    }

    /// The rows the chat has now.
    private func rowsNow() -> [(id: QCRowID, content: QCRowContent)] {
        guard let v = value else { return [] }
        let c = v.chat
        var out: [(id: QCRowID, content: QCRowContent)] = [(.top, .space(4))]
        if let n = c.accountNote { out.append((.note, .note(n))) }
        var kept: [UUID: (answer: String, blocks: [QuickChatBlock], ranges: [Range<Int>])] = [:]
        for (i, t) in c.turns.enumerated() {
            let cut = self.cut(t)
            kept[t.id] = cut
            var row = QCTurnRow(turn: t)
            row.first = i == 0 && c.accountNote == nil; row.last = i == c.turns.count - 1; row.copied = c.copied == t.id
            row.flashing = v.flash == t.id; row.answerFlashing = v.flashAnswer == t.id; row.above = v.above.contains(t.id)
            row.hovered = pointed[t.id] != nil
            guard cut.ranges.count > 1 else {
                row.blocks = cut.blocks
                out.append((.turn(t.id, 0), .turn(row)))
                continue
            }
            for (k, r) in cut.ranges.enumerated() {
                row.piece = k == 0 ? .head(r) : .more(r)
                row.blocks = Array(cut.blocks[r])
                out.append((.turn(t.id, k), .turn(row)))
            }
            row.piece = .foot; row.blocks = []
            out.append((.foot(t.id), .turn(row)))
        }
        cuts = kept
        // messages sent while an answer runs (or a limit holds the account): in the chat at once, tagged Queued (ChatQueue.swift)
        for (i, m) in c.queued.enumerated() { out.append((.queued(m.id), .queued(m, first: c.turns.isEmpty && i == 0 && c.accountNote == nil))) }
        // the chat ended (idle, a crash, Stop that didn't stop): said once, under the turns that are left to read
        if let e = c.ended { out.append((.ended, .ended(e))) }
        switch c.notice {
        // a switch of account under way (or gone wrong) is said under the chat, in place of the full limit's own notice
        case .switching(let s): out.append((.notice, .switching(s)))
        // a limit filled since the last answer: said once, under the chat, with where to ask instead
        case .problem(let p): out.append((.notice, .problem(p)))
        case nil: break
        }
        out.append((.bottom, .space(13)))
        return out
    }

    private func cut(_ t: QCTurnValue) -> (answer: String, blocks: [QuickChatBlock], ranges: [Range<Int>]) {
        if let c = cuts[t.id], c.answer == t.answer { return c }
        let blocks = t.blocks ?? (t.answer.isEmpty ? [] : parts.answers.blocks(t.answer))
        return (t.answer, blocks, QCTurnPiece.cut(blocks))
    }

    /// Brings the rows up to the chat as it is: the ones that changed are drawn and measured, the ones that came put in, the ones that went
    /// taken out.
    private func update() {
        guard look.width > 0 else { return }          // (not laid out yet: `layout` comes here)
        changeRows {
            let old = rows, now = rowsNow()
            var other = IndexSet(), freed = IndexSet()          // the rows of another height, and those that lost their page, by their place among the new ones
            for (i, r) in now.enumerated() {
                if case .space = r.content { continue }
                guard let h = hosts[r.id] else {
                    let h = QCRowHost(r.id, r.content, look, parts) { [weak self] id, on in self?.pointer(on, id) }
                    h.resized = { [weak self] in self?.rowResized($0) }
                    hosts[r.id] = h
                    drawn += 1
                    h.measure()
                    keepPage(h)
                    continue
                }
                switch r.content.change(from: h.content) {
                case .none: break
                case .look: if h.take(r.content, now: h.window != nil) { drawn += 1 }
                case .shape:
                    let was = h.tall
                    h.take(r.content, now: true)
                    drawn += 1
                    h.measure()
                    keepPage(h)
                    if dropPage(h) { freed.insert(i) }
                    if h.tall != was { other.insert(i) }
                }
            }
            rows = now
            // what stands at both ends stays: what came and went is one stretch between (an answer's next row, a turn, a note)
            var from = 0, end = 0
            while from < old.count, from < now.count, old[from].id == now[from].id { from += 1 }
            while end < old.count - from, end < now.count - from, old[old.count - 1 - end].id == now[now.count - 1 - end].id { end += 1 }
            let went = from..<(old.count - end), came = from..<(now.count - end)
            if table.numberOfRows != old.count { table.reloadData() }
            else if !went.isEmpty || !came.isEmpty {
                table.beginUpdates()
                if !went.isEmpty { table.removeRows(at: IndexSet(went), withAnimation: []) }
                if !came.isEmpty { table.insertRows(at: IndexSet(came), withAnimation: []) }
                table.endUpdates()
            }
            for r in old[went] where hosts[r.id] != nil && !now[came].contains(where: { $0.id == r.id }) { hosts.removeValue(forKey: r.id)?.removeFromSuperview() }
            other.subtract(IndexSet(came))
            if !other.isEmpty { table.noteHeightOfRows(withIndexesChanged: other) }
            if !freed.isEmpty { recell(freed) }
        }
    }

    /// These rows are cells again, now that their hosting views have left the table itself.
    private func recell(_ which: IndexSet) {
        let there = which.filteredIndexSet { $0 < table.numberOfRows }
        guard !there.isEmpty else { return }
        // (one that is out of view and still has a cell, as the row that had the keyboard may, AppKit lets go of a moment later)
        table.reloadData(forRowIndexes: there, columnIndexes: [0])
    }

    /// Changes rows, with nothing of AppKit's own animation, and says so to the scroll controller by the text's frame alone.
    private func changeRows(_ change: () -> Void) {
        let outer = changing
        changing = true
        scrollView.quiet = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        change()
        placed = nil
        placeStaying()
        NSAnimationContext.endGrouping()
        CATransaction.commit()
        changing = outer
        scrollView.quiet = outer
        if !changing, selectionWaits { letSelectionGo() }
    }

    /// A row laid itself out at another height (what Claude thought was opened, a page measured, Code for Page).
    private func rowResized(_ h: QCRowHost) {
        // (a row laid out in the middle of a change of the rows is told to the table right after it)
        guard !changing else { return DispatchQueue.main.async { [weak self, weak h] in if let h { self?.rowResized(h) } } }
        guard let i = rows.firstIndex(where: { $0.id == h.id }) else { return }
        changeRows {
            h.fitRoom()
            table.noteHeightOfRows(withIndexesChanged: [i])
        }
        if h.stays != .page, h.content.mayHavePage {
            // (not while the row is being laid out)
            DispatchQueue.main.async { [weak self, weak h] in
                guard let self, let h, self.hosts[h.id] === h else { return }
                self.keepPage(h); self.placeStaying()
            }
        }
    }

    // MARK: How wide it is

    override func layout() {
        super.layout()
        if scrollView.frame != bounds { scrollView.frame = bounds }
        defer { if words, let v = value { show(v) } }
        guard lookNow != look, bounds.width > 0 else { return }
        look = lookNow
        table.tableColumns[0].width = look.width
        guard !rows.isEmpty else { return update() }
        changeRows {
            // while the user drags the window's edge only the rows in view follow it at every step; the others when the drag ends
            let seen = inLiveResize ? table.rows(in: table.visibleRect) : NSRange(location: 0, length: rows.count)
            for (i, r) in rows.enumerated() {
                guard let h = hosts[r.id] else { continue }
                if seen.contains(i) || h.stays != nil { h.take(look); h.measure() } else { waiting = true }
            }
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<rows.count))
        }
        update()
    }
    private var waiting = false

    /// The window's edge was let go: the rows out of view take the width, and what is in view stays where it is.
    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        guard waiting else { return }
        waiting = false
        let top = table.rows(in: table.visibleRect).location, o = scroll.offset()
        let into = rows.indices.contains(top) ? o - table.rect(ofRow: top).minY : 0
        changeRows {
            for h in hosts.values where h.take(look) { h.measure() }
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<rows.count))
        }
        if rows.indices.contains(top) { scroll.hold(at: table.rect(ofRow: top).minY + into) }
    }

    /// The text's column, from the scroll view's width: it starts and ends inside the gutters the edge handles stand in (QCEdgeLayout). It is as
    /// wide with an overlay scroller as beside a legacy one, which takes its width out of what the rows have.
    private var lookNow: QCRowLook {
        let clip = scrollView.contentView.frame.width, all = scrollView.frame.width
        guard clip > 0 else { return look }
        return QCRowLook(width: clip, leading: QCEdgeLayout.leftGutter,
                         trailing: QCEdgeLayout.rightGutter(scrollView.scrollerStyle, inset: scrollView.scrollerStyle == .legacy ? all - clip : 0),
                         scale: window?.backingScaleFactor ?? 2, face: palette.face, highContrast: palette.highContrast)
    }

    // MARK: Where things are

    private var placed: [QCTurnPlace]?
    /// Where each turn's question, answer and footer are, in the chat's order, whether their rows are in view or not.
    var places: [QCTurnPlace] {
        if let placed { return placed }
        var out: [QCTurnPlace] = []
        for (i, r) in rows.enumerated() {
            guard case .turn(let t) = r.content, let h = hosts[r.id] else { continue }
            if t.piece.begins { out.append(QCTurnPlace(id: t.turn.id)) }
            guard let k = out.indices.last else { continue }
            let y = table.rect(ofRow: i).minY
            func span(_ part: QCTurnPart) -> QCSpan? { h.places.parts[part].map { QCSpan(top: y + $0.top, height: $0.height) } }
            if let q = span(.question) { out[k].question = q }
            if let a = span(.answer) { out[k].answer = out[k].answer.map { QCSpan(top: $0.top, height: a.end - $0.top) } ?? a }
            if let f = span(.footer) { out[k].footer = f }
        }
        placed = out
        return out
    }

    /// The text's column, in the text's own coordinates.
    var column: ClosedRange<CGFloat> { look.leading...max(look.leading, look.width - look.trailing) }

    /// The current match of find is another one: its row, when it isn't in the window, is brought there first (the text itself then tells where
    /// its line is: QCFindAnchor).
    private func reveal(_ now: (turn: UUID, at: QCFindReveal)?, was: QCFindReveal?) {
        guard let now, now.at.token != was?.token else { return }
        let i = rows.firstIndex { r in
            guard case .turn(let t) = r.content, t.turn.id == now.turn else { return false }
            return now.at.key.block < 0 || t.piece == .whole ? t.piece.begins : t.piece.blocks?.contains(now.at.key.block) == true
        }
        guard let i, hosts[rows[i].id]?.window == nil else { return }
        let r = table.rect(ofRow: i)
        scroll.bring(QCSpan(top: r.minY, height: r.height))
        scrollView.layoutSubtreeIfNeeded()
    }

    // MARK: The pointer

    /// The pointer came to a row or left it (a row that goes out of the window under it is told no exit: it says so itself): the keys under a
    /// turn show while it is on any row of that turn.
    private func pointer(_ on: Bool, _ row: QCRowID) {
        guard !changing else { return DispatchQueue.main.async { [weak self] in self?.pointer(on, row) } }
        let id: UUID
        switch row { case .turn(let t, _), .foot(let t): id = t; default: return }
        let was = pointed[id] != nil
        if on { pointed[id, default: []].insert(row) } else { pointed[id]?.remove(row) }
        if pointed[id]?.isEmpty == true { pointed[id] = nil }
        if (pointed[id] != nil) != was { update() }
    }

    // MARK: Rows that stay in the window

    /// A row that has an html block's page now lies in the table itself, at its row's place, for as long as it is in the chat.
    private func keepPage(_ h: QCRowHost) {
        guard h.stays != .page, h.content.mayHavePage, h.hasPage else { return }
        stay(h, .page)
    }

    /// Its page went with the text (Ask again): a row like any other from here on, or the one with the keyboard. True: it is to be a cell again.
    private func dropPage(_ h: QCRowHost) -> Bool {
        guard h.stays == .page, !h.content.mayHavePage else { return false }
        if let r = window?.firstResponder as? NSView, r.isDescendant(of: h) { h.stays = .selection; return false }
        unpin(h)
        return true
    }

    private func unpin(_ h: QCRowHost) {
        h.stays = nil
        h.removeFromSuperview()
        h.fitRoom()
    }

    /// (From its cell, when it was in one: it never leaves the window.)
    private func stay(_ h: QCRowHost, _ why: QCRowHost.Stay) {
        h.stays = why
        table.addSubview(h)
    }

    /// The view moved: the row whose text has the keyboard stays in the window when it goes out of view, and is a cell again once another
    /// view has the keyboard. In the middle of a change of the rows (the table moves the view as it takes rows out) the table is asked for
    /// no row of its own: the one that is to be a cell again waits until the change is made.
    private func keepSelection() {
        if changing { selectionWaits = true } else { letSelectionGo() }
        guard let r = window?.firstResponder as? NSView, r !== table, r.isDescendant(of: table),
              let i = rows.firstIndex(where: { hosts[$0.id].map { $0.stays == nil && r.isDescendant(of: $0) } ?? false }), i < table.numberOfRows,
              !table.rect(ofRow: i).intersects(scrollView.contentView.bounds), let h = hosts[rows[i].id] else { return }
        stay(h, .selection)
        placeStaying()
        // (AppKit may take the keyboard from a view that changes places)
        if window?.firstResponder !== r { window?.makeFirstResponder(r) }
    }
    private var selectionWaits = false

    /// The row that stayed for a selection and hasn't the keyboard any more.
    private func letSelectionGo() {
        selectionWaits = false
        let r = window?.firstResponder as? NSView
        var freed = IndexSet()
        for (i, row) in rows.enumerated() {
            guard let h = hosts[row.id], h.stays == .selection, r?.isDescendant(of: h) != true else { continue }
            unpin(h)
            freed.insert(i)
        }
        if !freed.isEmpty { recell(freed) }
    }

    private func placeStaying() {
        guard hosts.values.contains(where: { $0.stays != nil }) else { return }
        for (i, r) in rows.enumerated() where i < table.numberOfRows {
            guard let h = hosts[r.id], h.stays != nil else { continue }
            let f = table.rect(ofRow: i)
            if h.frame != f { h.frame = f }
        }
    }

    // MARK: The table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard rows.indices.contains(row) else { return 1 }
        if case .space(let h) = rows[row].content { return h }
        return max(1, hosts[rows[row].id]?.tall ?? 1)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = QCRowCell()
        if rows.indices.contains(row), let h = hosts[rows[row].id], h.stays == nil {
            // (one that came into view while the window's edge is dragged has the width it had; its own layout tells its new height)
            if h.take(look) || h.takeWhatWaits() { drawn += 1 }
            cell.hold(h)
        }
        return cell
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }
}

// MARK: - The views

/// The chat's scroll view: tells when its scroller took or gave back some of its width.
final class QCTranscriptScroll: NSScrollView {
    var tiled: () -> Void = {}
    override func tile() { super.tile(); tiled() }

    /// Set while the text grows by itself. An overlay scroller is not on show then, and stays so: told of each new height it would be faded in
    /// and out again for every word (an animation on a thread of its own, which every drawing then waits for). The next scroll of the
    /// user's puts its knob right. A scroller that is always on show follows as ever.
    var quiet = false
    override func reflectScrolledClipView(_ clip: NSClipView) {
        if quiet, scrollerStyle == .overlay { return }
        super.reflectScrolledClipView(clip)
    }
}

/// The table of the chat's rows, with nothing of a table to be seen or pressed: no selection, no focus. Where no row has anything the
/// panel's drag surface lies (the space under a short chat), and scrolling goes up to the scroll view as ever.
final class QCTranscriptTable: NSTableView {
    /// The rows were laid out anew.
    var tiled: () -> Void = {}
    private let floor = QCDragView()
    /// Counts the rows asked for anew in the middle of a change of the rows, for the checks: AppKit isn't made for that, and there are none.
    private(set) var reloadsInside = 0
    private var inside = 0
    override func endUpdates() { inside += 1; super.endUpdates(); inside -= 1 }
    override func noteHeightOfRows(withIndexesChanged rows: IndexSet) { inside += 1; super.noteHeightOfRows(withIndexesChanged: rows); inside -= 1 }
    override func reloadData(forRowIndexes rows: IndexSet, columnIndexes columns: IndexSet) {
        if inside > 0 { reloadsInside += 1 }
        super.reloadData(forRowIndexes: rows, columnIndexes: columns)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        floor.frame = bounds
        floor.autoresizingMask = [.width, .height]
        addSubview(floor, positioned: .below, relativeTo: nil)
    }
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var acceptsFirstResponder: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Every view in a row takes its own clicks, the first one too (a table would keep it for a selection).
    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) { nextResponder?.rightMouseDown(with: event) }
    override func menu(for event: NSEvent) -> NSMenu? { nil }

    /// A cell is as wide as the table: no column has room of its own at its sides.
    override func frameOfCell(atColumn column: Int, row: Int) -> NSRect { rect(ofRow: row) }

    override func tile() { super.tile(); tiled() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview, !isHidden, frame.contains(point) else { return nil }
        // a row that stays in the window lies in the table itself, and a cell drawn later may lie over it: it is asked first
        let p = convert(point, from: superview)
        for case let h as QCRowHost in subviews where h.frame.contains(p) { if let v = h.hitTest(p) { return v } }
        guard let v = super.hitTest(point) else { return nil }
        return v === self || v is NSTableRowView || v is QCRowCell ? floor : v
    }
}

/// A row's place in the table while the row is in view.
final class QCRowCell: NSView {
    override var isFlipped: Bool { true }

    func hold(_ h: QCRowHost) {
        h.autoresizingMask = []
        h.frame = NSRect(origin: .zero, size: h.room)
        addSubview(h)
    }
}

/// A row: its SwiftUI view, as tall as that view's own layout finds.
final class QCRowHost: NSHostingView<QCRowView> {
    let id: QCRowID
    private(set) var content: QCRowContent
    private var look: QCRowLook
    /// It shows something older than `content` (out of the window: it takes it when it comes back).
    private var waits = false
    /// How tall it is, and where its parts are in it.
    private(set) var tall: CGFloat = 0
    let places: QCRowPlaces
    /// Why it lies in the table itself and stays in the window out of view; nil: it is a cell's.
    enum Stay { case page, selection }
    var stays: Stay?
    /// It was laid out at another height than it said.
    var resized: (QCRowHost) -> Void = { _ in }
    private let parts: QCChatParts
    /// The pointer came to the row, or left it.
    let onHover: (Bool) -> Void

    init(_ id: QCRowID, _ content: QCRowContent, _ look: QCRowLook, _ parts: QCChatParts, onHover: @escaping (QCRowID, Bool) -> Void) {
        self.id = id; self.content = content; self.look = look; self.parts = parts
        places = QCRowPlaces()
        self.onHover = { onHover(id, $0) }
        super.init(rootView: QCRowView(content: content, look: look, places: places, parts: parts, onHover: self.onHover))
        sizingOptions = []          // (its size is the table's to give: no constraints, no ideal size to work out)
        if #available(macOS 13.3, *) { safeAreaRegions = [] }
    }
    @MainActor required init(rootView: QCRowView) { fatalError("made with its row") }
    @MainActor required dynamic init?(coder: NSCoder) { nil }

    private func draw() {
        waits = false
        rootView = QCRowView(content: content, look: look, places: places, parts: parts, onHover: onHover)
    }

    /// What the row shows is another thing. `now` false: drawn when it comes back to the window. True when it was drawn.
    @discardableResult func take(_ c: QCRowContent, now: Bool) -> Bool {
        content = c
        if now { draw() } else { waits = true }
        return now
    }
    @discardableResult func takeWhatWaits() -> Bool {
        guard waits else { return false }
        draw()
        return true
    }
    /// Another width. True when it was drawn for it (it is to be measured then).
    @discardableResult func take(_ l: QCRowLook) -> Bool {
        guard l != look else { return false }
        look = l
        draw()
        return true
    }

    /// Lays the row out at its width, in the window or not: `tall` and the places in it are right when this returns.
    func measure() {
        measuring = true
        fitRoom()
        needsLayout = true
        layoutSubtreeIfNeeded()
        tall = places.height
        fitRoom()
        measuring = false
    }
    private var measuring = false

    /// The view's own size: the row's, but for a row in a cell with room to grow under it (nothing is drawn there, and the cell's bounds keep
    /// the pointer out), so that a line more in an answer is one layout of the row and not a second one for its new height.
    var room: NSSize { NSSize(width: look.width, height: stays != nil ? max(1, tall) : ((tall / 1024).rounded(.down) + 1) * 1024) }
    func fitRoom() { if frame.size != room { setFrameSize(room) } }

    override func layout() {
        super.layout()
        guard !measuring, abs(places.height - tall) > 0.01 else { return }
        tall = places.height
        resized(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { onHover(false) }
    }

    /// There is an html block's page in it.
    var hasPage: Bool {
        func has(_ v: NSView) -> Bool { v is QCInlinePageView || v.subviews.contains(where: has) }
        return has(self)
    }

    /// None: the row has no constraints (`sizingOptions`). SwiftUI asks for them after every drawing all the same, and AppKit would tell it
    /// to the whole panel, whose root would be laid out once more for each word that streams in.
    override var needsUpdateConstraints: Bool {
        get { false }
        set {}
    }

    // (as the panel's own content view is: QuickChatHostingView)
    override var safeAreaInsets: NSEdgeInsets { NSEdgeInsetsZero }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func cursorUpdate(with event: NSEvent) { if !QCViewerOverlay.covers(self) { super.cursorUpdate(with: event) } }
}
