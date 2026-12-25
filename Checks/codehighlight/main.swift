// The colours of a code block (Checks/codehighlight.sh): Modules/quick_ui/CodeHighlight.swift read on its own. For each language what is a
// comment, a string, a keyword…; that reading a block in pieces is reading it whole, wherever it is cut, and that no character ever changes;
// what a language it doesn't know gets (nothing); the colours' contrast; and that a huge block is read in time that grows with its length alone.

import AppKit
import SwiftUI

CheckHome.require()
setvbuf(stdout, nil, _IOLBF, 0)
var failed = 0, passed = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    if ok { passed += 1 } else { failed += 1; print("FAIL \(name) \(detail())") }
}

typealias Ink = QCCodeInk
func text(_ s: QCCodeSpan, of code: String) -> String { String(decoding: Array(code.utf8)[s.range], as: UTF8.self) }
/// A code's parts, as "ink:text".
func parts(_ word: String, _ code: String, from place: QCCodePlace = .start) -> [String] {
    guard let l = QCCodeLanguage.named(word) else { return ["no language"] }
    return QCCodeReader.read(code, l, from: place).spans.map { "\($0.ink):\(text($0, of: code))" }
}
/// Exactly these parts, in order (one string a line: "keyword:let").
func reads(_ word: String, _ code: String, _ wanted: String..., what: String, line: Int = #line) {
    let have = parts(word, code)
    check("\(word): \(what) (line \(line))", have == wanted, "\n  wanted \(wanted)\n  have   \(have)")
}

// MARK: each language

reads("swift", "let n = 42 // a note", "keyword:let", "number:42", "comment:// a note", what: "a keyword, a number, a comment to the line's end")
reads("Swift", "@MainActor final class Box: NSView {}", "mark:@MainActor", "keyword:final class", "type:Box", "type:NSView", what: "an attribute, words of one ink side by side, types; the fence's word in capitals")
reads("swift", "#if os(macOS)\nprint(\"a \\(b(\"c\")) d\", x.default)", "mark:#if", "call:os", "call:print", "string:\"a \\(b(\"c\")) d\"", what: "a string with code in it is one string; a member is no keyword")
reads("swift", "/* one /* two */ still */ var a", "comment:/* one /* two */ still */", "keyword:var", what: "a comment inside a comment")
reads("swift", "let s = \"\"\"\n  let \"x\" // no\n  \"\"\"\nreturn", "keyword:let", "string:\"\"\"\n  let \"x\" // no\n  \"\"\"", "keyword:return", what: "a string over several lines")
reads("swift", "#\"a \\\"# + ##\"b \"# c\"## + 1", "string:#\"a \\\"#", "string:##\"b \"# c\"##", "number:1", what: "raw strings")
reads("swift", "for i in 0..<count { f(-1.5e3, 0xFF_00, .init) }", "keyword:for", "keyword:in", "number:0", "call:f", "number:1.5e3", "number:0xFF_00", what: "a range, numbers")
reads("swift", "let a = \"begun\nlet b = 2", "keyword:let", "keyword:let", "number:2", what: "a quote that isn't closed on its line is no string, and the next line is read as ever")

reads("typescript", "export const f = async (a: string): Promise<void> => `x ${a ? `y` : \"}\"} z`", "keyword:export const", "keyword:async", "type:string", "type:Promise", "keyword:void", "string:`x ${a ? `y` : \"}\"} z`", what: "a template with code in it")
reads("js", "const t = `one\ntwo ${n\n+ 1} three` // c\nnull", "keyword:const", "string:`one\ntwo ${n\n+ 1} three`", "comment:// c", "number:null", what: "a template over lines, its code too")
reads("tsx", "/* a\n * b */ import { $x } from 'y';", "comment:/* a\n * b */", "keyword:import", "keyword:from", "string:'y'", what: "a comment over lines")
reads("jsx", "it's $el.if(1)", "call:if", "number:1", what: "an apostrophe alone; a member called as a keyword is a call")

reads("python", "@cached\ndef f(self, n: int = 0x1F) -> None:  # why\n    return f'{n}' + \"a\\\"b\"", "mark:@cached", "keyword:def", "call:f", "number:self", "type:int", "number:0x1F", "number:None", "comment:# why", "keyword:return", "string:'{n}'", "string:\"a\\\"b\"", what: "a decorator, a call, a comment, an escaped quote")
reads("py", "\"\"\"doc # not\n'x'\n\"\"\"\nx = '''a\nb'''", "string:\"\"\"doc # not\n'x'\n\"\"\"", "string:'''a\nb'''", what: "both quotes over lines")

