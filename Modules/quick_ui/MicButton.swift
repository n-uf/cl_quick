// The UI module (Modules/quick_ui): the mic button just left of Send, Send's size. It takes the state the app shows, the engine
// the next start would use and what a click does, nothing else: no model, no Dictation, no microphone.

import SwiftUI

/// What the mic button shows of voice input: `off`; `starting` (asked for, not listening yet); `on` (listening).
public enum QCMicState: Equatable { case off, starting, on }

/// The engine the next start would use (or the running one uses), as far as the button shows it.
public enum QCMicEngine: Equatable {
    /// SpeechTranscriber: the normal mic, no mark, no extra words.
    case transcriber
    /// macOS Dictation, the fallback: a tiny muted dot at the mic's lower-right corner, "Dictation (macOS)".
    case dictation
}

/// The mic button. At rest a soft `mic`; after a click, until listening starts, a still `mic` in a paler clay on a paler
/// warm fill ("Starting Dictation…": a click cancels); once it listens a `mic.fill` in Claude's clay on a warm fill, "Stop
/// dictation". With Dictation as the engine a 4 pt dot in the muted text colour (never the accent, never animated) sits at
/// the glyph's lower-right corner in every state, and the resting button's tooltip and VoiceOver label say "Dictation
/// (macOS)"; with SpeechTranscriber there is no mark and the words are the same as before. A control: a press never moves
/// the window.
public struct QCMicButton: View {
    let state: QCMicState
    let engine: QCMicEngine
    let language: QCVoiceLanguageShown?
    let holdToTalk: Bool
    let action: () -> Void
    @State private var hover = false

    /// `language`: the language fixed in Settings ▸ General ▸ Speech (its two-letter code at the lower right, the tooltip in full); nil with
    /// Follow keyboard, when the mic is as it always was. `holdToTalk`: the switch in Settings ▸ General ▸ Speech is on, the resting tooltip says so.
    public init(state: QCMicState, engine: QCMicEngine = .transcriber, language: QCVoiceLanguageShown? = nil, holdToTalk: Bool = false,
                action: @escaping () -> Void) {
        self.state = state
        self.engine = engine
        self.language = language
        self.holdToTalk = holdToTalk
        self.action = action
    }

    /// The words of the tooltip and of VoiceOver's label for a state and engine.
    public static func words(state: QCMicState, engine: QCMicEngine, language: QCVoiceLanguageShown? = nil, holdToTalk: Bool = false)
        -> (help: String, label: String) {
        let hold = holdToTalk ? " · hold to talk" : ""
        switch state {
        case .on: return ("Stop dictation (⌘D)", "Stop dictation")
        case .starting: return engine == .dictation ? ("Starting Dictation…", "Starting dictation") : ("Starting…", "Starting")
        case .off:
            if let language {
                return (QCVoiceLanguageWords.tooltip(language, key: "⌘D") + hold,
                        "Voice: \(language.name), \(QCVoiceLanguageWords.engine(dictation: language.dictation))")
            }
            return engine == .dictation ? ("Dictation (macOS) · ⌘D" + hold, "Dictation (macOS)") : ("Dictate (⌘D)" + hold, "Dictate")
        }
    }

    /// The mark's size, and how far its edge is from the button's lower-right corner.
    public static let markSize: CGFloat = 4
    public static let markInset = CGSize(width: 6, height: 5)

    public var body: some View {
        let on = state == .on, starting = state == .starting
        let words = Self.words(state: state, engine: engine, language: language, holdToTalk: holdToTalk)
        Button(action: action) {
            Image(systemName: on ? "mic.fill" : "mic").font(.system(size: 13, weight: .medium))
                .frame(width: QCSpace.row, height: QCSpace.row)
                .foregroundColor(on ? QCColor.accent : starting ? QCColor.accent.opacity(0.55) : hover ? QCColor.text : QCColor.muted)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(on ? QCColor.accent.opacity(0.18) : starting ? QCColor.accent.opacity(0.08) : hover ? QCColor.hover : .clear))
                .overlay(alignment: .bottomTrailing) {
                    if let language {
                        // a fixed language: its code, and after it the dot when that language goes to Dictation
                        HStack(spacing: 1.5) {
                            Text(language.code).font(.system(size: 6.5, weight: .bold)).foregroundColor(on ? QCColor.accent : QCColor.muted)
                            if engine == .dictation { Circle().fill(QCColor.muted).frame(width: Self.markSize - 1, height: Self.markSize - 1) }
                        }
                        .padding(.trailing, 4).padding(.bottom, 3)
                    } else if engine == .dictation {
                        Circle().fill(QCColor.muted).frame(width: Self.markSize, height: Self.markSize)
                            .padding(.trailing, Self.markInset.width).padding(.bottom, Self.markInset.height)
                    }
                }
                .qcControl()
        }
        .buttonStyle(.plain)
        .help(words.help)
        .onHover { hover = $0 }
        .accessibilityLabel(words.label)
    }
}
