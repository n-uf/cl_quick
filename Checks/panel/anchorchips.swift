// The inline picture anchors' checks (Sources/Anchors.swift, docs/design/inline-picture-anchors-sketch.html, option A): a picture
// pasted into the field gets its chip in the text at the caret (and keeps its card); two pictures stand in the order they were
// put; the pointer on a chip lights its card and the other way round (state and drawn pixels, no pointer); the ✕ takes the
// chip out and the text closes up; Backspace, Delete and a cut take the picture out; ⌘Z brings it back; a copy puts the words
// on the pasteboard and never a picture; the sent message keeps the chips in place; and the line to Claude holds the words and
// the pictures in the order written. Sample pictures drawn here, a pasteboard of this check's own (never the clipboard), the real
// panel opened the way the other checks open it (quiet: nothing on the screen, no key, no sound), no mouse.
//   (called from Checks/panel/main.swift)

import AppKit
import SwiftUI

/// A solid sample picture, PNG, drawn here.
func anchorPNG(_ w: Int, _ h: Int, _ c: (CGFloat, CGFloat, CGFloat)) -> Data {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                     isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return Data() }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: w, height: h).fill()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: CGFloat(w) * 0.3, y: CGFloat(h) * 0.3, width: CGFloat(h) * 0.4, height: CGFloat(h) * 0.4)).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:]) ?? Data()
}

