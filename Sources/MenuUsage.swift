// MenuUsage: the menu bar item's menu, with each profile's usage drawn as cl_audit's menu draws it: the profile's name
// and a dot in the colour of its fuller limit, the account in use with a green lamp (its address blurred until the
// click shows it, as in the profile menu: MenuRow.swift), two bars ("5-hour", "Week") with their share and the time
// to the reset, a thin time bar above each used bar (how much of the limit's window has gone) and right after the limit's name
// a pace chip (ahead of pace, on pace, room to spare: ProfileCore's Pace, QCPaceBar and QCPaceBadge, cl_audit's look), and how old the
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
// background: cl_kit's short ask (ClaudeAsk) per profile, one at a time, sent `initialize` and `get_usage` and nothing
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

/// One profile's block in the menu, as words and numbers (the view draws it; the checks read it).
struct QCMenuProfile: Equatable {
    enum Account: Equatable {
        /// The account in use, by its address (drawn blurred until a click on it).
        case inUse(address: String)
        /// No account is signed in to the folder, or its sign-in stopped working: the line says so, no lamp, no usage.
        case problem(words: String)
    }

    struct Row: Equatable {
        /// "5h" or "wk".
        let id: String
        /// "5-hour" or "Week".
        let label: String
        /// The share used, 0…100; nil: not known now.
        let p: Double?
        /// "13%", "100%", "–".
        let share: String
        /// "in 1h 5m", "back at 15:28", or "".
        let resets: String
        /// Old numbers (more than 15 minutes: QuickChatLevel.ages' greyAfter): the bar is hatched and the share dimmed, with no time
        /// bar and no chip.
        var stale = false
        /// How much of the limit's window has gone (0–100, Pace.elapsed) when the menu was built; nil: no reset time known,
        /// old numbers, or no number now. The time bar is drawn from it and the pace said from it.
        var elapsed: Double? = nil
        /// The level's colour (cl_audit's: green, amber from 50%, red from 80%, crimson from 95%); grey when stale (drawn dimmed).
        var colour: NSColor { LevelInk.color(p, stale: stale) }
        /// The pace the chip after the limit's name shows (Pace.shown); nil: no chip.
        var pace: Pace.Verdict? { Pace.shown(used: p, elapsed: elapsed, stale: stale) }
        private var base: String { [label, share, resets].filter { !$0.isEmpty }.joined(separator: " ") }
        /// The row's words in the order they are drawn: the name, the chip's words, the share, the time to the reset.
        var text: String { [label, pace?.words ?? "", share, resets].filter { !$0.isEmpty }.joined(separator: " ") }
        /// What VoiceOver reads: the words, and how much of the window has gone with the pace ("Week 38% in 4d 3h, 41% of the
        /// window gone, on pace").
        var spoken: String {
            [base, Pace.spoken(used: p, elapsed: elapsed, stale: stale)].compactMap { $0 }.joined(separator: ", ")
        }
    }

    let id: String
    /// "Claude Main".
    let title: String
    /// The share the profile's dot shows (the fuller window); nil: grey, no numbers.
    let dotP: Double?
    /// "5-hour full · in 1h 5m", in crimson at the header's right, while a limit holds the account back (numbers that are not old
    /// look the same); for old numbers just "Week full" (`headNote` adds their age in amber).
    let fullNote: String?
    let account: Account
    /// The two windows; empty with no numbers.
    let rows: [Row]
    /// The account in use has no numbers yet (or none that still say anything): one muted line instead of the bars.
    let noUsage: Bool
    /// The line under the bars, always there with numbers: the muted "Updated 14:02 · 12 min ago"; for old numbers the amber
    /// "Numbers from 14:02 · the last read failed", "· reading now…" while a read runs, or the time alone when it isn't known
    /// whether the last try failed (QCOldNumbers).
    var updated: String?
    /// The muted line when `noUsage`: "No usage yet", or "Reading now…" while numbers are being asked for.
    var noUsageText = Self.noUsageWords
    /// The numbers are old (more than 15 minutes): hatched bars, dimmed shares, the age in amber at the header's right, the
    /// amber line under the bars; no time bar and no chip.
    var old = false
    /// "43 min old": at the header's right in amber while the numbers are old (nil: not old, or no read time was kept).
    var oldAge: String? = nil
    /// The time inside `updated`'s amber line ("14:02"), drawn a little brighter.
    var updatedTime: String? = nil
    /// "Last refresh failed": under `updated` while the numbers are still recent and the last try ended with no answer.
    var failedLine: String? = nil
    /// `updated` says a read is under way ("· reading now…"); `idleUpdated` is what it says otherwise.
    var reading = false
    var idleUpdated: String? = nil
    /// When the numbers shown were read, and whether the last try to read them ended with no answer after that: what
    /// `idleUpdated` is made from (`readEnded` makes it again).
    var readAt: Date? = nil
    var failed = false
    /// Why the last try failed, when it did (QCReadFailure): the amber line and "Last refresh failed" say it in its words.
    var why: QCReadFailure = .other
    /// The menu gives this profile "Use a week reset…" under its bars: the account in use is signed in and the numbers
    /// shown (last known ones too) say what the kit's WeekReset.wanted says: the week at 95% or more (as shown, rounded), or
    /// a limit on the week (or one that names no window) holds the account back; a 5-hour limit alone doesn't count (a weekly
    /// reset doesn't clear it). Never with no numbers, signed out or a sign-in problem. cl_quick knows no count of resets:
    /// Claude Code does (QCLimitReset).
    var offersReset = false
    /// "API key · $12.40 this month": the last line of the block, only while the profile has an API key (nil: none).
    var keyLine: String? = nil

    static let noUsageWords = "No usage yet"
    /// Said while QCMenuUsageRefresher asks Claude Code for this profile's numbers (it starts as the menu opens).
    static let readingWords = "Reading now…"

    /// "Claude Main"; a name that starts with Claude as it is.
    static func title(_ name: String) -> String { name.lowercased().hasPrefix("claude") ? name : "Claude " + name }

