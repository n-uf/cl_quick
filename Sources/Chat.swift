// Chat: cl_quick's floating chat, its state and its controller. A bar first; the first message turns it into a chat window
// that stays floating over any app, on every Space, until Esc hides it. It never brings anything else forward.
//
// It answers through your own Claude Code (Engine.swift), on the profile you pick (Profiles.swift), on that profile's
// account in use, and counts against its limits. One `claude` at a time. A chat is incognito: nothing is saved, the
// conversation lives only in the running `claude`, and it ends with it (15 minutes idle, ⌘N, a crash, another profile
// or account, quitting); the next message starts a new chat. The bar and the window are ChatViews.swift.

import AddressPrivacy
import AgentUsageExchange
import AppKit
import Carbon.HIToolbox
import ClaudeAuth
import Combine
import ProfileCore
import Runs
import SwiftUI
import cl_speech
import cl_ui
import quick_ui

// MARK: - Settings

// The model a chat answers with (QuickChatModelChoice) is in Engine.swift, with Claude Code's list (Models.swift).

/// How long Claude thinks before it answers: off, or Claude Code's effort (the steps the model takes, Models.swift).
enum QuickChatThinking: String, CaseIterable, Codable, Identifiable {
    case off, low, medium, high, xhigh, max
    var id: String { rawValue }
    var effort: String? { self == .off ? nil : rawValue }
    var title: String {
        switch self {
        case .off: return "Off"
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        case .xhigh: return "Extra"
        case .max: return "Max"
        }
    }
}

/// What Return does while Dictation is running in the field (typing without it always sends at once).
enum QuickChatDictationReturn: String, Codable, CaseIterable {
    /// The first Return ends Dictation and leaves the transcript in the field to read; the next sends it.
    case showFirst
    /// Return ends Dictation and sends the transcript in one go.
    case sendAtOnce
}

struct QuickChatSettings: Codable, Equatable {
    /// The shortcut opens the chat from any app. On by default: it's what cl_quick is for.
    var shortcutOn = true
    var shortcut: QuickChatShortcut = .standard
    /// The profile the shortcut chats on; nil: the first.
    var defaultProfile: String? = nil
    var model: QuickChatModelChoice = .haiku
    var thinking: QuickChatThinking = .off
    /// Return during Dictation: shows the transcript first by default (a key missing from the file is the default).
    var dictationReturn: QuickChatDictationReturn = .showFirst
    /// Voice input (Settings ▸ Speech): Automatic by default (a key missing from the file, or one that isn't a choice, is the default).
    var voiceInput: QCVoiceInputChoice = .automatic
    /// The voice language fixed in Settings ▸ Speech ▸ Voice input; nil is Follow keyboard (the default, and a key missing from the
    /// file, or one that isn't a language, is that).
    var voiceLanguage: QCVoiceLanguage? = nil
    /// Hold to talk (Settings ▸ General ▸ Speech): hold ⌘D to talk, letting go sends. Off by default (a key missing from the file, or
    /// one that isn't a switch, is off): a key that sends is a change in behaviour.
    var holdToTalk = false
    /// cl_audit's quick chat settings were looked at once, on the first run.
    var importedFromAudit = false
    /// About once a day, ask GitHub whether a newer release exists (Updates.swift); a key missing from the file is on.
    var checkForUpdates = true
    /// Web links and search: Claude may open a link in a message and search the web (WebFetch, WebSearch; the pages count
    /// toward the account's usage). On by default; a key missing from the file is on. It applies to the next chat.
    var webLinks = true
    /// Account addresses are blurred until one is clicked (AddressPrivacy; the menus' rows show it while highlighted); off: drawn in full. On by default; a
    /// key missing from the file is on. It applies at once to the chat and to the menus the next time they open.
    var blurAddresses = true
    /// Custom instructions: the user's own lines, added after the fixed system prompt of every new chat (Engine.swift,
    /// QuickChatInstructions). At most 1,000 characters; empty adds nothing. Saved as it is typed, for the app (not per
    /// profile, like the rest of these); it applies to the next new chat, an open one keeps the text it started with.
    var instructions = ""

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        shortcutOn = (try? c.decodeIfPresent(Bool.self, forKey: .shortcutOn)) ?? true
        shortcut = (try? c.decodeIfPresent(QuickChatShortcut.self, forKey: .shortcut)) ?? .standard
        defaultProfile = try? c.decodeIfPresent(String.self, forKey: .defaultProfile)
        model = (try? c.decodeIfPresent(QuickChatModelChoice.self, forKey: .model)) ?? .haiku
        thinking = (try? c.decodeIfPresent(QuickChatThinking.self, forKey: .thinking)) ?? .off
        dictationReturn = (try? c.decodeIfPresent(QuickChatDictationReturn.self, forKey: .dictationReturn)) ?? .showFirst
        voiceInput = (try? c.decodeIfPresent(QCVoiceInputChoice.self, forKey: .voiceInput)) ?? .automatic
        voiceLanguage = (try? c.decodeIfPresent(QCVoiceLanguage.self, forKey: .voiceLanguage)).flatMap { $0.code.isEmpty ? nil : $0 }
        holdToTalk = (try? c.decodeIfPresent(Bool.self, forKey: .holdToTalk)) ?? false
        importedFromAudit = (try? c.decodeIfPresent(Bool.self, forKey: .importedFromAudit)) ?? false
        checkForUpdates = (try? c.decodeIfPresent(Bool.self, forKey: .checkForUpdates)) ?? true
        webLinks = (try? c.decodeIfPresent(Bool.self, forKey: .webLinks)) ?? true
        blurAddresses = (try? c.decodeIfPresent(Bool.self, forKey: .blurAddresses)) ?? true
        instructions = QuickChatInstructions.clamp((try? c.decodeIfPresent(String.self, forKey: .instructions)) ?? "")
    }

    static func load() -> QuickChatSettings { Files.read(QuickChatSettings.self, Files.settings) ?? .init() }
    func save() { Files.write(self, Files.settings) }

    /// The first run: the shortcut, model and thinking from cl_audit's own quick chat, if it had one; once.
    mutating func importFromAuditOnce() {
        guard !importedFromAudit else { return }
        importedFromAudit = true
        let old = URL(fileURLWithPath: expand("~/Library/Application Support/usage-n-uf/quick-chat/settings.json"))
        guard let d = try? Data(contentsOf: old), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return }
        if let on = o["shortcutOn"] as? Bool { shortcutOn = on }
        if let s = (o["shortcut"] as? String).flatMap(QuickChatShortcut.preset(named:)) { shortcut = s }
        if let m = (o["model"] as? String).flatMap(QuickChatModelChoice.init(rawValue:)) { model = m }
        if let t = (o["thinking"] as? String).flatMap(QuickChatThinking.init(rawValue:)) { thinking = t }
    }
}

// MARK: - A chat

/// The profile a chat answers on, and the account signed in to its folder.
struct QuickChatTarget: Equatable {
    var profileID: String
    var name: String
    var configDir: String
    var isDefaultDir: Bool
    /// The account signed in to the folder now, as its file says (never a token): its address, and its seat as the
    /// profile's list keeps it (AccountKey: account id and organisation).
    var email: String?
    var account: AccountKey?
    var workFolder: String

    init(_ p: Profile) {
        profileID = p.id; name = p.name; configDir = p.path; isDefaultDir = p.isDefaultFolder
        let a = AccountBook.inUse(ClaudeFolder.account(p.path), in: p.accounts)
        email = a?.email; account = a?.key; workFolder = p.workFolder
    }
}

/// What the Screen Recording note says under its keys after Verify or Reopen.
enum QCScreenAccessLine: Equatable {
    /// The capture failed: not allowed (or just turned on, which a new copy of the app picks up).
    case stillRefused
    /// The capture worked but macOS still says no to this copy: a new copy takes the permission.
    case onButReopen
    /// The new copy could not be started.
    case reopenFailed

    var words: String {
        switch self {
        case .stillRefused: return "Still not allowed. If you just turned it on, reopen cl_quick to use it."
        case .onButReopen: return "It's on. Reopen cl_quick to use it."
        case .reopenFailed: return "Couldn't reopen. Quit cl_quick and open it again."
        }
    }
}

/// Why an answer didn't come.
enum QuickChatProblem: Equatable {
    case notInstalled
    case notSignedIn(profile: String, id: String)
    /// `claude` ended before the answer was done: its exit and the end of what it wrote.
    case stopped(detail: String)
    /// Claude Code answered with an error of its own.
    case refused(text: String)
    case noProfile
    /// A limit of the profile's account is full (the level says which and until when; the offer, where to ask instead).
    case limitFull
    /// A run on the profile's API key was refused (the key isn't accepted, or its credit is used up), or the key couldn't
    /// be read: the words say which, in plain language. Settings ▸ the profile ▸ API key is where it is put right.
    case keyFailed(text: String)
    /// The camera key was pressed without Screen Recording permission. Only drawn through `screenAccessNote`, never a
    /// bar problem or a turn's.
    case noScreenAccess
}

/// The one quiet line a chat says about running on the API key ("This chat runs on the API key, as set for Work in Settings.",
/// "Your plan's 5-hour limit is full. This chat goes on with the API key."): above the question that began the chat, or
/// under the question that the plan's limit refused.
struct QuickChatKeyNote: Equatable {
    var text: String
    var above: Bool
}

struct QuickChatTurn: Identifiable, Equatable {
    enum Phase: Equatable { case waiting, streaming, done, stopped, failed }
    let id = UUID()
    var question: String
    /// The images that went with the question (in memory only; Retry sends them again).
    var images: [QCImage] = []
    /// The files (PDFs, text) that went with it, the same.
    var files: [QCFile] = []
    /// Its text so far. A piece that streams in is added by `append(answer:)`, which reads its Markdown as it goes.
    var answer = "" { didSet { streamedCache.value = nil } }
    /// The answer's blocks as read piece by piece; nil when its text was set another way (then they are read from the text).
    var streamed: StreamedBlocks? { streamedCache.value }
    /// (not `private`: Swift before 6.4 would then make the turn's own initializer private too)
    private(set) var streamedCache = StreamedCache()
    mutating func append(answer piece: String) {
        // (taken out for the while, so that nothing of it is copied)
        var blocks = streamedCache.value ?? StreamedBlocks(answer)
        streamedCache.value = nil
        blocks.append(piece)
        answer += piece
        streamedCache.value = blocks
    }
    /// The message has text of its own to copy (pictures or files alone have none).
    var hasQuestionText: Bool { !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var thinking = ""
    /// The model that answered ("Haiku 5.5"), from Claude Code.
    var model = ""
    /// Its thinking setting when asked; nil: off.
    var thinkingTitle: String? = nil
    var started = Date()
    var seconds: Double? = nil
    /// How long it thought before the answer began.
    var thinkingSeconds: Double? = nil
    var phase: Phase = .waiting
    var problem: QuickChatProblem? = nil
    /// While Claude runs a web tool: the short line that says so ("Reading example.com…"). It goes when text resumes
    /// or the answer ends; never what the tool returned.
    var activity: String? = nil
    /// This turn ran (or runs) on the profile's API key: its footer says so.
    var onKey = false
    /// The quiet line about the API key that belongs to this turn, if any.
    var keyNote: QuickChatKeyNote? = nil

    var busy: Bool { phase == .waiting || phase == .streaming }
}

/// A message the user sent that is not asked yet: it waits for the answer before it, for its pictures to be read, or for
/// a limit to let it go (QuickChatModel.queued). It is a turn when it is dispatched. Memory only, like the turns.
struct QCQueuedMessage: Identifiable, Equatable {
    let id = UUID()
    var question: String
    var images: [QCImage] = []
    var files: [QCFile] = []
    /// The attachment batches still being read for it (batch → how many items): it is not ready while there are any.
    var reading: [Int: Int] = [:]
    var isReady: Bool { reading.isEmpty }
    /// Pictures or files alone have no text.
    var hasText: Bool { !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// ↑ in the empty field: the messages of this chat that can be brought back (the ones with text, a repeat of the one
/// before left out), and which one is in the field now. Nothing of it is kept anywhere.
struct QCRecall: Equatable {
    let messages: [String]
    var index: Int
    var shown: String { messages[index] }
    /// The recall of a chat's questions, at the newest; nil when none has text (attachments alone are not recalled).
    static func start(_ questions: [String]) -> QCRecall? {
        var m: [String] = []
        for q in questions where !q.isEmpty && q != m.last { m.append(q) }
        return m.isEmpty ? nil : QCRecall(messages: m, index: m.count - 1)
    }
}

/// Why a chat ended while its turns are still on screen. The conversation lived only in its `claude`, so a chat that
/// ended is gone: the next message starts a new one.
enum QuickChatEnd: Equatable {
    /// 15 minutes with no message.
    case idle
    /// Stop, and Claude Code didn't stop the answer in time.
    case stopped
    /// Claude Code crashed, couldn't start, or needs another sign-in; the failed question can be asked again.
    case failed
    /// Claude Code ended on its own while the chat sat idle.
    case closed
    /// An answer failed because the conversation (pictures and files included) is longer than the model takes.
    case tooLong

    /// The plain line under the chat.
    var line: String {
        switch self {
        case .tooLong: return "This chat got too long for the model; start a new chat (⌘N)."
        case .idle: return "This chat ended after 15 minutes idle. Nothing was saved."
        case .stopped: return "Stop ended this chat. Nothing was saved."
        case .failed: return "This chat ended. Retry asks the last question in a new chat."
        case .closed: return "Claude Code ended, and this chat with it. Nothing was saved."
        }
    }
}

/// Another profile with room, offered while this one's limit is full.
struct QuickChatOffer: Equatable {
    var profileID: String
    var name: String
    /// The share of its fuller window (5-hour or week, QuickChatLevel.binding) at its last answer; nil: it hasn't
    /// answered anything yet. (A week of 18% says nothing of a 5-hour window at 95%.)
    var used: Double?
}

/// Another account of the chat's own profile, on standby, offered while a limit is full: signing in again as it moves the
/// profile (and every Claude Code session using its folder) to it. No numbers: a standby account shows no usage.
struct QuickChatSwitchOffer: Equatable {
    var key: AccountKey
    var email: String
}

/// A switch of the chat's profile to another account, shown where the limit notice would be.
enum QuickChatSwitchNotice: Equatable {
    /// Claude Code's sign-in is open in Terminal; the folder is looked at every 2 s. No account wanted (an add): whoever
    /// signs in in the browser is the account.
    case waiting(wanted: String?)
    /// It ended without the account wanted (the browser signed in as someone else, no sign-in in 10 minutes, declined, not
    /// confirmed, failed; an add: the account already in use came back): each has its own note.
    case ended(SwitchEnded)
}

/// The chat's state, drawn by ChatViews and driven by its keys. Main thread only.
final class QuickChatModel: ObservableObject {
    @Published var turns: [QuickChatTurn] = [] {
        // a setting change that came while an answer was running applies as soon as the answer has ended; none of the old
        // turns left (a new chat, an ended one left, a send or Ask again after it ended): their pages' heights, still
        // pictures and scroll positions go now (InlinePage.swift)
        didSet {
            if wantedWeb != nil { syncWeb() }
            // an answer being read aloud that is gone (a new chat, the chat left) or starts again (Ask again) stops
            if let r = QCSpeech.shared.reading, !turns.contains(where: { $0.id == r && ($0.phase == .done || $0.phase == .stopped) }) { QCSpeech.shared.stop() }
            // (a token only changes the last turn's text: its id is still last, and nothing more is looked at)
            if let old = oldValue.last?.id, turns.last?.id != old, !turns.contains(where: { $0.id == old }) { QCInlinePages.shared.forgetAll() }
            // find in chat follows the text (a chat with no message has none to search: its bar goes); the selection's bar goes
            if turns.isEmpty { find.close() } else { find.turnsChanged() }
            quick.turnsChanged()
        }
    }
    @Published var field = "" {
        // the first keystroke after a chat ended: the dead chat goes (its turns, notices and the ended line), the bar is
        // what's typed in
        didSet { if ended != nil, oldValue.isEmpty, !field.isEmpty { leaveEnded() } }
    }
    /// A problem shown in the bar, before the chat has a message (Claude Code missing, no profile).
    @Published var barProblem: QuickChatProblem?
    /// The camera key was pressed without Screen Recording permission: a note of its own (like imageNote), so it never
    /// replaces another notice. It goes with the next send, a new chat, a profile switch, a press that finds access, or a
    /// Verify that finds a capture works (Open System Settings keeps it: the panel comes back with Verify in it).
    @Published var screenAccessNote = false {
        // the note's own state goes with it
        didSet { if !screenAccessNote { screenAccessLine = nil } }
    }
    /// What Verify (or Reopen) found, said under the note's keys.
    @Published var screenAccessLine: QCScreenAccessLine?
    /// A Verify capture is running (one at a time): its key reads "Checking…" and is off, and a camera press waits.
    @Published var verifyingScreenAccess = false
    /// Reopen cl_quick was pressed and the new copy is being started: the key reads "Reopening…" and is off (a second press
    /// would start a second copy). Cleared only if the start fails; otherwise this copy is quitting.
    @Published var reopening = false
    /// What Reopen cl_quick would close: a chat under way, a draft, attachments or queued messages.
    var reopenLosesChat: Bool { !turns.isEmpty || !field.isEmpty || !images.isEmpty || !files.isEmpty || !queued.isEmpty }
    /// Set by QuickChat: let the Quick chat shortcut go before a new copy starts, and take it again if that fails.
    var releaseShortcut: () -> Void = {}
    var restoreShortcut: () -> Void = {}
    @Published var target: QuickChatTarget?
    @Published var choice: QuickChatModelChoice = .haiku
    @Published var thinking: QuickChatThinking = .off
    /// Web links and search for the next message: the running `claude` is started with it (or without) and can't change
    /// it, so it is part of what the process is keyed on: a message sent with another value starts a new chat (a new
    /// `claude`, with the "New chat" line when there was one before).
    var web = false
    /// The setting changed while an answer was running: it applies when that answer has ended.
    private var wantedWeb: Bool?
    /// The setting changed, in either direction: the next message takes it whenever no answer is running (an idle chat, an
    /// ended one and an empty bar alike); while one runs, it applies right after it ends.
    func webSettingChanged(_ on: Bool) { wantedWeb = on; syncWeb() }
    private func syncWeb() {
        guard let w = wantedWeb, !busy else { return }
        web = w; wantedWeb = nil
    }
    /// A new chat starts from the setting as it is now.
    private func takeWebDefault() { web = defaults().webLinks; wantedWeb = nil }

    /// The custom instructions this chat's `claude` is started with (or was): part of what the process is keyed on, like
    /// `web`, but an open chat keeps its own: a change in Settings reaches only a chat that isn't there yet (an empty bar,
    /// or the next new chat), so an open one is never restarted because of it, silently or otherwise.
    var instructions = ""
    /// Settings changed the text: an empty bar (no turns on screen) takes it at once, and its idle `claude` is replaced
    /// by the next message; with a chat on screen nothing changes, the next new chat takes it (`takeInstructionsDefault`).
    func instructionsSettingChanged(_ text: String) {
        if turns.isEmpty { instructions = text }
    }
    /// A new chat starts from the setting as it is now.
    private func takeInstructionsDefault() { instructions = defaults().instructions }
    /// The full name each choice answered with last ("Haiku 5.5"), for its key.
    @Published var knownModels: [QuickChatModelChoice: String] = [:]
    /// Asks the field to take the keyboard.
    @Published var focusTick = 0
    /// The Waiting list is open on the bar (QCBar says so as it opens and closes).
    var waitingListOpen = false
    /// The height the open Waiting list on the bar is cut to, because the bar with it would not fit the screen (QuickChat.fit sets it, the
    /// list closing or the panel changing screen clears it); nil: the list is as tall as it is made to be.
    @Published var waitingListCap: CGFloat?
    /// The chat's text changed: the window keeps the end in view when it is following (ChatScroll.swift).
    @Published var scrollTick = 0
    /// A message was sent (or asked again, or the chat was cleared): the window jumps to the end and follows.
    @Published var followTick = 0
    /// How the chat window scrolls: whether it follows, and the buttons that scroll it.
    let scroll = QCChatScroll()
    /// ⌘F: find in the open chat (ChatFind.swift). Memory only.
    let find = QCFindState()
    /// A selection in an answer: Explain, Shorter, Ask about this (ChatQuick.swift).
    let quick = QCQuick()
    /// The profile's week, as Claude Code last reported it (Level.swift).
    @Published var level: QuickChatLevel?
    /// While a limit is full: the profile with the most room, for Ask on ….
    @Published var offer: QuickChatOffer?
    /// While a limit is full: the profile's standby account with the most room, for Switch to ….
    @Published var switchOffer: QuickChatSwitchOffer?
    /// A switch under way or gone wrong, in place of the limit notice.
    @Published var switchNotice: QuickChatSwitchNotice?
    /// The waiting note's ×: the note is out of sight, the sign-in keeps waiting (nothing is stopped). The picker's lamp
    /// says so and its menu brings the note back; it also comes back by itself when the switch ends.
    @Published private(set) var switchNoteHidden = false
    /// A sign-in is waited for and its note is hidden.
    var waitingHidden: Bool { switchNoteHidden && switchWaiting }
    /// A sign-in is waited for (its note shown or hidden).
    var switchWaiting: Bool { if case .waiting? = switchNotice { return true } else { return false } }
    func hideSwitchNote() { if switchWaiting { switchNoteHidden = true } }
    func showSwitchNote() { switchNoteHidden = false }
    /// One line after a switch: "Main is on <address> now." (the address apart from the words, to blur it).
    @Published var accountNote: QCWords?
    /// Set while the turns on screen belong to a chat that has ended (its `claude` is gone): said under the chat.
    @Published var ended: QuickChatEnd? {
        // a chat that ended (a crash, too long, Stop that didn't stop) with messages queued: they wait for the user (Return,
        // Retry), also after the end note is gone (typing, reopening)
        didSet { if ended != nil, !queued.isEmpty { queueHeld = true } }
    }
    /// What the mic button shows of macOS's Dictation: `off`; `starting` (the button or ⌘D sent `startDictation:`, macOS
    /// hasn't said yet that Dictation entered: a still icon, "Starting Dictation…"); `on` (macOS said so while the panel is
    /// key, whoever started it: the button, macOS's shortcut, the Dictation key). QCDictation, QuickChat.dictationEntered.
    enum DictationState {
        case off, starting, on
        /// What the mic button (quick_ui) is told.
        var micState: QCMicState { self == .on ? .on : self == .starting ? .starting : .off }
    }
    @Published var dictation: DictationState = .off
    /// The voice engine the next mic start would use (idle), or the one running or starting (Modules/cl_speech/Listen.swift): the mic button
    /// shows it (a mark for Dictation). nil until the first look (panel open).
    @Published var voiceEngine: QCVoiceEngine?
    /// The voice language fixed in Settings ▸ Speech (nil: Follow keyboard); the mic shows its code, QuickChat keeps it current.
    @Published var voiceLanguage: QCVoiceLanguage?
    /// The Voice input engine key as set, for the dot and the words of a fixed language.
    var voiceEngineKey: QCVoiceInputChoice = .automatic
    /// The fixed language as the mic names it: its code, its full name, the engine it uses (the running one, or the next start's).
    var micLanguage: QCVoiceLanguageShown? {
        guard let l = voiceLanguage else { return nil }
        let dictation = voiceEngine.map { !$0.isTranscriber } ?? QCVoiceLanguages.usesDictation(l, engine: voiceEngineKey)
        return QCVoiceLanguages.shown(l, dictation: dictation)
    }
    /// ⌘D is held to talk (a press held 0.35 s: Hold to talk, VoiceHold.swift): the note, the Send key and the field show it.
    @Published var holding = false
    /// What a hold left for a moment: Sent, Cancelled, Heard nothing.
    @Published var voiceFlash: QCVoiceFlash?
    /// Hold to talk is on in Settings ▸ General ▸ Speech (the mic's tooltip says so).
    @Published var holdToTalk = false
    /// The quiet line of voice input inside the field box (between the text and the keys): while a key is held "Listening · let go
    /// to send · Esc cancels", then for a moment Sent, Cancelled or Heard nothing; with a fixed language, while it listens, the
    /// language and the engine ("Listening · Ukrainian · macOS Dictation · ⌘D stops"). Nothing otherwise.
    var voiceNote: QCVoiceNote? {
        // (the outcome comes before the hold's own note: the row stays from "Listening…" to "Sent" with no gap, one line added and
        // one removed around a hold, and nothing in the bar or the answers jumps twice)
        if let f = voiceFlash { return QCVoiceNote(tone: f.tone, text: f.words) }
        if holding { return .holding() }
        if dictation == .on, let l = micLanguage {
            return .listening(language: l.name, engine: l.dictation ? "macOS Dictation" : "On this Mac", key: "⌘D")
        }
        return nil
    }
    /// One line over the field when the mic button finds Dictation off in macOS (once a run); goes with the next send.
    @Published var dictationNote: String?
    /// That line has been said for the Dictation that is off (once a run); it is said again once the note has gone with a send.
    var dictationOffSaid = false
    /// A send takes the line over the field away (and with it, that the Dictation-off line was said).
    func clearDictationNote() { dictationNote = nil; dictationOffSaid = false }
    /// The images attached to the message being written (cards over the field), up to QCImages.maxCount, in memory only. A
    /// picture that leaves the field (sent, queued, removed) lets go of its card picture (QCImage.card); the small thumbnail stays.
    @Published var images: [QCImage] = [] {
        didSet {
            for gone in oldValue where !images.contains(where: { $0 === gone }) {
                gone.dropCard()
                // a picture that leaves the field (sent, queued, removed) takes its chip out of the text, if it still stands
                // there (a picture drawn on keeps its place: it has handed its chip over before it is swapped in)
                if let t = gone.anchorTag, QCAnchorText.tags(in: field).contains(t) { field = QCAnchorText.removing(t, from: field) }
            }
        }
    }
    /// The chips of those pictures in the field's text (Anchors.swift): the caret, the pointer's pairing of a card and its
    /// chip, and the pictures whose chip was deleted. Watched by the attach row and the field.
    lazy var anchors: QCFieldAnchors = {
        let a = QCFieldAnchors()
        a.model = self
        a.open = { [weak self] img in QCImageViewer.shared.show(img, edit: { self?.receiveDrawing(img.id, $0) ?? .gone }) }
        return a
    }()
    /// The files (PDFs and text files) attached to it: cards next to the pictures, in memory only. Pictures and files
    /// together are at most QCImages.maxCount.
    @Published var files: [QCFile] = []
    /// Images and files being read (a placeholder tile each); a message waits for them.
    @Published var preparing = 0
    /// The camera key (Screenshot.swift): a picture is being taken. `shotWindow(false)` takes the panel off the screen
    /// for it, `(true)` brings it back if it was up.
    @Published var shooting = false
    var shotWindow: (Bool) -> Void = { _ in }
    /// Changes when the field's attachments are cleared (a new chat that doesn't keep the field): a picture taken
    /// before it is dropped, as a paste still being read is. A new chat that keeps the field keeps the picture.
    var chatGeneration: Int { attachGeneration }
    /// Counts the attachments landed, so images and files keep the order they came in.
    private var attachOrder = 0
    /// Counts the times the attachments were cleared (a new chat): images still being read for an earlier count are dropped.
    private var attachGeneration = 0
    /// The attachment batches being read for the field (batch → items); `preparing` is their sum. A send takes them along
    /// to the queued message, so a batch that lands later finds its owner (`attach`).
    private var fieldReading: [Int: Int] = [:]
    private var attachBatch = 0
    /// The messages sent but not asked yet, oldest first, shown after the turns with a "Queued" tag. Return always takes
    /// the field at once; the model asks them one by one as the answers end (`pumpQueue`). A new chat forgets them.
    @Published private(set) var queued: [QCQueuedMessage] = []
    /// The queue waits for the user instead of going on by itself: after a failure the next message would meet again
    /// (Claude Code missing, not signed in, no profile, a full limit), after a chat ended, and whenever the chat moved
    /// (another profile, folder or account, a profile removed). Set by those; only the user lifts it: a Return (an empty
    /// field too), a follow-up, Retry, or a new chat (which empties the queue). Nothing else, typing or reopening included.
    @Published private(set) var queueHeld = false
    /// The queue waits for the user (QuickChat.switched holds it while a sign-in lands, so nothing is asked and dropped).
    func holdQueue() { if !queued.isEmpty { queueHeld = true } }
    /// One line over the field when something was left out (a file that isn't an image, more than five); goes after a while.
    @Published var imageNote: String?
    /// A drag with images is over the panel: its card is outlined.
    @Published var dropTarget = false

    var isWindow: Bool { !turns.isEmpty || !queued.isEmpty }
    var busy: Bool { turns.last?.busy ?? false }
    /// An answer is on its way, or messages wait to be asked: the chat is not idle (its `claude` is kept, nothing switches).
    var working: Bool { busy || !queued.isEmpty }
    var modelTitle: String { resolvedModel.entry.map(QuickChatModels.title) ?? knownModels[choice] ?? choice.title }
    /// A limit holds the account back: nothing is sent until it resets or another profile is picked. Not when the profile's
    /// API key takes the chat on instead (it goes on with the key: `keyTakesFullPlan`), or the chat already runs on it.
    var blocked: Bool {
        guard level?.current().heldBack != nil else { return false }
        guard let t = target else { return true }
        return !APIKeyPolicy.keyTakesFullPlan(use: keyUse(t.profileID), hasKey: keys.has(t.profileID), status: keys.status(t.profileID),
                                              sticky: onKey, freeOption: freeOption)
    }
    /// A free way on is offered while the limit is full: Ask on … (a profile with room) or Switch to … (the standby account).
    /// The stop shows it; "When the plan's limit is full" then leaves the chat on the plan's stop, with "Use the API key" beside.
    /// Only an offer whose key is showing counts: a Switch to … that a switch's own notice hides (switchNotice) is not one the
    /// user can take (the limit-full stop's buttons, ChatViews, draw it only with no notice).
    var freeOption: Bool { offer != nil || (switchOffer != nil && switchNotice == nil) }
    /// The plan's limit is full now (what the stop says), whether or not the key would take a message on.
    var planHeld: Bool { level?.current().heldBack != nil }

    // MARK: the API key

    /// The profiles' API keys (APIKeys.shared in the app; a check hands its own, on the in-memory stand-in).
    var keys: APIKeys = .shared
    /// When a profile's chats use its key (Settings): the profile's own choice.
    var keyUse: (String) -> APIKeyUse = { ProfileStore.shared.profile($0)?.apiKeyUse ?? .whenFull }
    /// This chat goes on with the profile's API key, until it ends: set when it began under "Always", when the plan's limit
    /// was full and the key took over, or by "Use the API key". The header says so.
    @Published private(set) var onKey = false
    /// The line the next run on the key says about it (set where the chat moves onto the key; start() puts it on the turn).
    private var keyNoteNext: QuickChatKeyNote?
    /// The running `claude` is on the key: it has no plan numbers to ask for or keep, and no account it reports.
    private var processKeyed = false
    /// Which key (APIKeys.epoch) the running key run was started with: what it reports (a refusal, a cost) belongs to that key
    /// only, never to one added since.
    private var processKeyEpoch = 0
    /// The running key run is still on the profile's current key.
    private var processKeyCurrent: Bool {
        guard processKeyed, let t = target else { return false }
        return keys.has(t.profileID) && keys.epoch(t.profileID) == processKeyEpoch
    }
    /// What the running key run has cost so far, so each answer adds only its own part (APIKeyCost).
    private var keyCost = APIKeyCost()

    /// "Use the API key" is offered: the profile has a key and this chat isn't on it yet.
    var canUseKey: Bool {
        guard let t = target else { return false }
        return keys.has(t.profileID) && !onKey
    }

    /// A new chat starts on the plan again (Always applies to its first message).
    private func takeKeyDefault() { onKey = false; keyNoteNext = nil }

    /// A key was added, replaced or removed (Settings): the chat looks again at what it may use. A key that is gone is no
    /// longer in the running `claude` once it is idle.
    func keysChanged() {
        if onKey, let t = target, !keys.has(t.profileID) { onKey = false }
        // a key that was replaced or removed is not in an idle key run's environment any more: it goes (a busy one finishes its
        // answer, and what it reports is dropped: processKeyCurrent); the next message starts one on the key as it is now
        if processKeyed, !processKeyCurrent, !busy { closeProcess() }
        objectWillChange.send()
        pumpQueue()
    }

    /// The plan's limit is full and the question it refused goes on with the key, in this chat: its turn starts again on a new
    /// `claude` that carries the chat so far (the conversation lives only in a running `claude`, so the earlier turns are sent
    /// along with it; start() does that for any chat that moves onto the key with turns behind it).
    private func goOnWithKey(turn i: Int) {
        keyNoteNext = QuickChatKeyNote(text: APIKeyWords.fullNote(level?.current().heldBack?.window), above: false)
        onKey = true
        turns[i].answer = ""; turns[i].thinking = ""; turns[i].problem = nil; turns[i].phase = .waiting
        turns[i].activity = nil; turns[i].started = Date(); turns[i].seconds = nil; turns[i].keyNote = nil
        pending = ""; pendingThinking = ""; toolBreak = false; thinkBreak = false
        closeProcess()
        scrollTick += 1; followTick += 1
        ask(turns[i].question, images: turns[i].images, files: turns[i].files)
    }

    /// The full-limit stop's "Use the API key": this one chat goes on with the key. The question the limit refused is asked
    /// again on it; with none (the limit filled since the last answer) the next message goes on the key.
    func useKeyForRefusedTurn() {
        guard canUseKey else { return }
        queueHeld = false
        if ended != nil {
            // the chat has ended (its `claude` is gone, so is what it knew): a new chat begins, on the key. The question the limit
            // refused is asked in it (as Retry does for a chat that ended); with none, the next message goes on the key
            let note = QuickChatKeyNote(text: APIKeyWords.fullNote(level?.current().heldBack?.window), above: false)
            if let i = turns.indices.last, turns[i].phase == .failed, turns[i].problem == .limitFull {
                let q = turns[i].question, imgs = turns[i].images, fls = turns[i].files
                turns = [QuickChatTurn(question: q, images: imgs, files: fls, thinkingTitle: effectiveThinking.effort == nil ? nil : effectiveThinking.title)]
                ended = nil; accountNote = nil
                takeWebDefault(); takeInstructionsDefault(); takeKeyDefault()
                keyNoteNext = note; onKey = true
                scrollTick += 1; followTick += 1
                ask(q, images: imgs, files: fls)
            } else {
                leaveEnded()
                keyNoteNext = note; onKey = true
                pumpQueue()
            }
        } else if let i = turns.indices.last, turns[i].phase == .failed, turns[i].problem == .limitFull {
            goOnWithKey(turn: i)
        } else {
            keyNoteNext = QuickChatKeyNote(text: APIKeyWords.fullNote(level?.current().heldBack?.window), above: false)
            onKey = true
            pumpQueue()
        }
    }

    // COPY: an answer goes to the pasteboard as plain text, its Markdown source (what Claude wrote: code blocks, lists and
    // links stay as written, which is what pastes well into a note, a commit or another chat). Nothing is kept anywhere else.
    /// The turn whose answer was copied a moment ago: its footer says "Copied" (and shows, hovered or not).
    @Published var copied: UUID?
    /// Where a copy goes (the general pasteboard; a check passes its own).
    var pasteboard = NSPasteboard.general
    static let copiedFor: TimeInterval = 1.4
    private var copiedReset: DispatchWorkItem?

    /// The answer ⌘⇧C copies: the latest complete one. One still streaming is not complete, so while it streams this is
    /// the one before it (nil if there is none); an answer the user stopped counts (its text is on screen and its Copy
    /// button works); a failed or empty one never does.
    var latestAnswer: QuickChatTurn? {
        turns.last { ($0.phase == .done || $0.phase == .stopped) && !$0.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Puts a turn's answer on the pasteboard (cleared first) and says "Copied" under it. False when there is nothing to copy.
    @discardableResult
    func copyAnswer(of turn: QuickChatTurn) -> Bool {
        let s = turn.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return false }
        pasteboard.clearContents()
        guard pasteboard.setString(s, forType: .string) else { return false }
        showCopied(turn.id)
        scroll.lightAnswer(turn.id)          // the copied answer is lit for a moment, as a landing is (QCChatScroll.flashFor)
        return true
    }

    /// The turn whose message of the user's was copied a moment ago: its edge Copy shows the tick, and its bubble is lit.
    @Published var copiedQuestion: UUID?
    private var copiedQuestionReset: DispatchWorkItem?

    /// Puts a message of the user's own (its text, as typed) on the pasteboard (cleared first) and lights its bubble. False when
    /// it has no text (pictures or files alone).
    @discardableResult
    func copyQuestion(of turn: QuickChatTurn) -> Bool {
        // (a chip is its picture's label in the copy, "[Image 1: name]" as Claude had it, never the picture)
        let s = QCAnchorText.labelled(turn.question, images: turn.images).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return false }
        pasteboard.clearContents()
        guard pasteboard.setString(s, forType: .string) else { return false }
        copiedQuestion = turn.id
        copiedQuestionReset?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.copiedQuestion = nil }
        copiedQuestionReset = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.copiedFor, execute: w)
        scroll.lightPrompt(turn.id)
        return true
    }

