// The menu bar menu's checks (Checks/menu.sh): see that script. Nothing here shows a window or reads the user's profiles'
// numbers: levels live in memory (Files.readOnly), the folders are made under build/, and `claude` is the stand-in.

import AddressPrivacy
import AppKit
import ClaudeAuth
import Combine
import MenuRows
import ProfileCore
import Runs
import cl_ui
@testable import quick_ui

CheckHome.require(app: CheckHomeApp.folders)          // the throwaway home (Checks/menu.sh), before anything of the app
Files.readOnly = true
_ = NSApplication.shared
CheckQuiet.start()          // nothing on any screen, never the keyboard, never active (Checks/quiet.swift)
/// The user's clipboard: this suite never reads or writes it, and the last check says so.
let clipboardAtStart = NSPasteboard.general.changeCount

extension QCMenuProfile {
    /// The block's lines, and its words for VoiceOver, with cl_quick's own blur setting (as the block in the menu has them).
    var lines: [String] { lines(blur: AddressPrivacy.shared.blur) }
    var spoken: String { spoken(blur: AddressPrivacy.shared.blur) }
}

var failed = 0, passed = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    CheckQuiet.region(name)
    if ok { passed += 1 } else { failed += 1; print("FAIL \(name) \(detail())") }
}
/// The main queue's turn, then `s` more: a row's press runs its action on that turn (MenuRow), and on a slow machine it
/// comes after any fixed wait, so the check after it would see nothing yet (or pass for nothing having happened).
func spin(_ s: TimeInterval = 0.2) {
    var turned = false
    DispatchQueue.main.async { turned = true }
    spin(until: { turned })
    if !turned { check("waited for the main queue's turn: it didn't come", false) }
    RunLoop.current.run(until: Date().addingTimeInterval(s))
}
func spin(until done: () -> Bool, max: TimeInterval = 10) {
    let end = Date().addingTimeInterval(max)
    while !done(), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
}

let env = ProcessInfo.processInfo.environment
let stub = env["QC_STUB_PATH"] ?? ""
let work = env["QC_WORK"] ?? NSTemporaryDirectory() + "qc-menu-work"
let now = Date()
let main = Profile(id: "main", name: "Main", folder: "~/.claude-sample-main")
let mainAddress = "ultra-1@example.com"

func level(five: Double?, fiveIn: TimeInterval = 65 * 60, week: Double?, weekIn: TimeInterval = 29 * 3600, ago: TimeInterval = 20) -> QuickChatLevel {
    var l = QuickChatLevel()
    l.fiveHour = five; l.fiveHourResets = five == nil ? nil : now.addingTimeInterval(fiveIn)
    l.week = week; l.weekResets = week == nil ? nil : now.addingTimeInterval(weekIn)
    l.at = now.addingTimeInterval(-ago)
    return l
}
func make(_ l: QuickChatLevel?, address: String? = mainAddress, problem: SignInProblem? = nil, profile: Profile = main, reading: Bool = false,
          failedAt: Date? = nil, why: QCReadFailure = .other) -> QCMenuProfile {
    QCMenuProfile.make(profile: profile, level: l, address: address, problem: problem, reading: reading, failedAt: failedAt, why: why, now: now)
}
/// The muted line for numbers read `ago` seconds ago, and the amber one (the clock's words are QCOldNumbers', checked on their own).
func upd(_ ago: TimeInterval) -> String { QCOldNumbers.updatedAgo(now.addingTimeInterval(-ago), now: now) }
func from(_ ago: TimeInterval, failed: Bool = false, why: QCReadFailure = .other, reading: Bool = false) -> String {
    QCOldNumbers.line(from: now.addingTimeInterval(-ago), failed: failed, why: why, reading: reading, now: now)
}
func ageWords(_ ago: TimeInterval) -> String { QCOldNumbers.age(now.addingTimeInterval(-ago), now: now) }
/// A failed try a moment ago (after the numbers were read).
let justFailed = now.addingTimeInterval(-5)

// ── the words of a block ───────────────────────────────────────────────────────────────────────────
let rich = make(level(five: 13, week: 88))
check("lines: header, account in use (masked), the two bars' words, how old", rich.lines == [
    "Claude Main", AddressText.mask(mainAddress) + " · in use", "5-hour room to spare 13% in 1h 5m", "Week on pace 88% in 1d 5h", upd(20)], "\(rich.lines)")
check("rows: 13% and 88% with the time to each reset", rich.rows.map(\.share) == ["13%", "88%"] && rich.rows.map(\.resets) == ["in 1h 5m", "in 1d 5h"])
check("colours: 13% green, 88% red (cl_audit's scale)", rich.rows[0].colour == LevelInk.green && rich.rows[1].colour == LevelInk.red)
check("colours: amber from 50%, red from 80%, crimson from 95%",
      LevelInk.color(49, stale: false) == LevelInk.green && LevelInk.color(50, stale: false) == LevelInk.amber
      && LevelInk.color(80, stale: false) == LevelInk.red && LevelInk.color(95, stale: false) == LevelInk.crimson)
check("colours: the profile's dot takes the fuller window's colour", rich.dotP == 88)
check("a name that starts with Claude is not given a second one", QCMenuProfile.title("Claude Work") == "Claude Work" && QCMenuProfile.title("Work") == "Claude Work")
check("the words never hold the full address", !rich.lines.joined().contains(mainAddress) && !rich.spoken.contains(mainAddress) && rich.spoken.contains(AddressText.mask(mainAddress)))
check("countdown: minutes, hours, days", [TimeWords.countdown(now.addingTimeInterval(19 * 60), now: now), TimeWords.countdown(now.addingTimeInterval(102 * 60), now: now),
      TimeWords.countdown(now.addingTimeInterval(67 * 3600), now: now), TimeWords.countdown(now.addingTimeInterval(16 * 86400), now: now)]
      == ["19m", "1h 42m", "2d 19h", "16 days"])

// ── relative time of the numbers' age ──────────────────────────────────────────────────────────────
check("updated: just now, with the time it was read", make(level(five: 13, week: 88, ago: 20)).updated == upd(20) && upd(20).hasSuffix(" · just now") && upd(20).hasPrefix("Updated "), upd(20))
check("updated: 3 min ago, still fresh, in colour", make(level(five: 13, week: 88, ago: 3 * 60)).updated == upd(3 * 60) && upd(3 * 60).hasSuffix(" · 3 min ago")
      && make(level(five: 13, week: 88, ago: 3 * 60)).rows[1].colour == LevelInk.red)
// numbers over 5 minutes old are what Claude Code said last, not the account now (they don't act), but until they are old (15 minutes)
// they are drawn as fresh ones: their colours, the dot, the time bar and the chip, with the muted line under them
let lastKnown = make(level(five: 13, week: 88, ago: 12 * 60))
check("recent: 12 min old numbers (over 5, under 15) look as fresh ones: their colours, the dot, the time bar and the chip, 'Updated … · 12 min ago', nothing amber",
      lastKnown.updated == upd(12 * 60) && upd(12 * 60).hasSuffix(" · 12 min ago") && !lastKnown.old && lastKnown.oldAge == nil && lastKnown.headNote == nil
      && lastKnown.rows.map(\.colour) == [LevelInk.green, LevelInk.red] && lastKnown.dotP == 88 && lastKnown.failedLine == nil
      && lastKnown.rows.allSatisfy { !$0.stale && $0.elapsed != nil } && lastKnown.rows.allSatisfy { $0.pace != nil },
      "\(lastKnown.lines)")
// a 5-hour account whose window has reset since (no number now): its row stays, "–"
let staleFull = make(level(five: 30, fiveIn: -60, week: 100, ago: 12 * 60))
check("recent: a full week 12 min old shows as a fresh full one: 'Week full · in 1d 5h' in crimson, the dash row, the 100% row back at …, 'Updated … · 12 min ago'",
      staleFull.fullNote == "Week full · in 1d 5h" && !staleFull.old && staleFull.headNote == staleFull.fullNote && staleFull.dotP == 100 && staleFull.updated == upd(12 * 60)
      && staleFull.rows.map(\.share) == ["–", "100%"] && staleFull.rows[1].colour == LevelInk.crimson && staleFull.rows[1].resets.hasPrefix("back"), "\(staleFull.lines)")
// a saved full limit whose reset is still ahead stays, however old; once old it is hatched and dimmed, with its age in amber
let savedWeek = make(level(five: 40, week: 100, ago: 2 * 3600))
check("saved full: a 2 h old full week with its reset ahead: 'Week full' with its age in amber ('Week full · 2 h 0 min old'), no dot colour, the amber line under the bars",
      savedWeek.fullNote == "Week full" && savedWeek.old && savedWeek.oldAge == "2 h 0 min old" && savedWeek.headNote == "Week full · 2 h 0 min old" && savedWeek.dotP == nil
      && !savedWeek.noUsage && savedWeek.updated == from(2 * 3600), "\(savedWeek.lines)")
check("saved full: the full window's row hatched at 100% with when it is back; the other one's 40% (2 h old) too, with its countdown",
      savedWeek.rows.map(\.id) == ["5h", "wk"] && savedWeek.rows.map(\.share) == ["40%", "100%"] && savedWeek.rows.allSatisfy { $0.stale && $0.colour == LevelInk.grey }
      && savedWeek.rows[1].resets == TimeWords.back(now.addingTimeInterval(29 * 3600), now: now) && savedWeek.rows[0].resets == "in 1h 5m",
      "\(savedWeek.lines)")
check("saved full: the words never read as now ('Numbers from …', no 'Updated'), the age is spoken", !savedWeek.lines.joined().contains("Updated") && savedWeek.updated?.hasPrefix("Numbers from ") == true
      && savedWeek.spoken.contains("2 h 0 min old"))
let savedFive = make(level(five: 100, week: 20, ago: 3 * 3600))
check("saved full: a 3 h old full 5-hour window the same way: '5-hour full · 3 h 0 min old', its row 100% back …, the week's 20% hatched",
      savedFive.fullNote == "5-hour full" && savedFive.old && savedFive.headNote == "5-hour full · 3 h 0 min old" && savedFive.rows.map(\.share) == ["100%", "20%"] && savedFive.rows[0].resets.hasPrefix("back")
      && savedFive.updated == from(3 * 3600) && savedFive.dotP == nil, "\(savedFive.lines)")
let savedDay = make(level(five: 30, fiveIn: -60, week: 100, ago: 28 * 3600))
check("saved full: a day-old full week with its reset still ahead: 'Week full · 1 d old', 'Numbers from <the day and time>'",
      savedDay.fullNote == "Week full" && savedDay.headNote == "Week full · 1 d old" && savedDay.updated == from(28 * 3600) && savedDay.rows.map(\.share) == ["–", "100%"] && savedDay.dotP == nil, "\(savedDay.lines)")
check("saved full: the block is as tall as a fresh one (so a fresh answer can replace it live)", QCMenuUsageBlock.height(savedDay) == QCMenuUsageBlock.height(rich)
      && savedDay.shape == rich.shape && savedWeek.shape == rich.shape && staleFull.shape == rich.shape)
var savedRefusal = QuickChatLevel()
savedRefusal.refusedUntil = now.addingTimeInterval(2 * 3600); savedRefusal.refusedAt = now.addingTimeInterval(-3 * 3600); savedRefusal.at = now.addingTimeInterval(-3 * 3600)
let refusalBlock = make(savedRefusal)
check("saved full: a refusal that names no window, 3 h old: 'Limit full · back at … · 3 h 0 min old' (its end in the note), two '–' rows, 'Numbers from …'",
      refusalBlock.fullNote == "Limit full · " + TimeWords.back(now.addingTimeInterval(2 * 3600), now: now) && refusalBlock.headNote == refusalBlock.fullNote! + " · 3 h 0 min old"
      && refusalBlock.rows.map(\.share) == ["–", "–"]
      && !refusalBlock.noUsage && refusalBlock.updated == from(3 * 3600) && refusalBlock.dotP == nil && refusalBlock.shape == rich.shape, "\(refusalBlock.lines)")
var oldRefusal = level(five: 30, week: 40, ago: 3 * 3600)
oldRefusal.refusedUntil = now.addingTimeInterval(2 * 3600); oldRefusal.refusedAt = now.addingTimeInterval(-3 * 3600)
let oldRefusalBlock = make(oldRefusal)
check("saved full: the same refusal 3 h old with 5-hour 30% and week 40%: those numbers hatched as old, same note",
      oldRefusalBlock.fullNote == refusalBlock.fullNote && oldRefusalBlock.rows.map(\.share) == ["30%", "40%"] && oldRefusalBlock.rows.allSatisfy { $0.stale && $0.colour == LevelInk.grey }
      && oldRefusalBlock.shape == rich.shape, "\(oldRefusalBlock.lines)")
// a dateless 100% (no reset given) read 12 minutes ago: not old yet, so drawn as a fresh one, at 100% with no reset words; it
// never acts, so no full note, and the chat isn't held back by it (ProfileStore.shownLevel takes only fresh numbers, and its
// display holds nothing back)
var undatedFull = QuickChatLevel()
undatedFull.fiveHour = 30; undatedFull.fiveHourResets = now.addingTimeInterval(65 * 60); undatedFull.week = 100; undatedFull.at = now.addingTimeInterval(-12 * 60)
let undatedBlock = make(undatedFull)
check("dateless full: a 100% with no reset, 12 min old, shows at 100% in its colour with no reset words and no full note, as fresh numbers do",
      undatedBlock.rows.map(\.share) == ["30%", "100%"] && undatedBlock.rows[1].resets == "" && !undatedBlock.old && undatedBlock.rows.map(\.colour) == [LevelInk.green, LevelInk.crimson]
      && undatedBlock.fullNote == nil && undatedBlock.updated == upd(12 * 60),
      "\(undatedBlock.lines)")
check("dateless full: the chat isn't held back by it (not fresh for shownLevel, nothing held back)",
      undatedFull.age(now) != .fresh && undatedFull.display(now).heldBack == nil && undatedFull.display(now).full == nil)
var recentRefusal = level(five: 30, week: 40, ago: 12 * 60)
recentRefusal.refusedUntil = now.addingTimeInterval(2 * 3600); recentRefusal.refusedAt = now.addingTimeInterval(-12 * 60)
let recentRefusalBlock = make(recentRefusal)
check("recent full: the same refusal 12 min old (rows shown) looks like a fresh one: 'Limit full · in 2h 0m' in crimson, the numbers in their colours, 'Updated … · 12 min ago'",
      recentRefusalBlock.fullNote == "Limit full · in " + TimeWords.countdown(now.addingTimeInterval(2 * 3600), now: now) && !recentRefusalBlock.old && recentRefusalBlock.headNote == recentRefusalBlock.fullNote
      && recentRefusalBlock.rows.map(\.share) == ["30%", "40%"] && recentRefusalBlock.updated == upd(12 * 60),
      "\(recentRefusalBlock.lines)")
var savedNoReset = level(five: nil, week: 100, ago: 2 * 3600); savedNoReset.weekResets = nil
check("saved full: a 100% with no reset date is no full limit (nothing says it still stands): hatched 100% as old numbers, no full note, just the age",
      make(savedNoReset).rows.map(\.share) == ["100%"] && make(savedNoReset).rows[0].resets == "" && make(savedNoReset).fullNote == nil
      && make(savedNoReset).headNote == "2 h 0 min old" && make(savedNoReset).updated == from(2 * 3600), "\(make(savedNoReset).lines)")
var dateless = level(five: 100, week: 100, ago: 2 * 3600); dateless.weekResets = nil
let datelessBlock = make(dateless)
check("saved full: a week 100% with no date doesn't hide a 5-hour 100% that has one: '5-hour full · 2 h 0 min old', its row 100% back …",
      datelessBlock.fullNote == "5-hour full" && datelessBlock.headNote == "5-hour full · 2 h 0 min old" && datelessBlock.rows.map(\.share) == ["100%", "100%"] && datelessBlock.rows[0].resets.hasPrefix("back")
      && datelessBlock.rows[1].resets == "", "\(datelessBlock.lines)")
var datelessRefused = level(five: nil, week: 100, ago: 2 * 3600); datelessRefused.weekResets = nil
datelessRefused.refusedUntil = now.addingTimeInterval(3600); datelessRefused.refusedAt = now.addingTimeInterval(-2 * 3600)
check("saved full: nor does it hide a refusal that is still ahead", make(datelessRefused).fullNote?.contains("full") == true && make(datelessRefused).headNote?.hasSuffix(" · 2 h 0 min old") == true,
      "\(make(datelessRefused).lines)")
let afterReset = make(level(five: nil, week: 100, weekIn: -60, ago: 2 * 3600))
check("saved full: once its reset is past, no number says anything: 'No usage yet', no note",
      afterReset.lines == ["Claude Main", AddressText.mask(mainAddress) + " · in use", "No usage yet"] && afterReset.fullNote == nil && !afterReset.old && afterReset.headNote == nil
      && afterReset.rows.isEmpty && afterReset.dotP == nil, "\(afterReset.lines)")
let afterResetFive = make(level(five: 100, fiveIn: -60, week: 30, weekIn: -60, ago: 90 * 60))
check("saved full: both windows reset since: 'No usage yet'", afterResetFive.noUsage && afterResetFive.noUsageText == "No usage yet" && afterResetFive.fullNote == nil)
// numbers however old show, as old numbers: hatched, dimmed, their age in amber (the menu reads fresh ones as it opens)
let twoHours = make(level(five: 40, week: 88, ago: 2 * 3600))
check("old: 2 h old 40% and 88% show hatched with their countdowns, '2 h 0 min old' in the header, no dot colour, no full note",
      twoHours.rows.map(\.share) == ["40%", "88%"] && twoHours.rows.map(\.resets) == ["in 1h 5m", "in 1d 5h"] && twoHours.rows.allSatisfy { $0.stale && $0.colour == LevelInk.grey }
      && twoHours.old && twoHours.headNote == "2 h 0 min old" && twoHours.dotP == nil && twoHours.fullNote == nil && twoHours.updated == from(2 * 3600) && twoHours.shape == rich.shape, "\(twoHours.lines)")
let dayOld = make(level(five: nil, week: 100, weekIn: -3600, ago: 28 * 3600))
check("old: a day-old week whose reset is past says nothing now: 'No usage yet', no bars, no note, no age",
      dayOld.lines == ["Claude Main", AddressText.mask(mainAddress) + " · in use", "No usage yet"] && dayOld.rows.isEmpty && dayOld.fullNote == nil && !dayOld.old && dayOld.headNote == nil
      && dayOld.dotP == nil && dayOld.updated == nil, "\(dayOld.lines)")
check("old: no number left sizes the block like no numbers at all", QCMenuUsageBlock.height(dayOld) == QCMenuUsageBlock.height(make(nil)))
// while the refresher asks for fresh numbers
let readingOld = make(level(five: 40, week: 88, ago: 3 * 3600), reading: true)
check("reading: 'Numbers from … · reading now…' under the hatched bars, the shape of the old block (the answer replaces it live)",
      readingOld.updated == from(3 * 3600, reading: true) && readingOld.updated?.hasSuffix(" · reading now…") == true && readingOld.reading && readingOld.isReading
      && readingOld.rows.map(\.share) == ["40%", "88%"] && readingOld.shape == twoHours.shape, "\(readingOld.lines)")
check("reading: no numbers yet says 'Reading now…' in place of 'No usage yet'",
      make(nil, reading: true).lines.last == "Reading now…" && make(nil, reading: true).shape == make(nil).shape)
check("reading: fresh numbers still say 'Updated', and a read changes nothing in a block that is not old",
      make(level(five: 13, week: 88), reading: true).updated == upd(20) && !make(level(five: 13, week: 88), reading: true).reading
      && { let m = make(level(five: 13, week: 88, ago: 12 * 60), reading: true); return m.updated == lastKnown.updated && m.rows == lastKnown.rows && m.headNote == nil && !m.reading }())
// an answer that changes the block's height waits for the next opening, but the block stops saying it is reading
let readingNone = QCMenuUsageBlock(make(nil, reading: true)) {}
readingNone.reload(make(level(five: 13, week: 88)))
check("reading: an answer that brings the bars to a block with none: 'No usage yet' until the menu opens again (never stuck on 'Reading now…')",
      readingNone.model.lines.last == "No usage yet" && readingNone.model.rows.isEmpty, "\(readingNone.model.lines)")
let readingOldBlock = QCMenuUsageBlock(readingOld) {}
readingOldBlock.reload(make(level(five: 40, week: 88, ago: 3 * 3600)))
check("reading: a read that ends with no answer: 'Numbers from …' again", readingOldBlock.model.updated == from(3 * 3600) && !readingOldBlock.model.reading, "\(readingOldBlock.model.lines)")
readingOldBlock.reload(make(level(five: 50, week: 90), reading: false))
check("reading: and an answer of the same shape replaces the numbers live", readingOldBlock.model.updated == upd(20) && !readingOldBlock.model.old && readingOldBlock.model.rows.map(\.share) == ["50%", "90%"])
var undated = level(five: 40, week: 88); undated.at = nil
check("old: numbers kept before their report time was: hatched, 'Last known numbers' with no age and no time",
      make(undated).updated == "Last known numbers" && make(undated, reading: true).updated == "Last known numbers · reading now…" && make(undated).rows.map(\.share) == ["40%", "88%"]
      && make(undated).old && make(undated).oldAge == nil && make(undated).headNote == nil && make(undated).updatedTime == nil && make(undated, failedAt: justFailed).updated == "Last known numbers · the last read failed",
      "\(make(undated).lines)")
check("fresh full: a full week 2 min old is still the crimson note ('Week full · in 1d 5h'), the 5-hour row as it is, the dot crimson",
      make(level(five: 40, week: 100, ago: 2 * 60)).fullNote == "Week full · in 1d 5h" && !make(level(five: 40, week: 100, ago: 2 * 60)).old
      && make(level(five: 40, week: 100, ago: 2 * 60)).dotP == 100 && make(level(five: 40, week: 100, ago: 2 * 60)).rows.map(\.share) == ["40%", "100%"])
check("fresh full: a fresh answer replaces the saved one at once (12%, no note)",
      { let b = make(level(five: 5, week: 12, ago: 10)); return b.fullNote == nil && !b.old && b.rows.map(\.share) == ["5%", "12%"] && b.updated == upd(10) }())

// ── no numbers, a window not known, a full limit, signed out ───────────────────────────────────────
let none = make(nil)
check("no numbers: the account line and one muted line, no bars, no age", none.lines == ["Claude Main", AddressText.mask(mainAddress) + " · in use", "No usage yet"] && none.rows.isEmpty && none.noUsage,
      "\(none.lines)")
check("only an old week (reset since): no numbers either", make(level(five: nil, week: 70, weekIn: -60)).noUsage)
let weekOnly = make(level(five: 30, fiveIn: -60, week: 21))
check("a window not known now (reset since): its bar empty, its share a dash; the other as it is", weekOnly.rows.map(\.share) == ["–", "21%"] && weekOnly.rows[0].p == nil && !weekOnly.noUsage,
      "\(weekOnly.rows)")
// an account that has a week and has never had a 5-hour number (a plan without one): the week's row alone
let no5h = make(level(five: nil, week: 21))
check("no 5-hour window on the account: the week's row alone, no \"5-hour\" row", no5h.rows.map(\.id) == ["wk"] && no5h.rows.map(\.share) == ["21%"] && !no5h.noUsage,
      "\(no5h.rows)")
let full = make(level(five: 100, week: 64))
check("a full 5-hour limit: 100% in crimson, the header says so, the bar's reset is when it is back",
      full.rows[0].share == "100%" && full.rows[0].colour == LevelInk.crimson && full.fullNote == "5-hour full · in 1h 5m" && !full.old && full.rows[0].resets.hasPrefix("back"),
      "\(full.rows[0]) \(String(describing: full.fullNote))")
check("signed out: one line, no bars, no usage", make(level(five: 13, week: 88), address: nil).lines == ["Claude Main", "Signed out."])
check("a sign-in that stopped: its words, no bars, no usage", make(level(five: 13, week: 88), problem: .stopped).lines == ["Claude Main", "The sign-in stopped working."])

// ── the menu bar icon: the bubble fills with the fuller limit ──────────────────────────────────────
func icon(_ l: QuickChatLevel?, signedIn: Bool = true) -> QCStatusIconState { .make(name: "Main", level: l, signedIn: signedIn, now: now) }
check("icon: no numbers, signed out or a broken sign-in: the dashed outline (no share), no colour, no countdown",
      [icon(nil), icon(level(five: 13, week: 88), signedIn: false)].allSatisfy { $0.p == nil && !$0.warn && !$0.full && $0.countdown == nil })
check("icon: the fuller limit fills it (13% and 46%: 46), plain", icon(level(five: 13, week: 46)).p == 46 && !icon(level(five: 13, week: 46)).warn)
check("icon: amber from 80% (79.6 reads as 80), not below", icon(level(five: 79.6, week: 10)).warn && !icon(level(five: 79.4, week: 10)).warn)
let iconFull = icon(level(five: 100, week: 52))
check("icon: a full 5-hour limit: full, crimson, with the time to its reset beside it",
      iconFull.full && iconFull.p == 100 && iconFull.countdown == "1h 5m" && iconFull.spoken == "cl_quick, Main: 5-hour limit full, back in 1h 5m", "\(iconFull)")
let iconOld2h = icon(level(five: 40, week: 88, ago: 2 * 3600))
check("icon: 2 h old numbers still count (88), old, aged \"2h\", said as \"2 h 0 min old\" (cl_audit's words)",
      iconOld2h.p == 88 && iconOld2h.old && iconOld2h.age == "2h" && iconOld2h.spoken == "cl_quick, Main: 88% of the week used, 2 h 0 min old", "\(iconOld2h)")
let iconOld43 = icon(level(five: 40, week: 20, ago: 43 * 60))
check("icon: 43 min old: old, aged \"43m\", said as \"43 min old\"; the age is three characters at most",
      iconOld43.old && iconOld43.age == "43m" && iconOld43.spoken.hasSuffix("43 min old"), "\(iconOld43)")
let icon15 = icon(level(five: 40, week: 20, ago: 15 * 60))
let icon12 = icon(level(five: 40, week: 20, ago: 12 * 60))
let icon1459 = icon(level(five: 40, week: 20, ago: 14 * 60 + 59))
let icon1501 = icon(level(five: 40, week: 20, ago: 15 * 60 + 1))
check("icon: 14:59, 15 min on the dot, and 12 min, are still the fresh look (no triangle, no age); 15:01 is old",
      !icon1459.old && !icon15.old && !icon12.old && icon12.age == nil && icon1501.old && icon1501.age != nil)
let iconAges: [TimeInterval] = [40 * 60, 59 * 60, 3 * 3600, 23 * 3600, 5 * 86400, 40 * 86400]
let iconAgeWords: [String] = iconAges.map { (a: TimeInterval) -> String in icon(level(five: 40, week: 20, ago: a)).age ?? "" }
let iconAge3h: String? = icon(level(five: 40, week: 20, ago: 3 * 3600)).age
let iconAge2d: String? = icon(level(five: 40, week: 20, ago: 50 * 3600)).age
check("icon: the age steps 43m, 3h, 2d and never passes three characters",
      iconAge3h == "3h" && iconAge2d == "2d" && iconAgeWords.allSatisfy { !$0.isEmpty && $0.count <= 3 }, "\(iconAgeWords)")
