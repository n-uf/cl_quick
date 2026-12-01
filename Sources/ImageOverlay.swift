// ImageOverlay: the picture viewer's lightbox (ImageViewer.swift holds its state). A view over the whole content of the chat
// panel, inside QuickChatPanel and never a window of its own: it dims what is behind it (near-black at 85 %), shows the
// picture fitted and rounded with an even margin, the ✕ alone in the panel's top right corner, and the toolbar's two pills
// (zoom; drawing) on a row above a landscape picture or down a portrait one's right edge. A zoomed picture moves inside its
// fitted frame, clipped to its corners; nothing else moves. A click on the dimmed area closes it, except while drawing,
// just outside the picture or on the toolbar. The picture has a light hairline edge and a soft shadow. While it is up the
// lightbox alone sets the pointer (cursor(at:)). No motion: everything is there or not.
//
// Layout (QCViewerLayout, ImageEdit.swift) is a pure function of the panel's size and the picture's size.

import AppKit
import SwiftUI

/// The lightbox: dim, picture, ✕, the toolbar's two pills and (while the pen's settings are out) their card.
final class QCViewerOverlay: NSView {
    unowned let viewer: QCImageViewer
    let canvas = QCCanvasView(frame: .zero)
    /// The soft shadow under the picture (the canvas clips to its corners, so its own layer can cast none): with the
    /// canvas's hairline it shows where a dark picture ends on the dim.
    let edge: NSView = {
        let v = NSView(frame: .zero)
        v.wantsLayer = true
        let s = NSShadow()                         // (AppKit keeps a view's layer shadow as the view's `shadow` says)
        s.shadowColor = NSColor.black.withAlphaComponent(0.55)
        s.shadowBlurRadius = 10
        s.shadowOffset = NSSize(width: 0, height: -2)
        v.shadow = s
        return v
    }()
    /// The ✕, alone in the panel's corner.
    let closeKey: QCViewerHost<QCViewerClose>
    /// The toolbar's pills: the zoom's, and the drawing's (hidden for a picture that can't be drawn on).
    let zoomBar: QCViewerHost<QCViewerPill>
    let drawBar: QCViewerHost<QCViewerPill>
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
        zoomBar = QCViewerHost(rootView: QCViewerPill(viewer: viewer, group: .zoom))
        drawBar = QCViewerHost(rootView: QCViewerPill(viewer: viewer, group: .draw))
        card = QCViewerHost(rootView: QCPenCard(viewer: viewer))
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        // the dim: the bubble's near-black at 85 %, with the panel's own corners so it never spills past the card
        layer?.backgroundColor = NSColor(QCColor.bubble).withAlphaComponent(0.85).cgColor
        layer?.cornerRadius = QCSpace.corner
        layer?.masksToBounds = true
        if #available(macOS 10.15, *) { layer?.cornerCurve = .continuous }
        canvas.viewer = viewer
        addSubview(edge)
        addSubview(canvas)
        addSubview(zoomBar)
        addSubview(drawBar)
        addSubview(closeKey)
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