    /// The address as words (VoiceOver, the checks): masked. On screen it is blurred everywhere, masked only as words.
    var accountWords: String {
        switch account {
        case .inUse(let a): return AddressPrivacy.words(a) + " · in use"
        case .problem(let w): return w
        }
    }

    /// What the header says at its right: a limit's words ("Week full · in 2d 3h", crimson); for old numbers their age in amber after
    /// it ("Week full · 2 h 10 min old", or "43 min old" alone).
    var headNote: String? {
        guard old else { return fullNote }
        let parts = [fullNote, oldAge].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Every line the block shows, top to bottom, with the address masked.
    var lines: [String] { words(rows.map(\.text)) }

    private func words(_ rowWords: [String]) -> [String] {
        var l = [title + (headNote.map { "  " + $0 } ?? ""), accountWords]
        if noUsage { l.append(noUsageText) }
        l += rowWords
        if let updated { l.append(updated) }
        if let failedLine { l.append(failedLine) }
        if let keyLine { l.append(keyLine) }
        return l
    }

    /// The same words for VoiceOver, each row with how much of its window has gone and the pace.
    var spoken: String { words(rows.map(\.spoken)).joined(separator: ". ") }

    /// What sets the block's height (see QCMenuUsageBlock.height): a live update that changes it waits for the next time
    /// the menu opens (but for the reading words: `notReading`; and a failed-try line that goes: `fits`). The header note doesn't
    /// (but its width does: QCMenuUsageBlock.reload).
    /// (the API key's line, when there is one, adds a last entry: a key added or removed while the menu is open waits too)
    var shape: [Int] { [rows.count, noUsage ? 1 : 0, updated == nil ? 0 : 1, failedLine == nil ? 0 : 1] + (keyLine == nil ? [] : [1]) }

    /// Whether this block can take the place of `current` in an open menu, which can't change a row's height: the same shape, or
    /// the same but for the failed-try line, which went (a fresh answer): the block then keeps its height, with the line's room
    /// left blank.
    func fits(in current: QCMenuProfile) -> Bool {
        shape == current.shape || ((keyLine == nil) == (current.keyLine == nil) && Array(shape.prefix(3)) == Array(current.shape.prefix(3))
                                   && failedLine == nil && current.failedLine != nil)
    }

    /// Whether it says fresh numbers are being read.
    var isReading: Bool { noUsageText == Self.readingWords || reading }

    /// The same block, no longer saying a read is under way: "Reading now…" back to "No usage yet", "Numbers from 14:02 · reading
    /// now…" back to what it says otherwise. What an open menu shows when the read ended with an answer that changes the block's
    /// height (the numbers then wait for the next time it opens; the words mustn't say it is still reading).
    var notReading: QCMenuProfile { readEnded(failed: failed, why: why) }

    /// `notReading`, saying of the last try what is known now (`failed`: it ended with no answer, `why` for what reason): the
    /// amber line is made again from the time the numbers were read, so a read that ended with an answer doesn't leave "the last
    /// read failed" showing from the try before.
    func readEnded(failed now: Bool, why reason: QCReadFailure = .other) -> QCMenuProfile {
        var m = self
        if m.noUsageText == Self.readingWords { m.noUsageText = Self.noUsageWords }
        if m.reading {
            m.reading = false
            m.failed = now
            m.why = reason
            m.updated = QCOldNumbers.line(from: m.readAt, failed: now, why: reason, reading: false)
            m.idleUpdated = m.updated
        }
        return m
    }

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
            // number or one that says nothing now (Pace.shown)
            let gone = !old && p != nil ? Pace.elapsed(at, id == "5h" ? Pace.fiveHourWindow : Pace.weeklyWindow, now: now) : nil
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

extension Pace.Verdict {
    /// The badge's colours for the pace.
    var tone: QCPaceTone { self == .ahead ? .ahead : self == .spare ? .spare : .even }
}

// MARK: - The view

/// A profile's block in the menu: drawn by hand (like the profile menu's row, QCProfileMenuRow), so the address can be
/// blurred until a click on it (the pointer on it shows nothing). A click anywhere else, or on the address once it reads, opens the quick chat on that profile (what the profile's line in
/// this menu always did). While the menu is open the numbers follow the store (a refresh that finishes), when that
/// doesn't change the block's height.
final class QCMenuUsageBlock: NSView {
    private(set) var model: QCMenuProfile
    /// Reads the block again (the store's numbers now); nil: it never changes.
    var provider: (() -> QCMenuProfile)?
    let pick: () -> Void
    /// A click has shown the address (it blurs again when the pointer leaves it, the menu closes or the pointer is cut off).
    var revealed: Bool { reveal.on }
    private var reveal = AddressClickReveal(counter: QCProfileMenuRow.hoverCount)
    /// The address is drawn readable: a click has shown it, or addresses are not blurred (AddressPrivacy).
    var sharp: Bool { revealed || !AddressPrivacy.shared.blur }
    private var watch: AnyCancellable?

    static let padX: CGFloat = 14, top: CGFloat = 7, bottom: CGFloat = 8, joinedBottom: CGFloat = 1
    static let headH: CGFloat = 18, accountH: CGFloat = 17, rowH: CGFloat = 16, rowGap: CGFloat = 3, noteH: CGFloat = 15
    static let dotSize: CGFloat = 7, textGap: CGFloat = 13
    static let barW: CGFloat = 110, barH: CGFloat = 5, shareW: CGFloat = 36, colGap: CGFloat = 8
    /// Where the used bar's top is in its 16 pt row: the time bar takes the row's top 3 pt, then a 3 pt gap (0–3, gap, 6–11).
    static let barTop: CGFloat = QCPaceBar.height + QCPaceBar.gap
    static let titleFont = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
    static let noteFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    static let accountFont = NSFont.systemFont(ofSize: 11)
    /// The time inside the amber line ("14:02") is drawn in this, a little brighter than the words around it.
    static let timeFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    static let rowFont = NSFont.systemFont(ofSize: 11)
    static let shareFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
    static let resetFont = NSFont.systemFont(ofSize: 10.5)
    static let minWidth: CGFloat = 300

    init(_ model: QCMenuProfile, joined: Bool = false, pick: @escaping () -> Void) {
        self.model = model; self.pick = pick
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width(model), height: Self.height(model, joined: joined)))
        autoresizingMask = [.width]
        toolTip = "Open the quick chat on \(model.title.replacingOccurrences(of: "Claude ", with: ""))"
        setAccessibilityElement(true)
        setAccessibilityRole(.menuItem)
    }
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// What VoiceOver reads, worked out on each call (so a change of the Blur addresses setting reaches it).
    override func accessibilityLabel() -> String? { model.spoken }

