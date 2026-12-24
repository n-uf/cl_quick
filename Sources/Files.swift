// Files: where cl_quick keeps things, and Remove cl_quick data….
//
//   ~/Library/Application Support/cl_quick/   profiles.json, settings.json, levels.json, models.json, updates.json, api-spend.json,
//                                             panel.json (where the chat's panel stands on each display), work/<profile id>/,
//                                             readings/v2/… (SharedUsage.swift: what cl_quick measured, opaque keys and numbers for cl_audit to read; written by agent-usage's library)
//
// Quick chats are incognito: Claude Code runs with --no-session-persistence, so a chat writes nothing. Chats saved by
// earlier versions are Claude Code sessions in the profile's folder under projects/<the work folder, each
// non-ASCII-alphanumeric UTF-16 unit a "-">/ (deleted after 30 days by default); they are only looked for and removed here.
//
// Outside it: the login item (Open at login), the profiles' API keys (cl_quick's own Keychain entry), "Waiting on you" in Claude
// Code's settings (most of its entries stay there while it is off), and any folder Sign in another account… made (a Claude Code folder, which
// Remove leaves). Remove (DataRemoval) stops what runs, takes those out, moves any old chats and the folder above to the Trash and
// says what stayed; your Claude Code folders and their other sessions stay, and so does all that is cl_audit's.

import AppKit
import Darwin
import SafeFS
import ServiceManagement

enum Files {
    static var folder: URL {
        URL(fileURLWithPath: expand("~/Library/Application Support/cl_quick"))
    }
    static var profiles: URL { folder.appendingPathComponent("profiles.json") }
    static var settings: URL { folder.appendingPathComponent("settings.json") }
    static var levels: URL { folder.appendingPathComponent("levels.json") }
    /// Where the user put the chat's panel, for each display (PanelFrames.swift).
    static var panel: URL { folder.appendingPathComponent("panel.json") }
    /// When the update check last asked, and the newest release it saw (Updates.swift).
    static var updates: URL { folder.appendingPathComponent("updates.json") }
    /// Each profile's account's models, as Claude Code last listed them (ModelCatalog).
    static var models: URL { folder.appendingPathComponent("models.json") }
    /// What each profile's API key has cost through cl_quick, by month, and whether it has been seen to work. Amounts and a
    /// word only: the key itself is in the Keychain (APIKeyStore.swift), never in a file.
    static var apiSpend: URL { folder.appendingPathComponent("api-spend.json") }
    static var work: URL { folder.appendingPathComponent("work") }

    static func read<T: Decodable>(_ type: T.Type, _ url: URL) -> T? {
        // (a plain file of this user's, whole or not at all: never through a link, never waiting on a pipe)
        guard let folder = try? Folder(url.deletingLastPathComponent().path, followingLink: true),
              let d = try? folder.read(url.lastPathComponent, max: 16 << 20) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(type, from: d)
    }

    /// True while nothing may be written: in the checks, in cl_quick_render's pictures, and once Remove cl_quick data… has begun.
    static var readOnly = false

    /// Whole or not at all, on the main thread, the instructions at every key typed: so not SafeFS's `replace`, which waits until the drive
    /// itself has it (8 ms measured, against 0.14).
    @discardableResult
    static func write<T: Encodable>(_ value: T, _ url: URL) -> Bool {
        guard !readOnly else { return false }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]; enc.dateEncodingStrategy = .iso8601
            try enc.encode(value).write(to: url, options: .atomic)
            return true
        } catch { return false }
    }

    /// The folder earlier versions' quick chats were kept in by Claude Code (this version writes none).
    static func chatsFolder(_ p: Profile) -> URL {
        URL(fileURLWithPath: p.path).appendingPathComponent("projects")
            .appendingPathComponent(QuickChatCommand.projectKey(p.workFolder))
    }

    /// One profile's old chats, saved by earlier versions: how many and how big.
    static func chats(_ p: Profile) -> (count: Int, bytes: Int64) {
        let dir = chatsFolder(p)
        var count = 0, bytes: Int64 = 0
        if let walk = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) {
            for case let f as URL in walk {
                guard let v = try? f.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true else { continue }
                bytes += Int64(v.fileSize ?? 0)
                if f.pathExtension == "jsonl", f.deletingLastPathComponent().standardizedFileURL == dir.standardizedFileURL { count += 1 }
            }
        }
        return (count, bytes)
    }

    static func ownBytes() -> Int64 { DiskSize.measure([folder.path])?.logical ?? 0 }

    /// The profile's old quick chats as a folder that may go to the Trash: only one whose name is exactly cl_quick's own, directly in
    /// the profile's projects/.
    static func removableChats(_ p: Profile) -> URL? {
        let dir = chatsFolder(p)
        let projects = URL(fileURLWithPath: p.path).appendingPathComponent("projects").standardizedFileURL
        guard dir.lastPathComponent.hasPrefix(QuickChatCommand.projectKey(work.path) + "-"),
              dir.deletingLastPathComponent().standardizedFileURL == projects else { return nil }
        return dir
    }

    static func size(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }

    /// Shows the folder in Finder, or the nearest one above it that exists.
    static func reveal(_ url: URL) {
        var u = url
        while !FileManager.default.fileExists(atPath: u.path), u.path != "/" { u = u.deletingLastPathComponent() }
        NSWorkspace.shared.open(u)
    }
}

