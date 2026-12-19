// APIKey: a profile's Console API key, so quick chats can also run on the API credit (the Ultra plan includes $200 a month
// for a linked Console organization). Everything here is plain Foundation, with no view and no Security API: what the key
// is kept in is a seam (`APIKeyStoring`), and the only thing that reaches the Keychain is APIKeyStore.swift. This file has
// the in-memory stand-in that every check uses, the words and the masked stand-in of a key, the amounts spent, and what
// each "Use it" setting does.
//
// The key's text lives in the store and in the environment of a `claude` run that is allowed to use it, and nowhere else:
// never in a file, in defaults, in the trail, in a log or in a message. The amounts spent (never the key) and whether the
// key has been seen to work are kept in api-spend.json beside cl_quick's other state.

import Foundation
import ProfileCore

/// When a profile's chats run on its API key (Settings ▸ a profile ▸ API key ▸ Use it).
enum APIKeyUse: String, Codable, CaseIterable, Equatable {
    /// Never: the key is kept, and a chat runs on it only when the chat asks (the full-limit stop's "Use the API key").
    case never
    /// When the plan's limit is full: the default. A chat goes on with the key once the 5-hour or week limit has no room left
    /// and no free way on is offered (Ask on … another profile, Switch to … the standby account); with one, the stop shows it
    /// beside "Use the API key".
    case whenFull
    /// Always: every chat on the profile runs on the key from its first message.
    case always
    // (the words of the choice are the UI module's: QCKeyUse)
}

/// What is known of the key: it hasn't been used yet, it worked, or Claude Code refused it (QCKeyStatus has its words).
enum APIKeyStatus: String, Codable, Equatable {
    case notChecked, works, failed
}

/// Where a key is kept. The real one is the Keychain (APIKeyStore.swift, the only file that touches it); every check uses
/// `MemoryAPIKeyStore`. A profile's key is found by exactly its profile's id: there is no list and no search.
protocol APIKeyStoring: AnyObject {
    /// Keeps `key` (and its masked stand-in) for the profile, replacing any; false when it couldn't be kept.
    func save(_ key: String, profile: String) -> Bool
    /// The key itself. The only call that reads it: a run that is allowed to use it, nothing else.
    func read(profile: String) -> String?
    /// The masked stand-in of the profile's key ("sk-ant-…4f2a"), without reading the key; nil: there is none.
    func masked(profile: String) -> String?
    /// Deletes the profile's key. True when it is gone: deleted, or there was none. False when the Keychain refused.
    func remove(profile: String) -> Bool
}

/// The stand-in store: keys in memory, never anywhere else.
final class MemoryAPIKeyStore: APIKeyStoring {
    private var keys: [String: String] = [:]
    private var log: [(String, String)] = []
    private let lock = NSLock()
    /// What was asked of it, for the checks: ("save"|"read"|"masked"|"remove", profile id), and from which thread a read came.
    var calls: [(String, String)] { lock.lock(); defer { lock.unlock() }; return log }
    private var readsOnMain: [Bool] = []
    /// Whether each read of the key came on the main thread.
    var readThreads: [Bool] { lock.lock(); defer { lock.unlock() }; return readsOnMain }
    init() {}
    private func note(_ what: String, _ profile: String) { lock.lock(); log.append((what, profile)); lock.unlock() }
    func save(_ key: String, profile: String) -> Bool { note("save", profile); lock.lock(); keys[profile] = key; lock.unlock(); return true }
    func read(profile: String) -> String? {
        note("read", profile)
        lock.lock(); defer { lock.unlock() }
        readsOnMain.append(Thread.isMainThread)
        return keys[profile]
    }
    func masked(profile: String) -> String? { note("masked", profile); lock.lock(); defer { lock.unlock() }; return keys[profile].map(APIKeyText.mask) }
    /// A check sets this to make every removal fail, as a Keychain that refuses to delete does: the key stays.
    var refusesRemoval: Bool {
        get { lock.lock(); defer { lock.unlock() }; return refuses }
        set { lock.lock(); refuses = newValue; lock.unlock() }
    }
    private var refuses = false
    func remove(profile: String) -> Bool {
        note("remove", profile)
        lock.lock(); defer { lock.unlock() }
        if refuses { return false }
        keys[profile] = nil
        return true
    }
}

enum APIKeyText {
    static let prefix = "sk-ant-"

    /// What a pasted key is: its text with the blanks around it gone. nil when it can't be a Console API key (no `sk-ant-`
    /// start, too short, a space or a line break inside, anything but printable ASCII).
    static func clean(_ pasted: String) -> String? {
        let t = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix(prefix), t.count >= 20, t.count <= 400 else { return nil }
        guard t.unicodeScalars.allSatisfy({ $0.value > 0x20 && $0.value < 0x7F }) else { return nil }
        return t
    }

    /// The masked stand-in drawn wherever the key is named: the start every key has and the last 4 characters. Never more.
    static func mask(_ key: String) -> String { prefix + "…" + String(key.suffix(4)) }
}

