// The readings this Mac's usage programs share (Sources/SharedUsage.swift, over cl_kit's AgentUsageExchange), as the menu, the icon, the
// background read and a chat use them, and Remove cl_quick data… (Sources/Files.swift, DataRemoval). Called by Checks/menu/main.swift, with
// its `check` and `spin`. Sample accounts at example.com, made-up ids, the stand-in `claude`, and folders under the throwaway home:
// "cl_audit" here is an exchange of this file's on a folder of its own, as cl_audit has one. The library's own locks are in the checks'
// temporary folder (Checks/home.sh). The notices between programs go under a name of these checks' own: no running app hears one.

import AgentUsageExchange
import AppKit
import ClaudeAuth
import ClaudeHooks
import Foundation
import ProfileCore
import Runs
@testable import quick_ui

/// The notices' name in this run.
private let notices = "test." + UUID().uuidString.lowercased()

private func url(_ path: String) -> URL { URL(fileURLWithPath: path, isDirectory: true) }

/// Runs `body` to its end and waits, the main thread too (nothing in the exchange needs it); nil: it threw.
private func wait<T>(_ body: @escaping () async throws -> T) -> T? {
    var out: T?
    let done = DispatchSemaphore(value: 0)
    Task.detached { out = try? await body(); done.signal() }
    done.wait()
    return out
}

/// Runs `body` off the main thread and waits (`settle` may not be called on it).
private func off<T>(_ body: @escaping () -> T) -> T {
    var out: T?
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.global().async { out = body(); done.signal() }
    done.wait()
    return out!
}

/// `check`, where a parameter has its name.
private func menuCheck(_ name: String, _ ok: Bool, _ detail: String) { check(name, ok, detail) }

private let files = FileManager.default
private let homeFolder = NSHomeDirectory()

/// A place of its own for one check: cl_quick's folder, the other program's, and the stand-in's settings.
private final class Bench {
    let base: String, owner: String, audit: String
    let exchange: SharedUsage
    /// How often cl_quick wrote a reading (the kit tells the others at each).
    private(set) var told = 0
    /// The stand-in's settings lie above the folder it runs in: the library runs it in the temporary folder.
    static let conf = NSTemporaryDirectory() + "stub.conf"
    var args: String { base + "/args" }

    /// `clock`: what the library's looks and writes ask for the time (a Gate holds them there).
    init(_ name: String, clock: @escaping @Sendable () -> Date = { Date() }) {
        base = homeFolder + "/exchange/" + name; owner = base + "/Application Support/cl_quick"; audit = base + "/Application Support/usage-n-uf"
        try? files.removeItem(atPath: base)
        try? files.createDirectory(atPath: base + "/Application Support", withIntermediateDirectories: true)
        exchange = SharedUsage(.init(owner: url(owner), peers: [url(audit), url(base + "/tmp/n-uf-au/v2/cli")], notificationPrefix: notices, clock: clock))
        exchange.wrote = { [weak self] in self?.told += 1 }
        stub("")
    }
    /// The other program: cl_quick's folder is one of its peers.
    func other() -> SharedUsage { SharedUsage(.init(owner: url(audit), peers: [url(owner)], notificationPrefix: notices)) }
    func stub(_ settings: String) { try? "mode=ok\nargs=\(args)\n\(settings)".write(toFile: Self.conf, atomically: true, encoding: .utf8) }

    /// How often the stand-in was asked for the limits.
    var asks: Int { ((try? String(contentsOfFile: args + ".ctl", encoding: .utf8)) ?? "").components(separatedBy: "CTRL get_usage").count - 1 }

    func refresher() -> QCMenuUsageRefresher {
        let r = QCMenuUsageRefresher()
        r.exchange = exchange
        r.findClaude = { $0(stubPath) }
        // (an ask cl_quick makes alone reads the same settings)
        r.workFolder = { _ in NSTemporaryDirectory() + "alone" }
        return r
    }

    func record(_ root: String, _ seat: SeatKey) -> [String: Any]? {
        files.contents(atPath: root + "/readings/v2/claude/" + seat.rawValue + ".json").flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    }

    /// cl_audit wrote a reading of its own (its direct source dates the numbers itself) at `at`.
    func auditWrote(_ p: Profile, seat: SeatKey, week: Double, five: Double? = nil, at: Date, check: SourceCheck? = nil) {
        var meters = [ClaudeMeter(.weekly, usedPercent: week, resetsAt: at.addingTimeInterval(3 * 86400))]
        if let five { meters.append(.init(.fiveHour, usedPercent: five, resetsAt: at.addingTimeInterval(4 * 3600))) }
        var r = UsageRecord.claude(seat, meters: meters, source: .subscriptionAPI, timeBasis: .source, at: at)!
        if let check { r.checks = [check] }
        let theirs = UsageExchange(.init(owner: url(audit), notificationPrefix: notices)), folder = ClaudeFolder.auth(p.path)
        let done = wait { [r] () -> PublishOutcome in
            let b = try await theirs.bracket(folder)
            guard case .proven(let proof) = try await theirs.verify(b, said: .init(email: b.before?.email, organizationName: b.before?.organizationName, origin: .process), others: [])
            else { return .refused(.notProven) }
            return try await theirs.publish(r, verifiedBy: proof)
        }
        if done != .published { menuCheck("exchange: (the sample record of cl_audit's was written)", false, "\(String(describing: done))") }
    }

    func look(_ store: ProfileStore) {
        exchange.look(store)
        let done = off { self.exchange.settle(5) }
        spin(0.05)
        if !done { check("exchange: a look ends", false) }
    }
    func run(_ r: QCMenuUsageRefresher, _ store: ProfileStore, now: Date = Date()) {
        r.refresh(store: store, now: now)
        spin(until: { store.profiles.allSatisfy { !r.reading($0.id) } }, max: 20)
        spin(0.05)
    }
}

/// Holds whoever passes while it is shut (30 s at most), so that something can happen in the middle of a look or before a write's turn.
private final class Gate: @unchecked Sendable {
    private let state = NSCondition()
    private var shut = false, inside = 0
    var time: @Sendable () -> Date { { [self] in pass(); return Date() } }
    /// Somebody is held now.
    var holds: Bool { state.lock(); defer { state.unlock() }; return inside > 0 }
    func close() { state.lock(); shut = true; state.unlock() }
    func open() { state.lock(); shut = false; state.broadcast(); state.unlock() }
    private func pass() {
        state.lock(); defer { state.unlock() }
        let end = Date().addingTimeInterval(30)
        inside += 1
        while shut, state.wait(until: end) {}
        inside -= 1
    }
}

private let stubPath = ProcessInfo.processInfo.environment["QC_STUB_PATH"] ?? ""

private struct Sample {
    var email: String, org: String, account: String, organization: String
    var json: String { #"{"oauthAccount":{"emailAddress":"\#(email)","accountUuid":"\#(account)","organizationUuid":"\#(organization)","organizationName":"\#(org)"},"projects":{}}"# }
    var record: SignedInAccount { .init(accountID: account, email: email, organizationID: organization, organizationName: org, origin: .record) }
    var word: SignedInAccount { .init(email: email, organizationName: org, origin: .process) }
    var seat: SeatKey { seatKey(account, organization)! }
}
/// The library, asked with folders of nobody's.
private let library = UsageExchange(.init(owner: url(homeFolder + "/exchange/none"), notificationPrefix: notices))
private func seatKey(_ account: String, _ organization: String) -> SeatKey? {
    wait { try await library.seatKey(for: .account(vendor: "anthropic", id: account, organization: organization)) }
}
private let ann = Sample(email: "ann@example.com", org: "Ann's Organization", account: "acct-ann", organization: "org-ann")
private let ben = Sample(email: "ben@example.com", org: "Ben's Organization", account: "acct-ben", organization: "org-ben")

private var signIns = 0.0
/// Signs a sample folder in to an account (each sign-in with a time of its own, so the next look reads it).
private func signIn(_ folder: String, _ s: Sample) {
    try? files.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try? s.json.write(toFile: folder + "/.claude.json", atomically: true, encoding: .utf8)
    signIns += 1
    try? files.setAttributes([.modificationDate: Date().addingTimeInterval(signIns)], ofItemAtPath: folder + "/.claude.json")
}
private func profile(_ id: String, _ s: Sample) -> Profile {
    let folder = homeFolder + "/.claude-" + id
    signIn(folder, s)
    return Profile(id: id, name: id.capitalized, folder: folder, accounts: [KnownAccount(key: AccountKey(s.record)!, email: s.email)])
}
private func block(_ p: Profile, _ r: QCMenuUsageRefresher, _ store: ProfileStore, now: Date = Date()) -> QCMenuProfile {
    let i = QCStatusMenu.info(p, store), f = r.failure(of: p, store: store)
    return QCMenuProfile.make(profile: p, level: i.level, address: i.address, problem: i.problem, reading: r.reading(p.id), failedAt: f?.at, why: f?.why ?? .other, now: now)
}
/// Every file and folder under a path, for "nothing was written there".
private func tree(_ path: String) -> [String] { (files.enumerator(atPath: path)?.allObjects as? [String] ?? []).sorted() }

func exchangeChecks(_ store: ProfileStore, identity: String) {
    let before = store.profiles
    defer { store.save(before); try? files.removeItem(atPath: Bench.conf) }
    try? files.createDirectory(atPath: NSTemporaryDirectory() + "alone", withIntermediateDirectories: true)

    facade()
    bracket(identity)
    selection()
    threeMinutes(store)
    ownAnswer(store)
    parity(store)
    oneAsk(store)
    busy(store)
    switches(store)
    chat(store)
    alone(store)
    rollback(store)
    disabled(store)
    late(store)
    lateChat(store)
    removal(store)
}

// ── the library's calls ────────────────────────────────────────────────────────────────────────────────
private func facade() {
    let provider = wait { try await library.providers() }
    check("library: its version is the pinned one, and it knows Claude alone", UsageExchange.libraryVersion == "0.3.0" && provider?.map { $0.vendor + "/" + $0.product.rawValue } == ["anthropic/claude"],
          "\(UsageExchange.libraryVersion) \(String(describing: provider))")
    check("library: the contract's own sample ids give the contract's key", seatKey("acct-example", "org-personal")?.rawValue == "anthropic/s-9de432187002a1d3")
    check("library: no key without an organisation", seatKey("acct-example", "") == nil)
    let none = wait { try await library.seat(of: ClaudeFolder.auth(homeFolder + "/.claude-none")) }
    check("library: a folder with no record has no seat, and none is made", none?.seatKey == nil && none?.problem == .noRecord && !files.fileExists(atPath: homeFolder + "/.claude-none"))
    let app = SharedUsage.shared.configuration
    check("library: the app writes in its own folder and only reads cl_audit's and the command's (that one in the system's temporary folder)",
          app.owner == Files.folder && app.peers.map(\.path) == [homeFolder + "/Library/Application Support/usage-n-uf", (NSTemporaryDirectory() as NSString).standardizingPath + "/n-uf-au/v2/cli"]
          && app.home == homeFolder && app.notificationPrefix == "local.n-uf" && app.isReadOnly, "\(app)")
}

// ── whose numbers they are: the contract's own cases (Checks/menu/identity.json is agent-usage's contract/v2/fixtures/identity.json), each
// with real folders: the record as the process started, its word, the record as it answered, and the other folders of the Mac ──
private func bracket(_ path: String) {
    let all = files.contents(atPath: path).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    let cases = all?["bracket"] as? [[String: Any]] ?? []
    check("bracket: the contract's cases are there", cases.count >= 8, "\(cases.count)")
    let root = homeFolder + "/exchange/bracket"
    defer { try? files.removeItem(atPath: root) }
    /// A folder whose record is `o`'s (nil: it has none).
    func folder(_ name: String, _ o: Any?) -> AuthFolder {
        let f = root + "/" + name
        try? files.createDirectory(atPath: f, withIntermediateDirectories: true)
        try? files.removeItem(atPath: f + "/.claude.json")
        if let o = o as? [String: Any], let d = try? JSONSerialization.data(withJSONObject: o) { try? d.write(to: URL(fileURLWithPath: f + "/.claude.json")) }
        signIns += 1
        try? files.setAttributes([.modificationDate: Date().addingTimeInterval(signIns)], ofItemAtPath: f + "/.claude.json")
        return ClaudeFolder.auth(f)
    }
    func verdict(_ pre: Any?, word: SignedInAccount?, _ post: Any?, others: [Any] = []) -> BracketVerdict? {
        let own = folder("own", pre)
        guard let b = wait({ try await library.bracket(own) }) else { return nil }
        _ = folder("own", post)
        let rest = others.enumerated().map { folder("other-\($0.offset)", $0.element) }
        return wait { try await library.verify(b, said: word, others: rest) }
    }
    func seat(_ v: BracketVerdict?) -> String? { if case .proven(let p)? = v { return p.seat.rawValue }; return nil }
    for c in cases {
        let v = verdict(c["pre"], word: SignedInAccount.process(c["process"] as? [String: Any]), c["post"], others: c["others"] as? [Any] ?? [])
        let want = c["seatKey"] as? String
        check("bracket: \(c["name"] as? String ?? "?"): \(want == nil ? "nobody's" : "its seat")", v != nil && seat(v) == want, "\(String(describing: v)) for \(want ?? "none")")
    }
    let annJSON = try? JSONSerialization.jsonObject(with: Data(ann.json.utf8))
    check("bracket: a record passed off as the process's word proves nothing", verdict(annJSON, word: ann.record, annJSON) == .refused(.notKnown))
    // whether an ask could prove it is known beforehand
    var twin = ann; twin.organization = "org-twin"
    let sample = SharedUsage(library.configuration)
    func tells(_ record: Any?, _ others: [Sample] = []) -> Bool? {
        let own = folder("own", record), rest = others.enumerated().map { folder("other-\($0.offset)", try? JSONSerialization.jsonObject(with: Data($0.element.json.utf8))) }
        return wait { await sample.canTell(own.path, others: rest) }
    }
    check("bracket: whether an ask could prove it is known beforehand", tells(annJSON, [ben, ann]) == true && tells(annJSON, [twin]) == false
          && tells(["oauthAccount": ["accountUuid": "a", "emailAddress": ann.email, "organizationUuid": "o"]]) == false && tells(nil) == false)
}

/// What the library would answer with these windows and checks, as cl_quick gets it.
private func result(windows: [[String: Any]], checks: [SourceCheck] = []) -> UsageResult {
    func json<T: Encodable>(_ v: T) -> Any { (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(v))) ?? NSNull() }
    let o: [String: Any] = ["resultVersion": 1, "product": "claude", "asOf": UTCInstant(Date())!.text, "refresh": "not_requested", "checks": json(checks),
                            "snapshot": ["credits": [Any](), "windows": windows.map { $0.merging(["ageSeconds": 0, "freshness": "fresh"]) { $1 } }]]
    return try! JSONDecoder().decode(UsageResult.self, from: JSONSerialization.data(withJSONObject: o))
}
private func json(_ w: UsageWindow) -> [String: Any] { (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(w))) as? [String: Any] ?? [:] }

