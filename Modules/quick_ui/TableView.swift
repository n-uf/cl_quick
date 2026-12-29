// The UI module (Modules/quick_ui): a Markdown table in an answer (the app's QuickChatBlock.table), drawn as a grid in the answer's own
// style. The header is semibold, the rows are told apart by thin lines (the code block's and the quote's colour), a column is aligned as
// the alignment row says, and a cell is inline Markdown like a paragraph. Column widths fit their content; when the
// answer is narrower than that, the cells wrap inside their columns, and a table with so many columns that wrapping
// can't make it fit scrolls sideways inside its own frame, as a code block's long lines do.

import SwiftUI

/// The columns' widths for a table. `floor` is the narrowest a column is wrapped to (its longest word, and no less than
/// `QCTableLayout.comfort` unless its whole text is shorter); `ideal` is its text on one line.
enum QCTableWidths {
    /// The narrowest a column is wrapped to when it has more text than that: about eleven characters and its padding.
    static let comfort: CGFloat = 96
    /// A column's cap when the table scrolls: a long cell wraps at this width instead of making a very wide column.
    static let scrolling: CGFloat = 240

    static func floors(min: [CGFloat], ideal: [CGFloat]) -> [CGFloat] {
        zip(min, ideal).map { max($0, Swift.min($1, comfort)) }
    }

    /// The widths in `avail` points: each column's ideal when they all fit, else the floors plus what's left over shared
    /// out by how much more each column would like. Never less than the floors (the table then scrolls).
    static func fit(floor: [CGFloat], ideal: [CGFloat], avail: CGFloat) -> [CGFloat] {
        guard ideal.reduce(0, +) > avail else { return ideal }
        let base = floor.reduce(0, +)
        guard base < avail else { return floor }
        let want = zip(ideal, floor).map { $0 - $1 }, wanted = want.reduce(0, +)
        guard wanted > 0 else { return floor }
        let spare = avail - base
        return zip(floor, want).map { $0 + $1 * spare / wanted }
    }

    /// The widths when the table scrolls: ideal, but no wider than `scrolling`, and no narrower than the floors.
    static func scrolled(floor: [CGFloat], ideal: [CGFloat]) -> [CGFloat] {
        zip(floor, ideal).map { max($0, Swift.min($1, scrolling)) }
    }
}

/// The cells of a table, header first, `columns` to a row, laid out as a grid: a row is as tall as its tallest cell and a
/// column as wide as `QCTableWidths` says. Asked for its ideal size (nil width) it answers with the narrowest it wraps to,
/// so ViewThatFits (QCTableView) can tell whether wrapping makes it fit; given a width it uses it.
struct QCTableLayout: Layout {
    let columns: Int
    /// True inside a scroll view: no width is given, the columns take their (capped) ideal widths.
    let scrolling: Bool
    /// True where nothing scrolls (a picture): the table reports no more than it is given, and what doesn't fit is clipped.
    var contain = false

    struct Cache {
        var floor: [CGFloat] = [], ideal: [CGFloat] = []
        /// The rows' heights at the widths they were last worked out for: asked for the table's size and again to place it.
        var rows: (widths: [CGFloat], heights: [CGFloat])?
    }

    func makeCache(subviews: Subviews) -> Cache {
        var c = Cache()
        guard columns > 0 else { return c }
        var min = Array(repeating: CGFloat(0), count: columns), ideal = min
        for (i, v) in subviews.enumerated() {
            let col = i % columns
            min[col] = max(min[col], v.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width)
            ideal[col] = max(ideal[col], v.sizeThatFits(.unspecified).width)
        }
        c.ideal = zip(ideal, min).map { max($0, $1) }
        c.floor = QCTableWidths.floors(min: min, ideal: c.ideal)
        return c
    }

    private func widths(_ proposal: ProposedViewSize, _ cache: Cache) -> [CGFloat] {
        if scrolling { return QCTableWidths.scrolled(floor: cache.floor, ideal: cache.ideal) }
        guard let w = proposal.width, w.isFinite else { return cache.floor }
        return QCTableWidths.fit(floor: cache.floor, ideal: cache.ideal, avail: w)
    }

