// The UI module (Modules/quick_ui): the fixed voice language of Settings ▸ Chat ▸ Voice input. A pop-up on the engine line, right of the
// three engine keys, with "Follow keyboard" (today's behaviour, the default) and a menu headed "Voice language" in two groups:
// "On this Mac" (the languages Apple's on-device recognizer supports; one that isn't installed yet says "downloads first"; a
// language with several regions opens a short sub-menu) and "macOS Dictation" (the languages On this Mac lacks; picking one
// makes cl_quick use Dictation for it), then the line "Dictation speaks the language it is set to in System Settings." and a
// key that opens that pane. With On this Mac chosen as the engine the Dictation group is dimmed.
//
// Values and closures only: the app passes in the lists (already named), the choice, and what to do on a pick and on the link.
// Nothing here reads a setting, a language, the microphone or a system preference.

import SwiftUI

/// The language the person fixed for voice input (saved with the other Chat settings; nil there means Follow keyboard). Which
/// group of the menu it was picked from decides the engine it asks for: On this Mac's, or macOS Dictation's.
public struct QCVoiceLanguage: Codable, Equatable, Hashable, Sendable {
    public enum Group: String, Codable, Sendable {
        /// Picked from the "On this Mac" group.
        case onThisMac
        /// Picked from the "macOS Dictation" group.
        case dictation
    }

    /// A locale identifier: a language with its region ("en-GB") or a bare language code ("uk"; with no region, the Mac's
    /// preferred language's region is used when it is the same language, else the recognizer's own first).
    public var id: String
    public var group: Group

    public init(id: String, group: Group) {
        self.id = id
        self.group = group
    }

    /// The language's own code, lower case: "en" for "en-GB", "yue" for "yue-CN".
    public var code: String {
        String(id.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "").lowercased()
    }
}

/// One language of the menu, named in English. With several regions (On this Mac's group) it opens a sub-menu of them.
public struct QCVoiceLanguageOption: Equatable, Identifiable, Sendable {
    public struct Region: Equatable, Identifiable, Sendable {
        /// The locale identifier ("en-GB").
        public let id: String
        /// "English (United Kingdom)".
        public let name: String
        /// Its recognizer is on this Mac already (else picking it downloads it first).
        public let installed: Bool

        public init(id: String, name: String, installed: Bool) {
            self.id = id
            self.name = name
            self.installed = installed
        }
    }

    /// The language's code ("en"), also what a Dictation group entry picks.
    public let id: String
    public let name: String
    /// On this Mac's regions, in the order they are shown; empty in the Dictation group.
    public let regions: [Region]

    public init(id: String, name: String, regions: [Region] = []) {
        self.id = id
        self.name = name
        self.regions = regions
    }
}

/// What the menu lists: the common languages of each group first, the rest under "More…".
public struct QCVoiceLanguageList: Equatable, Sendable {
    public var onThisMac: [QCVoiceLanguageOption]
    public var onThisMacMore: [QCVoiceLanguageOption]
    public var dictation: [QCVoiceLanguageOption]
    public var dictationMore: [QCVoiceLanguageOption]

    public init(onThisMac: [QCVoiceLanguageOption] = [], onThisMacMore: [QCVoiceLanguageOption] = [],
                dictation: [QCVoiceLanguageOption] = [], dictationMore: [QCVoiceLanguageOption] = []) {
        self.onThisMac = onThisMac
        self.onThisMacMore = onThisMacMore
        self.dictation = dictation
        self.dictationMore = dictationMore
    }

    public var isEmpty: Bool { onThisMac.isEmpty && onThisMacMore.isEmpty && dictation.isEmpty && dictationMore.isEmpty }
}

/// The fixed language as the app names it, for the pop-up's label, the mic's tooltip and the listening note.
public struct QCVoiceLanguageShown: Equatable, Sendable {
    /// "English (United Kingdom)", "Ukrainian".
    public var name: String
    /// Short, for the pop-up's key: "English (GB)", "Ukrainian".
    public var short: String
    /// Two letters at the mic: "EN", "UK".
    public var code: String
    /// The engine this language asks for now.
    public var dictation: Bool

