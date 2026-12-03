// ImageEdit: the logic of the picture viewer (ImageViewer.swift, ImageOverlay.swift) that needs no view: the zoom steps, where
// the picture and the buttons lie in the panel, the pen's marks (pen, highlighter, box, arrow) and their flattening into a
// picture. Nothing here touches a file: a picture lives only in memory (Images.swift).

import AppKit
import ImageIO
import cl_quick_ui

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

    /// The percent at which the picture takes the most of the viewport: as large as fits, above 100 as well (a user's resize
    /// of the panel asks for the most room used), at most the top step.
    static func fill(pixels: CGSize, viewport: CGSize, backing: CGFloat) -> Double {
        guard pixels.width > 0, pixels.height > 0, viewport.width > 0, viewport.height > 0, backing > 0 else { return 100 }
        let k = min(viewport.width * backing / pixels.width, viewport.height * backing / pixels.height)
        return min(max(k * 100, 1), most)
    }

    /// What the toolbar says: "100 %".
    static func label(_ percent: Double) -> String { "\(Int(percent.rounded())) %" }
    /// …and down a side toolbar, where the line is 24 pt wide: "100%".
    static func shortLabel(_ percent: Double) -> String { "\(Int(percent.rounded()))%" }
}

/// The viewer's toolbar: one capsule in the window's clear top strip, 34 pt tall: the zoom group (−, the percent, +, Fit), a
/// thin divider, then the drawing group (the pencil; while drawing also pen, highlighter, box, arrow, the colour dot, undo
/// and Reset all). A picture that can't be drawn on (a sent one) has the zoom group alone. Fit is greyed while the picture
/// is fitted, never taken away. The one list gives the capsule its keys, the layout its length and the pointer its keys
/// (QCViewerOverlay.cursor), so the three always agree. Every key is a 28 pt round hit area; the percent is plain text at a
/// fixed width, so no key shifts when it changes.
enum QCViewerBar {
    /// `divider` sets the zoom group off from what follows; `copyDivider` sets the drawing group (when there is one) off from Copy
    /// (a second divider is its own item: an item list is keyed by its items).
    enum Item: Hashable { case zoomOut, percent, zoomIn, fit, divider, pencil, tool(QCTool), colour, undo, reset, copyDivider, copy }

    /// A key (the chat's corner buttons' square), the gap between two items, the capsule's padding round its keys (none) and its
    /// height. The capsule takes the ✕'s look: the chat's darker capsule, 28 pt keys on a 2 pt gap.
    static let key: CGFloat = QCSpace.row
    static let spacing: CGFloat = 2
    static let pad: CGFloat = 0
    static let thickness: CGFloat = key + 2 * pad
    /// The percent's width: fixed, so "100 %" and "25 %" take the same room.
    static let percentWidth: CGFloat = 46
    /// The divider: a hairline with 3 pt at each side of it.
    static let divider: CGFloat = 7

    static let zoom: [Item] = [.zoomOut, .percent, .zoomIn, .fit]
    /// The drawing group: none for a picture that can't be drawn on (a sent one); the pencil alone while not drawing.
    static func draw(editable: Bool, pencil: Bool) -> [Item] {
        guard editable else { return [] }
        return pencil ? [.pencil] + QCTool.allCases.map { Item.tool($0) } + [.colour, .undo, .reset] : [.pencil]
    }
    /// The whole capsule: the zoom group, then a divider and the drawing group when there is one, then Copy (the picture with
    /// its marks), last, whether or not the pencil is on, set off by a divider: the second one with a drawing group, else the first.
    static func items(editable: Bool, pencil: Bool) -> [Item] {
        let d = draw(editable: editable, pencil: pencil)
        return d.isEmpty ? zoom + [.divider, .copy] : zoom + [.divider] + d + [.copyDivider, .copy]
    }

