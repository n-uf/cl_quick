// Hold to talk (Settings ▸ General ▸ Speech ▸ Hold to talk, off until chosen): a second way to use ⌘D. A tap still starts and stops
// voice input as it always did, and nothing waits for it: the press starts it. A press held for 0.35 s (cl_quick's own clock, the
// key's repeat ignored) becomes hold-to-talk: from then letting go ends it and sends the message the field holds, but only when
// something new was said during this hold. Esc while holding drops what was said and puts the field back as it was; the chat
// losing the keyboard does the same, never sends; every other key does nothing while holding, so a stray key can't change the
// text mid-sentence.
//
// The end of the press is whichever comes first, D's key-up or ⌘ being let go: macOS never hands the window a key-up that has ⌘
// down (NSApplication keeps it), but a local event monitor sees it, and ⌘'s release is a modifier change that does reach the
// window. The monitor lives only while a press does.
//
// Both engines stop the way they always do (SpeechTranscriber's stop waits up to half a second for its last words, Dictation is
// ended at its input method); Dictation listens a moment longer first, so the words said just before the release are in the field.

import AppKit
import Carbon.HIToolbox
import Foundation
import quick_ui

/// The words of the setting (General ▸ Speech); the key is the voice shortcut's, ⌘D.
enum QCHoldWords {
    static let key = "⌘D"
    static let label = "Hold to talk"
    static var line: String { "Hold \(key) to talk; letting go sends" }
    static let note = "A tap still starts and stops as before. Esc while holding drops what you said."
}

/// Where the held key is.
enum QCHoldPhase: Equatable {
    case idle
    /// Down for less than 0.35 s: it may be a tap.
    case pressed
    /// Held: letting go sends.
    case holding
    /// Let go: the last words are coming in; keys are still taken.
    case ending
}

/// What a hold leaves on the note row for a moment.
enum QCVoiceFlash: Equatable {
    case sent, cancelled, nothingHeard
    /// The message could not go (the picture viewer had no room for its open marks): it stays in the field.
    case refused

    var words: String {
        switch self {
        case .sent: return "Sent"
        case .cancelled: return "Cancelled. Nothing was sent."
        case .nothingHeard: return "Heard nothing. Nothing was sent."
        case .refused: return "Couldn't send it. Your words are still in the field."
        }
    }
    var tone: QCVoiceNoteTone { self == .sent ? .sent : .notice }
}

/// The press being watched.
struct QCHold {
    var phase = QCHoldPhase.idle
    /// When the key went down: the event's own time (NSEvent.timestamp), never when cl_quick got to it.
    var pressedAt: TimeInterval = 0
    /// The key that was pressed (its key code), whose release ends the hold.
    var keyCode: UInt16 = 0
    /// The field as it was when the key went down: Esc puts it back.
    var snapshot = ""
    /// Words were delivered by voice during this press (SpeechTranscriber's results; Dictation writes into the field itself, so
    /// for it a changed field is the sign: every key is taken during the press, so nothing else changes it).
    var voiceHeard = false
    /// ⌘ was let go before D was: D's auto-repeat must not type "d"s into the field, so its key-downs are taken until D's key-up
    /// (or a second, whichever comes first).
    var trailing = false
    var trailingTimer: (() -> Void)?
    /// Dictation can still write a late word after the stop: until its exit notice (or a second, or a key of the person's) the
    /// field is put back to this.
    var lateGuard: String?
    var lateTimer: (() -> Void)?
    var timer: (() -> Void)?
    var flashTimer: (() -> Void)?
    var monitor: Any?
}

extension QuickChat {
    /// How long a press is held before it is a hold (the sketch's 0.35 s), measured between the two key events' own times.
    static var holdAfter: TimeInterval = 0.35
    /// How long D's auto-repeat is taken after ⌘ was let go first, and how long Dictation's late words are guarded against.
    static var holdTail: TimeInterval = 1
    /// Runs the work after the delay and returns what cancels it (a check runs the work by hand).
    static var holdSchedule: (TimeInterval, @escaping () -> Void) -> (() -> Void) = { delay, work in
        let item = DispatchWorkItem(block: work)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return { item.cancel() }
    }
    /// How much longer Dictation listens after the release, for the words said just before it.
    static var holdSettle: TimeInterval = 0.35
    /// How long "Sent" and the other notes stay.
    static var holdFlash: (sent: TimeInterval, other: TimeInterval) = (1.5, 2)
    /// A check's own answer for the setting (nil: it is read; the checks never read this Mac's settings: off).
    static var holdToTalkSetting: (() -> Bool)?

    /// Hold to talk is on in Settings ▸ General ▸ Speech.
    var holdOn: Bool {
        if let own = Self.holdToTalkSetting { return own() }
        return QCQuiet.on ? false : settings.holdToTalk
    }

    // MARK: the press

