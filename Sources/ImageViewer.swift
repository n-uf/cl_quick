// ImageViewer: an attached picture, big. A press on a thumbnail (over the field, or above a sent message) opens the picture
// in one reusable window beside the chat panel (HTMLPreview.swift's placement; floating only when there is no room), drawn
// from the bytes that are sent (up to 1568 px, already in memory), never from the 44 pt thumbnail. A toolbar above it has
// − / the percent / + / Fit (steps 25 to 400 %; ⌘+ ⌘− ⌘0; the trackpad pinches too), and, for a picture not sent yet, a
// pencil: dragging draws in Claude's clay, in the picture's own pixels so a stroke stays put under any zoom; undo (⌘Z)
// and Clear; when the window closes (Esc, ⌘W, the close button, Done, or another thumbnail pressed), the strokes are
// flattened into the picture and it takes the attachment's place (QCImageEdit.flatten, QuickChatModel.replaceImage).
// A sent message's picture is view and zoom only.
//
// Incognito: the picture, its strokes and the flattened result live in memory only; no file, no cache, no log of them.

import AppKit
import SwiftUI

final class QCImageViewer: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = QCImageViewer()
    /// Checks turn it off: the window is built and sized but never ordered in, and cl_quick isn't activated.
    static var reveal = true

    /// What the toolbar shows.
    @Published private(set) var percent: Double = 100
    @Published private(set) var fitting = true
    @Published private(set) var strokeCount = 0
    @Published private(set) var pencil = false
    /// Whether the picture can be drawn on (it is not sent yet); a sent one has no pencil.
    @Published private(set) var editable = false

    private(set) var window: NSWindow?
    private(set) var current: QCImage?
    /// Takes the picture drawn on in place of the attachment; false when it can't (the attachment is gone: sent, removed).
    private var onEdit: ((QCImage) -> Bool)?
    private var scroll: NSScrollView?
    private var canvas: QCCanvasView?
    private var observers: [NSObjectProtocol] = []
    /// Screen pixels to a point on the window's screen (2 on a Retina one).
    private(set) var backing: CGFloat = 2

    /// A picture pressed: the window (made on the first press) shows it, replacing what it showed. `edit`: told the picture
    /// drawn on, when the window leaves this one with strokes on it; nil for a picture that can't be drawn on.
    func show(_ image: QCImage, edit: ((QCImage) -> Bool)? = nil) {
        commit()                                     // another picture pressed: the strokes on this one are kept first
        current = image
        onEdit = edit
        editable = edit != nil
        backing = Self.backingScale()
        let w = window ?? makeWindow()
        window = w
        pencil = false
        strokeCount = 0
        canvas?.load(image)
        let size = QCViewerSize.content(pixels: image.pixels, backing: backing, screen: Self.screenFrame())
        if w.isVisible {                              // the same window for the next picture: its top left stays
            let top = w.frame.maxY
            w.setContentSize(size)
            w.setFrameOrigin(NSPoint(x: w.frame.minX, y: top - w.frame.height))
        } else {
            w.setContentSize(size)
        }
        fit()
        if Self.reveal {
            if !w.isVisible { QCHTMLPreview.place(w) }
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: zoom

    /// The scroll view's magnification (checks read it: it is the percent over the screen's pixels per point).
    var magnification: CGFloat { scroll?.magnification ?? 0 }

    func zoomIn() { setPercent(QCZoom.zoomIn(from: percent), fit: false) }
    func zoomOut() { setPercent(QCZoom.zoomOut(from: percent), fit: false) }

    /// The whole picture in the window (and again after the window is resized, while this holds).
    func fit() {
        guard let sv = scroll, let image = current else { return }
        let p = QCZoom.fit(pixels: image.pixels, viewport: sv.frame.size, backing: backing)
        sv.minMagnification = min(QCZoom.least, p) / 100 / backing
        sv.maxMagnification = QCZoom.most / 100 / backing
        setPercent(p, fit: true)
    }

    private func setPercent(_ p: Double, fit: Bool) {
        guard let sv = scroll, let canvas else { return }
        let centre = fit ? NSPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)
                         : NSPoint(x: sv.documentVisibleRect.midX, y: sv.documentVisibleRect.midY)
        sv.setMagnification(p / 100 / backing, centeredAt: centre)
        percent = p
        fitting = fit
    }

    /// A pinch has ended: the percent is read back, and held to the steps' ends.
    private func pinched() {
        guard let sv = scroll else { return }
        let p = sv.magnification * backing * 100
        if p > QCZoom.most + 0.5 { setPercent(QCZoom.most, fit: false) } else { percent = p; fitting = false }
    }

    // MARK: pencil

    func togglePencil() {
        guard editable else { return }
        pencil.toggle()
        canvas?.pencil = pencil
    }

    func undo() {
        guard editable, let canvas, !canvas.strokes.isEmpty else { return }
        canvas.strokes.removeLast()
        canvas.needsDisplay = true
        strokeCount = canvas.strokes.count
    }

    func clear() {
        guard editable, let canvas, !canvas.strokes.isEmpty else { return }
        canvas.strokes = []
        canvas.needsDisplay = true
        strokeCount = 0
    }

    /// The strokes drawn so far, flattened into the picture, which is handed on to replace the attachment. With none,
    /// nothing changes. (Checks read `strokes` to draw some without a mouse.)
    var strokes: [QCStroke] {
        get { canvas?.strokes ?? [] }
        set { canvas?.strokes = newValue; canvas?.needsDisplay = true; strokeCount = newValue.count }
    }

    private func commit() {
        guard let image = current, let onEdit, let canvas, !canvas.strokes.isEmpty else { return }
        let drawn = canvas.strokes
        canvas.strokes = []
        strokeCount = 0
        guard let new = QCImageEdit.flatten(image, strokes: drawn) else { return }
        if onEdit(new) {
            // the window stays on the picture as it is now (a message being sent, QuickChatModel.send): more strokes go on it
            current = new
            canvas.load(new)
            canvas.pencil = pencil
        } else {
            editable = false          // its attachment is gone: nothing drawn from here on could be kept
            pencil = false
            canvas.pencil = false
        }
    }

    /// A message is about to be sent (QuickChatModel.send calls this first): strokes not flattened yet go into their
    /// picture now, so the message carries the drawn one.
    func flush() { commit() }

    /// Done: the strokes are kept, and the window closes.
    func done() { close() }

    // MARK: the window

    /// The window closed (or Esc, ⌘W, Done, or a check closes it): the strokes are flattened first, then the picture, the
    /// views and the window are released.
    func close() {
        commit()
        let w = window
        window = nil
        scroll = nil
        canvas = nil
        current = nil
        onEdit = nil
        editable = false
        pencil = false
        strokeCount = 0
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        w?.delegate = nil
        w?.contentView = nil
        w?.orderOut(nil)
    }

    func windowWillClose(_ notification: Notification) { close() }

    /// A key the viewer takes (read from the window's `performKeyEquivalent`); true when it did.
    func handle(_ e: NSEvent) -> Bool {
        guard e.type == .keyDown else { return false }
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        if e.keyCode == 53, mods.isEmpty { close(); return true }                  // Esc
        guard mods.contains(.command), mods.isSubset(of: [.command, .shift]), let c = e.charactersIgnoringModifiers else { return false }
        let plain = mods == .command
        switch c {
        case "w" where plain: close()
        case "0" where plain: fit()
        case "z" where plain: if editable { undo() }
        case "=", "+": zoomIn()
        case "-", "_": zoomOut()
        default: return false
        }
        return true
    }

    private static func screenFrame() -> NSRect {
        if QCQuiet.on { return QCQuiet.screen }
        let panel = NSApp.windows.compactMap { $0 as? QuickChatPanel }.first { $0.isVisible }
        return (panel?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private static func backingScale() -> CGFloat {
        if QCQuiet.on { return 2 }
        let panel = NSApp.windows.compactMap { $0 as? QuickChatPanel }.first { $0.isVisible }
        return (panel?.screen ?? NSScreen.main)?.backingScaleFactor ?? 2
    }

    private func makeWindow() -> NSWindow {
        let size = QCViewerSize.least
        let w = QCViewerWindow(contentRect: NSRect(origin: .zero, size: size),
                               styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.viewer = self
        w.title = "Image"
        w.isReleasedWhenClosed = false          // we own it: closing must not free it under a call still on the stack
        w.delegate = self
        w.contentMinSize = size
        w.appearance = NSAppearance(named: .darkAqua)
        let bar = QCViewerSize.toolbar
        let box = NSView(frame: NSRect(origin: .zero, size: size))
        let sv = NSScrollView(frame: NSRect(x: 0, y: 0, width: size.width, height: size.height - bar))
        sv.autoresizingMask = [.width, .height]
        sv.contentView = QCCenteringClipView()
        sv.hasVerticalScroller = true
        sv.hasHorizontalScroller = true
        sv.autohidesScrollers = true
        sv.allowsMagnification = true
        sv.drawsBackground = true
        sv.backgroundColor = NSColor(srgbRed: 0x14 / 255, green: 0x14 / 255, blue: 0x13 / 255, alpha: 1)
        let cv = QCCanvasView(frame: .zero)
        cv.onChange = { [weak self] in self?.strokeCount = self?.canvas?.strokes.count ?? 0 }
        sv.documentView = cv
        let host = NSHostingView(rootView: QCViewerBar(viewer: self))
        host.frame = NSRect(x: 0, y: size.height - bar, width: size.width, height: bar)
        host.autoresizingMask = [.width, .minYMargin]
        box.addSubview(sv)
        box.addSubview(host)
        w.contentView = box
        scroll = sv
        canvas = cv
        let nc = NotificationCenter.default
        observers = [
            nc.addObserver(forName: NSScrollView.didEndLiveMagnifyNotification, object: sv, queue: .main) { [weak self] _ in self?.pinched() },
            // the window is sized by hand: while the picture is fitted it stays fitted
            nc.addObserver(forName: NSView.frameDidChangeNotification, object: sv, queue: .main) { [weak self] _ in
                if self?.fitting == true { self?.fit() }
            },
        ]
        return w
    }
}

/// The viewer's window: the keys it takes are the viewer's (⌘W, Esc, ⌘+ ⌘− ⌘0, ⌘Z).
final class QCViewerWindow: NSWindow {
    weak var viewer: QCImageViewer?
    override var canBecomeKey: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if viewer?.handle(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
    override func cancelOperation(_ sender: Any?) { viewer?.close() }
}

/// A clip view that keeps a picture smaller than the window in the middle of it.
final class QCCenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var r = super.constrainBoundsRect(proposed)
        guard let doc = documentView else { return r }
        if r.width > doc.frame.width { r.origin.x = (doc.frame.width - r.width) / 2 }
        if r.height > doc.frame.height { r.origin.y = (doc.frame.height - r.height) / 2 }
        return r
    }
}

/// The picture drawn at its own pixels (one unit is one picture pixel, so the scroll view's magnification is the zoom),
/// with the strokes over it. Flipped: strokes are from the top left, as QCImageEdit.flatten takes them.
final class QCCanvasView: NSView {
    private var picture: NSImage?
    var strokes: [QCStroke] = []
    private var drawing: QCStroke?
    private var width: CGFloat = 3
    var onChange: () -> Void = {}
    var pencil = false { didSet { window?.invalidateCursorRects(for: self) } }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func load(_ image: QCImage) {
        strokes = []
        drawing = nil
        pencil = false
        picture = QCImageEdit.decode(image).map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        width = QCStroke.width(forPixels: image.pixels)
        frame = NSRect(origin: .zero, size: image.pixels)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Attached image")
        needsDisplay = true
    }

    override func draw(_ dirty: NSRect) {
        picture?.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                      hints: [.interpolation: NSImageInterpolation.high])
        QCImageEdit.inkNS.setStroke()
        QCImageEdit.inkNS.setFill()
        for s in strokes + (drawing.map { [$0] } ?? []) where !s.points.isEmpty {
            if s.points.count == 1 {
                let c = s.points[0]
                NSBezierPath(ovalIn: NSRect(x: c.x - width / 2, y: c.y - width / 2, width: width, height: width)).fill()
            } else {
                let path = NSBezierPath()
                path.lineWidth = width
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.move(to: s.points[0])
                for q in s.points.dropFirst() { path.line(to: q) }
                path.stroke()
            }
        }
    }

    private func point(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: min(max(p.x, 0), bounds.width), y: min(max(p.y, 0), bounds.height))
    }

    override func mouseDown(with event: NSEvent) {
        guard pencil else { return super.mouseDown(with: event) }
        drawing = QCStroke(points: [point(event)])
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard pencil, drawing != nil else { return super.mouseDragged(with: event) }
        drawing?.points.append(point(event))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard pencil, let s = drawing else { return super.mouseUp(with: event) }
        drawing = nil
        strokes.append(s)
        needsDisplay = true
        onChange()
    }

    override func resetCursorRects() {
        if pencil { addCursorRect(visibleRect, cursor: .crosshair) }
    }
}