    /// An item's extent along the capsule.
    static func extent(_ item: Item) -> CGFloat {
        switch item {
        case .percent: return percentWidth
        case .divider, .copyDivider: return divider
        default: return key
        }
    }
    /// The capsule's length (0: nothing).
    static func length(_ items: [Item]) -> CGFloat {
        guard !items.isEmpty else { return 0 }
        return items.reduce(2 * pad) { $0 + extent($1) } + spacing * CGFloat(items.count - 1)
    }
    /// Where an item starts along the capsule.
    static func offset(of item: Item, in items: [Item]) -> CGFloat? {
        guard let i = items.firstIndex(of: item) else { return nil }
        return items[..<i].reduce(pad) { $0 + extent($1) + spacing }
    }
    /// The item at `p` (a point of the capsule, from its top left): its own square and half the gap to each neighbour, so the
    /// pointer runs from key to key along the capsule with no flicker; nil on the divider (which is no key).
    static func item(at p: CGPoint, in items: [Item]) -> Item? {
        guard p.y >= pad, p.y < pad + key, p.x >= pad, p.x < length(items) - pad else { return nil }
        var at = pad
        for item in items {
            let end = at + extent(item) + spacing / 2
            if p.x < end { return item == .divider || item == .copyDivider ? nil : item }
            at = end + spacing / 2
        }
        return nil
    }
}

/// Where the picture's surface, the capsule and the ✕ lie in the overlay that fills the chat panel (a flipped space: y grows
/// downward), and how big the panel itself is while the viewer is up. One window with a clear top strip:
///   - The top `strip` (44 pt) is transparent and part of the same panel window: the tools capsule is centred in it, the ✕
///     (the chat's close button, with Cancel beside it while marks are unsaved) at its right end. Pressed anywhere else in it, the window is dragged (`dragsWindow`).
///   - Under it the picture's surface: edge to edge, rounded corners, no frame round it. The picture is drawn in it at the
///     zoom (a smaller one in the middle, on a dark ground; a larger one pans inside).
///   - The panel follows the picture at the zoom (`panelSize`, `frame`): the zoomed picture's height and the strip, a surface
///     of at least 200 pt, never narrower than the bar was (a portrait picture hugs its width), at most 85 % of the screen's
///     visible frame, strip included. Its top edge is the bar's top edge plus the strip (the picture starts where the bar's
///     top was), it grows sideways around the bar's middle, and it is slid back in where it would leave the visible frame.
enum QCViewerLayout {
    /// The clear strip on top, where the capsule and the ✕ are.
    static let strip: CGFloat = 44
    /// The surface's rounded corners.
    static let corner: CGFloat = 12
    /// The ✕: its side, and its distance from the panel's right edge (a little in, off macOS's resize zone).
    static let closeSide: CGFloat = QCSpace.row          // the chat's corner button's square (QCCornerButton)
    static let closeInset: CGFloat = 6
    /// The least distance from the capsule to the panel's edge or the ✕, and from the card to the panel's edge.
    static let edge: CGFloat = 8
    /// The colour card's distance below the strip (it drops over the picture, never above the strip).
    static let cardGap: CGFloat = 4
    /// The least height of the picture's surface, and the least width of a portrait picture's panel (the chat's own least
    /// width, QuickChatRoot.minWidth, when that is more).
    static let surfaceFloor: CGFloat = 200
    static let portraitFloor: CGFloat = 300
    /// The share of the screen's visible frame the panel may take, strip included.
    static let capShare: CGFloat = 0.85
    /// The Cancel key, just left of the ✕ (the same height): its width and its gap to the ✕. A picture that can be drawn on
    /// keeps its room in the strip all the time, so the capsule never moves when the first mark brings the key out.
    /// Cancel and the ✕ share their own capsule at the strip's right end (the chat's darker capsule, a 2 pt gap between them);
    /// Cancel is the word at 12.5 pt semibold with 8 pt of padding each side: 58 pt.
    static let cancelWidth: CGFloat = 58
    static let cancelGap: CGFloat = 2
    /// Apply, which takes the ✕'s place at the same right end while there are marks not yet saved ("Cancel | Apply"): the word
    /// at 12.5 pt semibold with 8 pt of padding each side. The capsule's right edge stays put; it grows to the left.
    static let applyWidth: CGFloat = 50
    /// The window's resize zones, which are macOS's: a band this wide inside every edge and a square this size at every
    /// corner. A press there is the window server's to resize with, so nothing of the lightbox takes it (not the strip's drag,
    /// not the overlay's views).
    static let resizeBand: CGFloat = 6
    static let resizeCorner: CGFloat = 14

