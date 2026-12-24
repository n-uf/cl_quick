// The UI module (Modules/quick_ui): one question and its answer in the chat: the question's bubble, what Claude thought, the answer's
// Markdown block by block (Blocks.swift), and under it the row of its keys. A code block's top row (Code | Page, ⤢ and Copy) is here, the
// page it can show in InlinePage.swift.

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
    /// The chat's scroll (nil in a picture): the message tells it where it is, for ▲ ▼.
    var scroll: QCChatScroll? = nil
    /// The message was just scrolled to: its bubble flashes.
    var flashing = false
    /// The answer was just scrolled to or copied: it is lit the same way (a lighter ground behind the text, a few points
    /// wider than the column, so the text never moves).
    var answerFlashing = false
    /// This answer's first line is above the visible area: its footer has "Go to the start".
    var above = false
    @State private var hover = false
    @Environment(\.qcFooterBelow) private var footerBelow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // the chat began on the API key: said once, before its first message
            if let n = turn.keyNote, n.above { QCKeyNote(text: n.text).padding(.bottom, 10) }
            HStack {
                Spacer(minLength: 56)        // a bubble is at most about 82% of the chat's width
                VStack(alignment: .trailing, spacing: 6) {
                    if !turn.attachments.isEmpty { QCSentAttachments(items: turn.attachments) }
                    if !turn.question.isEmpty {       // pictures or files alone have no bubble
                        // (a picture's chip stands in the words where it was written: QCSentLine)
                        QCSentLine.text(turn.words)
                            .font(.system(size: 14))
                            .lineSpacing(3)
                            .foregroundColor(QCColor.text)
                            .qcSelectable(turn.selectable)
                            .fixedSize(horizontal: false, vertical: true)
                            .qcFindAnchor(turn.marks.reveal(-1, 0), length: (turn.question as NSString).length)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            // a message scrolled to: the whole bubble's background is lighter for about a second, then plain again
                            // (no fade, no animation)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(flashing ? QCColor.lit : QCColor.bubble))
                    }
                }
            }
            .background(anchor(.question))
            // after the previous turn's actions row: about 32 pt between an answer and the next question
            .padding(.top, first ? 0 : 4)
            // the plan's limit was full and this question went on with the API key: said once, under it
            if let n = turn.keyNote, !n.above { QCKeyNote(text: n.text).padding(.top, 10) }
            if let thought = turn.thought { QCThought(thought: thought).padding(.top, 12) }
            if !turn.answer.isEmpty {
                QCAnswer(text: turn.answer, blocks: turn.blocks, marks: turn.marks, source: parts.answers).equatable().background(anchor(.answer))
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(answerFlashing ? QCColor.lit : .clear).padding(-6))
                    .padding(.top, turn.thought != nil ? 4 : 10)
            }
            if turn.busy {
                // while a web tool runs, the dot has a muted line beside it: "Reading example.com…"
                HStack(spacing: 8) {
                    QCPulse()
                    if let line = turn.activity {
                        Text(line).font(.system(size: 12.5)).foregroundColor(QCColor.muted).lineLimit(1).truncationMode(.tail)
                    }
                }
                .padding(.top, 10)
            }
            if turn.finished, !(footerBelow && last) {
                // ⌘⇧C on an earlier answer says "Copied" under it; the answer being read aloud keeps its footer (its stop button)
                let shown = last || hover || copied || turn.reading
                // hidden, it still takes the pointer: moving down from the answer onto Copy keeps the turn hovered
                footer.background(anchor(.footer)).padding(.top, 4).opacity(shown ? 1 : 0)
            }
            if let p = turn.problem {      // a full limit only while it is still full, on the latest turn
                QCProblemView(problem: p, privacy: parts.privacy)
                    .padding(.top, 12).padding(.bottom, 8)
            } else if turn.retry {
                // refused on a limit that has room again: ask it again
                QCButton(title: "Retry", privacy: parts.privacy) { parts.act(.again) }.padding(.top, 10).padding(.bottom, 8)
            }
        }
        .onHover { hover = $0 }
    }

    /// The footer's icons, in order: go to the start (only while the answer's first line is above the view), copy, ask
    /// again (the last answer only) and read aloud (an answer with text), then the words.
    enum FooterAction { case start, copy, again, speak }
    static func footerActions(above: Bool, last: Bool, speak: Bool = true) -> [FooterAction] {
        (above ? [.start] : []) + [.copy] + (last ? [.again] : []) + (speak ? [.speak] : [])
    }

    /// Behind a message's row, or an answer: where it is (a picture has no scroll view).
    @ViewBuilder private func anchor(_ kind: QCChatScroll.AnchorKind) -> some View {
        if let scroll { QCAnchor(scroll: scroll, kind: kind, id: turn.id) }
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
            Text(copied ? "Copied" : turn.footer).font(.system(size: 12)).foregroundColor(QCColor.muted).lineLimit(1).padding(.leading, 4)
        }
        .frame(height: QCSpace.small)
        .padding(.leading, -5)
    }
}

