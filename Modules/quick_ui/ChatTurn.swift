// The UI module (Modules/quick_ui): one question and its answer in the chat: the question's bubble, what Claude thought, the answer's
// Markdown block by block (Blocks.swift), and under it the row of its keys. A code block's top row (Code | Page, ⤢ and Copy) is here, the
// page it can show in InlinePage.swift, the colours of its code in CodeHighlight.swift.

import SwiftUI

/// A question in its bubble, then the answer. Under the last answer its actions (Copy, Ask again) and who answered;
/// under earlier ones the same row only while the pointer is on that turn (its room is kept, so nothing moves).
struct QCTurnView: View {
    let turn: QCTurnValue
    let first: Bool
    let last: Bool
    /// The answer was copied a moment ago (⌘⇧C and a click say the same thing).
    var copied = false
    let parts: QCChatParts
    /// The chat's scroll (nil in a picture), for the footer's "Go to the start".
    var scroll: QCChatScroll? = nil
    /// The message was just scrolled to: its bubble flashes.
    var flashing = false
    /// The answer was just scrolled to or copied: it is lit the same way (a lighter ground behind the text, a few points
    /// wider than the column, so the text never moves).
    var answerFlashing = false
    /// This answer's first line is above the visible area: its footer has "Go to the start".
    var above = false
    /// Which part of the turn this is, in the chat's rows (TranscriptRows.swift), and that part's blocks. A picture draws the whole turn.
    var piece = QCTurnPiece.whole
    var blocks: [QuickChatBlock]? = nil
    /// Where the row's layout notes the question, the answer and the footer (nil in a picture: nothing scrolls there).
    var places: QCRowPlaces? = nil
    /// The pointer is on the turn, on whichever of its rows; and where this row says that it is on it, or gone (nil: it keeps that to itself).
    var hovered = false
    var onHover: ((Bool) -> Void)? = nil
    @State private var hover = false
    /// Deferred selection during active streaming: equals `settleKey` once streaming pauses.
    @State private var settledKey: StreamSettleKey?
    @Environment(\.qcFooterBelow) private var footerBelow
    @Environment(\.qc) private var qc

    /// Pause duration after the last arriving token before enabling text selection on an active streaming turn.
    static let selectionSettleNanoseconds: UInt64 = 300_000_000

    private struct StreamSettleKey: Equatable, Sendable {
        let busy: Bool
        let length: Int
        let blockCount: Int
    }

    private var settleKey: StreamSettleKey {
        let shownBlocks = blocks ?? turn.blocks
        let length = piece == .whole ? turn.answer.utf8.count : (shownBlocks?.reduce(0) { $0 + $1.bytes } ?? 0)
        return StreamSettleKey(busy: turn.busy, length: length, blockCount: shownBlocks?.count ?? 0)
    }

    /// True when this row owns the trailing block of an active streaming turn.
    private var hasTrailingActiveBlock: Bool {
        guard turn.busy else { return false }
        switch piece {
        case .whole: return true
        case .foot: return false
        case .head(let range), .more(let range):
            guard let total = turn.blocks?.count else { return true }
            return range.upperBound >= total
        }
    }

    /// Selection is deferred only on the trailing active block while tokens stream, and enabled immediately when streaming finishes or pauses.
    private var answerSelectable: Bool { !hasTrailingActiveBlock || settledKey == settleKey }

    var body: some View {
        stack {
            if piece.begins { asked }
            if !turn.answer.isEmpty, piece != .foot {
                QCAnswer(text: turn.answer, blocks: blocks ?? turn.blocks, from: piece.blocks?.lowerBound, marks: turn.marks, selectable: answerSelectable, source: parts.answers).equatable()
                    .background(lit)
                    // (under the question, or under the row before, as far as two blocks are apart)
                    .qcPart(.answer, under: !piece.begins ? QCAnswer.spacing : turn.thought != nil ? 4 : 10)
            }
            if piece.ends { under }
        }
        .background(alignment: .top) { litEnd }
        .onHover { if let onHover { onHover($0) } else { hover = $0 } }
        .task(id: settleKey) {
            let key = settleKey
            guard hasTrailingActiveBlock else {
                if settledKey != nil { settledKey = nil }
                return
            }
            guard settledKey != key else { return }
            try? await Task.sleep(nanoseconds: Self.selectionSettleNanoseconds)
            guard !Task.isCancelled else { return }
            settledKey = key
        }
    }

