// The UI module (Modules/quick_ui): the message field: it grows to six lines, Return sends, Shift-Return adds a line, Esc hides the chat. The
// text is the app's; the pictures' chips in it are drawn here (AnchorText.swift, PictureChip.swift), the text view is ChatTextView.swift's.

import AppKit
import SwiftUI

// MARK: - The field

/// The message field: grows to six lines, Return sends, Shift-Return adds a line, Esc hides the chat.
struct QCField: View {
    let value: QCFieldValue
    let parts: QCChatParts
    let placeholder: String
    let size: CGFloat
    /// The bar's field takes the height the panel has beyond its own (a bar dragged taller); the chat's stays its own.
    var grows = false
    /// How far past the field the press area reaches (QCFieldArea): the gap down to the picker row, and in the chat the
    /// box's padding, so the whole box above the picker row is the field.
    var area = EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0)
    @State private var height: CGFloat = 24
    @State private var caps = false
    @Environment(\.qcRendering) private var rendering
    @Environment(\.qc) private var qc

    var body: some View {
        if rendering {
            Text(value.text.isEmpty ? placeholder : value.plain())
                .font(.system(size: size)).foregroundColor(value.text.isEmpty ? qc.muted : qc.text)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        } else {
            QCTextField(text: Binding(get: { value.now() }, set: { [act = parts.act] in act(.typed($0)) }), height: $height, placeholder: placeholder, size: size,
                        focus: value.focus, reading: value.reading, anchors: value.chips, board: parts.board, act: parts.act, onCaps: { caps = $0 })
                .frame(minHeight: height, maxHeight: grows ? .infinity : height)
                .background(QCFieldArea().padding(EdgeInsets(top: -area.top, leading: -area.leading, bottom: -area.bottom, trailing: -area.trailing)))
                .onChange(of: height) { _ in parts.act(.resized) }
                .overlay(alignment: .topTrailing) {
                    // macOS's own Caps Lock badge would land on the keys below (QuickChatPanel.addChildWindow): this says it
                    if caps {
                        Image(systemName: "capslock.fill").font(.system(size: size * 0.7, weight: .medium)).foregroundColor(qc.muted)
                            .help("Caps Lock is on").allowsHitTesting(false)
                    }
                }
        }
    }
}