    override var isFlipped: Bool { true }

    // MARK: size

    private static func w(_ s: String, _ f: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f]).width) }
    /// Measures the room an address is given: the stand-in's while the blur is on, whatever the address (nothing moves when it is revealed).
    private static let sizer = AddressInk(font: QCProfileMenuRow.addressFont)
    /// Draws the address (its own text while it is readable, else the stand-in blurred).
    private let ink = AddressInk(font: QCProfileMenuRow.addressFont)

    /// The room the times to the resets take: the longest, at least 64.
    static func resetColumn(_ m: QCMenuProfile) -> CGFloat { max(m.rows.map { w($0.resets, resetFont) }.max() ?? 0, 64) }
    /// The name column: the widest name ("5-hour"), 6 pt, and the widest of the three chips. It is reserved in every row and every
    /// state (a chip shows or not), so the bars line up and a block is as wide with the numbers fresh, old, with no reset time or
    /// just reset: a fresh answer that brings chips is taken in place in an open menu and the menu never changes width as the
    /// numbers do (docs/design/usage-pace-harmonize-sketch.html, H: 36 + 6 + 86 = 128 pt).
    static let labelW = max(w("5-hour", rowFont), w("Week", rowFont))
    static let widestChip = [Pace.Verdict.ahead, .onPace, .spare].map { QCPaceBadge.width($0.words) }.max() ?? 0
    static let nameColumn = labelW + QCPaceBadge.nameGap + widestChip
    /// Where the chips start: right after the name, one x for every row.
    static let chipX = padX + labelW + QCPaceBadge.nameGap
    /// Where the bars start: after the name column.
    static let barX = padX + nameColumn + colGap

    /// The amber line's pieces as they are drawn: the words before the time, the time (semibold), the words after it.
    static func amberPieces(_ m: QCMenuProfile) -> [(text: String, font: NSFont, isTime: Bool)] {
        guard let updated = m.updated else { return [] }
        guard let t = m.updatedTime, let r = updated.range(of: t) else { return [(updated, accountFont, false)] }
        return [(String(updated[..<r.lowerBound]), accountFont, false), (t, timeFont, true), (String(updated[r.upperBound...]), accountFont, false)]
    }

    /// The least width that shows it all (nothing is cut): the widest of the header, the account line, the rows, the note.
    static func width(_ m: QCMenuProfile) -> CGFloat {
        let head = padX + textGap + w(m.title, titleFont) + (m.headNote.map { 16 + w($0, noteFont) } ?? 0) + padX
        let account: CGFloat
        switch m.account {
        case .inUse(let a): account = padX + textGap + sizer.room(for: a, blur: AddressPrivacy.shared.blur) + w(" · in use", accountFont) + padX
        case .problem(let words): account = padX + textGap + w(words, accountFont) + padX
        }
        let rows = m.rows.isEmpty ? 0 : barX + barW + colGap + shareW + colGap + resetColumn(m) + padX
        // (the amber line has a dot before it, as the account line has its lamp, and the account line's size of type, its time semibold)
        let amber = amberPieces(m).reduce(CGFloat(0)) { $0 + w($1.text, $1.font) }
        // (one value per line of the note: as one expression, CI's Swift 6.3.3 gives up type-checking it)
        let updatedLine: CGFloat = m.updated.map { (text: String) -> CGFloat in
            m.old ? padX + textGap + amber + padX : padX + w(text, resetFont) + padX
        } ?? 0
        let failedLine: CGFloat = m.failedLine.map { (text: String) -> CGFloat in padX + w(text, resetFont) + padX } ?? 0
        let keyLine: CGFloat = m.keyLine.map { (text: String) -> CGFloat in padX + w(text, resetFont) + padX } ?? 0
        let noUsageLine: CGFloat = m.noUsage ? padX + w(m.noUsageText, accountFont) + padX : 0
        let note: CGFloat = max(updatedLine, failedLine, keyLine, noUsageLine)
        return max(minWidth, head, account, rows, note)
    }

    /// `joined`: standby rows follow the block in its group, which then ends a little closer to them.
    static func height(_ m: QCMenuProfile, joined: Bool = false) -> CGFloat {
        content(m) + (joined ? joinedBottom : bottom)
    }

    /// The block's height without its bottom margin: where its last line ends.
    private static func content(_ m: QCMenuProfile) -> CGFloat {
        var h = top + headH + accountH
        if m.noUsage { h += rowGap + rowH }
        if !m.rows.isEmpty { h += 4 + CGFloat(m.rows.count) * rowH + CGFloat(m.rows.count - 1) * rowGap }
        if m.updated != nil { h += 3 + noteH }
        if m.failedLine != nil { h += noteH }
        if m.keyLine != nil { h += (m.updated == nil && m.rows.isEmpty ? rowGap : 0) + noteH }
        return h
    }

    // MARK: where things are

    private var accountY: CGFloat { Self.top + Self.headH }
    private func rowY(_ i: Int) -> CGFloat { accountY + Self.accountH + 4 + CGFloat(i) * (Self.rowH + Self.rowGap) }
    private var addressWidth: CGFloat {
        if case .inUse(let a) = model.account { return Self.sizer.room(for: a, blur: AddressPrivacy.shared.blur) }
        return 0
    }
    /// The text drawn for the account's address now: its own while it is readable, else the stand-in.
    var drawnAddress: String? {
        if case .inUse(let a) = model.account { return AddressText.drawn(address: a, revealed: sharp, blur: true) }
        return nil
    }
    /// Where the address is drawn: after the lamp, on the account line.
    var addressRect: NSRect {
        NSRect(x: Self.padX + Self.textGap, y: accountY, width: addressWidth, height: Self.accountH)
    }

    // MARK: the pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with e: NSEvent) { hover(at: convert(e.locationInWindow, from: nil)) }
    override func mouseMoved(with e: NSEvent) { hover(at: convert(e.locationInWindow, from: nil)) }
    override func mouseExited(with e: NSEvent) { hover(at: nil) }

    /// Whether a point is on the address (with a 3 pt margin).
    func onAddress(_ p: NSPoint) -> Bool { addressWidth > 0 && addressRect.insetBy(dx: -3, dy: -3).contains(p) }

    /// The pointer at a point of the block (nil: it left). Resting on the address shows nothing but the pointing hand;
    /// leaving the address ends a click's reveal.
    func hover(at p: NSPoint?) {
        let over = p.map(onAddress) ?? false
        let ended = reveal.pointer(over: over)
        reveal.hand(over && AddressPrivacy.shared.blur && !revealed)
        if ended { needsDisplay = true }
    }

    /// A click is a release on the block: one released outside it (the press was on it) does nothing.
    override func mouseUp(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if bounds.contains(p) { click(at: p) }
    }

    /// A click at a point of the block: on a blurred address that is not shown yet it shows it (the menu stays open);
    /// anywhere else, or on the address once it reads, it is the block's click (`press`).
    func click(at p: NSPoint) {
        if reveal.click(onAddress: onAddress(p), blurred: AddressPrivacy.shared.blur) {
            reveal.hand(false)
            needsDisplay = true
            return
        }
        press()
    }

    /// A click: the menu closes and the quick chat opens on the profile.
    func press() { closeMenuThen(pick) }

    override func accessibilityPerformPress() -> Bool { press(); return true }

    // MARK: live numbers

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // the menu closed (a menu item's view has a window only while the menu shows): a click's reveal ends
        if window == nil { reveal.reset(); reveal.hand(false); needsDisplay = true }
        guard window != nil, let provider else { watch = nil; return }
        // the store says it will change before it has: read it once it has. A read that ends with no answer changes no
        // numbers, only "Reading now…" / "· reading now…" back to what the block said before, and perhaps "the last read failed": the refresher says so.
        watch = ProfileStore.shared.$levels.map { _ in () }.merge(with: ProfileStore.shared.$sharedReadings.map { _ in () }, QCMenuUsageRefresher.shared.changed).sink { [weak self] _ in
            DispatchQueue.main.async { guard let self else { return }; self.reload(provider()) }
        }
    }

    /// New numbers for the block, in place: only when its height stays (a menu doesn't take a row that changes size)
    /// and it still fits the width the menu gave it (a header note that grew would be cut). A fresh answer that takes a
    /// "Last refresh failed" line away is taken too: the block keeps its height, the line's room blank (QCMenuProfile.fits).
    /// An answer that changes the height waits for the next time the menu opens, but once the read is over the block
    /// stops saying "Reading now…" (QCMenuProfile.readEnded), and says of the last try what the new numbers' block says: an
    /// answer that arrived clears "the last read failed". The same when the new block is too wide for the menu.
    func reload(_ m: QCMenuProfile) {
        let takes = m.fits(in: model) && Self.width(m) <= frame.width
        let next = takes ? m : m.isReading ? model : model.readEnded(failed: m.failed, why: m.why)
        guard next != model, Self.width(next) <= frame.width else { return }
        model = next
        needsDisplay = true
    }

    // MARK: drawing

    /// A line of text with its middle at `midY` (the standby rows draw theirs the same way).
    static func drawText(_ s: String, _ font: NSFont, _ color: NSColor, x: CGFloat, midY: CGFloat) {
        let size = (s as NSString).size(withAttributes: [.font: font])
        (s as NSString).draw(at: NSPoint(x: x, y: midY - size.height / 2), withAttributes: [.font: font, .foregroundColor: color])
    }
    private func text(_ s: String, _ font: NSFont, _ color: NSColor, x: CGFloat, midY: CGFloat) { Self.drawText(s, font, color, x: x, midY: midY) }
    private func textRight(_ s: String, _ font: NSFont, _ color: NSColor, right: CGFloat, midY: CGFloat) {
        text(s, font, color, x: right - Self.w(s, font), midY: midY)
    }

    /// The account in use's lamp in the lamp column (a standby row's hollow one is MenuRows': `.hollowLamp`).
    static func drawLamp(_ color: NSColor, glow: Bool = false, midY: CGFloat) {
        let r = NSRect(x: padX, y: midY - dotSize / 2, width: dotSize, height: dotSize)
        NSGraphicsContext.saveGraphicsState()
        if glow {
            let s = NSShadow()
            s.shadowColor = color.withAlphaComponent(0.7); s.shadowBlurRadius = 3; s.shadowOffset = .zero
            s.set()
        }
        color.setFill()
        NSBezierPath(ovalIn: r).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
    private func lamp(_ color: NSColor, glow: Bool, midY: CGFloat) { Self.drawLamp(color, glow: glow, midY: midY) }

    /// A limit's bar: a faint track and the share in its level's colour, fading in from 70% at its left end (crimson whole); for old
    /// numbers (`stale`) the share hatched, as cl_audit's old bars are (QCOldLook).
    private func bar(_ r: NSRect, p: Double?, stale: Bool) {
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
        guard let p, p > 0 else { return }
        let w = max(r.height, r.width * CGFloat(min(100, p)) / 100)
        let fill = NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.minY, width: w, height: r.height), xRadius: r.height / 2, yRadius: r.height / 2)
        if stale { QCOldLook.hatch(fill, dark: QCMenuLook.dark); return }
        let c = LevelInk.color(p, stale: false)
        NSGradient(starting: c.withAlphaComponent(c == LevelInk.crimson ? 1 : 0.7), ending: c)?.draw(in: fill, angle: 0)
    }

    /// The amber line under old numbers: a dot, then the words in amber with the time a little brighter.
    private func oldLine(_ m: QCMenuProfile, midY: CGFloat) {
        let c = QCOldLook.line(dark: QCMenuLook.dark)
        lamp(c.dot, glow: true, midY: midY)
        var x = Self.padX + Self.textGap
        for piece in Self.amberPieces(m) where !piece.text.isEmpty {
            Self.drawText(piece.text, piece.font, piece.isTime ? c.time : c.text, x: x, midY: midY)
            x += (piece.text as NSString).size(withAttributes: [.font: piece.font]).width
        }
    }

    override func draw(_ dirty: NSRect) {
        let m = model
        let x0 = Self.padX
        // the header: the profile's dot (the colour of its fuller limit), its name, and a full limit at the right
        let headMid = Self.top + Self.headH / 2
        lamp(LevelInk.color(m.dotP, stale: false), glow: false, midY: headMid)
        text(m.title, Self.titleFont, .labelColor, x: x0 + Self.textGap, midY: headMid)
        if let note = m.headNote {
            textRight(note, Self.noteFont, m.old ? QCOldLook.amber(dark: QCMenuLook.dark) : LevelInk.crimson, right: bounds.width - Self.padX, midY: headMid)
        }
        // the account in use: a green lamp, the address (blurred until a click on it), "· in use"
        let accMid = accountY + Self.accountH / 2
        switch m.account {
        case .inUse(let address):
            lamp(.systemGreen, glow: true, midY: accMid)
            let a = addressRect
            ink.draw(address: address, readable: sharp, color: .secondaryLabelColor, x: a.minX, midY: accMid, blur: AddressPrivacy.shared.blur)
            text(" · in use", Self.accountFont, .secondaryLabelColor, x: a.maxX, midY: accMid)
        case .problem(let words):
            lamp(.tertiaryLabelColor, glow: false, midY: accMid)
            text(words, Self.accountFont, .secondaryLabelColor, x: x0 + Self.textGap, midY: accMid)
        }
        if m.noUsage {
            text(m.noUsageText, Self.accountFont, .tertiaryLabelColor, x: x0, midY: accountY + Self.accountH + Self.rowGap + Self.rowH / 2)
        }
        // the two bars: name, the pace chip right after it, bar (with the thin time bar above it), share (in its level's colour) and
        // the time to the reset
        for (i, r) in m.rows.enumerated() {
            let y = rowY(i), mid = y + Self.rowH / 2
            text(r.label, Self.rowFont, .labelColor, x: x0, midY: mid)
            // the chip, left-aligned after the name so the chips line up (its column is reserved whether one shows or not)
            if let pace = r.pace {
                QCPaceBadge.draw(pace.words, tone: pace.tone, x: Self.chipX, midY: mid)
            }
            // the time bar takes the row's top 3 pt (0–3) and the used bar sits 3 pt below it (6–11): inside the row's 16 pt
            let used = NSRect(x: Self.barX, y: y + Self.barTop, width: Self.barW, height: Self.barH)
            if let e = r.elapsed { QCPaceBar.draw(in: QCPaceBar.rect(above: used), elapsed: e) }
            bar(used, p: r.p, stale: r.stale)
            let sx = Self.barX + Self.barW + Self.colGap
            // (old numbers' share is dimmed, whatever its level)
            let shareColour = r.stale ? QCOldLook.dim(dark: QCMenuLook.dark) : r.p == nil ? NSColor.secondaryLabelColor : r.colour
            textRight(r.share, Self.shareFont, shareColour, right: sx + Self.shareW, midY: mid)
            let rx = sx + Self.shareW + Self.colGap
            text(r.resets, Self.resetFont, .secondaryLabelColor, x: rx, midY: mid)
        }
        // under the bars: the muted "Updated 14:02 · 12 min ago" (and "Last refresh failed" under it), or for old numbers the one
        // amber line; always there with numbers, so the block's height does not change when an answer arrives
        if let updated = m.updated {
            let y = rowY(max(0, m.rows.count - 1)) + Self.rowH + 3
            let mid = y + Self.noteH / 2
            if m.old { oldLine(m, midY: mid) }
            else { text(updated, Self.resetFont, NSColor.labelColor.withAlphaComponent(0.4), x: x0, midY: mid) }
            if let failed = m.failedLine { text(failed, Self.resetFont, NSColor.labelColor.withAlphaComponent(0.62), x: x0, midY: mid + Self.noteH) }
        }
        // the last line: what the profile's API key has cost through cl_quick this month (only while the profile has a key)
        if let key = m.keyLine {
            text(key, Self.resetFont, NSColor.labelColor.withAlphaComponent(0.4), x: x0, midY: Self.content(m) - Self.noteH / 2)
        }
    }

    // (the blurred stand-in is made once per colour by `ink`, and made again if the appearance changes: its colour is the system's)
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        ink.reset()
        needsDisplay = true
    }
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

    /// Every profile as the store has it now: the account in use and its numbers (a standby account's never).
    static func infos(_ store: ProfileStore = .shared) -> [Info] {
        store.profiles.map { info($0, store) }
    }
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
    /// does nothing. The address is MenuRows': its stand-in blurred until a click on it shows it (ClickRevealAccountRow; never
    /// the real text, and never because of the pointer or the arrow keys).
    static func standbyRow(address: String, waiting: Bool) -> MenuAccountRow {
        MenuAccountRow(address: address, inUse: false, tag: " · standby", hint: "Switch…", enabled: !waiting, dimmed: true, marker: .hollowLamp,
                       waiting: waiting)
    }

    /// A standby account's row (MenuRows' MenuAccountRowView inside quick_ui's ClickRevealAccountRow), in its profile's group: a
    /// click on its blurred address shows the address and keeps the menu open; a click anywhere else on it (or on the address once
    /// it reads) asks the switch
    /// question (AccountSwitcher.confirmAndSwitch: what it moves, then Claude Code's sign-in in Terminal). Nothing new happens
    /// here: it is the path the chat's and Settings' Switch… take. Off while a sign-in for the profile is waited for.
    /// The item's title and action stay for VoiceOver, the menu's type-ahead and Return (the title has the address masked).
    static func standbyItem(_ p: Profile, _ a: KnownAccount, waiting: Bool, columns: MenuRowColumns = .bar,
                            switchTo: @escaping (Profile, KnownAccount) -> Void) -> (NSMenuItem, ClickRevealAccountRow) {
        // the menu was built some time ago: the question is asked only if the account is still on standby
        let item = ClickRevealAccountRow.item(standbyRow(address: a.email, waiting: waiting), columns: columns,
                                              addressFont: MenuAccountRowView.quickAddressFont, counter: QCProfileMenuRow.hoverCount) {
            if allowSwitch(p, a) { switchTo(p, a) }
        }
        return (item, item.view as! ClickRevealAccountRow)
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
/// none), and every 13 minutes in the background while cl_quick runs (`backgroundCheck`, called by QCBackgroundReader's timer), cl_kit's short ask (ClaudeAsk: a `claude` on that folder with nothing kept or loaded) is asked `initialize` and
/// `get_usage` (Claude Code's own sign-in; nothing goes to a model; no Keychain, no token) and stopped as soon as it has
/// answered (its input closed, then SIGTERM, then SIGKILL). One at a time, at most one try per profile every few
/// minutes (3, and up to 15 after tries that got no numbers: `wait`), so opening the menu again and again starts nothing more. A profile with no account signed in, or whose
/// sign-in is broken, is left alone. The answer is kept as a report after a chat answer is (ProfileStore.record).
///
/// Before it asks it looks at what this Mac's other usage readers know of the same account (UsageExchange: cl_audit's numbers,
/// when it has any): recent ones there do, and nothing is asked. Else the ask is made once for all of them, by agent-usage's
/// library in the same way as the kit's; the kit's own ask is for an account the exchange can't be sure of.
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
    var exchange: UsageExchange = .shared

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
        return own.map { $0.at >= c.checkedAt } == true ? own : (c.checkedAt, why)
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
        guard ClaudeFolder.account(p.path) != nil, store.signInProblem(p) == nil else { return false }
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
    /// for a profile being read or waiting its turn, with no account signed in, or whose sign-in is broken.
    func backgroundDue(_ p: Profile, store: ProfileStore = .shared, now: Date = Date()) -> Bool {
        guard running != p.id, !queue.contains(p.id) else { return false }
        // (the cheap test first: the account is looked up in the profile's file only for one that is due)
        guard QCBackgroundDue.isDue(numbersAt: store.level(of: p)?.at, lastTryStartedAt: lastTried[p.id], now: now) else { return false }
        return ClaudeFolder.account(p.path) != nil && store.signInProblem(p) == nil && !isHeld(p, store: store, now: now)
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
        guard let p = store.profile(id), ClaudeFolder.account(p.path) != nil else { pump(store); return }
        running = id
        startedAt[id] = Date()
        // first what the other readers on this Mac know: numbers recent enough there, and nothing is asked
        exchange.prepare(p, store) { [weak self] route in
            guard let self, self.running == id else { return }
            if store.sharedReading(of: p) != nil, !self.wanted(p, store) {
                self.lastTried[id] = self.triedBefore[id]          // (this try asked nothing, so it holds no later one back)
                self.finish(id, store, .held)
            } else { self.begin(p, route, store) }
        }
    }

    /// Whether the profile whose turn it is still needs an ask, now that the shared readings are looked at.
    private func wanted(_ p: Profile, _ store: ProfileStore, now: Date = Date()) -> Bool {
        if isHeld(p, store: store, now: now) { return false }
        if readsAgain(p.id, now: now) { return true }
        guard let at = store.level(of: p)?.at else { return true }
        return now.timeIntervalSince(at) >= (wants[p.id] ?? .menu).maxAge
    }

    private func begin(_ p: Profile, _ route: UsageExchange.Route, _ store: ProfileStore) {
        guard !stopped else { finish(p.id, store, .held); return }
        let start = { [weak self] (path: String?) in
            guard let self else { return }
            guard let path, !self.stopped else { self.finish(p.id, store, .none(.other)); return }
            self.claudePath = path
            switch route {
            case .alone: self.askAlone(p, claude: path, store)
            case .together(let seat):
                let maxAge = (self.wants[p.id] ?? .menu).maxAge
                self.onStart(p.id)
                // (forced when one window alone is recent there: the library would take that for enough)
                let partly = store.level(of: p)?.at.map { Date().timeIntervalSince($0) >= maxAge } ?? false
                self.exchange.ask(p, seat: seat, claude: path, maxAge: maxAge, force: self.readsAgain(p.id) || partly, limit: Self.giveUp, store) {
                    [weak self] outcome in self?.finish(p.id, store, outcome)
                }
            }
        }
        if let path = claudePath, ClaudeFinder.isExecutable(path) { start(path) } else { findClaude(start) }
    }

    /// Asks Claude Code by cl_quick alone and keeps the answer for its own eyes: for an account the exchange can't be sure of
    /// (UsageExchange.Route.alone), so nobody else is told, and nobody else's numbers were there to use.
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
            let answer = ClaudeAsk.ask(claude: claude, environment: env, folder: folder, also: ["get_usage"], timeout: giveUp)
            asking.leave()
            let limits = ClaudeAsk.limits(reply: answer.replies["get_usage"])
            DispatchQueue.main.async {
                guard let self, self.running == p.id else { return }
                trail.said(SignedInAccount.process(answer.account.map { $0 as [String: Any] }))
                // kept for the account the numbers belong to (the kit's numbersBelongTo with the process's trail): an
                // answer that comes after the folder moved to another account stays that account's, never the new one's.
                // An error answer, or none, keeps nothing (and the try ended with no answer: `failures`, with its reason).
                var kept = false
                var why = Self.why(end: answer.end, reply: answer.replies["get_usage"], limits: limits)
                if let u = limits, let owner = AccountBook.numbersOwner(record: ClaudeFolder.account(p.path), trail: trail) {
                    var l = store.base(p.id, for: owner) ?? QuickChatLevel()
                    if l.apply(usage: u) { store.record(p.id, account: owner, l); kept = true }
                } else if limits != nil {
                    why = .other        // numbers came for an account that is no longer the folder's: never said as "no numbers"
                }
                self.finish(p.id, store, kept ? .numbers : .none(why))
            }
        }
    }

    /// What an ask that ended with no numbers kept says went wrong (QCReadFailure): an answer to `get_usage` that came but
    /// held no limits (`limits` parsed, though nothing was kept from it): Claude Code had no numbers; no answer at all when
    /// the time ran out; anything else (an error answer, `claude` ended or couldn't start) the general one.
    static func why(end: ClaudeAsk.End, reply: ClaudeAsk.Reply?, limits: ClaudeAsk.Limits?) -> QCReadFailure {
        if limits != nil { return .noNumbers }
        if case .error? = reply { return .other }
        return end == .timedOut ? .noAnswer : .other
    }

    /// `.numbers`: they came back and were kept; `.none`: the try failed, for that reason; `.held`: Claude Code wasn't asked, so what is
    /// known of the last ask stays. Numbers reset the wait before the next try; no numbers or no answer in time double it (`wait`).
    private func finish(_ id: String, _ store: ProfileStore, _ outcome: UsageExchange.Outcome) {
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

// MARK: - A picture

/// `--render-menu OUT.png STATE [light|dark]`: the menu's profile blocks in a drawn menu, with sample names and example.com
/// addresses. STATE: menu (three profiles: plenty left, fuller, no numbers yet), address (a click on the first
/// profile's address), full (a full 5-hour limit), one (a single profile in use), signedout, reading (3 h old numbers,
/// hatched, "Numbers from … · reading now…"), lastknown (the same after a read with no answer), recent (12 min old, the last
/// refresh failed), old43 (43 min old), oldday (a day old), oldfull (a full week, 2 h 10 min old). With standby accounts:
/// standby (one profile and one standby row, at rest), standby-lit (the same, the row highlighted: the address still blurred,
/// and "Switch…"), standby-clicked (the same after a click on the address: it reads), standby-waiting (a sign-in waited for: the row dimmed further), standby2 (two profiles: Main with two
/// standby rows, the first highlighted, and Work with none and no numbers). With Add an account… after the
/// standby rows: add (one profile, one standby row), add-lit (Add an account… highlighted), add-waiting (a sign-in waited
/// for: both rows dimmed), add2 (Main with two standby rows, Work with none: Add an account… alone). reset: the week at 88%,
/// with Use a week reset… under the bars.
enum QCMenuRender {
    static func write(to path: String, state: String, dark: Bool) {
        _ = NSApplication.shared
        let now = Date()
        func level(_ five: Double?, _ week: Double?, ago: TimeInterval = 20) -> QuickChatLevel {
            var l = QuickChatLevel()
            l.fiveHour = five; l.fiveHourResets = five == nil ? nil : now.addingTimeInterval(65 * 60 - 5)
            l.week = week; l.weekResets = week == nil ? nil : now.addingTimeInterval(29 * 3600 - 5)
            l.at = now.addingTimeInterval(-ago)
            return l
        }
        func block(_ id: String, _ name: String, _ level: QuickChatLevel?, _ address: String?, problem: SignInProblem? = nil, joined: Bool = false,
                   reading: Bool = false, failed: Bool = false) -> QCMenuUsageBlock {
            let p = Profile(id: id, name: name, folder: "~/.claude-\(id)")
            return QCMenuUsageBlock(QCMenuProfile.make(profile: p, level: level, address: address, problem: problem, reading: reading,
                                                       failedAt: failed ? now.addingTimeInterval(-10) : nil, now: now),
                                    joined: joined) {}
        }
        func standby(_ address: String, waiting: Bool = false, lit: Bool = false, clicked: Bool = false) -> ClickRevealAccountRow {
            let r = ClickRevealAccountRow(row: QCStatusMenu.standbyRow(address: address, waiting: waiting), columns: .bar,
                                          addressFont: MenuAccountRowView.quickAddressFont, counter: QCProfileMenuRow.hoverCount) {}
            r.litStandIn = lit
            // a click on the address (the menu stays open): the address reads while the row is lit
            if clicked { r.click(at: NSPoint(x: r.addressRect.midX, y: r.addressRect.midY)) }
            return r
        }
        func addRow(waiting: Bool = false, lit: Bool = false) -> MenuAccountRowView {
            let r = MenuAccountRowView(row: QCStatusMenu.addAccountRow(waiting: waiting), columns: .bar,
                                       addressFont: MenuAccountRowView.quickAddressFont) {}
            r.highlighted = lit
            return r
        }
        var blocks: [QCMenuUsageBlock]
        var standbyRows: [[NSView]] = []
        /// The blocks (by place) that have "Use a week reset…" under their bars.
        var resetAfter: Set<Int> = []
        switch state {
        case "reset":
            // the week at 88%: the item under the bars (the block ends closer to it, as it does before standby rows),
            // with Claude Code's resets on (the gate, QCResetGate, is given here: a picture reads no profile's file)
            QCResetGate.isOn = { _ in true }
            let sample = block("main", "Main", level(41, 88), "alex@example.com", joined: true)
            blocks = [sample]
            if sample.model.offersReset && QCResetGate.isOn(Profile(id: "main", name: "Main", folder: "~/.claude-main")) { resetAfter = [0] }
        case "add", "add-lit", "add-waiting":
            // Add an account… after the standby row (-lit: highlighted; -waiting: a sign-in waited for, both dimmed further)
            blocks = [block("main", "Main", level(42, 68), "alex@example.com", joined: true)]
            standbyRows = [[standby("alex.studio@example.com", waiting: state == "add-waiting"), addRow(waiting: state == "add-waiting", lit: state == "add-lit")]]
        case "add2":
            // two profiles: Main with two standby rows, Work with none (Add an account… alone)
            blocks = [block("main", "Main", level(42, 68), "alex@example.com", joined: true), block("work", "Work", level(nil, nil, ago: 2 * 3600), "kim.work@example.org", joined: true)]
            standbyRows = [[standby("alex.studio@example.com"), standby("alex.old@example.org"), addRow()], [addRow()]]
        case "standby", "standby-lit", "standby-clicked", "standby-waiting":
            blocks = [block("main", "Main", level(42, 68), "alex@example.com", joined: true)]
            standbyRows = [[standby("alex.studio@example.com", waiting: state == "standby-waiting", lit: state == "standby-lit" || state == "standby-clicked",
                                    clicked: state == "standby-clicked")]]
        case "standby2":
            blocks = [block("main", "Main", level(42, 68), "alex@example.com", joined: true), block("work", "Work", level(nil, nil, ago: 2 * 3600), "kim.work@example.org")]
            standbyRows = [[standby("alex.studio@example.com", lit: true), standby("alex.old@example.org")], []]
        case "one": blocks = [block("main", "Main", level(13, 88), "ultra-1@example.com")]
        case "reading", "lastknown":
            // 3 h old numbers, hatched with their age in amber: while fresh ones are read (reading), and after a read that got no
            // answer (lastknown)
            blocks = [block("main", "Main", level(41, 24, ago: 3 * 3600), "alex@example.com", reading: state == "reading", failed: state == "lastknown")]
        case "recent":
            // 12 min old numbers (under 30: drawn as fresh ones), the last refresh failed
            blocks = [block("main", "Main", level(41, 24, ago: 12 * 60), "alex@example.com", failed: true)]
        case "old43":
            // 43 min old numbers, the last read failed: the amber age, hatched bars, no time bar, no chips
            blocks = [block("main", "Main", level(31, 20, ago: 43 * 60), "alex@example.com", failed: true)]
        case "oldday":
            // a day old (the 5-hour window has reset since: a dash), the last read failed
            blocks = [block("main", "Main", level(nil, 38, ago: 26 * 3600), "alex@example.com", failed: true)]
        case "oldfull":
            // a full week, 2 h 10 min old, with its reset still ahead
            blocks = [block("main", "Main", level(64, 100, ago: 130 * 60), "alex@example.com", failed: true)]
        case "full": blocks = [block("main", "Main", level(100, 64), "ultra-1@example.com"), block("work", "Work", level(31, 52, ago: 7 * 60), "ultra-2@example.com")]
        case "signedout": blocks = [block("main", "Main", level(13, 88), "ultra-1@example.com"), block("spare", "Spare", nil, nil)]
        default:
            blocks = [block("main", "Main", level(13, 88), "ultra-1@example.com"),
                      block("work", "Work", level(57, 52, ago: 7 * 60), "ultra-2@example.com"),
                      block("spare", "Spare", nil, "ultra-3@example.com")]
        }
        QCStatusMenu.fit(blocks: blocks, rows: standbyRows.flatMap { $0 })
        let w = max(blocks.map(\.frame.width).max() ?? 0, 300)
        // (a click on the address shows it: the pointer on it shows nothing)
        if state == "address", let b = blocks.first { b.click(at: NSPoint(x: b.addressRect.midX, y: b.addressRect.midY)) }

        // a drawn menu around them: Quick chat, the blocks, Settings…, Quit
        let font = NSFont.menuFont(ofSize: 0)
        func line(_ title: String, _ key: String) -> NSView {
            let v = NSView(frame: NSRect(x: 0, y: 0, width: w, height: 22))
            let t = NSTextField(labelWithString: title); t.font = font; t.sizeToFit()
            t.setFrameOrigin(NSPoint(x: 14, y: (22 - t.frame.height) / 2)); v.addSubview(t)
            let k = NSTextField(labelWithString: key); k.font = font; k.textColor = .secondaryLabelColor; k.sizeToFit()
            k.setFrameOrigin(NSPoint(x: w - 14 - k.frame.width, y: (22 - k.frame.height) / 2)); v.addSubview(k)
            return v
        }
        func rule() -> NSView {
            let v = NSView(frame: NSRect(x: 0, y: 0, width: w, height: 9))
            let l = NSBox(frame: NSRect(x: 10, y: 4, width: w - 20, height: 1)); l.boxType = .separator; v.addSubview(l)
            return v
        }
        var parts: [NSView] = [line("Quick chat", "⌃⇧Space"), rule()]
        for (n, b) in blocks.enumerated() {
            if n > 0 { parts.append(rule()) }
            parts.append(b)
            if resetAfter.contains(n) { parts.append(line(QCStatusMenu.resetTitle, "")) }
            if n < standbyRows.count { parts += standbyRows[n] }
        }
        parts += [rule(), line("Settings…", "⌘,"), line("Quit cl_quick", "⌘Q")]
        let pad: CGFloat = 24, menuPad: CGFloat = 5
        let h = parts.reduce(0) { $0 + $1.frame.height } + 2 * menuPad
        let root = NSView(frame: NSRect(x: 0, y: 0, width: w + 2 * pad, height: h + 2 * pad))
        let menu = NSView(frame: NSRect(x: pad, y: pad, width: w, height: h))
        menu.wantsLayer = true
        menu.layer?.cornerRadius = 10
        menu.layer?.backgroundColor = (dark ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.96, alpha: 1)).cgColor
        menu.layer?.borderWidth = 0.5
        menu.layer?.borderColor = (dark ? NSColor(white: 1, alpha: 0.18) : NSColor(white: 0, alpha: 0.18)).cgColor
        root.addSubview(menu)
        var y = h - menuPad
        for v in parts { y -= v.frame.height; v.setFrameOrigin(NSPoint(x: 0, y: y)); menu.addSubview(v) }
        root.wantsLayer = true
        root.layer?.backgroundColor = (dark ? NSColor(white: 0.08, alpha: 1) : NSColor(white: 0.80, alpha: 1)).cgColor
        root.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        root.layoutSubtreeIfNeeded()
        // twice the pixels
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(root.bounds.width) * 2, pixelsHigh: Int(root.bounds.height) * 2,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = root.bounds.size
        root.cacheDisplay(in: root.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
