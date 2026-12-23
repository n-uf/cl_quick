// UsageExchange: cl_quick's side of the readings this Mac's usage readers share (agent-usage's contract, version 2, through
// UsageCore.swift). cl_quick writes what Claude Code told it under its own folder and looks at what cl_audit (or the
// `nuf-ai-usage` command) wrote under theirs, so that both show the same numbers and Claude Code is asked once for them. cl_quick
// needs none of them: with nothing there it works as it does alone, and says nothing about it.
//
//   its own     ~/Library/Application Support/cl_quick/readings/v2/claude/anthropic/s-<16 hex>.json   (goes with Remove…)
//   cl_audit's  ~/Library/Application Support/usage-n-uf/readings/v2/…                                (only read, never made)
//   the command's  <this user's temporary folder>/n-uf-au/v2/cli/readings/v2/…                        (only read, never made)
//
// A record holds an opaque key of the account and its organisation, shares, reset times and when they were read; no address, name,
// path or word of a chat. Only numbers proven to be one account's are written: the folder's record names the same account id and
// organisation id before `claude` starts and after it answered, `claude` itself says that account's address and organisation, and no
// other folder's account goes by the same two (QCSeatBracket). Any other numbers stay in cl_quick, shown for the folder they came
// from as before.
//
// Everything here that reads a file or waits runs off the main thread; the store is told on it.

import ClaudeAuth
import Foundation
import ProfileCore
import Runs

/// What the exchange knows of the seat signed in to a profile's folder.
struct SharedReading: Equatable {
    /// The account the folder's record named when it was looked up: it is shown for no other.
    var account: AccountKey
    /// The seat's opaque key.
    var seat: String
    /// The pick from every record of the seat, cl_quick's own among them.
    var reading: AIUsage.Reading
    /// When the newest numbers cl_quick itself wrote there were read; nil: it has none there.
    var sharedAt: Date?
}

/// Whose a running claude's numbers are, by three looks that must agree.
enum QCSeatBracket {
    /// The account and organisation ids the numbers belong to; nil when it isn't proven. `before`: the folder's record just before
    /// the process started; `word`: what the process said of itself; `after`: the record now; `others`: the records of the other
    /// folders on this Mac.
    static func verified(before: SignedInAccount?, word: SignedInAccount?, after: SignedInAccount?, others: [SignedInAccount])
        -> (account: String, organization: String)? {
        guard let before, let then = ids(before), let now = after.flatMap(ids), then == now,
              word?.origin == .process, sameWords(before, word), !hasTwin(before, among: others) else { return nil }
        return then
    }

    /// Whether the folder's account could be told from the process's word at all: it has both ids and both words, and no other
    /// folder has the same words under other ids.
    static func canTell(_ record: SignedInAccount?, others: [SignedInAccount]) -> Bool {
        guard let record, ids(record) != nil, record.email != nil, record.organizationName != nil else { return false }
        return !hasTwin(record, among: others)
    }

    static func ids(_ a: SignedInAccount) -> (account: String, organization: String)? {
        guard let account = a.accountID, let organization = a.organizationID else { return nil }
        return (plain(account), plain(organization))
    }
    /// An id's case counts unless it is a UUID.
    private static func plain(_ id: String) -> String { UUID(uuidString: id) == nil ? id : id.lowercased() }

    /// The same address (case doesn't count) and organisation name; one side without either can't be compared.
    private static func sameWords(_ a: SignedInAccount, _ b: SignedInAccount?) -> Bool {
        guard let e = a.email?.lowercased(), let n = a.organizationName, let b else { return false }
        return b.email?.lowercased() == e && b.organizationName == n
    }
    private static func hasTwin(_ a: SignedInAccount, among others: [SignedInAccount]) -> Bool {
        others.contains { o in
            guard sameWords(a, o) else { return false }
            guard let theirs = ids(o), let its = ids(a) else { return true }          // not known to be the same seat: counts as another
            return theirs != its
        }
    }
}

final class UsageExchange {
    /// Posted, with nothing in it, by each program after it wrote a reading, so the others look again. One that is missed does no
    /// harm: every look goes to the files.
    static let changed = Notification.Name("local.n-uf.agent-usage.changed")

