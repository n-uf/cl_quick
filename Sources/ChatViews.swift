// QuickChatViews: the quick chat's bar and chat window (QuickChat.swift), in Claude's own dark colours rather than
// cl_audit's front panel: it should feel like Claude. The bar is a field over one row of controls; the first message
// turns it into a chat window: the account line on top, the chat, and the field box at the bottom, all on one 10 pt
// outer gap (QCSpace). Answers are Markdown in the system font, code blocks have Copy, and the last answer says which
// model gave it. The profile is a picker that opens a menu; the model and thinking are bars picked directly
// (QCStepControl).

import AddressPrivacy
import AppKit
import ClaudeAuth
import Combine
import MenuRows
import PDFKit
import ProfileCore
import SwiftUI
import cl_speech
import cl_ui
import quick_ui

/// The panel is as wide as the user made it (the bar and the chat share the width). Both modes fill the panel: the chat's
/// answers scroll inside it, the bar's field takes any height above its own (the bar's least height is its content's, which
/// the hosting view reports as its intrinsic height: QuickChat.fit). The card fills the panel, so macOS's own resize zones
/// (QuickChatPanel) lie on its visible edges; the panel's transparent title bar is no safe area.
struct QuickChatRoot: View {
    static let width: CGFloat = 520            // the first width of the card
    static let windowHeight: CGFloat = 580     // the chat's first height
    static let minWidth: CGFloat = 320         // the key row fits on one line from here (QCControls narrows: dot, letters, bars)
    // header, a line of chat and the field at one line; a taller field asks for more (220 with the 40 pt header it had)
    static let minWindowHeight: CGFloat = 180 + QCSpace.header
    static let margin: CGFloat = 0             // none: the card's edges are the window's, where macOS's resize zones are
    @ObservedObject var model: QuickChatModel
    @ObservedObject private var lightbox = QCLightboxState.shared
    @Environment(\.qcRendering) private var rendering

    var body: some View {
        Group {
            if model.isWindow { QCWindow(model: model) } else { QCBar(model: model) }
        }
        .frame(minWidth: Self.minWidth, maxWidth: .infinity,
               minHeight: model.isWindow ? Self.minWindowHeight : nil, maxHeight: .infinity, alignment: .top)
        .padding(rendering ? 0 : Self.margin)
        // under the picture viewer's lightbox the card is not drawn at all: the lightbox's strip is clear, and so are its
        // surface's rounded corners (the content stays laid out, and is back as it was when the lightbox closes)
        .opacity(lightbox.up ? 0 : 1)
        .allowsHitTesting(!lightbox.up)
        .accessibilityHidden(lightbox.up)
        // the picture viewer's lightbox lies in this, over everything (ImageOverlay.swift; a picture draws none)
        .overlay { if !rendering { QCLightboxSlot() } }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - The bar

/// "Waiting on you" for the chat and the bar: what the module's section shows and does, wired to the waiting model (the one place
/// that does, so the two hosts say the same). `listHeight`: nil, the list takes all the room it is given (the chat); else its height.
func waitingSection(model: QuickChatModel, waiting: WaitingModel, listHeight: CGFloat?, onExpandedChange: @escaping (Bool) -> Void,
                    state: WaitingListState = WaitingListState(),
                    onClear: ((String) -> Void)? = nil, onClearAll: (([String]) -> Void)? = nil) -> WaitingSectionView {
    WaitingSectionView(strip: waiting.strip, rows: waiting.rows, state: state,
                       onOpen: { waiting.open($0) },
                       onAllow: { id, digest in waiting.allow(id, digest: digest) },
                       onDeny: { id, digest in waiting.deny(id, digest: digest) },
                       onAsk: { id in if let r = waiting.row(id) { model.askAboutWaiting(r) } },
                       onToggle: { _ in }, onShowAll: {}, onClose: { model.focusTick += 1 }, notice: waiting.notice,
                       listHeight: listHeight, onExpandedChange: onExpandedChange,
                       onClear: onClear ?? { waiting.clear($0) }, onClearAll: onClearAll ?? { waiting.clearAll($0) },          // Clear only hides (WaitingModel.clear)
                       onSend: { id, digest, answers in waiting.send(id, digest: digest, answers: answers) },
                       onCopy: { WaitingCopy.copy($0) })
}

struct QCBar: View {
    @ObservedObject var model: QuickChatModel
    /// "Waiting on you" above the field, closed until opened: the strip, and the list under it as tall as the chat's answers' zone.
    @ObservedObject private var waiting = WaitingModel.shared

    /// The open list's height on the bar: the chat's first height less its header, the strip and the field box.
    static let waitingListHeight: CGFloat = QuickChatRoot.windowHeight - QCSpace.header - 190
    /// What the list starts as when the section appears (the checks: a click can't be sent to the panel without making this program
    /// the active app, so a check starts the list open; the app always starts it closed).
    static var listStart = WaitingListState()

    /// The least the open list is cut to on a short screen (a page of rows shows; the rest scrolls).
    static let leastListHeight: CGFloat = 120

    /// The open list's height: as tall as it is made to be, or the height QuickChat.fit cut it to (`cap`) because the bar, with
    /// whatever else it holds (a draft's lines, a row of pictures), would not fit the screen; it scrolls. The bar itself moves up
    /// to stay on the screen (QuickChat.fit).
    static func listHeight(cap: CGFloat?) -> CGFloat {
        min(waitingListHeight, max(leastListHeight, cap ?? waitingListHeight))
    }

    var body: some View {
        // the field box on its own: the same text size and rows as in the window, with the window's corners
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let p = model.barProblem { QCProblemView(problem: p, model: model, answered: false) }
                else if model.switchNotice != nil { QCSwitchView(model: model) }
                else if model.blocked { QCProblemView(problem: .limitFull, model: model, answered: false) }
            }
            .padding(.bottom, 4)
            if model.screenAccessNote { QCProblemView(problem: .noScreenAccess, model: model, answered: false).padding(.bottom, 4) }
            if let note = model.accountNote { QCNote(words: note) }
            if let note = model.dictationNote { QCNote(text: note) }
            if let note = model.imageNote { QCNote(text: note) }
            // what waits for the person: nothing waits, nothing is drawn
            if !waiting.rows.isEmpty || waiting.notice != nil {
                waitingSection(model: model, waiting: waiting, listHeight: Self.listHeight(cap: model.waitingListCap),
                               onExpandedChange: { [model] open in
                                   model.waitingListOpen = open
                                   if !open, model.waitingListCap != nil { model.waitingListCap = nil }     // closed: the next opening starts from the full height
                               }, state: Self.listStart)
            }
            QCAttachRow(model: model)
            QCField(model: model, placeholder: "Ask anything", size: 15, grows: true)
            if let note = model.voiceNote { note }
            QCControls(model: model, inBar: true)
        }
        .padding(QCSpace.barPadding)
        .frame(maxHeight: .infinity, alignment: .top)       // a bar dragged taller gives the height to the field
        .qcDraggable()
        .background(RoundedRectangle(cornerRadius: QCSpace.corner, style: .continuous).fill(Self.fill))
        .overlay(RoundedRectangle(cornerRadius: QCSpace.corner, style: .continuous).strokeBorder(QCColor.line))
        .qcHoldLit(model.holding, corner: QCSpace.corner)          // a key held to talk: the field's lit hairline
        .qcDropOutline(model.dropTarget, corner: QCSpace.corner)
    }

    /// The card's fill: opaque (alpha 1), so nothing of the windows behind ever shows through.
    static let fill = QCColor.surface
}

// MARK: - The chat window

struct QCWindow: View {
    @ObservedObject var model: QuickChatModel
    /// How the chat scrolls (ChatScroll.swift): the model's, watched here for the floating control.
    @ObservedObject private var scroll: QCChatScroll
    /// Find in chat (ChatFind.swift): its bar over the top of the answers, and the matches the turns draw.
    @ObservedObject private var find: QCFindState
    /// "Waiting on you": the strip under the header and its list (Sources/WaitingModel.swift); nothing waits, nothing is drawn.
    @ObservedObject private var waiting = WaitingModel.shared
    /// The waiting list is open (it takes the answers' zone).
    @State private var waitingOpen = false
    @Environment(\.qcRendering) private var rendering

    init(model: QuickChatModel) {
        self.model = model
        scroll = model.scroll
        find = model.find
    }

    private var waitingListUp: Bool { waitingOpen && !waiting.rows.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            QCHeader(model: model).zIndex(1)         // its hover card hangs over the chat
            if !waiting.rows.isEmpty || waiting.notice != nil {
                // open, the list takes the whole answers' zone (the conversation is hidden meanwhile, below)
                waitingSection(model: model, waiting: waiting, listHeight: nil) { waitingOpen = $0 }
                    .padding(.horizontal, QCSpace.gap).padding(.bottom, 4)
            }
            Group {
            if rendering {
                // a picture can't draw a scroll view: the chat's end, clipped to the window, as if scrolled down
                Color.clear
                    .overlay(VStack(alignment: .leading, spacing: 0) { turns }.padding(chatPadding(scroll)), alignment: .bottom)
                    .clipped()
                    .overlay(alignment: .top) { fade }
                    .overlay { floating }
            } else {
                // the chat is at least as tall as the scroll view, so the empty space below a short one drags too. It is
                // an NSScrollView underneath; QCChatScroll watches it (the probe finds it), so following the end stops when
                // the user scrolls up, and the buttons scroll it.
                GeometryReader { geo in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            turns
                            Color.clear.frame(height: 1)
                        }
                        .padding(chatPadding(scroll))
                        .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .topLeading)
                        .environment(\.qcChatScroll, scroll)          // a page that changes height tells it first
                        .background(QCScrollProbe(scroll: scroll))
                        .qcDraggable()
                    }
                    .onChange(of: model.scrollTick) { _ in scroll.contentChanged() }
                    .onChange(of: model.followTick) { _ in scroll.jumpToLatest() }
                }
                .overlay(alignment: .top) { fade }
                .overlay { floating }
                // ⌘F: the find bar lies over the top of the answers (the window keeps its size)
                .overlay(alignment: .top) { if find.isOpen { QCFindBar(find: find) } }
                .onChange(of: find.isOpen) { _ in scroll.refresh() }          // the bar covers the top: Copy's message in view changes
                .frame(minHeight: 44)        // a line of chat stays, whatever the window
            }
            }
            // the waiting list open: the conversation is out of sight and out of reach (it keeps its place and comes back as it was)
            .frame(height: waitingListUp ? 0 : nil).opacity(waitingListUp ? 0 : 1).clipped()
            .allowsHitTesting(!waitingListUp).accessibilityHidden(waitingListUp)
            // Dictation off in macOS: its one line, over the field box
            if let note = model.dictationNote { QCNote(text: note).padding(.horizontal, QCSpace.gap).padding(.bottom, 6) }
            if let note = model.imageNote { QCNote(text: note).padding(.horizontal, QCSpace.gap).padding(.bottom, 6) }
            // the camera key without Screen Recording permission (the window's other problems are said in the turns)
            if model.screenAccessNote {
                QCProblemView(problem: .noScreenAccess, model: model, answered: false).padding(.horizontal, QCSpace.gap).padding(.bottom, 6)
            }
            // the field box: 10 pt from the window's sides and bottom, its text and controls 12 pt inside it
            VStack(alignment: .leading, spacing: 8) {
                QCAttachRow(model: model)
                // the whole box above the picker row is the field: its padding and the gap to the row press into it
                QCField(model: model, placeholder: "Reply…", size: 15,
                        area: EdgeInsets(top: model.images.isEmpty && model.files.isEmpty && model.preparing == 0 ? QCSpace.boxPadding.top : 0, leading: QCSpace.boxPadding.leading, bottom: 8, trailing: QCSpace.boxPadding.trailing))
                if let note = model.voiceNote { note.padding(.bottom, 2) }
                QCControls(model: model, inBar: false)
            }
            .padding(QCSpace.boxPadding)
            .qcDraggable()
            .background(RoundedRectangle(cornerRadius: QCSpace.boxCorner, style: .continuous).fill(QCColor.surface))
            .overlay(RoundedRectangle(cornerRadius: QCSpace.boxCorner, style: .continuous).strokeBorder(QCColor.line)
                .allowsHitTesting(false))          // the outline takes no press: its edge is the field's too
            .qcHoldLit(model.holding, corner: QCSpace.boxCorner)          // a key held to talk: the field's lit hairline
            .padding([.horizontal, .bottom], QCSpace.gap)
        }
        .frame(maxHeight: .infinity)
        .qcDraggable()
        .background(RoundedRectangle(cornerRadius: QCSpace.corner, style: .continuous).fill(Self.fill))
        .overlay(RoundedRectangle(cornerRadius: QCSpace.corner, style: .continuous).strokeBorder(QCColor.line))
        .qcDropOutline(model.dropTarget, corner: QCSpace.corner)
    }

    /// The window's fill: opaque (alpha 1), so nothing of the windows behind ever shows through.
    static let fill = QCColor.window

    /// The answers' text column: it starts and ends inside the gutters the edge handles stand in (QCEdgeLayout), clear of
    /// them, of macOS's resize band and of the scroller.
    func chatPadding(_ s: QCChatScroll) -> EdgeInsets {
        EdgeInsets(top: 4, leading: QCEdgeLayout.leftGutter, bottom: 12, trailing: QCEdgeLayout.rightGutter(s.scrollerStyle, inset: s.scrollerInset))
    }

    /// The answers scroll under the header through a short fade, not a hard edge.
    private var fade: some View {
        LinearGradient(colors: [QCColor.window, QCColor.window.opacity(0)], startPoint: .top, endPoint: .bottom)
            .frame(height: 10).allowsHitTesting(false)
    }

    /// The edge handles over the answers' bottom corners, above the field box (ChatScroll.swift).
    private var floating: some View { QCEdgeHandles(scroll: scroll, model: model) }

    @ViewBuilder private var turns: some View {
        if let note = model.accountNote { QCNote(words: note).padding(.top, 14) }
        ForEach(Array(model.turns.enumerated()), id: \.element.id) { i, t in
            QCTurnView(turn: t, first: i == 0 && model.accountNote == nil, last: i == model.turns.count - 1, model: model,
                       scroll: rendering ? nil : scroll, flashing: scroll.flash == t.id, answerFlashing: scroll.flashAnswer == t.id,
                       above: scroll.answersAbove.contains(t.id),
                       marks: find.marks[t.id] ?? QCFindMarks())
        }
        // messages sent while an answer runs (or a limit holds the account): in the chat at once, tagged Queued (ChatQueue.swift)
        ForEach(model.queued) { m in
            QCQueuedView(message: m, first: model.turns.isEmpty && m.id == model.queued.first?.id && model.accountNote == nil, model: model)
        }
        // the chat ended (idle, a crash, Stop that didn't stop): said once, under the turns that are left to read
        if let e = model.ended { QCEndNote(text: e.line).padding(.top, 12) }
        // a switch of account under way (or gone wrong) is said under the chat, in place of the full limit's own notice
        if model.switchNotice != nil {
            QCSwitchView(model: model).padding(.top, 12)
        } else if model.blocked, model.turns.last?.problem != .limitFull {
            // a limit filled since the last answer: said once, under the chat, with where to ask instead
            QCProblemView(problem: .limitFull, model: model, answered: false).padding(.top, 12)
        }
    }
}

/// The chat's top line: the session and week meters, then New chat and Hide. The profile is only the field row's key
/// ("● Main ⌄"), whose menu has the account's address and Settings for the profile.
struct QCHeader: View {
    @ObservedObject var model: QuickChatModel
    /// The pointer is on the meters: their card shows what the line had to leave out.
    @State private var meterHover = false
    @State private var line = QCLineState()
    @Environment(\.qcHover) private var pictureHover

    var body: some View {
        let on = meterHover || pictureHover
        // the meters on the left, on the window's 10 pt line (where the answers and the field box start), the empty
        // middle the window's to move, and in the corner New chat and Hide together in one darker capsule, 9 pt in from
        // the top and the right, its corners following the window's; 46 pt high, all centred on one line
        HStack(spacing: 8) {
            // the chat runs on the profile's API key: the meters beside it are the plan's, which this chat isn't using
            if model.onKey { QCKeyTag(text: APIKeyWords.tag) }
            QCHeaderInfo(level: model.level, meterHover: $meterHover, state: $line)
            HStack(spacing: 2) {
                QCCornerButton(symbol: "plus", help: "New chat (⌘N)", key: "new") { model.newChat() }
                QCCornerButton(symbol: "xmark", help: "Hide (Esc)", key: "close") { model.hide() }
            }
            .background(RoundedRectangle(cornerRadius: QCCornerButton.radius, style: .continuous).fill(QCCornerButton.capsuleFill))
            .qcControl()          // the gap between the two as well: a press anywhere on the capsule never moves the window
            .qcMark("header-buttons")
        }
        .padding(.leading, QCSpace.gap).padding(.trailing, QCSpace.cornerInset)
        .frame(height: QCSpace.header)
        .qcDraggable()
        .overlay(alignment: .topLeading) {
            // a card under the meters, on the same 10 pt line, only for what the line had to leave out: while the
            // pointer is on the meters, their dropped parts
            let rows = on ? QCHeaderCard.rows(model.level, shown: line.detail) : []
            if !rows.isEmpty {
                QCHeaderCard(rows: rows)
                    .padding(.leading, QCSpace.gap).offset(y: QCSpace.header - 2).allowsHitTesting(false)
            }
        }
    }
}

/// What the header line left out, under the header: for each window only the parts of its meter the line dropped (its
/// share, when it resets, its label when none is left). The bar and anything the line shows are not repeated; the
/// window's label ("5h", "wk") is the row's key.
struct QCHeaderCard: View {
    struct Row: Identifiable {
        let id: String
        let label: String
        var share: (text: String, color: Color)?
        var resets: String?
    }

    let rows: [Row]

    /// The rows for the dropped parts of the meters the line shows (`shown`); none when the line has them all.
    static func rows(_ level: QuickChatLevel?, shown: QCHeaderDetail) -> [Row] {
        guard let l = level else { return [] }
        let d = l.current()
        func row(_ id: String) -> Row? {
            let f = d.held(id)
            guard f != nil || d.number(id) != nil else { return nil }
            let share = d.share(id)
            var r = Row(id: id, label: id)
            if f == nil, !shown.pct { r.share = (QuickChatLevel.pct(share), QuickChatLevel.color(share)) }
            if shown.resets == .none, let when = d.resets(id) { r.resets = "resets \(TimeWords.when(when))" }
            // a label that is gone is a loss: the row says which window it is
            return r.share == nil && r.resets == nil && shown.labels ? nil : r
        }
        return [d.hasFiveHour ? row("5h") : nil, row("wk")].compactMap { $0 }
    }

    var body: some View {
        // a grid, so the labels and numbers of the rows line up
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
            ForEach(rows) { r in
                GridRow {
                    Text(r.label).foregroundColor(QCColor.muted)
                    if let share = r.share { Text(share.text).fontWeight(.semibold).foregroundColor(share.color) }
                    if let when = r.resets { Text(when).foregroundColor(QCColor.muted) }
                }
                .font(.system(size: 12).monospacedDigit()).lineLimit(1)
            }
        }
        .fixedSize()
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(QCColor.surface))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(QCColor.line))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
    }
}

/// Set while drawing a picture: the header as if the pointer were over it (the meters' card).
private struct QCHoverKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var qcHover: Bool {
        get { self[QCHoverKey.self] }
        set { self[QCHoverKey.self] = newValue }
    }
}

