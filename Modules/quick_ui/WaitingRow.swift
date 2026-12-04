// The UI module (Modules/quick_ui): "Waiting on you", one row, collapsed and opened. Line 1: a dot, the session's name (its title, else
// its folder), a warning tag if there is one, and Open at the right edge. Line 2: one quiet line of facts ("Paused · Claude app ·
// 3 min", the profile too when two are on) and, under Open, a closed permission row's one key, Review (the opened row has Deny and
// Allow at the end of its detail; a click shows "Sending…" or "Sent" in their place). Line 3, only while the row is closed: what is
// asked, the preview (an opened row shows the whole text below, so the preview would repeat it).
// A short note about the row (Open failed) belongs between line 2 and line 3. Open is on every row, the same width, at the same
// edge, on the same line, so the eye finds it. Values and closures only.

import AppKit
import SwiftUI

/// The words and the colours the list's rows share.
enum WaitingStyle {
    static let tint = Color(.sRGB, red: 250 / 255, green: 249 / 255, blue: 245 / 255, opacity: 0.06)
    static let rule = Color(.sRGB, red: 222 / 255, green: 220 / 255, blue: 209 / 255, opacity: 0.10)
    static let amber = QCColor.hex(0xFFB84D)
    static let attention = QCColor.hex(0xFF9F0A)
    static let green = QCColor.hex(0x30D158)

    static func kindLabel(_ k: WaitingRowValue.Kind) -> String {
        switch k {
        case .permission: return "Needs permission"
        case .question: return "Question"
        case .finished: return "Finished"
        case .paused: return "Paused"
        case .failed: return "Failed"
        }
    }
    static func placeLabel(_ p: WaitingRowValue.Place) -> String {
        switch p { case .terminal: return "Terminal"; case .claudeApp: return "Claude app"; case .elsewhere: return "Elsewhere" }
    }
    /// The row's one quiet line of facts: what it waits for, who, where, how long. "Paused · Claude app · 3 min".
    static func meta(_ r: WaitingRowValue) -> String {
        [kindLabel(r.kind), r.profile, placeLabel(r.place), r.waitingFor].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    /// The words after the name: the folder when a title is the name, and the hint that tells two rows of one name apart.
    static func nameNote(_ r: WaitingRowValue) -> String {
        [r.name != r.folder ? r.folder : nil, r.hint].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    static func dot(_ k: WaitingRowValue.Kind) -> Color {
        switch k {
        case .permission, .question: return attention
        case .finished: return green
        case .paused: return QCColor.muted
        case .failed: return QCColor.crimson
        }
    }
    /// A request that is answered where the session runs: cl_quick can't see it, so the row says so and keeps Open.
    static func answeredThere(_ r: WaitingRowValue) -> Bool { r.kind == .permission && r.place == .elsewhere }
    /// What the text box is called, by what is asked.
    static func boxLabel(_ k: WaitingRowValue.Kind) -> String {
        switch k { case .permission: return "Request"; case .question: return "Question"; case .finished, .paused: return "Claude's last message"; case .failed: return "What happened" }
    }
    static func voice(_ r: WaitingRowValue) -> String {
        "\(r.name), \(kindLabel(r.kind).lowercased()), waiting \(r.waitingFor)" + (r.profile.map { ", \($0)" } ?? "") + ", \(placeLabel(r.place)). " + r.summary
    }
}

/// One row of the list.
struct WaitingRowView: View {
    let row: WaitingRowValue
    let expanded: Bool
    let selected: Bool
    let actions: WaitingRowValue.ActionState
    let allowEnabled: Bool
    let fullShown: Bool
    let onOpen: (String) -> Void
    let onAllow: (String, String?) -> Void
    let onDeny: (String, String?) -> Void
    let onAsk: (String) -> Void
    let onToggle: (String) -> Void
    let onShowFull: (String) -> Void
    /// Hides the row until its session does something new (nil: the host has no such thing, no key).
    let onClear: ((String) -> Void)?
    /// The keys drawn on this row's own keys (the chosen row only, only what works now) and the quiet line about a chord that couldn't.
    var hints = WaitingKeyHints.none
    var quiet: String? = nil
    /// A session's question: what has been picked or typed, each answer in words, the line under the choices, whether Send is lit, whether
    /// the question can be copied here, and what the form and the keys tell the list. Nothing is sent by picking.
    var form = WaitingForm()
    var formAnswers: [String?] = []
    var formLine: String? = nil
    var sendEnabled = false
    var copyEnabled = false
    var formActions = WaitingFormActions()
    var onCopy: (String) -> Void = { _ in }
    @State private var hover = false

    private var expandable: Bool { row.detail != nil }
    private var lit: Bool { hover || selected }
    /// A row with a note about it (Open failed, the time to answer ran out) shows Open only: no Review, Deny or Allow.
    private var keys: WaitingRowValue.ActionState { row.note?.isEmpty == false ? .none : actions }

    /// The optional short note under the facts.
    @ViewBuilder private var noteLine: some View {
        if let n = row.note, !n.isEmpty {
            Text(n).font(.system(size: 11.5)).foregroundColor(WaitingStyle.amber).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 2)
                .accessibilityLabel(n)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 9) {
                Circle().fill(WaitingStyle.dot(row.kind)).frame(width: 7, height: 7).padding(.top, 9.5)
                VStack(alignment: .leading, spacing: 0) { first; facts; noteLine; if !expanded || WaitingStyle.answeredThere(row) { preview } }
            }
            if expanded, let d = row.detail {
                WaitingDetailView(row: row, detail: d, fullShown: fullShown, actions: keys, allowEnabled: allowEnabled,
                                  onAsk: onAsk, onShowFull: onShowFull, onAllow: onAllow, onDeny: onDeny, hints: hints, quiet: quiet,
                                  form: form, formAnswers: formAnswers, formLine: formLine, sendEnabled: sendEnabled, formActions: formActions)
                    .padding(.leading, 16)
                    // a click on the form (its text, its gaps) must not close the row under the person's hand: the row closes by its own
                    // header, Space or Esc (a button or the field inside takes its own click first)
                    .onTapGesture { if !(row.kind == .question && actions == .ready && row.questions?.isEmpty == false) { onToggle(row.id) } }
            }
        }
        .padding(.horizontal, WaitingMetrics.rowInset).padding(.top, 6).padding(.bottom, 7)
        .background(Rectangle().fill(lit || expanded ? Color(.sRGB, red: 250 / 255, green: 249 / 255, blue: 245 / 255, opacity: 0.06) : .clear))
        .overlay(Group { if selected { Rectangle().strokeBorder(Color.white.opacity(0.24), lineWidth: 1) } })
        .contentShape(Rectangle())
        .onTapGesture { if expandable { onToggle(row.id) } }
        .onHover { hover = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WaitingStyle.voice(row))
        .accessibilityValue(expandable ? (expanded ? "Opened" : "Closed") : "")
        .accessibilityAction(named: expanded ? "Hide details" : "Show details") { if expandable { onToggle(row.id) } }
    }

