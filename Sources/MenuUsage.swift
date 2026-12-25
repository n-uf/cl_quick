// MenuUsage: the menu bar item's menu, with each profile's usage drawn as cl_audit's menu draws it: the profile's name
// and a dot in the colour of its fuller limit, the account in use with a green lamp (its address blurred until the
// click shows it, as in the profile menu; quick_ui draws both, MenuUsageBlock.swift and ProfileMenuRow.swift), two bars
// ("5-hour", "Week") with their share and the time to the reset, a thin time bar above each used bar (how much of the limit's window has gone) and right after the limit's name
// a pace chip (ahead of pace, on pace, room to spare: QCPace, QCPaceBar and QCPaceBadge, cl_audit's look), and how old the
// numbers are. Only the account in use shows usage; a standby account shows none.
//
// The numbers are the ones cl_quick already keeps (levels.json, from Claude Code's `get_usage`), or cl_audit's of the same account
// when it read them later (UsageExchange, ProfileStore.level); the menu shows them at
// once when it opens, as cl_audit's menu says how old they are (QCOldNumbers): numbers up to 15 minutes old look fresh (their
// colours, the time bar, the chip), under them the muted "Updated 14:02 · 12 min ago" and, when the last try ended with no
// answer (QCMenuUsageRefresher.lastFailure), "Last refresh failed". Older ones are old: the bars hatched, the shares dimmed,
// no time bar and no chip, the age in amber at the header's right ("43 min old"; "Week full · 2 h 10 min old" for a full limit)
// and one amber line under the bars, "Numbers from 14:02 · the last read failed", or "· reading now…" while
// QCMenuUsageRefresher asks for fresh ones (it starts as the menu opens). The refresher keeps why the last read failed
// (QCReadFailure, in memory only) and the words say it when it is one of three things: Claude Code answered with no numbers
// ("· Claude Code had no new numbers", "Claude Code had no new numbers" under recent numbers), gave no answer in time
// ("· no answer from Claude Code", "No answer from Claude Code"), or anything else ("the last read failed", "Last refresh
// failed"); no next try is named. A window whose reset has passed since shows "–" (its old number says nothing now). A saved full
// limit (Week or 5-hour at 100%, or a refusal) whose reset is still ahead stays until that reset, its row at 100% with
// "back …". A refusal that names no window puts its end in the note. The block has the shape of a fresh one (the line under
// the bars is always there), so a fresh answer replaces it live while the menu is open. It
// is only the menu's: the chat, "Ask on …" and the switch offers never act on a number older than 5 minutes
// (ProfileStore.shownLevel), and a fresh answer replaces it at once. When they are older than a few minutes, QCMenuUsageRefresher asks Claude Code again in the
// background: a short-lived `claude` per profile, one at a time, sent `initialize` and `get_usage` and nothing
// else (no message to a model), and stopped as soon as it has answered. Nothing is read from the Keychain; no token is
// ever seen. The rules the block follows (how old, what holds the account back, the colours, the week-only rule, the
// time words) are ProfileCore's (QuickChatLevel.display).
//
// Under the bars a profile whose week shows 95% or more (WeekReset.threshold), or that a limit on the week holds back, gets "Use a week reset…", a plain
// menu item (QCMenuProfile.offersReset, QCStatusMenu.resetItem): it opens Claude Code's own `/limit-reset weekly` in
// Terminal (LimitReset.swift) and marks the profile so each menu open in the next 10 minutes reads its numbers again
// (readAgain).

import AddressPrivacy
import AppKit
import ClaudeAuth
import Combine
import MenuRows
import cl_ui
import ProfileCore
import Runs
import quick_ui

// MARK: - What a profile's block says

/// (The block's words and numbers, and the view that draws them, are quick_ui's: MenuUsageBlock.swift.)
extension QCMenuProfile {
    /// The block for a profile: `address` is the account in use (nil: signed out), `problem` what is wrong with its sign-in,
    /// `level` its numbers as last reported (nil: none yet), `reading` whether fresh ones are being asked for now, `failedAt`
    /// when the last try to read them ended with no answer (QCMenuUsageRefresher.lastFailure; nil: none known), `why` for what
    /// reason (QCMenuUsageRefresher.lastFailureWhy).
    /// `apiSpent`: what the profile's API key has cost through cl_quick this month (nil: the profile has no key, no line).
    static func make(profile p: Profile, level: QuickChatLevel?, address: String?, problem: SignInProblem?, reading: Bool = false,
                     failedAt: Date? = nil, why: QCReadFailure = .other, apiSpent: Double? = nil, now: Date = Date()) -> QCMenuProfile {
        var m = usage(profile: p, level: level, address: address, problem: problem, reading: reading, failedAt: failedAt, why: why, now: now)
        m.keyLine = apiSpent.map(APIKeyWords.menuLine)
        return m
    }