let iconOldFull = icon(level(five: 40, week: 100, ago: 2 * 3600))
check("icon: old and full: still full with its countdown, said as old", iconOldFull.old && iconOldFull.full && iconOldFull.spoken.hasSuffix(", 2 h 0 min old"), "\(iconOldFull)")
check("icon: old numbers are an amber triangle, not a template; the age title pads to three characters",
      !QCStatusIconImage.image(iconOld43).isTemplate && QCStatusIconImage.image(iconOld43).accessibilityDescription == iconOld43.spoken
      && QCOldIcon.ageTitle("3h").count == 4 && QCOldIcon.ageTitle("43m").count == 4)
check("icon: a window that reset since doesn't count (the week's 70% from before its reset)", icon(level(five: 20, week: 70, weekIn: -60)).p == 20)
check("icon: every window reset since: the dashed outline", icon(level(five: 30, fiveIn: -60, week: 70, weekIn: -60, ago: 2 * 3600)).p == nil)
check("icon: a saved full week whose reset is ahead stays full, however old", icon(level(five: 40, week: 100, ago: 2 * 3600)).full)
check("icon: plain ones are template images (the menu bar's own colour); amber and crimson ones aren't",
      QCStatusIconImage.image(icon(level(five: 13, week: 46))).isTemplate && QCStatusIconImage.image(icon(nil)).isTemplate
      && !QCStatusIconImage.image(icon(level(five: 88, week: 10))).isTemplate && !QCStatusIconImage.image(iconFull).isTemplate)

// ── Settings' limit bars follow the menu's 15 minutes ────────────────────────────────────────────────
let settings12: Bool = LimitBars.greyed(level(five: 40, week: 20, ago: 12 * 60), now: now)
let settings15: Bool = LimitBars.greyed(level(five: 40, week: 20, ago: 15 * 60), now: now)
let settings1459: Bool = LimitBars.greyed(level(five: 40, week: 20, ago: 14 * 60 + 59), now: now)
let settings1501: Bool = LimitBars.greyed(level(five: 40, week: 20, ago: 15 * 60 + 1), now: now)
let settings43: Bool = LimitBars.greyed(level(five: 40, week: 20, ago: 43 * 60), now: now)
let menu12: Bool = make(level(five: 40, week: 20, ago: 12 * 60)).old
let menu1459: Bool = make(level(five: 40, week: 20, ago: 14 * 60 + 59)).old
let menu1501: Bool = make(level(five: 40, week: 20, ago: 15 * 60 + 1)).old
let menu43: Bool = make(level(five: 40, week: 20, ago: 43 * 60)).old
check("settings: the limit bars keep their colours at 12 min, 14:59 and 15:00, lose them from 15:01 on, as the menu does",
      !settings12 && !settings1459 && !settings15 && settings1501 && settings43 && !menu12 && !menu1459 && menu1501 && menu43,
      "\(settings12) \(settings1459) \(settings15) \(settings1501) \(settings43) \(menu12) \(menu1459) \(menu1501) \(menu43)")

// ── the view: the address is blurred until the pointer is on it ─────────────────────────────────────
var picked: [String] = []
let block = QCMenuUsageBlock(rich) { picked.append("main") }
check("the block is as wide as it needs (min 300) and as tall as its lines", block.frame.width >= 300 && block.frame.height == QCMenuUsageBlock.height(rich))
AddressPrivacy.shared.apply(blur: true)
let blockOnAddress = NSPoint(x: block.addressRect.midX, y: block.addressRect.midY)
check("the address is blurred at rest", !block.revealed && block.drawnAddress == AddressText.standIn)
block.hover(at: blockOnAddress)
check("the pointer on the address shows nothing (a pointing hand at most), and the block is not picked", !block.revealed && block.drawnAddress == AddressText.standIn && picked.isEmpty)
block.click(at: blockOnAddress); spin(0.1)
check("a click on the blurred address shows it, and does not open the chat (the menu stays open)", block.revealed && block.drawnAddress == mainAddress && picked.isEmpty, "\(picked)")
block.hover(at: NSPoint(x: block.addressRect.midX + 1, y: block.addressRect.midY))
check("the pointer moving on the address keeps it shown", block.revealed)
block.hover(at: NSPoint(x: block.addressRect.midX, y: 4))
check("the pointer leaving the address blurs it again", !block.revealed && block.drawnAddress == AddressText.standIn)
block.click(at: blockOnAddress); block.hover(at: nil)
check("the pointer leaving the block blurs it", !block.revealed)
block.click(at: blockOnAddress); AddressPrivacy.shared.endHover()
check("a pointer cut off (a menu opening, the app losing focus) blurs it, and it stays blurred", !block.revealed)
block.click(at: blockOnAddress)
check("a click shows it again after that", block.revealed)
block.click(at: blockOnAddress); spin(0.1)
check("a second click on the shown address is the block's click: it opens the chat on the profile", picked == ["main"], "\(picked)")
picked = []
block.hover(at: nil)
block.hover(at: blockOnAddress); block.click(at: blockOnAddress); block.hover(at: NSPoint(x: 5, y: 4))
block.click(at: NSPoint(x: 5, y: 4)); spin(0.1)
check("a click elsewhere on the block opens the chat, whatever the address is doing", picked == ["main"], "\(picked)")
picked = []
block.click(at: blockOnAddress)       // shown again, then the menu closes
let blockHost = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 200), styleMask: [.borderless], backing: .buffered, defer: true)   // never shown
blockHost.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 200))
blockHost.contentView?.addSubview(block)
block.removeFromSuperview()
check("the menu closing (the block leaving its window) blurs it", !block.revealed)
block.hover(at: nil)
check("the VoiceOver label has the masked address only", (block.accessibilityLabel() ?? "").contains(AddressText.mask(mainAddress)) && !(block.accessibilityLabel() ?? "").contains(mainAddress))
check("VoiceOver's press opens the chat, never shows the address", { block.hover(at: nil); _ = block.accessibilityPerformPress(); spin(0.1); return picked == ["main"] && !block.revealed }(), "\(picked)")
picked = []
block.press(); spin(0.1)
check("a click opens the chat on the profile", picked == ["main"])
let longName = make(level(five: 13, week: 88), profile: Profile(id: "x", name: String(repeating: "Wide name ", count: 5), folder: "~/.claude-x"))
check("a long name widens the block (nothing is cut)", QCMenuUsageBlock.width(longName) > QCMenuUsageBlock.width(rich))
check("with no numbers the block is shorter", QCMenuUsageBlock.height(none) < QCMenuUsageBlock.height(rich))
// live numbers: the same height takes them in place, another height waits for the next open
block.reload(make(level(five: 44, week: 12)))
check("new numbers (same height) are taken in place", block.model.rows.map(\.share) == ["44%", "12%"])
block.reload(none)
check("a block that would change height keeps its own until the menu opens again", block.model.rows.map(\.share) == ["44%", "12%"])
// a saved full limit on the open menu is replaced live by a fresh answer (the refresh finishing), 12 min old or a day old
for (name, saved) in [("week, 12 min old", staleFull), ("week, 2 h old", savedWeek), ("week, a day old", savedDay), ("refusal naming no window, 3 h old, no numbers", refusalBlock),
                      ("refusal naming no window, 3 h old, with numbers", oldRefusalBlock), ("refusal naming no window, 12 min old", recentRefusalBlock)] {
    let open = QCMenuUsageBlock(saved) {}
    open.reload(make(level(five: 5, week: 12)))
    check("live: a saved full (\(name)) is replaced by a fresh answer in the open menu",
          open.model.fullNote == nil && !open.model.old && open.model.rows.map(\.share) == ["5%", "12%"] && open.model.updated == upd(20),
          "\(open.model.lines)")
}
let narrow = QCMenuUsageBlock(make(level(five: 13, week: 88))) {}
let wideNote = QCMenuProfile(id: "main", title: "Claude Main", dotP: nil, fullNote: String(repeating: "Week full · ", count: 8), account: .inUse(address: mainAddress),
                             rows: rich.rows, noUsage: false, updated: rich.updated)
narrow.reload(wideNote)
check("live: a header note wider than the block was given is not taken in place (it would be cut)", narrow.model.fullNote == nil)

// ── pace: how much of a limit's window has gone (quick_ui's QCPace), the badge and the time bar ─────────────
func near(_ a: Double?, _ b: Double, _ eps: Double = 1e-6) -> Bool { a.map { abs($0 - b) < eps } ?? false }
/// cl_audit still goes by the kit's own rule (ProfileCore's Pace, on its way out): the two apps say the same of every number.
@available(*, deprecated, message: "goes with the kit's Pace")
func asTheKitSays() -> [String] {
    typealias Kit = ProfileCore.Pace
    var apart: [String] = Kit.fiveHourWindow == QCPace.fiveHourWindow && Kit.weeklyWindow == QCPace.weeklyWindow ? [] : ["the windows"]
    let ends: [Date?] = [nil, now, now.addingTimeInterval(-60), .distantFuture, .distantPast] + (0...60).map { now.addingTimeInterval(Double($0) * 700) }
    for end in ends {
        for window in [0, -1, .infinity, .nan, Kit.fiveHourWindow, Kit.weeklyWindow] where Kit.elapsed(end, window, now: now) != QCPace.elapsed(end, window, now: now) {
            apart.append("elapsed \(String(describing: end)) \(window)")
        }
    }
    let shares: [Double?] = [nil, 0, 0.4, 0.99, 1, 9.99, 10, 38, 50.001, 89.9, 90, 99.4, 99.5, 100, 130]
    for used in shares {
        for elapsed in shares + [.nan] {
            for stale in [false, true] {
                let kit = Kit.shown(used: used, elapsed: elapsed, stale: stale), own = QCPace.shown(used: used, elapsed: elapsed, stale: stale)
                if kit?.words != own?.words || Kit.spoken(used: used, elapsed: elapsed, stale: stale) != QCPace.spoken(used: used, elapsed: elapsed, stale: stale) {
                    apart.append("\(String(describing: used)) \(String(describing: elapsed)) \(stale)")
                }
            }
        }
    }
    return apart
}
let apart = asTheKitSays()
check("pace: the same as ProfileCore's own rule, for every window, share and age", apart.isEmpty, apart.prefix(5).joined(separator: "; "))
typealias Pace = QCPace
let fiveW = Pace.fiveHourWindow, weekW = Pace.weeklyWindow
check("pace windows: 5 hours and 7 days, as cl_audit's", fiveW == 5 * 3600 && weekW == 7 * 86400)
check("elapsed: a reset a whole window away is 0% gone, one half a window away 50%, one at `now` 100%",
      near(Pace.elapsed(now.addingTimeInterval(fiveW), fiveW, now: now), 0) && near(Pace.elapsed(now.addingTimeInterval(weekW / 2), weekW, now: now), 50)
      && near(Pace.elapsed(now, fiveW, now: now), 100))
check("elapsed: the share of the window, 35% with 3 h 15 m left of 5 h; 41.97% with 4 d 1 h left of the week",
      near(Pace.elapsed(now.addingTimeInterval(3.25 * 3600), fiveW, now: now), 35) && near(Pace.elapsed(now.addingTimeInterval(4 * 86400 + 3600), weekW, now: now), 100 * (1 - (4 * 86400 + 3600) / weekW)))
check("elapsed: clamped, a reset already past is 100% and one farther away than the window 0%",
      near(Pace.elapsed(now.addingTimeInterval(-600), fiveW, now: now), 100) && near(Pace.elapsed(now.addingTimeInterval(2 * weekW), weekW, now: now), 0))
check("elapsed: no reset time known (or no window) is nil", Pace.elapsed(nil, fiveW, now: now) == nil && Pace.elapsed(now, 0, now: now) == nil)
check("elapsed: the time comes from `now`, nothing else (the same reset a minute later has gone a minute further)",
      near(Pace.elapsed(now.addingTimeInterval(3600), fiveW, now: now.addingTimeInterval(60)), 100 * (1 - 3540 / fiveW)))
// the thresholds: used minus gone, more than +10 is ahead, less than −10 room to spare, exactly ±10 and between on pace
check("verdict: exactly +10 points is on pace, just over is ahead of pace", Pace.verdict(used: 50, elapsed: 40) == .onPace && Pace.verdict(used: 50.001, elapsed: 40) == .ahead
      && Pace.verdict(used: 72, elapsed: 35) == .ahead)
check("verdict: exactly −10 points is on pace, just under is room to spare", Pace.verdict(used: 30, elapsed: 40) == .onPace && Pace.verdict(used: 29.999, elapsed: 40) == .spare
      && Pace.verdict(used: 12, elapsed: 60) == .spare)
check("verdict: level and near are on pace", Pace.verdict(used: 38, elapsed: 41) == .onPace && Pace.verdict(used: 0, elapsed: 0) == .onPace && Pace.verdict(used: 100, elapsed: 100) == .onPace)
check("verdict: cl_audit's three words", [Pace.Verdict.ahead, .onPace, .spare].map(\.words) == ["ahead of pace", "on pace", "room to spare"])
// when a pace is shown: 1% of the window gone at least, never at 100% used, never for an old number, never with nothing known
check("shown: at 1% gone it shows, just under 1% it does not", Pace.shown(used: 20, elapsed: 1, stale: false) == .ahead && Pace.shown(used: 20, elapsed: 0.99, stale: false) == nil
      && Pace.shown(used: 0, elapsed: 1, stale: false) == .onPace && Pace.shown(used: 50, elapsed: 100, stale: false) == .spare)
check("shown: at 0% gone (just reset) there is none", Pace.shown(used: 2, elapsed: 0, stale: false) == nil)
check("shown: at 100% used there is none (99.4% rounds to 99 and shows, 99.5% rounds to 100 and does not)",
      Pace.shown(used: 100, elapsed: 40, stale: false) == nil && Pace.shown(used: 99.5, elapsed: 40, stale: false) == nil && Pace.shown(used: 99.4, elapsed: 40, stale: false) == .ahead)
check("shown: a stale reading, no reset time or no number shows none", Pace.shown(used: 72, elapsed: 35, stale: true) == nil && Pace.shown(used: 72, elapsed: nil, stale: false) == nil
      && Pace.shown(used: nil, elapsed: 35, stale: false) == nil)
check("spoken: the share of the window gone and the pace, in cl_audit's words",
      Pace.spoken(used: 38, elapsed: 41, stale: false) == "41% of the window gone, on pace" && Pace.spoken(used: 72, elapsed: 35, stale: false) == "35% of the window gone, ahead of pace"
      && Pace.spoken(used: 12, elapsed: 60, stale: false) == "60% of the window gone, room to spare")
check("spoken: the share gone is rounded to the nearest percent, as cl_audit's TimeGoneWords.gone does (41.4 → 41, 41.6 → 42, 0.4 → 0, 99.6 → 100)",
      Pace.spoken(used: 38, elapsed: 41.4, stale: false) == "41% of the window gone, on pace" && Pace.spoken(used: 38, elapsed: 41.6, stale: false) == "42% of the window gone, on pace"
      && Pace.spoken(used: 2, elapsed: 0.4, stale: false) == "0% of the window gone" && Pace.spoken(used: 2, elapsed: 99.6, stale: false)?.hasPrefix("100% of the window gone") == true)
check("spoken: a window just begun says how much has gone and no pace; an old number or no reset time says nothing",
      Pace.spoken(used: 2, elapsed: 0, stale: false) == "0% of the window gone" && Pace.spoken(used: 72, elapsed: 35, stale: true) == nil && Pace.spoken(used: 72, elapsed: nil, stale: false) == nil)

// the rows of a block: the three sample states of the sketch (usage-pace-sketch.html), by the time left to each reset
let aheadBlock = make(level(five: 72, fiveIn: 3.25 * 3600, week: 40, weekIn: 4 * 86400 + 3600))
check("a row: 72% used with 35% gone is ahead of pace, its words end with the badge's and it speaks both",
      near(aheadBlock.rows[0].elapsed, 35) && aheadBlock.rows[0].pace == .ahead && aheadBlock.rows[0].text == "5-hour ahead of pace 72% in 3h 15m"
      && aheadBlock.rows[0].spoken == "5-hour 72% in 3h 15m, 35% of the window gone, ahead of pace", "\(aheadBlock.rows[0])")
check("a row: the week at 40% with 42% gone is on pace and the badge says so",
      aheadBlock.rows[1].pace == .onPace && aheadBlock.rows[1].text.hasPrefix("Week on pace ") && aheadBlock.rows[1].spoken.hasSuffix("% of the window gone, on pace"), "\(aheadBlock.rows[1])")
let spareBlock = make(level(five: 8, fiveIn: 2.75 * 3600, week: 12, weekIn: 2 * 86400 + 19 * 3600))
check("a row: the week at 12% with 60% gone has room to spare", spareBlock.rows[1].pace == .spare && spareBlock.rows[1].text.hasPrefix("Week room to spare ") && near(spareBlock.rows[1].elapsed, 100 * (1 - (2 * 86400 + 19 * 3600) / weekW)))
check("the block's spoken text has each row's window and pace; the shown lines are the visible words only",
      aheadBlock.spoken.contains("35% of the window gone, ahead of pace") && aheadBlock.spoken.contains("of the window gone, on pace")
      && !aheadBlock.lines.joined().contains("of the window gone") && aheadBlock.lines.contains("5-hour ahead of pace 72% in 3h 15m"), aheadBlock.spoken)
// the hard cases
let justReset = make(level(five: 1, fiveIn: fiveW, week: 2, weekIn: weekW))
check("hard case: just reset (0% gone): the time bar is empty (0), no badge, nothing but the share of the window said",
      justReset.rows.allSatisfy { near($0.elapsed, 0) && $0.pace == nil } && justReset.rows[0].text == "5-hour 1% in 5h 0m" && justReset.rows[0].spoken.hasSuffix(", 0% of the window gone"), "\(justReset.rows)")
var noReset = level(five: 21, week: 38)
noReset.fiveHourResets = nil; noReset.weekResets = nil
let noResetBlock = make(noReset)
check("hard case: no reset time known: no time bar, no badge, no word of the window",
      noResetBlock.rows.allSatisfy { $0.elapsed == nil && $0.pace == nil && !$0.spoken.contains("window gone") } && noResetBlock.rows.map(\.text) == ["5-hour 21%", "Week 38%"], "\(noResetBlock.rows)")
check("hard case: no 5-hour limit: the week's row alone, with its pace", no5h.rows.map(\.id) == ["wk"] && no5h.rows[0].elapsed != nil)
let staleBlock = make(level(five: 72, fiveIn: 3.25 * 3600, week: 38, weekIn: 4 * 86400, ago: 3 * 3600))
check("hard case: a stale reading (last known): no time bar, no badge, nothing of the window spoken",
      staleBlock.rows.allSatisfy { $0.elapsed == nil && $0.pace == nil && !$0.spoken.contains("window gone") && !$0.spoken.contains("pace") }, "\(staleBlock.rows)")
let fullWeek = make(level(five: 64, fiveIn: 1.5 * 3600, week: 100, weekIn: 2 * 86400 + 3 * 3600))
check("hard case: 100% used: the time bar stays (how far through the wait), no badge",
      fullWeek.rows[1].share == "100%" && fullWeek.rows[1].elapsed != nil && fullWeek.rows[1].pace == nil && fullWeek.rows[1].text.hasPrefix("Week 100% back "), "\(fullWeek.rows[1])")
check("hard case: 100% used: the spoken text keeps the share of the window gone and says no pace (the badge is hidden)",
      fullWeek.rows[1].spoken.contains("% of the window gone") && !fullWeek.rows[1].spoken.contains("pace") && !fullWeek.rows[1].spoken.contains("room to spare")
      && Pace.spoken(used: 100, elapsed: 20, stale: false) == "20% of the window gone" && Pace.spoken(used: 2, elapsed: 0.4, stale: false) == "0% of the window gone",
      fullWeek.rows[1].spoken)
check("hard case: a window that has reset since shows no time bar for its dash", weekOnly.rows[0].p == nil && weekOnly.rows[0].elapsed == nil && weekOnly.rows[0].pace == nil)
// the menu builds its rows with the time it is given, so opening it again later moves the bar on
let laterBlock = QCMenuProfile.make(profile: main, level: level(five: 72, fiveIn: 3.25 * 3600, week: 40, weekIn: 4 * 86400 + 3600, ago: -3580), address: mainAddress, problem: nil,
                                    now: now.addingTimeInterval(3600))
check("the rows follow the `now` the menu is built with (an hour later the 5-hour window has gone 55%)", near(laterBlock.rows[0].elapsed, 55) && laterBlock.rows[0].pace == .ahead, "\(laterBlock.rows[0])")
// the picture: the row is as tall as before and the used bar does not move; the badge's width is always reserved (shown or not), so the block is as wide in every state
check("height: with or without a time bar and a badge, a block is as tall as ever (rows 16 pt, the same rows)",
      QCMenuUsageBlock.height(aheadBlock) == QCMenuUsageBlock.height(rich) && QCMenuUsageBlock.height(noResetBlock) == QCMenuUsageBlock.height(rich)
      && QCMenuUsageBlock.height(staleBlock) == QCMenuUsageBlock.height(rich) && QCMenuUsageBlock.height(justReset) == QCMenuUsageBlock.height(rich)
      && aheadBlock.shape == rich.shape && QCMenuUsageBlock(aheadBlock, pick: {}).frame.height == QCMenuUsageBlock(rich, pick: {}).frame.height)
// the time bar's geometry (cl_audit's, docs/design/usage-pace-harmonize-sketch.html): 3 pt thick, 3 pt above the used bar; in a 16 pt row the
// time bar is 0–3 and the used bar 6–11, so the row, and the menu, get no taller
let rowTop = 100.0
let usedBar = NSRect(x: QCMenuUsageBlock.barX, y: rowTop + QCMenuUsageBlock.barTop, width: 110, height: 5)
let timeBar = QCPaceBar.rect(above: usedBar)
check("time bar: 3 pt thick, 3 pt above the used bar, the same width and start",
      timeBar.height == 3 && QCPaceBar.height == 3 && timeBar.maxY + 3 == usedBar.minY && QCPaceBar.gap == 3 && timeBar.minX == usedBar.minX && timeBar.width == usedBar.width)
check("time bar: in the 16 pt row it is 0–3 and the used bar 6–11 (the used bar 0.5 pt lower than before, the menu no taller)",
      timeBar.minY - rowTop == 0 && timeBar.maxY - rowTop == 3 && usedBar.minY - rowTop == 6 && usedBar.maxY - rowTop == 11 && usedBar.maxY - rowTop <= QCMenuUsageBlock.rowH)
let timeBarDark = QCPaceBar.colours(dark: true)
check("time bar: #ffffff80 on a #ffffff12 track, neutral (never a level's colour)",
      timeBarDark.fill == NSColor(white: 1, alpha: 0x80 / 255) && timeBarDark.track == NSColor(white: 1, alpha: 0x12 / 255)
      && QCPaceBar.colours(dark: false).fill == NSColor(white: 0, alpha: 0x80 / 255))
check("chip: it fits the 16 pt row (14 pt high), radius 6, padding 0 6, 10.5 semibold",
      QCPaceBadge.height <= QCMenuUsageBlock.rowH && QCPaceBadge.height == 14 && QCPaceBadge.radius == 6 && QCPaceBadge.padX == 6
      && QCPaceBadge.font.pointSize == 10.5 && QCPaceBadge.width("ahead of pace") > QCPaceBadge.width("on pace"))
check("chip: on pace #8e8e931f behind #ececeecc, room to spare #22c55e33 behind #22c55e, ahead of pace #ef444433 behind #ef4444",
      QCPaceBadge.colours(.even, dark: true).tint == NSColor(srgbRed: 0x8e / 255, green: 0x8e / 255, blue: 0x93 / 255, alpha: 0x1f / 255)
      && QCPaceBadge.colours(.even, dark: true).text == NSColor(srgbRed: 0xec / 255, green: 0xec / 255, blue: 0xee / 255, alpha: 0xcc / 255)
      && QCPaceBadge.colours(.spare).text == NSColor(srgbRed: 0x22 / 255, green: 0xc5 / 255, blue: 0x5e / 255, alpha: 1)
      && QCPaceBadge.colours(.spare).tint == NSColor(srgbRed: 0x22 / 255, green: 0xc5 / 255, blue: 0x5e / 255, alpha: 0x33 / 255)
      && QCPaceBadge.colours(.ahead).text == NSColor(srgbRed: 0xef / 255, green: 0x44 / 255, blue: 0x44 / 255, alpha: 1)
      && QCPaceBadge.colours(.ahead).tint == NSColor(srgbRed: 0xef / 255, green: 0x44 / 255, blue: 0x44 / 255, alpha: 0x33 / 255))
check("chip: on a light menu, as cl_audit draws it: the system red and green, each on its colour at 20%; on pace the label colour (80%) on the same grey",
      QCPaceBadge.colours(.ahead, dark: false).text == NSColor.systemRed && QCPaceBadge.colours(.ahead, dark: false).tint == NSColor.systemRed.withAlphaComponent(0x33 / 255)
      && QCPaceBadge.colours(.spare, dark: false).text == NSColor.systemGreen && QCPaceBadge.colours(.spare, dark: false).tint == NSColor.systemGreen.withAlphaComponent(0x33 / 255)
      && QCPaceBadge.colours(.even, dark: false).text == NSColor.labelColor.withAlphaComponent(0.8)
      && QCPaceBadge.colours(.even, dark: false).tint == QCPaceBadge.colours(.even, dark: true).tint
      && QCPaceBadge.colours(.ahead, dark: false).text != QCPaceBadge.colours(.ahead, dark: true).text)
check("chip: three tones, red on a red tint, green on a green tint, grey on a grey tint; the words' tones",
      QCPaceBadge.colours(.ahead).text == LevelInk.red && QCPaceBadge.colours(.spare).text == LevelInk.green && QCPaceBadge.colours(.even).tint != QCPaceBadge.colours(.ahead).tint
      && aheadBlock.rows[0].pace?.tone == .ahead && spareBlock.rows[1].pace?.tone == .spare && aheadBlock.rows[1].pace?.tone == .even)
// the name column: the widest name, 6 pt, the widest chip; the bars start after it, the same x in every row and state
check("name column: the widest name (\"5-hour\"), 6 pt, then the widest chip; the chip starts right after the name",
      QCMenuUsageBlock.labelW == ceil(("5-hour" as NSString).size(withAttributes: [.font: QCMenuUsageBlock.rowFont]).width)
      && QCPaceBadge.nameGap == 6 && QCMenuUsageBlock.widestChip == QCPaceBadge.width("ahead of pace")
      && QCMenuUsageBlock.nameColumn == QCMenuUsageBlock.labelW + 6 + QCPaceBadge.width("ahead of pace")
      && QCMenuUsageBlock.chipX == 14 + QCMenuUsageBlock.labelW + 6 && QCMenuUsageBlock.barX == 14 + QCMenuUsageBlock.nameColumn + 8,
      "\(QCMenuUsageBlock.labelW) \(QCMenuUsageBlock.widestChip) \(QCMenuUsageBlock.chipX) \(QCMenuUsageBlock.barX)")
check("name column: about the sketch's 36 + 6 + 86 = 128 pt (measured here in AppKit, a point or two either way)",
      abs(QCMenuUsageBlock.nameColumn - 128) <= 3 && abs(QCMenuUsageBlock.labelW - 36) <= 2 && abs(QCPaceBadge.width("ahead of pace") - 86) <= 2,
      "\(QCMenuUsageBlock.nameColumn) \(QCMenuUsageBlock.labelW) \(QCPaceBadge.width("ahead of pace"))")
check("width: a block with bars is as wide as its row needs (14, the name column, the bar, the share, the longest time to the reset, 14), more than one with no bars",
      QCMenuUsageBlock.width(aheadBlock) > QCMenuUsageBlock.width(none) && QCMenuUsageBlock.width(aheadBlock) >=
      14 + QCMenuUsageBlock.nameColumn + 8 + 110 + 8 + 36 + 8 + QCMenuUsageBlock.resetColumn(aheadBlock) + 14,
      "\(QCMenuUsageBlock.width(aheadBlock)) \(QCMenuUsageBlock.width(none))")
