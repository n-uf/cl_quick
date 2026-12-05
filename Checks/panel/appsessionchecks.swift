// The Claude app's session lookup (Sources/AppSessions.swift): Claude Code's session id to the app's `local_` id, read from sample
// files in a throwaway folder under build/ (the root the reader takes), with sample ids only. No real Claude folder is read, no URL
// is opened and no app is activated.
//   (called from Checks/panel/main.swift)

import Foundation

func appSessionsChecks() {
    let fm = FileManager.default
    // under build/checks (next to this binary); the system's temporary folder when that can't be written
    let here = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    let base = fm.isWritableFile(atPath: here.path) ? here : fm.temporaryDirectory
    let root = base.appendingPathComponent("appsessions-\(UUID().uuidString.prefix(8))")
    try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let dir = root.appendingPathComponent("claude-code-sessions")
    func put(_ id: String, _ json: String, in sub: String = "aa/bb", name: String? = nil) {
        let d = dir.appendingPathComponent(sub)
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        fm.createFile(atPath: d.appendingPathComponent((name ?? id) + ".json").path, contents: Data(json.utf8))
    }
    func rec(_ id: String, cli: String?, last: String? = nil, archived: Bool? = false, at: Int? = nil, extra: String = "") -> String {
        var f = ["\"sessionId\":\"\(id)\""]
        if let cli { f.append("\"cliSessionId\":\"\(cli)\"") }
        if let last { f.append("\"lastAssistantCliSessionId\":\"\(last)\"") }
        if let archived { f.append("\"isArchived\":\(archived)") }
        if let at { f.append("\"lastActivityAt\":\(at)") }
        if !extra.isEmpty { f.append(extra) }
        return "{" + f.joined(separator: ",") + "}"
    }
    func find(_ s: String) -> AppSessions.Found { AppSessions.find(cliSession: s, root: root) }

    // nothing there yet: not found (no folder is no surprise)
    check("appsessions: no claude-code-sessions folder: not found", find("cli-1") == .none)

    put("local_alpha-1", rec("local_alpha-1", cli: "cli-1", extra: "\"mcpServers\":{\"x\":{\"env\":{\"TOKEN\":\"sample\"}}}"))
    put("local_beta-2", rec("local_beta-2", cli: "cli-old", last: "cli-2"), in: "cc/dd")
    check("appsessions: a match on cliSessionId", find("cli-1") == .live("local_alpha-1"), "\(find("cli-1"))")
    check("appsessions: a match on lastAssistantCliSessionId", find("cli-2") == .live("local_beta-2"), "\(find("cli-2"))")
    check("appsessions: the old cliSessionId of that session matches too", find("cli-old") == .live("local_beta-2"))
    check("appsessions: no match: not found", find("cli-9") == .none && find("") == .none && find("local_alpha-1") == .none)

    // several matches: the latest live one; an archived one never wins
    put("local_old-3", rec("local_old-3", cli: "cli-3", at: 1_000))
    put("local_new-3", rec("local_new-3", cli: "cli-x", last: "cli-3", at: 2_000), in: "ee/ff")
    put("local_arch-3", rec("local_arch-3", cli: "cli-3", archived: true, at: 3_000), in: "ee/gg")
    put("local_none-3", rec("local_none-3", cli: "cli-3"), in: "ee/hh")
    check("appsessions: several matches: the most recent live one by lastActivityAt (an archived newer one is skipped)", find("cli-3") == .live("local_new-3"), "\(find("cli-3"))")

    put("local_arch-4", rec("local_arch-4", cli: "cli-4", archived: true))
    check("appsessions: only an archived session: archived", find("cli-4") == .archived, "\(find("cli-4"))")
    put("local_live-4", rec("local_live-4", cli: "cli-4", archived: nil), in: "ee/ii")
    check("appsessions: an archived one and a live one: the live one (a missing isArchived is not archived)", find("cli-4") == .live("local_live-4"))

    // files that are skipped
    put("local_bad-5", "{ this is not json cli-5", in: "ff/aa")
    check("appsessions: a malformed file is skipped", find("cli-5") == .none)
    put("local_big-6", rec("local_big-6", cli: "cli-6", extra: "\"pad\":\"" + String(repeating: "x", count: AppSessions.sizeCap) + "\""), in: "ff/bb")
    check("appsessions: a file over the size cap is skipped", find("cli-6") == .none)
    put("local_other-7", rec("local_zzz-7", cli: "cli-7"), in: "ff/cc")
    check("appsessions: a file whose sessionId isn't its name is skipped", find("cli-7") == .none)
    put("local_tilde-8", rec("local_tilde-8", cli: "cli-8"), in: "ff/dd", name: "notes-local_tilde-8")
    put("local_tilde-9", rec("local_tilde-9", cli: "cli-9"), in: "ff")                    // one level too shallow
    put("local_deep-10", rec("local_deep-10", cli: "cli-10"), in: "ff/dd/ee")             // one level too deep
    check("appsessions: only claude-code-sessions/*/*/local_*.json is read", find("cli-8") == .none && find("cli-9") == .none && find("cli-10") == .none)
    put("local_types-11", "{\"sessionId\":\"local_types-11\",\"cliSessionId\":\"cli-11\",\"isArchived\":\"no\",\"lastActivityAt\":\"yesterday\"}", in: "ff/ee")
    check("appsessions: odd field types read as missing, not as a failure", find("cli-11") == .live("local_types-11"))
    // a file elsewhere in the folder is never read
    try? fm.createDirectory(at: root.appendingPathComponent("Local Storage"), withIntermediateDirectories: true)
    fm.createFile(atPath: root.appendingPathComponent("Local Storage/local_x.json").path, contents: Data(rec("local_x", cli: "cli-12").utf8))
    fm.createFile(atPath: root.appendingPathComponent("local_y.json").path, contents: Data(rec("local_y", cli: "cli-12").utf8))
    check("appsessions: a file outside claude-code-sessions is never read", find("cli-12") == .none)

    // the size cap is strict: a file of exactly the cap is read, one byte more is skipped
    func padded(_ id: String, cli: String, total: Int) -> String {
        let base = rec(id, cli: cli, extra: "\"pad\":\"\"")
        return rec(id, cli: cli, extra: "\"pad\":\"" + String(repeating: "x", count: total - base.utf8.count) + "\"")
    }
    put("local_cap-20", padded("local_cap-20", cli: "cli-20", total: AppSessions.sizeCap), in: "ff/gg")
    put("local_cap-21", padded("local_cap-21", cli: "cli-21", total: AppSessions.sizeCap + 1), in: "ff/gg")
    check("appsessions: a file of exactly the size cap is read, one byte over is skipped", find("cli-20") == .live("local_cap-20") && find("cli-21") == .none, "\(find("cli-20")) \(find("cli-21"))")

    // links are never followed: a file link to a target outside, and a folder link to a folder that holds a matching record
    let outside = root.appendingPathComponent("outside")
    try? fm.createDirectory(at: outside, withIntermediateDirectories: true)
    fm.createFile(atPath: outside.appendingPathComponent("local_link-14.json").path, contents: Data(rec("local_link-14", cli: "cli-14").utf8))
    let linkDir = dir.appendingPathComponent("gg/aa")
    try? fm.createDirectory(at: linkDir, withIntermediateDirectories: true)
    try? fm.createSymbolicLink(at: linkDir.appendingPathComponent("local_link-14.json"), withDestinationURL: outside.appendingPathComponent("local_link-14.json"))
    check("appsessions: a symlinked local_*.json whose target is outside the folder is skipped", find("cli-14") == .none, "\(find("cli-14"))")
    let real = root.appendingPathComponent("elsewhere")
    try? fm.createDirectory(at: real, withIntermediateDirectories: true)
    fm.createFile(atPath: real.appendingPathComponent("local_dirlink-15.json").path, contents: Data(rec("local_dirlink-15", cli: "cli-15").utf8))
    try? fm.createDirectory(at: dir.appendingPathComponent("gg"), withIntermediateDirectories: true)
    try? fm.createSymbolicLink(at: dir.appendingPathComponent("gg/bb"), withDestinationURL: real)
    check("appsessions: a symlinked <b> folder whose target holds a matching record is skipped", find("cli-15") == .none, "\(find("cli-15"))")
    try? fm.createSymbolicLink(at: dir.appendingPathComponent("hh"), withDestinationURL: real.deletingLastPathComponent())   // a symlinked <a> folder
    check("appsessions: a symlinked <a> folder is skipped too", find("cli-15") == .none)

    // ties are settled by the id, never by the order the folder lists
    put("local_tie-b", rec("local_tie-b", cli: "cli-16", at: 5_000), in: "ii/aa")
    put("local_tie-a", rec("local_tie-a", cli: "cli-16", at: 5_000), in: "ii/bb")
    put("local_tie-c", rec("local_tie-c", cli: "cli-16", at: 4_000), in: "ii/cc")
    check("appsessions: equal lastActivityAt: the greater id wins", find("cli-16") == .live("local_tie-b"), "\(find("cli-16"))")
    put("local_none-b", rec("local_none-b", cli: "cli-17"), in: "ii/aa")
    put("local_none-a", rec("local_none-a", cli: "cli-17"), in: "ii/bb")
    check("appsessions: no lastActivityAt on either: the greater id wins", find("cli-17") == .live("local_none-b"), "\(find("cli-17"))")
    put("local_dated-0", rec("local_dated-0", cli: "cli-17", at: 1), in: "ii/cc")
    check("appsessions: a file with a lastActivityAt beats ones without, whatever the ids", find("cli-17") == .live("local_dated-0"), "\(find("cli-17"))")
    put("local_null-22", "{\"sessionId\":\"local_null-22\",\"cliSessionId\":\"cli-22\",\"isArchived\":false,\"lastActivityAt\":null}", in: "jj/aa")
    check("appsessions: a null lastActivityAt is a live match, counted as oldest", find("cli-22") == .live("local_null-22"))
    put("local_frac-a", rec("local_frac-a", cli: "cli-23", at: nil, extra: "\"lastActivityAt\":1500.25"), in: "jj/bb")
    put("local_frac-b", "{\"sessionId\":\"local_frac-b\",\"cliSessionId\":\"cli-23\",\"lastActivityAt\":1500.75}", in: "jj/cc")
    check("appsessions: a lastActivityAt that isn't a whole number is compared as the number it is", find("cli-23") == .live("local_frac-b"), "\(find("cli-23"))")
    put("local_nosid-24", "{\"cliSessionId\":\"cli-24\",\"isArchived\":false}", in: "jj/dd")
    check("appsessions: a record without sessionId matches by its file name", find("cli-24") == .live("local_nosid-24"))

    // the id's shape and the link
    check("appsessions: ids of the shape local_<1-64 letters, digits, dashes> pass", ["local_a", "local_A-9", "local_" + String(repeating: "a", count: 64), "local_0b1f6c1e-7a52-4d0c-8f2a-5d9e1c3b7a44"].allSatisfy(AppSessions.isValid))
    check("appsessions: other ids fail", ["", "local_", "local_" + String(repeating: "a", count: 65), "local_a b", "local_a/b", "local_a?x=1", "local_a\n", "local_é", "Local_a", "xlocal_a", "local_a_b", "local_a#"].allSatisfy { !AppSessions.isValid($0) })
    check("appsessions: the link text is exact", AppSessions.url(for: "local_alpha-1")?.absoluteString == "claude://code/continue?session=local_alpha-1")
    check("appsessions: a bad id gives no link", AppSessions.url(for: "local_a&b=c") == nil && AppSessions.url(for: "../local_a") == nil && AppSessions.url(for: "") == nil)
    // an id that isn't of the shape is never handed out, even from a file named like one
    put("local_x y", rec("local_x y", cli: "cli-13"), in: "ff/ff")
    check("appsessions: a file whose name isn't of the shape is skipped", find("cli-13") == .none)
}