/// How much of the header's account line is drawn. Never an ellipsis: the line takes the first step that fits the width it
/// has (ViewThatFits: measured, no fixed thresholds), richest first, so the numbers show whenever there is room for them.
/// With room, the line shows everything: "5h ▬ 41% · resets 23:20   wk ▬ 58% · resets Thu 19:00" (the labels always
/// short: "5h", "wk"; VoiceOver has the words). As the window narrows it drops parts in this order:
///   1. the reset times go;
///   2. the percentages go (bars only; "full" stays);
///   3. the labels go, both.
/// While the pointer is on the meters, a card under them shows only what the line dropped (a window's share, reset or
/// label), nothing it already shows, and no card at all when it dropped nothing.
struct QCHeaderDetail: Equatable {
    enum Resets { case words, none }
    var resets: Resets = .none
    var pct: Bool
    /// The labels ("5h", "wk") are on the line.
    var labels = true

    static let steps: [QCHeaderDetail] = [
        .init(resets: .words, pct: true),
        .init(pct: true),
        .init(pct: false),
        .init(pct: false, labels: false),
    ]
}

/// What the line on screen shows (told by the step that is shown): the hover card adds the rest.
struct QCLineState: Equatable {
    var detail = QCHeaderDetail.steps[0]
}

/// The session and week meters.
struct QCHeaderInfo: View {
    let level: QuickChatLevel?
    /// The pointer is on the meters. Kept by the header (the candidates replace each other).
    @Binding var meterHover: Bool
    /// What the line on screen shows: told by the step that is shown.
    @Binding var state: QCLineState

    var body: some View {
        let steps = QCHeaderDetail.steps
        // each candidate is measured at its ideal width (its spacer at its least) and, once picked, spreads to the width
        // the header gives it, the meters on the left; the last (the bars alone) fits from well under the least width
        ViewThatFits(in: .horizontal) {
            ForEach(steps.indices, id: \.self) { i in
                QCHeaderLine(level: level, detail: steps[i], meterHover: $meterHover)
                    .onAppear { state = QCLineState(detail: steps[i]) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(QCHeaderLine.spoken(level: level))
    }
}

struct QCHeaderLine: View {
    let level: QuickChatLevel?
    let detail: QCHeaderDetail
    @Binding var meterHover: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let l = level {
                let d = l.current()
                HStack(spacing: 12) {
                    if d.hasFiveHour {
                        QCLevelGroup(label: "5h", p: d.number("5h"), full: d.held("5h"), resets: d.resets("5h"), detail: detail)
                    }
                    QCLevelGroup(label: "wk", p: d.number("wk"), full: d.held("wk"), resets: d.resets("wk"), detail: detail)
                }
                .fixedSize()
                // a drag that starts on the meters moves the panel; the card shows what the line dropped, so no tooltip
                .qcDraggable(hover: $meterHover)
                .qcMark("header-meters")
                .onDisappear { meterHover = false }
            }
            Spacer(minLength: 0)
        }
    }

    /// Whether there is any meter to show.
    static func hasMeters(_ l: QuickChatLevel) -> Bool {
        let d = l.current()
        return d.heldBack != nil || d.number("5h") != nil || d.number("wk") != nil
    }

    /// The same numbers as words, for VoiceOver: both windows with their share and reset.
    static func tooltip(_ level: QuickChatLevel?) -> String {
        guard let l = level else { return "" }
        let d = l.current()
        func line(_ name: String, _ id: String) -> String? {
            let f = d.held(id), p = d.number(id)
            guard f != nil || p != nil else { return nil }
            let when = d.resets(id).map { ", resets \(TimeWords.when($0))" } ?? ""
            return f != nil ? "\(name): full\(when)" : "\(name): \(QuickChatLevel.pct(p)) used\(when)"
        }
        return [line("Session (5-hour window)", "5h"), line("Week", "wk")].compactMap { $0 }.joined(separator: "\n")
    }

    /// The header's words for VoiceOver: the meters' (no profile, no address: those are the profile key's).
    static func spoken(level: QuickChatLevel?) -> String {
        tooltip(level).replacingOccurrences(of: "\n", with: ". ")
    }
}

/// One window's meter: its label, a thin bar in the level's colour, then the share and when it resets (as far as the
/// detail says). A full limit says "full" whatever the detail. Nothing at all while the window isn't known.
struct QCLevelGroup: View {
    /// "5h" or "wk".
    let label: String
    let p: Double?
    /// What holds the account back, when it is this window.
    let full: HeldBack?
    let resets: Date?
    let detail: QCHeaderDetail

    var body: some View {
        if full != nil || p != nil {
            HStack(spacing: 5) { parts }
        }
    }

    @ViewBuilder private var parts: some View {
        let share = full != nil ? 100 : p
        let color = QuickChatLevel.color(share)
        let when = (full?.resets ?? resets)
        let size: CGFloat = 11.5
        let bar: CGFloat = 24
        if detail.labels {
            Text(label).font(.system(size: size)).foregroundColor(QCColor.muted).lineLimit(1)
        }
        ZStack(alignment: .leading) {
            Capsule().fill(QCColor.text.opacity(0.13))
            Capsule().fill(color).frame(width: bar * CGFloat(min(100, share ?? 0)) / 100)
        }
        .frame(width: bar, height: 4)
        if full != nil || detail.pct {
            Text(full != nil ? "full" : QuickChatLevel.pct(share))
                .font(.system(size: size, weight: .semibold).monospacedDigit()).foregroundColor(color).lineLimit(1)
        }
        if let when, detail.resets != .none {
            Text("· resets \(TimeWords.when(when))")
                .font(.system(size: size)).foregroundColor(QCColor.muted).lineLimit(1)
        }
    }
}

// MARK: - One question and its answer

/// A question in its bubble, then the answer. Under the last answer its actions (Copy, Ask again) and who answered;
/// under earlier ones the same row only while the pointer is on that turn (its room is kept, so nothing moves).
struct QCTurnView: View {
    let turn: QuickChatTurn
    let first: Bool
    let last: Bool
    @ObservedObject var model: QuickChatModel
    /// The chat's scroll (nil in a picture): the message tells it where it is, for ▲ ▼.
    var scroll: QCChatScroll? = nil
    /// The message was just scrolled to: its bubble flashes.
    var flashing = false
    /// The answer was just scrolled to or copied: it is lit the same way (a lighter ground behind the text, a few points
    /// wider than the column, so the text never moves).
    var answerFlashing = false
    /// This answer's first line is above the visible area: its footer has "Go to the start".
    var above = false
    /// Find in chat: where this turn's message and answer have matches (none when the bar is closed).
    var marks = QCFindMarks()
    @State private var hover = false
    @Environment(\.qcFooterBelow) private var footerBelow
    /// Which answer is read aloud (its footer stays and its speaker button is a stop glyph).
    @ObservedObject private var speech = QCSpeech.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // the chat began on the API key: said once, before its first message
            if let n = turn.keyNote, n.above { QCKeyNote(text: n.text).padding(.bottom, 10) }
            HStack {
                Spacer(minLength: 56)        // a bubble is at most about 82% of the chat's width
                VStack(alignment: .trailing, spacing: 6) {
                    if !turn.images.isEmpty || !turn.files.isEmpty { QCSentAttachments(images: turn.images, files: turn.files) }
                    if !turn.question.isEmpty {       // pictures or files alone have no bubble
                        // (a picture's chip stands in the words where it was written: QCSentText)
                        QCSentText.text(turn.question, images: turn.images,
                                        highlighted: marks.ranges(-1, 0).isEmpty ? nil : marks.highlighted(AttributedString(turn.question), -1, 0))
                            .font(.system(size: 14))
                            .lineSpacing(3)
                            .foregroundColor(QCColor.text)
                            .qcSelectable(QCSentText.selectable(turn.question))
                            .fixedSize(horizontal: false, vertical: true)
                            .qcFindAnchor(marks.reveal(-1, 0), length: (turn.question as NSString).length)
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
            if turn.thinkingTitle != nil { QCThought(turn: turn).padding(.top, 12) }
            if !turn.answer.isEmpty {
                QCAnswer(text: turn.answer, marks: marks).equatable().background(anchor(.answer))
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(answerFlashing ? QCColor.lit : .clear).padding(-6))
                    .padding(.top, turn.thinkingTitle != nil ? 4 : 10)            }
            if turn.phase == .waiting || turn.phase == .streaming {
                // while a web tool runs, the dot has a muted line beside it: "Reading example.com…"
                HStack(spacing: 8) {
                    QCPulse()
                    if let line = turn.activity {
                        Text(line).font(.system(size: 12.5)).foregroundColor(QCColor.muted).lineLimit(1).truncationMode(.tail)
                    }
                }
                .padding(.top, 10)
            }
            if (turn.phase == .done || turn.phase == .stopped), !(footerBelow && last) {
                // ⌘⇧C on an earlier answer says "Copied" under it; the answer being read aloud keeps its footer (its stop button)
                let shown = last || hover || model.copied == turn.id || speech.reading == turn.id
                // hidden, it still takes the pointer: moving down from the answer onto Copy keeps the turn hovered
                footer.background(anchor(.footer)).padding(.top, 4).opacity(shown ? 1 : 0)
            }
            if let p = model.shownProblem(turn) {      // a full limit only while it is still full, on the latest turn
                QCProblemView(problem: p, model: model, answered: !turn.answer.isEmpty, last: last)
                    .padding(.top, 12).padding(.bottom, 8)
            } else if model.retryAfterLimit(turn) {
                // refused on a limit that has room again: ask it again
                QCButton(title: "Retry") { model.again() }.padding(.top, 10).padding(.bottom, 8)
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
            // the tick and "Copied" come from the model, so ⌘⇧C and a click say the same thing
            let copied = model.copied == turn.id
            ForEach(Self.footerActions(above: above, last: last, speak: !turn.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty), id: \.self) { a in
                switch a {
                case .start:
                    QCIconButton(symbol: "arrow.up.to.line", help: QCNavHelp.start, small: true,
                                 label: "Go to the start of this answer") { scroll?.goToStart(ofAnswer: turn.id) }
                case .copy:
                    QCIconButton(symbol: copied ? "checkmark" : "doc.on.doc", help: "Copy ⇧⌘C", small: true) { model.copyAnswer(of: turn) }
                case .again:
                    QCIconButton(symbol: "arrow.clockwise", help: "Ask again", small: true) { model.again() }
                case .speak:
                    // the Mac's voice, on the device: the stop glyph while this answer is being read
                    let reading = speech.reading == turn.id
                    QCIconButton(symbol: reading ? "stop.fill" : "speaker.wave.2", help: reading ? "Stop reading" : "Read aloud", small: true,
                                 label: reading ? "Stop reading" : "Read this answer aloud") { speech.toggle(turn.id, answer: turn.answer) }
                }
            }
            Text(copied ? "Copied" : words).font(.system(size: 12)).foregroundColor(QCColor.muted).lineLimit(1).padding(.leading, 4)
        }
        .frame(height: QCSpace.small)
        .padding(.leading, -5)
    }

    private var words: String {
        let who = turn.model.isEmpty ? "Claude" : turn.model
        if turn.phase == .stopped { return "\(who) · stopped" }
        var parts = [who]
        if let th = turn.thinkingTitle { parts.append(th.lowercased()) }
        if let sec = turn.seconds { parts.append(QCFormat.seconds(sec)) }
        if turn.onKey { parts.append(APIKeyWords.footer) }
        return parts.joined(separator: " · ")
    }
}

/// "Thinking…" while it thinks, then "Thought for 5 s"; a click shows what it thought (as Claude Code reports it).
struct QCThought: View {
    let turn: QuickChatTurn
    @State private var open = false

    var body: some View {
        let thinking = turn.busy && turn.answer.isEmpty
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: {
                HStack(spacing: 5) {
                    Text(thinking ? "Thinking…" : turn.thinkingSeconds.map { "Thought for " + QCFormat.seconds($0) } ?? "Thought")
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(open ? 90 : 0))
                }
                .font(.system(size: 12.5)).foregroundColor(QCColor.muted).frame(height: 20)
                .qcControl()
            }
            .buttonStyle(.plain)
            .disabled(turn.thinking.isEmpty)
            if open, !turn.thinking.isEmpty {
                Text(turn.thinking).font(.system(size: 12.5)).foregroundColor(QCColor.muted).lineSpacing(3)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 12)
                    .overlay(Rectangle().fill(QCColor.line).frame(width: 2), alignment: .leading)
            }
        }
    }
}

enum QCFormat {
    /// 2.4 s, 12 s, 1 min 5 s.
    static func seconds(_ s: Double) -> String {
        if s < 10 { return String(format: "%.1f s", s) }
        if s < 60 { return "\(Int(s.rounded())) s" }
        let m = Int(s) / 60, r = Int(s) % 60
        return r == 0 ? "\(m) min" : "\(m) min \(r) s"
    }
}

/// An answer's Markdown, block by block (QuickChatMarkdown.swift). Equatable on its text, so an answer that's done isn't
/// parsed and drawn again while a later one streams.
struct QCAnswer: View, Equatable {
    let text: String
    /// Find in chat: the matches in this answer, painted into its texts (equal marks: nothing is drawn again).
    var marks = QCFindMarks()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(QuickChatMarkdown.blocks(text).enumerated()), id: \.offset) { i, b in block(b, i) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func block(_ b: QuickChatBlock, _ i: Int) -> some View {
        switch b {
        case .paragraph(let s):
            prose(s, i)
        case .heading(let level, let s):
            let a = marks.highlighted(Self.inline(s), i, 0)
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
            QCCodeBlock(language: lang, code: code, meta: meta, closed: closed, block: i, marks: marks)
        case .rule:
            Rectangle().fill(QCColor.line).frame(height: 1)
        case .table(let header, let align, let rows):
            QCTableView(header: header, align: align, rows: rows, block: i, marks: marks)
        }
    }

    /// The system font at 14 on 21 pt lines: one family across the window. `block` and `sub` name the text for Find.
    private func prose(_ s: String, _ block: Int, _ sub: Int = 0) -> some View {
        let a = marks.highlighted(Self.inline(s), block, sub)
        return Text(a)
            .font(.system(size: 14))
            .foregroundColor(QCColor.text)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .qcFindAnchor(marks.reveal(block, sub), length: marks.length(a, block, sub))
    }

    /// Inline Markdown, with `code` in the mono font and a warm colour.
    static func inline(_ s: String) -> AttributedString {
        var a = QuickChatMarkdown.inline(s)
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
    /// The side the user clicked (Code | Page): it wins for this block.
    @State private var picked: Bool?
    /// The page couldn't be made safe (the rule list didn't compile): the code, and a line saying so.
    @State private var unsafe = false
    @Environment(\.qcRendering) private var rendering

    /// A complete html block: it has the Code | Page switch and ⤢.
    private var html: Bool { QCHTMLPreview.isHTML(language) && closed }
    /// The page is the side wanted (the model's choice by its fence until the user clicks).
    private var pageSide: Bool { picked ?? !QCHTMLPreview.codeFirst(meta) }
    /// The page is the side on show (and marked in the switch): not when it couldn't be made safe.
    private var pageShown: Bool { html && pageSide && !unsafe }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // a 28 pt top row: the language (and an html block's Code | Page), then ⤢ and Copy as icons; it stays above
            // the page, which is drawn only inside the block below it
            HStack(spacing: 0) {
                Text(language.isEmpty ? "code" : language).font(.system(size: 11.5)).foregroundColor(QCColor.muted)
                if html {
                    QCCodePageSwitch(page: Binding(get: { pageShown }, set: { picked = $0 }), copyText: code).padding(.leading, 8)
                }
                Spacer()
                if html { QCPreviewButton(html: code) }
                QCCopyIcon(text: code)         // the code, whichever side shows
            }
            .padding(.leading, 12).padding(.trailing, 2)
            .frame(height: QCSpace.row)
            Rectangle().fill(QCColor.line).frame(height: 1)
            if pageShown {
                QCInlinePageBlock(html: code, failed: $unsafe)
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

// MARK: - Why an answer didn't come

struct QCProblemView: View {
    let problem: QuickChatProblem
    @ObservedObject var model: QuickChatModel
    var answered: Bool
    var last = true

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(QCColor.crimson).frame(width: 8, height: 8).padding(.top, 5)
            VStack(alignment: .leading, spacing: 7) {
                QCSentence(words: words, size: 13, color: QCColor.soft)
                    .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                if let d = detail {
                    Text(d).font(.system(size: 11.5, design: .monospaced)).foregroundColor(QCColor.muted)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) { keys }
                // what Verify (or Reopen) found
                if problem == .noScreenAccess, let line = model.screenAccessLine {
                    Text(line.words)
                        .font(.system(size: 12)).foregroundColor(QCColor.muted).fixedSize(horizontal: false, vertical: true)
                    // a chat under way closes with the old copy: the key says so
                    if line != .reopenFailed {
                        QCButton(title: model.reopening ? "Reopening…" : model.reopenLosesChat ? "Reopen cl_quick (this chat closes)" : "Reopen cl_quick", ghost: true) { model.reopenApp() }
                            .disabled(model.reopening).opacity(model.reopening ? 0.55 : 1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(QCColor.crimson.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(QCColor.crimson.opacity(0.38)))
    }

    private var title: String {
        switch problem {
        case .notInstalled: return ClaudeInstall.missing + "."
        case .notSignedIn(let name, _): return "\(name)'s Claude Code isn't signed in."
        case .stopped: return "Claude Code stopped before the answer was done."
        case .refused(let text): return text
        case .noProfile: return "There's no profile to chat on yet."
        case .noScreenAccess: return "Screenshots need Screen Recording permission."
        case .keyFailed(let text): return text
        case .limitFull:
            // the window that is full, as the header shows it (never "week" by default)
            return HeldBack.sentence(model.level?.current().heldBack, who: model.target?.name ?? "This profile")
        }
    }

    /// The notice's words: the title, semibold, then what more there is to say (an address in it apart, to blur).
    private var words: QCWords {
        let lead = QCWords(title).strong
        let rest = more
        return rest.isEmpty ? lead : lead + .text(" ") + rest
    }

    private var more: QCWords {
        switch problem {
        case .notInstalled: return QCWords("The quick chat answers through it.")
        case .notSignedIn: return QCWords("Its sign-in opens in Terminal. Then try again.")
        case .stopped: return QCWords(answered ? "What arrived is kept above." : "")
        case .refused: return QCWords()
        case .noProfile: return QCWords("Pick a Claude Code folder in Settings.")
        case .keyFailed: return QCWords()
        case .noScreenAccess:
            return QCWords("In Privacy & Security ▸ Screen & System Audio Recording, turn on cl_quick. If it isn't in the list, click + below the list and choose cl_quick in Applications. If it's on already, remove it with − and add it again with +. Then click Verify.")
        case .limitFull:
            func room(_ who: String, _ used: Double?) -> String {
                used.map { "\(who) has room (\(Int($0.rounded()))% at its last answer)." } ?? "\(who) has no numbers yet."
            }
            var parts: [QCWords] = []
            if let o = model.offer { parts.append(QCWords(room(o.name, o.used))) }
            // a standby account shows no usage: it is offered, never described by numbers from its last time in use
            if let s = model.switchOffer { parts.append(.address(s.email) + .text(" is on standby.")) }
            return parts.dropFirst().reduce(parts.first ?? QCWords()) { $0 + .text(" ") + $1 }
        }
    }

    private var detail: String? {
        if case .stopped(let d) = problem { return d }
        return nil
    }

    @ViewBuilder private var keys: some View {
        switch problem {
        case .notInstalled:
            QCButton(title: "Install…") { NSWorkspace.shared.open(ClaudeInstall.docs) }
            QCButton(title: "Try again", ghost: true) { retry() }
        case .notSignedIn(_, let id):
            QCButton(title: "Sign in…") { model.signIn(id) }
            QCButton(title: "Try again", ghost: true) { retry() }
        case .stopped, .refused:
            if last { QCButton(title: "Retry") { retry() } }
        case .noProfile:
            QCButton(title: "Open Settings") { model.openSettings(nil) }
        case .noScreenAccess:
            // the panel goes first, so the floating bar never covers the switch in System Settings
            // (the note stays: the panel comes back with it, and Verify is right there)
            QCButton(title: "Open System Settings") { model.openScreenSettings() }
            QCButton(title: model.verifyingScreenAccess ? "Checking…" : "Verify", ghost: true) { model.verifyScreenAccess() }
                .disabled(model.verifyingScreenAccess).opacity(model.verifyingScreenAccess ? 0.55 : 1)
        case .keyFailed:
            if let id = model.target?.profileID { QCButton(title: "Open Settings") { model.openSettings(id) } }
            if last { QCButton(title: "Try again", ghost: true) { retry() } }
        case .limitFull:
            if let o = model.offer { QCButton(title: "Ask on \(o.name)") { model.askOnOffer() } }
            if let s = model.switchOffer, model.switchNotice == nil {
                // the address blurred at rest, sharp after a click on it (a click beside it switches)
                QCButton(title: "Switch to ", address: s.email, after: "…", ghost: model.offer != nil) { model.switchTo(s) }
            }
            // the profile has an API key: this one chat can go on with it (one more small link, only because a key is set)
            if model.canUseKey { QCButton(title: APIKeyWords.useLink, ghost: model.offer != nil || (model.switchOffer != nil && model.switchNotice == nil)) { model.useKeyForRefusedTurn() } }
        }
    }

    private func retry() { if !model.turns.isEmpty { model.again() } else { model.barProblem = nil; model.send() } }
}

/// The × at a note's top right: a small, soft key that only hides the note.
struct QCNoteClose: View {
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                .frame(width: 20, height: 20)
                .foregroundColor(hover ? QCColor.text : QCColor.muted)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? QCColor.hover : .clear))
                .contentShape(Rectangle())
                .qcControl()
        }
        .buttonStyle(.plain).help(help).onHover { hover = $0 }
        .padding(.top, -3).padding(.trailing, -5)          // the corner's own air: the note's padding is 10 and 12
        .accessibilityLabel("Hide this note")
    }
}

/// A switch of the profile to another account: while Claude Code's sign-in is open, and when it ended without the account
/// wanted (the browser signed in as someone else, no sign-in in 10 minutes, declined, not confirmed, failed: each says
/// what happened, SwitchWords.ended; they can be dismissed). Drawn in place of the full limit's notice.
struct QCSwitchView: View {
    @ObservedObject var model: QuickChatModel

    var body: some View {
        // a waiting note hidden by its × draws nothing (the sign-in goes on; the picker's lamp and menu say so)
        if let n = model.switchNotice, !model.waitingHidden {
            let waiting: Bool = { if case .waiting = n { return true } else { return false } }()
            // amber while it waits, and for an add that came back on the account in use (nothing went wrong); red otherwise
            let caution: Bool = { if case .ended(let e) = n { return e.isCaution } else { return false } }()
            let tint = waiting || caution ? QCColor.accent : QCColor.crimson
            HStack(alignment: .top, spacing: 10) {
                if waiting { QCPulse().padding(.top, 3) } else { Circle().fill(tint).frame(width: 8, height: 8).padding(.top, 5) }
                VStack(alignment: .leading, spacing: 7) {
                    QCSentence(words: title(n).strong + more(n), size: 13, color: QCColor.soft)
                        .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    // while it waits: what to do in the browser, in order (the address blurred)
                    if case .waiting(let wanted) = n {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(SwitchWords.steps(wanted: wanted).enumerated()), id: \.offset) { i, step in
                                HStack(alignment: .top, spacing: 6) {
                                    Text("\(i + 1).").foregroundColor(QCColor.muted).frame(width: 14, alignment: .trailing)
                                    QCSentence(words: step, size: 13, color: QCColor.soft).fixedSize(horizontal: false, vertical: true)
                                }
                                .font(.system(size: 13))
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        switch n {
                        case .waiting: QCButton(title: "Stop waiting", ghost: true) { model.dropSwitch() }
                        case .ended(let e):
                            // the same switch again; after a wrong account, keep the account it is on now
                            let retry = SwitchWords.retry(e)
                            QCButton(title: retry.title, address: retry.address) { model.signInAgain() }
                            if let keep = SwitchWords.keep(e) { QCButton(title: keep.title, address: keep.address, ghost: true) { model.dropSwitch() } }
                            else { QCButton(title: "Dismiss", ghost: true) { model.dropSwitch() } }
                        }
                    }
                }
                Spacer(minLength: 0)
                // × at the top right: hides the note only, the sign-in keeps waiting
                if waiting { QCNoteClose(help: "Hide this note (the sign-in keeps waiting)") { model.hideSwitchNote() } }
            }
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tint.opacity(0.38)))
        }
    }

    private func title(_ n: QuickChatSwitchNotice) -> QCWords {
        switch n {
        case .waiting: return QCWords("Waiting for the sign-in…")
        case .ended(let e): return SwitchWords.ended(e).lead
        }
    }

    private func more(_ n: QuickChatSwitchNotice) -> QCWords {
        switch n {
        case .waiting: return QCWords()
        case .ended(let e): return SwitchWords.ended(e).rest
        }
    }
}