    private static func usage(profile p: Profile, level: QuickChatLevel?, address: String?, problem: SignInProblem?, reading: Bool,
                              failedAt: Date?, why: QCReadFailure, now: Date) -> QCMenuProfile {
        guard let address, problem != .signedOut else {
            return QCMenuProfile(id: p.id, title: title(p.name), dotP: nil, fullNote: nil, account: .problem(words: SignInProblem.signedOut.words),
                                 rows: [], noUsage: false, updated: nil)
        }
        if let problem {
            return QCMenuProfile(id: p.id, title: title(p.name), dotP: nil, fullNote: nil, account: .problem(words: problem.words),
                                 rows: [], noUsage: false, updated: nil)
        }
        // how old the numbers are (ProfileCore's display value by cl_quick's ages, QuickChatLevel.ages): fresh ones act (5
        // minutes); older ones are what Claude Code said last, and drawn as they are, as fresh ones, until they are old (more than
        // 15 minutes), when they are hatched and dimmed with their age in amber (the refresh asks again as the menu opens, and the
        // background read every 13 minutes: BackgroundReads.swift); a
        // window whose reset has passed since shows "–"; a full limit whose reset is still ahead stays until the reset
        let d = level?.display(now)
        let acts = d?.tier == .fresh
        let old = d?.tier == .stale
        // what holds the account back: while fresh, any; else a saved full limit (or refusal) whose end is still ahead
        let full = d?.heldBack
        let savedFull = acts ? nil : full
        func row(_ id: String, _ label: String) -> Row {
            let isFull = full?.window.id == id
            let p = isFull ? 100 : d?.number(id)
            let at = isFull ? full?.resets : id == "5h" ? d?.usage?.fiveHourResets : d?.usage?.weeklyResets
            var words = ""
            if let p, let at { words = p.rounded() >= 100 ? TimeWords.back(at, now: now) : "in " + TimeWords.countdown(at, now: now) }
            // how much of the window has gone, from the reset time and `now` (the menu is built as it opens); none for an old
            // number or one that says nothing now (QCPace.shown)
            let gone = !old && p != nil ? QCPace.elapsed(at, id == "5h" ? QCPace.fiveHourWindow : QCPace.weeklyWindow, now: now) : nil
            return Row(id: id, label: label, p: p, share: QuickChatLevel.pct(p), resets: words, stale: old, elapsed: gone)
        }
        var rows: [Row] = []
        if let d {
            rows = [row("5h", "5-hour"), row("wk", "Week")]
                .filter { $0.id != "5h" || d.hasFiveHour }       // no 5-hour window on the account: the week alone
            // two "–" rows stay for a saved full that names no window, so it keeps a fresh block's shape too; with no
            // full one, rows that all say nothing (every window reset since) are no numbers
            if savedFull == nil, rows.allSatisfy({ $0.p == nil }) { rows = [] }
        }
        let readAt = level?.at
        let name = full.map { $0.window == .fiveHour ? "5-hour" : $0.window == .week ? "Week" : "Limit" }
        // not old: "Week full · in 2d 3h", crimson. Old: "Week full" (the age follows it in amber: headNote); a refusal that
        // names no window has no row to carry its end, so its note does: "Limit full · back at 15:28"
        let note: String? = full.flatMap { f in
            !old ? name.map { $0 + " full" + (f.resets.map { " · in " + TimeWords.countdown($0, now: now) } ?? "") }
                 : name.map { $0 + " full" + (f.window == .any ? f.resets.map { " · " + TimeWords.back($0, now: now) } ?? "" : "") }
        }
        let shown = !rows.isEmpty
        // the line under the bars is always there with numbers, so a fresh answer replaces it live (the block keeps its height):
        // not old: the muted "Updated 14:02 · 12 min ago", and under it "Last refresh failed" when the last try ended with no
        // answer after these numbers were read (or "Claude Code had no new numbers" and the like: QCReadFailure); old: one amber
        // line, "Numbers from 14:02 · the last read failed" (the same words), "· reading now…" while a read runs, the time alone
        // when it isn't known (numbers kept before their report time was: no time)
        let failed = failedAt.map { f in readAt.map { $0 < f } ?? true } ?? false
        var idle: String? = nil
        if shown { idle = old ? QCOldNumbers.line(from: readAt, failed: failed, why: why, reading: false, now: now) : readAt.map { QCOldNumbers.updatedAgo($0, now: now) } }
        let updated: String? = shown && old && reading ? QCOldNumbers.line(from: readAt, failed: failed, why: why, reading: true, now: now) : idle
        let noUsageText = reading ? readingWords : noUsageWords
        // the reset item: the kit's rule (WeekReset.wanted) on the week's shown share (the Week row, a full limit's 100
        // included) and what holds the account back; fresh or last known alike, never with nothing to show (the sign-in
        // problems returned above)
        let offersReset = !rows.isEmpty && WeekReset.wanted(week: rows.first { $0.id == "wk" }?.p, heldBack: full)
        let isOld = old && shown
        return QCMenuProfile(id: p.id, title: title(p.name), dotP: old ? nil : d?.binding?.p, fullNote: note,
                             account: .inUse(address: address), rows: rows, noUsage: rows.isEmpty, updated: updated,
                             noUsageText: noUsageText, old: isOld,
                             oldAge: isOld ? readAt.map { QCOldNumbers.age($0, now: now) } : nil,
                             updatedTime: isOld ? readAt.map { QCOldNumbers.time($0, now: now) } : nil,
                             failedLine: shown && !old && failed && updated != nil ? QCOldNumbers.failedLine(why) : nil,
                             reading: isOld && reading, idleUpdated: idle, readAt: readAt, failed: failed, why: why, offersReset: offersReset)
    }
}

