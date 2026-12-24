// The UI module (Modules/quick_ui): the quick chat's bar and chat window, in Claude's own dark colours rather than cl_audit's front
// panel: it should feel like Claude. The bar is a field over one row of controls; the first message turns it into a chat window: the
// account line on top, the chat, and the field box at the bottom, all on one 10 pt outer gap (QCSpace). Answers are Markdown in the
// system font, code blocks have Copy, and the last answer says which model gave it. The profile is a picker that opens a menu; the model
// and thinking are bars picked directly (QCStepControl). The root reads the app's value once each time it is drawn (ChatValue.swift).

import SwiftUI

/// Whether the picture viewer's lightbox is up: the chat's own content (the bar's card, the chat) is then hidden under it, so the strip
/// and the surface's rounded corners are clear (QuickChatRoot). Its own object, so the root is not redrawn for every zoom step.
public final class QCLightboxState: ObservableObject {
    @Published public var up = false
    public init() {}
}

/// The panel is as wide as the user made it (the bar and the chat share the width). Both modes fill the panel: the chat's
/// answers scroll inside it, the bar's field takes any height above its own (the bar's least height is its content's, which
/// the hosting view reports as its intrinsic height: QuickChat.fit). The card fills the panel, so macOS's own resize zones
/// (QuickChatPanel) lie on its visible edges; the panel's transparent title bar is no safe area.
public struct QuickChatRoot: View {
    public static let width: CGFloat = 520            // the first width of the card
    public static let windowHeight: CGFloat = 580     // the chat's first height
    public static let minWidth: CGFloat = 320         // the key row fits on one line from here (QCControls narrows: dot, letters, bars)
    // header, a line of chat and the field at one line; a taller field asks for more (220 with the 40 pt header it had)
    public static let minWindowHeight: CGFloat = 180 + QCSpace.header
    public static let margin: CGFloat = 0             // none: the card's edges are the window's, where macOS's resize zones are
    @ObservedObject private var live: QCLive<QCChatValue>
    @ObservedObject private var lightbox: QCLightboxState
    let parts: QCChatParts
    @Environment(\.qcRendering) private var rendering

    public init(live: QCLive<QCChatValue>, parts: QCChatParts) {
        self.live = live; self.parts = parts; lightbox = parts.lightbox
    }

