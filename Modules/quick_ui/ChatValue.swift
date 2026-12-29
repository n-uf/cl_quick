// The UI module (Modules/quick_ui): what the chat's bar and window show, as values, and what they ask of the app, as one closure. The app
// reads its model into a QCChatValue each time the root is drawn (a QCLive: Sources/ChatWiring.swift) and does what a QCChatAct says;
// the views below the root are handed plain values, so a piece of an answer that streams in is read once, not once per view.

import AddressPrivacy
import AppKit
import ProfileCore
import cl_ui

// MARK: - What the chat shows

/// The bar or the chat window, as it is now.
public struct QCChatValue {
    /// The chat has messages (or some waiting): the window, not the bar.
    public var isWindow = false
    public var header = QCHeaderValue()
    /// What waits for the person: the strip, its list's rows, and a quiet line about what a key couldn't do.
    public var waitingStrip = WaitingStripValue(needYou: 0, waiting: 0)
    public var waitingRows: [WaitingRowValue] = []
    public var waitingNotice: String?
    /// The height the bar's open list is cut to, where the bar would not fit the screen; nil: as tall as it is made to be.
    public var waitingCap: CGFloat?
    /// One line after a switch: "Main is on <address> now.".
    public var accountNote: QCWords?
    public var dictationNote: String?
    public var imageNote: String?
    public var voiceNote: QCVoiceNote?
    /// What stands in the way (the bar: over the field; the window: under the chat).
    public var notice: QCChatNotice?
    /// The camera key without Screen Recording permission: a note of its own, beside any other.
    public var screenAccess: QCProblemValue?
    public var turns: [QCTurnValue] = []
    public var queued: [QCQueuedValue] = []
    /// The line under a chat that has ended.
    public var ended: String?
    /// The answer, and the message of the user's, copied a moment ago.
    public var copied: UUID?
    public var copiedQuestion: UUID?
    public var attached = QCAttachRowValue(items: [], preparing: 0, lit: nil)
    public var field = QCFieldValue()
    public var controls = QCControlsValue()
    /// Find in chat while its bar is open.
    public var find: QCFindValue?
    /// A key is held to talk, a drag with images is over the panel.
    public var holding = false
    public var dropTarget = false
    /// The chat's text changed; a message was sent.
    public var scrollTick = 0
    public var followTick = 0
    /// The face the chat is drawn in (Settings ▸ General ▸ Face).
    public var face = Face.std
    /// Drawn for Increase contrast; nil: as the person's setting says (a picture or a check says it).
    public var highContrast: Bool?
    public init() {}
}

public enum QCChatNotice {
    case problem(QCProblemValue)
    /// A switch of account; nil: its note is hidden (the sign-in goes on), and nothing else is said in its place.
    case switching(QCSwitchValue?)
}

/// The header: the meters of the account in use.
public struct QCHeaderValue {
    /// "API key", while the chat runs on it.
    public var keyTag: String?
    /// The account's numbers as they show at the time asked; nil: none known.
    public var level: (() -> ProfileDisplay)?
    public init() {}
}

/// One question and its answer.
public struct QCTurnValue: Identifiable {
    public let id: UUID
    public var question = ""
    /// The question's words and its pictures' chips, in line; empty: pictures or files alone, with no bubble.
    public var words: [QCSentLine.Piece] = []
    /// The system may select and copy the words (not with a chip among them).
    public var selectable = true
    public var attachments: [QCAttachment] = []
    /// The quiet line about the API key, above the question that began the chat or under the one the plan refused.
    public var keyNote: (text: String, above: Bool)?
    /// What it thought, while it was asked to think.
    public var thought: Thought?
    public var answer = ""
    /// The answer's blocks where they are known already (one that streamed in); nil: read from its text.
    public var blocks: [QuickChatBlock]?
    /// Where find has matches in it.
    public var marks = QCFindMarks()
    /// On its way, and while a web tool runs what it does ("Reading example.com…").
    public var busy = false
    public var activity: String?
    /// Ended with an answer (or stopped by the user): it has its row of keys, and the words after them ("Opus 5.5 · high · 7.8 s").
    public var finished = false
    public var footer = ""
    /// It is being read aloud.
    public var reading = false
    public var problem: QCProblemValue?
    /// Refused on a limit that has room again: Retry.
    public var retry = false

    public struct Thought {
        public var text: String
        public var underWay: Bool
        public var seconds: Double?
        public init(text: String, underWay: Bool, seconds: Double?) { self.text = text; self.underWay = underWay; self.seconds = seconds }
    }

    public init(id: UUID) { self.id = id }

