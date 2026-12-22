// The refusal every check binary that holds app code makes first, before anything of the app is used (Checks/home.sh is
// the other half: it runs the binary in a throwaway home; home_lint holds the suites to both). It goes by where the
// binary itself is, not by any variable: build/checks/<name> may only run with build/checks/home/<name> as its home.
// Nothing of the person's is read here, and no path is printed.

import Darwin
import Foundation
import MachO

enum CheckHome {
    /// The checks' own temporary folder (Checks/home.sh names the same), apart from the installed app's.
    static let temporaryName = "clq-checks"

    /// Stops the run (exit 4) unless it is in its throwaway home. `app`: the app's own folders as its code resolves them
    /// (Checks/homeapp.swift), asked only once the home itself holds. `namedAccount`: Checks/ask.sh and real.sh only, for a
    /// run on the folder the person named (check_run_named_account).
    static func require(app: @autoclosure () -> [(String, String)] = [], namedAccount: Bool = false) {
        if namedAccount, let folder = getenv("QC_REAL_ACCOUNT"), folder.pointee != 0 { return }
        guard let why = refusal(app: app) else { return }
        FileHandle.standardError.write(Data("refusing to run: \(why). Run it through its Checks/*.sh: a throwaway home, sample data only.\n".utf8))
        exit(4)
    }

    /// The home this binary must have; nil when it isn't in a build/checks folder.
    static var home: String? {
        var size = UInt32(0)
        _ = _NSGetExecutablePath(nil, &size)
        var buffer = [CChar](repeating: 0, count: Int(size))
        guard _NSGetExecutablePath(&buffer, &size) == 0 else { return nil }
        let binary = resolved(String(cString: buffer))
        let folder = (binary as NSString).deletingLastPathComponent
        guard folder.hasSuffix("/build/checks") else { return nil }
        return folder + "/home/" + (binary as NSString).lastPathComponent
    }

    static func resolved(_ path: String) -> String {
        guard let real = realpath(path, nil) else { return (path as NSString).standardizingPath }
        defer { free(real) }
        return String(cString: real)
    }

    static func inside(_ path: String, _ folder: String) -> Bool {
        let p = (path as NSString).standardizingPath, f = (folder as NSString).standardizingPath
        return p == f || p.hasPrefix(f + "/")
    }

    /// The person's home as the user database says it: what no variable redirects.
    static var personsHome: String? { getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } }

    static func variable(_ name: String) -> String { getenv(name).map { String(cString: $0) } ?? "" }

    /// Why this run may not go on; nil when it may.
    static func refusal(app: () -> [(String, String)]) -> String? {
        guard let home else { return "the binary isn't in a build/checks folder" }
        for (name, value) in [("HOME", variable("HOME")), ("CFFIXED_USER_HOME", variable("CFFIXED_USER_HOME")),
                              ("the home Foundation resolves", NSHomeDirectory())] where value.isEmpty || resolved(value) != home {
            return "\(name) isn't this suite's throwaway home"
        }
        // TMPDIR first, as it was handed over: asking Foundation for the temporary folder rewrites it in this process, and a
        // program that never asks (a shell, a stand-in) keeps what it was given
        let given = variable("TMPDIR")
        guard !given.isEmpty, resolved(given).hasSuffix("/T/" + temporaryName) else { return "TMPDIR isn't the checks' own temporary folder" }
        guard resolved(NSTemporaryDirectory()).hasSuffix("/T/" + temporaryName) else { return "the temporary folder isn't the checks' own" }
        // the sandbox: the person's home can't even be listed (nothing of it is read)
        if let theirs = personsHome, let listing = opendir(theirs) {
            closedir(listing)
            return "the sandbox isn't on: the person's home can be read"
        }
        for (name, path) in app() where !inside(path, NSHomeDirectory()) {
            return "the app's \(name) isn't under the throwaway home"
        }
        return nil
    }
}