    /// The tick and "Copied" under a turn's answer for a moment (no animation: the footer shows it, then not).
    private func showCopied(_ id: UUID) {
        copied = id
        copiedReset?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.copied = nil }
        copiedReset = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.copiedFor, execute: w)
    }

    /// The whole open chat as Markdown (QuickChatMarkdown.chat): each message of the user's and each answer.
    var chatMarkdown: String {
        QuickChatMarkdown.chat(turns.map { turn in
            // (the chips in the words are labelled "[Image N: name]" as Claude had them; the pictures with no chip are labelled the
            // same, after the words)
            QuickChatExchange(question: QCAnchorText.labelled(turn.question, images: turn.images),
                              images: turn.images.count, files: turn.files.map(\.name), answer: turn.answer,
                              imageLabels: QCAnchorText.chiplessLabels(turn.question, images: turn.images))
        })
    }

    /// Puts the whole chat on the pasteboard as Markdown (through QCCopy, the copy path a check swaps) and says "Copied"
    /// under `turn`'s answer (the one the click was on, or the one in view). False when the chat is empty.
    @discardableResult
    func copyChat(feedbackOn turn: UUID? = nil) -> Bool {
        guard !turns.isEmpty else { return false }
        QCCopy.put(chatMarkdown)
        if let id = turn ?? feedbackTurn { showCopied(id) }
        return true
    }

    /// The answer whose footer says "Copied" for a chat copy made by key (⌥⇧⌘C): the one in view when scrolled up, else
    /// the last one that is done or stopped.
    private var feedbackTurn: UUID? {
        if !scroll.following, let id = scroll.answerAtBottomEdge(), turns.contains(where: { $0.id == id }) { return id }
        return turns.last { $0.phase == .done || $0.phase == .stopped }?.id
    }

    /// ⌘⇧C: the latest complete answer.
    @discardableResult
    func copyLatestAnswer() -> Bool { latestAnswer.map { copyAnswer(of: $0) } ?? false }

    /// ⇧⌘C: once the user has scrolled up, the answer at the view's bottom edge (the left handle's; the text so far while
    /// it streams); otherwise the latest complete answer, as ever. The tick and "Copied" are the footer's.
    @discardableResult
    func copyAnswerInView() -> Bool {
        if !scroll.following, let id = scroll.answerAtBottomEdge(), let t = turns.first(where: { $0.id == id }), copyAnswer(of: t) { return true }
        return copyLatestAnswer()
    }

    // set by QuickChat
    var resolveClaude: (@escaping (String?) -> Void) -> Void = { $0(nil) }
    var hide: () -> Void = {}
    /// Esc: the keys list closes if it is open, else the panel hides.
    var escape: () -> Void = {}
    /// The mic button: Dictation into the field on (true) or off.
    var dictate: (Bool) -> Void = { _ in }
    /// The same, off and at once: no waiting for SpeechTranscriber's last words (a new chat; set by QuickChat).
    var dictateNow: () -> Void = {}
    /// The engine the mic button shows: the one known; while none is, SpeechTranscriber on macOS 26 and later (no mark, so
    /// nothing flashes in when the look arrives), Dictation before it (the only engine there).
    var micEngine: QCMicEngine { voiceEngine?.micEngine ?? (QuickChat.voiceSystem.osSupported() ? .transcriber : .dictation) }
    var openSettings: (String?) -> Void = { _ in }
    /// Add an account… in the profile menu: Settings on that profile with its sign-in under way.
    var openAddAccount: (String) -> Void = { _ in }
    /// A standby account's row in the profile menu: the same question and sign-in as the menu bar's row (the controller
    /// asks first, then opens Claude Code's sign-in and watches the folder).
    var switchProfile: (Profile, KnownAccount) -> Void = { _, _ in }
    var defaults: () -> QuickChatSettings = { .init() }
    /// The profiles the picker offers, with their levels.
    var pickable: () -> [(Profile, QuickChatLevel?)] = { [] }
    /// Another profile was picked: the controller moves the chat there.
    var pickProfile: (String) -> Void = { _ in }
    /// Claude Code reported the account's limits after an answer: the profile, the account they belong to (the kit's
    /// numbersBelongTo: AccountBook.numbersOwner), the level.
    var levelReported: (String, SignedInAccount, QuickChatLevel) -> Void = { _, _, _ in }
    /// What the running `claude` said of its account's limits, with what shows whose they are, for this Mac's other usage readers
    /// (SharedUsage.publish, which drops it unless that is proven). Never for a run on an API key.
    var measured: (SharedUsage.Measurement) -> Void = { _ in }
    /// The profile's free ways on as the profiles are now (Ask on …, Switch to …), asked when a full limit refuses a question
    /// that "When the plan's limit is full" would move to the key. nil: the model's own (a check's).
    var offersNow: ((String) -> (QuickChatOffer?, QuickChatSwitchOffer?))?
    /// The numbers kept for an account of a profile (ProfileStore.base), for an answer that isn't the chat's own account's
    /// to be applied on.
    var numbersBase: (String, SignedInAccount) -> QuickChatLevel? = { _, _ in nil }
    /// The field has more or fewer lines now: the panel may need to grow to hold it (QuickChat.fit).
    var fieldChanged: () -> Void = {}
    /// An answer failed to authenticate (true) or worked (false), on the account the `claude` is: profile, account.
    var authResult: (String, SignedInAccount, Bool) -> Void = { _, _, _ in }
    /// Switch to …: the controller asks first, then opens Claude Code's sign-in and watches the folder.
    var switchTo: (QuickChatSwitchOffer) -> Void = { _ in }
    /// Sign in again, as the account that was wanted (after another one signed in).
    var signInAgain: () -> Void = {}
    /// Stop waiting for a sign-in, or forget one that went wrong.
    var dropSwitch: () -> Void = {}
    /// Sign in to the profile's folder (its Claude Code isn't signed in).
    var signIn: (String) -> Void = { _ in }
    /// The profile's target with its folder's file read again (off the main thread), before a message is sent.
    var freshTarget: (String, @escaping (QuickChatTarget?) -> Void) -> Void = { _, done in done(nil) }

    private var process: QuickChatProcess?
    private var processKey = ""
    /// The running `claude`'s trail (ClaudeAuth's ProcessTrail: the record as it started, then its own word): what it
    /// reports belongs to that account, and the chat goes on only on it. nil while no `claude` runs.
    private var trail: ProcessTrail?
    /// The same first look, as the kit keeps it to prove whose a measurement is (AccountBracket).
    private var bracket: AccountBracket?
    /// The model and thinking the running `claude` has now; the controls change them with control requests.
    private var appliedModel = "", appliedEffort: String?
    /// The question being answered reached `claude` (not still waiting for the folder to be read or `claude` to be found).
    private var messageSent = false
    /// Claude Code's own message said the conversation is longer than the model takes (QuickChatParse.isTooLong).
    private var sawTooLong = false
    /// A failed write waits this long for `claude`'s own exit report before the chat says it didn't take the message.
    static let sendFailedWait: TimeInterval = 1
    private var sendFailedWork: DispatchWorkItem?
    /// The attachments in the running `claude`'s conversation (images as base64, PDFs as base64, text as it is): every
    /// request carries all of them, and the API takes 32 MB a request, so past `imageCap` the chat takes no more (a new
    /// chat starts from nothing).
    private var sentImageBytes = 0
    /// The PDF pages and the bytes of text files in that conversation (the API takes 100 pages a request; text is
    /// tokens): like the bytes, each counts what was sent and what waits in the field, and starts over with a new chat.
    private var sentPages = 0, sentText = 0
    /// The bytes the attachments waiting in the field and in the queued messages add.
    private var waitingBytes: Int {
        images.reduce(0) { $0 + $1.base64Size } + files.reduce(0) { $0 + $1.size }
            + queued.reduce(0) { $0 + $1.images.reduce(0) { $0 + $1.base64Size } + $1.files.reduce(0) { $0 + $1.size } }
    }
    private var waitingPages: Int { (files + queued.flatMap(\.files)).reduce(0) { $0 + ($1.pages ?? 0) } }
    private var waitingText: Int { (files + queued.flatMap(\.files)).reduce(0) { $0 + $1.textBytes } }
    var imageCap = QCImages.chatCap
    /// Answers Stop gave up on whose `done` is still to come (see StaleAnswers), and the wait's limit.
    private var stale = StaleAnswers()
    private var staleTimer: Timer?
    private var pending = "", pendingThinking = ""
    /// A web tool ran in this answer and no text (thinking) has come since: the next starts a new paragraph.
    private var toolBreak = false, thinkBreak = false
    /// What joins text to the text before it as a paragraph: nothing after nothing or a blank line, one more line break
    /// after one, a blank line after anything else.
    static func paragraphGap(after have: String) -> String {
        have.isEmpty || have.hasSuffix("\n\n") ? "" : have.hasSuffix("\n") ? "\n" : "\n\n"
    }
    private var flushWork: DispatchWorkItem?
    private var pace = StreamPace()
    private var idleTimer: Timer?
    /// The account line last drawn as full: a limit that resets is drawn again even though its numbers didn't change.
    private var drawnBlocked = false
    /// Counts new chats: a look for claude that finishes after the chat moved on starts nothing.
    private var generation = 0
    /// A chat ends this long after its last answer (window open or hidden); nothing is kept.
    static let idleSeconds: TimeInterval = 15 * 60
    /// A `claude` started as the bar opened, with nothing asked yet, ends sooner (the next open starts another).
    static let warmIdleSeconds: TimeInterval = 3 * 60
    /// Opening the bar again asks for the limits at most this often (Claude Code's usage endpoint is asked each time).
    static let usageAgainSeconds: TimeInterval = 60
    /// When the running `claude` was last asked for the limits.
    private var usageAsked = Date.distantPast
    /// The requests for the limits not answered yet, by id (an error answer to one is told apart from the other controls').
    private var usageRequests: Set<String> = []
    /// Asks the running `claude` for its account's limits; false when it can't be asked.
    private func askUsage(_ p: QuickChatProcess) -> Bool { p.getUsage().map { usageRequests.insert($0) } != nil }
    /// Stop waits this long without a word from Claude Code for it to end the answer (longer while it has said nothing
    /// yet, a cold start); then the chat ends instead of hanging.
    static let stopSeconds: TimeInterval = 5
    static let coldStopSeconds: TimeInterval = 20
    /// The last line `claude` printed, and whether this `claude` has printed any.
    private var lastEvent = Date.distantPast
    private var spoken = false
    /// The `set_model` requests in flight (id → the model asked), and the model Claude Code last confirmed it runs.
    private var modelRequests: [String: String] = [:]
    private var confirmedModel = ""

    // MARK: keys

    /// Set when a Return ended Dictation without sending (the transcript is in the field to read): the next Return sends,
    /// whatever marked text Dictation's last words may still have for a moment. Cleared by a send, a new chat, or the mic.
    var returnHeld = false
    /// When a cl-quick://ask draft went into the field (QCOpenURL): a Return within a second of it is ignored.
    var linkDraftAt: TimeInterval?          // ProcessInfo.systemUptime

    /// Whether the field's text input context has Dictation's input source selected (set by QuickChat; a check replaces it).
    var inputSourceIsDictation: () -> Bool = { false }
    /// Commits what an input method is composing in the field, no more (set by QuickChat).
    var commitComposition: () -> Void = {}
    /// Dictation is actually running: macOS said it entered (`on`: an enter notice not yet followed by an exit, whoever
    /// started it, macOS's own shortcut included) or the field's input source is Dictation's. `starting` is not enough
    /// (nothing has said yet that Dictation listens), nor is marked text alone: an input method (Korean, Japanese,
    /// Chinese, Vietnamese…) composes in marked text too.
    var isDictationActive: Bool { dictation == .on || inputSourceIsDictation() }

    /// ⌘D: the mic button's other way in. Off when Dictation runs (also one macOS's shortcut started) or is starting
    /// (a cancel), else on.
    func toggleDictation() { dictate(dictation == .off && !isDictationActive) }

    /// Return in the field; `marked`: the field has marked text (Dictation's provisional words, or an input method's
    /// composition: only Dictation running makes it Dictation's, see `isDictationActive`). While Dictation runs and the
    /// setting says to show first, the Return ends Dictation and sends nothing (nothing is eaten twice: the next Return
    /// sends). Marked text with no Dictation running is an input method's: the Return only commits it, nothing is sent,
    /// nothing stopped, nothing held. Otherwise, and always when typing, it sends at once.
    func submit(marked: Bool) {
        if linkDraftHoldsReturn { return }
        if returnHeld { returnHeld = false; send(); return }
        if marked, !isDictationActive { commitComposition(); return }
        if isDictationActive, defaults().dictationReturn == .showFirst {
            returnHeld = true
            dictate(false)
            return
        }
        send()
    }

    // RECALL: ↑ in an empty field puts the user's last message of this chat in it (text only: attachments are not recalled),
    // ↑ again goes further back, ↓ forward and past the newest back to empty. Memory only: the messages are the chat's own
    // turns (and a copy of them while a recall runs, so a chat that ended and went on screen keeps them for the next ↑).
    /// The recall under way: the messages, which one is in the field and its text. It is over (and ↑ ↓ are the caret's)
    /// as soon as the field's text is not what the recall put there.
    private(set) var recall: QCRecall?

    /// ↑ (`older`) or ↓ in the field: true when the key was taken. ↑ needs an empty field to start (or a recall's own text
    /// in it); ↓ is taken only inside a recall.
    @discardableResult
    func recallMessage(older: Bool) -> Bool {
        if let r = recall, r.shown == field {
            let i = older ? max(0, r.index - 1) : r.index + 1
            if i >= r.messages.count { recall = nil; field = ""; return true }      // past the newest: empty again
            recall = QCRecall(messages: r.messages, index: i)
            field = r.messages[i]
            return true
        }
        recall = nil
        // (the pictures are not recalled, so neither are their chips)
        guard older, field.isEmpty, let r = QCRecall.start((turns.map(\.question) + queued.map(\.question)).map(QCAnchorText.stripped)) else { return false }
        recall = r
        field = r.shown
        return true
    }

    /// Return, the Send button, an automatic resend: the field is taken at once (text, pictures and files, also pictures
    /// still being read) and its message is in the chat as the user's bubble. Idle, it is asked at once; while an answer
    /// runs, a limit holds the account or its pictures are still coming, it is queued (a "Queued" tag) and the model asks
    /// it in its turn (pumpQueue). Nothing is refused for being busy.
    func send() { takeField(front: false) }

    private func takeField(front: Bool) {
        if QCImageViewer.shared.flush() == .noRoom { return }          // strokes open in the picture viewer go into their picture first; with no room for them nothing is sent
        returnHeld = false
        // what was dictated is sent: Dictation stops first, so the field holds its last words before it is read
        if dictation != .off { dictate(false) }
        var q = field.trimmingCharacters(in: .whitespacesAndNewlines)
        // chips with no words are no words: the pictures alone are the message, as ever (no bubble; their thumbnails above)
        if QCAnchorText.stripped(q).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { q = "" }
        // images or files alone are a message too (Claude Code takes a message of documents with no text block); so are
        // pictures still being read, they come with it
        guard !q.isEmpty || !images.isEmpty || !files.isEmpty || preparing > 0 else {
            pumpQueue(userAsked: true)          // Return on an empty field lets a held queue go on
            return
        }
        guard target != nil else { barProblem = .noProfile; return }
        clearDictationNote()
        QCImageViewer.shared.detach(ids: images.map(\.id))          // what is open on a picture that leaves the field (sent or queued) is a view only
        // the message keeps its chips as the indices of its own pictures, and gives their characters back to the pool: sent
        // messages hold none of the 32
        let message = QCQueuedMessage(question: QCAnchorText.localized(q, images: images), images: images, files: files, reading: fieldReading)
        recall = nil
        anchors.undoableText = nil
        field = ""
        images = []; files = []; imageNote = nil
        message.images.forEach { $0.releaseTag() }
        anchors.forget()          // what was cut from the text is sent or gone with the message
        fieldReading = [:]; preparing = 0
        barProblem = nil; screenAccessNote = false
        if front { queued.insert(message, at: 0) } else { queued.append(message) }
        scrollTick += 1; followTick += 1
        pumpQueue(userAsked: true)
    }

    /// A follow-up as a message of its own (the selection's Explain and Shorter), queued like a sent one if an answer runs:
    /// the field, with whatever draft and attachments it holds, is left as it is. It queues with a full limit too, as
    /// Return does. Not once the chat ended or with no message to follow. False then.
    @discardableResult
    func followUp(_ q: String) -> Bool {
        guard !q.isEmpty, !turns.isEmpty, ended == nil else { return false }
        guard target != nil else { barProblem = .noProfile; return false }
        // as send() does: Dictation stops first, so the field holds its last words
        if dictation != .off { dictate(false) }
        clearDictationNote()
        barProblem = nil; screenAccessNote = false
        queued.append(QCQueuedMessage(question: q))
        scrollTick += 1; followTick += 1
        pumpQueue(userAsked: true)
        return true
    }

    /// The queued messages go one by one, oldest first, each as soon as the answer before it has ended (done, stopped or
    /// failed alike): the first becomes a turn and is asked through ask(), as a message sent at once is. It waits for its
    /// pictures, a full limit (it goes when the limit lets it: update()) and a profile. While the queue is held
    /// (`queueHeld`) nothing goes by itself; `userAsked` (a Return, a follow-up) lifts the hold, and is asked even if the
    /// message can't go yet (a full limit, no profile): the user's word stays.
    private func pumpQueue(userAsked: Bool = false) {
        // a Return can't lift the hold while there is no profile to ask on: the bar says so, the queue stays held
        if userAsked, target != nil { queueHeld = false }
        if userAsked, target == nil, !queued.isEmpty { barProblem = .noProfile; return }
        guard !queueHeld, let next = queued.first, next.isReady, !busy, !blocked, target != nil else { return }
        barProblem = nil
        // the chat on screen ended: this message starts a new one, with nothing from the old one
        if ended != nil { turns = []; ended = nil; accountNote = nil; takeWebDefault(); takeInstructionsDefault(); takeKeyDefault() }
        turns.append(QuickChatTurn(question: next.question, images: next.images, files: next.files,
                                   thinkingTitle: effectiveThinking.effort == nil ? nil : effectiveThinking.title))
        queued.removeFirst()
        scrollTick += 1
        ask(next.question, images: next.images, files: next.files)
    }

    /// An answer failed in a way the next message would meet again (Claude Code missing, not signed in, no profile, a full
    /// limit): the queue waits for Retry or a Return instead of being thrown at the same wall. (A crash or a too long chat
    /// ends the chat, which holds it too: `ended`.) Other failures go on to the next message.
    private func holdQueueAfter(_ p: QuickChatProblem?) {
        guard let p, !queued.isEmpty else { return }
        switch p {
        case .notInstalled, .notSignedIn, .noProfile, .limitFull, .keyFailed: queueHeld = true
        case .stopped, .refused, .noScreenAccess: break
        }
    }

    /// The ✕ on a queued message: it is not asked. Its text (with the pictures and files that are in, and the ones still
    /// being read) goes back into the field when the field is empty, as an undo of the Return; otherwise it is dropped.
    func removeQueued(_ id: UUID) {
        guard let i = queued.firstIndex(where: { $0.id == id }) else { return }
        let m = queued.remove(at: i)
        if ended == nil, field.isEmpty, images.isEmpty, files.isEmpty, preparing == 0 {
            field = QCAnchorText.restored(m.question, images: m.images); images = m.images; files = m.files
            fieldReading = m.reading; preparing = m.reading.values.reduce(0, +)
            focusTick += 1
        }
        scrollTick += 1
        pumpQueue()          // the one behind it may have been waiting for it
    }

    /// Ask about this: the selection, quoted, goes into the field after what is there, the caret after it.
    func quoteIntoField(_ selection: String) {
        // (text from outside never brings a chip character into the field: only a picture does)
        field = QCQuickText.draft(QCAnchorText.scrubbed(selection), after: field)
        focusTick += 1
    }

    // MARK: images and files

    /// ⌘V: takes the pasteboard when it holds images or files the chat reads (and no text); false leaves the paste to the field.
    @discardableResult func attachFromPaste(_ pb: NSPasteboard) -> Bool {
        guard let f = QCImages.found(in: pb, forPaste: true) else { return false }
        attach(f)
        return true
    }

    /// A drop of images or files (the ones the chat can't read are said): false when it holds neither.
    @discardableResult func attachFromDrop(_ pb: NSPasteboard) -> Bool {
        guard let f = QCImages.found(in: pb, forPaste: false) else { return false }
        attach(f)
        return true
    }

    /// What a batch's items came to, read off the main thread.
    private enum Prepared {
        case image(Result<QCImage, QCImages.Failure>)
        case file(Result<QCFile, QCFiles.Refusal>)
    }

    /// Reads the images (scaled down) and files off the main thread (a placeholder tile each meanwhile), then adds them in
    /// the order they came. `done` (checks): called on the main thread when they are in.
    func attach(_ f: QCImages.Found, done: @escaping () -> Void = {}) {
        let room = max(0, QCImages.maxCount - images.count - files.count - preparing)
        let take = Array(f.items.prefix(room))
        let over = f.items.count - take.count
        // the notes say "attachments" once a file is among them
        let withFiles = !files.isEmpty || f.items.contains { if case .file = $0 { return true }; return false }
        // the chat already holds what it can (what was sent plus what waits): nothing is read
        let full = sentImageBytes + waitingBytes >= imageCap
        guard !take.isEmpty, !full else {
            say(QCAttach.note(unsupported: f.unsupported, overCount: over, chatFull: full && !f.items.isEmpty, files: withFiles))
            done()
            return
        }
        preparing += take.count
        attachBatch += 1
        let batch = attachBatch
        fieldReading[batch] = take.count
        let unsupported = f.unsupported, dataName = f.dataName
        let generation = attachGeneration
        // each item's place in the order is reserved now, not when its read lands: a slow PDF lands after a fast picture
        // and still goes first
        let firstOrder = attachOrder
        attachOrder += take.count
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let results: [Prepared] = take.map {
                switch $0 {
                case .image(let s):
                    let r = QCImages.prepare(s)
                    if case .success(let img) = r {
                        img.name = s.fileName ?? dataName          // what its chip says
                        _ = img.card          // the card's picture, made here and not by the row's draw
                    }
                    return .image(r)
                case .file(let u): return .file(QCFiles.prepare(u))
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                // the attachments were cleared meanwhile (⌘N, the chat removed): what was being read has no field to land
                // in, and `preparing` was reset then (it counts the current field's batches only, so a late one can't
                // push it below what is really in flight)
                guard generation == self.attachGeneration else { done(); return }
                // whose batch it is: the field's, or one a Return already took along to a queued message; neither: that
                // message was taken back out, and what was read for it has nowhere to land
                let owner = self.queued.firstIndex { $0.reading[batch] != nil }
                guard owner != nil || self.fieldReading[batch] != nil else { done(); return }
                if let o = owner { self.queued[o].reading[batch] = nil }
                else { self.preparing -= take.count; self.fieldReading[batch] = nil }
                var landedImages = owner.map { self.queued[$0].images } ?? self.images
                var landedFiles = owner.map { self.queued[$0].files } ?? self.files
                var failures: [QCImages.Failure] = []
                var refusals: [QCFiles.Refusal] = []
                var held = self.sentImageBytes + self.waitingBytes
                var pagesHeld = self.sentPages + self.waitingPages, textHeld = self.sentText + self.waitingText
                // the room is looked at again now: the field may have been refilled meanwhile (a question restored by a
                // switch of account, say); what other batches still being read will take is theirs already
                var occupied = landedImages.count + landedFiles.count + (owner.map { self.queued[$0].reading.values.reduce(0, +) } ?? self.preparing)
                var overflow = over
                var chatFull = false, pagesFull = false, textFull = false
                for (n, r) in results.enumerated() {
                    switch r {
                    case .image(.success(let img)):
                        if occupied >= QCImages.maxCount { overflow += 1; continue }
                        if held + img.base64Size > self.imageCap { chatFull = true; continue }
                        held += img.base64Size; occupied += 1
                        img.order = firstOrder + n
                        if owner != nil { img.dropCard() }          // a queued message's picture is no card (it never passes `images`' didSet)
                        landedImages.append(img)
                    case .image(.failure(let why)): failures.append(why)
                    case .file(.success(let file)):
                        if occupied >= QCImages.maxCount { overflow += 1; continue }
                        if held + file.size > self.imageCap { chatFull = true; continue }
                        if let pg = file.pages, pagesHeld + pg > QCFiles.maxChatPages { pagesFull = true; continue }
                        if file.pages == nil, textHeld + file.textBytes > QCFiles.maxChatText { textFull = true; continue }
                        held += file.size; occupied += 1
                        pagesHeld += file.pages ?? 0; textHeld += file.textBytes
                        file.order = firstOrder + n
                        landedFiles.append(file)
                    case .file(.failure(let why)): refusals.append(why)
                    }
                }
                if let o = owner {
                    self.queued[o].images = landedImages; self.queued[o].files = landedFiles
                    // a queued message whose pictures are all in goes in its turn (one left with nothing, every read failed,
                    // has nothing to ask: its note below says why)
                    if self.queued[o].isReady, !self.queued[o].hasText, landedImages.isEmpty, landedFiles.isEmpty { self.queued.remove(at: o) }
                    self.pumpQueue()
                } else {
                    let had = Set(self.images.map(\.id))
                    self.images = landedImages; self.files = landedFiles
                    // each picture that landed in the field gets its chip in the text, at the caret
                    self.anchors.insertChips(for: landedImages.filter { !had.contains($0.id) })
                }
                self.say(QCAttach.note(unsupported: unsupported, failures: failures, refusals: refusals, overCount: overflow,
                                       chatFull: chatFull, pagesFull: pagesFull, textFull: textFull, files: withFiles))
                done()
            }
        }
    }

    /// The ✕ on a picture's card (and the keyboard's, VoiceOver's "Remove"): the picture goes, and so does its chip, the text
    /// closing up. The picture waits in the stash, so ⌘Z in the field (which puts the chip back) brings it back too.
    func removeImage(_ id: UUID) {
        QCImageViewer.shared.detach(ids: [id])
        if let img = images.first(where: { $0.id == id }) {
            anchors.keep(img)
            if let t = img.anchorTag, QCAnchorText.tags(in: field).contains(t) {
                let closed = QCAnchorText.removing(t, from: field)
                anchors.undoableText = closed          // the field takes the chip out as an edit it can undo
                field = closed
            }
        }
        if anchors.chipHover == id { anchors.chipHover = nil }
        if anchors.rowHover == id { anchors.rowHover = nil }
        images.removeAll { $0.id == id }
        imageNote = nil
        focusTick += 1
    }

    /// The chip of a picture was deleted in the field's text (Backspace, Delete, a cut): the picture and its card go with it.
    /// The text is the field's own already; the picture waits in the stash (⌘Z, a paste of the cut chip).
    func pictureLeftText(tag: Int) {
        guard let i = images.firstIndex(where: { $0.anchorTag == tag }) else { return }
        let img = images[i]
        anchors.keep(img)
        QCImageViewer.shared.detach(ids: [img.id])
        if anchors.chipHover == img.id { anchors.chipHover = nil }          // the lit chip is gone: no light left on its card
        images.remove(at: i)
        imageNote = nil
    }

    /// A chip is in the field's text again (⌘Z of its deletion, a paste of the cut chip): its picture comes back to its place
    /// among the cards. True when the chip stays: its picture is in the field. False when there is no such picture, or no room
    /// for it any more (the text view then takes the chip out again).
    func pictureBackInText(tag: Int) -> Bool {
        if images.contains(where: { $0.anchorTag == tag }) { return true }
        guard let img = anchors.stash.first(where: { $0.anchorTag == tag }) else { return false }
        let hasRoom = images.count + files.count + preparing < QCImages.maxCount
        guard hasRoom, sentImageBytes + waitingBytes + img.base64Size <= imageCap else {
            // the note says which: five attachments a message, or what the chat holds in all
            say(hasRoom ? QCAttach.note(chatFull: true, files: !files.isEmpty) : QCAttach.note(overCount: 1, files: !files.isEmpty))
            return false
        }
        anchors.unstash(img)
        images.insert(img, at: images.firstIndex { $0.order > img.order } ?? images.count)
        return true
    }

    /// A picture drawn on in the viewer (QCImageViewer, QCImageEdit.flatten) takes the place of the one it was made from,
    /// at the same position and in the same order. False, with the old picture kept, when that one is gone meanwhile
    /// (removed, sent, a new chat) or the drawn one would take the chat past the room it has for pictures.
    @discardableResult func replaceImage(_ id: UUID, with new: QCImage) -> QCEditResult {
        guard let i = images.firstIndex(where: { $0.id == id }) else { return .gone }
        let old = images[i]
        guard sentImageBytes + waitingBytes - old.base64Size + new.base64Size <= imageCap else {
            say("The drawing doesn't fit: this chat holds as many pictures as it can. Start a new chat (⌘N) for more.")
            return .noRoom
        }
        new.takeOver(from: old)          // its order, its name and its chip
        images[i] = new
        return .replaced
    }

    /// The viewer's hand-over: the picture drawn on, or nil when its strokes couldn't be flattened (a quiet line, and the
    /// old picture stays).
    @discardableResult func receiveDrawing(_ id: UUID, _ new: QCImage?) -> QCEditResult {
        guard let new else {
            if images.contains(where: { $0.id == id }) { say("The drawing couldn't be added to the picture.") }
            return .noRoom
        }
        return replaceImage(id, with: new)
    }

    func removeFile(_ id: UUID) {
        files.removeAll { $0.id == id }
        imageNote = nil
        focusTick += 1
    }

    /// The last attached picture or file goes (Delete in an empty field): the latest attached of either.
    @discardableResult func removeLastImage() -> Bool {
        let lastImage = images.last, lastFile = files.last
        switch (lastImage, lastFile) {
        case (nil, nil): return false
        case (let i?, nil): removeImage(i.id)
        case (nil, let f?): removeFile(f.id)
        case (let i?, let f?): if f.order > i.order { removeFile(f.id) } else { removeImage(i.id) }
        }
        return true
    }

    private var noteWork: DispatchWorkItem?
    /// A line over the field (nil: none); it goes by itself after a few seconds.
    func say(_ line: String?) {
        noteWork?.cancel()
        imageNote = line
        guard line != nil else { return }
        let w = DispatchWorkItem { [weak self] in self?.imageNote = nil }
        noteWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 7, execute: w)
    }

    /// Stop: the answer ends where it is and the chat goes on, the conversation staying in the same `claude` (an
    /// interrupt control request). If it can't be asked, or doesn't end the answer in a few seconds, the chat ends.
    func stop() {
        guard busy, let i = turns.indices.last else { return }
        flush()
        turns[i].phase = .stopped
        turns[i].seconds = Date().timeIntervalSince(turns[i].started)
        turns[i].activity = nil
        pending = ""; pendingThinking = ""; toolBreak = false; thinkBreak = false
        // a message still waiting for its folder to be read (ask()) is let go: Retry or a new message asks on its own
        generation += 1
        // the next queued message goes now, as a message typed right after Stop would
        defer { pumpQueue() }
        // one that never reached `claude` needs no interrupt
        guard messageSent, let p = process, p.isRunning else { return }
        messageSent = false
        stale.abandon()
        if p.interrupt() { armStale() } else { endChat(.stopped) }
    }

    /// Retry a failed answer, or ask the last question again. A chat that ended is gone: the question is asked in a new one.
    func again() {
        guard !busy, let i = turns.indices.last else { return }
        queueHeld = false          // Retry lets a held queue go on behind it
        if ended != nil {
            let q = turns[i].question, imgs = turns[i].images, fls = turns[i].files
            turns = [QuickChatTurn(question: q, images: imgs, files: fls, thinkingTitle: effectiveThinking.effort == nil ? nil : effectiveThinking.title)]
            ended = nil; accountNote = nil
            takeWebDefault(); takeInstructionsDefault(); takeKeyDefault()
            scrollTick += 1; followTick += 1
            ask(q, images: imgs, files: fls)
            return
        }
        turns[i].answer = ""; turns[i].thinking = ""; turns[i].problem = nil; turns[i].phase = .waiting
        turns[i].activity = nil; toolBreak = false; thinkBreak = false
        turns[i].started = Date(); turns[i].seconds = nil
        turns[i].thinkingTitle = effectiveThinking.effort == nil ? nil : effectiveThinking.title
        scrollTick += 1; followTick += 1
        // a running `claude` already holds this message's pictures and files in its conversation, and sending them again
        // would pile them up (a request over the API's limit fails every later message): a retry that carries any starts
        // a new chat, with this message alone (start() says so when there was more before it)
        if !turns[i].images.isEmpty || !turns[i].files.isEmpty, process != nil { closeProcess() }
        ask(turns[i].question, images: turns[i].images, files: turns[i].files)
    }

    /// A chat that ended (idle, a crash, Stop that ended it, the account changed) leaves nothing behind: its turns, its
    /// notices and the ended line go, and the bar is ready. What's typed stays. (The ended line shows only while the
    /// window is open when the chat ends: the next open or keystroke comes here.)
    func leaveEnded() {
        guard ended != nil else { return }
        // a switch of account waiting to resend the question a full limit stopped (continueSwitched reads it from the
        // last turn or the field): the question moves to the field, so the switch still sends it, and it can be seen
        let waitingQuestion: String? = {
            if case .waiting? = switchNotice, field.isEmpty, images.isEmpty, files.isEmpty, preparing == 0, turns.last?.problem == .limitFull { return turns.last?.question }
            return nil
        }()
        let waitingImages: [QCImage] = waitingQuestion == nil ? [] : turns.last?.images ?? []
        let waitingFiles: [QCFile] = waitingQuestion == nil ? [] : turns.last?.files ?? []
        ended = nil
        if let q = waitingQuestion { field = QCAnchorText.restored(q, images: waitingImages); images = waitingImages; files = waitingFiles }
        turns = []
        QCSentText.forgetChips()          // the old chat's chip pictures (they hold thumbnails) go with its turns
        takeWebDefault(); takeInstructionsDefault(); takeKeyDefault()
        accountNote = nil
        barProblem = nil; screenAccessNote = false
        scrollTick += 1; followTick += 1
    }

    /// The notice a turn shows now. A full limit is live state: once the level shows room again it is gone (the turn
    /// keeps its question; a new message or Ask again goes through).
    /// Only the latest turn shows it: an older refused turn doesn't bring its notice (and a second Ask on …) back when
    /// the limit fills again.
    func shownProblem(_ t: QuickChatTurn) -> QuickChatProblem? {
        guard t.phase == .failed, let p = t.problem else { return nil }
        // (the stop stays while the plan is full, also when no free way on is left and the key could take a new message: it
        // doesn't turn into Retry, which would run on the key without the user having chosen it; "Use the API key" is there)
        if p == .limitFull, !planHeld || t.id != turns.last?.id { return nil }
        return p
    }

    /// The latest turn was refused on a full limit and the level shows room now: it offers Retry (asks it again).
    func retryAfterLimit(_ t: QuickChatTurn) -> Bool {
        t.phase == .failed && t.problem == .limitFull && !planHeld && t.id == turns.last?.id && ended == nil
    }

    /// A new chat: the process goes and the old chat with it (nothing was saved), the model and thinking go back to the defaults.
    /// `keepField`: what you typed stays (another profile was picked). `dropsSwitch`: a switch of account under way or
    /// gone wrong is forgotten too (not when the chat starts anew because the account changed, which is what it says).
    func newChat(keepField: Bool = false, dropsSwitch: Bool = true) {
        // a message dispatched but never written to `claude` (its folder still being read, say) goes back to the front of
        // the queue instead of being lost with the turns
        if keepField, let t = turns.last, t.busy, t.answer.isEmpty, !messageSent {
            queued.insert(QCQueuedMessage(question: t.question, images: t.images, files: t.files), at: 0)
        }
        generation += 1
        closeProcess()
        ended = nil
        QCSpeech.shared.stop()
        turns = []
        QCSentText.forgetChips()          // the bubbles' chip pictures hold their pictures' thumbnails: gone with the turns (a kept queue redraws its own)
        recall = nil
        followTick += 1
        returnHeld = false
        if dictation != .off { dictateNow() }          // a new chat stops voice input at once (no waiting for last words)
        // (what was still being read is dropped when it lands, and no longer counts: a read that never lands can't hold
        // Send off, and the late ones can't push the count below zero)
        // (the queued messages are what was typed too: another profile keeps them, a new chat throws them away, with
        // the pictures still being read for them)
        if !keepField {
            anchors.undoableText = nil
            field = ""; images = []; files = []; imageNote = nil; attachGeneration += 1; preparing = 0; fieldReading = [:]; queued = []; queueHeld = false
            anchors.forget()
            QCImageViewer.shared.close(keepStrokes: false)          // the pictures it shows are gone with the chat
        }
        // (the chat moved: what is queued waits for the user's Return, nothing goes to the new profile on its own)
        else {
            QCImageViewer.shared.close()          // the lightbox is over the old chat: it goes, its marks kept in their pictures
            if !queued.isEmpty { queueHeld = true }
        }
        barProblem = nil; screenAccessNote = false
        accountNote = nil
        if dropsSwitch { dropSwitch() }
        let d = defaults()
        choice = d.model; thinking = d.thinking; web = d.webLinks; wantedWeb = nil; instructions = d.instructions
        takeKeyDefault()
        focusTick += 1
    }

    /// A click on a model or thinking bar: from the next message on (the running `claude` is told, so the chat keeps its
    /// conversation).
    func choose(_ c: QuickChatModelChoice) { choice = c; focusTick += 1 }
    func choose(_ t: QuickChatThinking) { thinking = t; focusTick += 1 }

    /// The scroll wheel over a control, and the fn arrows: the model a family up or down among those the account has,
    /// thinking a step up or down among the model's. Past either end nothing changes (false). The keyboard stays where
    /// it is (a selected answer keeps its selection); a click on a bar goes through choose(), which hands it to the field.
    @discardableResult func stepModel(_ by: Int) -> Bool {
        guard let c = QuickChatModels.step(modelChoices.map(\.choice), from: resolvedModel.family, by: by) else { return false }
        choice = c
        return true
    }
    @discardableResult func stepThinking(_ by: Int) -> Bool {
        guard let t = QuickChatModels.step(thinkingSteps, from: effectiveThinking, by: by) else { return false }
        thinking = t
        return true
    }
    /// A click on a control's label: its right half the next family (or level the model takes), its left half the one
    /// before, going round past either end. Like a click on a bar, it hands the keyboard to the field.
    @discardableResult func cycleModel(_ by: Int) -> Bool {
        guard let c = QuickChatModels.cycle(modelChoices.map(\.choice), from: resolvedModel.family, by: by), c != resolvedModel.family else { return false }
        choose(c)
        return true
    }
    @discardableResult func cycleThinking(_ by: Int) -> Bool {
        guard let t = QuickChatModels.cycle(thinkingSteps, from: effectiveThinking, by: by), t != effectiveThinking else { return false }
        choose(t)
        return true
    }

    /// Ask on …: the chat moves to the profile offered and sends the question there. The full one isn't changed.
    func askOnOffer() {
        guard let o = offer else { return }
        // the question the limit refused is the first of the queue again (before anything queued since), and nothing goes
        // until the chat is on the other profile: the move would otherwise let the next queued message go first
        if pendingIsRefusedTurn, let t = turns.last {
            queued.insert(QCQueuedMessage(question: t.question, images: t.images, files: t.files), at: 0)
        }
        queueHeld = true
        pickProfile(o.profileID)
        takeField(front: false)          // what is typed goes after them; the hold is lifted, the queue goes on
    }

    /// pendingQuestion() is the question a full limit stopped, not what is typed: it was asked before anything queued
    /// since, so it goes first again.
    private var pendingIsRefusedTurn: Bool {
        field.isEmpty && images.isEmpty && files.isEmpty && preparing == 0 && turns.last?.problem == .limitFull
    }

    /// What would be asked again on another profile or account: what's typed, else the question a full limit stopped.
    func pendingQuestion() -> String {
        // (attachments still being read make the field not empty: what the field holds is what is sent, not the old question)
        guard field.isEmpty && images.isEmpty && files.isEmpty && preparing == 0 else { return field }
        // (a message's text has its own chips: as the field's, each picture's tag)
        guard turns.last?.problem == .limitFull, let t = turns.last else { return "" }
        return QCAnchorText.restored(t.question, images: t.images)
    }

    /// The images that go with pendingQuestion().
    func pendingImages() -> [QCImage] {
        field.isEmpty && images.isEmpty && files.isEmpty && preparing == 0 && turns.last?.problem == .limitFull ? turns.last?.images ?? [] : images
    }

    /// The files that go with pendingQuestion().
    func pendingFiles() -> [QCFile] {
        field.isEmpty && images.isEmpty && files.isEmpty && preparing == 0 && turns.last?.problem == .limitFull ? turns.last?.files ?? [] : files
    }

    /// What goes into the field when the chat moves (pendingQuestion & co). With messages queued, the question a full limit
    /// refused joins the queue's front instead (it was asked before them), and the field keeps what is typed.
    private func pendingForMove() -> (String, [QCImage], [QCFile]) {
        if pendingIsRefusedTurn, !queued.isEmpty, let t = turns.last {
            queued.insert(QCQueuedMessage(question: t.question, images: t.images, files: t.files), at: 0)
            return ("", [], [])
        }
        return (pendingQuestion(), pendingImages(), pendingFiles())
    }

    /// The profile is on another account now: a new chat on the same profile (a chat may not go on across accounts),
    /// what was typed (or the question the full limit stopped) is sent, and one line says where it is.
    /// The caller has set the new target.
    func continueSwitched(note: QCWords) {
        let q = pendingQuestion(), imgs = pendingImages(), fls = pendingFiles(), refused = pendingIsRefusedTurn
        newChat(keepField: true)
        field = q; images = imgs; files = fls
        accountNote = note
        takeField(front: refused)
    }

    /// The profile's folder is on another account than this chat's. A chat belongs to its account, so a new chat
    /// starts on the same profile; what was typed (or the question a full limit stopped) stays in the field, and one
    /// line says where it is. Not while an answer is on its way: the next message meets the same rule in ask().
    func accountChanged(to t: QuickChatTarget) {
        let (q, imgs, fls) = pendingForMove()
        newChat(keepField: true, dropsSwitch: false)
        field = q; images = imgs; files = fls
        forgetAccount()
        target = t
        accountNote = .isOn(t.name, address: t.email)
    }

    /// The chat's profile points at another folder now (a profile removed and added again on another folder, say): its
    /// `claude` was started on the old one, and the conversation lives only in it, so the chat ends and a new one starts
    /// on the same profile. What was typed stays.
    func folderChanged(to t: QuickChatTarget) {
        let (q, imgs, fls) = pendingForMove()
        newChat(keepField: true, dropsSwitch: false)
        field = q; images = imgs; files = fls
        forgetAccount()
        target = t
        accountNote = QCWords("\(t.name) uses another folder now. New chat.")
    }

    /// The chat's profile was removed: the chat ends with its `claude` (nothing is left running for a profile that's gone).
    func profileRemoved() {
        guard target != nil else { return }
        newChat(keepField: true)
        forgetAccount()
        target = nil
    }

    /// Another profile: its own account line, nothing carried over from the last one.
    func forgetAccount() { level = nil; offer = nil; switchOffer = nil; switchNotice = nil; switchNoteHidden = false; drawnBlocked = false }

    /// The profile, its account and its level as they are now, the offers while its limit is full, and a switch under way.
    func update(target new: QuickChatTarget?, level: QuickChatLevel?, offer: QuickChatOffer?,
                switchOffer: QuickChatSwitchOffer? = nil, notice: QuickChatSwitchNotice? = nil) {
        if new != target { target = new }
        let levelChanged = level != self.level
        if levelChanged { self.level = level }
        // the offers are kept while the plan's limit is full, also when the key would take the chat on: "When the plan's limit is
        // full" waits for them (a free way on first), so whether the chat is held back depends on them
        let full = self.level?.current().heldBack != nil
        let o = full ? offer : nil
        if o != self.offer { self.offer = o }
        let s = full ? switchOffer : nil
        if s != self.switchOffer { self.switchOffer = s }
        if !levelChanged, drawnBlocked != blocked { objectWillChange.send() }     // a full limit reset: drawn again
        drawnBlocked = blocked
        if notice != self.switchNotice {
            self.switchNotice = notice
            // another note (a switch ended, a new one began): shown, whatever was hidden before
            switchNoteHidden = false
            // a new switch (or a sign-in again) begins: the line left by the last one ("Main is on … now.") would
            // contradict the waiting note, so it goes at once
            if case .waiting? = notice { accountNote = nil }
        }
        // a limit that reset lets the queued messages go (they were only waiting for it); a held queue (queueHeld: the
        // chat moved, ended or failed) never goes on by itself, whatever this refresh found
        pumpQueue()
    }

    // MARK: talking to Claude Code

    private func ask(_ q: String, images: [QCImage] = [], files: [QCFile] = []) {
        guard let first = target else { fail(.noProfile); return }
        let gen = generation
        messageSent = false
        sawTooLong = false
        resolveClaude { [weak self] path in
            guard let self, gen == self.generation else { return }
            guard let path else { self.fail(.notInstalled); return }
            // the folder may have changed account since the chat last looked: its file is read again (off the main thread)
            self.freshTarget(first.profileID) { fresh in
                guard gen == self.generation, let i = self.turns.indices.last, self.turns[i].busy else { return }     // stopped meanwhile
                // the profile is gone (removed while the folder was being read): nothing to ask on
                guard fresh != nil else { self.fail(.noProfile); return }
                if let fresh, fresh != self.target {
                    let was = self.target
                    self.target = fresh
                    // the folder moved to another account or seat: the account line starts over and says where it is
                    if AccountBook.anotherSeat(was?.account, was?.email, fresh.account, fresh.email) {
                        self.forgetAccount()
                        self.accountNote = .isOn(fresh.name, address: fresh.email)
                    }
                }
                guard let target = self.target else { self.fail(.noProfile); return }
                self.start(q, images: images, files: files, path: path, target: target)
            }
        }
    }

    /// `keyRead`: the key was read for this start (off the main thread: `secret`, nil when it couldn't be).
    private func start(_ q: String, images: [QCImage], files: [QCFile], path: String, target: QuickChatTarget,
                       keyRead: Bool = false, secret: String? = nil) {
        // on the profile's API key? "Always" from the chat's first message; the plan's limit being full when "When the plan's
        // limit is full" is chosen; or the chat already goes on with the key (it stays on it until it ends)
        let use = keyUse(target.profileID)
        let firstMessage = turns.count <= 1
        let planFull = level?.current().heldBack != nil
        let wasOnKey = onKey
        let useKey = APIKeyPolicy.runsOnKey(use: use, hasKey: keys.has(target.profileID), status: keys.status(target.profileID),
                                            sticky: onKey, firstMessage: firstMessage, planFull: planFull, freeOption: freeOption)
        var cmd = QuickChatCommand(claude: path, configDir: target.configDir, isDefaultDir: target.isDefaultDir,
                                   workFolder: target.workFolder, model: resolvedModel.value, effort: effectiveThinking.effort, web: web,
                                   instructions: instructions)
        var key = keyFor(path, target, onKey: useKey)
        // (target is the folder as read just now, freshTarget: the process must still be its account)
        let goesOn = process?.isRunning == true && key == processKey && (trail == nil || processOnTarget)
        if useKey, !goesOn {
            // a new run on the key: the one place the key is read, into that run's environment (QuickChatCommand.apiKey) and
            // nowhere else, and off the main thread. A message that goes on in the running run never reads it.
            guard keyRead else {
                let gen = generation, id = target.profileID, epoch = keys.epoch(id)
                keys.readSecret(id) { [weak self] read in
                    guard let self, gen == self.generation, self.turns.last?.busy == true else { return }      // stopped meanwhile
                    // the key was replaced or removed while it was read: look again with the key as it is now
                    if self.keys.epoch(id) != epoch { self.start(q, images: images, files: files, path: path, target: target); return }
                    self.start(q, images: images, files: files, path: path, target: target, keyRead: true, secret: read)
                }
                return
            }
            if secret == nil { fail(.keyFailed(text: APIKeyWords.keyUnreadable + " " + APIKeyWords.checkInSettings)); return }
            cmd.apiKey = secret
        }
        // what goes along with this message when the chat moves onto the key with turns behind it
        var history: [QuickChatTurn] = []
        if goesOn {
            if cmd.model != appliedModel {
                if let id = process?.setModel(cmd.model) { modelRequests[id] = cmd.model }
                appliedModel = cmd.model
            }
            if cmd.effort != appliedEffort { process?.setThinking(cmd.effort); appliedEffort = cmd.effort }
        } else if useKey, turns.count > 1 || wasOnKey {
            // the chat goes on with the key: the same chat, with its own instructions and web setting (also a chat with only
            // this message so far, whose first answer the full limit refused). The conversation lives only in a running
            // `claude` and a key run is a new one, so the earlier turns go to it with this message
            closeProcess()
            history = turns.dropLast().filter { ($0.phase == .done || $0.phase == .stopped) && !$0.answer.isEmpty }
            if let why = launch(cmd, key: key, target: target, keyed: true) { fail(.stopped(detail: why)); return }
        } else {
            // another account, folder or `claude`, or none running: a new chat begins, so nothing said before is on
            // screen as if the new `claude` knew it. It starts from the custom instructions as Settings has them now
            // (a chat that goes on never does: it keeps the text it started with)
            takeInstructionsDefault()
            cmd.instructions = instructions; key = keyFor(path, target, onKey: useKey)
            closeProcess()
            if turns.count > 1, let last = turns.last {
                turns = [last]
                accountNote = (accountNote.map { $0 + .text(" ") } ?? QCWords()) + .text("New chat; nothing from the last one was carried over.")
            }
            if let why = launch(cmd, key: key, target: target, keyed: useKey) { fail(.stopped(detail: why)); return }
        }
        // the turn says whether it runs on the key (its footer and the header's tag), and the one line about it when the chat
        // moves onto the key or begins on it
        onKey = useKey
        if let i = turns.indices.last {
            turns[i].onKey = useKey
            if !useKey { turns[i].keyNote = nil }
            else if turns[i].keyNote == nil {
                if let n = keyNoteNext { turns[i].keyNote = n }
                else if !wasOnKey, use == .always, firstMessage {
                    turns[i].keyNote = QuickChatKeyNote(text: APIKeyWords.startNote(profile: target.name), above: true)
                } else if !wasOnKey, planFull {
                    turns[i].keyNote = QuickChatKeyNote(text: APIKeyWords.fullNote(level?.current().heldBack?.window), above: false)
                }
            }
        }
        keyNoteNext = nil
        idleTimer?.invalidate()
        // queued: the line is written off the main thread; a write that then fails comes back through onSendFailed
        // the words and the pictures in the order written: a picture with a chip in the text sits where its chip is
        var parts = QCAnchorText.parts(q, images: images, files: files)
        if !history.isEmpty {
            parts = QuickChatHistory.parts(earlier: history.map { (QCAnchorText.parts($0.question, images: $0.images, files: $0.files), $0.answer) }, then: parts)
        }
        messageSent = process?.send(parts: parts) == true
        if messageSent {
            let held = history.reduce(0) { $0 + $1.images.reduce(0) { $0 + $1.base64Size } + $1.files.reduce(0) { $0 + $1.size } }
            sentImageBytes += held + images.reduce(0) { $0 + $1.base64Size } + files.reduce(0) { $0 + $1.size }
            sentPages += history.reduce(0) { $0 + $1.files.reduce(0) { $0 + ($1.pages ?? 0) } } + files.reduce(0) { $0 + ($1.pages ?? 0) }
            sentText += history.reduce(0) { $0 + $1.files.reduce(0) { $0 + $1.textBytes } } + files.reduce(0) { $0 + $1.textBytes }
        }
        else { fail(.stopped(detail: "Claude Code didn't take the message.")) }
    }

    /// The same `claude` while what it runs on is the same: the conversation lives only in it. The model and thinking
    /// aren't part of the key, they're changed in the running one. The account's id (AccountBook.processAccount), not just
    /// its address: two accounts may share one, and must not share a running claude; two seats of one account are told
    /// apart by processOn (an entry whose seat becomes known keeps its chat). Web links and search is part of it too: the
    /// tools are
    /// fixed when `claude` starts, so a message in a chat whose setting differs from its process starts a new chat. So are
    /// the custom instructions, which sit in its system prompt (QuickChatCommand.processKey); they differ from the process's
    /// only for a bar with nothing on screen, since an open chat keeps its own.
    private func keyFor(_ path: String, _ target: QuickChatTarget, onKey: Bool = false) -> String {
        QuickChatCommand.processKey(claude: path, configDir: target.configDir, workFolder: target.workFolder,
                                    account: AccountBook.processAccount(target.account) ?? target.email ?? "", web: web, instructions: instructions,
                                    onKey: onKey, keyEpoch: keys.epoch(target.profileID))
    }

    /// A new `claude` for the target, asked at once for the account's models and limits (nothing goes to a model). One on the
    /// API key (`keyed`) is asked for no limits (a key has none of the plan's) and has no account to track.
    /// Why it couldn't start, or nil.
    private func launch(_ cmd: QuickChatCommand, key: String, target: QuickChatTarget, keyed: Bool = false) -> String? {
        let p = QuickChatProcess(cmd)
        p.onEvent = { [weak self, weak p] e in guard let self, let p, p === self.process else { return }; self.handle(e) }
        p.onExit = { [weak self, weak p] status, tail in
            guard let self, let p, p === self.process else { return }
            self.exited(status, tail)
        }
        p.onSendFailed = { [weak self, weak p] in
            guard let self, let p, p === self.process, self.messageSent, self.sendFailedWork == nil else { return }
            // a write that breaks is usually a `claude` that is dying, and its own report (exit code, stderr) says why:
            // that arrives a moment later (exited() takes this wait over), so the generic line comes only if it doesn't
            let w = DispatchWorkItem { [weak self, weak p] in
                guard let self, let p, p === self.process else { return }
                self.sendFailedWork = nil
                guard self.messageSent else { return }
                self.messageSent = false
                self.fail(.stopped(detail: "Claude Code didn't take the message."))
            }
            self.sendFailedWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.sendFailedWait, execute: w)
        }
        // the record right before the process starts (a switch while it starts then shows as one: the bracket's first look)
        let opened = keyed ? nil : FolderRecords.bracket(ClaudeFolder.auth(target.configDir))
        do { try p.start() } catch { return "Claude Code couldn't start: \(error.localizedDescription)" }
        process = p
        processKeyed = keyed
        processKeyEpoch = keyed ? keys.epoch(target.profileID) : 0
        keyCost.reset()
        p.initialize()          // the account's models, for the model and thinking bars (nothing goes to a model)
        usageRequests = []
        if !keyed { _ = askUsage(p) }            // its limits now, before anything is asked
        usageAsked = Date()
        processKey = key
        appliedModel = cmd.model
        confirmedModel = cmd.model
        appliedEffort = cmd.effort
        // the record as the process started, until it says who it is (initialize); a run on the key is no
        // account's: what it reports is never put on the folder's account
        bracket = opened
        trail = keyed ? nil : ProcessTrail(launchedOn: opened?.before)
        return nil
    }

    /// The bar opened: its `claude` starts now (the one the chat then uses, not an extra one), so the account's limits
    /// arrive before anything is asked; with nothing asked it ends after 3 minutes. One already running is asked for
    /// them again, at most once a minute. Nothing goes to a model either way, and it starts no MCP servers or hooks
    /// (--strict-mcp-config, no setting sources); a `claude` that can't start says so only when a message is sent.
    func warm() {
        if let p = process, p.isRunning {
            // a run on the API key has no plan numbers to ask for
            if processKeyed { return }
            // one still on the account the folder had before (it was answering when the switch landed): its numbers
            // aren't this account's, so it goes and a new one starts below (the chat couldn't go on there anyway)
            if !working, !processOnTarget { closeProcess() }
            else {
                if Date().timeIntervalSince(usageAsked) >= Self.usageAgainSeconds, askUsage(p) { usageAsked = Date() }
                return
            }
        }
        guard process == nil, !busy, target != nil else { return }
        let gen = generation
        resolveClaude { [weak self] path in
            guard let self, let path, gen == self.generation, self.process == nil, !self.busy, let t = self.target else { return }
            let cmd = QuickChatCommand(claude: path, configDir: t.configDir, isDefaultDir: t.isDefaultDir,
                                       workFolder: t.workFolder, model: self.resolvedModel.value, effort: self.effectiveThinking.effort,
                                       web: self.web, instructions: self.instructions)
            if self.launch(cmd, key: self.keyFor(path, t), target: t) == nil { self.armIdle(Self.warmIdleSeconds) }
        }
    }

    private func handle(_ e: QuickChatEvent) {
        lastEvent = Date(); spoken = true
        // about the account, not an answer: taken with or without a chat on screen (a `claude` started as the bar opened)
        switch e {
        case .models(let list, let who):
            // a run on the API key is no account's: its models and limits are never put on the profile's account
            if processKeyed { objectWillChange.send(); return }
            // who this `claude` is, in its own word: what it reports from now on is that account's
            trail?.said(SignedInAccount.process(who))
            // its models (the next message asks for the newest of the family), kept for the seat they are
            if let t = target {
                let other = numbersOwner.flatMap { AccountBook.owns(t.account, email: t.email, $0) ? nil : AccountKey($0) }
                ModelCatalog.shared.set(list, profile: t.profileID, account: AccountBook.processAccount(other ?? t.account))
            }
            objectWillChange.send()
            return
        case .usage(let u):
            // its limits now, for the account it is (the kit's numbersBelongTo): kept for that account also when the folder
            // has moved since, never put on the one it is on now
            guard let owner = numbersOwner, let t = target else { return }
            // the base the answer is applied on: the chat's own level, or what is kept for that account (the fields this
            // answer lacks stay as they were)
            var l = (AccountBook.owns(t.account, email: t.email, owner) ? level : numbersBase(t.profileID, owner)) ?? QuickChatLevel()
            // numbers given: kept even when they are the same, so they count as fresh again (an answer with no numbers,
            // `rate_limits` null, changes nothing and leaves the old ones as old as they were)
            let took = l.apply(usage: u)
            if took { reportLevel(l) }
            measure(took ? ClaudeMeter.of(u) : [], outcome: took ? .ok : u.available ? .empty : .noPlan)
            return
        case .control(let id, .some, _) where usageRequests.remove(id) != nil:
            // the limits refused with an error (its words stay here: another program is told only that it was no answer)
            measure([], outcome: .invalidResponse, stage: "answer")
            return
        case .cost(let total):
            // what a run on the key has cost: this answer's part of the process's total goes into the month's amount (what an
            // answer on the plan costs is not counted: it costs nothing here)
            guard processKeyed, let t = target else { return }
            let part = keyCost.added(by: total)
            // (a run started with a key that has since been replaced or removed spent that key's credit: not counted on the new one)
            if part > 0, processKeyCurrent { keys.addSpent(part, profile: t.profileID) }
            return
        case .limit where processKeyed:
            return          // a key has none of the plan's limits
        default: break
        }
        guard let i = turns.indices.last else { return }
        // what Claude Code still says about an answer Stop gave up on is dropped, up to its `done`
        switch stale.fate(of: e) {
        case .pass: break
        case .drop: return
        case .endsOne:
            if !stale.waiting {
                staleTimer?.invalidate(); staleTimer = nil
                if !busy { armIdle() }
            }
            return
        }
        switch e {
        case .started(_, let model):
            if !model.isEmpty { setModel(model, turn: i) }
        case .text(let t):
            // the answer begins: how long it thought before
            if turns[i].thinkingTitle != nil, turns[i].thinkingSeconds == nil, turns[i].answer.isEmpty, pending.isEmpty {
                turns[i].thinkingSeconds = Date().timeIntervalSince(turns[i].started)
            }
            // text again after a tool ran: the reply goes on in a new paragraph (the pieces are one answer, not the
            // last or the first message alone)
            if toolBreak {
                toolBreak = false
                pending += Self.paragraphGap(after: turns[i].answer + pending)
            }
            if turns[i].activity != nil { turns[i].activity = nil }
            pending += t
            scheduleFlush()
        case .tool(let line):
            // the reply so far is on screen first, then the tool's line under it
            flush()
            guard turns[i].busy else { return }
            // a call that opens the answer: the thinking before it ended here, so "Thought for 5 s" leaves the fetch out
            if turns[i].thinkingTitle != nil, turns[i].thinkingSeconds == nil, turns[i].answer.isEmpty {
                turns[i].thinkingSeconds = Date().timeIntervalSince(turns[i].started)
            }
            toolBreak = true; thinkBreak = true
            turns[i].activity = line
            scrollTick += 1
        case .thinking(let t):
            // thinking again after a tool ran: a new paragraph, not run on from the thinking before the call
            if thinkBreak {
                thinkBreak = false
                pendingThinking += Self.paragraphGap(after: turns[i].thinking + pendingThinking)
            }
            pendingThinking += t
            scheduleFlush()
        case .message(let text, let model, let error):
            if !model.isEmpty, !model.hasPrefix("<") { setModel(model, turn: i) }
            if model.hasPrefix("<"), QuickChatParse.isTooLong(text) {
                // Claude Code's own message (the synthetic model, never the model's words) says the conversation outgrew the
                // model: noted whatever its error field or the result's is_error say, and the answer ends the chat
                sawTooLong = true
                if turns[i].answer.isEmpty, pending.isEmpty { turns[i].problem = .refused(text: text) }
            } else if processKeyed, error != nil || model.hasPrefix("<"), QuickChatParse.isKeyProblem(error: error, text: text) {
                // the key was refused (not accepted, or its credit is used up): the key is the one at fault, never the
                // folder's sign-in
                turns[i].problem = .keyFailed(text: APIKeyWords.keyDidNotWork + " " + APIKeyWords.checkInSettings)
            } else if error == "authentication_failed", let target, !processKeyed {
                turns[i].problem = .notSignedIn(profile: target.name, id: target.profileID)
                if let u = numbersOwner { authResult(target.profileID, u, true) }
            } else if !processKeyed, error != nil || model.hasPrefix("<"), QuickChatParse.isLimit(error: error, text: text) {
                // only an error message (or Claude Code's own, "<synthetic>") is read for limit words: an answer that
                // merely talks about a rate limit, a page summary say, is not one
                turns[i].problem = .limitFull
            } else if let error, turns[i].answer.isEmpty, pending.isEmpty {
                turns[i].problem = .refused(text: text.isEmpty ? error : text)
            }
        case .limit(let type, let used, let status, let resets):
            var l = level ?? QuickChatLevel()
            let before = l
            l.apply(type: type, used: used, status: status, resets: resets)
            if l != before { reportLevel(l) }       // a per-model week's event says nothing about the account's windows
            if let m = ClaudeMeter.of(event: type, used: used, status: status, resets: resets) { measure([m]) }
        case .done(let isError, let text, let ms, _):
            flush()
            guard turns[i].busy else { return }
            messageSent = false
            toolBreak = false; thinkBreak = false; turns[i].activity = nil
            turns[i].seconds = ms > 0 ? Double(ms) / 1000 : Date().timeIntervalSince(turns[i].started)
            if isError, turns[i].problem == nil, processKeyed, QuickChatParse.isKeyProblem(error: nil, text: text) {
                turns[i].problem = .keyFailed(text: APIKeyWords.keyDidNotWork + " " + APIKeyWords.checkInSettings)
            }
            if isError, turns[i].problem == nil, !processKeyed, QuickChatParse.isLimit(error: nil, text: text) { turns[i].problem = .limitFull }
            // too long: Claude Code's own synthetic message said so (sawTooLong), or the result is an error with those words
            // (the words of an answer that succeeded are never read: a page summary may talk about long prompts)
            let tooLong = sawTooLong || (isError && QuickChatParse.isTooLong(text))
            sawTooLong = false
            if isError || turns[i].problem != nil || tooLong {
                turns[i].phase = .failed
                if turns[i].problem == nil { turns[i].problem = .refused(text: text.isEmpty ? "Claude Code couldn't answer." : text) }
                // a full limit Claude Code refused on before it reported one: the account line says so too
                if turns[i].problem == .limitFull, level?.current().heldBack == nil {
                    var l = level ?? QuickChatLevel()
                    if l.refusedUntil == nil { l.refusedUntil = Date().addingTimeInterval(3600); l.refusedAt = Date() }
                    l.at = Date()
                    reportLevel(l)
                }
                // the plan's limit is full and the profile has a key to go on with ("When the plan's limit is full"): the
                // question that was refused goes on with the key, in this chat, instead of the stop
                // (unless a free way on is offered: Ask on … or Switch to …; the stop shows them, with "Use the API key" beside)
                if turns[i].problem == .limitFull, let t = target, onKey == false,
                   keyUse(t.profileID) == .whenFull, keys.has(t.profileID), keys.status(t.profileID) != .failed {
                    // the offers as the profiles are now (the level just reported reaches the model a moment later)
                    let now = offersNow?(t.profileID) ?? (offer, switchOffer)
                    if now.0 != nil || (now.1 != nil && switchNotice == nil) {
                        offer = now.0; switchOffer = now.1          // the stop shows them
                    } else {
                        goOnWithKey(turn: i)
                        return
                    }
                }
                if case .keyFailed? = turns[i].problem, let t = target {
                    if processKeyCurrent { keys.setStatus(.failed, profile: t.profileID) }      // never a new key's: the old one failed
                    // the key is in this `claude`'s environment: a new one reads the key as Settings has it after it is put right.
                    // The chat is off the key until then (Try again goes by the setting again; a full plan then stops it as usual)
                    onKey = false
                    closeProcess()
                }
            } else {
                if turns[i].answer.isEmpty { turns[i].answer = text }
                turns[i].phase = .done
                if let t = target, let u = numbersOwner { authResult(t.profileID, u, false) }      // it signed in fine
                if processKeyCurrent, let t = target { keys.setStatus(.works, profile: t.profileID) }      // the key was accepted
            }
            // a run on a key that was replaced or removed while it answered ends with that answer: a removed key doesn't stay in
            // a running `claude`'s environment (a replaced one is another run: the next message starts it on the new key)
            if processKeyed, !processKeyCurrent { closeProcess() }
            // the limits after this answer (rate_limit_event stays as the fallback); a run on the key has none of the plan's to ask
            if !processKeyed, let p = process, askUsage(p) { usageAsked = Date() }
            // the chat may have ended meanwhile (reporting the level can refresh the profile): nothing more to draw
            guard turns.indices.contains(i) else { return }
            scrollTick += 1
            // a `claude` that says it isn't signed in is let go: Retry (after signing in) asks in a new chat
            if case .notSignedIn? = turns[i].problem { endChat(.failed) }
            // the conversation outgrew the model (the API's "prompt is too long", Claude Code's "Prompt is too long"):
            // every later message in it would fail the same way, so the chat ends here; Retry asks in a new chat
            else if tooLong { endChat(.tooLong) }
            else { armIdle() }
            if turns[i].phase == .failed { holdQueueAfter(turns[i].problem) }
            pumpQueue()          // the next queued message goes as this answer ends (unless the queue is held)
        case .control(let id, let error, _):
            // a refused `set_model` leaves the model Claude Code confirmed last answering, so the next message asks again
            if let asked = modelRequests.removeValue(forKey: id) {
                if error == nil { confirmedModel = asked }
                else if appliedModel == asked { appliedModel = confirmedModel }
            }
        case .models, .usage, .cost, .ignored:
            break
        }
    }

    /// The account the running `claude`'s reports belong to now (AccountBook.numbersOwner, the kit's numbersBelongTo with
    /// its trail): its own `initialize` word's account, with the launch record's ids when it named the seat it started on;
    /// while it said nothing, the folder's account while the folder still names the seat it started on. nil: nothing
    /// running, or nobody's (the report is dropped).
    private var numbersOwner: SignedInAccount? {
        guard let t = target, let trail else { return nil }
        return AccountBook.numbersOwner(record: ClaudeFolder.account(t.configDir), trail: trail)
    }

    /// The running `claude` is the account the folder is on now, and the chat's (AccountBook.processOn): the conversation
    /// lives only in that process, so the chat goes on only then.
    private var processOnTarget: Bool {
        guard let t = target, let trail else { return false }
        return AccountBook.processOn(record: ClaudeFolder.account(t.configDir), trail: trail, target: t.account, targetEmail: t.email)
    }

    /// What Claude Code said about its limits is the account the `claude` is (numbersOwner), kept for that account: an
    /// answer that arrives after the folder moved to another account stays that account's, never the new one's. The
    /// account line shows it while the target is that account.
    private func reportLevel(_ l: QuickChatLevel) {
        guard let t = target, let u = numbersOwner else { return }
        if AccountBook.owns(t.account, email: t.email, u) { level = l }
        levelReported(t.profileID, u, l)
    }

    /// The same for the other usage readers on this Mac: what was said, with the record as this `claude` started and its own word
    /// (SharedUsage looks at the record once more and drops what isn't proven to be one account's).
    private func measure(_ meters: [ClaudeMeter], outcome: SourceCheck.Outcome = .ok, stage: String? = nil) {
        guard !processKeyed, target != nil, let trail, let bracket else { return }
        measured(.init(bracket: bracket, word: trail.word, meters: meters, outcome: outcome, stage: stage, at: Date()))
    }

    /// The model an answer came from, as Claude Code says it. It names the chosen family's model only when it is that family: a
    /// `set_model` Claude Code refused leaves the old model answering, and that name isn't the new choice's.
    private func setModel(_ id: String, turn i: Int) {
        let name = QuickChatParse.modelName(id)
        turns[i].model = name
        if name.lowercased().hasPrefix(choice.rawValue) { knownModels[choice] = name }
    }

    private func exited(_ status: Int32, _ tail: String) {
        // the conversation lived only in this process: it is gone with it. What it printed last is drawn first.
        flush()
        closeProcess()
        guard !turns.isEmpty else { return }
        guard let i = turns.indices.last, turns[i].busy else { ended = ended ?? .closed; return }
        var detail = "claude exited with code \(status)"
        if !tail.isEmpty { detail += ": \(tail)" }
        fail(.stopped(detail: detail))
    }

    /// The chat ends: its `claude` goes and the turns stay on screen to read, with a line saying why. The next message
    /// (or Retry, which asks the last question) starts a new chat.
    private func endChat(_ kind: QuickChatEnd) {
        closeProcess()
        guard !turns.isEmpty else { return }
        ended = kind
    }

    /// 15 minutes with no message: the chat ends, window open or hidden.
    private func armIdle(_ seconds: TimeInterval = QuickChatModel.idleSeconds) {
        idleTimer?.invalidate()
        let t = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self else { return }
            // messages are waiting (a held queue, a limit): not idle, looked at again a while later
            if self.working { self.armIdle(seconds); return }
            guard self.process != nil, !self.stale.waiting else { return }
            self.endChat(.idle)
        }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        idleTimer = t
    }

    /// Stop was asked and Claude Code hasn't ended the answer: the chat ends instead of hanging on it. It is silence that
    /// counts: 5 seconds with nothing from `claude`, or 20 while it has not said anything yet (a cold start); every line
    /// it prints, the aborted answer's included, starts the wait over; but never more than a minute in all.
    private func armStale() {
        staleTimer?.invalidate()
        let from = Date()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            guard let self, self.stale.waiting else { timer.invalidate(); return }
            let limit = self.spoken ? Self.stopSeconds : Self.coldStopSeconds
            guard Date().timeIntervalSince(max(self.lastEvent, from)) >= limit || Date().timeIntervalSince(from) >= 60 else { return }
            timer.invalidate()
            if self.busy { self.fail(.stopped(detail: "Claude Code didn't stop the answer in time.")) } else { self.endChat(.stopped) }
        }
        RunLoop.main.add(t, forMode: .common)
        staleTimer = t
    }

    private func fail(_ p: QuickChatProblem) {
        guard let i = turns.indices.last, turns[i].busy else {
            if turns.isEmpty { barProblem = p }
            return
        }
        // nothing asked yet and Claude Code isn't there: the bar says so and keeps the question
        // (with messages queued behind it, the failure stays on screen instead: the queue holds, nothing is lost)
        if p == .notInstalled || p == .noProfile, turns.count == 1, turns[i].answer.isEmpty, queued.isEmpty {
            field = QCAnchorText.restored(turns[i].question, images: turns[i].images)
            images = turns[i].images
            files = turns[i].files
            turns = []
            barProblem = p
            return
        }
        turns[i].phase = .failed
        turns[i].problem = p
        turns[i].activity = nil
        turns[i].seconds = Date().timeIntervalSince(turns[i].started)
        scrollTick += 1
        holdQueueAfter(p)
        defer { pumpQueue() }          // the next queued message goes unless this failure holds the queue (queueHeld)
        // `claude` stopped or isn't signed in: its conversation is gone, Retry asks this question in a new chat
        switch p {
        case .stopped, .notSignedIn: endChat(.failed)
        default: break
        }
    }

    private func closeProcess() {
        idleTimer?.invalidate(); idleTimer = nil
        staleTimer?.invalidate(); staleTimer = nil
        sendFailedWork?.cancel(); sendFailedWork = nil
        stale.reset()
        messageSent = false
        sentImageBytes = 0          // the conversation that held them is gone with its process
        sentPages = 0; sentText = 0; sawTooLong = false
        spoken = false; lastEvent = .distantPast
        modelRequests = [:]
        process?.onEvent = { _ in }
        process?.onExit = { _, _ in }
        process?.onSendFailed = {}
        process?.stop()
        process = nil
        processKey = ""
        trail = nil; bracket = nil
        processKeyed = false
        keyCost.reset()
        // (a drawing still waited for is for the pieces dropped here: the next answer's first piece asks for its own, at once)
        flushWork?.cancel(); flushWork = nil; pace = StreamPace()
        pending = ""; pendingThinking = ""; toolBreak = false; thinkBreak = false
    }

    /// Answer pieces are drawn together, 45 times a second at most (StreamPace).
    private func scheduleFlush() {
        guard flushWork == nil else { return }
        let w = DispatchWorkItem { [weak self] in self?.flush() }
        flushWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + pace.delay(ProcessInfo.processInfo.systemUptime), execute: w)
    }

    private func flush() {
        flushWork?.cancel(); flushWork = nil
        guard let i = turns.indices.last, !pending.isEmpty || !pendingThinking.isEmpty else { return }
        pace.drew(ProcessInfo.processInfo.systemUptime)
        if turns[i].busy {
            // one change of `turns`, so that what watches it is told once
            var t = turns[i]
            if !pending.isEmpty { t.append(answer: pending); t.phase = .streaming }
            t.thinking += pendingThinking
            turns[i] = t
            if !pending.isEmpty { scroll.textArrived() }
            scrollTick += 1
        }
        pending = ""; pendingThinking = ""
        // once the run loop has nothing left to do for it, after SwiftUI's layout and the commit to the screen (both observers of its rest too)
        let o = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, .max) { [weak self] _, _ in
            self?.pace.settled(ProcessInfo.processInfo.systemUptime)
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
    }

    /// Shut down (cl_quick quits).
    func shutdown() { closeProcess() }
}

