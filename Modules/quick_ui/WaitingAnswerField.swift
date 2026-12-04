// The UI module (Modules/quick_ui): "Waiting on you", the typed answer of a session's question: a small text field that has its own keyboard
// focus (the list's catcher gives it up while the field has it). Return makes a new line, ⌘↩ sends, Esc leaves the field first (the list
// has the keyboard again, and a second Esc closes the list), Tab leaves it for the next question. A picture can't draw an AppKit view, so
// a picture gets the same text printed in the same box. Values and closures only.

import AppKit
import SwiftUI

/// The field's text view: the keys that are not text. Public only so the checks can drive it offscreen with events they build themselves.
public final class WaitingAnswerTextView: NSTextView {
    /// ⌘↩ (exactly ⌘): send the answers.
    public var onSend: () -> Void = {}
    /// Esc: the keyboard goes back to the list.
    public var onLeave: () -> Void = {}
    /// Tab: leave for the next question.
    public var onTab: () -> Void = {}
    /// The text changed (by the person).
    public var onChange: (String) -> Void = { _ in }
    /// The field took the keyboard or lost it.
    public var onFocus: (Bool) -> Void = { _ in }

    public override func becomeFirstResponder() -> Bool { let ok = super.becomeFirstResponder(); if ok { onFocus(true) }; return ok }
    public override func resignFirstResponder() -> Bool { let ok = super.resignFirstResponder(); if ok { onFocus(false) }; return ok }
    public override func didChangeText() { super.didChangeText(); onChange(string) }

    /// ⌘↩ is a key equivalent: AppKit offers it to every view first, so the field takes it here, and only while it is the first responder.
    /// A held key does not send twice.
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard event.type == .keyDown, window?.firstResponder === self, mods == [.command], event.keyCode == 36 || event.keyCode == 76 else {
            return super.performKeyEquivalent(with: event)
        }
        if !event.isARepeat { onSend() }
        return true
    }
    /// Esc leaves the field (not while an input method is composing: its Esc is its own), by the key itself and by the command it makes.
    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty, !hasMarkedText() {
            if !event.isARepeat { onLeave() }
            return
        }
        super.keyDown(with: event)
    }
    public override func cancelOperation(_ sender: Any?) { if hasMarkedText() { super.cancelOperation(sender) } else { onLeave() } }
    /// Tab is not text here: it moves on.
    public override func insertTab(_ sender: Any?) { onTab() }
    public override func insertBacktab(_ sender: Any?) {}
}

/// The field in the form: text in, changes out. `wantsFocus` asks the keyboard for it (once per `focusTick`).
struct WaitingAnswerField: NSViewRepresentable {
    let text: String
    let wantsFocus: Bool
    let focusTick: Int
    let onChange: (String) -> Void
    let onFocus: (Bool) -> Void
    let onSend: () -> Void
    let onLeave: () -> Void
    let onTab: () -> Void

    static let font = NSFont.systemFont(ofSize: 12.5)
    static let minHeight: CGFloat = 22
    static let maxHeight: CGFloat = 112

    final class Box { var tick = -1 }
    func makeCoordinator() -> Box { Box() }

    func makeNSView(context: Context) -> NSScrollView {
        let tv = WaitingAnswerTextView(frame: NSRect(x: 0, y: 0, width: 300, height: Self.minHeight))
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.font = Self.font
        tv.textColor = NSColor(QCColor.text)
        tv.insertionPointColor = NSColor(QCColor.text)
        tv.drawsBackground = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainerInset = NSSize(width: 0, height: 3)
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.lineFragmentPadding = 0
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.documentView = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? WaitingAnswerTextView else { return }
        tv.onChange = onChange; tv.onFocus = onFocus; tv.onSend = onSend; tv.onLeave = onLeave; tv.onTab = onTab
        if tv.string != text { tv.string = text }
        if wantsFocus, context.coordinator.tick != focusTick {
            context.coordinator.tick = focusTick
            DispatchQueue.main.async { [weak tv] in if let tv, let w = tv.window, w.firstResponder !== tv { w.makeFirstResponder(tv) } }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: NSScrollView, context: Context) -> CGSize? {
        guard let tv = scroll.documentView as? NSTextView, let lm = tv.layoutManager, let tc = tv.textContainer else { return nil }
        let w = max(40, proposal.width ?? 300)
        tc.containerSize = NSSize(width: w, height: .greatestFiniteMagnitude)
        lm.ensureLayout(for: tc)
        let h = lm.usedRect(for: tc).height + tv.textContainerInset.height * 2
        return CGSize(width: w, height: min(Self.maxHeight, max(Self.minHeight, ceil(h))))
    }
}
