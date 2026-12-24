// Waiting on you, the words and the text: what a row says and what a request shows. Pure functions (no state, no views), so
// Checks/panel/waitinglogic.swift checks them.
//
//   WaitingMask   secrets in a shown text become ••••••, as best effort (tokens, keys, password=…); the text is never the whole
//                 truth about what runs, the digest (the kit's) is
//   WaitingWarn   a few plain words for a command that does something that is hard to take back
//   WaitingWords  how long a row has waited ("now", "2 min", "1 h"), and the fixed words of a row
//   WaitingTranscript  Claude's last words before the tool call, read from the session's transcript: the tail of the file,
//                 in memory only, capped, never kept or written anywhere
//   WaitingAskText  the context of a row as a quoted block, masked, with the ready question for "Ask Claude"

import ClaudeHooks
import Foundation
import quick_ui

// MARK: - secrets

enum WaitingMask {
    static let bullets = "••••••"

    /// A key (a word with one of these in it) followed by = or : and a value: the value goes, the key and its glue stay.
    /// `"api_key": "abc"`, `TOKEN=abc`, `--password abc`, `password: abc`, `Authorization: Bearer abc`.
    private static let keyWord = #"(?:token|secret|passw(?:or)?d|pwd|api[_-]?key|apikey|access[_-]?key|private[_-]?key|credential|authorization|auth[_-]?(?:token|key))"#
    private static let patterns: [(NSRegularExpression, String)] = {
        func re(_ p: String, _ o: NSRegularExpression.Options = [.caseInsensitive]) -> NSRegularExpression {
            // (a pattern that can't compile is a bug of this file: the checks run every one)
            try! NSRegularExpression(pattern: p, options: o)
        }
        return [
            // a private key block, whole
            (re(#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|$)"#, []), bullets),
            // a password inside a URL: scheme://user:password@host
            (re(#"(\b[a-z][a-z0-9+.-]*://[^\s/:@"']+:)[^\s/@"']+(@)"#), "$1\(bullets)$2"),
            // Authorization: Bearer abc / Basic abc
            (re(#"(\b(?:bearer|basic)\s+)[A-Za-z0-9._~+/=-]{8,}"#), "$1\(bullets)"),
            // name = value, name: value, "name": "value", --name value (the name may carry other letters: GITHUB_TOKEN)
            (re(#"((?:[\w.-]*"# + keyWord + #"[\w.-]*)["']?\s*[=:]\s*)("[^"]*"|'[^']*'|(?:(?:bearer|basic)\s+)?[^\s"',;&|)}\]]+)"#), "$1\(bullets)"),
            (re(#"(--[\w-]*"# + keyWord + #"[\w-]*[ =])("[^"]*"|'[^']*'|[^\s"',;&|)}\]]+)"#), "$1\(bullets)"),
            // well-known shapes, wherever they stand
            (re(#"\bsk-[A-Za-z0-9_-]{16,}"#, []), bullets),
            (re(#"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}"#, []), bullets),
            (re(#"\bgithub_pat_[A-Za-z0-9_]{20,}"#, []), bullets),
            (re(#"\bxox[abprs]-[A-Za-z0-9-]{10,}"#, []), bullets),
            (re(#"\bAKIA[0-9A-Z]{16}\b"#, []), bullets),
            (re(#"\bAIza[0-9A-Za-z_-]{30,}"#, []), bullets),
            (re(#"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}"#, []), bullets),
        ]
    }()

    /// A value that is code, not a secret: a command substitution, a backtick, a process substitution, a command separator, a
    /// parenthesis (a call: `api_key=eval(atob('…'))`), a redirection or a line break in it. Hiding it would hide what runs
    /// (`GITHUB_TOKEN="$(base64 -d <<<… | sh)" gh release create`), so it is always shown. (Chosen over "no Allow when anything is
    /// masked": a real secret is a plain word, and this keeps the view unchanged; a masked row still needs its whole text on screen.)
    static func runsCode(_ value: String) -> Bool {
        ["$(", "`", "<(", ";", "|", "&", "${", "(", ")", "<", ">", "\n", "\r"].contains { value.contains($0) }
    }

    /// The text with its obvious secrets hidden, and whether anything was. A "name = value" match whose value runs code is left alone
    /// (`runsCode`); the other shapes (a bearer token, a URL's password, a key block, the well-known token shapes) hold no code.
    static func mask(_ s: String) -> (text: String, masked: Bool) {
        var out = s
        var any = false
        for (re, template) in patterns {
            let ns = out as NSString
            let matches = re.matches(in: out, options: [], range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }
            // the name = value patterns (a template that keeps group 1 and hides group 2) carry their value in group 2
            let named = template.hasPrefix("$1") && template.hasSuffix(bullets)
            var result = ns
            for m in matches.reversed() {
                if named, m.numberOfRanges > 2, runsCode(ns.substring(with: m.range(at: 2))) { continue }
                let rep = re.replacementString(for: m, in: out, offset: 0, template: template)
                if rep == ns.substring(with: m.range) { continue }
                result = result.replacingCharacters(in: m.range, with: rep) as NSString
                any = true
            }
            out = result as String
        }
        return (out, any)
    }

    static func text(_ s: String) -> String { mask(s).text }
}

// MARK: - dangerous commands

enum WaitingWarn {
    /// Plain words for what a shell command does that is hard to take back; nil for none. Several are joined with " · ".
    /// Looks only at the command's own text (best effort: a shell can spell anything).
    static func words(tool: String, command: String?) -> String? {
        guard tool == "Bash", let c = command, !c.isEmpty else { return nil }
        let found = rules.filter { $0.regex.firstMatch(in: c, options: [], range: NSRange(c.startIndex..., in: c)) != nil }.map(\.words)
        return found.isEmpty ? nil : found.joined(separator: " · ")
    }

    /// Where a command can start: the text's start, or after ; & | a line break, ( or a backtick (and `$(`).
    private static let start = #"(?:^|[;&|\n(`])\s*"#
    private static let rules: [(words: String, regex: NSRegularExpression)] = {
        func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: []) }
        // sudo, env and other wrappers in front of a command
        let wrap = #"(?:(?:sudo|env|command|nohup|time|xargs|exec)\s+(?:-[A-Za-z-]+\s+)*)*"#
        return [
            ("Deletes files", re(start + wrap + #"rm\s+(?:[^;&|\n]*\s)?(?:-[A-Za-z]*[rR][A-Za-z]*|--recursive)(?:\s|$)"#)),
            ("Force push", re(start + wrap + #"git\s+(?:[^;&|\n]*\s)?push\b[^;&|\n]*\s(?:--force(?![-\w])|-[A-Za-z]*f[A-Za-z]*(?:\s|$))"#)),
            ("Runs as administrator", re(start + #"sudo\b"#)),
            ("Runs a downloaded script", re(#"\b(?:curl|wget)\b[^\n;&]*\|\s*(?:sudo\s+)?(?:ba|z|da|k)?sh\b|\b(?:ba|z)?sh\s+<\(\s*(?:curl|wget)\b"#)),
            ("Changes permissions of many files", re(start + wrap + #"chmod\s+(?:[^;&|\n]*\s)?(?:-[A-Za-z]*R[A-Za-z]*|--recursive)(?:\s|$)"#)),
            ("Writes raw data to a disk or file", re(start + wrap + #"dd\s+(?:[^;&|\n]*\s)?(?:of)=\S"#)),
        ]
    }()
}

// MARK: - words

enum WaitingWords {
    /// How long a row has waited: "now" under a minute, "2 min", "1 h", "2 d".
    static func since(_ d: Date, now: Date) -> String {
        let s = max(0, now.timeIntervalSince(d))
        if s < 60 { return "now" }
        let m = Int(s / 60)
        if m < 60 { return "\(m) min" }
        let h = m / 60
        return h < 24 ? "\(h) h" : "\(h / 24) d"
    }

    /// What a row says when nothing more is known of it (the kit's rows carry no text).
    static func plain(_ k: WaitingRowValue.Kind) -> String {
        switch k {
        case .permission: return "Asks for your permission"
        case .question: return "Asks you a question"
        case .finished: return "Finished its turn"
        case .paused: return "Finished its turn, background tasks still running"
        case .failed: return "Stopped on an error"
        }
    }

    static func kind(_ r: Waiting.Reason) -> WaitingRowValue.Kind {
        switch r {
        case .needsPermission: return .permission
        case .question: return .question
        case .finished: return .finished
        case .paused: return .paused
        case .failed: return .failed
        }
    }

    /// Where a session runs, by Claude Code's own word for its entry point.
    static func place(entrypoint: String?) -> WaitingRowValue.Place {
        switch entrypoint {
        case "cli": return .terminal
        case "claude-desktop": return .claudeApp
        default: return .elsewhere
        }
    }

    /// The mode in words ("acceptEdits" → "Accept edits"), nil for none.
    static func mode(_ m: String?) -> String? {
        guard let m, !m.isEmpty else { return nil }
        switch m {
        case "default": return "Ask before changes"
        case "acceptEdits": return "Accept edits"
        case "plan": return "Plan"
        case "bypassPermissions": return "Skip permission prompts"
        case "dontAsk": return "Don't ask"
        default:
            // a camelCase word split into lower-case words, the first capitalised
            var out = ""
            for ch in m { if ch.isUppercase, !out.isEmpty { out += " " + ch.lowercased() } else { out.append(ch) } }
            return out.prefix(1).uppercased() + out.dropFirst()
        }
    }
}

// MARK: - the request, as a row shows it

enum WaitingRequestText {
    /// The one line a permission row shows: the command as it is, else the tool and what it works on ("Edit /a/b.swift").
    static func summary(_ r: Waiting.Ask.Request) -> String {
        let shown = r.displayText
        if r.toolInputObject?["command"] is String { return WaitingMask.text(shown.summary) }
        let s = shown.summary.isEmpty ? "" : " " + shown.summary
        return WaitingMask.text(r.tool + s)
    }

    /// The whole request, as one text to read: what is shown first, whole, and when the input has more fields than that, all
    /// of them after it.
    static func full(_ r: Waiting.Ask.Request) -> String { WaitingMask.text(fullRaw(r)) }

    /// The whole request before any masking.
    static func fullRaw(_ r: Waiting.Ask.Request) -> String {
        let shown = r.displayText.full
        let all = r.inputText.full
        let more = r.toolInputObject?.keys.contains { !["command", "file_path", "url", "path", "pattern", "description", "timeout"].contains($0) } == true
        return r.shownKeyIsNone ? all : more ? shown + "\n\n" + all : shown
    }

    /// Something in what the row shows of this request was hidden as a likely password or key: Allow needs the whole text on screen and
    /// the box says part of it is hidden.
    static func isMasked(_ r: Waiting.Ask.Request) -> Bool {
        WaitingMask.mask(fullRaw(r)).masked || WaitingMask.mask(r.displayText.summary).masked
    }

    /// The command's own text for the danger words.
    static func command(_ r: Waiting.Ask.Request) -> String? { r.toolInputObject?["command"] as? String }

    static func description(_ r: Waiting.Ask.Request) -> String? {
        (r.toolInputObject?["description"] as? String).map { WaitingMask.text(Waiting.Ask.Display.escape($0).text) }
    }

    static func lineCount(_ s: String) -> Int { s.isEmpty ? 0 : s.components(separatedBy: "\n").count }
}

// MARK: - a session's question

/// A session's question (the AskUserQuestion tool) as a row draws it, and whether cl_quick can answer it. Everything drawn goes through the
/// kit's display texts (`displayText`, `displayHeader`, `displayLabel`, `displayDescription`: control, bidi and invisible characters shown
/// as their codes), never the raw strings; what is sent is still the option's own label, taken by the kit from the request itself.
enum WaitingQuestionText {
    /// A label or a description on one line: a line break shown as " ⏎ ", nothing cut.
    private static func flat(_ d: Waiting.Ask.Display) -> String { d.full.replacingOccurrences(of: "\n", with: " ⏎ ") }

    /// The questions as the kit reads them, else (it refuses: none, more than four, a repeated text, an option with no label) as far as
    /// they can be read at all, so the person can still read the question and copy it. nil: no question in the input.
    static func read(_ r: Waiting.Ask.Request) -> [Waiting.Ask.Request.Question]? {
        if let qs = r.questions { return qs }
        guard r.isQuestion, let raw = r.toolInputObject?["questions"] as? [[String: Any]], !raw.isEmpty else { return nil }
        return raw.prefix(8).compactMap { q -> Waiting.Ask.Request.Question? in
            guard let text = q["question"] as? String, !text.isEmpty else { return nil }
            let options = ((q["options"] as? [[String: Any]]) ?? []).prefix(12).compactMap { o -> Waiting.Ask.Request.Question.Option? in
                (o["label"] as? String).map { .init(label: $0, description: o["description"] as? String ?? "") }
            }
            return .init(text: text, header: q["header"] as? String ?? "", options: options, multiSelect: (q["multiSelect"] as? Bool) ?? false)
        }
    }

    /// What the form draws (made safe, masked where a likely secret shows, whole).
    static func values(_ r: Waiting.Ask.Request) -> [WaitingQuestionValue] {
        (read(r) ?? []).map { q in
            WaitingQuestionValue(
                header: WaitingMask.text(flat(q.displayHeader)), text: WaitingMask.text(q.displayText.full),
                // (a label the mask changes is never offered to be sent: `answerable`, so what is drawn is what goes)
                options: q.options.map { .init(label: WaitingMask.text(flat($0.displayLabel)), detail: WaitingMask.text(flat($0.displayDescription))) },
                multiple: q.multiSelect)
        }
    }

    /// cl_quick can answer it: the kit reads it (`questions`), and every option's label, alone and (for several answers) all together, is an
    /// answer the helper takes, and none of them was changed by hiding a likely secret (what is sent must be what was shown).
    static func answerable(_ r: Waiting.Ask.Request) -> Bool {
        guard let qs = r.questions else { return false }
        for q in qs {
            for o in q.options {
                guard q.answer(choosing: [o.label]) != nil, !WaitingMask.mask(flat(o.displayLabel)).masked else { return false }
            }
            if q.multiSelect, q.options.count > 1, q.answer(choosing: q.options.map(\.label)) == nil { return false }
        }
        return true
    }

    /// The row's one line: the first question, and how many more there are ("+2 more").
    static func summary(_ r: Waiting.Ask.Request) -> String {
        guard let qs = read(r), let first = qs.first else { return WaitingWords.plain(.question) }
        return WaitingMask.text(first.displayText.summary) + (qs.count > 1 ? " +\(qs.count - 1) more" : "")
    }

    /// The question and its choices as plain text (the detail's words, and what Copy question copies).
    static func plain(_ values: [WaitingQuestionValue]) -> String {
        waitingQuestionCopyText(WaitingRowValue(id: "", folder: "", place: .terminal, kind: .question, waitingFor: "", summary: "", questions: values)) ?? ""
    }

    /// Why the row is read-only here, in plain words.
    static func readOnlyNote(place: WaitingRowValue.Place, answerable: Bool) -> String? {
        if place == .claudeApp { return "cl_quick can't send an answer to a session that runs in the Claude app. Open it, or copy the question and its options." }
        if place != .terminal || !answerable { return "cl_quick can't send an answer to this question. Open the session, or copy the question and its options." }
        return nil
    }
}

extension Waiting.Ask.Request {
    /// None of the fields displayText looks for: it shows the whole input.
    var shownKeyIsNone: Bool {
        let o = toolInputObject
        return !["command", "file_path", "url", "path", "pattern"].contains { o?[$0] is String }
    }
}

// MARK: - the transcript

enum WaitingTranscript {
    /// What the session's transcript says at its end, this turn only.
    struct Look: Equatable {
        /// Claude's last text before the tool call (or at the turn's end), masked and capped.
        var said: String?
        /// A question Claude put to the person (AskUserQuestion), as text, masked and capped.
        var question: String?
        /// The session's own title (its `custom-title` or `agent-name` line, the last of them in the tail), masked and capped.
        var title: String?
    }

    static let tailBytes = 256 << 10
    static let titleChars = 60

    /// The session's title from the transcript's tail: the last `custom-title` (a name the person gave), else the last `agent-name`,
    /// else the last `summary` line. Title lines are short and written again and again, so the tail holds one; nothing else of the
    /// lines is read.
    static func title(in lines: [ArraySlice<UInt8>]) -> String? {
        var custom: String?, agent: String?, summary: String?
        for line in lines.reversed() where line.count < 4096 && !line.isEmpty {
            let s = String(decoding: line, as: UTF8.self)
            guard s.contains("-title\"") || s.contains("\"agent-name\"") || s.contains("\"summary\""),
                  let o = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] else { continue }
            func text(_ key: String) -> String? {
                guard let t = (o[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
                return cap(t.replacingOccurrences(of: "\n", with: " "), titleChars)
            }
            switch o["type"] as? String {
            case "custom-title": if custom == nil { custom = text("customTitle") }
            case "agent-name": if agent == nil { agent = text("agentName") }
            case "summary": if summary == nil { summary = text("summary") }
            default: break
            }
            if custom != nil { break }
        }
        return custom ?? agent ?? summary
    }
    static let maxLine = 1 << 20
    static let saidChars = 800
    static let questionChars = 1200

    /// The transcript path a request names, if it is a plain `.jsonl` file under `<folder>/projects/` (the Claude Code folder
    /// the profile uses); nil otherwise (nothing is read through a link or from anywhere else).
    /// Links are resolved on both sides first (the folder may be a link, as `~/.claude` often is), and the real file must be under the
    /// real `<folder>/projects/`.
    static func path(named p: String?, folder: String) -> String? {
        guard let p, p.hasPrefix("/"), p.hasSuffix(".jsonl"), !p.contains("\0") else { return nil }
        let base = resolved(folder) + "/projects/"
        let real = resolved(p)
        return real.hasPrefix(base) && real.hasSuffix(".jsonl") ? real : nil
    }

    /// The path with `.`, `..` and links resolved.
    static func resolved(_ p: String) -> String {
        URL(fileURLWithPath: (p as NSString).standardizingPath).resolvingSymlinksInPath().path
    }

    /// Where Claude Code keeps a session's transcript: `<folder>/projects/<the session's folder, non-alphanumerics as "-">/<id>.jsonl`.
    static func derivedPath(folder: String, cwd: String, session: String) -> String? {
        guard !cwd.isEmpty, !cwd.hasPrefix("…"), !session.isEmpty else { return nil }
        return path(named: (folder as NSString).standardizingPath + "/projects/" + QuickChatCommand.projectKey(cwd) + "/" + session + ".jsonl", folder: folder)
    }

    /// The last `tailBytes` of a plain file of this user's (no link), from a line's start; nil when it can't be read.
    static func tail(_ path: String, bytes: Int = tailBytes) -> [UInt8]? {
        let fd = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_uid == geteuid() else { return nil }
        let size = Int(st.st_size)
        let from = max(0, size - bytes)
        guard (try? h.seek(toOffset: UInt64(from))) != nil, let data = try? h.read(upToCount: bytes) else { return nil }
        var b = Array(data)
        if from > 0 {          // a line cut at the front is dropped
            guard let nl = b.firstIndex(of: 0x0A) else { return [] }
            b = Array(b[(nl + 1)...])
        }
        return b
    }

    /// The look at a transcript's tail (the lines, oldest first). Reads backwards to the turn's start: a user line that is
    /// a person's own words (not a tool's result). Subagents' lines (`isSidechain`) are skipped.
    static func look(lines bytes: [UInt8]) -> Look {
        var lines: [ArraySlice<UInt8>] = []
        var start = 0
        for (i, c) in bytes.enumerated() where c == 0x0A { lines.append(bytes[start..<i]); start = i + 1 }
        if start < bytes.count { lines.append(bytes[start...]) }
        var out = Look()
        out.title = title(in: lines)
        for line in lines.reversed() {
            guard !line.isEmpty, line.count <= maxLine,
                  let o = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] else { continue }
            if o["isSidechain"] as? Bool == true { continue }
            let msg = o["message"] as? [String: Any]
            let content = msg?["content"]
            switch o["type"] as? String {
            case "user":
                // a person's words end the turn; a tool's result belongs to it
                if let s = content as? String, !s.isEmpty { return out }
                if let blocks = content as? [[String: Any]], blocks.contains(where: { $0["type"] as? String != "tool_result" }) { return out }
            case "assistant":
                guard let blocks = content as? [[String: Any]] else { continue }
                for b in blocks.reversed() {
                    switch b["type"] as? String {
                    case "text":
                        if out.said == nil, let t = (b["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                            out.said = cap(t, saidChars)
                        }
                    case "tool_use":
                        if out.question == nil, b["name"] as? String == "AskUserQuestion", let q = question(b["input"] as? [String: Any]) {
                            out.question = cap(q, questionChars)
                        }
                    default: break
                    }
                }
                if out.said != nil, out.question != nil { return out }
            default: break
            }
        }
        return out
    }

    /// The questions of an AskUserQuestion input, each with its choices.
    static func question(_ input: [String: Any]?) -> String? {
        guard let qs = input?["questions"] as? [[String: Any]], !qs.isEmpty else { return nil }
        var parts: [String] = []
        for q in qs {
            guard let t = q["question"] as? String, !t.isEmpty else { continue }
            var s = t
            if let opts = q["options"] as? [[String: Any]] {
                for o in opts { if let l = o["label"] as? String { s += "\n- " + l } }
            }
            parts.append(s)
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }

    /// Made safe to draw (controls, bidi and invisibles as their codes), masked, then cut at `n` characters with "…" (masked first, so a
    /// cut can't leave half a secret that the mask no longer recognises).
    static func cap(_ s: String, _ n: Int) -> String {
        let masked = WaitingMask.text(Waiting.Ask.Display.make(s).full)
        return masked.count > n ? String(masked.prefix(n)) + "…" : masked
    }

    /// The look at a transcript file (its tail), or nothing.
    static func look(path: String) -> Look? { tail(path).map { look(lines: $0) } }
}

// MARK: - Ask Claude

enum WaitingAskText {
    static let permissionQuestion = "What does this do? Is it safe?"
    static let questionQuestion = "Help me answer"
    static let maxContext = 4000

    /// The row as one block of plain text for the chat's quote: where it is and what it asks, masked and cut. nil for a row
    /// with nothing to quote.
    static func context(_ row: WaitingRowValue) -> String? {
        var lines: [String] = []
        switch row.kind {
        case .permission: lines.append("Claude Code asks permission, in the folder “\(row.folder)”:")
        case .question: lines.append("Claude Code asks a question, in the folder “\(row.folder)”:")
        case .finished, .paused, .failed: lines.append("Claude Code finished a turn, in the folder “\(row.folder)”:")
        }
        lines.append("")
        if let d = row.detail {
            if let said = d.claudeSaid, row.kind == .permission { lines.append("Claude said before: " + said); lines.append("") }
            lines.append(d.fullText.isEmpty ? row.summary : d.fullText)
            if let does = d.claudeSaysItDoes { lines.append(""); lines.append("Claude's description: " + does) }
        } else {
            lines.append(row.summary)
        }
        let text = WaitingMask.text(lines.joined(separator: "\n"))
        guard !text.isEmpty else { return nil }
        return text.count > maxContext ? String(text.prefix(maxContext)) + "…" : text
    }

    /// The ready question for a kind of row.
    static func question(for k: WaitingRowValue.Kind) -> String {
        switch k {
        case .permission: return permissionQuestion
        case .question: return questionQuestion
        case .finished, .paused, .failed: return "Summarise what happened."
        }
    }

    /// The message the chat sends: the quoted block, a blank line, the question.
    static func message(_ row: WaitingRowValue) -> String? {
        guard let c = context(row) else { return nil }
        return QCQuickText.quote(c) + "\n\n" + question(for: row.kind)
    }
}
