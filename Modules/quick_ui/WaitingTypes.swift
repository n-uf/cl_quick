// The UI module (Modules/quick_ui): "Waiting on you", the values its views take. The logic fills them and passes them in; a view never
// reaches the sessions, the helper or any file. Sketch: docs/design/waiting-on-you-actions-sketch.html (round 2).

import Foundation

/// One session that waits for the person: what the list's row shows.
public struct WaitingRowValue: Identifiable, Equatable {
    public enum Kind: Equatable { case permission, question, finished, paused, failed }
    /// Where the session runs: what Open can bring forward (the Terminal window, the Claude app), or `elsewhere` (SSH, the cloud),
    /// where the request is answered there and cl_quick only says so.
    public enum Place: Equatable { case terminal, claudeApp, elsewhere }
    /// Allow and Deny (or Send, on a question): `.ready` only for a row the app can answer; `.sending` right after a click, `.sent` once
    /// the answer has gone to the helper (a permission row says "Sent", never the outcome: a terminal answer can win a race; a question
    /// row keeps saying "Sending…" until the session has taken it). `.answered` and `.answeredInSession` belong to a question that has
    /// just ended: the row shows "Answered" (cl_quick's answer was taken) or "Answered in the session" for a few seconds, then goes.
    public enum ActionState: Equatable { case none, ready, sending, sent, answered, answeredInSession }

    public var id: String
    /// The session's folder, e.g. "website".
    public var folder: String
    /// The profile's name, shown only when two profiles are on.
    public var profile: String?
    public var place: Place
    public var kind: Kind
    /// How long it has waited, formatted by the logic ("12 min").
    public var waitingFor: String
    /// One line: what is asked (the command, the file), the question, or the start of the last answer.
    public var summary: String
    /// What a click on the row opens in place; nil: the row can't be opened.
    public var detail: WaitingDetailValue?
    public var actions: ActionState
    /// Allow is enabled only once the whole request is on screen (the row opened and its box shown whole).
    public var needsFullView: Bool
    /// A plain word for a few clear risks ("Force push", "Deletes files"): an outlined amber tag, and Allow drawn quiet.
    public var warning: String?
    /// The digest of the request as this row shows it: the view hands it back with Allow and Deny, so the answer is for exactly what was
    /// drawn. nil: the row has no request to answer.
    public var digest: String?
    /// The session's own title (the name it was given in the Claude app or Claude Code): the row's name when there is one; the
    /// folder is the name otherwise. Never the binary's name.
    public var title: String?
    /// A short word that tells two rows of one name apart (set by the logic only when the names would be the same).
    public var hint: String?
    /// One short plain line about the row, under its facts ("Couldn't open that window"). Set on a permission row, the row shows Open
    /// only: no Review, Deny or Allow.
    public var note: String?
    /// A session's question as the form draws it (the logic has made every text safe to draw): the questions with their choices. Set on a
    /// question row that has its request; the form is live (Send) only when `actions` is `.ready`, else it is read-only and the row has
    /// Open and Copy question. nil: a question known only by its words (`detail`).
    public var questions: [WaitingQuestionValue]?

    public init(id: String, folder: String, profile: String? = nil, place: Place, kind: Kind, waitingFor: String, summary: String,
                detail: WaitingDetailValue? = nil, actions: ActionState = .none, needsFullView: Bool = false, warning: String? = nil,
                digest: String? = nil, title: String? = nil, hint: String? = nil, note: String? = nil, questions: [WaitingQuestionValue]? = nil) {
        self.id = id; self.folder = folder; self.profile = profile; self.place = place; self.kind = kind; self.waitingFor = waitingFor
        self.summary = summary; self.detail = detail; self.actions = actions; self.needsFullView = needsFullView; self.warning = warning
        self.digest = digest; self.title = title; self.hint = hint; self.note = note; self.questions = questions
    }

    /// What the row is called: the session's title, else its folder.
    public var name: String { (title?.isEmpty == false ? title : nil) ?? folder }
}

/// One question of a session's question (the AskUserQuestion tool), as the form draws it. Every text is already safe to draw (the logic
/// made it so: control, bidi and invisible characters shown as their codes) and whole (never cut; a line break is shown as " ⏎ " in a
/// label or a description).
public struct WaitingQuestionValue: Equatable {
    public struct Option: Equatable {
        public var label: String
        public var detail: String
        public init(label: String, detail: String = "") { self.label = label; self.detail = detail }
    }
    /// The short tag over the question ("Database"); may be empty.
    public var header: String
    public var text: String
    public var options: [Option]
    /// Several options may be ticked (the session takes them as one answer).
    public var multiple: Bool
    public init(header: String = "", text: String, options: [Option] = [], multiple: Bool = false) {
        self.header = header; self.text = text; self.options = options; self.multiple = multiple
    }
}

/// What an opened row shows besides the row itself.
public struct WaitingDetailValue: Equatable {
    /// Claude's last words before the request (why it asks).
    public var claudeSaid: String?
    /// The whole request, already escaped (secrets masked): a command, an edit, a question, the last answer.
    public var fullText: String
    /// Claude's own one-line description of it, shown as Claude's claim.
    public var claudeSaysItDoes: String?
    public var lineCount: Int
    /// The session's folder; the view shortens it.
    public var folderPath: String?
    /// The permission mode in plain words ("asks before changes").
    public var mode: String?
    /// Something in the request looked like a password or key and is hidden in `fullText`: the box says so in a plain line.
    public var hidden: Bool

    public init(claudeSaid: String? = nil, fullText: String, claudeSaysItDoes: String? = nil, lineCount: Int, folderPath: String? = nil, mode: String? = nil,
                hidden: Bool = false) {
        self.claudeSaid = claudeSaid; self.fullText = fullText; self.claudeSaysItDoes = claudeSaysItDoes
        self.lineCount = lineCount; self.folderPath = folderPath; self.mode = mode; self.hidden = hidden
    }
}

/// The strip's counts: what needs the person (an OK or a question: `needYou`, with the amber dot; `questions` of them are questions) and everything that
/// waits (`failed` of them stopped on an error; the rest of the others ended their turn).
public struct WaitingStripValue: Equatable {
    public var needYou: Int
    public var waiting: Int
    public var questions: Int
    public var failed: Int
    public init(needYou: Int, waiting: Int, questions: Int = 0, failed: Int = 0) {
        self.needYou = needYou; self.waiting = waiting; self.questions = questions; self.failed = failed
    }
}
