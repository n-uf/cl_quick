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
                    ("work folders", Files.work), ("Waiting on you", WaitingModel.Config().paths.root)] {
    underHome("the app's \(name)", url.path)
}

print("the checks' own temporary folder:")
let temporary = NSTemporaryDirectory()
check("NSTemporaryDirectory() is the checks' own", standard(temporary).hasSuffix("/T/" + CheckHome.temporaryName))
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
    print("  getpwuid's home, the Trash and other apps' preferences: denied")

    print("the store, on the sample files the script wrote:")
    check("profiles.json is the sample one", ProfileStore.shared.profiles.map(\.name) == ["Sample Person"])
    check("its Claude Code folder is the sample one", ClaudeFolder.account("~/.claude-sample")?.email == "sample@example.com")
    check("no other Claude Code folder is found", ClaudeFolder.found() == ["~/.claude-sample"])
    check("a setting is written under the throwaway home",
          Files.write(["checked": true], Files.settings) && CheckHome.inside(Files.settings.path, NSHomeDirectory()))
}

print(failed == 0 ? "homeguard: \(passed)/\(passed) passed" : "homeguard: \(failed) FAILED, \(passed) passed")
exit(failed == 0 ? 0 : 1)