struct QCTextField: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    let placeholder: String
    let size: CGFloat
    /// The latest request for the keyboard: each is served once, and a field made anew takes the keyboard as it is.
    let focus: ChatFocusRequest
    /// Which reading of the app's value this is (QCFieldValue.reading): each one brings the text view up to date.
    let reading: Int
    /// The message field's picture chips: the text may hold them.
    let anchors: QCFieldChips?
    let board: QCPictureBoard
    /// Return (`submit`), Esc, ⌘V and a drop of pictures or files (true when taken; else the field pastes text as ever), Delete in an empty
    /// field (true when it took the last picture away), and ↑ ↓ with no modifier and no marked text (true when the chat recalled one
    /// of the user's messages: the field has it now; else the key is the caret's).
    let act: QCChatActions
    let onCaps: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = QCFieldScroll()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.borderType = .noBorder
        // no automatic insets: since the panel is titled (its title bar transparent and hidden), AppKit insets a scroll
        // view under the title bar by the bar's height, which pushed the bar's text out of its field
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsetsZero
        // a flipped clip view: the text sits at the TOP of the field. (The default clip view isn't flipped, so the text view
        // sat at its bottom, in the bar even below what the clip view shows: no caret, no placeholder, and a press in the
        // field hit the scroll view instead of the text.)
        let clip = QCFlippedClip()
        clip.drawsBackground = false
        scroll.contentView = clip
        let tv = QCTextView()
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        // misspelled words are underlined as they are typed (a text view starts with that off), in the language macOS finds
        // by itself; nothing typed is ever changed for the user
        tv.isContinuousSpellCheckingEnabled = true
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.palette = context.environment.qc
        scroll.documentView = tv
        context.coordinator.textView = tv
        tv.onWidth = { [weak c = context.coordinator] in c?.measure() }     // the panel was resized: the lines wrap anew
        tv.onEdited = { [weak c = context.coordinator] in c?.edited() }     // marked text (Dictation) changed: no textDidChange
        tv.onCaps = { [weak c = context.coordinator] on in DispatchQueue.main.async { c?.parent.onCaps(on) } }
        tv.pasteImages = { [weak c = context.coordinator] in c?.parent.act(.paste($0)) ?? false }
        tv.onPasteText = { [weak c = context.coordinator] in c?.parent.act(.pastedText($0)) }
        tv.dropImages = { [weak c = context.coordinator] in c?.parent.act(.drop($0)) ?? false }
        tv.dragImages = { [weak c = context.coordinator] on in c?.parent.act(.dragOver(on)) }
        tv.board = board
        tv.anchors = anchors
        apply(tv)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = context.coordinator.textView else { return }
        tv.anchors = anchors
        tv.palette = context.environment.qc          // another face, or Increase contrast: the text takes its colours (apply, below)
        if let st = tv.textStorage, QCAnchorText.serialize(st) != text { context.coordinator.show(text, in: tv) }
        apply(tv)
        context.coordinator.refreshChips(tv)
        if context.coordinator.served != focus {
            context.coordinator.served = focus
            DispatchQueue.main.async {
                tv.window?.makeFirstResponder(tv)
                // Caps Lock may have been pressed while the panel was hidden (the field's own mark stands for macOS's badge)
                onCaps(NSEvent.modifierFlags.contains(.capsLock))
            }
        }
        context.coordinator.measure()
    }

    private func apply(_ tv: QCTextView) {
        let font = NSFont.systemFont(ofSize: size)
        let ink = tv.palette.ink
        tv.font = font
        tv.textColor = ink.text.nsColor
        tv.insertionPointColor = ink.accent.nsColor
        tv.typingAttributes = [.font: font, .foregroundColor: ink.text.nsColor]
        tv.placeholder = NSAttributedString(string: placeholder, attributes: [.font: font, .foregroundColor: ink.muted.nsColor])
    }

    @preconcurrency @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: QCTextField
        weak var textView: QCTextView?
        /// The last request for the keyboard it took (nil: made anew, it has taken none).
        var served: ChatFocusRequest?
        /// A chip lit or put out (by the pointer on its card, or on it): the chips draw again.
        private var litWatch: Any?
        init(_ p: QCTextField) {
            parent = p
            super.init()
            litWatch = p.anchors?.followLit { [weak self] in
                DispatchQueue.main.async { self?.textView?.needsDisplay = true }
            }
        }

        func textDidChange(_ n: Notification) { edited() }

        func textViewDidChangeSelection(_ n: Notification) {
            if let tv = textView { parent.anchors?.selection = tv.selectedRange() }
        }

        /// The attributes plain text in the field has.
        private var base: [NSAttributedString.Key: Any] {
            [.font: NSFont.systemFont(ofSize: parent.size), .foregroundColor: (textView?.palette ?? .std).ink.text.nsColor]
        }

        /// The model's text is not what the field shows (a send cleared it, a chip was put in or taken out, a message was
        /// recalled): the field shows it. A change that is only chips (and the spaces beside them) is an edit in place, so ⌘Z
        /// undoes it; any other is the text set anew, the caret after it, as it always was.
        func show(_ text: String, in tv: QCTextView) {
            guard let st = tv.textStorage else { return }
            let now = QCAnchorText.serialize(st)
            // only a change the model said is a chip put in or out (a picture landed, the ✕) is an edit in place
            let undoable = parent.anchors?.undoableText == text
            parent.anchors?.undoableText = nil
            if undoable, let e = Self.chipEdit(old: now, new: text) {
                let rep = QCAnchorText.attributed(e.replacement, attrs: base, anchors: parent.anchors)
                if tv.shouldChangeText(in: e.range, replacementString: e.replacement) {
                    st.replaceCharacters(in: e.range, with: rep)
                    tv.didChangeText()
                }
            } else {
                // the text is set anew: what the field could undo belongs to text that is gone (and to chips whose characters
                // another picture may have by now)
                if QCAnchorText.hasChips(text) {
                    st.setAttributedString(QCAnchorText.attributed(text, attrs: base, anchors: parent.anchors))
                    tv.setSelectedRange(NSRange(location: st.length, length: 0))
                } else {
                    tv.string = text
                    tv.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))     // the caret after what's there
                }
                tv.undoManager?.removeAllActions()
            }
            // a chip was put in at the caret: the caret goes right after it
            if let c = parent.anchors?.caretRequest {
                parent.anchors?.caretRequest = nil
                tv.setSelectedRange(NSRange(location: min(c, st.length), length: 0))
                tv.scrollRangeToVisible(tv.selectedRange())
            }
        }

        /// What differs between two texts when only chips (and spaces) were put in or taken out: the range of `old` and what
        /// replaces it. nil when anything else differs, or no chip.
        static func chipEdit(old: String, new: String) -> (range: NSRange, replacement: String)? {
            let o = old as NSString, n = new as NSString
            var p = 0
            while p < o.length, p < n.length, o.character(at: p) == n.character(at: p) { p += 1 }
            var s = 0
            while s < o.length - p, s < n.length - p, o.character(at: o.length - 1 - s) == n.character(at: n.length - 1 - s) { s += 1 }
            let removed = o.substring(with: NSRange(location: p, length: o.length - p - s))
            let added = n.substring(with: NSRange(location: p, length: n.length - p - s))
            func only(_ t: String) -> Bool { t.utf16.allSatisfy { $0 == 0x20 || QCAnchorText.tag(of: $0) != nil } }
            guard only(removed), only(added), QCAnchorText.hasChips(removed + added) else { return nil }
            return (NSRange(location: p, length: (removed as NSString).length), added)
        }

        /// A picture's chip may have a new size or name (a picture drawn on): the chips lay out and draw again.
        func refreshChips(_ tv: QCTextView) {
            guard let st = tv.textStorage, let lm = tv.layoutManager else { return }
            st.enumerateAttribute(.attachment, in: NSRange(location: 0, length: st.length)) { v, r, _ in
                guard let cell = (v as? NSTextAttachment)?.attachmentCell as? QCChipCell else { return }
                let size = cell.cellSize()
                if cell.sizeShown != size {
                    cell.sizeShown = size
                    lm.invalidateLayout(forCharacterRange: r, actualCharacterRange: nil)
                    lm.invalidateDisplay(forCharacterRange: r)
                }
            }
        }

        /// The text changed (typed, or marked text of Dictation, a chip deleted): the model has it, the field measures it. A
        /// chip that went takes its picture away, one that came back (⌘Z) brings it back (QCFieldAnchors.textEdited).
        func edited() {
            guard let tv = textView, let st = tv.textStorage else { return }
            let old = parent.text
            // a chip character in the storage that is no attachment came in as text (a paste, a drop, Dictation, a service): only
            // a picture puts a chip in the text, so it goes
            if parent.anchors != nil, !fixing, QCAnchorText.hasChips(st.string) {
                var foreign: [NSRange] = []
                var i = 0
                for u in st.string.utf16 { if QCAnchorText.tag(of: u) != nil { foreign.append(NSRange(location: i, length: 1)) }; i += 1 }
                fix(foreign, in: tv)
            }
            let now = QCAnchorText.serialize(st)
            if old != now {
                parent.text = now
                if let a = parent.anchors, !fixing { fix(a.textEdited(old: old, new: now), in: tv) }
            }
            measure()
        }
        /// The chips and spaces the text view takes out after an edit are not looked at again.
        private var fixing = false
        private func fix(_ ranges: [NSRange], in tv: QCTextView) {
            guard !ranges.isEmpty, let st = tv.textStorage else { return }
            fixing = true; defer { fixing = false }
            for r in ranges.sorted(by: { $0.location > $1.location }) where NSMaxRange(r) <= st.length {
                if tv.shouldChangeText(in: r, replacementString: "") { st.replaceCharacters(in: r, with: ""); tv.didChangeText() }
            }
        }

        func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
            switch sel {
            case #selector(NSResponder.insertNewline(_:)):
                if tv.window?.currentEvent?.modifierFlags.contains(.shift) == true { tv.insertNewlineIgnoringFieldEditor(nil); return true }
                parent.act(.submit(marked: tv.hasMarkedText()))
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.act(.escape)
                return true
            case #selector(NSResponder.deleteBackward(_:)):
                // Delete in an empty field takes the last attached image away (the field has nothing left to delete)
                return tv.string.isEmpty && !tv.hasMarkedText() && parent.act(.deleteEmpty)
            case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)):
                // plain ↑ ↓ (⇧ ⌥ ⌘ arrows are other selectors), and ⌃P and ⌃N, which the text system turns into the same two
                // commands; an input method's composition owns them
                guard !tv.hasMarkedText(), parent.act(.recall(older: sel == #selector(NSResponder.moveUp(_:)))) else { return false }
                // the recalled message replaces the text as an edit, so Undo stays coherent; the caret after it
                let all = NSRange(location: 0, length: (tv.string as NSString).length)
                if tv.shouldChangeText(in: all, replacementString: parent.text) {
                    tv.replaceCharacters(in: all, with: parent.text)
                    tv.didChangeText()
                }
                tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
                tv.scrollRangeToVisible(tv.selectedRange())
                edited()
                return true
            default:
                return false
            }
        }

        /// One line up to six: the field grows with the text, then scrolls.
        func measure() {
            guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
            lm.ensureLayout(for: tc)
            let line = (tv.font ?? .systemFont(ofSize: parent.size)).boundingRectForFont.height
            let used = max(line, lm.usedRect(for: tc).height)
            let h = min(ceil(used), ceil(line * 6))
            if abs(h - parent.height) > 0.5 { DispatchQueue.main.async { self.parent.height = h } }
        }
    }
}

