// UsageCore: agent-usage's library as Swift, the few calls cl_quick makes of it and no more (AIUsage). The library
// (Vendor/AGENT_USAGE, its minimal build: Claude alone) is how cl_quick and cl_audit pick the same reading of one account and
// ask for it once, with neither needing the other: each writes what it measured in a folder of its own and may read the
// other's (UsageExchange.swift is where cl_quick does).
//
// None of these calls takes a sign-in, a token or a callback that could give one, and none of them reads the Keychain. The
// library has a call that reads usage with a sign-in; cl_quick doesn't have it here and never makes it (Checks/signin.sh
// lints that). Every call may read files, wait for a lock or start `claude`, so none may be made on the main thread.

import AgentUsage
import Foundation

enum AIUsage {
    static let vendor = "anthropic", product = "claude"
    /// Claude Code asked by an app, as the records name that source.
    static let claudeCode = "claude_code"

    // MARK: - the calls

    static var version: String { String(cString: au_version()) }

    /// The products this library knows ("anthropic/claude" alone in the minimal build).
    static func providers() -> [String] {
        let o = answer(au_providers())
        return (o["providers"] as? [[String: Any]] ?? []).compactMap { p in
            guard let v = p["vendor"] as? String, let n = p["product"] as? String else { return nil }
            return v + "/" + n
        }
    }

    /// The seat's key, from Claude's own ids of an account and its organisation (both needed); nil: they can't be ids.
    static func seatKey(account: String, organization: String) -> String? {
        call(au_v2_seat_key, ["vendor": vendor, "accountId": account, "organizationId": organization])["seatKey"] as? String
    }

    /// The seat a Claude Code folder's own record names now (`configDir` nil: the plain ~/.claude); nil when it names none it can
    /// be sure of.
    static func folderSeat(configDir: String?, home: String) -> String? {
        call(au_claude_folder_identity, ["configDir": orNull(configDir), "home": home])["seatKey"] as? String
    }
    private static func orNull(_ s: String?) -> Any { s ?? NSNull() as Any }

    /// What is known of a seat now, from the files of `owner` and `peers` alone: nothing is asked and no folder is made.
    static func peek(seat: String, owner: String, peers: [String], maxAge: TimeInterval, now: Date) -> Reading? {
        Reading(call(au_v2_peek, ["now": now.timeIntervalSince1970, "seatKey": seat, "product": product, "maxAgeSecs": maxAge,
                                  "ownerRoot": owner, "peerRoots": peers]))
    }

    /// Writes a measurement under `owner`, if the folder still names its seat right before the write.
    static func observe(_ record: [String: Any], owner: String, configDir: String?, home: String, now: Date) -> Bool {
        call(au_v2_observe, ["now": now.timeIntervalSince1970, "ownerRoot": owner, "record": record,
                             "identity": ["claudeConfigDir": orNull(configDir), "home": home]])["published"] as? Bool ?? false
    }

    /// One coordinated ask of `claude` on a folder. Of all the programs of this user that want the seat, one asks and the others
    /// wait for it and take what it found.
    struct Ask {
        var claude: String
        var configDir: String?
        var home: String
        var seat: String
        /// Numbers younger than this are enough, unless `force`.
        var maxAge: TimeInterval
        /// Ask although there are numbers (Claude's own "try again later" still holds).
        var force = false
        /// How long to wait for another program that is asking, and for `claude` itself.
        var wait: TimeInterval
        var timeout: TimeInterval
    }
    static func refresh(_ a: Ask, owner: String, peers: [String], now: Date) -> Reading? {
        Reading(call(au_v2_refresh, [
            "now": now.timeIntervalSince1970, "ownerRoot": owner, "peerRoots": peers, "maxAgeSecs": a.maxAge, "manual": a.force,
            "waitSecs": a.wait, "timeoutSecs": a.timeout, "seatKey": a.seat,
            "source": ["kind": claudeCode, "claude": a.claude, "configDir": orNull(a.configDir), "home": a.home],
        ]))
    }

