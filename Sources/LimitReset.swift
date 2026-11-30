// LimitReset: "Use a week reset…" in the menu bar menu (MenuUsage.swift) opens Claude Code's own `/limit-reset weekly` in
// a Terminal window, on the profile's folder. Claude Code says what is left and asks before it uses one; cl_quick shows
// no count, claims nothing itself and never retries. It is the way Add an account… / Switch… open Claude Code's sign-in:
// cl_kit's script helpers (SignInScript.write, .q, AuthFolder, AuthTools.system.openTerminal: `open -a Terminal`), the
// profile's folder as CLAUDE_CONFIG_DIR (unset for the default one), a small script that removes itself as it starts. No
// AppleScript, no keystrokes posted, no other way of launching Terminal; nothing is read from the Keychain and no token is
// seen. (cl_kit's ClaudeSignIn itself runs `claude auth login` and follows the folder for the account: neither is wanted
// here, so only its pieces are used.)
//
// Why `weekly` and not a bare `/limit-reset`: Claude Code 2.1.326 takes the argument only while its reset feature is on
// (`[fable|full|5-hour|weekly]`); `weekly` goes straight to that reset's own question ("Use a weekly reset?", Yes / No),
// where a bare `/limit-reset` lists every reset or, with the older 5-hour one on, can use it without a question. With the
// feature off Claude Code ignores the argument (see README ▸ The menu bar menu). The initial prompt of an interactive
// `claude "…"` is submitted as if typed, so the command runs.
//
// The gate (QCResetGate): the item shows only where that profile's Claude Code has the new reset feature on, as the
// profile's own config file records it (see QCResetGate).

import AppKit
import ClaudeAuth
import Runs

/// Whether a profile's Claude Code offers the resets: Claude Code 2.1.326's `/limit-reset` takes `weekly` and asks before
/// it uses one only while the feature `tengu_cedar_ember` is on (`F_e()`: the feature's value is an object whose `enabled`
/// is the boolean true). The older `tengu_nifty_lemur` feature runs `/limit-reset` as a 5-hour reset with no question, so
/// it never counts here, and is never read.
///
/// Claude Code keeps what it last fetched in the config file it records the account in (the folder's .claude.json; the
/// home folder's for the default folder: `ClaudeFolder.json`), as `cachedGrowthBookFeatures`, or, in a file that has no
/// such object, `cachedFeatureFlags` (its reader is `cachedGrowthBookFeatures ?? cachedFeatureFlags`, the whole object,
/// not key by key). Only `tengu_cedar_ember.enabled` is taken from the file; nothing else is kept, and no token or
/// Keychain item is involved. A file that is missing, isn't a plain file, can't be read or parsed, or says anything but
/// `enabled: true` means no. The answer is kept per file while its modification time, size and inode stand.
enum QCResetGate {
    static let feature = "tengu_cedar_ember"

    /// Whether a profile's Claude Code has the resets on (a seam: the checks and the picture put their own here).
    static var isOn: (Profile) -> Bool = { enabled(inFile: ClaudeFolder.json($0.path)) }

    private struct Stamp: Equatable { var sec: Int, nsec: Int, size: Int64, ino: UInt64 }
    private static var kept: [String: (stamp: Stamp, on: Bool)] = [:]

    /// The answer for one config file, read again only when the file changed since the last look.
    static func enabled(inFile path: String) -> Bool {
        var st = stat()
        guard stat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { kept[path] = nil; return false }
        let stamp = Stamp(sec: Int(st.st_mtimespec.tv_sec), nsec: Int(st.st_mtimespec.tv_nsec), size: Int64(st.st_size), ino: UInt64(st.st_ino))
        if let k = kept[path], k.stamp == stamp { return k.on }
        let on = read(path, size: stamp.size)
        kept[path] = (stamp, on)
        return on
    }

    private static func read(_ path: String, size: Int64) -> Bool {
        guard size <= Int64(RecordFile.max), let data = FileManager.default.contents(atPath: path) else { return false }
        return enabled(inJSON: data)
    }

    /// The feature's answer in a config file's bytes: the object Claude Code reads its features from is
    /// `cachedGrowthBookFeatures` when that is there (not null), else `cachedFeatureFlags`; the feature's value is an
    /// object, and `enabled` in it the boolean true (not 1, not "true").
    static func enabled(inJSON data: Data) -> Bool {
        guard let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        let features = [top["cachedGrowthBookFeatures"], top["cachedFeatureFlags"]].compactMap { $0 }.first { !($0 is NSNull) }
        guard let value = (features as? [String: Any])?[feature] as? [String: Any], let on = value["enabled"] as? NSNumber else { return false }
        return CFGetTypeID(on) == CFBooleanGetTypeID() && on.boolValue
    }
}

enum QCLimitReset {
    /// The command Claude Code is started with as its first prompt.
    static let command = "/limit-reset weekly"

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

    /// The script, line by line: the default folder runs with CLAUDE_CONFIG_DIR unset, any other with it set, a key or another
    /// provider from the login shell's own settings is unset first (as the sign-in's script does); its first line removes
    /// the script's own file (zsh keeps reading the file it opened). `shown`: the folder as the window's first line names it.
    static func scriptLines(claude: String, folder: AuthFolder, shown: String) -> [String] {
        let q = SignInScript.q
        return ["#!/bin/zsh -l",
                "rm -f -- \"$0\"",
                "clear",
                "unset " + AuthFolder.providerVariables.joined(separator: " "),
                folder.isDefault ? "unset CLAUDE_CONFIG_DIR" : "export CLAUDE_CONFIG_DIR=\(q(folder.path))",
                // print -r: zsh's echo would take a backslash in a path for an escape
                "print -r -- \(q("Claude Code for \(shown): \(command)"))",
                "\(q(claude)) \(q(command))"]
    }

    /// Opens Claude Code's `/limit-reset weekly` in Terminal on the profile's folder. Looks for `claude` off the main thread,
    /// writes the script (owner only) and hands it to Terminal. A folder that isn't there as a plain folder, no `claude`, or a
    /// Terminal that wouldn't open it is said plainly; nothing is started then.
    static func open(_ p: Profile) {
        let folder = AuthFolder(path: expand(p.folder), isDefault: ClaudeFolder.isDefault(p.folder))
        let shown = tilde(folder.path)
        DispatchQueue.global(qos: .userInitiated).async {
            let failure: String? = {
                guard AuthTools.system.mayLaunch("limit-reset", folder) else { return "\(shown) isn't there as a plain folder." }
                guard let claude = findClaude() else { return ClaudeInstall.missing + "." }
                let script = work.appendingPathComponent("limit-reset-\(UUID().uuidString).command")
                guard (try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)) != nil,
                      SignInScript.write(Data((scriptLines(claude: claude, folder: folder, shown: shown).joined(separator: "\n") + "\n").utf8), to: script)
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
