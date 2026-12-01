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
}

/// Where the picture and the buttons lie in the overlay that fills the chat panel (a flipped space: y grows downward).
enum QCViewerLayout {
    /// Room kept free at each side of the picture: the column of buttons stands in it, just outside the picture.
    static let side: CGFloat = 36
    /// Room above and below the picture.
    static let air: CGFloat = 24
    /// The buttons' column: its width (a small icon button), the gap to the picture, and the least distance to the panel's edge.
    static let columnWidth: CGFloat = QCSpace.small
    static let gap: CGFloat = 4
    static let edge: CGFloat = 8
    /// The picture's rounded corners.
    static let corner: CGFloat = 10

    /// Where the picture may be, in an overlay of `size`: the whole of it but the margins.
    static func box(in size: CGSize) -> CGRect {
        CGRect(x: side, y: air, width: max(size.width - 2 * side, 1), height: max(size.height - 2 * air, 1))
    }

    /// The picture's frame: the size it is shown at (`displayed`), never more than the box, in the middle.
    static func picture(displayed: CGSize, in size: CGSize) -> CGRect {
        let b = box(in: size)
        let w = min(max(displayed.width, 1), b.width), h = min(max(displayed.height, 1), b.height)
        return CGRect(x: ((size.width - w) / 2).rounded(), y: ((size.height - h) / 2).rounded(), width: w, height: h)
    }

    /// The column's frame: at the picture's top right corner, just outside it; inside the panel, over the picture's corner,
    /// when there is no room outside. Never taller than the panel, never off it.
    static func column(picture: CGRect, height: CGFloat, in size: CGSize) -> (frame: CGRect, inside: Bool) {
        let w = columnWidth
        var x = picture.maxX + gap
        let inside = x + w > size.width - 4
        var y = picture.minY
        if inside { x = max(picture.maxX - gap - w, 0); y += gap }
        let h = min(height, max(size.height - 2 * edge, 0))
        y = max(min(y, size.height - edge - h), edge)
        return (CGRect(x: x, y: y, width: w, height: h), inside)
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