// ── which numbers show ─────────────────────────────────────────────────────────────────────────────────
private func selection() {
    let t = Date()
    func at(_ ago: TimeInterval) -> Date { t.addingTimeInterval(-ago) }
    typealias Shown = (used: Double?, at: Date, resets: Date?, state: UsageWindow.State, refused: Bool)
    func window(_ used: Double?, ago: TimeInterval, resets: TimeInterval? = 3600, _ state: UsageWindow.State = .active, refused: Bool = false) -> Shown {
        (used, at(ago), resets.map { t.addingTimeInterval($0) }, state, refused)
    }
    func reading(fiveHour: Shown? = nil, week: Shown? = nil, checks: [SourceCheck] = []) -> UsageResult {
        func one(_ limit: ClaudeMeter.Limit, _ w: Shown?) -> [String: Any]? {
            w.flatMap { ClaudeMeter(limit, state: $0.state, usedPercent: $0.used, resetsAt: $0.resets, refusal: $0.refused ? .other : nil)
                .window(observedAt: UTCInstant($0.at)!, timeBasis: .capture, source: .claudeCode) }.map(json)
        }
        return result(windows: [one(.fiveHour, fiveHour), one(.weekly, week)].compactMap { $0 }, checks: checks)
    }
    func near(_ a: Date?, _ b: Date) -> Bool { a.map { abs($0.timeIntervalSince(b)) < 0.001 } ?? false }
    func own(five: Double?, week: Double?, ago: TimeInterval, fiveIn: TimeInterval = 3600) -> QuickChatLevel {
        var l = QuickChatLevel()
        l.fiveHour = five; l.fiveHourResets = five == nil ? nil : t.addingTimeInterval(fiveIn); l.week = week; l.weekResets = week == nil ? nil : t.addingTimeInterval(86400); l.at = at(ago)
        return l
    }
    let theirs = reading(fiveHour: window(20, ago: 180), week: window(62, ago: 180))
    check("shown: with nothing shared, cl_quick's own numbers as they are", QuickChatLevel.shown(own: own(five: 1, week: 2, ago: 9), selected: nil, sharedAt: nil, now: t) == own(five: 1, week: 2, ago: 9)
          && QuickChatLevel.shown(own: nil, selected: nil, sharedAt: nil) == nil)
    let s = QuickChatLevel.shown(own: own(five: 10, week: 54, ago: 7200), selected: theirs, sharedAt: at(7200), now: t)
    check("shown: another program's newer numbers win, with their own time", s?.week == 62 && s?.fiveHour == 20 && near(s?.at, at(180)), "\(String(describing: s))")
    check("shown: numbers of cl_quick's own that went nowhere (an account not proven) win while they are the newest",
          QuickChatLevel.shown(own: own(five: 30, week: 65, ago: 60), selected: theirs, sharedAt: nil, now: t)?.week == 65
          && QuickChatLevel.shown(own: own(five: 30, week: 65, ago: 600), selected: theirs, sharedAt: nil, now: t)?.week == 62)
    check("shown: numbers it did share don't outvote the pick made from them (the same one cl_audit makes)",
          QuickChatLevel.shown(own: own(five: 18, week: 60, ago: 60), selected: theirs, sharedAt: at(60), now: t)?.week == 62)
    let weekOnly = reading(week: window(62, ago: 180))
    let past = QuickChatLevel.shown(own: own(five: 30, week: 54, ago: 7200, fiveIn: -60), selected: weekOnly, sharedAt: at(7200), now: t)
    check("shown: a 5-hour window that has reset since keeps its row ('–'), and makes nothing older", past?.fiveHour == 30 && near(past?.at, at(180)) && past?.display(t).number("5h") == nil && past?.display(t).hasFiveHour == true)
    let none = QuickChatLevel.shown(own: own(five: 30, week: 54, ago: 7200), selected: reading(fiveHour: window(nil, ago: 180, resets: nil, .inapplicable), week: window(62, ago: 180)), sharedAt: at(7200), now: t)
    check("shown: a plan that has no 5-hour limit any more takes the old number away", none?.fiveHour == nil && none?.week == 62)
    let idle = QuickChatLevel(reading(fiveHour: window(nil, ago: 20, resets: nil, .idle), week: window(62, ago: 180)))
    check("shown: a 5-hour window not started yet is 0% with no reset; the pair is as old as its older window", idle?.fiveHour == 0 && idle?.fiveHourResets == nil && near(idle?.at, at(180)))
    let full = QuickChatLevel(reading(fiveHour: window(12, ago: 20), week: window(100, ago: 20, refused: true)))
    check("shown: a refusal holds the account back until that window's reset", full?.refusedOn == "wk" && near(full?.refusedUntil, t.addingTimeInterval(3600)) && full?.display(t).heldBack?.window == .week)
    var said = own(five: 30, week: 40, ago: 30); said.refusedUntil = t.addingTimeInterval(600); said.refusedAt = at(30)
    check("shown: a refusal that named no window (it has no place there) stands beside newer numbers", QuickChatLevel.shown(own: said, selected: reading(week: window(41, ago: 5)), sharedAt: at(30), now: t)?.refusedUntil == said.refusedUntil)
    check("shown: nothing to show from checks alone", QuickChatLevel(reading(checks: [.init(source: .claudeCode, outcome: .empty, checkedAt: UTCInstant(t)!)])) == nil)
}