// MARK: - The controller

/// Where a fit() try starts from, to tell a repeat of a try that fell short from a new one.
struct FitTry: Equatable {
    var target, top, from, least, ideal: CGFloat
}

final class QuickChat {
    static let shared = QuickChat()

    let model = QuickChatModel()
    let store = ProfileStore.shared
    let switcher = AccountSwitcher.shared
    private(set) var settings = QuickChatSettings.load()
    private var panel: QuickChatPanel?
    private var claudePath: String?
    private var looking: [(String?) -> Void] = []
    private var placed = false
    private weak var host: QuickChatHostingView?
    private var modeWatch: AnyCancellable?
    /// A key added, replaced or removed in Settings: the chat looks again at what it may use.
    private var keyWatch: AnyCancellable?
    /// The chat's height as the user left it (for this run, like the place and the width). nil: the first height.
    private var chatHeight: CGFloat?
    /// The panel's top edge as it was when the bar turned into the chat (or back): fit() puts it back.
    private var topAnchor: CGFloat?
    /// How much taller than its content the user made the bar (for this run).
    private var barExtra: CGFloat = 0
    /// Whether the panel is already sized for the chat: from then on the size is the user's, and fit() leaves it alone.
    private var sizedForChat = false
    /// Whether fit() already scheduled its one more try for a frame that stayed short of its target (set when it does,
    /// reset when a fit reaches its target or the content changes): no loop.
    private var fitRetried = false
    /// The start of the last fit() try that fell short of its target (nil: the last one reached it, or none yet).
    private var fitMiss: FitTry?
    /// The bar's height as the last fit() left it: a taller frame than this at the next fit() is growth that macOS did itself
    /// (the content's least height rose, the top edge staying), which may have put the bottom below the visible frame.
    private(set) var lastFitHeight: CGFloat?
    private let hotKey = QuickChatHotKey()
    /// The shortcut: "on", or why it isn't registered; nil while it's turned off. Shown in Settings.
    private(set) var shortcutState: String?
    /// Opens Settings (main.swift), on a profile's card or General.
    var openSettings: (String?) -> Void = { _ in }
    /// Opens Settings on a profile's card with its Add an account… sign-in under way (main.swift).
    var openAddAccount: (String) -> Void = { _ in }

