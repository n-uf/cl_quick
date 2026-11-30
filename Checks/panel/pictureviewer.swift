// The image viewer's checks (Sources/ImageViewer.swift, ImageEdit.swift): the zoom steps and the fit, the window's size and
// cap, the pencil's strokes flattened into the picture, the attachment replaced in its place, a sent picture with no pencil,
// and the keys. The window is built and sized but never ordered in (QCImageViewer.reveal is off); no mouse, no posted event;
// nothing is written anywhere.
//   (called from Checks/panel/main.swift)

import AppKit
import ImageIO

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
    let clay = (0xD9, 0x77, 0x57), grey = (230, 230, 230)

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

    // ── the window's size ────────────────────────────────────────────────────────────────────────────────────────────
    let screen = NSRect(x: 0, y: 0, width: 1440, height: 900), bar = QCViewerSize.toolbar
    let small = QCViewerSize.content(pixels: CGSize(width: 600, height: 400), backing: 1, screen: screen)
    check("viewer: a picture that fits gets a window of its own size under the toolbar", small == NSSize(width: 600, height: 400 + bar), "\(small)")
    let retina = QCViewerSize.content(pixels: CGSize(width: 600, height: 400), backing: 2, screen: screen)
    check("viewer: on a 2x screen its size in points is half its pixels", retina == NSSize(width: 320, height: 240), "\(retina)")
    let big = QCViewerSize.content(pixels: CGSize(width: 1568, height: 980), backing: 1, screen: screen)
    check("viewer: a large picture's window is at most 80% of the screen each way", big.width <= 1152 && big.height <= 720, "\(big)")
    check("viewer: …and keeps the picture's shape", abs(big.width / (big.height - bar) - 1568.0 / 980.0) < 0.02, "\(big)")
    let tiny = QCViewerSize.content(pixels: CGSize(width: 40, height: 20), backing: 1, screen: screen)
    check("viewer: never under 320 × 240", tiny == NSSize(width: 320, height: 240), "\(tiny)")
    let cramped = QCViewerSize.content(pixels: CGSize(width: 1568, height: 980), backing: 1, screen: NSRect(x: 0, y: 0, width: 300, height: 200))
    check("viewer: on a screen smaller than the least, the least", cramped == NSSize(width: 320, height: 240), "\(cramped)")

    // ── the pencil's stroke, flattened into the picture ──────────────────────────────────────────────────────────────
    check("viewer: the pencil is 3 px, wider on a large picture", QCStroke.width(forPixels: CGSize(width: 800, height: 600)) == 3
          && QCStroke.width(forPixels: CGSize(width: 1568, height: 980)) == 5)
    guard let flat = solid(200, 100) else { check("viewer: a fixture picture is made", false); return }
    flat.order = 4
    let line = QCStroke(points: [CGPoint(x: 20, y: 50), CGPoint(x: 180, y: 50)])
    let drawn = QCImageEdit.flatten(flat, strokes: [line])
    check("viewer: a stroke is flattened into a new picture, keeping its id, order and size",
          drawn.map { $0 !== flat && $0.id == flat.id && $0.order == 4 && $0.pixels == flat.pixels && $0.payload != flat.payload } == true)
    check("viewer: …the line is in Claude's clay, from the top left", drawn.map { near(pixel($0, 100, 50), clay) } == true, "\(String(describing: drawn.flatMap { pixel($0, 100, 50) }))")
    check("viewer: …and the rest of the picture is as it was", drawn.map { near(pixel($0, 100, 10), grey) && near(pixel($0, 100, 90), grey) && near(pixel($0, 10, 50), grey) } == true)
    check("viewer: …the line is where it was drawn (y counted from the top, not the bottom)", drawn.map { near(pixel($0, 100, 20), grey) } == true)
    check("viewer: …it is encoded as before (PNG here, a thumbnail made, under the byte target)",
          drawn.map { $0.payload.mediaType == "image/png" && $0.base64Size <= QCImages.maxBase64 && $0.thumbnail.size.width > 0 } == true)
    let dot = QCImageEdit.flatten(flat, strokes: [QCStroke(points: [CGPoint(x: 100, y: 20)])])
    check("viewer: a click with the pencil leaves a dot", dot.map { near(pixel($0, 100, 20), clay) && near(pixel($0, 100, 40), grey) } == true)
    check("viewer: with no stroke nothing is made, so nothing changes", QCImageEdit.flatten(flat, strokes: []) == nil && QCImageEdit.flatten(flat, strokes: [QCStroke(points: [])]) == nil)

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

    // ── the window, the toolbar's state, the keys ────────────────────────────────────────────────────────────────────
    for name in ["minus.magnifyingglass", "plus.magnifyingglass", "arrow.up.left.and.down.right.magnifyingglass", "pencil", "arrow.uturn.backward", "trash"] {
        check("viewer: the symbol \(name) exists", NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil)
    }
    QCImageViewer.reveal = false
    let v = QCImageViewer.shared
    var handed: [QCImage] = []
    /// What a thumbnail hands the viewer for a picture drawn on, as the checks' own attachment: the pictures that come back.
    let take: (QCImage?) -> QCEditResult = { if let i = $0 { handed.append(i) }; return .replaced }
    check("viewer: nothing exists before a thumbnail is pressed", v.window == nil)
    guard let p1 = solid(400, 300), let p2 = solid(1568, 980) else { check("viewer: fixtures", false); return }
    p1.order = 3
    autoreleasepool { v.show(p1, edit: take) }
    if let w = v.window {
        check("viewer: a titled, closable, resizable window of our own, kept after closing by us alone",
              w.title == "Image" && w.styleMask.contains(.titled) && w.styleMask.contains(.closable) && w.styleMask.contains(.resizable)
              && w.isReleasedWhenClosed == false && w.delegate === v)
        check("viewer: it was not ordered in (checks show nothing)", !w.isVisible)
        let want = QCViewerSize.content(pixels: p1.pixels, backing: v.backing, screen: QCQuiet.screen)
        check("viewer: it is sized to the picture", abs(w.contentLayoutRect.width - want.width) < 1 && abs(w.contentLayoutRect.height - want.height) < 1, "\(w.contentLayoutRect) \(want)")
        check("viewer: its least size is 320 × 240", w.contentMinSize == NSSize(width: 320, height: 240))
    } else { check("viewer: the window exists after a press", false) }
    check("viewer: it opens fitted; a small picture shows at 100 %", v.fitting && v.percent == 100 && abs(v.magnification - 1 / v.backing) < 0.001, "\(v.percent) \(v.magnification)")
    check("viewer: a picture not sent yet can be drawn on", v.editable)
    v.zoomIn()
    check("viewer: + goes to 150 % and leaves the fit", v.percent == 150 && !v.fitting && abs(v.magnification - 1.5 / v.backing) < 0.001, "\(v.percent)")
    v.zoomOut(); v.zoomOut(); v.zoomOut(); v.zoomOut(); v.zoomOut()
    check("viewer: − stops at 25 %", v.percent == 25, "\(v.percent)")
    v.fit()
    check("viewer: Fit is the whole picture again", v.fitting && v.percent == 100)

    func key(_ chars: String, _ code: UInt16, _ mods: NSEvent.ModifierFlags) -> NSEvent? {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: 0, context: nil,
                         characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)
    }
    func press(_ e: NSEvent?) -> Bool { guard let e, let w = v.window else { return false }; return w.performKeyEquivalent(with: e) }
    check("viewer: ⌘+ zooms in", press(key("+", 24, [.command, .shift])) && v.percent == 150)
    check("viewer: ⌘= does too", press(key("=", 24, .command)) && v.percent == 200)
    check("viewer: ⌘− zooms out", press(key("-", 27, .command)) && v.percent == 150)
    check("viewer: ⌘0 is the fit", press(key("0", 29, .command)) && v.fitting && v.percent == 100)
    check("viewer: a key it doesn't take goes on", !press(key("q", 12, .command)) && !press(key("a", 0, [])))

    // the pencil
    v.togglePencil()
    check("viewer: the pencil toggles on", v.pencil)
    v.strokes = [line, QCStroke(points: [CGPoint(x: 5, y: 5), CGPoint(x: 9, y: 9)])]
    check("viewer: two strokes drawn", v.strokeCount == 2)
    check("viewer: ⌘Z takes the last one back", press(key("z", 6, .command)) && v.strokeCount == 1 && v.strokes == [line])
    v.undo(); v.undo()
    check("viewer: undo with none left does nothing", v.strokeCount == 0)
    v.strokes = [line, line]
    v.clear()
    check("viewer: Clear takes every stroke away", v.strokeCount == 0 && v.strokes.isEmpty)
    check("viewer: with no stroke, closing hands nothing on (nothing changes)", { v.close(); return handed.isEmpty && v.window == nil && v.current == nil }())

    // closing with a stroke hands the flattened picture on; Esc closes
    autoreleasepool { v.show(p1, edit: take) }
    v.strokes = [QCStroke(points: [CGPoint(x: 10, y: 150), CGPoint(x: 390, y: 150)])]
    check("viewer: Esc closes the window", press(key("\u{1b}", 53, [])) && v.window == nil)
    check("viewer: …at once: the picture is flattened off the main thread and lands a moment later", handed.isEmpty)
    spinUntil(10) { handed.count == 1 }
    check("viewer: …and the picture drawn on was handed on, keeping its id and order",
          handed.count == 1 && handed[0].id == p1.id && handed[0].order == 3 && near(handed[0].pixels == p1.pixels ? pixel(handed[0], 200, 150) : nil, clay))

    // another thumbnail pressed: the same window, the first one's strokes handed on; a sent picture has no pencil
    autoreleasepool { v.show(p1, edit: take) }
    let first = v.window
    v.togglePencil()
    v.strokes = [line]
    let savedScreen = QCQuiet.screen
    QCQuiet.screen = NSRect(x: -24000, y: -24000, width: 800, height: 600)          // a smaller screen, so the large picture must shrink
    autoreleasepool { v.show(p2) }
    defer { QCQuiet.screen = savedScreen }
    check("viewer: another thumbnail swaps the picture in the same window", v.window === first && v.current === p2)
    spinUntil(10) { handed.count == 2 }
    check("viewer: …and the strokes on the first were kept first", handed.count == 2 && handed[1].id == p1.id)
    check("viewer: a sent picture is view and zoom only: no pencil, no strokes", !v.editable && !v.pencil && v.strokeCount == 0)
    v.togglePencil(); v.strokes = []; v.undo(); v.clear()
    check("viewer: …the pencil does nothing there", !v.pencil)
    if let w = v.window {
        let want = QCViewerSize.content(pixels: p2.pixels, backing: v.backing, screen: QCQuiet.screen)
        check("viewer: the window took the new picture's size", abs(w.contentLayoutRect.width - want.width) < 1 && abs(w.contentLayoutRect.height - want.height) < 1, "\(w.contentLayoutRect) \(want)")
        let viewport = NSSize(width: w.contentLayoutRect.width, height: w.contentLayoutRect.height - bar)
        let fitted = v.percent / 100 * p2.pixels.width / v.backing
        check("viewer: a large picture opens fitted, whole in the window", v.fitting && v.percent < 100 && fitted <= viewport.width + 1,
              "\(v.percent) \(fitted) \(viewport)")
    }
    check("viewer: ⌘W closes it", press(key("w", 13, .command)) && v.window == nil)
    check("viewer: …and a sent picture's close hands nothing on", handed.count == 2)

    // a message sent while the viewer has strokes open: they go into the picture first (send() calls the viewer's flush)
    QCQuiet.screen = savedScreen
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
    check("viewer: …and the window goes on with the drawn picture, no stroke left, the pencil still on",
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
    let opened = v.window
    v.strokes = [QCStroke(points: [CGPoint(x: 20, y: 50), CGPoint(x: 180, y: 50)])]
    autoreleasepool { v.show(b, edit: recv) }
    check("viewer: the same thumbnail again keeps the window, its picture and its strokes", v.window === opened && v.current === b && v.strokeCount == 1)
    m.field = "x"; m.send()
    let drawnB = m.images[1]
    check("viewer: …a send then flattens them into the picture in place", drawnB !== b && near(pixel(drawnB, 100, 50), clay))
    autoreleasepool { v.show(b, edit: recv) }          // the tile still holds the picture it was made from
    check("viewer: …and that thumbnail again opens the drawn picture, not the older one, and the strokes are not lost",
          v.window === opened && v.current === drawnB && m.images[1] === drawnB && v.editable)
    v.strokes = [QCStroke(points: [CGPoint(x: 20, y: 80), CGPoint(x: 180, y: 80)])]
    v.close()
    autoreleasepool { v.show(b, edit: recv) }          // pressed again at once, while the close's flattening may still run
    check("viewer: pressed again just after a close, it opens the picture with those strokes in it",
          v.current.map { near(pixel($0, 100, 50), clay) && near(pixel($0, 100, 80), clay) } == true && m.images[1] === v.current)
    v.close(); spinUntil(10) { v.window == nil }

    // a picture that leaves the field: ✕, a send (detach is send()'s line after it takes the pictures), a new chat
    m.newChat(); m.images = [a, b, c]
    autoreleasepool { v.show(b, edit: recv) }
    v.togglePencil()
    v.strokes = [line]
    m.removeImage(b.id)
    check("viewer: ✕ on the picture open here ends its pencil and drops the strokes; it stays open to look at",
          v.window != nil && !v.editable && !v.pencil && v.strokeCount == 0 && m.images.map(\.id) == [a.id, c.id])
    v.close(); spinUntil(10) { v.window == nil }
    m.images = [a, b, c]
    autoreleasepool { v.show(b, edit: recv) }
    v.togglePencil(); v.strokes = [line]
    v.detach(ids: [a.id, c.id])
    check("viewer: pictures sent that are not the one open leave it alone", v.editable && v.pencil && v.strokeCount == 1)
    v.detach(ids: [b.id])
    check("viewer: a sent picture open here ends its pencil too", !v.editable && !v.pencil && v.strokeCount == 0)
    autoreleasepool { v.show(b) }          // the sent picture's thumbnail in the chat: no way to draw
    check("viewer: …and its thumbnail in the chat keeps it a view only", v.window != nil && !v.editable)
    m.newChat()
    check("viewer: a new chat with its field cleared closes the viewer", v.window == nil && v.current == nil)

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
    v.close(); spinUntil(10) { v.window == nil }
    let broken = QCImage(payload: QuickChatImageData(mediaType: "image/png", data: Data("not a picture".utf8)), thumbnail: NSImage(),
                         pixels: CGSize(width: 50, height: 50))
    m.images = [broken]; m.imageNote = nil
    autoreleasepool { v.show(broken, edit: { m.receiveDrawing(broken.id, $0) }) }
    v.togglePencil(); v.strokes = [line]
    m.barProblem = nil
    m.send()
    check("viewer: strokes that can't be flattened stay, with a quiet note, and the picture is kept; nothing is sent",
          v.strokeCount == 1 && v.editable && m.images.first === broken && m.imageNote != nil && m.barProblem == nil)
    v.close(); spinUntil(10) { v.window == nil }

    // ⌘W and ⌘Z by the key's place on a Cyrillic layout; a key not meant for this window is left alone
    m.newChat(); m.images = [a, b, c]
    autoreleasepool { v.show(b, edit: recv) }
    v.strokes = [line]
    check("viewer: ⌘Z on a Cyrillic layout (я on the Z key) takes the last stroke back", press(key("я", 6, .command)) && v.strokeCount == 0)
    check("viewer: ⌘W on a Cyrillic layout (ц on the W key) closes the window", press(key("ц", 13, .command)) && v.window == nil)
    autoreleasepool { v.show(b, edit: recv) }
    check("viewer: ⌘+ ⌘− ⌘0 keep their characters", press(key("=", 24, .command)) && v.percent == 150 && press(key("-", 27, .command)) && press(key("0", 29, .command)) && v.fitting)
    v.close(); spinUntil(10) { v.window == nil }

    // a picture with no alpha channel stays without one when it is drawn on
    if let ctx = CGContext(data: nil, width: 60, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
        ctx.setFillColor(CGColor(gray: 0.9, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 60, height: 40))
        if let cg = ctx.makeImage(), case .success(let opaque) = QCImages.make(base: cg, side: 60), let before = QCImageEdit.decode(opaque),
           let after = QCImageEdit.flatten(opaque, strokes: [QCStroke(points: [CGPoint(x: 5, y: 5), CGPoint(x: 50, y: 30)])]).flatMap(QCImageEdit.decode) {
            let none: Set<CGImageAlphaInfo> = [.none, .noneSkipFirst, .noneSkipLast]
            check("viewer: a picture with no alpha channel is drawn on without gaining one", !none.contains(before.alphaInfo) || none.contains(after.alphaInfo),
                  "\(before.alphaInfo.rawValue) → \(after.alphaInfo.rawValue)")
        } else { check("viewer: the opaque fixture is made", false) }
    }
    m.target = target
    m.newChat()
    QCImageViewer.reveal = true
}