// ── the example this is for: cl_audit read 62% three minutes ago; Claude Code answers cl_quick with nothing ─────────────────────
private func threeMinutes(_ store: ProfileStore) {
    let b = Bench("three-minutes"), p = profile("three", ann), seat = ann.seat
    store.save([p])
    // cl_quick alone: old numbers of its own, and Claude Code gives none
    var old = QuickChatLevel(); old.week = 54; old.weekResets = Date().addingTimeInterval(3 * 86400); old.at = Date().addingTimeInterval(-126 * 60)
    store.record("three", account: ann.record, old)
    b.stub("usage=null\n")
    let r = b.refresher()
    b.run(r, store)
    check("three minutes: with nothing to share Claude Code is asked, and has no numbers", b.asks == 1 && r.lastFailureWhy("three") == .noNumbers && store.level(of: p)?.week == 54, "\(b.asks)")
    let mine = b.record(b.owner, seat)
    check("three minutes: the empty answer is on record, with no numbers", (mine?["windows"] as? [Any])?.isEmpty == true && ((mine?["checks"] as? [[String: Any]])?.first?["outcome"] as? String) == "empty", "\(String(describing: mine))")
    // cl_audit read the account three minutes ago (its file comes to light now)
    let read = Date().addingTimeInterval(-180)
    b.auditWrote(p, seat: seat, week: 62, at: read)
    b.look(store)
    let l = store.level(of: p)
    check("three minutes: the 62% used (38% left) cl_audit read shows, three minutes old", l?.week == 62 && l?.at.map { abs($0.timeIntervalSince(read)) < 0.01 } == true, "\(String(describing: l))")
    let m = block(p, r, store)
    check("three minutes: the menu says the number, its age, and that Claude Code had none", m.rows.last?.share == "62%" && !m.old && m.updated?.hasSuffix("· 3 min ago") == true && m.failedLine == "Claude Code had no new numbers", "\(m.lines)")
    let icon = QCStatusIconState.make(name: "Three", level: l, signedIn: true)
    check("three minutes: the icon fills to the same number", icon.p == 62 && !icon.old, icon.spoken)
    // the menu opened again and again, the throttle long over: nobody asks Claude Code a second time
    for later in [0, 200, 400, 1000] as [TimeInterval] { b.run(r, store, now: Date().addingTimeInterval(later / 1000)) }
    check("three minutes: the menu needs nothing more, and asks nothing", !r.needs(p, store: store, now: Date().addingTimeInterval(60)) && b.asks == 1, "\(b.asks)")
    // cl_quick started again: what it knew only in memory is on record
    let fresh = b.refresher()
    check("three minutes: after a restart too", fresh.lastFailure("three") == nil && fresh.failure(of: p, store: store)?.why == .noNumbers && block(p, fresh, store).failedLine == "Claude Code had no new numbers")
    // the notice was missed and nothing looked yet: the look before the ask finds it
    store.share("three", nil)
    var started = 0
    fresh.onStart = { _ in started += 1 }
    check("three minutes: (a refresher that hasn't looked thinks it needs numbers)", fresh.needs(p, store: store))
    b.run(fresh, store)
    check("three minutes: a missed notice costs nothing: the files are looked at before Claude Code is asked", started == 0 && b.asks == 1 && store.level(of: p)?.week == 62 && fresh.lastFailure("three") == nil, "\(started) \(b.asks)")
    // the chat acts on what Claude Code told cl_quick itself
    check("three minutes: what the chat acts on is not another program's (a full plan there could spend an API key's money)", store.shownLevel(of: p) == nil && store.pickerLevel(of: p)?.week == 62)
    check("three minutes: cl_audit's number is never written as cl_quick's own", (b.record(b.owner, seat)?["windows"] as? [Any])?.isEmpty == true && store.ownLevel(of: p)?.week == 54)
    // the running app hears of a reading as another program writes it, with no look asked for
    b.exchange.follow(store)
    b.auditWrote(p, seat: seat, week: 63, at: read.addingTimeInterval(1))
    spin(until: { store.level(of: p)?.week == 63 }, max: 5)
    check("three minutes: a reading cl_audit writes later shows by itself", store.level(of: p)?.week == 63, "\(String(describing: store.level(of: p)))")
    // thirteen minutes on it is old for the background read too (1 s past the reading at read + 1, so UTCInstant rounding cannot fall short)
    check("three minutes: the background read counts from cl_audit's reading", !fresh.backgroundDue(p, store: store, now: read.addingTimeInterval(12 * 60)) && fresh.backgroundDue(p, store: store, now: read.addingTimeInterval(13 * 60 + 2)))
}

// ── cl_quick's own answer: where it goes and what is in it ─────────────────────────────────────────────────────
private func ownAnswer(_ store: ProfileStore) {
    let b = Bench("own"), p = profile("own", ann), seat = ann.seat
    store.save([p])
    let r = b.refresher()
    b.run(r, store)
    check("own: with no cl_audit on the Mac the numbers come as ever (5-hour 44%, week 12%)", b.asks == 1 && store.ownLevel(of: p)?.fiveHour == 44 && store.level(of: p)?.week == 12 && r.lastFailure("own") == nil, "\(String(describing: store.level(of: p)))")
    check("own: nothing of cl_audit's is made", !files.fileExists(atPath: b.audit) && !files.fileExists(atPath: b.base + "/tmp"))
    check("own: the block says nothing about another program", !block(p, r, store).lines.joined().lowercased().contains("audit"))
    check("own: the others are told once", b.told == 1, "\(b.told)")
    let path = b.owner + "/readings/v2/claude/" + seat.rawValue + ".json"
    func mode(_ p: String) -> Int { ((try? files.attributesOfItem(atPath: p))?[.posixPermissions] as? NSNumber)?.intValue ?? 0 }
    check("own: one file, under the seat's opaque key, for this user alone", tree(b.owner + "/readings").filter { $0.hasSuffix(".json") } == ["v2/claude/" + seat.rawValue + ".json"] && mode(path) == 0o600
          && ["/readings", "/readings/v2", "/readings/v2/claude", "/readings/v2/claude/anthropic"].allSatisfy { mode(b.owner + $0) == 0o700 }, "\(tree(b.owner))")
    let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    check("own: no address, name, id or path in it", !text.isEmpty && ![ann.email, "example", "Ann", "Organization", ann.account, ann.organization, "claude-own", homeFolder, "Users", NSUserName()].contains { text.contains($0) }, text)
    let windows = b.record(b.owner, seat)?["windows"] as? [[String: Any]] ?? []
    func cadence(_ id: String) -> [String: Any]? { windows.first { $0["id"] as? String == id }?["cadence"] as? [String: Any] }
    check("own: the windows are fixed ones of 5 hours and 7 days", cadence("five_hour")?["kind"] as? String == "fixed" && cadence("five_hour")?["seconds"] as? Int == 18000 && cadence("weekly")?["kind"] as? String == "fixed" && cadence("weekly")?["seconds"] as? Int == 604800)
    // cl_audit's side: the same file, the same rules
    let audit = b.other()
    audit.look(store); _ = off { audit.settle(5) }; spin(0.05)
    check("own: a program that reads cl_quick's folder shows the same numbers, and writes nothing by looking", store.sharedReading(of: p)?.reading.week?.usedPercent == 12 && !files.fileExists(atPath: b.audit))
    // a place that can't be written to (a file is in the folder's place): the read still works, by itself
    let c = Bench("own-unwritable"), q = profile("unwritable", ben)
    store.save([q])
    try? "x".write(toFile: c.owner, atomically: true, encoding: .utf8)
    let s = c.refresher()
    c.run(s, store)
    check("own: a record that can't be written costs no numbers and no second ask", c.asks == 1 && store.level(of: q)?.week == 12 && s.lastFailure("unwritable") == nil && c.told == 0, "\(c.asks) \(String(describing: store.level(of: q)))")
}

