// An answer's Markdown while it streams (Checks/markdown.sh): Sources/StreamMarkdown.swift reads each piece once, and must say at every
// moment what reading all of the text so far would. Random texts (headings, fences, lists, quotes, tables, HTML, emphasis, links, letters
// of several bytes) are cut into pieces of 1 to 64 bytes, anywhere, a character's middle too. Then what it costs: bytes read again
// for each piece, and the time an update of a chat of 50 turns takes in the real panel while 20 KB stream into its last answer (printed,
// never judged: a machine's load is no failure). No `claude`, no account, nothing on any screen.

import AppKit
import ProfileCore
import SwiftUI
import cl_speech
import quick_ui

CheckHome.require(app: CheckHomeApp.folders)          // the throwaway home (Checks/markdown.sh), before anything of the app
Files.readOnly = true
setvbuf(stdout, nil, _IOLBF, 0)
let app = NSApplication.shared
CheckQuiet.start()          // nothing on any screen, never the keyboard, never active (Checks/quiet.swift)

var failed = 0, passed = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    CheckQuiet.region(name)
    if ok { passed += 1 } else { failed += 1; print("FAIL \(name) \(detail())") }
}

// MARK: random texts

/// The same numbers from the same seed (SplitMix64), so a failure can be made again: QC_SEED=<n>.
struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func pick<T>(_ a: [T]) -> T { a[Int.random(in: 0..<a.count, using: &self)] }
    mutating func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &self) < p }
    mutating func many(_ r: ClosedRange<Int>) -> Int { Int.random(in: r, using: &self) }
}

enum Sample {
    static let words = ["the", "answer", "is", "in", "`ls -la`", "**bold**", "_so_", "[docs](https://example.com/a)", "2026.", "a|b", "`x | y`", "–", "привіт", "naïve",
                        "e\u{301}a", "👩‍💻", "🇺🇦", "漢字", "<b>x</b>", "\\|", "***both***", "~~gone~~", "#tag", "1)", "-", "*", ">", "…", "``a ` b``"]

    static func sentence(_ d: inout Dice, _ n: ClosedRange<Int> = 1...14) -> String { (0..<d.many(n)).map { _ in d.pick(words) }.joined(separator: d.chance(0.05) ? "  " : " ") }
    static func indent(_ d: inout Dice) -> String { d.pick(["", "", "", " ", "  ", "   ", "    ", "\t"]) }

    /// Some lines of one kind, as a model writes them, and now and then not quite.
    static func piece(_ d: inout Dice) -> [String] {
        switch d.many(0...13) {
        case 0: return [String(repeating: "#", count: d.many(1...7)) + (d.chance(0.9) ? " " : "") + sentence(&d, 0...6)]
        case 1, 2:
            let mark = d.pick(["```", "```", "~~~", "````"])
            var out = [indent(&d) + mark + d.pick(["", "swift", "html", "html code", " zsh  x ", "py\tcode"])]
            for _ in 0..<d.many(0...6) { out.append(indent(&d) + d.pick(["let a = 1 | 2", "", "  ", "# no heading", "| a | b |", "|---|---|", "- no item", "``", "~~~", "<p>x</p>", sentence(&d)])) }
            if d.chance(0.85) { out.append(indent(&d) + mark + (d.chance(0.1) ? " more" : "")) }
            return out
        case 3, 4: return (0..<d.many(1...6)).flatMap { _ -> [String] in
            [indent(&d) + d.pick(["- ", "- ", "* ", "+ ", "• ", "-"]) + sentence(&d, 0...8)] + (d.chance(0.25) ? ["  " + indent(&d) + sentence(&d)] : []) }
        case 5: let from = d.many(0...1200); return (0..<d.many(1...5)).flatMap { i -> [String] in
            [indent(&d) + "\(from + i)" + d.pick([". ", ". ", ") ", "."]) + sentence(&d, 0...8)] + (d.chance(0.25) ? ["   " + sentence(&d)] : []) }
        case 6: return (0..<d.many(1...4)).map { _ in indent(&d) + ">" + d.pick([" ", "", "> "]) + d.pick([sentence(&d), "", "| a | b |", "- x"]) }
        case 7, 8:
            let n = d.many(1...4), outer = d.chance(0.8)
            func row(_ cells: [String]) -> String { outer ? "| " + cells.joined(separator: " | ") + " |" : cells.joined(separator: " | ") }
            var out = [row((0..<n).map { _ in sentence(&d, 0...2) })]
            if d.chance(0.9) { out.append(row((0..<(d.chance(0.9) ? n : n + 1)).map { _ in d.pick(["---", ":--", "--:", ":-:", "-", d.chance(0.1) ? "x" : "---"]) })) }
            for _ in 0..<d.many(0...5) { out.append(d.chance(0.1) ? d.pick(["|", "||", "| `a | b", "|---|"]) : indent(&d) + row((0..<max(1, n + d.many(-1...1))).map { _ in sentence(&d, 0...3) })) }
            return out
        case 9: return [d.pick(["---", "***", "___", " --- ", "----", "- - -"])]
        case 10: return ["<div class=\"a\">", "  <p>" + sentence(&d) + "</p>", "", "</div>", "<!-- | -->"]
        case 11: return (0..<d.many(1...3)).map { _ in d.pick(["", "", "  ", "\t"]) }
        case 12:          // nothing a model means
            let marks = Array("|-:`~#>*+ .)0129\t aб").map(String.init) + ["\u{301}", "👩‍💻", "\r"]
            return (0..<d.many(1...4)).map { _ in (0..<d.many(0...16)).map { _ in d.pick(marks) }.joined() }
        default: return (0..<d.many(1...4)).map { _ in indent(&d) + sentence(&d) + (d.chance(0.1) ? "  " : "") }
        }
    }

