// QCDictation: macOS's own Dictation into the chat's field, started and stopped by the field row's mic button.
//
// The panel stays non-activating: cl_quick never comes forward. Dictation, like typing, goes to the key window's first
// responder, and the panel becomes key without activating the app (as it does for the shortcut), so the field gets
// what is dictated, not the app behind. The button first makes the panel key and the field its first responder, then
// sends `startDictation:` down the responder chain, as the Edit menu's Start Dictation… would. (NSApplication takes
// `startDictation:`, NSTextView doesn't, on macOS 26: the action goes up the chain to the app, which starts Dictation for
// the text that has the keyboard, our field.)
//
// Stopping never goes that way. NSApplication's `stopDictation:` is the same as its `startDictation:` (on macOS 26 both
// are `[[NSDictationManager defaultManager] dictationItemSelected:]`, the Edit menu item's toggle), and the manager picks
// the action from its own idea of the state, which a never-active app doesn't keep: sent while Dictation ran, it left it
// running; sent after Dictation ended, it could start it again. Dictation is an input method (Ironwood) of the field's
// text input context, so it is ended there, as switching apps ends it (`end`).
//
// macOS has no API that says whether Dictation is running, but its input method posts a notice when it enters and when
// it leaves Dictation mode (QCDictationWatch), so the button follows those (QuickChatModel.DictationState):
//   off       a plain mic.
//   starting  after a click (or ⌘D) once `startDictation:` was sent, until the enter notice comes while the panel is
//             key; a still, paler mic, "Starting Dictation…". A click cancels. With no enter notice within 3 s it goes
//             back to off and says "Dictation didn't start." (an enter that comes later turns it on, and takes the
//             line away).
//   on        the enter notice came while the panel is key, whoever started Dictation: the button, macOS's shortcut,
//             the Dictation key. mic.fill in clay, "Stop dictation".
// An exit notice (not in the first moments after a start: a stale one), a send, Stop, a new chat, the panel hiding and
// the panel losing the keyboard turn starting or on back to off (the ones from our side also stop Dictation).

import AppKit
import cl_speech
import quick_ui

/// Dictation ending, whatever ended it: a click on its floating mic, Esc, the Dictation key, its own timeout. Dictation's
/// input method (DictationIM) posts the distributed notification `DictationIMNotificationDidExitDictationMode` when it
/// leaves Dictation mode; AppKit's NSDictationManager follows Dictation's state by the same notification. A never-active
/// app gets distributed notifications only when it says so (AppKit suspends them while an app isn't active; that is
/// also why NSDictationManager's state, and so NSApplication's stopDictation:, goes stale in cl_quick), so it is
/// observed with `.deliverImmediately`. The notification is system-wide and says nothing about which text it ended in:
/// it only ever turns the button's state off, never stops anything, so an exit from Dictation elsewhere costs at most a
/// tinted button gone while Dictation runs on (the next click starts it again: still harmless).
///
/// Its twin, `DictationIMNotificationDidEnterDictationMode`, says Dictation started, also when macOS's own shortcut or
/// the Dictation key started it, which only this notice tells. Return with marked text counts as Dictation's only once
/// Dictation really entered (the button is `on`: an enter notice with no exit since, or the field's input source is
/// Dictation's), never for `starting`, which waits for the notice; marked text is also what an input method (Korean,
/// Japanese, Chinese, Vietnamese) composes.
final class QCDictationWatch: NSObject {
    static let exitName = Notification.Name("DictationIMNotificationDidExitDictationMode")
    static let enterName = Notification.Name("DictationIMNotificationDidEnterDictationMode")
    /// Called on the main thread when Dictation left Dictation mode.
    var onExit: () -> Void = {}
    /// Called on the main thread when Dictation entered Dictation mode.
    var onEnter: () -> Void = {}
    private let listening: Bool

    /// `listen`: false in the checks, which call `exited` and `entered` themselves (a real Dictation elsewhere must not
    /// reach them).
    init(listen: Bool) {
        listening = listen
        super.init()
        guard listen else { return }
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(exited(_:)), name: Self.exitName, object: nil, suspensionBehavior: .deliverImmediately)
        center.addObserver(self, selector: #selector(entered(_:)), name: Self.enterName, object: nil, suspensionBehavior: .deliverImmediately)
    }
    deinit { if listening { DistributedNotificationCenter.default().removeObserver(self) } }