check("width: about the sketch's 390 pt (14 + 36 + 6 + 86 + 8 + 110 + 8 + 36 + 8 + 64 + 14), a point or two either way",
      abs(QCMenuUsageBlock.width(aheadBlock) - 390) <= 4, "\(QCMenuUsageBlock.width(aheadBlock))")
check("width: the same in every state, so a fresh answer is taken in place and the menu does not change width with the numbers (badge shown or not)",
      Set([aheadBlock, spareBlock, rich, justReset, noResetBlock, staleBlock].map { QCMenuUsageBlock.width($0) }).count == 1
      && QCMenuUsageBlock.width(staleBlock) == QCMenuUsageBlock.width(aheadBlock),
      "\([aheadBlock, spareBlock, rich, justReset, noResetBlock, staleBlock].map { QCMenuUsageBlock.width($0) })")
check("width: the chip column is as wide as the widest of the three, whether a chip shows or not",
      QCMenuUsageBlock.widestChip == max(QCPaceBadge.width("ahead of pace"), QCPaceBadge.width("on pace"), QCPaceBadge.width("room to spare")))
// drawn once into a bitmap: nothing is shown or heard
for m in [aheadBlock, spareBlock, justReset, noResetBlock, staleBlock, fullWeek] {
    let v = QCMenuUsageBlock(m, pick: {})
    if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: rep) }
}
check("the picture: a chip starts right after the name, the same x on every row, and ends before the bars start (the gap to spare)",
      [aheadBlock, spareBlock].allSatisfy { m in
          m.rows.allSatisfy { r in
              guard let pace = r.pace else { return true }
              return QCMenuUsageBlock.chipX == 14 + QCMenuUsageBlock.labelW + 6
                  && QCMenuUsageBlock.chipX + QCPaceBadge.width(pace.words) + 8 <= QCMenuUsageBlock.barX
                  && QCMenuUsageBlock.barX + 110 + 8 + 36 + 8 + QCMenuUsageBlock.resetColumn(m) + 14 <= QCMenuUsageBlock.width(m)
          }
      } && aheadBlock.rows.compactMap(\.pace).count == 2)
check("the picture: the bars start at the same x in a block with chips, with none, with no reset time and with old numbers (the column is reserved)",
      [aheadBlock, rich, justReset, noResetBlock, staleBlock].allSatisfy { m in
          QCMenuUsageBlock.barX == 14 + QCMenuUsageBlock.nameColumn + 8
              && QCMenuUsageBlock.width(m) >= QCMenuUsageBlock.barX + 110 + 8 + 36 + 8 + QCMenuUsageBlock.resetColumn(m) + 14
      })
// a stale block (last known) in an open menu takes a fresh model of the same shape in place: the width it was given holds the
// badges (their room is always reserved)
let staleOpen = QCMenuUsageBlock(staleBlock, pick: {})
check("live: a last-known block is taken over in place by a fresh answer with badges (same shape, same width)",
      staleOpen.model.rows.allSatisfy { $0.pace == nil } && staleBlock.shape == aheadBlock.shape && QCMenuUsageBlock.width(aheadBlock) <= staleOpen.frame.width)
staleOpen.reload(aheadBlock)
check("live: after the reload the block holds the fresh model, badges and bars in", staleOpen.model == aheadBlock && staleOpen.model.rows[0].pace == .ahead && staleOpen.model.rows.allSatisfy { $0.elapsed != nil })

// ── old numbers' words (QCOldNumbers: cl_audit's StatusRecord.swift OldNumbers, the same boundaries) ───────────────────
let oldNoon: Date = {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    return cal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 15, minute: 0))!         // a Saturday
}()
let oldUTC: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
func minsAgo(_ m: Double) -> Date { oldNoon.addingTimeInterval(-m * 60) }
check("age words: minutes up to 59 min, then hours and minutes ('1 h 0 min', '2 h 10 min', '9 h 59 min')",
      [0, 1, 43, 59].map(QCOldNumbers.span) == ["0 min", "1 min", "43 min", "59 min"]
      && [60, 61, 130, 599].map(QCOldNumbers.span) == ["1 h 0 min", "1 h 1 min", "2 h 10 min", "9 h 59 min"], "\([0, 59, 60, 130, 599].map(QCOldNumbers.span))")
check("age words: from 10 h the hours alone ('10 h', '14 h', '23 h'), from a day the days ('1 d', '2 d')",
      [600, 614, 839, 1439].map(QCOldNumbers.span) == ["10 h", "10 h", "13 h", "23 h"] && [840].map(QCOldNumbers.span) == ["14 h"]
      && [1440, 1500, 2879, 2880, 3000].map(QCOldNumbers.span) == ["1 d", "1 d", "1 d", "2 d", "2 d"], "\([600, 840, 1439, 1440, 2880].map(QCOldNumbers.span))")
check("age words: a span below nothing reads 0 min", QCOldNumbers.span(-5) == "0 min")
check("age words: the header's tag is the span and 'old' ('43 min old', '2 h 10 min old', '14 h old', '1 d old')",
      QCOldNumbers.age(minsAgo(43), now: oldNoon) == "43 min old" && QCOldNumbers.age(minsAgo(130), now: oldNoon) == "2 h 10 min old"
      && QCOldNumbers.age(minsAgo(14 * 60), now: oldNoon) == "14 h old" && QCOldNumbers.age(minsAgo(24 * 60), now: oldNoon) == "1 d old"
      && QCOldNumbers.age(minsAgo(50 * 60), now: oldNoon) == "2 d old")
check("age words: the muted line's 'ago' (under a minute 'just now')",
      QCOldNumbers.ago(oldNoon.addingTimeInterval(-30), now: oldNoon) == "just now" && QCOldNumbers.ago(minsAgo(1), now: oldNoon) == "1 min ago"
      && QCOldNumbers.ago(minsAgo(12), now: oldNoon) == "12 min ago" && QCOldNumbers.ago(minsAgo(130), now: oldNoon) == "2 h 10 min ago")
check("icon age: at most three characters; minutes '43m', from an hour '3h', from a day '2d', never past '99d'",
      QCOldNumbers.tiny(minsAgo(43), now: oldNoon) == "43m" && QCOldNumbers.tiny(minsAgo(59), now: oldNoon) == "59m" && QCOldNumbers.tiny(minsAgo(60), now: oldNoon) == "1h"
      && QCOldNumbers.tiny(minsAgo(3 * 60 + 40), now: oldNoon) == "3h" && QCOldNumbers.tiny(minsAgo(23 * 60 + 59), now: oldNoon) == "23h"
      && QCOldNumbers.tiny(minsAgo(24 * 60), now: oldNoon) == "1d" && QCOldNumbers.tiny(minsAgo(2 * 1440 + 5), now: oldNoon) == "2d"
      && QCOldNumbers.tiny(minsAgo(400 * 1440), now: oldNoon) == "99d")
check("when: today it is the time ('14:02'), within 6 days the day and time ('Fri 14:02'), before that the date ('28 Nov 14:02')",
      QCOldNumbers.time(minsAgo(58), now: oldNoon, calendar: oldUTC) == "14:02"
      && QCOldNumbers.time(minsAgo(1440 + 58), now: oldNoon, calendar: oldUTC) == "Fri 14:02"
      && QCOldNumbers.time(minsAgo(7 * 1440 + 58), now: oldNoon, calendar: oldUTC) == "28 Nov 14:02",
      "\(QCOldNumbers.time(minsAgo(58), now: oldNoon, calendar: oldUTC)) \(QCOldNumbers.time(minsAgo(1440 + 58), now: oldNoon, calendar: oldUTC)) \(QCOldNumbers.time(minsAgo(7 * 1440 + 58), now: oldNoon, calendar: oldUTC))")
check("the muted line: 'Updated 14:02 · 12 min ago' and 'Updated 14:02 · just now'",
      QCOldNumbers.updatedAgo(minsAgo(12), now: oldNoon, calendar: oldUTC) == "Updated 14:48 · 12 min ago"
      && QCOldNumbers.updatedAgo(oldNoon, now: oldNoon, calendar: oldUTC) == "Updated 15:00 · just now", QCOldNumbers.updatedAgo(minsAgo(12), now: oldNoon, calendar: oldUTC))
check("the amber line: the time, then 'the last read failed' or 'reading now…' (reading wins), or the time alone when not known; no reason is ever named",
      QCOldNumbers.line(from: minsAgo(58), failed: true, reading: false, now: oldNoon, calendar: oldUTC) == "Numbers from 14:02 · the last read failed"
      && QCOldNumbers.line(from: minsAgo(58), failed: false, reading: true, now: oldNoon, calendar: oldUTC) == "Numbers from 14:02 · reading now…"
      && QCOldNumbers.line(from: minsAgo(58), failed: true, reading: true, now: oldNoon, calendar: oldUTC) == "Numbers from 14:02 · reading now…"
      && QCOldNumbers.line(from: minsAgo(58), failed: false, reading: false, now: oldNoon, calendar: oldUTC) == "Numbers from 14:02"
      && QCOldNumbers.line(from: nil, failed: true, reading: false, now: oldNoon, calendar: oldUTC) == "Last known numbers · the last read failed"
      && QCOldNumbers.line(from: minsAgo(1440 + 58), failed: true, reading: false, now: oldNoon, calendar: oldUTC) == "Numbers from Fri 14:02 · the last read failed"
      && !["busy", "internet", "next try", "sign-in"].contains { QCOldNumbers.line(from: minsAgo(58), failed: true, reading: false, now: oldNoon, calendar: oldUTC).contains($0) })
check("the failed line: 'Last refresh failed', no reason and no next try", QCOldNumbers.failedLine == "Last refresh failed")

// ── S: old numbers the cl_audit way: the 15 minutes, the failed-try line, the amber age and line, the full limit, the height ─────
check("15 minutes: the kit's greyAfter is 15 min and the 5 minutes for acting stay", QuickChatLevel.ages.greyAfter == 15 * 60 && QuickChatLevel.ages.freshFor == 5 * 60)
check("15 minutes: up to 5 min the numbers act; from 5 to 15 they don't but are not old; past 15 they are old (14:59 is not, 15:01 is)",
      level(five: 40, week: 88, ago: 5 * 60).display(now).tier == .fresh && level(five: 40, week: 88, ago: 5 * 60 + 1).display(now).tier == .lastKnown
      && level(five: 40, week: 88, ago: 14 * 60 + 59).display(now).tier == .lastKnown
      && level(five: 40, week: 88, ago: 15 * 60).display(now).tier == .lastKnown && level(five: 40, week: 88, ago: 15 * 60 + 1).display(now).tier == .stale
      && level(five: 40, week: 88, ago: 6 * 60).age(now) != .fresh && level(five: 40, week: 88, ago: 14 * 60).age(now) != .fresh)
let atEdge = make(level(five: 40, week: 88, ago: 15 * 60)), pastEdge = make(level(five: 40, week: 88, ago: 15 * 60 + 1))
check("15 minutes: at 15 min the block looks fresh (colours, time bars, chips, the muted line); a second past it is old: hatched, no time bar, no chip, '15 min old'",
      !atEdge.old && atEdge.headNote == nil && atEdge.updated == upd(15 * 60) && atEdge.rows.allSatisfy { !$0.stale && $0.elapsed != nil && $0.pace != nil } && atEdge.dotP == 88
      && pastEdge.old && pastEdge.headNote == "15 min old" && pastEdge.dotP == nil && pastEdge.rows.allSatisfy { $0.stale && $0.elapsed == nil && $0.pace == nil }
      && pastEdge.updated == from(15 * 60 + 1), "\(atEdge.lines) \(pastEdge.lines)")
// the failed-try line, while the numbers are still recent
let recentFailed = make(level(five: 13, week: 88, ago: 12 * 60), failedAt: justFailed)
check("failed try, recent numbers: 'Updated … · 12 min ago' and under it 'Last refresh failed', nothing amber, the numbers as fresh ones",
      recentFailed.updated == upd(12 * 60) && recentFailed.failedLine == "Last refresh failed" && !recentFailed.old && recentFailed.headNote == nil
      && Array(recentFailed.lines.suffix(2)) == [upd(12 * 60), "Last refresh failed"] && recentFailed.rows.allSatisfy { !$0.stale && $0.elapsed != nil }, "\(recentFailed.lines)")
check("failed try: only the numbers it concerns: one before they were read is history, none known (after a restart) says nothing, a fresh answer has none",
      make(level(five: 13, week: 88, ago: 12 * 60), failedAt: now.addingTimeInterval(-20 * 60)).failedLine == nil && make(level(five: 13, week: 88, ago: 12 * 60), failedAt: nil).failedLine == nil
      && make(level(five: 13, week: 88, ago: 20)).failedLine == nil && none.failedLine == nil)
check("failed try: the line takes 15 pt of its own (the muted 'Updated' line is always there, so only this one is new)",
      recentFailed.shape == [2, 0, 1, 1] && rich.shape == [2, 0, 1, 0] && QCMenuUsageBlock.height(recentFailed) == QCMenuUsageBlock.height(rich) + QCMenuUsageBlock.noteH && QCMenuUsageBlock.noteH == 15)
// old numbers, the last read failed (S2), no failure known, one before the numbers, and a read under way (S4)
let old43 = level(five: 31, fiveIn: 3 * 3600 + 53 * 60, week: 20, weekIn: 5 * 86400 + 21 * 3600, ago: 43 * 60)
let o43 = make(old43, failedAt: justFailed)
check("old, 43 min, the last read failed: '43 min old' in the header, hatched rows with dimmed shares and their reset times, no time bar, no chip, and one amber line",
      o43.old && o43.oldAge == "43 min old" && o43.headNote == "43 min old" && o43.fullNote == nil && o43.dotP == nil && o43.failedLine == nil
      && o43.rows.map(\.share) == ["31%", "20%"] && o43.rows.map(\.resets) == ["in 3h 53m", "in 5d 21h"] && o43.rows.allSatisfy { $0.stale && $0.elapsed == nil && $0.pace == nil }
      && o43.updated == from(43 * 60, failed: true) && o43.updated?.hasSuffix(" · the last read failed") == true && o43.updatedTime == QCOldNumbers.time(now.addingTimeInterval(-43 * 60), now: now)
      && o43.lines.last == o43.updated && o43.spoken.contains("43 min old"), "\(o43.lines)")
check("old, 43 min: no failure known: the time alone ('Numbers from 14:02'); a failure from before the numbers is not said; neither names a reason or a next try",
      make(old43).updated == from(43 * 60) && make(old43, failedAt: now.addingTimeInterval(-3600)).updated == from(43 * 60)
      && !o43.lines.joined().lowercased().contains("busy") && !o43.lines.joined().lowercased().contains("internet") && !o43.lines.joined().contains("next try"))
let o43Reading = make(old43, reading: true, failedAt: justFailed)
check("old, 43 min, a read is under way (S4): 'Numbers from … · reading now…' in place of the failure (the line is there either way)",
      o43Reading.updated == from(43 * 60, failed: true, reading: true) && o43Reading.updated?.hasSuffix(" · reading now…") == true && o43Reading.isReading && o43Reading.reading
      && o43Reading.idleUpdated == o43.updated && o43Reading.notReading == o43 && o43Reading.shape == o43.shape, "\(o43Reading.lines)")
// the age's words in the header at each boundary, and the day in the line for numbers from before today (S3)
for (mins, words) in [(30, "30 min old"), (59, "59 min old"), (60, "1 h 0 min old"), (130, "2 h 10 min old"), (599, "9 h 59 min old"), (600, "10 h old"),
                      (839, "13 h old"), (840, "14 h old"), (1439, "23 h old"), (1440, "1 d old"), (2879, "1 d old"), (2880, "2 d old")] {
    let b = make(level(five: 10, week: 20, ago: Double(mins) * 60 + 1))
    check("header age at \(mins) min: '\(words)'", b.old && b.headNote == words && b.oldAge == words, "\(String(describing: b.headNote))")
}
let o26 = make(level(five: 30, fiveIn: -60, week: 38, weekIn: 4 * 86400 + 3600, ago: 26 * 3600), failedAt: justFailed)
check("old, a day old (S3): '1 d old', the 5-hour window reset since says a dash, the line has the day it is from ('Numbers from Sat 14:02 · the last read failed')",
      o26.headNote == "1 d old" && o26.rows.map(\.share) == ["–", "38%"] && o26.rows[0].stale && o26.rows[1].resets == "in 4d 1h"
      && (o26.updatedTime ?? "").range(of: #"^[A-Z][a-z]{2} \d\d:\d\d$"#, options: .regularExpression) != nil && o26.updated == from(26 * 3600, failed: true)
      && o26.updated?.hasPrefix("Numbers from " + (o26.updatedTime ?? "?") + " · the last read failed") == true, "\(o26.lines)")
// a full limit that is old (S5): the age joins the full note in the header
let s5 = make(level(five: 64, fiveIn: 90 * 60, week: 100, weekIn: 2 * 86400 + 3 * 3600, ago: 130 * 60), failedAt: justFailed)
check("old, a full week 2 h 10 min old (S5): 'Week full · 2 h 10 min old' in amber at the header's right, the row hatched at 100% with when it is back, no chip, the amber line",
      s5.fullNote == "Week full" && s5.headNote == "Week full · 2 h 10 min old" && s5.old && s5.dotP == nil && s5.rows.map(\.share) == ["64%", "100%"] && s5.rows[1].resets.hasPrefix("back")
      && s5.rows.allSatisfy { $0.stale && $0.pace == nil && $0.elapsed == nil } && s5.updated == from(130 * 60, failed: true) && s5.lines[0] == "Claude Main  Week full · 2 h 10 min old"
      && s5.spoken.contains("Week full · 2 h 10 min old"), "\(s5.lines)")
// the menu doesn't change height when an answer arrives live: the line under the bars is always there
check("height: fresh, recent, old and reading blocks are all as tall as each other (one line under the bars), only the failed-try line adds its own",
      [recentFailed.shape, o43.shape, o43Reading.shape, s5.shape, o26.shape, pastEdge.shape, atEdge.shape].allSatisfy { $0 == rich.shape || $0 == [2, 0, 1, 1] }
      && [o43, o43Reading, s5, o26, pastEdge, atEdge, lastKnown].allSatisfy { QCMenuUsageBlock.height($0) == QCMenuUsageBlock.height(rich) },
      "\([o43, o43Reading, s5, o26].map { QCMenuUsageBlock.height($0) }) \(QCMenuUsageBlock.height(rich))")
let liveOld = QCMenuUsageBlock(o43Reading) {}
let liveOldHeight = liveOld.frame.height
liveOld.reload(make(level(five: 50, week: 90)))
check("live: a fresh answer replaces old numbers being read, in place: the same height, the bars and chips back, the muted line",
      liveOld.frame.height == liveOldHeight && liveOld.frame.height == QCMenuUsageBlock.height(rich) && !liveOld.model.old && liveOld.model.updated == upd(20)
      && liveOld.model.rows.allSatisfy { !$0.stale && $0.elapsed != nil } && liveOld.model.headNote == nil, "\(liveOld.model.lines)")
let liveFailed = QCMenuUsageBlock(recentFailed) {}
let liveFailedHeight = liveFailed.frame.height
liveFailed.reload(make(level(five: 50, week: 90)))
check("live: a fresh answer takes the failed-try line away in place: the block keeps its height with the line's room blank",
      liveFailed.model.failedLine == nil && liveFailed.model.updated == upd(20) && liveFailed.frame.height == liveFailedHeight
      && liveFailedHeight == QCMenuUsageBlock.height(rich) + QCMenuUsageBlock.noteH, "\(liveFailed.model.lines)")
let liveGrow = QCMenuUsageBlock(make(level(five: 13, week: 88, ago: 12 * 60))) {}
liveGrow.reload(recentFailed)
check("live: a try that fails in an open menu adds a line the open menu has no room for: it waits for the next open",
      liveGrow.model.failedLine == nil && liveGrow.model == lastKnown)
let liveOldFail = QCMenuUsageBlock(o43Reading) {}
liveOldFail.reload(o43)
check("live: a read that ends with no answer on old numbers: 'Numbers from … · the last read failed' in place of 'reading now…', the same height",
      liveOldFail.model.updated == o43.updated && !liveOldFail.model.reading && liveOldFail.frame.height == QCMenuUsageBlock.height(rich))
// a read that ends with an answer which changes the height: the old line stops saying the last read failed (made again from what is
// known now, not restored from before the read)
let liveGone = QCMenuUsageBlock(o43Reading) {}
let liveGoneHeight = liveGone.frame.height
liveGone.reload(make(level(five: nil, week: 20, ago: 1)))
check("live: an answer that changes the height leaves old numbers waiting, no longer 'reading now…' and no longer 'the last read failed'",
      liveGone.model.old && liveGone.model.rows.count == 2 && !liveGone.model.reading && liveGone.model.updated == from(43 * 60) && liveGone.model.updated?.contains("failed") == false
      && liveGone.frame.height == liveGoneHeight, "\(liveGone.model.lines)")
// …and the same when the new block is too wide for the menu (the width guard): the reading words still go
let wideProfile = Profile(id: "main", name: String(repeating: "Wide ", count: 14), folder: "~/.claude-sample-main")
let liveWide = QCMenuUsageBlock(o43Reading) {}
let wideModel = make(old43, profile: wideProfile)
liveWide.reload(wideModel)
check("live: a block too wide for the menu is not taken, but 'reading now…' still goes (and what is known of the last try is said)",
      QCMenuUsageBlock.width(wideModel) > liveWide.frame.width && liveWide.model.title == o43.title && !liveWide.model.reading && liveWide.model.updated == from(43 * 60), "\(liveWide.model.lines)")
// ── why the last read failed: three reasons, each in plain words ───────────────────────────────────────
let whys: [(QCReadFailure, old: String, recent: String)] = [
    (.noNumbers, "Claude Code had no new numbers", "Claude Code had no new numbers"),
    (.noAnswer, "no answer from Claude Code", "No answer from Claude Code"),
    (.other, "the last read failed", "Last refresh failed")]
check("failed why: the amber line says each reason in its own words, after the time",
      whys.allSatisfy { w in from(43 * 60, failed: true, why: w.0) == from(43 * 60) + " · " + w.old }
      && from(43 * 60, failed: true, why: .noNumbers).hasSuffix("· Claude Code had no new numbers")
      && from(43 * 60, failed: true, why: .noAnswer).hasSuffix("· no answer from Claude Code"), "\(whys.map { from(43 * 60, failed: true, why: $0.0) })")
check("failed why: with no failure, or while reading, no reason shows (reading wins; the time alone otherwise)",
      whys.allSatisfy { from(43 * 60, failed: false, why: $0.0) == from(43 * 60) && from(43 * 60, failed: true, why: $0.0, reading: true) == from(43 * 60, reading: true) })
check("failed why: the muted line says each reason; the plain failure is still 'Last refresh failed'",
      whys.allSatisfy { QCOldNumbers.failedLine($0.0) == $0.recent } && QCOldNumbers.failedLine == "Last refresh failed" && QCReadFailure.other.old == "the last read failed")
let plumbing = ["get_usage", "rate_limits", "null", "API", "endpoint", "usage service", "request", "control"]
check("failed why: no plumbing in any of the words",
      whys.allSatisfy { w in plumbing.allSatisfy { !w.old.contains($0) && !w.recent.contains($0) } })
for (why, oldWords, recentWords) in whys {
    let o = make(old43, failedAt: justFailed, why: why), r = make(level(five: 13, week: 88, ago: 12 * 60), failedAt: justFailed, why: why)
    check("failed why \(why): old numbers' amber line ends '· \(oldWords)', in the header's age and the shape as before",
          o.old && o.updated == from(43 * 60, failed: true, why: why) && o.updated?.hasSuffix(" · " + oldWords) == true && o.why == why && o.headNote == "43 min old"
          && o.shape == o43.shape && o.failedLine == nil, "\(o.lines)")
    check("failed why \(why): recent numbers' muted line under 'Updated …' says '\(recentWords)'",
          r.failedLine == recentWords && r.updated == upd(12 * 60) && Array(r.lines.suffix(2)) == [upd(12 * 60), recentWords] && r.shape == recentFailed.shape, "\(r.lines)")
    // the menu is no wider than with today's words, and every height is the same
    check("failed why \(why): the block is no wider than with 'the last read failed' and no taller (nothing is cut)",
          QCMenuUsageBlock.width(o) <= QCMenuUsageBlock.width(o43) && QCMenuUsageBlock.width(r) <= QCMenuUsageBlock.width(recentFailed)
          && QCMenuUsageBlock.height(o) == QCMenuUsageBlock.height(o43) && QCMenuUsageBlock.height(r) == QCMenuUsageBlock.height(recentFailed),
          "\(QCMenuUsageBlock.width(o)) vs \(QCMenuUsageBlock.width(o43)); \(QCMenuUsageBlock.width(r)) vs \(QCMenuUsageBlock.width(recentFailed))")
    let blockOld = QCMenuUsageBlock(o) {}
    check("failed why \(why): the block built as the menu builds it is wide enough for the whole line", blockOld.frame.width >= QCMenuUsageBlock.width(o)
          && blockOld.frame.height == QCMenuUsageBlock.height(o))
    // an open menu: a read that ends for that reason replaces 'reading now…' in place
    let liveWhy = QCMenuUsageBlock(make(old43, reading: true, failedAt: justFailed, why: .other)) {}
    liveWhy.reload(o)
    check("live \(why): a read that ends for this reason says it in place of 'reading now…', the same height",
          liveWhy.model.updated == o.updated && !liveWhy.model.reading && liveWhy.frame.height == QCMenuUsageBlock.height(o43), "\(liveWhy.model.lines)")
    // the answer that changes the height: the line made again from what is known now keeps the reason of the last try
    let liveWhyGone = QCMenuUsageBlock(make(old43, reading: true, failedAt: justFailed, why: .other)) {}
    liveWhyGone.reload(make(level(five: nil, week: 20, ago: 1)))
    check("live \(why): an answer that changes the height says nothing of the earlier try", liveWhyGone.model.updated == from(43 * 60), "\(liveWhyGone.model.lines)")
    let readEnded = make(old43, reading: true, failedAt: justFailed, why: why).readEnded(failed: true, why: why)
    check("live \(why): readEnded makes the line again with the reason", readEnded.updated == o.updated && readEnded.why == why && !readEnded.reading)
}
// the amber line's time is measured as it is drawn: semibold
let pieces = QCMenuUsageBlock.amberPieces(o43)
let piecesWidth: CGFloat = pieces.map { (p: (text: String, font: NSFont, isTime: Bool)) -> CGFloat in (p.text as NSString).size(withAttributes: [.font: p.font]).width }.reduce(0, +)
let regularWidth: CGFloat = ((o43.updated ?? "") as NSString).size(withAttributes: [.font: QCMenuUsageBlock.accountFont]).width
check("amber line: the words before and after the time regular, the time semibold, together the line; measured so (a hair wider than all regular)",
      pieces.map(\.text).joined() == o43.updated && pieces.count == 3 && pieces[1].isTime && pieces[1].font == QCMenuUsageBlock.timeFont && piecesWidth > regularWidth,
      "\(pieces.map(\.text)) \(piecesWidth) \(regularWidth)")
// the picture (drawn into a bitmap: nothing is shown or heard); the look's constants
for m in [o43, o43Reading, o26, s5, recentFailed, atEdge, pastEdge] {
    let v = QCMenuUsageBlock(m, pick: {})
    if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: rep) }
}
check("look: the amber is #ffb24a on a dark menu and #a85f00 on a light one; the percentages dim to 45%; the hatch's stripes are 3 pt (a period of 6)",
      QCOldLook.amber(dark: true) == NSColor(srgbRed: 0xff / 255, green: 0xb2 / 255, blue: 0x4a / 255, alpha: 1)
      && QCOldLook.amber(dark: false) == NSColor(srgbRed: 0xa8 / 255, green: 0x5f / 255, blue: 0, alpha: 1)
      && QCOldLook.dim(dark: true) == NSColor(white: 1, alpha: 0x73 / 255) && QCOldLook.period == 6)
