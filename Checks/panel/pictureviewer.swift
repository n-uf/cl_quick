// The image viewer's checks (Sources/ImageViewer.swift and ImageEdit.swift, quick_ui's ImageOverlay.swift and ViewerLayout.swift): the
// zoom steps and the fit, where the picture, the ✕ and the toolbar's pills lie (and how far the bar grows), the pointer in every region of the lightbox,
// the pen's marks (pen, highlighter, box, arrow) flattened into the picture, the
// attachment replaced in its place, a sent picture with no pencil, the pen's settings, and the keys. The lightbox is a view
// inside the check panel (which is never on a screen and never key): no window of its own, no posted event (the mouse is
// events handed straight to a view); nothing is written anywhere. With QC_OVERLAY_PNG_DIR set it also draws the lightbox
// to PNGs there (a picture of shapes made here).
//   (called from Checks/panel/main.swift)

import AppKit
import ImageIO
import SwiftUI
@testable import quick_ui

func imageViewerChecks() {
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    func solid(_ w: Int, _ h: Int, _ c: (UInt8, UInt8, UInt8) = (230, 230, 230)) -> QCImage? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(srgbRed: CGFloat(c.0) / 255, green: CGFloat(c.1) / 255, blue: CGFloat(c.2) / 255, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        guard let cg = ctx.makeImage(), case .success(let i) = QCImages.make(base: cg, side: max(w, h)) else { return nil }
        return i
    }
    /// The colour of the pixel at (x, y), counted from the top left, of the picture's bytes.
    func pixel(_ img: QCImage, _ x: Int, _ y: Int) -> (Int, Int, Int)? {
        guard let cg = QCImageEdit.decode(img), let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: srgb,
                                                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return nil }
        ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
        let b = data.assumingMemoryBound(to: UInt8.self)
        return (Int(b[0]), Int(b[1]), Int(b[2]))
    }
    func near(_ a: (Int, Int, Int)?, _ b: (Int, Int, Int), _ tol: Int = 6) -> Bool {
        guard let a else { return false }
        return abs(a.0 - b.0) <= tol && abs(a.1 - b.1) <= tol && abs(a.2 - b.2) <= tol
    }
    let clay = (0xEF, 0x44, 0x44), grey = (230, 230, 230)          // (the pen's red, as it opens)
    // (the geometry checks below use small pictures that stay at 100 % as they open; the section on small pictures at the end
    // turns the enlargement on, and it is on again for everything after)
    QCImageViewer.enlargesSmall = false
    defer { QCImageViewer.enlargesSmall = true }
    // Copy writes to a pasteboard of the check's own, whatever a check presses: never the person's clipboard
    let board = NSPasteboard(name: NSPasteboard.Name("cl-quick-viewer-copy-check-\(UUID().uuidString)"))
    let boardWas = QCImageViewer.pasteboard
    QCImageViewer.pasteboard = { board }
    defer { QCImageViewer.pasteboard = boardWas; board.releaseGlobally() }
    /// The least width of a panel for a picture that can be drawn on: the longest capsule (with Copy), the room of Cancel | Apply and the ✕.
    let leastE = QCViewerLayout.leastWidth(editable: true)

    // ── the zoom steps ──────────────────────────────────────────────────────────────────────────────────────────────
    check("viewer: the steps are 25, 50, 75, 100, 150, 200, 300, 400 %", QCZoom.steps == [25, 50, 75, 100, 150, 200, 300, 400])
    check("viewer: + goes to the next step up, − to the next down", QCZoom.zoomIn(from: 100) == 150 && QCZoom.zoomOut(from: 100) == 75
          && QCZoom.zoomIn(from: 25) == 50 && QCZoom.zoomOut(from: 400) == 300)
    check("viewer: from a fit between steps, + and − go to the step beyond it", QCZoom.zoomIn(from: 63) == 75 && QCZoom.zoomOut(from: 63) == 50
          && QCZoom.zoomIn(from: 99.8) == 150 && QCZoom.zoomOut(from: 100.2) == 75)
    check("viewer: at the ends nothing moves", QCZoom.zoomIn(from: 400) == 400 && QCZoom.zoomOut(from: 25) == 25)
    check("viewer: a fit under the least step goes up to it with +, and − leaves it", QCZoom.zoomIn(from: 12) == 25 && QCZoom.zoomOut(from: 12) == 12)
    check("viewer: clamped to 25…400", QCZoom.clamp(3) == 25 && QCZoom.clamp(900) == 400 && QCZoom.clamp(180) == 180)
    check("viewer: the percent reads \"100 %\"", QCZoom.label(100) == "100 %" && QCZoom.label(62.6) == "63 %")

    // ── the fit ──────────────────────────────────────────────────────────────────────────────────────────────────────
    check("viewer: fit shrinks a wide picture to the viewport's width (1000 px in 500 pt at 1x: 50 %)",
          QCZoom.fit(pixels: CGSize(width: 1000, height: 500), viewport: CGSize(width: 500, height: 500), backing: 1) == 50)
    check("viewer: …or its height when that is what is short", QCZoom.fit(pixels: CGSize(width: 500, height: 1000), viewport: CGSize(width: 800, height: 250), backing: 1) == 25)
    check("viewer: on a 2x screen 1000 px is 500 pt: it fits at 100 %", QCZoom.fit(pixels: CGSize(width: 1000, height: 500), viewport: CGSize(width: 500, height: 500), backing: 2) == 100)
    check("viewer: a small picture is not enlarged to fill the window", QCZoom.fit(pixels: CGSize(width: 100, height: 100), viewport: CGSize(width: 800, height: 600), backing: 1) == 100)
    check("viewer: no size at all fits at 100 %", QCZoom.fit(pixels: .zero, viewport: CGSize(width: 800, height: 600), backing: 2) == 100
          && QCZoom.fit(pixels: CGSize(width: 10, height: 10), viewport: .zero, backing: 2) == 100)

    // ── where things lie in the panel ────────────────────────────────────────────────────────────────────────────────
    // (QCViewerLayout is a pure function; the sketch's numbers: docs/design/picture-viewer-zoom-polish-sketch.html, option O)
    let panelSize = CGSize(width: 520, height: 580)
    let landscape = CGSize(width: 784, height: 490), portrait = CGSize(width: 300, height: 700)
    check("viewer (spec pin): the sketch's constants: the strip 44 pt, the surface's corners 12, the ✕ 28, the surface at least 200 pt, a portrait picture's panel 300 pt at least, the cap 85 %",
          QCViewerLayout.strip == 44 && QCViewerLayout.corner == 12 && QCViewerLayout.closeSide == 28 && QCViewerLayout.surfaceFloor == 200
          && QCViewerLayout.portraitFloor == 300 && QCViewerLayout.capShare == 0.85)
    check("viewer (spec pin): the tools-style sketch's option A capsule: 28 pt tall, 28 pt keys on a 2 pt gap, no padding, the percent 46 wide, a 7 pt divider; the zoom group 136 pt (− % + Fit: 28, 46, 28, 28 and three gaps); Cancel 58 pt, 2 pt from the ✕",
          QCViewerBar.thickness == 28 && QCViewerBar.key == 28 && QCViewerBar.spacing == 2 && QCViewerBar.pad == 0 && QCViewerBar.percentWidth == 46 && QCViewerBar.divider == 7
          && QCViewerBar.length(QCViewerBar.zoom) == 136 && QCViewerLayout.cancelWidth == 58 && QCViewerLayout.cancelGap == 2)
    check("viewer (capsule): its length: 175 pt for a sent picture (the zoom group, a divider, Copy), 214 with the pencil, 424 drawing (a divider and Copy after the drawing group)",
          QCViewerBar.length(QCViewerBar.items(editable: false, pencil: false)) == 175 && QCViewerBar.length(QCViewerBar.items(editable: true, pencil: false)) == 214
          && QCViewerBar.length(QCViewerBar.items(editable: true, pencil: true)) == 424 && QCViewerBar.items(editable: false, pencil: true) == QCViewerBar.zoom + [.divider, .copy])
    check("viewer (capsule): the zoom group is − % + Fit, a divider, then the pencil, the tools, the colour, undo and Reset all, a second divider and Copy last",
          QCViewerBar.zoom == [.zoomOut, .percent, .zoomIn, .fit]
          && QCViewerBar.items(editable: true, pencil: true) == [.zoomOut, .percent, .zoomIn, .fit, .divider, .pencil, .tool(.pen), .tool(.highlighter), .tool(.box), .tool(.arrow), .colour, .undo, .reset, .copyDivider, .copy]
          && QCViewerBar.items(editable: true, pencil: false) == [.zoomOut, .percent, .zoomIn, .fit, .divider, .pencil, .copyDivider, .copy]
          && QCViewerBar.draw(editable: true, pencil: false) == [.pencil] && QCViewerBar.draw(editable: false, pencil: true).isEmpty)
    let P1 = QCViewerLayout.place(in: CGSize(width: 520, height: 369), editable: true, pencil: false)
    let P1E = QCViewerLayout.place(in: CGSize(width: leastE, height: 369), editable: true, pencil: false)
    let P2 = QCViewerLayout.place(in: CGSize(width: leastE, height: 369), editable: true, pencil: true)
    check("viewer (strip): the capsule is centred in the strip in its short state (214 wide at 153 on a 520 bar, 8 pt from the top, level with the ✕)",
          P1.capsule == CGRect(x: 153, y: 8, width: 214, height: 28), "\(P1.capsule)")
    let cancelSlotE = QCViewerLayout.cancel(in: CGSize(width: leastE, height: 369))
    check("viewer (strip): drawing opened on a panel of the least width (556): the capsule's left edge is the edge's 8 (no room to spare), its right end 8 pt off the Cancel key's place",
          leastE == 556 && P2.capsule == CGRect(x: 8, y: 8, width: 424, height: 28) && P2.capsule.maxX == cancelSlotE.minX - QCViewerLayout.edge && cancelSlotE == CGRect(x: 440, y: 8, width: 58, height: 28),
          "\(P2.capsule) \(cancelSlotE)")
    let wideShort = QCViewerLayout.place(in: CGSize(width: 900, height: 400), editable: true, pencil: false)
    let wideDraw = QCViewerLayout.place(in: CGSize(width: 900, height: 400), editable: true, pencil: true)
    let pencilX = { (p: QCViewerLayout.Placed, pencil: Bool) in p.capsule.minX + (QCViewerBar.offset(of: .pencil, in: QCViewerBar.items(editable: true, pencil: pencil)) ?? 0) }
    check("viewer (strip): on a panel with room (900) the pencil, and the zoom group, do not move when drawing opens: the capsule keeps its left edge and grows to the right",
          wideShort.capsule.minX == 343 && wideDraw.capsule.minX == 343 && pencilX(wideShort, false) == pencilX(wideDraw, true) && wideDraw.capsule.width == 424
          && wideDraw.capsule.maxX < QCViewerLayout.cancel(in: CGSize(width: 900, height: 400)).minX - QCViewerLayout.edge, "\(wideShort.capsule) \(wideDraw.capsule)")
    check("viewer (strip): …on a panel of the least width it has to shift, by the least that fits (163 pt: the pencil from 318 to 155), and never under the room of Cancel | Apply",
          pencilX(P1E, false) == 318 && pencilX(P2, true) == 155 && P2.capsule.maxX <= cancelSlotE.minX - QCViewerLayout.edge && P2.capsule.minX >= QCViewerLayout.edge,
          "\(pencilX(P1E, false)) \(pencilX(P2, true))")
    check("viewer (strip): the ✕ at the strip's right end, level with the capsule, 6 pt in from the edge (off macOS's resize zone)",
          P1.close == CGRect(x: 486, y: 8, width: 28, height: 28) && P1.close.midY == P1.capsule.midY, "\(P1.close)")
    check("viewer (strip): the surface is all of the panel under the strip, edge to edge (no margin)", P1.surface == CGRect(x: 0, y: 44, width: 520, height: 325), "\(P1.surface)")
    let narrowDraw = QCViewerLayout.place(in: CGSize(width: 570, height: 400), editable: true, pencil: true, marks: true)
    check("viewer (strip): in a panel too narrow to centre the drawing capsule it moves left, never under the Cancel key (out with marks) or the ✕, which are apart",
          narrowDraw.capsule.maxX <= narrowDraw.cancel.minX - QCViewerLayout.edge && narrowDraw.capsule.minX >= QCViewerLayout.edge
          && narrowDraw.cancel.maxX == narrowDraw.apply.minX - QCViewerLayout.cancelGap && narrowDraw.apply.maxX == narrowDraw.close.maxX && narrowDraw.cancel.height == narrowDraw.close.height
          && narrowDraw.cancel.midY == narrowDraw.close.midY && narrowDraw.apply.width == QCViewerLayout.applyWidth,
          "\(narrowDraw)")
    check("viewer (strip): the Cancel key is out only with marks not yet saved, and only on a picture that can be drawn on (the ✕ stands alone otherwise); its room is kept all the same, so the capsule does not move when it comes out",
          QCViewerLayout.place(in: CGSize(width: leastE, height: 369), editable: true, pencil: true, marks: false).cancel == .zero
          && QCViewerLayout.place(in: CGSize(width: leastE, height: 369), editable: true, pencil: true, marks: true).cancel == cancelSlotE
          && QCViewerLayout.place(in: CGSize(width: 520, height: 369), editable: false, pencil: false, marks: true).cancel == .zero
          && QCViewerLayout.place(in: CGSize(width: leastE, height: 369), editable: true, pencil: true, marks: true).capsule == P2.capsule)
    check("viewer (strip): a sent picture has the zoom group, a divider and Copy, centred", QCViewerLayout.place(in: CGSize(width: 520, height: 300), editable: false, pencil: false).capsule
          == CGRect(x: 172, y: 8, width: 175, height: 28))
    check("viewer (strip): a press in the clear strip, off the capsule and the ✕, drags the window; the capsule, the ✕, and the surface are their own",
          QCViewerLayout.dragsWindow(at: CGPoint(x: 20, y: 20), in: P1) && QCViewerLayout.dragsWindow(at: CGPoint(x: 510, y: 40), in: P1)
          && QCViewerLayout.dragsWindow(at: CGPoint(x: 100, y: 8), in: P1) && QCViewerLayout.dragsWindow(at: CGPoint(x: 140, y: 22), in: P1)
          && !QCViewerLayout.dragsWindow(at: CGPoint(x: 260, y: 22), in: P1) && !QCViewerLayout.dragsWindow(at: CGPoint(x: 500, y: 22), in: P1)
          && !QCViewerLayout.dragsWindow(at: CGPoint(x: 260, y: 44), in: P1) && !QCViewerLayout.dragsWindow(at: CGPoint(x: 260, y: 200), in: P1))
    // the window's resize zones are the window server's: a band inside every edge and a square at every corner. A press there
    // never starts the strip's drag (it was the strip's top few points and its corners that took it, so the top edge and the
    // two top corners could not be pulled), and the Cancel key's place is its own
    check("viewer (resize): a press in a resize zone of the strip (the top edge, the top corners, the sides) is no drag of the window: it is the window server's, to resize with",
          [CGPoint(x: 260, y: 1), CGPoint(x: 260, y: 5), CGPoint(x: 1, y: 22), CGPoint(x: 5, y: 30), CGPoint(x: 519, y: 22), CGPoint(x: 515, y: 40), CGPoint(x: 3, y: 3),
           CGPoint(x: 12, y: 12), CGPoint(x: 508, y: 3), CGPoint(x: 508, y: 12)].allSatisfy { !QCViewerLayout.dragsWindow(at: $0, in: P1) }
          && QCViewerLayout.dragsWindow(at: CGPoint(x: 20, y: 20), in: P1) && QCViewerLayout.dragsWindow(at: CGPoint(x: 100, y: 7), in: P1),
          "\(QCViewerLayout.resizeBand) \(QCViewerLayout.resizeCorner)")
    check("viewer (resize): the zones: a 6 pt band inside every edge and a 14 pt square at every corner (the sides and the bottom as well), none in the middle",
          [CGPoint(x: 0, y: 200), CGPoint(x: 519, y: 200), CGPoint(x: 260, y: 368), CGPoint(x: 260, y: 0), CGPoint(x: 2, y: 360), CGPoint(x: 510, y: 360), CGPoint(x: 10, y: 10), CGPoint(x: 510, y: 10),
           CGPoint(x: 10, y: 360), CGPoint(x: 510, y: 360)].allSatisfy { QCViewerLayout.inResizeZone($0, in: CGSize(width: 520, height: 369)) }
          && ![CGPoint(x: 20, y: 200), CGPoint(x: 260, y: 20), CGPoint(x: 20, y: 20), CGPoint(x: 260, y: 340), CGPoint(x: 20, y: 340), CGPoint(x: 500, y: 20)].contains { QCViewerLayout.inResizeZone($0, in: CGSize(width: 520, height: 369)) }
          && !QCViewerLayout.inResizeZone(CGPoint(x: -1, y: 5), in: CGSize(width: 520, height: 369)))
    // the 2 pt gap between Cancel and the ✕ is part of their capsule: a press there is no window drag (nor a close)
    let P3 = QCViewerLayout.place(in: CGSize(width: leastE, height: 369), editable: true, pencil: true, marks: true)
    check("viewer (strip): the 2 pt gap between Cancel and the ✕ belongs to their capsule: no window drag there, while the clear strip beside it still drags",
          P3.cancel.maxX + 1 == P3.apply.minX - 1 && !QCViewerLayout.dragsWindow(at: CGPoint(x: P3.cancel.maxX + 1, y: 22), in: P3) && !QCViewerLayout.dragsWindow(at: CGPoint(x: P3.cancel.midX, y: 22), in: P3)
          && !QCViewerLayout.dragsWindow(at: CGPoint(x: P3.apply.midX, y: 22), in: P3) && QCViewerLayout.dragsWindow(at: CGPoint(x: P3.cancel.minX - 2, y: 22), in: P3)
          && P3.corner == P3.cancel.union(P3.apply) && P3.apply.maxX == P3.close.maxX, "\(P3.cancel) \(P3.apply)")
    // a key of the capsule, its padding, the divider
    let zItems = QCViewerBar.zoom, dItems = QCViewerBar.items(editable: true, pencil: true)
    check("viewer (capsule): the keys: − on its 28 pt square (no padding), the percent, Fit; nothing past the capsule's height or length",
          QCViewerBar.item(at: CGPoint(x: 15, y: 14), in: zItems) == .zoomOut && QCViewerBar.item(at: CGPoint(x: 55, y: 14), in: zItems) == .percent
          && QCViewerBar.item(at: CGPoint(x: 120, y: 14), in: zItems) == .fit && QCViewerBar.item(at: CGPoint(x: 1, y: 14), in: zItems) == .zoomOut
          && QCViewerBar.item(at: CGPoint(x: 15, y: -1), in: zItems) == nil && QCViewerBar.item(at: CGPoint(x: 15, y: 29), in: zItems) == nil
          && QCViewerBar.item(at: CGPoint(x: 136, y: 14), in: zItems) == nil)
    check("viewer (capsule): …the 2 pt gap between two keys is theirs, half each (no flicker from key to key)",
          QCViewerBar.item(at: CGPoint(x: 28.5, y: 14), in: zItems) == .zoomOut && QCViewerBar.item(at: CGPoint(x: 29.5, y: 14), in: zItems) == .percent)
    let divAt = (QCViewerBar.offset(of: .divider, in: dItems) ?? 0) + 3
    check("viewer (capsule): …the divider is no key", QCViewerBar.item(at: CGPoint(x: divAt, y: 14), in: dItems) == nil && divAt == 141)
    // the card: it drops DOWN from the colour dot over the picture, never above the strip, centred on the dot, inside the panel
    let colourAt = QCViewerBar.offset(of: .colour, in: dItems) ?? 0
    let dotA = CGRect(x: P2.capsule.minX + colourAt, y: P2.capsule.minY + QCViewerBar.pad, width: 28, height: 28)
    let cardA = QCViewerLayout.card(QCPenCard.size, dot: dotA, in: CGSize(width: leastE, height: 369))
    check("viewer (card): it drops down off the colour dot, 4 pt under the strip (the sketch's 48), centred on the dot, over the picture",
          cardA == CGRect(x: 227, y: 48, width: 184, height: 112) && cardA.minY >= QCViewerLayout.strip && abs(cardA.midX - dotA.midX) <= 0.5
          && CGRect(x: 0, y: 44, width: leastE, height: 325).contains(cardA), "\(cardA) \(dotA)")
    let cardEdge = QCViewerLayout.card(QCPenCard.size, dot: CGRect(x: 480, y: 5, width: 28, height: 28), in: CGSize(width: 520, height: 369))
    check("viewer (card): …kept 8 pt inside the panel at its side, and never up in the strip", cardEdge.maxX == 520 - QCViewerLayout.edge && cardEdge.minY == 48
          && QCViewerLayout.card(QCPenCard.size, dot: CGRect(x: 2, y: 5, width: 28, height: 28), in: CGSize(width: 520, height: 369)).minX == QCViewerLayout.edge)
    check("viewer: the card's choices: thicknesses and swatches; nothing on its padding or labels",
          QCPenCard.key(at: CGPoint(x: 20, y: 40)) == .thickness(.thin) && QCPenCard.key(at: CGPoint(x: 130, y: 40)) == .thickness(.thick)
          && QCPenCard.key(at: CGPoint(x: 21, y: 91)) == .ink(.red) && QCPenCard.key(at: CGPoint(x: 161, y: 91)) == .ink(.white)
          && QCPenCard.key(at: CGPoint(x: 3, y: 3)) == nil && QCPenCard.key(at: CGPoint(x: 30, y: 15)) == nil && QCPenCard.key(at: CGPoint(x: 30, y: 67)) == nil
          && QCPenCard.key(at: CGPoint(x: 64, y: 40)) == nil)

    // ── the panel follows the picture: growth, the cap, the slide-in (pure) ─────────────────────────────────────────────
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)
    let bigCap = QCViewerLayout.cap(of: screen)
    check("viewer (cap): 85 % of the screen's visible frame each way, strip included (1440 × 875: 1224 × 743)", bigCap == CGSize(width: 1224, height: 743), "\(bigCap)")
    check("viewer (cap): what a picture may fill is the cap less the strip (what Fit fits it in)", QCViewerLayout.room(cap: bigCap) == CGSize(width: 1224, height: 699))
    func sizeAt(_ pic: CGSize, _ percent: CGFloat, saved: CGFloat = 520, editable: Bool = true, cap: CGSize = bigCap) -> CGSize {
        QCViewerLayout.panelSize(zoomed: CGSize(width: pic.width * percent / 100, height: pic.height * percent / 100), savedWidth: saved, editable: editable, cap: cap)
    }
    check("viewer (growth): a picture at 100 %: its height and the strip (490 + 44), its width (784) as the bar was narrower",
          sizeAt(landscape, 100) == CGSize(width: 784, height: 534), "\(sizeAt(landscape, 100))")
    let wide = CGSize(width: 600, height: 300)
    check("viewer (growth): zoomed in it grows (a 600 × 300 picture: 100 % 600 × 344, 150 % 900 × 494, 200 % 1200 × 644), zoomed out it shrinks again (50 %: the bar's 520 wide, or the least a drawing panel needs, 556, 244 tall)",
          sizeAt(wide, 100) == CGSize(width: 600, height: 344) && sizeAt(wide, 150) == CGSize(width: 900, height: 494) && sizeAt(wide, 200) == CGSize(width: 1200, height: 644)
          && sizeAt(wide, 50) == CGSize(width: leastE, height: 244) && sizeAt(wide, 50, editable: false) == CGSize(width: 520, height: 244) && sizeAt(wide, 100) == CGSize(width: 600, height: 344),
          "\(sizeAt(wide, 150)) \(sizeAt(wide, 50))")
    check("viewer (growth): the picture's surface is never under 200 pt (25 %: 122 pt of picture, 244 tall), and the width never under the bar's",
          sizeAt(landscape, 25) == CGSize(width: leastE, height: 244) && sizeAt(landscape, 25, editable: false) == CGSize(width: 520, height: 244) && sizeAt(landscape, 25, saved: 700).width == 700)
    check("viewer (growth): a portrait picture hugs its width, with a floor (300, or the chat's own least width 320; drawing: the capsule and the room of Cancel | Apply: 556)",
          sizeAt(portrait, 100, editable: false) == CGSize(width: 320, height: 743) && sizeAt(portrait, 50, editable: false) == CGSize(width: 320, height: 394)
          && sizeAt(portrait, 100) == CGSize(width: leastE, height: 743) && sizeAt(CGSize(width: 500, height: 800), 100, editable: false).width == 500
          && sizeAt(CGSize(width: 500, height: 800), 50, editable: false).width == 320, "\(sizeAt(portrait, 100, editable: false)) \(sizeAt(portrait, 50, editable: false))")
    check("viewer (cap): past 85 % of the screen the panel stops, strip included (400 %: 1224 × 743) and the picture pans inside",
          sizeAt(landscape, 400) == bigCap && sizeAt(portrait, 400) == CGSize(width: 1200, height: 743)
          && sizeAt(landscape, 150, cap: CGSize(width: 900, height: 600)) == CGSize(width: 900, height: 600))
    let bar = CGRect(x: 460, y: 500, width: 520, height: 140)          // a bar: its top edge at 640
    let at100 = QCViewerLayout.frame(size: sizeAt(landscape, 100), saved: bar, visible: screen)
    check("viewer (anchor): the strip extends up from the bar's top edge (so the picture starts where the bar's top was), and it grows sideways around the bar's middle",
          at100 == CGRect(x: 328, y: 150, width: 784, height: 534) && at100.maxY == bar.maxY + 44 && at100.midX == bar.midX
          && at100.maxY - 44 == bar.maxY, "\(at100)")
    check("viewer (anchor): zoomed out again it shrinks with the same rule, the same top edge and middle",
          QCViewerLayout.frame(size: sizeAt(landscape, 50), saved: bar, visible: screen) == CGRect(x: 442, y: 395, width: leastE, height: 289)
          && QCViewerLayout.frame(size: sizeAt(landscape, 100), saved: bar, visible: screen) == at100)
    let high = CGRect(x: 460, y: 730, width: 520, height: 140)          // its top at 870, 5 pt under the screen's top
    let topped = QCViewerLayout.frame(size: sizeAt(landscape, 100), saved: high, visible: screen)
    check("viewer (slide): near the top of the screen the window sits just under the menu bar: the picture starts lower than the bar did",
          topped.maxY == screen.maxY && topped.maxY - 44 < high.maxY && topped == CGRect(x: 328, y: 341, width: 784, height: 534), "\(topped)")
    let low = QCViewerLayout.frame(size: sizeAt(landscape, 100), saved: CGRect(x: 460, y: 20, width: 520, height: 140), visible: screen)
    check("viewer (slide): a frame that would pass the bottom (the Dock) is slid up inside the visible frame", low.minY == screen.minY && screen.contains(low), "\(low)")
    let leftEdge = QCViewerLayout.frame(size: sizeAt(landscape, 100), saved: CGRect(x: 0, y: 500, width: 520, height: 140), visible: screen)
    let rightEdge = QCViewerLayout.frame(size: sizeAt(landscape, 100), saved: CGRect(x: 920, y: 500, width: 520, height: 140), visible: screen)
    check("viewer (slide): …and one that would pass a side (growing around the middle of a bar at the edge) is slid in", leftEdge.minX == 0 && rightEdge.maxX == screen.maxX && screen.contains(leftEdge) && screen.contains(rightEdge))
    let atCap = QCViewerLayout.frame(size: sizeAt(landscape, 400), saved: bar, visible: screen)
    check("viewer (cap): at the cap the whole window, strip included, is inside the visible frame", screen.contains(atCap) && atCap.size == bigCap, "\(atCap)")
    let offsetScreen = CGRect(x: 1440, y: -200, width: 1280, height: 720)          // a second screen, to the right and lower
    let second = QCViewerLayout.frame(size: sizeAt(landscape, 100, cap: QCViewerLayout.cap(of: offsetScreen)), saved: CGRect(x: 1700, y: 300, width: 520, height: 140), visible: offsetScreen)
    check("viewer (screens): the cap and the slide are those of the panel's own screen (a second screen's visible frame)",
          offsetScreen.contains(second) && QCViewerLayout.cap(of: offsetScreen) == CGSize(width: 1088, height: 612) && second.height == 534, "\(second)")
    check("viewer: the least panel by hand: the longest capsule (with Copy), the Cancel | Apply room and the ✕ across (556; a sent picture's 225), the strip and the card's reach down (168)",
          QCViewerLayout.least(editable: true) == CGSize(width: 556, height: 168) && QCViewerLayout.least(editable: false) == CGSize(width: 225, height: 164)
          && QCViewerLayout.leastWidth(editable: true) == 556)

    // ── the marks, flattened into the picture ────────────────────────────────────────────────────────────────────────
    let redRGB = clay
    check("viewer: red is #EF4444", abs(QCInk.red.rgb.r * 255 - Double(clay.0)) < 0.01 && abs(QCInk.red.rgb.g * 255 - Double(clay.1)) < 0.01
          && abs(QCInk.red.rgb.b * 255 - Double(clay.2)) < 0.01)
    let size200 = CGSize(width: 200, height: 100)
    check("viewer: the thicknesses are 2, 4 and 8 px, and the highlighter 3 times the pen",
          QCThickness.allCases.map(\.pixels) == [2, 4, 8]
          && QCStroke(points: [.zero], tool: .highlighter, thickness: .medium).width(forPixels: size200) == 12
          && QCStroke(points: [.zero]).width(forPixels: size200) == 4)
    check("viewer: marks are wider on a large picture (1800 px: twice), as the pen was",
          QCStroke(points: [.zero], thickness: .thin).width(forPixels: CGSize(width: 1800, height: 900)) == 4
          && QCStroke(points: [.zero]).width(forPixels: CGSize(width: 800, height: 600)) == 4)
    check("viewer: the colours are red (the first), orange, yellow, green, blue, white", QCInk.allCases == [.red, .orange, .yellow, .green, .blue, .white])
    check("viewer: the tools are pen, highlighter, box, arrow", QCTool.allCases == [.pen, .highlighter, .box, .arrow])
    check("viewer: the pen opens on the pen, red, medium", QCPen() == QCPen(tool: .pen, ink: .red, thickness: .medium))
    guard let flat = solid(200, 100) else { check("viewer: a fixture picture is made", false); return }
    flat.order = 4
    let line = QCStroke(points: [CGPoint(x: 20, y: 50), CGPoint(x: 180, y: 50)])
    let drawn = QCImageEdit.flatten(flat, strokes: [line])
    check("viewer: a stroke is flattened into a new picture, keeping its id, order and size",
          drawn.map { $0 !== flat && $0.id == flat.id && $0.order == 4 && $0.pixels == flat.pixels && $0.payload != flat.payload } == true)
    check("viewer: …the line is red, from the top left", drawn.map { near(pixel($0, 100, 50), redRGB) } == true, "\(String(describing: drawn.flatMap { pixel($0, 100, 50) }))")
    check("viewer: …and the rest of the picture is as it was", drawn.map { near(pixel($0, 100, 10), grey) && near(pixel($0, 100, 90), grey) && near(pixel($0, 10, 50), grey) } == true)
    check("viewer: …the line is where it was drawn (y counted from the top, not the bottom)", drawn.map { near(pixel($0, 100, 20), grey) } == true)
    check("viewer: …it is encoded as before (PNG here, a thumbnail made, under the byte target)",
          drawn.map { $0.payload.mediaType == "image/png" && $0.base64Size <= QCImages.maxBase64 && $0.thumbnail.size.width > 0 } == true)
    let dot = QCImageEdit.flatten(flat, strokes: [QCStroke(points: [CGPoint(x: 100, y: 20)])])
    check("viewer: a click with the pen leaves a dot", dot.map { near(pixel($0, 100, 20), redRGB) && near(pixel($0, 100, 40), grey) } == true)
    check("viewer: with no mark nothing is made, so nothing changes", QCImageEdit.flatten(flat, strokes: []) == nil && QCImageEdit.flatten(flat, strokes: [QCStroke(points: [])]) == nil)
    check("viewer: a box or an arrow with no length is no mark",
          QCImageEdit.flatten(flat, strokes: [QCStroke(points: [CGPoint(x: 50, y: 50)], tool: .box), QCStroke(points: [CGPoint(x: 5, y: 5), CGPoint(x: 5, y: 5)], tool: .arrow)]) == nil)
    // thickness: the pen's line is 2, 4 or 8 px across
    func across(_ t: QCThickness) -> Int? {
        guard let img = QCImageEdit.flatten(flat, strokes: [QCStroke(points: line.points, thickness: t)]) else { return nil }
        return (0..<100).filter { y in pixel(img, 100, y).map { near($0, redRGB, 40) } == true }.count
    }
    let widths = QCThickness.allCases.map(across)
    check("viewer: thin, medium and thick are 2, 4 and 8 px across", widths == [2, 4, 8], "\(widths)")
    // colour: every swatch comes out as itself
    let inks = QCInk.allCases.map { ink -> Bool in
        guard let img = QCImageEdit.flatten(flat, strokes: [QCStroke(points: line.points, ink: ink)]) else { return false }
        let c = ink.rgb
        return near(pixel(img, 100, 50), (Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded())))
    }
    check("viewer: red, orange, yellow, green, blue and white each come out as themselves", inks == [true, true, true, true, true, true], "\(inks)")
    // the highlighter: wide, translucent, no darker where one stroke crosses itself
    let hl = QCStroke(points: [CGPoint(x: 20, y: 50), CGPoint(x: 180, y: 50)], tool: .highlighter, ink: .yellow)
    let hlImg = QCImageEdit.flatten(flat, strokes: [hl])
    let y = QCInk.yellow.rgb
    let blend = (Int((230 * 0.65 + 255 * y.r * 0.35).rounded()), Int((230 * 0.65 + 255 * y.g * 0.35).rounded()), Int((230 * 0.65 + 255 * y.b * 0.35).rounded()))
    check("viewer: a highlighter stroke is 35 % of its colour over the picture, not the colour", hlImg.map { near(pixel($0, 100, 50), blend, 5) } == true,
          "\(String(describing: hlImg.flatMap { pixel($0, 100, 50) })) \(blend)")
    check("viewer: …the picture shows through (not the solid colour, not the grey)",
          hlImg.map { !near(pixel($0, 100, 50), (250, 204, 21), 30) && !near(pixel($0, 100, 50), grey, 6) } == true)
    check("viewer: …and it is three times the pen's width (12 px across)",
          hlImg.map { img in (0..<100).filter { !near(pixel(img, 100, $0), grey, 4) }.count } == 12)
    let back = QCStroke(points: [CGPoint(x: 20, y: 50), CGPoint(x: 180, y: 50), CGPoint(x: 20, y: 52), CGPoint(x: 180, y: 48)], tool: .highlighter, ink: .yellow)
    let backImg = QCImageEdit.flatten(flat, strokes: [back])
    check("viewer: …where one stroke crosses itself it is no darker", backImg.map { near(pixel($0, 100, 50), blend, 5) } == true,
          "\(String(describing: backImg.flatMap { pixel($0, 100, 50) }))")
    let two = QCImageEdit.flatten(flat, strokes: [hl, hl])
    check("viewer: …but a second stroke over the first is", two.map { !near(pixel($0, 100, 50), blend, 5) } == true)
    // the box: an outline, from either corner to the other, in the picture's own pixels
    let boxMark = QCStroke(points: [CGPoint(x: 40, y: 20), CGPoint(x: 160, y: 80)], tool: .box, ink: .blue, thickness: .thick)
    let blue = (Int((QCInk.blue.rgb.r * 255).rounded()), Int((QCInk.blue.rgb.g * 255).rounded()), Int((QCInk.blue.rgb.b * 255).rounded()))
    let boxImg = QCImageEdit.flatten(flat, strokes: [boxMark])
    check("viewer: a box is drawn as an outline: its four sides are in its colour",
          boxImg.map { near(pixel($0, 100, 20), blue) && near(pixel($0, 100, 80), blue) && near(pixel($0, 40, 50), blue) && near(pixel($0, 160, 50), blue) } == true)
    check("viewer: …and it is empty inside and bare outside", boxImg.map { near(pixel($0, 100, 50), grey) && near(pixel($0, 100, 5), grey) && near(pixel($0, 10, 50), grey) } == true)
    var flipped = boxMark; flipped.points = boxMark.points.reversed()
    check("viewer: …the same dragged from the other corner", QCImageEdit.flatten(flat, strokes: [flipped]).map { near(pixel($0, 100, 20), blue) && near(pixel($0, 160, 50), blue) } == true)
    // the arrow: a shaft ending at its second point, with a head there
    let arrow = QCStroke(points: [CGPoint(x: 20, y: 50), CGPoint(x: 160, y: 50)], tool: .arrow, ink: .green)
    let green = (Int((QCInk.green.rgb.r * 255).rounded()), Int((QCInk.green.rgb.g * 255).rounded()), Int((QCInk.green.rgb.b * 255).rounded()))
    let arrowImg = QCImageEdit.flatten(flat, strokes: [arrow])
    check("viewer: an arrow's shaft runs from its start to its tip", arrowImg.map { near(pixel($0, 60, 50), green) && near(pixel($0, 150, 50), green) } == true)
    check("viewer: …its head's barbs go back from the tip on both sides, and nothing is past the tip",
          arrowImg.map { near(pixel($0, 152, 54), green) && near(pixel($0, 152, 46), green) && near(pixel($0, 175, 50), grey) && near(pixel($0, 100, 62), grey) } == true)
    // undo takes the last mark of any kind (the viewer's own undo is checked below); the marks together draw in order
    let mixed = QCImageEdit.flatten(flat, strokes: [line, hl, boxMark, arrow])
    check("viewer: marks of every kind go into one picture", mixed.map { near(pixel($0, 100, 80), blue) && near(pixel($0, 60, 50), green) && near(pixel($0, 40, 35), blue) } == true)

    // ── the attachment replaced in its place ─────────────────────────────────────────────────────────────────────────
    let m = chat.model
    m.newChat(); m.field = ""
    guard let a = solid(120, 80, (10, 20, 30)), let b = solid(200, 100), let c = solid(90, 60, (200, 10, 10)) else { check("viewer: fixtures", false); return }
    a.order = 0; b.order = 1; c.order = 2
    m.images = [a, b, c]
    let before = m.images.map(\.id)
    if let new = QCImageEdit.flatten(b, strokes: [line]) {
        check("viewer: replacing a picture keeps its place and order among the attachments",
              m.replaceImage(b.id, with: new) == .replaced && m.images.map(\.id) == before && m.images[1] === new && m.images[1].order == 1
              && m.images[0] === a && m.images[2] === c)
    } else { check("viewer: the picture is drawn on", false) }
    check("viewer: a picture that is no longer attached (removed, sent) is not put back",
          { () -> Bool in let g = m.images.removeFirst(); return m.replaceImage(g.id, with: g) == .gone && m.images.count == 2 }())
    m.images = [a, b, c]
    m.imageCap = 1
    check("viewer: a drawing that doesn't fit the chat's room leaves the old picture, and says so",
          { () -> Bool in
              let r = QCImageEdit.flatten(b, strokes: [line]).map { m.replaceImage(b.id, with: $0) }
              return r == .noRoom && m.images[1] === b && m.imageNote != nil
          }())
    m.imageCap = QCImages.chatCap
    m.newChat()

    // ── the lightbox, the toolbar's state, the keys ──────────────────────────────────────────────────────────────────
    for name in ["minus.magnifyingglass", "plus.magnifyingglass", "arrow.up.left.and.down.right.magnifyingglass", "pencil", "arrow.uturn.backward", "eraser", "xmark"]
        + QCTool.allCases.map(\.symbol) {
        check("viewer: the symbol \(name) exists", NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil)
    }
    guard let panel = QCViewerOverlay.panel(), let host = panel.contentView, let slot = QCViewerOverlay.slot(in: panel) else {
        check("viewer: the check panel exists, with the lightbox's slot over its content", false); return
    }
    let v = QCImageViewer.shared
    // the helper the "no window was made" checks go by: a new window of ours is named by its class, the text input's is left
    // out. (Neither is ever shown.)
    autoreleasepool {
        final class StandInWindow: NSWindow {}
        final class StandInTextInput: NSWindow {}          // for the system's class where that isn't loaded
        let had = CheckQuiet.windows()
        func made(_ type: NSWindow.Type) -> NSWindow {
            let w = type.init(contentRect: NSRect(x: -30000, y: -30000, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: true)
            w.isReleasedWhenClosed = false
            return w
        }
        let ours = made(StandInWindow.self), theirs = (NSClassFromString(CheckQuiet.textInputWindow) as? NSWindow.Type).map(made)
        let named = CheckQuiet.windowsMade(since: had)
        check("viewer (windows): a new window of ours is named, one of the system's text input is left out",
              theirs.map { NSApp.windows.contains($0) } ?? true && named.count == 1 && named[0].hasSuffix("StandInWindow"), "\(named), text input's made: \(theirs != nil)")
        // the same with a stand-in for the text input's class, so the leaving out is seen whether or not that is loaded
        let standIn = made(StandInTextInput.self), name = NSStringFromClass(StandInTextInput.self)
        let all = CheckQuiet.windowsMade(since: had), left = CheckQuiet.windowsMade(since: had, leavingOut: name)
        check("viewer (windows): a window of the class left out is not counted, every other is",
              NSApp.windows.contains(standIn) && all.contains(name) && !left.contains(name) && left.contains { $0.hasSuffix("StandInWindow") }, "\(all), leaving out \(name): \(left)")
        ours.close(); theirs?.close(); standIn.close()
    }
    let windowsBefore = CheckQuiet.windows()
    // The windows these checks make themselves. A window closed and let go may still be in NSApp.windows: the system holds
    // it as long as it likes (macOS 26 on CI kept the press window, macOS 27 doesn't). Each is kept here, so every
    // machine sees the same, and is left out of "no window was made" as that very object, never its class: a window of
    // any class that the viewer makes is still named.
    var ours: [NSWindow] = []
    func madeByViewer() -> [String] { CheckQuiet.windowsMade(since: windowsBefore + ours) }
    let defaultsBefore = UserDefaults.standard.dictionaryRepresentation() as NSDictionary
    var handed: [QCImage] = []
    /// What a thumbnail hands the viewer for a picture drawn on, as the checks' own attachment: the pictures that come back.
    let take: (QCImage?) -> QCEditResult = { if let i = $0 { handed.append(i) }; return .replaced }
    check("viewer: nothing exists before a thumbnail is pressed", v.overlay == nil && !v.isOpen)
    guard let p1 = solid(400, 300), let p2 = solid(1568, 980) else { check("viewer: fixtures", false); return }
    p1.order = 3

    // ── a card pressed, as the pointer does: the lightbox is DRAWN in the panel ─────────────────────────────────────────
    // The hosting view's layers are SwiftUI's: a view added to it straight is in the view tree (it hit-tests and takes the
    // keyboard) but in no layer tree, so nothing of it was drawn (the panel grew, the card stayed, no dim). Here the press is
    // a real SwiftUI press on the card (events handed to a window that never takes the keyboard and shows the panel's own
    // root on the same model: the panel itself would make this program active), and what is looked at is the panel's
    // layers as the window server is given them, composited here.
    /// The panel's layers composited (1 pt a pixel), and the colour at a point of the window (bottom-left origin), with its
    /// alpha last (0: nothing is drawn there, the desktop shows).
    func composite() -> ((NSPoint) -> (Int, Int, Int, Int)?)? {
        guard let root = host.superview?.layer ?? host.layer else { return nil }
        let w = Int(root.bounds.width), h = Int(root.bounds.height)
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let img = { root.render(in: ctx); return ctx.makeImage() }(),
              let data = img.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        let copy = Data(bytes: bytes, count: img.bytesPerRow * h), stride = img.bytesPerRow
        return { p in
            let x = Int(p.x), row = h - 1 - Int(p.y)              // the image's first row is the window's top
            guard x >= 0, x < w, row >= 0, row < h else { return nil }
            let i = row * stride + x * 4
            return (Int(copy[i]), Int(copy[i + 1]), Int(copy[i + 2]), Int(copy[i + 3]))
        }
    }
    /// The window's 112 pt card squares (their control marks), in window coordinates.
    func cardRects(_ root: NSView) -> [NSRect] {
        var all: [NSView] = []
        func walk(_ v: NSView) { if v is QCControlMarkView { all.append(v) }; v.subviews.forEach(walk) }
        walk(root)
        return all.map { $0.convert($0.bounds, to: nil) }.filter { $0.width == QCAttachRow.tile && $0.height == QCAttachRow.tile }
    }
    if let blue = solid(400, 300, (40, 110, 200)) {
        let wasVisible = panel.isVisible          // (the panel on screen, as the user has it; put back as it was after)
        if !wasVisible { chat.open(); spin(0.4) }
        m.newChat(); m.field = ""
        m.images = [blue]
        spinQuiet(panel)
        // (what the window's resizing rests on, as it is closed: the lightbox must leave it as it is)
        let styleClosed = panel.styleMask, levelClosed = panel.level, movableClosed = panel.isMovable, childrenClosed = panel.childWindows ?? []
        // (the colour sampled where the card is, closed: the composite is read the right way up)
        let barCard = cardRects(host).first
        let closedLook = composite()
        check("viewer (press): the card is drawn in the bar, blue", barCard.flatMap { r in closedLook?(NSPoint(x: r.midX, y: r.midY)) }.map { $0.2 > 150 && $0.0 < 90 } == true,
              "\(String(describing: barCard)) \(String(describing: barCard.flatMap { r in closedLook?(NSPoint(x: r.midX, y: r.midY)) }))")
        check("viewer (press): closed, the slot over the content is nothing to a press: the card's place goes to the hosting view, the field's to the field",
              barCard.map { r in QCDragView.hit(at: NSPoint(x: r.midX, y: r.midY), in: panel) === host } == true
              && QCDragView.hit(at: NSPoint(x: 200, y: barCard.map { $0.minY - 20 } ?? 0), in: panel) is QCTextView,
              "\(String(describing: barCard.map { r in QCDragView.hit(at: NSPoint(x: r.midX, y: r.midY), in: panel) }))")
        autoreleasepool {
            let copy = OffscreenWindow(contentRect: NSRect(x: -30000, y: -30000, width: panel.frame.width, height: panel.frame.height),
                                       styleMask: QuickChatPanel.style, backing: .buffered, defer: false)
            copy.isReleasedWhenClosed = false
            ours.append(copy)
            copy.titleVisibility = .hidden
            copy.titlebarAppearsTransparent = true
            copy.contentView = QuickChatHostingView(rootView: QuickChatRoot(model: m))
            copy.alphaValue = 0.01
            copy.orderFrontRegardless()
            copy.setFrameOrigin(NSPoint(x: -30000, y: -30000))
            spin(0.6)
            if let r = cardRects(copy.contentView!).first {
                func ev(_ t: NSEvent.EventType) -> NSEvent {
                    NSEvent.mouseEvent(with: t, location: NSPoint(x: r.midX, y: r.midY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: copy.windowNumber, context: nil, eventNumber: 31, clickCount: 1, pressure: 1)!
                }
                copy.sendEvent(ev(.leftMouseDown)); spin(0.05); copy.sendEvent(ev(.leftMouseUp)); spin(0.5)
            } else { check("viewer (press): the card is there to press", false) }
            copy.orderOut(nil)
            copy.contentView = nil
            copy.close()
        }
        if let o = v.overlay {
            check("viewer (press): a press on the card opens it on that picture, in the panel on screen",
                  v.current?.id == blue.id && v.editable && o.window === panel && panel.isVisible,
                  "\(String(describing: v.current?.id)) \(blue.id) editable \(v.editable) window \(o.window === panel) visible \(panel.isVisible)")
            check("viewer (press): …in the panel's view tree, in the slot over the content", o.superview === slot && slot.isDescendant(of: host))
            check("viewer (press): …with the panel's content size, not hidden, alpha 1",
                  o.frame.size == host.bounds.size && o.frame.origin == .zero && !o.isHiddenOrHasHiddenAncestor && o.alphaValue == 1 && o.layer?.opacity == 1,
                  "\(o.frame) \(host.bounds) \(o.isHiddenOrHasHiddenAncestor) \(o.alphaValue)")
            var chain: [CALayer] = []
            var l = o.layer
            while let x = l { chain.append(x); l = x.superlayer }
            check("viewer (press): …and its layer is in the window's layer tree (a view in the hosting view straight is in none)",
                  chain.contains { $0 === (host.superview?.layer ?? host.layer) } && chain.allSatisfy { !$0.isHidden && $0.opacity > 0 },
                  "\(chain.map { String(describing: type(of: $0.delegate)) })")
            let look = composite()
            let card = cardRects(host).first
            // (a point of the clear strip, off the capsule and the ✕: the window's own top left, in window coordinates)
            let dimAt = NSPoint(x: 30, y: host.bounds.height - 22)
            // (a fully transparent pixel of a non-opaque window passes a press to the window behind: the strip has a fill of
            // about 1 % alpha, black, that no one sees but that is there for the window server to hit)
            let nearClear: ((Int, Int, Int, Int)?) -> Bool = { $0.map { $0.3 >= 1 && $0.3 <= 5 && $0.0 <= 5 && $0.1 <= 5 && $0.2 <= 5 } == true }
            check("viewer (press): the strip is near-invisible but not nothing: black at about 1 % alpha (at most 2 %), no dim, no bar behind it; the window takes presses there",
                  nearClear(look?(dimAt)) && nearClear(look?(NSPoint(x: host.bounds.maxX - 2, y: host.bounds.height - 30))) && !panel.ignoresMouseEvents,
                  "\(String(describing: look?(dimAt)))")
            let belowStrip = NSPoint(x: 8, y: host.bounds.height - QCViewerLayout.strip - 60)
            check("viewer (press): …under it the picture's surface: its dark ground where the picture is smaller, never the chat's card (the bar's own colour)",
                  look?(belowStrip).map { abs($0.0 - 31) <= 4 && abs($0.1 - 30) <= 4 && abs($0.2 - 29) <= 4 && $0.3 == 255 } == true, "\(String(describing: look?(belowStrip)))")
            check("viewer (press): …the surface's corners are rounded: a corner pixel under the strip is clear, 12 pt in is drawn",
                  look?(NSPoint(x: 0.5, y: 0.5)).map { $0.3 == 0 } == true && look?(NSPoint(x: 14, y: 14)).map { $0.3 == 255 } == true,
                  "\(String(describing: look?(NSPoint(x: 0.5, y: 0.5)))) \(String(describing: look?(NSPoint(x: 14, y: 14))))")
            check("viewer (press): …the chat's content is hidden under it (the card's place shows no blue card)",
                  card.flatMap { r in look?(NSPoint(x: r.midX, y: r.midY)) }.map { !($0.2 > 150 && $0.0 < 90 && $0.3 > 0) } == true,
                  "\(String(describing: card)) \(String(describing: card.flatMap { r in look?(NSPoint(x: r.midX, y: r.midY)) }))")
            let centre = o.convert(NSPoint(x: o.canvas.frame.midX, y: o.canvas.frame.midY), to: nil)
            check("viewer (press): …and the picture is drawn in the middle, as it is", look?(centre).map { $0.2 > 150 && $0.0 < 90 } == true,
                  "\(String(describing: look?(centre)))")
            check("viewer (press): a press in the clear strip, on the card's place or on the field's goes to the lightbox, never to what is behind it",
                  [dimAt, card.map { NSPoint(x: $0.midX, y: $0.midY) } ?? dimAt, NSPoint(x: host.bounds.midX, y: 30)].allSatisfy { p in QCDragView.hit(at: p, in: panel).map { $0 === o || $0.isDescendant(of: o) } == true })

            // can every edge and corner be pulled? What the window's own resizing rests on (macOS's resize zones of a titled,
            // resizable panel: a band inside every edge and a square at each corner, which the frame view hit-tests first) is
            // as it was closed: the lightbox is a view in the panel, no window over it, the style, level and movability are
            // the same, and the frame view's hit test at every edge and corner gives nothing of the lightbox
            let fw = host.bounds.width, fh = host.bounds.height
            let windowZones = [NSPoint(x: fw / 2, y: fh - 2), NSPoint(x: fw / 2, y: 2), NSPoint(x: 2, y: fh / 2), NSPoint(x: fw - 2, y: fh / 2),
                               NSPoint(x: 6, y: fh - 6), NSPoint(x: fw - 6, y: fh - 6), NSPoint(x: 6, y: 6), NSPoint(x: fw - 6, y: 6)]
            check("viewer (resize): the lightbox is a view inside the panel, not a window over its resize zones; the panel's style (titled, resizable), level and movability are as closed",
                  o.window === panel && CheckQuiet.windowsMade(since: childrenClosed, in: panel.childWindows ?? []).isEmpty && panel.styleMask == styleClosed && panel.styleMask.contains(.resizable) && panel.styleMask.contains(.titled)
                  && panel.level == levelClosed && panel.isMovable == movableClosed && !panel.ignoresMouseEvents && madeByViewer().isEmpty,
                  "\(panel.styleMask) \(styleClosed) \(panel.level.rawValue) \(levelClosed.rawValue) \(panel.isMovable) \(movableClosed), made \(madeByViewer()), attached to the panel \(CheckQuiet.windowsMade(since: childrenClosed, in: panel.childWindows ?? []))")
            check("viewer (resize): the frame view's hit test at every edge and corner point (top, bottom, both sides, the four corners) is nothing of the lightbox, as in the chat: the press is the window's to resize with",
                  windowZones.allSatisfy { p in QCDragView.hit(at: p, in: panel).map { $0 !== o && !$0.isDescendant(of: o) } ?? true },
                  "\(windowZones.map { p in QCDragView.hit(at: p, in: panel).map { String(describing: type(of: $0)) } ?? "nil" })")
            let here = panel.frame
            let grow = panel.delegate?.windowWillResize?(panel, to: NSSize(width: here.width + 40, height: here.height + 40))
            let shrink = panel.delegate?.windowWillResize?(panel, to: NSSize(width: here.width - 20, height: here.height - 20))
            check("viewer (resize): the resize guard lets the panel grow (a drag of any edge outward is the size proposed) and shrink to what the layout needs, never handing back the size it has",
                  grow == NSSize(width: here.width + 40, height: here.height + 40) && shrink.map { $0.width == max(QCViewerLayout.leastWidth(editable: true), here.width - 20) && $0.height >= QCViewerLayout.least(editable: true).height && $0.width <= here.width } == true,
                  "\(here) \(String(describing: grow)) \(String(describing: shrink))")

            // the pointer is the lightbox's alone while it is up (no cursor is put on the real pointer here: applyCursor)
            var applied: [NSCursor] = []
            let apply = QCViewerOverlay.applyCursor
            QCViewerOverlay.applyCursor = { applied.append($0) }
            var field: QCTextView?
            func findField(_ v: NSView) { if field == nil { if let t = v as? QCTextView { field = t } else { v.subviews.forEach(findField) } } }
            findField(host)
            check("viewer (pointer): the chat's cursor rectangles are off while it is up (the field's I-beam)", !panel.areCursorRectsEnabled)
            check("viewer (pointer): the chat's own pointers stand back under it (the field, the hosting view, a drag surface), the lightbox's don't",
                  field.map { QCImageViewer.shared.covers($0) } == true && QCImageViewer.shared.covers(host)
                  && !QCImageViewer.shared.covers(o.canvas) && !QCImageViewer.shared.covers(o.capsule) && !QCImageViewer.shared.covers(o.closeKey)
                  && QCDragView.cursor(at: dimAt, in: panel) == nil && QCDragView.cursor(at: NSPoint(x: host.bounds.midX, y: 30), in: panel) == nil)
            check("viewer: the hidden chat's field does not have the keyboard while the lightbox is up: the lightbox does",
                  field.map { panel.firstResponder !== $0 && !(panel.firstResponder is QCTextView) } == true && panel.firstResponder === o,
                  "\(String(describing: panel.firstResponder))")
            let inO = { (p: NSPoint) in o.convert(p, from: nil) }
            spin(0.2)
            // every region of the lightbox and its pointer (points of the overlay: flipped, from its top left)
            let pic = o.canvas.frame, cb = o.capsule.frame, x = o.closeKey.frame
            func at(_ item: QCViewerBar.Item, _ items: [QCViewerBar.Item]) -> NSPoint {
                NSPoint(x: o.capsule.frame.minX + (QCViewerBar.offset(of: item, in: items) ?? 0) + 4, y: o.capsule.frame.midY)
            }
            let zi = QCViewerBar.items(editable: true, pencil: false)
            let arrow = NSCursor.arrow, hand = NSCursor.pointingHand
            check("viewer (pointer): the clear strip, round the capsule and the ✕: the arrow (a press there drags the window)",
                  o.cursor(at: inO(dimAt)) === arrow && o.cursor(at: NSPoint(x: pic.midX, y: 7)) === arrow && o.cursor(at: NSPoint(x: cb.minX - 6, y: cb.midY)) === arrow
                  && o.cursor(at: NSPoint(x: x.minX - 4, y: x.midY)) === arrow && o.cursor(at: NSPoint(x: pic.midX, y: pic.minY - 1)) === arrow)
            check("viewer (pointer): a fitted picture, not drawing (a drag moves the window, there is nothing to pan): the open hand, its rounded corners too",
                  o.cursor(at: inO(centre)) === NSCursor.openHand && o.cursor(at: NSPoint(x: pic.minX + 8, y: pic.midY)) === NSCursor.openHand
                  && o.cursor(at: NSPoint(x: pic.minX + 8, y: pic.minY + 20)) === NSCursor.openHand)
            check("viewer (pointer): the ✕: the pointing hand, all of its square", o.cursor(at: NSPoint(x: x.midX, y: x.midY)) === hand
                  && o.cursor(at: NSPoint(x: x.minX + 1, y: x.minY + 1)) === hand && o.cursor(at: NSPoint(x: x.minX - 1, y: x.midY)) === arrow)
            check("viewer (pointer): the zoom's keys: the pointing hand; the percent (a value) and Fit greyed (fitted): the arrow",
                  v.fitting && o.cursor(at: at(.zoomOut, zi)) === hand && o.cursor(at: at(.percent, zi)) === arrow
                  && o.cursor(at: at(.zoomIn, zi)) === hand && o.cursor(at: at(.fit, zi)) === arrow,
                  "\(o.cursor(at: at(.fit, zi)))")
            check("viewer (pointer): the divider and just outside the capsule (above, below, to either side): the arrow, never the crosshair",
                  o.cursor(at: at(.divider, zi)) === arrow && o.cursor(at: NSPoint(x: cb.midX, y: cb.minY - 1)) === arrow && o.cursor(at: NSPoint(x: cb.midX, y: cb.maxY + 1)) === arrow
                  && o.cursor(at: NSPoint(x: cb.minX - 1, y: cb.midY)) === arrow && o.cursor(at: NSPoint(x: cb.maxX + 1, y: cb.midY)) === arrow)
            check("viewer (pointer): the pencil: the pointing hand", o.cursor(at: at(.pencil, zi)) === hand)
            v.togglePencil()
            let di = QCViewerBar.items(editable: true, pencil: true)
            let cb2 = o.capsule.frame
            func at2(_ item: QCViewerBar.Item) -> NSPoint { NSPoint(x: cb2.minX + (QCViewerBar.offset(of: item, in: di) ?? 0) + 4, y: cb2.midY) }
            check("viewer (pointer): drawing, the tools and the colour dot: the pointing hand; undo and Reset all with nothing to undo or reset: the arrow; the divider: the arrow",
                  o.cursor(at: at2(.tool(.box))) === hand && o.cursor(at: at2(.colour)) === hand
                  && o.cursor(at: at2(.undo)) === arrow && o.cursor(at: at2(.reset)) === arrow && o.cursor(at: at2(.divider)) === arrow)
            v.strokes = [QCStroke(points: [CGPoint(x: 5, y: 5), CGPoint(x: 90, y: 5)])]
            check("viewer (pointer): …with a mark, undo and Reset all: the pointing hand",
                  o.cursor(at: at2(.undo)) === hand && o.cursor(at: at2(.reset)) === hand)
            v.strokes = []
            v.pen = QCPen(tool: .box, ink: .red, thickness: .medium)
            check("viewer (pointer): drawing a box (or an arrow), the crosshair on the picture and its corners; the clear strip stays the arrow",
                  o.cursor(at: inO(centre)) === NSCursor.crosshair && o.cursor(at: NSPoint(x: pic.minX + 20, y: pic.minY + 20)) === NSCursor.crosshair
                  && o.cursor(at: NSPoint(x: cb2.maxX + 4, y: cb2.midY)) === arrow && o.cursor(at: NSPoint(x: cb2.midX, y: cb2.minY - 2)) === arrow)
            v.pen.tool = .arrow
            check("viewer (pointer): …the arrow tool the crosshair too", o.cursor(at: inO(centre)) === NSCursor.crosshair)
            v.pen = QCPen(tool: .pen, ink: .red, thickness: .thick)
            let penW = QCStroke(points: [], tool: .pen, thickness: .thick).width(forPixels: o.canvas.pixels) * o.canvas.scale
            let ps = panel.backingScaleFactor
            check("viewer (pointer): the pen: a ring the width of its mark on the screen (at least 6 pt)",
                  o.cursor(at: inO(centre)) === QCViewerOverlay.ring(diameter: penW, scale: ps) && QCViewerOverlay.ring(diameter: penW, scale: ps) !== NSCursor.crosshair
                  && QCViewerOverlay.ring(diameter: 2).image.size.width == 10 && QCViewerOverlay.ring(diameter: 20).image.size.width == 24,
                  "\(penW) \(ps) \(QCViewerOverlay.ring(diameter: 2).image.size)")
            let r1 = QCViewerOverlay.ring(diameter: 20, scale: 1), r2 = QCViewerOverlay.ring(diameter: 20, scale: 2)
            check("viewer (pointer): …one ring per size and screen scale, drawn in that screen's pixels (24 pt: 24 px at 1x, 48 at 2x)",
                  r1 !== r2 && r2 === QCViewerOverlay.ring(diameter: 20, scale: 2)
                  && (r1.image.representations.first as? NSBitmapImageRep)?.pixelsWide == 24 && (r2.image.representations.first as? NSBitmapImageRep)?.pixelsWide == 48)
            v.pen.tool = .highlighter
            let hlW = QCStroke(points: [], tool: .highlighter, thickness: .thick).width(forPixels: o.canvas.pixels) * o.canvas.scale
            check("viewer (pointer): the highlighter: a wider ring (three times the pen's)", o.cursor(at: inO(centre)) === QCViewerOverlay.ring(diameter: hlW, scale: ps) && hlW > penW)
            v.pen = QCPen()
            v.toggleSettings()
            let cf = o.card.frame
            check("viewer (pointer): the card out: the pointing hand on a thickness and a swatch, the arrow on its padding and labels",
                  !o.card.isHidden && o.cursor(at: NSPoint(x: cf.minX + 30, y: cf.minY + 40)) === hand && o.cursor(at: NSPoint(x: cf.minX + 21, y: cf.minY + 91)) === hand
                  && o.cursor(at: NSPoint(x: cf.minX + 3, y: cf.minY + 3)) === arrow && o.cursor(at: NSPoint(x: cf.minX + 30, y: cf.minY + 15)) === arrow,
                  "\(cf)")
            v.toggleSettings()
            let move = NSEvent.mouseEvent(with: .mouseMoved, location: centre, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                          context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
            o.cursorUpdate(with: move)
            check("viewer (pointer): a cursor update or a move over the picture puts the pen's pointer on (an event comes from the window under the pointer)",
                  applied.last === o.penCursor, "\(applied)")
            o.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: o.convert(NSPoint(x: o.capsule.frame.minX + (QCViewerBar.offset(of: .divider, in: QCViewerBar.items(editable: true, pencil: false)) ?? 0) + 3, y: o.capsule.frame.midY), to: nil), modifierFlags: [], timestamp: 0,
                                                  windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
            check("viewer (pointer): …and a move onto the capsule's divider the arrow", applied.last === arrow)
            let under = QCViewerOverlay.underPointer, pointer = QCViewerOverlay.pointer
            QCViewerOverlay.pointer = { _ in centre }
            applied.removeAll()
            QCViewerOverlay.underPointer = { _ in false }
            o.refreshCursor()
            check("viewer (pointer): with another window under the pointer (Settings, another app's), the lightbox sets nothing on its own", applied.isEmpty, "\(applied)")
            QCViewerOverlay.underPointer = { $0 === panel }
            o.refreshCursor()
            check("viewer (pointer): with the panel under it, it does", applied.last === o.penCursor, "\(applied)")
            v.togglePencil()
            check("viewer (pointer): the pencil off under the pointer: the open hand at once (a fitted picture: a drag moves the window)", applied.last === NSCursor.openHand)
            // (the panel follows the picture up to the cap: on a small screen 400 % is past it, and the picture pans inside)
            let roomy = QCQuiet.screen
            QCQuiet.screen = NSRect(x: panel.frame.midX - 400, y: panel.frame.minY - 300, width: 800, height: 700)
            v.zoomIn(); v.zoomIn(); v.zoomIn(); v.zoomIn()
            let centreZ = o.convert(NSPoint(x: o.canvas.frame.midX, y: o.canvas.frame.midY), to: nil)
            check("viewer (pointer): zoomed past the cap: the open hand on the picture at once (a drag pans it)",
                  o.canvas.pannable && o.cursor(at: NSPoint(x: o.canvas.frame.midX, y: o.canvas.frame.midY)) === NSCursor.openHand && applied.last === NSCursor.openHand,
                  "\(v.percent) \(panel.frame) \(o.canvas.frame) \(o.canvas.display)")
            check("viewer (pointer): …and Fit is a key again", o.cursor(at: at(.fit, QCViewerBar.items(editable: true, pencil: false))) === hand)
            let c = o.canvas
            c.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: centreZ, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            check("viewer (pointer): a press on it closes the hand, and it stays closed wherever the drag goes",
                  applied.last === NSCursor.closedHand && o.cursor(at: inO(centreZ)) === NSCursor.closedHand && o.cursor(at: inO(dimAt)) === NSCursor.closedHand)
            c.mouseUp(with: NSEvent.mouseEvent(with: .leftMouseUp, location: centreZ, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            check("viewer (pointer): let go, the open hand again", applied.last === NSCursor.openHand && o.cursor(at: inO(centreZ)) === NSCursor.openHand)
            c.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: centreZ, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            QCViewerOverlay.underPointer = { _ in false }                  // the drag ended outside the panel, over another window
            c.mouseUp(with: NSEvent.mouseEvent(with: .leftMouseUp, location: centreZ, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            check("viewer (pointer): a pan let go outside the panel leaves the arrow, not the closed hand", applied.last === arrow && !c.panning, "\(applied)")
            QCViewerOverlay.underPointer = { $0 === panel }
            v.fit()
            QCQuiet.screen = roomy
            check("viewer (pointer): fitted again, the open hand (a drag moves the window)", applied.last === NSCursor.openHand)
            // closed with the pointer over the field: its I-beam at once
            if let f = field {
                QCViewerOverlay.pointer = { _ in f.convert(NSPoint(x: f.bounds.midX, y: f.bounds.midY), to: nil) }      // where the field is when it is asked
                v.close(); spin(0.1)
                let fp = f.convert(NSPoint(x: f.bounds.midX, y: f.bounds.midY), to: nil)
                check("viewer (pointer): closed with the pointer over the field, its I-beam at once, and the chat's rectangles back on",
                      applied.last === NSCursor.iBeam && panel.areCursorRectsEnabled && QCDragView.cursor(at: fp, in: panel) === NSCursor.iBeam, "\(applied)")
                autoreleasepool { v.show(blue, edit: take) }
            } else { check("viewer (pointer): the field is found", false) }
            QCViewerOverlay.underPointer = under
            QCViewerOverlay.pointer = pointer
            QCViewerOverlay.applyCursor = apply

            // the usage card (a float over the panel) and the lightbox both hold the panel's cursor rectangles off: AppKit's
            // switch is a flag, so QCCursorRects counts them; the rectangles come back only when both have let go, either order
            autoreleasepool {
                let fw = NSPanel(contentRect: NSRect(x: panel.frame.minX, y: panel.frame.maxY, width: 40, height: 20),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
                fw.isReleasedWhenClosed = false
                ours.append(fw)
                fw.alphaValue = 0
                let fh = QCFloatHost(rootView: AnyView(Color.clear))
                fw.contentView = fh
                fw.disableCursorRects(); fw.disableCursorRects(); fw.enableCursorRects()
                check("viewer (pointer): AppKit's cursor-rectangle switch is a flag, not a count (off twice, on once: on)", fw.areCursorRectsEnabled)
                panel.addChildWindow(fw, ordered: .above)
                fh.holdPanel()
                check("viewer (pointer): the lightbox and a float over the panel both hold them off", QCCursorRects.count(panel) == 2 && !panel.areCursorRectsEnabled)
                fh.releasePanel()
                check("viewer (pointer): the float let go, the lightbox still holds them off", QCCursorRects.count(panel) == 1 && !panel.areCursorRectsEnabled)
                v.close(); spin(0.1)
                check("viewer (pointer): the lightbox closed after it, they are back on (the field's I-beam returns)",
                      QCCursorRects.count(panel) == 0 && panel.areCursorRectsEnabled)
                fh.holdPanel()
                autoreleasepool { v.show(blue, edit: take) }
                v.close(); spin(0.1)
                check("viewer (pointer): the other order: the lightbox opened and closed under a float that holds them, they stay off",
                      QCCursorRects.count(panel) == 1 && !panel.areCursorRectsEnabled)
                fh.releasePanel()
                check("viewer (pointer): …until the float lets go", QCCursorRects.count(panel) == 0 && panel.areCursorRectsEnabled)
                panel.removeChildWindow(fw)
                fw.orderOut(nil)
                fw.contentView = nil
                fw.close()
                // a window that closes while held takes its entry with it
                let tw = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: true)
                tw.isReleasedWhenClosed = false
                ours.append(tw)
                let holder = NSObject()
                QCCursorRects.hold(tw, by: holder)
                let heldBefore = QCCursorRects.count(tw)
                tw.close()
                check("viewer (pointer): a window closed while its rectangles are held leaves no entry behind, and its rectangles on again",
                      heldBefore == 1 && QCCursorRects.count(tw) == 0 && tw.areCursorRectsEnabled)
            }
            autoreleasepool { v.show(blue, edit: take) }
        } else { check("viewer (press): a press on the card opens the lightbox", false) }
        v.close(); spin(0.2)
        check("viewer (pointer): closed, the chat's cursor rectangles are back on and its pointers its own again",
              panel.areCursorRectsEnabled && !QCImageViewer.shared.covers(host))
        check("viewer (press): no window was made by all that (the checks' own apart)", madeByViewer().isEmpty, "made \(madeByViewer())")
        // …and the leaving out is by object: another window of one of those classes, not listed, is named
        let another = OffscreenWindow(contentRect: NSRect(x: -30000, y: -30000, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: true)
        another.isReleasedWhenClosed = false
        let named = madeByViewer()
        check("viewer (windows): a window of the same class as one of the checks' own is still named", named.count == 1 && named[0].hasSuffix("OffscreenWindow"), "\(named)")
        another.close()
        ours.append(another)
        m.images = []; m.newChat(); spinQuiet(panel)
        check("viewer (slot): the slot is found from the hosting view's last subviews: one of them or in one",
              slot.superview === host || slot.superview?.superview === host, "\(String(describing: slot.superview.map { type(of: $0) }))")
        // a panel whose content has no slot (not laid out yet): a press opens nothing, and does not grow the panel
        // (the slot is not taken out of SwiftUI's view for it: SwiftUI no longer sizes one put back)
        do {
            let before = panel.frame
            let find = QCViewerOverlay.findSlot
            QCViewerOverlay.findSlot = { _ in nil }
            autoreleasepool { v.show(blue, edit: take) }
            check("viewer (slot): with no slot in the panel a press opens nothing", !v.isOpen && v.overlay == nil && v.current == nil, "\(v.isOpen)")
            check("viewer (slot): …and the panel is not grown for it", panel.frame == before && QuickChat.shared.lightboxFrame == nil, "\(panel.frame) \(before)")
            check("viewer (slot): …and the keyboard stays where it was", !(panel.firstResponder is QCViewerOverlay))
            autoreleasepool { v.show(blue, edit: take) }
            check("viewer (slot): …nor does a second press", !v.isOpen && panel.frame == before)
            QCViewerOverlay.findSlot = find
            autoreleasepool { v.show(blue, edit: take) }
            check("viewer (slot): with the slot back, the next press opens it there", v.overlay?.superview === slot)
            v.close(); spin(0.2)
            check("viewer (slot): …and closed, the panel is as it was", panel.frame == before, "\(panel.frame) \(before)")
        }
        if !wasVisible { chat.hide(); spin(0.2) }
    } else { check("viewer: fixtures (blue)", false) }

    // the panel's frame follows the picture while the lightbox is up: a bar grows with the zoom (the strip on top, its top
    // edge the bar's top plus the strip, sideways around its middle), stops at 85 % of the screen, is slid inside the screen,
    // and is given back exactly. The screen is a stand-in (QCQuiet.screen): a stage with room above and below the bar.
    m.newChat(); spin(0.4)
    let bar0 = panel.frame
    let roomyScreen = QCQuiet.screen
    func stage(above: CGFloat = 150) -> NSRect { NSRect(x: bar0.midX - 800, y: bar0.minY - 1200, width: 1600, height: 1200 + bar0.height + above) }
    QCQuiet.screen = stage()
    let sc = QCQuiet.screen
    func wantFrame(_ pic: CGSize, _ percent: CGFloat, editable: Bool = true, saved: NSRect = bar0) -> NSRect {
        let z = CGSize(width: pic.width * percent / 100, height: pic.height * percent / 100)
        return QCViewerLayout.frame(size: QCViewerLayout.panelSize(zoomed: z, savedWidth: saved.width, editable: editable, cap: QCViewerLayout.cap(of: QCQuiet.screen)), saved: saved, visible: QCQuiet.screen)
    }
    check("viewer: (the check panel is the bar here, 140 pt tall or so, inside the stage)", !m.isWindow && bar0.height < 260 && sc.contains(bar0) && bar0.maxY + 44 < sc.maxY, "\(bar0) \(sc)")
    panel.ignoresMouseEvents = true          // (the panel's own setting, kept and given back: the strip must take presses while it is up)
    autoreleasepool { v.show(p2, edit: take) }
    let grown = panel.frame
    check("viewer (strip): the panel takes mouse events while the lightbox is up, whatever it was set to", !panel.ignoresMouseEvents)
    let firstLook = composite()          // (at once: no turn of the run loop since the press)
    check("viewer (growth): the chat is already hidden when the panel has its new size: nothing of it, stretched, in the strip on the first frame",
          firstLook?(NSPoint(x: 30, y: host.bounds.height - 22)).map { $0.3 <= 5 } == true, "\(String(describing: firstLook?(NSPoint(x: 30, y: host.bounds.height - 22))))")
    check("viewer (growth): opened on the bar with a wide picture (784 × 490 pt, fitted at 100 %), the panel is the picture and the strip: 784 × 534",
          v.percent == 100 && grown.size == CGSize(width: 784, height: 534) && grown == wantFrame(landscape, 100) && QuickChat.shared.lightboxFrame == bar0, "\(grown) \(bar0) \(v.percent)")
    check("viewer (anchor): …its top edge is the bar's plus the strip (the picture starts where the bar's top was), grown sideways around the bar's middle",
          grown.maxY == bar0.maxY + QCViewerLayout.strip && abs(grown.midX - bar0.midX) <= 0.5, "\(grown) \(bar0)")
    check("viewer (strip): …the lightbox covers all of it: the capsule and the ✕ in the 44 pt strip, the picture's surface under it, edge to edge, the picture just filling it",
          v.overlay.map { o in o.frame.size == host.bounds.size && o.capsule.frame.minY == 8 && o.closeKey.frame.minY == 8 && o.canvas.frame == CGRect(x: 0, y: 44, width: 784, height: 490)
              && o.canvas.display == CGSize(width: 784, height: 490) && !o.canvas.pannable && abs(o.capsule.frame.midX - o.bounds.midX) <= 1 } == true,
          "\(String(describing: v.overlay?.frame)) \(String(describing: v.overlay?.canvas.frame)) \(host.bounds)")
    chat.fit()
    check("viewer: …the bar's own sizing leaves it alone while the lightbox is up", panel.frame == grown)
    v.zoomIn()
    check("viewer (growth): + (150 %) and the panel grows with it, the same top edge and middle: 1176 × 779", v.percent == 150 && panel.frame == wantFrame(landscape, 150)
          && panel.frame.size == CGSize(width: 1176, height: 779) && panel.frame.maxY == grown.maxY && abs(panel.frame.midX - grown.midX) <= 0.5, "\(panel.frame)")
    check("viewer (growth): …the picture fills its surface, nothing to pan; the capsule re-centred and the ✕ at the new right end",
          v.overlay.map { o in o.canvas.frame.size == o.canvas.display && !o.canvas.pannable && abs(o.capsule.frame.midX - o.bounds.midX) <= 1
              && o.closeKey.frame == QCViewerLayout.close(in: o.bounds.size) } == true)
    v.zoomOut(); v.zoomOut()
    check("viewer (growth): − twice (75 %): it shrinks again by the same rule (588 wide, 412 tall)", v.percent == 75 && panel.frame == wantFrame(landscape, 75)
          && panel.frame.size == CGSize(width: 588, height: 412) && panel.frame.maxY == grown.maxY, "\(panel.frame)")
    v.zoomOut(); v.zoomOut()
    check("viewer (growth): …at 25 % the bar's own width and a 200 pt surface under the strip (244 tall), never narrower or shorter",
          v.percent == 25 && panel.frame.size == CGSize(width: max(bar0.width, leastE), height: 244) && panel.frame == wantFrame(landscape, 25), "\(panel.frame)")
    check("viewer (growth): …and the small picture sits in the middle of its surface, on a dark ground",
          v.overlay.map { o in o.canvas.frame.height == 200 && o.canvas.offset.y > 0 && o.canvas.offset.x > 0 } == true)
    v.fit()
    check("viewer (growth): Fit brings the frame back to what it was at the open", panel.frame == grown && v.fitting, "\(panel.frame) \(grown)")
    v.zoomIn(); v.zoomIn(); v.zoomIn(); v.zoomIn()
    check("viewer (cap): zoomed to 400 % the panel stops at 85 % of the screen, strip included, inside it; the picture pans inside",
          v.percent == 400 && panel.frame.size == QCViewerLayout.cap(of: sc) && sc.contains(panel.frame) && v.overlay?.canvas.pannable == true, "\(panel.frame) \(QCViewerLayout.cap(of: sc))")
    check("viewer (cap): …still the bar's top edge plus the strip where it fits the screen, and the bar's middle",
          panel.frame.maxY == grown.maxY && abs(panel.frame.midX - grown.midX) <= 0.5, "\(panel.frame)")
    v.fit()
    // the top of the screen: the window sits just under the menu bar, so the picture starts lower than the bar's top
    QCQuiet.screen = stage(above: 10)
    let topScreen = QCQuiet.screen
    v.zoomIn(); v.zoomOut()
    check("viewer (slide): near the top of the screen the frame is slid in: its top is the screen's (just under the menu bar) and the picture starts lower than the bar's top did",
          panel.frame.maxY == topScreen.maxY && panel.frame.maxY - 44 < bar0.maxY && topScreen.contains(panel.frame) && panel.frame == wantFrame(landscape, 100),
          "\(panel.frame) \(topScreen) \(bar0)")
    // a second, smaller screen around the bar: the cap and the slide are its own
    QCQuiet.screen = NSRect(x: bar0.midX - 450, y: bar0.minY - 150, width: 900, height: bar0.height + 300)
    v.zoomIn(); v.zoomOut()
    check("viewer (screens): the panel's own screen decides the cap (85 % of 900 × 440) and the slide: the window stays inside it",
          QCQuiet.screen.contains(panel.frame) && panel.frame.width <= QCViewerLayout.cap(of: QCQuiet.screen).width && panel.frame.height <= QCViewerLayout.cap(of: QCQuiet.screen).height
          && panel.frame == wantFrame(landscape, 100), "\(panel.frame) \(QCQuiet.screen)")
    QCQuiet.screen = sc
    v.fit()
    check("viewer (growth): the stage back, it is where it was at the open", panel.frame == grown, "\(panel.frame) \(grown)")
    // moved, then zoomed: the panel grows from where it was left (the anchor follows a drag by the strip and the window server's
    // own move), on the screen it is on, never back to the bar's old place; close still gives the bar's exact frame
    if let o = v.overlay {
        let target = NSPoint(x: grown.minX + 200, y: grown.minY - 120)
        let wasDrag = QCViewerOverlay.drag
        QCViewerOverlay.drag = { w, _ in w.setFrameOrigin(target) }
        o.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: o.convert(NSPoint(x: 30, y: 22), to: nil), modifierFlags: [], timestamp: 0,
                                             windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        QCViewerOverlay.drag = wasDrag
        let moved = panel.frame
        let anchor = QuickChat.shared.lightboxAnchor
        check("viewer (anchor): a drag by the strip moves the panel, and the anchor (the bar's top edge and middle) is where it was left",
              moved.origin == target && anchor.map { $0.top == moved.maxY - QCViewerLayout.strip && $0.midX == moved.midX } == true, "\(moved) \(String(describing: anchor))")
        v.zoomIn()
        check("viewer (anchor): …a zoom then grows it from there (the same top edge and middle), not back from the bar's old place",
              panel.frame.size == CGSize(width: 1176, height: 779) && panel.frame.maxY == moved.maxY && abs(panel.frame.midX - moved.midX) <= 0.5
              && panel.frame.maxY != grown.maxY, "\(panel.frame) \(moved)")
        v.zoomOut()
        check("viewer (anchor): …and zoomed out it is the frame it was left in", panel.frame == moved, "\(panel.frame) \(moved)")
        // moved by the window server (the delegate's windowDidMove), too far for the stage: slid back inside it as it grows
        panel.setFrameOrigin(NSPoint(x: sc.maxX - 300, y: moved.minY))
        panel.delegate?.windowDidMove?(Notification(name: NSWindow.didMoveNotification, object: panel))
        let far = panel.frame
        v.zoomIn()
        check("viewer (anchor): a move by the window server is followed the same way; a zoom grows it there, slid inside the screen it is on",
              panel.frame == QCViewerLayout.frame(size: CGSize(width: 1176, height: 779), top: far.maxY - 44, midX: far.midX, visible: sc) && sc.contains(panel.frame)
              && panel.frame.maxX == sc.maxX, "\(panel.frame) \(far)")
        v.close(); spin(0.2)
        check("viewer (restore): …closed, the bar's exact frame comes back all the same (the anchor is gone with it)", panel.frame == bar0 && QuickChat.shared.lightboxFrame == nil
              && QuickChat.shared.lightboxAnchor == nil, "\(panel.frame) \(bar0)")
        autoreleasepool { v.show(p2, edit: take) }
        check("viewer (anchor): opened again it starts from the bar", panel.frame == grown, "\(panel.frame) \(grown)")
        v.pinch(by: 0.2, ended: false); v.pinch(by: 0.2, ended: false)
        check("viewer (pinch): while the fingers are down the picture zooms inside the frame the panel has: the panel is not sized for every event",
              abs(v.percent - 144) < 0.01 && !v.fitting && panel.frame == grown && v.overlay?.canvas.pannable == true, "\(v.percent) \(panel.frame) \(grown)")
        v.pinch(by: 0, ended: true)
        check("viewer (pinch): …and at its end the panel is sized once, to the picture at that zoom", panel.frame == wantFrame(landscape, CGFloat(v.percent))
              && panel.frame.height > grown.height && v.overlay?.canvas.pannable == false, "\(panel.frame) \(v.percent)")
        v.fit()
        // the same pinch as the trackpad delivers it: magnify events handed to the window (sendEvent), at a point over the picture,
        // which take the zoom whichever view or responder (the overlay with the keyboard, the hosting view, the chat's scroll view
        // behind) the window would have routed them to; and to the overlay and the canvas directly. (No real gesture can be made
        // here; what the window server routes to which window is for a real pointer.)
        func magnify(_ delta: CGFloat, _ phase: NSEvent.Phase) -> NSEvent {
            let e = FakeMagnifyEvent()
            e.delta = delta; e.fakePhase = phase; e.fakeWindow = panel
            e.at = o.canvas.convert(NSPoint(x: o.canvas.bounds.midX, y: o.canvas.bounds.midY), to: nil)
            return e
        }
        let pinchFrom = panel.frame
        panel.sendEvent(magnify(0.2, .began)); panel.sendEvent(magnify(0.2, .changed))
        check("viewer (pinch): magnify events delivered to the panel zoom the picture live while the fingers move (100 → 144 %), the panel is not sized for each event",
              abs(v.percent - 144) < 0.01 && !v.fitting && panel.frame == pinchFrom && v.overlay?.canvas.pannable == true, "\(v.percent) \(panel.frame) \(pinchFrom)")
        panel.sendEvent(magnify(0, .ended))
        check("viewer (pinch): …and the last event (ended) sizes the panel once, to the picture at that zoom, nothing handed on to the chat behind",
              panel.frame == wantFrame(landscape, CGFloat(v.percent)) && panel.frame.height > pinchFrom.height && v.overlay?.canvas.pannable == false && m.field.isEmpty, "\(panel.frame) \(v.percent)")
        v.fit()
        o.canvas.magnify(with: magnify(0.3, .changed))
        let viaCanvas = v.percent
        v.fit()
        o.magnify(with: magnify(0.3, .changed))
        check("viewer (pinch): the canvas and the overlay (the first responder) take a magnify event the same way (+30 %)", abs(viaCanvas - 130) < 0.01 && abs(v.percent - 130) < 0.01, "\(viaCanvas) \(v.percent)")
        o.magnify(with: magnify(0, .cancelled))
        v.fit()
    }
    // a resize by the user sets the zoom to the largest that fills the picture's surface (above 100 % too: the most room
    // wins), the % following; when it ends the panel hugs the picture from the anchor the resized frame gives
    if let o = v.overlay {
        let start = panel.frame
        func userSize(_ w: CGFloat, _ h: CGFloat) {
            panel.beginResize()
            panel.setFrame(NSRect(x: start.minX, y: start.maxY - h, width: w, height: h), display: true)
            spin(0.15)
        }
        let before = v.percent
        userSize(1176, 779)
        let wider = v.percent
        check("viewer (resize): the panel dragged wider and taller: the zoom goes up to fill it (100 → 150 %, above the 100 % it opened at), the picture fills the surface's width, nothing to pan",
              before == 100 && abs(wider - 150) < 0.5 && abs(o.canvas.display.width - o.canvas.bounds.width) < 1 && abs(o.canvas.display.height - o.canvas.bounds.height) < 1
              && !o.canvas.pannable && o.canvas.frame == QCViewerLayout.surface(in: o.bounds.size), "\(before) \(wider) \(o.canvas.display) \(o.canvas.bounds)")
        check("viewer (resize): …the % label follows, and the panel is the user's while the drag lasts (the lightbox does not size it)", abs(v.magnification * v.backing * 100 - wider) < 0.01
              && panel.frame.size == CGSize(width: 1176, height: 779) && !v.fitting && v.enabled(.fit))
        userSize(600, 344)
        check("viewer (resize): dragged narrower: the zoom goes down (to 61 %: the surface's height, 300 pt, limits it)",
              v.percent < wider && abs(v.percent - 61.2) < 0.5 && abs(o.canvas.display.height - o.canvas.bounds.height) < 1 && o.canvas.display.width <= o.canvas.bounds.width + 1,
              "\(v.percent) \(o.canvas.display) \(o.canvas.bounds)")
        userSize(1000, 700)
        let dragged = panel.frame
        check("viewer (resize): a size that is not the picture's shape: the width limits (128 %), the picture fills the width and leaves a band under it, while the drag lasts",
              abs(v.percent - 127.55) < 0.2 && abs(o.canvas.display.width - o.canvas.bounds.width) < 1 && o.canvas.bounds.height - o.canvas.display.height > 20, "\(v.percent) \(o.canvas.display) \(o.canvas.bounds)")
        panel.endResize(); spin(0.15)
        check("viewer (resize): …and when it ends the panel hugs the picture: the side with room to spare shrinks to its shape (1000 × 669: the height), no band left, the top edge and the middle where the drag left them",
              panel.frame.size == CGSize(width: 1000, height: 669) && panel.frame.maxY == dragged.maxY && abs(panel.frame.midX - dragged.midX) <= 0.5
              && abs(o.canvas.display.height - o.canvas.bounds.height) < 1.5 && abs(o.canvas.display.width - o.canvas.bounds.width) < 1 && abs(v.percent - 127.55) < 0.2,
              "\(panel.frame) \(dragged) \(o.canvas.display) \(o.canvas.bounds)")
        // dragged to a width just over the least the guard allows (556: it is over the bar's 520 now): the panel hugs the picture
        // at that size, it does not spring to anything wider with bands
        v.fit()
        userSize(560, 400)
        panel.endResize(); spin(0.15)
        check("viewer (resize): a landscape dragged to 560 pt wide (just over the 556 least) hugs the picture when it ends: 560 wide, no band on either axis (±1 pt), not sprung back to another width",
              panel.frame.width == 560 && abs(o.canvas.display.width - o.canvas.bounds.width) <= 1 && abs(o.canvas.display.height - o.canvas.bounds.height) <= 1.01 && !o.canvas.pannable,
              "\(panel.frame) \(o.canvas.display) \(o.canvas.bounds)")
        // a zoom step asked during the drag is sized after the re-fit by the same floors, the user's: down to 50 % the picture is
        // 392 pt wide, which a wider floor would pad with bands; the guard's least (556) is the floor
        v.fit()
        userSize(560, 400)
        v.zoomOut()
        panel.endResize(); spin(0.15)
        check("viewer (resize): a zoom step (71 → 50 %) during a drag to 560 pt, then release: the panel is sized by the user's floors (556 wide, the least) and 289 tall, the height without a band",
              abs(v.percent - 50) < 0.01 && panel.frame.size == CGSize(width: leastE, height: 289) && abs(o.canvas.display.height - o.canvas.bounds.height) <= 1.01,
              "\(v.percent) \(panel.frame) \(o.canvas.display) \(o.canvas.bounds)")
        // dragged past the cap: the guard stops the drag at 85 % of the screen, so the zoom that filled the surface is the one
        // the panel keeps when it ends (no shrink after release that would crop the picture)
        let roomyScreen2 = QCQuiet.screen
        v.fit()
        QCQuiet.screen = NSRect(x: start.minX - 50, y: start.maxY - 900, width: 1100, height: 950)
        let capNow = QCViewerLayout.cap(of: QCQuiet.screen)
        let asked = panel.delegate?.windowWillResize?(panel, to: NSSize(width: 2000, height: 1500))
        check("viewer (resize): the guard stops a drag past 85 % of the screen (935 × 807 on this one) and keeps the least on the other side", asked == NSSize(width: capNow.width, height: capNow.height)
              && panel.delegate?.windowWillResize?(panel, to: NSSize(width: 300, height: 100)) == NSSize(width: leastE, height: 168), "\(String(describing: asked)) \(capNow)")
        userSize(asked?.width ?? 0, asked?.height ?? 0)
        panel.endResize(); spin(0.15)
        check("viewer (resize): …so after release the panel is within the cap, there is no jump, and the picture is whole: zoom × picture fits the surface, nothing cropped",
              panel.frame.width <= capNow.width && panel.frame.height <= capNow.height && o.canvas.display.width <= o.canvas.bounds.width + 0.5
              && o.canvas.display.height <= o.canvas.bounds.height + 0.5 && !o.canvas.pannable && QCQuiet.screen.contains(panel.frame),
              "\(panel.frame) \(capNow) \(o.canvas.display) \(o.canvas.bounds)")
        QCQuiet.screen = roomyScreen2
        v.fit()
        check("viewer (resize): Fit (⌘0) is still the fit at the size it opens at: 100 % and the opening frame's size", v.fitting && v.percent == 100 && panel.frame.size == grown.size, "\(v.percent) \(panel.frame)")
        v.close(); spin(0.2)          // (the resize moved the anchor to where the user left the panel: closed and opened again it starts from the bar)
        check("viewer (restore): closed after a resize, the bar's exact frame comes back", panel.frame == bar0 && QuickChat.shared.lightboxFrame == nil, "\(panel.frame) \(bar0)")
        autoreleasepool { v.show(p2, edit: take) }
    }
    // zoom steps where the width changes (150 % and 75 %), the panel near the screen's right edge, where the middle is slid in
    // and rounded: our own width-first frame is no move of the user's, so the anchor does not drift and the frame comes back
    if v.overlay != nil {
        let screenWas = QCQuiet.screen
        QCQuiet.screen = NSRect(x: screenWas.minX, y: screenWas.minY, width: panel.frame.maxX + 10 - screenWas.minX, height: screenWas.height)
        v.fit()
        let beforeEdge = panel.frame
        v.zoomIn()
        let wideEdge = panel.frame
        v.zoomOut()
        let backEdge = panel.frame
        v.zoomOut()
        let narrowEdge = panel.frame
        v.zoomIn()
        check("viewer (anchor): near the screen's right edge a zoom step that changes the width (150 %: slid in; 75 %: narrower) and its opposite bring the very same frame back, the anchor not drifting",
              wideEdge.width > beforeEdge.width && wideEdge.maxX == QCQuiet.screen.maxX && narrowEdge.width < beforeEdge.width && backEdge == beforeEdge && panel.frame == beforeEdge
              && QuickChat.shared.lightboxAnchor.map { $0.midX == beforeEdge.midX && $0.top == beforeEdge.maxY - QCViewerLayout.strip } == true,
              "\(beforeEdge) \(wideEdge) \(backEdge) \(narrowEdge) \(panel.frame) \(String(describing: QuickChat.shared.lightboxAnchor))")
        QCQuiet.screen = screenWas
        v.fit()
    }
    if let tallPic = solid(600, 1400) {
        autoreleasepool { v.show(tallPic, edit: take) }
        check("viewer (growth): another picture pressed, a portrait one (300 × 700 pt): the panel hugs its width (517: the drawing capsule's least) and the strip, from the frame the bar had",
              panel.frame.size == CGSize(width: leastE, height: 744) && panel.frame == wantFrame(portrait, 100) && panel.frame.maxY == bar0.maxY + 44
              && QuickChat.shared.lightboxFrame == bar0 && v.fitting, "\(panel.frame) \(v.percent)")
        check("viewer (strip): …the capsule is where the drawing capsule needs it (not under the ✕), the ✕ at the right end, the surface under the strip",
              v.overlay.map { o in o.capsule.frame.maxX <= o.closeKey.frame.minX - QCViewerLayout.edge && o.closeKey.frame == QCViewerLayout.close(in: o.bounds.size)
                  && o.canvas.frame == QCViewerLayout.surface(in: o.bounds.size) } == true,
              "\(String(describing: v.overlay.map { ($0.canvas.frame, $0.capsule.frame) }))")
        autoreleasepool { v.show(p1, edit: take) }
        check("viewer (growth): …and a small one after it: 200 × 150 pt, the surface's 200 pt and the strip (244), the bar's width, from the frame the bar had, not the larger one before",
              panel.frame.size == CGSize(width: max(bar0.width, leastE), height: 244) && panel.frame == wantFrame(CGSize(width: 200, height: 150), 100) && panel.frame.maxY == bar0.maxY + 44, "\(panel.frame) \(bar0)")
    } else { check("viewer: fixtures (tall)", false) }
    v.close(); spin(0.2)
    check("viewer (restore): closed, the panel is back to exactly the frame it had, and to its own ignoresMouseEvents (it was true)",
          panel.frame == bar0 && QuickChat.shared.lightboxFrame == nil && !QCLightboxState.shared.up && panel.ignoresMouseEvents, "\(panel.frame) \(bar0)")
    panel.ignoresMouseEvents = false
    v.close()
    check("viewer: a second close changes nothing", panel.frame == bar0)
    autoreleasepool { v.show(p2, edit: take) }
    v.zoomIn(); v.zoomIn(); v.zoomIn(); v.zoomIn()
    v.close(); spin(0.2)
    check("viewer (restore): …closed from the cap, after the zoom: the exact frame again", panel.frame == bar0 && QuickChat.shared.lightboxFrame == nil, "\(panel.frame) \(bar0)")
    // the user's own resize while it is up: held to the least the layout needs; the lightbox waits out a live resize
    let askSmall = NSSize(width: 300, height: 100), askBig = NSSize(width: 900, height: 700)
    check("viewer: with no lightbox up a resize by hand is the user's (the panel's delegate changes nothing)",
          panel.delegate?.windowWillResize?(panel, to: askSmall) == askSmall)
    autoreleasepool { v.show(p2, edit: take) }
    check("viewer: with it up a resize by hand stops at the layout's least (556 × 168 for a picture that can be drawn on), and a larger one goes through",
          panel.delegate?.windowWillResize?(panel, to: askSmall) == NSSize(width: leastE, height: 168)
          && panel.delegate?.windowWillResize?(panel, to: askBig) == askBig, "\(String(describing: panel.delegate?.windowWillResize?(panel, to: askSmall)))")
    panel.setFrame(NSRect(x: grown.minX, y: grown.minY, width: 700, height: 500), display: true)
    chat.fit()
    check("viewer: …a resize by hand while it is up is fine, and the next zoom step sizes it by the rule again", panel.frame.size == CGSize(width: 700, height: 500)
          && { v.zoomIn(); return panel.frame == wantFrame(landscape, 150) }(), "\(panel.frame)")
    v.close(); spin(0.2)
    check("viewer: …closed, the frame it had comes back exactly", panel.frame == bar0 && panel.delegate?.windowWillResize?(panel, to: askSmall) == askSmall)
    panel.beginResize()
    autoreleasepool { v.show(p2, edit: take) }
    check("viewer: opened during the user's live resize, the panel is not sized yet", v.isOpen && panel.frame == bar0 && QuickChat.shared.lightboxFrame == nil
          && QuickChat.shared.pendingLightbox != nil, "\(panel.frame)")
    v.zoomIn()
    check("viewer: …nor does a zoom step during it", panel.frame == bar0 && QuickChat.shared.pendingLightbox != nil)
    panel.endResize(); spin(0.1)
    check("viewer: …and sized to the picture at the zoom it is at when it ends", panel.frame == wantFrame(landscape, 150) && QuickChat.shared.lightboxFrame?.size == bar0.size
          && QuickChat.shared.pendingLightbox == nil, "\(panel.frame)")
    v.close(); spin(0.2)
    let bar1 = panel.frame
    panel.beginResize()
    autoreleasepool { v.show(p2, edit: take) }
    v.close()
    panel.endResize(); spin(0.1)
    check("viewer: closed before the resize ends, nothing is sized", panel.frame == bar1 && QuickChat.shared.lightboxFrame == nil && QuickChat.shared.pendingLightbox == nil,
          "\(panel.frame) \(bar1)")
    // closed while the user sizes the panel: it is not set under the user's hands; it goes back when the resize ends, and
    // the user's size is not kept as the bar's own
    panel.ignoresMouseEvents = true
    autoreleasepool { v.show(p2, edit: take) }
    let atClose = panel.frame
    let extraBefore = bar1
    panel.beginResize()
    v.close()
    check("viewer (restore): closed during the user's live resize, the lightbox is gone and the frame is left alone until it ends; the panel's own ignoresMouseEvents is back at once",
          !v.isOpen && !QCLightboxState.shared.up && panel.frame == atClose && atClose != extraBefore && QuickChat.shared.pendingClose && QuickChat.shared.lightboxFrame != nil
          && panel.ignoresMouseEvents, "\(panel.frame) \(atClose)")
    panel.endResize(); spin(0.1)
    check("viewer (restore): …and when it ends the exact frame it had comes back, before anything of the user's size is recorded",
          panel.frame == extraBefore && QuickChat.shared.lightboxFrame == nil && !QuickChat.shared.pendingClose && QuickChat.shared.lightboxAnchor == nil && panel.ignoresMouseEvents,
          "\(panel.frame) \(extraBefore)")
    panel.ignoresMouseEvents = false
    panel.setFrame(bar0, display: true); spin(0.2)
    let bigBar = NSRect(x: bar0.minX, y: bar0.minY, width: 560, height: 600)
    panel.beginResize(); panel.setFrame(bigBar, display: true); panel.endResize(); spin(0.2)          // the user sized it: a bar's own to keep
    let bigSaved = panel.frame
    autoreleasepool { v.show(p1, edit: take) }
    check("viewer (growth): a bar bigger than the picture needs follows it too (560 wide, the surface's 200 and the strip), from its top edge", panel.frame == wantFrame(CGSize(width: 200, height: 150), 100, saved: bigSaved)
          && panel.frame.size == CGSize(width: 560, height: 244) && panel.frame.maxY == min(bigSaved.maxY + 44, sc.maxY) && bigSaved.width == 560 && bigSaved.height > 244, "\(panel.frame) \(bigSaved)")
    v.close()
    check("viewer (restore): …and closed it is exactly as it was", panel.frame == bigSaved, "\(panel.frame) \(bigSaved)")
    panel.setFrame(bar0, display: true); spin(0.2)
    m.turns = [oneTurn()]; spin(0.6)
    let chatFrame = panel.frame
    check("viewer: (the chat's own size)", m.isWindow && chatFrame.width >= 520 && chatFrame.height >= 520, "\(chatFrame)")
    autoreleasepool { v.show(p1, edit: take) }
    check("viewer (growth): in the chat the panel follows the picture as well (its width, the strip and a 200 pt surface), its top edge plus the strip",
          panel.frame.size == CGSize(width: max(chatFrame.width, leastE), height: 244) && panel.frame.maxY == chatFrame.maxY + 44 && QuickChat.shared.lightboxFrame == chatFrame, "\(panel.frame) \(chatFrame)")
    v.close(); spin(0.2)
    check("viewer (restore): …and when it closes the chat is exactly as it was", panel.frame == chatFrame && QuickChat.shared.lightboxFrame == nil)
    // a bar with an attachment row and a long draft (one paragraph, which wraps) is taller than the picture needs: the panel
    // is never set shorter than the content's least height AT THE WIDTH THE PANEL WILL HAVE (a small portrait picture makes
    // the panel narrower than the bar, so the draft wraps onto more lines there), so AppKit has nothing to adjust afterwards;
    // and it is given back as it was
    m.newChat(); spin(0.4)
    m.images = [a]
    // (one paragraph of about 300 characters: under the field's own cap at both widths, so what differs is the wrapping)
    m.field = String(repeating: "a long draft that wraps over several lines of the field ", count: 5)
    spinQuiet(panel); spin(0.4)
    let tallBar = panel.frame
    // (the bar's own height at the width it is laid out in: its intrinsic one, as QuickChat.fit reads it)
    let leastAtBar = max(panel.minSize.height, host.fittingSize.height, host.intrinsicContentSize.height)
    if let narrowPic = solid(200, 300) {
        autoreleasepool { v.show(narrowPic) }          // (a picture that can't be drawn on: a portrait's panel at the chat's own 320, narrower than the bar's 520)
        let tallOpen = panel.frame
        spin(0.4)
        let settled = panel.frame
        // (the content reports its new least height a turn of the run loop after its width changes: what it needs at the
        // panel's own width is read once it has settled)
        let leastAtPanel = max(panel.minSize.height, host.fittingSize.height, host.intrinsicContentSize.height)
        spin(0.3)
        check("viewer (growth): a tall bar (an attachment, a long wrapping draft) is set no shorter than its content needs at the width the panel is given (the bar's own at the least: \(Int(leastAtBar)) pt, never the 244 the picture needs), kept by its top edge",
              tallOpen.width < tallBar.width && tallOpen.height >= leastAtBar - 0.5 && tallOpen.height > 244 && settled.maxY == tallOpen.maxY && tallOpen.height <= QCQuiet.screen.height,
              "\(leastAtBar) \(tallOpen) \(settled)")
        check("viewer (growth): …the portrait picture's panel (\(Int(tallOpen.width)) wide, not the bar's \(Int(tallBar.width))) wraps the draft further (\(Int(leastAtBar)) → \(Int(leastAtPanel)) pt), the settled panel is that tall at the least and stays as it is",
              leastAtPanel > leastAtBar + 1 && settled.height >= leastAtPanel - 0.5 && panel.frame == settled, "\(leastAtBar) \(leastAtPanel) \(tallOpen) \(settled) \(panel.frame)")
        // on a screen so small that 85 % of it is less than the bar's content needs, the drag guard does not cap the panel under
        // what its content lays out in
        let screenTall = QCQuiet.screen
        QCQuiet.screen = NSRect(x: settled.minX - 100, y: settled.minY - 10, width: 1200, height: settled.height + 20)
        let capTall = QCViewerLayout.cap(of: QCQuiet.screen)
        let askedTall = panel.delegate?.windowWillResize?(panel, to: NSSize(width: 3000, height: 3000))
        check("viewer (resize): a tall bar on a small screen: the cap (\(Int(capTall.height)) pt) is under the content's least (\(Int(panel.minSize.height)) pt): the drag guard holds the panel to the content's, not under it",
              capTall.height < panel.minSize.height && askedTall.map { $0.height >= panel.minSize.height && $0.width <= max(capTall.width, panel.minSize.width) } == true,
              "\(capTall) \(panel.minSize) \(String(describing: askedTall))")
        QCQuiet.screen = screenTall
    } else { check("viewer: fixtures (narrow)", false) }
    v.close(); spin(0.3)
    check("viewer (restore): …and closed, the tall bar is exactly as it was", panel.frame == tallBar, "\(panel.frame) \(tallBar)")
    m.field = ""; m.images = []
    m.newChat(); spin(0.4)
    QCQuiet.screen = roomyScreen

    autoreleasepool { v.show(p1, edit: take) }
    v.overlay?.frame = NSRect(origin: .zero, size: panelSize)          // the chat at its first size
    if let o = v.overlay {
        check("viewer: the lightbox is a view inside the chat panel, not a window of its own",
              o.superview === slot && slot.isDescendant(of: host) && o.window === panel && madeByViewer().isEmpty,
              "made \(madeByViewer())")
        check("viewer: …it covers the panel's whole content", o.frame == NSRect(origin: .zero, size: panelSize) && o.autoresizingMask == [.width, .height])
        check("viewer: …it is clear: no dim, no backing (the strip and the surface's corners are the desktop's)", o.layer?.backgroundColor == nil && QCLightboxState.shared.up)
        check("viewer: …and takes the keyboard from the field while it is up", panel.firstResponder === o)
        let want = QCViewerLayout.place(in: panelSize, editable: true, pencil: false)
        check("viewer: the overlay puts everything where the layout says: the surface, the ✕, the capsule",
              o.canvas.frame == want.surface && o.closeKey.frame == want.close && o.capsule.frame == want.capsule,
              "\(o.canvas.frame) \(o.capsule.frame) \(want)")
        check("viewer: …the surface is all of the panel under the strip, edge to edge; the capsule centred in the strip; the ✕ level with it at the right end, apart from it",
              o.canvas.frame == CGRect(x: 0, y: 44, width: 520, height: 536) && abs(o.capsule.frame.midX - 260) <= 1 && o.capsule.frame.midY == o.closeKey.frame.midY
              && o.closeKey.frame.maxX == 514 && !o.closeKey.frame.intersects(o.capsule.frame)
              && NSRect(origin: .zero, size: panelSize).contains(o.capsule.frame.union(o.closeKey.frame)))
        check("viewer: …with rounded corners (12 pt), and no outline or border round the surface",
              o.canvas.layer?.cornerRadius == 12 && o.canvas.layer?.masksToBounds == true && (o.canvas.layer?.borderWidth ?? 1) == 0)
        check("viewer: …fitted, Fit is there but greyed; the capsule holds the pencil alone after the divider, and Copy last (214 pt)",
              !v.enabled(.fit) && v.enabled(.zoomIn) && o.capsule.frame.width == 214 && o.capsule.frame.height == 28)
        check("viewer: the settings card is not out", o.card.isHidden && !v.settingsOpen)
    } else { check("viewer: the lightbox exists after a press", false) }
    check("viewer: it opens fitted; a small picture shows at 100 %", v.fitting && v.percent == 100 && abs(v.magnification - 1 / v.backing) < 0.001, "\(v.percent) \(v.magnification)")
    check("viewer: …in the middle of its surface (200 × 150 pt), on a dark ground", v.overlay.map { o in o.canvas.display == CGSize(width: 200, height: 150)
              && o.canvas.offset == CGPoint(x: 160, y: 193) && !o.canvas.pannable && o.canvas.layer?.backgroundColor != nil } == true,
          "\(String(describing: v.overlay.map { ($0.canvas.display, $0.canvas.offset) }))")
    check("viewer: a picture not sent yet can be drawn on", v.editable)
    v.zoomIn()
    check("viewer: + goes to 150 % and leaves the fit", v.percent == 150 && !v.fitting && abs(v.magnification - 1.5 / v.backing) < 0.001, "\(v.percent)")
    check("viewer: …and Fit is a key again; the capsule keeps its length (the percent has a fixed width)", v.enabled(.fit) && v.overlay?.capsule.frame.width == 214)
    v.overlay?.frame = NSRect(origin: .zero, size: host.bounds.size)          // (the overlay is the panel's content again, as it is when it follows it)
    v.zoomIn(); v.zoomIn(); v.zoomIn()
    if let o = v.overlay {
        check("viewer: zoomed to 400 % the panel follows the picture (800 × 644: the surface just fits it, nothing to pan); strip and ✕ stay in the strip",
              v.percent == 400 && panel.frame.size == CGSize(width: 800, height: 644) && o.canvas.frame.size == o.canvas.display && !o.canvas.pannable
              && o.capsule.frame.minY == 8 && o.closeKey.frame.minY == 8, "\(panel.frame) \(o.canvas.frame) \(o.canvas.display)")
        // past the cap (a small screen) the picture pans inside its surface, clipped to the rounded corners
        let roomy = QCQuiet.screen
        QCQuiet.screen = NSRect(x: panel.frame.midX - 340, y: panel.frame.midY - 250, width: 680, height: 500)
        v.zoomOut(); v.zoomIn()
        check("viewer (cap): on a small screen the panel stops at 85 % of it (578 × 425), strip included, and the picture moves inside its surface",
              v.percent == 400 && panel.frame.size == CGSize(width: 578, height: 425) && o.canvas.pannable && o.canvas.display.width == 800 && o.canvas.display.height == 600,
              "\(panel.frame) \(o.canvas.frame) \(o.canvas.display)")
        check("viewer: …clipped to the surface's rounded corners", o.canvas.layer?.masksToBounds == true && o.canvas.layer?.cornerRadius == QCViewerLayout.corner)
        let before = o.canvas.offset
        o.canvas.pan(byPoints: CGPoint(x: -60, y: 0))
        check("viewer: …a pan moves it, and never past its edges", o.canvas.offset.x < before.x && o.canvas.offset.x >= o.canvas.bounds.width - o.canvas.display.width - 0.01)
        o.canvas.pan(byPoints: CGPoint(x: 100000, y: 100000))
        check("viewer: …to its top left corner at the most", o.canvas.offset == .zero)
        check("viewer: …and the capsule and the ✕ never move in the strip, the surface under it",
              o.capsule.frame.minY == 8 && o.closeKey.frame == QCViewerLayout.close(in: o.bounds.size) && o.canvas.frame == QCViewerLayout.surface(in: o.bounds.size))
        QCQuiet.screen = roomy
    }
    v.zoomOut(); v.zoomOut(); v.zoomOut(); v.zoomOut(); v.zoomOut(); v.zoomOut(); v.zoomOut(); v.zoomOut()
    check("viewer: − stops at 25 %", v.percent == 25, "\(v.percent)")
    v.fit()
    check("viewer: Fit is the whole picture again", v.fitting && v.percent == 100)

    func key(_ chars: String, _ code: UInt16, _ mods: NSEvent.ModifierFlags) -> NSEvent? {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: 0, context: nil,
                         characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)
    }
    /// A key as the panel gets it (its performKeyEquivalent asks the viewer first): true when someone took it.
    func press(_ e: NSEvent?) -> Bool { guard let e else { return false }; return panel.performKeyEquivalent(with: e) }
    check("viewer: ⌘+ zooms in", press(key("+", 24, [.command, .shift])) && v.percent == 150)
    check("viewer: ⌘= does too", press(key("=", 24, .command)) && v.percent == 200)
    check("viewer: ⌘− zooms out", press(key("-", 27, .command)) && v.percent == 150)
    check("viewer: ⌘0 is the fit", press(key("0", 29, .command)) && v.fitting && v.percent == 100)
    // zoom pushes the frame out and in, both ways: in grows it, out shrinks it, down to the floor, and back to the same frame
    let keyAt100 = panel.frame
    let grewIn = press(key("+", 24, [.command, .shift])) && panel.frame.height > keyAt100.height && panel.frame.maxY == keyAt100.maxY
    let in150 = panel.frame
    check("viewer (growth): ⌘+ grows the panel (150 %: 225 pt of picture and the strip, 269 tall) and ⌘− brings the very same frame back",
          grewIn && in150.height == 269 && press(key("-", 27, .command)) && panel.frame == keyAt100, "\(in150) \(panel.frame) \(keyAt100)")
    check("viewer (growth): ⌘− on down (75, 50, 25 %) shrinks it to the 200 pt surface and the bar's width, and no further; ⌘+ then ⌘− twice is the same again",
          press(key("-", 27, .command)) && press(key("-", 27, .command)) && press(key("-", 27, .command)) && v.percent == 25
          && panel.frame.size == CGSize(width: keyAt100.width, height: 244) && panel.frame.maxY == keyAt100.maxY && panel.frame == keyAt100
          && press(key("+", 24, [.command, .shift])) && press(key("-", 27, .command)) && panel.frame == keyAt100, "\(panel.frame) \(keyAt100)")
    check("viewer: (⌘0 again)", press(key("0", 29, .command)) && v.fitting && panel.frame == keyAt100)
    check("viewer: a key it doesn't take goes on", !v.handle(key("q", 12, .command)!, in: panel) && !v.handle(key("a", 0, [])!, in: panel))

    // the pencil
    v.togglePencil()
    check("viewer: the pencil toggles on", v.pencil)
    check("viewer: …and the drawing group then has the four tools, the colour, undo and Reset all, after the divider, and Copy last",
          QCViewerBar.items(editable: v.editable, pencil: v.pencil) == [.zoomOut, .percent, .zoomIn, .fit, .divider, .pencil, .tool(.pen), .tool(.highlighter), .tool(.box), .tool(.arrow), .colour, .undo, .reset, .copyDivider, .copy])
    // VoiceOver: every key of the ✕ and the two pills says what it is (the tree is built only for an accessibility client;
    // with none, as headless, it is said and not looked for)
    if let o = v.overlay {
        func labels(of element: Any, depth: Int = 0) -> [String] {
            guard depth < 14, let e = element as? NSAccessibilityProtocol else { return [] }
            var out: [String] = []
            if let l = e.accessibilityLabel(), !l.isEmpty { out.append(l) }
            for c in (e.accessibilityChildren() ?? []) { out += labels(of: c, depth: depth + 1) }
            return out
        }
        spin(0.2)
        let said = Set([o.closeKey, o.capsule].flatMap { labels(of: $0 as NSView) })
        let want: Set<String> = ["Close", "Zoom out", "Zoom 100 %", "Zoom in", "Fit", "Pencil", "Pen", "Highlighter", "Box", "Arrow",
                                 "Pen colour and thickness", "Undo", "Reset all", "Copy"]
        if said.isEmpty { print("NOTE viewer: no accessibility tree is built without a client; the keys' VoiceOver labels are not looked for here") }
        else { check("viewer: VoiceOver has a label for every key: ✕, the zoom's, the percent, the pencil, the tools, the colour, undo, Reset all",
                     want.isSubset(of: said), "missing \(want.subtracting(said))") }
    }
    check("viewer: …the capsule grew with them (424 pt), keeping its left edge as far as the ✕ allows, the ✕ and the surface unmoved",
          v.overlay.map { $0.capsule.frame.width == 424 && $0.capsule.frame.minY == 8 && $0.capsule.frame.maxX <= $0.closeKey.frame.minX - QCViewerLayout.edge
              && $0.closeKey.frame == QCViewerLayout.close(in: $0.bounds.size) && $0.canvas.frame == QCViewerLayout.surface(in: $0.bounds.size) } == true)
    // the look: the app's accent (#D97757), the lit keys (V1: the chosen tool a neutral highlight, the toggle on by its icon alone)
    let acc = NSColor(QCColor.accent).usingColorSpace(.sRGB)
    check("viewer (spec pin): the accent is the app's own #D97757, not the sketch's system orange",
          acc.map { abs($0.redComponent * 255 - 0xD9) < 1 && abs($0.greenComponent * 255 - 0x77) < 1 && abs($0.blueComponent * 255 - 0x57) < 1 } == true)
    let litFill = NSColor(QCViewerLook.lit).usingColorSpace(.sRGB)
    check("viewer (spec pin): the chosen tool's highlight is neutral white at 14 % on dark; the glyphs the ✕'s 12 pt semibold; the keys 28 pt, the capsule 28 pt (the drawn keys are looked at below)",
          litFill.map { $0.redComponent == $0.greenComponent && $0.greenComponent == $0.blueComponent && $0.redComponent > 0.99 && abs($0.alphaComponent - 0.14) < 0.005 } == true
          && QCViewerLook.iconSize == 12 && QCViewerLook.iconWeight == .semibold && QCViewerBar.key == 28 && QCViewerBar.thickness == 28 && QCViewerLayout.closeSide == 28)
    if let o = v.overlay, let rep = o.capsule.bitmapImageRepForCachingDisplay(in: o.capsule.bounds) {
        spin(0.3)
        o.capsule.cacheDisplay(in: o.capsule.bounds, to: rep)
        let items = QCViewerBar.items(editable: true, pencil: true)
        let k = CGFloat(rep.pixelsWide) / o.capsule.bounds.width
        func rgba(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int, a: Double)? {
            guard x >= 0, y >= 0, x < rep.pixelsWide, y < rep.pixelsHigh, let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return nil }
            return (Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()), Double(c.alphaComponent))
        }
        func at(_ item: QCViewerBar.Item, _ dx: CGFloat, _ dy: CGFloat) -> (r: Int, g: Int, b: Int, a: Double)? {
            guard let x0 = QCViewerBar.offset(of: item, in: items) else { return nil }
            return rgba(Int(((x0 + dx) * k).rounded()), Int(((QCViewerBar.pad + dy) * k).rounded()))
        }
        /// How many pixels of a key are in the accent's hue (red high, green middling, blue low).
        func accentPixels(_ item: QCViewerBar.Item) -> Int {
            guard let x0 = QCViewerBar.offset(of: item, in: items) else { return -1 }
            var n = 0
            for x in Int((x0 * k).rounded())..<Int(((x0 + QCViewerBar.key) * k).rounded()) {
                for y in Int((QCViewerBar.pad * k).rounded())..<Int(((QCViewerBar.pad + QCViewerBar.key) * k).rounded()) {
                    if let c = rgba(x, y), c.a > 0.5, c.r > 170, c.g > 80, c.g < 150, c.b < 120, c.r - c.b > 80 { n += 1 }
                }
            }
            return n
        }
        let lit = at(.tool(.pen), 3.5, 14), plain = at(.tool(.highlighter), 3.5, 14), pencil = at(.pencil, 3.5, 14)
        check("viewer (look): the chosen tool (the pen) has the neutral highlight: a lighter, colourless square behind it; the next tool has none",
              lit != nil && plain != nil && lit.map { $0.r - (plain?.r ?? 0) >= 20 && $0.r - (plain?.r ?? 0) <= 50 && abs($0.r - $0.g) <= 3 && abs($0.g - $0.b) <= 3 } == true,
              "\(String(describing: lit)) \(String(describing: plain))")
        check("viewer (look): …the pencil, on while drawing, is shown by its icon in the accent alone: accent pixels in it, no fill behind it, none in the lit tool",
              accentPixels(.pencil) >= 8 && accentPixels(.tool(.pen)) == 0 && pencil.map { abs($0.r - (plain?.r ?? -99)) <= 4 && abs($0.a - (plain?.a ?? -1)) < 0.03 } == true,
              "pencil \(accentPixels(.pencil)) pen \(accentPixels(.tool(.pen))) \(String(describing: pencil)) \(String(describing: plain))")
        check("viewer (look): …no two filled shapes touch: the lit square's neighbours (the pencil before it, the highlighter after it) are not filled",
              at(.pencil, 25, 14).map { abs($0.r - (plain?.r ?? -99)) <= 4 } == true && at(.tool(.highlighter), 25, 14).map { abs($0.r - (plain?.r ?? -99)) <= 4 } == true)
        // every tool in turn, the freehand pen and the highlighter too: the toggle (pencil) is told from the chosen tool by hue:
        // the toggle's icon is the accent's, the chosen tool is a neutral highlight with a white icon, no accent anywhere on it
        var notRight: [String] = []
        for t in QCTool.allCases {
            v.pen.tool = t
            spin(0.25)
            o.capsule.cacheDisplay(in: o.capsule.bounds, to: rep)
            let neighbour = QCTool.allCases.first { $0 != t } ?? .pen
            let chosen = at(.tool(t), 3.5, 14), other = at(.tool(neighbour), 3.5, 14)
            let neutral = chosen.map { c in c.r - (other?.r ?? 0) >= 20 && abs(c.r - c.g) <= 3 && abs(c.g - c.b) <= 3 } == true
            let noAccentInTools = QCTool.allCases.allSatisfy { accentPixels(.tool($0)) == 0 }
            if !(neutral && noAccentInTools && accentPixels(.pencil) >= 8) { notRight.append("\(t.name): neutral \(neutral) accentInTools \(!noAccentInTools) pencil \(accentPixels(.pencil))") }
        }
        v.pen.tool = .pen
        check("viewer (look): each tool chosen in turn (pen, highlighter, box, arrow) is a neutral white highlight with no accent-hued pixel in any tool key, while the pencil's icon (the toggle, on) has them",
              notRight.isEmpty, "\(notRight)")
    } else { check("viewer (look): the capsule can be drawn to look at", false) }
    // the ✕ is the chat's own close button: its fills are the chat's (QCCornerButton), on the chat's darker capsule
    check("viewer (spec pin): the chat's corner button fills: hover #4A4944, press #3A3935, the capsule behind it #1C1C1A; the ✕'s square is its 28 pt row",
          [QCCornerButton.hoverFill, QCCornerButton.pressFill, QCCornerButton.capsuleFill].map { c -> [Int] in
              guard let n = NSColor(c).usingColorSpace(.sRGB) else { return [] }
              return [Int((n.redComponent * 255).rounded()), Int((n.greenComponent * 255).rounded()), Int((n.blueComponent * 255).rounded())] }
          == [[0x4A, 0x49, 0x44], [0x3A, 0x39, 0x35], [0x1C, 0x1C, 0x1A]] && QCViewerLayout.closeSide == QCSpace.row && QCCornerButton.radius == QCSpace.corner - QCSpace.cornerInset)
    if let o = v.overlay {
        // a 28 pt square drawn in the lightbox's window as the keys are, over the chat's capsule fill: its pixel near the key's left
        // edge, off the glyph (the colour as this drawing path gives it, so keys and references are read the same way)
        func keyPixel(_ content: AnyView) -> (Int, Int, Int)? {
            let host = QCViewerHost(rootView: AnyView(ZStack { Rectangle().fill(QCCornerButton.capsuleFill); content }.frame(width: 28, height: 28)
                .environment(\.colorScheme, .dark).ignoresSafeArea()))
            host.frame = NSRect(x: 100, y: 100, width: 28, height: 28)
            o.addSubview(host)
            defer { host.removeFromSuperview() }
            spin(0.4)
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
            host.cacheDisplay(in: host.bounds, to: rep)
            let k = CGFloat(rep.pixelsWide) / host.bounds.width
            guard let c = rep.colorAt(x: Int((5 * k).rounded()), y: Int((14 * k).rounded()))?.usingColorSpace(.sRGB) else { return nil }
            return (Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
        }
        func same(_ a: (Int, Int, Int)?, _ b: (Int, Int, Int)?, _ tol: Int = 2) -> Bool {
            guard let a, let b else { return false }
            return abs(a.0 - b.0) <= tol && abs(a.1 - b.1) <= tol && abs(a.2 - b.2) <= tol
        }
        func tool(_ state: String) -> AnyView {
            AnyView(QCViewerKey(symbol: "scribble", help: "Pen", key: "tool") {}.environment(\.qcCornerHover, state))
        }
        func close(_ state: String) -> AnyView {
            AnyView(QCCornerButton(symbol: "xmark", help: "Close (Esc)", key: "close") {}.environment(\.qcCornerHover, state))
        }
        let toolRest = keyPixel(tool("none")), closeRest = keyPixel(close("none"))
        let toolHover = keyPixel(tool("hover-tool")), closeHover = keyPixel(close("hover-close")), hoverRef = keyPixel(AnyView(Rectangle().fill(QCCornerButton.hoverFill)))
        let toolPress = keyPixel(tool("press-tool")), closePress = keyPixel(close("press-close")), pressRef = keyPixel(AnyView(Rectangle().fill(QCCornerButton.pressFill)))
        let capRef = keyPixel(AnyView(EmptyView()))
        // a picture's hover names one key: another key (here the pencil) stays at rest under "hover-tool"
        let otherKey = keyPixel(AnyView(QCViewerKey(symbol: "pencil", help: "Draw", key: "pencil") {}.environment(\.qcCornerHover, "hover-tool")))
        check("viewer (look): a tool key's hover and press fills are the ✕'s (one code path, QCCornerKeyStyle): drawn, they equal the ✕'s and the chat's constants (#4A4944, #3A3935); at rest the key is the capsule's own fill",
              same(toolHover, closeHover) && same(toolHover, hoverRef) && same(toolPress, closePress) && same(toolPress, pressRef) && !same(toolHover, toolPress, 4)
              && same(toolRest, closeRest) && same(toolRest, capRef) && same(otherKey, toolRest),
              "hover \(String(describing: toolHover)) \(String(describing: closeHover)) \(String(describing: hoverRef)) press \(String(describing: toolPress)) \(String(describing: closePress)) \(String(describing: pressRef)) rest \(String(describing: toolRest)) \(String(describing: capRef))")
        // the capsules: the tools capsule (a pixel of the gap between two keys) is the chat's #1C1C1A as drawn, the corner capsule
        // behind the ✕ (a layer: its colour read directly) the same fill with the chat's corner (11)
        let gapPixel: (Int, Int, Int)? = {
            guard let rep = o.capsule.bitmapImageRepForCachingDisplay(in: o.capsule.bounds) else { return nil }
            o.capsule.cacheDisplay(in: o.capsule.bounds, to: rep)
            let k = CGFloat(rep.pixelsWide) / o.capsule.bounds.width
            guard let c = rep.colorAt(x: Int((29 * k).rounded()), y: Int((14 * k).rounded()))?.usingColorSpace(.sRGB) else { return nil }          // (the gap after −)
            return (Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
        }()
        let corner = o.cornerCap.layer?.backgroundColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }
        let want = NSColor(QCCornerButton.capsuleFill).usingColorSpace(.sRGB)
        check("viewer (look): the tools capsule's fill equals the chat's capsule fill (#1C1C1A) as drawn, and the capsule behind the ✕ and Cancel is that colour with the chat's corner radius",
              same(gapPixel, capRef) && corner != nil && want != nil && abs(corner!.redComponent - want!.redComponent) < 0.005 && abs(corner!.greenComponent - want!.greenComponent) < 0.005
              && abs(corner!.blueComponent - want!.blueComponent) < 0.005 && o.cornerCap.layer?.cornerRadius == QCCornerButton.radius, "\(String(describing: gapPixel)) \(String(describing: capRef))")
    } else { check("viewer: the ✕ can be drawn to look at", false) }
    v.strokes = [line, QCStroke(points: [CGPoint(x: 5, y: 5), CGPoint(x: 9, y: 9)])]
    check("viewer: two strokes drawn", v.strokeCount == 2)
    check("viewer: ⌘Z takes the last one back", press(key("z", 6, .command)) && v.strokeCount == 1 && v.strokes == [line])
    v.undo(); v.undo()
    check("viewer: undo with none left does nothing", v.strokeCount == 0)
    let hlMark = QCStroke(points: [CGPoint(x: 10, y: 10), CGPoint(x: 90, y: 12)], tool: .highlighter, ink: .yellow)
    let boxM = QCStroke(points: [CGPoint(x: 20, y: 20), CGPoint(x: 80, y: 70)], tool: .box, ink: .blue, thickness: .thick)
    let arrowM = QCStroke(points: [CGPoint(x: 30, y: 30), CGPoint(x: 120, y: 90)], tool: .arrow, ink: .green)
    v.strokes = [line, hlMark, boxM, arrowM]
    v.undo()
    check("viewer: undo takes the last mark of any kind (an arrow), then the box, then the highlighter",
          v.strokes == [line, hlMark, boxM] && { v.undo(); return v.strokes == [line, hlMark] }() && { v.undo(); return v.strokes == [line] }() && v.strokeCount == 1)
    // Reset all: every mark off and the fit again; the pen as it was; undo brings the marks back as one step
    v.strokes = [line, hlMark, boxM, arrowM]
    v.pen = QCPen(tool: .box, ink: .blue, thickness: .thick)
    v.zoomIn(); v.zoomIn()
    check("viewer: (zoomed, with four marks: Reset all can be pressed)", !v.fitting && v.canReset && v.canUndo)
    v.resetAll()
    check("viewer: Reset all takes every mark away and fits the picture again", v.strokeCount == 0 && v.strokes.isEmpty && v.fitting && v.percent == 100,
          "\(v.strokeCount) \(v.fitting) \(v.percent)")
    check("viewer: …the pen's tool, colour and thickness stay, and so does the pencil",
          v.pen == QCPen(tool: .box, ink: .blue, thickness: .thick) && v.pencil)
    check("viewer: …fitted with no mark, there is nothing to reset", !v.canReset)
    check("viewer: …and undo can bring the marks back", v.canUndo)
    check("viewer: ⌘Z after Reset all brings every mark back, as one step", press(key("z", 6, .command)) && v.strokes == [line, hlMark, boxM, arrowM] && v.strokeCount == 4)
    v.resetAll()
    v.strokes = [hlMark]                              // a mark drawn after the reset
    v.undo()
    check("viewer: a mark drawn after Reset all is undone first", v.strokes.isEmpty && v.canUndo)
    v.undo()
    check("viewer: …then the reset", v.strokes == [line, hlMark, boxM, arrowM])
    v.undo(); v.undo(); v.undo(); v.undo()
    check("viewer: …and with every mark undone there is nothing more to undo", v.strokes.isEmpty && !v.canUndo, "\(v.strokes.count)")
    v.pen = QCPen()

    // the pen's marks by the mouse (events handed straight to the view; the pen's settings are the viewer's)
    func viewPoint(_ px: CGFloat, _ py: CGFloat) -> NSPoint {
        guard let c = v.overlay?.canvas else { return .zero }
        let o = c.offset
        return c.convert(NSPoint(x: o.x + px * c.scale, y: o.y + py * c.scale), to: nil)
    }
    func mouse(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    func drag(_ path: [(CGFloat, CGFloat)]) {
        guard let c = v.overlay?.canvas, let first = path.first else { return }
        c.mouseDown(with: mouse(.leftMouseDown, viewPoint(first.0, first.1)))
        for q in path.dropFirst() { c.mouseDragged(with: mouse(.leftMouseDragged, viewPoint(q.0, q.1))) }
        c.mouseUp(with: mouse(.leftMouseUp, viewPoint(path.last!.0, path.last!.1)))
    }
    func nearPt(_ a: CGPoint, _ b: CGPoint) -> Bool { abs(a.x - b.x) < 0.6 && abs(a.y - b.y) < 0.6 }
    v.pen = QCPen(tool: .box, ink: .blue, thickness: .thick)
    drag([(80, 60), (200, 150), (320, 240)])
    check("viewer: a box dragged out is two corners, in the picture's pixels, in the pen's colour and thickness",
          v.strokeCount == 1 && v.strokes[0].tool == .box && v.strokes[0].ink == .blue && v.strokes[0].thickness == .thick
          && v.strokes[0].points.count == 2 && nearPt(v.strokes[0].points[0], CGPoint(x: 80, y: 60)) && nearPt(v.strokes[0].points[1], CGPoint(x: 320, y: 240)),
          "\(v.strokes)")
    v.pen = QCPen(tool: .highlighter, ink: .yellow, thickness: .thin)
    drag([(10, 10), (60, 12), (120, 10)])
    v.pen = QCPen(tool: .arrow, ink: .green, thickness: .medium)
    drag([(40, 200), (300, 100)])
    v.pen = QCPen(tool: .pen, ink: .orange, thickness: .medium)
    drag([(10, 280), (30, 285), (50, 280), (90, 290)])
    check("viewer: a highlighter and a pen stroke keep every point, an arrow its two ends, each with its own settings",
          v.strokeCount == 4 && v.strokes[1].tool == .highlighter && v.strokes[1].points.count == 3 && v.strokes[1].ink == .yellow && v.strokes[1].thickness == .thin
          && v.strokes[2].tool == .arrow && v.strokes[2].points.count == 2 && v.strokes[2].ink == .green
          && v.strokes[3].tool == .pen && v.strokes[3].points.count == 4 && v.strokes[3].ink == .orange, "\(v.strokes)")
    v.pen = QCPen(tool: .box, ink: .red, thickness: .medium)
    drag([(100, 100)])
    check("viewer: a box clicked with no drag is no mark", v.strokeCount == 4)
    v.pen = QCPen(tool: .pen, ink: .red, thickness: .medium)
    drag([(500, 400), (600, 500)])
    check("viewer: a stroke past the picture's edge is held to it", v.strokeCount == 5 && v.strokes[4].points.allSatisfy { $0.x <= 400 && $0.y <= 300 }, "\(v.strokes.last as Any)")
    // …and flushed into the picture as drawn
    let flushed = v.flush()
    check("viewer: the marks drawn by the mouse flatten into the attachment, each as its kind",
          flushed == .replaced && handed.last.map { img in
              near(pixel(img, 200, 60), (0x3B, 0x82, 0xF6)) && near(pixel(img, 80, 150), (0x3B, 0x82, 0xF6)) && near(pixel(img, 200, 150), grey)
          } == true, "\(flushed as Any) \(handed.last.flatMap { pixel($0, 200, 60) } as Any)")
    handed.removeAll()
    v.undo()
    check("viewer: after a flush the marks are in the picture, so there is nothing to undo", v.strokeCount == 0 && v.pencil)
    v.resetAll()
    check("viewer: with no mark, closing hands nothing on (nothing changes)", { v.close(); return handed.isEmpty && v.overlay == nil && v.current == nil }())

    // closing with a stroke hands the flattened picture on; Esc closes
    autoreleasepool { v.show(p1, edit: take) }
    v.strokes = [QCStroke(points: [CGPoint(x: 10, y: 150), CGPoint(x: 390, y: 150)])]
    check("viewer: Esc closes the lightbox", press(key("\u{1b}", 53, [])) && v.overlay == nil && !v.isOpen)
    check("viewer: …and the keyboard goes back to the panel's field", !(panel.firstResponder is QCViewerOverlay))
    check("viewer: …at once: the picture is flattened off the main thread and lands a moment later", handed.isEmpty)
    spinUntil(10) { handed.count == 1 }
    check("viewer: …and the picture drawn on was handed on, keeping its id and order",
          handed.count == 1 && handed[0].id == p1.id && handed[0].order == 3 && near(handed[0].pixels == p1.pixels ? pixel(handed[0], 200, 150) : nil, clay))

    // another thumbnail pressed: the same lightbox, the first one's strokes handed on; a sent picture has no pencil
    autoreleasepool { v.show(p1, edit: take) }
    let first = v.overlay
    first?.frame = NSRect(origin: .zero, size: panelSize)
    v.togglePencil()
    v.strokes = [line]
    autoreleasepool { v.show(p2) }
    check("viewer: another thumbnail swaps the picture in the same lightbox", v.overlay === first && v.current === p2)
    spinUntil(10) { handed.count == 2 }
    check("viewer: …and the strokes on the first were kept first", handed.count == 2 && handed[1].id == p1.id)
    check("viewer: a sent picture is view and zoom only: no pencil, no strokes", !v.editable && !v.pencil && v.strokeCount == 0)
    v.togglePencil(); v.toggleSettings(); v.strokes = []; v.undo(); v.resetAll()
    check("viewer: …the pencil does nothing there", !v.pencil && !v.settingsOpen)
    check("viewer: …and the capsule has no drawing group (no pencil, no undo, no Reset all): the zoom group, a divider and Copy, centred (175 pt)",
          QCViewerBar.items(editable: v.editable, pencil: v.pencil) == QCViewerBar.zoom + [.divider, .copy]
          && v.overlay.map { $0.capsule.frame.width == 175 && abs($0.capsule.frame.midX - $0.bounds.midX) <= 1 } == true)
    v.overlay?.frame = NSRect(origin: .zero, size: host.bounds.size)
    if let o = v.overlay {
        check("viewer: a large picture (1568 px: 784 pt) opens fitted at 100 %, never past it: the panel follows it, the surface under the strip is just the picture",
              v.fitting && v.percent == 100 && o.canvas.frame.size == CGSize(width: 784, height: 490) && o.canvas.frame.minY == 44 && !o.canvas.pannable, "\(v.percent) \(o.canvas.frame)")
        // a picture larger than the most the panel may be is fitted to that: 85 % of the screen, less the strip
        let roomy = QCQuiet.screen
        QCQuiet.screen = NSRect(x: panel.frame.midX - 300, y: panel.frame.midY - 250, width: 600, height: 500)          // the cap: 510 × 425
        v.fit()
        let fitW = QCZoom.fit(pixels: p2.pixels, viewport: CGSize(width: 510, height: 381), backing: v.backing)
        check("viewer (cap): on a small screen Fit is what fits the most the panel may be (510 × 381 of picture): the panel at the cap's width, the picture whole in its surface",
              v.fitting && abs(v.percent - fitW) < 0.001 && panel.frame.width == 510 && !o.canvas.pannable && QCQuiet.screen.contains(panel.frame), "\(v.percent) \(fitW) \(panel.frame)")
        QCQuiet.screen = roomy
        v.fit()
    }
    check("viewer: ⌘W closes it", press(key("w", 13, .command)) && v.overlay == nil)
    check("viewer: …and a sent picture's close hands nothing on", handed.count == 2)

    // a press in the clear strip drags the window and never closes it; a press on the picture, the ✕ or the capsule is theirs
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        o.frame = NSRect(origin: .zero, size: panelSize)
        func hit(_ p: NSPoint) -> NSView? { o.hitTest(o.convert(p, to: o.superview)) }
        check("viewer (strip): the clear strip is the lightbox itself to a press; the surface (the picture), the ✕ and the capsule are their own",
              hit(NSPoint(x: 30, y: 22)) === o && hit(NSPoint(x: 100, y: 8)) === o && hit(NSPoint(x: o.canvas.frame.midX, y: o.canvas.frame.midY)) === o.canvas
              && hit(NSPoint(x: o.capsule.frame.midX, y: o.capsule.frame.midY)).map { $0 !== o } == true
              && hit(NSPoint(x: o.closeKey.frame.midX, y: o.closeKey.frame.midY)).map { $0 !== o } == true)
        // every edge and corner is the window's to resize from: nothing of the lightbox takes a press in a resize zone (the top
        // edge under the strip, the sides, the bottom, the four corners), while the ✕ beside the top right corner is still its own
        let ow = o.bounds.width, oh = o.bounds.height
        let zonePoints = [NSPoint(x: ow / 2, y: 2), NSPoint(x: ow / 2, y: oh - 2), NSPoint(x: 2, y: oh / 2), NSPoint(x: ow - 2, y: oh / 2), NSPoint(x: 6, y: 6), NSPoint(x: ow - 6, y: 6),
                          NSPoint(x: 6, y: oh - 6), NSPoint(x: ow - 6, y: oh - 6), NSPoint(x: 2, y: 30), NSPoint(x: ow - 2, y: 30), NSPoint(x: 12, y: 3), NSPoint(x: ow - 12, y: 3)]
        check("viewer (resize): a press at every edge and corner (top under the strip, bottom, both sides, all four corners) hits nothing of the lightbox: the window's own resize zones are free",
              zonePoints.allSatisfy { hit($0) == nil }, "\(zonePoints.map { p in hit(p).map { String(describing: type(of: $0)) } ?? "nil" })")
        check("viewer (resize): …the ✕ beside the top right corner and the capsule keep their presses, and a press just inside the zones is the lightbox's",
              hit(NSPoint(x: o.closeKey.frame.maxX - 2, y: o.closeKey.frame.minY + 2)).map { $0 !== o } == true && hit(NSPoint(x: o.closeKey.frame.midX, y: o.closeKey.frame.midY)) != nil
              && hit(NSPoint(x: 100, y: 8)) === o && hit(NSPoint(x: 8, y: oh / 2)) === o.canvas && hit(NSPoint(x: ow / 2, y: oh - 8)) === o.canvas)
        // the drag is the window's own (a real press is needed to start one: a check hands it its own)
        let drag = QCViewerOverlay.drag
        var dragged = 0
        QCViewerOverlay.drag = { _, _ in dragged += 1 }
        o.canvas.mouseDown(with: mouse(.leftMouseDown, o.canvas.convert(NSPoint(x: 100, y: 75), to: nil)))
        check("viewer: a press on the picture (pencil off, the picture all in view) leaves it open, and moves the window as a ⌘-drag does (nothing to pan, nothing to draw)",
              v.overlay === o && v.strokeCount == 0 && dragged == 1, "\(dragged)")
        o.canvas.mouseUp(with: mouse(.leftMouseUp, o.canvas.convert(NSPoint(x: 100, y: 75), to: nil)))
        dragged = 0
        o.mouseDown(with: mouse(.leftMouseDown, o.convert(NSPoint(x: 30, y: 22), to: nil)))
        o.mouseDown(with: mouse(.leftMouseDown, o.convert(NSPoint(x: o.capsule.frame.minX - 8, y: 30), to: nil)))
        check("viewer (strip): a press in the strip off the capsule and the ✕ drags the window, and leaves the lightbox open (not a close)", dragged == 2 && v.overlay === o, "\(dragged)")
        // …but not in a resize zone: the top edge's 6 pt and the corners' squares start no drag of the window (they resize it)
        o.mouseDown(with: mouse(.leftMouseDown, o.convert(NSPoint(x: ow / 2, y: 2), to: nil)))
        o.mouseDown(with: mouse(.leftMouseDown, o.convert(NSPoint(x: 8, y: 8), to: nil)))
        o.mouseDown(with: mouse(.leftMouseDown, o.convert(NSPoint(x: ow - 10, y: 4), to: nil)))
        check("viewer (resize): a press in the strip's top edge or at its corners starts no window drag (it is the resize's)", dragged == 2 && v.overlay === o, "\(dragged)")
        o.mouseDown(with: mouse(.leftMouseDown, o.convert(NSPoint(x: o.capsule.frame.midX, y: o.capsule.frame.midY), to: nil)))
        o.mouseDown(with: mouse(.leftMouseDown, o.convert(NSPoint(x: 100, y: 100), to: nil)))
        check("viewer (strip): …a press that lands on the overlay on the capsule's or the surface's place starts no drag", dragged == 2 && v.overlay === o, "\(dragged)")
        v.togglePencil()
        o.mouseDown(with: mouse(.leftMouseDown, o.convert(NSPoint(x: o.capsule.frame.maxX + 10, y: 22), to: nil)))
        check("viewer (strip): …drawing too: a press in the strip neither closes nor draws", v.overlay === o && v.pencil && v.strokeCount == 0 && dragged == 3)
        v.togglePencil()
        QCViewerOverlay.drag = drag
        // with marks (pencil off) closing keeps them: they go into the picture, which takes the attachment's place
        v.strokes = [QCStroke(points: [CGPoint(x: 10, y: 150), CGPoint(x: 390, y: 150)])]
        let before = handed.count
        v.close()
        check("viewer: closed with marks (pencil off)", v.overlay == nil && o.superview == nil)
        spinUntil(10) { handed.count == before + 1 }
        check("viewer: …the marks are kept: drawn into the picture, which takes the attachment's place",
              handed.count == before + 1 && handed.last?.id == p1.id && near(pixel(handed[handed.count - 1], 200, 150), clay), "\(handed.count) \(before)")
    } else { check("viewer: the lightbox opens again (strip presses)", false) }

    // the pen's settings: the card beside the column; the last tool, colour and thickness are kept for the run, in memory only
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        o.frame = NSRect(origin: .zero, size: panelSize)
        v.toggleSettings()
        check("viewer: the settings card opens only while drawing", !v.settingsOpen && o.card.isHidden)
        v.togglePencil(); v.toggleSettings()
        let dotAt = o.capsule.frame.minX + (QCViewerBar.offset(of: .colour, in: QCViewerBar.items(editable: true, pencil: true)) ?? 0) + QCViewerBar.key / 2
        check("viewer (card): …then it is out: it drops DOWN from the colour dot, 4 pt under the strip, centred on the dot, over the picture, in the panel; never up in the strip",
              v.settingsOpen && !o.card.isHidden && o.card.frame.minY == QCViewerLayout.strip + QCViewerLayout.cardGap && o.card.frame.minY >= o.capsule.frame.maxY
              && o.card.frame.intersects(o.canvas.frame) && abs(o.card.frame.midX - dotAt) <= 0.5
              && NSRect(origin: .zero, size: panelSize).contains(o.card.frame) && o.card.frame.size == QCPenCard.size, "\(o.card.frame) \(o.capsule.frame)")
        check("viewer: …the capsule and the picture's surface did not move for it", o.canvas.frame == QCViewerLayout.place(in: panelSize, editable: true, pencil: true).surface
              && o.capsule.frame == QCViewerLayout.place(in: panelSize, editable: true, pencil: true).capsule)
        v.pen.thickness = .medium
        if let rep = o.card.bitmapImageRepForCachingDisplay(in: o.card.bounds) {
            spin(0.3)
            o.card.cacheDisplay(in: o.card.bounds, to: rep)
            let k = CGFloat(rep.pixelsWide) / o.card.bounds.width
            func rgb(_ p: CGPoint) -> (r: Int, g: Int, b: Int)? {
                guard let c = rep.colorAt(x: Int((p.x * k).rounded()), y: Int((p.y * k).rounded()))?.usingColorSpace(.sRGB) else { return nil }
                return (Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
            }
            func accentIn(_ r: CGRect) -> Int {
                var n = 0
                for x in Int((r.minX * k).rounded())..<Int((r.maxX * k).rounded()) {
                    for y in Int((r.minY * k).rounded())..<Int((r.maxY * k).rounded()) {
                        if let c = rgb(CGPoint(x: CGFloat(x) / k, y: CGFloat(y) / k)), c.r > 170, c.g > 80, c.g < 150, c.b < 120 { n += 1 }
                    }
                }
                return n
            }
            let onCell = QCPenCard.frame(of: .thickness(.medium)), offCell = QCPenCard.frame(of: .thickness(.thin))
            let on = rgb(CGPoint(x: onCell.minX + 3, y: onCell.midY)), off = rgb(CGPoint(x: offCell.minX + 3, y: offCell.midY))
            check("viewer (look): the card's chosen thickness has the neutral highlight (lighter than the others, colourless) and an accent bar; the others a white bar",
                  on != nil && off != nil && on.map { $0.r - (off?.r ?? 0) >= 4 && abs($0.r - $0.g) <= 3 && abs($0.g - $0.b) <= 3 } == true
                  && accentIn(onCell) >= 8 && accentIn(offCell) == 0 && accentIn(QCPenCard.frame(of: .thickness(.thick))) == 0,
                  "\(String(describing: on)) \(String(describing: off)) accent \(accentIn(onCell)) \(accentIn(offCell))")
        } else { check("viewer (look): the card can be drawn to look at", false) }
        v.pen.tool = .arrow; v.pen.ink = .blue; v.pen.thickness = .thick
        check("viewer: the choices are the viewer's pen", v.pen == QCPen(tool: .arrow, ink: .blue, thickness: .thick))
        let c = o.canvas
        c.mouseDown(with: mouse(.leftMouseDown, c.convert(NSPoint(x: 20, y: 20), to: nil)))
        check("viewer: starting a mark puts the card away", !v.settingsOpen && o.card.isHidden)
        c.mouseUp(with: mouse(.leftMouseUp, c.convert(NSPoint(x: 20, y: 20), to: nil)))
        v.toggleSettings()
        v.togglePencil()
        check("viewer: …and so does leaving the pencil", !v.settingsOpen && o.card.isHidden)
    }
    v.close()
    autoreleasepool { v.show(p2) }
    check("viewer: the pen's settings are kept in memory between opens (even on a picture that can't be drawn on)", v.pen == QCPen(tool: .arrow, ink: .blue, thickness: .thick))
    v.close()
    autoreleasepool { v.show(p1, edit: take) }
    v.togglePencil()
    drag([(10, 10), (80, 90)])
    check("viewer: …and the next mark is drawn with them", v.strokeCount == 1 && v.strokes[0] == QCStroke(points: v.strokes[0].points, tool: .arrow, ink: .blue, thickness: .thick))
    v.pen = QCPen()
    v.close(keepStrokes: false)
    // two claims, each naming what broke it (a CI run failed them as one, with nothing to go by): key and class names only
    let defaultsAfter = UserDefaults.standard.dictionaryRepresentation() as NSDictionary
    let changedKeys = Set((defaultsBefore.allKeys + defaultsAfter.allKeys).compactMap { $0 as? String })
        .filter { !((defaultsBefore[$0] as? NSObject)?.isEqual(defaultsAfter[$0]) ?? false) }.sorted()
    // Metal registers switches of its own the first time a process draws with it. They live in memory only (the
    // registration domain), so they aren't a write; a METAL_ key that comes from anywhere else is still named.
    let registered = UserDefaults.standard.volatileDomain(forName: UserDefaults.registrationDomain)
    let writtenKeys = changedKeys.filter { key in
        guard key.hasPrefix("METAL_"), defaultsBefore[key] == nil, let own = registered[key] as? NSObject else { return true }
        let domains = [Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName, UserDefaults.globalDomain]
        return !own.isEqual(defaultsAfter[key]) || domains.contains { UserDefaults.standard.persistentDomain(forName: $0)?[key] != nil }
    }
    check("viewer: nothing of it was written (the user defaults are as they were)", writtenKeys.isEmpty, "changed: \(writtenKeys)")
    check("viewer: …and no window was made", madeByViewer().isEmpty, "made \(madeByViewer())")

    // the keyboard stays with the lightbox: nothing behind the dim gets it (in the chat, where ⌘F and the rest are live)
    m.newChat(); m.turns = [oneTurn()]; spin(0.5)
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        check("viewer: the lightbox has the keyboard", panel.firstResponder === o)
        chat.open(); spin(0.4)
        check("viewer: the shortcut again (the panel opened while it is up) leaves the keyboard with it", v.overlay === o && panel.firstResponder === o)
        m.focus(.input); spin(0.4)
        check("viewer: a request for the field (a model choice, a new chat's field) does not move the keyboard", panel.firstResponder === o)
        _ = panel.makeFirstResponder(nil)
        check("viewer: …nor does anything that asks for the field itself; it is the lightbox's", panel.firstResponder === o)
        panel.quietKey = true                 // the panel is the key window for the keys below
        let turnsBefore = m.turns.count
        let behind = [key("f", 3, .command), key("j", 38, .command), key("[", 33, .command), key("d", 2, .command), key("n", 45, .command),
                      key("1", 18, .command), key("g", 5, .command), key("c", 8, [.command, .shift])].compactMap { $0 }
        check("viewer: ⌘F ⌘J ⌘[ ⌘D ⌘N ⌘1 ⌘G ⇧⌘C are not for what is behind the dim", behind.count == 8 && behind.allSatisfy { !panel.performKeyEquivalent(with: $0) }
              && !m.find.isOpen && m.turns.count == turnsBefore && panel.firstResponder === o && v.overlay === o)
        let thinkingBefore = "\(m.thinking)", choiceBefore = "\(m.choice)", frameBefore = panel.frame
        for e in [key("\u{F72C}", 116, [.function]), key("\u{F72D}", 121, [.function]), key("\u{F72C}", 116, [.function, .shift]), key("\u{F703}", 124, [.function]),
                  key("1", 18, .control), key("2", 19, .control)].compactMap({ $0 }) { panel.sendEvent(e) }
        spin(0.2)
        check("viewer: fn↑ fn↓ ⇧fn↑ fn→ and ⌃1 ⌃2 do nothing while it is up (no step, no move)",
              "\(m.thinking)" == thinkingBefore && "\(m.choice)" == choiceBefore && panel.frame == frameBefore && v.overlay === o && panel.firstResponder === o)
        chat.move(to: QCSpot(across: .centre, down: .top))
        check("viewer: …nor the move itself", panel.frame == frameBefore)
        panel.quietKey = false
        check("viewer: Return closes it, as on ✕ (and the keyboard goes back to the field)", { o.keyDown(with: key("\r", 36, [])!); return v.overlay == nil && !(panel.firstResponder is QCViewerOverlay) }())
        panel.quietKey = true
        check("viewer: (with it gone ⌘F is live again)", press(key("f", 3, .command)) && m.find.isOpen)
        m.find.close()
        panel.quietKey = false
    } else { check("viewer: the lightbox opens in the chat", false) }
    // the keyboard in one of the lightbox's own views (a toolbar button): closing gives it back to the field
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        let button = ViewerKeyView(frame: .zero)
        o.capsule.addSubview(button)
        check("viewer: a view inside the lightbox can hold the keyboard", panel.makeFirstResponder(button) && panel.firstResponder === button)
        v.close()
        check("viewer: …and closing then gives the keyboard to the field", !(panel.firstResponder is ViewerKeyView) && panel.firstResponder is QCTextView, "\(String(describing: panel.firstResponder))")
    }
    autoreleasepool { v.show(p1, edit: take) }
    chat.hide()
    check("viewer: hiding the panel closes the lightbox", v.overlay == nil && !v.isOpen)
    chat.open(); spin(0.4)
    check("viewer: …and opened again the keyboard is in the field, not in a lightbox", !(panel.firstResponder is QCViewerOverlay) && panel.firstResponder is QCTextView, "\(String(describing: panel.firstResponder))")
    autoreleasepool { v.show(p1, edit: take) }
    v.overlay?.cancelOperation(nil)
    check("viewer: cancelOperation closes it", v.overlay == nil)
    autoreleasepool { v.show(p1, edit: take) }
    v.overlay?.keyDown(with: key("a", 0, [])!)
    check("viewer: a letter typed is swallowed (it stays open, nothing reaches the field)", v.overlay != nil && m.field.isEmpty)
    // the content changing under it (a note shows over the field) leaves it on top: a press anywhere is still its
    if let o = v.overlay {
        m.imageNote = "A note over the field"; spin(0.3)
        let mid = NSPoint(x: host.bounds.midX, y: 30)
        check("viewer: content that changes behind it stays below the lightbox",
              o.superview === slot && QCDragView.hit(at: mid, in: panel).map { $0 === o || $0.isDescendant(of: o) } == true,
              "\(String(describing: QCDragView.hit(at: mid, in: panel)))")
        m.imageNote = nil
    }
    // the bar turned into the chat behind it, and a turn more (the answers' text views, platform views SwiftUI adds after
    // the slot was made): a press anywhere in the panel is still the lightbox's
    v.close(); m.newChat(); spinQuiet(panel)
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        let wasBar = !m.isWindow
        m.turns = [oneTurn()]; spinQuiet(panel)
        m.turns.append(oneTurn()); spinQuiet(panel)
        let b = host.bounds
        let points = [NSPoint(x: 30, y: 30), NSPoint(x: b.maxX - 30, y: 30), NSPoint(x: 30, y: b.maxY - 30), NSPoint(x: b.maxX - 30, y: b.maxY - 30),
                      NSPoint(x: b.midX, y: b.midY), NSPoint(x: b.midX, y: 30), NSPoint(x: 30, y: b.midY)]
        let hits = points.map { QCDragView.hit(at: $0, in: panel) }
        check("viewer: the bar turned into the chat and a turn added behind it, a press anywhere is still the lightbox's",
              wasBar && m.isWindow && m.turns.count == 2 && v.overlay === o && o.superview === slot && QCViewerOverlay.slot(in: panel) === slot
              && hits.allSatisfy { h in h.map { $0 === o || $0.isDescendant(of: o) } == true },
              "\(wasBar) \(m.isWindow) \(hits.map { $0.map { String(describing: type(of: $0)) } ?? "nil" })")
        check("viewer: …and it still covers the panel's whole content", o.frame.size == host.bounds.size, "\(o.frame) \(host.bounds)")
    }
    m.newChat(keepField: true)
    check("viewer: a new chat that keeps the field closes the lightbox too", v.overlay == nil)
    m.newChat(); spin(0.4)

    // a message sent while the viewer has strokes open: they go into the picture first (send() calls the viewer's flush)
    m.newChat(); m.field = ""
    m.images = [a, b, c]
    let target = m.target
    m.target = nil                       // send() stops after the flush: nothing is asked of any `claude`
    let recv: (QCImage?) -> QCEditResult = { m.receiveDrawing(b.id, $0) }
    autoreleasepool { v.show(b, edit: recv) }
    v.togglePencil()
    v.strokes = [QCStroke(points: [CGPoint(x: 20, y: 50), CGPoint(x: 180, y: 50)])]
    m.field = "look at this"
    m.send()
    check("viewer: a send with strokes open flattens them into the picture first, in its place",
          m.images.map(\.id) == [a.id, b.id, c.id] && m.images[1] !== b && m.images[1].order == 1 && m.images[0] === a && m.images[2] === c
          && near(pixel(m.images[1], 100, 50), clay), "\(m.images.map(\.id))")
    check("viewer: …and the lightbox goes on with the drawn picture, no stroke left, the pencil still on",
          v.current === m.images[1] && v.strokeCount == 0 && v.editable && v.pencil)
    v.strokes = [QCStroke(points: [CGPoint(x: 20, y: 80), CGPoint(x: 180, y: 80)])]
    m.send()
    check("viewer: strokes drawn after that are flattened on top of the first ones",
          near(pixel(m.images[1], 100, 50), clay) && near(pixel(m.images[1], 100, 80), clay))
    m.send()
    check("viewer: a send with no strokes open changes nothing", m.images.count == 3 && m.images[1] === v.current)
    // the picture has been sent (gone from the field): what is drawn on it after that has nowhere to go
    m.images = [a, c]
    v.strokes = [QCStroke(points: [CGPoint(x: 5, y: 5), CGPoint(x: 90, y: 5)])]
    m.send()
    check("viewer: a picture that is no longer attached ends the pencil, and no picture is put back",
          !v.editable && !v.pencil && v.strokeCount == 0 && m.images.map(\.id) == [a.id, c.id])
    v.close()

    // the same thumbnail pressed again while it has strokes: the window and its strokes stay (its picture is the older one)
    m.newChat(); m.images = [a, b, c]; m.field = ""
    autoreleasepool { v.show(b, edit: recv) }
    let opened = v.overlay
    v.strokes = [QCStroke(points: [CGPoint(x: 20, y: 50), CGPoint(x: 180, y: 50)])]
    autoreleasepool { v.show(b, edit: recv) }
    check("viewer: the same thumbnail again keeps the lightbox, its picture and its strokes", v.overlay === opened && v.current === b && v.strokeCount == 1)
    m.field = "x"; m.send()
    let drawnB = m.images[1]
    check("viewer: …a send then flattens them into the picture in place", drawnB !== b && near(pixel(drawnB, 100, 50), clay))
    autoreleasepool { v.show(b, edit: recv) }          // the tile still holds the picture it was made from
    check("viewer: …and that thumbnail again opens the drawn picture, not the older one, and the strokes are not lost",
          v.overlay === opened && v.current === drawnB && m.images[1] === drawnB && v.editable)
    v.strokes = [QCStroke(points: [CGPoint(x: 20, y: 80), CGPoint(x: 180, y: 80)])]
    v.close()
    autoreleasepool { v.show(b, edit: recv) }          // pressed again at once, while the close's flattening may still run
    check("viewer: pressed again just after a close, it opens the picture with those strokes in it",
          v.current.map { near(pixel($0, 100, 50), clay) && near(pixel($0, 100, 80), clay) } == true && m.images[1] === v.current)
    v.close(); spinUntil(10) { v.overlay == nil }

    // a picture that leaves the field: ✕, a send (detach is send()'s line after it takes the pictures), a new chat
    m.newChat(); m.images = [a, b, c]
    autoreleasepool { v.show(b, edit: recv) }
    v.togglePencil()
    v.strokes = [line]
    m.removeImage(b.id)
    check("viewer: ✕ on the picture open here ends its pencil and drops the strokes; it stays open to look at",
          v.overlay != nil && !v.editable && !v.pencil && v.strokeCount == 0 && m.images.map(\.id) == [a.id, c.id])
    v.close(); spinUntil(10) { v.overlay == nil }
    m.images = [a, b, c]
    autoreleasepool { v.show(b, edit: recv) }
    v.togglePencil(); v.strokes = [line]
    v.detach(ids: [a.id, c.id])
    check("viewer: pictures sent that are not the one open leave it alone", v.editable && v.pencil && v.strokeCount == 1)
    v.detach(ids: [b.id])
    check("viewer: a sent picture open here ends its pencil too", !v.editable && !v.pencil && v.strokeCount == 0)
    autoreleasepool { v.show(b) }          // the sent picture's thumbnail in the chat: no way to draw
    check("viewer: …and its thumbnail in the chat keeps it a view only", v.overlay != nil && !v.editable)
    m.newChat()
    check("viewer: a new chat with its field cleared closes the viewer", v.overlay == nil && v.current == nil)

    // no room for the drawing, or a drawing that can't be made: the strokes stay
    m.images = [a, b, c]
    m.imageCap = 1
    autoreleasepool { v.show(b, edit: recv) }
    v.togglePencil(); v.strokes = [line]
    m.barProblem = nil
    m.send()
    check("viewer: no room for the drawing: the strokes stay on the picture, the pencil stays, the old picture is kept, a note says why",
          v.strokeCount == 1 && v.editable && v.pencil && m.images[1] === b && m.imageNote != nil)
    // (with no profile, a send that gets past the flush says so in barProblem: here it stopped at the flush, so nothing was sent)
    check("viewer: …and nothing is sent: send() stopped at the flush", m.barProblem == nil)
    m.imageCap = QCImages.chatCap
    m.send()
    check("viewer: …and with room again the same strokes go in, and the send goes on", v.strokeCount == 0 && m.images[1] !== b && near(pixel(m.images[1], 100, 50), clay)
          && m.barProblem != nil)
    v.close(); spinUntil(10) { v.overlay == nil }
    let broken = QCImage(payload: QuickChatImageData(mediaType: "image/png", data: Data("not a picture".utf8)), thumbnail: NSImage(),
                         pixels: CGSize(width: 50, height: 50))
    m.images = [broken]; m.imageNote = nil
    autoreleasepool { v.show(broken, edit: { m.receiveDrawing(broken.id, $0) }) }
    v.togglePencil(); v.strokes = [line]
    m.barProblem = nil
    m.send()
    check("viewer: strokes that can't be flattened stay, with a quiet note, and the picture is kept; nothing is sent",
          v.strokeCount == 1 && v.editable && m.images.first === broken && m.imageNote != nil && m.barProblem == nil)
    v.close(); spinUntil(10) { v.overlay == nil }

    // ⌘W and ⌘Z by the key's place on a Cyrillic layout; a key not meant for this window is left alone
    m.newChat(); m.images = [a, b, c]
    autoreleasepool { v.show(b, edit: recv) }
    v.strokes = [line]
    check("viewer: ⌘Z on a Cyrillic layout (я on the Z key) takes the last stroke back", press(key("я", 6, .command)) && v.strokeCount == 0)
    check("viewer: ⌘W on a Cyrillic layout (ц on the W key) closes the lightbox", press(key("ц", 13, .command)) && v.overlay == nil)
    autoreleasepool { v.show(b, edit: recv) }
    check("viewer: ⌘+ ⌘− ⌘0 keep their characters", press(key("=", 24, .command)) && v.percent == 150 && press(key("-", 27, .command)) && press(key("0", 29, .command)) && v.fitting)
    v.close(); spinUntil(10) { v.overlay == nil }

    // a picture with no alpha channel stays without one when it is drawn on
    if let ctx = CGContext(data: nil, width: 60, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
        ctx.setFillColor(CGColor(gray: 0.9, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 60, height: 40))
        if let cg = ctx.makeImage(), case .success(let opaque) = QCImages.make(base: cg, side: 60), let before = QCImageEdit.decode(opaque),
           let after = QCImageEdit.flatten(opaque, strokes: [QCStroke(points: [CGPoint(x: 5, y: 5), CGPoint(x: 50, y: 30)])]).flatMap(QCImageEdit.decode) {
            let none: Set<CGImageAlphaInfo> = [.none, .noneSkipFirst, .noneSkipLast]
            check("viewer: a picture with no alpha channel is drawn on without gaining one", !none.contains(before.alphaInfo) || none.contains(after.alphaInfo),
                  "\(before.alphaInfo.rawValue) → \(after.alphaInfo.rawValue)")
            let every = QCTool.allCases.allSatisfy { tool in
                QCImageEdit.flatten(opaque, strokes: [QCStroke(points: [CGPoint(x: 5, y: 5), CGPoint(x: 50, y: 30)], tool: tool, ink: .yellow)])
                    .flatMap(QCImageEdit.decode).map { none.contains($0.alphaInfo) } == true
            }
            check("viewer: …whatever the mark (pen, highlighter, box, arrow)", every)
        } else { check("viewer: the opaque fixture is made", false) }
    }
    // ── ⌘-drag moves the whole window from anywhere on the picture ──────────────────────────────────────────────────────────
    // (the window server's own drag, wrapped as the strip's: a check hands it its own, as no pointer can be driven here)
    QCImageViewer.enlargesSmall = false
    v.close(keepStrokes: false)
    m.newChat(); m.images = [a]; m.field = ""; spin(0.3)
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        func cmd(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: p, modifierFlags: [.command], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let c = o.canvas
        func centreW() -> NSPoint { c.convert(NSPoint(x: c.bounds.midX, y: c.bounds.midY), to: nil) }
        let wasDrag = QCViewerOverlay.drag, wasHeld = QCViewerOverlay.commandHeld
        var dragged = 0, target = NSPoint.zero
        QCViewerOverlay.drag = { w, _ in dragged += 1; w.setFrameOrigin(target) }
        v.togglePencil()                              // the pencil on: a press on the picture would draw
        let home = panel.frame
        target = NSPoint(x: home.minX + 120, y: home.minY - 60)
        let start = centreW()
        c.mouseDown(with: cmd(.leftMouseDown, start))
        // (the window server's drag returns when the pointer is let go: no drag or up event of it comes to the picture)
        let moved = panel.frame
        check("viewer (⌘-drag): ⌘ held, a press and drag over the picture with the pencil on moves the window (the same wrapped drag as the strip's) and leaves no stroke",
              dragged == 1 && moved.origin == target && moved.size == home.size && v.strokeCount == 0 && v.strokes.isEmpty && !c.stroking, "\(dragged) \(moved) \(target) \(v.strokeCount)")
        check("viewer (⌘-drag): …the anchor follows the move", QuickChat.shared.lightboxAnchor.map { $0.top == moved.maxY - QCViewerLayout.strip && $0.midX == moved.midX } == true)
        v.togglePencil()
        v.zoomIn()
        check("viewer (⌘-drag): a zoom after it grows the window from where it was left (the same top edge and middle), not from where it was",
              v.percent == 150 && panel.frame.maxY == moved.maxY && abs(panel.frame.midX - moved.midX) <= 0.5 && panel.frame.height > moved.height && panel.frame.maxY != home.maxY,
              "\(panel.frame) \(moved) \(home)")
        v.fit()
        // over a picture larger than its surface (a small screen caps the panel): ⌘-drag moves the window and does not pan it
        let screenWas = QCQuiet.screen
        QCQuiet.screen = NSRect(x: panel.frame.midX - 300, y: panel.frame.midY - 250, width: 600, height: 500)
        v.zoomIn(); v.zoomIn(); v.zoomIn(); v.zoomIn()
        let offBefore = c.offset, frameBefore = panel.frame
        target = NSPoint(x: frameBefore.minX - 15, y: frameBefore.minY + 10)
        let startZ = centreW()
        c.mouseDown(with: cmd(.leftMouseDown, startZ))
        check("viewer (⌘-drag): over a zoomed picture that would otherwise pan, ⌘-drag moves the window and does not pan it, and no closed hand is left",
              c.pannable && c.offset == offBefore && dragged == 2 && panel.frame.origin == target && !c.panning, "\(c.offset) \(offBefore) \(dragged) \(panel.frame) \(target)")
        // the pointer: ⌘ held over the picture is the open hand (with the pencil on, over a zoomed picture too); not held, as before
        v.togglePencil()
        QCViewerOverlay.commandHeld = { true }
        let heldHand = o.cursor(at: NSPoint(x: c.frame.midX, y: c.frame.midY)) === NSCursor.openHand
        QCViewerOverlay.commandHeld = { false }
        let freeRing = o.cursor(at: NSPoint(x: c.frame.midX, y: c.frame.midY)) === o.penCursor
        check("viewer (⌘-drag): ⌘ held over the picture the pointer is the open hand, with the pencil on too; let go, the pen's again", heldHand && freeRing)
        v.togglePencil()
        // the window's resize zones keep their presses with ⌘ held (nothing of the lightbox takes them), and a ⌘-click in one starts no drag
        let zonesBefore = dragged
        QCViewerOverlay.commandHeld = { true }
        o.mouseDown(with: cmd(.leftMouseDown, o.convert(NSPoint(x: o.bounds.midX, y: 2), to: nil)))
        check("viewer (⌘-drag): edges and corners still belong to the window's resize with ⌘ held: nothing of the lightbox is hit there and a ⌘-press in a zone starts no drag",
              o.hitTest(o.convert(NSPoint(x: o.bounds.midX, y: 2), to: o.superview)) == nil && o.hitTest(o.convert(NSPoint(x: o.bounds.maxX - 3, y: o.bounds.maxY - 3), to: o.superview)) == nil && dragged == zonesBefore)
        QCViewerOverlay.commandHeld = wasHeld
        QCViewerOverlay.drag = wasDrag
        QCQuiet.screen = screenWas
        v.close(keepStrokes: false); spin(0.2)
    } else { check("viewer (⌘-drag): the lightbox opens", false) }

    // ── a plain drag, the picture card's top edge and corners, the pinch's log and monitors ─────────────────────────────────────
    // (no pointer can be driven here: the window server's drag and the resize's tracking loop are handed their own stand-ins)
    QCImageViewer.enlargesSmall = false
    v.close(keepStrokes: false)
    m.newChat(); m.images = [a]; m.field = ""; spin(0.3)
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        func ev(_ type: NSEvent.EventType, _ p: NSPoint, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: p, modifierFlags: flags, timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let c = o.canvas
        func centreW() -> NSPoint { c.convert(NSPoint(x: c.bounds.midX, y: c.bounds.midY), to: nil) }
        let wasDrag = QCViewerOverlay.drag, wasTrack = QCViewerOverlay.trackResize
        var dragged = 0
        QCViewerOverlay.drag = { _, _ in dragged += 1 }
        v.fit()
        // C: a plain press on the picture moves the window when nothing else would use it
        check("viewer (plain drag): the picture fitted, pencil off: nothing to pan, nothing to draw", !v.pencil && !c.pannable)
        check("viewer (plain drag): …the pointer over it is the open hand", o.cursor(at: NSPoint(x: c.frame.midX, y: c.frame.midY)) === NSCursor.openHand)
        c.mouseDown(with: ev(.leftMouseDown, centreW()))
        check("viewer (plain drag): …a press and drag on it moves the window (the strip's wrapped drag), leaves it open and draws and pans nothing",
              dragged == 1 && v.overlay === o && v.strokeCount == 0 && !c.stroking && !c.panning, "\(dragged) \(v.strokeCount)")
        // pencil on: the press draws, the window stays
        v.togglePencil()
        c.mouseDown(with: ev(.leftMouseDown, centreW()))
        check("viewer (plain drag): the pencil on, a press on the picture draws: the window is not dragged", dragged == 1 && c.stroking, "\(dragged) \(c.stroking)")
        c.mouseUp(with: ev(.leftMouseUp, centreW()))
        v.strokes = []
        c.mouseDown(with: ev(.leftMouseDown, centreW(), [.command]))
        check("viewer (plain drag): …and with ⌘ held it moves the window as before (⌘-drag always does)", dragged == 2 && !c.stroking, "\(dragged) \(c.stroking)")
        v.togglePencil()
        // a picture larger than its surface (a small screen caps the panel) pans, and does not move the window
        let screenWas = QCQuiet.screen
        QCQuiet.screen = NSRect(x: panel.frame.midX - 320, y: panel.frame.midY - 250, width: 640, height: 500)
        v.zoomIn(); v.zoomIn(); v.zoomIn(); v.zoomIn()
        if c.pannable {
            c.mouseDown(with: ev(.leftMouseDown, centreW()))
            check("viewer (plain drag): zoomed past the window, a press on the picture pans it (no window drag), as before", dragged == 2 && c.panning, "\(dragged) \(c.panning)")
            c.mouseUp(with: ev(.leftMouseUp, centreW()))
        } else { check("viewer (plain drag): the zoomed picture is larger than its surface", false) }
        QCQuiet.screen = screenWas
        v.fit()

        // A: the picture card's visible top edge and top corners resize the window
        let ow = o.bounds.width, strip = QCViewerLayout.strip, band = QCViewerLayout.resizeBand, corner = QCViewerLayout.resizeCorner
        let zones: [(NSPoint, QCViewerLayout.CardZone?)] = [
            (NSPoint(x: ow / 2, y: strip + 2), .top), (NSPoint(x: ow / 2, y: strip + band + 2), nil), (NSPoint(x: ow / 2, y: strip - 2), nil),
            (NSPoint(x: 3, y: strip + 3), .topLeft), (NSPoint(x: ow - 3, y: strip + 3), .topRight), (NSPoint(x: corner - 1, y: strip + corner - 1), .topLeft),
            (NSPoint(x: ow - corner + 1, y: strip + corner - 1), .topRight), (NSPoint(x: corner + 2, y: strip + corner - 1), nil), (NSPoint(x: ow / 2, y: strip + corner + 2), nil),
        ]
        check("viewer (card edge): the zones: the card's top 6 pt, the 14 pt squares at its top corners; none in the strip, none further down",
              zones.allSatisfy { QCViewerLayout.cardZone(at: $0.0, in: o.bounds.size) == $0.1 }, "\(zones.map { String(describing: QCViewerLayout.cardZone(at: $0.0, in: o.bounds.size)) })")
        let topPt = NSPoint(x: ow / 2, y: strip + 2), leftPt = NSPoint(x: 10, y: strip + 3), rightPt = NSPoint(x: ow - 10, y: strip + 3)
        func hit(_ p: NSPoint) -> NSView? { o.hitTest(o.convert(p, to: o.superview)) }
        check("viewer (card edge): a press there is the overlay's (not the picture's, so it never draws or pans); just under the zone it is the picture's",
              hit(topPt) === o && hit(leftPt) === o && hit(rightPt) === o && hit(NSPoint(x: ow / 2, y: strip + band + 8)) === c)
        func tiff(_ cursor: NSCursor?) -> Data? { cursor?.image.tiffRepresentation }
        check("viewer (card edge): the pointer over each is the frame-resize one of its edge or corner (not the hand, the pen's or the arrow)",
              tiff(o.cursor(at: topPt)) == tiff(QCViewerOverlay.resizeCursor(.top)) && tiff(o.cursor(at: leftPt)) == tiff(QCViewerOverlay.resizeCursor(.topLeft))
              && tiff(o.cursor(at: rightPt)) == tiff(QCViewerOverlay.resizeCursor(.topRight)) && o.cursor(at: topPt) !== NSCursor.openHand && o.cursor(at: topPt) !== NSCursor.arrow)
        var tracked: [QCViewerLayout.CardZone] = []
        QCViewerOverlay.trackResize = { _, _, z in tracked.append(z) }
        let draggedBefore = dragged
        o.mouseDown(with: ev(.leftMouseDown, o.convert(topPt, to: nil)))
        o.mouseDown(with: ev(.leftMouseDown, o.convert(leftPt, to: nil)))
        o.mouseDown(with: ev(.leftMouseDown, o.convert(rightPt, to: nil)))
        check("viewer (card edge): a press on them starts the resize (top, top left, top right), not a window drag, and leaves the lightbox open",
              tracked == [.top, .topLeft, .topRight] && dragged == draggedBefore && v.overlay === o, "\(tracked) \(dragged)")
        QCViewerOverlay.trackResize = wasTrack
        // the steps: the bottom stays, the top follows the pointer (up = taller), a top corner takes the width and keeps the far side
        let f0 = panel.frame
        let held = o.resizeBegin()
        let s0 = held?.frame ?? .zero
        check("viewer (card edge): a drag is the panel's own resize while it lasts (the lightbox does not size it); the panel is handed back to the drag", held === panel && s0 == f0 && !panel.isIdle)
        o.resizeApply(.top, on: panel, from: s0, dx: 17, dy: 30)
        let ft = panel.frame
        check("viewer (card edge): the top edge dragged up 30 pt: 30 pt taller, the bottom and both sides where they were (the pointer's sideways does nothing)",
              ft.minY == f0.minY && ft.width == f0.width && ft.minX == f0.minX && abs(ft.height - (f0.height + 30)) < 0.01, "\(ft) \(f0)")
        o.resizeApply(.topLeft, on: panel, from: s0, dx: -30, dy: 0)
        let fl = panel.frame
        check("viewer (card edge): the top left corner dragged 30 pt left: 30 pt wider with the right edge where it was, the height the same",
              fl.maxX == f0.maxX && fl.minY == f0.minY && abs(fl.width - (f0.width + 30)) < 0.01 && fl.height == f0.height, "\(fl) \(f0)")
        o.resizeApply(.topRight, on: panel, from: s0, dx: 30, dy: 20)
        let fr = panel.frame
        check("viewer (card edge): the top right corner dragged 30 pt right and 20 up: wider and taller, the left edge and the bottom where they were",
              fr.minX == f0.minX && fr.minY == f0.minY && abs(fr.width - (f0.width + 30)) < 0.01 && abs(fr.height - (f0.height + 20)) < 0.01, "\(fr) \(f0)")
        o.resizeApply(.topLeft, on: panel, from: s0, dx: 400, dy: 0)
        let least = QCViewerLayout.leastWidth(editable: v.editable)
        check("viewer (card edge): dragged far narrower it stops at the least the controls need, the right edge still where it was (the guard's, as the window's own zones)",
              abs(panel.frame.width - least) < 0.01 && panel.frame.maxX == f0.maxX, "\(panel.frame) \(least)")
        o.resizeApply(.topRight, on: panel, from: s0, dx: 0, dy: 5000)
        check("viewer (card edge): …and dragged far taller it stops at the cap (85 % of the screen), the bottom where it was",
              panel.frame.height <= (QCQuiet.screen.height * 0.85).rounded(.up) + 0.5 && panel.frame.minY == f0.minY, "\(panel.frame) \(QCQuiet.screen)")
        // let go on a size that is not the picture's shape: the window-zone resize's end (QuickChat.onResized): the panel hugs the
        // picture from where the drag left it (the top edge and the middle kept, no band), and that is the new anchor
        o.resizeApply(.topRight, on: panel, from: s0, dx: 30, dy: 20)
        let released = panel.frame
        o.resizeEnd(panel)
        spin(0.15)
        check("viewer (card edge): let go, the panel is its own again (idle) and the lightbox is still open", panel.isIdle && v.overlay === o, "\(panel.isIdle)")
        check("viewer (card edge): …and the panel hugs the picture: the top edge and the middle where the drag left them, no band on the height, and none on the width unless the panel is at its least (517: a small picture is centred then); nothing to pan",
              panel.frame.maxY == released.maxY && abs(panel.frame.midX - released.midX) <= 0.5 && abs(o.canvas.display.height - o.canvas.bounds.height) <= 1.5
              && (abs(o.canvas.display.width - o.canvas.bounds.width) <= 1.5 || panel.frame.width <= least + 0.01) && !o.canvas.pannable, "\(panel.frame) \(released) \(o.canvas.display) \(o.canvas.bounds)")
        check("viewer (card edge): …the anchor is where it was left (the top edge under the strip, the middle), so the next zoom grows from there",
              QuickChat.shared.lightboxAnchor.map { $0.top == panel.frame.maxY - QCViewerLayout.strip && abs($0.midX - panel.frame.midX) <= 0.5 } == true,
              "\(String(describing: QuickChat.shared.lightboxAnchor)) \(panel.frame)")
        // the top never goes above the screen's visible frame (under the menu bar): the panel with its top 10 pt under it, dragged up 200
        let here = panel.frame
        panel.setFrameOrigin(NSPoint(x: here.minX, y: QCQuiet.screen.maxY - 10 - here.height))
        if let h2 = o.resizeBegin() {
            let sTop = h2.frame
            o.resizeApply(.top, on: panel, from: sTop, dx: 0, dy: 200)
            check("viewer (card edge): dragged up past the screen's top the panel stops there (not under the menu bar), the bottom where it was",
                  panel.frame.maxY <= QCQuiet.screen.maxY + 0.01 && panel.frame.minY == sTop.minY && panel.frame.height >= sTop.height, "\(panel.frame) \(QCQuiet.screen) \(sTop)")
            o.resizeEnd(h2)
        } else { check("viewer (card edge): a drag begins at the top of the screen", false) }
        // the colour card over the zone keeps its own presses
        v.togglePencil(); v.toggleSettings()
        check("viewer (card edge): under the colour card there is no resize zone (it is the card's)",
              !o.card.isHidden && o.cardZone(at: NSPoint(x: o.card.frame.midX, y: o.card.frame.minY + 2)) == nil)
        v.closeSettings(); v.togglePencil()

        QCViewerOverlay.drag = wasDrag
        v.close(keepStrokes: false); spin(0.2)
    } else { check("viewer (plain drag): the lightbox opens", false) }

    // ── the pointer is the lightbox's alone over the whole panel: the hidden chat's views (their I-beam) set none ──────────────────
    // The hidden chat keeps its tracking areas (the selectable text of a message is a SwiftUI view with an I-beam of its own),
    // so the window's sendEvent is where the lightbox decides: an event of an area that is not its own is not delivered, and the
    // lightbox's pointer is set last after any other event (no pointer can be moved here: events are made and handed to it)
    QCImageViewer.enlargesSmall = false
    v.close(keepStrokes: false)
    m.newChat(); m.images = [a]; m.field = ""; spin(0.3)
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        let applyWas = QCViewerOverlay.applyCursor, ownerWas = QCViewerOverlay.areaOwner
        var last: NSCursor?
        var sets = 0
        QCViewerOverlay.applyCursor = { last = $0; sets += 1 }
        func win(_ p: NSPoint) -> NSPoint { o.convert(p, to: nil) }
        let ow = o.bounds.width, oh = o.bounds.height, strip = QCViewerLayout.strip
        func tiff(_ cursor: NSCursor?) -> Data? { cursor?.image.tiffRepresentation }
        func cursorEvent(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent {
            NSEvent.enterExitEvent(with: type, location: win(p), modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
        }
        // the chat's views that own a tracking area with a cursor-update option (what sets an I-beam over a message's text)
        var chatViews: [NSView] = []
        func walk(_ view: NSView) {
            guard !o.owns(view) else { return }
            if view.trackingAreas.contains(where: { $0.options.contains(.cursorUpdate) }) { chatViews.append(view) }
            view.subviews.forEach(walk)
        }
        if let content = panel.contentView { walk(content) }
        check("viewer (pointer): the hidden chat has views with cursor-updating tracking areas under the lightbox (what the gate is for)", !chatViews.isEmpty, "\(chatViews.count)")
        // a grid of points over the whole panel: for every chat area that covers one, its event is not delivered, and the pointer set
        // is the lightbox's for that point
        var covering = 0, gridDelivered = 0, wrong = 0
        let cols = 9, rows = 7
        for i in 0..<cols { for j in 0..<rows {
            let p = NSPoint(x: (CGFloat(i) + 0.5) * ow / CGFloat(cols), y: (CGFloat(j) + 0.5) * oh / CGFloat(rows))
            for view in chatViews {
                let area = o.convert(view.visibleRect, from: view)
                guard area.contains(p) else { continue }
                covering += 1
                QCViewerOverlay.areaOwner = { _ in view }
                last = nil
                if !o.takesPointer(cursorEvent(.cursorUpdate, p)) { gridDelivered += 1 }
                if last !== o.cursor(at: p) { wrong += 1 }
            }
        } }
        check("viewer (pointer): over a grid of points on the panel, no cursor-update event of the hidden chat's areas is delivered, and the pointer set is the lightbox's for the point",
              gridDelivered == 0 && wrong == 0, "covering \(covering) delivered \(gridDelivered) wrong \(wrong)")
        QCViewerOverlay.areaOwner = { _ in o.canvas }
        check("viewer (pointer): …an event of the lightbox's own area (the canvas, a key) goes on as it is", !o.takesPointer(cursorEvent(.cursorUpdate, NSPoint(x: ow / 2, y: oh / 2))))
        QCViewerOverlay.areaOwner = { _ in nil }
        check("viewer (pointer): …and an event with no area (a plain move) goes on", !o.takesPointer(cursorEvent(.cursorUpdate, NSPoint(x: ow / 2, y: oh / 2))))
        QCViewerOverlay.areaOwner = ownerWas
        // the lightbox sets the pointer last after any move delivered to the window: the picture (pen: its pointer, else the open
        // hand), the clear strip and a key (arrow, hand), the window's edges and corners, the card's top
        func moved(_ p: NSPoint) -> NSCursor? {
            last = nil
            panel.sendEvent(NSEvent.mouseEvent(with: .mouseMoved, location: win(p), modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
            return last
        }
        let mid = NSPoint(x: o.canvas.frame.midX, y: o.canvas.frame.midY)
        let zoomIn = QCViewerBar.offset(of: .zoomIn, in: QCViewerBar.items(editable: v.editable, pencil: v.pencil)) ?? 0
        check("viewer (pointer): a move over the middle of the picture (pencil off) ends with the open hand, over the strip the arrow, over a key the pointing hand",
              moved(mid) === NSCursor.openHand && moved(NSPoint(x: o.capsule.frame.maxX + 4, y: o.capsule.frame.midY)) === NSCursor.arrow
              && moved(NSPoint(x: o.capsule.frame.minX + zoomIn + 4, y: o.capsule.frame.midY)) === NSCursor.pointingHand)
        v.togglePencil()
        check("viewer (pointer): …with the pencil on the pen's pointer over the picture (the whole of it: the middle, near the top and the bottom, near the sides)",
              moved(mid) === o.penCursor && moved(NSPoint(x: ow / 2, y: strip + 30)) === o.penCursor && moved(NSPoint(x: ow / 2, y: oh - 20)) === o.penCursor
              && moved(NSPoint(x: 30, y: oh / 2)) === o.penCursor && moved(NSPoint(x: ow - 30, y: oh / 2)) === o.penCursor)
        v.togglePencil()
        check("viewer (pointer): …the window's edges and corners (left, right, bottom, bottom corners, top corners at the window's) its frame-resize pointers, the card's top the card's",
              tiff(moved(NSPoint(x: 3, y: oh / 2))) == tiff(QCViewerOverlay.windowCursor(.left)) && tiff(moved(NSPoint(x: ow - 3, y: oh / 2))) == tiff(QCViewerOverlay.windowCursor(.right))
              && tiff(moved(NSPoint(x: ow / 2, y: oh - 3))) == tiff(QCViewerOverlay.windowCursor(.bottom)) && tiff(moved(NSPoint(x: 3, y: oh - 3))) == tiff(QCViewerOverlay.windowCursor(.bottomLeft))
              && tiff(moved(NSPoint(x: ow - 3, y: oh - 3))) == tiff(QCViewerOverlay.windowCursor(.bottomRight)) && tiff(moved(NSPoint(x: 3, y: 3))) == tiff(QCViewerOverlay.windowCursor(.topLeft))
              && tiff(moved(NSPoint(x: ow / 2, y: strip + 2))) == tiff(QCViewerOverlay.resizeCursor(.top)))
        let zones: [(NSPoint, QCViewerLayout.WindowZone?)] = [
            (NSPoint(x: 3, y: oh / 2), .left), (NSPoint(x: ow - 3, y: oh / 2), .right), (NSPoint(x: ow / 2, y: 3), .top), (NSPoint(x: ow / 2, y: oh - 3), .bottom),
            (NSPoint(x: 3, y: 3), .topLeft), (NSPoint(x: ow - 3, y: 3), .topRight), (NSPoint(x: 3, y: oh - 3), .bottomLeft), (NSPoint(x: ow - 3, y: oh - 3), .bottomRight),
            (NSPoint(x: 13, y: 13), .topLeft), (NSPoint(x: 15, y: 15), nil), (NSPoint(x: 7, y: oh / 2), nil), (NSPoint(x: ow / 2, y: 7), nil),
        ]
        check("viewer (pointer): the window's zones: edges 6 pt, corner squares 14 pt, as the window's own resize (the hit test agrees)",
              zones.allSatisfy { QCViewerLayout.windowZone(at: $0.0, in: o.bounds.size) == $0.1 && (QCViewerLayout.inResizeZone($0.0, in: o.bounds.size) == ($0.1 != nil)) },
              "\(zones.map { String(describing: QCViewerLayout.windowZone(at: $0.0, in: o.bounds.size)) })")
        // the wiring, through the panel's own sendEvent: a spy view of the chat's tree (outside the lightbox) owns a tracking area, and
        // events that carry it (as AppKit's own do: the area is the event's user data) are handed to the panel. (AppKit dispatches a
        // made-up event to no owner, so what the gate lets through is read at the panel's hand-over to the window's dispatch.)
        var delivered: [NSEvent.EventType] = []
        QuickChatPanel.pointerDelivered = { delivered.append($0.type) }
        let spy = PointerSpy(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
        let spyArea = NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: spy, userInfo: nil)
        spy.addTrackingArea(spyArea)
        panel.contentView?.addSubview(spy)
        func toSpy(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent {
            NSEvent.enterExitEvent(with: type, location: win(p), modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0,
                                   trackingNumber: 1, userData: Unmanaged.passUnretained(spyArea).toOpaque())!
        }
        QCViewerOverlay.areaOwner = { _ in spy }
        let inside = NSPoint(x: o.canvas.frame.midX, y: o.canvas.frame.midY)
        last = nil
        panel.sendEvent(toSpy(.cursorUpdate, inside))
        check("viewer (pointer): a cursor-update of a chat view's area handed to the panel itself is not handed on to the window's dispatch (the I-beam's event), and the lightbox's pointer is set for the point",
              delivered.isEmpty && last === o.cursor(at: inside), "\(delivered) \(String(describing: last))")
        last = nil
        panel.sendEvent(toSpy(.mouseEntered, inside))
        check("viewer (pointer): …an enter event is handed on (its hover states start as anywhere), and the lightbox's pointer is set after it", delivered == [.mouseEntered] && last === o.cursor(at: inside), "\(delivered) \(String(describing: last))")
        last = nil
        panel.sendEvent(toSpy(.mouseExited, inside))
        check("viewer (pointer): …and so is an exit (a card's ✕ shown by the hover under the pointer when the viewer opened goes when the pointer leaves it), the pointer set after it",
              delivered == [.mouseEntered, .mouseExited] && last === o.cursor(at: inside), "\(delivered) \(String(describing: last))")
        last = nil
        panel.sendEvent(toSpy(.mouseExited, NSPoint(x: -60, y: -60)))
        check("viewer (pointer): …an exit that leaves the panel is handed on too and sets no pointer (the window it went to has its own)", delivered.count == 3 && last == nil, "\(delivered) \(String(describing: last))")
        // (the control: a cursor-update of the lightbox's own area is handed on, so the drop above is the gate's)
        QCViewerOverlay.areaOwner = { _ in o.canvas }
        delivered = []
        panel.sendEvent(toSpy(.cursorUpdate, inside))
        check("viewer (pointer): …while a cursor-update of the lightbox's own area is handed on", delivered == [.cursorUpdate], "\(delivered)")
        QCViewerOverlay.areaOwner = ownerWas
        // hover on the viewer's own keys: an enter event that carries the key's hosting view's tracking area goes through the panel's
        // gate, and its owner is given it as AppKit's dispatch would (a made-up event is dispatched to no one): the key's fill lights,
        // and goes at the exit
        let keyItems = QCViewerBar.items(editable: v.editable, pencil: v.pencil)
        let keyPoint = NSPoint(x: o.capsule.frame.minX + (QCViewerBar.offset(of: .pencil, in: keyItems) ?? 0) + 3, y: o.capsule.frame.midY)          // (the pencil: a key that is always on, off the glyph)
        var keyAreas: [NSTrackingArea] = []
        func collect(_ view: NSView) { keyAreas += view.trackingAreas.filter { $0.options.contains(.mouseEnteredAndExited) || $0.options.contains(.mouseMoved) }; view.subviews.forEach(collect) }
        o.capsule.layoutSubtreeIfNeeded(); o.capsule.updateTrackingAreas()
        collect(o.capsule)
        delivered = []
        for area in keyAreas {
            let enter = NSEvent.enterExitEvent(with: .mouseEntered, location: win(keyPoint), modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                               eventNumber: 0, trackingNumber: 2, userData: Unmanaged.passUnretained(area).toOpaque())!
            panel.sendEvent(enter)
        }
        let entersHandedOn = delivered.filter { $0 == .mouseEntered }.count == keyAreas.count
        for area in keyAreas {
            let leave = NSEvent.enterExitEvent(with: .mouseExited, location: win(NSPoint(x: -60, y: -60)), modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                               eventNumber: 0, trackingNumber: 2, userData: Unmanaged.passUnretained(area).toOpaque())!
            panel.sendEvent(leave)
        }
        let exitsHandedOn = delivered.filter { $0 == .mouseExited }.count == keyAreas.count
        // (SwiftUI's hover is not started by a made-up event even when its owner is handed it, so the key's lit fill is not read
        // here: it is the existing state-driven check above and a real pointer; what is shown here is that the gate hands the
        // hover events of the capsule's own hosting views on, enter and exit)
        check("viewer (pointer): the enter and exit events of the capsule keys' hosting views (the hover of a key) are handed on by the gate, not dropped",
              !keyAreas.isEmpty && entersHandedOn && exitsHandedOn, "areas \(keyAreas.count) \(delivered)")
        QCViewerOverlay.applyCursor = applyWas
        v.close(keepStrokes: false); spin(0.2)
        // closed: the chat is as it was (nothing was removed from it: its cursor rectangles are back and none of its areas is held)
        sets = 0
        QCViewerOverlay.applyCursor = { _ in sets += 1 }
        panel.sendEvent(cursorEvent(.cursorUpdate, NSPoint(x: ow / 2, y: oh / 2)))
        check("viewer (pointer): closed, the window's events go to the chat as before (the lightbox sets no pointer, no cursor rectangle is held off) and its views are no longer covered",
              sets == 0 && QCCursorRects.count(panel) == 0 && chatViews.allSatisfy { !QCImageViewer.shared.covers($0) } && v.overlay == nil, "\(sets) \(QCCursorRects.count(panel))")
        // (no viewer up: the panel's gate is off, nothing is handed on through it)
        delivered = []
        QCViewerOverlay.areaOwner = { _ in spy }
        panel.sendEvent(toSpy(.cursorUpdate, inside))
        check("viewer (pointer): …and a cursor-update of a chat view's area is no business of the gate any more (nothing is taken or handed through it)", delivered.isEmpty && sets == 0, "\(delivered) \(sets)")
        QCViewerOverlay.areaOwner = ownerWas
        QuickChatPanel.pointerDelivered = nil
        spy.removeFromSuperview()
        QCViewerOverlay.applyCursor = applyWas
    } else { check("viewer (pointer): the lightbox opens", false) }

    // the viewer closed during a card-edge drag (a key, a send): the drag's loop is the real one, fed a stand-in pointer
    QCImageViewer.enlargesSmall = false
    let barBeforeDrag = panel.frame
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        func mev(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let nextWas = QCViewerOverlay.nextResizeEvent, pointerWas = QCViewerOverlay.pointerLocation
        var step = 0
        QCViewerOverlay.pointerLocation = { NSPoint(x: 0, y: CGFloat(step) * 10) }
        QCViewerOverlay.nextResizeEvent = { _ in
            step += 1
            if step == 2 { v.close(keepStrokes: false) }          // (closed during the drag)
            return step < 4 ? mev(.leftMouseDragged) : mev(.leftMouseUp)
        }
        QCViewerOverlay.trackResize(panel, o, .top)
        spin(0.2)
        check("viewer (card edge): the viewer closed during the drag: the drag's loop stops, the panel is told it is over (not left \"being sized\") and is its own again",
              step == 2 && v.overlay == nil && panel.isIdle && !panel.isResizing, "\(step) \(panel.isIdle)")
        check("viewer (card edge): …and the close that waited for the drag's end happens: the panel is back as it was, the chat shown",
              !QCLightboxState.shared.up && QuickChat.shared.lightboxFrame == nil && panel.frame == barBeforeDrag, "\(panel.frame) \(barBeforeDrag)")
        QCViewerOverlay.nextResizeEvent = nextWas
        QCViewerOverlay.pointerLocation = pointerWas
    } else { check("viewer (card edge): the lightbox opens", false) }

    // ── Cancel: closes without saving the marks drawn since the picture was last saved ───────────────────────────────────────
    // (✕, Esc and ⌘W keep them, as before; Cancel drops this picture's unsaved marks only: what was saved into the attachment
    // earlier stays, and so do the marks of other pictures)
    QCImageViewer.enlargesSmall = false
    v.close(keepStrokes: false)          // (no picture drawn on earlier in these checks is remembered by its id)
    m.newChat(); m.images = [a, b, c]; m.field = ""; spin(0.3)
    let recvB: (QCImage?) -> QCEditResult = { m.receiveDrawing(b.id, $0) }
    let recvC: (QCImage?) -> QCEditResult = { m.receiveDrawing(c.id, $0) }
    autoreleasepool { v.show(b, edit: recvB) }
    if let o = v.overlay {
        check("viewer (cancel): with nothing drawn there is no Cancel or Apply: the ✕ stands alone in the strip",
              o.cancelKey.isHidden && o.applyKey.isHidden && o.placed?.cancel == .zero && !v.hasUnsavedMarks && !o.closeKey.isHidden)
        let closeAlone = o.closeKey.frame, capAlone = o.cornerCap.frame
        v.togglePencil(); v.strokes = [line]
        let slot = QCViewerLayout.cancel(in: o.bounds.size), applySlot = QCViewerLayout.apply(in: o.bounds.size)
        check("viewer (cancel): with marks not yet saved \"Cancel | Apply\" is out in the ✕'s place: Cancel 58 pt wide, 2 pt off Apply, 50 pt wide, the same height and line as the ✕; the capsule did not move for them",
              !o.cancelKey.isHidden && !o.applyKey.isHidden && v.hasUnsavedMarks && o.cancelKey.frame == slot && o.applyKey.frame == applySlot && slot.maxX == applySlot.minX - QCViewerLayout.cancelGap
              && slot.height == closeAlone.height && slot.midY == closeAlone.midY && slot.width == QCViewerLayout.cancelWidth && applySlot.width == QCViewerLayout.applyWidth
              && o.capsule.frame.maxX <= slot.minX - QCViewerLayout.edge, "\(o.cancelKey.frame) \(slot) \(o.applyKey.frame) \(o.capsule.frame)")
        check("viewer (cancel): …Apply's right edge is the ✕'s (the capsule's right edge stays put: it grows to the left), the ✕ is out while they are, and the one capsule behind holds both",
              o.closeKey.isHidden && o.closeKey.frame == closeAlone && o.applyKey.frame.maxX == closeAlone.maxX && capAlone == closeAlone && o.cornerCap.frame == slot.union(applySlot)
              && o.cornerCap.frame.maxX == closeAlone.maxX, "\(closeAlone) \(capAlone) \(o.cornerCap.frame)")
        check("viewer (cancel): …a press on Apply or Cancel is its own: the pointing hand, no window drag; the ✕'s place is not the pointing hand's while it is out",
              o.cursor(at: NSPoint(x: applySlot.midX, y: applySlot.midY)) === NSCursor.pointingHand && o.cursor(at: NSPoint(x: slot.midX, y: slot.midY)) === NSCursor.pointingHand
              && !QCViewerLayout.dragsWindow(at: CGPoint(x: applySlot.midX, y: applySlot.midY), in: o.placed ?? QCViewerLayout.place(in: o.bounds.size, editable: true, pencil: true, marks: true)))
        check("viewer (cancel): …its press is its own: the pointing hand, and a press on it is the lightbox's (not the strip's drag)",
              o.cursor(at: NSPoint(x: slot.midX, y: slot.midY)) === NSCursor.pointingHand && !QCViewerLayout.dragsWindow(at: CGPoint(x: slot.midX, y: slot.midY), in: o.placed ?? QCViewerLayout.place(in: o.bounds.size, editable: true, pencil: true, marks: true)))
        v.strokes = []
        check("viewer (cancel): …and it goes again when the marks do (undone or reset): the ✕ alone", o.cancelKey.isHidden && !v.hasUnsavedMarks)
        v.strokes = [line]
    } else { check("viewer (cancel): the lightbox opens", false) }
    let beforeCancel = m.images[1], countBefore = handed.count
    v.cancel()
    spin(0.5)
    check("viewer (cancel): drawn on, then Cancel: the viewer is closed, the picture is unchanged and the attachment is the original (the same picture, nothing handed on, nothing flattened later)",
          v.overlay == nil && !v.isOpen && m.images[1] === b && beforeCancel === b && handed.count == countBefore && v.strokeCount == 0 && m.images.map(\.id) == [a.id, b.id, c.id],
          "\(v.isOpen) \(m.images[1] === b) \(handed.count) \(countBefore)")
    check("viewer (cancel): …and the panel is back as it was, the chat shown", !QCLightboxState.shared.up && QuickChat.shared.lightboxFrame == nil)
    // ✕ keeps the marks, as it always did
    autoreleasepool { v.show(b, edit: recvB) }
    v.togglePencil(); v.strokes = [line]
    v.close()
    spinUntil(10) { m.images[1] !== b }
    let saved1 = m.images[1]
    check("viewer (cancel): drawn on, then ✕: the marks are kept, drawn into the picture which took the attachment's place (as before)",
          saved1 !== b && saved1.id == b.id && near(pixel(saved1, 100, 50), clay), "\(saved1 === b)")
    // an edit saved earlier stays through a later Cancel
    autoreleasepool { v.show(saved1, edit: recvB) }
    v.togglePencil()
    v.strokes = [QCStroke(points: [CGPoint(x: 20, y: 80), CGPoint(x: 180, y: 80)])]
    v.cancel()
    spin(0.5)
    check("viewer (cancel): an edit saved earlier stays: Cancel on a second drawing leaves the first drawn picture in the attachment, the second line is not in it",
          m.images[1] === saved1 && near(pixel(m.images[1], 100, 50), clay) && near(pixel(m.images[1], 100, 80), grey), "\(m.images[1] === saved1)")
    // another picture's marks survive a Cancel: b's unsaved marks go into b when another thumbnail is pressed, Cancel on c's
    // marks leaves them in b
    autoreleasepool { v.show(m.images[1], edit: recvB) }
    v.togglePencil()
    v.strokes = [QCStroke(points: [CGPoint(x: 20, y: 80), CGPoint(x: 180, y: 80)])]
    autoreleasepool { v.show(c, edit: recvC) }
    v.togglePencil()
    v.strokes = [QCStroke(points: [CGPoint(x: 10, y: 30), CGPoint(x: 80, y: 30)])]
    v.cancel()
    spinUntil(10) { m.images[1] !== saved1 }
    spin(0.3)
    check("viewer (cancel): another picture's marks survive a Cancel: b's (kept when c's thumbnail was pressed) are in b, c's are not in c, which is unchanged",
          m.images[1] !== saved1 && near(pixel(m.images[1], 100, 80), clay) && near(pixel(m.images[1], 100, 50), clay) && m.images[2] === c && v.overlay == nil, "\(m.images[1] === saved1) \(m.images[2] === c)")
    // Apply (in the ✕'s place with marks): closes and keeps the marks, as the ✕ does, drawn into the picture which takes the
    // attachment's place
    autoreleasepool { v.show(c, edit: recvC) }
    v.togglePencil()
    v.strokes = [QCStroke(points: [CGPoint(x: 10, y: 30), CGPoint(x: 80, y: 30)])]
    check("viewer (apply): with the marks not yet saved Apply is shown and the ✕ is out; the picture is as it was", v.overlay.map { !$0.applyKey.isHidden && $0.closeKey.isHidden } == true && m.images[2] === c && !near(pixel(c, 45, 30), clay))
    v.overlay?.applyKey.rootView.press()
    spinUntil(10) { m.images[2] !== c }
    spin(0.3)
    check("viewer (apply): a press on Apply closes the viewer and the attachment holds the drawn picture (the same id, the line in it), nothing left of the marks",
          v.overlay == nil && !v.isOpen && m.images[2] !== c && m.images[2].id == c.id && near(pixel(m.images[2], 45, 30), clay) && v.strokeCount == 0 && m.images.count == 3,
          "\(m.images[2] === c) \(m.images.count)")
    m.images = []; m.newChat(); spin(0.3)

    // ── Copy: the picture with its marks on the pasteboard (a pasteboard of the check's own: never the person's clipboard) ────
    QCImageViewer.enlargesSmall = false
    m.newChat(); m.images = [a]; m.field = ""; spin(0.3)
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        func boardPixel(_ type: NSPasteboard.PasteboardType, _ x: Int, _ y: Int) -> (size: CGSize, rgb: (Int, Int, Int))? {
            guard let d = board.data(forType: type), let src = CGImageSourceCreateWithData(d as CFData, nil), let cg = CGImageSourceCreateImageAtIndex(src, 0, nil),
                  let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let data = ctx.data else { return nil }
            ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
            let b = data.assumingMemoryBound(to: UInt8.self)
            return (CGSize(width: cg.width, height: cg.height), (Int(b[0]), Int(b[1]), Int(b[2])))
        }
        let sent = QCImageViewer.shared.overlay != nil && v.editable
        let a1 = QCViewerBar.items(editable: true, pencil: false), a2 = QCViewerBar.items(editable: true, pencil: true), a3 = QCViewerBar.items(editable: false, pencil: false)
        check("viewer (copy): Copy is the capsule's last key, whether or not the pencil is on, and on a picture that can't be drawn on; a divider sets it off the drawing group (or the zoom group)",
              a1.last == .copy && a2.last == .copy && a3.last == .copy && a1[a1.count - 2] == .copyDivider && a2[a2.count - 2] == .copyDivider && a3[a3.count - 2] == .divider
              && Set(a2).count == a2.count && Set(a1).count == a1.count, "\(a1) \(a3)")
        let closeFrame = o.closeKey.frame, capsuleRight = o.capsule.frame.maxX
        check("viewer (copy): the ✕ is where the layout puts it, and the capsule (Copy in it) ends before the Cancel | Apply room, 8 pt off it",
              closeFrame == QCViewerLayout.close(in: o.bounds.size) && capsuleRight <= QCViewerLayout.cancel(in: o.bounds.size).minX - QCViewerLayout.edge && sent, "\(closeFrame) \(capsuleRight)")
        let boardBefore = board.changeCount
        let generalBefore = NSPasteboard.general.changeCount
        // without marks: the picture as it is, pixel for pixel
        let none = v.copyPicture()
        let origPx = pixel(p1, 100, 50)
        check("viewer (copy): with no marks it copies the picture as it is (PNG and TIFF, the same size as its pixels, the same pixels), and the viewer stays open",
              none && board.changeCount != boardBefore && v.overlay === o && boardPixel(.png, 100, 50)?.size == p1.pixels && boardPixel(.tiff, 100, 50)?.size == p1.pixels
              && near(boardPixel(.png, 100, 50)?.rgb, origPx ?? (0, 0, 0), 2) && near(boardPixel(.tiff, 100, 50)?.rgb, origPx ?? (0, 0, 0), 2) && !near(boardPixel(.png, 100, 50)?.rgb, clay),
              "\(String(describing: boardPixel(.png, 100, 50))) \(p1.pixels)")
        // with marks (not saved yet): the marks are in it, the picture on view is not changed or saved
        v.togglePencil(); v.strokes = [line]
        let attachment = m.images.first
        let marked = v.copyPicture()
        check("viewer (copy): with marks not yet saved it copies the picture with them drawn in (the line's pixel is the pen's red), at its own size; nothing is saved, nothing closes, the marks stay",
              marked && v.overlay === o && v.strokeCount == 1 && v.hasUnsavedMarks && m.images.first === attachment
              && near(boardPixel(.png, 100, 50)?.rgb, clay) && near(boardPixel(.tiff, 100, 50)?.rgb, clay) && boardPixel(.png, 100, 50)?.size == p1.pixels
              && near(boardPixel(.png, 100, 150)?.rgb, grey), "\(String(describing: boardPixel(.png, 100, 50)))")
        check("viewer (copy): …only the check's pasteboard was written (the person's clipboard is untouched)", NSPasteboard.general.changeCount == generalBefore)
        check("viewer (copy): …and the Cancel | Apply room is as it was (the ✕ is out, Apply and Cancel are in their places)",
              !o.applyKey.isHidden && o.applyKey.frame == QCViewerLayout.apply(in: o.bounds.size) && o.cancelKey.frame == QCViewerLayout.cancel(in: o.bounds.size) && o.closeKey.frame == closeFrame)
        // the key: its icon is a checkmark for about a second, then the copy symbol again
        check("viewer (copy): the key shows the checkmark right after a copy", v.copied)
        spinUntil(3) { !v.copied }
        check("viewer (copy): …and the copy symbol again after about a second", !v.copied)
        // ⌘C does the same (by the key's place too), ⇧⌘C is not the picture's
        let wasLines = board.changeCount
        let viaKey = press(key("c", 8, .command))
        check("viewer (copy): ⌘C copies it the same way (taken by the viewer, the pasteboard written, the marks still there)",
              viaKey && board.changeCount != wasLines && near(boardPixel(.png, 100, 50)?.rgb, clay) && v.strokeCount == 1 && v.overlay === o)
        let beforeShift = board.changeCount
        check("viewer (copy): ⇧⌘C is not the picture's: it goes on (the chat's copy of the answer), the pasteboard is not written", { _ = v.handle(key("c", 8, [.command, .shift])!, in: panel); return board.changeCount == beforeShift }())
        // the key is pressed as the hosted key does: the button's action is the viewer's copy
        let capsuleItems = QCViewerBar.items(editable: v.editable, pencil: v.pencil)
        check("viewer (copy): the Copy key can be pressed (enabled) and is a key for the pointer: the pointing hand",
              v.enabled(.copy) && o.cursor(at: NSPoint(x: o.capsule.frame.minX + (QCViewerBar.offset(of: .copy, in: capsuleItems) ?? 0) + 4, y: o.capsule.frame.midY)) === NSCursor.pointingHand)
        // the checkmark is for the picture copied: another picture opened in the same lightbox starts with the copy symbol
        v.copyPicture()
        let flagged = v.copied
        autoreleasepool { v.show(p2, edit: take) }
        check("viewer (copy): the checkmark of a copy does not carry over to the next picture opened", flagged && !v.copied && v.overlay === o)
        v.close(keepStrokes: false); spin(0.2)
    } else { check("viewer (copy): the lightbox opens", false) }
    check("viewer (copy): …and a copy with no viewer up copies nothing", !v.copyPicture())

    // ── small pictures use the room: they open enlarged to fill the bar's width, as a resize does ─────────────────────────────
    // (190 × 150 points is 380 × 300 pixels on the checks' 2x screen; a 40-pixel icon is 20 points)
    QCImageViewer.enlargesSmall = true
    // the bar without the row of pictures the checks above left in it: the panel shrinks on a later layout pass, which on a
    // slow machine is after any fixed wait, and a bar measured before that is the taller one (seen on a CI runner)
    let rowShown = !m.images.isEmpty, tall = panel.frame.height
    m.newChat(); m.images = []
    spinFor("the picture row to leave the bar") { !rowShown || panel.frame.height <= tall - QCAttachRow.height }
    if !spinQuiet(panel) { check("waited for the bar to settle after the picture row left: it didn't", false, "\(panel.frame)") }
    let barSmall = panel.frame
    if let s190 = solid(380, 300), let s40 = solid(40, 40), let s100 = solid(200, 150) {
        autoreleasepool { v.show(s190, edit: take) }
        let opened = panel.frame, z190 = v.percent
        let wSmall = max(barSmall.width, leastE)          // (the bar's width, or the least a drawable picture's panel needs: 556)
        let want190 = Double(wSmall) * 2 / 380 * 100
        check("viewer (small): a 190 × 150 pt picture opens above 100 %, at the most that fills the panel's width (293 %: 556 pt of picture), fitted",
              z190 > 100 && abs(z190 - want190) < 0.01 && v.fitting && v.overlay.map { abs($0.canvas.display.width - wSmall) < 0.5 } == true, "\(z190) \(want190) \(String(describing: v.overlay?.canvas.display))")
        check("viewer (small): …the panel hugs it as at any fit: that width, the aspect's height (438.9 pt of picture and the strip: 483), the bar's top edge plus the strip",
              opened.size == CGSize(width: wSmall, height: 483) && opened.maxY == barSmall.maxY + QCViewerLayout.strip && v.overlay?.canvas.pannable == false, "\(opened) \(barSmall)")
        v.zoomIn(); v.zoomIn()
        check("viewer (small): the steps go on from there (300, 400 %)", v.percent == 400 && !v.fitting)
        check("viewer (small): ⌘0 returns to the opening zoom and the opening frame", press(key("0", 29, .command)) && v.fitting && abs(v.percent - want190) < 0.01 && panel.frame == opened, "\(v.percent) \(panel.frame) \(opened)")
        v.zoomOut(); v.zoomOut(); v.fit()
        check("viewer (small): …and so does the Fit key", v.fitting && abs(v.percent - want190) < 0.01 && panel.frame == opened)
        // what a live canvas draws with (not only the rule): 274 % is filtered, 200 % repeats the pixels
        func drawnWith() -> CGInterpolationQuality? {
            guard let c = v.overlay?.canvas, let rep = c.bitmapImageRepForCachingDisplay(in: c.bounds) else { return nil }
            c.cacheDisplay(in: c.bounds, to: rep)
            return c.drewWith
        }
        let at274 = drawnWith()
        v.zoomOut()
        let at200 = drawnWith()
        check("viewer (small): a live canvas draws a 274 % picture filtered (.high) and a 200 % one with its pixels repeated (.none)",
              v.percent == 200 && at274 == .high && at200 == CGInterpolationQuality.none, "\(String(describing: at274)) \(String(describing: at200)) \(v.percent)")
        v.fit()
        // a picture of 20 pt: enlarged to the top step and no further, centred in its surface with even margins
        autoreleasepool { v.show(s40, edit: take) }
        let p40 = panel.frame
        check("viewer (small): a 40 × 40 pixel picture stops at 400 % (80 × 80 pt): the panel is the least width and the surface's 200 pt floor",
              v.percent == 400 && v.fitting && v.overlay?.canvas.display == CGSize(width: 80, height: 80) && p40.size == CGSize(width: max(barSmall.width, leastE), height: 244), "\(v.percent) \(p40) \(String(describing: v.overlay?.canvas.display))")
        check("viewer (small): …and it sits in the middle of the surface, the margins even on each axis",
              v.overlay.map { o in o.canvas.offset == CGPoint(x: (o.canvas.bounds.width - 80) / 2, y: (o.canvas.bounds.height - 80) / 2) && o.canvas.bounds.height == 200 } == true,
              "\(String(describing: v.overlay.map { ($0.canvas.offset, $0.canvas.bounds) }))")
        v.zoomOut(); v.zoomIn()
        check("viewer (small): ⌘0 on it goes back to 400 % and the same frame", press(key("0", 29, .command)) && v.percent == 400 && panel.frame == p40)
        // a picture that is large already is not touched (it opens at 100 %, the panel growing past the bar as before), and
        // a 100 pt wide one is enlarged to the bar's width (520/100 pt: 400 %, capped)
        autoreleasepool { v.show(p2, edit: take) }
        check("viewer (small): a large picture (784 pt wide) opens at 100 % as before, the panel as wide as it", v.percent == 100 && panel.frame.width == 784, "\(v.percent) \(panel.frame)")
        autoreleasepool { v.show(s100, edit: take) }
        check("viewer (small): a 100 × 75 pt picture is enlarged to the top step (400 %), not to the bar's width: 400 × 300 pt centred", v.percent == 400
              && v.overlay?.canvas.display == CGSize(width: 400, height: 300), "\(v.percent) \(String(describing: v.overlay?.canvas.display))")
        // scaling: whole multiples of the screen's pixels repeat the pixels, any other scale is filtered (see QCCanvasView.quality)
        check("viewer (small): above 100 % the picture's pixels are repeated at 200, 300 and 400 % (crisp text), filtered at 274 % and 150 %, and at 100 % and below",
              QCCanvasView.quality(screenPixelsPerPixel: 2) == .none && QCCanvasView.quality(screenPixelsPerPixel: 3) == .none && QCCanvasView.quality(screenPixelsPerPixel: 4) == .none
              && QCCanvasView.quality(screenPixelsPerPixel: 2.7368) == .high && QCCanvasView.quality(screenPixelsPerPixel: 1.5) == .high
              && QCCanvasView.quality(screenPixelsPerPixel: 1) == .high && QCCanvasView.quality(screenPixelsPerPixel: 0.5) == .high)
        v.close(); spin(0.2)
        check("viewer (small): closed, the bar's exact frame is back", panel.frame == barSmall, "\(panel.frame) \(barSmall)")
        // a chat narrower than the least a drawable picture's panel can be (556): the panel is wider than the bar, and the picture
        // fills that width, not the bar's, so it does not start with bands at its sides
        panel.setFrame(NSRect(x: barSmall.minX, y: barSmall.minY, width: 420, height: barSmall.height), display: true); spin(0.3)
        let narrowChat = panel.frame
        autoreleasepool { v.show(s190, edit: take) }
        check("viewer (small): opened from a chat only 420 wide, a small picture fills the 556 the panel must be (not the 420: no bands at its sides)",
              narrowChat.width == 420 && panel.frame.width == leastE && v.overlay.map { abs($0.canvas.display.width - $0.canvas.bounds.width) <= 0.5 } == true && abs(v.percent - leastE * 2 / 380 * 100) < 0.01,
              "\(panel.frame) \(v.percent) \(String(describing: v.overlay?.canvas.display)) \(String(describing: v.overlay?.canvas.bounds))")
        v.close(); spin(0.2)
        check("viewer (small): …and closed, the narrow chat is exactly as it was", panel.frame == narrowChat, "\(panel.frame) \(narrowChat)")
        panel.setFrame(barSmall, display: true); spin(0.3)
    } else { check("viewer (small): fixtures", false) }
    if let dir = ProcessInfo.processInfo.environment["QC_OVERLAY_PNG_DIR"] { overlayPictures(into: dir, take: take) }
    m.target = target
    m.newChat()
}

/// Draws the lightbox to PNGs (an offscreen stage in a window that is never ordered in): fitted with its column, the pen's
/// card open, and a picture with a box, an arrow and a highlight. The picture is drawn here, of shapes and colours.
private func overlayPictures(into dir: String, take: @escaping (QCImage?) -> QCEditResult) {
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    let w = 960, h = 600
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    func fill(_ r: Int, _ g: Int, _ b: Int, _ rect: CGRect, round: CGFloat = 0) {
        ctx.setFillColor(CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1))
        if round > 0 { ctx.addPath(CGPath(roundedRect: rect, cornerWidth: round, cornerHeight: round, transform: nil)); ctx.fillPath() } else { ctx.fill(rect) }
    }
    fill(244, 242, 236, CGRect(x: 0, y: 0, width: w, height: h))
    fill(52, 86, 140, CGRect(x: 0, y: h - 70, width: w, height: 70))
    for (i, c) in [(214, 120, 90), (92, 160, 120), (230, 190, 80), (110, 140, 200)].enumerated() {
        fill(c.0, c.1, c.2, CGRect(x: 60 + i * 215, y: 90, width: 170, height: 120 + i * 60), round: 14)
    }
    fill(255, 255, 255, CGRect(x: 60, y: 320, width: 420, height: 130), round: 12)
    fill(255, 255, 255, CGRect(x: 520, y: 360, width: 380, height: 90), round: 12)
    ctx.setFillColor(CGColor(srgbRed: 0.25, green: 0.27, blue: 0.3, alpha: 1))
    for i in 0..<4 { ctx.fill(CGRect(x: 84, y: 405 - i * 24, width: 300 - i * 40, height: 10)) }
    ctx.fillEllipse(in: CGRect(x: 720, y: 220, width: 130, height: 130))
    guard let cg = ctx.makeImage(), case .success(let sample) = QCImages.make(base: cg, side: max(w, h)) else { return }

    let v = QCImageViewer.shared
    let size = NSRect(x: 0, y: 0, width: 520, height: 580)
    let stage = NSView(frame: size)
    stage.wantsLayer = true
    stage.layer?.backgroundColor = NSColor(QCColor.window).cgColor
    stage.layer?.cornerRadius = QCSpace.corner
    // something behind the dim, as a chat has: the header, an answer and the field
    for r in [NSRect(x: 12, y: 12, width: 496, height: 34), NSRect(x: 12, y: 70, width: 340, height: 60), NSRect(x: 168, y: 150, width: 340, height: 40),
              NSRect(x: 12, y: 500, width: 496, height: 68)] {
        let l = CALayer(); l.frame = r; l.cornerRadius = 12; l.backgroundColor = NSColor(QCColor.surface).cgColor; stage.layer?.addSublayer(l)
    }
    let win = NSWindow(contentRect: size, styleMask: [.borderless], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.contentView = stage
    func png(_ name: String) {
        guard let o = v.overlay else { return }
        o.frame = size
        stage.layoutSubtreeIfNeeded()
        spin(0.35)
        guard let rep = stage.bitmapImageRepForCachingDisplay(in: stage.bounds) else { return }
        stage.cacheDisplay(in: stage.bounds, to: rep)
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name))
    }
    func mount() {
        guard let o = v.overlay else { return }
        o.removeFromSuperview()
        stage.addSubview(o)
        o.frame = size
    }
    autoreleasepool { v.show(sample, edit: take) }
    mount(); v.fit()
    png("overlay-fitted.png")
    v.togglePencil(); v.toggleSettings()
    v.pen = QCPen(tool: .box, ink: .red, thickness: .medium)
    png("overlay-pen-popover.png")
    v.closeSettings()
    v.strokes = [
        QCStroke(points: [CGPoint(x: 40, y: 50), CGPoint(x: 330, y: 220)], tool: .highlighter, ink: .yellow, thickness: .medium),
        QCStroke(points: [CGPoint(x: 50, y: 220), CGPoint(x: 500, y: 460)], tool: .box, ink: .red, thickness: .medium),
        QCStroke(points: [CGPoint(x: 690, y: 520), CGPoint(x: 790, y: 360)], tool: .arrow, ink: .blue, thickness: .thick),
    ]
    v.pen = QCPen(tool: .arrow, ink: .blue, thickness: .thick)
    png("overlay-marks.png")
    v.close(keepStrokes: false)
    win.contentView = nil
}

/// A view of the chat's tree that counts the pointer events its tracking area is given.
private final class PointerSpy: NSView {
    var updates = 0, enters = 0, exits = 0
    override func cursorUpdate(with event: NSEvent) { updates += 1 }
    override func mouseEntered(with event: NSEvent) { enters += 1 }
    override func mouseExited(with event: NSEvent) { exits += 1 }
}

/// A view that takes the keyboard, standing for a button of the lightbox that holds it.
private final class ViewerKeyView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

/// A magnify event of the trackpad, as a check makes one (no real gesture can be driven there): its type, delta, phase, place and
/// window are what the lightbox reads of it.
private final class FakeMagnifyEvent: NSEvent {
    var delta: CGFloat = 0
    var fakePhase: NSEvent.Phase = .changed
    var at = NSPoint.zero
    var fakeWindow: NSWindow?
    override var type: NSEvent.EventType { .magnify }
    override var magnification: CGFloat { delta }
    override var phase: NSEvent.Phase { fakePhase }
    override var locationInWindow: NSPoint { at }
    override var window: NSWindow? { fakeWindow }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
}