/// Remove cl_quick data…, one item after the other, each with its own outcome; `run` again tries only what stayed. What writes stops
/// first, the entries outside cl_quick's folder go next (the ones in Claude Code's settings, the login item, the API keys), then the
/// old chats and the folder itself, with the readings it shares (readings/v2/), to the Trash. Claude Code's folders with their
/// sign-ins and sessions, and everything of cl_audit's, are never touched. (Not AppLifecycle's DataRemoval: that one waits for the writers
/// before its first step, and here the first step is what ends them; nor does it try again what stayed.)
final class DataRemoval {
    enum Item: Equatable {
        /// Reading in the background, the chat, and every `claude` under way.
        case reads
        /// "Waiting on you" in Claude Code's settings for a profile.
        case waiting(Profile)
        case login
        /// The profile's API key in cl_quick's own Keychain entry (deleted, not moved: there is no Trash for one).
        case key(Profile)
        case chats(Profile)
        case folder
    }

    /// What each step does (the app's: `DataRemoval.app`; the checks give their own).
    struct Parts {
        /// Starts nothing more, ends what runs, and says (main thread) whether all of it has ended.
        var stop: (@escaping (Bool) -> Void) -> Void
        /// Takes every entry of cl_quick's own out of the profile's Claude Code settings, whether Waiting on you is on or off.
        var removeWaiting: (Profile, @escaping (Bool) -> Void) -> Void
        var turnOffLogin: () -> Bool
        var removeKey: (Profile) -> Bool
        /// From here on nothing is written into the folder.
        var closeFolder: () -> Void
        var trash: (URL) throws -> Void
    }

    private(set) var left: [Item]
    private let parts: Parts

    /// `folders`: Claude Code folders that are no profile (any more), where Waiting on you's entries may still be.
    init(_ profiles: [Profile], folders: [Profile] = [], _ parts: Parts) {
        self.parts = parts
        left = [.reads] + (profiles + folders).map(Item.waiting) + [.login] + profiles.map(Item.key) + profiles.map(Item.chats) + [.folder]
    }

    /// What the alert before it says. cl_audit is named only when it has been on this Mac (its folder is there).
    static func question(oldChats n: Int, keys: Bool, auditFolder: String = expand("~/Library/Application Support/usage-n-uf")) -> String {
        let old = n == 0 ? "" : "\(n == 1 ? "1 old quick chat" : "\(n) old quick chats") saved by earlier versions and "
        let stays = FileManager.default.fileExists(atPath: auditFolder) ? "cl_audit, your" : "Your"
        return "This moves \(old)cl_quick's profiles, settings (your custom instructions too), usage readings and work folders to the Trash. Waiting on you and Open at login turn off, and cl_quick quits. \(stays) Claude Code folders, their sign-ins and their other sessions stay; you can bring these back from the Trash."
            + (keys ? " API keys added here are deleted from the Keychain, not moved, so they can't be brought back." : "")
    }

    /// What stayed, in plain words.
    var words: [String] {
        left.map { i in
            switch i {
            case .reads: return "Claude Code is still answering cl_quick."
            case .waiting(let p): return "\(p.name): Waiting on you is still in Claude Code's settings."
            case .login: return "Open at login is still on (System Settings ▸ General ▸ Login Items)."
            case .key(let p): return APIKeyWords.couldNotRemove(profile: p.name)
            case .chats(let p): return Files.removableChats(p).map { tilde($0.path) } ?? p.name
            case .folder: return tilde(Files.folder.path)
            }
        }
    }

    /// Does what is left, in order; `done` on the main thread.
    func run(done: @escaping () -> Void) { step(left[...], stayed: [], done) }