    /// Line 1: the session's name (its title, else its folder; the folder and a hint after a title), a warning, the chevron, Open at
    /// the edge.
    private var first: some View {
        let note = WaitingStyle.nameNote(row)
        return HStack(spacing: 8) {
            Text(row.name).font(.system(size: 13, weight: .medium)).foregroundColor(QCColor.text).lineLimit(1).truncationMode(.middle).layoutPriority(2)
            if !note.isEmpty { Text(note).font(.system(size: 11.5)).foregroundColor(QCColor.muted).lineLimit(1).truncationMode(.middle) }
            if let w = row.warning {
                Text(w).font(.system(size: 11.5)).foregroundColor(WaitingStyle.amber).lineLimit(1).fixedSize()
                    .padding(.horizontal, 6).frame(height: 17)
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(WaitingStyle.amber.opacity(0.65), lineWidth: 1))
                    .accessibilityLabel("Warning: \(w)")
            }
            Spacer(minLength: 6)
            // Clear: a small ×, left of the chevron, so Open never moves; it is there (and takes its room) always, drawn only on hover,
            // on a chosen or opened row and on a row with a note
            if let onClear {
                let shown = lit || expanded || row.note?.isEmpty == false
                Button { onClear(row.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).frame(width: 22, height: WaitingMetrics.smallKeyHeight)
                }
                .buttonStyle(WaitingKeyStyle(role: .text))
                .opacity(shown ? 1 : 0).allowsHitTesting(shown)
                .help("Hide this until the session does something new")
                .accessibilityLabel("Clear \(row.name)")
                .accessibilityHint("Hides this until the session does something new")
                .accessibilityHidden(!shown)
            }
            if expandable {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundColor(QCColor.muted)
                    .rotationEffect(.degrees(expanded ? 180 : 0)).frame(width: 14, height: 14)
                    .accessibilityHidden(true)
            }
            Button { onOpen(row.id) } label: { WaitingKeyLabel(title: "Open", hint: hints.open ? "↩" : nil).frame(width: WaitingMetrics.openWidth) }
                .buttonStyle(WaitingKeyStyle(role: .open))
                .help(row.place == .elsewhere ? "Bring forward the window that holds this session" : "Bring this session's window forward")
                .accessibilityLabel("Open \(row.name)")
                .accessibilityHint(row.place == .claudeApp ? "Brings the Claude app forward" : row.place == .terminal ? "Brings the Terminal forward" : "Brings the window that holds the session forward")
        }
        .frame(height: WaitingMetrics.line1)
    }

    /// Line 2: one quiet line of facts ("Paused · Claude app · 3 min"). A closed permission row has one key at the right, under Open:
    /// Review (it opens the row, where Deny and Allow are); what became of a click ("Sending…", "Sent") shows here too.
    private var facts: some View {
        HStack(spacing: 10) {
            Text(WaitingStyle.meta(row)).font(.system(size: 11.5)).foregroundColor(QCColor.muted).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if row.kind == .question {
                questionKey
            } else if !expanded {
                switch keys {
                case .ready:
                    Button { onToggle(row.id) } label: { Text("Review").padding(.horizontal, 9) }
                        .buttonStyle(WaitingKeyStyle(role: .review))
                        .help("Show the whole request, then answer it")
                        .accessibilityLabel("Review the request in \(row.name)")
                        .accessibilityHint("Shows the whole request, with Deny and Allow")
                case .sending, .sent: WaitingAnswerNote(actions: actions)
                case .none, .answered, .answeredInSession: EmptyView()
                }
            }
        }
        .frame(height: WaitingMetrics.line2)
    }

    /// A question row's one key, under Open: Answer (a closed row the app can answer: it opens the form; the opened row has Send at the
    /// end of its form), what became of Send ("Sending…", then "Answered", or "Answered in the session"), or Copy question where the
    /// question can only be read here (a Claude app session, a wait that ran out).
    @ViewBuilder private var questionKey: some View {
        switch actions {
        case .ready:
            if !expanded && row.questions?.isEmpty == false {
                Button { onToggle(row.id) } label: { Text("Answer").padding(.horizontal, 9) }
                    .buttonStyle(WaitingKeyStyle(role: .review))
                    .help("Show the question and its choices, then answer it")
                    .accessibilityLabel("Answer the question in \(row.name)")
                    .accessibilityHint("Shows the choices. Nothing is sent until you press Send.")
            }
        case .sending, .sent, .answered, .answeredInSession: WaitingAnswerNote(actions: actions, question: true)
        case .none:
            if copyEnabled {
                Button { onCopy(row.id) } label: { WaitingKeyLabel(title: "Copy question", hint: hints.copy ? "C" : nil).padding(.horizontal, 9) }
                    .buttonStyle(WaitingKeyStyle(role: .review))
                    .help("Copy the question and its choices as plain text")
                    .accessibilityLabel("Copy the question in \(row.name)")
                    .accessibilityHint("Puts the question and its choices on the clipboard as text")
            }
        }
    }

    /// Line 3, only while the row is closed: what is asked (the command in mono), or what the logic says of the row.
    @ViewBuilder private var preview: some View {
        Group {
            if WaitingStyle.answeredThere(row) {
                Text("Answered there. cl_quick can't see this request.").font(.system(size: 12)).foregroundColor(QCColor.muted)
            } else {
                Text(row.summary)
                    .font(row.kind == .permission ? .system(size: 12, design: .monospaced) : .system(size: 12))
                    .foregroundColor(row.kind == .permission ? QCColor.soft : QCColor.muted)
            }
        }
        .lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading).frame(height: WaitingMetrics.line3)
    }
}

