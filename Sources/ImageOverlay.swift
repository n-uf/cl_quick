// ImageOverlay: the picture viewer's lightbox (ImageViewer.swift holds its state). A view over the whole content of the chat
// panel, inside QuickChatPanel and never a window of its own. The panel is one window with a clear top strip: the capsule
// (zoom group, divider, drawing group) centred in it and the ✕ (the chat's own close button, with Cancel left of it while
// there are marks not yet saved) at its right end, then the picture's surface under it,
// edge to edge with rounded corners, no frame, no dim. The chat's own content is hidden under it (QCLightboxState), so
// nothing but the capsule, the ✕ and the surface is drawn. A picture larger than the surface moves inside it, clipped to
// its corners; nothing else moves. A press in the clear strip, off the capsule and the ✕, drags the window, and so does a press
// anywhere on the picture with ⌘ held (the open hand), whatever the pencil or a zoomed picture would do with it. While it is up
// the lightbox alone sets the pointer (cursor(at:)). No motion: everything is there or not.
//
// Layout (QCViewerLayout, ImageEdit.swift) is a pure function of the panel's size.

import AppKit
import SwiftUI
import cl_quick_ui

/// The lightbox: the picture's surface, the capsule, the ✕ and (while the pen's settings are out) their card.
final class QCViewerOverlay: NSView {
    unowned let viewer: QCImageViewer
    let canvas = QCCanvasView(frame: .zero)
    /// The chat's darker capsule at the strip's right end, behind the ✕ and (when it is shown) Cancel; the ✕ never moves, the
    /// capsule grows to its left. (A plain layer: the keys are transparent hosts on it.)
    let cornerCap: NSView = {
        let v = NSView(frame: .zero)
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor(QCCornerButton.capsuleFill).cgColor
        v.layer?.cornerRadius = QCCornerButton.radius
        if #available(macOS 10.15, *) { v.layer?.cornerCurve = .continuous }
        return v
    }()
    /// The ✕, at the right end of the strip.
    let closeKey: QCViewerHost<QCViewerClose>
    /// Cancel, just left of the ✕: out only while the picture has marks not yet saved.
    let cancelKey: QCViewerHost<QCViewerCancel>
    /// Apply, in the ✕'s place while there are marks not yet saved (the ✕ is out then): closes and keeps the marks.
    let applyKey: QCViewerHost<QCViewerApply>
    /// The capsule: the zoom group, a divider, and the drawing group (not for a picture that can't be drawn on).
    let capsule: QCViewerHost<QCViewerCapsule>
    let card: QCViewerHost<QCPenCard>
    /// Where everything was put last (relayout).
    private(set) var placed: QCViewerLayout.Placed?
    /// Who had the keyboard before the lightbox took it (the field, mostly), given back when it goes.
    private weak var previous: NSResponder?
    private var keyObserver: NSObjectProtocol?

    /// The chat panel the lightbox lies in (the one on screen, else the one there is).
    static func panel() -> QuickChatPanel? {
        let panels = NSApp.windows.compactMap { $0 as? QuickChatPanel }
        return panels.first { $0.isVisible } ?? panels.first
    }

    /// The view the lightbox is added to in that panel: its slot over the whole content (QCLightboxSlot). It is the root's
    /// last overlay, so it is looked for from the last of the hosting view's subviews back: SwiftUI puts a platform view in a
    /// view of its own, so the slot is one of them or a subview of one. nil: the content has none (not laid out yet).
    static func slot(in panel: NSWindow?) -> QCLightboxSlotView? {
        guard let content = panel?.contentView else { return nil }
        for v in content.subviews.reversed() {
            if let s = v as? QCLightboxSlotView { return s }
            if let s = v.subviews.lazy.compactMap({ $0 as? QCLightboxSlotView }).first { return s }
        }
        return nil
    }
    /// How a new lightbox finds its slot (a check replaces it to see a panel with none).
    static var findSlot: (NSWindow?) -> QCLightboxSlotView? = { slot(in: $0) }

    init(viewer: QCImageViewer, frame: NSRect) {
        self.viewer = viewer
        closeKey = QCViewerHost(rootView: QCViewerClose(viewer: viewer))
        cancelKey = QCViewerHost(rootView: QCViewerCancel(viewer: viewer))
        applyKey = QCViewerHost(rootView: QCViewerApply(viewer: viewer))
        capsule = QCViewerHost(rootView: QCViewerCapsule(viewer: viewer))
        card = QCViewerHost(rootView: QCPenCard(viewer: viewer))
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        wantsLayer = true                          // clear: no dim, the strip and the surface's corners show what is behind the window
        canvas.viewer = viewer
        addSubview(canvas)
        addSubview(capsule)
        addSubview(cornerCap)
        addSubview(closeKey)
        addSubview(cancelKey)
        addSubview(applyKey)
        cancelKey.isHidden = true
        applyKey.isHidden = true
        addSubview(card)
        card.isHidden = true
        setAccessibilityRole(.group)
        setAccessibilityLabel("Image")
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // a press here never starts a move of the panel
    override var mouseDownCanMoveWindow: Bool { false }

    /// A press in the clear strip (the picture's surface, the capsule, the ✕ and the card take their own): it drags the
    /// window, as the chat's own header does (QCDragView.mouseDown), and never closes the lightbox. The panel is told it is
    /// moving (nothing else changes its frame meanwhile), the closed hand is shown for as long as the drag lasts, and
    /// performDrag returns on mouse-up. How the drag is run is a window's call (`drag`; a check replaces it, as it has no
    /// real press to hand the window server). Afterwards the lightbox grows the panel from where it was left.
    static var drag: (NSWindow, NSEvent) -> Void = { w, e in
        let panel = w as? QuickChatPanel
        panel?.isMoving = true
        NSCursor.closedHand.push()
        w.performDrag(with: e)
        NSCursor.pop()
        panel?.isMoving = false
    }
    override func mouseDown(with event: NSEvent) {
        let at = convert(event.locationInWindow, from: nil)
        if let zone = cardZone(at: at), let w = window { Self.trackResize(w, self, zone); return }
        guard let p = placed, QCViewerLayout.dragsWindow(at: at, in: p) else { return }
        dragWindow(event)
    }

    /// The window dragged from a press: in the clear strip, or anywhere on the picture with ⌘ held (QCCanvasView.mouseDown).
    /// Afterwards the lightbox grows the panel from where it was left, and the pointer is the one of where it is now.
    func dragWindow(_ event: NSEvent) {
        guard let w = window else { return }
        Self.drag(w, event)
        QuickChat.shared.lightboxMoved()
        refreshCursor()
    }

    /// Whether ⌘ is held now (a check replaces it: no key can be pressed there). Over the picture it is the window's open hand:
    /// a press with it moves the window, never draws or pans.
    static var commandHeld: () -> Bool = { NSEvent.modifierFlags.contains(.command) }
    /// A pinch that reaches the overlay (it has the keyboard, and a gesture may go to the first responder as well as to the view
    /// under the pointer): the same zoom as the canvas's. (The panel takes it first: QuickChatPanel.sendEvent.)
    override func magnify(with event: NSEvent) { viewer.pinch(event) }
    /// ⌘ pressed or let go over the picture: its pointer changes at once.
    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        refreshCursor()
    }