    static func text(_ d: inout Dice, atLeast bytes: Int) -> String {
        var out = ""
        let ends = d.chance(0.06) ? "\r\n" : "\n"
        while out.utf8.count < bytes {
            for l in piece(&d) { out += l + ends }
            if d.chance(0.7) { out += ends }
        }
        if d.chance(0.5) { while out.hasSuffix(ends) { out.removeLast() } }
        return out
    }
}

/// The text as far as `n` bytes go, a character that has only begun left out.
func whole(_ bytes: [UInt8], _ n: Int) -> String {
    var n = n
    while n > 0, n < bytes.count, bytes[n] & 0xC0 == 0x80 { n -= 1 }
    return String(decoding: bytes[..<n], as: UTF8.self)
}

let seed = ProcessInfo.processInfo.environment["QC_SEED"].flatMap(UInt64.init) ?? 20_261_223
/// The first place two readings differ, for a failure's line.
func difference(_ a: [QuickChatBlock], _ b: [QuickChatBlock]) -> String {
    let i = zip(a, b).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(a.count, b.count)
    return "block \(i): \(i < a.count ? "\(a[i])" : "none") for \(i < b.count ? "\(b[i])" : "none")"
}

// MARK: the same blocks, however it came

do {
    var d = Dice(state: seed), kinds: Set<String> = [], texts = 0, moments = 0, wrong = 0
    func say(_ what: String, _ n: Int, _ text: String, _ got: [QuickChatBlock], _ want: [QuickChatBlock]) {
        wrong += 1
        if wrong <= 3 { print("FAIL \(what), text \(n) (QC_SEED=\(seed)): \(difference(got, want))\n  \(String(reflecting: String(text.prefix(600))))") }
    }
    for n in 0..<4000 {
        let text = Sample.text(&d, atLeast: d.many(1...(n % 10 == 0 ? 6000 : 700))), bytes = Array(text.utf8), want = ReferenceMarkdown.blocks(text)
        for b in want { kinds.insert(String("\(b)".prefix { $0 != "(" })) }
        let once = QuickChatMarkdown.blocks(text)
        if once != want { say("read at once", n, text, once, want) }
        // cut anywhere; every tenth text is looked at after each piece, the others at three places and the end
        var a = StreamMarkdownAccumulator(), at = 0
        let most = d.pick([1, 4, 16, 64])
        while at < bytes.count {
            let next = min(bytes.count, at + d.many(1...most))
            bytes[at..<next].withUnsafeBufferPointer { a.append(utf8: $0) }
            at = next
            guard at == bytes.count || n % 10 == 1 && bytes.count < 1500 || d.chance(3 * Double(most) / Double(bytes.count + 1)) else { continue }
            let soFar = at == bytes.count ? text : whole(bytes, at), got = a.blocks, now = at == bytes.count ? want : ReferenceMarkdown.blocks(soFar)
            moments += 1
            if got != now { say("streamed, \(at) of \(bytes.count) bytes", n, soFar, got, now); break }
        }
        // and as a chat takes it: pieces of whole characters, the blocks after each kept by the turn
        if n % 4 == 0 {
            var turn = QuickChatTurn(question: "q"), rest = Substring(text)
            while !rest.isEmpty { let k = d.many(1...40); turn.append(answer: String(rest.prefix(k))); rest = rest.dropFirst(k) }
            if turn.answer != text || turn.streamed?.blocks != want { say("a turn's answer", n, text, turn.streamed?.blocks ?? [], want) }
        }
        texts += 1
    }
    check("streamed: \(texts) random texts cut into pieces of 1 to 64 bytes read as the whole text does, at \(moments) moments", wrong == 0, "\(wrong) differ")
    check("streamed: every kind of block was among them", kinds == ["paragraph", "heading", "bullets", "numbered", "quote", "code", "rule", "table"], "\(kinds.sorted())")

    var t = QuickChatTurn(question: "q")
    t.append(answer: "# A\n"); t.append(answer: "b")
    let streamed = t.streamed?.blocks
    t.answer = "- c"
    check("a turn: an answer set in one go forgets what was read before", streamed == [.heading(level: 1, text: "A"), .paragraph("b")] && t.streamed == nil)
    t.append(answer: "\n- d")
    check("a turn: …and goes on from it", t.answer == "- c\n- d" && t.streamed?.blocks == [.bullets(["c", "d"])])

    // (copies of one turn: each turn made has an id of its own)
    let empty = QuickChatTurn(question: "q")
    var came = empty, set = empty, other = empty
    came.append(answer: "# A\n"); came.append(answer: "b")
    set.answer = "# A\nb"; other.answer = "# A\nc"
    check("a turn: one whose answer streamed in equals the same one with its answer set in one go, and not one with another answer",
          came.streamed != nil && set.streamed == nil && came == set && set == came && came != other)
}

