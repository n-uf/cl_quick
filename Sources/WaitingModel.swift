// Waiting on you, the model the app owns. Per profile that has it on: the kit's Board (the Claude Code sessions waiting for the
// person: a permission, a question, a finished turn, read from the log the helper writes and Claude Code's own status files) and
// the kit's Ask listener (a terminal session's pending permission request, whole, which Allow and Deny answer, or its question, which
// Send answers with the picks or the typed text, never before the person presses Send). `WaitingMerge`
// turns both into the rows and the strip the UI module draws; this class keeps them, runs the two keys' states and Open.
//
// Threads: one serial queue holds all the state (the boards and listeners are one-caller-at-a-time); what the views read is
// published on the main thread, only when it changed. The listener's heartbeat is renewed on the main queue (the kit's rule: an
// app whose main thread hangs stops being asked).
//
// Incognito: a request's text is in memory only. cl_quick writes nothing of it anywhere: the kit's helper keeps a request file in
// the ask folder (owner only) while it waits and removes it when it ends; the transcript is read for Claude's last words from
// its tail, in memory, capped, and never kept.

import AppKit
import ClaudeAuth
import ClaudeHooks
import Combine
import Foundation
import SafeFS
import quick_ui

/// A profile as the model needs it.
struct WaitingProfile: Equatable {
    var id: String
    var name: String
    /// The Claude Code folder.
    var folder: String
    var isDefault: Bool
    /// Off: nobody listens for it and none of its rows show. Its switch stays as it was left and nothing is written in its folder, so the
    /// helper there finds nobody listening (as when cl_quick isn't running) and Claude Code asks by itself.
    var enabled = true
    /// The folder by its real path (links resolved), however the profile spells it: the entries name the folder, so profiles on one
    /// folder, and a folder reached through a link, must all write and compare the same text.
    var auth: AuthFolder { AuthFolder(path: WaitingTranscript.resolved(folder), isDefault: isDefault) }
    /// The folder's key (its real path): everything cl_quick keeps for Waiting is per folder, so profiles on one folder share it.
    var key: String { WaitingPaths.key(folder: folder) }
}

extension WaitingProfile {
    init(_ p: Profile) { self.init(id: p.id, name: p.name, folder: p.path, isDefault: p.isDefaultFolder, enabled: p.enabled) }
}

/// What the Settings switch shows for a profile.
struct WaitingSetupValue: Equatable {
    enum Phase: Equatable { case off, on, turningOn, turningOff }
    var phase: Phase = .off
    /// The one-time Allow is open (the person flipped the switch on).
    var asking = false
    /// Why the last change didn't happen, in plain words; kept until the next try.
    var problem: String?
    var isOn: Bool { phase == .on || phase == .turningOff }
}

final class WaitingModel: ObservableObject {
    /// The app's one model.
    static let shared = WaitingModel()

    /// What the strip and the list draw (main thread).
    @Published private(set) var rows: [WaitingRowValue] = []
    @Published private(set) var strip = WaitingStripValue(needYou: 0, waiting: 0)
    /// A quiet note about what a key couldn't do ("No terminal window with this session is open."); clears by itself.
    @Published private(set) var notice: String?
    /// Each profile's switch (main thread).
    @Published private(set) var setup: [String: WaitingSetupValue] = [:]

    /// What the model needs from the outside; the checks give their own.
    struct Config {
        var paths = WaitingPaths(root: Files.folder.appendingPathComponent("waiting"))
        /// The app's bundle (the helper does nothing once it is gone); nil when not running as an app.
        var app: String? = Bundle.main.bundlePath.hasSuffix(".app") ? Bundle.main.bundlePath : nil
        var now: () -> Date = Date.init
        var alive: (Int32) -> Bool = Waiting.isAlive
        /// When a process started: a number given to a later process never keeps a row alive.
        var startedAt: (Int32) -> Date? = { WaitingLive.startOf(pid: $0) }
        var system: WaitingOpen.System = .real
        /// The queue the listeners renew their heartbeat on (the main queue in the app).
        var beatQueue: DispatchQueue = .main
        /// The seconds between fallback sweeps of each active board watch (`BoardWatch`). `kqueue` delivers changes at once;
        /// this catches disks that send no events and rows that age out with time alone.
        var every: TimeInterval = 300
        /// Explicit board sweep override when set; nil uses `every`.
        var boardSweep: TimeInterval? = nil
        /// The seconds between fallback looks at the settings (a switch changed outside cl_quick) while at least one slot is active.
        var settingsEvery: TimeInterval = 300
        var effectiveBoardSweep: TimeInterval { boardSweep ?? every }
        var claude: () -> String? = { ClaudeFinder.find()?.path }
        var version: ((String) -> String?)? = nil
        /// Where an administrator's settings may be (the checks give an empty place).
        var managed: Waiting.Managed = .mac
        /// Looks again when the Mac wakes (the app; the checks don't listen).
        var watchesWake = true
        /// How long a notice stays.
        var noticeSeconds: TimeInterval = 6
        /// Follow-up delay (seconds) when a newly arrived row's transcript title or summary is still flushing.
        var transcriptRetry: TimeInterval = 2
        /// Maximum bounded transcript follow-up retries per row.
        var transcriptRetryLimit = 2
    }

    let config: Config
    let q = DispatchQueue(label: "cl_quick.waiting", qos: .utility)

