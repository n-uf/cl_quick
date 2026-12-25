// The UI module (Modules/quick_ui): the chat's panel and its content view. The panel takes the keyboard without bringing cl_quick forward,
// floats over any app on every Space, is moved and sized by the user, and reads the chat's keys; the content view (the hosting view of
// QuickChatRoot) takes drops of pictures and files and says when its size may have changed. What a key or a drop does is a closure: the
// app wires them where it makes the panel (QuickChat.makePanel, Sources/Chat.swift).

import AppKit
import SwiftUI

/// Checks only (Checks/panel, Checks/bars set `on`): the panel must never disturb the session the checks run in. It is
/// laid out against a stand-in screen far off every real one (place, fit, the screen clamps), ordered in invisible,
/// click-through and without a shadow, and never takes the keyboard: makeKey only notes it (isKeyWindow answers from
/// that) and does what becoming key does to the panel's own first responder. Off in the app.
@preconcurrency @MainActor public enum QCQuiet {
    public static var on = false
    public static var screen = NSRect(x: -24000, y: -24000, width: 2400, height: 1400)      // a check may try a smaller one
}


/// A floating panel that takes the keyboard without bringing cl_quick (or anything else) forward, on every Space and
/// over full-screen apps.
public final class QuickChatPanel: NSPanel {
    public var onEscape: () -> Void = {}
    /// The panel gave up the keyboard.
    public var onKeyLost: () -> Void = {}
    public override func resignKey() {
        super.resignKey()
        onKeyLost()
    }
    /// ⌘W: hide.
    public var onClose: () -> Void = {}
    public var onNewChat: () -> Void = {}
    /// ⌘⇧C: copy the latest complete answer (nothing if there is none). The key is taken either way.
    public var onCopyAnswer: () -> Void = {}
    /// ⌥⇧⌘C: copy the whole chat as Markdown (nothing if the chat is empty). The key is taken either way.
    public var onCopyChat: () -> Void = {}
    /// ⇧⌘S: a full limit's first free way on (nothing if none is offered). The key is taken either way.
    public var onSpareSeat: () -> Void = {}
    /// ⌘D: Dictation on or off, as the mic button does (the key's own repeat, its key code and the event's own time come with it:
    /// Hold to talk tells a tap from a hold by the events' times).
    public var onDictate: (Bool, UInt16, TimeInterval) -> Void = { _, _, _ in }
    /// While ⌘D is held to talk every key down is for it first (Esc drops what was said, the others do nothing): true when taken.
    public var onHoldKey: (NSEvent) -> Bool = { _ in false }
    /// A mouse press in the panel (any button): the person is using the field again (Hold to talk's late-word guard ends).
    public var onMouseDown: () -> Void = {}
    /// Moving in the chat (QCNav): true when the key was taken (the chat window has answers to move in).
    public var onNavigate: (QCNav) -> Bool = { _ in false }
    /// ⌘F: opens find in chat; true when taken (the window has a chat to search). Else the key is left alone.
    public var onFind: () -> Bool = { false }
    /// ⌘G (1) and ⇧⌘G (-1): the next and previous match while the find bar is open; true when taken.
    public var onFindStep: (Int) -> Bool = { _ in false }
    /// Esc: closes the find bar or the selection's bar when one is open (true); else the key goes on its way (the field's, a
    /// page's, the panel's own hide). Read in sendEvent, so it works wherever the keyboard is.
    public var onLayerEscape: () -> Bool = { false }
    /// fn arrows (QuickChatPanel.chatKey): the model (true) or thinking (false) a step up (1) or down (-1).
    public var onStep: (Bool, Int) -> Void = { _, _ in }
    /// The digit keys (QCDigitKeys): ⌘ digits the size, ⌃ digits the place on the screen.
    public var onDigit: (QCDigitAction) -> Void = { _ in }
    /// A key while the picture viewer's lightbox is up in the panel: the viewer's, true when it took it.
    public var onViewerKey: (NSEvent, NSWindow) -> Bool = { _, _ in false }
    /// An edit action the panel's own first responder didn't take: the program's to send on (nobody named, from this panel).
    public var sendEdit: (Selector, Any?) -> Bool = { _, _ in false }
    /// The panel is about to go off the screen: what floats over it, and what a pointer had opened in it, goes too (hidden under the
    /// pointer it gets no mouse-exit).
    public var onHide: () -> Void = {}
    /// The window was hidden or covered under the pointer, and no mouse-exit comes: what a pointer had opened closes.
    public var onPointerCutOff: () -> Void = {}
    /// The current match of find in chat is in the text the view lies behind, at a UTF-16 offset of the text's length: its line is
    /// brought into view.
    public var onReveal: (NSView, Int, Int) -> Void = { _, _, _ in }