    public init(name: String, short: String, code: String, dictation: Bool) {
        self.name = name
        self.short = short
        self.code = code
        self.dictation = dictation
    }
}

public enum QCVoiceLanguageWords {
    public static let follow = "Follow keyboard"
    public static let header = "Voice language"
    public static let onThisMac = "On this Mac"
    public static let dictation = "macOS Dictation"
    public static let downloads = "downloads first"
    public static let installed = "installed"
    public static let more = "More…"
    public static let dictationLine = "Dictation speaks the language it is set to in System Settings."
    public static let openDictation = "Open Dictation settings…"

    /// The most letters the closed key shows ("Follow keyboard" and "Portuguese (BR)" are 15): the three engine keys take 279 pt of
    /// the line's 406 at the window's least width, and the key must fit in what is left.
    public static let keyLimit = 15

    /// The closed key's words: the name, cut with an ellipsis past `keyLimit` ("Norwegian Bokm…").
    public static func keyLabel(_ name: String) -> String {
        name.count <= keyLimit ? name : String(name.prefix(keyLimit - 1)) + "…"
    }

    /// The mic's two-letter code: the language's own code in capitals ("EN", "UK"; Cantonese's is three).
    public static func code(_ language: String) -> String {
        String(language.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "").uppercased()
    }

    /// The engine's words: "on this Mac" or "macOS Dictation".
    public static func engine(dictation: Bool) -> String { dictation ? "macOS Dictation" : "on this Mac" }

    /// The mic's tooltip at rest with a fixed language: "Voice: English (United Kingdom), on this Mac · ⌘D".
    public static func tooltip(_ shown: QCVoiceLanguageShown, key: String) -> String {
        "Voice: \(shown.name), \(engine(dictation: shown.dictation)) · \(key)"
    }

    /// The words under the field while it listens: "Listening · Ukrainian · macOS Dictation · ⌘D stops".
    public static func listening(_ shown: QCVoiceLanguageShown, key: String) -> String {
        "Listening · \(shown.name) · \(shown.dictation ? "macOS Dictation" : "On this Mac") · \(key) stops"
    }

    /// The quiet line when Dictation's own language (System Settings ▸ Keyboard ▸ Dictation) isn't the one chosen.
    public static func dictationSetTo(_ set: String, not chosen: String) -> String {
        "Dictation is set to \(set), not \(chosen)."
    }
}

/// The pop-up: a small key with the choice's name and a chevron; it opens the menu.
public struct QCVoiceLanguagePopUp<Key: View>: View {
    let shown: QCVoiceLanguageShown?
    let current: QCVoiceLanguage?
    let list: QCVoiceLanguageList
    /// The engine key chosen: with On this Mac the Dictation group is dimmed.
    let engine: QCVoiceInputChoice
    let look: QCVoiceInputLook
    let key: Key
    let pick: (QCVoiceLanguage?) -> Void
    let openDictation: () -> Void
    /// A picture of the page (a menu can't be drawn offscreen): the key alone, as it looks closed.
    let asPicture: Bool

    public init(shown: QCVoiceLanguageShown?, current: QCVoiceLanguage?, list: QCVoiceLanguageList, engine: QCVoiceInputChoice,
                look: QCVoiceInputLook, asPicture: Bool = false, @ViewBuilder key: () -> Key,
                pick: @escaping (QCVoiceLanguage?) -> Void, openDictation: @escaping () -> Void) {
        self.shown = shown
        self.current = current
        self.list = list
        self.engine = engine
        self.look = look
        self.asPicture = asPicture
        self.key = key()
        self.pick = pick
        self.openDictation = openDictation
    }

