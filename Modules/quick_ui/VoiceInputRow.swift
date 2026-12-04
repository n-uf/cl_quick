// The UI module (Modules/quick_ui): the Voice input row of Settings ▸ Chat. The row takes values and closures: the choice, what
// the app found out about this Mac (which choices can work, and why one can't), the look of the page's own segmented control
// (its colours and the two shapes it draws its track and its raised key with), what to do on a pick and what to do on the
// "Open … Settings" link. Nothing here reads a setting, a language, the microphone or a system preference.
//
// The row is the three choices, a choice that can't work for a lasting reason shown dimmed and not selectable (a language that
// isn't supported only shows its reason: the choice stays pickable), and under them one quiet note (at most two short lines,
// the page is held to a height): the chosen choice's own words, what it does and when to choose it. Only these replace them:
// Automatic when it uses the other one because of a reason (the reason and what it uses), a chosen choice that can't work (why,
// and what is used instead), and both out (nothing works), each with a small link to the setting that fixes it. Every
// segment's tooltip is its own words, or its reason.

import SwiftUI

/// What the Voice input row offers, in the words the person sees. Saved by the app with its other settings (these raw values
/// are what the file holds).
public enum QCVoiceInputChoice: String, CaseIterable, Codable, Sendable {
    /// The default: turns words into text on this Mac when it can, else macOS Dictation.
    case automatic
    /// On this Mac, installing the language if it is missing.
    case onThisMac
    /// macOS Dictation, as before.
    case dictation

    public var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .onThisMac: return "On this Mac"
        case .dictation: return "macOS Dictation"
        }
    }
}

/// Why "On this Mac" can't work for now.
public enum QCVoiceInputUnavailable: Equatable, Sendable {
    /// macOS before 26.
    case oldMacOS
    /// The language isn't supported; its name in English ("Russian"), nil when none is known.
    case language(String?)
    /// This Mac can't do it.
    case thisMac
    /// The microphone isn't allowed for cl_quick.
    case microphone
}

/// Why macOS Dictation can't work for now.
public enum QCDictationUnavailable: Equatable, Sendable {
    /// Turned off in System Settings ▸ Keyboard ▸ Dictation.
    case off
    /// Turned off by the Mac's administrator.
    case blocked
}

/// What the app found out about this Mac, looked at without starting anything (no recording, no download, no question).
public struct QCVoiceInputAvailability: Equatable, Sendable {
    /// nil: "On this Mac" can run.
    public var onThisMac: QCVoiceInputUnavailable?
    /// nil: macOS Dictation can run.
    public var dictation: QCDictationUnavailable?
    /// "On this Mac" can run once the language is downloaded from Apple (it does that by itself the first time).
    public var needsDownload: Bool

    public init(onThisMac: QCVoiceInputUnavailable? = nil, dictation: QCDictationUnavailable? = nil, needsDownload: Bool = false) {
        self.onThisMac = onThisMac
        self.dictation = dictation
        self.needsDownload = needsDownload
    }
}

/// The system setting that fixes an unavailable choice, for the quiet line's small link.
public enum QCVoiceInputFix: Equatable, Sendable {
    case keyboard
    case microphone
    /// System Settings ▸ Keyboard ▸ Dictation, where Dictation's own language is set.
    case dictation

    public var title: String {
        switch self {
        case .keyboard: return "Open Keyboard Settings"
        case .microphone: return "Open Microphone Settings"
        case .dictation: return "Open Dictation Settings"
        }
    }
}

/// A quiet line under the choices: its words and, when a system setting fixes it, the link at its end.
public struct QCVoiceInputLine: Equatable, Sendable {
    public let text: String
    public let fix: QCVoiceInputFix?

    public init(text: String, fix: QCVoiceInputFix?) {
        self.text = text
        self.fix = fix
    }
}