/// The toolbar above the picture: zoom, then (a picture not sent yet) the pencil, undo and clear, and Done once there is a
/// stroke. The app's icon buttons, compact.
struct QCViewerBar: View {
    @ObservedObject var viewer: QCImageViewer

    var body: some View {
        HStack(spacing: 2) {
            QCIconButton(symbol: "minus.magnifyingglass", help: "Zoom out (⌘−)", small: true, label: "Zoom out",
                         enabled: viewer.percent > QCZoom.least + 0.5) { viewer.zoomOut() }.qcPointingHand()
            Text(QCZoom.label(viewer.percent))
                .font(.system(size: 11.5, weight: .medium).monospacedDigit()).foregroundColor(QCColor.soft)
                .frame(width: 48).accessibilityLabel("Zoom \(QCZoom.label(viewer.percent))")
            QCIconButton(symbol: "plus.magnifyingglass", help: "Zoom in (⌘+)", small: true, label: "Zoom in",
                         enabled: viewer.percent < QCZoom.most - 0.5) { viewer.zoomIn() }.qcPointingHand()
            QCIconButton(symbol: "arrow.up.left.and.down.right.magnifyingglass", help: "Fit in the window (⌘0)", small: true,
                         label: "Fit in the window", on: viewer.fitting) { viewer.fit() }.qcPointingHand()
            if viewer.editable {
                Rectangle().fill(QCColor.line).frame(width: 1, height: 16).padding(.horizontal, 6)
                QCIconButton(symbol: "pencil", help: "Draw", small: true, label: "Pencil", on: viewer.pencil) { viewer.togglePencil() }
                    .qcPointingHand()
                QCIconButton(symbol: "arrow.uturn.backward", help: "Undo the last stroke (⌘Z)", small: true, label: "Undo the last stroke",
                             enabled: viewer.strokeCount > 0) { viewer.undo() }.qcPointingHand()
                QCIconButton(symbol: "trash", help: "Clear the strokes", small: true, label: "Clear the strokes",
                             enabled: viewer.strokeCount > 0) { viewer.clear() }.qcPointingHand()
            }
            Spacer(minLength: 8)
            if viewer.editable && viewer.strokeCount > 0 {
                Button { viewer.done() } label: {
                    Text("Done").font(.system(size: 11.5, weight: .semibold)).foregroundColor(.white)
                        .padding(.horizontal, 10).frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(QCColor.send))
                        .qcControl()
                }
                .buttonStyle(.plain).qcPointingHand().help("Keep the drawing and close")
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: QCViewerSize.toolbar, maxHeight: QCViewerSize.toolbar)
        .background(QCColor.window)
        .overlay(Rectangle().fill(QCColor.line).frame(height: 1), alignment: .bottom)
    }
}
