// Waiting on you: an opened list always fits on the screen. On the bar the list is 344 pt tall (QCBar.waitingListHeight) and the bar
// grows to hold it; macOS makes the window taller at once (the content's least height, the top edge staying), so a bar low on the
// screen ended with its bottom over the Dock. fit() now moves it up as far as it must (never further); where the bar with its list
// is taller than the screen, the list is the part that gives (QuickChat.fit cuts it, QCBar draws it shorter, it scrolls); and a
// bar the user put somewhere keeps its place unless it must move to stay on the screen.
// Against QCQuiet's stand-in screen, never a real one; the list is started open (QCBar.listStart), as a click can't be sent to the
// panel without this program becoming the active app.
//   Checks/panel.sh

import AppKit
import SwiftUI
import cl_ui
@testable import quick_ui

@MainActor
func listFitChecks() {
    let m = chat.model
    let vis0 = QCQuiet.screen
    func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1.5 }
    func inside(_ f: NSRect, _ vis: NSRect) -> Bool { f.minY >= vis.minY - 0.5 && f.maxY <= vis.maxY + 0.5 && f.minX >= vis.minX - 0.5 && f.maxX <= vis.maxX + 0.5 }
    func finished(_ n: Int) -> [WaitingRowValue] {
        (1...n).map { WaitingRowValue(id: "fit-\($0)", folder: "site-\($0)", place: .terminal, kind: .finished, waitingFor: "\($0) min", summary: "Done") }
    }
    /// A picture drawn here (a flat colour), never anything from the screen.
    func picture() -> QCImage? {
        guard let ctx = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.45, blue: 0.7, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        guard let cg = ctx.makeImage(), case .success(let i) = QCImages.make(base: cg, side: 400) else { return nil }
        return i
    }
    /// n finished rows wait (0: nothing waits and the section is gone); a section that appears starts open when `open`.
    func draw(_ n: Int, open: Bool = false) {
        QCBar.listStart.open = open
        WaitingModel.shared.drawForChecks(rows: n == 0 ? [] : finished(n), strip: WaitingStripValue(needYou: 0, waiting: n))
        spin(0.3)
        if let p = panel() { spinQuiet(p) }
    }
    guard let p = panel() else { check("list fit: the panel is there", false); return }
    /// The user sizes the bar by hand to `h` tall (the top edge stays; the live resize's end keeps it on the screen).
    func byHand(_ h: CGFloat) {
        var f = p.frame; f.origin.y += f.height - h; f.size.height = h
        p.beginResize(); p.setFrame(f, display: true); p.endResize()
        // at once (a fit() of the content's own that runs a turn later would record it too, and hide that the resize did not):
        // the size fit() compares growth with is the one the user left
        check("list fit: sized by hand to \(Int(h)): fit() compares growth with that size at once", chat.lastFitHeight.map { near($0, p.frame.height) } == true,
              "\(String(describing: chat.lastFitHeight)) vs \(p.frame.height)")
        spin(0.2); spinQuiet(p)
    }
    func settle(at origin: NSPoint) { p.setFrameOrigin(origin); spin(0.2); spinQuiet(p) }
    func firstPlace(_ vis: NSRect) -> NSPoint { QCGeometry.origin(for: QCSpot(across: .centre, down: .bottom), size: p.frame.size, in: vis) }
    /// The bar on a screen `vis`, at `origin` (nil: the first opening's low place), with nothing waiting, nothing drafted.
    func reopen(on vis: NSRect, at origin: NSPoint? = nil) {
        draw(0)
        m.images = []
        m.newChat(); m.field = ""
        chat.hide()
        QCQuiet.screen = vis
        chat.open(); spin(0.5); spinQuiet(p)
        // a height an earlier check gave the bar beyond its content (barExtra) is taken back: sized by hand to exactly its content
        if let cv = p.contentView { byHand(cv.intrinsicContentSize.height) }
        // (the first opening's place, as place() makes it, unless the check puts the bar somewhere)
        settle(at: origin ?? firstPlace(vis))
    }
    defer { draw(0); m.images = []; m.field = ""; chat.hide(); QCQuiet.screen = vis0; QCBar.listStart = WaitingListState() }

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
    check("list fit: …the list is not cut on a tall screen", m.waitingListCap == nil && near(QCBar.listHeight(cap: m.waitingListCap), QCBar.waitingListHeight), "\(String(describing: m.waitingListCap))")
    // the list closes (what the model draws goes): the bar is as tall as its content again, its top edge where it is (as for a field's
    // lines taken away); it stays where the list put it
    draw(0)
    check("list fit: the list closed: the bar is small again, on the screen, its top edge where it was (it does not jump)",
          p.frame.height < 120 && near(p.frame.maxY, opened.maxY) && inside(p.frame, vis0), "\(opened) -> \(p.frame)")
    check("list fit: …and the list's cut is let go", m.waitingListCap == nil)
    check("list fit: the list's height is its own, or the cut (never under the least, never over what it is)",
          near(QCBar.listHeight(cap: nil), QCBar.waitingListHeight) && near(QCBar.listHeight(cap: 200), 200) && near(QCBar.listHeight(cap: 10), QCBar.leastListHeight)
          && near(QCBar.listHeight(cap: 5000), QCBar.waitingListHeight))

    // ── a short screen: the list is cut to the room, and scrolls ──────────────────────────────────────────────
    let short = NSRect(x: vis0.minX, y: vis0.minY, width: 1000, height: 360)
    reopen(on: short)
    draw(9, open: true)
    check("list fit: nine rows opened on a 360 pt screen: the bar is inside it, whole", inside(p.frame, short) && p.frame.height <= short.height + 0.5, "\(p.frame) in \(short)")
    check("list fit: …its top is under the menu bar (the visible frame's top)", p.frame.maxY <= short.maxY + 0.5, "\(p.frame)")
    check("list fit: …the list was cut, not under the least", m.waitingListCap.map { $0 < QCBar.waitingListHeight && $0 >= QCBar.leastListHeight } == true, "\(String(describing: m.waitingListCap))")
    draw(0)
    check("list fit: …the list closed: the bar is small and still on the screen, the cut gone", p.frame.height < 120 && inside(p.frame, short) && m.waitingListCap == nil, "\(p.frame) \(String(describing: m.waitingListCap))")

    // ── what else the bar holds is measured, not guessed: a three-line draft and a picture, on a screen that is short for them ─────
    let mid = NSRect(x: vis0.minX, y: vis0.minY, width: 1000, height: 460)
    reopen(on: mid)
    if let pic = picture() {
        m.images = [pic]
        m.field = "one\ntwo\nthree"
        spin(0.4); spinQuiet(p)
        let bare = p.frame.height
        check("list fit: a draft of three lines and a picture make the bar taller (before the list)", bare > low.height + 100, "\(bare) vs \(low.height)")
        draw(9, open: true)
        check("list fit: …nine rows opened on a 460 pt screen: the bar, with the draft and the picture, is inside it", inside(p.frame, mid) && p.frame.height <= mid.height + 0.5, "\(p.frame) in \(mid)")
        check("list fit: …and it is the list that gave (cut, not under the least), the draft and the picture are all there",
              m.waitingListCap.map { $0 < QCBar.waitingListHeight && $0 >= QCBar.leastListHeight } == true && m.images.count == 1 && m.field == "one\ntwo\nthree",
              "\(String(describing: m.waitingListCap)) \(m.images.count)")
        draw(0)
        m.images = []; m.field = ""
    } else { check("list fit: a picture is drawn here", false) }

    // ── the panel goes to another display (windowDidChangeScreen → screenChanged): the list is made again for that screen ──
    reopen(on: vis0)
    draw(9, open: true)
    check("list fit: a list opened on a tall screen is not cut", m.waitingListCap == nil && inside(p.frame, vis0))
    let shortWide = NSRect(x: vis0.minX, y: vis0.minY, width: vis0.width, height: 360)     // (as wide as the tall one: the panel's place across stays on it)
    QCQuiet.screen = shortWide
    // (on the other display the panel's top is on it, as the window server leaves a panel that went there; its bottom is below the screen)
    p.setFrameOrigin(NSPoint(x: p.frame.minX, y: shortWide.maxY - 50 - p.frame.height))
    // while the user moves the panel (a drag across the displays) nothing changes: not the list, not the size (a move never changes the size)
    let dragging = p.frame
    p.isMoving = true
    chat.screenChanged(); spin(0.2)
    check("list fit: the panel changed screen during a move: the list and the frame are left alone", m.waitingListCap == nil && p.frame == dragging, "\(p.frame) vs \(dragging) cap \(String(describing: m.waitingListCap))")
    p.isMoving = false
    chat.screenChanged(); spin(0.3); spinQuiet(p)
    check("list fit: the panel on a 360 pt screen now: the list is cut and the bar is inside it", m.waitingListCap != nil && inside(p.frame, shortWide), "\(p.frame) in \(shortWide) cap \(String(describing: m.waitingListCap))")
    // the same screen reported again (a bar across two displays, the cut moving it from one to the other): the cut that is still needed
    // is not let go, so the list does not grow back at once and the bar is not cut again
    let cut = m.waitingListCap, settled = p.frame
    chat.screenChanged()
    check("list fit: …reported again, the cut still needed stays (nothing grows back)", m.waitingListCap == cut && p.frame == settled, "\(String(describing: m.waitingListCap)) vs \(String(describing: cut)) \(p.frame) vs \(settled)")
    spin(0.3); spinQuiet(p)
    check("list fit: …and after it settles the bar is the same and inside the screen", m.waitingListCap == cut && inside(p.frame, shortWide), "\(p.frame) cap \(String(describing: m.waitingListCap))")
    // a screen with more room: the cut is worked out for it (less than before), not let go while the whole list would not fit there
    let roomier = NSRect(x: vis0.minX, y: vis0.minY, width: vis0.width, height: 440)
    QCQuiet.screen = roomier
    p.setFrameOrigin(NSPoint(x: p.frame.minX, y: roomier.maxY - 50 - p.frame.height))
    chat.screenChanged(); spin(0.3); spinQuiet(p)
    check("list fit: a 440 pt screen: the list is cut less (still cut: the whole list does not fit there) and the bar is inside it",
          m.waitingListCap.map { c in c > (cut ?? 0) + 20 && c < QCBar.waitingListHeight } == true && inside(p.frame, roomier), "\(p.frame) cap \(String(describing: m.waitingListCap)) (was \(String(describing: cut)))")
    QCQuiet.screen = vis0
    chat.screenChanged(); spin(0.3); spinQuiet(p)
    check("list fit: …and back on the tall one the list has its height again", m.waitingListCap == nil && inside(p.frame, vis0), "\(p.frame) cap \(String(describing: m.waitingListCap))")
    draw(0)

    // ── a bar the user moved: with room it keeps its place (the top edge, the left edge); without, it moves only as far as it must ──
    reopen(on: vis0, at: NSPoint(x: vis0.minX + 300, y: vis0.minY + 700))
    let before = p.frame
    draw(9, open: true)
    check("list fit: a bar the user put high on the screen, a list opened: it grows down from where it is, not moved",
          near(p.frame.maxY, before.maxY) && near(p.frame.minX, before.minX) && p.frame.height > before.height + 200 && inside(p.frame, vis0), "\(before) -> \(p.frame)")
    draw(0)
    reopen(on: vis0, at: NSPoint(x: vis0.minX + 300, y: vis0.minY + 150))
    let dragged = p.frame
    draw(9, open: true)
    check("list fit: a bar the user put near the Dock, a list opened: it moved up only as far as it had to (bottom on the visible frame's), across unchanged",
          near(p.frame.minY, vis0.minY) && near(p.frame.minX, dragged.minX) && inside(p.frame, vis0), "\(dragged) -> \(p.frame)")
    draw(0)
    // a bar the user dragged partly below the visible frame that does not grow is left alone (nothing here pulls it back)
    let under = NSPoint(x: vis0.minX + 300, y: vis0.minY - 20)
    reopen(on: vis0)
    draw(9)
    settle(at: under)
    let parked = p.frame
    chat.fit(); spin(0.3); spinQuiet(p)
    check("list fit: a bar the user dragged partly below the visible frame, with no growth, stays where it was put", p.frame == parked, "\(parked) -> \(p.frame)")
    draw(0)

    // ── sized by hand: what fit() compares growth with is the size the user left, not an older one ───────────────────
    // (a) grown by hand, then dragged low: a fit() that changes nothing must not take it for growth and move it
    reopen(on: vis0)
    let content = p.frame.height
    byHand(content + 100)
    settle(at: NSPoint(x: vis0.minX + 300, y: vis0.minY - 20))
    let low2 = p.frame
    chat.fit(); spin(0.3); spinQuiet(p)
    check("list fit: a bar grown by hand and dragged low, a fit() that changes nothing: it does not move", p.frame == low2, "\(low2) -> \(p.frame)")
    // (b) grown by hand with a fit() in between (the size it records is the tall one), shrunk back by hand, then a list opened low:
    // the bar has grown from what the user left, so it ends inside the screen
    reopen(on: vis0)
    byHand(p.frame.height + 400)
    chat.fit(); spin(0.2); spinQuiet(p)
    if let cv = p.contentView { byHand(cv.intrinsicContentSize.height) }
    settle(at: firstPlace(vis0))
    let small = p.frame
    draw(9, open: true)
    check("list fit: grown by hand, shrunk back by hand, then a list opened low: the bar ends inside the screen", inside(p.frame, vis0) && p.frame.height > small.height + 200, "\(small) -> \(p.frame) in \(vis0)")
    draw(0)
}
