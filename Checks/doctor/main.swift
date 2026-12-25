// Diagnostics (Checks/doctor.sh; Sources/Doctor.swift, over cl_kit's Doctor and Redactor): what cl_quick says of itself in good order and in
// every bad one, that a look changes nothing at all on the disk, and that nothing which names a person, an account, a profile or a place
// leaves with the text. Sample data only: example.com addresses, made-up ids, and keys put together here. The login item, the shortcut, the
// microphone, `claude` and the app itself are stand-ins; what another program shared is written by the library as it would write it. The
// sandbox (Checks/home.sh) closes the Keychain: a look that asked it would find nothing, and the last checks read the source for one.

import AgentUsageExchange
import AppKit
import AppLifecycle
import ClaudeAuth
import ClaudeHooks
import Foundation
import ProfileCore
import ServiceManagement
import SwiftUI
import cl_speech
@testable import quick_ui

CheckHome.require(app: CheckHomeApp.folders)          // the throwaway home (Checks/doctor.sh), before anything of the app
Files.readOnly = true
setvbuf(stdout, nil, _IOLBF, 0)
_ = NSApplication.shared
CheckQuiet.start()          // nothing on any screen, never the keyboard, never active (Checks/quiet.swift)
let clipboardAtStart = NSPasteboard.general.changeCount

