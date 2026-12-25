// Sample answers for the chat's pictures (ChatPictures.swift): the tables (table, table-wide, table-scroll, table-inline) and
// the html pages shown in place (page, page-tall, page-code, page-still), with the off-screen load that photographs a page, and code
// blocks in their colours (code, code-more, code-diff).
// Part of cl_quick_render only (scripts/build-render.sh), never of the app.

import AppKit
import quick_ui

enum QCTableRender {
    static func turn(_ state: String) -> QuickChatTurn {
        let answer: String
        switch state {
        case "table-wide":
            answer = """
            Four plans side by side:

            | Plan | Seats | Storage | Price per month | Support |
            |:---|---:|---:|---:|:---:|
            | Free | 1 | 5 GB | $0 | Community forum |
            | Team | Up to 25 | 200 GB | $12 per seat | Email, next business day |
            | Business | Unlimited | 2 TB | $30 per seat | Chat and email, within 4 hours |
            | Enterprise | Unlimited | Custom | Ask sales | A named contact |

            Prices are samples.
            """
        case "table-scroll":
            answer = """
            | Region | Jan | Feb | Mar | Apr | May | Jun | Jul | Aug | Sep | Oct |
            |---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
            | North | 1,204 | 1,310 | 1,298 | 1,405 | 1,512 | 1,498 | 1,602 | 1,587 | 1,640 | 1,711 |
            | South | 982 | 1,004 | 1,120 | 1,095 | 1,210 | 1,188 | 1,260 | 1,301 | 1,277 | 1,350 |
            | East | 1,540 | 1,498 | 1,610 | 1,702 | 1,688 | 1,750 | 1,820 | 1,799 | 1,860 | 1,934 |
            """
        case "table-inline":
            answer = """
            | Command | What it does | Docs |
            |:---|:---:|---:|
            | `ls -la` | **Lists** all files, with *details* | [man ls](https://example.com/ls) |
            | `a \\| b` | Pipes `a` into `b` | [man bash](https://example.com/bash) |
            | `rm` | | |
            """
        default:
            answer = """
            | | **Individual** | **Organization** |
            |---|---|---|
            | **Who it's for** | One person, under their own legal name | A company, nonprofit, or other legal entity |
            | **Team members** | Only you | Can invite members with roles (Admin, Developer, etc.) |
            | **Fee** | Same annual fee | Same annual fee |
            """
        }
        var t = QuickChatTurn(question: "Compare the account types.", answer: answer, model: "Haiku 5.5")
        t.phase = .done; t.seconds = 3.1
        return t
    }
}

/// The pictures' sample pages (`--render-quick-chat page…`): sample content only.
enum QCInlinePageSamples {
    static let card = """
    <!doctype html>
    <html><head><style>
      body { margin: 0; padding: 18px; font: 14px -apple-system, sans-serif; background: #f4f1ea; color: #2b2a27; }
      .card { max-width: 300px; margin: 0 auto; background: #fff; border-radius: 14px; padding: 18px 20px; box-shadow: 0 1px 3px rgba(0,0,0,.12); }
      .tag { display: inline-block; font-size: 11px; letter-spacing: .06em; text-transform: uppercase; color: #a3522f; background: #f6e3d9; border-radius: 6px; padding: 2px 7px; }
      h2 { margin: 10px 0 2px; font-size: 20px; } .price { font-size: 30px; font-weight: 700; margin: 6px 0 10px; }
      .price span { font-size: 13px; font-weight: 400; color: #77736a; } ul { padding-left: 18px; margin: 0 0 14px; line-height: 1.7; }
      .btn { display: block; text-align: center; background: #c6613f; color: #fff; border-radius: 9px; padding: 9px; font-weight: 600; }
    </style></head><body>
      <div class="card"><span class="tag">Most picked</span><h2>Team plan</h2><div class="price">$12 <span>per seat / month</span></div>
      <ul><li>Shared sample projects</li><li>Weekly usage report</li><li>Email support</li></ul><a class="btn" href="#">Choose Team</a></div>
    </body></html>
    """
    static var tall: String {
        let rows = (1...28).map { i in "<tr><td>\(i)</td><td>Sample task \(i)</td><td>\(["Open", "Done", "Waiting"][i % 3])</td></tr>" }.joined()
        return """
        <!doctype html>
        <html><head><style>
          body { margin: 0; padding: 14px 16px; font: 13px -apple-system, sans-serif; background: #fff; color: #222; }
          h3 { margin: 0 0 8px; } table { width: 100%; border-collapse: collapse; }
          td { padding: 6px 4px; border-bottom: 1px solid #e6e3dc; } tr:nth-child(even) td { background: #faf8f4; }
        </style></head><body><h3>Sample task list</h3><table>\(rows)</table></body></html>
        """
    }
    static let snippet = """
    <link rel="icon" href="/favicon.svg" type="image/svg+xml">
    <meta name="theme-color" content="#c6613f">
    """

