// The UI module (Modules/quick_ui): the colours of a code block. A small reader of our own, a table per language and no library: it goes over
// the code line by line, once, and says which bytes are a comment, a string, a keyword, …; what it can't tell stays the plain code colour.
// It never changes a character, so Copy, a selection and Find see the code as it was written.
//
//   QCCodeLanguage   what a language's comments, quotes and words are (CodeLanguages.swift; no language: the block stays plain)
//   QCCodePlace      where a line begins: inside a comment, a string that goes on, a tag, a diff's hunk. It is all that one line hands to
//                    the next, so a long block is read in pieces, and while one streams in only its last piece is read again
//   QCCodeReader     the reading of a text from a place
//   QCCodeTint       a block's own memory of it: where each of its pieces begins, and the whole of one that is done
//
// Checks/codehighlight.sh checks it. A guess of the reader's may be wrong (a regular expression with a quote in it), and is then wrong to
// the end of its line, not of the block: a quote that may not go over lines and isn't closed on its own is no string.

import SwiftUI

// MARK: - The colours

/// What a part of some code is. Its colour is for a code block's ground, dark (Std, Black) or light (Silver), each at least 4.5 : 1 on it.
enum QCCodeInk: CaseIterable, Sendable {
    case comment, keyword, type, call, string, number
    /// A key, an attribute, a variable of the shell's, a flag.
    case name
    /// @State, #if, a decorator, @media.
    case mark
    // a diff's
    case added, removed, hunk, file

    /// On a dark ground.
    var hex: UInt32 {
        switch self {
        case .comment: return 0x9C9A92          // the chat's muted
        case .keyword: return 0xE99A7C          // the accent, lighter
        case .type, .hunk: return 0x8FBAD4
        case .call: return 0xDCC79A
        case .string: return 0xA8C498
        case .number: return 0xE0B271
        case .name: return 0xC3B1E1
        case .mark: return 0xD9A0B4
        case .added: return 0x9CCB8B
        case .removed: return 0xF0939B
        case .file: return 0xC2C0B6             // the chat's soft
        }
    }
    /// On a light ground.
    var lightHex: UInt32 {
        switch self {
        case .comment: return 0x5F5D55
        case .keyword: return 0xA23E1A
        case .type, .hunk: return 0x1F5F8B
        case .call: return 0x6F5410
        case .string: return 0x35661F
        case .number: return 0x8A4B00
        case .name: return 0x5B3F9E
        case .mark: return 0x8E2F5E
        case .added: return 0x1F6B2A
        case .removed: return 0xA61B29
        case .file: return 0x4A4A45
        }
    }
    var color: Color { QCColor.hex(hex) }
    func color(light: Bool) -> Color { light ? QCColor.hex(lightHex) : color }
}

/// Some bytes of a text, and what they are.
struct QCCodeSpan: Sendable {
    var range: Range<Int>
    var ink: QCCodeInk
}

// MARK: - The reading

/// Where a line begins, when it isn't plain code: what the lines before it left open.
public struct QCCodePlace: Equatable, Sendable {
    /// Inside this many comments.
    public var comment = 0
    /// Inside a string: its place in the language's quotes (in a tag, the quote's byte), its hashes, and how deep in a hole of it.
    public var quote: Int?, hashes = 0, depth = 0
    /// Inside a <<EOF: the word that ends it.
    public var heredoc: String?
    /// Inside a tag; and the name of one whose content is another language, "script" or "style": the one that begins after this tag, and the
    /// one this is inside of.
    public var tag = false, opening: String?, inner: String?
    /// What is left of a diff's hunk, by the numbers of its @@ line.
    public var old = 0, new = 0

    public init() {}
    public static let start = QCCodePlace()
}

public struct QCCodeReader {
    /// A line longer than this, in bytes, stays plain (minified code, data): nobody reads it by its colours.
    static let longLine = 1000
    /// So does a whole block over this (some thousand lines): its colours would take SwiftUI a tenth of a second to lay out whenever it comes
    /// into view, three times what the plain text takes.
    public static let longBlock = 32 * 1024

    private let b: UnsafeBufferPointer<UInt8>
    private var i = 0
    private var place: QCCodePlace
    private var spans: [QCCodeSpan] = []

    /// What the parts of `text` are, in order and never over each other; and where the line after it would begin.
    static func read(_ text: String, _ language: QCCodeLanguage, from place: QCCodePlace = .start) -> (spans: [QCCodeSpan], end: QCCodePlace) {
        var text = text
        return text.withUTF8 { bytes in
            var r = QCCodeReader(b: bytes, place: place)
            r.lines(language)
            return (r.spans, r.place)
        }
    }

    private init(b: UnsafeBufferPointer<UInt8>, place: QCCodePlace) { self.b = b; self.place = place }

    private mutating func lines(_ language: QCCodeLanguage) {
        var from = 0
        while from <= b.count {
            let next = b[from...].firstIndex(of: 0x0A) ?? b.count
            let end = next > from && b[next - 1] == 0x0D ? next - 1 : next
            i = from
            if end - from <= Self.longLine {
                // (three that aren't words, strings and comments alone)
                if language === QCCodeLanguage.html { markup(to: end) }
                else if language === QCCodeLanguage.css { style(to: end) }
                else if language === QCCodeLanguage.diff { diff(to: end) }
                else { code(language, to: end) }
            }
            from = next + 1
        }
    }

    // MARK: small things

    /// Parts of one ink with only spaces between them are one: fewer pieces to lay out.
    private mutating func add(_ from: Int, _ to: Int, _ ink: QCCodeInk) {
        guard to > from else { return }
        if let last = spans.last, last.ink == ink, b[last.range.upperBound..<from].allSatisfy(Self.isSpace) {
            spans[spans.count - 1].range = last.range.lowerBound..<to
        } else { spans.append(QCCodeSpan(range: from..<to, ink: ink)) }
    }