    /// The parts one under the other: in the chat by a layout that notes where they are.
    @ViewBuilder private func stack<Parts: View>(@ViewBuilder _ parts: () -> Parts) -> some View {
        if let places { QCPartsStack(places: places) { parts() } }
        else { VStack(alignment: .leading, spacing: 0) { parts() } }
    }

    /// The light behind an answer just scrolled to or copied, a few points wider than its text. An answer in several rows is lit as one: its
    /// first row has the round top, the row under the answer the round end (`litEnd`), and those between fill the gap to the one before.
    @ViewBuilder private var lit: some View {
        let light = answerFlashing ? qc.lit : .clear
        switch piece {
        case .whole, .foot: RoundedRectangle(cornerRadius: 8, style: .continuous).fill(light).padding(-6)
        case .head: QCBottomRounded(radius: 8).rotation(.degrees(180)).fill(light).padding([.horizontal, .top], -6)
        case .more: Rectangle().fill(light).padding(.horizontal, -6).padding(.top, -QCAnswer.spacing)
        }
    }
    @ViewBuilder private var litEnd: some View {
        if piece == .foot, answerFlashing { QCBottomRounded(radius: 8).fill(qc.lit).frame(height: 6).padding(.horizontal, -6) }
    }

    /// The question, and what Claude thought before the answer.
    @ViewBuilder private var asked: some View {
        // the chat began on the API key: said once, before its first message
        if let n = turn.keyNote, n.above { QCKeyNote(text: n.text).padding(.bottom, 10) }
        HStack {
            Spacer(minLength: 56)        // a bubble is at most about 82% of the chat's width
            VStack(alignment: .trailing, spacing: 6) {
                if !turn.attachments.isEmpty { QCSentAttachments(items: turn.attachments) }
                if !turn.question.isEmpty {       // pictures or files alone have no bubble
                    // (a picture's chip stands in the words where it was written: QCSentLine)
                    QCSentLine.text(turn.words, palette: qc)
                        .font(.system(size: 14))
                        .lineSpacing(3)
                        .foregroundColor(qc.text)
                        .qcSelectable(turn.selectable)
                        .fixedSize(horizontal: false, vertical: true)
                        .qcFindAnchor(turn.marks.reveal(-1, 0), length: (turn.question as NSString).length)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        // a message scrolled to: the whole bubble's background is lighter for about a second, then plain again
                        // (no fade, no animation)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(flashing ? qc.lit : qc.bubble))
                        // (Silver's white bubble is parted from its light window by the line)
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(qc.light || qc.highContrast ? qc.line : .clear))
                }
            }
        }
        // after the previous turn's actions row: about 32 pt between an answer and the next question
        .qcPart(.question, under: first ? 0 : 4)
        // the plan's limit was full and this question went on with the API key: said once, under it
        if let n = turn.keyNote, !n.above { QCKeyNote(text: n.text).padding(.top, 10) }
        if let thought = turn.thought { QCThought(thought: thought).padding(.top, 12) }
    }

    /// What stands under the answer: the waiting mark, the row of its keys, why it didn't come.
    @ViewBuilder private var under: some View {
        if turn.busy {
            // while a web tool runs, the dot has a muted line beside it: "Reading example.com…"
            HStack(spacing: 8) {
                QCPulse()
                if let line = turn.activity {
                    Text(line).font(.system(size: 12.5)).foregroundColor(qc.muted).lineLimit(1).truncationMode(.tail)
                }
            }
            .padding(.top, 10)
        }
        if turn.finished, !(footerBelow && last) {
            // ⌘⇧C on an earlier answer says "Copied" under it; the answer being read aloud keeps its footer (its stop button)
            let shown = last || hover || hovered || copied || turn.reading
            // hidden, it still takes the pointer: moving down from the answer onto Copy keeps the turn hovered
            footer.opacity(shown ? 1 : 0).qcPart(.footer, under: 4)
        }
        if let p = turn.problem {      // a full limit only while it is still full, on the latest turn
            QCProblemView(problem: p, privacy: parts.privacy)
                .padding(.top, 12).padding(.bottom, 8)
        } else if turn.retry {
            // refused on a limit that has room again: ask it again
            QCButton(title: "Retry", privacy: parts.privacy) { parts.act(.again) }.padding(.top, 10).padding(.bottom, 8)
        }
    }

    /// The footer's icons, in order: go to the start (only while the answer's first line is above the view), copy, ask
    /// again (the last answer only) and read aloud (an answer with text), then the words.
    enum FooterAction { case start, copy, again, speak }
    static func footerActions(above: Bool, last: Bool, speak: Bool = true) -> [FooterAction] {
        (above ? [.start] : []) + [.copy] + (last ? [.again] : []) + (speak ? [.speak] : [])
    }

    /// 24 pt: Go to the start (only while the answer's first line is above the view), Copy and Ask again (their glyphs on the
    /// chat's edge), then "Opus 5.5 · high · 7.8 s".
    private var footer: some View {
        HStack(spacing: 0) {
            ForEach(Self.footerActions(above: above, last: last, speak: turn.hasAnswerText), id: \.self) { a in
                switch a {
                case .start:
                    QCIconButton(symbol: "arrow.up.to.line", help: QCNavHelp.start, small: true,
                                 label: "Go to the start of this answer") { scroll?.goToStart(ofAnswer: turn.id) }
                case .copy:
                    QCIconButton(symbol: copied ? "checkmark" : "doc.on.doc", help: "Copy ⇧⌘C", small: true) { parts.act(.copyAnswer(turn.id)) }
                case .again:
                    QCIconButton(symbol: "arrow.clockwise", help: "Ask again", small: true) { parts.act(.again) }
                case .speak:
                    // the Mac's voice, on the device: the stop glyph while this answer is being read
                    QCIconButton(symbol: turn.reading ? "stop.fill" : "speaker.wave.2", help: turn.reading ? "Stop reading" : "Read aloud", small: true,
                                 label: turn.reading ? "Stop reading" : "Read this answer aloud") { parts.act(.speak(turn.id)) }
                }
            }
            Text(copied ? "Copied" : turn.footer).font(.system(size: 12)).foregroundColor(qc.muted).lineLimit(1).padding(.leading, 4)
        }
        .frame(height: QCSpace.small)
        .padding(.leading, -5)
    }
}