    /// The question, or the answer, has words to copy.
    var hasQuestionText: Bool { !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var hasAnswerText: Bool { !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// A message sent while an answer runs (or a limit holds the account): in the chat at once, with what it waits for.
public struct QCQueuedValue: Identifiable {
    public let id: UUID
    public var words: [QCSentLine.Piece] = []
    public var selectable = true
    public var attachments: [QCAttachment] = []
    public var note = ""
    public init(id: UUID) { self.id = id }
}

/// A key in a notice; an address in it is blurred until it is clicked.
public struct QCNoticeKey {
    let title: String
    let address: String?
    let after: String
    let ghost: Bool
    let waits: Bool
    let shortcut: String?
    let press: () -> Void
    /// `ghost`: the quieter look, beside another key. `waits`: what it does is under way (dimmed, and off). `shortcut`: the panel's own
    /// key that does the same, shown on it ("⇧⌘S").
    public init(_ title: String, address: String? = nil, after: String = "", ghost: Bool = false, waits: Bool = false, shortcut: String? = nil,
                press: @escaping () -> Void) {
        self.title = title; self.address = address; self.after = after; self.ghost = ghost; self.waits = waits; self.shortcut = shortcut; self.press = press
    }
}

/// Why an answer didn't come, and what to do about it.
public struct QCProblemValue {
    /// The title, semibold, then what more there is to say.
    public var words: QCWords
    /// What the program said, as it is.
    public var detail: String?
    public var keys: [QCNoticeKey] = []
    /// What Verify found, under the keys, and the key that reopens cl_quick then.
    public var found: String?
    public var reopen: QCNoticeKey?
    /// Nothing went wrong (every profile is disabled, as the person chose): said without the red.
    public var calm = false
    public init(words: QCWords) { self.words = words }
}

/// A switch of the profile to another account.
public struct QCSwitchValue {
    /// Claude Code's sign-in is open: its pulsing mark, and the note's × (`hide`).
    public var waiting: Bool
    /// Amber, not red: it waits, or nothing went wrong.
    public var caution: Bool
    public var words: QCWords
    /// What to do in the browser, in order.
    public var steps: [QCWords]
    public var keys: [QCNoticeKey]
    public var hide: () -> Void
    public init(waiting: Bool, caution: Bool, words: QCWords, steps: [QCWords], keys: [QCNoticeKey], hide: @escaping () -> Void) {
        self.waiting = waiting; self.caution = caution; self.words = words; self.steps = steps; self.keys = keys; self.hide = hide
    }
}

/// The message field.
public struct QCFieldValue {
    /// What is typed, as this value was read.
    public var text = ""
    /// The same as it is when asked: a key typed is in the app before the field is drawn again.
    public var now: () -> String = { "" }
    /// The words for a picture: each chip its picture's name.
    public var plain: () -> String = { "" }
    /// The latest request for the field to take the keyboard (FocusRouter).
    public var focus = ChatFocusRequest()
    public var chips: QCFieldChips?
    /// Another number at every reading, so that the field is brought up to date at each one (the picture behind a chip may be another now).
    public var reading = 0
    public init() {}
}

/// The row under the field.
public struct QCControlsValue {
    public struct Profile {
        public var name: String
        /// How full its fuller limit is: the dot's colour.
        public var share: Double?
        /// A sign-in is waited for and its note is hidden.
        public var waiting: Bool
        public init(name: String, share: Double?, waiting: Bool) { self.name = name; self.share = share; self.waiting = waiting }
    }
    /// A step control's steps, the one in use, and how warm it is drawn (0 plain, 1 warm, 2 warmer).
    public struct Steps {
        public var steps: [Step] = []
        public var index: Int?
        public var tint = 0
        public init() {}
        public init(steps: [Step], index: Int?, tint: Int) { self.steps = steps; self.index = index; self.tint = tint }
    }
    public struct Step {
        /// The full name (VoiceOver), the label's words, and its letter in a narrow row.
        let title: String
        let label: String
        let letter: String
        let costly: Bool
        /// The model takes this step (thinking levels it doesn't are shown faint and do nothing).
        let takes: Bool
        public init(title: String, label: String, letter: String, costly: Bool, takes: Bool = true) {
            self.title = title; self.label = label; self.letter = letter; self.costly = costly; self.takes = takes
        }
    }

    public var profile: Profile?
    public var model = Steps()
    public var thinking = Steps()
    /// The account's numbers for the bar's indicator, at the time asked; nil: no window is known.
    public var usage: (() -> ProfileDisplay)?
    public var canShoot = true
    public var mic = QCMicState.off
    public var micEngine = QCMicEngine.transcriber
    public var micLanguage: QCVoiceLanguageShown?
    public var holdToTalk = false
    /// Nothing to send; a key is held to talk (letting go sends); an answer is on its way.
    public var empty = true
    public var holding = false
    public var busy = false
    public init() {}
}

// MARK: - What the chat asks

public enum QCStepper { case model, thinking }

/// What a key, a press or a gesture in the chat asks of the app.
public enum QCChatAct {
    case newChat, hide, send, stop, again, screenshot, dictate, pickProfile
    case copyAnswer(UUID), copyQuestion(UUID), speak(UUID), unqueue(UUID)
    /// A code block's text to the clipboard, and its page to the Preview window.
    case copy(String), openPage(String)
    /// The bar `j` of a control; a step up (1) or down (-1); the same going round. True when it changed something.
    case pick(QCStepper, Int), step(QCStepper, by: Int), cycle(QCStepper, by: Int)
    // the field: `submit` with whether it holds marked text (Dictation's provisional words)
    case typed(String), submit(marked: Bool), escape, resized, deleteEmpty, recall(older: Bool), focusField
    /// Pictures or files on a pasteboard: true when they were taken.
    case paste(NSPasteboard), drop(NSPasteboard)
    /// Text pasted (or dropped) into the field, so multi-line local text taints the chat's web tool policy.
    case pastedText(String)
    /// A drag with pictures came over the panel, or left it.
    case dragOver(Bool)
    case hoverAttachment(UUID?), removeAttachment(UUID)
    case findType(String), findStep(Int), findEscape, findClose
    // "Waiting on you": a row by its id, with the digest of the request as the row drew it
    case waitingOpened(Bool), waitingShow(String), waitingAllow(String, String?), waitingDeny(String, String?), waitingAsk(String)
    case waitingClear(String), waitingClearAll([String]), waitingSend(String, String, [WaitingAnswer]), waitingCopy(String)
}

public struct QCChatActions {
    private let run: (QCChatAct) -> Bool
    public init(_ run: @escaping (QCChatAct) -> Bool) { self.run = run }
    @discardableResult func callAsFunction(_ act: QCChatAct) -> Bool { run(act) }
}

/// The words of the answer on its way, straight to the chat's text: `grew` says that there are more, and the text reads the last turn as it
/// is when it is laid out next. Nothing around the text is read or drawn for them, as it is for any other change (the window's QCLive).
@preconcurrency @MainActor public final class QCTextFeed {
    /// The last turn now, and the scroll tick that came with its words.
    let last: () -> (turn: QCTurnValue, tick: Int)?
    weak var transcript: QCTranscriptView?
    public init(last: @escaping () -> (turn: QCTurnValue, tick: Int)?) { self.last = last }
    public func grew() { transcript?.wordsCame() }
}

/// What the app says of a pasteboard: which pictures it takes from one.
public struct QCPictureBoard {
    let types: [NSPasteboard.PasteboardType]
    let isDrag: (NSPasteboard) -> Bool
    let fieldKeeps: (NSPasteboard) -> Bool
    let pastes: (NSPasteboard) -> Bool
    /// `types`: picture data a drag may carry, besides files. `isDrag`: a drag of pictures or files the chat takes. `fieldKeeps`: such a
    /// drag that is the field's own all the same, dropped on it (text with a picture of it). `pastes`: Paste would attach what is there.
    public init(types: [NSPasteboard.PasteboardType], isDrag: @escaping (NSPasteboard) -> Bool, fieldKeeps: @escaping (NSPasteboard) -> Bool,
                pastes: @escaping (NSPasteboard) -> Bool) {
        self.types = types; self.isDrag = isDrag; self.fieldKeeps = fieldKeeps; self.pastes = pastes
    }
}

/// What the chat's views share: the way to ask, how an answer is read, and the panel's own helpers.
public struct QCChatParts {
    let act: QCChatActions
    let answers: QCAnswerSource
    let scroll: QCChatScroll
    let feed: QCTextFeed
    let targets: QCStepTargets
    /// The usage card's window, and the keys list.
    let card: QCFloat
    let keys: QCKeys
    let lightbox: QCLightboxState
    let board: QCPictureBoard
    let privacy: AddressPrivacy
    public init(act: QCChatActions, answers: QCAnswerSource, scroll: QCChatScroll, feed: QCTextFeed, targets: QCStepTargets, card: QCFloat, keys: QCKeys,
                lightbox: QCLightboxState, board: QCPictureBoard, privacy: AddressPrivacy) {
        self.act = act; self.answers = answers; self.scroll = scroll; self.feed = feed; self.targets = targets; self.card = card; self.keys = keys
        self.lightbox = lightbox; self.board = board; self.privacy = privacy
    }
}