// MARK: - The view

extension QCMenuUsageBlock {
    /// The block with cl_quick's own blur setting, following the store and the refresher while the menu is open. A click opens the quick
    /// chat on the profile (`pick`).
    convenience init(_ model: QCMenuProfile, joined: Bool = false, pick: @escaping () -> Void) {
        self.init(model, joined: joined, privacy: .shared, follow: { tell in
            // the store says it will change before it has (the block reads it once it has); the refresher, that a read ended with no answer
            ProfileStore.shared.$levels.map { _ in () }.merge(with: ProfileStore.shared.$sharedReadings.map { _ in () }, QCMenuUsageRefresher.shared.changed)
                .sink { _ in tell() }
        }, pick: pick)
    }
    /// The least width that shows it all, as addresses are blurred now.
    static func width(_ m: QCMenuProfile) -> CGFloat { width(m, blur: AddressPrivacy.shared.blur) }
}

// MARK: - The menu's items

enum QCStatusMenu {
    /// What the menu reads about one profile.
    struct Info {
        let profile: Profile
        let level: QuickChatLevel?
        /// The address of the account in use; nil: nothing is signed in.
        let address: String?
        let problem: SignInProblem?
        /// The seats signed in before and not in use now, the most recently seen first (one row each: a personal plan
        /// and a Team seat on one address are two).
        let standby: [KnownAccount]
        /// What the profile's API key has cost through cl_quick this month; nil: the profile has no key (no line).
        var apiSpent: Double? = nil
    }

    /// Every enabled profile as the store has it now: the account in use and its numbers (a standby account's never).
    static func infos(_ store: ProfileStore = .shared) -> [Info] {
        store.profiles.enabled.map { info($0, store) }
    }

    /// In the profiles' place when every one is disabled: the one line that says so, which opens Settings on the first of them. nil: one is
    /// enabled, or there is no profile at all.
    static func allDisabledItem(_ profiles: [Profile], open: @escaping (String) -> Void) -> NSMenuItem? {
        guard profiles.allDisabled, let first = profiles.first else { return nil }
        return QCMenuAction.item(allDisabledTitle + "…") { open(first.id) }
    }
    static let allDisabledTitle = "All profiles disabled"
    static func info(_ p: Profile, _ store: ProfileStore = .shared, keys: APIKeys = .shared) -> Info {
        Info(profile: p, level: store.level(of: p), address: ClaudeFolder.account(p.path)?.email, problem: store.signInProblem(p),
             standby: store.standby(p), apiSpent: keys.has(p.id) ? keys.spent(p.id) : nil)
    }

    /// Whether a click on a standby row may start the switch now: the account is still a standby one of the profile (a
    /// sign-in that finished while the menu was open may have made it the one in use) and no switch is waited for.
    static func mayStartSwitch(_ p: Profile, _ a: KnownAccount, store: ProfileStore = .shared,
                               waiting: (Profile) -> Bool = { AccountSwitcher.shared.waiting[$0.id] != nil }) -> Bool {
        !waiting(p) && store.standby(p).contains { $0.key == a.key }
    }
    /// The rule a click is held to (a seam: the checks replace it).
    static var allowSwitch: (Profile, KnownAccount) -> Bool = { mayStartSwitch($0, $1) }

    /// A standby account as cl_kit's MenuRows says it: dimmed, a hollow lamp, "<address> · standby" and a quiet "Switch…" at
    /// the right while it is lit. It shows no usage. Off (`waiting`) while a sign-in for the profile is waited for: never lit,
    /// does nothing. The address is MenuRows': its stand-in blurred until a click on it shows it (`revealTrigger: .click`; never
    /// the real text, and never because of the pointer or the arrow keys).
    static func standbyRow(address: String, waiting: Bool) -> MenuAccountRow {
        MenuAccountRow(address: address, inUse: false, tag: " · standby", hint: "Switch…", enabled: !waiting, dimmed: true, marker: .hollowLamp,
                       waiting: waiting)
    }

    /// A standby account's row (MenuRows' MenuAccountRowView), in its profile's group: a
    /// click on its blurred address shows the address and keeps the menu open; a click anywhere else on it (or on the address once
    /// it reads) asks the switch
    /// question (AccountSwitcher.confirmAndSwitch: what it moves, then Claude Code's sign-in in Terminal). Nothing new happens
    /// here: it is the path the chat's and Settings' Switch… take. Off while a sign-in for the profile is waited for.
    /// The item's title and action stay for VoiceOver, the menu's type-ahead and Return (the title has the address masked).
    static func standbyItem(_ p: Profile, _ a: KnownAccount, waiting: Bool, columns: MenuRowColumns = .bar,
                            switchTo: @escaping (Profile, KnownAccount) -> Void) -> (NSMenuItem, MenuAccountRowView) {
        // the menu was built some time ago: the question is asked only if the account is still on standby
        let item = MenuAccountRowView.item(standbyRow(address: a.email, waiting: waiting), columns: columns,
                                           addressFont: MenuAccountRowView.quickAddressFont, revealTrigger: .click) {
            if allowSwitch(p, a) { switchTo(p, a) }
        }
        return (item, item.view as! MenuAccountRowView)
    }

