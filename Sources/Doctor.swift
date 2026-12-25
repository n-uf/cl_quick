// Doctor: cl_quick's look at itself, behind Settings ▸ General ▸ App ▸ Diagnostics…: what it found on this Mac, each with whether it is fine,
// and that as a text that can be sent to someone else. The sheet is quick_ui's (DiagnosticsView.swift), the report's shape and its redaction
// cl_kit's (AppLifecycle's Doctor and Redactor), as in cl_audit.
//
// Every look only reads. It writes no file and changes none, asks no network, and never opens the Keychain or a sign-in's own file:
// of a Claude Code folder it reads the account record (.claude.json) and the settings that say which helpers run. One program is started,
// `claude --version`, as Waiting on you does before it is turned on. So it goes by the plain readers, never by the ones that tidy or note what
// they read (ProfileStore), and an API key is not even mentioned: asking whether there is one would ask the Keychain.
//
// The report names profiles as the person does and never holds an address, an account's id, a key, a path of theirs or a word of a chat. What
// leaves with it goes through the redactor all the same, which also takes the profiles' names out (`redactor`): a name may be anything, an
// address too.

import AddressPrivacy
import AgentUsageExchange
import AppKit
import AppLifecycle
import ClaudeAuth
import ClaudeHooks
import Combine
import Foundation
import ServiceManagement
import UniformTypeIdentifiers
import cl_speech
import quick_ui

/// (`@unchecked`: all of it is values, set once and only read; the profiles' own type just doesn't say so)
struct Diagnostics: @unchecked Sendable {
    /// What lies outside cl_quick's folder and the profiles' own, handed in so that a check can have a Mac of its own. The app's own is made on
    /// the main thread.
    struct Mac: @unchecked Sendable {
        var version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
        var build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
        /// The app this runs in, as Waiting on you's helper is told of it; nil: not a built one.
        var app = WaitingModel.Config().app
        var home = NSHomeDirectory()
        var otherCopies = QCInstances.others()
        var loginItem: @Sendable () -> SMAppService.Status = { SMAppService.mainApp.status }
        /// The shortcut that opens cl_quick: "on", why macOS refused it, or nil while it is off.
        var shortcut = QuickChat.shared.shortcutState
        var looksForUpdates = AppUpdates.shared.isOn, newer = AppUpdates.shared.available.map { "\($0.version)" }
        var screenshots = QCScreenshot.hasAccess()
        /// `claude`: where it is, and what it says of its version (both block).
        var findClaude: @Sendable () -> ClaudeFound? = { ClaudeFinder.find() }
        var claudeVersion: @Sendable (String, AuthFolder) -> String? = { Waiting.claudeVersion(claude: $0, folder: $1, base: ProcessInfo.processInfo.environment) }
        /// The profiles whose last chat Claude refused to sign in, and when each one's numbers were read.
        var refused = Set(ProfileStore.shared.authFailed.keys)
        var measured = Dictionary(ProfileStore.shared.profiles.compactMap { p in ProfileStore.shared.level(of: p)?.at.map { (p.id, $0) } }, uniquingKeysWith: { a, _ in a })
        /// Who shares readings, by the name the report gives them; the first is cl_quick itself.
        var readers: [(name: String, folder: URL)] = Mac.readers()
        var waiting = WaitingModel.Config().paths, managed = Waiting.Managed.mac
        var voice: @MainActor () async -> (choice: QCVoiceInputChoice, here: QCVoiceInputAvailability, microphone: QCMicAccess) = {
            let s = QuickChat.shared.settings
            return (s.voiceInput, await QCVoice.availability(QuickChat.voiceSystem, fixed: s.voiceLanguage), QuickChat.voiceSystem.mic())
        }
        /// Blur addresses is on: an address that is a profile's name isn't shown on the sheet either.
        var hidesAddresses = AddressPrivacy.shared.blur
        var clock: @Sendable () -> Date = { Date() }

