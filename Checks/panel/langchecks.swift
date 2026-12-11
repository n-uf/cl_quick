// The fixed voice language's checks (Sources/VoiceLanguages.swift, Modules/cl_speech/Listen.swift ▸ choose, quick_ui's VoiceLanguage.swift and
// MicButton.swift): what each language asks of each engine key (the design sketch's table), the menu's two groups, the words
// (the mic's code and tooltip, the listening note, Dictation's own-language note), what is saved, and the mic drawn with a code.
//
// No microphone, no speech model, no sound, no real preference: the Mac is the voice checks' stand-in (FakeMac, which also lists
// the languages and says what Dictation is set to), the engine choice and the lists are plain functions of what it answers.
//   (called from Checks/panel/main.swift, after the voice checks)

import AppKit
@testable import cl_speech
import SwiftUI
@testable import quick_ui

@MainActor func voiceLanguageChecks() {
    let passedBefore = passed, failedBefore = failed
    let mac = FakeMac()
    mac.dictationLangs = QCDictation.builtInLanguages
    mac.supportedIDs = ["en-US", "en-GB", "en-AU", "es-ES", "es-MX", "de-DE", "ja-JP", "zh-CN", "zh-TW", "yue-CN"]
    mac.installedIDs = ["en-US", "en-GB", "en-AU", "de-DE"]
    mac.preferred = ["en-US"]
    mac.keyboard = "en"

    func choose(_ mode: QCVoiceMode, _ fixed: QCVoiceLanguage?, install: Bool = true) -> QCVoiceEngine {
        var out: QCVoiceEngine?
        Task { @MainActor in out = await QCVoice.choose(mac.system, mode: mode, fixed: fixed, install: install) }
        spinUntil(5) { out != nil }
        return out ?? .dictation(.failed("no answer"))
    }
    func reset() { mac.dictation = nil; mac.installs = []; mac.asked = []; mac.preferred = ["en-US"]; mac.keyboard = "en"; mac.os = true; mac.available = true; mac.mic = .granted }
    let uk = QCVoiceLanguage(id: "uk", group: .dictation)
    let enGB = QCVoiceLanguage(id: "en-GB", group: .onThisMac)
    let esES = QCVoiceLanguage(id: "es-ES", group: .onThisMac)

    // ── the table: language × engine key ───────────────────────────────────────────────────────────────────────────────────
    reset()
    check("language: Follow keyboard is as before (the keyboard's language, then the first preferred language), whatever the engine key",
          voiceWords(choose(.auto, nil)) == "transcriber(en-US)" && voiceWords(choose(.dictation, nil)) == "dictation(chosen)")
    check("language: English (UK), installed: On this Mac under Automatic and under On this Mac, Dictation (its own language) under macOS Dictation",
          voiceWords(choose(.auto, enGB)) == "transcriber(en-GB)" && voiceWords(choose(.transcriber, enGB)) == "transcriber(en-GB)"
            && voiceWords(choose(.dictation, enGB)) == "dictation(chosen)")
    check("language: a fixed language beats the keyboard's (Russian on the keyboard, English (UK) fixed)",
          { mac.keyboard = "ru"; mac.preferred = ["ru-RU"]; defer { reset() }
            return voiceWords(choose(.auto, enGB)) == "transcriber(en-GB)" }())
    check("language: an explicit region beats the Mac's preferred region (en-GB fixed, en-US preferred)",
          { mac.preferred = ["en-US"]; return voiceWords(choose(.auto, enGB)) == "transcriber(en-GB)" }())
    check("language: a bare language takes the preferred language's region (en with en-GB preferred), else the recognizer's own first",
          { mac.preferred = ["en-GB"]; defer { reset() }
            let a = voiceWords(choose(.auto, QCVoiceLanguage(id: "en", group: .onThisMac)))
            mac.preferred = ["de-DE"]
            let b = voiceWords(choose(.auto, QCVoiceLanguage(id: "es", group: .onThisMac)))
            return a == "transcriber(en-GB)" && b.hasPrefix("dictation(assets missing es-") }())
    reset()
    check("language: Spanish (Spain), not installed: Automatic says Dictation this time and asks for the download; On this Mac installs first and waits (no Dictation); macOS Dictation is Dictation",
          { let a = voiceWords(choose(.auto, esES)); let asked = mac.installs.map { $0.identifier(.bcp47) }
            mac.installs = []
            let b = voiceWords(choose(.transcriber, esES)); let c = voiceWords(choose(.dictation, esES))
            return a == "dictation(assets missing es-ES)" && asked == ["es-ES"] && b == "transcriber(es-ES)" && mac.installs.isEmpty && c == "dictation(chosen)" }())
    check("language: looking (not starting) at a language that isn't installed asks for nothing",
          { mac.installs = []; _ = choose(.auto, esES, install: false); return mac.installs.isEmpty }())
    check("language: Ukrainian (the Dictation group): Dictation under Automatic; under On this Mac \"not available\" and Dictation; Dictation under macOS Dictation",
          voiceWords(choose(.auto, uk)) == "dictation(fixed language uk)" && voiceWords(choose(.transcriber, uk)) == "dictation(unsupported uk)"
            && voiceWords(choose(.dictation, uk)) == "dictation(chosen)")
    check("language: Dictation off on this Mac: a language of the Dictation group still ends in Dictation's words (nothing else has it), a supported one is On this Mac",
          { mac.dictation = .off; defer { reset() }
            return voiceWords(choose(.auto, uk)) == "dictation(unsupported uk)" && voiceWords(choose(.auto, enGB)) == "transcriber(en-GB)" }())
    check("language: an older macOS, or a Mac without it, is Dictation whatever the language (as before)",
          { mac.os = false; defer { reset() }; return voiceWords(choose(.auto, enGB)) == "dictation(oldMacOS)" }()
            && { mac.available = false; defer { reset() }; return voiceWords(choose(.auto, enGB)) == "dictation(unavailable)" }())
    check("language: a refused microphone is Dictation (as before)", { mac.mic = .denied; defer { reset() }; return voiceWords(choose(.auto, enGB)) == "dictation(microphone denied)" }())

    // what the page finds out about this Mac with a language fixed
    func availability(_ fixed: QCVoiceLanguage?) -> QCVoiceInputAvailability {
        var out: QCVoiceInputAvailability?
        Task { @MainActor in out = await QCVoice.availability(mac.system, fixed: fixed) }
        spinUntil(5) { out != nil }
        return out ?? QCVoiceInputAvailability(onThisMac: .thisMac, dictation: .blocked)
    }
    check("language: the page's look with Ukrainian fixed: On this Mac isn't available for Ukrainian (still pickable); English (UK): everything works; Spanish not installed: to download",
          availability(uk).onThisMac == .language("Ukrainian") && !QCVoiceInputWords.blocked(.onThisMac, availability(uk))
            && availability(enGB) == QCVoiceInputAvailability() && availability(esES) == QCVoiceInputAvailability(needsDownload: true) && mac.installs.isEmpty)
    check("language: …and its quiet line says so, with what is used (Automatic: Dictation; On this Mac: Dictation instead)",
          QCVoiceInputWords.line(.automatic, availability(uk)).text == "On this Mac isn't available for Ukrainian. Using macOS Dictation."
            && QCVoiceInputWords.line(.onThisMac, availability(uk)).text == "On this Mac isn't available for Ukrainian. Using macOS Dictation instead.")

    // ── the menu's lists ────────────────────────────────────────────────────────────────────────────────────────────────────
    let lists = QCVoiceLanguages.list(supported: mac.supportedIDs.sorted().map { Locale(identifier: $0) }, installed: mac.installedIDs.sorted().map { Locale(identifier: $0) },
                                      dictation: mac.dictationLangs, engine: .automatic)
    let every = lists.onThisMac + lists.onThisMacMore
    check("menu: On this Mac lists the supported languages by language, the common ones first in their order (English, Spanish, German, Chinese, Japanese), the rest under More…",
          lists.onThisMac.map(\.name) == ["English", "Spanish", "German", "Chinese", "Japanese"] && lists.onThisMacMore.map(\.name) == ["Cantonese"],
          "\(lists.onThisMac.map(\.name)) \(lists.onThisMacMore.map(\.name))")
    check("menu: a language with several regions has them all, named \"English (United Kingdom)\", each with whether it is installed (the others say downloads first)",
          every.first { $0.id == "en" }?.regions.map(\.name) == ["English (Australia)", "English (United Kingdom)", "English (United States)"]
            && every.first { $0.id == "en" }?.regions.allSatisfy(\.installed) == true
            && every.first { $0.id == "es" }?.regions.map(\.installed) == [false, false] && every.first { $0.id == "de" }?.regions.map(\.installed) == [true]
            && every.first { $0.id == "zh" }?.regions.count == 2)
    check("menu: the Dictation group has the languages On this Mac lacks (not English, German… which it has), the common ones first (Russian, Ukrainian, Polish, Dutch, Turkish), no regions",
          lists.dictation.map(\.name) == ["Russian", "Ukrainian", "Polish", "Dutch", "Turkish"] && lists.dictation.allSatisfy { $0.regions.isEmpty }
            && !(lists.dictation + lists.dictationMore).contains { ["en", "de", "es", "ja", "zh", "yue"].contains($0.id) }
            && lists.dictationMore.map(\.name).contains("Arabic") && lists.dictationMore.map(\.name) == lists.dictationMore.map(\.name).sorted(),
          "\(lists.dictation.map(\.name)) \(lists.dictationMore.map(\.name))")
    let dictOnly = QCVoiceLanguages.list(supported: [], installed: [], dictation: mac.dictationLangs, engine: .dictation)
    check("menu: with macOS Dictation as the engine key every language Dictation has is listed there (English, German… too)",
          (dictOnly.dictation + dictOnly.dictationMore).count == Set(mac.dictationLangs.map { QCVoice.languageCode($0) }).count
            && (dictOnly.dictation + dictOnly.dictationMore).contains { $0.id == "en" })
    check("menu: with On this Mac as the engine key the lists are the same (the Dictation group is only dimmed, by the view)",
          QCVoiceLanguages.list(supported: mac.supportedIDs.map { Locale(identifier: $0) }, installed: [], dictation: mac.dictationLangs, engine: .onThisMac).dictation == lists.dictation)
    check("menu: Dictation's list is read from the Assistant preferences' language keys when they look like a list of languages, else the built-in 54",
          QCDictation.builtInLanguages.count == 54 && QCDictation.builtInLanguages.allSatisfy(QCDictation.isLanguageID)
            && QCDictation.isLanguageID("uk-UA") && QCDictation.isLanguageID("yue-CN") && QCDictation.isLanguageID("en_GB")
            && !QCDictation.isLanguageID("Auto Punctuation") && !QCDictation.isLanguageID("en") && !QCDictation.isLanguageID("x"))
    check("menu: nothing but plain words (no framework, API or preference names) in the menu's, the mic's and the note's words",
          ([QCVoiceLanguageWords.follow, QCVoiceLanguageWords.header, QCVoiceLanguageWords.onThisMac, QCVoiceLanguageWords.dictation, QCVoiceLanguageWords.downloads,
            QCVoiceLanguageWords.installed, QCVoiceLanguageWords.dictationLine, QCVoiceLanguageWords.openDictation,
            QCVoiceLanguageWords.tooltip(QCVoiceLanguages.shown(enGB, dictation: false), key: "⌘D"), QCVoiceLanguageWords.dictationSetTo("English (UK)", not: "Ukrainian")]
            + [QCVoiceInputFix.dictation.title]).allSatisfy { w in !["Speech", "Transcriber", "Analyzer", "AssetInventory", "defaults", "plist", "JSON", "API", "hook", "HIToolbox", "Ironwood"].contains { w.contains($0) } })
    check("menu: the menu's words are the sketch's: headed Voice language, On this Mac, macOS Dictation, downloads first, the Dictation line and its key",
          QCVoiceLanguageWords.header == "Voice language" && QCVoiceLanguageWords.follow == "Follow keyboard" && QCVoiceLanguageWords.onThisMac == "On this Mac"
            && QCVoiceLanguageWords.dictation == "macOS Dictation" && QCVoiceLanguageWords.downloads == "downloads first"
            && QCVoiceLanguageWords.dictationLine == "Dictation speaks the language it is set to in System Settings."
            && QCVoiceLanguageWords.openDictation == "Open Dictation settings…")

    // the engine line at the window's least width: the three keys and the pop-up (drawn as the live key is, at its own size) stay inside
    // the Chat card's control column (406 pt at 585 pt, measured from the page's picture), for the longest names and the widest letters
    do {
        let look = QCVoiceInputLook(legend: .white, trackLegend: .gray, legendShadow: .clear, legendShadowY: 0, note: .gray, link: .gray)
        func width<V: View>(_ v: V) -> CGFloat { NSHostingView(rootView: v).fittingSize.width }
        let keys = width(QCVoiceInputPicker(choice: .automatic, availability: QCVoiceInputAvailability(), look: look, track: Color.clear, key: Color.clear, pick: { _ in }))
        func pop(_ shown: QCVoiceLanguageShown?) -> CGFloat {
            width(QCVoiceLanguagePopUp(shown: shown, current: nil, list: QCVoiceLanguageList(), engine: .automatic, look: look, asPicture: true,
                                       key: { Color.clear }, pick: { _ in }, openDictation: {}))
        }
        func shown(_ short: String) -> QCVoiceLanguageShown { QCVoiceLanguageShown(name: short, short: short, code: "XX", dictation: false) }
        let cases: [(String, QCVoiceLanguageShown?)] = [
            ("Follow keyboard", nil), ("Portuguese (BR)", QCVoiceLanguages.shown(QCVoiceLanguage(id: "pt-BR", group: .onThisMac), dictation: false)),
            ("Norwegian Bokmål", QCVoiceLanguages.shown(QCVoiceLanguage(id: "nb", group: .dictation), dictation: true)),
            ("Chinese (CN)", QCVoiceLanguages.shown(QCVoiceLanguage(id: "zh-CN", group: .onThisMac), dictation: false)),
            ("fifteen widest", shown("WWWWWWWWWWWWWWW")), ("longer than the limit", shown("WWWWWWWWWWWWWWWWWWWWWWWW"))]
        let widths = cases.map { ($0.0, keys + 8 + pop($0.1)) }
        check("line: the engine keys and the language pop-up stay on the line at the window's least width (≤ 406 pt) for the longest names and the widest letters",
              keys > 200 && widths.allSatisfy { $0.1 <= 406 }, "keys \(keys) \(widths)")
        print("NOTE engine line widths at 585 pt (limit 406): keys \(keys), \(widths.map { "\($0.0) \(Int($0.1))" }.joined(separator: ", "))")
        func ideal(_ s: String, _ size: CGFloat = 11) -> CGFloat { width(Text(s).font(.system(size: size, weight: .semibold)).lineLimit(1).fixedSize()) }
        // (the engine keys' own type is 11.5 pt with 8 pt padding: "Follow keyboard" at that size, with that padding, the 3 pt gap and
        // the chevron, would not leave the key inside the line; the pop-up's 11 pt with 5 pt padding does)
        let atKeySize = keys + 8 + ideal("Follow keyboard", 11.5) + 16 + 3 + 7.5
        print("NOTE pop-up at the keys' type (11.5 pt, 8 pt padding): Follow keyboard words \(ideal("Follow keyboard", 11.5)) pt, the line would be \(atKeySize) pt (limit 406); at 11 pt with 5 pt padding \(ideal("Follow keyboard"))")
        check("line: the words' room (94 pt) holds \"Follow keyboard\", \"Portuguese (BR)\" and \"Chinese (CN)\" whole; the longest names are cut, not overflowed",
              ["Follow keyboard", "Portuguese (BR)", "Chinese (CN)", "Spanish (ES)", "English (UK)"].allSatisfy { ideal($0) <= QCVoiceLanguageWords.keyWidth },
              "\(["Follow keyboard", "Portuguese (BR)", "Chinese (CN)"].map { ideal($0) })")
    }

    // ── names, the mic's code and tooltip, the listening note, Dictation's own language ────────────────────────────────────
    check("words: names in English (English (United Kingdom), Ukrainian) and the short key label (English (UK), Portuguese (BR))",
          QCVoiceLanguages.name("en-GB") == "English (United Kingdom)" && QCVoiceLanguages.name("uk") == "Ukrainian"
            && QCVoiceLanguages.short("en-GB") == "English (UK)" && QCVoiceLanguages.short("pt-BR") == "Portuguese (BR)" && QCVoiceLanguages.short("uk") == "Ukrainian",
          "\(QCVoiceLanguages.name("en-GB")) \(QCVoiceLanguages.short("pt-BR"))")
    check("words: the mic's code is the language's own in capitals (EN, UK, DE; Cantonese's three)",
          QCVoiceLanguageWords.code("en") == "EN" && QCVoiceLanguageWords.code("uk-UA") == "UK" && QCVoiceLanguageWords.code("de") == "DE" && QCVoiceLanguageWords.code("yue-CN") == "YUE"
            && QCVoiceLanguages.shown(enGB, dictation: false).code == "EN" && QCVoiceLanguages.shown(uk, dictation: true).code == "UK")
    let shownGB = QCVoiceLanguages.shown(enGB, dictation: false), shownUK = QCVoiceLanguages.shown(uk, dictation: true)
    check("words: the tooltip says it in full (the sketch's two), the listening note names the language and the engine",
          QCVoiceLanguageWords.tooltip(shownGB, key: "⌘D") == "Voice: English (United Kingdom), on this Mac · ⌘D"
            && QCVoiceLanguageWords.tooltip(shownUK, key: "⌘D") == "Voice: Ukrainian, macOS Dictation · ⌘D"
            && QCVoiceLanguageWords.listening(shownUK, key: "⌘D") == "Listening · Ukrainian · macOS Dictation · ⌘D stops"
            && QCVoiceLanguageWords.listening(shownGB, key: "⌘D") == "Listening · English (United Kingdom) · On this Mac · ⌘D stops",
          QCVoiceLanguageWords.tooltip(shownGB, key: "⌘D"))
    check("words: the mic's resting tooltip and label with a fixed language; Follow keyboard keeps today's words",
          QCMicButton.words(state: .off, engine: .transcriber, language: shownGB).help == "Voice: English (United Kingdom), on this Mac · ⌘D"
            && QCMicButton.words(state: .off, engine: .dictation, language: shownUK).label == "Voice: Ukrainian, macOS Dictation"
            && QCMicButton.words(state: .off, engine: .transcriber).help == "Dictate (⌘D)" && QCMicButton.words(state: .off, engine: .dictation).help == "Dictation (macOS) · ⌘D"
            && QCMicButton.words(state: .on, engine: .dictation, language: shownUK).help == "Stop dictation (⌘D)"
            && QCMicButton.words(state: .starting, engine: .dictation, language: shownUK).help == "Starting Dictation…")
    // Dictation's own language
    func note(_ l: QCVoiceLanguage?, _ engine: QCVoiceInputChoice, _ own: [String]?) -> String? { QCVoiceLanguages.dictationNote(l, engine: engine, own: own) }
    check("note: Dictation set to English (UK) with Ukrainian chosen says so (Automatic and macOS Dictation)",
          note(uk, .automatic, ["en_GB"]) == "Dictation is set to English (UK), not Ukrainian." && note(uk, .dictation, ["en_GB"]) == "Dictation is set to English (UK), not Ukrainian.")
    check("note: nothing when Dictation speaks the language chosen (any of the languages it is set to), when it can't be read, or when the language doesn't go to Dictation",
          note(uk, .automatic, ["uk_UA"]) == nil && note(uk, .automatic, ["en_GB", "uk_UA"]) == nil && note(uk, .automatic, nil) == nil && note(uk, .automatic, []) == nil
            && note(enGB, .automatic, ["de_DE"]) == nil && note(enGB, .onThisMac, ["de_DE"]) == nil && note(uk, .onThisMac, ["en_GB"]) == nil && note(nil, .automatic, ["en_GB"]) == nil)
    check("note: a language of On this Mac's group goes to Dictation only under the macOS Dictation key, and then the note compares the languages (English with English: nothing)",
          note(esES, .dictation, ["en_GB"]) == "Dictation is set to English (UK), not Spanish (ES)." && note(enGB, .dictation, ["en_US"]) == nil)
    let noteLine = QCVoiceInputWords.line(.dictation, QCVoiceInputAvailability(), languageNote: "Dictation is set to English (UK), not Ukrainian.")
    check("note: it takes the place of the choice's own words (the page keeps its height) with the link to Dictation's settings, also over Automatic's reason",
          noteLine == QCVoiceInputLine(text: "Dictation is set to English (UK), not Ukrainian.", fix: .dictation)
            && QCVoiceInputWords.line(.automatic, QCVoiceInputAvailability(onThisMac: .language("Ukrainian")), languageNote: "Dictation is set to English (UK), not Ukrainian.")
                == QCVoiceInputLine(text: "Dictation is set to English (UK), not Ukrainian.", fix: .dictation)
            && QCVoiceInputWords.line(.onThisMac, QCVoiceInputAvailability(onThisMac: .language("Ukrainian")), languageNote: "Dictation is set to English (UK), not Ukrainian.")
                == QCVoiceInputLine(text: "Dictation is set to English (UK), not Ukrainian.", fix: .dictation)
            && QCVoiceInputWords.line(.onThisMac, QCVoiceInputAvailability(onThisMac: .language("Ukrainian"))).text == "On this Mac isn't available for Ukrainian. Using macOS Dictation instead.")
    // whenever the fixed language really falls back to Dictation the note is said, whatever the reason
    let noUk = QCVoiceInputAvailability(onThisMac: .language("Ukrainian")), toDownload = QCVoiceInputAvailability(needsDownload: true)
    check("note: also when On this Mac can't have the language (a Dictation-group language under the On this Mac key, a language to download under Automatic, an older macOS, a refused microphone)",
          QCVoiceLanguages.dictationNote(uk, engine: .onThisMac, own: ["en_GB"], availability: noUk) == "Dictation is set to English (UK), not Ukrainian."
            && QCVoiceLanguages.dictationNote(esES, engine: .automatic, own: ["en_GB"], availability: toDownload) == "Dictation is set to English (UK), not Spanish (ES)."
            && QCVoiceLanguages.dictationNote(enGB, engine: .automatic, own: ["de_DE"], availability: QCVoiceInputAvailability(onThisMac: .oldMacOS)) != nil
            && QCVoiceLanguages.dictationNote(enGB, engine: .onThisMac, own: ["de_DE"], availability: QCVoiceInputAvailability(onThisMac: .microphone)) != nil)
    check("note: …and not when On this Mac has it (installed, or Dictation off so On this Mac is used)",
          QCVoiceLanguages.dictationNote(enGB, engine: .automatic, own: ["de_DE"], availability: QCVoiceInputAvailability()) == nil
            && QCVoiceLanguages.dictationNote(enGB, engine: .onThisMac, own: ["de_DE"], availability: QCVoiceInputAvailability()) == nil
            && QCVoiceLanguages.dictationNote(esES, engine: .onThisMac, own: ["en_GB"], availability: toDownload) == nil)
    let micNote = "Dictation is set to English (UK), not Ukrainian.", mic = QCVoiceInputAvailability(onThisMac: .microphone)
    check("note: a refused microphone's reason and Microphone link win over the note (the note is secondary), whichever key is chosen",
          QCVoiceInputWords.line(.automatic, mic, languageNote: micNote) == QCVoiceInputWords.line(.automatic, mic)
            && QCVoiceInputWords.line(.onThisMac, mic, languageNote: micNote) == QCVoiceInputLine(text: "cl_quick can't use the microphone. Using macOS Dictation instead.", fix: .microphone)
            && QCVoiceInputWords.line(.automatic, mic, languageNote: micNote).fix == .microphone)
    check("note: Dictation's own language is read only through a plain list of language identifiers (an odd value is not read)",
          QCDictation.isLanguageID("en_GB") && !QCDictation.isLanguageID("English") && !QCDictation.isLanguageID("") && !QCDictation.isLanguageID("en_GB; rm"))

    // ── what is saved ──────────────────────────────────────────────────────────────────────────────────────────────────────
    var s = QuickChatSettings()
    check("setting: Follow keyboard is the default, and a file with no such key, a key that isn't a language, or an empty one is Follow keyboard",
          s.voiceLanguage == nil && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data("{}".utf8)))?.voiceLanguage == nil
            && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data(#"{"voiceLanguage":"uk"}"#.utf8)))?.voiceLanguage == nil
            && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data(#"{"voiceLanguage":{"id":"","group":"dictation"}}"#.utf8)))?.voiceLanguage == nil
            && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data(#"{"voiceLanguage":{"id":"uk","group":"nowhere"}}"#.utf8)))?.voiceLanguage == nil)
    check("setting: each language is kept with the other Chat settings (the file holds it) and read back, with the group it was picked from",
          [enGB, uk, esES, QCVoiceLanguage(id: "en", group: .onThisMac)].allSatisfy { l in
              s.voiceLanguage = l
              guard let data = try? JSONEncoder().encode(s), let back = try? JSONDecoder().decode(QuickChatSettings.self, from: data) else { return false }
              return back.voiceLanguage == l && back == s })
    s.voiceLanguage = uk
    check("setting: the file holds it under voiceLanguage in plain words (the id and the group)",
          { let t = String(data: (try? JSONEncoder().encode(s)) ?? Data(), encoding: .utf8) ?? ""
            return t.contains(#""voiceLanguage":{"#) && t.contains(#""id":"uk""#) && t.contains(#""group":"dictation""#) }())
    check("setting: the checks never read this Mac's own language (QCQuiet: Follow keyboard unless a check sets its own)", QuickChat.voiceLanguage == nil && chat.voiceLanguageNow == nil)

    // ── the mic and the note, with the chat's own model ────────────────────────────────────────────────────────────────────
    let m = chat.model
    let keep = QuickChat.voiceLanguage, keepMode = QuickChat.voiceMode, keepSystem = QuickChat.voiceSystem
    defer { QuickChat.voiceLanguage = keep; QuickChat.voiceMode = keepMode; QuickChat.voiceSystem = keepSystem; chat.syncVoiceLanguage() }
    QuickChat.voiceSystem = mac.system
    QuickChat.voiceMode = { .auto }
    QuickChat.voiceLanguage = { nil }
    chat.syncVoiceLanguage()
    check("mic: Follow keyboard: no code, no note, the model has none", m.voiceLanguage == nil && m.micLanguage == nil && m.voiceNote == nil)
    QuickChat.voiceLanguage = { enGB }
    chat.refreshVoiceEngine(); spinUntil(5) { m.voiceEngine == .transcriber(Locale(identifier: "en-GB")) }
    check("mic: English (UK) fixed under Automatic: the code EN, the engine On this Mac, the tooltip in full",
          m.micLanguage?.code == "EN" && m.micLanguage?.dictation == false && m.micLanguage.map { QCVoiceLanguageWords.tooltip($0, key: "⌘D") } == "Voice: English (United Kingdom), on this Mac · ⌘D",
          "\(String(describing: m.micLanguage)) \(voiceWords(m.voiceEngine))")
    QuickChat.voiceLanguage = { uk }
    chat.refreshVoiceEngine(); spinUntil(5) { m.voiceEngine == .dictation(.fixedLanguage("uk")) }
    check("mic: Ukrainian fixed under Automatic: the code UK and the Dictation dot (the engine is Dictation's), the tooltip says macOS Dictation",
          m.micLanguage?.code == "UK" && m.micLanguage?.dictation == true && m.micLanguage.map { QCVoiceLanguageWords.tooltip($0, key: "⌘D") } == "Voice: Ukrainian, macOS Dictation · ⌘D",
          "\(String(describing: m.micLanguage)) \(voiceWords(m.voiceEngine))")
    check("mic: no note at rest; while Dictation listens the note names the language and the engine, and it goes with listening",
          m.voiceNote == nil
            && { m.dictation = .on; defer { m.dictation = .off }; return m.voiceNote?.spoken == "Listening · Ukrainian · macOS Dictation · ⌘D stops" }()
            && m.voiceNote == nil)
    QuickChat.voiceLanguage = { nil }
    chat.refreshVoiceEngine(); spin(0.2)
    check("mic: back to Follow keyboard: the code and the note go", m.micLanguage == nil && { m.dictation = .on; defer { m.dictation = .off }; return m.voiceNote == nil }())

    // the mic drawn: a fixed language adds its code at the lower right; Follow keyboard is exactly as it was
    let plain = micPixels(.transcriber), withCode = micPixels(.transcriber, language: shownGB), withBoth = micPixels(.dictation, language: shownUK)
    let dot = micPixels(.dictation), codeOnly = micPixels(.transcriber, language: shownUK)
    func same(_ a: NSBitmapImageRep?, _ b: NSBitmapImageRep?) -> Bool { a?.tiffRepresentation == b?.tiffRepresentation && a != nil }
    check("mic: drawn: with a fixed language the code is there (the pixels differ from the plain mic), a different code is different pixels, Dictation adds its dot after the code",
          plain != nil && !same(plain, withCode) && !same(withCode, codeOnly) && !same(withBoth, codeOnly) && !same(withBoth, dot) && !same(dot, plain))
    check("mic: drawn: Follow keyboard is the plain mic (the same pixels as with no language given at all)", same(plain, micPixels(.transcriber, language: nil)) && same(dot, micPixels(.dictation, language: nil)))

    if passed - passedBefore + failed - failedBefore > 0 { print("voice language checks: \(passed - passedBefore) passed, \(failed - failedBefore) failed") }
}