    // MOVING and SIZING are the user's. Moving is the drag surface's performDrag (DragSurface.swift) from any empty area of
    // the card, the header's included (under the hidden title bar, which itself never drags: the hosting view covers it
    // and says no). The frame's resize region is hit first, so a press there resizes and never moves. SIZING IS macOS's
    // OWN: the panel is a TITLED, resizable window whose title bar is transparent, hidden and empty, so the window server gives it the real resize zones of any window (a few
    // points either side of the frame's edges, larger at the corners, the outer part beyond the visible frame), their
    // cursors, first-click resizing while the panel isn't key, and live resize. A borderless window gets none of that (its
    // frame view, NSNextStepFrame, has no resize region even with .resizable), and a hand-made rim of (nearly) transparent
    // pixels is at the mercy of the window server, which passes the mouse through a non-opaque window's transparent
    // pixels to the window below, and of the cursor, which an inactive app can't hold. The card fills the frame, so the zones lie on
    // its visible edges. While a move or a live resize is under way nothing else may change the frame (QuickChat.fit looks
    // at `isIdle`).
    /// Set around a window drag (QCDragView).
    var isMoving = false
    /// A drag from one of its empty areas ended: the user's place is where it is now, and a change of the content's height that was left
    /// out during it is retried.
    func moveEnded() {
        onMoved()
        (contentView as? QuickChatHostingView)?.onIntrinsicChange()
    }
    /// The user moved it.
    public var onMoved: () -> Void = {}
    /// Between the system's "will start" and "did end" of a live resize (a check calls these by hand).
    private(set) var isResizing = false
    private let resizes = QCObservers()
    public var isIdle: Bool { !isMoving && !isResizing && !inLiveResize }
    /// The user finished sizing it.
    public var onResized: () -> Void = {}
    /// Told of every pointer event the panel hands on to the window's own dispatch while the lightbox is up (a check reads it:
    /// a made-up event is dispatched to no tracking area's owner, so what the gate lets through is seen here); nil in the app.
    static var pointerDelivered: ((NSEvent) -> Void)?
    func beginResize() { isResizing = true }
    func endResize() {
        isResizing = false
        onResized()
    }

    /// The letter a ⌘ shortcut names, the way macOS's menus read a key. On a Latin layout it is the letter the layout
    /// gives the key (so Dvorak's V sits where it sits, and a key that gives another letter is that letter's shortcut).
    /// On a layout without Latin letters (Cyrillic: the V key gives "м") the shortcut stays on the key's place, which is
    /// what the same key means on a US keyboard.
    public static func shortcutLetter(_ e: NSEvent) -> String? {
        guard let c = e.charactersIgnoringModifiers?.lowercased(), !c.isEmpty else { return nil }
        if c.unicodeScalars.count == 1, let u = c.unicodeScalars.first, u.isASCII { return c }
        let place: [Int: String] = [QCKeyCode.a: "a", QCKeyCode.c: "c", QCKeyCode.v: "v", QCKeyCode.x: "x", QCKeyCode.z: "z",
                                    QCKeyCode.n: "n", QCKeyCode.w: "w", QCKeyCode.d: "d", QCKeyCode.j: "j", QCKeyCode.f: "f", QCKeyCode.g: "g", QCKeyCode.s: "s"]
        // (not the bracket keys: Ukrainian has ї and ґ on them, which stay their letters; ⌘[ and ⌘] are the US keys')
        // only a letter of another script falls back to the key's place: a digit, a symbol or a dead key stays as it is
        if c.unicodeScalars.count == 1, let u = c.unicodeScalars.first, u.properties.isAlphabetic, let l = place[Int(e.keyCode)] { return l }
        return c
    }