    private func step(_ rest: ArraySlice<Item>, stayed: [Item], _ done: @escaping () -> Void) {
        guard let item = rest.first else { left = stayed; done(); return }
        let next = { (ok: Bool) in self.step(rest.dropFirst(), stayed: ok ? stayed : stayed + [item], done) }
        switch item {
        case .reads: parts.stop(next)
        case .waiting(let p): parts.removeWaiting(p, next)
        case .login: next(parts.turnOffLogin())
        case .key(let p): next(parts.removeKey(p))
        case .chats(let p): next(Files.removableChats(p).map(trash) ?? true)
        case .folder:
            // last, and not while something may still write into it (it would be back) or Claude Code's settings name a helper in it
            let needed = stayed.contains { i in if case .waiting = i { return true }; return i == .reads }
            guard !needed else { next(false); return }
            parts.closeFolder()
            next(trash(Files.folder))
        }
    }

    /// Gone, or never there.
    private func trash(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        do { try parts.trash(url); return true } catch { return false }
    }

    /// The running app's.
    static func app(_ store: ProfileStore) -> DataRemoval {
        DataRemoval(store.profiles, folders: otherFolders(than: store.profiles), Parts(
            stop: { stop(done: $0) },
            removeWaiting: { removeWaiting($0, done: $1) },
            turnOffLogin: {
                guard SMAppService.mainApp.status == .enabled else { return true }
                try? SMAppService.mainApp.unregister()
                return SMAppService.mainApp.status != .enabled
            },
            removeKey: { APIKeys.shared.remove(profile: $0.id) },
            closeFolder: { WaitingModel.shared.stop(); Files.readOnly = true },
            trash: { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }))
    }

    /// The running app's `stop`: reading, the chat, a sign-in under way (its login and its window too, as at quit) and every `claude`.
    /// Main thread.
    static func stop(refresher: QCMenuUsageRefresher = .shared, exchange: SharedUsage = .shared,
                     closeChat: () -> Void = { QuickChat.shared.closeForRemoval() }, done: @escaping (Bool) -> Void) {
        QCBackgroundReader.shared.stop()
        AppUpdates.shared.stop()
        refresher.stop()
        exchange.close()
        closeChat()
        AccountSwitcher.shared.stopForQuit()
        DispatchQueue.global(qos: .userInitiated).async {
            let ended = OwnChildren.end(within: 8) { exchange.settle($0) && refresher.asking.wait(timeout: .now() + $0) == .success }
            DispatchQueue.main.async { done(ended) }
        }
    }

    /// The running app's `removeWaiting`; `done` on the main thread.
    static func removeWaiting(_ p: Profile, model: WaitingModel = .shared, done: @escaping (Bool) -> Void) {
        model.removeForUninstall(WaitingProfile(p)) { ok in DispatchQueue.main.async { done(ok) } }
    }

    /// The Claude Code folders in the usual places that none of these profiles is on: one taken out of cl_quick keeps Waiting on you's
    /// shared entries, and so may any folder when cl_quick was installed again.
    static func otherFolders(than profiles: [Profile]) -> [Profile] {
        let known = Set(profiles.map { WaitingProfile($0).key })
        return ClaudeFolder.found().map { Profile(id: "folder " + $0, name: $0, folder: $0) }.filter { !known.contains(WaitingProfile($0).key) }
    }
}

/// The programs cl_quick itself started and that still run: `claude`s, asked for limits or answering a chat.
enum OwnChildren {
    static var pids: [pid_t] {
        var buffer = [pid_t](repeating: 0, count: 256)
        let n = proc_listchildpids(getpid(), &buffer, Int32(buffer.count * MemoryLayout<pid_t>.size))
        return n > 0 ? Array(buffer.prefix(Int(n))).filter { $0 > 0 } : []
    }

    /// Asks each to stop, and stops one that hasn't a second and a half later, until none is left and `settled` (given how long it may
    /// wait) says all is quiet, or `seconds` are over: then false. Blocks: not on the main thread.
    static func end(within seconds: TimeInterval, settled: (TimeInterval) -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        var asked: [pid_t: Date] = [:]
        repeat {
            // (listed again each time: one that ended is no child any more, and its number may be another program's)
            for pid in pids {
                if let t = asked[pid] { if Date().timeIntervalSince(t) > 1.5 { kill(pid, SIGKILL) } }
                else { asked[pid] = Date(); kill(pid, SIGTERM) }
            }
            // (the children are looked at last: what was under way may have started one until it settled)
            if settled(0.2) {
                if pids.isEmpty { return true }
                usleep(50_000)
            }
        } while Date() < deadline
        return false
    }
}

extension AppUpdates {
    /// The app's one update check: this version (the bundle's YY.M.R), Settings ▸ General ▸ App ▸ Updates, updates.json.
    static let shared = AppUpdates(current: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0",
                                   file: Files.updates, isOn: QuickChat.shared.settings.checkForUpdates)
}
