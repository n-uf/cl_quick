// The UI module (Modules/quick_ui): the message field's text with pictures' chips in it. A chip is ONE character. In the app's text it is a
// noncharacter of the Unicode block U+FDD0–U+FDEF, one per picture (Sources/Anchors.swift hands them out); in the field's text view it is
// the attachment character with a QCChipCell, which draws the pill. Both are one UTF-16 unit, so an offset is the same in either; the view
// converts at its edges here (serialize, attributed), and the pictures themselves stay with the app (QCFieldChips).

import AppKit

/// What the field asks of the app about its chips. (The chips look up what they show here each time they are drawn.)
@preconcurrency @MainActor public protocol QCFieldChips: AnyObject {
    /// What the chip with this character (`tag`) shows; nil: it stands for no picture any more.
    func chip(_ tag: Int) -> QCChipValue?
    /// A press on the chip: its picture opens.
    func open(chip tag: Int)
    /// The picture whose chip the pointer is on.
    var chipHover: UUID? { get set }
    /// Where the caret is (UTF-16 offsets in the app's text), as the field last said, and where it goes at the field's next update.
    var selection: NSRange { get set }
    var caretRequest: Int? { get set }
    /// The text the app has just set by putting a chip in or taking one out: the field makes that change as an edit, so ⌘Z undoes it.
    var undoableText: String? { get set }
    /// The field changed the app's text from `old` to `new`: the ranges of `new` it should take out again.
    func textEdited(old: String, new: String) -> [NSRange]
    /// Told what to call when another chip is lit; what it gives back keeps that going.
    func followLit(_ changed: @escaping () -> Void) -> Any
}

public enum QCAnchorText {
    /// The chip characters: 32 noncharacters (U+FDD0–U+FDEF, set aside by Unicode for a program's own use, never in text a
    /// person types or pastes).
    public static let first: UInt16 = 0xFDD0
    public static let count = 32

    /// The chip's character in the app's text.
    public static func char(_ tag: Int) -> String { String(utf16CodeUnits: [first + UInt16(tag)], count: 1) }
    /// The tag a character stands for, or nil when it is no chip character.
    public static func tag(of unit: UInt16) -> Int? { unit >= first && unit < first + UInt16(count) ? Int(unit - first) : nil }
    /// The chips in a text, in the order they stand (a picture's tag twice counts twice).
    public static func tags(in s: String) -> [Int] { s.utf16.compactMap(tag(of:)) }
    public static func hasChips(_ s: String) -> Bool { s.utf16.contains { tag(of: $0) != nil } }

    /// The text for reading: each chip is its picture's name, or nothing.
    public static func plain(_ s: String, title: (Int) -> String?) -> String {
        guard hasChips(s) else { return s }
        var out = ""
        for u in s.utf16 {
            if let t = tag(of: u) { out += title(t) ?? "" } else { out += String(utf16CodeUnits: [u], count: 1) }
        }
        return out
    }

    // MARK: in the text view

    /// The text view's storage as the app holds it: each chip attachment as its chip character.
    public static func serialize(_ storage: NSTextStorage) -> String {
        var found = false
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { v, _, stop in
            if v is NSTextAttachment { found = true; stop.pointee = true }
        }
        guard found else { return storage.string }
        var u = Array(storage.string.utf16)
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { v, r, _ in
            guard let a = v as? NSTextAttachment, let cell = a.attachmentCell as? QCChipCell else { return }
            for i in r.location..<(r.location + r.length) { u[i] = first + UInt16(cell.chipTag) }
        }
        return String(utf16CodeUnits: u, count: u.count)
    }

    /// `s` as the text view holds it: each chip character an attachment with its cell, the rest plain with `attrs`. A chip
    /// character with no picture behind it (`anchors.chip` finds none) is left out.
    @preconcurrency @MainActor static func attributed(_ s: String, attrs: [NSAttributedString.Key: Any], anchors: QCFieldChips?) -> NSAttributedString {
        guard hasChips(s) else { return NSAttributedString(string: s, attributes: attrs) }
        let out = NSMutableAttributedString()
        var run: [UInt16] = []
        func flush() {
            if !run.isEmpty { out.append(NSAttributedString(string: String(utf16CodeUnits: run, count: run.count), attributes: attrs)); run = [] }
        }
        for u in s.utf16 {
            if let t = tag(of: u) {
                flush()
                guard let anchors, anchors.chip(t) != nil else { continue }
                out.append(chip(t, anchors: anchors, attrs: attrs))
            } else { run.append(u) }
        }
        flush()
        return out
    }

    /// One chip as an attributed character.
    @preconcurrency @MainActor static func chip(_ tag: Int, anchors: QCFieldChips?, attrs: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let a = NSTextAttachment()
        a.attachmentCell = QCChipCell(tag: tag, source: anchors)
        let s = NSMutableAttributedString(attachment: a)
        s.addAttributes(attrs.filter { $0.key != .attachment }, range: NSRange(location: 0, length: s.length))
        return s
    }
}
