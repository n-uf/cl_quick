// The UI module (Modules/quick_ui): when the numbers were read, said as cl_audit says it (its StatusRecord.swift, OldNumbers): the muted
// "Updated 14:02 · 12 min ago" while they are recent, and once they are old (more than 15 minutes: the app's QuickChatLevel.ages) the
// amber "43 min old" in the header, "Numbers from 14:02 · the last read failed" under the bars and the menu bar icon's "43m".
// Words only (no view, no clock of its own: the time comes in as `now`), so the menu, the icon and their checks say them the same
// way. cl_audit's words for why a read failed (busy, no internet, the next try) are left out: cl_quick names only what it
// saw (QCReadFailure: Claude Code had no numbers, gave no answer in time, anything else) and has no timer to name
// a next try (docs/design/usage-pace-harmonize-sketch.html, S).

import Foundation

/// Why the last background read of a profile's numbers ended with no numbers, as the menu says it in plain words (never the
/// names of Claude Code's requests or answers). Kept in memory only, beside the time of the failure
/// (the app's QCMenuUsageRefresher.lastFailureWhy).
public enum QCReadFailure: Equatable {
    /// Claude Code answered, but with no numbers (its usage answer was empty or had no limits). Why it had none is not
    /// known: the words never say it was Anthropic.
    case noNumbers
    /// Claude Code gave no answer before the time ran out (the refresher gave up).
    case noAnswer
    /// Anything else: Claude Code couldn't run or reported an error (not signed in, the process failed), none was found.
    case other

    /// The tail of the amber line for old numbers, after "Numbers from 14:02 · ".
    var old: String {
        switch self {
        case .noNumbers: return "Claude Code had no new numbers"
        case .noAnswer: return "no answer from Claude Code"
        case .other: return "the last read failed"
        }
    }

    /// The muted line under "Updated 14:02 · 12 min ago" while the numbers are still recent.
    var recent: String {
        switch self {
        case .noNumbers: return "Claude Code had no new numbers"
        case .noAnswer: return "No answer from Claude Code"
        case .other: return "Last refresh failed"
        }
    }
}

public enum QCOldNumbers {
    /// A span in minutes as every age reads it: "43 min", "2 h 10 min"; from 10 hours the hours alone ("14 h"), from a day the days
    /// ("2 d"), cl_audit's.
    static func span(_ minutes: Int) -> String {
        let m = max(0, minutes)
        return m < 60 ? "\(m) min" : m < 600 ? "\(m / 60) h \(m % 60) min" : m < 1440 ? "\(m / 60) h" : "\(m / 1440) d"
    }

    /// The menu bar icon's age, at most three characters: "48m", from an hour "3h", from a day "2d" (to "99d").
    public static func tiny(_ at: Date, now: Date = Date()) -> String {
        let m = max(0, Int(now.timeIntervalSince(at) / 60))
        return m < 60 ? "\(m)m" : m < 1440 ? "\(m / 60)h" : "\(min(m / 1440, 99))d"
    }

    /// "43 min old": the header's amber age, and what VoiceOver reads for the icon.
    public static func age(_ at: Date, now: Date = Date()) -> String { span(Int(now.timeIntervalSince(at) / 60)) + " old" }

    /// "12 min ago"; under a minute "just now".
    static func ago(_ at: Date, now: Date = Date()) -> String {
        let m = Int(now.timeIntervalSince(at) / 60)
        return m < 1 ? "just now" : span(m) + " ago"
    }

    /// When the numbers were read: "14:02" today, "Sat 14:02" within 6 days, "5 Dec 14:02" before that.
    public static func time(_ at: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = Locale(identifier: "en_GB")
        f.dateFormat = calendar.isDate(at, inSameDayAs: now) ? "HH:mm" : now.timeIntervalSince(at) < 6 * 86400 ? "EEE HH:mm" : "d MMM HH:mm"
        return f.string(from: at)
    }

    /// "Updated 14:02 · 12 min ago": the muted line under the bars, always shown for numbers that are not old.
    public static func updatedAgo(_ at: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        "Updated " + time(at, now: now, calendar: calendar) + " · " + ago(at, now: now)
    }

    /// The muted line that says the last try ended with no answer, while the numbers are still recent ("Last refresh failed"
    /// when the cause isn't one of the named ones: `failedLine(_:)`).
    static let failedLine = QCReadFailure.other.recent

    /// The same for the reason the last try failed (QCReadFailure): "Claude Code had no new numbers", "No answer from Claude Code".
    public static func failedLine(_ why: QCReadFailure) -> String { why.recent }

    /// The amber line for old numbers: "Numbers from 14:02 · the last read failed" (or the reason's words, QCReadFailure:
    /// "· Claude Code had no new numbers", "· no answer from Claude Code"), "Numbers from 14:02 · reading now…", or
    /// "Numbers from 14:02" when it isn't known whether the last try failed (after a restart). `at` nil (numbers kept before their
    /// report time was): "Last known numbers".
    public static func line(from at: Date?, failed: Bool, why: QCReadFailure = .other, reading: Bool, now: Date = Date(), calendar: Calendar = .current) -> String {
        let head = at.map { "Numbers from " + time($0, now: now, calendar: calendar) } ?? "Last known numbers"
        return head + (reading ? " · " + readingTail : failed ? " · " + why.old : "")
    }

    /// What the amber line says while a read runs.
    static let readingTail = "reading now…"
}