@MainActor func anchorChecks() {
    let passedBefore = passed, failedBefore = failed
    guard let p = panel() else { print("FAIL anchors: the panel"); exit(1) }
    let m = chat.model
    let board = NSPasteboard(name: NSPasteboard.Name("cl-quick-anchors-check-\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    let tmpBefore = Set((try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? [])

    // ── the characters and the text rules (no view) ─────────────────────────────────────────────────────────────────────
    check("anchors: a chip is one UTF-16 unit, a Unicode noncharacter (U+FDD0…U+FDEF), 32 of them",
          QCAnchorText.char(0).utf16.count == 1 && QCAnchorText.char(0).utf16.first == 0xFDD0 && QCAnchorText.char(31).utf16.first == 0xFDEF && QCAnchorTags.count == 32)
    let c0 = QCAnchorText.char(0), c1 = QCAnchorText.char(1)
    check("anchors: a chip's place is found in the text, in order", QCAnchorText.tags(in: "a \(c1) b \(c0)") == [1, 0] && !QCAnchorText.hasChips("plain"))
    check("anchors: taking a chip out takes one space with it: the one after, else the one before, else none",
          QCAnchorText.removing(0, from: "Compare \(c0) with") == "Compare with" && QCAnchorText.removing(0, from: "Compare \(c0)") == "Compare"
            && QCAnchorText.removing(0, from: "\(c0) with") == "with" && QCAnchorText.removing(0, from: "a\(c0)b") == "ab")
    var r = QCAnchorText.inserting([0], into: "Compare with", at: 8)
    check("anchors: a chip put in before a word gets a space after it, the caret right after the chip", r.text == "Compare \(c0) with" && r.caret == 9, "\(r)")
    r = QCAnchorText.inserting([0, 1], into: "Compare", at: 7)
    check("anchors: put in after a word: a space before; two side by side with one space between; the caret after the last",
          r.text == "Compare \(c0) \(c1)" && r.caret == 11, "\(r)")
    r = QCAnchorText.inserting([0], into: "", at: 0)
    check("anchors: in an empty field the chip is alone", r.text == c0 && r.caret == 1)
    check("anchors: chips close up two spaces left by a deletion", QCFieldAnchors.closedGap(old: "a \(c0) b", new: "a  b") == NSRange(location: 2, length: 1))
    check("anchors: a long name is cut in the middle, the extension stays",
          QCChipLook.field.words(title: "a-very-long-screenshot-name-from-the-desktop-folder-2026-12-01-at-10.15.42.png", size: "1.5 MB").name.hasSuffix(".png")
            && QCChipLook.field.words(title: "a-very-long-screenshot-name-from-the-desktop-folder-2026-12-01-at-10.15.42.png", size: "1.5 MB").name.contains("…"))
    check("anchors: the chip's measures are the sketch's: 22 pt in the field, 20 pt in a message; the thumbnail 16 and 14",
          QCChipLook.field.height == 22 && QCChipLook.sent.height == 20 && QCChipLook.field.thumb == 16 && QCChipLook.sent.thumb == 14
            && QCChipLook.corner == 8 && QCChipLook.leading == 3 && QCChipLook.trailing == 8 && QCChipLook.gap == 6)

    // ── paste: the chip goes in at the caret, the card stays ────────────────────────────────────────────────────────────
    chat.hide(); m.newChat(); chat.open(); spin(0.5)
    guard let tv = p.firstResponder as? QCTextView else { print("FAIL anchors: the field has the keyboard"); exit(1) }
    tv.pasteboard = board
    func waitImages(_ n: Int, _ secs: TimeInterval = 8) {
        let end = Date().addingTimeInterval(secs)
        while (m.images.count != n || m.preparing != 0), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        spin(0.15)
    }
    func putPNG(_ d: Data) { board.clearContents(); board.setData(d, forType: .png) }
    func type(_ s: String) { tv.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1) }
    func caret(_ at: Int) { tv.setSelectedRange(NSRange(location: at, length: 0)); spin(0.05) }
    func chips() -> [QCChipCell] {
        var out: [QCChipCell] = []
        guard let st = tv.textStorage else { return out }
        st.enumerateAttribute(.attachment, in: NSRange(location: 0, length: st.length)) { v, _, _ in
            if let c = (v as? NSTextAttachment)?.attachmentCell as? QCChipCell { out.append(c) }
        }
        return out
    }
    func order() -> [UUID] { chips().compactMap { $0.picture?.id } }
    /// The text view drawn into a picture (also lays the chips out and tells them where they are).
    func drawn(_ scale: CGFloat = 2) -> NSBitmapImageRep? {
        tv.layoutManager?.ensureLayout(for: tv.textContainer!)
        guard let rep = tv.bitmapImageRepForCachingDisplay(in: tv.bounds) else { return nil }
        tv.cacheDisplay(in: tv.bounds, to: rep)
        return rep
    }
    func px(_ rep: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) -> (r: Int, g: Int, b: Int, a: Int)? {
        let k = CGFloat(rep.pixelsWide) / tv.bounds.width
        guard let c = rep.colorAt(x: Int(x * k), y: Int(y * k))?.usingColorSpace(.sRGB) else { return nil }
        return (Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()), Int((c.alphaComponent * 255).rounded()))
    }

    type("Compare with the other")
    check("anchors: the typed words are the model's text", m.field == "Compare with the other", m.field.debugDescription)
    caret(8)
    putPNG(anchorPNG(300, 200, (0.2, 0.4, 0.7)))
    tv.paste(nil)
    waitImages(1)
    let one = m.images.first
    check("anchors: a pasted picture still joins the card row", m.images.count == 1 && one != nil && m.preparing == 0, "\(m.images.count)")
    let tag1 = one?.anchorTag
    check("anchors: …and its chip is in the text at the caret, with a space after it (the next word follows)",
          tag1 != nil && m.field == "Compare " + QCAnchorText.char(tag1 ?? 0) + " with the other", m.field.debugDescription)
    check("anchors: the field shows it as one attachment character with a chip cell, in the same place",
          (tv.string as NSString).character(at: 8) == 0xFFFC && chips().count == 1 && chips().first?.picture === one && tv.string.utf16.count == m.field.utf16.count,
          tv.string.debugDescription)
    check("anchors: the caret ends right after the chip", tv.selectedRange() == NSRange(location: 9, length: 0), "\(tv.selectedRange())")
    check("anchors: the chip says the picture's name and size (a pasted picture is image.png)",
          one?.title == "image.png" && one?.sizeText.hasSuffix("KB") == true || one?.sizeText.hasSuffix(" B") == true, "\(String(describing: one?.title)) \(String(describing: one?.sizeText))")
    if let c = chips().first {
        check("anchors: the chip is 22 pt high and about as wide as its parts need", c.cellSize().height == 22 && c.cellSize().width > 70 && c.cellSize().width <= 262, "\(c.cellSize())")
    }

    // ── two pictures, in the order they were put ────────────────────────────────────────────────────────────────────────
    caret((m.field as NSString).length)
    putPNG(anchorPNG(400, 300, (0.7, 0.3, 0.3)))
    tv.paste(nil)
    waitImages(2)
    let two = m.images.count == 2 ? m.images[1] : nil
    let afterTwo = QCAnchorText.tags(in: m.field)
    check("anchors: a second picture is put at the end: its chip after the first's, one space between them from the word before",
          afterTwo == [tag1 ?? -1, two?.anchorTag ?? -2] && m.images.map(\.id) == [one?.id, two?.id].compactMap { $0 } && order() == m.images.map(\.id),
          "\(afterTwo) \(m.field.debugDescription)")
    caret(0)
    putPNG(anchorPNG(200, 200, (0.3, 0.7, 0.3)))
    tv.paste(nil)
    waitImages(3)
    let three = m.images.count == 3 ? m.images[2] : nil
    check("anchors: a third put at the start: its chip is first in the text, its card still last in the row",
          order() == [three?.id, one?.id, two?.id].compactMap { $0 } && m.images.map(\.id) == [one?.id, two?.id, three?.id].compactMap { $0 }, "\(order().count)")

    // ── the pointer pairs a card and its chip ───────────────────────────────────────────────────────────────────────────
    if let rep = drawn(), let a = chips().first(where: { $0.picture === one }), let f = a.lastFrame {
        let unlit = px(rep, f.midX, f.minY + 0.75)
        check("anchors: no pointer, no chip is lit", chips().allSatisfy { !$0.isLit } && m.anchors.lit == nil)
        tv.hoverChip(at: NSPoint(x: f.midX, y: f.midY))
        check("anchors: the pointer on a chip lights its picture (and so its card)", m.anchors.chipHover == one?.id && m.anchors.lit == one?.id, "\(String(describing: m.anchors.lit))")
        check("anchors: only that chip is lit", chips().filter(\.isLit).map { $0.picture?.id } == [one?.id], "")
        if let lit = drawn() {
            let ring = px(lit, f.midX, f.minY + 0.75)
            // the 1.5 pt ring in QCColor.soft (C2C0B6) at the pill's edge, which an unlit chip has not
            check("anchors: a lit chip is drawn with the ring", ring.map { abs($0.r - 0xC2) < 40 && abs($0.g - 0xC0) < 40 && $0.a > 200 } == true && unlit.map { $0.a < 200 || $0.r < 0xA0 } == true,
                  "\(String(describing: ring)) vs \(String(describing: unlit))")
        }
        // the card: the row drawn with the ring
        func rowRing(_ lit: Bool) -> Bool {
            QCAttachHover.forced = false; defer { QCAttachHover.forced = nil }
            m.anchors.chipHover = lit ? one?.id : nil
            let view = QCAttachRow(model: m).environment(\.qcRendering, true)
                .frame(width: 440, height: QCAttachRow.height, alignment: .topLeading).background(Color(white: 0.19)).environment(\.colorScheme, .dark)
            let rr = ImageRenderer(content: view); rr.scale = 1
            guard let cg = rr.cgImage, let c = NSBitmapImageRep(cgImage: cg).colorAt(x: 56, y: 13)?.usingColorSpace(.sRGB) else { return false }
            return abs(Int(c.redComponent * 255) - 0xC2) < 12 && abs(Int(c.greenComponent * 255) - 0xC0) < 12
        }
        check("anchors: the pointer on the chip gives its card the ring (just outside its top edge), the others' none",
              rowRing(true) && !rowRing(false))
        m.anchors.chipHover = nil
        tv.hoverChip(at: nil)
        // the other way: the pointer on a card (the row says so) lights its chip
        m.anchors.rowHover = two?.id
        check("anchors: the pointer on a card lights its chip", chips().filter(\.isLit).map { $0.picture?.id } == [two?.id] && m.anchors.lit == two?.id)
        if let b = chips().first(where: { $0.picture === two }), let _ = drawn(), let bf = b.lastFrame, let lit = drawn() {
            let ring = px(lit, bf.midX, bf.minY + 0.75)
            check("anchors: …drawn with the same ring", ring.map { abs($0.r - 0xC2) < 40 && $0.a > 200 } == true, "\(String(describing: ring))")
        }
        m.anchors.rowHover = nil
        check("anchors: the pointer gone, nothing is lit", chips().allSatisfy { !$0.isLit })
        // a click on a chip opens its picture in the viewer, as its card does
        var opened: [UUID] = []
        let realOpen = m.anchors.open
        m.anchors.open = { opened.append($0.id) }
        _ = drawn()
        let hit = tv.openChip(at: NSPoint(x: f.midX, y: f.midY))
        check("anchors: a click on a chip opens that picture in the viewer", hit && opened == [one?.id].compactMap { $0 }, "\(opened.count)")
        check("anchors: a click beside the chips opens nothing", !tv.openChip(at: NSPoint(x: f.maxX + 300, y: f.midY)) && opened.count == 1)
        m.anchors.open = realOpen
    } else { check("anchors: the chips are drawn (a picture of the field)", false) }
    if let dir = ProcessInfo.processInfo.environment["QC_PNG_DIR"], let rep = drawn(), let data = rep.representation(using: .png, properties: [:]) {
        try? data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("anchors-field.png"))
    }

    // ── ✕ on a card: the picture and its chip go, the text closes up; ⌘Z brings both back ───────────────────────────────
    let before = m.field
    if let t = one?.anchorTag, let o = one {
        m.removeImage(o.id); spin(0.2)
        check("anchors: ✕ takes the picture and its chip: the text closes up (no double space)",
              m.images.count == 2 && !m.field.utf16.contains(QCAnchorTags.first + UInt16(t)) && !m.field.contains("  ") && tv.string.utf16.count == m.field.utf16.count && chips().count == 2,
              "\(m.field.debugDescription) \(m.images.count)")
        check("anchors: …the field shows the same", QCAnchorText.serialize(tv.textStorage!) == m.field)
        tv.undoManager?.undo(); spin(0.2)
        check("anchors: ⌘Z after the ✕ puts the chip back and the picture with it, in its old place among the cards",
              m.images.count == 3 && m.images.map(\.id) == [one?.id, two?.id, three?.id].compactMap { $0 } && m.field == before, "\(m.images.count) \(m.field.debugDescription) vs \(before.debugDescription)")
    }

    // ── Backspace after a chip, Delete before it, a cut: the picture goes ───────────────────────────────────────────────
    func at(_ img: QCImage?) -> Int? {
        guard let st = tv.textStorage, let img else { return nil }
        var hit: Int?
        st.enumerateAttribute(.attachment, in: NSRange(location: 0, length: st.length)) { v, rg, _ in
            if let c = (v as? NSTextAttachment)?.attachmentCell as? QCChipCell, c.picture === img { hit = rg.location }
        }
        return hit
    }
    if let i = at(two), let img = two {
        caret(i + 1)
        tv.deleteBackward(nil); spin(0.2)
        check("anchors: Backspace right after a chip takes the picture and its card away, the text closing up",
              m.images.count == 2 && !m.images.contains { $0 === img } && !m.field.contains("  ") && chips().count == 2 && tv.string.utf16.count == m.field.utf16.count,
              "\(m.images.count) \(m.field.debugDescription)")
        tv.undoManager?.undo(); spin(0.2)
        check("anchors: ⌘Z brings the picture back with its chip", m.images.count == 3 && m.images.contains { $0 === img } && at(img) != nil && m.field == before,
              "\(m.images.count) \(m.field.debugDescription) vs \(before.debugDescription)")
    } else { check("anchors: the second chip is in the text", false) }
    if let i = at(three), let img = three {
        caret(i)
        tv.deleteForward(nil); spin(0.2)
        check("anchors: Delete right before a chip takes the picture and its card away", m.images.count == 2 && !m.images.contains { $0 === img } && chips().count == 2,
              "\(m.images.count) \(m.field.debugDescription)")
        tv.undoManager?.undo(); spin(0.2)
        check("anchors: …and ⌘Z brings it back", m.images.count == 3 && m.images.contains { $0 === img }, "\(m.images.count)")
    }
    // a cut of a selection that holds a chip, then a paste elsewhere: the picture's place moves
    if let i = at(one), let img = one {
        tv.setSelectedRange(NSRange(location: max(0, i - 3), length: 6)); spin(0.05)
        tv.cut(nil); spin(0.2)
        check("anchors: cutting a selection that holds a chip takes the picture away", m.images.count == 2 && !m.images.contains { $0 === img } && chips().count == 2, "\(m.images.count)")
        check("anchors: …the pasteboard holds the words (the picture's name in place of the chip) and the chips' own text, no picture",
              (board.string(forType: .string) ?? "").contains("image.png") && !QCAnchorText.hasChips(board.string(forType: .string) ?? "")
                && board.data(forType: .png) == nil && board.data(forType: .tiff) == nil && board.data(forType: .rtfd) == nil,
              "\(String(describing: board.types))")
        caret((m.field as NSString).length)
        tv.paste(nil); spin(0.3)
        check("anchors: pasting what was cut puts the chip and the picture back, at the new place (the end: after the other chips)",
              m.images.count == 3 && m.images.contains { $0 === img } && at(img).map { here in m.images.filter { $0 !== img }.allSatisfy { (at($0) ?? Int.max) < here } } == true,
              "\(m.images.count) \(m.field.debugDescription)")
    }

    // ── a copy: the words, never a picture; pasting cl_quick's own chip text never doubles a picture ─────────────────────
    tv.selectAll(nil); spin(0.05)
    board.clearContents()
    tv.copy(nil); spin(0.1)
    let types = board.types ?? []
    let plain = board.string(forType: .string) ?? ""
    check("anchors: copying text with chips puts plain text (each chip its picture's name) and no chip character on the pasteboard",
          plain.contains("image.png") && !QCAnchorText.hasChips(plain) && !plain.contains("\u{FFFC}"), plain.debugDescription)
    check("anchors: …and never image data of any kind (no PNG, TIFF, RTFD or attachment)",
          !types.contains(.png) && !types.contains(.tiff) && !types.contains(.rtfd) && !types.contains(.rtf) && board.data(forType: .png) == nil && board.data(forType: .tiff) == nil,
          "\(types.map(\.rawValue))")
    let nImages = m.images.count, nChips = QCAnchorText.tags(in: m.field).count
    caret((m.field as NSString).length)
    tv.paste(nil); spin(0.3)
    check("anchors: pasting that text into the field again attaches no picture and doubles none: the same pictures, each with one chip",
          m.images.count == nImages && Set(QCAnchorText.tags(in: m.field)).count == QCAnchorText.tags(in: m.field).count && QCAnchorText.tags(in: m.field).count == nChips,
          "\(m.images.count) \(QCAnchorText.tags(in: m.field).count)")
    check("anchors: the pasteboard of the check is the only one written (the clipboard is the suite's last check)", types.contains(.string))
    tv.selectAll(nil); tv.deleteBackward(nil); spin(0.2)
    check("anchors: deleting every chip in the text takes every picture away", m.images.isEmpty && chips().isEmpty, "\(m.images.count)")

    // ── the sent message: the chips where they were written; what Claude receives ───────────────────────────────────────
    // (a model of its own on the stand-in `claude`: its line is what was written to it)
    do {
        let c = imageFixChat("anchors-send"), cm = c.m
        let dir = c.dir.appendingPathComponent("pics")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fa = dir.appendingPathComponent("invoice.png"), fb = dir.appendingPathComponent("screenshot.png")
        try? anchorPNG(300, 200, (0.2, 0.4, 0.7)).write(to: fa); try? anchorPNG(200, 300, (0.7, 0.3, 0.3)).write(to: fb)
        cm.field = "Compare with and tell me which is right"
        cm.anchors.selection = NSRange(location: 8, length: 0)
        c.attach([.file(fa)])
        let t1 = cm.images.first?.anchorTag
        cm.anchors.selection = NSRange(location: (cm.field as NSString).range(of: " and").location, length: 0)
        c.attach([.file(fb)])
        let t2 = cm.images.count == 2 ? cm.images[1].anchorTag : nil
        let c1 = QCAnchorText.char(t1 ?? 0), c2 = QCAnchorText.char(t2 ?? 1)
        check("send: two files pasted in at two places: the chips are in the text there, named by their files",
              cm.images.map(\.title) == ["invoice.png", "screenshot.png"] && QCAnchorText.tags(in: cm.field) == [t1 ?? -1, t2 ?? -2]
                && cm.field == "Compare \(c1) with \(c2) and tell me which is right", cm.field.debugDescription)
        let sizes = cm.images.map(\.payload.data)
        // pictures put the other way round in the text than in the row: the second picture first
        cm.field = "Compare \(c2) with \(c1) and tell me which is right"
        cm.send()
        check("send: the message is the user's, with its chips in the same places and the pictures behind them",
              (cm.queued.first?.question ?? cm.turns.first?.question) == "Compare \(c2) with \(c1) and tell me which is right"
                && cm.turns.first?.images.count == 2 && cm.field.isEmpty && cm.images.isEmpty, "\(cm.turns.first?.question.debugDescription ?? "-")")
        spinUntil(40) { cm.turns.count == 1 && cm.turns[0].phase == .done }
        spin(0.2)
        let line = c.lines.first ?? ""
        let content = ((try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any]).flatMap { ($0["message"] as? [String: Any])?["content"] as? [[String: Any]] } ?? []
        let kinds = content.map { $0["type"] as? String ?? "?" }
        check("request: Claude receives words and pictures interleaved in the order written: words, picture, words, picture, words",
              kinds == ["text", "image", "text", "image", "text"], "\(kinds)")
        func b64(_ i: Int) -> String? { (content[safe: i]?["source"] as? [String: Any])?["data"] as? String }
        check("request: …the first picture is the second one attached (its chip came first), the second is the first",
              b64(1) == sizes[1].base64EncodedString() && b64(3) == sizes[0].base64EncodedString(), "")
        check("request: …and the words around them are as written, with no chip character in them",
              content.compactMap { $0["text"] as? String } == ["Compare ", " with ", " and tell me which is right"], "\(content.compactMap { $0["text"] as? String })")
        // the same through the pure function, and the rules for a picture with no chip
        let imgs = cm.turns.first?.images ?? []
        let parts = QCAnchorText.parts("a \(c1) b", images: imgs, files: [])
        check("request: a picture with no chip goes after the words, behind the ones that have chips (the order attached)",
              parts.count == 4 && { if case .text("a ") = parts[0] { return true }; return false }() && { if case .attachment(.image(let i)) = parts[1] { return i == imgs[0].payload }; return false }()
                && { if case .text(" b") = parts[2] { return true }; return false }() && { if case .attachment(.image(let i)) = parts[3] { return i == imgs[1].payload }; return false }(), "\(parts.count)")
        let plainParts = QCAnchorText.parts("no chips here", images: imgs, files: [])
        check("request: with no chip in the text the line is as it always was: the pictures first, then the words",
              plainParts.count == 3 && { if case .text("no chips here") = plainParts[2] { return true }; return false }(), "\(plainParts.count)")
        // the question in the chat: its chips in the bubble, in the same places (Text with the chips as images)
        if let turn = cm.turns.first {
            func width(_ t: Text) -> CGSize {
                let r = ImageRenderer(content: t.font(.system(size: 14)).foregroundColor(.white).fixedSize().padding(8).background(Color(white: 0.08)).environment(\.colorScheme, .dark))
                r.scale = 2
                return r.cgImage.map { CGSize(width: CGFloat($0.width) / 2, height: CGFloat($0.height) / 2) } ?? .zero
            }
            let withChips = width(QCSentText.text(turn.question, images: turn.images)), without = width(Text(QCAnchorText.stripped(turn.question)))
            // (SwiftUI's Text puts an image in the line at its own height: a line with a chip is some 10 pt taller than a plain one)
            check("send: the bubble's text shows the chips in line (wider than the words alone, still one line)",
                  withChips.width > without.width + 120 && withChips.height < without.height + 16 && withChips.height >= without.height, "\(withChips) vs \(without)")
            if let dir = ProcessInfo.processInfo.environment["QC_PNG_DIR"] {
                let r = ImageRenderer(content: QCSentText.text(turn.question, images: turn.images).font(.system(size: 14)).foregroundColor(.white).fixedSize().padding(.horizontal, 12).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(QCColor.bubble)).padding(10).background(QCColor.window).environment(\.colorScheme, .dark))
                r.scale = 3
                if let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("anchors-sent.png")) }
            }
            let realBoard = cm.pasteboard
            cm.pasteboard = board
            board.clearContents()
            let copied = cm.copyQuestion(of: turn)
            cm.pasteboard = realBoard
            check("send: copying the message gives its words with the picture names, no chip character and no picture",
                  copied && board.string(forType: .string) == "Compare screenshot.png with invoice.png and tell me which is right" && board.data(forType: .png) == nil && board.data(forType: .tiff) == nil,
                  "\(String(describing: board.string(forType: .string)))")
        }
        cm.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── a picture attached another way (the camera key lands as data with a name of its own) ─────────────────────────────
    do {
        let c = imageFixChat("anchors-camera"), cm = c.m
        cm.field = "See "
        cm.anchors.selection = NSRange(location: 4, length: 0)
        var found = QCImages.Found(sources: [.data(anchorPNG(120, 80, (0.4, 0.4, 0.8)))])
        found.dataName = "screenshot.png"
        var landed = false
        cm.attach(found) { landed = true }
        spinUntil(8) { landed }
        check("anchors: a picture taken with the camera key is named screenshot.png and has its chip at the caret, like a paste",
              cm.images.first?.title == "screenshot.png" && cm.field == "See " + QCAnchorText.char(cm.images.first?.anchorTag ?? 0) && cm.anchors.selection.location == 5,
              "\(cm.field.debugDescription) \(cm.anchors.selection)")
        let tag = cm.images.first?.anchorTag
        cm.removeImage(cm.images[0].id)
        check("anchors: …and the ✕ takes the chip with it, leaving the words", cm.field == "See" && cm.images.isEmpty && tag != nil, cm.field.debugDescription)
        cm.newChat(); cm.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── incognito: nothing written for the chips ────────────────────────────────────────────────────────────────────────
    let newTmp = Set((try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? []).subtracting(tmpBefore)
        .filter { ["png", "jpg", "jpeg", "tiff", "tif", "heic"].contains(($0 as NSString).pathExtension.lowercased()) }
    check("anchors: no picture file was made in the temp folder", newTmp.isEmpty, "\(newTmp)")

    tv.pasteboard = .general
    m.newChat(); chat.hide(); spin(0.2)
    print("  anchors: \(passed - passedBefore) of \(passed + failed - passedBefore - failedBefore) checks passed")
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
