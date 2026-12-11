# cl_speech

cl_quick's voice engines, in a module of this repo (the same kind of thing as `Modules/quick_ui`). It is not part of cl_kit and
not its own repo yet: it moves out only when a second app needs it.

## What it holds

- **Listen** (speech to text), `Listen.swift` and `Dictation.swift`: Apple's SpeechTranscriber run on the microphone
  (`QCTranscriberRun`), the choice between it and macOS Dictation (`QCVoice.choose`, from facts about this Mac given as a
  `QCVoiceSystem`), and what can be known about Dictation without the app (is it on, its languages, the notices that it started
  or stopped: `QCDictation`, `QCDictationWatch`).
- **Speak** (text to speech), `Speak.swift`: reading a text aloud with the Mac's own voice (`QCAppleVoice`, AVSpeechSynthesizer),
  with the choice of the best installed voice for the text's language.
- A few plain values the engines and the UI share, `Languages.swift`: the language the person fixed (`QCVoiceLanguage`) and why
  Dictation can't run (`QCDictationUnavailable`). `quick_ui` imports these.

No UI, no setting, no app state. The app tells it which engine (`QCVoiceMode`) and which language to use, and what to do with the
words. The app keeps: the mic and speaker buttons and the Voice input row (`Modules/quick_ui`), the hold-to-talk key, putting the
words into the chat's field (`QCVoiceInsert`), starting and ending Dictation in that field, reading Settings, and the keyboard's
language (Carbon), which `QCVoiceSystem.make(keyboardLanguage:)` is given.

## The two protocols

```swift
// Listen: one run on the microphone. Every callback is on the main thread; after stop() none comes.
public protocol QCVoiceRecognizing: AnyObject {
    var onRunning: (() -> Void)? { get set }
    var onVolatile: ((String) -> Void)? { get set }
    var onFinal: ((String) -> Void)? { get set }
    var onFail: ((QCVoiceFailure) -> Void)? { get set }
    func start()
    func stop()
    func stopGracefully(within seconds: TimeInterval)
}

// Speak: one voice that reads a text aloud, one text at a time.
public protocol QCVoiceSpeaking: AnyObject {
    var onEnd: (() -> Void)? { get set }
    func speak(_ text: String)
    func stop()
}
```

Today's engines are `QCTranscriberRun` (SpeechTranscriber) and `QCAppleVoice` (AVSpeechSynthesizer). macOS Dictation is the other
listen engine, but it works through the key window's responder chain and the field's text input context, so its start and stop are
the app's (`Sources/Dictation.swift`, an extension of the module's `QCDictation`); it is not a `QCVoiceRecognizing`.

## The import rule

May import Foundation, AVFoundation, Speech and NaturalLanguage, and nothing else: no SwiftUI, no AppKit, no cl_ui, no quick_ui, no
Runs, no ClaudeAuth. It never touches UserDefaults, and never a file: audio stays in memory. `scripts/module-lint.sh <dir> speech`
refuses a break before the module compiles (`build_module` runs it; `Checks/uiguard.sh` proves it).

## Where a new engine plugs in

- **A listen engine** (for example Parakeet through FluidAudio, an opt-in download): a new class conforming to `QCVoiceRecognizing`
  here, a case in `QCVoiceEngine`, and the choice in `QCVoice.choose`; the app's `QuickChat.voiceMake` makes the run and the
  Voice input row (quick_ui) gets its new key. A package that is not Apple's goes through the import lint's allow-list on purpose.
- **A speak engine** (a local voice): a class conforming to `QCVoiceSpeaking` here, and the app's `QCSpeech.makeVoice` (the
  read-aloud state in `Sources/Speech.swift`) returns it instead of `QCAppleVoice`.

## Moving it out

Not before a second app needs it. Then the folder becomes a repo, vendored by tag like cl_kit and cl_ui, and `scripts/modules.sh`
builds it from `Vendor/` instead of `Modules/`.
