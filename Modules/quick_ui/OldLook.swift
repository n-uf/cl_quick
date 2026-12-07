// The UI module (Modules/quick_ui): how old numbers look in the usage menu, as cl_audit draws them (docs/design/usage-pace-harmonize-sketch.html,
// S): the used bar hatched (diagonal stripes, light and dark grey: it reads "don't trust this", not a style), the percentage dimmed, and
// the amber that says how old they are, in the header and on the one line under the bars. Values in, pixels out: the menu says where
// each goes. The stripes and greys are cl_audit's (Painter.hatchColors); the sketch's 3 pt stripes make the period 6.

import AppKit

public enum QCOldLook {
    /// A light and a dark stripe across: the sketch's 3 pt stripes.
    public static let period: CGFloat = 6

    /// The amber of the header's age ("43 min old"): #ffb24a on a dark menu, cl_audit's darker #a85f00 on a light one.
    public static func amber(dark: Bool) -> NSColor {
        dark ? NSColor(srgbRed: 0xff / 255, green: 0xb2 / 255, blue: 0x4a / 255, alpha: 1) : NSColor(srgbRed: 0xa8 / 255, green: 0x5f / 255, blue: 0, alpha: 1)
    }

    /// The amber line under the bars: its words #f5c97a, the time in them #ffd28a, its dot #f5b54a (dark); on a light menu the amber above.
    public static func line(dark: Bool) -> (text: NSColor, time: NSColor, dot: NSColor) {
        guard dark else { let a = amber(dark: false); return (a, a, NSColor(srgbRed: 0xd9 / 255, green: 0x8a / 255, blue: 0, alpha: 1)) }
        return (NSColor(srgbRed: 0xf5 / 255, green: 0xc9 / 255, blue: 0x7a / 255, alpha: 1),
                NSColor(srgbRed: 0xff / 255, green: 0xd2 / 255, blue: 0x8a / 255, alpha: 1),
                NSColor(srgbRed: 0xf5 / 255, green: 0xb5 / 255, blue: 0x4a / 255, alpha: 1))
    }

    /// The percentage of old numbers: the label colour at 45% (the sketch's #ffffff73 on a dark menu).
    public static func dim(dark: Bool) -> NSColor { NSColor(white: dark ? 1 : 0, alpha: 0x73 / 255) }

    /// The stripes and the ground between them: cl_audit's, at the sketch's 85%.
    public static func hatchColours(dark: Bool) -> (stripe: NSColor, ground: NSColor) {
        func c(_ r: Int, _ g: Int, _ b: Int) -> NSColor { NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 0.85) }
        return dark ? (c(0xa3, 0xa3, 0xad), c(0x5e, 0x5e, 0x66)) : (c(0xc6, 0xc6, 0xcc), c(0x7e, 0x7e, 0x86))
    }

    /// Fills `path` with the stripes: each one at 45°, half the period wide, from the left of the shape (less its height) to past its
    /// right (the view is flipped, as the menu's block is).
    public static func hatch(_ path: NSBezierPath, dark: Bool) {
        let (stripe, ground) = hatchColours(dark: dark)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        path.addClip()
        let r = path.bounds
        ground.setFill(); r.fill()
        stripe.setFill()
        var x = r.minX - r.height - period
        while x < r.maxX + period {
            let s = NSBezierPath()
            s.move(to: NSPoint(x: x, y: r.minY)); s.line(to: NSPoint(x: x + period / 2, y: r.minY))
            s.line(to: NSPoint(x: x + period / 2 + r.height, y: r.maxY)); s.line(to: NSPoint(x: x + r.height, y: r.maxY))
            s.close(); s.fill()
            x += period
        }
    }
}
