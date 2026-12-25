// The UI module (Modules/quick_ui): the small windows over the chat's panel: the usage card, the keys list and the bar over a selection, each
// a child of the panel just above a part of it. Which panel that is, the app says (its one chat panel on screen).

import AppKit
import SwiftUI

/// The content view of an interactive QCFloat: it sets the pointer over the float itself (see QCFloat). Over a QCCursorView
/// (what `qcPointingHand()` puts behind a control) the pointing hand, over anything else the arrow. One tracking area (cursor
/// updates, moves, enter and exit; active always, so it works with the panel under it as the key window), and the answer is
/// decided here from where the pointer is, never from competing areas.
final class QCFloatHost: NSHostingView<AnyView> {
    /// The pointer is on the float and the panel under it has its cursor rectangles off.
    private(set) var holdingPanel = false

    /// The cursor for a point of this view (its own coordinates, as the event gives them after `convert(_:from:)`).
    func cursor(at p: NSPoint) -> NSCursor { overHand(p, in: self) ? .pointingHand : .arrow }

    private func overHand(_ p: NSPoint, in v: NSView) -> Bool {
        for s in v.subviews where !s.isHidden {
            if s is QCCursorView, s.convert(s.bounds, to: self).contains(p) { return true }
            if overHand(p, in: s) { return true }
        }
        return false
    }

    /// The one area of ours (visible rect: it follows the view's size by itself), there from the moment the view is in a
    /// window. The hosting view has its own besides, which SwiftUI's hover depends on.
    static let trackingOptions: NSTrackingArea.Options = [.cursorUpdate, .mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect]
    private(set) var pointerArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = pointerArea, trackingAreas.contains(a) { return }
        let a = NSTrackingArea(rect: .zero, options: Self.trackingOptions, owner: self, userInfo: nil)
        pointerArea = a
        addTrackingArea(a)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { updateTrackingAreas() }
    }

    /// How a cursor is put on (the checks take it over, so none is set on the real pointer).
    var apply: (NSCursor) -> Void = { $0.set() }
    private func point(_ e: NSEvent) -> NSPoint { convert(e.locationInWindow, from: nil) }
    // super first (the hosting view's own handling feeds SwiftUI's hover), then the cursor, so ours is the last set
    override func cursorUpdate(with event: NSEvent) { super.cursorUpdate(with: event); apply(cursor(at: point(event))) }
    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); apply(cursor(at: point(event))) }
    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); holdPanel(); apply(cursor(at: point(event))) }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); releasePanel() }

    /// The panel's cursor rectangles (its text views' I-beam) are off while the pointer is on the float.
    func holdPanel() {
        guard !holdingPanel, let panel = window?.parent else { return }
        holdingPanel = true
        heldPanel = panel
        QCCursorRects.hold(panel, by: self)
    }

    /// Back on, rebuilt (so the panel's own pointer, the I-beam over its field, returns at the pointer's next move), unless
    /// someone else holds them off too (the picture viewer's lightbox): then when that one lets go (QCCursorRects).
    func releasePanel() {
        guard holdingPanel else { return }
        holdingPanel = false
        if let panel = heldPanel { QCCursorRects.release(panel, by: self) }
        heldPanel = nil
    }
    /// The panel held (the float may be taken off it before the pointer leaves).
    private weak var heldPanel: NSWindow?
}

/// A small window of its own just above a part of the row (the usage card, the keys list): it draws over the field (an
/// AppKit view that anything drawn in the row's own view would sit under) and takes no part in the row's layout or the
/// mouse. One window each, made the first time; a child of the panel, so it moves with it, and taken away when the
/// pointer leaves (the card), on a click elsewhere or Esc (the keys), or when the panel hides.
///
/// The pointer over an interactive one (the keys list) is the float's own to set: the window is never key, and the panel
/// under it is (its text views keep asking for the I-beam, also over the float). The float's content view tracks the pointer
/// (cursor updates and moves, active always) and sets the pointing hand over a tab (a QCCursorView, as everywhere in the
/// app) and the arrow over the rest, and the panel's cursor rectangles are off while the pointer is on the float, back
/// (rebuilt) when it leaves or the float goes.
@preconcurrency @MainActor public final class QCFloat {
    /// The panel on screen it is shown over; nil: none.
    private let panel: () -> NSWindow?
    public init(panel: @escaping () -> NSWindow?) { self.panel = panel }
    /// Where it is on screen while shown (the checks).
    var shownFrame: NSRect? { window?.isVisible == true ? window?.frame : nil }
    enum Align { case center, trailing }
    private var window: NSPanel?
    private var host: QCFloatHost?

    /// Shows a view above a frame of the panel's hosting view (its top-left space), centred on it or right-aligned with
    /// it, kept inside the panel's width. False when there is nothing to show it above (no panel on screen, no frame).
    @discardableResult func show(_ view: some View, above frame: CGRect, align: Align = .center, interactive: Bool = false) -> Bool {
        guard frame != .zero, let panel = panel(), let cv = panel.contentView else { return false }
        let view = AnyView(view)
        let w: NSPanel
        if let window, let host { host.rootView = view; w = window } else {
            w = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = true
            w.isReleasedWhenClosed = false
            let h = QCFloatHost(rootView: view)
            w.contentView = h
            window = w; host = h
        }
        // the usage card is only looked at (the pointer goes through it); the keys list has a track to press
        w.ignoresMouseEvents = !interactive
        w.acceptsMouseMovedEvents = interactive          // its tracking area gets the pointer's moves (QCFloatHost)
        let size = host!.fittingSize
        // the frame's top edge, from the hosting view's top-left space to the screen
        let anchor = align == .center ? frame.midX : frame.maxX
        let top = cv.convert(NSPoint(x: anchor, y: cv.isFlipped ? frame.minY : cv.bounds.height - frame.minY), to: nil)
        let onScreen = panel.convertPoint(toScreen: top)
        var x = align == .center ? onScreen.x - size.width / 2 : onScreen.x - size.width
        x = min(max(x, panel.frame.minX + 4), panel.frame.maxX - 4 - size.width)
        w.setFrame(NSRect(x: x, y: onScreen.y + 2, width: size.width, height: size.height), display: true)
        if w.parent !== panel { w.parent?.removeChildWindow(w); panel.addChildWindow(w, ordered: .above) }
        w.orderFront(nil)
        return true
    }

    /// The bar over a selection, centred over `frame`.
    public func show(bar: QCQuickBar, above frame: CGRect) -> Bool { show(bar, above: frame, interactive: true) }

    public func hide() {
        guard let w = window else { return }
        host?.releasePanel()          // hidden under the pointer gets no mouse-exit: the panel's own pointer is back at once
        w.parent?.removeChildWindow(w)
        w.orderOut(nil)
    }

    /// Its content view while it exists (the checks read the pointer from it).
    var contentHost: QCFloatHost? { host }
    /// Whether a window is this one's (a press on it).
    func owns(_ w: NSWindow?) -> Bool { w != nil && w === window }
    /// Its window number while it is shown (a check makes a press on it), else 0.
    var windowNumber: Int { window?.isVisible == true ? window?.windowNumber ?? 0 : 0 }
}
