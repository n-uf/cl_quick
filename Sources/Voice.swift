// Voice input: Apple's own on-device speech-to-text (SpeechAnalyzer's SpeechTranscriber, macOS 26+) beside today's macOS
// Dictation (Dictation.swift), which stays what it is and is the fallback.
//
// Each time the mic starts, the engine is chosen (QCVoice.choose), from facts about this Mac read through QCVoiceSystem (so
// the checks can play every case without a microphone, a speech model or a real keyboard layout):
//   - macOS 26+: the language is the current keyboard input source's, else the first preferred language;
//   - SpeechTranscriber supports that locale and its assets are installed: SpeechTranscriber (`.transcriber(locale)`);
//   - supported but not installed: Dictation this time, and the assets are asked for in the background (AssetInventory:
//     Apple's own, system-managed language assets; cl_quick never bundles or downloads a model itself), no waiting;
//   - an older macOS, an unsupported language (Russian, Ukrainian), no microphone permission, or the trial switch says so:
//     Dictation exactly as before (`.dictation(reason)`).
// The result is a value (QCVoiceEngine) the model keeps, so the mic button can show it (the mark on the mic for Dictation).
//
// The trial switch: the defaults key `voiceEngine` of this app, `auto` (default), `transcriber` or `dictation`:
//   defaults write local.n-uf.cl-quick voiceEngine dictation
// `transcriber` is `auto` that doesn't give up on missing assets: it installs them first and then starts (the button stays
// "starting" until they are in). Everything else that makes SpeechTranscriber impossible still ends in Dictation.
//
// The words arrive as marked (provisional) text at the caret, replaced in place by each newer volatile result, and a final
// result commits (QCVoiceInsert). Audio lives in memory only: AVAudioEngine buffers go straight to the analyzer; nothing is
// written to disk, and nothing is kept once it stops.

import AppKit
import AVFoundation
import Carbon.HIToolbox
import Foundation
import Speech
import quick_ui

// MARK: the engine as a value

/// Why Dictation is the engine (this time).
enum QCVoiceReason: Equatable {
    /// The trial switch says Dictation.
    case chosen
    /// macOS before 26: no SpeechTranscriber.
    case oldMacOS
    /// This Mac can't run SpeechTranscriber (SpeechTranscriber.isAvailable is false).
    case unavailable
    /// The language (a bare code: "ru") has no SpeechTranscriber model.
    case unsupportedLanguage(String)
    /// The language is supported but its assets aren't installed yet (their install was asked for).
    case assetsMissing(Locale)
    /// The microphone permission was refused (System Settings ▸ Privacy ▸ Microphone).
    case microphoneDenied
    /// SpeechTranscriber started and then failed; the text says how.
    case failed(String)
}

/// The engine a start uses (or would use), and why it isn't SpeechTranscriber.
enum QCVoiceEngine: Equatable {
    case transcriber(Locale)
    case dictation(QCVoiceReason)

    var isTranscriber: Bool { if case .transcriber = self { return true } else { return false } }
}

/// The trial switch: the `voiceEngine` defaults value.
enum QCVoiceMode: String {
    case auto, transcriber, dictation
    /// A defaults value (nil or anything unknown is `auto`).
    init(_ raw: String?) { self = QCVoiceMode(rawValue: (raw ?? "").trimmingCharacters(in: .whitespaces).lowercased()) ?? .auto }
}

extension QCVoiceEngine {
    /// What the mic button (quick_ui) is told: a mark for Dictation, none for SpeechTranscriber.
    var micEngine: QCMicEngine { isTranscriber ? .transcriber : .dictation }
}

enum QCMicAccess: Equatable { case granted, undetermined, denied }

extension QuickChat {
    /// The trial switch (`defaults write local.n-uf.cl-quick voiceEngine auto|transcriber|dictation`). The checks never read this
    /// Mac's defaults: with QCQuiet on it is Dictation, as before SpeechTranscriber, until a check sets its own.
    static var voiceMode: () -> QCVoiceMode = {
        QCQuiet.on ? .dictation : QCVoiceMode(UserDefaults.standard.string(forKey: "voiceEngine"))
    }
    /// What the engine choice asks the Mac (a check replaces it).
    static var voiceSystem = QCVoiceSystem.live
    /// A SpeechTranscriber run for a locale (`installFirst`: the trial switch's `transcriber`); nil where there is none. A check
    /// replaces it with a stand-in that never touches the microphone.
    static var voiceMake: (Locale, Bool) -> QCVoiceRecognizing? = { locale, installFirst in
        if #available(macOS 26, *) { return QCTranscriberRun(locale: locale, installFirst: installFirst) }
        return nil
    }
}

// MARK: what the choice asks the Mac

