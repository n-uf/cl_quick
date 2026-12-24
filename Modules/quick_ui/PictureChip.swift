// The UI module (Modules/quick_ui): a picture's chip in the text (docs/design/inline-picture-anchors-sketch.html, option A): a small pill
// with the picture's own tiny thumbnail, its name and its size. QCChipLook draws it, QCChipCell is the chip in the message field (the
// cell of an attachment character), QCSentLine puts chips into a sent message's text. Which picture a chip stands for, and where in the
// text it is, is the app's (Sources/Anchors.swift).

import AppKit
import SwiftUI

/// The chip's measures and look: the sketch's, read from the app's own tokens.
struct QCChipLook {
    /// The pill: 19 pt in the field (15 pt text), 17 pt in a sent message (14 pt text); the thumbnail 1.5 pt in from its edge.
    let height: CGFloat
    let thumb: CGFloat
    let thumbCorner: CGFloat
    /// A little room above and below the pill, in the line: pills on two wrapped lines never touch.
    static let vMargin: CGFloat = 1
    /// What the pill and its room take in the line.
    var cellHeight: CGFloat { height + 2 * Self.vMargin }
    /// How far the room's bottom hangs below the baseline of `fontSize` text, so the pill's middle is level with the middle of
    /// the text line (its ascent and descent): neither raised nor sunk.
    func drop(fontSize: CGFloat) -> CGFloat {
        let f = NSFont.systemFont(ofSize: fontSize)
        return cellHeight / 2 - (f.ascender + f.descender) / 2
    }
    static let corner: CGFloat = 8
    static let leading: CGFloat = 3
    static let trailing: CGFloat = 8
    static let gap: CGFloat = 6
    /// The room beside the pill, to the text around it.
    static let margin: CGFloat = 1
    static let maxWidth: CGFloat = 260
    static let field = QCChipLook(height: 19, thumb: 16, thumbCorner: 4)
    static let sent = QCChipLook(height: 17, thumb: 14, thumbCorner: 3)

    static let nameFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    static let sizeFont = NSFont.systemFont(ofSize: 11)

    /// What the chip's pill is made of for one picture: its name, cut in the middle when it is too long for the pill (so the
    /// extension stays), and its size.
    struct Words { let name: String; let size: String; let nameWidth: CGFloat; let sizeWidth: CGFloat }
    func words(title: String, size: String) -> Words {
        func width(_ s: String, _ f: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f]).width) }
        let sizeW = width(size, Self.sizeFont)
        let room = Self.maxWidth - Self.leading - thumb - Self.gap - Self.gap - sizeW - Self.trailing - 2 * Self.margin
        let name = Self.cut(title, fitting: room) { width($0, Self.nameFont) }
        return Words(name: name, size: size, nameWidth: width(name, Self.nameFont), sizeWidth: sizeW)
    }
    func width(_ w: Words) -> CGFloat {
        Self.leading + thumb + Self.gap + w.nameWidth + Self.gap + w.sizeWidth + Self.trailing + 2 * Self.margin
    }

    /// `name` cut in the middle until it fits (the start and the end stay, so the extension does).
    static func cut(_ name: String, fitting room: CGFloat, width: (String) -> CGFloat) -> String {
        guard width(name) > room else { return name }
        let chars = Array(name)
        var head = chars.count / 2, tail = chars.count - head
        while head + tail > 2 {
            // the end keeps more than the start while it is cut: the extension is what tells the kind
            if head >= tail { head -= 1 } else { tail -= 1 }
            let s = String(chars.prefix(head)) + "…" + String(chars.suffix(tail))
            if width(s) <= room { return s }
        }
        return "…"
    }

    /// Draws the pill into `frame` (the cell's frame, margin included) in the current graphics context, whose y runs
    /// down when `flipped`.
    func draw(in frame: NSRect, words w: Words, image: NSImage?, lit: Bool, flipped: Bool) {
        let pill = frame.insetBy(dx: Self.margin, dy: Self.vMargin)
        let shape = NSBezierPath(roundedRect: pill, xRadius: Self.corner, yRadius: Self.corner)
        NSColor(lit ? QCCornerKeyStyle.litFill : QCColor.hover).setFill()
        shape.fill()
        // the hairline, and while lit the 1.5 pt ring, both inside the pill's edge
        let line = NSBezierPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), xRadius: Self.corner - 0.5, yRadius: Self.corner - 0.5)
        line.lineWidth = 1
        NSColor(QCColor.line).setStroke()
        line.stroke()
        if lit {
            let ring = NSBezierPath(roundedRect: pill.insetBy(dx: 0.75, dy: 0.75), xRadius: Self.corner - 0.75, yRadius: Self.corner - 0.75)
            ring.lineWidth = 1.5
            NSColor(QCColor.soft).setStroke()
            ring.stroke()
        }
        let ty = pill.minY + (pill.height - thumb) / 2
        let t = NSRect(x: pill.minX + Self.leading, y: ty, width: thumb, height: thumb)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: t, xRadius: thumbCorner, yRadius: thumbCorner).addClip()
        if let image, image.size.width > 0, image.size.height > 0 {
            // filled into the square, cropped (as the card does)
            let k = max(thumb / image.size.width, thumb / image.size.height)
            let src = NSSize(width: thumb / k, height: thumb / k)
            let from = NSRect(x: (image.size.width - src.width) / 2, y: (image.size.height - src.height) / 2, width: src.width, height: src.height)
            image.draw(in: t, from: from, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        } else {
            NSColor(QCColor.line).setFill(); t.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let edge = NSBezierPath(roundedRect: t.insetBy(dx: 0.25, dy: 0.25), xRadius: thumbCorner, yRadius: thumbCorner)
        edge.lineWidth = 0.5
        NSColor.white.withAlphaComponent(0.24).setStroke()
        edge.stroke()
        let nameAttrs: [NSAttributedString.Key: Any] = [.font: Self.nameFont, .foregroundColor: NSColor(QCColor.text)]
        let sizeAttrs: [NSAttributedString.Key: Any] = [.font: Self.sizeFont, .foregroundColor: NSColor(QCColor.muted)]
        let nameX = t.maxX + Self.gap
        func y(_ f: NSFont) -> CGFloat { pill.minY + (pill.height - f.boundingRectForFont.height) / 2 }
        (w.name as NSString).draw(at: NSPoint(x: nameX, y: y(Self.nameFont)), withAttributes: nameAttrs)
        (w.size as NSString).draw(at: NSPoint(x: nameX + w.nameWidth + Self.gap, y: y(Self.sizeFont)), withAttributes: sizeAttrs)
    }

    /// The chip as a picture, for a sent message's text (SwiftUI's Text takes an image in the line), drawn in the dark look.
    func image(title: String, size: String, thumbnail: NSImage?) -> NSImage {
        let w = words(title: title, size: size)
        let frame = NSRect(x: 0, y: 0, width: width(w), height: cellHeight)
        let img = NSImage(size: frame.size, flipped: true) { r in
            NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
                self.draw(in: r, words: w, image: thumbnail, lit: false, flipped: true)
            }
            return true
        }
        return img
    }
}