    var isOpen: Bool { panel?.isVisible == true }

    func start() {
        model.choice = settings.model
        model.thinking = settings.thinking
        model.web = settings.webLinks
        model.instructions = settings.instructions
        AddressPrivacy.shared.apply(settings)
        model.resolveClaude = { [weak self] done in self?.resolveClaude(done) ?? done(nil) }
        model.hide = { [weak self] in self?.hide() }
        model.shotWindow = { [weak self] show in self?.shotWindow(show) }
        model.find.turns = { [weak self] in self?.model.turns ?? [] }
        model.find.onClosed = { [weak self] in self?.panel?.focusField() }
        model.quick.model = model
        model.escape = { [weak self] in self?.escape() }
        model.dictate = { [weak self] on in self?.dictate(on) }
        model.dictateNow = { [weak self] in self?.dictate(false, graceful: false) }
        dictationWatch.onExit = { [weak self] in self?.dictationExited() }
        dictationWatch.onEnter = { [weak self] in self?.dictationEntered() }
        model.inputSourceIsDictation = { [weak self] in QCDictation.inputSourceIsDictation(self?.panel?.firstResponder) }
        model.commitComposition = { [weak self] in (self?.panel?.firstResponder as? NSTextView)?.unmarkText() }
        model.openSettings = { [weak self] id in self?.openSettings(id) }
        model.openAddAccount = { [weak self] id in self?.openAddAccount(id) }
        model.switchProfile = { [weak self] p, a in
            guard let self else { return }
            // the menu's switch is the menu bar's (origin .settings): when it lands a new chat is on the profile with the draft kept
            // and nothing sent; only the limit-full "Switch to X…" offer (model.switchTo) continues the chat's own question
            self.switcher.confirmAndSwitch(p, key: a.key, email: a.email, origin: .settings)
            self.panel?.makeKey()
        }
        model.defaults = { [weak self] in self?.settings ?? .init() }
        keyWatch = model.keys.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.model.keysChanged() } }
        model.pickable = { [weak self] in
            guard let self else { return [] }
            return self.store.profiles.filter(\.inPicker).map { ($0, self.store.pickerLevel(of: $0)) }
        }
        model.pickProfile = { [weak self] id in self?.move(to: id) }
        // refresh() may end the chat (profile removed, account or folder changed): never from inside the answer's own handling
        model.fieldChanged = { [weak self] in DispatchQueue.main.async { self?.fit() } }
        model.numbersBase = { [weak self] id, account in self?.store.base(id, for: account) }
        model.offersNow = { [weak self] id in
            guard let self, let p = self.store.profile(id) else { return (nil, nil) }
            return self.freeOptions(of: p)
        }
        model.levelReported = { [weak self] id, account, l in
            self?.store.record(id, account: account, l)
            DispatchQueue.main.async { self?.refresh() }
        }
        model.measured = { [weak self] m in if let store = self?.store { SharedUsage.shared.publish(m, store: store) } }
        // the flag is only set or cleared here (the store publishes it to Settings); no refresh, so nothing ends the chat
        model.authResult = { [weak self] id, account, failed in self?.store.authResult(id, account: account, failed: failed) }
        model.switchTo = { [weak self] o in
            guard let self, let id = self.model.target?.profileID, let p = self.store.profile(id) else { return }
            self.switcher.confirmAndSwitch(p, key: o.key, email: o.email, origin: .chat)
            self.panel?.makeKey()
        }
        model.signInAgain = { [weak self] in
            guard let self, let id = self.model.target?.profileID, let p = self.store.profile(id) else { return }
            self.switcher.tryAgain(p, origin: .chat)
        }
        model.dropSwitch = { [weak self] in
            if let id = self?.model.target?.profileID { self?.switcher.drop(id) }
        }
        model.signIn = { [weak self] id in
            guard let self, let p = self.store.profile(id) else { return }
            self.switcher.signIn(folder: p.path)
        }
        model.freshTarget = { [weak self] id, done in
            guard let self, let p = self.store.profile(id) else { done(nil); return }
            ClaudeFolder.reload([p.path]) { _ in
                self.store.noteAccount(of: id)
                done(self.store.profile(id).map(QuickChatTarget.init))
                self.refresh()          // the account line, offers and notices of the account now in use
            }
        }
        switcher.onOutcome = { [weak self] goal, outcome in self?.switched(goal, outcome) }
        NotificationCenter.default.addObserver(forName: AccountSwitcher.changed, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        hotKey.onPress = { [weak self] in self?.toggle() }
        // "Reopen cl_quick": the copy being replaced lets the shortcut go before this one starts, but it may still be quitting,
        // so the shortcut is taken once this copy is alone (at once with no other copy, at the latest after about 5 s)
        // (tied to `shortcutAttempt`: a shortcut applied, or paused for a recording, in the meantime wins over this late call)
        let first = shortcutAttempt
        QCInstances.whenAlone { [weak self] _ in
            guard let self, first == self.shortcutAttempt else { return }
            self.applyShortcut()
        }
        model.releaseShortcut = { [weak self] in self?.shortcutAttempt += 1; self?.hotKey.unregister() }
        model.restoreShortcut = { [weak self] in self?.applyShortcut() }
    }

    /// A switch begun in the chat ended. On the account wanted: a new chat on the same profile sends what was typed;
    /// on another one, the notice says so. A switch begun in Settings only updates the account line.
    private func switched(_ goal: SwitchGoal, _ outcome: SwitchOutcome) {
        guard goal.origin == .chat, outcome == .reached, !goal.again, model.target?.profileID == goal.profileID,
              let p = store.profile(goal.profileID) else { refresh(); return }
        // what is queued waits while the new account lands (refresh() would let it go before continueSwitched starts the
        // new chat, which then threw it away); continueSwitched lets it go on, the user having asked for this switch
        model.holdQueue()
        model.forgetAccount()
        model.target = QuickChatTarget(p)          // the account signed in now: its address and uuid, for the next `claude`
        refresh()
        model.continueSwitched(note: .isOn(p.name, address: model.target?.email ?? goal.wantedEmail))
        if !isOpen { open(profile: p.id) }
    }

    /// Settings changed (the settings window): the shortcut is registered again and the next new chat uses the defaults
    /// (web links and search too; a bar with no chat on screen takes it at once). The custom instructions are saved on every
    /// key typed, so a change of them alone leaves the shortcut registered (it is not let go and taken again per key);
    /// they reach an empty bar at once and otherwise the next new chat.
    func settingsChanged(_ s: QuickChatSettings) {
        var rest = s; rest.instructions = settings.instructions
        let onlyInstructions = s.instructions != settings.instructions && rest == settings
        let voiceChanged = s.voiceInput != settings.voiceInput || s.voiceLanguage != settings.voiceLanguage
            || s.holdToTalk != settings.holdToTalk
        settings = s
        s.save()
        AppUpdates.shared.isOn = s.checkForUpdates
        if voiceChanged { refreshVoiceEngine() }          // the mic shows what its next start would use
        model.webSettingChanged(s.webLinks)
        model.instructionsSettingChanged(s.instructions)
        if onlyInstructions { return }
        AddressPrivacy.shared.apply(s)
        applyShortcut()
    }

    /// Remove cl_quick data… clears the custom instructions with the rest of cl_quick's own data: settings.json goes to the
    /// Trash with them, and nothing here keeps the text (nothing is saved on the way, which would write the file again).
    func clearInstructions() {
        settings.instructions = ""
        model.instructionsSettingChanged("")
    }

    /// The free ways on from a profile whose limit is full: the other profile with the most room (Ask on …), and the profile's
    /// own standby account (Switch to …).
    private func freeOptions(of p: Profile) -> (QuickChatOffer?, QuickChatSwitchOffer?) {
        // the most room first; one with no fresh numbers comes after, as it may have room too (old numbers say nothing:
        // shownLevel leaves them out)
        let others = store.profiles.filter { $0.inPicker && $0.id != p.id }
            .compactMap { o -> QuickChatOffer? in
                guard let l = store.shownLevel(of: o) else { return QuickChatOffer(profileID: o.id, name: o.name, used: nil) }
                let d = l.current()
                guard d.heldBack == nil else { return nil }
                return QuickChatOffer(profileID: o.id, name: o.name, used: d.binding?.p)     // its fuller window
            }
            .sorted { ($0.used ?? 101) < ($1.used ?? 101) }
        // the profile's own standby account seen most recently. A standby account shows no usage (one folder holds one
        // sign-in, so its limits aren't known here), so none is picked or described by numbers kept from its last time
        // in use
        let standby = store.standby(p).first.map { QuickChatSwitchOffer(key: $0.key, email: $0.email) }
        return (others.first, standby)
    }

    /// The chat's profile, its account and its level now, and while its limit is full the profile with the most room.
    func refresh() {
        guard let id = model.target?.profileID, store.profile(id) != nil else {
            model.profileRemoved()
            model.update(target: nil, level: nil, offer: nil)
            return
        }
        store.noteAccount(of: id)
        guard let p = store.profile(id) else { return }
        // the profile uses another folder (or work folder) than the chat's: its `claude` is on the old one, so a new chat
        // starts. While an answer is on its way the next message meets the same rule in start().
        let now = QuickChatTarget(p)
        var restarted = false
        if let old = model.target, old.profileID == id, old.configDir != now.configDir || old.workFolder != now.workFolder, !model.busy {
            model.folderChanged(to: now)
            restarted = true
        }
        // the folder is on another account than the chat's (a switch from Settings, a sign-in as someone else, Sign in
        // again…, or one outside cl_quick): a chat belongs to its account, so a new chat starts and says so
        if let old = model.target, old.profileID == id, AccountBook.anotherSeat(old.account, old.email, now.account, now.email), !model.busy {
            model.accountChanged(to: now)
            restarted = true
        }
        let free = freeOptions(of: p)
        let notice: QuickChatSwitchNotice? = switcher.waiting[id].map { .waiting(wanted: $0.wantedEmail) }
            ?? switcher.ended[id].map { .ended($0) }
        // only fresh numbers: older ones never draw the account full or offer elsewhere (warm() asks for new ones)
        model.update(target: now, level: store.shownLevel(of: p), offer: free.0,
                     switchOffer: free.1, notice: notice)
        // a new account or folder (a switch landed, open or hidden): its `claude` starts, so its limits are there by the
        // time the bar shows (a cold start takes about 12 s); with nothing asked it ends after 3 minutes
        if restarted { model.warm() }
    }

    func toggle() { isOpen ? hide() : open() }

    private var shortcutAttempt = 0

    private func applyShortcut() {
        hotKey.unregister()
        shortcutAttempt += 1
        // a shortcut that could never have been kept (a hand-edited settings.json): the standard one instead
        if settings.shortcut.refused != nil { settings.shortcut = .standard }
        // (not while only checking: `Files.readOnly`, so a check never takes the shortcut from the installed app)
        shortcutState = settings.shortcutOn && !Files.readOnly ? (hotKey.register(settings.shortcut) ?? "on") : nil
        // the key held by an earlier copy of cl_quick that is still quitting (after "Reopen cl_quick"): one more try, once
        // it has gone (and not if the shortcut was applied again meanwhile)
        if hotKey.takenByAnother, QCInstances.others() > 0 {
            let attempt = shortcutAttempt
            QCInstances.whenAlone { [weak self] alone in
                guard let self, alone, attempt == self.shortcutAttempt else { return }
                self.shortcutState = self.hotKey.register(self.settings.shortcut) ?? "on"
            }
        }
    }

    /// While a new shortcut is recorded the current one is let go, so any keys can be pressed; then it's back.
    func pauseShortcut(_ paused: Bool) { if paused { shortcutAttempt += 1; hotKey.unregister() } else { applyShortcut() } }

    /// Opens the bar (or the chat as it was) over whatever is in front. `profile`: chat on that one.
    /// The shortcut names none: a chat under way stays on its profile, a new one goes to the default profile.
    func open(profile: String? = nil) {
        // a chat that ended while away is gone: a fresh bar, ready to type (warm() below asks for the limits anew)
        model.leaveEnded()
        let list = store.profiles
        let wanted = profile ?? (model.isWindow ? model.target?.profileID : nil) ?? settings.defaultProfile
        let pick = list.first { $0.id == wanted } ?? list.first
        if let t = model.target, let p = pick, t.profileID != p.id { model.newChat(); model.forgetAccount() }
        // the same profile keeps its target: refresh() sees whether its folder moved to another account since
        if model.target?.profileID != pick?.id { model.target = pick.map(QuickChatTarget.init) }
        refresh()
        if pick != nil, model.barProblem == .noProfile { model.barProblem = nil }
        shotHid = false         // opened by hand during a screenshot: nothing is left to bring back
        let p = panel ?? makePanel()
        // where the user left it stays (for this run); the first time, or when that place is on no screen now: centred
        if !placed || !isOnScreen(p) { place(p); placed = true }
        clampToScreen(p)
        p.orderFrontRegardless()
        WaitingModel.shared.recheck()          // Waiting on you: every row's process looked at again as the panel opens
        QCInlinePages.shared.scheduleUpdate()          // the page in view goes live again (InlinePage.swift)
        // the first keystroke after the shortcut goes into the field, with another app active too (the panel is
        // non-activating: it becomes key without bringing cl_quick forward). Now, and once more after SwiftUI's layout
        // pass, for a field that is made (or remade, bar ⇄ chat) only then.
        p.makeKey()
        p.focusField()
        model.focusTick += 1
        DispatchQueue.main.async { [weak p] in
            guard let p, p.isVisible else { return }
            if !p.isKeyWindow { p.makeKey() }
            p.focusField()
        }
        store.reload(pick.map { [$0.id] })      // the account may have changed since: read off the main thread, drawn again
        if claudePath == nil { resolveClaude { _ in } }   // look early, off the main thread
        model.warm()            // its `claude` starts now (or is asked again): the account's limits come before any message
        refreshVoiceEngine()    // the mic shows which engine its next start would use
    }

    /// The Services entry "Ask cl_quick" (Service.swift): opens the bar, or the chat as it is, with the selected text in
    /// the field as a quote, ready to edit and not sent; text already in the field stays above it.
    func openWith(text: String) {
        open()          // (a chat that ended is gone by now, so the field read below is the one the quote goes into)
        let r = QCServiceProvider.field(existing: model.field, selection: QCAnchorText.scrubbed(text))
        model.field = r.text
        if r.cut { model.dictationNote = QCServiceProvider.capNote }
        else if model.dictationNote == QCServiceProvider.capNote { model.dictationNote = nil }
    }

    /// The profile picker: a new chat on that profile; what you typed stays.
    private func move(to id: String) {
        guard let p = store.profile(id), p.id != model.target?.profileID else { return }
        model.newChat(keepField: true)
        model.forgetAccount()
        model.target = QuickChatTarget(p)
        refresh()
        if isOpen { model.warm() }          // that profile's `claude`, and its limits
    }

    func hide() {
        QCImageViewer.shared.close()            // the picture viewer's lightbox goes with the panel (its marks are kept in their pictures)
        shotHid = false         // hidden by hand during a screenshot: it stays hidden
        model.find.close()                      // the find bar and its text go with the panel (memory only)
        model.quick.hideBar()
        if model.dictation != .off { dictate(false, graceful: false) }     // Dictation doesn't go on into a hidden field
        panel?.orderOut(nil)
        QCInlinePages.shared.update()           // no page is in view now: the live one is photographed and let go
    }

    private var shotHid = false
    /// The camera key: the panel off the screen while the picture is taken (not `hide()`: the chat stays as it is), and
    /// back after it, if it was up and nobody has hidden or opened it since (`open()` and `hide()` clear `shotHid`).
    func shotWindow(_ show: Bool) {
        guard let p = panel else { return }
        if !show {
            shotHid = p.isVisible
            if model.dictation != .off { dictate(false, graceful: false) }       // Dictation doesn't go on into a hidden field
            if shotHid { p.orderOut(nil) }
            return
        }
        guard shotHid else { return }
        shotHid = false
        p.orderFrontRegardless()
        p.makeKey()
        p.focusField()
        DispatchQueue.main.async { [weak p] in          // once more after SwiftUI's layout pass, as open() does
            guard let p, p.isVisible else { return }
            if !p.isKeyWindow { p.makeKey() }
            p.focusField()
        }
    }

    /// Whether the mic button has told this run that Dictation is off (it says so once, until a send clears the note): the
    /// model keeps it, next to the note.
    var dictationOffSaid: Bool {
        get { model.dictationOffSaid }
        set { model.dictationOffSaid = newValue }
    }

    /// The mic button. On: the engine is chosen (Modules/cl_speech/Listen.swift: SpeechTranscriber when this Mac, the language and the assets
    /// allow it, else Dictation), and the voice starts for the field. Off: it stops, whichever engine runs; a SpeechTranscriber
    /// run keeps its words (the provisional ones are committed).
    /// `graceful`: a stop of the user's (the button, ⌘D, Return, Send) lets SpeechTranscriber deliver its last words first
    /// (up to `voiceFlush` seconds); hiding the panel and a new chat pass false and stop at once.
    func dictate(_ on: Bool, graceful: Bool = true) {
        guard on else {
            holdVoiceStopped()          // a stop by anyone but the hold itself ends the hold (it has none to send)
            if endVoice(graceful: graceful) { setDictation(.off); refreshVoiceEngine(); return }
            dictateOff()
            refreshVoiceEngine()
            return
        }
        model.returnHeld = false
        holdLateEnd()          // Hold to talk's guard against Dictation's late words must not undo a Dictation started now
        guard let p = panel, p.isVisible else { return }
        endVoice()
        voiceAsked = false
        voicePreview += 1          // a look still under way (from an earlier stop) is about an older state: it must not overwrite this start's engine
        let mode = voiceModeNow
        let language = voiceLanguageNow
        syncVoiceLanguage()
        // Dictation as ever, with nothing asked of SpeechTranscriber: the switch says so, or macOS is older than 26
        // (macOS Dictation chosen but off on this Mac is not as ever: it goes through the choice, which uses On this Mac)
        if (mode == .dictation && dictationRuns) || !Self.voiceSystem.osSupported() {
            model.voiceEngine = .dictation(mode == .dictation ? .chosen : .oldMacOS)
            startDictation(p)
            return
        }
        // the choice reads what the Mac says (supported locales, installed assets): a moment, the button shows `starting`
        voiceAsked = Self.voiceSystem.mic() == .undetermined          // macOS's microphone question is coming with this press
        voiceChoosing = true
        let generation = voiceGeneration
        if !p.isKeyWindow { p.makeKey() }
        p.focusField()
        model.dictation = .starting
        // the whole start (the choice, the microphone question, the engine) is timed from here; the setting On this Mac
        // may be installing a language, which is as long as it takes
        let patient = voicePatient
        if !patient { armVoiceWatchdog(generation) }
        Task { @MainActor [weak self, weak p] in
            let engine = await QCVoice.choose(Self.voiceSystem, mode: mode, fixed: language)
            guard let self, let p, generation == self.voiceGeneration, self.voiceChoosing, p.isVisible else { return }
            self.voiceChoosing = false
            self.model.voiceEngine = engine
            switch engine {
            case .transcriber(let locale): self.beginVoice(locale, installFirst: patient, panel: p)
            case .dictation:
                self.voiceTimer?.cancel(); self.voiceTimer = nil
                self.setDictation(.off)
                self.startDictation(p)
            }
        }
    }

    /// SpeechTranscriber that isn't listening `voiceStartTimeout` after the press gives way to Dictation. While macOS's
    /// microphone question is up (permission not decided) the time is the user's, and the watch waits another round.
    private func armVoiceWatchdog(_ generation: Int) {
        voiceTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, generation == self.voiceGeneration, self.voiceBusy, self.model.dictation == .starting else { return }
            if Self.voiceSystem.mic() == .undetermined { self.armVoiceWatchdog(generation); return }
            self.voiceFailed(.other("didn't start in time"))
        }
        voiceTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.voiceStartTimeout, execute: work)
    }

    /// Dictation off (macOS's own, as ever). Also when the button shows off: Dictation started with macOS's own shortcut ends
    /// the same way (known by its enter notice or its input source; marked text alone may be an input method's composition,
    /// left alone). A start still waiting for its notice is cancelled the same way.
    private func dictateOff() {
        if let p = panel, model.dictation != .off || model.isDictationActive {
            QCDictation.end(for: p.firstResponder) { p.makeFirstResponder(nil); p.focusField() }
            dictationStopped = Date()           // an enter notice just after is the stopped Dictation's, not a new one
        }
        setDictation(.off)
    }

    /// macOS's Dictation into the field (the mic button's way before SpeechTranscriber, and the fallback). The panel takes the
    /// keyboard (key, without activating cl_quick), the field becomes its first responder, and macOS's Dictation starts for it;
    /// Dictation turned off in macOS says where to turn it on, once. A start shows `starting` until macOS's enter notice says
    /// Dictation listens (`dictationEntered`), and goes back to off with a quiet line when it doesn't within `startTimeout`
    /// (QCDictation).
    private func startDictation(_ p: QuickChatPanel) {
        if QCDictation.isOff() {
            if !dictationOffSaid { model.dictationNote = QCDictation.offNote; dictationOffSaid = true }
            return
        }
        if !p.isKeyWindow { p.makeKey() }
        p.focusField()
        // on the next turn of the run loop, once the keyboard (and the text input system with it) has moved to the
        // panel, and only while the field still has it: Dictation binds to the text that has the keyboard
        dictationStart += 1
        let start = dictationStart
        // `starting` from the press on, not from that turn: until then a second press, a hide or a new chat must find
        // something to stop, or the microphone starts after the person stopped it
        dictationStarted = .distantFuture          // nothing sent yet: an exit notice now is an earlier Dictation's
        setDictation(.starting)
        DispatchQueue.main.async { [weak self, weak p] in
            guard let self, start == self.dictationStart else { return }          // stopped meanwhile (setDictation)
            guard let p, p.isVisible, p.isKeyWindow, let field = p.firstResponder as? QCTextView else { self.setDictation(.off); return }
            let started = QCDictation.begin(for: field)
            guard started else { self.model.dictationNote = QCDictation.failedWords; self.setDictation(.off); return }
            self.dictationStarted = Date()
            self.dictationStopped = .distantPast            // a fresh start: its enter notice is ours, whatever stopped before
            if self.model.dictation == .on { return }       // the enter notice was quicker than this turn
            self.setDictation(.starting)
        }
    }

    /// The one place the button's state changes: the start timeout and the input source look go with any change, and
    /// `starting` sets them. The enter notice is not the only sign: the field's input source becoming Dictation's also
    /// says Dictation listens, checked once shortly after the start (`sourceLook`) and again before the timeout says
    /// "didn't start".
    private var startTimer: DispatchWorkItem?
    private var sourceTimer: DispatchWorkItem?
    static var startTimeout: TimeInterval = 3
    static var sourceLook: TimeInterval = 0.3
    private func setDictation(_ s: QuickChatModel.DictationState) {
        startTimer?.cancel(); startTimer = nil
        sourceTimer?.cancel(); sourceTimer = nil
        // every way to off takes the number: a start still waiting for its turn never goes ahead after it
        if s == .off { dictationStart += 1; dictationStarted = .distantPast }
        model.dictation = s
        guard s == .starting else { return }
        if model.dictationNote == QCDictation.timeoutWords { model.dictationNote = nil }
        let look = DispatchWorkItem { [weak self] in
            guard let self, self.model.dictation == .starting else { return }
            self.sourceTimer = nil
            if self.model.inputSourceIsDictation() { self.setDictation(.on) }
        }
        sourceTimer = look
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.sourceLook, execute: look)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.model.dictation == .starting else { return }
            self.startTimer = nil
            if self.model.inputSourceIsDictation() { self.setDictation(.on); return }
            self.setDictation(.off)
            self.model.dictationNote = QCDictation.timeoutWords
        }
        startTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.startTimeout, execute: work)
    }

    /// The panel gave up the keyboard (another app, a click elsewhere): Dictation, which follows the keyboard, has ended.
    /// A SpeechTranscriber run doesn't follow the keyboard, but it doesn't go on listening to another app's window either: once
    /// it listens, the panel losing the keyboard ends it (its words stay). A start still under way is left to finish: macOS's
    /// microphone question takes the keyboard for a moment.
    func keyLost() {
        holdKeyLost()          // a hold is cancelled (the words dropped, nothing sent)
        if voiceBusy {
            if model.dictation == .on { endVoice(); setDictation(.off); refreshVoiceEngine() }
            model.quick.hideBar()
            return
        }
        setDictation(.off); model.quick.hideBar()
    }

    // MARK: SpeechTranscriber (Modules/cl_speech/Listen.swift)

    /// The run listening (or starting), and the field its words go to. Main thread; each start bumps `voiceGeneration`, so a
    /// late callback of an earlier run is never taken for this one's.
    var voiceRun: QCVoiceRecognizing?
    /// The ⌘D press being watched for Hold to talk (VoiceHold.swift).
    var hold = QCHold()
    private weak var voiceField: QCTextView?
    private var voiceGeneration = 0
    private var voiceChoosing = false
    private var voiceTimer: DispatchWorkItem?
    private var voicePreview = 0
    /// A run, or a start choosing its engine.
    var voiceBusy: Bool { voiceRun != nil || voiceChoosing }
    /// SpeechTranscriber that doesn't listen within this many seconds (not for the setting On this Mac, which may be
    /// installing assets first) gives way to Dictation.
    static var voiceStartTimeout: TimeInterval = 10
    /// How long a user's stop waits for SpeechTranscriber's last results (Return and Send keep the last words).
    static var voiceFlush: TimeInterval = 0.5
    /// True while a stop waits for those: callbacks still come, and nothing else ends the run meanwhile.
    private var voiceFlushing = false
    /// This start is the first press of all: the microphone permission was undecided at it, so macOS asks, and the question
    /// takes the keyboard. Used by the start's ready and fallback steps; cleared when either has used it.
    private var voiceAsked = false

    /// Starts listening for the field with SpeechTranscriber; the button turns on when it does.
    private func beginVoice(_ locale: Locale, installFirst: Bool, panel p: QuickChatPanel) {
        p.focusField()
        guard let field = p.firstResponder as? QCTextView, let run = Self.voiceMake(locale, installFirst) else {
            voiceFailed(.other("no field or no SpeechTranscriber"))
            return
        }
        // an input method's composition in the field is committed first, so the words don't land inside it
        if field.hasMarkedText() { field.unmarkText() }
        let generation = voiceGeneration          // this start's (dictate(true) took it; the watchdog holds it too)
        voiceField = field
        voiceRun = run
        model.dictation = .starting
        run.onRunning = { [weak self] in
            guard let self, generation == self.voiceGeneration else { return }
            self.voiceTimer?.cancel(); self.voiceTimer = nil
            // the microphone question (or anything else) may have taken the keyboard while it started: no listening to
            // another window
            // — unless this was the very first press, which macOS answered with its microphone question: the person just
            // pressed the button and answered it, so the panel takes the keyboard back and listens
            let asked = self.voiceAsked
            self.voiceAsked = false
            guard let p = self.panel, p.isKeyWindow || asked else {
                self.endVoice()
                self.setDictation(.off)
                self.refreshVoiceEngine()
                return
            }
            if !p.isKeyWindow { p.makeKey(); p.focusField() }
            self.model.dictation = .on
        }
        run.onVolatile = { [weak self] text in
            guard let self, generation == self.voiceGeneration, let f = self.voiceField else { return }
            QCVoiceInsert.volatile(text, in: f)
            self.holdHeard(text)          // (Hold to talk: words arrived by voice)
        }
        run.onFinal = { [weak self] text in
            guard let self, generation == self.voiceGeneration, let f = self.voiceField else { return }
            QCVoiceInsert.commit(text, in: f)
            self.holdHeard(text)
        }
        run.onFail = { [weak self] failure in
            guard let self, generation == self.voiceGeneration, !self.voiceFlushing else { return }
            self.voiceFailed(failure)
        }
        run.start()
    }

    /// Ends voice input: a start still choosing is cancelled, a run stopped with its provisional words committed (nothing is
    /// left marked in the field). `graceful` (a user's stop of a run that listens): the run delivers its last results first
    /// (up to `voiceFlush` s), so Return and Send keep the last words. Whether there was one.
    @discardableResult
    func endVoice(graceful: Bool = false) -> Bool {
        if voiceFlushing {
            // a stop at once (a new chat, hiding) while a user's stop waits for the last words: from here nothing the run
            // delivers may reach the field, which is the new chat's
            if !graceful { voiceGeneration += 1; voiceField = nil }
            return true
        }
        voiceTimer?.cancel(); voiceTimer = nil
        let choosing = voiceChoosing
        voiceChoosing = false
        guard let run = voiceRun else { voiceGeneration += 1; return choosing }
        if graceful, model.dictation == .on {
            voiceFlushing = true
            run.stopGracefully(within: Self.voiceFlush)
            voiceFlushing = false
        }
        voiceGeneration += 1
        voiceRun = nil
        run.stop()
        if let f = voiceField { QCVoiceInsert.finish(in: f) }
        voiceField = nil
        return true
    }

    /// SpeechTranscriber failed (microphone refused, no audio, an error, too slow): the words so far stay, and Dictation
    /// starts as it would have. Its own quiet lines say if it doesn't start either.
    private func voiceFailed(_ failure: QCVoiceFailure) {
        endVoice()
        setDictation(.off)
        model.voiceEngine = .dictation(failure == .microphoneDenied ? .microphoneDenied : .failed(failure.words))
        // Dictation follows the keyboard: it starts only if the panel still has it (the microphone question may have taken it),
        // except after the first press, whose question the person just answered
        let asked = voiceAsked
        voiceAsked = false
        guard let p = panel, p.isVisible, p.isKeyWindow || asked else { return }
        model.returnHeld = false
        startDictation(p)
    }

    /// Looks what the next start would use, so the button can show it before the press (a supported language with no assets
    /// asks for nothing here). Not while a run or a start is under way: those say what they use.
    func refreshVoiceEngine() {
        syncVoiceLanguage()
        guard !voiceBusy, model.dictation == .off else { return }
        let mode = voiceModeNow
        let language = voiceLanguageNow
        if mode == .dictation && dictationRuns { setEngine(.dictation(.chosen)); return }
        if !Self.voiceSystem.osSupported() { setEngine(.dictation(.oldMacOS)); return }
        voicePreview += 1
        let look = voicePreview
        Task { @MainActor [weak self] in
            let engine = await QCVoice.choose(Self.voiceSystem, mode: mode, fixed: language, install: false)
            guard let self, look == self.voicePreview, !self.voiceBusy, self.model.dictation == .off else { return }
            self.setEngine(engine)
        }
    }
    private func setEngine(_ e: QCVoiceEngine) { if model.voiceEngine != e { model.voiceEngine = e } }

    /// The mic shows the fixed voice language and the engine key as they are now (Settings ▸ Speech changed, a start).
    func syncVoiceLanguage() {
        let language = voiceLanguageNow
        if model.voiceLanguage != language { model.voiceLanguage = language }
        let key: QCVoiceInputChoice = { switch voiceModeNow { case .auto: return .automatic; case .transcriber: return .onThisMac; case .dictation: return .dictation } }()
        if model.voiceEngineKey != key { model.voiceEngineKey = key }
        if model.holdToTalk != holdOn { model.holdToTalk = holdOn }
    }

    /// Dictation entered Dictation mode (the button, macOS's shortcut, the Dictation key): the button is on, also when it
    /// showed off or starting (a late notice after the timeout included, which takes its quiet line away). Counted only
    /// while the panel has the keyboard: the notice is system-wide, and Dictation elsewhere is not Dictation in the field.
    /// Not in the first moments after our own stop (`dictate(false)`), when the notice can be the stopped Dictation's late
    /// one; a timeout sends no stop, so a late enter after it still counts.
    func dictationEntered() {
        guard !voiceBusy else { return }          // (a notice of macOS's Dictation says nothing of a SpeechTranscriber run)
        guard panel?.isKeyWindow == true, Date().timeIntervalSince(dictationStopped) >= Self.exitGrace else { return }
        if model.dictationNote == QCDictation.timeoutWords { model.dictationNote = nil }
        setDictation(.on)
    }

    /// Dictation left Dictation mode (its floating mic clicked, Esc, the Dictation key, a timeout): the button goes off.
    /// Only the state: nothing is stopped. Not in the first moments after the button started it, when the exit can still
    /// be an earlier Dictation's (ours just stopped, or one elsewhere that ours replaced).
    let dictationWatch = QCDictationWatch(listen: !QCQuiet.on)
    static var exitGrace: TimeInterval = 0.5
    private var dictationStarted = Date.distantPast
    /// A start is waiting for its turn of the run loop: nothing has been sent yet.
    var dictationUnsent: Bool { dictationStarted == .distantFuture }
    /// Which start of macOS's Dictation may still go ahead: each start and each stop bumps it.
    private var dictationStart = 0
    var dictationStopped = Date.distantPast
    /// `starting` and `on` end with an exit: a stale "Dictation runs" would turn an input method's Return into a stop.
    /// The grace only holds while `starting`; once `on`, the enter notice has come and any exit is this Dictation's.
    func dictationExited() {
        holdLateReapply()          // Hold to talk: a word Dictation wrote after the hold ended is taken out again
        guard !voiceBusy else { return }
        guard model.dictation == .on
                || (model.dictation == .starting && Date().timeIntervalSince(dictationStarted) >= Self.exitGrace) else { return }
        setDictation(.off)
    }
    /// Esc: the keys list closes if it is open; else the find bar (and its highlights), else the selection's quick actions; else
    /// the panel hides.
    func escape() {
        if voiceBusy { dictate(false); return }          // the first Esc ends SpeechTranscriber (its words stay), the next one is Esc as ever
        if QCKeys.shared.shown { QCKeys.shared.close() } else if !closeTopLayer() { hide() }
    }

    /// The find bar or the selection's bar goes (true); false when neither is open. The keys list is the panel's own to close.
    @discardableResult
    func closeTopLayer() -> Bool {
        if model.find.isOpen { model.find.close(); return true }
        return model.quick.dismiss()
    }

    func shutdown() { hotKey.unregister(); model.shutdown(); QCScreenshot.stop() }

    /// Its data is about to go (Remove cl_quick data…): the chat closes and its claude with it.
    func closeForRemoval() { clearInstructions(); hide(); model.newChat(); model.forgetAccount() }

    private func makePanel() -> QuickChatPanel {
        let p = QuickChatPanel()
        p.onEscape = { [weak self] in self?.escape() }
        p.onClose = { [weak self] in self?.hide() }
        p.onNewChat = { [weak self] in self?.model.newChat() }
        p.onCopyAnswer = { [weak self] in _ = self?.model.copyAnswerInView() }
        p.onCopyChat = { [weak self] in _ = self?.model.copyChat() }
        p.onNavigate = { [weak self] nav in
            guard let m = self?.model, m.isWindow else { return false }
            return m.scroll.perform(nav, turns: m.turns.count)
        }
        p.onDictate = { [weak self] isRepeat, keyCode, time in self?.dictateKey(isRepeat: isRepeat, keyCode: keyCode, timestamp: time) }
        p.onHoldKey = { [weak self] e in self?.holdTakes(e) ?? false }
        p.onMouseDown = { [weak self] in self?.holdLateEnd() }
        // ⌘F opens find in chat (only with a chat to search); ⌘G ⇧⌘G step through the matches while the bar is open
        p.onFind = { [weak self] in
            guard let m = self?.model, m.isWindow else { return false }
            m.find.open()
            return true
        }
        p.onFindStep = { [weak self] by in
            guard let f = self?.model.find, f.isOpen else { return false }
            f.step(by)
            return true
        }
        p.onLayerEscape = { [weak self] in
            // Esc closes the keys list first (QuickChat.escape does), then the find bar, then the selection's bar
            guard QCKeys.shared.shown == false else { return false }
            return self?.closeTopLayer() ?? false
        }
        model.quick.attach(p)
        // the find bar lies over the top of the answers while it is open: what is under it is not "in view" (QCChatScroll.promptsInView)
        model.scroll.topCover = { [weak m = model] in m?.find.isOpen == true ? QCFindBar.height : 0 }
        // the answers' right-click menu: a group after the selection's actions, with the key the panel already handles (display only)
        model.quick.chatItems = { [weak self] in
            let i = QCMenuAction.item("Copy chat as Markdown", enabled: self?.model.turns.isEmpty == false) { _ = self?.model.copyChat() }
            i.keyEquivalent = "c"
            i.keyEquivalentModifierMask = [.command, .option, .shift]
            return [i]
        }
        p.onKeyLost = { [weak self] in self?.keyLost() }
        p.delegate = resizeGuard
        p.onStep = { [weak self] model, by in
            guard let m = self?.model else { return }
            if model { m.stepModel(by) } else { m.stepThinking(by) }
        }
        p.onDigit = { [weak self] action in self?.digit(action) }
        p.onResized = { [weak self] in
            guard let self, let p = self.panel, let host = self.host else { return }
            // the lightbox closed while the user was sizing it: the frame it had comes back, and the user's size is not kept
            if self.pendingClose { self.pendingClose = false; self.pendingLightbox = nil; self.lightbox(false); return }
            // the lightbox opened (or zoomed) while the user was sizing it: its room once the user's size is taken (it is
            // sized from that)
            let pending = self.pendingLightbox
            self.pendingLightbox = nil
            // (a zoom asked during the drag is sized after the re-fit to the user's size, by the same floors: the user's)
            var userSized = false
            defer { if let pending, QCImageViewer.shared.isOpen { self.lightbox(true, ask: pending, userSized: userSized) } }
            if self.lightboxFrame != nil {          // the picture viewer's room is not the user's size; where it is now is its anchor
                userSized = true
                self.keepOnScreen(p)
                self.lightboxAnchor = (p.frame.maxY - QCViewerLayout.strip, p.frame.midX)
                self.lightboxApplied = p.frame
                // the zoom followed the user's size (QCImageViewer.fillSurface): the panel hugs the picture now, as at a zoom
                // step, from the anchor just taken: the side with room to spare shrinks to the picture's shape, no bands left
                if QCImageViewer.shared.isOpen, let ask = self.lightboxAsk { self.lightbox(true, ask: ask, userSized: true) }
                return
            }
            // the user finished sizing it (macOS's live resize): the chat keeps its height; the bar keeps the height it
            // was given beyond its content's; both keep the width (the frame's own)
            if self.model.isWindow { self.chatHeight = p.frame.height }
            else { self.barExtra = max(0, p.frame.height - max(0, host.intrinsicContentSize.height)) }
            self.keepOnScreen(p)
        }
        // macOS does the sizing (a titled, resizable panel); the content's own frames (QuickChatRoot: from 320 wide, the
        // chat from 220 tall, the bar from its content's height) are the window's least size (the hosting view sets it)
        let host = QuickChatHostingView(rootView: QuickChatRoot(model: model))
        host.onIntrinsicChange = { [weak self] in
            self?.fitRetried = false      // the content changed: a frame short of its target may try once more
            self?.fit()
        }
        p.contentView = host
        panel = p
        self.host = host
        // the first message turns the bar into the chat, ⌘N back
        // (this runs just BEFORE the change: the top edge is noted then, as the content's new least height may already have
        // moved the frame by the time fit() runs)
        modeWatch = model.$turns.map { !$0.isEmpty }.removeDuplicates().dropFirst()
            .sink { [weak self] _ in
                if let p = self?.panel, p.isIdle { self?.topAnchor = p.frame.maxY }
                DispatchQueue.main.async { self?.fit() }
            }
        return p
    }

    /// Sets the panel's HEIGHT from what the content and the user say, the top edge staying where it is. It never touches the
    /// width, never runs while the user moves or resizes the panel (a move or a resize owns the frame then), and never
    /// changes a size the user set except to hold the content:
    /// - the bar is as tall as its content (Shift-Return lines) plus what the user gave it beyond that;
    /// - the chat takes the user's height (the first one until the user sizes it) once, when the first message turns the
    ///   bar into it; after that it is the user's (the content's own least height, which macOS enforces, holds a taller field).
    /// (Internal, not private, so Checks/panel can call it.)
    func fit() {
        guard let p = panel, let host, p.isIdle else { return }
        if lightboxFrame != nil { return }     // the picture viewer has grown the panel: it is given back as it was when that closes
        let chat = model.isWindow
        if chat, sizedForChat { return }       // the frequent streaming calls end here, before anything is looked up
        let vis = visibleFrame(of: p)
        if !chat { sizedForChat = false }
        host.layoutSubtreeIfNeeded()         // the content for the mode we are in now, before anything is read or set
        var h: CGFloat
        if chat {
            h = chatHeight ?? QuickChatRoot.windowHeight + 2 * QuickChatRoot.margin
        } else {
            let natural = host.intrinsicContentSize.height
            guard natural > 0 else { return }      // not measured yet (NSView.noIntrinsicMetric is -1)
            h = natural + barExtra
        }
        var clamped = false                 // h is the screen's, not the content's or the user's: no retry for that
        if let vis, h > vis.height {
            // the open Waiting list is the part of the bar that gives: it is cut by what is over (never under its least) and scrolls;
            // the bar draws it shorter, its content changes, and fit() runs again
            if !chat, model.waitingListOpen {
                let used = min(QCBar.waitingListHeight, model.waitingListCap ?? .infinity)
                let cut = max(QCBar.leastListHeight, used - (h - vis.height))
                if cut < used - 0.5 { model.waitingListCap = cut }
            }
            h = vis.height; clamped = true
        }
        var f = p.frame
        let top = topAnchor ?? f.maxY       // the top edge where the mode change found it
        topAnchor = nil
        // The bar grew by itself (an opened Waiting list: the content's least height rose and macOS made the window taller at once,
        // its top edge staying, before this ran), so its height is the content's already, but the bottom edge may be below the
        // visible frame (over the Dock, out of reach). It goes up as far as it must, no further: the clamp below does that.
        // Only for growth: a bar the user put low and that has not grown stays where it is.
        let grewPast: Bool
        if !chat, let vis, let last = lastFitHeight, f.height > last + 0.5, f.minY < vis.minY - 0.5 { grewPast = true } else { grewPast = false }
        // `start`: what this try starts from, with the content's least height (its fitting size: the window's own minimum
        // lags a change of the constraints) and ideal height; only worked out when there is something to set
        if abs(f.height - h) > 0.5 || abs(f.maxY - top) > 0.5 || grewPast,
           case let start = FitTry(target: h, top: top, from: f.height, least: host.fittingSize.height, ideal: host.intrinsicContentSize.height),
           start != fitMiss {
            f.size.height = h
            f.origin.y = top - h
            if let vis, f.minY < vis.minY { f.origin.y = vis.minY }
            // laid out at once, so that a frame below the content's least height is taken back here, not on a later
            // pass; the constraint updates of this change are fit()'s own, not news (else a least height that stays
            // above h would set and take back the frame on every turn)
            host.fitting = true
            p.setFrame(f, display: true)
            p.layoutIfNeeded()
            host.fitting = false
            // a try that fell short is remembered as it started (target, frame, least and ideal heights, top edge): the same
            // start again would end the same (a height below the content's least one stays unreachable), so it isn't
            // made while the content streams; a changed least or ideal height, target or frame is a new start
            fitMiss = abs(p.frame.height - h) > 0.5 ? start : nil
            // a least height that came down inside that very layout pass (SwiftUI lowering its constraints) was no news to
            // updateConstraints (it ignores fit()'s own) and the frame was taken back to the old one: one more try on the
            // next turn of the run loop, once (fitRetried), sees the lower least height
            if abs(p.frame.height - h) > 0.5, !clamped, !fitRetried {
                fitRetried = true
                DispatchQueue.main.async { [weak self] in self?.fit() }
            }
        }
        if abs(p.frame.height - h) <= 0.5 { fitRetried = false; fitMiss = nil }
        // the chat is the user's from here on, once it really has its height (else the next change tries again)
        if chat { sizedForChat = abs(p.frame.height - h) <= 0.5 }
        lastFitHeight = p.frame.height
        p.invalidateShadow()
    }

    /// A digit key (Sources/DigitKeys.swift) asks for something.
    func digit(_ action: QCDigitAction) {
        switch action {
        case .place(let spot): move(to: spot)
        case .size(let size): resize(to: size)
        }
    }

    /// ⌘1 … ⌘5: the panel takes that size, as if the user had sized it by hand, and keeps its place: the corner or edge
    /// centre of the nearest of the six places stays where it is (QCGeometry.resized), the size held to the content's least
    /// size and to the screen's visible frame, the frame inside it. In the bar only the width changes (its height follows
    /// its content, and what the user gave it beyond that, barExtra, is left as it is); in the chat both do, and the
    /// chat's height is remembered (chatHeight) like a hand-made one. The width is the frame's own, for both.
    func resize(to size: QCPanelSize) {
        guard let p = panel, p.isVisible, p.isIdle, !QCImageViewer.shared.isOpen, let vis = visibleFrame(of: p) else { return }
        let chat = model.isWindow
        let t = size.target(current: p.frame.size, in: vis)
        // the place by the frame's edges (a big panel flush at a corner is at that corner); the last ⌃ place only settles an
        // axis the frame fills end to end
        let spot = QCGeometry.nearest(p.frame, in: vis, hint: lastSpot)
        lastSpot = spot
        let f = QCGeometry.resized(p.frame, width: t.width, height: chat ? t.height : nil, in: vis,
                                   minWidth: QuickChatRoot.minWidth, minHeight: chat ? QuickChatRoot.minWindowHeight : 0, spot: spot)
        guard f != p.frame else { return }
        p.setFrame(f, display: true)
        p.invalidateShadow()
        if chat { chatHeight = p.frame.height }      // what the window really took (the content's least height holds)
        keepOnScreen(p)
    }

    /// ⌃1 … ⌃6: the panel, at the size it has, goes to that corner or edge centre of the visible frame of the screen it is on
    /// (QCGeometry.origin: the same places the first opening and the clamps use). Only the origin changes, so nothing of the
    /// user's size (chatHeight, barExtra) is touched. The bar keeps growing as it does wherever it was put (fit() holds
    /// its top edge, and the visible frame's bottom stops it), and a chat that is not showing is not moved.
    func move(to spot: QCSpot) {
        guard let p = panel, p.isVisible, p.isIdle, !QCImageViewer.shared.isOpen, let vis = visibleFrame(of: p) else { return }
        var f = p.frame
        f.size = NSSize(width: min(f.width, vis.width), height: min(f.height, vis.height))
        f.origin = QCGeometry.origin(for: spot, size: f.size, in: vis)
        lastSpot = spot
        guard f != p.frame else { return }
        let shrunk = abs(f.height - p.frame.height) > 0.5
        p.setFrame(f, display: true)
        p.invalidateShadow()
        // a chat held to the screen's height has that height now, as after a resize by hand (else the next mode change
        // would take the old, taller one back)
        if shrunk, model.isWindow { chatHeight = p.frame.height }
    }
    /// The place the last ⌃ digit (or ⌘ digit) put the panel at: it only breaks a tie for a panel as tall (or as wide) as
    /// its screen, which touches both edges (QCGeometry.nearest).
    private var lastSpot: QCSpot?

    /// After the user sized it: an edge dragged past the screen's visible frame (under the menu bar, over the Dock, off a
    /// side) leaves the panel back inside it, no larger than that frame.
    private func keepOnScreen(_ p: NSPanel) {
        defer { lastFitHeight = p.frame.height }      // the size the user (or the lightbox's close) left is the one fit() compares growth with
        guard let vis = visibleFrame(of: p) else { return }
        var f = p.frame
        let top = f.maxY
        f.size = NSSize(width: min(f.width, vis.width), height: min(f.height, vis.height))
        f.origin.y = top - f.height
        f.origin.x = min(max(f.minX, vis.minX), vis.maxX - f.width)
        f.origin.y = min(max(f.minY, vis.minY), vis.maxY - f.height)
        if f != p.frame { p.setFrame(f, display: true); p.invalidateShadow() }
    }

    /// The panel's frame as it was before the lightbox sized it (nil: none is up). While it is set fit() leaves the size
    /// alone, so the bar's own rule does not take the room back; closing gives it back exactly.
    private(set) var lightboxFrame: NSRect?
    /// What the lightbox asked while the user was sizing the panel: it is sized to it when the resize ends.
    private(set) var pendingLightbox: (() -> QCViewerAsk)?
    /// Holds a live resize to the least the lightbox's layout needs while it is up (the panel's delegate).
    private let resizeGuard = QCLightboxResizeGuard()

    /// Where the lightbox grows the panel from: the bar's top edge and middle. It starts as the bar's own and follows the
    /// panel when the user moves it (a strip drag, windowDidMove) or sizes it, so a zoom after a move grows from where the
    /// panel is now, on the screen it is on; `lightboxFrame` is only what close gives back.
    private(set) var lightboxAnchor: (top: CGFloat, midX: CGFloat)?
    /// The frame the lightbox set last (a move that leaves the panel there is none of the user's).
    private var lightboxApplied: NSRect?
    /// The lightbox closed while the user was moving or sizing the panel: the frame goes back when that ends.
    private(set) var pendingClose = false

    /// The panel was moved (the delegate's windowDidMove, the end of a strip drag): the anchor is where it is now. A frame
    /// the lightbox itself set is not a move. What waited for the move to end (a zoom, a close) is done now.
    func lightboxMoved() {
        guard lightboxFrame != nil, let p = panel else { return }
        if p.frame != lightboxApplied { lightboxAnchor = (p.frame.maxY - QCViewerLayout.strip, p.frame.midX) }
        guard p.isIdle else { return }
        if pendingClose { pendingClose = false; lightbox(false) }
        else if let pending = pendingLightbox, QCImageViewer.shared.isOpen { lightbox(true, ask: pending) }
    }

    /// The bar's width the lightbox opens from (the saved frame's, or the panel's now when none is up): a small picture is
    /// enlarged to fill it.
    var lightboxBarWidth: CGFloat? { lightboxFrame?.width ?? panel?.frame.width }

    /// What the viewer last asked (the picture at its zoom): the panel hugs it again when the user's resize ends.
    private var lightboxAsk: (() -> QCViewerAsk)?

    /// The panel's own `ignoresMouseEvents` from before the lightbox set it false (nil: none is up).
    private var lightboxMouseIgnored: Bool?
    private func restoreLightboxMouse(_ p: NSPanel) {
        guard let was = lightboxMouseIgnored else { return }
        lightboxMouseIgnored = nil
        p.ignoresMouseEvents = was
    }

    /// The content laid out as it is now (a state change that hides the chat is taken before the panel is sized).
    func flushContent() { host?.layoutSubtreeIfNeeded() }

    /// The visible frame of the screen the panel is on (the main one when it is on none; QCQuiet's stand-in in checks; nil: no panel).
    /// What the lightbox is sized in, what a live resize of it is held to, and what the bar's open Waiting list is made to fit.
    var lightboxVisible: NSRect? { panel.flatMap { visibleFrame(of: $0) } }

    /// The panel is on another screen now (the panel's delegate): the cut of an open Waiting list on the bar is worked out again for
    /// the room that screen has. It is let go only where the bar with the whole list fits there (never blindly: a cut that is still
    /// needed stays, so a bar that straddles two displays does not grow back and be cut again), and it is never touched while the
    /// user moves or sizes the panel (a move never changes the size; the drag's end fits: DragSurface).
    func screenChanged() {
        guard let p = panel, p.isIdle, let host, !model.isWindow, model.waitingListOpen, let vis = visibleFrame(of: p) else { return }
        host.layoutSubtreeIfNeeded()
        let used = min(QCBar.waitingListHeight, model.waitingListCap ?? .infinity)
        // the bar's height with the list as tall as it is made to be
        let full = host.intrinsicContentSize.height + barExtra + (QCBar.waitingListHeight - used)
        let over = full - vis.height
        let cap: CGFloat? = over > 0.5 ? max(QCBar.leastListHeight, QCBar.waitingListHeight - over) : nil
        if model.waitingListCap != cap { model.waitingListCap = cap }
        fit()
    }

    /// The lightbox opens (`open`) or closes. Open (and again at each zoom step, or for another picture while it is up): the
    /// panel's frame follows the picture as `ask` says it is shown now (QCViewerLayout.panelSize, frame): from the frame the
    /// panel had before the first call (kept in lightboxFrame), its top edge plus the strip is the new top, it grows sideways
    /// around the middle, the cap is 85 % of the screen the panel is on, and it is slid inside that screen's visible frame.
    /// While the user is sizing the panel (a live resize) it waits, and sizes it when that ends (onResized). Closing: the
    /// panel goes back to exactly the frame it had, and fit() looks at the content once more.
    /// While the lightbox is up the user may size the panel by hand, down to the least the layout needs
    /// (QCLightboxResizeGuard); the next zoom step sizes it again by the rule above.
    func lightbox(_ open: Bool, ask: (() -> QCViewerAsk)? = nil, userSized: Bool = false) {
        guard let p = panel, let host else { return }
        if open {
            pendingClose = false
            if let ask { lightboxAsk = ask }
            // the strip must take the press (a non-opaque window passes it to the window behind where it is transparent, and
            // the strip's fill is all that is there): the panel's own setting is kept and given back when the lightbox goes.
            // (Setting `false` explicitly turns AppKit's click-through on transparent pixels off, and nothing can return the
            // window to "not set": so giving back `false` keeps click-through off, and only a saved `true` round-trips exactly.)
            if lightboxMouseIgnored == nil { lightboxMouseIgnored = p.ignoresMouseEvents }
            p.ignoresMouseEvents = false
            if !p.isIdle { pendingLightbox = ask; return }
            pendingLightbox = nil
            guard let vis = visibleFrame(of: p) else { return }
            let saved = lightboxFrame ?? p.frame
            if lightboxFrame == nil { lightboxAnchor = (saved.maxY, saved.midX) }
            lightboxFrame = saved
            let anchor = lightboxAnchor ?? (saved.maxY, saved.midX)
            let a = ask?() ?? QCViewerAsk(zoomed: .zero, editable: false)
            var size = QCViewerLayout.panelSize(zoomed: a.zoomed, savedWidth: saved.width, editable: a.editable, cap: QCViewerLayout.cap(of: vis),
                                                userSized: userSized)
            // never shorter than the chat's own content lays out in at the width it will have (a long draft wraps there), so
            // AppKit has nothing to adjust; never past the screen. The content measures at the width it is given, so the
            // panel takes its new width first (no height change, nothing drawn) and the content is laid out in it.
            if abs(size.width - p.frame.width) > 0.5 {
                let widthOnly = QCViewerLayout.frame(size: CGSize(width: size.width, height: p.frame.height), top: anchor.top, midX: anchor.midX, visible: vis)
                lightboxApplied = widthOnly          // (our own frame: its windowDidMove must not re-anchor from a slid or rounded middle)
                host.fitting = true
                p.setFrame(widthOnly, display: false)
                host.layoutSubtreeIfNeeded()
                host.fitting = false
            }
            // (fittingSize is the ideal width's; a bar's own height at this width is its intrinsic one, as fit() reads it)
            var least = max(p.minSize.height, host.fittingSize.height)
            if !model.isWindow { least = max(least, host.intrinsicContentSize.height) }
            size.height = min(max(size.height, least), vis.height)
            let f = QCViewerLayout.frame(size: size, top: anchor.top, midX: anchor.midX, visible: vis)
            lightboxApplied = f
            guard f != p.frame else { return }
            host.fitting = true                  // the constraint updates of this change are ours, not news
            p.setFrame(f, display: true)
            host.layoutSubtreeIfNeeded()
            host.fitting = false
            lightboxApplied = p.frame
            p.invalidateShadow()
        } else if pendingLightbox != nil, lightboxFrame == nil {
            pendingLightbox = nil                // closed before the user's resize ended: nothing was grown
            restoreLightboxMouse(p)
        } else if lightboxFrame != nil, !p.isIdle {
            pendingClose = true                  // closed while the user moves or sizes the panel: it goes back when that ends
            pendingLightbox = nil
            restoreLightboxMouse(p)              // (the lightbox is gone: the panel's own setting is back now)
        } else if let old = lightboxFrame {
            restoreLightboxMouse(p)
            lightboxFrame = nil
            lightboxAnchor = nil
            lightboxApplied = nil
            pendingLightbox = nil
            pendingClose = false
            host.fitting = true
            p.setFrame(old, display: true)
            host.layoutSubtreeIfNeeded()
            host.fitting = false
            keepOnScreen(p)                      // a screen that changed meanwhile (no change when it is still on one)
            p.invalidateShadow()
            fit()
        } else {
            restoreLightboxMouse(p)              // nothing was sized (no visible frame when it opened): the panel's setting still comes back
        }
    }

    /// On opening: the size held to the screen it's on (a smaller display than last time).
    private func clampToScreen(_ p: NSPanel) {
        guard let vis = visibleFrame(of: p) else { return }
        var f = p.frame
        let w = min(f.width, vis.width), h = min(f.height, vis.height)
        guard abs(w - f.width) > 0.5 || abs(h - f.height) > 0.5 else { return }
        let top = f.maxY
        f.size = NSSize(width: w, height: h)
        f.origin.y = top - h
        p.setFrame(f, display: false)
        lastFitHeight = p.frame.height          // a size the screen gave: what fit() compares growth with
    }

    /// The visible frame of the screen the panel is on (the main one when it's on none); QCQuiet's stand-in in checks.
    private func visibleFrame(of p: NSWindow) -> NSRect? {
        QCQuiet.on ? QCQuiet.screen : (p.screen ?? NSScreen.main)?.visibleFrame
    }

    /// The first time: centred on the screen with the mouse, low, its bottom edge QCGeometry.bottomGap (85 pt) above the
    /// visible frame's bottom (just above the Dock); never below the visible frame's bottom nor above its top. It is
    /// the place ⌃2 puts the panel at.
    private func place(_ p: QuickChatPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let vis = QCQuiet.on ? QCQuiet.screen : screen?.visibleFrame else { return }
        let size = NSSize(width: min(p.frame.width, vis.width), height: min(p.frame.height, vis.height))   // the size it has now: a fall-back for a lost place keeps it
        p.setFrame(NSRect(origin: QCGeometry.origin(for: QCSpot(across: .centre, down: .bottom), size: size, in: vis), size: size), display: false)
    }

    /// Whether the panel's top strip (where it's grabbed) shows on some screen, clear of the menu bar and the Dock.
    private func isOnScreen(_ p: NSPanel) -> Bool {
        let f = p.frame
        let strip = NSRect(x: f.minX, y: f.maxY - 44, width: f.width, height: 44)
        let frames = QCQuiet.on ? [QCQuiet.screen] : NSScreen.screens.map(\.visibleFrame)
        return frames.contains { vis in
            let i = vis.intersection(strip)
            return !i.isNull && i.width >= 80 && i.height >= 24
        }
    }

    /// Where `claude` is: found once, off the main thread (cl_kit's ClaudeFinder), and again when it's gone.
    private func resolveClaude(_ done: @escaping (String?) -> Void) {
        if let p = claudePath, ClaudeFinder.isExecutable(p) { done(p); return }
        claudePath = nil
        looking.append(done)
        guard looking.count == 1 else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = ClaudeFinder.find()?.path
            DispatchQueue.main.async {
                guard let self else { return }
                self.claudePath = found
                let waiting = self.looking
                self.looking = []
                waiting.forEach { $0(found) }
            }
        }
    }
}