/// "Thinking…" while it thinks, then "Thought for 5 s"; a click shows what it thought (as Claude Code reports it).
struct QCThought: View {
    let thought: QCTurnValue.Thought
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: {
                HStack(spacing: 5) {
                    Text(thought.underWay ? "Thinking…" : thought.seconds.map { "Thought for " + QCFormat.seconds($0) } ?? "Thought")
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(open ? 90 : 0))
                }
                .font(.system(size: 12.5)).foregroundColor(QCColor.muted).frame(height: 20)
                .qcControl()
            }
            .buttonStyle(.plain)
            .disabled(thought.text.isEmpty)
            if open, !thought.text.isEmpty {
                Text(thought.text).font(.system(size: 12.5)).foregroundColor(QCColor.muted).lineSpacing(3)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 12)
                    .overlay(Rectangle().fill(QCColor.line).frame(width: 2), alignment: .leading)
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
    /// Find in chat: the matches in this answer, painted into its texts (equal marks: nothing is drawn again).
    let marks: QCFindMarks
    let source: QCAnswerSource

    public init(text: String, blocks: [QuickChatBlock]? = nil, place: Int? = nil, marks: QCFindMarks = QCFindMarks(), source: QCAnswerSource) {
        self.text = text; self.blocks = blocks; self.place = place; self.marks = marks; self.source = source
    }

    public static func == (a: QCAnswer, b: QCAnswer) -> Bool {
        a.place == b.place && a.marks == b.marks && (a.place == nil ? a.text == b.text : a.blocks == b.blocks)
    }

    public var body: some View {
        if let place, let b = blocks?.first { block(b, place) }
        else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array((blocks ?? source.blocks(text)).enumerated()), id: \.offset) { i, b in
                    QCAnswer(text: "", blocks: [b], place: i, marks: marks, source: source).equatable()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func block(_ b: QuickChatBlock, _ i: Int) -> some View {
        switch b {
        case .paragraph(let s):
            prose(s, i)
        case .heading(let level, let s):
            let a = marks.highlighted(Self.styled(source.inline(s)), i, 0)
            Text(a).font(.system(size: level <= 2 ? 17 : 15, weight: .semibold))
                .foregroundColor(QCColor.text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                .qcFindAnchor(marks.reveal(i, 0), length: marks.length(a, i, 0))
        case .bullets(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { j, it in
                    HStack(alignment: .firstTextBaseline, spacing: 8) { Text("•").foregroundColor(QCColor.muted); prose(it, i, j) }
                }
            }
        case .numbered(let start, let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { j, it in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(start + j).").font(.system(size: 14).monospacedDigit()).foregroundColor(QCColor.muted)
                        prose(it, i, j)
                    }
                }
            }
        case .quote(let s):
            prose(s, i).padding(.leading, 12)
                .overlay(Rectangle().fill(QCColor.line).frame(width: 2), alignment: .leading)
        case .code(let lang, let code, let meta, let closed):
            QCCodeBlock(language: lang, code: code, meta: meta, closed: closed, block: i, marks: marks, source: source)
        case .rule:
            Rectangle().fill(QCColor.line).frame(height: 1)
        case .table(let header, let align, let rows):
            QCTableView(header: header, align: align, rows: rows, block: i, marks: marks) { Self.styled(source.inline($0)) }
        }
    }

    /// The system font at 14 on 21 pt lines: one family across the window. `block` and `sub` name the text for Find.
    private func prose(_ s: String, _ block: Int, _ sub: Int = 0) -> some View {
        let a = marks.highlighted(Self.styled(source.inline(s)), block, sub)
        return Text(a)
            .font(.system(size: 14))
            .foregroundColor(QCColor.text)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .qcFindAnchor(marks.reveal(block, sub), length: marks.length(a, block, sub))
    }

    /// Inline Markdown as it is read, with `code` in the mono font and a warm colour.
    public static func styled(_ inline: AttributedString) -> AttributedString {
        var a = inline
        for run in a.runs where run.inlinePresentationIntent?.contains(.code) == true {
            a[run.range].font = .system(size: 12.5, design: .monospaced)
            a[run.range].foregroundColor = QCColor.inlineCode
        }
        return a
    }
}

