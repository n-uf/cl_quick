// The UI module (Modules/quick_ui): "Waiting on you", the answer form of a session's question: what the person has picked or typed, which
// question is open, and what goes when Send is pressed. Plain values and pure functions, so the keys, the picks and the line under the
// choices are checked without a window. Sketch: docs/design/next-features-sketch.html, section 2 (answer A, 2A to 2E).
//
// Nothing is sent by picking: a pick or a typed word only changes the form. Send (the key, ⌘↩ or a click) hands the app the row's id, the
// digest of the request as the row was drawn and one answer for each question (the picked options by their place, or the typed text);
// the app turns them into the session's own words from the request it holds, and checks them again.

import Foundation

/// One question's answer as the form holds it: the options picked (by their place in the question, ascending), or the text typed.
public enum WaitingAnswer: Equatable {
    case chose([Int])
    case typed(String)
}

/// What the person has done in one row's form.
public struct WaitingForm: Equatable {
    /// Question → the options picked (ascending places).
    public var chosen: [Int: [Int]] = [:]
    /// Question → the text in its field (as typed, line breaks and all).
    public var typed: [Int: String] = [:]
    /// The questions whose answer is the typed text (typing in a field says so; a pick takes it back).
    public var typedOn: Set<Int> = []
    /// The question that is open (the others are one line each).
    public var current = 0
    /// The question whose typed field has the keyboard (nil: the list has it).
    public var focus: Int?
    /// Counts up each time the keyboard is asked to go to the field of `focus`.
    public var focusTick = 0
    public init() {}
}

/// The most an answer may be, in bytes: the session's helper takes no more (cl_kit's `Waiting.Ask.maxAnswerBytes`, which the panel's
/// checks hold this to).
public let waitingMaxAnswerBytes = 2000

/// A typed text as it would go to the session, or nil when it can't go: line breaks and tabs become spaces (an answer is one line) and
/// the spaces at its ends are dropped; what is left must not be empty, only white space or only invisible format characters, must hold
/// no other control character and no byte order mark, and must be at most `waitingMaxAnswerBytes` bytes. The same rule as the kit's
/// `Waiting.Ask.validAnswer`, which the app applies again before anything is written.
public func waitingTypedAnswer(_ text: String) -> String? {
    guard case .ok(let t) = waitingTypedCheck(text) else { return nil }
    return t
}

/// The characters that fold to one space in a typed answer: tab, line feed, vertical tab, form feed, carriage return, NEL and the line and
/// paragraph separators (an answer is one line).
private let waitingFolded: Set<UInt32> = [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029]

/// What a typed text comes to.
enum WaitingTyped: Equatable {
    /// Nothing to send (empty or only white space): not a problem, just no answer yet.
    case blank
    /// It can go, as this text.
    case ok(String)
    /// More than `waitingMaxAnswerBytes` bytes.
    case tooLong
    /// A control character, a byte order mark, or nothing but invisible characters.
    case badCharacter
}

func waitingTypedCheck(_ text: String) -> WaitingTyped {
    var one = ""
    for u in text.unicodeScalars { one.unicodeScalars.append(waitingFolded.contains(u.value) ? " " : u) }
    // (blank is only white space: empty, spaces, line breaks; a zero-width space is a character that can't go, though Foundation trims it)
    if text.unicodeScalars.allSatisfy({ waitingFolded.contains($0.value) || $0.properties.generalCategory == .spaceSeparator }) { return .blank }
    let t = one.trimmingCharacters(in: .whitespacesAndNewlines)
    let s = t.unicodeScalars
    if t.isEmpty { return .badCharacter }
    if t.utf8.count > waitingMaxAnswerBytes { return .tooLong }
    if s.contains(where: { $0.properties.generalCategory == .control || $0.value == 0xFEFF }) { return .badCharacter }
    if !s.contains(where: { !$0.properties.isWhitespace && $0.properties.generalCategory != .format }) { return .badCharacter }
    return .ok(t)
}