    /// Whether a click on Add an account… may open it now: the profile is still there (it may have been removed since the
    /// menu was built) and no switch is waited for on it (one may have begun since).
    static func mayAddAccount(_ p: Profile, exists: (Profile) -> Bool = { ProfileStore.shared.profile($0.id) != nil },
                              waiting: (Profile) -> Bool = { AccountSwitcher.shared.waiting[$0.id] != nil }) -> Bool {
        exists(p) && !waiting(p)
    }
    /// The rule a click on Add an account… is held to (a seam: the checks replace it).
    static var allowAddAccount: (Profile) -> Bool = { mayAddAccount($0) }

    /// Add an account… as MenuRows' row with no account (`MenuAccountRow.add`: a "+" and the words), dimmed like a standby row.
    static func addAccountRow(waiting: Bool) -> MenuAccountRow {
        var r = MenuAccountRow.add("Add an account…", enabled: !waiting, waiting: waiting)
        r.dimmed = true
        return r
    }

    /// Add an account… (MenuRows' MenuAccountRowView), last in its profile's group: opens Settings on the profile with its Add
    /// an account… sign-in under way (`add`). Nothing is begun here: Settings starts it (SettingsState.open). Off while a sign-in for the profile
    /// is waited for, as Settings' own key is. Both menus build it here.
    static func addAccountItem(_ p: Profile, waiting: Bool, columns: MenuRowColumns = .bar,
                               add: @escaping (Profile) -> Void) -> (NSMenuItem, MenuAccountRowView) {
        let item = MenuAccountRowView.item(addAccountRow(waiting: waiting), columns: columns, addressFont: MenuAccountRowView.quickAddressFont) {
            if allowAddAccount(p) { add(p) }
        }
        return (item, item.view as! MenuAccountRowView)
    }

    /// The words of the reset item.
    static let resetTitle = "Use a week reset…"

    /// The profile as the store has it when the item is clicked (nil: it was removed since the menu was built; its folder
    /// may have changed too). A seam: the checks replace it.
    static var currentProfile: (Profile) -> Profile? = { ProfileStore.shared.profile($0.id) }

    /// Use a week reset…, a plain menu item under a profile's bars: it hands the profile, as the store has it at the click
    /// (when its folder is still the one the menu was built with), to `open` (Claude Code's own `/limit-reset`, in Terminal on the profile's folder: QCLimitReset) and has the next menu
    /// opens read that profile's numbers again, whatever their age (`refresher`). Nothing else happens here: no count, no
    /// claim, no retry. A profile removed since the menu was built does nothing.
    static func resetItem(_ p: Profile, refresher: QCMenuUsageRefresher = .shared, open: @escaping (Profile) -> Void) -> NSMenuItem {
        let item = QCMenuAction.item(resetTitle) {
            // only on the folder the menu was built with (the gate and the numbers were that folder's): a profile that has
            // moved to another folder since, or was removed, does nothing
            guard let now = currentProfile(p), expand(now.folder) == expand(p.folder) else { return }
            open(now)
            refresher.readAgain(now.id)
        }
        item.toolTip = "Opens Claude Code's /limit-reset in Terminal. It shows what is left and asks before it uses one."
        return item
    }

    /// Every block and row as wide as the widest (the menu then widens them with itself).
    static func fit(blocks: [QCMenuUsageBlock], rows: [NSView]) {
        let w = max(blocks.map(\.frame.width).max() ?? 0, rows.map(\.frame.width).max() ?? 0)
        for b in blocks { b.setFrameSize(NSSize(width: w, height: b.frame.height)) }
        for r in rows { r.setFrameSize(NSSize(width: w, height: r.frame.height)) }
    }

