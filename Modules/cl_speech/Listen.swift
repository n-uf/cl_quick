// Listen (the speech module, Modules/cl_speech): Apple's own on-device speech-to-text (SpeechAnalyzer's SpeechTranscriber, macOS
// 26+) beside today's macOS Dictation (Dictation.swift here, and the app's Sources/Dictation.swift, which starts and stops it in
// the chat's field), which stays what it is and is the fallback.
//
// Each time the mic starts, the engine is chosen (QCVoice.choose), from facts about this Mac read through QCVoiceSystem (so
// the checks can play every case without a microphone, a speech model or a real keyboard layout):
//   - macOS 26+: the language is the current keyboard input source's, else the first preferred language;
//   - SpeechTranscriber supports that locale and its assets are installed: SpeechTranscriber (`.transcriber(locale)`);
//   - supported but not installed: Dictation this time, and the assets are asked for in the background (AssetInventory:
//     Apple's own, system-managed language assets; cl_quick never bundles or downloads a model itself), no waiting;
//   - an older macOS, an unsupported language (Russian, Ukrainian), no microphone permission, or the Voice input setting says so:
//     Dictation exactly as before (`.dictation(reason)`).
// The result is a value (QCVoiceEngine) the model keeps, so the mic button can show it (the mark on the mic for Dictation).
//
// Which engine is wanted (QCVoiceMode: Automatic, On this Mac, macOS Dictation) and which language is fixed are the app's to
// say (it reads the Voice input setting; this module reads none). `transcriber` is `auto` that doesn't give up on missing
// assets: it installs them first and then starts (the button stays "starting" until they are in). Everything else that makes
// SpeechTranscriber impossible (an older macOS, a language it doesn't support, a refused microphone) still ends in Dictation.
//
// Audio lives in memory only: AVAudioEngine buffers go straight to the analyzer (QCTranscriberRun, below); nothing is written to
// disk, and nothing is kept once it stops.

import AVFoundation
import Foundation
import Speech

// MARK: the engine as a value

/// Why Dictation is the engine (this time).
public enum QCVoiceReason: Equatable {
    /// The Voice input setting says macOS Dictation.
    case chosen
    /// The voice language was picked from the macOS Dictation group of Settings ▸ General ▸ Speech (a bare code: "uk"), and the engine is
    /// Automatic: that language is Dictation's.
    case fixedLanguage(String)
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
public enum QCVoiceEngine: Equatable {
    case transcriber(Locale)
    case dictation(QCVoiceReason)

    public var isTranscriber: Bool { if case .transcriber = self { return true } else { return false } }
}

/// How the voice engine is picked: the Voice input setting as the engine choice reads it (the app maps its setting to this).
public enum QCVoiceMode: String {
    case auto, transcriber, dictation
}

public enum QCMicAccess: Equatable { case granted, undetermined, denied }

// MARK: what the choice asks the Mac

/// The facts the choice reads. The app's own is `QCVoiceSystem.live` (this module's `make`, plus the keyboard's language, which
/// the app reads); a check passes its own, so no real keyboard, language, speech model or permission is asked.
public struct QCVoiceSystem {
    /// macOS 26 or later.
    public var osSupported: () -> Bool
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
    public var mic: () -> QCMicAccess
    /// Asks for a locale's assets to be installed, in the background (returns at once).
    var install: (Locale) -> Void
    /// Why macOS Dictation can't run (off in System Settings, or not allowed); nil when it can.
    public var dictation: () -> QCDictationUnavailable? = { nil }
    /// The locales SpeechTranscriber supports, and the ones whose assets are installed (the voice language menu lists them).
    public var supportedLocales: () async -> [Locale] = { [] }
    public var installedLocales: () async -> [Locale] = { [] }
    /// The languages macOS Dictation lists on this Mac ("uk-UA"); empty when none can be told.
    public var dictationLanguages: () -> [String] = { [] }
    /// The languages Dictation itself is set to speak (System Settings ▸ Keyboard ▸ Dictation), the first being its current
    /// one ("en_GB"); nil when the preference can't be read reliably (then nothing is said about it).
    public var dictationOwn: () -> [String]? = { nil }