check("look: the line's words #f5c97a, their time #ffd28a and the dot #f5b54a on a dark menu",
      QCOldLook.line(dark: true).text == NSColor(srgbRed: 0xf5 / 255, green: 0xc9 / 255, blue: 0x7a / 255, alpha: 1)
      && QCOldLook.line(dark: true).time == NSColor(srgbRed: 0xff / 255, green: 0xd2 / 255, blue: 0x8a / 255, alpha: 1)
      && QCOldLook.line(dark: true).dot == NSColor(srgbRed: 0xf5 / 255, green: 0xb5 / 255, blue: 0x4a / 255, alpha: 1))
do {
    // the hatch is stripes of two greys across a 5 pt bar: drawn into a bitmap, both are there
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 120, pixelsHigh: 10, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    QCOldLook.hatch(NSBezierPath(roundedRect: NSRect(x: 0, y: 2.5, width: 120, height: 5), xRadius: 2.5, yRadius: 2.5), dark: true)
    NSGraphicsContext.restoreGraphicsState()
    var tones = Set<Int>()
    for x in 0..<120 { if let c = rep.colorAt(x: x, y: 5)?.usingColorSpace(.deviceRGB), c.alphaComponent > 0.5 { tones.insert(Int((c.redComponent * 10).rounded())) } }
    check("look: the hatched bar has a light and a dark stripe (cl_audit's greys)", tones.count >= 2, "\(tones)")
}

// ── the menu's items ────────────────────────────────────────────────────────────────────────────────
let work2 = Profile(id: "work", name: "Work", folder: "~/.claude-sample-work")
let infos: [QCStatusMenu.Info] = [
    .init(profile: main, level: level(five: 13, week: 88), address: mainAddress, problem: nil, standby: [KnownAccount(uuid: "u9", email: "zed@example.com")]),
    .init(profile: work2, level: nil, address: "ultra-2@example.com", problem: nil, standby: []),
]
var chosen: [String] = []
let items = QCStatusMenu.items(infos, now: now) { chosen.append($0) }
let blocks = items.compactMap { $0.view as? QCMenuUsageBlock }
check("the menu: a block per profile and a line between them", blocks.count == 2 && items.count == 3 && items[1].isSeparatorItem)
check("the menu: the first has its bars, the second 'No usage yet'", blocks.first?.model.lines.contains("Week on pace 88% in 1d 5h") == true && blocks.last?.model.lines.contains("No usage yet") == true)
let menuText = blocks.flatMap { $0.model.lines }.joined(separator: "\n")
check("the menu: no standby account's address in it (the words are 'hidden address', the same for every address)", !menuText.contains("zed") && menuText.contains(AddressText.hidden))
check("the menu: no address in full in it (masked only)", !menuText.contains("ultra-"))
check("the menu: the blocks are all as wide as the widest", Set(blocks.map(\.frame.width)).count == 1)
blocks.last?.press(); spin(0.1)
check("the menu: a click picks that profile", chosen == ["work"])

// ── standby accounts: a row each, in their profile's group, through the switch path that exists ─────────
// (sample addresses only: example.com / example.org)
var switched: [String] = []
// (the sample profiles here are not in the store: the click's own rule, still-standby and not waiting, is checked
// below against stored ones; here it lets every click through)
let realAllow = QCStatusMenu.allowSwitch
QCStatusMenu.allowSwitch = { _, _ in true }
let yan = KnownAccount(uuid: "u8", email: "yan.old@example.org")
let zedAddress = "zed@example.com", zedMasked = AddressText.mask(zedAddress)
func standbyMenu(_ infos: [QCStatusMenu.Info], switching: @escaping (Profile) -> Bool = { _ in false }, live: ((Profile) -> QCStatusMenu.Info)? = nil) -> [NSMenuItem] {
    QCStatusMenu.items(infos, now: now, live: live, switching: switching, switchTo: { p, a in switched.append("\(p.id):\(a.uuid)") }) { _ in }
}
/// The menu's shape in one string: B a profile's block, R a standby row, A Add an account…, - a separator.
func shape(_ items: [NSMenuItem]) -> String {
    items.map { $0.isSeparatorItem ? "-" : $0.view is QCMenuUsageBlock ? "B" : kitRow($0.view) != nil ? kitRow($0.view)!.row.isAdd ? "A" : "R" : "?" }.joined()
}
/// A standby row or Add an account…: both are the kit's row.
func kitRow(_ v: NSView?) -> MenuAccountRowView? { v as? MenuAccountRowView }
/// A standby row as the menu builds it, for an address.
func standbyView(_ address: String, enabled: Bool = true, pick: @escaping () -> Void = {}) -> MenuAccountRowView {
    MenuAccountRowView(row: QCStatusMenu.standbyRow(address: address, waiting: !enabled), columns: .bar, addressFont: MenuAccountRowView.quickAddressFont,
                       revealTrigger: .click, pick: pick)
}
let mainOne = QCStatusMenu.Info(profile: main, level: level(five: 13, week: 88), address: mainAddress, problem: nil, standby: [KnownAccount(uuid: "u9", email: zedAddress)])
let mainTwo = QCStatusMenu.Info(profile: main, level: level(five: 13, week: 88), address: mainAddress, problem: nil, standby: [KnownAccount(uuid: "u9", email: zedAddress), yan])
let workNone = QCStatusMenu.Info(profile: work2, level: nil, address: "ultra-2@example.com", problem: nil, standby: [])
let workOne = QCStatusMenu.Info(profile: work2, level: nil, address: "ultra-2@example.com", problem: nil, standby: [KnownAccount(uuid: "w1", email: "kim.studio@example.org")])
let oneProfile = standbyMenu([mainOne])
check("order: one profile with 1 standby: its block, then the standby row, and nothing else", shape(oneProfile) == "BR", shape(oneProfile))
let withRows = standbyMenu(infos)
check("order: a profile with no standby account has just its block", shape(withRows) == "BR-B", shape(withRows))
let twoProfiles = standbyMenu([mainTwo, workNone])
check("order: two profiles, 2 standby + none: the block and both rows, a line, the other block", shape(twoProfiles) == "BRR-B", shape(twoProfiles))
check("order: standby accounts are in the store's order (most recently seen first as given)",
      kitRow(twoProfiles[1].view)?.row.address == zedAddress && kitRow(twoProfiles[2].view)?.row.address == yan.email)
check("grouping: lines go between profiles only, never between a block and its rows or between rows",
      shape(standbyMenu([mainTwo, workOne])) == "BRR-BR" && shape(standbyMenu([workNone, mainOne, workNone])) == "B-BR-B")
check("grouping: the menu's own items have no Switch account item and no submenu",
      (withRows + twoProfiles + oneProfile).allSatisfy { $0.submenu == nil && $0.title != "Switch account" })
check("grouping: without a switch path there are no rows", shape(items) == "B-B" && items.allSatisfy { $0.submenu == nil })
check("grouping: a block still opens the quick chat on its profile, with the rows around it",
      (withRows[0].view as? QCMenuUsageBlock) != nil && withRows[0].representedObject as? String == "main" && (withRows[3].view as? QCMenuUsageBlock) != nil)
let groupBlock = withRows[0].view as! QCMenuUsageBlock, loneBlock = withRows[3].view as! QCMenuUsageBlock
check("grouping: a block with rows after it ends closer to them than one with none",
      groupBlock.frame.height == QCMenuUsageBlock.height(groupBlock.model, joined: true) && loneBlock.frame.height == QCMenuUsageBlock.height(loneBlock.model)
      && QCMenuUsageBlock.height(groupBlock.model, joined: true) < QCMenuUsageBlock.height(groupBlock.model))
check("live: a block follows the store while the menu is open (a provider) only when the menu is given a live source",
      (standbyMenu([mainOne], live: { _ in mainOne })[0].view as? QCMenuUsageBlock)?.provider != nil && (oneProfile[0].view as? QCMenuUsageBlock)?.provider == nil)
check("live: a standby row has nothing to follow: no provider, built once for the menu that opened",
      (oneProfile[1].view as? MenuAccountRowView) != nil && (standbyMenu([mainOne], live: { _ in mainOne })[1].view as? MenuAccountRowView)?.row.address == zedAddress)

// each row is a drawn view (cl_kit's MenuRows) that holds the whole address for drawing; its words, title and VoiceOver label hold it masked
let rows = twoProfiles.compactMap { kitRow($0.view) }
check("words: the row holds the standby account's whole address for drawing", rows.map(\.row.address) == [zedAddress, yan.email])
let zedItem = oneProfile[1], zedRow = oneProfile[1].view as! MenuAccountRowView
check("words: its title and VoiceOver label are the address masked and 'standby', never in full; 'Switch…' is VoiceOver's help",
      zedItem.title == zedMasked + " · standby" && zedRow.accessibilityLabel() == zedMasked + " · standby" && zedRow.accessibilityHelp() == "Switch…"
      && !zedItem.title.contains("zed") && !(zedRow.accessibilityLabel() ?? "").contains("zed"), "\(zedItem.title) / \(String(describing: zedRow.accessibilityLabel()))")
check("words: the row is a standby row as the kit says it (dimmed, a hollow lamp, ' · standby', 'Switch…', no usage, no note, not the account in use)",
      zedRow.row == QCStatusMenu.standbyRow(address: zedAddress, waiting: false) && zedRow.row.dimmed && zedRow.row.marker == .hollowLamp && zedRow.row.tag == " · standby"
      && zedRow.row.hint == "Switch…" && zedRow.row.note == nil && !zedRow.row.inUse && zedItem.state == .off)
check("words: the row is a menu item for VoiceOver, enabled; the item takes Return and type-ahead (a title, an action)",
      zedRow.accessibilityRole() == .menuItem && zedRow.isAccessibilityEnabled() && zedRow.isAccessibilityElement() && zedRow.revealTrigger == .click
      && zedItem.isEnabled && zedItem.action != nil && !zedItem.title.isEmpty)
check("words: a row shows no usage (no number, no bar) and the menu text names no standby address", !zedItem.title.contains("%") && !menuText.contains("zed"))

// widths and places: every block and row as wide as the widest, laid out as the block's account line is
let longAddress = "a-very-long-standby-account-address-for-a-wide-row@example.org"
let wide = standbyMenu([mainOne, .init(profile: work2, level: nil, address: "ultra-2@example.com", problem: nil, standby: [KnownAccount(uuid: "L", email: longAddress)])])
let wideViews = wide.compactMap { $0.view }
check("widths: every block and row is as wide as the widest", Set(wideViews.map(\.frame.width)).count == 1 && wideViews.count == 4, "\(wideViews.map(\.frame.width))")
check("widths: a long address widens nothing (the room is the stand-in's alone: a longer address is cut while it is revealed, never in a neighbour's place)",
      standbyView(longAddress).naturalWidth == standbyView(zedAddress).naturalWidth
      && wideViews[0].frame.width == max(standbyView(longAddress).naturalWidth, QCMenuUsageBlock.width(rich)),
      "\(wideViews.map(\.frame.width)) \(standbyView(longAddress).naturalWidth)")
check("widths: the rows are as wide as the blocks in a plain menu too", Set(twoProfiles.compactMap { $0.view?.frame.width }).count == 1)
check("widths: a short, a usual and a very long address are all given the same room (the stand-in's): the room says nothing of an address",
      standbyView(zedAddress).naturalWidth == standbyView("z@e.co").naturalWidth && standbyView(longAddress).naturalWidth == standbyView(zedAddress).naturalWidth
      && standbyView(zedAddress).room == standbyView("z@e.co").room)
let groupBlockOfTwo = twoProfiles[0].view as! QCMenuUsageBlock
check("places: the lamp column and the address's x are the block's account line's (27), the tag is 11 pt like the block's",
      MenuRowColumns.bar.markerX == QCMenuUsageBlock.padX && MenuRowColumns.bar.addressX == groupBlockOfTwo.addressRect.minX && MenuRowColumns.bar.addressX == 27
      && zedRow.columns == .bar && zedRow.addressX == groupBlockOfTwo.addressRect.minX
      && MenuAccountRowView.smallFont.pointSize == QCMenuUsageBlock.accountFont.pointSize && MenuAccountRowView.smallFont.pointSize == 11)
let blurPicture = AddressInk.blurred(AddressText.standIn, color: .labelColor, font: QCProfileMenuRow.addressFont)
check("places: the address is the block's 11.5 pt font (the row's height and width as before the kit's rows)",
      zedRow.addressFont === QCProfileMenuRow.addressFont && QCProfileMenuRow.addressFont.pointSize == 11.5)
check("places: the row is as tall as the whole blurred picture of the address, so the blur is not cut",
      blurPicture != nil && blurPicture!.size.height <= zedRow.lineH && zedRow.lineH >= MenuAccountRowView.highlightH
      && zedRow.frame.height == zedRow.lineH, "\(String(describing: blurPicture?.size)) in \(zedRow.lineH)")

// the row a menu holds is the same size and place as the kit's own row drawn alone (the look is the kit's: nothing moved)
do {
    let alone = standbyView(zedAddress)
    check("geometry: the menu's standby row is exactly the size of one alone (same height, width, lamp and address columns)",
          zedRow.frame.height == alone.frame.height && zedRow.frame.width >= alone.frame.width
          && zedRow.height == alone.height && zedRow.naturalWidth == alone.naturalWidth
          && zedRow.room == alone.room && zedRow.addressX == alone.addressX && zedRow.columns == alone.columns && zedRow.intrinsicContentSize == alone.intrinsicContentSize,
          "\(zedRow.frame) \(alone.frame)")
    check("geometry: the hit area of the address is the address's room on the row's first line, from the kit's own column",
          zedRow.addressRect == NSRect(x: alone.addressX, y: 0, width: alone.room, height: alone.lineH) && zedRow.autoresizingMask == [.width] && zedRow.isFlipped)
}

do {
    let row = zedRow
    row.frame = NSRect(x: 0, y: 0, width: max(row.frame.width, 340), height: row.lineH)
    check("light: at rest the row is not lit", !row.lit)
    row.standInMenuLit(true)
    check("light: lit by the menu (the pointer or the arrow keys), the row is lit", row.lit)
    row.standInMenuLit(nil)
    check("light: the light gone, it is not lit", !row.lit)
    func picture(lit: Bool, clicked: Bool = false) -> NSBitmapImageRep? {
        row.standInMenuLit(lit)
        AddressPrivacy.shared.endHover()                    // nothing left over from an earlier reveal
        if clicked { row.click(at: NSPoint(x: row.addressRect.midX, y: row.addressRect.midY)) }
        defer { row.standInMenuLit(nil); AddressPrivacy.shared.endHover() }
        guard let rep = row.bitmapImageRepForCachingDisplay(in: row.bounds) else { return nil }
        row.cacheDisplay(in: row.bounds, to: rep)
        return rep
    }
    // what is drawn where the address is: blurred at rest and when only lit (every neighbouring pixel pair close), sharp after a click (a hard step)
    func steepest(lit: Bool, clicked: Bool = false) -> (steep: Double, ink: Double) {
        guard let rep = picture(lit: lit, clicked: clicked) else { return (0, 0) }
        let scale = Double(rep.pixelsWide) / Double(row.bounds.width)
        let x0 = Int(Double(MenuRowColumns.bar.addressX) * scale) + 2
        let x1 = Int(Double(MenuRowColumns.bar.addressX + ceil((zedAddress as NSString).size(withAttributes: [.font: QCProfileMenuRow.addressFont]).width)) * scale) - 2
        // each pixel's grey as seen over a mid grey (what the menu's own background would be under it)
        func seen(_ x: Int, _ y: Int) -> (grey: Double, alpha: Double) {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return (0.5, 0) }
            let a = Double(c.alphaComponent), g = Double(c.redComponent + c.greenComponent + c.blueComponent) / 3
            return (g * a + 0.5 * (1 - a), a)
        }
        var steep = 0.0, ink = 0.0
        for y in 0..<rep.pixelsHigh { for x in x0..<x1 {
            let a = seen(x, y), b = seen(x + 1, y)
            steep = max(steep, abs(a.grey - b.grey))
            ink += a.alpha
        } }
        return (steep, ink)
    }
    let restLook = steepest(lit: false), litLook = steepest(lit: true), clickedLook = steepest(lit: true, clicked: true)
    check("blur: at rest the address region holds blurred ink only (no hard edge), and some ink", restLook.ink > 0 && restLook.steep < 0.2, "\(restLook)")
    check("blur: lit by the menu (the pointer or the arrow keys) the region is still blurred: a highlight reveals nothing",
          litLook.ink > 0 && litLook.steep < 0.2 && row.drawnAddress == AddressText.standIn, "rest \(restLook) lit \(litLook)")
    check("blur: after a click on the address the same region holds it sharp (a hard edge between the letters and the highlight)",
          clickedLook.steep > 2 * litLook.steep && clickedLook.steep > 0.3, "lit \(litLook) clicked \(clickedLook)")
    // "Switch…" shows at the right only while the row is lit: the pixels there differ from the highlight's own, and at rest there are none
    func marks(in rep: NSBitmapImageRep?, from x0: CGFloat, to x1: CGFloat) -> Int {
        guard let rep else { return -1 }
        let scale = Double(rep.pixelsWide) / Double(row.bounds.width)
        let xs = Int(Double(x0) * scale), xe = Int(Double(x1) * scale)
        let base = rep.colorAt(x: xs, y: rep.pixelsHigh / 2)
        var n = 0
        for y in 0..<rep.pixelsHigh { for x in xs..<xe where rep.colorAt(x: x, y: y) != base { n += 1 } }
        return n
    }
    let hintW = ceil(("Switch…" as NSString).size(withAttributes: [.font: MenuAccountRowView.smallFont]).width)
    let hintFrom = row.bounds.maxX - QCMenuUsageBlock.padX - hintW - 2, hintTo = row.bounds.maxX - QCMenuUsageBlock.padX + 2
    check("hint: 'Switch…' shows at the right while the row is lit, and not at rest",
          marks(in: picture(lit: true), from: hintFrom, to: hintTo) > 0 && marks(in: picture(lit: false), from: hintFrom, to: hintTo) == 0,
          "\(marks(in: picture(lit: true), from: hintFrom, to: hintTo)) / \(marks(in: picture(lit: false), from: hintFrom, to: hintTo))")
    check("hint: the words are Switch…", row.row.hint == "Switch…" && row.accessibilityHelp() == "Switch…")
    let lampTo = MenuRowColumns.bar.markerX + MenuAccountRowView.lampSize
    let lampRest = picture(lit: false)
    let lampScale = Double(lampRest?.pixelsWide ?? 0) / Double(row.bounds.width)
    check("lamp: a hollow lamp in the lamp column (ring pixels at its edge, none at its centre)",
          marks(in: lampRest, from: MenuRowColumns.bar.markerX, to: lampTo) > 0
          && lampRest?.colorAt(x: Int(Double(MenuRowColumns.bar.markerX + MenuAccountRowView.lampSize / 2) * lampScale), y: Int(Double(row.bounds.midY) * lampScale))?.alphaComponent == 0)

    // a click is a release on the row: one released outside it does nothing
    let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 80), styleMask: [.borderless], backing: .buffered, defer: true)   // never shown
    host.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 80))
    host.contentView?.addSubview(row)
    row.frame.origin = NSPoint(x: 20, y: 20)
    check("click: the row sits in a window of its own for the release checks", row.window === host)
    /// A release at a point of the row's own coordinates, as the window would report it.
    func release(atRow p: NSPoint) -> NSEvent? {
        NSEvent.mouseEvent(with: .leftMouseUp, location: row.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: host.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
    }
    switched = []
    if let out = release(atRow: NSPoint(x: row.bounds.maxX + 30, y: row.bounds.midY)), let above = release(atRow: NSPoint(x: 60, y: -6)) {
        row.mouseUp(with: out); row.mouseUp(with: above); spin(0.1)
        check("click: a release outside the row picks nothing", switched.isEmpty, "\(switched)")
    } else { check("click: mouse events for the release checks", false) }
    // anywhere on the row: on the lamp, the address, the tag, the empty middle, the hint's place
    for (name, x) in [("the lamp", 17.0), ("the tag", row.addressRect.maxX + 14), ("the empty middle", row.bounds.maxX - 90), ("the hint's place", row.bounds.maxX - 20), ("the left edge", 3.0)] {
        switched = []
        if let inside = release(atRow: NSPoint(x: x, y: row.bounds.midY)) {
            row.mouseUp(with: inside); spin(0.1)
            check("click: a release on \(name) picks the account, once, with its profile (after the menu closes)", switched == ["main:u9"] && !row.sharp, "\(switched) at \(x) in \(row.bounds)")
        } else { check("click: mouse event for \(name)", false) }
    }
    // the address: the pointer on it shows nothing; a click shows it and picks nothing; a second click picks
    AddressPrivacy.shared.apply(blur: true)
    AddressPrivacy.shared.endHover()
    let addressSpot = NSPoint(x: row.addressRect.midX, y: row.bounds.midY)
    row.standInMenuLit(true)                          // the menu lights the row the pointer is on
    row.hover(at: addressSpot)
    check("address: the pointer (and the light) on the blurred address show nothing, and the hand is over it",
          !row.sharp && row.drawnAddress == AddressText.standIn && row.handShown)
    switched = []
    if let on = release(atRow: addressSpot) {
        row.mouseUp(with: on); spin(0.1)
        check("address: a click on the blurred address shows it, picks nothing, and the hand goes",
              switched.isEmpty && row.sharp && row.drawnAddress == zedAddress && !row.handShown, "\(switched)")
        row.mouseUp(with: on); spin(0.1)
        check("address: a second click on the shown address is the row's click: it picks the account", switched == ["main:u9"], "\(switched)")
        switched = []
        row.hover(at: NSPoint(x: row.addressRect.midX + 2, y: row.bounds.midY))
        check("address: the pointer moving on the shown address keeps it", row.sharp)
        row.hover(at: NSPoint(x: 17, y: row.bounds.midY))
        check("address: the pointer leaving the address blurs it again", !row.sharp && row.drawnAddress == AddressText.standIn)
        row.mouseUp(with: on); row.hover(at: nil)
        check("address: the pointer leaving the row blurs it", !row.sharp)
        row.mouseUp(with: on); AddressPrivacy.shared.endHover()
        check("address: a cut-off pointer (a menu opening, the app losing focus) blurs it, and it stays blurred", !row.sharp)
        row.mouseUp(with: on); row.standInMenuLit(false)
        check("address: the menu lighting another row (arrowing away) leaves it blurred", !row.sharp && row.drawnAddress == AddressText.standIn)
        row.standInMenuLit(true)
        spin(0.05); switched = []
        check("address: …and lit again it is still blurred (the light's end is the reveal's)", !row.sharp && row.drawnAddress == AddressText.standIn)
        row.mouseUp(with: on)              // (it is blurred: this click shows it)
        spin(0.1)
        check("address: …a click shows it once more, and picks nothing", switched.isEmpty && row.sharp, "\(switched)")
    } else { check("address: mouse event for the address", false) }
    row.removeFromSuperview()
    check("address: the menu closing (the row leaving its window) blurs it and the hand goes", !row.sharp && !row.handShown)
    row.standInMenuLit(nil)
}
switched = []
if let t = zedItem.target, let a = zedItem.action { _ = t.perform(a, with: zedItem) }
check("click: the item's own action (Return) goes to the switch path with that profile and account", switched == ["main:u9"], "\(switched)")
switched = []
_ = zedRow.accessibilityPerformPress(); spin(0.1)
check("click: VoiceOver's press does the same", switched == ["main:u9"] && !zedRow.sharp, "\(switched)")
switched = []
(twoProfiles[2].view as? MenuAccountRowView)?.press(); spin(0.1)
check("click: the second row picks its own account", switched == ["main:u8"], "\(switched)")

// while a sign-in for a profile is waited for, its rows are dimmed further and inert; another profile's are not
do {
    let waitingMenu = standbyMenu([mainOne, workOne], switching: { $0.id == "main" })
    let waitMain = waitingMenu[1], waitWork = waitingMenu[4]
    let wRow = waitMain.view as! MenuAccountRowView, oRow = waitWork.view as! MenuAccountRowView
    check("waiting: the waiting profile's rows are off (the item too) and the other profile's are on", !waitMain.isEnabled && !wRow.row.enabled && waitWork.isEnabled && oRow.row.enabled)
    wRow.standInMenuLit(true); oRow.standInMenuLit(true)
    switched = []
    wRow.press(); _ = wRow.accessibilityPerformPress()
    // a click on a waiting row's address reveals nothing and does nothing either
    wRow.click(at: NSPoint(x: wRow.addressRect.midX, y: wRow.addressRect.midY)); spin(0.1)
    check("waiting: a click on a dimmed row's address shows nothing", !wRow.sharp && wRow.drawnAddress == AddressText.standIn)
    check("waiting: a dimmed row is never lit, does nothing on a click or a VoiceOver press, and is disabled for VoiceOver",
          !wRow.lit && oRow.lit && switched.isEmpty && !wRow.isAccessibilityEnabled() && oRow.isAccessibilityEnabled(), "\(switched)")
    wRow.standInMenuLit(nil); oRow.standInMenuLit(nil)
    wRow.frame.size.width = 340
    func ink(_ v: NSView) -> Double {
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return 0 }
        v.cacheDisplay(in: v.bounds, to: rep)
        var total = 0.0
        for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide { total += Double(rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) } }
        return total
    }
    oRow.frame.size.width = 340
    check("waiting: a dimmed row is drawn fainter than a standby row at rest (MenuRows' waiting look), and has ink", ink(wRow) < ink(oRow) && ink(wRow) > 0, "\(ink(wRow)) vs \(ink(oRow))")
    check("waiting: VoiceOver says the waiting row is waiting, and the other not", wRow.row.waiting && !oRow.row.waiting
          && (wRow.accessibilityValue() as? String) == MenuAccountRowView.waitingWord && oRow.accessibilityValue() == nil)
    check("waiting: the block of the waiting profile still opens the chat", (waitingMenu[0].view as? QCMenuUsageBlock) != nil && waitingMenu[0].isEnabled)
}
// a waiting item stays off on its own, not only because the menu doesn't validate its items: with autoenablesItems on
// (the default of a menu) it is still off, and its action does nothing
do {
    let m = NSMenu()
    m.autoenablesItems = true
    standbyMenu([mainOne, workOne], switching: { $0.id == "main" }).forEach(m.addItem)
    m.update()
    let off = m.items[1], on = m.items[4]
    switched = []
    if let t = off.target, let a = off.action { _ = t.perform(a, with: off) }
    spin(0.1)
    check("waiting: with autoenablesItems on, the waiting item is still off and its action does nothing",
          !off.isEnabled && on.isEnabled && switched.isEmpty, "\(off.isEnabled) \(on.isEnabled) \(switched)")
    if let t = on.target, let a = on.action { _ = t.perform(a, with: on) }
    check("waiting: with autoenablesItems on, another profile's item still works", switched == ["work:w1"], "\(switched)")
}