var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    CheckQuiet.region(what)
    if ok { passed += 1 } else { failed += 1; print("FAIL (line \(line)) \(what)") }
}
let fm = FileManager.default, home = NSHomeDirectory()
/// Runs `body` to its end, the main run loop turning meanwhile (a look asks the voice's facts there).
func off<T>(_ body: @escaping () async -> T) -> T {
    var out: T?
    Task { @MainActor in out = await body() }
    while out == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    return out!
}
@discardableResult func pump(_ seconds: TimeInterval = 10, until ok: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end { if ok() { return true }; RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    return ok()
}
func put(_ path: String, _ text: String = "x") {
    try! fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! Data(text.utf8).write(to: URL(fileURLWithPath: path))
}
func uuid(_ n: Int) -> String { String(format: "00000000-0000-4000-8000-%012d", n) }

/// Everything below a folder as the disk has it: kinds, modes, sizes, and when each was last written or changed in any way.
func disk(_ top: String = home) -> [String: String] {
    var out: [String: String] = [:]
    for p in [""] + ((try? fm.subpathsOfDirectory(atPath: top)) ?? []) {
        var st = stat()
        guard lstat(top + "/" + p, &st) == 0 else { out[p] = "?"; continue }
        out[p] = "\(st.st_mode) \(st.st_size) \(st.st_ino) \(st.st_nlink) \(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec) \(st.st_ctimespec.tv_sec).\(st.st_ctimespec.tv_nsec)"
    }
    return out
}

let real = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
let support = Files.folder.deletingLastPathComponent(), audit = support.appendingPathComponent("usage-n-uf"), command = URL(fileURLWithPath: home + "/temp/n-uf-au/v2/cli")
let builtApp = home + "/Apps/cl_quick.app", claudeAt = home + "/.local/bin/claude"
/// The Mac of these checks, in good order.
func mac(_ change: (inout Diagnostics.Mac) -> Void = { _ in }) -> Diagnostics.Mac {
    var m = Diagnostics.Mac()
    m.version = "26.12.1"; m.build = "7"; m.app = builtApp; m.home = home; m.otherCopies = 0
    m.loginItem = { .enabled }; m.shortcut = "on"; m.looksForUpdates = true; m.newer = nil; m.screenshots = true
    m.findClaude = { ClaudeFound(path: claudeAt) }; m.claudeVersion = { _, _ in "2.1.400 (Claude Code)" }
    m.refused = []; m.measured = ["studio": real.addingTimeInterval(-60), "garden": real.addingTimeInterval(-120)]
    m.readers = [("cl_quick", Files.folder), ("cl_audit", audit), ("agent-usage's command", command)]
    m.managed = Waiting.Managed(file: home + "/no/managed.json", dropIns: home + "/no/managed.d", plists: [])
    m.voice = { (.automatic, QCVoiceInputAvailability(), .granted) }
    m.hidesAddresses = false
    change(&m)
    return m
}
func examine(_ m: Diagnostics.Mac = mac()) -> (report: Doctor.Report, redactor: Redactor) { off { await Diagnostics.examine(m) } }
extension Doctor.Report {
    var all: [Doctor.Finding] { sections.flatMap(\.findings) }
    func finding(_ name: String) -> Doctor.Finding { all.first { $0.name == name } ?? .init("no finding", .failed, "\(name) isn't in the report") }
}
/// A finding is as expected: its status, and words in its detail.
func expect(_ r: Doctor.Report, _ name: String, _ status: Doctor.Status, _ words: String..., what: String, line: Int = #line) {
    let f = r.finding(name)
    check(f.name == name && f.status == status && words.allSatisfy { f.detail.contains($0) }, "\(what): \(name) is \(f.status.rawValue), \"\(f.detail)\"", line: line)
}
func save(_ list: [Profile]) {
    let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; e.dateEncodingStrategy = .iso8601
    put(Files.profiles.path, String(decoding: try! e.encode(list), as: UTF8.self))
}
func signIn(_ record: String, account: Int?, organization: Int = 21, email: String = "", name: String = "Ann's Workshop") {
    var j: [String: Any] = ["numStartups": 3]
    if let account { j["oauthAccount"] = ["accountUuid": uuid(account), "organizationUuid": uuid(organization), "emailAddress": email, "organizationName": name] }
    put(record, String(decoding: try! JSONSerialization.data(withJSONObject: j), as: UTF8.self))
}

let outline: [(String, [String])] = [
    ("This cl_quick", ["Version", "macOS", "Data folder", "Shortcut", "Open at login", "Updates", "Screenshots"]), ("Claude Code", ["Program and version"]),
    ("Profiles", ["Profile list", "Claude Code folders", "Sign-ins", "Kept apart", "Usage numbers"]),
    ("Shared readings", ["Library", "cl_quick", "cl_audit", "agent-usage's command"]), ("Waiting on you", ["Helper"]),
    ("Voice", ["Voice input", "On this Mac", "macOS Dictation", "Microphone"])]

// MARK: 1. a Mac cl_quick was never on
do {
    let was = disk(), r = examine(mac { $0.loginItem = { .notRegistered }; $0.measured = [:] }).report
    check(disk() == was && !fm.fileExists(atPath: Files.folder.path) && !fm.fileExists(atPath: home + "/.claude"), "an empty home: nothing is made in it, the data folder least of all")
    check(r.app == "cl_quick" && r.version == "26.12.1 (7)" && r.sections.map(\.title) == outline.map(\.0) && r.sections.map { $0.findings.map(\.name) } == outline.map(\.1),
          "every section and finding, in order (\(r.sections.map { "\($0.title): \($0.findings.map(\.name))" }))")
    check(r.all.allSatisfy { !$0.detail.isEmpty && !$0.detail.contains("\n") }, "each says something, on one line")
    expect(r, "Data folder", .note, "not made yet", what: "a first start")
    expect(r, "Open at login", .note, "off", what: "a first start")
    expect(r, "Profile list", .note, "no profile yet", what: "a first start")
    expect(r, "Sign-ins", .note, what: "a first start")
    expect(r, "Helper", .note, "off for every profile", what: "a first start")
    check(r.all.allSatisfy { $0.status == .ok || $0.status == .note }, "…and nothing is called wrong")
}

// MARK: 2. a Mac in good order
let studio = Profile(id: "studio", name: "Studio", folder: "~/.claude", accounts: [KnownAccount(uuid: uuid(11), organization: uuid(21), email: "ann.lee@example.com")])
let garden = Profile(id: "garden", name: "Garden", folder: "~/.claude-garden", accounts: [KnownAccount(uuid: uuid(12), organization: uuid(22), email: "bea@example.com"),
                                                                                        KnownAccount(uuid: uuid(13), organization: uuid(23), email: "standby@example.com")])
save([studio, garden])
signIn(home + "/.claude.json", account: 11, email: "ann.lee@example.com")
signIn(home + "/.claude-garden/.claude.json", account: 12, organization: 22, email: "bea@example.com", name: "Bea and Daughters")
put(home + "/.claude/settings.json", "{}")
// (where Claude Code may keep a sign-in, a key made here: nothing of it may show up. The file's name is put together, as no file of ours
// names it: Checks/signin.sh)
let token = "sk-" + "ant-oat01-" + String(repeating: "Ab1", count: 14), signInFile = "/.creden" + "tials.json"
put(home + "/.claude" + signInFile, "{\"key\":\"\(token)\"}")
// a chat's words, where Claude Code keeps them: none of them may show up
put(home + "/.claude/projects/-tmp/a.jsonl", "{\"type\":\"user\",\"message\":\"the secret plan is marzipan\"}")
put(builtApp + "/Contents/MacOS/cl_quick"); put(claudeAt)
let paths = WaitingPaths(root: Files.folder.appendingPathComponent("waiting"))
func turnOn(_ p: Profile) {
    let w = WaitingProfile(p)
    if case .failure(let f) = WaitingSetup.turnOn(folder: w.auth, paths: paths, profile: w.key, app: builtApp, claude: claudeAt, version: { _ in "2.1.400" }, managed: mac().managed) {
        check(false, "(the helper can be put in place: \(f))")
    }
}
turnOn(garden); put(paths.onFile.path, "garden\n")
/// One program's reading of the seat a folder is on, as it writes it.
func share(_ owner: URL, _ p: Profile, ago: TimeInterval) {
    try! fm.createDirectory(at: owner, withIntermediateDirectories: true)
    let x = UsageExchange(.init(owner: owner, peers: [], home: home, notificationPrefix: "test.\(getpid()).n-uf")), folder = ClaudeFolder.auth(p.path)
    let done: Bool = off {
        guard let bracket = try? await x.bracket(folder), let who = bracket.before,
              case .proven(let proof)? = try? await x.verify(bracket, said: SignedInAccount(email: who.email, organizationName: who.organizationName, origin: .process), others: []),
              let record = UsageRecord.claude(proof.seat, meters: [ClaudeMeter(.fiveHour, usedPercent: 20, resetsAt: real.addingTimeInterval(7200))], at: real.addingTimeInterval(-ago)),
              case .published? = try? await x.publish(record, verifiedBy: proof) else { return false }
        return true
    }
    check(done, "(a reading of \(owner.lastPathComponent)'s)")
    off { await x.close() }
}
share(Files.folder, studio, ago: 60); share(Files.folder, garden, ago: 60); share(audit, studio, ago: 120)

do {
    let was = disk(), r = examine().report, now = disk()
    check(was.count > 25 && now == was, "a full home, \(was.count) files and folders: after a look each is as it was, to the nanosecond (\(now.filter { was[$0.key] != $0.value }.keys.sorted()) \(Set(was.keys).subtracting(now.keys)))")
    let wrong = r.all.filter { $0.status == .failed || $0.status == .warning }
    check(wrong.isEmpty && r.status == .note, "nothing wrong: nothing is said to be (\(wrong))")
    expect(r, "Version", .ok, "26.12.1, build 7", what: "in good order"); expect(r, "macOS", .ok, "Version", what: "in good order")
    expect(r, "Data folder", .ok, what: "in good order"); expect(r, "Shortcut", .ok, "on", what: "in good order"); expect(r, "Open at login", .ok, "on", what: "in good order")
    expect(r, "Updates", .ok, "once a day", what: "in good order"); expect(r, "Screenshots", .ok, "allowed", what: "in good order")
    expect(r, "Program and version", .ok, "2.1.400, in ~/.local", what: "in good order")
    expect(r, "Profile list", .ok, "2 profiles", what: "in good order"); expect(r, "Claude Code folders", .ok, what: "in good order")
    expect(r, "Sign-ins", .ok, "each names its account", what: "in good order"); expect(r, "Kept apart", .ok, what: "in good order")
    expect(r, "Usage numbers", .ok, "“Studio” 1 min ago, “Garden” 2 min ago", what: "in good order")
    expect(r, "Library", .ok, "agent-usage \(UsageExchange.libraryVersion)", what: "in good order")
    expect(r, "cl_quick", .ok, "2 readings", "of 2 accounts", what: "its own readings"); expect(r, "cl_audit", .ok, "1 reading", "of 1 account", what: "a peer's")
    expect(r, "agent-usage's command", .note, "none", what: "a peer that isn't here")
    expect(r, "Helper", .ok, "in place for 1 profile", what: "in good order")
    expect(r, "Voice input", .ok, "Automatic: On this Mac", what: "in good order"); expect(r, "On this Mac", .ok, "ready", what: "in good order")
    expect(r, "macOS Dictation", .ok, "ready", what: "in good order"); expect(r, "Microphone", .ok, "allowed", what: "in good order")
    let said = r.all.map(\.detail).joined(separator: "\n")
    check(![token, home, "ann", "bea@", "example.com", uuid(11), uuid(21), "Workshop", "Daughters", ".claude", "marzipan"].contains { said.localizedCaseInsensitiveContains($0) },
          "even as it is shown, no address, id, organisation, key, path or word of a chat is in it")
}

// MARK: 3. everything that can be wrong
do {
    var r = examine(mac { $0.version = ""; $0.loginItem = { .requiresApproval }; $0.shortcut = "⌃⇧Space is taken by another app."; $0.looksForUpdates = false; $0.screenshots = false }).report
    expect(r, "Version", .note, "isn't a built cl_quick", what: "run from a build folder")
    expect(r, "Open at login", .warning, "Login Items & Extensions", what: "macOS asks first"); expect(r, "Shortcut", .warning, "taken by another app", what: "refused")
    expect(r, "Updates", .note, "off", what: "off"); expect(r, "Screenshots", .note, "not allowed", what: "not allowed")
    r = examine(mac { $0.otherCopies = 1; $0.shortcut = nil; $0.newer = "26.12.9" }).report
    expect(r, "Version", .warning, "another copy", what: "two of them"); expect(r, "Shortcut", .note, "off", what: "off"); expect(r, "Updates", .note, "26.12.9 is out", what: "a newer one")
    // Claude Code
    expect(examine(mac { $0.findClaude = { nil } }).report, "Program and version", .failed, ClaudeInstall.missing, what: "no claude")
    expect(examine(mac { $0.claudeVersion = { _, _ in nil } }).report, "Program and version", .failed, "doesn't say its version", what: "a claude that doesn't run")
    expect(examine(mac { $0.claudeVersion = { _, _ in "2.0.1 (Claude Code)" } }).report, "Program and version", .warning, "2.0.1", "or later", what: "an old claude")
    expect(examine(mac { $0.findClaude = { ClaudeFound(path: "/x/claude", fromApp: true) } }).report, "Program and version", .ok, "the Claude app's own copy", what: "the app's copy")
    r = examine(mac { $0.findClaude = { ClaudeFound(path: "/Volumes/Ann's Disk/bin/claude") } }).report
    expect(r, "Program and version", .ok, "found by your shell", what: "somewhere else")
    check(!r.finding("Program and version").detail.contains("Ann"), "…and not where")
    // voice
    r = examine(mac { $0.voice = { (.dictation, QCVoiceInputAvailability(onThisMac: .oldMacOS, dictation: .off), .undetermined) } }).report
    expect(r, "Voice input", .warning, "nothing can listen", what: "neither engine"); expect(r, "On this Mac", .note, "macOS 26", what: "an older macOS")
    expect(r, "macOS Dictation", .note, "Keyboard", what: "off"); expect(r, "Microphone", .note, "not asked", what: "never asked")
    r = examine(mac { $0.voice = { (.automatic, QCVoiceInputAvailability(onThisMac: .microphone, dictation: .blocked), .denied) } }).report
    expect(r, "On this Mac", .warning, "microphone", what: "refused"); expect(r, "macOS Dictation", .note, "administrator", what: "forbidden"); expect(r, "Microphone", .warning, "refused", what: "refused")
    r = examine(mac { $0.voice = { (.onThisMac, QCVoiceInputAvailability(onThisMac: .language("Ukrainian")), .granted) } }).report
    expect(r, "Voice input", .ok, "On this Mac: macOS Dictation", what: "another engine instead"); expect(r, "On this Mac", .note, "not for Ukrainian", what: "a language it hasn't")
    expect(examine(mac { $0.voice = { (.automatic, QCVoiceInputAvailability(needsDownload: true), .granted) } }).report, "On this Mac", .note, "downloaded", what: "to download")
    // the profiles
    expect(examine(mac { $0.refused = ["studio"] }).report, "Sign-ins", .warning, "the sign-in of “Studio” stopped working", what: "refused by Claude")
    expect(examine(mac { $0.measured["garden"] = real.addingTimeInterval(-7300) }).report, "Usage numbers", .note, "“Garden” 2 h ago", what: "old numbers")
    let third = Profile(id: "third", name: "Third", folder: "~/.claude-gone"), fourth = Profile(id: "fourth", name: "Fourth", folder: home + "/.claude-garden/")
    let fifth = Profile(id: "fifth", name: "Fifth", folder: "~/.claude-fifth")
    save([studio, garden, third, fourth, fifth]); try! fm.createDirectory(atPath: home + "/.claude-fifth", withIntermediateDirectories: true)
    r = examine().report
    expect(r, "Claude Code folders", .warning, "“Third” has none here", what: "a folder that is gone")
    expect(r, "Sign-ins", .warning, "“Fifth” isn't signed in", what: "nobody signed in")
    expect(r, "Kept apart", .warning, "“Garden” and “Fourth” share a Claude Code folder", what: "shared")
    expect(r, "Usage numbers", .note, "“Fifth” none yet", what: "never read")
    signIn(home + "/.claude-fifth/.claude.json", account: nil); expect(examine().report, "Sign-ins", .warning, "“Fifth” is signed out", what: "signed out")
    put(home + "/.claude-fifth/.claude.json", "{\"oauthAccount\": {"); expect(examine().report, "Sign-ins", .failed, "of “Fifth” can't be read", what: "a broken record")
    signIn(home + "/.claude-fifth/.claude.json", account: 11, email: "ann.lee@example.com")
    expect(examine().report, "Kept apart", .warning, "“Studio” and “Fifth” are on one account", what: "one account twice")
    // Waiting on you: the switch and Claude Code's settings differ
    save([studio, garden])
    put(paths.onFile.path, "garden\nstudio\n"); expect(examine().report, "Helper", .warning, "“Studio” has it on, but", what: "on, and not in the settings")
    put(paths.onFile.path, ""); expect(examine().report, "Helper", .note, "“Garden” has it off, and", what: "off, and still in the settings")
    put(paths.onFile.path, "garden\n")
    let helper = try! Data(contentsOf: URL(fileURLWithPath: paths.askHelper))
    put(paths.askHelper, "#!/bin/sh\n"); expect(examine().report, "Helper", .warning, "older helper", what: "an older helper")
    try! helper.write(to: URL(fileURLWithPath: paths.askHelper)); try! fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: paths.askHelper)
    expect(examine().report, "Helper", .ok, "1 profile", what: "the current one again")
    put(home + "/no/managed.json", "{\"disableAllHooks\": true}"); expect(examine().report, "Helper", .warning, "switch such helpers off", what: "helpers off")
    try! fm.removeItem(atPath: home + "/no")
    // disabled profiles: counted, and nothing about them is found wrong, whatever is
    var offThird = third, offFifth = fifth, offStudio = studio, offGarden = garden
    offThird.enabled = false; offFifth.enabled = false; offStudio.enabled = false; offGarden.enabled = false
    signIn(home + "/.claude-fifth/.claude.json", account: nil)
    put(paths.onFile.path, "garden\nfifth\n")
    save([studio, garden, offThird, offFifth])
    r = examine(mac { $0.refused = ["third", "fifth"] }).report
    expect(r, "Profile list", .ok, "4 profiles, 2 disabled", what: "two disabled")
    for name in ["Claude Code folders", "Sign-ins", "Kept apart", "Usage numbers", "Helper"] { expect(r, name, .ok, what: "two disabled, one with no folder, one signed out") }
    check(!r.all.contains { $0.detail.contains("Third") || $0.detail.contains("Fifth") }, "a disabled profile is named nowhere")
    save([offStudio, offGarden])
    r = examine().report
    expect(r, "Profile list", .ok, "2 profiles, 2 disabled", what: "every one disabled")
    for name in ["Claude Code folders", "Sign-ins", "Kept apart", "Usage numbers", "Helper"] { expect(r, name, .note, "all profiles disabled", what: "every one disabled") }
    check(!r.all.contains { $0.detail.contains("no profile yet") }, "…and never that there is no profile yet")
    // (what leaves still hides their names: the redactor knows every profile)
    let hides = examine(mac()).redactor.redact("Studio and Garden")
    check(!hides.contains("Studio") && !hides.contains("Garden"), "a disabled profile's name is taken out of what leaves (\(hides))")
    put(paths.onFile.path, "garden\n"); save([studio, garden])
    // the list itself, and the folder it is in
    let list = try! Data(contentsOf: Files.profiles)
    put(Files.profiles.path, "[{\"id\":")
    let was = disk()
    expect(examine().report, "Profile list", .failed, "can't be read", what: "a broken list"); check(disk() == was, "…which stays as it is, with no copy made of it")
    try! list.write(to: Files.profiles)
    let away = Files.folder.path + "-away"
    try! fm.moveItem(atPath: Files.folder.path, toPath: away)
    put(Files.folder.path); expect(examine().report, "Data folder", .failed, "no folder", what: "a file in its place"); try! fm.removeItem(at: Files.folder)
    try! fm.createSymbolicLink(atPath: Files.folder.path, withDestinationPath: away); expect(examine().report, "Data folder", .warning, "a link", what: "a link"); try! fm.removeItem(at: Files.folder)
    expect(examine().report, "Data folder", .note, "not made yet", what: "moved away meanwhile"); check(!fm.fileExists(atPath: Files.folder.path), "…and it isn't made again")
    try! fm.moveItem(atPath: away, toPath: Files.folder.path)
}

