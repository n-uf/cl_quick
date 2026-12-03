// Anchors: inline picture anchors. A picture attached to the message being written (pasted, dropped, from the camera key)
// keeps its card over the field and also gets a chip in the text at the caret: a small pill with the picture's own tiny
// thumbnail, its name and its size (docs/design/inline-picture-anchors-sketch.html, option A). The chip says where in the
// sentence the picture belongs; the message goes to Claude with the words and the pictures in that order.
//
// The chip is ONE character in the text. In the model's text (QuickChatModel.field, a turn's question) it is a
// noncharacter of the Unicode block U+FDD0–U+FDEF, one per picture (QCAnchorTags hands them out: 32 pictures alive at a
// time at most; a picture that finds none has no chip). In the field's text view it is the attachment character with a
// QCChipCell, which draws the pill. Both are one UTF-16 unit, so an offset is the same in either; the view converts at
// its edges (QCAnchorText.serialize / attributed) and nothing else in the app needs to know: the text moves between the
// field, the chat, the queue and a retry as the plain string it always was, and the pictures it names move with it.
//
// Incognito, like the pictures themselves: nothing here is written anywhere. A picture whose chip is deleted in the text
// leaves the field, and waits in memory (the stash) until the field is cleared, so ⌘Z, or a cut and a paste elsewhere,
// brings it back to the place it is put.

import AppKit
import SwiftUI
import cl_quick_ui

// MARK: - The characters

/// The chip characters: 32 noncharacters (U+FDD0–U+FDEF, set aside by Unicode for a program's own use, never in text a
/// person types or pastes). A picture takes one when its chip is first needed and gives it back when it is gone.
enum QCAnchorTags {
    static let first: UInt16 = 0xFDD0
    static let count = 32
    private static let lock = NSLock()
    private static var used = [Bool](repeating: false, count: count)

    static func take() -> Int? {
        lock.lock(); defer { lock.unlock() }
        guard let i = used.firstIndex(of: false) else { return nil }
        used[i] = true
        return i
    }
    static func release(_ tag: Int?) {
        guard let tag, tag >= 0, tag < count else { return }
        lock.lock(); used[tag] = false; lock.unlock()
    }
    /// How many are taken (a check).
    static var inUse: Int { lock.lock(); defer { lock.unlock() }; return used.filter { $0 }.count }
}

// MARK: - Text with chips

enum QCAnchorText {
    /// The chip's character in the model's text.
    static func char(_ tag: Int) -> String { String(utf16CodeUnits: [QCAnchorTags.first + UInt16(tag)], count: 1) }
    /// The tag a character stands for, or nil when it is no chip character.
    static func tag(of unit: UInt16) -> Int? {
        unit >= QCAnchorTags.first && unit < QCAnchorTags.first + UInt16(QCAnchorTags.count) ? Int(unit - QCAnchorTags.first) : nil
    }
    /// The chips in a text, in the order they stand (a picture's tag twice counts twice).
    static func tags(in s: String) -> [Int] { s.utf16.compactMap(tag(of:)) }
    static func hasChips(_ s: String) -> Bool { s.utf16.contains { tag(of: $0) != nil } }

    /// The text for reading (the pasteboard, the chat's Markdown, a copy): each chip is its picture's name, or nothing.
    /// With nothing, the chip goes with one of its two spaces, so the words close up (`removing`).
    /// `count`: a message's own text (its chips are indices of its `count` pictures): a chip past them goes with a space beside it.
    static func plain(_ s: String, count: Int? = nil, title: (Int) -> String?) -> String {
        guard hasChips(s) else { return s }
        let s = count.map { resolved(s, count: $0) } ?? s
        var out = ""
        for u in s.utf16 {
            if let t = tag(of: u) { out += title(t) ?? "" } else { out += String(utf16CodeUnits: [u], count: 1) }
        }
        return out
    }
    /// The text with no chips and no gap where they stood.
    static func stripped(_ s: String) -> String {
        var t = s
        for tag in Set(tags(in: s)) { t = removing(tag, from: t) }
        return t
    }

