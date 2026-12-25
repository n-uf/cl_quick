// The UI module (Modules/quick_ui): the pace of a limit: the share of its window that has gone against the share of the limit used, and the
// words for it. ProfileCore's Pace had this rule for both apps and goes in the kit's next release (the numbers of agent-usage's own model
// come with their pace worked out; what cl_quick reads of a chat's own answer doesn't): the rule stays here, on the kit's verdict type,
// `SurfaceSnapshot.Pace`. Checks/menu holds the two to each other while the kit has it.

import Foundation
import ProfileCore

public enum QCPace {
    public typealias Verdict = SurfaceSnapshot.Pace

    /// A limit's window runs from one reset to the next (never the calendar's week).
    public static let fiveHourWindow: TimeInterval = 5 * 3600
    public static let weeklyWindow: TimeInterval = 7 * 86400

    /// How much of a window that ends at `resets` has gone at `now`, 0…100 (a reset passed is 100, one farther off than the window is
    /// long 0); nil with no reset, or a window or a date that gives no number.
    public static func elapsed(_ resets: Date?, _ window: TimeInterval, now: Date) -> Double? {
        guard let resets, window > 0, window.isFinite else { return nil }
        let share = 1 - resets.timeIntervalSince(now) / window
        return share.isFinite ? min(max(share, 0), 1) * 100 : nil
    }

    /// Used minus gone: over +10 points is ahead, under −10 room to spare, anything between (the edges too) on pace.
    static func verdict(used: Double, elapsed: Double) -> Verdict {
        let apart = used - elapsed
        return apart > 10 ? .ahead : apart < -10 ? .spare : .onPace
    }

    /// The pace a chip shows; nil: none, for an old number (`stale`) or none, no reset known, under 1% of the window gone, or a limit that
    /// reads as 100% used (then the time to the reset is what matters).
    static func shown(used: Double?, elapsed: Double?, stale: Bool) -> Verdict? {
        guard !stale, let used, let elapsed, elapsed >= 1, used.rounded() < 100 else { return nil }
        return verdict(used: used, elapsed: elapsed)
    }

    /// What a screen reader adds to a limit: "41% of the window gone, on pace", the pace only where the chip shows. nil with no reset known,
    /// or for an old number.
    static func spoken(used: Double?, elapsed: Double?, stale: Bool) -> String? {
        guard !stale, let elapsed else { return nil }
        let share = elapsed.isFinite ? min(max(elapsed, 0), 100) : 0
        return (["\(Int(share.rounded()))% of the window gone"] + [shown(used: used, elapsed: elapsed, stale: stale)?.words].compactMap { $0 }).joined(separator: ", ")
    }
}

extension SurfaceSnapshot.Pace {
    /// "ahead of pace", "on pace", "room to spare": cl_audit's words.
    var words: String {
        switch self {
        case .ahead: return "ahead of pace"
        case .onPace: return "on pace"
        case .spare: return "room to spare"
        }
    }

    /// The badge's colours for the pace.
    var tone: QCPaceTone { self == .ahead ? .ahead : self == .spare ? .spare : .even }
}
