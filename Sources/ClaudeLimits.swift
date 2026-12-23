// Moved from cl_kit v26.11.9 Run/ClaudeAsk.swift (Window, Limits, limits(_:), isoDate(_:); cl_kit 26.11.10 keeps only
// what both apps use). `get_usage`'s answer as data: the kit's ask hands the response back as JSON
// (ClaudeAsk.Answer.replies["get_usage"]), and what it means is cl_quick's.

import Foundation
import Runs

extension ClaudeAsk {
    /// One usage window of `get_usage`'s answer.
    public struct Window: Equatable {
        /// 0…100 (clamped), as Claude Code gives it; nil when it doesn't.
        public var used: Double?
        public var resets: Date?
        /// `locked_reason` is a word or `true`: the window refuses.
        public var locked: Bool
        /// That reason's own word ("weekly_limit"), when it is one.
        public var reason: String?
        public init(used: Double?, resets: Date?, locked: Bool, reason: String? = nil) {
            self.used = used; self.resets = resets; self.locked = locked; self.reason = reason
        }
    }

    /// `get_usage`'s answer: the plan's two windows (every other key is left alone).
    public struct Limits: Equatable {
        /// False only when Claude Code says the account has none to say (`rate_limits_available` false). Not said, an answer without limits
        /// is just an empty one.
        public var available: Bool
        public var fiveHour: Window?
        public var week: Window?
        /// The plan has no 5-hour limit at all: `rate_limits.limits` lists the plan's limits and no session among them. (One that is
        /// only not given isn't known to be missing.)
        public var noFiveHour: Bool
        public init(available: Bool, fiveHour: Window?, week: Window?, noFiveHour: Bool = false) {
            self.available = available; self.fiveHour = fiveHour; self.week = week; self.noFiveHour = noFiveHour
        }
    }

    /// `get_usage`'s answer: `rate_limits.five_hour` and `.seven_day`, each `{utilization: 0…100, resets_at: ISO 8601,
    /// locked_reason}`. A 5-hour window that isn't given while `rate_limits.limits` lists a session has not started: 0%, no reset
    /// (agent-usage reads the same answer the same way: Checks/menu compares the two).
    public static func limits(_ u: [String: Any]) -> Limits {
        let all = u["rate_limits"] as? [String: Any]
        func window(_ key: String) -> Window? {
            guard let w = (all?[key] ?? u[key]) as? [String: Any] else { return nil }
            let used = ((w["utilization"] as? NSNumber)?.doubleValue).flatMap { $0.isFinite ? min(100, max(0, $0)) : nil }
            // a word (not a blank one) or `true` locks; null, `false` and anything else don't
            let reason = (w["locked_reason"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let locked = reason?.isEmpty == false || flag(w["locked_reason"]) == true
            return Window(used: used, resets: (w["resets_at"] as? String).flatMap(isoDate), locked: locked, reason: locked ? reason : nil)
        }
        var fiveHour = window("five_hour")
        let week = window("seven_day")
        let listed = all?["limits"] as? [[String: Any]] ?? []
        let session = listed.contains { $0["kind"] as? String == "session" || $0["group"] as? String == "session" }
        if fiveHour?.used == nil, week?.used != nil, session { fiveHour = Window(used: 0, resets: nil, locked: fiveHour?.locked ?? false, reason: fiveHour?.reason) }
        return Limits(available: flag(u["rate_limits_available"]) ?? true, fiveHour: fiveHour, week: week,
                      noFiveHour: fiveHour == nil && !listed.isEmpty && !session)
    }

    /// A JSON `true` or `false`; nil for anything else (a number isn't one).
    private static func flag(_ v: Any?) -> Bool? {
        guard let n = v as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
        return n.boolValue
    }

    /// The limits in the ask's reply to `get_usage` (`ClaudeAsk.Answer.replies["get_usage"]`): nil when there is no reply, it
    /// is an error (the kit's "too large" for a reply over `replyMax` among them), or its response isn't a JSON object.
    public static func limits(reply: Reply?) -> Limits? {
        guard case .response(let data)? = reply else { return nil }
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]).map { limits($0) }
    }

    /// "2026-11-12T18:00:00Z", with or without fractional seconds (any number of digits, dropped) or an offset.
    public static func isoDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        guard let dot = s.firstIndex(of: "."), s[s.index(after: dot)...].first?.isNumber == true else { return nil }
        var end = s.index(after: dot)
        while end < s.endIndex, s[end].isNumber { end = s.index(after: end) }
        return f.date(from: String(s[..<dot]) + String(s[end...]))
    }
}
