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
@testable import quick_ui

extension QCChipCell {
    /// The picture its chip stands for now.
    var picture: QCImage? { (source as? QCFieldAnchors)?.image(tag: chipTag) }
}
extension QCSentText {
    /// A message's words as its bubble draws them.
    static func text(_ question: String, images: [QCImage]) -> Text { QCSentLine.text(pieces(question, images: images)) }
}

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
    check("anchors: the chip's measures: a 19 pt pill in the field, 17 pt in a message (the operator's lower pills); the thumbnail 16 and 14, 1.5 pt in",
          QCChipLook.field.height == 19 && QCChipLook.sent.height == 17 && QCChipLook.field.thumb == 16 && QCChipLook.sent.thumb == 14
            && (QCChipLook.field.height - QCChipLook.field.thumb) / 2 == 1.5 && (QCChipLook.sent.height - QCChipLook.sent.thumb) / 2 == 1.5
            && QCChipLook.corner == 8 && QCChipLook.leading == 3 && QCChipLook.trailing == 8 && QCChipLook.gap == 6)

    // ── what the request holds, and the text rules the review asked for (no view) ───────────────────────────────────────
    do {
        func pic(_ w: Int, _ c: (CGFloat, CGFloat, CGFloat)) -> QCImage? { if case .success(let i) = QCImages.prepare(anchorPNG(w, 40, c)) { return i }; return nil }
        guard let p0 = pic(60, (0.9, 0.2, 0.2)), let p1 = pic(70, (0.2, 0.9, 0.2)) else { print("FAIL anchors: sample pictures"); exit(1) }
        let a = QCAnchorText.char(0), b = QCAnchorText.char(1)
        func blocks(_ ps: [QuickChatPart]) -> [[String: Any]] {
            let line = QuickChatParse.userLine(parts: ps)
            return (((try? JSONSerialization.jsonObject(with: line)) as? [String: Any])?["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
        }
        func whitespaceOnly(_ bs: [[String: Any]]) -> Bool {
            bs.contains { ($0["type"] as? String) == "text" && (($0["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        for (n, text) in ["x \(a) \(b)", "\(a)\n\(b)", "\(a) \(b)", "x\n\(a)\t \n\(b)\n"].enumerated() {
            let ps = QCAnchorText.parts(text, images: [p0, p1], files: [])
            let bs = blocks(ps)
            check("request: chips side by side send no whitespace-only text block (form \(n + 1) of 4)",
                  !whitespaceOnly(bs) && bs.filter { ($0["type"] as? String) == "image" }.count == 2, "\(bs.map { $0["type"] ?? "?" }) \(text.debugDescription)")
        }
        check("request: …the words before the first picture stay", blocks(QCAnchorText.parts("x \(a) \(b)", images: [p0, p1], files: [])).map { $0["type"] as? String ?? "?" } == ["text", "image", "text", "image"])
        let guarded = blocks([.text(" "), .attachment(.image(p0.payload)), .text("\n"), .attachment(.image(p1.payload)), .text("  ")])
        check("request: the engine itself drops a whitespace-only text part (a second guard)", guarded.map { $0["type"] as? String ?? "?" } == ["image", "image"], "\(guarded.map { $0["type"] ?? "?" })")
        check("request: …and a plain message of words alone is still a string", {
            let o = (try? JSONSerialization.jsonObject(with: QuickChatParse.userLine(parts: [.text("hello")]))) as? [String: Any]
            return (o?["message"] as? [String: Any])?["content"] as? String == "hello" }())
        // the labels: every picture is also text, "[Image N: name]", numbered in the order Claude gets them; the exact blocks
        if let q0 = pic(61, (0.1, 0.1, 0.9)), let q1 = pic(62, (0.1, 0.9, 0.1)), let q2 = pic(63, (0.9, 0.1, 0.1)) {
            for q in [q0, q1, q2] { q.name = "image.jpg" }          // three pasted pictures share a name: the number tells them apart
            func shapeOf(_ ps: [QuickChatPart]) -> [String] {
                ps.map {
                    switch $0 {
                    case .text(let s): return "T:" + s
                    case .attachment(.image(let i)): return "I:" + i.data.base64EncodedString()
                    case .attachment(.document(let d)): return "D:" + d.title
                    }
                }
            }
            func I(_ q: QCImage) -> String { "I:" + q.payload.data.base64EncodedString() }
            let c2 = QCAnchorText.char(2)
            check("labels: \"hi [a] [b] asdf\" is the words with each label where its chip stood, each followed by its picture",
                  shapeOf(QCAnchorText.parts("hi \(a) \(b) asdf", images: [q0, q1], files: [])) == ["T:hi [Image 1: image.jpg]", I(q0), "T: [Image 2: image.jpg]", I(q1), "T: asdf"])
            check("labels: a picture with no chip has a block of its label before it, after the words, numbered after the chipped ones",
                  shapeOf(QCAnchorText.parts("see \(b)", images: [q0, q1], files: [])) == ["T:see [Image 1: image.jpg]", I(q1), "T:[Image 2: image.jpg]", I(q0)])
            check("labels: a message with no chip keeps the pictures first, each after its label, then the words",
                  shapeOf(QCAnchorText.parts("hello", images: [q0, q1], files: [])) == ["T:[Image 1: image.jpg]", I(q0), "T:[Image 2: image.jpg]", I(q1), "T:hello"])
            check("labels: three pictures of one name are told apart by their numbers, in the order of the chips",
                  shapeOf(QCAnchorText.parts("x \(c2) y \(a) z \(b)", images: [q0, q1, q2], files: [])) == ["T:x [Image 1: image.jpg]", I(q2), "T: y [Image 2: image.jpg]", I(q0), "T: z [Image 3: image.jpg]", I(q1)])
            let pdf = QCFile(name: "report.pdf", style: .pdf, payload: QuickChatDocumentData(title: "report.pdf", source: .pdf(Data())), pages: 1, size: 10, detail: "1 page")
            check("labels: a file keeps its own title and no label (and goes where it did)",
                  shapeOf(QCAnchorText.parts("", images: [q0], files: [pdf])) == ["T:[Image 1: image.jpg]", I(q0), "D:report.pdf"])
            check("labels: the copy of a question has the same labels (Copy, Markdown)",
                  QCAnchorText.labelled("hi \(a) \(b) asdf", images: [q0, q1]) == "hi [Image 1: image.jpg] [Image 2: image.jpg] asdf"
                    && QCAnchorText.labelled("see \(c2)", images: [q0, q1, q2]) == "see [Image 1: image.jpg]"
                    && QCAnchorText.chiplessLabels("see \(b)", images: [q0, q1]) == ["[Image 2: image.jpg]"])
            let md = QuickChatMarkdown.chat([QuickChatExchange(question: "see [Image 1: image.jpg]", images: 2, answer: "ok", imageLabels: ["[Image 2: image.jpg]"])])
            check("labels: the chat as Markdown names the pictures with no chip by their labels, not \"[image]\"",
                  md.contains("[Image 2: image.jpg]") && !md.contains("[image]"), md)
        } else { check("labels: sample pictures", false) }
        let gone = QCAnchorText.parts("a \(QCAnchorText.char(3)) b", images: [p0, p1], files: [])
        check("request: a chip with no picture goes with a space beside it, so the sent words have no double space",
              gone.count == 5 && { if case .text("a b") = gone[4] { return true }; return false }(), "\(gone)")
        check("anchors: a chip with no picture is taken out of a message's text with its space (no double space)",
              QCAnchorText.resolved("a \(QCAnchorText.char(3)) b", count: 2) == "a b" && QCAnchorText.resolved("a \(a) b", count: 2) == "a \(a) b")
        check("anchors: Backspace on a trailing chip leaves the words alone: \"see [chip]\" is \"see\"",
              QCFieldAnchors.closedGap(old: "see \(a)", new: "see ") == NSRange(location: 3, length: 1)
                && QCFieldAnchors.closedGap(old: "\(a) see", new: " see") == NSRange(location: 0, length: 1)
                && QCFieldAnchors.closedGap(old: "a \(a) b", new: "a  b") == NSRange(location: 2, length: 1)
                && QCFieldAnchors.closedGap(old: "see \(a)", new: "see") == nil && QCFieldAnchors.closedGap(old: "ab", new: "a") == nil)
        check("anchors: a message's text read plain closes the gap of a chip with no picture (Copy, the Markdown copy)",
              QCAnchorText.plain("a \(QCAnchorText.char(3)) b \(a)", count: 2) { _ in "N.png" } == "a b N.png")
        let anyEvent: (NSEvent.EventType, Int, NSEvent.ModifierFlags) -> Bool = { QCTextView.isPlainClick($0, clickCount: $1, flags: $2) }
        check("anchors: a plain single click on a chip opens it, also with Caps Lock on; Shift, Control, Option, Command, a double click and a right click are the text view's",
              anyEvent(.leftMouseDown, 1, []) && anyEvent(.leftMouseDown, 1, .capsLock) && anyEvent(.leftMouseDown, 1, [.capsLock, .numericPad, .function])
                && !anyEvent(.leftMouseDown, 1, .shift) && !anyEvent(.leftMouseDown, 1, .control) && !anyEvent(.leftMouseDown, 1, .option)
                && !anyEvent(.leftMouseDown, 1, .command) && !anyEvent(.leftMouseDown, 2, []) && !anyEvent(.rightMouseDown, 1, []))
        check("anchors: text from outside is scrubbed of chip characters, nothing else touched",
              QCAnchorText.scrubbed("a \(a)\(b) b ü") == "a  b ü" && QCAnchorText.scrubbed("plain") == "plain")
        // a sent message's text and its copy
        check("send: a bubble holding chips is not selectable by the system (its Copy gives the names); plain text is",
              !QCSentText.selectable("a \(a) b") && QCSentText.selectable("a b"))
        func widthOf(_ t: Text) -> CGFloat {
            let r = ImageRenderer(content: t.font(.system(size: 14)).fixedSize()); r.scale = 1
            return r.cgImage.map { CGFloat($0.width) } ?? 0
        }
        let mark = widthOf(QCSentText.text("a \(a)\u{0301} b", images: [p0])), plainW = widthOf(Text("a  b"))
        check("send: a chip followed by a combining mark is still a chip in the bubble, the mark its words",
              mark > plainW + 60, "\(mark) vs \(plainW)")
        let one = QCSentText.chipImage(p0), two = QCSentText.chipImage(p0)
        check("send: a picture's chip image for the bubble is made once per picture and size", one === two)
        // the chat's own text: a message's chips are its pictures' indices
        let global = QCImages.prepare(anchorPNG(50, 40, (0.3, 0.3, 0.9)))
        if case .success(let g) = global, let t = g.tagForChip() {
            let local = QCAnchorText.localized("see \(QCAnchorText.char(t)) now", images: [p0, g])
            check("anchors: a message keeps its chips as the indices of its pictures", local == "see \(QCAnchorText.char(1)) now", local.debugDescription)
            let back = QCAnchorText.restored(local, images: [p0, g])
            check("anchors: …and a message taken back into the field gets each picture's tag again", back == "see \(QCAnchorText.char(t)) now" && g.anchorTag == t, back.debugDescription)
            g.releaseTag()
            check("anchors: a picture lets its chip character go back to the pool", g.anchorTag == nil)
        } else { check("anchors: sample picture for the tags", false) }
    }

    // ── the pills at their lower height: three pills over two lines, spaced and centred on the text (a picture of it) ───────
    do {
        func pic(_ w: Int, _ c: (CGFloat, CGFloat, CGFloat), _ name: String) -> QCImage? {
            guard case .success(let i) = QCImages.prepare(anchorPNG(w, 40, c)) else { return nil }
            i.name = name
            return i
        }
        let pm = QuickChatModel()
        guard let i0 = pic(80, (0.2, 0.4, 0.7), "screenshot.png"), let i1 = pic(90, (0.7, 0.3, 0.3), "image.png"), let i2 = pic(100, (0.3, 0.7, 0.3), "invoice-2026-12.png") else { print("FAIL pills: sample pictures"); exit(1) }
        pm.images = [i0, i1, i2]
        let ch = pm.images.compactMap { $0.tagForChip() }.map { QCAnchorText.char($0) }
        let text = "Compare \(ch[0]) with \(ch[1]) and tell me which of them is the right one \(ch[2]) please"
        let font = NSFont.systemFont(ofSize: 15)
        let view = QCTextView(frame: NSRect(x: 0, y: 0, width: 330, height: 120))
        _ = view.layoutManager          // the classic text system, as the field has it (asking for it is what picks it)
        view.isRichText = false
        view.drawsBackground = true
        view.backgroundColor = NSColor(QCColor.surface)          // the field box's colour, so the picture shows what the operator sees
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = true
        view.anchors = pm.anchors
        view.textStorage?.setAttributedString(QCAnchorText.attributed(text, attrs: [.font: font, .foregroundColor: NSColor(QCColor.text)], anchors: pm.anchors))
        if let lm = view.layoutManager, let tc = view.textContainer {
            lm.ensureLayout(for: tc)
            let used = lm.usedRect(for: tc)
            view.setFrameSize(NSSize(width: 330, height: ceil(used.height)))
            lm.ensureLayout(for: tc)
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                // the pills drawn, then where they are
                var cells: [(cell: QCChipCell, index: Int)] = []
                view.textStorage?.enumerateAttribute(.attachment, in: NSRange(location: 0, length: view.textStorage?.length ?? 0)) { v, r, _ in
                    if let c = (v as? NSTextAttachment)?.attachmentCell as? QCChipCell { cells.append((c, r.location)) }
                }
                let frames = cells.compactMap { $0.cell.lastFrame }
                check("pills: three pills are drawn, 19 pt high (the room around them 21)", frames.count == 3 && frames.allSatisfy { abs($0.height - 21) < 0.01 }, "\(frames)")
                let lines = Set(frames.map { Int($0.minY.rounded()) })
                check("pills: they stand on two lines at least (the text wraps)", lines.count >= 2, "\(lines.sorted())")
                // two pills on lines under each other keep a gap of at least 2 pt between their pills
                let sorted = frames.sorted { $0.minY < $1.minY }
                var gaps: [CGFloat] = []
                for (a, b) in zip(sorted, sorted.dropFirst()) where b.minY > a.maxY - 1 { gaps.append((b.minY + QCChipLook.vMargin) - (a.maxY - QCChipLook.vMargin)) }
                check("pills: the pills of two wrapped lines are at least 2 pt apart (they no longer touch)", !gaps.isEmpty && gaps.allSatisfy { $0 >= 2 }, "\(gaps)")
                // each pill's middle is the middle of its text line: neither raised nor sunk
                var worst: CGFloat = 0, checked = 0
                for (c, idx) in cells {
                    guard let f = c.lastFrame, let lm2 = view.layoutManager else { continue }
                    let frag = lm2.lineFragmentRect(forGlyphAt: lm2.glyphIndexForCharacter(at: idx), effectiveRange: nil)
                    // the line's baseline, read from a letter of the same line (the chip's own glyph is placed by its offset)
                    let ns = view.string as NSString
                    var letter: Int?
                    for d in [2, -2, 3, -3, 4, -4, 5, -5] {
                        let k = idx + d
                        guard k >= 0, k < ns.length, ns.character(at: k) != 0xFFFC, CharacterSet.letters.contains(UnicodeScalar(ns.character(at: k)) ?? " ") else { continue }
                        let g = lm2.glyphIndexForCharacter(at: k)
                        if lm2.lineFragmentRect(forGlyphAt: g, effectiveRange: nil) == frag { letter = g; break }
                    }
                    guard let lg = letter else { continue }
                    let baseline = frag.minY + lm2.location(forGlyphAt: lg).y
                    let textMid = baseline - (font.ascender + font.descender) / 2
                    worst = max(worst, abs(f.midY - textMid))
                    checked += 1
                }
                check("pills: the line's baseline was read for every pill", checked == 3, "\(checked)")
                check("pills: each pill is level with the middle of its text line (within 1 pt)", worst < 1, "\(worst)")
                if let dir = ProcessInfo.processInfo.environment["QC_PNG_DIR"] {
                    // on the field box's colour, at 3x
                    let scale: CGFloat = 3
                    let w = Int(view.bounds.width + 24) * Int(scale), h = Int(view.bounds.height + 20) * Int(scale)
                    if let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0), let g = NSGraphicsContext(bitmapImageRep: out) {
                        NSGraphicsContext.saveGraphicsState()
                        NSGraphicsContext.current = g
                        g.cgContext.scaleBy(x: scale, y: scale)
                        NSColor(QCColor.surface).setFill()
                        NSRect(x: 0, y: 0, width: CGFloat(w) / scale, height: CGFloat(h) / scale).fill()
                        rep.draw(in: NSRect(x: 12, y: 10, width: view.bounds.width, height: view.bounds.height))
                        NSGraphicsContext.restoreGraphicsState()
                        try? out.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("anchors-pills.png"))
                    }
                }
            } else { check("pills: the field drawn into a picture", false) }
        }
        pm.images = []
    }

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
        check("anchors: the chip is a 19 pt pill with 1 pt of room above and below, and about as wide as its parts need", c.cellSize().height == 21 && c.cellSize().width > 70 && c.cellSize().width <= 262, "\(c.cellSize())")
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
        let unlit = px(rep, f.midX, f.minY + QCChipLook.vMargin + 0.75)
        check("anchors: no pointer, no chip is lit", chips().allSatisfy { !$0.isLit } && m.anchors.lit == nil)
        tv.hoverChip(at: NSPoint(x: f.midX, y: f.midY))
        check("anchors: the pointer on a chip lights its picture (and so its card)", m.anchors.chipHover == one?.id && m.anchors.lit == one?.id, "\(String(describing: m.anchors.lit))")
        check("anchors: only that chip is lit", chips().filter(\.isLit).map { $0.picture?.id } == [one?.id], "")
        if let lit = drawn() {
            let ring = px(lit, f.midX, f.minY + QCChipLook.vMargin + 0.75)
            // the 1.5 pt ring in QCColor.soft (C2C0B6) at the pill's edge, which an unlit chip has not
            check("anchors: a lit chip is drawn with the ring", ring.map { abs($0.r - 0xC2) < 40 && abs($0.g - 0xC0) < 40 && $0.a > 200 } == true && unlit.map { $0.a < 200 || $0.r < 0xA0 } == true,
                  "\(String(describing: ring)) vs \(String(describing: unlit))")
        }
        // the card: the row drawn with the ring
        func rowRing(_ lit: Bool) -> Bool {
            QCAttachHover.forced = false; defer { QCAttachHover.forced = nil }
            m.anchors.chipHover = lit ? one?.id : nil
            let view = AttachRowOnModel(model: m).environment(\.qcRendering, true)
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
            let ring = px(lit, bf.midX, bf.minY + QCChipLook.vMargin + 0.75)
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

    // ── text from outside never brings a chip; a deleted lit chip leaves no light; ⌘Z never revives a chip of text that is gone ─
    putPNG(anchorPNG(200, 120, (0.5, 0.5, 0.2)))
    caret(0); tv.paste(nil); waitImages(1)
    if let pic = m.images.first, let t = pic.anchorTag {
        let own = QCAnchorText.tags(in: m.field)
        caret((m.field as NSString).length)
        board.clearContents()
        board.setString("x \(QCAnchorText.char(t)) y \(QCAnchorText.char((t + 1) % 32))", forType: .string)
        tv.paste(nil); spin(0.3)
        check("anchors: plain text that carries the chip character of a live picture is pasted without it: no second chip, the picture as it was",
              QCAnchorText.tags(in: m.field) == own && m.images.count == 1 && m.images.first === pic && m.field.contains("x") && m.field.contains("y") && chips().count == 1,
              "\(QCAnchorText.tags(in: m.field)) vs \(own) \(m.images.count) \(chips().count)")
        check("anchors: …and the field's text and the model's are the same", QCAnchorText.serialize(tv.textStorage!) == m.field && tv.string.utf16.count == m.field.utf16.count)
        m.quoteIntoField("quote \(QCAnchorText.char(t))"); spin(0.2)
        m.addDraft("link \(QCAnchorText.char(t))"); spin(0.2)
        check("anchors: a quote and a link's text bring no chip character either", QCAnchorText.tags(in: m.field) == own && m.images.count == 1, "\(QCAnchorText.tags(in: m.field))")
        // the lit chip is deleted: its card keeps no light
        m.anchors.chipHover = pic.id
        if let i = at(pic) {
            caret(i + 1)
            tv.deleteBackward(nil); spin(0.2)
            check("anchors: deleting the chip the pointer is on leaves nothing lit (the card's ring goes with it)", m.images.isEmpty && m.anchors.chipHover == nil && m.anchors.lit == nil,
                  "\(m.images.count) \(String(describing: m.anchors.chipHover))")
        } else { check("anchors: the chip is in the text", false) }
    } else { check("anchors: a picture pasted for the outside-text checks", false) }
    // chip A, a new chat, picture B (it has A's character back from the pool), ⌘Z twice: nothing is revived
    m.newChat(); spin(0.3)
    putPNG(anchorPNG(160, 100, (0.2, 0.7, 0.7)))
    caret(0); tv.paste(nil); waitImages(1)
    let tagA = m.images.first?.anchorTag
    if let pictureA = m.images.first { _ = QCSentText.chipImage(pictureA) }
    let heldBefore = QCSentText.cachedChips
    m.anchors.undoableText = "a mark left over"
    m.newChat(); spin(0.3)
    check("anchors: a new chat lets go of the bubbles' chip pictures (they hold thumbnails), and of a mark left on the field's undo",
          heldBefore > 0 && QCSentText.cachedChips == 0 && m.anchors.undoableText == nil, "\(heldBefore) → \(QCSentText.cachedChips)")
    check("anchors: a new chat clears the field's chips and its pictures", chips().isEmpty && m.images.isEmpty && !QCAnchorText.hasChips(m.field))
    putPNG(anchorPNG(90, 90, (0.9, 0.6, 0.1)))
    caret(0); tv.paste(nil); waitImages(1)
    check("anchors: the new picture B takes the character A had (the pool is only for the pictures in the field)", m.images.first?.anchorTag == tagA && chips().count == 1,
          "\(String(describing: m.images.first?.anchorTag)) vs \(String(describing: tagA))")
    tv.undoManager?.undo(); spin(0.2)
    tv.undoManager?.undo(); spin(0.2)
    check("anchors: ⌘Z after a new chat undoes only what was done since (B's own chip); the chip of A before it is not brought back as B",
          chips().isEmpty && m.images.isEmpty && !QCAnchorText.hasChips(m.field), "\(chips().count) \(m.images.count) \(m.field.debugDescription)")
    m.newChat(); spin(0.2)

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
        // (a sent message's chips are the indices of its own pictures, invoice 0 and screenshot 1; it holds no chip character of the pool)
        let l0 = QCAnchorText.char(0), l1 = QCAnchorText.char(1)
        check("send: the message is the user's, with its chips in the same places and the pictures behind them",
              (cm.queued.first?.question ?? cm.turns.first?.question) == "Compare \(l1) with \(l0) and tell me which is right"
                && cm.turns.first?.images.count == 2 && cm.field.isEmpty && cm.images.isEmpty, "\(cm.turns.first?.question.debugDescription ?? "-")")
        check("send: …and a sent message holds no chip character of the 32 (they went back to the pool)",
              cm.turns.first?.images.allSatisfy { $0.anchorTag == nil } == true, "")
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
              content.compactMap { $0["text"] as? String } == ["Compare [Image 1: screenshot.png]", " with [Image 2: invoice.png]", " and tell me which is right"],
              "\(content.compactMap { $0["text"] as? String })")
        // the same through the pure function, and the rules for a picture with no chip
        let imgs = cm.turns.first?.images ?? []
        let parts = QCAnchorText.parts("a \(l0) b", images: imgs, files: [])
        check("request: a picture with no chip goes after the words, behind the ones that have chips (the order attached), with its label before it",
              parts.count == 5 && { if case .text("a [Image 1: invoice.png]") = parts[0] { return true }; return false }() && { if case .attachment(.image(let i)) = parts[1] { return i == imgs[0].payload }; return false }()
                && { if case .text(" b") = parts[2] { return true }; return false }() && { if case .text("[Image 2: screenshot.png]") = parts[3] { return true }; return false }()
                && { if case .attachment(.image(let i)) = parts[4] { return i == imgs[1].payload }; return false }(), "\(parts.count)")
        let plainParts = QCAnchorText.parts("no chips here", images: imgs, files: [])
        check("request: with no chip in the text the line is as it always was, the pictures first and then the words, each picture after its label",
              plainParts.count == 5 && { if case .text("[Image 1: invoice.png]") = plainParts[0] { return true }; return false }()
                && { if case .text("[Image 2: screenshot.png]") = plainParts[2] { return true }; return false }()
                && { if case .text("no chips here") = plainParts[4] { return true }; return false }(), "\(plainParts.count)")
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
                  copied && board.string(forType: .string) == "Compare [Image 1: screenshot.png] with [Image 2: invoice.png] and tell me which is right" && board.data(forType: .png) == nil && board.data(forType: .tiff) == nil,
                  "\(String(describing: board.string(forType: .string)))")
        }
        cm.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── two chips side by side reach Claude with no whitespace-only text block ───────────────────────────────────────────
    do {
        let c = imageFixChat("anchors-ws"), cm = c.m
        func pics(_ n: Int) -> [QCImages.Source] { (0..<2).map { .data(anchorPNG(40 + n * 3 + $0, 30, (0.2 + 0.1 * CGFloat($0), 0.4, 0.6))) } }
        cm.field = "x "
        cm.anchors.selection = NSRange(location: 2, length: 0)
        c.attach(pics(0))
        let g = cm.images.compactMap(\.anchorTag).map { QCAnchorText.char($0) }
        check("request: two pictures put in at once stand side by side in the text, one space between", g.count == 2 && cm.field == "x \(g[0]) \(g[1])", cm.field.debugDescription)
        cm.send()
        spinUntil(40) { cm.turns.count == 1 && cm.turns[0].phase == .done }
        cm.field = ""
        cm.anchors.selection = NSRange(location: 0, length: 0)
        c.attach(pics(1))
        let h = cm.images.compactMap(\.anchorTag).map { QCAnchorText.char($0) }
        cm.field = h.count == 2 ? "\(h[0])\n\(h[1])" : ""
        cm.send()
        spinUntil(40) { cm.turns.count == 2 && cm.turns[1].phase == .done }
        spin(0.2)
        func shape(_ line: String) -> (types: [String], blank: Bool) {
            let bs = (((try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any])?["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            return (bs.map { $0["type"] as? String ?? "?" },
                    bs.contains { ($0["type"] as? String) == "text" && (($0["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        }
        let l = c.lines
        check("request: \"x [a] [b]\" goes as the words and two pictures, no whitespace-only text block", l.count == 2 && shape(l[0]).types == ["text", "image", "text", "image"] && !shape(l[0]).blank,
              "\(l.map(shape))")
        check("request: \"[a]\\n[b]\" goes as two labelled pictures and nothing else", l.count == 2 && shape(l[1]).types == ["text", "image", "text", "image"] && !shape(l[1]).blank, "\(l.map(shape))")
        cm.newChat(); cm.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── sent messages hold none of the 32 chip characters ────────────────────────────────────────────────────────────────
    do {
        let c = imageFixChat("anchors-pool"), cm = c.m
        for round in 0..<8 {
            c.attach((0..<5).map { .data(anchorPNG(30 + round * 5 + $0, 24, (0.3, 0.5 + 0.05 * CGFloat($0), 0.7))) })
            cm.send()
        }
        let sent = cm.turns.flatMap(\.images) + cm.queued.flatMap(\.images)
        check("pool: forty pictures in eight messages are sent (asked or queued) and none holds a chip character", sent.count == 40 && sent.allSatisfy { $0.anchorTag == nil }, "\(sent.count)")
        c.attach([.data(anchorPNG(99, 66, (0.8, 0.3, 0.3)))])
        check("pool: …and a new picture still gets its chip", cm.images.count == 1 && cm.images[0].anchorTag != nil && QCAnchorText.tags(in: cm.field).count == 1, "\(cm.images.count) \(QCAnchorText.tags(in: cm.field).count)")
        cm.newChat(); cm.shutdown(); try? FileManager.default.removeItem(at: c.dir)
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
        // a picture whose chip came back by ⌘Z but the chat already holds as many bytes as it can: the note says so
        cm.imageCap = 1
        let refused = tag.map { cm.pictureBackInText(tag: $0) }
        check("anchors: a chip brought back when the chat holds all it can is refused, with the chat-full note (not the five-a-message one)",
              refused == false && cm.imageNote == "This chat holds as many images as it can; start a new chat (⌘N) for more.", "\(String(describing: cm.imageNote))")
        cm.newChat(); cm.shutdown(); try? FileManager.default.removeItem(at: c.dir)
    }

    // ── spell check: macOS underlines a misspelled word in the field, never a chip or words still being dictated ────────
    m.newChat(); chat.hide(); chat.open(); spin(0.3)
    if let f = p.firstResponder as? QCTextView {
        let none = NSRange(location: NSNotFound, length: 0)
        f.pasteboard = board
        /// The words macOS marked as misspelled.
        func marked() -> [String] {
            guard let lm = f.layoutManager else { return [] }
            let ns = f.string as NSString, all = NSRange(location: 0, length: ns.length)
            var out: [String] = [], i = 0
            while i < ns.length {
                var r = NSRange()
                if lm.temporaryAttribute(.spellingState, atCharacterIndex: i, longestEffectiveRange: &r, in: all) != nil { out.append(ns.substring(with: r)) }
                i = max(NSMaxRange(r), i + 1)
            }
            return out
        }
        func put(_ s: String) { for c in s { f.insertText(String(c), replacementRange: none); spin(0.01) } }
        check("spelling: the field checks as you type and corrects nothing by itself", f.isContinuousSpellCheckingEnabled && !f.isAutomaticSpellingCorrectionEnabled)
        put("please read the wrold news ")
        spinUntil(8) { !marked().isEmpty }
        check("spelling: a misspelled word is marked, the others aren't, and the text stays as typed",
              marked() == ["wrold"] && m.field == "please read the wrold news ", "\(marked()) \(m.field.debugDescription)")
        putPNG(anchorPNG(120, 90, (0.5, 0.3, 0.6)))
        f.paste(nil)
        waitImages(1)
        put("and teh rest ")
        spinUntil(8) { marked().count > 1 }
        check("spelling: a picture's chip is never marked, the words around it are",
              marked() == ["wrold", "teh"] && QCAnchorText.hasChips(m.field), "\(marked()) \(m.field.debugDescription)")
        let before = marked()
        f.setMarkedText("blorft said ", selectedRange: NSRange(location: 12, length: 0), replacementRange: none)
        spin(0.8)
        check("spelling: words still being dictated are not marked", marked() == before, "\(marked())")
        f.unmarkText()
        spinUntil(8) { marked().contains("blorft") }
        check("spelling: …and are once they are committed", marked().contains("blorft"), "\(marked())")
        f.pasteboard = .general
    } else { check("spelling: the field has the keyboard", false) }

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