    /// `s` without the chip of `tag` (all of its places) and one space beside it: the one after it if there is one, else
    /// the one before, so "Compare [chip] with" closes up to "Compare with". Other neighbours stay as they are.
    static func removing(_ tag: Int, from s: String) -> String {
        let unit = QCAnchorTags.first + UInt16(tag)
        var u = Array(s.utf16)
        var i = 0
        while i < u.count {
            guard u[i] == unit else { i += 1; continue }
            if i + 1 < u.count, u[i + 1] == 0x20 { u.removeSubrange(i...(i + 1)) }
            else if i > 0, u[i - 1] == 0x20 { u.removeSubrange((i - 1)...i); i -= 1 }
            else { u.remove(at: i) }
        }
        return String(utf16CodeUnits: u, count: u.count)
    }

    /// `s` with chips for `tags` put in at `loc`: side by side with one space between, a space before the first when the
    /// character before is not white space, and one after the last when the character after is not. The caret ends right
    /// after the last chip.
    static func inserting(_ tags: [Int], into s: String, at loc: Int) -> (text: String, caret: Int) {
        guard !tags.isEmpty else { return (s, loc) }
        let ns = s as NSString
        let at = min(max(0, loc), ns.length)
        func space(_ unit: unichar) -> Bool {
            guard let scalar = UnicodeScalar(unit) else { return false }
            return CharacterSet.whitespacesAndNewlines.contains(scalar)
        }
        let lead = at > 0 && !space(ns.character(at: at - 1)) ? " " : ""
        let trail = at < ns.length && !space(ns.character(at: at)) ? " " : ""
        let chips = tags.map { char($0) }.joined(separator: " ")
        let piece = lead + chips + trail
        let text = ns.replacingCharacters(in: NSRange(location: at, length: 0), with: piece)
        return (text, at + (lead + chips).utf16.count)
    }

    // MARK: a message's own chips
    // In the field a chip's character is its picture's tag from the pool (32 at most, for the pictures in the field). A message
    // that is sent keeps no tag: its chips are the indices (0…4) of its pictures in the message, in the same character range, so
    // a sent message holds nothing of the pool (`localized`, when the field is taken) and goes back into the field with fresh
    // tags when it is taken back (`restored`).

    /// A text with every chip character taken out, no gap closed (text that comes in from outside: a selection, a link).
    static func scrubbed(_ s: String) -> String {
        guard hasChips(s) else { return s }
        let u = s.utf16.filter { tag(of: $0) == nil }
        return String(utf16CodeUnits: Array(u), count: u.count)
    }

    /// The field's text as a message's own: each chip is the index of its picture in `images`; a chip with no picture goes (with
    /// a space beside it).
    static func localized(_ s: String, images: [QCImage]) -> String {
        guard hasChips(s) else { return s }
        var index: [Int: Int] = [:]
        for (i, img) in images.enumerated() { if let g = img.anchorTag { index[g] = i } }
        var t = s
        for g in Set(tags(in: s)) where index[g] == nil { t = removing(g, from: t) }
        let u = t.utf16.map { x -> UInt16 in tag(of: x).flatMap { index[$0] }.map { QCAnchorTags.first + UInt16($0) } ?? x }
        return String(utf16CodeUnits: u, count: u.count)
    }

    /// A message's text as the field's again: each chip takes its picture's tag (the picture is given one); a chip with no
    /// picture, or when the pool has none left, goes with a space beside it.
    static func restored(_ s: String, images: [QCImage]) -> String {
        guard hasChips(s) else { return s }
        var global: [Int: Int] = [:]
        var t = s
        for i in Set(tags(in: s)) {
            if i < images.count, let g = images[i].tagForChip() { global[i] = g } else { t = removing(i, from: t) }
        }
        let u = t.utf16.map { x -> UInt16 in tag(of: x).flatMap { global[$0] }.map { QCAnchorTags.first + UInt16($0) } ?? x }
        return String(utf16CodeUnits: u, count: u.count)
    }

