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

/// What became of a picture drawn on, handed to its attachment's place: put in it, the attachment is gone (sent, removed, a
/// new chat), or there is no room for it in the chat (or it could not be made): the old one stays.
enum QCEditResult { case replaced, gone, noRoom }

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
    /// Takes the picture drawn on (nil: its strokes couldn't be flattened) in place of the attachment, and says whether it
    /// did (QuickChatModel.receiveDrawing).
    private var onEdit: ((QCImage?) -> QCEditResult)?
    private var scroll: NSScrollView?
    private var canvas: QCCanvasView?
    private var observers: [NSObjectProtocol] = []
    /// Screen pixels to a point on the window's screen (2 on a Retina one).
    private(set) var backing: CGFloat = 2
    /// Strokes on their way into a picture, flattened off the main thread (close, Done, another picture pressed).
    private var jobs: [Job] = []
    /// The pictures drawn on so far, by id: a thumbnail still holds the picture it was made from until its view is drawn
    /// again, and a press on it must open the drawn one.
    private var drawn: [UUID: QCImage] = [:]

    /// A picture pressed: the window (made on the first press) shows it, replacing what it showed. `edit`: told the picture
    /// drawn on, when the window leaves this one with strokes on it; nil for a picture that can't be drawn on.
    func show(_ pressed: QCImage, edit: ((QCImage?) -> QCEditResult)? = nil) {
        settle()                                     // strokes a moment ago let go of are in their picture first
        let image = drawn[pressed.id] ?? pressed
        if let w = window, let now = current, now.id == pressed.id, (edit != nil) == editable {
            // the same thumbnail again: the window and its strokes are as they are (the thumbnail's own picture may be
            // older than the one drawn on here), it only comes forward
            if edit != nil { onEdit = edit }
            bringForward(w)
            return
        }
        if let job = take() { start(job) }           // another picture pressed: the strokes on this one are kept first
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
        if Self.reveal, !w.isVisible { QCHTMLPreview.place(w) }
        backing = Self.backing(of: w)                 // the screen it is on now
        fit()
        if Self.reveal { bringForward(w) }
    }

    private func bringForward(_ w: NSWindow) {
        guard Self.reveal else { return }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    /// The window's screen scale (the window itself once it has one; checks have a fixed 2).
    private static func backing(of w: NSWindow) -> CGFloat { QCQuiet.on ? 2 : w.backingScaleFactor }

    /// The window moved to a screen with another scale: the zoom is kept as the percent says.
    func windowDidChangeBackingProperties(_ notification: Notification) {
        guard let w = window else { return }
        let b = Self.backing(of: w)
        guard b != backing else { return }
        let p = percent, wasFitting = fitting
        backing = b
        if wasFitting { fit() } else { setPercent(p, fit: false) }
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

    /// The strokes on the canvas, taken off it with the picture they are on and where to hand the result.
    private final class Job {
        let image: QCImage
        let strokes: [QCStroke]
        let edit: (QCImage?) -> QCEditResult
        /// Left when the flattening is done (it runs off the main thread); `result` is nil when it failed.
        let finished = DispatchGroup()
        var result: QCImage?
        var outcome: QCEditResult?          // set when the result was handed on (main thread only)
        init(image: QCImage, strokes: [QCStroke], edit: @escaping (QCImage?) -> QCEditResult) {
            self.image = image; self.strokes = strokes; self.edit = edit
        }
    }

    private func take() -> Job? {
        guard let image = current, let onEdit, let canvas, !canvas.strokes.isEmpty else { return nil }
        let job = Job(image: image, strokes: canvas.strokes, edit: onEdit)
        canvas.strokes = []
        canvas.needsDisplay = true
        strokeCount = 0
        return job
    }

    /// Flattens off the main thread (a 1568 px picture takes a moment: not under a close or a press), then hands the
    /// picture on from the main thread. A result that lands after the attachment is gone (a new chat, a send, ✕) finds no
    /// picture to replace (QuickChatModel.replaceImage says `gone`) and lands nowhere.
    private func start(_ job: Job) {
        jobs.append(job)
        job.finished.enter()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            job.result = QCImageEdit.flatten(job.image, strokes: job.strokes)
            job.finished.leave()
            DispatchQueue.main.async { self?.apply(job) }
        }
    }

    @discardableResult private func apply(_ job: Job) -> QCEditResult {
        if let o = job.outcome { return o }
        let o = job.edit(job.result)
        job.outcome = o
        jobs.removeAll { $0 === job }
        if o == .replaced, let new = job.result { drawn[new.id] = new }
        return o
    }

    /// Strokes still being flattened are waited for and handed on now (a press, or a send, comes before their turn).
    private func settle() {
        for j in jobs { j.finished.wait(); apply(j) }
    }

    /// A message is about to be sent (QuickChatModel.send calls this first): strokes not flattened yet go into their
    /// picture now, so the message carries the drawn one. Synchronous on purpose: a send is rare with strokes open, a
    /// flatten of a photo takes about 100 to 300 ms (the PNG try, then the JPEG), and the send must read the drawn picture
    /// right after. Returns nil when there were no strokes to flatten, else what became of them. `noRoom` (no room for
    /// the drawing in the chat, or the strokes couldn't be flattened: the attachment has said why) leaves the strokes on
    /// the canvas and the caller sends nothing.
    @discardableResult func flush() -> QCEditResult? {
        settle()
        guard let image = current, let onEdit, let canvas, !canvas.strokes.isEmpty else { return nil }
        let new = QCImageEdit.flatten(image, strokes: canvas.strokes)
        let result = onEdit(new)
        switch result {
        case .replaced:
            guard let new else { return result }
            drawn[new.id] = new
            canvas.strokes = []
            strokeCount = 0
            current = new                       // the window goes on with the picture as it is now: more strokes go on it
            canvas.load(new)
            canvas.pencil = pencil
        case .gone:
            canvas.strokes = []
            strokeCount = 0
            endDrawing()
        case .noRoom:
            break
        }
        return result
    }

    private func endDrawing() {
        onEdit = nil
        editable = false
        pencil = false
        canvas?.pencil = false
    }

    /// These pictures leave the field (sent, or taken off with ✕): what is open on one of them can no longer be kept, so it
    /// goes on as a view only.
    func detach(ids: [UUID]) {
        ids.forEach { drawn[$0] = nil }
        guard let c = current, ids.contains(c.id) else { return }
        canvas?.strokes = []
        canvas?.needsDisplay = true
        strokeCount = 0
        endDrawing()
    }

    /// Done: the strokes are kept, and the window closes.
    func done() { close() }

    // MARK: the window

    /// The window closed (or Esc, ⌘W, Done, or a check closes it): the strokes are taken into a picture (off the main
    /// thread), and the views and the window are released at once. `keepStrokes: false`, the chat is gone: nothing is kept.
    func close(keepStrokes: Bool = true) {
        if keepStrokes { if let job = take() { start(job) } } else { drawn = [:] }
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
        // only a key meant for this window (the checks' window is never key, and their events have no window)
        if !QCQuiet.on { guard e.window === window, window?.isKeyWindow == true else { return false } }
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        if e.keyCode == 53, mods.isEmpty { close(); return true }                  // Esc
        guard mods.contains(.command), mods.isSubset(of: [.command, .shift]), let c = e.charactersIgnoringModifiers else { return false }
        let plain = mods == .command
        // ⌘W and ⌘Z by the key's place on a layout without Latin letters (Cyrillic), as the panel's Edit keys are
        if plain, let letter = QuickChatPanel.shortcutLetter(e) {
            if letter == "w" { close(); return true }
            if letter == "z" { if editable { undo() }; return true }
        }
        switch c {
        case "0" where plain: fit()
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