/// The facts the choice reads. The app's own is `.live`; a check passes its own, so no real keyboard, language, speech model or
/// permission is asked.
struct QCVoiceSystem {
    /// macOS 26 or later.
    var osSupported: () -> Bool
    /// SpeechTranscriber can run here at all.
    var available: () -> Bool
    /// The current keyboard input source's language ("en", "ru"), nil when it names none.
    var keyboardLanguage: () -> String?
    /// The preferred languages in order ("en-US", "ru-RU").
    var preferred: () -> [String]
    /// The supported locale equivalent to a wanted one; nil when SpeechTranscriber doesn't support the language.
    var supported: (Locale) async -> Locale?
    /// Whether a supported locale's assets are installed.
    var installed: (Locale) async -> Bool
    var mic: () -> QCMicAccess
    /// Asks for a locale's assets to be installed, in the background (returns at once).
    var install: (Locale) -> Void

    static let live = QCVoiceSystem(
        osSupported: { if #available(macOS 26, *) { return true } else { return false } },
        available: { if #available(macOS 26, *) { return SpeechTranscriber.isAvailable } else { return false } },
        keyboardLanguage: { QCVoice.keyboardLanguage() },
        preferred: { Locale.preferredLanguages },
        supported: { wanted in
            if #available(macOS 26, *) { return await SpeechTranscriber.supportedLocale(equivalentTo: wanted) }
            return nil
        },
        installed: { locale in
            if #available(macOS 26, *) { return await QCVoice.isInstalled(locale) }
            return false
        },
        mic: {
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: return .granted
            case .notDetermined: return .undetermined
            default: return .denied
            }
        },
        install: { locale in if #available(macOS 26, *) { QCVoice.installInBackground(locale) } })
}

enum QCVoice {
    /// The language of the current keyboard input source ("en", "ru"), nil when it names none. Main thread.
    static func keyboardLanguage() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else { return nil }
        return (Unmanaged<CFArray>.fromOpaque(raw).takeUnretainedValue() as? [String])?.first
    }

    /// "en" for "en-US", "en_US" and "en".
    static func languageCode(_ id: String) -> String {
        String(id.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "").lowercased()
    }

    /// The locale to ask for: the keyboard's language, else the first preferred language; when a preferred language is the same
    /// language (the keyboard says "en", the Mac prefers "en-GB") its region comes along. nil with neither.
    static func wanted(keyboard: String?, preferred: [String]) -> Locale? {
        guard let first = (keyboard.flatMap { $0.isEmpty ? nil : $0 }) ?? preferred.first else { return nil }
        let code = languageCode(first)
        if let same = preferred.first(where: { languageCode($0) == code }) { return Locale(identifier: same) }
        return Locale(identifier: first)
    }

    /// Whether two locales are the same one (BCP 47 identifiers: "en-US" and "en_US" are).
    static func same(_ a: Locale, _ b: Locale) -> Bool {
        a.identifier(.bcp47).lowercased() == b.identifier(.bcp47).lowercased()
    }

    /// The engine for this start. `install`: whether a supported locale with no assets asks for them (a preview of what the
    /// next start would use asks for nothing).
    static func choose(_ system: QCVoiceSystem, mode: QCVoiceMode, install: Bool = true) async -> QCVoiceEngine {
        if mode == .dictation { return .dictation(.chosen) }
        guard system.osSupported() else { return .dictation(.oldMacOS) }
        guard system.available() else { return .dictation(.unavailable) }
        guard let wanted = wanted(keyboard: system.keyboardLanguage(), preferred: system.preferred()) else {
            return .dictation(.unsupportedLanguage(""))
        }
        guard let locale = await system.supported(wanted) else {
            return .dictation(.unsupportedLanguage(languageCode(wanted.identifier)))
        }
        if system.mic() == .denied { return .dictation(.microphoneDenied) }
        if await system.installed(locale) { return .transcriber(locale) }
        if mode == .transcriber { return .transcriber(locale) }          // the run installs them first
        if install { system.install(locale) }
        return .dictation(.assetsMissing(locale))
    }

    // MARK: Apple's assets (macOS 26+)

    @available(macOS 26, *)
    static func isInstalled(_ locale: Locale) async -> Bool {
        await SpeechTranscriber.installedLocales.contains { same($0, locale) }
    }

    private static var installing = Set<String>()
    /// Asks AssetInventory to install the language's assets (Apple's own, system-managed), once at a time per locale. A
    /// failure is only that it isn't installed yet: the next start asks again.
    @available(macOS 26, *)
    static func installInBackground(_ locale: Locale) {
        let id = locale.identifier(.bcp47)
        guard !installing.contains(id) else { return }
        installing.insert(id)
        Task.detached(priority: .utility) {
            do {
                let module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
                if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                    try await request.downloadAndInstall()
                }
            } catch {}
            await MainActor.run { _ = installing.remove(id) }
        }
    }
}

// MARK: the words in the field

/// Where dictated words get their spaces.
enum QCVoiceText {
    /// The words as they go in beside what is before and after them: no whitespace of their own at either end, one space
    /// where a word would otherwise touch the text (or a picture chip) next to it. Nothing for no words.
    static func spaced(_ text: String, before: unichar?, after: unichar?) -> String {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = words.utf16.first, let last = words.utf16.last else { return "" }
        var s = words
        if let b = before, gap(left: b, right: first) { s = " " + s }
        if let a = after, gap(left: last, right: a) { s += " " }
        return s
    }