    /// A message's text without the chips that have no picture (an index past the pictures it has), a space going with each.
    static func resolved(_ s: String, count: Int) -> String {
        var t = s
        for i in Set(tags(in: s)) where i >= count { t = removing(i, from: t) }
        return t
    }

    /// The name of picture `i` of a message, for its text read plain.
    static func title(_ i: Int, in images: [QCImage]) -> String? { images.indices.contains(i) ? images[i].title : nil }

    /// What the message is, in the order it is sent (QuickChatPart): with no chip, the attachments and then the words, as it
    /// has always been; with chips (indices into `images`, `localized`), the words and the pictures where their chips stand
    /// (a picture's first chip only), then the pictures with no chip and the files, in the order they were attached. A run of
    /// white space alone between two chips is no block: the API takes no empty text.
    ///
    /// Every picture carries its label as text, "[Image N: name]", so Claude can tie the words to the picture and refer back to
    /// it (pictures may share a name, the number tells them apart). N counts the message's pictures in the order Claude gets them:
    /// the ones with a chip in chip order, then the others. A chip's label stands in the words where the chip stood, right before
    /// its picture; any other picture has a block of its label right before it. Files carry their name already (their title).
    static func parts(_ text: String, images: [QCImage], files: [QCFile]) -> [QuickChatPart] {
        let text = resolved(text, count: images.count)
        guard hasChips(text) else {
            return tail(images: images, files: files, firstNumber: 1) + (text.isEmpty ? [] : [.text(text)])
        }
        // the number of each chipped picture, by its first chip
        var number: [Int: Int] = [:]
        for u in text.utf16 { if let i = tag(of: u), number[i] == nil { number[i] = number.count + 1 } }
        var out: [QuickChatPart] = []
        var run: [UInt16] = []
        var placed = Set<Int>()
        func flush() {
            let s = String(utf16CodeUnits: run, count: run.count)
            if !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { out.append(.text(s)) }
            run = []
        }
        for u in text.utf16 {
            if let i = tag(of: u) {
                // a second chip of a picture that is placed already: nothing
                guard placed.insert(i).inserted else { continue }
                run += Array(label(number[i] ?? 0, images[i]).utf16)
                flush()
                out.append(.attachment(.image(images[i].payload)))
            } else { run.append(u) }
        }
        flush()
        let rest = images.enumerated().filter { !placed.contains($0.offset) }.map(\.element)
        out += tail(images: rest, files: files, firstNumber: number.count + 1)
        return out
    }

    /// "[Image 2: invoice.png]": a picture's label for Claude, and for the copy of a question.
    static func label(_ n: Int, _ img: QCImage) -> String { "[Image \(n): \(img.title.replacingOccurrences(of: "\n", with: " "))]" }

    /// Pictures that have no chip (their label in a text block before each) and the files, in the order they were attached; the
    /// pictures are numbered from `firstNumber` in that order.
    static func tail(images: [QCImage], files: [QCFile], firstNumber: Int) -> [QuickChatPart] {
        var all: [(order: Int, at: Int, image: QCImage?, file: QCFile?)] = []
        for (i, img) in images.enumerated() { all.append((img.order, i, img, nil)) }
        for (i, f) in files.enumerated() { all.append((f.order, images.count + i, nil, f)) }
        var n = firstNumber
        var out: [QuickChatPart] = []
        for e in all.sorted(by: { ($0.order, $0.at) < ($1.order, $1.at) }) {
            if let img = e.image { out += [.text(label(n, img)), .attachment(.image(img.payload))]; n += 1 }
            else if let f = e.file { out.append(.attachment(.document(f.payload))) }
        }
        return out
    }