    /// The window's resize zones (a band inside every edge, a square at every corner: QCViewerLayout.inResizeZone) are the
    /// window server's: nothing of the lightbox (the strip's drag, the canvas, a key) takes a press there, so every edge and
    /// corner resizes. (The ✕ keeps its own place, which a corner square touches.)
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        if QCViewerLayout.inResizeZone(p, in: bounds.size), !(placed?.corner ?? closeKey.frame).contains(p) { return nil }
        // the picture card's visible top edge and top corners (44 pt under the window's own) are the overlay's: it resizes
        if cardZone(at: p) != nil { return self }
        return super.hitTest(point)
    }

    // ── resizing from the picture card's visible top ───────────────────────────────────────────────────────────────────────
    // The window's own top edge is 44 pt above the card, in the clear strip, where nobody looks for it: the card's top edge and
    // its two top corners (the same zone sizes as AppKit's: a 6 pt band, a 14 pt square) resize the window as the window's edge
    // and corners would: the bottom stays put and the top moves (the right or the left edge stays with the other corner).
    // Every step goes through the same path as a drag by the window's own zones: the guard's limits (windowWillResize), the
    // live fill of the zoom (windowDidResize), and, when it is let go, the hug and the anchor (onResized).

    /// The card zone under a point of the overlay, none under the card's colour card or a visible key.
    func cardZone(at p: CGPoint) -> QCViewerLayout.CardZone? {
        guard let z = QCViewerLayout.cardZone(at: p, in: bounds.size) else { return nil }
        if !card.isHidden, card.frame.contains(p) { return nil }
        return z
    }

    /// The pointer of a card zone: the frame-resize pointer of its edge or corner (macOS 15), else the up-and-down one.
    static func resizeCursor(_ zone: QCViewerLayout.CardZone) -> NSCursor {
        if #available(macOS 15.0, *) {
            switch zone {
            case .top: return NSCursor.frameResize(position: .top, directions: .all)
            case .topLeft: return NSCursor.frameResize(position: .topLeft, directions: .all)
            case .topRight: return NSCursor.frameResize(position: .topRight, directions: .all)
            }
        }
        return .resizeUpDown
    }

    /// The pointer of a window zone (the window's own edge or corner): the frame-resize pointer of it (macOS 15), else the
    /// left-right one on the sides and the up-down one elsewhere.
    static func windowCursor(_ zone: QCViewerLayout.WindowZone) -> NSCursor {
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition
            switch zone {
            case .top: position = .top
            case .bottom: position = .bottom
            case .left: position = .left
            case .right: position = .right
            case .topLeft: position = .topLeft
            case .topRight: position = .topRight
            case .bottomLeft: position = .bottomLeft
            case .bottomRight: position = .bottomRight
            }
            return NSCursor.frameResize(position: position, directions: .all)
        }
        return zone == .left || zone == .right ? .resizeLeftRight : .resizeUpDown
    }

    /// What runs a drag from a card zone (a check replaces it: no pointer can be driven there). The default tracks the pointer
    /// until it is let go, step by step through `resizeBegin`, `resizeApply` and `resizeEnd`.
    static var trackResize: (NSWindow, QCViewerOverlay, QCViewerLayout.CardZone) -> Void = { w, o, zone in
        // the panel is held from the start to the end of the drag: whatever happens to the overlay meanwhile (the viewer closed
        // by a key, a send, the chat), the panel is told the drag is over, so it is never left "being sized"
        guard let panel = o.resizeBegin() else { return }
        defer { o.resizeEnd(panel) }
        let start = panel.frame, from = pointerLocation()
        resizeCursor(zone).push()
        defer { NSCursor.pop() }
        while let e = nextResizeEvent(w) {
            if e.type == .leftMouseUp || o.window !== panel { break }          // (let go, or the viewer closed: nothing left to size)
            let m = pointerLocation()
            o.resizeApply(zone, on: panel, from: start, dx: m.x - from.x, dy: m.y - from.y)
        }
    }
    /// The next drag or release of the pointer, waited for in the event-tracking mode (a check replaces both of these).
    static var nextResizeEvent: (NSWindow) -> NSEvent? = { w in
        w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true)
    }
    static var pointerLocation: () -> NSPoint = { NSEvent.mouseLocation }

    /// A drag begins: the panel is told it is being sized (nothing else changes its frame meanwhile), and handed back: it is
    /// the drag's, even if the overlay is gone before it ends.
    func resizeBegin() -> QuickChatPanel? {
        guard let p = window as? QuickChatPanel else { return nil }
        p.beginResize()
        return p
    }

    /// One step: the pointer is `dx`, `dy` (screen points, y up) from where the drag began (`start`, the panel's frame then).
    /// The top edge follows it up or down with the bottom fixed, and never above the screen's visible frame (under the menu
    /// bar), as AppKit's own top-edge resize stops; a top corner also takes the width, the left one keeping the right edge, the
    /// right one the left. The size is the guard's (the least the layout needs, the cap, what the chat's own content needs).
    func resizeApply(_ zone: QCViewerLayout.CardZone, on p: QuickChatPanel, from start: NSRect, dx: CGFloat, dy: CGFloat) {
        var w = start.width, h = start.height + dy
        if let vis = QuickChat.shared.lightboxVisible { h = min(h, vis.maxY - start.minY) }
        switch zone {
        case .top: break
        case .topLeft: w = start.width - dx
        case .topRight: w = start.width + dx
        }
        let proposed = NSSize(width: w, height: h)
        let s = p.delegate?.windowWillResize?(p, to: proposed) ?? proposed
        var f = NSRect(x: start.minX, y: start.minY, width: s.width, height: s.height)
        if zone == .topLeft { f.origin.x = start.maxX - s.width }
        p.setFrame(f, display: true)
    }

    /// The drag is let go: the panel is sized by the hug (and the anchor is where it was left): QuickChat's onResized.
    func resizeEnd(_ p: QuickChatPanel) {
        p.endResize()
        if window != nil { refreshCursor() }
    }

    /// A press in the clear strip must reach this window, not the one behind it: a non-opaque window passes the mouse through
    /// its fully transparent pixels, so the strip is filled with a near-invisible black (1 % alpha) while the lightbox is up.
    static let stripFill = NSColor(white: 0, alpha: 0.01)
    override func draw(_ dirtyRect: NSRect) {
        Self.stripFill.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: QCViewerLayout.strip).fill()
    }

    // ── the pointer ───────────────────────────────────────────────────────────────────────────────────────────────────
    // While it is up the lightbox alone decides the pointer over the panel: the chat's own cursor rectangles are off (the
    // field's I-beam) and its tracking areas set nothing (QCImageViewer.covers); one area of the lightbox's own sets it on
    // every move from where the pointer is. Given back when it goes.

    /// How a cursor is put on (checks take it over, so none is set on the real pointer).
    static var applyCursor: (NSCursor) -> Void = { $0.set() }
    /// The window whose cursor rectangles the lightbox holds off.
    private weak var held: NSWindow?
    private var pointerArea: NSTrackingArea?

    /// The pointer at a point of the lightbox, worked out from the layout alone (no view of it sets one):
    ///   - the card: the pointing hand on a thickness or a colour, the arrow on its padding and labels;
    ///   - the ✕: the pointing hand on all of it;
    ///   - the capsule: the pointing hand on a key that can be pressed, the arrow on the percent (a value, not a key), on a
    ///     greyed key (Fit while fitted), on the divider and on the padding;
    ///   - the picture's surface (its rounded corners too): while drawing the pen's pointer (a ring the size of the mark for
    ///     the pen and the highlighter, the crosshair for the box and the arrow); else the open hand when it is larger than
    ///     the surface, the closed one while a drag pans it, the arrow when it is all in view;
    ///   - the clear strip round the capsule and the ✕: the arrow (a press there drags the window).
    func cursor(at p: NSPoint) -> NSCursor {
        if canvas.panning { return .closedHand }          // a drag pans it, wherever the pointer has gone meanwhile
        if canvas.stroking { return penCursor }           // a mark is being drawn: the pen's pointer stays with it
        if !card.isHidden, card.frame.contains(p) {
            return QCPenCard.key(at: CGPoint(x: p.x - card.frame.minX, y: p.y - card.frame.minY)) != nil ? .pointingHand : .arrow
        }
        if (!closeKey.isHidden && closeKey.frame.contains(p)) || (!cancelKey.isHidden && cancelKey.frame.contains(p))
            || (!applyKey.isHidden && applyKey.frame.contains(p)) { return .pointingHand }
        if capsule.frame.contains(p) {
            let items = QCViewerBar.items(editable: viewer.editable, pencil: viewer.pencil)
            let item = QCViewerBar.item(at: CGPoint(x: p.x - capsule.frame.minX, y: p.y - capsule.frame.minY), in: items)
            return item.map { viewer.enabled($0) } == true ? .pointingHand : .arrow
        }
        // the window's own edges and corners (the chat's cursor rectangles are off while the lightbox is up, so nothing else
        // shows the window's resize pointers): the frame-resize pointer of each
        if let zone = QCViewerLayout.windowZone(at: p, in: bounds.size) { return Self.windowCursor(zone) }
        if let zone = cardZone(at: p) { return Self.resizeCursor(zone) }          // the card's top edge and corners resize the window
        if canvas.frame.contains(p) {
            if Self.commandHeld() { return .openHand }          // ⌘ over the picture: a press moves the window
            if viewer.pencil { return penCursor }
            return .openHand          // a picture larger than its surface pans, one that all shows moves the window: the open hand both ways
        }
        return .arrow
    }

    /// The pen's pointer over the picture: the crosshair for the box and the arrow; a ring as wide as the mark on the
    /// screen for the pen and the highlighter (at least 6 pt, so it is seen; at most 64).
    var penCursor: NSCursor {
        let pen = viewer.pen
        guard pen.tool == .pen || pen.tool == .highlighter else { return .crosshair }
        let w = QCStroke(points: [], tool: pen.tool, ink: pen.ink, thickness: pen.thickness).width(forPixels: canvas.pixels) * canvas.scale
        return Self.ring(diameter: w, scale: window?.backingScaleFactor ?? viewer.backing)
    }
    private struct RingKey: Hashable { let halfPoints: Int; let scale: Int }
    private static var rings: [RingKey: NSCursor] = [:]
    /// A round pointer of `diameter` points (to the half point): a light ring on a dark one, its hot spot in the middle,
    /// drawn in pixels of the screen's `scale`. One made per size and scale, and kept.
    static func ring(diameter: CGFloat, scale: CGFloat = 2) -> NSCursor {
        let d = min(max(diameter, 6), 64)
        let key = RingKey(halfPoints: Int((d * 2).rounded()), scale: max(Int(scale.rounded()), 1))
        if let c = rings[key] { return c }
        let r = CGFloat(key.halfPoints) / 4
        let side = (2 * r + 4).rounded(.up)
        let px = Int(side) * key.scale
        let image = NSImage(size: NSSize(width: side, height: side))
        if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            rep.size = NSSize(width: side, height: side)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            let ring = NSBezierPath(ovalIn: NSRect(x: side / 2 - r, y: side / 2 - r, width: 2 * r, height: 2 * r))
            NSColor.black.withAlphaComponent(0.6).setStroke(); ring.lineWidth = 2.5; ring.stroke()
            NSColor.white.setStroke(); ring.lineWidth = 1; ring.stroke()
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        let cursor = NSCursor(image: image, hotSpot: NSPoint(x: side / 2, y: side / 2))
        rings[key] = cursor
        return cursor
    }

    /// Whether `w` is the window under the pointer: no pointer is set for it under Settings or another app's window. (A
    /// check replaces it: its panel is never under the real pointer.) Asked when the lightbox sets the pointer on its own
    /// (refreshCursor, releaseCursor); an event of its tracking area has just come from the window under the pointer.
    static var underPointer: (NSWindow) -> Bool = { w in
        w.isVisible && NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == w.windowNumber
    }
    /// Where the pointer is, in the window (a check replaces it).
    static var pointer: (NSWindow) -> NSPoint = { $0.mouseLocationOutsideOfEventStream }

    /// The pointer set for where it is now (after the pencil, the tool or the zoom changed under it, or a pan ended).
    func refreshCursor() {
        guard let w = window, Self.underPointer(w) else { return }
        let p = convert(Self.pointer(w), from: nil)
        if bounds.contains(p) { Self.applyCursor(cursor(at: p)) }
    }
    /// A pan let go: the pointer of where it is now; let go outside the panel (another window under it), the arrow, so the
    /// closed hand is not left behind.
    func panEnded() {
        guard let w = window else { return }
        if Self.underPointer(w) { refreshCursor() } else { Self.applyCursor(.arrow) }
    }
    private func setCursor(_ e: NSEvent) {
        Self.applyCursor(cursor(at: convert(e.locationInWindow, from: nil)))
    }

    // The window hands the pointer's events to the owners of tracking areas, and the hidden chat's views (the selectable text of
    // the messages is a SwiftUI view with an I-beam of its own, whatever SwiftUI's hit testing says) still own some, over the
    // whole picture. So the lightbox decides at the window (QuickChatPanel.sendEvent), where every such event passes:
    //   - a cursor-update event of an area that is not the lightbox's is not delivered (the lightbox's pointer is set from where
    //     the pointer is instead): that event is what puts an I-beam on;
    //   - anything else is delivered, enter and exit included (the chat's hover states, a card's ✕ under the pointer when the
    //     viewer opened, must end when the pointer leaves, as they do anywhere), and then the lightbox sets the pointer again,
    //     so its is the last word.
    // Nothing of the chat is removed or turned off: it is back the moment the lightbox goes (the window sends it all again).

    /// The kinds of event that can set the pointer.
    static let pointerEvents: Set<NSEvent.EventType> = [.cursorUpdate, .mouseMoved, .mouseEntered, .mouseExited]
    /// The owner of the tracking area an event comes from (a check replaces it: no area of the window sends a made-up event).
    static var areaOwner: (NSEvent) -> AnyObject? = { $0.trackingArea?.owner }

    /// Whether an owner of a tracking area is the lightbox's: the overlay or a view in it.
    func owns(_ owner: AnyObject) -> Bool {
        guard let v = owner as? NSView else { return false }
        return v === self || v.isDescendant(of: self)
    }

    /// Whether the event is a cursor-update of an area that is not the lightbox's (the chat's): it is not to be delivered, and
    /// the pointer is set for the lightbox where the pointer is. Enter and exit events, a plain move, and every event of the
    /// lightbox's own areas go on.
    func takesPointer(_ event: NSEvent) -> Bool {
        guard event.type == .cursorUpdate, let owner = Self.areaOwner(event), !owns(owner) else { return false }
        setCursor(event)
        return true
    }

    /// An event of the pointer was delivered: the lightbox's pointer is the last word, where the pointer still is inside the
    /// lightbox (an exit that leaves the panel sets none: another window's pointer is its own).
    func pointerAfter(_ event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if bounds.contains(p) { Self.applyCursor(cursor(at: p)) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = pointerArea, trackingAreas.contains(a) { return }
        let a = NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        pointerArea = a
        addTrackingArea(a)
    }
    override func cursorUpdate(with event: NSEvent) { setCursor(event) }
    override func mouseMoved(with event: NSEvent) { setCursor(event) }
    override func mouseEntered(with event: NSEvent) { setCursor(event) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let w = window, held !== w else { return }
        if let old = held { QCCursorRects.release(old, by: self) }
        QCCursorRects.hold(w, by: self)
        held = w
        refreshCursor()
    }

    /// The chat's pointer back: its cursor rectangles on and rebuilt (unless the usage card still holds them,
    /// QCCursorRects), and the pointer the chat has where it is now.
    private func releaseCursor() {
        guard let w = held else { return }
        held = nil
        QCCursorRects.release(w, by: self)
        if Self.underPointer(w), let c = QCDragView.cursor(at: Self.pointer(w), in: w) { Self.applyCursor(c) }
    }

    /// Esc closes it, and so does Return (✕ carries the keyboard's focus ring: it is the button Return presses); nothing else
    /// typed goes to the field behind the dim.
    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]).isEmpty
        if plain, [53, 36, 76].contains(event.keyCode) { viewer.close() }
    }
    override func cancelOperation(_ sender: Any?) { viewer.close() }
    override func accessibilityPerformCancel() -> Bool { viewer.close(); return true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true          // (the strip's near-invisible fill is as wide as the panel)
        guard viewer.overlay === self else { return }
        relayout()          // (the fit does not depend on the panel's size: it is what fits the most the panel may be; while the user
                            // sizes the panel the zoom fills the surface from the window's own size: QCLightboxResizeGuard.windowDidResize)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        viewer.backingChanged()
    }

    /// Everything where it belongs (QCViewerLayout.place): the picture's surface under the strip (a larger picture moves
    /// inside it), the ✕ and the capsule in the strip, and the card dropped from the colour dot.
    func relayout() {
        let size = bounds.size
        let p = QCViewerLayout.place(in: size, editable: viewer.editable, pencil: viewer.pencil, marks: viewer.hasUnsavedMarks)
        placed = p
        if canvas.frame != p.surface { canvas.frame = p.surface }
        canvas.clampCentre()
        canvas.needsDisplay = true
        cornerCap.frame = p.corner
        closeKey.frame = p.close
        closeKey.isHidden = !p.cancel.isEmpty          // (Apply takes its place while there are marks not yet saved)
        cancelKey.isHidden = p.cancel.isEmpty
        applyKey.isHidden = p.cancel.isEmpty
        if !p.cancel.isEmpty { cancelKey.frame = p.cancel; applyKey.frame = p.apply }
        capsule.frame = p.capsule
        let showCard = viewer.settingsOpen && viewer.pencil && viewer.editable
        card.isHidden = !showCard
        if showCard {
            let items = QCViewerBar.items(editable: true, pencil: true)
            let along = QCViewerBar.offset(of: .colour, in: items) ?? 0
            let dot = CGRect(x: p.capsule.minX + along, y: p.capsule.minY + QCViewerBar.pad, width: QCViewerBar.key, height: QCViewerBar.key)
            card.frame = QCViewerLayout.card(QCPenCard.size, dot: dot, in: size)
        }
        window?.invalidateShadow()          // the window's shadow is that of what is drawn: the capsule, the ✕ and the surface
    }

    /// The lightbox takes the keyboard from the field while it is up (nothing typed lands behind the dim), and takes it
    /// back if the panel was away and the field was handed the keyboard on its return.
    func takeKeyboard() {
        guard let w = window else { return }
        previous = w.firstResponder
        w.makeFirstResponder(self)
        keyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: w, queue: .main) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, let w = self.window, w.firstResponder !== self else { return }
                w.makeFirstResponder(self)
            }
        }
    }

    /// Something outside the lightbox was handed the keyboard while it is up (the panel's makeFirstResponder says so: the
    /// field's focus tick, ⌘F, a choice): it is where the keyboard goes back to when the lightbox goes.
    func remember(_ responder: NSResponder?) { previous = responder }

    /// Gone: out of the panel, the keyboard back where it was.
    func tearDown() {
        if let o = keyObserver { NotificationCenter.default.removeObserver(o) }
        keyObserver = nil
        // (the keyboard may be in the lightbox's own buttons: a press on one, the focus ring's Tab)
        if let w = window, let r = w.firstResponder as? NSView, r === self || r.isDescendant(of: self) {
            if let p = previous as? NSView, p.window === w { w.makeFirstResponder(p) }
            else { (w as? QuickChatPanel)?.focusField() }
        }
        removeFromSuperview()
        releaseCursor()
    }
}