/// Why a typed text can't go, in plain words; nil when it can, or when it is only blank.
public func waitingTypedProblem(_ text: String) -> String? {
    switch waitingTypedCheck(text) {
    case .tooLong: return "Too long: at most \(waitingMaxAnswerBytes) bytes"
    case .badCharacter: return "It has a character that can't be sent"
    case .blank, .ok: return nil
    }
}

/// A typed text that a line break or a tab (or another line-ending character) was folded in.
public func waitingTypedFolds(_ text: String) -> Bool { text.unicodeScalars.contains { waitingFolded.contains($0.value) } }

/// A text made safe to draw, as the kit's `Display.escape` does for what a session wrote: every control, bidi, invisible or format
/// character, odd space or unassigned character shown as its code in the form ⟦U+202E⟧, so it can't reorder or hide what is read. The panel's
/// checks hold this to the kit's own.
public func waitingEscaped(_ text: String) -> String {
    var out = ""
    for u in text.unicodeScalars {
        if waitingHidden(u) { out += "⟦U+" + String(format: "%04X", u.value) + "⟧" } else { out.unicodeScalars.append(u) }
    }
    return out
}

func waitingHidden(_ u: Unicode.Scalar) -> Bool {
    if u == " " { return false }
    if u.value < 0x20 || u.value == 0x7F { return true }
    switch u.properties.generalCategory {
    case .control, .format, .lineSeparator, .paragraphSeparator, .spaceSeparator, .surrogate, .privateUse, .unassigned: return true
    default: break
    }
    switch u.value {
    case 0x034F, 0x061C, 0x115F, 0x1160, 0x17B4, 0x17B5, 0x180B...0x180F, 0x200B...0x200F, 0x202A...0x202E, 0x2060...0x206F,
         0x2800, 0x3164, 0xFE00...0xFE0F, 0xFEFF, 0xFFA0, 0xE0000...0xE0FFF: return true
    default: return false
    }
}

/// What goes under the choices once every question has an answer.
public enum WaitingFormWords {
    public static let final = "it cannot be taken back."
    public static let readFirst = "Answer every question first. Send works once each one has an answer."
}

extension WaitingListState {
    public func form(_ id: String) -> WaitingForm { forms[id] ?? WaitingForm() }

    /// Tab is the list's only while the chosen row is the opened question the app can answer; anywhere else it goes on up the responder chain.
    public func takesTab(_ all: [WaitingRowValue]) -> Bool {
        guard open, let s = selected, expanded == s, let row = filtered(all).first(where: { $0.id == s }) else { return false }
        return canSend(row)
    }

    /// The typed field of the chosen, opened row has the keyboard (the hint line then names the field's own keys).
    public var fieldHasKeys: Bool { selected.map { $0 == expanded && form($0).focus != nil } ?? false }

    /// A question row the app can answer (the keys and Send's click): terminal session, its request with a digest, not answered
    /// already, no note on it, and not clicked already.
    public func canSend(_ row: WaitingRowValue) -> Bool {
        row.kind == .question && !(row.questions ?? []).isEmpty && row.place == .terminal && row.note?.isEmpty != false
            && row.digest != nil && effectiveActions(row) == .ready
    }

    /// A question row that is only read here: its words (the form's, or the transcript's) can be copied. Not a row that was just answered.
    public func canCopy(_ row: WaitingRowValue) -> Bool {
        row.kind == .question && !canSend(row) && row.actions != .answered && row.actions != .answeredInSession
            && row.actions != .sending && row.actions != .sent && waitingQuestionCopyText(row) != nil
    }

    /// The answer to question `q` as the form holds it, or nil when it has none yet (nothing picked, or a typed text that can't go).
    public func answer(_ row: WaitingRowValue, question q: Int) -> WaitingAnswer? {
        Self.answer(row, question: q, in: form(row.id))
    }

    static func answer(_ row: WaitingRowValue, question q: Int, in f: WaitingForm) -> WaitingAnswer? {
        guard let qs = row.questions, qs.indices.contains(q) else { return nil }
        if f.typedOn.contains(q) { return waitingTypedAnswer(f.typed[q] ?? "").map(WaitingAnswer.typed) }
        let picked = (f.chosen[q] ?? []).filter { qs[q].options.indices.contains($0) }
        return picked.isEmpty ? nil : .chose(picked)
    }

