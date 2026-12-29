// ImageViewer: an attached picture, big. A press on a thumbnail (over the field, or above a sent message) opens a lightbox
// in the chat panel (quick_ui's QCViewerOverlay: a view inside QuickChatPanel, never a window of its own): the panel's own content
// is hidden behind it, and the panel is one window with a clear top strip (QCViewerLayout) and the picture's surface under
// it, edge to edge with rounded corners, the picture drawn from the bytes that are sent (up to 1568 px, already in memory),
// never from a thumbnail. In the strip: the tools capsule (the ✕'s look), centred, and the ✕ at its right end. Esc, ⌘W or ✕
// closes it. The capsule holds the zoom group − % + Fit (steps 25 to 400 %; ⌘− ⌘+ ⌘0; a pinch, and a drag or the trackpad's
// scroll pan a picture larger than its surface; Fit greyed while fitted), a divider, and for a picture not sent yet the
// drawing group: a pencil, then pen, highlighter, box and arrow, the pen's colour and thickness (a small card that drops
// down over the picture), undo (⌘Z) and Reset all (every mark off and the fit again; undo brings the marks back). Marks are
// in the picture's own pixels so they stay put under any zoom. The panel's frame follows the picture at its zoom while it
// is up (QCViewerLayout.panelSize, QuickChat.lightbox): its height and the strip, its width never less than the bar's, at
// most 85 % of the screen; the picture pans inside past that, and the frame is given back exactly when it closes. When the
// lightbox closes (or another thumbnail is pressed) the marks are flattened into the picture, which takes the attachment's
// place (QCImageEdit.flatten, QuickChatModel.replaceImage). A sent message's picture is view and zoom only.
//
// Incognito: the picture, its marks, the pen's settings and the flattened result live in memory only; no file, no cache,
// no defaults, no log of them.

import AppKit
import Combine
import quick_ui

/// What became of a picture drawn on, handed to its attachment's place: put in it, the attachment is gone (sent, removed, a
/// new chat), or there is no room for it in the chat (or it could not be made): the old one stays.
enum QCEditResult { case replaced, gone, noRoom }

/// What the open lightbox asks of the chat panel's size: the picture at its zoom, in points, and whether it can be drawn on
/// (a wider capsule needs a wider panel).
struct QCViewerAsk: Equatable {
    var zoomed: CGSize
    var editable: Bool
}

final class QCImageViewer: NSObject, ObservableObject {
    static let shared = QCImageViewer()