    /// A message's text for reading (the Copy key, the chat as Markdown) as Claude had it: each chip is its picture's label,
    /// "[Image N: name]", numbered as `parts` numbers it. A chip with no picture goes with a space beside it.
    static func labelled(_ text: String, images: [QCImage]) -> String {
        let text = resolved(text, count: images.count)
        guard hasChips(text) else { return text }
        var number: [Int: Int] = [:]
        for u in text.utf16 { if let i = tag(of: u), number[i] == nil { number[i] = number.count + 1 } }
        var out = "", seen = Set<Int>()
        var run: [UInt16] = []
        func flush() { out += String(utf16CodeUnits: run, count: run.count); run = [] }
        for u in text.utf16 {
            if let i = tag(of: u) {
                guard seen.insert(i).inserted else { continue }
                flush(); out += label(number[i] ?? 0, images[i])
            } else { run.append(u) }
        }
        flush()
        return out
    }

    /// The labels of a message's pictures that have no chip in its text, numbered after the chipped ones: what the chat's
    /// Markdown puts after the words for them.
    static func chiplessLabels(_ text: String, images: [QCImage]) -> [String] {
        let text = resolved(text, count: images.count)
        let chipped = Set(tags(in: text))
        var n = chipped.count + 1
        var out: [String] = []
        for (i, img) in images.enumerated().sorted(by: { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }) where !chipped.contains(i) {
            out.append(label(n, img)); n += 1
        }
        return out
    }

    // MARK: in the text view

    /// The text view's storage as the model holds it: each chip attachment as its chip character.
    static func serialize(_ storage: NSTextStorage) -> String {
        var found = false
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { v, _, stop in
            if v is NSTextAttachment { found = true; stop.pointee = true }
        }
        guard found else { return storage.string }
        var u = Array(storage.string.utf16)
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { v, r, _ in
            guard let a = v as? NSTextAttachment, let cell = a.attachmentCell as? QCChipCell else { return }
            for i in r.location..<(r.location + r.length) { u[i] = QCAnchorTags.first + UInt16(cell.chipTag) }
        }
        return String(utf16CodeUnits: u, count: u.count)
    }

    /// `s` as the text view holds it: each chip character an attachment with its cell, the rest plain with `attrs`. A chip
    /// character with no picture behind it (`anchors.image` finds none) is left out.
    static func attributed(_ s: String, attrs: [NSAttributedString.Key: Any], anchors: QCFieldAnchors?) -> NSAttributedString {
        guard hasChips(s) else { return NSAttributedString(string: s, attributes: attrs) }
        let out = NSMutableAttributedString()
        var run: [UInt16] = []
        func flush() {
            if !run.isEmpty { out.append(NSAttributedString(string: String(utf16CodeUnits: run, count: run.count), attributes: attrs)); run = [] }
        }
        for u in s.utf16 {
            if let t = tag(of: u) {
                flush()
                guard let anchors, anchors.image(tag: t) != nil else { continue }
                out.append(chip(t, anchors: anchors, attrs: attrs))
            } else { run.append(u) }
        }
        flush()
        return out
    }

    /// One chip as an attributed character.
    static func chip(_ tag: Int, anchors: QCFieldAnchors?, attrs: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let a = NSTextAttachment()
        a.attachmentCell = QCChipCell(tag: tag, anchors: anchors)
        let s = NSMutableAttributedString(attachment: a)
        s.addAttributes(attrs.filter { $0.key != .attachment }, range: NSRange(location: 0, length: s.length))
        return s
    }
}

// MARK: - The field's anchors: what the text view and the model share

/// What the typing field and the model share about chips: where the caret is (a picture lands at it), which picture is lit by
/// the pointer on either its card or its chip, the pictures whose chip was deleted (for ⌘Z and a paste elsewhere), and the
/// two ways round: the text changed (a chip deleted or brought back) and a picture changed (removed, drawn on).
final class QCFieldAnchors: ObservableObject {
    weak var model: QuickChatModel?
    /// Where the caret is in the field (UTF-16 offsets in the model's text), as the text view last said.
    var selection = NSRange(location: 0, length: 0)
    /// Where the field puts the caret on its next update (a chip was put in at the caret: the caret goes after it).
    var caretRequest: Int?
    /// The text the model has just set by putting a chip in or taking one out (a picture landed, the ✕): when the field is
    /// brought to exactly this text it makes the change as an edit in place, so ⌘Z undoes it. Any other change of the text from
    /// the model (a send, a new chat, a recalled message) sets the text anew and clears the field's undo stack: nothing of it may
    /// be undone into text that is not there. Tied to the text, so a mark left over can never carry to a later, other change.
    var undoableText: String?
    /// The pointer is on this picture's card in the row / on its chip in the text. Either lights both (QCAttachRow, the chip).
    @Published var rowHover: UUID?
    @Published var chipHover: UUID?
    var lit: UUID? { rowHover ?? chipHover }
    /// Opens a picture in the viewer (the card's own press does the same).
    var open: (QCImage) -> Void = { _ in }
    /// The pictures whose chip was deleted from the text (and the ones the ✕ removed): kept in memory for ⌘Z and for a paste
    /// of the cut chip, until the field is cleared. Oldest first.
    private(set) var stash: [QCImage] = []

