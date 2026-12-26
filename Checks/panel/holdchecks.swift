// Hold to talk's checks (Sources/VoiceHold.swift, the panel's ⌘D and its key routing in Sources/Chat.swift, quick_ui's VoiceNote.swift):
// a tap against a hold by cl_quick's own clock, the key's repeat ignored, release sending only what was said in this hold (never a
// stale draft), the last words arriving before the message is read (SpeechTranscriber's flush and Dictation's settle), Esc putting
// the field back, other keys doing nothing, the chat losing the keyboard cancelling, the end of the press from D's key-up or ⌘ let go,
// the notes, the mic's tooltip and what is saved.
//
// No microphone, no speech model, no sound, no keyboard, no clock: the Mac is the voice checks' stand-in (FakeMac), the run is
// FakeVoiceRun, Dictation is the recorder of QCDictation.send, the 0.35 s is a clock and a scheduler of this check's own (the
// events are made, never posted). The panel is the quiet one the other checks open.
//   (called from Checks/panel/main.swift, after the voice language checks)

import AppKit
import Carbon.HIToolbox
import cl_speech
import SwiftUI
@testable import quick_ui

/// A scheduled job of the stand-in scheduler.
final class HoldJob {
    let delay: TimeInterval
    let work: () -> Void
    var live = true
    init(_ delay: TimeInterval, _ work: @escaping () -> Void) { self.delay = delay; self.work = work }
}

