// "Waiting on you": answering a session's question from the list (Modules/quick_ui/WaitingForm*.swift, WaitingAnswerField.swift, the keys
// in WaitingKeys.swift and WaitingState.swift; Sources/WaitingMerge.swift, WaitingModel.swift, WaitingText.swift; the sketch is
// docs/design/next-features-sketch.html, section 2, answer A).
//
//   waitingAskStateChecks()  the form as plain values and the keys: Send dimmed until every question has an answer, nothing sent by a pick,
//                            the digest, several answers joined, a typed answer, the fallbacks, the hints, the key table (no window)
//   waitingAskViewChecks()   pictures of 2A to 2E drawn offscreen at the chat's 520 pt (ImageRenderer; with QC_WAITING_PNG_DIR set it also
//                            writes each), and the typed field's own keys on a view in a window that is never shown (events built here)
//   waitingAskLogicChecks()  the merge and the model on the kit's real listener against throwaway folders: a question is one row, the
//                            fallbacks, the answer file in the kit's form (read back and compared to the kit's own), the digest, the
//                            listener opting in only while Waiting on you is on, the helper rewrite, Answered / Answered in the session
//
// Nothing here touches the screen, the keyboard, the clipboard or the sound: Copy question is checked through the injected writer, a
// request is a file in a throwaway folder, a key is an event built here and handed to a view that is not on screen. Sample data only.
//   (called from Checks/panel/main.swift)

import AppKit
import ClaudeAuth
import ClaudeHooks
import Combine
import Foundation
import SwiftUI
@testable import quick_ui

private typealias Row = WaitingRowValue
private typealias Q = WaitingQuestionValue
private func opt(_ label: String, _ detail: String = "") -> Q.Option { Q.Option(label: label, detail: detail) }

private let dbQuestion = Q(header: "Database", text: "Which database should the API use?",
                           options: [opt("Postgres", "Related data; needs a server"), opt("SQLite", "One file, nothing to run"), opt("MySQL", "Already used by dashboard")])
private let featuresQuestion = Q(header: "Features", text: "Which features should the first release include?",
                                 options: [opt("Sign-in", "Email and password"), opt("Reports", "A weekly summary"), opt("Billing", "Needs a payment provider"), opt("Export", "CSV and PDF")],
                                 multiple: true)
private let hostingQuestion = Q(header: "Hosting", text: "Where will it run?", options: [opt("Docker", "Anywhere"), opt("A server", "One machine")])
private let freeQuestion = Q(text: "The migration needs a decision I can’t make from the code. The old table keeps two kinds of rows: archived ones and live ones. Should the archived rows be copied to the new table or left behind?")

/// A question row as the logic hands it over (the sketch's samples).
private func qrow(_ id: String, _ qs: [Q], folder: String = "dashboard", place: Row.Place = .terminal, actions: Row.ActionState = .ready, note: String? = nil,
                  digest: String? = nil, waiting: String = "3 min", profile: String? = "Work") -> Row {
    let text = WaitingQuestionText.plain(qs)
    let detail = WaitingDetailValue(fullText: text, lineCount: text.components(separatedBy: "\n").count, folderPath: "/Users/sample/work/\(folder)")
    return Row(id: id, folder: folder, profile: profile, place: place, kind: .question, waitingFor: waiting, summary: qs.first?.text ?? "", detail: detail, actions: actions,
               digest: digest ?? (actions == .ready ? "d-" + id : nil), note: note, questions: qs)
}

private func openState(_ id: String, chosen: Set<WaitingGroup>? = nil) -> WaitingListState { WaitingListState(open: true, selected: id, expanded: id, chosen: chosen) }