    /// The ✕, at the right end of the strip, level with the capsule.
    static func close(in size: CGSize) -> CGRect {
        CGRect(x: size.width - closeInset - closeSide, y: ((strip - closeSide) / 2).rounded(.down), width: closeSide, height: closeSide)
    }

    /// The Apply key's place (whether it is shown or not): in the ✕'s place, its right edge the ✕'s, level with it.
    static func apply(in size: CGSize) -> CGRect {
        let x = close(in: size)
        return CGRect(x: x.maxX - applyWidth, y: x.minY, width: applyWidth, height: closeSide)
    }

    /// The Cancel key's place (whether it is shown or not): just left of Apply, level with it.
    static func cancel(in size: CGSize) -> CGRect {
        let a = apply(in: size)
        return CGRect(x: a.minX - cancelGap - cancelWidth, y: a.minY, width: cancelWidth, height: closeSide)
    }

    /// A zone of the picture card's visible top, which is 44 pt under the window's top edge: the card's top edge and its two
    /// top corners resize the window as the window's own top edge and corners would (QCViewerOverlay's resize loop).
    enum CardZone: Equatable { case top, topLeft, topRight }

    /// The card zone at a point of the panel (flipped: from its top left): a band of `resizeBand` along the card's top edge,
    /// a `resizeCorner` square at each top corner. All of it is under the strip, so it never meets the capsule, Cancel, Apply
    /// or the ✕. (The sides and the bottom are the window's own: the card is edge to edge there.)
    static func cardZone(at p: CGPoint, in size: CGSize) -> CardZone? {
        guard p.y >= strip, p.y < strip + resizeCorner, p.x >= 0, p.x <= size.width else { return nil }
        if p.x < resizeCorner { return .topLeft }
        if p.x > size.width - resizeCorner { return .topRight }
        return p.y < strip + resizeBand ? .top : nil
    }

    /// The window's own resize zones: its four edges and four corners.
    enum WindowZone: Equatable { case top, bottom, left, right, topLeft, topRight, bottomLeft, bottomRight }

    /// The window's resize zone at a point of the panel (flipped: from its top left), none off the edges and corners: a band of
    /// `resizeBand` inside every edge, a `resizeCorner` square at every corner.
    static func windowZone(at p: CGPoint, in size: CGSize) -> WindowZone? {
        guard p.x >= 0, p.y >= 0, p.x <= size.width, p.y <= size.height else { return nil }
        let left = p.x < resizeCorner, right = p.x > size.width - resizeCorner, up = p.y < resizeCorner, down = p.y > size.height - resizeCorner
        if (left || right) && (up || down) { return up ? (left ? .topLeft : .topRight) : (left ? .bottomLeft : .bottomRight) }
        if p.x < resizeBand { return .left }
        if p.x > size.width - resizeBand { return .right }
        if p.y < resizeBand { return .top }
        if p.y > size.height - resizeBand { return .bottom }
        return nil
    }

    /// Whether a point of the panel (flipped: from its top left) is in a resize zone of the window.
    static func inResizeZone(_ p: CGPoint, in size: CGSize) -> Bool { windowZone(at: p, in: size) != nil }

    /// The picture's surface: all of the panel under the strip.
    static func surface(in size: CGSize) -> CGRect {
        CGRect(x: 0, y: strip, width: max(size.width, 1), height: max(size.height - strip, 1))
    }

