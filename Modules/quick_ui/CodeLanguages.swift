// The UI module (Modules/quick_ui): the languages a code block has colours in (CodeHighlight.swift reads by them), each a line or two of a
// table: how it writes a comment and a string, and which words are its own. Another language is another entry of `all`.

import Foundation

/// One language, as a table of what it has. (A class: it is handed on with every piece of a block, and there is one of each.)
public final class QCCodeLanguage: Sendable {
    struct Quote: Sendable {
        let mark: [UInt8]
        /// It may go on over the end of a line.
        let lines: Bool
        let escapes: Bool
        /// What opens a piece of code in it ("\(", "${"): whatever quotes stand in there don't close it.
        let hole: [UInt8]

        init(_ mark: String, lines: Bool = false, escapes: Bool = true, hole: String = "") {
            self.mark = Array(mark.utf8); self.lines = lines; self.escapes = escapes; self.hole = Array(hole.utf8)
        }
    }

    /// The words a fence may name it by, its own first.
    let fences: [String]
    let lineComment: [UInt8]
    /// `/* */`, and whether one may stand inside another.
    let blocks: Bool, nested: Bool
    /// The longest first.
    let quotes: [Quote]
    let keywords: Set<String>, types: Set<String>, constants: Set<String>, calls: Set<String>
    /// The words are the same in capitals.
    let anyCase: Bool
    /// A word that begins with a capital is a type; one before a "(" is called.
    let capitals: Bool, calling: Bool
    /// What begins a mark (@State, #if).
    let marks: [UInt8]
    /// "key": is a name.
    let keys: Bool
    /// $VAR, --flag, # only where a word begins, <<EOF.
    let shell: Bool
    /// 'a' is a character and 'a a lifetime, r#"…"#, #[…], name!(…).
    let rust: Bool
    /// #"…"#
    let hashes: Bool

    /// The lists of words are written with a space between two.
    private init(_ fences: String, comment: String = "", blocks: Bool = false, nested: Bool = false, quotes: [Quote] = [],
                 keywords: String = "", types: String = "", constants: String = "", calls: String = "", anyCase: Bool = false, capitals: Bool = true,
                 calling: Bool = true, marks: String = "", keys: Bool = false, shell: Bool = false, rust: Bool = false, hashes: Bool = false) {
        func words(_ s: String) -> [String] { s.components(separatedBy: " ") }
        self.fences = words(fences); lineComment = Array(comment.utf8); self.blocks = blocks; self.nested = nested; self.quotes = quotes
        self.keywords = Set(words(keywords)); self.types = Set(words(types)); self.constants = Set(words(constants)); self.calls = Set(words(calls)); self.anyCase = anyCase
        self.capitals = capitals; self.calling = calling; self.marks = Array(marks.utf8); self.keys = keys; self.shell = shell; self.rust = rust; self.hashes = hashes
    }

    /// The language a fence names ("ts", "Swift"); nil: one it doesn't know, or none.
    public static func named(_ word: String) -> QCCodeLanguage? {
        let word = word.lowercased()
        return all.first { $0.fences.contains(word) }
    }

    static let javascript = QCCodeLanguage("javascript js jsx mjs cjs ts tsx mts cts typescript node", comment: "//", blocks: true,
        quotes: [Quote("`", lines: true, hole: "${"), Quote("\""), Quote("'")],
        keywords: "abstract as asserts async await break case catch class const continue debugger declare default delete do else enum export extends finally for from function get if implements import in infer instanceof interface is keyof let namespace new of override private protected public readonly return satisfies set static super switch throw try type typeof var void while with yield",
        types: "any bigint boolean never number object string symbol unknown", constants: "true false null undefined this NaN Infinity", marks: "@")
    // (read in a way of their own each, by no table)
    static let html = QCCodeLanguage("html xml svg xhtml htm plist xsl vue svelte"), css = QCCodeLanguage("css scss less"), diff = QCCodeLanguage("diff patch udiff")

