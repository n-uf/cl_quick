// BackgroundReads: reads usage in the background while cl_quick runs, so the icon and the menu's numbers stay under the 15
// minutes after which they are old (QuickChatLevel.ages' greyAfter), even when nobody opens the menu or the chat.
//
// What is decided where:
// - QCBackgroundDue.isDue: the one rule, a pure function of the numbers' time, the last try's start and `now`. A profile's
//   numbers are read again once they are 13 minutes old (or none are known), and after a try that brought none, 13 minutes after
//   that try STARTED, so a slow or failed read never pushes the next one later. 13 and not 15: a read takes 10 to 40 seconds
//   and the timer 15 seconds plus its tolerance, and the numbers must still be under 15 minutes when the answer is in.
// - QCBackgroundClock: when a check may run at all, a pure value too: not before a minute after launch, not while the Mac
//   sleeps, not before 30 seconds after it woke (the network needs them).
// - QCBackgroundReader: the timer and the wake notifications. They only call the two above and the refresher's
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
    /// The Mac woke: the next check is 30 seconds on, and it is one check (the timer's missed ticks are not made up).
    mutating func woke(at now: Date) { asleep = false; notBefore = now.addingTimeInterval(Self.afterWake) }
}

/// The timer and the wake notifications. Started once by the app (`start()`), never by a picture or a check.
final class QCBackgroundReader {
    static let shared = QCBackgroundReader()
    /// How often the timer looks, and how late the system may be (together 18 seconds: see QCBackgroundDue).
    static let interval: TimeInterval = 15, tolerance: TimeInterval = 3

    /// What a tick does when a check may run (the app: the refresher's `backgroundCheck`); the checks replace it.
    var check: (Date) -> Void = { QCMenuUsageRefresher.shared.backgroundCheck(store: .shared, now: $0) }
    /// The clock (the checks replace it).
    var now: () -> Date = { Date() }

    private(set) var clock: QCBackgroundClock
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    /// The timer is running.
    var started: Bool { timer != nil }

    init(launchedAt: Date = Date()) { clock = QCBackgroundClock(launchedAt: launchedAt) }

    func start() {
        guard timer == nil else { return }
        clock = QCBackgroundClock(launchedAt: now())
        let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = Self.tolerance
        RunLoop.main.add(t, forMode: .common)
        timer = t
        let nc = NSWorkspace.shared.notificationCenter
        observers = [
            nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.willSleep() },
            nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.didWake() },
        ]
    }

    func stop() {
        timer?.invalidate(); timer = nil
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver); observers = []
    }

    /// One look: a check when the clock lets it.
    func tick() {
        let t = now()
        guard clock.mayCheck(t) else { return }
        check(t)
    }

    func willSleep() { clock.slept() }
    func didWake() { clock.woke(at: now()) }
}
