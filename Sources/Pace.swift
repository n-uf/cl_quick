// QCPace: how far through its window a limit is, and whether the share used is ahead of that. Pure values and functions
// (no view, no clock of its own: the time comes in as `now`), so the usage menu and its checks work them out the same way.
//
// This mirrors cl_audit's StatusFace.elapsed (Sources/StatusFace.swift) and its pace words (PanelDesigns.swift, PaceChip):
// the same windows, the same clamp, the same ±10 point thresholds and the same three words. It is meant to move into
// cl_kit's ProfileCore later, so both apps share one copy; until then the two stay identical by hand.

import Foundation

enum QCPace {
    /// The five-hour and weekly windows: a limit's window runs from one reset to the next (never the calendar's week).
    static let fiveHourWindow: TimeInterval = 5 * 3600
    static let weeklyWindow: TimeInterval = 7 * 86400

    /// The window of a usage row by its id ("5h" or "wk").
    static func window(row id: String) -> TimeInterval { id == "5h" ? fiveHourWindow : weeklyWindow }

    /// How much of a window ending at `resets` has gone at `now`, 0–100 (clamped); nil with no reset time.
    static func elapsed(_ resets: Date?, _ window: TimeInterval, now: Date) -> Double? {
        guard let resets, window > 0 else { return nil }
        return min(max(1 - resets.timeIntervalSince(now) / window, 0), 1) * 100
    }

    /// The share used against the share of the window gone: more than this many points over is ahead, as many under room to spare.
    static let margin = 10.0

    enum Verdict: Equatable {
        case ahead, onPace, roomToSpare

        /// cl_audit's words.
        var words: String {
            switch self {
            case .ahead: return "ahead of pace"
            case .onPace: return "on pace"
            case .roomToSpare: return "room to spare"
            }
        }
    }

    /// Used minus gone: above +10 points is ahead of pace, below −10 room to spare, otherwise (exactly ±10 too) on pace.
    static func verdict(used: Double, elapsed: Double) -> Verdict {
        let d = used - elapsed
        return d > margin ? .ahead : d < -margin ? .roomToSpare : .onPace
    }

    /// The window has to have run this much (percent) before a pace is said: a window just begun says nothing.
    static let sayingFrom = 1.0

    /// Whether a pace can be said at all: a number that is still fresh, a window known to have begun.
    static func says(used: Double?, elapsed: Double?, stale: Bool) -> Bool {
        guard !stale, used != nil, let elapsed else { return false }
        return elapsed >= sayingFrom
    }

    /// The pace the menu's chip shows right after the limit's name, in every state (ahead of pace, on pace, room to spare): nil
    /// for a window not yet 1% gone, no reset time, an old number, and at 100% used (the time to the reset is what matters then).
    static func shown(used: Double?, elapsed: Double?, stale: Bool) -> Verdict? {
        guard says(used: used, elapsed: elapsed, stale: stale), let used, let elapsed, used.rounded() < 100 else { return nil }
        return verdict(used: used, elapsed: elapsed)
    }

    /// What VoiceOver adds to a row: "41% of the window gone, on pace" (all three words, the pace only where the badge shows it:
    /// not under 1% gone, not at 100% used); the share of the window alone ("0% of the window gone", or "70% of the
    /// window gone" at 100% used) otherwise; nothing without a reset time or for an old number. The share is rounded to the nearest
    /// whole percent, as cl_audit's TimeGoneWords.gone does (the same words in both apps).
    static func spoken(used: Double?, elapsed: Double?, stale: Bool) -> String? {
        guard !stale, let elapsed else { return nil }
        let gone = "\(Int(elapsed.rounded()))% of the window gone"
        guard let pace = shown(used: used, elapsed: elapsed, stale: stale) else { return gone }
        return gone + ", " + pace.words
    }
}
