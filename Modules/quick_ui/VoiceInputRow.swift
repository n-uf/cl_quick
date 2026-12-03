// The UI module (Modules/quick_ui): the Voice input row of Settings ▸ Chat. The row takes values and a control: the app passes the
// choice, the control it draws choices with (its KeySegments, like the other rows of that page), the colour of its quiet lines,
// and what it found out about this Mac. Nothing here reads a setting, a language or the microphone.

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

public enum QCVoiceInputWords {
    /// The one quiet line under the row, only when it matters: "On this Mac" is chosen and can't run here. It says so and that
    /// macOS Dictation is used (plain words, never how it works). Otherwise nil: the row is just the choices, as tall as the
    /// page's other choice rows (the page is held to a height, and a line that is always there doesn't fit).
    public static func note(_ choice: QCVoiceInputChoice, unavailable: QCVoiceInputUnavailable?) -> String? {
        guard choice == .onThisMac, let why = unavailable else { return nil }
        let reason: String
        switch why {
        case .oldMacOS: reason = "Needs macOS 26 or later."
        case .language(let name): reason = "Not available for \(name ?? "this language") on this Mac."
        case .thisMac: reason = "Not available on this Mac."
        case .microphone: reason = "cl_quick isn't allowed to use the microphone."
        }
        return reason + " Using macOS Dictation."
    }

    /// What a choice does, for its tooltip.
    public static func help(_ choice: QCVoiceInputChoice) -> String {
        switch choice {
        case .automatic: return "Turns your words into text on this Mac when it can; otherwise macOS Dictation does it."
        case .onThisMac: return "Turns your words into text on this Mac. A language that isn't ready yet is set up first."
        case .dictation: return "macOS Dictation types your words, as before."
        }
    }
}

/// The row's content: the choices (the page's own control, passed in) and, only when there is one, a quiet line under them.
public struct QCVoiceInputRow<Control: View>: View {
    let note: String?
    let noteColor: Color
    let help: String
    let control: Control

    public init(note: String?, noteColor: Color, help: String = "", @ViewBuilder control: () -> Control) {
        self.note = note
        self.noteColor = noteColor
        self.help = help
        self.control = control()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            control.help(help)
            if let note {
                Text(note).font(.system(size: 11)).foregroundStyle(noteColor).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
