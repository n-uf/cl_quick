// Waiting on you, Open: bring a waiting session forward. A terminal session: the Terminal (or iTerm) window whose tab's tty is
// the session's, found by asking the terminal for its tabs' ttys (AppleScript's `tty of tab`) and comparing them here, as a
// pure function (`pick`), then the one tab selected and its window raised. The Claude app: the app is brought forward (not the
// exact session). Anything else: nothing, with a quiet note.
//
// Automation: macOS asks the person once, the first time cl_quick talks to a terminal, in the words of the app's own
// NSAppleEventsUsageDescription (Info.plist). cl_quick asks only for an Open on a terminal session whose terminal is running;
// never at launch, never for a row that isn't a terminal one, and it never starts a terminal that isn't running. A "no" is
// said plainly and the terminal is still brought forward as an app.
//
// Everything that touches the system (a running app, the permission, running a script) comes in through `WaitingOpen.System`,
// so the checks run the whole decision with stand-ins and no AppleScript.

import AppKit
import Foundation

enum WaitingOpen {
    enum Terminal: String, CaseIterable {
        case terminal, iterm
        var bundleID: String { self == .terminal ? "com.apple.Terminal" : "com.googlecode.iterm2" }
        var name: String { self == .terminal ? "Terminal" : "iTerm" }
    }

    /// One tab of a terminal, as its list script prints it.
    struct Tab: Equatable {
        var terminal: Terminal
        var window: Int
        var tab: Int
        var tty: String
    }

    /// What Open did, in words for the quiet note (nil: nothing to say).
    enum Outcome: Equatable {
        case shown
        case terminalOnly(String)          // the terminal came forward, its tab wasn't found or selected
        case needsAutomation(String)       // the person said no (or macOS did): how to allow it
        case note(String)
        var message: String? {
            switch self {
            case .shown: return nil
            case .terminalOnly(let s), .needsAutomation(let s), .note(let s): return s
            }
        }
    }

    // MARK: pure

