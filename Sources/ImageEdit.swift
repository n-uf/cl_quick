// ImageEdit: the logic of the picture viewer (ImageViewer.swift, ImageOverlay.swift) that needs no view: the zoom steps, where
// the picture and the buttons lie in the panel, the pen's marks (pen, highlighter, box, arrow) and their flattening into a
// picture. Nothing here touches a file: a picture lives only in memory (Images.swift).

import AppKit
import ImageIO

/// The viewer's zoom, in percent of the picture's own pixels (100 % = one picture pixel for one pixel of the screen).
enum QCZoom {
    static let steps: [Double] = [25, 50, 75, 100, 150, 200, 300, 400]
    static var least: Double { steps.first! }
    static var most: Double { steps.last! }

    /// The next step above `percent`; `most` at the top.
    static func zoomIn(from percent: Double) -> Double {
        steps.first { $0 > percent + 0.5 } ?? max(percent, most)
    }

    /// The next step below `percent`; `percent` itself when it is at or under the least (a fit can be lower than any step).
    static func zoomOut(from percent: Double) -> Double {
        steps.last { $0 < percent - 0.5 } ?? percent
    }

    /// `percent` held to the steps' ends.
    static func clamp(_ percent: Double) -> Double { min(max(percent, least), most) }

    /// The percent at which the whole picture is in the viewport: its size at 100 % is `pixels / backing` points. Never
    /// above 100 (a small picture is not enlarged to fill the window), and never zero.
    static func fit(pixels: CGSize, viewport: CGSize, backing: CGFloat) -> Double {
        guard pixels.width > 0, pixels.height > 0, viewport.width > 0, viewport.height > 0, backing > 0 else { return 100 }
        let k = min(viewport.width * backing / pixels.width, viewport.height * backing / pixels.height, 1)
        return max(k * 100, 1)
    }

    /// What the toolbar says: "100 %".
    static func label(_ percent: Double) -> String { "\(Int(percent.rounded())) %" }
    /// …and down a side toolbar, where the line is 24 pt wide: "100%".
    static func shortLabel(_ percent: Double) -> String { "\(Int(percent.rounded()))%" }
}

/// The viewer's toolbar: two pills, the zoom's (−, the percent, +, Fit) and the drawing's (the pencil; while drawing also
/// pen, highlighter, box, arrow, the colour dot, then undo and Reset all past a slim divider). They run along a row over a
/// landscape or square picture and down a column at a portrait one's right edge, in the same order. Fit is greyed while
/// the picture is fitted, never taken away. Lengths are along the toolbar; every pill is `thickness` across.
enum QCViewerBar {
    enum Item: Hashable { case zoomOut, percent, zoomIn, fit, pencil, tool(QCTool), colour, divider, undo, reset }
    enum Group { case zoom, draw }

    /// A key, the pill's padding round its keys, the step between two items, the pill across.
    static let key: CGFloat = QCSpace.small
    static let pad: CGFloat = 3
    static let spacing: CGFloat = 2
    static let thickness: CGFloat = key + 2 * pad
    /// The percent: 40 pt along a row, a 16 pt line down a column.
    static let percentAlong: CGFloat = 40
    static let percentDown: CGFloat = 16
    /// The divider before undo: a hairline with 3 pt at each side of it.
    static let divider: CGFloat = 7
    /// The gap between the zoom's pill and the drawing's.
    static let between: CGFloat = 6
    static let corner: CGFloat = 9

    static let zoom: [Item] = [.zoomOut, .percent, .zoomIn, .fit]
    /// The drawing's pill: none for a picture that can't be drawn on (a sent one); the pencil alone while not drawing.
    static func draw(editable: Bool, pencil: Bool) -> [Item] {
        guard editable else { return [] }
        return pencil ? [.pencil] + QCTool.allCases.map { Item.tool($0) } + [.colour, .divider, .undo, .reset] : [.pencil]
    }
    static func items(_ group: Group, editable: Bool, pencil: Bool) -> [Item] {
        group == .zoom ? zoom : draw(editable: editable, pencil: pencil)
    }

