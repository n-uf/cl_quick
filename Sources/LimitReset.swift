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
/// it never counts as a reason to show the item, and while it is on in the same cache the item is hidden (should the
/// cedar_ember cache ever flip, `/limit-reset weekly` would fall into that silent claim).
///
/// Claude Code keeps what it last fetched in the config file it records the account in (the folder's .claude.json; the
/// home folder's for the default folder: `ClaudeFolder.json`), as `cachedGrowthBookFeatures` (stamped by
/// `cachedGrowthBookFeaturesAt`), or, in a file that has no such object, `cachedFeatureFlags` (stamped by
/// `cachedFeatureFlagsAt`): its reader is `cachedGrowthBookFeatures ?? cachedFeatureFlags`, the whole object, not key by
/// key. The stamps are `Date.now()` at the fetch: milliseconds since 1970. Only those named keys are taken from the file
/// (`tengu_cedar_ember.enabled`, `tengu_nifty_lemur.enabled`, the stamp of the object chosen); nothing else is kept, and no
/// token or Keychain item is involved. The item shows only when cedar_ember is the boolean true, nifty_lemur is not, and
/// the stamp is there and under 24 hours old (a cache Claude Code stopped refreshing says nothing). A file that is missing,
/// isn't a plain file, can't be read or parsed means no. What is read is kept per file while its modification time, size
/// and inode stand.
enum QCResetGate {
    static let feature = "tengu_cedar_ember", oldFeature = "tengu_nifty_lemur"
    /// How old the cache's stamp may be.
    static let maxAge: TimeInterval = 24 * 3600

    /// What a config file says about the two features.
    struct Facts: Equatable {
        var cedar = false, lemur = false
        /// The stamp of the object the features were read from, in milliseconds since 1970; nil: none.
        var stampMs: Double?
        /// On: cedar_ember, no nifty_lemur, a stamp that is not older than 24 hours, not more than 5 minutes ahead of the clock
        /// (a stamp from the future says nothing), and, when `notBefore` is given (cl_quick signed the folder in to another
        /// account at that time), newer than it: the cache then is the account's from before.
        func on(now: Date, notBefore: Date? = nil) -> Bool {
            guard cedar, !lemur, let ms = stampMs else { return false }
            let age = now.timeIntervalSince1970 - ms / 1000
            if let notBefore, ms / 1000 <= notBefore.timeIntervalSince1970 { return false }
            return age <= QCResetGate.maxAge && age >= -QCResetGate.maxAhead
        }
    }
    /// How far ahead of the clock a stamp may be.
    static let maxAhead: TimeInterval = 5 * 60

    /// Whether a profile's Claude Code has the resets on (a seam: the checks and the picture put their own here).
    static var isOn: (Profile) -> Bool = { enabled(inFile: ClaudeFolder.json($0.path), notBefore: switchedAt[ClaudeFolder.json($0.path)]) }

    /// When cl_quick last signed each config file's folder in to an account (by the file's path), kept in memory: the cache
    /// of features in the file is the account's from before until Claude Code fetches again (a newer stamp). Lost at relaunch,
    /// when the item follows the cache's own age.
    private(set) static var switchedAt: [String: Date] = [:]
    /// A sign-in on this folder landed (a switch, a sign-in again, a wrong account, an unconfirmed one).
    static func noteSwitch(folder: String, at: Date = Date()) { switchedAt[ClaudeFolder.json(folder)] = at }
    /// (the checks)
    static func forgetSwitches() { switchedAt = [:] }

    private struct Stamp: Equatable { var sec: Int, nsec: Int, size: Int64, ino: UInt64 }
    private static var kept: [String: (stamp: Stamp, facts: Facts)] = [:]

    /// The answer for one config file, read again only when the file changed since the last look.
    static func enabled(inFile path: String, now: Date = Date(), notBefore: Date? = nil) -> Bool {
        look(path)?.on(now: now, notBefore: notBefore) ?? false
    }

    /// The file's facts: opened without blocking and without following a link at its end (a link on the way is resolved
    /// first, as a dotfiles setup may have one), a regular file only, at most RecordFile.max bytes.
    static func look(_ path: String) -> Facts? {
        let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        let fd = open(real, O_RDONLY | O_NONBLOCK | O_NOFOLLOW)
        guard fd >= 0 else { kept[path] = nil; return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_size <= off_t(RecordFile.max) else { kept[path] = nil; return nil }
        let stamp = Stamp(sec: Int(st.st_mtimespec.tv_sec), nsec: Int(st.st_mtimespec.tv_nsec), size: Int64(st.st_size), ino: UInt64(st.st_ino))
        if let k = kept[path], k.stamp == stamp { return k.facts }
        guard let data = try? handle.read(upToCount: RecordFile.max + 1), data.count <= RecordFile.max else { kept[path] = nil; return nil }
        let parsed = facts(inJSON: data)
        kept[path] = parsed.map { (stamp, $0) }
        return parsed
    }

    /// The two features and the stamp in a config file's bytes: the object Claude Code reads its features from is
    /// `cachedGrowthBookFeatures` when that is there (not null), else `cachedFeatureFlags`; a feature's value is an object,
    /// and `enabled` in it the boolean true (not 1, not "true"); the stamp is the number beside the object chosen.
    static func facts(inJSON data: Data) -> Facts? {
        guard let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let (features, stampKey): (Any?, String) = {
            if let g = top["cachedGrowthBookFeatures"], !(g is NSNull) { return (g, "cachedGrowthBookFeaturesAt") }
            return (top["cachedFeatureFlags"], "cachedFeatureFlagsAt")
        }()
        func isOn(_ name: String) -> Bool {
            guard let v = (features as? [String: Any])?[name] as? [String: Any], let on = v["enabled"] as? NSNumber else { return false }
            return CFGetTypeID(on) == CFBooleanGetTypeID() && on.boolValue
        }
        var f = Facts(cedar: isOn(feature), lemur: isOn(oldFeature))
        if let n = top[stampKey] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { f.stampMs = n.doubleValue }
        return f
    }

    /// The same, for a file's bytes alone.
    static func enabled(inJSON data: Data, now: Date = Date()) -> Bool { facts(inJSON: data)?.on(now: now) ?? false }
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
    /// writes the script (owner only) and hands it to Terminal. A folder that isn't there as a plain folder, no `claude`, or a
    /// Terminal that wouldn't open it is said plainly; nothing is started then.
    static func open(_ p: Profile) {
        let folder = AuthFolder(path: expand(p.folder), isDefault: ClaudeFolder.isDefault(p.folder))
        let shown = tilde(folder.path)
        DispatchQueue.global(qos: .userInitiated).async {
            sweep()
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