    // all of this on `q`
    private struct Slot {
        var token: UUID
        var profile: WaitingProfile
        var watch: Waiting.BoardWatch
        var probe: BoardProbe
        var listener: Waiting.Ask.Listener
        var boardRows: [Waiting.Row] = []
        var requests: [Waiting.Ask.Request] = []
        /// Requests that are gone, how they ended not heard yet, by id: the word is told once, to whichever look came first, and that
        /// may be the listener's own, whose telling is on its way.
        var parted: [String: Waiting.Ask.Request] = [:]
        /// Request ids whose end was read in the last minute. With its word: the request itself hasn't come yet (an earlier look of the
        /// listener's, on its way, has it); nil: all is told, and a look that still has the request is old news.
        var seenEnded: [String: (end: Waiting.Ask.End?, at: Date)] = [:]
    }
    private var profiles: [WaitingProfile] = []
    private var slots: [String: Slot] = [:]
    private var states: [String: WaitingRowValue.ActionState] = [:]
    /// Row id → the words of the answer cl_quick sent for a question (the row's line says "question · answer" until it ends). In memory only.
    private var sentWords: [String: String] = [:]
    private var bindings: [String: WaitingBinding] = [:]
    private var merged = WaitingMerged(rows: [], bindings: [:])
    /// "<profile>|<session>" → when its request ended: the board's permission row of the same wait is not shown after it.
    private var endedAt: [String: WaitingEnd] = [:]
    /// "<profile>|<session>" → the time up to which its rows were cleared: a row whose event is later (something new in the session) shows.
    private var cleared: [String: Date] = [:]
    private var wakeWatch: NSObjectProtocol?
    /// Row id → the event time behind the row as the view last drew it (main thread, set with `rows`): what Clear hides up to.
    private var drawnSince: [String: Date] = [:]
    private var transcripts: [String: (stamp: String, look: WaitingTranscript.Look)] = [:]
    private var timer: DispatchSourceTimer?
    private var rowTimer: DispatchSourceTimer?
    private var rowTimerFireAt: Date?
    private var transcriptRetries: [String: (count: Int, nextAt: Date)] = [:]
    private var lastSettingsLook: Date = .distantPast
    private var setupValues: [String: WaitingSetupValue] = [:]
    private var noticeGen = 0
    /// The profiles that asked for it (ids): of several profiles on one folder, which have it on. Kept in cl_quick's folder.
    private var onSet: Set<String> = []
    private var onLoaded = false
    /// The app is quitting: a change that finishes after `stop()` starts no listener.
    private var stopped = false

    init(config: Config = Config()) { self.config = config }

    // MARK: running