func waitingAskStateChecks() {
    let one = qrow("q1", [dbQuestion])
    let t0 = Date(timeIntervalSinceReferenceDate: 1000)

    // ── the key table ────────────────────────────────────────────────────────────────────────────────────────────────────
    let rowCodes: [UInt16] = [18, 19, 20, 21], padCodes: [UInt16] = [83, 84, 85, 86]
    check("waiting answer: the digits 1 to 4 (number row and keypad, by key code) pick; nothing else is a pick",
          (0..<4).allSatisfy { waitingKey(forKeyCode: rowCodes[$0], chars: "\($0 + 1)") == .pick($0 + 1) && waitingKey(forKeyCode: padCodes[$0]) == .pick($0 + 1) }
          && waitingKey(forKeyCode: 23, chars: "5") == nil && waitingKey(forKeyCode: 29, chars: "0") == nil && waitingKey(forKeyCode: 87) == nil)
    check("waiting answer: ⌘1…⌘4 and ⌃1…⌃4 stay the chat's (size and place), as do ⌥ and ⇧ digits: the list takes none of them",
          [NSEvent.ModifierFlags]([.command, .control, .option, .shift, [.command, .shift]]).allSatisfy { f in rowCodes.allSatisfy { waitingKey(forKeyCode: $0, flags: f, chars: "1") == nil } })
    check("waiting answer: Tab is the next question; ⇧Tab and ⌘Tab are not", waitingKey(forKeyCode: 48) == .nextQuestion && waitingKey(forKeyCode: 48, flags: .shift) == nil && waitingKey(forKeyCode: 48, flags: .command) == nil)
    check("waiting answer: C is Copy question by the layout's letter: c on any key, the C key's place without Latin letters (с), not another letter's (Dvorak j); never with ⌘ (the chat's copy)",
          waitingKey(forKeyCode: 8, chars: "c") == .copy && waitingKey(forKeyCode: 34, chars: "c") == .copy && waitingKey(forKeyCode: 8, chars: "с") == .copy && waitingKey(forKeyCode: 8, chars: "j") == nil
          && waitingKey(forKeyCode: 8, flags: .command, chars: "c") == nil && waitingKey(forKeyCode: 8, flags: .shift, chars: "c") == nil)
    check("waiting answer: a held pick, Tab or C does not repeat",
          [WaitingKey.pick(1), .pick(4), .nextQuestion, .copy].allSatisfy { !waitingKeyActs($0, isRepeat: true) && waitingKeyActs($0, isRepeat: false) } && WaitingKey.allCases.count == 15)

    // ── one question, one choice (2A, 2B) ────────────────────────────────────────────────────────────────────────────────
    var st = openState("q1")
    check("waiting answer 2A: opened, nothing picked: Send is dimmed, there is no answer and no line yet, the digits work for the three options",
          !st.sendEnabled(one) && st.answers(one) == nil && st.formLine(one) == nil && !st.hints(for: one).send && st.hints(for: one).pick == 3 && st.canSend(one))
    check("waiting answer 2A: ⌘↩ with nothing picked sends nothing and says why in one quiet line", st.handle(.allow, [one], now: t0) == nil && st.clicked.isEmpty && st.quiet == WaitingFormWords.readFirst)
    check("waiting answer 2A: ⌘⌫ (Deny) is nothing on a question", st.handle(.deny, [one], now: t0) == nil && st.clicked.isEmpty)
    check("waiting answer 2B: a digit picks that option (the session's own numbers), and nothing is sent by it",
          st.handle(.pick(2), [one], now: t0) == nil && st.answers(one) == [.chose([1])] && st.clicked.isEmpty && st.effectiveActions(one) == .ready && st.quiet == nil)
    check("waiting answer 2B: Send is lit and the line says exactly what goes and that it is final",
          st.sendEnabled(one) && st.hints(for: one).send
          && st.formLine(one) == "Sends “SQLite” to the session. Claude continues with it; it cannot be taken back.", st.formLine(one) ?? "nil")
    check("waiting answer 2B: a digit with no such option (4) does nothing; picking the same one again keeps it", { var c = st; _ = c.handle(.pick(4), [one], now: t0); _ = c.handle(.pick(2), [one], now: t0); return c.answers(one) == [.chose([1])] }())
    check("waiting answer 2B: another digit changes the pick (a single question has one answer)", { var c = st; _ = c.handle(.pick(3), [one], now: t0); return c.answers(one) == [.chose([2])] && c.answerWords(one, question: 0) == "MySQL" }())
    let sent = st.handle(.allow, [one], now: t0)
    check("waiting answer 2B: ⌘↩ sends the row's id, the digest it was drawn with and the pick; the row says Sending… at once",
          sent == .send("q1", "d-q1", [.chose([1])]) && st.clicked == ["q1"] && st.effectiveActions(one) == .sending)
    check("waiting answer 2B: a second ⌘↩ answers nothing (one answer per row)", st.handle(.allow, [one], now: t0) == nil)
    check("waiting answer 2B: the click on Send is the same as the key (id, digest, answers; no ring move)",
          { var c = openState("q1"); _ = c.handle(.pick(1), [one], now: t0); return c.sendAnswer("q1", [one], moveRing: false) == .send("q1", "d-q1", [.chose([0])]) && c.clicked == ["q1"] }())
    check("waiting answer: Send does nothing on a row that is not the opened one, a closed list, or before an answer",
          { var c = WaitingListState(open: true, selected: "q1"); c.pick(one, question: 0, option: 0); let a = c.sendAnswer("q1", [one], moveRing: false)
            var d = WaitingListState(selected: "q1", expanded: "q1"); d.pick(one, question: 0, option: 0)
            var e = openState("q1"); return a == nil && d.sendAnswer("q1", [one], moveRing: false) == nil && e.sendAnswer("q1", [one], moveRing: false) == nil && c.clicked.isEmpty && d.clicked.isEmpty }())

    // ── the digest: a key is for the request drawn now ───────────────────────────────────────────────────────────────────
    let replaced = qrow("q1", [dbQuestion], digest: "d-other")
    var rep = openState("q1")
    _ = rep.handle(.pick(2), [one], now: t0)
    _ = rep.handle(.up, [replaced], now: t0)
    check("waiting answer digest: a request replaced in its row (same id, another digest) closes the row and takes the picks with it", rep.expanded == nil && rep.forms["q1"] == nil && rep.answers(replaced) == nil)
    check("waiting answer digest: a key after that is for nothing (the row is closed; opened again it has no pick, Send is dimmed)",
          rep.handle(.allow, [replaced], now: t0) == nil && rep.clicked.isEmpty && { var c = rep; c.toggleExpanded("q1"); return !c.sendEnabled(replaced) && c.handle(.allow, [replaced], now: t0) == nil }())
    var late = openState("q1")
    _ = late.handle(.pick(1), [one], now: t0)
    check("waiting answer digest: the effect carries the digest the row has when the key is pressed, never an older one", late.handle(.allow, [replaced], now: t0) == nil && late.clicked.isEmpty)
    check("waiting answer digest: a row with no digest (read-only, or answered) can't be sent",
          !openState("q1").canSend(Row(id: "q1", folder: "d", place: .terminal, kind: .question, waitingFor: "1", summary: "?", actions: .ready, digest: nil, questions: [dbQuestion])))

    // ── several questions (2C) ───────────────────────────────────────────────────────────────────────────────────────────
    let many = qrow("q3", [dbQuestion, featuresQuestion, hostingQuestion], folder: "api", waiting: "4 min", profile: "Main")
    var m = openState("q3")
    check("waiting answer 2C: three questions, the first open; nothing answered: the line says how far it is, Send dimmed", m.form("q3").current == 0 && m.answeredCount(many) == 0 && !m.sendEnabled(many) && m.formLine(many) == "0 of 3 answered. Send waits for the rest.")
    _ = m.handle(.pick(1), [many], now: t0)
    check("waiting answer 2C: an answered single question folds to one line and the next unanswered one opens", m.answerWords(many, question: 0) == "Postgres" && m.form("q3").current == 1 && m.answeredCount(many) == 1)
    _ = m.handle(.pick(2), [many], now: t0); _ = m.handle(.pick(1), [many], now: t0)
    check("waiting answer 2C: a several-answer question ticks (square marks): a second digit adds, the question stays open", m.form("q3").current == 1 && m.answer(many, question: 1) == .chose([0, 1]))
    check("waiting answer 2C: …several choices go as one answer, the labels joined with ‘, ’ in the order of the options, whichever was ticked first", m.answerWords(many, question: 1) == "Sign-in, Reports")
    _ = m.handle(.pick(1), [many], now: t0)
    check("waiting answer 2C: a tick again takes it off", m.answer(many, question: 1) == .chose([1]) && m.answerWords(many, question: 1) == "Reports")
    _ = m.handle(.pick(1), [many], now: t0)
    check("waiting answer 2C: 2 of 3 answered: \"Send waits for the last one.\", Send dimmed, ⌘↩ says so and sends nothing",
          m.answeredCount(many) == 2 && m.formLine(many) == "2 of 3 answered. Send waits for the last one." && !m.sendEnabled(many) && m.handle(.allow, [many], now: t0) == nil && m.clicked.isEmpty && m.quiet == WaitingFormWords.readFirst)
    _ = m.handle(.nextQuestion, [many], now: t0)
    check("waiting answer 2C: Tab opens the next question (the last one wraps to the first); the digits are the open question's", m.form("q3").current == 2 && m.hints(for: many).pick == 2)
    _ = m.handle(.pick(2), [many], now: t0)
    let final = m.handle(.allow, [many], now: t0)
    check("waiting answer 2C: with every question answered Send is lit and sends one answer per question, in the order of the questions",
          final == .send("q3", "d-q3", [.chose([0]), .chose([0, 1]), .chose([1])]) && m.clicked == ["q3"], "\(String(describing: final))")
    check("waiting answer 2C: the line names every answer, quoted, and that it is final",
          { var c = openState("q3"); _ = c.handle(.pick(1), [many], now: t0); _ = c.handle(.pick(1), [many], now: t0); c.openQuestion(many, question: 2); _ = c.handle(.pick(2), [many], now: t0)
            return c.formLine(many) == "Sends “Postgres”, “Sign-in” and “A server” to the session. Claude continues with them; it cannot be taken back." }(), "")
    check("waiting answer 2C: clicking a folded question opens it; an answer already given stays",
          { var c = openState("q3"); _ = c.handle(.pick(1), [many], now: t0); c.openQuestion(many, question: 0); return c.form("q3").current == 0 && c.answer(many, question: 0) == .chose([0]) }())
    check("waiting answer 2C: once sent the form is frozen: a click on a question or an option changes nothing",
          { var c = m; c.openQuestion(many, question: 0); c.pick(many, question: 2, option: 0); return c.form("q3").current == 2 && c.answer(many, question: 2) == .chose([1]) }())

    // ── a typed answer (2D) ──────────────────────────────────────────────────────────────────────────────────────────────
    let free = qrow("q4", [freeQuestion], folder: "scripts")
    var ty = openState("q4")
    check("waiting answer 2D: a question with no options: no digit works, the hint line names the field, Send dimmed", ty.hints(for: free).pick == 0 && !ty.sendEnabled(free)
          && ty.hintLine([free], canClear: true) == [WaitingHintItem("Tab", "type your answer"), WaitingHintItem("↩", "Open session"), WaitingHintItem("Esc", "close list")])
    _ = ty.handle(.pick(1), [free], now: t0)
    check("waiting answer 2D: a digit on a question with no options does nothing", ty.answers(free) == nil && ty.forms["q4"] == nil)
    ty.setTyped(free, question: 0, text: "Copy them, but mark each one as archived.")
    check("waiting answer 2D: the text typed is the answer, as typed", ty.answer(free, question: 0) == .typed("Copy them, but mark each one as archived.") && ty.sendEnabled(free))
    check("waiting answer 2D: Send sends the text as typed", ty.handle(.allow, [free], now: t0) == .send("q4", "d-q4", [.typed("Copy them, but mark each one as archived.")]))
    check("waiting answer 2D: the line quotes it and says it is final", { var c = openState("q4"); c.setTyped(free, question: 0, text: "Copy them."); return c.formLine(free) == "Sends “Copy them.” to the session. Claude continues with it; it cannot be taken back." }())
    for (name, text) in [("empty", ""), ("spaces only", "   "), ("line breaks only", "\n\n"), ("a zero-width space only", "\u{200B}"), ("a byte order mark", "\u{FEFF}"), ("bidi marks only", "\u{200F}\u{202E}"),
                         ("a control character", "ab\u{7}c"), ("over 2000 bytes", String(repeating: "x", count: 2001))] {
        var c = openState("q4"); c.setTyped(free, question: 0, text: text)
        check("waiting answer typed: \(name) is no answer: Send stays dimmed and ⌘↩ sends nothing", c.answers(free) == nil && !c.sendEnabled(free) && c.handle(.allow, [free], now: t0) == nil && c.clicked.isEmpty)
    }
    check("waiting answer typed: exactly 2000 bytes goes", { var c = openState("q4"); c.setTyped(free, question: 0, text: String(repeating: "x", count: 2000)); return c.sendEnabled(free) }())
    check("waiting answer typed: a line break or tab inside goes as one space (an answer is one line), the line says so, and the ends are trimmed",
          waitingTypedAnswer("first\nsecond\tthird\r\nfourth  \n") == "first second third  fourth" && waitingTypedFolds("a\nb") && !waitingTypedFolds("a b")
          && { var c = openState("q4"); c.setTyped(free, question: 0, text: "a\nb"); return c.answers(free) == [.typed("a b")] && (c.formLine(free) ?? "").contains("Line breaks go as spaces.") }())
    // the module's rule is the kit's: the same strings, answered or refused alike
    let corpus = ["", " ", "x", "Copy them.", "a\u{200B}", "\u{200B}", "\u{FEFF}x", "é✓", "a b", "\u{00A0}", "\u{2003}", "\u{202E}", "tab\there", "bell\u{7}", "del\u{7F}", "nul\u{0}", "ok\u{85}", String(repeating: "é", count: 1000), String(repeating: "é", count: 1001), String(repeating: "x", count: 2000), String(repeating: "x", count: 2001)]
    check("waiting answer typed: the module's rule is the kit's `validAnswer`, string for string (after folding line breaks)",
          corpus.allSatisfy { s in
              let folded = String(String.UnicodeScalarView(s.unicodeScalars.map { [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029].contains($0.value) ? " " : $0 })).trimmingCharacters(in: .whitespacesAndNewlines)
              return (waitingTypedAnswer(s) != nil) == Waiting.Ask.validAnswer(folded)
          } && waitingMaxAnswerBytesMatches(), "")
    check("waiting answer typed: a vertical tab, form feed, NEL and the line and paragraph separators fold to spaces too (and are noted)",
          waitingTypedAnswer("a\u{0B}b\u{0C}c\u{85}d\u{2028}e\u{2029}f") == "a b c d e f" && ["\u{0B}", "\u{0C}", "\u{85}", "\u{2028}", "\u{2029}"].allSatisfy { waitingTypedFolds("x\($0)y") })
    // the module's display escaping is the kit's `Display.escape`, character for character
    let escapeCorpus = ["plain", "Safe\u{202E}evil", "a\u{200B}b", "nul\u{0}x", "bell\u{7}", "nb\u{00A0}sp", "ideo\u{3000}space", "tag\u{E0001}x", "pua\u{E000}x", "unassigned\u{0378}x", "fe0f\u{FE0F}", "bom\u{FEFF}", "line\u{2028}sep", "é✓ ok", "braille\u{2800}"]
    check("waiting answer typed: the module's escaping of what is drawn is the kit's `Display.escape`, string for string",
          escapeCorpus.allSatisfy { waitingEscaped($0) == Waiting.Ask.Display.escape($0).text } && waitingEscaped("a\u{202E}b") == "a⟦U+202E⟧b")
    // why a typed answer can't go, in plain words, on the line under the choices and on ⌘↩ (never "Answer every question first")
    for (name, text, words) in [("over 2000 bytes", String(repeating: "x", count: 2001), "Too long: at most 2000 bytes"), ("a control character", "ab\u{7}c", "It has a character that can't be sent"),
                                ("a zero-width space only", "\u{200B}", "It has a character that can't be sent"), ("a byte order mark", "a\u{FEFF}", "It has a character that can't be sent")] {
        var c = openState("q4"); c.setTyped(free, question: 0, text: text)
        let line = c.formLine(free), effect = c.handle(.allow, [free], now: t0)
        check("waiting answer typed: \(name): the line under the choices says why (\"\(words)\"), ⌘↩ says the same and sends nothing, Send stays dimmed",
              line == words && c.quiet == words && effect == nil && c.clicked.isEmpty && !c.sendEnabled(free) && waitingTypedProblem(text) == words, "\(String(describing: line)) \(String(describing: c.quiet))")
    }
    check("waiting answer typed: blank text is no problem, only no answer yet (⌘↩ says to answer first); fixing the text takes the reason away",
          { var c = openState("q4"); c.setTyped(free, question: 0, text: "   "); _ = c.handle(.allow, [free], now: t0); let blank = c.quiet == WaitingFormWords.readFirst && c.typedProblem(free) == nil
            c.setTyped(free, question: 0, text: String(repeating: "x", count: 2001)); let bad = c.typedProblem(free) != nil
            c.setTyped(free, question: 0, text: "short"); return blank && bad && c.typedProblem(free) == nil && c.sendEnabled(free) && (c.formLine(free) ?? "").hasPrefix("Sends") }())
    check("waiting answer typed: with several questions the reason replaces the progress line, and a question answered by a pick has none",
          { var c = openState("q3"); let many3 = qrow("q3", [dbQuestion, featuresQuestion, hostingQuestion], folder: "api")
            _ = c.handle(.pick(1), [many3], now: t0); c.openQuestion(many3, question: 2); c.setTyped(many3, question: 2, text: "a\u{7}"); let withProblem = c.formLine(many3)
            _ = c.handle(.pick(1), [many3], now: t0); return withProblem == "It has a character that can't be sent" && c.typedProblem(many3) == nil }())
    check("waiting answer typed: what is sent is drawn through the display escaping in the line under the choices, the folded words and the hint (a right-to-left override can't reorder it)",
          { var c = openState("q4"); c.setTyped(free, question: 0, text: "Safe\u{202E}evil"); let line = c.formLine(free) ?? ""
            return c.answerWords(free, question: 0) == "Safe⟦U+202E⟧evil" && line.contains("“Safe⟦U+202E⟧evil”") && !line.contains("\u{202E}")
              && c.hintLine([free], canClear: true).contains { $0.words == "Send “Safe⟦U+202E⟧evil”" || $0.words == "Send" } }())
    check("waiting answer typed: several long answers are named by their count, not as \"shown above\"",
          { let long3 = qrow("q10", [freeQuestion, Q(text: "Second?"), Q(text: "Third?")]); var c = openState("q10")
            for i in 0..<3 { c.setTyped(long3, question: i, text: String(repeating: "answer ", count: 12) + "\(i)") }
            return (c.formLine(long3) ?? "").hasPrefix("Sends your 3 answers to the session.") && !(c.formLine(long3) ?? "").contains("shown above") }(), "")
    // Tab is the list's only on an opened question that can be answered; anywhere else it goes up the responder chain
    check("waiting answer keys: Tab is taken only by the opened row's answerable question (a closed row, a read-only question, a permission, a closed list: not)",
          openState("q1").takesTab([one]) && !WaitingListState(open: true, selected: "q1").takesTab([one]) && !openState("q5").takesTab([qrow("q5", [hostingQuestion], place: .claudeApp, actions: .none, note: "x")])
          && !openState("w1").takesTab([Row(id: "w1", folder: "d", place: .terminal, kind: .permission, waitingFor: "1", summary: "ls", detail: WaitingDetailValue(fullText: "ls", lineCount: 1), actions: .ready, digest: "d")])
          && !WaitingListState(selected: "q1", expanded: "q1").takesTab([one]) && !WaitingListState(open: true).takesTab([one]) && !openState("zz").takesTab([one]))
    check("waiting answer keys: a digit pressed after Tab asked the typed field for the keyboard, before the field has it, is dropped (no pick); after the field is left it picks",
          { var c = openState("q1"); _ = c.handle(.nextQuestion, [one], now: t0); _ = c.handle(.pick(2), [one], now: t0); let dropped = c.answers(one) == nil
            c.fieldFocus(one, question: 0, has: true); _ = c.handle(.pick(2), [one], now: t0); let still = c.answers(one) == nil
            c.leaveField(one); _ = c.handle(.pick(2), [one], now: t0); return dropped && still && c.answers(one) == [.chose([1])] }())
    var pickAfter = openState("q1")
    pickAfter.setTyped(one, question: 0, text: "Something else")
    check("waiting answer typed: typing takes the question's answer from the choices; a pick takes it back (the text stays in the field, not sent)",
          pickAfter.answer(one, question: 0) == .typed("Something else") && { _ = pickAfter.handle(.pick(1), [one], now: t0); return pickAfter.answer(one, question: 0) == .chose([0]) && pickAfter.form("q1").typed[0] == "Something else" }())
    var cleared = openState("q1")
    _ = cleared.handle(.pick(3), [one], now: t0); cleared.setTyped(one, question: 0, text: "x"); cleared.setTyped(one, question: 0, text: "")
    check("waiting answer typed: emptying the field gives the choice back", cleared.answer(one, question: 0) == .chose([2]))
    check("waiting answer typed: Esc in the field gives the keyboard back to the list, Tab with one question goes to the field",
          { var c = openState("q1"); _ = c.handle(.nextQuestion, [one], now: t0); let tab = c.form("q1"); c.fieldFocus(one, question: 0, has: true); c.leaveField(one); return tab.focus == 0 && tab.focusTick == 1 && c.form("q1").focus == nil }())

    // ── the hint line and the keys on the chosen row, only the ones that work now ─────────────────────────────────────────
    func line(_ s: WaitingListState, _ rows: [Row]) -> [String] { s.hintLine(rows, canClear: true).map { "\($0.key) \($0.words)" } }
    /// A key pressed on a copy of the state (what the key asks of the app).
    func pressed(_ s: WaitingListState, _ k: WaitingKey, _ rows: [Row]) -> WaitingEffect? { var c = s; return c.handle(k, rows, now: t0) }
    check("waiting answer hints 2A: opened, nothing picked: 1–3 pick, ↩ Open session, Esc (no Send: it doesn't work yet)",
          line(openState("q1"), [one]) == ["1–3 pick", "↩ Open session", "Esc close list"], "\(line(openState("q1"), [one]))")
    var picked = openState("q1"); _ = picked.handle(.pick(2), [one], now: t0)
    check("waiting answer hints 2B: after a pick ⌘↩ Send “SQLite” joins, and the digits now change it", line(picked, [one]) == ["⌘↩ Send “SQLite”", "1–3 change", "↩ Open session", "Esc close list"], "\(line(picked, [one]))")
    check("waiting answer hints 2C: several questions: tick for a several-answer question, Tab names the next question, Send once whole",
          line(openState("q3"), [many]) == ["1–3 pick", "Tab next question", "↩ Open session", "Esc close list"]
          && { var c = openState("q3"); c.openQuestion(many, question: 1); return line(c, [many]) == ["1–4 tick", "Tab next question", "↩ Open session", "Esc close list"] }()
          && { var c = openState("q3"); _ = c.handle(.pick(1), [many], now: t0); _ = c.handle(.pick(1), [many], now: t0); c.openQuestion(many, question: 2); _ = c.handle(.pick(1), [many], now: t0)
               return line(c, [many]).contains("⌘↩ Send") }(), "\(line(m, [many]))")
    check("waiting answer hints: the chosen row only, and only while opened: another row, a closed row show no pick or send hint",
          { let other = qrow("q9", [dbQuestion]); var c = openState("q1"); _ = c.handle(.pick(1), [one, other], now: t0)
            return c.hints(for: other) == .none && WaitingListState(open: true, selected: "q1").hints(for: one).pick == 0 && !WaitingListState(open: true, selected: "q1").hints(for: one).send && c.hints(for: one).send }())
    check("waiting answer hints: a long answer is just \"Send\" in the line (the line under the choices has it whole)", { var c = openState("q4"); c.setTyped(free, question: 0, text: "Copy them, but mark each one as archived."); return line(c, [free]).contains("⌘↩ Send") }())
    check("waiting answer hints 2D: while the typed field has the keyboard the line names its own keys (Return a new line, Esc leaves the field), ⌘↩ Send only once there is an answer",
          { var c = openState("q4"); c.fieldFocus(free, question: 0, has: true); let before = line(c, [free]); c.setTyped(free, question: 0, text: "Copy them.")
            return c.fieldHasKeys && before == ["↩ new line (sent as a space)", "Esc leave the field"] && line(c, [free]) == ["⌘↩ Send", "↩ new line (sent as a space)", "Esc leave the field"] && !openState("q4").fieldHasKeys }(), "")

    // ── a question that can't be answered here: Open and Copy question (2E, 2G) ──────────────────────────────────────────
    let app = qrow("q5", [hostingQuestion], folder: "docs", place: .claudeApp, actions: .none, note: "cl_quick can't send an answer to a session that runs in the Claude app. Open it, or copy the question and its options.", waiting: "2 min", profile: "Main")
    var fb = openState("q5")
    check("waiting answer fallback: a Claude app session has no Send: the chord and the digits do nothing, no click mark, no form", !fb.canSend(app) && fb.handle(.allow, [app], now: t0) == nil && fb.handle(.pick(1), [app], now: t0) == nil && fb.clicked.isEmpty && fb.forms.isEmpty && !fb.sendEnabled(app))
    check("waiting answer fallback: …it can be copied: the question and its options as plain text, numbered as the session numbers them",
          fb.canCopy(app) && waitingQuestionCopyText(app) == "Where will it run?\n(pick one)\n1. Docker — Anywhere\n2. A server — One machine", waitingQuestionCopyText(app) ?? "nil")
    check("waiting answer fallback: C is Copy question for the chosen row (opened or not), and names itself in the hint line, with ↩ Open session and no Send",
          fb.handle(.copy, [app], now: t0) == .copy("q5") && line(fb, [app]) == ["C Copy question", "↩ Open session", "Space close the row", "Esc close list"]
          && pressed(WaitingListState(open: true, selected: "q5"), .copy, [app]) == .copy("q5") && fb.hints(for: app).copy, "\(line(fb, [app]))")
    let several = qrow("q6", [dbQuestion, hostingQuestion], actions: .none, note: "x")
    check("waiting answer fallback: several questions are copied one after another", waitingQuestionCopyText(several) == "Which database should the API use?\n(pick one)\n1. Postgres — Related data; needs a server\n2. SQLite — One file, nothing to run\n3. MySQL — Already used by dashboard\n\nWhere will it run?\n(pick one)\n1. Docker — Anywhere\n2. A server — One machine")
    let boardOnly = Row(id: "b1", folder: "tools", profile: "Main", place: .terminal, kind: .question, waitingFor: "3 min", summary: "Should the cache be cleared first?",
                        detail: WaitingDetailValue(fullText: "Should the cache be cleared first?\n- Yes\n- No", lineCount: 3), actions: .none)
    check("waiting answer fallback: a question known only by its words (the transcript's) is copied as those words; Send is never there",
          WaitingListState(open: true, selected: "b1").canCopy(boardOnly) && waitingQuestionCopyText(boardOnly) == "Should the cache be cleared first?\n- Yes\n- No" && !WaitingListState(open: true, selected: "b1", expanded: "b1").canSend(boardOnly))
    let noWords = Row(id: "b2", folder: "tools", place: .terminal, kind: .question, waitingFor: "1", summary: "Asks you a question", actions: .none)
    check("waiting answer fallback: a question with no words (nothing read) has nothing to copy", !WaitingListState(open: true, selected: "b2").canCopy(noWords) && pressed(WaitingListState(open: true, selected: "b2"), .copy, [noWords]) == nil)
    check("waiting answer fallback: a permission or a finished row has no Copy question", ![Row.Kind.permission, .finished, .failed].contains { k in
        WaitingListState(open: true, selected: "x").canCopy(Row(id: "x", folder: "d", place: .terminal, kind: k, waitingFor: "1", summary: "s", detail: WaitingDetailValue(fullText: "text", lineCount: 1), actions: .none)) })
    for (name, a) in [("sending", Row.ActionState.sending), ("sent", .sent), ("answered", .answered), ("answered in the session", .answeredInSession)] {
        let r = qrow("q7", [dbQuestion], actions: a, digest: "d-q7")
        var c = openState("q7")
        check("waiting answer: a row \(name) takes no Send and has nothing to copy", !c.canSend(r) && !c.canCopy(r) && c.handle(.allow, [r], now: t0) == nil && c.handle(.copy, [r], now: t0) == nil && c.clicked.isEmpty)
    }
    check("waiting answer: an answered row's hint line names no Send, C or Space (it can't be opened)",
          { let r = Row(id: "q8", folder: "d", place: .terminal, kind: .question, waitingFor: "1", summary: "?", detail: nil, actions: .answered, questions: [dbQuestion]); let c = openState("q8")
            return line(c, [r]) == ["↑↓ choose", "↩ Open session", "Esc close list"] }(), "")

    // ── nothing is written to the clipboard but by Copy question ─────────────────────────────────────────────────────────
    var written: [String] = []
    let kept = WaitingCopy.write
    WaitingCopy.write = { written.append($0) }
    var quiet = openState("q1")
    for k in [WaitingKey.pick(1), .pick(2), .nextQuestion, .up, .down, .toggle, .toggle, .showAll, .allow, .deny] { _ = quiet.handle(k, [one, app], now: t0) }
    check("waiting answer copy: picks, Tab, the arrows, Space, S and the chords never write the clipboard", written.isEmpty)
    WaitingCopy.copy(waitingQuestionCopyText(app) ?? "")
    check("waiting answer copy: Copy question writes the question as plain text, once, through the injected writer (the checks never touch the clipboard)", written == ["Where will it run?\n(pick one)\n1. Docker — Anywhere\n2. A server — One machine"])
    WaitingCopy.write = kept
}