// MARK: what is read again

do {
    /// Text as an answer has it, its lines under 200 bytes, of about this size.
    func text(_ bytes: Int) -> String {
        var d = Dice(state: 7), out = ""
        while out.utf8.count < bytes { let l = Sample.piece(&d).map { String($0.prefix(60)) }; out += l.joined(separator: "\n") + "\n\n" }
        return out
    }
    var worst: [Int] = [], bound = 0
    for size in [5_000, 20_000, 80_000, 320_000] {
        let t = text(size), bytes = Array(t.utf8), longest = t.split(separator: "\n", omittingEmptySubsequences: false).map(\.utf8.count).max() ?? 0
        var a = StreamMarkdownAccumulator(), at = 0, most = 0, total = 0, again = 0, d = Dice(state: 11), within = true
        while at < bytes.count {
            let next = min(bytes.count, at + d.many(1...64)), before = a.bytesRead
            bytes[at..<next].withUnsafeBufferPointer { a.append(utf8: $0) }
            let step = a.bytesRead - before + a.snapshot().bytesRead
            // a line is read when it ends, and at most twice more when it is held for the next; the last one at every look
            bound = 3 * (64 + longest) + 5 * longest
            within = within && step <= bound
            most = max(most, step); total += step; again += next
            at = next
        }
        worst.append(most)
        print(String(format: "read for a piece of 1-64 bytes in %7d bytes of answer: %4d bytes at most (bound %d), %.1f bytes a byte in all; the whole text each time: %d, %.0f a byte",
                     bytes.count, most, bound, Double(total) / Double(bytes.count), bytes.count, Double(again) / Double(bytes.count)))
        check("bounded: with \(bytes.count) bytes of answer no piece has more read for it than its own lines (\(bound) bytes)", within, "\(most)")
        check("bounded: whole lines are read three times at most, in \(bytes.count) bytes", a.bytesRead <= 3 * bytes.count, "\(a.bytesRead)")
    }
    check("bounded: 64 times the answer, the same work for a piece", worst.last! <= bound && worst.last! < 2 * worst.first! + 400, "\(worst)")
}

// MARK: when it is drawn

do {
    /// How often a second pieces that come every millisecond are drawn, and how much of the time that takes, when a drawing takes `cost`.
    func drawn(_ cost: TimeInterval) -> (rate: Double, busy: Double) {
        var pace = StreamPace(), n = 0, now = 100.0
        while now < 110 {
            now += pace.delay(now)
            pace.drew(now); n += 1
            now += cost; pace.settled(now)
            now += 0.001
        }
        return (Double(n) / 10, Double(n) * cost / 10)
    }
    let quick = [0.0005, 0.002, 0.004, 0.008, 0.011].map(drawn), long = [0.03, 0.08, 0.3].map(drawn)
    check("pace: a chat drawn in 11 ms or less is drawn 30 to 60 times a second, however many pieces come", quick.allSatisfy { (30...60).contains($0.rate) }, "\(quick)")
    check("pace: one that takes longer leaves the main thread as long again, 50 ms at most", long[0].busy < 0.52 && long[1].busy < 0.64 && long[2].busy < 0.87 && long[0].rate > 15, "\(long)")
    // (closeProcess() starts the pace anew while a drawing's `beforeWaiting` is still to come: told then, it is no drawing of the new pace)
    check("pace: a drawing settled after the pace began anew holds nothing back: the next piece is drawn at once",
          [0, 5, 1_000_000].allSatisfy { t in var p = StreamPace(); p.settled(t); return p.delay(t) == 0 }
              && { var p = StreamPace(); p.drew(4); p = StreamPace(); p.settled(5); p.drew(5); p.settled(5.01); return abs(p.delay(5.01) - (StreamPace.interval - 0.01)) < 1e-9 }())
    check("pace: the first piece after a pause is drawn at once", StreamPace().delay(5) == 0 && { var p = StreamPace(); p.drew(5); return p.delay(6) == 0 && abs(p.delay(5.01) - (StreamPace.interval - 0.01)) < 1e-9 }())
}

// MARK: the chat

let chat = QuickChat.shared
chat.start()
let sampleFolder = NSHomeDirectory() + "/sample-claude"
try? FileManager.default.createDirectory(atPath: sampleFolder, withIntermediateDirectories: true)
ProfileStore.shared.save([Profile(id: "main", name: "Main", folder: sampleFolder)])
QCDictation.inputSource = { _ in nil }
chat.model.resolveClaude = { $0(nil) }          // no real `claude`
func spin(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)); CheckQuiet.verify("after a spin") }

