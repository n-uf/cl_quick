// BackgroundReads: reads usage in the background while cl_quick runs, so the icon and the menu's numbers stay under the 15
// minutes after which they are old (QuickChatLevel.ages' greyAfter), even when nobody opens the menu or the chat.
//
// What is decided where:
// - QCBackgroundDue.isDue / dueAt: the one rule, a pure function of the numbers' time, the last try's start and `now`. A profile's
//   numbers are read again once they are 13 minutes old (or none are known), and after a try that brought none, 13 minutes after
//   that try STARTED, so a slow or failed read never pushes the next one later. 13 and not 15: a read takes 10 to 40 seconds
//   and the timer tolerance is 3 seconds, and the numbers must still be under 15 minutes when the answer is in.
// - QCBackgroundClock: when a check may run at all, a pure value too: not before a minute after launch, not while the Mac
//   sleeps, not before 30 seconds after it woke (the network needs them).
// - QCBackgroundReader: a single one-shot timer armed for `max(clock.notBefore, nextDueDate)` and the sleep/wake notifications
//   (disarmed completely while asleep or when no profile is eligible: 0 wakeups). It calls the refresher's
//   `backgroundCheck`, which queues the due profiles into the refresher's own queue (one at a time, the same 40 second give-up,
//   the same account rules, a signed-out or broken sign-in left alone). cl_audit's numbers of the same account count as the
//   profile's (ProfileStore.level), so while it reads them nothing is asked here; none are read sooner or later for it.
// The gap between background tries is always 13 minutes whatever the last tries ended with (no longer gaps after no numbers or
// no answer); the menu-open wait (QCMenuUsageRefresher.wait: 3, 6, 12, 15 minutes) is a different thing and never delays a
// background read. No setting, no words in the UI. How many profiles fit: the timer is late by 18 seconds at most (15 and a
// 3 second tolerance), so a read starts when the numbers are at most 13:18 old; the reads run one after the other, so the last
// of n numbers ends before 15:00 while n times the read's time is under 102 seconds: 2 profiles that take the whole 40
// seconds, 4 at 25 seconds each, 6 at 15 seconds (a read usually takes 10 to 25). Profiles beyond that are read as soon as
// the one before has ended and their numbers may touch amber for a moment (Checks/menu simulates it).

import AppKit
import Combine

/// Whether a background read is due.
enum QCBackgroundDue {
    /// The age of the numbers (or the time since the last try started) at which a background read is due.
    static let after: TimeInterval = 13 * 60

    /// `numbersAt`: when the numbers the profile shows were reported (a chat answer's, a read's or cl_audit's: whichever brought them), nil
    /// when it has none; `lastTryStartedAt`: when the last try for it began (a menu's or a background one), nil when none was
    /// made. Due when the later of the two is `after` or more ago; nothing known at all is due.
    static func isDue(numbersAt: Date?, lastTryStartedAt: Date?, now: Date) -> Bool {
        guard let last = [numbersAt, lastTryStartedAt].compactMap({ $0 }).max() else { return true }
        return now.timeIntervalSince(last) >= after
    }

    /// The earliest date at which this profile becomes due (`now` when already due or nothing is known yet).
    static func dueAt(numbersAt: Date?, lastTryStartedAt: Date?, now: Date) -> Date {
        guard let last = [numbersAt, lastTryStartedAt].compactMap({ $0 }).max() else { return now }
        return max(now, last.addingTimeInterval(after))
    }
}

/// When a background check may run.
struct QCBackgroundClock: Equatable {
    /// The first check, after launch.
    static let firstCheckAfter: TimeInterval = 60
    /// The check after a wake: the network needs a moment.
    static let afterWake: TimeInterval = 30

    private(set) var notBefore: Date
    private(set) var asleep = false

    init(launchedAt: Date) { notBefore = launchedAt.addingTimeInterval(Self.firstCheckAfter) }

    func mayCheck(_ now: Date) -> Bool { !asleep && now >= notBefore }
    /// The Mac is going to sleep: nothing runs until it wakes.
    mutating func slept() { asleep = true }
    /// The Mac woke: the next check is 30 seconds on, and it is one check (the missed interval is not made up).
    mutating func woke(at now: Date) { asleep = false; notBefore = now.addingTimeInterval(Self.afterWake) }
}

