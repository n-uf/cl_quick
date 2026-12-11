// The words from the voice, into the chat's field: the engines (Modules/cl_speech) deliver text, and this is where it goes.
//
// The words arrive as marked (provisional) text at the caret, replaced in place by each newer volatile result, and a final
// result commits (QCVoiceInsert). Audio lives in memory only: nothing is written to disk, and nothing is kept once it stops.

import AppKit
import Foundation

// MARK: the words in the field

/// Where dictated words get their spaces.
enum QCVoiceText {
    /// The words as they go in beside what is before and after them: no whitespace of their own at either end, one space
    /// where a word would otherwise touch the text (or a picture chip) next to it. Nothing for no words.
    static func spaced(_ text: String, before: unichar?, after: unichar?) -> String {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = words.utf16.first, let last = words.utf16.last else { return "" }
        var s = words
        if let b = before, gap(left: b, right: first) { s = " " + s }
        if let a = after, gap(left: last, right: a) { s += " " }
        return s
    }

    static func gap(left: unichar, right: unichar) -> Bool {
        if space(left) || space(right) { return false }
        if closing.contains(right) || opening.contains(left) { return false }
        if unspaced(left) || unspaced(right) { return false }
        return true
    }
    private static let closing = Set(".,!?;:)]}”’»…".utf16)
    private static let opening = Set("([{“‘«".utf16)
    private static func space(_ u: unichar) -> Bool {
        guard let s = Unicode.Scalar(u) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(s)
    }
    /// Scripts written without spaces between words (Chinese, Japanese, Thai).
    private static func unspaced(_ u: unichar) -> Bool {
        (0x3000...0x30FF).contains(u) || (0x3400...0x9FFF).contains(u) || (0xF900...0xFAFF).contains(u) || (0x0E00...0x0E7F).contains(u)
            || (0xFF00...0xFFEF).contains(u)
    }
}

/// The field's words from the voice: volatile results as marked (provisional) text at the caret, each replacing the one before
/// in place, a final result committing, stopping leaving no provisional text. The text view's own marked-text machinery does
/// the placing, so text after the caret and picture chips (attachments in the storage, U+FDD0 characters in the model) stay
/// where they are.
enum QCVoiceInsert {
    private static let notFound = NSRange(location: NSNotFound, length: 0)

    /// What the next words replace: the provisional text, else the selection.
    private static func slot(_ tv: NSTextView) -> NSRange { tv.hasMarkedText() ? tv.markedRange() : tv.selectedRange() }

    private static func shaped(_ text: String, in tv: NSTextView) -> String {
        let r = slot(tv), all = tv.string as NSString
        let before: unichar? = r.location > 0 && r.location <= all.length ? all.character(at: r.location - 1) : nil
        let end = NSMaxRange(r)
        let after: unichar? = end < all.length ? all.character(at: end) : nil
        return QCVoiceText.spaced(text, before: before, after: after)
    }

    /// A volatile (partial) result: shown at the caret as provisional text, replacing the earlier one.
    static func volatile(_ text: String, in tv: NSTextView) {
        let shown = shaped(text, in: tv)
        guard !shown.isEmpty else { clear(in: tv); return }
        tv.setMarkedText(shown, selectedRange: NSRange(location: (shown as NSString).length, length: 0), replacementRange: notFound)
        tv.scrollRangeToVisible(tv.selectedRange())
    }

    /// A final result: the provisional text (if any) becomes these words, committed; the caret ends after them.
    static func commit(_ text: String, in tv: NSTextView) {
        let shown = shaped(text, in: tv)
        guard !shown.isEmpty else { clear(in: tv); return }
        tv.insertText(shown, replacementRange: notFound)
        tv.scrollRangeToVisible(tv.selectedRange())
    }

    /// Voice input ended: the provisional text stays as words (committed), nothing is left marked.
    static func finish(in tv: NSTextView) {
        if tv.hasMarkedText() { tv.unmarkText() }
    }

    /// The provisional text goes, nothing else.
    static func clear(in tv: NSTextView) {
        guard tv.hasMarkedText() else { return }
        tv.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: notFound)
        tv.unmarkText()
    }
}