/// The words around the key.
enum APIKeyWords {
    /// "$12.40": dollars and cents, a point for the cents.
    static func money(_ usd: Double) -> String { String(format: "$%.2f", max(0, usd)) }
    /// The menu bar's line under the profile's usage.
    static func menuLine(_ usd: Double) -> String { "API key · \(money(usd)) this month" }
    static let notAKey = "That doesn't look like a Console API key. It starts with sk-ant-."
    static let couldNotKeep = "The key couldn't be kept in the Keychain."
    /// A delete the Keychain refused: the key is still there, and the card says so.
    static let couldNotRemove = "The key couldn't be removed from the Keychain."
    /// The same, for a profile that is being removed (its card is gone): where the key is, so it can be deleted by hand.
    static func leftInKeychain(profile: String) -> String {
        "The key of \(profile) is still in the Keychain, under the name \"cl_quick API key\". You can delete it there."
    }
    /// Remove cl_quick data's line for a key that stayed.
    static func couldNotRemove(profile: String) -> String { "The API key of \(profile) couldn't be removed from the Keychain." }
    static let tag = "API key"
    /// The footer's last piece on an answer that ran on the key.
    static let footer = "API key"
    static let useLink = "Use the API key"
    /// A chat that ran on the key and Claude Code refused it.
    static let keyDidNotWork = "The API key didn't work."
    static let checkInSettings = "Check it in Settings."
    static let keyUnreadable = "cl_quick couldn't read the API key."

    /// The once-only note at the start of a chat that runs on the key from its first message ("Always").
    static func startNote(profile: String) -> String { "This chat runs on the API key, as set for \(profile) in Settings." }

    /// The note where a chat goes on with the key because the plan is full.
    static func fullNote(_ window: HeldBack.Window?) -> String {
        let which: String
        switch window {
        case .fiveHour?: which = "5-hour limit"
        case .week?: which = "weekly limit"
        default: which = "limit"
        }
        return "Your plan's \(which) is full. This chat goes on with the API key."
    }
}

/// The amounts spent through the key and whether it has been seen to work, per profile, as api-spend.json keeps them.
struct APIKeyLedger: Codable, Equatable {
    struct Entry: Codable, Equatable {
        var status: APIKeyStatus = .notChecked
        /// Dollars by calendar month ("2026-12").
        var months: [String: Double] = [:]
    }
    var profiles: [String: Entry] = [:]

    static let monthsKept = 12

    /// "2026-12": the calendar month in the Mac's own calendar and time zone.
    static func month(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: d)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    func status(_ profile: String) -> APIKeyStatus { profiles[profile]?.status ?? .notChecked }
    func spent(_ profile: String, month: String) -> Double { profiles[profile]?.months[month] ?? 0 }

    mutating func setStatus(_ s: APIKeyStatus, profile: String) { profiles[profile, default: Entry()].status = s }

    mutating func add(_ usd: Double, profile: String, month: String) {
        guard usd > 0, usd.isFinite else { return }
        profiles[profile, default: Entry()].months[month, default: 0] += usd
        // only the last twelve months are kept
        if let m = profiles[profile]?.months, m.count > Self.monthsKept {
            for k in m.keys.sorted().dropLast(Self.monthsKept) { profiles[profile]?.months[k] = nil }
        }
    }

    mutating func clear(profile: String) { profiles[profile] = nil }
}

/// The profiles' keys as the app and the chat see them: whether a profile has one and its masked stand-in (kept in memory:
/// the views ask on every draw), the key itself for a run, the amounts spent. The store is the Keychain in the app and the
/// in-memory stand-in everywhere else (`APIKeys.shared` starts on the stand-in; main.swift installs the Keychain).
final class APIKeys: ObservableObject {
    private(set) var store: APIKeyStoring
    @Published private(set) var ledger: APIKeyLedger
    /// The masked stand-in of each profile's key, by profile id; a profile with none is absent.
    @Published private(set) var masks: [String: String] = [:]
    private let persist: (APIKeyLedger) -> Void

    init(store: APIKeyStoring = MemoryAPIKeyStore(), ledger: APIKeyLedger = APIKeyLedger(), persist: @escaping (APIKeyLedger) -> Void = { _ in }) {
        self.store = store; self.ledger = ledger; self.persist = persist
    }

    /// The app's one place for the real store (main.swift, once, before anything asks).
    func use(_ store: APIKeyStoring, forProfiles ids: [String]) {
        self.store = store
        refresh(ids)
    }

    /// Looks again at which of these profiles have a key (the stand-in only: no key is read).
    func refresh(_ ids: [String]) {
        var m: [String: String] = [:]
        for id in ids { if let s = store.masked(profile: id) { m[id] = s } }
        if m != masks { masks = m }
    }

    func has(_ profile: String) -> Bool { masks[profile] != nil }
    func mask(_ profile: String) -> String? { masks[profile] }

