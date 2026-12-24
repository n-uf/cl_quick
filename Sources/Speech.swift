// Read aloud: the speaker button in a finished answer's footer reads that answer with the Mac's own voice
// (AVSpeechSynthesizer, on the device: nothing is sent anywhere, nothing is kept; the voice itself is the speech module's,
// Modules/cl_speech/Speak.swift). Claude's own voice is not available to an app that runs `claude -p`, so this is macOS's. One
// answer reads at a time: another's button, a click on the same one, hiding the panel, a new chat (or the answer going away or
// starting again) stops it. No animation: the button shows a stop glyph while it reads.
//
// This is the app's half: which answer is being read (what the button shows), the answer's plain text (QuickChatMarkdown.spoken),
// and the checks' silence. What speaks, and how, is a QCVoiceSpeaking from the module.

import cl_speech
import Combine
import Foundation
import quick_ui

final class QCSpeech: NSObject, ObservableObject {
    static let shared = QCSpeech()

    /// The turn being read (its button shows the stop glyph), nil when nothing is.
    @Published private(set) var reading: UUID?
    private var voice: QCVoiceSpeaking?
    /// Makes the voice that reads (made on the first reading; a different engine plugs in here).
    var makeVoice: () -> QCVoiceSpeaking = { QCAppleVoice() }

    /// The speaker button: reads this answer, or stops it when it is the one being read.
    func toggle(_ id: UUID, answer: String) {
        if reading == id { stop() } else { start(id, answer: answer) }
    }

    /// Reads an answer's plain text (QuickChatMarkdown.spoken), stopping what was being read. Nothing to read: nothing starts.
    /// (Checks never make a sound: QCQuiet.on keeps the state and skips the voice.)
    func start(_ id: UUID, answer: String) {
        stop()
        let text = QuickChatMarkdown.spoken(answer)
        guard !text.isEmpty else { return }
        reading = id
        guard !QCQuiet.on else { return }
        let v = voice ?? makeVoice()
        v.onEnd = { [weak self] in self?.reading = nil }
        voice = v
        v.speak(text)
    }

    /// Stops reading (no-op when nothing is).
    func stop() {
        voice?.stop()
        if reading != nil { reading = nil }
    }
}
