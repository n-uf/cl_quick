// The voice input's checks (Modules/cl_speech/Listen.swift, Sources/Voice.swift, Sources/Chat.swift ▸ SpeechTranscriber): which engine each start uses (an older
// macOS, a supported language with its assets, with none, an unsupported language, a refused microphone, the Voice input
// setting of Settings ▸ Speech), the words going into the field (volatile then final, at the caret, with text after it and with picture chips near),
// stopping (the button, ⌘D, Esc, hide, send, the keyboard leaving) leaving no provisional text, the fallback to Dictation, the
// mic button's mark for Dictation (drawn, pixels) and nothing written to disk.
//
// No microphone, no speech model, no sound, no permission prompt: the Mac is a stand-in (FakeMac answers languages, assets and
// permission), the listening run is a stand-in (FakeVoiceRun is told what was "heard"), Dictation is the mic section's recorder
// (QCDictation.send), and a pasteboard of this check's own makes the chips. The real panel is opened the way the other checks
// open it (quiet: nothing on the screen, no key, no sound), no mouse.
//   (called from Checks/panel/main.swift)

import AppKit
@testable import cl_speech
import SwiftUI
@testable import quick_ui

/// A Mac that answers what the engine choice asks, and counts the questions.
final class FakeMac {
    var os = true, available = true, mic = QCMicAccess.granted
    var dictation: QCDictationUnavailable?
    var keyboard: String? = "en"
    var preferred = ["en-US"]
    var supportedIDs: Set<String> = ["en-US", "en-GB", "de-DE"]
    var installedIDs: Set<String> = ["en-US", "en-GB", "de-DE"]
    var asked: [Locale] = [], installs: [Locale] = []
    /// The languages macOS Dictation lists on this Mac, and the one(s) it is set to speak (nil: not readable).
    var dictationLangs: [String] = []
    var dictationOwn: [String]?
    var supportedCalls = 0
    /// Seconds the Mac takes to say which locales are supported (a slow engine choice).
    var slow = 0.0

    var system: QCVoiceSystem {
        QCVoiceSystem(
            osSupported: { self.os }, available: { self.available },
            keyboardLanguage: { self.keyboard }, preferred: { self.preferred },
            supported: { want in
                self.supportedCalls += 1; self.asked.append(want)
                if self.slow > 0 { try? await Task.sleep(nanoseconds: UInt64(self.slow * 1_000_000_000)) }
                return self.resolve(want)
            },
            installed: { self.installedIDs.contains($0.identifier(.bcp47)) },
            mic: { self.mic }, install: { self.installs.append($0) }, dictation: { self.dictation },
            supportedLocales: { self.supportedIDs.sorted().map { Locale(identifier: $0) } },
            installedLocales: { self.installedIDs.sorted().map { Locale(identifier: $0) } },
            dictationLanguages: { self.dictationLangs }, dictationOwn: { self.dictationOwn })
    }
    /// The supported locale equivalent to a wanted one: the same id, else one of the same language.
    func resolve(_ want: Locale) -> Locale? {
        let id = want.identifier(.bcp47)
        if supportedIDs.contains(id) { return Locale(identifier: id) }
        let code = QCVoice.languageCode(id)
        return supportedIDs.sorted().first { QCVoice.languageCode($0) == code }.map { Locale(identifier: $0) }
    }
}

/// A listening run that hears nothing by itself: the check calls its callbacks.
final class FakeVoiceRun: QCVoiceRecognizing {
    var onRunning: (() -> Void)?
    var onVolatile: ((String) -> Void)?
    var onFinal: ((String) -> Void)?
    var onFail: ((QCVoiceFailure) -> Void)?
    let locale: Locale, installFirst: Bool
    var started = 0, stopped = 0, graceful = 0
    /// What the analyzer still delivers after a user's stop, and how long after it: `stopGracefully` waits for it like the real
    /// run does (the run loop keeps running), up to its window.
    var late: String?
    var lateDelay = 0.05
    init(_ l: Locale, _ i: Bool) { locale = l; installFirst = i }
    func start() { started += 1 }
    func stop() { stopped += 1 }
    /// Something that happens while a stop waits (a new chat, say), 0.02 s into the wait.
    var midFlush: (() -> Void)?
    /// The real order: a result is delivered by a queued block on the main queue, and the flushed signal is queued after it (so
    /// the wait can't end before the result has been delivered).
    func stopGracefully(within seconds: TimeInterval) {
        graceful += 1
        if let during = midFlush { midFlush = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { during() } }
        guard let words = late else { return }
        late = nil
        var done = false
        let at = DispatchTime.now() + lateDelay
        DispatchQueue.main.asyncAfter(deadline: at) {
            self.onFinal?(words)
            DispatchQueue.main.async { done = true }
        }
        let end = Date().addingTimeInterval(seconds)
        while !done, Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
    }
    func running() { onRunning?() }
    func heard(_ s: String) { onVolatile?(s) }
    func said(_ s: String) { onFinal?(s) }
    func fail(_ f: QCVoiceFailure) { onFail?(f) }
}

/// The engine's locale or reason as a short string, for comparing and for a failure's detail.
func voiceWords(_ e: QCVoiceEngine?) -> String {
    switch e {
    case .none: return "nil"
    case .transcriber(let l)?: return "transcriber(\(l.identifier(.bcp47)))"
    case .dictation(let r)?:
        switch r {
        case .chosen: return "dictation(chosen)"
        case .fixedLanguage(let c): return "dictation(fixed language \(c))"
        case .oldMacOS: return "dictation(oldMacOS)"
        case .unavailable: return "dictation(unavailable)"
        case .unsupportedLanguage(let c): return "dictation(unsupported \(c))"
        case .assetsMissing(let l): return "dictation(assets missing \(l.identifier(.bcp47)))"
        case .microphoneDenied: return "dictation(microphone denied)"
        case .failed(let s): return "dictation(failed: \(s))"
        }
    }
}

/// The mic button drawn headless (no window, no microphone): its pixels at a scale of 4.
@MainActor func micPixels(_ engine: QCMicEngine, _ state: QCMicState = .off, language: QCVoiceLanguageShown? = nil) -> NSBitmapImageRep? {
    let view = QCMicButton(state: state, engine: engine, language: language) {}
        .environment(\.qcRendering, true)
        .frame(width: 28, height: 28)
        .background(QCColor.window)
    let r = ImageRenderer(content: view)
    r.scale = 4
    return r.cgImage.map { NSBitmapImageRep(cgImage: $0) }
}