/// The limit the module holds is the kit's (the module can't import the kit, so the panel's checks hold the two together).
private func waitingMaxAnswerBytesMatches() -> Bool {
    waitingMaxAnswerBytes == Waiting.Ask.maxAnswerBytes && Waiting.Ask.maxQuestions == 4
}

// MARK: - pictures of 2A to 2E, and the typed field's own keys

@MainActor func waitingAskViewChecks() {
    let width: CGFloat = 520, scale: CGFloat = 2
    let t0 = Date(timeIntervalSinceReferenceDate: 1000)
    func strip(_ rows: [Row]) -> WaitingStripValue {
        WaitingStripValue(needYou: rows.filter { $0.kind == .permission || $0.kind == .question }.count, waiting: rows.count, questions: rows.filter { $0.kind == .question }.count)
    }
    func section(_ rows: [Row], _ state: WaitingListState) -> some View {
        WaitingSectionView(strip: strip(rows), rows: rows, state: state, onOpen: { _ in }, onAllow: { _, _ in }, onDeny: { _, _ in }, onAsk: { _ in }, onToggle: { _ in }, onShowAll: {},
                           onClear: { _ in }, onClearAll: { _ in }, onSend: { _, _, _ in }, onCopy: { _ in })
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(width: width).fixedSize(horizontal: false, vertical: true)
            .background(QCColor.window)
            .environment(\.qcRendering, true).environment(\.colorScheme, .dark)
    }
    func draw(_ rows: [Row], _ state: WaitingListState) -> NSBitmapImageRep? {
        let r = ImageRenderer(content: section(rows, state)); r.scale = scale
        guard let cg = r.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg)
    }
    let dir = ProcessInfo.processInfo.environment["QC_WAITING_PNG_DIR"]
    func png(_ rep: NSBitmapImageRep?, _ name: String) {
        guard let dir, let rep, let data = rep.representation(using: .png, properties: [:]) else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }
    /// How many pixels are near a colour (within `d` on every channel).
    func near(_ rep: NSBitmapImageRep?, _ c: (Int, Int, Int), _ d: Int = 22) -> Int {
        guard let rep else { return 0 }
        var n = 0
        for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide {
            guard let p = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            if abs(Int(p.redComponent * 255) - c.0) <= d && abs(Int(p.greenComponent * 255) - c.1) <= d && abs(Int(p.blueComponent * 255) - c.2) <= d { n += 1 }
        } }
        return n
    }
    let accent = (217, 119, 87), green = (48, 209, 88)

    // 2A, 2B: one question, nothing picked / SQLite picked
    let one = qrow("q1", [dbQuestion])
    let a2 = openState("q1")
    var b2 = openState("q1"); _ = b2.handle(.pick(2), [one], now: t0)
    let pic2A = draw([one], a2), pic2B = draw([one], b2)
    png(pic2A, "2A-one-question-nothing-picked"); png(pic2B, "2B-a-choice-made")
    check("waiting answer pictures 2A, 2B: the opened question is drawn (nothing picked, then SQLite)", pic2A != nil && pic2B != nil && pic2A!.pixelsHigh > 150)
    check("waiting answer pictures 2B: the pick fills its mark (the accent appears), nothing is filled before the pick", near(pic2B, accent) > near(pic2A, accent) + 80 && near(pic2A, accent, 12) < 40, "\(near(pic2A, accent)) \(near(pic2B, accent))")
    check("waiting answer pictures 2B: the line under the choices is there once something is picked (the picture is taller than before the pick or as tall, never shorter)", pic2B!.pixelsHigh >= pic2A!.pixelsHigh - 2)

    // 2C: three questions, the first answered (folded), the second several-answer with two ticked, the third waiting
    let many = qrow("q3", [dbQuestion, featuresQuestion, hostingQuestion], folder: "api", waiting: "4 min", profile: "Main")
    var c2 = openState("q3"); _ = c2.handle(.pick(1), [many], now: t0); _ = c2.handle(.pick(1), [many], now: t0); _ = c2.handle(.pick(2), [many], now: t0)
    let pic2C = draw([many], c2)
    png(pic2C, "2C-several-questions")
    check("waiting answer pictures 2C: three questions drawn, the answered one folded: taller than a single question, shorter than all three open", pic2C != nil && pic2C!.pixelsHigh > pic2A!.pixelsHigh && near(pic2C, green) > 8, "\(String(describing: pic2C?.pixelsHigh)) \(near(pic2C, green))")

    // 2D: a question with no options, a typed answer
    let free = qrow("q4", [freeQuestion], folder: "scripts", profile: "Main")
    var d2 = openState("q4"); d2.setTyped(free, question: 0, text: "Copy them, but mark each one as archived.")
    let pic2D = draw([free], d2)
    png(pic2D, "2D-no-options-typed-answer")
    check("waiting answer pictures 2D: the typed answer is drawn in its box", pic2D != nil)

    // 2E: after Send, and when it can't be answered here
    let qs = [dbQuestion]
    let sending = Row(id: "e1", folder: "dashboard", profile: "Work", place: .terminal, kind: .question, waitingFor: "3 min", summary: "Which database should the API use? · SQLite",
                      detail: qrow("e1", qs).detail, actions: .sent, digest: "d-e1", questions: qs)
    let answered = Row(id: "e2", folder: "dashboard", profile: "Work", place: .terminal, kind: .question, waitingFor: "3 min", summary: "Which database should the API use? · SQLite",
                       detail: nil, actions: .answered, questions: qs)
    let inSession = Row(id: "e3", folder: "api", profile: "Main", place: .terminal, kind: .question, waitingFor: "5 min", summary: "Which features should the first release include?",
                        detail: nil, actions: .answeredInSession, questions: [featuresQuestion])
    let app = qrow("e4", [hostingQuestion], folder: "docs", place: .claudeApp, actions: .none, note: "cl_quick can't send an answer to a session that runs in the Claude app. Open it, or copy the question and its options.", waiting: "2 min", profile: "Main")
    let tools = qrow("e5", [Q(text: "Should the cache be cleared first?", options: [opt("Yes"), opt("No")])], folder: "tools", actions: .none,
                     note: "Waited as long as it could for an answer here. The question is still open in the session.", profile: "Main")
    let rows2E = [sending, answered, inSession, app, tools]
    let pic2E = draw(rows2E, WaitingListState(open: true))
    png(pic2E, "2E-after-send-and-fallbacks")
    check("waiting answer pictures 2E: five rows (Sending…, Answered, Answered in the session, a Claude app session, a wait that ran out) are drawn, the green Answered tag among them",
          pic2E != nil && near(pic2E, green) > 8 && near(pic2A, green) == 0, "\(near(pic2E, green))")
    // the same rows opened: the fallback keeps Open and Copy question, the form is read-only
    var open4 = WaitingListState(open: true, selected: "e4", expanded: "e4")
    open4.selected = "e4"
    let pic2G = draw([app], open4)
    png(pic2G, "2G-read-only-with-copy")
    check("waiting answer pictures 2G: a question that can only be read is drawn with its choices and no marks", pic2G != nil && near(pic2G, accent, 12) < 40, "\(near(pic2G, accent, 12))")

    // ── the typed field's own keys, on a view in a window that is never shown ───────────────────────────────────────────────
    final class Other: NSView { override var acceptsFirstResponder: Bool { true } }
    func ev(_ type: NSEvent.EventType, _ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = [], rep: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: rep, keyCode: code)!
    }
    let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.borderless], backing: .buffered, defer: true)
    let tv = WaitingAnswerTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 40)), other = Other(frame: NSRect(x: 210, y: 0, width: 50, height: 20))
    win.contentView?.addSubview(tv); win.contentView?.addSubview(other)
    var sent = 0, left = 0, tabbed = 0, texts: [String] = [], focus: [Bool] = []
    tv.onSend = { sent += 1 }; tv.onLeave = { left += 1 }; tv.onTab = { tabbed += 1 }; tv.onChange = { texts.append($0) }; tv.onFocus = { focus.append($0) }
    let cmdRet = ev(.keyDown, 36, "\r", .command)
    _ = win.makeFirstResponder(other)
    check("waiting answer field: while another view has the keyboard ⌘↩ is not the field's (nothing sent)", tv.performKeyEquivalent(with: cmdRet) == false && sent == 0)
    check("waiting answer field: taking the keyboard says so", win.makeFirstResponder(tv) && win.firstResponder === tv && focus.last == true)
    check("waiting answer field: ⌘↩ sends (once; the keypad's Enter too); a held one does not send again; ⌥⌘↩ and ⇧⌘↩ are not it",
          tv.performKeyEquivalent(with: cmdRet) == true && sent == 1 && tv.performKeyEquivalent(with: ev(.keyDown, 36, "\r", .command, rep: true)) == true && sent == 1
          && tv.performKeyEquivalent(with: ev(.keyDown, 76, "\r", .command)) == true && sent == 2
          && tv.performKeyEquivalent(with: ev(.keyDown, 36, "\r", [.command, .option])) == false && tv.performKeyEquivalent(with: ev(.keyDown, 36, "\r", [.command, .shift])) == false && sent == 2, "\(sent)")
    tv.string = "Copy them."
    tv.setSelectedRange(NSRange(location: tv.string.count, length: 0))
    tv.insertNewline(nil)
    check("waiting answer field: Return makes a new line and sends nothing", tv.string == "Copy them.\n" && sent == 2 && texts.last == "Copy them.\n", "\(tv.string.debugDescription) \(texts)")
    tv.insertTab(nil)
    check("waiting answer field: Tab leaves for the next question (no tab character typed)", tabbed == 1 && tv.string == "Copy them.\n")
    tv.cancelOperation(nil)
    check("waiting answer field: Esc leaves the field first (the list takes the keyboard back; the field sends nothing and closes nothing)", left == 1 && sent == 2)
    tv.keyDown(with: ev(.keyDown, 53, "\u{1B}"))
    check("waiting answer field: …through the key event too", left == 2, "\(left)")
    check("waiting answer field: the keyboard going to another view says so", win.makeFirstResponder(other) && focus.last == false)
}

