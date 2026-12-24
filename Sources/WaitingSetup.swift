// Waiting on you, turning it on and off for a profile's Claude Code folder, through the kit's APIs only (ClaudeAuth: Waiting and
// Waiting.Ask), each with a backup of the settings file as it was:
//
//   on   the kit's shared Waiting entries (a session waits, finishes or fails) with cl_quick's own helper and log, and the one
//        Ask entry (a permission, or a session's question, asked from cl_quick's buttons), then the listener starts (and asks for
//        questions: the entry itself is the same one, so a profile turned on before questions existed needs only the helper's
//        file brought up to date, `upgradeHelper`). Refused (nothing written) below
//        Claude Code 2.1.326, with Claude Code's settings set to run no add-ons, or when the settings file can't be changed safely.
//   off  the Ask entry, and only it by default (`removesSharedOnOff`): the shared entries name cl_quick's own helper, they only
//        write a small log and cost nothing, and whoever else uses them (cl_audit has its own helper and log) is untouched.
//        The kit removes exactly the entries naming one helper, so removing cl_quick's own shared entries too is one switch.
//   gone Remove cl_quick data… takes out both kinds, on or off (`removeForUninstall`): the helpers they run go with cl_quick's folder.
//
// Everything cl_quick writes for this is in its own folder, ~/Library/Application Support/cl_quick/waiting/: the two helpers
// (small scripts Claude Code runs), each profile's log and ask folder, and the backups. Nothing in a request is kept there once
// it ends (a request file lives while it waits, owner only, in the ask folder: the kit's channel). The words for the person are
// plain: no "hook", no file names, no JSON.

import ClaudeAuth
import ClaudeHooks
import Foundation

/// Where the pieces for a Claude Code folder live. Everything is keyed by the folder's real path (links resolved), not by a profile:
/// two profiles on one folder share one log, one ask folder, one listener and one pair of entries.
struct WaitingPaths: Equatable {
    var root: URL

    /// The key of a Claude Code folder: its last name and eight hex digits of the SHA-256 of its resolved path.
    static func key(folder: String) -> String {
        let real = WaitingTranscript.resolved(folder)
        let name = safe((real as NSString).lastPathComponent)
        return name + "-" + String(Waiting.Ask.Request.sha256(Data(real.utf8)).prefix(8))
    }

    /// The profiles that have it on (ids, one per line): which of the profiles sharing a folder asked for it.
    var onFile: URL { root.appendingPathComponent("profiles-on.txt") }

    /// A name as a file name (letters, digits, dashes, dots and underscores; anything else becomes "-").
    static func safe(_ id: String) -> String {
        let s = String(id.unicodeScalars.map { ($0.isASCII && (CharacterSet.alphanumerics.contains($0) || "-_.".unicodeScalars.contains($0))) ? Character($0) : "-" })
        return s.isEmpty || s.hasPrefix(".") ? "p" + s : s
    }
    var helper: String { root.appendingPathComponent("waiting-helper").path }
    var askHelper: String { root.appendingPathComponent("ask-helper").path }
    func log(_ id: String) -> String { root.appendingPathComponent(Self.safe(id)).appendingPathComponent("waiting.log").path }
    func ask(_ id: String) -> String { root.appendingPathComponent(Self.safe(id)).appendingPathComponent("ask").path }
    var backups: URL { root.appendingPathComponent("backups") }
    func backup(_ id: String, _ what: String, at d: Date) -> URL {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss"
        return backups.appendingPathComponent("\(Self.safe(id))-\(what)-\(f.string(from: d)).json")
    }

    /// How many backups of each kind are kept per folder.
    static let keepBackups = 3

    /// Keeps the newest `keepBackups` backups of each kind of a folder and removes the older ones (the names sort by their time).
    func pruneBackups(_ id: String) {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: backups.path)) ?? []
        for what in ["on-shared", "on-ask", "off-ask", "off-shared", "undo", "cap-ask"] {
            let prefix = "\(Self.safe(id))-\(what)-"
            let mine = names.filter { $0.hasPrefix(prefix) && $0.hasSuffix(".json") }.sorted()
            for old in mine.dropLast(Self.keepBackups) { try? fm.removeItem(at: backups.appendingPathComponent(old)) }
        }
    }
}

enum WaitingSetup {
    /// Turning it off also takes out cl_quick's own shared entries (the brief: only the Ask entry; the kit's rule would allow both).
    static let removesSharedOnOff = false

    /// How long the helper waits for an answer: no deadline at all (cl_kit v26.12.1's cap 0). A row lives exactly as long as Claude
    /// Code's own dialog: the helper ends only on the real signals (cl_quick's heartbeat gone stale or its process gone, the session
    /// gone, answered in the terminal, Claude Code's SIGTERM for a No or Esc), with the kit's last-resort limit (the helper 3585 s,
    /// the entry's timeout 3600 s, the listener's `Request.staleAfter`) so nothing waits forever. The kit's default
    /// (`Waiting.Ask.defaultCap`, 120 s) and the 540 s cl_quick wrote before are what older entries hold (`earlierCaps`); they are
    /// rewritten once by `upgradeCap`.
    static let askCap = Waiting.Ask.noDeadline