// MARK: 4. what leaves
/// Names a person may give a profile: plain ones, and ones that are or hold what the kit takes out first.
let key = "ghp" + "_" + String(repeating: "aB3", count: 12)
let names = ["Zoë's Bakery", "Зоряна", "Ann ann.smith@example.com", "carol@example.com", "Q", "Team \(uuid(33)) North", "Old \(key) box", "In \(home)/Projects/Falcon", "a.b*(c", "Two\nlines here",
             "token: hunter-two", "  Padded  ", "“Quoted”", "key", "Garden", "Garden Party"]
let organizations = ["Ann's Workshop", "Bakery & Sons (Kyiv) Ltd", "Falcon Group"]
/// What must not be in a report that left: as given, whatever case. The words of the names above that name something on their own too.
let secrets = [home, NSUserName(), NSFullUserName(), token, key, "ann.smith", "carol", "ann.lee", "bea@", "@example", "example.com", "Zoë", "Bakery", "Зоряна", "Smith@", "North", "Projects/Falcon",
               "a.b*(c", "Two lines", "hunter", "Padded", "Quoted", "Garden", "Party", "Workshop", "Kyiv", "Falcon Group", "kestrel", "marzipan", "/Users/", "oat01"] + (11...33).map(uuid)
func left(_ text: String) -> [String] { secrets.filter { !$0.isEmpty && text.localizedCaseInsensitiveContains($0) } }
let entries = names.enumerated().map { i, n in
    Profile(id: "kestrel-\(i)", name: n, folder: i % 2 == 0 ? "~/.claude-kestrel\(i)" : "~/.claude-gone-\(i)",
            accounts: [KnownAccount(uuid: uuid(12 + i % 8), organization: uuid(22), email: i == 0 ? "ann.lee@example.com" : "bea@example.com"),
                       KnownAccount(uuid: uuid(30), organization: uuid(31), email: "standby\(i)@example.com")])
}
for (i, p) in entries.enumerated() where i % 2 == 0 {
    if i % 4 == 0 { signIn(p.path + "/.claude.json", account: 12 + i % 8, organization: 22, email: "bea@example.com", name: organizations[i / 4 % 3]) } else { put(p.path + "/.claude.json", "{") }
    put(p.path + signInFile, "{\"key\":\"\(token)\"}")
}
do {
    save(entries); put(paths.onFile.path, entries.map(\.id).joined(separator: "\n"))
    let m = mac { $0.refused = Set(entries.map(\.id)) }, was = disk(), (found, redactor) = examine(m)
    check(disk() == was, "(…only read, with these profiles too)")
    let raw = found.all.map(\.detail).joined(separator: "\n")
    check(["“Zoë's Bakery”", "“Зоряна”", "“Q”", "“a.b*(c”", "“Two lines here”", "“Garden Party”"].allSatisfy(raw.contains), "on the sheet the profiles go by their names")
    // …and what no finding says today: every one of them in the middle of a sentence, after a colon and in a finding's own name
    var worst = found
    worst.sections.append(.init("Planted for \(names[0])", (names + organizations + ["ann.lee@example.com", uuid(11), token, "Bearer \(token)", home + "/.claude-kestrel0/settings.json", NSUserName(),
                                                                                     "standby3@example.com", "kestrel-4", ".claude-kestrel2", "/Users/someone/else"]).map { s in
        let s = s.replacingOccurrences(of: "\n", with: " ")
        return .init("what \(s) is", .warning, "it says “\(s)”, then \(s) once more")
    }))
    worst.system += " on \(NSUserName())'s Mac"
    for (what, report) in [("the report", found), ("one with everything planted in it", worst)] {
        let text = report.export(redactor)
        check(left(text).isEmpty, "\(what): nothing that names anyone is left (\(left(text)))")
        check(!text.contains("“Q”"), "\(what): a name of one letter is taken out too")
        check(text.contains("<name>") && text.contains("[failed] Sign-ins: ") && text.contains("cl_quick 26.12.1 (7)") && text.contains("Voice"), "\(what): …and what was found still reads")
        check(text.range(of: #"[^\s@]+@[^\s@]+\.[^\s@]+"#, options: .regularExpression) == nil && text.range(of: #"(?i)[0-9a-f]{8}-[0-9a-f]{4}-"#, options: .regularExpression) == nil
              && text.range(of: #"\b(sk|ghp|pk)[-_]"#, options: .regularExpression) == nil && !text.contains("/Users/"), "\(what): nothing that is shaped like an address, an id, a key or a home folder")
    }
    // the look at it sees: with only the kit's own rules the names are there
    let plain = Redactor(home: home, user: NSUserName())
    check(left(worst.export(plain)).contains("Зоряна"), "without the names given to it, the same look finds them")
    check(!left(raw).isEmpty, "…as it does on the sheet")
    // Blur addresses: a name that is an address isn't on the sheet either
    let hidden = examine(mac { $0.hidesAddresses = true }).report.all.map(\.detail).joined()
    check(!hidden.contains("@example.com") && raw.contains("carol@example.com"), "Blur addresses: the sheet hides a name that is an address, or holds one")
    // a name that the redactor's own words hold changes nothing for the worse
    check(!Diagnostics.redactor(home: home, names: ["address", "Ann <address>", "", " ", "~"]).redact("Ann ann@example.com, address").contains("ann@"), "odd names do no harm")
}

// MARK: 5. the sheet's run
do {
    let run = DiagnosticsRun { mac { $0.findClaude = { nil } } }, board = NSPasteboard(name: NSPasteboard.Name("cl-quick-doctor-\(getpid())"))
    defer { board.releaseGlobally() }
    board.clearContents(); board.setString("kept", forType: .string)
    check(run.text == nil && run.value == DiagnosticsValue(sections: [], checked: nil, running: false, problem: nil) && !run.copy(to: board) && board.string(forType: .string) == "kept",
          "before the first look there is nothing to show, copy or save")
    run.start(); run.start()
    check(run.value.running && run.value.summary.words == "Looking…", "looking")
    check(pump { run.report != nil } && !run.running, "one look at a time, and it ends")
    let v = run.value
    check(v.sections.map(\.title) == outline.map(\.0) && v.checked?.count == 5 && v.summary.status == .failed && v.summary.words.contains("failed"),
          "the sheet has every section, when it was looked at, and the worst of it (\(v.summary.words))")
    check(run.copy(to: board) && board.string(forType: .string) == run.text && run.text!.contains("<name>") && left(run.text!).isEmpty, "what is copied is the redacted text (\(left(run.text!)))")
    let file = URL(fileURLWithPath: home + "/out/d.txt")
    run.save(to: file)
    check(run.problem?.hasPrefix("The report couldn't be saved: ") == true && left(run.problem!).isEmpty && !fm.fileExists(atPath: file.path), "a file that can't be written is said, not where (\(run.problem ?? "-"))")
    try! fm.createDirectory(atPath: home + "/out", withIntermediateDirectories: true)
    run.save(to: file)
    check(run.problem == nil && (try? String(contentsOf: file, encoding: .utf8)) == run.text, "saved: the same redacted text, whole")
}

// a sheet closed while it looks keeps nothing, and what it hadn't looked at yet it leaves alone
do {
    final class Count: @unchecked Sendable { let lock = NSLock(); var n = 0; func add() { lock.withLock { n += 1 } }; var now: Int { lock.withLock { n } } }
    let looked = Count(), voices = Count(), gate = DispatchSemaphore(value: 0)
    weak var gone: DiagnosticsRun?
    let slow = { mac { m in
        m.findClaude = { looked.add(); gate.wait(); return ClaudeFound(path: claudeAt) }
        m.claudeVersion = { _, _ in "2.1.400" }
        m.voice = { voices.add(); return (.automatic, QCVoiceInputAvailability(), .granted) }
    } }
    autoreleasepool { let r = DiagnosticsRun(mac: slow); r.start(); gone = r; pump { looked.now == 1 } }
    check(looked.now == 1 && gone == nil, "a run nobody holds goes, also in the middle of a look")
    gate.signal(); pump(0.6) { false }
    check(voices.now == 0, "…and looks at nothing after it (\(voices.now))")
}

// Settings ▸ General ▸ App ▸ Diagnostics…
do {
    let st = SettingsState(), wiring = GeneralWiring(state: st, store: .shared)
    var drawn = 0
    let watch = st.objectWillChange.sink { drawn += 1 }
    check(!st.showsDiagnostics && st.diagnostics == nil, "(it isn't open)")
    wiring.actions.openDiagnostics()
    check(st.showsDiagnostics && st.diagnostics != nil, "Diagnostics… opens the sheet")
    final class Weak { weak var run: DiagnosticsRun? }
    let first = Weak(); first.run = st.diagnostics
    wiring.actions.openDiagnostics()
    check(st.diagnostics === first.run, "…once")
    st.closeDiagnostics()
    check(!st.showsDiagnostics && st.diagnostics != nil, "Done: the sheet goes with what it shows")
    st.diagnosticsGone()
    check(st.diagnostics == nil && pump { first.run == nil }, "…and once it has gone, so does the look behind it")
    // a look that ends draws the window
    st.openDiagnostics(DiagnosticsRun { mac() })
    let before = drawn
    check(pump { st.diagnostics?.report != nil } && drawn > before, "a look that ends is drawn")
    st.diagnosticsGone(); check(st.diagnostics != nil, "a sheet still up keeps its run")
    st.closeDiagnostics(); st.diagnosticsGone(); watch.cancel()
}

// the sheet's size and its keys' places are the same whatever it shows
do {
    let sections = examine(mac { $0.findClaude = { nil } }).report.sections.map { s in
        DiagnosticsValue.Section(title: s.title, findings: s.findings.map { .init(name: $0.name, status: DiagnosticsStatus($0.status), detail: $0.detail) }) }
    let states: [(String, DiagnosticsValue)] = [
        ("looking first", .init(sections: [], checked: nil, running: true, problem: nil)), ("found", .init(sections: sections, checked: "14:02", running: false, problem: nil)),
        ("looking again", .init(sections: sections, checked: "14:02", running: true, problem: nil)),
        ("a problem of two lines", .init(sections: sections, checked: "14:02", running: false, problem: String(repeating: "The report couldn't be saved. ", count: 12)))]
    /// The size of the sheet, and where each of its keys is.
    func layout(_ v: DiagnosticsValue) -> (NSSize, [String: CGRect]) {
        var keys: [String: CGRect] = [:]
        var sheet = DiagnosticsSheet(value: v, actions: DiagnosticsActions())
        sheet.noted = { keys[$0] = $1 }
        let h = NSHostingView(rootView: sheet.face(.std))
        h.frame = NSRect(origin: .zero, size: h.fittingSize); h.layoutSubtreeIfNeeded()
        let w = NSWindow(contentRect: NSRect(x: -24000, y: -24000, width: 10, height: 10), styleMask: .borderless, backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false; w.contentView = h; w.setContentSize(h.fittingSize); h.layoutSubtreeIfNeeded(); pump(2) { keys.count == 4 }
        return (h.fittingSize, keys)
    }
    let seen = states.map { layout($0.1) }
    check(seen.allSatisfy { $0.0 == seen[0].0 } && seen[0].0.width == DiagnosticsSheet.width && seen[0].0.height < 520, "the sheet keeps its size: \(seen.map(\.0))")
    check(seen.allSatisfy { $0.1.count == 4 && $0.1 == seen[0].1 }, "its four keys keep their places and sizes: \(zip(states, seen).map { "\($0.0): \($1.1)" })")
}

// MARK: 6. by the source: no API key, no network, nothing written but the file the person asked for. (That it, like every file but one, names
// neither the Keychain nor where a sign-in is kept is Checks/signin.sh's lint)
if let path = ProcessInfo.processInfo.environment["QC_DOCTOR_SOURCE"], let source = try? String(contentsOfFile: path, encoding: .utf8) {
    let code = source.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
    for word in ["APIKeys", "APIKeyStore", "StoredSignIn", "URLSession", "UserDefaults", "createDirectory", "removeItem", "Files.write", "AgentUsageDirect", "refresh("] {
        check(!code.contains(word), "Doctor.swift never says \(word)")
    }
    check(code.components(separatedBy: ".write(to:").count == 2, "Doctor.swift writes one file, the report where the person said")
} else { check(false, "the source can be read (QC_DOCTOR_SOURCE)") }
check(NSPasteboard.general.changeCount == clipboardAtStart, "the person's clipboard was left alone")

CheckQuiet.verify("at the end")
print("diagnostics checks: \(passed)/\(passed + failed) passed")
exit(failed == 0 ? 0 : 1)