// MARK: - The panel

/// Checks only (Checks/panel, Checks/bars set `on`): the panel must never disturb the session the checks run in. It is
/// laid out against a stand-in screen far off every real one (place, fit, the screen clamps), ordered in invisible,
/// click-through and without a shadow, and never takes the keyboard: makeKey only notes it (isKeyWindow answers from
/// that) and does what becoming key does to the panel's own first responder. Off in the app.
enum QCQuiet {
    static var on = false
    static var screen = NSRect(x: -24000, y: -24000, width: 2400, height: 1400)      // a check may try a smaller one
}

/// A floating panel that takes the keyboard without bringing cl_quick (or anything else) forward, on every Space and
/// over full-screen apps.
/// The chat panel's delegate, for one thing: while the picture viewer's lightbox is up, a live resize by the user stops at
/// the least size its layout needs (QCViewerLayout.least: the longest capsule and the ✕ across, the strip with room for
/// the colour card down), so the capsule never runs under the ✕ or off the panel. A delegate rather than the window's
/// minSize: the hosting view owns that (the content's least size) and sets it again when the chat's content changes.
/// The frames the app sets itself (setFrame(_:display:)) never come here.
final class QCLightboxResizeGuard: NSObject, NSWindowDelegate {
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard let least = QCImageViewer.shared.leastPanel else { return frameSize }
        var size = NSSize(width: max(frameSize.width, least.width), height: max(frameSize.height, least.height))
        // not past what the lightbox lets the panel be (85 % of the screen, strip included): the user's drag stops there, so
        // the zoom that fills the surface (QCImageViewer.fillSurface) is one the panel keeps when the drag ends
        if let vis = QuickChat.shared.lightboxVisible {
            let cap = QCViewerLayout.cap(of: vis)
            // (never under what the panel's own content needs either: a tall bar, a long draft, on a small screen)
            size.width = min(size.width, max(cap.width, least.width, sender.minSize.width))
            size.height = min(size.height, max(cap.height, least.height, sender.minSize.height))
        }
        return size
    }
    /// The panel was moved while the lightbox is up (a drag by its strip, or the window server's): the lightbox grows it from
    /// where it is now, on the screen it is on (QuickChat.lightboxMoved). A frame the lightbox set itself is no move.
    func windowDidMove(_ notification: Notification) { QuickChat.shared.lightboxMoved() }
    /// The panel went to another display: the bar's open Waiting list is sized for that screen (QuickChat.screenChanged).
    func windowDidChangeScreen(_ notification: Notification) { QuickChat.shared.screenChanged() }
    /// The user is sizing the panel while the lightbox is up: the zoom fills the new surface from the window's own size, at
    /// every step of the drag (the overlay is laid out by SwiftUI a turn later, so its own size would lag the drag).
    func windowDidResize(_ notification: Notification) {
        guard let w = notification.object as? QuickChatPanel, !w.isIdle, QCImageViewer.shared.isOpen else { return }
        QCImageViewer.shared.fillSurface(of: w.frame.size)
    }
}