    private static func isSpace(_ c: UInt8) -> Bool { c == 0x20 || (0x09...0x0D).contains(c) }
    private static func isDigit(_ c: UInt8) -> Bool { (0x30...0x39).contains(c) }
    /// A letter, "_", or any part of a character that isn't ASCII (so no character is ever cut in two).
    private static func isLetter(_ c: UInt8) -> Bool { (0x61...0x7A).contains(c | 0x20) || c == 0x5F || c >= 0x80 }
    private static func isWord(_ c: UInt8) -> Bool { isLetter(c) || isDigit(c) }

    private func byte(_ at: Int, _ end: Int) -> UInt8 { at >= 0 && at < end ? b[at] : 0 }

    private func has(_ what: [UInt8], at: Int, _ end: Int) -> Bool {
        guard !what.isEmpty, at + what.count <= end else { return false }
        for k in 0..<what.count where b[at + k] != what[k] { return false }
        return true
    }

    /// The first byte at or after `at` that is no space, or `end`.
    private func skip(_ at: Int, _ end: Int) -> Int {
        var k = at
        while k < end, Self.isSpace(b[k]) { k += 1 }
        return k
    }

    private func wordEnd(_ at: Int, _ end: Int, more: StaticString = "") -> Int {
        let extra = UnsafeBufferPointer(start: more.utf8Start, count: more.utf8CodeUnitCount)
        var k = at
        while k < end, Self.isWord(b[k]) || extra.contains(b[k]) { k += 1 }
        return k
    }

    private func text(_ from: Int, _ to: Int) -> String { String(decoding: b[from..<to], as: UTF8.self) }

    // MARK: code

    private mutating func code(_ l: QCCodeLanguage, to end: Int) {
        let begin = i
        if let word = place.heredoc {
            add(i, end, .string)
            if text(skip(i, end), end) == word { place.heredoc = nil }
            i = end
            return
        }
        if place.comment > 0 { comment(l, from: i, end) }
        if let q = place.quote, q < l.quotes.count { string(l.quotes[q], q, from: i, end) }
        var wanted: String?          // a <<EOF on this line begins on the next
        while i < end {
            let c = b[i], before = byte(i - 1, end), atWord = i == begin || Self.isSpace(before) || before == 0x3B || before == 0x28 || before == 0x7C
            if Self.isSpace(c) { i += 1; continue }
            if has(l.lineComment, at: i, end), !l.shell || atWord { add(i, end, .comment); i = end; break }
            if l.blocks, c == 0x2F, byte(i + 1, end) == 0x2A {
                let from = i
                place.comment = 1; i += 2
                comment(l, from: from, end)
                continue
            }
            if l.hashes || l.rust, raw(l, end) { continue }
            if l.rust, c == 0x27 { character(end); continue }
            if let q = l.quotes.firstIndex(where: { has($0.mark, at: i, end) }) {
                let from = i, quote = l.quotes[q]
                i += quote.mark.count
                string(quote, q, from: from, end, keys: l.keys)
                continue
            }
            if Self.isDigit(c) || (c == 0x2E && Self.isDigit(byte(i + 1, end)) && !Self.isWord(before) && before != 0x29 && before != 0x2E) { number(end); continue }
            if l.shell, c == 0x24 { variable(end); continue }
            if l.shell, c == 0x2D, atWord, Self.isLetter(byte(i + 1, end)) || byte(i + 1, end) == 0x2D {
                let to = wordEnd(i, end, more: "-")
                add(i, to, .name); i = to
                continue
            }
            if l.shell, c == 0x3C, byte(i + 1, end) == 0x3C {
                if byte(i + 2, end) == 0x3C { i += 3 } else { wanted = heredoc(end) ?? wanted }
                continue
            }
            if l.marks.contains(c), Self.isLetter(byte(i + 1, end)) {
                let to = wordEnd(i + 1, end)
                add(i, to, .mark); i = to
                continue
            }
            if l.rust, c == 0x23, byte(i + 1, end) == 0x5B || (byte(i + 1, end) == 0x21 && byte(i + 2, end) == 0x5B) {
                let to = b[i..<end].lastIndex(of: 0x5D).map { $0 + 1 } ?? end
                add(i, to, .mark); i = to
                continue
            }
            if Self.isLetter(c) || c == 0x24 { word(l, end, after: before); continue }
            i += 1
        }
        if let wanted { place.heredoc = wanted }
    }

    /// The rest of a comment that is open (`place.comment`), from `from` on: to its end, or the line's.
    private mutating func comment(_ l: QCCodeLanguage, from: Int, _ end: Int) {
        while i < end, place.comment > 0 {
            if b[i] == 0x2A, byte(i + 1, end) == 0x2F { place.comment -= 1; i += 2 }
            else if l.nested, b[i] == 0x2F, byte(i + 1, end) == 0x2A { place.comment += 1; i += 2 }
            else { i += 1 }
        }
        add(from, i, .comment)
    }

    /// The rest of a string whose quote is `quote`: to its end, or, for one that may go on, the line's. One that may not and isn't closed is
    /// none: only its quote is passed.
    private mutating func string(_ quote: QCCodeLanguage.Quote, _ index: Int, from: Int, _ end: Int, keys: Bool = false) {
        let begin = i, close = quote.mark + Array(repeating: 0x23, count: place.hashes)
        let into: UInt8 = quote.hole.last ?? 0, out: UInt8 = into == 0x7B ? 0x7D : 0x29
        while i < end {
            let c = b[i]
            if place.depth > 0 {
                if c == into { place.depth += 1 } else if c == out { place.depth -= 1 }
                i += 1
            } else if place.hashes == 0, has(quote.hole, at: i, end) { place.depth = 1; i += quote.hole.count }
            else if place.hashes == 0, quote.escapes, c == 0x5C { i = min(end, i + 2) }
            else if has(close, at: i, end) {
                i += close.count
                place.quote = nil; place.hashes = 0
                add(from, i, keys && byte(skip(i, end), end) == 0x3A ? .name : .string)
                return
            } else { i += 1 }
        }
        if quote.lines { place.quote = index; add(from, end, .string) }
        else { place.quote = nil; place.hashes = 0; place.depth = 0; i = begin }
    }

