// The UI module (Modules/quick_ui): "Waiting on you", in the chat and on the bar. The strip ("● 1 needs your OK · 4 finished" and a
// chevron) sits under the header (on the bar, above the field); a click on it shows the list right under it: the rows as the logic
// hands them over, five to a page with a footer ("1–5 of 7", ▲ ▼, Show all). Open, the list takes the whole answers' zone (the host
// hides the conversation meanwhile; on the bar it is `listHeight` tall) and scrolls as one. It shows what needs the person; when
// nothing does, the finished, paused and failed rows under the quiet line "Nothing needs you" (never an open list that looks empty
// while sessions wait), and Clear all only while a finished, paused or failed row is listed (it clears only those). Nothing waits: nothing is drawn. Values
// and closures only; the list remembers its own open state, its page and the opened row (WaitingListState).

import AppKit
import SwiftUI

struct WaitingSectionView: View {
    let strip: WaitingStripValue
    let rows: [WaitingRowValue]
    let onOpen: (String) -> Void
    /// Allow and Deny: the row's id and the digest of the request as the row drew it (the answer is for exactly that).
    let onAllow: (String, String?) -> Void
    let onDeny: (String, String?) -> Void
    let onAsk: (String) -> Void
    let onToggle: (String) -> Void
    let onShowAll: () -> Void
    let onClose: () -> Void
    /// One quiet line under the strip, in plain words, for what a key couldn't do ("It couldn't be sent…"); the logic clears it.
    let notice: String?
    /// How tall the open list is: nil, it takes all the room it is given (the chat: the host gives it the whole answers' zone); a number,
    /// that height (the bar: the panel grows to it).
    let listHeight: CGFloat?
    /// The list opened or closed: the chat hides the conversation while it is open.
    let onExpandedChange: (Bool) -> Void
    /// Hide one row, or every finished, paused or failed row listed, until its session does something new (never answers an ask); nil: no
    /// such key.
    let onClear: ((String) -> Void)?
    /// Hide the finished, paused and failed rows the list shows now (their ids: what the filter hides, and every ask and question, stays),
    /// until their sessions do something new.
    let onClearAll: (([String]) -> Void)?
    /// Whether ⌘ and ↩ are both still down now (a held Allow on a warned request asks it every frame); the system's own state by default.
    let chordHeld: () -> Bool
    /// A session's question: Send (the row's id, the digest of the request as the row drew it, one answer for each question; the app turns
    /// them into the session's words from the request it holds and checks them again) and Copy question (the row's text; the app writes the
    /// clipboard, never this module, and only when asked here).
    let onSend: (String, String, [WaitingAnswer]) -> Void
    let onCopy: (String) -> Void
    @State private var state: WaitingListState
    /// The latest request for the list itself to take the keyboard.
    @State private var asked = ChatFocusRequest()
    /// The list has the keyboard (the catcher is first responder): the key hints show only then.
    @State private var hasKeys = false
    @State private var link = WaitingKeyLink()
    /// The held Allow's clock (the fill runs by it).
    @State private var now = Date()
    @Environment(\.qcRendering) private var rendering

    /// `state` is the list's starting state (closed, nothing chosen); a picture starts from any.
    init(strip: WaitingStripValue, rows: [WaitingRowValue], state: WaitingListState = WaitingListState(),
                onOpen: @escaping (String) -> Void, onAllow: @escaping (String, String?) -> Void, onDeny: @escaping (String, String?) -> Void,
                onAsk: @escaping (String) -> Void, onToggle: @escaping (String) -> Void, onShowAll: @escaping () -> Void,
                onClose: @escaping () -> Void = {}, notice: String? = nil, listHeight: CGFloat? = nil,
                onExpandedChange: @escaping (Bool) -> Void = { _ in },
                onClear: ((String) -> Void)? = nil, onClearAll: (([String]) -> Void)? = nil,
                chordHeld: @escaping () -> Bool = waitingChordIsDown,
                onSend: @escaping (String, String, [WaitingAnswer]) -> Void = { _, _, _ in }, onCopy: @escaping (String) -> Void = { _ in }) {
        self.strip = strip; self.rows = rows; self.onOpen = onOpen; self.onAllow = onAllow; self.onDeny = onDeny; self.onAsk = onAsk
        self.onToggle = onToggle; self.onShowAll = onShowAll; self.onClose = onClose; self.notice = notice
        self.listHeight = listHeight; self.onExpandedChange = onExpandedChange; self.onClear = onClear; self.onClearAll = onClearAll
        self.chordHeld = chordHeld; self.onSend = onSend; self.onCopy = onCopy
        // (a picture that starts open sees the default view of these rows, as an opening click would give it)
        var start = state
        if start.open { start.seeDefault(rows) }
        _state = State(initialValue: start)
    }