    /// `ttys003` from `/dev/ttys003` or `ttys003`; nil for anything else (a value that isn't a tty never reaches a script).
    static func normalize(_ tty: String?) -> String? {
        guard var t = tty?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        if t.hasPrefix("/dev/") { t.removeFirst(5) }
        guard t.hasPrefix("tty"), t.count > 3, t.count <= 16,
              t.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.alphanumerics.contains($0) }) else { return nil }
        return t
    }

    /// The tab whose tty is the session's: the first, in the order the terminals gave them.
    static func pick(_ tabs: [Tab], tty: String?) -> Tab? {
        guard let want = normalize(tty) else { return nil }
        return tabs.first { normalize($0.tty) == want }
    }

    /// The list script's output: lines `window<TAB>tab<TAB>tty`. Lines that aren't that are left out.
    static func parse(_ output: String, terminal: Terminal) -> [Tab] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 3, let w = Int(f[0]), let t = Int(f[1]), t > 0, let tty = normalize(f[2]) else { return nil }
            return Tab(terminal: terminal, window: w, tab: t, tty: tty)
        }
    }

    /// The separator, set before any `tell`: inside a terminal's own `tell`, a bare `tab` is the terminal's class "tab", not the
    /// character, so the character is made by its code, outside.
    static let separator = "set sep to (character id 9)"

    /// The script that lists a terminal's tabs: `window id, tab number, tty`, one per line.
    static func listScript(_ t: Terminal) -> String {
        switch t {
        case .terminal:
            return """
            \(separator)
            tell application id "com.apple.Terminal"
              set out to ""
              repeat with w in windows
                set wid to id of w
                set n to count of tabs of w
                repeat with i from 1 to n
                  set out to out & wid & sep & i & sep & (tty of tab i of w) & linefeed
                end repeat
              end repeat
              return out
            end tell
            """
        case .iterm:
            return """
            \(separator)
            tell application id "com.googlecode.iterm2"
              set out to ""
              repeat with w in windows
                set wid to id of w
                set i to 0
                repeat with t in tabs of w
                  set i to i + 1
                  repeat with s in sessions of t
                    set out to out & wid & sep & i & sep & (tty of s) & linefeed
                  end repeat
                end repeat
              end repeat
              return out
            end tell
            """
        }
    }

    /// The script that selects a tab and raises its window. Only numbers go into it (a picked tab's, from `parse`).
    static func focusScript(_ tab: Tab) -> String {
        switch tab.terminal {
        case .terminal:
            return """
            tell application id "com.apple.Terminal"
              set w to (first window whose id is \(tab.window))
              set selected tab of w to tab \(tab.tab) of w
              set index of w to 1
              activate
            end tell
            """
        case .iterm:
            return """
            tell application id "com.googlecode.iterm2"
              set w to (first window whose id is \(tab.window))
              select w
              tell tab \(tab.tab) of w to select
              activate
            end tell
            """
        }
    }

    // MARK: the system

    enum Permission: Equatable { case allowed, denied, notRunning }

    /// What Open needs from the system.
    struct System {
        var isRunning: (String) -> Bool
        /// Asks macOS whether cl_quick may control the app; it asks the person the first time (and only then).
        var permission: (String) -> Permission
        /// Runs an AppleScript; nil when it failed.
        var run: (String) -> String?
        /// Brings an app forward as an app; false when it isn't running.
        var activate: (String) -> Bool
        /// The terminal a process is on (`ttys003`), when the request didn't say.
        var ttyOfProcess: (Int32) -> String?

        static let real = System(
            isRunning: { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty },
            permission: realPermission,
            run: realRun,
            activate: { id in
                guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { return false }
                return app.activate(options: [.activateAllWindows])
            },
            ttyOfProcess: { WaitingOpen.ttyOf(pid: $0) })
    }

    /// The Claude app's bundle id.
    static let claudeApp = "com.anthropic.claudefordesktop"

    /// Opens what a row stands for. Blocking while macOS asks the person: call it off the main thread (`run` hops to the main
    /// thread for the scripts itself when it needs to).
    static func open(_ b: WaitingBinding, system s: System = .real) -> Outcome {
        switch b.place {
        case .claudeApp:
            return s.activate(claudeApp) ? .shown : .note("The Claude app isn't open.")
        case .elsewhere:
            return .note("This one can't be brought forward from here.")
        case .terminal:
            guard let tty = normalize(b.tty) ?? b.pid.flatMap({ s.ttyOfProcess($0) }) else {
                return .note("cl_quick can't tell which window this session is in.")
            }
            var anyRunning = false
            var denied: Terminal?
            for t in Terminal.allCases where s.isRunning(t.bundleID) {
                anyRunning = true
                switch s.permission(t.bundleID) {
                case .notRunning: continue
                case .denied: denied = denied ?? t; continue
                case .allowed: break
                }
                guard let listed = s.run(listScript(t)) else { continue }
                if let tab = pick(parse(listed, terminal: t), tty: tty) {
                    return s.run(focusScript(tab)) != nil ? .shown : .terminalOnly("\(t.name) didn't bring the window forward.")
                }
            }
            if let d = denied {
                _ = s.activate(d.bundleID)
                return .needsAutomation("To bring the exact window forward, allow cl_quick to control \(d.name): System Settings, Privacy & Security, Automation.")
            }
            if !anyRunning { return .note("No terminal window with this session is open.") }
            return .note("That window wasn't found; it may have been closed.")
        }
    }

    // MARK: the real system

    private static func realPermission(_ bundleID: String) -> Permission {
        let id = Array(bundleID.utf8)
        var target = AEAddressDesc()
        guard AECreateDesc(DescType(typeApplicationBundleID), id, id.count, &target) == noErr else { return .denied }
        defer { AEDisposeDesc(&target) }
        // asks the person the first time, in NSAppleEventsUsageDescription's words; the answer is macOS's from then on
        let status = AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), true)
        switch status {
        case noErr: return .allowed
        case OSStatus(procNotFound): return .notRunning
        default: return .denied
        }
    }

    /// AppleScript through the system's own interpreter, on the main thread (NSAppleScript's rule).
    private static func realRun(_ source: String) -> String? {
        var result: String?
        let work = {
            var error: NSDictionary?
            guard let script = NSAppleScript(source: source) else { return }
            let d = script.executeAndReturnError(&error)
            if error == nil { result = d.stringValue ?? "" }
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
        return result
    }

    /// The terminal a process is on (`ttys003`), from its own record (no process run): the controlling terminal's device.
    static func ttyOf(pid: Int32) -> String? {
        var info = proc_bsdinfo()
        let n = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
        guard n == Int32(MemoryLayout<proc_bsdinfo>.size), info.e_tdev != 0, info.e_tdev != UInt32.max else { return nil }
        guard let name = devname(dev_t(info.e_tdev), S_IFCHR) else { return nil }
        return normalize(String(cString: name))
    }
}
