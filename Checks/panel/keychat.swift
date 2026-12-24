// The API key in a chat (Sources/Chat.swift, APIKey.swift): each "Use it" setting at a turn where the plan's limit is full
// (Never, When the plan's limit is full, Always, and no key at all), the chat's history going along to the run on the key, the
// notes, the tag's state and the footer, the cost counted per month, a key Claude Code refuses, and what the profile and the menu
// say. Every chat runs on the stand-in `claude` (Checks/stub-claude, mode limit2: one answer, then the plan's refusal; the run on
// the key follows keymode) with the in-memory store of a sample, made-up key: nothing is in the Keychain, no real call is made.
//   (called from Checks/panel/main.swift, after the send queue's checks; the file isn't named apikey.swift because, on a
//   case-insensitive disk, swiftc's object for it would replace the one of Sources/APIKey.swift)

import AppKit
import Foundation
import ProfileCore
@testable import quick_ui
import SwiftUI

@MainActor func apiKeyChatChecks() {
    let passedBefore = passed, failedBefore = failed
    func ck(_ name: String, _ ok: Bool, _ got: @autoclosure () -> String = "") { check("api key chat: " + name, ok, got()) }
    let sample = "sk-ant-api03-SAMPLEONLYnotarealkeyDONOTUSE0123abcd"

    /// A chat on the stand-in with a key of its own store and a "Use it" setting; the key's run follows `keymode`.
    func chat(_ name: String, use: APIKeyUse, key: Bool = true, mode: String = "limit2", keymode: String = "ok", extra: String = "") -> (c: ImageFixChat, keys: APIKeys) {
        let c = imageFixChat(name, conf: "keymode=\(keymode)\n\(extra)", mode: mode)
        let keys = APIKeys(store: MemoryAPIKeyStore())
        if key { keys.add(sample, profile: name) }
        c.m.keys = keys
        c.m.keyUse = { _ in use }
        return (c, keys)
    }
    func ask(_ c: ImageFixChat, _ q: String, until: () -> Bool) {
        c.m.field = q; c.m.send()
        spinUntil(40, until)
    }
    func settled(_ m: QuickChatModel, _ n: Int) -> () -> Bool { { m.turns.count == n && m.turns.allSatisfy { !$0.busy } } }
    func recorded(_ c: ImageFixChat) -> String { (try? String(contentsOfFile: c.argsFile, encoding: .utf8)) ?? "" }
    func count(_ s: String, _ of: String) -> Int { s.components(separatedBy: of).count - 1 }
    func cleanup(_ x: (c: ImageFixChat, keys: APIKeys)...) { for y in x { y.c.m.shutdown(); try? FileManager.default.removeItem(at: y.c.dir) } }
    let dec = Date()

    // ── the card's paste field: Add key opens it, a key that appears closes it for good ──
    do {
        var f = QCAPIKeyFieldState()
        let none = QCAPIKeyValue(profile: "Main", mask: nil), keyed = QCAPIKeyValue(profile: "Main", mask: "sk-ant-…4f2a")
        ck("card: with no key the paste field starts closed (the compact row)", !f.shows(none))
        f.opened = true
        ck("…Add key opens it in place", f.shows(none))
        f.keyChanged(hasKey: false)
        ck("…and a card that still has no key keeps it open", f.shows(none))
        f.keyChanged(hasKey: true)
        ck("…a key that appears closes it, and shows no field with a key", !f.opened && !f.shows(keyed))
        ck("…so after Remove the card is the compact row again, not the open field", !f.shows(none))
        ck("…a refused paste (its remark) keeps the field open", QCAPIKeyFieldState().shows(QCAPIKeyValue(profile: "Main", mask: nil, problem: "x")))
    }

    // ── When the plan's limit is full (the default): the chat goes on with the key, history kept ──
    do {
        let (c, keys) = chat("key-full", use: .whenFull), m = c.m
        ask(c, "first question", until: settled(m, 1))
        check("api key chat: (set-up) the first answer is the plan's", m.turns.count == 1 && m.turns[0].phase == .done && !m.turns[0].onKey && !m.onKey, "\(m.turns.map(\.phase))")
        ck("a chat on the plan: no key in its process, no tag, no note", recorded(c).contains("ENV KEY=<unset>") && !recorded(c).contains("SAMPLEONLY") && m.turns[0].keyNote == nil)
        let firstPID = c.pid
        ask(c, "second question", until: settled(m, 2))
        ck("the plan's refusal goes on with the key instead of the stop", m.turns.count == 2 && m.turns[1].phase == .done && m.turns[1].problem == nil,
           "\(m.turns.map(\.phase)) \(String(describing: m.turns.last?.problem))")
        ck("…the chat is on the key, the turn says so, the first turn is as it was", m.onKey && m.turns[1].onKey && !m.turns[0].onKey && m.turns[0].answer == "Answer 1")
        ck("…with one quiet note under that question, the full window in its words", {
            guard let n = m.turns[1].keyNote else { return false }
            return !n.above && n.text.hasPrefix("Your plan's") && n.text.hasSuffix("is full. This chat goes on with the API key.") }(), "\(String(describing: m.turns[1].keyNote))")
        ck("…the question was asked again, on the key (the refused one left no answer)", m.turns[1].answer == "Answer 1" && m.turns[1].question == "second question", m.turns[1].answer)
        let r = recorded(c)
        // (the stand-in's record is its latest process's: the first one's, with no key, was checked above)
        ck("…the key is in the new process, a different one from the plan's", count(r, "ENV KEY=\(sample)") == 1 && count(r, "ENV KEY=<unset>") == 0 && c.pid != firstPID, r)
        ck("…and nowhere in the arguments", !r.split(separator: "\n").filter { $0.hasPrefix("ARG ") }.joined().contains("SAMPLEONLY"))
        ck("the stand-in read three messages: the first, the refused one, and the one on the key", c.lines.count == 3, "\(c.lines.count)")
        let sent = c.lines.last ?? ""
        ck("…the one on the key holds the chat so far (both of its parts, in order) and the new question",
           sent.contains("first question") && sent.contains("Answer 1") && sent.contains("second question")
           && (sent.range(of: "first question")?.lowerBound ?? sent.endIndex) < (sent.range(of: "second question")?.lowerBound ?? sent.startIndex), sent)
        ck("…and says it is the same chat", sent.contains("This chat moved to another run"))
        ck("the cost the key's run reported is counted for this month", abs(keys.spent("key-full", now: dec) - 0.0125) < 1e-9, "\(keys.spent("key-full", now: dec))")
        ck("the key was seen to work", keys.status("key-full") == .works)
        ck("the footer's ingredients: only the key's turn says it is on the key", m.turns[1].onKey && !m.turns[0].onKey)
        let pid = c.pid
        ask(c, "third question", until: settled(m, 3))
        ck("the chat stays on the key until it ends: the same process answers, with no new note", m.turns[2].phase == .done && m.turns[2].onKey && m.turns[2].keyNote == nil
           && c.pid == pid && count(recorded(c), "ENV KEY=\(sample)") == 1, "\(m.turns.map(\.phase))")
        ck("…and its cost is added to the month's", abs(keys.spent("key-full", now: dec) - 0.025) < 1e-9, "\(keys.spent("key-full", now: dec))")
        let mem = keys.store as? MemoryAPIKeyStore
        ck("the key was read once, for the run that started on it, off the main thread; the message that went on in that run read nothing",
           mem?.calls.filter { $0.0 == "read" }.count == 1 && mem?.readThreads.allSatisfy { !$0 } == true, "\(String(describing: mem?.calls)) \(String(describing: mem?.readThreads))")
        ck("…and the third message carries only itself (the process has the history)", !(c.lines.last ?? "").contains("This chat moved"))
        ck("no part of what the chat shows holds the key", !"\(m.turns)".contains("SAMPLEONLY") && !"\(m.turns)".contains("sk-ant"))
        m.newChat()
        ck("a new chat is back on the plan: nothing is on the key until its first message says", !m.onKey && m.turns.isEmpty)
        // the plan is still known to be full: the new chat's first message goes on the key from its start, with no history, and says why
        ask(c, "fresh question", until: settled(m, 1))
        ck("…while the plan is known to be full, its first message runs on the key, with no earlier turns sent along and its note",
           m.turns[0].phase == .done && m.turns[0].onKey && m.turns[0].keyNote?.text.hasSuffix("This chat goes on with the API key.") == true
           && !(c.lines.last ?? "").contains("This chat moved") && count(recorded(c), "ENV KEY=\(sample)") == 1, recorded(c))
        // once the plan has room again, a new chat is on the plan: no key in its process
        m.newChat()
        m.level = nil
        ask(c, "plan question", until: settled(m, 1))
        ck("…and with room on the plan, the next new chat's first message runs without the key", m.turns[0].phase == .done && !m.turns[0].onKey && m.turns[0].keyNote == nil
           && count(recorded(c), "ENV KEY=<unset>") == 1 && count(recorded(c), "ENV KEY=\(sample)") == 0, recorded(c))
        cleanup((c, keys))
    }

    // ── When full, with a free way on offered (Ask on …, Switch to …): the usual stop stays, with "Use the API key" beside ──
    for (name, withOffer, withSwitch) in [("key-free-ask", true, false), ("key-free-switch", false, true)] {
        let (c, keys) = chat(name, use: .whenFull), m = c.m
        let ask1 = QuickChatOffer(profileID: "other", name: "Work", used: 20)
        let sw = QuickChatSwitchOffer(key: AccountKey(account: "u2"), email: "ultra-2@example.com")
        m.offersNow = { _ in (withOffer ? ask1 : nil, withSwitch ? sw : nil) }
        ask(c, "first question", until: settled(m, 1))
        ask(c, "second question", until: { m.turns.count == 2 && m.turns[1].phase == .failed })
        ck("\(name): the plan's refusal stays the stop: not moved to the key by itself", m.turns[1].phase == .failed && m.turns[1].problem == .limitFull
           && !m.onKey && !recorded(c).contains("SAMPLEONLY") && c.lines.count == 2, "\(m.turns.map(\.phase)) \(m.onKey)")
        ck("…the free way is offered, with the key beside it", m.blocked && m.canUseKey && m.freeOption && (m.offer != nil) == withOffer && (m.switchOffer != nil) == withSwitch,
           "\(String(describing: m.offer)) \(String(describing: m.switchOffer))")
        // the controller's refresh brings the offers again: they are kept while the limit is full, though the key could take it
        m.update(target: m.target, level: m.level, offer: withOffer ? ask1 : nil, switchOffer: withSwitch ? sw : nil)
        ck("…and a refresh keeps the offers", m.freeOption && m.blocked)
        m.useKeyForRefusedTurn()
        spinUntil(40, settled(m, 2))
        ck("…\"Use the API key\" still moves the chat onto the key", m.turns[1].phase == .done && m.turns[1].onKey && m.onKey && count(recorded(c), "ENV KEY=\(sample)") == 1)
        cleanup((c, keys))
    }

    // ── the offer goes away while the plan is still full: the stop stays (no Retry that would run on the key unasked) ──
    do {
        let (c, keys) = chat("key-free-gone", use: .whenFull), m = c.m
        let ask1 = QuickChatOffer(profileID: "other", name: "Work", used: 20)
        m.offersNow = { _ in (ask1, nil) }
        ask(c, "first question", until: settled(m, 1))
        ask(c, "second question", until: { m.turns.count == 2 && m.turns[1].phase == .failed })
        ck("(set-up) the offered profile gives the stop its Ask on …", m.shownProblem(m.turns[1]) == .limitFull && m.freeOption && !m.retryAfterLimit(m.turns[1]))
        m.update(target: m.target, level: m.level, offer: nil, switchOffer: nil)          // the offered profile filled up too
        ck("the offer gone while this plan is still full: the stop stays, with the key to choose", m.shownProblem(m.turns[1]) == .limitFull
           && !m.retryAfterLimit(m.turns[1]) && m.canUseKey && !m.freeOption)
        ck("…and nothing ran on the key by itself", !m.onKey && !recorded(c).contains("SAMPLEONLY") && c.lines.count == 2)
        m.useKeyForRefusedTurn()
        spinUntil(40, settled(m, 2))
        ck("…\"Use the API key\" is the user's choice then", m.turns[1].phase == .done && m.turns[1].onKey && count(recorded(c), "ENV KEY=\(sample)") == 1)
        cleanup((c, keys))
        // the plan having room again is still Retry (the refused question asks the plan again)
        let (d, dkeys) = chat("key-free-room", use: .whenFull, key: false), dm = d.m
        ask(d, "first question", until: settled(dm, 1))
        ask(d, "second question", until: { dm.turns.count == 2 && dm.turns[1].phase == .failed })
        ck("(set-up) no key: the stop shows while the plan is full", dm.shownProblem(dm.turns[1]) == .limitFull)
        dm.level = nil
        ck("…and with room again the refused turn offers Retry and the stop is gone", dm.shownProblem(dm.turns[1]) == nil && dm.retryAfterLimit(dm.turns[1]))
        cleanup((d, dkeys))
    }

    // ── a Switch to … that the switch's own notice hides is no free way on: the chat goes on with the key ──
    do {
        let (c, keys) = chat("key-free-hidden", use: .whenFull), m = c.m
        let sw = QuickChatSwitchOffer(key: AccountKey(account: "u2"), email: "ultra-2@example.com")
        m.offersNow = { _ in (nil, sw) }
        m.switchNotice = .waiting(wanted: "ultra-2@example.com")          // its sign-in is open: the stop draws no Switch to …
        ask(c, "first question", until: settled(m, 1))
        ask(c, "second question", until: settled(m, 2))
        ck("the offer hidden by a switch notice doesn't hold the chat back: the refusal goes on with the key",
           m.turns[1].phase == .done && m.turns[1].onKey && m.onKey && !m.freeOption, "\(m.turns.map(\.phase)) \(m.onKey) \(m.freeOption)")
        m.switchNotice = nil
        m.switchOffer = sw
        ck("…and without the notice the same offer counts", m.freeOption)
        cleanup((c, keys))
    }

    // ── Never: the stop stays, with one more small link that moves this one chat onto the key ──
    do {
        let (c, keys) = chat("key-never", use: .never), m = c.m
        ask(c, "first question", until: settled(m, 1))
        ask(c, "second question", until: { m.turns.count == 2 && m.turns[1].phase == .failed })
        ck("the plan's refusal stops the chat as it always did", m.turns[1].phase == .failed && m.turns[1].problem == .limitFull && !m.onKey, "\(String(describing: m.turns[1].problem))")
        ck("…no run used the key", !recorded(c).contains("SAMPLEONLY") && c.lines.count == 2)
        ck("…the account is held back, and the key is offered for this chat", m.blocked && m.canUseKey)
        m.useKeyForRefusedTurn()
        spinUntil(40, settled(m, 2))
        ck("\"Use the API key\" moves this chat onto the key: the refused question is asked again there, history kept",
           m.turns.count == 2 && m.turns[1].phase == .done && m.turns[1].onKey && m.onKey && (c.lines.last ?? "").contains("first question")
           && (c.lines.last ?? "").contains("Answer 1") && count(recorded(c), "ENV KEY=\(sample)") == 1, "\(m.turns.map(\.phase)) \(c.lines.count)")
        ck("…with its note, and the chat no longer held back", m.turns[1].keyNote?.text.hasSuffix("This chat goes on with the API key.") == true && !m.blocked && !m.canUseKey)
        ck("…and the cost is counted", abs(keys.spent("key-never", now: dec) - 0.0125) < 1e-9)
        cleanup((c, keys))
    }

    // ── a chat with one message so far moves onto the key: it keeps its own instructions, not Settings' of now ──
    do {
        let (c, keys) = chat("key-oneturn", use: .whenFull, mode: "limit", extra: "delay=1.5\n"), m = c.m
        var s = QuickChatSettings(); s.instructions = "CHATOWNWORDS answer in rhymes."
        m.defaults = { s }
        m.newChat()
        m.field = "only question"; m.send()
        spinUntil(20) { !c.pid.isEmpty }                                  // the chat's `claude` has started with its own instructions
        s.instructions = "SETTINGSNEWWORDS answer in haiku."          // Settings change while the chat is open, before the refusal
        spinUntil(40, settled(m, 1))
        let r = recorded(c)
        ck("a one-message chat whose plan answer was refused goes on with the key, in a new process",
           m.turns.count == 1 && m.turns[0].phase == .done && m.turns[0].onKey && m.onKey && count(r, "ENV KEY=\(sample)") == 1, "\(m.turns.map(\.phase)) \(r)")
        ck("…with the chat's own instructions, not the ones Settings has now", r.contains("CHATOWNWORDS") && !r.contains("SETTINGSNEWWORDS"), r)
        ck("…and its instructions are still the chat's", m.instructions == "CHATOWNWORDS answer in rhymes.", m.instructions)
        cleanup((c, keys))
    }

    // ── "Use the API key" on a chat that has ended: it isn't lost, the new chat is on the key ──
    do {
        let (c, keys) = chat("key-ended", use: .never), m = c.m
        ask(c, "first question", until: settled(m, 1))
        ask(c, "second question", until: { m.turns.count == 2 && m.turns[1].phase == .failed })
        m.ended = .closed
        ck("(set-up) the refused chat has ended, the key is offered", m.ended != nil && m.turns[1].problem == .limitFull && m.canUseKey)
        m.useKeyForRefusedTurn()
        spinUntil(40, settled(m, 1))
        ck("\"Use the API key\" on an ended chat: the refused question is asked in a new chat, on the key",
           m.ended == nil && m.turns.count == 1 && m.turns[0].question == "second question" && m.turns[0].phase == .done && m.turns[0].onKey && m.onKey
           && count(recorded(c), "ENV KEY=\(sample)") == 1, "\(m.turns.map(\.phase)) \(m.onKey) \(recorded(c))")
        ck("…with nothing of the old chat carried over, and its note", !(c.lines.last ?? "").contains("first question")
           && m.turns[0].keyNote?.text.hasSuffix("This chat goes on with the API key.") == true)
        cleanup((c, keys))
        // …and an ended chat with nothing refused: the next message goes on the key
        let (d, dkeys) = chat("key-ended-idle", use: .never, mode: "ok"), dm = d.m
        ask(d, "first question", until: settled(dm, 1))
        dm.ended = .idle
        dm.useKeyForRefusedTurn()
        ask(d, "after the end", until: { dm.turns.count == 1 && dm.turns.allSatisfy { !$0.busy } })
        ck("an ended chat with nothing refused: the choice holds for the next message, a new chat on the key",
           dm.ended == nil && dm.turns.count == 1 && dm.turns[0].question == "after the end" && dm.turns[0].onKey && dm.turns[0].phase == .done
           && count(recorded(d), "ENV KEY=\(sample)") == 1, "\(dm.turns.map(\.phase)) \(dm.onKey) \(recorded(d))")
        cleanup((d, dkeys))
    }

    // ── no key: nothing changes ──
    do {
        let (c, keys) = chat("key-none", use: .whenFull, key: false), m = c.m
        ask(c, "first question", until: settled(m, 1))
        ask(c, "second question", until: { m.turns.count == 2 && m.turns[1].phase == .failed })
        ck("with no key the full plan stops the chat as before", m.turns[1].problem == .limitFull && !m.onKey && m.blocked && !m.canUseKey && !recorded(c).contains("SAMPLEONLY"))
        ck("…and no turn carries a key mark", m.turns.allSatisfy { !$0.onKey && $0.keyNote == nil })
        cleanup((c, keys))
    }

    // ── Always: every chat on the key from its first message, a tag and one note at the start ──
    do {
        let (c, keys) = chat("key-always", use: .always, mode: "ok"), m = c.m
        ask(c, "first question", until: settled(m, 1))
        ck("the first message runs on the key", m.turns[0].phase == .done && m.turns[0].onKey && m.onKey && count(recorded(c), "ENV KEY=\(sample)") == 1 && count(recorded(c), "ENV KEY=<unset>") == 0,
           recorded(c))
        ck("…with the one note above it, in the chat's own words and the profile's name", m.turns[0].keyNote == QuickChatKeyNote(text: "This chat runs on the API key, as set for Main in Settings.", above: true),
           "\(String(describing: m.turns[0].keyNote))")
        ck("…its first message carries no history", !(c.lines.first ?? "").contains("This chat moved"))
        let pid = c.pid
        ask(c, "second question", until: settled(m, 2))
        ck("…and the next goes on in the same process, with no second note", m.turns[1].onKey && m.turns[1].keyNote == nil && c.pid == pid && count(recorded(c), "ENV KEY=\(sample)") == 1)
        ck("…and the second message didn't read the Keychain again", (keys.store as? MemoryAPIKeyStore)?.calls.filter { $0.0 == "read" }.count == 1)
        let ctl = (try? String(contentsOfFile: c.argsFile + ".ctl", encoding: .utf8)) ?? ""
        ck("…a run on the key is never asked for the plan's limits, at its start or after an answer", ctl.contains("CTRL initialize") && count(ctl, "CTRL get_usage") == 0, ctl)
        ck("…the cost of both is counted, as the process's total grows", abs(keys.spent("key-always", now: dec) - 0.025) < 1e-9, "\(keys.spent("key-always", now: dec))")
        cleanup((c, keys))
    }

    // ── a key replaced or removed in the middle of a chat: the old key's run is not used any more ──
    do {
        let (c, keys) = chat("key-replace", use: .always, mode: "ok"), m = c.m
        ask(c, "first question", until: settled(m, 1))
        let pid1 = c.pid
        ck("(set-up) the chat is on the first key", m.onKey && count(recorded(c), "ENV KEY=\(sample)") == 1 && m.turns[0].phase == .done)
        let newKey = "sk-ant-api03-REPLACEDSAMPLEnotarealkey00000wxyz"
        keys.add(newKey, profile: "key-replace")
        m.keysChanged()
        ask(c, "second question", until: settled(m, 2))
        ck("a replaced key: the next message runs on the new key, in a new process", m.turns[1].phase == .done && c.pid != pid1
           && count(recorded(c), "ENV KEY=\(newKey)") == 1 && !recorded(c).contains("SAMPLEONLY"), recorded(c))
        ck("…and the chat so far goes along to it, as it does when a chat moves onto the key",
           (c.lines.last ?? "").contains("This chat moved") && (c.lines.last ?? "").contains("first question") && (c.lines.last ?? "").contains("Answer 1"))
        ck("…its cost is the new run's, counted on the new key", abs(keys.spent("key-replace", now: dec) - 0.0125) < 1e-9, "\(keys.spent("key-replace", now: dec))")
        // removed: an idle key run goes, and the chat is on the plan again
        let pid2 = c.pid
        keys.remove(profile: "key-replace")
        m.keysChanged()
        ck("a removed key: the chat is off the key", !m.onKey && !m.canUseKey)
        ask(c, "third question", until: { m.turns.count == 3 && m.turns[2].phase != .waiting && m.turns[2].phase != .streaming })
        ck("…and its next message runs without it, in another process", c.pid != pid2 && count(recorded(c), "ENV KEY=<unset>") == 1 && !recorded(c).contains("REPLACEDSAMPLE"), recorded(c))
        cleanup((c, keys))
        // a run that is answering when the key is replaced: what it reports belongs to the old key and is dropped
        let (d, dkeys) = chat("key-replace-busy", use: .always, mode: "ok", keymode: "ok", extra: "answerdelay=1.5\n"), dm = d.m
        dm.field = "slow one"; dm.send()
        spinUntil(10) { dm.turns.count == 1 && dm.turns[0].busy && d.lines.count == 1 }
        ck("(set-up) the key run is answering", dm.turns.count == 1 && dm.turns[0].busy)
        dkeys.add("sk-ant-api03-REPLACEDSAMPLEnotarealkey00000wxyz", profile: "key-replace-busy")
        dm.keysChanged()
        spinUntil(40, settled(dm, 1))
        ck("a replaced key while a run answers: it finishes, and its spend and its being accepted are not put on the new key",
           dm.turns[0].phase == .done && dkeys.spent("key-replace-busy", now: dec) == 0 && dkeys.status("key-replace-busy") == .notChecked,
           "\(dm.turns[0].phase) \(dkeys.spent("key-replace-busy", now: dec)) \(dkeys.status("key-replace-busy"))")
        cleanup((d, dkeys))
        // a key removed while its run answers: once the answer is done that run is closed, so the removed key isn't left in a
        // running `claude`'s environment
        let (g, gkeys) = chat("key-remove-busy", use: .always, mode: "ok", keymode: "ok", extra: "answerdelay=1.5\n"), gm = g.m
        gm.field = "slow one"; gm.send()
        spinUntil(10) { gm.turns.count == 1 && gm.turns[0].busy && g.lines.count == 1 }
        let gpid = Int32(g.pid) ?? 0
        ck("(set-up) the key run is answering, and alive", gm.turns[0].busy && gpid > 0 && kill(gpid, 0) == 0)
        gkeys.remove(profile: "key-remove-busy")
        gm.keysChanged()
        spinUntil(40, settled(gm, 1))
        spinUntil(10) { kill(gpid, 0) != 0 }
        ck("a key removed while a run answers: the run finishes its answer and is closed after it (its environment held the key)",
           gm.turns[0].phase == .done && gpid > 0 && kill(gpid, 0) != 0 && !gm.onKey, "\(gm.turns[0].phase) \(gpid)")
        cleanup((g, gkeys))
        // …and an old run's refusal is not the new key's
        let (e, ekeys) = chat("key-replace-bad", use: .always, mode: "ok", keymode: "invalid", extra: "answerdelay=1.5\n"), em = e.m
        em.field = "slow one"; em.send()
        spinUntil(10) { em.turns.count == 1 && em.turns[0].busy && e.lines.count == 1 }
        ekeys.add("sk-ant-api03-REPLACEDSAMPLEnotarealkey00000wxyz", profile: "key-replace-bad")
        em.keysChanged()
        spinUntil(40) { em.turns.count == 1 && em.turns[0].phase == .failed }
        ck("a refusal from the old key's run leaves the new key's status alone", ekeys.status("key-replace-bad") == .notChecked && ekeys.has("key-replace-bad"),
           "\(ekeys.status("key-replace-bad"))")
        cleanup((e, ekeys))
    }

    // ── a key Claude Code doesn't accept: said plainly, the status says so, nothing about signing in ──
    do {
        let (c, keys) = chat("key-bad", use: .always, mode: "ok", keymode: "invalid"), m = c.m
        ask(c, "first question", until: { m.turns.count == 1 && m.turns[0].phase == .failed })
        let words = "The API key didn't work. Check it in Settings."
        ck("the turn stops with the key's own problem, in plain words", m.turns[0].problem == .keyFailed(text: words), "\(String(describing: m.turns[0].problem))")
        ck("…the key's status becomes \"didn't work\"", keys.status("key-bad") == .failed)
        ck("…it is no sign-in problem, and the chat is off the key until the user looks", {
            if case .notSignedIn? = m.turns[0].problem { return false }
            return !m.onKey }())
        ck("…nothing in the words is plumbing", !words.lowercased().contains("anthropic") && !words.contains("_"))
        keys.add("sk-ant-api03-REPLACEDSAMPLEnotarealkey00000wxyz", profile: "key-bad")
        ck("putting a new key in starts its status over", keys.status("key-bad") == .notChecked && keys.has("key-bad"))
        cleanup((c, keys))
        // credit used up: the same
        let (c2, keys2) = chat("key-credit", use: .always, mode: "ok", keymode: "billing"), m2 = c2.m
        ask(c2, "first question", until: { m2.turns.count == 1 && m2.turns[0].phase == .failed })
        ck("a key with no credit left is a key problem too", m2.turns[0].problem == .keyFailed(text: words) && keys2.status("key-credit") == .failed, "\(String(describing: m2.turns[0].problem))")
        cleanup((c2, keys2))
    }

    // ── a full plan whose key failed: the chat is stopped as usual, the key isn't tried again by itself ──
    do {
        let (c, keys) = chat("key-failed-full", use: .whenFull, keymode: "invalid"), m = c.m
        ask(c, "first question", until: settled(m, 1))
        ask(c, "second question", until: { m.turns.count == 2 && m.turns[1].phase == .failed })
        ck("the plan is full and the key is tried once: it fails and says so", {
            if case .keyFailed? = m.turns[1].problem { return true }; return false }(), "\(String(describing: m.turns[1].problem))")
        ck("…the key is marked, and the next message holds back with the plan's stop instead of trying it again",
           keys.status("key-failed-full") == .failed && m.blocked && !m.onKey)
        cleanup((c, keys))
    }

    // ── the profile's choice, and the settings page's card ──
    do {
        ck("a profile's choice is When the plan's limit is full unless set", Profile(id: "p", name: "P", folder: "/x").apiKeyUse == .whenFull)
        var p = Profile(id: "p", name: "P", folder: "/x"); p.apiKeyUse = .always
        let data = (try? JSONEncoder().encode(p)) ?? Data()
        ck("the choice is kept with the profile", (try? JSONDecoder().decode(Profile.self, from: data))?.apiKeyUse == .always)
        ck("a profile saved before keys existed reads as the default", (try? JSONDecoder().decode(Profile.self, from: Data(#"{"id":"p","name":"P","folder":"/x"}"#.utf8)))?.apiKeyUse == .whenFull)
        let keys = APIKeys(store: MemoryAPIKeyStore())
        let none = APIKeyWords.card(profile: p, keys: keys, problem: nil)
        ck("the card with no key has none to show", none.mask == nil && none.profile == "P" && none.use == .always && none.spent == "$0.00")
        keys.add(sample, profile: "p"); keys.addSpent(12.4, profile: "p"); keys.setStatus(.works, profile: "p")
        let some = APIKeyWords.card(profile: p, keys: keys, problem: nil)
        ck("the card with a key shows its stand-in, status, choice and the month's amount, never the key",
           some.mask == "sk-ant-…abcd" && some.status == .works && some.use == .always && some.spent == "$12.40" && !"\(some)".contains("SAMPLEONLY"), "\(some)")
        ck("a status's words", QCKeyStatus.notChecked.words == "Not checked yet · it's checked with the first chat that uses it" && QCKeyStatus.works.words == "Checked: works"
           && QCKeyStatus.failed.words == "The key didn't work")
    }

    print("  api key chats: \(passed - passedBefore) of \(passed + failed - passedBefore - failedBefore) checks passed")
}