    /// The picture a chip stands for: one in the field, else one in the stash (a chip brought back by ⌘Z is drawn before the
    /// picture is).
    func image(tag: Int) -> QCImage? {
        model?.images.first { $0.anchorTag == tag } ?? stash.first { $0.anchorTag == tag }
    }
    func image(id: UUID) -> QCImage? { model?.images.first { $0.id == id } }

    func keep(_ img: QCImage) {
        stash.removeAll { $0 === img }
        if img.anchorTag != nil { stash.append(img) }
    }
    func forget() { stash = [] }
    func unstash(_ img: QCImage) { stash.removeAll { $0 === img } }

    /// Chips for pictures that just landed in the field, at the caret; the caret goes after the last.
    func insertChips(for images: [QCImage]) {
        guard let model else { return }
        let tags = images.compactMap { $0.tagForChip() }
        guard !tags.isEmpty else { return }
        let r = QCAnchorText.inserting(tags, into: model.field, at: selection.location)
        undoableText = r.text
        model.field = r.text
        selection = NSRange(location: r.caret, length: 0)
        caretRequest = r.caret
    }

    /// What the text view's edit did to the chips, called after it has changed the model's text from `old` to `new`:
    /// a chip that went takes its picture out of the field (and into the stash); one that came back (⌘Z, a paste of a cut
    /// chip) brings its picture back from there, and goes again when the picture can't (no room) or isn't known. Returns the
    /// ranges of `new` the text view should delete: those chips, and the space left double where a chip was taken out.
    func textEdited(old: String, new: String) -> [NSRange] {
        guard let model else { return [] }
        let before = Set(QCAnchorText.tags(in: old)), after = Set(QCAnchorText.tags(in: new))
        var fix: [NSRange] = []
        for gone in before.subtracting(after).sorted() { model.pictureLeftText(tag: gone) }
        for back in after.subtracting(before).sorted() {
            if !model.pictureBackInText(tag: back) {
                let u = QCAnchorTags.first + UInt16(back)
                var i = 0
                for x in new.utf16 { if x == u { fix.append(NSRange(location: i, length: 1)) }; i += 1 }
            }
        }
        if !before.subtracting(after).isEmpty, let r = Self.closedGap(old: old, new: new) { fix.append(r) }
        return fix
    }

    /// A deletion that took a chip left a space too many where it stood: two spaces side by side (the second goes), one at the
    /// end of the text ("see [chip]" is "see" again) or one at its start. The range in `new`, or nil.
    static func closedGap(old: String, new: String) -> NSRange? {
        let o = old as NSString, n = new as NSString
        guard n.length < o.length else { return nil }
        var p = 0
        while p < n.length, p < o.length, o.character(at: p) == n.character(at: p) { p += 1 }
        // (the deletion's start, a chip's; the text after it is the same in both)
        guard p < o.length, QCAnchorText.tag(of: o.character(at: p)) != nil else { return nil }
        if p == n.length { return p > 0 && n.character(at: p - 1) == 0x20 ? NSRange(location: p - 1, length: 1) : nil }
        if p == 0 { return n.character(at: 0) == 0x20 ? NSRange(location: 0, length: 1) : nil }
        guard n.character(at: p - 1) == 0x20, n.character(at: p) == 0x20 else { return nil }
        return NSRange(location: p, length: 1)
    }
}