/// What a chip in the field shows of its picture.
public struct QCChipValue {
    public var title: String
    /// The size that is sent ("240 KB").
    public var size: String
    public var thumbnail: NSImage?
    /// The pointer is on the chip or on its card.
    public var lit: Bool
    public init(title: String, size: String, thumbnail: NSImage?, lit: Bool) { self.title = title; self.size = size; self.thumbnail = thumbnail; self.lit = lit }
}

/// Where the field's chips look up what they show, each time they are drawn.
public protocol QCChipSource: AnyObject {
    /// The picture a chip character (`tag`) stands for; nil: none any more.
    func chip(_ tag: Int) -> QCChipValue?
}

/// The chip in the field's text: draws the pill and says how big it is. The picture is looked up as it is drawn (the model's
/// own, or the stash's), so a picture drawn on in the viewer shows its new size and thumbnail.
public final class QCChipCell: NSTextAttachmentCell {
    /// The picture's chip character (the app's QCAnchorTags); NSCell has a `tag` of its own.
    public let chipTag: Int
    public private(set) weak var source: QCChipSource?
    /// Where it was last drawn, in its text view's own space (top left origin): where a pointer is on it.
    public private(set) var lastFrame: NSRect?
    /// The size the text view last laid it out at (it refreshes a chip whose size changed).
    public var sizeShown: NSSize?
    private let look = QCChipLook.field

    public init(tag: Int, source: QCChipSource?) {
        self.chipTag = tag; self.source = source
        super.init(imageCell: nil)
    }
    required init(coder: NSCoder) { fatalError("QCChipCell is made in code") }

    private var value: QCChipValue? { source?.chip(chipTag) }
    public var isLit: Bool { value?.lit ?? false }
    private func words(_ v: QCChipValue?) -> QCChipLook.Words { look.words(title: v?.title ?? "image.png", size: v?.size ?? "") }

    public override func cellSize() -> NSSize { NSSize(width: look.width(words(value)), height: look.cellHeight) }
    /// The pill sits a little below the baseline, so its middle is level with the middle of the 15 pt text line.
    public override func cellBaselineOffset() -> NSPoint { NSPoint(x: 0, y: -look.drop(fontSize: 15)) }
    public override func wantsToTrackMouse() -> Bool { false }
    public override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        lastFrame = cellFrame
        let v = value
        look.draw(in: cellFrame, words: words(v), image: v?.thumbnail, lit: v?.lit ?? false, flipped: controlView?.isFlipped ?? true)
    }
    public override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int, layoutManager: NSLayoutManager) {
        draw(withFrame: cellFrame, in: controlView)
    }
    public override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int) {
        draw(withFrame: cellFrame, in: controlView)
    }
}

// MARK: - A sent message's text

/// A message's text as it is shown in a bubble: its words, with a chip (in the line) where each picture's chip stood.
public enum QCSentLine {
    public enum Piece {
        /// Words with what find painted into them.
        case marked(AttributedString)
        case plain(String)
        /// A chip's picture (`chip(title:size:thumbnail:)`).
        case chip(NSImage)
    }

    /// Words alone.
    public static func text(_ words: String) -> Text { Text(words) }
    public static func text(_ words: AttributedString) -> Text { Text(words) }

    /// Words and chips, in one line of text.
    public static func text(_ pieces: [Piece]) -> Text {
        pieces.reduce(Text("")) { line, p in
            switch p {
            case .marked(let words): return line + Text(words)
            case .plain(let words): return line + Text(words)
            case .chip(let image): return line + Text(Image(nsImage: image)).baselineOffset(-QCChipLook.sent.drop(fontSize: 14))
            }
        }
    }

    /// A picture's chip, drawn for a message's line.
    public static func chip(title: String, size: String, thumbnail: NSImage?) -> NSImage {
        QCChipLook.sent.image(title: title, size: size, thumbnail: thumbnail)
    }
}

extension View {
    /// `.textSelection(.enabled)`, or `.disabled` (a message with chips: the app's QCSentText.selectable).
    @ViewBuilder public func qcSelectable(_ on: Bool) -> some View {
        if on { textSelection(.enabled) } else { textSelection(.disabled) }
    }
}