    /// The app started: the profiles known now, and wake observation. Safe to call again.
    /// No idle timer runs while no enabled profile has Waiting on you active.
    func start(profiles list: [WaitingProfile]) {
        q.async { [weak self] in
            guard let self else { return }
            self.stopped = false
            self.profiles = list
            // the Mac woke from sleep: processes ended meanwhile, and external settings changes may have landed
            if self.wakeWatch == nil, self.config.watchesWake {
                self.wakeWatch = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in
                    self?.didWake()
                }
            }
            self.reloadSettingsLocked()
        }
    }

    /// The profiles changed (added, renamed, removed).
    func profilesChanged(_ list: [WaitingProfile]) {
        q.async {
            self.profiles = list
            self.reloadSettingsLocked()
        }
    }

    /// The app quits: the listeners stop beating (so no helper asks again) and every board watch stops, nothing else changes.
    func stop() {
        q.sync {
            stopped = true
            if let w = wakeWatch { NSWorkspace.shared.notificationCenter.removeObserver(w); wakeWatch = nil }
            timer?.cancel(); timer = nil
            cancelRowTimerLocked()
            transcriptRetries = [:]
            for (_, s) in slots { stopSlotLocked(s) }
            slots = [:]
        }
    }

    /// Looks at the folders' settings again now (the Settings page opened).
    func reload() { q.async { self.reloadSettingsLocked() } }

    /// Runs `body` on the model's queue and waits (checks).
    func sync<T>(_ body: () -> T) -> T { q.sync(execute: body) }

    // MARK: the looks (on q)

    private func didWake() {
        q.async {
            guard !self.stopped else { return }
            self.reloadSettingsLocked()
            for (_, s) in self.slots { s.watch.lookNow() }
            self.recomputeLocked()
        }
    }

    /// Keeps the fallback settings timer armed only while at least one slot is active (zero wakeups when off).
    private func syncTimerLocked() {
        guard !stopped, !slots.isEmpty else {
            timer?.cancel(); timer = nil
            cancelRowTimerLocked()
            transcriptRetries = [:]
            return
        }
        guard timer == nil else { return }
        let every = max(1, config.settingsEvery)
        let leewayMs = Int(min(max(every * 0.2, 1), 60) * 1000)
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + every, repeating: every, leeway: .milliseconds(leewayMs))
        t.setEventHandler { [weak self] in self?.reloadSettingsLocked() }
        timer = t
        t.resume()
    }

    private func cancelRowTimerLocked() {
        rowTimer?.cancel()
        rowTimer = nil
        rowTimerFireAt = nil
    }

    /// Earliest future date at which `WaitingWords.since(d, now:)` changes its label.
    static func nextSinceChange(from d: Date, now: Date) -> Date {
        let s = now.timeIntervalSince(d)
        if s < 60 { return d.addingTimeInterval(60) }
        let m = Int(s / 60)
        if m < 60 { return d.addingTimeInterval(TimeInterval((m + 1) * 60)) }
        let h = m / 60
        if h < 24 { return d.addingTimeInterval(TimeInterval((h + 1) * 3600)) }
        return d.addingTimeInterval(TimeInterval(((h / 24) + 1) * 86_400))
    }

    private func rowSinceLocked(for row: WaitingRowValue) -> Date? {
        guard let b = bindings[row.id] else { return nil }
        if let rid = b.request, let r = slots[b.profile]?.requests.first(where: { $0.id == rid }) { return r.time }
        if row.actions == .answered || row.actions == .answeredInSession,
           let q = endedAt[b.profile + "|" + b.session]?.question { return q.time }
        return b.since
    }

    private func needsTranscriptFollowUpLocked(_ row: WaitingRowValue) -> Bool {
        guard row.actions != .answered, row.actions != .answeredInSession else { return false }
        guard let b = bindings[row.id], let slot = slots[b.profile] else { return false }
        if let rid = b.request {
            guard let r = slot.requests.first(where: { $0.id == rid }),
                  WaitingTranscript.path(named: r.transcript, folder: slot.profile.folder) != nil else { return false }
            return row.title == nil || row.detail?.claudeSaid == nil
        }
        let hasDerived = slot.boardRows.contains {
            $0.session == b.session && WaitingTranscript.derivedPath(folder: slot.profile.folder, cwd: $0.cwd, session: $0.session) != nil
        }
        let hasEndedQuestion = endedAt[b.profile + "|" + b.session]?.question.flatMap {
            WaitingTranscript.path(named: $0.transcript, folder: slot.profile.folder)
        } != nil
        guard hasDerived || hasEndedQuestion else { return false }
        return row.title == nil || (row.kind != .permission && row.detail == nil)
    }

    /// Arms a single one-shot timer on `q` for the earliest next visible time change (answered-row expiry, age-label boundary,
    /// or bounded follow-up for a newly arrived row whose transcript is still flushing); disarms completely when idle.
    private func syncRowTimerLocked(now t: Date) {
        let shown = Set(merged.rows.map(\.id))
        transcriptRetries = transcriptRetries.filter { shown.contains($0.key) }
        guard !stopped, !slots.isEmpty, !(merged.rows.isEmpty && endedAt.isEmpty) else {
            transcriptRetries = [:]
            cancelRowTimerLocked()
            return
        }
        var earliest: Date?
        func consider(_ date: Date) { if earliest == nil || date < earliest! { earliest = date } }
        for (_, e) in endedAt where e.question != nil && (e.word == .answered || e.word == .elsewhere) {
            let exp = e.at.addingTimeInterval(WaitingEnd.answeredSeconds)
            if exp > t { consider(exp) }
        }
        for row in merged.rows {
            if let since = rowSinceLocked(for: row) {
                consider(Self.nextSinceChange(from: since, now: t))
            }
        }
        let retryDelay = max(0.05, config.transcriptRetry)
        let maxRetries = max(0, config.transcriptRetryLimit)
        for row in merged.rows {
            guard maxRetries > 0, needsTranscriptFollowUpLocked(row) else {
                transcriptRetries[row.id] = nil
                continue
            }
            if var entry = transcriptRetries[row.id] {
                if entry.count < maxRetries {
                    if t >= entry.nextAt {
                        entry.count += 1
                        if entry.count < maxRetries {
                            entry.nextAt = t.addingTimeInterval(retryDelay)
                            consider(entry.nextAt)
                        }
                        transcriptRetries[row.id] = entry
                    } else {
                        consider(entry.nextAt)
                    }
                }
            } else {
                let nextAt = t.addingTimeInterval(retryDelay)
                transcriptRetries[row.id] = (count: 0, nextAt: nextAt)
                consider(nextAt)
            }
        }
        guard let fireAt = earliest else {
            cancelRowTimerLocked()
            return
        }
        if let existing = rowTimerFireAt, rowTimer != nil, abs(existing.timeIntervalSince(fireAt)) < 0.05 { return }
        cancelRowTimerLocked()
        let delay = max(0.02, fireAt.timeIntervalSince(t) + 0.02)
        let leewayMs = delay <= 5 ? 20 : delay <= 120 ? 250 : 1000
        let src = DispatchSource.makeTimerSource(queue: q)
        src.schedule(deadline: .now() + delay, repeating: .never, leeway: .milliseconds(leewayMs))
        src.setEventHandler { [weak self] in
            guard let self else { return }
            self.cancelRowTimerLocked()
            guard !self.stopped else { return }
            self.recomputeLocked()
        }
        rowTimer = src
        rowTimerFireAt = fireAt
        src.resume()
    }

    private func stopSlotLocked(_ s: Slot) {
        s.probe.markStopped()
        s.watch.stop()
        s.listener.stop()
    }

    /// Which profiles have it on, by what their settings hold now; their slots started and stopped to match.
    func reloadSettingsLocked() {
        lastSettingsLook = config.now()
        loadOnLocked()
        var values = setupValues.filter { id, v in profiles.contains { $0.id == id } && (v.phase == .turningOn || v.phase == .turningOff) }
        // each folder's settings looked at once: profiles on one folder see the same entries
        var folderState: [String: WaitingSetup.State] = [:]
        for p in profiles where folderState[p.key] == nil {
            folderState[p.key] = WaitingSetup.state(folder: p.auth, paths: config.paths, profile: p.key, app: config.app)
        }
        upgradeCapsLocked(folderState)
        upgradeHelperLocked(folderState)
        // entries on a folder that no profile of it asked for (the record lost): the folder's first profile keeps them
        var changed = false
        for (key, st) in folderState where st == .on {
            let mine = profiles.filter { $0.key == key }
            if !mine.contains(where: { onSet.contains($0.id) }), let first = mine.first { onSet.insert(first.id); changed = true }
        }
        // profiles that are gone are forgotten
        let known = Set(profiles.map(\.id))
        // (not while the list is empty: the store may not have loaded yet, and the record would be wiped)
        if !known.isEmpty, !onSet.isSubset(of: known) { onSet.formIntersection(known); changed = true }
        if changed { saveOnLocked() }
        for p in profiles {
            if let busy = values[p.id], busy.phase == .turningOn || busy.phase == .turningOff { continue }
            var v = setupValues[p.id] ?? WaitingSetupValue()
            v.phase = folderState[p.key] == .on && onSet.contains(p.id) ? .on : .off
            v.asking = v.asking && v.phase != .on
            values[p.id] = v
        }
        setupValues = values
        syncSlotsLocked()
        publishSetup()
        recomputeLocked()
    }

    /// The folders whose Ask entry is being rewritten to the new cap, and the ones that couldn't be (not tried again until the next launch).
    private var capUpgrading: Set<String> = []
    private var capFailed: Set<String> = []

    /// A folder that has it on with the older cap (the entry as cl_quick wrote it before the cap was raised) gets the entry rewritten:
    /// the one Ask entry replaced, a backup first. Off this queue (Claude Code's version is asked). Only for a profile that asked for
    /// it; a running session keeps the hook it started with until it is restarted.
    private func upgradeCapsLocked(_ looked: [String: WaitingSetup.State]) {
        for (key, st) in looked where st == .on && !capUpgrading.contains(key) && !capFailed.contains(key) {
            guard let p = profiles.first(where: { $0.enabled && $0.key == key && onSet.contains($0.id) }) else { continue }
            if profiles.contains(where: { $0.key == key && (setupValues[$0.id]?.phase == .turningOn || setupValues[$0.id]?.phase == .turningOff) }) { continue }
            guard WaitingSetup.legacyCap(folder: p.auth, paths: config.paths, profile: key) else { continue }
            capUpgrading.insert(key)
            let cfg = config
            DispatchQueue.global(qos: .utility).async {
                let r = WaitingSetup.upgradeCap(folder: p.auth, paths: cfg.paths, profile: key, claude: cfg.claude(), now: cfg.now(), version: cfg.version, managed: cfg.managed)
                self.q.async {
                    self.capUpgrading.remove(key)
                    switch r {
                    case .success(let did): if did { cfg.system.log("setup: ask entry rewritten to \(WaitingSetup.askCapWords)") }
                    case .failure(let f): self.capFailed.insert(key); cfg.system.log("setup: ask entry not rewritten to \(WaitingSetup.askCapWords): \(f.words)")
                    }
                    self.reloadSettingsLocked()
                }
            }
        }
    }

    /// The ask helper written by an earlier cl_quick (it left a question to Claude Code's own dialog, whatever the app said) is rewritten
    /// to the vendored kit's, once it is seen to differ, for a folder that has it on: the helper is a file the entry names by path, so
    /// the settings are not touched. Retried at the next look when it couldn't be written; never for a folder that has it off.
    private var helperUpgradeFailed = false
    private func upgradeHelperLocked(_ looked: [String: WaitingSetup.State]) {
        guard profiles.contains(where: { $0.enabled && looked[$0.key] == .on && onSet.contains($0.id) }),
              !profiles.contains(where: { setupValues[$0.id]?.phase == .turningOn || setupValues[$0.id]?.phase == .turningOff }),
              capUpgrading.isEmpty else { return }          // (a cap rewrite under way writes the helper itself)
        switch WaitingSetup.upgradeHelper(paths: config.paths) {
        case .success(let did): helperUpgradeFailed = false; if did { config.system.log("setup: ask helper rewritten") }
        case .failure(let f):
            if !helperUpgradeFailed { config.system.log("setup: ask helper not rewritten: \(f.words)") }
            helperUpgradeFailed = true
        }
    }

    /// The profiles that have it on, read once.
    private func loadOnLocked() {
        guard !onLoaded else { return }
        onLoaded = true
        let text = (try? String(contentsOf: config.paths.onFile, encoding: .utf8)) ?? ""
        onSet = Set(text.split(separator: "\n").map(String.init).filter { !$0.isEmpty })
    }

    private func saveOnLocked() {
        try? FileManager.default.createDirectory(at: config.paths.root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? Folder(config.paths.root.path, followingLink: true).replace(config.paths.onFile.lastPathComponent, Data((onSet.sorted().joined(separator: "\n") + "\n").utf8))
    }

    /// One slot per folder with at least one enabled profile on it that has it on: one board watch, one listener, whatever the number of profiles.
    private func syncSlotsLocked() {
        var want: [String: WaitingProfile] = [:]
        for p in profiles where p.enabled && setupValues[p.id]?.isOn == true && want[p.key] == nil { want[p.key] = p }
        for key in Array(slots.keys) where want[key] == nil || stopped {
            if let s = slots.removeValue(forKey: key) { stopSlotLocked(s) }
        }
        if !stopped {
            for (key, p) in want {
                if var s = slots[key] {
                    if s.profile != p { s.profile = p; slots[key] = s }
                    continue
                }
                startSlotLocked(p)
            }
        }
        syncTimerLocked()
    }

    private func startSlotLocked(_ p: WaitingProfile) {
        let key = p.key
        let token = UUID()
        let probe = BoardProbe()
        let now = config.now
        let board = Waiting.Board(log: config.paths.log(key), folder: p.auth, now: {
            probe.markRefresh()
            return now()
        }, alive: config.alive)
        let modelRef = WeakBox(self)
        let queue = q
        let watch = Waiting.BoardWatch(board, sweep: config.effectiveBoardSweep) { update in
            // (never call `watch.stop()` synchronously from inside `onChange`: dispatch onto `q` asynchronously)
            queue.async {
                guard let self = modelRef.value, var slot = self.slots[key], slot.token == token else { return }
                slot.boardRows = update.rows
                self.slots[key] = slot
                self.recomputeLocked()
            }
        }
        // a slot exists only while Waiting on you is on for a profile of this folder, so this is the one place questions are asked for:
        // the listener opts in (the kit's questions stamp), and `stop()` (the switch off, the folder's last profile gone, the app quitting)
        // takes the stamp away, so the helper leaves a question to Claude Code's own dialog again
        let listener = Waiting.Ask.Listener(folder: config.paths.ask(key), includesQuestions: true, alive: config.alive, now: config.now)
        let started = listener.start(queue: q, beatQueue: config.beatQueue) { [weak self, weak listener] update in
            // (a listener that was stopped may still have a look on its way: it says nothing about the one in its place)
            guard let self, let listener, let slot = self.slots[key], slot.listener === listener else { return }
            // (what it saw may be older than a look made here since: the requests are read again, what ended is told only now; a request it
            // saw that has ended meanwhile is in `update` alone)
            var now = slot.listener.poll()
            now.ended = update.ended + now.ended
            self.apply(now, to: key, alsoSeen: update.requests)
        }
        // not started: no one listens, so no request is asked; the board watch still shows what waits
        _ = started
        slots[key] = Slot(token: token, profile: p, watch: watch, probe: probe, listener: listener)
    }

    /// One look of a listener (on q): the requests waiting now; the ones that ended leave their rows, whatever the end word.
    /// `alsoSeen`: the requests of an earlier look that comes only now. One of them may never have been in a look made here, and its end is
    /// in this one, was read before (`seenEnded`), or is still to come.
    private func apply(_ update: Waiting.Ask.Update, to profile: String, alsoSeen: [Waiting.Ask.Request] = []) {
        guard var s = slots[profile] else { return }
        let t = config.now()
        s.seenEnded = s.seenEnded.filter { t.timeIntervalSince($0.value.at) < 60 }
        var before = s.parted
        for r in s.requests { before[r.id] = r }
        for r in alsoSeen where before[r.id] == nil {
            // (one whose end was read is never kept in `before`: no word would come to take it out again)
            guard let prior = s.seenEnded[r.id] else { before[r.id] = r; continue }
            guard let word = prior.end else { continue }
            let k = profile + "|" + r.session
            if prior.at >= (endedAt[k]?.at ?? .distantPast) { endedAt[k] = WaitingEnd(at: prior.at, word: word, question: r.isQuestion ? r : nil) }
            s.seenEnded[r.id] = (nil, prior.at)
        }
        for e in update.ended {
            if let r = before.removeValue(forKey: e.id) {
                endedAt[profile + "|" + r.session] = WaitingEnd(at: t, word: e.end, question: r.isQuestion ? r : nil)
                s.seenEnded[e.id] = (nil, t)
            } else if s.seenEnded[e.id] == nil {
                s.seenEnded[e.id] = (e.end, t)
            }
        }
        for r in update.requests { before[r.id] = nil; s.seenEnded[r.id] = nil }
        s.parted = before
        s.requests = update.requests
        slots[profile] = s
        recomputeLocked()
    }

    private func recomputeLocked() {
        let t = config.now()
        endedAt = endedAt.filter { t.timeIntervalSince($0.value.at) < $0.value.memory }
        // one input per folder's slot (its id is the folder's key), named by the first profile on it that has it on
        // every row's process looked at again each time (no process run): a session that ended, or whose number a later process has,
        // is no row; a request whose helper is gone can no longer be answered, so its session's row stays, Open only
        let check = WaitingLive(alive: config.alive, startedAt: config.startedAt)
        let inputs = slots.keys.sorted().compactMap { key -> WaitingProfileInput? in
            guard let s = slots[key] else { return nil }
            var requests: [Waiting.Ask.Request] = []
            for r in s.requests {
                switch check.request(r) {
                case .ok: requests.append(r)
                case .sessionGone: continue
                case .helperGone:
                    let k = key + "|" + r.session
                    if (endedAt[k]?.at ?? .distantPast) < r.time { endedAt[k] = WaitingEnd(at: t, word: .gone, question: r.isQuestion ? r : nil) }
                }
            }
            return WaitingProfileInput(id: key, name: s.profile.name, folder: s.profile.folder,
                                       board: s.boardRows.filter { check.sessionOK($0) }, requests: requests)
        }
        var m = WaitingMerge.merge(inputs, now: t, states: states, look: { [unowned self] in self.transcriptLocked($0) },
                                   ended: endedAt, answerWords: sentWords)
        // rows the person cleared stay hidden until something new happens in their session
        cleared = cleared.filter { t.timeIntervalSince($0.value) < 86_400 }
        if !cleared.isEmpty {
            let hidden = Set(m.bindings.filter { id, b in cleared[b.profile + "|" + b.session].map { b.since <= $0 } ?? false }.keys)
            if !hidden.isEmpty {
                m.rows.removeAll { hidden.contains($0.id) }
                for id in hidden { m.bindings[id] = nil }
            }
        }
        // a row's keys state is only kept while the row is
        let shown = Set(m.rows.map(\.id))
        states = states.filter { shown.contains($0.key) }
        // (a request that is gone with its end not told yet has no row for the moment: its answer's words are for the row that says how it ended)
        let parted = Set(slots.flatMap { key, s in s.parted.values.map { "\(key)|\($0.session)|\($0.id)" } })
        sentWords = sentWords.filter { shown.contains($0.key) || parted.contains($0.key) }
        bindings = m.bindings
        let changed = m != merged
        merged = m
        syncRowTimerLocked(now: t)
        guard changed else { return }
        let rows = m.rows, strip = m.strip
        let since = m.bindings.mapValues(\.since)
        DispatchQueue.main.async {
            self.drawnSince = since
            if self.rows != rows { self.rows = rows }
            if self.strip != strip { self.strip = strip }
        }
    }

    /// The tail of a transcript, read again only when the file changed.
    private func transcriptLocked(_ path: String) -> WaitingTranscript.Look? {
        var st = stat()
        guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return nil }
        let stamp = "\(st.st_size).\(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec)"
        if let c = transcripts[path], c.stamp == stamp { return c.look }
        guard let look = WaitingTranscript.look(path: path) else { return nil }
        if transcripts.count > 64 { transcripts = [:] }
        transcripts[path] = (stamp, look)
        return look
    }

    private func publishSetup() {
        let v = setupValues
        DispatchQueue.main.async { if self.setup != v { self.setup = v } }
    }

    private func say(_ text: String?) {
        noticeGen += 1
        let gen = noticeGen
        DispatchQueue.main.async { self.notice = text }
        guard text != nil else { return }
        q.asyncAfter(deadline: .now() + config.noticeSeconds) { [weak self] in
            guard let self, self.noticeGen == gen else { return }
            DispatchQueue.main.async { self.notice = nil }
        }
    }

    // MARK: the keys

    /// Allow or Deny on a permission row: the answer goes to the helper with the digest of the request the row showed. The row
    /// goes to "sending", then "sent"; it leaves when the request ends, whatever the word. Never claims what happened.
    /// `digest`: the digest the view drew the row with (`WaitingRowValue.digest`); the answer goes only if it is the request's now.
    /// The digest is required: no answer goes without the digest of the request as the view drew it. A nil one (the row is no longer in
    /// what the view holds, say) is refused with a notice.
    func allow(_ id: String, digest: String?) { decide(id, .allow, digest: digest) }
    func deny(_ id: String, digest: String?) { decide(id, .deny, digest: digest) }

    func decide(_ id: String, _ d: Waiting.Ask.Decision, digest drawn: String?) {
        q.async { self.decideLocked(id, d, drawn: drawn) }
    }

    func decideLocked(_ id: String, _ d: Waiting.Ask.Decision, drawn: String?) {
        guard let b = bindings[id], let rid = b.request, let shown = b.digest, var s = slots[b.profile] else {
            // the row is gone (its request closed between the click and now): said, never a silent nothing
            states[id] = nil
            say(waitingNotSent)
            return
        }
        // what was drawn must be what the model holds for the row, and nothing is answered for a row nothing was drawn for
        guard let drawn, drawn == shown else {
            refuseLocked(id, drawn == nil ? "That request is no longer on screen, so it wasn't answered. Look at it in the session." : waitingChanged("request"))
            return
        }
        // one answer per row: a row already sending or sent, or one that can't be answered, is left alone
        if let st = states[id], st != .ready { return }
        // the newest look first (it also reads what ended), then the request must still be the one the row showed
        apply(s.listener.poll(), to: b.profile)
        guard let now = slots[b.profile] else { return }
        s = now
        // the look recomputed the rows: the row must still stand for this very request (not turned into its Open-only twin because its
        // helper's number went to another process meanwhile)
        guard let nb = bindings[id], nb.request == rid else {
            states[id] = nil
            say(waitingNotSent)
            return
        }
        // rewritten under the same id: said to have changed wherever that comes out, in a look before the click (above), in this one, or as
        // the answer is refused (below). Which it is, is the file watch's timing alone
        guard nb.digest == shown else { return refuseLocked(id, waitingChanged("request")) }
        guard let r = s.requests.first(where: { $0.id == rid }) else {          // ended meanwhile: its row has gone, or turned into its Open-only twin
            states[id] = nil
            recomputeLocked()
            say(waitingNotSent)
            return
        }
        guard r.digest == shown else { return refuseLocked(id, waitingChanged("request")) }
        states[id] = .sending
        recomputeLocked()
        if s.listener.answer(id: rid, d) {
            states[id] = .sent
        } else {
            // not written: the request was rewritten, ended, was answered, or the helper has gone. Its end comes with the next look.
            states[id] = WaitingRowValue.ActionState.none
            say(rewritten(rid, in: b.profile, since: shown) ? waitingChanged("request") : waitingNotSent)
        }
        recomputeLocked()
    }

    /// Nothing is answered: the row's keys go, and the notice says why.
    private func refuseLocked(_ id: String, _ why: String) {
        states[id] = WaitingRowValue.ActionState.none
        recomputeLocked()
        say(why)
    }

    /// The request is there still and its file says another thing than the row showed. (A listener reads each request's file once, and only
    /// refuses the answer to one that is another by then.)
    private func rewritten(_ request: String, in key: String, since shown: String) -> Bool {
        guard let now = try? Folder(config.paths.ask(key) + "/req").read(request, max: Waiting.Ask.Request.maxFile) else { return false }
        return Waiting.Ask.Request.sha256(now) != shown
    }

    // MARK: a session's question

    /// Send on a question row: the answers go to the helper with the digest of the request the row showed, as the session's own words
    /// taken by the kit from the request itself (the picked options' labels, joined the way the session takes several; a typed text as it
    /// is). The row goes to "sending", then leaves as "Answered" (or "Answered in the session" when the person got there first) when the
    /// request ends. Never claims what happened before the helper says so. Nothing is sent unless the request is still the one that was
    /// drawn and every answer is one the kit takes.
    func send(_ id: String, digest: String?, answers: [WaitingAnswer]) {
        q.async { self.sendLocked(id, drawn: digest, given: answers) }
    }

    func sendLocked(_ id: String, drawn: String?, given: [WaitingAnswer]) {
        guard let b = bindings[id], let rid = b.request, let shown = b.digest, var s = slots[b.profile] else {
            states[id] = nil
            say(waitingNotSent)
            return
        }
        guard let drawn, drawn == shown else {
            refuseLocked(id, drawn == nil ? "That question is no longer on screen, so it wasn't answered. Look at it in the session." : waitingChanged("question"))
            return
        }
        if let st = states[id], st != .ready { return }
        apply(s.listener.poll(), to: b.profile)
        guard let now = slots[b.profile] else { return }
        s = now
        guard let nb = bindings[id], nb.request == rid else {
            states[id] = nil
            say(waitingNotSent)
            return
        }
        guard nb.digest == shown else { return refuseLocked(id, waitingChanged("question")) }          // (as for a permission)
        guard let r = s.requests.first(where: { $0.id == rid }) else {
            states[id] = nil
            recomputeLocked()
            say(waitingNotSent)
            return
        }
        guard r.digest == shown else { return refuseLocked(id, waitingChanged("question")) }
        // defence in depth (the row's own digest is nil unless it is live): a read-only question (a Claude app session, a question the kit
        // can't answer, an option the mask would change) is never answered, whatever digest comes with the click
        guard WaitingQuestionText.answerable(r), b.place == .terminal else {
            states[id] = WaitingRowValue.ActionState.none
            recomputeLocked()
            say("This question can't be answered from here. Answer it in the session.")
            return
        }
        // the answers in the session's words, by the kit, from this request's own questions: a place that isn't an option, a count that
        // differs or a text the helper wouldn't take is refused here, nothing written
        guard let words = Self.answerWords(r, given) else {
            states[id] = WaitingRowValue.ActionState.none
            recomputeLocked()
            say("That answer couldn't be sent, so nothing was. Answer it in the session.")
            return
        }
        states[id] = .sending
        // (what the row says of the answer is drawn through the kit's display text and the mask, never the raw words: a right-to-left
        // override in a label or a typed text must not reorder the line)
        sentWords[id] = words.map { WaitingMask.text(Waiting.Ask.Display.make($0).summary) }.joined(separator: " / ")
        recomputeLocked()
        if s.listener.answer(id: rid, answers: words) {
            states[id] = .sent
        } else {
            states[id] = WaitingRowValue.ActionState.none
            sentWords[id] = nil
            say(rewritten(rid, in: b.profile, since: shown) ? waitingChanged("question") : waitingNotSent)
        }
        recomputeLocked()
    }

    /// The session's words for each answer of a question request, or nil when any is not one the kit takes.
    static func answerWords(_ r: Waiting.Ask.Request, _ given: [WaitingAnswer]) -> [String]? {
        guard r.isQuestion, let qs = r.questions, qs.count == given.count else { return nil }
        var out: [String] = []
        for (q, a) in zip(qs, given) {
            switch a {
            case .chose(let at):
                guard Set(at).count == at.count, at.allSatisfy({ q.options.indices.contains($0) }),
                      let w = q.answer(choosing: at.map { q.options[$0].label }) else { return nil }
                out.append(w)
            case .typed(let t):
                guard let w = q.answer(typed: t) else { return nil }
                out.append(w)
            }
        }
        return out
    }

    /// Open on a row: its terminal window, or the Claude app, forward. Asks macOS for permission the first time (off this queue:
    /// the question waits for the person).
    func open(_ id: String) {
        q.async {
            guard let b = self.bindings[id] else { return }
            let system = self.config.system
            DispatchQueue.global(qos: .userInitiated).async {
                let outcome = WaitingOpen.open(b, system: system)
                self.q.async { self.say(outcome.message) }
            }
        }
    }

    /// Clear on a row: it is hidden until something new happens in its session (a later event: another ask, a finished turn, a new wait).
    /// It only hides: an ask is never answered or denied by it, and the dialog in the terminal stays as it is.
    /// Only what the view drew is hidden: each row's own event time as it was drawn (`drawnSince`, main thread), so an ask that arrives
    /// between the draw and the click is a new event and shows.
    func clear(_ id: String) {
        let drawn = onMain { self.drawnSince[id] }
        q.async {
            guard let drawn, let b = self.bindings[id] else { return }
            self.hideLocked(b, upTo: drawn)
            self.recomputeLocked()
        }
    }

    /// Clear all: the rows the view listed (what was shown, not every row: kinds the filter hides stay), each up to what was drawn.
    func clearAll(_ ids: [String]) {
        let drawn = onMain { self.drawnSince }
        q.async {
            for id in ids { if let since = drawn[id], let b = self.bindings[id] { self.hideLocked(b, upTo: since) } }
            self.recomputeLocked()
        }
    }

    /// The session's rows up to `since` are hidden: the row's own event as drawn, which for a request is the later of the request and
    /// the board row it covers (the same wait), so an Open-only twin of a cleared ask never returns but a later event does.
    private func hideLocked(_ b: WaitingBinding, upTo since: Date) {
        let k = b.profile + "|" + b.session
        cleared[k] = max(cleared[k] ?? .distantPast, since)
    }

    private func onMain<T>(_ body: @escaping () -> T) -> T { Thread.isMainThread ? body() : DispatchQueue.main.sync(execute: body) }

    /// Every row's process looked at again now, without waiting for the next sweep: the panel opened, the Mac woke. Not waited for.
    func recheck() {
        q.async {
            guard !self.stopped else { return }
            if self.config.now().timeIntervalSince(self.lastSettingsLook) >= self.config.settingsEvery {
                self.reloadSettingsLocked()
            }
            for (_, s) in self.slots { s.watch.lookNow() }
            self.recomputeLocked()
        }
    }

    /// The row as the views last drew it (main thread).
    func row(_ id: String) -> WaitingRowValue? { rows.first { $0.id == id } }

    // MARK: the switch

    /// The switch flipped on: only asks. The Allow dialog is open until `allowTurnOn` or `cancelTurnOn`.
    func askToTurnOn(_ profile: String) {
        q.async {
            var v = self.setupValues[profile] ?? WaitingSetupValue()
            guard !v.isOn, v.phase != .turningOn else { return }
            v.asking = true
            v.problem = nil
            self.setupValues[profile] = v
            self.publishSetup()
        }
    }

    /// The switch moved (the page's one closure): on opens the Allow; off while the Allow is open only cancels it (nothing was added, so
    /// nothing is taken out); off otherwise takes the Ask entry out (`turnOff`).
    func setSwitch(_ on: Bool, _ profile: String) {
        q.async {
            let asking = self.setupValues[profile]?.asking == true
            if on { self.askToTurnOn(profile) } else if asking { self.cancelTurnOn(profile) } else { self.turnOff(profile) }
        }
    }

    func cancelTurnOn(_ profile: String) {
        q.async {
            self.setupValues[profile]?.asking = false
            self.publishSetup()
        }
    }

    /// Another profile on the same folder is turning it on or off right now: two changes to one folder's settings must not overlap, so
    /// the second is refused (in plain words, to be tried again in a moment).
    private func siblingBusyLocked(_ profile: String, key: String) -> Bool {
        // (a cap rewrite under way is a change to the folder's entries too: an Off or an On waits for it, so it can't be undone by it)
        capUpgrading.contains(key)
            || profiles.contains { $0.id != profile && $0.key == key && (setupValues[$0.id]?.phase == .turningOn || setupValues[$0.id]?.phase == .turningOff) }
    }

    private static let busyWords = "Another change to this Claude Code folder is still under way. Try again in a moment."

    /// Allow: the entries are added (off this queue: Claude Code's version is asked), then the listener starts.
    func allowTurnOn(_ profile: String, done: @escaping (Bool) -> Void = { _ in }) {
        q.async {
            guard let p = self.profiles.first(where: { $0.id == profile }), self.setupValues[profile]?.asking == true else { done(false); return }
            if self.siblingBusyLocked(profile, key: p.key) {
                self.setupValues[profile] = WaitingSetupValue(phase: .off, asking: false, problem: Self.busyWords)
                self.publishSetup()
                done(false)
                return
            }
            let cfg = self.config
            let key = p.key
            // the folder already has both entries (another profile on it turned them on): only this profile's wish is recorded
            if WaitingSetup.state(folder: p.auth, paths: cfg.paths, profile: key, app: cfg.app) == .on {
                self.onSet.insert(profile); self.saveOnLocked()
                self.setupValues[profile] = WaitingSetupValue(phase: .on)
                self.syncSlotsLocked(); self.publishSetup(); self.recomputeLocked()
                done(true)
                return
            }
            let others = self.profiles.contains { $0.id != profile && $0.key == key && self.onSet.contains($0.id) }
            self.setupValues[profile] = WaitingSetupValue(phase: .turningOn, asking: false)
            self.publishSetup()
            DispatchQueue.global(qos: .userInitiated).async {
                let result = WaitingSetup.turnOn(folder: p.auth, paths: cfg.paths, profile: key, app: cfg.app, claude: cfg.claude(),
                                                 now: cfg.now(), version: cfg.version, managed: cfg.managed, othersRelyOn: others)
                self.q.async {
                    switch result {
                    case .success:
                        self.onSet.insert(profile); self.saveOnLocked()
                        self.setupValues[profile] = WaitingSetupValue(phase: .on)
                    case .failure(let f): self.setupValues[profile] = WaitingSetupValue(phase: .off, problem: f.words)
                    }
                    // (after quit nothing is started: syncSlotsLocked leaves it)
                    self.syncSlotsLocked()
                    self.publishSetup()
                    self.recomputeLocked()
                    done(self.setupValues[profile]?.phase == .on)
                }
            }
        }
    }

    /// The switch flipped off: the Ask entry goes (the listener stops at once, so no request is asked meanwhile).
    func turnOff(_ profile: String, done: @escaping (Bool) -> Void = { _ in }) {
        q.async {
            guard let p = self.profiles.first(where: { $0.id == profile }) else { done(false); return }
            let key = p.key
            if self.siblingBusyLocked(profile, key: key) {
                var v = self.setupValues[profile] ?? WaitingSetupValue()
                v.problem = Self.busyWords
                self.setupValues[profile] = v
                self.publishSetup()
                done(false)
                return
            }
            // nothing on for this profile: nothing to take out
            guard self.setupValues[profile]?.isOn == true || self.onSet.contains(profile) else { done(true); return }
            self.onSet.remove(profile); self.saveOnLocked()
            // another profile on the same folder still has it on (or is turning it on): its entries and its listener stay, only this
            // profile's wish goes
            if self.profiles.contains(where: { $0.id != profile && $0.key == key && (self.onSet.contains($0.id) || self.setupValues[$0.id]?.phase == .turningOn) }) {
                self.setupValues[profile] = WaitingSetupValue(phase: .off)
                self.syncSlotsLocked(); self.publishSetup(); self.recomputeLocked()
                done(true)
                return
            }
            self.setupValues[profile] = WaitingSetupValue(phase: .turningOff)
            self.slots[key]?.listener.stop()
            self.publishSetup()
            let cfg = self.config
            DispatchQueue.global(qos: .userInitiated).async {
                let result = WaitingSetup.turnOff(folder: p.auth, paths: cfg.paths, profile: key, now: cfg.now())
                self.q.async {
                    var ok = false
                    switch result {
                    case .success: self.setupValues[profile] = WaitingSetupValue(phase: .off); ok = true
                    case .failure(let f):
                        // still on: the entry is there, so a new listener takes the place of the one stopped when the switch flipped
                        self.onSet.insert(profile); self.saveOnLocked()
                        self.setupValues[profile] = WaitingSetupValue(phase: .on, problem: f.words)
                        if let s = self.slots.removeValue(forKey: key) { self.stopSlotLocked(s) }
                    }
                    self.syncSlotsLocked()
                    self.publishSetup()
                    self.recomputeLocked()
                    done(ok)
                }
            }
        }
    }

    /// Remove cl_quick data…: all of cl_quick's entries go from the profile's folder (`WaitingSetup.removeForUninstall`), whether the switch
    /// is on, off or never was (cl_quick installed again), and for every profile on that folder. `p` need not be one the model knows: a
    /// profile taken out of cl_quick left its folder's entries behind. `done(false)`: some are still there, or a change is under way.
    func removeForUninstall(_ p: WaitingProfile, done: @escaping (Bool) -> Void) {
        q.async {
            let key = p.key, mine = self.profiles.filter { $0.key == key }.map(\.id)
            guard !self.capUpgrading.contains(key), !mine.contains(where: { [.turningOn, .turningOff].contains(self.setupValues[$0]?.phase) }) else { done(false); return }
            // (turning off meanwhile, so that no look rewrites an entry and no switch is moved)
            for id in mine { self.setupValues[id] = WaitingSetupValue(phase: .turningOff) }
            self.slots[key]?.listener.stop()
            self.publishSetup()
            let cfg = self.config
            DispatchQueue.global(qos: .userInitiated).async {
                let result = WaitingSetup.removeForUninstall(folder: p.auth, paths: cfg.paths, profile: key, now: cfg.now())
                self.q.async {
                    var ok = true, problem: String?
                    switch result {
                    case .success:
                        if !self.onSet.isDisjoint(with: mine) { self.onSet.subtract(mine); self.saveOnLocked() }
                    case .failure(let f): ok = false; problem = f.words
                    }
                    // what the folder's settings hold now says whether it is on (then a new listener takes the stopped one's place)
                    for id in mine { self.setupValues[id] = WaitingSetupValue(phase: .off, problem: problem) }
                    if let s = self.slots.removeValue(forKey: key) { self.stopSlotLocked(s) }
                    self.reloadSettingsLocked()
                    done(ok)
                }
            }
        }
    }

    // MARK: for the checks

    /// A look now: the settings, the boards and the listeners (on the model's queue, waited for), and how every request that is gone
    /// ended (`parted`: when a listener's own look came first, its telling is waited for, a second at most).
    func lookNow() {
        let sinceNs = DispatchTime.now().uptimeNanoseconds
        let active: [(Waiting.BoardWatch, BoardProbe)] = q.sync {
            reloadSettingsLocked()
            for id in slots.keys {
                guard let s = slots[id] else { continue }
                apply(s.listener.poll(), to: id)
            }
            return slots.values.map { ($0.watch, $0.probe) }
        }
        for (watch, probe) in active { probe.flush(watch, sinceNs: sinceNs) }
        q.sync { recomputeLocked() }
        let end = Date().addingTimeInterval(1)
        while q.sync(execute: { slots.values.contains { !$0.parted.isEmpty } }), Date() < end { usleep(1000) }
    }

    /// One look put in by hand for a folder that listens, `alsoSeen` as an earlier look of the listener's that comes late; then the ids of
    /// the requests whose end is still waited for.
    func applyForChecks(_ update: Waiting.Ask.Update, to key: String, alsoSeen: [Waiting.Ask.Request] = []) -> [String] {
        q.sync {
            apply(update, to: key, alsoSeen: alsoSeen)
            return (slots[key]?.parted.keys).map { $0.sorted() } ?? []
        }
    }

    /// What the strip and the list draw, set by hand (the checks: the bar and the chat draw these rows, with no board behind them).
    /// Main thread; the next real look at the boards (`merged` changing) replaces them.
    func drawForChecks(rows: [WaitingRowValue], strip: WaitingStripValue) {
        self.rows = rows
        self.strip = strip
    }

    /// What the views would draw (waited for).
    var snapshot: (rows: [WaitingRowValue], strip: WaitingStripValue) { q.sync { (merged.rows, merged.strip) } }
    var setupSnapshot: [String: WaitingSetupValue] { q.sync { setupValues } }
    /// Which folders listen, and whether each listener asks for questions (the checks: only a folder with a profile that has it on listens,
    /// and every listener asks for them).
    var listenerSnapshot: [String: Bool] { q.sync { slots.mapValues { $0.listener.includesQuestions } } }
    var bindingSnapshot: [String: WaitingBinding] { q.sync { bindings } }
    /// Whether the fallback settings timer is currently armed (false when no slot is active or after `stop()`).
    var timerActive: Bool { q.sync { timer != nil } }
    /// Whether the one-shot row-refresh timer is currently armed (false when no visible time changes are pending or after `stop()`).
    var rowTimerActive: Bool { q.sync { rowTimer != nil } }
    /// Target fire date of the one-shot row-refresh timer, if armed.
    var rowTimerTarget: Date? { q.sync { rowTimerFireAt } }
    /// How many active `BoardWatch` slots are attached right now.
    var activeWatchCount: Int { q.sync { slots.count } }
}

