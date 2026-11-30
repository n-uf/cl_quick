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

import AppKit
import ClaudeAuth
import Runs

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
