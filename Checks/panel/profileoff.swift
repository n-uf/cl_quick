// A disabled profile (Settings ▸ the profile ▸ Enabled): cl_quick leaves it alone and forgets nothing of it. The rule by itself, over every
// way a list of up to five can be enabled and disabled; then the app's own chat, store and menus over every way three can be: nothing of a
// disabled one is offered, a chat on it moves to the first enabled one, an answer on its way comes whole first, and with none enabled the
// chat says so calmly. The profiles are samples on folders under build/, `claude` the stand-in (Checks/stub-claude).
//   (called from Checks/panel/main.swift)

import AppKit
import ClaudeAuth
import Combine
@testable import quick_ui

func profileOffRules() {
    let ids = ["a", "b", "c", "d", "e"]
    var bad: [String] = [], cases = 0
    for n in 0...ids.count {
        for mask in 0..<(1 << n) {
            let list = (0..<n).map { Profile(id: ids[$0], name: ids[$0], folder: "~/.claude-\(ids[$0])", enabled: mask >> $0 & 1 == 1) }
            let on = (0..<n).filter { mask >> $0 & 1 == 1 }.map { ids[$0] }
            func fault(_ what: String) { bad.append("\(n) profiles, \(on) enabled: \(what)") }
            if list.enabled.map(\.id) != on { fault("enabled \(list.enabled.map(\.id))") }
            if list.allDisabled != (n > 0 && on.isEmpty) { fault("allDisabled \(list.allDisabled)") }
            for wanted in ids + ["gone", nil] {
                let got = list.inUse(wanted)?.id
                if got != (wanted.flatMap { on.contains($0) ? $0 : nil } ?? on.first) { fault("asked for \(wanted ?? "none"), got \(got ?? "none")") }
                guard let current = wanted else { continue }
                for answering in [false, true] {
                    cases += 1
                    let there = list.contains { $0.id == current }, move = list.chatMove(from: current, answering: answering)
                    let right: [Profile].ChatMove = !there || on.contains(current) ? .stays : answering ? .afterAnswer : .goes(list.first { $0.id == on.first })
                    if move != right { fault("a chat on \(current), answering \(answering): \(move)") }
                    if case .goes(let p?) = move, !p.enabled { fault("a chat on \(current) goes to a disabled one") }
                }
            }
        }
    }
    check("profile off: the rule, over every way up to five profiles can be enabled (\(cases) cases): a chat stays on an enabled one, waits for its answer on a disabled one, and else goes to the first enabled, or nowhere",
          bad.isEmpty && cases > 700, bad.prefix(5).joined(separator: "; "))
}

