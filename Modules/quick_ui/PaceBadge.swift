// The UI module (Modules/quick_ui): the pace badge the usage menu draws after a limit's time to the reset. A capsule with semibold
// words in a tint, in the sketch's colours (docs/design/usage-pace-sketch.html): red #ef4444 and green #22c55e (LevelInk's red and
// green) on a 20% tint of themselves, light grey on a grey tint. The words and thresholds are cl_audit's PaceChip's, but not its
// colours: that chip uses the system's. Values in, pixels out: the menu says where it goes, which pace it is and the words.

import AppKit

/// Which side of the clock a limit is on.
public enum QCPaceTone: Equatable {
    case ahead, even, spare
}

public enum QCPaceBadge {
    public static let font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
    /// 14 pt high: it sits inside a 16 pt row, so the row does not grow.
    public static let height: CGFloat = 14
    public static let padX: CGFloat = 6
    /// The room between the time to the reset and the badge.
    public static let gap: CGFloat = 7

    static let red = NSColor(srgbRed: 0xef / 255, green: 0x44 / 255, blue: 0x44 / 255, alpha: 1)
    static let green = NSColor(srgbRed: 0x22 / 255, green: 0xc5 / 255, blue: 0x5e / 255, alpha: 1)
    static let grey = NSColor(srgbRed: 154 / 255, green: 154 / 255, blue: 162 / 255, alpha: 1)

    /// The words' colour and the tint behind them (the colour at 20%).
    public static func colours(_ tone: QCPaceTone) -> (text: NSColor, tint: NSColor) {
        switch tone {
        case .ahead: return (red, red.withAlphaComponent(0.2))
        case .spare: return (green, green.withAlphaComponent(0.2))
        case .even: return (NSColor.labelColor.withAlphaComponent(0.8), grey.withAlphaComponent(0.2))
        }
    }

    /// The badge's width for its words.
    public static func width(_ words: String) -> CGFloat {
        ceil((words as NSString).size(withAttributes: [.font: font]).width) + 2 * padX
    }

    /// Draws the badge with its left edge at `x` and its middle at `midY` (the view is flipped, as the menu's block is).
    public static func draw(_ words: String, tone: QCPaceTone, x: CGFloat, midY: CGFloat) {
        let r = NSRect(x: x, y: midY - height / 2, width: width(words), height: height)
        let c = colours(tone)
        c.tint.setFill()
        NSBezierPath(roundedRect: r, xRadius: height / 2, yRadius: height / 2).fill()
        let size = (words as NSString).size(withAttributes: [.font: font])
        (words as NSString).draw(at: NSPoint(x: r.minX + padX, y: midY - size.height / 2),
                                 withAttributes: [.font: font, .foregroundColor: c.text])
    }
}
