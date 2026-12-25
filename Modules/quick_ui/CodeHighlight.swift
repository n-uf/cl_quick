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

/// What a part of some code is. The colours are for the dark of a code block (QCColor.code), each at least 4.5 : 1 on it.
enum QCCodeInk: Sendable {
    case comment, keyword, type, call, string, number
    /// A key, an attribute, a variable of the shell's, a flag.
    case name
    /// @State, #if, a decorator, @media.
    case mark
    // a diff's
    case added, removed, hunk, file

    var hex: UInt32 {
        switch self {
        case .comment: return 0x9C9A92          // QCColor.muted
        case .keyword: return 0xE99A7C          // the accent, lighter
        case .type, .hunk: return 0x8FBAD4
        case .call: return 0xDCC79A
        case .string: return 0xA8C498
        case .number: return 0xE0B271
        case .name: return 0xC3B1E1
        case .mark: return 0xD9A0B4
        case .added: return 0x9CCB8B
        case .removed: return 0xF0939B
        case .file: return 0xC2C0B6             // QCColor.soft
        }
    }
    var color: Color { QCColor.hex(hex) }
}

/// Some bytes of a text, and what they are.
struct QCCodeSpan: Sendable {
    var range: Range<Int>
    var ink: QCCodeInk
}

// MARK: - The reading

/// Where a line begins, when it isn't plain code: what the lines before it left open.
struct QCCodePlace: Equatable, Sendable {
    /// Inside this many comments.
    var comment = 0
    /// Inside a string: its place in the language's quotes (in a tag, the quote's byte), its hashes, and how deep in a hole of it.
    var quote: Int?, hashes = 0, depth = 0
    /// Inside a <<EOF: the word that ends it.
    var heredoc: String?
    /// Inside a tag; and the name of one whose content is another language, "script" or "style": the one that begins after this tag, and the
    /// one this is inside of.
    var tag = false, opening: String?, inner: String?
    /// What is left of a diff's hunk, by the numbers of its @@ line.
    var old = 0, new = 0

    static let start = QCCodePlace()
}

struct QCCodeReader {
    /// A line longer than this, in bytes, stays plain (minified code, data): nobody reads it by its colours.
    static let longLine = 1000
    /// So does a whole block over this (some thousand lines): its colours would take SwiftUI a tenth of a second to lay out whenever it comes
    /// into view, three times what the plain text takes.
    static let longBlock = 32 * 1024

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
    /// The text with its colours, for SwiftUI's Text; the same characters.
    static func tinted(_ text: String, _ language: QCCodeLanguage, from place: QCCodePlace = .start) -> AttributedString {
        let spans = read(text, language, from: place).spans
        guard !spans.isEmpty else { return AttributedString(text) }
        let u = text.utf8
        var out = AttributedString(), at = u.startIndex, passed = 0
        func piece(to offset: Int, _ ink: QCCodeInk?) {
            guard offset > passed else { return }
            let next = u.index(at, offsetBy: offset - passed)
            var a = AttributeContainer()
            if let ink { a.foregroundColor = ink.color }
            out.append(AttributedString(String(text[at..<next]), attributes: a))
            at = next; passed = offset
        }
        for s in spans { piece(to: s.range.lowerBound, nil); piece(to: s.range.upperBound, s.ink) }
        piece(to: u.count, nil)
        return out
    }
}

/// What a code block keeps of its reading while it is on screen, so that a piece of it that is done isn't read again. No view watches it.
final class QCCodeTint {
    private var language: QCCodeLanguage?
    private var read: [(text: String, end: QCCodePlace)] = []
    private var last: (code: String, text: AttributedString)?
    private var grew = false

    /// How many lines a piece has (QCCodePiece): fewer while code with colours is still coming, for they take three times as long to lay out,
    /// and the last piece is laid out at every few words. The pieces of a block that grew here stay as small when it is done: as larger ones
    /// all of it would be laid out anew at once.
    func lines(closed: Bool, colours: Bool) -> Int {
        if !closed { grew = true }
        return grew && colours ? 6 : 40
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
    func whole(_ code: String, _ language: QCCodeLanguage) -> AttributedString {
        turn(to: language)
        if let last, last.code == code { return last.text }
        let text = QCCodeReader.tinted(code, language)
        last = (code, text)
        return text
    }
}
