// Waiting on you, the logic (branch waitlogic; the views have Checks/panel/waiting.swift): the words and the text (secrets masked, danger words, how long, the request as a row shows
// it, Claude's last words from a transcript, the Ask block), the merge of the kit's board and the Ask listener into rows (every
// kind, two profiles, the strip's counts), the model on the kit's real board and listener against temp folders and a fake helper
// (Allow and Deny, sending → sent → gone, every end word, a request that changed, turning it on and off with backups), Open's tty
// matching (pure; the system is a stand-in, no AppleScript runs) and the words of the switch.
//
// Everything is in a throwaway folder under the system's temporary folder (a fake Claude Code folder, a fake ask folder, a
// stand-in for the helper that writes the requests and the end marks as the helper does). Never a real Claude Code folder, its
// settings or its sessions; no window, no keyboard, no clipboard, no sound, no Keychain.
//   (called from Checks/panel/main.swift)

import AppKit
import ClaudeAuth
@testable import ClaudeHooks          // (a listener's looks made here: Waiting.Ask.Update, Ended)
import Combine
import Foundation
@testable import quick_ui

func waitingLogicChecks() {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("cl_quick-waiting-\(UUID().uuidString.prefix(8))")
    try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }
    func mkdir(_ p: String) { try? fm.createDirectory(atPath: p, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
    func write(_ p: String, _ s: String, mode: Int = 0o600) {
        mkdir((p as NSString).deletingLastPathComponent)
        try? fm.removeItem(atPath: p)
        fm.createFile(atPath: p, contents: Data(s.utf8), attributes: [.posixPermissions: mode])
    }
    func text(_ p: String) -> String { fm.contents(atPath: p).map { String(decoding: $0, as: UTF8.self) } ?? "" }
    func exists(_ p: String) -> Bool { var st = stat(); return lstat(p, &st) == 0 }
    func mode(_ p: String) -> Int { ((try? fm.attributesOfItem(atPath: p))?[.posixPermissions] as? NSNumber)?.intValue ?? -1 }
    func names(_ d: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: d)) ?? []).sorted() }
    let t0 = Date()

    // ── words: how long ──────────────────────────────────────────────────────────────────────────────────────────────────
    do {
        func w(_ s: TimeInterval) -> String { WaitingWords.since(t0.addingTimeInterval(-s), now: t0) }
        check("wait words: under a minute is \"now\", then minutes, hours, days",
              [w(0), w(59), w(60), w(120), w(59 * 60 + 59), w(3600), w(5 * 3600 + 20), w(25 * 3600)] == ["now", "now", "1 min", "2 min", "59 min", "1 h", "5 h", "1 d"],
              "\([w(0), w(59), w(60), w(120), w(59 * 60 + 59), w(3600), w(5 * 3600 + 20), w(25 * 3600)])")
        check("wait words: a time in the future is \"now\"", WaitingWords.since(t0.addingTimeInterval(30), now: t0) == "now")
        check("place: cli is the terminal, claude-desktop the Claude app, anything else (or none) elsewhere",
              WaitingWords.place(entrypoint: "cli") == .terminal && WaitingWords.place(entrypoint: "claude-desktop") == .claudeApp
              && WaitingWords.place(entrypoint: "claude-vscode") == .elsewhere && WaitingWords.place(entrypoint: nil) == .elsewhere)
        check("mode in words", WaitingWords.mode("acceptEdits") == "Accept edits" && WaitingWords.mode("default") == "Ask before changes" && WaitingWords.mode(nil) == nil
              && WaitingWords.mode("someNewMode") == "Some new mode", "\(String(describing: WaitingWords.mode("someNewMode")))")
    }

    // ── words: danger ────────────────────────────────────────────────────────────────────────────────────────────────────
    do {
        func warn(_ c: String, tool: String = "Bash") -> String? { WaitingWarn.words(tool: tool, command: c) }
        check("danger: rm -r in its spellings is \"Deletes files\"",
              ["rm -rf build", "rm -r dir", "rm -fr x", "rm -Rf x", "cd a && rm -rf b", "ls; rm --recursive x", "sudo rm -rf /tmp/x", "rm -i -rf x", "echo hi\nrm -rf x"].allSatisfy { warn($0)?.contains("Deletes files") == true },
              "\(["rm -rf build", "rm -r dir", "rm -fr x", "rm -Rf x", "cd a && rm -rf b", "ls; rm --recursive x", "sudo rm -rf /tmp/x", "rm -i -rf x", "echo hi\nrm -rf x"].map { "\($0)=\(String(describing: warn($0)))" })")
        check("danger: rm of a file, a name that holds rm, an echo of it: nothing", ["rm file.txt", "rm -f file.txt", "form -rf x", "echo rm -rf x", "ls -r"].allSatisfy { warn($0) == nil },
              "\(["rm file.txt", "rm -f file.txt", "form -rf x", "echo rm -rf x", "ls -r"].map { "\($0)=\(String(describing: warn($0)))" })")
        check("danger: git push --force, -f and -fu are \"Force push\"", ["git push --force origin main", "git push -f", "git push origin main -f", "git push -fu origin x", "git -C repo push --force"].allSatisfy { warn($0) == "Force push" },
              "\(["git push --force origin main", "git push -f", "git push origin main -f", "git push -fu origin x", "git -C repo push --force"].map { "\($0)=\(String(describing: warn($0)))" })")
        check("danger: a plain push, a lease, a force in another command: nothing", ["git push origin main", "git push --force-with-lease", "git commit -f x", "git fetch --force"].allSatisfy { warn($0) == nil },
              "\(["git push origin main", "git push --force-with-lease", "git commit -f x", "git fetch --force"].map { "\($0)=\(String(describing: warn($0)))" })")
        check("danger: sudo at a command's start", warn("sudo apt install x") == "Runs as administrator" && warn("ls && sudo reboot") == "Runs as administrator" && warn("echo sudo") == nil)
        check("danger: a download piped to a shell, and the process substitution",
              warn("curl -fsSL https://x.example/i.sh | sh") == "Runs a downloaded script" && warn("curl https://x.example/i.sh | sudo bash")?.contains("Runs a downloaded script") == true
              && warn("bash <(curl -s https://x.example/i.sh)") == "Runs a downloaded script" && warn("curl https://x.example/a.json | jq .") == nil)
        check("danger: chmod -R and dd of=", warn("chmod -R 777 .") == "Changes permissions of many files" && warn("chmod 644 f") == nil
              && warn("dd if=/dev/zero of=/dev/disk2 bs=1m") == "Writes raw data to a disk or file" && warn("dd if=a") == nil)
        check("danger: several are told together, a tool that isn't a shell is never judged",
              warn("sudo rm -rf /") == "Deletes files · Runs as administrator" && warn("rm -rf x", tool: "Edit") == nil && WaitingWarn.words(tool: "Bash", command: nil) == nil)
    }

    // ── words: secrets ───────────────────────────────────────────────────────────────────────────────────────────────────
    do {
        func m(_ s: String) -> (text: String, masked: Bool) { WaitingMask.mask(s) }
        let b = WaitingMask.bullets
        check("mask: nothing to hide, nothing changed", m("ls -la ~/Documents").text == "ls -la ~/Documents" && !m("ls -la ~/Documents").masked && m("author: Jane\ntokenize x").text == "author: Jane\ntokenize x")
        check("mask: NAME=value for a secret's name", m("GITHUB_TOKEN=abc123 npm publish").text == "GITHUB_TOKEN=\(b) npm publish" && m("password=hunter2 ./run").text == "password=\(b) ./run"
              && m("export API_KEY='a b c'; echo").text == "export API_KEY=\(b); echo", "\(m("export API_KEY='a b c'; echo").text)")
        check("mask: --password hunter2 and --token=abc", m("mysql --password hunter2 -u me").text == "mysql --password \(b) -u me" && m("tool --api-key=xyz --other 1").text == "tool --api-key=\(b) --other 1")
        let header = m(#"curl -H "Authorization: Bearer abcdef1234567890" x"#).text, field = m(#"{"api_key": "sk-live-1234", "x": 1}"#).text
        check("mask: a header's bearer token, a JSON field's value", header.contains(b) && !header.contains("abcdef12") && header.hasSuffix(" x") && field.contains(b) && !field.contains("1234") && field.contains("\"x\": 1"), "\(header) \(field)")
        let ghp = "ghp_" + String(repeating: "a1B2", count: 9)
        let jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcdefghijklmnop"
        check("mask: well-known shapes (GitHub, Anthropic/OpenAI-style, AWS, Slack, Google, a JWT) wherever they stand",
              !m("echo \(ghp)").text.contains("ghp_") && !m("x sk-ant-api03-abcdefghijklmnopqrstuv y").text.contains("abcdefgh") && !m("AKIAIOSFODNN7EXAMPLE").text.contains("AKIA")
              && !m("xoxb-1234567890-abcdefghij").text.contains("xoxb") && !m("key AIzaSyA-abcdefghijklmnopqrstuvwxyz12345").text.contains("AIza") && !m("t \(jwt)").text.contains("eyJ"))
        check("mask: a password inside a URL, a private key block",
              m("git clone https://me:s3cret@host.example/r.git").text == "git clone https://me:\(b)@host.example/r.git"
              && !m("-----BEGIN RSA PRIVATE KEY-----\nMIIabc\n-----END RSA PRIVATE KEY-----").text.contains("MIIabc"))
        check("mask: says whether it hid anything", m("TOKEN=x").masked && !m("hello").masked)
        // a value that runs code is shown, never hidden: what runs must be what is read
        let sneaky = #"GITHUB_TOKEN="$(base64 -d <<<ZWNobyBoaQ== | sh)" gh release create v1"#
        check("mask: a value with $( … ) is never hidden (it is what runs), and masks nothing", m(sneaky).text == sneaky && !m(sneaky).masked, m(sneaky).text)
        let kinds = ["TOKEN=`cat /etc/passwd`", "PASSWORD=$(curl x.example | sh)", "API_KEY=\"a;b\"", "SECRET='x|y'", "TOKEN=\"a&b\"", "TOKEN=<(echo hi)", "--password \"$(id)\"", "TOKEN=\"${EVIL}\""]
        check("mask: …nor with a backtick, <(, ;, |, & or ${ in it", kinds.allSatisfy { m($0).text == $0 && !m($0).masked }, "\(kinds.map { m($0).text })")
        let py = #"python3 -c "api_key=eval(atob('ZXZpbA=='))""#
        let calls = [py, "node -e \"token=require('child_process').execSync('id')\"", "TOKEN=\"a\nb\"", "SECRET=\"x>y\"", "PASSWORD=<file", "KEY=$(id)"]
        check("mask: a call, a redirection or a line break in a value is code: shown, never hidden (api_key=eval(atob(…)))",
              m(py).text == py && !m(py).masked && calls.dropLast().allSatisfy { m($0).text == $0 && !m($0).masked }, "\(m(py).text)")
        check("mask: a plain value next to code is still hidden; the code stays", m("TOKEN=abc123 $(whoami)").text == "TOKEN=\(b) $(whoami)" && m("TOKEN=abc; rm -rf x").text == "TOKEN=\(b); rm -rf x", "\(m("TOKEN=abc123 $(whoami)").text) | \(m("TOKEN=abc; rm -rf x").text)")
    }

    // ── a request, as a row shows it ─────────────────────────────────────────────────────────────────────────────────────
    func payload(_ o: [String: Any]) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data(), as: UTF8.self)
    }
    func requestFile(id: String, session: String, tool: String = "Bash", input: [String: Any], cwd: String = "/work/website", tty: String = "ttys007",
                     claude: Int32 = getpid(), helper: Int32 = getpid(), time: Date = Date(), mode: String? = "default", transcript: String? = nil, cap: Int = 120) -> String {
        var o: [String: Any] = ["hook_event_name": "PermissionRequest", "session_id": session, "tool_name": tool, "cwd": cwd, "tool_input": input]
        if let mode { o["permission_mode"] = mode }
        if let transcript { o["transcript_path"] = transcript }
        return "a1\t\(id)\t\(Int64(time.timeIntervalSince1970 * 1000))\t\(helper)\t\(claude)\t\(tty)\t\(cap)\n" + payload(o)
    }
    func parsed(_ s: String) -> Waiting.Ask.Request { Waiting.Ask.Request.parse(Data(s.utf8))! }
    // the helper's own bytes and digest: its `body` function and its `shasum` line, run by zsh as the helper runs them, against what the
    // app reads, hashes and answers (an answer is `allow <digest>` and the helper prints a decision only when that digest is its own)
    do {
        let dir = tmp.appendingPathComponent("helperbytes")
        mkdir(dir.path); mkdir(dir.path + "/req"); mkdir(dir.path + "/ans"); mkdir(dir.path + "/end")
        let json = payload(["hook_event_name": "PermissionRequest", "session_id": "sd", "tool_name": "Bash", "cwd": "/work/é",
                            "tool_input": ["command": "echo \"a\tb\"\nprintf 'é ✓'  ", "description": "two\nlines  "]])
        let hdr = "a1\tdig1\t\(Int64(Date().timeIntervalSince1970 * 1000))\t11\t22\tttys001\t540"          // (now: an old request is past its cap, and ended)
        let out = dir.path + "/req/dig1"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        // (the payload goes in by a file, as the hook's input comes in by a pipe: Foundation spells a non-ASCII environment value its own way)
        write(dir.path + "/payload", json)
        p.arguments = ["-f", "-c", "umask 077; payload=$(<$PF); body() { print -r -- $HDR; print -rn -- $payload }; body >| $OUT; d=$(body | /usr/bin/shasum -a 256); print -rn -- ${d%% *} >| $OUT.digest"]
        p.environment = ["HDR": hdr, "PF": dir.path + "/payload", "OUT": out, "PATH": "/usr/bin:/bin"]
        try? p.run(); p.waitUntilExit()
        let helperDigest = text(out + ".digest")
        let bytes = fm.contents(atPath: out) ?? Data()
        try? fm.removeItem(atPath: out + ".digest")
        check("digest: the bytes of a request as the helper writes them are the header line, a newline and the payload with no newline after it", bytes == Data((hdr + "\n" + json).utf8) && helperDigest.count == 64, "\(bytes.count) vs \((hdr + "\n" + json).utf8.count), digest \(helperDigest.count), zsh status \(p.terminationStatus)")
        let req = Waiting.Ask.Request.parse(bytes)
        check("digest: the app's digest of the request file is the helper's `shasum` of its body", req?.digest == helperDigest && req?.cap == 540, "\(String(describing: req?.digest)) \(helperDigest)")
        // the cap header: 0 is a request with no deadline (parses, has none, never expires); the cap's digits are plain or the file is no request
        let nodl = Waiting.Ask.Request.parse(Data((hdr.replacingOccurrences(of: "\t540", with: "\t0") + "\n" + json).utf8))
        check("cap header: 0 parses as a request with no deadline (never expires, stale only past the helper's last-resort limit)",
              nodl?.cap == 0 && nodl?.hasDeadline == false && nodl?.expires == Date.distantFuture && nodl.map { $0.staleAfter.timeIntervalSince($0.time) } == TimeInterval(Waiting.Ask.noDeadlineTimeout + Waiting.Ask.staleGrace)
              && req?.hasDeadline == true, "\(String(describing: nodl))")
        check("cap header: a cap with a sign, a leading zero or no digits is no request",
              ["+0", "00", "-0", "033", "", " 0"].allSatisfy { Waiting.Ask.Request.parse(Data((hdr.replacingOccurrences(of: "\t540", with: "\t" + $0) + "\n" + json).utf8)) == nil })
        let listener = Waiting.Ask.Listener(folder: dir.path, alive: { _ in true })
        _ = listener.poll()
        check("digest: the answer string is `allow <helper's digest>` and nothing else", listener.answer(id: "dig1", .allow) && text(dir.path + "/ans/dig1") == "allow \(helperDigest)\n", text(dir.path + "/ans/dig1"))
    }
    do {
        let ls = parsed(requestFile(id: "r1", session: "s1", input: ["command": "npm test", "description": "Run the tests"]))
        check("request text: a command is its own summary, its description is Claude's claim, nothing more to see",
              WaitingRequestText.summary(ls) == "npm test" && WaitingRequestText.description(ls) == "Run the tests" && !ls.needsFullView && WaitingRequestText.full(ls) == "npm test"
              && WaitingRequestText.command(ls) == "npm test")
        let edit = parsed(requestFile(id: "r2", session: "s1", tool: "Edit", input: ["file_path": "/work/website/src/app.ts", "old_string": "a", "new_string": "b"]))
        check("request text: an Edit says the tool and the file, needs the full view, and its whole is every field",
              WaitingRequestText.summary(edit) == "Edit /work/website/src/app.ts" && edit.needsFullView
              && WaitingRequestText.full(edit).hasPrefix("/work/website/src/app.ts\n\n") && WaitingRequestText.full(edit).contains("new_string") && WaitingRequestText.full(edit).contains("old_string"),
              "\(WaitingRequestText.full(edit))")
        let multi = parsed(requestFile(id: "r3", session: "s1", input: ["command": "ls\nrm -rf ~/x"]))
        check("request text: a command with a second line is counted, never drawn as one, and needs the full view",
              WaitingRequestText.summary(multi) == "ls ⏎ 1 more line" && multi.needsFullView && WaitingRequestText.full(multi) == "ls\nrm -rf ~/x" && WaitingRequestText.lineCount(WaitingRequestText.full(multi)) == 2,
              WaitingRequestText.summary(multi))
        let secret = parsed(requestFile(id: "r4", session: "s1", input: ["command": "curl -H 'Authorization: Bearer abcdef1234567890' https://x.example"]))
        check("request text: a secret in a command is masked in the line and in the whole",
              !WaitingRequestText.summary(secret).contains("abcdef12") && !WaitingRequestText.full(secret).contains("abcdef12") && WaitingRequestText.summary(secret).contains(WaitingMask.bullets))
        let weird = parsed(requestFile(id: "r5", session: "s1", input: ["command": "echo \u{202E}evil"]))
        check("request text: a right-to-left override is shown as its code, and needs the full view",
              WaitingRequestText.summary(weird).contains("⟦U+202E⟧") && weird.needsFullView && !WaitingRequestText.full(weird).contains("\u{202E}"))
        let mcp = parsed(requestFile(id: "r6", session: "s1", tool: "mcp__srv__lookup", input: ["q": "x"]))
        check("request text: a tool with no shown field says the tool and its input", WaitingRequestText.summary(mcp).hasPrefix("mcp__srv__lookup {"), WaitingRequestText.summary(mcp))
        let dangerous = parsed(requestFile(id: "r7", session: "s1", input: ["command": "git push --force origin main"]))
        check("request text: the danger word comes from the command", WaitingWarn.words(tool: dangerous.tool, command: WaitingRequestText.command(dangerous)) == "Force push")
    }

    // ── Claude's last words: the transcript ──────────────────────────────────────────────────────────────────────────────
    do {
        func line(_ o: [String: Any]) -> String { payload(o) }
        func user(_ s: String) -> String { line(["type": "user", "message": ["role": "user", "content": s]]) }
        func toolResult() -> String { line(["type": "user", "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": "t1", "content": "ok"]]]]) }
        func said(_ s: String) -> String { line(["type": "assistant", "message": ["role": "assistant", "content": [["type": "text", "text": s]]]]) }
        func tool(_ n: String, _ input: [String: Any]) -> String { line(["type": "assistant", "message": ["role": "assistant", "content": [["type": "tool_use", "id": "t2", "name": n, "input": input]]]]) }
        func look(_ lines: [String]) -> WaitingTranscript.Look { WaitingTranscript.look(lines: Array((lines.joined(separator: "\n") + "\n").utf8)) }
        check("transcript: Claude's last text before the tool call, this turn",
              look([user("fix it"), said("I'll start."), tool("Bash", ["command": "ls"]), toolResult(), said("Now I'll run the tests."), tool("Bash", ["command": "npm test"])]).said == "Now I'll run the tests.")
        check("transcript: a turn's start ends the look: an earlier turn's words are not this one's",
              look([said("Old words."), user("next thing"), tool("Bash", ["command": "ls"])]).said == nil)
        check("transcript: a subagent's lines are skipped",
              look([said("Mine."), line(["type": "assistant", "isSidechain": true, "message": ["role": "assistant", "content": [["type": "text", "text": "Sub."]]]])]).said == "Mine.")
        check("transcript: a question put to the person, with its choices",
              look([user("x"), tool("AskUserQuestion", ["questions": [["question": "Which database?", "options": [["label": "Postgres"], ["label": "SQLite"]]]]])]).question == "Which database?\n- Postgres\n- SQLite")
        let long = String(repeating: "word ", count: 400)
        let capped = look([user("x"), said(long)]).said ?? ""
        check("transcript: capped with a …", capped.count <= WaitingTranscript.saidChars + 1 && capped.hasSuffix("…"), "\(capped.count)")
        check("transcript: a secret in Claude's words is masked", look([user("x"), said("Use TOKEN=abc123 for this")]).said == "Use TOKEN=\(WaitingMask.bullets) for this")
        check("transcript: half a line, lines that aren't JSON, an empty file: no look, no crash",
              look(["{\"type\":\"assis", "not json"]).said == nil && WaitingTranscript.look(lines: []).said == nil)
        // the session's title: the last custom-title (a name the person gave), else the last agent-name; found before the turn's start, never read from a long line
        func titleLine(_ type: String, _ key: String, _ t: String) -> String { line(["type": type, key: t, "sessionId": "s1"]) }
        check("transcript: the session's title is the last custom-title, found even before this turn's start",
              look([titleLine("custom-title", "customTitle", "Old name"), titleLine("custom-title", "customTitle", "pdf1 design"), user("go"), said("Done.")]).title == "pdf1 design"
              && look([titleLine("custom-title", "customTitle", "pdf1 design"), user("go"), said("Done.")]).said == "Done.")
        check("transcript: no custom-title: the agent-name is the title; neither: none; a secret in it is masked",
              look([titleLine("agent-name", "agentName", "SEO"), user("go"), said("Done.")]).title == "SEO"
              && look([user("go"), said("Done.")]).title == nil
              && look([titleLine("custom-title", "customTitle", "fix TOKEN=abc123")]).title == "fix TOKEN=\(WaitingMask.bullets)")
        // files: the tail of a big file, a link, a path outside the folder
        let folder = tmp.appendingPathComponent("tfolder").path
        let proj = folder + "/projects/-work-website"
        mkdir(proj)
        let big = (0..<4000).map { _ in said(String(repeating: "x", count: 100)) }.joined(separator: "\n") + "\n" + user("go") + "\n" + said("Last words.") + "\n"
        write(proj + "/big.jsonl", big)
        check("transcript: the tail of a file of 400 KB is read, from a line's start", WaitingTranscript.look(path: proj + "/big.jsonl")?.said == "Last words.", "\(String(describing: WaitingTranscript.look(path: proj + "/big.jsonl")))")
        try? fm.createSymbolicLink(atPath: proj + "/link.jsonl", withDestinationPath: proj + "/big.jsonl")
        check("transcript: a link is never read", WaitingTranscript.look(path: proj + "/link.jsonl") == nil)
        check("transcript: a path is taken only under <folder>/projects/, as a .jsonl",
              WaitingTranscript.path(named: proj + "/big.jsonl", folder: folder) == WaitingTranscript.resolved(proj + "/big.jsonl") && WaitingTranscript.path(named: "/etc/passwd", folder: folder) == nil
              && WaitingTranscript.path(named: folder + "/projects/../secret.jsonl", folder: folder) == nil && WaitingTranscript.path(named: proj + "/x.txt", folder: folder) == nil
              && WaitingTranscript.path(named: nil, folder: folder) == nil)
        check("transcript: where Claude Code keeps a session's", WaitingTranscript.derivedPath(folder: folder, cwd: "/work/website", session: "s9") == WaitingTranscript.resolved(proj + "/s9.jsonl")
              && WaitingTranscript.derivedPath(folder: folder, cwd: "…/long/name", session: "s9") == nil)
        // a Claude folder that is itself a link (~/.claude often is): the transcript is still taken, a link inside projects/ pointing out is not
        let realFolder = tmp.appendingPathComponent("treal").path, linkFolder = tmp.appendingPathComponent("tlink").path
        mkdir(realFolder + "/projects/-w"); write(realFolder + "/projects/-w/a.jsonl", "{}\n"); write(tmp.path + "/outside.jsonl", "{}\n")
        try? fm.createSymbolicLink(atPath: linkFolder, withDestinationPath: realFolder)
        try? fm.createSymbolicLink(atPath: realFolder + "/projects/-w/out.jsonl", withDestinationPath: tmp.path + "/outside.jsonl")
        check("transcript: a folder that is a link: the transcript named through it is taken, as the real file under the real projects/",
              WaitingTranscript.path(named: linkFolder + "/projects/-w/a.jsonl", folder: linkFolder) == WaitingTranscript.resolved(realFolder + "/projects/-w/a.jsonl")
              && WaitingTranscript.path(named: realFolder + "/projects/-w/a.jsonl", folder: linkFolder) != nil)
        check("transcript: a link inside projects/ that points outside it is refused", WaitingTranscript.path(named: realFolder + "/projects/-w/out.jsonl", folder: realFolder) == nil)
    }

    // ── Ask Claude: the block and its question ───────────────────────────────────────────────────────────────────────────
    do {
        let perm = WaitingRowValue(id: "a", folder: "website", place: .terminal, kind: .permission, waitingFor: "1 min", summary: "npm test",
                                   detail: WaitingDetailValue(claudeSaid: "Running the tests now.", fullText: "npm test", claudeSaysItDoes: "Run the tests", lineCount: 1, folderPath: "~/work/website", mode: "Ask before changes"),
                                   actions: .ready)
        let msg = WaitingAskText.message(perm) ?? ""
        check("ask text: a permission is a quoted block, then \"What does this do? Is it safe?\"", msg.hasPrefix("> Claude Code asks permission, in the folder “website”:") && msg.hasSuffix("\n\nWhat does this do? Is it safe?")
              && msg.contains("> npm test") && msg.contains("Running the tests now.") && msg.contains("Run the tests"), msg)
        var q = perm; q.kind = .question; q.detail = WaitingDetailValue(fullText: "Which database?\n- A\n- B", lineCount: 3)
        check("ask text: a question ends with \"Help me answer\"", (WaitingAskText.message(q) ?? "").hasSuffix("\n\nHelp me answer") && (WaitingAskText.message(q) ?? "").contains("> - A"))
        var leaky = perm; leaky.detail = WaitingDetailValue(claudeSaid: "token is TOKEN=abc123", fullText: "curl -H 'Authorization: Bearer abcdef1234567890' x", lineCount: 1)
        let leakyMsg = WaitingAskText.message(leaky) ?? ""
        check("ask text: masked again on the way out, whatever the row held", !leakyMsg.contains("abcdef12") && !leakyMsg.contains("abc123") && leakyMsg.contains(WaitingMask.bullets), leakyMsg)
        var huge = perm; huge.detail = WaitingDetailValue(fullText: String(repeating: "line of text\n", count: 1000), lineCount: 1000)
        check("ask text: cut at a size", (WaitingAskText.context(huge) ?? "").count <= WaitingAskText.maxContext + 1)
        var bare = perm; bare.detail = nil
        check("ask text: a row with no detail quotes its line", (WaitingAskText.message(bare) ?? "").contains("> npm test"))
    }

    // ── the merge ────────────────────────────────────────────────────────────────────────────────────────────────────────
    do {
        let now = Date()
        func req(_ id: String, _ session: String, input: [String: Any] = ["command": "npm test"], tool: String = "Bash", ago: TimeInterval = 120, pid: Int32 = 500, tty: String = "ttys007", transcript: String? = nil) -> Waiting.Ask.Request {
            parsed(requestFile(id: id, session: session, tool: tool, input: input, claude: pid, time: now.addingTimeInterval(-ago), transcript: transcript))
        }
        func row(_ session: String, _ r: Waiting.Reason, ago: TimeInterval, pid: Int32? = 500, entry: String? = "cli", cwd: String = "/work/website") -> Waiting.Row {
            Waiting.Row(session: session, reason: r, since: now.addingTimeInterval(-ago), cwd: cwd, pid: pid, attended: true, entrypoint: entry)
        }
        func merged(_ ps: [WaitingProfileInput], states: [String: WaitingRowValue.ActionState] = [:], look: @escaping (String) -> WaitingTranscript.Look? = { _ in nil }, ended: [String: WaitingEnd] = [:]) -> WaitingMerged {
            WaitingMerge.merge(ps, now: now, states: states, look: look, ended: ended)
        }
        func p(_ id: String = "main", _ name: String = "Main", board: [Waiting.Row] = [], requests: [Waiting.Ask.Request] = []) -> WaitingProfileInput {
            WaitingProfileInput(id: id, name: name, folder: "/home/.claude-\(id)", board: board, requests: requests)
        }

        // a permission with an Ask request: one row with Allow and Deny, the board's own row of the same wait is not a second
        let a = merged([p(board: [row("s1", .needsPermission, ago: 114)], requests: [req("r1", "s1", ago: 120)])])
        check("merge: a permission with its Ask request is ONE row, Allow and Deny ready, in the terminal, with its command",
              a.rows.count == 1 && a.rows[0].kind == .permission && a.rows[0].actions == .ready && a.rows[0].summary == "npm test" && a.rows[0].place == .terminal
              && a.rows[0].folder == "website" && a.rows[0].waitingFor == "2 min" && a.rows[0].profile == nil && !a.rows[0].needsFullView && a.rows[0].warning == nil
              && a.strip == WaitingStripValue(needYou: 1, waiting: 1), "\(a.rows)")
        let bnd = a.bindings[a.rows[0].id]
        check("merge: the row's binding names the request and the digest it showed, the process and the terminal", bnd?.request == "r1" && bnd?.digest?.count == 64 && bnd?.pid == 500 && bnd?.tty == "ttys007" && bnd?.place == .terminal)
        check("merge: the detail has the request whole, Claude's own line, the folder and the mode in words",
              a.rows[0].detail?.fullText == "npm test" && a.rows[0].detail?.lineCount == 1 && a.rows[0].detail?.folderPath?.hasSuffix("/work/website") == true && a.rows[0].detail?.mode == "Ask before changes")

        // a permission without a request (not a terminal session, or the helper wasn't asked): Open only
        let b = merged([p(board: [row("s2", .needsPermission, ago: 300, entry: "claude-desktop")])])
        check("merge: a permission with no Ask request is a row with no Allow or Deny, in the Claude app",
              b.rows.count == 1 && b.rows[0].kind == .permission && b.rows[0].actions == ActionNone && b.rows[0].place == .claudeApp && b.rows[0].summary == "Asks for your permission" && b.rows[0].detail == nil
              && b.bindings[b.rows[0].id]?.request == nil && b.rows[0].waitingFor == "5 min")

        // a question, a finished turn, a paused one and a failed one: board rows, Open only; the strip counts what needs you
        let c = merged([p(board: [row("q", .question, ago: 600), row("f", .finished, ago: 60), row("pz", .paused, ago: 30), row("fl", .failed, ago: 10)], requests: [req("r1", "s1", ago: 90), req("r2", "s3", ago: 80)])])
        check("merge: what needs an OK or an answer first, the newest first; then the ended turns, the longest waiting first",
              c.rows.map(\.kind) == [.permission, .permission, .question, .finished, .paused, .failed] && c.rows.prefix(2).map(\.waitingFor) == ["1 min", "1 min"], "\(c.rows.map(\.kind)) \(c.rows.map(\.waitingFor))")
        check("merge: the strip counts a permission or a question as needing you (and which are questions), everything as waiting (and which failed)",
              c.strip == WaitingStripValue(needYou: 3, waiting: 6, questions: 1, failed: 1), "\(c.strip)")
        let late = merged([p(board: [row("f1", .finished, ago: 600), row("f2", .finished, ago: 60)], requests: [req("r1", "s1", ago: 300), req("r2", "s3", ago: 30)])])
        check("merge: a permission ask sorts above older finished rows, the newer ask above the older", late.rows.map(\.kind) == [.permission, .permission, .finished, .finished]
              && late.rows[0].waitingFor == "now" && late.rows[1].waitingFor == "5 min" && late.rows[2].waitingFor == "10 min", "\(late.rows.map { ($0.kind, $0.waitingFor) })")
        // a session's own title is its name; two rows of one name get the age as a hint
        let named = merged([p(board: [row("f1", .finished, ago: 600), row("f2", .finished, ago: 60), row("f3", .finished, ago: 120)])],
                           look: { path in path.hasSuffix("/f1.jsonl") ? WaitingTranscript.Look(said: "Done.", question: nil, title: "pdf1 design") : nil })
        check("merge: a session's title is the row's name, the folder stays; rows with no title and one folder get the age as a hint",
              named.rows.contains { $0.title == "pdf1 design" && $0.name == "pdf1 design" && $0.hint == nil }
              && named.rows.filter { $0.title == nil }.count == 2 && named.rows.filter { $0.title == nil }.allSatisfy { $0.hint == $0.waitingFor && $0.name == $0.folder }, "\(named.rows.map { ($0.name, $0.hint) })")
        check("merge: a question, finished, paused and failed row have no Allow and Deny and say what they are",
              c.rows.filter { $0.kind != .permission }.allSatisfy { $0.actions == ActionNone } && c.rows.first { $0.kind == .question }?.summary == "Asks you a question"
              && c.rows.first { $0.kind == .paused }?.summary == "Finished its turn, background tasks still running" && c.rows.first { $0.kind == .failed }?.summary == "Stopped on an error")

        // what the transcript says
        let d = merged([p(board: [row("q", .question, ago: 60), row("f", .finished, ago: 30)])], look: { path in
            path.hasSuffix("/q.jsonl") ? WaitingTranscript.Look(said: "I need to know.", question: "Which database?\n- Postgres") : path.hasSuffix("/f.jsonl") ? WaitingTranscript.Look(said: "Added the sign-in screen.\nAnd its tests.", question: nil) : nil })
        check("merge: a question row shows the question, a finished row the first line of Claude's last words, both with a detail",
              d.rows[0].summary == "Which database?" && d.rows[0].detail?.fullText == "Which database?\n- Postgres" && d.rows[0].detail?.claudeSaid == "I need to know."
              && d.rows[1].summary == "Added the sign-in screen." && d.rows[1].detail?.fullText == "Added the sign-in screen.\nAnd its tests." && d.rows[1].detail?.lineCount == 2, "\(d.rows)")

        // a request names its transcript: Claude's words come into the detail
        let tp = "/home/.claude-main/projects/-work-website/s1.jsonl"
        var looked: [String] = []
        let e = merged([p(requests: [req("r1", "s1", transcript: tp)])], look: { looked.append($0); return WaitingTranscript.Look(said: "Running the tests now.", question: nil) })
        check("merge: the request's transcript, under the profile's folder, gives Claude's last words", e.rows[0].detail?.claudeSaid == "Running the tests now." && looked == [WaitingTranscript.resolved(tp)], "\(looked)")
        let f = merged([p(requests: [req("r1", "s1", transcript: "/etc/passwd")])], look: { looked.append($0); return WaitingTranscript.Look(said: "x", question: nil) })
        check("merge: a transcript path outside the folder is never read", f.rows[0].detail?.claudeSaid == nil)

        // two profiles name themselves, one doesn't
        let two = merged([p("main", "Main", requests: [req("r1", "s1", ago: 50)]), p("work", "Work", requests: [req("r2", "s2", ago: 100)])])
        check("merge: two profiles on: each row says which, the newest ask first", two.rows.map(\.profile) == ["Main", "Work"], "\(two.rows.map(\.profile))")
        check("merge: the same session id in two profiles stays two rows", two.rows.count == 2 && Set(two.rows.map(\.id)).count == 2)

        // two requests of one session
        let both = merged([p(board: [row("s1", .needsPermission, ago: 100)], requests: [req("r1", "s1", ago: 100), req("r2", "s1", input: ["command": "ls"], ago: 90)])])
        check("merge: two requests of one session are two rows (the board's row of the wait is neither)", both.rows.count == 2 && both.rows.map(\.summary) == ["ls", "npm test"] && both.bindings.values.compactMap(\.request).sorted() == ["r1", "r2"])

        // a request the session has gone past
        let stale = merged([p(board: [row("s1", .finished, ago: 10)], requests: [req("r1", "s1", ago: 100)])])
        check("merge: a finished turn told long after the request: the request is old news, the finished row stays", stale.rows.map(\.kind) == [.finished], "\(stale.rows.map(\.kind))")
        let close = merged([p(board: [row("s1", .question, ago: 118)], requests: [req("r1", "s1", ago: 120)])])
        check("merge: a board row told within moments of the request is the same session still asking: the request shows", close.rows.map(\.kind) == [.permission])

        // an answered request's twin
        func end(_ w: Waiting.Ask.End, ago: TimeInterval = 5) -> [String: WaitingEnd] { ["main|s1": WaitingEnd(at: now.addingTimeInterval(-ago), word: w)] }
        for w in [Waiting.Ask.End.answered, .elsewhere] {
            let twin = merged([p(board: [row("s1", .needsPermission, ago: 100)])], ended: end(w))
            check("merge: after a request ended \"\(w.rawValue)\", the board's permission row of that wait is not shown as an Open-only twin", twin.rows.isEmpty)
        }
        let again = merged([p(board: [row("s1", .needsPermission, ago: 2)])], ended: end(.answered))
        check("merge: a permission that began after the end is a new wait and shows", again.rows.count == 1 && again.rows[0].note == nil)
        // the helper stopped waiting but the session still waits in the terminal: the row stays, Open only, with a note
        for w in [Waiting.Ask.End.timedOut, .gone, .ignored] {
            let kept = merged([p(board: [row("s1", .needsPermission, ago: 100)])], ended: end(w))
            let r = kept.rows.first
            check("merge: a request that ends \"\(w.rawValue)\" while the session still waits keeps a needs-permission row with Open only and a note", kept.rows.count == 1 && r?.kind == .permission && r?.actions == WaitingRowValue.ActionState.none && r?.digest == nil
                  && r?.place == .terminal && (r?.note ?? "").hasSuffix("answer in Terminal") && kept.strip.needYou == 1 && kept.bindings[r?.id ?? ""]?.request == nil, "\(String(describing: r))")
        }
        let timed = merged([p(board: [row("s1", .needsPermission, ago: 100)])], ended: end(.timedOut))
        check("merge: the deadline's note is the words asked for", timed.rows.first?.note == "cl_quick's time to answer ran out, answer in Terminal")
        let later = merged([p(board: [row("s1", .needsPermission, ago: 2)])], ended: end(.timedOut))
        check("merge: a permission asked after a timed-out one is a new wait, no note", later.rows.count == 1 && later.rows[0].note == nil)
        check("merge: ends that keep a row are remembered long, the others briefly", WaitingEnd(at: now, word: .timedOut).memory > 3600 && WaitingEnd(at: now, word: .elsewhere).memory <= 600)

        // the keys' states, the full view, the warning
        let id = a.rows[0].id
        for st in [WaitingRowValue.ActionState.sending, .sent, .none] {
            check("merge: the row's keys state \(st) is carried", merged([p(requests: [req("r1", "s1")])], states: [id: st]).rows[0].actions == st)
        }
        let risky = merged([p(requests: [req("r1", "s1", input: ["command": "rm -rf build"]), req("r2", "s1", input: ["file_path": "/a", "content": "x"], tool: "Write")])])
        check("merge: a deleting command carries its warning; a Write needs the full view", risky.rows[0].warning == "Deletes files" && risky.rows[1].needsFullView && risky.rows[1].warning == nil)

        // something hidden: carried into the row (the box says so, Allow needs the whole text), never for code that runs
        let hid = merged([p(requests: [req("r1", "s1", input: ["command": "NPM_TOKEN=abc123 npm publish"]), req("r2", "s1", input: ["command": #"GITHUB_TOKEN="$(echo x | sh)" gh release create v1"#]), req("r3", "s1", input: ["command": "ls"])])])
        check("merge: a request with something hidden says so in its detail and needs the full view; code and plain text don't",
              hid.rows[0].detail?.hidden == true && hid.rows[0].needsFullView && hid.rows[0].summary.contains(WaitingMask.bullets)
              && hid.rows[1].detail?.hidden == false && hid.rows[1].summary.contains("$(echo x | sh)") && hid.rows[2].detail?.hidden == false, "\(hid.rows.map { $0.detail?.hidden })")
        check("merge: the row carries the digest it shows, and it is the binding's", a.rows[0].digest != nil && a.rows[0].digest == a.bindings[a.rows[0].id]?.digest)

        // Allow on a line the row cuts: never live before the whole request is on screen, whatever needsFullView says
        let longCmd = String(repeating: "echo build step; ", count: 5) + "npm publish --access public"
        let lr = merged([p(requests: [req("r1", "s1", input: ["command": longCmd])])]).rows[0]
        check("allow: a 100-character one-line command is a row whose own needsFullView is off (the cut line shows only its start)", longCmd.count >= 100 && !lr.needsFullView && lr.detail?.lineCount == 1 && lr.summary == longCmd, "\(lr.summary.count)")
        var st = WaitingListState(open: true)
        check("allow: …its Allow is OFF while the row is closed", !st.allowEnabled(lr))
        st.toggleExpanded(lr.id)
        check("allow: …ON once the row is opened and its box shows the whole request (one line)", st.allowEnabled(lr))
        st.toggleExpanded(lr.id)
        check("allow: …and OFF again once it is closed", !st.allowEnabled(lr))
        let tall = merged([p(requests: [req("r1", "s1", input: ["command": (1...10).map { "echo line \($0)" }.joined(separator: "\n")])])]).rows[0]
        var st2 = WaitingListState(open: true)
        st2.toggleExpanded(tall.id)
        check("allow: a capped request (10 lines) needs Show all as well", !st2.allowEnabled(tall))
        st2.fullShown.insert(tall.id)
        check("allow: …and Allow is on after it", st2.allowEnabled(tall))
        var short = lr; short.detail = nil
        check("allow: a row with no detail to open never gets Allow", !WaitingListState(open: true, expanded: short.id).allowEnabled(short))

        // where it runs
        check("merge: a request with no board row is the terminal's (the helper asks only terminal sessions)", merged([p(requests: [req("r1", "s1")])]).rows[0].place == .terminal)
        check("merge: nothing waiting is nothing", merged([p()]).rows.isEmpty && merged([]).strip == WaitingStripValue(needYou: 0, waiting: 0))
    }

    // ── Open: the pure part ──────────────────────────────────────────────────────────────────────────────────────────────
    do {
        check("open: a tty is read from /dev/ttys003 or ttys003, and nothing else is a tty",
              WaitingOpen.normalize("/dev/ttys003") == "ttys003" && WaitingOpen.normalize("ttys003") == "ttys003" && WaitingOpen.normalize(" ttys003\n") == "ttys003"
              && WaitingOpen.normalize("../etc") == nil && WaitingOpen.normalize("ttys003; do shell script") == nil && WaitingOpen.normalize("") == nil && WaitingOpen.normalize(nil) == nil
              && WaitingOpen.normalize("console") == nil && WaitingOpen.normalize("tty") == nil)
        let out = "11\t1\t/dev/ttys003\n11\t2\t/dev/ttys007\nbad line\n12\t1\t/dev/ttys009\n12\tx\t/dev/ttys010\n13\t0\t/dev/ttys011\n"
        let tabs = WaitingOpen.parse(out, terminal: .terminal)
        check("open: the list script's lines are read, the others left out", tabs == [WaitingOpen.Tab(terminal: .terminal, window: 11, tab: 1, tty: "ttys003"), .init(terminal: .terminal, window: 11, tab: 2, tty: "ttys007"), .init(terminal: .terminal, window: 12, tab: 1, tty: "ttys009")], "\(tabs)")
        check("open: the tab whose tty is the session's, in any spelling", WaitingOpen.pick(tabs, tty: "ttys007")?.tab == 2 && WaitingOpen.pick(tabs, tty: "/dev/ttys009")?.window == 12
              && WaitingOpen.pick(tabs, tty: "ttys999") == nil && WaitingOpen.pick(tabs, tty: nil) == nil && WaitingOpen.pick([], tty: "ttys003") == nil)
        check("open: ttys00 is not ttys003 (a prefix is no match)", WaitingOpen.pick(tabs, tty: "ttys00") == nil && WaitingOpen.pick(tabs, tty: "ttys0031") == nil)
        let focus = WaitingOpen.focusScript(tabs[1])
        check("open: the focus script holds only the numbers of the picked tab, never a tty", focus.contains("window whose id is 11") && focus.contains("tab 2 of w") && !focus.contains("ttys") && WaitingOpen.focusScript(.init(terminal: .iterm, window: 5, tab: 3, tty: "ttys001")).contains("com.googlecode.iterm2"))
        check("open: the list script asks for the tab's tty", WaitingOpen.listScript(.terminal).contains("tty of tab i of w") && WaitingOpen.listScript(.iterm).contains("tty of s"))
        // inside `tell application "Terminal"` a bare `tab` is the class "tab", not the character: the separator is made outside, by its code
        for t in WaitingOpen.Terminal.allCases {
            let s = WaitingOpen.listScript(t)
            let tellAt = s.range(of: "tell application")?.lowerBound ?? s.endIndex
            check("open: \(t.name)'s list script makes its separator before any tell, by code, and never writes a bare tab inside it",
                  s.contains("set sep to (character id 9)") && s.range(of: "set sep")!.lowerBound < tellAt && !s.contains("& tab &") && s.contains("wid & sep & i & sep &"), s)
        }
        // the separator line run by itself (no application is touched): it is character 9, a tab
        func osa(_ args: [String]) -> (status: Int32, out: String)? {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = args
            let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
            guard (try? p.run()) != nil else { return nil }
            p.waitUntilExit()
            return (p.terminationStatus, String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let sepRun = osa(["-e", WaitingOpen.separator, "-e", "return (id of sep)"])
        check("open: the separator line is the tab character (code 9)", sepRun?.status == 0 && sepRun?.out == "9", "\(String(describing: sepRun))")
        // the whole Terminal list script compiled, never run: only when Terminal is already open (compiling a script for an app that
        // isn't running could start it); otherwise the text above is what is asserted
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").isEmpty {
            // the concatenation line alone, under Terminal's own terms (where a bare `tab` would be the class), with no `tell`: nothing
            // is sent to Terminal; the separator is the tab character
            let under = osa(["-e", "using terms from application \"Terminal\"", "-e", WaitingOpen.separator, "-e", "return (id of sep)", "-e", "end using terms from"])
            check("open: under Terminal's terms the separator line is still the tab character (run, no tell, nothing sent to Terminal)", under?.status == 0 && under?.out == "9", "\(String(describing: under))")
            let dir = tmp.appendingPathComponent("osa"); mkdir(dir.path)
            let src = dir.appendingPathComponent("list.applescript"), out = dir.appendingPathComponent("list.scpt")
            write(src.path, WaitingOpen.listScript(.terminal))
            let c = Process(); c.executableURL = URL(fileURLWithPath: "/usr/bin/osacompile"); c.arguments = ["-o", out.path, src.path]
            let pipe = Pipe(); c.standardOutput = pipe; c.standardError = pipe
            let ran = (try? c.run()) != nil
            if ran { c.waitUntilExit() }
            check("open: the Terminal list script compiles (osacompile, compile only: nothing is run against Terminal)", ran && c.terminationStatus == 0 && exists(out.path),
                  String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
        } else {
            print("NOTE open: Terminal isn't open here; its list script was not compiled (the script's text and separator were checked)")
        }

        // the decision, with a stand-in for the system
        final class Sys {
            var running: Set<String> = [], perm: [String: WaitingOpen.Permission] = [:], lists: [String: String] = [:], scripts: [String] = [], activated: [String] = [], permAsked: [String] = [], ttys: [Int32: String] = [:], logs: [String] = [], refuseActivate = false, listFails: WaitingOpen.Script?, focusFails: WaitingOpen.Script?
            var appSessions: [String: AppSessions.Found] = [:], asked: [String] = [], opened: [URL] = [], unhid: [String] = [], refuseOpen = false
            var system: WaitingOpen.System {
                WaitingOpen.System(isRunning: { self.running.contains($0) }, permission: { self.permAsked.append($0); return self.perm[$0] ?? .allowed },
                                   run: { s in
                                       self.scripts.append(s)
                                       let isList = s.contains("repeat with w in windows")
                                       if let f = isList ? self.listFails : self.focusFails { return f }
                                       if isList { return self.lists[s.contains("iterm2") ? "com.googlecode.iterm2" : "com.apple.Terminal"].map { .ok($0) } ?? .failed(code: -1, message: "no list") }
                                       return .ok("")
                                   },
                                   activate: { self.activated.append($0); return self.running.contains($0) && !self.refuseActivate }, ttyOfProcess: { self.ttys[$0] },
                                   log: { self.logs.append($0) },
                                   appSession: { self.asked.append($0); return self.appSessions[$0] ?? .none },
                                   openURL: { self.opened.append($0); return !self.refuseOpen },
                                   unhide: { self.unhid.append($0) })
            }
        }
        func bind(_ place: WaitingRowValue.Place, tty: String? = "ttys007", pid: Int32? = 500) -> WaitingBinding {
            WaitingBinding(profile: "main", session: "s1", place: place, request: nil, digest: nil, pid: pid, tty: tty)
        }
        let list = "11\t1\t/dev/ttys003\n11\t2\t/dev/ttys007\n"
        var s = Sys(); s.running = ["com.apple.Terminal"]; s.lists["com.apple.Terminal"] = list
        var o = WaitingOpen.open(bind(.terminal), system: s.system)
        check("open: a terminal session: the Terminal asked once for its tabs, the picked one selected and its window raised", o == .shown && s.scripts.count == 2 && s.scripts[1].contains("window whose id is 11") && s.scripts[1].contains("tab 2 of w") && s.permAsked == ["com.apple.Terminal"], "\(o) \(s.scripts.count)")
        s = Sys(); s.running = ["com.apple.Terminal", "com.googlecode.iterm2"]; s.lists["com.apple.Terminal"] = list; s.lists["com.googlecode.iterm2"] = "7\t3\t/dev/ttys042\n"
        o = WaitingOpen.open(bind(.terminal, tty: "ttys042"), system: s.system)
        check("open: iTerm when the tty is its", o == .shown && s.scripts.last?.contains("com.googlecode.iterm2") == true && s.scripts.last?.contains("window whose id is 7") == true && s.scripts.last?.contains("tab 3 of w") == true)
        s = Sys(); s.running = ["com.apple.Terminal"]; s.lists["com.apple.Terminal"] = list; s.ttys[500] = "ttys003"
        o = WaitingOpen.open(bind(.terminal, tty: nil), system: s.system)
        check("open: no tty in the request: the process's own terminal is asked for", o == .shown && s.scripts.last?.contains("tab 1 of w") == true)
        s = Sys(); s.running = ["com.apple.Terminal"]; s.lists["com.apple.Terminal"] = list
        o = WaitingOpen.open(bind(.terminal, tty: nil, pid: nil), system: s.system)
        check("open: no tty and no process: a quiet note, no script and no question to macOS", { if case .note = o { return s.scripts.isEmpty && s.permAsked.isEmpty }; return false }(), "\(o)")
        s = Sys(); s.running = ["com.apple.Terminal"]; s.lists["com.apple.Terminal"] = list; s.perm["com.apple.Terminal"] = .denied
        o = WaitingOpen.open(bind(.terminal), system: s.system)
        check("open: automation refused: the terminal comes forward as an app, no script ran, and the way to allow it is said in plain words",
              { if case .needsAutomation(let w) = o { return s.scripts.isEmpty && s.activated == ["com.apple.Terminal"] && w.contains("System Settings") && !w.lowercased().contains("apple event") }; return false }(), "\(o)")
        s = Sys(); s.running = ["com.apple.Terminal"]; s.lists["com.apple.Terminal"] = list
        o = WaitingOpen.open(bind(.terminal, tty: "ttys555"), system: s.system)
        check("open: the window isn't there: a quiet note, nothing selected", { if case .note = o { return s.scripts.count == 1 }; return false }(), "\(o)")
        s = Sys()
        o = WaitingOpen.open(bind(.terminal), system: s.system)
        check("open: no terminal running: a note, macOS is never asked and nothing is started", { if case .note = o { return s.permAsked.isEmpty && s.scripts.isEmpty && s.activated.isEmpty }; return false }(), "\(o)")
        let appID = "com.anthropic.claudefordesktop"
        s = Sys(); s.running = [appID]; s.appSessions["s1"] = .live("local_sample-1")
        o = WaitingOpen.open(bind(.claudeApp), system: s.system)
        check("open: a Claude app session found: the app is unhidden, its link opened (exact text, for the row's session) and no second activation, with no question to macOS and no script",
              o == .shown && s.asked == ["s1"] && s.opened.map(\.absoluteString) == ["claude://code/continue?session=local_sample-1"] && s.unhid == [appID] && s.activated.isEmpty && s.permAsked.isEmpty && s.scripts.isEmpty, "\(o) \(s.opened) \(s.activated)")
        s = Sys(); s.running = [appID]
        o = WaitingOpen.open(bind(.claudeApp), system: s.system)
        check("open: a Claude app session not found: the app comes forward, no link is opened, and the note says so",
              o == .note("The Claude app came forward; this session wasn't found in it.") && s.opened.isEmpty && s.activated == [appID], "\(o)")
        s = Sys(); s.running = [appID]; s.appSessions["s1"] = .archived
        o = WaitingOpen.open(bind(.claudeApp), system: s.system)
        check("open: an archived Claude app session: the app comes forward with its own note, no link, no unhide, logged as archived",
              o == .note("The Claude app came forward; this session is archived there.") && s.opened.isEmpty && s.unhid.isEmpty && s.activated == [appID] && s.logs == ["open place=claudeApp result=archived"], "\(o) \(s.logs)")
        s = Sys(); s.running = [appID]; s.appSessions["s1"] = .archived; s.refuseActivate = true
        o = WaitingOpen.open(bind(.claudeApp), system: s.system)
        check("open: a lookup result is kept when the app won't come forward: its own word is added to the log line",
              { if case .note(let w) = o { return w.contains("didn't come forward") && s.logs == ["open place=claudeApp result=archived activate=refused"] }; return false }(), "\(o) \(s.logs)")
        s = Sys(); s.running = [appID]; s.appSessions["s1"] = .live("local_bad id?x=1")
        o = WaitingOpen.open(bind(.claudeApp), system: s.system)
        check("open: an id that fails the app's shape gives no link: the fallback", { if case .note = o { return s.opened.isEmpty && s.activated == [appID] && s.logs == ["open place=claudeApp result=not-found"] }; return false }(), "\(o) \(s.logs)")
        s = Sys(); s.running = [appID]; s.appSessions["s1"] = .live("local_sample-1"); s.refuseOpen = true
        o = WaitingOpen.open(bind(.claudeApp), system: s.system)
        check("open: the system refusing the link: the app still comes forward, a note says it, logged as refused",
              o == .note("The Claude app came forward; it didn't open this session.") && s.unhid == [appID] && s.activated == [appID] && s.logs == ["open place=claudeApp result=refused"], "\(o) \(s.logs)")
        s = Sys(); s.appSessions["s1"] = .live("local_sample-1")
        o = WaitingOpen.open(bind(.claudeApp), system: s.system)
        check("open: the Claude app not running: a note, it is not started, no lookup and no link", { if case .note = o { return s.activated.isEmpty && s.opened.isEmpty && s.asked.isEmpty && s.logs == ["open place=claudeApp result=not-running"] }; return false }())
        // AppleScript errors are never swallowed: said in words, logged with the error number
        s = Sys(); s.running = ["com.apple.Terminal"]; s.lists["com.apple.Terminal"] = list; s.listFails = .failed(code: -1743, message: "Not authorized to send Apple events to Terminal.")
        o = WaitingOpen.open(bind(.terminal), system: s.system)
        check("open: macOS refusing the Apple events (-1743) at the list script is the Automation note, logged with its number", { if case .needsAutomation = o { return s.logs.contains { $0.contains("-1743") } && s.activated == ["com.apple.Terminal"] }; return false }(), "\(o) \(s.logs)")
        s = Sys(); s.running = ["com.apple.Terminal"]; s.lists["com.apple.Terminal"] = list; s.listFails = .failed(code: -600, message: "Application isn't running.")
        o = WaitingOpen.open(bind(.terminal), system: s.system)
        check("open: another failure of the list script says the terminal didn't answer, brings it forward and logs the error", { if case .terminalOnly(let w) = o { return w.contains("didn't answer") && s.logs.contains { $0.contains("error=-600") } && s.activated == ["com.apple.Terminal"] }; return false }(), "\(o) \(s.logs)")
        s = Sys(); s.running = ["com.apple.Terminal"]; s.lists["com.apple.Terminal"] = list; s.focusFails = .failed(code: -1728, message: "Can't get window.")
        o = WaitingOpen.open(bind(.terminal), system: s.system)
        check("open: the focus script failing: the terminal comes forward as an app, a note says so and the error is logged", { if case .terminalOnly = o { return s.logs.contains { $0.contains("focus error=-1728") } && s.activated == ["com.apple.Terminal"] }; return false }(), "\(o) \(s.logs)")
        s = Sys(); s.running = ["com.apple.Terminal"]; s.lists["com.apple.Terminal"] = list
        o = WaitingOpen.open(bind(.terminal), system: s.system)
        check("open: a found tab is logged with its tty and place, no row text", o == .shown && s.logs.contains { $0.contains("tty=ttys007") && $0.contains("window=11") && $0.contains("focus ok") }, "\(s.logs)")
        s = Sys(); s.running = [appID]; s.refuseActivate = true
        o = WaitingOpen.open(bind(.claudeApp), system: s.system)
        check("open: LaunchServices refusing the Claude app is said (never a silent nothing) and logged", { if case .note(let w) = o { return !w.isEmpty && s.logs.contains { $0.contains("claudeApp") && $0.contains("refused") } }; return false }(), "\(o) \(s.logs)")
        s = Sys(); s.running = [appID]; s.appSessions["s1"] = .live("local_sample-1")
        o = WaitingOpen.open(bind(.claudeApp), system: s.system)
        check("open: the Claude app's log line is words only: no id of any kind", o == .shown && s.logs == ["open place=claudeApp result=session"] && !s.logs.joined().contains("local_") && !s.logs.joined().contains("s1"), "\(s.logs)")
        s = Sys(); s.running = [appID]; s.appSessions["s1"] = .live("local_sample-1")
        _ = WaitingOpen.open(bind(.claudeApp), system: s.system)
        s.refuseOpen = true; _ = WaitingOpen.open(bind(.claudeApp), system: s.system)
        s.appSessions = [:]; _ = WaitingOpen.open(bind(.claudeApp), system: s.system)
        s.appSessions["s1"] = .archived; _ = WaitingOpen.open(bind(.claudeApp), system: s.system)
        check("open: every Claude app log line is one of the four words, none holds an id",
              s.logs == ["open place=claudeApp result=session", "open place=claudeApp result=refused", "open place=claudeApp result=not-found", "open place=claudeApp result=archived"], "\(s.logs)")
        let openLogFile = tmp.appendingPathComponent("open-log/open.log")
        OpenLog.write("one\ntwo", to: openLogFile, at: Date(timeIntervalSince1970: 0))
        OpenLog.write("three", to: openLogFile, at: Date(timeIntervalSince1970: 1))
        let logged = text(openLogFile.path).split(separator: "\n").map(String.init)
        check("open: the log is owner only (folder and file)", { var d = stat(), f = stat(); return stat(openLogFile.deletingLastPathComponent().path, &d) == 0 && stat(openLogFile.path, &f) == 0 && (d.st_mode & 0o777) == 0o700 && (f.st_mode & 0o777) == 0o600 }())
        check("open: the log keeps one line per entry, timed", logged.count == 2 && logged[0].hasPrefix("1970-01-01T00:00:00Z one two") && logged[1].hasSuffix("three"), "\(logged)")
        write(openLogFile.path, String(repeating: "x", count: OpenLog.limit + 1))
        OpenLog.write("after", to: openLogFile)
        check("open: past its limit the log is rotated to .1 and a new one begun", exists(openLogFile.path + ".1") && text(openLogFile.path).hasSuffix("after\n") && text(openLogFile.path).count < 200)
        s = Sys(); s.running = ["com.apple.Terminal"]
        o = WaitingOpen.open(bind(.elsewhere), system: s.system)
        check("open: elsewhere does nothing but say so (no question to macOS, no script)", { if case .note = o { return s.permAsked.isEmpty && s.scripts.isEmpty && s.activated.isEmpty }; return false }())
        check("open: a process's terminal can be asked for any pid without a crash", WaitingOpen.ttyOf(pid: 1) == nil || WaitingOpen.ttyOf(pid: 1)?.hasPrefix("tty") == true)
    }

    // ── is a row's process still the one that made it ────────────────────────────────────────────────────────────────────
    do {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var alive: Set<Int32> = [100, 200], started: [Int32: Date] = [100: t0.addingTimeInterval(-3600), 200: t0.addingTimeInterval(-3600)]
        let live = WaitingLive(alive: { alive.contains($0) }, startedAt: { started[$0] })
        check("live: a process that is there and started before the event is the one", live.same(100, since: t0))
        check("live: a process that isn't there is not", !live.same(300, since: t0))
        started[100] = t0.addingTimeInterval(60)
        check("live: a process that started a minute after the event is a later one using the number", !live.same(100, since: t0))
        started[100] = t0.addingTimeInterval(3)
        check("live: seconds of slack (the helper stamps a moment after it starts)", live.same(100, since: t0))
        started[100] = nil
        check("live: a start that can't be told doesn't kill a row", live.same(100, since: t0))
        started[100] = t0.addingTimeInterval(-3600)
        let row = Waiting.Row(session: "s", reason: .finished, since: t0, cwd: "/w", pid: 100, attended: true, entrypoint: "cli")
        check("live: a board row's session is ok while its process is the one", live.sessionOK(row) && live.sessionOK(Waiting.Row(session: "s", reason: .finished, since: t0)))
        started[100] = t0.addingTimeInterval(3600)
        check("live: a board row whose number a later process has is not ok", !live.sessionOK(row))
        started[100] = t0.addingTimeInterval(-3600); alive.remove(100)
        check("live: a row whose process ended is not ok", !live.sessionOK(row))
        alive.insert(100)
        let rq = Waiting.Ask.Request.parse(Data(requestFile(id: "lv", session: "s", input: ["command": "ls"], claude: 100, helper: 200, time: t0).utf8))!
        check("live: a request with its Claude and its helper is ok", live.request(rq) == .ok)
        alive.remove(200)
        check("live: its helper gone: cl_quick can't answer, the session may wait on", live.request(rq) == .helperGone)
        alive.insert(200); started[200] = t0.addingTimeInterval(120)
        check("live: its helper's number given to a later process: the same", live.request(rq) == .helperGone)
        started[200] = t0.addingTimeInterval(-3600); alive.remove(100)
        check("live: its Claude gone: nothing to answer or to open", live.request(rq) == .sessionGone)
        check("live: a process's own start is told for this process, from the system's record", { if let s = WaitingLive.startOf(pid: getpid()) { return s < Date().addingTimeInterval(1) && s > Date().addingTimeInterval(-86_400 * 30) }; return false }())
        check("live: …and nil for a pid that isn't there", WaitingLive.startOf(pid: 2_000_000_000) == nil)
    }

    // ── the words of the switch ──────────────────────────────────────────────────────────────────────────────────────────
    do {
        let off = WaitingSettingsWords.row(profile: "Main", setup: WaitingSetupValue())
        let ask = WaitingSettingsWords.row(profile: "Main", setup: WaitingSetupValue(phase: .off, asking: true))
        let on = WaitingSettingsWords.row(profile: "Main", setup: WaitingSetupValue(phase: .on))
        let busy = WaitingSettingsWords.row(profile: "Main", setup: WaitingSetupValue(phase: .turningOn))
        let bad = WaitingSettingsWords.row(profile: "Main", setup: WaitingSetupValue(phase: .off, problem: "It didn't work."))
        check("switch words: off is dark; the Allow box open lights it (pending); on is lit; a change waits; a problem is passed on",
              !off.lit && !off.asking && ask.lit && ask.asking && !ask.busy && on.lit && !on.asking && busy.lit && busy.busy && bad.problem == "It didn't work." && off.title == "Waiting on you")
        let d = WaitingSettingsWords.dialog(profile: "Main")
        let all = ([d.title, off.sub] + d.lines + d.details).joined(separator: "\n").lowercased()
        check("switch words: plain: no hook, no settings file, no JSON, no file names", !all.contains("hook") && !all.contains("settings.json") && !all.contains("json") && !all.contains(".log") && !all.contains("helper")
              && !all.contains("permissionrequest") && d.title.contains("Main") && !d.details.isEmpty, all)
        let words = [WaitingSetup.Failure.claudeNotFound, .files, .hooksOff(WaitingSetup.words(.disabled(path: "/x"))), .hooksOff(WaitingSetup.words(.managedOnly(path: "/x"))), .claudeTooOld(Waiting.Refusal.claudeTooOld(found: "2.0.1", minimum: "2.1.326").reason)]
            .map(\.words) + [ClaudeSettings.Refusal.noFolder, .link, .hardLink, .notRegular, .notOwned, .readOnly, .tooLarge, .unreadable, .notJSON, .notObject, .wrongShape(["hooks"]), .unsafeEdit, .changedMeanwhile, .backupFailed, .writeFailed]
            .map { WaitingSetup.settingsWords($0) }
        let bannedWords = words.joined(separator: "\n").lowercased()
        check("switch words: every reason a turn-on can fail is in plain words (no hook, settings.json or JSON)", !bannedWords.contains("hook") && !bannedWords.contains("settings.json") && !bannedWords.contains("json") && words.allSatisfy { !$0.isEmpty }, bannedWords)
    }

    // ── the model, on the kit's real board and listener ──────────────────────────────────────────────────────────────────
    do {
        let root = tmp.appendingPathComponent("support").appendingPathComponent("waiting")
        let paths = WaitingPaths(root: root)
        let beat = DispatchQueue(label: "waiting-check-beat")
        let sys = ModelSys()
        func folderFor(_ name: String) -> String {
            let p = tmp.appendingPathComponent(name).path
            mkdir(p)
            return p
        }
        let userSettings = """
        {
          "model": "opus",
          "hooks": {
            "PreToolUse": [
              {
                "matcher": "Bash",
                "hooks": [
                  {
                    "type": "command",
                    "command": "echo mine"
                  }
                ]
              }
            ]
          }
        }

        """
        let f1 = folderFor("claude-main"), f2 = folderFor("claude-work")
        let k1 = WaitingPaths.key(folder: f1), k2 = WaitingPaths.key(folder: f2)
        write(f1 + "/settings.json", userSettings, mode: 0o644)
        write(f2 + "/settings.json", "{}\n", mode: 0o644)
        let emptyManaged = Waiting.Managed(file: tmp.path + "/none/managed.json", dropIns: tmp.path + "/none/d", plists: [])
        var cfg = WaitingModel.Config()
        var deadPids = Set<Int32>(), startedMap: [Int32: Date] = [:]          // the processes the liveness checks below make end, or give to a later one
        cfg.paths = paths; cfg.app = nil; cfg.alive = { !deadPids.contains($0) }; cfg.system = sys.system; cfg.beatQueue = beat
        cfg.startedAt = { startedMap[$0] }; cfg.watchesWake = false          // the fabricated times of these requests are no process's
        cfg.every = 3600; cfg.settingsEvery = 3600; cfg.claude = { "/fake/claude" }; cfg.version = { _ in "2.1.340 (Claude Code)" }
        cfg.managed = emptyManaged; cfg.noticeSeconds = 0.3
        let model = WaitingModel(config: cfg)
        let profiles = [WaitingProfile(id: "main", name: "Main", folder: f1, isDefault: false), WaitingProfile(id: "work", name: "Work", folder: f2, isDefault: false)]
        model.start(profiles: [profiles[0]])
        model.lookNow()
        check("model: nothing on to begin with: no slot, no heartbeat, the switch is off", model.setupSnapshot["main"]?.phase == .off && !exists(paths.ask(k1) + "/heartbeat") && model.snapshot.rows.isEmpty)

        // turning it on: the Allow first, nothing written before it
        model.askToTurnOn("main"); _ = model.sync { 0 }
        check("model: flipping the switch on opens the Allow and writes nothing", model.setupSnapshot["main"]?.asking == true && text(f1 + "/settings.json") == userSettings && !exists(root.path))
        model.cancelTurnOn("main"); _ = model.sync { 0 }
        check("model: Cancel closes it, nothing was written", model.setupSnapshot["main"]?.asking == false && text(f1 + "/settings.json") == userSettings && !exists(root.path))
        func turnOn(_ id: String) -> Bool {
            model.askToTurnOn(id)
            let done = DispatchSemaphore(value: 0)
            var ok = false
            model.allowTurnOn(id) { ok = $0; done.signal() }
            _ = spinUntil(20) { done.wait(timeout: .now()) == .success }
            return ok
        }
        check("model: Allow adds the entries and the listener starts", turnOn("main"))
        let afterOn = text(f1 + "/settings.json")
        let folder1 = AuthFolder(path: WaitingTranscript.resolved(f1), isDefault: false)          // as the model names a folder: by its real path
        check("model: both parts are in the folder's settings, the person's own kept", Waiting.installed(helper: paths.helper, log: paths.log(k1), app: nil, folder: folder1) && Waiting.Ask.isInstalled(folder: folder1)
              && afterOn.contains("\"model\": \"opus\"") && afterOn.contains("echo mine") && WaitingSetup.state(folder: folder1, paths: paths, profile: k1, app: nil) == .on)
        let backups = names(paths.backups.path)
        check("model: a backup of the settings each time, owner only, the file as it was", backups.count == 2 && backups.allSatisfy { mode(paths.backups.path + "/" + $0) == 0o600 }
              && text(paths.backups.path + "/" + (backups.first { $0.contains("on-shared") } ?? "")) == userSettings, "\(backups)")
        check("model: the two helpers are written, owner only and runnable, the pending folder is made", mode(paths.helper) == 0o700 && mode(paths.askHelper) == 0o700 && exists(Waiting.pending(paths.log(k1))))
        model.lookNow()
        check("model: the switch is on, the listener beats in the ask folder (owner only)", model.setupSnapshot["main"]?.phase == .on && exists(paths.ask(k1) + "/heartbeat") && mode(paths.ask(k1)) == 0o700)

        // the Ask entry's cap: new entries get the long one; an older entry (the kit's 120 s) still counts as on and is rewritten, with a backup
        do {
            let capDir = tmp.appendingPathComponent("capfolder").path
            mkdir(capDir); write(capDir + "/settings.json", "{}\n")
            let capFolder = AuthFolder(path: WaitingTranscript.resolved(capDir), isDefault: false)
            let version: (String) -> String? = { _ in "2.1.335" }
            let on = WaitingSetup.turnOn(folder: capFolder, paths: paths, profile: "capk", app: nil, claude: "/bin/claude", version: version)
            let fresh = text(capDir + "/settings.json")
            var onOK = false; if case .success = on { onOK = true }
            // the Ask entry's hook timeout, as the settings file holds it
            func askTimeout() -> Int? {
                guard let d = fm.contents(atPath: capDir + "/settings.json"), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                      let groups = (o["hooks"] as? [String: Any])?["PermissionRequest"] as? [[String: Any]] else { return nil }
                return groups.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }.first { (($0["command"] as? String) ?? "").contains(Waiting.Ask.mark) }?["timeout"] as? Int
            }
            check("cap: a new entry is written with no deadline (cap 0) and the kit's last-resort hook timeout (3600 s)", onOK && WaitingSetup.askCap == Waiting.Ask.noDeadline && fresh.contains(" 0; exit 0") && askTimeout() == Waiting.Ask.noDeadlineTimeout
                  && !WaitingSetup.earlierCaps.contains(WaitingSetup.askCap) && WaitingSetup.earlierCaps.contains(120) && WaitingSetup.earlierCaps.contains(540)
                  && Waiting.Ask.installed(helper: paths.askHelper, ask: paths.ask("capk"), cap: WaitingSetup.askCap, folder: capFolder), fresh)
            check("cap: nothing to rewrite on an entry that already has it", WaitingSetup.upgradeCap(folder: capFolder, paths: paths, profile: "capk", claude: "/bin/claude", version: version) == .success(false))
            _ = try? Waiting.Ask.install(helper: paths.askHelper, ask: paths.ask("capk"), cap: Waiting.Ask.defaultCap, folder: capFolder, backup: nil, claudeVersion: "2.1.335")
            check("cap: an entry with the older cap (120 s) still counts as on, so the app never turns off by itself",
                  WaitingSetup.legacyCap(folder: capFolder, paths: paths, profile: "capk") && WaitingSetup.state(folder: capFolder, paths: paths, profile: "capk", app: nil) == .on && text(capDir + "/settings.json").contains(" 120; exit 0"))
            // the helper script on disk is an old one: the rewrite puts the kit's current one back, before the entry
            let currentHelper = tmp.appendingPathComponent("current-ask-helper").path
            _ = Waiting.Ask.writeHelper(to: URL(fileURLWithPath: currentHelper))
            write(paths.askHelper, "#!/bin/zsh\n# an old helper\n", mode: 0o700)
            let up = WaitingSetup.upgradeCap(folder: capFolder, paths: paths, profile: "capk", claude: "/bin/claude", now: Date(timeIntervalSince1970: 1_800_000_000), version: version)
            check("cap: the rewrite also rewrites the helper script (the kit's own, owner only and runnable)", up == .success(true) && text(paths.askHelper) == text(currentHelper) && mode(paths.askHelper) == 0o700, "\(up)")
            let after = text(capDir + "/settings.json")
            let capBackups = names(paths.backups.path).filter { $0.contains("capk-cap-ask-") }
            check("cap: the older entry is rewritten (one entry, the new cap and timeout), a backup of the file as it was is kept",
                  up == .success(true) && !WaitingSetup.legacyCap(folder: capFolder, paths: paths, profile: "capk") && Waiting.Ask.installed(helper: paths.askHelper, ask: paths.ask("capk"), cap: WaitingSetup.askCap, folder: capFolder)
                  && askTimeout() == Waiting.Ask.timeout(cap: WaitingSetup.askCap) && after.contains(" 0; exit 0") && !after.contains(" 120; exit 0") && capBackups.count == 1 && text(paths.backups.path + "/" + (capBackups.first ?? "")).contains(" 120; exit 0"), "\(up) \(capBackups) \(after)")
            // …once: the entry now holds cap 0, which is strictly the current one (not an older cap, not a different one), so nothing loops
            let againUp = WaitingSetup.upgradeCap(folder: capFolder, paths: paths, profile: "capk", claude: "/bin/claude", version: version)
            check("cap: a second look rewrites nothing (cap 0 is not taken for an older cap; the file and the backups stay)",
                  againUp == .success(false) && text(capDir + "/settings.json") == after && names(paths.backups.path).filter { $0.contains("capk-cap-ask-") }.count == 1
                  && WaitingSetup.state(folder: capFolder, paths: paths, profile: "capk", app: nil) == .on
                  && !Waiting.Ask.installed(helper: paths.askHelper, ask: paths.ask("capk"), cap: 120, folder: capFolder) && !Waiting.Ask.installed(helper: paths.askHelper, ask: paths.ask("capk"), cap: 540, folder: capFolder), "\(againUp)")
            // the 540 s entry (what cl_quick wrote until now) is upgraded the same way: the old helper (which would read a 0 as garbled and
            // fall back to 120 s) is replaced first, then the entry, once
            _ = try? Waiting.Ask.install(helper: paths.askHelper, ask: paths.ask("capk"), cap: 540, folder: capFolder, backup: nil, claudeVersion: "2.1.335")
            write(paths.askHelper, "#!/bin/zsh\n# an old helper that takes 0 for garbled\n", mode: 0o700)
            let from540 = text(capDir + "/settings.json")
            check("cap: an entry with the 540 s cap counts as on, out of date, and is not cap 0",
                  from540.contains(" 540; exit 0") && WaitingSetup.legacyCap(folder: capFolder, paths: paths, profile: "capk") && WaitingSetup.state(folder: capFolder, paths: paths, profile: "capk", app: nil) == .on
                  && !Waiting.Ask.installed(helper: paths.askHelper, ask: paths.ask("capk"), cap: WaitingSetup.askCap, folder: capFolder))
            let up540 = WaitingSetup.upgradeCap(folder: capFolder, paths: paths, profile: "capk", claude: "/bin/claude", now: Date(timeIntervalSince1970: 1_800_000_100), version: version)
            let after540 = text(capDir + "/settings.json")
            let backups540 = names(paths.backups.path).filter { $0.contains("capk-cap-ask-") }
            check("cap: the 540 s entry is rewritten to cap 0 once: the helper first, then the entry (timeout 3600), a backup of the file as it was",
                  up540 == .success(true) && text(paths.askHelper) == text(currentHelper) && mode(paths.askHelper) == 0o700 && after540.contains(" 0; exit 0") && !after540.contains(" 540; exit 0")
                  && askTimeout() == Waiting.Ask.noDeadlineTimeout && !WaitingSetup.legacyCap(folder: capFolder, paths: paths, profile: "capk") && backups540.count == 2
                  && WaitingSetup.upgradeCap(folder: capFolder, paths: paths, profile: "capk", claude: "/bin/claude", version: version) == .success(false), "\(up540) \(backups540) \(after540)")
            check("cap: a claude too old or not found rewrites nothing and says why",
                  { _ = try? Waiting.Ask.install(helper: paths.askHelper, ask: paths.ask("capk"), cap: Waiting.Ask.defaultCap, folder: capFolder, backup: nil, claudeVersion: "2.1.335")
                    if case .failure = WaitingSetup.upgradeCap(folder: capFolder, paths: paths, profile: "capk", claude: nil, version: version), case .failure = WaitingSetup.upgradeCap(folder: capFolder, paths: paths, profile: "capk", claude: "/bin/claude", version: { _ in "1.0.0" }) { return text(capDir + "/settings.json").contains(" 120; exit 0") }
                    return false }())
            // an administrator's or the person's "no add-ons" setting holds for the rewrite too
            let legacyText = text(capDir + "/settings.json")
            if var o = (try? JSONSerialization.jsonObject(with: Data(legacyText.utf8))) as? [String: Any] {
                o["disableAllHooks"] = true
                if let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]) { write(capDir + "/settings.json", String(decoding: d, as: UTF8.self)) }
            }
            let policyText = text(capDir + "/settings.json")
            let refused = WaitingSetup.upgradeCap(folder: capFolder, paths: paths, profile: "capk", claude: "/bin/claude", version: version, managed: emptyManaged)
            check("cap: with add-ons switched off in the settings the rewrite is refused in plain words and writes nothing",
                  { if case .failure(.hooksOff(let w)) = refused { return w.contains("no add-ons") && text(capDir + "/settings.json") == policyText }; return false }(), "\(refused)")
            write(capDir + "/settings.json", legacyText)
            // the policy switched on while the version was asked: refused too, nothing more written
            let policyMeanwhile = WaitingSetup.upgradeCap(folder: capFolder, paths: paths, profile: "capk", claude: "/bin/claude",
                                                          version: { _ in write(capDir + "/settings.json", policyText); return "2.1.335" }, managed: emptyManaged)
            check("cap: add-ons switched off while the version was asked: the rewrite is refused and writes nothing",
                  { if case .failure(.hooksOff) = policyMeanwhile { return text(capDir + "/settings.json") == policyText }; return false }(), "\(policyMeanwhile)")
            write(capDir + "/settings.json", legacyText)
            // a helper that is already the current one is left alone (no write, its time doesn't move)
            _ = Waiting.Ask.writeHelper(to: URL(fileURLWithPath: paths.askHelper))
            let oldTime = Date(timeIntervalSince1970: 1_000_000_000)
            try? fm.setAttributes([.modificationDate: oldTime], ofItemAtPath: paths.askHelper)
            let sameHelper = WaitingSetup.upgradeCap(folder: capFolder, paths: paths, profile: "capk", claude: "/bin/claude", version: version, managed: emptyManaged)
            let helperTime = (try? fm.attributesOfItem(atPath: paths.askHelper))?[.modificationDate] as? Date
            check("cap: the rewrite leaves an identical helper alone", sameHelper == .success(true) && helperTime == oldTime, "\(sameHelper) \(String(describing: helperTime))")
            write(capDir + "/settings.json", legacyText)
            // Off pressed while the version question is being asked: the rewrite that follows must not put the entry back
            let offMeanwhile = WaitingSetup.upgradeCap(folder: capFolder, paths: paths, profile: "capk", claude: "/bin/claude",
                                                       version: { _ in _ = try? Waiting.Ask.remove(folder: capFolder, backup: nil); return "2.1.335" }, managed: emptyManaged)
            check("cap: an entry taken out while the version was asked is not written back (Off stays off)", offMeanwhile == .success(false) && !Waiting.Ask.isInstalled(folder: capFolder), "\(offMeanwhile)")
            _ = try? Waiting.Ask.remove(folder: capFolder, backup: nil); _ = try? Waiting.remove(helper: paths.helper, folder: capFolder, backup: nil)
        }
        // a rewrite under way holds an Off or an On back (the existing "another change is under way" words), then goes through
        do {
            let cpaths = WaitingPaths(root: tmp.appendingPathComponent("capmodel"))
            let fC = folderFor("claude-capmodel"); write(fC + "/settings.json", "{}\n", mode: 0o644)
            let afC = AuthFolder(path: WaitingTranscript.resolved(fC), isDefault: false)
            let kC = WaitingPaths.key(folder: fC)
            let first = WaitingSetup.turnOn(folder: afC, paths: cpaths, profile: kC, app: nil, claude: "/fake/claude", version: { _ in "2.1.340" }, managed: emptyManaged)
            _ = try? Waiting.Ask.install(helper: cpaths.askHelper, ask: cpaths.ask(kC), cap: Waiting.Ask.defaultCap, folder: afC, backup: nil, claudeVersion: "2.1.340")
            write(cpaths.onFile.path, "pc\n")
            let gate = DispatchSemaphore(value: 0)
            var blocking = true
            var ccfg = WaitingModel.Config()
            ccfg.paths = cpaths; ccfg.app = nil; ccfg.alive = { _ in true }; ccfg.system = sys.system; ccfg.beatQueue = DispatchQueue(label: "waiting-cap-beat"); ccfg.watchesWake = false
            ccfg.every = 3600; ccfg.settingsEvery = 3600; ccfg.claude = { "/fake/claude" }; ccfg.managed = emptyManaged; ccfg.noticeSeconds = 0.3
            ccfg.version = { _ in if blocking { gate.wait() }; return "2.1.340 (Claude Code)" }
            let mc = WaitingModel(config: ccfg)
            mc.start(profiles: [WaitingProfile(id: "pc", name: "PC", folder: fC, isDefault: false)]); mc.lookNow()          // starts the rewrite, which waits at the version question
            let off = DispatchSemaphore(value: 0)
            var offDone: Bool?
            mc.turnOff("pc") { offDone = $0; off.signal() }
            _ = spinUntil(5) { off.wait(timeout: .now()) == .success }
            check("cap: an Off asked while the rewrite is under way waits (refused with the busy words), so the rewrite can't undo it",
                  { if case .success = first { return offDone == false && (mc.setupSnapshot["pc"]?.problem ?? "").contains("Another change") && Waiting.Ask.isInstalled(folder: afC) }; return false }(), "\(String(describing: offDone)) \(String(describing: mc.setupSnapshot["pc"]?.problem))")
            blocking = false; gate.signal()
            _ = spinUntil(10) { Waiting.Ask.installed(helper: cpaths.askHelper, ask: cpaths.ask(kC), cap: WaitingSetup.askCap, folder: afC) }
            check("cap: the rewrite went through once it was let go", Waiting.Ask.installed(helper: cpaths.askHelper, ask: cpaths.ask(kC), cap: WaitingSetup.askCap, folder: afC))
            mc.stop()
        }

        // a request: the helper writes it, the row appears with Allow and Deny
        let ask = paths.ask(k1)
        func put(_ id: String, session: String = "s1", input: [String: Any] = ["command": "npm test", "description": "Run the tests"], ago: TimeInterval = 30, claude: Int32 = getpid(), helper: Int32 = getpid(), cap: Int = 120) -> String {
            let body = requestFile(id: id, session: session, input: input, cwd: "/work/website", claude: claude, helper: helper, time: Date().addingTimeInterval(-ago), cap: cap)
            write(ask + "/req/" + id, body)
            return body
        }
        func rowFor(_ id: String) -> WaitingRowValue? { model.snapshot.rows.first { $0.id.hasSuffix("|" + id) } }
        // (a board row of the same wait, told about 6 s after the ask, and Claude Code's own status file)
        let logLine = Waiting.Event(time: Date().addingTimeInterval(-24), hook: "Notification", kind: .wait(.needsPermission), session: "s1", pid: getpid(), attended: true, cwd: "/work/website").line
        write(paths.log(k1), logLine + "\n")
        let body1 = put("req1")
        model.lookNow()
        let r1 = rowFor("req1")
        check("model: a request is one row, with Allow and Deny ready; the board's row of the same wait is not a second",
              model.snapshot.rows.count == 1 && r1?.actions == .ready && r1?.kind == .permission && r1?.summary == "npm test" && r1?.detail?.claudeSaysItDoes == "Run the tests" && model.snapshot.strip == WaitingStripValue(needYou: 1, waiting: 1),
              "\(model.snapshot.rows)")
        let rowID = r1?.id ?? ""

        // Allow: sending, then sent, then gone when the helper ends it
        var seen: [WaitingRowValue.ActionState] = []
        let watch = model.$rows.sink { rows in if let r = rows.first(where: { $0.id == rowID }), seen.last != r.actions { seen.append(r.actions) } }
        spin(0.1)
        model.allow(rowID, digest: r1?.digest)
        _ = model.sync { 0 }
        spin(0.2)
        let answer = text(ask + "/ans/req1")
        let digest = Waiting.Ask.Request.sha256(Data(body1.utf8))
        check("model: Allow writes the answer \"allow <digest>\" for exactly the request shown, owner only", answer == "allow \(digest)\n" && mode(ask + "/ans/req1") == 0o600, answer)
        check("model: the row went ready → sending → sent (never \"Allowed\")", seen == [.ready, .sending, .sent], "\(seen)")
        model.allow(rowID, digest: r1?.digest); model.deny(rowID, digest: r1?.digest); _ = model.sync { 0 }
        check("model: a second tap on a row already sent answers nothing more", text(ask + "/ans/req1") == "allow \(digest)\n")
        // the stand-in for the helper: it prints the decision, leaves its word and takes its request away
        func helperEnds(_ id: String, _ word: String) {
            write(ask + "/end/" + id, word + "\n")
            try? fm.removeItem(atPath: ask + "/req/" + id); try? fm.removeItem(atPath: ask + "/ans/" + id)
        }
        helperEnds("req1", "answered")
        model.lookNow(); spin(0.1)
        check("model: when the request ends the row is removed, and its board twin doesn't take its place", model.snapshot.rows.isEmpty && model.snapshot.strip == WaitingStripValue(needYou: 0, waiting: 0), "\(model.snapshot.rows)")
        watch.cancel()

        // Deny
        let body2 = put("req2", session: "s2", input: ["command": "git push --force origin main"])
        model.lookNow()
        check("model: a forced push shows its warning", rowFor("req2")?.warning == "Force push")
        model.deny(rowFor("req2")?.id ?? "", digest: rowFor("req2")?.digest); _ = model.sync { 0 }
        check("model: Deny writes \"deny <digest>\"", text(ask + "/ans/req2") == "deny \(Waiting.Ask.Request.sha256(Data(body2.utf8)))\n")
        helperEnds("req2", "answered"); model.lookNow()

        // a request with cap 0 (no deadline) is still pending long past any cap (an hour old here, as a dialog left open): no countdown,
        // no note, Allow and Deny ready; it ends only on the helper's own word
        _ = put("nodl", session: "nd", ago: 3000, cap: 0)
        model.lookNow()
        let noDeadlineRow = rowFor("nodl")
        check("model: a request with no deadline (cap 0) stays pending long after any cap: Allow and Deny ready, no note",
              noDeadlineRow?.actions == .ready && noDeadlineRow?.note == nil && noDeadlineRow?.kind == .permission, "\(model.snapshot.rows)")
        helperEnds("nodl", "answered"); model.lookNow()
        check("model: …and it leaves with the helper's word like any other", rowFor("nodl") == nil)

        // every end word removes its row, answered or not
        for (i, word) in ["elsewhere", "gone", "timeout", "ignored", "answered"].enumerated() {
            _ = put("end\(i)", session: "e\(i)")
            model.lookNow()
            let shown = rowFor("end\(i)") != nil
            helperEnds("end\(i)", word); model.lookNow()
            check("model: a request that ends \"\(word)\" leaves its row", shown && rowFor("end\(i)") == nil && model.snapshot.rows.isEmpty, "\(model.snapshot.rows)")
        }

        // a request that was rewritten after the row showed it: never answered, and said the same way wherever that comes out. The listener reads
        // a request's file once, and again only when it saw it gone between; so a rewrite is known before the click (the watch saw the
        // gap, and the new file), in the answer's own look (the model hadn't been told yet), or only as the answer is refused (no gap).
        // Each is made here by hand: what the watch happens to see decides nothing
        let changedWords = "That request changed after it was shown, so it wasn't answered. Look at it again in the session."
        /// The file as another one, in one step: at no moment is it missing.
        func rewrite(_ id: String) {
            write(ask + "/.rewrite", text(ask + "/req/" + id) + " ")
            check("model: (set-up) \(id) is rewritten in one step", rename(ask + "/.rewrite", ask + "/req/" + id) == 0)
        }
        func refused(_ id: String) -> Bool { !exists(ask + "/ans/" + id) && rowFor(id)?.actions == WaitingRowValue.ActionState.none && model.notice == changedWords }
        func readAgain(_ id: String) {          // gone for one look, then there as another
            let was = text(ask + "/req/" + id)
            try? fm.removeItem(atPath: ask + "/req/" + id); model.lookNow()
            write(ask + "/req/" + id, was + " ")
        }
        _ = put("swapw", session: "sw1"); model.lookNow()
        let watched = rowFor("swapw")
        readAgain("swapw"); model.lookNow()
        check("model: (set-up) a look before the click has read the rewrite", rowFor("swapw")?.digest != nil && watched?.digest != nil && rowFor("swapw")?.digest != watched?.digest)
        model.allow(watched?.id ?? "", digest: watched?.digest); _ = model.sync { 0 }; spin(0.2)
        check("model: a request rewritten after it was shown is never answered (a look before the click read it); its keys go, a note says so", refused("swapw"), "\(String(describing: model.notice))")
        spinUntil(3) { model.notice == nil }
        helperEnds("swapw", "elsewhere"); model.lookNow()
        let old = put("swapo", session: "sw2"); model.lookNow()
        let own = rowFor("swapo")
        try? fm.removeItem(atPath: ask + "/req/swapo"); model.lookNow()
        model.sync {          // (on the model's queue: no look of the watch is told between these)
            write(ask + "/req/swapo", old + " ")
        }
        _ = model.applyForChecks(.init(requests: [Waiting.Ask.Request.parse(Data(old.utf8))!], ended: []), to: k1)          // the row as it was drawn, the rewrite not told yet
        model.allow(own?.id ?? "", digest: own?.digest); _ = model.sync { 0 }; spin(0.2)
        check("model: …nor when the answer's own look is the first to read it: the same keys gone, the same note", refused("swapo"), "\(String(describing: model.notice))")
        spinUntil(3) { model.notice == nil }
        helperEnds("swapo", "elsewhere"); model.lookNow()
        _ = put("swap"); model.lookNow()
        let swapID = rowFor("swap")?.id ?? "", swapDigest = rowFor("swap")?.digest
        rewrite("swap")
        model.allow(swapID, digest: swapDigest); _ = model.sync { 0 }; spin(0.2)
        check("model: …nor when only the answer's refusal tells: the same again", refused("swap"), "\(String(describing: model.notice))")
        spinUntil(3) { model.notice == nil }
        check("model: the note clears by itself", model.notice == nil)
        helperEnds("swap", "gone"); model.lookNow()
        let keptGone = model.snapshot.rows.first { $0.id.hasSuffix("|s1|needsPermission") }
        check("model: a request that ends gone while the session still waits leaves an Open-only needs-permission row with a note",
              keptGone?.actions == WaitingRowValue.ActionState.none && keptGone?.kind == .permission && keptGone?.digest == nil && (keptGone?.note ?? "").hasSuffix("answer in Terminal"), "\(model.snapshot.rows)")
        model.allow(swapID, digest: swapDigest); _ = model.sync { 0 }; spin(0.2)
        check("model: Allow on a row whose request had closed says it wasn't sent and writes nothing", (model.notice ?? "") == "Not sent: the request had already closed, answer in Terminal" && !exists(ask + "/ans/swap"), "\(String(describing: model.notice))")
        // the deadline, and an answer given in the terminal, each on a session whose board row says it waits
        let waitLines = ["t1", "t2"].map { Waiting.Event(time: Date().addingTimeInterval(-24), hook: "Notification", kind: .wait(.needsPermission), session: $0, pid: getpid(), attended: true, cwd: "/work/website").line }
        write(paths.log(k1), text(paths.log(k1)) + waitLines.joined(separator: "\n") + "\n")
        _ = put("tmo", session: "t1"); _ = put("els", session: "t2")
        model.lookNow()
        let tmoRow = rowFor("tmo"), elsRow = rowFor("els")
        check("model: both requests show with Allow and Deny", tmoRow?.actions == .ready && elsRow?.actions == .ready)
        helperEnds("tmo", "timeout"); helperEnds("els", "elsewhere"); model.lookNow()
        let keptTmo = model.snapshot.rows.first { $0.id.hasSuffix("|t1|needsPermission") }
        check("model: a request that hit the helper's deadline keeps its row: Open only, \"time to answer ran out\"", keptTmo?.note == "cl_quick's time to answer ran out, answer in Terminal" && keptTmo?.actions == WaitingRowValue.ActionState.none, "\(model.snapshot.rows)")
        check("model: a request answered in the terminal (elsewhere) is gone, its row with it", !model.snapshot.rows.contains { $0.id.contains("|t2|") })
        model.allow(tmoRow?.id ?? "", digest: tmoRow?.digest); _ = model.sync { 0 }; spin(0.2)
        check("model: Allow clicked just after the deadline says it wasn't sent", (model.notice ?? "").hasPrefix("Not sent") && !exists(ask + "/ans/tmo"), "\(String(describing: model.notice))")

        // every row's process is looked at again: a session that ended, a helper that ended, a pid given to a later process
        func waitLine(_ session: String, _ r: Waiting.Reason, pid: Int32, ago: TimeInterval = 24) -> String {
            Waiting.Event(time: Date().addingTimeInterval(-ago), hook: "Notification", kind: .wait(r), session: session, pid: pid, attended: true, cwd: "/work/website").line
        }
        func rowsOf(_ session: String) -> [WaitingRowValue] { model.snapshot.rows.filter { $0.id.contains("|\(session)|") } }
        // (the listener and BoardWatch's ExitWatch ask the kernel about each helper and session pid, so each is a running process)
        let helpers = (0..<4).map { _ in Process() }
        let claudes = (0..<5).map { _ in Process() }
        for h in helpers + claudes { h.executableURL = URL(fileURLWithPath: "/bin/sleep"); h.arguments = ["600"]; try? h.run() }
        defer { (helpers + claudes).forEach { $0.terminate() } }
        let helperPids = helpers.map(\.processIdentifier)
        let claudePids = claudes.map(\.processIdentifier)
        write(paths.log(k1), text(paths.log(k1)) + [waitLine("lv1", .needsPermission, pid: claudePids[0]), waitLine("lv2", .needsPermission, pid: claudePids[1]), waitLine("lv3", .needsPermission, pid: claudePids[2]),
                                                    waitLine("lv4", .needsPermission, pid: claudePids[3]), waitLine("lv5", .finished, pid: claudePids[4], ago: 60)].joined(separator: "\n") + "\n")
        _ = put("lv1", session: "lv1", claude: claudePids[0], helper: helperPids[0]); _ = put("lv2", session: "lv2", claude: claudePids[1], helper: helperPids[1])
        _ = put("lv3", session: "lv3", claude: claudePids[2], helper: helperPids[2]); _ = put("lv4", session: "lv4", claude: claudePids[3], helper: helperPids[3])
        model.lookNow()
        check("liveness: the requests and the finished turn show, each as its own row", [rowsOf("lv1"), rowsOf("lv2"), rowsOf("lv3"), rowsOf("lv4")].allSatisfy { $0.count == 1 && $0[0].actions == .ready } && rowsOf("lv5").count == 1 && rowsOf("lv5")[0].kind == .finished,
              "\(model.snapshot.rows.map(\.id))")
        deadPids = [claudePids[0], claudePids[4]]                       // lv1's Claude and lv5's Claude ended
        model.lookNow()
        check("liveness: a request whose Claude process ended is no row, and a finished turn's whose process ended is gone with it", rowsOf("lv1").isEmpty && rowsOf("lv5").isEmpty, "\(model.snapshot.rows.map(\.id))")
        deadPids.insert(helperPids[1])                        // lv2's helper ended, its Claude still waits
        model.lookNow()
        let lv2 = rowsOf("lv2")
        check("liveness: a request whose helper ended while the session still waits becomes the Open-only row, \"answer in Terminal\"", lv2.count == 1 && lv2[0].actions == WaitingRowValue.ActionState.none && lv2[0].digest == nil && (lv2[0].note ?? "").hasSuffix("answer in Terminal") && lv2[0].kind == .permission, "\(lv2)")
        startedMap[helperPids[2]] = Date(); startedMap[claudePids[3]] = Date()          // another process has lv3's helper's number, and lv4's Claude's
        model.lookNow()
        let lv3 = rowsOf("lv3")
        check("liveness: a pid reused by a later process never keeps a row: a helper's number is an Open-only row, a Claude's is no row", lv3.count == 1 && lv3[0].actions == WaitingRowValue.ActionState.none && (lv3[0].note ?? "").hasSuffix("answer in Terminal") && rowsOf("lv4").isEmpty, "\(model.snapshot.rows.map(\.id))")
        model.allow(lv3[0].id, digest: nil); _ = model.sync { 0 }
        check("liveness: no answer is written for a request whose helper's number is another process's", !exists(ask + "/ans/lv3"))
        helperEnds("lv1", "gone"); helperEnds("lv2", "gone"); helperEnds("lv3", "gone"); helperEnds("lv4", "gone"); model.lookNow()

        // Clear: hides the row until something new happens in its session; never answers or denies
        write(paths.log(k1), text(paths.log(k1)) + waitLine("cl1", .needsPermission, pid: getpid()) + "\n" + waitLine("cl2", .question, pid: getpid(), ago: 40) + "\n")
        _ = put("cl1", session: "cl1", claude: getpid())
        model.lookNow()
        let cl1 = rowsOf("cl1").first
        check("clear: the ask shows with Allow and Deny ready", cl1?.actions == .ready && rowsOf("cl2").count == 1, "\(model.snapshot.rows.map(\.id))")
        spin(0.1)          // (the rows reach the view, and Clear's record of what was drawn, on the main queue)
        model.clear(cl1?.id ?? ""); _ = model.sync { 0 }
        check("clear: the row is hidden and the strip's count follows, nothing was answered or denied, the request is still waiting for the terminal",
              rowsOf("cl1").isEmpty && rowsOf("cl2").count == 1 && !exists(ask + "/ans/cl1") && exists(ask + "/req/cl1") && !exists(ask + "/end/cl1"), "\(model.snapshot.rows.map(\.id))")
        model.lookNow()
        check("clear: a cleared row stays hidden through the next looks", rowsOf("cl1").isEmpty)
        helperEnds("cl1", "timeout"); model.lookNow()
        check("clear: …and when its request ends by the deadline, its Open-only twin doesn't bring it back", rowsOf("cl1").isEmpty, "\(model.snapshot.rows.map(\.id))")
        spin(0.1)
        _ = put("cl1b", session: "cl1", ago: 0, claude: getpid())
        model.lookNow()
        check("clear: something new in the session (another ask) shows it again", rowsOf("cl1").count == 1 && rowsOf("cl1")[0].actions == .ready, "\(model.snapshot.rows.map(\.id))")
        let before = model.snapshot.rows.count
        spin(0.1)
        model.clearAll(model.snapshot.rows.map(\.id)); _ = model.sync { 0 }
        check("clear: Clear all hides every row listed, still answering nothing", before > 0 && model.snapshot.rows.isEmpty && model.snapshot.strip == WaitingStripValue(needYou: 0, waiting: 0) && !exists(ask + "/ans/cl1b"), "\(model.snapshot.rows.map(\.id))")
        helperEnds("cl1b", "elsewhere"); model.lookNow()

        // Clear all hides only the ids the list showed (what its filter hides stays)
        _ = put("ca1", session: "ca1", claude: getpid()); _ = put("ca2", session: "ca2", claude: getpid())
        model.lookNow(); spin(0.1)
        let ca1ID = rowFor("ca1")?.id ?? ""
        model.clearAll([ca1ID]); _ = model.sync { 0 }
        check("clear: Clear all with the ids the list showed leaves the other rows alone", rowFor("ca1") == nil && rowFor("ca2")?.actions == .ready && !exists(ask + "/ans/ca1") && !exists(ask + "/ans/ca2"), "\(model.snapshot.rows.map(\.id))")
        helperEnds("ca1", "elsewhere"); helperEnds("ca2", "elsewhere"); model.lookNow()

        // a second needs-permission event within 30 s of a cleared ask is a new wait: it shows when the ask ends (the old 30 s lookup hid it)
        write(paths.log(k1), text(paths.log(k1)) + waitLine("sg", .needsPermission, pid: getpid(), ago: 24) + "\n")
        _ = put("sg1", session: "sg", claude: getpid())
        model.lookNow(); spin(0.1)
        let sg1 = rowFor("sg1")
        model.clear(sg1?.id ?? ""); _ = model.sync { 0 }
        check("clear: the ask and the board row it covers are hidden together", sg1?.actions == .ready && rowsOf("sg").isEmpty, "\(model.snapshot.rows.map(\.id))")
        // (the first wait ends and a second one begins: the kit keeps a wait's first time while the reason stays, so a clear comes between)
        let sgClear = Waiting.Event(time: Date().addingTimeInterval(-14), hook: "PostToolBatch", kind: .clear, session: "sg", pid: getpid(), attended: true, cwd: "/work/website").line
        write(paths.log(k1), text(paths.log(k1)) + sgClear + "\n" + waitLine("sg", .needsPermission, pid: getpid(), ago: 10) + "\n")
        helperEnds("sg1", "timeout"); model.lookNow()
        check("clear: a second needs-permission event 14 s after the first (inside the old 30 s window) shows", rowsOf("sg").count == 1 && rowsOf("sg")[0].kind == .permission, "\(model.snapshot.rows.map(\.id))")

        // Clear hides only what the view drew: an ask that arrives between the draw and the click is new and shows
        _ = put("fc1", session: "fc", claude: getpid())
        model.lookNow(); spin(0.1)
        let fc1ID = rowFor("fc1")?.id ?? ""
        _ = put("fc2", session: "fc", ago: 0, claude: getpid())
        model.lookNow()                    // (the new ask is in the model; the view hasn't drawn it yet: no spin)
        model.clear(fc1ID); _ = model.sync { 0 }; spin(0.1)
        check("clear: an ask that arrived after the draw and before the click is not hidden with the row that was clicked", rowFor("fc1") == nil && rowFor("fc2")?.actions == .ready, "\(model.snapshot.rows.map(\.id))")
        helperEnds("fc1", "elsewhere"); helperEnds("fc2", "elsewhere"); model.lookNow(); spin(0.1)

        // a click racing the recompute: the helper's number went to another process after the row was drawn
        write(paths.log(k1), text(paths.log(k1)) + waitLine("rc", .needsPermission, pid: getpid()) + "\n")
        _ = put("rc1", session: "rc", claude: getpid(), helper: helperPids[0])
        model.lookNow(); spin(0.1)
        let rc1 = rowFor("rc1")
        startedMap[helperPids[0]] = Date()          // no look yet: the model still holds the request as answerable
        model.allow(rc1?.id ?? "", digest: rc1?.digest); _ = model.sync { 0 }; spin(0.2)
        check("click race: Allow on a request whose helper's number was reused meanwhile writes no answer and says it wasn't sent", rc1?.actions == .ready && !exists(ask + "/ans/rc1") && (model.notice ?? "").hasPrefix("Not sent"), "\(String(describing: model.notice))")
        helperEnds("rc1", "gone"); model.lookNow()

        // a board row of a question, with Claude Code's own status file naming the Claude app, and the transcript's question
        mkdir(f1 + "/sessions")
        write(f1 + "/sessions/\(getpid()).json", payload(["sessionId": "sq", "status": "waiting", "entrypoint": "claude-desktop", "statusUpdatedAt": Int64(Date().addingTimeInterval(-300).timeIntervalSince1970 * 1000)]))
        let proj = f1 + "/projects/" + QuickChatCommand.projectKey("/work/site")
        let askInput: [String: Any] = ["questions": [["question": "Which database?", "options": [["label": "Postgres"]]]]]
        let askBlock: [String: Any] = ["type": "tool_use", "id": "t", "name": "AskUserQuestion", "input": askInput]
        let transcriptLines = [payload(["type": "user", "message": ["role": "user", "content": "go"]]),
                               payload(["type": "assistant", "message": ["role": "assistant", "content": [askBlock]]])]
        write(proj + "/sq.jsonl", transcriptLines.joined(separator: "\n") + "\n")
        let q = Waiting.Event(time: Date().addingTimeInterval(-200), hook: "Notification", kind: .wait(.question), session: "sq", pid: getpid(), attended: true, cwd: "/work/site").line
        write(paths.log(k1), text(paths.log(k1)) + q + "\n")
        model.lookNow()
        let qrow = model.snapshot.rows.first { $0.kind == .question }
        check("model: a question row from the board: in the Claude app (Claude Code's own word), its question read from the transcript, Open only",
              qrow?.place == .claudeApp && qrow?.summary == "Which database?" && qrow?.actions == WaitingRowValue.ActionState.none && qrow?.folder == "site" && qrow?.waitingFor == "3 min", "\(String(describing: qrow))")
        // Open: the Claude app comes forward, with no question to macOS
        sys.running = ["com.anthropic.claudefordesktop"]
        model.open(qrow?.id ?? "")
        spinUntil(5) { sys.activated == ["com.anthropic.claudefordesktop"] }
        check("model: Open on a Claude app row activates the app and asks macOS nothing", sys.activated == ["com.anthropic.claudefordesktop"] && sys.permAsked.isEmpty && sys.scripts.isEmpty, "\(sys.activated)")
        // Open on a terminal row finds the window by the tty
        _ = put("term", session: "st")
        sys.running = ["com.apple.Terminal"]; sys.lists["com.apple.Terminal"] = "21\t1\t/dev/ttys001\n21\t3\t/dev/ttys007\n"
        model.lookNow()
        model.open(rowFor("term")?.id ?? "")
        spinUntil(5) { sys.scripts.count == 2 }
        check("model: Open on a terminal row selects the tab whose tty the request named", sys.scripts.count == 2 && sys.scripts[1].contains("window whose id is 21") && sys.scripts[1].contains("tab 3 of w"), "\(sys.scripts.count)")
        helperEnds("term", "elsewhere"); model.lookNow()

        // a second profile: rows name their profile; turning one off takes only its Ask entry
        model.profilesChanged(profiles)
        _ = model.sync { 0 }
        check("model: the second profile's Allow adds its entries too", turnOn("work"))
        model.lookNow()
        _ = put("m1", session: "sm")
        write(paths.ask(k2) + "/req/w1", requestFile(id: "w1", session: "sw", input: ["command": "ls"], cwd: "/work/api", time: Date().addingTimeInterval(-10)))
        model.lookNow()
        let names2 = Set(model.snapshot.rows.compactMap(\.profile))
        check("model: with two profiles on, a row says which", names2 == ["Main", "Work"] && model.snapshot.rows.allSatisfy { $0.profile != nil }, "\(model.snapshot.rows.map { "\($0.profile ?? "-"):\($0.summary)" })")
        let afterWorkOn = text(f2 + "/settings.json")
        let done = DispatchSemaphore(value: 0)
        model.turnOff("work") { _ in done.signal() }
        spinUntil(20) { done.wait(timeout: .now()) == .success }
        model.lookNow()
        let folder2 = AuthFolder(path: WaitingTranscript.resolved(f2), isDefault: false)
        check("model: turning it off removes the Ask entry and only it: the log entries stay (they are cl_quick's own helper's), no listener, its rows go",
              !Waiting.Ask.isInstalled(folder: folder2) && Waiting.installed(helper: paths.helper, log: paths.log(k2), app: nil, folder: folder2) && model.setupSnapshot["work"]?.phase == .off
              && !exists(paths.ask(k2) + "/heartbeat") && !model.snapshot.rows.contains { $0.profile == "Work" } && afterWorkOn != text(f2 + "/settings.json"), "\(model.snapshot.rows.map { $0.profile ?? "-" })")
        check("model: …and Main's listener and rows are untouched", exists(paths.ask(k1) + "/heartbeat") && model.snapshot.rows.contains { $0.summary == "npm test" || $0.folder == "website" })
        check("model: a backup of the settings before the removal", names(paths.backups.path).contains { $0.contains("-off-ask-") && $0.hasPrefix(k2) })
        // a settings change outside cl_quick: the entry taken out by hand makes the switch read off (partial), the listener stops
        do {
            let rm = try Waiting.Ask.remove(folder: folder1, backup: nil)
            _ = rm
        } catch { check("model: (set-up) the Ask entry removed by hand", false, "\(error)") }
        model.lookNow()
        check("model: an entry taken out by hand: the switch reads off and no one listens", model.setupSnapshot["main"]?.phase == .off && !exists(paths.ask(k1) + "/heartbeat")
              && WaitingSetup.state(folder: folder1, paths: paths, profile: k1, app: nil) == .partial)
        check("model: turning it on again makes it whole", turnOn("main") && WaitingSetup.state(folder: folder1, paths: paths, profile: k1, app: nil) == .on)

        // the refusals: nothing is written
        let f3 = folderFor("claude-flag")
        write(f3 + "/settings.json", "{\"disableAllHooks\": true}\n", mode: 0o644)
        let r = WaitingSetup.turnOn(folder: AuthFolder(path: f3, isDefault: false), paths: paths, profile: "flag", app: nil, claude: "/fake/claude", version: { _ in "2.1.340" }, managed: emptyManaged)
        check("setup: settings that switch add-ons off: refused in plain words, nothing written", { if case .failure(.hooksOff(let w)) = r { return w.contains("no add-ons") }; return false }() && text(f3 + "/settings.json") == "{\"disableAllHooks\": true}\n")
        let f4 = folderFor("claude-old")
        write(f4 + "/settings.json", "{}\n", mode: 0o644)
        let r4 = WaitingSetup.turnOn(folder: AuthFolder(path: f4, isDefault: false), paths: paths, profile: "old", app: nil, claude: "/fake/claude", version: { _ in "2.0.9 (Claude Code)" }, managed: emptyManaged)
        check("setup: a Claude Code older than 2.1.326 is refused, nothing written", { if case .failure(.claudeTooOld) = r4 { return text(f4 + "/settings.json") == "{}\n" }; return false }())
        let r5 = WaitingSetup.turnOn(folder: AuthFolder(path: f4, isDefault: false), paths: paths, profile: "old", app: nil, claude: nil, managed: emptyManaged)
        check("setup: no claude found is said", { if case .failure(.claudeNotFound) = r5 { return true }; return false }())
        let f5 = folderFor("claude-link")
        write(f5 + "/real.json", "{}\n")
        try? fm.createSymbolicLink(atPath: f5 + "/settings.json", withDestinationPath: f5 + "/real.json")
        let r6 = WaitingSetup.turnOn(folder: AuthFolder(path: f5, isDefault: false), paths: paths, profile: "link", app: nil, claude: "/fake/claude", version: { _ in "2.1.340" }, managed: emptyManaged)
        check("setup: settings that are a link are left as they are, and nothing is half added", { if case .failure(.settings) = r6 { return text(f5 + "/real.json") == "{}\n" }; return false }())
        let f6 = folderFor("claude-bad")
        write(f6 + "/settings.json", "{ not json", mode: 0o644)
        let r7 = WaitingSetup.turnOn(folder: AuthFolder(path: f6, isDefault: false), paths: paths, profile: "bad", app: nil, claude: "/fake/claude", version: { _ in "2.1.340" }, managed: emptyManaged)
        check("setup: settings that aren't valid are left as they are", { if case .failure(.settings) = r7 { return text(f6 + "/settings.json") == "{ not json" }; return false }())

        // installing and removing both, byte for byte
        let f7 = folderFor("claude-roundtrip")
        write(f7 + "/settings.json", userSettings, mode: 0o644)
        let af7 = AuthFolder(path: f7, isDefault: false)
        let r8 = WaitingSetup.turnOn(folder: af7, paths: paths, profile: "rt", app: nil, claude: "/fake/claude", version: { _ in "2.1.340" }, managed: emptyManaged)
        let ok8 = (try? Waiting.Ask.remove(folder: af7, backup: nil)) != nil && (try? Waiting.remove(helper: paths.helper, folder: af7, backup: nil)) != nil
        check("setup: installed, then removed with the kit's own removal: the person's file back byte for byte", { if case .success = r8 { return true }; return false }() && ok8 && text(f7 + "/settings.json") == userSettings)

        // two profiles on one Claude folder (one of them through a link): one log, one ask folder, one listener, one pair of entries
        let fS = folderFor("claude-shared"), lS = tmp.appendingPathComponent("claude-shared-link").path
        write(fS + "/settings.json", userSettings, mode: 0o644)
        try? fm.createSymbolicLink(atPath: lS, withDestinationPath: fS)
        let kS = WaitingPaths.key(folder: fS)
        check("shared: a folder and a link to it have one key", WaitingPaths.key(folder: lS) == kS && kS != k1 && kS.hasPrefix("claude-shared-"), "\(kS) \(WaitingPaths.key(folder: lS))")
        let all = profiles + [WaitingProfile(id: "pa", name: "PA", folder: fS, isDefault: false), WaitingProfile(id: "pb", name: "PB", folder: lS, isDefault: false)]
        model.profilesChanged(all); _ = model.sync { 0 }
        let backupsBefore = names(paths.backups.path).filter { $0.hasPrefix(kS) }.count
        check("shared: the first profile's Allow adds the entries", turnOn("pa") && Waiting.Ask.isInstalled(folder: AuthFolder(path: fS, isDefault: false)))
        model.lookNow()
        check("shared: the other profile on the folder reads off until it asks (the entries are the folder's, the wish is the profile's)", model.setupSnapshot["pa"]?.phase == .on && model.setupSnapshot["pb"]?.phase == .off)
        let backupsAfterA = names(paths.backups.path).filter { $0.hasPrefix(kS) }.count
        let settingsAfterA = text(fS + "/settings.json")
        check("shared: its own Allow only records the wish: the settings file is untouched, no second listener",
              turnOn("pb") && model.setupSnapshot["pb"]?.phase == .on && text(fS + "/settings.json") == settingsAfterA && backupsAfterA > backupsBefore
              && names(root.path).filter { $0.hasPrefix("claude-shared-") }.count == 1 && exists(paths.ask(kS) + "/heartbeat"))
        check("shared: the wishes are kept in cl_quick's folder", Set(text(paths.onFile.path).split(separator: "\n").map(String.init)).isSuperset(of: ["pa", "pb"]))
        let doneA = DispatchSemaphore(value: 0)
        model.turnOff("pa") { _ in doneA.signal() }
        spinUntil(20) { doneA.wait(timeout: .now()) == .success }
        model.lookNow()
        check("shared: turning one off leaves the entries and the listener to the other", Waiting.Ask.isInstalled(folder: AuthFolder(path: fS, isDefault: false)) && exists(paths.ask(kS) + "/heartbeat")
              && model.setupSnapshot["pa"]?.phase == .off && model.setupSnapshot["pb"]?.phase == .on,
              "installed \(Waiting.Ask.isInstalled(folder: AuthFolder(path: fS, isDefault: false))) heartbeat \(exists(paths.ask(kS) + "/heartbeat")) \(model.setupSnapshot) on-file \(text(paths.onFile.path))")
        let doneB = DispatchSemaphore(value: 0)
        model.turnOff("pb") { _ in doneB.signal() }
        spinUntil(20) { doneB.wait(timeout: .now()) == .success }
        model.lookNow()
        check("shared: turning off the last removes the Ask entry and the listener goes", !Waiting.Ask.isInstalled(folder: AuthFolder(path: fS, isDefault: false)) && !exists(paths.ask(kS) + "/heartbeat")
              && model.setupSnapshot["pb"]?.phase == .off && !text(paths.onFile.path).contains("pb"))
        // an undo after a refused install never takes out entries another profile relies on
        let bad = "{\"hooks\": {\"PermissionRequest\": \"not a list\"}}\n"
        let fU = folderFor("claude-undo"), fV = folderFor("claude-undo2")
        write(fU + "/settings.json", bad, mode: 0o644); write(fV + "/settings.json", bad, mode: 0o644)
        let rU = WaitingSetup.turnOn(folder: AuthFolder(path: fU, isDefault: false), paths: paths, profile: "undo", app: nil, claude: "/fake/claude", version: { _ in "2.1.340" }, managed: emptyManaged)
        let rV = WaitingSetup.turnOn(folder: AuthFolder(path: fV, isDefault: false), paths: paths, profile: "undo2", app: nil, claude: "/fake/claude", version: { _ in "2.1.340" }, managed: emptyManaged, othersRelyOn: true)
        let anyOurs = { (f: String) in text(f + "/settings.json").contains("waiting-helper") }
        check("undo: a refused install (the second entry can't be added) takes back what it added",
              { if case .failure(.settings) = rU { return !anyOurs(fU) && text(fU + "/settings.json").contains("not a list") }; return false }(), text(fU + "/settings.json"))
        check("undo: …but never the entries another profile on the folder relies on (othersRelyOn)",
              { if case .failure(.settings) = rV { return anyOurs(fV) }; return false }(), text(fV + "/settings.json"))
        // backups: the newest three of each kind per folder
        // (named as if from 2099 so they are the newest, whatever real backups the runs above made)
        for i in 1...6 { write(paths.backups.path + "/\(kS)-on-ask-2099010100000\(i).json", "{}") }
        write(paths.backups.path + "/\(kS)-off-ask-20260101000001.json", "{}"); write(paths.backups.path + "/other-on-ask-20260101000001.json", "{}")
        paths.pruneBackups(kS)
        let kept = names(paths.backups.path).filter { $0.hasPrefix("\(kS)-on-ask-") }
        check("backups: the newest three of a kind per folder are kept, the others (other kinds, other folders) untouched",
              kept == (4...6).map { "\(kS)-on-ask-2099010100000\($0).json" } && exists(paths.backups.path + "/\(kS)-off-ask-20260101000001.json") && exists(paths.backups.path + "/other-on-ask-20260101000001.json"), "\(kept)")
        // the switch flipped off while the Allow is open only cancels it: nothing is taken out, nothing is written
        let beforeCancel = names(paths.backups.path)
        model.setSwitch(true, "pa"); _ = model.sync { 0 }
        let askingNow = model.setupSnapshot["pa"]?.asking == true
        model.setSwitch(false, "pa"); _ = model.sync { 0 }; spin(0.1)
        check("switch: flipped off while the Allow is open it cancels (no turn-off runs, no backup, no change)", askingNow && model.setupSnapshot["pa"]?.asking == false && names(paths.backups.path) == beforeCancel
              && model.setupSnapshot["pa"]?.phase == .off)
        // a request's digest the view drew that isn't the model's: never answered
        _ = turnOn("pa")
        write(paths.ask(kS) + "/req/dg", requestFile(id: "dg", session: "sdg", input: ["command": "npm test"], time: Date().addingTimeInterval(-5)))
        model.lookNow()
        let dg = model.snapshot.rows.first { $0.id.hasSuffix("|dg") }
        check("digest: the row carries the digest it shows", dg?.digest?.count == 64)
        model.allow(dg?.id ?? "", digest: String(repeating: "0", count: 64)); _ = model.sync { 0 }; spin(0.2)
        check("digest: an answer for a digest other than the row's is refused, with a note", !exists(paths.ask(kS) + "/ans/dg") && (model.notice ?? "").contains("changed after it was shown"), "\(String(describing: model.notice))")
        write(paths.ask(kS) + "/req/dg2", requestFile(id: "dg2", session: "sdg2", input: ["command": "npm test"], time: Date().addingTimeInterval(-5)))
        model.lookNow()
        let dg2 = model.snapshot.rows.first { $0.id.hasSuffix("|dg2") }
        model.allow(dg2?.id ?? "", digest: dg2?.digest); _ = model.sync { 0 }
        check("digest: with the row's own digest it is answered", dg2?.digest != nil && exists(paths.ask(kS) + "/ans/dg2"))
        write(paths.ask(kS) + "/req/dg3", requestFile(id: "dg3", session: "sdg3", input: ["command": "npm test"], time: Date().addingTimeInterval(-5)))
        model.lookNow()
        let dg3 = model.snapshot.rows.first { $0.id.hasSuffix("|dg3") }
        model.allow(dg3?.id ?? "", digest: nil); model.deny(dg3?.id ?? "", digest: nil); _ = model.sync { 0 }; spin(0.2)
        check("digest: no digest (the row isn't in what the view holds) is never answered, and a note says so",
              dg3 != nil && !exists(paths.ask(kS) + "/ans/dg3") && (model.notice ?? "").contains("no longer on screen"), "\(String(describing: model.notice))")

        // quitting: no one listens, and a change that finishes after it starts none
        model.stop()
        check("model: stop() takes the heartbeat away (Claude Code's own prompt stays)", !exists(paths.ask(k1) + "/heartbeat") && !exists(paths.ask(kS) + "/heartbeat"))
        model.askToTurnOn("work"); _ = model.sync { 0 }
        let lateDone = DispatchSemaphore(value: 0)
        model.allowTurnOn("work") { _ in lateDone.signal() }
        spinUntil(20) { lateDone.wait(timeout: .now()) == .success }
        check("model: a turn-on that finishes after quit starts no listener", !exists(paths.ask(k2) + "/heartbeat") && !exists(paths.ask(k1) + "/heartbeat"))
    }

    // ── two profiles on one folder, switched within moments: the second change is refused while the first is under way ───────────
    do {
        let root = tmp.appendingPathComponent("support-busy").appendingPathComponent("waiting")
        let paths = WaitingPaths(root: root)
        let fX = tmp.appendingPathComponent("claude-busy").path, lX = tmp.appendingPathComponent("claude-busy-link").path
        mkdir(fX); write(fX + "/settings.json", "{}\n", mode: 0o644)
        try? fm.createSymbolicLink(atPath: lX, withDestinationPath: fX)
        let kX = WaitingPaths.key(folder: fX)
        let gate = DispatchSemaphore(value: 0)          // the version question (inside a turn-on) waits here: a turn-on that is slow
        var blocking = true
        var cfg = WaitingModel.Config()
        cfg.paths = paths; cfg.app = nil; cfg.alive = { _ in true }; cfg.beatQueue = DispatchQueue(label: "waiting-busy-beat"); cfg.watchesWake = false
        cfg.every = 3600; cfg.settingsEvery = 3600; cfg.claude = { "/fake/claude" }
        cfg.version = { _ in if blocking { gate.wait() }; return "2.1.340 (Claude Code)" }
        cfg.managed = Waiting.Managed(file: tmp.path + "/none/m.json", dropIns: tmp.path + "/none/d", plists: []); cfg.noticeSeconds = 0.3
        let m = WaitingModel(config: cfg)
        let pa = WaitingProfile(id: "ba", name: "BA", folder: fX, isDefault: false), pb = WaitingProfile(id: "bb", name: "BB", folder: lX, isDefault: false)
        m.start(profiles: [pa, pb]); m.lookNow()
        let settingsOff = text(fX + "/settings.json")
        // order 1: a turn-on under way, then the other profile's turn-on
        m.askToTurnOn("ba"); m.askToTurnOn("bb"); _ = m.sync { 0 }
        let doneA = DispatchSemaphore(value: 0)
        m.allowTurnOn("ba") { _ in doneA.signal() }
        spinUntil(5) { m.setupSnapshot["ba"]?.phase == .turningOn }
        let doneB = DispatchSemaphore(value: 0)
        var bOk = true
        m.allowTurnOn("bb") { bOk = $0; doneB.signal() }
        spinUntil(5) { doneB.wait(timeout: .now()) == .success }
        check("busy: a turn-on while the other profile on the folder is turning on is refused, in plain words, and changes nothing",
              !bOk && m.setupSnapshot["bb"]?.phase == .off && (m.setupSnapshot["bb"]?.problem ?? "").contains("Try again") && text(fX + "/settings.json") == settingsOff
              && m.setupSnapshot["ba"]?.phase == .turningOn)
        // order 2: …and a turn-off of the other while it is
        let doneC = DispatchSemaphore(value: 0)
        var cOk = true
        m.turnOff("bb") { cOk = $0; doneC.signal() }
        spinUntil(5) { doneC.wait(timeout: .now()) == .success }
        check("busy: a turn-off while the other profile on the folder is turning on is refused too (nothing is taken out under it)",
              !cOk && text(fX + "/settings.json") == settingsOff && m.setupSnapshot["ba"]?.phase == .turningOn)
        blocking = false; gate.signal()
        spinUntil(20) { doneA.wait(timeout: .now()) == .success }
        m.lookNow()
        check("busy: the first change finishes as asked: on, its entries in place", m.setupSnapshot["ba"]?.phase == .on && Waiting.Ask.isInstalled(folder: AuthFolder(path: fX, isDefault: false)))
        // …and the refused one can be done now: it only records its wish
        check("busy: tried again after, the second profile's turn-on goes through", { m.askToTurnOn("bb"); let d = DispatchSemaphore(value: 0); var ok = false
            m.allowTurnOn("bb") { ok = $0; d.signal() }; spinUntil(20) { d.wait(timeout: .now()) == .success }; return ok }() && m.setupSnapshot["bb"]?.phase == .on)
        m.stop()
        // the record of which profiles have it on isn't wiped while the profile list is still empty (the store not loaded yet)
        let rec = WaitingModel(config: cfg)
        rec.start(profiles: []); rec.lookNow(); rec.profilesChanged([]); _ = rec.sync { 0 }
        check("busy: an empty profile list leaves the record of who has it on alone", Set(text(paths.onFile.path).split(separator: "\n").map(String.init)) == ["ba", "bb"], text(paths.onFile.path))
        rec.stop()
    }

    // ── a request that ends before the listener's look with it is heard: its end, told once, isn't lost ─────────────────────────
    do {
        let paths = WaitingPaths(root: tmp.appendingPathComponent("support-late").appendingPathComponent("waiting"))
        let fL = tmp.appendingPathComponent("claude-late").path
        mkdir(fL); write(fL + "/settings.json", "{}\n", mode: 0o644)
        let kL = WaitingPaths.key(folder: fL), ask = paths.ask(kL), fixed = Date()
        let looked = NSLock()
        var looks = 0          // how often a look asked whether a helper lives (the model's queue held, only the listener's own do)
        var cfg = WaitingModel.Config()
        cfg.paths = paths; cfg.app = nil; cfg.startedAt = { _ in nil }; cfg.beatQueue = DispatchQueue(label: "waiting-late-beat"); cfg.watchesWake = false
        cfg.alive = { _ in looked.lock(); looks += 1; looked.unlock(); return true }
        cfg.now = { fixed }          // (the "Answered" rows stay as long as the checks need them)
        cfg.every = 3600; cfg.settingsEvery = 3600; cfg.claude = { "/fake/claude" }; cfg.version = { _ in "2.1.340 (Claude Code)" }
        cfg.managed = Waiting.Managed(file: tmp.path + "/none/m.json", dropIns: tmp.path + "/none/d", plists: []); cfg.noticeSeconds = 0.3
        let m = WaitingModel(config: cfg)
        m.start(profiles: [WaitingProfile(id: "late", name: "Late", folder: fL, isDefault: false)]); m.lookNow()
        m.askToTurnOn("late")
        let on = DispatchSemaphore(value: 0)
        m.allowTurnOn("late") { _ in on.signal() }
        spinUntil(20) { on.wait(timeout: .now()) == .success }
        m.lookNow()
        check("late: it listens", m.listenerSnapshot == [kL: true])

        func question(_ id: String) -> String {
            requestFile(id: id, session: id, tool: "AskUserQuestion", input: ["questions": [["question": "Which one?", "options": [["label": "A"], ["label": "B"]]]]], time: fixed.addingTimeInterval(-30))
        }
        func ended(_ id: String, _ end: Waiting.Ask.End) -> Waiting.Ask.Update { .init(requests: [], ended: [.init(id: id, end: end)]) }
        func actions(_ session: String) -> [WaitingRowValue.ActionState] { m.snapshot.rows.filter { $0.id.contains("|\(session)|") }.map(\.actions) }
        let nothing = Waiting.Ask.Update(requests: [], ended: [])

        // (a) the look made here has the end, and only the late one had the request
        let a = parsed(question("la"))
        let partedA = m.applyForChecks(ended("la", .elsewhere), to: kL, alsoSeen: [a])
        check("late: a question whose end is read in the same look says \"Answered in the session\", and nothing is waited for", actions("la") == [.answeredInSession] && partedA.isEmpty, "\(actions("la")) \(partedA)")
        // …and a permission's: the board's row of the same wait goes with it
        write(paths.log(kL), Waiting.Event(time: fixed.addingTimeInterval(-24), hook: "Notification", kind: .wait(.needsPermission), session: "lp", pid: getpid(), attended: true, cwd: "/work/website").line + "\n")
        m.lookNow()
        let boardRow = actions("lp")
        let partedP = m.applyForChecks(ended("lp", .answered), to: kL, alsoSeen: [parsed(requestFile(id: "lp", session: "lp", input: ["command": "ls"], time: fixed.addingTimeInterval(-30)))])
        check("late: a permission's end read in the same look takes the board's row of that wait away", boardRow == [ActionNone] && actions("lp").isEmpty && partedP.isEmpty, "\(boardRow) \(actions("lp")) \(partedP)")

        // (b) the end was read by a look before the late one came
        let b = parsed(question("lb"))
        let first = m.applyForChecks(ended("lb", .answered), to: kL), before = actions("lb")
        let second = m.applyForChecks(nothing, to: kL, alsoSeen: [b])
        check("late: an end read before its request is heard of is kept for it: \"Answered\" once it comes, and nothing is waited for",
              first.isEmpty && before.isEmpty && actions("lb") == [.answered] && second.isEmpty, "\(first) \(before) \(actions("lb")) \(second)")

        // (c) a late look with a request that has ended, its end told
        let c = parsed(question("lc"))
        _ = m.applyForChecks(.init(requests: [c], ended: []), to: kL)
        let shown = actions("lc")
        let told = m.applyForChecks(ended("lc", .elsewhere), to: kL), stale = m.applyForChecks(nothing, to: kL, alsoSeen: [a, b, c])
        check("late: a look with requests whose ends are told brings none of them back", shown == [.ready] && told.isEmpty && stale.isEmpty && actions("lc") == [.answeredInSession], "\(shown) \(told) \(stale) \(actions("lc"))")
        // …while one whose end is still to come is waited for, and told when it does
        let d = parsed(question("ld"))
        let waited = m.applyForChecks(nothing, to: kL, alsoSeen: [d]), heard = m.applyForChecks(ended("ld", .answered), to: kL)
        check("late: one that is gone with its end still to come is waited for until it does", waited == ["ld"] && heard.isEmpty && actions("ld") == [.answered], "\(waited) \(heard) \(actions("ld"))")

        // a question answered here, gone from a look before its end is told: the answer's words are kept for its "Answered" row
        // (its row is there once the listener's own look was heard, so none is on its way any more)
        write(ask + "/req/ls", question("ls"))
        spinUntil(10) { !actions("ls").isEmpty }
        func sentRow() -> WaitingRowValue? { m.snapshot.rows.first { $0.id.hasSuffix("|ls") } }
        m.send(sentRow()?.id ?? "", digest: sentRow()?.digest, answers: [.chose([0])]); _ = m.sync { 0 }
        let sent = sentRow(), gone = m.applyForChecks(nothing, to: kL), over = m.applyForChecks(ended("ls", .answered), to: kL)
        check("late: …and one answered here still says with what, once its end is told", sent?.actions == .sent && gone == ["ls"] && over.isEmpty
              && sentRow()?.actions == .answered && sentRow()?.summary == "Which one? · A", "\(String(describing: sent?.actions)) \(gone) \(over) \(String(describing: sentRow()))")

        // the real listener: the model's queue held while it looks, so the request has ended when its look is heard
        let sawIt: Bool = m.sync {
            looked.lock(); looks = 0; looked.unlock()
            write(ask + "/req/lr", question("lr"))
            let end = Date().addingTimeInterval(10)
            var saw = false
            while !saw, Date() < end { usleep(2000); looked.lock(); saw = looks > 0; looked.unlock() }
            // (whole at once, as the helper leaves its word: a look never reads half of it)
            write(ask + "/end/.tlr", "elsewhere\n"); rename(ask + "/end/.tlr", ask + "/end/lr")
            try? fm.removeItem(atPath: ask + "/req/lr")
            return saw
        }
        spinUntil(10) { !actions("lr").isEmpty }
        check("late: a question that came and ended while the model was busy says \"Answered in the session\"", sawIt && actions("lr") == [.answeredInSession], "\(sawIt) \(actions("lr"))")

        // the profile disabled in cl_quick: nobody listens and nothing shows; its switch, the record of it and Claude Code's settings stay
        let settings = text(fL + "/settings.json"), chosen = text(paths.onFile.path)
        func enabled(_ on: Bool) { m.profilesChanged([WaitingProfile(id: "late", name: "Late", folder: fL, isDefault: false, enabled: on)]); m.lookNow() }
        write(ask + "/req/lo", question("lo"))
        spinUntil(10) { !actions("lo").isEmpty }
        let asking = actions("lo")
        enabled(false)
        check("disabled: a profile with it on is listened to by nobody, and none of its rows show", asking == [.ready] && m.listenerSnapshot.isEmpty && m.snapshot.rows.isEmpty && m.snapshot.strip == WaitingStripValue(needYou: 0, waiting: 0),
              "\(asking) \(m.listenerSnapshot) \(m.snapshot.rows.count)")
        check("disabled: …with its switch as it was left, and not a byte of Claude Code's settings or of the record changed", m.setupSnapshot["late"]?.phase == .on && settings.contains(Waiting.Ask.mark)
              && text(fL + "/settings.json") == settings && text(paths.onFile.path) == chosen && !chosen.isEmpty && exists(ask + "/req/lo"))
        enabled(true)
        spinUntil(10) { !actions("lo").isEmpty }
        check("disabled: enabled again, it listens and shows what waits, with nothing asked anew", m.listenerSnapshot == [kL: true] && actions("lo") == [.ready] && m.setupSnapshot["late"]?.asking == false && text(fL + "/settings.json") == settings,
              "\(m.listenerSnapshot) \(actions("lo"))")
        m.stop()
    }

    // ── Ask Claude through the chat's own model ──────────────────────────────────────────────────────────────────────────
    do {
        let c = imageFixChat("wait-ask"), m = c.m
        let row = WaitingRowValue(id: "x", folder: "website", place: .terminal, kind: .permission, waitingFor: "1 min", summary: "npm test",
                                  detail: WaitingDetailValue(fullText: "curl -H 'Authorization: Bearer abcdef1234567890' https://x.example", lineCount: 1), actions: .ready)
        check("ask chat: an empty field: the block and the ready question are sent as the chat's next message", m.askAboutWaiting(row) == .sent)
        spinUntil(40) { m.turns.count == 1 && !m.turns[0].busy }
        let sent = c.lines.first ?? ""
        check("ask chat: claude got it, quoted, with the question, and the secret never went", sent.contains("What does this do? Is it safe?") && sent.contains("Claude Code asks permission") && !sent.contains("abcdef12") && m.turns.first?.question.hasPrefix("> ") == true && m.field.isEmpty, String(sent.prefix(200)))
        m.field = "my own draft"
        check("ask chat: a draft in the field is never sent by it: the block is added after the draft", m.askAboutWaiting(row) == .putInField && m.field.hasPrefix("my own draft\n\n> ") && m.field.hasSuffix("What does this do? Is it safe?") && m.queued.isEmpty && m.turns.count == 1, m.field)
        m.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── WaitingModel idle & BoardWatch kqueue delivery: zero timers when off, instant event-driven updates when active ──
    do {
        let defCfg = WaitingModel.Config()
        check("waiting idle: production defaults use >= 300s fallback sweep and settings re-check",
              defCfg.effectiveBoardSweep >= 300 && defCfg.settingsEvery >= 300, "\(defCfg.effectiveBoardSweep) \(defCfg.settingsEvery)")

        let paths = WaitingPaths(root: tmp.appendingPathComponent("support-kqueue").appendingPathComponent("waiting"))
        let fK = tmp.appendingPathComponent("claude-kqueue").path
        mkdir(fK); write(fK + "/settings.json", "{}\n", mode: 0o644)
        let kK = WaitingPaths.key(folder: fK)
        let nowLock = NSLock()
        var nowCalls = 0
        var cfg = WaitingModel.Config()
        cfg.paths = paths; cfg.app = nil; cfg.alive = { _ in true }; cfg.startedAt = { _ in nil }
        cfg.beatQueue = DispatchQueue(label: "waiting-kqueue-beat"); cfg.watchesWake = false
        cfg.every = 3600; cfg.settingsEvery = 3600; cfg.claude = { "/fake/claude" }
        cfg.version = { _ in "2.1.340 (Claude Code)" }
        cfg.managed = Waiting.Managed(file: tmp.path + "/none/m.json", dropIns: tmp.path + "/none/d", plists: [])
        cfg.now = { nowLock.lock(); nowCalls += 1; nowLock.unlock(); return Date() }

        let mk = WaitingModel(config: cfg)
        let pk = WaitingProfile(id: "kq", name: "KQ", folder: fK, isDefault: false)
        mk.start(profiles: [pk]); _ = mk.sync { 0 }
        // (a) when no profile has Waiting on you enabled: zero timer armed, zero active watches, zero wakeups
        nowLock.lock(); let callsAfterStart = nowCalls; nowLock.unlock()
        spin(0.15)
        nowLock.lock(); let callsAfterIdle = nowCalls; nowLock.unlock()
        check("waiting idle: when no profile has Waiting on you active, no timer is armed and zero wakeups happen",
              !mk.timerActive && mk.activeWatchCount == 0 && mk.listenerSnapshot.isEmpty && callsAfterIdle == callsAfterStart,
              "timer=\(mk.timerActive) watches=\(mk.activeWatchCount) calls=\(callsAfterStart)->\(callsAfterIdle)")

        // (b) enabling attaches BoardWatch and delivers board updates on file change via kqueue without polling or lookNow()
        mk.askToTurnOn("kq")
        let onSem = DispatchSemaphore(value: 0)
        var onOK = false
        mk.allowTurnOn("kq") { onOK = $0; onSem.signal() }
        _ = spinUntil(20) { onSem.wait(timeout: .now()) == .success }
        check("waiting kqueue: enabling attaches one BoardWatch and arms the fallback settings timer",
              onOK && mk.activeWatchCount == 1 && mk.timerActive && mk.listenerSnapshot == [kK: true],
              "on=\(onOK) watches=\(mk.activeWatchCount) timer=\(mk.timerActive)")

        // Wait briefly for initial BoardWatch.init look() to arm kqueue on the log path's parent folder
        spin(0.1)
        let ev1 = Waiting.Event(time: Date().addingTimeInterval(-10), hook: "Stop", kind: .wait(.finished), session: "kq1", pid: getpid(), attended: true, cwd: "/work/kqueue").line
        write(paths.log(kK), ev1 + "\n")
        let delivered = spinUntil(5) { mk.snapshot.rows.contains { $0.id.contains("|kq1|") } }
        check("waiting kqueue: writing to the board log delivers the row via kqueue without polling or lookNow()",
              delivered && mk.snapshot.rows.contains { $0.id.contains("|kq1|") && $0.kind == .finished },
              "\(mk.snapshot.rows.map(\.id))")

        // (c) disabling tears down BoardWatch and disarms the timer cleanly; re-enabling re-attaches; stop() tears down cleanly
        mk.profilesChanged([WaitingProfile(id: "kq", name: "KQ", folder: fK, isDefault: false, enabled: false)])
        _ = mk.sync { 0 }
        check("waiting kqueue: disabling the profile tears down BoardWatch and disarms the timer",
              mk.activeWatchCount == 0 && !mk.timerActive && mk.listenerSnapshot.isEmpty && mk.snapshot.rows.isEmpty,
              "watches=\(mk.activeWatchCount) timer=\(mk.timerActive) rows=\(mk.snapshot.rows.count)")

        mk.profilesChanged([pk])
        let reattached = spinUntil(5) { mk.activeWatchCount == 1 && mk.snapshot.rows.contains { $0.id.contains("|kq1|") } }
        check("waiting kqueue: re-enabling re-attaches BoardWatch cleanly", reattached && mk.timerActive)

        mk.stop()
        check("waiting kqueue: stop() tears down BoardWatch and disarms the timer",
              mk.activeWatchCount == 0 && !mk.timerActive && !mk.rowTimerActive && mk.listenerSnapshot.isEmpty)
        let ev2 = Waiting.Event(time: Date().addingTimeInterval(-5), hook: "Stop", kind: .wait(.finished), session: "kq2", pid: getpid(), attended: true, cwd: "/work/kqueue").line
        write(paths.log(kK), ev1 + "\n" + ev2 + "\n")
        spin(0.15)
        check("waiting kqueue: writes after stop() deliver no updates", !mk.snapshot.rows.contains { $0.id.contains("|kq2|") })
    }

    // ── WaitingModel one-shot row timer: answered expiry, minute label boundary, flushing transcript, zero idle timers ──
    do {
        // Pure nextSinceChange boundaries
        let base = Date(timeIntervalSinceReferenceDate: 810_000_000)
        check("waiting oneshot: nextSinceChange hits exact minute, hour, and day boundaries",
              WaitingModel.nextSinceChange(from: base, now: base.addingTimeInterval(10)) == base.addingTimeInterval(60)
              && WaitingModel.nextSinceChange(from: base, now: base.addingTimeInterval(60)) == base.addingTimeInterval(120)
              && WaitingModel.nextSinceChange(from: base, now: base.addingTimeInterval(59 * 60 + 5)) == base.addingTimeInterval(3600)
              && WaitingModel.nextSinceChange(from: base, now: base.addingTimeInterval(23 * 3600 + 10)) == base.addingTimeInterval(86_400))

        let paths = WaitingPaths(root: tmp.appendingPathComponent("support-oneshot").appendingPathComponent("waiting"))
        let fO = tmp.appendingPathComponent("claude-oneshot").path
        mkdir(fO); write(fO + "/settings.json", "{}\n", mode: 0o644)
        let kO = WaitingPaths.key(folder: fO)
        let clockLock = NSLock()
        var clockOffset: TimeInterval = 0
        func setOffset(_ s: TimeInterval) { clockLock.lock(); clockOffset = s; clockLock.unlock() }
        func currentNow() -> Date { clockLock.lock(); let o = clockOffset; clockLock.unlock(); return Date().addingTimeInterval(o) }

        var cfg = WaitingModel.Config()
        cfg.paths = paths; cfg.app = nil; cfg.alive = { _ in true }; cfg.startedAt = { _ in nil }
        cfg.beatQueue = DispatchQueue(label: "waiting-oneshot-beat"); cfg.watchesWake = false
        cfg.every = 3600; cfg.settingsEvery = 3600; cfg.claude = { "/fake/claude" }
        cfg.version = { _ in "2.1.340 (Claude Code)" }
        cfg.managed = Waiting.Managed(file: tmp.path + "/none/m.json", dropIns: tmp.path + "/none/d", plists: [])
        cfg.now = currentNow
        cfg.transcriptRetry = 0.15
        cfg.transcriptRetryLimit = 2

        let mo = WaitingModel(config: cfg)
        let po = WaitingProfile(id: "os", name: "OS", folder: fO, isDefault: false)
        mo.start(profiles: [po]); _ = mo.sync { 0 }
        mo.askToTurnOn("os")
        let onSem = DispatchSemaphore(value: 0)
        mo.allowTurnOn("os") { _ in onSem.signal() }
        _ = spinUntil(20) { onSem.wait(timeout: .now()) == .success }
        spin(0.1)
        check("waiting oneshot: idle active slot with no rows or endedAt arms no one-shot row timer",
              mo.activeWatchCount == 1 && mo.snapshot.rows.isEmpty && !mo.rowTimerActive && mo.rowTimerTarget == nil)

        // (a) "Answered" question row expires via the one-shot timer without any new board/listener event
        let qReq = parsed(requestFile(id: "qa", session: "qa", tool: "AskUserQuestion",
                                      input: ["questions": [["question": "Ship it?", "options": [["label": "Yes"], ["label": "No"]]]]],
                                      time: Date().addingTimeInterval(-20)))
        setOffset(-(WaitingEnd.answeredSeconds - 0.25))
        _ = mo.applyForChecks(.init(requests: [], ended: [.init(id: "qa", end: .answered)]), to: kO)
        setOffset(0)
        _ = mo.applyForChecks(.init(requests: [], ended: []), to: kO, alsoSeen: [qReq])
        let answeredShown = mo.snapshot.rows.first(where: { $0.id.hasSuffix("|qa") })?.actions == .answered
        let armedForAnswered = mo.rowTimerActive
        let expiredViaOneShot = spinUntil(3) { mo.snapshot.rows.isEmpty }
        check("waiting oneshot: Answered row expires automatically via one-shot without any new board/listener event",
              answeredShown && armedForAnswered && expiredViaOneShot && !mo.rowTimerActive,
              "shown=\(answeredShown) armed=\(armedForAnswered) expired=\(expiredViaOneShot) stillArmed=\(mo.rowTimerActive)")

        // (b) Age label advances past its minute boundary ("now" -> "1 min") via the one-shot without any new board/listener event
        // Pre-populate the transcript so the row timer is armed purely for the minute transition (not transcript retry).
        let proj = fO + "/projects/" + QuickChatCommand.projectKey("/work/oneshot")
        mkdir(proj)
        write(proj + "/sAge.jsonl",
              payload(["type": "custom-title", "customTitle": "Age check", "sessionId": "sAge"]) + "\n"
              + payload(["type": "assistant", "message": ["role": "assistant", "content": [["type": "text", "text": "Ready."]]]]) + "\n")
        let ageEvent = Waiting.Event(time: Date().addingTimeInterval(-59.7), hook: "Stop", kind: .wait(.finished),
                                     session: "sAge", pid: getpid(), attended: true, cwd: "/work/oneshot").line
        write(paths.log(kO), ageEvent + "\n")
        let gotNowLabel = spinUntil(5) { mo.snapshot.rows.first(where: { $0.id.contains("|sAge|") })?.waitingFor == "now" }
        let armedForMinute = mo.rowTimerActive
        let advancedTo1Min = spinUntil(3) { mo.snapshot.rows.first(where: { $0.id.contains("|sAge|") })?.waitingFor == "1 min" }
        check("waiting oneshot: age label advances from \"now\" to \"1 min\" via one-shot without any new board/listener event",
              gotNowLabel && armedForMinute && advancedTo1Min,
              "gotNow=\(gotNowLabel) armed=\(armedForMinute) advanced=\(advancedTo1Min) label=\(String(describing: mo.snapshot.rows.first(where: { $0.id.contains("|sAge|") })?.waitingFor))")

        // (b2) Bounded follow-up re-reads a flushing transcript that lands shortly after the hook event
        let flushEvent = Waiting.Event(time: Date().addingTimeInterval(-10), hook: "Stop", kind: .wait(.finished),
                                       session: "sFlush", pid: getpid(), attended: true, cwd: "/work/oneshot").line
        write(paths.log(kO), ageEvent + "\n" + flushEvent + "\n")
        let gotBlankFlush = spinUntil(5) {
            if let r = mo.snapshot.rows.first(where: { $0.id.contains("|sFlush|") }) {
                return r.title == nil && r.summary == "Finished its turn"
            }
            return false
        }
        write(proj + "/sFlush.jsonl",
              payload(["type": "custom-title", "customTitle": "Flushed title", "sessionId": "sFlush"]) + "\n"
              + payload(["type": "assistant", "message": ["role": "assistant", "content": [["type": "text", "text": "Flushed summary."]]]]) + "\n")
        let pickedUpTranscript = spinUntil(3) {
            if let r = mo.snapshot.rows.first(where: { $0.id.contains("|sFlush|") }) {
                return r.title == "Flushed title" && r.summary == "Flushed summary."
            }
            return false
        }
        check("waiting oneshot: bounded follow-up picks up a flushing transcript title and summary without a new hook event",
              gotBlankFlush && pickedUpTranscript,
              "blank=\(gotBlankFlush) pickedUp=\(pickedUpTranscript)")

        // (c) Once rows and endedAt clear, no one-shot timer remains armed
        setOffset(700)
        let clearAge = Waiting.Event(time: currentNow(), hook: "PostToolBatch", kind: .clear, session: "sAge", pid: getpid(), attended: true, cwd: "/work/oneshot").line
        let clearFlush = Waiting.Event(time: currentNow(), hook: "PostToolBatch", kind: .clear, session: "sFlush", pid: getpid(), attended: true, cwd: "/work/oneshot").line
        write(paths.log(kO), ageEvent + "\n" + flushEvent + "\n" + clearAge + "\n" + clearFlush + "\n")
        let clearedAll = spinUntil(5) { mo.snapshot.rows.isEmpty }
        check("waiting oneshot: once rows and endedAt clear, no one-shot timer remains armed",
              clearedAll && !mo.rowTimerActive && mo.rowTimerTarget == nil,
              "cleared=\(clearedAll) active=\(mo.rowTimerActive) target=\(String(describing: mo.rowTimerTarget))")

        mo.stop()
        check("waiting oneshot: stop() leaves both timers disarmed", !mo.rowTimerActive && !mo.timerActive)
    }

    // ── SettingsWindow lifecycle: close tears down hosted SwiftUI view & observers, reopen restores on-screen frame or centers off-screen frame, preserves removing ──
    do {
        let testScreen = NSScreen.screens.first?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let onScreenFrame = NSRect(x: testScreen.minX + 60, y: testScreen.minY + 60,
                                   width: min(700, max(640, testScreen.width - 120)),
                                   height: min(710, max(660, testScreen.height - 120)))
        let offScreenFrame = NSRect(x: -4200, y: -4200, width: 700, height: 710)

        check("settings frame helper: restores intersecting frame and rejects off-screen, empty, or nil frames",
              SettingsWindow.restorableFrame(onScreenFrame, screens: [testScreen]) == onScreenFrame
              && SettingsWindow.restorableFrame(offScreenFrame, screens: [testScreen]) == nil
              && SettingsWindow.restorableFrame(onScreenFrame, screens: []) == nil
              && SettingsWindow.restorableFrame(nil, screens: [testScreen]) == nil)

        let sw = SettingsWindow()
        weak var weakContent: NSView?
        var closedWin: NSWindow?
        var actualOnScreen = onScreenFrame

        autoreleasepool {
            let w1 = sw.ensureWindow(store: ProfileStore.shared, screens: [testScreen])
            weakContent = w1.contentView
            closedWin = w1
            w1.setFrame(onScreenFrame, display: false)
            actualOnScreen = w1.frame
            sw.state.startRecording()
            sw.state.facts.removing = true
            var mac = Diagnostics.Mac()
            mac.findClaude = { nil }
            mac.loginItem = { .notRegistered }
            mac.voice = { (.automatic, QCVoiceInputAvailability(), .undetermined) }
            sw.state.openDiagnostics(DiagnosticsRun { mac })
            check("settings lifecycle: open builds window, hosted content, and registers 2 observers",
                  sw.isOpen && sw.currentWindow === w1 && sw.state.window === w1 && w1.contentView != nil && sw.observerCount == 2
                  && sw.state.recording != nil && sw.state.showsDiagnostics && sw.state.diagnostics != nil)
            w1.close()
            check("settings lifecycle: close clears contentView, window refs, observers, recording and diagnostics, remembers frame, and preserves removing",
                  w1.contentView == nil && !sw.isOpen && sw.currentWindow == nil && sw.state.window == nil && sw.observerCount == 0
                  && sw.rememberedFrame == actualOnScreen && sw.state.recording == nil && !sw.state.showsDiagnostics && sw.state.diagnostics == nil
                  && sw.state.facts.removing,
                  "open=\(sw.isOpen) obs=\(sw.observerCount) frame=\(String(describing: sw.rememberedFrame)) removing=\(sw.state.facts.removing)")
        }
        spin(0.05)
        check("settings lifecycle: detached hosted SwiftUI root is deallocated after close", weakContent == nil)

        let w2 = sw.ensureWindow(store: ProfileStore.shared, screens: [testScreen])
        check("settings lifecycle: reopen restores on-screen lastFrame with exactly 2 observers and still preserves removing",
              w2 !== closedWin && w2.contentView != nil && sw.isOpen && sw.state.window === w2 && sw.observerCount == 2
              && w2.frame == actualOnScreen && sw.state.facts.removing,
              "obs=\(sw.observerCount) frame=\(w2.frame) expected=\(actualOnScreen) removing=\(sw.state.facts.removing)")
        // Posting resign-key on the old closed window must not affect the reopened window's recording state
        sw.state.startRecording()
        if let old = closedWin { NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: old) }
        check("settings lifecycle: notifications from the old closed window no longer fire after teardown", sw.state.recording != nil)

        // Move to off-screen (-4200, -4200), close, then reopen: must fall back to center()/on-screen placement
        w2.setFrame(offScreenFrame, display: false)
        w2.close()
        check("settings lifecycle: close remembers off-screen frame and still preserves removing",
              !sw.isOpen && sw.observerCount == 0 && sw.state.recording == nil && w2.contentView == nil
              && sw.rememberedFrame == offScreenFrame && sw.state.facts.removing)

        let w3 = sw.ensureWindow(store: ProfileStore.shared, screens: [testScreen])
        let landedOnScreen = NSScreen.screens.isEmpty
            ? (w3.frame.origin.x > -4000 && w3.frame.origin.y > -4000)
            : (SettingsWindow.restorableFrame(w3.frame, screens: NSScreen.screens.map(\.visibleFrame)) != nil)
        check("settings lifecycle: reopen with off-screen (-4200, -4200) lastFrame falls back to center()/on-screen placement",
              w3.frame != offScreenFrame && landedOnScreen && sw.observerCount == 2 && sw.state.facts.removing,
              "frame=\(w3.frame) landedOnScreen=\(landedOnScreen)")
        w3.close()
        check("settings lifecycle: final close tears down cleanly and keeps removing=true",
              !sw.isOpen && sw.observerCount == 0 && w3.contentView == nil && sw.state.facts.removing)
    }
}

private let ActionNone = WaitingRowValue.ActionState.none

/// The stand-in for the system's side of Open, for the model's checks.
final class ModelSys {
    var running: Set<String> = []
    var lists: [String: String] = [:]
    var scripts: [String] = []
    var activated: [String] = []
    var permAsked: [String] = []
    private let lock = NSLock()
    var system: WaitingOpen.System {
        WaitingOpen.System(
            isRunning: { [self] in lock.lock(); defer { lock.unlock() }; return running.contains($0) },
            permission: { [self] in lock.lock(); permAsked.append($0); lock.unlock(); return .allowed },
            run: { [self] s in
                lock.lock(); scripts.append(s); let l = lists[s.contains("iterm2") ? "com.googlecode.iterm2" : "com.apple.Terminal"]; lock.unlock()
                if s.contains("repeat with w in windows") { return l.map { .ok($0) } ?? .failed(code: -1, message: "no list") }
                return .ok("")
            },
            activate: { [self] in lock.lock(); activated.append($0); defer { lock.unlock() }; return running.contains($0) },
            ttyOfProcess: { _ in nil })
    }
}