    /// The open list fills the room it is given (the chat's whole answers' zone) unless the host fixed its height.
    private var fills: Bool { state.open && !rows.isEmpty && listHeight == nil && !rendering }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let text = waitingStripText(strip) {
                VStack(spacing: 0) {
                    stripButton(text)
                    if state.open { list }
                }
                .frame(maxHeight: fills ? .infinity : nil, alignment: .top)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(WaitingStyle.tint))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .background(Group {
                    if !rendering {
                        WaitingKeyCatcher(active: state.open, focus: asked, onKey: handle, onRelease: { state.hold = nil },
                                          onFocus: { f in DispatchQueue.main.async { hasKeys = f; if !f { state.hold = nil } } }, link: link)
                    }
                })
                // while ⌘↩ is held on a warned request, a clock steps it (the fill, the allow at 0.6 s, the cancel on release)
                .background(Group { if !rendering, state.hold != nil { WaitingHoldClock { tickHold($0) } } })
                .accessibilityElement(children: .contain)
            }
            if let notice, !notice.isEmpty {
                Text(notice).font(.system(size: 11.5)).foregroundColor(QCColor.muted).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(notice)
            }
        }
        .frame(maxHeight: fills ? .infinity : nil, alignment: .top)
        // (here, not on the strip: with nothing left the strip is gone, and the list must still close)
        .onChange(of: rows) { _ in
            let was = state.open
            state.reconcile(rows)
            if was && !state.open { onClose() }
        }
        .onChange(of: state.open) { onExpandedChange($0) }
        .onAppear { onExpandedChange(state.open) }
        .onDisappear { onExpandedChange(false) }
    }

    private func stripButton(_ text: (lead: String, rest: String)) -> some View {
        func toggle() {
            state.open.toggle()
            if state.open { state.opened(rows); asked.renew() } else { state.expanded = nil; state.fullShown = []; onClose() }
        }
        // the label and the chevron toggle the list; "Clear all" (open only) stands between them, in the line, so it never covers the label
        return HStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 7) {
                    // amber when something needs the person (an OK or a question), grey when sessions only wait
                    Circle().fill(strip.needYou > 0 ? WaitingStyle.attention : QCColor.muted).frame(width: 7, height: 7)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 10).frame(height: 30).frame(width: 25)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .qcControl()
            .accessibilityLabel(text.lead + text.rest)
            .accessibilityValue(state.open ? "List shown" : "List hidden")
            .accessibilityHint(state.open ? "Hides the list" : "Shows the sessions that wait for you")
            // the words of the strip are chips: each turns one kind of wait on or off in the list (a closed list opens on that kind)
            WaitingChipsView(chips: waitingChips(strip), isOn: { state.isOn($0) && state.open }, onTap: { g in
                let was = state.open
                state.toggleChip(g, rows)
                if !was { asked.renew() }
            })
            // the rest of the line toggles the list, as the label did
            Button(action: toggle) { Color.clear.frame(maxWidth: .infinity).frame(height: 30).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .qcControl()
                .accessibilityHidden(true)
            // (only while a finished, paused or failed row is listed, and it clears only those: an ask or a question, even one that
            // landed on top of the finished rows, stays)
            if state.open, let onClearAll, state.canClearAll(rows) {
                Button { onClearAll(state.clearAllIDs(rows)) } label: { Text("Clear all").padding(.horizontal, 8) }
                    .buttonStyle(WaitingKeyStyle(role: .text))
                    .fixedSize()
                    .help("Hide the finished, paused and failed sessions listed. Asks and questions stay.")
                    .accessibilityLabel("Clear all")
                    .accessibilityHint("Hides the finished, paused and failed sessions listed. Asks and questions stay.")
            }
            Button(action: toggle) {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundColor(QCColor.muted)
                    .rotationEffect(.degrees(state.open ? 180 : 0)).frame(width: 14, height: 14)
                    .padding(.horizontal, 10).frame(height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .qcControl()
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }

    private var list: some View {
        let shown = state.visible(rows)
        return VStack(spacing: 0) {
            // nothing needs the person, the finished rows show: one quiet line on top says so
            if !shown.isEmpty, let top = state.topLine(rows) { quietLine(top) }
            if shown.isEmpty {
                // rows wait, but none under the filter (a view the person emptied with the chips); a chip brings the others
                quietLine(state.emptyLine)
            } else if rendering {
                rowStack(shown)           // a picture can't draw a scroll view
            } else {
                // one scroll for the whole zone: the rows and an opened row's whole text
                ScrollViewReader { proxy in
                    ScrollView(.vertical) { rowStack(shown) }
                        .frame(maxHeight: .infinity)
                        .onChange(of: state.expanded) { id in if let id { proxy.scrollTo(id, anchor: .top) } }
                }
            }
            if state.filtered(rows).count > WaitingMetrics.pageSize { footer }
            // the keys that work now, for the chosen row (a picture shows them once a row is chosen)
            if rendering ? state.selected != nil : (hasKeys || state.fieldHasKeys) {
                let items = state.hintLine(rows, canClear: onClear != nil)
                if !items.isEmpty { WaitingHintLine(items: items) }
            }
        }
        .frame(height: rendering ? nil : listHeight, alignment: .top)
        .frame(maxHeight: rendering || listHeight != nil ? nil : .infinity, alignment: .top)
    }

    /// One quiet line of the list ("Nothing needs you", "Nothing in this view"), under a rule.
    private func quietLine(_ words: String) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(WaitingStyle.rule).frame(height: 1)
            Text(words).font(.system(size: 12)).foregroundColor(QCColor.muted)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, WaitingMetrics.rowInset).frame(height: 34)
        }
    }

    private func rowStack(_ shown: [WaitingRowValue]) -> some View {
        VStack(spacing: 0) {
            ForEach(shown) { row in
                Rectangle().fill(WaitingStyle.rule).frame(height: 1)
                WaitingRowView(
                    row: row, expanded: state.expanded == row.id, selected: state.selected == row.id,
                    actions: state.effectiveActions(row), allowEnabled: state.allowEnabled(row), fullShown: state.fullShown.contains(row.id),
                    onOpen: onOpen,
                    onAllow: { id, digest in state.clicked.insert(id); onAllow(id, digest) },
                    onDeny: { id, digest in state.clicked.insert(id); onDeny(id, digest) },
                    onAsk: onAsk,
                    onToggle: { id in state.see(rows); state.toggleExpanded(id); asked.renew(); onToggle(id) },
                    onShowFull: { id in if state.fullShown.contains(id) { state.fullShown.remove(id) } else { state.fullShown.insert(id) } },
                    onClear: onClear,
                    hints: rendering || hasKeys ? state.hints(for: row, now: now) : .none,
                    quiet: state.selected == row.id && state.expanded == row.id ? state.quiet : nil,
                    form: state.form(row.id),
                    formAnswers: (row.questions ?? []).indices.map { state.answerWords(row, question: $0) },
                    formLine: state.formLine(row), sendEnabled: state.sendEnabled(row), copyEnabled: state.canCopy(row),
                    formActions: formActions(row), onCopy: { id in copy(id) })
                .id(row.id)
            }
        }
    }

    private var footer: some View {
        let pages = WaitingListState.pageCount(state.filtered(rows).count)
        let page = min(max(state.page, 0), pages - 1)
        return VStack(spacing: 0) {
            Rectangle().fill(WaitingStyle.rule).frame(height: 1)
            HStack(spacing: 8) {
                Text(state.range(rows)).font(.system(size: 11.5)).foregroundColor(QCColor.muted).monospacedDigit()
                Spacer(minLength: 0)
                if !state.showAll {
                    pageKey("chevron.up", "Previous rows", enabled: page > 0) { state.showPage(-1, rows) }
                    pageKey("chevron.down", "Next rows", enabled: page < pages - 1) { state.showPage(1, rows) }
                }
                Button { let was = state.showAll; state.toggleShowAll(); if !was { onShowAll() } } label: {
                    Text(state.showAll ? "Show fewer" : "Show all").padding(.horizontal, 6)
                }
                .buttonStyle(WaitingKeyStyle(role: .text))
                .accessibilityLabel(state.showAll ? "Show fewer sessions" : "Show all \(state.filtered(rows).count) sessions")
            }
            .padding(.horizontal, WaitingMetrics.rowInset).frame(height: 28)
        }
    }

    private func pageKey(_ symbol: String, _ label: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)).frame(width: 22, height: WaitingMetrics.smallKeyHeight)
        }
        .buttonStyle(WaitingKeyStyle(role: .text))
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    /// A key from the keyboard catcher: the state decides, the app hears of an Open, a toggle or the close. While the list is open every
    /// key it reads is taken (a Return with nothing chosen does nothing).
    private func handle(_ key: WaitingKey) -> Bool {
        guard state.open else { return false }
        if key == .clear && onClear == nil { return true }          // (a host with no Clear has no such key)
        if key == .nextQuestion && !state.takesTab(rows) { return false }          // (Tab is the list's only on an opened question that can be answered)
        now = Date()
        switch state.handle(key, rows, now: now) {
        case .open(let id)?: onOpen(id)
        case .toggled(let id)?: onToggle(id)
        case .closed?: onClose()
        // the key's answer is the click's: the row's id and the digest of the request as the row was drawn (the app checks it again)
        case .allow(let id, let digest)?: onAllow(id, digest)
        case .deny(let id, let digest)?: onDeny(id, digest)
        case .clear(let id)?: onClear?(id)
        case .send(let id, let digest, let answers)?: onSend(id, digest, answers)
        case .copy(let id)?: copy(id)
        case nil: break
        }
        return true
    }

    /// Copy question: the row's question as plain text goes to the app's closure, on a click or the C key and never otherwise.
    private func copy(_ id: String) {
        guard let row = rows.first(where: { $0.id == id }), state.canCopy(row), let text = waitingQuestionCopyText(row) else { return }
        onCopy(text)
    }

    /// What one row's form tells the list: a pick or a typed word changes the form only (nothing is sent); Send hands the app the answers
    /// with the digest the row was drawn with; the field's own keys (Esc, Tab) give the keyboard back to the list.
    private func formActions(_ row: WaitingRowValue) -> WaitingFormActions {
        WaitingFormActions(
            pick: { q, o in state.see(rows); state.pick(row, question: q, option: o) },
            typed: { q, text in state.setTyped(row, question: q, text: text) },
            focus: { q, has in DispatchQueue.main.async { state.fieldFocus(row, question: q, has: has) } },
            open: { q in state.openQuestion(row, question: q) },
            send: {
                state.see(rows)
                if case .send(let id, let digest, let answers)? = state.sendAnswer(row.id, rows, moveRing: false) { onSend(id, digest, answers) }
            },
            leave: { state.leaveField(row); asked.renew() },
            tab: { state.leaveField(row); if (row.questions?.count ?? 0) > 1 { state.nextQuestion(row) }; asked.renew() })
    }

    /// One step of the held ⌘↩ (a warned request's Allow): the fill, the allow at 0.6 s, the cancel on a release or a changed request.
    private func tickHold(_ at: Date) {
        now = at
        // held only while the list still has the keyboard: first responder, in a window that is key and on screen (a hold whose focus or
        // window was lost is over, whatever the keys say)
        let held = hasKeys && link.live && chordHeld()
        if case .allow(let id, let digest)? = state.tick(rows, now: at, held: held) { onAllow(id, digest) }
    }
}