    /// `askCap` for the log: "no deadline" or "cap N s".
    static var askCapWords: String { askCap == Waiting.Ask.noDeadline ? "no deadline" : "cap \(askCap) s" }

    enum State: Equatable {
        case off
        case on
        /// Some of it is there (an entry gone, the app moved): turning it on again makes it whole.
        case partial
    }

    enum Failure: Error, Equatable {
        case hooksOff(String)
        case claudeTooOld(String)
        case claudeNotFound
        case settings(String)
        case files
        var words: String {
            switch self {
            case .hooksOff(let w): return w
            case .claudeTooOld(let w): return w
            case .claudeNotFound: return "Claude Code wasn't found on this Mac, so it can't be set up."
            case .settings(let w): return w
            case .files: return "cl_quick couldn't make its own folder for this."
            }
        }
    }

    // MARK: looking

    /// What the folder's settings hold now: both parts as cl_quick would add them, or the Ask entry only, or neither.
    static func state(folder: AuthFolder, paths: WaitingPaths, profile id: String, app: String?) -> State {
        let shared = Waiting.installed(helper: paths.helper, log: paths.log(id), app: app, folder: folder)
        // an entry with the older cap still counts as on (the app rewrites it to the new cap, `upgradeCap`); never off for that
        let ask = Waiting.Ask.installed(helper: paths.askHelper, ask: paths.ask(id), cap: askCap, folder: folder) || legacyCap(folder: folder, paths: paths, profile: id)
        if shared && ask { return .on }
        return Waiting.Ask.isInstalled(folder: folder) || shared ? .partial : .off
    }

    /// The caps cl_quick's Ask entry has had (the kit's default 120, the first long one 540; the kit clamped what it wrote to 540, so no
    /// other number was ever written): an entry exactly as cl_quick writes it but with one of these, and not `askCap`, is out of date.
    /// Whenever `askCap` changes again, whatever it was before goes in here. Each one is matched strictly (the kit's `installed` compares
    /// the command's cap digits and the timeout exactly), so an entry with cap 0 is never taken for an older one, and the rewrite doesn't loop.
    static let earlierCaps: [Int] = [Waiting.Ask.defaultCap, 540]

    /// The ask helper script as the kit writes it, put there only when it differs (or isn't owner-only and runnable): a helper that is
    /// already the current one is left alone, so a running helper's file isn't replaced for nothing.
    static func ensureAskHelper(_ path: String) -> Bool {
        askHelperIsCurrent(path) || Waiting.Ask.writeHelper(to: URL(fileURLWithPath: path))
    }

    /// The helper on disk is exactly the one the vendored kit writes (a plain, owner-only, runnable file with its text).
    static func askHelperIsCurrent(_ path: String) -> Bool {
        // (looked at without following a link first: a link, or a file with another name too, is never "current"; the kit's writeHelper then
        // replaces it by renaming a new file over the path, never writing through it)
        var st = stat()
        guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_uid == geteuid(), st.st_nlink == 1, (st.st_mode & 0o777) == 0o700 else { return false }
        return FileManager.default.contents(atPath: path) == Data(Waiting.Ask.helperScript.utf8)
    }

    /// An ask helper written by an older cl_quick (before the kit's helper could ask a question) is rewritten to the current one, the same way
    /// the cap upgrade does it: the kit's own `writeHelper`, atomic, so a helper already running keeps its file and the next one reads the new
    /// text. The entry in Claude Code's settings names the helper by path and is not touched; nothing else is. `true`: it was rewritten.
    /// Only for a folder that has it on, so a profile that never allowed anything gets no file.
    static func upgradeHelper(paths: WaitingPaths) -> Result<Bool, Failure> {
        guard !askHelperIsCurrent(paths.askHelper) else { return .success(false) }
        guard Waiting.Ask.writeHelper(to: URL(fileURLWithPath: paths.askHelper)) else { return .failure(.files) }
        return .success(true)
    }

    /// The Ask entry is there exactly as cl_quick writes it, but with a cap other than `askCap`: it is out of date and gets rewritten.
    static func legacyCap(folder: AuthFolder, paths: WaitingPaths, profile id: String) -> Bool {
        guard !Waiting.Ask.installed(helper: paths.askHelper, ask: paths.ask(id), cap: askCap, folder: folder) else { return false }
        return earlierCaps.contains { $0 != askCap && Waiting.Ask.installed(helper: paths.askHelper, ask: paths.ask(id), cap: $0, folder: folder) }
    }