    /// A Mac's own facts. `keyboardLanguage`: the current keyboard input source's language ("en", "ru"), nil when it names none
    /// (read on the main thread; the app reads it, as this module has no UI frameworks).
    public static func make(keyboardLanguage: @escaping () -> String?) -> QCVoiceSystem { QCVoiceSystem(
        osSupported: { if #available(macOS 26, *) { return true } else { return false } },
        available: { if #available(macOS 26, *) { return SpeechTranscriber.isAvailable } else { return false } },
        keyboardLanguage: keyboardLanguage,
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
        // (the choice runs on the main actor and asks for the install from there)
        install: { locale in if #available(macOS 26, *) { MainActor.assumeIsolated { QCVoice.installInBackground(locale) } } },
        dictation: { QCDictation.systemState() },
        supportedLocales: {
            if #available(macOS 26, *) { return await SpeechTranscriber.supportedLocales }
            return []
        },
        installedLocales: {
            if #available(macOS 26, *) { return await SpeechTranscriber.installedLocales }
            return []
        },
        dictationLanguages: { QCDictation.languages() },
        dictationOwn: { QCDictation.ownLanguages() }) }
}

public enum QCVoice {
    /// "en" for "en-US", "en_US" and "en".
    public static func languageCode(_ id: String) -> String {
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
    ///
    /// `fixed`: the language fixed in Settings ▸ General ▸ Speech (nil: Follow keyboard, as above). The table (the design sketch's 3D):
    ///   - a language of On this Mac's group: Automatic uses On this Mac when it is installed, else Dictation this time (the
    ///     install is asked for); On this Mac installs it first and waits; Dictation is Dictation, in its own language;
    ///   - a language of the Dictation group: Automatic is Dictation; On this Mac has no such language (`unsupportedLanguage`,
    ///     the quiet line says so and Dictation is used); Dictation is Dictation.
    @MainActor
    public static func choose(_ system: QCVoiceSystem, mode: QCVoiceMode, fixed: QCVoiceLanguage? = nil, install: Bool = true) async -> QCVoiceEngine {
        // macOS Dictation can't run on this Mac (off, or not allowed): the Settings row says On this Mac is used instead, so
        // Automatic and Dictation are On this Mac, which doesn't give up on missing assets (the run installs them first):
        // falling back to Dictation, which is off, would leave the person with nothing
        let dictationOut = system.dictation() != nil
        var mode = mode
        if mode == .dictation {
            if !dictationOut { return .dictation(.chosen) }
            // Dictation it is anyway when nothing else can run
            let other = await choose(system, mode: .transcriber, fixed: fixed, install: install)
            return other.isTranscriber ? other : .dictation(.chosen)
        }
        if mode == .auto && dictationOut { mode = .transcriber }
        // a language of the Dictation group is Dictation's, unless On this Mac is the engine key (which then says it has none)
        if mode == .auto, let fixed, fixed.group == .dictation { return .dictation(.fixedLanguage(fixed.code)) }
        guard system.osSupported() else { return .dictation(.oldMacOS) }
        guard system.available() else { return .dictation(.unavailable) }
        // a fixed language with its region is that locale; with none, the Mac's preferred language's region when it is the same
        // language (else the recognizer's own first), as for the keyboard's
        let explicit = fixed.flatMap { $0.id.contains("-") || $0.id.contains("_") ? Locale(identifier: $0.id) : nil }
        guard let wanted = explicit ?? wanted(keyboard: fixed?.id ?? system.keyboardLanguage(), preferred: system.preferred()) else {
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

    @MainActor private static var installing = Set<String>()
    /// Asks AssetInventory to install the language's assets (Apple's own, system-managed), once at a time per locale. The
    /// request reserves the locale for this app by itself (Apple's docs: AssetInventory ▸ Install assets, step 2; it throws
    /// when that would pass `maximumReservedLocales`). A failure is only that it isn't installed yet: the next start asks again.
    @MainActor @available(macOS 26, *)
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
            await MainActor.run { _ = QCVoice.installing.remove(id) }
        }
    }
}

// MARK: a run of SpeechTranscriber

public enum QCVoiceFailure: Error, Equatable {
    case microphoneDenied
    case noAudioFormat
    case deviceChanged
    case other(String)
    public var words: String {
        switch self {
        case .microphoneDenied: return "microphone not allowed"
        case .noAudioFormat: return "no audio format"
        case .deviceChanged: return "the audio device changed"
        case .other(let s): return s
        }
    }
}

extension QCVoice {
    /// Whether an input format can be tapped: a Mac with no audio input reports 0 Hz and 0 channels, and installing a tap on
    /// that raises an Objective-C exception that nothing can catch.
    static func usableInput(sampleRate: Double, channelCount: UInt32) -> Bool { sampleRate > 0 && channelCount > 0 }

    /// Throws `noAudioFormat` (the fallback to Dictation) for an input that can't be tapped.
    static func requireInput(sampleRate: Double, channelCount: UInt32) throws {
        guard usableInput(sampleRate: sampleRate, channelCount: channelCount) else { throw QCVoiceFailure.noAudioFormat }
    }
}

/// One listening run. Every callback is on the main thread; after `stop()` none comes. A check's stand-in implements it too.
public protocol QCVoiceRecognizing: AnyObject {
    var onRunning: (() -> Void)? { get set }
    var onVolatile: ((String) -> Void)? { get set }
    var onFinal: ((String) -> Void)? { get set }
    var onFail: ((QCVoiceFailure) -> Void)? { get set }
    func start()
    /// Ends the run at once (hide, a new chat): nothing more is delivered.
    func stop()
    /// A user's stop (the button, ⌘D, Return, Send): stops listening, then waits (the main run loop keeps running, so
    /// callbacks still come) until the analyzer has delivered its last results or `seconds` are up, so the last words are
    /// in the field before it is read. Returns when that is over; the run is still to be `stop()`ped. It runs the main run
    /// loop itself, so it must never be called from inside a main-queue block or a main-actor Task (the results are delivered
    /// by the main actor and would wait for the caller).
    func stopGracefully(within seconds: TimeInterval)
}

/// SpeechTranscriber on the microphone: AVAudioEngine's input, converted to the analyzer's best format, into a SpeechAnalyzer
/// with the progressive transcription preset (volatile results on), on this Mac. The buffers go from the audio thread to the
/// analyzer and nowhere else: no file, no copy kept.
@available(macOS 26, *)
public final class QCTranscriberRun: QCVoiceRecognizing, @unchecked Sendable {
    public var onRunning: (() -> Void)?
    public var onVolatile: ((String) -> Void)?
    public var onFinal: ((String) -> Void)?
    public var onFail: ((QCVoiceFailure) -> Void)?

    private let locale: Locale
    private let installFirst: Bool
    /// `ended` (stop() was called) and `flushed` (after a graceful stop, the analyzer has delivered its last results) are read
    /// from any thread; everything else below belongs to the main actor, and `run` and `teardown` run there, one at a time
    /// (teardowns are chained), so the microphone, the feed and the analyzer are always let go exactly once.
    private let lock = NSLock()
    private var ended = false
    private var flushed = false
    @MainActor private var task: Task<Void, Never>?
    @MainActor private var resultsTask: Task<Void, Never>?
    @MainActor private var analyzer: SpeechAnalyzer?
    @MainActor private var audio: AVAudioEngine?
    @MainActor private var feed: AsyncStream<AnalyzerInput>.Continuation?
    @MainActor private var analyzerFormat: AVAudioFormat?
    @MainActor private var watch: NSObjectProtocol?
    @MainActor private var restarts: [Date] = []
    @MainActor private var chain: Task<Void, Never>?

    /// `installFirst`: the assets are installed first when they aren't (the setting is On this Mac).
    public init(locale: Locale, installFirst: Bool) { self.locale = locale; self.installFirst = installFirst }

    private var isEnded: Bool { lock.lock(); defer { lock.unlock() }; return ended }
    private var isFlushed: Bool { lock.lock(); defer { lock.unlock() }; return flushed }
    private func setFlushed() { lock.lock(); flushed = true; lock.unlock() }

    public func start() {
        MainActor.assumeIsolated {
            task = Task { @MainActor [weak self] in
                guard let self else { return }
                do { try await self.run() }
                catch is CancellationError {}
                catch let f as QCVoiceFailure { self.fail(f) }
                catch { self.fail(.other(error.localizedDescription)) }
                // whichever way it ended, a run that was stopped holds nothing
                if self.isEnded { await self.teardown() }
            }
        }
    }

    public func stop() {
        lock.lock(); let was = ended; ended = true; lock.unlock()
        guard !was else { return }
        MainActor.assumeIsolated {
            task?.cancel()
            Task { @MainActor [self] in await teardown() }
        }
    }

    /// Must never be called from inside a main-queue block or a main-actor Task: it pumps the main run loop for the analyzer's
    /// last results, which the main actor delivers, so a caller that holds the main actor or the main queue would starve them
    /// (QuickChat calls it from event handlers and the model's own synchronous paths only).
    public func stopGracefully(within seconds: TimeInterval) {
        guard !isEnded else { return }
        MainActor.assumeIsolated {
            stopCapture()
            Task { @MainActor [self] in
                try? await analyzer?.finalizeAndFinishThroughEndOfInput()
                await resultsTask?.value
                setFlushed()
            }
        }
        let end = Date().addingTimeInterval(seconds)
        while !isFlushed, Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
    }

    private func deliver(_ body: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { [weak self] in if self?.isEnded == false { body() } }
    }

    private func fail(_ f: QCVoiceFailure) {
        deliver { [weak self] in self?.onFail?(f) }
    }

    /// The locale is reserved for this app (a persistent list, at most `AssetInventory.maximumReservedLocales`): it is in
    /// `reservedLocales`, or `reserve` puts it there. Never released per run (Apple's docs: release frees the reservation and
    /// the system removes the assets later).
    @MainActor private func ensureReserved() async throws {
        func held() async -> Bool { await AssetInventory.reservedLocales.contains { QCVoice.same($0, locale) } }
        if await held() { return }
        if try await AssetInventory.reserve(locale: locale) { return }
        if await held() { return }
        throw QCVoiceFailure.other("no speech language reservation is free")
    }

    @MainActor private func run() async throws {
        guard await Self.microphoneAllowed() else { throw QCVoiceFailure.microphoneDenied }
        if isEnded { return }
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        if installFirst, let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        if isEnded { return }
        try await ensureReserved()
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw QCVoiceFailure.noAudioFormat }
        if isEnded { return }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        analyzerFormat = format
        // a backlog (the analyzer behind) keeps the newest buffers: a few seconds at most
        let (inputs, feed) = AsyncStream.makeStream(of: AnalyzerInput.self, bufferingPolicy: .bufferingNewest(100))
        self.feed = feed
        resultsTask = Task { @MainActor [weak self] in
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    let final = result.isFinal
                    // this Task is on the main actor: a result reaches the field right here, in order, and the flushed signal
                    // below comes after the last of them (a queued block would let the flush end before it ran)
                    guard let self, !self.isEnded else { continue }
                    if final { self.onFinal?(text) } else { self.onVolatile?(text) }
                }
            } catch is CancellationError {} catch { self?.fail(.other(error.localizedDescription)) }
            self?.setFlushed()
        }
        try await analyzer.start(inputSequence: inputs)
        if isEnded { return }
        try startAudio(format: format, feed: feed)
        if isEnded { await teardown(); return }          // stopped while the engine started: the microphone goes off again
        deliver { [weak self] in self?.onRunning?() }
    }

    /// Taps the microphone into the feed. A Mac with no audio input (0 Hz, no channels) is `noAudioFormat`: a tap on it would
    /// raise an exception nothing catches.
    @MainActor private func startAudio(format: AVAudioFormat, feed: AsyncStream<AnalyzerInput>.Continuation) throws {
        let engine = AVAudioEngine()
        audio = engine
        try installTap(on: engine, format: format, feed: feed)
        // The input changed (a Bluetooth headset right after the start, a device plugged in): the engine has stopped itself
        // and starts again on the new input. A change that keeps coming (more than 5 in 10 s) is an error.
        watch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.inputChanged() }
        }
        engine.prepare()
        try engine.start()
    }

