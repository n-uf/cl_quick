// Waiting on you, Open: bring a waiting session forward. A terminal session: the Terminal (or iTerm) window whose tab's tty is
// the session's, found by asking the terminal for its tabs' ttys (AppleScript's `tty of tab`) and comparing them here, as a
// pure function (`pick`), then the one tab selected and its window raised. The Claude app: the exact session, when the app's own
// store has it (AppSessions maps Claude Code's session id to the app's `local_` id, and the app's `claude://code/continue` link
// opens it); the app is also brought forward. A session the app doesn't have (or has archived) or a link the system refuses:
// the app comes forward on whatever it showed, with a quiet note. The app is never started for this. The link is the app's
// internal, undocumented behaviour, so every miss falls back that way. Anything else: nothing, with a quiet note.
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

    /// What an AppleScript came to.
    enum Script: Equatable {
        case ok(String)
        case failed(code: Int, message: String)
        /// -1743 (not allowed to send Apple events to the app) and -1744 (it would need the person's consent).
        var isRefusal: Bool { if case .failed(let c, _) = self { return c == -1743 || c == -1744 }; return false }
        var logWords: String {
            switch self {
            case .ok: return "ok"
            case .failed(let c, let m): return "error=\(c) \(m.prefix(120))"
            }
        }
    }

    /// What Open needs from the system.
    struct System {
        var isRunning: (String) -> Bool
        /// Asks macOS whether cl_quick may control the app; it asks the person the first time (and only then).
        var permission: (String) -> Permission
        /// Runs an AppleScript: its text result, or the error macOS gave (number and message).
        var run: (String) -> Script
        /// Brings an app forward as an app; false when it isn't running or LaunchServices refused.
        var activate: (String) -> Bool
        /// The terminal a process is on (`ttys003`), when the request didn't say.
        var ttyOfProcess: (Int32) -> String?
        /// One line for the Open log (what was tried and what came of it; never a row's text). The checks collect them.
        var log: (String) -> Void = { _ in }
        /// The Claude app's own session for a Claude Code session id (blocking file reads). The stand-ins answer without files.
        var appSession: (String) -> AppSessions.Found = { _ in .none }
        /// Opens a `claude://` link in the Claude app, bringing it forward; false when the system refused. The stand-ins open nothing.
        var openURL: (URL) -> Bool = { _ in false }
        /// Shows a hidden app again (a link's own activation doesn't). Does nothing for an app that isn't hidden.
        var unhide: (String) -> Void = { _ in }

        static let real = System(
            isRunning: { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty },
            permission: realPermission,
            run: realRun,
            activate: realActivate,
            ttyOfProcess: { WaitingOpen.ttyOf(pid: $0) },
            log: { OpenLog.write($0) },
            appSession: { AppSessions.find(cliSession: $0) },
            openURL: realOpenURL,
            unhide: { id in
                if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first, app.isHidden { _ = app.unhide() }
            })
    }

    /// The Claude app's bundle id.
    static let claudeApp = "com.anthropic.claudefordesktop"

    /// Opens what a row stands for. Blocking while macOS asks the person: call it off the main thread (`run` hops to the main
    /// thread for the scripts itself when it needs to).
    static func open(_ b: WaitingBinding, system s: System = .real) -> Outcome {
        switch b.place {
        case .claudeApp:
            // The app's link takes its own `local_` id, which its private session files map from Claude Code's session id
            // (AppSessions). A live session: the app is unhidden if it was hidden, and the link opens the session and brings the
            // app forward (no second activation). The link can land on the app's Code home instead when the session belongs to
            // another account signed in to the app; that fails soft, and cl_quick can't tell. No such session, an archived one or
            // a refused link: the app only comes forward, on whatever it showed, and a quiet note says so. Never started for this.
            guard s.isRunning(claudeApp) else {
                s.log("open place=claudeApp result=not-running")
                return .note("The Claude app isn't open.")
            }
            var result = "not-found"
            var link: URL?
            switch s.appSession(b.session) {
            case .live(let id): link = AppSessions.url(for: id)          // nil for an id of a shape the app wouldn't take
            case .archived: result = "archived"
            case .none: break
            }
            if let link {
                s.unhide(claudeApp)          // the link's own activation doesn't show a hidden app
                result = s.openURL(link) ? "session" : "refused"
            }
            if result == "session" { s.log("open place=claudeApp result=session"); return .shown }       // the link opened the session
            let ok = s.activate(claudeApp)
            s.log("open place=claudeApp result=\(result)" + (ok ? "" : " activate=refused"))
            if !ok { return .note("The Claude app didn't come forward. Open it from the Dock.") }
            switch result {
            case "refused": return .note("The Claude app came forward; it didn't open this session.")
            case "archived": return .note("The Claude app came forward; this session is archived there.")
            default: return .note("The Claude app came forward; this session wasn't found in it.")
            }
        case .elsewhere:
            s.log("open place=elsewhere result=unsupported")
            return .note("This one can't be brought forward from here.")
        case .terminal:
            guard let tty = normalize(b.tty) ?? b.pid.flatMap({ s.ttyOfProcess($0) }) else {
                s.log("open place=terminal result=no-tty pid=\(b.pid.map(String.init) ?? "none")")
                return .note("cl_quick can't tell which window this session is in.")
            }
            var anyRunning = false
            var denied: Terminal?
            var broke: (Terminal, String)?          // a terminal that didn't answer: which, and its error
            for t in Terminal.allCases where s.isRunning(t.bundleID) {
                anyRunning = true
                switch s.permission(t.bundleID) {
                case .notRunning: continue
                case .denied: s.log("open place=terminal app=\(t.name) permission=denied"); denied = denied ?? t; continue
                case .allowed: break
                }
                let listed = s.run(listScript(t))
                guard case .ok(let out) = listed else {
                    s.log("open place=terminal app=\(t.name) list \(listed.logWords)")
                    if listed.isRefusal { denied = denied ?? t } else { broke = broke ?? (t, listed.logWords) }
                    continue
                }
                let tabs = parse(out, terminal: t)
                if let tab = pick(tabs, tty: tty) {
                    let focused = s.run(focusScript(tab))
                    s.log("open place=terminal app=\(t.name) tty=\(tty) window=\(tab.window) tab=\(tab.tab) focus \(focused.logWords)")
                    if case .ok = focused { return .shown }
                    _ = s.activate(t.bundleID)
                    return focused.isRefusal
                        ? .needsAutomation("To bring the exact window forward, allow cl_quick to control \(t.name): System Settings, Privacy & Security, Automation.")
                        : .terminalOnly("\(t.name) didn't bring the window forward.")
                }
                s.log("open place=terminal app=\(t.name) tty=\(tty) tabs=\(tabs.count) result=not-found")
            }
            if let d = denied {
                _ = s.activate(d.bundleID)
                return .needsAutomation("To bring the exact window forward, allow cl_quick to control \(d.name): System Settings, Privacy & Security, Automation.")
            }
            if let (t, _) = broke {
                _ = s.activate(t.bundleID)
                return .terminalOnly("\(t.name) didn't answer, so its window couldn't be found.")
            }
            if !anyRunning {
                s.log("open place=terminal tty=\(tty) result=no-terminal-running")
                return .note("No terminal window with this session is open.")
            }
            return .note("That window wasn't found; it may have been closed.")
        }
    }

    // MARK: the real system

    /// Brings a running app forward through LaunchServices (what `open -a` does), not `NSRunningApplication.activate`: the quick
    /// chat is a non-activating panel of an accessory app, so cl_quick is never the active app when Open is pressed, and since
    /// macOS 14 an app that isn't active can't take the front for another (activate answers true and nothing moves). Reopening
    /// through NSWorkspace also unhides the app and shows its window when it has none open. Blocks for the answer (call it off
    /// the main thread); false when the app isn't running or LaunchServices said no.
    private static func realActivate(_ bundleID: String) -> Bool {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first, let url = app.bundleURL else { return false }
        if app.isHidden { _ = app.unhide() }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.addsToRecentItems = false
        final class Box { var error: Error? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in box.error = error; done.signal() }
        guard done.wait(timeout: .now() + 5) == .success else { OpenLog.write("activate \(bundleID) timeout"); return false }
        if let e = box.error { OpenLog.write("activate \(bundleID) error=\((e as NSError).domain)/\((e as NSError).code)"); return false }
        return true
    }

    /// Opens a `claude://` link in the running Claude app itself (not whichever app is the scheme's default), activating it.
    /// Blocks for the answer (off the main thread); false when the app isn't running, the system refused or it didn't answer.
    private static func realOpenURL(_ link: URL) -> Bool {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: claudeApp).first, let appURL = app.bundleURL else { return false }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.addsToRecentItems = false
        final class Box { var error: Error? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        NSWorkspace.shared.open([link], withApplicationAt: appURL, configuration: config) { _, error in box.error = error; done.signal() }
        guard done.wait(timeout: .now() + 5) == .success else { OpenLog.write("open-link timeout"); return false }
        if let e = box.error { OpenLog.write("open-link error=\((e as NSError).domain)/\((e as NSError).code)"); return false }
        return true
    }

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
    private static func realRun(_ source: String) -> Script {
        var result = Script.failed(code: -1, message: "the script didn't start")
        let work = {
            var error: NSDictionary?
            guard let script = NSAppleScript(source: source) else { result = .failed(code: -1, message: "the script didn't compile"); return }
            let d = script.executeAndReturnError(&error)
            if let error {
                result = .failed(code: (error[NSAppleScript.errorNumber] as? Int) ?? -1,
                                 message: (error[NSAppleScript.errorMessage] as? String) ?? "no message")
            } else {
                result = .ok(d.stringValue ?? "")
            }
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

/// What Open tried and what came of it, one line each, in `<cl_quick folder>/waiting/open.log` (the per-profile waiting.log is the
/// hooks' own and is read by the board, so it isn't written here). Times, places, outcomes and error codes only: no row text, no
/// command. Kept small: past `limit` bytes the file is renamed to `open.log.1`.
enum OpenLog {
    static let limit = 64 * 1024
    private static let lock = NSLock()

    static var url: URL { Files.folder.appendingPathComponent("waiting").appendingPathComponent("open.log") }

    private static let stamp = ISO8601DateFormatter()

    static func line(_ text: String, at date: Date = Date()) -> String {
        stamp.string(from: date) + " " + text.replacingOccurrences(of: "\n", with: " ") + "\n"
    }

    static func write(_ text: String, to file: URL = OpenLog.url, at date: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        let fm = FileManager.default
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let size = (try? fm.attributesOfItem(atPath: file.path))?[.size] as? Int, size > limit {
            let old = file.appendingPathExtension("1")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: file, to: old)
        }
        guard let data = line(text, at: date).data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: file) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
        } else {
            fm.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600])          // owner only, like the rest of cl_quick's waiting folder
        }
    }
}