/// One line at the top of a chat: where it is now ("Main is on <address> now.", the address blurred until it is
/// clicked).
struct QCNote: View {
    let words: QCWords
    init(text: String) { words = QCWords(text) }
    init(words: QCWords) { self.words = words }
    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(Color(nsColor: LevelInk.green)).frame(width: 7, height: 7)
            QCSentence(words: words, size: 12.5, color: QCColor.muted, lineLimit: 2).font(.system(size: 12.5))
            Spacer(minLength: 0)
        }
    }
}

/// The plain line under a chat that ended ("This chat ended after 15 minutes idle. Nothing was saved."): the turns above
/// stay to read, and the next message starts a new chat.
struct QCEndNote: View {
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Circle().fill(QCColor.muted).frame(width: 7, height: 7).padding(.top, 5)
            Text(text).font(.system(size: 12.5)).foregroundColor(QCColor.muted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - The keys

/// The row under the field: the profile picker, the model and thinking controls, in the bar the profile's week, then the
/// send (or stop) key.
struct QCControls: View {
    @ObservedObject var model: QuickChatModel
    var inBar: Bool

    /// The row on one line, whatever the width (ViewThatFits, richest first). The profile's name stays from the bar's
    /// first width (440) up: short of room there, the usage indicator gives up its share first ("5h ▬"). Narrower, the
    /// profile key keeps just its dot, then the model and thinking labels shorten to a letter ("O", "H"), then the usage
    /// indicator keeps its bars alone. The model and thinking bars and the usage indicator are always there (the last
    /// row fits from well under the panel's least width), and every part is as wide for every value it can show, so
    /// which row is drawn depends on the width alone: picking a model or a level, or the limits changing, never moves
    /// anything. (The window has no usage indicator: its header has the limits.)
    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(usage: .all, profileWords: true, letters: false)
            row(usage: .label, profileWords: true, letters: false)
            row(usage: .all, profileWords: false, letters: false)
            row(usage: .all, profileWords: false, letters: true)
            row(usage: .bars, profileWords: false, letters: true)
        }
    }

    private func row(usage: QCUsageView.Says, profileWords: Bool, letters: Bool) -> some View {
        HStack(spacing: 2) {
            if let t = model.target {
                // the dot takes the colour of the limit closest to full, as the usage indicator and the header do
                QCChip(title: profileWords ? t.name : "", dot: QuickChatLevel.color(model.blocked ? 100 : model.level?.current().binding?.p),
                       waiting: model.waitingHidden, help: "Profile: \(t.name). For this chat; a new chat starts on the default.") { pickProfile() }
                    .qcMark("profile")
            }
            // the model and thinking bars, always shown, in one outline, and at its end the keys button (tight: each
            // control's label has its own small padding)
            HStack(spacing: 3) {
                modelSteps(letters)
                Rectangle().fill(QCColor.line).frame(width: 1, height: 18)
                thinkingSteps(letters)
                QCKeysButton().padding(.leading, -2)
            }
            .padding(.leading, 2).padding(.trailing, 1)
            .background(RoundedRectangle(cornerRadius: QCSpace.keyCorner + 2, style: .continuous).fill(QCColor.hex(0x2B2B29)))
            .overlay(RoundedRectangle(cornerRadius: QCSpace.keyCorner + 2, style: .continuous).strokeBorder(QCColor.line))
            .padding(.leading, 2)
            Spacer(minLength: 0)
            // the usage indicator, the camera, the mic and Send sit 2 pt apart (the row's spacing): their 28 pt keys have air
            // of their own around the glyph, and the camera key's width is what the profile's name has to keep room for at 440
            if inBar {
                if let l = model.level, l.current().binding != nil {
                    QCUsageView(level: l, says: usage)
                } else {
                    Color.clear.frame(width: QCUsageView.width(usage), height: 4)
                }
            }
            QCIconButton(symbol: "camera", help: "Screenshot", enabled: model.canShoot) { model.takeScreenshot() }
                .qcPointingHand()
            QCMicButton(state: model.dictation.micState, engine: model.micEngine, language: model.micLanguage, holdToTalk: model.holdToTalk) { model.dictate(model.dictation == .off) }
                .qcMark("mic")
            // images or files alone are a message; so are ones still being read (they go with it)
            let empty = model.field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.images.isEmpty && model.files.isEmpty
                && model.preparing == 0
            // Send is always there to press (a message is queued while an answer runs or a limit holds the account); while an
            // answer runs and nothing is typed, Stop is alone, and once something is typed Send sits beside it, Stop
            // staying where it was
            if !model.busy || !empty {
                // (while ⌘D is held to talk the key says Release to send: quick_ui's QCSendKey)
                Button(action: model.send) { QCSendKey(empty: empty, releasing: model.holding) }
                .buttonStyle(.plain).disabled(empty).help("Send (Return)")
                .qcMark("send")
            }
            if model.busy {
                Button(action: model.stop) {
                    Image(systemName: "stop.fill").font(.system(size: 10, weight: .bold))
                        .frame(width: QCSpace.row, height: QCSpace.row).foregroundColor(QCColor.bubble)
                        .background(Circle().fill(QCColor.text))
                        .qcControl()
                }
                .buttonStyle(.plain).help("Stop")
            }
        }
        // the first control's text sits on the box's padding, its hover fill reaching past it
        .padding(.leading, -QCSpace.keyPadding)
    }

    /// The profiles with their weeks and in-use addresses, each with its standby accounts and Add an account… under it
    /// (as in the menu bar's menu: the same switch, the same question), then Settings for the chat's profile (Settings
    /// opens on it and the chat steps aside: hidden, not closed, the shortcut brings it back as it was) and Add a profile…
    /// (so a single profile still has something to offer).
    private func pickProfile() {
        QCMenu.pop(QCMenu.profiles(model.pickable(), on: model.target?.profileID,
                                   address: { ProfileStore.shared.inUse($0)?.email }, settings: Self.settingsItem(model),
                                   standby: { ProfileStore.shared.standby($0) },
                                   switching: { AccountSwitcher.shared.waiting[$0.id] != nil },
                                   switchTo: { [weak model] p, a in model?.switchProfile(p, a) },
                                   addAccount: { [weak model] p in model?.openAddAccount(p.id); model?.hide() },
                                   showWaiting: model.waitingHidden ? { [weak model] in model?.showSwitchNote() } : nil,
                                   pick: { model.pickProfile($0) }, add: {
            model.openSettings(SettingsWindow.addPage); model.hide()
        }))
    }

    /// The menu's "Settings for Main…": Settings on the chat's profile, and the chat hidden. None without a profile.
    static func settingsItem(_ model: QuickChatModel) -> (name: String, open: () -> Void)? {
        model.target.map { t in (name: t.name, open: { [weak model] in model?.openSettings(t.profileID); model?.hide() }) }
    }

    /// The model: a bar per family the account has, Haiku → Sonnet → Opus → Fable; a click on one picks it. The label is
    /// the family ("Opus"), or its letter ("O") in a narrow row; VoiceOver has the version ("Opus 5.5").
    private func modelSteps(_ letters: Bool) -> some View {
        let now = model.resolvedModel.family
        let choices = model.modelChoices
        let thinkingCostly = QuickChatModels.costly(effort: model.effectiveThinking.effort)
        return QCStepControl(
            what: "Model", key: "m", keys: QCStepKeys.model,
            steps: choices.map { .init(title: $0.title, label: letters ? String($0.choice.title.prefix(1)) : $0.choice.title,
                                       costly: QuickChatModels.costly($0.choice)) },
            index: choices.firstIndex { $0.choice == now }, offSlot: false,
            tint: QuickChatModels.tint(own: QuickChatModels.costly(now), other: thinkingCostly),
            pick: { [weak model] j in
                guard let model, model.modelChoices.indices.contains(j) else { return }
                model.choose(model.modelChoices[j].choice)
            },
            step: { [weak model] in model?.stepModel($0) ?? false },
            cycle: { [weak model] in model?.cycleModel($0) ?? false })
    }

    /// Thinking: Off (a dash), then a bar per level Low … Max. The levels the model doesn't take stay in their place,
    /// faint and inert, so changing the model never changes the control's width. Short labels ("Med"), or a letter in a
    /// narrow row ("H"; Max is "M+", beside Medium's "M"); VoiceOver has the full name.
    private func thinkingSteps(_ letters: Bool) -> some View {
        let all = QuickChatThinking.allCases
        let takes = model.thinkingSteps
        let now = model.effectiveThinking
        func label(_ t: QuickChatThinking) -> String {
            guard letters else { return t == .medium ? "Med" : t.title }
            switch t { case .off: return "–"; case .xhigh: return "X"; case .max: return "M+"; default: return String(t.title.prefix(1)) }
        }
        return QCStepControl(
            what: "Thinking", key: "t", keys: QCStepKeys.thinking,
            steps: all.map { t in
                .init(title: t == .off ? "Thinking off" : t.title, label: label(t),
                      costly: QuickChatModels.costly(effort: t.effort), takes: takes.contains(t))
            },
            index: all.firstIndex(of: now), offSlot: true,
            tint: QuickChatModels.tint(own: QuickChatModels.costly(effort: now.effort), other: QuickChatModels.costly(model.resolvedModel.family)),
            pick: { [weak model] j in
                guard let model, all.indices.contains(j), model.thinkingSteps.contains(all[j]) else { return }
                model.choose(all[j])
            },
            step: { [weak model] in model?.stepThinking($0) ?? false },
            cycle: { [weak model] in model?.cycleThinking($0) ?? false })
    }
}

/// A step control (the model, thinking): a short label and a bar per step, rising. The bars up to and including the one
/// in use are filled bright (the text colour, or ember when the step in use costs more); the bars above it are a faint
/// fill, never tinted, so only what is in use looks lit (nothing else marks the step in use). Each bar is a target of its
/// own (5 pt drawn in an 8 × 28 pt column; the columns touch, a control: a press there never moves the window): a click
/// picks that step. Thinking's Off is a dash before the bars. The pointer on a bar lights it and the label shows its
/// short name; nothing pops up (the keys are under the row's keys button, VoiceOver has the full names); the scroll
/// wheel and the fn arrows step it. A click on the label's right half picks the next value it takes, on its left half
/// the one before, going round past either end; the pointer on a half lights it. The control is as wide for every
/// step: its label is sized for the longest short name, so nothing in it or the row moves when the value changes. While the step in use costs more
/// (Fable, Extra, Max) the control is warm (warmer when both controls are).
struct QCStepControl: View {
    struct Step {
        /// The full name (VoiceOver) and the label's words.
        let title: String
        let label: String
        let costly: Bool
        /// The model takes this step (thinking levels it doesn't are shown faint and do nothing).
        var takes = true
    }

    let what: String
    /// "m" or "t": its name in QCStepTargets and in a picture's hover (`--render-quick-chat hover-m2`).
    let key: String
    /// The keys that step it, for VoiceOver.
    let keys: String
    let steps: [Step]
    /// The step in use (nil: none of them).
    let index: Int?
    /// The first step is Off, drawn as a dash rather than a bar.
    let offSlot: Bool
    /// 0 plain, 1 warm, 2 warmer.
    let tint: Int
    let pick: (Int) -> Void
    /// A step up (1) or down (-1), for the scroll wheel.
    let step: (Int) -> Bool
    /// The next (1) or previous (-1) value it takes, going round, for a click on the label's right or left half.
    let cycle: (Int) -> Bool
    @State private var hover: Int?
    /// The pointer on the label's left (-1) or right (1) half.
    @State private var half: Int?
    /// This drawn control, in QCStepTargets.
    @State private var token = UUID()
    @Environment(\.qcStepHover) private var pictureHover
    @Environment(\.qcRendering) private var rendering

    /// A bar's target (the columns touch, so the targets tile) and the bar drawn in it.
    static let column: CGFloat = 8
    static let bar: CGFloat = 5
    static let labelFont = NSFont.systemFont(ofSize: 13, weight: .medium)