    /// Taller than wide: a portrait picture, whose panel hugs its width.
    static func isPortrait(_ picture: CGSize) -> Bool { picture.height > picture.width }

    /// The most the panel may be on a screen with this visible frame: 85 % each way, strip included.
    static func cap(of visible: CGRect) -> CGSize {
        CGSize(width: (visible.width * capShare).rounded(.down), height: (visible.height * capShare).rounded(.down))
    }

    /// The room the picture may fill at most: the cap less the strip (what Fit fits it in).
    static func room(cap: CGSize) -> CGSize { CGSize(width: cap.width, height: max(cap.height - strip, 1)) }

    /// The least width the capsule and the ✕ need (the capsule's longest state, so the pencil never changes the panel's width).
    static func leastWidth(editable: Bool) -> CGFloat {
        edge + QCViewerBar.length(QCViewerBar.items(editable: editable, pencil: true)) + edge + (editable ? cancelWidth + cancelGap + applyWidth : closeSide) + closeInset
    }

    /// The least panel the lightbox lays out in (a user's live resize stops there while it is up): the longest capsule and
    /// the ✕ across; down, the strip and, for a picture that can be drawn on, room for the colour card under it.
    static func least(editable: Bool) -> CGSize {
        CGSize(width: leastWidth(editable: editable),
               height: strip + (editable ? cardGap + QCPenCard.size.height + edge : 120))
    }

    /// The panel's size for a picture shown at `zoomed` points (its size at the zoom), over a bar `savedWidth` wide, on a
    /// screen with this `cap`: the zoomed height and the strip (the surface at least 200 pt), the zoomed width but never
    /// narrower than the bar (a portrait picture: than 300 pt, or the chat's least width), at most the cap. Never shorter than
    /// `leastHeight`, the least the chat's own content lays out in (a bar with an attachment row and a long draft), so the
    /// frame set is one AppKit does not adjust afterwards.
    /// `userSized`: the panel hugs a picture the user's resize zoomed to fill the surface: the floors are then the least the
    /// resize guard allows (`least`), not the bar's width, the portrait width or the 200 pt surface, so the size the user
    /// dragged to is not sprung back to something larger with bands.
    static func panelSize(zoomed: CGSize, savedWidth: CGFloat, editable: Bool, cap: CGSize, leastHeight: CGFloat = 0, userSized: Bool = false) -> CGSize {
        let least = leastWidth(editable: editable)
        let floorW = userSized ? least : isPortrait(zoomed) ? max(portraitFloor, QuickChatRoot.minWidth, least) : max(savedWidth, least)
        let w = min(max(zoomed.width, floorW), max(cap.width, least))
        let leastH = userSized ? Self.least(editable: editable).height : 0
        let h = max(min(strip + max(zoomed.height, userSized ? 0 : surfaceFloor), cap.height), leastHeight, leastH)
        // up to the whole point, but a hair over one (450.00000000000006 from the zoom's arithmetic) is not a point more
        return CGSize(width: (w - 0.01).rounded(.up), height: (h - 0.01).rounded(.up))
    }

    /// The panel's frame (screen coordinates: y grows upward): the bar's top edge plus the strip is its top, so the picture
    /// starts where the bar's top was; it grows sideways around the bar's middle; and it is slid inside `visible` (near the
    /// top of the screen it sits just under the menu bar and the picture starts lower).
    static func frame(size: CGSize, saved: CGRect, visible: CGRect) -> CGRect {
        frame(size: size, top: saved.maxY, midX: saved.midX, visible: visible)
    }

    /// The same from an anchor: `top` is the bar's top edge (the window's is `strip` above it), `midX` the bar's middle.
    /// The anchor is where the bar was, and follows the window when the user moves it (QuickChat.lightboxAnchor).
    static func frame(size: CGSize, top: CGFloat, midX: CGFloat, visible: CGRect) -> CGRect {
        var f = CGRect(x: (midX - size.width / 2).rounded(), y: top + strip - size.height, width: size.width, height: size.height)
        f.origin.x = min(max(f.minX, visible.minX), visible.maxX - f.width)
        f.origin.y = min(max(f.minY, visible.minY), visible.maxY - f.height)
        return f
    }

