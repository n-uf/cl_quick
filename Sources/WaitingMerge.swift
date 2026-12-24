// Waiting on you, the merge: the kit's shared Waiting board (what each profile's Claude Code sessions wait for: a permission, a
// question, a finished turn) and the Ask listener's pending requests (what a permission asks, whole), as the rows the strip and
// the list draw. Pure: the clock, the transcripts and the keys' states come in as parameters, so Checks/panel/waitinglogic.swift
// checks every case without a session.
//
// One row per request, and one per session that has none: a permission with an Ask request is one row with Allow and Deny
// (its board row, which Claude Code tells the hooks about some 6 s after the ask, is the same wait and is not a second row);
// a permission the Ask channel doesn't carry (a session that isn't a terminal one, the helper not asked) is a board row with
// Open only; a finished turn, a paused one and a failed one are board rows; a question is one row with its request (the form, Send)
// or, when no request carries it, a board row (Open, Copy question). A question that just ended shows "Answered" for a few seconds.
// The longest waiting comes first.

import ClaudeHooks
import Foundation
import quick_ui

/// One profile that has Waiting on, as the merge reads it.
struct WaitingProfileInput {
    var id: String
    var name: String
    /// The profile's Claude Code folder.
    var folder: String
    var board: [Waiting.Row]
    var requests: [Waiting.Ask.Request]
}

/// What a row's keys need and the value doesn't carry.
struct WaitingBinding: Equatable {
    var profile: String
    var session: String
    var place: WaitingRowValue.Place
    /// The Ask request behind Allow and Deny, and the digest of the request as the row showed it.
    var request: String?
    var digest: String?
    /// Claude's process, and the terminal it is on (`ttys003`) when the request said it.
    var pid: Int32?
    var tty: String?
    /// When the event behind the row happened (the request's time, or the board row's): Clear hides the row until a later one.
    var since: Date = .distantPast
}

/// How a session's Ask request ended, and when (the helper's word, read once by the kit's listener).
struct WaitingEnd: Equatable {
    var at: Date
    var word: Waiting.Ask.End
    /// The request that ended, when it was a session's question (kept in memory only, for the few seconds the row says what became of
    /// it, and for the row that stays when cl_quick could no longer answer it).
    var question: Waiting.Ask.Request? = nil

    /// How long a question that was answered ("Answered", "Answered in the session") stays as a row.
    static let answeredSeconds: TimeInterval = 4

    /// What a question that cl_quick could no longer answer says (the question is still open in the session).
    var questionNote: String {
        switch word {
        case .timedOut: return "Waited as long as it could for an answer here. The question is still open in the session."
        case .gone: return "cl_quick lost track of this question. It is still open in the session."
        default: return "cl_quick couldn't send that answer. The question is still open in the session."
        }
    }

    /// cl_quick stopped being able to answer while the session may still wait in the terminal (the helper's deadline, the helper gone,
    /// an answer it didn't take): the board's row stays, Open only, with `note`. `answered` and `elsewhere` end the wait: the row goes.
    var keepsRow: Bool { word == .timedOut || word == .gone || word == .ignored }

    /// The row's one line for those ends.
    var note: String {
        switch word {
        case .timedOut: return "cl_quick's time to answer ran out, answer in Terminal"
        case .gone: return "cl_quick lost track of this request, answer in Terminal"
        default: return "cl_quick couldn't send an answer, answer in Terminal"
        }
    }

    /// How long the end is remembered: the ones that keep a row as long as that row can stand, the others a few minutes.
    var memory: TimeInterval { keepsRow ? 86_400 : 600 }
}

/// What a click on Allow or Deny says when the request had already closed.
let waitingNotSent = "Not sent: the request had already closed, answer in Terminal"
/// What it says, for a request or a question, when the one behind the row is not the one the row showed any more.
func waitingChanged(_ what: String) -> String { "That \(what) changed after it was shown, so it wasn't answered. Look at it again in the session." }

