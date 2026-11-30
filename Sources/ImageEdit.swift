// ImageEdit: the logic of the picture viewer (ImageViewer.swift) that needs no window: the zoom steps, the window's size, and
// the pencil's strokes flattened into a picture. Nothing here touches a file: a picture lives only in memory (Images.swift).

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

/// The viewer window's size.
enum QCViewerSize {
    /// The toolbar's height above the picture.
    static let toolbar: CGFloat = 36
    static let least = NSSize(width: 320, height: 240)
    /// The share of the screen's visible frame a window takes at most.
    static let share: CGFloat = 0.8

    /// The window's content size for a picture of `pixels`: the picture at 100 % (`pixels / backing` points) under the
    /// toolbar, with the picture shrunk, its shape kept, until the window is at most `share` of `screen` either way; never
    /// under `least`.
    static func content(pixels: CGSize, backing: CGFloat, screen: NSRect) -> NSSize {
        let b = max(backing, 1)
        let w = max(pixels.width / b, 1), h = max(pixels.height / b, 1)
        let room = NSSize(width: max(screen.width * share, least.width), height: max(screen.height * share - toolbar, least.height - toolbar))
        let k = min(1, room.width / w, room.height / h)
        return NSSize(width: max((w * k).rounded(), least.width), height: max((h * k).rounded() + toolbar, least.height))
    }
}

/// One stroke of the pencil: its points in the picture's own pixels, from the top left (so it stays put under any zoom).
struct QCStroke: Equatable {
    var points: [CGPoint]

    /// The pencil's width in picture pixels: 3, and more on a large picture, so it still shows when the picture is fitted.
    static func width(forPixels size: CGSize) -> CGFloat { max(3, (max(size.width, size.height) / 300).rounded()) }
}

enum QCImageEdit {
    /// Claude's clay.
    static let ink = (r: 0xD9 / 255.0, g: 0x77 / 255.0, b: 0x57 / 255.0)
    static var inkNS: NSColor { NSColor(srgbRed: ink.r, green: ink.g, blue: ink.b, alpha: 1) }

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
        let drawn = strokes.filter { !$0.points.isEmpty }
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
        let width = QCStroke.width(forPixels: CGSize(width: w, height: h))
        let color = CGColor(srgbRed: ink.r, green: ink.g, blue: ink.b, alpha: 1)
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        // strokes are from the top left; a CGContext's origin is the bottom left
        func p(_ q: CGPoint) -> CGPoint { CGPoint(x: q.x, y: CGFloat(h) - q.y) }
        for s in drawn {
            if s.points.count == 1 {
                let c = p(s.points[0])
                ctx.fillEllipse(in: CGRect(x: c.x - width / 2, y: c.y - width / 2, width: width, height: width))
            } else {
                ctx.beginPath()
                ctx.move(to: p(s.points[0]))
                for q in s.points.dropFirst() { ctx.addLine(to: p(q)) }
                ctx.strokePath()
            }
        }
        guard let flat = ctx.makeImage(), case .success(let made) = QCImages.make(base: flat, side: max(w, h), id: image.id) else { return nil }
        made.order = image.order
        return made
    }
}