    /// #"…"# (Swift), r"…" and r#"…"# (Rust): no escapes in them, closed by the quote and as many hashes. False: none begins here.
    private mutating func raw(_ l: QCCodeLanguage, _ end: Int) -> Bool {
        var k = i
        if l.rust {
            guard b[k] == 0x72, !Self.isWord(byte(k - 1, end)) || byte(k - 1, end) == 0x62 else { return false }
            k += 1
        } else if b[k] != 0x23 { return false }
        let first = k
        while k < end, b[k] == 0x23 { k += 1 }
        guard let q = l.quotes.firstIndex(where: { has($0.mark, at: k, end) }) else { return false }
        let from = i
        place.hashes = k - first
        i = k + l.quotes[q].mark.count
        if place.hashes == 0 {          // r"…": as it stands to the next quote
            i = b[i..<end].firstIndex(of: 0x22).map { $0 + 1 } ?? end
            add(from, i, .string)
        } else { string(l.quotes[q], q, from: from, end) }
        return true
    }

    /// 'a', '\n', '…' is a character; 'a without its end a lifetime.
    private mutating func character(_ end: Int) {
        var k = i + 1
        if byte(k, end) == 0x5C { k = b[min(end, k + 2)..<end].firstIndex(of: 0x27) ?? end }
        else { k += 1; while k < end, b[k] & 0xC0 == 0x80 { k += 1 } }
        if k < end, b[k] == 0x27 { add(i, k + 1, .string); i = k + 1; return }
        let to = wordEnd(i + 1, end)
        add(i, to, .name)
        i = max(to, i + 1)
    }

    private mutating func number(_ end: Int) {
        let from = i
        while i < end, Self.isWord(b[i]) || (b[i] == 0x2E && Self.isDigit(byte(i + 1, end))) { i += 1 }
        add(from, i, .number)
    }

    /// $NAME, ${NAME…}, $1, $?; $( is code that goes on.
    private mutating func variable(_ end: Int) {
        let from = i, c = byte(i + 1, end)
        if c == 0x7B { i = b[i..<end].firstIndex(of: 0x7D).map { $0 + 1 } ?? end }
        else if Self.isLetter(c) { i = wordEnd(i + 1, end) }
        else if c != 0, c != 0x28, c != 0x22, c != 0x27, !Self.isSpace(c) { i += 2 }
        else { i += 1; return }
        add(from, i, .name)
    }

    /// <<EOF, <<-EOF, <<'EOF': the word that ends what begins on the next line; nil: a shift of bits, say.
    private mutating func heredoc(_ end: Int) -> String? {
        i += 2
        if byte(i, end) == 0x2D { i += 1 }
        let from = skip(i, end), quoted = [0x22, 0x27].contains(byte(from, end)), word = quoted ? from + 1 : from, to = wordEnd(word, end)
        guard to > word, !Self.isDigit(b[word]) else { return nil }
        i = quoted ? min(end, to + 1) : to
        add(from, i, .string)
        return text(word, to)
    }

    private mutating func word(_ l: QCCodeLanguage, _ end: Int, after before: UInt8) {
        let from = i, to = l.shell ? wordEnd(i, end, more: "-./") : wordEnd(i, end, more: "$")
        i = max(to, i + 1)
        // (a member is no keyword: `.default`, `x.in`; what follows a range's dots may be one)
        guard before != 0x2E || byte(from - 2, end) == 0x2E else {
            if l.calling, byte(to, end) == 0x28 { add(from, to, .call) }
            return
        }
        if l.shell, before == 0x2F || before == 0x2D || before == 0x3D { return }
        var w = text(from, to)
        if l.anyCase { w = w.lowercased() }
        if l.keywords.contains(w) { add(from, to, .keyword) }
        else if l.constants.contains(w) { add(from, to, .number) }
        else if l.types.contains(w) { add(from, to, .type) }
        else if l.calls.contains(w) { add(from, to, .call) }
        else if l.capitals, (0x41...0x5A).contains(b[from]) { add(from, to, .type) }
        else if l.calling, byte(to, end) == 0x28 { add(from, to, .call) }
        else if l.rust, byte(to, end) == 0x21, [0x28, 0x5B, 0x7B].contains(byte(to + 1, end)) { add(from, to + 1, .call); i = to + 1 }
    }

    // MARK: HTML and XML

    private mutating func markup(to end: Int) {
        while i < end {
            if let inner = place.inner {
                // a script or a style ends at its closing tag, whatever stands before it
                let stop = closing(inner, end)
                if inner == "script" { code(.javascript, to: stop) } else { style(to: stop) }
                i = stop
                if stop < end { place = .start } else { return }
            }
            if place.comment > 0 { markupComment(from: i, end); continue }
            if place.tag { tag(end); continue }
            let c = b[i], next = byte(i + 1, end)
            if c == 0x3C, next == 0x21, byte(i + 2, end) == 0x2D, byte(i + 3, end) == 0x2D {
                let from = i
                place.comment = 1; i += 4
                markupComment(from: from, end)
            } else if c == 0x3C, Self.isLetter(next) || [0x2F, 0x21, 0x3F].contains(next) {
                let from = Self.isLetter(next) ? i + 1 : i + 2, to = wordEnd(from, end, more: "-:.")
                add(from, to, .keyword)
                place.tag = true
                let name = text(from, to).lowercased()
                place.opening = next != 0x2F && (name == "script" || name == "style") ? name : nil
                i = to
            } else if c == 0x26, let to = b[i..<min(end, i + 12)].firstIndex(of: 0x3B), b[(i + 1)..<to].allSatisfy({ Self.isWord($0) || $0 == 0x23 }) {
                add(i, to + 1, .number); i = to + 1
            } else { i += 1 }
        }
    }