    struct Place {
        /// cl_quick's own folder, where alone it writes, and the others', which are only read.
        var owner: String
        var peers: [String]
        var home: String

        static var app: Place {
            Place(owner: Files.folder.path, peers: [expand("~/Library/Application Support/usage-n-uf")] + (temporary.map { [$0 + "/n-uf-au/v2/cli"] } ?? []),
                  home: NSHomeDirectory())
        }
        /// The system's temporary folder for this user, as every program of theirs finds it (never $TMPDIR).
        private static var temporary: String? {
            var buffer = [CChar](repeating: 0, count: 1024)
            let n = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
            guard n > 1, n <= buffer.count else { return nil }
            return (String(cString: buffer) as NSString).standardizingPath
        }
    }

    static let shared = UsageExchange(place: .app, writes: { !Files.readOnly })

    let place: Place
    /// Nothing is written, and no coordinated ask made, while this says no (pictures and checks).
    private let writes: () -> Bool
    /// Tells the other programs there is something new (UsageExchange.post in the running app, which alone sets it).
    var tell: () -> Void = {}

    /// Looks and writes, one after the other, so that a chat's reports go out in the order they came.
    private let queue = DispatchQueue(label: "cl_quick.usage-exchange", qos: .utility)
    /// What is under way (Remove cl_quick data… waits for it: a write that came after would make the folder again).
    private let work = DispatchGroup()
    private let lock = NSLock()
    private var closed = false
    private var lookWaiting = false
    /// Seats whose `claude` answered without words that prove the account: asked without the exchange from then on.
    private var untold: Set<String> = []

    init(place: Place, writes: @escaping () -> Bool = { true }) { self.place = place; self.writes = writes }

    static func post() { DistributedNotificationCenter.default().postNotificationName(changed, object: nil, userInfo: nil, deliverImmediately: true) }