/// The field's clip view: flipped, so the text starts at the top.
final class QCFlippedClip: NSClipView {
    override var isFlipped: Bool { true }
}

/// The field's scroll view: the text view is never shorter than what the field shows, so all of the field (a bar dragged
/// taller gives its extra height to it) is the text: a press anywhere there puts the caret in, under the I-beam.
final class QCFieldScroll: NSScrollView {
    override func tile() {
        super.tile()
        guard let tv = documentView as? NSTextView else { return }
        let h = contentSize.height
        if abs(tv.minSize.height - h) > 0.5 { tv.minSize = NSSize(width: 0, height: h) }
        if tv.frame.height < h - 0.5 { tv.setFrameSize(NSSize(width: tv.frame.width, height: h)) }
        // the text fits: it shows from its top. (Resizing the field kept an old scroll offset, which put the text above or
        // below what the field shows.) Taller text (past six lines) keeps its scroll, so the caret stays in view.
        if tv.frame.height <= h + 0.5, contentView.bounds.origin != .zero {
            contentView.scroll(to: .zero)
            reflectScrolledClipView(contentView)
        }
    }
}

/// The field box's empty part around the field (the box's padding, the gap above the picker row): a press there is a
/// press in the field (focus, the caret at the nearest place, at the end below the text), under the I-beam, never a
/// move. It finds the window's field itself, so it needs no wiring.
struct QCFieldArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { QCFieldAreaView() }
    func updateNSView(_ view: NSView, context: Context) {}
}

