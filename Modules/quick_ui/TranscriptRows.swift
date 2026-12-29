// The UI module (Modules/quick_ui): what the chat's rows are (Transcript.swift draws them). A turn is one row: the question, the answer and
// the row of its keys together. An answer longer than `QCTurnPiece.most` is cut into rows between its blocks (a text is selected within one
// block anyway), so that while it streams only its last few blocks are looked at again: the rows before them are finished, and a
// finished row is neither drawn nor measured again. Where an answer is cut depends on its finished blocks alone, so a row that is there
// stays the same row to the end, with what the person opened or picked in it.
//
// A row tells, from what it showed before, whether anything changed and whether that can change its height (`QCRowChange`), so a row out of
// sight takes a new colour or a tick only once it is seen again.

import SwiftUI
import cl_ui

/// Which part of a turn a row shows.
enum QCTurnPiece: Equatable {
    case whole
    /// The question, what was thought, and the answer's first blocks.
    case head(Range<Int>)
    /// More of its blocks.
    case more(Range<Int>)
    /// What stands under the answer: the waiting mark, the keys, a problem.
    case foot

    var begins: Bool { switch self { case .whole, .head: return true; case .more, .foot: return false } }
    var ends: Bool { switch self { case .whole, .foot: return true; case .head, .more: return false } }
    var blocks: Range<Int>? { switch self { case .head(let r), .more(let r): return r; case .whole, .foot: return nil } }

    /// A row holds this many blocks at most, and goes on to the next row once it has this many bytes.
    static let most = (blocks: 12, bytes: 2400)

    /// An answer's blocks, cut into rows.
    static func cut(_ blocks: [QuickChatBlock]) -> [Range<Int>] {
        var out: [Range<Int>] = [], from = 0, bytes = 0
        for (i, b) in blocks.enumerated() {
            if i > from, i - from >= most.blocks || bytes >= most.bytes { out.append(from..<i); from = i; bytes = 0 }
            bytes += b.bytes
        }
        if from < blocks.count { out.append(from..<blocks.count) }
        return out
    }
}

extension QuickChatBlock {
    /// How much text it holds, about.
    var bytes: Int {
        switch self {
        case .paragraph(let s), .heading(_, let s), .quote(let s), .code(_, let s, _, _): return s.utf8.count
        case .bullets(let items), .numbered(_, let items): return items.reduce(0) { $0 + $1.utf8.count }
        case .rule: return 0
        case .table(let header, _, let rows): return (header + rows.joined()).reduce(0) { $0 + $1.utf8.count }
        }
    }

    /// A complete html block: it may show its page (InlinePage.swift).
    var mayBePage: Bool { if case .code(let language, _, _, true) = self { return QCFence.isHTML(language) } else { return false } }
}

enum QCRowID: Hashable {
    case top, note, turn(UUID, Int), foot(UUID), queued(UUID), ended, notice, bottom
}

/// How a row differs from what it showed: not at all, in its look alone, or so that its height may be another.
enum QCRowChange: Comparable { case none, look, shape }

/// What a turn's row shows.
struct QCTurnRow {
    var turn: QCTurnValue
    var piece = QCTurnPiece.whole
    /// The answer's blocks in this row (all of them in a whole one).
    var blocks: [QuickChatBlock] = []
    var first = false
    var last = false
    var copied = false
    var flashing = false
    var answerFlashing = false
    var above = false
    /// The pointer is on the turn, on whichever of its rows.
    var hovered = false