    /// Inside a tag: its attributes and their values, to its ">".
    private mutating func tag(_ end: Int) {
        let from = i
        if let q = place.quote {
            if let to = b[i..<end].firstIndex(of: UInt8(q)) { i = to + 1; place.quote = nil } else { i = end }
            add(from, i, .string)
            return
        }
        let c = b[i]
        if c == 0x3E {
            place.tag = false
            if byte(i - 1, end) != 0x2F { place.inner = place.opening }
            place.opening = nil
            i += 1
        } else if c == 0x22 || c == 0x27 {
            i += 1
            if let to = b[i..<end].firstIndex(of: c) { i = to + 1 } else { place.quote = Int(c); i = end }
            add(from, i, .string)
        } else if Self.isLetter(c) {
            i = wordEnd(i, end, more: "-:.")
            // (a value without quotes is one all the same)
            add(from, i, byte(from - 1, end) == 0x3D ? .string : .name)
        } else { i += 1 }
    }

    private mutating func markupComment(from: Int, _ end: Int) {
        while i < end {
            if b[i] == 0x2D, byte(i + 1, end) == 0x2D, byte(i + 2, end) == 0x3E { i += 3; place.comment = 0; break }
            i += 1
        }
        add(from, i, .comment)
    }

    /// Where "</name" stands next, or `end`.
    private func closing(_ name: String, _ end: Int) -> Int {
        let t = Array("</\(name)".utf8)
        var k = i
        while k + t.count <= end {
            if b[k] == 0x3C, (0..<t.count).allSatisfy({ b[k + $0] | 0x20 == t[$0] | 0x20 }) { return k }
            k += 1
        }
        return end
    }

    // MARK: CSS

    private mutating func style(to end: Int) {
        /// A declaration or a selector may begin here; after a property's colon comes its value.
        var fresh = true, value = false
        if place.comment > 0 { comment(.css, from: i, end) }
        while i < end {
            let c = b[i], next = byte(i + 1, end), from = i
            if Self.isSpace(c) { i += 1; continue }
            if c == 0x2F, next == 0x2A { place.comment = 1; i += 2; comment(.css, from: from, end); continue }
            // (SCSS's: a "//" in an address has no space before it)
            if c == 0x2F, next == 0x2F, i == 0 || Self.isSpace(b[i - 1]) { add(i, end, .comment); i = end; return }
            if c == 0x22 || c == 0x27 {
                let to = b[(i + 1)..<end].firstIndex(of: c).map { $0 + 1 }
                if let to { add(i, to, .string) }
                i = to ?? i + 1
            } else if c == 0x40, Self.isLetter(next) {
                i = wordEnd(i + 1, end, more: "-")
                add(from, i, .mark); value = true          // what a rule asks for: numbers and words, no selectors
            } else if c == 0x7B || c == 0x7D || c == 0x3B { fresh = true; value = false; i += 1; continue }
            else if value, c == 0x23, Self.isWord(next) { i = wordEnd(i + 1, end); add(from, i, .number) }
            else if Self.isDigit(c) || (c == 0x2E && Self.isDigit(next)) {
                while i < end, Self.isWord(b[i]) || b[i] == 0x25 || (b[i] == 0x2E && Self.isDigit(byte(i + 1, end))) { i += 1 }
                add(from, i, .number)
            } else if !value, c == 0x23 || c == 0x2E, Self.isLetter(next) || next == 0x2D {
                i = wordEnd(i + 1, end, more: "-"); add(from, i, .type)
            } else if Self.isLetter(c) || (c == 0x2D && (Self.isLetter(next) || next == 0x2D)) || (c == 0x24 && Self.isLetter(next)) {
                i = wordEnd(i + 1, end, more: "-")
                let after = skip(i, end)
                if fresh, byte(after, end) == 0x3A, !b[after..<end].contains(0x7B) { add(from, i, .name); value = true; i = after + 1 }
                else if byte(i, end) == 0x28 { add(from, i, .call) }
                else if c == 0x2D || c == 0x24 { add(from, i, .name) }
                else if !value { add(from, i, byte(from - 1, end) == 0x3A ? .call : .keyword) }
            } else if value, c == 0x21, Self.isLetter(next) { i = wordEnd(i + 1, end); add(from, i, .keyword) }
            else { i += 1 }
            fresh = false
        }
    }

    // MARK: a unified diff

    /// A line of a diff goes by its first character. In a hunk (its @@ line says how many lines it has) a removed line may look like a
    /// file's header ("-- x" removed is "--- x"), so there only a path's own look makes it one: the numbers aren't always right either.
    private mutating func diff(to end: Int) {
        func starts(_ s: StaticString) -> Bool {
            i + s.utf8CodeUnitCount <= end && (0..<s.utf8CodeUnitCount).allSatisfy { b[i + $0] == s.utf8Start[$0] }
        }
        let c = byte(i, end), hunk = place.old > 0 || place.new > 0
        if starts("@@") {
            // "@@ -12,3 +12,4 @@ func name": the place, then what it is in
            let numbers = b[(i + 2)..<end].firstIndex(of: 0x40) ?? end
            (place.old, place.new) = counts(i + 2, numbers)
            let to = min(end, numbers + 2)
            add(i, to, .hunk); add(to, end, .file)
        } else if starts("--- ") || starts("+++ "), !hunk || starts("--- a/") || starts("+++ b/") || starts("--- /dev/null") || starts("+++ /dev/null") {
            place.old = 0; place.new = 0
            add(i, end, .file)
        } else if c == 0x2B { place.new = max(0, place.new - 1); add(i, end, .added) }
        else if c == 0x2D { place.old = max(0, place.old - 1); add(i, end, .removed) }
        else if c == 0x5C { add(i, end, .comment) }
        // git's own lines about a file: a letter first, which no line of a hunk has
        else if ["diff ", "index ", "new file", "deleted file", "old mode", "new mode", "rename ", "copy ", "similarity ", "dissimilarity ", "Binary files", "Only in ", "Index: ", "====="].contains(where: starts) {
            place.old = 0; place.new = 0
            add(i, end, .file)
        } else if hunk { place.old = max(0, place.old - 1); place.new = max(0, place.new - 1) }
        i = end
    }

