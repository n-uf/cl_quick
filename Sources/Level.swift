// Level: a profile's week (and 5-hour limit) as Claude Code reported it after the last answer on it (what is kept, and
// how a report changes it), and how it shows: by ProfileCore's rules (cl_kit), the same as cl_audit's. Its time words,
// its colour level (green, amber from 50%, red from 80%, crimson from 95%), its ages (fresh, last known, not shown), what
// holds the account back and the week-only rule are the kit's (ProfileDisplay); the colours themselves are cl_ui's
// (LevelInk); only the words around them are cl_quick's. The views that draw it are quick_ui's (UsageView, LevelLook): they take the
// display value, and the row's indicator is wired at the end of this file.

import AgentUsageExchange
import Foundation
import ProfileCore
import quick_ui

extension HeldBack {
    /// "5-hour limit", "week", or "limit" when no window is known to be the one.
    var name: String { window == .fiveHour ? "5-hour limit" : window == .week ? "week" : "limit" }

    /// The notice for a full limit, naming the window that is full as the header shows it, and when it resets:
    /// "Main's 5-hour limit is full, resets 23:20." / "Main's week is full, resets Thu 19:00.". When no window can be
    /// named it names none: "Main's limit is full, resets 23:20." (the refusal's end), or "Main's limit is full."
    static func sentence(_ held: HeldBack?, who: String, now: Date = Date()) -> String {
        guard let h = held else { return "\(who)'s limit is full." }
        return "\(who)'s \(h.name) is full" + (h.resets.map { ", resets " + TimeWords.when($0, now: now) } ?? "") + "."
    }
}

struct QuickChatLevel: Codable, Equatable {
    var week: Double?
    var weekResets: Date?
    var fiveHour: Double?
    var fiveHourResets: Date?
    /// When Claude Code last said the account is refusing (rate_limit_event "rejected"), and until when.
    var refusedUntil: Date?
    /// When that refusal was said (nil in a levels.json from before this was kept: as old as can be).
    var refusedAt: Date?
    /// The window that carried that refusal, "5h" or "wk"; nil when it isn't known (a refusal that named none, both
    /// windows locked, or a levels.json from before this was kept). Only that window's number can say the refusal is over.
    var refusedOn: String?
    /// When Claude Code reported it.
    var at: Date?

    init() {}

    /// cl_quick's ages, by ProfileCore's rules (its Core/README): numbers count as the account's state now for 5 minutes
    /// after Claude Code gave them (fresh: they act). Older ones are only what it said last (the plan may have changed
    /// since, or another account been in use): nothing is drawn full, refused or offered elsewhere on them, and the menu
    /// shows them as they are, in colour, with when they were read, until they are old: more than 15 minutes (`greyAfter`;
    /// the background read, every 13 minutes, keeps them under it while reads work). Then the menu draws them hatched and dimmed with their age in amber (QCMenuProfile),
    /// the menu bar icon shows an amber triangle with the age (QCStatusIconState), and Settings draws its limit bars without
    /// their colours (LimitBars.greyed); a window whose reset has passed since shows no number. A full limit or a refusal
    /// whose known end is still ahead stays until then (`datedFullStays`). Nothing acts on numbers more than 5 minutes old:
    /// the 5 minutes for acting stay as they are.
    static let ages = Headline.Ages(freshFor: 5 * 60, hiddenAfter: nil, datedFullStays: true, greyAfter: 15 * 60)

    /// The numbers as ProfileCore reads them (no report time: as old as can be).
    var usage: Usage {
        Usage(fiveHour: fiveHour, fiveHourResets: fiveHourResets, weekly: week, weeklyResets: weekResets,
              fetchedAt: at ?? .distantPast, source: "claude")
    }

    /// A refusal standing on the account, as ProfileCore takes it.
    var refusal: Refusal? {
        refusedUntil.map { Refusal(until: $0, at: refusedAt ?? .distantPast, on: refusedOn == "5h" ? .fiveHour : refusedOn == "wk" ? .week : .unknown) }
    }

    /// How old the numbers are now. No report time (a levels.json from before it was kept) is as old as can be, never
    /// fresh.
    func age(_ now: Date = Date(), ages: Headline.Ages = QuickChatLevel.ages) -> Headline.Age {
        Headline.age(at ?? .distantPast, now: now, ages: ages)
    }

    /// The one display value (ProfileCore's ProfileDisplay): the numbers as they may show, how old they are (`tier`),
    /// what holds the account back (`heldBack`: while fresh any, else only one whose known end is still ahead) and the
    /// week-only rule (`hasFiveHour`). Judged by `at` and `ages`, or by the age the caller already judged (`age`).
    func display(_ now: Date = Date(), ages: Headline.Ages = QuickChatLevel.ages, age given: Headline.Age? = nil) -> ProfileDisplay {
        var answer = Headline.of(Headline.Owner(), signedIn: true, readAt: at ?? .distantPast, now: now, ages: ages)
        if let given { answer.age = given }
        return ProfileDisplay.make(answer, read: usage, sign: .ok, inUse: true, ages: ages, refusal: refusal, now: now)
    }

