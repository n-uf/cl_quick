// Voice input in the app: what the speech engines (Modules/cl_speech: Apple's SpeechTranscriber beside macOS Dictation, and the
// choice between them) are told, and what the Settings row and the mic button read back. The engines have no setting, no UI and
// no app state; this file is where the Voice input setting, the fixed voice language and the checks' stand-ins meet them.
//
// The choice is the person's, in Settings ▸ General ▸ Speech ▸ Voice input (QCVoiceInputChoice, saved with the other settings):
// Automatic (`auto`, the default), On this Mac (`transcriber`) or macOS Dictation (`dictation`). `transcriber` is `auto` that
// doesn't give up on missing assets: it installs them first and then starts (the button stays "starting" until they are in).
// Everything else that makes SpeechTranscriber impossible (an older macOS, a language it doesn't support, a refused
// microphone) still ends in Dictation, and the Settings row says so in one quiet line (QCVoice.availability, which also
// reads whether macOS Dictation can run: a choice that can't is shown dimmed there, and with Dictation chosen but off the
// engine is what Automatic would pick).
//
// The words go into the field through QCVoiceInsert (VoiceInsert.swift).

import AppKit
import Carbon.HIToolbox
import cl_speech
import Foundation
import quick_ui

extension QCVoiceMode {
    /// Automatic, On this Mac, macOS Dictation.
    init(_ choice: QCVoiceInputChoice) {
        switch choice {
        case .automatic: self = .auto
        case .onThisMac: self = .transcriber
        case .dictation: self = .dictation
        }
    }
}

extension QCVoiceEngine {
    /// What the mic button (quick_ui) is told: a mark for Dictation, none for SpeechTranscriber.
    var micEngine: QCMicEngine { isTranscriber ? .transcriber : .dictation }
}

extension QuickChat {
    /// The mode a Voice input setting means.
    static func voiceInputMode(for settings: QuickChatSettings) -> QCVoiceMode { QCVoiceMode(settings.voiceInput) }
    /// A check's own answer for the mode (nil: the setting is read).
    static var voiceMode: (() -> QCVoiceMode)?
    /// The mode now: the Voice input setting of this chat's own settings (Settings ▸ General ▸ Speech). The checks never read this Mac's own
    /// settings: with QCQuiet on it is Dictation, as before SpeechTranscriber, unless a check sets its own.
    var voiceModeNow: QCVoiceMode {
        if let own = Self.voiceMode { return own() }
        return QCQuiet.on ? .dictation : Self.voiceInputMode(for: settings)
    }
    /// A check's own answer for the fixed voice language (nil: the setting is read; `.some(nil)`: Follow keyboard).
    static var voiceLanguage: (() -> QCVoiceLanguage?)?
    /// The voice language fixed in Settings ▸ General ▸ Speech now; nil is Follow keyboard. A check that sets none gets Follow keyboard
    /// under QCQuiet, as for the mode.
    var voiceLanguageNow: QCVoiceLanguage? {
        if let own = Self.voiceLanguage { return own() }
        return QCQuiet.on ? nil : settings.voiceLanguage
    }
    /// Whether macOS Dictation can run, so that choosing it is Dictation as ever with nothing asked of the Mac's languages. A
    /// check that sets no voice mode of its own (the chat is then Dictation under QCQuiet) never reads this Mac's preferences.
    var dictationRuns: Bool { (QCQuiet.on && Self.voiceMode == nil) || Self.voiceSystem.dictation() == nil }
    /// A start that waits for On this Mac's language to be set up (the run installs it first, no start timeout): the setting
    /// says On this Mac, or macOS Dictation can't run, so On this Mac is all there is.
    var voicePatient: Bool { voiceModeNow == .transcriber || !dictationRuns }
    /// What the engine choice asks the Mac (a check replaces it).
    static var voiceSystem = QCVoiceSystem.live
    /// A SpeechTranscriber run for a locale (`installFirst`: the setting is On this Mac); nil where there is none. A check
    /// replaces it with a stand-in that never touches the microphone.
    static var voiceMake: (Locale, Bool) -> QCVoiceRecognizing? = { locale, installFirst in
        if #available(macOS 26, *) { return QCTranscriberRun(locale: locale, installFirst: installFirst) }
        return nil
    }
}

extension QCVoiceSystem {
    /// This Mac's own facts: the engines' own, and the keyboard's language, which the app reads (Carbon's input sources).
    static let live = QCVoiceSystem.make(keyboardLanguage: { QCVoice.keyboardLanguage() })
}

extension QCVoice {
    /// The language of the current keyboard input source ("en", "ru"), nil when it names none. Main thread.
    static func keyboardLanguage() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else { return nil }
        return (Unmanaged<CFArray>.fromOpaque(raw).takeUnretainedValue() as? [String])?.first
    }

    /// What the Settings row shows about this Mac: which choices can work and why one can't. "On this Mac" can work when the
    /// language is supported and its assets are installed, or can still be installed (that choice downloads them from Apple
    /// itself, so it counts as can, with `needsDownload`). Looks only: nothing is installed, recorded or asked of the person
    /// (the supported and installed lists, the microphone's permission status, two preferences).
    @MainActor
    static func availability(_ system: QCVoiceSystem, fixed: QCVoiceLanguage? = nil) async -> QCVoiceInputAvailability {
        var out = QCVoiceInputAvailability(dictation: system.dictation())
        // what On this Mac itself would do: asked as if Dictation could run, so a missing language shows as to download (and a
        // language of the Dictation group asked of On this Mac, which has none: "isn't available for Ukrainian")
        var probe = system
        probe.dictation = { nil }
        let ask = fixed.map { QCVoiceLanguage(id: $0.id, group: .onThisMac) }
        switch await choose(probe, mode: .auto, fixed: ask, install: false) {
        case .transcriber: break
        case .dictation(.assetsMissing): out.needsDownload = true
        case .dictation(let reason):
            switch reason {
            case .oldMacOS: out.onThisMac = .oldMacOS
            case .unavailable: out.onThisMac = .thisMac
            case .microphoneDenied: out.onThisMac = .microphone
            case .unsupportedLanguage(let code):
                out.onThisMac = .language(code.isEmpty ? nil : Locale(identifier: "en").localizedString(forLanguageCode: code))
            case .chosen, .fixedLanguage, .assetsMissing, .failed: break
            }
        }
        return out
    }

    /// Opens the System Settings pane that fixes an unavailable choice (the Keyboard pane, where Dictation is switched on, or
    /// Privacy ▸ Microphone).
    static func openSettings(_ fix: QCVoiceInputFix) {
        let pane: String
        switch fix {
        case .keyboard: pane = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
        case .microphone: pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        // (Dictation is a section of the Keyboard pane; a Mac that doesn't know the anchor opens the pane itself)
        case .dictation: pane = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Dictation"
        }
        if let url = URL(string: pane) { NSWorkspace.shared.open(url) }
    }
}