    static func gap(left: unichar, right: unichar) -> Bool {
        if space(left) || space(right) { return false }
        if closing.contains(right) || opening.contains(left) { return false }
        if unspaced(left) || unspaced(right) { return false }
        return true
    }
    private static let closing = Set(".,!?;:)]}”’»…".utf16)
    private static let opening = Set("([{“‘«".utf16)
    private static func space(_ u: unichar) -> Bool {
        guard let s = Unicode.Scalar(u) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(s)
    }
    /// Scripts written without spaces between words (Chinese, Japanese, Thai).
    private static func unspaced(_ u: unichar) -> Bool {
        (0x3000...0x30FF).contains(u) || (0x3400...0x9FFF).contains(u) || (0xF900...0xFAFF).contains(u) || (0x0E00...0x0E7F).contains(u)
            || (0xFF00...0xFFEF).contains(u)
    }
}

/// The field's words from the voice: volatile results as marked (provisional) text at the caret, each replacing the one before
/// in place, a final result committing, stopping leaving no provisional text. The text view's own marked-text machinery does
/// the placing, so text after the caret and picture chips (attachments in the storage, U+FDD0 characters in the model) stay
/// where they are.
enum QCVoiceInsert {
    private static let notFound = NSRange(location: NSNotFound, length: 0)

    /// What the next words replace: the provisional text, else the selection.
    private static func slot(_ tv: NSTextView) -> NSRange { tv.hasMarkedText() ? tv.markedRange() : tv.selectedRange() }

    private static func shaped(_ text: String, in tv: NSTextView) -> String {
        let r = slot(tv), all = tv.string as NSString
        let before: unichar? = r.location > 0 && r.location <= all.length ? all.character(at: r.location - 1) : nil
        let end = NSMaxRange(r)
        let after: unichar? = end < all.length ? all.character(at: end) : nil
        return QCVoiceText.spaced(text, before: before, after: after)
    }

    /// A volatile (partial) result: shown at the caret as provisional text, replacing the earlier one.
    static func volatile(_ text: String, in tv: NSTextView) {
        let shown = shaped(text, in: tv)
        guard !shown.isEmpty else { clear(in: tv); return }
        tv.setMarkedText(shown, selectedRange: NSRange(location: (shown as NSString).length, length: 0), replacementRange: notFound)
        tv.scrollRangeToVisible(tv.selectedRange())
    }

    /// A final result: the provisional text (if any) becomes these words, committed; the caret ends after them.
    static func commit(_ text: String, in tv: NSTextView) {
        let shown = shaped(text, in: tv)
        guard !shown.isEmpty else { clear(in: tv); return }
        tv.insertText(shown, replacementRange: notFound)
        tv.scrollRangeToVisible(tv.selectedRange())
    }

    /// Voice input ended: the provisional text stays as words (committed), nothing is left marked.
    static func finish(in tv: NSTextView) {
        if tv.hasMarkedText() { tv.unmarkText() }
    }

    /// The provisional text goes, nothing else.
    static func clear(in tv: NSTextView) {
        guard tv.hasMarkedText() else { return }
        tv.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: notFound)
        tv.unmarkText()
    }
}

// MARK: a run of SpeechTranscriber

enum QCVoiceFailure: Error, Equatable {
    case microphoneDenied
    case noAudioFormat
    case deviceChanged
    case other(String)
    var words: String {
        switch self {
        case .microphoneDenied: return "microphone not allowed"
        case .noAudioFormat: return "no audio format"
        case .deviceChanged: return "the audio device changed"
        case .other(let s): return s
        }
    }
}

/// One listening run. Every callback is on the main thread; after `stop()` none comes. A check's stand-in implements it too.
protocol QCVoiceRecognizing: AnyObject {
    var onRunning: (() -> Void)? { get set }
    var onVolatile: ((String) -> Void)? { get set }
    var onFinal: ((String) -> Void)? { get set }
    var onFail: ((QCVoiceFailure) -> Void)? { get set }
    func start()
    func stop()
}