/// The one-shot next-due timer and wake notifications. Started once by the app (`start()`), never by a picture or a check.
final class QCBackgroundReader {
    static let shared = QCBackgroundReader(observeStore: true)
    /// Floor retry spacing (if a check leaves a due item unchanged) and timer tolerance (seconds).
    static let interval: TimeInterval = 15, tolerance: TimeInterval = 3

    /// What a tick does when a check may run (the app: the refresher's `backgroundCheck`); the checks replace it.
    var check: (Date) -> Void = { QCMenuUsageRefresher.shared.backgroundCheck(store: .shared, now: $0) }
    /// The earliest date any eligible profile next becomes due (nil when nothing is eligible); the checks replace it.
    var nextDue: (Date) -> Date? = { QCMenuUsageRefresher.shared.nextBackgroundDue(store: .shared, now: $0) }
    /// The clock (the checks replace it).
    var now: () -> Date = { Date() }

    private(set) var clock: QCBackgroundClock
    private(set) var started = false
    /// The exact target date the one-shot timer is currently armed for (nil while stopped, asleep, or when nothing is due).
    private(set) var scheduledFor: Date?
    /// How many times a one-shot timer has been armed (for checks verifying idempotent `reschedule()`).
    private(set) var armCount = 0
    /// Whether a one-shot timer is currently armed on the run loop.
    var timerArmed: Bool { timer != nil }

    private let observeStore: Bool
    private var timer: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var cancellables: Set<AnyCancellable> = []

    init(launchedAt: Date = Date(), observeStore: Bool = false) {
        self.observeStore = observeStore
        clock = QCBackgroundClock(launchedAt: launchedAt)
    }

    deinit { stop() }

    func start() {
        guard !started else { return }
        started = true
        clock = QCBackgroundClock(launchedAt: now())
        let ws = NSWorkspace.shared.notificationCenter
        observers = [
            (ws, ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.willSleep() }),
            (ws, ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.didWake() }),
        ]
        if observeStore {
            let store = ProfileStore.shared
            // @Published fires in willSet: reschedule on the next main turn after the new value is stored
            store.$profiles.map { _ in () }
                .merge(with: store.$levels.map { _ in () }, store.$sharedReadings.map { _ in () }, store.$authFailed.map { _ in () })
                .sink { [weak self] _ in DispatchQueue.main.async { self?.reschedule() } }
                .store(in: &cancellables)
            QCMenuUsageRefresher.shared.changed
                .sink { [weak self] _ in self?.reschedule() }
                .store(in: &cancellables)
            let dc = NotificationCenter.default
            observers.append((dc, dc.addObserver(forName: AccountSwitcher.changed, object: nil, queue: .main) { [weak self] _ in
                self?.reschedule()
            }))
        }
        reschedule()
    }

    func stop() {
        started = false
        disarm()
        cancellables = []
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
    }

    /// Arms a single non-repeating timer for `max(clock.notBefore, nextDueDate)`, or disarms when stopped, asleep, or nothing is due.
    func reschedule() { reschedule(afterCheckAt: nil) }

    private func reschedule(afterCheckAt checkedAt: Date?) {
        guard started, !clock.asleep else {
            if timer != nil || scheduledFor != nil { disarm() }
            return
        }
        let t = now()
        guard let due = nextDue(t) else {
            if timer != nil || scheduledFor != nil { disarm() }
            return
        }
        var fireAt = max(clock.notBefore, due)
        if let checkedAt, fireAt <= checkedAt {
            fireAt = checkedAt.addingTimeInterval(Self.interval)
        }
        if let existing = scheduledFor, let timer, timer.isValid, abs(existing.timeIntervalSince(fireAt)) <= Self.tolerance {
            return
        }
        disarm()
        let delay = max(0, fireAt.timeIntervalSince(t))
        let tmr = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.tick() }
        tmr.tolerance = Self.tolerance
        RunLoop.main.add(tmr, forMode: .common)
        timer = tmr
        scheduledFor = fireAt
        armCount += 1
    }

    private func disarm() {
        timer?.invalidate()
        timer = nil
        scheduledFor = nil
    }

    /// One look: a check when the clock lets it, then arms the next one-shot timer.
    func tick() {
        disarm()
        let t = now()
        guard clock.mayCheck(t) else {
            reschedule(afterCheckAt: nil)
            return
        }
        check(t)
        reschedule(afterCheckAt: t)
    }

    func willSleep() {
        clock.slept()
        disarm()
    }

    func didWake() {
        clock.woke(at: now())
        reschedule()
    }
}