        static func readers() -> [(name: String, folder: URL)] {
            Array(zip(["cl_quick", "cl_audit", "agent-usage's command"], [Files.folder] + SharedUsage.peers)).map { ($0.0, $0.1) }
        }
    }

    typealias Found = (Doctor.Status, String)
    let mac: Mac
    /// The profile list as its file has it, nothing tidied; nil: it isn't there or can't be read.
    let profiles: [Profile]?
    private var all: [Profile] { profiles ?? [] }
    /// The ones looked at: a disabled profile is left alone, so nothing about it is found wrong. (The redactor knows them all.)
    private var list: [Profile] { all.enabled }
    /// Why there is none to look at.
    private var none: String { all.isEmpty ? "no profile yet" : "all profiles disabled" }

    /// Reads the profile list: off the main thread.
    init(_ mac: Mac) { self.mac = mac; profiles = Files.read([Profile].self, Files.profiles) }

    static func examine(_ mac: Mac) async -> (report: Doctor.Report, redactor: Redactor) {
        let d = await offMain { Diagnostics(mac) }
        let report = await Doctor.examine(app: "cl_quick", version: mac.version.isEmpty ? "not a built one" : "\(mac.version) (\(mac.build))", d.checks)
        return (report, await offMain { d.redactor })
    }

