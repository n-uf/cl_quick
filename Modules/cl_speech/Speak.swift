// Speak (the speech module, Modules/cl_speech): text to speech. A QCVoiceSpeaking reads one text aloud at a time; today's is the
// Mac's own voice (QCAppleVoice: AVSpeechSynthesizer, on the device: nothing is sent anywhere, nothing is kept). Claude's own voice
// is not available to an app that runs `claude -p`, so this is macOS's. Which answer is being read, and what the speaker button
// shows, is the app's (Sources/Speech.swift): another's button, a click on the same one, hiding the panel, a new chat or the
// answer going away all end up as `stop()`.

import AVFoundation
import Foundation
import NaturalLanguage

/// One voice that reads a text aloud, one text at a time. A check's stand-in implements it too.
@preconcurrency @MainActor public protocol QCVoiceSpeaking: AnyObject {
    /// Called on the main thread when a reading ends on its own (it finished, or the system cancelled it); not after `stop()`.
    var onEnd: (() -> Void)? { get set }
    /// Reads the text, stopping what was being read. Nothing to read: nothing starts.
    func speak(_ text: String)
    /// Stops reading at once (no-op when nothing is read); `onEnd` does not follow.
    func stop()
}

/// The Mac's own voice (AVSpeechSynthesizer): the best installed voice for the text's language.
@preconcurrency @MainActor public final class QCAppleVoice: NSObject, QCVoiceSpeaking, AVSpeechSynthesizerDelegate {
    public var onEnd: (() -> Void)?
    private var synth: AVSpeechSynthesizer?
    private var utterance: AVSpeechUtterance?

    public override init() { super.init() }

    public func speak(_ text: String) {
        stop()
        guard !text.isEmpty else { return }
        let u = AVSpeechUtterance(string: text)
        u.voice = Self.voice(for: text)
        utterance = u
        let s = synth ?? AVSpeechSynthesizer()
        s.delegate = self
        synth = s
        s.speak(u)
    }

    public func stop() {
        utterance = nil                    // so the synthesizer's "cancelled" is not taken for the end of a later one
        synth?.stopSpeaking(at: .immediate)
    }

    /// The utterance ended on its own.
    public nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { ended(ObjectIdentifier(u)) }
    /// The system cancelled it (not our own stop, which has let go of the utterance first).
    public nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { ended(ObjectIdentifier(u)) }

    /// (On whichever thread the synthesizer says it. The one being read is held here, so no other can have its identifier.)
    private nonisolated func ended(_ u: ObjectIdentifier) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let mine = self.utterance, ObjectIdentifier(mine) == u else { return }
            self.utterance = nil
            self.onEnd?()
        }
    }

    /// The voice for a text: the best one installed for its language (the Mac's own language when it can't be told).
    /// Premium first, then Enhanced (the natural Siri voices among them), so a downloaded Premium voice wins by itself;
    /// with only the compact ones installed, as before: nil (the voice chosen in Spoken Content) for the Mac's own
    /// language, the system's default voice for another. No text: nil.
    static func voice(for text: String) -> AVSpeechSynthesisVoice? {
        guard !text.isEmpty else { return nil }
        let mine = AVSpeechSynthesisVoice.currentLanguageCode()                       // "en-US"
        let r = NLLanguageRecognizer()
        r.processString(String(text.prefix(2000)))
        var code = mine.split(separator: "-").first.map(String.init) ?? mine
        if let lang = r.dominantLanguage, lang != .undetermined, (r.languageHypotheses(withMaximum: 1)[lang] ?? 0) >= 0.6 {
            code = lang.rawValue.split(separator: "-").first.map(String.init) ?? lang.rawValue   // "zh-Hans" → "zh"
        }
        let own = mine == code || mine.hasPrefix(code + "-")
        // the system's voice for the language (for the Mac's own one, the voice chosen in Spoken Content) wins a tie
        let system = AVSpeechSynthesisVoice(language: own ? mine : code)
        if let best = best(code, region: own ? mine : system?.language, preferred: system?.identifier) { return best }
        return own ? nil : AVSpeechSynthesisVoice(language: code)
    }

    /// The best Premium or Enhanced voice installed for a language ("en"), nil when there is none: higher quality first, then
    /// the system's own pick (`preferred`) at the same quality, then the preferred region ("en-US"), then by identifier so the
    /// pick is stable. Novelty and Personal voices are never picked.
    static func best(_ code: String, region: String?, preferred: String? = nil,
                     among voices: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices()) -> AVSpeechSynthesisVoice? {
        func rank(_ q: AVSpeechSynthesisVoiceQuality) -> Int { q == .premium ? 2 : q == .enhanced ? 1 : 0 }
        return voices
            .filter { ($0.language == code || $0.language.hasPrefix(code + "-")) && rank($0.quality) > 0 && plain($0) }
            .min { a, b in
                if rank(a.quality) != rank(b.quality) { return rank(a.quality) > rank(b.quality) }
                let ap = a.identifier == preferred, bp = b.identifier == preferred
                if ap != bp { return ap }
                let ar = a.language == region, br = b.language == region
                if ar != br { return ar }
                return a.identifier < b.identifier
            }
    }

    /// Not a novelty or Personal voice (macOS 14 tells; on 13 neither kind exists).
    private static func plain(_ v: AVSpeechSynthesisVoice) -> Bool {
        if #available(macOS 14.0, *) { return !v.voiceTraits.contains(.isNoveltyVoice) && !v.voiceTraits.contains(.isPersonalVoice) }
        return true
    }
}
