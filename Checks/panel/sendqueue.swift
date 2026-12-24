// The send queue (branch send-queue): Return always takes the field at once; while an answer runs, a limit holds the account
// or pictures are still being read, the message is queued (a bubble tagged Queued) and the model asks the queued ones one by
// one, oldest first, as the answers end. Models of their own on the stand-in `claude` (Checks/stub-claude), under build/ only;
// no panel, no mouse, no event posting, the pasteboard and the clipboard untouched.
//   (called from Checks/panel/main.swift)

import AppKit
import quick_ui

func sendQueueChecks() {
    let before = passed, failedBefore = failed
    let supportBefore = Set((try? FileManager.default.contentsOfDirectory(atPath: Files.folder.path)) ?? [])
    func lineIndex(_ c: ImageFixChat, _ text: String) -> Int? { c.lines.lastIndex { $0.contains("\(text)\"") } }
    func finished(_ m: QuickChatModel, _ n: Int) -> Bool { m.turns.count == n && m.turns.allSatisfy { !$0.busy } && m.queued.isEmpty }

    // ── send while an answer runs: the field is taken at once, the message is queued, FIFO after the answer ends ─────────
    do {
        let c = imageFixChat("sq-fifo"), m = c.m
        m.field = "one"; m.send()
        check("queue: idle, Return asks at once (a turn, nothing queued)", m.turns.count == 1 && m.turns[0].question == "one" && m.queued.isEmpty && m.busy && m.field.isEmpty)
        m.field = "two"; m.send()
        check("queue: Return while an answer runs clears the field at once and queues the message",
              m.field.isEmpty && m.turns.count == 1 && m.queued.map(\.question) == ["two"] && m.isWindow && m.working, "\(m.turns.count) \(m.queued.count) '\(m.field)'")
        m.field = "three"; m.submit(marked: false)
        check("queue: a second one (the Return key's own path) queues behind it", m.queued.map(\.question) == ["two", "three"] && m.field.isEmpty)
        m.field = ""
        check("queue: ↑ in the empty field brings the queued message back to read, the newest first", m.recallMessage(older: true) && m.field == "three", m.field)
        m.field = ""
        spinUntil(40) { finished(m, 3) }
        check("queue: FIFO, each one a normal turn after the answer before it, nothing queued after",
              m.turns.map(\.question) == ["one", "two", "three"] && m.turns.allSatisfy { $0.phase == .done } && m.queued.isEmpty && !m.working,
              "\(m.turns.map(\.question)) \(m.turns.map(\.phase)) \(m.queued.count)")
        let one = lineIndex(c, "one"), two = lineIndex(c, "two"), three = lineIndex(c, "three")
        check("queue: claude got the three messages once each, in order", c.lines.count == 3 && one == 0 && two == 1 && three == 2, "\(c.lines.count) \(String(describing: one)) \(String(describing: two)) \(String(describing: three)) \(c.lines.map { String($0.prefix(90)) })")
        check("queue: the answers are the stand-in's own, one each", m.turns.map(\.answer) == ["Answer 1", "Answer 2", "Answer 3"], "\(m.turns.map(\.answer))")
        m.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── ✕: the message is not asked; its text goes back into an empty field, else it is dropped ──────────────────────────
    do {
        let c = imageFixChat("sq-remove"), m = c.m
        m.field = "one"; m.send()
        m.field = "oops"; m.send()
        let id = m.queued[0].id
        m.removeQueued(id)
        check("remove: ✕ takes it out of the queue and puts its text back into the empty field", m.queued.isEmpty && m.field == "oops", "\(m.queued.count) '\(m.field)'")
        m.send()
        m.field = "draft"
        m.removeQueued(m.queued[0].id)
        check("remove: with a draft in the field, ✕ only drops it (the draft stays)", m.queued.isEmpty && m.field == "draft", "'\(m.field)'")
        spinUntil(40) { finished(m, 1) }
        spin(0.3)
        check("remove: claude got only the first message", c.lines.count == 1 && m.turns.map(\.question) == ["one"], "\(c.lines.count) \(m.turns.map(\.question))")
        m.removeQueued(UUID())
        m.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── ⌘N (a new chat) clears the queue: nothing is sent into a chat that was thrown away ───────────────────────────────
    do {
        let c = imageFixChat("sq-new"), m = c.m
        m.field = "one"; m.send()
        m.field = "two"; m.send()
        m.field = "kept?"
        check("new chat: one is queued", m.queued.count == 1)
        m.newChat()
        check("new chat: the queue is gone with the chat, the window is the bar", m.queued.isEmpty && m.turns.isEmpty && !m.isWindow && m.field.isEmpty && !m.working)
        spin(1.0)
        check("new chat: nothing queued was sent after it", m.turns.isEmpty && c.lines.count <= 1, "\(c.lines.count) \(m.turns.count)")
        // another profile keeps what was typed, the queued messages included (the new chat is on the new profile)
        m.field = "a"; m.send()
        m.field = "b"; m.send()
        m.newChat(keepField: true)
        check("new chat on another profile: the queued messages stay (what you typed stays)", m.queued.map(\.question) == ["b"] && m.turns.isEmpty)
        m.newChat()
        m.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── Stop: the queued message goes at once, as one typed right after Stop would ───────────────────────────────────────
    do {
        let c = imageFixChat("sq-stop", mode: "abort"), m = c.m
        m.field = "one"; m.send()
        spinUntil(30) { m.turns.first?.answer.isEmpty == false }
        m.field = "two"; m.send()
        check("stop: the second message is queued behind the running answer", m.queued.map(\.question) == ["two"] && m.turns.count == 1)
        m.stop()
        check("stop: the stopped answer is kept and the queued message is asked at once",
              m.turns.count == 2 && m.turns[0].phase == .stopped && m.turns[1].question == "two" && m.queued.isEmpty, "\(m.turns.map(\.phase)) \(m.queued.count)")
        spinUntil(40) { finished(m, 2) }
        check("stop: …and it is answered in the same chat", m.turns.count == 2 && m.turns[1].phase == .done && !m.turns[1].answer.isEmpty && m.ended == nil, "\(m.turns.map(\.phase)) \(String(describing: m.ended))")
        m.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── a crash: the crashed turn stays on screen and the queue waits behind the end note; only the user lets it go ────────
    do {
        let c = imageFixChat("sq-fail", mode: "crash"), m = c.m
        m.field = "A"; m.send()
        m.field = "B"; m.send()
        m.field = "C"; m.send()
        spinUntil(40) { m.ended != nil }
        spin(0.6)
        check("crash: the crashed turn is kept (not wiped), the end note is up, the queue waits behind it, nothing was drained",
              m.turns.map(\.question) == ["A"] && m.turns[0].phase == .failed && m.ended == .failed && m.queued.map(\.question) == ["B", "C"] && m.queueHeld && c.lines.count == 1,
              "\(m.turns.map(\.question)) \(String(describing: m.ended)) \(m.queued.count) \(m.queueHeld) \(c.lines.count)")
        // typing in the field leaves the dead chat (the turns go) but does not let the queue go; nor does reopening
        m.field = "x"
        check("crash: typing clears the dead chat but not the hold", m.ended == nil && m.turns.isEmpty && m.queued.count == 2 && m.queueHeld, "\(m.queued.count) \(m.queueHeld)")
        m.leaveEnded(); m.update(target: m.target, level: nil, offer: nil)
        spin(0.4)
        check("crash: a reopen and a refresh don't release it either", m.queued.count == 2 && m.queueHeld && c.lines.count == 1 && m.turns.isEmpty, "\(m.queued.count) \(c.lines.count)")
        // Return on an empty field lets it go: B is asked in a new chat; it crashes too, and C is held again (no drain)
        m.field = ""
        m.send()
        check("crash: Return on an empty field releases it: the next message is asked (a turn)", m.turns.map(\.question) == ["B"] && m.queued.map(\.question) == ["C"], "\(m.turns.map(\.question)) \(m.queued.count)")
        spinUntil(40) { m.ended != nil }
        spin(0.6)
        check("crash loop: B crashed as well, C waits again, the loop does not drain the queue",
              m.turns.map(\.question) == ["B"] && m.turns[0].phase == .failed && m.queued.map(\.question) == ["C"] && m.queueHeld && c.lines.count == 2,
              "\(m.turns.map(\.question)) \(m.queued.count) \(m.queueHeld) \(c.lines.count)")
        m.newChat(); m.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── a failure the next message would meet again (not signed in) holds the queue: nothing is lost, Retry moves on ──────
    do {
        let c = imageFixChat("sq-hold", mode: "auth"), m = c.m
        m.field = "one"; m.send()
        m.field = "two"; m.send()
        spinUntil(40) { m.turns.first?.phase == .failed }
        spin(0.5)
        check("held: after a not-signed-in failure the queued message waits, it is not thrown at the same wall",
              m.turns.map(\.question) == ["one"] && m.queued.map(\.question) == ["two"] && c.lines.count == 1 && m.queueHeld, "\(m.turns.map(\.question)) \(m.queued.count) \(c.lines.count)")
        m.newChat(); m.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── the chat moves with messages queued: they wait for a Return, nothing is asked and then dropped ────────────────────
    do {
        let c = imageFixChat("sq-move"), m = c.m
        let tg = m.target!
        let now = Date()
        var full = QuickChatLevel(); full.fiveHour = 100; full.fiveHourResets = now.addingTimeInterval(3600); full.week = 40
        // switch to a standby account (QuickChat.switched): the queue is held while the account lands, then
        // continueSwitched starts the new chat and lets A, B go, in order, each asked once
        m.level = full
        m.field = "A"; m.send()
        m.field = "B"; m.send()
        m.holdQueue()
        m.forgetAccount()
        m.target = tg
        m.update(target: tg, level: nil, offer: nil)          // refresh() on the new account: the limit is gone, nothing may go by itself
        spin(0.3)
        check("switch: with the account landed and the limit gone, A and B still wait (nothing asked, nothing dropped)", m.turns.isEmpty && m.queued.map(\.question) == ["A", "B"] && c.lines.isEmpty && m.queueHeld, "\(m.turns.count) \(m.queued.count) \(c.lines.count)")
        m.continueSwitched(note: QCWords("Main is on b@example.com now."))
        check("switch: continueSwitched lets them go: A is asked on the new chat, B waits its turn", m.turns.map(\.question) == ["A"] && m.queued.map(\.question) == ["B"] && !m.queueHeld && m.accountNote != nil, "\(m.turns.map(\.question)) \(m.queued.count)")
        spinUntil(40) { finished(m, 2) }
        check("switch: A, then B, one line each, in order", m.turns.map(\.question) == ["A", "B"] && c.lines.count == 2 && lineIndex(c, "A") == 0 && lineIndex(c, "B") == 1, "\(m.turns.map(\.question)) \(c.lines.count)")
        m.newChat()

        // Ask on …: the refused question Q goes first, then A, B (Q, A, B); the move to the other profile asks nothing itself
        m.level = full
        var refused = QuickChatTurn(question: "Q"); refused.phase = .failed; refused.problem = .limitFull
        m.turns = [refused]
        m.field = "A"; m.send()
        m.field = "B"; m.send()
        m.offer = QuickChatOffer(profileID: "other", name: "Other", used: nil)
        // the controller's move(to:): a new chat that keeps what was typed, the other profile's target, a refresh
        m.pickProfile = { [unowned m] _ in
            m.newChat(keepField: true); m.forgetAccount(); m.target = tg
            m.update(target: tg, level: nil, offer: nil)
        }
        m.askOnOffer()
        check("ask on: Q is asked first, A and B queued behind it", m.turns.map(\.question) == ["Q"] && m.queued.map(\.question) == ["A", "B"], "\(m.turns.map(\.question)) \(m.queued.map(\.question))")
        spinUntil(40) { finished(m, 3) }
        check("ask on: order Q, A, B, once each", m.turns.map(\.question) == ["Q", "A", "B"] && c.lines.count == 5 && lineIndex(c, "Q") == 2 && lineIndex(c, "A") == 3 && lineIndex(c, "B") == 4, "\(m.turns.map(\.question)) \(c.lines.count)")
        m.pickProfile = { _ in }
        m.newChat()

        // the profile removed: the queue waits, a refresh on the default profile sends nothing, a Return does
        let before = c.lines.count
        m.level = full
        m.field = "R"; m.send()
        m.profileRemoved()
        check("profile removed: the queued message is kept, held, with no target", m.target == nil && m.queued.map(\.question) == ["R"] && m.queueHeld)
        m.send()          // Return on an empty field with no profile: the hold is not lifted, the bar says why
        check("profile removed: a Return on an empty field with no profile keeps the hold and says no profile", m.queueHeld && m.queued.count == 1 && m.barProblem == .noProfile && m.turns.isEmpty, "\(m.queueHeld) \(String(describing: m.barProblem))")
        m.target = tg
        m.update(target: tg, level: nil, offer: nil)          // open() on the default profile
        spin(0.3)
        check("profile removed: the default profile coming back sends nothing on its own, also after that Return", m.turns.isEmpty && m.queued.count == 1 && c.lines.count == before, "\(m.turns.count) \(c.lines.count - before)")
        m.send()
        check("profile removed: a Return asks it", m.turns.map(\.question) == ["R"] && m.queued.isEmpty)
        spinUntil(40) { finished(m, 1) }
        m.newChat()

        // the folder or account changed under a queue: the note first, the queue held until a Return
        m.level = full
        m.field = "S"; m.send()
        m.accountChanged(to: tg)
        m.update(target: tg, level: nil, offer: nil)
        spin(0.3)
        check("account changed: the note is there, the queue is held, nothing was sent", m.accountNote != nil && m.queued.map(\.question) == ["S"] && m.queueHeld && m.turns.isEmpty && c.lines.count == before + 1, "\(m.queued.count) \(c.lines.count - before)")
        m.send()
        check("account changed: a Return lets it go", m.turns.map(\.question) == ["S"], "\(m.turns.map(\.question))")
        spinUntil(40) { finished(m, 1) }

        // a new chat on another profile (the picker) holds it too, and a dispatched turn that never reached claude returns to the queue
        m.newChat()
        let resolve = m.resolveClaude
        m.resolveClaude = { _ in }          // claude is still being looked for: the message is a turn but was never written
        m.field = "T"; m.send()
        check("move: T was asked (a turn, not yet written to claude)", m.turns.map(\.question) == ["T"] && m.busy && m.queued.isEmpty)
        m.newChat(keepField: true)
        check("move: a message dispatched but not yet written goes back to the front of the queue, held", m.turns.isEmpty && m.queued.map(\.question) == ["T"] && m.queueHeld, "\(m.turns.count) \(m.queued.count)")
        m.resolveClaude = resolve
        m.newChat()
        m.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── a follow-up with a full limit queues as Return does ────────────────────────────────────────────────────────────
    do {
        let c = imageFixChat("sq-follow-limit"), m = c.m
        var done = QuickChatTurn(question: "q", answer: "a", model: "Haiku 5.5"); done.phase = .done
        m.turns = [done]
        var full = QuickChatLevel(); full.fiveHour = 100; full.fiveHourResets = Date().addingTimeInterval(3600); full.week = 40
        m.level = full
        check("follow-up: with a full limit it is queued, as Return queues (not refused)", m.followUp("> x\n\nShorter.") && m.queued.count == 1 && c.lines.isEmpty, "\(m.queued.count)")
        m.newChat(); m.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── a full limit: queued messages stay queued (the held-back note is the chat's own), and go when the limit lets them ──
    do {
        let c = imageFixChat("sq-limit"), m = c.m
        let now = Date()
        var full = QuickChatLevel(); full.fiveHour = 100; full.fiveHourResets = now.addingTimeInterval(3600); full.week = 40
        m.level = full
        check("limit: the level holds the account back", m.blocked)
        m.field = "held"; m.send()
        check("limit: Return queues the message anyway (field cleared, a window with the message, nothing asked)",
              m.field.isEmpty && m.queued.map(\.question) == ["held"] && m.turns.isEmpty && m.isWindow && c.lines.isEmpty, "\(m.queued.count) \(m.turns.count)")
        m.update(target: m.target, level: full, offer: nil)
        spin(0.3)
        check("limit: still queued after a refresh that finds it full", m.queued.count == 1 && m.turns.isEmpty && c.lines.isEmpty)
        var room = full; room.fiveHour = 30
        m.update(target: m.target, level: room, offer: nil)
        check("limit: it goes as soon as the level shows room (a turn now)", m.queued.isEmpty && m.turns.map(\.question) == ["held"], "\(m.queued.count) \(m.turns.count)")
        spinUntil(40) { finished(m, 1) }
        check("limit: …and is answered", m.turns[0].phase == .done && c.lines.count == 1, "\(m.turns.map(\.phase)) \(c.lines.count)")
        m.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── a follow-up (Explain, Shorter) while an answer runs queues too; the field's draft is left alone ───────────────────
    do {
        let c = imageFixChat("sq-follow"), m = c.m
        m.field = "one"; m.send()
        m.field = "my draft"
        let accepted = m.followUp("> x\n\nExplain this.")
        check("follow-up: while an answer runs it is accepted and queued, the draft stays", accepted && m.queued.map(\.question) == ["> x\n\nExplain this."] && m.turns.count == 1 && m.field == "my draft")
        spinUntil(40) { finished(m, 2) }
        check("follow-up: it is asked after the answer, as a message of its own", m.turns.map(\.question) == ["one", "> x\n\nExplain this."] && m.turns.allSatisfy { $0.phase == .done } && m.field == "my draft", "\(m.turns.map(\.phase)) '\(m.field)'")
        m.field = ""
        m.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── pictures still being read while an answer runs: accepted at once; it goes when they are in AND it is its turn ──────
    do {
        let slow = noisyPNG(3000, 3000)
        // an answer that doesn't end (the stand-in's `slow`): the pictures are in long before it is this message's turn
        let c = imageFixChat("sq-img-busy", mode: "slow"), m = c.m
        m.field = "one"; m.send()
        spinUntil(30) { m.turns.first?.answer.isEmpty == false }
        m.field = "with picture"
        m.attach(QCImages.Found(sources: [.data(slow)]))
        m.send()
        check("pictures: Return while busy and while a picture is read takes the message at once (field and tile gone)",
              m.field.isEmpty && m.preparing == 0 && m.images.isEmpty && m.queued.count == 1 && !m.queued[0].isReady, "\(m.queued.count) \(m.preparing)")
        spinUntil(30) { m.queued.first?.isReady == true }
        check("pictures: the picture lands in the queued message (not in the field), and it still waits for its turn",
              m.queued.count == 1 && m.queued[0].isReady && m.queued[0].images.count == 1 && m.images.isEmpty && m.turns.count == 1 && c.lines.count == 1,
              "\(m.queued.count) \(m.queued.first?.images.count ?? -1) \(m.images.count) \(m.turns.count) \(c.lines.count)")
        m.newChat(); m.shutdown(); try? FileManager.default.removeItem(at: c.dir)

        // an answer that ends first: the message waits for its picture and then goes, with it
        let d = imageFixChat("sq-img-ready"), n = d.m
        n.field = "one"; n.send()
        n.field = "two"
        n.attach(QCImages.Found(sources: [.data(slow)]))
        n.send()
        check("pictures: …also when the answer ends before the picture is in", n.queued.count == 1 && n.field.isEmpty)
        spinUntil(60) { finished(n, 2) }
        check("pictures: …it is asked with the picture once both are true, in order",
              n.turns.map(\.question) == ["one", "two"] && n.turns[1].images.count == 1 && d.lines.count == 2 && d.imageBlocks(d.lines[1]) == 1 && d.imageBlocks(d.lines[0]) == 0,
              "\(n.turns.map(\.question)) \(n.turns.last?.images.count ?? -1) \(d.lines.count)")
        // ✕ on a message whose picture is still being read: the picture that lands later has nowhere to go and is dropped
        n.field = "three"
        n.attach(QCImages.Found(sources: [.data(slow)]))
        n.send()
        n.field = "four"; n.send()
        let reading = n.queued.first { !$0.isReady }
        if let r = reading { n.removeQueued(r.id) }
        check("pictures: ✕ on a message still reading puts its text back and its read with it (the tile is the field's again)",
              reading != nil && n.field == "three" && n.preparing == 1 && n.queued.isEmpty && n.turns.last?.question == "four", "\(String(describing: reading != nil)) '\(n.field)' \(n.preparing) \(n.queued.count)")
        spinUntil(60) { finished(n, 3) && n.images.count == 1 && n.preparing == 0 }
        spin(0.3)
        check("pictures: …the one behind it went on, and the picture lands in the field, not in a message",
              n.turns.map(\.question) == ["one", "two", "four"] && n.images.count == 1 && n.preparing == 0 && n.queued.isEmpty
                && QCAnchorText.stripped(n.field) == "three" && QCAnchorText.tags(in: n.field).count == 1,          // (the picture's chip stands in the text)
              "\(n.turns.map(\.question)) \(n.images.count) \(n.preparing)")
        n.newChat(); n.shutdown(); try? FileManager.default.removeItem(at: d.dir)
    }

    // ── nothing is written to disk by the queue (incognito stays what it is) ─────────────────────────────────────────────
    let supportAfter = Set((try? FileManager.default.contentsOfDirectory(atPath: Files.folder.path)) ?? [])
    check("queue: nothing was written to the app's support folder", supportAfter == supportBefore, "\(supportAfter.symmetricDifference(supportBefore))")
    print("  send queue: \(passed - before) of \(passed - before + failed - failedBefore) checks passed")
}
