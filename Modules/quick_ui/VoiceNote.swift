// The UI module (Modules/quick_ui): the quiet line of voice input inside the field box, between the text and the keys row. It names
// what the voice is doing in plain words, with a small coloured dot: "Listening · Ukrainian · macOS Dictation · ⌘D stops", while a
// key is held "Listening · let go to send · Esc cancels", then for a moment "Sent", "Cancelled. Nothing was sent." or "Heard nothing.
// Nothing was sent.". Values only.

import cl_ui
import SwiftUI

/// One run of a voice note's words.
public enum QCVoiceNotePiece: Equatable, Sendable {
    /// Plain words.
    case text(String)
    /// A key, drawn as a small key cap ("⌘D", "Esc").
    case key(String)
    /// The three small level bars after "Listening" (still: nothing moves).
    case bars
}

/// What the dot says: the voice listens, or a note is made (clay), something was sent (green), or a quiet remark (muted).
public enum QCVoiceNoteTone: Equatable, Sendable { case listening, notice, sent, quiet }

public struct QCVoiceNote: View {
    let tone: QCVoiceNoteTone
    let pieces: [QCVoiceNotePiece]

    public init(tone: QCVoiceNoteTone, pieces: [QCVoiceNotePiece]) {
        self.tone = tone
        self.pieces = pieces
    }

    public init(tone: QCVoiceNoteTone, text: String) { self.init(tone: tone, pieces: [.text(text)]) }

    /// "Listening · Ukrainian · macOS Dictation · ⌘D stops".
    public static func listening(language: String, engine: String, key: String) -> QCVoiceNote {
        QCVoiceNote(tone: .listening, pieces: [.text("Listening · \(language) · \(engine) ·"), .key(key), .text("stops")])
    }

    /// "Listening ▮▮▮ · let go to send · Esc cancels".
    public static func holding(esc: String = "Esc") -> QCVoiceNote {
        QCVoiceNote(tone: .listening, pieces: [.text("Listening"), .bars, .text("· let go to send ·"), .key(esc), .text("cancels")])
    }

    private var dot: Color {
        switch tone {
        case .listening, .notice: return QCColor.accent
        case .sent: return Color(nsColor: LevelInk.green)          // cl_ui's green, as every other note's dot
        case .quiet: return QCColor.muted
        }
    }

    /// The words as one accessibility line (the key caps and bars are drawn, the words are what VoiceOver reads).
    public var spoken: String {
        pieces.map { p -> String in
            switch p {
            case .text(let s): return s
            case .key(let k): return k
            case .bars: return ""
            }
        }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    public var body: some View {
        HStack(spacing: 5) {
            Circle().fill(dot).frame(width: 6, height: 6)
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, p in
                switch p {
                case .text(let s):
                    Text(s).font(.system(size: 11.5)).foregroundColor(QCColor.muted).lineLimit(1)
                case .key(let k):
                    Text(k).font(.system(size: 9.5, weight: .semibold)).foregroundColor(QCColor.soft)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(QCColor.hover))
                case .bars:
                    HStack(alignment: .bottom, spacing: 1.5) {
                        ForEach([4.0, 8.0, 6.0], id: \.self) { h in
                            RoundedRectangle(cornerRadius: 0.8).fill(QCColor.accent).frame(width: 2, height: h)
                        }
                    }
                    .frame(height: 9)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}
