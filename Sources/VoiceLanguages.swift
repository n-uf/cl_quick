// The fixed voice language (Settings ▸ Speech ▸ Voice input): what the menu lists, how a language is named, and what the mic, the
// pop-up and the quiet line say about it. Logic only: the menu itself is quick_ui's (QCVoiceLanguagePopUp), which takes these
// values. Everything here is a function of the facts it is given (the supported and installed locales, Dictation's languages,
// Dictation's own language), so the checks play every case without a Mac's real speech models or preferences.

import cl_speech
import Foundation
import quick_ui

/// What the Settings page looks at to list the voice languages (a picture or a check passes its own).
struct QCVoiceLanguageLists: Equatable {
    var supported: [Locale] = []
    var installed: [Locale] = []
    var dictation: [String] = []
    /// The languages Dictation is set to speak; nil when that can't be read.
    var dictationOwn: [String]?

    @MainActor
    static func look(_ system: QCVoiceSystem) async -> QCVoiceLanguageLists {
        QCVoiceLanguageLists(supported: await system.supportedLocales(), installed: await system.installedLocales(),
                             dictation: system.dictationLanguages(), dictationOwn: system.dictationOwn())
    }
}

enum QCVoiceLanguages {
    /// Names in English, as the rest of the page is.
    private static let english = Locale(identifier: "en")

    /// The languages listed first in each group (the rest go under "More…"): the common ones, in this order.
    static let macFirst = ["en", "es", "fr", "de", "it", "pt", "zh", "ja", "ko", "hi"]
    static let dictationFirst = ["ru", "uk", "pl", "nl", "tr"]

    /// "Ukrainian" for "uk" (the code itself when the system has no name for it).
    static func languageName(_ code: String) -> String {
        english.localizedString(forLanguageCode: code).map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? code
    }

    /// The region of a locale identifier ("GB" for "en-GB"); nil when it has none.
    static func region(_ id: String) -> String? {
        id.split(whereSeparator: { $0 == "-" || $0 == "_" }).dropFirst()
            .map(String.init).first { ($0.count == 2 && $0 == $0.uppercased()) || ($0.count == 3 && $0.allSatisfy(\.isNumber)) }
    }

    /// "English (United Kingdom)" for "en-GB", "Ukrainian" for "uk".
    static func name(_ id: String) -> String {
        let language = languageName(QCVoice.languageCode(id))
        guard let r = region(id), let regionName = english.localizedString(forRegionCode: r) else { return language }
        return "\(language) (\(regionName))"
    }

    /// "English (UK)" for "en-GB": the short form of the pop-up's key and of the quiet line (people say UK, not GB).
    static func short(_ id: String) -> String {
        let language = languageName(QCVoice.languageCode(id))
        guard let r = region(id) else { return language }
        return "\(language) (\(r == "GB" ? "UK" : r))"
    }

    // MARK: the menu's lists

    /// What the menu lists. On this Mac: the supported locales grouped by language, each region with whether it is installed.
    /// macOS Dictation: the languages On this Mac lacks, or with macOS Dictation as the engine key every language Dictation has.
    static func list(supported: [Locale], installed: [Locale], dictation: [String], engine: QCVoiceInputChoice) -> QCVoiceLanguageList {
        let installedIDs = Set(installed.map { $0.identifier(.bcp47).lowercased() })
        var regions: [String: [QCVoiceLanguageOption.Region]] = [:]
        var seen = Set<String>()
        for l in supported {
            let id = l.identifier(.bcp47)
            guard seen.insert(id.lowercased()).inserted else { continue }
            regions[QCVoice.languageCode(id), default: []]
                .append(.init(id: id, name: name(id), installed: installedIDs.contains(id.lowercased())))
        }
        let mac = regions.map { code, rs in
            QCVoiceLanguageOption(id: code, name: languageName(code), regions: rs.sorted { $0.name < $1.name })
        }
        // Dictation: one entry per language
        var dictationCodes: [String] = []
        for id in dictation {
            let code = QCVoice.languageCode(id)
            if !dictationCodes.contains(code) { dictationCodes.append(code) }
        }
        let wanted = engine == .dictation ? dictationCodes : dictationCodes.filter { regions[$0] == nil }
        let dict = wanted.map { QCVoiceLanguageOption(id: $0, name: languageName($0)) }
        let (macMain, macRest) = split(mac, first: macFirst)
        let (dictMain, dictRest) = split(dict, first: dictationFirst)
        return QCVoiceLanguageList(onThisMac: macMain, onThisMacMore: macRest, dictation: dictMain, dictationMore: dictRest)
    }

    /// The common languages first, in their order, and the rest by name.
    private static func split(_ all: [QCVoiceLanguageOption], first: [String]) -> ([QCVoiceLanguageOption], [QCVoiceLanguageOption]) {
        let main = first.compactMap { code in all.first { $0.id == code } }
        let rest = all.filter { o in !first.contains(o.id) }.sorted { $0.name < $1.name }
        return (main, rest)
    }

    // MARK: what the choice says

    /// Whether this fixed language goes to macOS Dictation under the engine key: Dictation's own pick, or a language of
    /// On this Mac's group when the engine key is Dictation (a language of the Dictation group goes there under Automatic too).
    static func usesDictation(_ l: QCVoiceLanguage, engine: QCVoiceInputChoice) -> Bool {
        engine == .dictation || (engine == .automatic && l.group == .dictation)
    }

    /// Whether this fixed language really ends in macOS Dictation, whatever the reason: Dictation's own pick (above), or On this Mac
    /// can't have it (a language it lacks, an older macOS, a refused microphone) or not yet (Automatic waits for the download with
    /// Dictation); `availability` is what the page found out with this language asked of On this Mac.
    static func goesToDictation(_ l: QCVoiceLanguage, engine: QCVoiceInputChoice, availability: QCVoiceInputAvailability) -> Bool {
        usesDictation(l, engine: engine) || QCVoiceInputWords.used(engine, availability) == .dictation
    }

    /// The fixed language as the mic, the pop-up and the listening note name it. `dictation`: the engine it uses now (the one
    /// the next start would pick, or the running one).
    static func shown(_ l: QCVoiceLanguage, dictation: Bool) -> QCVoiceLanguageShown {
        QCVoiceLanguageShown(name: name(l.id), short: short(l.id), code: QCVoiceLanguageWords.code(l.code), dictation: dictation)
    }

    /// "Dictation is set to English (UK), not Ukrainian." when the language goes to Dictation and Dictation's own language
    /// (System Settings ▸ Keyboard ▸ Dictation) is another. Nothing when it can't be read, when it is the one chosen (any of the
    /// languages Dictation is set to, when there are several), or when the language doesn't go to Dictation.
    static func dictationNote(_ l: QCVoiceLanguage?, engine: QCVoiceInputChoice, own: [String]?,
                              availability: QCVoiceInputAvailability = QCVoiceInputAvailability()) -> String? {
        guard let l, goesToDictation(l, engine: engine, availability: availability), let own, let first = own.first else { return nil }
        if own.contains(where: { QCVoice.languageCode($0) == l.code }) { return nil }
        return QCVoiceLanguageWords.dictationSetTo(short(first), not: short(l.id))
    }
}