/// Where the lightbox lies in the chat panel: an empty AppKit view over the whole of the panel's SwiftUI content, above
/// everything in it (QuickChatRoot's last overlay), which the lightbox is added to while it is up. Not the hosting view
/// itself: SwiftUI owns that view's layers, so a view added to it straight is in the view tree (it hit-tests, it takes the
/// keyboard) but its layer is in no layer tree and nothing of it is ever drawn. A view SwiftUI places is drawn, and so is
/// what is added to it. Empty, it is nothing to a press (the content under it takes it) and nothing to VoiceOver.
struct QCLightboxSlot: NSViewRepresentable {
    func makeNSView(context: Context) -> QCLightboxSlotView { QCLightboxSlotView() }
    func updateNSView(_ view: QCLightboxSlotView, context: Context) {}
}

final class QCLightboxSlotView: NSView {
    /// Only the lightbox in it is hit: the slot itself never is.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func isAccessibilityElement() -> Bool { false }
}

/// A hosting view for the lightbox's buttons: the first press counts, and never moves the panel.
final class QCViewerHost<V: View>: NSHostingView<V> {
    required init(rootView: V) {
        super.init(rootView: rootView)
        if #available(macOS 13.3, *) { safeAreaRegions = [] }          // the panel's transparent title bar is no safe area
    }
    @MainActor required dynamic init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

/// The picture drawn at the zoom (`scale`: points per picture pixel), panned by its `centre`, with the marks over it. Its
/// frame is the picture's fitted one at every zoom: zoomed in, the picture moves inside it, clipped to its rounded corners.
/// Flipped: marks are from the top left, as QCImageEdit.flatten takes them.
final class QCCanvasView: NSView {
    weak var viewer: QCImageViewer?
    private var picture: CGImage?
    private(set) var pixels: CGSize = .zero
    var strokes: [QCStroke] = []
    private var drawing: QCStroke?
    var onChange: () -> Void = {}
    var pencil = false { didSet { drawing = nil; (superview as? QCViewerOverlay)?.refreshCursor() } }
    /// Points per picture pixel (the percent over the screen's pixels per point).
    var scale: CGFloat = 0.5 { didSet { needsDisplay = true } }
    /// The picture pixel at the middle of the view.
    private(set) var centre = CGPoint.zero

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// How the picture is scaled, by how many screen pixels each of its own pixels takes. Above 100 % at a whole number
    /// (200 %, 300 %, 400 %: every pixel exactly 2, 3 or 4 screen pixels) nothing is blended (`.none`): the pixels are
    /// repeated, so the strokes of a text screenshot keep their weight and edges, and nothing is softened. At any other
    /// scale `.high` is used: repeating pixels by a fraction would make strokes uneven (one pixel wide here, two there),
    /// which reads worse than the slight softness of a good filter. (Tried on a text screenshot at 200 % and 260 %.)
    static func quality(screenPixelsPerPixel k: CGFloat) -> CGInterpolationQuality {
        k > 1.001 && abs(k - k.rounded()) < 0.01 ? .none : .high
    }

