// Hold to talk (Settings ▸ General ▸ App ▸ Hold to talk, off until chosen): a second way to use ⌘D. A tap still starts and stops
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

/// The words of the setting (General ▸ App); the key is the voice shortcut's, ⌘D.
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

    var words: String {
        switch self {
        case .sent: return "Sent"
        case .cancelled: return "Cancelled. Nothing was sent."
        case .nothingHeard: return "Heard nothing. Nothing was sent."
        }
    }
    var tone: QCVoiceNoteTone { self == .sent ? .sent : .notice }
}

/// The press being watched.
struct QCHold {
    var phase = QCHoldPhase.idle
    var pressedAt: TimeInterval = 0
    /// The key that was pressed (its key code), whose release ends the hold.
    var keyCode: UInt16 = 0
    /// The field as it was when the key went down: Esc puts it back, and "something new was said" is measured against it.
    var snapshot = ""
    var timer: (() -> Void)?
    var flashTimer: (() -> Void)?
    var monitor: Any?
}

extension QuickChat {
    /// How long a press is held before it is a hold (the sketch's 0.35 s).
    static var holdAfter: TimeInterval = 0.35
    /// cl_quick's own clock for the press (a check moves it by hand).
    static var holdClock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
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

    /// Hold to talk is on in Settings ▸ General ▸ App.
    var holdOn: Bool {
        if let own = Self.holdToTalkSetting { return own() }
        return QCQuiet.on ? false : settings.holdToTalk
    }

    // MARK: the press

    /// ⌘D went down. `isRepeat`: the key's own repeat. With the switch off it is the toggle it always was (repeats too); with it on
    /// the press toggles at once and, when it started voice input, is watched: a release before 0.35 s was a tap and changes
    /// nothing more, a hold ends with the release.
    func dictateKey(isRepeat: Bool, keyCode: UInt16) {
        guard holdOn else { model.toggleDictation(); return }
        if isRepeat || hold.phase != .idle { return }
        let startsVoice = model.dictation == .off && !model.isDictationActive
        model.toggleDictation()
        // a press that stopped voice input is a tap, whatever its length
        guard startsVoice else { return }
        hold.phase = .pressed
        hold.pressedAt = Self.holdClock()
        hold.keyCode = keyCode
        hold.snapshot = model.field
        hold.timer = Self.holdSchedule(Self.holdAfter) { [weak self] in self?.holdBegins() }
        watchRelease()
    }

    /// 0.35 s passed with the key still down.
    private func holdBegins() {
        guard hold.phase == .pressed else { return }
        hold.timer = nil
        // voice input did not start (Dictation off, a refused microphone): there is nothing to hold
        guard model.dictation != .off || voiceBusy else { holdReset(); return }
        hold.phase = .holding
        model.voiceFlash = nil
        model.holding = true
    }

    /// The press ended: D's key-up, or ⌘ let go.
    func holdRelease() {
        guard hold.phase == .pressed || hold.phase == .holding else { return }
        if hold.phase == .pressed {
            // a tap: nothing more (the press started voice input, as ⌘D always did)
            guard Self.holdClock() - hold.pressedAt >= Self.holdAfter else { holdReset(); return }
            holdBegins()          // the timer is late on a busy main thread: the clock says it is a hold
            guard hold.phase == .holding else { return }
        }
        holdFinish()
    }

    /// Let go after a hold: voice input ends with its last words, and the message goes only if something new was said.
    private func holdFinish() {
        let before = hold.snapshot.trimmingCharacters(in: .whitespacesAndNewlines)
        hold.phase = .ending
        hold.timer?(); hold.timer = nil
        // Dictation has no flush of its own: it listens a moment longer, so the words said just before the release land
        if Self.holdSettle > 0, model.dictation != .off, model.voiceEngine.map({ !$0.isTranscriber }) == true {
            let end = Date().addingTimeInterval(Self.holdSettle)
            while Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        }
        dictate(false)          // the last words are in the field before it is read
        let heard = model.field.trimmingCharacters(in: .whitespacesAndNewlines) != before
        holdReset()
        guard heard else { holdFlash(.nothingHeard); return }
        model.send()
        // (a message that could not go, no profile, says why itself and keeps the field: no "Sent" then)
        if model.field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { holdFlash(.sent) }
    }

    /// Esc while holding (or the chat losing the keyboard): listening stops, what was said in this hold is dropped, nothing is
    /// sent, and the field is back to what it held; letting go afterwards does nothing.
    func holdCancel() {
        guard hold.phase == .holding else { holdReset(); return }
        let snapshot = hold.snapshot
        holdReset()          // first: the stop below is ours, not somebody else's
        dictate(false, graceful: false)
        model.field = snapshot
        holdFlash(.cancelled)
    }

    /// Voice input was ended by something else (the mic button, Return, Send, hiding, a new chat): there is no hold any more, and
    /// nothing more is done.
    func holdVoiceStopped() {
        guard hold.phase == .pressed || hold.phase == .holding else { return }
        holdReset()
    }

    /// A key down while ⌘D is held to talk: Esc drops what was said, every other key does nothing. True when the event is taken.
    func holdTakes(_ e: NSEvent) -> Bool {
        switch hold.phase {
        case .holding:
            if Int(e.keyCode) == kVK_Escape { holdCancel() }
            return true
        case .ending: return true
        case .idle, .pressed: return false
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
        hold.monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyUp, .flagsChanged]) { [weak self] e in
            self?.holdSees(e)
            return e
        }
    }

    /// An event the monitor (or a check) saw: the release is whichever of the two comes first.
    func holdSees(_ e: NSEvent) {
        guard hold.phase != .idle else { return }
        switch e.type {
        case .keyUp where e.keyCode == hold.keyCode: holdRelease()
        case .flagsChanged where !e.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command): holdRelease()
        default: break
        }
    }

    private func holdReset() {
        hold.timer?(); hold.timer = nil
        if let m = hold.monitor { NSEvent.removeMonitor(m); hold.monitor = nil }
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