    private var hovered: Int? {
        if let p = pictureHover, p.hasPrefix(key) { return Int(p.dropFirst()) }
        return hover
    }
    /// The label's half under the pointer (a picture's "mprev", "tnext").
    private var hoveredHalf: Int? {
        if let p = pictureHover, p.hasPrefix(key) { let r = p.dropFirst(key.count); return r == "prev" ? -1 : r == "next" ? 1 : nil }
        return half
    }
    /// Where a click on a half goes: the value it takes `side` steps round from the one in use (as `cycle` does).
    private func cycled(_ side: Int) -> Int? {
        QuickChatModels.cycle(steps.indices.filter { steps[$0].takes }, from: index, by: side)
    }
    /// A half of the label: a click steps round (left back, right forward); the pointer lights the half. Its frame goes
    /// to QCStepTargets (Checks/bars.sh presses it).
    private func halfTarget(_ side: Int) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture { _ = cycle(side) }
            .onHover { inside in
                // only a half a click changes something on lights up (a model with one level: neither)
                if inside, cycled(side).map({ $0 != index }) == true { half = side } else if half == side { half = nil }
            }
            .modifier(QCHandIf(on: cycled(side).map { $0 != index } ?? false))
            .background(rendering ? nil : GeometryReader { g in
                Color.clear
                    .onAppear { QCStepTargets.shared.half(key, side, g.frame(in: .global), token: token, appear: true) { _ = cycle(side) } }
                    .onChange(of: g.frame(in: .global)) { f in QCStepTargets.shared.half(key, side, f, token: token) { _ = cycle(side) } }
            })
    }
    /// As wide as the longest label it can show.
    private var labelWidth: CGFloat {
        ceil(steps.map { ($0.label as NSString).size(withAttributes: [.font: Self.labelFont]).width }.max() ?? 0) + 1
    }

    var body: some View {
        let inUse = index.flatMap { steps.indices.contains($0) ? steps[$0] : nil }
        // what is in use: bright, or ember when it costs more; only the bars up to it take this colour
        let lit = inUse?.costly == true ? QCColor.ember : QCColor.text
        let fg = tint == 2 ? QCColor.hex(0xFFDCCB) : tint == 1 ? QCColor.hex(0xF1C3AE) : QCColor.soft
        HStack(spacing: 0) {
            let h = hovered.flatMap { steps.indices.contains($0) ? steps[$0] : nil }
            Text((h ?? inUse)?.label ?? "")
                .font(.system(size: 13, weight: .medium)).lineLimit(1)
                .foregroundColor(h == nil ? fg : !h!.takes ? QCColor.muted : QCColor.text)
                .frame(width: labelWidth, alignment: .leading)
                .padding(.leading, 6).padding(.trailing, 2)
                .frame(height: QCSpace.row)
                // the pointer on a half lights that half; the label itself never changes for it
                .background(HStack(spacing: 0) {
                    ForEach([-1, 1], id: \.self) { side in
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(hoveredHalf == side ? QCColor.hover : .clear)
                            .padding(.vertical, 2)
                    }
                })
                .overlay(HStack(spacing: 0) { halfTarget(-1); halfTarget(1) })
            ForEach(steps.indices, id: \.self) { j in column(j, lit: lit) }
        }
        .frame(height: QCSpace.row)
        .background(RoundedRectangle(cornerRadius: QCSpace.keyCorner, style: .continuous).fill(fill))
        .overlay(RoundedRectangle(cornerRadius: QCSpace.keyCorner, style: .continuous).strokeBorder(tint == 2 ? QCColor.ember.opacity(0.4) : .clear))
        .qcControl()      // the label too: a press anywhere on the control never moves the window
        .background(rendering ? nil : GeometryReader { g in
            Color.clear
                .onAppear { QCStepTargets.shared.control(key, g.frame(in: .global), bars: steps.count, token: token, appear: true, step: step) }
                .onChange(of: g.frame(in: .global)) { QCStepTargets.shared.control(key, $0, bars: steps.count, token: token, step: step) }
                .onChange(of: steps.count) { QCStepTargets.shared.control(key, g.frame(in: .global), bars: $0, token: token, step: step) }
                .onDisappear { QCStepTargets.shared.drop(key, token: token) }
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(what)
        .accessibilityValue(inUse.map { $0.title + ($0.costly ? ", uses limits faster" : "") } ?? "")
        .accessibilityHint("Steps with \(keys)")
        .accessibilityAdjustableAction { d in _ = step(d == .increment ? 1 : -1) }
    }

    /// One step's target: an 8 × 28 column with its bar (or Off's dash) standing on the line that centres the tallest bar (15 pt)
    /// in the column.
    @ViewBuilder private func column(_ j: Int, lit litColour: Color) -> some View {
        let s = steps[j]
        let isOff = offSlot && j == 0
        let bars = steps.count - (offSlot ? 1 : 0)
        let nth = j - (offSlot ? 1 : 0)
        let height: CGFloat = isOff ? 2 : bars <= 1 ? 15 : 6 + 9 * CGFloat(nth) / CGFloat(bars - 1)
        // filled: Off when it is in use; a bar when it is at or below the one in use (and the one in use isn't Off)
        let on = index.map { isOff ? $0 == 0 : (j <= $0 && !(offSlot && $0 == 0)) } ?? false
        let pointed = hovered == j && s.takes
        let color: Color = !s.takes ? QCColor.text.opacity(0.06)
            : on ? litColour
            : QCColor.text.opacity(pointed ? 0.45 : 0.16)
        ZStack(alignment: .bottom) {
            if pointed { RoundedRectangle(cornerRadius: 3, style: .continuous).fill(QCColor.hover).frame(width: Self.column, height: 24).padding(.bottom, 2) }
            RoundedRectangle(cornerRadius: 1).fill(color)
                .frame(width: isOff ? 6 : Self.bar, height: height)
                .padding(.bottom, (QCSpace.row - 15) / 2)
        }
        .frame(width: Self.column, height: QCSpace.row, alignment: .bottom)
        .qcControl()
        .onTapGesture { if s.takes { pick(j) } }
        .onHover { inside in
            if inside { hover = j } else if hover == j { hover = nil }
        }
        .modifier(QCHandIf(on: s.takes))      // a level the model doesn't take does nothing: no pointing hand
        .background(rendering ? nil : GeometryReader { g in
            Color.clear
                .onAppear { QCStepTargets.shared.bar(key, j, g.frame(in: .global), token: token, appear: true) { if s.takes { pick(j) } } }
                .onChange(of: g.frame(in: .global)) { f in QCStepTargets.shared.bar(key, j, f, token: token) { if s.takes { pick(j) } } }
        })
    }

    private var fill: Color {
        let warm = tint == 2 ? 0.27 : tint == 1 ? 0.13 : 0
        return warm > 0 ? QCColor.accent.opacity(warm) : .clear
    }
}

/// The content view of an interactive QCFloat: it sets the pointer over the float itself (see QCFloat). Over a QCCursorView
/// (what `qcPointingHand()` puts behind a control) the pointing hand, over anything else the arrow. One tracking area (cursor
/// updates, moves, enter and exit; active always, so it works with the panel under it as the key window), and the answer is
/// decided here from where the pointer is, never from competing areas.
final class QCFloatHost: NSHostingView<AnyView> {
    /// The pointer is on the float and the panel under it has its cursor rectangles off.
    private(set) var holdingPanel = false

    /// The cursor for a point of this view (its own coordinates, as the event gives them after `convert(_:from:)`).
    func cursor(at p: NSPoint) -> NSCursor { overHand(p, in: self) ? .pointingHand : .arrow }

    private func overHand(_ p: NSPoint, in v: NSView) -> Bool {
        for s in v.subviews where !s.isHidden {
            if s is QCCursorView, s.convert(s.bounds, to: self).contains(p) { return true }
            if overHand(p, in: s) { return true }
        }
        return false
    }

    /// The one area of ours (visible rect: it follows the view's size by itself), there from the moment the view is in a
    /// window. The hosting view has its own besides, which SwiftUI's hover depends on.
    static let trackingOptions: NSTrackingArea.Options = [.cursorUpdate, .mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect]
    private(set) var pointerArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = pointerArea, trackingAreas.contains(a) { return }
        let a = NSTrackingArea(rect: .zero, options: Self.trackingOptions, owner: self, userInfo: nil)
        pointerArea = a
        addTrackingArea(a)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { updateTrackingAreas() }
    }

    /// How a cursor is put on (the checks take it over, so none is set on the real pointer).
    var apply: (NSCursor) -> Void = { $0.set() }
    private func point(_ e: NSEvent) -> NSPoint { convert(e.locationInWindow, from: nil) }
    // super first (the hosting view's own handling feeds SwiftUI's hover), then the cursor, so ours is the last set
    override func cursorUpdate(with event: NSEvent) { super.cursorUpdate(with: event); apply(cursor(at: point(event))) }
    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); apply(cursor(at: point(event))) }
    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); holdPanel(); apply(cursor(at: point(event))) }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); releasePanel() }

    /// The panel's cursor rectangles (its text views' I-beam) are off while the pointer is on the float.
    func holdPanel() {
        guard !holdingPanel, let panel = window?.parent else { return }
        holdingPanel = true
        heldPanel = panel
        QCCursorRects.hold(panel, by: self)
    }

    /// Back on, rebuilt (so the panel's own pointer, the I-beam over its field, returns at the pointer's next move), unless
    /// someone else holds them off too (the picture viewer's lightbox): then when that one lets go (QCCursorRects).
    func releasePanel() {
        guard holdingPanel else { return }
        holdingPanel = false
        if let panel = heldPanel { QCCursorRects.release(panel, by: self) }
        heldPanel = nil
    }
    /// The panel held (the float may be taken off it before the pointer leaves).
    private weak var heldPanel: NSWindow?
}

/// A small window of its own just above a part of the row (the usage card, the keys list): it draws over the field (an
/// AppKit view that anything drawn in the row's own view would sit under) and takes no part in the row's layout or the
/// mouse. One window each, made the first time; a child of the panel, so it moves with it, and taken away when the
/// pointer leaves (the card), on a click elsewhere or Esc (the keys), or when the panel hides.
///
/// The pointer over an interactive one (the keys list) is the float's own to set: the window is never key, and the panel
/// under it is (its text views keep asking for the I-beam, also over the float). The float's content view tracks the pointer
/// (cursor updates and moves, active always) and sets the pointing hand over a tab (a QCCursorView, as everywhere in the
/// app) and the arrow over the rest, and the panel's cursor rectangles are off while the pointer is on the float, back
/// (rebuilt) when it leaves or the float goes.
final class QCFloat {
    static let shared = QCFloat()
    /// The keys list's own, so the usage card never replaces it.
    static let keys = QCFloat()
    /// Where it is on screen while shown (the checks).
    var shownFrame: NSRect? { window?.isVisible == true ? window?.frame : nil }
    enum Align { case center, trailing }
    private var window: NSPanel?
    private var host: QCFloatHost?

    /// Shows a view above a frame of the panel's hosting view (its top-left space), centred on it or right-aligned with
    /// it, kept inside the panel's width. False when there is nothing to show it above (no panel on screen, no frame).
    @discardableResult func show(_ view: AnyView, above frame: CGRect, align: Align = .center, interactive: Bool = false) -> Bool {
        guard frame != .zero, let panel = NSApp.windows.first(where: { $0 is QuickChatPanel && $0.isVisible }),
              let cv = panel.contentView else { return false }
        let w: NSPanel
        if let window, let host { host.rootView = view; w = window } else {
            w = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = true
            w.isReleasedWhenClosed = false
            let h = QCFloatHost(rootView: view)
            w.contentView = h
            window = w; host = h
        }
        // the usage card is only looked at (the pointer goes through it); the keys list has a track to press
        w.ignoresMouseEvents = !interactive
        w.acceptsMouseMovedEvents = interactive          // its tracking area gets the pointer's moves (QCFloatHost)
        let size = host!.fittingSize
        // the frame's top edge, from the hosting view's top-left space to the screen
        let anchor = align == .center ? frame.midX : frame.maxX
        let top = cv.convert(NSPoint(x: anchor, y: cv.isFlipped ? frame.minY : cv.bounds.height - frame.minY), to: nil)
        let onScreen = panel.convertPoint(toScreen: top)
        var x = align == .center ? onScreen.x - size.width / 2 : onScreen.x - size.width
        x = min(max(x, panel.frame.minX + 4), panel.frame.maxX - 4 - size.width)
        w.setFrame(NSRect(x: x, y: onScreen.y + 2, width: size.width, height: size.height), display: true)
        if w.parent !== panel { w.parent?.removeChildWindow(w); panel.addChildWindow(w, ordered: .above) }
        w.orderFront(nil)
        return true
    }

    func hide() {
        guard let w = window else { return }
        host?.releasePanel()          // hidden under the pointer gets no mouse-exit: the panel's own pointer is back at once
        w.parent?.removeChildWindow(w)
        w.orderOut(nil)
    }

    /// Its content view while it exists (the checks read the pointer from it).
    var contentHost: QCFloatHost? { host }
    /// Whether a window is this one's (a press on it).
    func owns(_ w: NSWindow?) -> Bool { w != nil && w === window }
    /// Its window number while it is shown (a check makes a press on it), else 0.
    var windowNumber: Int { window?.isVisible == true ? window?.windowNumber ?? 0 : 0 }
}

/// A part of the row the checks look at: its frame under `key` in QCStepTargets.marks while it is drawn (not in a
/// picture), taken away with it.
private struct QCMark: ViewModifier {
    let key: String
    @State private var token = UUID()
    @Environment(\.qcRendering) private var rendering
    func body(content: Content) -> some View {
        content.background(rendering ? nil : GeometryReader { g in
            Color.clear
                .onAppear { QCStepTargets.shared.mark(key, g.frame(in: .global), owner: token) }
                .onChange(of: g.frame(in: .global)) { QCStepTargets.shared.mark(key, $0, owner: token) }
                .onDisappear { QCStepTargets.shared.unmark(key, owner: token) }
        })
    }
}
extension View {
    func qcMark(_ key: String) -> some View { modifier(QCMark(key: key)) }
}

/// The keys list, opened by the keys button at the end of the controls: a small window of its own above the row (the
/// row never moves for it). A click anywhere else, in cl_quick or another app, or Esc closes it; so does the panel
/// hiding. Main thread.
final class QCKeys: ObservableObject {
    static let shared = QCKeys()
    @Published private(set) var shown = false
    /// The page shown: Model & window the first time, then the last one shown (kept while cl_quick runs).
    @Published var page = QCKeysPage.modelWindow
    private var monitors: [Any] = []

    func toggle() { shown ? close() : open() }

    /// Opens the list above the keys button; nothing (still closed) when there's no panel on screen to show it above.
    func open() {
        guard let f = QCStepTargets.shared.marks["keys"],
              QCFloat.keys.show(AnyView(QCKeysView(opener: Self.opener())), above: f, interactive: true) else { return }
        shown = true
        guard monitors.isEmpty else { return }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] e in
            self?.mouseDown(e)
            return e
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in self?.close() }) {
            monitors.append(m)
        }
    }

    /// A press in cl_quick (the local monitor; the event then goes on as usual): on the keys button it is the button's
    /// (its tap toggles), anywhere else, in the panel or another of cl_quick's windows, it closes the list.
    func mouseDown(_ e: NSEvent) {
        guard shown else { return }
        if QCFloat.keys.owns(e.window) { return }          // a press on the list itself (its track) is the list's
        if let w = e.window as? QuickChatPanel, let cv = w.contentView {
            var p = cv.convert(e.locationInWindow, from: nil)
            if !cv.isFlipped { p.y = cv.bounds.height - p.y }
            pressed(at: p)
        } else { close() }
    }

    /// A press in the panel at a point of its hosting view: anywhere but the keys button closes the list.
    func pressed(at p: CGPoint) {
        if QCStepTargets.shared.marks["keys"]?.contains(p) != true { close() }
    }

    func close() {
        QCFloat.keys.hide()
        if shown { shown = false }
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    /// The shortcut that opens cl_quick, as set in Settings ▸ General ▸ App.
    static func opener() -> String {
        let s = QuickChat.shared.settings
        return s.shortcutOn ? s.shortcut.title : "Off (Settings ▸ General ▸ App)"
    }
}

/// The keys button: a keyboard glyph at the end of the controls' outline; a click opens or closes the keys list. A
/// control (a press never moves the window), as wide whatever the list does.
struct QCKeysButton: View {
    @ObservedObject private var keys = QCKeys.shared
    @State private var hover = false
    @Environment(\.qcRendering) private var rendering
    @Environment(\.qcStepHover) private var pictureHover
    static let width: CGFloat = 20

    var body: some View {
        let open = keys.shown || pictureHover == "keys"
        Image(systemName: "keyboard")
            .font(.system(size: 11.5, weight: .medium))
            .foregroundColor(open || hover ? QCColor.text : QCColor.muted)
            .frame(width: Self.width, height: QCSpace.row)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(open || hover ? QCColor.hover : .clear).padding(.vertical, 3))
            .contentShape(Rectangle())
            .qcControl()
            .qcPointingHand()
            .onTapGesture { keys.toggle() }
            .onHover { hover = $0 }
            .qcMark("keys")
            // a picture can't show the list's own window: it draws the list where the window would be
            .overlay(alignment: .top) {
                if rendering, pictureHover == "keys" {
                    // a sample opener, not this Mac's setting
                    QCKeysView(opener: "⌃⇧Space").fixedSize().frame(width: 0, height: 0, alignment: .bottom).offset(y: -4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Keys")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { keys.toggle() }
    }
}

/// The keys each step control names in its VoiceOver hint (the panel's chatKey: fn← fn→ the model, fn↓ fn↑ thinking).
enum QCStepKeys {
    static let model = "fn← fn→"
    static let thinking = "fn↓ fn↑"
}

/// The keys list's pages, in order (the track at its top): the first one shows the first time it opens, then the last one shown.
enum QCKeysPage: String, CaseIterable, Hashable {
    case modelWindow, move, write
    var title: String {
        switch self {
        case .modelWindow: return "Model & window"
        case .move: return "Move"
        case .write: return "Write"
        }
    }
}

/// The keys list's look: cl_quick's keys, each with what it does, on three pages under tabs in the look of the cl_audit
/// site's (SegTabs, as wide as the list). The pages are laid over each other, so the list is as tall and wide as the
/// tallest and widest, and switching never resizes it. A page switches at once, with no animation.
struct QCKeysView: View {
    let opener: String
    @ObservedObject private var keys = QCKeys.shared

    /// The rows of each page, key and what it does (a check reads them).
    static func pages(opener: String) -> [(page: QCKeysPage, rows: [(String, String)])] {
        [(.modelWindow, [("fn↑  fn↓", "Thinking up, down"),
                         ("fn→  fn←", "Model up, down"),
                         ("Click a label", "Right half: up; left half: down")] + QCDigitKeys.rows),
         (.move, [("⌘J", "Jump to latest, and follow"),
                  ("⇧⌘J", "Start of the answer in view"),
                  ("⌘[  ⌘]", "Previous, next message of mine"),
                  ("⌥⌘[  ⌥⌘]", "Previous, next answer"),
                  ("⇧fn↑  ⇧fn↓", "Scroll the answers"),    // a Mac keyboard's ⇧Page Up and ⇧Page Down
                  ("⌘F", "Find in chat"),
                  ("⌘G  ⇧⌘G", "Next, previous match")]),
         (.write, [("Return", "Send"),
                   ("⇧Return", "New line"),
                   ("⌘N", "New chat"),
                   ("⌘D", "Dictation on/off"),
                   ("⇧⌘C", "Copy the answer in view"),
                   ("Esc  ⌘W", "Hide"),
                   (opener, "Open cl_quick"),
                   ("↑ (empty field)", "Your earlier messages"),
                   ("⌥⇧⌘C", "Copy the chat as Markdown")])]
    }
    /// All the rows, page by page.
    static func rows(opener: String) -> [(String, String)] { pages(opener: opener).flatMap(\.rows) }

    var body: some View {
        let pages = Self.pages(opener: opener)
        VStack(alignment: .leading, spacing: 8) {
            SegTabs(options: QCKeysPage.allCases, selection: $keys.page, title: \.title, decorate: { AnyView($0.qcPointingHand()) })
            ZStack(alignment: .topLeading) {
                ForEach(Array(pages.enumerated()), id: \.offset) { _, p in
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                        ForEach(p.rows.indices, id: \.self) { i in
                            GridRow {
                                Text(p.rows[i].0).fontWeight(.semibold).foregroundColor(QCColor.text)
                                Text(p.rows[i].1).foregroundColor(QCColor.muted)
                            }
                        }
                    }
                    .font(.system(size: 11.5))
                    .opacity(keys.page == p.page ? 1 : 0)
                    .accessibilityHidden(keys.page != p.page)
                }
            }
        }
        .lineLimit(1).fixedSize()
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(QCColor.hex(0x2B2B29)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(QCColor.line))
        .environment(\.colorScheme, .dark)
    }
}

/// The pointing hand only where a click does something.
private struct QCHandIf: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.qcPointingHand() } else { content }
    }
}

/// Where the step controls and their bars are in the panel (the hosting view's top-left coordinates), kept as SwiftUI
/// lays them out (no polling): the scroll wheel finds the control under the pointer here, and Checks/bars.sh clicks each
/// bar's centre through it. Only the row on screen reports (ViewThatFits draws one candidate); each key is overwritten
/// by whichever row is drawn. Main thread.
final class QCStepTargets {
    static let shared = QCStepTargets()
    private(set) var controls: [String: (frame: CGRect, step: (Int) -> Bool)] = [:]
    private(set) var bars: [String: (frame: CGRect, pick: () -> Void)] = [:]
    /// Which drawn control (its token) owns each key: a row that went (the bar became the window, another width picked
    /// another row) can't overwrite or remove the one on screen.
    private var owners: [String: UUID] = [:]
    private var monitor: Any?
    private var scrolled: (key: String, sum: CGFloat)?

    /// Whether drawn control `token` may write `key`'s entries: one appearing takes the key, whichever of its parts
    /// appears first (a row that replaces another may lay out its bars before the control itself); a later report
    /// (a frame changing) only from the owner, so a row going can't take the key back and then drop the new one's.
    private func owns(_ key: String, _ token: UUID, appear: Bool) -> Bool {
        if appear || owners[key] == nil { owners[key] = token }
        return owners[key] == token
    }