// ── a chat's answer and the library read Claude Code's reply the same way ─────────────────────────────────────────
private func parity(_ store: ProfileStore) {
    let p = profile("parity", ann), seat = ann.seat
    store.save([p])
    let r1 = #""resets_at":"2036-11-10T18:00:00Z""#, r2 = #""resets_at":"2036-11-14T09:00:00.5Z""#
    for (name, limits) in [
        ("both windows", #"{"five_hour":{"utilization":44,\#(r1)},"seven_day":{"utilization":12.5,\#(r2),"locked_reason":null}}"#),
        ("a 5-hour window not started", #"{"five_hour":{"utilization":0,"resets_at":null},"seven_day":{"utilization":12,\#(r2)}}"#),
        ("one not given, though the plan has it", #"{"five_hour":null,"seven_day":{"utilization":12,\#(r2)},"limits":[{"kind":"session","percent":0},{"kind":"weekly_all","percent":12}]}"#),
        ("a plan without one", #"{"five_hour":null,"seven_day":{"utilization":12,\#(r2)},"limits":[{"kind":"weekly_all","percent":12}]}"#),
        ("one not given, no word on the plan", #"{"seven_day":{"utilization":3,\#(r2)}}"#),
        ("a locked week", #"{"five_hour":{"utilization":30,\#(r1)},"seven_day":{"utilization":100,\#(r2),"locked_reason":"weekly_limit"}}"#),
        ("a lock with a word of Claude's own", #"{"five_hour":{"utilization":100,\#(r1),"locked_reason":"a sentence nobody listed"},"seven_day":{"utilization":70,\#(r2)}}"#),
        ("a lock that says false", #"{"five_hour":{"utilization":30,\#(r1),"locked_reason":false},"seven_day":{"utilization":70,\#(r2),"locked_reason":false}}"#),
        ("a lock's word that is blank", #"{"five_hour":{"utilization":30,\#(r1),"locked_reason":""},"seven_day":{"utilization":70,\#(r2),"locked_reason":" \t "}}"#),
        ("a lock that is a number", #"{"five_hour":{"utilization":30,\#(r1),"locked_reason":1},"seven_day":{"utilization":70,\#(r2),"locked_reason":0}}"#),
        ("a lock that says true", #"{"five_hour":{"utilization":30,\#(r1)},"seven_day":{"utilization":100,\#(r2),"locked_reason":true}}"#),
        ("a lock's word with blanks around it", #"{"five_hour":{"utilization":30,\#(r1)},"seven_day":{"utilization":100,\#(r2),"locked_reason":" weekly_limit "}}"#),
    ] {
        let b = Bench("parity")
        b.stub("limits=\(limits)\n")
        let r = b.refresher(); r.readAgain("parity")          // (whatever the case before left)
        b.run(r, store)
        let library = b.record(b.owner, seat)?["windows"] as? [[String: Any]] ?? []
        let parsed = ClaudeLimits.read(["rate_limits_available": true, "rate_limits": (try? JSONSerialization.jsonObject(with: Data(limits.utf8))) ?? [:]])
        let chat = UsageRecord.claude(seat, meters: ClaudeMeter.of(parsed), at: Date())?.windows.map(json) ?? []
        // everything but when it was read; the reset as an instant
        func same(_ w: [[String: Any]]) -> [NSDictionary] {
            w.map { w in
                var o = w; o["observedAt"] = nil
                if let d = (o["resetsAt"] as? String).flatMap({ UTCInstant($0)?.date }) { o["resetsAt"] = d.timeIntervalSince1970.rounded(.down) }
                return o as NSDictionary
            }.sorted { "\($0["id"] ?? "")" < "\($1["id"] ?? "")" }
        }
        check("parity: \(name): a chat's record is the library's", !library.isEmpty && same(library) == same(chat), "\n library \(same(library))\n chat \(same(chat))")
        let own = QuickChatLevel(result(windows: library))
        var direct = QuickChatLevel(); direct.apply(usage: parsed)
        check("parity: \(name): and shows the same numbers", own?.fiveHour == direct.fiveHour && own?.week == direct.week && (own?.refusedUntil == nil) == (direct.refusedUntil == nil) && own?.refusedOn == direct.refusedOn,
              "\(String(describing: own)) \(direct)")
    }
    // an answer with no limits in it: why there are none, by the library's ask and by a chat's
    for (usage, want) in [("null", "empty"), ("unsaid", "empty"), ("noplan", "no_plan")] {
        let b = Bench("parity-none")
        b.stub("usage=\(usage)\n")
        let r = b.refresher(); r.readAgain("parity")
        b.run(r, store)
        let library = (b.record(b.owner, seat)?["checks"] as? [[String: Any]])?.first?["outcome"] as? String
        try? files.createDirectory(atPath: b.base + "/work", withIntermediateDirectories: true)
        try? "mode=ok\nusage=\(usage)\n".write(toFile: b.base + "/stub.conf", atomically: true, encoding: .utf8)
        var said: [SharedUsage.Measurement] = []
        let m = QuickChatModel()
        var t = QuickChatTarget(p); t.workFolder = b.base + "/work"
        m.target = t; m.resolveClaude = { $0(stubPath) }; m.freshTarget = { _, done in done(t) }
        m.measured = { said.append($0) }
        m.warm()
        spin(until: { !said.isEmpty }, max: 10)
        check("parity: no limits (\(usage)): both say \(want)", library == want && said.first?.outcome.rawValue == want && said.first?.meters.isEmpty == true, "library \(library ?? "none"), chat \(said)")
        m.newChat()
    }
    let e = ClaudeMeter.of(event: "seven_day", used: 0.07, status: "allowed", resets: nil), f = ClaudeMeter.of(event: "five_hour", used: 1, status: "rejected", resets: nil)
    check("parity: what Claude Code says after an answer is a fraction (0.07 of a window is exactly 7), its refusal the window's",
          e?.window(observedAt: UTCInstant(Date())!, timeBasis: .capture, source: .claudeCode)?.used?.text == "7" && e?.refusal == nil && f?.refusal == .fiveHourLimit)
    check("parity: …and only of the plan's own two windows", ClaudeMeter.of(event: "seven_day_opus", used: 1, status: "rejected", resets: nil) == nil && ClaudeMeter.of(event: nil, used: nil, status: "rejected", resets: nil) == nil)
}

// ── both programs want numbers at the same moment ────────────────────────────────────────────────────────────
private func oneAsk(_ store: ProfileStore) {
    let b = Bench("one-ask"), p = profile("one", ann)
    store.save([p])
    b.stub("usagedelay=1\n")
    let audit = b.other(), seat = ann.seat
    let r = b.refresher()
    var theirs: SharedUsage.Outcome?
    audit.ask(p, seat: seat, claude: stubPath, maxAge: 300, force: true, limit: 20, store) { theirs = $0 }
    r.readAgain("one")          // (a person asked: that starts no second one either)
    b.run(r, store)
    spin(until: { theirs != nil }, max: 20)
    check("one ask: two programs at once, one `claude`; both have its numbers", b.asks == 1 && theirs == .numbers && r.lastFailure("one") == nil && store.level(of: p)?.week == 12, "\(b.asks) \(String(describing: theirs))")
    let written = [b.owner, b.audit].compactMap { b.record($0, seat)?["windows"] as? [[String: Any]] }.filter { !$0.isEmpty }
    check("one ask: written once, by the one that asked", written.count == 1, "\(written.count)")
    // an empty answer is shared as well: the other one doesn't try right after
    let c = Bench("one-empty")
    c.stub("usage=null\nusagedelay=1\n")
    let other = c.other()
    var empty: SharedUsage.Outcome?
    other.ask(p, seat: seat, claude: stubPath, maxAge: 300, force: true, limit: 20, store) { empty = $0 }
    let q = c.refresher(); q.readAgain("one")
    store.share("one", nil)
    c.run(q, store)
    spin(until: { empty != nil }, max: 20)
    check("one ask: an answer with no numbers does for both too, and both say why", c.asks == 1 && empty == SharedUsage.Outcome.none(.noNumbers) && q.lastFailureWhy("one") == .noNumbers, "\(c.asks) \(String(describing: empty)) \(String(describing: q.lastFailureWhy("one")))")
    // waiting for the other one's ask comes out of cl_quick's own time: the other's takes 4 of the 6 seconds there are and leaves nothing
    // to use (its claude was someone else's), then cl_quick's own claude never answers
    let d = Bench("one-late")
    d.stub("account=\(ben.email)\norg=\(ben.org)\nusagedelay=4\n")
    let slow = d.other()
    var first: SharedUsage.Outcome?, second: SharedUsage.Outcome?
    slow.ask(p, seat: seat, claude: stubPath, maxAge: 300, force: true, limit: 20, store) { first = $0 }
    spin(until: { d.asks == 1 }, max: 10)
    d.stub("usage=none\n")
    let began = Date()
    d.exchange.ask(p, seat: seat, claude: stubPath, maxAge: 300, force: true, limit: 6, store) { second = $0 }
    spin(until: { second != nil }, max: 20)
    let took = Date().timeIntervalSince(began)
    check("one ask: the wait for another program and cl_quick's own ask share one limit", first == SharedUsage.Outcome.none(.other) && second == SharedUsage.Outcome.none(.noAnswer) && d.asks == 2 && took > 3 && took < 8.5,
          "\(took) s, \(d.asks) asks, \(String(describing: first)) \(String(describing: second))")
}

// ── Claude said "later" to another program ─────────────────────────────────────────────────────────────────
private func busy(_ store: ProfileStore) {
    let b = Bench("busy"), p = profile("busy", ann), seat = ann.seat
    store.save([p])
    let at = Date().addingTimeInterval(-60)
    func said(_ until: TimeInterval, _ source: UsageSource = .claudeCode, whole: Bool = false, at: Date? = nil) -> SourceCheck {
        SourceCheck(source: source, outcome: .busy, checkedAt: UTCInstant(at ?? Date().addingTimeInterval(-60))!, nextTryAt: UTCInstant(Date().addingTimeInterval(until)),
                    throttleScope: whole ? .quotaDomain : nil)
    }
    b.auditWrote(p, seat: seat, week: 40, at: Date().addingTimeInterval(-3600), check: said(3 * 3600, at: at))
    b.look(store)
    let r = b.refresher()
    r.readAgain("busy")
    check("busy: the numbers are old and a reset was just used, but Claude said later: not asked, by the menu or the background", !r.needs(p, store: store) && !r.backgroundDue(p, store: store), "\(String(describing: store.sharedReading(of: p)?.reading.checks))")
    let until = store.sharedReading(of: p)?.reading.busyUntil(Date())
    check("busy: another program's word counts for ten minutes from when it was said, not its three hours", until.map { abs($0.timeIntervalSince(at) - 600) < 1.5 } == true && r.needs(p, store: store, now: at.addingTimeInterval(602)), "\(String(describing: until))")
    // even with no look before, the ask itself holds back
    store.share("busy", nil)
    b.run(r, store)
    check("busy: …and nothing was asked, nor said to have failed", b.asks == 0 && r.lastFailure("busy") == nil && r.wait("busy") == QCMenuUsageRefresher.retryAfter, "\(b.asks)")
    // busy at a source of cl_audit's own says nothing about Claude Code
    let c = Bench("busy-other")
    c.auditWrote(p, seat: seat, week: 40, at: Date().addingTimeInterval(-3600), check: said(300, .subscriptionAPI))
    c.look(store)
    check("busy: cl_audit's own source being told to wait doesn't stop Claude Code from being asked", c.refresher().needs(p, store: store))
    c.auditWrote(p, seat: seat, week: 40, at: Date().addingTimeInterval(-3590), check: said(300, .subscriptionAPI, whole: true, at: Date()))
    c.look(store)
    check("busy: …unless the wait is the whole allowance's", !c.refresher().needs(p, store: store))
}

// ── an account that changes, and accounts that look alike ─────────────────────────────────────────────────────
private func switches(_ store: ProfileStore) {
    let b = Bench("switch"), p = profile("switch", ann), a = ann.seat, z = ben.seat
    store.save([p])
    b.auditWrote(p, seat: a, week: 62, at: Date().addingTimeInterval(-30))
    b.look(store)
    check("switch: ann's numbers show for ann", store.level(of: p)?.week == 62)
    signIn(p.path, ben)
    check("switch: the folder moves to ben: ann's go at once, before anything is looked up again", store.level(of: p) == nil && store.sharedReading(of: p) == nil)
    b.look(store)
    check("switch: and ben has none", store.level(of: p) == nil)
    // the account changes while Claude Code answers
    b.stub("usagedelay=1.5\n")
    let r = b.refresher()
    r.refresh(store: store)
    spin(until: { b.asks == 1 }, max: 10)
    signIn(p.path, ann)
    spin(until: { !r.reading("switch") }, max: 20)
    let ofBen = b.record(b.owner, z)?["windows"] as? [Any] ?? [], ofAnn = b.record(b.owner, a)
    check("switch: numbers that came while the account changed are written for neither", b.asks == 1 && ofBen.isEmpty && ofAnn == nil && store.levels.filter { $0.key.hasPrefix("switch|") }.isEmpty,
          "\(b.asks) \(ofBen) \(String(describing: ofAnn))")

    // a claude that says it is someone else (its account changed as it started), then one that names no organisation: neither is written,
    // and once it is right again the same cl_quick shares its numbers as before
    let g = Bench("mismatch"), k = profile("mismatch", ann)
    store.save([k])
    let again = g.refresher()
    g.stub("account=\(ben.email)\norg=\(ben.org)\n")
    g.run(again, store)
    check("mismatch: numbers of a claude that says it is another account are nobody's", g.asks == 1 && g.record(g.owner, a) == nil && store.level(of: k) == nil && again.lastFailureWhy("mismatch") == .other && g.told == 0,
          "\(g.asks) \(String(describing: store.level(of: k)))")
    g.stub("account=\(ann.email)\n")
    again.readAgain("mismatch"); g.run(again, store)
    check("mismatch: a claude that names no organisation: its numbers show, for cl_quick's own eyes", g.asks == 2 && g.record(g.owner, a) == nil && store.level(of: k)?.week == 12 && g.told == 0,
          "\(g.asks) \(String(describing: store.level(of: k)))")
    g.stub("")
    again.readAgain("mismatch"); g.run(again, store)
    check("mismatch: signed in again, the next numbers are shared as ever", g.asks == 3 && (g.record(g.owner, a)?["windows"] as? [Any])?.count == 2 && g.told == 1, "\(g.asks) \(String(describing: g.record(g.owner, a))) \(g.told)")

    // another folder with the same address and organisation name under other ids: Claude Code's word can't tell them apart
    let c = Bench("alike")
    var twin = ann; twin.account = "acct-twin"; twin.organization = "org-twin"
    let q = profile("alike", ann)
    signIn(homeFolder + "/.claude-twin", twin)
    store.save([q])
    var measured = SharedUsage.Measurement(profileID: q.id, bracket: FolderRecords.bracket(ClaudeFolder.auth(q.path)), word: ann.word, meters: [.init(.weekly, usedPercent: 5)], at: Date())
    c.exchange.publish(measured, store: store)
    _ = off { c.exchange.settle(5) }
    check("alike: a chat's numbers aren't written while another folder's account goes by the same words", tree(c.owner).isEmpty && c.told == 0, "\(tree(c.owner))")
    let s = c.refresher()
    c.run(s, store)
    check("alike: the menu's ask still brings the numbers, for cl_quick's own eyes: nothing is written", c.asks == 1 && store.level(of: q)?.week == 12 && tree(c.owner).isEmpty, "\(String(describing: store.level(of: q))) \(tree(c.owner))")
    try? files.removeItem(atPath: homeFolder + "/.claude-twin")
    c.exchange.publish(measured, store: store)
    _ = off { c.exchange.settle(5) }
    spin(0.05)
    check("alike: with the other folder gone they are", (c.record(c.owner, a)?["windows"] as? [Any])?.count == 1 && c.told == 1)
    // each of the three looks that disagrees
    let d = Bench("looks")
    for (name, before, word, now) in [("the folder was on another account as it started", ben, ann.word, ann), ("Claude Code says it is someone else", ann, ben.word, ann),
                                      ("the folder is on another account now", ann, ann.word, ben), ("Claude Code hasn't said who it is", ann, nil as SignedInAccount?, ann)] {
        signIn(q.path, before)
        measured.bracket = FolderRecords.bracket(ClaudeFolder.auth(q.path)); measured.word = word
        signIn(q.path, now)
        d.exchange.publish(measured, store: store)
        _ = off { d.exchange.settle(5) }
        check("looks: \(name): nothing is written", tree(d.owner).isEmpty, "\(tree(d.owner))")
    }
    signIn(q.path, ann)
}

// ── a chat: what its claude says is shared without another ask ───────────────────────────────────────────────────
private func chat(_ store: ProfileStore) {
    let b = Bench("chat"), p = profile("chat", ann), seat = ann.seat
    store.save([p])
    let work = b.base + "/work"
    try? files.createDirectory(atPath: work, withIntermediateDirectories: true)
    func conf(_ s: String) { try? "mode=ok\nargs=\(b.args)\n\(s)".write(toFile: b.base + "/stub.conf", atomically: true, encoding: .utf8) }
    func ask() -> QuickChatModel {
        let m = QuickChatModel()
        var t = QuickChatTarget(p); t.workFolder = work
        m.target = t
        m.resolveClaude = { $0(stubPath) }
        m.freshTarget = { _, done in done(t) }
        m.measured = { b.exchange.publish($0, store: store) }
        m.levelReported = { store.record($0, account: $1, $2) }
        m.field = "hello"
        m.send()
        spin(until: { m.turns.last?.phase == .done || m.turns.last?.phase == .failed }, max: 15)
        return m
    }
    conf("")
    let m = ask()
    spin(until: { b.asks >= 2 && b.told >= 3 && (b.record(b.owner, seat)?["windows"] as? [Any])?.count == 2 }, max: 10)
    spin(until: { off { b.exchange.settle(0.1) } && store.sharedReading(of: p) != nil }, max: 10)
    let windows = b.record(b.owner, seat)?["windows"] as? [[String: Any]] ?? []
    check("chat: what its claude says of the limits is on record, with no ask but the chat's own", windows.count == 2 && b.told >= 1 && m.level?.week == store.level(of: p)?.week, "\(windows) \(b.told)")
    m.newChat()
    check("chat: so the menu needs nothing", !b.refresher().needs(p, store: store))
    _ = off { b.exchange.settle(5) }; spin(0.05)
    let toldBefore = b.told
    // an answer with no numbers, and one that is an error
    conf("usage=null\n")
    let e = ask()
    // Three publishes run in order: launch get_usage ("empty"), rate_limit_event ("ok"), then post-answer get_usage ("empty").
    // Wait for all three so settling doesn't stop on the launch "empty" while rate_limit_event overwrites it to "ok".
    func onRecord() -> [[String: Any]] { b.record(b.owner, seat)?["checks"] as? [[String: Any]] ?? [] }
    spin(until: { b.told >= toldBefore + 3 && onRecord().first?["outcome"] as? String == "empty" }, max: 10); _ = off { b.exchange.settle(5) }
    let checks = onRecord()
    // (the week is another matter: the stand-in's word after each answer names one that has ended)
    let five = (b.record(b.owner, seat)?["windows"] as? [[String: Any]])?.first { $0["id"] as? String == "five_hour" }
    check("chat: an answer without numbers is on record as that, and the number before it stays", five?["used"] as? String == "44" && checks.count == 1 && checks.first?["outcome"] as? String == "empty", "\(checks) \(String(describing: five))")
    e.newChat()
    let c = Bench("chat-error")
    try? files.createDirectory(atPath: c.base + "/work", withIntermediateDirectories: true)
    try? "mode=ok\nusage=error\nargs=\(c.args)\n".write(toFile: c.base + "/stub.conf", atomically: true, encoding: .utf8)
    var said: [SharedUsage.Measurement] = []
    let x = QuickChatModel()
    var t = QuickChatTarget(p); t.workFolder = c.base + "/work"
    x.target = t; x.resolveClaude = { $0(stubPath) }; x.freshTarget = { _, done in done(t) }
    x.measured = { said.append($0) }
    x.warm()
    spin(until: { !said.isEmpty }, max: 10)
    check("chat: an error answer is told as one, with where it failed and never its words", said.first?.outcome == .invalidResponse && said.first?.stage == "answer" && said.first?.meters.isEmpty == true && said.first?.word == ann.word && said.first?.bracket.before == ann.record, "\(said)")
    x.newChat()
}

// ── an account the record can't name for sure ────────────────────────────────────────────────────────────────
private func alone(_ store: ProfileStore) {
    let b = Bench("alone"), folder = homeFolder + "/.claude-alone"
    try? files.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try? #"{"oauthAccount":{"emailAddress":"old@example.com","accountUuid":"acct-old"}}"#.write(toFile: folder + "/.claude.json", atomically: true, encoding: .utf8)
    let p = Profile(id: "alone", name: "Alone", folder: folder, accounts: [KnownAccount(uuid: "acct-old", email: "old@example.com")])
    store.save([p])
    let r = b.refresher()
    b.run(r, store)
    check("alone: a record without an organisation's id: cl_quick reads and shows its numbers as ever", store.level(of: p)?.week == 12 && r.lastFailure("alone") == nil && store.sharedReading(of: p) == nil, "\(String(describing: store.level(of: p)))")
    check("alone: …and writes none of it for others", tree(b.owner).isEmpty && b.told == 0)
}

// ── back to an older cl_quick ───────────────────────────────────────────────────────────────────────────────
private func rollback(_ store: ProfileStore) {
    /// levels.json's entries as 26.11.2 reads them.
    struct Older: Codable { var week: Double?, weekResets: Date?, fiveHour: Double?, fiveHourResets: Date?, refusedUntil: Date?, refusedAt: Date?, refusedOn: String?, at: Date? }
    let b = Bench("rollback"), p = profile("rollback", ann)
    // (levels.json is written in this part alone, in the throwaway home)
    Files.readOnly = false
    defer { Files.readOnly = true; try? files.removeItem(at: Files.folder) }
    store.save([p])
    b.run(b.refresher(), store)
    let key = ProfileStore.levelKey("rollback", AccountKey(ann.record)!)
    let kept = Files.read([String: Older].self, Files.levels)?[key]
    check("rollback: cl_quick's own numbers are in levels.json as before, and an older version reads them", kept?.fiveHour == 44 && kept?.week == 12 && kept?.at != nil, "\(String(describing: kept))")
    let raw = files.contents(atPath: Files.levels.path).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: [String: Any]] }?[key] ?? [:]
    check("rollback: …with no field it doesn't know", Set(raw.keys).isSubset(of: ["week", "weekResets", "fiveHour", "fiveHourResets", "refusedUntil", "refusedAt", "refusedOn", "at"]), "\(raw.keys)")
    b.auditWrote(p, seat: ann.seat, week: 77, at: Date())
    b.look(store)
    check("rollback: cl_audit's newer number shows, and isn't written there", store.level(of: p)?.week == 77 && Files.read([String: Older].self, Files.levels)?[key]?.week == 12, "\(String(describing: store.level(of: p)))")
}

// ── a profile disabled in cl_quick ─────────────────────────────────────────────────────────────────────────
/// cl_quick asks nothing for it and looks up nothing, and neither it nor any other program loses a thing: the choice is in cl_quick's own
/// profiles.json and nowhere else.
private func disabled(_ store: ProfileStore) {
    // an older list, and what is kept of a profile while it is disabled
    func read(_ json: String) -> [Profile]? { try? JSONDecoder().decode([Profile].self, from: Data(json.utf8)) }
    let old = read(#"[{"id":"main","name":"Main","folder":"~/.claude","inPicker":false,"accounts":[]},{"id":"work","folder":"~/.claude-work"}]"#)
    check("disabled: a list from before it reads every profile as enabled", old?.map(\.id) == ["main", "work"] && old?.allSatisfy(\.enabled) == true && old?.first?.inPicker == false, "\(String(describing: old))")
    check("disabled: …as does a word that is neither", read(#"[{"id":"a","folder":"~/.claude","enabled":"no"}]"#)?.first?.enabled == true && read(#"[{"id":"a","folder":"~/.claude","enabled":null}]"#)?.first?.enabled == true)

    let b = Bench("disabled")
    var p = profile("off", ann), q = profile("on", ben)
    p.name = "Off, named by hand"; p.inPicker = false; p.apiKeyUse = .always
    let seen = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 3600).rounded(.down) * 3600)
    p.accounts = [KnownAccount(key: AccountKey(ann.record)!, email: ann.email, lastSeen: seen), KnownAccount(uuid: "acct-standby", organization: "org-standby", email: "standby@example.com", lastSeen: seen.addingTimeInterval(-86400))]
    q.accounts[0].lastSeen = seen
    try? files.createDirectory(atPath: p.path + "/projects/-tmp", withIntermediateDirectories: true)
    try? "{}".write(toFile: p.path + "/projects/-tmp/s.jsonl", atomically: true, encoding: .utf8)
    /// Every file under a folder, with its bytes and when it was written.
    func state(_ root: String) -> [String: String] {
        Dictionary(uniqueKeysWithValues: tree(root).map { f in
            let a = try? files.attributesOfItem(atPath: root + "/" + f)
            return (f, "\((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0) \((files.contents(atPath: root + "/" + f) ?? Data()).base64EncodedString())")
        })
    }

    // both read once, each written for the other programs
    store.save([p, q])
    let r = b.refresher()
    var started: [String] = []
    r.onStart = { started.append($0) }
    b.run(r, store)
    b.auditWrote(p, seat: ann.seat, week: 31, at: Date())
    check("disabled: (both are read, and shared)", started.sorted() == ["off", "on"] && b.record(b.owner, ann.seat) != nil && b.record(b.owner, ben.seat) != nil && b.record(b.audit, ann.seat) != nil, "\(started)")
    let readings = state(b.base), folder = state(p.path), levels = store.levels

    Files.readOnly = false
    defer { Files.readOnly = true; try? files.removeItem(at: Files.folder) }
    store.save([p, q])
    store.enable("off", false)
    let kept = Files.read([Profile].self, Files.profiles)
    var same = p; same.enabled = false
    check("disabled: it is saved as disabled, with its name, folder, standby accounts and choices as they were", kept == [same, q], "\(String(describing: kept))")
    check("disabled: its folder and its numbers are left as they were", state(p.path) == folder && store.levels == levels && store.profile("off")?.accounts.count == 2)

    // much later everything of it is due, and nothing is asked
    started = []
    let later = Date().addingTimeInterval(3600)
    r.readAgain("off", now: later)
    check("disabled: it needs no numbers, however old: not for the menu, not in the background, not after a reset", !r.needs(store.profile("off")!, store: store, now: later)
          && !r.backgroundDue(store.profile("off")!, store: store, now: later) && r.needs(store.profile("on")!, store: store, now: later) && r.backgroundDue(store.profile("on")!, store: store, now: later))
    store.share("off", nil)
    b.look(store)
    check("disabled: what the other programs share of it isn't looked up either", store.sharedReadings["off"] == nil && store.sharedReadings["on"] != nil, "\(store.sharedReadings.keys)")
    check("disabled: the menu has the other one alone", QCStatusMenu.infos(store).map(\.profile.id) == ["on"])
    let now = state(b.base), records = now.filter { $0.key.contains("readings/v2/") && $0.key.hasSuffix(".json") }
    check("disabled: its readings are as they were to the byte, cl_quick's own too", records.count == 3 && records == readings.filter { records[$0.key] != nil },
          "\(records.keys.sorted()), changed \(now.filter { readings[$0.key] != $0.value }.keys.sorted())")
    let theirs = UsageExchange(.init(owner: url(b.audit), peers: [url(b.owner)], notificationPrefix: notices)), shown = wait { try await theirs.peek(ann.seat, maxAge: .seconds(300)) }
    check("disabled: cl_audit reads its account's numbers as ever", shown?.week?.usedPercent == 31, "\(String(describing: shown?.week))")
    // (who is queued is said at once; what is recent enough by the real clock is then not asked for)
    func queued(_ look: () -> Void) -> [String] {
        look()
        let q = ["off", "on"].filter { r.reading($0) }
        spin(until: { !r.reading("on") && !r.reading("off") }, max: 20)
        return q
    }
    let menu = queued { r.refresh(store: store, now: later) }, background = queued { r.backgroundCheck(store: store, now: later.addingTimeInterval(3600)) }
    check("disabled: a menu opened, and the background's look, want the other one alone", menu == ["on"] && background == ["on"] && !started.contains("off"), "\(menu) \(background) \(started)")

    // enabled again: all of it is back, and it is asked for again
    store.enable("off", true)
    check("disabled: enabled again it is what it was, on the disk too", Files.read([Profile].self, Files.profiles) == [p, q] && store.profiles == [p, q])
    check("disabled: …and its numbers are wanted again", r.needs(p, store: store, now: later) && r.backgroundDue(p, store: store, now: later))
    // one disabled while it waits its turn is not asked for
    store.save([q, p])
    let turn = b.refresher()
    started = []; turn.onStart = { started.append($0) }
    turn.readAgain("on"); turn.readAgain("off")
    turn.refresh(store: store)
    let waited = turn.reading("off")
    store.enable("off", false)
    spin(until: { !turn.reading("on") && !turn.reading("off") }, max: 20)
    check("disabled: one that waited its turn as it was disabled is left out", waited && started == ["on"], "\(waited) \(started)")

    // the icon is the default profile's while it is enabled, else the first enabled one's; none: no numbers, and no profile's name
    var icon: String? { QCStatusIconState.make(name: store.profiles.inUse("off")?.name, level: nil, signedIn: false).spoken }
    check("disabled: the icon goes over to the first enabled one", icon == "cl_quick, On: no usage numbers", icon ?? "-")
    store.enable("on", false)
    check("disabled: …and names none when there is none", icon == "cl_quick: no usage numbers", icon ?? "-")
    store.save([])
}

/// Disabled, or removed, while something is under way for it: nothing more is started, kept or written, and it is no failed read.
private func late(_ store: ProfileStore) {
    let p = profile("late", ann), q = profile("late-on", ben), seat = ann.seat
    // (its record names no organisation: cl_quick asks for it alone)
    let old = Profile(id: "late-alone", name: "Late Alone", folder: homeFolder + "/.claude-late-alone", accounts: [KnownAccount(uuid: "acct-late", email: "late@example.com")])
    try? files.createDirectory(atPath: old.path, withIntermediateDirectories: true)
    try? #"{"oauthAccount":{"emailAddress":"late@example.com","accountUuid":"acct-late"}}"#.write(toFile: old.path + "/.claude.json", atomically: true, encoding: .utf8)
    let ways: [(name: String, off: (Profile) -> Void)] = [("disabled", { store.enable($0.id, false) }), ("removed", { _ in store.save([]) })]
    /// No failure, and once it is there and enabled again it is asked for at once.
    func clean(_ r: QCMenuUsageRefresher, _ p: Profile) -> Bool {
        store.save([p])
        return !r.reading(p.id) && r.lastFailure(p.id) == nil && r.lastFailureWhy(p.id) == nil && r.wait(p.id) == QCMenuUsageRefresher.retryAfter && r.needs(p, store: store)
    }

    // the look before the ask, then the search for `claude`
    for (name, turnOff) in ways {
        store.save([p]); store.share(p.id, nil)
        let b = Bench("late-find"), r = b.refresher()
        var looked = 0, started = 0, found: ((String?) -> Void)?
        r.onStart = { _ in started += 1 }
        r.findClaude = { looked += 1; found = $0 }
        r.refresh(store: store); turnOff(p)
        spin(until: { !r.reading(p.id) }, max: 10)
        check("late: \(name) as the shared readings are looked at: `claude` isn't even looked for", looked == 0 && started == 0 && clean(r, p), "\(looked) \(started)")
        for path in [stubPath, nil] {
            r.refresh(store: store)
            spin(until: { found != nil }, max: 10)
            let waited = r.reading(p.id)
            turnOff(p); found?(path); found?(path); found = nil
            spin(until: { !r.reading(p.id) }, max: 10)
            check("late: \(name) while `claude` is looked for (\(path == nil ? "there is none" : "it is found")): none is started, and it is no failure", waited && started == 0 && b.asks == 0 && clean(r, p),
                  "\(waited) \(started) \(b.asks) \(String(describing: r.lastFailureWhy(p.id)))")
        }
    }

    // while Claude Code answers: asked with the other programs, or by cl_quick alone; with numbers, or none (which is a failure else)
    for (who, one) in [("with the others", p), ("alone", old)] {
        for (name, turnOff) in ways {
            for (answer, conf) in [("numbers", ""), ("no numbers", "usage=null\n")] {
                store.save([one]); store.share(one.id, nil)
                let b = Bench("late-ask"), r = b.refresher(), levels = store.levels
                b.stub(conf + "usagedelay=1\n")
                r.refresh(store: store)
                spin(until: { b.asks == 1 }, max: 10)
                let waited = r.reading(one.id)
                turnOff(one)
                spin(until: { !r.reading(one.id) }, max: 20); spin(0.05)
                let shared = store.sharedReadings[one.id]?.reading
                check("late: \(name) while it is asked \(who) (\(answer)): the answer is kept nowhere here", waited && b.asks == 1 && store.levels == levels && shared?.week == nil && shared?.asked == nil
                      && b.told == (one.id == p.id ? 1 : 0), "\(waited) \(b.asks) \(b.told) \(String(describing: shared))")
                check("late: …and no answer is no failure", clean(r, one), "\(String(describing: r.lastFailureWhy(one.id)))")
            }
        }
    }

    // while another program's ask is waited for: the wait ends at once, before the other's does, and no ask of cl_quick's own follows
    store.save([p, q])
    let w = Bench("late-wait"), other = w.other()
    w.stub("account=\(ben.email)\norg=\(ben.org)\nusagedelay=6\n")
    var theirs: SharedUsage.Outcome?, ours: SharedUsage.Outcome?
    other.ask(p, seat: seat, claude: stubPath, maxAge: 300, force: true, limit: 20, store) { theirs = $0 }
    spin(until: { w.asks == 1 }, max: 10)
    store.share(p.id, nil)
    w.exchange.ask(p, seat: seat, claude: stubPath, maxAge: 300, force: true, limit: 20, store) { ours = $0 }
    spin(1)
    let waits = ours == nil
    store.enable(p.id, false)
    spin(until: { ours != nil }, max: 15)
    let first = theirs == nil
    spin(until: { theirs != nil }, max: 20); spin(0.6)
    check("late: disabled while another program's ask is waited for: the wait ends, and nobody asks again", waits && first && ours == .held && w.asks == 1 && w.told == 0 && store.sharedReadings[p.id] == nil,
          "\(waits) \(first) \(String(describing: ours)) \(w.asks) \(w.told)")

    // a look under way, by itself and before an ask
    let gate = Gate()
    defer { gate.open() }
    let g = Bench("late-look", clock: gate.time)
    store.save([p, q])
    g.auditWrote(p, seat: seat, week: 62, at: Date().addingTimeInterval(-60))
    var route: SharedUsage.Route?
    let looks: [(String, () -> Void)] = [("a look", { g.exchange.look(store) }), ("the look before an ask", { g.exchange.prepare(p, store) { route = $0 } })]
    for (name, look) in looks {
        for disables in [true, false] {
            store.enable(p.id, true); store.share(p.id, nil); route = nil
            gate.close(); look()
            spin(until: { gate.holds }, max: 10)
            let held = gate.holds
            if disables { store.enable(p.id, false) }
            gate.open()
            let ended = off { g.exchange.settle(10) }
            spin(0.05)
            check("late: \(name) ends \(disables ? "after it was disabled: the store is told nothing" : "with it still enabled: the store has the reading")",
                  held && ended && (store.sharedReadings[p.id]?.reading.week?.usedPercent == 62) == !disables && (name == "a look" || route != nil), "\(held) \(ended) \(String(describing: store.sharedReadings[p.id])) \(String(describing: route))")
        }
    }

    // a chat's numbers that wait their turn to be written
    let c = Bench("late-publish", clock: gate.time)
    store.save([p, q])
    let said = SharedUsage.Measurement(profileID: p.id, bracket: FolderRecords.bracket(ClaudeFolder.auth(p.path)), word: ann.word, meters: [.init(.weekly, usedPercent: 5)], at: Date())
    for (name, turnOff) in ways {
        store.save([p, q])
        gate.close(); c.exchange.look(store)
        spin(until: { gate.holds }, max: 10)
        let held = gate.holds
        c.exchange.publish(said, store: store)
        turnOff(p)
        gate.open()
        let ended = off { c.exchange.settle(10) }
        spin(0.05)
        check("late: \(name) while a chat's numbers wait to be written: they aren't", held && ended && tree(c.owner).isEmpty && c.told == 0, "\(held) \(ended) \(tree(c.owner))")
        c.exchange.publish(said, store: store)
        _ = off { c.exchange.settle(10) }
        check("late: …nor are any that come once it is \(name)", tree(c.owner).isEmpty && c.told == 0, "\(tree(c.owner))")
    }
    store.save([p, q])
    c.exchange.publish(said, store: store)
    _ = off { c.exchange.settle(10) }
    spin(0.05)
    check("late: …and enabled, the same are", c.told == 1 && c.record(c.owner, seat) != nil, "\(c.told)")

    // disabled in the queue and enabled again: that turn asked nothing, so it doesn't count as a try
    store.save([q, p]); store.share(p.id, nil); store.share(q.id, nil)
    let t = Bench("late-turn"), r = t.refresher()
    var started: [String] = []
    r.onStart = { started.append($0) }
    r.refresh(store: store)
    let queued = r.reading(p.id)
    store.enable(p.id, false)
    spin(until: { !r.reading(q.id) && !r.reading(p.id) }, max: 20)
    store.enable(p.id, true)
    check("late: one skipped in the queue is wanted at once when it is enabled again", queued && started == [q.id] && r.needs(p, store: store), "\(queued) \(started)")
    store.save([])
}

/// The same in a chat: what its `claude` says once its profile is disabled is kept for nobody, and it is asked for no numbers.
private func lateChat(_ store: ProfileStore) {
    let p = profile("late-chat", ann)
    store.save([p])
    var off = false, levels = 0, said: [SharedUsage.Measurement] = []
    func model(_ b: Bench, looking: @escaping () -> Void = {}) -> QuickChatModel {
        off = false; levels = 0; said = []
        let m = QuickChatModel()
        var t = QuickChatTarget(p); t.workFolder = b.base + "/work"
        try? files.createDirectory(atPath: t.workFolder, withIntermediateDirectories: true)
        try? "mode=ok\nusagedelay=1\nargs=\(b.args)\n".write(toFile: b.base + "/stub.conf", atomically: true, encoding: .utf8)
        m.target = t
        m.resolveClaude = { looking(); $0(stubPath) }
        m.freshTarget = { _, done in done(t) }
        m.isDisabled = { _ in off }
        m.levelReported = { _, _, _ in levels += 1 }
        m.measured = { said.append($0) }
        return m
    }
    func answered(_ m: QuickChatModel) -> Bool { spin(until: { m.turns.last?.phase == .done || m.turns.last?.phase == .failed }, max: 15); return m.turns.last?.phase == .done }

    let a = Bench("late-chat"), m = model(a)
    m.field = "hello"; m.send()
    let whole = answered(m)
    check("late chat: (enabled, its limits are told, with the profile they are of)", whole && levels > 0 && !said.isEmpty && said.allSatisfy { $0.profileID == p.id }, "\(levels) \(said.count)")
    m.newChat()
    // (the stand-in answers in order: with the answer there, so was what it said of the limits, asked and by itself)
    let b = Bench("late-chat-answer"), n = model(b)
    n.field = "hello"; n.send()
    spin(until: { b.asks == 1 }, max: 10)
    off = true
    let came = answered(n)
    check("late chat: disabled while it answers: the answer comes whole, what it says of the limits is kept for nobody", came && n.turns.last?.answer == "Answer 1" && b.asks == 1 && levels == 0 && said.isEmpty && n.level == nil,
          "\(came) \(b.asks) \(levels) \(said.count)")
    n.newChat()
    let c = Bench("late-chat-start"), s = model(c) { off = true }
    s.field = "hello"; s.send()
    let done = answered(s)
    check("late chat: disabled as its message was on its way: that is answered, and the limits aren't asked for", done && c.asks == 0 && levels == 0 && said.isEmpty, "\(done) \(c.asks) \(levels)")
    s.newChat()
    let d = Bench("late-chat-warm"), x = model(d) { off = true }
    x.warm()
    spin(1)
    let none = !files.fileExists(atPath: d.args)
    let y = model(d)
    y.warm()
    spin(until: { files.fileExists(atPath: d.args) }, max: 10)
    check("late chat: disabled while `claude` was looked for as the bar opened: none is started", none && files.fileExists(atPath: d.args), "\(none)")
    x.newChat(); y.newChat()
    store.save([])
}

// ── Remove cl_quick data… ──────────────────────────────────────────────────────────────────────────────────
private func removal(_ store: ProfileStore) {
    let a = profile("remove-a", ann), z = profile("remove-b", ben)
    Files.readOnly = false
    defer { Files.readOnly = true; try? files.removeItem(at: Files.folder) }
    let support = homeFolder + "/Library/Application Support", bin = homeFolder + "/trash"
    let audit = support + "/usage-n-uf"
    let exchange = SharedUsage(.init(owner: Files.folder, peers: [url(audit)], notificationPrefix: notices))
    func setUp() {
        for d in [bin, audit, Files.folder.path] { try? files.removeItem(atPath: d) }
        try? files.createDirectory(atPath: bin, withIntermediateDirectories: true)
        store.save([a, z])
        // what is cl_audit's, a session of Claude Code's own, and an old quick chat of cl_quick's
        try? files.createDirectory(atPath: audit + "/readings/v2", withIntermediateDirectories: true)
        try? "theirs".write(toFile: audit + "/accounts.json", atomically: true, encoding: .utf8)
        try? files.createDirectory(atPath: a.path + "/projects/-Users-sample-code", withIntermediateDirectories: true)
        try? "{}".write(toFile: a.path + "/projects/-Users-sample-code/s.jsonl", atomically: true, encoding: .utf8)
        try? files.createDirectory(at: Files.chatsFolder(a), withIntermediateDirectories: true)
        try? "{}".write(toFile: Files.chatsFolder(a).path + "/old.jsonl", atomically: true, encoding: .utf8)
    }
    setUp()
    var did: [String] = [], refuses: Set<String> = []
    func ok(_ s: String) -> Bool { did.append(s); return !refuses.contains(s) }
    struct Refused: Error {}
    func parts(stop: ((@escaping (Bool) -> Void) -> Void)? = nil) -> DataRemoval.Parts {
        .init(stop: stop ?? { $0(ok("stop")) }, removeWaiting: { p, done in done(ok("waiting " + p.id)) }, turnOffLogin: { ok("login") }, removeKey: { ok("key " + $0.id) },
              closeFolder: { did.append("close"); Files.readOnly = true },
              trash: { u in
                  guard ok("trash " + u.lastPathComponent) else { throw Refused() }
                  try files.moveItem(at: u, to: URL(fileURLWithPath: bin + "/" + UUID().uuidString + "-" + u.lastPathComponent))
              })
    }
    func run(_ r: DataRemoval) { var ended = false; r.run { ended = true }; spin(until: { ended }, max: 15); check("remove: it ends", ended) }
    let chats = Files.chatsFolder(a).lastPathComponent

    let clean = DataRemoval(store.profiles, parts())
    run(clean)
    check("remove: what writes stops first, then the entries outside the folder, then the old chats, the folder last",
          did == ["stop", "waiting remove-a", "waiting remove-b", "login", "key remove-a", "key remove-b", "trash " + chats, "close", "trash cl_quick"] && clean.left.isEmpty, "\(did)")
    check("remove: cl_quick's folder is gone, with nothing of cl_audit's or Claude Code's", !files.fileExists(atPath: Files.folder.path) && files.contents(atPath: audit + "/accounts.json") != nil && files.fileExists(atPath: audit + "/readings/v2")
          && files.fileExists(atPath: a.path + "/.claude.json") && files.fileExists(atPath: a.path + "/projects/-Users-sample-code/s.jsonl") && files.fileExists(atPath: z.path + "/.claude.json"))
    store.save([a, z])
    check("remove: a late save doesn't bring the folder back", !files.fileExists(atPath: Files.folder.path))

    // some of it refuses: each named, only those tried again
    Files.readOnly = false
    setUp(); did = []; refuses = ["key remove-b", "login"]
    let partly = DataRemoval(store.profiles, parts())
    run(partly)
    check("remove: one key and the login item stay: said by name, the rest is gone", partly.left == [.login, .key(z)] && partly.words == ["Open at login is still on (System Settings ▸ General ▸ Login Items).", APIKeyWords.couldNotRemove(profile: z.name)]
          && !files.fileExists(atPath: Files.folder.path), "\(partly.words)")
    did = []; refuses = []
    run(partly)
    check("remove: Try Again does only those", did == ["login", "key remove-b"] && partly.left.isEmpty, "\(did)")

    // something may still write into the folder, or Claude Code's settings still name a helper in it: it stays for now
    for (name, no) in [("a claude that won't end", "stop"), ("Waiting on you that can't be taken out", "waiting remove-a")] {
        Files.readOnly = false
        setUp(); did = []; refuses = [no]
        let held = DataRemoval(store.profiles, parts())
        run(held)
        check("remove: \(name): the folder stays, and it says so", held.left.count == 2 && held.left.last == .folder && files.fileExists(atPath: Files.folder.path) && !did.contains("close"), "\(held.left.count) \(held.words)")
        did = []; refuses = []
        run(held)
        check("remove: \(name): tried again, it goes", held.left.isEmpty && !files.fileExists(atPath: Files.folder.path) && did.last == "trash cl_quick", "\(did)")
    }

    // for real: a claude that never answers, asked with the others, is ended; its try is written before the folder goes, not after
    Files.readOnly = false
    setUp(); did = []; refuses = []
    try? "mode=ok\nusage=none\nargs=\(homeFolder)/exchange/remove-args\n".write(toFile: Bench.conf, atomically: true, encoding: .utf8)
    try? files.removeItem(atPath: homeFolder + "/exchange/remove-args.ctl")
    let r = QCMenuUsageRefresher()
    r.exchange = exchange; r.findClaude = { $0(stubPath) }
    r.refresh(store: store)
    spin(until: { files.fileExists(atPath: homeFolder + "/exchange/remove-args.ctl") }, max: 10)
    let children = OwnChildren.pids
    check("remove: (a claude is under way)", !children.isEmpty && r.reading("remove-a"))
    let t0 = Date()
    let sweep = AccountSwitcher.sweepLeftovers
    AccountSwitcher.sweepLeftovers = {}          // (never this Mac's Terminal preferences)
    defer { AccountSwitcher.sweepLeftovers = sweep }
    let real = DataRemoval(store.profiles, parts { done in DataRemoval.stop(refresher: r, exchange: exchange, closeChat: {}) { did.append("stop"); done($0) } })
    run(real)
    check("remove: the claude under way is ended, soon", Date().timeIntervalSince(t0) < 7 && OwnChildren.pids.isEmpty && children.allSatisfy { kill($0, 0) != 0 }, "\(Date().timeIntervalSince(t0)) s \(OwnChildren.pids)")
    spin(1)
    check("remove: nothing comes back after it: no folder, no readings, and no second profile asked", real.left.isEmpty && !files.fileExists(atPath: Files.folder.path) && !r.reading("remove-a") && !r.reading("remove-b"), "\(real.words) \(tree(Files.folder.path))")
    let gone = (try? files.contentsOfDirectory(atPath: bin))?.first { $0.hasSuffix("-cl_quick") } ?? ""
    check("remove: its readings are in the Trash with the rest", tree(bin + "/" + gone).contains("readings/v2/claude/anthropic"), "\(tree(bin + "/" + gone))")
    exchange.look(store)
    check("remove: and nothing is looked up or written from then on", off { exchange.settle(1) } && !files.fileExists(atPath: Files.folder.path))

    // a program of cl_quick's own that nobody waits for any more, and that doesn't listen: not ended while it still runs
    let deaf = Process(), marker = homeFolder + "/exchange/deaf"
    try? files.removeItem(atPath: marker)
    deaf.executableURL = URL(fileURLWithPath: "/bin/sh")
    deaf.arguments = ["-c", "trap '' TERM; : > \"$0\"; for i in 1 2 3 4 5 6; do sleep 5; done", marker]
    try? deaf.run()
    spin(until: { files.fileExists(atPath: marker) }, max: 10)
    let early = off { OwnChildren.end(within: 0.5) { _ in true } }
    check("remove: a child still running isn't an end, whatever else is quiet", !early && OwnChildren.pids.contains(deaf.processIdentifier), "\(early) \(OwnChildren.pids)")
    let ended = off { OwnChildren.end(within: 8) { _ in true } }
    check("remove: …it is stopped for good, and only then all has ended", ended && OwnChildren.pids.isEmpty && kill(deaf.processIdentifier, 0) != 0, "\(ended) \(OwnChildren.pids)")

    // a sign-in under way ends with the rest (a stand-in: no Terminal opens)
    Files.readOnly = false
    setUp()
    let sw = AccountSwitcher.shared, savedFind = sw.findClaude, savedMake = sw.makeSignIn, signWork = URL(fileURLWithPath: homeFolder + "/exchange/sign-in")
    let lock = NSLock()
    var opens = 0
    sw.findClaude = { stubPath }
    sw.makeSignIn = { folder, wanted, claude in
        var t = AuthTools.system
        t.mayLaunch = { _, f in f.isReady }
        t.openTerminal = { _ in lock.lock(); opens += 1; lock.unlock(); return true }
        return ClaudeSignIn(folder: AuthFolder(path: folder, isDefault: false), wanted: wanted, timeout: 600, tools: t, claude: claude, confirm: { _ in nil },
                            work: signWork.appendingPathComponent("work"), title: "Sample app", startGrace: 600, terminalProfiles: TerminalProfiles(read: { nil }, write: { _ in }),
                            lateSweep: 0, locks: signWork.appendingPathComponent("locks"), poll: 0.2)
    }
    defer { sw.findClaude = savedFind; sw.makeSignIn = savedMake; sw.drop(z.id) }
    sw.begin(z, key: AccountKey(ann.record), email: ann.email, origin: .settings)
    spin(until: { lock.lock(); defer { lock.unlock() }; return opens == 1 }, max: 20)
    check("remove: (a sign-in is under way)", sw.active != nil && sw.isSigningIn(folder: z.path))
    var quiet: Bool?
    DataRemoval.stop(refresher: QCMenuUsageRefresher(), exchange: SharedUsage(exchange.configuration), closeChat: {}) { quiet = $0 }
    check("remove: a sign-in under way is ended with the rest", sw.active == nil && !sw.isSigningIn(folder: z.path))
    spin(until: { quiet != nil }, max: 12)
    check("remove: …and then all is quiet", quiet == true, "\(String(describing: quiet)) \(OwnChildren.pids)")

    // the question before it: cl_audit is named only when it is on this Mac
    let with = DataRemoval.question(oldChats: 0, keys: false, auditFolder: audit), without = DataRemoval.question(oldChats: 2, keys: true, auditFolder: audit + "-none")
    check("remove: the question says cl_audit stays when it is here", with.contains(" cl_audit, your Claude Code folders, their sign-ins and their other sessions stay;"), with)
    check("remove: …and doesn't name one that isn't", !without.contains("cl_audit") && without.contains(" quits. Your Claude Code folders, ") && without.contains("2 old quick chats") && without.contains("API keys"), without)

    waitingRemoval(store, parts: { parts() }, setUp: { Files.readOnly = false; setUp(); did = []; refuses = [] }, run: run)
}

// ── Remove cl_quick data… and Claude Code's settings: the real files, the real entries ───────────────────────────────────────
private func waitingRemoval(_ store: ProfileStore, parts: () -> DataRemoval.Parts, setUp: () -> Void, run: (DataRemoval) -> Void) {
    let noManaged = Waiting.Managed(file: homeFolder + "/none/managed.json", dropIns: homeFolder + "/none/d", plists: [])
    let paths = WaitingPaths(root: Files.folder.appendingPathComponent("waiting"))
    let auditHelper = homeFolder + "/Library/Application Support/usage-n-uf/waiting/waiting-helper", auditAsk = homeFolder + "/Library/Application Support/usage-n-uf/waiting/ask-helper"
    let version = "2.1.340 (Claude Code)"
    /// cl_quick as it starts, knowing only what its folder holds.
    func started() -> WaitingModel {
        var c = WaitingModel.Config()
        c.paths = paths; c.app = nil; c.watchesWake = false; c.every = 3600; c.settingsEvery = 3600
        c.claude = { "/fake/claude" }; c.version = { _ in version }; c.managed = noManaged
        let m = WaitingModel(config: c)
        m.start(profiles: store.profiles.map { WaitingProfile($0) }); m.lookNow()
        return m
    }
    func file(_ p: Profile) -> String { p.path + "/settings.json" }
    func text(_ p: Profile) -> String { (try? String(contentsOfFile: file(p), encoding: .utf8)) ?? "" }
    /// The commands in the file, by event.
    func commands(_ p: Profile) -> [(event: String, command: String)] {
        let o = files.contents(atPath: file(p)).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
        return (o?["hooks"] as? [String: Any] ?? [:]).flatMap { event, groups in
            (groups as? [[String: Any]] ?? []).flatMap { $0["hooks"] as? [[String: Any]] ?? [] }.compactMap { $0["command"] as? String }.map { (event, $0) }
        }
    }
    /// The events whose entries run a helper.
    func events(_ p: Profile, _ helper: String) -> [String] { commands(p).filter { $0.command.contains(helper) }.map(\.event).sorted() }
    let six = ["Notification", "PostToolBatch", "SessionEnd", "Stop", "StopFailure", "UserPromptSubmit"]
    /// The person's own settings and hooks, on the same events too, and cl_audit's six: the file's text.
    func others(_ p: Profile) -> String {
        try? #"""
        {
          "model": "opus",
          "hooks": {
            "Stop": [{"hooks": [{"type": "command", "command": "say done", "timeout": 5}]}],
            "PermissionRequest": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "/usr/local/bin/my-guard --ask" } ] } ],
            "PreToolUse": [{"matcher": "Edit", "hooks": [{"type": "command", "command": "~/bin/waiting-helper mine"}]}]
          },
          "permissions": {"allow": ["Bash(ls:*)"]}
        }

        """#.write(toFile: file(p), atomically: true, encoding: .utf8)
        _ = try? Waiting.install(helper: auditHelper, log: homeFolder + "/audit.log", folder: WaitingProfile(p).auth, backup: nil, claudeVersion: version)
        return text(p)
    }
    /// Allow in Settings.
    func turnOn(_ m: WaitingModel, _ p: Profile) {
        var on: Bool?
        m.askToTurnOn(p.id); m.allowTurnOn(p.id) { on = $0 }
        spin(until: { on != nil }, max: 15)
        check("remove waiting: (\(p.id): turned on: the six entries and the Ask one)", on == true && events(p, paths.helper) == six && events(p, paths.askHelper) == ["PermissionRequest"] && events(p, auditHelper) == six, "\(commands(p))")
    }
    func turnOff(_ m: WaitingModel, _ p: Profile) {
        var off: Bool?
        m.turnOff(p.id) { off = $0 }
        spin(until: { off != nil }, max: 15)
        check("remove waiting: (\(p.id): turned off: the six stay, as Off leaves them)", off == true && events(p, paths.helper) == six && events(p, paths.askHelper).isEmpty, "\(commands(p))")
    }
    func removing(_ m: WaitingModel) -> DataRemoval {
        var p = parts()
        p.removeWaiting = { DataRemoval.removeWaiting($0, model: m, done: $1) }
        let close = p.closeFolder
        p.closeFolder = { m.stop(); close() }
        return DataRemoval(store.profiles, folders: DataRemoval.otherFolders(than: store.profiles), p)
    }
    func gone(_ name: String, _ r: DataRemoval, _ p: Profile, _ before: String) {
        check("remove waiting: \(name): all of cl_quick's entries are gone, and the file is as it was before them: the person's own hooks and cl_audit's",
              !text(p).contains(paths.root.path) && text(p) == before && events(p, auditHelper) == six && commands(p).count == 9, "\(text(p))")
        check("remove waiting: \(name): and so is cl_quick's folder", r.left.isEmpty && !files.fileExists(atPath: Files.folder.path), "\(r.words)")
    }

    setUp()
    let a = store.profiles[0], z = store.profiles[1]
    // on for one profile, turned off for the other
    var a0 = others(a), z0 = others(z)
    var m = started()
    turnOn(m, a); turnOn(m, z); turnOff(m, z)
    check("remove waiting: (one is on, the other partly there)", m.setupSnapshot[a.id]?.isOn == true && m.setupSnapshot[z.id]?.isOn == false
          && WaitingSetup.state(folder: WaitingProfile(z).auth, paths: paths, profile: WaitingProfile(z).key, app: nil) == .partial)
    var r = removing(m)
    run(r)
    gone("the switch on", r, a, a0); gone("the switch off", r, z, z0)
    check("remove waiting: nothing listens or is on after it", m.listenerSnapshot.isEmpty && m.setupSnapshot.values.allSatisfy { !$0.isOn })

    // the app and its folder dragged away with the entries left behind, cl_quick installed again, never turned on, removed for good; in one
    // folder the Ask entry and some of the six are left, and one of them sits in a group with a hook the person put there
    setUp(); a0 = others(a); z0 = others(z)
    m = started(); turnOn(m, a); turnOn(m, z); turnOff(m, z); m.stop()
    let settings = ClaudeSettings(folder: WaitingProfile(a).auth)
    _ = try? settings.apply(settings.plan(["Notification", "SessionEnd"].map { e in
        .remove(["hooks", .key(e)], where: { "\($0)".contains(paths.helper) }, prune: true) }), backup: nil)
    let mine = ClaudeSettings.Value.object([.init("type", .string("command")), .init("command", .string("say mixed"))])
    let at = (((try? settings.value())?["hooks"] as? [String: Any])?["StopFailure"] as? [Any])?.firstIndex { "\($0)".contains(paths.helper) } ?? 0
    _ = try? settings.apply(settings.plan([.append(["hooks", "StopFailure", .index(at), "hooks"], mine)]), backup: nil)
    try? files.removeItem(at: Files.folder)
    store.save([a, z])
    m = started()
    check("remove waiting: (installed again: on for nobody, the entries still there)", m.setupSnapshot.values.allSatisfy { !$0.isOn } && events(a, paths.helper) == ["PostToolBatch", "Stop", "StopFailure", "UserPromptSubmit"]
          && events(a, paths.askHelper) == ["PermissionRequest"] && events(z, paths.helper) == six, "\(m.setupSnapshot) \(commands(a))")
    r = removing(m)
    run(r)
    gone("installed again", r, z, z0)
    check("remove waiting: installed again, partly there: cl_quick's are gone, the hook beside one of them and all the others stay",
          !text(a).contains(paths.root.path) && events(a, auditHelper) == six && commands(a).filter { $0.command == "say mixed" }.map(\.event) == ["StopFailure"] && commands(a).count == 10 && r.left.isEmpty, "\(commands(a)) \(r.words)")

    // cl_audit's own Ask entry took the place of cl_quick's: it stays; a folder taken out of cl_quick is cleaned too
    setUp(); _ = others(a); z0 = others(z)
    m = started(); turnOn(m, a); turnOn(m, z); m.stop()
    _ = try? Waiting.Ask.install(helper: auditAsk, ask: homeFolder + "/audit-ask", folder: WaitingProfile(a).auth, backup: nil, claudeVersion: version)
    store.save([a])
    m = started()
    r = removing(m)
    check("remove waiting: (the folder that is no profile any more is looked at)", r.left.contains { if case .waiting(let p) = $0 { return WaitingProfile(p).key == WaitingProfile(z).key }; return false })
    run(r)
    check("remove waiting: another program's Ask entry stays, cl_quick's six are gone", events(a, auditAsk) == ["PermissionRequest"] && events(a, paths.helper).isEmpty && events(a, auditHelper) == six && r.left.isEmpty, "\(commands(a)) \(r.words)")
    gone("a folder taken out of cl_quick", r, z, z0)

    // a settings file that is a link is never written: with cl_quick's entries in it that is said and its folder stays; without, it is fine
    setUp(); a0 = others(a); _ = others(z)
    m = started(); turnOn(m, z)
    for p in [a, z] {
        try? files.moveItem(atPath: file(p), toPath: p.path + "/linked.json")
        try? files.createSymbolicLink(atPath: file(p), withDestinationPath: p.path + "/linked.json")
    }
    let linked = text(z)
    r = removing(m)
    run(r)
    check("remove waiting: a settings file it may not write: said for that profile alone, and the folder its entries run from stays",
          r.left == [.waiting(z), .folder] && files.fileExists(atPath: paths.helper) && text(z) == linked && text(a) == a0, "\(r.words)")
    try? files.removeItem(atPath: file(z)); try? files.moveItem(atPath: z.path + "/linked.json", toPath: file(z))
    run(r)
    check("remove waiting: …and Try Again takes them out once it may", r.left.isEmpty && events(z, paths.helper).isEmpty && events(z, paths.askHelper).isEmpty && events(z, auditHelper) == six, "\(r.words) \(commands(z))")
}