// MARK: - The chip

/// The chip's measures and look: the sketch's, read from the app's own tokens.
struct QCChipLook {
    /// The pill: 19 pt in the field (15 pt text), 17 pt in a sent message (14 pt text); the thumbnail 1.5 pt in from its edge.
    let height: CGFloat
    let thumb: CGFloat
    let thumbCorner: CGFloat
    /// A little room above and below the pill, in the line: pills on two wrapped lines never touch.
    static let vMargin: CGFloat = 1
    /// What the pill and its room take in the line.
    var cellHeight: CGFloat { height + 2 * Self.vMargin }
    /// How far the room's bottom hangs below the baseline of `fontSize` text, so the pill's middle is level with the middle of
    /// the text line (its ascent and descent): neither raised nor sunk.
    func drop(fontSize: CGFloat) -> CGFloat {
        let f = NSFont.systemFont(ofSize: fontSize)
        return cellHeight / 2 - (f.ascender + f.descender) / 2
    }
    static let corner: CGFloat = 8
    static let leading: CGFloat = 3
    static let trailing: CGFloat = 8
    static let gap: CGFloat = 6
    /// The room beside the pill, to the text around it.
    static let margin: CGFloat = 1
    static let maxWidth: CGFloat = 260
    static let field = QCChipLook(height: 19, thumb: 16, thumbCorner: 4)
    static let sent = QCChipLook(height: 17, thumb: 14, thumbCorner: 3)

    static let nameFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    static let sizeFont = NSFont.systemFont(ofSize: 11)

