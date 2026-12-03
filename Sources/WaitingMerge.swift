// Waiting on you, the merge: the kit's shared Waiting board (what each profile's Claude Code sessions wait for: a permission, a
// question, a finished turn) and the Ask listener's pending requests (what a permission asks, whole), as the rows the strip and
// the list draw. Pure: the clock, the transcripts and the keys' states come in as parameters, so Checks/panel/waitinglogic.swift
// checks every case without a session.
//
// One row per request, and one per session that has none: a permission with an Ask request is one row with Allow and Deny
// (its board row, which Claude Code tells the hooks about some 6 s after the ask, is the same wait and is not a second row);
// a permission the Ask channel doesn't carry (a session that isn't a terminal one, the helper not asked) is a board row with
// Open only; a question, a finished turn, a paused one and a failed one are board rows. The longest waiting comes first.

import ClaudeAuth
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
    static func merge(_ inputs: [WaitingProfileInput], now: Date, states: [String: WaitingRowValue.ActionState] = [:],
                      look: (String) -> WaitingTranscript.Look? = { _ in nil }, ended: [String: WaitingEnd] = [:]) -> WaitingMerged {
        let showProfile = inputs.count > 1
        var entries: [(since: Date, row: WaitingRowValue, binding: WaitingBinding)] = []
        for p in inputs {
            func board(_ session: String, pid: Int32?) -> Waiting.Row? {
                p.board.first { $0.session == session && (pid == nil || $0.pid == nil || $0.pid == pid) }
            }
            var covered = Set<String>()          // the board rows a request stands for
            for r in p.requests.sorted(by: { ($0.time, $0.id) < ($1.time, $1.id) }) {
                let b = board(r.session, pid: r.claudePid)
                // the session went on past the ask (a finished turn, a question, a failure told after it): old news
                if let b, b.reason != .needsPermission, b.since.timeIntervalSince(r.time) > staleAfter { continue }
                if let b { covered.insert(b.session + "|" + (b.pid.map(String.init) ?? "")) }
                let id = "\(p.id)|\(r.session)|\(r.id)"
                let said = WaitingTranscript.path(named: r.transcript, folder: p.folder).flatMap(look)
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
            for b in p.board {
                guard !covered.contains(b.session + "|" + (b.pid.map(String.init) ?? "")) else { continue }
                // a permission whose request is shown under another process of the same session (a request for it exists)
                if b.reason == .needsPermission, p.requests.contains(where: { $0.session == b.session }) { continue }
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
