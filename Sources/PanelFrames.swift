// PanelFrames: where the user put the chat's panel, kept for each display. A display is known by its UUID (it is the same one after a
// restart, on another port, as another screen of the arrangement) and the size it runs at, so a laptop's own screen, the display on the
// desk and that display at another resolution each have a place of their own. A place is kept from the display's top left corner: where the
// display lies among the others may change, and the panel's top edge is what stays as its height follows its content.
//
// Kept when the user moves or sizes the panel (a drag, ⌘ and ⌃ digits), never when the app or macOS does. Read when the panel is first
// placed in a run and when the displays change (QuickChat.place, QuickChat.screensChanged), and always held inside the visible frame.
// It is panel.json beside settings.json (Files.panel); nothing of it goes anywhere else, and the checks give it a memory of their own.

import AppKit
import quick_ui

/// A display as the panel's places are kept by it.
struct PanelDisplay: Equatable {
    /// "<UUID>@<width>x<height>", in points.
    let key: String
    /// The whole display, and the part of it the menu bar and the Dock leave (global points).
    let frame: NSRect
    let visible: NSRect

    init(uuid: String, frame: NSRect, visible: NSRect) {
        key = "\(uuid)@\(Int(frame.width.rounded()))x\(Int(frame.height.rounded()))"
        self.frame = frame; self.visible = visible
    }

    /// nil: macOS doesn't say which display it is (nothing is kept for it).
    init?(_ screen: NSScreen) {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let id = CGDisplayCreateUUIDFromDisplayID(CGDirectDisplayID(number.uint32Value))?.takeRetainedValue(),
              let uuid = CFUUIDCreateString(nil, id) as String? else { return nil }
        self.init(uuid: uuid, frame: screen.frame, visible: screen.visibleFrame)
    }

    /// Of these displays the one a frame lies on, most of it; nil: on none.
    static func holding(_ f: NSRect, of all: [PanelDisplay]) -> PanelDisplay? {
        func share(_ d: PanelDisplay) -> CGFloat { let i = d.frame.intersection(f); return i.isNull ? 0 : i.width * i.height }
        return all.max { share($0) < share($1) }.flatMap { share($0) > 0 ? $0 : nil }
    }
}

/// Where the panel is on a display, and the sizes the user gave it.
struct PanelPlace: Codable, Equatable {
    /// From the display's left edge to the panel's, and from its top edge down to the panel's.
    var left: Double, down: Double
    var width: Double
    /// The chat's height, and what the bar was given beyond its content's; nil: never sized.
    var chatHeight: Double?
    var barExtra: Double?

    init(_ f: NSRect, on d: PanelDisplay, chatHeight: CGFloat?, barExtra: CGFloat) {
        left = f.minX - d.frame.minX; down = d.frame.maxY - f.maxY; width = f.width
        self.chatHeight = chatHeight.map(Double.init); self.barExtra = barExtra > 0 ? Double(barExtra) : nil
    }

    /// The panel here at a height, wholly inside the display's visible frame.
    func frame(on d: PanelDisplay, height: CGFloat) -> NSRect {
        PanelFrames.held(NSRect(x: d.frame.minX + left, y: d.frame.maxY - down - height, width: max(width, QuickChatRoot.minWidth), height: height), in: d.visible)
    }
}

/// The places kept, by display. Main thread only.
final class PanelFrames {
    struct Kept: Codable, Equatable {
        var places: [String: PanelPlace] = [:]
        /// The display the user last put the panel on.
        var last: String?
    }

    private(set) var kept: Kept
    private let save: (Kept) -> Void

    init(_ kept: Kept = Kept(), save: @escaping (Kept) -> Void) { self.kept = kept; self.save = save }

    /// The app's own, in its folder (Files.write writes nothing while only checking or drawing).
    static func stored() -> PanelFrames { PanelFrames(Files.read(Kept.self, Files.panel) ?? Kept()) { Files.write($0, Files.panel) } }

    func place(on d: PanelDisplay) -> PanelPlace? { kept.places[d.key] }

    /// The user put the panel there.
    func keep(_ p: PanelPlace, on d: PanelDisplay) {
        var k = kept
        k.places[d.key] = p; k.last = d.key
        guard k != kept else { return }
        kept = k
        save(k)
    }

    /// A frame no larger than the visible one and inside it, its top edge staying where it can.
    static func held(_ f: NSRect, in vis: NSRect) -> NSRect {
        var r = f
        r.size = NSSize(width: min(f.width, vis.width), height: min(f.height, vis.height))
        r.origin.y = f.maxY - r.height
        r.origin.x = min(max(r.minX, vis.minX), vis.maxX - r.width)
        r.origin.y = min(max(r.minY, vis.minY), vis.maxY - r.height)
        return r
    }
}
