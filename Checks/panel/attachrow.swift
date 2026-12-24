// The attachment row's checks (quick_ui's ImageViews.swift and FileViews.swift): the cards' size and the row's one height, the ✕
// that is there only while a card is hovered (through state: QCAttachCard's environment override, no pointer), the "Remove"
// accessibility action, and the sent message's small tiles left at 44. Drawn offscreen (ImageRenderer, NSHostingView with no
// window): nothing is shown, no mouse, no key, no clipboard. With QC_PNG_DIR set it also writes a picture of the row.
//   (called from Checks/panel/main.swift)

import AppKit
import SwiftUI
@testable import quick_ui

/// The row over the field on a model, as the chat's root hands it on: its value read again at each change. `hovered`: the card the pointer
/// starts on.
struct AttachRowOnModel: View {
    @ObservedObject private var live: QCLive<QCAttachRowValue>
    private let act: QCChatActions
    private let hovered: UUID?
    init(model: QuickChatModel, hovered: UUID? = nil) {
        live = QCLive { model.attachedValue }.follow(model).follow(model.anchors)
        act = model.actions
        self.hovered = hovered
    }
    var body: some View { QCAttachRow(value: live.value, hovered: hovered, act: act) }
}

@MainActor func attachRowChecks() {
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    /// A picture drawn here (a colour and a lighter disc), never anything from the screen.
    func sample(_ w: Int, _ h: Int, _ c: (CGFloat, CGFloat, CGFloat), _ d: (CGFloat, CGFloat, CGFloat)) -> QCImage? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(srgbRed: d.0, green: d.1, blue: d.2, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: CGFloat(w) * 0.3, y: CGFloat(h) * 0.25, width: CGFloat(h) * 0.5, height: CGFloat(h) * 0.5))
        guard let cg = ctx.makeImage(), case .success(let i) = QCImages.make(base: cg, side: max(w, h)) else { return nil }
        return i
    }
    func file(_ name: String, _ pages: Int) -> QCFile {
        QCFile(name: name, style: .pdf, payload: QuickChatDocumentData(title: name, source: .pdf(Data())), pages: pages, size: 1000, detail: "\(pages) pages")
    }
    let a = sample(1280, 720, (0.20, 0.45, 0.70), (0.95, 0.80, 0.30)), b = sample(600, 600, (0.55, 0.28, 0.40), (0.85, 0.90, 0.95))
    guard let a, let b else { print("FAIL attach row: sample pictures"); exit(1) }
    let f = file("quarterly-report-final-v2.pdf", 12)

    // ── sizes ────────────────────────────────────────────────────────────────────────────────────────────────────────
    check("attach row: a card is 112 pt, in the 112–120 the brief allows", QCAttachRow.tile >= 112 && QCAttachRow.tile <= 120, "\(QCAttachRow.tile)")
    check("attach row: the row is a card and the ✕'s upper half (14 pt) high", QCAttachRow.height == QCAttachRow.tile + QCRemoveImageButton.side / 2
          && QCRemoveImageButton.side == 28 && QCAttachRow.overhang == 14, "\(QCAttachRow.height)")
    check("attach row: the ✕'s target is at least 24 pt", QCRemoveImageButton.side >= 24)
    check("attach row: a sent message's tiles stay 44 pt", QCSentAttachments.side == 44)
    // ── the small thumbnail and the card's picture (memory) ─────────────────────────────────────────────────────────
    check("attach row: the thumbnail kept with every picture is small: 132 px on its long side at most (the 44 pt tiles at 3×)",
          QCImages.thumbnailPixels == 132 && max(a.thumbnail.size.width, a.thumbnail.size.height) <= 132, "\(a.thumbnail.size)")
    check("attach row: no card picture is held until a card draws it", !a.holdsCard)
    let big = a.card
    check("attach row: the card picture is 448 px long, a 16:9 picture's short side 252 (≥ 224: sharp in a 112 pt card on Retina)",
          max(big.size.width, big.size.height) == 448 && min(big.size.width, big.size.height) >= 224, "\(big.size)")
    check("attach row: …and is held for the next draw", a.holdsCard && a.card === big)
    a.dropCard()
    check("attach row: …and let go of on request", !a.holdsCard)
    let junk = QCImage(payload: QuickChatImageData(mediaType: "image/png", data: Data("not a picture".utf8)), thumbnail: a.thumbnail, pixels: CGSize(width: 50, height: 50))
    check("attach row: bytes that can't be read draw the small thumbnail", junk.card === a.thumbnail && !junk.holdsCard)

    func height(_ m: QuickChatModel) -> CGFloat {
        let v = NSHostingView(rootView: AttachRowOnModel(model: m))
        return v.fittingSize.height
    }
    let m = QuickChatModel()
    m.images = [a, b]; _ = a.card; _ = b.card
    check("attach row: pictures in the field hold their card pictures", a.holdsCard && b.holdsCard)
    m.removeImage(a.id)
    check("attach row: a picture removed from the field lets go of its card picture; the other keeps it", !a.holdsCard && b.holdsCard)
    m.images = []
    check("attach row: pictures that leave the field (sent, queued) let go of them", !b.holdsCard)
    m.images = [b]
    check("attach row: a picture back in the field (a queued message taken out) makes it again when drawn", !b.holdsCard && max(b.card.size.width, b.card.size.height) > 132 && b.holdsCard)
    m.images = []
    check("attach row: nothing attached, no row", height(m) == 0, "\(height(m))")
    m.images = [a]
    let h1 = height(m)
    check("attach row: one picture, the row's height", abs(h1 - QCAttachRow.height) < 0.5, "\(h1)")
    m.images = [a, b, a, b, a]; m.files = [f, f]
    let h7 = height(m)
    check("attach row: seven attachments, the same height (they scroll sideways, none squashed or wrapped)", abs(h7 - h1) < 0.5, "\(h7)")
    m.images = []; m.files = [f]
    check("attach row: a file alone, the same height", abs(height(m) - h1) < 0.5, "\(height(m))")
    m.files = []; m.preparing = 2
    check("attach row: pictures still being read: the same height", abs(height(m) - h1) < 0.5, "\(height(m))")
    m.preparing = 0

    // ── the ✕ only while hovered (state, no pointer) ─────────────────────────────────────────────────────────────────
    /// The row drawn (no scroll view, as in a picture) with every card's ✕ forced shown or hidden; nil: by the pointer.
    func render(_ model: QuickChatModel, hover: Bool?, scale: CGFloat = 1) -> NSBitmapImageRep? {
        QCAttachHover.forced = hover
        defer { QCAttachHover.forced = nil }
        let view = AttachRowOnModel(model: model).environment(\.qcRendering, true)
            .frame(width: 440, height: QCAttachRow.height, alignment: .topLeading).background(Color(white: 0.19))
            .environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: view); r.scale = scale
        guard let cg = r.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg)
    }
    typealias RGB = (r: Int, g: Int, b: Int)
    /// The colour at (x, y) in points from the top left.
    func px(_ rep: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat, scale: CGFloat = 1) -> RGB? {
        guard let c = rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) else { return nil }
        return (Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
    func same(_ a: RGB?, _ b: RGB?, _ tol: Int = 3) -> Bool {
        guard let a, let b else { return false }
        return abs(a.r - b.r) <= tol && abs(a.g - b.g) <= tol && abs(a.b - b.b) <= tol
    }
    // the ✕ is centred on the first card's top-right corner (112, 14) in the row's own points, and the corner itself is outside the
    // rounded card; the cross is drawn in the middle of the disc, so the disc is looked at beside it
    m.images = [a, b]; m.files = [f]
    if let off = render(m, hover: false), let on = render(m, hover: true), let free = render(m, hover: nil) {
        let bg = px(off, 430, 100)          // the row's own background, far from every card
        func isBG(_ c: RGB?) -> Bool { same(c, bg) }
        check("attach row: the background reference is the flat grey behind the row (a picture of it holds no placeholder for a view it can't draw)",
              bg != nil && same(px(off, 430, 5), bg) && same(bg, (63, 63, 63), 6) && same(px(on, 430, 100), bg), "\(String(describing: bg))")
        check("attach row: not hovered, the card's corner shows no ✕ (the row's own background there)", isBG(px(off, 112, 5)) && isBG(px(off, 112, 14)) && isBG(px(off, 121, 10)),
              "\(String(describing: px(off, 112, 5))) \(String(describing: px(off, 112, 14)))")
        check("attach row: hovered, the ✕'s disc is on the corner, QCColor.lit grey (just above it, and in the middle beside the cross)",
              same(px(on, 112, 5), (0x4A, 0x49, 0x45), 22) && !isBG(px(on, 112, 5)), "\(String(describing: px(on, 112, 5)))")
        check("attach row: hovered, the ✕ is half outside: its part above the card and to the right of it is drawn (x 121, y 10)",
              !isBG(px(on, 121, 10)) && !isBG(px(on, 112, 5)), "\(String(describing: px(on, 121, 10)))")
        check("attach row: with no pointer and no override, no ✕ (the pointer decides)", isBG(px(free, 112, 5)) && isBG(px(free, 121, 10)))
        check("attach row: the picture fills its card whether hovered or not (the first card's middle is not the background)",
              !isBG(px(off, 56, 14 + 56)) && !isBG(px(on, 56, 14 + 56)))
        // the second card starts 8 pt after the first (x 120) and the file card is the third: all one height
        check("attach row: the gap between cards is 8 pt", isBG(px(off, 116, 70)) && !isBG(px(off, 121, 70)), "\(String(describing: px(off, 116, 70))) \(String(describing: px(off, 121, 70)))")
        check("attach row: the file card is the third card, a card's size (its tint at x 300, y 70; the 8 pt gap after it is the background)",
              !isBG(px(off, 300, 70)) && isBG(px(off, 356, 70)), "\(String(describing: px(off, 300, 70))) \(String(describing: px(off, 356, 70)))")
        check("attach row: the cards are 12 pt rounded (the first card's outer corner pixel is the background)", isBG(px(off, 1, 15)) && !isBG(px(off, 14, 15 + 14)), "\(String(describing: px(off, 1, 15)))")
        if let dir = ProcessInfo.processInfo.environment["QC_PNG_DIR"] {
            // the row not hovered, and hovered, at 2x
            func png(_ rep: NSBitmapImageRep?, _ name: String) {
                try? rep?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name))
            }
            if let o2 = render(m, hover: false, scale: 2), let h2 = render(m, hover: true, scale: 2) {
                png(o2, "bigtiles-not-hovered.png"); png(h2, "bigtiles-hovered.png")
            }
        }
    } else { check("attach row: drawn offscreen", false) }

    // ── the card: "Remove" is an accessibility action of the card, there with no pointer on it ──────────────────────
    var removed = 0
    let card = QCAttachCard(id: UUID(), hovered: false, onHover: { _ in }, removeLabel: "Remove image", remove: { removed += 1 }) { Color.gray.frame(width: 112, height: 112) }
    let host = NSHostingView(rootView: card.environment(\.qcRendering, true))
    let win = OffscreenWindow(contentRect: NSRect(x: -30000, y: -30000, width: 200, height: 200), styleMask: QuickChatPanel.style, backing: .buffered, defer: false)
    win.contentView = host
    win.alphaValue = 0.01
    win.orderFrontRegardless()
    win.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    spin(0.5)
    /// The first custom accessibility action named "Remove" at or under `e` (the card's own element, or one inside it).
    func removeAction(_ e: Any, _ depth: Int = 0) -> NSAccessibilityCustomAction? {
        // by key: the protocols' optional members are methods in some places and properties in others
        guard depth < 14, let p = e as? NSObject else { return nil }
        if let acts = p.value(forKey: "accessibilityCustomActions") as? [NSAccessibilityCustomAction],
           let a = acts.first(where: { $0.name == "Remove" }) { return a }
        for k in (p.value(forKey: "accessibilityChildren") as? [Any]) ?? [] { if let r = removeAction(k, depth + 1) { return r } }
        return nil
    }
    let act = removeAction(host)
    // SwiftUI builds its accessibility tree for an accessibility client; with none attached (a headless run) the hosting view has
    // no children at all, and the action can't be looked for
    let treeBuilt = ((host.value(forKey: "accessibilityChildren") as? [Any])?.isEmpty ?? true) == false
    if treeBuilt {
        check("attach card: with no pointer on it VoiceOver has the action \"Remove\"", act != nil)
        _ = act?.handler?()
        check("attach card: the action removes", removed == 1, "removed \(removed)")
    } else {
        print("NOTE attach card: no accessibility tree is built without a client; the \"Remove\" action is not looked for here")
    }
    win.orderOut(nil)

    // ── the row's own hover (no `forced`): the card that slides into a removed one's place keeps the ✕ ─────────────
    QCAttachHover.forced = nil
    // the pointer stays where the first card's ✕ is (the row's space: the card's top-right corner) through the removals below
    QCAttachHover.pointer = CGPoint(x: QCAttachRow.tile, y: QCAttachRow.overhang)
    let hm = QuickChatModel()
    guard let c0 = sample(300, 200, (0.7, 0.3, 0.2), (0.9, 0.9, 0.5)), let c1 = sample(300, 200, (0.2, 0.6, 0.3), (0.9, 0.9, 0.5)),
          let c2 = sample(300, 200, (0.3, 0.3, 0.7), (0.9, 0.9, 0.5)) else { print("FAIL attach row: sample pictures 2"); exit(1) }
    hm.images = [c0, c1, c2]
    let rowWin = OffscreenWindow(contentRect: NSRect(x: -30000, y: -30000, width: 700, height: 200), styleMask: QuickChatPanel.style, backing: .buffered, defer: false)
    rowWin.contentView = NSHostingView(rootView: AttachRowOnModel(model: hm, hovered: c0.id))
    rowWin.alphaValue = 0.01
    rowWin.orderFrontRegardless()
    rowWin.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    spin(0.6)
    func marks(_ v: NSView, _ out: inout [NSView]) { if v is QCControlMarkView { out.append(v) }; v.subviews.forEach { marks($0, &out) } }
    /// The ✕ in this window (the cards are 112 pt: the 28 pt marks are the ✕).
    func closes() -> [NSRect] {
        var all: [NSView] = []
        marks(rowWin.contentView!, &all)
        return all.map { $0.convert($0.bounds, to: nil) }.filter { $0.width == QCRemoveImageButton.side && $0.height == QCRemoveImageButton.side }
    }
    func click(_ pt: NSPoint) {
        func ev(_ t: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: t, location: pt, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: rowWin.windowNumber, context: nil, eventNumber: 11, clickCount: 1, pressure: 1)!
        }
        rowWin.sendEvent(ev(.leftMouseDown)); spin(0.05); rowWin.sendEvent(ev(.leftMouseUp)); spin(0.4)
    }
    let first = closes()
    check("attach row (hover): only the hovered card has its ✕", first.count == 1, "\(first.count)")
    if let r = first.first {
        click(NSPoint(x: r.midX, y: r.midY))
        check("attach row (hover): the ✕ removes the first picture", hm.images.map(\.id) == [c1.id, c2.id], "\(hm.images.count)")
        let again = closes()
        check("attach row (hover): the card that slid into its place has the ✕ in the same spot, with no pointer move",
              again.count == 1 && abs(again[0].minX - r.minX) < 1 && abs(again[0].minY - r.minY) < 1, "\(again)")
        click(NSPoint(x: r.midX, y: r.midY))
        check("attach row (hover): a second click in the same spot removes the next one", hm.images.map(\.id) == [c2.id], "\(hm.images.count)")
        // the last card: its ✕ is for the one that slid in, then none when it goes
        click(NSPoint(x: r.midX, y: r.midY))
        check("attach row (hover): …and the third", hm.images.isEmpty, "\(hm.images.count)")
    }
    // the panel hidden or covered sends no mouse exit: the hover is cleared by the occlusion notification
    rowWin.orderOut(nil)
    spin(0.5)
    hm.images = [c0, c1]
    let occWin = OffscreenWindow(contentRect: NSRect(x: -30000, y: -30000, width: 700, height: 200), styleMask: QuickChatPanel.style, backing: .buffered, defer: false)
    occWin.contentView = NSHostingView(rootView: AttachRowOnModel(model: hm, hovered: c0.id))
    occWin.alphaValue = 0.01
    occWin.orderFrontRegardless()
    occWin.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    spin(0.8)
    func closes2() -> Int {
        var all: [NSView] = []
        marks(occWin.contentView!, &all)
        return all.filter { let r = $0.convert($0.bounds, to: nil); return r.width == QCRemoveImageButton.side && r.height == QCRemoveImageButton.side }.count
    }
    check("attach row (hover): a ✕ shows for the hovered card in a fresh window", closes2() == 1, "\(closes2())")
    // another window's occlusion is none of this row's business
    NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: rowWin)
    spin(0.3)
    check("attach row (hover): another window's occlusion change leaves the hover", closes2() == 1, "\(closes2())")
    NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: occWin)
    spin(0.4)
    check("attach row (hover): when the row's own window's occlusion changes no card stays hovered (S2)", closes2() == 0, "\(closes2())")
    // the cards drawn hold their card pictures while they are in the field
    check("attach row (hover): the cards drawn hold their card pictures", c0.holdsCard && c1.holdsCard)
    occWin.orderOut(nil)
    QCAttachHover.pointer = nil

    // ── what the hover is handed on to ───────────────────────────────────────────────────────────────────────────────
    let ids = [UUID(), UUID(), UUID()]
    check("attach row (hover): removing the hovered card hands the hover to the one behind it, none from the last",
          QCAttachRow.hoverAfterRemoving(ids[1], hovered: ids[1], order: ids) == ids[2] && QCAttachRow.hoverAfterRemoving(ids[2], hovered: ids[2], order: ids) == nil)
    check("attach row (hover): a removal by the keyboard or VoiceOver (the card is not the hovered one) hands nothing on",
          QCAttachRow.hoverAfterRemoving(ids[1], hovered: nil, order: ids) == nil && QCAttachRow.hoverAfterRemoving(ids[1], hovered: ids[0], order: ids) == ids[0])

    // ── five cards in a row that scrolls, at the end, the middle one removed: the ✕ is on the card under the still pointer ─
    let five = (0..<5).compactMap { i in sample(300, 200, (0.2 + 0.12 * CGFloat(i), 0.4, 0.6), (0.9, 0.9, 0.5)) }
    guard five.count == 5 else { print("FAIL attach row: sample pictures 3"); exit(1) }
    let fm = QuickChatModel()
    fm.images = five
    func scrollWindow(hovered: UUID?) -> OffscreenWindow {
        let w = OffscreenWindow(contentRect: NSRect(x: -30000, y: -30000, width: 400, height: 200), styleMask: QuickChatPanel.style, backing: .buffered, defer: false)
        w.contentView = NSHostingView(rootView: AttachRowOnModel(model: fm, hovered: hovered))
        w.alphaValue = 0.01
        w.orderFrontRegardless()
        w.setFrameOrigin(NSPoint(x: -30000, y: -30000))
        spin(1.0)
        return w
    }
    func closesIn(_ w: NSWindow) -> [NSRect] {
        var all: [NSView] = []
        marks(w.contentView!, &all)
        return all.map { $0.convert($0.bounds, to: nil) }.filter { $0.width == QCRemoveImageButton.side && $0.height == QCRemoveImageButton.side }
    }
    func clickIn(_ w: NSWindow, _ pt: NSPoint) {
        func ev(_ t: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: t, location: pt, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: w.windowNumber, context: nil, eventNumber: 13, clickCount: 1, pressure: 1)!
        }
        w.sendEvent(ev(.leftMouseDown)); spin(0.05); w.sendEvent(ev(.leftMouseUp)); spin(0.6)
    }
    // first with nothing hovered, to see where the cards lie once the row has scrolled to its end
    let winA = scrollWindow(hovered: nil)
    var tileMarks: [NSView] = []
    marks(winA.contentView!, &tileMarks)
    let cards5 = tileMarks.map { $0.convert($0.bounds, to: nil) }.filter { $0.width == QCAttachRow.tile && $0.height == QCAttachRow.tile }.sorted { $0.minX < $1.minX }
    check("attach row (scroll): five cards, scrolled to the end (the last card's ✕ room ends at the window's right edge)", cards5.count == 5 && abs(cards5[4].maxX - (400 - QCAttachRow.overhang)) < 3,
          "\(cards5.map { $0.minX })")
    winA.orderOut(nil)
    spin(0.5)
    if cards5.count == 5 {
        let spot = CGPoint(x: cards5[2].maxX, y: QCAttachRow.overhang)         // the middle card's ✕, in the row's space
        QCAttachHover.pointer = spot
        let winB = scrollWindow(hovered: five[2].id)
        let one = closesIn(winB)
        check("attach row (scroll): the middle card's ✕ is on its corner", one.count == 1 && abs(one[0].midX - spot.x) < 3, "\(one) \(spot)")
        if let r = one.first {
            clickIn(winB, NSPoint(x: r.midX, y: r.midY))
            check("attach row (scroll): the middle card is removed", fm.images.map(\.id) == [five[0], five[1], five[3], five[4]].map(\.id), "\(fm.images.count)")
            // the content shrinks and the row, at its end, slides the cards the other way: the card under the pointer is the one before
            let after = closesIn(winB)
            check("attach row (scroll): the ✕ is on the card under the still pointer, not the one that followed the removed one",
                  after.count == 1 && abs(after[0].midX - spot.x) < 3, "\(after) \(spot)")
            if let r2 = after.first {
                clickIn(winB, NSPoint(x: r2.midX, y: r2.midY))
                check("attach row (scroll): a second click there removes the card that is under the pointer (the second), not the one that followed",
                      fm.images.map(\.id) == [five[0], five[3], five[4]].map(\.id), "\(fm.images.count)")
            }
        }
        winB.orderOut(nil)
    }
    QCAttachHover.pointer = nil
}
