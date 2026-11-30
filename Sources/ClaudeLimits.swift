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
        /// A `locked_reason` is given: the window refuses.
        public var locked: Bool
        public init(used: Double?, resets: Date?, locked: Bool) { self.used = used; self.resets = resets; self.locked = locked }
    }

    /// `get_usage`'s answer: the plan's two windows (every other key is left alone).
    public struct Limits: Equatable {
        /// `rate_limits_available` (or rate limits given): false when the account has none to say.
        public var available: Bool
        public var fiveHour: Window?
        public var week: Window?
        public init(available: Bool, fiveHour: Window?, week: Window?) { self.available = available; self.fiveHour = fiveHour; self.week = week }
    }

    /// `get_usage`'s answer: `rate_limits.five_hour` and `.seven_day`, each `{utilization: 0…100, resets_at: ISO 8601,
    /// locked_reason}`.
    public static func limits(_ u: [String: Any]) -> Limits {
        let all = u["rate_limits"] as? [String: Any]
        func window(_ key: String) -> Window? {
            guard let w = (all?[key] ?? u[key]) as? [String: Any] else { return nil }
            let used = ((w["utilization"] as? NSNumber)?.doubleValue).flatMap { $0.isFinite ? min(100, max(0, $0)) : nil }
            let reason = w["locked_reason"]
            return Window(used: used, resets: (w["resets_at"] as? String).flatMap(isoDate),
                          locked: !(reason == nil || reason is NSNull || (reason as? String)?.isEmpty == true))
        }
        return Limits(available: (u["rate_limits_available"] as? Bool) ?? (all != nil), fiveHour: window("five_hour"), week: window("seven_day"))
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