    /// ⌘D went down. `isRepeat`: the key's own repeat. `timestamp`: the key-down event's own time. With the switch off it is the
    /// toggle it always was (repeats too); with it on the press toggles at once and, when it started voice input, is watched: a
    /// release less than 0.35 s after it (by the two events' times) was a tap and changes nothing more, a hold ends with the release.
    func dictateKey(isRepeat: Bool, keyCode: UInt16, timestamp: TimeInterval) {
        guard holdOn else { model.toggleDictation(); return }
        if isRepeat || hold.phase != .idle { return }
        holdEndTail()
        holdLateEnd()
        let startsVoice = model.dictation == .off && !model.isDictationActive
        model.toggleDictation()
        // a press that stopped voice input is a tap, whatever its length
        guard startsVoice else { return }
        hold.phase = .pressed
        hold.pressedAt = timestamp
        hold.voiceHeard = false
        hold.keyCode = keyCode
        hold.snapshot = model.field
        hold.timer = Self.holdSchedule(Self.holdAfter) { [weak self] in self?.holdBegins() }
        watchRelease()
    }

    /// 0.35 s passed (on cl_quick's own clock) with the key still down: the hold is lit. Only the release decides whether it was a
    /// hold (by the events' times): a busy main thread can run this late, or after a tap that was over long before.
    private func holdBegins() {
        guard hold.phase == .pressed else { return }
        hold.timer = nil
        // voice input did not start (Dictation off, a refused microphone): there is nothing to hold
        guard model.dictation != .off || voiceBusy else { holdReset(); return }
        hold.phase = .holding
        model.voiceFlash = nil
        model.holding = true
    }

    /// The press ended: D's key-up, or ⌘ let go; `time` is that event's own time. A press shorter than 0.35 s between the two
    /// events' times is a tap (nothing more: the press started voice input, as ⌘D always did), however late cl_quick handled them.
    func holdRelease(at time: TimeInterval) {
        guard hold.phase == .pressed || hold.phase == .holding else { return }
        guard time - hold.pressedAt >= Self.holdAfter else { holdReset(); return }
        if hold.phase == .pressed {
            holdBegins()          // its job had not run yet: this release says it was a hold
            guard hold.phase == .holding else { return }
        }
        holdFinish()
    }