    /// An item's extent along the toolbar.
    static func extent(_ item: Item, vertical: Bool) -> CGFloat {
        switch item {
        case .percent: return vertical ? percentDown : percentAlong
        case .divider: return divider
        default: return key
        }
    }
    /// A pill's length along the toolbar (0: no pill).
    static func length(_ items: [Item], vertical: Bool) -> CGFloat {
        guard !items.isEmpty else { return 0 }
        return items.reduce(2 * pad) { $0 + extent($1, vertical: vertical) } + spacing * CGFloat(items.count - 1)
    }
    /// Where an item starts along its pill.
    static func offset(of item: Item, in items: [Item], vertical: Bool) -> CGFloat? {
        guard let i = items.firstIndex(of: item) else { return nil }
        return items[..<i].reduce(pad) { $0 + extent($1, vertical: vertical) + spacing }
    }
    /// The item at `p` (a point of the pill, from its top left): its own square and half the step to each neighbour, so
    /// the pointer runs from key to key along the pill with no flicker; nil on the pill's padding (all round) and on the
    /// divider (which is no key).
    static func item(at p: CGPoint, in items: [Item], vertical: Bool) -> Item? {
        let along = vertical ? p.y : p.x, across = vertical ? p.x : p.y
        guard across >= pad, across < pad + key, along >= pad, along < length(items, vertical: vertical) - pad else { return nil }
        var at = pad
        for item in items {
            let end = at + extent(item, vertical: vertical) + spacing / 2
            if along < end { return item == .divider ? nil : item }
            at = end + spacing / 2
        }
        return nil
    }
}

/// Where the picture, the toolbar and the ✕ lie in the overlay that fills the chat panel (a flipped space: y grows
/// downward). A pure function of the panel's size and the picture's size (in points at 100 %): the zoom never moves
/// anything, as a zoomed picture moves inside its fitted frame.
///   - The ✕ stands alone in the panel's top right corner.
///   - A landscape or square picture: the toolbar on a 46 pt row on top (the ✕'s row), the picture under it with an even
///     10 pt margin at its sides and below; the block of row and picture centred in the panel.
///   - A portrait picture: 10 pt above and below it, the toolbar down its right edge, top-aligned with it (below the ✕ if
///     it would stand under it); the block of picture and toolbar centred in the panel.
enum QCViewerLayout {
    /// The even margin round the picture.
    static let margin: CGFloat = 10
    /// The toolbar's row on top (shared with the ✕).
    static let row: CGFloat = 46
    /// The ✕: its side, and its distance from the panel's top and right edges.
    static let closeSide: CGFloat = 30
    static let inset: CGFloat = 8
    /// A portrait picture's right edge to its toolbar.
    static let toBar: CGFloat = 8
    /// The least distance from a toolbar or the card to the panel's edge, or from a toolbar to the ✕.
    static let edge: CGFloat = 8
    /// The colour card's distance from the toolbar.
    static let cardGap: CGFloat = 6
    /// The picture's rounded corners.
    static let corner: CGFloat = 10

    enum Side { case top, right }
    /// Wider than tall, or square: the toolbar on top. Taller than wide: at the right.
    static func side(of picture: CGSize) -> Side { picture.height > picture.width ? .right : .top }

    static func close(in size: CGSize) -> CGRect {
        CGRect(x: size.width - inset - closeSide, y: inset, width: closeSide, height: closeSide)
    }

    /// The room the picture may fill in a panel of `size`: what is left after the toolbar and the margins.
    static func box(_ side: Side, in size: CGSize) -> CGRect {
        switch side {
        case .top:
            return CGRect(x: margin, y: row, width: max(size.width - 2 * margin, 1), height: max(size.height - row - margin, 1))
        case .right:
            return CGRect(x: margin, y: margin, width: max(size.width - 2 * margin - toBar - QCViewerBar.thickness, 1),
                          height: max(size.height - 2 * margin, 1))
        }
    }

    /// The picture's fitted size in `box`: as large as fits, never past 100 %.
    static func fitted(_ picture: CGSize, in box: CGSize) -> CGSize {
        guard picture.width > 0, picture.height > 0 else { return CGSize(width: 1, height: 1) }
        let k = min(box.width / picture.width, box.height / picture.height, 1)
        return CGSize(width: max(picture.width * k, 1), height: max(picture.height * k, 1))
    }

    /// The least side of the picture's frame (never more than the room): a small picture sits in the middle of it at its
    /// fit (100 %), and zoomed in it has room to be looked at and drawn on.
    static let leastSide: CGFloat = 160
    /// The picture's frame in `box`: its fitted size, at least `leastSide` (or the room) each way.
    static func frame(_ picture: CGSize, in box: CGSize) -> CGSize {
        let fit = fitted(picture, in: box)
        return CGSize(width: max(fit.width, min(box.width, leastSide)), height: max(fit.height, min(box.height, leastSide)))
    }

