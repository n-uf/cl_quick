// The attachment row's checks (Sources/ImageViews.swift, FileViews.swift): the cards' size and the row's one height, the ✕
// that is there only while a card is hovered (through state: QCAttachCard's environment override, no pointer), the "Remove"
// accessibility action, and the sent message's small tiles left at 44. Drawn offscreen (ImageRenderer, NSHostingView with no
// window): nothing is shown, no mouse, no key, no clipboard. With QC_PNG_DIR set it also writes a picture of the row.
//   (called from Checks/panel/main.swift)

import AppKit
import SwiftUI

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
    check("attach row: a thumbnail reaches a card on Retina: 448 px long side (a 16:9 picture's short side 252 ≥ 224)",
          QCImages.thumbnailPixels >= 360 && Int(a.thumbnail.size.height) >= 224, "\(QCImages.thumbnailPixels) \(a.thumbnail.size)")

    func height(_ m: QuickChatModel) -> CGFloat {
        let v = NSHostingView(rootView: QCAttachRow(model: m))
        return v.fittingSize.height
    }
    let m = QuickChatModel()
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
        let view = QCAttachRow(model: model).environment(\.qcRendering, true)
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
        check("attach row: the background reference is a flat grey", bg != nil && same(px(off, 430, 5), bg), "\(String(describing: bg))")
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
    let card = QCAttachCard(removeLabel: "Remove image", remove: { removed += 1 }) { Color.gray.frame(width: 112, height: 112) }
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
}
