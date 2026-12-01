// ImageOverlay: the picture viewer's lightbox (ImageViewer.swift holds its state). A view over the whole content of the chat
// panel, inside QuickChatPanel and never a window of its own: it dims what is behind it (near-black at 85 %), shows the
// picture centred, fitted and rounded, and puts a slim column of borderless buttons just outside the picture's top right
// corner. A click on the dimmed area closes it, except while drawing or just outside the picture. The picture has a light
// hairline edge and a soft shadow. While it is up the lightbox alone sets the pointer. No motion: everything is there or not.
//
// Layout (QCViewerLayout, ImageEdit.swift) is a pure function of the panel's size, the picture's size and the zoom.

import AppKit
import SwiftUI

/// The lightbox: dim, picture, the column of buttons and (while the pen's settings are out) their card.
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
    let column: QCViewerHost<QCViewerColumn>
    let card: QCViewerHost<QCPenCard>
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
        column = QCViewerHost(rootView: QCViewerColumn(viewer: viewer))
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
        addSubview(column)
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
    /// Whether a press on the dim at `p` closes the lightbox: never while drawing (only ✕, Esc and ⌘W close then), and not
    /// just outside the picture, where a press meant for its edge lands.
    static func pressCloses(at p: CGPoint, picture: CGRect, pencil: Bool) -> Bool {
        !pencil && !picture.insetBy(dx: -nearPicture, dy: -nearPicture).contains(p)
    }
    /// A click on the dimmed area (the picture, the column and the card take their own). Marks drawn are kept when it
    /// closes: they go into the picture, as on ✕.
    override func mouseDown(with event: NSEvent) {
        guard Self.pressCloses(at: convert(event.locationInWindow, from: nil), picture: canvas.frame, pencil: viewer.pencil) else { return }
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

    /// The pointer at a point of the lightbox: the pointing hand on a key of the column or the pen's card; over the
    /// picture, the crosshair while drawing, else the open hand when it is zoomed past its box (a drag pans it); else the
    /// arrow.
    func cursor(at p: NSPoint) -> NSCursor {
        for part in [column, card] as [NSView] where !part.isHidden && part.frame.contains(p) {
            return Self.overHand(convert(p, to: part), in: part) ? .pointingHand : .arrow
        }
        if canvas.frame.contains(p) { return viewer.pencil ? .crosshair : canvas.pannable ? .openHand : .arrow }
        return .arrow
    }
    private static func overHand(_ p: NSPoint, in v: NSView) -> Bool {
        for s in v.subviews where !s.isHidden {
            if s is QCCursorView, s.frame.contains(p) { return true }
            if s.frame.contains(p), overHand(s.convert(p, from: v), in: s) { return true }
        }
        return false
    }

    /// Whether `w` is the window under the pointer: no pointer is set for it under Settings or another app's window. (A
    /// check replaces it: its panel is never under the real pointer.)
    static var underPointer: (NSWindow) -> Bool = { w in
        w.isVisible && NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == w.windowNumber
    }

    /// The pointer set for where it is now (after the pencil or the zoom changed under it, or it left a key of the column).
    func refreshCursor() {
        guard let w = window, Self.underPointer(w) else { return }
        let p = convert(w.mouseLocationOutsideOfEventStream, from: nil)
        if bounds.contains(p) { Self.applyCursor(cursor(at: p)) }
    }
    private func setCursor(_ e: NSEvent) {
        guard let w = window, Self.underPointer(w) else { return }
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
        if Self.underPointer(w), let c = QCDragView.cursor(at: w.mouseLocationOutsideOfEventStream, in: w) { Self.applyCursor(c) }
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

    /// Everything where it belongs: the picture in the middle, the column at its top right corner, the card beside the
    /// column's colour button.
    func relayout() {
        let size = bounds.size
        let rect = QCViewerLayout.picture(displayed: canvas.display, in: size)
        canvas.frame = rect
        edge.frame = rect
        edge.layer?.shadowPath = CGPath(roundedRect: edge.bounds, cornerWidth: QCViewerLayout.corner, cornerHeight: QCViewerLayout.corner, transform: nil)
        canvas.clampCentre()
        canvas.needsDisplay = true
        let items = QCViewerColumn.items(fitting: viewer.fitting, editable: viewer.editable, pencil: viewer.pencil)
        let placed = QCViewerLayout.column(picture: rect, height: QCViewerColumn.height(of: items), in: size)
        column.frame = placed.frame
        if viewer.columnInside != placed.inside { viewer.columnInside = placed.inside }
        let showCard = viewer.settingsOpen && viewer.pencil && viewer.editable
        card.isHidden = !showCard
        if showCard {
            let cs = QCPenCard.size
            let x = max(placed.frame.minX - QCViewerLayout.gap - cs.width, QCViewerLayout.edge)
            let top = placed.frame.minY + (QCViewerColumn.offset(of: .colour, in: items) ?? 0)
            let y = max(min(top, size.height - QCViewerLayout.edge - cs.height), QCViewerLayout.edge)
            card.frame = CGRect(x: x, y: y, width: cs.width, height: cs.height)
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
/// frame is the picture's, or the box it is in when it is zoomed past that. Flipped: marks are from the top left, as
/// QCImageEdit.flatten takes them.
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

    override func mouseDown(with event: NSEvent) {
        guard pencil, let viewer else {
            if pannable { QCViewerOverlay.applyCursor(.closedHand) }          // a drag pans it: the hand closes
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
        guard pencil, let s = drawing else { (superview as? QCViewerOverlay)?.refreshCursor(); return }
        drawing = nil
        if s.isMark { strokes.append(s); onChange() }
        needsDisplay = true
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

// MARK: - The column

/// The column of borderless buttons: ✕, zoom, the pencil and, while drawing, its tools. The same list gives the SwiftUI
/// view its rows and the overlay the column's height, so the two always agree.
struct QCViewerColumn: View {
    @ObservedObject var viewer: QCImageViewer

    enum Item: Hashable {
        case close, zoomOut, zoomIn, fit, percent, pencil
        case tool(QCTool), colour, undo, reset
        case gap(Int)
    }
    /// The keys touch (each is its own 24 pt target): one even step from glyph to glyph, and one small gap between the
    /// view's keys and the drawing's.
    static let spacing: CGFloat = 0
    static let gapHeight: CGFloat = 6
    static let labelHeight: CGFloat = 14

    /// What the column holds, top to bottom: the view's keys (✕, + −, and while not fitted Fit and the percent), then for a
    /// picture not sent yet the pencil and, while drawing, the tools, the colour button, undo and Reset all.
    static func items(fitting: Bool, editable: Bool, pencil: Bool) -> [Item] {
        var list: [Item] = [.close, .zoomIn, .zoomOut]
        if !fitting { list += [.fit, .percent] }
        if editable {
            list += [.gap(1), .pencil]
            // Reset all a step apart from undo (they would read alike side by side)
            if pencil { list += QCTool.allCases.map { Item.tool($0) } + [.colour, .undo, .gap(2), .reset] }
        }
        return list
    }

    static func height(of item: Item) -> CGFloat {
        switch item {
        case .gap: return gapHeight
        case .percent: return labelHeight
        default: return QCViewerLayout.columnWidth
        }
    }

    static func height(of items: [Item]) -> CGFloat {
        items.reduce(0) { $0 + height(of: $1) } + spacing * CGFloat(max(items.count - 1, 0))
    }

    /// Where an item's top lies in the column.
    static func offset(of item: Item, in items: [Item]) -> CGFloat? {
        guard let i = items.firstIndex(of: item) else { return nil }
        return items[..<i].reduce(0) { $0 + height(of: $1) + spacing }
    }

    var body: some View {
        let items = Self.items(fitting: viewer.fitting, editable: viewer.editable, pencil: viewer.pencil)
        VStack(spacing: Self.spacing) {
            ForEach(items, id: \.self) { row($0) }
        }
        .frame(width: QCViewerLayout.columnWidth, height: Self.height(of: items), alignment: .top)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(QCColor.bubble.opacity(viewer.columnInside ? 0.8 : 0)))
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    @ViewBuilder private func row(_ item: Item) -> some View {
        switch item {
        case .close:
            QCIconButton(symbol: "xmark", help: "Close (Esc)", small: true, label: "Close", strong: true) { viewer.close() }
                .qcPointingHand()
                // the button with the keyboard's focus ring: it is the one Return would press
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(QCColor.soft.opacity(0.7), lineWidth: 1.5))
        case .zoomIn:
            QCIconButton(symbol: "plus.magnifyingglass", help: "Zoom in (⌘+)", small: true, label: "Zoom in",
                         enabled: viewer.percent < QCZoom.most - 0.5, strong: true) { viewer.zoomIn() }.qcPointingHand()
        case .zoomOut:
            QCIconButton(symbol: "minus.magnifyingglass", help: "Zoom out (⌘−)", small: true, label: "Zoom out",
                         enabled: viewer.percent > QCZoom.least + 0.5, strong: true) { viewer.zoomOut() }.qcPointingHand()
        case .fit:
            QCIconButton(symbol: "arrow.up.left.and.down.right.magnifyingglass", help: "Fit (⌘0)", small: true, label: "Fit", strong: true) { viewer.fit() }
                .qcPointingHand()
        case .percent:
            Text(QCZoom.label(viewer.percent))
                .font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundColor(QCColor.text)
                .lineLimit(1).minimumScaleFactor(0.7)            // "100 %" whole in the 24 pt column, never "10…"
                .frame(height: Self.labelHeight).accessibilityLabel("Zoom \(QCZoom.label(viewer.percent))")
        case .pencil:
            QCIconButton(symbol: "pencil", help: viewer.pencil ? "Stop drawing" : "Draw", small: true, label: "Pencil", on: viewer.pencil,
                         strong: true) { viewer.togglePencil() }
                .qcPointingHand()
        case .tool(let tool):
            QCIconButton(symbol: tool.symbol, help: tool.name, small: true, label: tool.name, on: viewer.pen.tool == tool, strong: true) { viewer.pen.tool = tool }
                .qcPointingHand()
        case .colour:
            QCPenDot(viewer: viewer)
        case .undo:
            QCIconButton(symbol: "arrow.uturn.backward", help: "Undo (⌘Z)", small: true, label: "Undo",
                         enabled: viewer.canUndo, strong: true) { viewer.undo() }.qcPointingHand()
        case .reset:
            QCIconButton(symbol: "eraser", help: "Reset all", small: true, label: "Reset all",
                         enabled: viewer.canReset, strong: true) { viewer.resetAll() }.qcPointingHand()
        case .gap:
            Color.clear.frame(height: Self.gapHeight)
        }
    }
}

extension QCInk {
    var color: Color { Color(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1) }
}

/// The pen's colour as a dot: it shows the colour in use, and a press puts the card with the colours and thicknesses out
/// beside the column (or away again).
struct QCPenDot: View {
    @ObservedObject var viewer: QCImageViewer
    @State private var hover = false
    var body: some View {
        Button { viewer.toggleSettings() } label: {
            Circle().fill(viewer.pen.ink.color).frame(width: 14, height: 14)
                .overlay(Circle().strokeBorder(viewer.settingsOpen ? QCColor.accent : QCColor.text.opacity(hover ? 0.9 : 0.55), lineWidth: 1.5))
                .frame(width: QCViewerLayout.columnWidth, height: QCViewerLayout.columnWidth)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? QCColor.hover : .clear))
                .qcControl()
        }
        .buttonStyle(.plain).qcPointingHand().onHover { hover = $0 }
        .help("Colour and thickness")
        .accessibilityLabel("Pen colour and thickness")
    }
}

// MARK: - The pen's settings

/// The card beside the column: the pen's thickness (thin, medium, thick) and colour (six swatches). The tools are in the
/// column. A press on a choice takes it; the card stays until the dot is pressed again or a mark is started.
struct QCPenCard: View {
    @ObservedObject var viewer: QCImageViewer
    static let size = CGSize(width: 184, height: 112)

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
                    .buttonStyle(.plain).qcPointingHand().help(t.name)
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
                    .buttonStyle(.plain).qcPointingHand().help(ink.name)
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