    /// A control laid out: its frame, and how many bars it has now (a profile with fewer families leaves none behind).
    func control(_ key: String, _ frame: CGRect, bars count: Int, token: UUID, appear: Bool = false, step: @escaping (Int) -> Bool) {
        guard owns(key, token, appear: appear) else { return }
        controls[key] = (frame, step)
        for k in bars.keys where k.hasPrefix(key) && (Int(k.dropFirst(key.count)) ?? 0) >= count { bars[k] = nil }
        if monitor == nil { watchScrolls() }
    }
    /// Other parts of the row the checks look at (the usage indicator, its rows, label and share, Send), by name
    /// (`qcMark`). Each goes with the view that marked it, unless another view has marked the name since.
    private(set) var marks: [String: CGRect] = [:]
    private var markOwners: [String: UUID] = [:]
    func mark(_ key: String, _ frame: CGRect, owner: UUID) { markOwners[key] = owner; marks[key] = frame }
    func unmark(_ key: String, owner: UUID) {
        guard markOwners[key] == owner else { return }
        markOwners[key] = nil; marks[key] = nil
    }

    /// A bar laid out (see `owns`).
    func bar(_ control: String, _ j: Int, _ frame: CGRect, token: UUID, appear: Bool = false, pick: @escaping () -> Void) {
        guard owns(control, token, appear: appear) else { return }
        bars["\(control)\(j)"] = (frame, pick)
    }
    /// A control label's halves: "m<" and "m>" (a click on the left half steps back, on the right half forward).
    private(set) var halves: [String: (frame: CGRect, press: () -> Void)] = [:]
    func half(_ control: String, _ side: Int, _ frame: CGRect, token: UUID, appear: Bool = false, press: @escaping () -> Void) {
        guard owns(control, token, appear: appear) else { return }
        halves[control + (side < 0 ? "<" : ">")] = (frame, press)
    }
    /// The control went: its entries go, unless another drawn one has taken its key since.
    func drop(_ key: String, token: UUID) {
        guard owners[key] == token else { return }
        owners[key] = nil
        controls[key] = nil
        for k in bars.keys where k.hasPrefix(key) { bars[k] = nil }
        for k in halves.keys where k.hasPrefix(key) { halves[k] = nil }
    }

    /// The scroll wheel (or two fingers) over a step control steps it: up or right is a step up. One local monitor (an
    /// event handler, not a timer), set up with the first control.
    private func watchScrolls() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self, let w = e.window as? QuickChatPanel, w.isVisible, let cv = w.contentView else { return e }
            if QCImageViewer.shared.overlay?.window === w { return e }          // the picture viewer's lightbox is over the controls: its canvas pans
            var p = cv.convert(e.locationInWindow, from: nil)
            if !cv.isFlipped { p.y = cv.bounds.height - p.y }
            let inverted: CGFloat = e.isDirectionInvertedFromDevice ? -1 : 1
            let d = (abs(e.scrollingDeltaY) >= abs(e.scrollingDeltaX) ? e.scrollingDeltaY : -e.scrollingDeltaX) * inverted
            return self.scroll(at: p, by: d, precise: e.hasPreciseScrollingDeltas,
                               began: e.phase.contains(.began) || e.phase.contains(.mayBegin),
                               momentum: e.momentumPhase != []) ? nil : e
        }
    }

    /// A scroll of `d` (up or right positive) at a point of the hosting view: whether a step control took it. A wheel's
    /// notch over a control is a step. A trackpad gesture belongs to the control it began over: its deltas add up to
    /// 24 pt a step and its momentum is taken and steps nothing; a gesture that began anywhere else (the chat scrolling
    /// onto the row) passes through whole, momentum too.
    @discardableResult func scroll(at p: CGPoint, by d: CGFloat, precise: Bool, began: Bool, momentum: Bool = false) -> Bool {
        let over = controls.first(where: { $0.value.frame.contains(p) })?.key
        let key: String
        if precise {
            if began && !momentum { scrolled = over.map { ($0, 0) } }
            guard let owner = scrolled?.key else { return false }
            if momentum { return true }
            key = owner
        } else {
            guard let over else { return false }
            if scrolled?.key != over { scrolled = (over, 0) }
            key = over
        }
        guard let step = controls[key]?.step else { return false }
        let threshold: CGFloat = precise ? 24 : 0.9
        var sum = (scrolled?.sum ?? 0) + d
        while abs(sum) >= threshold {
            _ = step(sum > 0 ? 1 : -1)
            sum -= sum > 0 ? threshold : -threshold
        }
        scrolled = (key, sum)
        return true
    }
}

/// Set while drawing a picture: a step control as if the pointer were on one of its bars ("m2": the model's third,
/// "t0": thinking's Off).
private struct QCStepHoverKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    var qcStepHover: String? {
        get { self[QCStepHoverKey.self] }
        set { self[QCStepHoverKey.self] = newValue }
    }
}

/// Set while drawing a picture of the edge handles: the last answer's footer is below the picture's bottom edge (out of view),
/// as it is whenever the left handle shows. No picture shows the pair with the footer in view: the app never does.
private struct QCFooterBelowKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var qcFooterBelow: Bool {
        get { self[QCFooterBelowKey.self] }
        set { self[QCFooterBelowKey.self] = newValue }
    }
}

/// The profile picker's key: a dot, then its title and a chevron (a narrow row: the dot alone); it opens a menu.
struct QCChip: View {
    let title: String
    /// A small dot before the title (the profile's level colour).
    var dot: Color? = nil
    /// A sign-in is waited for and its note is hidden: the lamp is the waiting one (the note's pulsing dot) instead.
    var waiting = false
    var help = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if waiting { QCPulse(size: 7) }
                else if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
                // with no title (a narrow row) the dot alone, without its chevron, so the step controls keep their labels
                if !title.isEmpty {
                    Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).opacity(0.7)
                }
            }
            .foregroundColor(hover ? QCColor.text : QCColor.soft)
            .padding(.horizontal, QCSpace.keyPadding).frame(height: QCSpace.row)
            .background(RoundedRectangle(cornerRadius: QCSpace.keyCorner, style: .continuous).fill(hover ? QCColor.hover : .clear))
            .qcControl()     // its gaps and padding too, never a move
        }
        .buttonStyle(.plain).help(help).onHover { hover = $0 }
        // the pulsing lamp is no words to VoiceOver: it says what it means
        .accessibilityValue(waiting ? QCChip.waitingValue : "")
    }

    /// What VoiceOver reads while the lamp pulses.
    static let waitingValue = "waiting for the sign-in"
}

/// The profile menu: macOS's own, at the pointer. A heading, the profiles (a dot in the level's colour, the week and its
/// reset in grey under the name, and the address of its account in use, blurred until a click on it: a row of
/// its own, QCProfileMenuRow), under each its standby accounts (cl_kit's MenuAccountRowView in ClickRevealAccountRow, "<address> · standby", Switch… at the
/// right) and Add an account… (MenuAccountRow.add), the same rows and flow as the menu bar's menu (QCStatusMenu); then a
/// line and Settings for the chat's profile, Add a profile…. No footer: what it used to say is the picker's tooltip.
enum QCMenu {
    struct Item {
        let title: String
        let detail: String
        var dot: NSColor? = nil
        var on = false
        /// A profile's row (QCProfileMenuRow), with the address of its account in use, if one is known.
        var profileRow = false
        var address: String? = nil
        let action: () -> Void
        /// Items of the profile's group, after its row: its standby accounts and Add an account….
        var after: [NSMenuItem] = []
        /// A grey word after the title of an item after the line ("Show").
        var hint: String? = nil
    }

    /// The words of the row that brings a hidden waiting note back.
    static let waitingTitle = "Waiting for the sign-in…", showHint = "Show"

    private final class Handler: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func fire() { run() }
    }

    /// The profile menu for the profiles the picker offers; `address` gives a profile's account in use (never a standby
    /// one's). Under a profile's row, in its group: a row for each of its `standby` accounts (when `switchTo` is given:
    /// QCStatusMenu.standbyItem, so the click goes through the menu bar's guard) and Add an account… (when `addAccount`
    /// is given: QCStatusMenu.addAccountItem); both off while a switch is waited for on the profile (`switching`).
    /// After the line: Settings for the chat's profile (`settings`: its name and what opens it), then Add a profile….
    static func profiles(_ list: [(Profile, QuickChatLevel?)], on: String?, address: (Profile) -> String?,
                         settings: (name: String, open: () -> Void)? = nil,
                         standby: (Profile) -> [KnownAccount] = { _ in [] }, switching: (Profile) -> Bool = { _ in false },
                         switchTo: ((Profile, KnownAccount) -> Void)? = nil, addAccount: ((Profile) -> Void)? = nil,
                         showWaiting: (() -> Void)? = nil,
                         pick: @escaping (String) -> Void, add: @escaping () -> Void) -> NSMenu {
        var actions: [Item] = []
        // the chat's waiting note is hidden: a row that brings it back (`showWaiting`), first after the line
        if let show = showWaiting { actions.append(Item(title: waitingTitle, detail: "", action: show, hint: showHint)) }
        if let s = settings { actions.append(Item(title: "Settings for \(s.name)…", detail: "", action: s.open)) }
        actions.append(Item(title: "Add a profile…", detail: "", action: add))
        return build(header: "Profile", items: list.map { p, l in
            var it = Item(title: p.name, detail: weekWords(l), dot: NSColor(QuickChatLevel.color(l?.current().binding?.p)),
                          on: p.id == on, profileRow: true, address: address(p)) { pick(p.id) }
            let waiting = switching(p)
            if let switchTo {
                it.after += standby(p).map { QCStatusMenu.standbyItem(p, $0, waiting: waiting, columns: .chat, switchTo: switchTo).0 }
            }
            if let addAccount { it.after.append(QCStatusMenu.addAccountItem(p, waiting: waiting, columns: .chat, add: addAccount).0) }
            return it
        }, actions: actions)
    }

    /// "week 67%, resets Sun 13:00", "week full until Thu 09:00", "no numbers yet".
    static func weekWords(_ l: QuickChatLevel?) -> String {
        guard let d = l?.current() else { return "no numbers yet" }
        if let f = d.heldBack { return "\(f.name) full" + (f.resets.map { " until \(TimeWords.when($0))" } ?? "") }
        guard let w = d.number("wk") else { return "no numbers yet" }
        return "week \(Int(w.rounded()))%" + (d.usage?.weeklyResets.map { ", resets \(TimeWords.when($0))" } ?? "")
    }

    static func build(header: String, items: [Item], actions: [Item]) -> NSMenu {
        let m = NSMenu(); m.autoenablesItems = false
        if #available(macOS 14, *) { m.addItem(.sectionHeader(title: header)) }
        else { let h = NSMenuItem(title: header, action: nil, keyEquivalent: ""); h.isEnabled = false; m.addItem(h) }
        for it in items {
            let i = item(it)
            i.state = it.on ? .on : .off
            if let c = it.dot { i.image = dot(c) }
            if #available(macOS 15, *) {
                i.subtitle = it.detail         // under the name: the menu stays narrow
            } else {
                // the subtitle shows from macOS 15 on (14.4 has the property but doesn't show it with an attributed title,
                // and 13 lacks it): before that, the words in grey after the name
                let s = NSMutableAttributedString(string: it.title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
                s.append(NSAttributedString(string: "   " + it.detail, attributes: [
                    .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor]))
                i.attributedTitle = s
            }
            if it.profileRow {
                // the row draws itself (the title, dot and state above stay for VoiceOver and the menu's type-ahead)
                i.view = QCProfileMenuRow(title: it.title, detail: it.detail, dot: it.dot, on: it.on, address: it.address, pick: it.action)
            }
            m.addItem(i)
            it.after.forEach(m.addItem)
        }
        // the profile rows, and the standby and Add an account… rows under them, all as wide as the widest (the menu then
        // widens them with itself)
        let views = m.items.compactMap(\.view)
        let w = views.map(\.frame.width).max() ?? 0
        for v in views { v.setFrameSize(NSSize(width: w, height: v is QCProfileMenuRow ? QCProfileMenuRow.height : v.frame.height)) }
        if !actions.isEmpty { m.addItem(.separator()) }
        for a in actions {
            let i = item(a)
            if let h = a.hint {
                let s = NSMutableAttributedString(string: a.title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
                s.append(NSAttributedString(string: "   " + h, attributes: [.font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor]))
                i.attributedTitle = s
            }
            m.addItem(i)
        }
        return m
    }

    static func pop(_ m: NSMenu) { m.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }

    private static func item(_ it: Item) -> NSMenuItem {
        let handler = Handler(it.action)
        let i = NSMenuItem(title: it.title, action: #selector(Handler.fire), keyEquivalent: "")
        i.target = handler
        i.representedObject = handler      // the menu item keeps its handler alive
        return i
    }

    /// An 8 pt dot in a 12 pt square, drawn once per menu.
    private static func dot(_ c: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
            c.setFill()
            NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: 8, height: 8)).fill()
            return true
        }
    }
}

struct QCButton: View {
    let title: String
    /// An address between `title` and `after` ("Switch to ", the address, "…"): blurred until it is clicked (a click on the
    /// address only shows it; a click beside it fires the button), and masked in the button's accessibility label.
    var address: String? = nil
    var after = ""
    var ghost = false
    let action: () -> Void
    @ObservedObject private var privacy = AddressPrivacy.shared
    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Text(title)
                if let address {
                    // the app's own pointing hand over the address (the panel's drag surfaces set the arrow on every move)
                    BlurredAddress(address: address).qcPointingHand(privacy.blur)
                    Text(after)
                }
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundColor(ghost ? QCColor.text : QCColor.bubble)
            .padding(.horizontal, 12).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(ghost ? QCColor.hover : QCColor.text))
            .qcControl()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(address.map { title + AddressText.words($0, blur: privacy.blur) + after } ?? title)
    }
}

struct QCIconButton: View {
    let symbol: String
    let help: String
    /// A 24 pt target with a smaller glyph (an answer's actions, a code block's Copy); else 28.
    var small = false
    var size: CGFloat? = nil
    /// What VoiceOver says, when it should say more than the symbol's name (the tooltip is `help`).
    var label: String? = nil
    /// False: dimmed and inert (▲ at the first message).
    var enabled = true
    /// A toggle that is on (the image viewer's pencil): Claude's clay on a faint warm fill.
    var on = false
    /// Told when keyboard focus (Full Keyboard Access) comes to the button or leaves it (the edge handles' stacks stay open
    /// while focus is inside them).
    var onFocus: ((Bool) -> Void)? = nil
    /// A bolder, larger glyph, as bright as text at rest (the image viewer's column, on its dim).
    var strong = false
    let action: () -> Void
    @State private var hover = false
    @FocusState private var focused: Bool
    var body: some View {
        let side = size ?? (small ? QCSpace.small : QCSpace.row)
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: strong ? 14 : small ? 12 : 13.5, weight: strong ? .semibold : .medium))
                .frame(width: side, height: side)
                .foregroundColor(!enabled ? QCColor.muted.opacity(0.35) : on ? QCColor.accent : hover || strong ? QCColor.text : QCColor.muted)
                .background(RoundedRectangle(cornerRadius: small ? 6 : QCSpace.keyCorner, style: .continuous)
                    .fill(on ? QCColor.accent.opacity(0.18) : hover && enabled ? QCColor.hover : .clear))
                .qcControl()     // the whole target
        }
        .buttonStyle(.plain).help(help).onHover { hover = $0 }
        .disabled(!enabled)
        .focused($focused)
        .onChange(of: focused) { onFocus?($0) }
        .onDisappear { if focused { onFocus?(false) } }        // a button that goes with focus on it takes the focus with it
        .accessibilityLabel(Text(label ?? help))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Copy under an answer and in a code block's top row: its icon turns into a tick for a moment.
struct QCCopyIcon: View {
    let text: String
    @State private var done = false
    var body: some View {
        QCIconButton(symbol: done ? "checkmark" : "doc.on.doc", help: "Copy", small: true) {
            QCCopy.put(text); done = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { done = false }
        }
    }
}

enum QCCopy {
    /// Where a code block's Copy goes (the general pasteboard; a check passes its own).
    static var board = NSPasteboard.general
    static func put(_ s: String) {
        board.clearContents()
        board.setString(s, forType: .string)
    }
}

// MARK: - The field

/// The message field: grows to six lines, Return sends, Shift-Return adds a line, Esc hides the chat.
struct QCField: View {
    @ObservedObject var model: QuickChatModel
    let placeholder: String
    let size: CGFloat
    /// The bar's field takes the height the panel has beyond its own (a bar dragged taller); the chat's stays its own.
    var grows = false
    /// How far past the field the press area reaches (QCFieldArea): the gap down to the picker row, and in the chat the
    /// box's padding, so the whole box above the picker row is the field.
    var area = EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0)
    @State private var height: CGFloat = 24
    @State private var caps = false
    @Environment(\.qcRendering) private var rendering

    var body: some View {
        if rendering {
            Text(model.field.isEmpty ? placeholder : QCAnchorText.plain(model.field) { t in model.anchors.image(tag: t)?.title })
                .font(.system(size: size)).foregroundColor(model.field.isEmpty ? QCColor.muted : QCColor.text)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        } else {
            QCTextField(text: $model.field, height: $height, placeholder: placeholder, size: size, focusTick: model.focusTick,
                        anchors: model.anchors, onSubmit: { model.submit(marked: $0) }, onEscape: { model.escape() }, onCaps: { caps = $0 },
                        onPasteImages: { model.attachFromPaste($0) }, onDropImages: { model.attachFromDrop($0) },
                        onDragImages: { model.dropTarget = $0 }, onDeleteEmpty: { model.removeLastImage() },
                        onRecall: { model.recallMessage(older: $0) })
                .frame(minHeight: height, maxHeight: grows ? .infinity : height)
                .background(QCFieldArea().padding(EdgeInsets(top: -area.top, leading: -area.leading, bottom: -area.bottom, trailing: -area.trailing)))
                .onChange(of: height) { _ in model.fieldChanged() }
                .overlay(alignment: .topTrailing) {
                    // macOS's own Caps Lock badge would land on the keys below (QuickChatPanel.addChildWindow): this says it
                    if caps {
                        Image(systemName: "capslock.fill").font(.system(size: size * 0.7, weight: .medium)).foregroundColor(QCColor.muted)
                            .help("Caps Lock is on").allowsHitTesting(false)
                    }
                }
        }
    }
}

