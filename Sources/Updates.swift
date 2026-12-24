// Updates: tells the operator when a newer cl_quick has been released. Nothing is downloaded or installed by the app.
//
// The check is cl_kit's (AppLifecycle's UpdateChecker, cl_audit's too): about once a day, and a little after launch, it asks GitHub for
// the latest release (GET https://api.github.com/repos/n-uf/cl_quick/releases/latest), anonymously: no token, no cookies, only a
// generic User-Agent, "cl_quick". A tag newer than the app's own version shows "Update available: 26.11.3" in the menu bar menu;
// the item opens the release's page in the browser. No releases yet shows nothing; GitHub's rate limit is tried again the next day.
// Settings ▸ General ▸ App ▸ Updates turns it off; off makes no request at all.
//
// It keeps two things in updates.json beside settings.json: when it last asked and the newest release seen (version and page).
// Nothing about chats. What is here is what the menu needs: the answer at hand on the main thread.

import AppLifecycle
import Foundation
import os

/// The app's one update check. Main thread (`@unchecked Sendable`: what changes is touched there alone, but for `on`, which has its lock).
/// It looks until `stop`, or until nothing holds it.
final class AppUpdates: @unchecked Sendable {
    static let repository = UpdateChecker.Repository("n-uf/cl_quick")!

    private let checker: UpdateChecker
    private let on: OSAllocatedUnfairLock<Bool>
    private var known: UpdateChecker.Update?
    private var running: Task<Void, Never>?

    /// `ask` and `now` are for the checks.
    init(current: String, file: URL?, isOn: Bool, ask: @escaping @Sendable (UpdateChecker.Repository) async -> UpdateChecker.Answer = UpdateChecker.github,
         now: @escaping @Sendable () -> Date = { Date() }) {
        let on = OSAllocatedUnfairLock(initialState: isOn)
        self.on = on
        checker = UpdateChecker(repository: Self.repository, current: current, file: file, enabled: { on.withLock { $0 } }, ask: ask, now: now)
    }

    /// Settings ▸ Updates. Turned on, what was known shows again; the next request is made when one is due.
    var isOn: Bool {
        get { on.withLock { $0 } }
        set {
            guard newValue != isOn else { return }
            on.withLock { $0 = newValue }
            guard newValue else { return }
            let checker = self.checker
            Task { @MainActor [weak self] in
                let update = await checker.available
                self?.known = update
            }
        }
    }

    /// The newer release to show, or nil: none known, not newer than this one, or the check is off.
    var available: UpdateChecker.Update? { isOn ? known : nil }

    /// Looks a little after a launch, then once an hour whether a day has passed.
    func start(firstAfter delay: TimeInterval = .random(in: 45...90)) {
        guard running == nil else { return }
        // (the task runs until it is cancelled, so it holds the checker alone: holding this too, neither would ever go)
        let checker = self.checker
        running = Task { [weak self] in
            await checker.run(firstAfter: delay) { [weak self] update in Task { @MainActor [weak self] in self?.known = update } }
        }
    }
    func stop() { running?.cancel(); running = nil }
    deinit { running?.cancel() }
}