    struct Placed: Equatable {
        /// The picture's surface (under the strip).
        var surface: CGRect
        /// The capsule, centred in the strip.
        var capsule: CGRect
        var close: CGRect
        /// Cancel and Apply (the ✕'s place) while there are marks not yet saved; .zero while they are not shown.
        var cancel: CGRect = .zero
        var apply: CGRect = .zero
        /// The capsule at the strip's right end: the ✕ alone, or Cancel | Apply in its place; its right edge never moves, it
        /// grows to the left.
        var corner: CGRect { cancel.isEmpty ? close : cancel.union(apply) }
        /// The panel's size.
        var size: CGSize { CGSize(width: surface.width, height: surface.maxY) }
    }

    /// Everything's place. The capsule is centred in the strip in its short state (zoom group and the pencil). When drawing
    /// opens it keeps its left edge, so the zoom group and the pencil stay where they are, and grows to the right; only as
    /// far as it must, it is moved left to clear the ✕ and the room of the Cancel key (and the panel's edge), so on a narrow
    /// panel the pencil shifts by the least that fits. A picture that can be drawn on keeps the Cancel key's room whether the
    /// key is shown (`marks`: some not yet saved) or not.
    static func place(in size: CGSize, editable: Bool, pencil: Bool, marks: Bool = false) -> Placed {
        let x = close(in: size), c = cancel(in: size)
        let len = QCViewerBar.length(QCViewerBar.items(editable: editable, pencil: pencil)), t = QCViewerBar.thickness
        let short = QCViewerBar.length(QCViewerBar.items(editable: editable, pencil: false))
        var x0 = ((size.width - short) / 2).rounded(.down)
        x0 = min(x0, (editable ? c.minX : x.minX) - edge - len)
        x0 = max(x0, edge)
        return Placed(surface: surface(in: size), capsule: CGRect(x: x0, y: ((strip - t) / 2).rounded(.down), width: len, height: t), close: x,
                      cancel: editable && marks ? c : .zero, apply: editable && marks ? apply(in: size) : .zero)
    }

    /// A press in the clear strip, off the capsule, the ✕ and the Cancel key, and off the window's resize zones (a press there
    /// is the window server's: it resizes): the window is dragged (nothing else happens, and it never closes).
    static func dragsWindow(at p: CGPoint, in placed: Placed) -> Bool {
        p.y >= 0 && p.y < strip && !placed.capsule.contains(p) && !placed.corner.contains(p) && !inResizeZone(p, in: placed.size)
    }

    /// The colour card's frame: it drops down off the colour dot, centred on it, `cardGap` under the strip, over the picture
    /// (never above the strip), kept `edge` inside the panel.
    static func card(_ card: CGSize, dot: CGRect, in size: CGSize) -> CGRect {
        let x = max(min((dot.midX - card.width / 2).rounded(), size.width - edge - card.width), edge)
        return CGRect(x: x, y: strip + cardGap, width: card.width, height: card.height)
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
        guard strokes.contains(where: \.isMark), let flat = render(image, strokes: strokes),
              case .success(let made) = QCImages.make(base: flat, side: max(flat.width, flat.height), id: image.id) else { return nil }
        made.order = image.order
        _ = made.card                      // the card's picture is made here, off the main thread, for the card it takes the place of
        return made
    }

    /// The picture's pixels, at its own size, with `strokes` drawn into them (the picture as it is with none): not encoded, in
    /// memory only. What Copy puts on the pasteboard, and what `flatten` encodes.
    static func render(_ image: QCImage, strokes: [QCStroke]) -> CGImage? {
        let drawn = strokes.filter(\.isMark)
        guard let cg = decode(image) else { return nil }
        guard !drawn.isEmpty else { return cg }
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
        return ctx.makeImage()
    }
}