struct QCTextField: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    let placeholder: String
    let size: CGFloat
    let focusTick: Int
    /// The message field's picture chips (Anchors.swift): the text may hold them. nil for a field with none.
    var anchors: QCFieldAnchors? = nil
    /// Return, with whether the field has marked text (Dictation's provisional words).
    let onSubmit: (Bool) -> Void
    let onEscape: () -> Void
    var onCaps: (Bool) -> Void = { _ in }
    /// ⌘V / Paste with images on the pasteboard: true when taken as attachments (else the field pastes text as ever).
    var onPasteImages: (NSPasteboard) -> Bool = { _ in false }
    /// A drop of images or files on the field: true when taken.
    var onDropImages: (NSPasteboard) -> Bool = { _ in false }
    /// A drag with images is over the field (true) or left it (false).
    var onDragImages: (Bool) -> Void = { _ in }
    /// Delete in an empty field: true when it took the last image away.
    var onDeleteEmpty: () -> Bool = { false }
    /// ↑ (true) or ↓ (false) with no modifier and no marked text: true when the chat recalled one of the user's messages
    /// (the field has it now), else the key is the caret's.
    var onRecall: (Bool) -> Bool = { _ in false }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = QCFieldScroll()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.borderType = .noBorder
        // no automatic insets: since the panel is titled (its title bar transparent and hidden), AppKit insets a scroll
        // view under the title bar by the bar's height, which pushed the bar's text out of its field
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsetsZero
        // a flipped clip view: the text sits at the TOP of the field. (The default clip view isn't flipped, so the text view
        // sat at its bottom, in the bar even below what the clip view shows: no caret, no placeholder, and a press in the
        // field hit the scroll view instead of the text.)
        let clip = QCFlippedClip()
        clip.drawsBackground = false
        scroll.contentView = clip
        let tv = QCTextView()
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        // misspelled words are underlined as they are typed (a text view starts with that off), in the language macOS finds
        // by itself; nothing typed is ever changed for the user
        tv.isContinuousSpellCheckingEnabled = true
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.insertionPointColor = NSColor(QCColor.accent)
        scroll.documentView = tv
        context.coordinator.textView = tv
        tv.onWidth = { [weak c = context.coordinator] in c?.measure() }     // the panel was resized: the lines wrap anew
        tv.onEdited = { [weak c = context.coordinator] in c?.edited() }     // marked text (Dictation) changed: no textDidChange
        tv.onCaps = { [weak c = context.coordinator] on in DispatchQueue.main.async { c?.parent.onCaps(on) } }
        tv.pasteImages = { [weak c = context.coordinator] in c?.parent.onPasteImages($0) ?? false }
        tv.dropImages = { [weak c = context.coordinator] in c?.parent.onDropImages($0) ?? false }
        tv.dragImages = { [weak c = context.coordinator] on in c?.parent.onDragImages(on) }
        tv.anchors = anchors
        apply(tv)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = context.coordinator.textView else { return }
        tv.anchors = anchors
        if let st = tv.textStorage, QCAnchorText.serialize(st) != text { context.coordinator.show(text, in: tv) }
        apply(tv)
        context.coordinator.refreshChips(tv)
        if context.coordinator.focusTick != focusTick {
            context.coordinator.focusTick = focusTick
            DispatchQueue.main.async {
                tv.window?.makeFirstResponder(tv)
                // Caps Lock may have been pressed while the panel was hidden (the field's own mark stands for macOS's badge)
                onCaps(NSEvent.modifierFlags.contains(.capsLock))
            }
        }
        context.coordinator.measure()
    }

    private func apply(_ tv: QCTextView) {
        let font = NSFont.systemFont(ofSize: size)
        tv.font = font
        tv.textColor = NSColor(QCColor.text)
        tv.typingAttributes = [.font: font, .foregroundColor: NSColor(QCColor.text)]
        tv.placeholder = NSAttributedString(string: placeholder, attributes: [.font: font, .foregroundColor: NSColor(QCColor.muted)])
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: QCTextField
        weak var textView: QCTextView?
        var focusTick = -1
        /// A chip lit or put out (by the pointer on its card, or on it): the chips draw again.
        private var litWatch: AnyCancellable?
        init(_ p: QCTextField) {
            parent = p
            super.init()
            litWatch = p.anchors?.objectWillChange.sink { [weak self] _ in
                DispatchQueue.main.async { self?.textView?.needsDisplay = true }
            }
        }

        func textDidChange(_ n: Notification) { edited() }

        func textViewDidChangeSelection(_ n: Notification) {
            if let tv = textView { parent.anchors?.selection = tv.selectedRange() }
        }

        /// The attributes plain text in the field has.
        private var base: [NSAttributedString.Key: Any] {
            [.font: NSFont.systemFont(ofSize: parent.size), .foregroundColor: NSColor(QCColor.text)]
        }

        /// The model's text is not what the field shows (a send cleared it, a chip was put in or taken out, a message was
        /// recalled): the field shows it. A change that is only chips (and the spaces beside them) is an edit in place, so ⌘Z
        /// undoes it; any other is the text set anew, the caret after it, as it always was.
        func show(_ text: String, in tv: QCTextView) {
            guard let st = tv.textStorage else { return }
            let now = QCAnchorText.serialize(st)
            // only a change the model said is a chip put in or out (a picture landed, the ✕) is an edit in place
            let undoable = parent.anchors?.undoableText == text
            parent.anchors?.undoableText = nil
            if undoable, let e = Self.chipEdit(old: now, new: text) {
                let rep = QCAnchorText.attributed(e.replacement, attrs: base, anchors: parent.anchors)
                if tv.shouldChangeText(in: e.range, replacementString: e.replacement) {
                    st.replaceCharacters(in: e.range, with: rep)
                    tv.didChangeText()
                }
            } else {
                // the text is set anew: what the field could undo belongs to text that is gone (and to chips whose characters
                // another picture may have by now)
                if QCAnchorText.hasChips(text) {
                    st.setAttributedString(QCAnchorText.attributed(text, attrs: base, anchors: parent.anchors))
                    tv.setSelectedRange(NSRange(location: st.length, length: 0))
                } else {
                    tv.string = text
                    tv.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))     // the caret after what's there
                }
                tv.undoManager?.removeAllActions()
            }
            // a chip was put in at the caret: the caret goes right after it
            if let c = parent.anchors?.caretRequest {
                parent.anchors?.caretRequest = nil
                tv.setSelectedRange(NSRange(location: min(c, st.length), length: 0))
                tv.scrollRangeToVisible(tv.selectedRange())
            }
        }

        /// What differs between two texts when only chips (and spaces) were put in or taken out: the range of `old` and what
        /// replaces it. nil when anything else differs, or no chip.
        static func chipEdit(old: String, new: String) -> (range: NSRange, replacement: String)? {
            let o = old as NSString, n = new as NSString
            var p = 0
            while p < o.length, p < n.length, o.character(at: p) == n.character(at: p) { p += 1 }
            var s = 0
            while s < o.length - p, s < n.length - p, o.character(at: o.length - 1 - s) == n.character(at: n.length - 1 - s) { s += 1 }
            let removed = o.substring(with: NSRange(location: p, length: o.length - p - s))
            let added = n.substring(with: NSRange(location: p, length: n.length - p - s))
            func only(_ t: String) -> Bool { t.utf16.allSatisfy { $0 == 0x20 || QCAnchorText.tag(of: $0) != nil } }
            guard only(removed), only(added), QCAnchorText.hasChips(removed + added) else { return nil }
            return (NSRange(location: p, length: (removed as NSString).length), added)
        }

        /// A picture's chip may have a new size or name (a picture drawn on): the chips lay out and draw again.
        func refreshChips(_ tv: QCTextView) {
            guard let st = tv.textStorage, let lm = tv.layoutManager else { return }
            st.enumerateAttribute(.attachment, in: NSRange(location: 0, length: st.length)) { v, r, _ in
                guard let cell = (v as? NSTextAttachment)?.attachmentCell as? QCChipCell else { return }
                let size = cell.cellSize()
                if cell.sizeShown != size {
                    cell.sizeShown = size
                    lm.invalidateLayout(forCharacterRange: r, actualCharacterRange: nil)
                    lm.invalidateDisplay(forCharacterRange: r)
                }
            }
        }

        /// The text changed (typed, or marked text of Dictation, a chip deleted): the model has it, the field measures it. A
        /// chip that went takes its picture away, one that came back (⌘Z) brings it back (QCFieldAnchors.textEdited).
        func edited() {
            guard let tv = textView, let st = tv.textStorage else { return }
            let old = parent.text
            // a chip character in the storage that is no attachment came in as text (a paste, a drop, Dictation, a service): only
            // a picture puts a chip in the text, so it goes
            if parent.anchors != nil, !fixing, QCAnchorText.hasChips(st.string) {
                var foreign: [NSRange] = []
                var i = 0
                for u in st.string.utf16 { if QCAnchorText.tag(of: u) != nil { foreign.append(NSRange(location: i, length: 1)) }; i += 1 }
                fix(foreign, in: tv)
            }
            let now = QCAnchorText.serialize(st)
            if old != now {
                parent.text = now
                if let a = parent.anchors, !fixing { fix(a.textEdited(old: old, new: now), in: tv) }
            }
            measure()
        }
        /// The chips and spaces the text view takes out after an edit are not looked at again.
        private var fixing = false
        private func fix(_ ranges: [NSRange], in tv: QCTextView) {
            guard !ranges.isEmpty, let st = tv.textStorage else { return }
            fixing = true; defer { fixing = false }
            for r in ranges.sorted(by: { $0.location > $1.location }) where NSMaxRange(r) <= st.length {
                if tv.shouldChangeText(in: r, replacementString: "") { st.replaceCharacters(in: r, with: ""); tv.didChangeText() }
            }
        }

        func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
            switch sel {
            case #selector(NSResponder.insertNewline(_:)):
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { tv.insertNewlineIgnoringFieldEditor(nil); return true }
                parent.onSubmit(tv.hasMarkedText())
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onEscape()
                return true
            case #selector(NSResponder.deleteBackward(_:)):
                // Delete in an empty field takes the last attached image away (the field has nothing left to delete)
                return tv.string.isEmpty && !tv.hasMarkedText() && parent.onDeleteEmpty()
            case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)):
                // plain ↑ ↓ (⇧ ⌥ ⌘ arrows are other selectors), and ⌃P and ⌃N, which the text system turns into the same two
                // commands; an input method's composition owns them
                guard !tv.hasMarkedText(), parent.onRecall(sel == #selector(NSResponder.moveUp(_:))) else { return false }
                // the recalled message replaces the text as an edit, so Undo stays coherent; the caret after it
                let all = NSRange(location: 0, length: (tv.string as NSString).length)
                if tv.shouldChangeText(in: all, replacementString: parent.text) {
                    tv.replaceCharacters(in: all, with: parent.text)
                    tv.didChangeText()
                }
                tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
                tv.scrollRangeToVisible(tv.selectedRange())
                edited()
                return true
            default:
                return false
            }
        }

        /// One line up to six: the field grows with the text, then scrolls.
        func measure() {
            guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
            lm.ensureLayout(for: tc)
            let line = (tv.font ?? .systemFont(ofSize: parent.size)).boundingRectForFont.height
            let used = max(line, lm.usedRect(for: tc).height)
            let h = min(ceil(used), ceil(line * 6))
            if abs(h - parent.height) > 0.5 { DispatchQueue.main.async { self.parent.height = h } }
        }
    }
}

/// The field's clip view: flipped, so the text starts at the top.
final class QCFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}

/// The field's scroll view: the text view is never shorter than what the field shows, so all of the field (a bar dragged
/// taller gives its extra height to it) is the text: a press anywhere there puts the caret in, under the I-beam.
final class QCFieldScroll: NSScrollView {
    override func tile() {
        super.tile()
        guard let tv = documentView as? NSTextView else { return }
        let h = contentSize.height
        if abs(tv.minSize.height - h) > 0.5 { tv.minSize = NSSize(width: 0, height: h) }
        if tv.frame.height < h - 0.5 { tv.setFrameSize(NSSize(width: tv.frame.width, height: h)) }
        // the text fits: it shows from its top. (Resizing the field kept an old scroll offset, which put the text above or
        // below what the field shows.) Taller text (past six lines) keeps its scroll, so the caret stays in view.
        if tv.frame.height <= h + 0.5, contentView.bounds.origin != .zero {
            contentView.scroll(to: .zero)
            reflectScrolledClipView(contentView)
        }
    }
}

/// The field box's empty part around the field (the box's padding, the gap above the picker row): a press there is a
/// press in the field (focus, the caret at the nearest place, at the end below the text), under the I-beam, never a
/// move. It finds the window's field itself, so it needs no wiring.
struct QCFieldArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { QCFieldAreaView() }
    func updateNSView(_ view: NSView, context: Context) {}
}

final class QCFieldAreaView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The field this area belongs to: the window's text field nearest to it (there is one per mode).
    var field: QCTextView? {
        guard let content = window?.contentView else { return nil }
        let mine = convert(bounds, to: nil)
        var best: (QCTextView, CGFloat)?
        func walk(_ v: NSView) {
            if let tv = v as? QCTextView {
                let r = tv.enclosingScrollView.map { $0.convert($0.bounds, to: nil) } ?? tv.convert(tv.bounds, to: nil)
                let d = r.intersects(mine) ? 0 : hypot(r.midX - mine.midX, r.midY - mine.midY)
                if best == nil || d < best!.1 { best = (tv, d) }
            }
            v.subviews.forEach(walk)
        }
        walk(content)
        return best?.0
    }

    override func mouseDown(with event: NSEvent) {
        guard let tv = field else { return }
        window?.makeFirstResponder(tv)
        tv.mouseDown(with: event)        // the caret where the press is nearest (the text view clamps it to its text)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    // (none under the picture viewer's lightbox: the pointer is its own there; QCImageViewer.covers)
    override func cursorUpdate(with event: NSEvent) { if !QCImageViewer.shared.covers(self) { NSCursor.iBeam.set() } }
    override func mouseEntered(with event: NSEvent) { if !QCImageViewer.shared.covers(self) { NSCursor.iBeam.set() } }
    override func mouseMoved(with event: NSEvent) { if !QCImageViewer.shared.covers(self) { NSCursor.iBeam.set() } }
}

final class QCTextView: NSTextView {
    var placeholder: NSAttributedString? { didSet { needsDisplay = true } }
    // The I-beam while the panel isn't the key window too (the text view's own cursor rects work only in the key window).
    private var beam: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let b = beam { removeTrackingArea(b) }
        let b = NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(b)
        beam = b
    }
    override func cursorUpdate(with event: NSEvent) { if !QCImageViewer.shared.covers(self) { NSCursor.iBeam.set() } }
    override func mouseEntered(with event: NSEvent) { if !QCImageViewer.shared.covers(self) { NSCursor.iBeam.set() } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Called when the width changes (the panel is resized), and when the laid-out text changes the view's height.
    var onWidth: (() -> Void)?
    /// Called after an edit that the text view doesn't report with textDidChange: Dictation's provisional text is marked
    /// text (set, replaced again and again, then committed), and AppKit posts no change for it while it is marked.
    var onEdited: (() -> Void)?
    override func setFrameSize(_ s: NSSize) {
        let was = frame.size
        super.setFrameSize(s)
        if abs(was.width - s.width) > 0.5 || abs(was.height - s.height) > 0.5 { onWidth?() }
    }
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        onEdited?()
    }
    override func unmarkText() {
        super.unmarkText()
        onEdited?()
    }
    override func insertText(_ string: Any, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
        onEdited?()
    }
    override func draw(_ r: NSRect) {
        super.draw(r)
        if string.isEmpty, let p = placeholder { p.draw(at: NSPoint(x: textContainerOrigin.x, y: textContainerOrigin.y)) }
    }
    // Images (Images.swift): ⌘V with a picture on the pasteboard, and pictures or image files dropped on the field, are
    // attachments, not text. Anything else is the text view's own, so text paste and drops of text work as ever.
    /// The pasteboard a paste reads (the general one; a check passes its own).
    var pasteboard: NSPasteboard = .general
    /// Takes the pasteboard's images (true) or leaves it to the text paste (false).
    var pasteImages: ((NSPasteboard) -> Bool)?
    var dropImages: ((NSPasteboard) -> Bool)?
    /// A drag with images came over the field (true) or left (false).
    var dragImages: ((Bool) -> Void)?
    override func paste(_ sender: Any?) {
        if pasteImages?(pasteboard) == true { return }
        // the general pasteboard is the text view's own (the app); another one is a check's, so that no check ever reads or
        // writes the user's clipboard
        guard pasteboard !== NSPasteboard.general else { return super.paste(sender) }
        guard let type = preferredPasteboardType(from: pasteboard.types ?? [], restrictedToTypesFrom: readablePasteboardTypes) else { return }
        // (chips come in through readSelection, which makes its own edit)
        if type == Self.anchorsType { _ = readSelection(from: pasteboard, type: type); return }
        guard shouldChangeText(in: selectedRange(), replacementString: nil) else { return }
        _ = readSelection(from: pasteboard, type: type)
        didChangeText()
    }
    override func copy(_ sender: Any?) {
        guard pasteboard !== NSPasteboard.general else { return super.copy(sender) }
        guard selectedRange().length > 0 else { return }
        pasteboard.clearContents()
        _ = writeSelection(to: pasteboard, types: writablePasteboardTypes)
    }
    override func cut(_ sender: Any?) {
        guard pasteboard !== NSPasteboard.general else { return super.cut(sender) }
        guard selectedRange().length > 0 else { return }
        copy(sender)
        deleteBackward(sender)
    }
    // MARK: picture chips (Anchors.swift)
    /// The field's chips; nil in a text view that has none.
    var anchors: QCFieldAnchors?
    /// What a copy or cut of text with chips puts on the pasteboard besides the plain words (each chip its picture's name):
    /// the text with the chips' own characters, so a paste into this field puts the chips back (a cut chip moves its picture's
    /// place). Never a picture: no image data, no RTFD, no attachment of any kind.
    static let anchorsType = NSPasteboard.PasteboardType("local.n-uf.cl-quick.chips")

    /// The selection as the model holds it (each chip its character).
    private var selectedModelText: String {
        guard let st = textStorage else { return "" }
        let r = selectedRange()
        guard r.length > 0, NSMaxRange(r) <= st.length else { return "" }
        return (QCAnchorText.serialize(st) as NSString).substring(with: r)
    }
    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        QCAnchorText.hasChips(selectedModelText) ? [.string, Self.anchorsType] : super.writablePasteboardTypes
    }
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [Self.anchorsType] + super.readablePasteboardTypes }
    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard QCAnchorText.hasChips(selectedModelText) else { return super.writeSelection(to: pboard, types: types) }
        let allowed = types.filter { $0 == .string || $0 == Self.anchorsType }
        guard !allowed.isEmpty else { return false }
        pboard.declareTypes(allowed, owner: nil)
        return allowed.allSatisfy { writeSelection(to: pboard, type: $0) }
    }
    override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let tagged = selectedModelText
        guard QCAnchorText.hasChips(tagged) else { return super.writeSelection(to: pboard, type: type) }
        if type == .string { return pboard.setString(QCAnchorText.plain(tagged) { [weak self] t in self?.anchors?.image(tag: t)?.title }, forType: .string) }
        if type == Self.anchorsType { return pboard.setString(tagged, forType: type) }
        return false
    }
    /// True while a drag of the field's own text is dropped on it: the text moves, so a chip may stand twice for a moment (the
    /// copy that is put in, and the one it leaves, which the drag then deletes).
    private var droppingText = false
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == Self.anchorsType, let tagged = pboard.string(forType: type) else { return super.readSelection(from: pboard, type: type) }
        return insertChips(in: tagged)
    }
    /// Puts text with chips in at the selection. A chip stays when its picture is in the stash (the chip was cut) or in the
    /// field with no chip in the text yet; one whose picture already has its chip is left out (a copy never doubles a
    /// picture), and so is one with no picture at all.
    private func insertChips(in tagged: String) -> Bool {
        guard let a = anchors, let st = textStorage else { return false }
        let sel = selectedRange()
        let all = QCAnchorText.serialize(st) as NSString
        let elsewhere = Set(QCAnchorText.tags(in: all.replacingCharacters(in: sel, with: "")))
        var kept: [UInt16] = [], used = Set<Int>()
        for u in tagged.utf16 {
            guard let t = QCAnchorText.tag(of: u) else { kept.append(u); continue }
            let known = a.image(tag: t) != nil
            if known, !used.contains(t), droppingText || !elsewhere.contains(t) { kept.append(u); used.insert(t) }
        }
        let text = String(utf16CodeUnits: kept, count: kept.count)
        let attrs: [NSAttributedString.Key: Any] = [.font: font ?? NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor(QCColor.text)]
        guard shouldChangeText(in: sel, replacementString: text) else { return false }
        st.replaceCharacters(in: sel, with: QCAnchorText.attributed(text, attrs: attrs, anchors: a))
        didChangeText()
        setSelectedRange(NSRange(location: sel.location + kept.count, length: 0))
        return true
    }

    /// The chip under a point of this view (its own space), or nil. Where a chip is is where it was last drawn.
    func chip(at p: NSPoint) -> QCChipCell? {
        guard let st = textStorage else { return nil }
        var hit: QCChipCell?
        st.enumerateAttribute(.attachment, in: NSRange(location: 0, length: st.length)) { v, _, stop in
            if let c = (v as? NSTextAttachment)?.attachmentCell as? QCChipCell, let f = c.lastFrame, f.contains(p) { hit = c; stop.pointee = true }
        }
        return hit
    }
    /// The pointer is at `p` (nil: it left the field): the picture of the chip under it is the lit one, and its card with it.
    func hoverChip(at p: NSPoint?) {
        let id = p.flatMap { chip(at: $0) }?.picture?.id
        if anchors?.chipHover != id { anchors?.chipHover = id }
    }
    /// A press and release on a chip: the picture opens in the viewer, as its card does. False when `p` is on no chip.
    @discardableResult func openChip(at p: NSPoint) -> Bool {
        guard let c = chip(at: p), let img = c.picture, let a = anchors else { return false }
        a.open(img)
        return true
    }
    private var pressedChip: Int?
    /// A plain single left click: no Shift, Control, Option or Command (Caps Lock, the numeric pad and the Fn key are not
    /// modifiers of a click).
    static func isPlainClick(_ type: NSEvent.EventType, clickCount: Int, flags: NSEvent.ModifierFlags) -> Bool {
        type == .leftMouseDown && clickCount == 1 && flags.intersection([.shift, .control, .option, .command]).isEmpty
    }
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        hoverChip(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hoverChip(at: nil)
    }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        // only a plain single click is the chip's: a control-click (the menu), a shift-click or a drag that selects, a double
        // click are the text view's own
        let plain = Self.isPlainClick(event.type, clickCount: event.clickCount, flags: event.modifierFlags)
        if plain, !hasMarkedText(), let c = chip(at: p), c.picture != nil {
            pressedChip = c.chipTag
            window?.makeFirstResponder(self)
            return          // a press on a chip opens its picture (on release); it moves no caret and starts no selection
        }
        pressedChip = nil
        super.mouseDown(with: event)
    }
    override func mouseUp(with event: NSEvent) {
        guard let t = pressedChip else { return super.mouseUp(with: event) }
        pressedChip = nil
        let p = convert(event.locationInWindow, from: nil)
        if chip(at: p)?.chipTag == t { openChip(at: p) }
    }

    /// Paste (the context menu's, Edit ▸ Paste) is available with only a picture (or image files) on the pasteboard: the
    /// text view alone finds nothing to paste there and greys it out, though paste() would attach it.
    private func picturePasteable(_ action: Selector?) -> Bool {
        action == #selector(NSText.paste(_:)) && pasteImages != nil && QCImages.found(in: pasteboard, forPaste: true) != nil
    }
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        picturePasteable(item.action) || super.validateUserInterfaceItem(item)
    }
    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        picturePasteable(item.action) || super.validateMenuItem(item)
    }
    /// Whether the chat takes this drag as images: it carries pictures or image files, and isn't the field's own (text
    /// with a picture of it, or only non-image files, whose paths the field inserts). Decided once per drag: the files are
    /// looked at, which would be much for every move of the pointer.
    private var decided: (seq: Int, change: Int, images: Bool)?
    private func takesImages(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard, seq = sender.draggingSequenceNumber
        if let d = decided, d.seq == seq, d.change == pb.changeCount { return d.images }
        let images = QCImages.isImageDrag(pb) && !QCImages.fieldKeepsDrop(pb)
        decided = (seq, pb.changeCount, images)
        return images
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard takesImages(sender) else { return super.draggingEntered(sender) }
        dragImages?(true)
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        takesImages(sender) ? .copy : super.draggingUpdated(sender)
    }
    override func draggingExited(_ sender: NSDraggingInfo?) {
        dragImages?(false)
        super.draggingExited(sender)
    }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        takesImages(sender) ? true : super.prepareForDragOperation(sender)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard takesImages(sender) else {
            droppingText = true; defer { droppingText = false }
            return super.performDragOperation(sender)
        }
        dragImages?(false)
        return dropImages?(sender.draggingPasteboard) ?? false
    }
    override func draggingEnded(_ sender: NSDraggingInfo) {
        dragImages?(false)
        super.draggingEnded(sender)
    }
    /// Called with whether Caps Lock is on, when it changes and when the field takes the keyboard.
    var onCaps: ((Bool) -> Void)?
    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        onCaps?(event.modifierFlags.contains(.capsLock))
    }
    override func becomeFirstResponder() -> Bool {
        needsDisplay = true
        let ok = super.becomeFirstResponder()
        onCaps?(NSEvent.modifierFlags.contains(.capsLock))
        return ok
    }

    // The keyboard follows the field when SwiftUI replaces it (chat ⇄ bar, e.g. the first keystroke after a chat ended):
    // the field that goes, if it has the keyboard, leaves the window with nothing focused, and the field that comes takes
    // it, with the caret after its text. So the next keystroke, however quick, lands in the new field.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil, let w = window, w.firstResponder === self {
            // SwiftUI puts the new field in before it takes the old one out: hand the keyboard straight to it
            var next: QCTextView?
            func find(_ v: NSView) { if next == nil { if let t = v as? QCTextView, t !== self { next = t } else { v.subviews.forEach(find) } } }
            if let content = w.contentView { find(content) }
            if let next {
                w.makeFirstResponder(next)
                next.setSelectedRange(NSRange(location: (next.string as NSString).length, length: 0))
            } else {
                w.makeFirstResponder(nil)       // the field that comes takes it (viewDidMoveToWindow)
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let w = window else { return }
        let fr = w.firstResponder
        let free = fr == nil || fr === w || ((fr as? NSView).map { $0.window !== w } ?? false)
        if free, w.isKeyWindow || w is QuickChatPanel && w.isVisible {
            w.makeFirstResponder(self)
            setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
        }
    }
}