// ── Add an account…: the last row of each profile's group, after its standby rows ──────────────────────
do {
    var added: [String] = []
    let realAdd = QCStatusMenu.allowAddAccount
    QCStatusMenu.allowAddAccount = { _ in true }
    func addMenu(_ infos: [QCStatusMenu.Info], switching: @escaping (Profile) -> Bool = { _ in false }) -> [NSMenuItem] {
        QCStatusMenu.items(infos, now: now, switching: switching, switchTo: { p, a in switched.append("\(p.id):\(a.uuid)") },
                           addAccount: { added.append($0.id) }) { _ in }
    }
    let two = addMenu([mainTwo, workNone]), oneP = addMenu([mainOne]), noStandby = addMenu([workNone])
    check("add: after the standby rows of each profile: its block, its rows, Add an account…, a line, the next profile's", shape(two) == "BRRA-BA", shape(two))
    check("add: a profile with no standby account has its block and Add an account… only (no standby rows)", shape(noStandby) == "BA" && shape(oneP) == "BRA", "\(shape(noStandby)) \(shape(oneP))")
    check("add: no addAccount path, no row (the menu is as before)", shape(standbyMenu([mainTwo, workNone])) == "BRR-B" && shape(items) == "B-B")
    check("add: the block ends close to the rows after it even with no standby account",
          (noStandby[0].view as? QCMenuUsageBlock)?.frame.height == QCMenuUsageBlock.height((noStandby[0].view as! QCMenuUsageBlock).model, joined: true))
    let addItem = two[3], addRow = two[3].view as! MenuAccountRowView
    check("add: the item and the row say Add an account… (title, VoiceOver label), a menu item, no address in it and none drawn (MenuAccountRow.add)",
          addItem.title == "Add an account…" && addRow.accessibilityLabel() == "Add an account…" && addRow.accessibilityRole() == .menuItem
          && addRow.isAccessibilityEnabled() && addItem.isEnabled && addItem.action != nil && !addItem.title.contains("@")
          && addRow.row.isAdd && addRow.row.marker == .plus && addRow.row.dimmed && addRow.drawnAddress == "" && addRow.room == 0)
    check("add: every block and row of the menu is as wide as the widest", Set(two.compactMap { $0.view?.frame.width }).count == 1, "\(two.compactMap { $0.view?.frame.width })")
    check("add: the columns are the standby row's (lamp and words where its lamp and address are), and its height and font are the standby row's too",
          addRow.columns == .bar && addRow.columns == (two[1].view as! MenuAccountRowView).columns && addRow.frame.height == (two[1].view as! MenuAccountRowView).frame.height
          && addRow.addressFont === (two[1].view as! MenuAccountRowView).addressFont)
    // a click, Return and VoiceOver's press open it on that profile (once each, after the menu closes)
    added = []; addRow.press(); spin(0.1)
    check("add: a click opens Add an account… for its own profile (the one its group is of)", added == ["main"], "\(added)")
    added = []
    if let t = addItem.target, let a = addItem.action { _ = t.perform(a, with: addItem) }
    check("add: the item's own action (Return) does the same", added == ["main"], "\(added)")
    added = []
    _ = addRow.accessibilityPerformPress(); spin(0.1)
    check("add: VoiceOver's press does the same", added == ["main"], "\(added)")
    added = []; (two[6].view as? MenuAccountRowView)?.press(); spin(0.1)
    check("add: the second profile's own row opens it for that profile", added == ["work"], "\(added)")
    // the click's own rule: nothing while a switch is waited for on the profile (a menu built a while ago)
    check("add: the rule is no switch waited for on the profile",
          QCStatusMenu.mayAddAccount(main, exists: { _ in true }, waiting: { _ in false }) && !QCStatusMenu.mayAddAccount(main, exists: { _ in true }, waiting: { $0.id == "main" })
          && QCStatusMenu.mayAddAccount(main, exists: { _ in true }, waiting: { $0.id == "work" }))
    check("add: …and the profile is still there (one removed since the menu was built opens nothing)",
          !QCStatusMenu.mayAddAccount(main, exists: { _ in false }, waiting: { _ in false }))
    QCStatusMenu.allowAddAccount = { _ in false }
    added = []; addRow.press(); spin(0.1)
    check("add: a click the rule refuses opens nothing", added.isEmpty, "\(added)")
    QCStatusMenu.allowAddAccount = realAdd
    let nobody = Profile(id: "no-such-profile-in-the-store", name: "Nobody", folder: "~/.claude-sample-nobody")
    check("add: the real rule is the one rows are built with (a profile that isn't in the store has no sign-in to start)", !QCStatusMenu.mayAddAccount(nobody) && !realAdd(nobody))
    QCStatusMenu.allowAddAccount = { _ in true }
    // waiting for a sign-in on the profile: its row is off (the item too), the other profile's is on
    let waitingAdd = addMenu([mainOne, workOne], switching: { $0.id == "main" })
    let offItem = waitingAdd[2], onItem = waitingAdd[6]       // BRA-BRA
    check("add waiting: the waiting profile's row is off, like its standby rows, the other's on",
          shape(waitingAdd) == "BRA-BRA" && !offItem.isEnabled && !(offItem.view as! MenuAccountRowView).row.enabled && onItem.isEnabled && (onItem.view as! MenuAccountRowView).row.enabled
          && (offItem.view as! MenuAccountRowView).row.waiting && !(onItem.view as! MenuAccountRowView).row.waiting)
    let offRow = offItem.view as! MenuAccountRowView
    offRow.highlighted = true
    added = []; offRow.press(); _ = offRow.accessibilityPerformPress()
    if let t = offItem.target, let a = offItem.action { _ = t.perform(a, with: offItem) }
    spin(0.1)
    check("add waiting: a dimmed row is never lit, does nothing on a click, a VoiceOver press or Return, and is off for VoiceOver",
          !offRow.lit && added.isEmpty && !offRow.isAccessibilityEnabled(), "\(added)")
    // the look: lit is not the look at rest, dimmed is fainter than at rest
    func picture(_ v: NSView) -> Data? {
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }
        v.cacheDisplay(in: v.bounds, to: rep)
        return rep.tiffRepresentation
    }
    func ink(_ v: NSView) -> Double {
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return 0 }
        v.cacheDisplay(in: v.bounds, to: rep)
        var total = 0.0
        for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide { total += Double(rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) } }
        return total
    }
    let onRow = onItem.view as! MenuAccountRowView
    onRow.frame.size.width = 340; offRow.frame.size.width = 340
    offRow.highlighted = false
    let restPicture = picture(onRow)
    onRow.highlighted = true
    check("add look: lit by the menu it is drawn differently, and is lit", onRow.lit && picture(onRow) != restPicture)
    onRow.highlighted = false
    check("add look: dimmed while a sign-in is waited for it is fainter than at rest, and has ink", ink(offRow) < ink(onRow) && ink(offRow) > 0, "\(ink(offRow)) \(ink(onRow))")
    // the chat's columns: the words start where the in-use row's name does
    func addView(_ columns: MenuRowColumns) -> MenuAccountRowView {
        MenuAccountRowView(row: QCStatusMenu.addAccountRow(waiting: false), columns: columns, addressFont: MenuAccountRowView.quickAddressFont) {}
    }
    let chatRow = addView(.chat)
    check("add: in the chat's menu its words start at the in-use row's text, and its lamp at the dot's",
          MenuRowColumns.chat.addressX == QCProfileMenuRow.textX && MenuRowColumns.chat.markerX == QCProfileMenuRow.dotX
          && chatRow.frame.width == chatRow.naturalWidth && chatRow.naturalWidth > addView(.bar).naturalWidth)
    check("columns: the menu bar's are MenuRowColumns(addressX: 27), the lamp 13 pt before it at the block's lamp column",
          MenuRowColumns.bar == MenuRowColumns(addressX: 27) && MenuRowColumns.bar.markerX == QCMenuUsageBlock.padX)
    QCStatusMenu.allowAddAccount = realAdd
}

// a click on the block is a release on it: one released outside it does nothing
do {
    var opened = 0
    let b = QCMenuUsageBlock(rich) { opened += 1 }
    let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.borderless], backing: .buffered, defer: true)   // never shown
    host.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
    host.contentView?.addSubview(b)
    b.frame.origin = NSPoint(x: 20, y: 20)
    func release(_ p: NSPoint) -> NSEvent? {
        NSEvent.mouseEvent(with: .leftMouseUp, location: b.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: host.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
    }
    if let out = release(NSPoint(x: b.bounds.maxX + 40, y: b.bounds.midY)), let above = release(NSPoint(x: 50, y: -8)), let inside = release(NSPoint(x: 50, y: b.bounds.midY)) {
        b.mouseUp(with: out); b.mouseUp(with: above); spin(0.1)
        check("block: a release outside the block opens nothing", opened == 0, "\(opened)")
        b.mouseUp(with: inside); spin(0.1)
        check("block: a release on the block opens the chat on its profile (after the menu closes)", opened == 1, "\(opened)")
    } else { check("block: mouse events for the release checks", false) }
}

// the account in use changes while the menu is open: the block's old address picture is dropped
do {
    let first = make(level(five: 13, week: 88), address: "aaa-one@example.com")
    let second = make(level(five: 13, week: 88), address: "bbb-two@example.com")
    let open = QCMenuUsageBlock(first) {}, fresh = QCMenuUsageBlock(second) {}
    for v in [open, fresh] { v.setFrameSize(NSSize(width: 420, height: v.frame.height)) }
    func picture(_ v: NSView) -> Data? {
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }
        v.cacheDisplay(in: v.bounds, to: rep)
        return rep.tiffRepresentation
    }
    let before = picture(open)          // draws the first address blurred
    open.reload(second)
    check("live: another account in use is taken in place", open.model.account == second.account)
    // what is blurred is the stand-in, the same for every address: the two accounts look alike at rest, and the block
    // draws the stand-in for both
    check("live: at rest the new account is drawn as the stand-in, exactly as the old one was (nothing of either address in the picture)",
          before != nil && picture(open) == before && picture(open) == picture(fresh)
          && open.drawnAddress == AddressText.standIn && fresh.drawnAddress == AddressText.standIn)
}

// ── a blurred address is a stand-in: nothing of the real one is drawn at rest ─────────────────────────────
do {
    func parts(of a: String) -> [String] {
        // the pieces a candidate could be matched on: the local part, the domain, its words and any 3 letters of it
        let at = a.firstIndex(of: "@")!
        var out = [String(a[..<at]), String(a[a.index(after: at)...])]
        out += a.split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count >= 3 && $0 != "com" }
        return out
    }
    func leaks(_ drawn: String, _ a: String) -> Bool { parts(of: a).contains { drawn.contains($0) } }
    AddressPrivacy.shared.apply(blur: true)
    let one = "zed.sample@example.com", two = "q@e.co"
    // the usage block's account line
    let b1 = QCMenuUsageBlock(make(level(five: 13, week: 88), address: one)) {}, b2 = QCMenuUsageBlock(make(level(five: 13, week: 88), address: two)) {}
    check("stand-in: the block draws the stand-in at rest, nothing of the address", b1.drawnAddress == AddressText.standIn && !leaks(b1.drawnAddress ?? "", one))
    check("stand-in: the same for a different (and a much shorter) address", b1.drawnAddress == b2.drawnAddress)
    b1.hover(at: NSPoint(x: b1.addressRect.midX, y: b1.addressRect.midY))
    check("stand-in: with the pointer on the address the block still draws the stand-in", b1.drawnAddress == AddressText.standIn)
    b1.click(at: NSPoint(x: b1.addressRect.midX, y: b1.addressRect.midY))
    check("stand-in: after a click on the address the block draws the address itself", b1.drawnAddress == one)
    b1.hover(at: nil)
    check("stand-in: and the stand-in again when it leaves", b1.drawnAddress == AddressText.standIn)
    check("stand-in: the block is as wide for either address (a usual address moves nothing, and says nothing)",
          QCMenuUsageBlock.width(make(level(five: 13, week: 88), address: one)) == QCMenuUsageBlock.width(make(level(five: 13, week: 88), address: two))
          && b1.addressRect.width == b2.addressRect.width)
    // a very long address in the same containers: what follows the address ("· in use", "· standby") stays where it is
    let bLong = QCMenuUsageBlock(make(level(five: 13, week: 88), address: longAddress)) {}
    check("stand-in: a very long address leaves its neighbours where a short one does (the block, the address's room, what follows it)",
          bLong.frame.width == b1.frame.width && bLong.addressRect == b1.addressRect && standbyView(longAddress).room == standbyView(one).room
          && standbyView(longAddress).frame.width == standbyView(one).frame.width)
    bLong.click(at: NSPoint(x: bLong.addressRect.midX, y: bLong.addressRect.midY))
    check("stand-in: …revealed, its frame and room are the same (it is cut to the room, never wider)", bLong.drawnAddress == longAddress && bLong.addressRect == b1.addressRect && bLong.frame.width == b1.frame.width)
    // the standby row
    let r1 = standbyView(one), r2 = standbyView(two)
    check("stand-in: the standby row draws the stand-in at rest, nothing of the address, the same for another address",
          r1.drawnAddress == AddressText.standIn && r2.drawnAddress == AddressText.standIn && !leaks(r1.drawnAddress, one))
    r1.standInMenuLit(true)
    check("stand-in: lit by the menu, the standby row still draws the stand-in", r1.lit && r1.drawnAddress == AddressText.standIn && !leaks(r1.drawnAddress, one))
    r1.click(at: NSPoint(x: r1.addressRect.midX, y: r1.addressRect.midY))
    check("stand-in: a click on its address draws the address", r1.drawnAddress == one)
    r1.standInMenuLit(nil)
    AddressPrivacy.shared.endHover()
    check("stand-in: the standby row is as wide for both addresses, so a reveal moves nothing", r1.frame.width == r2.frame.width)
    // the click-only reveal, with the row's own stand-in for the menu's light (`standInMenuLit`); the real mouse and menu are the hub's try
    let pointerMenu = NSMenu()
    let (pointerItem, pointerRow) = QCStatusMenu.standbyItem(main, KnownAccount(uuid: "p1", email: one), waiting: false) { _, _ in }
    pointerMenu.addItem(pointerItem)
    let onIt = NSPoint(x: pointerRow.addressRect.midX, y: pointerRow.addressRect.midY)
    pointerRow.hover(at: onIt)
    check("pointer: the pointer on a row the menu does not light reveals nothing (the stand-in, never the address)",
          !pointerRow.lit && !pointerRow.sharp && pointerRow.drawnAddress == AddressText.standIn)
    pointerRow.standInMenuLit(true)
    pointerRow.hover(at: onIt)
    check("pointer: the pointer on the lit row's address reveals nothing either (only a click does)", pointerRow.lit && !pointerRow.sharp && pointerRow.drawnAddress == AddressText.standIn)
    // the keyboard: the menu lights the row (the arrow keys), the pointer is elsewhere
    pointerRow.hover(at: nil)
    check("keyboard: lit by the arrow keys alone the row is lit but the address stays the stand-in", pointerRow.lit && !pointerRow.sharp && pointerRow.drawnAddress == AddressText.standIn)
    pointerRow.standInMenuLit(false)
    check("keyboard: arrowing away unlights it", !pointerRow.lit && !pointerRow.sharp)
    pointerRow.standInMenuLit(true)
    check("keyboard: arrowing back lights it again and still reveals nothing", pointerRow.lit && !pointerRow.sharp && pointerRow.drawnAddress == AddressText.standIn)
    pointerRow.click(at: onIt)
    check("keyboard: a click on the lit row's address shows it", pointerRow.sharp && pointerRow.drawnAddress == one)
    pointerRow.standInMenuLit(false)
    check("keyboard: the light gone, it hides at once (worked out at draw time)", !pointerRow.sharp && pointerRow.drawnAddress == AddressText.standIn)
    pointerRow.standInMenuLit(true)
    check("keyboard: …and the click's reveal went with the light: lit again, it is blurred", !pointerRow.sharp && pointerRow.drawnAddress == AddressText.standIn)
    pointerRow.click(at: onIt)
    NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: NSMenu()); spin(0.05)
    check("pointer: another menu closing changes nothing", pointerRow.sharp)
    NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: pointerMenu); spin(0.05)
    pointerRow.standInMenuLit(true)
    check("pointer: its own menu closing leaves nothing behind (the click's reveal is dropped)", !pointerRow.sharp)
    pointerRow.standInMenuLit(nil)
    let reopened = standbyMenu([mainOne]).compactMap { $0.view as? MenuAccountRowView }
    check("pointer: a menu opened again has its rows at rest (a new row, the stand-in, not lit, nothing shown)",
          reopened.count == 1 && reopened[0] !== pointerRow && !reopened[0].lit && !reopened[0].sharp
          && reopened[0].drawnAddress == AddressText.standIn)
    // blur off: the address
    var offS = QuickChatSettings(); offS.blurAddresses = false
    AddressPrivacy.shared.apply(offS)
    check("stand-in: with Blur addresses off everything draws the address", b1.drawnAddress == one && r1.drawnAddress == one && r2.drawnAddress == two)
    AddressPrivacy.shared.apply(QuickChatSettings())
}

// ── Settings ▸ Blur addresses: on (the default) blurs at rest; off draws every address in full and sharp, and the words hold
// it in full too; it applies to what is built or drawn next ──────────────────────────────────────────────
do {
    func picture(_ v: NSView) -> Data? {
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }
        v.cacheDisplay(in: v.bounds, to: rep)
        return rep.tiffRepresentation
    }
    func build() -> (block: QCMenuUsageBlock, row: MenuAccountRowView?, item: NSMenuItem?) {
        let its = QCStatusMenu.items(infos, now: now, switchTo: { _, _ in }) { _ in }
        let b = its.compactMap { $0.view as? QCMenuUsageBlock }.first!
        let line = its.first { $0.view is MenuAccountRowView }
        return (b, line?.view as? MenuAccountRowView, line)
    }
    check("blur setting: on by default (the shared state and a settings file with no such key)",
          AddressPrivacy.shared.blur && QuickChatSettings().blurAddresses)
    let on = build()
    let onBlock = picture(on.block), onRow = on.row.flatMap(picture)
    check("blur setting: on, the usage block's address is blurred at rest and masked as words, the standby row too",
          !on.block.sharp && on.block.model.lines[1] == AddressText.mask(mainAddress) + " · in use" && on.row?.sharp == false
          && on.item?.title == zedMasked + " · standby" && on.row?.accessibilityLabel() == zedMasked + " · standby")

    var offSettings = QuickChatSettings(); offSettings.blurAddresses = false
    AddressPrivacy.shared.apply(offSettings)
    let off = build()
    check("blur setting: off, the usage block draws the full address sharp at rest", off.block.sharp && !off.block.revealed)
    check("blur setting: off, the block's words and VoiceOver label hold the full address, no mask",
          off.block.model.lines[1] == mainAddress + " · in use" && off.block.model.spoken.contains(mainAddress) && !off.block.model.spoken.contains("•")
          && (off.block.accessibilityLabel() ?? "").contains(mainAddress), "\(off.block.model.lines)")
    check("blur setting: off, the standby row draws the full address sharp at rest, unlit, and its title and label hold it in full",
          off.row?.sharp == true && off.row?.lit == false && off.row?.row.address == "zed@example.com"
          && off.item?.title == "zed@example.com · standby" && off.row?.accessibilityLabel() == "zed@example.com · standby")
    check("blur setting: off, what is drawn differs from the blurred look", picture(off.block) != onBlock && off.row.flatMap(picture) != onRow)
    // a dimmed row shows the address in full too
    var dimmedFired = 0
    let dimmedRow = standbyView("zed@example.com", enabled: false) { dimmedFired += 1 }
    dimmedRow.press(); _ = dimmedRow.accessibilityPerformPress(); spin(0.1)
    check("blur setting: off, a dimmed row is sharp as well (and still does nothing)", dimmedRow.sharp && dimmedFired == 0)

    AddressPrivacy.shared.apply(QuickChatSettings())
    let back = build()
    check("blur setting: on again, the next menu blurs and masks as before", !back.block.sharp && back.block.model.lines[1] == AddressText.mask(mainAddress) + " · in use"
          && back.row?.sharp == false && back.item?.title == zedMasked + " · standby" && picture(back.block) == onBlock)
}

// ── from the store: a standby account's week never shows, the account in use's does ────────────────
let home = work + "/../menu-home"
func folder(_ name: String, email: String, uuid: String) -> String {
    let dir = home + "/.claude-" + name
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let json = #"{"oauthAccount":{"emailAddress":"\#(email)","accountUuid":"\#(uuid)"}}"#
    try? json.write(toFile: dir + "/.claude.json", atomically: true, encoding: .utf8)
    return dir
}
let pa = Profile(id: "alpha", name: "Alpha", folder: folder("alpha", email: "alpha-1@example.com", uuid: "ua1"),
                 accounts: [KnownAccount(uuid: "ua1", email: "alpha-1@example.com"), KnownAccount(uuid: "ua2", email: "alpha-2@example.com", lastSeen: now.addingTimeInterval(-3600))])
let pb = Profile(id: "beta", name: "Beta", folder: folder("beta", email: "beta-1@example.com", uuid: "ub1"), accounts: [KnownAccount(uuid: "ub1", email: "beta-1@example.com")])
let store = ProfileStore.shared
/// A level key by account id, the seat not known (the sample records name no organisation).
func lk(_ profile: String, _ id: String, org: String? = nil) -> String { ProfileStore.levelKey(profile, AccountKey(account: id, organization: org)) }
/// An account the numbers belong to, as the kit's numbersBelongTo names it (ids from the record).
func owner(_ id: String, _ email: String? = nil, org: String? = nil) -> SignedInAccount {
    SignedInAccount(accountID: id, email: email, organizationID: org, origin: .record)
}
store.save([pa, pb])
store.noteAccounts()
// the standby account's numbers (the kit's rule: numbers are the account's they came from): kept for it, never shown on
// the account in use
store.record("alpha", account: owner("ua2", "alpha-2@example.com"), level(five: 97, week: 97, ago: 30))
check("the store: numbers for an account the folder isn't on are that account's, under its own key",
      store.levels[lk("alpha", "ua2")]?.week == 97 && store.levels[lk("alpha", "ua1")] == nil)
let fromStore = QCStatusMenu.infos(store)
let alpha = fromStore.first { $0.profile.id == "alpha" }!
check("the store: the account in use's address; the standby account is listed apart, with its own week left out", alpha.address == "alpha-1@example.com" && alpha.standby.map(\.uuid) == ["ua2"] && alpha.level == nil)
let alphaBlock = QCMenuProfile.make(profile: alpha.profile, level: alpha.level, address: alpha.address, problem: alpha.problem)
check("a standby account's 97% is not on the in-use account's block", alphaBlock.noUsage && !alphaBlock.lines.joined().contains("97"), "\(alphaBlock.lines)")

// ── the background refresh ─────────────────────────────────────────────────────────────────────────
let conf = work + "/stub.conf", argsFile = work + "/args.txt"
try? FileManager.default.createDirectory(atPath: work, withIntermediateDirectories: true)
try? FileManager.default.removeItem(atPath: argsFile + ".ctl")
try? "mode=ok\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
let refresher = QCMenuUsageRefresher()
var started: [String] = [], ended: [String] = [], running = 0, mostAtOnce = 0, lookedFor = 0
refresher.findClaude = { done in lookedFor += 1; done(stub) }
refresher.workFolder = { p in work + "/" + p.id }
refresher.onStart = { started.append($0); running += 1; mostAtOnce = max(mostAtOnce, running) }
refresher.onEnd = { ended.append($0); running -= 1 }

check("refresh: a profile with no numbers needs them", refresher.needs(pa, store: store) && refresher.needs(pb, store: store))
check("refresh: a profile with no account signed in is left alone", !refresher.needs(Profile(id: "gone", name: "Gone", folder: home + "/.claude-nowhere"), store: store))
var readChanges = 0
let readWatch = refresher.changed.sink { readChanges += 1 }
refresher.refresh(store: store)
check("refresh: both profiles are being read as the menu opens (the blocks, built after, say 'Reading now…')",
      refresher.reading("alpha") && refresher.reading("beta") && readChanges == 0, "\(readChanges)")
refresher.refresh(store: store)         // the menu opened again at once: nothing more is started
spin(until: { ended.count >= 2 })
check("refresh: each profile asked once, one at a time", started == ["alpha", "beta"] && ended == ["alpha", "beta"] && mostAtOnce == 1, "\(started) \(ended) \(mostAtOnce)")
check("refresh: once both are read, neither is 'Reading now…', and the menu was told as each ended",
      !refresher.reading("alpha") && !refresher.reading("beta") && readChanges == 2, "\(readChanges)")
readWatch.cancel()
check("refresh: claude was looked for once", lookedFor == 1, "\(lookedFor)")
let got = store.level(of: pa)
check("refresh: the account in use's numbers are kept (5-hour 44%, week 12%)", got?.fiveHour == 44 && got?.week == 12 && got?.at != nil, "\(String(describing: got))")
check("refresh: the standby account's numbers are left as they were", store.levels[lk("alpha", "ua2")]?.week == 97)
check("refresh: tries that ended with an answer leave no failure on record; a refresher that has not tried knows none (after a restart)",
      refresher.lastFailure("alpha") == nil && refresher.lastFailure("beta") == nil && QCMenuUsageRefresher().lastFailure("alpha") == nil)