final class QuickChatPanel: NSPanel {
    var onEscape: () -> Void = {}
    /// The panel gave up the keyboard.
    var onKeyLost: () -> Void = {}
    override func resignKey() {
        super.resignKey()
        onKeyLost()
    }
    /// ⌘W: hide.
    var onClose: () -> Void = {}
    var onNewChat: () -> Void = {}
    /// ⌘⇧C: copy the latest complete answer (nothing if there is none). The key is taken either way.
    var onCopyAnswer: () -> Void = {}
    /// ⌥⇧⌘C: copy the whole chat as Markdown (nothing if the chat is empty). The key is taken either way.
    var onCopyChat: () -> Void = {}
    /// ⌘D: Dictation on or off, as the mic button does (the key's own repeat, its key code and the event's own time come with it:
    /// Hold to talk tells a tap from a hold by the events' times).
    var onDictate: (Bool, UInt16, TimeInterval) -> Void = { _, _, _ in }
    /// While ⌘D is held to talk every key down is for it first (Esc drops what was said, the others do nothing): true when taken.
    var onHoldKey: (NSEvent) -> Bool = { _ in false }
    /// A mouse press in the panel (any button): the person is using the field again (Hold to talk's late-word guard ends).
    var onMouseDown: () -> Void = {}
    /// Moving in the chat (QCNav): true when the key was taken (the chat window has answers to move in).
    var onNavigate: (QCNav) -> Bool = { _ in false }
    /// ⌘F: opens find in chat; true when taken (the window has a chat to search). Else the key is left alone.
    var onFind: () -> Bool = { false }
    /// ⌘G (1) and ⇧⌘G (-1): the next and previous match while the find bar is open; true when taken.
    var onFindStep: (Int) -> Bool = { _ in false }
    /// Esc: closes the find bar or the selection's bar when one is open (true); else the key goes on its way (the field's, a
    /// page's, the panel's own hide). Read in sendEvent, so it works wherever the keyboard is.
    var onLayerEscape: () -> Bool = { false }
    /// fn arrows (QuickChatPanel.chatKey): the model (true) or thinking (false) a step up (1) or down (-1).
    var onStep: (Bool, Int) -> Void = { _, _ in }
    /// The digit keys (QCDigitKeys): ⌘ digits the size, ⌃ digits the place on the screen.
    var onDigit: (QCDigitAction) -> Void = { _ in }