struct WaitingMerged: Equatable {
    var rows: [WaitingRowValue]
    var bindings: [String: WaitingBinding]
    var strip: WaitingStripValue {
        WaitingStripValue(needYou: rows.filter { $0.kind == .permission || $0.kind == .question }.count, waiting: rows.count,
                          questions: rows.filter { $0.kind == .question }.count, failed: rows.filter { $0.kind == .failed }.count)
    }
}

enum WaitingMerge {
    /// The request ended before its board row said anything else: how much later (seconds) a board row of another reason must
    /// be than the request for the request to be old news (the session went on without it).
    static let staleAfter: TimeInterval = 5

    /// `ended`: "<profile>|<session>" → when that session's request ended; the board's permission row of the same wait (it began
    /// before the end) is not shown after it, so a row doesn't turn into an Open-only twin of itself as it goes.
    /// `answerWords`: row id → the words of the answer cl_quick sent for it (the row's line says "question · answer" meanwhile).
    static func merge(_ inputs: [WaitingProfileInput], now: Date, states: [String: WaitingRowValue.ActionState] = [:],
                      look: (String) -> WaitingTranscript.Look? = { _ in nil }, ended: [String: WaitingEnd] = [:],
                      answerWords: [String: String] = [:]) -> WaitingMerged {
        let showProfile = inputs.count > 1
        var entries: [(since: Date, row: WaitingRowValue, binding: WaitingBinding)] = []
        for p in inputs {
            func board(_ session: String, pid: Int32?) -> Waiting.Row? {
                p.board.first { $0.session == session && (pid == nil || $0.pid == nil || $0.pid == pid) }
            }
            /// A session's question as a row: the form's content, answerable only for a terminal session whose question the kit can answer
            /// (else read-only, with the plain reason as its note). `actions` and `note` as given by the caller for the ended ones.
            func questionRow(_ r: Waiting.Ask.Request, id: String, place: WaitingRowValue.Place, since: Date, said: WaitingTranscript.Look?,
                             actions: WaitingRowValue.ActionState?, note: String?, detail wanted: Bool = true, digest: String? = nil) -> WaitingRowValue {
                let values = WaitingQuestionText.values(r)
                let reason = WaitingQuestionText.readOnlyNote(place: place, answerable: WaitingQuestionText.answerable(r))
                let live = note == nil && reason == nil && actions == nil          // (a row of an ended question is never live)
                let text = WaitingQuestionText.plain(values)
                var line = WaitingQuestionText.summary(r)
                if let w = answerWords[id] { line += " · " + w }
                let detail = wanted ? WaitingDetailValue(claudeSaid: said?.said, fullText: text, claudeSaysItDoes: nil, lineCount: WaitingRequestText.lineCount(text),
                                                         folderPath: r.cwd.isEmpty ? nil : tilde(r.cwd), mode: WaitingWords.mode(r.permissionMode)) : nil
                return WaitingRowValue(id: id, folder: r.folder, profile: showProfile ? p.name : nil, place: place, kind: .question,
                                       waitingFor: WaitingWords.since(since, now: now), summary: line, detail: detail,
                                       actions: actions ?? (live ? (states[id] ?? .ready) : .none), needsFullView: false, warning: nil,
                                       digest: digest ?? (live ? r.digest : nil), title: said?.title, note: note ?? reason, questions: values)
            }
            func isTheWait(_ b: Waiting.Row, of r: Waiting.Ask.Request) -> Bool {
                b.reason == .needsPermission || (r.isQuestion && b.reason == .question)
            }
            var covered = Set<String>()          // the board rows a request stands for
            for r in p.requests.sorted(by: { ($0.time, $0.id) < ($1.time, $1.id) }) {
                let b = board(r.session, pid: r.claudePid)
                // the session went on past the ask (a finished turn, a question, a failure told after it): old news
                if let b, !isTheWait(b, of: r), b.since.timeIntervalSince(r.time) > staleAfter { continue }
                if let b { covered.insert(b.session + "|" + (b.pid.map(String.init) ?? "")) }
                let id = "\(p.id)|\(r.session)|\(r.id)"
                let said = WaitingTranscript.path(named: r.transcript, folder: p.folder).flatMap(look)
                if r.isQuestion {
                    let place = WaitingWords.place(entrypoint: b?.entrypoint ?? "cli")
                    let row = questionRow(r, id: id, place: place, since: r.time, said: said, actions: nil, note: nil)
                    // (the binding's digest is the row's: nil for a read-only question, so no answer can be bound to it)
                    entries.append((r.time, row, WaitingBinding(profile: p.id, session: r.session, place: place, request: r.id, digest: row.digest,
                                                                pid: r.claudePid, tty: r.tty, since: max(r.time, b?.since ?? r.time))))
                    continue
                }
                let full = WaitingRequestText.full(r)
                // part of it hidden as a likely password or key: Allow needs the whole text on screen (as it does for every permission)
                // and the box says so
                let hidden = WaitingRequestText.isMasked(r)
                let detail = WaitingDetailValue(claudeSaid: said?.said, fullText: full, claudeSaysItDoes: WaitingRequestText.description(r),
                                                lineCount: WaitingRequestText.lineCount(full), folderPath: r.cwd.isEmpty ? nil : tilde(r.cwd),
                                                mode: WaitingWords.mode(r.permissionMode), hidden: hidden)
                let row = WaitingRowValue(id: id, folder: r.folder, profile: showProfile ? p.name : nil,
                                          place: WaitingWords.place(entrypoint: b?.entrypoint ?? "cli"), kind: .permission,
                                          waitingFor: WaitingWords.since(r.time, now: now), summary: WaitingRequestText.summary(r),
                                          detail: detail, actions: states[id] ?? .ready, needsFullView: r.needsFullView || hidden,
                                          warning: WaitingWarn.words(tool: r.tool, command: WaitingRequestText.command(r)), digest: r.digest,
                                          title: said?.title)
                entries.append((r.time, row, WaitingBinding(profile: p.id, session: r.session, place: row.place, request: r.id,
                                                            digest: r.digest, pid: r.claudePid, tty: r.tty, since: max(r.time, b?.since ?? r.time))))          // (the board row it covers is the same wait: Clear hides up to both)
            }
            // a question that ended: "Answered" or "Answered in the session" for a few seconds, whatever the board says meanwhile
            for (key, e) in ended.sorted(by: { $0.key < $1.key }) where key.hasPrefix(p.id + "|") {
                guard let r = e.question, e.word == .answered || e.word == .elsewhere, now.timeIntervalSince(e.at) < WaitingEnd.answeredSeconds,
                      r.session == String(key.dropFirst(p.id.count + 1)) else { continue }
                let id = "\(p.id)|\(r.session)|\(r.id)"
                let b = board(r.session, pid: r.claudePid)
                let place = WaitingWords.place(entrypoint: b?.entrypoint ?? "cli")
                let row = questionRow(r, id: id, place: place, since: r.time, said: nil,
                                      actions: e.word == .answered ? .answered : .answeredInSession, note: nil, detail: false)
                entries.append((r.time, row, WaitingBinding(profile: p.id, session: r.session, place: place, request: nil, digest: nil,
                                                            pid: r.claudePid, tty: r.tty, since: e.at)))
            }
            for b in p.board {
                guard !covered.contains(b.session + "|" + (b.pid.map(String.init) ?? "")) else { continue }
                // a permission whose request is shown under another process of the same session (a request for it exists)
                if b.reason == .needsPermission, p.requests.contains(where: { $0.session == b.session }) { continue }
                // …and a question's board row, when its request is shown (the request is the same wait)
                if b.reason == .question, p.requests.contains(where: { $0.session == b.session && $0.isQuestion }) { continue }
                // a question cl_quick could no longer answer (its time ran out, its helper went, an answer it didn't take) while the session still
                // waits: the question stays as a read-only row, Open and Copy question, with the plain reason; one answered is shown above
                if b.reason == .needsPermission || b.reason == .question, let e = ended[p.id + "|" + b.session], let r = e.question,
                   b.since <= e.at.addingTimeInterval(1) {
                    guard e.keepsRow else { continue }
                    let id = "\(p.id)|\(b.session)|\(b.reason.rawValue)"
                    let seen = WaitingTranscript.path(named: r.transcript, folder: p.folder).flatMap(look)
                    let place = WaitingWords.place(entrypoint: b.entrypoint)
                    let row = questionRow(r, id: id, place: place, since: b.since, said: seen, actions: WaitingRowValue.ActionState.none, note: e.questionNote)
                    entries.append((b.since, row, WaitingBinding(profile: p.id, session: b.session, place: place, request: nil, digest: nil,
                                                                 pid: b.pid, tty: r.tty, since: b.since)))
                    continue
                }
                // the wait the request stood for ended: gone with it, unless cl_quick merely lost the way to answer it (then it stays, Open only)
                var note: String?
                if b.reason == .needsPermission, let e = ended[p.id + "|" + b.session], b.since <= e.at.addingTimeInterval(1) {
                    guard e.keepsRow else { continue }
                    note = e.note
                }
                let kind = WaitingWords.kind(b.reason)
                let path = WaitingTranscript.derivedPath(folder: p.folder, cwd: b.cwd, session: b.session)
                let seen = path.flatMap(look)
                let id = "\(p.id)|\(b.session)|\(b.reason.rawValue)"
                let (summary, detail) = text(for: kind, seen, folder: b.cwd)
                let row = WaitingRowValue(id: id, folder: b.folder, profile: showProfile ? p.name : nil,
                                          place: WaitingWords.place(entrypoint: b.entrypoint), kind: kind,
                                          waitingFor: WaitingWords.since(b.since, now: now), summary: summary, detail: detail,
                                          actions: .none, needsFullView: false, warning: nil, title: seen?.title, note: note)
                entries.append((b.since, row, WaitingBinding(profile: p.id, session: b.session, place: row.place, request: nil,
                                                             digest: nil, pid: b.pid, tty: nil, since: b.since)))
            }
        }
        // what needs the person's OK or answer first, the newest first (it is the one just asked); then the sessions that ended
        // their turn, the longest waiting first
        func needs(_ k: WaitingRowValue.Kind) -> Bool { k == .permission || k == .question }
        entries.sort { a, b in
            let na = needs(a.row.kind), nb = needs(b.row.kind)
            if na != nb { return na }
            if na { return (b.since, a.row.id) < (a.since, b.row.id) }
            return (a.since, a.row.id) < (b.since, b.row.id)
        }
        // two rows of one name (a folder several sessions share, or one title twice): the age tells them apart
        let names = Dictionary(grouping: entries.indices, by: { entries[$0].row.name })
        for (_, at) in names where at.count > 1 { for i in at { entries[i].row.hint = entries[i].row.waitingFor } }
        return WaitingMerged(rows: entries.map(\.row), bindings: Dictionary(entries.map { ($0.row.id, $0.binding) }, uniquingKeysWith: { a, _ in a }))
    }

    /// The line and the detail of a board row from what the transcript says at its end.
    static func text(for kind: WaitingRowValue.Kind, _ seen: WaitingTranscript.Look?, folder cwd: String) -> (String, WaitingDetailValue?) {
        func first(_ s: String) -> String {
            let line = String(s.prefix { $0 != "\n" })
            return line.count > 160 ? String(line.prefix(160)) + "…" : line
        }
        let path = cwd.isEmpty || cwd.hasPrefix("…") ? nil : tilde(cwd)
        switch kind {
        case .permission:
            return (WaitingWords.plain(kind), nil)
        case .question:
            guard let q = seen?.question else { return (WaitingWords.plain(kind), nil) }
            return (first(q), WaitingDetailValue(claudeSaid: seen?.said, fullText: q, claudeSaysItDoes: nil,
                                                 lineCount: WaitingRequestText.lineCount(q), folderPath: path, mode: nil))
        case .finished, .paused, .failed:
            guard let said = seen?.said else { return (WaitingWords.plain(kind), nil) }
            return (first(said), WaitingDetailValue(claudeSaid: nil, fullText: said, claudeSaysItDoes: nil,
                                                    lineCount: WaitingRequestText.lineCount(said), folderPath: path, mode: nil))
        }
    }
}