    private func rowHeights(_ subviews: Subviews, _ widths: [CGFloat], _ cache: inout Cache) -> [CGFloat] {
        if let known = cache.rows, known.widths == widths { return known.heights }
        let heights = stride(from: 0, to: subviews.count, by: columns).map { start in
            (0..<columns).reduce(CGFloat(0)) { h, c in
                let i = start + c
                return i < subviews.count ? max(h, subviews[i].sizeThatFits(ProposedViewSize(width: widths[c], height: nil)).height) : h
            }
        }
        cache.rows = (widths, heights)
        return heights
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        guard columns > 0, !subviews.isEmpty else { return .zero }
        let w = widths(proposal, cache)
        var width = w.reduce(0, +)
        if contain, let given = proposal.width, given.isFinite { width = min(width, given) }
        return CGSize(width: width, height: rowHeights(subviews, w, &cache).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard columns > 0, !subviews.isEmpty else { return }
        let w = widths(ProposedViewSize(width: bounds.width, height: nil), cache)
        let heights = rowHeights(subviews, w, &cache)
        var y = bounds.minY
        for (row, h) in heights.enumerated() {
            var x = bounds.minX
            for c in 0..<columns {
                let i = row * columns + c
                if i < subviews.count {
                    subviews[i].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: w[c], height: h))
                }
                x += w[c]
            }
            y += h
        }
    }
}

/// (Two are equal when they show the same: `inline`, how the app reads a cell, is always the same reading.)
struct QCTableView: View, Equatable {
    let header: [String]
    /// How a column is aligned, as the table's alignment row says.
    let align: [QuickChatAlign]
    let rows: [[String]]
    /// Find in chat: which block of the answer this is, and the matches in it (a cell is the text `column` of the header, then
    /// `columns + row * columns + column`).
    var block = 0
    var marks = QCFindMarks()
    /// Deferred while the turn is actively streaming; enabled once settled.
    var selectable = true
    /// A cell's inline Markdown, as every text of an answer is read.
    let inline: (String) -> AttributedString
    @Environment(\.qcRendering) private var rendering
    @Environment(\.qc) private var qc

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.header == b.header && a.align == b.align && a.rows == b.rows && a.block == b.block && a.marks == b.marks && a.selectable == b.selectable
    }

    private var columns: Int { header.count }

    init(header: [String], align: [QuickChatAlign], rows: [[String]], block: Int, marks: QCFindMarks, selectable: Bool = true, inline: @escaping (String) -> AttributedString) {
        self.header = header; self.align = align; self.rows = rows; self.block = block; self.marks = marks; self.selectable = selectable; self.inline = inline
    }

    var body: some View {
        // wrapped to the width when that fits, else its own scroll view; a picture can't draw one, so it clips instead
        ViewThatFits(in: .horizontal) {
            grid(scrolling: false)
            if rendering {
                grid(scrolling: true, contain: true).clipped()
            } else {
                ScrollView(.horizontal, showsIndicators: true) { grid(scrolling: true) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(qc.line))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func grid(scrolling: Bool, contain: Bool = false) -> some View {
        QCTableLayout(columns: columns, scrolling: scrolling, contain: contain) {
            ForEach(0..<columns, id: \.self) { c in cell(header[c], column: c, head: true, sub: c) }
            ForEach(0..<rows.count, id: \.self) { r in
                ForEach(0..<columns, id: \.self) { c in cell(rows[r][c], column: c, head: false, sub: columns + r * columns + c) }
            }
        }
    }

    private func cell(_ s: String, column c: Int, head: Bool, sub: Int) -> some View {
        QCTableCell(text: s, align: align[c], head: head, block: block, sub: sub, marks: marks, selectable: selectable, inline: inline).equatable()
    }
}

/// One cell: inline Markdown at 13 pt, aligned as its column says, with the row's separator on its top edge (the header sits on the
/// code block's fill instead). Equal while it shows the same (`inline` is always the same reading), so of a table that grows only the cell
/// that does is read again.
private struct QCTableCell: View, Equatable {
    let text: String
    let align: QuickChatAlign
    let head: Bool
    let block: Int
    let sub: Int
    let marks: QCFindMarks
    let selectable: Bool
    let inline: (String) -> AttributedString
    @Environment(\.qc) private var qc

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.text == b.text && a.align == b.align && a.head == b.head && a.block == b.block && a.sub == b.sub && a.marks == b.marks && a.selectable == b.selectable
    }

    var body: some View {
        let shown = text.isEmpty ? AttributedString(" ") : marks.highlighted(QCAnswer.styled(inline(text), qc), block, sub)
        Text(shown)
            .font(.system(size: 13, weight: head ? .semibold : .regular))
            .foregroundColor(qc.text)
            .lineSpacing(3)
            .multilineTextAlignment(align == .right ? .trailing : align == .center ? .center : .leading)
            .qcSelectable(selectable)
            .qcFindAnchor(marks.reveal(block, sub), length: marks.length(shown, block, sub))
            .padding(EdgeInsets(top: 7, leading: 10, bottom: 7, trailing: 10))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: align == .right ? .topTrailing : align == .center ? .top : .topLeading)
            .background(head ? qc.code : Color.clear)
            .overlay(alignment: .top) { if !head { Rectangle().fill(qc.line).frame(height: 1) } }
    }
}
