// StreamMarkdown: an answer's Markdown read as it arrives, each piece once. The blocks that are finished stay as they are; what is
// read again when more text comes is the line that hasn't ended, never the text before it. So the reading of a whole answer takes time
// in proportion to its length, not to its length times the number of its pieces.
//
//   finished   the blocks nothing that comes can change
//   the open block   the last one, made of whole lines that were read when they ended (a paragraph, a list, a table, a code block)
//   a held line      one with a pipe in it: whether it is a table's header, only the next line says
//   the last line    as far as it has come
//
// `QuickChatMarkdown.blocks` is this with one piece. Text in, quick_ui's blocks out: Checks/markdown checks it against the reading it
// replaced, on random texts cut anywhere.

import Foundation
import quick_ui

struct StreamMarkdownAccumulator {
    private enum Kind { case none, paragraph, quote, bullets, numbered, code, table }

    /// The finished blocks.
    private(set) var finished: [QuickChatBlock] = []
    /// How many bytes were read as Markdown so far, whole lines alone (`snapshot` says what the last line took).
    private(set) var bytesRead = 0

    // the open block: its kind, and what that kind has
    private var kind = Kind.none
    private var text = "", hasText = false          // a paragraph's, a quote's, a code block's lines
    private var items: [String] = [], start = 1
    private var marker = "", language = "", meta = ""
    private var header: [String] = [], align: [QuickChatAlign] = [], rows: [[String]] = []

    private var held: String?
    private var line: [UInt8] = []

    init() {}

    // MARK: taking text

    mutating func append(_ piece: String) {
        var piece = piece
        piece.withUTF8 { append(utf8: $0) }
    }

    /// The same as bytes of UTF-8, cut anywhere (a character may come in two pieces).
    mutating func append(utf8 piece: UnsafeBufferPointer<UInt8>) {
        var rest = piece[...]
        while let end = rest.firstIndex(of: 0x0A) {
            line.append(contentsOf: rest[..<end])
            let whole = String(decoding: line, as: UTF8.self)
            line.removeAll(keepingCapacity: true)
            read(whole)
            rest = rest[(end + 1)...]
        }
        line.append(contentsOf: rest)
    }

    // MARK: what there is

    /// The blocks of all the text so far, exactly those of the text read at once.
    var blocks: [QuickChatBlock] { snapshot().blocks }

    /// The blocks, and how many bytes had to be read again for them: the last line, and the one before it if that one was held.
    func snapshot() -> (blocks: [QuickChatBlock], bytesRead: Int) {
        var end = self
        end.line = []
        end.read(String(decoding: line[..<Self.wholeCharacters(line)], as: UTF8.self))
        if let h = end.held { end.held = nil; end.readText(h) }
        end.close()
        return (end.finished, end.bytesRead - bytesRead)
    }

    /// How much of the bytes is whole characters: all, but for one at the end that has only begun.
    private static func wholeCharacters(_ bytes: [UInt8]) -> Int {
        var i = bytes.count - 1, behind = 0
        while i >= 0, behind < 3, bytes[i] & 0xC0 == 0x80 { i -= 1; behind += 1 }
        guard i >= 0 else { return bytes.count }
        let length = bytes[i] >= 0xF0 ? 4 : bytes[i] >= 0xE0 ? 3 : bytes[i] >= 0xC0 ? 2 : 1
        return behind + 1 < length ? i : bytes.count
    }

    // MARK: a line

    private mutating func read(_ line: String) {
        bytesRead += line.utf8.count
        let t = line.trimmingCharacters(in: .whitespaces)
        if kind == .code {
            if t.hasPrefix(marker) { close(fenced: true) } else { add(line) }
            return
        }
        if let h = held {
            held = nil
            // a header row followed by an alignment row; a run of | lines without one stays text
            if let columns = QuickChatMarkdown.tableAlignment(line) {
                let cells = QuickChatMarkdown.cells(h)
                bytesRead += h.utf8.count
                if cells.count == columns.count {
                    close()
                    kind = .table; header = cells; align = columns
                    return
                }
            }
            readText(h)
        }
        let fence = QuickChatMarkdown.fence(t), heading = QuickChatMarkdown.heading(t)
        if kind == .table {
            if t.contains("|"), fence == nil, heading == nil {
                let row = Array((QuickChatMarkdown.cells(t) + Array(repeating: "", count: header.count)).prefix(header.count))
                if row.contains(where: { !$0.isEmpty }) { rows.append(row) }      // a row that is only pipes (still streaming) isn't one yet
                return
            }
            close()
        }
        if let fence {
            close()
            kind = .code; marker = fence.marker; language = fence.language; meta = fence.meta
        } else if t.isEmpty { close() }
        else if let heading { close(); finished.append(.heading(level: heading.level, text: heading.text)) }
        else if t.contains("|") { held = line }
        else { readText(line, t) }
    }