    /// Goes up every time the profile's key is added, replaced or removed: a `claude` that was started with an earlier key is
    /// not the one for this key (it is part of what a chat's process is keyed on, and a late answer or cost from the old
    /// run is never put on the new key).
    private var epochs: [String: Int] = [:]
    func epoch(_ profile: String) -> Int { epochs[profile] ?? 0 }

    enum AddResult: Equatable { case added, notAKey, couldNotKeep }

    /// Keeps a pasted key for the profile (replacing any): its status starts over, and the amounts counted for the old
    /// key go with it.
    @discardableResult
    func add(_ pasted: String, profile: String) -> AddResult {
        guard let key = APIKeyText.clean(pasted) else { return .notAKey }
        guard store.save(key, profile: profile) else { return .couldNotKeep }
        epochs[profile, default: 0] += 1
        masks[profile] = APIKeyText.mask(key)
        ledger.clear(profile: profile)
        persist(ledger)
        return .added
    }

    /// Deletes the profile's key, what was counted for it and what was known of it. False when the Keychain wouldn't delete
    /// it: the key is still there, so its stand-in, its status and its amounts stay as they were (nothing says it is gone).
    @discardableResult
    func remove(profile: String) -> Bool {
        guard store.remove(profile: profile) else { return false }
        epochs[profile, default: 0] += 1
        masks[profile] = nil
        ledger.clear(profile: profile)
        persist(ledger)
        return true
    }

    /// Deletes the keys of several profiles; the ids of those whose key couldn't be deleted.
    func removeAll(_ profiles: [String]) -> [String] { profiles.filter { !remove(profile: $0) } }

    /// The key itself, for a run that is allowed to use it. Nothing else calls this.
    /// Reads the key off the main thread (the Keychain may stop to ask, and the main thread draws the chat), and tells `done`
    /// on the main thread: the key, or nil when there is none or it couldn't be read. Only a chat that starts a new run on the
    /// key calls this, never one that goes on in the running run.
    func readSecret(_ profile: String, then done: @escaping (String?) -> Void) {
        guard has(profile) else { done(nil); return }
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let key = store.read(profile: profile)
            DispatchQueue.main.async { done(key) }
        }
    }

    func status(_ profile: String) -> APIKeyStatus { ledger.status(profile) }
    func setStatus(_ s: APIKeyStatus, profile: String) {
        guard has(profile), ledger.status(profile) != s else { return }
        ledger.setStatus(s, profile: profile)
        persist(ledger)
    }

    /// What the profile's key has cost through cl_quick this calendar month.
    func spent(_ profile: String, now: Date = Date()) -> Double { ledger.spent(profile, month: APIKeyLedger.month(now)) }

    /// Adds what a run on the key cost, to the month `now` is in.
    func addSpent(_ usd: Double, profile: String, now: Date = Date()) {
        guard has(profile), usd > 0 else { return }
        ledger.add(usd, profile: profile, month: APIKeyLedger.month(now))
        persist(ledger)
    }
}

/// What a run's cost counts as: Claude Code's `result` carries the session's cost so far (`total_cost_usd`, which grows with
/// every answer of one `claude`), so each answer adds the difference to the last one seen from the same process.
struct APIKeyCost {
    private(set) var last = 0.0

    /// The dollars this report adds; the process's own count starts over with a new process (a smaller total is a new count).
    mutating func added(by total: Double) -> Double {
        guard total.isFinite, total >= 0 else { return 0 }
        let d = total >= last ? total - last : total
        last = total
        return d
    }

    mutating func reset() { last = 0 }
}

/// What each "Use it" setting does when a chat is about to run, as plain functions of what is known.
enum APIKeyPolicy {
    /// Whether a chat's next run is on the key.
    /// - `sticky`: the chat already goes on with the key (it stays on it until it ends).
    /// - `firstMessage`: this is the chat's first message (the setting "Always" applies from a chat's start).
    /// - `planFull`: the plan's limit is known to be full now.
    /// - `freeOption`: a free way on is offered (Ask on … another profile with room, or Switch to … the standby account): the
    ///   stop shows it, and "When the plan's limit is full" does not move the chat to the key by itself.
    static func runsOnKey(use: APIKeyUse, hasKey: Bool, status: APIKeyStatus, sticky: Bool, firstMessage: Bool, planFull: Bool,
                          freeOption: Bool = false) -> Bool {
        guard hasKey else { return false }
        if sticky { return true }
        switch use {
        case .never: return false
        case .always: return true          // every chat on the profile, from its first message (`firstMessage` only decides the note)
        case .whenFull: return planFull && status != .failed && !freeOption
        }
    }

    /// Whether a known-full plan lets a message go on (to the key) instead of holding it back: the key takes it.
    static func keyTakesFullPlan(use: APIKeyUse, hasKey: Bool, status: APIKeyStatus, sticky: Bool, freeOption: Bool = false) -> Bool {
        guard hasKey else { return false }
        if sticky { return true }
        switch use {
        case .never: return false
        case .always: return status != .failed
        case .whenFull: return status != .failed && !freeOption
        }
    }
}
