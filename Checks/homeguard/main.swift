// The guard's own check (Checks/homeguard.sh): past the refusal, every home and support path the app derives is under the
// throwaway home, what no variable redirects is closed by the sandbox, and the store reads the sample file there. No
// window. A path is printed only relative to its home, never with the person's name. Without QC_HOMEGUARD_LOAD (the
// script's wrong starts, which must never get this far) it only asks for paths: nothing is opened or written.

import ClaudeAuth
import Foundation

CheckHome.require(app: CheckHomeApp.folders)

var failed = 0, passed = 0
func check(_ name: String, _ ok: Bool) {
    if ok { passed += 1 } else { failed += 1; print("FAIL \(name)") }
}
func standard(_ p: String) -> String { (p as NSString).standardizingPath }
/// `path` as it may be printed: relative to `root`, else not at all.
func shown(_ path: String, in root: String, as mark: String) -> String {
    CheckHome.inside(path, root) ? mark + standard(path).dropFirst(standard(root).count) : "(outside: not printed)"
}
func underHome(_ name: String, _ path: String) {
    check("\(name) is under the throwaway home", CheckHome.inside(path, NSHomeDirectory()))
    print("  \(name): \(shown(path, in: NSHomeDirectory(), as: "~"))")
}

print("redirected to the throwaway home:")
underHome("NSHomeDirectory()", NSHomeDirectory())
underHome("FileManager.homeDirectoryForCurrentUser", FileManager.default.homeDirectoryForCurrentUser.path)
underHome("URL.homeDirectory", URL.homeDirectory.path)
underHome("~ expansion", ("~/sample" as NSString).expandingTildeInPath)
underHome("~name expansion", ("~\(NSUserName())/sample" as NSString).expandingTildeInPath)
underHome("NSHomeDirectoryForUser", NSHomeDirectoryForUser(NSUserName()) ?? "")
for (name, directory) in [("Application Support", FileManager.SearchPathDirectory.applicationSupportDirectory),
                          ("Caches", .cachesDirectory), ("Library", .libraryDirectory)] {
    underHome("FileManager's \(name)", FileManager.default.urls(for: directory, in: .userDomainMask).first?.path ?? "")
}
for (name, path) in CheckHomeApp.folders { underHome("the app's \(name)", path) }
for (name, url) in [("profiles.json", Files.profiles), ("settings.json", Files.settings), ("levels.json", Files.levels),
                    ("models.json", Files.models), ("updates.json", Files.updates), ("api-spend.json", Files.apiSpend),
                    ("panel.json", Files.panel), ("work folders", Files.work), ("Waiting on you", WaitingModel.Config().paths.root)] {
    underHome("the app's \(name)", url.path)
}

print("the checks' own temporary folder:")
let temporary = NSTemporaryDirectory()
check("NSTemporaryDirectory() is the checks' own", standard(temporary).hasSuffix("/T/" + CheckHome.temporaryName))
check("TMPDIR is that same folder", CheckHome.resolved(CheckHome.variable("TMPDIR")) == CheckHome.resolved(temporary))
for (name, path) in [("FileManager.temporaryDirectory", FileManager.default.temporaryDirectory.path),
                     ("screenshots", QCScreenshot.parent.path), ("page preview rules", QCHTMLPreview.rulesParent.path)] {
    check("\(name) is in the checks' temporary folder", CheckHome.inside(path, temporary))
    print("  \(name): \(shown(path, in: temporary, as: "<checks' temp>"))")
}

if ProcessInfo.processInfo.environment["QC_HOMEGUARD_LOAD"] != nil {
    print("not redirected, closed by the sandbox:")
    // the home the user database names (getpwuid): neither listed nor written
    let theirs = CheckHome.personsHome ?? ""
    let listing = opendir(theirs)
    if let listing { closedir(listing) }
    check("the person's home (getpwuid) can't be listed", !theirs.isEmpty && listing == nil)
    check("…nor written to (the Trash is in it)", access(theirs + "/.Trash", W_OK) != 0)
    // UserDefaults goes to the preferences service, which no home variable redirects
    check("the person's global preferences can't be read", (UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain) ?? [:]).isEmpty)
    check("another app's preferences can't be read",
          UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys") == nil
          && UserDefaults(suiteName: "com.apple.Terminal")?.dictionary(forKey: "Window Settings") == nil)
    // nor a name, size or date in it (a binary built under ~/Library would have to see that folder's own)
    if !CheckHome.inside(CheckHome.home ?? "", theirs + "/Library") {
        var seen = stat()
        check("nothing in it can be looked up either", lstat(theirs + "/Library", &seen) != 0 && errno == EPERM)
    }
    print("  getpwuid's home, the Trash and other apps' preferences: denied")

    // the Keychain's services and other apps: nothing can be asked of them (a look-up is all this does; nothing is sent)
    let anywhere = UnsafeMutableRawPointer(bitPattern: -2)          // RTLD_DEFAULT
    typealias LookUp = @convention(c) (mach_port_t, UnsafePointer<CChar>, UnsafeMutablePointer<mach_port_t>) -> kern_return_t
    typealias Denied = @convention(c) (pid_t, UnsafePointer<CChar>, Int32) -> Int32
    let lookUp = dlsym(anywhere, "bootstrap_look_up").map { unsafeBitCast($0, to: LookUp.self) }
    let bootstrap = dlsym(anywhere, "bootstrap_port")?.load(as: mach_port_t.self)
    for service in ["com.apple.SecurityServer", "com.apple.secd", "com.apple.securityd.xpc", "com.apple.security.agent"] {
        var port: mach_port_t = 0
        let said = lookUp.flatMap { l in bootstrap.map { l($0, service, &port) } }
        check("\(service) can't be reached", said == 1100)          // BOOTSTRAP_NOT_PRIVILEGED
    }
    let denied = dlsym(anywhere, "sandbox_check").map { unsafeBitCast($0, to: Denied.self) }
    check("no Apple event can be sent", denied?(getpid(), "appleevent-send", 0) == 1)
    print("  the Keychain's services and Apple events: denied")

    print("the store, on the sample files the script wrote:")
    check("profiles.json is the sample one", ProfileStore.shared.profiles.map(\.name) == ["Sample Person"])
    check("its Claude Code folder is the sample one", ClaudeFolder.account("~/.claude-sample")?.email == "sample@example.com")
    check("no other Claude Code folder is found", ClaudeFolder.found() == ["~/.claude-sample"])
    check("a setting is written under the throwaway home",
          Files.write(["checked": true], Files.settings) && CheckHome.inside(Files.settings.path, NSHomeDirectory()))
}

print(failed == 0 ? "homeguard: \(passed)/\(passed) passed" : "homeguard: \(failed) FAILED, \(passed) passed")
exit(failed == 0 ? 0 : 1)