let ctl = (try? String(contentsOfFile: argsFile + ".ctl", encoding: .utf8)) ?? ""
check("refresh: Claude Code was asked for the usage, and no message went to a model", ctl.contains("CTRL get_usage") && !ctl.contains("USER "), ctl)
check("refresh: the numbers are fresh, so the profile needs nothing more", !refresher.needs(pa, store: store))
check("refresh: and it's tried at most every few minutes", !refresher.needs(pa, store: store, now: Date().addingTimeInterval(2 * 60)))
// Use a week reset… was clicked: the next open reads that profile again, though its numbers are fresh and it was just tried
do {
    let again = QCMenuUsageRefresher()
    var readStarted: [String] = [], readEnded: [String] = []
    again.findClaude = refresher.findClaude; again.workFolder = refresher.workFolder
    again.onStart = { readStarted.append($0) }; again.onEnd = { readEnded.append($0) }
    check("again: the numbers are fresh (read above), so nothing needs reading and an open of the menu reads nothing",
          store.level(of: pa)?.age(Date()) == .fresh && !again.needs(pa, store: store) && !again.readsAgain("alpha"))
    again.refresh(store: store); spin(0.2)
    check("again: …indeed nothing was started", readStarted.isEmpty, "\(readStarted)")
    again.readAgain("alpha")
    check("again: marked, the profile is read at the next open whatever the age of its numbers", again.readsAgain("alpha") && again.needs(pa, store: store))
    check("again: and only that profile", !again.readsAgain("beta") && !again.needs(pb, store: store))
    check("again: nothing is read at the click itself (nothing on a timer)", readStarted.isEmpty && !again.reading("alpha"))
    again.refresh(store: store)
    check("again: the next open asks for it", again.reading("alpha"))
    again.refresh(store: store)         // opened again while it is read: once per open, nothing more is started
    spin(until: { !again.reading("alpha") })
    check("again: it was read, once, and the other profile not at all", readStarted == ["alpha"] && readEnded == ["alpha"], "\(readStarted) \(readEnded)")
    // the Yes / No in Claude Code may stay open for minutes: the mark stays for 10 minutes, bypassing freshness and the throttle
    check("again: the mark stays after the read (the reset may be used later), and the numbers just read are fresh and just tried",
          again.readsAgain("alpha") && store.level(of: pa)?.age(Date()) == .fresh && again.needs(pa, store: store))
    again.refresh(store: store)
    spin(until: { !again.reading("alpha") })
    check("again: so the next open reads it once more, once", readStarted == ["alpha", "alpha"] && readEnded == ["alpha", "alpha"], "\(readStarted)")
    check("again: …and the one after", again.needs(pa, store: store))
    let t0 = Date()
    again.readAgain("alpha", now: t0)
    check("again: within the 10 minutes it holds, after them it doesn't",
          again.readsAgain("alpha", now: t0.addingTimeInterval(QCMenuUsageRefresher.againFor - 1)) && !again.readsAgain("alpha", now: t0.addingTimeInterval(QCMenuUsageRefresher.againFor + 1))
          && QCMenuUsageRefresher.againFor == 10 * 60)
    // marks of profiles no longer in the store are dropped at the next open
    again.readAgain("removed")
    check("again: a mark for a profile (not in the store) holds until the next open …", again.readsAgain("removed"))
    again.refresh(store: store); spin(until: { !again.reading("alpha") })
    check("again: … which drops it", !again.readsAgain("removed"))
    again.readAgain("gone")
    check("again: a profile with no account signed in stays left alone even when marked",
          !again.needs(Profile(id: "gone", name: "Gone", folder: home + "/.claude-nowhere"), store: store))
    // a mark past its 10 minutes is dropped by the open too
    let expired = QCMenuUsageRefresher()
    expired.findClaude = refresher.findClaude; expired.workFolder = refresher.workFolder
    expired.readAgain("beta", now: Date().addingTimeInterval(-11 * 60))
    check("again: a mark of 11 minutes ago no longer holds, and its profile with fresh numbers needs nothing", !expired.readsAgain("beta") && !expired.needs(pb, store: store))
    expired.refresh(store: store)
    check("again: (its open starts no read)", !expired.reading("beta"))
}
// old numbers are asked for again, once the retry time has passed
var old = got!; old.at = Date().addingTimeInterval(-10 * 60)
store.record("alpha", account: owner("ua1", "alpha-1@example.com"), old)
check("refresh: numbers 10 minutes old need asking again, after the retry time", refresher.needs(pa, store: store, now: Date().addingTimeInterval(QCMenuUsageRefresher.retryAfter + 1)))
check("refresh: but not before it", !refresher.needs(pa, store: store, now: Date().addingTimeInterval(60)))
// a `claude` that can't be found starts nothing and leaves nothing waiting
let lost = QCMenuUsageRefresher()
lost.findClaude = { $0(nil) }
var lostStarted = 0
lost.onStart = { _ in lostStarted += 1 }
lost.refresh(store: store)
spin(0.3)
check("refresh: no claude found, nothing started", lostStarted == 0)
check("refresh: …and that try ended with no answer: on record as a failure, with the time", lost.lastFailure("alpha").map { abs($0.timeIntervalSinceNow) < 30 } == true, "\(String(describing: lost.lastFailure("alpha")))")
check("refresh: …for the general reason (Claude Code couldn't be run), and a profile with no failure has none", lost.lastFailureWhy("alpha") == .other && QCMenuUsageRefresher().lastFailureWhy("alpha") == nil)
check("refresh: the wait for Claude Code is 40 s, the retry 3 min, and the longest wait 15 min", QCMenuUsageRefresher.giveUp == 40 && QCMenuUsageRefresher.retryAfter == 3 * 60 && QCMenuUsageRefresher.retryMax == 15 * 60)

// an error answer to get_usage ends the refresh at once, not after the 25 s wait
do {
    try? "mode=ok\nusage=error\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
    let refused = QCMenuUsageRefresher()
    refused.findClaude = refresher.findClaude
    refused.workFolder = refresher.workFolder
    var refusedEnded: [String] = []
    refused.onEnd = { refusedEnded.append($0) }
    let t0 = Date()
    refused.refresh(store: store)
    spin(until: { !refusedEnded.isEmpty })
    let took = Date().timeIntervalSince(t0)
    check("refresh: an error answer to get_usage ends the refresh at once", refusedEnded == ["alpha"] && took < 5, "\(refusedEnded) after \(took) s")
    check("refresh: an error answer is a try that ended with no answer: on record, only for that profile",
          refused.lastFailure("alpha").map { abs($0.timeIntervalSinceNow) < 30 } == true && refused.lastFailure("beta") == nil, "\(String(describing: refused.lastFailure("alpha")))")
    check("refresh: …for the general reason (an error answer is neither no numbers nor no answer in time), which doesn't slow the next try",
          refused.lastFailureWhy("alpha") == .other && refused.lastFailureWhy("beta") == nil && refused.wait("alpha") == QCMenuUsageRefresher.retryAfter)
    // the next try answers: the failure is gone
    try? "mode=ok\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
    refusedEnded = []
    refused.readAgain("alpha")
    refused.refresh(store: store)
    spin(until: { !refusedEnded.isEmpty })
    check("refresh: a later try that is answered clears it, and its reason", refusedEnded == ["alpha"] && refused.lastFailure("alpha") == nil && refused.lastFailureWhy("alpha") == nil, "\(refusedEnded) \(String(describing: refused.lastFailure("alpha")))")
    store.record("alpha", account: owner("ua1", "alpha-1@example.com"), old)         // old again, for the checks that follow
}

// the give-up timer runs while a menu is open (the run loop is then in the event-tracking mode, not the default one):
// a `claude` that never answers get_usage is let go after the wait
do {
    try? "mode=ok\nusage=none\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
    let waiting = QCMenuUsageRefresher()
    waiting.findClaude = refresher.findClaude
    waiting.workFolder = refresher.workFolder
    var waitEnded: [String] = []
    waiting.onEnd = { waitEnded.append($0) }
    let saved = QCMenuUsageRefresher.giveUp
    QCMenuUsageRefresher.giveUp = 1
    let t0 = Date()
    waiting.refresh(store: store)
    // only the event-tracking mode is run, as an open menu does
    while waitEnded.isEmpty, Date().timeIntervalSince(t0) < 6 { RunLoop.current.run(mode: .eventTracking, before: Date().addingTimeInterval(0.05)) }
    QCMenuUsageRefresher.giveUp = saved
    check("refresh: a claude that never answers is let go after the wait, also while a menu is open", waitEnded == ["alpha"], "\(waitEnded) after \(Date().timeIntervalSince(t0)) s")
    check("refresh: …and that try is on record as one that ended with no answer", waiting.lastFailure("alpha") != nil)
    check("refresh: …for the reason 'no answer in time' (which slows the next try: 6 min)", waiting.lastFailureWhy("alpha") == .noAnswer && waiting.wait("alpha") == 2 * QCMenuUsageRefresher.retryAfter,
          "\(String(describing: waiting.lastFailureWhy("alpha")))")
    // stamped with when the try began (about 1 s before it ended), so numbers a chat answer brought meanwhile are newer than it
    let waitedFailure = waiting.lastFailure("alpha")
    check("refresh: …stamped with the try's start, not its end (a chat answer during it is newer than the failure)",
          waitedFailure.map { $0 >= t0 && Date().timeIntervalSince($0) >= 0.9 } == true, "\(String(describing: waitedFailure.map { $0.timeIntervalSince(t0) }))")
    try? "mode=ok\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
}

// a slow but good answer, inside the wait, is kept (not cut off: no failure)
do {
    try? "mode=ok\nusagedelay=1.5\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
    let slowGood = QCMenuUsageRefresher()
    slowGood.findClaude = refresher.findClaude
    slowGood.workFolder = refresher.workFolder
    let saved = QCMenuUsageRefresher.giveUp
    QCMenuUsageRefresher.giveUp = 4
    slowGood.refresh(store: store)
    spin(until: { !slowGood.reading("alpha") && !slowGood.reading("beta") }, max: 15)
    QCMenuUsageRefresher.giveUp = saved
    check("refresh: a slow answer that comes inside the wait is kept: no failure, no reason, the numbers fresh",
          slowGood.lastFailure("alpha") == nil && slowGood.lastFailureWhy("alpha") == nil && store.level(of: pa)?.age(Date()) == .fresh, "\(String(describing: slowGood.lastFailureWhy("alpha")))")
    try? "mode=ok\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
    store.record("alpha", account: owner("ua1", "alpha-1@example.com"), old)         // old again, for the checks that follow
}

// Claude Code answers with no numbers: that is the reason, and the next tries wait longer (3, 6, 12, 15, 15 min), until numbers come
do {
    try? "mode=ok\nusage=null\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
    let nulls = QCMenuUsageRefresher()
    nulls.findClaude = refresher.findClaude
    nulls.workFolder = refresher.workFolder
    var allStarts: [String] = []
    var nullStarts: [String] { allStarts.filter { $0 == "alpha" } }      // (beta's numbers are older than the menu's `now` too: read alongside)
    nulls.onStart = { allStarts.append($0) }
    let t0 = Date()
    func readNow(_ at: Date) {
        nulls.refresh(store: store, now: at)
        spin(until: { !nulls.reading("alpha") && !nulls.reading("beta") })
    }
    check("backoff: before any read the wait is the usual 3 min", nulls.wait("alpha") == 3 * 60 && nulls.needs(pa, store: store, now: t0))
    readNow(t0)
    check("backoff: an answer with no numbers is on record, with the reason 'no numbers' and the time", nulls.lastFailureWhy("alpha") == .noNumbers
          && nulls.lastFailure("alpha").map { abs($0.timeIntervalSinceNow) < 30 } == true && nullStarts == ["alpha"], "\(String(describing: nulls.lastFailureWhy("alpha"))) \(nullStarts)")
    check("backoff: it kept nothing (the numbers are as old as before)", store.level(of: pa)?.age(Date()) != .fresh)
    check("backoff: the next read waits twice as long: not after 5 min, after 6", nulls.wait("alpha") == 6 * 60
          && !nulls.needs(pa, store: store, now: t0.addingTimeInterval(5 * 60)) && nulls.needs(pa, store: store, now: t0.addingTimeInterval(6 * 60 + 1)))
    nulls.refresh(store: store, now: t0.addingTimeInterval(2 * 60))         // the menu opened again: nothing starts
    spin(0.3)
    check("backoff: opening the menu again within the wait starts nothing", nullStarts == ["alpha"], "\(nullStarts)")
    var t = t0.addingTimeInterval(7 * 60)
    readNow(t)
    check("backoff: after the second answer with no numbers the wait is 12 min", nulls.wait("alpha") == 12 * 60 && nullStarts.count == 2
          && !nulls.needs(pa, store: store, now: t.addingTimeInterval(11 * 60)) && nulls.needs(pa, store: store, now: t.addingTimeInterval(12 * 60 + 1)), "\(nulls.wait("alpha")) \(nullStarts)")
    t = t.addingTimeInterval(13 * 60)
    readNow(t)
    check("backoff: …then 15 min, the longest", nulls.wait("alpha") == 15 * 60 && nullStarts.count == 3)
    t = t.addingTimeInterval(16 * 60)
    readNow(t)
    check("backoff: …and it stays at 15 min", nulls.wait("alpha") == 15 * 60 && nullStarts.count == 4 && nulls.lastFailureWhy("alpha") == .noNumbers
          && !nulls.needs(pa, store: store, now: t.addingTimeInterval(14 * 60)) && nulls.needs(pa, store: store, now: t.addingTimeInterval(15 * 60 + 1)))
    check("backoff: 'Use a week reset…' still reads at the next open whatever the wait", { nulls.readAgain("alpha"); return nulls.needs(pa, store: store) }())
    // numbers come: the wait is 3 min again and the failure is gone
    try? "mode=ok\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
    t = t.addingTimeInterval(20 * 60)
    readNow(t)
    check("backoff: a read with numbers brings the wait back to 3 min and clears the failure and its reason",
          nulls.wait("alpha") == 3 * 60 && nulls.lastFailure("alpha") == nil && nulls.lastFailureWhy("alpha") == nil && store.level(of: pa)?.age(Date()) == .fresh)
    check("backoff: …a missing `rate_limits` answer is the same reason as a null one (words: only the limits' absence)",
          ClaudeLimits.read(["rate_limits_available": true]).fiveHour == nil
          && QCMenuUsageRefresher.why(.init(limits: ClaudeLimits.read(["rate_limits_available": true]), end: .answered)) == .noNumbers)
    check("backoff: how the short ask ended decides the reason: an error answer or an ended claude is the general one, a time-out is 'no answer'",
          QCMenuUsageRefresher.why(.init(limitsRefused: true, end: .answered)) == .other && QCMenuUsageRefresher.why(.init(limitsRefused: true, end: .timedOut)) == .other
          && QCMenuUsageRefresher.why(.init(end: .exited)) == .other && QCMenuUsageRefresher.why(.init(end: .couldNotStart)) == .other
          && QCMenuUsageRefresher.why(.init(end: .timedOut)) == .noAnswer)
    try? "mode=ok\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
    store.record("alpha", account: owner("ua1", "alpha-1@example.com"), old)         // old again, for the checks that follow
}

// ── background reads (Sources/BackgroundReads.swift): the rule is a pure function, the timer only calls it ─────────
// (no real waiting: `now` is passed in; no timer is started here, and the reads go to the stand-in `claude`)
do {
    let due = QCBackgroundDue.isDue
    let n0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let t1 = n0.addingTimeInterval(3600)
    func at(_ d: Date, _ seconds: TimeInterval) -> Date { d.addingTimeInterval(seconds) }
    let m: TimeInterval = 60
    let c1: Bool = due(n0, nil, at(n0, 13 * m)), c2: Bool = !due(n0, nil, at(n0, 12 * m)), c3: Bool = !due(n0, nil, at(n0, 13 * m - 1))
    let c4: Bool = QCBackgroundDue.after == 13 * m, c5: Bool = QCBackgroundDue.after < (QuickChatLevel.ages.greyAfter ?? 0)
    check("background: due when the numbers are 13 minutes old, not at 12 or at 12:59 (so not at 15, which is old)", c1 && c2 && c3 && c4 && c5)
    check("background: no numbers and no try on record: due", due(nil, nil, n0))
    let s1: Bool = !due(at(t1, -2 * m), nil, t1), s2: Bool = !due(at(t1, -2 * m), at(t1, -40 * m), t1)
    check("background: numbers a chat answer or a menu read brought 2 minutes ago suppress a read, however old a try on record is", s1 && s2)
    let r1: Bool = !due(at(t1, -20 * m), at(t1, -5 * m), t1), r2: Bool = due(at(t1, -20 * m), at(t1, -13 * m), t1)
    let r3: Bool = !due(nil, at(t1, -5 * m), t1), r4: Bool = due(nil, at(t1, -13 * m), t1)
    check("background: after a try that brought no numbers it is due 13 minutes after that try STARTED (not 5, and not later)", r1 && r2 && r3 && r4)

    // when a check may run
    var clock = QCBackgroundClock(launchedAt: n0)
    check("clock: the first check is about a minute after launch, not at launch", !clock.mayCheck(n0) && !clock.mayCheck(n0.addingTimeInterval(59)) && clock.mayCheck(n0.addingTimeInterval(60)))
    clock.slept()
    check("clock: none while the Mac sleeps", !clock.mayCheck(n0.addingTimeInterval(3600)))
    let wake = n0.addingTimeInterval(3 * 3600)
    clock.woke(at: wake)
    check("clock: after a wake it waits 30 s for the network, then checks", !clock.mayCheck(wake) && !clock.mayCheck(wake.addingTimeInterval(29)) && clock.mayCheck(wake.addingTimeInterval(30)))
    // the reader: a timer's tick and the wake notifications only call the clock and the check
    var checkedAt: [Date] = []
    var tickNow = n0
    let reader = QCBackgroundReader(launchedAt: n0)
    reader.now = { tickNow }
    reader.check = { checkedAt.append($0) }
    tickNow = n0.addingTimeInterval(30); reader.tick()
    check("reader: a tick in the first minute checks nothing", checkedAt.isEmpty)
    tickNow = n0.addingTimeInterval(60); reader.tick()
    check("reader: the first tick from a minute on checks once, with that time", checkedAt == [n0.addingTimeInterval(60)])
    reader.willSleep()
    for s in stride(from: 75, through: 3 * 3600, by: 900) { tickNow = n0.addingTimeInterval(Double(s)); reader.tick() }
    check("reader: ticks that come while the Mac sleeps check nothing", checkedAt.count == 1)
    tickNow = wake; reader.didWake(); reader.tick()
    tickNow = wake.addingTimeInterval(20); reader.tick()
    check("reader: a wake gives no check at once, nor 20 s after it", checkedAt.count == 1)
    tickNow = wake.addingTimeInterval(31); reader.tick()
    check("reader: …one check after the 30 s (no burst of catch-up checks for the hours asleep)", checkedAt == [n0.addingTimeInterval(60), wake.addingTimeInterval(31)], "\(checkedAt.count)")
    check("reader: no timer runs in a check build (only the app starts it)", !reader.started && !QCBackgroundReader.shared.started
          && !reader.timerArmed && !QCBackgroundReader.shared.timerArmed
          && QCBackgroundReader.interval + QCBackgroundReader.tolerance <= 20)

    // exact next-due one-shot scheduling: no 15s polling, sleep disarms completely, wake re-arms after 30s
    do {
        var cur = n0
        var due: Date? = n0.addingTimeInterval(10 * m)
        var ran: [Date] = []
        let r = QCBackgroundReader(launchedAt: n0)
        r.now = { cur }
        r.nextDue = { _ in due }
        r.check = { t in
            ran.append(t)
            due = t.addingTimeInterval(QCBackgroundDue.after)
        }
        r.start()
        check("reader schedule: start arms one-shot for exact next-due (not 15s)",
              r.started && r.timerArmed && r.scheduledFor == n0.addingTimeInterval(10 * m),
              "\(String(describing: r.scheduledFor))")
        // already due at launch: clamped to clock.notBefore (+60s)
        due = n0
        r.reschedule()
        check("reader schedule: overdue at launch is scheduled at clock.notBefore (+60s)",
              r.timerArmed && r.scheduledFor == n0.addingTimeInterval(QCBackgroundClock.firstCheckAfter),
              "\(String(describing: r.scheduledFor))")
        // tick at +60s runs check once and re-arms for +13 min (no 15s polling)
        cur = n0.addingTimeInterval(60)
        r.tick()
        check("reader schedule: tick runs check and re-arms one-shot for exact next due (+13 min)",
              ran == [cur] && r.timerArmed && r.scheduledFor == cur.addingTimeInterval(QCBackgroundDue.after),
              "\(ran) \(String(describing: r.scheduledFor))")
        // nothing due: timer disarmed completely (0 idle wakeups)
        due = nil
        r.reschedule()
        check("reader schedule: when nothing is due, timer is disarmed (no 15s polling)",
              r.started && !r.timerArmed && r.scheduledFor == nil)
        // profile becomes due again -> reschedule re-arms
        due = cur.addingTimeInterval(5 * m)
        r.reschedule()
        check("reader schedule: reschedule re-arms when a profile becomes due", r.timerArmed && r.scheduledFor == cur.addingTimeInterval(5 * m))
        // sleep: timer cancelled completely (0 wakeups while asleep)
        r.willSleep()
        check("reader schedule: willSleep disarms timer completely while staying started",
              r.started && r.clock.asleep && !r.timerArmed && r.scheduledFor == nil)
        // wake when overdue: re-arms for wake + 30s
        let wakeAt = cur.addingTimeInterval(3600)
        cur = wakeAt
        r.didWake()
        check("reader schedule: didWake re-arms one-shot at max(wake + 30s, nextDue) when overdue",
              !r.clock.asleep && r.timerArmed && r.scheduledFor == wakeAt.addingTimeInterval(QCBackgroundClock.afterWake),
              "\(String(describing: r.scheduledFor))")
        // wake when not yet due: re-arms for exact later due date
        due = wakeAt.addingTimeInterval(8 * m)
        r.willSleep(); r.didWake()
        check("reader schedule: didWake with a later due date arms for that exact date",
              r.timerArmed && r.scheduledFor == wakeAt.addingTimeInterval(8 * m),
              "\(String(describing: r.scheduledFor))")
        r.stop()
        check("reader schedule: stop clears started and disarms timer", !r.started && !r.timerArmed && r.scheduledFor == nil)

        // idempotent reschedule(): arms from disarmed once eligible, never churns matching timer, no-ops while stopped or asleep
        var due2: Date? = nil
        var nextDueCalls = 0
        let r2 = QCBackgroundReader(launchedAt: n0)
        r2.now = { n0 }
        r2.nextDue = { _ in nextDueCalls += 1; return due2 }
        r2.reschedule()
        check("reader idempotent: reschedule() before start() is a no-op (does not arm or query nextDue)",
              !r2.started && !r2.timerArmed && r2.armCount == 0 && nextDueCalls == 0)
        r2.start()
        check("reader idempotent: start with nextDue == nil stays disarmed",
              r2.started && !r2.timerArmed && r2.scheduledFor == nil && r2.armCount == 0)
        r2.reschedule()
        check("reader idempotent: reschedule() while still nil stays disarmed",
              !r2.timerArmed && r2.armCount == 0)
        due2 = n0.addingTimeInterval(5 * m)
        r2.reschedule()
        check("reader idempotent: disarmed reader arms promptly when reschedule() runs after a profile becomes eligible",
              r2.timerArmed && r2.scheduledFor == n0.addingTimeInterval(5 * m) && r2.armCount == 1,
              "armed=\(r2.timerArmed) for=\(String(describing: r2.scheduledFor)) arms=\(r2.armCount)")
        r2.reschedule()
        r2.reschedule()
        due2 = n0.addingTimeInterval(5 * m + QCBackgroundReader.tolerance * 0.5)
        r2.reschedule()
        check("reader idempotent: reschedule() does not replace an already-matching timer when nextDue is unchanged or within tolerance",
              r2.timerArmed && r2.scheduledFor == n0.addingTimeInterval(5 * m) && r2.armCount == 1,
              "for=\(String(describing: r2.scheduledFor)) arms=\(r2.armCount)")
        r2.willSleep()
        let callsBeforeSleep = nextDueCalls
        r2.reschedule()
        check("reader idempotent: reschedule() while asleep is a no-op",
              !r2.timerArmed && r2.armCount == 1 && nextDueCalls == callsBeforeSleep)
        r2.stop()
        let callsBeforeStop = nextDueCalls
        r2.reschedule()
        check("reader idempotent: reschedule() after stop() is a no-op",
              !r2.timerArmed && r2.armCount == 1 && nextDueCalls == callsBeforeStop)
    }

    // QCMenuUsageRefresher.nextBackgroundDue picks earliest eligible profile and returns nil when none are eligible
    do {
        let probe = QCMenuUsageRefresher()
        let base = Date(timeIntervalSinceReferenceDate: 810_000_000)
        let savedLevels = (store.levels[lk("alpha", "ua1")], store.levels[lk("beta", "ub1")])
        var la = store.levels[lk("alpha", "ua1")] ?? QuickChatLevel()
        la.fiveHour = 10; la.week = 20; la.at = base.addingTimeInterval(-10 * m)
        store.record("alpha", account: owner("ua1", "alpha-1@example.com"), la)
        var lb = store.levels[lk("beta", "ub1")] ?? QuickChatLevel()
        lb.fiveHour = 10; lb.week = 20; lb.at = base.addingTimeInterval(-4 * m)
        store.record("beta", account: owner("ub1", "beta-1@example.com"), lb)
        let earliest = probe.nextBackgroundDue(store: store, now: base)
        check("nextBackgroundDue: picks earliest due profile (alpha in 3m, beta in 9m -> +3m)",
              earliest.map { abs($0.timeIntervalSince(base.addingTimeInterval(3 * m))) < 0.01 } == true,
              "\(String(describing: earliest))")
        var disabled = store.profiles
        for i in disabled.indices { disabled[i].enabled = false }
        let savedProfiles = store.profiles
        store.save(disabled)
        check("nextBackgroundDue: returns nil when no profile is enabled", probe.nextBackgroundDue(store: store, now: base) == nil)
        store.save(savedProfiles)
        if let a = savedLevels.0 { store.record("alpha", account: owner("ua1", "alpha-1@example.com"), a) }
        if let b = savedLevels.1 { store.record("beta", account: owner("ub1", "beta-1@example.com"), b) }
    }

    // the timer's cycle, simulated: the oldest the numbers get with the timer's worst lateness (tick + tolerance each time)
    func simulate(profiles n: Int, took: TimeInterval, succeed: Bool, hours: Double = 6) -> (oldest: TimeInterval, starts: [[Date]], ageAtEnd: TimeInterval) {
        let step = QCBackgroundReader.interval + QCBackgroundReader.tolerance, end = n0.addingTimeInterval(hours * 3600)
        var numbers = Array(repeating: n0, count: n), lastTry = [Date?](repeating: nil, count: n)
        var queue: [Int] = [], busyUntil = n0, pending: [(Date, Int)] = []
        var starts = [[Date]](repeating: [], count: n)
        var oldest: TimeInterval = 0, t = n0
        while t < end {
            for (e, i) in pending where e <= t {
                oldest = max(oldest, e.timeIntervalSince(numbers[i]))
                if succeed { numbers[i] = e }
            }
            pending.removeAll { $0.0 <= t }
            for i in 0..<n where !queue.contains(i) && !pending.contains(where: { $0.1 == i }) && due(numbers[i], lastTry[i], t) { queue.append(i); lastTry[i] = t }
            while !queue.isEmpty {
                let i = queue.removeFirst(), s = max(t, busyUntil)
                starts[i].append(s); busyUntil = s.addingTimeInterval(took); pending.append((busyUntil, i))
            }
            t = t.addingTimeInterval(step)
        }
        return (oldest, starts, end.timeIntervalSince(numbers.min()!))
    }
    let amber: TimeInterval = QuickChatLevel.ages.greyAfter ?? 0
    let one = simulate(profiles: 1, took: 40, succeed: true)
    check("cycle: one profile, a read that takes the whole 40 s and succeeds, 6 hours: the numbers never reach 15 minutes (oldest \(Int(one.oldest)) s)",
          one.oldest < amber && one.oldest > QCBackgroundDue.after)
    let two = simulate(profiles: 2, took: 40, succeed: true), four = simulate(profiles: 4, took: 25, succeed: true), six = simulate(profiles: 6, took: 15, succeed: true)
    check("cycle: 2 profiles at 40 s each, 4 at 25 s and 6 at 15 s read one after the other and stay under 15 minutes (\(Int(two.oldest)) / \(Int(four.oldest)) / \(Int(six.oldest)) s)",
          two.oldest < amber && four.oldest < amber && six.oldest < amber)
    check("cycle: three profiles that all take the whole 40 s do not fit (the last one's numbers touch \(Int(simulate(profiles: 3, took: 40, succeed: true).oldest)) s)",
          simulate(profiles: 3, took: 40, succeed: true).oldest >= amber)
    let failing = simulate(profiles: 1, took: 40, succeed: false)
    let gaps = zip(failing.starts[0], failing.starts[0].dropFirst()).map { $1.timeIntervalSince($0) }
    check("cycle: reads that fail are tried again 13 minutes after the last try began, never later than 15, and the numbers turn amber and stay so",
          gaps.count > 20 && gaps.allSatisfy { $0 >= 13 * 60 && $0 <= 15 * 60 } && failing.ageAtEnd > amber, "\(gaps.min() ?? 0) \(gaps.max() ?? 0) \(failing.ageAtEnd)")

    // the real refresher, against the stand-in claude: due profiles are queued one after the other; the menu-open wait is untouched
    let alphaBefore = store.levels[lk("alpha", "ua1")], betaBefore = store.levels[lk("beta", "ub1")]
    func numbersAged(_ minutes: Double, from base: Date) {
        for (p, id, email) in [(pa, "ua1", "alpha-1@example.com"), (pb, "ub1", "beta-1@example.com")] {
            var l = store.levels[lk(p.id, id)] ?? QuickChatLevel()
            l.fiveHour = 44; l.week = 12; l.at = base.addingTimeInterval(-minutes * 60)
            store.record(p.id, account: owner(id, email), l)
        }
    }
    try? "mode=ok\nusage=null\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
    let bg = QCMenuUsageRefresher()
    bg.findClaude = refresher.findClaude
    bg.workFolder = refresher.workFolder
    var bgStarts: [String] = [], bgAtOnce = 0, bgMost = 0
    bg.onStart = { bgStarts.append($0); bgAtOnce += 1; bgMost = max(bgMost, bgAtOnce) }
    bg.onEnd = { _ in bgAtOnce -= 1 }
    func bgRead(_ at: Date) {
        bg.backgroundCheck(store: store, now: at)
        spin(until: { !bg.reading("alpha") && !bg.reading("beta") })
    }
    let b0 = Date()
    numbersAged(12, from: b0)
    check("background: numbers 12 minutes old are not due", !bg.backgroundDue(pa, store: store, now: b0) && !bg.backgroundDue(pb, store: store, now: b0))
    bgRead(b0); spin(0.2)
    check("background: …and a check reads nothing", bgStarts.isEmpty && !bg.reading("alpha"))
    numbersAged(13.5, from: b0)
    check("background: numbers 13½ minutes old are due, for a profile with an account signed in; one with none, or a broken sign-in, is left alone",
          bg.backgroundDue(pa, store: store, now: b0) && bg.backgroundDue(pb, store: store, now: b0)
          && !bg.backgroundDue(Profile(id: "gone", name: "Gone", folder: home + "/.claude-nowhere"), store: store, now: b0))
    bgRead(b0)
    check("background: both profiles are read, one after the other (never two claude at once), in the store's order", bgStarts == ["alpha", "beta"] && bgMost == 1, "\(bgStarts) \(bgMost)")
    bg.backgroundCheck(store: store, now: b0.addingTimeInterval(1)); spin(0.3)
    check("background: a check a second later reads nothing more (the last try began a second ago)", bgStarts.count == 2 && !bg.reading("alpha"), "\(bgStarts)")
    // tries that bring no numbers in a row: the menu-open wait doubles (6, 12, 15, 15 min), the background gap stays 13 minutes
    var tries: [Date] = [b0]
    var menuWaits: [TimeInterval] = [bg.wait("alpha")]
    for k in 1...4 {
        let at = b0.addingTimeInterval(Double(k) * 13 * 60)
        let before = bgStarts.count
        let menuWouldRead = bg.needs(pa, store: store, now: at)
        bgRead(at)
        check("background: try \(k + 1) in a row, 13 minutes after the last began: both profiles are read" + (menuWouldRead ? "" : " although the menu's own wait would not read yet"),
              bgStarts.count == before + 2, "\(bgStarts.count - before)")
        tries.append(at); menuWaits.append(bg.wait("alpha"))
    }
    check("background: the gap between background tries stays 13 minutes after several no-number tries in a row (never longer)",
          zip(tries, tries.dropFirst()).allSatisfy { $1.timeIntervalSince($0) == 13 * 60 })
    let expectedWaits: [TimeInterval] = [360, 720, 900, 900, 900]
    check("background: the menu-open wait is as it was: 6, 12, then 15 minutes at most (3 min base)",
          menuWaits == expectedWaits && QCMenuUsageRefresher.retryAfter == 3 * 60 && QCMenuUsageRefresher.retryMax == 15 * 60, "\(menuWaits)")
    let last = tries.last!
    check("background: at 13 minutes the menu's 15-minute wait does not read yet, and does not hold the background read back",
          !bg.needs(pa, store: store, now: last.addingTimeInterval(13 * 60)) && bg.backgroundDue(pa, store: store, now: last.addingTimeInterval(13 * 60)))
    check("background: the failures are on record with their reason, as a menu read's are", bg.lastFailureWhy("alpha") == .noNumbers && bg.lastFailure("alpha") != nil)
    // numbers come: the menu-open wait is back to 3 minutes
    try? "mode=ok\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
    bgRead(last.addingTimeInterval(13 * 60))
    check("background: a read with numbers brings the menu-open wait back to 3 minutes and clears the failure",
          bg.wait("alpha") == 3 * 60 && bg.lastFailure("alpha") == nil && store.level(of: pa)?.fiveHour == 44 && bgStarts.count == 12, "\(bgStarts.count)")
    if let a = alphaBefore { store.record("alpha", account: owner("ua1", "alpha-1@example.com"), a) }
    if let b = betaBefore { store.record("beta", account: owner("ub1", "beta-1@example.com"), b) }
}