    /// Starts nothing more and writes nothing more; what is under way ends by itself.
    func close() { lock.lock(); closed = true; lock.unlock() }
    /// Waits for what is under way, `seconds` at most; false when something still is. Not on the main thread.
    func settle(_ seconds: TimeInterval) -> Bool { work.wait(timeout: .now() + seconds) == .success }

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }
    private var isOpen: Bool { locked { !closed } }

    /// `body` off the main thread, counted as under way until it ends; false: closed, nothing was started.
    @discardableResult
    private func start(on queue: DispatchQueue, _ body: @escaping () -> Void) -> Bool {
        // (entered under the lock, so a `settle` after `close` sees everything that started)
        guard locked({ () -> Bool in if closed { return false }; work.enter(); return true }) else { return false }
        queue.async { body(); self.work.leave() }
        return true
    }

    // MARK: looking

    /// What the exchange knows now of every profile's account, into the store. Files only: nothing is asked. Main thread.
    func look(_ store: ProfileStore = .shared) {
        // (one look waiting its turn is enough for any number of notices)
        guard !store.profiles.isEmpty, locked({ () -> Bool in if closed || lookWaiting { return false }; lookWaiting = true; return true }) else { return }
        let profiles = store.profiles
        start(on: queue) {
            self.locked { self.lookWaiting = false }
            let seen = profiles.map { ($0.id, self.see($0.path)) }
            DispatchQueue.main.async { for (id, s) in seen { store.share(id, s) } }
        }
    }

    private func configDir(_ path: String) -> String? { ClaudeFolder.isDefault(path) ? nil : path }

    /// The seat a folder is on now, by the library and by cl_quick's own look at the same record; nil: not known for sure.
    private func seat(_ path: String) -> (seat: String, account: AccountKey)? {
        guard let a = ClaudeFolder.account(path), let ids = QCSeatBracket.ids(a), let key = AccountKey(a),
              let seat = AIUsage.folderSeat(configDir: configDir(path), home: place.home),
              seat == AIUsage.seatKey(account: ids.account, organization: ids.organization) else { return nil }
        return (seat, key)
    }

    private func see(_ path: String, now: Date = Date()) -> SharedReading? {
        guard let on = seat(path), let all = AIUsage.peek(seat: on.seat, owner: place.owner, peers: place.peers, maxAge: QuickChatLevel.ages.freshFor, now: now)
        else { return nil }
        let own = AIUsage.peek(seat: on.seat, owner: place.owner, peers: [], maxAge: QuickChatLevel.ages.freshFor, now: now)
        return SharedReading(account: on.account, seat: on.seat, reading: all, sharedAt: [own?.fiveHour, own?.week].compactMap { $0?.observedAt }.max())
    }

    /// The accounts of the other folders on this Mac: the usual places and the profiles'.
    private func others(than path: String, profiles: [String]) -> [SignedInAccount] {
        func real(_ p: String) -> String { URL(fileURLWithPath: expand(p)).resolvingSymlinksInPath().path }
        var seen: Set<String> = [real(path)]
        return (ClaudeFolder.found() + profiles).filter { seen.insert(real($0)).inserted }.compactMap(ClaudeFolder.account)
    }

    // MARK: writing what a chat's claude said

    /// What a chat's `claude` said of its account's limits, with what is needed to show whose they are.
    struct Measurement {
        var folder: String
        /// The folder's record as that `claude` started, and its own word.
        var before: SignedInAccount?
        var word: SignedInAccount?
        var meters: [AIUsage.Meter]
        /// "ok" with meters, else why there are none ("empty", "no_plan", "invalid_response"), and where it failed.
        var outcome = "ok"
        var stage: String?
        var at: Date
    }

    /// Writes it for the other programs when its account is proven, and drops it when it isn't. Main thread.
    func publish(_ m: Measurement, store: ProfileStore = .shared) {
        guard writes() else { return }
        let profiles = store.profiles.map(\.path)
        start(on: queue) {
            // the third look at the record is now; the library looks once more right before the file takes the old one's place
            guard let ids = QCSeatBracket.verified(before: m.before, word: m.word, after: ClaudeFolder.account(m.folder),
                                                   others: self.others(than: m.folder, profiles: profiles)),
                  let seat = AIUsage.seatKey(account: ids.account, organization: ids.organization),
                  AIUsage.observe(AIUsage.record(seat: seat, meters: m.meters, outcome: m.outcome, stage: m.stage, at: m.at),
                                  owner: self.place.owner, configDir: self.configDir(m.folder), home: self.place.home, now: Date()) else { return }
            DispatchQueue.main.async { self.tell(); self.look(store) }
        }
    }

    // MARK: asking, once for everyone

    /// How a profile's numbers may be asked for.
    enum Route: Equatable {
        /// With the other programs, for this seat.
        case together(String)
        /// By cl_quick alone, for its own eyes: the account can't be told for sure, or nothing is written here.
        case alone
    }

    /// Looks at the exchange for one profile first (the store has it as `done` comes, on the main thread) and says how it may be asked.
    func prepare(_ p: Profile, _ store: ProfileStore, done: @escaping (Route) -> Void) {
        guard writes() else { done(.alone); return }
        let profiles = store.profiles.map(\.path)
        let started = start(on: queue) {
            let s = self.see(p.path)
            let tells = QCSeatBracket.canTell(ClaudeFolder.account(p.path), others: self.others(than: p.path, profiles: profiles))
            let route: Route = s.flatMap { s in tells && !self.locked { self.untold.contains(s.seat) } ? .together(s.seat) : nil } ?? .alone
            DispatchQueue.main.async { store.share(p.id, s); done(route) }
        }
        if !started { done(.alone) }
    }

    /// What a coordinated ask came to.
    enum Outcome: Equatable {
        /// Numbers are there: Claude Code's answer, or what another program found meanwhile.
        case numbers
        /// Not asked: Claude said to wait, or another program is still asking.
        case held
        case none(QCReadFailure)
    }

    /// Asks Claude Code for a seat's numbers, once among all this user's programs. The store has the result, cl_quick's own numbers in
    /// levels.json too, as `done` comes on the main thread.
    func ask(_ p: Profile, seat: String, claude: String, maxAge: TimeInterval, force: Bool, limit: TimeInterval, _ store: ProfileStore,
             done: @escaping (Outcome) -> Void) {
        let place = place
        let started = start(on: .global(qos: .utility)) {
            let began = Date()
            // another program's ask is waited for as long as one of cl_quick's own may take, two seconds at a time, so that `close`
            // is heard meanwhile (an ask that ended in between is known by its check, seconds old: it isn't made again)
            let ask = AIUsage.Ask(claude: claude, configDir: self.configDir(p.path), home: place.home, seat: seat, maxAge: maxAge, force: force,
                                  wait: 2, timeout: limit)
            var r: AIUsage.Reading?
            repeat { r = AIUsage.refresh(ask, owner: place.owner, peers: place.peers, now: Date()) }
            while r?.refresh == "in_progress" && self.isOpen && Date().timeIntervalSince(began) < limit
            if r?.published == true { self.tell() }
            if r?.degraded == "identity_changed", self.seat(p.path)?.seat == seat { self.locked { _ = self.untold.insert(seat) } }
            let s = self.see(p.path)
            // the answer cl_quick itself got, for levels.json: never what another program found (its own record; the result, when that
            // couldn't be written: the ask was made under the lock, so what is that new and Claude Code's there is its own)
            var own: AIUsage.Reading?
            if r?.refresh == "refreshed" { own = r?.published == true ? AIUsage.peek(seat: seat, owner: place.owner, peers: [], maxAge: maxAge, now: Date()) : r }
            DispatchQueue.main.async {
                store.share(p.id, s)
                if let own, let account = ClaudeFolder.account(p.path), let s, s.seat == seat, AccountKey(account) == s.account {
                    var l = store.base(p.id, for: account) ?? QuickChatLevel()
                    if l.take(own, since: began) { store.record(p.id, account: account, l) }
                }
                done(Self.outcome(r, since: began.addingTimeInterval(-maxAge)))
            }
        }
        if !started { done(.held) }
    }

    /// `since`: numbers read after it are recent enough for whoever asked.
    private static func outcome(_ r: AIUsage.Reading?, since: Date) -> Outcome {
        guard let r else { return .none(.other) }
        switch r.refresh {
        case "refreshed": return .numbers
        case "deferred", "in_progress": return .held
        // (another program asked meanwhile: what it found is what there is)
        case "reused" where r.asked?.failure == nil || QuickChatLevel(r)?.at.map({ $0 > since }) == true: return .numbers
        default: return .none(r.asked?.failure ?? .other)
        }
    }
}