/// "Thinking…" while it thinks, then "Thought for 5 s"; a click shows what it thought (as Claude Code reports it).
struct QCThought: View {
    let thought: QCTurnValue.Thought
    @State private var open = false
    @Environment(\.qc) private var qc

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: {
                HStack(spacing: 5) {
                    Text(thought.underWay ? "Thinking…" : thought.seconds.map { "Thought for " + QCFormat.seconds($0) } ?? "Thought")
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(open ? 90 : 0))
                }
                .font(.system(size: 12.5)).foregroundColor(qc.muted).frame(height: 20)
                .qcControl()
            }
            .buttonStyle(.plain)
            .disabled(thought.text.isEmpty)
            if open, !thought.text.isEmpty {
                Text(thought.text).font(.system(size: 12.5)).foregroundColor(qc.muted).lineSpacing(3)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 12)
                    .overlay(Rectangle().fill(qc.line).frame(width: 2), alignment: .leading)
            }
        }
    }
}

public enum QCFormat {
    /// 2.4 s, 12 s, 1 min 5 s.
    public static func seconds(_ s: Double) -> String {
        if s < 10 { return String(format: "%.1f s", s) }
        if s < 60 { return "\(Int(s.rounded())) s" }
        let m = Int(s) / 60, r = Int(s) % 60
        return r == 0 ? "\(m) min" : "\(m) min \(r) s"
    }
}