    @MainActor private func installTap(on engine: AVAudioEngine, format: AVAudioFormat, feed: AsyncStream<AnalyzerInput>.Continuation) throws {
        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        try QCVoice.requireInput(sampleRate: inFormat.sampleRate, channelCount: inFormat.channelCount)
        input.installTap(onBus: 0, bufferSize: 4096, format: inFormat, block: Self.tap(from: inFormat, to: format, feed: feed))
    }

    @MainActor private func inputChanged() {
        guard !isEnded, let engine = audio, let format = analyzerFormat, let feed else { return }
        let now = Date()
        restarts = restarts.filter { now.timeIntervalSince($0) < 10 } + [now]
        guard restarts.count <= 5 else { fail(.deviceChanged); return }
        engine.inputNode.removeTap(onBus: 0)
        do {
            try installTap(on: engine, format: format, feed: feed)
            engine.prepare()
            try engine.start()
        } catch let f as QCVoiceFailure { fail(f) } catch { fail(.deviceChanged) }
    }

    /// Stops listening (the engine, its tap, the feed) and keeps the analyzer, which still has results to deliver.
    @MainActor private func stopCapture() {
        if let w = watch { NotificationCenter.default.removeObserver(w); watch = nil }
        if let engine = audio { engine.inputNode.removeTap(onBus: 0); engine.stop(); audio = nil }
        feed?.finish(); feed = nil
    }