    public var body: some View {
        let chat = live.value
        Group {
            if chat.isWindow { QCWindow(chat: chat, parts: parts) } else { QCBar(chat: chat, parts: parts) }
        }
        .frame(minWidth: Self.minWidth, maxWidth: .infinity,
               minHeight: chat.isWindow ? Self.minWindowHeight : nil, maxHeight: .infinity, alignment: .top)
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

extension WaitingSectionView {
    /// "Waiting on you" for the chat and the bar, wired the same in both. `listHeight`: nil, the list takes all the room it is given (the
    /// chat); else its height.
    init(chat: QCChatValue, act: QCChatActions, listHeight: CGFloat?, state: WaitingListState = WaitingListState(), onExpandedChange: @escaping (Bool) -> Void) {
        self.init(strip: chat.waitingStrip, rows: chat.waitingRows, state: state,
                  onOpen: { act(.waitingShow($0)) }, onAllow: { act(.waitingAllow($0, $1)) }, onDeny: { act(.waitingDeny($0, $1)) },
                  onAsk: { act(.waitingAsk($0)) }, onToggle: { _ in }, onShowAll: {}, onClose: { act(.focusField) }, notice: chat.waitingNotice,
                  listHeight: listHeight, onExpandedChange: onExpandedChange, onClear: { act(.waitingClear($0)) },
                  onClearAll: { act(.waitingClearAll($0)) }, onSend: { act(.waitingSend($0, $1, $2)) }, onCopy: { act(.waitingCopy($0)) })
    }
}

// MARK: - The bar

public struct QCBar: View {
    let chat: QCChatValue
    let parts: QCChatParts

    /// The open Waiting list's height on the bar: the chat's first height less its header, the strip and the field box.
    public static let waitingListHeight: CGFloat = QuickChatRoot.windowHeight - QCSpace.header - 190
    /// What the list starts as when the section appears (the checks: a click can't be sent to the panel without making this program
    /// the active app, so a check starts the list open; the app always starts it closed).
    static var listStart = WaitingListState()

    /// The least the open list is cut to on a short screen (a page of rows shows; the rest scrolls).
    public static let leastListHeight: CGFloat = 120

    /// The open list's height: as tall as it is made to be, or the height QuickChat.fit cut it to (`cap`) because the bar, with
    /// whatever else it holds (a draft's lines, a row of pictures), would not fit the screen; it scrolls. The bar itself moves up
    /// to stay on the screen (QuickChat.fit).
    static func listHeight(cap: CGFloat?) -> CGFloat {
        min(waitingListHeight, max(leastListHeight, cap ?? waitingListHeight))
    }

    public var body: some View {
        // the field box on its own: the same text size and rows as in the window, with the window's corners
        VStack(alignment: .leading, spacing: 8) {
            Group {
                switch chat.notice {
                case .problem(let p): QCProblemView(problem: p, privacy: parts.privacy)
                case .switching(let s): QCSwitchView(notice: s, privacy: parts.privacy)
                case nil: EmptyView()
                }
            }
            .padding(.bottom, 4)
            if let p = chat.screenAccess { QCProblemView(problem: p, privacy: parts.privacy).padding(.bottom, 4) }
            if let note = chat.accountNote { QCNote(words: note, privacy: parts.privacy) }
            if let note = chat.dictationNote { QCNote(text: note, privacy: parts.privacy) }
            if let note = chat.imageNote { QCNote(text: note, privacy: parts.privacy) }
            // what waits for the person: nothing waits, nothing is drawn
            if !chat.waitingRows.isEmpty || chat.waitingNotice != nil {
                WaitingSectionView(chat: chat, act: parts.act, listHeight: Self.listHeight(cap: chat.waitingCap), state: Self.listStart) { [act = parts.act] open in
                    act(.waitingOpened(open))
                }
            }
            QCAttachRow(value: chat.attached, act: parts.act)
            QCField(value: chat.field, parts: parts, placeholder: "Ask anything", size: 15, grows: true)
            if let note = chat.voiceNote { note }
            QCControls(value: chat.controls, inBar: true, parts: parts)
        }
        .padding(QCSpace.barPadding)
        .frame(maxHeight: .infinity, alignment: .top)       // a bar dragged taller gives the height to the field
        .qcDraggable()
        .background(RoundedRectangle(cornerRadius: QCSpace.corner, style: .continuous).fill(Self.fill))
        .overlay(RoundedRectangle(cornerRadius: QCSpace.corner, style: .continuous).strokeBorder(QCColor.line))
        .qcHoldLit(chat.holding, corner: QCSpace.corner)          // a key held to talk: the field's lit hairline
        .qcDropOutline(chat.dropTarget, corner: QCSpace.corner)
    }

    /// The card's fill: opaque (alpha 1), so nothing of the windows behind ever shows through.
    public static let fill = QCColor.surface
}

// MARK: - The chat window

struct QCWindow: View {
    let chat: QCChatValue
    let parts: QCChatParts
    /// How the chat scrolls (ChatScroll.swift): the app's, watched here for the floating control.
    @ObservedObject private var scroll: QCChatScroll
    /// The waiting list is open (it takes the answers' zone).
    @State private var waitingOpen = false
    @Environment(\.qcRendering) private var rendering

    init(chat: QCChatValue, parts: QCChatParts) {
        self.chat = chat; self.parts = parts; scroll = parts.scroll
    }

    private var waitingListUp: Bool { waitingOpen && !chat.waitingRows.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            QCHeader(value: chat.header, act: parts.act, targets: parts.targets).zIndex(1)         // its hover card hangs over the chat
            if !chat.waitingRows.isEmpty || chat.waitingNotice != nil {
                // open, the list takes the whole answers' zone (the conversation is hidden meanwhile, below)
                WaitingSectionView(chat: chat, act: parts.act, listHeight: nil) { waitingOpen = $0 }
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
                    .onChange(of: chat.scrollTick) { _ in scroll.contentChanged() }
                    .onChange(of: chat.followTick) { _ in scroll.jumpToLatest() }
                }
                .overlay(alignment: .top) { fade }
                .overlay { floating }
                // ⌘F: the find bar lies over the top of the answers (the window keeps its size)
                .overlay(alignment: .top) { if let find = chat.find { QCFindBar(find: find, act: parts.act) } }
                .onChange(of: chat.find != nil) { _ in scroll.refresh() }          // the bar covers the top: Copy's message in view changes
                .frame(minHeight: 44)        // a line of chat stays, whatever the window
            }
            }
            // the waiting list open: the conversation is out of sight and out of reach (it keeps its place and comes back as it was)
            .frame(height: waitingListUp ? 0 : nil).opacity(waitingListUp ? 0 : 1).clipped()
            .allowsHitTesting(!waitingListUp).accessibilityHidden(waitingListUp)
            // Dictation off in macOS: its one line, over the field box
            if let note = chat.dictationNote { QCNote(text: note, privacy: parts.privacy).padding(.horizontal, QCSpace.gap).padding(.bottom, 6) }
            if let note = chat.imageNote { QCNote(text: note, privacy: parts.privacy).padding(.horizontal, QCSpace.gap).padding(.bottom, 6) }
            // the camera key without Screen Recording permission (the window's other problems are said in the turns)
            if let p = chat.screenAccess {
                QCProblemView(problem: p, privacy: parts.privacy).padding(.horizontal, QCSpace.gap).padding(.bottom, 6)
            }
            // the field box: 10 pt from the window's sides and bottom, its text and controls 12 pt inside it
            VStack(alignment: .leading, spacing: 8) {
                QCAttachRow(value: chat.attached, act: parts.act)
                // the whole box above the picker row is the field: its padding and the gap to the row press into it
                QCField(value: chat.field, parts: parts, placeholder: "Reply…", size: 15,
                        area: EdgeInsets(top: chat.attached.isEmpty ? QCSpace.boxPadding.top : 0, leading: QCSpace.boxPadding.leading, bottom: 8, trailing: QCSpace.boxPadding.trailing))
                if let note = chat.voiceNote { note.padding(.bottom, 2) }
                QCControls(value: chat.controls, inBar: false, parts: parts)
            }
            .padding(QCSpace.boxPadding)
            .qcDraggable()
            .background(RoundedRectangle(cornerRadius: QCSpace.boxCorner, style: .continuous).fill(QCColor.surface))
            .overlay(RoundedRectangle(cornerRadius: QCSpace.boxCorner, style: .continuous).strokeBorder(QCColor.line)
                .allowsHitTesting(false))          // the outline takes no press: its edge is the field's too
            .qcHoldLit(chat.holding, corner: QCSpace.boxCorner)          // a key held to talk: the field's lit hairline
            .padding([.horizontal, .bottom], QCSpace.gap)
        }
        .frame(maxHeight: .infinity)
        .qcDraggable()
        .background(RoundedRectangle(cornerRadius: QCSpace.corner, style: .continuous).fill(Self.fill))
        .overlay(RoundedRectangle(cornerRadius: QCSpace.corner, style: .continuous).strokeBorder(QCColor.line))
        .qcDropOutline(chat.dropTarget, corner: QCSpace.corner)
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
    private var floating: some View { QCEdgeHandles(scroll: scroll, chat: chat, act: parts.act) }

