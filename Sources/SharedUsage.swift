// SharedUsage: cl_quick's side of the readings this Mac's usage readers share, over cl_kit's AgentUsageExchange (agent-usage's contract,
// version 2, through its minimal library). cl_quick writes what Claude Code told it under its own folder and looks at what cl_audit
// (or the `nuf-ai-usage` command) wrote under theirs, so that both show the same numbers and Claude Code is asked once for them.
// cl_quick needs none of them: with nothing there it works as it does alone, and says nothing about it.
//
//   its own     ~/Library/Application Support/cl_quick/readings/v2/claude/anthropic/s-<16 hex>.json   (goes with Remove…)
//   cl_audit's  ~/Library/Application Support/usage-n-uf/readings/v2/…                                (only read, never made)
//   the command's  <this user's temporary folder>/n-uf-au/v2/cli/readings/v2/…                        (only read, never made)
//
// A record holds an opaque key of the account and its organisation, shares, reset times and when they were read; no address, name,
// path or word of a chat. Only numbers proven to be one account's are written, by the kit's one check (AccountBracket): the folder's
// record names the same account id and organisation id before `claude` starts and after it answered, `claude` itself says that account's
// address and organisation, and no other folder's account goes by the same two. Any other numbers stay in cl_quick, shown for the
// folder they came from as before. Nothing here takes a sign-in, a token or a callback that could give one.
//
// The kit's exchange does the reading, the writing, the asking and the telling, off the main thread. What is cl_quick's own is here:
// which places are looked at, when, in what order, and what the store is told (on the main thread).

import AgentUsageExchange
import ClaudeAuth
import Foundation
import ProfileCore
import quick_ui

/// What the exchange knows of the seat signed in to a profile's folder.
struct SharedReading: Equatable {
    /// The account the folder's record named when it was looked up: it is shown for no other.
    var account: AccountKey
    /// The seat's opaque key.
    var seat: SeatKey
    /// The pick from every record of the seat, cl_quick's own among them.
    var reading: UsageResult
    /// When the newest numbers cl_quick itself wrote there were read; nil: it has none there.
    var sharedAt: Date?
}

final class SharedUsage {
    /// The running app's. (The notices' name begins as cl_audit's does: "local.n-uf.agent-usage.changed".)
    static let shared = SharedUsage(.init(owner: Files.folder, peers: peers, notificationPrefix: "local.n-uf", isReadOnly: Files.readOnly),
                                    writes: { !Files.readOnly })

    /// The other programs' folders, only ever read: cl_audit's and the command's.
    static var peers: [URL] {
        [URL(fileURLWithPath: expand("~/Library/Application Support/usage-n-uf"), isDirectory: true), UsageExchange.Configuration.commandFolder].compactMap { $0 }
    }

    let configuration: UsageExchange.Configuration
    private let exchange: UsageExchange
    /// Nothing is written, and no coordinated ask made, while this says no (pictures and checks).
    private let writes: () -> Bool
    /// cl_quick wrote a reading (the exchange has told the other programs; the checks count it).
    var wrote: () -> Void = {}

    /// What is under way (Remove cl_quick data… waits for it: a write that came after would make the folder again).
    private let work = DispatchGroup()
    private let lock = NSLock()
    private var closed = false
    private var lookWaiting = false
    /// The last look or write asked for: the next one waits for it, so that a chat's reports go out in the order they came.
    private var last: Task<Void, Never>?
    private var following: Task<Void, Never>?

    /// The configuration's reader of folders' records stays the exchange's own: a look through FolderRecords.reader that found another
    /// account would take the news from the one who tells it (FolderRecords.look).
    init(_ configuration: UsageExchange.Configuration, writes: @escaping () -> Bool = { true }) {
        self.configuration = configuration; self.writes = writes
        exchange = UsageExchange(configuration)
    }

    /// Looks again whenever a program wrote a reading, this one too, until `close`. One notice that is missed does no harm: every
    /// look goes to the files. Main thread.
    func follow(_ store: ProfileStore) {
        guard following == nil else { return }
        let changes = exchange.changes
        following = Task { @MainActor [weak self] in for await _ in changes { self?.look(store) } }
    }

