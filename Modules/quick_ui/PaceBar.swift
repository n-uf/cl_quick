// The UI module (Modules/quick_ui): the thin time bar the usage menu draws above a limit's used bar, as cl_audit draws it
// (docs/design/usage-pace-harmonize-sketch.html, H). Values in, pixels out: the menu says where it goes and how much of the
// limit's window has gone.

import AppKit

/// The usage menu's time bar: 3 pt thick, #ffffff80 on a #ffffff12 track (neutral at every level), 3 pt above the used bar (which is
/// 5 pt thick), with the used bar's width and start. Its fill is how much of the limit's window has passed (0–100). On a light
/// menu the same two in black.
public enum QCPaceBar {
    public static let height: CGFloat = 3
    /// The room between the time bar and the used bar.
    public static let gap: CGFloat = 3

    /// The fill's and the track's colours (the sketch's on a dark menu; black at the same strengths on a light one).
    public static func colours(dark: Bool = true) -> (fill: NSColor, track: NSColor) {
        let base = dark ? 1.0 : 0.0
        return (NSColor(white: base, alpha: 0x80 / 255), NSColor(white: base, alpha: 0x12 / 255))
    }

    /// Where the time bar goes for a used bar at `used`: the same x and width, 3 pt above it.
    public static func rect(above used: NSRect) -> NSRect {
        NSRect(x: used.minX, y: used.minY - gap - height, width: used.width, height: height)
    }

    /// Draws the track and the share of the window that has gone in `r`; 0 leaves the track empty.
    public static func draw(in r: NSRect, elapsed: Double) {
        let c = colours(dark: QCMenuLook.dark)
        c.track.setFill()
        NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
        guard elapsed > 0 else { return }
        let w = max(r.height, r.width * CGFloat(min(100, elapsed)) / 100)
        c.fill.setFill()
        NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.minY, width: w, height: r.height), xRadius: r.height / 2, yRadius: r.height / 2).fill()
    }
}
