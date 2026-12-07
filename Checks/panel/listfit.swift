// Waiting on you: an opened list always fits on the screen. On the bar the list is 350 pt tall (QCBar.waitingListHeight) and the bar
// grows to hold it; macOS makes the window taller at once (the content's least height, the top edge staying), so a bar low on the
// screen ended with its bottom over the Dock. fit() now moves it up as far as it must (never further), the list is cut to the room
// a short screen has (QCBar.listHeight), and a bar the user put somewhere keeps its place unless it must move to stay on the screen.
// Against QCQuiet's stand-in screen, never a real one; the list is started open (QCBar.listStart), as a click can't be sent to the
// panel without this program becoming the active app.
//   Checks/panel.sh

import AppKit
import SwiftUI
import cl_ui
import quick_ui

@MainActor
func listFitChecks() {
    let m = chat.model
    let vis0 = QCQuiet.screen
    func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1.5 }
    func inside(_ f: NSRect, _ vis: NSRect) -> Bool { f.minY >= vis.minY - 0.5 && f.maxY <= vis.maxY + 0.5 && f.minX >= vis.minX - 0.5 && f.maxX <= vis.maxX + 0.5 }
    func finished(_ n: Int) -> [WaitingRowValue] {
        (1...n).map { WaitingRowValue(id: "fit-\($0)", folder: "site-\($0)", place: .terminal, kind: .finished, waitingFor: "\($0) min", summary: "Done") }
    }
    /// n finished rows wait (0: nothing waits and the section is gone); a section that appears starts open when `open`.
    func draw(_ n: Int, open: Bool = false) {
        QCBar.listStart.open = open
        WaitingModel.shared.drawForChecks(rows: n == 0 ? [] : finished(n), strip: WaitingStripValue(needYou: 0, waiting: n))
        spin(0.3)
        if let p = panel() { spinQuiet(p) }
    }
    guard let p = panel() else { check("list fit: the panel is there", false); return }
    /// The bar on a screen `vis` tall and wide, at `origin` (nil: the first opening's low place), with nothing waiting.
    func reopen(on vis: NSRect, at origin: NSPoint? = nil) {
        draw(0)
        m.newChat(); m.field = ""
        chat.hide()
        QCQuiet.screen = vis
        chat.open(); spin(0.5); spinQuiet(p)
        // a height an earlier check gave the bar beyond its content (barExtra) is taken back: sized by hand to exactly its content
        if let cv = p.contentView {
            var f = p.frame; f.size.height = cv.intrinsicContentSize.height
            p.beginResize(); p.setFrame(f, display: true); p.endResize(); spin(0.2); spinQuiet(p)
        }
        // (the first opening's place, as place() makes it, unless the check puts the bar somewhere)
        let at = origin ?? QCGeometry.origin(for: QCSpot(across: .centre, down: .bottom), size: p.frame.size, in: vis)
        p.setFrameOrigin(at); spin(0.2); spinQuiet(p)
    }
    defer { draw(0); chat.hide(); QCQuiet.screen = vis0; QCBar.listStart = WaitingListState() }

    // ── the first opening's place, low on the screen: the opened list of nine rows leaves the bar on the screen ──────
    reopen(on: vis0)
    check("list fit: the bar is the bar, low on the screen (85 pt above the visible frame's bottom)", !m.isWindow && chat.isOpen && near(p.frame.minY, vis0.minY + QCGeometry.bottomGap), "\(p.frame)")
    let low = p.frame
    draw(9)
    check("list fit: the strip alone (list closed) grows the bar down, its top where it was, and it is on the screen",
          near(p.frame.maxY, low.maxY) && p.frame.height > low.height && inside(p.frame, vis0), "\(low) -> \(p.frame)")
    draw(0)
    draw(9, open: true)
    let opened = p.frame
    check("list fit: nine finished rows opened low on the screen: the whole bar is inside the visible frame", inside(opened, vis0), "\(opened) in \(vis0)")
    check("list fit: …and it only moved as far as it had to: its bottom is the visible frame's, its width and place across the same",
          near(opened.minY, vis0.minY) && near(opened.width, low.width) && near(opened.minX, low.minX) && opened.height > low.height + 200, "\(low) -> \(opened)")
    check("list fit: …the list is not cut on a tall screen", near(QCBar.listHeight(visible: vis0.height), QCBar.waitingListHeight))
    // the list closes (what the model draws goes): the bar is as tall as its content again, its top edge where it is (as for a field's
    // lines taken away); it stays where the list put it
    draw(0)
    check("list fit: the list closed: the bar is small again, on the screen, its top edge where it was (it does not jump)",
          p.frame.height < 120 && near(p.frame.maxY, opened.maxY) && inside(p.frame, vis0), "\(opened) -> \(p.frame)")

    // ── a short screen: the list is cut to the room, and scrolls ──────────────────────────────────────────────
    let short = NSRect(x: vis0.minX, y: vis0.minY, width: 1000, height: 360)
    let cut = QCBar.listHeight(visible: short.height)
    check("list fit: a short screen cuts the list (not under the least, not past what it is)", cut < QCBar.waitingListHeight && cut >= QCBar.leastListHeight, "\(cut)")
    check("list fit: a very short screen still keeps the least list", near(QCBar.listHeight(visible: 100), QCBar.leastListHeight))
    reopen(on: short)
    draw(9, open: true)
    check("list fit: nine rows opened on a 360 pt screen: the bar is inside it, whole", inside(p.frame, short) && p.frame.height <= short.height + 0.5, "\(p.frame) in \(short)")
    check("list fit: …and its top is under the menu bar (the visible frame's top)", p.frame.maxY <= short.maxY + 0.5, "\(p.frame)")
    draw(0)
    check("list fit: …the list closed: the bar is small and still on the screen", p.frame.height < 120 && inside(p.frame, short), "\(p.frame)")

    // ── a bar the user moved: with room it keeps its place (the top edge, the left edge); without, it moves only as far as it must ──
    let mid = NSPoint(x: vis0.minX + 300, y: vis0.minY + 700)
    reopen(on: vis0, at: mid)
    let before = p.frame
    draw(9, open: true)
    check("list fit: a bar the user put high on the screen, a list opened: it grows down from where it is, not moved",
          near(p.frame.maxY, before.maxY) && near(p.frame.minX, before.minX) && p.frame.height > before.height + 200 && inside(p.frame, vis0), "\(before) -> \(p.frame)")
    draw(0)
    let nearDock = NSPoint(x: vis0.minX + 300, y: vis0.minY + 150)
    reopen(on: vis0, at: nearDock)
    let dragged = p.frame
    draw(9, open: true)
    check("list fit: a bar the user put near the Dock, a list opened: it moved up only as far as it had to (bottom on the visible frame's), across unchanged",
          near(p.frame.minY, vis0.minY) && near(p.frame.minX, dragged.minX) && inside(p.frame, vis0), "\(dragged) -> \(p.frame)")
    draw(0)
    // a bar the user dragged partly below the visible frame that does not grow is left alone (nothing here pulls it back)
    let under = NSPoint(x: vis0.minX + 300, y: vis0.minY - 20)
    reopen(on: vis0)
    draw(9)
    p.setFrameOrigin(under); spin(0.2); spinQuiet(p)
    let parked = p.frame
    chat.fit(); spin(0.3); spinQuiet(p)
    check("list fit: a bar the user dragged partly below the visible frame, with no growth, stays where it was put", p.frame == parked, "\(parked) -> \(p.frame)")
    draw(0)
}