/// An answer's Markdown, block by block. Equatable on its text, so an answer that's done isn't parsed and drawn again while a later one
/// streams. Each of its blocks is one of these too (`place`), equatable on the block, so while an answer streams only the block that
/// grows is drawn again. (`source`, how it is read and what its keys do, is always the same one.)
public struct QCAnswer: View, Equatable {
    let text: String
    /// The text's blocks where they are known already (an answer that streamed in: QCTurnValue.blocks); nil: read from the text.
    let blocks: [QuickChatBlock]?
    /// This is one block of an answer, `blocks`' only one, and its place there; nil: a whole answer.
    let place: Int?
    /// `blocks` are some of an answer's, one row of the chat (QCTurnPiece), the first of them at this place in it; nil: all of them.
    let from: Int?
    /// Find in chat: the matches in this answer, painted into its texts (equal marks: nothing is drawn again).
    let marks: QCFindMarks
    /// Deferred while streaming is active; enabled once streaming pauses or completes.
    public let selectable: Bool
    let source: QCAnswerSource
    @Environment(\.qc) private var qc

    /// Between two blocks.
    static let spacing: CGFloat = 10

    public init(text: String, blocks: [QuickChatBlock]? = nil, place: Int? = nil, from: Int? = nil, marks: QCFindMarks = QCFindMarks(), selectable: Bool = true, source: QCAnswerSource) {
        self.text = text; self.blocks = blocks; self.place = place; self.from = from; self.marks = marks; self.selectable = selectable; self.source = source
    }

    public nonisolated static func == (a: QCAnswer, b: QCAnswer) -> Bool {
        a.place == b.place && a.from == b.from && a.marks == b.marks && a.selectable == b.selectable && (a.place == nil && a.from == nil ? a.text == b.text : a.blocks == b.blocks)
    }

