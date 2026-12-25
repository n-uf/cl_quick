// ⇧⌘S while a limit is full (QuickChatPanel.onSpareSeat, QuickChatModel.takeSpareSeat): one press does what a click on the stop's first free
// way on does, that key says so, and with nothing to go on with (none offered, a switch under way, room again) the press does nothing at all.
// The press goes to the real panel as an event of the checks' own; the moves themselves are stand-ins, so nothing is asked and no sign-in opens.

import AppKit
import Carbon.HIToolbox
@testable import quick_ui

func spareSeatChecks() {
    guard let p = panel() else { check("spare seat: the panel is there", false); return }
    let m = chat.model
    let realMove = m.pickProfile, realSwitch = m.switchTo
    var moved: [String] = [], switched: [String] = []
    m.pickProfile = { moved.append($0) }
    m.switchTo = { switched.append($0.email) }
    defer { m.pickProfile = realMove; m.switchTo = realSwitch }

    func key(_ flags: NSEvent.ModifierFlags = [.command, .shift], _ chars: String = "S", code: Int = kVK_ANSI_S, held: Bool = false) -> Bool {
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: p.windowNumber, context: nil,
                                       characters: chars, charactersIgnoringModifiers: chars, isARepeat: held, keyCode: UInt16(code)) else { return false }
        return p.performKeyEquivalent(with: e)
    }
    func clear() { moved = []; switched = [] }
    var full = QuickChatLevel(); full.fiveHour = 100; full.fiveHourResets = Date().addingTimeInterval(3600); full.week = 40
    var room = full; room.fiveHour = 20
    let ask = QuickChatOffer(profileID: "spare", name: "Spare", used: 12), change = QuickChatSwitchOffer(key: AccountKey(account: "u-spare"), email: "spare@example.com")
    /// A chat whose last question a full limit refused, with these ways on.
    func refused(_ level: QuickChatLevel, _ o: QuickChatOffer?, _ s: QuickChatSwitchOffer?, notice: QuickChatSwitchNotice? = nil) {
        m.newChat(); clear()
        var t = QuickChatTurn(question: "the refused one"); t.phase = .failed; t.problem = .limitFull
        m.turns = [t]
        m.update(target: m.target, level: level, offer: o, switchOffer: s, notice: notice)
    }
    /// The stop's keys as they are drawn, with the shortcut each shows.
    func shown() -> [String] { m.shownProblem(m.turns[0]).map { m.value(of: $0, answered: false).keys.map { "\($0.title)|\($0.shortcut ?? "")" } } ?? [] }
    chat.open(); spin(0.3)
    guard p.isKeyWindow else { check("spare seat: (set-up) the panel has the keyboard", false); return }

    // another profile has room, and a standby account is offered too: the first one is the one
    refused(full, ask, change)
    check("spare seat: the stop's first key shows ⇧⌘S, the other none", shown() == ["Ask on Spare|⇧⌘S", "Switch to |"], "\(shown())")
    check("spare seat: ⇧⌘S is taken and moves the chat to that profile, once", key() && moved == ["spare"] && switched.isEmpty, "\(moved) \(switched)")
    check("spare seat: …with the refused question the first to be asked there", m.queued.map(\.question) == ["the refused one"] || m.turns.last?.question == "the refused one",
          "\(m.queued.map(\.question))")

    // the same as a click on the key
    refused(full, ask, change)
    m.value(of: .limitFull, answered: false).keys[0].press()
    check("spare seat: a click on that key does the same", moved == ["spare"] && switched.isEmpty, "\(moved) \(switched)")

    // a standby account alone: its question comes first, as with the click (the controller asks; here a stand-in)
    refused(full, nil, change)
    check("spare seat: with a standby account alone its key shows ⇧⌘S", shown() == ["Switch to |⇧⌘S"], "\(shown())")
    check("spare seat: …and ⇧⌘S starts that switch, once", key() && switched == ["spare@example.com"] && moved.isEmpty, "\(moved) \(switched)")

    // a layout without Latin letters, and Caps Lock
    refused(full, ask, nil)
    check("spare seat: on a Cyrillic layout the key keeps its place", key([.command, .shift], "І") && moved == ["spare"], "\(moved)")
    refused(full, ask, nil)
    check("spare seat: Caps Lock changes nothing", key([.command, .shift, .capsLock], "s") && moved == ["spare"], "\(moved)")
    // neither a held key nor its neighbours
    refused(full, ask, nil)
    check("spare seat: a held key's repeats are taken and do nothing", key(held: true) && moved.isEmpty)
    _ = key([.command], "s"); _ = key([.command, .shift, .option]); _ = key([.command, .shift, .control]); _ = key([.shift])
    check("spare seat: ⌘S, ⌥⇧⌘S, ⌃⇧⌘S and ⇧S are not it", moved.isEmpty && switched.isEmpty, "\(moved) \(switched)")

    // nothing to go on with: taken (no beep), and nothing at all happens
    func quiet(_ what: String) {
        let before = (m.turns, m.queued.count, m.field, m.queueHeld), took = key()
        check("spare seat: \(what): ⇧⌘S does nothing", took && moved.isEmpty && switched.isEmpty && m.spareSeat == nil && m.turns == before.0 && m.queued.count == before.1
              && m.field == before.2 && m.queueHeld == before.3, "\(took) \(moved) \(switched)")
        check("spare seat: \(what): and no key shows it", !m.value(of: .limitFull, answered: false).keys.contains { $0.shortcut != nil })
    }
    refused(full, nil, nil); quiet("no spare seat")
    refused(full, ask, change, notice: .waiting(wanted: "spare@example.com")); quiet("a switch is under way")
    m.hideSwitchNote(); quiet("a switch is under way, its note hidden")
    refused(room, ask, change); quiet("the limit has room again")
    m.newChat(); clear(); m.update(target: m.target, level: nil, offer: nil)
    m.field = "typed"
    check("spare seat: a chat with no limit full keeps what is typed", key() && moved.isEmpty && switched.isEmpty && m.field == "typed")
    // the bar, before any question: the stop is on show there too
    m.update(target: m.target, level: full, offer: ask, switchOffer: nil)
    check("spare seat: in the bar, with the limit known to be full, it moves as well", !m.isWindow && m.spareSeat == .ask(ask) && key() && moved == ["spare"], "\(moved)")
    // …but not while the bar says something else
    m.newChat(); clear(); m.update(target: m.target, level: full, offer: ask, switchOffer: nil); m.barProblem = .noProfile
    check("spare seat: not while the bar says something else", !m.isWindow && m.offer == ask && m.spareSeat == nil && key() && moved.isEmpty, "\(m.isWindow) \(moved)")
    m.barProblem = nil

    // hidden, or another window has the keyboard: not the chat's
    chat.hide(); spin(0.2)
    check("spare seat: with the panel not the key window it isn't taken", !key() && moved.isEmpty)

    // no other key of the chat's is ⇧⌘S, in the list of them or anywhere the panel reads one first
    let rows = QCKeysView.rows(opener: "⌃⇧Space")
    check("spare seat: the keys list says it, once", rows.filter { $0.0 == QCKeysView.spareSeat }.count == 1 && QCKeysView.spareSeat == "⇧⌘S", "\(rows)")
    check("spare seat: every key of the list is there once", Set(rows.map(\.0)).count == rows.count, "\(rows.map(\.0))")
    m.field = ""; m.update(target: m.target, level: nil, offer: nil); m.newChat(); spin(0.2)
}
