// The UI module (Modules/quick_ui): the thin time bar the usage menu draws right above a limit's used bar. Values in, pixels out:
// the menu says where it goes and how much of the limit's window has gone.

import AppKit

/// The usage menu's time bar: 2 pt thick, muted, 1 pt above the used bar (which is 5 pt thick and does not move), with the
/// used bar's width and start. Its fill is how much of the limit's window has passed (0–100); it is never a level's colour.
public enum QCPaceBar {
    public static let height: CGFloat = 2
    /// The room between the time bar and the used bar.
    public static let gap: CGFloat = 1

    /// Where the time bar goes for a used bar at `used`: the same x and width, 1 pt above it.
    public static func rect(above used: NSRect) -> NSRect {
        NSRect(x: used.minX, y: used.minY - gap - height, width: used.width, height: height)
    }

    /// Draws the track and the share of the window that has gone in `r`; 0 leaves the track empty.
    public static func draw(in r: NSRect, elapsed: Double) {
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
        guard elapsed > 0 else { return }
        let w = max(r.height, r.width * CGFloat(min(100, elapsed)) / 100)
        NSColor.secondaryLabelColor.setFill()
        NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.minY, width: w, height: r.height), xRadius: r.height / 2, yRadius: r.height / 2).fill()
    }
}