    static func turns(_ state: String) -> [QuickChatTurn] {
        func turn(_ q: String, _ a: String, _ s: Double) -> QuickChatTurn {
            var t = QuickChatTurn(question: q, answer: a, model: "Sonnet 5.5"); t.phase = .done; t.seconds = s
            return t
        }
        let first = turn("Sketch a pricing card for a team plan?", "Here is one:\n```html\n\(card)\n```\nThe button does nothing here: links are off in the page.", 6.1)
        switch state {
        case "page-tall":
            return [turn("A sample task list as a table, please.", "Here it is:\n```html\n\(tall)\n```\nIt scrolls inside its block.", 4.2)]
        case "page-code":
            return [turn("What goes in the head for an SVG favicon?", "Paste this into your page's `<head>`:\n```html code\n\(snippet)\n```\nThe colour tints the browser's bar on phones.", 2.3)]
        case "page-still":
            return [turn("A sample task list as a table, please.", "Here it is:\n```html\n\(tall)\n```", 4.2),
                    turn("Thanks. Which ones are waiting?", "Tasks 2, 5, 8, 11, 14, 17, 20, 23 and 26.", 1.4)]
        default:
            return [first]
        }
    }

    /// Each page the picture laid out, loaded at its width and photographed (page-tall and page-still scrolled inside).
    static func prime(_ state: String, cap: CGFloat) {
        let pages = QCInlinePages.shared
        for (html, width) in pages.renderWidths where width > 0 {
            pages.prime(html, width: width, cap: cap, scrollY: html == tall ? 180 : 0)
        }
    }
}

extension QCInlinePages {
    /// Renders only: loads `html` at `width` in a window off every screen, measured against `cap`, scrolled to `scrollY`,
    /// then photographed as it would be on leaving view: its memo is what a picture draws. Spins the run loop until done.
    func prime(_ html: String, width: CGFloat, cap: CGFloat, scrollY: CGFloat = 0) {
        _ = NSApplication.shared
        let w = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: width, height: cap), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        let host = QCLivePage.host(html)
        guard let page = host.runner as? QCLivePage else { return }
        page.managed = false
        host.capOverride = cap
        host.frame = NSRect(x: 0, y: 0, width: width, height: cap)
        w.contentView = host
        w.orderFrontRegardless()
        func spin(_ until: () -> Bool) {
            let end = Date().addingTimeInterval(QCInlinePageLayout.giveUp)
            while !until(), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        }
        var ready = false
        page.goLive { ready = true }
        spin { ready }
        if scrollY > 0 {
            page.scrollPage(to: scrollY)
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        var done = false
        page.retire { done = true }
        spin { done }
        w.orderOut(nil)
        w.contentView = nil
        w.close()
    }
}

/// Code blocks in their colours: code (a few languages), code-diff (a unified diff, and a block in no language that is known), code-more
/// (the others).
enum QCCodeRender {
    static func turn(_ state: String) -> QuickChatTurn {
        let blocks: [(String, String)]
        switch state {
        case "code-diff":
            blocks = [("diff", """
            diff --git a/Server.swift b/Server.swift
            index 3f1c2aa..9b0d4ef 100644
            --- a/Server.swift
            +++ b/Server.swift
            @@ -12,6 +12,7 @@ final class Server
                 func listen() throws {
            -        let port = 3000
            +        let port = settings.port ?? 3000
            +        log("listening on \\(port)")
                     try socket.bind(port)
                 }
            """), ("text", "listening on 3000\nGET /health 200 \"ok\"")]
        case "code-more":
            blocks = [("rust", "#[derive(Debug)]\nstruct Port<'a> { name: &'a str, n: u16 }\n\nfn main() {\n    println!(\"{:?}\", Port { name: \"web\", n: 3000 });\n}"),
                      ("go", "func main() {\n\tport := 3000 // the default\n\tfmt.Printf(\"listening on %d\\n\", port)\n}"),
                      ("json", "{ \"port\": 3000, \"open\": true, \"host\": null }"),
                      ("css", "@media (max-width: 600px) {\n  .card:hover { color: #c6613f; margin: 0 1.5rem; }\n}")]
        default:
            blocks = [("swift", "/// The port to listen on.\n@MainActor func port(from s: String) -> Int? {\n    guard let n = Int(s), (1...65_535).contains(n) else { return nil }\n    return n\n}"),
                      ("ts", "export async function load(id: string): Promise<Item> {\n  const r = await fetch(`/items/${id}`);\n  return r.ok ? r.json() : null; // gone\n}"),
                      ("python", "def ports(lines):\n    \"\"\"The ports in use.\"\"\"\n    return {int(l.split(':')[-1]) for l in lines if ':' in l}"),
                      ("sql", "SELECT port, count(*) FROM listeners\nWHERE since > '2026-12-01' GROUP BY port;")]
        }
        var t = QuickChatTurn(question: "Show me.", answer: blocks.map { "```\($0.0)\n\($0.1)\n```" }.joined(separator: "\n\n"), model: "Sonnet 5.5")
        t.phase = .done; t.seconds = 2.3
        return t
    }
}