public enum QCVoiceInputWords {
    /// What a choice does and when to choose it, in plain words (the line under the row while it is chosen, and its tooltip):
    /// at most two short lines. What each says is true of the code: On this Mac is SpeechTranscriber, Apple's on-device
    /// recognizer (the voice never leaves the Mac; its languages are fewer than Dictation's: Russian and Ukrainian are not
    /// among them); macOS Dictation is the system's own, and Apple's Keyboard page says whether a language's voice input
    /// is processed on the device depends on the language and the Keyboard setting.
    public static func description(_ choice: QCVoiceInputChoice, needsDownload: Bool = false) -> String {
        switch choice {
        case .automatic: return "Picks for you: on-device recognition when your language supports it, otherwise macOS Dictation."
        case .onThisMac:
            return needsDownload
                ? "Apple's recognizer runs on this Mac only; your voice never leaves it. Your language is downloaded from Apple first."
                : "Apple's recognizer runs on this Mac only; your voice never leaves it. Choose it for privacy; supports fewer languages."
        case .dictation:
            return "Same as the Dictation key. Use it for languages On this Mac doesn't support. Depending on settings, macOS may send your voice to Apple."
        }
    }

    /// Why a choice can't work here, as a sentence ("On this Mac isn't available for Russian."); nil when it can. Automatic
    /// always can.
    public static func reason(_ choice: QCVoiceInputChoice, _ a: QCVoiceInputAvailability) -> String? {
        switch choice {
        case .automatic: return nil
        case .onThisMac:
            switch a.onThisMac {
            case nil: return nil
            case .oldMacOS?: return "On this Mac needs macOS 26 or later."
            case .language(let name)?: return "On this Mac isn't available for \(name ?? "this language")."
            case .thisMac?: return "Not supported on this Mac."
            case .microphone?: return "cl_quick can't use the microphone."
            }
        case .dictation:
            switch a.dictation {
            case nil: return nil
            case .off?: return "macOS Dictation is turned off."
            case .blocked?: return "macOS Dictation is turned off by your administrator."
            }
        }
    }

    /// The system setting that would fix a choice, if one does.
    public static func fix(_ choice: QCVoiceInputChoice, _ a: QCVoiceInputAvailability) -> QCVoiceInputFix? {
        switch choice {
        case .automatic: return nil
        case .onThisMac: return a.onThisMac == .microphone ? .microphone : nil
        case .dictation: return a.dictation == .off ? .keyboard : nil
        }
    }

    /// What the app really starts when this choice is chosen: the choice itself, else the other one that works; nil when
    /// neither does. (Automatic is On this Mac when it can run now, else Dictation.)
    public static func used(_ choice: QCVoiceInputChoice, _ a: QCVoiceInputAvailability) -> QCVoiceInputChoice? {
        let mac = a.onThisMac == nil, dictation = a.dictation == nil
        switch choice {
        case .automatic: return mac && !a.needsDownload ? .onThisMac : dictation ? .dictation : mac ? .onThisMac : nil
        case .onThisMac: return mac ? .onThisMac : dictation ? .dictation : nil
        case .dictation: return dictation ? .dictation : mac ? .onThisMac : nil
        }
    }

    /// A reason said in a line that doesn't name the choice first (Automatic's "… Using macOS Dictation."): the short "Not
    /// supported on this Mac." would read as being about the Mac, so On this Mac is named. The short sentence stays for the
    /// tooltip and for On this Mac's own line.
    static func named(_ choice: QCVoiceInputChoice, _ a: QCVoiceInputAvailability) -> String? {
        choice == .onThisMac && a.onThisMac == .thisMac ? "On this Mac isn't supported here." : reason(choice, a)
    }

    /// Whether a choice can't be picked: it can't work for a lasting reason (an older macOS, a Mac that doesn't support it, a
    /// refused microphone; Dictation turned off or forbidden). A language that isn't supported is no such reason: the
    /// keyboard may change before the next press, which looks at the language again, so On this Mac stays pickable then.
    public static func blocked(_ choice: QCVoiceInputChoice, _ a: QCVoiceInputAvailability) -> Bool {
        switch choice {
        case .automatic: return false
        case .onThisMac:
            switch a.onThisMac {
            case .oldMacOS?, .thisMac?, .microphone?: return true
            case .language?, nil: return false
            }
        case .dictation: return a.dictation != nil
        }
    }

