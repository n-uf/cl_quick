// What can be known about macOS's own Dictation without the app (the speech module, Modules/cl_speech): whether it is turned off
// and by whom, the languages it lists, the one it is set to, and the two notices its input method posts when it enters and when it
// leaves Dictation mode. Read only: nothing is started, written or asked of the person. Starting and ending Dictation in the chat's
// field goes through the responder chain and the field's text input context, so that half is the app's (Sources/Dictation.swift,
// which also tells how the mic button follows these notices).

import Foundation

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
@preconcurrency @MainActor public final class QCDictationWatch: NSObject {
    public static let exitName = Notification.Name("DictationIMNotificationDidExitDictationMode")
    public static let enterName = Notification.Name("DictationIMNotificationDidEnterDictationMode")
    /// Called on the main thread when Dictation left Dictation mode.
    public var onExit: () -> Void = {}
    /// Called on the main thread when Dictation entered Dictation mode.
    public var onEnter: () -> Void = {}
    private let listening: Bool

    /// `listen`: false in the checks, which call `exited` and `entered` themselves (a real Dictation elsewhere must not
    /// reach them).
    public init(listen: Bool) {
        listening = listen
        super.init()
        guard listen else { return }
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(exited(_:)), name: Self.exitName, object: nil, suspensionBehavior: .deliverImmediately)
        center.addObserver(self, selector: #selector(entered(_:)), name: Self.enterName, object: nil, suspensionBehavior: .deliverImmediately)
    }
    deinit { if listening { DistributedNotificationCenter.default().removeObserver(self) } }

    @objc public nonisolated func exited(_ n: Notification) { onMain { $0.onExit() } }
    @objc public nonisolated func entered(_ n: Notification) { onMain { $0.onEnter() } }

    /// At once on the main thread; from any other by way of the main queue.
    private nonisolated func onMain(_ tell: @escaping @MainActor (QCDictationWatch) -> Void) {
        if Thread.isMainThread { MainActor.assumeIsolated { tell(self) } }
        else { DispatchQueue.main.async { [weak self] in if let self { tell(self) } } }
    }
}

public enum QCDictation {
    /// Whether Dictation is turned off in macOS, and by whom: read-only, from the system's own preferences, nothing started
    /// and no permission asked. System Settings ▸ Keyboard ▸ Dictation writes two preferences: `Dictation Enabled`
    /// (assistant.support), the switch itself, is trusted when it is there; `AppleDictationAutoEnable` (HIToolbox, set when
    /// the enable question was answered) is read only when it is missing. An administrator's profile can
    /// forbid it (`allowDictation` false in com.apple.applicationaccess, a managed preference). A setting not found counts as
    /// on, and starting it then simply does nothing.
    public static func systemState() -> QCDictationUnavailable? {
        func flag(_ domain: String, _ key: String) -> Bool? {
            (CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? NSNumber)?.boolValue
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

}
