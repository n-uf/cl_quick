// The UI module (Modules/quick_ui): the message field's text view. ⌘V and drops of pictures go to the app as attachments, the pictures' chips
// are copied, pasted, hovered and pressed as such, the placeholder and the I-beam are its own, and the keyboard follows the field when
// SwiftUI replaces it (bar ⇄ chat).

import AppKit

public final class QCTextView: NSTextView {
    var placeholder: NSAttributedString? { didSet { needsDisplay = true } }
    /// The face's colours, as the field around it says: its text and its chips are drawn in them.
    var palette = QCPalette.std { didSet { if palette != oldValue { needsDisplay = true } } }
    // The I-beam while the panel isn't the key window too (the text view's own cursor rects work only in the key window).
    private var beam: NSTrackingArea?
    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let b = beam { removeTrackingArea(b) }
        let b = NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(b)
        beam = b
    }
    public override func cursorUpdate(with event: NSEvent) { if !QCViewerOverlay.covers(self) { NSCursor.iBeam.set() } }
    public override func mouseEntered(with event: NSEvent) { if !QCViewerOverlay.covers(self) { NSCursor.iBeam.set() } }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Called when the width changes (the panel is resized), and when the laid-out text changes the view's height.
    var onWidth: (() -> Void)?
    /// Called after an edit that the text view doesn't report with textDidChange: Dictation's provisional text is marked
    /// text (set, replaced again and again, then committed), and AppKit posts no change for it while it is marked.
    var onEdited: (() -> Void)?
    public override func setFrameSize(_ s: NSSize) {
        let was = frame.size
        super.setFrameSize(s)
        if abs(was.width - s.width) > 0.5 || abs(was.height - s.height) > 0.5 { onWidth?() }
    }
    public override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        onEdited?()
    }
    public override func unmarkText() {
        super.unmarkText()
        onEdited?()
    }
    public override func insertText(_ string: Any, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
        onEdited?()
    }
    public override func draw(_ r: NSRect) {
        super.draw(r)
        if string.isEmpty, let p = placeholder { p.draw(at: NSPoint(x: textContainerOrigin.x, y: textContainerOrigin.y)) }
    }
    // Images (Images.swift): ⌘V with a picture on the pasteboard, and pictures or image files dropped on the field, are
    // attachments, not text. Anything else is the text view's own, so text paste and drops of text work as ever.
    /// The pasteboard a paste reads (the general one; a check passes its own).
    var pasteboard: NSPasteboard = .general
    /// Takes the pasteboard's images (true) or leaves it to the text paste (false).
    var pasteImages: ((NSPasteboard) -> Bool)?
    /// Called with text pasted (or dropped) into the field (so multi-line pastes can taint the session's web tool policy).
    var onPasteText: ((String) -> Void)?
    var dropImages: ((NSPasteboard) -> Bool)?
    /// A drag with images came over the field (true) or left (false).
    var dragImages: ((Bool) -> Void)?
    /// Which pasteboards hold pictures or files for the chat.
    var board: QCPictureBoard?
    private func pastedString(from pb: NSPasteboard) -> String? {
        if let s = pb.string(forType: .string) { return s }
        if let d = pb.data(forType: .rtf), let a = NSAttributedString(rtf: d, documentAttributes: nil) { return a.string }
        return nil
    }
    public override func paste(_ sender: Any?) {
        if pasteImages?(pasteboard) == true { return }
        let pasted = pastedString(from: pasteboard)
        // the general pasteboard is the text view's own (the app); another one is a check's, so that no check ever reads or
        // writes the user's clipboard
        if pasteboard === NSPasteboard.general {
            super.paste(sender)
            if let pasted { onPasteText?(pasted) }
            return
        }
        guard let type = preferredPasteboardType(from: pasteboard.types ?? [], restrictedToTypesFrom: readablePasteboardTypes) else { return }
        // (chips come in through readSelection, which makes its own edit)
        if type == Self.anchorsType {
            if readSelection(from: pasteboard, type: type), let pasted { onPasteText?(pasted) }
            return
        }
        guard shouldChangeText(in: selectedRange(), replacementString: nil) else { return }
        let ok = readSelection(from: pasteboard, type: type)
        didChangeText()
        if ok, let pasted { onPasteText?(pasted) }
    }
    public override func pasteAsPlainText(_ sender: Any?) {
        let pasted = pastedString(from: pasteboard)
        if pasteboard === NSPasteboard.general {
            super.pasteAsPlainText(sender)
            if let pasted { onPasteText?(pasted) }
            return
        }
        guard let pasted else { return }
        guard shouldChangeText(in: selectedRange(), replacementString: pasted) else { return }
        replaceCharacters(in: selectedRange(), with: pasted)
        didChangeText()
        onPasteText?(pasted)
    }
    public override func copy(_ sender: Any?) {
        guard pasteboard !== NSPasteboard.general else { return super.copy(sender) }
        guard selectedRange().length > 0 else { return }
        pasteboard.clearContents()
        _ = writeSelection(to: pasteboard, types: writablePasteboardTypes)
    }
    public override func cut(_ sender: Any?) {
        guard pasteboard !== NSPasteboard.general else { return super.cut(sender) }
        guard selectedRange().length > 0 else { return }
        copy(sender)
        deleteBackward(sender)
    }
    // MARK: picture chips (Anchors.swift)
    /// The field's chips; nil in a text view that has none.
    var anchors: QCFieldChips?
    /// What a copy or cut of text with chips puts on the pasteboard besides the plain words (each chip its picture's name):
    /// the text with the chips' own characters, so a paste into this field puts the chips back (a cut chip moves its picture's
    /// place). Never a picture: no image data, no RTFD, no attachment of any kind.
    static let anchorsType = NSPasteboard.PasteboardType("local.n-uf.cl-quick.chips")

    /// The selection as the model holds it (each chip its character).
    private var selectedModelText: String {
        guard let st = textStorage else { return "" }
        let r = selectedRange()
        guard r.length > 0, NSMaxRange(r) <= st.length else { return "" }
        return (QCAnchorText.serialize(st) as NSString).substring(with: r)
    }
    public override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        QCAnchorText.hasChips(selectedModelText) ? [.string, Self.anchorsType] : super.writablePasteboardTypes
    }
    public override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [Self.anchorsType] + super.readablePasteboardTypes }
    public override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard QCAnchorText.hasChips(selectedModelText) else { return super.writeSelection(to: pboard, types: types) }
        let allowed = types.filter { $0 == .string || $0 == Self.anchorsType }
        guard !allowed.isEmpty else { return false }
        pboard.declareTypes(allowed, owner: nil)
        return allowed.allSatisfy { writeSelection(to: pboard, type: $0) }
    }
    public override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let tagged = selectedModelText
        guard QCAnchorText.hasChips(tagged) else { return super.writeSelection(to: pboard, type: type) }
        if type == .string { return pboard.setString(QCAnchorText.plain(tagged) { [weak self] t in self?.anchors?.chip(t)?.title }, forType: .string) }
        if type == Self.anchorsType { return pboard.setString(tagged, forType: type) }
        return false
    }
    /// True while a drag of the field's own text is dropped on it: the text moves, so a chip may stand twice for a moment (the
    /// copy that is put in, and the one it leaves, which the drag then deletes).
    private var droppingText = false
    public override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == Self.anchorsType, let tagged = pboard.string(forType: type) else { return super.readSelection(from: pboard, type: type) }
        return insertChips(in: tagged)
    }
    /// Puts text with chips in at the selection. A chip stays when its picture is in the stash (the chip was cut) or in the
    /// field with no chip in the text yet; one whose picture already has its chip is left out (a copy never doubles a
    /// picture), and so is one with no picture at all.
    private func insertChips(in tagged: String) -> Bool {
        guard let a = anchors, let st = textStorage else { return false }
        let sel = selectedRange()
        let all = QCAnchorText.serialize(st) as NSString
        let elsewhere = Set(QCAnchorText.tags(in: all.replacingCharacters(in: sel, with: "")))
        var kept: [UInt16] = [], used = Set<Int>()
        for u in tagged.utf16 {
            guard let t = QCAnchorText.tag(of: u) else { kept.append(u); continue }
            let known = a.chip(t) != nil
            if known, !used.contains(t), droppingText || !elsewhere.contains(t) { kept.append(u); used.insert(t) }
        }
        let text = String(utf16CodeUnits: kept, count: kept.count)
        let attrs: [NSAttributedString.Key: Any] = [.font: font ?? NSFont.systemFont(ofSize: 15), .foregroundColor: palette.ink.text.nsColor]
        guard shouldChangeText(in: sel, replacementString: text) else { return false }
        st.replaceCharacters(in: sel, with: QCAnchorText.attributed(text, attrs: attrs, anchors: a))
        didChangeText()
        setSelectedRange(NSRange(location: sel.location + kept.count, length: 0))
        return true
    }

    /// The chip under a point of this view (its own space), or nil. Where a chip is is where it was last drawn.
    func chip(at p: NSPoint) -> QCChipCell? {
        guard let st = textStorage else { return nil }
        var hit: QCChipCell?
        st.enumerateAttribute(.attachment, in: NSRange(location: 0, length: st.length)) { v, _, stop in
            if let c = (v as? NSTextAttachment)?.attachmentCell as? QCChipCell, let f = c.lastFrame, f.contains(p) { hit = c; stop.pointee = true }
        }
        return hit
    }
    /// The pointer is at `p` (nil: it left the field): the picture of the chip under it is the lit one, and its card with it.
    func hoverChip(at p: NSPoint?) {
        let id = p.flatMap { chip(at: $0) }?.value?.id
        if anchors?.chipHover != id { anchors?.chipHover = id }
    }
    /// A press and release on a chip: the picture opens in the viewer, as its card does. False when `p` is on no chip.
    @discardableResult func openChip(at p: NSPoint) -> Bool {
        guard let c = chip(at: p), c.value != nil, let a = anchors else { return false }
        a.open(chip: c.chipTag)
        return true
    }
    private var pressedChip: Int?
    /// A plain single left click: no Shift, Control, Option or Command (Caps Lock, the numeric pad and the Fn key are not
    /// modifiers of a click).
    static func isPlainClick(_ type: NSEvent.EventType, clickCount: Int, flags: NSEvent.ModifierFlags) -> Bool {
        type == .leftMouseDown && clickCount == 1 && flags.intersection([.shift, .control, .option, .command]).isEmpty
    }
    public override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        hoverChip(at: convert(event.locationInWindow, from: nil))
    }
    public override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hoverChip(at: nil)
    }
    public override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        // only a plain single click is the chip's: a control-click (the menu), a shift-click or a drag that selects, a double
        // click are the text view's own
        let plain = Self.isPlainClick(event.type, clickCount: event.clickCount, flags: event.modifierFlags)
        if plain, !hasMarkedText(), let c = chip(at: p), c.value != nil {
            pressedChip = c.chipTag
            window?.makeFirstResponder(self)
            return          // a press on a chip opens its picture (on release); it moves no caret and starts no selection
        }
        pressedChip = nil
        super.mouseDown(with: event)
    }
    public override func mouseUp(with event: NSEvent) {
        guard let t = pressedChip else { return super.mouseUp(with: event) }
        pressedChip = nil
        let p = convert(event.locationInWindow, from: nil)
        if chip(at: p)?.chipTag == t { openChip(at: p) }
    }

    /// Paste (the context menu's, Edit ▸ Paste) is available with only a picture (or image files) on the pasteboard: the
    /// text view alone finds nothing to paste there and greys it out, though paste() would attach it.
    private func picturePasteable(_ action: Selector?) -> Bool {
        action == #selector(NSText.paste(_:)) && pasteImages != nil && board?.pastes(pasteboard) == true
    }
    public override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        picturePasteable(item.action) || super.validateUserInterfaceItem(item)
    }
    public override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        picturePasteable(item.action) || super.validateMenuItem(item)
    }
    /// Whether the chat takes this drag as images: it carries pictures or image files, and isn't the field's own (text
    /// with a picture of it, or only non-image files, whose paths the field inserts). Decided once per drag: the files are
    /// looked at, which would be much for every move of the pointer.
    private var decided: (seq: Int, change: Int, images: Bool)?
    private func takesImages(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard, seq = sender.draggingSequenceNumber
        if let d = decided, d.seq == seq, d.change == pb.changeCount { return d.images }
        let images = board.map { $0.isDrag(pb) && !$0.fieldKeeps(pb) } ?? false
        decided = (seq, pb.changeCount, images)
        return images
    }
    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard takesImages(sender) else { return super.draggingEntered(sender) }
        dragImages?(true)
        return .copy
    }
    public override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        takesImages(sender) ? .copy : super.draggingUpdated(sender)
    }
    public override func draggingExited(_ sender: NSDraggingInfo?) {
        dragImages?(false)
        super.draggingExited(sender)
    }
    public override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        takesImages(sender) ? true : super.prepareForDragOperation(sender)
    }
    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard takesImages(sender) else {
            droppingText = true; defer { droppingText = false }
            let dropped = pastedString(from: sender.draggingPasteboard)
            let ok = super.performDragOperation(sender)
            if ok, let dropped { onPasteText?(dropped) }
            return ok
        }
        dragImages?(false)
        return dropImages?(sender.draggingPasteboard) ?? false
    }
    public override func draggingEnded(_ sender: NSDraggingInfo) {
        dragImages?(false)
        super.draggingEnded(sender)
    }
    /// Called with whether Caps Lock is on, when it changes and when the field takes the keyboard.
    var onCaps: ((Bool) -> Void)?
    public override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        onCaps?(event.modifierFlags.contains(.capsLock))
    }
    public override func becomeFirstResponder() -> Bool {
        needsDisplay = true
        let ok = super.becomeFirstResponder()
        onCaps?(NSEvent.modifierFlags.contains(.capsLock))
        return ok
    }

    // The keyboard follows the field when SwiftUI replaces it (chat ⇄ bar, e.g. the first keystroke after a chat ended):
    // the field that goes, if it has the keyboard, leaves the window with nothing focused, and the field that comes takes
    // it, with the caret after its text. So the next keystroke, however quick, lands in the new field.
    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil, let w = window, w.firstResponder === self {
            // SwiftUI puts the new field in before it takes the old one out: hand the keyboard straight to it
            var next: QCTextView?
            func find(_ v: NSView) { if next == nil { if let t = v as? QCTextView, t !== self { next = t } else { v.subviews.forEach(find) } } }
            if let content = w.contentView { find(content) }
            if let next {
                w.makeFirstResponder(next)
                next.setSelectedRange(NSRange(location: (next.string as NSString).length, length: 0))
            } else {
                w.makeFirstResponder(nil)       // the field that comes takes it (viewDidMoveToWindow)
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let w = window else { return }
        let fr = w.firstResponder
        let free = fr == nil || fr === w || ((fr as? NSView).map { $0.window !== w } ?? false)
        if free, w.isKeyWindow || w is QuickChatPanel && w.isVisible {
            w.makeFirstResponder(self)
            setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
        }
    }
}
