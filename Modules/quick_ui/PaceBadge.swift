// The UI module (Modules/quick_ui): the pace chip the usage menu draws right after a limit's name, as cl_audit draws it
// (docs/design/usage-pace-harmonize-sketch.html, H): a rounded rectangle, radius 6, padding 0 6, 10.5 semibold, in a tint with the
// words in a colour. On pace: #8e8e931f behind #ececeecc; room to spare: #22c55e33 behind #22c55e; ahead of pace: #ef444433 behind
// #ef4444 (the sketch is dark: on a light menu the chips follow cl_audit's: the system red and green, the label colour on pace).
// Values in, pixels out:
// the menu says where it goes, which pace it is and the words.

import AppKit

/// Which side of the clock a limit is on.
public enum QCPaceTone: Equatable {
    case ahead, even, spare
}

@preconcurrency @MainActor public enum QCPaceBadge {
    public static let font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
    /// 14 pt high: it sits inside a 16 pt row, so the row does not grow.
    public static let height: CGFloat = 14
    public static let padX: CGFloat = 6
    public static let radius: CGFloat = 6
    /// The room between the limit's name and the chip.
    public static let nameGap: CGFloat = 6

    static let red = NSColor(srgbRed: 0xef / 255, green: 0x44 / 255, blue: 0x44 / 255, alpha: 1)
    static let green = NSColor(srgbRed: 0x22 / 255, green: 0xc5 / 255, blue: 0x5e / 255, alpha: 1)

    /// The words' colour and the tint behind them (the colour at 20%; on pace the sketch's #8e8e931f behind #ececeecc). `dark`: on a
    /// dark menu (the sketch's hex values); a light one takes cl_audit's: the system red and green for the red and green chips, the
    /// on-pace words in the label colour, the same grey tint.
    public static func colours(_ tone: QCPaceTone, dark: Bool = true) -> (text: NSColor, tint: NSColor) {
        switch tone {
        case .ahead:
            let c = dark ? red : NSColor.systemRed
            return (c, c.withAlphaComponent(0x33 / 255))
        case .spare:
            let c = dark ? green : NSColor.systemGreen
            return (c, c.withAlphaComponent(0x33 / 255))
        case .even:
            let grey = NSColor(srgbRed: 0x8e / 255, green: 0x8e / 255, blue: 0x93 / 255, alpha: 0x1f / 255)
            let text = dark ? NSColor(srgbRed: 0xec / 255, green: 0xec / 255, blue: 0xee / 255, alpha: 0xcc / 255) : NSColor.labelColor.withAlphaComponent(0.8)
            return (text, grey)
        }
    }

    /// The badge's width for its words.
    public static func width(_ words: String) -> CGFloat {
        ceil((words as NSString).size(withAttributes: [.font: font]).width) + 2 * padX
    }

    /// Draws the badge with its left edge at `x` and its middle at `midY` (the view is flipped, as the menu's block is).
    public static func draw(_ words: String, tone: QCPaceTone, x: CGFloat, midY: CGFloat) {
        let r = NSRect(x: x, y: midY - height / 2, width: width(words), height: height)
        let c = colours(tone, dark: QCMenuLook.dark)
        c.tint.setFill()
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
        let size = (words as NSString).size(withAttributes: [.font: font])
        (words as NSString).draw(at: NSPoint(x: r.minX + padX, y: midY - size.height / 2),
                                 withAttributes: [.font: font, .foregroundColor: c.text])
    }
}

/// Whether the menu is drawn dark now (the appearance being drawn in): the colours the sketch gives are its dark ones.
public enum QCMenuLook {
    public static var dark: Bool { NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}