    static let all: [QCCodeLanguage] = [
        QCCodeLanguage("swift", comment: "//", blocks: true, nested: true,
            quotes: [Quote("\"\"\"", lines: true, hole: "\\("), Quote("\"", hole: "\\(")],
            keywords: "actor any as associatedtype async await borrowing break case catch class consuming continue convenience default defer deinit do dynamic else enum extension fallthrough fileprivate final for func get guard if import in indirect infix init inout internal is isolated lazy let macro mutating nonisolated nonmutating open operator optional override package postfix precedencegroup prefix private protocol public repeat required rethrows return sending set some static struct subscript super switch throw throws try typealias unowned var weak where while willSet didSet",
            constants: "true false nil self Self", marks: "@#", hashes: true),
        javascript,
        QCCodeLanguage("python py python3 py3", comment: "#",
            quotes: [Quote("\"\"\"", lines: true), Quote("'''", lines: true), Quote("\""), Quote("'")],
            keywords: "and as assert async await break case class continue def del elif else except finally for from global if import in is lambda match nonlocal not or pass raise return try while with yield",
            types: "bool bytes dict float frozenset int list object set str tuple", constants: "True False None self cls", marks: "@"),
        QCCodeLanguage("rust rs", comment: "//", blocks: true, nested: true, quotes: [Quote("\"", lines: true)],
            keywords: "as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod move mut pub ref return static struct super trait type union unsafe use where while",
            types: "bool char f32 f64 i8 i16 i32 i64 i128 isize str u8 u16 u32 u64 u128 usize", constants: "true false self Self", rust: true),
        QCCodeLanguage("go golang", comment: "//", blocks: true, quotes: [Quote("`", lines: true, escapes: false), Quote("\""), Quote("'")],
            keywords: "break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var",
            types: "any bool byte comparable complex64 complex128 error float32 float64 int int8 int16 int32 int64 rune string uint uint8 uint16 uint32 uint64 uintptr",
            constants: "true false nil iota"),
        QCCodeLanguage("shell sh bash zsh ksh console shellscript shell-session", comment: "#",
            quotes: [Quote("\"", lines: true, hole: "$("), Quote("'", lines: true, escapes: false)],
            keywords: "case do done elif else esac fi for function if in select then until while", constants: "true false",
            calls: "alias awk brew cat cd chmod chown command cp curl declare defaults docker echo eval exec exit export find git grep head jq kill local ls lsof make mkdir mv node npm npx open pip pnpm printf ps python3 read readonly return rm sed set shift sleep source ssh sudo swift tail tar test touch trap unset wait xargs yarn",
            capitals: false, calling: false, shell: true),
        // (comments too: jsonc and json5 have them)
        QCCodeLanguage("json jsonc json5 jsonl", comment: "//", blocks: true, quotes: [Quote("\"")], constants: "true false null", capitals: false, calling: false, keys: true),
        // (a quote in a string is written twice: read as two strings side by side, which look the same)
        QCCodeLanguage("sql postgres postgresql psql mysql sqlite plpgsql", comment: "--", blocks: true,
            quotes: [Quote("'", lines: true, escapes: false), Quote("\"", escapes: false), Quote("`", escapes: false)],
            keywords: "add all alter and any as asc begin between by case check column commit conflict constraint create cross default delete desc distinct do drop else end except exists explain foreign from full grant group having if ilike in index inner insert intersect into is join key lateral left like limit not nothing offset on or order outer over partition primary recursive references returning revoke right rollback select set table then transaction trigger truncate union unique update using values view when where window with",
            types: "bigint bigserial blob boolean bytea char date decimal double float int integer interval json jsonb numeric precision real serial smallint text time timestamp timestamptz uuid varchar",
            constants: "true false null", anyCase: true, capitals: false),
        html, css, diff,
    ]
}
