// The UI module (Modules/quick_ui): the menu bar icon for old numbers, as cl_audit's icon draws it (option D of its stale-icon sketch,
// docs/design/usage-pace-harmonize-sketch.html): an amber warning triangle in place of the chat bubble, with how old the numbers are
// beside it. Values in, pixels out: the app says the colour, the age and what VoiceOver reads.

import AppKit

public enum QCOldIcon {
    /// The icon's size in points, as an SF Symbol in the menu bar.
    public static let size = NSSize(width: 16, height: 16)

    /// The warning triangle in a 16-point square, y down: rounded corners, the sketch's.
    public static func triangle() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 8, y: 1.6))
        p.curve(to: NSPoint(x: 9.15, y: 2.3), controlPoint1: NSPoint(x: 8.5, y: 1.6), controlPoint2: NSPoint(x: 8.9, y: 1.85))
        p.line(to: NSPoint(x: 15.05, y: 12.6))
        p.curve(to: NSPoint(x: 13.9, y: 14.6), controlPoint1: NSPoint(x: 15.55, y: 13.5), controlPoint2: NSPoint(x: 14.9, y: 14.6))
        p.line(to: NSPoint(x: 2.1, y: 14.6))
        p.curve(to: NSPoint(x: 0.95, y: 12.6), controlPoint1: NSPoint(x: 1.1, y: 14.6), controlPoint2: NSPoint(x: 0.45, y: 13.5))
        p.line(to: NSPoint(x: 6.85, y: 2.3))
        p.curve(to: NSPoint(x: 8, y: 1.6), controlPoint1: NSPoint(x: 7.1, y: 1.85), controlPoint2: NSPoint(x: 7.5, y: 1.6))
        p.close()
        return p
    }

    /// The icon: the triangle in `amber` with a dark exclamation mark cut into it. Not a template: it is amber on any menu bar.
    /// `description` is what VoiceOver reads.
    public static func image(amber: NSColor, description: String) -> NSImage {
        let img = NSImage(size: size, flipped: true) { _ in
            amber.setFill()
            triangle().fill()
            NSColor(srgbRed: 0x1c / 255, green: 0x1c / 255, blue: 0x1e / 255, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 7.1, y: 5.2, width: 1.8, height: 5), xRadius: 0.9, yRadius: 0.9).fill()
            NSBezierPath(ovalIn: NSRect(x: 8 - 1.05, y: 12.2 - 1.05, width: 2.1, height: 2.1)).fill()
            return true
        }
        img.isTemplate = false
        img.accessibilityDescription = description
        return img
    }

    /// The age beside the icon, three characters wide (a no-break space pads "3h"), in a monospaced font so the menu bar does not shift
    /// as the age steps from "59m" to "1h" to "1d".
    public static func ageTitle(_ age: String) -> String { " " + age + String(repeating: "\u{00A0}", count: max(0, 3 - age.count)) }
    public static let ageFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)
}