/// What became of a click on Allow or Deny, in the keys' place: "Sending…" until the answer has gone, then "Sent". On a question,
/// "Sending…" until the session has taken the answer, then a green "Answered" tag (or "Answered in the session" when the person got there
/// first); the row goes a few seconds later.
struct WaitingAnswerNote: View {
    let actions: WaitingRowValue.ActionState
    var question = false
    var body: some View {
        if actions == .sending || (question && actions == .sent) {
            Text("Sending…").font(.system(size: 12)).foregroundColor(QCColor.muted).accessibilityLabel("Sending the answer")
        } else if actions == .sent {
            Text("Sent").font(.system(size: 12)).foregroundColor(QCColor.soft).accessibilityLabel("Answer sent")
        } else if actions == .answered {
            tag("Answered", WaitingStyle.green).accessibilityLabel("Answered. Claude continues with your answer.")
        } else if actions == .answeredInSession {
            tag("Answered in the session", QCColor.muted).accessibilityLabel("Answered in the session")
        }
    }
    private func tag(_ s: String, _ c: Color) -> some View {
        Text(s).font(.system(size: 11.5)).foregroundColor(c).lineLimit(1).fixedSize()
            .padding(.horizontal, 6).frame(height: 17)
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(c.opacity(0.65), lineWidth: 1))
    }
}