    /// The two counts of " -12,3 +12,4 ": one that isn't written is 1.
    private func counts(_ from: Int, _ to: Int) -> (Int, Int) {
        func count(_ sign: UInt8) -> Int {
            guard var k = b[min(from, to)..<to].firstIndex(of: sign) else { return 0 }
            k += 1
            while k < to, Self.isDigit(b[k]) { k += 1 }
            guard byte(k, to) == 0x2C else { return 1 }
            var n = 0
            k += 1
            while k < to, Self.isDigit(b[k]), n < 1_000_000 { n = n * 10 + Int(b[k] - 0x30); k += 1 }
            return n
        }
        return (count(0x2D), count(0x2B))
    }
}

// MARK: - In a block

extension QCCodeReader {
    /// The text with its colours and where the line after it begins, in a single pass.
    public static func readAndTint(_ text: String, _ language: QCCodeLanguage, from place: QCCodePlace = .start,
                                   light: Bool = false) -> (text: AttributedString, end: QCCodePlace) {
        let result = read(text, language, from: place)
        return (attribute(text, spans: result.spans, light: light), result.end)
    }

    /// The text with its colours, for SwiftUI's Text; the same characters. `light`: for a light ground.
    public static func tinted(_ text: String, _ language: QCCodeLanguage, from place: QCCodePlace = .start, light: Bool = false) -> AttributedString {
        readAndTint(text, language, from: place, light: light).text
    }

    private static func attribute(_ text: String, spans: [QCCodeSpan], light: Bool) -> AttributedString {
        guard !spans.isEmpty else { return AttributedString(text) }
        let u = text.utf8
        var out = AttributedString(), at = u.startIndex, passed = 0
        func piece(to offset: Int, _ ink: QCCodeInk?) {
            guard offset > passed else { return }
            let next = u.index(at, offsetBy: offset - passed)
            var a = AttributeContainer()
            if let ink { a.foregroundColor = ink.color(light: light) }
            out.append(AttributedString(String(text[at..<next]), attributes: a))
            at = next; passed = offset
        }
        for s in spans { piece(to: s.range.lowerBound, nil); piece(to: s.range.upperBound, s.ink) }
        piece(to: u.count, nil)
        return out
    }
}

/// One small (up to 4-line) sub-chunk inside the single trailing active 32-line chunk, so SwiftUI only re-lays out 1-4 lines per token
/// while completed sub-chunks inside the active chunk stay skipped in `O(1)` until the 32-line chunk freezes.
public struct QCCodeSubChunk: Identifiable, Equatable, Sendable {
    public let id: UInt64
    public let text: String
    public let tinted: AttributedString?
    public let complete: Bool
    public let revision: UInt64

    public nonisolated static func == (a: Self, b: Self) -> Bool {
        if a.complete && b.complete && a.id == b.id && a.revision == b.revision { return true }
        return a.id == b.id && a.revision == b.revision && a.complete == b.complete && a.text == b.text
    }
}

/// One chunk of a streaming or long code block (up to 32 lines): frozen prefix chunks are immutable behind monotonic IDs,
/// with checkpointed lexer state (`startPlace` / `endPlace`) and pre-highlighted text built incrementally in `O(Δ)` per line.
public struct QCCodeChunk: Identifiable, Equatable, Sendable {
    public let id: UInt64
    private let storedText: String?
    public let startPlace: QCCodePlace
    public let endPlace: QCCodePlace
    private let storedTinted: AttributedString?
    /// Non-empty only for the trailing active (unfrozen) chunk: up to 8 four-line sub-chunks for minimal SwiftUI relayout.
    public let subChunks: [QCCodeSubChunk]
    private let coloured: Bool
    public let frozen: Bool
    public let revision: UInt64

    /// Raw text of this chunk (the separator newline between chunks belongs to neither).
    public var text: String {
        if let storedText { return storedText }
        if subChunks.count == 1, let only = subChunks.first { return only.text }
        return subChunks.map(\.text).joined(separator: "\n")
    }

    /// Highlighted text of this chunk (nil when plain/no language). Frozen chunks return their pre-built `AttributedString` in `O(1)`.
    public var tinted: AttributedString? {
        if let storedTinted { return storedTinted }
        guard coloured, !subChunks.isEmpty else { return nil }
        if subChunks.count == 1, let only = subChunks.first { return only.tinted }
        var out = AttributedString()
        for (idx, sub) in subChunks.enumerated() {
            if idx > 0 { out.append(AttributedString("\n")) }
            out.append(sub.tinted ?? AttributedString(sub.text))
        }
        return out
    }

    init(id: UInt64, text: String, startPlace: QCCodePlace, endPlace: QCCodePlace, tinted: AttributedString?, frozen: Bool, revision: UInt64) {
        self.id = id; self.storedText = text; self.startPlace = startPlace; self.endPlace = endPlace
        self.storedTinted = tinted; self.subChunks = []; self.coloured = tinted != nil; self.frozen = frozen; self.revision = revision
    }

    init(id: UInt64, startPlace: QCCodePlace, endPlace: QCCodePlace, subChunks: [QCCodeSubChunk], coloured: Bool, revision: UInt64) {
        self.id = id; self.storedText = nil; self.startPlace = startPlace; self.endPlace = endPlace
        self.storedTinted = nil; self.subChunks = subChunks; self.coloured = coloured; self.frozen = false; self.revision = revision
    }

    public nonisolated static func == (a: Self, b: Self) -> Bool {
        if a.frozen && b.frozen && a.id == b.id && a.revision == b.revision { return true }
        return a.id == b.id && a.revision == b.revision && a.frozen == b.frozen && a.startPlace == b.startPlace
            && a.subChunks == b.subChunks && a.storedText == b.storedText
    }
}