    /// Let go after a hold: voice input ends with its last words, and the message goes only if something new was said by voice.
    private func holdFinish() {
        let before = hold.snapshot.trimmingCharacters(in: .whitespacesAndNewlines)
        let dictation = model.voiceEngine.map { !$0.isTranscriber } == true
        hold.phase = .ending
        hold.timer?(); hold.timer = nil
        // Dictation has no flush of its own: it listens a moment longer, so the words said just before the release land.
        // Not when nothing has been sent yet (a start waiting for its turn, an engine still being chosen): the wait runs
        // the run loop, and Dictation would start after the key was let go
        if Self.holdSettle > 0, model.dictation != .off, dictation, !dictationUnsent, !voiceBusy {
            let end = Date().addingTimeInterval(Self.holdSettle)
            while Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        }
        dictate(false)          // the last words are in the field before it is read
        // heard: the voice delivered words (SpeechTranscriber's results; a pasted or typed change is not "heard"; Dictation writes into
        // the field itself, and every key was taken during the press) AND the field is not the draft it was: noise can give a
        // provisional "uh" that an empty final then takes away, which leaves the stale draft exactly, and that is never sent
        let heard = (hold.voiceHeard || dictation) && model.field.trimmingCharacters(in: .whitespacesAndNewlines) != before
        // the note row stays from the hold's note to this one: the outcome is set before the hold's state is let go
        guard heard else { holdFlash(.nothingHeard); holdReset(); holdGuardLate(dictation, model.field); return }
        model.send()
        if model.field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            holdFlash(.sent)
        } else if model.barProblem == nil {
            holdFlash(.refused)          // (no profile and the like say why themselves)
        }
        holdReset()
        holdGuardLate(dictation, model.field)
    }

    /// Esc while holding (or the chat losing the keyboard): listening stops, what was said in this hold is dropped, nothing is
    /// sent, and the field is back to what it held; letting go afterwards does nothing.
    func holdCancel() {
        guard hold.phase == .holding else { holdReset(); return }
        let snapshot = hold.snapshot
        let dictation = model.voiceEngine.map { !$0.isTranscriber } == true
        hold.phase = .ending          // the stop below is ours, not somebody else's (and keys are still taken meanwhile)
        dictate(false, graceful: false)
        model.field = snapshot
        holdFlash(.cancelled)          // (the note row goes from the hold's note to this one without a gap)
        holdReset()
        holdGuardLate(dictation, snapshot)
    }

    // MARK: Dictation's late words

    /// Dictation can write a word after it was stopped (its input method delivers a moment later). Until its exit notice (a
    /// second at most, or a key of the person's) the field is put back to what the hold left in it: the draft after Esc, or
    /// what is left after a send. Not for SpeechTranscriber, whose late results are dropped by the run itself.
    private func holdGuardLate(_ dictation: Bool, _ field: String) {
        guard dictation else { return }
        hold.lateTimer?()
        hold.lateGuard = field
        hold.lateTimer = Self.holdSchedule(Self.holdTail) { [weak self] in self?.holdLateEnd() }
    }

    func holdLateEnd() {
        hold.lateTimer?(); hold.lateTimer = nil
        hold.lateGuard = nil
    }

    /// Dictation's exit notice came: a late word written since the hold ended is taken out again. Only a late word: the guard
    /// ends on any key or click of the person's (a right-click paste, a Waiting row's Ask are clicks), and the field is put back
    /// only when it is what the hold left plus something after it (a late insert appends; a field filled some other way, with
    /// no key or click, is not the guard's to undo).
    func holdLateReapply() {
        guard let kept = hold.lateGuard else { return }
        if model.field != kept, model.field.hasPrefix(kept) { model.field = kept }
        holdLateEnd()
    }

    /// Words arrived by voice (SpeechTranscriber's results): a hold that hears blanks has heard nothing.
    func holdHeard(_ text: String) {
        guard hold.phase != .idle, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        hold.voiceHeard = true
    }

    /// Voice input was ended by something else (the mic button, Return, Send, hiding, a new chat): there is no hold any more, and
    /// nothing more is done.
    func holdVoiceStopped() {
        guard hold.phase == .pressed || hold.phase == .holding else { return }
        holdReset()
    }

    /// A key down while ⌘D is down for talking: Esc (once it is a hold) drops what was said, every other key does nothing, from the
    /// press on (so ⌘⌫, ⌘V or ⌘Z in the first 0.35 s can't edit the field either). After ⌘ was let go first, D's own auto-repeat
    /// is taken until D's key-up. True when the event is taken. The panel asks this first, before any other key routing: the Waiting
    /// list's ⌘↩ and ⌘⌫ must never fire in the middle of a hold.
    func holdTakes(_ e: NSEvent) -> Bool {
        // a key of the person's while Dictation's late words are guarded: the field is theirs again
        if hold.lateGuard != nil { holdLateEnd() }
        if hold.trailing, e.keyCode == hold.keyCode { return true }
        switch hold.phase {
        case .holding:
            if Int(e.keyCode) == kVK_Escape { holdCancel() }
            return true
        case .ending: return true
        case .pressed: return Int(e.keyCode) != kVK_Escape          // (Esc in a tap's moment is Esc as ever)
        case .idle: return false
        }
    }

    /// The panel gave up the keyboard: a hold is cancelled, never sent; a press that wasn't held yet was a tap.
    func holdKeyLost() {
        switch hold.phase {
        case .holding, .ending: holdCancel()
        case .pressed: holdReset()
        case .idle: break
        }
    }

    // MARK: watching the release

    /// While a press lasts, a local monitor sees D's key-up (a key-up with ⌘ down never reaches the window) and ⌘ being let go.
    /// Not in the checks, which call `holdRelease` themselves.
    private func watchRelease() {
        guard !QCQuiet.on, hold.monitor == nil else { return }
        hold.monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyUp, .flagsChanged, .keyDown]) { [weak self] e in
            guard let self else { return e }
            // (after ⌘ was let go first, D's auto-repeat is swallowed here too: a monitor sees it before the field does)
            if e.type == .keyDown { return self.hold.trailing && e.keyCode == self.hold.keyCode ? nil : e }
            self.holdSees(e)
            return e
        }
    }

    /// An event the monitor (or a check) saw: the release is whichever of the two comes first. Its own time decides tap or hold.
    func holdSees(_ e: NSEvent) {
        if hold.trailing {
            if e.type == .keyUp, e.keyCode == hold.keyCode { holdEndTail() }
            return
        }
        guard hold.phase != .idle else { return }
        switch e.type {
        case .keyUp where e.keyCode == hold.keyCode:
            holdRelease(at: e.timestamp)
        case .flagsChanged where !e.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command):
            // ⌘ first: D may still be down, and its auto-repeat would type "d"s into the field
            hold.trailing = true
            hold.trailingTimer?()
            hold.trailingTimer = Self.holdSchedule(Self.holdTail) { [weak self] in self?.holdEndTail() }
            holdRelease(at: e.timestamp)
        default: break
        }
    }

    /// D's key-up (or a second) after ⌘ was let go first: its auto-repeat is typed again.
    func holdEndTail() {
        hold.trailingTimer?(); hold.trailingTimer = nil
        hold.trailing = false
        if hold.phase == .idle, let m = hold.monitor { NSEvent.removeMonitor(m); hold.monitor = nil }
    }

    private func holdReset() {
        hold.timer?(); hold.timer = nil
        // (the monitor stays while D's auto-repeat is still being taken)
        if !hold.trailing, let m = hold.monitor { NSEvent.removeMonitor(m); hold.monitor = nil }
        hold.phase = .idle
        if model.holding { model.holding = false }
    }

    /// "Sent", "Cancelled. Nothing was sent." or "Heard nothing. Nothing was sent." on the note row, for a moment.
    private func holdFlash(_ f: QCVoiceFlash) {
        hold.flashTimer?()
        model.voiceFlash = f
        hold.flashTimer = Self.holdSchedule(f == .sent ? Self.holdFlash.sent : Self.holdFlash.other) { [weak self] in
            self?.model.voiceFlash = nil
        }
    }
}