    /// What the chat draws and acts on: numbers it already took as the account's now (ProfileStore.shownLevel, or the
    /// answer just given), so they act however long the chat stays open.
    func current(_ now: Date = Date()) -> ProfileDisplay { display(now, age: .fresh) }

    /// What Claude Code said after an answer (rate_limit_event): "seven_day" or "five_hour", the share used as a fraction
    /// (0…1, as Claude Code 2.1.318 takes it from the API's headers; `get_usage` gives percent), refusing or not. Only
    /// the two account-wide windows say anything about the account: a per-model week (seven_day_opus,
    /// seven_day_sonnet), the overage-included week or overage refusing holds back that model or that spend, not the
    /// account (the refused answer says so itself), so it neither sets nor lifts a refusal.
    mutating func apply(type: String?, used: Double?, status: String?, resets: Date?, now: Date = Date()) {
        let pct = used.map { min(100, max(0, $0 * 100)) }
        switch type {
        case "seven_day"?: if let pct { week = pct }; if let resets { weekResets = resets }
        case "five_hour"?: if let pct { fiveHour = pct }; if let resets { fiveHourResets = resets }
        default: break
        }
        let accountWide = type == nil || type == "five_hour" || type == "seven_day"
        guard accountWide else { return }
        if status == "rejected" {
            refusedUntil = resets ?? now.addingTimeInterval(3600); refusedAt = now
            refusedOn = type == "five_hour" ? "5h" : type == "seven_day" ? "wk" : nil
        }
        else if status == "allowed" { refusedUntil = nil; refusedAt = nil; refusedOn = nil }
        at = now
    }

    /// What `get_usage` said: both windows as they are now (0…100), and whether either holds the account back. When
    /// Claude Code says the limits aren't available (`rate_limits` null: it returned no limits), nothing
    /// changes and false comes back: the last numbers stay, as old as they were (never made fresh by an empty answer).
    @discardableResult
    mutating func apply(usage u: ClaudeLimits, now: Date = Date()) -> Bool {
        guard u.available, u.fiveHour?.used != nil || u.week?.used != nil else { return false }
        // a window given is taken whole: its reset as given too (none, for a window that hasn't started), so an old reset
        // already past never hides the number it just gave
        if let w = u.fiveHour, let p = w.used { fiveHour = p; fiveHourResets = w.resets }
        else if u.noFiveHour { fiveHour = nil; fiveHourResets = nil }          // the plan has none (any more): an old one goes
        if let w = u.week, let p = w.used { week = p; weekResets = w.resets }
        let lockedIds = [("5h", u.fiveHour), ("wk", u.week)].filter { $0.1?.locked == true }.map(\.0)
        let locked = [u.fiveHour, u.week].compactMap { $0 }.filter(\.locked)
        // a lock lasts until the window that holds it resets (the later one when both do)
        if !locked.isEmpty {
            // the window that holds it, when one does; unknown when both do, or when it differs from the one a refusal
            // still standing was said on
            let was = refusedUntil.map { $0 > now } == true ? refusedOn : nil
            refusedOn = lockedIds.count == 1 && (was == nil || was == lockedIds[0]) ? lockedIds[0] : nil
            refusedUntil = max(refusedUntil ?? .distantPast, locked.compactMap(\.resets).max() ?? now.addingTimeInterval(3600))
            refusedAt = now
        } else if refusedUntil != nil, now.timeIntervalSince(refusedAt ?? .distantPast) >= Self.ages.freshFor,
                  [u.fiveHour?.used, u.week?.used].compactMap({ $0 }).allSatisfy({ $0.rounded() < 100 }),
                  // the answer must speak for the window that refused: both given, or that one among them (get_usage can
                  // give a single window, and the absent one may be the refuser)
                  (u.fiveHour?.used != nil && u.week?.used != nil)
                    || (refusedOn == "5h" && u.fiveHour?.used != nil) || (refusedOn == "wk" && u.week?.used != nil) {
            // the windows have room and nothing is locked: a refusal said before now is over (a raised plan, a reset
            // granted, or one read on another account). One said in the last minutes stays: it may come from a limit
            // get_usage doesn't show, and ends at its own time or on a rate_limit_event "allowed"
            refusedUntil = nil; refusedAt = nil; refusedOn = nil
        }
        at = now
        return true
    }