    @objc func exited(_ n: Notification) {
        if Thread.isMainThread { onExit() } else { DispatchQueue.main.async { [weak self] in self?.onExit() } }
    }
    @objc func entered(_ n: Notification) {
        if Thread.isMainThread { onEnter() } else { DispatchQueue.main.async { [weak self] in self?.onEnter() } }
    }
}

enum QCDictation {
    static let start = Selector(("startDictation:"))
    /// NSApplication's `stopDictation:`: a toggle (see above), never sent.
    static let stop = Selector(("stopDictation:"))
    /// The text input context's own stop: hides the Dictation HUD and ends the Ironwood session, without selecting the
    /// Dictation input method (a session that isn't running stays so). Private, so only sent when the context takes it.
    static let stopSession = Selector(("_stopDictation:"))
    /// The steps that end Dictation in the field's text input context, in order (after the field commits its marked text):
    /// the input method drops its provisional text (the field has it now), the session stops, and the context gives up
    /// the keyboard and takes it back (`deactivate` ends the input method's session as switching apps does; `activate`
    /// gives the field the keyboard again, the caret where it was).
    static let discard = #selector(NSTextInputContext.discardMarkedText)
    static let deactivate = #selector(NSTextInputContext.deactivate)
    static let activate = #selector(NSTextInputContext.activate)
    static let stopSteps = [discard, stopSession, deactivate, activate]

    /// Sends an action to the target when it takes it, else down the responder chain (the key window's first responder
    /// first); whether something took it. A check replaces it, so no real Dictation ever starts or stops in one.
    static var send: (Selector, AnyObject?) -> Bool = { sel, target in
        NSApp.sendAction(sel, to: target?.responds(to: sel) == true ? target : nil, from: nil)
    }
    /// Whether the target or something in the responder chain takes an action (a check replaces it too).
    static var handles: (Selector, AnyObject?) -> Bool = { sel, target in
        target?.responds(to: sel) == true || NSApp.target(forAction: sel, to: nil, from: nil) != nil
    }

    /// Dictation's input source (DictationIM.app's bundle ID, its TISInputSourceID: an input source of type palette, which
    /// the field's text input context selects while Dictation runs).
    static let sourceID = "com.apple.inputmethod.ironwood"

    /// The input source ID the text input context has selected (`selectedKeyboardInputSource`); a check replaces it, so
    /// the checks can play an input method or Dictation without either running.
    static var inputSource: (NSTextInputContext?) -> String? = { $0?.selectedKeyboardInputSource }

    /// Whether the field's text input context has Dictation's input source selected.
    static func inputSourceIsDictation(_ field: NSResponder?) -> Bool {
        inputSource((field as? NSTextView)?.inputContext) == sourceID
    }

    /// Whether Dictation is turned off in macOS, and by whom: read-only, from the system's own preferences, nothing started
    /// and no permission asked. System Settings ▸ Keyboard ▸ Dictation writes two preferences: `Dictation Enabled`
    /// (assistant.support), the switch itself, is trusted when it is there; `AppleDictationAutoEnable` (HIToolbox, set when
    /// the enable question was answered) is read only when it is missing. An administrator's profile can
    /// forbid it (`allowDictation` false in com.apple.applicationaccess, a managed preference). A setting not found counts as
    /// on, and starting it then simply does nothing.
    static func systemState() -> QCDictationUnavailable? {
        func flag(_ domain: String, _ key: String) -> Bool? {
            (UserDefaults(suiteName: domain)?.object(forKey: key) as? NSNumber)?.boolValue
        }
        if CFPreferencesCopyAppValue("allowDictation" as CFString, "com.apple.applicationaccess" as CFString) as? Bool == false { return .blocked }
        return state(enabled: flag("com.apple.assistant.support", "Dictation Enabled"), autoEnable: flag("com.apple.HIToolbox", "AppleDictationAutoEnable"))
    }

    /// The two preferences as the switch reads them: `Dictation Enabled` when present, else `AppleDictationAutoEnable`.
    static func state(enabled: Bool?, autoEnable: Bool?) -> QCDictationUnavailable? {
        (enabled ?? autoEnable) == false ? .off : nil
    }

    // MARK: Dictation's languages (read only, nothing started, nothing written)

    /// The languages Dictation offers on this Mac, as the system lists them for its offline status in the Assistant preferences
    /// (one key per language, "uk-UA"). That list is not a published setting: when it is missing or does not look like a list
    /// of languages, the ones macOS 26 ships are used instead (`builtInLanguages`).
    static func languages() -> [String] {
        let status = CFPreferencesCopyAppValue("Offline Dictation Status" as CFString, "com.apple.assistant.support" as CFString) as? [String: Any]
        let found = (status?.keys.filter(isLanguageID)) ?? []
        return found.count >= 10 ? found.sorted() : builtInLanguages
    }

