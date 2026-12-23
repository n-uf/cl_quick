// PagePolicy: the Content-Security-Policy an html block's page is loaded under, wherever it is shown (in the chat,
// InlinePage.swift, and in the Preview window, HTMLPreview.swift: both load through QCHTMLPreview.load, which seals the page
// here and nowhere else). It is one more wall, WebKit's own and inside the page, beside the ones in HTMLPreview.swift
// (JavaScript off, the block-all rule list, the navigation rule, the click guard): each holds with the others gone.
//
// What a page made by a chat needs is its own text, its inline styles and pictures it carries itself, so that is what gets
// through; everything else is refused by default, and nothing is ever let through from the network. Checks/pagepolicy.sh
// holds WebKit to it, with none of the other walls up.

import Foundation

enum QCPagePolicy {
    /// The policy. `default-src 'none'` refuses every kind of load that isn't named (fonts, media, fetches, sockets, workers, a
    /// manifest); scripts, plug-ins and frames are named all the same, so that a wider default some day can't let them in.
    static let content = [
        "default-src 'none'",
        "style-src 'unsafe-inline'",          // <style> and style="…": no style sheet by its address
        "img-src data:",                      // a picture inside the page's own text: none by its address
        "script-src 'none'",
        "object-src 'none'",
        "frame-src 'none'",
        "base-uri 'none'",                    // (default-src doesn't cover these two)
        "form-action 'none'",
    ].joined(separator: "; ")

    static let meta = "<meta http-equiv=\"Content-Security-Policy\" content=\"\(content)\">"

    /// `html` with the policy before anything of it, so nothing in the page is read before the policy is, and nothing the page
    /// says can take it back (a page's own policy can only refuse more). The page follows whole and unchanged. A doctype counts
    /// only in front, so the page's own is put there too (a page without one stays in quirks mode, as it was); the second one,
    /// in the page, is ignored, as the HTML standard has it.
    static func sealed(_ html: String) -> String {
        doctype(of: html) + meta + (html.unicodeScalars.first == "\u{FEFF}" ? String(html.unicodeScalars.dropFirst()) : html)
    }

    /// The doctype `html` begins with (after blanks, comments and an XML line), as it is written; "" without one. Only a
    /// `<!doctype` up to its first `>` is ever given back: to the page's parser that is one whole token, so what comes after it
    /// is read as its own. Read byte by byte for that reason: to Swift a `>` and a mark after it are one character.
    static func doctype(of html: String) -> String {
        let s = Array(html.utf8)
        var i = s.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
        /// Where the text goes on after the next `end`; nil when it never comes.
        func after(_ end: String, from: Int) -> Int? {
            let e = Array(end.utf8)
            var j = from
            while j + e.count <= s.count {
                if s[j..<(j + e.count)].elementsEqual(e) { return j + e.count }
                j += 1
            }
            return nil
        }
        func at(_ word: String) -> Bool {
            let w = Array(word.utf8)
            return i + w.count <= s.count && zip(s[i..<(i + w.count)], w).allSatisfy { ($0 >= 0x41 && $0 <= 0x5A ? $0 + 0x20 : $0) == $1 }
        }
        while i < s.count {
            if [0x20, 0x09, 0x0A, 0x0C, 0x0D].contains(s[i]) {
                i += 1
            } else if at("<!--") {
                guard let next = after("-->", from: i + 4) else { return "" }
                i = next
            } else if at("<?") {
                guard let next = after(">", from: i) else { return "" }
                i = next
            } else {
                break
            }
        }
        guard at("<!doctype"), let end = after(">", from: i) else { return "" }
        return String(decoding: s[i..<end], as: UTF8.self)
    }
}