    /// cl_quick has no menu bar of its own, so the Edit keys are handled here: cut, copy, paste, select all, undo and
    /// redo go to whatever has the keyboard (the field, or a selected answer); ⌘N starts a new chat, ⌘W hides.
    public override func performKeyEquivalent(with e: NSEvent) -> Bool {
        // the picture viewer's lightbox, while it is up in this panel: Esc, ⌘W, ⌘Z, ⌘+ ⌘− ⌘0 are its (ImageViewer.swift), and
        // no other key is for what is behind the dim (⌘F, ⌘J, ⌘[ ⌘], ⌘D, the digit keys, a key a view behind would answer)
        if QCViewerOverlay.up?.window === self { return onViewerKey(e, self) }
        // ⌘D held to talk (QuickChat.holdTakes): Esc drops what was said and every other key does nothing. It stays FIRST, right after
        // the lightbox and before every other key routing here and in sendEvent: the Waiting list's ⌘↩ (Allow) and ⌘⌫ (Deny), the digit
        // keys and the chat's own chords must never fire in the middle of a hold, and a key added later goes below this line.
        if e.type == .keyDown, onHoldKey(e) { return true }
        // the digit keys (QCDigitKeys), by key code: no ⌘ digit is a text edit, and the key is taken at any step. Only while the
        // panel is the key window: ⌘1 typed in Settings is Settings', never the chat's size.
        if isKeyWindow, let action = QCDigitKeys.action(for: e) {
            takeDigit(action, e)
            return true
        }
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // ⌘[ and ⌘] (exactly ⌘): the previous and next message of the user's, matched by KEY CODE, so they work on any layout (the
        // Ukrainian х and ї are on those keys, and ї and ґ keep typing: shortcutLetter, which the Edit keys use, is left alone)
        // (only while the panel is the key window: ⌘[ typed in Settings or another app is never the chat's)
        // (⌥⌘[ and ⌥⌘]: the previous and next answer, the same way)
        if isKeyWindow {
            let mods = flags.intersection([.command, .option, .control, .shift])
            if mods == [.command] {
                switch Int(e.keyCode) {
                case QCKeyCode.leftBracket: if onNavigate(.previousPrompt) { return true }
                case QCKeyCode.rightBracket: if onNavigate(.nextPrompt) { return true }
                default: break
                }
            } else if mods == [.command, .option] {
                switch Int(e.keyCode) {
                case QCKeyCode.leftBracket: if onNavigate(.previousAnswer) { return true }
                case QCKeyCode.rightBracket: if onNavigate(.nextAnswer) { return true }
                default: break
                }
            }
        }
        // ⌥⇧⌘C (exactly those), matched by the letter the way the Edit keys are (shortcutLetter: on a layout without Latin
        // letters, Cyrillic, the C key's place): the whole chat as Markdown. macOS has no system shortcut on it and the
        // field's Edit keys never use ⌥⇧⌘. Only while the panel is the key window.
        if isKeyWindow, flags.intersection([.command, .option, .control, .shift]) == [.command, .option, .shift], Self.shortcutLetter(e) == "c" {
            guard !e.isARepeat else { return true }
            onCopyChat()
            return true
        }
        guard flags.contains(.command), !flags.contains(.control), !flags.contains(.option),
              let key = Self.shortcutLetter(e) else { return super.performKeyEquivalent(with: e) }
        let shift = flags.contains(.shift)
        var action: Selector?
        switch key {
        case "x": action = #selector(NSText.cut(_:))
        case "c" where shift: onCopyAnswer(); return true        // the answer, not the selection (⌘C copies that)
        case "c": action = #selector(NSText.copy(_:))
        case "v": action = #selector(NSText.paste(_:))
        case "a": action = #selector(NSText.selectAll(_:))
        case "z": action = shift ? Selector(("redo:")) : Selector(("undo:"))
        case "d" where !shift: onDictate(e.isARepeat, e.keyCode, e.timestamp); return true
        // moving in the chat (⌘J the latest, ⇧⌘J the start of the answer in view; ⌘[ ⌘] and ⌥⌘[ ⌥⌘] are above, by key code): taken only
        // when the chat window has something to scroll, and never a text edit, so the field keeps its keys
        case "j" where isKeyWindow: if onNavigate(shift ? .answerStart : .latest) { return true }
        // find in chat: ⌘F opens it (the field, an answer and a page all send it here first), ⌘G and ⇧⌘G step through the matches
        case "f" where isKeyWindow && !shift: if onFind() { return true }
        case "g" where isKeyWindow: if onFindStep(shift ? -1 : 1) { return true }
        // ⇧⌘S while a limit is full: the first free way on the stop offers (Ask on …, Switch to …), as a click on it. Taken either way, so
        // with none offered it does nothing at all, without a beep; one press, never a held key's repeats
        case "s" where isKeyWindow && shift:
            guard !e.isARepeat else { return true }
            if let tv = firstResponder as? NSTextView, tv.hasMarkedText() { tv.unmarkText() }
            onSpareSeat()
            return true
        case "n" where !shift: onNewChat(); return true
        case "w" where !shift: onClose(); return true
        default: break
        }
        // to the panel's own first responder (and up its chain), not the program's key window: the same thing in the app, where
        // this panel is the key window, and a check's panel (QCQuiet) is never key
        if let action, firstResponder?.tryToPerform(action, with: self) == true || sendEdit(action, self) { return true }
        return super.performKeyEquivalent(with: e)
    }