    override init() {
        super.init()
        // Increase contrast turned on or off: the lightbox's AppKit layers are drawn again with the rest of its stage
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(faceChanged),
                                                          name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    /// What the toolbar shows.
    @Published private(set) var percent: Double = 100
    @Published private(set) var fitting = true
    /// The marks on the picture not yet saved into it. The Cancel key is out while there are some (the strip lays out again).
    @Published private(set) var strokeCount = 0 { didSet { if (oldValue > 0) != (strokeCount > 0) { overlay?.relayout() } } }
    /// The marks each Reset all took off, the last one last: undo brings them back as one step, once the marks drawn since
    /// are undone. Gone with the picture's marks (another picture, closed, flattened).
    @Published private var resets: [[QCStroke]] = []
    @Published private(set) var pencil = false
    /// Whether the picture can be drawn on (it is not sent yet); a sent one has no pencil.
    @Published private(set) var editable = false
    /// The pen's tool, colour and thickness: what the last mark used. In memory for the run only, so they are what the next
    /// picture opens with.
    @Published var pen = QCPen()
    /// The card with the colours and thicknesses is out over the picture.
    @Published private(set) var settingsOpen = false

    /// What the lightbox shows now.
    private var shown: QCViewerValue {
        var v = QCViewerValue(percent: percent, fitting: fitting, editable: editable, pencil: pencil, pen: pen, settingsOpen: settingsOpen,
                              marks: hasUnsavedMarks, canUndo: canUndo, canReset: canReset, canCopy: current != nil, copied: copied, backing: backing)
        v.face = QuickChat.shared.settings.face
        v.highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        return v
    }
    /// What its keys and gestures do here.
    private var actions: QCViewerActions {
        QCViewerActions(close: { [unowned self] in close() }, cancel: { [unowned self] in cancel() },
                        zoomOut: { [unowned self] in zoomOut() }, zoomIn: { [unowned self] in zoomIn() }, fit: { [unowned self] in fit() },
                        copy: { [unowned self] in copyPicture() }, togglePencil: { [unowned self] in togglePencil() },
                        toggleSettings: { [unowned self] in toggleSettings() }, closeSettings: { [unowned self] in closeSettings() },
                        setPen: { [unowned self] in pen = $0 }, undo: { [unowned self] in undo() }, reset: { [unowned self] in resetAll() },
                        pinch: { [unowned self] in pinch($0) }, moved: { QuickChat.shared.lightboxMoved() },
                        screen: { QuickChat.shared.lightboxVisible }, backingChanged: { [unowned self] in backingChanged() })
    }

    /// Another face was chosen, or Increase contrast switched: a lightbox that is up takes its stage.
    @objc func faceChanged() {
        guard overlay != nil else { return }
        objectWillChange.send()
        DispatchQueue.main.async { [weak self] in self?.overlay?.relayout() }
    }

    /// Whether a key of the capsule can be pressed now.
    func enabled(_ item: QCViewerBar.Item) -> Bool { shown.enabled(item) }

    // MARK: copy

    /// Where Copy writes (a check points it at a pasteboard of its own: the person's clipboard is never touched there).
    static var pasteboard: () -> NSPasteboard = { .general }
    /// Copy was pressed a moment ago: its key shows a checkmark for about a second.
    @Published private(set) var copied = false
    private var copiedReset: DispatchWorkItem?

    /// Copy: the picture at its own size with all the marks on it now (saved into it or not) as PNG and TIFF on the pasteboard.
    /// Nothing is saved or closed, and nothing is written to a file: the pixels are made in memory and handed to the pasteboard.
    /// Returns whether it copied.
    @discardableResult func copyPicture() -> Bool {
        guard let image = current, let cg = QCImageEdit.render(image, strokes: strokes) else { return false }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let png = rep.representation(using: .png, properties: [:]), let tiff = rep.tiffRepresentation else { return false }
        let pb = Self.pasteboard()
        pb.clearContents()
        pb.setData(png, forType: .png)
        pb.setData(tiff, forType: .tiff)
        copied = true
        copiedReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in self?.copied = false }
        copiedReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: reset)
        return true
    }

    /// The least size the chat panel may be sized to by hand while the lightbox is up (nil: none is up).
    var leastPanel: NSSize? {
        overlay == nil ? nil : QCViewerLayout.least(editable: editable)
    }

    /// The picture's size in points at 100 % on this screen.
    var pictureSize: CGSize {
        guard let image = current else { return .zero }
        return CGSize(width: image.pixels.width / backing, height: image.pixels.height / backing)
    }

    /// The picture's size in points at the zoom it is at: what the panel's frame follows.
    var zoomedSize: CGSize {
        let s = pictureSize, k = CGFloat(percent / 100)
        return CGSize(width: s.width * k, height: s.height * k)
    }

    /// What the panel is asked to be while the lightbox is up (QuickChat.lightbox asks when it sizes the panel, so a size
    /// that waited for the user's resize to end is the latest one).
    private var ask: () -> QCViewerAsk {
        { [unowned self] in QCViewerAsk(zoomed: zoomedSize, editable: editable) }
    }

    /// The panel sized to the picture at the zoom now (and given its room back when the lightbox closes).
    private func sizePanel() { QuickChat.shared.lightbox(true, ask: ask) }

    /// The lightbox, while one is up (in the chat panel's lightbox slot, over its content).
    private(set) var overlay: QCViewerOverlay? { didSet { QCViewerOverlay.up = overlay } }
    var isOpen: Bool { overlay != nil }
    /// Whether the lightbox is up over this view (QCViewerOverlay.covers).
    func covers(_ view: NSView) -> Bool { QCViewerOverlay.covers(view) }
    private(set) var current: QCImage?
    /// Takes the picture drawn on (nil: its strokes couldn't be flattened) in place of the attachment, and says whether it
    /// did (QuickChatModel.receiveDrawing).
    private var onEdit: ((QCImage?) -> QCEditResult)?
    private var canvas: QCCanvasView? { overlay?.canvas }
    /// Screen pixels to a point on the panel's screen (2 on a Retina one).
    private(set) var backing: CGFloat = 2
    /// Strokes on their way into a picture, flattened off the main thread (close, another picture pressed).
    private var jobs: [Job] = []
    /// The pictures drawn on so far, by id: a thumbnail still holds the picture it was made from until its view is drawn
    /// again, and a press on it must open the drawn one.
    private var drawn: [UUID: QCImage] = [:]

    /// A picture pressed: the lightbox (made on the first press) shows it, replacing what it showed. `edit`: told the
    /// picture drawn on, when the lightbox leaves this one with marks on it; nil for a picture that can't be drawn on.
    func show(_ pressed: QCImage, edit: ((QCImage?) -> QCEditResult)? = nil) {
        settle()                                     // strokes a moment ago let go of are in their picture first
        let image = drawn[pressed.id] ?? pressed
        if overlay != nil, let now = current, now.id == pressed.id, (edit != nil) == editable {
            // the same thumbnail again: the lightbox and its marks are as they are (the thumbnail's own picture may be
            // older than the one drawn on here)
            if edit != nil { onEdit = edit }
            return
        }
        // where a new lightbox goes: the panel's slot. A panel without one (its content not laid out yet) would get a lightbox
        // that is never drawn, over a panel grown for nothing: the press opens nothing, and the next one tries again.
        var slot: QCLightboxSlotView?
        if overlay == nil {
            let panel = QCViewerOverlay.panel()
            slot = QCViewerOverlay.findSlot(panel)
            if panel != nil, slot == nil { return }
        }
        if let job = take() { start(job) }           // another picture pressed: the marks on this one are kept first
        current = image
        onEdit = edit
        editable = edit != nil
        pencil = false
        settingsOpen = false
        strokeCount = 0; resets = []
        copiedReset?.cancel(); copied = false                // (a checkmark from the last picture's Copy does not carry over)
        backing = Self.backingScale()
        percent = fitPercent ?? 100; fitting = true          // the panel is sized for the picture as it opens: fitted
        let o: QCViewerOverlay
        if let open = overlay {
            o = open
            o.canvas.load(image)
            o.canvas.pencil = false
            sizePanel()                                      // another picture: the panel follows this one, from the frame the bar had
        } else {
            o = makeOverlay(in: slot)
            overlay = o
            o.canvas.load(image)
            o.canvas.pencil = false
        }
        fit()
    }

    /// The visible frame of the screen the panel is on (the lightbox's room); a main screen's, or a check's, with no panel.
    private var visibleFrame: CGRect {
        QuickChat.shared.lightboxVisible ?? (QCQuiet.on ? QCQuiet.screen : NSScreen.main?.visibleFrame ?? QCQuiet.screen)
    }

    /// The panel's screen scale (checks have a fixed 2).
    private static func backingScale() -> CGFloat {
        if QCQuiet.on { return 2 }
        return (QCViewerOverlay.panel()?.screen ?? NSScreen.main)?.backingScaleFactor ?? 2
    }

    /// The panel moved to a screen with another scale: the zoom is kept as the percent says.
    func backingChanged() {
        let b = Self.backingScale()
        guard overlay != nil, b != backing else { return }
        let p = percent, wasFitting = fitting
        backing = b
        if wasFitting { fit() } else { setPercent(p, fit: false) }
    }

    // MARK: zoom

    /// The canvas's scale: the percent over the screen's pixels per point (checks read it).
    var magnification: CGFloat { canvas?.scale ?? 0 }

    func zoomIn() { setPercent(QCZoom.zoomIn(from: percent), fit: false) }
    func zoomOut() { setPercent(QCZoom.zoomOut(from: percent), fit: false) }

    /// Whether a small picture opens (and Fit goes back to) larger than 100 %: a picture that does not fill the bar's width at
    /// 100 % is enlarged to fill it (not past the top step), so it uses the room as a resize does. (A check turns it off to
    /// look at the other geometry with small pictures that stay as they are.)
    static var enlargesSmall = true

    /// The opening zoom, which Fit (⌘0 and the key) goes back to. A picture larger than the biggest the panel may be (85 % of
    /// the screen less the strip) shows whole at the percent that fits there, never past 100: the panel then follows the
    /// picture. A smaller one is enlarged to the most the bar's width and that room allow, even past 100 %, but at most the top
    /// step (400 %: a 40-pixel icon stops there); the panel then hugs it (width never under the bar's, height by its shape).
    private var fitPercent: Double? {
        guard let image = current else { return nil }
        let room = QCViewerLayout.room(cap: QCViewerLayout.cap(of: visibleFrame))
        let whole = QCZoom.fit(pixels: image.pixels, viewport: room, backing: backing)
        guard Self.enlargesSmall else { return whole }
        // the width to fill: the bar's, or the least the panel can be for this picture when the chat is narrower than that (the
        // panel is then wider than the bar, so a picture filling only the bar's width would start with bands at its sides)
        let bar = min(max(QuickChat.shared.lightboxBarWidth ?? room.width, QCViewerLayout.leastWidth(editable: editable)), room.width)
        return max(whole, QCZoom.fill(pixels: image.pixels, viewport: CGSize(width: bar, height: room.height), backing: backing))
    }

    /// The whole picture, at most as big as the panel may be.
    func fit() {
        guard let p = fitPercent else { return }
        setPercent(p, fit: true)
    }

    private func setPercent(_ p: Double, fit: Bool, resize: Bool = true) {
        guard let o = overlay else { return }
        percent = p
        fitting = fit
        if resize { sizePanel() }      // the panel follows the picture at this zoom (its overlay is laid out as it is sized)
        o.canvas.scale = CGFloat(p / 100) / backing
        if fit { o.canvas.centreOnPicture() }
        o.relayout()
        o.refreshCursor()              // zoomed past its box or back: the open hand comes or goes under the pointer
    }

    /// The user is sizing the panel (a live resize, from the overlay's setFrameSize): the zoom becomes the largest that fits
    /// the picture's surface at the new size, above 100 % too, so the picture uses the most room and the % follows. The panel
    /// is not touched here (the user is sizing it); when the resize ends it hugs the picture (QuickChat's onResized, as a zoom
    /// step does). Fit (⌘0) still means the fit at the size the panel opens at.
    func fillSurface(of size: CGSize) {
        guard let o = overlay, let image = current else { return }
        let surface = QCViewerLayout.surface(in: size).size
        let p = QCZoom.fill(pixels: image.pixels, viewport: surface, backing: backing)
        guard abs(p - percent) > 0.001 else { return }
        setPercent(p, fit: fitPercent.map { abs($0 - p) < 0.05 } ?? false, resize: false)
        o.canvas.centreOnPicture()
        o.relayout()
    }

    /// A magnify event of the trackpad, wherever it was delivered (the panel's sendEvent, the overlay, the canvas): its delta
    /// zooms live while the fingers move and the last event (ended or cancelled) sizes the panel once.
    func pinch(_ event: NSEvent) {
        pinch(by: event.magnification, ended: event.phase.contains(.ended) || event.phase.contains(.cancelled))
    }

    /// A pinch: `delta` is the fraction the fingers moved (+0.1: 10 % bigger). At its end a zoom close to the fit is the fit.
    func pinch(by delta: CGFloat, ended: Bool) {
        guard overlay != nil, let fitP = fitPercent else { return }
        let p = min(max(percent * Double(1 + delta), min(QCZoom.least, fitP)), QCZoom.most)
        // while the fingers are down the picture zooms inside the frame the panel has (no resize per event); the panel is
        // sized once, at the end
        if ended, abs(p - fitP) < 3 { fit() } else { setPercent(p, fit: false, resize: ended) }
    }

    // MARK: pencil

    func togglePencil() {
        guard editable else { return }
        pencil.toggle()
        if !pencil { settingsOpen = false }
        canvas?.pencil = pencil
        overlay?.relayout()
    }

    /// The card with the pen's colours and thicknesses, out over the picture off the colour dot (and put away again).
    func toggleSettings() {
        guard editable, pencil else { return }
        settingsOpen.toggle()
        overlay?.relayout()
    }

    func closeSettings() {
        guard settingsOpen else { return }
        settingsOpen = false
        overlay?.relayout()
    }

    /// Undo: the last mark goes; with none left, the marks the last Reset all took off come back, as one step. Only the
    /// marks: the zoom stays where it is (the fit Reset all came to), on purpose.
    var canUndo: Bool { editable && (strokeCount > 0 || !resets.isEmpty) }
    func undo() {
        guard editable, let canvas else { return }
        if !canvas.strokes.isEmpty { canvas.strokes.removeLast() }
        else if let back = resets.popLast() { canvas.strokes = back }
        else { return }
        canvas.needsDisplay = true
        strokeCount = canvas.strokes.count
    }

    /// Reset all: every mark off and the whole picture in view again; the pen's tool, colour and thickness stay.
    var canReset: Bool { editable && (strokeCount > 0 || !fitting) }
    func resetAll() {
        guard editable, let canvas else { return }
        if !canvas.strokes.isEmpty {
            resets.append(canvas.strokes)
            canvas.strokes = []
            canvas.needsDisplay = true
            strokeCount = 0
        }
        fit()
    }

    /// The marks drawn so far, which are flattened into the picture and handed on to replace the attachment. With none,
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
        strokeCount = 0; resets = []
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
            strokeCount = 0; resets = []
            current = new                       // the window goes on with the picture as it is now: more strokes go on it
            canvas.load(new)
            canvas.pencil = pencil
            overlay?.relayout()
        case .gone:
            canvas.strokes = []
            strokeCount = 0; resets = []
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
        settingsOpen = false
        canvas?.pencil = false
        if overlay != nil { sizePanel() }          // a picture that can't be drawn on needs less width than one that can
        overlay?.relayout()
    }

    /// Marks not yet saved into the picture on view (what Cancel would drop): only a picture that can be drawn on has any.
    var hasUnsavedMarks: Bool { editable && strokeCount > 0 }

    /// Cancel: closes the viewer without keeping the marks drawn on this picture since they were last saved. What was saved
    /// into the attachment before stays (the pictures drawn earlier are in `drawn` and in their attachments), and so do the
    /// marks of other pictures (flattened in the background from an earlier close or another thumbnail: `jobs`). Only this
    /// canvas's strokes go; the attachment is not touched (nothing is handed to `onEdit`).
    func cancel() {
        guard overlay != nil else { return }
        canvas?.strokes = []
        canvas?.needsDisplay = true
        strokeCount = 0; resets = []
        close()
    }

    /// These pictures leave the field (sent, or taken off with ✕): what is open on one of them can no longer be kept, so it
    /// goes on as a view only.
    func detach(ids: [UUID]) {
        ids.forEach { drawn[$0] = nil }
        guard let c = current, ids.contains(c.id) else { return }
        canvas?.strokes = []
        canvas?.needsDisplay = true
        strokeCount = 0; resets = []
        endDrawing()
    }

    // MARK: the lightbox

    /// The lightbox closed (Esc, ⌘W, ✕, a click on the dimmed area, or a check closes it): the marks are taken into a
    /// picture (off the main thread), and the views are released at once. `keepStrokes: false`, the chat is gone: nothing
    /// is kept.
    func close(keepStrokes: Bool = true) {
        if keepStrokes { if let job = take() { start(job) } } else { drawn = [:] }
        let o = overlay
        overlay = nil
        current = nil
        onEdit = nil
        editable = false
        pencil = false
        settingsOpen = false
        strokeCount = 0; resets = []
        copiedReset?.cancel(); copied = false
        // the panel back to its frame first, then the pointer handed back where it is over the chat as it is now
        if o != nil { QCLightboxState.shared.up = false; QuickChat.shared.lightbox(false) }
        o?.tearDown()
        if o != nil { DispatchQueue.main.async { QCViewerOverlay.panel()?.invalidateShadow() } }     // (the chat is drawn again a turn later)
    }

    /// A key the viewer takes (read from the chat panel's `performKeyEquivalent`, which asks first); true when it did.
    func handle(_ e: NSEvent, in panel: NSWindow) -> Bool {
        guard let o = overlay, e.type == .keyDown else { return false }
        // only a key meant for the panel the lightbox is in, and while it is the key window (a check's panel never is)
        guard panel === o.window, QCQuiet.on || panel.isKeyWindow else { return false }
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        if e.keyCode == 53, mods.isEmpty { close(); return true }                  // Esc
        guard mods.contains(.command), mods.isSubset(of: [.command, .shift]), let c = e.charactersIgnoringModifiers else { return false }
        let plain = mods == .command
        // ⌘W and ⌘Z by the key's place on a layout without Latin letters (Cyrillic), as the panel's Edit keys are
        if plain, let letter = QuickChatPanel.shortcutLetter(e) {
            if letter == "w" { close(); return true }
            if letter == "z" { if editable { undo() }; return true }
            if letter == "c" { copyPicture(); return true }          // ⌘C: the picture with its marks (⇧⌘C is the chat's: it goes on)
        }
        switch c {
        case "0" where plain: fit()
        case "=", "+": zoomIn()
        case "-", "_": zoomOut()
        default: return false
        }
        return true
    }

    /// The lightbox, over the chat panel's whole content: in its slot (QCLightboxSlot), never in the hosting view itself,
    /// where it would not be drawn (`show` found it, and opens nothing in a panel without one). (No panel made yet, as in a
    /// check without one: a panel-sized stand-in that is attached to nothing.)
    private func makeOverlay(in slot: QCLightboxSlotView?) -> QCViewerOverlay {
        QCLightboxState.shared.up = true              // the chat's own content is hidden under it (the strip and the corners are clear)
        QuickChat.shared.flushContent()               // …before the panel is sized, so the chat is never drawn stretched for a frame
        sizePanel()                                 // the panel follows the picture (its frame is given back when it closes)
        let live = QCLive { [unowned self] in shown }.follow(self)
        let o = QCViewerOverlay(live: live, actions: actions,
                                frame: slot?.bounds ?? NSRect(x: 0, y: 0, width: QuickChatRoot.width, height: QuickChatRoot.windowHeight))
        o.canvas.onChange = { [weak self] in self?.strokeCount = self?.canvas?.strokes.count ?? 0 }
        slot?.addSubview(o)
        o.takeKeyboard()
        DispatchQueue.main.async { QCViewerOverlay.panel()?.invalidateShadow() }          // (the chat is hidden a turn later)
        return o
    }
}

extension QCViewerOverlay {
    /// The chat panel the lightbox lies in (the one on screen, else the one there is).
    static func panel() -> QuickChatPanel? {
        let panels = NSApp.windows.compactMap { $0 as? QuickChatPanel }
        return panels.first { $0.isVisible } ?? panels.first
    }
}

extension QCCanvasView {
    /// The picture drawn from the bytes that are sent.
    func load(_ image: QCImage) { load(QCImageEdit.decode(image), pixels: image.pixels) }
}