    // MOVING and SIZING are the user's. Moving is the drag surface's performDrag (DragSurface.swift) from any empty area of
    // the card, the header's included (under the hidden title bar, which itself never drags: the hosting view covers it
    // and says no). The frame's resize region is hit first, so a press there resizes and never moves. SIZING IS macOS's
    // OWN: the panel is a TITLED, resizable window whose title bar is transparent, hidden and empty, so the window server gives it the real resize zones of any window (a few
    // points either side of the frame's edges, larger at the corners, the outer part beyond the visible frame), their
    // cursors, first-click resizing while the panel isn't key, and live resize. A borderless window gets none of that (its
    // frame view, NSNextStepFrame, has no resize region even with .resizable), and a hand-made rim of (nearly) transparent
    // pixels is at the mercy of the window server, which passes the mouse through a non-opaque window's transparent
    // pixels to the window below, and of the cursor, which an inactive app can't hold. The card fills the frame, so the zones lie on
    // its visible edges. While a move or a live resize is under way nothing else may change the frame (QuickChat.fit looks
    // at `isIdle`).
    /// Set around a window drag (QCDragView).
    var isMoving = false
    /// Between the system's "will start" and "did end" of a live resize (a check calls these by hand).
    private(set) var isResizing = false
    var isIdle: Bool { !isMoving && !isResizing && !inLiveResize }
    /// The user finished sizing it.
    var onResized: () -> Void = {}
    /// Told of every pointer event the panel hands on to the window's own dispatch while the lightbox is up (a check reads it:
    /// a made-up event is dispatched to no tracking area's owner, so what the gate lets through is seen here); nil in the app.
    static var pointerDelivered: ((NSEvent) -> Void)?
    func beginResize() { isResizing = true }
    func endResize() {
        isResizing = false
        onResized()
    }

