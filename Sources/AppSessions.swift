// The Claude app's own id for a Code session, so Open can go to that exact session (the app's `claude://code/continue?session=`
// link takes its `local_` id, not Claude Code's session id). The app keeps one small JSON file per Code session,
// <support>/claude-code-sessions/<a>/<b>/local_<id>.json; this reads only those files. Each is decoded into a minimal Decodable
// of five fields (nothing else is kept), is read briefly and never kept or logged, and is skipped when it is longer than
// `sizeCap` (counted while reading, not taken from its listed size). No file's contents or any id is logged or shown. Symbolic
// links are not followed (a link in place of a folder or a file is skipped). No other file of the app's folder is read (no
// cookies, storage or tokens).
// It is the app's private, undocumented layout: any surprise (a missing folder, a file that doesn't decode) is "not found", and
// Open then falls back to bringing the app forward.

import Foundation

enum AppSessions {
    /// What the lookup found for a Claude Code session id.
    enum Found: Equatable {
        case live(String)       // the app's `local_` id of a session that is not archived
        case archived           // it is only in the app as an archived session
        case none
    }

    /// The only fields read of a session file.
    struct Record: Decodable {
        var sessionId: String?
        var cliSessionId: String?
        var lastAssistantCliSessionId: String?
        var isArchived: Bool?
        /// Milliseconds since 1970 in the app's files; anything else reads as nil.
        var lastActivityAt: Double?

        enum Keys: String, CodingKey { case sessionId, cliSessionId, lastAssistantCliSessionId, isArchived, lastActivityAt }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            sessionId = try? c.decode(String.self, forKey: .sessionId)
            cliSessionId = try? c.decode(String.self, forKey: .cliSessionId)
            lastAssistantCliSessionId = try? c.decode(String.self, forKey: .lastAssistantCliSessionId)
            isArchived = try? c.decode(Bool.self, forKey: .isArchived)
            lastActivityAt = try? c.decode(Double.self, forKey: .lastActivityAt)
        }
    }

    /// A session file over this is skipped (the real ones are a few KB).
    static let sizeCap = 2 * 1024 * 1024

    /// The Claude app's support folder.
    static var realRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Claude")
    }

    /// `^local_[A-Za-z0-9-]{1,64}$`, the shape the app's link handler accepts (spelled out: a regex `$` also matches before a
    /// trailing newline).
    static func isValid(_ id: String) -> Bool {
        guard id.hasPrefix("local_") else { return false }
        let rest = id.dropFirst(6)
        return (1...64).contains(rest.utf8.count)
            && rest.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-") }
    }

    /// The link that opens the session in the app; nil unless the id has the shape the app accepts.
    static func url(for id: String) -> URL? {
        isValid(id) ? URL(string: "claude://code/continue?session=\(id)") : nil
    }

    /// The app's session for a Claude Code session id, matched on `cliSessionId` or `lastAssistantCliSessionId`. Several
    /// matches: the live one with the latest `lastActivityAt` (a file without one counts as oldest), and on a tie the greater id,
    /// so the answer never depends on the order the folder lists; only archived ones: `.archived`.
    /// Blocking file reads: off the main thread.
    static func find(cliSession: String, root: URL = realRoot) -> Found {
        guard !cliSession.isEmpty, cliSession.utf8.count <= 128, let needle = cliSession.data(using: .utf8) else { return .none }
        let fm = FileManager.default
        func children(_ dir: URL, directories: Bool) -> [URL] {
            let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
            let all = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
            return all.filter { u in
                guard let v = try? u.resourceValues(forKeys: Set(keys)), v.isSymbolicLink != true else { return false }      // links are never followed
                return directories ? v.isDirectory == true : v.isRegularFile == true
            }
        }
        /// The file's bytes when it is at most `sizeCap` long: read up to one byte more, so a longer file is told by its content.
        func readCapped(_ file: URL) -> Data? {
            guard let h = try? FileHandle(forReadingFrom: file) else { return nil }
            defer { try? h.close() }
            guard let d = try? h.read(upToCount: sizeCap + 1), d.count <= sizeCap else { return nil }
            return d
        }
        var best: (id: String, at: Double)?
        var archived = false
        for a in children(root.appendingPathComponent("claude-code-sessions"), directories: true) {
            for b in children(a, directories: true) {
                for file in children(b, directories: false) {
                    let name = file.lastPathComponent
                    guard name.hasPrefix("local_"), file.pathExtension == "json" else { continue }
                    let id = String(name.dropLast(5))
                    guard isValid(id), let data = readCapped(file), data.range(of: needle) != nil,       // most files can't match: skip the decode
                          let r = try? JSONDecoder().decode(Record.self, from: data),
                          r.cliSessionId == cliSession || r.lastAssistantCliSessionId == cliSession,
                          r.sessionId == nil || r.sessionId == id else { continue }
                    if r.isArchived == true { archived = true; continue }
                    let at = r.lastActivityAt ?? -.infinity
                    if let b = best, at < b.at || (at == b.at && id < b.id) { continue }
                    best = (id, at)
                }
            }
        }
        if let best { return .live(best.id) }
        return archived ? .archived : .none
    }
}