    /// Starts nothing more and writes nothing more; what is under way ends by itself.
    func close() {
        guard locked({ () -> Bool in if closed { return false }; closed = true; work.enter(); return true }) else { return }
        Task { await self.exchange.close(); self.work.leave() }
    }
    /// Waits for what is under way, `seconds` at most; false when something still is. Not on the main thread.
    func settle(_ seconds: TimeInterval) -> Bool { work.wait(timeout: .now() + seconds) == .success }

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }
    private var isOpen: Bool { locked { !closed } }

    /// `body` off the main thread, counted as under way until it ends; false: closed, nothing was started. What it gives back is then
    /// done on the main thread, by itself (not waited for: whoever waits may be the main thread). `inTurn`: after every other one
    /// that was, in the order asked for.
    @discardableResult
    private func start(inTurn: Bool = true, _ body: @escaping () async -> (() -> Void)?) -> Bool {
        // (entered under the lock, so a `settle` after `close` sees everything that started)
        locked {
            if closed { return false }
            work.enter()
            let before = inTurn ? last : nil
            let task = Task.detached(priority: .utility) {
                await before?.value
                if let then = await body() { DispatchQueue.main.async(execute: DispatchWorkItem(block: then)) }
                self.work.leave()
            }
            if inTurn { last = task }
            return true
        }
    }

    // MARK: looking

    /// What the exchange knows now of every enabled profile's account, into the store. Files only: nothing is asked. Main thread.
    /// (Whose numbers are whose is still told with every profile's folder, a disabled one's too: `folders`.)
    func look(_ store: ProfileStore = .shared) {
        // (one look waiting its turn is enough for any number of notices)
        let profiles = store.profiles.enabled
        guard !profiles.isEmpty, locked({ () -> Bool in if closed || lookWaiting { return false }; lookWaiting = true; return true }) else { return }
        start {
            self.locked { self.lookWaiting = false }
            var seen: [(String, SharedReading?)] = []
            for p in profiles { seen.append((p.id, await self.see(p.path))) }
            // (one disabled meanwhile is left as it was)
            return { [seen] in for (id, s) in seen where store.profile(id)?.enabled == true { store.share(id, s) } }
        }
    }

    /// The seat a folder is on now, by the library and by cl_quick's own look at the same record; nil: not known for sure.
    private func seat(_ path: String) async -> (seat: SeatKey, account: AccountKey)? {
        guard let a = ClaudeFolder.account(path), let id = a.accountID, let organization = a.organizationID, let key = AccountKey(a),
              let seat = try? await exchange.seat(of: ClaudeFolder.auth(path)).seatKey,
              seat == (try? await exchange.seatKey(for: .account(vendor: "anthropic", id: id, organization: organization))) else { return nil }
        return (seat, key)
    }

    private func see(_ path: String) async -> SharedReading? {
        let fresh = Duration.seconds(QuickChatLevel.ages.freshFor)
        guard let on = await seat(path), let all = try? await exchange.peek(on.seat, maxAge: fresh) else { return nil }
        let own = try? await exchange.peek(on.seat, maxAge: fresh, scope: .own)
        return SharedReading(account: on.account, seat: on.seat, reading: all, sharedAt: [own?.fiveHour, own?.week].compactMap { $0?.observedAt.date }.max())
    }

    /// The Claude Code folders on this Mac: the usual places and the profiles'.
    private func folders(_ profiles: [Profile]) -> [AuthFolder] { (ClaudeFolder.found() + profiles.map(\.path)).map(ClaudeFolder.auth) }

    /// How many accounts one program's records are of, as the library reads them; it throws when it can't. A look of its own (Diagnostics),
    /// at that folder alone, by an owner nobody can write as: an owner's own folder is left out of what it looks at.
    static func accounts(in folder: URL, home: String, clock: @escaping @Sendable () -> Date) async throws(AgentUsageError) -> Int {
        let look = UsageExchange(.init(owner: URL(fileURLWithPath: "/var/empty"), peers: [folder], home: home, notificationPrefix: "local.n-uf", isReadOnly: true, clock: clock))
        let seats: PeerSeats
        do { seats = try await look.peerSeats() } catch { await look.close(); throw error }
        await look.close()
        return Set(seats.seats.map(\.seatKey)).count
    }

    // MARK: writing what a chat's claude said

    /// What a chat's `claude` said of its account's limits, with what is needed to show whose they are.
    struct Measurement: Equatable {
        /// The chat's profile: nothing is written for one that is disabled by then.
        var profileID: String
        /// The folder's record as that `claude` started.
        var bracket: AccountBracket
        /// Its own word on who it is.
        var word: SignedInAccount?
        var meters: [ClaudeMeter]
        /// `.ok` with meters, else why there are none, and where it failed.
        var outcome = SourceCheck.Outcome.ok
        var stage: String?
        var at: Date

        func record(_ seat: SeatKey) -> UsageRecord? {
            outcome == .ok ? .claude(seat, meters: meters, at: at) : .failed(seat, outcome: outcome, stage: stage, at: at)
        }
    }

    /// Writes it for the other programs when its account is proven, and drops it when it isn't, or when its profile is disabled by the
    /// time its turn has come. Main thread.
    func publish(_ m: Measurement, store: ProfileStore = .shared) {
        guard writes(), store.profile(m.profileID)?.enabled == true else { return }
        let profiles = store.profiles
        start {
            // the third look at the record is now; the library looks once more right before the file takes the old one's place
            guard case .proven(let proof)? = try? await self.exchange.verify(m.bracket, said: m.word, others: self.folders(profiles)),
                  let record = m.record(proof.seat), store.isEnabled(m.profileID),
                  case .published? = try? await self.exchange.publish(record, verifiedBy: proof) else { return nil }
            return { self.wrote(); self.look(store) }
        }
    }

    // MARK: asking, once for everyone

    /// How a profile's numbers may be asked for.
    enum Route: Equatable {
        /// With the other programs, for this seat.
        case together(SeatKey)
        /// By cl_quick alone, for its own eyes: the account can't be told for sure, or nothing is written here.
        case alone
    }

    /// Looks at the exchange for one profile first (the store has it as `done` comes, on the main thread) and says how it may be asked.
    func prepare(_ p: Profile, _ store: ProfileStore, done: @escaping (Route) -> Void) {
        guard writes() else { done(.alone); return }
        let profiles = store.profiles
        let started = start {
            let s = await self.see(p.path)
            let tells = await self.canTell(p.path, others: self.folders(profiles))
            // (asked together at every try: an ask that couldn't show its account, or showed another, was that ask's alone)
            let route: Route = s.flatMap { tells ? .together($0.seat) : nil } ?? .alone
            return {
                if store.profile(p.id)?.enabled == true { store.share(p.id, s) }          // (not one disabled meanwhile)
                done(route)
            }
        }
        if !started { done(.alone) }
    }

    /// Whether an ask could prove its account at all: would the word of a `claude` that says just what the folder's record says?
    func canTell(_ path: String, others: [AuthFolder]) async -> Bool {
        guard let bracket = try? await exchange.bracket(ClaudeFolder.auth(path)), let record = bracket.before,
              case .proven? = try? await exchange.verify(bracket, said: SignedInAccount(email: record.email, organizationName: record.organizationName, origin: .process),
                                                         others: others) else { return false }
        return true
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
    /// levels.json too, as `done` comes on the main thread. A profile disabled meanwhile is asked for no more: what comes for it is kept
    /// nowhere here, and that is no failure (`.held`).
    func ask(_ p: Profile, seat: SeatKey, claude: String, maxAge: TimeInterval, force: Bool, limit: TimeInterval, _ store: ProfileStore,
             done: @escaping (Outcome) -> Void) {
        let started = start(inTurn: false) {
            let began = Date()
            // another program's ask is waited for as long as one of cl_quick's own may take, half a second at a time (an ask that ended in
            // between is known by its check, seconds old: it isn't made again); cl_quick's own ask gets what that wait left of `limit`
            var request = RefreshRequest(.claudeCode(claude: claude, folder: ClaudeFolder.auth(p.path)), seat: seat, maxAge: .seconds(maxAge),
                                         isManual: force, wait: .milliseconds(500))
            var r: UsageResult?
            repeat {
                guard store.isEnabled(p.id) else { break }
                request.timeout = .seconds(max(1, limit - Date().timeIntervalSince(began)))
                r = try? await self.exchange.refresh(request)
            } while r?.refresh == .inProgress && self.isOpen && Date().timeIntervalSince(began) < limit
            guard store.isEnabled(p.id) else { return { [r] in if r?.published == true { self.wrote() }; done(.held) } }
            let s = await self.see(p.path)
            // the answer cl_quick itself got, for levels.json: never what another program found (its own record; the result, when that
            // couldn't be written: the ask was made under the lock, so what is that new and Claude Code's there is its own)
            var own: UsageResult?
            if r?.refresh == .refreshed { own = r?.published == true ? try? await self.exchange.peek(seat, maxAge: .seconds(maxAge), scope: .own) : r }
            return { [r, own] in
                if r?.published == true { self.wrote() }
                guard store.profile(p.id)?.enabled == true else { done(.held); return }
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
    private static func outcome(_ r: UsageResult?, since: Date) -> Outcome {
        guard let r else { return .none(.other) }
        switch r.refresh {
        case .refreshed: return .numbers
        case .deferred, .inProgress: return .held
        // (another program asked meanwhile: what it found is what there is)
        case .reused where r.asked?.failure == nil || QuickChatLevel(r)?.at.map({ $0 > since }) == true: return .numbers
        default: return .none(r.asked?.failure ?? .other)
        }
    }
}

extension UsageResult {
    /// The plan's own two windows (a model's own week isn't shown in cl_quick), where they are shares.
    var fiveHour: UsageWindow? { share(UsageWindow.fiveHour) }
    var week: UsageWindow? { share(UsageWindow.weekly) }
    private func share(_ id: String) -> UsageWindow? { window(id).flatMap { $0.window.unit == "percent" ? $0.window : nil } }

    /// The latest word on asking Claude Code.
    var asked: SourceCheck? { check(.claudeCode) }
    /// Until when Claude Code isn't to be asked, by Claude's own word to any of the user's programs; nil: it may be.
    func busyUntil(_ now: Date) -> Date? { busyUntil(.claudeCode, now: now) }
}

extension SourceCheck {
    /// Why it brought no numbers, in the menu's words; nil: it brought some, or is still under way.
    var failure: QCReadFailure? {
        switch outcome {
        case .ok, .inProgress: return nil
        case .empty, .noPlan: return .noNumbers
        default: return failureStage == "timeout" ? .noAnswer : .other
        }
    }
}

extension ClaudeMeter {
    /// `get_usage`'s answer as meters. A window with neither a share nor a reset said nothing; a 5-hour one at 0% with no reset hasn't
    /// started; a plan without one says so.
    static func of(_ u: ClaudeLimits) -> [ClaudeMeter] {
        func meter(_ limit: Limit, _ w: ClaudeLimits.Window?) -> ClaudeMeter? {
            guard let w, w.used != nil || w.resets != nil || w.locked else { return nil }
            let idle = limit == .fiveHour && w.used == 0 && w.resets == nil
            return ClaudeMeter(limit, state: idle ? .idle : .active, usedPercent: w.used, resetsAt: w.resets, refusal: w.locked ? RefusalReason(word: w.reason) : nil)
        }
        let five = u.noFiveHour ? ClaudeMeter(.fiveHour, state: .inapplicable) : meter(.fiveHour, u.fiveHour)
        return [five, meter(.weekly, u.week)].compactMap { $0 }
    }

    /// What Claude Code says by itself after an answer (rate_limit_event), its share a fraction; nil: it isn't about one of the plan's
    /// two windows, or says nothing of it.
    static func of(event type: String?, used: Double?, status: String?, resets: Date?) -> ClaudeMeter? {
        guard let limit: Limit = type == "five_hour" ? .fiveHour : type == "seven_day" ? .weekly : nil else { return nil }
        let refused = status == "rejected"
        guard used != nil || resets != nil || refused else { return nil }
        return ClaudeMeter(limit, usedPercent: used.map { $0 * 100 }, resetsAt: resets, refusal: refused ? (limit == .fiveHour ? .fiveHourLimit : .weeklyLimit) : nil)
    }
}