    public init() {
        // titled and resizable for the window server's own resize zones; the title bar is transparent and empty, and the
        // content goes under it (fullSizeContentView), so nothing of a title bar shows
        super.init(contentRect: NSRect(x: 0, y: 0, width: QuickChatRoot.width + 2 * QuickChatRoot.margin, height: 140),
                   styleMask: Self.style, backing: .buffered, defer: false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        if #available(macOS 11, *) { titlebarSeparatorStyle = .none }
        for b: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(b)?.isHidden = true }
        tabbingMode = .disallowed
        resizes.add(NSWindow.willStartLiveResizeNotification, of: self) { [weak self] in self?.beginResize() }
        resizes.add(NSWindow.didEndLiveResizeNotification, of: self) { [weak self] in self?.endResize() }
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = false     // dragging is QCDragSurface's (DragSurface.swift), from the empty areas only
        isMovable = QCDragView.movesWindow      // performDrag needs it; with moving off nothing, not even the window server, moves it
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
    }

    /// With Caps Lock on, macOS (not cl_quick) puts its own round "⇪" badge under the caret, in a text-input window of its
    /// own (TUINSWindow, a remote view) that it adds to the key window as a child. In the bar that lands on the picker row, so
    /// that window is kept invisible; the field shows a small Caps Lock mark of its own instead (QCField).
    public override func addChildWindow(_ child: NSWindow, ordered place: NSWindow.OrderingMode) {
        super.addChildWindow(child, ordered: place)
        if NSEvent.modifierFlags.contains(.capsLock), String(describing: type(of: child)).hasPrefix("TUI") {
            child.alphaValue = 0
            child.ignoresMouseEvents = true
        }
    }

    /// A digit key's action: an input method's composition in the field is committed first (the key would otherwise cut it
    /// short, or be read as part of it), then the action runs. A held key's repeats do nothing.
    private func takeDigit(_ action: QCDigitAction, _ e: NSEvent) {
        guard !e.isARepeat else { return }
        if let tv = firstResponder as? NSTextView, tv.hasMarkedText() { tv.unmarkText() }
        onDigit(action)
    }