    /// A held line that is no table's header.
    private mutating func readText(_ line: String) {
        bytesRead += line.utf8.count
        readText(line, line.trimmingCharacters(in: .whitespaces))
    }

    /// A line that is none of the blocks a line begins or ends whatever is open: `t` without the blanks around it.
    private mutating func readText(_ line: String, _ t: String) {
        if t == "---" || t == "***" || t == "___" { close(); finished.append(.rule); return }
        if t.hasPrefix(">") { open(.quote); add(String(t.dropFirst()).trimmingCharacters(in: .whitespaces)); return }
        if let item = QuickChatMarkdown.bullet(t) { open(.bullets); items.append(item); return }
        if let n = QuickChatMarkdown.number(t) {
            if kind != .numbered { open(.numbered); start = n.number }
            items.append(n.text); return
        }
        // a list item's next line, indented, belongs to it
        if kind == .bullets || kind == .numbered, line.hasPrefix("  ") { items[items.count - 1] += " " + t; return }
        open(.paragraph); add(t)
    }

    // MARK: the open block

    /// Goes on with the open block when it is one of this kind, else ends it and begins one.
    private mutating func open(_ k: Kind) { if kind != k { close(); kind = k } }

    private mutating func add(_ s: String) {
        if hasText { text += "\n" }
        text += s; hasText = true
    }

    /// Ends the open block, if any. `fenced`: a code block's closing fence came.
    private mutating func close(fenced: Bool = false) {
        switch kind {
        case .none: return
        case .paragraph: finished.append(.paragraph(text))
        case .quote: finished.append(.quote(text))
        case .bullets: finished.append(.bullets(items))
        case .numbered: finished.append(.numbered(start: start, items: items))
        case .code: finished.append(.code(language: language, text: text, meta: meta, closed: fenced))
        case .table: finished.append(.table(header: header, align: align, rows: rows))
        }
        kind = .none
        text = ""; hasText = false; items = []; rows = []
    }
}

/// An answer that is being read: the reading, and its blocks as of the last piece.
struct StreamedBlocks {
    private var reading = StreamMarkdownAccumulator()
    private(set) var blocks: [QuickChatBlock] = []

    init(_ text: String) { append(text) }
    mutating func append(_ piece: String) {
        reading.append(piece)
        blocks = reading.blocks
    }
}

/// What a turn keeps of the reading, if anything. Nothing in it but the answer's own text, so two turns are never told apart by it: not
/// by one having it and the other not, either (an answer that streamed in, and the same one set in one go).
struct StreamedCache: Equatable {
    var value: StreamedBlocks?
    static func == (_: Self, _: Self) -> Bool { true }
}

/// When the pieces of an answer that came meanwhile are drawn: at once after a pause, then 45 times a second at most, however many
/// pieces come (the chat takes as long to draw one word as ten). A drawing that took long (a long chat) leaves the main thread as long to
/// itself before the next one, 50 ms at most, so keys and scrolling are never starved by the words that come in.
struct StreamPace {
    static let interval: TimeInterval = 1.0 / 45, longestRest: TimeInterval = 0.05
    private var began = -TimeInterval(1), ended = -TimeInterval(1)

    /// How long from `now` (seconds of a clock that only goes on) the next drawing is to wait.
    func delay(_ now: TimeInterval) -> TimeInterval { max(0, max(began + Self.interval, ended + min(ended - began, Self.longestRest)) - now) }
    /// The pieces were put in the chat; `settled`: all that this changed is laid out and on its way to the screen. (Nothing drawn since the
    /// pace began anew, nothing to settle: a drawing of the answer before it, told late, never holds the next one's first words back.)
    mutating func drew(_ now: TimeInterval) { began = now; ended = now }
    mutating func settled(_ now: TimeInterval) {
        guard began >= 0 else { return }
        ended = max(began, now)
    }
}