    /// What the chip's pill is made of for one picture: its name, cut in the middle when it is too long for the pill (so the
    /// extension stays), and its size.
    struct Words { let name: String; let size: String; let nameWidth: CGFloat; let sizeWidth: CGFloat }
    func words(title: String, size: String) -> Words {
        func width(_ s: String, _ f: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f]).width) }
        let sizeW = width(size, Self.sizeFont)
        let room = Self.maxWidth - Self.leading - thumb - Self.gap - Self.gap - sizeW - Self.trailing - 2 * Self.margin
        let name = Self.cut(title, fitting: room) { width($0, Self.nameFont) }
        return Words(name: name, size: size, nameWidth: width(name, Self.nameFont), sizeWidth: sizeW)
    }
    func width(_ w: Words) -> CGFloat {
        Self.leading + thumb + Self.gap + w.nameWidth + Self.gap + w.sizeWidth + Self.trailing + 2 * Self.margin
    }

    /// `name` cut in the middle until it fits (the start and the end stay, so the extension does).
    static func cut(_ name: String, fitting room: CGFloat, width: (String) -> CGFloat) -> String {
        guard width(name) > room else { return name }
        let chars = Array(name)
        var head = chars.count / 2, tail = chars.count - head
        while head + tail > 2 {
            // the end keeps more than the start while it is cut: the extension is what tells the kind
            if head >= tail { head -= 1 } else { tail -= 1 }
            let s = String(chars.prefix(head)) + "…" + String(chars.suffix(tail))
            if width(s) <= room { return s }
        }
        return "…"
    }

    /// Draws the pill into `frame` (the cell's frame, margin included) in the current graphics context, whose y runs
    /// down when `flipped`.
    func draw(in frame: NSRect, words w: Words, image: NSImage?, lit: Bool, flipped: Bool) {
        let pill = frame.insetBy(dx: Self.margin, dy: Self.vMargin)
        let shape = NSBezierPath(roundedRect: pill, xRadius: Self.corner, yRadius: Self.corner)
        NSColor(lit ? QCCornerKeyStyle.litFill : QCColor.hover).setFill()
        shape.fill()
        // the hairline, and while lit the 1.5 pt ring, both inside the pill's edge
        let line = NSBezierPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), xRadius: Self.corner - 0.5, yRadius: Self.corner - 0.5)
        line.lineWidth = 1
        NSColor(QCColor.line).setStroke()
        line.stroke()
        if lit {
            let ring = NSBezierPath(roundedRect: pill.insetBy(dx: 0.75, dy: 0.75), xRadius: Self.corner - 0.75, yRadius: Self.corner - 0.75)
            ring.lineWidth = 1.5
            NSColor(QCColor.soft).setStroke()
            ring.stroke()
        }
        let ty = pill.minY + (pill.height - thumb) / 2
        let t = NSRect(x: pill.minX + Self.leading, y: ty, width: thumb, height: thumb)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: t, xRadius: thumbCorner, yRadius: thumbCorner).addClip()
        if let image, image.size.width > 0, image.size.height > 0 {
            // filled into the square, cropped (as the card does)
            let k = max(thumb / image.size.width, thumb / image.size.height)
            let src = NSSize(width: thumb / k, height: thumb / k)
            let from = NSRect(x: (image.size.width - src.width) / 2, y: (image.size.height - src.height) / 2, width: src.width, height: src.height)
            image.draw(in: t, from: from, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        } else {
            NSColor(QCColor.line).setFill(); t.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let edge = NSBezierPath(roundedRect: t.insetBy(dx: 0.25, dy: 0.25), xRadius: thumbCorner, yRadius: thumbCorner)
        edge.lineWidth = 0.5
        NSColor.white.withAlphaComponent(0.24).setStroke()
        edge.stroke()
        let nameAttrs: [NSAttributedString.Key: Any] = [.font: Self.nameFont, .foregroundColor: NSColor(QCColor.text)]
        let sizeAttrs: [NSAttributedString.Key: Any] = [.font: Self.sizeFont, .foregroundColor: NSColor(QCColor.muted)]
        let nameX = t.maxX + Self.gap
        func y(_ f: NSFont) -> CGFloat { pill.minY + (pill.height - f.boundingRectForFont.height) / 2 }
        (w.name as NSString).draw(at: NSPoint(x: nameX, y: y(Self.nameFont)), withAttributes: nameAttrs)
        (w.size as NSString).draw(at: NSPoint(x: nameX + w.nameWidth + Self.gap, y: y(Self.sizeFont)), withAttributes: sizeAttrs)
    }

    /// The chip as a picture, for a sent message's text (SwiftUI's Text takes an image in the line), drawn in the dark look.
    func image(title: String, size: String, thumbnail: NSImage?) -> NSImage {
        let w = words(title: title, size: size)
        let frame = NSRect(x: 0, y: 0, width: width(w), height: cellHeight)
        let img = NSImage(size: frame.size, flipped: true) { r in
            NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
                self.draw(in: r, words: w, image: thumbnail, lit: false, flipped: true)
            }
            return true
        }
        return img
    }
}

/// The chip in the field's text: draws the pill and says how big it is. The picture is looked up as it is drawn (the model's
/// own, or the stash's), so a picture drawn on in the viewer shows its new size and thumbnail.
final class QCChipCell: NSTextAttachmentCell {
    /// The picture's chip character (QCAnchorTags); NSCell has a `tag` of its own.
    let chipTag: Int
    weak var anchors: QCFieldAnchors?
    /// Where it was last drawn, in its text view's own space (top left origin): where a pointer is on it.
    private(set) var lastFrame: NSRect?
    /// The size the text view last laid it out at (QCTextField refreshes a chip whose size changed).
    var sizeShown: NSSize?
    private let look = QCChipLook.field

    init(tag: Int, anchors: QCFieldAnchors?) {
        self.chipTag = tag; self.anchors = anchors
        super.init(imageCell: nil)
    }
    required init(coder: NSCoder) { fatalError("QCChipCell is made in code") }