    /// Blocking work, on a queue for it.
    private static func offMain<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: work()) } }
    }

    /// One look, on a queue for blocking work. Nothing more is looked at, and no program started, once nobody waits for the report.
    private func look(_ section: String, _ name: String, _ body: @escaping @Sendable (Diagnostics) -> Found) -> Doctor.Check {
        Doctor.Check(section, name) { Task.isCancelled ? Self.stopped : await Self.offMain { body(self) } }
    }
    private static let stopped: Found = (.note, "not looked at")

    var checks: [Doctor.Check] {
        let app = "This cl_quick", claude = "Claude Code", profiles = "Profiles", shared = "Shared readings", voice = "Voice"
        return [look(app, "Version") { $0.version }, look(app, "macOS") { _ in (.ok, ProcessInfo.processInfo.operatingSystemVersionString) },
                look(app, "Data folder") { $0.dataFolder }, look(app, "Shortcut") { $0.shortcut }, look(app, "Open at login") { $0.loginItem },
                look(app, "Updates") { $0.updates }, look(app, "Screenshots") { $0.screenshots },
                look(claude, "Program and version") { $0.claude },
                look(profiles, "Profile list") { $0.profileList }, look(profiles, "Claude Code folders") { $0.folders },
                look(profiles, "Sign-ins") { $0.signIns }, look(profiles, "Kept apart") { $0.apart }, look(profiles, "Usage numbers") { $0.numbers },
                look(shared, "Library") { _ in (.ok, "agent-usage \(UsageExchange.libraryVersion)") }]
            + mac.readers.enumerated().map { i, r in Doctor.Check(shared, r.name) { Task.isCancelled ? Self.stopped : await readings(r.folder, own: i == 0) } }
            + [look("Waiting on you", "Helper") { $0.helper }]
            + ["Voice input", "On this Mac", "macOS Dictation", "Microphone"].map { name in
                Doctor.Check(voice, name) { Task.isCancelled ? Self.stopped : Self.heard(name, await mac.voice()) }
            }
    }

    // MARK: this cl_quick

    private var version: Found {
        guard ReleaseVersion.parse(mac.version) != nil else { return (.note, "not known: this isn't a built cl_quick") }
        let words = "\(mac.version), build \(mac.build)"
        return mac.otherCopies == 0 ? (.ok, words) : (.warning, words + "; another copy of cl_quick runs too. Quit one of them")
    }

    private var dataFolder: Found {
        var st = stat()
        let path = Files.folder.path
        guard lstat(path, &st) == 0 else { return errno == ENOENT ? (.note, "not made yet: the first profile makes it") : (.failed, "can't be looked at") }
        switch st.st_mode & S_IFMT {
        case S_IFLNK: return (.warning, "a link to another place")
        case S_IFDIR: return access(path, R_OK | W_OK | X_OK) == 0 ? (.ok, "in its place") : (.failed, "cl_quick may not read and write in it")
        default: return (.failed, "something that is no folder is in its place")
        }
    }

    private var shortcut: Found {
        guard let s = mac.shortcut else { return (.note, "off") }
        return s == "on" ? (.ok, "on") : (.warning, s)
    }

    private var loginItem: Found {
        switch mac.loginItem() {
        case .enabled: return (.ok, "on")
        case .requiresApproval: return (.warning, "macOS waits for you: System Settings ▸ General ▸ Login Items & Extensions ▸ cl_quick")
        default: return (.note, "off")
        }
    }

    private var updates: Found {
        guard mac.looksForUpdates else { return (.note, "off: cl_quick asks nobody") }
        return mac.newer.map { (.note, "\($0) is out") } ?? (.ok, "looked for about once a day")
    }

    private var screenshots: Found {
        mac.screenshots ? (.ok, "allowed") : (.note, "not allowed: Privacy & Security ▸ Screen & System Audio Recording ▸ cl_quick, for the camera key")
    }

    // MARK: Claude Code

    private var claude: Found {
        guard let found = mac.findClaude() else { return (.failed, ClaudeInstall.missing) }
        // (where it is by the usual places' names; any other path may name the person or a disk of theirs)
        let known = [("/opt/homebrew/", "Homebrew's"), ("/usr/local/", "in /usr/local"), (mac.home + "/.local/", "in ~/.local"), (mac.home + "/.claude/local/", "in ~/.claude/local"),
                     (mac.home + "/.npm-global/", "npm's"), (mac.home + "/.bun/", "bun's"), (mac.home + "/.volta/", "Volta's"), (mac.home + "/.nvm/", "nvm's")]
        let place = found.fromApp ? "the Claude app's own copy" : known.first { found.path.hasPrefix($0.0) }?.1 ?? "found by your shell"
        guard let said = mac.claudeVersion(found.path, ClaudeFolder.auth((list.first ?? all.first)?.path ?? "~/.claude")) else { return (.failed, "\(place), and it doesn't say its version") }
        // ("2.1.400 (Claude Code)": the number alone)
        let number = said.split(separator: " ").first.map(String.init) ?? said
        return Waiting.versionOK(said) ? (.ok, "\(number), \(place)") : (.warning, "\(number), \(place). Waiting on you needs \(Waiting.minimumClaude) or later")
    }

    // MARK: the profiles

    private var profileList: Found {
        if profiles != nil {
            let off = all.count - list.count
            return all.isEmpty ? (.note, none) : (.ok, Self.count(all.count, "profile") + (off == 0 ? "" : ", \(off) disabled"))
        }
        var st = stat()
        return lstat(Files.profiles.path, &st) == 0 ? (.failed, "it is there and can't be read") : (.note, "no profile yet")
    }

    private static func isFolder(_ path: String) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &dir) && dir.boolValue
    }

    private var folders: Found {
        said(list.filter { !Self.isFolder($0.path) }.map { (.warning, "\(quoted($0)) has none here") }, fine: "every profile has its own")
    }

    /// The folder's `.claude.json`: whether it is there, can be read and names an account (never which), and whether Claude took that sign-in
    /// the last time a chat used it. Files and what cl_quick saw, never the sign-in itself.
    private var signIns: Found {
        let here = list.filter { Self.isFolder($0.path) }
        guard !here.isEmpty else { return (.note, list.isEmpty ? none : "no profile with a folder yet") }
        return said(here.compactMap { p in
            let path = ClaudeFolder.auth(p.path).recordPath, who = quoted(p)
            guard FileManager.default.fileExists(atPath: path) else { return (.warning, "\(who) isn't signed in: its folder has no account record") }
            guard let data = RecordFile.read(path, max: RecordFile.max), let record = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                return (.failed, "the account record of \(who) can't be read")
            }
            guard SignedInAccount.record(record["oauthAccount"] as? [String: Any]) != nil else { return (.warning, "\(who) is signed out") }
            return mac.refused.contains(p.id) ? (.warning, "the sign-in of \(who) stopped working") : nil
        }, fine: "each names its account")
    }

    private var apart: Found {
        var bad: [Found] = []
        let places = list.map { WaitingTranscript.resolved($0.path) }, records = FolderRecordReader()
        let seats = list.map { p in records.look(ClaudeFolder.auth(p.path)).account.flatMap(AccountKey.init) }
        for i in list.indices {
            for j in list.indices.dropFirst(i + 1) {
                if places[i] == places[j] { bad.append((.warning, "\(quoted(list[i])) and \(quoted(list[j])) share a Claude Code folder")) }
                else if let a = seats[i], a == seats[j] { bad.append((.note, "\(quoted(list[i])) and \(quoted(list[j])) are on one account, with one limit")) }
            }
        }
        return said(bad, fine: "no two share a folder or an account")
    }

    private var numbers: Found {
        guard !list.isEmpty else { return (.note, none) }
        let now = mac.clock()
        let words = list.map { p in "\(quoted(p)) \(mac.measured[p.id].map { AccountBook.ago($0, now: now) } ?? "none yet")" }.joined(separator: ", ")
        // (as the menu tells them apart: old ones turn amber there)
        let old = list.contains { p in mac.measured[p.id].map { now.timeIntervalSince($0) > QuickChatLevel.ages.greyAfter ?? 15 * 60 } ?? true }
        return (old ? .note : .ok, "read: " + words)
    }

    // MARK: shared readings

    /// One program's records: how many files, how old the newest, and how many accounts the library reads from them.
    private func readings(_ folder: URL, own: Bool) async -> Found {
        let files = await Self.offMain { Self.records(in: folder) }
        guard let newest = files.max() else { return (.note, own ? "nothing shared yet" : "none: it isn't here, or has shared nothing") }
        let detail = "\(Self.count(files.count, "reading")), the newest \(AccountBook.ago(newest, now: mac.clock()))"
        do { return (.ok, detail + ", of \(Self.count(try await SharedUsage.accounts(in: folder, home: mac.home, clock: mac.clock), "account"))") }
        catch { return (.failed, detail + ", and they can't be read (\(error.kind.rawValue))") }
    }

    /// When each of a program's records (readings/v2/<product>/<vendor>/<key>.json) was written. Names alone, never opened.
    private static func records(in folder: URL) -> [Date] {
        let fm = FileManager.default, top = folder.appendingPathComponent("readings/v2").path
        func names(_ dir: String) -> [String] { (try? fm.contentsOfDirectory(atPath: dir)) ?? [] }
        return names(top).flatMap { product in
            names("\(top)/\(product)").flatMap { vendor in
                names("\(top)/\(product)/\(vendor)").filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.compactMap {
                    (try? fm.attributesOfItem(atPath: "\(top)/\(product)/\(vendor)/\($0)"))?[.modificationDate] as? Date
                }
            }
        }
    }

    // MARK: Waiting on you

    /// The switch as it was left (the list of the profiles that have it on) against what Claude Code's settings hold.
    private var helper: Found {
        let chosen = Set(((try? String(contentsOf: mac.waiting.onFile, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init))
        var bad: [Found] = [], on = 0
        for p in list where Self.isFolder(p.path) {
            let who = quoted(p), w = WaitingProfile(p), state = WaitingSetup.state(folder: w.auth, paths: mac.waiting, profile: w.key, app: mac.app)
            guard chosen.contains(p.id) else {
                if state == .on { bad.append((.note, "\(who) has it off, and Claude Code's settings there still run it")) }
                continue
            }
            if Waiting.hooksOff(folder: w.auth, managed: mac.managed) != nil { bad.append((.warning, "\(who) has it on, but Claude Code's settings switch such helpers off")) }
            else if state != .on { bad.append((.warning, "\(who) has it on, but Claude Code's settings there don't run all of it. Turn it off and on again")) }
            else if !WaitingSetup.askHelperIsCurrent(mac.waiting.askHelper) { bad.append((.warning, "\(who) has it on, with an older helper. Turn it off and on again")) }
            else { on += 1 }
        }
        if bad.isEmpty, on == 0 { return (.note, all.allDisabled ? none : "off for every profile") }
        return said(bad, fine: "in place for \(Self.count(on, "profile"))")
    }

    // MARK: voice

    private static func heard(_ name: String, _ v: (choice: QCVoiceInputChoice, here: QCVoiceInputAvailability, microphone: QCMicAccess)) -> Found {
        switch name {
        case "Voice input":
            guard let used = QCVoiceInputWords.used(v.choice, v.here) else { return (.warning, "\(v.choice.title), and nothing can listen right now") }
            return (.ok, used == v.choice ? v.choice.title : "\(v.choice.title): \(used.title)")
        case "On this Mac":
            switch v.here.onThisMac {
            case nil: return v.here.needsDownload ? (.note, "ready once macOS has downloaded the language, the first time it is used") : (.ok, "ready")
            case .oldMacOS: return (.note, "needs macOS 26")
            case .thisMac: return (.note, "this Mac can't do it")
            case .microphone: return (.warning, "cl_quick may not use the microphone")
            case .language(let l): return (.note, "not for \(l ?? "the keyboard's language")")
            }
        case "macOS Dictation":
            switch v.here.dictation {
            case nil: return (.ok, "ready")
            case .off: return (.note, "off in System Settings ▸ Keyboard")
            case .blocked: return (.note, "turned off by an administrator")
            }
        default:
            switch v.microphone {
            case .granted: return (.ok, "allowed")
            case .undetermined: return (.note, "not asked for yet")
            case .denied: return (.warning, "refused: System Settings ▸ Privacy & Security ▸ Microphone ▸ cl_quick")
            }
        }
    }

    // MARK: words

    private static func count(_ n: Int, _ what: String) -> String { "\(n) \(what)\(n == 1 ? "" : "s")" }

    /// The findings of several profiles as one: the worst, and each said. None: `fine`, or `none` with no profile to look at.
    private func said(_ bad: [Found], fine: String) -> Found {
        guard !bad.isEmpty else { return list.isEmpty ? (.note, none) : (.ok, fine) }
        return (Doctor.Status.allCases.last { s in bad.contains { $0.0 == s } } ?? .ok, bad.map(\.1).joined(separator: "; "))
    }

    /// A profile's name in a sentence: on one line, and one with an address (or an id) in it hidden like any other address.
    private func quoted(_ p: Profile) -> String {
        let name = Self.plain(p.name)
        return "“\(AddressText.needsHiding(name) ? AddressText.words(name, blur: mac.hidesAddresses) : name)”"
    }
    private static func plain(_ s: String) -> String { s.components(separatedBy: .controlCharacters.union(.newlines)).filter { !$0.isEmpty }.joined(separator: " ") }

    // MARK: what leaves with it

    /// Takes out what the kit's redactor does (addresses, ids, keys, home folders, the user's short name), and everything that names a person or
    /// a profile here: the profiles' names, ids and folders, their accounts' addresses and ids, the organisations, the person's full name.
    var redactor: Redactor {
        var names = [NSFullUserName()]
        let records = FolderRecordReader()
        for p in all {
            names += [p.name, p.id, (p.path as NSString).lastPathComponent]
            for a in p.accounts { names += [a.uuid, a.organization, a.email, Self.local(a.email)].compactMap { $0 } }
            if let r = records.look(ClaudeFolder.auth(p.path)).account {
                names += [r.accountID, r.organizationID, r.organizationName, r.email, r.email.map(Self.local)].compactMap { $0 }
            }
        }
        return Self.redactor(home: mac.home, names: names)
    }

    /// "ann.lee" of "ann.lee@example.com".
    private static func local(_ address: String) -> String { String(address.prefix { $0 != "@" }) }

    static func redactor(home: String, user: String = NSUserName(), names: [String]) -> Redactor {
        // The kit takes keys, addresses and ids out before it looks for names, and a name of one letter it leaves alone. So each name is
        // given as it is, in the quotes the report puts it in, and as both read once such a thing in them was taken out ("Ann <address>").
        let first = Redactor(home: home, user: "", names: [])
        let forms = names.map(plain).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .flatMap { [$0, "“\($0)”"] }.flatMap { [$0, first.redact($0)] }
        // (what is nothing but a placeholder names nobody)
        let bare: Set<String> = ["<key>", "<address>", "<id>", "<name>", "~", "“<key>”", "“<address>”", "“<id>”", "“~”"]
        return Redactor(home: home, user: user, names: Array(Set(forms).subtracting(bare)))
    }
}

// MARK: - the sheet

/// What the sheet shows, for as long as it is open. Main thread.
final class DiagnosticsRun: ObservableObject {
    @Published private(set) var report: Doctor.Report?
    @Published private(set) var running = false
    /// Why the file wasn't saved.
    @Published private(set) var problem: String?
    private var redactor: Redactor?
    private var task: Task<Void, Never>?
    private let mac: () -> Diagnostics.Mac

    init(mac: @escaping () -> Diagnostics.Mac = { Diagnostics.Mac() }) { self.mac = mac }
    /// The sheet is gone: a look under way ends at its next step.
    deinit { task?.cancel() }

    func start() {
        guard !running else { return }
        running = true; problem = nil
        let mac = mac()
        task = Task { @MainActor [weak self] in
            let found = await Diagnostics.examine(mac)
            guard let self, !Task.isCancelled else { return }
            report = found.report; redactor = found.redactor; running = false
        }
    }

    /// The report as it may be sent; nil before there is one.
    var text: String? { report.flatMap { r in redactor.map { r.export($0) } } }

    func copy(to board: NSPasteboard = .general) -> Bool {
        guard let text else { return false }
        board.clearContents()
        return board.setString(text, forType: .string)
    }

    /// Asks where, then writes the same text there.
    func export() {
        guard let made = report?.madeAt else { return }
        let day = DateFormatter(); day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "yyyy-MM-dd"
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "cl_quick-diagnostics-\(day.string(from: made)).txt"
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        save(to: url)
    }

    func save(to url: URL) {
        do { try text.map { try Data($0.utf8).write(to: url, options: .atomic) }; problem = nil }
        catch { problem = "The report couldn't be saved: \(Self.why(error))" }
    }

    /// The system's own words, without the file's path in them.
    private static func why(_ error: Error) -> String {
        switch (error as? CocoaError)?.code {
        case .fileWriteNoPermission: return "cl_quick may not write there."
        case .fileWriteOutOfSpace: return "the disk is full."
        case .fileNoSuchFile: return "the folder isn't there any more."
        default: return "macOS said no (\((error as NSError).domain) \((error as NSError).code))."
        }
    }

    var value: DiagnosticsValue {
        let clock = DateFormatter(); clock.locale = Locale(identifier: "en_US_POSIX"); clock.dateFormat = "HH:mm"
        return DiagnosticsValue(sections: (report?.sections ?? []).map { s in
            .init(title: s.title, findings: s.findings.map { .init(name: $0.name, status: DiagnosticsStatus($0.status), detail: $0.detail) })
        }, checked: report.map { clock.string(from: $0.madeAt) }, running: running, problem: problem)
    }
}

extension DiagnosticsStatus {
    init(_ s: Doctor.Status) {
        switch s {
        case .ok: self = .ok
        case .note: self = .note
        case .warning: self = .warning
        case .failed: self = .failed
        }
    }
}