    private static func call(_ function: (UnsafePointer<CChar>?) -> UnsafeMutablePointer<CChar>?, _ request: [String: Any]) -> [String: Any] {
        dispatchPrecondition(condition: .notOnQueue(.main))
        guard JSONSerialization.isValidJSONObject(request), let d = try? JSONSerialization.data(withJSONObject: request) else { return [:] }
        return answer(String(decoding: d, as: UTF8.self).withCString { function($0) })
    }

    /// The library's answer, freed; an error is an answer without what was asked for.
    private static func answer(_ text: UnsafeMutablePointer<CChar>?) -> [String: Any] {
        guard let text else { return [:] }
        defer { au_free(text) }
        return (try? JSONSerialization.jsonObject(with: Data(bytes: text, count: strlen(text)))) as? [String: Any] ?? [:]
    }

    // MARK: - what they answer

    /// The selection from every record there is, at one time (contract/v2's result, version 1): what the menu needs of it.
    struct Reading: Equatable {
        /// The plan's own two windows, "five_hour" and "weekly" (a model's own week isn't shown in cl_quick).
        struct Window: Equatable {
            enum State: String { case active, idle, inapplicable }
            var state: State
            /// 0…100; nil: not said.
            var used: Double?
            var resets: Date?
            /// Claude refuses to go past it now.
            var refused: Bool
            var observedAt: Date
            /// Who measured it: Claude Code, or a source of another program's own.
            var source = AIUsage.claudeCode
        }
        /// The latest word of one source.
        struct Check: Equatable {
            var source: String
            var outcome: String
            var checkedAt: Date
            var failureStage: String?
            /// Claude said to try again after this (already capped by the library when another program wrote it).
            var nextTryAt: Date?
            /// The deadline is the whole allowance's, not only this source's.
            var wholeQuota = false
        }
        var fiveHour: Window?
        var week: Window?
        var checks: [Check]
        /// What a refresh did ("reused", "refreshed", "deferred", "in_progress", "failed"; "not_requested" for a peek).
        var refresh: String
        /// The new evidence was written for others to read.
        var published = false
        /// The attempt couldn't be shared, or its account couldn't be shown to be the seat's ("identity_changed").
        var degraded: String?

        init(fiveHour: Window? = nil, week: Window? = nil, checks: [Check] = [], refresh: String = "not_requested") {
            self.fiveHour = fiveHour; self.week = week; self.checks = checks; self.refresh = refresh
        }

        init?(_ o: [String: Any]) {
            guard (o["resultVersion"] as? NSNumber)?.intValue == 1, let did = o["refresh"] as? String else { return nil }
            refresh = did
            published = o["published"] as? Bool ?? false
            degraded = o["degraded"] as? String
            let windows = (o["snapshot"] as? [String: Any])?["windows"] as? [[String: Any]] ?? []
            func window(_ id: String) -> Window? {
                windows.first { $0["id"] as? String == id && $0["scope"] as? String == "all" && $0["unit"] as? String == "percent" }.flatMap { w in
                    guard let state = (w["state"] as? String).flatMap(Window.State.init(rawValue:)), let at = AIUsage.date(w["observedAt"]) else { return nil }
                    let used = (w["used"] as? String).flatMap(Double.init).flatMap { $0.isFinite ? min(100, max(0, $0)) : nil }
                    return Window(state: state, used: used, resets: AIUsage.date(w["resetsAt"]), refused: w["refusal"] is String, observedAt: at,
                                  source: w["source"] as? String ?? "")
                }
            }
            fiveHour = window("five_hour")
            week = window("weekly")
            checks = (o["checks"] as? [[String: Any]] ?? []).compactMap { c in
                guard let source = c["source"] as? String, let outcome = c["outcome"] as? String, let at = AIUsage.date(c["checkedAt"]) else { return nil }
                return Check(source: source, outcome: outcome, checkedAt: at, failureStage: c["failureStage"] as? String,
                             nextTryAt: AIUsage.date(c["nextTryAt"]), wholeQuota: c["throttleScope"] as? String == "quota_domain")
            }
        }