@MainActor func holdChecks() {
    let passedBefore = passed, failedBefore = failed
    guard let p = panel() else { print("FAIL hold: the panel"); exit(1) }
    let m = chat.model
    let keep = (mode: QuickChat.voiceMode, system: QuickChat.voiceSystem, make: QuickChat.voiceMake, language: QuickChat.voiceLanguage,
                hold: QuickChat.holdToTalkSetting, schedule: QuickChat.holdSchedule, settle: QuickChat.holdSettle,
                send: QCDictation.send, handles: QCDictation.handles, isOff: QCDictation.isOff, ask: m.resolveClaude)
    let holdOnByDefault = chat.holdOn          // before any override: what the app itself reads under QCQuiet
    let mac = FakeMac()
    var runs: [FakeVoiceRun] = []
    var dictationSent: [(Selector, AnyObject?)] = []
    var mode = QCVoiceMode.auto
    var on = true
    var now: TimeInterval = 100
    var jobs: [HoldJob] = []
    QuickChat.voiceMode = { mode }
    QuickChat.voiceSystem = mac.system
    QuickChat.voiceMake = { l, i in let r = FakeVoiceRun(l, i); runs.append(r); return r }
    QuickChat.voiceLanguage = { nil }
    QuickChat.holdToTalkSetting = { on }
    QuickChat.holdSchedule = { delay, work in let j = HoldJob(delay, work); jobs.append(j); return { j.live = false } }
    QuickChat.holdSettle = 0
    QCDictation.send = { sel, target in dictationSent.append((sel, target)); return true }
    QCDictation.handles = { _, _ in true }
    QCDictation.isOff = { false }
    m.resolveClaude = { _ in }          // a message that goes is only counted, never asked
    defer {
        QuickChat.voiceMode = keep.mode; QuickChat.voiceSystem = keep.system; QuickChat.voiceMake = keep.make; QuickChat.voiceLanguage = keep.language
        QuickChat.holdToTalkSetting = keep.hold; QuickChat.holdSchedule = keep.schedule; QuickChat.holdSettle = keep.settle
        QCDictation.send = keep.send; QCDictation.handles = keep.handles; QCDictation.isOff = keep.isOff; m.resolveClaude = keep.ask
    }

    // ── the setting, its words and what is saved ──────────────────────────────────────────────────────────────────────────
    var s = QuickChatSettings()
    check("setting: Hold to talk is off by default, and a file with no such key (or one that isn't a switch) is off",
          !s.holdToTalk && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data("{}".utf8)))?.holdToTalk == false
            && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data(#"{"holdToTalk":"yes"}"#.utf8)))?.holdToTalk == false)
    s.holdToTalk = true
    check("setting: it is kept with the other settings and read back, under holdToTalk",
          { guard let data = try? JSONEncoder().encode(s), let back = try? JSONDecoder().decode(QuickChatSettings.self, from: data) else { return false }
            return back.holdToTalk && back == s && String(data: data, encoding: .utf8)?.contains(#""holdToTalk":true"#) == true }())
    check("setting: the words are the sketch's (the key's name is the shortcut's: ⌘D)",
          QCHoldWords.line == "Hold ⌘D to talk; letting go sends" && QCHoldWords.note == "A tap still starts and stops as before. Esc while holding drops what you said."
            && QCHoldWords.label == "Hold to talk")
    check("setting: the checks never read this Mac's own setting (QCQuiet: off unless a check sets its own)", keep.hold == nil && holdOnByDefault == false)

    // ── helpers ───────────────────────────────────────────────────────────────────────────────────────────────────────────
    func event(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags, _ code: UInt16, repeating: Bool = false, chars: String = "d") -> NSEvent {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: now, windowNumber: p.windowNumber,
                         context: nil, characters: type == .flagsChanged ? "" : chars, charactersIgnoringModifiers: type == .flagsChanged ? "" : chars,
                         isARepeat: repeating, keyCode: code)!
    }
    let dKey = UInt16(kVK_ANSI_D)
    func fire(_ delay: TimeInterval) { for j in jobs where j.live && j.delay == delay { j.live = false; j.work() } }
    func texts() -> [String] { m.turns.map(\.question) + m.queued.map(\.question) }
    func note() -> String? { m.voiceNote?.spoken }
    func reopen(_ draft: String) {
        if !p.isVisible { chat.open(); spin() }
        chat.hide(); m.newChat(); chat.open(); spin(0.3)
        p.makeKey(); p.focusField(); spin(0.1)
        m.field = draft; spin(0.15)
        if let tv = p.firstResponder as? QCTextView { tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0)) }
        runs = []; dictationSent = []; jobs = []; now = 100; mode = .auto; on = true
        m.voiceFlash = nil
    }
    /// ⌘D goes down and the engine starts listening.
    @discardableResult func press(repeating: Bool = false) -> FakeVoiceRun? {
        let n = runs.count
        chat.dictateKey(isRepeat: repeating, keyCode: dKey, timestamp: now)
        spinUntil(5) { runs.count == n + 1 }
        guard runs.count == n + 1 else { return nil }
        runs[n].running()
        return runs[n]
    }
    /// 0.35 s of the key held: the scheduler's job runs.
    func holdFor(_ seconds: TimeInterval = 0.5) { now += seconds; fire(QuickChat.holdAfter) }
    var field: QCTextView? { p.firstResponder as? QCTextView }

    // ── the switch off: ⌘D is the toggle it always was ──────────────────────────────────────────────────────────────────────
    reopen("draft"); on = false
    if let r = press() {
        check("off: ⌘D starts voice input as ever and nothing is watched (no hold, no timer, no monitor)", m.dictation == .on && chat.hold.phase == .idle && jobs.isEmpty && chat.hold.monitor == nil)
        now += 1; chat.holdRelease(at: now); r.said("more")
        check("off: a release changes nothing, a long press sends nothing", m.dictation == .on && texts().isEmpty && r.stopped == 0)
        chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now)
        check("off: ⌘D again stops it (the toggle)", m.dictation == .off && r.stopped == 1 && r.graceful == 1)
    } else { check("off: a run", false) }

    // ── tap and hold, by cl_quick's own clock ────────────────────────────────────────────────────────────────────────────────
    reopen("draft")
    if let r = press() {
        check("tap: the press starts voice input at once (nothing waits), and is watched: a 0.35 s timer", m.dictation == .on && chat.hold.phase == .pressed && jobs.count == 1 && jobs[0].delay == 0.35 && !m.holding,
              "\(m.dictation) \(chat.hold.phase) \(jobs.count)")
        check("tap: before 0.35 s nothing shows of a hold (no note, no lit key)", note() == nil && !m.holding)
        now += 0.1; chat.holdRelease(at: now)
        check("tap: a release under 0.35 s is a tap: voice input goes on as the toggle left it, nothing is sent, the timer is gone",
              m.dictation == .on && chat.hold.phase == .idle && !m.holding && r.stopped == 0 && texts().isEmpty && jobs[0].live == false && field?.string == "draft",
              "\(chat.hold.phase) \(m.dictation) \(r.stopped)")
        chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now)
        check("tap: the next ⌘D stops it, as a toggle (a press that stops is never a hold)", m.dictation == .off && chat.hold.phase == .idle && r.stopped == 1 && texts().isEmpty)
    } else { check("tap: a run", false) }
    reopen("draft")
    if let r = press() {
        for _ in 0..<4 { chat.dictateKey(isRepeat: true, keyCode: dKey, timestamp: now) }
        check("repeat: the key's own repeat is ignored (it starts nothing, stops nothing, restarts no timer)", runs.count == 1 && r.stopped == 0 && m.dictation == .on && chat.hold.phase == .pressed && jobs.count == 1)
        chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now)
        check("repeat: …and a second press while one is down is ignored too", runs.count == 1 && chat.hold.phase == .pressed && r.stopped == 0)
        now += 0.1; chat.holdRelease(at: now); m.dictate(false)
    } else { check("repeat: a run", false) }

    reopen("draft")
    if let r = press() {
        holdFor(0.5)
        check("hold: 0.35 s later it is a hold: the lit state, the note \"Listening · let go to send · Esc cancels\", and the Send key says it will fire",
              chat.hold.phase == .holding && m.holding && note() == "Listening · let go to send · Esc cancels" && QCSendKeyWords.releasing == "Release to send", "\(chat.hold.phase) \(String(describing: note()))")
        r.heard("hello wor"); r.said("hello world")
        check("hold: the words appear in the field as they do today", field?.string == "draft hello world", String(describing: field?.string))
        now += 1; chat.holdRelease(at: now)
        check("hold: letting go stops the run with its last words, sends the message (what was typed before plus what was said) and the field is empty again",
              r.stopped == 1 && r.graceful == 1 && m.dictation == .off && texts() == ["draft hello world"] && m.field.isEmpty && !m.holding && chat.hold.phase == .idle,
              "\(texts()) \(m.field.debugDescription) \(r.graceful)")
        check("hold: the note says Sent for a moment, then it goes", note() == "Sent" && jobs.contains { $0.live && $0.delay == 1.5 } && { fire(1.5); return note() == nil }())
        chat.holdRelease(at: now)
        check("hold: a second release does nothing", texts() == ["draft hello world"])
    } else { check("hold: a run", false) }

    // tap or hold is decided by the two events' own times (NSEvent.timestamp), never by when cl_quick got to them
    reopen("draft")
    if let r = press() {
        r.said("late timer"); chat.holdRelease(at: now + 0.6)          // the 0.35 s job has not run yet
        check("hold: a release stamped 0.6 s after the press is a hold even when the 0.35 s job hasn't run (the events' times decide)",
              texts() == ["draft late timer"] && r.stopped == 1, "\(texts())")
    } else { check("hold: a run (late timer)", false) }
    // a busy main thread (an engine starting for 0.4 s, a slow Bluetooth microphone): the tap was over long before it is handled
    reopen("draft")
    if let r = press() {
        let down = now
        now += 0.5; fire(QuickChat.holdAfter)          // cl_quick gets to the job first: the hold is lit...
        check("tap: …(the job only lights the hold)", chat.hold.phase == .holding && m.holding && note() == "Listening · let go to send · Esc cancels")
        r.said("words said right after the tap")
        chat.holdRelease(at: down + 0.1)          // ...and only then to the key-up, which was stamped 0.1 s after the key-down
        check("tap: a key-up stamped 0.1 s after the key-down is a tap even when handled after the job ran: nothing is stopped, nothing is sent, the UI is unlit",
              chat.hold.phase == .idle && !m.holding && note() == nil && r.stopped == 0 && m.dictation == .on && texts().isEmpty && field?.string == "draft words said right after the tap",
              "\(chat.hold.phase) \(m.holding) \(String(describing: note())) \(r.stopped) \(texts()) \(String(describing: field?.string))")
        m.dictate(false)
    } else { check("tap: a run (busy thread)", false) }

    // nothing new was said: nothing is sent, the draft stays
    reopen("a draft I typed")
    if let r = press() {
        holdFor(0.5); now += 0.5; chat.holdRelease(at: now)
        check("silence: letting go with nothing said sends nothing, leaves the draft, and says so",
              texts().isEmpty && field?.string == "a draft I typed" && r.stopped == 1 && m.dictation == .off && note() == "Heard nothing. Nothing was sent.", "\(texts()) \(String(describing: note()))")
        check("silence: the note clears itself after two seconds", jobs.contains { $0.live && $0.delay == 2 } && { fire(2); return note() == nil }())
    } else { check("silence: a run", false) }
    reopen("a draft I typed")
    if let r = press() {
        holdFor(0.5); r.heard("   "); r.said("  "); now += 0.5; chat.holdRelease(at: now)
        check("silence: a hold that heard only blanks sends nothing either", texts().isEmpty && m.field == "a draft I typed", "\(texts()) \(m.field.debugDescription)")
    } else { check("silence: a run (blanks)", false) }
    reopen("")
    if let r = press() {
        holdFor(0.5); now += 0.5; chat.holdRelease(at: now)
        check("silence: an empty field and nothing said sends nothing, no message of nothing", texts().isEmpty && r.stopped == 1 && note() == "Heard nothing. Nothing was sent.")
    } else { check("silence: a run (empty)", false) }
    // noise: a provisional "uh", then an empty final takes it away: the field is the stale draft exactly, and that is never sent
    reopen("a stale draft")
    if let r = press() {
        holdFor(0.5); r.heard("uh"); r.said("")
        check("silence: noise gave a provisional \"uh\" that an empty final took away: the field is the draft exactly and nothing is sent", field?.string == "a stale draft", String(describing: field?.string))
        now += 0.5; chat.holdRelease(at: now)
        check("silence: …so the release says Heard nothing and sends nothing", texts().isEmpty && m.field == "a stale draft" && note() == "Heard nothing. Nothing was sent." && r.stopped == 1,
              "\(texts()) \(m.field.debugDescription) \(String(describing: note()))")
    } else { check("silence: a run (noise)", false) }
    // a microphone that gave nothing / a hold released while the engine was still starting
    reopen("kept draft")
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now)
    spinUntil(5) { runs.count == 1 }
    holdFor(0.5)           // the run never said it was running: still starting
    now += 0.5; chat.holdRelease(at: now)
    check("silence: let go while the engine is still starting: the start is cancelled, the draft stays, nothing is sent", texts().isEmpty && m.field == "kept draft" && m.dictation == .off && runs[0].stopped == 1,
          "\(texts()) \(m.dictation) \(runs[0].stopped)")

    // the last words come in before the message is read
    reopen("draft")
    if let r = press() {
        holdFor(0.5); r.heard("said just now"); r.late = "said just now and the last words"          // (a final result replaces the provisional words)
        now += 0.5; chat.holdRelease(at: now)
        check("last words: the stop waits for what the engine still delivers, and the message is read with it", texts() == ["draft said just now and the last words"] && r.graceful == 1, "\(texts())")
    } else { check("last words: a run", false) }
    reopen("draft")
    if let r = press() {
        holdFor(0.5); r.heard("only provisional")
        now += 0.5; chat.holdRelease(at: now)
        check("last words: provisional words at the release are committed and sent", texts() == ["draft only provisional"], "\(texts())")
    } else { check("last words: a run (provisional)", false) }

    // ── Esc while holding ──────────────────────────────────────────────────────────────────────────────────────────────────
    reopen("Draft I had typed before")
    if let r = press() {
        holdFor(0.5); r.heard("words of this"); r.said("words of this hold")
        let esc = event(.keyDown, [], UInt16(kVK_Escape), chars: "\u{1b}")
        check("esc: held, Esc is taken (the panel does not hide, nothing else sees it)", chat.holdTakes(esc))
        spin(0.15)          // (the text view follows the model on the next turn)
        check("esc: listening stops at once, the words of this hold are dropped, the field is back to what it held, nothing is sent",
              r.stopped == 1 && r.graceful == 0 && m.dictation == .off && field?.string == "Draft I had typed before" && m.field == "Draft I had typed before" && texts().isEmpty && !m.holding && chat.hold.phase == .idle && chat.isOpen,
              "\(String(describing: field?.string)) \(r.stopped) \(r.graceful) \(texts())")
        check("esc: the note says Cancelled. Nothing was sent. and clears itself after two seconds", note() == "Cancelled. Nothing was sent." && jobs.contains { $0.live && $0.delay == 2 } && { fire(2); return note() == nil }())
        now += 1; chat.holdRelease(at: now)
        check("esc: letting go afterwards does nothing", texts().isEmpty && m.field == "Draft I had typed before")
        check("esc: the next Esc is Esc as ever (nothing is taken)", !chat.holdTakes(esc))
    } else { check("esc: a run", false) }
    reopen("Draft")
    if let r = press() {
        let esc = event(.keyDown, [], UInt16(kVK_Escape), chars: "\u{1b}")
        check("esc: before 0.35 s (a tap's moment) Esc is not taken: it is Esc as ever (the first one ends voice input)", !chat.holdTakes(esc) && chat.hold.phase == .pressed)
        now += 0.1; chat.holdRelease(at: now); m.dictate(false); _ = r
    } else { check("esc: a run (tap)", false) }

    // other keys do nothing while holding
    reopen("draft")
    if let r = press() {
        holdFor(0.5)
        let x = event(.keyDown, [], UInt16(kVK_ANSI_X), chars: "x"), cmdV = event(.keyDown, .command, UInt16(kVK_ANSI_V), chars: "v"), ret = event(.keyDown, [], UInt16(kVK_Return), chars: "\r")
        let repeatD = event(.keyDown, .command, dKey, repeating: true)
        check("keys: while holding every other key is taken and does nothing (a letter, ⌘V, Return, the key's own repeat)", [x, cmdV, ret, repeatD].allSatisfy { chat.holdTakes($0) })
        check("keys: …nothing changed: still holding, the field as it was, nothing sent", chat.hold.phase == .holding && m.holding && field?.string == "draft" && texts().isEmpty && r.stopped == 0)
        r.said("ok"); now += 1; chat.holdRelease(at: now)
        check("keys: …and the hold still sends on release", texts() == ["draft ok"])
    } else { check("keys: a run", false) }
    reopen("draft")
    check("keys: with no hold under way no key is taken (a letter, Esc)", !chat.holdTakes(event(.keyDown, [], UInt16(kVK_ANSI_X), chars: "x")) && !chat.holdTakes(event(.keyDown, [], UInt16(kVK_Escape), chars: "\u{1b}")))

    // the first 0.35 s (the press, not yet a hold): every key but Esc is taken too, so ⌘⌫, ⌘V or ⌘Z can't edit the field and pass as "heard"
    reopen("draft")
    if let r = press() {
        let cmdV = event(.keyDown, .command, UInt16(kVK_ANSI_V), chars: "v"), cmdBack = event(.keyDown, .command, UInt16(kVK_Delete), chars: "\u{7f}")
        let cmdZ = event(.keyDown, .command, UInt16(kVK_ANSI_Z), chars: "z"), x = event(.keyDown, [], UInt16(kVK_ANSI_X), chars: "x")
        check("press: in the first 0.35 s ⌘V, ⌘⌫, ⌘Z and a letter are taken (Esc is not: it is Esc as ever)",
              [cmdV, cmdBack, cmdZ, x].allSatisfy { chat.holdTakes($0) } && !chat.holdTakes(event(.keyDown, [], UInt16(kVK_Escape), chars: "\u{1b}")))
        m.dictate(false); _ = r
    } else { check("press: a run", false) }
    // "heard" is voice-delivered words only: a field changed some other way during the hold is not
    reopen("draft")
    if let r = press() {
        holdFor(0.5); m.field = "draft edited some other way"; spin(0.15)
        now += 0.5; chat.holdRelease(at: now)
        check("heard: a field that changed in a hold with no word delivered by voice (a paste, an undo) sends nothing and is left as it is",
              texts().isEmpty && m.field == "draft edited some other way" && note() == "Heard nothing. Nothing was sent." && r.stopped == 1, "\(texts()) \(m.field.debugDescription)")
    } else { check("heard: a run", false) }
    reopen("draft")
    if let r = press() {
        holdFor(0.5); r.said("real words"); m.field = "draft real words and a paste"; spin(0.1)
        now += 0.5; chat.holdRelease(at: now)
        check("heard: words delivered by voice send the field as it is then", texts() == ["draft real words and a paste"], "\(texts())")
    } else { check("heard: a run (voice)", false) }

    // ⌘ let go before D: D's auto-repeat must not type "d"s into the field
    reopen("draft")
    if let r = press() {
        holdFor(0.5); r.said("done")
        chat.holdSees(event(.flagsChanged, [], UInt16(kVK_Command)))
        let dDown = event(.keyDown, [], dKey, repeating: true)
        check("release: ⌘ let go first ends the hold and sends, and D's auto-repeat is taken until D's key-up (no \"d\"s in the field)",
              texts() == ["draft done"] && chat.holdTakes(dDown) && chat.holdTakes(dDown) && !chat.holdTakes(event(.keyDown, [], UInt16(kVK_ANSI_X), chars: "x")),
              "\(texts())")
        chat.holdSees(event(.keyUp, [], dKey))
        check("release: …D's key-up ends it: a key down of D is D again", !chat.holdTakes(dDown) && !chat.hold.trailing)
    } else { check("release: a run (trailing)", false) }
    reopen("draft")
    if let r = press() {
        holdFor(0.5); r.said("done")
        chat.holdSees(event(.flagsChanged, [], UInt16(kVK_Command)))
        check("release: the auto-repeat is taken for at most a second (the cap is a scheduled job)", chat.holdTakes(event(.keyDown, [], dKey, repeating: true)) && jobs.contains { $0.live && $0.delay == QuickChat.holdTail })
        fire(QuickChat.holdTail)
        check("release: …and after it D types again", !chat.holdTakes(event(.keyDown, [], dKey, repeating: true)) && !chat.hold.trailing)
    } else { check("release: a run (cap)", false) }

    // the note row is one row from the hold's note to the outcome's (no gap, nothing added and removed twice)
    reopen("draft")
    if let r = press() {
        holdFor(0.5)
        var seen: [String?] = [note()]
        r.said("words"); now += 0.5; chat.holdRelease(at: now); seen.append(note())
        fire(1.5); seen.append(note())
        check("note: one row from the hold's note to Sent and then none: Listening…, Sent, nothing (never a moment without it between)",
              seen == ["Listening · let go to send · Esc cancels", "Sent", nil], "\(seen)")
    } else { check("note: a run (one row)", false) }
    check("note: an outcome shows before the hold's own note (the row is not given up in between)",
          { m.holding = true; m.voiceFlash = .cancelled; defer { m.holding = false; m.voiceFlash = nil }; return note() == "Cancelled. Nothing was sent." }())
    check("note: a send that could not go says so in plain words",
          QCVoiceFlash.refused.words == "Couldn't send it. Your words are still in the field." && QCVoiceFlash.refused.tone == .notice)

    // Dictation's late words: after Esc or after the send, a word it writes late is taken out again at its exit notice
    reopen("draft"); mode = .dictation
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now); spinUntil(5) { !dictationSent.isEmpty }; chat.dictationEntered(); spin(0.05)
    holdFor(0.5)
    field?.insertText(" gone", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1)
    _ = chat.holdTakes(event(.keyDown, [], UInt16(kVK_Escape), chars: "\u{1b}"))
    field?.insertText(" late word", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1)
    chat.dictationExited(); spin(0.1)
    check("late: a word Dictation writes after Esc is taken out again at its exit notice (the draft is what it was)", m.field == "draft" && texts().isEmpty, "\(m.field.debugDescription)")
    reopen("draft"); mode = .dictation
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now); spinUntil(5) { !dictationSent.isEmpty }; chat.dictationEntered(); spin(0.05)
    holdFor(0.5)
    field?.insertText(" spoken", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1)
    now += 0.5; chat.holdRelease(at: now)
    field?.insertText(" late", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1)
    chat.dictationExited(); spin(0.1)
    check("late: …and after the send (the field is empty again, not holding a late word)", texts() == ["draft spoken"] && m.field.isEmpty, "\(texts()) \(m.field.debugDescription)")
    reopen("draft"); mode = .dictation
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now); spinUntil(5) { !dictationSent.isEmpty }; chat.dictationEntered(); spin(0.05)
    holdFor(0.5)
    _ = chat.holdTakes(event(.keyDown, [], UInt16(kVK_Escape), chars: "\u{1b}"))
    field?.insertText(" typed by me", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1)
    _ = chat.holdTakes(event(.keyDown, [], UInt16(kVK_ANSI_X), chars: "x"))          // their key: the field is theirs again
    chat.dictationExited(); spin(0.1)
    check("late: a key of the person's before the exit notice ends the guard (what they typed stays)", m.field == "draft typed by me", "\(m.field.debugDescription)")
    // a click of the person's (a right-click paste, a Waiting row's Ask) ends the guard too: the panel's sendEvent tells it
    reopen("draft"); mode = .dictation
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now); spinUntil(5) { !dictationSent.isEmpty }; chat.dictationEntered(); spin(0.05)
    holdFor(0.5)
    _ = chat.holdTakes(event(.keyDown, [], UInt16(kVK_Escape), chars: "\u{1b}"))
    field?.insertText(" pasted by a right-click", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1)
    p.sendEvent(NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: -5000, y: -5000), modifierFlags: [], timestamp: now, windowNumber: p.windowNumber,
                                   context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    chat.dictationExited(); spin(0.1)
    check("late: a click in the panel ends the guard: what came with it (a right-click paste) stays", m.field == "draft pasted by a right-click" && chat.hold.lateGuard == nil, "\(m.field.debugDescription)")
    // a field filled some other way with no key or click (a Waiting row's Ask by a link, say) is not the guard's to undo
    reopen("draft"); mode = .dictation
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now); spinUntil(5) { !dictationSent.isEmpty }; chat.dictationEntered(); spin(0.05)
    holdFor(0.5)
    _ = chat.holdTakes(event(.keyDown, [], UInt16(kVK_Escape), chars: "\u{1b}"))
    m.field = "A question filled in from elsewhere"; spin(0.1)
    chat.dictationExited(); spin(0.1)
    check("late: a field that is not what the hold left plus something after it is left alone", m.field == "A question filled in from elsewhere", "\(m.field.debugDescription)")
    // a Dictation started from the mic button is not reset by the guard
    reopen("draft"); mode = .dictation
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now); spinUntil(5) { !dictationSent.isEmpty }; chat.dictationEntered(); spin(0.05)
    holdFor(0.5)
    _ = chat.holdTakes(event(.keyDown, [], UInt16(kVK_Escape), chars: "\u{1b}"))
    check("late: the guard is up after Esc", chat.hold.lateGuard == "draft")
    m.dictate(true); spin(0.1)
    check("late: starting Dictation from the mic button ends it first (nothing of the new Dictation is reset)", chat.hold.lateGuard == nil)
    m.dictate(false)
    // a stop in the same turn of the run loop as the start (the start waits for the next one) cancels it: nothing starts afterwards
    reopen("draft"); mode = .dictation
    m.dictate(true); m.dictate(false); spin(0.2)
    check("dictation: a stop right after the start cancels it (Dictation doesn't start after the stop)",
          !dictationSent.contains { $0.0 == QCDictation.start } && m.dictation == .off, "\(dictationSent.map { NSStringFromSelector($0.0) }) \(m.dictation)")
    m.dictate(true); m.dictate(false); m.dictate(true); spinUntil(5) { dictationSent.contains { $0.0 == QCDictation.start } }; spin(0.1)
    check("dictation: …and a start after that stop goes ahead, once",
          dictationSent.filter { $0.0 == QCDictation.start }.count == 1 && m.dictation != .off, "\(dictationSent.map { NSStringFromSelector($0.0) }) \(m.dictation)")
    m.dictate(false)
    reopen("draft"); mode = .dictation
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now); spinUntil(5) { !dictationSent.isEmpty }; chat.dictationEntered(); spin(0.05)
    holdFor(0.5)
    _ = chat.holdTakes(event(.keyDown, [], UInt16(kVK_Escape), chars: "\u{1b}"))
    check("late: the guard is a second at most (a scheduled job)", jobs.contains { $0.live && $0.delay == QuickChat.holdTail })
    fire(QuickChat.holdTail)
    field?.insertText(" much later", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1)
    chat.dictationExited(); spin(0.1)
    check("late: …after it the exit notice changes nothing", m.field == "draft much later", "\(m.field.debugDescription)")
    mode = .auto

    // the panel's own routing: ⌘D down (and its repeat) comes through performKeyEquivalent, Esc through sendEvent
    reopen("draft")
    let n0 = runs.count
    _ = p.performKeyEquivalent(with: event(.keyDown, .command, dKey))
    spinUntil(5) { runs.count == n0 + 1 }
    runs.last?.running()
    check("panel: ⌘D down reaches the model through the panel (voice starts, the press is watched)", runs.count == n0 + 1 && chat.hold.phase == .pressed && m.dictation == .on)
    _ = p.performKeyEquivalent(with: event(.keyDown, .command, dKey, repeating: true))
    check("panel: its repeat is ignored (not a toggle)", runs.count == n0 + 1 && m.dictation == .on && runs.last?.stopped == 0)
    holdFor(0.5)
    runs.last?.said("from the panel")
    p.sendEvent(event(.keyDown, [], UInt16(kVK_Escape), chars: "\u{1b}"))
    check("panel: Esc reaches the hold through sendEvent: cancelled, field back, the chat still open", chat.hold.phase == .idle && m.field == "draft" && texts().isEmpty && chat.isOpen && note() == "Cancelled. Nothing was sent.",
          "\(chat.hold.phase) \(m.field.debugDescription) \(chat.isOpen)")
    reopen("draft")
    on = false
    let n1 = runs.count
    _ = p.performKeyEquivalent(with: event(.keyDown, .command, dKey)); spinUntil(5) { runs.count == n1 + 1 }
    _ = p.performKeyEquivalent(with: event(.keyDown, .command, dKey, repeating: true)); spin(0.2)
    check("panel: with the switch off ⌘D and its repeat are the toggle they always were (the repeat stops what the press started)", runs.count == n1 + 1 && runs.last?.stopped == 1 && m.dictation == .off,
          "\(runs.count) \(String(describing: runs.last?.stopped)) \(m.dictation)")

    // ── the chat losing the keyboard cancels, never sends ────────────────────────────────────────────────────────────────────
    reopen("Draft I had typed before")
    if let r = press() {
        holdFor(0.5); r.said("spoken while holding")
        p.onKeyLost()
        check("focus: the chat losing the keyboard while holding cancels: nothing is sent, the field is what it was, voice input has stopped",
              texts().isEmpty && m.field == "Draft I had typed before" && r.stopped >= 1 && m.dictation == .off && chat.hold.phase == .idle && !m.holding && note() == "Cancelled. Nothing was sent.",
              "\(texts()) \(m.field.debugDescription) \(r.stopped) \(m.dictation) \(String(describing: note()))")
        p.makeKey(); p.focusField(); now += 1; chat.holdRelease(at: now)
        check("focus: a release afterwards does nothing", texts().isEmpty)
    } else { check("focus: a run", false) }
    reopen("draft")
    if let r = press() {
        p.onKeyLost()
        check("focus: during a tap's moment (not yet a hold) the keyboard leaving ends the press with no note and no send", chat.hold.phase == .idle && note() == nil && texts().isEmpty && r.stopped >= 1)
        p.makeKey(); p.focusField()
    } else { check("focus: a run (press)", false) }
    reopen("draft")
    if let r = press() {
        holdFor(0.5); r.said("x"); chat.hide()
        check("focus: hiding the panel during a hold ends it (nothing is sent, nothing is left holding)", texts().isEmpty && chat.hold.phase == .idle && !m.holding && r.stopped >= 1)
        chat.open(); spin(0.3); p.makeKey(); p.focusField()
    } else { check("focus: a run (hide)", false) }
    reopen("draft")
    if let r = press() {
        holdFor(0.5); r.said("typed over"); m.dictate(false)
        check("focus: voice input ended by something else (the mic button) during a hold: no hold any more, and the release sends nothing", chat.hold.phase == .idle && !m.holding)
        now += 1; chat.holdRelease(at: now)
        check("focus: …the release after it does nothing", texts().isEmpty && m.field == "draft typed over")
    } else { check("focus: a run (mic button)", false) }

    // ── the end of the press: D's key-up or ⌘ let go, whichever comes first ──────────────────────────────────────────────────
    reopen("draft")
    if let r = press() {
        holdFor(0.5); r.said("one")
        chat.holdSees(event(.keyUp, .command, UInt16(kVK_ANSI_X), chars: "x"))
        chat.holdSees(event(.flagsChanged, [.command, .shift], UInt16(kVK_Shift)))
        check("release: another key's key-up, and another modifier changing while ⌘ is down, end nothing", chat.hold.phase == .holding && texts().isEmpty)
        chat.holdSees(event(.keyUp, .command, dKey))
        check("release: D's key-up (with ⌘ still down, as macOS gives it to a monitor) ends the hold and sends", texts() == ["draft one"] && chat.hold.phase == .idle)
    } else { check("release: a run (D up)", false) }
    reopen("draft")
    if let r = press() {
        holdFor(0.5); r.said("two")
        chat.holdSees(event(.flagsChanged, [], UInt16(kVK_Command)))
        check("release: ⌘ let go first (a modifier change with no ⌘) ends the hold and sends too", texts() == ["draft two"] && chat.hold.phase == .idle)
        chat.holdSees(event(.keyUp, [], dKey))
        check("release: …and the key-up after it does nothing", texts() == ["draft two"])
    } else { check("release: a run (⌘ up)", false) }
    reopen("draft")
    if let r = press() {
        now += 0.1; chat.holdSees(event(.flagsChanged, [], UInt16(kVK_Command)))
        check("release: ⌘ let go inside the tap's 0.35 s is a tap too", chat.hold.phase == .idle && r.stopped == 0 && m.dictation == .on && texts().isEmpty)
        m.dictate(false)
    } else { check("release: a run (tap by ⌘)", false) }
    check("release: the checks never install a real event monitor (nothing here touches the keyboard)", chat.hold.monitor == nil)

    // ── Dictation (macOS) as the engine ────────────────────────────────────────────────────────────────────────────────────
    reopen("draft"); mode = .dictation
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now)
    spinUntil(5) { !dictationSent.isEmpty }
    chat.dictationEntered(); spin(0.05)
    check("dictation: the press starts Dictation (macOS) for the field and is watched", dictationSent.first?.0 == QCDictation.start && runs.isEmpty && chat.hold.phase == .pressed && m.dictation == .on,
          "\(dictationSent.count) \(chat.hold.phase) \(m.dictation)")
    holdFor(0.5)
    check("dictation: held, the hold is on (the note, the lit key) with Dictation as the engine", chat.hold.phase == .holding && note() == "Listening · let go to send · Esc cancels")
    field?.insertText(" spoken by dictation", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1)
    now += 0.5; chat.holdRelease(at: now)
    check("dictation: the message has what was typed and what Dictation said", texts() == ["draft spoken by dictation"] && m.dictation == .off, "\(texts()) \(m.dictation)")
    reopen("draft"); mode = .dictation
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now); spinUntil(5) { !dictationSent.isEmpty }; chat.dictationEntered(); spin(0.05)
    holdFor(0.5)
    field?.insertText(" gone", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1)
    check("dictation: Esc while holding drops what Dictation wrote, the draft is back, nothing is sent", chat.holdTakes(event(.keyDown, [], UInt16(kVK_Escape), chars: "\u{1b}")) && m.field == "draft" && texts().isEmpty && m.dictation == .off,
          "\(m.field.debugDescription) \(texts())")
    // Dictation listens a moment longer so the last words land
    reopen("draft"); mode = .dictation; QuickChat.holdSettle = 0.5
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now); spinUntil(5) { !dictationSent.isEmpty }; chat.dictationEntered(); spin(0.05)
    holdFor(0.5)
    let late = field
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { late?.insertText(" last words", replacementRange: NSRange(location: NSNotFound, length: 0)) }
    let t0 = Date(); now += 0.5; chat.holdRelease(at: now)
    check("dictation: it listens a moment longer after the release (the settle), and words that come in during it are in the message",
          late != nil && Date().timeIntervalSince(t0) >= 0.48 && texts() == ["draft last words"], "\(late != nil) \(Date().timeIntervalSince(t0)) \(texts())")
    // A busy main thread over the whole hold: the release is handled before the queued start's turn (no turn of the run
    // loop between the press and the release here). Nothing was sent, so nothing may start once the key is let go.
    QuickChat.holdSettle = 0.25
    reopen("draft"); mode = .dictation
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now)
    now += 0.5; chat.holdRelease(at: now)
    nextTurn("the main queue's turn after the release"); spin(0.1)
    check("dictation: let go before the start was sent: Dictation doesn't start after the release, nothing is sent",
          !dictationSent.contains { $0.0 == QCDictation.start } && m.dictation == .off && texts().isEmpty && m.field == "draft" && chat.hold.phase == .idle,
          "\(dictationSent.map { NSStringFromSelector($0.0) }) \(m.dictation) \(texts()) \(chat.hold.phase)")
    // …also while the engine is still being chosen (the last one was Dictation, and this one will be too)
    reopen("draft"); mode = .auto; mac.keyboard = "ru"; mac.preferred = ["ru-RU"]
    m.voiceEngine = .dictation(.chosen)
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now)
    now += 0.5; chat.holdRelease(at: now)
    nextTurn("the main queue's turn after the release"); spin(0.2)
    check("dictation: let go while the engine is still being chosen: Dictation doesn't start after the release",
          !dictationSent.contains { $0.0 == QCDictation.start } && m.dictation == .off && texts().isEmpty && runs.isEmpty,
          "\(dictationSent.map { NSStringFromSelector($0.0) }) \(m.dictation) \(voiceWords(m.voiceEngine))")
    mac.keyboard = "en"; mac.preferred = ["en-US"]
    QuickChat.holdSettle = 0
    // Dictation that never started: nothing to hold
    reopen("draft"); mode = .dictation; QCDictation.isOff = { true }
    chat.dictateKey(isRepeat: false, keyCode: dKey, timestamp: now); spin(0.2)
    holdFor(0.5)
    check("dictation: Dictation turned off (it never started): no hold (the 0.35 s finds nothing to hold), nothing is sent", chat.hold.phase == .idle && !m.holding && texts().isEmpty && m.dictation == .off, "\(chat.hold.phase) \(m.dictation)")
    QCDictation.isOff = { false }

    // ── the words on the page and on the mic ──────────────────────────────────────────────────────────────────────────────────
    reopen("draft")
    chat.syncVoiceLanguage()
    check("mic: with the switch on the resting tooltip says hold to talk (Dictate (⌘D) · hold to talk); off it is as today",
          m.holdToTalk && QCMicButton.words(state: .off, engine: .transcriber, holdToTalk: true).help == "Dictate (⌘D) · hold to talk"
            && QCMicButton.words(state: .off, engine: .dictation, holdToTalk: true).help == "Dictation (macOS) · ⌘D · hold to talk"
            && QCMicButton.words(state: .off, engine: .transcriber).help == "Dictate (⌘D)" && QCMicButton.words(state: .on, engine: .transcriber, holdToTalk: true).help == "Stop dictation (⌘D)")
    on = false; chat.syncVoiceLanguage()
    check("mic: …the model follows the setting", !m.holdToTalk); on = true; chat.syncVoiceLanguage()
    check("note: the notes' words are the sketch's, and name no plumbing",
          QCVoiceFlash.sent.words == "Sent" && QCVoiceFlash.cancelled.words == "Cancelled. Nothing was sent." && QCVoiceFlash.nothingHeard.words == "Heard nothing. Nothing was sent."
            && QCVoiceNote.holding().spoken == "Listening · let go to send · Esc cancels"
            && [QCVoiceFlash.sent.words, QCVoiceFlash.cancelled.words, QCVoiceFlash.nothingHeard.words, QCHoldWords.line, QCHoldWords.note]
                .allSatisfy { w in !["hook", "monitor", "keyUp", "flagsChanged", "API", "Speech"].contains { w.contains($0) } })
    check("note: a note holds its place: Listening with a fixed language wins nothing over the hold's own note",
          { QuickChat.voiceLanguage = { QCVoiceLanguage(id: "uk", group: .dictation) }; chat.syncVoiceLanguage(); m.holding = true; m.dictation = .on
            defer { m.holding = false; m.dictation = .off; QuickChat.voiceLanguage = { nil }; chat.syncVoiceLanguage() }
            return note() == "Listening · let go to send · Esc cancels" }())
    // the note and the Send key drawn
    let hostNote = ImageRenderer(content: QCVoiceNote.holding().frame(width: 420, height: 20).background(QCColor.surface))
    let hostSent = ImageRenderer(content: QCVoiceNote(tone: .sent, text: "Sent").frame(width: 420, height: 20).background(QCColor.surface))
    hostNote.scale = 2; hostSent.scale = 2
    func pixels(_ r: ImageRenderer<some View>) -> Data? { r.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).tiffRepresentation } }
    check("note: drawn (the holding note and the Sent note are different, non-empty pictures)", pixels(hostNote) != nil && pixels(hostSent) != nil && pixels(hostNote) != pixels(hostSent))
    func sendPixels(_ empty: Bool, _ releasing: Bool) -> Data? {
        let r = ImageRenderer(content: QCSendKey(empty: empty, releasing: releasing).environment(\.qcRendering, true).frame(width: 140, height: 28, alignment: .trailing).background(QCColor.surface))
        r.scale = 2
        return pixels(r)
    }
    check("send key: drawn: lit and saying Release to send while holding, different from the resting key (empty or with text)",
          sendPixels(false, true) != nil && sendPixels(false, true) != sendPixels(false, false) && sendPixels(true, true) != sendPixels(true, false))

    reopen("")
    chat.hide(); m.newChat()
    if passed - passedBefore + failed - failedBefore > 0 { print("hold checks: \(passed - passedBefore) passed, \(failed - failedBefore) failed") }
}