// MARK: - the merge and the model

func waitingAskLogicChecks() {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("cl_quick-waitask-\(UUID().uuidString.prefix(8))")
    try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }
    func mkdir(_ p: String) { try? fm.createDirectory(atPath: p, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
    func write(_ p: String, _ s: String, mode: Int = 0o600) {
        mkdir((p as NSString).deletingLastPathComponent)
        try? fm.removeItem(atPath: p)
        fm.createFile(atPath: p, contents: Data(s.utf8), attributes: [.posixPermissions: mode])
    }
    func text(_ p: String) -> String { fm.contents(atPath: p).map { String(decoding: $0, as: UTF8.self) } ?? "" }
    func exists(_ p: String) -> Bool { var st = stat(); return lstat(p, &st) == 0 }
    func mode(_ p: String) -> Int { ((try? fm.attributesOfItem(atPath: p))?[.posixPermissions] as? NSNumber)?.intValue ?? -1 }
    func payload(_ o: [String: Any]) -> String { String(decoding: (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data(), as: UTF8.self) }
    func requestFile(id: String, session: String, input: [String: Any], claude: Int32 = getpid(), helper: Int32 = getpid(), time: Date = Date(), cap: Int = 0) -> String {
        let o: [String: Any] = ["hook_event_name": "PermissionRequest", "session_id": session, "tool_name": "AskUserQuestion", "cwd": "/work/dashboard", "tool_input": input, "permission_mode": "default"]
        return "a1\t\(id)\t\(Int64(time.timeIntervalSince1970 * 1000))\t\(helper)\t\(claude)\tttys007\t\(cap)\n" + payload(o)
    }
    func parsed(_ s: String) -> Waiting.Ask.Request { Waiting.Ask.Request.parse(Data(s.utf8))! }
    func rawQ(_ text: String, header: String = "", multi: Bool = false, _ options: [(String, String)]) -> [String: Any] {
        ["question": text, "header": header, "multiSelect": multi, "options": options.map { ["label": $0.0, "description": $0.1] }]
    }
    let db = rawQ("Which database should the API use?", header: "Database", [("Postgres", "Related data; needs a server"), ("SQLite", "One file, nothing to run"), ("MySQL", "Already used by dashboard")])
    let features = rawQ("Which features should the first release include?", header: "Features", multi: true, [("Sign-in", "Email and password"), ("Reports", "A weekly summary"), ("Billing", "Needs a payment provider"), ("Export", "CSV and PDF")])
    let hosting = rawQ("Where will it run?", header: "Hosting", [("Docker", "Anywhere"), ("A server", "One machine")])
    let none = WaitingRowValue.ActionState.none

    // ── the merge ────────────────────────────────────────────────────────────────────────────────────────────────────────
    do {
        let now = Date()
        func qreq(_ id: String, _ session: String, _ qs: [[String: Any]], ago: TimeInterval = 120, pid: Int32 = 500) -> Waiting.Ask.Request {
            parsed(requestFile(id: id, session: session, input: ["questions": qs], claude: pid, time: now.addingTimeInterval(-ago)))
        }
        func brow(_ session: String, _ r: Waiting.Reason, ago: TimeInterval, pid: Int32? = 500, entry: String? = "cli") -> Waiting.Row {
            Waiting.Row(session: session, reason: r, since: now.addingTimeInterval(-ago), cwd: "/work/dashboard", pid: pid, attended: true, entrypoint: entry)
        }
        func p(board: [Waiting.Row] = [], requests: [Waiting.Ask.Request] = []) -> WaitingProfileInput {
            WaitingProfileInput(id: "main", name: "Main", folder: "/home/.claude-main", board: board, requests: requests)
        }
        func merged(_ ps: [WaitingProfileInput], states: [String: WaitingRowValue.ActionState] = [:], ended: [String: WaitingEnd] = [:], words: [String: String] = [:], at: Date? = nil) -> WaitingMerged {
            WaitingMerge.merge(ps, now: at ?? now, states: states, ended: ended, answerWords: words)
        }
        let r1 = qreq("r1", "s1", [db])
        let a = merged([p(requests: [r1])])
        check("question merge: a session's question with its request is ONE question row in the terminal, ready to answer, with its choices as the form draws them",
              a.rows.count == 1 && a.rows[0].kind == .question && a.rows[0].actions == .ready && a.rows[0].place == .terminal && a.rows[0].digest == r1.digest
              && a.rows[0].questions == [Q(header: "Database", text: "Which database should the API use?", options: [opt("Postgres", "Related data; needs a server"), opt("SQLite", "One file, nothing to run"), opt("MySQL", "Already used by dashboard")])]
              && a.rows[0].summary == "Which database should the API use?" && a.rows[0].note == nil && a.rows[0].warning == nil, "\(a.rows)")
        check("question merge: its binding names the request and the digest it showed; the strip counts it as a question that needs you",
              a.bindings[a.rows[0].id]?.request == "r1" && a.bindings[a.rows[0].id]?.digest == r1.digest && a.strip == WaitingStripValue(needYou: 1, waiting: 1, questions: 1), "\(a.strip)")
        check("question merge: the detail has the question and its choices as plain text, the folder and the mode",
              a.rows[0].detail?.fullText == "Which database should the API use?\n(pick one)\n1. Postgres — Related data; needs a server\n2. SQLite — One file, nothing to run\n3. MySQL — Already used by dashboard"
              && a.rows[0].detail?.folderPath?.hasSuffix("/work/dashboard") == true && a.rows[0].detail?.mode == "Ask before changes")
        for reason in [Waiting.Reason.question, .needsPermission] {
            let covered = merged([p(board: [brow("s1", reason, ago: 114)], requests: [r1])])
            check("question merge: the board's \(reason.rawValue) row, told about 6 s after the ask, is the same wait: one row, still answerable", covered.rows.count == 1 && covered.rows[0].actions == .ready && covered.rows[0].kind == .question, "\(covered.rows)")
        }
        let moved = merged([p(board: [brow("s1", .finished, ago: 60)], requests: [r1])])
        check("question merge: a finished turn told long after the question is old news: the request is dropped", moved.rows.map(\.kind) == [.finished])
        let state = merged([p(requests: [r1])], states: [a.rows[0].id: .sent], words: [a.rows[0].id: "SQLite"])
        check("question merge: the row carries Sending… (sent) and says \"question · answer\" meanwhile", state.rows[0].actions == .sent && state.rows[0].summary == "Which database should the API use? · SQLite", state.rows[0].summary)
        let three = merged([p(requests: [qreq("r3", "s3", [db, features, hosting])])])
        check("question merge: several questions: the first is the line, \"+2 more\" after it; the three are the form's, the folder is the row's", three.rows[0].summary == "Which database should the API use? +2 more" && three.rows[0].questions?.count == 3
              && three.rows[0].questions?[1].multiple == true && three.rows[0].actions == .ready)
        let desk = merged([p(board: [brow("s2", .question, ago: 100, entry: "claude-desktop")], requests: [qreq("r2", "s2", [hosting])])])
        check("question merge: a Claude app session's question can be read but not answered: no Send, no digest, the plain words about it, its choices still there",
              desk.rows.count == 1 && desk.rows[0].place == .claudeApp && desk.rows[0].actions == none && desk.rows[0].digest == nil && desk.rows[0].questions?.count == 1
              && desk.rows[0].note == "cl_quick can't send an answer to a session that runs in the Claude app. Open it, or copy the question and its options.", "\(desk.rows)")
        let five = merged([p(requests: [qreq("r5", "s5", [db, features, hosting, rawQ("Four?", [("a", ""), ("b", "")]), rawQ("Five?", [("a", ""), ("b", "")])])])])
        check("question merge: a question the kit can't answer (five questions) is read-only with the plain words, its questions still drawn for copying",
              five.rows[0].actions == none && five.rows[0].digest == nil && five.rows[0].note == "cl_quick can't send an answer to this question. Open the session, or copy the question and its options." && five.rows[0].questions?.count == 5)
        let twin = merged([p(requests: [qreq("r6", "s6", [rawQ("Same?", [("a", ""), ("a", "")])])])])
        check("question merge: two options with one label can't be told apart: read-only", twin.rows[0].actions == none && twin.rows[0].questions?[0].options.count == 2)
        let secret = merged([p(requests: [qreq("r7", "s7", [rawQ("Which key?", [("TOKEN=abc123xyz", ""), ("Another", "")])])])])
        check("question merge: an option whose label a secret mask would change is never offered (what is sent must be what was shown): read-only", secret.rows[0].actions == none && secret.rows[0].digest == nil
              && secret.rows[0].questions?[0].options[0].label.contains("abc123xyz") == false)
        check("question merge: a read-only question (a Claude app session, five questions, a masked label) has no digest on its row and none on its binding, so no answer can be bound to it",
              [desk, five, secret].allSatisfy { $0.rows[0].digest == nil && $0.bindings[$0.rows[0].id]?.digest == nil && $0.bindings[$0.rows[0].id]?.request != nil }
              && a.bindings[a.rows[0].id]?.digest == a.rows[0].digest)
        let bidi = qreq("r8", "s8", [rawQ("Pick one", [("Safe\u{202E}evil", "d\u{200B}x"), ("Other", "")])])
        let bm = merged([p(requests: [bidi])])
        check("question merge: a right-to-left override or an invisible character in a label or a description is drawn as its code, and the answer sent is the label as it came",
              bm.rows[0].questions?[0].options[0].label == "Safe⟦U+202E⟧evil" && bm.rows[0].questions?[0].options[0].detail == "d⟦U+200B⟧x" && bm.rows[0].actions == .ready
              && WaitingModel.answerWords(bidi, [.chose([0])]) == ["Safe\u{202E}evil"], "\(bm.rows[0].questions as Any)")
        check("question merge: a label with a line break is shown with a mark and, as the helper takes no line break in an answer, is read-only",
              merged([p(requests: [qreq("r9", "s9", [rawQ("Pick", [("a\nb", ""), ("c", "")])])])]).rows[0].actions == none)
        let perm = parsed(requestFile(id: "rp", session: "sp", input: ["command": "npm test"], time: now.addingTimeInterval(-60)).replacingOccurrences(of: "AskUserQuestion", with: "Bash"))
        let both = merged([p(requests: [perm, r1])])
        check("question merge: a permission and a question in one profile are two rows, each its own kind", Set(both.rows.map(\.kind)) == [.permission, .question] && both.rows.count == 2)

        // after the end: Answered, Answered in the session, and the wait that ran out
        let rid = a.rows[0].id
        let at = now.addingTimeInterval(-1)
        let ans = merged([p(board: [brow("s1", .needsPermission, ago: 3)])], ended: ["main|s1": WaitingEnd(at: at, word: .answered, question: r1)], words: [rid: "SQLite"])
        check("question end: answered by cl_quick: one \"Answered\" row for a few seconds, the same id, no keys, \"question · answer\", the board's twin not shown",
              ans.rows.count == 1 && ans.rows[0].actions == .answered && ans.rows[0].id == rid && ans.rows[0].detail == nil && ans.rows[0].digest == nil && ans.rows[0].summary.hasSuffix("· SQLite"), "\(ans.rows)")
        let gone = merged([p()], ended: ["main|s1": WaitingEnd(at: at, word: .answered, question: r1)], at: now.addingTimeInterval(WaitingEnd.answeredSeconds))
        check("question end: …and gone after a few seconds (4)", gone.rows.isEmpty && WaitingEnd.answeredSeconds == 4)
        let inSess = merged([p()], ended: ["main|s1": WaitingEnd(at: at, word: .elsewhere, question: r1)])
        check("question end: the person got there first (elsewhere): \"Answered in the session\", no answer in its line", inSess.rows.count == 1 && inSess.rows[0].actions == .answeredInSession && inSess.rows[0].summary == "Which database should the API use?")
        check("question end: a permission that ended answered or elsewhere leaves no such row (only questions do)",
              merged([p()], ended: ["main|s1": WaitingEnd(at: at, word: .answered)]).rows.isEmpty && merged([p()], ended: ["main|s1": WaitingEnd(at: at, word: .elsewhere)]).rows.isEmpty)
        for (w, words) in [(Waiting.Ask.End.timedOut, "Waited as long as it could for an answer here. The question is still open in the session."),
                           (.gone, "cl_quick lost track of this question. It is still open in the session."),
                           (.ignored, "cl_quick couldn't send that answer. The question is still open in the session.")] {
            let kept = merged([p(board: [brow("s1", .needsPermission, ago: 3)])], ended: ["main|s1": WaitingEnd(at: at, word: w, question: r1)])
            check("question end: a question that ended \(w.rawValue) while the session still waits stays as a read-only row with the plain words (Open, Copy question)",
                  kept.rows.count == 1 && kept.rows[0].kind == .question && kept.rows[0].actions == none && kept.rows[0].digest == nil && kept.rows[0].note == words && kept.rows[0].questions?.count == 1
                  && kept.rows[0].id.hasSuffix("|s1|needsPermission"), "\(kept.rows)")
        }
        let newer = merged([p(board: [brow("s1", .needsPermission, ago: -3)])], ended: ["main|s1": WaitingEnd(at: at.addingTimeInterval(-10), word: .timedOut, question: r1)])
        check("question end: a wait that began after the end is a new wait, not the old question", newer.rows.count == 1 && newer.rows[0].kind == .permission && newer.rows[0].note == nil)
        check("question end: no board row (the session is gone) and the wait ran out: nothing is left", merged([p()], ended: ["main|s1": WaitingEnd(at: at, word: .timedOut, question: r1)]).rows.isEmpty)
        check("question end: ends that were answered are remembered briefly, the others as long as the row can stand",
              WaitingEnd(at: now, word: .answered, question: r1).memory < 3600 && WaitingEnd(at: now, word: .timedOut, question: r1).memory > 3600)
    }

    // ── the model, on the kit's real listener ────────────────────────────────────────────────────────────────────────────
    let root = tmp.appendingPathComponent("support").appendingPathComponent("waiting")
    let paths = WaitingPaths(root: root)
    let beat = DispatchQueue(label: "waiting-ask-check-beat")
    let sys = ModelSys()
    let f1 = tmp.appendingPathComponent("claude-q").path
    mkdir(f1); write(f1 + "/settings.json", "{}\n", mode: 0o644)
    let k1 = WaitingPaths.key(folder: f1)
    let ask = paths.ask(k1)
    let emptyManaged = Waiting.Managed(file: tmp.path + "/none/managed.json", dropIns: tmp.path + "/none/d", plists: [])
    var clock: TimeInterval = 0
    var cfg = WaitingModel.Config()
    cfg.paths = paths; cfg.app = nil; cfg.alive = { _ in true }; cfg.system = sys.system; cfg.beatQueue = beat; cfg.startedAt = { _ in nil }; cfg.watchesWake = false
    cfg.every = 3600; cfg.settingsEvery = 3600; cfg.claude = { "/fake/claude" }; cfg.version = { _ in "2.1.340 (Claude Code)" }; cfg.managed = emptyManaged; cfg.noticeSeconds = 0.3
    cfg.now = { Date().addingTimeInterval(clock) }
    let model = WaitingModel(config: cfg)
    let profile = WaitingProfile(id: "q", name: "Q", folder: f1, isDefault: false)
    let oldHelper = "#!/bin/zsh\n# an earlier cl_quick's ask helper\n"
    write(paths.askHelper, oldHelper, mode: 0o700)
    model.start(profiles: [profile]); model.lookNow()
    check("question model: Waiting on you off: no listener, so no question is asked or listed, no questions stamp, and an old helper is left alone",
          model.listenerSnapshot.isEmpty && !exists(ask + "/questions") && !exists(ask + "/heartbeat") && model.snapshot.rows.isEmpty && text(paths.askHelper) == oldHelper)
    func turnOn() -> Bool {
        model.askToTurnOn("q")
        let done = DispatchSemaphore(value: 0)
        var ok = false
        model.allowTurnOn("q") { ok = $0; done.signal() }
        _ = spinUntil(20) { done.wait(timeout: .now()) == .success }
        return ok
    }
    check("question model: Allow turns it on", turnOn())
    model.lookNow()
    check("question model: turned on, the listener asks for questions (the kit's opt-in: one listener for the folder, includesQuestions), and its stamp is there, owner only",
          model.listenerSnapshot == [k1: true] && exists(ask + "/questions") && mode(ask + "/questions") == 0o600 && exists(ask + "/heartbeat"), "\(model.listenerSnapshot)")
    write(paths.askHelper, oldHelper, mode: 0o700)
    model.lookNow()
    check("question model: an ask helper from an earlier cl_quick is rewritten to the vendored kit's at the next look, for a folder that has it on, owner only and runnable",
          text(paths.askHelper) == Waiting.Ask.helperScript && mode(paths.askHelper) == 0o700 && WaitingSetup.askHelperIsCurrent(paths.askHelper))
    let current = text(paths.askHelper)
    model.lookNow()
    check("question model: …and an up-to-date helper is left alone", text(paths.askHelper) == current)

    func put(_ id: String, session: String, _ qs: [[String: Any]], ago: TimeInterval = 30) -> String {
        let body = requestFile(id: id, session: session, input: ["questions": qs], time: Date().addingTimeInterval(clock - ago))
        write(ask + "/req/" + id, body)
        return body
    }
    func rowFor(_ id: String) -> WaitingRowValue? { model.snapshot.rows.first { $0.id.hasSuffix("|" + id) } }
    func helperEnds(_ id: String, _ word: String) {
        write(ask + "/end/" + id, word + "\n")
        try? fm.removeItem(atPath: ask + "/req/" + id); try? fm.removeItem(atPath: ask + "/ans/" + id)
    }
    /// The answer file as the kit's parser would read it: the first line's word and digest, then each answer decoded from base64.
    func answerFile(_ id: String) -> (digest: String, answers: [String])? {
        let lines = text(ask + "/ans/" + id).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count >= 3, lines.last == "", lines[0].hasPrefix(Waiting.Ask.answerWord + " ") else { return nil }
        let answers = lines.dropFirst().dropLast().compactMap { Data(base64Encoded: $0).map { String(decoding: $0, as: UTF8.self) } }
        return (String(lines[0].dropFirst(Waiting.Ask.answerWord.count + 1)), answers)
    }

    // one question, one choice: ready → sending → sent, the file in the kit's own form, then "Answered"
    let bodyA = put("qa", session: "sa", [db])
    model.lookNow()
    let ra = rowFor("qa")
    check("question model: a question request is one row with Send ready, the strip counts a question that needs you",
          model.snapshot.rows.count == 1 && ra?.kind == .question && ra?.actions == .ready && ra?.questions?.count == 1 && model.snapshot.strip == WaitingStripValue(needYou: 1, waiting: 1, questions: 1), "\(model.snapshot.rows)")
    var seen: [WaitingRowValue.ActionState] = []
    let watch = model.$rows.sink { rows in if let r = rows.first(where: { $0.id == ra?.id }), seen.last != r.actions { seen.append(r.actions) } }
    spin(0.1)
    model.send(ra?.id ?? "", digest: ra?.digest, answers: [.chose([1])]); _ = model.sync { 0 }; spin(0.2)
    let digestA = Waiting.Ask.Request.sha256(Data(bodyA.utf8))
    check("question model: Send writes the kit's answer form for exactly the request shown (read back and compared with the kit's own), owner only",
          text(ask + "/ans/qa") == Waiting.Ask.answerForm(digest: digestA, answers: ["SQLite"]) && answerFile("qa")?.digest == digestA && answerFile("qa")?.answers == ["SQLite"] && mode(ask + "/ans/qa") == 0o600, text(ask + "/ans/qa"))
    check("question model: the row went ready → sending → sent (never \"Answered\" before the session says so), its line says \"question · answer\"",
          seen == [.ready, .sending, .sent] && rowFor("qa")?.summary == "Which database should the API use? · SQLite", "\(seen) \(String(describing: rowFor("qa")?.summary))")
    model.send(ra?.id ?? "", digest: ra?.digest, answers: [.chose([0])]); _ = model.sync { 0 }
    check("question model: a second Send on a row already sent answers nothing more", answerFile("qa")?.answers == ["SQLite"])
    helperEnds("qa", "answered"); model.lookNow(); spin(0.1)
    check("question model: when the session has taken the answer the row says Answered (green tag), no keys, the same row", rowFor("qa")?.actions == .answered && rowFor("qa")?.detail == nil && model.snapshot.rows.count == 1, "\(model.snapshot.rows)")
    watch.cancel()
    clock = 5; model.lookNow()
    check("question model: …and it is gone a few seconds later", model.snapshot.rows.isEmpty && model.snapshot.strip == WaitingStripValue(needYou: 0, waiting: 0), "\(model.snapshot.rows)")

    // a typed answer, as typed; blank and format-only ones refused
    let bodyB = put("qb", session: "sb", [rawQ("The migration needs a decision I can’t make from the code.", [])])
    model.lookNow()
    let rb = rowFor("qb")
    model.send(rb?.id ?? "", digest: rb?.digest, answers: [.typed("Copy them, but mark each one as archived.")]); _ = model.sync { 0 }
    check("question model: a typed answer goes as typed, in the kit's form", answerFile("qb")?.answers == ["Copy them, but mark each one as archived."]
          && text(ask + "/ans/qb") == Waiting.Ask.answerForm(digest: Waiting.Ask.Request.sha256(Data(bodyB.utf8)), answers: ["Copy them, but mark each one as archived."]))
    helperEnds("qb", "answered"); model.lookNow()
    for (name, typed) in [("an empty", ""), ("a blank", "   "), ("a zero-width-space-only", "\u{200B}"), ("an over-limit", String(repeating: "x", count: 2001)), ("a control-character", "a\u{7}b")] {
        let id = "qblank\(name.count)"
        _ = put(id, session: "sx\(name.count)", [rawQ("Anything?", [])]); model.lookNow()
        let r = rowFor(id)
        model.send(r?.id ?? "", digest: r?.digest, answers: [.typed(typed)]); _ = model.sync { 0 }; spin(0.1)
        check("question model: \(name) typed answer is refused: nothing written, a plain notice, the row can't be sent again", !exists(ask + "/ans/" + id) && (model.notice ?? "").hasPrefix("That answer couldn't be sent") && rowFor(id)?.actions == none, "\(String(describing: model.notice))")
        helperEnds(id, "gone"); model.lookNow()
    }

    // several choices, several questions
    _ = put("qd", session: "sd", [features]); model.lookNow()
    let rd = rowFor("qd")
    model.send(rd?.id ?? "", digest: rd?.digest, answers: [.chose([1, 0])]); _ = model.sync { 0 }
    check("question model: several choices go as one answer, the labels joined with \", \" in the order of the options (whichever was ticked first)", answerFile("qd")?.answers == ["Sign-in, Reports"], "\(String(describing: answerFile("qd")))")
    helperEnds("qd", "answered"); model.lookNow()
    _ = put("qe", session: "se", [db, features, hosting]); model.lookNow()
    let re = rowFor("qe")
    model.send(re?.id ?? "", digest: re?.digest, answers: [.chose([0]), .chose([0, 1]), .chose([1])]); _ = model.sync { 0 }
    check("question model: three questions: one answer line each, in the order of the questions", answerFile("qe")?.answers == ["Postgres", "Sign-in, Reports", "A server"], "\(String(describing: answerFile("qe")))")
    helperEnds("qe", "answered"); model.lookNow()
    _ = put("qf", session: "sf", [db, hosting]); model.lookNow()
    let rf = rowFor("qf")
    model.send(rf?.id ?? "", digest: rf?.digest, answers: [.chose([0])]); _ = model.sync { 0 }; spin(0.1)
    check("question model: a count of answers that differs from the questions writes nothing", !exists(ask + "/ans/qf") && rowFor("qf")?.actions == none)
    helperEnds("qf", "gone"); model.lookNow()
    for (name, bad) in [("a place that is no option", [WaitingAnswer.chose([7])]), ("a place twice", [.chose([1, 1])]), ("no place", [.chose([])]), ("two places for a single choice", [.chose([0, 1])])] {
        let id = "qbad\(name.count)"
        _ = put(id, session: "sb\(name.count)", [db]); model.lookNow()
        let r = rowFor(id)
        model.send(r?.id ?? "", digest: r?.digest, answers: bad); _ = model.sync { 0 }; spin(0.1)
        check("question model: \(name) is refused by the kit's own rules: nothing written", !exists(ask + "/ans/" + id) && rowFor(id)?.actions == none)
        helperEnds(id, "gone"); model.lookNow()
    }

    // the digest
    _ = put("qg", session: "sg", [db]); model.lookNow()
    let rg = rowFor("qg")
    model.send(rg?.id ?? "", digest: "not-the-digest", answers: [.chose([0])]); _ = model.sync { 0 }; spin(0.1)
    check("question model: a digest that isn't the request's writes nothing and says it changed", !exists(ask + "/ans/qg") && (model.notice ?? "").contains("changed after it was shown"), "\(String(describing: model.notice))")
    helperEnds("qg", "gone"); model.lookNow()
    _ = put("qh", session: "sh", [db]); model.lookNow()
    let rh = rowFor("qh")
    model.send(rh?.id ?? "", digest: nil, answers: [.chose([0])]); _ = model.sync { 0 }; spin(0.1)
    check("question model: no digest (the row isn't on screen) writes nothing and says so", !exists(ask + "/ans/qh") && (model.notice ?? "").contains("no longer on screen"))
    helperEnds("qh", "gone"); model.lookNow()
    // rewritten after the row showed it: the same words whether a look before the click read the rewrite (it saw the file gone between) or
    // only the answer's refusal tells (rewritten in one step; the permissions' checks, waitinglogic.swift, have the case between)
    let changedWords = "That question changed after it was shown, so it wasn't answered. Look at it again in the session."
    let another = [rawQ("Which cache should it use?", [("Redis", ""), ("Memcached", "")])]
    _ = put("qiw", session: "siw", [db]); model.lookNow()
    let riw = rowFor("qiw")
    try? fm.removeItem(atPath: ask + "/req/qiw"); model.lookNow()
    _ = put("qiw", session: "siw", another); model.lookNow()
    model.send(riw?.id ?? "", digest: riw?.digest, answers: [.chose([0])]); _ = model.sync { 0 }; spin(0.1)
    check("question model: a request rewritten after the row showed it is never answered by an answer meant for the old one (a look read it before: nothing written, a notice, as for a permission)", !exists(ask + "/ans/qiw") && rowFor("qiw")?.actions == none && model.notice == changedWords, "\(String(describing: model.notice))")
    helperEnds("qiw", "gone"); model.lookNow()
    spinUntil(3) { model.notice == nil }
    _ = put("qi", session: "si", [db]); model.lookNow()
    let ri = rowFor("qi")
    write(ask + "/.rewrite", requestFile(id: "qi", session: "si", input: ["questions": another], time: Date().addingTimeInterval(clock - 30)))
    check("question model: (set-up) a request is rewritten in one step", rename(ask + "/.rewrite", ask + "/req/qi") == 0)
    model.send(ri?.id ?? "", digest: ri?.digest, answers: [.chose([0])]); _ = model.sync { 0 }; spin(0.1)
    check("question model: …nor when only the answer's refusal tells: the same notice", !exists(ask + "/ans/qi") && rowFor("qi")?.actions == none && model.notice == changedWords, "\(String(describing: model.notice))")
    helperEnds("qi", "gone"); model.lookNow()

    // what the row says of a sent answer is drawn through the display escaping; what goes is the raw text
    let rawText = "Safe\u{202E}evil"
    _ = put("qw", session: "sw", [rawQ("Anything to add?", [])]); model.lookNow()
    let rw = rowFor("qw")
    model.send(rw?.id ?? "", digest: rw?.digest, answers: [.typed(rawText)]); _ = model.sync { 0 }
    check("question model: a typed answer with a right-to-left override goes as typed, and the row's line draws it escaped (Sending… / Answered can't be reordered)",
          answerFile("qw")?.answers == [rawText] && rowFor("qw")?.summary == "Anything to add? · Safe⟦U+202E⟧evil" && rowFor("qw")?.summary.contains("\u{202E}") == false, "\(String(describing: rowFor("qw")?.summary))")
    helperEnds("qw", "answered"); model.lookNow()
    check("question model: …and so does the \"Answered\" row", rowFor("qw")?.actions == .answered && rowFor("qw")?.summary.contains("\u{202E}") == false && rowFor("qw")?.summary.hasSuffix("Safe⟦U+202E⟧evil") == true)
    _ = put("qx", session: "sx", [rawQ("Pick one", [(rawText, ""), ("Other", "")])]); model.lookNow()
    let rx = rowFor("qx")
    model.send(rx?.id ?? "", digest: rx?.digest, answers: [.chose([0])]); _ = model.sync { 0 }
    check("question model: an option whose label has an override goes as the label came, and the row's line draws it escaped", answerFile("qx")?.answers == [rawText] && rowFor("qx")?.summary == "Pick one · Safe⟦U+202E⟧evil")
    helperEnds("qx", "answered"); model.lookNow()
    // a read-only question can't be sent through the model even with its real digest
    let bodyM = put("qm", session: "sm", [rawQ("Which key?", [("TOKEN=abc123xyz", ""), ("Another", "")])]); model.lookNow()
    let rm = rowFor("qm")
    model.send(rm?.id ?? "", digest: Waiting.Ask.Request.sha256(Data(bodyM.utf8)), answers: [.chose([1])]); _ = model.sync { 0 }; spin(0.1)
    check("question model: a question with a label the mask would change is read-only: no digest on the row or its binding, and Send with the request's real digest writes nothing",
          rm?.actions == none && rm?.digest == nil && model.bindingSnapshot[rm?.id ?? ""]?.digest == nil && !exists(ask + "/ans/qm") && (model.notice ?? "").hasPrefix("Not sent"), "\(String(describing: model.notice))")
    helperEnds("qm", "gone"); model.lookNow()

    // the person answered in the terminal first
    _ = put("qj", session: "sj", [db]); model.lookNow()
    helperEnds("qj", "elsewhere"); model.lookNow()
    check("question model: answered in the terminal first: the row says \"Answered in the session\"", rowFor("qj")?.actions == .answeredInSession && rowFor("qj")?.summary == "Which database should the API use?", "\(model.snapshot.rows)")
    clock += 5; model.lookNow()

    // the wait ran out while the session still waits (its board row told 6 s after the ask)
    let line = Waiting.Event(time: Date().addingTimeInterval(clock - 24), hook: "Notification", kind: .wait(.needsPermission), session: "sk", pid: getpid(), attended: true, cwd: "/work/dashboard").line
    write(paths.log(k1), line + "\n")
    _ = put("qk", session: "sk", [db]); model.lookNow()
    check("question model: the request and its board row are one row", model.snapshot.rows.count == 1 && rowFor("qk")?.actions == .ready, "\(model.snapshot.rows)")
    helperEnds("qk", "timeout"); model.lookNow()
    let kept = model.snapshot.rows.first
    check("question model: a question whose wait ran out stays as a question row, read-only: Open and Copy question, the plain words, its choices",
          model.snapshot.rows.count == 1 && kept?.kind == .question && kept?.actions == none && kept?.note == "Waited as long as it could for an answer here. The question is still open in the session." && kept?.questions?.count == 1 && kept?.digest == nil, "\(model.snapshot.rows)")
    model.send(kept?.id ?? "", digest: "x", answers: [.chose([0])]); _ = model.sync { 0 }; spin(0.1)
    check("question model: Send on that row writes nothing and says it wasn't sent", !fm.fileExists(atPath: ask + "/ans") || ((try? fm.contentsOfDirectory(atPath: ask + "/ans")) ?? []).allSatisfy { $0 != "qk" })
    write(paths.log(k1), "")
    model.lookNow()

    // a session that runs in the Claude app (Claude Code's own status file says so): its question is read-only, and no digest makes it sendable
    write(paths.log(k1), Waiting.Event(time: Date().addingTimeInterval(clock - 24), hook: "Notification", kind: .wait(.question), session: "sz", pid: getpid(), attended: true, cwd: "/work/dashboard").line + "\n")
    write(f1 + "/sessions/\(getpid()).json", "{\"sessionId\":\"sz\",\"status\":\"waiting\",\"entrypoint\":\"claude-desktop\"}")
    let bodyZ = put("qz", session: "sz", [db]); model.lookNow()
    let rz = rowFor("qz")
    model.send(rz?.id ?? "", digest: Waiting.Ask.Request.sha256(Data(bodyZ.utf8)), answers: [.chose([0])]); _ = model.sync { 0 }; spin(0.1)
    check("question model: a Claude app session's question is read-only (place, no digest on the row or the binding), and Send with the request's real digest writes nothing",
          rz?.place == .claudeApp && rz?.actions == none && rz?.digest == nil && model.bindingSnapshot[rz?.id ?? ""]?.digest == nil && !exists(ask + "/ans/qz"), "\(String(describing: rz))")
    helperEnds("qz", "gone"); try? fm.removeItem(atPath: f1 + "/sessions/\(getpid()).json")
    write(paths.log(k1), "")
    model.lookNow()

    // the helper's path: a link, a file with another name too, or a wrong mode is replaced by a new file (never followed or written through)
    do {
        let hp = WaitingPaths(root: tmp.appendingPathComponent("helperlink"))
        mkdir(hp.root.path)
        let target = tmp.appendingPathComponent("helper-target").path
        write(target, "#!/bin/zsh\n# not ours\n", mode: 0o600)
        try? fm.createSymbolicLink(atPath: hp.askHelper, withDestinationPath: target)
        let viaLink = WaitingSetup.upgradeHelper(paths: hp)
        var st = stat()
        check("helper upgrade: a link at the helper's path is not current and is replaced by a real file; what it pointed at is left as it was",
              !(WaitingSetup.askHelperIsCurrent(target)) && viaLink == .success(true) && lstat(hp.askHelper, &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG
              && text(hp.askHelper) == Waiting.Ask.helperScript && mode(hp.askHelper) == 0o700 && text(target) == "#!/bin/zsh\n# not ours\n" && mode(target) == 0o600, "\(viaLink)")
        try? fm.removeItem(atPath: hp.askHelper)
        let other = tmp.appendingPathComponent("helper-other").path
        write(hp.askHelper, "#!/bin/zsh\n# old\n", mode: 0o700)
        _ = link(hp.askHelper, other)
        let viaHard = WaitingSetup.upgradeHelper(paths: hp)
        check("helper upgrade: a file with another name too is replaced, not written through: the other name keeps its old text",
              viaHard == .success(true) && text(hp.askHelper) == Waiting.Ask.helperScript && text(other) == "#!/bin/zsh\n# old\n")
        write(hp.askHelper, Waiting.Ask.helperScript, mode: 0o755)
        let wrongMode = WaitingSetup.upgradeHelper(paths: hp)
        check("helper upgrade: the right text with the wrong mode is rewritten owner only", wrongMode == .success(true) && mode(hp.askHelper) == 0o700)
        check("helper upgrade: the current helper is left alone", WaitingSetup.upgradeHelper(paths: hp) == .success(false))
    }

    // Off: the listener stops, the stamp goes, a question is left to Claude Code's own dialog again
    let off = DispatchSemaphore(value: 0)
    var offDone = false
    model.turnOff("q") { offDone = $0; off.signal() }
    _ = spinUntil(20) { off.wait(timeout: .now()) == .success }
    check("question model: turned off, nothing listens: no listener, no questions stamp, no heartbeat, no question listed", offDone && model.listenerSnapshot.isEmpty && !exists(ask + "/questions") && model.snapshot.rows.isEmpty, "\(model.listenerSnapshot)")
    model.stop()
}