/// Deterministic algorithmic counters for streaming code blocks (chunks, lexing, and view evaluations).
public struct QCCodeTintStats: Equatable, Sendable {
    /// Existing chunks re-cut on the most recent `chunks(...)` call.
    public var lastRecuts = 0
    /// Peak existing chunks re-cut on any single `chunks(...)` call.
    public var maxRecuts = 0
    /// Total existing chunks re-cut across all calls.
    public var totalRecuts = 0
    /// Already-frozen chunks invalidated and rebuilt (0 during append-only growth).
    public var frozenRebuilds = 0
    /// Lines lexed/highlighted on the most recent `chunks(...)` call.
    public var lastLexed = 0
    /// Peak lines lexed/highlighted on any single `chunks(...)` call.
    public var maxLexed = 0
    /// Total lines lexed/highlighted across all calls.
    public var totalLexed = 0
    /// Total UTF-8 bytes lexed across all calls.
    public var totalLexedBytes = 0
    /// Number of `codeText` evaluations performed.
    public var evaluations = 0
    /// Number of duplicate back-to-back evaluations for the same code snapshot (0 without `ViewThatFits`).
    public var doubleEvaluations = 0
    /// Whether the most recent `codeText` evaluation had text selection enabled.
    public var lastSelectable = true
    /// Whether the most recent `codeText` evaluation rendered inside the horizontal `ScrollView` path.
    public var lastScrolls = false

    public init() {}
}

/// What a code block keeps of its reading while it is on screen, so that a piece of it that is done isn't read again. No view watches it.
public final class QCCodeTint {
    /// Number of lines in each immutable frozen-prefix chunk while streaming or displaying long code blocks.
    public static let streamingChunkLines = 32
    /// Number of lines per sub-chunk inside the single trailing active chunk (limits per-token CoreText relayout to 1-4 lines).
    private static let activeSubChunkLines = 4

    private struct EvalKey: Equatable {
        let code: String
        let languageID: ObjectIdentifier?
        let closed: Bool
        let hasMarks: Bool
        let selectable: Bool
        let scrolls: Bool
    }

    private struct ActiveLine {
        var text: String
        var tinted: AttributedString?
        var endPlace: QCCodePlace
    }

    private var language: QCCodeLanguage?
    private var read: [(text: String, end: QCCodePlace)] = []
    private var last: (code: String, light: Bool, text: AttributedString)?
    private var grew = false

    // Incremental 32-line frozen-prefix chunk state with O(Δ) per-line active-chunk lexing
    private var chunkLanguage: QCCodeLanguage?
    private var chunkLight = false
    private var chunkSize: Int = streamingChunkLines
    private var nextID: UInt64 = 1
    private var nextRevision: UInt64 = 1
    private var frozen: [QCCodeChunk] = []
    private var frozenRanges: [Range<Int>] = []
    /// Byte offset in `lastChunkCode` where the trailing active chunk begins (immediately after the last frozen chunk's `\n`).
    private var frozenBytes = 0
    private var active: QCCodeChunk?
    private var activeID: UInt64 = 0
    /// Lines inside the trailing active 32-line chunk (0..<chunkSize); all but the last are complete and never re-lexed.
    private var activeLines: [ActiveLine] = []
    /// True when no incomplete trailing line is currently open in `activeLines`.
    private var activeLineComplete = true
    /// Byte offset in `lastChunkCode` where the current trailing line begins.
    private var activeLineStartByte = 0
    /// 4-line sub-chunks of `activeLines` (complete sub-chunks stay immutable until the 32-line chunk freezes).
    private var activeSubChunks: [QCCodeSubChunk] = []
    private var cachedChunks: [QCCodeChunk] = []
    private var lastChunkCode: String?
    private var lastEvalKey: EvalKey?

    /// Cached container and content widths for single-pass horizontal scroll detection (non-observed: zero `@State` churn).
    var availableWidth: CGFloat = 0
    var contentWidth: CGFloat = 0

    /// Deterministic algorithmic counts for testing and regression gates.
    public private(set) var stats = QCCodeTintStats()

    public init() {}

    /// How many lines a piece has (QCCodePiece): 32-line chunks while code with colours is still coming, kept once it is done.
    func lines(closed: Bool, colours: Bool) -> Int {
        if !closed { grew = true }
        return grew && colours ? Self.streamingChunkLines : 40
    }

    private func turn(to language: QCCodeLanguage) {
        if self.language !== language { self.language = language; read = []; last = nil }
    }

    /// Where each of the pieces begins. Of a block that grows only the pieces that were finished since are read.
    func places(_ pieces: [String], _ language: QCCodeLanguage) -> [QCCodePlace] {
        turn(to: language)
        var out = [QCCodePlace.start]
        for (k, text) in pieces.dropLast().enumerated() {
            if k >= read.count || read[k].text != text {
                read.removeSubrange(min(k, read.count)...)
                read.append((text, QCCodeReader.read(text, language, from: out[k]).end))
            }
            out.append(read[k].end)
        }
        return out
    }

    /// The whole block, in one piece.
    func whole(_ code: String, _ language: QCCodeLanguage, light: Bool = false) -> AttributedString {
        turn(to: language)
        if let last, last.code == code, last.light == light { return last.text }
        let text = QCCodeReader.tinted(code, language, light: light)
        last = (code, light, text)
        return text
    }

    /// Records a single `codeText` evaluation and detects back-to-back duplicate evaluations of the same snapshot.
    func recordEvaluation(code: String, language: QCCodeLanguage?, closed: Bool, hasMarks: Bool, selectable: Bool, scrolls: Bool = false) {
        let key = EvalKey(code: code, languageID: language.map(ObjectIdentifier.init), closed: closed, hasMarks: hasMarks, selectable: selectable, scrolls: scrolls)
        stats.evaluations += 1
        stats.lastSelectable = selectable
        stats.lastScrolls = scrolls
        if lastEvalKey == key { stats.doubleEvaluations += 1 }
        lastEvalKey = key
    }