    /// The interpolation the last draw used (checks read it: what a live canvas chose, not only the rule).
    private(set) var drewWith: CGInterpolationQuality?

    /// The size the whole picture is shown at.
    var display: CGSize { CGSize(width: pixels.width * scale, height: pixels.height * scale) }
    /// The picture is larger than its box: a drag pans it.
    var pannable: Bool { display.width > bounds.width + 0.5 || display.height > bounds.height + 0.5 }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // the surface: edge to edge under the strip, rounded corners, no frame or outline round it
        layer?.cornerRadius = QCViewerLayout.corner
        layer?.masksToBounds = true
        if #available(macOS 10.15, *) { layer?.cornerCurve = .continuous }
        // the ground round a small picture and behind a transparent one: a dark one
        layer?.backgroundColor = NSColor(QCColor.code).cgColor
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    /// A picture (the zoom is the viewer's to set; the pan stays when the picture is the same size, as after a flatten).
    func load(_ image: QCImage) {
        strokes = []
        drawing = nil
        picture = QCImageEdit.decode(image)
        let size = picture.map { CGSize(width: $0.width, height: $0.height) } ?? image.pixels
        if size != pixels { pixels = size; centreOnPicture() }
        setAccessibilityRole(.image)
        setAccessibilityLabel("Attached image")
        needsDisplay = true
    }