@MainActor func voiceChecks() {
    let passedBefore = passed, failedBefore = failed
    guard let p = panel() else { print("FAIL voice: the panel"); exit(1) }
    let m = chat.model
    let keep = (mode: QuickChat.voiceMode, system: QuickChat.voiceSystem, make: QuickChat.voiceMake, timeout: QuickChat.voiceStartTimeout,
                send: QCDictation.send, handles: QCDictation.handles, isOff: QCDictation.isOff)
    let defaultMode = chat.voiceModeNow          // before any check sets its own: what the app itself reads under QCQuiet
    let mac = FakeMac()
    var mode = QCVoiceMode.auto
    var runs: [FakeVoiceRun] = []
    var sent: [(Selector, AnyObject?)] = []
    QuickChat.voiceMode = { mode }
    QuickChat.voiceSystem = mac.system
    QuickChat.voiceMake = { l, i in let r = FakeVoiceRun(l, i); runs.append(r); return r }
    QCDictation.send = { sel, target in sent.append((sel, target)); return true }
    QCDictation.handles = { _, _ in true }
    QCDictation.isOff = { false }
    let board = NSPasteboard(name: NSPasteboard.Name("cl-quick-voice-check-\(UUID().uuidString)"))
    defer {
        QuickChat.voiceMode = keep.mode; QuickChat.voiceSystem = keep.system; QuickChat.voiceMake = keep.make
        QuickChat.voiceStartTimeout = keep.timeout
        QCDictation.send = keep.send; QCDictation.handles = keep.handles; QCDictation.isOff = keep.isOff
        board.releaseGlobally()
    }
    let tmpBefore = Set((try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? [])
    let supportBefore = Set((try? FileManager.default.contentsOfDirectory(atPath: Files.folder.path)) ?? [])

    func choose(_ mode: QCVoiceMode, install: Bool = true) -> QCVoiceEngine {
        var out: QCVoiceEngine?
        Task { @MainActor in out = await QCVoice.choose(mac.system, mode: mode, install: install) }
        spinUntil(5) { out != nil }
        return out ?? .dictation(.failed("no answer"))
    }
    func reset() {
        mac.os = true; mac.available = true; mac.mic = .granted; mac.dictation = nil; mac.keyboard = "en"; mac.preferred = ["en-US"]
        mac.supportedIDs = ["en-US", "en-GB", "de-DE"]; mac.installedIDs = ["en-US", "en-GB", "de-DE"]
        mac.asked = []; mac.installs = []; mac.supportedCalls = 0; mac.slow = 0
    }

    // ── the Voice input setting (Settings ▸ Speech): its choices, storage, words and the engine choice ───────────────────────
    check("setting: the three choices, in order, with their plain words (Automatic, On this Mac, macOS Dictation)",
          QCVoiceInputChoice.allCases == [.automatic, .onThisMac, .dictation] && QCVoiceInputChoice.allCases.map(\.title) == ["Automatic", "On this Mac", "macOS Dictation"])
    check("setting: the choices map to the engine choice: Automatic is auto, On this Mac is transcriber, macOS Dictation is dictation",
          QCVoiceMode(.automatic) == .auto && QCVoiceMode(.onThisMac) == .transcriber && QCVoiceMode(.dictation) == .dictation)
    var voiceSettings = QuickChatSettings()
    check("setting: Automatic is the default, and a settings file with no such key (or an unknown choice) is Automatic",
          voiceSettings.voiceInput == .automatic
            && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data("{}".utf8)))?.voiceInput == .automatic
            && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data(#"{"voiceInput":"whisper"}"#.utf8)))?.voiceInput == .automatic)
    check("setting: each choice is kept with the other settings (the file holds it) and read back",
          QCVoiceInputChoice.allCases.allSatisfy { c in
              voiceSettings.voiceInput = c
              guard let data = try? JSONEncoder().encode(voiceSettings), let back = try? JSONDecoder().decode(QuickChatSettings.self, from: data) else { return false }
              return back.voiceInput == c && back == voiceSettings && QuickChat.voiceInputMode(for: back) == QCVoiceMode(c)
          })
    check("setting: the settings file holds the choice under voiceInput with the words' raw values",
          { var s = QuickChatSettings(); s.voiceInput = .onThisMac
            return String(data: (try? JSONEncoder().encode(s)) ?? Data(), encoding: .utf8)?.contains(#""voiceInput":"onThisMac""#) == true }())
    check("setting: the checks never read this Mac's own settings (QCQuiet makes the default engine Dictation, read from the chat's own settings)", keep.mode == nil && defaultMode == .dictation)
    // (no defaults key named voiceEngine remains: Checks/panel.sh greps the sources for it, and for UserDefaults in the speech module and Voice.swift)

    // the row: what each choice says (the line under it while chosen, and its tooltip), a choice that can't work here dimmed with
    // its reason, and what is used instead when the chosen one can't work
    let allFine = QCVoiceInputAvailability()
    check("setting: what each choice says and when to choose it, in plain words (Automatic picks for you; no Recommended tag)",
          QCVoiceInputWords.description(.automatic) == "Picks for you: on-device recognition when your language supports it, otherwise macOS Dictation."
            && QCVoiceInputWords.description(.onThisMac) == "Apple's recognizer runs on this Mac only; your voice never leaves it. Choose it for privacy; supports fewer languages."
            && QCVoiceInputWords.description(.onThisMac, needsDownload: true) == "Apple's recognizer runs on this Mac only; your voice never leaves it. Your language is downloaded from Apple first."
            && QCVoiceInputWords.description(.dictation) == "Same as the Dictation key. Use it for languages On this Mac doesn't support. Depending on settings, macOS may send your voice to Apple."
            && QCVoiceInputChoice.allCases.allSatisfy { !QCVoiceInputWords.description($0).contains("Recommended") && !QCVoiceInputWords.description($0).contains("Best for most") })
    check("setting: with everything working the line is the chosen choice's description, and each tooltip repeats its own",
          QCVoiceInputChoice.allCases.allSatisfy { c in
              QCVoiceInputWords.line(c, allFine) == QCVoiceInputLine(text: QCVoiceInputWords.description(c), fix: nil)
                && QCVoiceInputWords.help(c, allFine) == QCVoiceInputWords.description(c) })
    check("setting: On this Mac chosen and not yet downloaded says the language comes from Apple first; Automatic says Dictation is used until then",
          QCVoiceInputWords.line(.onThisMac, QCVoiceInputAvailability(needsDownload: true)).text == QCVoiceInputWords.description(.onThisMac, needsDownload: true)
            && QCVoiceInputWords.line(.automatic, QCVoiceInputAvailability(needsDownload: true)).text == "Your language isn't set up on this Mac yet: macOS Dictation is used until it is.")
    let russian = QCVoiceInputAvailability(onThisMac: .language("Russian"))
    check("setting: On this Mac chosen but not possible: why, and that macOS Dictation is used instead (Russian, no name, an older macOS, this Mac, no microphone)",
          QCVoiceInputWords.line(.onThisMac, russian).text == "On this Mac isn't available for Russian. Using macOS Dictation instead."
            && QCVoiceInputWords.line(.onThisMac, QCVoiceInputAvailability(onThisMac: .language(nil))).text == "On this Mac isn't available for this language. Using macOS Dictation instead."
            && QCVoiceInputWords.line(.onThisMac, QCVoiceInputAvailability(onThisMac: .oldMacOS)).text == "On this Mac needs macOS 26 or later. Using macOS Dictation instead."
            && QCVoiceInputWords.line(.onThisMac, QCVoiceInputAvailability(onThisMac: .thisMac)).text == "Not supported on this Mac. Using macOS Dictation instead."
            && QCVoiceInputWords.line(.onThisMac, QCVoiceInputAvailability(onThisMac: .microphone))
                == QCVoiceInputLine(text: "cl_quick can't use the microphone. Using macOS Dictation instead.", fix: .microphone))
    let dictationOff = QCVoiceInputAvailability(dictation: .off)
    check("setting: macOS Dictation chosen but turned off: why, that On this Mac is used instead, and the Keyboard Settings link",
          QCVoiceInputWords.line(.dictation, dictationOff) == QCVoiceInputLine(text: "macOS Dictation is turned off. Using On this Mac instead.", fix: .keyboard)
            && QCVoiceInputWords.line(.dictation, QCVoiceInputAvailability(dictation: .blocked))
                == QCVoiceInputLine(text: "macOS Dictation is turned off by your administrator. Using On this Mac instead.", fix: nil)
            && QCVoiceInputFix.keyboard.title == "Open Keyboard Settings" && QCVoiceInputFix.microphone.title == "Open Microphone Settings")
    check("setting: a choice that can't work and isn't the chosen one is still said (Automatic chosen), with its link and what Automatic uses; On this Mac or Dictation chosen say just why",
          QCVoiceInputWords.line(.automatic, dictationOff) == QCVoiceInputLine(text: "macOS Dictation is turned off. Using On this Mac.", fix: .keyboard)
            && QCVoiceInputWords.line(.automatic, russian) == QCVoiceInputLine(text: "On this Mac isn't available for Russian. Using macOS Dictation.", fix: nil)
            && QCVoiceInputWords.line(.automatic, QCVoiceInputAvailability(onThisMac: .microphone)).fix == .microphone
            && QCVoiceInputWords.line(.automatic, QCVoiceInputAvailability(dictation: .off, needsDownload: true)).text == "macOS Dictation is turned off. Using On this Mac.")
    check("setting: On this Mac or Dictation chosen keep their own words while the other can't work (its reason is in its tooltip)",
          QCVoiceInputWords.line(.onThisMac, dictationOff) == QCVoiceInputLine(text: QCVoiceInputWords.description(.onThisMac), fix: nil)
            && QCVoiceInputWords.line(.dictation, russian) == QCVoiceInputLine(text: QCVoiceInputWords.description(.dictation), fix: nil)
            && QCVoiceInputWords.help(.dictation, dictationOff) == "macOS Dictation is turned off."
            && QCVoiceInputWords.help(.onThisMac, russian) == "On this Mac isn't available for Russian.")
    check("setting: under Automatic a Mac that doesn't support On this Mac says so with its name (the short sentence stays for the tooltip and On this Mac's own line)",
          QCVoiceInputWords.line(.automatic, QCVoiceInputAvailability(onThisMac: .thisMac)).text == "On this Mac isn't supported here. Using macOS Dictation."
            && QCVoiceInputWords.line(.onThisMac, QCVoiceInputAvailability(onThisMac: .thisMac)).text == "Not supported on this Mac. Using macOS Dictation instead."
            && QCVoiceInputWords.help(.onThisMac, QCVoiceInputAvailability(onThisMac: .thisMac)) == "Not supported on this Mac."
            && QCVoiceInputWords.line(.automatic, QCVoiceInputAvailability(onThisMac: .thisMac, dictation: .off)).text.hasPrefix("Nothing works right now."))
    check("setting: only a lasting reason makes a choice unpickable (older macOS, not supported, microphone refused; Dictation off or forbidden); a language that isn't supported leaves On this Mac pickable",
          QCVoiceInputWords.blocked(.onThisMac, QCVoiceInputAvailability(onThisMac: .oldMacOS)) && QCVoiceInputWords.blocked(.onThisMac, QCVoiceInputAvailability(onThisMac: .thisMac))
            && QCVoiceInputWords.blocked(.onThisMac, QCVoiceInputAvailability(onThisMac: .microphone))
            && QCVoiceInputWords.blocked(.dictation, dictationOff) && QCVoiceInputWords.blocked(.dictation, QCVoiceInputAvailability(dictation: .blocked))
            && !QCVoiceInputWords.blocked(.onThisMac, russian) && !QCVoiceInputWords.blocked(.onThisMac, QCVoiceInputAvailability(onThisMac: .language(nil)))
            && !QCVoiceInputWords.blocked(.onThisMac, allFine) && !QCVoiceInputWords.blocked(.dictation, allFine)
            && QCVoiceInputChoice.allCases.allSatisfy { !QCVoiceInputWords.blocked(.automatic, $0 == .automatic ? dictationOff : allFine) })
    check("setting: both can't work: one line that says nothing works and names what its link fixes (Dictation off with the Keyboard link; the microphone with the Microphone link)",
          QCVoiceInputChoice.allCases.allSatisfy { c in
              QCVoiceInputWords.line(c, QCVoiceInputAvailability(onThisMac: .oldMacOS, dictation: .off))
                == QCVoiceInputLine(text: "Nothing works right now. macOS Dictation is turned off.", fix: .keyboard)
                && QCVoiceInputWords.line(c, QCVoiceInputAvailability(onThisMac: .microphone, dictation: .blocked))
                == QCVoiceInputLine(text: "Nothing works right now. cl_quick can't use the microphone.", fix: .microphone)
                && QCVoiceInputWords.line(c, QCVoiceInputAvailability(onThisMac: .thisMac, dictation: .blocked))
                == QCVoiceInputLine(text: "Nothing works right now. macOS Dictation is turned off by your administrator.", fix: nil) })
    check("setting: what is used: the choice itself, else the other one that works, nil with neither; Automatic waits for a download with Dictation",
          QCVoiceInputWords.used(.automatic, allFine) == .onThisMac && QCVoiceInputWords.used(.automatic, russian) == .dictation
            && QCVoiceInputWords.used(.automatic, QCVoiceInputAvailability(needsDownload: true)) == .dictation
            && QCVoiceInputWords.used(.onThisMac, russian) == .dictation && QCVoiceInputWords.used(.dictation, dictationOff) == .onThisMac
            && QCVoiceInputWords.used(.dictation, allFine) == .dictation
            && QCVoiceInputWords.used(.onThisMac, QCVoiceInputAvailability(onThisMac: .thisMac, dictation: .off)) == nil)
    check("setting: the tooltip of a choice that can't work says why; Automatic never does",
          QCVoiceInputWords.help(.dictation, dictationOff) == "macOS Dictation is turned off."
            && QCVoiceInputWords.help(.onThisMac, russian) == "On this Mac isn't available for Russian."
            && QCVoiceInputWords.reason(.automatic, QCVoiceInputAvailability(onThisMac: .oldMacOS, dictation: .off)) == nil)
    check("setting: the lines and tooltips name no plumbing (no framework, API or file words)",
          ([allFine, russian, dictationOff, QCVoiceInputAvailability(onThisMac: .oldMacOS, dictation: .blocked), QCVoiceInputAvailability(onThisMac: .thisMac),
            QCVoiceInputAvailability(onThisMac: .microphone), QCVoiceInputAvailability(needsDownload: true)].flatMap { a in
              QCVoiceInputChoice.allCases.flatMap { c in [QCVoiceInputWords.line(c, a).text, QCVoiceInputWords.help(c, a)] } })
            .allSatisfy { line in !["Speech", "Transcriber", "Analyzer", "AssetInventory", "defaults", "plist", "JSON", "API", "HIToolbox"].contains { line.contains($0) } })
    // what the row finds out about this Mac (the stand-in Mac answers; nothing real is asked)
    func availability() -> QCVoiceInputAvailability {
        var out: QCVoiceInputAvailability?
        Task { @MainActor in out = await QCVoice.availability(mac.system) }
        spinUntil(5) { out != nil }
        return out ?? QCVoiceInputAvailability(onThisMac: .thisMac, dictation: .blocked)
    }
    reset()
    check("setting: On this Mac can run here (a supported language with its assets) and Dictation is on: everything works", availability() == allFine)
    mac.installedIDs = []
    check("setting: …a language still to be set up counts as working for On this Mac (that choice does it), marked as to download, and nothing is installed by looking",
          availability() == QCVoiceInputAvailability(needsDownload: true) && mac.installs.isEmpty)
    reset(); mac.keyboard = "ru"; mac.preferred = ["ru-RU"]
    check("setting: with Russian on the keyboard On this Mac can't: \"not available for Russian\"", availability() == russian)
    mac.keyboard = nil; mac.preferred = ["uk-UA"]
    check("setting: …Ukrainian too", availability().onThisMac == .language("Ukrainian"))
    reset(); mac.os = false
    check("setting: an older macOS can't: it needs macOS 26", availability().onThisMac == .oldMacOS)
    reset(); mac.mic = .denied
    check("setting: a refused microphone says so", availability().onThisMac == .microphone)
    reset(); mac.available = false
    check("setting: a Mac that can't do it says so", availability().onThisMac == .thisMac)
    reset(); mac.dictation = .off
    check("setting: Dictation turned off in macOS is read (and On this Mac still works)", availability() == dictationOff)
    mac.dictation = .blocked
    check("setting: …or not allowed by an administrator", availability() == QCVoiceInputAvailability(dictation: .blocked))
    reset(); mac.dictation = .off; mac.installedIDs = []
    check("setting: Dictation off and the language still to be downloaded: both are said (the look asks as if Dictation could run), nothing installed",
          availability() == QCVoiceInputAvailability(dictation: .off, needsDownload: true) && mac.installs.isEmpty)
    // the two preferences: `Dictation Enabled` is trusted when it is there, `AppleDictationAutoEnable` only when it is missing
    check("setting: Dictation's preferences: Dictation Enabled decides when present, AppleDictationAutoEnable only when it is missing; nothing found is on",
          QCDictation.state(enabled: false, autoEnable: true) == .off && QCDictation.state(enabled: true, autoEnable: false) == nil
            && QCDictation.state(enabled: nil, autoEnable: false) == .off && QCDictation.state(enabled: nil, autoEnable: true) == nil
            && QCDictation.state(enabled: true, autoEnable: true) == nil && QCDictation.state(enabled: nil, autoEnable: nil) == nil)
    do {
        let keepBlocked = QCDictation.isBlocked
        defer { QCDictation.isBlocked = keepBlocked }
        QCDictation.isBlocked = { false }
        let off = QCDictation.offNote
        QCDictation.isBlocked = { true }
        check("setting: the quiet line when Dictation is off says where to turn it on; when an administrator forbids it, it says so instead",
              off == QCDictation.offWords && QCDictation.offNote == "Dictation is turned off by your administrator." && !QCDictation.blockedWords.contains("System Settings"))
    }
    // the engine follows what the row says: macOS Dictation chosen but off is On this Mac, and so is Automatic (which doesn't give up
    // on a missing language: the run installs it first, Dictation being off), Dictation when nothing else can run
    reset(); mac.dictation = .off
    check("engine: Automatic with Dictation off and the language still to be downloaded is On this Mac (its run installs first), never Dictation, no install asked of the Mac here",
          voiceWords(choose(.auto)) == "transcriber(en-US)" && mac.installs.isEmpty)
    mac.installedIDs = []
    check("engine: …Automatic with Dictation off and no assets is On this Mac; so is Dictation chosen but off", voiceWords(choose(.auto)) == "transcriber(en-US)" && voiceWords(choose(.dictation)) == "transcriber(en-US)" && mac.installs.isEmpty)
    mac.installedIDs = ["en-US", "en-GB", "de-DE"]
    check("engine: macOS Dictation chosen but turned off: SpeechTranscriber when it can run (what the row says is used instead)", voiceWords(choose(.dictation)) == "transcriber(en-US)")
    mac.keyboard = "ru"; mac.preferred = ["ru-RU"]
    check("engine: …Dictation anyway when nothing else can run", voiceWords(choose(.dictation)) == "dictation(chosen)")
    reset()
    check("engine: macOS Dictation chosen and on is Dictation, nothing asked of the Mac's languages", voiceWords(choose(.dictation)) == "dictation(chosen)" && mac.supportedCalls == 0)
    reset()
    // the row drawn headless (no window): the quiet lines are under the choices, the link shows only where a fix exists, and a
    // choice that can't work is dimmed
    do {
        func row(_ choice: QCVoiceInputChoice, _ a: QCVoiceInputAvailability) -> some View {
            QCVoiceInputRow(choice: choice, availability: a,
                            look: QCVoiceInputLook(legend: .white, trackLegend: .white, legendShadow: .clear, legendShadowY: 0, note: .white, link: .white),
                            track: { Color.clear }, key: { Color.clear }, pick: { _ in }, open: { _ in })
        }
        func lit(_ v: some View) -> Int {
            let r = ImageRenderer(content: v.frame(width: 520, alignment: .leading).background(Color.black).environment(\.colorScheme, .dark))
            r.scale = 2
            guard let cg = r.cgImage else { return -1 }
            let rep = NSBitmapImageRep(cgImage: cg)
            var n = 0
            for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide { if let c = rep.colorAt(x: x, y: y), c.brightnessComponent > 0.5 { n += 1 } } }
            return n
        }
        func height(_ v: some View) -> CGFloat {
            let r = ImageRenderer(content: v.frame(width: 520, alignment: .leading)); r.scale = 1
            return CGFloat(r.cgImage?.height ?? -1)
        }
        let long = MainActor.assumeIsolated { height(row(.dictation, allFine)) }          // two lines of words
        let short = MainActor.assumeIsolated { height(row(.automatic, dictationOff)) }    // one short line and its link
        let plain = MainActor.assumeIsolated { lit(row(.automatic, allFine)) }
        let withLink = MainActor.assumeIsolated { lit(row(.automatic, dictationOff)) }
        check("setting: the row draws one note under the choices: two lines of words for a description, one for a reason; the link is drawn as text",
              short > 40 && long > short && long < short + 20 && plain > 100 && withLink > 100, "\(long) \(short) \(plain) \(withLink)")
        // at the window's least width (600 pt, less a scroll bar and the page's padding and label: the control column is about 406 pt)
        // no note is longer than two lines: the page is held to a height
        func heightAt(_ w: CGFloat, _ v: some View) -> CGFloat {
            let r = ImageRenderer(content: v.frame(width: w, alignment: .leading)); r.scale = 1
            return CGFloat(r.cgImage?.height ?? -1)
        }
        let samples = [allFine, russian, dictationOff, QCVoiceInputAvailability(dictation: .blocked), QCVoiceInputAvailability(onThisMac: .oldMacOS),
                       QCVoiceInputAvailability(onThisMac: .thisMac), QCVoiceInputAvailability(onThisMac: .microphone), QCVoiceInputAvailability(needsDownload: true),
                       QCVoiceInputAvailability(dictation: .off, needsDownload: true), QCVoiceInputAvailability(onThisMac: .oldMacOS, dictation: .off),
                       QCVoiceInputAvailability(onThisMac: .microphone, dictation: .blocked), QCVoiceInputAvailability(onThisMac: .thisMac, dictation: .blocked)]
        let one = MainActor.assumeIsolated { heightAt(406, row(.automatic, allFine)) }
        var worst: CGFloat = 0
        for c in QCVoiceInputChoice.allCases { for a in samples { worst = max(worst, MainActor.assumeIsolated { heightAt(406, row(c, a)) }) } }
        check("setting: at the window's least width no note is longer than two lines (picker, gaps and two 11 pt lines)", one > 40 && worst > 0 && worst <= 68, "\(one) \(worst)")
    }

    // ── the language ────────────────────────────────────────────────────────────────────────────────────────────────────
    check("voice: the keyboard's language comes first, and takes the region of a preferred one of the same language",
          QCVoice.wanted(keyboard: "en", preferred: ["ru-RU", "en-GB"])?.identifier(.bcp47) == "en-GB")
    check("voice: a keyboard language that no preferred language shares stands alone", QCVoice.wanted(keyboard: "de", preferred: ["en-US"])?.identifier(.bcp47) == "de")
    check("voice: no keyboard language: the first preferred language", QCVoice.wanted(keyboard: nil, preferred: ["ru-RU", "en-US"])?.identifier(.bcp47) == "ru-RU"
            && QCVoice.wanted(keyboard: "", preferred: ["uk-UA"])?.identifier(.bcp47) == "uk-UA")
    check("voice: no language at all, no locale", QCVoice.wanted(keyboard: nil, preferred: []) == nil)
    check("voice: a language code from en-US, en_US and en", QCVoice.languageCode("en-US") == "en" && QCVoice.languageCode("en_US") == "en" && QCVoice.languageCode("zh-Hans-CN") == "zh")

    // ── the engine, every case ──────────────────────────────────────────────────────────────────────────────────────────
    reset(); mac.os = false
    check("engine: an older macOS is Dictation, and nothing is asked", voiceWords(choose(.auto)) == "dictation(oldMacOS)" && mac.supportedCalls == 0 && mac.installs.isEmpty)
    reset()
    check("engine: a supported language with its assets installed is SpeechTranscriber (the keyboard's, with the preferred region)",
          voiceWords(choose(.auto)) == "transcriber(en-US)" && mac.asked.map { $0.identifier(.bcp47) } == ["en-US"] && mac.installs.isEmpty)
    mac.keyboard = "en"; mac.preferred = ["ru-RU", "en-GB"]
    check("engine: the keyboard's language beats the first preferred one", voiceWords(choose(.auto)) == "transcriber(en-GB)", voiceWords(choose(.auto)))
    mac.keyboard = nil; mac.preferred = ["de-DE", "en-US"]
    check("engine: with no keyboard language the first preferred one", voiceWords(choose(.auto)) == "transcriber(de-DE)")
    reset(); mac.installedIDs = []
    check("engine: supported but not installed is Dictation this time, and the assets are asked for once, in the background",
          voiceWords(choose(.auto)) == "dictation(assets missing en-US)" && mac.installs.map { $0.identifier(.bcp47) } == ["en-US"], "\(mac.installs)")
    mac.installs = []
    check("engine: looking at what the next start would use asks for no install", voiceWords(choose(.auto, install: false)) == "dictation(assets missing en-US)" && mac.installs.isEmpty)
    reset(); mac.keyboard = "ru"; mac.preferred = ["ru-RU"]
    check("engine: Russian is not supported: Dictation as today", voiceWords(choose(.auto)) == "dictation(unsupported ru)" && mac.installs.isEmpty, voiceWords(choose(.auto)))
    mac.keyboard = nil; mac.preferred = ["uk-UA"]
    check("engine: nor is Ukrainian", voiceWords(choose(.auto)) == "dictation(unsupported uk)")
    reset(); mac.mic = .denied
    check("engine: a refused microphone is Dictation", voiceWords(choose(.auto)) == "dictation(microphone denied)")
    mac.mic = .undetermined
    check("engine: a microphone not asked yet is SpeechTranscriber (the run asks)", voiceWords(choose(.auto)) == "transcriber(en-US)")
    reset(); mac.available = false
    check("engine: SpeechTranscriber unavailable on this Mac is Dictation", voiceWords(choose(.auto)) == "dictation(unavailable)")
    reset(); mac.keyboard = nil; mac.preferred = []
    check("engine: no language at all is Dictation", voiceWords(choose(.auto)) == "dictation(unsupported )")
    // the Voice input setting's other two choices
    reset()
    check("engine: macOS Dictation (the setting) is Dictation, with the Mac never asked", voiceWords(choose(.dictation)) == "dictation(chosen)" && mac.supportedCalls == 0)
    check("engine: On this Mac (the setting) with everything in place is SpeechTranscriber", voiceWords(choose(.transcriber)) == "transcriber(en-US)")
    mac.installedIDs = []
    check("engine: On this Mac with no language set up still starts SpeechTranscriber (the run installs them first), asking for nothing itself",
          voiceWords(choose(.transcriber)) == "transcriber(en-US)" && mac.installs.isEmpty)
    mac.keyboard = "ru"; mac.preferred = ["ru-RU"]
    check("engine: On this Mac can't make Russian work: Dictation", voiceWords(choose(.transcriber)) == "dictation(unsupported ru)")
    reset(); mac.os = false
    check("engine: nor an older macOS", voiceWords(choose(.transcriber)) == "dictation(oldMacOS)")
    reset(); mac.mic = .denied
    check("engine: nor a refused microphone", voiceWords(choose(.transcriber)) == "dictation(microphone denied)")

    // ── words in the field: a standalone text view first (text after the caret, an attachment nearby) ─────────────────────
    do {
        let tv = QCTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 60))
        func set(_ s: String, caret: Int) { tv.string = s; tv.setSelectedRange(NSRange(location: caret, length: 0)) }
        func marked() -> String { tv.hasMarkedText() ? (tv.string as NSString).substring(with: tv.markedRange()) : "" }
        QCVoiceInsert.volatile("hello", in: tv)
        check("insert: a volatile result in an empty field is provisional text", tv.string == "hello" && tv.hasMarkedText() && marked() == "hello", tv.string)
        QCVoiceInsert.volatile("hello wor", in: tv)
        check("insert: the next volatile result replaces it in place", tv.string == "hello wor" && marked() == "hello wor")
        QCVoiceInsert.commit("hello world.", in: tv)
        check("insert: the final result commits (nothing marked), the caret after it", tv.string == "hello world." && !tv.hasMarkedText() && tv.selectedRange() == NSRange(location: 12, length: 0), "\(tv.string) \(tv.selectedRange())")
        QCVoiceInsert.volatile("and more", in: tv)
        check("insert: the next phrase starts after a space of its own", tv.string == "hello world. and more" && tv.hasMarkedText(), tv.string)
        QCVoiceInsert.commit("and more", in: tv)
        check("insert: …and commits so", tv.string == "hello world. and more" && !tv.hasMarkedText())
        // text after the caret
        set("before after", caret: 7)
        QCVoiceInsert.volatile("middle", in: tv)
        check("insert: with text after the caret the provisional words go in between (a space keeps them apart)", tv.string == "before middle after" && tv.hasMarkedText(), tv.string)
        QCVoiceInsert.volatile("middle part", in: tv)
        check("insert: replaced in place, the text after the caret untouched", tv.string == "before middle part after", tv.string)
        QCVoiceInsert.commit("middle part.", in: tv)
        check("insert: committed in place, the caret between the words and what was after", tv.string == "before middle part. after" && !tv.hasMarkedText()
                && tv.selectedRange() == NSRange(location: 20, length: 0), "\(tv.string) \(tv.selectedRange())")
        // the caret at the very start and end, a line break before it
        set("tail", caret: 0)
        QCVoiceInsert.commit("head", in: tv)
        check("insert: at the start of the field a word before the text gets its space", tv.string == "head tail", tv.string)
        set("one\n", caret: 4)
        QCVoiceInsert.commit("two", in: tv)
        check("insert: after a line break no space is added", tv.string == "one\ntwo")
        // an empty result clears the provisional text and nothing else
        set("keep ", caret: 5)
        QCVoiceInsert.volatile("gone", in: tv)
        QCVoiceInsert.volatile("   ", in: tv)
        check("insert: a result with no words clears the provisional text", tv.string == "keep " && !tv.hasMarkedText(), tv.string.debugDescription)
        // a selection is replaced by the first words
        set("replace this please", caret: 0)
        tv.setSelectedRange(NSRange(location: 8, length: 4))
        QCVoiceInsert.commit("that", in: tv)
        check("insert: the words replace a selection", tv.string == "replace that please", tv.string)
        // stopping: the provisional words stay as words, nothing marked
        set("", caret: 0)
        QCVoiceInsert.volatile("partial words", in: tv)
        QCVoiceInsert.finish(in: tv)
        check("insert: finish commits the provisional text and leaves nothing marked", tv.string == "partial words" && !tv.hasMarkedText())
        QCVoiceInsert.finish(in: tv)
        check("insert: finish with nothing provisional changes nothing", tv.string == "partial words")
        // an attachment character (a chip) next to the caret, before and after
        let chip = NSAttributedString(attachment: NSTextAttachment())
        let st = NSMutableAttributedString(string: "see ")
        st.append(chip); st.append(NSAttributedString(string: " now"))
        tv.textStorage?.setAttributedString(st)
        tv.setSelectedRange(NSRange(location: 5, length: 0))          // right after the chip (and before " now")
        QCVoiceInsert.volatile("this", in: tv)
        check("insert: right after a chip the words are kept apart from it, and the text after stays", tv.string == "see \u{FFFC} this now" && tv.hasMarkedText(), tv.string.debugDescription)
        QCVoiceInsert.commit("this one", in: tv)
        check("insert: committed beside the chip", tv.string == "see \u{FFFC} this one now" && !tv.hasMarkedText(), tv.string.debugDescription)
        var attachments = 0
        tv.textStorage?.enumerateAttribute(.attachment, in: NSRange(location: 0, length: tv.textStorage?.length ?? 0)) { v, _, _ in if v != nil { attachments += 1 } }
        check("insert: the attachment is still there, once", attachments == 1, "\(attachments)")
        // no words touch a chip before the caret: a chip after the caret too
        tv.textStorage?.setAttributedString(NSAttributedString(attachment: NSTextAttachment()))
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        QCVoiceInsert.commit("hello", in: tv)
        check("insert: words put before a chip keep a space from it", tv.string == "hello \u{FFFC}", tv.string.debugDescription)
    }
    check("space: words touch no text: one space between words, none before closing punctuation, none after an opening bracket",
          QCVoiceText.spaced("hi", before: 0x61, after: 0x62) == " hi " && QCVoiceText.spaced("hi", before: 0x20, after: nil) == "hi"
            && QCVoiceText.spaced(".", before: 0x61, after: nil) == "." && QCVoiceText.spaced("hi", before: 0x28, after: nil) == "hi"
            && QCVoiceText.spaced("  hi\n", before: nil, after: nil) == "hi" && QCVoiceText.spaced(" ", before: 0x61, after: 0x62) == "")
    check("space: a picture chip's characters (U+FFFC in the field, U+FDD0…U+FDEF in the model) count as text, not as a space",
          QCVoiceText.gap(left: 0xFFFC, right: 0x61) && QCVoiceText.gap(left: 0x61, right: 0xFDD0) && QCVoiceText.gap(left: 0xFDEF, right: 0x61))
    check("space: Chinese, Japanese and Thai are written without spaces", !QCVoiceText.gap(left: 0x4F60, right: 0x597D) && !QCVoiceText.gap(left: 0x3053, right: 0x61)
            && !QCVoiceText.gap(left: 0x0E01, right: 0x0E02))

    // ── the real panel, the button, the field and the model ─────────────────────────────────────────────────────────────
    if !p.isVisible { chat.open(); spin() }
    chat.hide(); m.newChat(); chat.open(); spin(0.4)
    p.makeKey(); p.focusField(); spin(0.1)
    guard var tv = p.firstResponder as? QCTextView else { check("voice: the field has the keyboard", false); return }
    /// The field the panel has now (a chat that went back to the bar has a new one).
    func refocus() { p.makeKey(); p.focusField(); spin(0.05); if let f = p.firstResponder as? QCTextView { tv = f } }
    func marked() -> Bool { tv.hasMarkedText() }
    func waitDictationSent(_ n: Int = 1) { spinUntil(5) { sent.count >= n }; spin(0.05) }

    // a supported, installed language: SpeechTranscriber starts, Dictation doesn't
    reset(); mode = .auto
    sent = []; runs = []
    m.dictate(true)
    check("start: the button shows starting at once, while the engine is chosen", m.dictation == .starting && m.dictation.micState == .starting && runs.isEmpty)
    spinUntil(5) { !runs.isEmpty }
    guard let run = runs.first else { check("start: SpeechTranscriber's run was made", false, voiceWords(m.voiceEngine)); return }
    check("start: SpeechTranscriber's run starts for the locale, with no assets to install first", run.started == 1 && run.locale.identifier(.bcp47) == "en-US" && !run.installFirst)
    check("start: the model has the engine and the button shows starting until it listens", voiceWords(m.voiceEngine) == "transcriber(en-US)" && m.dictation == .starting && !m.isDictationActive)
    check("start: Dictation never started", sent.isEmpty)
    run.running()
    check("start: listening turns the button on (Return counts it as dictating)", m.dictation == .on && m.isDictationActive && m.voiceEngine == .transcriber(Locale(identifier: "en-US")))
    // volatile then final, in the real field
    run.heard("hello")
    check("field: a volatile result is provisional text in the field, and the model has it", marked() && m.field == "hello", m.field.debugDescription)
    run.heard("hello wor")
    check("field: the next one replaces it in place", marked() && m.field == "hello wor", m.field.debugDescription)
    run.said("hello world")
    check("field: the final result commits it", !marked() && m.field == "hello world", m.field.debugDescription)
    run.heard("and then")
    check("field: the next phrase is provisional after a space", marked() && m.field == "hello world and then", m.field.debugDescription)
    // Return while listening: stops, shows the text, nothing sent (the setting's default)
    m.submit(marked: marked())
    check("field: Return while listening ends it and keeps the words in the field, no send", m.dictation == .off && run.stopped == 1 && !marked()
            && m.field == "hello world and then" && m.turns.isEmpty && m.queued.isEmpty && m.returnHeld, "\(m.field.debugDescription) \(m.turns.count) \(m.queued.count)")
    m.returnHeld = false

    // text after the caret, in the real field
    refocus()
    m.field = "start end"; spin(0.2)
    tv.setSelectedRange(NSRange(location: 6, length: 0))
    m.dictate(true); spinUntil(5) { runs.count == 2 }
    guard runs.count == 2 else { check("start: a second run", false); return }
    runs[1].running()
    runs[1].heard("middle")
    check("field: with text after the caret the provisional words go in between", marked() && m.field == "start middle end", m.field.debugDescription)
    runs[1].said("middle words.")
    check("field: committed in place, the text after the caret stays after it", !marked() && m.field == "start middle words. end" && tv.selectedRange().location == 20, "\(m.field.debugDescription) \(tv.selectedRange())")
    m.dictate(false)
    check("stop: the button ends it (the words stay)", m.dictation == .off && runs[1].stopped == 1 && m.field == "start middle words. end")
    // picture chips near the caret (pictures made here, a pasteboard of this check's own)
    do {
        m.newChat(); spin(0.2)
        refocus()
        let field = tv
        field.pasteboard = board
        defer { field.pasteboard = .general }
        func chips() -> Int {
            var n = 0
            tv.textStorage?.enumerateAttribute(.attachment, in: NSRange(location: 0, length: tv.textStorage?.length ?? 0)) { v, _, _ in if v != nil { n += 1 } }
            return n
        }
        tv.insertText("Look at", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1)
        board.clearContents(); board.setData(anchorPNG(120, 80, (0.2, 0.4, 0.7)), forType: .png)
        tv.paste(nil)
        spinUntil(8) { m.images.count == 1 && m.preparing == 0 }; spin(0.15)
        guard let tag = m.images.first?.anchorTag else { check("chips: a picture's chip", false); return }
        let c = QCAnchorText.char(tag)
        check("chips: the field holds the words and one chip", m.field == "Look at \(c)" && chips() == 1, m.field.debugDescription)
        m.dictate(true); spinUntil(5) { runs.count == 3 }
        guard runs.count == 3 else { check("start: a third run", false); return }
        runs[2].running()
        runs[2].heard("this one")
        check("chips: provisional words right after a chip are kept apart from it, the chip stays", marked() && m.field == "Look at \(c) this one" && chips() == 1, m.field.debugDescription)
        runs[2].said("this one is red")
        check("chips: committed after the chip, still one chip, one picture", !marked() && m.field == "Look at \(c) this one is red" && chips() == 1 && m.images.count == 1, m.field.debugDescription)
        // a chip after the caret
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        runs[2].heard("Hey")
        check("chips: words put before the text with a chip keep their place, the chip untouched", marked() && m.field == "Hey Look at \(c) this one is red" && chips() == 1, m.field.debugDescription)
        m.dictate(false)
        check("chips: stopping commits the provisional words, never a chip made of them", !marked() && m.field.hasPrefix("Hey ") && chips() == 1 && QCAnchorText.tags(in: m.field) == [tag],
              m.field.debugDescription)
        m.newChat(); spin(0.2)
    }

    // stopping: the button's second click, ⌘D, Esc, hide, send, the keyboard leaving
    func listening(_ say: String) -> FakeVoiceRun? {
        m.field = ""; spin(0.1)
        refocus()
        let n = runs.count
        m.dictate(true); spinUntil(5) { runs.count == n + 1 }
        guard runs.count == n + 1 else { return nil }
        runs[n].running()
        if !say.isEmpty { runs[n].heard(say) }
        return runs[n]
    }
    if let r = listening("partial one") {
        m.toggleDictation()
        check("stop: ⌘D ends it and commits what was provisional", m.dictation == .off && r.stopped == 1 && !marked() && m.field == "partial one", m.field.debugDescription)
        let n = runs.count
        m.toggleDictation(); spinUntil(5) { runs.count > n }
        check("stop: ⌘D again starts it again (a click does the same)", m.dictation == .starting && runs.count == n + 1)
        m.dictate(false)
    } else { check("stop: a run for ⌘D", false) }
    if let r = listening("partial two") {
        chat.escape()
        check("stop: Esc ends it first (the words stay), the panel stays", m.dictation == .off && r.stopped == 1 && !marked() && m.field == "partial two" && chat.isOpen, m.field.debugDescription)
        chat.escape(); spin(0.2)
        check("stop: the next Esc is Esc as ever (the panel hides)", !chat.isOpen)
        chat.open(); spin(0.3); p.makeKey(); p.focusField()
    } else { check("stop: a run for Esc", false) }
    if let r = listening("partial three") {
        chat.hide()
        check("stop: hiding the panel ends it and leaves no provisional text", m.dictation == .off && r.stopped == 1 && !marked() && m.field == "partial three", "\(m.field.debugDescription) \(marked())")
        chat.open(); spin(0.3); p.makeKey(); p.focusField()
    } else { check("stop: a run for hide", false) }
    if let r = listening("partial four") {
        // the last words: the analyzer delivers one more final result just after the stop (inside the 0.5 s window); Send
        // waits for it, so the message holds it. (A stand-in `claude` that never answers keeps the turn on screen.)
        let askKept = m.resolveClaude
        m.resolveClaude = { _ in }
        defer { m.resolveClaude = askKept }
        r.late = "partial four and the last words"
        var readAfterStop: String?
        let stop = m.dictate
        m.dictate = { on in stop(on); if !on, readAfterStop == nil { readAfterStop = m.field } }
        m.send()
        m.dictate = stop
        let sentText = (m.turns.map(\.question) + m.queued.map(\.question)).first
        check("stop: Send ends it first and waits for the last words, so the message is read with them, and nothing is left marked",
              m.dictation == .off && r.stopped == 1 && r.graceful == 1 && !marked() && readAfterStop == "partial four and the last words",
              "\(String(describing: readAfterStop)) \(r.graceful)")
        check("stop: …and the message that is sent has those words", sentText == "partial four and the last words", "\(String(describing: sentText)) \(m.turns.count) \(m.queued.count)")
        m.newChat(); spin(0.2)
    } else { check("stop: a run for send", false) }
    if let r = listening("partial five") {
        r.late = "never waited for"
        m.newChat()
        check("stop: a new chat ends it at once (no waiting for last words)", m.dictation == .off && r.stopped == 1 && r.graceful == 0 && !marked() && m.field.isEmpty,
              "\(r.graceful) \(m.field.debugDescription)")
    } else { check("stop: a run for a new chat", false) }
    if let r = listening("button words") {
        r.late = "button words and the end"
        m.dictate(false)
        check("stop: the button waits for the last words too, and commits them", r.graceful == 1 && r.stopped == 1 && !marked() && m.field == "button words and the end" && m.dictation == .off,
              m.field.debugDescription)
    } else { check("stop: a run for the button's last words", false) }
    if let r = listening("old chat words") {
        // a new chat while a stop waits for the last words: the run's late result must not land in the new chat's field
        r.late = "and the late old words"
        r.midFlush = { m.newChat() }
        m.dictate(false)
        spin(0.3)
        check("stop: a new chat while a stop waits for the last words: the late words never reach the new chat's field",
              m.field.isEmpty && !marked() && m.dictation == .off && r.stopped == 1 && r.graceful == 1, "\(m.field.debugDescription) \(marked()) \(r.stopped)")
    } else { check("stop: a run for a new chat during the wait", false) }
    if let r = listening("slow words") {
        // a last result that comes after the window is dropped (the provisional words stay as they were)
        let was = QuickChat.voiceFlush
        QuickChat.voiceFlush = 0.1
        defer { QuickChat.voiceFlush = was }
        r.late = "too late"; r.lateDelay = 0.6
        m.dictate(false)
        spin(0.8)
        check("stop: a last result later than the window is dropped, the words shown stay", m.field == "slow words" && !marked() && r.stopped == 1, m.field.debugDescription)
    } else { check("stop: a run for the window", false) }
    if let r = listening("hidden words") {
        r.late = "never waited for"
        chat.hide()
        check("stop: hiding ends it at once too", r.graceful == 0 && r.stopped == 1 && !marked() && m.field == "hidden words", m.field.debugDescription)
        chat.open(); spin(0.3); p.makeKey(); p.focusField()
    } else { check("stop: a run for hide at once", false) }
    if let r = listening("partial six") {
        p.onKeyLost()
        check("stop: the panel losing the keyboard ends a listening run (its words stay)", m.dictation == .off && r.stopped == 1 && !marked() && m.field == "partial six")
        p.makeKey(); p.focusField()
    } else { check("stop: a run for the keyboard leaving", false) }
    // a stopped run says nothing more: a late result never reaches the field
    if let r = listening("") {
        m.dictate(false)
        r.heard("late"); r.said("later")
        check("stop: a result after the stop (a late one) never reaches the field", m.field.isEmpty && !marked() && m.dictation == .off, m.field.debugDescription)
    } else { check("stop: a run for a late result", false) }
    // stopping while the engine is still being chosen: no run is made
    do {
        let n = runs.count
        m.field = ""
        m.dictate(true)
        m.dictate(false)
        spin(0.3)
        check("stop: a stop while the engine is being chosen cancels the start (no run, no Dictation)", m.dictation == .off && runs.count == n && sent.isEmpty, "\(runs.count) \(n) \(sent.count)")
    }
    // the keyboard leaving during a start leaves it alone (macOS's microphone question takes the keyboard for a moment)
    do {
        let n = runs.count
        m.dictate(true); spinUntil(5) { runs.count == n + 1 }
        p.onKeyLost()
        check("stop: the keyboard leaving during a start doesn't cancel it", m.dictation == .starting && runs.last?.stopped == 0)
        runs.last?.running()
        check("stop: and when the panel has the keyboard again it listens", m.dictation == .on)
        m.dictate(false)
        // …but a run that is ready while the panel still hasn't the keyboard (the question was answered elsewhere) doesn't listen
        let k = runs.count
        m.dictate(true); spinUntil(5) { runs.count == k + 1 }
        if runs.count == k + 1 {
            p.quietKey = false
            runs[k].running()
            check("stop: ready with the keyboard elsewhere, it stops instead of listening to another window", m.dictation == .off && runs[k].stopped == 1 && !m.isDictationActive)
        } else {
            check("stop: ready with the keyboard elsewhere, it stops instead of listening to another window", false,
                  "run did not start (\(runs.count) vs \(k + 1), \(voiceWords(m.voiceEngine)))")
            m.dictate(false)
        }
        p.makeKey(); p.focusField(); spin(0.1)
        // …except the very first press: macOS's microphone question took the keyboard and the person answered it
        mac.mic = .undetermined
        let j = runs.count
        m.dictate(true); spinUntil(5) { runs.count == j + 1 }
        if runs.count == j + 1 {
            p.quietKey = false
            runs[j].running()
            check("first press: the microphone question was asked, so the panel takes the keyboard back and listens", m.dictation == .on && p.isKeyWindow && runs[j].stopped == 0,
                  "\(m.dictation) \(p.isKeyWindow)")
        } else {
            check("first press: the microphone question was asked, so the panel takes the keyboard back and listens", false,
                  "run did not start (\(runs.count) vs \(j + 1), \(voiceWords(m.voiceEngine)))")
        }
        m.dictate(false)
        mac.mic = .granted
        // …and a failure of that first press still falls back to Dictation with the keyboard elsewhere
        sent = []
        mac.mic = .undetermined
        let i = runs.count
        m.dictate(true); spinUntil(5) { runs.count == i + 1 }
        if runs.count == i + 1 {
            p.quietKey = false
            runs[i].fail(.microphoneDenied)
            waitDictationSent()
            check("first press: refused at macOS's question, Dictation starts even with the keyboard elsewhere", sent.first?.0 == QCDictation.start && voiceWords(m.voiceEngine) == "dictation(microphone denied)",
                  "\(sent.count) \(voiceWords(m.voiceEngine))")
        } else {
            check("first press: refused at macOS's question, Dictation starts even with the keyboard elsewhere", false,
                  "run did not start (\(runs.count) vs \(i + 1), \(voiceWords(m.voiceEngine)))")
        }
        m.dictate(false)
        mac.mic = .granted
        p.makeKey(); p.focusField(); spin(0.1)
        // a press after the question was answered is an ordinary one again (no exception)
        let h = runs.count
        m.dictate(true); spinUntil(5) { runs.count == h + 1 }
        if runs.count == h + 1 {
            p.quietKey = false
            runs[h].running()
            check("first press: the exception is that press's only, the next one ends on a lost keyboard", m.dictation == .off && runs[h].stopped == 1)
        } else {
            check("first press: the exception is that press's only, the next one ends on a lost keyboard", false,
                  "run did not start (\(runs.count) vs \(h + 1), \(voiceWords(m.voiceEngine)))")
            m.dictate(false)
        }
        p.makeKey(); p.focusField(); spin(0.1)
    }

    // ── errors fall back to Dictation ───────────────────────────────────────────────────────────────────────────────────
    sent = []
    if let r = listening("before the error") {
        r.fail(.other("boom"))
        check("fallback: an error ends the run (its words stay) and gives the voice to Dictation", r.stopped == 1 && !marked() && m.field == "before the error"
                && voiceWords(m.voiceEngine) == "dictation(failed: boom)" && m.dictation == .starting && sent.isEmpty, "\(m.field.debugDescription) \(voiceWords(m.voiceEngine))")
        waitDictationSent()
        check("fallback: and Dictation starts for the field, as the button's own start does", sent.count == 1 && sent[0].0 == QCDictation.start && sent[0].1 === tv && m.dictation == .starting, "\(sent.map { "\($0.0)" })")
        m.dictate(false)
    } else { check("fallback: a run for the error", false) }
    sent = []
    do {
        m.field = ""
        let n = runs.count
        m.dictate(true); spinUntil(5) { runs.count == n + 1 }
        if runs.count == n + 1 {
            runs[n].fail(.microphoneDenied)
            waitDictationSent()
            check("fallback: a refused microphone (asked by the run) is Dictation, with that reason", voiceWords(m.voiceEngine) == "dictation(microphone denied)" && sent.count == 1 && sent[0].0 == QCDictation.start)
        } else {
            check("fallback: a refused microphone (asked by the run) is Dictation, with that reason", false,
                  "run did not start (\(runs.count) vs \(n + 1), \(voiceWords(m.voiceEngine)))")
        }
        m.dictate(false)
    }
    sent = []
    do {
        let was = QuickChat.voiceStartTimeout
        QuickChat.voiceStartTimeout = 1.0
        defer { QuickChat.voiceStartTimeout = was }
        let n = runs.count
        m.dictate(true); spinUntil(5) { runs.count == n + 1 }
        if runs.count == n + 1 {
            spinUntil(5) { !sent.isEmpty }
            check("fallback: a run that never listens gives way to Dictation", runs[n].stopped == 1 && sent.first?.0 == QCDictation.start && voiceWords(m.voiceEngine).hasPrefix("dictation(failed"),
                  voiceWords(m.voiceEngine))
        } else {
            check("fallback: a run that never listens gives way to Dictation", false,
                  "run did not start (\(runs.count) vs \(n + 1), \(voiceWords(m.voiceEngine)), sent \(sent.count))")
        }
        m.dictate(false)
    }
    // the whole start is timed, the engine choice included (a Mac that is slow to answer)
    sent = []
    do {
        let was = QuickChat.voiceStartTimeout
        QuickChat.voiceStartTimeout = 0.15
        defer { QuickChat.voiceStartTimeout = was; mac.slow = 0 }
        let n = runs.count
        mac.slow = 0.7
        m.dictate(true)
        spinUntil(5) { !sent.isEmpty }
        check("fallback: an engine choice that takes too long gives way to Dictation", sent.first?.0 == QCDictation.start && voiceWords(m.voiceEngine) == "dictation(failed: didn't start in time)",
              "\(sent.count) \(voiceWords(m.voiceEngine))")
        spin(1.0)
        check("fallback: …and the choice that comes in late starts nothing", runs.count == n && voiceWords(m.voiceEngine) == "dictation(failed: didn't start in time)", "\(runs.count) \(n)")
        m.dictate(false)
    }
    // …but while macOS's microphone question is up the time is the user's
    sent = []
    do {
        let was = QuickChat.voiceStartTimeout
        QuickChat.voiceStartTimeout = 0.2
        defer { QuickChat.voiceStartTimeout = was; mac.mic = .granted }
        mac.mic = .undetermined
        let n = runs.count
        m.dictate(true); spinUntil(5) { runs.count == n + 1 }
        if runs.count == n + 1 {
            spin(0.8)
            check("fallback: while the microphone question is undecided there is no fallback (a few rounds of the watch pass)", m.dictation == .starting && runs[n].stopped == 0 && sent.isEmpty,
                  "\(m.dictation) \(runs[n].stopped) \(sent.count)")
            mac.mic = .denied
            spinUntil(5) { !sent.isEmpty }
            check("fallback: …and once it is decided with no listening run it gives way to Dictation", runs[n].stopped == 1 && sent.first?.0 == QCDictation.start, "\(runs[n].stopped) \(sent.count)")
        } else {
            check("fallback: while the microphone question is undecided there is no fallback (a few rounds of the watch pass)", false,
                  "run did not start (\(runs.count) vs \(n + 1), \(voiceWords(m.voiceEngine)))")
        }
        m.dictate(false)
    }
    // no audio input: a tap on 0 Hz / 0 channels would raise an exception nothing catches, so it is refused before any tap
    do {
        check("input: no audio input (0 Hz or no channels) is not usable, a normal one is",
              !QCVoice.usableInput(sampleRate: 0, channelCount: 0) && !QCVoice.usableInput(sampleRate: 48000, channelCount: 0) && !QCVoice.usableInput(sampleRate: 0, channelCount: 1)
                && QCVoice.usableInput(sampleRate: 48000, channelCount: 1) && QCVoice.usableInput(sampleRate: 16000, channelCount: 2))
        var thrown: QCVoiceFailure?
        do { try QCVoice.requireInput(sampleRate: 0, channelCount: 0) } catch { thrown = error as? QCVoiceFailure }
        var fine = true
        do { try QCVoice.requireInput(sampleRate: 44100, channelCount: 1) } catch { fine = false }
        check("input: the guard throws noAudioFormat for it (the run reports that, and Dictation takes over), and nothing for a usable one", thrown == .noAudioFormat && fine, "\(String(describing: thrown))")
        sent = []
        if let r = listening("") {
            r.fail(.noAudioFormat)
            waitDictationSent()
            check("input: with no audio input the voice falls back to Dictation", r.stopped == 1 && sent.first?.0 == QCDictation.start && voiceWords(m.voiceEngine) == "dictation(failed: no audio format)",
                  "\(sent.count) \(voiceWords(m.voiceEngine))")
            m.dictate(false)
        } else { check("input: a run for no audio input", false) }
    }
    // an error while the panel has lost the keyboard: stop, but Dictation (which follows the keyboard) doesn't start
    sent = []
    if let r = listening("kept words") {
        p.quietKey = false
        r.fail(.other("boom"))
        spin(0.3)
        check("fallback: with the keyboard elsewhere the run just stops (its words stay), Dictation isn't started",
              r.stopped == 1 && sent.isEmpty && m.dictation == .off && m.field == "kept words" && voiceWords(m.voiceEngine) == "dictation(failed: boom)", "\(sent.count) \(m.dictation)")
        p.makeKey(); p.focusField(); spin(0.1)
    } else { check("fallback: a run for the keyboard elsewhere", false) }
    // an input method's composition is committed when the voice starts, so the words don't land inside it
    do {
        m.field = ""; spin(0.1); refocus()
        tv.setMarkedText("ime", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        let n = runs.count
        m.dictate(true); spinUntil(5) { runs.count == n + 1 }
        check("start: an input method's composition in the field is committed first", !marked() && m.field == "ime", m.field.debugDescription)
        if runs.count == n + 1 {
            runs[n].running(); runs[n].heard("words")
            check("start: …and the words follow it", marked() && m.field == "ime words", m.field.debugDescription)
        } else {
            check("start: …and the words follow it", false, "run did not start (\(runs.count) vs \(n + 1), \(voiceWords(m.voiceEngine)))")
        }
        m.dictate(false)
    }
    // On this Mac: no timeout (the language may be installing), and the run is told to install it first
    do {
        mode = .transcriber; mac.installedIDs = []
        let n = runs.count
        m.dictate(true); spinUntil(5) { runs.count == n + 1 }
        if runs.count == n + 1 {
            check("setting: On this Mac with no language set up runs SpeechTranscriber, told to install it first", runs[n].installFirst && voiceWords(m.voiceEngine) == "transcriber(en-US)")
        } else {
            check("setting: On this Mac with no language set up runs SpeechTranscriber, told to install it first", false,
                  "run did not start (\(runs.count) vs \(n + 1), \(voiceWords(m.voiceEngine)))")
        }
        m.dictate(false)
        mode = .auto; mac.installedIDs = ["en-US", "en-GB", "de-DE"]
    }

    // ── the other engines through the button ────────────────────────────────────────────────────────────────────────────
    sent = []; let nruns = runs.count
    mac.installedIDs = []; mac.installs = []
    m.dictate(true); waitDictationSent()
    check("engine: supported but not installed starts Dictation (the mic section's way), no SpeechTranscriber run, and asks for the assets",
          sent.count == 1 && sent[0].0 == QCDictation.start && runs.count == nruns && mac.installs.count == 1 && voiceWords(m.voiceEngine) == "dictation(assets missing en-US)",
          "\(sent.count) \(runs.count) \(mac.installs.count) \(voiceWords(m.voiceEngine))")
    m.dictate(false)
    sent = []; mac.installedIDs = ["en-US", "en-GB", "de-DE"]; mac.keyboard = "ru"; mac.preferred = ["ru-RU"]
    m.dictate(true); waitDictationSent()
    check("engine: Russian starts Dictation as today", sent.count == 1 && sent[0].0 == QCDictation.start && runs.count == nruns && voiceWords(m.voiceEngine) == "dictation(unsupported ru)")
    m.dictate(false)
    reset(); sent = []; mac.os = false
    m.dictate(true)
    check("engine: an older macOS starts Dictation on the next turn, as before (nothing at once, no engine to wait for)", sent.isEmpty && voiceWords(m.voiceEngine) == "dictation(oldMacOS)" && mac.supportedCalls == 0)
    waitDictationSent()
    check("engine: …and it is the mic section's Dictation start for the field", sent.count == 1 && sent[0].0 == QCDictation.start && sent[0].1 === tv && runs.count == nruns)
    m.dictate(false)
    reset(); sent = []; mode = .dictation
    m.dictate(true); waitDictationSent()
    check("setting: macOS Dictation starts Dictation and never asks the Mac", sent.count == 1 && sent[0].0 == QCDictation.start && mac.supportedCalls == 0 && voiceWords(m.voiceEngine) == "dictation(chosen)")
    m.dictate(false)
    // macOS Dictation can't run on this Mac (off): the same presses, through the button's real start, reach On this Mac (what the
    // Settings row says), also while the language still has to be downloaded (its run installs it first), and never Dictation
    do {
        func press(_ why: String, mode wanted: QCVoiceMode, installed: Bool, expectRun: Bool = true, russian: Bool = false) {
            reset(); sent = []; mode = wanted; mac.dictation = .off
            if !installed { mac.installedIDs = [] }
            if russian { mac.keyboard = "ru"; mac.preferred = ["ru-RU"] }
            let n = runs.count
            // Dictation really is off on this stand-in Mac: what the button finds out when it tries it is the one line, nothing sent
            QCDictation.isOff = { mac.dictation != nil }
            defer { QCDictation.isOff = { false } }
            chat.dictationOffSaid = false; m.dictationNote = nil
            m.dictate(true)
            if expectRun { spinUntil(5) { runs.count == n + 1 } } else { spinUntil(5) { !chat.voiceBusy && m.dictation == .off } }
            let r = runs.count == n + 1 ? runs[n] : nil
            check("engine (the button): \(why)",
                  expectRun ? (r != nil && sent.isEmpty && r?.installFirst == true && mac.installs.isEmpty && voiceWords(m.voiceEngine) == "transcriber(en-US)" && m.dictationNote == nil)
                            : (sent.isEmpty && runs.count == n && voiceWords(m.voiceEngine) == "dictation(chosen)" && m.dictationNote == QCDictation.offWords && chat.dictationOffSaid),
                  "\(runs.count - n) \(sent.count) \(voiceWords(m.voiceEngine)) \(String(describing: r?.installFirst)) \(String(describing: m.dictationNote))")
            if !expectRun {
                // the line is said once; a send takes it away and the next press says it again (it stayed silent before)
                m.dictationNote = nil
                m.dictate(true); spinFor("the second press to settle", 5) { !chat.voiceBusy && m.dictation == .off }
                let silent = m.dictationNote == nil
                m.clearDictationNote()
                m.dictate(true); spinUntil(5) { !chat.voiceBusy && m.dictation == .off }
                check("engine (the button): nothing works and the line was taken away by a send: the next press says it again (once per note)",
                      silent && m.dictationNote == QCDictation.offWords && chat.dictationOffSaid && sent.isEmpty, "\(silent) \(String(describing: m.dictationNote)) \(sent.count)")
            }
            r?.running()
            m.dictate(false)
            spin(0.05)
        }
        press("macOS Dictation chosen but turned off starts On this Mac, not Dictation", mode: .dictation, installed: true)
        press("…also when the language still has to be downloaded: the run installs it first, nothing is asked of Dictation", mode: .dictation, installed: false)
        press("Automatic with Dictation off and the language still to be downloaded: On this Mac too, installing first", mode: .auto, installed: false)
        press("Automatic with Dictation off and the language installed: On this Mac", mode: .auto, installed: true)
        // nothing else can run (Russian on the keyboard): Dictation is tried anyway, as it says
        press("macOS Dictation chosen, off, and a language On this Mac doesn't have: Dictation is tried anyway", mode: .dictation, installed: true, expectRun: false, russian: true)
        reset(); mode = .dictation; mac.dictation = .off
        m.voiceEngine = nil
        chat.refreshVoiceEngine()
        spinUntil(5) { m.voiceEngine != nil }
        check("preview: macOS Dictation chosen but off shows On this Mac before any press", voiceWords(m.voiceEngine) == "transcriber(en-US)" && mac.installs.isEmpty)
        reset()
    }
    mode = .auto

    // ── what the button knows before the press ──────────────────────────────────────────────────────────────────────────
    reset()
    m.voiceEngine = nil
    chat.refreshVoiceEngine()
    spinUntil(5) { m.voiceEngine != nil }
    check("preview: idle, the model knows the engine the next start would use (SpeechTranscriber here)", voiceWords(m.voiceEngine) == "transcriber(en-US)" && mac.installs.isEmpty)
    mac.keyboard = "ru"; mac.preferred = ["ru-RU"]
    chat.refreshVoiceEngine()
    spinUntil(5) { m.voiceEngine == .dictation(.unsupportedLanguage("ru")) }
    check("preview: with the keyboard on Russian it turns to Dictation before any press", voiceWords(m.voiceEngine) == "dictation(unsupported ru)")
    mac.os = false
    chat.refreshVoiceEngine()
    check("preview: an older macOS needs no look", voiceWords(m.voiceEngine) == "dictation(oldMacOS)")
    m.voiceEngine = nil
    check("button: before any look the mic shows the mark on an older macOS (Dictation is the only engine), none on macOS 26", m.micEngine == .dictation)
    mac.os = true
    check("button: …and none on macOS 26 and later (nothing flashes in when the look arrives)", m.micEngine == .transcriber)
    mac.os = false
    reset(); mode = .dictation
    chat.refreshVoiceEngine()
    check("preview: the setting's macOS Dictation too", voiceWords(m.voiceEngine) == "dictation(chosen)")
    mode = .auto; reset()
    chat.refreshVoiceEngine(); spinUntil(5) { voiceWords(m.voiceEngine) == "transcriber(en-US)" }

    // ── the mic button's mark, drawn headless ───────────────────────────────────────────────────────────────────────────
    do {
        guard let plain = micPixels(.transcriber), let marked = micPixels(.dictation) else { check("mark: the button draws", false); return }
        let w = plain.pixelsWide, h = plain.pixelsHigh
        check("mark: both are drawn at the same size (28 pt, scale 4)", w == marked.pixelsWide && h == marked.pixelsHigh && w == 112 && h == 112, "\(w)x\(h)")
        func rgb(_ r: NSBitmapImageRep, _ x: Int, _ y: Int) -> (Int, Int, Int) {
            guard let c = r.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return (-1, -1, -1) }
            return (Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
        }
        func differs(_ a: (Int, Int, Int), _ b: (Int, Int, Int)) -> Bool { abs(a.0 - b.0) + abs(a.1 - b.1) + abs(a.2 - b.2) > 24 }
        var diff: [(Int, Int)] = []
        for y in 0..<h { for x in 0..<w where differs(rgb(plain, x, y), rgb(marked, x, y)) { diff.append((x, y)) } }
        let size = Int(QCMicButton.markSize * 4)
        let dotX = w - Int((QCMicButton.markInset.width + QCMicButton.markSize / 2) * 4), dotY = h - Int((QCMicButton.markInset.height + QCMicButton.markSize / 2) * 4)
        check("mark: Dictation draws a mark and SpeechTranscriber draws none (the two pictures differ)", !diff.isEmpty, "\(diff.count)")
        check("mark: the mark is a dot of about 4 pt (≈ 12.6 pt² of pixels at scale 4) and nothing else differs",
              diff.count > 120 && diff.count < 260 && diff.allSatisfy { abs($0.0 - dotX) <= size / 2 + 1 && abs($0.1 - dotY) <= size / 2 + 1 }, "\(diff.count)")
        check("mark: it sits at the glyph's lower-right corner (the lower-right quarter of the button)", dotX > w * 6 / 10 && dotY > h * 6 / 10,"\(dotX),\(dotY)")
        // the muted text colour (0x9C9A92) is a warm grey; drawn here it reads a little lighter (the renderer's colour space),
        // but stays a neutral grey: the accent (0xD97757) has red 130 above blue, the dot's red is within a few of its blue
        func mutedGrey(_ c: (Int, Int, Int)) -> Bool { abs(c.0 - c.2) < 30 && (c.0 + c.1 + c.2) / 3 > 120 && (c.0 + c.1 + c.2) / 3 < 200 }
        let centre = rgb(marked, dotX, dotY)
        check("mark: its colour is the muted text colour, never the accent", mutedGrey(centre), "\(centre)")
        for state in [QCMicState.starting, .on] {
            if let a = micPixels(.transcriber, state), let b = micPixels(.dictation, state) {
                var n = 0
                for y in 0..<h { for x in 0..<w where differs(rgb(a, x, y), rgb(b, x, y)) { n += 1 } }
                check("mark: the mark shows while the mic is \(state) too, and is the same muted dot", n > 100 && n < 260 && mutedGrey(rgb(b, dotX, dotY)), "\(n) \(rgb(b, dotX, dotY))")
            } else { check("mark: \(state) draws", false) }
        }
        check("mark: SpeechTranscriber keeps today's tooltip and label at rest and while listening, and says \"Starting…\" while it starts",
              QCMicButton.words(state: .off, engine: .transcriber) == ("Dictate (⌘D)", "Dictate")
                && QCMicButton.words(state: .starting, engine: .transcriber) == ("Starting…", "Starting")
                && QCMicButton.words(state: .on, engine: .transcriber) == ("Stop dictation (⌘D)", "Stop dictation"))
        check("mark: with Dictation the resting tooltip says \"Dictation (macOS) · ⌘D\" and the VoiceOver label \"Dictation (macOS)\", the other states keep their words",
              QCMicButton.words(state: .off, engine: .dictation) == ("Dictation (macOS) · ⌘D", "Dictation (macOS)")
                && QCMicButton.words(state: .on, engine: .dictation) == ("Stop dictation (⌘D)", "Stop dictation")
                && QCMicButton.words(state: .starting, engine: .dictation) == ("Starting Dictation…", "Starting dictation"))
        check("mark: the engine value maps to the button (SpeechTranscriber: none; Dictation, whatever the reason: the mark)",
              QCVoiceEngine.transcriber(Locale(identifier: "en-US")).micEngine == .transcriber && QCVoiceEngine.dictation(.oldMacOS).micEngine == .dictation
                && QCVoiceEngine.dictation(.failed("x")).micEngine == .dictation)
    }

    // ── nothing on disk ─────────────────────────────────────────────────────────────────────────────────────────────────
    let tmpAfter = Set((try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? [])
    let supportAfter = Set((try? FileManager.default.contentsOfDirectory(atPath: Files.folder.path)) ?? [])
    let audioish = Set(["caf", "wav", "m4a", "aif", "aiff", "mp3", "aac", "flac", "txt", "json"])
    let newTmp = tmpAfter.subtracting(tmpBefore).filter {
        let n = $0.lowercased()
        return audioish.contains((n as NSString).pathExtension) || n.contains("speech") || n.contains("voice") || n.contains("transcri") || n.contains("audio")
    }
    check("disk: the voice checks wrote nothing (no audio, no text) to the temporary folder or the app's folder",
          supportAfter.subtracting(supportBefore).isEmpty && newTmp.isEmpty, "\(newTmp) \(supportAfter.subtracting(supportBefore))")
    m.newChat()
    if passed - passedBefore + failed - failedBefore > 0 { print("voice checks: \(passed - passedBefore) passed, \(failed - failedBefore) failed") }
}