    /// Splits `code` into immutable `every`-line frozen-prefix chunks plus one trailing active chunk behind monotonic IDs,
    /// checkpointing `QCCodePlace` lexer state at every line and chunk boundary so appending a token only lexes the newly arrived
    /// line(s) (`O(Δ)`) and never rebuilds completed 32-line chunks.
    public func chunks(_ code: String, language: QCCodeLanguage?, closed: Bool = false, every lines: Int = QCCodeTint.streamingChunkLines,
                       light: Bool = false) -> [QCCodeChunk] {
        if !closed { grew = true }
        let chunkLines = max(1, lines)
        let subLines = min(Self.activeSubChunkLines, chunkLines)
        if let prev = lastChunkCode, prev == code, chunkLanguage === language, chunkSize == chunkLines, chunkLight == light {
            stats.lastRecuts = 0
            stats.lastLexed = 0
            return cachedChunks
        }

        var codeCopy = code
        return codeCopy.withUTF8 { bytes in
            var recuts = 0
            var lexed = 0
            var lexedBytes = 0
            var scanFrom = 0
            var oldByteCount = 0
            var hadActive = false
            var activeModified = false

            if let prev = lastChunkCode, chunkLanguage === language, chunkSize == chunkLines, chunkLight == light {
                var prevCopy = prev
                let isAppend = prevCopy.withUTF8 { prevBytes -> Bool in
                    oldByteCount = prevBytes.count
                    guard bytes.count >= prevBytes.count else { return false }
                    guard prevBytes.count > 0 else { return true }
                    return memcmp(bytes.baseAddress!, prevBytes.baseAddress!, prevBytes.count) == 0
                }
                if isAppend {
                    // Append-only fast path: all frozen chunks and completed lines of the active chunk stay untouched.
                    scanFrom = oldByteCount
                    hadActive = active != nil
                } else {
                    // Non-append edit: keep as many leading frozen chunks as still match byte-for-byte.
                    var keep = 0
                    while keep < frozen.count {
                        let r = frozenRanges[keep]
                        guard r.upperBound < bytes.count, bytes[r.upperBound] == 0x0A else { break }
                        var chunkStr = frozen[keep].text
                        let matches = chunkStr.withUTF8 { cb -> Bool in
                            guard cb.count == r.count else { return false }
                            guard cb.count > 0 else { return true }
                            return memcmp(bytes.baseAddress!.advanced(by: r.lowerBound), cb.baseAddress!, cb.count) == 0
                        }
                        if !matches { break }
                        keep += 1
                    }
                    if keep < frozen.count {
                        stats.frozenRebuilds += frozen.count - keep
                        frozen.removeSubrange(keep...)
                        frozenRanges.removeSubrange(keep...)
                        frozenBytes = keep == 0 ? 0 : frozenRanges[keep - 1].upperBound + 1
                        cachedChunks = frozen
                        active = nil
                        activeID = allocateID()
                    } else if active != nil {
                        // All frozen chunks survived; only the trailing active chunk changed.
                        recuts += 1
                        active = nil
                    }
                    activeLines.removeAll(keepingCapacity: true)
                    activeSubChunks.removeAll(keepingCapacity: true)
                    activeLineComplete = true
                    activeLineStartByte = frozenBytes
                    oldByteCount = frozenBytes
                    scanFrom = frozenBytes
                }
            } else {
                // Initial build or language/chunkSize/ground change.
                if lastChunkCode != nil, !frozen.isEmpty { stats.frozenRebuilds += frozen.count }
                chunkLanguage = language
                chunkSize = chunkLines
                chunkLight = light
                frozen.removeAll(keepingCapacity: true)
                frozenRanges.removeAll(keepingCapacity: true)
                frozenBytes = 0
                active = nil
                activeID = allocateID()
                activeLines.removeAll(keepingCapacity: true)
                activeSubChunks.removeAll(keepingCapacity: true)
                activeLineComplete = true
                activeLineStartByte = 0
                cachedChunks.removeAll(keepingCapacity: true)
                oldByteCount = 0
                scanFrom = 0
            }

            let isColoured = language != nil

            func lexLine(_ text: String, from start: QCCodePlace) -> ActiveLine {
                if let language, !text.isEmpty || language === QCCodeLanguage.diff {
                    let r = QCCodeReader.readAndTint(text, language, from: start, light: light)
                    lexed += 1
                    lexedBytes += text.utf8.count
                    return ActiveLine(text: text, tinted: r.text, endPlace: r.end)
                }
                return ActiveLine(text: text, tinted: nil, endPlace: start)
            }

            func rebuildTrailingSubChunk(complete: Bool) {
                let count = activeLines.count
                guard count > 0 else { return }
                let group = (count - 1) / subLines
                let start = group * subLines
                let slice = activeLines[start..<count]
                let text: String
                let tinted: AttributedString?
                if slice.count == 1, let only = slice.first {
                    text = only.text
                    tinted = only.tinted
                } else {
                    var s = ""
                    var total = slice.count - 1
                    for l in slice { total += l.text.utf8.count }
                    s.reserveCapacity(total)
                    var a: AttributedString? = isColoured ? AttributedString() : nil
                    for (idx, l) in slice.enumerated() {
                        if idx > 0 {
                            s.append("\n")
                            a?.append(AttributedString("\n"))
                        }
                        s.append(l.text)
                        if isColoured { a?.append(l.tinted ?? AttributedString(l.text)) }
                    }
                    text = s
                    tinted = a
                }
                let id = group < activeSubChunks.count ? activeSubChunks[group].id : allocateID()
                let sub = QCCodeSubChunk(id: id, text: text, tinted: tinted, complete: complete, revision: allocateRevision())
                if group < activeSubChunks.count { activeSubChunks[group] = sub } else { activeSubChunks.append(sub) }
            }

            func freezeActiveChunk(endingAt nl: Int) {
                if hadActive && activeModified { recuts += 1 }
                hadActive = false
                activeModified = false
                let frozenText: String
                let frozenTinted: AttributedString?
                if activeSubChunks.count == 1, let only = activeSubChunks.first {
                    frozenText = only.text
                    frozenTinted = only.tinted
                } else {
                    var s = ""
                    var total = max(0, activeSubChunks.count - 1)
                    for sub in activeSubChunks { total += sub.text.utf8.count }
                    s.reserveCapacity(total)
                    var a: AttributedString? = isColoured ? AttributedString() : nil
                    for (idx, sub) in activeSubChunks.enumerated() {
                        if idx > 0 {
                            s.append("\n")
                            a?.append(AttributedString("\n"))
                        }
                        s.append(sub.text)
                        if isColoured { a?.append(sub.tinted ?? AttributedString(sub.text)) }
                    }
                    frozenText = s
                    frozenTinted = a
                }
                let startPlace = frozen.last?.endPlace ?? .start
                let endPlace = activeLines.last?.endPlace ?? startPlace
                let id = activeID != 0 ? activeID : allocateID()
                let frozenChunk = QCCodeChunk(id: id, text: frozenText, startPlace: startPlace, endPlace: endPlace,
                                              tinted: frozenTinted, frozen: true, revision: allocateRevision())
                let slot = frozen.count
                frozen.append(frozenChunk)
                frozenRanges.append(frozenBytes..<nl)
                if slot < cachedChunks.count { cachedChunks[slot] = frozenChunk } else { cachedChunks.append(frozenChunk) }
                frozenBytes = nl + 1
                active = nil
                activeID = allocateID()
                activeLines.removeAll(keepingCapacity: true)
                activeSubChunks.removeAll(keepingCapacity: true)
                activeLineComplete = true
                activeLineStartByte = frozenBytes
            }

            // Scan ONLY the newly arrived bytes (`scanFrom..<bytes.count`) for `\n`, lexing only newly modified/added lines.
            var cursor = scanFrom
            while cursor < bytes.count {
                guard let nl = bytes[cursor..<bytes.count].firstIndex(of: 0x0A) else { break }
                if !activeLineComplete, !activeLines.isEmpty, nl == oldByteCount {
                    // The `\n` arrived immediately after the already-lexed trailing line: 0 re-lexing needed.
                    if activeLines.count % subLines == 0, let lastSub = activeSubChunks.last, !lastSub.complete {
                        activeSubChunks[activeSubChunks.count - 1] = QCCodeSubChunk(
                            id: lastSub.id, text: lastSub.text, tinted: lastSub.tinted, complete: true, revision: lastSub.revision)
                    }
                } else {
                    let lineText = Self.utf8Slice(bytes, activeLineStartByte..<nl)
                    let prevPlace: QCCodePlace
                    if !activeLineComplete, !activeLines.isEmpty {
                        prevPlace = activeLines.count >= 2 ? activeLines[activeLines.count - 2].endPlace : (frozen.last?.endPlace ?? .start)
                        activeLines[activeLines.count - 1] = lexLine(lineText, from: prevPlace)
                        activeModified = true
                    } else {
                        prevPlace = activeLines.last?.endPlace ?? (frozen.last?.endPlace ?? .start)
                        activeLines.append(lexLine(lineText, from: prevPlace))
                        activeModified = true
                    }
                    rebuildTrailingSubChunk(complete: activeLines.count % subLines == 0)
                }
                activeLineComplete = true
                activeLineStartByte = nl + 1
                cursor = nl + 1
                oldByteCount = nl + 1
                if activeLines.count == chunkLines {
                    freezeActiveChunk(endingAt: nl)
                }
            }

            // Handle the trailing incomplete line (`activeLineStartByte..<bytes.count`), lexing ONLY that single line.
            let tailText = Self.utf8Slice(bytes, activeLineStartByte..<bytes.count)
            if activeLineComplete {
                let prevPlace = activeLines.last?.endPlace ?? (frozen.last?.endPlace ?? .start)
                activeLines.append(lexLine(tailText, from: prevPlace))
                activeLineComplete = false
                if !tailText.isEmpty || !activeSubChunks.isEmpty { activeModified = true }
                rebuildTrailingSubChunk(complete: false)
            } else if bytes.count > oldByteCount {
                let prevPlace = activeLines.count >= 2 ? activeLines[activeLines.count - 2].endPlace : (frozen.last?.endPlace ?? .start)
                activeLines[activeLines.count - 1] = lexLine(tailText, from: prevPlace)
                activeModified = true
                rebuildTrailingSubChunk(complete: false)
            }

            if hadActive && activeModified { recuts += 1 }
            let tailStart = frozen.last?.endPlace ?? .start
            let tailEnd = activeLines.last?.endPlace ?? tailStart
            let tailID = activeID != 0 ? activeID : allocateID()
            activeID = tailID
            let tailChunk = QCCodeChunk(id: tailID, startPlace: tailStart, endPlace: tailEnd,
                                        subChunks: activeSubChunks, coloured: isColoured, revision: allocateRevision())
            active = tailChunk
            if cachedChunks.count == frozen.count + 1 { cachedChunks[frozen.count] = tailChunk }
            else { cachedChunks.append(tailChunk) }

            lastChunkCode = code
            stats.lastRecuts = recuts
            stats.maxRecuts = max(stats.maxRecuts, recuts)
            stats.totalRecuts += recuts
            stats.lastLexed = lexed
            stats.maxLexed = max(stats.maxLexed, lexed)
            stats.totalLexed += lexed
            stats.totalLexedBytes += lexedBytes
            return cachedChunks
        }
    }

    private func allocateID() -> UInt64 {
        let id = nextID
        nextID &+= 1
        return id
    }

    private func allocateRevision() -> UInt64 {
        let rev = nextRevision
        nextRevision &+= 1
        return rev
    }

    private static func utf8Slice(_ bytes: UnsafeBufferPointer<UInt8>, _ range: Range<Int>) -> String {
        guard !range.isEmpty else { return "" }
        return String(decoding: bytes[range], as: UTF8.self)
    }
}