    /// An entry with an older cap is rewritten with the current one: the helper script first (the kit's own `writeHelper`, so a helper
    /// that knows the new cap is what runs), then the one Ask entry replaced (a backup of the settings first, in cl_quick's folder). Only
    /// when it is there with an older cap, so nothing else is ever touched. Blocking (Claude Code's
    /// version is asked): off the main thread. A running session keeps the hook it started with until it is restarted.
    static func upgradeCap(folder: AuthFolder, paths: WaitingPaths, profile id: String, claude: String?,
                           base: [String: String] = ProcessInfo.processInfo.environment, now: Date = Date(),
                           version: ((String) -> String?)? = nil, managed: Waiting.Managed = .mac) -> Result<Bool, Failure> {
        guard legacyCap(folder: folder, paths: paths, profile: id) else { return .success(false) }
        // an administrator's "no add-ons" policy holds for this too: nothing is written
        if let off = Waiting.hooksOff(folder: folder, managed: managed) { return .failure(.hooksOff(words(off))) }
        guard let claude else { return .failure(.claudeNotFound) }
        let v = version?(claude) ?? Waiting.claudeVersion(claude: claude, folder: folder, base: base)
        guard Waiting.versionOK(v) else { return .failure(.claudeTooOld(Waiting.Refusal.claudeTooOld(found: v, minimum: Waiting.minimumClaude).reason)) }
        // the version question takes a while: the person may have turned it off meanwhile, and Off must stay off
        guard legacyCap(folder: folder, paths: paths, profile: id) else { return .success(false) }
        // …and so may the policy (the same refusal, nothing written)
        if let off = Waiting.hooksOff(folder: folder, managed: managed) { return .failure(.hooksOff(words(off))) }
        try? FileManager.default.createDirectory(at: paths.backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { paths.pruneBackups(id) }
        guard ensureAskHelper(paths.askHelper) else { return .failure(.files) }
        do {
            try Waiting.Ask.install(helper: paths.askHelper, ask: paths.ask(id), cap: askCap, folder: folder,
                                    backup: paths.backup(id, "cap-ask", at: now), claudeVersion: v)
        } catch { return .failure(.settings(settingsWords(error))) }
        return .success(true)
    }

    // MARK: on

    /// Turns it on: the helpers written, the entries added (a backup of the settings each time, kept in cl_quick's own folder),
    /// the pending-marks folder made. Blocking (Claude Code's version is asked of its own `claude`): off the main thread.
    /// `claude`: the `claude` to ask for its version. `now`: for the backups' names.
    static func turnOn(folder: AuthFolder, paths: WaitingPaths, profile id: String, app: String?, claude: String?,
                       base: [String: String] = ProcessInfo.processInfo.environment, now: Date = Date(),
                       version: ((String) -> String?)? = nil, managed: Waiting.Managed = .mac,
                       othersRelyOn: Bool = false) -> Result<Void, Failure> {
        if let off = Waiting.hooksOff(folder: folder, managed: managed) { return .failure(.hooksOff(words(off))) }
        guard let claude else { return .failure(.claudeNotFound) }
        let v = version?(claude) ?? Waiting.claudeVersion(claude: claude, folder: folder, base: base)
        guard Waiting.versionOK(v) else { return .failure(.claudeTooOld(Waiting.Refusal.claudeTooOld(found: v, minimum: Waiting.minimumClaude).reason)) }
        let fm = FileManager.default
        do {
            for dir in [paths.root, paths.backups, URL(fileURLWithPath: paths.ask(id)).deletingLastPathComponent()] {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
        } catch { return .failure(.files) }
        guard Waiting.writeHelper(to: URL(fileURLWithPath: paths.helper)), Waiting.Ask.writeHelper(to: URL(fileURLWithPath: paths.askHelper)) else {
            return .failure(.files)
        }
        let wasShared = Waiting.installed(helper: paths.helper, log: paths.log(id), app: app, folder: folder)
        defer { paths.pruneBackups(id) }
        do {
            try Waiting.install(helper: paths.helper, log: paths.log(id), app: app, folder: folder,
                                backup: paths.backup(id, "on-shared", at: now), claudeVersion: v)
        } catch { return .failure(.settings(settingsWords(error))) }
        do {
            try Waiting.Ask.install(helper: paths.askHelper, ask: paths.ask(id), cap: askCap, folder: folder,
                                    backup: paths.backup(id, "on-ask", at: now), claudeVersion: v)
        } catch {
            // never half on: what this call added is taken out again, but never entries that were there before it, or that another
            // profile on the same folder relies on
            if !wasShared && !othersRelyOn {
                _ = try? Waiting.remove(helper: paths.helper, folder: folder, backup: paths.backup(id, "undo", at: now))
            }
            return .failure(.settings(settingsWords(error)))
        }
        return .success(())
    }

    // MARK: off

    /// Turns it off: the Ask entry taken out (and cl_quick's own shared entries too when `removesSharedOnOff`), a backup first.
    static func turnOff(folder: AuthFolder, paths: WaitingPaths, profile id: String, now: Date = Date()) -> Result<Void, Failure> {
        try? FileManager.default.createDirectory(at: paths.backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { paths.pruneBackups(id) }
        do {
            try Waiting.Ask.remove(folder: folder, backup: paths.backup(id, "off-ask", at: now))
            if removesSharedOnOff {
                try Waiting.remove(helper: paths.helper, folder: folder, backup: paths.backup(id, "off-shared", at: now))
            }
        } catch { return .failure(.settings(settingsWords(error))) }
        return .success(())
    }

    // MARK: for good

    /// Remove cl_quick data…: every entry that runs one of cl_quick's two helpers goes, the Ask one and the shared ones Off leaves, whatever
    /// the switch says (they may be left from before cl_quick was installed again), a backup before each. Someone else's stay: the kit takes
    /// the shared ones out by the helper they name, and the one Ask entry is taken out only while it is cl_quick's (the kit's removal goes
    /// by the mark every app's Ask entry has). With none of cl_quick's there nothing is written, whatever the file is like.
    static func removeForUninstall(folder: AuthFolder, paths: WaitingPaths, profile id: String, now: Date = Date()) -> Result<Void, Failure> {
        let ask = names(paths.askHelper, marked: true, folder: folder), shared = names(paths.helper, marked: false, folder: folder)
        guard ask || shared else { return .success(()) }
        try? FileManager.default.createDirectory(at: paths.backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { paths.pruneBackups(id) }
        do {
            if ask { try Waiting.Ask.remove(folder: folder, backup: paths.backup(id, "off-ask", at: now)) }
            if shared { try Waiting.remove(helper: paths.helper, folder: folder, backup: paths.backup(id, "off-shared", at: now)) }
        } catch { return .failure(.settings(settingsWords(error))) }
        return .success(())
    }

    /// Whether an entry of the folder's settings runs this helper, known by the start of its command as the kit writes it (`marked`: the
    /// Ask entry's). Looked at even where the kit would change nothing (a link, a read-only file); a file that is there but can't be read
    /// or isn't JSON counts as having one when its text names the helper, or can't be seen not to.
    private static func names(_ helper: String, marked: Bool, folder: AuthFolder) -> Bool {
        let path = ClaudeSettings(folder: folder).path
        guard FileManager.default.fileExists(atPath: path) else { return false }
        guard let data = FileManager.default.contents(atPath: path) else { return true }
        guard let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/").contains(helper)
        }
        let start = (marked ? Waiting.Ask.mark + " " : "") + "[ -x \(SignInScript.q(helper)) ]"
        return (all["hooks"] as? [String: Any] ?? [:]).values
            .flatMap { $0 as? [Any] ?? [] }.flatMap { ($0 as? [String: Any])?["hooks"] as? [Any] ?? [] }
            .contains { (($0 as? [String: Any])?["command"] as? String)?.hasPrefix(start) == true }
    }

    // MARK: words

    static func words(_ off: Waiting.HooksOff) -> String {
        switch off {
        case .disabled:
            return "Claude Code is set to run no add-ons for this folder, so it can't tell cl_quick what waits. Turn that off in Claude Code's settings first."
        case .managedOnly:
            return "Your administrator allows only managed add-ons in Claude Code, so this can't be set up here."
        }
    }

    /// A kit refusal in plain words (the kit's own say "settings.json" and JSON; the person is told neither).
    static func settingsWords(_ e: Error) -> String {
        if let r = e as? Waiting.Refusal { return r.reason }
        guard let r = e as? ClaudeSettings.Refusal else { return "Claude Code's settings for this folder couldn't be changed. Nothing was changed." }
        switch r {
        case .noFolder: return "The Claude Code folder isn't there."
        case .link, .hardLink, .notRegular: return "Claude Code's settings file for this folder is a link or shared with another name, so it was left as it is."
        case .notOwned: return "Claude Code's settings for this folder belong to another user, so they were left as they are."
        case .readOnly: return "Claude Code's settings for this folder can't be written. Nothing was changed."
        case .tooLarge, .unreadable, .notJSON, .notObject, .wrongShape, .unsafeEdit:
            return "Claude Code's settings for this folder aren't in a form cl_quick can change safely. Nothing was changed."
        case .changedMeanwhile: return "Claude Code's settings changed while cl_quick was adding to them. Nothing was written; try again."
        case .backupFailed: return "A copy of the settings couldn't be kept first, so nothing was changed."
        case .writeFailed: return "Claude Code's settings for this folder couldn't be written. Nothing was changed."
        }
    }
}