    /// The letter a ⌘ shortcut names, the way macOS's menus read a key. On a Latin layout it is the letter the layout
    /// gives the key (so Dvorak's V sits where it sits, and a key that gives another letter is that letter's shortcut).
    /// On a layout without Latin letters (Cyrillic: the V key gives "м") the shortcut stays on the key's place, which is
    /// what the same key means on a US keyboard.
    static func shortcutLetter(_ e: NSEvent) -> String? {
        guard let c = e.charactersIgnoringModifiers?.lowercased(), !c.isEmpty else { return nil }
        if c.unicodeScalars.count == 1, let u = c.unicodeScalars.first, u.isASCII { return c }
        let place: [Int: String] = [kVK_ANSI_A: "a", kVK_ANSI_C: "c", kVK_ANSI_V: "v", kVK_ANSI_X: "x", kVK_ANSI_Z: "z",
                                    kVK_ANSI_N: "n", kVK_ANSI_W: "w", kVK_ANSI_D: "d", kVK_ANSI_J: "j", kVK_ANSI_F: "f", kVK_ANSI_G: "g"]
        // (not the bracket keys: Ukrainian has ї and ґ on them, which stay their letters; ⌘[ and ⌘] are the US keys')
        // only a letter of another script falls back to the key's place: a digit, a symbol or a dead key stays as it is
        if c.unicodeScalars.count == 1, let u = c.unicodeScalars.first, u.properties.isAlphabetic, let l = place[Int(e.keyCode)] { return l }
        return c
    }

    /// cl_quick has no menu bar of its own, so the Edit keys are handled here: cut, copy, paste, select all, undo and
    /// redo go to whatever has the keyboard (the field, or a selected answer); ⌘N starts a new chat, ⌘W hides.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        // the picture viewer's lightbox, while it is up in this panel: Esc, ⌘W, ⌘Z, ⌘+ ⌘− ⌘0 are its (ImageViewer.swift), and
        // no other key is for what is behind the dim (⌘F, ⌘J, ⌘[ ⌘], ⌘D, the digit keys, a key a view behind would answer)
        if let o = QCImageViewer.shared.overlay, o.window === self { return QCImageViewer.shared.handle(e, in: self) }
        // ⌘D held to talk (QuickChat.holdTakes): Esc drops what was said and every other key does nothing. It stays FIRST, right after
        // the lightbox and before every other key routing here and in sendEvent: the Waiting list's ⌘↩ (Allow) and ⌘⌫ (Deny), the digit
        // keys and the chat's own chords must never fire in the middle of a hold, and a key added later goes below this line.
        if e.type == .keyDown, onHoldKey(e) { return true }
        // the digit keys (QCDigitKeys), by key code: no ⌘ digit is a text edit, and the key is taken at any step. Only while the
        // panel is the key window: ⌘1 typed in Settings is Settings', never the chat's size.
        if isKeyWindow, let action = QCDigitKeys.action(for: e) {
            takeDigit(action, e)
            return true
        }
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // ⌘[ and ⌘] (exactly ⌘): the previous and next message of the user's, matched by KEY CODE, so they work on any layout (the
        // Ukrainian х and ї are on those keys, and ї and ґ keep typing: shortcutLetter, which the Edit keys use, is left alone)
        // (only while the panel is the key window: ⌘[ typed in Settings or another app is never the chat's)
        // (⌥⌘[ and ⌥⌘]: the previous and next answer, the same way)
        if isKeyWindow {
            let mods = flags.intersection([.command, .option, .control, .shift])
            if mods == [.command] {
                switch Int(e.keyCode) {
                case kVK_ANSI_LeftBracket: if onNavigate(.previousPrompt) { return true }
                case kVK_ANSI_RightBracket: if onNavigate(.nextPrompt) { return true }
                default: break
                }
            } else if mods == [.command, .option] {
                switch Int(e.keyCode) {
                case kVK_ANSI_LeftBracket: if onNavigate(.previousAnswer) { return true }
                case kVK_ANSI_RightBracket: if onNavigate(.nextAnswer) { return true }
                default: break
                }
            }
        }
        // ⌥⇧⌘C (exactly those), matched by the letter the way the Edit keys are (shortcutLetter: on a layout without Latin
        // letters, Cyrillic, the C key's place): the whole chat as Markdown. macOS has no system shortcut on it and the
        // field's Edit keys never use ⌥⇧⌘. Only while the panel is the key window.
        if isKeyWindow, flags.intersection([.command, .option, .control, .shift]) == [.command, .option, .shift], Self.shortcutLetter(e) == "c" {
            guard !e.isARepeat else { return true }
            onCopyChat()
            return true
        }
        guard flags.contains(.command), !flags.contains(.control), !flags.contains(.option),
              let key = Self.shortcutLetter(e) else { return super.performKeyEquivalent(with: e) }
        let shift = flags.contains(.shift)
        var action: Selector?
        switch key {
        case "x": action = #selector(NSText.cut(_:))
        case "c" where shift: onCopyAnswer(); return true        // the answer, not the selection (⌘C copies that)
        case "c": action = #selector(NSText.copy(_:))
        case "v": action = #selector(NSText.paste(_:))
        case "a": action = #selector(NSText.selectAll(_:))
        case "z": action = shift ? Selector(("redo:")) : Selector(("undo:"))
        case "d" where !shift: onDictate(e.isARepeat, e.keyCode, e.timestamp); return true
        // moving in the chat (⌘J the latest, ⇧⌘J the start of the answer in view; ⌘[ ⌘] and ⌥⌘[ ⌥⌘] are above, by key code): taken only
        // when the chat window has something to scroll, and never a text edit, so the field keeps its keys
        case "j" where isKeyWindow: if onNavigate(shift ? .answerStart : .latest) { return true }
        // find in chat: ⌘F opens it (the field, an answer and a page all send it here first), ⌘G and ⇧⌘G step through the matches
        case "f" where isKeyWindow && !shift: if onFind() { return true }
        case "g" where isKeyWindow: if onFindStep(shift ? -1 : 1) { return true }
        case "n" where !shift: onNewChat(); return true
        case "w" where !shift: onClose(); return true
        default: break
        }
        // to the panel's own first responder (and up its chain), not NSApp's key window: the same thing in the app, where
        // this panel is the key window, and a check's panel (QCQuiet) is never key
        if let action, firstResponder?.tryToPerform(action, with: self) == true || NSApp.sendAction(action, to: nil, from: self) { return true }
        return super.performKeyEquivalent(with: e)
    }

    init() {
        // titled and resizable for the window server's own resize zones; the title bar is transparent and empty, and the
        // content goes under it (fullSizeContentView), so nothing of a title bar shows
        super.init(contentRect: NSRect(x: 0, y: 0, width: QuickChatRoot.width + 2 * QuickChatRoot.margin, height: 140),
                   styleMask: Self.style, backing: .buffered, defer: false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        if #available(macOS 11, *) { titlebarSeparatorStyle = .none }
        for b: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(b)?.isHidden = true }
        tabbingMode = .disallowed
        NotificationCenter.default.addObserver(forName: NSWindow.willStartLiveResizeNotification, object: self, queue: .main) { [weak self] _ in
            self?.beginResize()
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: self, queue: .main) { [weak self] _ in
            self?.endResize()
        }
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = false     // dragging is QCDragSurface's (DragSurface.swift), from the empty areas only
        isMovable = QCDragView.movesWindow      // performDrag needs it; with moving off nothing, not even the window server, moves it
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
    }

    /// With Caps Lock on, macOS (not cl_quick) puts its own round "⇪" badge under the caret, in a text-input window of its
    /// own (TUINSWindow, a remote view) that it adds to the key window as a child. In the bar that lands on the picker row, so
    /// that window is kept invisible; the field shows a small Caps Lock mark of its own instead (QCField).
    override func addChildWindow(_ child: NSWindow, ordered place: NSWindow.OrderingMode) {
        super.addChildWindow(child, ordered: place)
        if NSEvent.modifierFlags.contains(.capsLock), String(describing: type(of: child)).hasPrefix("TUI") {
            child.alphaValue = 0
            child.ignoresMouseEvents = true
        }
    }

    /// A digit key's action: an input method's composition in the field is committed first (the key would otherwise cut it
    /// short, or be read as part of it), then the action runs. A held key's repeats do nothing.
    private func takeDigit(_ action: QCDigitAction, _ e: NSEvent) {
        guard !e.isARepeat else { return }
        if let tv = firstResponder as? NSTextView, tv.hasMarkedText() { tv.unmarkText() }
        onDigit(action)
    }

    /// The digit keys without ⌘ (⌃ digits) are no key equivalents AppKit offers performKeyEquivalent first, and the
    /// field would take them as text: they are read here, before the event goes anywhere, and handled as the ⌘ digits are
    /// (QCDigitKeys). Caps Lock off again: a text-input window kept invisible for it is back to normal (macOS may reuse it).
    override func sendEvent(_ event: NSEvent) {
        // a click of the person's ends Hold to talk's guard against Dictation's late words (the field is theirs again)
        if event.type == .leftMouseDown || event.type == .rightMouseDown || event.type == .otherMouseDown { onMouseDown() }
        // a pinch of the trackpad while the picture viewer is up in this panel zooms the picture, whichever view or responder
        // the window would have handed it to (the canvas, the overlay that has the keyboard, the hosting view, the chat's scroll
        // view behind): taken here, at the window, before it goes anywhere, as the keys below are.
        // (A real trackpad pinch never reached the app in this non-activating panel, 2026-12-01: this is for the day macOS delivers it.)
        if event.type == .magnify, let o = QCImageViewer.shared.overlay, o.window === self {
            QCImageViewer.shared.pinch(event)
            return
        }
        // while the lightbox is up the pointer is its alone: the hidden chat's views (the messages' selectable text: an I-beam)
        // get no cursor-update event (enter and exit go on, so their hover states end), and the lightbox sets the pointer last
        // after any other event (QCViewerOverlay)
        if QCViewerOverlay.pointerEvents.contains(event.type), let o = QCImageViewer.shared.overlay, o.window === self {
            if o.takesPointer(event) { return }
            Self.pointerDelivered?(event)
            super.sendEvent(event)
            o.pointerAfter(event)
            return
        }
        // the picture viewer's lightbox is up in this panel: no key is read for the chat behind the dim (⌃ digits, fn arrows,
        // ⇧fn, Esc's bars); it goes on as it is, to the lightbox (QCViewerOverlay, QuickChatPanel.performKeyEquivalent)
        if event.type == .keyDown, let o = QCImageViewer.shared.overlay, o.window === self { super.sendEvent(event); return }
        // ⌘D held to talk (QuickChat.holdTakes): Esc drops what was said and every other key does nothing, before it goes anywhere.
        // It stays FIRST, right after the lightbox and before every other key read here (the digit keys, the function arrows, Esc's
        // bars, the Waiting list's keys): none of them may fire in the middle of a hold, and a key added later goes below this line.
        if event.type == .keyDown, onHoldKey(event) { return }
        if event.type == .keyDown, !event.modifierFlags.contains(.command), let action = QCDigitKeys.action(for: event) {
            takeDigit(action, event)
            return
        }
        // The chat's function-arrow keys (chatKey): fn↑ fn↓ step thinking, fn→ fn← the model, ⇧fn↑ ⇧fn↓ scroll the answers a
        // page. A Mac laptop has no Page Up, Page Down, End or Home keys: fn↑, fn↓, fn→ and fn← arrive as those key codes
        // with the function flag, indistinguishable from the dedicated keys (which do the same). They act while the field,
        // an answer or a page has the keyboard: read here, before the event goes anywhere (the field would scroll or move
        // its own caret), as the digit keys are. Not while the field is composing (marked text: an input method owns these
        // keys). A step key is taken even at the last step (it does nothing there); a scroll key only when the chat window
        // has answers to move in. The arrows themselves are never taken: they keep their text meaning.
        if event.type == .keyDown, isKeyWindow, (firstResponder as? NSTextView)?.hasMarkedText() != true,
           let key = Self.chatKey(keyCode: Int(event.keyCode), flags: event.modifierFlags) {
            switch key {
            case .step(let model, let by): onStep(model, by); return
            case .scroll(let nav): if onNavigate(nav) { return }
            }
        }
        // Esc (no modifier) closes the find bar, then the selection's bar, before it goes anywhere (the field's Esc, a page's):
        // so the first Esc closes the bar and the second hides the panel. Not while the field is composing.
        if event.type == .keyDown, isKeyWindow, Int(event.keyCode) == kVK_Escape,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask).intersection([.command, .option, .control, .shift]).isEmpty,
           (firstResponder as? NSTextView)?.hasMarkedText() != true, onLayerEscape() { return }
        if event.type == .flagsChanged, !event.modifierFlags.contains(.capsLock) {
            for w in childWindows ?? [] where String(describing: type(of: w)).hasPrefix("TUI") && w.alphaValue == 0 {
                w.alphaValue = 1
                w.ignoresMouseEvents = false
            }
        }
        super.sendEvent(event)
    }

    /// What a chat key does: a step of the model (true) or of thinking (false), up (1) or down (-1), or a move of the answers.
    enum ChatKey: Equatable { case step(model: Bool, by: Int), scroll(QCNav) }

    /// The chat's key for a key code and modifiers, if it is one: fn↑ fn↓ (Page Up, Page Down, no modifier) thinking up, down;
    /// fn→ fn← (End, Home, no modifier) the model up, down; ⇧fn↑ ⇧fn↓ (⇧ only) the answers a page up, down. The function and
    /// numeric-pad flags are outside the comparison (a dedicated key has neither), so a ⌘, ⌥, ⌃ or other ⇧ combination is not
    /// ours, nor is ⇧End or ⇧Home.
    static func chatKey(keyCode: Int, flags: NSEvent.ModifierFlags) -> ChatKey? {
        let mods = flags.intersection(.deviceIndependentFlagsMask).intersection([.command, .option, .control, .shift])
        if mods.isEmpty {
            switch keyCode {
            case kVK_PageUp: return .step(model: false, by: 1)
            case kVK_PageDown: return .step(model: false, by: -1)
            case kVK_End: return .step(model: true, by: 1)
            case kVK_Home: return .step(model: true, by: -1)
            default: return nil
            }
        }
        if mods == [.shift] {
            switch keyCode {
            case kVK_PageUp: return .scroll(.pageUp)
            case kVK_PageDown: return .scroll(.pageDown)
            default: return nil
            }
        }
        return nil
    }

    /// Titled (for the system's resize zones), resizable, the content under the title bar, and never activating cl_quick.
    static let style: NSWindow.StyleMask = [.titled, .resizable, .fullSizeContentView, .nonactivatingPanel]

    /// Hidden (Esc, ⌘W, ✕, the shortcut) with the pointer over an empty area: its open hand goes with it, at once (the
    /// occlusion notice the drag surfaces also act on comes later).
    override func orderOut(_ sender: Any?) {
        QCFloat.shared.hide()            // the usage card goes with the panel (hidden under the pointer gets no mouse-exit)
        QCKeys.shared.close()            // and the keys list
        QuickChat.shared.model.quick.hideBar()        // and the selection's bar
        QuickChat.shared.model.scroll.left.reset()    // and the edge handles' stacks (no mouse-exit under a hidden window either)
        QuickChat.shared.model.scroll.right.reset()
        QCSpeech.shared.stop()           // nothing is read aloud from a hidden panel
        AddressPrivacy.shared.endHover() // and a revealed address goes blurred again (no mouse-exit either)
        super.orderOut(sender)
        quietKey = false
        QCDragView.dropHand()
    }

    // ── checks only (QCQuiet.on): never on a screen, never seen, never clicked, never the keyboard ────────────────────
    /// Whether the panel would be the key window now (QCQuiet: makeKey only notes it).
    var quietKey = false
    override var isKeyWindow: Bool { QCQuiet.on ? quietKey : super.isKeyWindow }
    override func makeKey() {
        guard QCQuiet.on else { return super.makeKey() }
        quietKey = true
        refocus()              // what becoming key does, without taking the keyboard from the session the checks run in
    }
    override func makeKeyAndOrderFront(_ sender: Any?) {
        guard QCQuiet.on else { return super.makeKeyAndOrderFront(sender) }
        orderFrontRegardless(); makeKey()
    }
    override func orderFrontRegardless() {
        if QCQuiet.on { alphaValue = 0 }       // off every screen already: no pointer reaches it
        super.orderFrontRegardless()
    }
    /// A titled window is held below the menu bar when it is ordered in; off every screen it stays where it was put.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        QCQuiet.on ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }

    /// The field takes the keyboard (the window's one QCTextView), unless it has it already.
    func focusField() {
        guard let content = contentView else { return }
        var field: QCTextView?
        func walk(_ v: NSView) { if field == nil { if let t = v as? QCTextView { field = t } else { v.subviews.forEach(walk) } } }
        walk(content)
        if let field, firstResponder !== field { makeFirstResponder(field) }
    }

    /// Key again (after a menu, Settings, a resize or a move took the keyboard elsewhere): the keyboard goes back to the
    /// field, unless some other text (a selected answer) has it.
    override func becomeKey() {
        super.becomeKey()
        refocus()
    }
    private func refocus() { if !(firstResponder is NSText) { focusField() } }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onEscape() }

    /// While the picture viewer's lightbox is up in this panel it keeps the keyboard: whatever outside it is handed the
    /// keyboard (the field on opening, its focus tick, ⌘F, a model choice) is remembered as where it goes back to when the
    /// lightbox closes (QCViewerOverlay.remember), and nothing else changes.
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        if let o = QCImageViewer.shared.overlay, o.window === self {
            if let v = responder as? NSView, v === o || v.isDescendant(of: o) { return super.makeFirstResponder(responder) }
            o.remember(responder)
            return true
        }
        return super.makeFirstResponder(responder)
    }
}

/// The panel's content. It doesn't drag by itself (its SwiftUI views catch the mouse): QCDragSurface does, behind them.
final class QuickChatHostingView: NSHostingView<QuickChatRoot> {
    required init(rootView: QuickChatRoot) {
        super.init(rootView: rootView)
        // the transparent title bar is no safe area: the card starts at the window's top edge (QuickChatRoot also ignores it)
        if #available(macOS 13.3, *) { safeAreaRegions = [] }
        // Pictures and image files dropped anywhere on the panel (the bar, the chat, the header) are attached to the
        // message. A drag is no press: the drag surfaces (QCDragView, which move the window from a mouse-down) aren't
        // registered for it, so AppKit goes up to this view, and a drop never starts a move.
        registerForDraggedTypes([.fileURL] + QCImages.dataTypes)
    }
    @MainActor required dynamic init?(coder: NSCoder) { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard QCImages.isImageDrag(sender.draggingPasteboard) else { return super.draggingEntered(sender) }
        rootView.model.dropTarget = true
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        QCImages.isImageDrag(sender.draggingPasteboard) ? .copy : super.draggingUpdated(sender)
    }
    override func draggingExited(_ sender: NSDraggingInfo?) {
        rootView.model.dropTarget = false
        super.draggingExited(sender)
    }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        QCImages.isImageDrag(sender.draggingPasteboard) ? true : super.prepareForDragOperation(sender)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard QCImages.isImageDrag(sender.draggingPasteboard) else { return super.performDragOperation(sender) }
        rootView.model.dropTarget = false
        return rootView.model.attachFromDrop(sender.draggingPasteboard)
    }
    override func draggingEnded(_ sender: NSDraggingInfo) {
        rootView.model.dropTarget = false
        super.draggingEnded(sender)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // This view covers the whole panel: nothing here may let the window server start a move.
    override var mouseDownCanMoveWindow: Bool { false }
    /// Under the picture viewer's lightbox the pointer is the lightbox's (QCViewerOverlay): SwiftUI's own is not set.
    override func cursorUpdate(with event: NSEvent) { if !QCImageViewer.shared.covers(self) { super.cursorUpdate(with: event) } }

    /// Called (once per turn of the run loop) when the content's ideal size changed (a line more in the field, say), and
    /// when its size constraints did: the least height macOS holds the window to. Should SwiftUI change that least height
    /// AFTER the ideal one (the likely reason a macOS 26 runner kept the bar three lines tall), fit() sets the smaller frame
    /// while the old least height still stands, AppKit takes the frame back (the top edge staying), and without this
    /// nothing fits again once the least height comes down: the bar keeps the lines just deleted. Fitting again when the
    /// constraints change ends at the content's height in either order (Checks/panel: "late least height").
    var onIntrinsicChange: () -> Void = {}
    /// Set while QuickChat.fit() changes the frame: the constraint updates that change brings are its own.
    var fitting = false
    private var told = false
    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        tell()
    }
    override func updateConstraints() {
        super.updateConstraints()
        if !fitting { tell() }
    }
    private func tell() {
        guard !told else { return }
        told = true
        DispatchQueue.main.async { [weak self] in self?.told = false; self?.onIntrinsicChange() }
    }
}
