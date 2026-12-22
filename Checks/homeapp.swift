// The app's own and Claude Code's folders as the app's code resolves them, for the refusal of the suites that take the
// whole app (Checks/home.swift). Only paths are asked for: nothing is opened.

import ClaudeAuth
import Foundation

enum CheckHomeApp {
    static var folders: [(String, String)] {
        [("support folder", Files.folder.path),
         ("Claude Code folder", expand("~/.claude")),
         ("Claude Code record", ClaudeFolder.json("~/.claude")),
         ("Claude app folder", AppSessions.realRoot.path),
         ("sign-in locks", ClaudeSignIn.sharedLocks.path),
         ("folder for cl_audit's old quick chat settings", expand("~/Library/Application Support/usage-n-uf"))]
    }
}
