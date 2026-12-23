// The menu bar icon's picture (`cl_quick_render --render-icon OUT.png`). Part of cl_quick_render only (scripts/build-render.sh),
// never of the app.

import AppKit
import ProfileCore
import cl_ui
import quick_ui

/// `--render-icon OUT.png`: the icon at each state (no numbers, 12%, 46%, 68%, 88%, full with its countdown, old numbers 43 min
/// and 3 h old with their age) on a dark and a light menu bar, at twice the size.
enum QCStatusIconRender {
    static func write(to path: String) {
        _ = NSApplication.shared
        let now = Date()
        func level(_ five: Double?, _ week: Double?, ago: TimeInterval = 20) -> QuickChatLevel {
            var l = QuickChatLevel()
            l.fiveHour = five; l.fiveHourResets = five == nil ? nil : now.addingTimeInterval(102 * 60)
            l.week = week; l.weekResets = week == nil ? nil : now.addingTimeInterval(29 * 3600)
            l.at = now.addingTimeInterval(-ago)
            return l
        }
        let states: [QCStatusIconState] = [
            .make(name: "Main", level: nil, signedIn: true, now: now),
            .make(name: "Main", level: level(12, 8), signedIn: true, now: now),
            .make(name: "Main", level: level(46, 24), signedIn: true, now: now),
            .make(name: "Main", level: level(31, 68), signedIn: true, now: now),
            .make(name: "Main", level: level(88, 40), signedIn: true, now: now),
            .make(name: "Main", level: level(100, 52), signedIn: true, now: now),
            .make(name: "Main", level: level(46, 24, ago: 43 * 60), signedIn: true, now: now),
            .make(name: "Main", level: level(46, 24, ago: 3 * 3600), signedIn: true, now: now),
        ]
        let scale: CGFloat = 2, cell: CGFloat = 70, barH: CGFloat = 24
        let width = cell * CGFloat(states.count) + 40          // room for the full one's countdown
        let size = NSSize(width: width * scale, height: barH * 2 * scale)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: scale, y: scale)
        for (row, dark) in [true, false].enumerated() {
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
            let y = CGFloat(1 - row) * barH
            (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
            NSRect(x: 0, y: y, width: width, height: barH).fill()
            appearance.performAsCurrentDrawingAppearance {
                let fg = dark ? NSColor.white : NSColor.black
                for (i, s) in states.enumerated() {
                    let img = QCStatusIconImage.image(s)
                    let r = NSRect(x: CGFloat(i) * cell + 10, y: y + (barH - 16) / 2, width: 16, height: 16)
                    if img.isTemplate {
                        // as the menu bar draws a template image: its shape in the bar's colour
                        let tinted = NSImage(size: img.size, flipped: false) { b in
                            img.draw(in: b); fg.set(); b.fill(using: .sourceAtop); return true
                        }
                        tinted.draw(in: r)
                    } else {
                        img.draw(in: r)
                    }
                    if let c = s.countdown {
                        (" " + c as NSString).draw(at: NSPoint(x: r.maxX + 1, y: y + 5),
                                                   withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular), .foregroundColor: fg])
                    } else if s.old, let age = s.age {
                        (QCOldIcon.ageTitle(age) as NSString).draw(at: NSPoint(x: r.maxX + 1, y: y + 5),
                                                                   withAttributes: [.font: QCOldIcon.ageFont, .foregroundColor: QCStatusIconImage.amber])
                    }
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