    /// The quiet line under the row (what the page's height is held to: at most two short lines of text). The chosen choice's
    /// own words (what it does and when to choose it), kept visible; only these replace them: Automatic when it uses the other
    /// one because of a reason (the reason and what Automatic uses), a chosen choice that can't work (why, and what is used
    /// instead), and both out (nothing works, and why). The small link goes where a system setting fixes it. The reason of a
    /// choice that isn't chosen is in its own segment's tooltip.
    public static func line(_ choice: QCVoiceInputChoice, _ a: QCVoiceInputAvailability, languageNote: String? = nil) -> QCVoiceInputLine {
        let mac = reason(.onThisMac, a), dictation = reason(.dictation, a)
        if let mac, let dictation {
            // the reason that the link fixes, so the line names what the link opens (the microphone, or Dictation)
            let micLink = fix(.dictation, a) == nil && fix(.onThisMac, a) != nil
            return QCVoiceInputLine(text: "Nothing works right now. \(micLink ? (named(.onThisMac, a) ?? mac) : dictation)", fix: fix(.dictation, a) ?? fix(.onThisMac, a))
        }
        // The fixed language ends in Dictation (its own pick, or On this Mac can't have it) and Dictation speaks another language:
        // said instead of what the choice does or why (the page's height is held: with the reason added it would be three lines at
        // the window's least width; the reason is in the engine key's tooltip, and the pop-up shows the language)
        // (a refused microphone is the more urgent word, with its own link: the language note is secondary then)
        if let note = languageNote, a.onThisMac != .microphone { return QCVoiceInputLine(text: note, fix: .dictation) }
        if let why = reason(choice, a) {
            let instead = used(choice, a).map { " Using \($0.title) instead." } ?? ""
            return QCVoiceInputLine(text: why + instead, fix: fix(choice, a))
        }
        if choice == .automatic, let other = [QCVoiceInputChoice.onThisMac, .dictation].first(where: { reason($0, a) != nil }),
           let why = named(other, a) {
            return QCVoiceInputLine(text: why + (used(choice, a).map { " Using \($0.title)." } ?? ""), fix: fix(other, a))
        }
        if choice == .automatic, a.needsDownload {
            return QCVoiceInputLine(text: "Your language isn't set up on this Mac yet: macOS Dictation is used until it is.", fix: nil)
        }
        return QCVoiceInputLine(text: description(choice, needsDownload: a.needsDownload), fix: nil)
    }

    /// A segment's tooltip: the line it has while chosen, or why it can't be picked.
    public static func help(_ choice: QCVoiceInputChoice, _ a: QCVoiceInputAvailability) -> String {
        reason(choice, a) ?? description(choice, needsDownload: a.needsDownload)
    }
}

/// The colours the page's own segmented control uses (the page's face, passed in).
public struct QCVoiceInputLook {
    /// The chosen word, a quiet word, the chosen word's engraving (colour and offset), the quiet lines, the link.
    public var legend: Color
    public var trackLegend: Color
    public var legendShadow: Color
    public var legendShadowY: CGFloat
    public var note: Color
    public var link: Color

    public init(legend: Color, trackLegend: Color, legendShadow: Color, legendShadowY: CGFloat, note: Color, link: Color) {
        self.legend = legend
        self.trackLegend = trackLegend
        self.legendShadow = legendShadow
        self.legendShadowY = legendShadowY
        self.note = note
        self.link = link
    }
}

/// The three choices as the page's segmented control draws them (same size, track and raised key), but a choice that can't
/// work for a lasting reason (QCVoiceInputWords.blocked) is dimmed and takes no press. The track and the key are shapes the
/// app passes in.
struct QCVoiceInputPicker<Track: View, Key: View>: View {
    let choice: QCVoiceInputChoice
    let availability: QCVoiceInputAvailability
    let look: QCVoiceInputLook
    let track: Track
    let key: Key
    let pick: (QCVoiceInputChoice) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(QCVoiceInputChoice.allCases, id: \.self) { c in
                let on = c == choice
                let off = QCVoiceInputWords.blocked(c, availability)
                // (not `.disabled`: a disabled button may show no tooltip, and the tooltip is where the reason is)
                Button { if !off { pick(c) } } label: {
                    Text(c.title)
                        .font(.system(size: 11.5, weight: .semibold)).lineLimit(1).fixedSize()
                        .foregroundStyle(on ? look.legend : look.trackLegend)
                        .shadow(color: on ? look.legendShadow : .clear, radius: 0, y: look.legendShadowY)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background { if on { key } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(off ? 0.4 : 1)
                .help(QCVoiceInputWords.help(c, availability))
                .accessibilityHint(QCVoiceInputWords.help(c, availability))
                .accessibilityAddTraits(on ? .isSelected : [])
                // (a choice that can't be picked is not a button for VoiceOver, and says so)
                .accessibilityRemoveTraits(off ? .isButton : [])
                .accessibilityValue(off ? "unavailable" : "")
            }
        }
        .padding(3)
        .background(track)
        .fixedSize()
    }
}