    /// The least panel the lightbox lays out in for a picture (a user's live resize stops there while it is up): across,
    /// the longest toolbar and the ✕ with their edges; down, a toolbar row with room for the colour card under it, or a
    /// side toolbar starting below the ✕.
    static func least(for picture: CGSize, editable: Bool) -> CGSize {
        func longest(_ vertical: Bool) -> CGFloat {
            QCViewerBar.length(QCViewerBar.zoom, vertical: vertical)
                + (editable ? QCViewerBar.between + QCViewerBar.length(QCViewerBar.draw(editable: true, pencil: true), vertical: vertical) : 0)
        }
        let width = edge + longest(false) + edge + closeSide + inset
        switch side(of: picture) {
        case .top: return CGSize(width: width, height: editable ? cardReach : row + margin + 60)
        case .right: return CGSize(width: width, height: inset + closeSide + edge + longest(true) + edge)
        }
    }

    /// From the top of a top toolbar's row to the bottom of the colour card dropped from it, with the edge below (164 pt).
    static var cardReach: CGFloat {
        ((row - QCViewerBar.thickness) / 2).rounded() + QCViewerBar.thickness + cardGap + QCPenCard.size.height + edge
    }

    struct Placed: Equatable {
        var side: Side
        /// The picture's frame: its fitted size (at least `leastSide` each way, the picture in its middle), wherever the
        /// zoom is.
        var picture: CGRect
        var zoomBar: CGRect
        /// .zero: no drawing pill (a sent picture).
        var drawBar: CGRect
        var close: CGRect
        var vertical: Bool { side == .right }
    }

    /// Everything's place. The toolbar's place is set by its longest state (drawing), so the pencil, a press on which makes
    /// the toolbar longer, never moves from under the pointer.
    static func place(picture: CGSize, in size: CGSize, editable: Bool, pencil: Bool) -> Placed {
        let side = side(of: picture)
        let vertical = side == .right
        let x = close(in: size)
        let fit = frame(picture, in: box(side, in: size).size)
        let zl = QCViewerBar.length(QCViewerBar.zoom, vertical: vertical)
        let dl = QCViewerBar.length(QCViewerBar.draw(editable: editable, pencil: pencil), vertical: vertical)
        let longestDraw = QCViewerBar.length(QCViewerBar.draw(editable: editable, pencil: true), vertical: vertical)
        let longest = zl + (longestDraw > 0 ? QCViewerBar.between + longestDraw : 0)
        let t = QCViewerBar.thickness
        switch side {
        case .top:
            let top = max(((size.height - (row + fit.height + margin)) / 2).rounded(), 0)
            let pic = CGRect(x: ((size.width - fit.width) / 2).rounded(), y: top + row, width: fit.width, height: fit.height)
            let y = top + ((row - t) / 2).rounded()
            var x0 = ((size.width - longest) / 2).rounded()
            if y < x.maxY + edge { x0 = min(x0, x.minX - edge - longest) }          // on the ✕'s row: never under it
            x0 = max(x0, edge)
            let zoomBar = CGRect(x: x0, y: y, width: zl, height: t)
            let drawBar = dl > 0 ? CGRect(x: x0 + zl + QCViewerBar.between, y: y, width: dl, height: t) : .zero
            return Placed(side: side, picture: pic, zoomBar: zoomBar, drawBar: drawBar, close: x)
        case .right:
            let left = ((size.width - (fit.width + toBar + t)) / 2).rounded()
            let pic = CGRect(x: max(left, margin), y: ((size.height - fit.height) / 2).rounded(), width: fit.width, height: fit.height)
            let bx = (pic.maxX + toBar).rounded()
            var y = barTop(barX: bx, picture: pic, close: x)
            y = max(min(y, size.height - edge - longest), edge)
            let zoomBar = CGRect(x: bx, y: y, width: t, height: zl)
            let drawBar = dl > 0 ? CGRect(x: bx, y: y + zl + QCViewerBar.between, width: t, height: dl) : .zero
            return Placed(side: side, picture: pic, zoomBar: zoomBar, drawBar: drawBar, close: x)
        }
    }

    /// A side toolbar's top: level with the picture's, or below the ✕ when it would stand under it.
    private static func barTop(barX: CGFloat, picture: CGRect, close x: CGRect) -> CGFloat {
        barX + QCViewerBar.thickness > x.minX - edge / 2 ? max(picture.minY, x.maxY + edge) : picture.minY
    }