    /// The 54 languages macOS 26's Dictation lists (this Mac's own list, 2026-12-03).
    static let builtInLanguages = [
        "ar-SA", "ca-ES", "cs-CZ", "da-DK", "de-AT", "de-CH", "de-DE", "el-GR", "en-AU", "en-CA", "en-GB", "en-IE", "en-IN", "en-NZ",
        "en-SG", "en-US", "en-ZA", "es-CL", "es-ES", "es-MX", "es-US", "fi-FI", "fr-BE", "fr-CA", "fr-CH", "fr-FR", "he-IL", "hi-IN",
        "hr-HR", "hu-HU", "id-ID", "it-CH", "it-IT", "ja-JP", "ko-KR", "ms-MY", "nb-NO", "nl-BE", "nl-NL", "pl-PL", "pt-BR", "pt-PT",
        "ro-RO", "ru-RU", "sk-SK", "sv-SE", "th-TH", "tr-TR", "uk-UA", "vi-VN", "yue-CN", "zh-CN", "zh-HK", "zh-TW"]

    /// A language identifier as the preferences write it: a language, then a region ("en-GB", "en_GB", "yue-CN").
    static func isLanguageID(_ s: String) -> Bool {
        s.range(of: "^[a-z]{2,3}[-_][A-Za-z0-9]{2,4}$", options: .regularExpression) != nil
    }

    /// The languages Dictation itself is set to (System Settings ▸ Keyboard ▸ Dictation writes `DictationIMPreferredLanguageIdentifiers`
    /// in the speech recognition preferences; not a published setting), first the current one; nil unless it is a plain list of
    /// language identifiers.
    static func ownLanguages() -> [String]? {
        let raw = CFPreferencesCopyAppValue("DictationIMPreferredLanguageIdentifiers" as CFString,
                                            "com.apple.speech.recognition.AppleSpeechRecognition.prefs" as CFString)
        guard let list = raw as? [String], !list.isEmpty, list.allSatisfy(isLanguageID) else { return nil }
        return list
    }

    /// Whether Dictation can't run (off in macOS or not allowed); a check replaces it.
    static var isOff: () -> Bool = { systemState() != nil }
    /// Whether it is an administrator that forbids it (the quiet line then says so); a check replaces it (and never reads this
    /// Mac's own preferences: QCQuiet).
    static var isBlocked: () -> Bool = { !QCQuiet.on && systemState() == .blocked }

    /// The one line said when it is off (once a run), and when it didn't start; the one when the administrator forbids it.
    static let offWords = "Dictation is off: System Settings ▸ Keyboard ▸ Dictation."
    static let blockedWords = "Dictation is turned off by your administrator."
    static var offNote: String { isBlocked() ? blockedWords : offWords }
    static let failedWords = "Dictation didn't start. Try again, or press the Dictation key."
    /// The quiet line when macOS's enter notice didn't come within `QuickChat.startTimeout` of a start.
    static let timeoutWords = "Dictation didn't start."

    /// Starts Dictation for the field (the panel's first responder); whether it was taken.
    @discardableResult static func begin(for field: NSResponder?) -> Bool { send(start, field) }

    /// Ends Dictation in the field, keeping what it wrote: the field commits Dictation's marked text first, then its text
    /// input context runs `stopSteps`, each sent straight to the context and only when it takes it (never down the chain:
    /// NSApplication answers `activate` and `stopDictation:`). Each step is harmless when Dictation has ended already, and
    /// none can start it (nothing toggles, nothing selects the Dictation input method). `refocus` then makes sure the
    /// field has the keyboard; without a text input context it does the work itself (the field gives up the keyboard and
    /// takes it back). The context takes the keyboard back only while the field has it in the key window.
    static func end(for field: NSResponder?, refocus: () -> Void) {
        guard let tv = field as? NSTextView, let ctx = tv.inputContext else { refocus(); return }
        if tv.hasMarkedText() { tv.unmarkText() }
        let focused = tv.window?.isKeyWindow == true && tv.window?.firstResponder === tv
        for sel in stopSteps where ctx.responds(to: sel) {
            if sel == activate, !focused { continue }
            _ = send(sel, ctx)
        }
        refocus()
    }
}