/// An answer as Claude writes one: every kind of block, `bytes` long.
func answer(_ bytes: Int, _ seed: UInt64) -> String {
    let parts = ["## Step %d\n\n", "The **listener** on port `%d` belongs to a process you started; see [the manual](https://example.com/man/%d) for what each column says. It stays until it is stopped, and a restart brings it back.\n\n",
                 "- check `lsof -i :%d` first\n- then *end* it with `kill`\n- and look again, since a supervisor may start it at once\n\n",
                 "```zsh\nlsof -nP -iTCP:%d -sTCP:LISTEN\nkill $(lsof -t -i :%d)\necho \"done\" # nothing else\n```\n\n",
                 "| port | program | since |\n|---:|---|:---:|\n| %d | `node` | today |\n| 8080 | **java** | yesterday |\n\n", "> Only yours: another person's process (%d) needs `sudo`.\n\n",
                 "1. Find it (%d)\n2. Stop it\n3. Look again\n\n"]
    var d = Dice(state: seed), out = ""
    while out.utf8.count < bytes { out += d.pick(parts).replacingOccurrences(of: "%d", with: "\(d.many(1000...9999))") }
    return String(out.prefix(bytes))
}
func done(_ i: Int, _ text: String) -> QuickChatTurn {
    var t = QuickChatTurn(question: "Question \(i): what listens on port \(3000 + i)?", answer: text, model: "Haiku 5.5")
    t.phase = .done; t.seconds = 2
    return t
}

extension QCAnswer {
    /// An answer as the chat draws it, read by the app, with keys that do nothing.
    init(text: String, blocks: [QuickChatBlock]? = nil, place: Int? = nil) {
        self.init(text: text, blocks: blocks, place: place, source: .app(QCChatActions { _ in false }))
    }
}

// drawn from the blocks a stream left, an answer is as it is drawn from its text
do {
    var same = true, sizes: [String] = []
    for (i, bytes) in [300, 1200, 4000].enumerated() {
        let text = answer(bytes, UInt64(i + 1))
        var t = QuickChatTurn(question: "q")
        for p in stride(from: 0, to: text.count, by: 13) { t.append(answer: String(text.dropFirst(p).prefix(13))) }
        func height(_ blocks: [QuickChatBlock]?) -> NSSize { NSHostingView(rootView: QCAnswer(text: text, blocks: blocks).frame(width: 440).environment(\.qcRendering, true)).fittingSize }
        let a = height(nil), b = height(t.streamed?.blocks)
        sizes.append("\(a) \(b)")
        if a != b || a.height < 100 { same = false }
    }
    check("drawn: an answer that streamed in is as tall as the same text set in one go", same, sizes.joined(separator: ", "))
    let whole = QCAnswer(text: "a", blocks: [.paragraph("a")])
    check("drawn: a whole answer is the same view while its text is, a block while the block is", whole == QCAnswer(text: "a") && whole != QCAnswer(text: "ab")
          && QCAnswer(text: "", blocks: [.rule], place: 1) == QCAnswer(text: "", blocks: [.rule], place: 1)
          && QCAnswer(text: "", blocks: [.rule], place: 1) != QCAnswer(text: "", blocks: [.paragraph("a")], place: 1) && QCAnswer(text: "", blocks: [.rule], place: 1) != QCAnswer(text: "", blocks: [.rule], place: 2))
    let streamingAns = QCAnswer(text: "a", blocks: [.paragraph("a")], selectable: false, source: .app(QCChatActions { _ in false }))
    let settledAns = QCAnswer(text: "a", blocks: [.paragraph("a")], selectable: true, source: .app(QCChatActions { _ in false }))
    let hStreaming = NSHostingView(rootView: streamingAns.frame(width: 440).environment(\.qcRendering, true)).fittingSize
    let hSettled = NSHostingView(rootView: settledAns.frame(width: 440).environment(\.qcRendering, true)).fittingSize
    check("drawn: deferred selection differentiates streaming vs settled without changing layout height",
          streamingAns != settledAns && !streamingAns.selectable && settledAns.selectable && hStreaming == hSettled,
          "\(hStreaming) \(hSettled)")
}

// MARK: deterministic algorithmic count gates (32-line frozen chunks, O(Δ) checkpointed lexer, 0 double evaluations)