    /// The answers of every question, or nil while one has none.
    public func answers(_ row: WaitingRowValue) -> [WaitingAnswer]? {
        guard let qs = row.questions, !qs.isEmpty else { return nil }
        let all = qs.indices.map { answer(row, question: $0) }
        return all.contains { $0 == nil } ? nil : all.compactMap { $0 }
    }

    public func answeredCount(_ row: WaitingRowValue) -> Int {
        (row.questions ?? []).indices.filter { answer(row, question: $0) != nil }.count
    }

    /// An answer in the words the person reads: the picked labels joined with ", " in the order of the options, or the typed text.
    public func answerWords(_ row: WaitingRowValue, question q: Int) -> String? {
        guard let qs = row.questions, qs.indices.contains(q), let a = answer(row, question: q) else { return nil }
        switch a {
        case .chose(let at): return at.sorted().map { qs[q].options[$0].label }.joined(separator: ", ")
        case .typed(let t): return waitingEscaped(t)          // (drawn through the same escaping as the session's own words)
        }
    }

    /// Why a question's typed answer can't go, when it has words that can't (the first such question's): "Too long: at most 2000 bytes", "It
    /// has a character that can't be sent". nil: none has that problem.
    public func typedProblem(_ row: WaitingRowValue) -> String? {
        let f = form(row.id)
        for q in (row.questions ?? []).indices where f.typedOn.contains(q) { if let p = waitingTypedProblem(f.typed[q] ?? "") { return p } }
        return nil
    }

    /// Send is lit: the row can be answered, is the opened one and every question has an answer.
    public func sendEnabled(_ row: WaitingRowValue) -> Bool { expanded == row.id && canSend(row) && answers(row) != nil }

    /// The line under the choices. Every question answered: exactly what goes and that it is final. Otherwise how far the form is, or (one
    /// question, nothing answered) nil: the row's own line about the folder shows instead.
    public func formLine(_ row: WaitingRowValue) -> String? {
        guard canSend(row), let qs = row.questions else { return nil }
        let n = qs.count, k = answeredCount(row)
        if let problem = typedProblem(row) { return problem }
        if k < n { return n > 1 ? "\(k) of \(n) answered. Send waits for \(k == n - 1 ? "the last one" : "the rest")." : nil }
        let words = qs.indices.compactMap { answerWords(row, question: $0) }
        let folded = qs.indices.contains { (form(row.id).typedOn.contains($0)) && waitingTypedFolds(form(row.id).typed[$0] ?? "") }
        let quoted = words.map { "“\($0)”" }
        let list: String
        if n == 1 { list = quoted[0] }
        else if n == 2 { list = quoted[0] + " and " + quoted[1] }
        else { list = quoted.dropLast().joined(separator: ", ") + " and " + quoted[n - 1] }
        let what = list.count <= 160 ? list : (n == 1 ? "your typed answer (\(words[0].count) characters, shown above)" : "your \(n) answers")
        return "Sends \(what) to the session." + (folded ? " Line breaks go as spaces." : "")
            + " Claude continues with \(n == 1 ? "it" : "them"); \(WaitingFormWords.final)"
    }

    // MARK: the form's changes

    /// A pick (a click on an option, or its digit): a single question takes it as its answer, a several-answer question ticks or unticks it.
    /// It is the question's answer, not the typed text. After an answer to a single question the next one that has none opens.
    public mutating func pick(_ row: WaitingRowValue, question q: Int, option o: Int) {
        guard canSend(row), let qs = row.questions, qs.indices.contains(q), qs[q].options.indices.contains(o) else { return }
        var f = form(row.id)
        if qs[q].multiple {
            var at = Set(f.chosen[q] ?? [])
            if at.contains(o) { at.remove(o) } else { at.insert(o) }
            f.chosen[q] = at.sorted()
        } else {
            f.chosen[q] = [o]
        }
        f.typedOn.remove(q)
        f.current = q
        f.focus = nil
        if !qs[q].multiple, qs.count > 1, !(f.chosen[q] ?? []).isEmpty {
            let order = Array((q + 1)..<qs.count) + Array(0..<q)
            if let next = order.first(where: { Self.answer(row, question: $0, in: f) == nil }) { f.current = next }
        }
        forms[row.id] = f
    }