    /// The menu's items for the profiles: a block each (its numbers follow the store while the menu is open when `live`),
    /// under it Use a week reset… (when `useReset` is given and the block offers it: QCMenuProfile.offersReset), a row for
    /// each standby account (when `switchTo` is given) and Add an account… (when `addAccount` is given), a line between
    /// profiles and none inside a profile's group. `pick` opens the quick chat on a profile. The rows stay as built when
    /// the menu opened (it is built again on every open).
    static func items(_ infos: [Info], now: Date = Date(), live: ((Profile) -> Info)? = nil,
                      reading: @escaping (Profile) -> Bool = { _ in false },
                      failed: @escaping (Profile) -> Date? = { _ in nil },
                      why: @escaping (Profile) -> QCReadFailure = { _ in .other },
                      switching: (Profile) -> Bool = { _ in false }, switchTo: ((Profile, KnownAccount) -> Void)? = nil,
                      addAccount: ((Profile) -> Void)? = nil, useReset: ((Profile) -> Void)? = nil,
                      pick: @escaping (String) -> Void) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        var blocks: [QCMenuUsageBlock] = []
        var rows: [NSView] = []
        for (n, i) in infos.enumerated() {
            if n > 0 { items.append(.separator()) }
            let p = i.profile
            let model = QCMenuProfile.make(profile: p, level: i.level, address: i.address, problem: i.problem, reading: reading(p),
                                          failedAt: failed(p), why: why(p), apiSpent: i.apiSpent, now: now)
            // (the numbers are asked first: the profile's config file is looked at only when the numbers say it is time)
            let resets = useReset != nil && model.offersReset && QCResetGate.isOn(p)
            let block = QCMenuUsageBlock(model, joined: resets || (switchTo != nil && !i.standby.isEmpty) || addAccount != nil) { pick(p.id) }
            if let live {
                block.provider = {
                    let j = live(p)
                    return QCMenuProfile.make(profile: j.profile, level: j.level, address: j.address, problem: j.problem, reading: reading(j.profile),
                                              failedAt: failed(j.profile), why: why(j.profile), apiSpent: j.apiSpent)
                }
            }
            blocks.append(block)
            let item = NSMenuItem()
            item.view = block
            item.representedObject = p.id
            items.append(item)
            if resets, let useReset { items.append(resetItem(p, open: useReset)) }
            let waiting = switching(p)
            if let switchTo {
                for a in i.standby {
                    let (line, row) = standbyItem(p, a, waiting: waiting, switchTo: switchTo)
                    rows.append(row)
                    items.append(line)
                }
            }
            if let addAccount {
                let (line, row) = addAccountItem(p, waiting: waiting, add: addAccount)
                rows.append(row)
                items.append(line)
            }
        }
        fit(blocks: blocks, rows: rows)
        return items
    }
}

// MARK: - Fresh numbers

/// Keeps the menu's numbers from going stale: when the menu opens and a profile's numbers are no longer fresh (or it has
/// none), and every 13 minutes in the background while cl_quick runs (`backgroundCheck`, called by QCBackgroundReader's timer), a `claude` on that folder with nothing kept or loaded is asked `initialize` and
/// `get_usage` (Claude Code's own sign-in; nothing goes to a model; no Keychain, no token) and stopped as soon as it has
/// answered (its input closed, then SIGTERM, then SIGKILL). One at a time, at most one try per profile every few
/// minutes (3, and up to 15 after tries that got no numbers: `wait`), so opening the menu again and again starts nothing more. A profile with no account signed in, or whose
/// sign-in is broken, is left alone. The answer is kept as a report after a chat answer is (ProfileStore.record).
///
/// Before it asks it looks at what this Mac's other usage readers know of the same account (SharedUsage: cl_audit's numbers,
/// when it has any): recent ones there do, and nothing is asked. Else the ask is made once for all of them, by agent-usage's
/// library; cl_quick's own (ShortAsk) is for an account the exchange can't be sure of.
final class QCMenuUsageRefresher {
    static let shared = QCMenuUsageRefresher()
    /// A profile is tried at most this often, answered or not (longer after tries that got no numbers: `wait`).
    static let retryAfter: TimeInterval = 3 * 60
    /// The longest wait between tries after tries that got no numbers or no answer in time.
    static let retryMax: TimeInterval = 15 * 60
    /// A `claude` that hasn't answered by then is ended. Claude Code's usage answer can take 20 to 25 seconds, so a good
    /// but slow one is waited for.
    static var giveUp: TimeInterval = 40      // (var: the checks shorten it)

    /// Where `claude` is (looked for off the main thread, kept once found). The checks replace it.
    var findClaude: (@escaping (String?) -> Void) -> Void = { done in
        DispatchQueue.global(qos: .utility).async { let p = ClaudeFinder.find()?.path; DispatchQueue.main.async { done(p) } }
    }
    /// The folder `claude` runs in for a profile: its quick chat work folder (the checks give it one of their own).
    var workFolder: (Profile) -> String = { $0.workFolder }
    /// Told as an ask of Claude Code starts and as a try ends (the checks count them).
    var onStart: (String) -> Void = { _ in }
    var onEnd: (String) -> Void = { _ in }
    /// The readings this Mac's usage readers share: looked at before each ask, which is then made once for all of them (the checks
    /// give one of their own).
    var exchange: SharedUsage = .shared

    /// How old a profile's numbers may be for a try to be left out, by who wants it: an open menu, or the background read.
    private enum Wants { case menu, background
        var maxAge: TimeInterval { self == .menu ? QuickChatLevel.ages.freshFor : QCBackgroundDue.after }
    }
    private var wants: [String: Wants] = [:]
    /// Remove cl_quick data… has stopped it: nothing starts any more.
    private var stopped = false