    /// How far around the picture a press on the dim is a near miss, not a close.
    static let nearPicture: CGFloat = 16
    /// Whether a press on the dim at `p` closes the lightbox: never while drawing (only ✕, Esc and ⌘W close then), not just
    /// outside the picture, where a press meant for its edge lands, and not on the toolbar's span (`toolbar`: the gap
    /// between its pills, and as far round it), where a press meant for a key lands.
    static func pressCloses(at p: CGPoint, picture: CGRect, toolbar: CGRect = .null, pencil: Bool) -> Bool {
        !pencil && !picture.insetBy(dx: -nearPicture, dy: -nearPicture).contains(p)
            && (toolbar.isNull || !toolbar.insetBy(dx: -nearPicture, dy: -nearPicture).contains(p))
    }
    /// The toolbar's span: its pills and the gap between them.
    var toolbarSpan: CGRect { drawBar.isHidden ? zoomBar.frame : zoomBar.frame.union(drawBar.frame) }
    /// A click on the dimmed area (the picture, the ✕, the pills and the card take their own). Marks drawn are kept when it
    /// closes: they go into the picture, as on ✕.
    override func mouseDown(with event: NSEvent) {
        guard Self.pressCloses(at: convert(event.locationInWindow, from: nil), picture: canvas.frame, toolbar: toolbarSpan,
                               pencil: viewer.pencil) else { return }
        viewer.close()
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
    ///   - a pill: the pointing hand on a key that can be pressed, the arrow on the percent (a value, not a key), on a
    ///     greyed key (Fit while fitted), on the divider and on the padding;
    ///   - the picture's frame (its hairline and its rounded corners too): while drawing the pen's pointer (a ring the size
    ///     of the mark for the pen and the highlighter, the crosshair for the box and the arrow); else the open hand when it is
    ///     zoomed past its frame, the closed one while a drag pans it, the arrow when it is all in view;
    ///   - the dim, the margins and the gap between the pills: the arrow.
    func cursor(at p: NSPoint) -> NSCursor {
        if canvas.panning { return .closedHand }          // a drag pans it, wherever the pointer has gone meanwhile
        if canvas.stroking { return penCursor }           // a mark is being drawn: the pen's pointer stays with it
        if !card.isHidden, card.frame.contains(p) {
            return QCPenCard.key(at: CGPoint(x: p.x - card.frame.minX, y: p.y - card.frame.minY)) != nil ? .pointingHand : .arrow
        }
        if closeKey.frame.contains(p) { return .pointingHand }
        for (bar, group) in [(zoomBar, QCViewerBar.Group.zoom), (drawBar, .draw)] where !bar.isHidden && bar.frame.contains(p) {
            let items = QCViewerBar.items(group, editable: viewer.editable, pencil: viewer.pencil)
            let item = QCViewerBar.item(at: CGPoint(x: p.x - bar.frame.minX, y: p.y - bar.frame.minY), in: items, vertical: viewer.vertical)
            return item.map { viewer.enabled($0) } == true ? .pointingHand : .arrow
        }
        if canvas.frame.contains(p) { return viewer.pencil ? penCursor : canvas.pannable ? .openHand : .arrow }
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
        guard viewer.overlay === self else { return }
        if viewer.fitting { viewer.fit() } else { relayout() }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        viewer.backingChanged()
    }

    /// Everything where it belongs (QCViewerLayout.place): the picture's fitted frame (a zoomed picture moves inside it), the
    /// ✕ in the corner, the pills, and the card off the colour dot.
    func relayout() {
        let size = bounds.size
        let p = QCViewerLayout.place(picture: viewer.pictureSize, in: size, editable: viewer.editable, pencil: viewer.pencil)
        placed = p
        if canvas.frame != p.picture {
            canvas.frame = p.picture
            edge.frame = p.picture
            edge.layer?.shadowPath = CGPath(roundedRect: edge.bounds, cornerWidth: QCViewerLayout.corner, cornerHeight: QCViewerLayout.corner, transform: nil)
        }
        canvas.clampCentre()
        canvas.needsDisplay = true
        closeKey.frame = p.close
        zoomBar.frame = p.zoomBar
        drawBar.isHidden = p.drawBar.isEmpty
        if !p.drawBar.isEmpty { drawBar.frame = p.drawBar }
        let showCard = viewer.settingsOpen && viewer.pencil && viewer.editable
        card.isHidden = !showCard
        if showCard {
            let items = QCViewerBar.draw(editable: true, pencil: true)
            let along = QCViewerBar.offset(of: .colour, in: items, vertical: p.vertical) ?? 0
            let k = QCViewerBar.key, pad = QCViewerBar.pad
            let dot = p.vertical ? CGRect(x: p.drawBar.minX + pad, y: p.drawBar.minY + along, width: k, height: k)
                                 : CGRect(x: p.drawBar.minX + along, y: p.drawBar.minY + pad, width: k, height: k)
            card.frame = QCViewerLayout.card(QCPenCard.size, dot: dot, bar: p.drawBar, vertical: p.vertical, in: size)
        }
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

    /// The size the whole picture is shown at.
    var display: CGSize { CGSize(width: pixels.width * scale, height: pixels.height * scale) }
    /// The picture is larger than its box: a drag pans it.
    var pannable: Bool { display.width > bounds.width + 0.5 || display.height > bounds.height + 0.5 }

    /// The picture's edge: a light hairline (one screen pixel) at its rounded corners, so a dark picture doesn't melt into
    /// the dim.
    static let hairline = NSColor(white: 1, alpha: 0.28)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = QCViewerLayout.corner
        layer?.masksToBounds = true
        if #available(macOS 10.15, *) { layer?.cornerCurve = .continuous }
        layer?.borderColor = Self.hairline.cgColor
        layer?.borderWidth = 0.5
        // the frame round a small picture (QCViewerLayout.leastSide) and behind a transparent one: a dark ground, not the dim
        layer?.backgroundColor = NSColor(QCColor.code).cgColor
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        layer?.borderWidth = 1 / max(window?.backingScaleFactor ?? 2, 1)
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
            ctx.interpolationQuality = .high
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

    override func mouseDown(with event: NSEvent) {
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
        viewer?.pinch(by: event.magnification, ended: event.phase == .ended || event.phase == .cancelled)
    }
}

// MARK: - The ✕ and the toolbar

/// The ✕, alone in the panel's top right corner, on a backing of its own so it reads on any picture. It carries the
/// keyboard's focus ring: it is the button Return presses. (The pointer over it is the lightbox's: cursor(at:).)
struct QCViewerClose: View {
    @ObservedObject var viewer: QCImageViewer
    var body: some View {
        QCIconButton(symbol: "xmark", help: "Close (Esc)", size: QCViewerLayout.closeSide, label: "Close", strong: true) { viewer.close() }
            .background(RoundedRectangle(cornerRadius: QCViewerBar.corner, style: .continuous).fill(QCColor.surface.opacity(0.95)))
            .overlay(RoundedRectangle(cornerRadius: QCViewerBar.corner, style: .continuous).strokeBorder(QCColor.soft.opacity(0.7), lineWidth: 1.5))
            .frame(width: QCViewerLayout.closeSide, height: QCViewerLayout.closeSide)
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea()
    }
}

/// One of the toolbar's two pills (QCViewerBar): its keys along a row, or down a column beside a portrait picture. The
/// same item list gives the pill its keys, the layout its length and the pointer its keys (QCViewerOverlay.cursor), so the
/// three always agree. The pointer is the lightbox's: no key here sets one.
struct QCViewerPill: View {
    @ObservedObject var viewer: QCImageViewer
    let group: QCViewerBar.Group

    var body: some View {
        let items = QCViewerBar.items(group, editable: viewer.editable, pencil: viewer.pencil)
        let vertical = viewer.vertical
        let length = QCViewerBar.length(items, vertical: vertical), t = QCViewerBar.thickness
        let stack = vertical ? AnyLayout(VStackLayout(spacing: QCViewerBar.spacing)) : AnyLayout(HStackLayout(spacing: QCViewerBar.spacing))
        stack {
            ForEach(items, id: \.self) { cell($0, vertical: vertical) }
        }
        .padding(QCViewerBar.pad)
        .frame(width: vertical ? t : length, height: vertical ? length : t)
        .background(RoundedRectangle(cornerRadius: QCViewerBar.corner, style: .continuous).fill(QCColor.surface.opacity(0.95)))
        .overlay(RoundedRectangle(cornerRadius: QCViewerBar.corner, style: .continuous).strokeBorder(QCColor.line))
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    @ViewBuilder private func cell(_ item: QCViewerBar.Item, vertical: Bool) -> some View {
        let on = viewer.enabled(item)
        switch item {
        case .zoomOut:
            QCIconButton(symbol: "minus.magnifyingglass", help: "Zoom out (⌘−)", small: true, label: "Zoom out", enabled: on, strong: true) { viewer.zoomOut() }
        case .percent:
            Text(vertical ? QCZoom.shortLabel(viewer.percent) : QCZoom.label(viewer.percent))
                .font(.system(size: 10.5, weight: .medium).monospacedDigit()).foregroundColor(QCColor.soft)
                .lineLimit(1).minimumScaleFactor(0.7)            // "100%" whole down a 24 pt column, never "10…"
                .frame(width: vertical ? QCViewerBar.key : QCViewerBar.percentAlong, height: vertical ? QCViewerBar.percentDown : QCViewerBar.key)
                .accessibilityLabel("Zoom \(QCZoom.label(viewer.percent))")
        case .zoomIn:
            QCIconButton(symbol: "plus.magnifyingglass", help: "Zoom in (⌘+)", small: true, label: "Zoom in", enabled: on, strong: true) { viewer.zoomIn() }
        case .fit:
            // greyed while fitted, never taken away: the toolbar keeps its length when you zoom
            QCIconButton(symbol: "arrow.up.left.and.down.right.magnifyingglass", help: "Fit (⌘0)", small: true, label: "Fit", enabled: on, strong: true) { viewer.fit() }
        case .pencil:
            QCIconButton(symbol: "pencil", help: viewer.pencil ? "Stop drawing" : "Draw", small: true, label: "Pencil", on: viewer.pencil,
                         strong: true) { viewer.togglePencil() }
        case .tool(let tool):
            QCIconButton(symbol: tool.symbol, help: tool.name, small: true, label: tool.name, on: viewer.pen.tool == tool, strong: true) { viewer.pen.tool = tool }
        case .colour:
            QCPenDot(viewer: viewer)
        case .divider:
            Rectangle().fill(QCColor.line)
                .frame(width: vertical ? 16 : 1, height: vertical ? 1 : 16)
                .frame(width: vertical ? QCViewerBar.key : QCViewerBar.divider, height: vertical ? QCViewerBar.divider : QCViewerBar.key)
                .accessibilityHidden(true)
        case .undo:
            QCIconButton(symbol: "arrow.uturn.backward", help: "Undo (⌘Z)", small: true, label: "Undo", enabled: on, strong: true) { viewer.undo() }
        case .reset:
            QCIconButton(symbol: "eraser", help: "Reset all", small: true, label: "Reset all", enabled: on, strong: true) { viewer.resetAll() }
        }
    }
}

extension QCInk {
    var color: Color { Color(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1) }
}

/// The pen's colour as a dot: it shows the colour in use (an accent ring while the card is out), and a press puts the card
/// with the colours and thicknesses out over the picture (or away again).
struct QCPenDot: View {
    @ObservedObject var viewer: QCImageViewer
    @State private var hover = false
    var body: some View {
        Button { viewer.toggleSettings() } label: {
            Circle().fill(viewer.pen.ink.color).frame(width: 14, height: 14)
                .overlay(Circle().strokeBorder(viewer.settingsOpen ? QCColor.accent : QCColor.text.opacity(hover ? 0.9 : 0.55), lineWidth: 1.5))
                .frame(width: QCViewerBar.key, height: QCViewerBar.key)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? QCColor.hover : .clear))
                .qcControl()
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .help("Colour and thickness")
        .accessibilityLabel("Pen colour and thickness")
    }
}

// MARK: - The pen's settings

/// The card off the colour dot: the pen's thickness (thin, medium, thick) and colour (six swatches). The tools are in the
/// toolbar. A press on a choice takes it; the card stays until the dot is pressed again or a mark is started.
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
                        Capsule().fill(on ? QCColor.accent : QCColor.soft)
                            .frame(width: 24, height: max(t.pixels * 0.9, 2))
                            .frame(width: 52, height: 26)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(on ? QCColor.accent.opacity(0.18) : QCColor.hover))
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
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(QCColor.surface))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(QCColor.line))
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 10.5, weight: .medium)).foregroundColor(QCColor.muted).frame(height: 13)
    }
}