    /// The closed key: the choice's name and a chevron. The live pop-up and the page's picture are drawn with this one view, at
    /// its own size (`fixedSize`), so a picture shows what the live key takes. The name is cut at `QCVoiceLanguageWords.keyLimit`
    /// letters so the key stays on the engine line at the window's least width; the tooltip and the menu have it in full.
    private var closed: some View {
        HStack(spacing: 4) {
            Text(QCVoiceLanguageWords.keyLabel(shown?.short ?? QCVoiceLanguageWords.follow)).font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(look.legend)
            Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold)).foregroundStyle(look.trackLegend)
        }
        .padding(.horizontal, 6)
        .frame(height: 22)
        .background(key)
        .contentShape(Rectangle())
        .fixedSize()
    }

    private func isOn(_ id: String, _ group: QCVoiceLanguage.Group) -> Bool { current?.id == id && current?.group == group }

    private func isOnLanguage(_ language: QCVoiceLanguageOption, _ group: QCVoiceLanguage.Group) -> Bool {
        current?.group == group && current?.code == language.id
    }

    @ViewBuilder private func item(_ title: String, on: Bool, _ choice: QCVoiceLanguage?) -> some View {
        Toggle(title, isOn: Binding(get: { on }, set: { _ in pick(choice) }))
    }

    /// A language of On this Mac: one item when it has a region only, a sub-menu of its regions when it has several.
    @ViewBuilder private func macLanguage(_ language: QCVoiceLanguageOption) -> some View {
        if language.regions.count > 1 {
            Menu(language.name) {
                ForEach(language.regions) { r in
                    item(r.name + (r.installed ? "  ·  " + QCVoiceLanguageWords.installed : "  ·  " + QCVoiceLanguageWords.downloads),
                         on: isOn(r.id, .onThisMac), QCVoiceLanguage(id: r.id, group: .onThisMac))
                }
            }
        } else {
            let region = language.regions.first
            item(language.name + (region.map { $0.installed ? "" : "  ·  " + QCVoiceLanguageWords.downloads } ?? ""),
                 on: isOnLanguage(language, .onThisMac), QCVoiceLanguage(id: region?.id ?? language.id, group: .onThisMac))
        }
    }

    @ViewBuilder private func dictationLanguage(_ language: QCVoiceLanguageOption) -> some View {
        item(language.name, on: isOnLanguage(language, .dictation), QCVoiceLanguage(id: language.id, group: .dictation))
    }

    public var body: some View {
        let label = shown?.short ?? QCVoiceLanguageWords.follow
        if asPicture { closed } else { menu(label) }
    }

    private func menu(_ label: String) -> some View {
        Menu {
            Section(QCVoiceLanguageWords.header) { item(QCVoiceLanguageWords.follow, on: current == nil, nil) }
            if !list.onThisMac.isEmpty || !list.onThisMacMore.isEmpty {
                Section(QCVoiceLanguageWords.onThisMac) {
                    ForEach(list.onThisMac) { macLanguage($0) }
                    if !list.onThisMacMore.isEmpty {
                        Menu(QCVoiceLanguageWords.more) { ForEach(list.onThisMacMore) { macLanguage($0) } }
                    }
                }
            }
            if !list.dictation.isEmpty || !list.dictationMore.isEmpty {
                Section(QCVoiceLanguageWords.dictation) {
                    Group {
                        ForEach(list.dictation) { dictationLanguage($0) }
                        if !list.dictationMore.isEmpty {
                            Menu(QCVoiceLanguageWords.more) { ForEach(list.dictationMore) { dictationLanguage($0) } }
                        }
                    }
                    // (with On this Mac chosen the group is there, dimmed: its languages go to Dictation, which that engine
                    // key doesn't use)
                    .disabled(engine == .onThisMac)
                }
                Section {
                    Text(QCVoiceLanguageWords.dictationLine)
                    Button(QCVoiceLanguageWords.openDictation, action: openDictation)
                }
            }
        } label: {
            closed
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(shown.map { QCVoiceLanguageWords.tooltip($0, key: "⌘D") } ?? QCVoiceLanguageWords.header)
        .accessibilityLabel(QCVoiceLanguageWords.header)
        .accessibilityValue(label)
    }
}
