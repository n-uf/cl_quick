// The UI module (Modules/quick_ui): an answer's Markdown as the blocks it is drawn in, and how a view here gets them. The reading itself is
// the app's (Sources/Markdown.swift, Sources/StreamMarkdown.swift).

import Foundation

public enum QuickChatBlock: Equatable, Sendable {
    case paragraph(String)
    case heading(level: Int, text: String)
    case bullets([String])
    case numbered(start: Int, items: [String])
    case quote(String)
    /// A fenced block: the language (the info string's first word), the words after it (`meta`: "```html code" has
    /// "code"), and whether its closing fence has come (false while the answer is still streaming it).
    case code(language: String, text: String, meta: String = "", closed: Bool = true)
    case rule
    /// A GitHub-style table: the header's cells, how each column is aligned, and the body rows. Every row has as many
    /// cells as the header; a cell is still Markdown source (the inline part is drawn by the view).
    case table(header: [String], align: [QuickChatAlign], rows: [[String]])
}

public enum QuickChatAlign: Equatable, Sendable { case left, center, right }

/// What a fence says of an html block.
public enum QCFence {
    /// "html" or "htm", in any case: the code blocks that have a page.
    public static func isHTML(_ language: String) -> Bool {
        ["html", "htm"].contains(language.trimmingCharacters(in: .whitespaces).lowercased())
    }

    /// An html block's fence says what it is first: ```html code is a snippet to paste (its code first), ```html a page.
    public static func codeFirst(_ meta: String) -> Bool {
        meta.split(whereSeparator: { $0 == " " || $0 == "\t" }).contains { $0.lowercased() == "code" }
    }
}

/// How an answer is read and what its blocks ask: the app's reading of Markdown, its pages, and its keys.
public struct QCAnswerSource {
    let blocks: (String) -> [QuickChatBlock]
    let inline: (String) -> AttributedString
    let pages: QCPageSource
    let act: QCChatActions
    let targets: QCStepTargets
    /// `blocks`: a whole text's. `inline`: the bold, italics, `code` and links of one block's text.
    public init(blocks: @escaping (String) -> [QuickChatBlock], inline: @escaping (String) -> AttributedString, pages: QCPageSource,
                act: QCChatActions, targets: QCStepTargets) {
        self.blocks = blocks; self.inline = inline; self.pages = pages; self.act = act; self.targets = targets
    }
}