final class QCFieldAreaView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The field this area belongs to: the window's text field nearest to it (there is one per mode).
    var field: QCTextView? {
        guard let content = window?.contentView else { return nil }
        let mine = convert(bounds, to: nil)
        var best: (QCTextView, CGFloat)?
        func walk(_ v: NSView) {
            if let tv = v as? QCTextView {
                let r = tv.enclosingScrollView.map { $0.convert($0.bounds, to: nil) } ?? tv.convert(tv.bounds, to: nil)
                let d = r.intersects(mine) ? 0 : hypot(r.midX - mine.midX, r.midY - mine.midY)
                if best == nil || d < best!.1 { best = (tv, d) }
            }
            v.subviews.forEach(walk)
        }
        walk(content)
        return best?.0
    }

    override func mouseDown(with event: NSEvent) {
        guard let tv = field else { return }
        window?.makeFirstResponder(tv)
        tv.mouseDown(with: event)        // the caret where the press is nearest (the text view clamps it to its text)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    // (none under the picture viewer's lightbox: the pointer is its own there; QCViewerOverlay.covers)
    override func cursorUpdate(with event: NSEvent) { if !QCViewerOverlay.covers(self) { NSCursor.iBeam.set() } }
    override func mouseEntered(with event: NSEvent) { if !QCViewerOverlay.covers(self) { NSCursor.iBeam.set() } }
    override func mouseMoved(with event: NSEvent) { if !QCViewerOverlay.covers(self) { NSCursor.iBeam.set() } }
}
