// The checks of what cl_kit 26.11.10 handed to cl_quick, copied from cl_kit v26.11.9's suites (Checks/run.sh builds this file
// with the app's Engine, Accounts and the moved Sources, and quick_ui for the label; Checks/main.swift calls kitMovedChecks()):
//   - the claude finder and its programs' environment and output (v26.11.9 Checks/runs/main.swift, 4e and 4f's last two checks),
//   - get_usage's reading (ClaudeLimits; the same file, 4g), and the short ask that brings it (ShortAsk, once the kit's ClaudeAsk),
//   - AccountKey (D1 and D2) and the running claude's trail, "risk" (v26.11.9 Checks/auth/main.swift, 4b),
//   - the AddressKeyLabel's walk (v26.11.9 Checks/addressprivacy/main.swift).
// Sample data only: example.com addresses, zero-pattern ids, stand-in files and programs under QC_WORK; no real claude, no
// Keychain. Changed from the originals: the checks run in cl_quick's module (@testable only for quick_ui's label).

import AddressPrivacy
import AppKit
import ClaudeAuth
import Foundation
import ProfileCore
import Runs
import SwiftUI
@testable import quick_ui

func kitMovedChecks() {
    func ck(_ name: String, _ ok: Bool, _ got: @autoclosure () -> Any = "") { check("moved: " + name, ok, got()) }
    func uuid(_ n: Int) -> String { "00000000-0000-4000-8000-" + String(format: "%012d", n) }
    let fm = FileManager.default
    let base = (ProcessInfo.processInfo.environment["QC_WORK"] ?? NSTemporaryDirectory()) + "/kit-moved"
    try? fm.removeItem(atPath: base)
    try? fm.createDirectory(atPath: base, withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: base) }
    let home = base + "/home"
    try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)

    // ============ the claude finder: stand-in files in a throwaway home, every look a closure ============
    do {
        func make(_ path: String, _ text: String = "#!/bin/sh\n", mode: Int = 0o755) {
            try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            fm.createFile(atPath: path, contents: Data(text.utf8), attributes: [.posixPermissions: mode])
        }
        let places = ClaudeFinder.usualPlaces(home: home)
        ck("finder: the usual places, in their fixed order",
           places == ["/opt/homebrew/bin/claude", "/usr/local/bin/claude", home + "/.local/bin/claude", home + "/.claude/local/claude",
                      home + "/.npm-global/bin/claude", home + "/.bun/bin/claude"])
        var asked: [String] = []
        func lookup(_ candidates: [String], shell: String? = nil, more: [String] = [], npm: String? = nil, app: String? = nil) -> ClaudeFinder.Lookup {
            ClaudeFinder.Lookup(candidates: { asked.append("candidates"); return candidates }, shell: { asked.append("shell"); return shell },
                                more: { asked.append("more"); return more }, npmPrefix: { asked.append("npm"); return npm },
                                appCopy: { asked.append("app"); return app })
        }
        let local = home + "/.local/bin/claude", bun = home + "/.bun/bin/claude"
        make(local); make(bun)
        ck("finder: the first usual place there wins; nothing else is asked",
           ClaudeFinder.find(lookup: lookup([home + "/.npm-global/bin/claude", local, bun])) == ClaudeFound(path: local) && asked == ["candidates"])
        asked = []
        ck("finder: quick: only the usual places (no program run), never the app's copy",
           ClaudeFinder.find(quick: true, lookup: lookup([], shell: local, app: bun)) == nil && asked == ["candidates"])
        asked = []
        make(home + "/shell-claude")
        ck("finder: then what the login shell finds",
           ClaudeFinder.find(lookup: lookup([], shell: home + "/shell-claude", more: [bun])) == ClaudeFound(path: home + "/shell-claude")
           && asked == ["candidates", "shell"])
        let npmPrefix = home + "/npm-prefix"
        make(npmPrefix + "/bin/claude")
        ck("finder: then Volta and nvm, then npm's prefix (an alias from the shell says nothing)",
           ClaudeFinder.find(lookup: lookup([], shell: "claude: aliased", more: [home + "/nowhere"], npm: npmPrefix)) == ClaudeFound(path: npmPrefix + "/bin/claude"))
        ck("finder: last, the app's own copy, said so", ClaudeFinder.find(lookup: lookup([], app: bun)) == ClaudeFound(path: bun, fromApp: true))
        make(home + "/not-runnable", mode: 0o644)
        try? fm.createDirectory(atPath: home + "/a-folder", withIntermediateDirectories: true)
        ck("finder: never a file that can't run, a folder, or a relative path",
           !ClaudeFinder.isExecutable(home + "/not-runnable") && !ClaudeFinder.isExecutable(home + "/a-folder")
           && !ClaudeFinder.isExecutable("relative/claude") && ClaudeFinder.find(lookup: lookup([home + "/not-runnable"])) == nil)
        for v in ["v9.11.2", "v22.1.0", "v18.20.4"] { try? fm.createDirectory(atPath: home + "/.nvm/versions/node/\(v)/bin", withIntermediateDirectories: true) }
        ck("finder: Volta first, then nvm's newest node first",
           ClaudeFinder.nvmNodeBins(home: home).map { ($0 as NSString).deletingLastPathComponent.components(separatedBy: "/").last ?? "" }
             == ["v22.1.0", "v18.20.4", "v9.11.2"] && ClaudeFinder.morePlaces(home: home).first == home + "/.volta/bin/claude")
        // the app's copy: a Mach-O only, a finished download first, then the newest
        let support = home + "/Support"
        func copy(_ app: String, _ v: String, _ id: String, machO: Bool = true) -> String {
            let p = support + "/\(app)/claude-code/\(v)/\(id)/claude.app/Contents/MacOS/claude"
            try? fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            fm.createFile(atPath: p, contents: machO ? Data([0xCF, 0xFA, 0xED, 0xFE, 0, 0]) : Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
            return p
        }
        let script = copy("Claude", "2.1.400", "s", machO: false)
        ck("finder: a script in the app's folder is never taken", ClaudeFinder.appCopy(support: support) == nil && !ClaudeFinder.isMachO(script))
        let old = copy("Claude", "2.1.300", "a"), newest = copy("Claude", "2.1.320", "b")
        ck("finder: the newest Mach-O copy", ClaudeFinder.appCopy(support: support) == newest)
        fm.createFile(atPath: (old as NSString).deletingLastPathComponent + "/../../../../a.verified", contents: Data())
        ck("finder: a finished download (.verified) before a newer unfinished one", ClaudeFinder.appCopy(support: support) == old)
        ck("finder: the finder's programs: no trailing \":\" without a PATH, absolute entries only, no provider variable",
           ClaudeFinder.lookupEnvironment([:], path: "/opt/sample/bin")["PATH"] == "/opt/sample/bin:/usr/bin:/bin"
           && ClaudeFinder.lookupEnvironment(["PATH": "rel::/sbin"], path: "/opt/sample/bin")["PATH"] == "/opt/sample/bin:/usr/bin:/bin:/sbin"
           && ClaudeFinder.lookupEnvironment(["ANTHROPIC_API_KEY": "made-up"], path: nil)["ANTHROPIC_API_KEY"] == nil)
        // a finder program's output is taken only whole: one cut at the cap (1 MB) is no answer
        ck("finder: the output of its programs: taken when whole, never when cut at the cap",
           ClaudeFinder.output("/bin/sh", ["-c", "echo /opt/sample/bin/claude"], environment: [:], timeout: 5) == "/opt/sample/bin/claude"
           && ClaudeFinder.output("/bin/sh", ["-c", "head -c 1200000 /dev/zero | tr '\\0' a"], environment: ["PATH": "/usr/bin:/bin"], timeout: 10) == nil)
    }

    // ============ get_usage's reading: a stand-in claude answers, the ask hands the response back, Limits reads it ============
    do {
        let work = base + "/ask-work"
        try? fm.createDirectory(atPath: work, withIntermediateDirectories: true)
        let initialize = #"{"type":"control_response","response":{"subtype":"success","request_id":"ask-1","response":{"account":{"email":"wu@example.com","organization":"Example Team","subscriptionType":"max"}}}}"#
        let usage = #"{"type":"control_response","response":{"subtype":"success","request_id":"ask-2","response":{"rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":142.5,"resets_at":"2026-11-12T18:00:00.123456Z","locked_reason":null},"seven_day":{"utilization":68,"resets_at":"2026-11-14T09:00:00Z","locked_reason":"weekly_limit"}}}}}"#
        let path = home + "/claude-answers"
        let body = """
            #!/bin/sh
            echo '{"type":"system","subtype":"init"}'
            while IFS= read -r line; do
              case "$line" in
                *'"initialize"'*) printf '%s\\n' '\(initialize)' ;;
                *'"get_usage"'*) printf '%s\\n' '\(usage)' ;;
              esac
            done

            """
        fm.createFile(atPath: path, contents: Data(body.utf8), attributes: [.posixPermissions: 0o755])
        let env = ClaudeEnvironment.make(["HOME": home, "PATH": "/usr/bin:/bin"], claude: path, configDir: home + "/.claude-work")
        let a = ShortAsk.ask(claude: path, environment: env, folder: work, limits: true, timeout: 10)
        let limits = a.limits
        ck("get_usage: answered, read from the reply", a.end == .answered && limits != nil && !a.limitsRefused, a)
        ck("short ask: …and who it is, its named fields only", a.account == ["email": "wu@example.com", "organization": "Example Team"], a)
        ck("get_usage: clamped to 100, any fraction of a second read, a lock seen",
           limits?.available == true && limits?.fiveHour?.used == 100 && limits?.fiveHour?.locked == false
           && limits?.fiveHour?.resets == ClaudeLimits.isoDate("2026-11-12T18:00:00Z")
           && limits?.week == ClaudeLimits.Window(used: 68, resets: ClaudeLimits.isoDate("2026-11-14T09:00:00Z"), locked: true, reason: "weekly_limit"), limits as Any)
        ck("get_usage: not available only when it says so; rate limits null alone is an empty answer",
           ClaudeLimits.read(["rate_limits": NSNull(), "rate_limits_available": false]).available == false
           && ClaudeLimits.read(["rate_limits": NSNull()]).available && ClaudeLimits.read([:]).available)
        // who alone: `get_usage` is not sent at all
        let who = ShortAsk.ask(claude: path, environment: env, folder: work, timeout: 10)
        ck("short ask: who alone, with no limits asked for", who.end == .answered && who.account?["email"] == "wu@example.com" && who.limits == nil && !who.limitsRefused, who)
        // the other replies: an error answer, no reply at all, and a line longer than is read: never limits
        let refuses = home + "/claude-refuses", large = home + "/claude-large", silentUsage = home + "/claude-no-usage"
        let ends = home + "/claude-ends", deaf = home + "/claude-deaf"
        let refusesBody = """
            #!/bin/sh
            while IFS= read -r line; do
              case "$line" in
                *'"initialize"'*) printf '%s\\n' '\(initialize)' ;;
                *'"get_usage"'*) echo '{"type":"control_response","response":{"subtype":"error","request_id":"ask-2","error":"not allowed"}}' ;;
              esac
            done

            """
        // a line over lineMax (1 MB), then one that isn't: the first is dropped whole, the second read
        let largeBody = """
            #!/bin/sh
            pad=$(head -c 1200000 /dev/zero | tr '\\0' a)
            while IFS= read -r line; do
              case "$line" in
                *'"initialize"'*) printf '%s\\n' '\(initialize)' ;;
                *'"get_usage"'*) printf '%s\\n' '{"type":"control_response","response":{"subtype":"success","request_id":"ask-2","response":{"rate_limits_available":false,"pad":"'"$pad"'"}}}'
                                  printf '%s\\n' '\(usage)' ;;
              esac
            done

            """
        // ends with half an answer; and one that answers nothing and hears neither its input's end nor SIGTERM
        let endsBody = """
            #!/bin/sh
            IFS= read -r line
            printf '%s' '\(initialize)'

            """
        let deafBody = """
            #!/bin/sh
            trap '' TERM
            i=0
            while [ $i -lt 300 ]; do sleep 0.1; i=$((i + 1)); done

            """
        let noUsageBody = """
            #!/bin/sh
            while IFS= read -r line; do
              case "$line" in
                *'"initialize"'*) printf '%s\\n' '\(initialize)' ;;
              esac
            done

            """
        for (p, b) in [(refuses, refusesBody), (large, largeBody), (silentUsage, noUsageBody), (ends, endsBody), (deaf, deafBody)] {
            fm.createFile(atPath: p, contents: Data(b.utf8), attributes: [.posixPermissions: 0o755])
        }
        let r = ShortAsk.ask(claude: refuses, environment: env, folder: work, limits: true, timeout: 10)
        ck("get_usage: an error reply is an answer, and no limits", r.end == .answered && r.limitsRefused && r.limits == nil, r)
        let big = ShortAsk.ask(claude: large, environment: env, folder: work, limits: true, timeout: 10)
        ck("short ask: a line over a megabyte is dropped whole, and the one after it read", big.end == .answered && big.limits?.available == true && big.limits?.week?.used == 68, big)
        let none = ShortAsk.ask(claude: silentUsage, environment: env, folder: work, limits: true, timeout: 2, grace: 0.5)
        ck("get_usage: no reply is no limits, the time ran out", none.end == .timedOut && none.limits == nil && !none.limitsRefused && none.account != nil, none)
        let ended = ShortAsk.ask(claude: ends, environment: env, folder: work, limits: true, timeout: 10)
        ck("short ask: a claude that ends first: what it said (its last line without an end too) is kept, and it is said so", ended.end == .exited && ended.account?["email"] == "wu@example.com" && ended.limits == nil, ended)
        let began = Date()
        let stopped = ShortAsk.ask(claude: deaf, environment: env, folder: work, timeout: 0.5, grace: 0.3)
        ck("short ask: one that hears nothing is killed, soon", stopped.end == .timedOut && stopped.account == nil && Date().timeIntervalSince(began) < 4, Date().timeIntervalSince(began))
        ck("short ask: no such claude, or no folder to run it in, is said", ShortAsk.ask(claude: home + "/nowhere", environment: env, folder: work).end == .couldNotStart
           && ShortAsk.ask(claude: path, environment: env, folder: work + "/none").end == .couldNotStart)
        // `initialize` without a model list names the account all the same; with neither, it isn't an answer that names nobody
        func heard(_ response: String) -> [String: String]? {
            var x = ShortAsk.Answer(end: .exited)
            ShortAsk.read(Data(#"{"type":"control_response","response":{"subtype":"success","request_id":"ask-1","response":\#(response)}}"#.utf8), into: &x)
            return x.account
        }
        ck("short ask: who it is, with or without a model list", heard(#"{"models":[{"value":"haiku"}],"account":{"email":"sample@example.com"}}"#) == ["email": "sample@example.com"]
           && heard(#"{"account":{"email":"sample@example.com"}}"#) == ["email": "sample@example.com"] && heard(#"{"models":[]}"#) == [:] && heard(#"{"commands":[]}"#) == nil)
        ck("get_usage: ISO dates: an offset, a fraction dropped, words never",
           ClaudeLimits.isoDate("2026-11-12T18:00:00+01:00") != nil && ClaudeLimits.isoDate("2026-11-12T18:00:00.5Z") == ClaudeLimits.isoDate("2026-11-12T18:00:00Z")
           && ClaudeLimits.isoDate("soon") == nil)
    }

    // ============ AccountKey (D1, D2) and the running claude's trail ("risk") ============
    // Samples: wu@example.com with a personal plan and a Team seat (one address, one account id, two organisations), and
    // zedekiah@example.com. Ids are zero-pattern; nothing real is read.
    do {
        let wuID = uuid(101), zedID = uuid(102), personal = uuid(151), team = uuid(152)
        let wuPersonal = SignedInAccount(accountID: wuID, email: "wu@example.com", organizationID: personal,
                                         organizationName: "Wu Personal", plan: "Max", origin: .record)
        let wuTeam = SignedInAccount(accountID: wuID, email: "wu@example.com", organizationID: team,
                                     organizationName: "Example Team", plan: "Team", origin: .record)
        let zed = SignedInAccount(accountID: zedID, email: "zedekiah@example.com", organizationID: uuid(153),
                                  organizationName: "Zed Org", plan: "Pro", origin: .record)
        /// A running claude's `initialize` account, as it says it (an address and maybe its organisation's name; no ids).
        func word(_ email: String, _ org: String?) -> SignedInAccount {
            var a: [String: Any] = ["email": email]
            if let org { a["organization"] = org }
            return SignedInAccount.process(a)!
        }

        // D1 · a saved key: the address stands in until the id is known
        let addressOnly = SignedInAccount.record(["emailAddress": "wu@example.com"])
        let placeholder = AccountKey(addressOnly!)
        ck("D1: a saved key with no id yet: the address stands in, seat not known",
           placeholder?.account == "email:wu@example.com" && placeholder?.isPlaceholder == true && placeholder?.seatKnown == false)
        let upgraded = placeholder?.upgraded(with: wuTeam)
        ck("D1: the placeholder is upgraded in place once the id appears; the seat stays not known (the first seen isn't the numbers')",
           upgraded == AccountKey(account: wuID) && upgraded?.isPlaceholder == false && upgraded?.seatKnown == false)
        ck("D1: never upgraded with another account's id", placeholder?.upgraded(with: zed) == nil)
        ck("D1: a key's id in its normal form",
           AccountKey(SignedInAccount(accountID: wuID.uppercased(), email: "WU@example.com", origin: .record))?.account == wuID)

        // D2 · a personal plan and a Team seat on one address are two seats
        ck("D2: two saved keys, (account id, organisation)", AccountKey(wuPersonal) != AccountKey(wuTeam) && AccountKey(wuTeam)?.text == wuID + "|" + team)
        ck("D2: a key with no seat isn't given the first seat seen on its account: it stays apart",
           AccountKey(account: wuID).upgraded(with: wuTeam) == AccountKey(account: wuID)
           && AccountKey(account: wuID).upgraded(with: wuPersonal) == AccountKey(account: wuID))
        ck("D2: ...only when the caller says the numbers' own source named that seat; a seat's key never moves to the other seat",
           AccountKey(account: wuID).upgraded(with: wuTeam, seatOfTheNumbers: true) == AccountKey(wuTeam)
           && AccountKey(wuPersonal)?.upgraded(with: wuTeam, seatOfTheNumbers: true) == nil)
        ck("a key as written: case doesn't count",
           AccountKey(account: wuID.uppercased(), organization: team.uppercased()) == AccountKey(wuTeam)
           && AccountKey(text: AccountKey(wuTeam)!.text.uppercased()) == AccountKey(wuTeam))
        let savedUpper = Data(#"{"account":"\#(wuID.uppercased())","organization":"\#(team.uppercased())"}"#.utf8)
        ck("a saved key read back: in lower case, its round trip unchanged",
           (try? JSONDecoder().decode(AccountKey.self, from: savedUpper)) == AccountKey(wuTeam)
           && (try? JSONDecoder().decode(AccountKey.self, from: JSONEncoder().encode(placeholder!))) == placeholder)
        // a key with an id holds no address: the address the app saved beside it is added for the comparison
        let teamKey = AccountKey(wuTeam)!
        ck("identity(email:): the saved address beside an id key; an empty one is none; a placeholder keeps its own",
           teamKey.identity.email == nil && teamKey.identity(email: "wu@example.com").email == "wu@example.com"
           && teamKey.identity(email: "wu@example.com").accountID == wuID && teamKey.identity(email: " ").email == nil
           && placeholder!.identity(email: "zedekiah@example.com").email == "wu@example.com")
        ck("match(_:email:): a running claude's word (no id) compared with an id key by its saved address; the organisation by name where the key keeps one",
           teamKey.match(word("wu@example.com", "Example Team")) == .different
           && teamKey.match(word("wu@example.com", "Example Team"), email: "wu@example.com") == .seatNotKnown
           && teamKey.match(word("zedekiah@example.com", "Example Team"), email: "wu@example.com") == .different
           && AccountKey(account: wuID, organization: AccountKey.namePrefix + "example team")
                .match(word("WU@example.com", "EXAMPLE TEAM"), email: "wu@example.com") == .seat)
        ck("D2: a name placeholder becomes the organisation's id for the same seat, never for the other",
           AccountKey(account: AccountKey.addressPrefix + "wu@example.com", organization: AccountKey.namePrefix + "example team")
             .upgraded(with: wuTeam) == AccountKey(wuTeam)
           && AccountKey(account: wuID, organization: AccountKey.namePrefix + "example team").upgraded(with: wuPersonal) == nil)
        ck("D2: a key's text reads back, '|' and '%' escaped",
           AccountKey(text: AccountKey(wuTeam)!.text) == AccountKey(wuTeam) && AccountKey(text: placeholder!.text) == placeholder
           && AccountKey(text: AccountKey(account: "email:a|b%c@example.com", organization: "name:x|y").text)
              == AccountKey(account: "email:a|b%c@example.com", organization: "name:x|y")
           && AccountKey(text: "") == nil && AccountKey(text: "a|b|c") == nil)

        // risk · a sign-in under a running claude: the file names the new account before the process stops
        var chat = ProcessTrail(launchedOn: wuPersonal)
        chat.said(word("wu@example.com", "Wu Personal"))
        ck("risk: the word on the seat it started on takes the launch record's ids and organisation id",
           chat.verified?.accountID == wuID && chat.verified?.organizationID == personal && chat.verified?.origin == .process)
        let under = FolderSignIn.answer(record: zed, trail: chat)
        ck("risk: a sign-in to zedekiah under a running claude on wu: differs, the numbers wu's (with its ids), never zedekiah's",
           under.verdict == .differs && under.numbersBelongTo?.accountID == wuID && under.numbersBelongTo?.organizationID == personal)
        ck("risk: a switch to the Team seat on the same address under it: differs, the numbers stay the personal plan's",
           FolderSignIn.answer(record: wuTeam, trail: chat).verdict == .differs
           && FolderSignIn.answer(record: wuTeam, trail: chat).numbersBelongTo?.organizationID == personal)

        // risk · personal plus Team on one address, the process started just after a sign-in landed
        var early = ProcessTrail(launchedOn: wuPersonal)
        early.said(word("wu@example.com", "Example Team"))
        ck("risk: a word on another seat than the launch record takes nothing from it",
           early.verified?.accountID == nil && early.verified?.organizationID == nil && early.verified?.plan == nil)
        ck("risk: ...and once the record names the Team seat, the two agree on it",
           FolderSignIn.answer(record: wuTeam, trail: early).verdict == .verified
           && FolderSignIn.answer(record: wuTeam, trail: early).numbersBelongTo?.organizationID == team)

        // risk · one-sided organisation: same address, seat not known, nothing borrowed
        var unnamed = ProcessTrail(launchedOn: wuTeam)
        unnamed.said(word("wu@example.com", nil))
        let oneSided = FolderSignIn.answer(record: wuTeam, trail: unnamed)
        ck("risk: a word with no organisation against a Team seat's record: seat not known, no plan or ids taken",
           oneSided.verdict == .seatNotKnown && oneSided.numbersBelongTo?.organizationID == nil && oneSided.numbersBelongTo?.plan == nil)
        ck("risk: ...its numbers keyed as a seat not known, never onto both seats", AccountKey(oneSided.numbersBelongTo!)?.seatKnown == false)

        // risk · an organisation renamed while the process runs keeps its numbers
        var renamed = ProcessTrail(launchedOn: wuTeam)
        renamed.said(word("wu@example.com", "Example Team"))
        var wuTeamRenamed = wuTeam; wuTeamRenamed.organizationName = "Example Team Renamed"
        ck("risk: renamed while it runs: the launch organisation id says it is the same seat, the numbers stay",
           FolderSignIn.answer(record: wuTeamRenamed, trail: renamed).verdict == .verified
           && FolderSignIn.answer(record: wuTeamRenamed, trail: renamed).numbersBelongTo?.organizationID == team)
        ck("risk: ...which the word alone, without its trail, can't tell",
           FolderSignIn.answer(record: wuTeamRenamed, verified: word("wu@example.com", "Example Team")).verdict == .differs)

        // risk · a process that said nothing is trusted only while the record names the seat it started on
        var silent = ProcessTrail(launchedOn: wuPersonal)
        silent.said(SignedInAccount.process(["apiProvider": "firstParty"]))
        silent.said(wuPersonal)
        ck("risk: a word naming nobody, or a record passed for one, isn't a word", silent.word == nil && silent.verified == nil)
        var rewritten = wuPersonal; rewritten.plan = "Max 20x"
        let unchanged = FolderSignIn.answer(record: rewritten, trail: silent)
        ck("risk: silent, the record rewritten for the same seat: its numbers the record's",
           unchanged.verdict == .guessed && unchanged.numbersBelongTo == rewritten)
        let moved = FolderSignIn.answer(record: zed, trail: silent)
        ck("risk: silent, the record changed to zedekiah since its launch: its numbers are no one's",
           moved.verdict == .guessed && moved.account == zed && moved.numbersBelongTo == nil)
        ck("risk: ...nor after a switch to the other seat, a sign-out, or with nobody named at its launch",
           FolderSignIn.answer(record: wuTeam, trail: silent).numbersBelongTo == nil && FolderSignIn.answer(record: nil, trail: silent).numbersBelongTo == nil
           && FolderSignIn.answer(record: wuPersonal, trail: ProcessTrail(launchedOn: nil)).numbersBelongTo == nil)
    }

    // ============ AddressKeyLabel: its walk, "hidden address" and never the address ============
    do {
        let one = "zed.sample@example.com"
        /// The pieces of an address a candidate match could use: the local part, the domain, each word of three letters or
        /// more (".com" is the stand-in's own ending, so "com" is no piece).
        func parts(_ a: String) -> [String] {
            let at = a.firstIndex(of: "@")!
            var out = [String(a[..<at]), String(a[a.index(after: at)...])]
            out += a.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            return out.filter { $0.count >= 3 && $0 != "com" }
        }
        func leaks(_ s: String, of a: String) -> Bool {
            parts(a).contains { s.contains($0) } || s.contains(String(a.prefix(1)) + "@") || s.contains("•")
        }
        func labels(of element: Any, depth: Int = 0) -> [String] {
            guard depth < 14, let o = element as? NSAccessibilityProtocol else { return [] }
            var out: [String] = []
            if let l = o.accessibilityLabel(), !l.isEmpty { out.append(l) }
            if let v = o.accessibilityValue() as? String, !v.isEmpty { out.append(v) }
            for c in (o.accessibilityChildren() ?? []) { out += labels(of: c, depth: depth + 1) }
            return out
        }
        func walk<V: View>(_ v: V) -> [String] {
            MainActor.assumeIsolated {
                let host = NSHostingView(rootView: v.frame(width: 420, height: 80))
                let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 80), styleMask: [.borderless], backing: .buffered, defer: true)     // never shown
                win.contentView = host
                host.layoutSubtreeIfNeeded()
                return labels(of: host)
            }
        }
        if #available(macOS 14, *) {
            MainActor.assumeIsolated { AddressPrivacy.shared.apply(blur: true) }
            let key = walk(MainActor.assumeIsolated { AddressKeyLabel(title: "Try again as ", address: one, privacy: .shared) })
            // SwiftUI builds its accessibility tree only for an assistive client (VoiceOver); a headless check has none, so the
            // walk of a SwiftUI view finds nothing here. When the tree IS exposed the walk is asserted; otherwise what the view
            // declares (the label string it attaches, which the walk would read) is.
            if !key.isEmpty {
                ck("AddressKeyLabel (SwiftUI walk): a key's label says its words and 'hidden address', never the address",
                   key.contains { $0.contains("Try again as hidden address") } && !key.contains { leaks($0, of: one) }, key)
            } else {
                ck("AddressKeyLabel (declared): a key's label speaks its words with 'hidden address', never the address",
                   ("Try again as " + BlurredAddress.spoken(address: one, blur: true)) == "Try again as hidden address"
                   && !leaks(BlurredAddress.spoken(address: one, blur: true), of: one))
            }
        }
    }
}