// MARK: - A picture of it, for checking (`--render-quick-chat OUT.png STATE`)

/// A picture's busy backdrop: lines of dark text on a light page, as a browser window behind the panel would be.
private struct QCBusyBackdrop: View {
    var body: some View {
        let words = "that the site loaded fine on the second try, and the left column showed every result as expected. "
        VStack(alignment: .leading, spacing: 3) {
            ForEach(0..<60, id: \.self) { i in
                Text(String(repeating: words, count: 3)).font(.system(size: i % 7 == 0 ? 15 : 12, weight: i % 7 == 0 ? .bold : .regular))
                    .foregroundColor(i % 5 == 0 ? Color(red: 0.1, green: 0.3, blue: 0.8) : .black).lineLimit(1).fixedSize()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
        .background(Color(white: 0.97))
    }
}

enum QuickChatRender {
    @MainActor static func write(to path: String, state: String) {
        // the profile menu can't be drawn to a picture: menu-one and menu-several write what it holds, as text
        if state.hasPrefix("menu") {
            var main = QuickChatLevel(); main.week = 67; main.weekResets = Date().addingTimeInterval(4 * 86400)
            var work = QuickChatLevel(); work.week = 12
            var spare = QuickChatLevel(); spare.week = 100; spare.weekResets = Date().addingTimeInterval(2 * 86400)
            var list: [(Profile, QuickChatLevel?)] = [(Profile(id: "main", name: "Main", folder: "~/.claude-sample"), main)]
            if state == "menu-several" {
                list += [(Profile(id: "work", name: "Work", folder: "~/.claude-work"), work),
                         (Profile(id: "spare", name: "Spare", folder: "~/.claude-spare"), spare),
                         (Profile(id: "lab", name: "Lab", folder: "~/.claude-lab"), nil)]
            }
            let menu = QCMenu.profiles(list, on: "main", address: { $0.id == "main" ? "ultra-1@example.com" : nil }, pick: { _ in }, add: {})
            let lines = menu.items.map { i -> String in
                if i.isSeparatorItem { return "———" }
                var sub = ""
                if #available(macOS 15, *) { sub = i.subtitle.map { "  /  " + $0 } ?? "" }
                let title = i.attributedTitle?.string ?? i.title
                return (i.state == .on ? "✓ " : "  ") + (i.image != nil ? "● " : "") + title + sub + (i.isEnabled ? "" : "  (heading)")
            }
            try? (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
            return
        }
        // the profile menu as drawn by its rows (the menu's own window can't be drawn to a picture: its frame, heading,
        // line and Add a profile… are drawn here like it): profilemenu (at rest, the addresses blurred),
        // profilemenu-address (a click on Main's address: readable, the copy glyph beside it), profilemenu-copied
        // (just after a click on the copy glyph), profilemenu-highlight (Main highlighted, the pointer elsewhere on it)
        if state.hasPrefix("profilemenu") {
            var main = QuickChatLevel(); main.week = 35; main.weekResets = Date().addingTimeInterval(3 * 86400)
            var work = QuickChatLevel(); work.week = 12; work.weekResets = Date().addingTimeInterval(5 * 86400)
            let list: [(Profile, QuickChatLevel?)] = [(Profile(id: "main", name: "Main", folder: "~/.claude-sample"), main),
                                                     (Profile(id: "work", name: "Work", folder: "~/.claude-work"), work)]
            let mails = ["main": "ultra-1@example.com", "work": "kim.sample@example.org"]
            // profilemenu-accounts: with each profile's standby accounts and Add an account… (Main two standby accounts, Work
            // none); -lit: the first standby row highlighted (the address still blurred, Switch…); -clicked: the same after a click on
            // its address (readable); -waiting: a switch waited for on Main
            // (its rows dimmed) and the waiting note hidden (the row that brings it back)
            let accounts = state.contains("accounts")
            let standbyOf: [String: [KnownAccount]] = ["main": [KnownAccount(uuid: "u2", email: "alex.studio@example.com"),
                                                               KnownAccount(uuid: "u3", email: "alex.old@example.org")]]
            let menu = QCMenu.profiles(list, on: "main", address: { mails[$0.id] }, settings: (name: "Main", open: {}),
                                       standby: { standbyOf[$0.id] ?? [] }, switching: { _ in state.contains("waiting") },
                                       switchTo: accounts ? { _, _ in } : nil, addAccount: accounts ? { _ in } : nil,
                                       showWaiting: state.contains("waiting") ? {} : nil, pick: { _ in }, add: {})
            final class Flipped: NSView { override var isFlipped: Bool { true } }
            // fresh rows like the menu's (a view an item holds stays the item's)
            let rows = menu.items.compactMap { $0.view as? QCProfileMenuRow }
                .map { QCProfileMenuRow(title: $0.title, detail: $0.detail, dot: $0.dot, on: $0.on, address: $0.address, pick: {}) }
            var nextRow = rows.makeIterator()
            let w = max(220, menu.items.compactMap(\.view).map(\.frame.width).max() ?? 0)
            let page = Flipped(frame: NSRect(x: 0, y: 0, width: w + 40, height: 400))
            page.appearance = NSAppearance(named: .darkAqua)
            page.wantsLayer = true
            page.layer?.backgroundColor = NSColor(white: 0.1, alpha: 1).cgColor
            let box = Flipped(frame: NSRect(x: 20, y: 20, width: w, height: 0))
            box.autoresizesSubviews = false; page.autoresizesSubviews = false      // sized after its rows are placed
            box.wantsLayer = true
            box.layer?.backgroundColor = NSColor(srgbRed: 0.2, green: 0.2, blue: 0.19, alpha: 1).cgColor
            box.layer?.cornerRadius = 8
            box.layer?.borderWidth = 0.5
            box.layer?.borderColor = NSColor(white: 1, alpha: 0.15).cgColor
            page.addSubview(box)
            var y: CGFloat = 5
            func words(_ s: String, _ font: NSFont, _ color: NSColor, x: CGFloat, attributed: NSAttributedString? = nil) {
                let l = NSTextField(labelWithString: s); l.font = font; l.textColor = color
                if let attributed { l.attributedStringValue = attributed }
                l.sizeToFit()
                l.frame.origin = NSPoint(x: x, y: y + (22 - l.frame.height) / 2); box.addSubview(l); y += 22
            }
            var standbyRows: [ClickRevealAccountRow] = []
            for it in menu.items {
                if it.view is QCProfileMenuRow, let r = nextRow.next() {
                    r.frame = NSRect(x: 0, y: y, width: w, height: QCProfileMenuRow.height); box.addSubview(r); y += QCProfileMenuRow.height
                } else if let s = it.view as? ClickRevealAccountRow {
                    // a standby row, fresh like the profile rows (a view an item holds is kept in place by the item)
                    let c = ClickRevealAccountRow(row: s.row, columns: s.columns, addressFont: s.addressFont, counter: QCProfileMenuRow.hoverCount, pick: {})
                    c.frame = NSRect(x: 0, y: y, width: w, height: c.inner.height); box.addSubview(c); y += c.inner.height
                    standbyRows.append(c)
                } else if let s = it.view as? MenuAccountRowView {
                    // Add an account…
                    let c = MenuAccountRowView(row: s.row, columns: s.columns, addressFont: s.addressFont, pick: {})
                    c.frame = NSRect(x: 0, y: y, width: w, height: c.height); box.addSubview(c); y += c.height
                } else if it.isSeparatorItem {
                    let line = NSBox(frame: NSRect(x: 14, y: y + 5, width: w - 28, height: 1)); line.boxType = .separator; box.addSubview(line); y += 11
                } else if !it.isEnabled || it.title == "Profile" {
                    words(it.title, .systemFont(ofSize: 11, weight: .semibold), .secondaryLabelColor, x: 14)
                } else {
                    words(it.title, NSFont.menuFont(ofSize: 0), .labelColor, x: QCProfileMenuRow.textX, attributed: it.attributedTitle)
                }
            }
            if state.contains("lit") || state.contains("clicked") { standbyRows.first?.litStandIn = true }
            if state.contains("clicked"), let s = standbyRows.first { s.click(at: NSPoint(x: s.addressRect.midX, y: s.addressRect.midY)) }
            box.frame.size.height = y + 5
            page.frame.size.height = y + 50
            if let r = rows.first {
                // (a click on the address shows it; the pointer on it shows nothing)
                if state.contains("address") { r.press(at: NSPoint(x: r.addressRect.midX, y: r.addressRect.midY)) }
                if state.contains("copied") { r.hover(at: NSPoint(x: r.copyRect.midX, y: r.copyRect.midY)); r.showCopiedForPicture() }
                if state.contains("highlight") { r.highlighted = true; r.hover(at: NSPoint(x: QCProfileMenuRow.textX + 4, y: 20)) }
            }
            page.layoutSubtreeIfNeeded()
            if let rep = page.bitmapImageRepForCachingDisplay(in: page.bounds) {
                page.cacheDisplay(in: page.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            return
        }
        // the keys list alone, on each of its pages: keys-model (the first page, as it first opens), keys-move, keys-write
        if state.hasPrefix("keys-") {
            QCKeys.shared.page = state == "keys-move" ? .move : state == "keys-write" ? .write : .modelWindow
            let v = QCKeysView(opener: "⌃⇧Space").fixedSize().padding(20).background(Color(white: 0.1)).environment(\.colorScheme, .dark)
                .environment(\.qcRendering, true)          // a picture has no pointer (and draws no AppKit marker)
            let r = ImageRenderer(content: v)
            r.scale = 3
            if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            return
        }
        // the bar's usage indicator alone on the bar's fill, twice the size of the other pictures: indicator-5h (the
        // 5-hour window higher), indicator-wk (the week higher), indicator-no5h (no 5-hour number yet), indicator-full
        if state.hasPrefix("indicator-") {
            var l = QuickChatLevel(); l.week = 21; l.weekResets = Date().addingTimeInterval(3 * 86400)
            switch state {
            case "indicator-5h": l.fiveHour = 78; l.fiveHourResets = Date().addingTimeInterval(7200)
            case "indicator-wk": l.fiveHour = 30; l.fiveHourResets = Date().addingTimeInterval(7200); l.week = 85
            case "indicator-full": l.fiveHour = 100; l.fiveHourResets = Date().addingTimeInterval(7200); l.week = 64
            default: break
            }
            let v = QCUsageView(level: l).padding(.horizontal, 12).padding(.vertical, 4).background(QCBar.fill)
                .environment(\.qcRendering, true).environment(\.colorScheme, .dark)
            let r = ImageRenderer(content: v)
            r.scale = 4
            if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            return
        }
        let m = QuickChatModel()
        var target = QuickChatTarget(Profile(id: "main", name: "Main", folder: "~/.claude-sample"))
        target.email = "ultra-1@example.com"
        m.target = target
        m.knownModels[.haiku] = "Haiku 5.5"
        // Claude Code's list as an account with all four families gives it: each by name alone, the version in its
        // description (models3: no Fable; models2: Haiku and Sonnet)
        let efforts = ["low", "medium", "high", "xhigh", "max"]
        var list: [QuickChatModelEntry] = [
            .init(value: "haiku", displayName: "Haiku", description: "Haiku 5.5 · Fastest for quick answers", efforts: ["low", "medium", "high"]),
            .init(value: "sonnet", displayName: "Sonnet", description: "Sonnet 5.5 · Efficient for routine tasks", efforts: Array(efforts.prefix(4))),
            .init(value: "opus", displayName: "Opus", description: "Opus 5.5 · Best for everyday, complex tasks", efforts: efforts),
            .init(value: "claude-fable-5-1[1m]", displayName: "Fable", description: "Fable 5.1 · Most capable", efforts: efforts),
        ]
        if state.hasPrefix("models3") { list.removeLast() }
        if state.hasPrefix("models2") { list.removeLast(2) }
        ModelCatalog.shared.set(list, profile: target.profileID, account: AccountBook.processAccount(target.account))
        var level = QuickChatLevel()
        level.week = 62; level.weekResets = Date().addingTimeInterval(3 * 86400)
        m.level = level
        let q1 = "How do I find which process is using port 3000 on macOS?"
        let a1 = "Use `lsof`:\n```zsh\nlsof -nP -iTCP:3000 -sTCP:LISTEN\n```\nThe **PID** column is the process. Stop it with `kill <PID>`.\n- `-nP` keeps addresses and ports as numbers, which is faster.\n- `-sTCP:LISTEN` shows only the server, not its clients."
        var t1 = QuickChatTurn(question: q1, answer: a1, model: "Haiku 5.5"); t1.phase = .done; t1.seconds = 2.4
        switch state {
        case "typing": m.field = q1
        // attached images: two thumbnails over the field (images, images-note: with a line about what was left out),
        // one alone with no text (images-one), and a sent message with its images in the chat (images-chat, images-chat-alone)
        case "images", "images-note", "images-one", "images-chat", "images-chat-alone":
            func sample(_ r: Double, _ g: Double, _ b: Double, _ w: Int, _ h: Int) -> QCImage? {
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                      let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
                NSGradient(colors: [NSColor(deviceRed: r, green: g, blue: b, alpha: 1), NSColor(deviceRed: b, green: r, blue: g, alpha: 1)])?
                    .draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: 35)
                NSColor.white.withAlphaComponent(0.85).setFill()
                NSBezierPath(roundedRect: NSRect(x: w / 8, y: h / 2, width: w * 3 / 4, height: h / 6), xRadius: 6, yRadius: 6).fill()
                NSGraphicsContext.restoreGraphicsState()
                guard let png = rep.representation(using: .png, properties: [:]), case .success(let img) = QCImages.prepare(png) else { return nil }
                return img
            }
            let shots = [sample(0.85, 0.45, 0.30, 1600, 1000), sample(0.25, 0.55, 0.85, 900, 900)].compactMap { $0 }
            switch state {
            case "images": m.images = shots; m.field = "What is different between these two?"
            case "images-note": m.images = shots; m.imageNote = QCAttach.note(unsupported: [".docx"])
            case "images-one": m.images = Array(shots.prefix(1))
            case "images-chat":
                var t = QuickChatTurn(question: "What is different between these two?", images: shots, answer: "The second one is cooler: its blues replace the first one's oranges. The layout is the same.", model: "Haiku 5.5")
                t.phase = .done; t.seconds = 2.1; m.turns = [t]; m.images = Array(shots.prefix(1))
            default:
                var t = QuickChatTurn(question: "", images: shots, answer: "Two gradients, one warm and one cool, each with a white label bar.", model: "Haiku 5.5")
                t.phase = .done; t.seconds = 1.8; m.turns = [t]
            }
        // attached files (sample data): a PDF, a CSV and a text file as chips over the field (files; files-note: with a line
        // about what was refused; files-mixed: pictures among them; files-long: names that don't fit; files-five: the
        // most a message takes), and a sent message with them in the chat (files-chat, files-only-chat)
        case "files", "files-note", "files-mixed", "files-long", "files-five", "files-chat", "files-only-chat":
            func pdf(_ pages: Int, _ name: String) -> QCFile? {
                let doc = PDFDocument()
                for i in 0..<pages {
                    let img = NSImage(size: NSSize(width: 200, height: 260), flipped: false) { r in
                        NSColor.white.setFill(); r.fill()
                        NSString(string: "Sample invoice \(42 + i)").draw(at: NSPoint(x: 20, y: 120), withAttributes: [.font: NSFont.systemFont(ofSize: 18)])
                        return true
                    }
                    if let page = PDFPage(image: img) { doc.insert(page, at: i) }
                }
                guard let data = doc.dataRepresentation(), case .success(let f) = QCFiles.pdf(data, name: name) else { return nil }
                return f
            }
            func text(_ s: String, _ name: String) -> QCFile? {
                guard case .success(let f) = QCFiles.text(Data(s.utf8), name: name) else { return nil }
                return f
            }
            let invoice = pdf(12, "Sample invoice 42.pdf"), sheet = text("a,b\n1,2\n3,4\n", "sample.csv")
            let notes = text(String(repeating: "A line of sample notes.\n", count: 120), "notes.md")
            let chips = [invoice, sheet, notes].compactMap { $0 }
            for (i, c) in chips.enumerated() { c.order = i }
            switch state {
            case "files": m.files = Array(chips.prefix(2)); m.field = "What is in these two files?"
            case "files-note":
                m.files = Array(chips.prefix(1))
                m.imageNote = QCAttach.note(unsupported: [".docx", ".zip"], refusals: [.tooLong("Annual report 2025 final.pdf", pages: 140, limit: 100)], files: true)
            case "files-mixed":
                func shot() -> QCImage? {
                    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600, pixelsHigh: 400, bitsPerSample: 8, samplesPerPixel: 4,
                                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                          let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
                    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
                    NSGradient(colors: [NSColor(deviceRed: 0.85, green: 0.45, blue: 0.3, alpha: 1), NSColor(deviceRed: 0.3, green: 0.85, blue: 0.45, alpha: 1)])?
                        .draw(in: NSRect(x: 0, y: 0, width: 600, height: 400), angle: 35)
                    NSGraphicsContext.restoreGraphicsState()
                    guard let png = rep.representation(using: .png, properties: [:]), case .success(let img) = QCImages.prepare(png) else { return nil }
                    return img
                }
                // the invoice first, then the picture, then the sheet: the row follows the order they came in
                let picture = shot()
                picture?.order = 1
                chips[0].order = 0; chips[1].order = 2
                m.images = [picture].compactMap { $0 }; m.files = Array(chips.prefix(2)); m.field = "Compare the picture with the invoice."
            case "files-long":
                let long = text("sample\n", "A very long file name for a quarterly report that goes on and on.txt")
                let long2 = pdf(3, "Quarterly-financial-statements-2025-final-reviewed.pdf")
                m.files = [long, long2, sheet].compactMap { $0 }
                for (i, f) in m.files.enumerated() { f.order = i }
            case "files-five":
                let more = (1...5).compactMap { text("x\n", "file-\($0)-with-a-longer-name.txt") }
                m.files = more
                for (i, f) in m.files.enumerated() { f.order = i }
            case "files-chat":
                var t = QuickChatTurn(question: "What is in these two files? One line each.", files: Array(chips.prefix(2)),
                                      answer: "- **Sample invoice 42.pdf:** a 12-page sample invoice.\n- **sample.csv:** a table with columns a and b and two rows of numbers.", model: "Haiku 5.5")
                t.phase = .done; t.seconds = 2.6; m.turns = [t]; m.files = Array(chips.suffix(1))
            default:
                var t = QuickChatTurn(question: "", files: Array(chips.prefix(2)), answer: "A sample invoice (12 pages) and a small table with two columns.", model: "Haiku 5.5")
                t.phase = .done; t.seconds = 2.0; m.turns = [t]
            }
        // the bar's usage indicator: the 5-hour window higher, the week higher, the 5-hour window full
        case "usage-5h": level.fiveHour = 78; level.fiveHourResets = Date().addingTimeInterval(2 * 3600); level.week = 20; m.level = level
        case "usage-wk": level.fiveHour = 30; level.fiveHourResets = Date().addingTimeInterval(2 * 3600); level.week = 85; m.level = level
        case "usage-full": level.fiveHour = 100; level.fiveHourResets = Date().addingTimeInterval(2 * 3600); level.week = 64; m.level = level
        case "usage-no5h": level.week = 21; m.level = level           // no 5-hour number yet: its track an outline
        // the mic button: dictating (mic.fill in clay), dictation-starting (a paler still mic, until macOS says it listens),
        // dictation-off (macOS has Dictation off: the one line)
        case "dictating": m.dictation = .on; m.field = "How do I find which process"
        case "dictation-starting": m.dictation = .starting; m.field = "How do I find which process"
        case "dictation-off": m.dictationNote = QCDictation.offWords
        case "notinstalled": m.field = q1; m.barProblem = .notInstalled
        // the camera key without Screen Recording permission: in the bar, and over the field of a chat window
        case "noscreenaccess": m.screenAccessNote = true
        case "noscreenaccess-chat": m.turns = [t1]; m.screenAccessNote = true
        case "noscreenaccess-profile": m.barProblem = .noProfile; m.screenAccessNote = true          // beside another notice
        case "noscreenaccess-stillrefused": m.screenAccessNote = true; m.screenAccessLine = .stillRefused  // after Verify found it refused
        case "noscreenaccess-onreopen": m.screenAccessNote = true; m.screenAccessLine = .onButReopen      // a capture worked, preflight says no
        case "noscreenaccess-reopenchat": m.turns = [t1]; m.screenAccessNote = true; m.screenAccessLine = .stillRefused  // Reopen would close this chat
        case "noscreenaccess-reopenfailed": m.screenAccessNote = true; m.screenAccessLine = .reopenFailed
        case "noscreenaccess-checking": m.screenAccessNote = true; m.verifyingScreenAccess = true
        case "noscreenaccess-reopening": m.screenAccessNote = true; m.screenAccessLine = .stillRefused; m.reopening = true
        case "noscreenaccess-on": m.say(QCScreenshot.onWords)                                        // after Verify found it on
        case "streaming": var t = t1; t.answer = String(a1.prefix(90)); t.phase = .streaming; m.turns = [t]
        case "reading": var t = t1; t.answer = "I'll open the page."; t.phase = .streaming; t.activity = "Reading example.com…"; m.turns = [t]
        case "searching": var t = t1; t.answer = ""; t.phase = .waiting; t.activity = "Searching the web for “swift concurrency actors”…"; m.turns = [t]
        case "answer": m.turns = [t1]
        // an html block's page in place (page), a tall one scrolled inside its block (page-tall), a ```html code block
        // (page-code), and a page that went out of view and came back, drawn by its still picture (page-still)
        case "page", "page-tall", "page-code", "page-still": m.turns = QCInlinePageSamples.turns(state)
        case _ where state.hasPrefix("table"): m.turns = [QCTableRender.turn(state)]       // TableView.swift
        case "copied": m.turns = [t1]; m.copied = t1.id          // after ⌘⇧C or a click on Copy: the tick and "Copied"
        case "failed": var t = t1; t.answer = String(a1.prefix(60)); t.phase = .failed
            t.problem = .stopped(detail: "claude exited with code 1: API Error: Connection error."); m.turns = [t]
        case "notsigned": var t = QuickChatTurn(question: q1); t.phase = .failed; t.problem = .notSignedIn(profile: "Main", id: "main"); m.turns = [t]
        case "thinking", "short", "haiku", "tint-fable", "tint-extra", "tint-max", "tint-fablemax", "models3", "models2", "keys",
             "keys-model", "keys-move", "keys-write",
             "nav-rest", "nav-lit", "nav-open", "nav-new", "nav-new-open", "answer-start",
             _ where state.hasPrefix("hover-"):
            var t2 = QuickChatTurn(question: "And only the PID, for a script?",
                                   answer: "Add `-t`, which prints bare PIDs:\n```zsh\nkill $(lsof -t -iTCP:3000 -sTCP:LISTEN)\n```",
                                   thinking: "They want only the PIDs.", model: "Sonnet 5.5", thinkingTitle: "High")
            t2.phase = .done; t2.seconds = 7.8; t2.thinkingSeconds = 5
            m.choice = .sonnet; m.knownModels[.sonnet] = "Sonnet 5.5"; m.thinking = .high; m.turns = [t1, t2]
            // the model and thinking controls: which family and level each picture shows (hover-…: the pointer on a bar)
            switch state {
            case "haiku": m.choice = .haiku; m.thinking = .medium       // Haiku takes Low to High: Extra and Max are faint
            case "tint-fable": m.choice = .fable; m.thinking = .high
            case "tint-extra", "models3": m.choice = .opus; m.thinking = .xhigh
            case "tint-max": m.choice = .opus; m.thinking = .max
            case "tint-fablemax": m.choice = .fable; m.thinking = .max
            case "models2": m.choice = .sonnet; m.thinking = .medium
            case _ where state.hasPrefix("hover-"): m.choice = .opus; m.thinking = .high
            // the edge handles, with the view scrolled up inside the second answer (nav-rest: both handles at rest; nav-lit: the
            // pointer on each; nav-open: both stacks open; nav-new: text arrived below, the right handle in the accent;
            // nav-new-open: and its stack open) and an answer's footer with ⤒ (answer-start)
            case "nav-rest", "nav-lit", "nav-open", "nav-new", "nav-new-open":
                let fresh = state.hasPrefix("nav-new")
                // a long second answer, its footer below the picture's bottom edge (qcFooterBelow): the view is inside it
                m.turns[1].answer += "\n\nA few more notes:\n- `-t` prints nothing else, so `kill` gets a clean list.\n- Without `-t` the first line is a header.\n- Add `-a` to `lsof` to AND the filters together.\n- Use `sudo` when the process belongs to another user."
                m.scroll.showForPicture(atBottom: false, newBelow: fresh, canPrevious: true, canNext: true, answersAbove: [t2.id], pair: t2.id)
                m.scroll.left.showForPicture(lit: state == "nav-lit", expanded: state == "nav-open")
                m.scroll.right.showForPicture(lit: state == "nav-lit", expanded: state == "nav-open" || state == "nav-new-open")
            case "answer-start":
                m.scroll.showForPicture(atBottom: true, newBelow: false, answersAbove: [t2.id])
            default: break
            }
        case "full":
            m.field = q1
            level.week = 100; level.weekResets = Date().addingTimeInterval(26 * 3600); m.level = level
            m.offer = QuickChatOffer(profileID: "work", name: "Work", used: 18)
        case "full-5h":
            // the 5-hour window full, the week with room (53%): the notice names the 5-hour limit, as the header does
            level.week = 53; level.weekResets = Date().addingTimeInterval(3 * 86400)
            level.fiveHour = 100; level.fiveHourResets = Date().addingTimeInterval(2 * 3600); m.level = level
            var t = QuickChatTurn(question: "hi"); t.phase = .failed; t.problem = .limitFull; m.turns = [t]
            m.offer = QuickChatOffer(profileID: "work", name: "Work", used: 18)
        case "ended-reopen":
            // the operator's stale chat (a refused "hi", the idle end) and then the shortcut: what the open shows
            level.fiveHour = 100; level.fiveHourResets = Date().addingTimeInterval(2 * 3600); m.level = level
            var t = QuickChatTurn(question: "hi"); t.phase = .failed; t.problem = .limitFull; m.turns = [t]; m.ended = .idle
            m.leaveEnded()
            level.fiveHour = 20; m.level = level          // the open asked for the limits anew: room again
        case "full-wk":
            level.week = 100; level.weekResets = Date().addingTimeInterval(3 * 86400)
            level.fiveHour = 12; level.fiveHourResets = Date().addingTimeInterval(2 * 3600); m.level = level
            var t = QuickChatTurn(question: "hi"); t.phase = .failed; t.problem = .limitFull; m.turns = [t]
        case "switch", "switching", "switching-hidden", "switching-stale", "wrong", "wrong-also", "timedout", "declined", "unverified":
            // a full week, with the profile's standby account offered besides Ask on …
            m.field = q1
            level.week = 100; level.weekResets = Date().addingTimeInterval(26 * 3600); m.level = level
            m.offer = QuickChatOffer(profileID: "work", name: "Work", used: 18)
            m.switchOffer = QuickChatSwitchOffer(key: AccountKey(account: "u2"), email: "ultra-2@example.com")
            let goal = SwitchGoal(profileID: "main", profileName: "Main", folder: "~/.claude", wantedKey: AccountKey(account: "u2"),
                                  wantedEmail: "ultra-2@example.com", fromKey: AccountKey(account: "u1"), fromEmail: "ultra-1@example.com", origin: .chat)
            func ended(_ r: SwitchEndReason) -> QuickChatSwitchNotice { .ended(SwitchEnded(goal: goal, reason: r)) }
            if state == "switching" { m.switchNotice = .waiting(wanted: "ultra-2@example.com") }
            // the note hidden by its ×: the picker's lamp is the waiting one, the sign-in goes on
            if state == "switching-hidden" { m.switchNotice = .waiting(wanted: "ultra-2@example.com"); m.hideSwitchNote() }
            // the last switch's line ("Main is on … now.") was still there when a new one began: it goes at once
            if state == "switching-stale" {
                m.accountNote = .isOn("Main", address: "ultra-1@example.com")
                m.update(target: m.target, level: m.level, offer: m.offer, switchOffer: m.switchOffer,
                         notice: .waiting(wanted: "ultra-2@example.com"))
            }
            if state == "wrong" { m.switchNotice = ended(.wrongAccount(signedIn: "ultra-3@example.com", alsoOn: nil)) }
            if state == "wrong-also" { m.switchNotice = ended(.wrongAccount(signedIn: "ultra-3@example.com", alsoOn: "Work")) }
            if state == "timedout" { m.switchNotice = ended(.timedOut) }
            if state == "declined" { m.switchNotice = ended(.declined) }
            if state == "unverified" { m.switchNotice = ended(.unverified) }
        case "switched":
            // after a switch: a new chat on the same profile, the typed question sent, one line on where it is
            var t = QuickChatTurn(question: q1); t.phase = .waiting
            target.email = "ultra-2@example.com"; m.target = target
            m.level = nil
            m.accountNote = .isOn("Main", address: "ultra-2@example.com")
            m.turns = [t]
        case "ended-idle": m.turns = [t1]; m.ended = .idle
        case "ended-stopped": var t = t1; t.answer = String(a1.prefix(60)); t.phase = .stopped; m.turns = [t]; m.ended = .stopped
        case "ended-failed": var t = t1; t.answer = String(a1.prefix(60)); t.phase = .failed
            t.problem = .stopped(detail: "claude exited with code 1: API Error: Connection error."); m.turns = [t]; m.ended = .failed
        case "ended-closed": m.turns = [t1]; m.ended = .closed
        case "level95": level.week = 96; m.level = level; m.turns = [t1]
        default: break
        }
        // the chat's top line alone, at a width (QC_RENDER_WIDTH, 520): header, header-nosession (no 5-hour number
        // reported), header-full, each also with -hover-meter (the pointer on the meters: their card), -hover-new,
        // -hover-close (the pointer on a corner button) or -press-new, -press-close (pressing one)
        if state.hasPrefix("header") {
            var l = QuickChatLevel()
            l.week = 58; l.weekResets = Date().addingTimeInterval(3 * 86400)
            if !state.contains("nosession") { l.fiveHour = 41; l.fiveHourResets = Date().addingTimeInterval(2 * 3600 + 600) }
            if state.contains("full") { l.week = 100; l.weekResets = Date().addingTimeInterval(26 * 3600) }
            m.level = l
            let width = ProcessInfo.processInfo.environment["QC_RENDER_WIDTH"].flatMap { Double($0) }.map { CGFloat($0) } ?? QuickChatRoot.width
            let header = QCHeader(model: m).environment(\.qcRendering, true).environment(\.qcHover, state.contains("hover-meter"))
                .environment(\.qcCornerHover, ["hover-new", "hover-close", "press-new", "press-close"].first { state.contains($0) })
                .frame(width: width).background(QCColor.window).padding(.bottom, 80)       // room for the meters' card under it
                .environment(\.colorScheme, .dark).padding(20).background(Color(white: 0.1))
            let r = ImageRenderer(content: header)
            r.scale = 2
            if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            return
        }
        // the panel gives the root its size: the first width, and for the chat the first height (bar-tall: a bar dragged
        // taller, 72 pt above its content's; short: the smallest window); QC_RENDER_WIDTH and QC_RENDER_HEIGHT set others
        let env = ProcessInfo.processInfo.environment
        let width = env["QC_RENDER_WIDTH"].flatMap { Double($0) }.map { CGFloat($0) } ?? QuickChatRoot.width
        let height = env["QC_RENDER_HEIGHT"].flatMap { Double($0) }.map { CGFloat($0) }
            ?? (state == "short" ? QuickChatRoot.minWindowHeight : QuickChatRoot.windowHeight)
        // hover-m2: the pointer on the model's third bar; hover-t0: on thinking's Off
        // keys: the list on its first page; keys-model, keys-move, keys-write: each page
        if state.hasPrefix("keys") {
            QCKeys.shared.page = state == "keys-move" ? .move : state == "keys-write" ? .write : .modelWindow
        }
        let stepHover: String? = state.hasPrefix("keys") ? "keys" : state.hasPrefix("hover-") ? String(state.dropFirst("hover-".count)) : nil
        // QC_RENDER_BUSY=1: over a busy page of text instead of a plain grey, to show nothing of it comes through the card
        let busy = env["QC_RENDER_BUSY"] == "1"
        let view = QuickChatRoot(model: m).environment(\.qcRendering, true).environment(\.qcStepHover, stepHover)
            .environment(\.qcFooterBelow, state.hasPrefix("nav-"))
            .frame(width: width, height: m.isWindow ? height : state == "bar-tall" ? 170 : nil)
            .padding(30).background(busy ? AnyView(QCBusyBackdrop()) : AnyView(Color(white: 0.1)))
        if state.hasPrefix("page") {
            // a picture can't draw a web view: a first pass lays the pages out (their widths), then each is loaded off screen
            // and photographed, as on leaving view, and the picture draws those
            _ = ImageRenderer(content: view).nsImage
            QCInlinePageSamples.prime(state, cap: QCInlinePageLayout.cap(panelHeight: height))
        }
        let r = ImageRenderer(content: view)
        r.scale = 2
        if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}