    // MARK: the numbers shared on this Mac (SharedUsage.swift)

    /// The numbers the exchange's selection holds: Claude Code's, whichever program asked it, or cl_audit's own. As old as the
    /// older of the two windows, so nothing looks newer than it was read. nil: it holds none.
    init?(_ r: UsageResult) {
        self.init()
        guard take(five: r.fiveHour, week: r.week) else { return nil }
    }

    /// Claude Code's answer to an ask cl_quick made at `since`, as the exchange has it (cl_quick's own record, or the ask's result):
    /// applied as `get_usage`'s answer is. False: there is nothing of Claude Code's that new, or these numbers are newer already.
    mutating func take(_ r: UsageResult, since: Date) -> Bool {
        func new(_ w: UsageWindow?) -> UsageWindow? {
            w.flatMap { $0.source == .claudeCode && $0.observedAt.date >= since.addingTimeInterval(-1) ? $0 : nil }
        }
        return take(five: new(r.fiveHour), week: new(r.week))
    }

    private mutating func take(five: UsageWindow?, week: UsageWindow?) -> Bool {
        func window(_ w: UsageWindow?) -> ClaudeLimits.Window? {
            w.flatMap { w in
                let used = w.usedPercent.map { min(100, max(0, $0)) }
                switch w.state {
                case .inapplicable: return nil
                case .idle: return .init(used: used ?? 0, resets: nil, locked: w.refusal != nil)
                case .active: return .init(used: used, resets: w.resetsAt?.date, locked: w.refusal != nil)
                }
            }
        }
        let f = window(five), w = window(week)
        guard let oldest = [f?.used == nil ? nil : five, w?.used == nil ? nil : week].compactMap({ $0?.observedAt.date }).min(),
              oldest.addingTimeInterval(1) >= at ?? .distantPast else { return false }
        return apply(usage: .init(available: true, fiveHour: f, week: w, noFiveHour: five?.state == .inapplicable), now: oldest)
    }

    /// The numbers to show for a seat: its `own` (what Claude Code told cl_quick) or the exchange's `selected`, picked by the
    /// rules every program there uses, so cl_audit shows the same ones. `sharedAt`: when the newest numbers cl_quick itself has
    /// there were read; own ones newer than that never went there (the account couldn't be verified, or they are on their way)
    /// and win while they are the newest. A window the selection has no word on (one that has reset since is left out there) and
    /// a refusal that named no window (it has no place there) stay as cl_quick knows them.
    static func shown(own: QuickChatLevel?, selected: UsageResult?, sharedAt: Date?, now: Date = Date()) -> QuickChatLevel? {
        guard let selected, var out = QuickChatLevel(selected), let at = out.at else { return own }
        guard let own, let ownAt = own.at else { return out }
        // (a second's room: levels.json keeps whole seconds)
        if ownAt > at, ownAt > (sharedAt ?? .distantPast).addingTimeInterval(1) { return own }
        if out.fiveHour == nil, selected.fiveHour == nil, let p = own.fiveHour {
            out.fiveHour = p; out.fiveHourResets = own.fiveHourResets
            if own.fiveHourResets.map({ $0 > now }) ?? true { out.at = min(at, ownAt) }
        }
        if out.week == nil, selected.week == nil, let p = own.week {
            out.week = p; out.weekResets = own.weekResets
            if own.weekResets.map({ $0 > now }) ?? true { out.at = min(at, ownAt) }
        }
        if out.refusedUntil == nil, own.refusedOn == nil, let until = own.refusedUntil, until > now,
           let said = own.refusedAt, at.timeIntervalSince(said) < ages.freshFor {
            out.refusedUntil = until; out.refusedAt = said
        }
        return out
    }

    /// A share's colour (never grey: the chat draws only numbers that are the account's now).
    static func color(_ p: Double?) -> QCPaint { QCShareLook.color(p) }
    static func pct(_ p: Double?) -> String { QCShareLook.pct(p) }
}

// MARK: the bar's indicator

extension QCUsageView {
    /// The indicator on an account's numbers: they show as the account's now, at the time it is drawn. Its card is QCFloat's window.
    init(level: QuickChatLevel, says: Says = .all) {
        self.init(display: { level.current() }, spoken: { QCHeaderLine.tooltip(level).replacingOccurrences(of: "\n", with: ". ") }, says: says,
                  card: QCHoverCard(show: { QCFloat.shared.show($0, above: $1, align: .trailing) }, hide: { QCFloat.shared.hide() }), marks: .app)
    }
}

extension QCUsageCard {
    /// The window whose share the row already shows, left out of the card.
    static func leftOut(_ level: QuickChatLevel, rowShowsShare: Bool) -> String? { leftOut(level.current(), rowShowsShare: rowShowsShare) }
}