// ── the account changed outside cl_quick (sample accounts, example.com) ────────────────────────────────
// the folder went from A to B (claude auth login, /login, cl_audit), with A's full week recorded: the menu shows B, with
// no numbers until B's own come, and the refresh asks for B's and keeps them under B
do {
    let dir = folder("gamma", email: "gamma-a@example.com", uuid: "ug-a")
    let pg = Profile(id: "gamma", name: "Gamma", folder: dir,
                     accounts: [KnownAccount(uuid: "ug-a", email: "gamma-a@example.com"), KnownAccount(uuid: "ug-b", email: "gamma-b@example.com")])
    store.save([pg])
    store.record("gamma", account: owner("ug-a", "gamma-a@example.com"), level(five: nil, week: 100, ago: 30))
    check("switched: A's full week is recorded while A is in use", store.levels[lk("gamma", "ug-a")]?.week == 100)
    var writes = 0.0
    func signIn(_ email: String, _ uuid: String) {
        let json = #"{"oauthAccount":{"emailAddress":"\#(email)","accountUuid":"\#(uuid)"}}"#
        try? json.write(toFile: dir + "/.claude.json", atomically: true, encoding: .utf8)
        writes += 1           // each sign-in a time of its own
        try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(writes)], ofItemAtPath: dir + "/.claude.json")
    }
    signIn("gamma-b@example.com", "ug-b")                    // no reload asked: the menu's next look sees it
    let info = QCStatusMenu.info(pg, store)
    let b = QCMenuProfile.make(profile: pg, level: info.level, address: info.address, problem: info.problem)
    check("switched: the menu shows B in use, with no numbers (A's week is A's), no full note",
          info.address == "gamma-b@example.com" && info.level == nil && b.noUsage && b.fullNote == nil && !b.lines.joined().contains("100"), "\(b.lines)")
    check("switched: A is on standby", info.standby.map(\.uuid) == ["ug-a"])
    // a click on A's standby row (built while A was on standby) asks the question only while A is still on standby and no
    // switch is waited for: the rule itself, then through a row after another sign-in moved the folder to A
    let ugA = KnownAccount(uuid: "ug-a", email: "gamma-a@example.com"), ugB = KnownAccount(uuid: "ug-b", email: "gamma-b@example.com")
    check("click rule: a standby account may start the switch; the account in use, an unknown one, or any while waiting, may not",
          QCStatusMenu.mayStartSwitch(pg, ugA, store: store, waiting: { _ in false }) && !QCStatusMenu.mayStartSwitch(pg, ugB, store: store, waiting: { _ in false })
          && !QCStatusMenu.mayStartSwitch(pg, KnownAccount(uuid: "nobody", email: "nobody@example.com"), store: store, waiting: { _ in false })
          && !QCStatusMenu.mayStartSwitch(pg, ugA, store: store, waiting: { $0.id == "gamma" }) && QCStatusMenu.mayStartSwitch(pg, ugA, store: store, waiting: { $0.id == "other" }))
    check("click rule: the real rule is the one rows are built with (no switch is waited for here)", QCStatusMenu.mayStartSwitch(pg, ugA, store: store))
    QCStatusMenu.allowSwitch = realAllow
    switched = []
    let (staleItem, staleRow) = QCStatusMenu.standbyItem(pg, ugA, waiting: false, switchTo: { p, a in switched.append("\(p.id):\(a.uuid)") })
    staleRow.press(); spin(0.1)
    check("click rule: while A is on standby a click asks the question", switched == ["gamma:ug-a"], "\(switched)")
    signIn("gamma-a@example.com", "ug-a")          // a sign-in finished while the menu was open: A is now in use
    switched = []
    staleRow.press(); _ = staleRow.accessibilityPerformPress()
    if let t = staleItem.target, let a = staleItem.action { _ = t.perform(a, with: staleItem) }
    spin(0.1)
    check("click rule: once A is the account in use the row's click, VoiceOver press and Return do nothing", switched.isEmpty, "\(switched)")
    signIn("gamma-b@example.com", "ug-b")
    QCStatusMenu.allowSwitch = { _, _ in true }
    // the refresh asks B's numbers and keeps them under B
    try? "mode=ok\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
    let r = QCMenuUsageRefresher()
    r.findClaude = refresher.findClaude; r.workFolder = refresher.workFolder
    var rEnded: [String] = []
    r.onEnd = { rEnded.append($0) }
    check("switched: B with no numbers needs them", r.needs(pg, store: store))
    r.refresh(store: store)
    spin(until: { !rEnded.isEmpty })
    let got = QCStatusMenu.info(pg, store)
    check("switched: B's own numbers come and are kept under B; A's stay A's",
          got.level?.week == 12 && store.levels[lk("gamma", "ug-b")]?.week == 12
          && store.levels[lk("gamma", "ug-a")]?.week == 100, "\(String(describing: got.level))")

    // B's numbers 10 minutes old: the menu asks again (each ask below starts a `claude`, checked)
    var oldB = store.levels[lk("gamma", "ug-b")]!; oldB.at = Date().addingTimeInterval(-10 * 60)
    store.record("gamma", account: owner("ug-b", "gamma-b@example.com"), oldB)
    func ask(_ settings: String, during: (() -> Void)? = nil) -> Bool {
        try? (settings + "args=\(argsFile)\n").write(toFile: conf, atomically: true, encoding: .utf8)
        let q = QCMenuUsageRefresher()
        q.findClaude = refresher.findClaude; q.workFolder = refresher.workFolder
        var began = 0, ended: [String] = []
        q.onStart = { _ in began += 1 }
        q.onEnd = { ended.append($0) }
        q.refresh(store: store)
        if let during { spin(0.8); during() }
        spin(until: { !ended.isEmpty })
        return began == 1 && ended == ["gamma"]
    }
    // a get_usage answer that arrives after the folder moved again (back to A) is B's (the process said it is B as it
    // started on B): kept for B, never put on A (the kit's rule: numbers belong to the account they came from)
    let aBefore = store.levels[lk("gamma", "ug-a")]
    let asked = ask("mode=ok\nusagedelay=2\n") { signIn("gamma-a@example.com", "ug-a") }
    let bAfter = store.levels[lk("gamma", "ug-b")]
    check("switched: an answer that comes after the folder moved stays the process's account's (B's, fresh), never A's",
          asked && store.levels[lk("gamma", "ug-a")] == aBefore && bAfter?.week == 12 && (bAfter?.at ?? .distantPast) > (oldB.at ?? .distantPast),
          "\(String(describing: bAfter))")
    // a process that says it is another account than the folder's: its numbers are that account's, never B's
    signIn("gamma-b@example.com", "ug-b")
    // (B's numbers were just made fresh by the ask above, and the menu asks only for numbers that are not fresh: they are
    // aged again, as before that ask, so this one is made)
    var agedB = bAfter!; agedB.at = Date().addingTimeInterval(-10 * 60)
    store.record("gamma", account: owner("ug-b", "gamma-b@example.com"), agedB)
    let askedOther = ask("mode=ok\naccount=someone-else@example.com\n")
    check("switched: a process that says it is someone else never puts its numbers on B", askedOther && store.levels[lk("gamma", "ug-b")] == agedB,
          "asked \(askedOther) B \(String(describing: store.levels[lk("gamma", "ug-b")])) was \(String(describing: agedB)) keys \(store.levels.keys.sorted())")
    check("switched: …they are kept for that account, under its address until its id is known",
          store.levels[ProfileStore.levelKey("gamma", AccountKey(account: "email:someone-else@example.com"))]?.week == 12,
          "keys \(store.levels.keys.sorted())")
    // rate_limits null (Claude Code returned no limits): nothing kept, the numbers stay as old as they were
    var staleB = bAfter!; staleB.at = Date().addingTimeInterval(-10 * 60)
    store.record("gamma", account: owner("ug-b", "gamma-b@example.com"), staleB)
    let askedNull = ask("mode=ok\nusage=null\n")
    check("switched: rate_limits null keeps nothing and makes nothing fresh", askedNull && store.levels[lk("gamma", "ug-b")] == staleB)
    check("switched: so the menu asks again once the retry time has passed", QCMenuUsageRefresher().needs(pg, store: store))
    try? "mode=ok\nargs=\(argsFile)\n".write(toFile: conf, atomically: true, encoding: .utf8)
}

// ── a personal plan and a Team seat on one sample address: two seats, two rows, two weeks ───────────────────────────────
do {
    let dir = home + "/.claude-seats"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    func on(_ org: String, _ name: String) {
        let json = #"{"oauthAccount":{"emailAddress":"wu@example.com","accountUuid":"uw-1","organizationUuid":"\#(org)","organizationName":"\#(name)"}}"#
        try? json.write(toFile: dir + "/.claude.json", atomically: true, encoding: .utf8)
    }
    on("org-personal", "wu@example.com's Organization")
    let ps = Profile(id: "seats", name: "Seats", folder: dir,
                     accounts: [KnownAccount(uuid: "uw-1", organization: "org-personal", email: "wu@example.com", lastSeen: now.addingTimeInterval(-60)),
                                KnownAccount(uuid: "uw-1", organization: "org-team", email: "wu@example.com", lastSeen: now.addingTimeInterval(-7200))])
    store.save([ps])
    let personal = owner("uw-1", "wu@example.com", org: "org-personal"), team = owner("uw-1", "wu@example.com", org: "org-team")
    store.record("seats", account: personal, level(five: 10, week: 20, ago: 30))
    store.record("seats", account: team, level(five: 90, week: 95, ago: 30))
    let info = QCStatusMenu.info(ps, store)
    check("seats: the personal plan in use, the Team seat on standby: two rows on one address",
          info.address == "wu@example.com" && info.standby.count == 1 && info.standby.first?.organization == "org-team", "\(info.standby)")
    check("seats: the in-use row shows the personal plan's own week, never the Team seat's",
          info.level?.week == 20 && store.levels[lk("seats", "uw-1", org: "org-team")]?.week == 95, "\(String(describing: info.level))")
    let rows = QCStatusMenu.items([info], now: now, switching: { _ in false }, switchTo: { _, _ in }) { _ in }
    let standbyRows = rows.compactMap { $0.view as? MenuAccountRowView }
    check("seats: the menu draws the Team seat as its own standby row", standbyRows.count == 1 && standbyRows.first?.row.address == "wu@example.com",
          "\(standbyRows.map(\.row.address))")
    on("org-team", "Sample Team")                 // the Team seat signed in (no reload asked: the next look sees it)
    let teamInfo = QCStatusMenu.info(ps, store)
    check("seats: once the Team seat is in use its week shows, and the personal plan stands by",
          teamInfo.level?.week == 95 && teamInfo.standby.first?.organization == "org-personal", "\(String(describing: teamInfo.level)) \(teamInfo.standby)")
    let goal = SwitchGoal(profileID: "seats", profileName: "Seats", folder: dir, wantedKey: info.standby.first?.key, wantedEmail: "wu@example.com",
                          fromKey: AccountKey(account: "uw-1", organization: "org-personal"), fromEmail: "wu@example.com", origin: .settings)
    check("seats: a switch to the Team seat wants that seat (its organisation), and isn't a sign-in again",
          goal.wanted?.organizationID == "org-team" && goal.wanted?.accountID == "uw-1" && !goal.adding && !goal.again)
}