    public var body: some View {
        if let place, let b = blocks?.first { block(b, place) }
        else {
            let list = blocks ?? source.blocks(text)
            let lastIndex = list.count - 1
            VStack(alignment: .leading, spacing: Self.spacing) {
                ForEach(Array(list.enumerated()), id: \.offset) { i, b in
                    // Completed blocks stay selectable continuously; only the trailing active block defers selection.
                    let blockSelectable = i < lastIndex || selectable || Self.isCompletedBlock(b)
                    QCAnswer(text: "", blocks: [b], place: (from ?? 0) + i, marks: marks, selectable: blockSelectable, source: source).equatable()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static func isCompletedBlock(_ b: QuickChatBlock) -> Bool {
        switch b {
        case .code(_, _, _, let closed): return closed
        case .rule: return true
        default: return false
        }
    }

    @ViewBuilder private func block(_ b: QuickChatBlock, _ i: Int) -> some View {
        switch b {
        case .paragraph(let s):
            prose(s, i)
        case .heading(let level, let s):
            let a = marks.highlighted(Self.styled(source.inline(s), qc), i, 0)
            Text(a).font(.system(size: level <= 2 ? 17 : 15, weight: .semibold))
                .foregroundColor(qc.text).fixedSize(horizontal: false, vertical: true).qcSelectable(selectable)
                .qcFindAnchor(marks.reveal(i, 0), length: marks.length(a, i, 0))
        case .bullets(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { j, it in
                    HStack(alignment: .firstTextBaseline, spacing: 8) { Text("•").foregroundColor(qc.muted); prose(it, i, j) }
                }
            }
        case .numbered(let start, let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { j, it in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(start + j).").font(.system(size: 14).monospacedDigit()).foregroundColor(qc.muted)
                        prose(it, i, j)
                    }
                }
            }
        case .quote(let s):
            prose(s, i).padding(.leading, 12)
                .overlay(Rectangle().fill(qc.line).frame(width: 2), alignment: .leading)
        case .code(let lang, let code, let meta, let closed):
            QCCodeBlock(language: lang, code: code, meta: meta, closed: closed, block: i, marks: marks, selectable: selectable, source: source)
        case .rule:
            Rectangle().fill(qc.line).frame(height: 1)
        case .table(let header, let align, let rows):
            QCTableView(header: header, align: align, rows: rows, block: i, marks: marks, selectable: selectable) { source.inline($0) }
        }
    }

    /// `block` and `sub` name the text for Find.
    private func prose(_ s: String, _ block: Int, _ sub: Int = 0) -> some View {
        QCProse(text: s, block: block, sub: sub, marks: marks, selectable: selectable, inline: source.inline).equatable()
    }

    /// Inline Markdown as it is read, with `code` in the mono font and a warm colour.
    public static func styled(_ inline: AttributedString, _ palette: QCPalette = .std) -> AttributedString {
        var a = inline
        for run in a.runs where run.inlinePresentationIntent?.contains(.code) == true {
            a[run.range].font = .system(size: 12.5, design: .monospaced)
            a[run.range].foregroundColor = palette.inlineCode
        }
        return a
    }
}

/// A paragraph, or an item of a list: the system font at 14 on 21 pt lines, one family across the window. Equal while its words and marks
/// are (`inline`, how the app reads them, is always the same reading), so of a list that grows only the item that does is read again.
private struct QCProse: View, Equatable {
    let text: String
    let block: Int
    let sub: Int
    let marks: QCFindMarks
    let selectable: Bool
    let inline: (String) -> AttributedString
    @Environment(\.qc) private var qc

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.text == b.text && a.block == b.block && a.sub == b.sub && a.marks == b.marks && a.selectable == b.selectable
    }

    var body: some View {
        let a = marks.highlighted(QCAnswer.styled(inline(text), qc), block, sub)
        return Text(a)
            .font(.system(size: 14))
            .foregroundColor(qc.text)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .qcSelectable(selectable)
            .qcFindAnchor(marks.reveal(block, sub), length: marks.length(a, block, sub))
    }
}

public struct QCCodeBlock: View {
    let language: String
    let code: String
    /// The fence's words after the language: ```html code shows an html block's code first.
    var meta = ""
    /// Its closing fence has come: only then does an html block show its page (InlinePage.swift).
    var closed = true
    /// Find in chat: which block of the answer this is, and the matches in it.
    var block = 0
    var marks = QCFindMarks()
    /// Deferred while streaming is active; enabled once settled.
    var selectable = true
    let source: QCAnswerSource
    /// Optional externally-owned tint cache (used by deterministic checks to inspect algorithmic counts).
    private let externalTint: QCCodeTint?
    /// The side the user clicked (Code | Page): it wins for this block.
    @State private var picked: Bool?
    /// The page couldn't be made safe (the rule list didn't compile): the code, and a line saying so.
    @State private var unsafe = false
    /// What was read of the code for its colours.
    @State private var ownedTint = QCCodeTint()
    /// Single-pass overflow flag: flips only when `contentWidth` crosses `availableWidth`, avoiding `ViewThatFits` 2x evaluation.
    @State private var scrolls = false
    @Environment(\.qcRendering) private var rendering
    @Environment(\.qc) private var qc

    public init(language: String, code: String, meta: String = "", closed: Bool = true, block: Int = 0, marks: QCFindMarks = QCFindMarks(),
                selectable: Bool = true, source: QCAnswerSource, tint: QCCodeTint? = nil) {
        self.language = language; self.code = code; self.meta = meta; self.closed = closed; self.block = block
        self.marks = marks; self.selectable = selectable; self.source = source; self.externalTint = tint
    }

    private var tint: QCCodeTint { externalTint ?? ownedTint }

    /// A complete html block: it has the Code | Page switch and ⤢.
    private var html: Bool { QCFence.isHTML(language) && closed }
    /// The page is the side wanted (the model's choice by its fence until the user clicks).
    private var pageSide: Bool { picked ?? !QCFence.codeFirst(meta) }
    /// The page is the side on show (and marked in the switch): not when it couldn't be made safe.
    private var pageShown: Bool { html && pageSide && !unsafe }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // a 28 pt top row: the language (and an html block's Code | Page), then ⤢ and Copy as icons; it stays above
            // the page, which is drawn only inside the block below it
            HStack(spacing: 0) {
                Text(language.isEmpty ? "code" : language).font(.system(size: 11.5)).foregroundColor(qc.muted)
                if html {
                    QCCodePageSwitch(page: Binding(get: { pageShown }, set: { picked = $0 }), copy: copy, targets: source.targets).padding(.leading, 8)
                }
                Spacer()
                if html { QCPreviewButton(targets: source.targets) { source.act(.openPage(code)) } }
                QCCopyIcon(copy: copy)         // the code, whichever side shows
            }
            .padding(.leading, 12).padding(.trailing, 2)
            .frame(height: QCSpace.row)
            Rectangle().fill(qc.line).frame(height: 1)
            if pageShown {
                QCInlinePageBlock(html: code, pages: source.pages, targets: source.targets, failed: $unsafe)
            } else {
                if html && pageSide {
                    Text("The page can't be made safe here, so its code shows.").font(.system(size: 11.5)).foregroundColor(qc.muted)
                        .padding(EdgeInsets(top: 6, leading: 12, bottom: 0, trailing: 12))
                }
                if rendering {        // a picture can't draw a scroll view
                    codeText.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped()
                } else {
                    // Single-pass width measurement: lines that fit need no scroll view, and `codeText` is evaluated at most once per chunk.
                    Group {
                        if scrolls {
                            ScrollView(.horizontal, showsIndicators: false) {
                                codeText.qcOnWidthChange { updateContentWidth($0) }
                            }
                        } else {
                            codeText
                                .qcOnWidthChange { updateContentWidth($0) }
                                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                                .clipped()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .qcOnWidthChange { updateAvailableWidth($0) }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(qc.code))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(qc.line))
        // another block in this place (Ask again wrote a new answer): the last one's click and its failure don't carry over
        .onChange(of: code) { _ in picked = nil; unsafe = false }
        .onChange(of: meta) { _ in picked = nil }
    }

    private func updateAvailableWidth(_ width: CGFloat) {
        tint.availableWidth = width
        let needed = width > 0 && tint.contentWidth > width + 0.5
        if needed != scrolls { scrolls = needed }
    }

    private func updateContentWidth(_ width: CGFloat) {
        tint.contentWidth = width
        let needed = tint.availableWidth > 0 && width > tint.availableWidth + 0.5
        if needed != scrolls { scrolls = needed }
    }

    private var copy: () -> Void { { [act = source.act, code] in act(.copy(code)) } }

    /// Code this long, in bytes, stays in pieces once it is done too: as one text it takes tens of milliseconds to lay out. With colours
    /// that comes sooner.
    static let long = 16 * 1024, longInColours = 6 * 1024
    private var isLong: Bool { code.utf8.count > (colours == nil ? Self.long : Self.longInColours) }

    /// How the code is read for its colours (CodeHighlight.swift); nil: it stays plain, for a language the fence doesn't name or one not
    /// known, and for a block nobody reads.
    private var colours: QCCodeLanguage? { code.utf8.count > QCCodeReader.longBlock ? nil : QCCodeLanguage.named(language) }

    @ViewBuilder private var codeText: some View {
        let lang = colours
        let hasMarks = !marks.ranges(block, 0).isEmpty
        let tailSelectable = selectable || closed
        let _ = tint.recordEvaluation(code: code, language: lang, closed: closed, hasMarks: hasMarks, selectable: tailSelectable, scrolls: scrolls)
        Group {
            // still coming, or long: immutable 32-line frozen-prefix chunks behind monotonic IDs, so only the trailing active chunk
            // is cut, lexed and laid out again as tokens arrive. A short block that is done is one text again, selectable across all lines.
            if !rendering, !closed || isLong, !hasMarks {
                let chunks = tint.chunks(code, language: lang, closed: closed, light: qc.light)
                let frozenPrefix = chunks.dropLast()
                let trailing = chunks.last
                VStack(alignment: .leading, spacing: QCCodePiece.lineSpacing) {
                    ForEach(frozenPrefix) { chunk in
                        QCCodeChunkView(chunk: chunk, selectable: true).equatable()
                    }
                    if let trailing {
                        if trailing.subChunks.isEmpty || tailSelectable {
                            QCCodeChunkView(chunk: trailing, selectable: tailSelectable).equatable()
                        } else {
                            ForEach(trailing.subChunks) { sub in
                                QCCodeSubChunkView(sub: sub, selectable: false).equatable()
                            }
                        }
                    }
                }
            } else {
                let a = marks.highlighted(lang.map { tint.whole(code, $0, light: qc.light) } ?? AttributedString(code), block, 0)
                QCCodePiece.styled(Text(a), selectable: tailSelectable)
                    .qcFindAnchor(marks.reveal(block, 0), length: marks.length(a, block, 0))
            }
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 10, trailing: 12))
    }
}

/// One immutable 32-line chunk of a code block, keyed by its monotonic ID and rendering the pre-highlighted text cached in `QCCodeTint`.
private struct QCCodeChunkView: View, Equatable {
    let chunk: QCCodeChunk
    let selectable: Bool

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.selectable == b.selectable && a.chunk == b.chunk
    }

    var body: some View {
        QCCodePiece.styled(chunk.tinted.map { Text($0) } ?? Text(chunk.text), selectable: selectable)
    }
}

/// One 1-4 line sub-chunk inside the single trailing active 32-line chunk, limiting per-token CoreText layout to the active tail.
private struct QCCodeSubChunkView: View, Equatable {
    let sub: QCCodeSubChunk
    let selectable: Bool

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.selectable == b.selectable && a.sub == b.sub
    }