    func centreOnPicture() { centre = CGPoint(x: pixels.width / 2, y: pixels.height / 2) }

    /// Where the picture's top left corner lies in the view: in the middle when it is smaller, else panned by `centre`
    /// and never past an edge.
    var offset: CGPoint {
        func axis(_ view: CGFloat, _ shown: CGFloat, _ c: CGFloat) -> CGFloat {
            shown <= view ? (view - shown) / 2 : min(0, max(view - shown, view / 2 - c * scale))
        }
        return CGPoint(x: axis(bounds.width, display.width, centre.x), y: axis(bounds.height, display.height, centre.y))
    }

    /// The centre kept where the picture really is (after the zoom or the frame changed).
    func clampCentre() {
        guard scale > 0 else { return }
        let o = offset
        centre = CGPoint(x: (bounds.width / 2 - o.x) / scale, y: (bounds.height / 2 - o.y) / scale)
    }

    func pan(byPoints d: CGPoint) {
        guard scale > 0 else { return }
        centre = CGPoint(x: centre.x - d.x / scale, y: centre.y - d.y / scale)
        clampCentre()
        needsDisplay = true
    }

    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let o = offset
        ctx.saveGState()
        ctx.translateBy(x: o.x, y: o.y)
        ctx.scaleBy(x: scale, y: scale)
        if let picture {
            ctx.saveGState()
            let q = Self.quality(screenPixelsPerPixel: scale * (viewer?.backing ?? 2))
            ctx.interpolationQuality = q
            drewWith = q
            ctx.translateBy(x: 0, y: pixels.height)          // an image is drawn upright in a context that grows upward
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(picture, in: CGRect(origin: .zero, size: pixels))
            ctx.restoreGState()
        }
        QCImageEdit.draw(strokes + (drawing.map { [$0] } ?? []), in: ctx, pixels: pixels)
        ctx.restoreGState()
    }