    private var queue: [String] = []
    private var running: String?
    private var claudePath: String?
    private var lastTried: [String: Date] = [:]
    /// What `lastTried` was before the try now waiting or running.
    private var triedBefore: [String: Date] = [:]
    /// When a profile's last try ended with no numbers (kept in memory only: after a restart it is not known). The menu says "Last
    /// refresh failed" (numbers still recent) or "· the last read failed" (old ones) from it, or the reason's words (`reasons`).
    /// A try that ends with numbers clears it.
    /// (stamped with when the try started, not when it ended: numbers that a chat answer brought while it ran are newer than the
    /// failure and don't read "Last refresh failed".)
    private var failures: [String: Date] = [:]
    /// Why the last try failed (QCReadFailure), beside `failures` and cleared with it: Claude Code answered with no numbers, no
    /// answer in time, or anything else (an error answer, no sign-in, `claude` ended or wasn't found). Memory only.
    private var reasons: [String: QCReadFailure] = [:]
    /// How many tries in a row ended with no numbers or no answer in time (a slow or empty usage answer); numbers clear it.
    private var slow: [String: Int] = [:]
    /// When the try now running began.
    private var startedAt: [String: Date] = [:]
    /// Profiles to read at every menu open for a while whatever their numbers' age, by the time Use a week reset… was clicked.
    private var again: [String: Date] = [:]
    /// How long after the click every menu open reads the profile again (Claude Code's Yes / No may stay open that long).
    static let againFor: TimeInterval = 10 * 60

    /// Told when a profile starts or stops being read (an open menu's blocks say "Reading now…" meanwhile).
    let changed = PassthroughSubject<Void, Never>()

    /// Each menu open in the next 10 minutes reads this profile's numbers again (once per open), even if they are under 5
    /// minutes old and it was tried a minute ago: a reset used in Claude Code's window changes them, and when it is used (the
    /// Yes may come minutes after the click) is only known by asking. Nothing is read now (the background read goes by its own rule); a profile
    /// with no account signed in, or a broken sign-in, is still left alone. After the 10 minutes the mark is dropped.
    func readAgain(_ id: String, now: Date = Date()) {
        again[id] = now
        lastTried[id] = nil
    }

    /// Whether a menu open now reads this profile again whatever its numbers' age (`readAgain`, within 10 minutes).
    func readsAgain(_ id: String, now: Date = Date()) -> Bool {
        guard let t = again[id] else { return false }
        return now.timeIntervalSince(t) <= Self.againFor
    }

    /// Whether a profile's numbers are being asked for now, or waiting their turn.
    func reading(_ id: String) -> Bool { running == id || queue.contains(id) }

    /// When the profile's last try (that began then) ended with no answer; nil: it ended with one, or none has ended since cl_quick started.
    func lastFailure(_ id: String) -> Date? { failures[id] }

    /// Why that try failed; nil with no failure on record.
    func lastFailureWhy(_ id: String) -> QCReadFailure? { failures[id] == nil ? nil : reasons[id] ?? .other }

    /// The last failed ask of Claude Code for the profile's account, cl_quick's own or, when that is later, one on record with the
    /// readings this Mac shares (another program's, or cl_quick's from before it was started again); nil: none is known.
    func failure(of p: Profile, store: ProfileStore = .shared) -> (at: Date, why: QCReadFailure)? {
        let own = failures[p.id].map { (at: $0, why: reasons[p.id] ?? .other) }
        guard let c = store.sharedReading(of: p)?.reading.asked, let why = c.failure else { return own }
        return own.map { $0.at >= c.checkedAt.date } == true ? own : (c.checkedAt.date, why)
    }

    /// Stops for good (Remove cl_quick data…): what waits its turn is dropped and nothing starts any more. One under way ends as its
    /// `claude` does.
    func stop() { stopped = true; queue = [] }
    /// Holds while a `claude` that cl_quick asks by itself runs (one asked with the other programs is the exchange's: `settle` there).
    let asking = DispatchGroup()

    /// How long after a try the next one may start: `retryAfter`, doubled for each try in a row that got no numbers or no answer
    /// in time (3, 6, 12, then 15 minutes), so a slow or empty usage answer isn't asked for again and again; numbers bring it back
    /// to `retryAfter`. This is the menu's own wait: the least gap between two reads the menu starts for one profile (Use a week
    /// reset… reads at every open for 10 minutes whatever it says). The background read (`backgroundCheck`, every 13 minutes
    /// of the numbers' age or of the last try's start) ignores it, so opening the menu can still try sooner than it, and it
    /// never holds a background read back.
    func wait(_ id: String) -> TimeInterval {
        guard let n = slow[id], n > 0 else { return Self.retryAfter }
        return min(Self.retryMax, Self.retryAfter * pow(2, Double(min(n, 8))))
    }

    /// Whether a profile's numbers are worth asking for now.
    func needs(_ p: Profile, store: ProfileStore = .shared, now: Date = Date()) -> Bool {
        guard p.enabled, ClaudeFolder.account(p.path) != nil, store.signInProblem(p) == nil else { return false }
        guard running != p.id, !queue.contains(p.id) else { return false }
        if isHeld(p, store: store, now: now) { return false }
        if readsAgain(p.id, now: now) { return true }      // a reset may have been used meanwhile: asked for whatever the numbers' age
        if let t = lastTried[p.id], now.timeIntervalSince(t) < wait(p.id) { return false }
        // none yet, or no longer fresh (QuickChatLevel.ages): asked for again
        return store.level(of: p)?.age(now) != .fresh
    }

    /// Claude told one of the user's programs to try this account again later, and it isn't later yet (a word from another program
    /// counts for 10 minutes at most): asked by nobody meanwhile, a click on Use a week reset… or not.
    private func isHeld(_ p: Profile, store: ProfileStore, now: Date) -> Bool { store.sharedReading(of: p)?.reading.busyUntil(now) != nil }