/// What an opened row shows: why Claude asks, the whole text (a request is held to six lines until "Show all", so Allow is only on for
/// a request that was seen whole; any other text is shown whole, the list scrolls, not the box), what Claude says it does, the folder
/// and mode, Ask Claude, and at the end Deny and Allow (or what became of the click) for a request.
struct WaitingDetailView: View {
    let row: WaitingRowValue
    let detail: WaitingDetailValue
    let fullShown: Bool
    let actions: WaitingRowValue.ActionState
    let allowEnabled: Bool
    let onAsk: (String) -> Void
    let onShowFull: (String) -> Void
    let onAllow: (String, String?) -> Void
    let onDeny: (String, String?) -> Void
    var hints = WaitingKeyHints.none
    var quiet: String? = nil
    var form = WaitingForm()
    var formAnswers: [String?] = []
    var formLine: String? = nil
    var sendEnabled = false
    var formActions = WaitingFormActions()

    /// The questions the form draws: a question row that has its request (live, or only read here).
    private var questions: [WaitingQuestionValue]? { row.kind == .question ? row.questions.flatMap { $0.isEmpty ? nil : $0 } : nil }

    private var lines: [Substring] { detail.fullText.split(separator: "\n", omittingEmptySubsequences: false) }
    private var capped: Bool { row.kind == .permission && detail.lineCount > WaitingMetrics.boxLines }
    private var shown: String {
        let l = (capped && !fullShown) ? Array(lines.prefix(WaitingMetrics.boxLines)) : lines
        return l.joined(separator: "\n")
    }
    private var mono: Bool { row.kind == .permission }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let said = detail.claudeSaid, !said.isEmpty {
                label("Claude said, just before this")
                Text(said).font(.system(size: 12.5)).foregroundColor(QCColor.soft).lineLimit(5)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 9).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(WaitingStyle.tint))
            }
            if let questions {
                WaitingFormView(row: row, questions: questions, form: form, live: actions == .ready, frozen: actions == .sending || actions == .sent,
                                hints: hints, answers: formAnswers, actions: formActions)
                    .padding(.top, 8)
            } else {
                label(WaitingStyle.boxLabel(row.kind))
                box
            }
            if let quiet, !quiet.isEmpty { quietLine(quiet) }
            if detail.hidden && row.kind == .permission {
                Text("Some of this is hidden (it looks like a password or key). Answer it in the session if you need to see it.")
                    .font(.system(size: 11.5)).foregroundColor(WaitingStyle.attention).padding(.top, 8).fixedSize(horizontal: false, vertical: true)
            }
            if let does = detail.claudeSaysItDoes, !does.isEmpty {
                (Text("Claude says it does: ").foregroundColor(QCColor.muted) + Text(does).foregroundColor(QCColor.soft))
                    .font(.system(size: 11.5)).padding(.top, 8).fixedSize(horizontal: false, vertical: true)
            }
            if questions != nil, actions == .ready, let formLine { formNote(formLine) } else { facts }
            if row.kind == .permission && row.place != .elsewhere { ask }
            if row.kind == .question { if actions != .none { send } } else if actions != .none { answer }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 2)
    }

    /// Deny and Allow at the end of the opened row, right-aligned under Open (the same height); Allow is the primary key (the accent's
    /// tint, quiet on a warned request), Deny the quiet one. A click is shown in their place ("Sending…", "Sent"), the row the same height.
    private var answer: some View {
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            if actions == .ready {
                Button { onDeny(row.id, row.digest) } label: { WaitingKeyLabel(title: "Deny", hint: hints.deny ? "⌘⌫" : nil).padding(.horizontal, 9) }
                    .buttonStyle(WaitingKeyStyle(role: .deny))
                    .help("Refuse it; Claude will be told no")
                    .accessibilityLabel("Deny the request in \(row.name)")
                Button { onAllow(row.id, row.digest) } label: {
                    WaitingKeyLabel(title: "Allow", hint: hints.allow == .none ? nil : hints.allow == .hold ? "hold ⌘↩" : "⌘↩").padding(.horizontal, 9)
                }
                    .buttonStyle(WaitingKeyStyle(role: row.warning == nil ? .allow : .allowQuiet))
                    .disabled(!allowEnabled)
                    .overlay(Group { if let f = hints.fill { WaitingHoldFill(fraction: f) } })
                    .help(allowEnabled ? "Let this command run in the session" : "Show all of the request first")
                    .accessibilityLabel("Allow the request in \(row.name)")
                    .accessibilityHint(allowEnabled ? "" : "Show all of the request first")
            } else {
                WaitingAnswerNote(actions: actions)
            }
        }
        .frame(height: WaitingMetrics.openHeight).padding(.top, 10)
    }

    /// Send at the end of the opened question, right-aligned under Open like Allow: dimmed until every question has an answer. A click shows
    /// "Sending…" in its place. Nothing is sent by picking; this is the one key that sends.
    @ViewBuilder private var send: some View {
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            if actions == .ready {
                Button { formActions.send() } label: { WaitingKeyLabel(title: "Send", hint: hints.send ? "⌘↩" : nil).padding(.horizontal, 9) }
                    .buttonStyle(WaitingKeyStyle(role: .allow))
                    .disabled(!sendEnabled)
                    .help(sendEnabled ? "Send your answer to the session" : "Answer every question first")
                    .accessibilityLabel("Send the answer to the session")
                    .accessibilityHint(sendEnabled ? "Claude continues with it. It cannot be taken back." : "Answer every question first")
            } else {
                WaitingAnswerNote(actions: actions, question: true)
            }
        }
        .frame(height: WaitingMetrics.openHeight).padding(.top, 10)
    }

    /// The line under the choices: what is sent and that it is final, or how far the form is.
    private func formNote(_ text: String) -> some View {
        Text(text).font(.system(size: 11.5)).foregroundColor(QCColor.soft).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
            .accessibilityLabel(text)
    }

    /// One quiet line under the box: why a chord did nothing ("Read it all first. …"); its first sentence in the warning's amber.
    private func quietLine(_ text: String) -> some View {
        let cut = text.firstIndex(of: ".").map { text.index(after: $0) } ?? text.endIndex
        return (Text(text[..<cut]).foregroundColor(WaitingStyle.amber) + Text(text[cut...]).foregroundColor(QCColor.soft))
            .font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            .accessibilityLabel(text)
    }

    private func label(_ s: String) -> some View {
        Text(s).font(.system(size: 11, weight: .semibold)).foregroundColor(QCColor.muted).padding(.top, 8).padding(.bottom, 3)
    }

    private var box: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(shown).font(mono ? .system(size: 12, design: .monospaced) : .system(size: 12.5)).foregroundColor(QCColor.soft)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 9).padding(.vertical, 6)
            if capped {
                Rectangle().fill(WaitingStyle.rule).frame(height: 1)
                Button { onShowFull(row.id) } label: {
                    Text(fullShown ? "Show fewer lines" : "Show all \(detail.lineCount) lines").padding(.horizontal, 9).frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(WaitingKeyStyle(role: .text))
                .accessibilityLabel(fullShown ? "Show fewer lines of the request" : "Show all \(detail.lineCount) lines of the request")
            }
        }
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(QCColor.code))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var facts: some View {
        let waits = questions != nil && actions == .ready ? "Claude is waiting for this answer in the session" : nil
        let parts = [detail.folderPath.map { "Folder \(waitingShortPath($0))" }, detail.mode.map { "Mode: \($0)" }, waits].compactMap { $0 }
        if !parts.isEmpty {
            Text(parts.joined(separator: " · ")).font(.system(size: 11.5)).foregroundColor(QCColor.muted).lineLimit(waits == nil ? 1 : 2)
                .truncationMode(.middle).padding(.top, 8)
        }
    }

    /// Ask Claude: it puts the request into the chat with a ready question; that sends the text to Claude through the chat's own
    /// account, and the row says so in one line.
    private var ask: some View {
        HStack(alignment: .center, spacing: 10) {
            Button { onAsk(row.id) } label: { Text("Ask Claude").padding(.horizontal, 10) }
                .buttonStyle(WaitingKeyStyle(role: .open))
                .accessibilityLabel("Ask Claude about this request")
                .accessibilityHint("Sends this request to Claude through your chat")
            Text("Asks “What does this do? Is it safe?” and sends this text to Claude through your chat" + (row.profile.map { " (\($0))." } ?? "."))
                .font(.system(size: 11.5)).foregroundColor(QCColor.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }
}
