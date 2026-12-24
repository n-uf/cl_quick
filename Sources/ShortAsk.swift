// ShortAsk: a `claude` started on a folder only to be asked who it is and, when wanted, for the account's limits, then stopped. For the
// two times nobody else can say it: a sign-in's account confirmed (SignInWord), and the limits of an account that this Mac's shared
// readings can't be sure of (QCMenuUsageRefresher.askAlone; every other read is SharedUsage's, made by agent-usage's library).
//
// No model message is ever sent, so nothing goes to a model; nothing is kept or loaded (no session, no tools, no MCP servers, no
// settings files, no slash commands). Claude Code reads its own sign-in; cl_quick sees no token. The process is Runs' RunningProgram.

import Foundation
import Runs

enum ShortAsk {
    enum End: Equatable {
        /// All that was asked for was answered (an error is an answer).
        case answered
        /// The time ran out with an answer still missing.
        case timedOut
        /// `claude` ended before it answered.
        case exited
        /// `claude` couldn't start (not there, the folder not there).
        case couldNotStart
    }

    struct Answer: Equatable {
        /// `initialize`'s `account`: `email` and `organization` (its name), each only when given; empty when it names nobody (a key,
        /// a token), nil when no answer came. As SignedInAccount.process takes it.
        var account: [String: String]?
        /// The account's limits; nil: not asked for, not answered, or refused.
        var limits: ClaudeLimits?
        /// Claude Code answered the limits' request with an error.
        var limitsRefused = false
        var end: End
    }

    static let arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--no-session-persistence", "--tools", "",
                            "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands"]
    private static let who = "ask-1", limits = "ask-2"
    /// The longest output line read: a longer one is dropped whole, and the lines after it are read.
    static let lineMax = 1 << 20

    /// Asks once. `environment`: the run's (ClaudeEnvironment.make); `folder`: where it runs, made by the caller. Ends on every answer
    /// asked for, on `claude`'s end or after `timeout`; then `claude` is stopped step by step, `grace` apart: its input closed,
    /// SIGTERM, SIGKILL. What it still wrote as it ended is read. Blocks for `timeout` and the stop: off the main thread.
    static func ask(claude: String, environment: [String: String], folder: String, limits wantsLimits: Bool = false,
                    timeout: TimeInterval = 25, grace: TimeInterval = 1.5) -> Answer {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else { return Answer(end: .couldNotStart) }
        // (traceless whatever the caller gave: it never leaves a marker or a memory folder in the profile's folder)
        let run = RunningProgram(Program(claude, arguments, environment: environment.merging(ClaudeEnvironment.traceless) { $1 }, folder: .at(folder), timeout: .infinity))
        let heard = Heard(wantsLimits: wantsLimits)
        let enough = DispatchSemaphore(value: 0), ended = DispatchSemaphore(value: 0), read = DispatchSemaphore(value: 0)
        run.onOutput = { chunk in
            if heard.take(chunk) { enough.signal() }
            if chunk == nil { enough.signal(); read.signal() }
        }
        // (its end as the process ends: something it started may hold the output open)
        run.onTermination = { _, _ in ended.signal() }
        do { try run.start() } catch { return Answer(end: .couldNotStart) }
        run.write(Data((request(who, "initialize") + (wantsLimits ? request(limits, "get_usage") : "")).utf8))
        let late = enough.wait(timeout: .now() + timeout) == .timedOut
        run.closeInput()
        if ended.wait(timeout: .now() + grace) == .timedOut {
            run.stop(grace: grace)
            _ = ended.wait(timeout: .now() + grace + 2)
        }
        if late { _ = read.wait(timeout: .now() + grace) }
        return heard.answer(late: late)
    }

    private static func request(_ id: String, _ subtype: String) -> String {
        #"{"type":"control_request","request_id":"\#(id)","request":{"subtype":"\#(subtype)"}}"# + "\n"
    }

    /// What one line of its output answers: put into `answer`. Anything but the answers asked for is left alone.
    static func read(_ line: Data, into answer: inout Answer) {
        guard let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], o["type"] as? String == "control_response",
              let r = o["response"] as? [String: Any], let id = r["request_id"] as? String, id == who || id == limits else { return }
        let refused = r["subtype"] as? String == "error", said = r["response"] as? [String: Any] ?? [:]
        if id == limits {
            if refused { answer.limitsRefused = true } else { answer.limits = ClaudeLimits.read(said) }
        } else if refused {
            answer.account = [:]
        } else if said["account"] is [String: Any] || said["models"] is [Any] {
            // (one with neither says nothing about who it is: not an answer that names nobody)
            let a = said["account"] as? [String: Any]
            answer.account = ["email", "organization"].reduce(into: [:]) { out, k in
                if let v = (a?[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty { out[k] = v }
            }
        }
    }

    /// What has come so far, from the output's queue.
    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private let wantsLimits: Bool
        private var buffer = Data(), overlong = false
        private var said = Answer(end: .exited)

        init(wantsLimits: Bool) { self.wantsLimits = wantsLimits }

        private var isComplete: Bool { said.account != nil && (!wantsLimits || said.limits != nil || said.limitsRefused) }

        /// A chunk of output, nil at its end (a last line without a newline is read too): true once all that was asked for is answered.
        func take(_ chunk: Data?) -> Bool {
            lock.lock(); defer { lock.unlock() }
            guard let chunk else {
                if !overlong { ShortAsk.read(buffer, into: &said) }
                buffer = Data()
                return isComplete
            }
            buffer.append(chunk)
            while let end = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[buffer.startIndex..<end])
                buffer.removeSubrange(buffer.startIndex...end)
                if !overlong, line.count <= lineMax { ShortAsk.read(line, into: &said) }
                overlong = false
            }
            // (dropped as it comes, so it takes no memory, and its end with it)
            if buffer.count > lineMax { buffer = Data(); overlong = true }
            return isComplete
        }

        func answer(late: Bool) -> Answer {
            lock.lock(); defer { lock.unlock() }
            var a = said
            a.end = isComplete ? .answered : late ? .timedOut : .exited
            return a
        }
    }
}