do {
    guard let swift = QCCodeLanguage.named("swift") else {
        check("code chunks: Swift language is registered", false)
        exit(1)
    }

    // 420-line Swift block with multi-line strings and nested block comments crossing 32-line chunk boundaries
    var lines: [String] = []
    for i in 0..<420 {
        switch i {
        case 30: lines.append("let banner = \"\"\"")
        case 31: lines.append("    line across chunk 0 boundary // still string")
        case 32: lines.append("    line at start of chunk 1 let keyword = 99")
        case 33: lines.append("    \"\"\"")
        case 62: lines.append("/* outer block comment crossing chunk 1 -> chunk 2")
        case 63: lines.append("   /* nested comment across boundary")
        case 64: lines.append("   still inside nested comment let ignored = 1 */")
        case 65: lines.append("   still inside outer comment */")
        default: lines.append("let value\(i) = compute(\(i), \"v\(i)\") // note \(i)")
        }
    }
    let fullCode = lines.joined(separator: "\n")

    // 1. Token-by-token streaming gate: <= 1 chunk re-cut per token, 0 frozen 32-line chunk rebuilds,
    //    monotonic chunk IDs, checkpointed lexer state across boundaries, and exact highlight parity.
    let tint = QCCodeTint()
    var sofar = ""
    var naiveLexBytes = 0
    var frozenSnapshot: [UInt64: (revision: UInt64, text: String, start: QCCodePlace, end: QCCodePlace)] = [:]
    var frozenUnchanged = true
    var maxRecutsPerToken = 0
    var tokenCount = 0

    for (lineIdx, line) in lines.enumerated() {
        // Split each line into small word/fragment tokens, then append the line's newline as its own token
        let words = line.split(separator: " ", omittingEmptySubsequences: false)
        for (wIdx, w) in words.enumerated() {
            let tok = (wIdx == 0 ? "" : " ") + String(w)
            sofar += tok
            tokenCount += 1
            naiveLexBytes += sofar.utf8.count
            let chunks = tint.chunks(sofar, language: swift, closed: false)
            maxRecutsPerToken = max(maxRecutsPerToken, tint.stats.lastRecuts)
            for c in chunks where c.frozen {
                if let prev = frozenSnapshot[c.id] {
                    if prev.revision != c.revision || prev.text != c.text || prev.start != c.startPlace || prev.end != c.endPlace {
                        frozenUnchanged = false
                    }
                } else {
                    frozenSnapshot[c.id] = (c.revision, c.text, c.startPlace, c.endPlace)
                }
            }
        }
        if lineIdx + 1 < lines.count {
            sofar += "\n"
            tokenCount += 1
            naiveLexBytes += sofar.utf8.count
            let chunks = tint.chunks(sofar, language: swift, closed: false)
            maxRecutsPerToken = max(maxRecutsPerToken, tint.stats.lastRecuts)
            for c in chunks where c.frozen {
                if let prev = frozenSnapshot[c.id] {
                    if prev.revision != c.revision || prev.text != c.text || prev.start != c.startPlace || prev.end != c.endPlace {
                        frozenUnchanged = false
                    }
                } else {
                    frozenSnapshot[c.id] = (c.revision, c.text, c.startPlace, c.endPlace)
                }
            }
        }
    }

    let finalChunks = tint.chunks(fullCode, language: swift, closed: true)
    let frozenChunks = finalChunks.filter(\.frozen)
    let allFrozen32Lines = frozenChunks.allSatisfy { $0.text.split(separator: "\n", omittingEmptySubsequences: false).count == QCCodeTint.streamingChunkLines }
    let monotonicIDs = zip(finalChunks, finalChunks.dropFirst()).allSatisfy { $0.id < $1.id }
    let stringCheckpointOK = finalChunks.count >= 2 && finalChunks[0].endPlace.quote != nil && finalChunks[1].startPlace == finalChunks[0].endPlace
    let commentCheckpointOK = finalChunks.count >= 3 && finalChunks[1].endPlace.comment == 2 && finalChunks[2].startPlace == finalChunks[1].endPlace
    let reassembled = finalChunks.map(\.text).joined(separator: "\n")

    // Verify chunked highlighting produces the exact same characters and per-character foreground colors as whole-block highlighting
    func charColors(_ a: AttributedString) -> [(Character, String)] {
        var out: [(Character, String)] = []
        for run in a.runs {
            let colorDesc = run.foregroundColor.map { "\($0)" } ?? "plain"
            for ch in a[run.range].characters where !ch.isWhitespace {
                out.append((ch, colorDesc))
            }
        }
        return out
    }
    var joinedTinted = AttributedString()
    for (idx, c) in finalChunks.enumerated() {
        if idx > 0 { joinedTinted.append(AttributedString("\n")) }
        joinedTinted.append(c.tinted ?? AttributedString(c.text))
    }
    let wholeTinted = QCCodeReader.tinted(fullCode, swift)
    let parityOK = String(joinedTinted.characters) == fullCode && charColors(joinedTinted).elementsEqual(charColors(wholeTinted), by: { $0.0 == $1.0 && $0.1 == $1.1 })

    check("chunks: <= 1 chunk/piece re-cut per appended token across \(tokenCount) tokens",
          maxRecutsPerToken <= 1 && tint.stats.maxRecuts <= 1,
          "maxRecutsPerToken=\(maxRecutsPerToken) stats.maxRecuts=\(tint.stats.maxRecuts)")
    check("chunks: 0 completed/frozen 32-line chunk rebuilds during growth",
          tint.stats.frozenRebuilds == 0 && frozenUnchanged && frozenChunks.count == 13 && allFrozen32Lines,
          "rebuilds=\(tint.stats.frozenRebuilds) unchanged=\(frozenUnchanged) frozen=\(frozenChunks.count)")
    check("chunks: monotonic IDs and checkpointed multi-line string/comment lexer state across 32-line boundaries",
          monotonicIDs && stringCheckpointOK && commentCheckpointOK && reassembled == fullCode,
          "monotonic=\(monotonicIDs) str=\(stringCheckpointOK) cmt=\(commentCheckpointOK)")
    check("chunks: incremental 32-line chunk highlighting matches whole-block highlighting byte-for-byte",
          parityOK)
    check("chunks: O(Δ) per-token lexing (<= 1 line lexed per token) and lexed bytes far below naive whole-block re-lexing",
          tint.stats.maxLexed <= 1 && tint.stats.totalLexedBytes * 5 < naiveLexBytes,
          "maxLexed=\(tint.stats.maxLexed) incremental=\(tint.stats.totalLexedBytes) naive=\(naiveLexBytes)")

    // 1b. Diff blank-line hunk parity gate: empty lines inside a hunk must still advance diff hunk counts so a following
    //     `--- path` / `+++ path` header matches whole-text highlighting (including across 32-line chunk boundaries).
    if let diffLang = QCCodeLanguage.named("diff") {
        var diffLines: [String] = [
            "--- src/first.swift",
            "+++ src/first.swift",
            "@@ -1,35 +1,35 @@",
        ]
        for i in 0..<32 {
            diffLines.append(i == 15 ? "" : (i % 3 == 0 ? "-let old\(i) = \(i)" : i % 3 == 1 ? "+let new\(i) = \(i)" : " let keep\(i) = \(i)"))
        }
        // Remaining 3 hunk lines: 1 removed, 1 added, 1 blank hunk line (completing the hunk before the next file header)
        diffLines.append(contentsOf: [
            "-let tailOld = 0",
            "+let tailNew = 1",
            "",
            "--- src/second.swift",
            "+++ src/second.swift",
            "@@ -1,2 +1,2 @@",
            "-old",
            "+new",
            "",
            "--- src/third.swift",
            "+++ src/third.swift",
        ])
        let diffCode = diffLines.joined(separator: "\n")
        let diffTint = QCCodeTint()
        var diffSoFar = ""
        for (idx, line) in diffLines.enumerated() {
            if !line.isEmpty {
                let mid = line.index(line.startIndex, offsetBy: line.count / 2)
                diffSoFar += String(line[..<mid])
                _ = diffTint.chunks(diffSoFar, language: diffLang, closed: false)
                diffSoFar += String(line[mid...])
                _ = diffTint.chunks(diffSoFar, language: diffLang, closed: false)
            }
            if idx + 1 < diffLines.count {
                diffSoFar += "\n"
                _ = diffTint.chunks(diffSoFar, language: diffLang, closed: false)
            }
        }
        let diffChunks = diffTint.chunks(diffCode, language: diffLang, closed: true)
        var diffJoined = AttributedString()
        for (idx, c) in diffChunks.enumerated() {
            if idx > 0 { diffJoined.append(AttributedString("\n")) }
            diffJoined.append(c.tinted ?? AttributedString(c.text))
        }
        let diffWhole = QCCodeReader.tinted(diffCode, diffLang)
        let diffParityOK = String(diffJoined.characters) == diffCode
            && charColors(diffJoined).elementsEqual(charColors(diffWhole), by: { $0.0 == $1.0 && $0.1 == $1.1 })
        check("chunks: diff blank hunk lines preserve whole-text parity with --- path headers",
              diffParityOK && diffTint.stats.maxLexed <= 1 && diffTint.stats.frozenRebuilds == 0,
              "parity=\(diffParityOK) maxLexed=\(diffTint.stats.maxLexed) rebuilds=\(diffTint.stats.frozenRebuilds)")
    } else {
        check("chunks: diff language is registered", false)
    }

    // 2. Arbitrary 40-byte piece streaming gate (straddling newlines anywhere)
    let straddleTint = QCCodeTint()
    var rest = Substring(fullCode), built = ""
    while !rest.isEmpty {
        let p = String(rest.prefix(40)); rest = rest.dropFirst(p.count); built += p
        _ = straddleTint.chunks(built, language: swift, closed: false)
    }
    check("chunks: 40-byte straddling pieces keep <= 1 re-cut and 0 frozen rebuilds",
          straddleTint.stats.maxRecuts <= 1 && straddleTint.stats.frozenRebuilds == 0,
          "maxRecuts=\(straddleTint.stats.maxRecuts) rebuilds=\(straddleTint.stats.frozenRebuilds)")

    // 3. Single-pass QCCodeBlock evaluation gate: 0 double evaluations (replaces ViewThatFits 2x eval) + deferred selection
    let viewTint = QCCodeTint()
    let source = QCAnswerSource.app(QCChatActions { _ in false })
    let host = NSHostingView(rootView: QCCodeBlock(language: "swift", code: "", closed: false, selectable: false, source: source, tint: viewTint))
    host.sizingOptions = []
    host.frame = NSRect(x: 0, y: 0, width: 440, height: 800)
    var streamedCode = ""
    var viewUpdates = 0
    for batchStart in stride(from: 0, to: 384, by: 8) {
        let slice = lines[batchStart..<min(384, batchStart + 8)].joined(separator: "\n")
        if !streamedCode.isEmpty { streamedCode += "\n" }
        streamedCode += slice
        viewUpdates += 1
        host.rootView = QCCodeBlock(language: "swift", code: streamedCode, closed: false, selectable: false, source: source, tint: viewTint)
        host.layoutSubtreeIfNeeded()
    }
    let streamingSelectable = viewTint.stats.lastSelectable
    let evalsDuringStream = viewTint.stats.evaluations
    let doubleEvalsDuringStream = viewTint.stats.doubleEvaluations
    let recutsDuringStream = viewTint.stats.maxRecuts
    let rebuildsDuringStream = viewTint.stats.frozenRebuilds

    // Transition to settled (closed + selectable)
    host.rootView = QCCodeBlock(language: "swift", code: streamedCode, closed: true, selectable: true, source: source, tint: viewTint)
    host.layoutSubtreeIfNeeded()

    check("code block view: 0 double evaluations across \(viewUpdates) streaming updates (no ViewThatFits 2x eval)",
          doubleEvalsDuringStream == 0 && viewTint.stats.doubleEvaluations == 0 && evalsDuringStream == viewUpdates,
          "evals=\(evalsDuringStream)/\(viewUpdates) double=\(doubleEvalsDuringStream) finalDouble=\(viewTint.stats.doubleEvaluations)")
    check("code block view: <= 1 chunk re-cut and 0 frozen rebuilds during live view streaming and close",
          recutsDuringStream <= 1 && rebuildsDuringStream == 0 && viewTint.stats.frozenRebuilds == 0,
          "maxRecuts=\(recutsDuringStream) rebuilds=\(viewTint.stats.frozenRebuilds)")
    check("code block view: text selection deferred during active streaming and enabled once settled",
          !streamingSelectable && viewTint.stats.lastSelectable,
          "streaming=\(streamingSelectable) settled=\(viewTint.stats.lastSelectable)")

    // 3b. Wide code-line (> 440 pt) overflow gate: verifies `scrolls` switches to `true` and exercises the `ScrollView` path.
    func containsScrollView(_ view: NSView) -> Bool {
        if view is NSScrollView { return true }
        return view.subviews.contains(where: containsScrollView)
    }
    let wideTint = QCCodeTint()
    let narrowLine = "let short = 1"
    let wideLine = "let veryWideIdentifier = compute(" + (0..<24).map { "argument_\($0)" }.joined(separator: ", ") + ")"
    let wideHost = NSHostingView(rootView: QCCodeBlock(language: "swift", code: narrowLine, closed: false, selectable: false, source: source, tint: wideTint))
    wideHost.sizingOptions = []
    wideHost.frame = NSRect(x: 0, y: 0, width: 440, height: 240)
    wideHost.layoutSubtreeIfNeeded()
    spin(0.05)
    wideHost.layoutSubtreeIfNeeded()
    let narrowScrolled = wideTint.stats.lastScrolls || containsScrollView(wideHost)

    wideHost.rootView = QCCodeBlock(language: "swift", code: narrowLine + "\n" + wideLine, closed: false, selectable: false, source: source, tint: wideTint)
    wideHost.layoutSubtreeIfNeeded()
    spin(0.05)
    wideHost.layoutSubtreeIfNeeded()
    let wideScrolled = wideTint.stats.lastScrolls
    let wideHasScrollView = containsScrollView(wideHost)

    // Subsequent streaming update while already in ScrollView path must stay single-pass (0 double evaluations)
    wideHost.rootView = QCCodeBlock(language: "swift", code: narrowLine + "\n" + wideLine + "\n" + wideLine, closed: false, selectable: false, source: source, tint: wideTint)
    wideHost.layoutSubtreeIfNeeded()
    spin(0.05)
    wideHost.layoutSubtreeIfNeeded()

    check("code block view: wide line (> 440 pt) switches scrolls to true and mounts ScrollView without double evaluations",
          !narrowScrolled && wideScrolled && wideHasScrollView && wideTint.stats.lastScrolls && wideTint.stats.doubleEvaluations == 0,
          "narrowScrolled=\(narrowScrolled) wideScrolled=\(wideScrolled) hasScrollView=\(wideHasScrollView) lastScrolls=\(wideTint.stats.lastScrolls) double=\(wideTint.stats.doubleEvaluations)")

    // 4. Before/after microbenchmark on streaming a 620-line Swift code block (40-byte chunks)
    let benchCode = String((0..<620).map { "let value\($0) = compute(\($0)) // \($0)" }.joined(separator: "\n").prefix(20_000))
    func measureStream(naive: Bool) -> (ms: Double, recuts: Int, lexBytes: Int, evals: Int) {
        let t0 = DispatchTime.now().uptimeNanoseconds
        var rest = Substring(benchCode), acc = ""
        var recuts = 0, lexBytes = 0, evals = 0
        let incTint = QCCodeTint()
        while !rest.isEmpty {
            let p = String(rest.prefix(40)); rest = rest.dropFirst(p.count); acc += p
            if naive {
                // Previous architecture: ViewThatFits evaluated codeText twice, re-cutting all lines and re-highlighting trailing piece twice
                for _ in 0..<2 {
                    evals += 1
                    var pieces: [String] = [], n = 0
                    let u = acc.utf8
                    var from = u.startIndex, at = from
                    while let end = u[at...].firstIndex(of: 0x0A) {
                        n += 1; at = u.index(after: end)
                        if n % 6 == 0 { pieces.append(String(acc[from..<end])); from = at }
                    }
                    pieces.append(String(acc[from...]))
                    recuts += pieces.count
                    if let tail = pieces.last {
                        _ = QCCodeReader.tinted(tail, swift)
                        lexBytes += tail.utf8.count
                    }
                }
            } else {
                evals += 1
                _ = incTint.chunks(acc, language: swift, closed: false)
            }
        }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
        if naive { return (elapsed, recuts, lexBytes, evals) }
        return (elapsed, incTint.stats.totalRecuts, incTint.stats.totalLexedBytes, evals)
    }
    let beforeBench = measureStream(naive: true)
    let afterBench = measureStream(naive: false)
    print(String(format: "code-stream 620 lines (before vs after): before %.2f ms (%d recuts, %d evals, %d lexed bytes) -> after %.2f ms (%d recuts, %d evals, %d lexed bytes, 0 frozen rebuilds)",
                 beforeBench.ms, beforeBench.recuts, beforeBench.evals, beforeBench.lexBytes, afterBench.ms, afterBench.recuts, afterBench.evals, afterBench.lexBytes))
}