/// Weak reference wrapper for crossing a `@Sendable` callback boundary onto `WaitingModel.q`.
private final class WeakBox<T: AnyObject>: @unchecked Sendable {
    weak var value: T?
    init(_ value: T) { self.value = value }
}

/// Synchronises `WaitingModel.lookNow()` (checks) with a slot's `BoardWatch` queue without touching `Board` off that queue.
private final class BoardProbe: @unchecked Sendable {
    private let cond = NSCondition()
    private var count = 0
    private var lastNs: UInt64 = 0
    private var stopped = false

    func markRefresh() {
        let now = DispatchTime.now().uptimeNanoseconds
        cond.lock()
        count += 1
        lastNs = now
        cond.broadcast()
        cond.unlock()
    }

    func markStopped() {
        cond.lock()
        stopped = true
        cond.broadcast()
        cond.unlock()
    }

    /// Drives `watch` so a `Board.refresh()` strictly after `sinceNs` has finished its `onChange` delivery onto `WaitingModel.q`.
    func flush(_ watch: Waiting.BoardWatch, sinceNs: UInt64, timeout: TimeInterval = 2) {
        let deadline = Date().addingTimeInterval(timeout)
        watch.lookNow()
        guard let k1 = wait(until: deadline, predicate: { self.lastNs >= sinceNs }) else { return }
        watch.lookNow()
        guard let k2 = wait(until: deadline, predicate: { self.count > k1 }) else { return }
        watch.lookNow()
        _ = wait(until: deadline) { self.count > k2 }
    }

    private func wait(until deadline: Date, predicate: () -> Bool) -> Int? {
        cond.lock()
        defer { cond.unlock() }
        while !stopped, !predicate() {
            if !cond.wait(until: deadline) { return nil }
        }
        return stopped ? nil : count
    }
}