func profileOffChecks() {
    profileOffRules()
    let fm = FileManager.default, store = ProfileStore.shared, m = chat.model
    let before = store.profiles, hadWork = fm.fileExists(atPath: Files.work.path), hadTarget = m.target
    let realFind = m.resolveClaude, realMove = m.pickProfile
    let stub = ProcessInfo.processInfo.environment["QC_STUB_PATH"] ?? "", args = sampleFolder + "-off-args"
    let ids = ["offa", "offb", "offc"]
    func email(_ id: String) -> String { "\(id)@example.com" }
    let all = ids.map { id -> Profile in
        let folder = URL(fileURLWithPath: sampleFolder + "-" + id)
        signedInFolder(folder, uuid: "u-\(id)", email: email(id))
        return Profile(id: id, name: id.capitalized, folder: folder.path, accounts: [KnownAccount(uuid: "u-\(id)", email: email(id)), KnownAccount(uuid: "s-\(id)", email: "standby-" + email(id))])
    }
    func text(_ path: String) -> String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }
    func on(_ mask: Int) -> [String] { ids.indices.filter { mask >> $0 & 1 == 1 }.map { ids[$0] } }
    func set(_ mask: Int) { for (i, id) in ids.enumerated() { store.enable(id, mask >> i & 1 == 1) } }
    /// What the chat's notice says, and its keys.
    func notice() -> (words: String, keys: [String]) {
        guard case .problem(let v)? = m.shown.notice else { return ("", []) }
        return (v.words.pieces.map(\.text).joined(), v.keys.map(\.title))
    }
    func started(on id: String) {
        m.newChat(); m.forgetAccount()
        set(7)
        m.target = store.profile(id).map(QuickChatTarget.init)
        chat.refresh()
    }
    defer {
        m.resolveClaude = realFind; m.pickProfile = realMove
        chat.hide(); m.newChat(); m.forgetAccount()
        ids.forEach { store.remove($0) }
        store.save(before)
        m.target = hadTarget; chat.refresh()
        if !hadWork { try? fm.removeItem(at: Files.work) }
        for f in all.map(\.path) + [args, args + ".ctl", args + ".in"] { try? fm.removeItem(atPath: f) }
        spin(0.2)
    }
    store.save(all)

    // ── nothing of a disabled profile is offered, whichever are ──
    var full = QuickChatLevel(); full.fiveHour = 100; full.fiveHourResets = Date().addingTimeInterval(3600); full.week = 40; full.at = Date()
    var bad: [String] = []
    for mask in 1..<8 {
        let there = on(mask), current = there[0]
        started(on: current)
        store.record(current, account: SignedInAccount(accountID: "u-\(current)", email: email(current), origin: .record), full)
        set(mask); chat.refresh()
        func fault(_ what: String) { bad.append("\(there): \(what)") }
        if m.pickable().map(\.0.id) != there { fault("the picker offers \(m.pickable().map(\.0.id))") }
        if QCStatusMenu.infos(store).map(\.profile.id) != there { fault("the menu shows \(QCStatusMenu.infos(store).map(\.profile.id))") }
        if m.target?.profileID != current { fault("the chat is on \(m.target?.profileID ?? "none")") }
        if m.offer?.profileID != there.dropFirst().first { fault("Ask on \(m.offer?.profileID ?? "none")") }
        if m.switchOffer?.email != "standby-" + email(current) { fault("Switch to \(m.switchOffer?.email ?? "none")") }
        var moved: [String] = []
        m.pickProfile = { moved.append($0) }
        if there.count > 1, !m.takeSpareSeat() || moved != [there[1]] { fault("⇧⌘S goes to \(moved)") }
        m.pickProfile = realMove
        // the one offered is disabled while the stop is on show: the offer goes at once
        if let o = m.offer?.profileID {
            store.enable(o, false)
            if m.offer?.profileID == o { fault("\(o) is still offered once disabled") }
        }
        store.remove(current); store.save(all)
    }
    check("profile off: over every way three can be: the picker, the menu, Ask on …, Switch to … and ⇧⌘S have the enabled ones alone", bad.isEmpty, bad.prefix(5).joined(separator: "; "))
    started(on: "offa"); set(1)
    m.pickProfile("offb")
    check("profile off: a pick of a disabled one, from a menu opened before, does nothing", m.target?.profileID == "offa")
    chat.open(profile: "offb"); spin(0.2)
    check("profile off: opened on a disabled one, the chat is on an enabled one", m.target?.profileID == "offa")
    check("profile off: a link to its folder says it is disabled, and one to an enabled one opens it",
          QCOpenURL.action(("offb", false), current: "offa", underway: false, isDisabled: m.isDisabled) == .openSaying(QCOpenURL.disabledLine)
          && QCOpenURL.action(("offa", false), current: nil, underway: false, isDisabled: m.isDisabled) == .open(profile: "offa"))

    // ── a chat that isn't answering: it ends, what it said and what is typed stay ──
    started(on: "offa")
    m.turns = [oneTurn()]; m.field = "a draft"
    set(6)
    check("profile off: a chat at rest ends where it was, its answer still there to read, and goes on with the first enabled one",
          m.target?.profileID == "offb" && m.ended == .disabled(profile: "Offa", next: "Offb") && m.turns.count == 1 && m.field == "a draft", "\(String(describing: m.ended)) \(m.turns.count)")
    check("profile off: …and says so in a line", m.shown.ended == "Offa is disabled, so this chat ended. The next message starts a new one on Offb.", m.shown.ended ?? "-")
    set(7)
    check("profile off: enabled again, it doesn't pull the chat back", m.target?.profileID == "offb")
    // one after the other: the chat was the first one's, whichever it would have gone on with since
    func said(_ next: String?, _ line: String) -> Bool { m.ended == .disabled(profile: "Offa", next: next) && m.shown.ended == line && m.turns.count == 1 && m.field == "a draft" }
    started(on: "offa")
    m.turns = [oneTurn()]; m.field = "a draft"
    set(6); store.enable("offb", false)
    check("profile off: the next one disabled too: the chat was still the first one's, and goes on with the one after",
          m.target?.profileID == "offc" && said("Offc", "Offa is disabled, so this chat ended. The next message starts a new one on Offc."), "\(String(describing: m.ended)) \(m.shown.ended ?? "-")")
    store.enable("offc", false)
    check("profile off: …and the last: it goes on with none", m.target == nil && said(nil, "Offa is disabled, so this chat ended."), "\(String(describing: m.ended)) \(m.shown.ended ?? "-")")
    store.enable("offb", true)
    check("profile off: …one enabled again: the line says it goes on there", m.target?.profileID == "offb" && said("Offb", "Offa is disabled, so this chat ended. The next message starts a new one on Offb."), "\(String(describing: m.ended)) \(m.shown.ended ?? "-")")
    store.enable("offb", false); store.enable("offa", true)
    check("profile off: …and when that is the first one itself, never that it is disabled", m.target?.profileID == "offa" && said("Offa", "Offa was disabled, so this chat ended. The next message starts a new one on it."), "\(String(describing: m.ended)) \(m.shown.ended ?? "-")")

    // ── the panel opened again, with a default profile that is neither ──
    let settings = chat.settings
    let sample = QCImage(payload: QuickChatImageData(mediaType: "image/png", data: Data("a sample".utf8)), thumbnail: NSImage(size: NSSize(width: 44, height: 44)), pixels: CGSize(width: 44, height: 44))
    var withDefault = settings; withDefault.defaultProfile = "offc"
    m.resolveClaude = { $0(nil) }
    chat.settingsChanged(withDefault)
    started(on: "offa")
    m.turns = [oneTurn()]; m.field = "a draft"; m.images = [sample]
    set(6)
    let wentOn = m.target?.profileID
    chat.hide(); chat.open(); spin(0.2)
    check("profile off: opened again after its chat ended so, the bar is on the default profile with what was typed and attached",
          wentOn == "offb" && m.target?.profileID == "offc" && m.ended == nil && m.turns.isEmpty && m.field == "a draft" && m.images.count == 1, "\(wentOn ?? "-") \(m.target?.profileID ?? "-") '\(m.field)' \(m.images.count)")
    started(on: "offb"); m.field = "a draft"
    chat.hide(); chat.open(); spin(0.2)
    check("profile off: (a draft on another profile than the default one goes as ever when nothing was disabled)", m.target?.profileID == "offc" && m.field.isEmpty, "\(m.target?.profileID ?? "-") '\(m.field)'")
    chat.settingsChanged(settings)
    m.resolveClaude = realFind

    // ── none enabled ──
    started(on: "offa"); set(0)
    let calm = notice()
    check("profile off: with every one disabled the chat says that, with the way to Settings, and never that there is no profile yet",
          m.target == nil && calm.words == "All profiles disabled. Enable one in Settings to chat on it." && calm.keys == ["Open Settings"], "\(calm)")
    if case .problem(let v)? = m.shown.notice { check("profile off: …said without the red of something gone wrong", v.calm && !m.value(of: .notInstalled, answered: false).calm) }
    var opened: [String?] = []
    let realOpen = m.openSettings
    m.openSettings = { opened.append($0) }
    if case .problem(let v)? = m.shown.notice { v.keys[0].press() }
    m.openSettings = realOpen
    check("profile off: …and its key opens Settings on a profile, not on a first run", opened == ["offa"], "\(opened)")
    m.field = "hello"; m.send()
    check("profile off: a message then stays in the field, and the same is said", m.field == "hello" && m.turns.isEmpty && notice().words == calm.words, "\(m.field) \(notice())")
    let line = QCStatusMenu.allDisabledItem(store.profiles) { opened.append($0) }
    check("profile off: the menu bar's menu has one line in their place, and only then", line?.title == "All profiles disabled…" && QCStatusMenu.infos(store).isEmpty
          && QCStatusMenu.allDisabledItem([]) { _ in } == nil && QCStatusMenu.allDisabledItem(all) { _ in } == nil)
    chat.hide(); chat.open(); spin(0.2)
    check("profile off: opened with none enabled, it says so too", m.target == nil && notice().words == calm.words)
    store.enable("offc", true)
    check("profile off: one enabled again is taken at once, with what was typed", m.target?.profileID == "offc" && notice().words.isEmpty && m.field == "hello", "\(m.target?.profileID ?? "-") \(notice())")
    // the last disabled one is removed: nothing is left that is disabled, and the panel is drawn again without the notice
    started(on: "offa"); set(0)
    store.remove("offb"); store.remove("offc"); chat.refresh()
    let still = notice().words
    store.remove("offa")
    var drawn = 0
    let watch = m.objectWillChange.sink { drawn += 1 }
    chat.refresh()
    watch.cancel()
    check("profile off: the last disabled one removed, it no longer says that all are disabled", still == calm.words && drawn > 0 && m.target == nil && notice().words != calm.words, "'\(still)' \(drawn) \(notice())")
    store.save(all)

    // ── an answer on its way, over every way the three can be then ──
    m.resolveClaude = { $0(stub) }
    try? fm.createDirectory(at: Files.work, withIntermediateDirectories: true)
    try? "mode=drip\nargs=\(args)\n".write(to: Files.work.appendingPathComponent("stub.conf"), atomically: true, encoding: .utf8)
    let more = (1...3).map { Files.work.appendingPathComponent("more\($0)").path }
    var cut: [String] = [], after: [String] = [], asked: [String] = []
    for mask in 0..<8 {
        let there = on(mask), stays = there.contains("offa")
        started(on: "offa")
        for f in more + [args + ".ctl"] { try? fm.removeItem(atPath: f) }
        m.field = "first"; m.send()
        guard spinUntil(30, { m.turns.last?.answer.hasSuffix("First words") == true }) else { cut.append("\(there): no answer began"); continue }
        m.field = "second"; m.send()
        set(mask)
        chat.open(); spin(0.1)          // (the shortcut, meanwhile)
        if !m.busy || m.target?.profileID != "offa" || m.ended != nil || m.queued.map(\.question) != ["second"] { cut.append("\(there): \(m.busy) on \(m.target?.profileID ?? "none"), \(String(describing: m.ended))") }
        for (i, f) in more.enumerated() {
            fm.createFile(atPath: f, contents: nil)
            spinUntil(10) { m.turns.first?.answer.contains([" and more", ", then more", " to the end."][i]) == true }
        }
        spinUntil(20) { m.turns.first?.busy == false }
        let first = m.turns.first
        if first?.answer.hasSuffix("First words and more, then more to the end.") != true || first?.phase != .done { cut.append("\(there): ended \(String(describing: first?.phase)) with \(first?.answer.suffix(20) ?? "-")") }
        if stays {
            // nothing else changed: what was queued goes on in the same chat
            if !spinUntil(30, { m.turns.count == 2 && !m.busy }) || m.ended != nil || m.target?.profileID != "offa" { after.append("\(there): \(m.turns.count) turns, \(String(describing: m.ended))") }
        } else {
            spinUntil(10) { m.ended != nil }
            let next = there.first
            if m.target?.profileID != next || m.ended != .disabled(profile: "Offa", next: next?.capitalized) || m.turns.count != 1 || m.queued.map(\.question) != ["second"] || !m.queueHeld {
                after.append("\(there): on \(m.target?.profileID ?? "none"), \(String(describing: m.ended)), \(m.turns.count) turns, held \(m.queueHeld)")
            }
            if (next == nil) != (notice().words == calm.words) { after.append("\(there): says \(notice())") }
            if text(args + ".ctl").components(separatedBy: "USER 1").last?.contains("get_usage") == true, next == nil { asked.append("\(there)") }
            guard let next else { continue }
            // …and what was queued is asked on the next one, once the user says so
            chat.hide(); m.send()
            if !spinUntil(30, { m.turns.map(\.question) == ["second"] && !m.busy }) || !text(args).contains("CLAUDE_CONFIG_DIR=\(store.profile(next)!.path)\n") { after.append("\(there): the queued one went to \(text(args))") }
        }
    }
    check("profile off: over every way the three can be while Offa answers: the answer goes on, and comes whole", cut.isEmpty, cut.joined(separator: "; "))
    check("profile off: …then a chat on an enabled one goes on as ever, one on a disabled one moves to the first enabled, or says that none is", after.isEmpty, after.joined(separator: "; "))
    check("profile off: …and its limits aren't asked for after that last answer", asked.isEmpty, "\(asked)")
}