    /// How tall the bar grows for a picture while the viewer is up (A3: it hugs the block, so no dim is left above or
    /// below): the toolbar's row, the picture's frame and the margin, or a portrait picture with its margins and room for
    /// the drawing toolbar down its side; never more than `limit`. A picture that can be drawn on under a top toolbar gets
    /// room for the colour card below the row too, so the card never covers the toolbar: the block is centred, so the bar
    /// is as much taller again as the card reaches past the block. (The frame's 160 pt floor already gives a 216 pt block;
    /// this holds when the room is less than that.)
    static func height(for picture: CGSize, width: CGFloat, limit: CGFloat, editable: Bool) -> CGFloat {
        let size = CGSize(width: width, height: limit)
        let side = side(of: picture)
        let fit = frame(picture, in: box(side, in: size).size)
        switch side {
        case .top:
            let block = row + fit.height + margin
            return min(limit, (editable ? max(block, 2 * cardReach - block) : block).rounded(.up))
        case .right:
            let need = (fit.height + 2 * margin).rounded(.up)
            let longest = QCViewerBar.length(QCViewerBar.zoom, vertical: true)
                + (editable ? QCViewerBar.between + QCViewerBar.length(QCViewerBar.draw(editable: true, pencil: true), vertical: true) : 0)
            let left = ((width - (fit.width + toBar + QCViewerBar.thickness)) / 2).rounded()
            let pic = CGRect(x: max(left, margin), y: margin, width: fit.width, height: fit.height)
            let top = barTop(barX: (pic.maxX + toBar).rounded(), picture: pic, close: close(in: CGSize(width: width, height: need)))
            return min(limit, max(need, top + longest + edge))
        }
    }

    /// The colour card's frame: from a top toolbar it drops down, `cardGap` below it, centred on the colour dot; from a side
    /// toolbar it opens to the left, level with the dot. Over the picture, kept `edge` inside the panel.
    static func card(_ card: CGSize, dot: CGRect, bar: CGRect, vertical: Bool, in size: CGSize) -> CGRect {
        var x: CGFloat, y: CGFloat
        if vertical {
            x = bar.minX - cardGap - card.width
            y = dot.minY
        } else {
            x = (dot.midX - card.width / 2).rounded()
            y = bar.maxY + cardGap
        }
        x = max(min(x, size.width - edge - card.width), edge)
        y = max(min(y, size.height - edge - card.height), edge)
        if !vertical { y = max(y, bar.maxY + cardGap) }          // never over the toolbar, even in a panel too short for it
        return CGRect(x: x, y: y, width: card.width, height: card.height)
    }
}

/// What the pen draws.
enum QCTool: CaseIterable {
    case pen, highlighter, box, arrow
    var name: String {
        switch self { case .pen: return "Pen"; case .highlighter: return "Highlighter"; case .box: return "Box"; case .arrow: return "Arrow" }
    }
    var symbol: String {
        switch self { case .pen: return "scribble"; case .highlighter: return "highlighter"; case .box: return "rectangle"; case .arrow: return "arrow.up.right" }
    }
}

/// The pen's thickness, in picture pixels at 100 % (more on a large picture: QCStroke.scale).
enum QCThickness: CaseIterable {
    case thin, medium, thick
    var pixels: CGFloat { switch self { case .thin: return 2; case .medium: return 4; case .thick: return 8 } }
    var name: String { switch self { case .thin: return "Thin"; case .medium: return "Medium"; case .thick: return "Thick" } }
}

/// The pen's colours: red first, as it opens.
enum QCInk: CaseIterable {
    case red, orange, yellow, green, blue, white
    var name: String { "\(self)".capitalized }
    var rgb: (r: Double, g: Double, b: Double) {
        switch self {
        case .red: return (0xEF / 255.0, 0x44 / 255.0, 0x44 / 255.0)
        case .orange: return (0xF9 / 255.0, 0x73 / 255.0, 0x16 / 255.0)
        case .yellow: return (0xFA / 255.0, 0xCC / 255.0, 0x15 / 255.0)
        case .green: return (0x22 / 255.0, 0xC5 / 255.0, 0x5E / 255.0)
        case .blue: return (0x3B / 255.0, 0x82 / 255.0, 0xF6 / 255.0)
        case .white: return (1, 1, 1)
        }
    }
    func cg(alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: alpha) }
}

/// The pen's settings: the last tool, colour and thickness used, kept in memory for the run (QCImageViewer.pen), never
/// written anywhere.
struct QCPen: Equatable {
    var tool = QCTool.pen
    var ink = QCInk.red
    var thickness = QCThickness.medium
}

/// One mark: its points in the picture's own pixels, from the top left (so it stays put under any zoom), and how it is drawn.
/// A pen or a highlighter stroke has every point the hand passed; a box and an arrow have their two corners (start, end).
struct QCStroke: Equatable {
    var points: [CGPoint]
    var tool = QCTool.pen
    var ink = QCInk.red
    var thickness = QCThickness.medium

