// The menu bar menu's pictures (`cl_quick_render --render-menu OUT.png STATE [dark]`). Part of cl_quick_render only
// (scripts/build-render.sh), never of the app.

import AddressPrivacy
import AppKit
import ClaudeAuth
import MenuRows
import ProfileCore
import cl_ui
import quick_ui

/// `--render-menu OUT.png STATE [light|dark]`: the menu's profile blocks in a drawn menu, with sample names and example.com
/// addresses. STATE: menu (three profiles: plenty left, fuller, no numbers yet), address (a click on the first
/// profile's address), full (a full 5-hour limit), one (a single profile in use), signedout, reading (3 h old numbers,
/// hatched, "Numbers from … · reading now…"), lastknown (the same after a read with no answer), recent (12 min old, the last
/// refresh failed), old43 (43 min old), oldday (a day old), oldfull (a full week, 2 h 10 min old). With standby accounts:
/// standby (one profile and one standby row, at rest), standby-lit (the same, the row highlighted: the address still blurred,
/// and "Switch…"), standby-clicked (the same after a click on the address: it reads), standby-waiting (a sign-in waited for: the row dimmed further), standby2 (two profiles: Main with two
/// standby rows, the first highlighted, and Work with none and no numbers). With Add an account… after the
/// standby rows: add (one profile, one standby row), add-lit (Add an account… highlighted), add-waiting (a sign-in waited
/// for: both rows dimmed), add2 (Main with two standby rows, Work with none: Add an account… alone). reset: the week at 88%,
/// with Use a week reset… under the bars.
enum QCMenuRender {
    static func write(to path: String, state: String, dark: Bool) {
        _ = NSApplication.shared
        let now = Date()
        func level(_ five: Double?, _ week: Double?, ago: TimeInterval = 20) -> QuickChatLevel {
            var l = QuickChatLevel()
            l.fiveHour = five; l.fiveHourResets = five == nil ? nil : now.addingTimeInterval(65 * 60 - 5)
            l.week = week; l.weekResets = week == nil ? nil : now.addingTimeInterval(29 * 3600 - 5)
            l.at = now.addingTimeInterval(-ago)
            return l
        }
        func block(_ id: String, _ name: String, _ level: QuickChatLevel?, _ address: String?, problem: SignInProblem? = nil, joined: Bool = false,
                   reading: Bool = false, failed: Bool = false) -> QCMenuUsageBlock {
            let p = Profile(id: id, name: name, folder: "~/.claude-\(id)")
            return QCMenuUsageBlock(QCMenuProfile.make(profile: p, level: level, address: address, problem: problem, reading: reading,
                                                       failedAt: failed ? now.addingTimeInterval(-10) : nil, now: now),
                                    joined: joined) {}
        }
        func standby(_ address: String, waiting: Bool = false, lit: Bool = false, clicked: Bool = false) -> ClickRevealAccountRow {
            let r = ClickRevealAccountRow(row: QCStatusMenu.standbyRow(address: address, waiting: waiting), columns: .bar,
                                          addressFont: MenuAccountRowView.quickAddressFont, counter: QCProfileMenuRow.hoverCount) {}
            r.litStandIn = lit
            // a click on the address (the menu stays open): the address reads while the row is lit
            if clicked { r.click(at: NSPoint(x: r.addressRect.midX, y: r.addressRect.midY)) }
            return r
        }
        func addRow(waiting: Bool = false, lit: Bool = false) -> MenuAccountRowView {
            let r = MenuAccountRowView(row: QCStatusMenu.addAccountRow(waiting: waiting), columns: .bar,
                                       addressFont: MenuAccountRowView.quickAddressFont) {}
            r.highlighted = lit
            return r
        }
        var blocks: [QCMenuUsageBlock]
        var standbyRows: [[NSView]] = []
        /// The blocks (by place) that have "Use a week reset…" under their bars.
        var resetAfter: Set<Int> = []
        switch state {
        case "reset":
            // the week at 88%: the item under the bars (the block ends closer to it, as it does before standby rows),
            // with Claude Code's resets on (the gate, QCResetGate, is given here: a picture reads no profile's file)
            QCResetGate.isOn = { _ in true }
            let sample = block("main", "Main", level(41, 88), "alex@example.com", joined: true)
            blocks = [sample]
            if sample.model.offersReset && QCResetGate.isOn(Profile(id: "main", name: "Main", folder: "~/.claude-main")) { resetAfter = [0] }
        case "add", "add-lit", "add-waiting":
            // Add an account… after the standby row (-lit: highlighted; -waiting: a sign-in waited for, both dimmed further)
            blocks = [block("main", "Main", level(42, 68), "alex@example.com", joined: true)]
            standbyRows = [[standby("alex.studio@example.com", waiting: state == "add-waiting"), addRow(waiting: state == "add-waiting", lit: state == "add-lit")]]
        case "add2":
            // two profiles: Main with two standby rows, Work with none (Add an account… alone)
            blocks = [block("main", "Main", level(42, 68), "alex@example.com", joined: true), block("work", "Work", level(nil, nil, ago: 2 * 3600), "kim.work@example.org", joined: true)]
            standbyRows = [[standby("alex.studio@example.com"), standby("alex.old@example.org"), addRow()], [addRow()]]
        case "standby", "standby-lit", "standby-clicked", "standby-waiting":
            blocks = [block("main", "Main", level(42, 68), "alex@example.com", joined: true)]
            standbyRows = [[standby("alex.studio@example.com", waiting: state == "standby-waiting", lit: state == "standby-lit" || state == "standby-clicked",
                                    clicked: state == "standby-clicked")]]
        case "standby2":
            blocks = [block("main", "Main", level(42, 68), "alex@example.com", joined: true), block("work", "Work", level(nil, nil, ago: 2 * 3600), "kim.work@example.org")]
            standbyRows = [[standby("alex.studio@example.com", lit: true), standby("alex.old@example.org")], []]
        case "one": blocks = [block("main", "Main", level(13, 88), "ultra-1@example.com")]
        case "reading", "lastknown":
            // 3 h old numbers, hatched with their age in amber: while fresh ones are read (reading), and after a read that got no
            // answer (lastknown)
            blocks = [block("main", "Main", level(41, 24, ago: 3 * 3600), "alex@example.com", reading: state == "reading", failed: state == "lastknown")]
        case "recent":
            // 12 min old numbers (under 30: drawn as fresh ones), the last refresh failed
            blocks = [block("main", "Main", level(41, 24, ago: 12 * 60), "alex@example.com", failed: true)]
        case "old43":
            // 43 min old numbers, the last read failed: the amber age, hatched bars, no time bar, no chips
            blocks = [block("main", "Main", level(31, 20, ago: 43 * 60), "alex@example.com", failed: true)]
        case "oldday":
            // a day old (the 5-hour window has reset since: a dash), the last read failed
            blocks = [block("main", "Main", level(nil, 38, ago: 26 * 3600), "alex@example.com", failed: true)]
        case "oldfull":
            // a full week, 2 h 10 min old, with its reset still ahead
            blocks = [block("main", "Main", level(64, 100, ago: 130 * 60), "alex@example.com", failed: true)]
        case "full": blocks = [block("main", "Main", level(100, 64), "ultra-1@example.com"), block("work", "Work", level(31, 52, ago: 7 * 60), "ultra-2@example.com")]
        case "signedout": blocks = [block("main", "Main", level(13, 88), "ultra-1@example.com"), block("spare", "Spare", nil, nil)]
        default:
            blocks = [block("main", "Main", level(13, 88), "ultra-1@example.com"),
                      block("work", "Work", level(57, 52, ago: 7 * 60), "ultra-2@example.com"),
                      block("spare", "Spare", nil, "ultra-3@example.com")]
        }
        QCStatusMenu.fit(blocks: blocks, rows: standbyRows.flatMap { $0 })
        let w = max(blocks.map(\.frame.width).max() ?? 0, 300)
        // (a click on the address shows it: the pointer on it shows nothing)
        if state == "address", let b = blocks.first { b.click(at: NSPoint(x: b.addressRect.midX, y: b.addressRect.midY)) }

        // a drawn menu around them: Quick chat, the blocks, Settings…, Quit
        let font = NSFont.menuFont(ofSize: 0)
        func line(_ title: String, _ key: String) -> NSView {
            let v = NSView(frame: NSRect(x: 0, y: 0, width: w, height: 22))
            let t = NSTextField(labelWithString: title); t.font = font; t.sizeToFit()
            t.setFrameOrigin(NSPoint(x: 14, y: (22 - t.frame.height) / 2)); v.addSubview(t)
            let k = NSTextField(labelWithString: key); k.font = font; k.textColor = .secondaryLabelColor; k.sizeToFit()
            k.setFrameOrigin(NSPoint(x: w - 14 - k.frame.width, y: (22 - k.frame.height) / 2)); v.addSubview(k)
            return v
        }
        func rule() -> NSView {
            let v = NSView(frame: NSRect(x: 0, y: 0, width: w, height: 9))
            let l = NSBox(frame: NSRect(x: 10, y: 4, width: w - 20, height: 1)); l.boxType = .separator; v.addSubview(l)
            return v
        }
        var parts: [NSView] = [line("Quick chat", "⌃⇧Space"), rule()]
        for (n, b) in blocks.enumerated() {
            if n > 0 { parts.append(rule()) }
            parts.append(b)
            if resetAfter.contains(n) { parts.append(line(QCStatusMenu.resetTitle, "")) }
            if n < standbyRows.count { parts += standbyRows[n] }
        }
        parts += [rule(), line("Settings…", "⌘,"), line("Quit cl_quick", "⌘Q")]
        let pad: CGFloat = 24, menuPad: CGFloat = 5
        let h = parts.reduce(0) { $0 + $1.frame.height } + 2 * menuPad
        let root = NSView(frame: NSRect(x: 0, y: 0, width: w + 2 * pad, height: h + 2 * pad))
        let menu = NSView(frame: NSRect(x: pad, y: pad, width: w, height: h))
        menu.wantsLayer = true
        menu.layer?.cornerRadius = 10
        menu.layer?.backgroundColor = (dark ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.96, alpha: 1)).cgColor
        menu.layer?.borderWidth = 0.5
        menu.layer?.borderColor = (dark ? NSColor(white: 1, alpha: 0.18) : NSColor(white: 0, alpha: 0.18)).cgColor
        root.addSubview(menu)
        var y = h - menuPad
        for v in parts { y -= v.frame.height; v.setFrameOrigin(NSPoint(x: 0, y: y)); menu.addSubview(v) }
        root.wantsLayer = true
        root.layer?.backgroundColor = (dark ? NSColor(white: 0.08, alpha: 1) : NSColor(white: 0.80, alpha: 1)).cgColor
        root.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        root.layoutSubtreeIfNeeded()
        // twice the pixels
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(root.bounds.width) * 2, pixelsHigh: Int(root.bounds.height) * 2,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = root.bounds.size
        root.cacheDisplay(in: root.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