    var body: some View {
        QCCodePiece.styled(sub.tinted.map { Text($0) } ?? Text(sub.text), selectable: selectable)
    }
}

private extension View {
    /// Single-pass width observer using `onGeometryChange` on macOS 15+ and a zero-cost fallback on macOS 13-14.
    @ViewBuilder func qcOnWidthChange(_ action: @escaping @MainActor (CGFloat) -> Void) -> some View {
        if #available(macOS 15.0, *) {
            onGeometryChange(for: CGFloat.self) { $0.size.width } action: { action($0) }
        } else {
            background(GeometryReader { g in
                let width = g.size.width
                Color.clear
                    .onAppear { action(width) }
                    .onChange(of: width) { action($0) }
            })
        }
    }
}

/// Some lines of a code block that is long, or still coming.
struct QCCodePiece: View, Equatable {
    let text: String
    /// How it is read for its colours (nil: plain), and where in the code it begins.
    var language: QCCodeLanguage?
    var place = QCCodePlace.start
    var selectable = true
    @Environment(\.qc) private var qc

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.text == b.text && a.language === b.language && a.place == b.place && a.selectable == b.selectable
    }

    static let lineSpacing: CGFloat = 3

    var body: some View {
        Self.styled(language.map { Text(QCCodeReader.tinted(text, $0, from: place, light: qc.light)) } ?? Text(text), selectable: selectable)
    }

    static func styled(_ text: Text, selectable: Bool = true) -> some View { QCCodeText(text: text, selectable: selectable) }

    /// The code cut after every `lines` lines (the line break between two pieces belongs to neither).
    static func cut(_ code: String, every lines: Int = 40) -> [String] {
        var out: [String] = [], n = 0
        let u = code.utf8
        var from = u.startIndex, at = from
        while let end = u[at...].firstIndex(of: 0x0A) {
            n += 1
            at = u.index(after: end)
            if n % lines == 0 { out.append(String(code[from..<end])); from = at }
        }
        out.append(String(code[from...]))
        return out
    }
}