        /// The latest word on asking Claude Code.
        var asked: Check? { checks.first { $0.source == AIUsage.claudeCode } }

        /// Until when Claude Code isn't to be asked, by Claude's own word to any of the user's programs; nil: it may be.
        func busyUntil(_ now: Date) -> Date? {
            checks.filter { $0.source == AIUsage.claudeCode || $0.wholeQuota }.compactMap(\.nextTryAt).max().flatMap { $0 > now ? $0 : nil }
        }
    }

    // MARK: - a record of cl_quick's own

    /// One meter as Claude Code said it, for `record`.
    struct Meter: Equatable {
        enum Name: String { case fiveHour = "five_hour", week = "weekly" }
        var name: Name
        var state: Reading.Window.State = .active
        /// 0…100 as said; nil: not said.
        var used: Double? = nil
        /// nil: not said (an idle or inapplicable meter has none).
        var resets: Date? = nil
        /// Claude refuses to go past it, and the word it gave for why, if any.
        var refused = false
        var reason: String? = nil
    }

    /// The words a record may give for a refusal; Claude's other words go as "other" (never passed on).
    static let refusals: Set<String> = ["limit_reached", "five_hour_limit", "weekly_limit", "out_of_credits", "spend_limit_reached", "plan_not_eligible"]

    /// What Claude Code answered at `at`, as a record (contract/v2, version 2): opaque key, numbers and times, nothing else.
    /// `outcome`: "ok" with meters, "empty" and the like without; `stage`: where a failed one failed.
    static func record(seat: String, meters: [Meter], outcome: String, stage: String? = nil, at: Date) -> [String: Any] {
        let when = text(at)
        var check: [String: Any] = ["source": claudeCode, "outcome": outcome, "checkedAt": when]
        check["failureStage"] = stage
        let windows = meters.map { m -> [String: Any] in
            var w: [String: Any] = ["id": m.name.rawValue, "scope": "all", "unit": "percent", "state": m.state.rawValue,
                                    "cadence": ["kind": "fixed", "seconds": m.name == .fiveHour ? 18_000 : 604_800],
                                    "observedAt": when, "timeBasis": "capture", "source": claudeCode]
            if m.state != .inapplicable, let said = m.used, said.isFinite, said >= 0 {
                // (rounded once, so the three always add up)
                let used = (said * 10_000).rounded() / 10_000
                w["used"] = decimal(used); w["limit"] = "100"; w["remaining"] = decimal(max(0, 100 - used))
            }
            // (null: there is none; left out: not said, or no such meter)
            if m.state == .idle { w["resetsAt"] = NSNull() } else if m.state == .active, let r = m.resets { w["resetsAt"] = text(r) }
            if m.refused { w["refusal"] = m.reason.flatMap { refusals.contains($0) ? $0 : nil } ?? "other" }
            return w
        }
        return ["schemaVersion": 2, "producerVersion": version, "vendor": vendor, "product": product, "seatKey": seat,
                "windows": windows, "credits": [Any](), "checks": [check]]
    }

    /// A share as an exact decimal text: 0.07 of a window, 7.000000000000001 as a Double, is "7".
    static func decimal(_ x: Double) -> String {
        var s = String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), x)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    // MARK: - times

    /// "2026-12-23T09:00:00.250Z", UTC to the millisecond.
    static func text(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }

    /// An instant as the records write it, with 0 to 9 digits after the second (read here to the microsecond).
    static func date(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        guard s.hasSuffix("Z"), let dot = s.firstIndex(of: "."), let whole = f.date(from: s[..<dot] + "Z"),
              let part = Double("0" + s[dot...].dropLast()) else { return nil }
        return whole.addingTimeInterval(part)
    }
}