    /// A point of the event in the picture's own pixels, held to the picture.
    private func point(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil), o = offset
        guard scale > 0 else { return .zero }
        return CGPoint(x: min(max((p.x - o.x) / scale, 0), pixels.width), y: min(max((p.y - o.y) / scale, 0), pixels.height))
    }

    /// A drag is panning the picture (the hand is closed till it lets go).
    private(set) var panning = false
    /// A mark is being drawn.
    var stroking: Bool { drawing != nil }

    /// ⌘ held at the press: the whole window is dragged from anywhere on the picture (as the strip's drag does), whatever the
    /// pencil or the zoom would do with it: nothing is drawn and nothing is panned. The window server's drag keeps the mouse
    /// until it is let go and returns then, with nothing of the gesture left for the picture.
    override func mouseDown(with event: NSEvent) {
        // ⌘ held, or a picture that all shows and no pencil to draw with (nothing a drag would pan or draw): the window moves
        if event.modifierFlags.contains(.command) || (!pencil && !pannable), let overlay = superview as? QCViewerOverlay {
            drawing = nil
            overlay.dragWindow(event)
            return
        }
        guard pencil, let viewer else {
            if pannable { panning = true; QCViewerOverlay.applyCursor(.closedHand) }          // a drag pans it: the hand closes
            return
        }
        viewer.closeSettings()
        let pen = viewer.pen
        drawing = QCStroke(points: [point(event)], tool: pen.tool, ink: pen.ink, thickness: pen.thickness)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard pencil else { return pan(byPoints: CGPoint(x: event.deltaX, y: event.deltaY)) }
        guard var s = drawing else { return }
        let p = point(event)
        switch s.tool {
        case .pen, .highlighter: s.points.append(p)
        case .box, .arrow: s.points = [s.points[0], p]
        }
        drawing = s
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if panning {
            panning = false
            (superview as? QCViewerOverlay)?.panEnded()
            return
        }
        guard pencil, let s = drawing else { (superview as? QCViewerOverlay)?.refreshCursor(); return }
        drawing = nil
        if s.isMark { strokes.append(s); onChange() }
        needsDisplay = true
        (superview as? QCViewerOverlay)?.refreshCursor()          // let go off the picture: the pointer of where it is now
    }

    /// The trackpad's (or a wheel's) scroll pans a picture zoomed past the box.
    override func scrollWheel(with event: NSEvent) {
        let k: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
        pan(byPoints: CGPoint(x: event.scrollingDeltaX * k, y: event.scrollingDeltaY * k))
    }

    override func magnify(with event: NSEvent) {
        viewer?.pinch(event)
    }
}

// MARK: - The ✕ and the capsule

/// The look of the strip's tools capsule: the ✕'s (the chat's corner button, QCCornerButton and QCCornerKeyStyle): the darker
/// capsule (QCCornerButton.capsuleFill, its corner QCCornerButton.radius), 28 pt keys on a 2 pt gap, glyphs semibold at the ✕'s
/// size, soft at rest and in the text colour under the pointer or pressed, the same hover and press fills; and the viewer's own
/// states: the chosen tool a neutral highlight with a white glyph, the drawing toggle on by its accent glyph with no fill, a key
/// that can't be pressed greyed. (The app is dark, so there is no light variant.)
enum QCViewerLook {
    /// The chosen tool, and the card's chosen thickness: a neutral highlight, white 14 % on dark.
    static let lit = QCCornerKeyStyle.litFill
    /// A key that can't be pressed now.
    static let off = 0.38
    /// The glyphs: the ✕'s size and weight.
    static let iconSize: CGFloat = 12
    static let iconWeight = Font.Weight.semibold
}