    /// Whether a read in the background is due for a profile (BackgroundReads.swift): its numbers are 13 minutes old or more
    /// (or it has none), counted from the later of the numbers' time and the start of the last try (the menu's or a
    /// background one), whatever the last tries brought; never the menu-open wait (`wait`), which is the menu's own. Nothing
    /// for a profile that is disabled, being read or waiting its turn, with no account signed in, or whose sign-in is broken.
    func backgroundDue(_ p: Profile, store: ProfileStore = .shared, now: Date = Date()) -> Bool {
        guard p.enabled, running != p.id, !queue.contains(p.id) else { return false }
        // (the cheap test first: the account is looked up in the profile's file only for one that is due)
        guard QCBackgroundDue.isDue(numbersAt: store.level(of: p)?.at, lastTryStartedAt: lastTried[p.id], now: now) else { return false }
        return ClaudeFolder.account(p.path) != nil && store.signInProblem(p) == nil && !isHeld(p, store: store, now: now)
    }

    /// The earliest date any enabled signed-in profile next becomes due for a background read (`now` when already due;
    /// nil when no profile is eligible). Used by `QCBackgroundReader` to arm a single one-shot timer instead of polling.
    func nextBackgroundDue(store: ProfileStore = .shared, now: Date = Date()) -> Date? {
        var earliest: Date?
        for p in store.profiles where p.enabled {
            guard ClaudeFolder.account(p.path) != nil, store.signInProblem(p) == nil else { continue }
            let lastTry = (running == p.id || queue.contains(p.id)) ? max(lastTried[p.id] ?? now, now) : lastTried[p.id]
            var due = QCBackgroundDue.dueAt(numbersAt: store.level(of: p)?.at, lastTryStartedAt: lastTry, now: now)
            if let busy = store.sharedReading(of: p)?.reading.busyUntil(now), busy > due { due = busy }
            if earliest == nil || due < earliest! { earliest = due }
        }
        return earliest
    }

    /// The timer's look (QCBackgroundReader): every due profile is queued and read one after the other, as after a menu
    /// open (the same ask, the same give-up, the same account rules), and the icon and an open menu follow as they follow
    /// that read. A profile that was removed leaves the schedule with its mark.
    func backgroundCheck(store: ProfileStore = .shared, now: Date = Date()) {
        let ids = Set(store.profiles.map(\.id))
        lastTried = lastTried.filter { ids.contains($0.key) }
        var queued = false
        for p in store.profiles where backgroundDue(p, store: store, now: now) { add(p.id, .background, now); queued = true }
        if queued { pump(store) }
    }

    private func add(_ id: String, _ who: Wants, _ now: Date) {
        guard !stopped else { return }
        queue.append(id); wants[id] = who
        triedBefore[id] = lastTried[id]
        lastTried[id] = now
    }

    /// The menu opened: ask for the numbers that are old, in the background, one profile at a time.
    func refresh(store: ProfileStore = .shared, now: Date = Date()) {
        // (the menu's blocks are built after this and read `reading` then: nothing to tell them yet)
        // marks past their 10 minutes, and those of profiles no longer in the store, are dropped
        let ids = Set(store.profiles.map(\.id))
        again = again.filter { ids.contains($0.key) && now.timeIntervalSince($0.value) <= Self.againFor }
        for p in store.profiles where needs(p, store: store, now: now) { add(p.id, .menu, now) }
        pump(store)
    }

    private func pump(_ store: ProfileStore) {
        guard running == nil, let id = queue.first else { return }
        queue.removeFirst()
        // (one disabled while it waited its turn is not asked for either, and is due as before once it is enabled again)
        guard let p = store.profile(id), p.enabled, ClaudeFolder.account(p.path) != nil else {
            lastTried[id] = triedBefore[id]
            changed.send()
            pump(store); return
        }
        running = id
        startedAt[id] = Date()
        // first what the other readers on this Mac know: numbers recent enough there, and nothing is asked
        exchange.prepare(p, store) { [weak self] route in
            guard let self, self.running == id else { return }
            // (disabled or removed meanwhile: nothing is asked)
            if store.profile(id)?.enabled != true || store.sharedReading(of: p) != nil && !self.wanted(p, store) { self.drop(id, store) }
            else { self.begin(p, route, store) }
        }
    }

    /// Ends the try under way as if it had never been: it asked nothing, or its profile was disabled or removed meanwhile. It holds no
    /// later one back and is no failure.
    private func drop(_ id: String, _ store: ProfileStore) {
        lastTried[id] = triedBefore[id]
        finish(id, store, .held)
    }

    /// Whether the profile whose turn it is still needs an ask, now that the shared readings are looked at.
    private func wanted(_ p: Profile, _ store: ProfileStore, now: Date = Date()) -> Bool {
        if isHeld(p, store: store, now: now) { return false }
        if readsAgain(p.id, now: now) { return true }
        guard let at = store.level(of: p)?.at else { return true }
        return now.timeIntervalSince(at) >= (wants[p.id] ?? .menu).maxAge
    }