struct Times {
    var ms: [Double] = []
    mutating func time(_ body: () -> Void) {
        let t = DispatchTime.now().uptimeNanoseconds
        body()
        ms.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
    }
    var said: String {
        let s = ms.sorted()
        func at(_ p: Double) -> Double { s.isEmpty ? 0 : s[min(s.count - 1, Int(Double(s.count) * p))] }
        return String(format: "p50 %7.3f  p95 %7.3f  max %7.3f ms, %4.1f%% under 4 ms, %d updates", at(0.5), at(0.95), s.last ?? 0, 100 * Double(s.filter { $0 < 4 }.count) / Double(max(1, s.count)), s.count)
    }
}

func inlines(_ blocks: ArraySlice<QuickChatBlock>) {
    func inline(_ s: String) { _ = QCAnswer.styled(QuickChatMarkdown.inline(s)) }
    for b in blocks {
        switch b {
        case .paragraph(let s), .quote(let s), .heading(_, let s): inline(s)
        case .bullets(let items), .numbered(_, let items): items.forEach(inline)
        case .table(let header, _, let rows): (header + rows.joined()).forEach(inline)
        case .code, .rule: break
        }
    }
}

/// Streams `text` into the last of `turns` turns in the real panel, as many characters an update as 45 updates a second bring at 1,800 a
/// second. An update is the piece read, the turn changed, the panel laid out, and what that put on the main queue (the scroll to the end).
func bench(_ name: String, turns n: Int, _ text: String, piece: Int = 40) {
    let m = chat.model
    m.newChat()
    m.turns = (0..<(n - 1)).map { done($0, answer(1000, UInt64($0 + 1))) }
    var last = QuickChatTurn(question: "And the long one?", model: "Haiku 5.5"); last.phase = .streaming
    m.turns.append(last)
    chat.open(); spin(0.6)
    guard let p = NSApp.windows.compactMap({ $0 as? QuickChatPanel }).first(where: \.isVisible) else { check("bench: the panel is there", false); return }
    p.contentView?.layoutSubtreeIfNeeded(); spin(0.3)
    let before = m.scroll.maxOffset()
    var reading = StreamMarkdownAccumulator(), parse = Times(), batch = Times(), update = Times(), rest = Substring(text), sofar = ""
    while !rest.isEmpty {
        let piece = String(rest.prefix(piece)); rest = rest.dropFirst(piece.count); sofar += piece
        // (with the bold, links and code of the texts, as they are drawn: of the block that grows, and of all of them)
        parse.time { reading.append(piece); inlines(reading.blocks.suffix(1)) }
        batch.time { inlines(ReferenceMarkdown.blocks(sofar)[...]) }
        update.time {
            m.turns[n - 1].append(answer: piece)
            m.scrollTick += 1
            p.contentView?.layoutSubtreeIfNeeded()
            var turned = false
            DispatchQueue.main.async { turned = true }
            while !turned { CFRunLoopRunInMode(.defaultMode, 0.05, true) }
            p.contentView?.layoutSubtreeIfNeeded()
        }
    }
    check("bench: \(name): the text was laid out as it came", m.scroll.maxOffset() > before + 200 && m.turns.last?.answer == text, "\(before) \(m.scroll.maxOffset())")
    print("bench \(name): \(n) turns, \(text.utf8.count) bytes streamed")
    print("  read, piece by piece   \(parse.said)")
    print("  read, all each time    \(batch.said)")
    print("  read, drawn, laid out  \(update.said)")
    chat.hide(); m.newChat(); spin(0.1)
}
if ProcessInfo.processInfo.environment["QC_NO_BENCH"] == nil {
    let text = answer(20_000, 42)
    bench("a long chat", turns: 50, text)
    bench("the same answer alone", turns: 1, text)
    bench("one long code block in a long chat", turns: 50, "```swift\n" + (0..<620).map { "let value\($0) = compute(\($0)) // \($0)" }.joined(separator: "\n").prefix(20_000) + "\n```")
}

CheckQuiet.verify("at the end")
print("streamed Markdown checks: \(passed)/\(passed + failed) passed")
exit(failed == 0 ? 0 : 1)