    /// How much wider than the thickness names a mark is drawn on a picture of this size: 1 up to 900 px on its long side,
    /// then in step with it, so it still shows when the picture is fitted.
    static func scale(forPixels size: CGSize) -> CGFloat { max(1, max(size.width, size.height) / 900) }
    /// The highlighter is this much wider than the pen of the same thickness, and this opaque.
    static let highlighterWidth: CGFloat = 3
    static let highlighterAlpha: CGFloat = 0.35

    /// The line's width in picture pixels.
    func width(forPixels size: CGSize) -> CGFloat {
        thickness.pixels * Self.scale(forPixels: size) * (tool == .highlighter ? Self.highlighterWidth : 1)
    }

    /// A box or an arrow with no length is no mark.
    var isMark: Bool {
        switch tool {
        case .pen, .highlighter: return !points.isEmpty
        case .box, .arrow:
            guard let a = points.first, let b = points.last else { return false }
            return hypot(b.x - a.x, b.y - a.y) >= 1
        }
    }
}

enum QCImageEdit {
    /// Draws `marks` in `ctx`, whose space is the picture's own pixels from the top left (y grows downward): the flatten's
    /// bitmap is turned to it first, and a flipped view's context already is. A pen stroke is drawn as one path, a
    /// highlighter stroke as one path too, in a translucent colour, so where it crosses itself it is no darker.
    static func draw(_ marks: [QCStroke], in ctx: CGContext, pixels: CGSize) {
        for s in marks where s.isMark {
            ctx.saveGState()
            defer { ctx.restoreGState() }
            let w = s.width(forPixels: pixels)
            let color = s.ink.cg(alpha: s.tool == .highlighter ? QCStroke.highlighterAlpha : 1)
            ctx.setStrokeColor(color)
            ctx.setFillColor(color)
            ctx.setLineWidth(w)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            switch s.tool {
            case .pen, .highlighter:
                if s.points.count == 1 {
                    let c = s.points[0]
                    ctx.fillEllipse(in: CGRect(x: c.x - w / 2, y: c.y - w / 2, width: w, height: w))
                } else {
                    ctx.beginPath()
                    ctx.move(to: s.points[0])
                    for q in s.points.dropFirst() { ctx.addLine(to: q) }
                    ctx.strokePath()
                }
            case .box:
                let a = s.points[0], b = s.points[s.points.count - 1]
                ctx.setLineJoin(.miter)
                ctx.stroke(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)))
            case .arrow:
                let a = s.points[0], b = s.points[s.points.count - 1]
                let len = hypot(b.x - a.x, b.y - a.y)
                let angle = atan2(b.y - a.y, b.x - a.x)
                let head = min(len * 0.5, max(w * 4.5, 12 * QCStroke.scale(forPixels: pixels)))
                ctx.beginPath()
                ctx.move(to: a)
                ctx.addLine(to: b)
                for turn in [CGFloat.pi * 0.86, -CGFloat.pi * 0.86] {
                    ctx.move(to: CGPoint(x: b.x + head * cos(angle + turn), y: b.y + head * sin(angle + turn)))
                    ctx.addLine(to: b)
                }
                ctx.strokePath()
            }
        }
    }

    /// The picture as a CGImage, decoded from its bytes (in memory).
    static func decode(_ image: QCImage) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(image.payload.data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(src) > 0 else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// `image` with `strokes` drawn into it, encoded by the same rules as one that comes in (Images.swift: PNG, else JPEG
    /// under the byte target, at most `maxSide`), with its thumbnail. It keeps `image`'s id and its place in the order. nil
    /// when there is nothing to draw, or the picture can't be read or made small enough.
    static func flatten(_ image: QCImage, strokes: [QCStroke]) -> QCImage? {
        let drawn = strokes.filter(\.isMark)
        guard !drawn.isEmpty, let cg = decode(image) else { return nil }
        let w = cg.width, h = cg.height
        // a picture with no alpha channel stays without one (as QCImages.resized keeps it)
        let alpha: Bool
        switch cg.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: alpha = false
        default: alpha = true
        }
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: (alpha ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast).rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        // marks are from the top left; a CGContext's origin is the bottom left
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        draw(drawn, in: ctx, pixels: CGSize(width: w, height: h))
        guard let flat = ctx.makeImage(), case .success(let made) = QCImages.make(base: flat, side: max(w, h), id: image.id) else { return nil }
        made.order = image.order
        _ = made.card                      // the card's picture is made here, off the main thread, for the card it takes the place of
        return made
    }
}