/// SpeechTranscriber on the microphone: AVAudioEngine's input, converted to the analyzer's best format, into a SpeechAnalyzer
/// with the progressive transcription preset (volatile results on), on this Mac. The buffers go from the audio thread to the
/// analyzer and nowhere else: no file, no copy kept.
@available(macOS 26, *)
final class QCTranscriberRun: QCVoiceRecognizing, @unchecked Sendable {
    var onRunning: (() -> Void)?
    var onVolatile: ((String) -> Void)?
    var onFinal: ((String) -> Void)?
    var onFail: ((QCVoiceFailure) -> Void)?

    private let locale: Locale
    private let installFirst: Bool
    private let lock = NSLock()
    private var ended = false
    private var task: Task<Void, Never>?
    private var resultsTask: Task<Void, Never>?
    private var analyzer: SpeechAnalyzer?
    private var audio: AVAudioEngine?
    private var feed: AsyncStream<AnalyzerInput>.Continuation?
    private var reserved = false
    private var watch: NSObjectProtocol?

    /// `installFirst`: the assets are installed first when they aren't (the trial switch's `transcriber`).
    init(locale: Locale, installFirst: Bool) { self.locale = locale; self.installFirst = installFirst }

    private var isEnded: Bool { lock.lock(); defer { lock.unlock() }; return ended }

    func start() {
        task = Task { [weak self] in
            guard let self else { return }
            do { try await self.run() }
            catch is CancellationError {}
            catch let f as QCVoiceFailure { self.fail(f) }
            catch { self.fail(.other(error.localizedDescription)) }
        }
    }

    func stop() {
        lock.lock(); let was = ended; ended = true; lock.unlock()
        guard !was else { return }
        task?.cancel()
        Task { [self] in await teardown() }
    }

    private func deliver(_ body: @escaping () -> Void) {
        DispatchQueue.main.async { [weak self] in if self?.isEnded == false { body() } }
    }

    private func fail(_ f: QCVoiceFailure) {
        deliver { [weak self] in self?.onFail?(f) }
    }

    private func run() async throws {
        guard await Self.microphoneAllowed() else { throw QCVoiceFailure.microphoneDenied }
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        if installFirst, let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        if isEnded { return }
        try await AssetInventory.reserve(locale: locale)
        reserved = true
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw QCVoiceFailure.noAudioFormat }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        let (inputs, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
        self.feed = feed
        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    let final = result.isFinal
                    self?.deliver { [weak self] in if final { self?.onFinal?(text) } else { self?.onVolatile?(text) } }
                }
            } catch is CancellationError {} catch { self?.fail(.other(error.localizedDescription)) }
        }
        try await analyzer.start(inputSequence: inputs)
        if isEnded { await teardown(); return }
        try startAudio(format: format, feed: feed)
        deliver { [weak self] in self?.onRunning?() }
    }

    private func startAudio(format: AVAudioFormat, feed: AsyncStream<AnalyzerInput>.Continuation) throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: inFormat, block: Self.tap(from: inFormat, to: format, feed: feed))
        audio = engine
        watch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.fail(.deviceChanged)
        }
        engine.prepare()
        try engine.start()
    }

    /// The tap's block, made outside any actor (it runs on the audio thread): converts a buffer to the analyzer's format and feeds it.
    private static func tap(from inFormat: AVAudioFormat, to format: AVAudioFormat, feed: AsyncStream<AnalyzerInput>.Continuation)
        -> @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void {
        let converter = inFormat == format ? nil : AVAudioConverter(from: inFormat, to: format)
        return { buffer, _ in
            guard let converter else { feed.yield(AnalyzerInput(buffer: buffer)); return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / inFormat.sampleRate) + 1024
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            var given = false
            var error: NSError?
            converter.convert(to: out, error: &error) { _, status in
                if given { status.pointee = .noDataNow; return nil }
                given = true
                status.pointee = .haveData
                return buffer
            }
            if error == nil, out.frameLength > 0 { feed.yield(AnalyzerInput(buffer: out)) }
        }
    }

    /// Everything the run holds, let go: the engine and its tap, the feed, the analyzer, the locale's reservation. Safe to
    /// call twice.
    private func teardown() async {
        if let w = watch { NotificationCenter.default.removeObserver(w); watch = nil }
        if let engine = audio { engine.inputNode.removeTap(onBus: 0); engine.stop(); audio = nil }
        feed?.finish(); feed = nil
        resultsTask?.cancel(); resultsTask = nil
        if let a = analyzer { analyzer = nil; await a.cancelAndFinishNow() }
        if reserved { reserved = false; await AssetInventory.release(reservedLocale: locale) }
    }

    private static func microphoneAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }
}