reads("rust", "#[derive(Debug, Clone)]\npub fn f<'a>(s: &'a str) -> Vec<u8> { println!(\"{}\", 'x'); '\\n' }", "mark:#[derive(Debug, Clone)]", "keyword:pub fn", "name:'a", "name:'a", "type:str", "type:Vec", "type:u8", "call:println!", "string:\"{}\"", "string:'x'", "string:'\\n'", what: "an attribute, lifetimes and characters, a macro")
reads("rs", "let p = r#\"a \"b\" \\\"# + r\"c\\\" + '…';", "keyword:let", "string:r#\"a \"b\" \\\"#", "string:r\"c\\\"", "string:'…'", what: "raw strings, a character of several bytes")

reads("go", "func (s *Srv) Run(n int) error { x := `raw \\` ; return nil } // go", "keyword:func", "type:Srv", "type:Run", "type:int", "type:error", "string:`raw \\`", "keyword:return", "number:nil", "comment:// go", what: "a raw string's backslash is one")

reads("bash", "if [ -f \"$HOME/x\" ]; then echo ${A:-b} $1 --all # note\nfi", "keyword:if", "name:-f", "string:\"$HOME/x\"", "keyword:then", "call:echo", "name:${A:-b} $1 --all", "comment:# note", "keyword:fi", what: "variables, flags, a comment")
reads("zsh", "kill $(lsof -t -i :80); a=x#y; ./if/do --done", "call:kill", "call:lsof", "name:-t -i", "number:80", "name:--done", what: "$( is code; a # inside a word is none, nor is a path's part a keyword")
reads("sh", "cat <<'EOF' > f\nit's $x # no\nEOF\necho 'a\nb'", "call:cat", "string:'EOF'", "string:it's $x # no\nEOF", "call:echo", "string:'a\nb'", what: "a here-document, a quote over lines")
reads("bash", "x=$((1<<4)); grep a <<< \"b\"", "number:1", "number:4", "call:grep", "string:\"b\"", what: "a shift and a here-string begin no here-document")

reads("json", "{ \"a\": [1, -2.5, true, null], \"b\" : \"c: d\" }", "name:\"a\"", "number:1", "number:2.5", "number:true", "number:null", "name:\"b\"", "string:\"c: d\"", what: "keys and strings")

reads("html", "<!-- a\n b --><div class=\"x\n y\" id=z data-n='1'>T &amp; it's</div>", "comment:<!-- a\n b -->", "keyword:div", "name:class", "string:\"x\n y\"", "name:id", "string:z", "name:data-n", "string:'1'", "number:&amp;", "keyword:div", what: "a comment and a value over lines, attributes, an entity")
reads("html", "<script>\nconst a = '<b>' // c\n</script><style>a { color: red }</style><p>if</p>", "keyword:script", "keyword:const", "string:'<b>'", "comment:// c", "keyword:script", "keyword:style", "keyword:a", "name:color", "keyword:style", "keyword:p", "keyword:p", what: "a script and a style are read as what they are")
reads("xml", "<?xml version=\"1.0\"?><a:b/>x < 3", "keyword:xml", "name:version", "string:\"1.0\"", "keyword:a:b", what: "a declaration, a name with a colon; a < alone is text")

reads("css", "/* a */ .card:hover, #id > a { color: #fff; margin: 0 1.5rem !important; }\n@media (max-width: 600px) { }", "comment:/* a */", "type:.card", "call:hover", "type:#id", "keyword:a", "name:color", "number:#fff", "name:margin", "number:0 1.5rem", "keyword:!important", "mark:@media", "number:600px", what: "selectors, properties, values")
reads("scss", "$gap: 4px; // note\nb {\n  background: url(\"http://x\") var(--c)\n}", "name:$gap", "number:4px", "comment:// note", "keyword:b", "name:background", "call:url", "string:\"http://x\"", "call:var", "name:--c", what: "a variable, a comment to the line's end, calls")

reads("sql", "SELECT count(*), 'it''s' FROM t -- c\nwhere a::INT = NULL", "keyword:SELECT", "call:count", "string:'it''s'", "keyword:FROM", "comment:-- c", "keyword:where", "type:INT", "number:NULL", what: "words in any case, a doubled quote")

// MARK: a diff

let patch = """
diff --git a/f.sql b/f.sql
index 12ab..34cd 100644
--- a/f.sql
+++ b/f.sql
@@ -1,4 +1,4 @@ create
 select 1
--- an old note
-old
+++ a new one
+new
\\ No newline at end of file
"""
reads("diff", patch, "file:diff --git a/f.sql b/f.sql\nindex 12ab..34cd 100644\n--- a/f.sql\n+++ b/f.sql", "hunk:@@ -1,4 +1,4 @@", "file: create",
      "removed:--- an old note\n-old", "added:+++ a new one\n+new", "comment:\\ No newline at end of file", what: "headers, a hunk, a removed line that looks like a header")