    func change(from o: QCTurnRow) -> QCRowChange {
        let t = turn, u = o.turn
        if piece != o.piece || first != o.first { return .shape }
        var change = QCRowChange.none
        func look(_ differs: Bool) { if differs { change = max(change, .look) } }
        if piece.begins {
            if t.question != u.question || t.keyNote?.text != u.keyNote?.text || t.keyNote?.above != u.keyNote?.above || t.selectable != u.selectable
                || t.attachments.map(\.id) != u.attachments.map(\.id) || !QCTurnValue.Thought.same(t.thought, u.thought) { return .shape }
            // (a picture's tile and its chip read the picture as they are drawn: it may have been drawn on)
            look(!t.attachments.isEmpty || flashing != o.flashing)
        }
        if piece == .whole ? t.answer != u.answer : blocks != o.blocks { return .shape }
        // (the row under the answer too: it draws the end of the light)
        look(answerFlashing != o.answerFlashing)
        if piece != .foot { look(t.marks != u.marks) }
        if piece.ends {
            if t.busy != u.busy || t.activity != u.activity || t.finished != u.finished || t.retry != u.retry || t.hasAnswerText != u.hasAnswerText
                || !QCProblemValue.same(t.problem, u.problem) { return .shape }
            look(t.footer != u.footer || t.reading != u.reading || last != o.last || copied != o.copied || above != o.above || hovered != o.hovered)
        }
        return change
    }
}

/// What a row of the chat shows.
enum QCRowContent {
    /// Room with nothing in it (over the first row, under the last).
    case space(CGFloat)
    case note(QCWords)
    case turn(QCTurnRow)
    case queued(QCQueuedValue, first: Bool)
    case ended(String)
    case problem(QCProblemValue)
    case switching(QCSwitchValue?)

    func change(from o: QCRowContent) -> QCRowChange {
        switch (self, o) {
        case (.space(let a), .space(let b)): return a == b ? .none : .shape
        case (.note(let a), .note(let b)): return a == b ? .none : .shape
        case (.turn(let a), .turn(let b)): return a.change(from: b)
        case (.queued(let a, let f), .queued(let b, let g)): return a.note == b.note && f == g && a.attachments.isEmpty && b.attachments.isEmpty ? .none : .shape
        case (.ended(let a), .ended(let b)): return a == b ? .none : .shape
        case (.problem(let a), .problem(let b)): return QCProblemValue.same(a, b) ? .none : .shape
        case (.switching(let a), .switching(let b)): return QCSwitchValue.same(a, b) ? .none : .shape
        default: return .shape
        }
    }

    /// It may show an html block's page.
    var mayHavePage: Bool { if case .turn(let t) = self { return t.blocks.contains(where: \.mayBePage) } else { return false } }
}

// (what a notice's keys do is the same as long as they say the same: their closures ask the app as it is then)
extension QCNoticeKey {
    func same(_ o: QCNoticeKey) -> Bool {
        title == o.title && address == o.address && after == o.after && ghost == o.ghost && waits == o.waits && shortcut == o.shortcut
    }
    static func same(_ a: [QCNoticeKey], _ b: [QCNoticeKey]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { $0.same($1) } }
}
extension QCProblemValue {
    static func same(_ a: QCProblemValue?, _ b: QCProblemValue?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return a.words == b.words && a.calm == b.calm && a.detail == b.detail && QCNoticeKey.same(a.keys, b.keys) && a.found == b.found
            && QCNoticeKey.same(a.reopen.map { [$0] } ?? [], b.reopen.map { [$0] } ?? [])
    }
}
extension QCSwitchValue {
    static func same(_ a: QCSwitchValue?, _ b: QCSwitchValue?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return a.waiting == b.waiting && a.caution == b.caution && a.words == b.words && a.steps == b.steps && QCNoticeKey.same(a.keys, b.keys)
    }
}
extension QCTurnValue.Thought {
    static func same(_ a: Self?, _ b: Self?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return a.text == b.text && a.underWay == b.underWay && a.seconds == b.seconds
    }
}

// MARK: - A row's layout, and where its parts are

/// The parts of a turn that the chat's scrolling asks about (QCChatScroll).
enum QCTurnPart: Hashable, Sendable { case question, answer, footer }

/// A stretch of the text: how far its top is below the start (of the row, or of the whole text), and its height.
struct QCSpan: Equatable, Sendable {
    var top: CGFloat
    var height: CGFloat
    var end: CGFloat { top + height }
}

/// What a row's own layout found: its height, and where a turn's parts are in it. One pass of the layout tells all of it, so nothing is
/// measured apart from being laid out. (Behind a lock: a `Layout` belongs to no actor, and what it found is read on the main one.)
final class QCRowPlaces: @unchecked Sendable {
    private let lock = NSLock()
    private var found: (height: CGFloat, parts: [QCTurnPart: QCSpan]) = (0, [:])
    fileprivate(set) var height: CGFloat {
        get { lock.withLock { found.height } }
        set { lock.withLock { found.height = newValue } }
    }
    fileprivate(set) var parts: [QCTurnPart: QCSpan] {
        get { lock.withLock { found.parts } }
        set { lock.withLock { found.parts = newValue } }
    }
}