/// One key of the capsule: a 28 pt square in the ✕'s look (QCCornerKeyStyle, the same fills and code path as QCCornerButton).
/// `lit`: the chosen tool, a neutral highlight behind a white glyph; `accent`: the drawing toggle while it is on, its glyph in
/// the accent colour and no fill. `key` names it in a picture's hover, as the chat's corner buttons are named. (The pointer
/// over it is the lightbox's: cursor(at:).)
struct QCViewerKey: View {
    let symbol: String
    let help: String
    var label: String? = nil
    var enabled = true
    var lit = false
    var accent = false
    let key: String
    let action: () -> Void
    @State private var hover = false
    @Environment(\.qcCornerHover) private var picture
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: QCViewerLook.iconSize, weight: QCViewerLook.iconWeight))
                .frame(width: QCViewerBar.key, height: QCViewerBar.key)
        }
        .buttonStyle(QCCornerKeyStyle(hover: (hover && enabled) || picture == "hover-" + key, pressed: picture == "press-" + key, lit: lit, accent: accent))
        .opacity(enabled ? 1 : QCViewerLook.off)
        .help(help).onHover { hover = $0 }
        .disabled(!enabled)
        .accessibilityLabel(Text(label ?? help))
        .accessibilityAddTraits(lit || accent ? .isSelected : [])
    }
}

/// The ✕ at the right end of the strip: the chat's own corner button (QCCornerButton: the xmark at 12 pt semibold in a 28 pt
/// square, the hover and press fills, no border), on the chat's darker capsule behind it (QCViewerOverlay.cornerCap, shared with
/// Cancel, its corner the window's less the inset), so it looks and behaves as the chat's close does. It never moves. It
/// carries the keyboard's focus ring: it is the button Return presses. Help "Close (Esc)", VoiceOver "Close". (The pointer over
/// it is the lightbox's: cursor(at:).)
struct QCViewerClose: View {
    @ObservedObject var viewer: QCImageViewer
    var body: some View {
        QCCornerButton(symbol: "xmark", help: "Close (Esc)", key: "close") { viewer.close() }
            .frame(width: QCViewerLayout.closeSide, height: QCViewerLayout.closeSide)
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea()
    }
}

/// Cancel, just left of the ✕ in the same capsule, out only while the picture has marks not yet saved: the same height, fills
/// and corner as the ✕ (the chat's corner button with a word: 12.5 pt semibold, 8 pt of padding each side). It closes the
/// viewer without keeping the marks drawn since they were last saved (QCImageViewer.cancel). Help "Close without saving the
/// marks".
struct QCViewerCancel: View {
    @ObservedObject var viewer: QCImageViewer
    var body: some View {
        QCCornerButton(symbol: "", help: "Close without saving the marks", key: "cancel", title: "Cancel", width: QCViewerLayout.cancelWidth) { viewer.cancel() }
            .frame(width: QCViewerLayout.cancelWidth, height: QCViewerLayout.closeSide)
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea()
    }
}

/// Apply, in the ✕'s place while there are marks not yet saved ("Cancel | Apply" in the capsule at the strip's right end, whose
/// right edge stays put): the same style as Cancel, the word at 12.5 pt semibold. It does what the ✕ does: closes the viewer
/// and keeps the marks (drawn into the picture, which takes the attachment's place). Help "Close and keep the marks".
struct QCViewerApply: View {
    @ObservedObject var viewer: QCImageViewer
    /// What a press on it does: what the ✕ does (a check runs it: no pointer can press the hosted key there).
    func press() { viewer.close() }
    var body: some View {
        QCCornerButton(symbol: "", help: "Close and keep the marks", key: "apply", title: "Apply", width: QCViewerLayout.applyWidth) { press() }
            .frame(width: QCViewerLayout.applyWidth, height: QCViewerLayout.closeSide)
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea()
    }
}

/// The tools capsule (QCViewerBar), in the ✕'s look: the chat's darker capsule, 28 pt tall, the zoom group, a thin divider and
/// the drawing group on a 2 pt gap. The same item list gives it its keys, the layout its length and the pointer its keys
/// (QCViewerOverlay.cursor), so the three always agree. The pointer is the lightbox's: no key here sets one.
struct QCViewerCapsule: View {
    @ObservedObject var viewer: QCImageViewer