extension AIUsage.Reading.Check {
    /// Why it brought no numbers, in the menu's words; nil: it brought some, or is still under way.
    var failure: QCReadFailure? {
        switch outcome {
        case "ok", "in_progress": return nil
        case "empty", "no_plan": return .noNumbers
        default: return failureStage == "timeout" ? .noAnswer : .other
        }
    }
}

extension AIUsage.Meter {
    /// `get_usage`'s answer as meters. A window with neither a share nor a reset said nothing; a 5-hour one at 0% with no reset hasn't
    /// started; a plan without one says so.
    static func of(_ u: ClaudeAsk.Limits) -> [AIUsage.Meter] {
        func meter(_ name: Name, _ w: ClaudeAsk.Window?) -> AIUsage.Meter? {
            guard let w, w.used != nil || w.resets != nil || w.locked else { return nil }
            let idle = name == .fiveHour && w.used == 0 && w.resets == nil
            return AIUsage.Meter(name: name, state: idle ? .idle : .active, used: w.used, resets: w.resets, refused: w.locked, reason: w.reason)
        }
        let five = u.noFiveHour ? AIUsage.Meter(name: .fiveHour, state: .inapplicable) : meter(.fiveHour, u.fiveHour)
        return [five, meter(.week, u.week)].compactMap { $0 }
    }

    /// What Claude Code says by itself after an answer (rate_limit_event), its share a fraction; nil: it isn't about one of the plan's
    /// two windows, or says nothing of it.
    static func of(event type: String?, used: Double?, status: String?, resets: Date?) -> AIUsage.Meter? {
        guard let name: Name = type == "five_hour" ? .fiveHour : type == "seven_day" ? .week : nil else { return nil }
        let refused = status == "rejected"
        guard used != nil || resets != nil || refused else { return nil }
        return AIUsage.Meter(name: name, used: used.map { $0 * 100 }, resets: resets, refused: refused, reason: refused ? name.rawValue + "_limit" : nil)
    }
}