    /// The text in a question's field changed. Words in it make it the question's answer (an empty or blank field gives the choice back).
    public mutating func setTyped(_ row: WaitingRowValue, question q: Int, text: String) {
        guard canSend(row), let qs = row.questions, qs.indices.contains(q) else { return }
        var f = form(row.id)
        f.typed[q] = text
        // (words, or characters that can't go, make it the answer, and then say why it can't; only empty or white space gives the choice back)
        if waitingTypedCheck(text) == .blank { f.typedOn.remove(q) } else { f.typedOn.insert(q) }
        f.current = q
        forms[row.id] = f
    }

    /// A question's field took the keyboard, or lost it.
    public mutating func fieldFocus(_ row: WaitingRowValue, question q: Int, has: Bool) {
        guard canSend(row), let qs = row.questions, qs.indices.contains(q) else { return }
        var f = form(row.id)
        if has { f.focus = q; f.current = q } else if f.focus == q { f.focus = nil } else { return }
        forms[row.id] = f
    }

    /// The question to open (a click on its line).
    public mutating func openQuestion(_ row: WaitingRowValue, question q: Int) {
        guard canSend(row), let qs = row.questions, qs.indices.contains(q) else { return }
        var f = form(row.id)
        f.current = q
        f.focus = nil
        forms[row.id] = f
    }

    /// Tab: the next question opens (the last one goes to the first); with one question it takes the keyboard to the typed field.
    mutating func nextQuestion(_ row: WaitingRowValue) {
        guard canSend(row), let qs = row.questions else { return }
        var f = form(row.id)
        if qs.count > 1 { f.current = (min(f.current, qs.count - 1) + 1) % qs.count; f.focus = nil }
        else { f.focus = 0; f.focusTick += 1 }
        forms[row.id] = f
    }

    /// The keyboard goes back from the field to the list (Esc in the field).
    public mutating func leaveField(_ row: WaitingRowValue) {
        var f = form(row.id)
        guard f.focus != nil else { return }
        f.focus = nil
        forms[row.id] = f
    }

    /// Send, by key or click: the row says Sending… at once (a second press is for nothing) and the effect carries the row's id, the digest
    /// it was drawn with and the answers. Nothing goes unless the row is the opened one, can be answered and every question has an answer.
    /// By key the ring moves on to the next row on screen, as it does after an Allow.
    public mutating func sendAnswer(_ id: String, _ all: [WaitingRowValue], moveRing: Bool) -> WaitingEffect? {
        see(all)
        guard open, expanded == id, let row = filtered(all).first(where: { $0.id == id }), canSend(row), let digest = row.digest,
              let given = answers(row) else { return nil }
        clicked.insert(id)
        hold = nil; quiet = nil
        if moveRing {
            let shown = visible(all)
            if let at = shown.firstIndex(where: { $0.id == id }), at + 1 < shown.count { selected = shown[at + 1].id }
        }
        return .send(id, digest, given)
    }
}

/// A question as plain text, for Copy question: each question, then its choices numbered the way the session numbers them, with their
/// descriptions. Falls back to the words the row already has (a question read from the transcript). nil when there are none.
public func waitingQuestionCopyText(_ row: WaitingRowValue) -> String? {
    if let qs = row.questions, !qs.isEmpty {
        let blocks = qs.map { q -> String in
            var lines = [q.text]
            if !q.options.isEmpty { lines.append(q.multiple ? "(pick any of these)" : "(pick one)") }
            for (i, o) in q.options.enumerated() { lines.append("\(i + 1). " + o.label + (o.detail.isEmpty ? "" : " — " + o.detail)) }
            return lines.joined(separator: "\n")
        }
        return blocks.joined(separator: "\n\n")
    }
    guard let t = row.detail?.fullText, !t.isEmpty else { return nil }
    return t
}