struct QCCodeBlock: View {
    let language: String
    let code: String
    /// The fence's words after the language: ```html code shows an html block's code first.
    var meta = ""
    /// Its closing fence has come: only then does an html block show its page (InlinePage.swift).
    var closed = true
    /// Find in chat: which block of the answer this is, and the matches in it.
    var block = 0
    var marks = QCFindMarks()
    let source: QCAnswerSource
    /// The side the user clicked (Code | Page): it wins for this block.
    @State private var picked: Bool?
    /// The page couldn't be made safe (the rule list didn't compile): the code, and a line saying so.
    @State private var unsafe = false
    @Environment(\.qcRendering) private var rendering

    /// A complete html block: it has the Code | Page switch and ⤢.
    private var html: Bool { QCFence.isHTML(language) && closed }
    /// The page is the side wanted (the model's choice by its fence until the user clicks).
    private var pageSide: Bool { picked ?? !QCFence.codeFirst(meta) }
    /// The page is the side on show (and marked in the switch): not when it couldn't be made safe.
    private var pageShown: Bool { html && pageSide && !unsafe }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // a 28 pt top row: the language (and an html block's Code | Page), then ⤢ and Copy as icons; it stays above
            // the page, which is drawn only inside the block below it
            HStack(spacing: 0) {
                Text(language.isEmpty ? "code" : language).font(.system(size: 11.5)).foregroundColor(QCColor.muted)
                if html {
                    QCCodePageSwitch(page: Binding(get: { pageShown }, set: { picked = $0 }), copy: copy, targets: source.targets).padding(.leading, 8)
                }
                Spacer()
                if html { QCPreviewButton(targets: source.targets) { source.act(.openPage(code)) } }
                QCCopyIcon(copy: copy)         // the code, whichever side shows
            }
            .padding(.leading, 12).padding(.trailing, 2)
            .frame(height: QCSpace.row)
            Rectangle().fill(QCColor.line).frame(height: 1)
            if pageShown {
                QCInlinePageBlock(html: code, pages: source.pages, targets: source.targets, failed: $unsafe)
            } else {
                if html && pageSide {
                    Text("The page can't be made safe here, so its code shows.").font(.system(size: 11.5)).foregroundColor(QCColor.muted)
                        .padding(EdgeInsets(top: 6, leading: 12, bottom: 0, trailing: 12))
                }
                if rendering {        // a picture can't draw a scroll view
                    codeText.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped()
                } else {
                    ScrollView(.horizontal, showsIndicators: false) { codeText }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(QCColor.code))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(QCColor.line))
        // another block in this place (Ask again wrote a new answer): the last one's click and its failure don't carry over
        .onChange(of: code) { _ in picked = nil; unsafe = false }
        .onChange(of: meta) { _ in picked = nil }
    }

    private var copy: () -> Void { { [act = source.act, code] in act(.copy(code)) } }

    private var codeText: some View {
        let a = marks.highlighted(AttributedString(code), block, 0)
        return Text(a)
            .font(.system(size: 12.5, design: .monospaced))
            .lineSpacing(3)
            .foregroundColor(QCColor.codeText)
            .textSelection(.enabled)
            .fixedSize()
            .qcFindAnchor(marks.reveal(block, 0), length: marks.length(a, block, 0))
            .padding(EdgeInsets(top: 8, leading: 12, bottom: 10, trailing: 12))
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
    var body: some View {
        Circle().fill(QCColor.accent).frame(width: size, height: size)
            .opacity(on ? 1 : 0.3)
            .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: on)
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