    var body: some View {
        let items = QCViewerBar.items(editable: viewer.editable, pencil: viewer.pencil)
        HStack(spacing: QCViewerBar.spacing) {
            ForEach(items, id: \.self) { cell($0) }
        }
        .padding(QCViewerBar.pad)
        .frame(width: QCViewerBar.length(items), height: QCViewerBar.thickness)
        .background(RoundedRectangle(cornerRadius: QCCornerButton.radius, style: .continuous).fill(QCCornerButton.capsuleFill))
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    @ViewBuilder private func cell(_ item: QCViewerBar.Item) -> some View {
        let on = viewer.enabled(item)
        switch item {
        case .zoomOut:
            QCViewerKey(symbol: "minus.magnifyingglass", help: "Zoom out (⌘−)", label: "Zoom out", enabled: on, key: "zoom-out") { viewer.zoomOut() }
        case .percent:
            Text(QCZoom.label(viewer.percent))
                .font(.system(size: 12.5, weight: .medium).monospacedDigit()).foregroundColor(QCColor.soft)
                .lineLimit(1)
                .frame(width: QCViewerBar.percentWidth, height: QCViewerBar.key)
                .accessibilityLabel("Zoom \(QCZoom.label(viewer.percent))")
        case .zoomIn:
            QCViewerKey(symbol: "plus.magnifyingglass", help: "Zoom in (⌘+)", label: "Zoom in", enabled: on, key: "zoom-in") { viewer.zoomIn() }
        case .fit:
            // greyed while fitted, never taken away: the capsule keeps its length when you zoom
            QCViewerKey(symbol: "arrow.up.left.and.down.right.magnifyingglass", help: "Fit (⌘0)", label: "Fit", enabled: on, key: "fit") { viewer.fit() }
        case .divider, .copyDivider:
            Rectangle().fill(Color.white.opacity(0.22)).frame(width: 1, height: 16)
                .frame(width: QCViewerBar.divider, height: QCViewerBar.key)
                .accessibilityHidden(true)
        case .copy:
            // the icon is a checkmark for about a second after a press (no animation)
            QCViewerKey(symbol: viewer.copied ? "checkmark" : "doc.on.doc", help: "Copy the picture with its marks (⌘C)", label: "Copy", enabled: on, key: "copy") { viewer.copyPicture() }
        case .pencil:
            QCViewerKey(symbol: "pencil", help: viewer.pencil ? "Stop drawing" : "Draw", label: "Pencil", accent: viewer.pencil, key: "pencil") { viewer.togglePencil() }
        case .tool(let tool):
            QCViewerKey(symbol: tool.symbol, help: tool.name, label: tool.name, lit: viewer.pen.tool == tool, key: "tool-\(tool.name.lowercased())") { viewer.pen.tool = tool }
        case .colour:
            QCPenDot(viewer: viewer)
        case .undo:
            QCViewerKey(symbol: "arrow.uturn.backward", help: "Undo (⌘Z)", label: "Undo", enabled: on, key: "undo") { viewer.undo() }
        case .reset:
            QCViewerKey(symbol: "eraser", help: "Reset all", label: "Reset all", enabled: on, key: "reset") { viewer.resetAll() }
        }
    }
}

extension QCInk {
    var color: Color { Color(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1) }
}

/// The pen's colour as a dot: it shows the colour in use (an accent ring while the card is out), and a press puts the card
/// with the colours and thicknesses out, down over the picture (or away again).
struct QCPenDot: View {
    @ObservedObject var viewer: QCImageViewer
    @State private var hover = false
    @Environment(\.qcCornerHover) private var picture
    var body: some View {
        Button { viewer.toggleSettings() } label: {
            Circle().fill(viewer.pen.ink.color).frame(width: 15, height: 15)
                .overlay(Circle().strokeBorder(viewer.settingsOpen ? QCColor.accent : Color.white.opacity(0.85), lineWidth: 1.5).padding(-1.5))
                .frame(width: QCViewerBar.key, height: QCViewerBar.key)
        }
        .buttonStyle(QCCornerKeyStyle(hover: hover || picture == "hover-colour", pressed: picture == "press-colour"))
        .onHover { hover = $0 }
        .help("Colour and thickness")
        .accessibilityLabel("Pen colour and thickness")
    }
}

// MARK: - The pen's settings

/// The card off the colour dot: the pen's thickness (thin, medium, thick) and colour (six swatches). It drops down off the dot
/// over the picture, never above the strip. The tools are in the capsule. A press on a choice takes it; the card stays until
/// the dot is pressed again or a mark is started. The chosen thickness has the neutral highlight (as the chosen tool has) with
/// an accent bar.
struct QCPenCard: View {
    @ObservedObject var viewer: QCImageViewer
    static let size = CGSize(width: 184, height: 112)

    enum Key: Equatable { case thickness(QCThickness), ink(QCInk) }
    /// Where its choices lie (from the card's top left): 10 pt of padding, a 13 pt label and 6 pt, the thicknesses (52 × 26,
    /// 4 apart), 6 pt, a label and 6 pt, the swatches (22 × 22, 6 apart). The body below lays them out the same way.
    static func frame(of key: Key) -> CGRect {
        switch key {
        case .thickness(let t):
            let i = CGFloat(QCThickness.allCases.firstIndex(of: t) ?? 0)
            return CGRect(x: 10 + i * 56, y: 29, width: 52, height: 26)
        case .ink(let ink):
            let i = CGFloat(QCInk.allCases.firstIndex(of: ink) ?? 0)
            return CGRect(x: 10 + i * 28, y: 80, width: 22, height: 22)
        }
    }
    /// The choice at a point of the card; nil on its padding and labels (the pointer is the arrow there).
    static func key(at p: CGPoint) -> Key? {
        let all = QCThickness.allCases.map { Key.thickness($0) } + QCInk.allCases.map { Key.ink($0) }
        return all.first { frame(of: $0).contains(p) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            label("Thickness")
            HStack(spacing: 4) {
                ForEach(QCThickness.allCases, id: \.self) { t in
                    let on = viewer.pen.thickness == t
                    Button { viewer.pen.thickness = t } label: {
                        Capsule().fill(on ? QCColor.accent : Color.white.opacity(0.85))
                            .frame(width: 26, height: max(t.pixels * 0.9, 2))
                            .frame(width: 52, height: 26)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? QCViewerLook.lit : Color.white.opacity(0.10)))
                            .qcControl()
                    }
                    .buttonStyle(.plain).help(t.name)
                    .accessibilityLabel(t.name).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            label("Colour")
            HStack(spacing: 6) {
                ForEach(QCInk.allCases, id: \.self) { ink in
                    let on = viewer.pen.ink == ink
                    Button { viewer.pen.ink = ink } label: {
                        Circle().fill(ink.color).frame(width: 16, height: 16)
                            .overlay(Circle().strokeBorder(QCColor.line))
                            .padding(2)
                            .overlay(Circle().strokeBorder(on ? QCColor.text : .clear, lineWidth: 1.5))
                            .frame(width: 22, height: 22)
                            .qcControl()
                    }
                    .buttonStyle(.plain).help(ink.name)
                    .accessibilityLabel(ink.name).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .padding(10)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.sRGB, red: 0x22 / 255, green: 0x22 / 255, blue: 0x21 / 255, opacity: 0.92)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 10.5, weight: .medium)).foregroundColor(Color.white.opacity(0.62)).frame(height: 13)
    }
}
