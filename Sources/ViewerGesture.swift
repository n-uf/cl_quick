// ViewerGesture: the picture viewer's trackpad gestures, seen and, where the app would otherwise miss them, taken.
//
// A pinch reaches the viewer as a magnify event. The panel is a non-activating one in an app that is never the active app, and
// macOS may not hand gestures to an inactive app's window although it hands it scroll events. Two things, both only while the
// viewer is up:
//   - a log (os_log, the app's bundle id, category "viewer-gesture") of what is seen: the event's type and phase, whether the
//     app is active, whether the panel is key, and for a monitor whether the pointer is inside the panel. Nothing of any
//     picture or text: only those words. `log stream --predicate 'category == "viewer-gesture"'` reads it.
//   - a local monitor (every event the app is given: logged, never taken) and a global one (the magnify events given to
//     another app, which the app would otherwise never see): when the pointer is inside the viewer's panel the global one drives
//     the zoom, as the panel's own sendEvent does for a pinch that does reach it.
// A global monitor of gesture events is not a key logger: macOS asks for Accessibility only for key events; none of this
// needs it, and nothing here asks for a permission. Both monitors go when the viewer closes.

import AppKit
import os

enum QCViewerGesture {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "cl_quick", category: "viewer-gesture")
    private static var local: Any?
    private static var global: Any?

    /// The gesture events worth a line.
    static let mask: NSEvent.EventTypeMask = [.magnify, .smartMagnify, .beginGesture, .endGesture, .swipe]

    /// Where the pointer is (a check replaces it).
    static var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    /// Told every line that is logged (a check reads them); nil in the app.
    static var sink: ((String) -> Void)?

    static var isRunning: Bool { local != nil || global != nil }

    /// The word for an event type, nil for one that is none of these.
    static func name(_ type: NSEvent.EventType) -> String? {
        switch type {
        case .magnify: return "magnify"
        case .smartMagnify: return "smartMagnify"
        case .beginGesture: return "beginGesture"
        case .endGesture: return "endGesture"
        case .swipe: return "swipe"
        default: return nil
        }
    }

    /// One line: where it was seen (`from`), the type and the phase (raw), whether the app is active and the panel is key, and
    /// (for a monitor) whether the pointer is inside the panel.
    static func note(_ event: NSEvent, from: String, inside: Bool? = nil) {
        guard let kind = name(event.type) else { return }
        let panel = QCImageViewer.shared.overlay?.window
        let line = "\(from) \(kind) phase=\(event.phase.rawValue) appActive=\(NSApp.isActive) panelKey=\(panel?.isKeyWindow ?? false)"
            + (inside.map { " pointerInPanel=\($0)" } ?? "")
        logger.info("\(line, privacy: .public)")
        sink?(line)
    }

    /// The monitors: on while the viewer is up (QCImageViewer.show), off when it closes.
    static func start() {
        guard local == nil else { return }
        local = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            note(event, from: "local", inside: insidePanel())
            return event          // (logged, never taken)
        }
        global = NSEvent.addGlobalMonitorForEvents(matching: .magnify) { event in handleGlobal(event) }
    }

    static func stop() {
        if let m = local { NSEvent.removeMonitor(m) }
        if let m = global { NSEvent.removeMonitor(m) }
        local = nil; global = nil
    }

    /// The number of the window on top at a point of the screen (a check replaces it).
    static var topWindow: (NSPoint) -> Int = { NSWindow.windowNumber(at: $0, belowWindowWithWindowNumber: 0) }

    /// Whether the pointer is over the panel the viewer is in: inside its frame, the panel on screen, and the panel the window on
    /// top there. A window covering the panel does not count: the picture under it is hidden, and a pinch over that window is
    /// that window's. (A global monitor only sees the event: it cannot take it away from the app it is given to, so over a
    /// covering window both that app and this picture would zoom, which is why this one does not.)
    static func insidePanel() -> Bool {
        guard let w = QCImageViewer.shared.overlay?.window, w.isVisible else { return false }
        let p = pointer()
        return w.frame.contains(p) && topWindow(p) == w.windowNumber
    }

    /// A magnify event given to another app (the app is not active, or the pointer is over another window): logged, and, with
    /// the pointer inside the viewer's panel and the viewer up, the pinch zooms it.
    static func handleGlobal(_ event: NSEvent) {
        let inside = insidePanel()
        note(event, from: "global", inside: inside)
        guard event.type == .magnify, inside, QCImageViewer.shared.overlay != nil else { return }
        QCImageViewer.shared.pinch(event)
    }
}