/// A small link-key at the end of a quiet line: the words underlined, brighter under the pointer.
struct QCVoiceInputLink: View {
    let title: String
    let color: Color
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 11)).underline().foregroundStyle(color).opacity(hover ? 1 : 0.8)
                .lineLimit(1).fixedSize()
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// The fixed voice language the row offers beside the engine keys: what the pop-up shows and does, and Dictation's own-language
/// note when it differs. nil in the row: no pop-up (a picture, a Mac with nothing to list).
public struct QCVoiceInputLanguage {
    public var shown: QCVoiceLanguageShown?
    public var current: QCVoiceLanguage?
    public var list: QCVoiceLanguageList
    /// "Dictation is set to English (UK), not Ukrainian." when Dictation speaks another language than the one chosen.
    public var note: String?
    public var pick: (QCVoiceLanguage?) -> Void
    public var openDictation: () -> Void
    /// A picture of the page: the pop-up is drawn closed (a menu can't be drawn offscreen).
    public var asPicture: Bool

    public init(shown: QCVoiceLanguageShown?, current: QCVoiceLanguage?, list: QCVoiceLanguageList, note: String?, asPicture: Bool = false,
                pick: @escaping (QCVoiceLanguage?) -> Void, openDictation: @escaping () -> Void) {
        self.shown = shown
        self.current = current
        self.list = list
        self.note = note
        self.asPicture = asPicture
        self.pick = pick
        self.openDictation = openDictation
    }
}

/// The row's content: the choices with the language pop-up at their right, then the quiet line or two.
public struct QCVoiceInputRow<Track: View, Key: View>: View {
    let choice: QCVoiceInputChoice
    let availability: QCVoiceInputAvailability
    let look: QCVoiceInputLook
    let track: Track
    let key: Key
    let language: QCVoiceInputLanguage?
    let pick: (QCVoiceInputChoice) -> Void
    let open: (QCVoiceInputFix) -> Void

    public init(choice: QCVoiceInputChoice, availability: QCVoiceInputAvailability, look: QCVoiceInputLook,
                language: QCVoiceInputLanguage? = nil,
                @ViewBuilder track: () -> Track, @ViewBuilder key: () -> Key,
                pick: @escaping (QCVoiceInputChoice) -> Void, open: @escaping (QCVoiceInputFix) -> Void) {
        self.choice = choice
        self.availability = availability
        self.look = look
        self.language = language
        self.track = track()
        self.key = key()
        self.pick = pick
        self.open = open
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            // the keys and the language pop-up on one line: the row stays one line high
            HStack(spacing: 8) {
                QCVoiceInputPicker(choice: choice, availability: availability, look: look, track: track, key: key, pick: pick)
                if let l = language {
                    QCVoiceLanguagePopUp(shown: l.shown, current: l.current, list: l.list, engine: choice, look: look, asPicture: l.asPicture,
                                         key: { key }, pick: l.pick, openDictation: l.openDictation)
                }
            }
            .padding(.bottom, 2)
            let line = QCVoiceInputWords.line(choice, availability, languageNote: language?.note)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(line.text).font(.system(size: 11)).foregroundStyle(look.note).fixedSize(horizontal: false, vertical: true)
                if let fix = line.fix { QCVoiceInputLink(title: fix.title, color: look.link) { open(fix) } }
            }
        }
    }
}
