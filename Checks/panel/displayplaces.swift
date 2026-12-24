// Where the panel stands on each display (Sources/PanelFrames.swift): a place is kept for each, by its UUID and size, comes back with the
// display, and is always inside its visible frame. The displays and the memory are made up here: nothing is read or written.
//   (called from Checks/panel/main.swift)

import AppKit
@testable import quick_ui

func panelFrameChecks() {
    guard let p = panel() else { check("frames: the panel is there", false); return }
    func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.5 }
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: x, y: y, width: w, height: h) }
    // the plain part
    let desk = PanelDisplay(uuid: "DESK", frame: rect(0, 0, 2560, 1440), visible: rect(0, 60, 2560, 1355))
    let laptop = PanelDisplay(uuid: "LAPTOP", frame: rect(-1512, 0, 1512, 982), visible: rect(-1512, 0, 1512, 944))
    let scaled = PanelDisplay(uuid: "DESK", frame: rect(0, 0, 1920, 1080), visible: rect(0, 60, 1920, 995))
    check("frames: a display is known by its UUID and its size", desk.key == "DESK@2560x1440" && scaled.key == "DESK@1920x1080" && laptop.key == "LAPTOP@1512x982")
    check("frames: every screen of this Mac has a key of its own, as macOS says it", { let k = NSScreen.screens.compactMap(PanelDisplay.init).map(\.key); return k.count == NSScreen.screens.count && Set(k).count == k.count }())
    check("frames: a frame is on the display that has most of it, or on none", PanelDisplay.holding(rect(-100, 500, 500, 400), of: [desk, laptop]) == desk
          && PanelDisplay.holding(rect(-450, 500, 500, 400), of: [desk, laptop]) == laptop && PanelDisplay.holding(rect(9000, 0, 10, 10), of: [desk, laptop]) == nil)
    let f = rect(1800, 500, 600, 700), place = PanelPlace(f, on: desk, chatHeight: 700, barExtra: 0)
    check("frames: a place comes back as it was", place.frame(on: desk, height: 700) == f)
    check("frames: …at another height with its top edge where it was", place.frame(on: desk, height: 200) == rect(1800, 1000, 600, 200))
    let moved = PanelDisplay(uuid: "DESK", frame: rect(1512, 200, 2560, 1440), visible: rect(1512, 260, 2560, 1355))
    check("frames: …on the same display elsewhere among the others, at the same spot of it", place.frame(on: moved, height: 700) == rect(3312, 700, 600, 700), "\(place.frame(on: moved, height: 700))")
    let onLaptop = place.frame(on: laptop, height: 1200)
    check("frames: a place that doesn't fit is held inside the visible frame, no larger than it", laptop.visible.contains(onLaptop) && near(onLaptop.height, 944) && near(onLaptop.maxX, laptop.visible.maxX), "\(onLaptop)")
    check("frames: a width under the panel's least is the least", PanelPlace(rect(0, 100, 10, 100), on: desk, chatHeight: nil, barExtra: 0).frame(on: desk, height: 100).width == QuickChatRoot.minWidth)
    var saved: [PanelFrames.Kept] = []
    let store = PanelFrames { saved.append($0) }
    store.keep(place, on: desk); store.keep(place, on: desk); store.keep(PanelPlace(rect(-1000, 100, 520, 300), on: laptop, chatHeight: nil, barExtra: 12), on: laptop)
    check("frames: each display has its own, the last one used is known, and the same place is written once", saved.count == 2 && store.place(on: desk) == place && store.place(on: scaled) == nil && store.kept.last == laptop.key
          && store.place(on: laptop)?.barExtra == 12)
    check("frames: they are read back as they were written", (try? JSONDecoder().decode(PanelFrames.Kept.self, from: JSONEncoder().encode(store.kept))) == store.kept)
    check("frames: a check's panel keeps none of its own, and nothing is written while only checking", chat.frames == nil && Files.readOnly && !Files.write(store.kept, Files.panel)
          && !FileManager.default.fileExists(atPath: Files.panel.path))

    // the panel itself, on two made-up displays of which the panel's stand-in screen is the one it is on
    let m = chat.model, screen0 = QCQuiet.screen, displays0 = chat.displays
    let a = PanelDisplay(uuid: "A", frame: screen0, visible: screen0)
    let far = NSRect(x: screen0.minX, y: screen0.minY - 3000, width: 1200, height: 800)
    let b = PanelDisplay(uuid: "B", frame: far, visible: far)
    chat.hide(); m.newChat(); m.field = ""
    chat.open(); spin(0.4); spinQuiet(p)
    chat.resize(to: .standard); spinQuiet(p)
    var writes = 0
    let kept = PanelFrames { _ in writes += 1 }
    chat.frames = kept
    chat.displays = { [a, b] }
    defer { chat.frames = nil; chat.displays = displays0; QCQuiet.screen = screen0; chat.hide(); m.newChat(); m.field = ""; spin(0.2) }
    chat.move(to: QCSpot(across: .left, down: .top)); spinQuiet(p)
    let atA = p.frame
    check("frames: a ⌃ digit's place is kept for the display the panel is on", kept.place(on: a) != nil && kept.kept.last == a.key && writes == 1 && near(atA.minX, screen0.minX) && near(atA.maxY, screen0.maxY), "\(atA)")
    // moved by hand on the other display
    QCQuiet.screen = far
    p.setFrame(NSRect(x: far.minX + 100, y: far.minY + 200, width: atA.width, height: atA.height), display: true); p.moveEnded(); spinQuiet(p)
    let atB = p.frame
    check("frames: a drag's end keeps the place on the other display, and leaves the first one's", kept.kept.last == b.key && kept.kept.places.count == 2 && kept.place(on: a).map { near($0.left, atA.minX - screen0.minX) && near($0.down, screen0.maxY - atA.maxY) && near($0.width, atA.width) } == true, "\(kept.kept.places.count)")
    // that display goes: macOS puts the panel somewhere on the one that is left
    chat.displays = { [a] }; QCQuiet.screen = screen0
    p.setFrame(NSRect(x: screen0.minX + 900, y: screen0.minY + 400, width: atB.width, height: atB.height), display: true)
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp); spinQuiet(p)
    check("frames: its display unplugged, the panel is where the user had it on the one that is left", near(p.frame.minX, atA.minX) && near(p.frame.maxY, atA.maxY), "\(p.frame) \(atA)")
    check("frames: …which is not taken for a place of the user's", kept.kept.last == b.key && kept.kept.places.count == 2)
    chat.displays = { [a, b] }; QCQuiet.screen = far
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp); spinQuiet(p)
    check("frames: plugged in again, the panel goes back to it", near(p.frame.minX, atB.minX) && near(p.frame.maxY, atB.maxY), "\(p.frame) \(atB)")
    // the display runs at a smaller size: no place is kept for that
    let small = NSRect(x: far.minX, y: far.minY, width: 640, height: 400)
    let smaller = PanelDisplay(uuid: "B", frame: small, visible: small)
    chat.displays = { [a, smaller] }; QCQuiet.screen = small
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp); spinQuiet(p)
    check("frames: a display at a smaller size holds the panel inside its visible frame", small.contains(p.frame), "\(p.frame) in \(small)")
    chat.displays = { [a, b] }; QCQuiet.screen = far
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp); spinQuiet(p)
    check("frames: …and at its own size again, the panel is where it was", near(p.frame.minX, atB.minX) && near(p.frame.maxY, atB.maxY), "\(p.frame) \(atB)")
    // the chat's height goes with the place
    m.turns = [oneTurn()]; spin(0.4); spinQuiet(p)
    chat.resize(to: .small); spinQuiet(p)
    check("frames: a size by the keys is kept too, the chat's height with it", kept.place(on: b)?.chatHeight == Double(p.frame.height) && near(p.frame.height, 440), "\(String(describing: kept.place(on: b))) \(p.frame)")
    let sized = p.frame
    // lost (on no display), and opened again: where it was put last
    chat.hide()
    p.setFrame(NSRect(x: 50_000, y: 50_000, width: 700, height: 700), display: false)
    chat.open(); spin(0.3); spinQuiet(p)
    check("frames: opened again from nowhere, the panel is where the user last put it, at that size", near(p.frame.minX, sized.minX) && near(p.frame.maxY, sized.maxY) && near(p.frame.width, sized.width) && near(p.frame.height, sized.height), "\(p.frame) \(sized)")
    // while the user moves it, a change of the displays changes nothing
    let n = writes
    p.isMoving = true
    chat.displays = { [a] }
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp); spin(0.1)
    check("frames: under the user's own drag nothing moves the panel or keeps a place", p.frame == sized && writes == n)
    p.isMoving = false

    // its display went, and macOS left the panel with the coordinates it had there: it is on no display at all
    func displaysNow(_ all: [PanelDisplay], on screen: NSRect) {
        chat.displays = { all }; QCQuiet.screen = screen
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp); spinQuiet(p)
    }
    func at(_ f: NSRect, _ g: NSRect) -> Bool { near(p.frame.minX, f.minX) && near(p.frame.maxY, g.maxY) }
    check("frames: (set-up) the panel is on the second display", PanelDisplay.holding(p.frame, of: [a, b]) == b && PanelDisplay.holding(p.frame, of: [a]) == nil)
    displaysNow([a], on: screen0)
    check("frames: unplugged under the panel, with a place kept on the one that is left, the panel goes there", at(atA, atA) && kept.kept.last == b.key, "\(p.frame) \(atA)")
    displaysNow([a, b], on: far)
    check("frames: …and back with the display", at(sized, sized), "\(p.frame) \(sized)")
    chat.hide(); spin(0.1)
    displaysNow([a], on: screen0)
    check("frames: a hidden panel goes to the place kept there too", !p.isVisible && at(atA, atA), "\(p.frame) \(atA)")
    chat.open(); spin(0.3); spinQuiet(p)
    check("frames: …and opens on it", at(atA, atA), "\(p.frame) \(atA)")
    displaysNow([a, b], on: far)
    // no place kept on the one that is left
    let onlyB = PanelFrames(PanelFrames.Kept(places: kept.kept.places.filter { $0.key == b.key }, last: b.key)) { _ in }
    chat.frames = onlyB
    displaysNow([a], on: screen0)
    check("frames: no place kept there, a panel on show is held inside the visible frame", screen0.contains(p.frame) && onlyB.kept.places.count == 1, "\(p.frame)")
    displaysNow([a, b], on: far)
    check("frames: …and goes back with the display", at(sized, sized), "\(p.frame) \(sized)")
    chat.hide(); spin(0.1)
    let hidden = p.frame
    displaysNow([a], on: screen0)
    check("frames: …a hidden one isn't pushed to an edge", p.frame == hidden, "\(p.frame) \(hidden)")
    chat.open(); spin(0.3); spinQuiet(p)
    let fresh = QCGeometry.origin(for: QCSpot(across: .centre, down: .bottom), size: p.frame.size, in: screen0)
    check("frames: …and opens where a first one does", near(p.frame.minX, fresh.x) && near(p.frame.minY, fresh.y), "\(p.frame) \(fresh)")
    displaysNow([a, b], on: far)
    // the display runs at a size that the panel's place lies outside of
    chat.move(to: QCSpot(across: .right, down: .top)); spinQuiet(p)
    let corner = p.frame, tiny = NSRect(x: far.minX, y: far.minY, width: 500, height: 300)
    let least = PanelDisplay(uuid: "B", frame: tiny, visible: tiny)
    check("frames: (set-up) the smaller display ends before the panel", PanelDisplay.holding(corner, of: [a, least]) == nil, "\(corner) \(tiny)")
    displaysNow([a, least], on: tiny)
    check("frames: a display shrunk past the panel holds it inside its visible frame", tiny.contains(p.frame), "\(p.frame) in \(tiny)")
    displaysNow([a, b], on: far)
    check("frames: …at its own size again, the panel is where it was", at(corner, corner) && near(p.frame.height, corner.height), "\(p.frame) \(corner)")
    chat.hide(); spin(0.1)
    let hiddenCorner = p.frame
    displaysNow([a, least], on: tiny)
    check("frames: …hidden, it stays as it was", p.frame == hiddenCorner, "\(p.frame) \(hiddenCorner)")
    chat.open(); spin(0.3); spinQuiet(p)
    check("frames: …and opens inside the smaller one", tiny.contains(p.frame) && near(p.frame.midX, tiny.midX), "\(p.frame) in \(tiny)")
    displaysNow([a, b], on: far)

    // the bar's own room, given by hand on one display alone, comes and goes with the display (the Waiting list is closed)
    m.newChat(); m.field = ""; spin(0.3); spinQuiet(p)
    let bar = p.contentView?.intrinsicContentSize.height ?? 0          // (without what earlier checks gave it beyond that)
    let two = PanelFrames { _ in }
    two.keep(PanelPlace(NSRect(x: screen0.minX + 300, y: screen0.minY + 500, width: p.frame.width, height: bar), on: a, chatHeight: nil, barExtra: 0), on: a)
    let roomy = NSRect(x: far.minX + 50, y: far.minY + 300, width: p.frame.width, height: bar + 60)
    two.keep(PanelPlace(roomy, on: b, chatHeight: nil, barExtra: 60), on: b)
    chat.frames = two
    displaysNow([a], on: screen0)
    check("frames: a bar as tall as its content on one display", !m.isWindow && !m.waitingListOpen && near(p.frame.height, bar) && near(p.frame.maxY, screen0.minY + 500 + bar), "\(p.frame) \(bar)")
    displaysNow([a, b], on: far)
    check("frames: …has the room it was given on the other at once", near(p.frame.height, bar + 60) && at(roomy, roomy), "\(p.frame) \(roomy)")
    displaysNow([a], on: screen0)
    check("frames: …and gives it back on the first, its top edge at its place there", near(p.frame.height, bar) && near(p.frame.maxY, screen0.minY + 500 + bar) && near(p.frame.minX, screen0.minX + 300), "\(p.frame) \(bar)")
    p.setFrame(sized, display: false)          // (off the stand-in screen, as the checks after these found it: they open it anew)
}