    @ViewBuilder private var turns: some View {
        if let note = chat.accountNote { QCNote(words: note, privacy: parts.privacy).padding(.top, 14) }
        ForEach(Array(chat.turns.enumerated()), id: \.element.id) { i, t in
            QCTurnView(turn: t, first: i == 0 && chat.accountNote == nil, last: i == chat.turns.count - 1, copied: chat.copied == t.id, parts: parts,
                       scroll: rendering ? nil : scroll, flashing: scroll.flash == t.id, answerFlashing: scroll.flashAnswer == t.id,
                       above: scroll.answersAbove.contains(t.id))
        }
        // messages sent while an answer runs (or a limit holds the account): in the chat at once, tagged Queued (ChatQueue.swift)
        ForEach(chat.queued) { m in
            QCQueuedView(message: m, first: chat.turns.isEmpty && m.id == chat.queued.first?.id && chat.accountNote == nil, act: parts.act)
        }
        // the chat ended (idle, a crash, Stop that didn't stop): said once, under the turns that are left to read
        if let e = chat.ended { QCEndNote(text: e).padding(.top, 12) }
        switch chat.notice {
        // a switch of account under way (or gone wrong) is said under the chat, in place of the full limit's own notice
        case .switching(let s): QCSwitchView(notice: s, privacy: parts.privacy).padding(.top, 12)
        // a limit filled since the last answer: said once, under the chat, with where to ask instead
        case .problem(let p): QCProblemView(problem: p, privacy: parts.privacy).padding(.top, 12)
        case nil: EmptyView()
        }
    }
}