    private func begin(_ p: Profile, _ route: SharedUsage.Route, _ store: ProfileStore) {
        guard !stopped else { finish(p.id, store, .held); return }
        let start = { [weak self] (path: String?) in
            guard let self, self.running == p.id else { return }
            // (disabled or removed while `claude` was looked for: it isn't started)
            if self.stopped || store.profile(p.id)?.enabled != true { self.drop(p.id, store); return }
            guard let path else { self.finish(p.id, store, .none(.other)); return }
            self.claudePath = path
            switch route {
            case .alone: self.askAlone(p, claude: path, store)
            case .together(let seat):
                let maxAge = (self.wants[p.id] ?? .menu).maxAge
                self.onStart(p.id)
                // (forced when one window alone is recent there: the library would take that for enough)
                let partly = store.level(of: p)?.at.map { Date().timeIntervalSince($0) >= maxAge } ?? false
                self.exchange.ask(p, seat: seat, claude: path, maxAge: maxAge, force: self.readsAgain(p.id) || partly, limit: Self.giveUp, store) {
                    [weak self] outcome in
                    guard let self, self.running == p.id else { return }
                    if store.profile(p.id)?.enabled != true { self.drop(p.id, store) } else { self.finish(p.id, store, outcome) }
                }
            }
        }
        if let path = claudePath, ClaudeFinder.isExecutable(path) { start(path) } else { findClaude(start) }
    }

    /// Asks Claude Code by cl_quick alone and keeps the answer for its own eyes: for an account the exchange can't be sure of
    /// (SharedUsage.Route.alone), so nobody else is told, and nobody else's numbers were there to use.
    private func askAlone(_ p: Profile, claude: String, _ store: ProfileStore) {
        let folder = workFolder(p)
        guard (try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)) != nil else { finish(p.id, store, .none(.other)); return }
        // the account the folder names as it starts (read now, not when the menu opened); the process's own word
        // (initialize) then says who it is
        var trail = ProcessTrail(launchedOn: ClaudeFolder.account(p.path))
        let env = ClaudeEnvironment.make(ProcessInfo.processInfo.environment, claude: claude,
                                         configDir: p.isDefaultFolder ? nil : p.path, traceless: true)
        let giveUp = Self.giveUp
        onStart(p.id)
        // the ask blocks until every answer came, `claude` ended or the time ran out (then it is stopped): off the main
        // thread; the answer is taken on the main queue, which an open menu's run loop serves too
        asking.enter()
        DispatchQueue.global(qos: .utility).async { [weak self, asking] in
            let answer = ShortAsk.ask(claude: claude, environment: env, folder: folder, limits: true, timeout: giveUp)
            asking.leave()
            DispatchQueue.main.async {
                guard let self, self.running == p.id else { return }
                // (disabled or removed while it was asked: its answer is kept nowhere, and none is no failure)
                if store.profile(p.id)?.enabled != true { self.drop(p.id, store); return }
                trail.said(SignedInAccount.process(answer.account.map { $0 as [String: Any] }))
                // kept for the account the numbers belong to (the kit's numbersBelongTo with the process's trail): an
                // answer that comes after the folder moved to another account stays that account's, never the new one's.
                // An error answer, or none, keeps nothing (and the try ended with no answer: `failures`, with its reason).
                var kept = false
                var why = Self.why(answer)
                if let u = answer.limits, let owner = AccountBook.numbersOwner(record: ClaudeFolder.account(p.path), trail: trail) {
                    var l = store.base(p.id, for: owner) ?? QuickChatLevel()
                    if l.apply(usage: u) { store.record(p.id, account: owner, l); kept = true }
                } else if answer.limits != nil {
                    why = .other        // numbers came for an account that is no longer the folder's: never said as "no numbers"
                }
                self.finish(p.id, store, kept ? .numbers : .none(why))
            }
        }
    }

    /// What an ask that ended with no numbers kept says went wrong (QCReadFailure): an answer to `get_usage` that came but
    /// held no limits (`limits` parsed, though nothing was kept from it): Claude Code had no numbers; no answer at all when
    /// the time ran out; anything else (an error answer, `claude` ended or couldn't start) the general one.
    static func why(_ a: ShortAsk.Answer) -> QCReadFailure {
        if a.limits != nil { return .noNumbers }
        return a.end == .timedOut && !a.limitsRefused ? .noAnswer : .other
    }

    /// `.numbers`: they came back and were kept; `.none`: the try failed, for that reason; `.held`: Claude Code wasn't asked, so what is
    /// known of the last ask stays. Numbers reset the wait before the next try; no numbers or no answer in time double it (`wait`).
    private func finish(_ id: String, _ store: ProfileStore, _ outcome: SharedUsage.Outcome) {
        guard running == id else { return }
        switch outcome {
        case .held: break
        case .numbers: failures[id] = nil; reasons[id] = nil; slow[id] = nil
        case .none(let why):
            failures[id] = startedAt[id] ?? Date()
            reasons[id] = why
            if why == .noNumbers || why == .noAnswer { slow[id] = (slow[id] ?? 0) + 1 }
        }
        startedAt[id] = nil
        running = nil
        onEnd(id)
        pump(store)
        changed.send()
    }
}