    /// The digit keys without ⌘ (⌃ digits) are no key equivalents AppKit offers performKeyEquivalent first, and the
    /// field would take them as text: they are read here, before the event goes anywhere, and handled as the ⌘ digits are
    /// (QCDigitKeys). Caps Lock off again: a text-input window kept invisible for it is back to normal (macOS may reuse it).
    public override func sendEvent(_ event: NSEvent) {
        // a click of the person's ends Hold to talk's guard against Dictation's late words (the field is theirs again)
        if event.type == .leftMouseDown || event.type == .rightMouseDown || event.type == .otherMouseDown { onMouseDown() }
        // a pinch of the trackpad while the picture viewer is up in this panel zooms the picture, whichever view or responder
        // the window would have handed it to (the canvas, the overlay that has the keyboard, the hosting view, the chat's scroll
        // view behind): taken here, at the window, before it goes anywhere, as the keys below are.
        // (A real trackpad pinch never reached the app in this non-activating panel, 2026-12-01: this is for the day macOS delivers it.)
        if event.type == .magnify, let o = QCViewerOverlay.up, o.window === self {
            o.actions.pinch(event)
            return
        }
        // while the lightbox is up the pointer is its alone: the hidden chat's views (the messages' selectable text: an I-beam)
        // get no cursor-update event (enter and exit go on, so their hover states end), and the lightbox sets the pointer last
        // after any other event (QCViewerOverlay)
        if QCViewerOverlay.pointerEvents.contains(event.type), let o = QCViewerOverlay.up, o.window === self {
            if o.takesPointer(event) { return }
            Self.pointerDelivered?(event)
            super.sendEvent(event)
            o.pointerAfter(event)
            return
        }
        // the picture viewer's lightbox is up in this panel: no key is read for the chat behind the dim (⌃ digits, fn arrows,
        // ⇧fn, Esc's bars); it goes on as it is, to the lightbox (QCViewerOverlay, QuickChatPanel.performKeyEquivalent)
        if event.type == .keyDown, QCViewerOverlay.up?.window === self { super.sendEvent(event); return }
        // ⌘D held to talk (QuickChat.holdTakes): Esc drops what was said and every other key does nothing, before it goes anywhere.
        // It stays FIRST, right after the lightbox and before every other key read here (the digit keys, the function arrows, Esc's
        // bars, the Waiting list's keys): none of them may fire in the middle of a hold, and a key added later goes below this line.
        if event.type == .keyDown, onHoldKey(event) { return }
        if event.type == .keyDown, !event.modifierFlags.contains(.command), let action = QCDigitKeys.action(for: event) {
            takeDigit(action, event)
            return
        }
        // The chat's function-arrow keys (chatKey): fn↑ fn↓ step thinking, fn→ fn← the model, ⇧fn↑ ⇧fn↓ scroll the answers a
        // page. A Mac laptop has no Page Up, Page Down, End or Home keys: fn↑, fn↓, fn→ and fn← arrive as those key codes
        // with the function flag, indistinguishable from the dedicated keys (which do the same). They act while the field,
        // an answer or a page has the keyboard: read here, before the event goes anywhere (the field would scroll or move
        // its own caret), as the digit keys are. Not while the field is composing (marked text: an input method owns these
        // keys). A step key is taken even at the last step (it does nothing there); a scroll key only when the chat window
        // has answers to move in. The arrows themselves are never taken: they keep their text meaning.
        if event.type == .keyDown, isKeyWindow, (firstResponder as? NSTextView)?.hasMarkedText() != true,
           let key = Self.chatKey(keyCode: Int(event.keyCode), flags: event.modifierFlags) {
            switch key {
            case .step(let model, let by): onStep(model, by); return
            case .scroll(let nav): if onNavigate(nav) { return }
            }
        }
        // Esc (no modifier) closes the find bar, then the selection's bar, before it goes anywhere (the field's Esc, a page's):
        // so the first Esc closes the bar and the second hides the panel. Not while the field is composing.
        if event.type == .keyDown, isKeyWindow, Int(event.keyCode) == QCKeyCode.escape,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask).intersection([.command, .option, .control, .shift]).isEmpty,
           (firstResponder as? NSTextView)?.hasMarkedText() != true, onLayerEscape() { return }
        if event.type == .flagsChanged, !event.modifierFlags.contains(.capsLock) {
            for w in childWindows ?? [] where String(describing: type(of: w)).hasPrefix("TUI") && w.alphaValue == 0 {
                w.alphaValue = 1
                w.ignoresMouseEvents = false
            }
        }
        super.sendEvent(event)
    }

    /// What a chat key does: a step of the model (true) or of thinking (false), up (1) or down (-1), or a move of the answers.
    enum ChatKey: Equatable { case step(model: Bool, by: Int), scroll(QCNav) }

    /// The chat's key for a key code and modifiers, if it is one: fn↑ fn↓ (Page Up, Page Down, no modifier) thinking up, down;
    /// fn→ fn← (End, Home, no modifier) the model up, down; ⇧fn↑ ⇧fn↓ (⇧ only) the answers a page up, down. The function and
    /// numeric-pad flags are outside the comparison (a dedicated key has neither), so a ⌘, ⌥, ⌃ or other ⇧ combination is not
    /// ours, nor is ⇧End or ⇧Home.
    static func chatKey(keyCode: Int, flags: NSEvent.ModifierFlags) -> ChatKey? {
        let mods = flags.intersection(.deviceIndependentFlagsMask).intersection([.command, .option, .control, .shift])
        if mods.isEmpty {
            switch keyCode {
            case QCKeyCode.pageUp: return .step(model: false, by: 1)
            case QCKeyCode.pageDown: return .step(model: false, by: -1)
            case QCKeyCode.end: return .step(model: true, by: 1)
            case QCKeyCode.home: return .step(model: true, by: -1)
            default: return nil
            }
        }
        if mods == [.shift] {
            switch keyCode {
            case QCKeyCode.pageUp: return .scroll(.pageUp)
            case QCKeyCode.pageDown: return .scroll(.pageDown)
            default: return nil
            }
        }
        return nil
    }

    /// Titled (for the system's resize zones), resizable, the content under the title bar, and never activating cl_quick.
    static let style: NSWindow.StyleMask = [.titled, .resizable, .fullSizeContentView, .nonactivatingPanel]

    /// Hidden (Esc, ⌘W, ✕, the shortcut) with the pointer over an empty area: its open hand goes with it, at once (the
    /// occlusion notice the drag surfaces also act on comes later).
    public override func orderOut(_ sender: Any?) {
        onHide()
        super.orderOut(sender)
        quietKey = false
        QCDragView.dropHand()
    }

    // ── checks only (QCQuiet.on): never on a screen, never seen, never clicked, never the keyboard ────────────────────
    /// Whether the panel would be the key window now (QCQuiet: makeKey only notes it).
    var quietKey = false
    public override var isKeyWindow: Bool { QCQuiet.on ? quietKey : super.isKeyWindow }
    public override func makeKey() {
        guard QCQuiet.on else { return super.makeKey() }
        quietKey = true
        refocus()              // what becoming key does, without taking the keyboard from the session the checks run in
    }
    public override func makeKeyAndOrderFront(_ sender: Any?) {
        guard QCQuiet.on else { return super.makeKeyAndOrderFront(sender) }
        orderFrontRegardless(); makeKey()
    }
    public override func orderFrontRegardless() {
        if QCQuiet.on { alphaValue = 0 }       // off every screen already: no pointer reaches it
        super.orderFrontRegardless()
    }
    /// A titled window is held below the menu bar when it is ordered in; off every screen it stays where it was put.
    public override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        QCQuiet.on ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }

    /// The field takes the keyboard (the window's one QCTextView), unless it has it already.
    public func focusField() { focus(.input) }

    /// Key again (after a menu, Settings, a resize or a move took the keyboard elsewhere): the keyboard goes back to the
    /// field, unless some other text (a selected answer) has it.
    public override func becomeKey() {
        super.becomeKey()
        refocus()
    }
    private func refocus() { if !(firstResponder is NSText) { focusField() } }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }
    public override func cancelOperation(_ sender: Any?) { onEscape() }

    /// While the picture viewer's lightbox is up in this panel it keeps the keyboard: whatever outside it is handed the
    /// keyboard (the field on opening, a request for it, ⌘F, a model choice) is remembered as where it goes back to when the
    /// lightbox closes (QCViewerOverlay.remember), and nothing else changes.
    public override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        if let o = QCViewerOverlay.up, o.window === self {
            if let v = responder as? NSView, v === o || v.isDescendant(of: o) { return super.makeFirstResponder(responder) }
            o.remember(responder)
            return true
        }
        return super.makeFirstResponder(responder)
    }
}