private struct QCPartKey: LayoutValueKey { static let defaultValue: (part: QCTurnPart, padding: CGFloat)? = nil }

extension View {
    /// `padding` over the view, which is `part` of the turn: the row's layout notes where it is, the padding left out.
    func qcPart(_ part: QCTurnPart, under padding: CGFloat) -> some View {
        self.padding(.top, padding).layoutValue(key: QCPartKey.self, value: (part, padding))
    }
}

/// A turn's parts one under the other, from the left, as a VStack without spacing has them, each noted where it lands.
struct QCPartsStack: Layout {
    let places: QCRowPlaces

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
        return CGSize(width: proposal.width ?? sizes.map(\.width).max() ?? 0, height: sizes.reduce(0) { $0 + $1.height })
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y: CGFloat = 0, parts: [QCTurnPart: QCSpan] = [:]
        for s in subviews {
            let fit = ProposedViewSize(width: bounds.width, height: nil), h = s.sizeThatFits(fit).height
            s.place(at: CGPoint(x: bounds.minX, y: bounds.minY + y), anchor: .topLeading, proposal: fit)
            if let (part, padding) = s[QCPartKey.self] { parts[part] = QCSpan(top: y + padding, height: h - padding) }
            y += h
        }
        places.parts = parts
    }
}

/// The row as its hosting view holds it: as wide as the view and as tall as it needs, whatever height the view has at the time; the height
/// is noted, and the table gives it to the row.
struct QCRowFrame: Layout {
    let places: QCRowPlaces

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let fit = ProposedViewSize(width: bounds.width, height: nil)
        var h: CGFloat = 0
        for s in subviews {
            h = max(h, s.sizeThatFits(fit).height)
            s.place(at: bounds.origin, anchor: .topLeading, proposal: fit)
        }
        places.height = h
    }
}

/// What all rows share: the text's column (the same in every one), how fine the screen is, and the chat's face (each row is a hosting
/// view of its own, which the window root's face doesn't reach).
struct QCRowLook: Equatable {
    var width: CGFloat = 0
    var leading: CGFloat = 0
    var trailing: CGFloat = 0
    var scale: CGFloat = 2
    var face = Face.std
    var highContrast = false
}

/// A row's view.
struct QCRowView: View {
    let content: QCRowContent
    let look: QCRowLook
    let places: QCRowPlaces
    let parts: QCChatParts
    /// The pointer came to the row, or left it.
    let onHover: (Bool) -> Void

    var body: some View {
        QCRowFrame(places: places) {
            row
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.leading, look.leading).padding(.trailing, look.trailing)
        }
        .qcDraggable()
        .environment(\.qcChatScroll, parts.scroll)          // a page that changes height tells it first
        .environment(\.displayScale, look.scale)            // (a row is measured before it is in the window)
        .qcFace(look.face, highContrast: look.highContrast)
        .ignoresSafeArea()
    }

    @ViewBuilder private var row: some View {
        switch content {
        case .space: Color.clear
        case .note(let words): QCNote(words: words, privacy: parts.privacy).padding(.top, 14)
        case .turn(let t):
            QCTurnView(turn: t.turn, first: t.first, last: t.last, copied: t.copied, parts: parts, scroll: parts.scroll, flashing: t.flashing,
                       answerFlashing: t.answerFlashing, above: t.above, piece: t.piece, blocks: t.blocks, places: places, hovered: t.hovered, onHover: onHover)
        case .queued(let m, let first): QCQueuedView(message: m, first: first, act: parts.act)
        case .ended(let text): QCEndNote(text: text).padding(.top, 12)
        case .problem(let p): QCProblemView(problem: p, privacy: parts.privacy).padding(.top, 12)
        case .switching(let s): QCSwitchView(notice: s, privacy: parts.privacy).padding(.top, 12)
        }
    }
}
