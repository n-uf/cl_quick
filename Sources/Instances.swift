// Instances: other running copies of cl_quick. "Reopen cl_quick" (Screenshot.swift) starts a new copy while the old one is
// still quitting; the new copy must not take the Quick chat shortcut or sweep the private folders until it is alone.
// Main thread only; nothing here blocks it (a timer polls, 0.1 s apart).

import AppKit

enum QCInstances {
    /// How many other copies of this app (same bundle id, this process left out, none already terminated) are running. A
    /// seam: checks put a stand-in here, and a process with no bundle id (a check binary) has no other copies.
    static var others: () -> Int = {
        guard let id = Bundle.main.bundleIdentifier else { return 0 }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.processIdentifier != me && !$0.isTerminated }.count
    }

    /// Runs `body` once no other copy is running: at once (before this returns) when none is, else after the first poll that
    /// finds none, or after `limit` seconds whatever is running (a copy that never quits must not hold this one back).
    /// `alone`: whether it ran because none was left.
    static func whenAlone(limit: TimeInterval = 5, interval: TimeInterval = 0.1, then body: @escaping (_ alone: Bool) -> Void) {
        guard Thread.isMainThread else { DispatchQueue.main.async { whenAlone(limit: limit, interval: interval, then: body) }; return }
        guard others() > 0 else { body(true); return }
        let end = Date().addingTimeInterval(limit)
        func poll() {
            if others() == 0 { body(true) }
            else if Date() >= end { body(false) }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + interval) { poll() } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + interval) { poll() }
    }
}
