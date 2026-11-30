// LimitReset: "Use a week reset…" in the menu bar menu (MenuUsage.swift) opens Claude Code's own `/limit-reset weekly` in
// a Terminal window, on the profile's folder. Claude Code says what is left and asks before it uses one; cl_quick shows
// no count, claims nothing itself and never retries. Since cl_kit 26.11.11 the rules and the script are the kit's
// (ClaudeAuth's WeekReset, shared with cl_audit): the gate on Claude Code's reset feature as the folder's own config file
// records it, the week threshold (95%), the command and the Terminal script. What stays here is cl_quick's own: the time of
// its last sign-in on each folder (the gate's `notBefore`), where its scripts are kept, and how it opens Terminal (cl_kit's
// AuthTools.system.openTerminal: `open -a Terminal`). No AppleScript, no keystrokes posted, no other way of launching
// Terminal; nothing is read from the Keychain and no token is seen.

import AppKit
import ClaudeAuth
import Runs

/// Whether a profile's Claude Code offers the resets (WeekReset.Gate: the feature on in the folder's config file, not the
/// older one that uses a 5-hour reset without asking, a stamp under 24 hours old), with cl_quick's own last sign-in time
/// per folder as the gate's `notBefore`.
enum QCResetGate {
    /// The kit's gate: the record read again only when it changed.
    static let gate = WeekReset.Gate()

    /// The folder as the kit names it.
    static func folder(_ path: String) -> AuthFolder { AuthFolder(path: expand(path), isDefault: ClaudeFolder.isDefault(path)) }

    /// Whether a profile's Claude Code has the resets on (a seam: the checks and the picture put their own here).
    static var isOn: (Profile) -> Bool = { p in
        let f = folder(p.folder)
        return gate.offered(f, notBefore: switchedAt[f.recordPath])
    }

    /// When cl_quick last signed each config file's folder in to an account (by the file's path), kept in memory: the cache
    /// of features in the file is the account's from before until Claude Code fetches again (a newer stamp). Lost at relaunch,
    /// when the item follows the cache's own age.
    private(set) static var switchedAt: [String: Date] = [:]
    /// A sign-in on this folder landed (a switch, a sign-in again, a wrong account, an unconfirmed one).
    static func noteSwitch(folder path: String, at: Date = Date()) { switchedAt[folder(path).recordPath] = at }
    /// (the checks)
    static func forgetSwitches() { switchedAt = [:] }
}

enum QCLimitReset {
    /// cl_quick's folder for the scripts (never the Claude Code folder); the checks put one under build/.
    static var work: URL = Files.folder.appendingPathComponent("limit-reset")

    /// Where `claude` is (off the main thread), how a script is opened in Terminal (off the main thread), and how a failure
    /// is said: the checks put stand-ins here (no Terminal, no alert).
    static var findClaude: () -> String? = { ClaudeFinder.find()?.path }
    static var openTerminal: (URL) -> Bool = { AuthTools.system.openTerminal($0) }
    static var tell: (String) -> Void = { why in
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Claude Code's reset screen couldn't open"
        a.informativeText = why
        a.addButton(withTitle: "OK")
        a.runModal()
    }

    /// Removes the scripts an earlier click left (a script removes itself as it starts; one Terminal never ran stays) once
    /// they are over 10 minutes old: `limit-reset-*.command` in cl_quick's own folder, nothing else.
    static func sweep(now: Date = Date()) {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: work.path)) ?? [] where name.hasPrefix("limit-reset-") && name.hasSuffix(".command") {
            let url = work.appendingPathComponent(name)
            let at = (try? fm.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
            if let at, now.timeIntervalSince(at) > 10 * 60 { try? fm.removeItem(at: url) }
        }
    }

    /// Opens Claude Code's `/limit-reset weekly` in Terminal on the profile's folder. Looks for `claude` off the main thread,
    /// writes the kit's script (owner only, removing itself as it starts) and hands it to Terminal. A folder that isn't there
    /// as a plain folder, no `claude`, or a Terminal that wouldn't open it is said plainly; nothing is started then.
    static func open(_ p: Profile) {
        let folder = QCResetGate.folder(p.folder)
        let shown = tilde(folder.path)
        DispatchQueue.global(qos: .userInitiated).async {
            sweep()
            let failure: String? = {
                guard AuthTools.system.mayLaunch("limit-reset", folder) else { return "\(shown) isn't there as a plain folder." }
                guard let claude = findClaude() else { return ClaudeInstall.missing + "." }
                let script = work.appendingPathComponent("limit-reset-\(UUID().uuidString).command")
                guard (try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)) != nil,
                      WeekReset.writeScript(claude: claude, folder: folder, to: script, removesItself: true,
                                            title: "Claude Code for \(shown): \(WeekReset.command)", shown: shown)
                else { return "cl_quick couldn't write its script." }
                guard openTerminal(script) else {
                    try? FileManager.default.removeItem(at: script)
                    return "Terminal didn't open it. Try again."
                }
                return nil
            }()
            if let failure { DispatchQueue.main.async { tell(failure) } }
        }
    }
}