    /// A buffer that is handed over once. (AVAudioConverter's block is declared as one any thread may call, and a buffer is not made for that:
    /// the lock is what lets it go in. The converter does call it before `convert` returns.)
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var buffer: AVAudioPCMBuffer?
        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
        func take() -> AVAudioPCMBuffer? { lock.withLock { defer { buffer = nil }; return buffer } }
    }

    /// The tap's block, made outside any actor (it runs on the audio thread): converts a buffer to the analyzer's format and feeds it.
    nonisolated private static func tap(from inFormat: AVAudioFormat, to format: AVAudioFormat, feed: AsyncStream<AnalyzerInput>.Continuation)
        -> @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void {
        let converter = inFormat == format ? nil : AVAudioConverter(from: inFormat, to: format)
        return { buffer, _ in
            guard let converter else { feed.yield(AnalyzerInput(buffer: buffer)); return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / inFormat.sampleRate) + 1024
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            let once = Once(buffer)
            var error: NSError?
            converter.convert(to: out, error: &error) { _, status in
                let buffer = once.take()
                status.pointee = buffer == nil ? .noDataNow : .haveData
                return buffer
            }
            if error == nil, out.frameLength > 0 { feed.yield(AnalyzerInput(buffer: out)) }
        }
    }

    /// Everything the run holds, let go: the engine and its tap, the feed, the analyzer (the locale's reservation stays: it is
    /// the app's, not the run's). Each call waits for the one before it and then lets go of whatever exists by then, so two
    /// never run at once and nothing created late is left holding the microphone.
    @MainActor private func teardown() async {
        let before = chain
        let mine = Task { @MainActor [self] in
            await before?.value
            stopCapture()
            resultsTask?.cancel(); resultsTask = nil
            if let a = analyzer { analyzer = nil; await a.cancelAndFinishNow() }
        }
        chain = mine
        await mine.value
    }

    nonisolated private static func microphoneAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }
}
