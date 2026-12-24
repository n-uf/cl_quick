// The Markdown reading as it was before it could go on from where it stopped (Sources/Markdown.swift up to 26.11): the whole text split
// into lines, walked once. It says what the blocks of a text are; StreamMarkdownAccumulator must say the same, however the text came.
// Only what tells a line's kind (a fence, a heading, a table's cells) is shared with the app.

import Foundation
import quick_ui

enum ReferenceMarkdown {
    static func blocks(_ source: String) -> [QuickChatBlock] {
        typealias M = QuickChatMarkdown
        var out: [QuickChatBlock] = []
        var para: [String] = [], quote: [String] = []
        var bullets: [String] = [], numbered: [String] = [], start = 1
        func flush() {
            if !para.isEmpty { out.append(.paragraph(para.joined(separator: "\n"))); para = [] }
            if !quote.isEmpty { out.append(.quote(quote.joined(separator: "\n"))); quote = [] }
            if !bullets.isEmpty { out.append(.bullets(bullets)); bullets = [] }
            if !numbered.isEmpty { out.append(.numbered(start: start, items: numbered)); numbered = [] }
        }
        let lines = source.components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let line = lines[i]
            let t = line.trimmingCharacters(in: .whitespaces)
            if let fence = M.fence(t) {
                flush()
                var code: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fence.marker) {
                    code.append(lines[i]); i += 1
                }
                let closed = i < lines.count
                i += 1
                out.append(.code(language: fence.language, text: code.joined(separator: "\n"), meta: fence.meta, closed: closed))
                continue
            }
            if t.isEmpty { flush(); i += 1; continue }
            if let h = M.heading(t) { flush(); out.append(.heading(level: h.level, text: h.text)); i += 1; continue }
            if t.contains("|"), i + 1 < lines.count, let align = M.tableAlignment(lines[i + 1]) {
                let header = M.cells(t)
                if header.count == align.count {
                    flush()
                    var rows: [[String]] = []
                    i += 2
                    while i < lines.count {
                        let r = lines[i].trimmingCharacters(in: .whitespaces)
                        if !r.contains("|") || M.fence(r) != nil || M.heading(r) != nil { break }
                        let row = Array((M.cells(r) + Array(repeating: "", count: header.count)).prefix(header.count))
                        if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
                        i += 1
                    }
                    out.append(.table(header: header, align: align, rows: rows))
                    continue
                }
            }
            if t == "---" || t == "***" || t == "___" { flush(); out.append(.rule); i += 1; continue }
            if t.hasPrefix(">") {
                if !para.isEmpty || !bullets.isEmpty || !numbered.isEmpty { flush() }
                quote.append(String(t.dropFirst()).trimmingCharacters(in: .whitespaces)); i += 1; continue
            }
            if let item = M.bullet(t) {
                if !para.isEmpty || !quote.isEmpty || !numbered.isEmpty { flush() }
                bullets.append(item); i += 1; continue
            }
            if let n = M.number(t) {
                if !para.isEmpty || !quote.isEmpty || !bullets.isEmpty { flush() }
                if numbered.isEmpty { start = n.number }
                numbered.append(n.text); i += 1; continue
            }
            if line.hasPrefix("  "), !bullets.isEmpty { bullets[bullets.count - 1] += " " + t; i += 1; continue }
            if line.hasPrefix("  "), !numbered.isEmpty { numbered[numbered.count - 1] += " " + t; i += 1; continue }
            if !bullets.isEmpty || !numbered.isEmpty || !quote.isEmpty { flush() }
            para.append(t); i += 1
        }
        flush()
        return out
    }
}