reads("patch", "--- a/x\n+++ b/x\n@@ -1,9 +1,9 @@\n-a\n--- a/y\n+++ b/y\n@@ -1 +1 @@\n+b", "file:--- a/x\n+++ b/x", "hunk:@@ -1,9 +1,9 @@", "removed:-a", "file:--- a/y\n+++ b/y", "hunk:@@ -1 +1 @@", "added:+b",
      what: "the next file is one also when the hunk's numbers promise more lines")
reads("diff", "+a\n-b\n c", "added:+a", "removed:-b", what: "a few lines with no header at all")

// MARK: what it doesn't know

for word in ["", "text", "plaintext", "mermaid", "brainfuck", "swift!", "🙂"] { check("no language: \"\(word)\" stays plain", QCCodeLanguage.named(word) == nil) }
check("every word a language goes by leads to it, and to no other", QCCodeLanguage.all.allSatisfy { l in l.fences.allSatisfy { QCCodeLanguage.named($0) === l && !$0.isEmpty } })
check("nothing to read: no parts", QCCodeLanguage.all.allSatisfy { QCCodeReader.read("", $0).spans.isEmpty && QCCodeReader.read("\n\n", $0).spans.isEmpty })

// MARK: pieces, and the text itself

/// The same numbers each time (SplitMix64).
struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
let bits = ["let", " ", " ", "\n", "\n", "\"", "'", "`", "\"\"\"", "'''", "/*", "*/", "//", "#", "--", "<!--", "-->", "<a b=", ">", "</a>", "<script>", "</script>", "<style>", "</style>", "{", "}", "(", ")", "${", "\\(", "\\", "$x", "<<EOF", "EOF",
            "r#\"", "\"#", "#\"", "'a", "@", "@@ -1,2 +1,2 @@", "+", "-", "--- a/x", "+++ b/x", "diff --git", "12.5", "привіт", "👩‍💻", "e\u{301}", "\r\n", ":", ";", "&amp;", ".", "é", "0x"]
var dice = Dice(state: UInt64(ProcessInfo.processInfo.environment["QC_SEED"] ?? "") ?? 6)
var apart = 0, wrong = 0, changed = 0, many = 0
for _ in 0..<4000 {
    let code = (0..<Int.random(in: 1...40, using: &dice)).map { _ in bits.randomElement(using: &dice)! }.joined()
    let bytes = Array(code.utf8)
    for l in QCCodeLanguage.all {
        many += 1
        let whole = QCCodeReader.read(code, l)
        // in order, apart, none empty, and no character cut
        var last = 0
        for s in whole.spans {
            if s.range.lowerBound < last || s.range.isEmpty || s.range.upperBound > bytes.count || String(validatingUTF8: bytes[s.range].map { CChar(bitPattern: $0) } + [0]) == nil { wrong += 1 }
            last = s.range.upperBound
        }
        // cut at the end of any line: the second piece from where the first one ended
        let ends = bytes.indices.filter { bytes[$0] == 0x0A }
        guard let cut = ends.randomElement(using: &dice) else { continue }
        let head = String(decoding: bytes[..<cut], as: UTF8.self), tail = String(decoding: bytes[(cut + 1)...], as: UTF8.self)
        let a = QCCodeReader.read(head, l), b = QCCodeReader.read(tail, l, from: a.end)
        func inks(_ spans: [QCCodeSpan], _ from: Int, _ out: inout [QCCodeInk?]) { for s in spans { for i in s.range where !(0x09...0x20).contains(bytes[i + from]) { out[i + from] = s.ink } } }
        var one = [QCCodeInk?](repeating: nil, count: bytes.count), two = one
        inks(whole.spans, 0, &one); inks(a.spans, 0, &two); inks(b.spans, cut + 1, &two)
        if one != two || b.end != whole.end { apart += 1; if apart == 1 { print("  \(l.fences[0]) cut at \(cut): \(code.debugDescription)") } }
        if many % 50 == 0, String(QCCodeReader.tinted(code, l).characters) != code { changed += 1 }
    }
}
check("\(many) random texts: the parts are in order, never over each other, and cut no character", wrong == 0, "\(wrong)")
check("…a text read in two pieces has the colours of the text read whole", apart == 0, "\(apart)")
check("…and with its colours it is the same text", changed == 0, "\(changed)")