/// The panel's content. It doesn't drag by itself (its SwiftUI views catch the mouse): QCDragSurface does, behind them.
public final class QuickChatHostingView: NSHostingView<QuickChatRoot> {
    public required init(rootView: QuickChatRoot) {
        super.init(rootView: rootView)
        // the transparent title bar is no safe area: the card starts at the window's top edge (QuickChatRoot also ignores it)
        if #available(macOS 13.3, *) { safeAreaRegions = [] }
        // Pictures and image files dropped anywhere on the panel (the bar, the chat, the header) are attached to the
        // message. A drag is no press: the drag surfaces (QCDragView, which move the window from a mouse-down) aren't
        // registered for it, so AppKit goes up to this view, and a drop never starts a move.
        registerForDraggedTypes([.fileURL] + rootView.parts.board.types)
    }
    @MainActor required dynamic init?(coder: NSCoder) { nil }

    private func takes(_ drag: NSDraggingInfo) -> Bool { rootView.parts.board.isDrag(drag.draggingPasteboard) }
    private func over(_ on: Bool) { rootView.parts.act(.dragOver(on)) }

    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard takes(sender) else { return super.draggingEntered(sender) }
        over(true)
        return .copy
    }
    public override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        takes(sender) ? .copy : super.draggingUpdated(sender)
    }
    public override func draggingExited(_ sender: NSDraggingInfo?) {
        over(false)
        super.draggingExited(sender)
    }
    public override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        takes(sender) ? true : super.prepareForDragOperation(sender)
    }
    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard takes(sender) else { return super.performDragOperation(sender) }
        over(false)
        return rootView.parts.act(.drop(sender.draggingPasteboard))
    }
    public override func draggingEnded(_ sender: NSDraggingInfo) {
        over(false)
        super.draggingEnded(sender)
    }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // This view covers the whole panel: nothing here may let the window server start a move.
    public override var mouseDownCanMoveWindow: Bool { false }
    /// Under the picture viewer's lightbox the pointer is the lightbox's (QCViewerOverlay): SwiftUI's own is not set.
    public override func cursorUpdate(with event: NSEvent) { if !QCViewerOverlay.covers(self) { super.cursorUpdate(with: event) } }

    /// Called (once per turn of the run loop) when the content's ideal size changed (a line more in the field, say), and
    /// when its size constraints did: the least height macOS holds the window to. Should SwiftUI change that least height
    /// AFTER the ideal one (the likely reason a macOS 26 runner kept the bar three lines tall), fit() sets the smaller frame
    /// while the old least height still stands, AppKit takes the frame back (the top edge staying), and without this
    /// nothing fits again once the least height comes down: the bar keeps the lines just deleted. Fitting again when the
    /// constraints change ends at the content's height in either order (Checks/panel: "late least height").
    public var onIntrinsicChange: () -> Void = {}
    /// Set while QuickChat.fit() changes the frame: the constraint updates that change brings are its own.
    public var fitting = false
    private var told = false
    public override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        tell()
    }
    public override func updateConstraints() {
        super.updateConstraints()
        if !fitting { tell() }
    }
    private func tell() {
        guard !told else { return }
        told = true
        DispatchQueue.main.async { [weak self] in self?.told = false; self?.onIntrinsicChange() }
    }
}