// ── cl-quick://chat?folder=… (Sources/OpenURL.swift): only picks a profile, by the folder's path as a string ────────────
do {
    let home = "/Users/sample"
    let mainP = Profile(id: "main", name: "Main", folder: "~/.claude-sample-main")
    let plain = Profile(id: "plain", name: "Plain", folder: "~/.claude")
    let workP = Profile(id: "work", name: "Work", folder: "/Volumes/Sample/claude work")
    let list = [mainP, plain, workP]
    func pick(_ s: String) -> (id: String?, unmatched: Bool)? { QCOpenURL.profileID(for: URL(string: s)!, profiles: list, home: home) }
    func is_(_ r: (id: String?, unmatched: Bool)?, _ id: String?, _ unmatched: Bool) -> Bool { r != nil && r!.id == id && r!.unmatched == unmatched }
    check("url: a folder as written picks its profile", is_(pick("cl-quick://chat?folder=%2FUsers%2Fsample%2F.claude-sample-main"), "main", false))
    check("url: ~ is the home folder", is_(pick("cl-quick://chat?folder=~%2F.claude-sample-main"), "main", false))
    check("url: the plain default folder", is_(pick("cl-quick://chat?folder=%2FUsers%2Fsample%2F.claude"), "plain", false))
    check("url: a trailing slash, . and .. don't matter", is_(pick("cl-quick://chat?folder=%2FUsers%2Fsample%2Fx%2F..%2F.claude-sample-main%2F.%2F"), "main", false))
    check("url: spaces percent-encoded", is_(pick("cl-quick://chat?folder=%2FVolumes%2FSample%2Fclaude%20work"), "work", false))
    check("url: no folder, nothing said", is_(pick("cl-quick://chat"), nil, false) && is_(pick("cl-quick://chat/"), nil, false) && is_(pick("cl-quick://chat?folder="), nil, false))
    check("url: another folder is unmatched", is_(pick("cl-quick://chat?folder=%2FUsers%2Fsample%2Felsewhere"), nil, true))
    check("url: a folder that isn't absolute is unmatched", is_(pick("cl-quick://chat?folder=.claude-sample-main"), nil, true))
    check("url: a prefix of a profile's folder is not a match", is_(pick("cl-quick://chat?folder=%2FUsers%2Fsample%2F.claude-sample"), nil, true))
    check("url: other query items are ignored", is_(pick("cl-quick://chat?q=hello&text=x&folder=%2FUsers%2Fsample%2F.claude-sample-main&profile=work"), "main", false)
          && is_(pick("cl-quick://chat?text=hello"), nil, false))
    check("url: another host or path does nothing", pick("cl-quick://settings") == nil && pick("cl-quick://chat/send?folder=%2FUsers%2Fsample%2F.claude") == nil
          && pick("cl-quick://other?folder=%2FUsers%2Fsample%2F.claude") == nil)
    check("url: another scheme does nothing", pick("https://chat?folder=%2FUsers%2Fsample%2F.claude") == nil)
    // cl-quick://ask?text=…[&folder=…]: the same profile rules as chat, plus a draft
    func text(_ s: String) -> String? { QCOpenURL.draftText(for: URL(string: s)!) }
    check("ask: picks its profile by folder like chat", is_(pick("cl-quick://ask?text=hi&folder=%2FUsers%2Fsample%2F.claude-sample-main"), "main", false)
          && is_(pick("cl-quick://ask?text=hi&folder=%2FUsers%2Fsample%2Felsewhere"), nil, true) && is_(pick("cl-quick://ask?text=hi"), nil, false))
    check("ask: the text is percent-decoded, a + stays a plus", text("cl-quick://ask?text=a%20b+c%0Aline%202&folder=%2FUsers%2Fsample%2F.claude") == "a b+c\nline 2",
          "\(String(describing: text("cl-quick://ask?text=a%20b+c%0Aline%202")))")
    check("ask: no text, an empty text or only control characters is chat (no draft)", text("cl-quick://ask") == nil && text("cl-quick://ask?text=") == nil
          && text("cl-quick://ask?text=%00%07%0D") == nil && text("cl-quick://ask?folder=%2FUsers%2Fsample%2F.claude") == nil)
    check("ask: control characters are dropped, newline and tab stay", text("cl-quick://ask?text=a%00b%07c%0D%0Ad%09e%1Bf") == "abc\nd\tef",
          "\(String(describing: text("cl-quick://ask?text=a%00b%07c%0D%0Ad%09e%1Bf")))")
    func enc(_ s: String) -> String { "cl-quick://ask?text=" + s.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! }
    check("ask: invisible characters go: bidi override, tag, zero width space, variation selector supplement",
          text(enc("a\u{202E}b\u{E0041}c\u{200B}d\u{E0100}e\u{FEFF}f\u{2060}g")) == "abcdefg", "\(String(describing: text(enc("a\u{202E}b\u{E0041}c\u{200B}d\u{E0100}e"))))")
    check("ask: private use and unassigned scalars go", text(enc("a\u{E000}b\u{0378}c\u{F0000}d")) == "abcd")
    check("ask: an emoji family (zero width joiners) and the joiner/non-joiner survive", text(enc("👨‍👩‍👧")) == "👨‍👩‍👧" && text(enc("a\u{200C}b")) == "a\u{200C}b")
    // joiners and selectors: where a sequence needs them they stay, anywhere else they go
    let flag = "\u{1F3F3}\u{FE0F}\u{200D}\u{1F308}", fire = "\u{2764}\u{FE0F}\u{200D}\u{1F525}", keycap = "1\u{FE0F}\u{20E3}"
    check("ask: 🏳️‍🌈, ❤️‍🔥, 👨‍👩‍👧 and the keycap 1️⃣ survive", text(enc(flag)) == flag && text(enc(fire)) == fire && text(enc(keycap)) == keycap
          && text(enc("\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}")) == "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
          && text(enc("\u{1F44D}\u{1F3FD}\u{200D}\u{1F525}")) == "\u{1F44D}\u{1F3FD}\u{200D}\u{1F525}")
    check("ask: a zero width joiner after a letter, at the start or twice in a row goes", text(enc("a\u{200D}b")) == "ab" && text(enc("\u{200D}b")) == "b"
          && text(enc("\u{1F468}\u{200D}\u{200D}\u{1F469}")) == "\u{1F468}\u{200D}\u{1F469}")
    check("ask: a non-joiner stays between letters, a run of them is one, at an edge or beside a space it goes",
          text(enc("a\u{200C}\u{200C}\u{200C}b")) == "a\u{200C}b" && text(enc("\u{200C}b")) == "b" && text(enc("a\u{200C}")) == "a" && text(enc("a\u{200C} b")) == "a b"
          && text(enc("a\u{200C}\u{200D}b")) == "ab", "\(String(describing: text(enc("a\u{200C}\u{200C}\u{200C}b"))))")
    check("ask: variation selectors FE01…FE0D go, FE0E and FE0F stay after an emoji only",
          text(enc("a\u{FE01}b")) == "ab" && text(enc("\u{2764}\u{FE0E}")) == "\u{2764}\u{FE0E}" && text(enc("a\u{FE0E}b")) == "ab" && text(enc("\u{2764}\u{FE01}")) == "\u{2764}")
    check("ask: a flood of blank lines is one blank line, a line of only spaces is blank", text(enc("a\n\n\n\n\nb")) == "a\n\nb" && text(enc("a\n \n\t\n  \nb")) == "a\n\nb"
          && text(enc("a\nb\nc")) == "a\nb\nc", "\(String(describing: text(enc("a\n\n\n\n\nb"))))")
    check("ask: runs of spaces and tabs are cut at 8", text(enc("a" + String(repeating: " ", count: 30) + "b")) == "a" + String(repeating: " ", count: 8) + "b"
          && text(enc("a" + String(repeating: "\t", count: 20) + "b")) == "a" + String(repeating: "\t", count: 8) + "b")
    check("ask: U+2028/2029 and a lone return become a newline, a CRLF one", text(enc("a\u{2028}b\u{2029}c\rd\r\ne")) == "a\nb\nc\nd\ne",
          "\(String(describing: text(enc("a\u{2028}b\u{2029}c\rd\r\ne"))))")
    check("ask: a variation selector stays after a base scalar, once; alone or after a newline it goes",
          text(enc("❤\u{FE0F}")) == "❤\u{FE0F}" && text(enc("\u{2764}\u{FE0F}\u{FE0F}")) == "\u{2764}\u{FE0F}" && text(enc("a\u{FE0F}")) == "a" && text(enc("\u{FE0F}b")) == "b" && text(enc("x\n\u{FE0F}y")) == "x\ny")
    check("ask: at most 8 combining marks stay on a character", text(enc("a" + String(repeating: "\u{0301}", count: 20))) == "a" + String(repeating: "\u{0301}", count: 8))
    check("ask: at most 4 × 10 000 scalars are read", text(enc(String(repeating: "a", count: 4 * QCOpenURL.maxDraft + 100)))?.unicodeScalars.count == 4 * QCOpenURL.maxDraft)
    let long = String(repeating: "é", count: QCOpenURL.maxDraft + 50)
    let cutLong = QCOpenURL.draft(long, after: "")
    check("ask: a text of more than 10 000 characters is cut there, whole characters, and says so", cutLong.field == String(repeating: "é", count: 10_000) && cutLong.cut)
    let grown = QCOpenURL.draft(String(repeating: "b", count: 500), after: String(repeating: "a", count: 9_700))
    check("ask: a link never takes the field past 10 000 characters in all", grown.field.count == 10_000 && grown.cut && grown.field.hasPrefix(String(repeating: "a", count: 9_700) + "\n\n")
          && QCOpenURL.draft("x", after: String(repeating: "a", count: 10_000)) == (String(repeating: "a", count: 10_000), true)
          && QCOpenURL.draft("x", after: String(repeating: "a", count: 9_999)) == (String(repeating: "a", count: 9_999), true) && !QCOpenURL.draft("x", after: "old").cut)
    check("ask: only an ask URL has a draft", text("cl-quick://chat?text=hello") == nil && text("cl-quick://other?text=hello") == nil && text("https://ask?text=hello") == nil
          && text("cl-quick://ask/x?text=hello") == nil)
    check("ask: the text goes after what is in the field, after a blank line", QCOpenURL.draft("new", after: "").field == "new" && QCOpenURL.draft("new", after: " \n").field == "new"
          && QCOpenURL.draft("new", after: "old").field == "old\n\nnew" && QCOpenURL.draft("new", after: "old\n").field == "old\n\nnew" && QCOpenURL.draft("new", after: "old\n\n").field == "old\n\nnew")
    // what is done with the match: a chat under way is never ended or replaced
    typealias A = QCOpenURL.Action
    check("url action: idle, another profile: switches to it", QCOpenURL.action(("work", false), current: "main", underway: false) == A.open(profile: "work"))
    check("url action: under way, the same profile: opens it as it is", QCOpenURL.action(("main", false), current: "main", underway: true) == A.open(profile: "main"))
    check("url action: under way, another profile: stays, with a line", QCOpenURL.action(("work", false), current: "main", underway: true) == A.openSaying(QCOpenURL.underwayLine))
    check("url action: no folder: a plain open", QCOpenURL.action((nil, false), current: "main", underway: true) == A.open(profile: nil))
    check("url action: a folder no profile uses: a line, idle or not", QCOpenURL.action((nil, true), current: "main", underway: false) == A.openSaying(QCOpenURL.unmatchedLine)
          && QCOpenURL.action((nil, true), current: "main", underway: true) == A.openSaying(QCOpenURL.unmatchedLine))
}

// ── Use a week reset…: a plain item under a profile's bars, from 95% of the week (the kit's WeekReset.wanted) ─────────
// The rules themselves (the threshold's rounding, the gate's file reading and age, the command and the script) are cl_kit's
// and checked there (Checks/vendor.sh); what is checked here is cl_quick's wiring of them.
do {
    // the real gate (QCResetGate: the kit's gate on a profile's config file, with the last sign-in time) is checked below
    // against stand-in files; the checks of the item itself give it as on
    let realGate = QCResetGate.isOn
    QCResetGate.isOn = { _ in true }
    // when the block offers it: the week as shown (last known too) at 95% or more, or a limit holding the account back
    func offers(_ l: QuickChatLevel?, address: String? = mainAddress, problem: SignInProblem? = nil) -> Bool { make(l, address: address, problem: problem).offersReset }
    check("reset offered: the week at 95%", offers(level(five: 13, week: 95)))
    check("reset offered: the week at 96%", offers(level(five: 13, week: 96)))
    check("reset offered: the week full (100%)", offers(level(five: 13, week: 100)))
    check("reset not offered: the week at 94%", !offers(level(five: 13, week: 94)))
    check("reset not offered: the week at 88% (it was offered from 80% before cl_kit 26.11.11)", !offers(level(five: 13, week: 88)))
    check("reset not offered: the week at 50%, the 5-hour window at 90% (only the week counts)", !offers(level(five: 90, week: 50)))
    check("reset: the shown number counts (94.5 shows as 95%, 94.4 as 94%)", offers(level(five: 13, week: 94.5)) && !offers(level(five: 13, week: 94.4)))
    check("reset not offered: the 5-hour limit full and the week at 40% (a weekly reset doesn't clear the 5-hour window)", !offers(level(five: 100, week: 40)))
    check("reset offered: the 5-hour limit full with the week full too", offers(level(five: 100, week: 100)))
    check("reset offered: last known numbers count (the week at 96% read 3 h ago)", offers(level(five: 13, week: 96, ago: 3 * 3600)))
    check("reset offered: a saved full week whose reset is ahead, however old", offers(level(five: 13, week: 100, ago: 26 * 3600)))
    check("reset not offered: last known numbers under 95% don't make it", !offers(level(five: 13, week: 60, ago: 3 * 3600)))
    check("reset not offered: no numbers", !offers(nil) && make(nil).noUsage)
    check("reset not offered: the account is signed out (no address, or the sign-in is gone)", !offers(level(five: 13, week: 96), address: nil) && !offers(level(five: 13, week: 96), problem: .signedOut))
    check("reset not offered: the sign-in stopped working", !offers(level(five: 13, week: 96), problem: .stopped))
    check("reset: the block's words are the same with it (the item is the menu's, not a line of the block)", make(level(five: 13, week: 88)).lines == rich.lines
          && make(level(five: 13, week: 88)).offersReset == false)

    // the menu: one plain item per profile that offers it, after its bars and before its standby rows and Add an account…
    func info(_ p: Profile, _ l: QuickChatLevel?, address: String? = mainAddress, problem: SignInProblem? = nil, standby: [KnownAccount] = []) -> QCStatusMenu.Info {
        .init(profile: p, level: l, address: address, problem: problem, standby: standby)
    }
    var opened: [String] = []
    func resetMenu(_ infos: [QCStatusMenu.Info], rows: Bool = true, reset: Bool = true) -> [NSMenuItem] {
        let switchTo: ((Profile, KnownAccount) -> Void)? = rows ? { _, _ in } : nil
        let addAccount: ((Profile) -> Void)? = rows ? { _ in } : nil
        let useReset: ((Profile) -> Void)? = reset ? { opened.append($0.id) } : nil
        return QCStatusMenu.items(infos, now: now, switchTo: switchTo, addAccount: addAccount, useReset: useReset) { _ in }
    }
    let main2 = Profile(id: "main2", name: "Third", folder: "~/.claude-sample-third")
    /// B a block, U Use a week reset…, R a standby row, A Add an account…, - a line.
    func rshape(_ items: [NSMenuItem]) -> String {
        items.map { $0.isSeparatorItem ? "-" : $0.view is QCMenuUsageBlock ? "B" : $0.title == QCStatusMenu.resetTitle && $0.view == nil ? "U"
            : kitRow($0.view).map { $0.row.isAdd ? "A" : "R" } ?? "?" }.joined()
    }
    let zed = KnownAccount(uuid: "u9", email: zedAddress)
    let hot = info(main, level(five: 13, week: 96), standby: [zed]), cool = info(work2, level(five: 20, week: 94), address: "ultra-2@example.com")
    check("reset menu: after the bars, before the standby row and Add an account…", rshape(resetMenu([hot])) == "BURA", rshape(resetMenu([hot])))
    check("reset menu: with no standby account, still before Add an account…", rshape(resetMenu([info(main, level(five: 13, week: 96))])) == "BUA")
    check("reset menu: on its own (no rows in the menu) it follows its block", rshape(resetMenu([hot], rows: false)) == "BU")
    check("reset menu: not asked for (no opener), it is never there", rshape(resetMenu([hot], reset: false)) == "BRA")
    check("reset menu: at 94% it isn't there", rshape(resetMenu([cool])) == "BA")
    check("reset menu: at 95% and at 96% and full it is there",
          [95.0, 96, 100].allSatisfy { rshape(resetMenu([info(main, level(five: 13, week: $0))])) == "BUA" })
    check("reset menu: never on a 5-hour-only full (the week at 40%)", rshape(resetMenu([info(main, level(five: 100, week: 40))])) == "BA")
    check("reset menu: no numbers, signed out and a stopped sign-in: not there",
          [info(main, nil), info(main, level(five: 13, week: 96), address: nil), info(main, level(five: 13, week: 96), problem: .stopped),
           info(main, level(five: 13, week: 96), problem: .signedOut)].allSatisfy { rshape(resetMenu([$0])) == "BA" })
    let two = resetMenu([hot, cool, info(main2, level(five: 20, week: 100), address: "ultra-3@example.com")])
    check("reset menu: per profile (two offer it, one doesn't), each under its own bars", rshape(two) == "BURA-BA-BUA", rshape(two))
    check("reset menu: the item is a plain one: a title, an action, enabled, no submenu and no view (VoiceOver reads the title)",
          two[1].title == "Use a week reset…" && two[1].action != nil && two[1].target != nil && two[1].isEnabled && two[1].submenu == nil && two[1].view == nil
          && !(two[1].toolTip ?? "").isEmpty)
    check("reset menu: no count in it (cl_quick knows none) and the words are the sketch's", !two[1].title.contains { $0.isNumber } && two[1].title == "Use a week reset…")
    let hotBlock = two[0].view as! QCMenuUsageBlock
    check("reset menu: the block ends close to the item, as it does before standby rows", hotBlock.frame.height == QCMenuUsageBlock.height(hotBlock.model, joined: true))
    check("reset menu: the block that offers nothing keeps its plain bottom, with no rows or items after it",
          (resetMenu([cool], rows: false)[0].view as! QCMenuUsageBlock).frame.height == QCMenuUsageBlock.height((resetMenu([cool], rows: false)[0].view as! QCMenuUsageBlock).model))

    // the gate (QCResetGate): the item only where the profile's Claude Code has the resets on, read from its config file
    do {
        let injected = QCResetGate.isOn
        defer { QCResetGate.isOn = injected }
        QCResetGate.isOn = realGate
        // the cache as Claude Code writes it: the features and, beside them, the time of the fetch in milliseconds
        let ms = Int(Date().timeIntervalSince1970 * 1000), hour = 3600 * 1000
        func gb(_ features: String, at: Int? = ms) -> String {
            #"{"cachedGrowthBookFeatures":\#(features)"# + (at.map { #","cachedGrowthBookFeaturesAt":\#($0)"# } ?? "") + "}"
        }
        let cedarOn = #"{"tengu_cedar_ember":{"enabled":true,"version":1}}"#
        let on = gb(cedarOn)
        // (what the features and the stamp must look like is the kit's, WeekReset.flags / .on: its checks have the cases; here
        // only that the app's gate reads a profile's own config file and says yes or no through them)
        let cases: [(String, String?, Bool)] = [
            ("enabled in cachedGrowthBookFeatures", on, true),
            ("feature false", gb(#"{"tengu_cedar_ember":false}"#), false),
            ("tengu_nifty_lemur alone (the old 5-hour path claims with no question)",
             gb(#"{"tengu_nifty_lemur":{"enabled":true,"version":1}}"#), false),
            ("the cache fetched 25 hours ago (Claude Code stopped refreshing it)", gb(cedarOn, at: ms - 25 * hour), false),
            ("no file", nil, false),
        ]
        var profiles: [String: Profile] = [:]
        for (n, (name, json, want)) in cases.enumerated() {
            let dir = home + "/.claude-gate\(n)"
            try? FileManager.default.removeItem(atPath: dir)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            if let json { try? json.write(toFile: dir + "/.claude.json", atomically: true, encoding: .utf8) }
            let p = Profile(id: "gate\(n)", name: "Gate\(n)", folder: dir)
            profiles[name] = p
            check("gate: \(name): \(want ? "the item" : "no item")", QCResetGate.isOn(p) == want)
        }
        check("gate: the file is the profile's own (the folder's .claude.json; the home folder's for the default folder)",
              QCResetGate.folder("~/.claude").recordPath == expand("~/.claude.json")
              && QCResetGate.folder(home + "/.claude-gate0").recordPath == home + "/.claude-gate0/.claude.json")

        // the cache is an account's: after cl_quick signed the folder in to another account, a stamp older than that says
        // nothing (the last sign-in time is cl_quick's own; the kit's gate takes it as `notBefore`)
        let live = home + "/.claude-gatelive"
        try? FileManager.default.createDirectory(atPath: live, withIntermediateDirectories: true)
        let liveP = Profile(id: "gatelive", name: "Live", folder: live)
        QCResetGate.forgetSwitches()
        try? gb(cedarOn, at: ms - 2 * hour).write(toFile: live + "/.claude.json", atomically: true, encoding: .utf8)
        check("gate: no switch known: the stamp's own age rules (2 hours old: the item)", QCResetGate.isOn(liveP))
        QCResetGate.noteSwitch(folder: live, at: Date().addingTimeInterval(-3600))
        check("gate: a switch an hour ago, the cache fetched 2 hours ago (the earlier account's): no item", !QCResetGate.isOn(liveP))
        QCResetGate.noteSwitch(folder: live, at: Date().addingTimeInterval(-3 * 3600))
        check("gate: a switch 3 hours ago, the cache fetched 2 hours ago (after it): the item", QCResetGate.isOn(liveP))
        try? gb(cedarOn, at: ms - 30 * 60 * 1000).write(toFile: live + "/.claude.json", atomically: true, encoding: .utf8)
        QCResetGate.noteSwitch(folder: live, at: Date().addingTimeInterval(-3600))
        check("gate: …and the cache Claude Code fetched again after the switch (30 minutes ago, the switch an hour ago): the item", QCResetGate.isOn(liveP))
        // the key as the app uses it: a profile's folder spelled with a trailing slash (and with ~), the switch noted by the
        // folder's path (`noteSwitch(folder: p.path)`, as Switch.swift does) and the gate asked with the profile: one key
        let slashP = Profile(id: "gateslash", name: "Slash", folder: live + "/")
        QCResetGate.forgetSwitches()
        try? gb(cedarOn, at: ms - 2 * hour).write(toFile: live + "/.claude.json", atomically: true, encoding: .utf8)
        check("gate: a folder spelled with a trailing slash: the 2-hour-old cache gives the item before any switch", QCResetGate.isOn(slashP))
        QCResetGate.noteSwitch(folder: slashP.path, at: Date().addingTimeInterval(-3600))
        check("gate: …and after a switch noted by its path an hour ago, no item", !QCResetGate.isOn(slashP))
        let tildeP = Profile(id: "gatetilde", name: "Tilde", folder: "~/.claude-gatelive/")
        check("gate: ~ and a trailing slash name the same record as the expanded folder (one key for the switch and the gate)",
              QCResetGate.folder(tildeP.folder).recordPath == QCResetGate.folder(expand("~/.claude-gatelive")).recordPath
              && QCResetGate.folder(tildeP.path).recordPath == QCResetGate.folder(tildeP.folder).recordPath
              && QCResetGate.folder(slashP.path).recordPath == live + "/.claude.json")
        QCResetGate.forgetSwitches()
        check("gate: the switch time is that folder's own (another folder's cache is not held back)",
              QCResetGate.isOn(Profile(id: "gate0b", name: "Gate0", folder: home + "/.claude-gate0")))
        check("gate: the switch is noted by the config file's path (the default folder's is ~/.claude.json)",
              { () -> Bool in QCResetGate.forgetSwitches(); QCResetGate.noteSwitch(folder: "~/.claude", at: Date()); defer { QCResetGate.forgetSwitches() }
                return QCResetGate.switchedAt[expand("~/.claude.json")] != nil && QCResetGate.switchedAt[live + "/.claude.json"] == nil }())
        QCResetGate.forgetSwitches()
        try? FileManager.default.removeItem(atPath: live + "/.claude.json")

        // in the menu: the real gate on top of the 95% rule
        func gated(_ p: Profile, _ l: QuickChatLevel?) -> String { rshape(resetMenu([info(p, l)], rows: false)) }
        let gateOn = profiles["enabled in cachedGrowthBookFeatures"]!, nifty = profiles["tengu_nifty_lemur alone (the old 5-hour path claims with no question)"]!
        let gateOff = profiles["feature false"]!, gateNone = profiles["no file"]!
        check("gate menu: enabled and the week at 96%: the item", gated(gateOn, level(five: 13, week: 96)) == "BU")
        check("gate menu: enabled but the week at 94%: none (the 95% rule stays)", gated(gateOn, level(five: 13, week: 94)) == "B")
        check("gate menu: enabled, no numbers: none", gated(gateOn, nil) == "B")
        check("gate menu: enabled, a full 5-hour limit and the week at 40%: none (a weekly reset doesn't clear the 5-hour window)", gated(gateOn, level(five: 100, week: 40)) == "B")
        check("gate menu: enabled, a full 5-hour limit and the week full: the item", gated(gateOn, level(five: 100, week: 100)) == "BU")
        check("gate menu: not enabled, the week at 96% or full: none", gated(gateOff, level(five: 13, week: 96)) == "B" && gated(gateOff, level(five: 13, week: 100)) == "B")
        check("gate menu: tengu_nifty_lemur alone, the week at 96%: none", gated(nifty, level(five: 13, week: 96)) == "B")
        check("gate menu: no config file: none", gated(gateNone, level(five: 13, week: 96)) == "B")
        let mixed = resetMenu([info(gateOn, level(five: 13, week: 96)), info(gateOff, level(five: 13, week: 96)), info(nifty, level(five: 13, week: 97))], rows: false)
        check("gate menu: per profile: only the one whose Claude Code has the resets on", rshape(mixed) == "BU-B-B", rshape(mixed))
    }

    // the click: the opener gets that profile, and the next open reads it again
    let realCurrent = QCStatusMenu.currentProfile
    QCStatusMenu.currentProfile = { $0 }
    let shared = QCMenuUsageRefresher.shared
    func click(_ item: NSMenuItem) { _ = item.target?.perform(item.action!) }
    check("click: nothing is marked before it", !shared.readsAgain("main") && !shared.readsAgain("work") && opened.isEmpty)
    click(two[1])
    check("click: the opener is called with that profile (the first) and nothing opens in a check", opened == ["main"], "\(opened)")
    check("click: the refresher is marked for that profile, and not for the others", shared.readsAgain("main") && !shared.readsAgain("work"))
    click(two[9])
    check("click: the second profile's item calls the opener with the second", opened == ["main", "main2"], "\(opened)")
    check("click: and marks that one", shared.readsAgain("main2"))
    // the profile as the store has it at the click (its folder may have changed since the menu was built)
    var openedFolders: [String] = []
    let renamed = Profile(id: "main", name: "Renamed", folder: main.folder)
    QCStatusMenu.currentProfile = { _ in renamed }
    click(QCStatusMenu.resetItem(main, refresher: QCMenuUsageRefresher()) { openedFolders.append($0.name) })
    check("click: the opener gets the profile as the store has it now (renamed), the folder being the same", openedFolders == ["Renamed"], "\(openedFolders)")
    let moved = Profile(id: "main", name: "Main", folder: "~/.claude-sample-moved")
    QCStatusMenu.currentProfile = { _ in moved }
    let movedRefresher = QCMenuUsageRefresher()
    openedFolders = []
    click(QCStatusMenu.resetItem(main, refresher: movedRefresher) { openedFolders.append($0.folder) })
    check("click: a profile moved to another folder since the menu was built does nothing (no opener, no mark)",
          openedFolders.isEmpty && !movedRefresher.readsAgain("main"), "\(openedFolders)")
    let spelled = Profile(id: "main", name: "Main", folder: expand(main.folder))
    QCStatusMenu.currentProfile = { _ in spelled }
    click(QCStatusMenu.resetItem(main, refresher: QCMenuUsageRefresher()) { openedFolders.append($0.folder) })
    check("click: the same folder spelled with ~ or in full is the same folder", openedFolders == [expand(main.folder)], "\(openedFolders)")
    QCStatusMenu.currentProfile = { _ in nil }
    let gone = QCMenuUsageRefresher()
    opened = []
    click(QCStatusMenu.resetItem(main, refresher: gone) { opened.append($0.id) })
    check("click: a profile removed since the menu was built does nothing (no opener, no mark)", opened.isEmpty && !gone.readsAgain("main"))
    QCStatusMenu.currentProfile = realCurrent
    store.save([pa, pb])        // (earlier sections of this suite put other profiles in the store)
    let storeHas = QCStatusMenu.currentProfile(Profile(id: "alpha", name: "Old name", folder: "~/.claude-old"))
    check("click: the real lookup is the store's (a stored profile, with its own folder; none for an unknown id)",
          storeHas?.id == "alpha" && storeHas?.folder == pa.folder && QCStatusMenu.currentProfile(Profile(id: "nobody", name: "N", folder: "~/.claude-n")) == nil, "\(String(describing: storeHas))")

    // the script Claude Code is started from, and the way it is opened (stand-ins: no Terminal, no real claude, nothing outside build/)
    // (the script's own lines, quoting, folder re-check and the command are the kit's WeekReset: its checks have them; here
    // only what cl_quick asks of it: the command, removing itself, the title, and that Terminal is handed the file)

    let resetWork = work + "/limit-reset"
    try? FileManager.default.removeItem(atPath: resetWork)
    let sampleFolder = folder("resetp", email: "reset-1@example.com", uuid: "ur1")
    let rp = Profile(id: "resetp", name: "Reset", folder: sampleFolder)
    QCLimitReset.work = URL(fileURLWithPath: resetWork)
    var terminals: [String] = [], terminalFiles: [String] = [], told: [String] = [], terminalOK = true, claudeAt: String? = "/opt/sample/claude"
    QCLimitReset.findClaude = { claudeAt }
    QCLimitReset.openTerminal = { url in
        terminals.append(url.lastPathComponent)
        terminalFiles.append((try? String(contentsOf: url, encoding: .utf8)) ?? "")
        let mode = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions]) as? NSNumber)?.intValue ?? 0
        terminalFiles.append(String(mode, radix: 8))
        return terminalOK
    }
    QCLimitReset.tell = { told.append($0) }
    QCLimitReset.open(rp)
    spin(until: { !terminals.isEmpty })
    check("open: Terminal is handed one script, in cl_quick's own folder, owner only",
          terminals.count == 1 && terminals[0].hasPrefix("limit-reset-") && terminals[0].hasSuffix(".command") && terminalFiles.last == "700" && told.isEmpty, "\(terminals) \(terminalFiles.last ?? "") \(told)")
    let script = terminalFiles.first ?? ""
    check("open: the script names the profile's folder and runs /limit-reset weekly on the claude found",
          script.contains("export CLAUDE_CONFIG_DIR='\(sampleFolder)'") && script.hasSuffix("'/opt/sample/claude' '/limit-reset weekly'\n") && !script.contains("example.com"), script)
    check("open: the script removes its own file first and names the folder and the command in its window's first line",
          script.hasPrefix("#!/bin/zsh -l\nrm -f -- \"$0\"\n") && script.contains("print -r -- 'Claude Code for \(tilde(sampleFolder)): /limit-reset weekly'\n")
          && WeekReset.command == "/limit-reset weekly", script)
    check("open: no AppleScript, no keystroke, no other program than claude", !script.contains("osascript") && !script.contains("System Events") && !script.contains("keystroke"))
    // a sign-in's own files stay apart: ClaudeSignIn's sweep and its watch look only at sign-in-*.command in its folder
    check("open: the script is not a sign-in's (no `auth login`)", !script.contains("auth login") && !terminals[0].hasPrefix("sign-in-"))

    terminals = []; terminalFiles = []; claudeAt = nil
    QCLimitReset.open(rp)
    spin(until: { !told.isEmpty })
    check("open: no claude on this Mac: said plainly, nothing opened", told == [ClaudeInstall.missing + "."] && terminals.isEmpty, "\(told) \(terminals)")
    told = []; claudeAt = "/opt/sample/claude"; terminalOK = false
    QCLimitReset.open(rp)
    spin(until: { !told.isEmpty })
    let leftover = ((try? FileManager.default.contentsOfDirectory(atPath: resetWork)) ?? []).filter { $0.hasSuffix(".command") }
    check("open: Terminal wouldn't open it: said plainly, and the failed script's own file is not left behind",
          told.count == 1 && told[0].contains("Terminal didn't open") && terminals.count == 1 && !leftover.contains(terminals[0]), "\(told) \(terminals) \(leftover)")
    // scripts a click left (Terminal never ran them) go once they are over 10 minutes old; nothing else in the folder does
    let fm = FileManager.default
    let oldScript = resetWork + "/limit-reset-OLD.command", newScript = resetWork + "/limit-reset-NEW.command", otherFile = resetWork + "/keep.txt", otherCommand = resetWork + "/sign-in-x.command"
    for f in [oldScript, newScript, otherFile, otherCommand] { fm.createFile(atPath: f, contents: Data("x".utf8)) }
    for f in [oldScript, otherFile, otherCommand] { try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-11 * 60)], ofItemAtPath: f) }
    told = []; terminals = []; terminalOK = true
    QCLimitReset.open(rp)
    spin(until: { !terminals.isEmpty })
    check("open: its start sweeps limit-reset-*.command files over 10 minutes old, and leaves a newer one and every other file",
          !fm.fileExists(atPath: oldScript) && fm.fileExists(atPath: newScript) && fm.fileExists(atPath: otherFile) && fm.fileExists(atPath: otherCommand))
    told = []; terminalOK = true; terminals = []
    QCLimitReset.open(Profile(id: "nowhere", name: "Nowhere", folder: home + "/.claude-not-there"))
    spin(until: { !told.isEmpty })
    check("open: a folder that isn't there as a plain folder: said plainly, nothing opened (never made)",
          told.count == 1 && told[0].contains("isn't there") && terminals.isEmpty && !FileManager.default.fileExists(atPath: home + "/.claude-not-there"), "\(told)")
}

// ── the API key's line: what the profile's key has cost this month, under its usage lines, only while a key is set ──
do {
    let lv = level(five: 13, week: 40)
    func keyed(_ l: QuickChatLevel?, _ spent: Double?, address: String? = mainAddress, problem: SignInProblem? = nil) -> QCMenuProfile {
        QCMenuProfile.make(profile: main, level: l, address: address, problem: problem, apiSpent: spent, now: now)
    }
    let plain = keyed(lv, nil), withKey = keyed(lv, 12.4)
    check("api key line: no key, no line", plain.keyLine == nil && !plain.lines.joined().contains("API key") && plain == make(lv))
    check("api key line: a key adds one line, the month's amount", withKey.keyLine == "API key · $12.40 this month" && withKey.lines.last == "API key · $12.40 this month", "\(withKey.lines)")
    check("api key line: …below the usage lines, which are as they were", Array(withKey.lines.dropLast()) == plain.lines, "\(withKey.lines)")
    check("api key line: a key that has cost nothing yet still shows its line", keyed(lv, 0).keyLine == "API key · $0.00 this month")
    check("api key line: the block is one line taller, and drawn as tall as it says",
          QCMenuUsageBlock.height(withKey) == QCMenuUsageBlock.height(plain) + QCMenuUsageBlock.noteH
          && QCMenuUsageBlock(withKey, pick: {}).frame.height == QCMenuUsageBlock.height(withKey))
    check("api key line: …and wide enough for its words", QCMenuUsageBlock.width(withKey) >= QCMenuUsageBlock.width(plain))
    check("api key line: a block with a key is not the same shape (a live update that adds one waits for the next open)",
          withKey.shape != plain.shape && !withKey.fits(in: plain) && withKey.fits(in: withKey))
    for (name, l, address, problem) in [("no numbers yet", nil as QuickChatLevel?, mainAddress as String?, nil as SignInProblem?), ("signed out", nil, nil, .signedOut)] {
        let a = keyed(l, nil, address: address, problem: problem), b = keyed(l, 3.5, address: address, problem: problem)
        check("api key line: \(name): the line is there only with a key, and the block grows by it",
              a.keyLine == nil && b.keyLine == "API key · $3.50 this month" && QCMenuUsageBlock.height(b) > QCMenuUsageBlock.height(a), "\(b.lines)")
    }
    // through the menu's items: a profile's info carries what its key has cost (nil: no key)
    let infoNone = QCStatusMenu.Info(profile: main, level: lv, address: mainAddress, problem: nil, standby: [])
    let infoKey = QCStatusMenu.Info(profile: main, level: lv, address: mainAddress, problem: nil, standby: [], apiSpent: 7.25)
    let noneBlock = QCStatusMenu.items([infoNone], now: now) { _ in }.compactMap { $0.view as? QCMenuUsageBlock }.first
    let keyBlock = QCStatusMenu.items([infoKey], now: now) { _ in }.compactMap { $0.view as? QCMenuUsageBlock }.first
    check("api key line: the menu's block has the line only for a profile with a key", noneBlock?.model.keyLine == nil && keyBlock?.model.keyLine == "API key · $7.25 this month",
          "\(String(describing: keyBlock?.model.lines))")
    // the info is built from the app's keys: none for a profile without one, the month's amount for one with
    let keys = APIKeys(store: MemoryAPIKeyStore())
    check("api key line: a profile without a key has no amount in its info", QCStatusMenu.info(main, store, keys: keys).apiSpent == nil)
    keys.add("sk-ant-api03-SAMPLEONLYnotarealkeyDONOTUSE0123abcd", profile: main.id); keys.addSpent(2.5, profile: main.id)
    check("api key line: …and the month's amount for one with a key", QCStatusMenu.info(main, store, keys: keys).apiSpent == 2.5)
    check("api key line: nothing in the line is the key", !(keyBlock?.model.lines.joined() ?? "").contains("sk-ant"))
}

// ── the readings shared with cl_audit, and Remove cl_quick data… (exchange.swift) ──────────────────────────────
exchangeChecks(store, identity: env["QC_IDENTITY_CASES"] ?? "")

// strict on CI (GitHub Actions sets CI; nobody copies there); on a Mac the user or another session may copy meanwhile, so
// a changed count is only a NOTE
let clipboardCounts = "change count \(clipboardAtStart) → \(NSPasteboard.general.changeCount)"
let clipboardSame = NSPasteboard.general.changeCount == clipboardAtStart, onCI = ProcessInfo.processInfo.environment["CI"] != nil
if !clipboardSame && !onCI { print("NOTE clipboard: the general pasteboard changed during the run (\(clipboardCounts)); this suite never writes it, so someone else did") }
check("clipboard: the whole suite left the general pasteboard as it was", clipboardSame || !onCI, clipboardCounts)
CheckQuiet.verify("at the end")
print(failed == 0 ? "menu checks: \(passed) passed" : "menu checks: \(failed) FAILED, \(passed) passed")
exit(failed == 0 ? 0 : 1)