    var picture: QCImage? { anchors?.image(tag: chipTag) }
    var isLit: Bool { picture.map { $0.id == anchors?.lit } ?? false }
    private var words: QCChipLook.Words {
        let p = picture
        return look.words(title: p?.title ?? "image.png", size: p?.sizeText ?? "")
    }
    override func cellSize() -> NSSize { NSSize(width: look.width(words), height: look.cellHeight) }
    /// The pill sits a little below the baseline, so its middle is level with the middle of the 15 pt text line.
    override func cellBaselineOffset() -> NSPoint { NSPoint(x: 0, y: -look.drop(fontSize: 15)) }
    override func wantsToTrackMouse() -> Bool { false }
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        lastFrame = cellFrame
        look.draw(in: cellFrame, words: words, image: picture?.thumbnail, lit: isLit, flipped: controlView?.isFlipped ?? true)
    }
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int, layoutManager: NSLayoutManager) {
        draw(withFrame: cellFrame, in: controlView)
    }
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int) {
        draw(withFrame: cellFrame, in: controlView)
    }
}

// MARK: - A sent message's text

/// A message's question as it is shown in a bubble: its words, with a chip (20 pt, in the line) where each picture's chip stood.
enum QCSentText {
    /// `highlighted`: the question's attributed string with find's marks, when there are any (the same characters as `question`).
    /// The message's own chips are the indices of its `images` (QCAnchorText.localized).
    static func text(_ question: String, images: [QCImage], highlighted: AttributedString? = nil) -> Text {
        guard QCAnchorText.hasChips(question) else { return highlighted.map { Text($0) } ?? Text(question) }
        // (a chip with no picture goes with a space beside it; find's marks are by the text as it is, so they keep it whole)
        let question = highlighted == nil ? QCAnchorText.resolved(question, count: images.count) : question
        let attr = highlighted ?? AttributedString(question)
        var out = Text("")
        var placed = Set<Int>()
        var start = 0, n = 0
        func piece(_ from: Int, _ to: Int) {
            guard to > from else { return }
            let a = attr.index(attr.startIndex, offsetByCharacters: from), b = attr.index(attr.startIndex, offsetByCharacters: to)
            out = out + Text(AttributedString(attr[a..<b]))
        }
        for ch in question {
            // a chip is the first unit of its character; a combining mark after it joins it into one character, whose rest is words
            if let u = ch.utf16.first, let i = QCAnchorText.tag(of: u) {
                piece(start, n); start = n + 1
                if images.indices.contains(i), placed.insert(i).inserted {
                    out = out + Text(Image(nsImage: chipImage(images[i]))).baselineOffset(-QCChipLook.sent.drop(fontSize: 14))
                }
                if ch.utf16.count > 1 { out = out + Text(String(ch.unicodeScalars.dropFirst())) }
            }
            n += 1
        }
        piece(start, n)
        return out
    }

    /// The chip pictures made, by picture, name and size (drawn on the main thread; a few dozen at most are kept, then it starts
    /// over: a chip is a few KB).
    private static var chips: [String: NSImage] = [:]
    /// Lets go of every chip picture (their drawing handlers hold the pictures' thumbnails): a new chat, a chat left.
    static func forgetChips() { chips = [:] }
    /// How many chip pictures are held (a check).
    static var cachedChips: Int { chips.count }
    /// A picture's chip for a message's line, made once per picture and size.
    static func chipImage(_ img: QCImage) -> NSImage {
        let key = "\(img.id.uuidString)|\(img.title)|\(img.sizeText)"
        if let c = chips[key] { return c }
        let c = QCChipLook.sent.image(title: img.title, size: img.sizeText, thumbnail: img.thumbnail)
        if chips.count >= 64 { chips = [:] }
        chips[key] = c
        return c
    }

    /// Whether the bubble's text may be selected and copied by the system: not when it holds chips. SwiftUI would write the
    /// chip's picture (or the object character) with the words; a message with chips is copied by its Copy key, which gives the
    /// words with the pictures' names (QuickChatModel.copyQuestion).
    static func selectable(_ question: String) -> Bool { !QCAnchorText.hasChips(question) }
}

extension View {
    /// `.textSelection(.enabled)`, or `.disabled` (QCSentText.selectable).
    @ViewBuilder func qcSelectable(_ on: Bool) -> some View {
        if on { textSelection(.enabled) } else { textSelection(.disabled) }
    }
}