// the block's memory of it: only what is new is read, and another language or text is read anew
do {
    let l = QCCodeLanguage.named("swift")!, tint = QCCodeTint()
    let a = ["let a = \"\"\"", "still", "\"\"\" + 1"]
    let places = tint.places(a, l)
    check("tint: a piece begins where the one before it ended", places.count == 3 && places[0] == .start && places[1].quote == 0 && places[2].quote == 0)
    check("tint: a piece that changed is read again, and those after it", tint.places(["let a = 1", "still", "x"], l) == [.start, .start, .start] && tint.places(a, l) == places)
    check("tint: another language, another reading", tint.places(a, QCCodeLanguage.named("sql")!) == [.start, .start, .start])
    check("tint: fewer pieces", tint.places([], l) == [.start] && tint.places(["x"], l) == [.start])
    let code = a.joined(separator: "\n")
    check("tint: the whole block in its colours, the same text", tint.whole(code, l) == QCCodeReader.tinted(code, l) && String(tint.whole(code, l).characters) == code && String(tint.whole("b", l).characters) == "b")
}

// MARK: the colours

do {
    func light(_ v: UInt32) -> Double {
        func c(_ s: UInt32) -> Double { let x = Double((v >> s) & 0xFF) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * c(16) + 0.7152 * c(8) + 0.0722 * c(0)
    }
    let ground: UInt32 = 0x1F1E1D
    check("the ground is the code block's (QCColor.code)", QCColor.code == QCColor.hex(ground))
    let inks: [Ink] = [.comment, .keyword, .type, .call, .string, .number, .name, .mark, .added, .removed, .hunk, .file]
    let contrast = inks.map { ($0, (light($0.hex) + 0.05) / (light(ground) + 0.05)) }
    check("every colour is at least 4.5 : 1 on it", contrast.allSatisfy { $0.1 >= 4.5 }, "\(contrast)")
    check("and none is the plain code's", inks.allSatisfy { $0.color != QCColor.codeText })
    print("contrast on the code's ground: " + contrast.map { "\($0.0) \(String(format: "%.1f", $0.1))" }.joined(separator: ", "))
}

// MARK: how long it takes

func milliseconds(_ body: () -> Void) -> Double {
    (0..<5).map { _ in let t = DispatchTime.now().uptimeNanoseconds; body(); return Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6 }.min()!
}
do {
    let line = "    let value = compute(41, \"text \\(name)\") // a note\n", l = QCCodeLanguage.named("swift")!
    let sizes = [16, 64, 256].map { String(repeating: line, count: $0 * 1024 / line.utf8.count) }
    let took = sizes.map { t in milliseconds { _ = QCCodeReader.read(t, l) } }
    print("read: " + zip(sizes, took).map { String(format: "%d KB %.2f ms", $0.utf8.count / 1024, $1) }.joined(separator: ", "))
    // (a machine's load is no failure: a wide berth, and the smallest of five)
    check("a block of 256 KB, eight times the longest that gets colours, is read in under 250 ms", QCCodeReader.longBlock == 32 * 1024 && took[2] < 250, "\(took)")
    check("16 times the block, about 16 times the work", took[2] < 16 * max(took[0], 0.2) * 3, "\(took)")
    let piece = Array(repeating: String(line.dropLast()), count: 40).joined(separator: "\n")
    let one = milliseconds { _ = QCCodeReader.tinted(piece, l) }
    print(String(format: "a piece of 40 lines, read and coloured: %.2f ms", one))
    check("a piece of 40 lines is coloured in under 12 ms", one < 12, "\(one)")
    // what one look at a block that grows costs: its last piece's reading, however long the block is
    let pieces = Array(repeating: piece, count: 100), tint = QCCodeTint()
    _ = tint.places(pieces, l)
    let again = milliseconds { _ = tint.places(pieces, l) }
    check("a block of 100 pieces looked at again reads none of them", again < 2, "\(again)")
    // no line, however made, is read more than once over
    for (what, text) in [("quotes", String(repeating: "\"", count: 990)), ("open tags", String(repeating: "<a ", count: 330)), ("comments", String(repeating: "/*", count: 490)), ("holes", String(repeating: "\"\\(", count: 330)), ("braces", String(repeating: "a{", count: 490))] {
        let t = Array(repeating: text, count: 60).joined(separator: "\n")
        let worst = QCCodeLanguage.all.map { l in milliseconds { _ = QCCodeReader.read(t, l) } }.max()!
        check("60 long lines of nothing but \(what): under 150 ms in every language", worst < 150, "\(worst)")
    }
    let long = String(repeating: "x = \"1\" ", count: 500)
    check("a line over \(QCCodeReader.longLine) bytes stays plain, and the next one is read", parts("swift", long + "\nlet a") == ["keyword:let"])
}

print("code colour checks: \(passed)/\(passed + failed) passed")
exit(failed == 0 ? 0 : 1)
