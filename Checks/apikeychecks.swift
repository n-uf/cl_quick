// The API key's checks (Checks/run.sh builds this file with the app's Engine and APIKey.swift; Checks/main.swift calls
// apiKeyChecks()): the store seam and the masked stand-in, what is spent per month, the policy of each "Use it" setting, the
// environment (the key only on a run that is on it), the cost the stream reports, and a key run against the stand-in
// `claude` (Checks/stub-claude). Sample data only: a made-up key that is no key, an in-memory store, nothing in the Keychain
// (this binary has no Keychain code: the lint in Checks/signin.sh keeps it so).

import Foundation
import ProfileCore

func apiKeyChecks() {
    func ck(_ name: String, _ ok: Bool, _ got: @autoclosure () -> Any = "") { check("api key: " + name, ok, got()) }
    let sample = "sk-ant-api03-SAMPLEONLYnotarealkeyDONOTUSE0123abcd"
    /// The key as a run reads it: off the main thread, answered on it (the run loop turns until it has).
    func secret(_ k: APIKeys, _ id: String) -> String? {
        var got: String??
        k.readSecret(id) { got = .some($0) }
        wait(5) { got != nil }
        return got ?? nil
    }

    // ── the store seam and the masked stand-in ──
    do {
        let store = MemoryAPIKeyStore()
        var saved: [APIKeyLedger] = []
        let keys = APIKeys(store: store, persist: { saved.append($0) })
        ck("a new APIKeys has no key", !keys.has("main") && keys.mask("main") == nil && secret(keys, "main") == nil)
        ck("a pasted text that isn't a key is refused and nothing is kept",
           keys.add("hello", profile: "main") == .notAKey && keys.add("sk-ant-short", profile: "main") == .notAKey
           && keys.add("sk-ant-api03-with a space inside 0123456789", profile: "main") == .notAKey
           && keys.add("sk-ant-api03-line\nbreak0123456789abcd", profile: "main") == .notAKey
           && keys.add("", profile: "main") == .notAKey && !keys.has("main") && !store.calls.contains { $0.0 == "save" })
        ck("a key with blanks around it is taken without them", keys.add("  \(sample)\n", profile: "main") == .added && secret(keys, "main") == sample)
        ck("its stand-in is the start every key has and the last four characters, nothing more",
           keys.mask("main") == "sk-ant-…abcd" && !(keys.mask("main") ?? "").contains("SAMPLE") && (keys.mask("main") ?? "").count == "sk-ant-…abcd".count,
           keys.mask("main") ?? "")
        ck("the store is asked for exactly the profile's id", store.calls.allSatisfy { $0.1 == "main" }, store.calls)
        ck("the key is read only when a run asks for it", store.calls.filter { $0.0 == "read" }.count == 1, store.calls)
        ck("…and off the main thread", !store.readThreads.isEmpty && store.readThreads.allSatisfy { !$0 }, "\(store.readThreads)")
        let before = store.calls.count
        _ = keys.has("main"); _ = keys.mask("main"); _ = keys.status("main"); _ = keys.spent("main")
        ck("asking whether there is a key, its stand-in, status or amount reads nothing", store.calls.count == before, store.calls)
        keys.refresh(["main", "work"])
        ck("looking again reads only stand-ins, by id, and never lists", store.calls.dropFirst(before).allSatisfy { $0.0 == "masked" && ["main", "work"].contains($0.1) },
           store.calls)
        ck("a profile with no key has none", !keys.has("work") && secret(keys, "work") == nil)
        keys.add("sk-ant-api03-SECONDSAMPLEnotarealkeyzzzz9999", profile: "work")
        ck("two profiles keep two keys", secret(keys, "main") == sample && keys.mask("work") == "sk-ant-…9999")
        keys.add("sk-ant-api03-REPLACEDSAMPLEnotarealkey00000wxyz", profile: "main")
        ck("a replaced key is the new one", keys.mask("main") == "sk-ant-…wxyz" && secret(keys, "main")?.hasSuffix("wxyz") == true)
        ck("every add or replace puts the profile's key epoch up, and not another profile's", keys.epoch("main") == 2 && keys.epoch("work") == 1 && keys.epoch("none") == 0,
           "\(keys.epoch("main")) \(keys.epoch("work"))")
        ck("a refused paste doesn't change the epoch", { _ = keys.add("nope", profile: "main"); return keys.epoch("main") == 2 }())
        ck("a run on the key is keyed on its epoch: another key is another process, the same key the same",
           QuickChatCommand.processKey(claude: "c", configDir: "d", workFolder: "w", account: "a", web: false, instructions: "", onKey: true, keyEpoch: 1)
           != QuickChatCommand.processKey(claude: "c", configDir: "d", workFolder: "w", account: "a", web: false, instructions: "", onKey: true, keyEpoch: 2)
           && QuickChatCommand.processKey(claude: "c", configDir: "d", workFolder: "w", account: "a", web: false, instructions: "", onKey: true, keyEpoch: 2)
           == QuickChatCommand.processKey(claude: "c", configDir: "d", workFolder: "w", account: "a", web: false, instructions: "", onKey: true, keyEpoch: 2))
        keys.remove(profile: "main")
        ck("a removal puts the epoch up too", keys.epoch("main") == 3)
        ck("a removed key is gone, and the other stays", !keys.has("main") && secret(keys, "main") == nil && store.read(profile: "main") == nil && keys.has("work"))
        ck("removing a key that isn't there is a success (nothing to delete)", keys.remove(profile: "main"))
        // a Keychain that refuses to delete: the key is still there, so the stand-in, the status and the amounts stay, and it is said
        keys.add(sample, profile: "main")
        keys.addSpent(0.5, profile: "main", now: Date(timeIntervalSince1970: 1_797_336_000))
        store.refusesRemoval = true
        let epochBefore = keys.epoch("main")
        ck("a delete the Keychain refuses: remove says it failed", keys.remove(profile: "main") == false)
        ck("…and the key stays: its stand-in, its amounts, its epoch", keys.has("main") && keys.mask("main") == "sk-ant-…abcd"
           && abs(keys.spent("main", now: Date(timeIntervalSince1970: 1_797_336_000)) - 0.5) < 1e-9 && keys.epoch("main") == epochBefore
           && store.read(profile: "main") == sample)
        keys.add(sample, profile: "other")
        ck("Remove cl_quick data: the profiles whose key stayed are named, and their keys are still kept",
           keys.removeAll(["main", "other"]) == ["main", "other"] && keys.has("main") && keys.has("other"))
        ck("…its words say plainly what stayed",
           APIKeyWords.couldNotRemove == "The key couldn't be removed from the Keychain."
           && APIKeyWords.couldNotRemove(profile: "Work") == "The API key of Work couldn't be removed from the Keychain."
           && APIKeyWords.leftInKeychain(profile: "Work").contains("still in the Keychain"))
        store.refusesRemoval = false
        ck("once the Keychain lets it go, it goes", keys.removeAll(["main", "other"]).isEmpty && !keys.has("main") && !keys.has("other"))
        // nothing the app keeps holds the key: the ledger is the only thing written, and it never has the text
        keys.add(sample, profile: "main")
        keys.addSpent(1.25, profile: "main", now: Date(timeIntervalSince1970: 1_797_336_000))
        keys.setStatus(.works, profile: "main")
        let json = saved.last.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        ck("what is written holds amounts and a status, never the key or part of it",
           !json.isEmpty && !json.contains("SAMPLE") && !json.contains("sk-ant") && !json.contains("abcd") && json.contains("1.25"), json)
    }

    // ── what is spent, per profile per calendar month ──
    do {
        let keys = APIKeys(store: MemoryAPIKeyStore())
        keys.add(sample, profile: "main")
        keys.add("sk-ant-api03-SECONDSAMPLEnotarealkeyzzzz9999", profile: "work")
        let dec = Date(timeIntervalSince1970: 1_797_336_000)          // 2026-12-15 12:00 UTC
        let jan = Date(timeIntervalSince1970: 1_800_014_400)          // 2027-01-15 12:00 UTC
        keys.addSpent(0.0125, profile: "main", now: dec)
        keys.addSpent(0.0375, profile: "main", now: dec.addingTimeInterval(3600))
        keys.addSpent(0.50, profile: "work", now: dec)
        keys.addSpent(2, profile: "main", now: jan)
        ck("the month's amounts add up, per profile", abs(keys.spent("main", now: dec) - 0.05) < 1e-9 && abs(keys.spent("work", now: dec) - 0.5) < 1e-9,
           "\(keys.spent("main", now: dec)) \(keys.spent("work", now: dec))")
        ck("another month starts its own count", abs(keys.spent("main", now: jan) - 2) < 1e-9 && keys.spent("work", now: jan) == 0)
        keys.addSpent(-3, profile: "main", now: dec); keys.addSpent(.nan, profile: "main", now: dec); keys.addSpent(0, profile: "main", now: dec)
        ck("a negative, empty or odd amount adds nothing", abs(keys.spent("main", now: dec) - 0.05) < 1e-9)
        keys.addSpent(5, profile: "none", now: dec)
        ck("nothing is counted for a profile with no key", keys.spent("none", now: dec) == 0)
        var l = APIKeyLedger()
        for m in 1...14 { l.add(1, profile: "p", month: String(format: "2026-%02d", m)) }
        ck("only the last twelve months are kept", l.profiles["p"]?.months.count == 12 && l.profiles["p"]?.months.keys.sorted().first == "2026-03"
           && l.profiles["p"]?.months.keys.sorted().last == "2026-14", "\(l.profiles["p"]?.months.keys.sorted() ?? [])")
        ck("the month is the calendar's", APIKeyLedger.month(dec, calendar: Calendar(identifier: .gregorian)).hasPrefix("2026-1"))
        let status = APIKeys(store: MemoryAPIKeyStore())
        ck("no key: no status to set", { status.setStatus(.works, profile: "main"); return status.status("main") == .notChecked }())
        status.add(sample, profile: "main"); status.setStatus(.failed, profile: "main")
        ck("a status is kept", status.status("main") == .failed)
        status.add("sk-ant-api03-ANOTHERSAMPLEnotarealkey00000mnop", profile: "main")
        ck("a new key starts over: not checked, nothing spent", status.status("main") == .notChecked && status.spent("main", now: dec) == 0)
        ck("the amounts in words", APIKeyWords.money(12.4) == "$12.40" && APIKeyWords.money(0) == "$0.00" && APIKeyWords.money(-1) == "$0.00"
           && APIKeyWords.menuLine(12.4) == "API key · $12.40 this month", APIKeyWords.menuLine(12.4))
    }

    // ── the cost a run reports: the process's own total, so each answer adds its part ──
    do {
        var c = APIKeyCost()
        ck("the first total is all new", abs(c.added(by: 0.0125) - 0.0125) < 1e-9)
        ck("the next adds the difference", abs(c.added(by: 0.025) - 0.0125) < 1e-9 && abs(c.added(by: 0.0375) - 0.0125) < 1e-9)
        ck("the same total again adds nothing", c.added(by: 0.0375) == 0)
        ck("a smaller total is a new process: all of it", abs(c.added(by: 0.01) - 0.01) < 1e-9)
        c.reset()
        ck("after a reset it counts from nothing", abs(c.added(by: 0.2) - 0.2) < 1e-9)
        ck("an odd total adds nothing", c.added(by: .nan) == 0 && c.added(by: -1) == 0 && c.added(by: .infinity) == 0)
    }

    // ── what each "Use it" setting does ──
    do {
        func runs(_ use: APIKeyUse, key: Bool = true, status: APIKeyStatus = .notChecked, sticky: Bool = false, first: Bool = true, full: Bool = false) -> Bool {
            APIKeyPolicy.runsOnKey(use: use, hasKey: key, status: status, sticky: sticky, firstMessage: first, planFull: full)
        }
        ck("no key: nothing ever runs on it, whatever the setting", APIKeyUse.allCases.allSatisfy { !runs($0, key: false, sticky: true, full: true) })
        ck("Never: a chat stays on the plan, full or not", !runs(.never, full: true) && !runs(.never, full: false) && !runs(.never, first: false, full: true))
        ck("When the plan's limit is full: on the plan until it is full", !runs(.whenFull) && !runs(.whenFull, first: false) && runs(.whenFull, full: true))
        ck("When full: a key that was seen not to work isn't tried again by itself", !runs(.whenFull, status: .failed, full: true))
        ck("Always: every chat, from its first message, and a key that was seen not to work is tried again (it was asked for)",
           runs(.always) && runs(.always, status: .failed) && runs(.always, first: false))
        ck("a chat that went on with the key stays on it, every setting but no key", APIKeyUse.allCases.allSatisfy { runs($0, sticky: true, first: false) })
        ck("a full plan holds a message back unless the key takes it",
           !APIKeyPolicy.keyTakesFullPlan(use: .never, hasKey: true, status: .works, sticky: false)
           && APIKeyPolicy.keyTakesFullPlan(use: .whenFull, hasKey: true, status: .works, sticky: false)
           && APIKeyPolicy.keyTakesFullPlan(use: .always, hasKey: true, status: .notChecked, sticky: false)
           && !APIKeyPolicy.keyTakesFullPlan(use: .whenFull, hasKey: true, status: .failed, sticky: false)
           && APIKeyPolicy.keyTakesFullPlan(use: .never, hasKey: true, status: .works, sticky: true)
           && !APIKeyPolicy.keyTakesFullPlan(use: .whenFull, hasKey: false, status: .works, sticky: true))
        // free ways on first (Ask on …, Switch to …): "When the plan's limit is full" leaves the chat on the stop while one is offered
        ck("When full: with a free way on offered the chat isn't moved to the key by itself, and the message is held back",
           !APIKeyPolicy.runsOnKey(use: .whenFull, hasKey: true, status: .works, sticky: false, firstMessage: true, planFull: true, freeOption: true)
           && APIKeyPolicy.runsOnKey(use: .whenFull, hasKey: true, status: .works, sticky: false, firstMessage: true, planFull: true, freeOption: false)
           && !APIKeyPolicy.keyTakesFullPlan(use: .whenFull, hasKey: true, status: .works, sticky: false, freeOption: true))
        ck("…Always, Never and a chat already on the key don't depend on it",
           APIKeyPolicy.runsOnKey(use: .always, hasKey: true, status: .works, sticky: false, firstMessage: true, planFull: true, freeOption: true)
           && APIKeyPolicy.keyTakesFullPlan(use: .always, hasKey: true, status: .works, sticky: false, freeOption: true)
           && !APIKeyPolicy.runsOnKey(use: .never, hasKey: true, status: .works, sticky: false, firstMessage: true, planFull: true, freeOption: true)
           && APIKeyPolicy.runsOnKey(use: .whenFull, hasKey: true, status: .works, sticky: true, firstMessage: false, planFull: true, freeOption: true)
           && APIKeyPolicy.keyTakesFullPlan(use: .whenFull, hasKey: true, status: .works, sticky: true, freeOption: true))
        // (the profile's own default and its saved choice are checked with the profiles, Checks/panel/keychat.swift)
    }

    // ── the words ──
    do {
        ck("the note when a chat begins on the key", APIKeyWords.startNote(profile: "Work") == "This chat runs on the API key, as set for Work in Settings.")
        ck("the note when the plan is full: the window it names",
           APIKeyWords.fullNote(.fiveHour) == "Your plan's 5-hour limit is full. This chat goes on with the API key."
           && APIKeyWords.fullNote(.week) == "Your plan's weekly limit is full. This chat goes on with the API key."
           && APIKeyWords.fullNote(nil) == "Your plan's limit is full. This chat goes on with the API key.")
        let all = [APIKeyWords.notAKey, APIKeyWords.couldNotKeep, APIKeyWords.tag, APIKeyWords.footer, APIKeyWords.useLink,
                   APIKeyWords.keyDidNotWork, APIKeyWords.checkInSettings, APIKeyWords.keyUnreadable, APIKeyWords.startNote(profile: "Main"),
                   APIKeyWords.fullNote(.week), APIKeyWords.menuLine(1)]
        let plumbing = ["ANTHROPIC", "environment", "variable", "json", ".json", "settings.json", "security", "Sec" + "Item", "credentials"]          // ("Sec" + "Item": the lint reads the checks too, and no check names a Keychain call)
        ck("no plumbing words in what the user reads", all.allSatisfy { w in !plumbing.contains { w.lowercased().contains($0.lowercased()) } }, all)
        ck("a key label never ends with an ellipsis", [APIKeyWords.tag, APIKeyWords.footer, APIKeyWords.useLink].allSatisfy { !$0.hasSuffix("…") && !$0.hasSuffix("...") })
    }

    // ── the stream: the cost comes just before the answer's end; the refusals of a key ──
    do {
        func evs(_ s: String) -> [QuickChatEvent] { QuickChatParse.events(Data(s.utf8)) }
        let withCost = evs(#"{"type":"result","subtype":"success","is_error":false,"result":"Hi","duration_ms":1742,"total_cost_usd":0.0125,"session_id":"s-1"}"#)
        ck("a result with a cost tells the cost, then the end", withCost == [.cost(totalUSD: 0.0125), .done(isError: false, text: "Hi", ms: 1742, session: "s-1")], withCost)
        let noCost = evs(#"{"type":"result","subtype":"success","is_error":false,"result":"Hi","duration_ms":1742,"session_id":"s-1"}"#)
        ck("a result with no cost tells only the end", noCost == [.done(isError: false, text: "Hi", ms: 1742, session: "s-1")], noCost)
        let errCost = evs(#"{"type":"result","is_error":true,"result":"Invalid API key · Fix external API key","duration_ms":5,"total_cost_usd":0,"session_id":"s-1"}"#)
        ck("an error result's cost is told too", errCost.first == .cost(totalUSD: 0), errCost)
        var stale = StaleAnswers(); stale.abandon()
        ck("a stopped answer's cost is still told, and doesn't end the wait for its end", stale.fate(of: .cost(totalUSD: 1)) == .pass && stale.waiting)
        ck("a key's refusal: not accepted, its credit used up, its organization out",
           QuickChatParse.isKeyProblem(error: "authentication_failed", text: "Invalid API key · Fix external API key")
           && QuickChatParse.isKeyProblem(error: "billing_error", text: "Credit balance is too low")
           && QuickChatParse.isKeyProblem(error: nil, text: "Credit balance is too low")
           && QuickChatParse.isKeyProblem(error: "permission_error", text: "x"))
        ck("an ordinary answer is no refusal", !QuickChatParse.isKeyProblem(error: nil, text: "The API key you need is in the Console.")
           && !QuickChatParse.isKeyProblem(error: nil, text: "Answer 1"))
    }

    // ── the environment: the key only on a run that is on it ──
    do {
        let base = ["PATH": "/usr/bin:/bin", "HOME": "/Users/sample", "LANG": "en_GB.UTF-8", "ANTHROPIC_API_KEY": "sk-ant-from-the-shell",
                    "ANTHROPIC_AUTH_TOKEN": "sample", "CLAUDE_CODE_OAUTH_TOKEN": "sample", "ANTHROPIC_BASE_URL": "https://example.com",
                    "CLAUDE_CODE_USE_BEDROCK": "1", "ANTHROPIC_MODEL": "opus"]
        var plain = QuickChatCommand(claude: "/opt/sample/bin/claude", configDir: "/Users/sample/.claude-work", isDefaultDir: false,
                                     workFolder: "/tmp/sample-work", model: "haiku")
        let normal = plain.environment(base)
        ck("a normal run has no key, the shell's included (the kit's strip still holds)",
           normal["ANTHROPIC_API_KEY"] == nil && normal["ANTHROPIC_AUTH_TOKEN"] == nil && normal["CLAUDE_CODE_OAUTH_TOKEN"] == nil
           && normal["ANTHROPIC_BASE_URL"] == nil && normal["CLAUDE_CODE_USE_BEDROCK"] == nil && normal["ANTHROPIC_MODEL"] == nil, normal.keys.sorted())
        plain.apiKey = ""
        ck("an empty key is no key", plain.environment(base)["ANTHROPIC_API_KEY"] == nil)
        plain.apiKey = sample
        let keyed = plain.environment(base)
        ck("a run on the key has it, the profile's own, and not the shell's", keyed["ANTHROPIC_API_KEY"] == sample)
        ck("a run on the key keeps every other strip: no token, endpoint, provider or model from outside",
           keyed["ANTHROPIC_AUTH_TOKEN"] == nil && keyed["CLAUDE_CODE_OAUTH_TOKEN"] == nil && keyed["ANTHROPIC_BASE_URL"] == nil
           && keyed["CLAUDE_CODE_USE_BEDROCK"] == nil && keyed["ANTHROPIC_MODEL"] == nil)
        ck("it differs from a normal run by that one variable", keyed.filter { normal[$0.key] != $0.value }.keys.sorted() == ["ANTHROPIC_API_KEY"],
           keyed.filter { normal[$0.key] != $0.value }.keys.sorted())
        ck("the key is never in the arguments", !plain.arguments.joined(separator: " ").contains("SAMPLEONLY") && plain.arguments == QuickChatCommand(
            claude: "/opt/sample/bin/claude", configDir: "/Users/sample/.claude-work", isDefaultDir: false, workFolder: "/tmp/sample-work", model: "haiku").arguments)
        ck("the chat's claude is keyed on whether it is on the key, never on the key's text",
           QuickChatCommand.processKey(claude: "c", configDir: "d", workFolder: "w", account: "a", web: false, instructions: "")
           != QuickChatCommand.processKey(claude: "c", configDir: "d", workFolder: "w", account: "a", web: false, instructions: "", onKey: true)
           && !QuickChatCommand.processKey(claude: "c", configDir: "d", workFolder: "w", account: "a", web: false, instructions: "", onKey: true).contains("SAMPLE"))
        ck("the history sent along says what was said, in order, and ends with the new message",
           { let p = QuickChatHistory.parts(earlier: [([.text("Q1")], "A1"), ([.text("Q2")], "A2")], then: [.text("Q3")])
             let all = p.compactMap { if case .text(let t) = $0 { return t }; return nil }.joined()
             guard let a = all.range(of: "Q1"), let b = all.range(of: "A1"), let c = all.range(of: "Q2"), let d = all.range(of: "A2"), let e = all.range(of: "Q3") else { return false }
             return a.lowerBound < b.lowerBound && b.lowerBound < c.lowerBound && c.lowerBound < d.lowerBound && d.lowerBound < e.lowerBound && p.last == .text("Q3") }())
    }

    // ── a run on the key against the stand-in `claude` ──
    do {
        let conf = (work as NSString).deletingLastPathComponent + "/stub.conf"
        func keyRun(_ keymode: String, key: String?, send: [String]) -> (recorded: String, events: [QuickChatEvent]) {
            try? FileManager.default.createDirectory(atPath: work, withIntermediateDirectories: true)
            try? "mode=ok\nkeymode=\(keymode)\naccount=alex@example.com\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
            for ext in ["", ".ctl", ".in"] { try? FileManager.default.removeItem(atPath: argsFile + ext) }
            var command = QuickChatCommand(claude: stub, configDir: "/Users/sample/.claude-work", isDefaultDir: false, workFolder: work, model: "haiku")
            command.apiKey = key
            let p = QuickChatProcess(command)
            var events: [QuickChatEvent] = []
            p.onEvent = { events.append($0) }
            do { try p.start() } catch { ck("a run starts", false, error); return ("", []) }
            wait(3) { events.contains { if case .started = $0 { return true }; return false } }
            p.initialize()
            wait(3) { events.contains { if case .models = $0 { return true }; return false } }
            for (i, s) in send.enumerated() {
                _ = p.send(s)
                wait(6) { done(events) == i + 1 }
            }
            let recorded = (try? String(contentsOfFile: argsFile, encoding: .utf8)) ?? ""
            p.stop()
            return (recorded, events)
        }
        // the key reaches the process, and only a run that is on it
        let on = keyRun("ok", key: sample, send: ["one", "two"])
        ck("on the key: the process has the key", on.recorded.contains("ENV KEY=\(sample)"))
        ck("on the key: it reports no account, and still answers", on.events.contains { if case .models(_, let who) = $0 { return who.isEmpty }; return false } && done(on.events) == 2,
           on.events)
        let offModels = keyRun("ok", key: nil, send: [])
        ck("not on the key: it reports the folder's account", offModels.events.contains { if case .models(_, let who) = $0 { return !who.isEmpty }; return false }, offModels.events)
        let costs = on.events.compactMap { e -> Double? in if case .cost(let t) = e { return t }; return nil }
        ck("on the key: each answer tells the process's total cost so far", costs == [0.0125, 0.025], costs)
        ck("on the key: the cost comes before the answer's end", {
            guard let c = on.events.firstIndex(where: { if case .cost = $0 { return true }; return false }),
                  let d = on.events.firstIndex(where: { if case .done = $0 { return true }; return false }) else { return false }
            return c < d }())
        let off = keyRun("ok", key: nil, send: ["one"])
        ck("not on the key: the process has none", off.recorded.contains("ENV KEY=<unset>") && !off.recorded.contains("SAMPLEONLY"))
        ck("not on the key: the answer carries no cost", !off.events.contains { if case .cost = $0 { return true }; return false } && done(off.events) == 1)
        let args = on.recorded.split(separator: "\n").filter { $0.hasPrefix("ARG ") }.joined(separator: "\n")
        ck("on the key: no argument holds it", !args.contains("SAMPLEONLY"))
        // the refusals of a key are told in Claude Code's own words and fields
        let bad = keyRun("invalid", key: sample, send: ["one"])
        ck("a key Claude Code doesn't accept: its refusal reads as a key's",
           bad.events.contains { if case .message(_, _, let err) = $0 { return err == "authentication_failed" }; return false }
           && bad.events.contains { if case .done(let isError, let t, _, _) = $0 { return isError && QuickChatParse.isKeyProblem(error: nil, text: t) }; return false }, bad.events)
        let billing = keyRun("billing", key: sample, send: ["one"])
        ck("a key with no credit left: its refusal reads as a key's",
           billing.events.contains { if case .message(_, _, let err) = $0 { return QuickChatParse.isKeyProblem(error: err, text: "") }; return false }, billing.events)
    }
}