/// Some code as it is set: mono, in the face's code ink where no colour of its own says otherwise.
private struct QCCodeText: View {
    let text: Text
    let selectable: Bool
    @Environment(\.qc) private var qc
    var body: some View {
        text.font(.system(size: 12.5, design: .monospaced))
            .lineSpacing(QCCodePiece.lineSpacing)
            .foregroundColor(qc.codeText)
            .qcSelectable(selectable)
            .fixedSize()
    }
}

/// Copy in a code block's top row: its icon turns into a tick for a moment.
struct QCCopyIcon: View {
    let copy: () -> Void
    @State private var done = false
    var body: some View {
        QCIconButton(symbol: done ? "checkmark" : "doc.on.doc", help: "Copy", small: true) {
            copy(); done = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { done = false }
        }
    }
}

/// Claude's waiting mark: an orange dot that breathes.
struct QCPulse: View {
    var size: CGFloat = 9
    @State private var on = false
    @Environment(\.qc) private var qc
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Circle().fill(qc.accent).frame(width: size, height: size)
            .opacity(on || still ? 1 : 0.3)          // with Reduce motion: lit, and still
            .animation(still ? nil : .easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: on)
            .onAppear { on = true }
    }
}

/// Set while drawing a picture of the edge handles: the last answer's footer is below the picture's bottom edge (out of view),
/// as it is whenever the left handle shows. No picture shows the pair with the footer in view: the app never does.
private struct QCFooterBelowKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    public var qcFooterBelow: Bool {
        get { self[QCFooterBelowKey.self] }
        set { self[QCFooterBelowKey.self] = newValue }
    }
}
