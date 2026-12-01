// The image viewer's checks (Sources/ImageViewer.swift, ImageOverlay.swift, ImageEdit.swift): the zoom steps and the fit, where
// the picture, the ✕ and the toolbar's pills lie (and how far the bar grows), the pointer in every region of the lightbox,
// the pen's marks (pen, highlighter, box, arrow) flattened into the picture, the
// attachment replaced in its place, a sent picture with no pencil, the pen's settings, and the keys. The lightbox is a view
// inside the check panel (which is never on a screen and never key): no window of its own, no posted event (the mouse is
// events handed straight to a view); nothing is written anywhere. With QC_OVERLAY_PNG_DIR set it also draws the lightbox
// to PNGs there (a picture of shapes made here).
//   (called from Checks/panel/main.swift)

import AppKit
import ImageIO
import SwiftUI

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
    // (QCViewerLayout is a pure function of the panel's size and the picture's size in points; the sketch's numbers:
    // docs/design/picture-viewer-layout-sketch.html, option A, C for a portrait picture, E for the card)
    let panelSize = CGSize(width: 520, height: 580)
    let bar520 = CGSize(width: 520, height: 520)
    let landscape = CGSize(width: 700, height: 450), portrait = CGSize(width: 585, height: 1266), squarePic = CGSize(width: 600, height: 600)
    check("viewer: wider than tall or square, the toolbar is on top; taller than wide, at the right",
          QCViewerLayout.side(of: landscape) == .top && QCViewerLayout.side(of: squarePic) == .top && QCViewerLayout.side(of: portrait) == .right)
    check("viewer: the toolbar's pills: the zoom's 124 pt (− % + Fit), the drawing's 30 (the pencil) or 221 drawing; 30 across",
          QCViewerBar.length(QCViewerBar.zoom, vertical: false) == 124 && QCViewerBar.length(QCViewerBar.draw(editable: true, pencil: false), vertical: false) == 30
          && QCViewerBar.length(QCViewerBar.draw(editable: true, pencil: true), vertical: false) == 221 && QCViewerBar.thickness == 30
          && QCViewerBar.length(QCViewerBar.zoom, vertical: true) == 100 && QCViewerBar.draw(editable: false, pencil: true).isEmpty)
    check("viewer: the zoom's pill is − % + Fit; the drawing's the pencil, the tools, the colour, a divider, undo and Reset all",
          QCViewerBar.zoom == [.zoomOut, .percent, .zoomIn, .fit]
          && QCViewerBar.draw(editable: true, pencil: true) == [.pencil, .tool(.pen), .tool(.highlighter), .tool(.box), .tool(.arrow), .colour, .divider, .undo, .reset]
          && QCViewerBar.draw(editable: true, pencil: false) == [.pencil])
    let A1 = QCViewerLayout.place(picture: landscape, in: bar520, editable: true, pencil: true)
    check("viewer (A): a landscape picture fills the width, 10 pt from each side, under the toolbar's 46 pt row; the block centred (A1: 500 × 321 at 10, 117)",
          A1.side == .top && A1.picture.minX == 10 && A1.picture.width == 500 && abs(A1.picture.height - 321.43) < 0.01 && A1.picture.minY == 117
          && A1.zoomBar.minY == A1.picture.minY - QCViewerLayout.row + 8, "\(A1)")
    check("viewer (A): the two pills on one row, 6 pt apart, the whole drawing toolbar centred (85 to 436)",
          A1.zoomBar == CGRect(x: 85, y: 79, width: 124, height: 30) && A1.drawBar == CGRect(x: 215, y: 79, width: 221, height: 30), "\(A1.zoomBar) \(A1.drawBar)")
    check("viewer: the ✕ alone in the panel's top right corner, 30 pt, 8 pt from the edges", A1.close == CGRect(x: 482, y: 8, width: 30, height: 30), "\(A1.close)")
    let A1view = QCViewerLayout.place(picture: landscape, in: bar520, editable: true, pencil: false)
    check("viewer (A): the pencil does not move when drawing starts (the toolbar is placed for its longest state); nothing else moves",
          A1view.zoomBar == A1.zoomBar && A1view.drawBar.origin == A1.drawBar.origin && A1view.drawBar.width == 30 && A1view.picture == A1.picture)
    let sentA = QCViewerLayout.place(picture: landscape, in: bar520, editable: false, pencil: false)
    check("viewer: a sent picture has the zoom's pill alone, centred", sentA.drawBar == .zero && sentA.zoomBar.midX == 260, "\(sentA.zoomBar)")
    let hug = QCViewerLayout.height(for: landscape, width: 520, limit: 520, editable: true)
    check("viewer (A3): the bar grows only as tall as a landscape picture needs: its row, the picture and the margin (377.4 up to 378)", hug == 378, "\(hug)")
    let A3 = QCViewerLayout.place(picture: landscape, in: CGSize(width: 520, height: hug), editable: true, pencil: true)
    check("viewer (A3): …so there is no dim above or below: the toolbar on the ✕'s row, the picture 46 pt down, 10 pt or so from the bottom",
          A3.zoomBar.minY == 8 && A3.picture.minY == 46 && hug - A3.picture.maxY >= 10 && hug - A3.picture.maxY < 11
          && A3.drawBar.maxX <= A3.close.minX - QCViewerLayout.edge, "\(A3)")
    let A2 = QCViewerLayout.place(picture: landscape, in: CGSize(width: 520, height: 680), editable: true, pencil: false)
    check("viewer (A2): in the chat window the same block, centred; the ✕ in its corner", A2.picture.size == A1.picture.size && A2.picture.minY == 197
          && A2.zoomBar.minY == 159 && A2.close == CGRect(x: 482, y: 8, width: 30, height: 30), "\(A2)")
    let D1 = QCViewerLayout.place(picture: squarePic, in: bar520, editable: true, pencil: true)
    check("viewer (D1): a square picture takes the top toolbar: 464 × 464, 28 pt from each side, the block exactly 520 tall",
          D1.side == .top && D1.picture == CGRect(x: 28, y: 46, width: 464, height: 464)
          && QCViewerLayout.height(for: squarePic, width: 520, limit: 520, editable: true) == 520, "\(D1)")
    let D2 = QCViewerLayout.place(picture: squarePic, in: CGSize(width: 520, height: 680), editable: true, pencil: false)
    check("viewer (D2): …500 × 500 in the chat window, 10 pt each side", D2.picture.size == CGSize(width: 500, height: 500) && D2.picture.minX == 10, "\(D2)")
    let C1 = QCViewerLayout.place(picture: portrait, in: bar520, editable: true, pencil: true)
    check("viewer (C1): a portrait picture: 10 pt above and below it, its toolbar down its right edge 8 pt off, top-aligned, the block centred",
          C1.side == .right && C1.picture.minY == 10 && C1.picture.maxY == 510 && abs(C1.picture.width - 231.04) < 0.01 && C1.picture.minX == 125
          && C1.zoomBar == CGRect(x: 364, y: 10, width: 30, height: 100) && C1.drawBar == CGRect(x: 364, y: 116, width: 30, height: 221), "\(C1)")
    check("viewer (C1): …and the ✕ alone in the corner, apart from it", C1.close == A1.close && !C1.close.intersects(C1.zoomBar.union(C1.drawBar)))
    check("viewer (C): the bar grows to the limit for a tall portrait picture", QCViewerLayout.height(for: portrait, width: 520, limit: 520, editable: true) == 520)
    let smallPortrait = CGSize(width: 150, height: 300)
    check("viewer (C): …and for a small one to the picture and its margins, or room for the drawing toolbar down its side when that is longer",
          QCViewerLayout.height(for: smallPortrait, width: 520, limit: 520, editable: true) == 345
          && QCViewerLayout.height(for: smallPortrait, width: 520, limit: 520, editable: false) == 320
          && QCViewerLayout.height(for: CGSize(width: 200, height: 400), width: 520, limit: 520, editable: true) == 420)
    let nearSquare = QCViewerLayout.place(picture: CGSize(width: 480, height: 500), in: bar520, editable: true, pencil: true)
    check("viewer (C): a side toolbar that would stand under the ✕ starts below it", nearSquare.zoomBar.minY >= nearSquare.close.maxY + QCViewerLayout.edge
          && !nearSquare.zoomBar.intersects(nearSquare.close) && nearSquare.drawBar.maxY <= 520 - QCViewerLayout.edge, "\(nearSquare)")
    let small = QCViewerLayout.place(picture: CGSize(width: 200, height: 150), in: panelSize, editable: true, pencil: false)
    check("viewer: a small picture's frame is at least 160 pt each way (it stays its size, never past 100 %, in the frame's middle), with its toolbar, in the middle",
          small.picture.size == CGSize(width: 200, height: 160) && small.picture.midX == 260 && small.zoomBar.minY == small.picture.minY - 38, "\(small)")
    check("viewer: …a tiny one (16 × 16 px, 8 pt) and a strip (100 × 50 pt) get a 160 × 160 frame, room to zoom in and draw",
          QCViewerLayout.place(picture: CGSize(width: 8, height: 8), in: panelSize, editable: true, pencil: false).picture.size == CGSize(width: 160, height: 160)
          && QCViewerLayout.place(picture: CGSize(width: 100, height: 50), in: panelSize, editable: true, pencil: false).picture.size == CGSize(width: 160, height: 160))
    check("viewer: …never more than the room, and a large picture's frame is its fitted size",
          QCViewerLayout.frame(CGSize(width: 8, height: 8), in: CGSize(width: 120, height: 90)) == CGSize(width: 120, height: 90)
          && QCViewerLayout.frame(landscape, in: CGSize(width: 500, height: 464)) == QCViewerLayout.fitted(landscape, in: CGSize(width: 500, height: 464)))
    check("viewer: …and a strip's bar grows for its frame (46 + 160 + 10)",
          QCViewerLayout.height(for: CGSize(width: 250, height: 50), width: 520, limit: 520, editable: false) == 216)
    check("viewer: the room the picture may fill is the panel less the toolbar and the margins",
          QCViewerLayout.box(.top, in: bar520) == CGRect(x: 10, y: 46, width: 500, height: 464)
          && QCViewerLayout.box(.right, in: bar520) == CGRect(x: 10, y: 10, width: 462, height: 500))
    // a key of a pill, its padding, the step between two keys, the divider
    let zItems = QCViewerBar.zoom, dItems = QCViewerBar.draw(editable: true, pencil: true)
    check("viewer: a pill's keys: − on its square, the percent, Fit; nothing on the padding (all round)",
          QCViewerBar.item(at: CGPoint(x: 15, y: 15), in: zItems, vertical: false) == .zoomOut
          && QCViewerBar.item(at: CGPoint(x: 49, y: 15), in: zItems, vertical: false) == .percent
          && QCViewerBar.item(at: CGPoint(x: 110, y: 15), in: zItems, vertical: false) == .fit
          && QCViewerBar.item(at: CGPoint(x: 1, y: 15), in: zItems, vertical: false) == nil
          && QCViewerBar.item(at: CGPoint(x: 15, y: 1), in: zItems, vertical: false) == nil
          && QCViewerBar.item(at: CGPoint(x: 15, y: 28), in: zItems, vertical: false) == nil
          && QCViewerBar.item(at: CGPoint(x: 122, y: 15), in: zItems, vertical: false) == nil)
    check("viewer: …the step between two keys is theirs, half each (no flicker from key to key)",
          QCViewerBar.item(at: CGPoint(x: 27.5, y: 15), in: zItems, vertical: false) == .zoomOut
          && QCViewerBar.item(at: CGPoint(x: 28.5, y: 15), in: zItems, vertical: false) == .percent)
    let divAt = (QCViewerBar.offset(of: .divider, in: dItems, vertical: false) ?? 0) + 3
    check("viewer: …the divider is no key", QCViewerBar.item(at: CGPoint(x: divAt, y: 15), in: dItems, vertical: false) == nil
          && QCViewerBar.item(at: CGPoint(x: 15, y: divAt), in: dItems, vertical: true) == nil)
    check("viewer: …down a column the same, the percent a 16 pt line",
          QCViewerBar.item(at: CGPoint(x: 15, y: 37), in: zItems, vertical: true) == .percent && QCViewerBar.item(at: CGPoint(x: 15, y: 60), in: zItems, vertical: true) == .zoomIn)
    // the card (E): dropped from a top toolbar, to the left of a side one, over the picture, inside the panel
    let colourAt = QCViewerBar.offset(of: .colour, in: dItems, vertical: false) ?? 0
    let dotA = CGRect(x: A1.drawBar.minX + colourAt, y: A1.drawBar.minY + 3, width: 24, height: 24)
    let cardA = QCViewerLayout.card(QCPenCard.size, dot: dotA, bar: A1.drawBar, vertical: false, in: bar520)
    check("viewer (E1): from a top toolbar the card drops 6 pt below it, centred on the colour dot, over the picture",
          cardA.minY == A1.drawBar.maxY + 6 && abs(cardA.midX - dotA.midX) <= 0.5 && cardA.size == QCPenCard.size && cardA.intersects(A1.picture), "\(cardA)")
    let dotC = CGRect(x: C1.drawBar.minX + 3, y: C1.drawBar.minY + (QCViewerBar.offset(of: .colour, in: dItems, vertical: true) ?? 0), width: 24, height: 24)
    let cardC = QCViewerLayout.card(QCPenCard.size, dot: dotC, bar: C1.drawBar, vertical: true, in: bar520)
    check("viewer (E3): from a side toolbar it opens to the left, 6 pt off, level with the dot, over the picture",
          cardC.maxX == C1.drawBar.minX - 6 && cardC.minY == dotC.minY && cardC.intersects(C1.picture), "\(cardC)")
    // a short bar: a 500 × 100 px strip (250 × 50 pt) that can be drawn on; the card must clear the toolbar and fit the panel
    let strip = CGSize(width: 250, height: 50)
    let stripH = QCViewerLayout.height(for: strip, width: 520, limit: 520, editable: true)
    let stripP = QCViewerLayout.place(picture: strip, in: CGSize(width: 520, height: stripH), editable: true, pencil: true)
    let stripDot = CGRect(x: stripP.drawBar.minX + colourAt, y: stripP.drawBar.minY + 3, width: 24, height: 24)
    let stripCard = QCViewerLayout.card(QCPenCard.size, dot: stripDot, bar: stripP.drawBar, vertical: false, in: CGSize(width: 520, height: stripH))
    check("viewer (E1): in the short bar of a strip the card still drops below the toolbar, clear of the colour dot, inside the panel",
          stripH >= QCViewerLayout.cardReach && stripCard.minY == stripP.drawBar.maxY + 6 && stripCard.maxY <= stripH - QCViewerLayout.edge,
          "\(stripH) \(stripCard) \(stripP.drawBar)")
    check("viewer (E1): …the card's reach under a top toolbar is 164 pt; the bar is held to its limit all the same, and a sent strip has no card to make room for",
          QCViewerLayout.cardReach == 164 && QCViewerLayout.height(for: strip, width: 520, limit: 150, editable: true) == 150
          && QCViewerLayout.height(for: strip, width: 520, limit: 520, editable: false) == 216)
    let squeezed = QCViewerLayout.card(QCPenCard.size, dot: stripDot, bar: stripP.drawBar, vertical: false, in: CGSize(width: 520, height: 120))
    check("viewer (E1): …and in a panel too short for it the card never covers the toolbar", squeezed.minY >= stripP.drawBar.maxY + 6, "\(squeezed)")
    let lowDot = CGRect(x: 400, y: 480, width: 24, height: 24)
    let cardLow = QCViewerLayout.card(QCPenCard.size, dot: lowDot, bar: CGRect(x: 400, y: 100, width: 30, height: 400), vertical: true, in: bar520)
    check("viewer (E3): …moved up when it would pass the bottom edge", cardLow.maxY == 520 - QCViewerLayout.edge, "\(cardLow)")
    check("viewer: the card's choices: thicknesses and swatches; nothing on its padding or labels",
          QCPenCard.key(at: CGPoint(x: 20, y: 40)) == .thickness(.thin) && QCPenCard.key(at: CGPoint(x: 130, y: 40)) == .thickness(.thick)
          && QCPenCard.key(at: CGPoint(x: 21, y: 91)) == .ink(.red) && QCPenCard.key(at: CGPoint(x: 161, y: 91)) == .ink(.white)
          && QCPenCard.key(at: CGPoint(x: 3, y: 3)) == nil && QCPenCard.key(at: CGPoint(x: 30, y: 15)) == nil && QCPenCard.key(at: CGPoint(x: 30, y: 67)) == nil
          && QCPenCard.key(at: CGPoint(x: 64, y: 40)) == nil)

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
    let windowsBefore = NSApp.windows.count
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
    /// The panel's layers composited (1 pt a pixel), and the colour at a point of the window (bottom-left origin).
    func composite() -> ((NSPoint) -> (Int, Int, Int)?)? {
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
            return (Int(copy[i]), Int(copy[i + 1]), Int(copy[i + 2]))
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
            let dimAt = NSPoint(x: 30, y: host.bounds.midY)
            check("viewer (press): the dim is drawn: near-black where the bare card was",
                  look?(dimAt).map { max($0.0, $0.1, $0.2) <= 32 } == true, "\(String(describing: look?(dimAt)))")
            check("viewer (press): …over the card too (the dim is above the chat's content)",
                  card.flatMap { r in look?(NSPoint(x: r.midX, y: r.midY)) }.map { $0.2 < 80 } == true,
                  "\(String(describing: card)) \(String(describing: card.flatMap { r in look?(NSPoint(x: r.midX, y: r.midY)) }))")
            let centre = o.convert(NSPoint(x: o.canvas.frame.midX, y: o.canvas.frame.midY), to: nil)
            check("viewer (press): …and the picture is drawn in the middle, as it is", look?(centre).map { $0.2 > 150 && $0.0 < 90 } == true,
                  "\(String(describing: look?(centre)))")
            check("viewer (press): a press on the dim, on the card's place or on the field's goes to the lightbox, never to what is behind it",
                  [dimAt, card.map { NSPoint(x: $0.midX, y: $0.midY) } ?? dimAt, NSPoint(x: host.bounds.midX, y: 30)].allSatisfy { QCDragView.hit(at: $0, in: panel) === o })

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
                  && !QCImageViewer.shared.covers(o.canvas) && !QCImageViewer.shared.covers(o.zoomBar) && !QCImageViewer.shared.covers(o.closeKey)
                  && QCDragView.cursor(at: dimAt, in: panel) == nil && QCDragView.cursor(at: NSPoint(x: host.bounds.midX, y: 30), in: panel) == nil)
            let inO = { (p: NSPoint) in o.convert(p, from: nil) }
            spin(0.2)
            // every region of the lightbox and its pointer (points of the overlay: flipped, from its top left)
            let pic = o.canvas.frame, zb = o.zoomBar.frame, db = o.drawBar.frame, x = o.closeKey.frame
            func at(_ bar: CGRect, _ item: QCViewerBar.Item, _ items: [QCViewerBar.Item]) -> NSPoint {
                let along = (QCViewerBar.offset(of: item, in: items, vertical: v.vertical) ?? 0) + 4
                return v.vertical ? NSPoint(x: bar.midX, y: bar.minY + along) : NSPoint(x: bar.minX + along, y: bar.midY)
            }
            let zi = QCViewerBar.zoom
            let arrow = NSCursor.arrow, hand = NSCursor.pointingHand
            check("viewer (pointer): the dim, far out and in the 16 pt band round the picture: the arrow",
                  o.cursor(at: inO(dimAt)) === arrow && o.cursor(at: NSPoint(x: pic.midX, y: pic.maxY + 6)) === arrow
                  && o.cursor(at: NSPoint(x: pic.minX - 8, y: pic.midY)) === arrow)
            check("viewer (pointer): a fitted picture, not drawing: the arrow, its hairline and its rounded corners too",
                  o.cursor(at: inO(centre)) === arrow && o.cursor(at: NSPoint(x: pic.minX + 0.5, y: pic.midY)) === arrow && o.cursor(at: NSPoint(x: pic.minX + 1, y: pic.minY + 1)) === arrow)
            check("viewer (pointer): the ✕: the pointing hand, all of it", o.cursor(at: NSPoint(x: x.midX, y: x.midY)) === hand
                  && o.cursor(at: NSPoint(x: x.minX + 1, y: x.minY + 1)) === hand && o.cursor(at: NSPoint(x: x.minX - 1, y: x.midY)) === arrow)
            check("viewer (pointer): the zoom's keys: the pointing hand; the percent (a value) and Fit greyed (fitted): the arrow",
                  v.fitting && o.cursor(at: at(zb, .zoomOut, zi)) === hand && o.cursor(at: at(zb, .percent, zi)) === arrow
                  && o.cursor(at: at(zb, .zoomIn, zi)) === hand && o.cursor(at: at(zb, .fit, zi)) === arrow,
                  "\(o.cursor(at: at(zb, .fit, zi)))")
            check("viewer (pointer): a pill's padding and the gap between the two pills: the arrow, never the crosshair",
                  o.cursor(at: NSPoint(x: zb.minX + 1, y: zb.midY)) === arrow && o.cursor(at: NSPoint(x: zb.midX, y: zb.minY + 1)) === arrow
                  && o.cursor(at: NSPoint(x: zb.maxX + 3, y: zb.midY)) === arrow && o.cursor(at: NSPoint(x: db.maxX - 1, y: db.midY)) === arrow)
            check("viewer (pointer): the pencil: the pointing hand", o.cursor(at: at(db, .pencil, [.pencil])) === hand)
            v.togglePencil()
            let di = QCViewerBar.draw(editable: true, pencil: true)
            let db2 = o.drawBar.frame
            check("viewer (pointer): drawing, the tools and the colour dot: the pointing hand; undo and Reset all with nothing to undo or reset: the arrow; the divider: the arrow",
                  o.cursor(at: at(db2, .tool(.box), di)) === hand && o.cursor(at: at(db2, .colour, di)) === hand
                  && o.cursor(at: at(db2, .undo, di)) === arrow && o.cursor(at: at(db2, .reset, di)) === arrow && o.cursor(at: at(db2, .divider, di)) === arrow)
            v.strokes = [QCStroke(points: [CGPoint(x: 5, y: 5), CGPoint(x: 90, y: 5)])]
            check("viewer (pointer): …with a mark, undo and Reset all: the pointing hand",
                  o.cursor(at: at(db2, .undo, di)) === hand && o.cursor(at: at(db2, .reset, di)) === hand)
            v.strokes = []
            v.pen = QCPen(tool: .box, ink: .red, thickness: .medium)
            check("viewer (pointer): drawing a box (or an arrow), the crosshair on the picture, its hairline and corners; the dim and the margin under the toolbar stay the arrow",
                  o.cursor(at: inO(centre)) === NSCursor.crosshair && o.cursor(at: NSPoint(x: pic.minX + 1, y: pic.minY + 1)) === NSCursor.crosshair
                  && o.cursor(at: inO(dimAt)) === arrow && o.cursor(at: NSPoint(x: zb.midX, y: zb.maxY + 4)) === arrow)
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
            o.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: o.convert(NSPoint(x: zb.minX + 1, y: zb.midY), to: nil), modifierFlags: [], timestamp: 0,
                                                  windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
            check("viewer (pointer): …and a move onto a pill's padding the arrow", applied.last === arrow)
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
            check("viewer (pointer): the pencil off under the pointer: the arrow at once", applied.last === arrow)
            v.zoomIn(); v.zoomIn(); v.zoomIn()
            check("viewer (pointer): zoomed past its frame: the open hand on the picture at once (a drag pans it)",
                  o.canvas.pannable && o.cursor(at: NSPoint(x: o.canvas.frame.midX, y: o.canvas.frame.midY)) === NSCursor.openHand && applied.last === NSCursor.openHand)
            check("viewer (pointer): …the frame kept its size and place, and Fit is a key again", o.canvas.frame == pic && o.cursor(at: at(zb, .fit, zi)) === hand)
            let c = o.canvas
            c.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: centre, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            check("viewer (pointer): a press on it closes the hand, and it stays closed wherever the drag goes",
                  applied.last === NSCursor.closedHand && o.cursor(at: inO(centre)) === NSCursor.closedHand && o.cursor(at: inO(dimAt)) === NSCursor.closedHand)
            c.mouseUp(with: NSEvent.mouseEvent(with: .leftMouseUp, location: centre, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            check("viewer (pointer): let go, the open hand again", applied.last === NSCursor.openHand && o.cursor(at: inO(centre)) === NSCursor.openHand)
            c.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: centre, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            QCViewerOverlay.underPointer = { _ in false }                  // the drag ended outside the panel, over another window
            c.mouseUp(with: NSEvent.mouseEvent(with: .leftMouseUp, location: centre, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            check("viewer (pointer): a pan let go outside the panel leaves the arrow, not the closed hand", applied.last === arrow && !c.panning, "\(applied)")
            QCViewerOverlay.underPointer = { $0 === panel }
            v.fit()
            check("viewer (pointer): fitted again, the arrow", applied.last === arrow)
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
        check("viewer (press): the press window is gone again", NSApp.windows.count == windowsBefore, "\(NSApp.windows.count) \(windowsBefore)")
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

    // the panel's room: a bar (about 140 pt tall) grows for the lightbox only as tall as the picture and its toolbar need
    // (A3: no dim left above or below), at most 520, and is given back exactly; a panel big enough is left alone
    m.newChat(); spin(0.4)
    let bar0 = panel.frame
    check("viewer: (the check panel is the bar here, shorter than the wide picture needs)", !m.isWindow && bar0.height < 369, "\(bar0)")
    autoreleasepool { v.show(p2, edit: take) }
    let grown = panel.frame
    let wantWide = QCViewerLayout.height(for: CGSize(width: 784, height: 490), width: 520, limit: 520, editable: true)
    check("viewer (A3): opened on the bar with a wide picture, the panel grows to 520 wide and only as tall as the row, the picture and its margin (369)",
          grown.width == 520 && grown.height == wantWide && wantWide == 369 && QuickChat.shared.lightboxFrame == bar0, "\(grown) \(bar0) \(wantWide)")
    check("viewer: …about its middle, its top edge kept, and held on the screen",
          abs(grown.midX - bar0.midX) < 1 && grown.maxY == bar0.maxY && QCQuiet.screen.contains(grown), "\(grown) \(QCQuiet.screen)")
    check("viewer (A3): …the lightbox covers all of it, the toolbar on the ✕'s row and the picture under it to 10 pt from the bottom: no dim above or below",
          v.overlay.map { o in o.frame.size == host.bounds.size && o.zoomBar.frame.minY == 8 && o.closeKey.frame.minY == 8 && o.canvas.frame.minY == 46
              && o.bounds.height - o.canvas.frame.maxY >= 10 && o.bounds.height - o.canvas.frame.maxY < 11 && o.canvas.frame.width == 500 } == true,
          "\(String(describing: v.overlay?.frame)) \(String(describing: v.overlay?.canvas.frame)) \(host.bounds)")
    chat.fit()
    check("viewer: …the bar's own sizing leaves it alone while the lightbox is up", panel.frame == grown)
    if let tallPic = solid(600, 1400) {
        autoreleasepool { v.show(tallPic, edit: take) }
        check("viewer (C): another picture pressed, a portrait one: the bar grows to the limit for it (520), from the frame it had",
              panel.frame.height == 520 && panel.frame.width == 520 && panel.frame.maxY == bar0.maxY && QuickChat.shared.lightboxFrame == bar0 && v.vertical,
              "\(panel.frame)")
        check("viewer (C): …its toolbar down its right edge, the ✕ alone in the corner",
              v.overlay.map { o in o.zoomBar.frame.minX == (o.canvas.frame.maxX + 8).rounded() && o.zoomBar.frame.minY == o.canvas.frame.minY
                  && o.canvas.frame.minY == 10 && o.closeKey.frame == QCViewerLayout.close(in: o.bounds.size) } == true,
              "\(String(describing: v.overlay.map { ($0.canvas.frame, $0.zoomBar.frame) }))")
        autoreleasepool { v.show(p1, edit: take) }
        let smallNeed = QCViewerLayout.height(for: CGSize(width: 200, height: 150), width: 520, limit: 520, editable: true)
        check("viewer (A3): …and a small one after it: the bar is as tall as that one needs (never shorter than its own frame), not the larger one before",
              panel.frame.height == max(bar0.height, smallNeed) && panel.frame.width == 520 && panel.frame.maxY == bar0.maxY && !v.vertical, "\(panel.frame) \(bar0) \(smallNeed)")
    } else { check("viewer: fixtures (tall)", false) }
    v.close(); spin(0.2)
    check("viewer: closed, the panel is back to exactly the frame it had", panel.frame == bar0 && QuickChat.shared.lightboxFrame == nil, "\(panel.frame) \(bar0)")
    v.close()
    check("viewer: a second close changes nothing", panel.frame == bar0)
    // the user's own resize while it is up: held to the least the layout needs; the lightbox waits out a live resize
    check("viewer: the least panel for the layout: the drawing toolbar and the ✕ across (405), the card's reach down (164); a portrait one's side toolbar below the ✕ (381)",
          QCViewerLayout.least(for: landscape, editable: true) == CGSize(width: 405, height: 164)
          && QCViewerLayout.least(for: landscape, editable: false) == CGSize(width: 178, height: 116)
          && QCViewerLayout.least(for: portrait, editable: true) == CGSize(width: 405, height: 381))
    let askSmall = NSSize(width: 300, height: 100), askBig = NSSize(width: 600, height: 500)
    check("viewer: with no lightbox up a resize by hand is the user's (the panel's delegate changes nothing)",
          panel.delegate?.windowWillResize?(panel, to: askSmall) == askSmall)
    autoreleasepool { v.show(p2, edit: take) }
    check("viewer: with it up a resize by hand stops at the layout's least, and a larger one goes through",
          panel.delegate?.windowWillResize?(panel, to: askSmall) == NSSize(width: 405, height: 164)
          && panel.delegate?.windowWillResize?(panel, to: askBig) == askBig, "\(String(describing: panel.delegate?.windowWillResize?(panel, to: askSmall)))")
    v.close(); spin(0.2)
    check("viewer: …closed, the frame it had comes back exactly (a size the user gave a grown bar was the lightbox's, as its growth was)",
          panel.frame == bar0 && panel.delegate?.windowWillResize?(panel, to: askSmall) == askSmall)
    panel.beginResize()
    autoreleasepool { v.show(p2, edit: take) }
    check("viewer: opened during the user's live resize, the panel is not grown yet", v.isOpen && panel.frame == bar0 && QuickChat.shared.lightboxFrame == nil
          && QuickChat.shared.pendingLightbox != nil, "\(panel.frame)")
    panel.endResize(); spin(0.1)
    check("viewer: …and grown to hug the picture when it ends", panel.frame.height == wantWide && QuickChat.shared.lightboxFrame?.size == bar0.size
          && QuickChat.shared.pendingLightbox == nil, "\(panel.frame)")
    v.close(); spin(0.2)
    let bar1 = panel.frame
    panel.beginResize()
    autoreleasepool { v.show(p2, edit: take) }
    v.close()
    panel.endResize(); spin(0.1)
    check("viewer: closed before the resize ends, nothing is grown", panel.frame == bar1 && QuickChat.shared.lightboxFrame == nil && QuickChat.shared.pendingLightbox == nil,
          "\(panel.frame) \(bar1)")
    panel.setFrame(bar0, display: true); spin(0.2)
    let bigBar = NSRect(x: bar0.minX, y: bar0.minY, width: 560, height: 600)
    panel.setFrame(bigBar, display: true)
    autoreleasepool { v.show(p1, edit: take) }
    check("viewer: a bar already big enough is left as it is, open and closed", panel.frame == bigBar && QuickChat.shared.lightboxFrame == nil)
    v.close()
    check("viewer: …(closed)", panel.frame == bigBar)
    panel.setFrame(bar0, display: true); spin(0.2)
    m.turns = [oneTurn()]; spin(0.6)
    let chatFrame = panel.frame
    check("viewer: (the chat's own size is enough: no change when it opens)", m.isWindow && chatFrame.width >= 520 && chatFrame.height >= 520, "\(chatFrame)")
    autoreleasepool { v.show(p1, edit: take) }
    check("viewer: in the chat nothing changes when it opens", panel.frame == chatFrame && QuickChat.shared.lightboxFrame == nil, "\(panel.frame) \(chatFrame)")
    v.close(); spin(0.2)
    check("viewer: …nor when it closes", panel.frame == chatFrame)
    m.newChat(); spin(0.4)

    autoreleasepool { v.show(p1, edit: take) }
    v.overlay?.frame = NSRect(origin: .zero, size: panelSize)          // the chat at its first size
    if let o = v.overlay {
        check("viewer: the lightbox is a view inside the chat panel, not a window of its own",
              o.superview === slot && slot.isDescendant(of: host) && o.window === panel && NSApp.windows.count == windowsBefore)
        check("viewer: …it covers the panel's whole content", o.frame == NSRect(origin: .zero, size: panelSize) && o.autoresizingMask == [.width, .height])
        let dim = o.layer?.backgroundColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }
        check("viewer: …it dims what is behind it: near-black at 85 %", dim.map { $0.alphaComponent > 0.84 && $0.alphaComponent < 0.86 && $0.redComponent < 0.1 && $0.greenComponent < 0.1 } == true,
              "\(String(describing: dim))")
        check("viewer: …and takes the keyboard from the field while it is up", panel.firstResponder === o)
        let frame = o.canvas.frame
        let want = QCViewerLayout.place(picture: CGSize(width: 200, height: 150), in: panelSize, editable: true, pencil: false)
        check("viewer: the overlay puts everything where the layout says: the picture, the ✕, the two pills",
              frame == want.picture && o.closeKey.frame == want.close && o.zoomBar.frame == want.zoomBar && o.drawBar.frame == want.drawBar && !o.drawBar.isHidden,
              "\(frame) \(o.zoomBar.frame) \(o.drawBar.frame) \(want)")
        check("viewer: …the picture centred across, its block (row and picture) centred down", frame.midX == panelSize.width / 2
              && abs((frame.minY - QCViewerLayout.row) - (panelSize.height - frame.maxY - QCViewerLayout.margin)) <= 1, "\(frame)")
        check("viewer: …with rounded corners", o.canvas.layer?.cornerRadius == QCViewerLayout.corner && o.canvas.layer?.masksToBounds == true)
        check("viewer: …the ✕ apart from the tools, the pills 6 pt apart, all inside the panel",
              !o.closeKey.frame.intersects(o.zoomBar.frame.union(o.drawBar.frame)) && o.drawBar.frame.minX - o.zoomBar.frame.maxX == 6
              && NSRect(origin: .zero, size: panelSize).contains(o.zoomBar.frame.union(o.drawBar.frame).union(o.closeKey.frame)))
        check("viewer: …fitted, Fit is there but greyed, the drawing's pill holds the pencil alone",
              !v.enabled(.fit) && v.enabled(.zoomIn) && o.drawBar.frame.width == 30 && o.zoomBar.frame.width == 124)
        check("viewer: the settings card is not out", o.card.isHidden && !v.settingsOpen)
    } else { check("viewer: the lightbox exists after a press", false) }
    check("viewer: it opens fitted; a small picture shows at 100 %", v.fitting && v.percent == 100 && abs(v.magnification - 1 / v.backing) < 0.001, "\(v.percent) \(v.magnification)")
    check("viewer: …in the middle of its 160 pt tall frame, on a dark ground", v.overlay.map { o in o.canvas.display == CGSize(width: 200, height: 150)
              && o.canvas.offset == CGPoint(x: 0, y: 5) && !o.canvas.pannable && o.canvas.layer?.backgroundColor != nil } == true,
          "\(String(describing: v.overlay.map { ($0.canvas.display, $0.canvas.offset) }))")
    check("viewer: a picture not sent yet can be drawn on", v.editable)
    let fittedFrame = v.overlay?.canvas.frame, barsBefore = v.overlay.map { [$0.zoomBar.frame, $0.drawBar.frame, $0.closeKey.frame] }
    v.zoomIn()
    check("viewer: + goes to 150 % and leaves the fit", v.percent == 150 && !v.fitting && abs(v.magnification - 1.5 / v.backing) < 0.001, "\(v.percent)")
    check("viewer: …and Fit is a key again; the toolbar keeps its length", v.enabled(.fit) && v.overlay?.zoomBar.frame.width == 124)
    v.zoomIn(); v.zoomIn(); v.zoomIn(); v.zoomIn(); v.zoomIn()
    if let o = v.overlay {
        check("viewer: zoomed to 400 %, the picture's frame keeps its fitted size and place; the picture moves inside it",
              v.percent == 400 && o.canvas.frame == fittedFrame && o.canvas.display.width == 800 && o.canvas.display.height == 600 && o.canvas.pannable,
              "\(o.canvas.frame) \(o.canvas.display)")
        check("viewer: …clipped to the frame's rounded corners", o.canvas.layer?.masksToBounds == true && o.canvas.layer?.cornerRadius == QCViewerLayout.corner)
        let before = o.canvas.offset
        o.canvas.pan(byPoints: CGPoint(x: -60, y: 0))
        check("viewer: …a pan moves it, and never past its edges", o.canvas.offset.x < before.x && o.canvas.offset.x >= o.canvas.bounds.width - o.canvas.display.width - 0.01)
        o.canvas.pan(byPoints: CGPoint(x: 100000, y: 100000))
        check("viewer: …to its top left corner at the most", o.canvas.offset == .zero)
        check("viewer: …and the toolbar and the ✕ never move", [o.zoomBar.frame, o.drawBar.frame, o.closeKey.frame] == barsBefore && o.canvas.frame == fittedFrame)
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
    check("viewer: a key it doesn't take goes on", !v.handle(key("q", 12, .command)!, in: panel) && !v.handle(key("a", 0, [])!, in: panel))

    // the pencil
    v.togglePencil()
    check("viewer: the pencil toggles on", v.pencil)
    check("viewer: …and the drawing's pill then has the four tools, the colour, and past a divider undo and Reset all",
          QCViewerBar.items(.draw, editable: v.editable, pencil: v.pencil) == [.pencil, .tool(.pen), .tool(.highlighter), .tool(.box), .tool(.arrow), .colour, .divider, .undo, .reset])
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
        let said = Set([o.closeKey, o.zoomBar, o.drawBar].flatMap { labels(of: $0 as NSView) })
        let want: Set<String> = ["Close", "Zoom out", "Zoom 100 %", "Zoom in", "Fit", "Pencil", "Pen", "Highlighter", "Box", "Arrow",
                                 "Pen colour and thickness", "Undo", "Reset all"]
        if said.isEmpty { print("NOTE viewer: no accessibility tree is built without a client; the keys' VoiceOver labels are not looked for here") }
        else { check("viewer: VoiceOver has a label for every key: ✕, the zoom's, the percent, the pencil, the tools, the colour, undo, Reset all",
                     want.isSubset(of: said), "missing \(want.subtracting(said))") }
    }
    check("viewer: …the pill grew with them, the pencil where it was, the zoom's pill and the picture unmoved",
          v.overlay.map { $0.drawBar.frame.width == 221 && $0.drawBar.frame.minX == $0.zoomBar.frame.maxX + 6 && $0.canvas.frame.size == CGSize(width: 200, height: 160) } == true)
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
    check("viewer: …and the toolbar has no drawing pill (no pencil, no undo, no Reset all): the zoom's alone, centred",
          QCViewerBar.items(.draw, editable: v.editable, pencil: v.pencil).isEmpty
          && v.overlay.map { $0.drawBar.isHidden && $0.zoomBar.frame.midX == $0.bounds.midX } == true)
    if let o = v.overlay {
        check("viewer: a large picture opens fitted, the full width less 10 pt each side, under the toolbar's row",
              v.fitting && v.percent < 100 && o.canvas.frame.minX == 10 && o.canvas.frame.width == 500 && abs(o.canvas.frame.height - 312.5) < 0.01
              && o.canvas.frame.minY >= o.zoomBar.frame.maxY + 8, "\(v.percent) \(o.canvas.frame)")
        check("viewer: …never past 100 % (the small picture of before was not enlarged either)", v.percent <= 100)
        let narrow = NSRect(x: 0, y: 0, width: 320, height: 400)
        o.frame = narrow
        let fitW = QCZoom.fit(pixels: p2.pixels, viewport: QCViewerLayout.box(.top, in: narrow.size).size, backing: v.backing)
        check("viewer: a panel resized takes the picture with it while it is fitted, 10 pt from each side, the toolbar and the ✕ inside it",
              v.fitting && abs(v.percent - fitW) < 0.001 && o.canvas.frame.minX == 10 && o.canvas.frame.maxX == 310
              && narrow.contains(o.zoomBar.frame) && o.closeKey.frame == CGRect(x: 282, y: 8, width: 30, height: 30), "\(v.percent) \(fitW) \(o.canvas.frame)")
        o.frame = NSRect(origin: .zero, size: panelSize)
    }
    check("viewer: ⌘W closes it", press(key("w", 13, .command)) && v.overlay == nil)
    check("viewer: …and a sent picture's close hands nothing on", handed.count == 2)

    // a click on the dimmed area closes it; a click on the picture, the ✕ or a pill does not
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        o.frame = NSRect(origin: .zero, size: panelSize)
        func hit(_ p: NSPoint) -> NSView? { o.hitTest(o.convert(p, to: o.superview)) }
        check("viewer: the dimmed area is the lightbox itself to a press; the picture, the ✕ and the pills are their own",
              hit(NSPoint(x: 10, y: 10)) === o && hit(NSPoint(x: 260, y: 570)) === o && hit(NSPoint(x: o.canvas.frame.midX, y: o.canvas.frame.midY)) === o.canvas
              && hit(NSPoint(x: o.zoomBar.frame.midX, y: o.zoomBar.frame.midY)).map { $0 !== o } == true
              && hit(NSPoint(x: o.drawBar.frame.midX, y: o.drawBar.frame.midY)).map { $0 !== o } == true
              && hit(NSPoint(x: o.closeKey.frame.midX, y: o.closeKey.frame.midY)).map { $0 !== o } == true)
        o.canvas.mouseDown(with: mouse(.leftMouseDown, o.canvas.convert(NSPoint(x: 100, y: 75), to: nil)))
        check("viewer: a press on the picture (pencil off) leaves it open", v.overlay === o && v.strokeCount == 0)
        o.mouseDown(with: mouse(.leftMouseDown, o.convert(NSPoint(x: 10, y: 10), to: nil)))
        check("viewer: a click on the dimmed area closes it", v.overlay == nil && o.superview == nil)
    } else { check("viewer: the lightbox opens again", false) }
    check("viewer: …and nothing handed on (no mark)", handed.count == 2)

    // a press on the dim never closes while drawing, nor just outside the picture; with marks (pencil off) it closes and keeps them
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        o.frame = NSRect(origin: .zero, size: panelSize)
        let pic = o.canvas.frame
        func dimPress(_ p: NSPoint) { o.mouseDown(with: mouse(.leftMouseDown, o.convert(p, to: nil))) }
        check("viewer: the rule: drawing, no dim press closes; else a press within 16 pt of the picture doesn't, one further out does",
              !QCViewerOverlay.pressCloses(at: CGPoint(x: 5, y: 5), picture: pic, pencil: true)
              && !QCViewerOverlay.pressCloses(at: CGPoint(x: pic.maxX + 10, y: pic.midY), picture: pic, pencil: false)
              && !QCViewerOverlay.pressCloses(at: CGPoint(x: pic.midX, y: pic.minY - 15), picture: pic, pencil: false)
              && QCViewerOverlay.pressCloses(at: CGPoint(x: pic.minX - 20, y: pic.midY), picture: pic, pencil: false))
        let span = o.toolbarSpan
        check("viewer: …nor on the toolbar's span: the gap between its pills, and 16 pt round it",
              span == o.zoomBar.frame.union(o.drawBar.frame)
              && !QCViewerOverlay.pressCloses(at: CGPoint(x: o.zoomBar.frame.maxX + 3, y: o.zoomBar.frame.minY + 2), picture: pic, toolbar: span, pencil: false)
              && !QCViewerOverlay.pressCloses(at: CGPoint(x: span.minX - 10, y: span.minY - 6), picture: pic, toolbar: span, pencil: false)
              && QCViewerOverlay.pressCloses(at: CGPoint(x: span.minX - 30, y: span.midY), picture: pic, toolbar: span, pencil: false))
        dimPress(NSPoint(x: o.zoomBar.frame.maxX + 3, y: o.zoomBar.frame.minY + 2))
        check("viewer: …a press in the gap between the pills leaves it open", v.overlay === o)
        v.togglePencil()
        dimPress(NSPoint(x: 10, y: 10))
        dimPress(NSPoint(x: pic.minX - 4, y: pic.midY))
        check("viewer: while drawing, a press on the dim (far out, or just outside the picture) leaves it open", v.overlay === o && v.pencil)
        check("viewer: …and draws nothing", v.strokeCount == 0)
        v.togglePencil()
        dimPress(NSPoint(x: pic.maxX + 8, y: pic.maxY + 8))
        check("viewer: pencil off, a press just outside the picture's corner leaves it open", v.overlay === o)
        v.strokes = [QCStroke(points: [CGPoint(x: 10, y: 150), CGPoint(x: 390, y: 150)])]
        let before = handed.count
        dimPress(NSPoint(x: 10, y: 10))
        check("viewer: pencil off with marks, a press far out on the dim closes it", v.overlay == nil)
        spinUntil(10) { handed.count == before + 1 }
        check("viewer: …and the marks are kept: drawn into the picture, which takes the attachment's place",
              handed.count == before + 1 && handed.last?.id == p1.id && near(pixel(handed[handed.count - 1], 200, 150), clay), "\(handed.count) \(before)")
    } else { check("viewer: the lightbox opens again (dim presses)", false) }

    // the picture's edge: a light hairline at its corners and a soft shadow under it, so a dark picture shows where it ends
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        o.frame = NSRect(origin: .zero, size: panelSize)
        let edgeColour = o.canvas.layer?.borderColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }
        check("viewer: the picture has a hairline edge: white at about 28 %, one screen pixel or less",
              edgeColour.map { $0.redComponent > 0.95 && $0.alphaComponent > 0.24 && $0.alphaComponent < 0.32 } == true
              && (o.canvas.layer?.borderWidth ?? 0) > 0 && (o.canvas.layer?.borderWidth ?? 9) <= 1, "\(String(describing: edgeColour)) \(o.canvas.layer?.borderWidth ?? -1)")
        check("viewer: …and a soft shadow under it, at its rounded corners, below the picture",
              o.edge.frame == o.canvas.frame && (o.edge.shadow?.shadowBlurRadius ?? 0) > 4 && (o.edge.shadow?.shadowColor?.alphaComponent ?? 0) > 0.3
              && o.edge.layer?.shadowPath != nil
              && (o.subviews.firstIndex(of: o.edge) ?? 99) < (o.subviews.firstIndex(of: o.canvas) ?? -1),
              "\(o.edge.frame) \(o.canvas.frame) \(String(describing: o.edge.shadow)) \(String(describing: o.edge.layer?.shadowPath)) \(o.subviews.firstIndex(of: o.edge) ?? -1)")
        v.close()
    }

    // the pen's settings: the card beside the column; the last tool, colour and thickness are kept for the run, in memory only
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        o.frame = NSRect(origin: .zero, size: panelSize)
        v.toggleSettings()
        check("viewer: the settings card opens only while drawing", !v.settingsOpen && o.card.isHidden)
        v.togglePencil(); v.toggleSettings()
        check("viewer: …then it is out: dropped 6 pt below the toolbar, under the colour dot, over the picture, in the panel",
              v.settingsOpen && !o.card.isHidden && o.card.frame.minY == o.drawBar.frame.maxY + 6 && o.card.frame.intersects(o.canvas.frame)
              && o.card.frame.minX <= o.drawBar.frame.minX + (QCViewerBar.offset(of: .colour, in: QCViewerBar.draw(editable: true, pencil: true), vertical: false) ?? 0)
              && NSRect(origin: .zero, size: panelSize).contains(o.card.frame) && o.card.frame.size == QCPenCard.size, "\(o.card.frame) \(o.drawBar.frame)")
        check("viewer: …the toolbar and the picture did not move for it", o.canvas.frame == QCViewerLayout.place(picture: v.pictureSize, in: panelSize, editable: true, pencil: true).picture)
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
    check("viewer: nothing of it was written (the user defaults are as they were, and no window was made)",
          (UserDefaults.standard.dictionaryRepresentation() as NSDictionary).isEqual(defaultsBefore) && NSApp.windows.count == windowsBefore)

    // the keyboard stays with the lightbox: nothing behind the dim gets it (in the chat, where ⌘F and the rest are live)
    m.newChat(); m.turns = [oneTurn()]; spin(0.5)
    autoreleasepool { v.show(p1, edit: take) }
    if let o = v.overlay {
        check("viewer: the lightbox has the keyboard", panel.firstResponder === o)
        chat.open(); spin(0.4)
        check("viewer: the shortcut again (the panel opened while it is up) leaves the keyboard with it", v.overlay === o && panel.firstResponder === o)
        m.focusTick += 1; spin(0.4)
        check("viewer: a focus tick (a model choice, a new chat's field) does not move the keyboard", panel.firstResponder === o)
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
        o.zoomBar.addSubview(button)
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

/// A view that takes the keyboard, standing for a button of the lightbox that holds it.
private final class ViewerKeyView: NSView {
    override var acceptsFirstResponder: Bool { true }
}
