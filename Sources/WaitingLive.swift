// Waiting on you, is a row's process still the one that made it? A row stands for a Claude Code process (and, for a request, the helper
// that waits for the answer). Every few seconds each row is looked at again, with no process run: signal 0 for "is it there", and the
// process's own start time, from its own record (`proc_pidinfo`). A number the system has given to a later process (a pid reused)
// must never keep a dead row alive: an event (or the request) was written by the process, so the process started before it, and one
// that started after it is another. (Claude Code's status file has a `procStart` too, but its format is undocumented, so it isn't used.)
// Everything that touches the system comes in through the closures, so the checks run it with stand-ins.

import ClaudeHooks
import Darwin
import Foundation

struct WaitingLive {
    /// Signal 0: the process is there.
    var alive: (Int32) -> Bool = Waiting.isAlive
    /// When the process started (its own record); nil when it can't be told.
    var startedAt: (Int32) -> Date? = { WaitingLive.startOf(pid: $0) }

    /// How much later than an event a process may have started and still be the one that made it (the helper stamps its request a
    /// moment after it starts, and seconds are all the system's start time has).
    static let slack: TimeInterval = 5

    /// The process is there and is the one that wrote something at `event`.
    func same(_ pid: Int32, since event: Date) -> Bool {
        guard alive(pid) else { return false }
        if let s = startedAt(pid), s > event.addingTimeInterval(Self.slack) { return false }
        return true
    }

    /// A board row's session: its process is the one that told the hooks.
    func sessionOK(_ row: Waiting.Row) -> Bool {
        guard let pid = row.pid else { return true }
        return same(pid, since: row.since)
    }

    /// What became of a request, in what cl_quick can tell from the processes alone.
    enum Request: Equatable {
        case ok                  // both are there: it can be answered
        case sessionGone         // Claude's process ended (or its number is another's): nothing to answer or to open
        case helperGone          // the helper that waits for the answer ended: cl_quick can no longer answer, the session may still wait
    }

    func request(_ r: Waiting.Ask.Request) -> Request {
        guard same(r.claudePid, since: r.time) else { return .sessionGone }
        guard same(r.helperPid, since: r.time) else { return .helperGone }
        return .ok
    }

    // MARK: the system

    /// When a process started, from its own record (no process run).
    static func startOf(pid: Int32) -> Date? {
        var info = proc_bsdinfo()
        let n = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
        guard n == Int32(MemoryLayout<proc_bsdinfo>.size), info.pbi_start_tvsec > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1e6)
    }
}
