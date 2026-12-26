// The quick chat panel's checks, without a mouse (this Mac can't post pointer events): the panel is a titled, resizable
// window with an invisible title bar, so its resize zones, cursors and live resize are the window server's; what can be
// proved here is everything AppKit decides in the app: the style mask and title bar, that the content fills the frame and
// the title bar's area belongs to it (AppKit's own hit test from the window's frame view), first-click acceptance, the
// least and most sizes, that nothing can start a move, and that QuickChat.fit stays out of a move or a live resize (the
// live resize is reached the way AppKit reaches it: its "will start" / "did end" notifications). The real panel is opened
// (read-only: nothing is written under the user's folders) and moved far from the screen's middle.
//   Checks/panel.sh
//   Checks/panel.sh --shard k/N        a share of it (Checks/panel/parts.swift): the opening, up to the cursor's checks, is in every
//                                      share, for it makes the panel the rest works on; `part("…")` says whose turn each block is

import AddressPrivacy
import AppKit
import ClaudeAuth
import Carbon.HIToolbox
import MenuRows
import PDFKit
import ProfileCore
import Runs
import SwiftUI
import cl_speech
import cl_ui
@testable import quick_ui
import Network
import WebKit

CheckHome.require(app: CheckHomeApp.folders)          // the throwaway home (Checks/panel.sh), before anything of the app
Files.readOnly = true
setvbuf(stdout, nil, _IOLBF, 0)          // a FAIL line is on the log the moment it is printed, also when a later check traps
/// This process's share of the suite (all of it without QC_SHARD), and the parts it has come to, each with when it began.
guard let shard = CheckShard(ProcessInfo.processInfo.environment["QC_SHARD"], of: panelParts) else {
    print("FAIL QC_SHARD is k/N, a share of the suite's \(panelParts.count) parts, with 1 ≤ k ≤ N ≤ \(panelParts.count)")
    exit(2)
}
if !shard.isWhole { print("shard \(shard.k)/\(shard.n): the opening, then \(shard.mine.joined(separator: ", "))") }
var reached: [(name: String, began: Date)] = [("opening", Date())]
let app = NSApplication.shared
CheckQuiet.start()          // nothing on any screen, never the keyboard, never active (Checks/quiet.swift)
/// The user's clipboard: no check reads or writes it (each uses a pasteboard of its own), and the last check says so.
let clipboardAtStart = NSPasteboard.general.changeCount
let chat = QuickChat.shared
chat.start()
// Nothing of this Mac's own is read. The store holds one sample profile on a sample Claude Code folder, signed in, with
// a week reported (readOnly keeps the store in memory; the folder is under build/): every open() finds the profile, as on
// a Mac with one. Without one (a CI runner has no profiles.json) open() drops the chat's target, no message can be sent,
// and the header's meters are never drawn. And the field's input source is none (never the keyboard layout or the input
// method in use here).
let sampleAccount = "00000000-0000-4000-8000-0000000000a1"
let sampleFolder = ProcessInfo.processInfo.environment["QC_SAMPLE_DIR"] ?? NSTemporaryDirectory() + "cl_quick-panel-checks-sample"
try? FileManager.default.createDirectory(atPath: sampleFolder, withIntermediateDirectories: true)
try? Data(#"{"oauthAccount":{"accountUuid":"\#(sampleAccount)","emailAddress":"ultra-1@example.com","planDisplayName":"max"}}"#.utf8)
    .write(to: URL(fileURLWithPath: sampleFolder + "/.claude.json"))
ProfileStore.shared.save([Profile(id: "main", name: "Main", folder: sampleFolder)])
var sampleLevel = QuickChatLevel()
sampleLevel.week = 12; sampleLevel.weekResets = Date().addingTimeInterval(4 * 86400)
sampleLevel.fiveHour = 44; sampleLevel.fiveHourResets = Date().addingTimeInterval(3600); sampleLevel.at = Date()
ProfileStore.shared.record("main", account: SignedInAccount(accountID: sampleAccount, email: "ultra-1@example.com", origin: .record), sampleLevel)
QCDictation.inputSource = { _ in nil }
// no real `claude`: opening the panel would start one on the user's own profile (QuickChatModel.warm) and ask its usage
chat.model.resolveClaude = { $0(nil) }

var failed = 0, passed = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    CheckQuiet.region(name)
    if ok { passed += 1 } else { failed += 1; print("FAIL \(name) \(detail())") }
}
func spin(_ s: TimeInterval = 0.4) { RunLoop.current.run(until: Date().addingTimeInterval(s)); CheckQuiet.verify("after a spin") }
/// The app's support folder as a listing (the checks' `ls`: "path size modified" lines) without its `waiting/` folder: its
/// own line (its modified time moves while the installed app runs) and its subtree. The installed cl_quick shares this folder
/// and keeps writing there while a suite runs (its waiting log, the session files it consumes, its backups); the suite never
/// writes there, so only what is outside it is looked at, to the byte and the second: a picture, an attachment copy or any file
/// or folder anywhere else in the support folder still fails the check.
func supportListing(_ listing: [String]) -> [String] {
    let waiting = Files.folder.path + "/waiting"
    return listing.filter { !$0.hasPrefix(waiting + "/") && !$0.hasPrefix(waiting + " ") }
}
/// What differs between two listings of the support folder, by name only (never sizes, times or contents): "+" appeared, "-" gone.
func supportDiff(_ before: [String], _ after: [String]) -> String {
    func names(_ l: [String]) -> Set<String> {
        Set(l.map { $0.split(separator: " ", omittingEmptySubsequences: false).dropLast(2).joined(separator: " ").replacingOccurrences(of: Files.folder.path, with: "~support") })
    }
    let (b, a) = (names(before), names(after))
    let changed = before.filter { !after.contains($0) }.map { $0.split(separator: " ", omittingEmptySubsequences: false).dropLast(2).joined(separator: " ").replacingOccurrences(of: Files.folder.path, with: "~support") }
    return "+\(a.subtracting(b).sorted()) -\(b.subtracting(a).sorted()) rewritten or touched: \(Set(changed).intersection(a).sorted())"
}
/// Pumps the run loop until `done()` holds, for `ceiling` s at most: a slow runner (a CI virtual Mac, a Mac under load) gets the
/// time its deferred layout passes need, and a condition that never comes ends at the ceiling, where the check that follows
/// fails with its own detail. Returns whether `done()` held.
@discardableResult
func spinUntil(_ ceiling: TimeInterval = 20, _ done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(ceiling)
    while !done(), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    CheckQuiet.verify("after a spin")
    return done()
}
/// spinUntil where the checks that follow could pass without the thing waited for ("nothing was sent", "it stays off"):
/// a wait that runs out fails here, with the name of what didn't come.
func spinFor(_ what: String, _ ceiling: TimeInterval = 10, _ done: () -> Bool) {
    if !spinUntil(ceiling, done) { check("waited \(Int(ceiling)) s for \(what): it didn't come", false) }
}
/// The main queue's next turn: what was queued on it before this has run (a controller's look, a refresh, a start).
func nextTurn(_ what: String) {
    var turned = false
    DispatchQueue.main.async { turned = true }
    spinFor(what) { turned }
}
/// `change` adds text to the chat: waits for it to be laid out, then for the scroll controller's look at it (SwiftUI tells
/// the controller in the update that lays the text out, and it looks on the main queue's next turn). On a slow machine that
/// update comes after any fixed wait.
func streamed(_ sc: QCChatScroll, _ change: () -> Void) {
    let laid = sc.maxOffset()
    change()
    spinFor("the streamed text to be laid out") { sc.maxOffset() > laid }
    nextTurn("the scroll controller's look at it")
}
/// Pumps the run loop until `window` has made `turns` turns in a row without a resize or a changed frame (its deferred layout
/// passes and fit() tries are over), for `ceiling` s at most. Counted in turns, not in seconds: a pass waiting in the main
/// queue runs in the first turn that comes, however slow the machine. A window that never settles (a frame set and taken back
/// on every turn) ends at the ceiling, and the check that follows counts what it counts. Returns whether it settled.
@discardableResult
func spinQuiet(_ window: NSWindow, turns: Int = 15, ceiling: TimeInterval = 20) -> Bool {
    var resizes = 0
    let watch = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: nil) { _ in resizes += 1 }
    defer { NotificationCenter.default.removeObserver(watch) }
    let end = Date().addingTimeInterval(ceiling)
    var quiet = 0, seen = resizes, frame = window.frame
    while quiet < turns, Date() < end {
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        if resizes == seen && window.frame == frame { quiet += 1 } else { quiet = 0; seen = resizes; frame = window.frame }
    }
    CheckQuiet.verify("after a spin")
    return quiet >= turns
}
/// A sample Claude Code folder signed in to a sample account: a chat's `claude` reports (and goes on) only while the folder
/// is on the account it is (AccountBook.processOn, the kit's ProcessTrail), so a chat on the stand-in needs its folder
/// signed in like a real one.
func signedInFolder(_ folder: URL, uuid: String, email: String) {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? Data(#"{"oauthAccount":{"accountUuid":"\#(uuid)","emailAddress":"\#(email)"}}"#.utf8).write(to: folder.appendingPathComponent(".claude.json"))
}
func panel() -> QuickChatPanel? { NSApp.windows.compactMap { $0 as? QuickChatPanel }.first }
func note(_ name: String) -> Notification { Notification(name: Notification.Name(name)) }
/// The middle of the header's empty gap, between the meters and the buttons as drawn; without meters (no numbers yet),
/// between the window's 10 pt line and the buttons. Nil (and a failed check) when the header isn't drawn or has no gap.
func headerGapX(_ W: CGFloat) -> CGFloat? {
    let mk = QCStepTargets.shared.marks
    guard let b = mk["header-buttons"] else { check("header: its buttons are drawn, to find its gap", false); return nil }
    let left = chat.model.level != nil ? mk["header-meters"]?.maxX : QCSpace.gap
    guard let l = left, b.minX - l > 16 else { check("header: an empty gap between its meters and buttons", false, "\(String(describing: left)) \(b)"); return nil }
    return (l + b.minX) / 2
}
func oneTurn() -> QuickChatTurn { var t = QuickChatTurn(question: "q", answer: "a", model: "Haiku 5.5"); t.phase = .done; return t }

// ── "Try again as A" ────────────────────────────────────────────────────────────────────────────────
// On a switch that ended, pressed in the chat and in Settings: each key, as wired, begins the ended switch's goal once (pressed
// twice: one waiting entry, one claude looked for, one sign-in opened) and nothing when no switch ended. First in the suite, on
// purpose: as the suite's last part it passed here but failed on GitHub's macOS runner (a switch begun never ended: no note,
// no alert; the cause there wasn't found), while the same sign-in stand-ins in Checks/signin.sh pass there, in a process that
// has done nothing else. A failed check says where the switch stood (state()). The sign-in is a stand-in: no Terminal opens (its tool says it did, and nothing runs), Terminal's
// preferences are never read (a stand-in with nothing in it), the locks and files are under build/, and a switch ends by its own
// timeout (0.6 s).
if shard.runs("window") {
    let sw = AccountSwitcher.shared
    let savedFind = sw.findClaude, savedMake = sw.makeSignIn, savedTell = AccountSwitcher.tell, savedTarget = chat.model.target
    let stub = ProcessInfo.processInfo.environment["QC_STUB_PATH"] ?? "/nonexistent/claude"
    let signWork = URL(fileURLWithPath: sampleFolder + "-signin")
    try? FileManager.default.createDirectory(at: signWork, withIntermediateDirectories: true)
    let lock = NSLock()
    var finds = 0, makes = 0, opens = 0, told: [String] = []
    sw.findClaude = { lock.lock(); finds += 1; lock.unlock(); return stub }
    sw.makeSignIn = { folder, wanted, claude in
        lock.lock(); makes += 1; lock.unlock()
        var t = AuthTools.system
        t.mayLaunch = { _, f in f.isReady }
        t.openTerminal = { _ in lock.lock(); opens += 1; lock.unlock(); return true }       // on the sign-in's own queue
        return ClaudeSignIn(folder: AuthFolder(path: folder, isDefault: false), wanted: wanted, timeout: 0.6, tools: t, claude: claude,
                            confirm: { _ in nil }, work: signWork.appendingPathComponent("work"), title: "Sample app", startGrace: 600,
                            terminalProfiles: TerminalProfiles(read: { nil }, write: { _ in }), lateSweep: 0,
                            locks: signWork.appendingPathComponent("locks"), poll: 0.2)
    }
    AccountSwitcher.tell = { told.append($0) }
    let profile = ProfileStore.shared.profile("main")!
    chat.model.target = QuickChatTarget(profile)
    /// Where a switch stands, for a failed check's detail: what was looked for, made and opened, whether a sign-in is active.
    func state() -> String {
        lock.lock(); defer { lock.unlock() }
        return "finds \(finds) makes \(makes) opens \(opens) active \(sw.active != nil) waiting \(sw.waiting.count) ended \(sw.ended.count) told \(told)"
    }
    func settled() { spinUntil(30) { sw.active == nil && sw.waiting[profile.id] == nil }; spin(0.3) }
    func endedNote(_ why: String) {
        sw.drop(profile.id); settled()
        sw.begin(profile, key: AccountKey(account: "00000000-0000-4000-8000-0000000000b2"), email: "kim@example.com", origin: .chat)
        check("retry keys (\(why)): a switch is begun and ends on its timeout, leaving its note",
              spinUntil(30) { sw.ended[profile.id] != nil } && sw.waiting[profile.id] == nil, state())
        settled()
    }
    func press(_ who: String, origin: SwitchGoal.Origin, _ key: () -> Void) {
        endedNote(who)
        let f0 = finds, m0 = makes, o0 = opens
        key()
        let first = sw.waiting[profile.id]
        key()                                              // pressed again while it waits
        check("retry keys (\(who)): once pressed: the same switch waits, one entry, its note taken", first != nil && sw.waiting[profile.id] == first
              && sw.waiting.count == 1 && sw.ended[profile.id] == nil, "\(String(describing: first)) \(sw.waiting)")
        check("retry keys (\(who)): …begun from the ended switch's goal, for this key's own origin", first.map {
            $0.wantedEmail == "kim@example.com" && $0.wantedKey == AccountKey(account: "00000000-0000-4000-8000-0000000000b2") && $0.origin == origin } == true, "\(String(describing: first))")
        // the open comes from the sign-in's own queue: wait for it, then a moment more to see that no second one follows
        spinUntil(30) { lock.lock(); defer { lock.unlock() }; return opens > o0 }; spin(0.4)
        lock.lock(); let (f, m, o) = (finds - f0, makes - m0, opens - o0); lock.unlock()
        check("retry keys (\(who)): …one claude looked for, one sign-in made and opened, not two", f == 1 && m == 1 && o == 1, "\(f) \(m) \(o) \(state())")
        settled()
        // nothing ended (the note was taken, or dismissed): the key does nothing
        sw.drop(profile.id); settled()
        let f1 = finds, m1 = makes
        key(); spin(0.6)
        check("retry keys (\(who)): with no ended switch, nothing begins", sw.waiting[profile.id] == nil && finds == f1 && makes == m1 && told.isEmpty, "\(sw.waiting) \(told)")
    }
    press("the chat", origin: .chat) { chat.model.signInAgain() }
    press("Settings", origin: .settings) {
        // the page hands its key the goal of the note it draws; with no note, a goal of nobody
        let goal = sw.ended[profile.id]?.goal ?? SwitchGoal(profileID: profile.id, profileName: profile.name, folder: profile.path,
                                                            wantedKey: nil, wantedEmail: "nobody@example.com", fromKey: nil, fromEmail: nil, origin: .settings)
        ProfilePage(state: SettingsState(), store: ProfileStore.shared, profile: profile).actions.retry(goal)
    }
    sw.drop(profile.id); settled()
    sw.findClaude = savedFind; sw.makeSignIn = savedMake; AccountSwitcher.tell = savedTell; chat.model.target = savedTarget
}

chat.open()
spin(0.8)
guard let p = panel() else { print("FAIL no panel"); exit(1) }

// ── the bar ───────────────────────────────────────────────────────────────────────────────────────
let bar = p.frame.size
check("the bar opens at the card's width and its content's height", bar.width == QuickChatRoot.width + 2 * QuickChatRoot.margin, "\(bar)")
check("idle: not moving, not resizing", p.isIdle)
check("resizeIncrements are the plain default", p.resizeIncrements == NSSize(width: 1, height: 1), "\(p.resizeIncrements)")

// ── the window: titled and resizable (the window server's resize zones), with nothing of a title bar showing ─────────
guard let cv = p.contentView as? QuickChatHostingView else { print("FAIL the content view is not the hosting view"); exit(1) }
func windowShape(_ label: String) {
    let m = p.styleMask
    check("\(label): style mask is titled, resizable, full-size content, non-activating, and nothing else",
          m == QuickChatPanel.style && m.contains(.titled) && m.contains(.resizable) && m.contains(.fullSizeContentView)
          && m.contains(.nonactivatingPanel) && !m.contains(.closable) && !m.contains(.miniaturizable), "\(m.rawValue)")
    check("\(label): the title bar is transparent and its title hidden", p.titlebarAppearsTransparent && p.titleVisibility == .hidden)
    check("\(label): no window buttons show", [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
          .allSatisfy { p.standardWindowButton($0).map { $0.isHidden } ?? true })
    check("\(label): the content fills the whole frame (under the title bar too)", cv.frame.size == p.frame.size && cv.frame.origin == .zero,
          "\(cv.frame) in \(p.frame)")
    check("\(label): the card fills the frame (no transparent rim: the resize zones are on its visible edges)", QuickChatRoot.margin == 0)
    check("\(label): clear, non-opaque, with a shadow", !p.isOpaque && p.backgroundColor.alphaComponent == 0 && p.hasShadow)
    // the window is clear around the card's rounded corners, so the card itself must be opaque: nothing of the windows
    // behind may show through it (a 97% fill let a page's text through, around the usage indicator)
    check("\(label): the card's fills are opaque", NSColor(QCBar.fill).alphaComponent == 1 && NSColor(QCWindow.fill).alphaComponent == 1)
    if let rep = cv.bitmapImageRepForCachingDisplay(in: cv.bounds) {
        cv.cacheDisplay(in: cv.bounds, to: rep)
        let at: [(Double, Double)] = [(0.5, 0.5), (0.06, 0.5), (0.94, 0.5), (0.5, 0.2), (0.5, 0.8), (0.8, 0.75)]
        let alphas = at.map { rep.colorAt(x: Int(Double(rep.pixelsWide) * $0.0), y: Int(Double(rep.pixelsHigh) * $0.1))?.alphaComponent ?? 0 }
        check("\(label): drawn, the card is opaque inside (alpha 1)", alphas.allSatisfy { $0 >= 0.999 }, "\(alphas)")
    } else { check("\(label): the card can be drawn to check it", false) }
    check("\(label): takes the mouse (not ignoresMouseEvents)", !p.ignoresMouseEvents)
    check("\(label): floating, on every Space and over full-screen apps", p.level == .floating
          && p.collectionBehavior.contains(.canJoinAllSpaces) && p.collectionBehavior.contains(.fullScreenAuxiliary))
    check("\(label): becomes key on a click without activating cl_quick", p.canBecomeKey && !p.becomesKeyOnlyIfNeeded && !p.canBecomeMain)
    check("\(label): the first click on a non-key panel goes through (acceptsFirstMouse)", cv.acceptsFirstMouse(for: nil))
    check("\(label): the SwiftUI content's safe area ignores the title bar", { if #available(macOS 13.3, *) { return cv.safeAreaRegions.isEmpty }; return true }())
    // AppKit's own hit test, from the window's frame view (the theme frame, where the title bar lives) as NSWindow.sendEvent
    // does it. The theme frame keeps the points of its resize region inside the window for itself (a thin band along
    // every edge, larger at the corners: a press there is a resize, handled by AppKit, never by the content); everything
    // else, the title bar's top 28 pt included, is the content's, so the header keeps its clicks and no title bar view
    // takes one. (The part of the resize zones outside the frame is the window server's and can't be hit-tested here.)
    guard let frameView = cv.superview else { check("\(label): a frame view", false); return }
    let W = p.frame.width, H = p.frame.height
    func hit(_ x: CGFloat, _ y: CGFloat) -> NSView? { frameView.hitTest(frameView.convert(NSPoint(x: x, y: y), from: nil)) }
    func isResizeZone(_ v: NSView?) -> Bool { v === frameView }
    func isContent(_ v: NSView?) -> Bool { v.map { $0.isDescendant(of: cv) } ?? false }
    check("\(label): the frame view is AppKit's titled frame (NSThemeFrame)", "\(type(of: frameView))".contains("Theme"), "\(type(of: frameView))")
    // the edges, 1 pt inside, at their middles and along them: AppKit's resize region
    var edgeMiss: [String] = []
    for t in stride(from: 0.25, through: 0.75, by: 0.125) as StrideThrough<CGFloat> {
        for (n, x, y) in [("left", 1, H * t), ("right", W - 1, H * t), ("bottom", W * t, 1), ("top", W * t, H - 1)] as [(String, CGFloat, CGFloat)]
        where !isResizeZone(hit(x, y)) { edgeMiss.append("\(n) \(x),\(y) → \(hit(x, y).map { "\(type(of: $0))" } ?? "nil")") }
    }
    check("\(label): every edge, 1 pt inside, is AppKit's resize region", edgeMiss.isEmpty, "\(edgeMiss)")
    let corners: [(String, CGFloat, CGFloat)] = [("bottom-left", 2, 2), ("bottom-right", W - 2, 2), ("top-left", 2, H - 2), ("top-right", W - 2, H - 2),
                                                 ("bottom-left along", 8, 2), ("top-right along", W - 2, H - 8)]
    let cornerMiss = corners.filter { !isResizeZone(hit($0.1, $0.2)) }.map(\.0)
    check("\(label): all four corners are AppKit's resize region", cornerMiss.isEmpty, "\(cornerMiss)")
    // inside the band (from 4 pt in, away from the corners' 20 pt): the content, the title bar's area included
    var stolen: [String] = []
    var x: CGFloat = 20
    while x < W - 20 {
        for d in [4, 6, 8, 14, 20, 27, 34] as [CGFloat] where d < H / 2 {
            for y in [H - d, d] where !isContent(hit(x, y)) { stolen.append("\(x),\(y) → \(hit(x, y).map { "\(type(of: $0))" } ?? "nil")") }
        }
        x += 7
    }
    var y: CGFloat = 20
    while y < H - 20 {
        for x in [4, 8, W - 8, W - 4] as [CGFloat] where !isContent(hit(x, y)) { stolen.append("\(x),\(y) → \(hit(x, y).map { "\(type(of: $0))" } ?? "nil")") }
        y += 7
    }
    check("\(label): from 4 pt in, everything is the content's, the title bar's top 28 pt included (no title bar view takes a click)",
          stolen.isEmpty, "\(stolen.count): \(stolen.prefix(8))")
    // the resize region is a band, not a strip of the card: the middle of every side, 4 pt in, is the content's
    check("\(label): the resize band is under 4 pt deep at the sides' middles",
          isContent(hit(4, H / 2)) && isContent(hit(W - 4, H / 2)) && isContent(hit(W / 2, 4)) && isContent(hit(W / 2, H - 4)))
    // the content's own cursor views work while the panel isn't key: their tracking areas are active always with cursor updates
    var cursorAreas = 0, badAreas = 0
    func walk(_ v: NSView) {
        if v is QCCursorView || v is QCDragView {
            for t in v.trackingAreas { cursorAreas += 1; if !t.options.contains(.activeAlways) { badAreas += 1 } }
        }
        v.subviews.forEach(walk)
    }
    walk(cv)
    check("\(label): the content's tracking areas are active always (\(cursorAreas))", badAreas == 0, "\(badAreas)")
}
// (Off every screen, where the checks keep the panel, AppKit gives no top or bottom resize region to a window at its least
// height, as it can't tell how far it could grow; on a screen it does. So the bar's shape and edges are checked 20 pt above
// its least height, and the bar is put back before its sizes are.)
let barLeast = p.frame
func userSizes(_ f: NSRect) {         // as the user's live resize (so fit() keeps it)
    NotificationCenter.default.post(name: NSWindow.willStartLiveResizeNotification, object: p)
    p.setFrame(f, display: true)
    NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: p)
}
userSizes(NSRect(x: barLeast.minX, y: barLeast.minY - 20, width: barLeast.width, height: barLeast.height + 20))
spin(0.3)
windowShape("bar")
check("the panel is not movable by its background (the window server starts no move of its own)", !p.isMovableByWindowBackground)

// ── moving: only from the card's empty areas, never from the resize region or anything interactive ────────────────
// Where a press would start a move is found as NSWindow.sendEvent finds the view for it (QCDragView.hit: from the frame
// view, so its resize region comes first); a move itself is the window server's (performDrag), scripted here through
// QCDragView.drag as setFrameOrigin steps, which is all a move does to the window.
func press(_ d: QCDragView, at inWindow: NSPoint) {
    let e = NSEvent.mouseEvent(with: .leftMouseDown, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: p.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    d.mouseDown(with: e)
}
/// The controls (QCControlMarkView: buttons, pickers, the profile's name, the address's click zone) and the field (its
/// text view), with their frames in window points. (SwiftUI builds no accessibility tree without a client, so the
/// controls carry an inert marker of their frames instead.)
func interactive() -> [(String, NSRect)] {
    var out: [(String, NSRect)] = []
    func walk(_ v: NSView) {
        let r = v.convert(v.bounds, to: nil)
        if v is QCControlMarkView, r.width > 0, r.height > 0 { out.append(("control \(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height))", r)) }
        if v is NSTextView, v.visibleRect.width > 0 { out.append(("field", v.convert(v.visibleRect, to: nil))) }
        v.subviews.forEach(walk)
    }
    walk(cv)
    return out
}
func movesFromEmptyOnly(_ label: String) {
    // First let the panel settle: a fit() try still waiting (the content's height measured a moment late, as on a slow CI
    // runner) would otherwise come in at the end of the move, where QCDragView retries a skipped fit() on purpose, and
    // read as a move that changed the size (160 → 155 pt). The size rule below is unchanged.
    spinQuiet(p)
    check("\(label): moving is on (QCDragView.movesWindow)", QCDragView.movesWindow)
    check("\(label): the panel is movable (performDrag needs it), never by its background", p.isMovable && !p.isMovableByWindowBackground)
    // the transparent title bar is no drag region of its own: the hosting view covers it and says no, and so does every
    // drag surface (they move the window themselves, from their own mouseDown)
    var movers: [String] = []
    func walk(_ v: NSView) {
        if v is QCDragView && v.mouseDownCanMoveWindow { movers.append("\(type(of: v))") }
        v.subviews.forEach(walk)
    }
    walk(cv)
    check("\(label): the hosting view covers the title bar and says no to a window-server move; no drag surface says yes",
          !cv.mouseDownCanMoveWindow && cv.frame.maxY >= p.frame.height && movers.isEmpty, "\(movers)")
    let W = p.frame.width, H = p.frame.height
    // the resize region first: a press 1 pt inside any edge or on a corner is the frame's (a resize), never a move
    var zoneMoves: [String] = []
    for t in stride(from: 0.1, through: 0.9, by: 0.1) as StrideThrough<CGFloat> {
        for pt in [NSPoint(x: 1, y: H * t), NSPoint(x: W - 1, y: H * t), NSPoint(x: W * t, y: 1), NSPoint(x: W * t, y: H - 1)] {
            if QCDragView.surface(at: pt, in: p) != nil || QCDragView.hit(at: pt, in: p) != nil { zoneMoves.append("\(pt)") }
        }
    }
    for pt in [NSPoint(x: 2, y: 2), NSPoint(x: W - 2, y: 2), NSPoint(x: 2, y: H - 2), NSPoint(x: W - 2, y: H - 2)]
    where QCDragView.surface(at: pt, in: p) != nil || QCDragView.hit(at: pt, in: p) != nil { zoneMoves.append("\(pt)") }
    check("\(label): every edge 1 pt in and every corner resizes (the frame's), none starts a move", zoneMoves.isEmpty, "\(zoneMoves)")
    // the card's empty areas move it: the bar's padding, or the chat's header row and empty chat
    var empty: [(String, NSPoint)] = [("top padding", NSPoint(x: W / 2, y: H - 6)), ("left padding", NSPoint(x: 6, y: H / 2))]
    if chat.model.isWindow {
        // the header's empty space under the hidden title bar: the gap between the meters and the buttons, at the title
        // bar's heights (4 to 28 pt from the top)
        let gx = headerGapX(W) ?? 0          // (none found: a failed check already, and x 0 is no surface)
        for d in [4, 10, 16, 22, 28] as [CGFloat] { empty.append(("header gap \(Int(d)) pt from the top", NSPoint(x: gx, y: H - d))) }
        empty.append(("empty chat", NSPoint(x: W / 2, y: H / 2)))
    }
    let notSurfaces = empty.filter { QCDragView.surface(at: $0.1, in: p) == nil }
        .map { "\($0.0) \($0.1) → \(QCDragView.hit(at: $0.1, in: p).map { "\(type(of: $0))" } ?? "frame")" }
    check("\(label): the card's empty areas start a move (\(empty.count) points)", notSurfaces.isEmpty, "\(notSurfaces)")
    // nothing interactive does: every point of every control (its clear padding and the gaps between its glyphs included)
    // and of the field, on a 2 pt grid 1 pt inside their frames
    let items = interactive()
    var moving: [String] = [], probed = 0
    for (name, r) in items {
        let inner = r.insetBy(dx: 1, dy: 1).intersection(NSRect(x: 4, y: 4, width: W - 8, height: H - 8))
        guard !inner.isNull, inner.width > 0, inner.height > 0 else { continue }
        var bad = 0
        for x in stride(from: inner.minX, through: inner.maxX, by: 2) {
            for y in stride(from: inner.minY, through: inner.maxY, by: 2) {
                probed += 1
                if QCDragView.surface(at: NSPoint(x: x, y: y), in: p) != nil { bad += 1 }
            }
        }
        if bad > 0 { moving.append("\(name): \(bad) points") }
    }
    let controls = items.filter { $0.0 != "field" }.count, fields = items.count - controls
    // the bar: three pickers and Send; the chat adds the profile's name, the address, New chat, Hide and an answer's Copy
    check("\(label): the controls and the field are found (\(controls) controls, \(fields) field)",
          fields >= 1 && controls >= (chat.model.isWindow ? 8 : 4), "\(items.map(\.0))")
    check("\(label): no point of a control or the field starts a move (\(probed) points)", moving.isEmpty, "\(moving)")
    // a scripted move from an empty area: the origin follows, the size never changes, fit() stays out, idle after
    guard let from = empty.first, let d = QCDragView.surface(at: from.1, in: p) else { return }
    let start = p.frame
    var during = true, fitOut = true
    QCDragView.drag = { w, _ in
        during = during && !(w as! QuickChatPanel).isIdle
        for i in 1...40 {
            w.setFrameOrigin(NSPoint(x: start.minX + CGFloat(i) * 3, y: start.minY - CGFloat(i) * 2))
            if i == 20 { let f = w.frame; chat.fit(); fitOut = fitOut && w.frame == f }
        }
    }
    press(d, at: from.1)
    QCDragView.drag = { w, e in w.performDrag(with: e) }
    check("\(label): the panel is moving during a move (fit() stays out)", during && fitOut)
    check("\(label): a move from an empty area moves the window and keeps its size",
          p.frame.size == start.size && abs(p.frame.minX - (start.minX + 120)) < 0.5 && abs(p.frame.minY - (start.minY - 80)) < 0.5, "\(p.frame) from \(start)")
    check("\(label): idle after the move", p.isIdle)
    p.setFrameOrigin(start.origin)
}
movesFromEmptyOnly("bar")
userSizes(NSRect(x: p.frame.minX, y: p.frame.maxY - bar.height, width: bar.width, height: bar.height))
spin(0.3)
check("the bar is back at its least height after the edge checks", p.frame.size == bar, "\(p.frame.size) vs \(bar)")
// ── sizes: the least is the content's (320 wide; the bar its content's height, the chat 220), the most is open ────────
check("bar: the least width is 320", abs(p.contentMinSize.width - QuickChatRoot.minWidth) < 0.5, "\(p.contentMinSize)")
check("bar: the least height is the bar's content (it can't be squashed below its field and keys)",
      p.contentMinSize.height > 60 && p.contentMinSize.height <= bar.height + 0.5, "\(p.contentMinSize) bar \(bar)")
check("bar: it can grow both ways (the bar resizes as well as the chat)",
      p.contentMaxSize.width > bar.width + 100 && p.contentMaxSize.height > bar.height + 100, "\(p.contentMaxSize)")

// A live resize, reached the way AppKit reaches it: the window posts "will start", the frame changes, it posts "did end".
func liveResize(to f: NSRect, during: () -> Void = {}) {
    NotificationCenter.default.post(name: NSWindow.willStartLiveResizeNotification, object: p)
    check("a live resize is not idle", !p.isIdle)
    p.setFrame(f, display: true)
    during()
    NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: p)
    check("a live resize ended: idle again", p.isIdle)
}
let r0 = p.frame
liveResize(to: NSRect(x: r0.minX, y: r0.minY - 40, width: r0.width + 60, height: r0.height + 40)) {
    chat.fit()
    check("fit() stays out of a live resize of the bar", p.frame.size == NSSize(width: r0.width + 60, height: r0.height + 40), "\(p.frame.size)")
}
spin(0.3)
check("the bar keeps the size the user gave it (wider and taller), the top edge staying",
      abs(p.frame.width - (r0.width + 60)) < 0.5 && abs(p.frame.height - (r0.height + 40)) < 0.5 && abs(p.frame.maxY - r0.maxY) < 0.5, "\(p.frame)")
// back to the bar's own size, noted as the user's: no extra height is kept
liveResize(to: NSRect(x: p.frame.minX, y: p.frame.maxY - bar.height, width: bar.width, height: bar.height))
spin(0.3)
check("the bar is back at its own size", abs(p.frame.width - bar.width) < 0.5 && abs(p.frame.height - bar.height) < 0.5, "\(p.frame.size) vs \(bar)")

// ── the field box: all of it is the field, at any height ─────────────────────────────────────────────────────────────
// The box above the picker row is the field's scroll view plus its press area (QCFieldArea: the gap to the row, and in
// the chat the box's padding). Every point of it, on a grid, is the text view or the area that presses into it, is never a
// drag surface, and has the I-beam (or nothing set by the drag surfaces); the text's first line is inside what the field
// shows, so the caret and the placeholder can be seen; a press in the area focuses the field.
func fieldBox(_ label: String) {
    var tv: QCTextView?, areas: [QCFieldAreaView] = []
    func walk(_ v: NSView) { if let t = v as? QCTextView { tv = t }; if let a = v as? QCFieldAreaView { areas.append(a) }; v.subviews.forEach(walk) }
    walk(cv)
    guard let tv, let scroll = tv.enclosingScrollView, let area = areas.first else { check("\(label): the field and its area are found", false); return }
    let fieldRect = scroll.convert(scroll.bounds, to: nil)
    let box = fieldRect.union(area.convert(area.bounds, to: nil))
    check("\(label): the scroll view has no automatic insets (the title bar's would push the text out of the field)",
          !scroll.automaticallyAdjustsContentInsets && scroll.contentInsets.top == 0 && scroll.contentInsets.bottom == 0)
    check("\(label): the text view fills the field (at least as tall as what it shows)",
          tv.frame.height >= scroll.contentSize.height - 0.5 && abs(tv.frame.width - scroll.contentSize.width) < 0.5, "\(tv.frame) in \(scroll.contentSize)")
    let line = (tv.font ?? .systemFont(ofSize: 15)).boundingRectForFont.height
    let first = NSRect(x: tv.textContainerOrigin.x, y: tv.textContainerOrigin.y, width: 10, height: line - 1)
    check("\(label): the first line (caret, placeholder) is inside what the field shows", tv.visibleRect.contains(first), "\(tv.visibleRect) vs \(first)")
    var wrong: [String] = [], moves = 0, hands = 0, n = 0
    for x in stride(from: box.minX + 0.5, to: box.maxX, by: 3) {
        for y in stride(from: box.minY + 0.5, to: box.maxY, by: 3) {
            let pt = NSPoint(x: x, y: y)
            n += 1
            let hit = QCDragView.hit(at: pt, in: p)
            let ok = hit === tv || ((hit as? QCFieldAreaView)?.field === tv)
            if !ok, wrong.count < 6 { wrong.append("\(pt) → \(hit.map { "\(type(of: $0))" } ?? "frame")") }
            if QCDragView.surface(at: pt, in: p) != nil { moves += 1 }
            if let c = QCDragView.cursor(at: pt, in: p), c !== NSCursor.iBeam { hands += 1 }
        }
    }
    check("\(label): every point of the field box (\(n), \(Int(box.width))×\(Int(box.height))) is the text view or presses into it",
          wrong.isEmpty, "\(wrong)")
    check("\(label): no point of the field box starts a move", moves == 0, "\(moves)")
    check("\(label): the cursor in the field box is the I-beam (or nothing set), never a hand", hands == 0, "\(hands)")
    // a press in the area around the field (its bottom gap) focuses the field
    p.makeFirstResponder(nil)
    let a = area.convert(area.bounds, to: nil)
    let at = NSPoint(x: a.midX, y: a.minY + 2)
    if QCDragView.hit(at: at, in: p) === area {
        func ev(_ t: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: p.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        NSApp.postEvent(ev(.leftMouseUp), atStart: false)
        area.mouseDown(with: ev(.leftMouseDown))
        check("\(label): a press beside the text focuses the field", p.firstResponder === tv, "\(String(describing: p.firstResponder))")
    } else { check("\(label): the field's area is hit below the text", false, "\(String(describing: QCDragView.hit(at: at, in: p)))") }
}
fieldBox("bar")
let barFrame = p.frame
liveResize(to: NSRect(x: barFrame.minX, y: barFrame.maxY - barFrame.height * 3, width: barFrame.width, height: barFrame.height * 3))
spin(0.4)
check("tall bar: three times the bar's height", abs(p.frame.height - barFrame.height * 3) < 0.5, "\(p.frame)")
fieldBox("tall bar")
liveResize(to: barFrame)
spin(0.4)
check("the bar is back at its own size after the tall bar", abs(p.frame.height - bar.height) < 0.5, "\(p.frame.size)")

/// What decides the bar's height, for a FAIL line (the runner's macOS differs from this Mac's): the frame, the content's
/// ideal and least heights, the field's text, shown height and text view, and its laid-out text.
func barState() -> String {
    var tv: QCTextView?
    func walk(_ v: NSView) { if let t = v as? QCTextView { tv = t }; v.subviews.forEach(walk) }
    walk(cv)
    var s = "frame \(p.frame.height) idle \(p.isIdle) ideal \(cv.intrinsicContentSize.height) fitting \(cv.fittingSize.height)"
        + " contentMin \(p.contentMinSize.height) min \(p.minSize.height)"
    guard let tv else { return s + " (no field)" }
    s += " | text \(tv.string.debugDescription) field \(tv.enclosingScrollView?.frame.height ?? -1) tv \(tv.frame.height) tvMin \(tv.minSize.height)"
    if let lm = tv.layoutManager, let tc = tv.textContainer {
        let unlaid = lm.firstUnlaidCharacterIndex()
        s += " used \(lm.usedRect(for: tc).height) laid \(unlaid >= (tv.string as NSString).length ? "all" : "to \(unlaid)")"
    } else { s += " (no layout manager)" }
    return s
}
/// barState() for a FAIL, then whether more time or a fit() brings the bar to `want` (time: a slow runner; fit: an event
/// that never came).
func barStuck(_ want: CGFloat) -> String {
    let h = p.frame.height, now = barState()
    spin(1.5)
    let later = p.frame.height
    chat.fit()
    spin(0.3)
    return "\(h) vs \(want) [\(now)] [1.5 s later: \(later); after fit(): \(p.frame.height) \(barState())]"
}

// a move as the window server does it: the origin changes, many times, the size never
p.isMoving = true
for i in 0..<500 {
    p.setFrameOrigin(NSPoint(x: -30000 + Double(i) * 7, y: 400 + Double(i % 37) * 3))
    if i % 100 == 0 { spin(0.02) }
}
check("a move keeps the bar's size", p.frame.size == bar, "\(p.frame.size) vs \(bar)")
// the content changing in the middle of a move (the field grows by two lines): macOS holds the window to the content's own
// least height, which is not fit(); fit() itself, called by hand now, must leave the frame as it is
let topBeforeGrowth = p.frame.maxY
chat.model.field = "a\nb\nc"
spin(0.5)
check("a growing field keeps the bar's top edge", abs(p.frame.maxY - topBeforeGrowth) < 0.5, "\(p.frame.maxY) vs \(topBeforeGrowth)")
let midMove = p.frame
chat.fit()
check("fit() stays out during a move", p.frame == midMove, "\(p.frame) vs \(midMove)")
p.isMoving = false
check("the move ended", p.isIdle)
chat.fit()
spin(0.3)
check("after the move the bar takes its content's height (grows, width alone)", p.frame.height > bar.height && p.frame.width == bar.width, "\(p.frame.size)")
chat.model.field = ""
spin(0.5)
check("the bar returns to its height when the lines go", abs(p.frame.height - bar.height) < 0.5, barStuck(bar.height))
// The same, with the content's least height (which macOS holds the window to: a frame set below it is taken back, the top
// edge staying) catching up with its ideal height only after fit() ran. Which comes first is SwiftUI's: here the least
// height lowers before the ideal, but a slower runner on macOS 26 kept the bar at three lines (CI, 2026-11-11). A stand-in
// least height (a constraint on the content, lifted later the way SwiftUI lowers its own) makes that order happen here:
// the bar must still end at its content's height once the least height lets it.
do {
    chat.model.field = "a\nb\nc"
    spin(0.5)
    let three = p.frame.height
    check("late least height: the field's three lines grow the bar", three > bar.height + 20, "\(three) vs \(bar.height)")
    let held = cv.heightAnchor.constraint(greaterThanOrEqualToConstant: three)
    held.isActive = true
    chat.model.field = ""
    spin(0.5)
    check("late least height: the bar is held at three lines while the content's least height says so", abs(p.frame.height - three) < 0.5,
          "\(p.frame.height) vs \(three)")
    // fit() tries the smaller frame and AppKit takes it back: once, not on every turn while the least height stays. That one
    // try (a set and a taking back: two resizes) comes whenever SwiftUI's own update for the empty field lands (the content's
    // ideal height coming down), which on a slow runner is later than any fixed wait: the count starts once it has landed and
    // the window has been quiet; a set-and-take-back on every turn never gets quiet, and is counted below all the same
    let idealLanded = spinUntil { cv.intrinsicContentSize.height < three - 5 }
    let quiet = spinQuiet(p)
    var resizes = 0
    let watch = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: p, queue: nil) { _ in resizes += 1 }
    spin(0.5)
    NotificationCenter.default.removeObserver(watch)
    check("late least height: while held, the frame is left alone (no setting and taking back on every turn)", resizes == 0,
          "\(resizes) resizes in 0.5 s (content's ideal height came down: \(idealLanded), window quiet before: \(quiet))")
    held.isActive = false
    cv.needsUpdateConstraints = true       // as SwiftUI marks its own size constraints when it changes them
    spin(0.5)
    check("late least height: the bar returns to its height when the least height lets it", abs(p.frame.height - bar.height) < 0.5,
          barStuck(bar.height))
}
// The least height lowered INSIDE fit()'s own layout pass: fit() sets the smaller frame, the old least height takes it back
// during that pass (the resize that says so is where the lowering is done here: synchronously, still inside fit()), and the
// constraint update of the lowering is fit()'s own (ignored, the "fitting" flag). fit() tries once more on the next turn
// (fitRetried), and the bar ends at its content's height. A guard, not proof of the retry: this Mac's AppKit also gets to
// the content's height here without it (the check passes on the code before the retry), so the retry itself is argued,
// not measured; what this does hold is that the retry and the remembered miss (below) never leave the frame short.
do {
    chat.model.field = "a\nb\nc"
    spin(0.5)
    let three = p.frame.height
    check("least height lowered in the layout pass: the field's three lines grow the bar", three > bar.height + 20, "\(three) vs \(bar.height)")
    let held = cv.heightAnchor.constraint(greaterThanOrEqualToConstant: three)
    held.isActive = true
    var lowered = 0
    spin(0.2)
    // The host may also tell of the change on its own account (invalidateIntrinsicContentSize); every notice is held back
    // from the lowering on until the end of the wait, as the case under test is the one where nothing says the least
    // height came down and only fit()'s own retry can end at the content's height.
    let keepCB = cv.onIntrinsicChange
    var swallow = false
    cv.onIntrinsicChange = { if !swallow { keepCB() } }
    // the frame taken back to the held height while fit() is changing it: the least height comes down right there, and its
    // constraint update runs in that same pass too, the way SwiftUI's own does
    let mark = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: p, queue: nil) { _ in
        guard cv.fitting, lowered == 0, abs(p.frame.height - three) < 0.5 else { return }
        held.isActive = false
        cv.updateConstraintsForSubtreeIfNeeded()
        swallow = true
        lowered += 1
    }
    chat.model.field = ""
    spin(0.8)
    NotificationCenter.default.removeObserver(mark)
    check("least height lowered in the layout pass: it was lowered inside fit()'s own pass", lowered == 1, "\(lowered)")
    check("least height lowered in the layout pass: the bar returns to its height", abs(p.frame.height - bar.height) < 0.5,
          "\(p.frame.height) vs \(bar.height)")
    cv.onIntrinsicChange = keepCB
    held.isActive = false
    spin(0.2)
}
// A least height held above the target for good (the content streams, its constraints update again and again): fit() tries
// once, AppKit takes the frame back, and the same start is not tried again on every update. The least height lifting is a
// new start: the bar still ends at its content's height.
do {
    chat.model.field = "a\nb\nc"
    spin(0.5)
    let three = p.frame.height
    let held = cv.heightAnchor.constraint(greaterThanOrEqualToConstant: three)
    held.isActive = true
    chat.model.field = ""
    spin(0.5)
    check("held least height: the bar stays at three lines while it holds", abs(p.frame.height - three) < 0.5, "\(p.frame.height) vs \(three)")
    var resizes = 0
    let watch = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: p, queue: nil) { _ in resizes += 1 }
    for _ in 0..<40 { cv.needsUpdateConstraints = true; spin(0.02) }      // 40 updates, as a streaming answer brings
    NotificationCenter.default.removeObserver(watch)
    check("held least height: 40 constraint updates set the frame at most once", resizes <= 1, "\(resizes) resizes")
    check("held least height: the frame is still the held one", abs(p.frame.height - three) < 0.5, "\(p.frame.height) vs \(three)")
    held.isActive = false
    cv.needsUpdateConstraints = true
    spin(0.5)
    check("held least height: the bar returns to its height when the least height lets it", abs(p.frame.height - bar.height) < 0.5,
          barStuck(bar.height))
}
// Dictation's provisional text is marked text (setMarkedText, replaced again and again, then committed): the field grows
// and shrinks with it as it does with typed text, though the text view may not post a change for it
do {
    var dtv: QCTextView?
    func findDictTV(_ v: NSView) { if let t = v as? QCTextView { dtv = t }; v.subviews.forEach(findDictTV) }
    if let c = p.contentView { findDictTV(c) }
    if let tv = dtv {
        let none = NSRange(location: NSNotFound, length: 0)
        tv.setMarkedText("one\ntwo\nthree\nfour", selectedRange: NSRange(location: 17, length: 0), replacementRange: none)
        spin(0.5)
        check("dictation: marked text of four lines grows the bar", p.frame.height > bar.height + 20, "\(p.frame.height) vs \(bar.height)")
        let four = p.frame.height
        tv.setMarkedText("one\ntwo", selectedRange: NSRange(location: 7, length: 0), replacementRange: none)
        spin(0.5)
        check("dictation: shorter marked text shrinks it (two lines between)", p.frame.height < four - 5 && p.frame.height > bar.height + 5, "\(p.frame.height) vs \(four)")
        tv.setMarkedText("one\ntwo\nthree\nfour", selectedRange: NSRange(location: 17, length: 0), replacementRange: none)
        spin(0.3)
        tv.unmarkText()
        spin(0.5)
        check("dictation: committing it keeps the height, and the model has the text", abs(p.frame.height - four) < 0.5 && chat.model.field == "one\ntwo\nthree\nfour", "\(p.frame.height) \(chat.model.field.debugDescription)")
        chat.model.field = ""
        spin(0.5)
        check("dictation: the bar returns to its height when the text goes", abs(p.frame.height - bar.height) < 0.5, barStuck(bar.height))
    } else { check("dictation: the field is found", false) }
}

// a resize: while it is under way fit() stays out; when it ends the user's size is kept
NotificationCenter.default.post(name: NSWindow.willStartLiveResizeNotification, object: p)
check("a resize is not idle", !p.isIdle)
chat.model.field = "a\nb\nc\nd"
spin(0.5)
spinUntil { cv.intrinsicContentSize.height > bar.height + 20 }     // the four lines are in (a slow runner: later than 0.5 s)
spinQuiet(p)
let before = p.frame
chat.model.field = ""        // the lines go: only fit() would shrink the bar back, and it must not now
spin(0.5)
// The user's drag below lasts far longer than SwiftUI needs to bring the content's ideal height down for the empty field
// (the bar's own, bar.height); the drag's end takes the extra height from it (barExtra: the frame less the ideal height). On a
// slow runner that update landed after the drag ended, the stale four-line ideal height took the whole extra, and fit() then
// shrank the bar to its content (520x127, not the 520x180 the user left it at; CI, 2026-11-14): let the update land first.
let idealDown = spinUntil { abs(cv.intrinsicContentSize.height - bar.height) < 0.5 }
spinQuiet(p)
chat.fit()
check("fit() stays out during a resize", p.frame == before, "\(p.frame) vs \(before) (content's ideal height down: \(idealDown), now \(cv.intrinsicContentSize.height))")
// the user drags the bottom edge down by 50: macOS sets the frame, then ends the live resize
var f = p.frame
f.size.height += 50; f.origin.y -= 50
p.setFrame(f, display: true)
NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: p)
check("a resize ended: idle again", p.isIdle)
let sized = p.frame
spin(0.4)
spinQuiet(p)       // a fit() try waiting in the queue or in SwiftUI's own update would come in here: it must keep the size too
check("the user's bar size stays after the resize", p.frame.size == sized.size, "\(p.frame.size) vs \(sized.size)")
chat.model.field = ""
spin(0.5)
check("the extra height the user gave the bar is kept when the lines go (content's height + 50 + the 3 lines' share)", p.frame.height >= bar.height + 50 - 0.5, "\(p.frame.height)")

// ── the chat ─────────────────────────────────────────────────────────────────────────────────────
p.setFrameOrigin(NSPoint(x: -30000, y: 900 - p.frame.height))     // room below for the taller chat: fit() keeps a panel on screen
let barTop = p.frame.maxY
chat.model.turns = [oneTurn()]
spin(0.8)
check("bar to chat keeps the top edge", abs(p.frame.maxY - barTop) < 0.5, "\(p.frame.maxY) vs \(barTop)")
let chatSize = p.frame.size
check("the chat opens at the card's width with the first height", chatSize.width == bar.width && abs(chatSize.height - (QuickChatRoot.windowHeight + 2 * QuickChatRoot.margin)) < 0.5, "\(chatSize)")

p.isMoving = true
for i in 0..<500 { p.setFrameOrigin(NSPoint(x: -30000 + Double(i) * 5, y: 300 + Double(i % 53) * 2)) }
spin(0.3)
check("a move keeps the chat's size", p.frame.size == chatSize, "\(p.frame.size)")
chat.model.turns.append(oneTurn())
spin(0.5)
chat.fit()
check("fit() leaves a chat alone during a move", p.frame.size == chatSize, "\(p.frame.size)")
p.isMoving = false

// the user makes the chat shorter and narrower; it stays that way
var g = p.frame
g.size.height = 360; g.size.width = 420; g.origin.y += chatSize.height - 360
liveResize(to: g)
let userChat = p.frame.size
chat.fit(); spin(0.4)
check("the user's chat size is kept by fit()", p.frame.size == userChat, "\(p.frame.size) vs \(userChat)")
chat.hide(); chat.open(); spin(0.5)
check("hide and open keep the size", p.frame.size == userChat, "\(p.frame.size)")

// a new chat (the bar), then a first message: the width is kept, the chat's height is the user's
chat.model.newChat()
spin(0.6)
check("the bar after a new chat keeps the width", p.frame.width == userChat.width, "\(p.frame.width)")
chat.model.turns = [oneTurn()]
spin(0.8)
check("the chat comes back at the height the user gave it", abs(p.frame.height - userChat.height) < 0.5 && p.frame.width == userChat.width, "\(p.frame.size) vs \(userChat)")
windowShape("chat")
movesFromEmptyOnly("chat")
fieldBox("chat")

// ── the least sizes are the system's, from the content's own frames: about 320 × 220 for the chat ─────────────────
check("chat: the least width is 320", abs(p.contentMinSize.width - QuickChatRoot.minWidth) < 0.5, "\(p.contentMinSize)")
check("chat: the least height is about 220 (holds the header, a line of chat and the field)",
      p.contentMinSize.height >= QuickChatRoot.minWindowHeight - 0.5 && p.contentMinSize.height <= QuickChatRoot.minWindowHeight + 60, "\(p.contentMinSize)")
check("chat: the least height has room for the header's \(Int(QCSpace.header)) pt", QuickChatRoot.minWindowHeight - QCSpace.header >= 180)
check("chat: it can grow both ways", p.contentMaxSize.width > p.frame.width + 100 && p.contentMaxSize.height > p.frame.height + 100, "\(p.contentMaxSize)")

// ── the parts: whose turn a block is ──────────────────────────────────────────────────────────────────────────────────
/// The panel as the parts before would have left it, for a share that begins later: the sizes' checks (keys) end on the widest
/// size on a laptop's screen, at its top, and the scrolling ones (scroll) at the first width. The first two parts begin with it
/// as the opening leaves it.
func enter(_ name: String) {
    guard !["window", "keys"].contains(name) else { return }
    let m = chat.model, screen = QCQuiet.screen
    chat.hide(); m.newChat(); m.field = ""
    QCQuiet.screen = NSRect(x: screen.minX, y: screen.minY, width: 1440, height: 875)
    m.turns = [oneTurn()]; chat.open(); spin(0.5); spinQuiet(p)
    chat.move(to: QCSpot(across: .centre, down: .top)); spin(0.15); spinQuiet(p)
    check("shard: ⌘5 is taken, to begin at \(name)", digitKey(rowCodes[4], .command, "5")); spin(0.15); spinQuiet(p)
    QCQuiet.screen = screen
    if !["pictures", "preview", "scroll"].contains(name) {
        var f = p.frame; f.size.width = QuickChatRoot.width + 2 * QuickChatRoot.margin
        p.setFrame(f, display: true); spin(0.3); spinQuiet(p)
    }
    m.newChat(); chat.hide(); spin(0.2)
}
/// Whether this share has the part `name`. The first time it has, the part begins.
func part(_ name: String) -> Bool {
    guard shard.parts.contains(where: { $0.name == name }) else { print("FAIL no part named \(name) in Checks/panel/parts.swift"); exit(1) }
    guard shard.runs(name) else { return false }
    if reached.last?.name != name {
        if reached.count == 1 { enter(name) }
        reached.append((name, Date()))
    }
    return true
}

// ── the cursor: the open hand only where a press moves the window, never fighting the pointing hand, never left behind ─
if part("window") {
    let W = p.frame.width, H = p.frame.height
    let gap = NSPoint(x: headerGapX(W) ?? 0, y: H - 16)     // the header's empty gap
    check("cursor: the open hand over an empty area", QCDragView.cursor(at: gap, in: p) === NSCursor.openHand)
    check("cursor: nothing set by the drag surfaces in the resize region (the system's resize cursor)",
          QCDragView.cursor(at: NSPoint(x: 1, y: H / 2), in: p) == nil && QCDragView.cursor(at: NSPoint(x: 2, y: 2), in: p) == nil)
    // a control the hosting view takes (any marker's middle): the arrow, or nothing while a pointing-hand control is hovered
    var mark: NSPoint?
    func find(_ v: NSView) { if mark == nil, v is QCControlMarkView { let r = v.convert(v.bounds, to: nil); mark = NSPoint(x: r.midX, y: r.midY) }; v.subviews.forEach(find) }
    find(cv)
    if let m = mark {
        let plain = QCDragView.cursor(at: m, in: p)
        QCCursorView.hovered = true
        let onHand = QCDragView.cursor(at: m, in: p)
        QCCursorView.hovered = false
        check("cursor: over a control the arrow, never the open hand", plain === NSCursor.arrow,
              "\(String(describing: plain)) at \(m) hit \(QCDragView.hit(at: m, in: p).map { "\(type(of: $0))" } ?? "nil")")
        check("cursor: over the profile's name (pointing hand hovered) the drag surfaces set nothing", onHand == nil)
    } else { check("cursor: a control is found", false) }
    // an address in the chat's note: the drag surfaces set the arrow on every mouse move, so the pointing hand over it is the
    // app's own marker (QCCursorView) while the blur is on (the kit's own hand, pushed once on entering, would lose to the
    // arrow); the marker takes no click, so the address still gets its own; with the blur off nothing is clicked: no hand
    do {
        func markers(_ v: NSView) -> [QCCursorView] { ((v as? QCCursorView).map { [$0] } ?? []) + v.subviews.flatMap(markers) }
        let noteBefore = chat.model.accountNote
        let marksBefore = Set(markers(cv).map(ObjectIdentifier.init))
        chat.model.accountNote = QCWords.isOn("Main", address: "ultra-1@example.com")
        spin(0.6)
        let added = markers(cv).filter { !marksBefore.contains(ObjectIdentifier($0)) }
        check("cursor: an address in the note has a pointing-hand marker while the blur is on (one, over the address alone)", added.count == 1, "\(added.count)")
        if let m = added.first {
            let r = m.convert(m.bounds, to: nil), mid = NSPoint(x: r.midX, y: r.midY)
            check("cursor: …inside the panel and smaller than the note (the address, not the whole line)", NSRect(origin: .zero, size: p.frame.size).contains(mid) && r.width < p.frame.width / 2, "\(r)")
            let plain = QCDragView.cursor(at: mid, in: p)
            QCCursorView.hovered = true
            let onAddress = QCDragView.cursor(at: mid, in: p)
            QCCursorView.hovered = false
            check("cursor: …over the address the drag surfaces set the arrow only until the marker is entered, then nothing (the hand stays)",
                  plain === NSCursor.arrow && onAddress == nil, "\(String(describing: plain)) \(String(describing: onAddress))")
            check("cursor: …and the marker is never hit: the click reaches the address", !(QCDragView.hit(at: mid, in: p) is QCCursorView))
        } else { check("cursor: the address's marker is found", false) }
        var offSettings = QuickChatSettings(); offSettings.blurAddresses = false
        AddressPrivacy.shared.apply(offSettings)
        spin(0.6)
        let off = markers(cv).filter { !marksBefore.contains(ObjectIdentifier($0)) }
        check("cursor: with the blur off the address has no marker (nothing to click: the old behaviour, the arrow)", off.isEmpty, "\(off.count)")
        AddressPrivacy.shared.apply(QuickChatSettings())
        spin(0.6)
        check("cursor: …and with it on again the marker is back", markers(cv).filter { !marksBefore.contains(ObjectIdentifier($0)) }.count == 1)
        chat.model.accountNote = noteBefore
        spin(0.4)
    }
    // hidden with the open hand up (Esc, ⌘W, the shortcut): it goes, at once
    NSCursor.openHand.set()
    let wasHand = NSCursor.current === NSCursor.openHand
    chat.hide()
    check("cursor: hiding the panel drops the open hand", wasHand && NSCursor.current !== NSCursor.openHand, "set: \(wasHand)")
    check("cursor: nothing is set over a hidden panel", QCDragView.cursor(at: gap, in: p) == nil)
    chat.open(); spin(0.4)
    // the pointer leaving a drag surface for somewhere no press moves the window (here: the panel is far off screen, so the
    // real pointer is outside it): the hand goes
    p.setFrameOrigin(NSPoint(x: -30000, y: 300))
    var surface: QCDragView?
    func findSurface(_ v: NSView) { if surface == nil, let d = v as? QCDragView { surface = d }; v.subviews.forEach(findSurface) }
    findSurface(cv)
    NSCursor.openHand.set()
    let ev = NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: p.windowNumber,
                                    context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
    surface?.mouseExited(with: ev)
    check("cursor: leaving a drag surface for outside the panel drops the open hand", surface != nil && NSCursor.current !== NSCursor.openHand)
}

// ── the address: only in the profile menu, blurred until the pointer is on it; a copy glyph copies it (to a pasteboard
// of the check's own: the user's clipboard is never touched) ──────────────────────────────────────────────────────────
if part("window") {
    let pb = NSPasteboard(name: NSPasteboard.Name("local.n-uf.cl-quick.checks"))
    pb.clearContents(); pb.setString("before", forType: .string)
    let wrote = QCProfileMenuRow.copy("ultra-1@example.com", to: pb)
    check("address: a copy puts the whole address on the pasteboard, as plain text, and nothing else",
          wrote && pb.string(forType: .string) == "ultra-1@example.com" && (pb.types ?? []).allSatisfy { $0 == .string || $0.rawValue == "NSStringPboardType" },
          "\(String(describing: pb.string(forType: .string))) \(String(describing: pb.types))")
    pb.clearContents(); pb.setString("before", forType: .string)
    check("address: no address known, nothing copied and the pasteboard left alone",
          !QCProfileMenuRow.copy("", to: pb) && !QCProfileMenuRow.copy("  ", to: pb) && pb.string(forType: .string) == "before")

    // the header has no address any more: no hover zone of its own, and VoiceOver's words for it have none either
    var t = chat.model.target ?? QuickChatTarget(Profile(id: "main", name: "Main", folder: "~/.claude-sample"))
    t.email = "ultra-1@example.com"; chat.model.target = t
    chat.model.turns = [oneTurn()]
    p.setFrame(NSRect(x: p.frame.minX, y: p.frame.minY, width: 720, height: p.frame.height), display: true); spin(0.6)
    var hands = 0
    let headerBand = NSRect(x: 0, y: p.frame.height - QCSpace.header, width: p.frame.width, height: QCSpace.header)
    func walk(_ v: NSView) { if v is QCCursorView, headerBand.intersects(v.convert(v.bounds, to: nil)) { hands += 1 }; v.subviews.forEach(walk) }
    walk(cv)
    // (the header is drawn: its buttons' capsule is in that band)
    let capsule = QCStepTargets.shared.marks["header-buttons"]
    check("header: drawn, its buttons in the top band", capsule.map { $0.minY >= 0 && $0.maxY <= QCSpace.header } == true, "\(String(describing: capsule))")
    check("header: no profile name or address zone in it (\(hands) pointing-hand zones)", hands == 0)
    // corner A: New chat and Hide in one capsule, 9 pt in from the top and the right, a row high, two 28 pt buttons 2 pt apart
    if let c = capsule {
        check("header: the buttons' capsule is 9 pt in from the top and the right", abs(c.minY - QCSpace.cornerInset) < 0.5
              && abs(p.frame.width - c.maxX - QCSpace.cornerInset) < 0.5, "\(c) in \(p.frame.width)")
        check("header: the capsule holds two 28 pt buttons 2 pt apart", abs(c.height - QCSpace.row) < 0.5 && abs(c.width - (2 * QCSpace.row + 2)) < 0.5, "\(c)")
        check("header: the capsule's corners are concentric with the window's", QCCornerButton.radius == QCSpace.corner - QCSpace.cornerInset)
        if let m = QCStepTargets.shared.marks["header-meters"] {
            check("header: the meters are level with the capsule", abs(m.midY - c.midY) < 1, "\(m) vs \(c)")
        }
        // a press anywhere on the capsule, the gap between the buttons included, is never a move
        let H = p.frame.height
        let pts = stride(from: c.minX + 1, through: c.maxX - 1, by: 2).flatMap { x in [NSPoint(x: x, y: H - c.midY), NSPoint(x: x, y: H - c.minY - 1)] }
        let moving = pts.filter { QCDragView.surface(at: $0, in: p) != nil }
        check("header: no press on the capsule moves the window (\(pts.count) points)", moving.isEmpty, "\(moving.prefix(4))")
    }
    var wk = QuickChatLevel(); wk.week = 40
    let words = QCHeaderLine.spoken(wk.current())
    check("header: its words are the meters' alone, no profile name or address",
          !words.isEmpty && !words.contains("@") && !words.contains(AddressText.mask("ultra-1@example.com")) && !words.contains(t.name), words)

    // the profile menu: each profile a row of its own with its account in use's address (none when none is known), then
    // Settings for the chat's profile and Add a profile…
    var picked: [String] = [], settingsOpened = 0
    let menu = QCMenu.profiles([(Profile(id: "main", name: "Main", folder: "~/.claude-sample"), nil),
                                (Profile(id: "work", name: "Work", folder: "~/.claude-work"), nil)], on: "main",
                               address: { $0.id == "main" ? "ultra-1@example.com" : nil }, settings: (name: "Main", open: { settingsOpened += 1 }),
                               pick: { picked.append($0) }, add: {})
    let titles = menu.items.map(\.title)
    check("menu: Settings for Main… after the line, just above Add a profile…",
          titles.firstIndex(of: "Settings for Main…").map { titles.indices.contains($0 + 1) && titles[$0 + 1] == "Add a profile…"
              && menu.items[$0 - 1].isSeparatorItem } == true, "\(titles)")
    if let s = menu.items.first(where: { $0.title == "Settings for Main…" }), let a = s.action {
        NSApp.sendAction(a, to: s.target, from: s)
        check("menu: Settings for Main… opens Settings", settingsOpened == 1)
    } else { check("menu: Settings for Main… has an action", false) }
    // the chat's own item: Settings on the chat's profile, and the chat steps aside (hidden; Settings itself not opened
    // here, the check's openSettings stands in)
    var openedFor: [String?] = []
    let wasOpen = chat.model.openSettings, wasHide = chat.model.hide
    var hid = 0
    chat.model.openSettings = { openedFor.append($0) }
    chat.model.hide = { hid += 1 }
    let item = QCMenu.settingsItem(chat.model)
    item?.open()
    chat.model.openSettings = wasOpen; chat.model.hide = wasHide
    check("menu: the chat's item is Settings for its profile, opens Settings on it and hides the chat",
          item?.name == t.name && openedFor == [t.profileID] && hid == 1, "\(String(describing: item?.name)) \(openedFor) \(hid)")
    let rows = menu.items.compactMap { $0.view as? QCProfileMenuRow }
    check("menu: a row view for each profile, the in-use address on Main's, none on Work's",
          rows.count == 2 && rows[0].address == "ultra-1@example.com" && rows[1].address == nil && rows[0].on && !rows[1].on)
    check("menu: the rows are as wide, and the items keep their title and state", rows.count == 2 && rows[0].frame.width == rows[1].frame.width
          && menu.items.contains { $0.view === rows.first && $0.title == "Main" && $0.state == .on && $0.action != nil })
    if let r = rows.first {
        r.pasteboard = pb
        check("menu: at rest the address is blurred", !r.revealed)
        r.hover(at: NSPoint(x: 50, y: 12))
        check("menu: the pointer on the name leaves it blurred, and shows the copy glyph", !r.revealed && r.rowHover)
        let onAddress = NSPoint(x: r.addressRect.midX, y: r.addressRect.midY)
        r.hover(at: onAddress)
        check("menu: the pointer on the address shows nothing (a pointing hand at most)", !r.revealed && !r.sharp && r.drawnAddress == AddressText.standIn)
        r.highlighted = true
        check("menu: the row lit by the menu (pointer or arrow keys) leaves it blurred", !r.revealed && !r.sharp && r.drawnAddress == AddressText.standIn)
        r.highlighted = false
        r.press(at: onAddress); spin(0.1)
        check("menu: a click on the blurred address makes it readable and picks nothing (the menu stays open)", r.revealed && r.drawnAddress == "ultra-1@example.com" && picked.isEmpty, "\(picked)")
        r.hover(at: NSPoint(x: onAddress.x + 2, y: onAddress.y))
        check("menu: the pointer moving on the shown address keeps it", r.revealed)
        r.hover(at: NSPoint(x: 50, y: 12))
        check("menu: the pointer leaving the address blurs it again", !r.revealed && r.drawnAddress == AddressText.standIn)
        r.press(at: onAddress)
        r.hover(at: nil)
        check("menu: the pointer gone, blurred again", !r.revealed && !r.rowHover)
        r.press(at: onAddress); AddressPrivacy.shared.endHover()
        check("menu: a pointer cut off (another menu, the app losing focus) blurs it, and it stays blurred", !r.revealed)
        r.press(at: onAddress)
        pb.clearContents(); pb.setString("before", forType: .string)
        r.press(at: NSPoint(x: r.copyRect.midX, y: r.copyRect.midY))
        check("menu: a click on the copy glyph copies the address, says Copied, picks nothing and leaves the address as it was",
              pb.string(forType: .string) == "ultra-1@example.com" && r.copiedUntil != nil && picked.isEmpty && r.revealed)
        r.hover(at: nil)
        r.press(at: NSPoint(x: r.copyRect.midX, y: r.copyRect.midY))
        check("menu: the copy glyph does not reveal a blurred address", !r.revealed && picked.isEmpty)
        r.press(at: onAddress); r.press(at: onAddress); spin(0.1)
        check("menu: a second click on the shown address picks the profile", picked == ["main"], "\(picked)")
        picked = []
        r.hover(at: nil)
        r.press(at: NSPoint(x: 50, y: 12)); spin(0.1)
        check("menu: a click elsewhere on the row picks the profile (after the menu closes)", picked == ["main"], "\(picked)")    }
    // a click is a release on the row: one released outside it picks nothing
    do {
        var pickedHere = 0
        let row = QCProfileMenuRow(title: "Main", detail: "week 40%", dot: nil, on: false, address: "ultra-1@example.com", pick: { pickedHere += 1 })
        let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 120), styleMask: [.borderless], backing: .buffered, defer: true)   // never shown
        host.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 120))
        host.contentView?.addSubview(row)
        row.frame.origin = NSPoint(x: 20, y: 20)
        /// A release at a point of the row's own coordinates, as the window would report it.
        func release(atRow x: CGFloat, _ y: CGFloat) -> NSEvent? {
            NSEvent.mouseEvent(with: .leftMouseUp, location: row.convert(NSPoint(x: x, y: y), to: nil), modifierFlags: [], timestamp: 0, windowNumber: host.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
        }
        if let out = release(atRow: row.bounds.maxX + 40, 12), let above = release(atRow: 50, -20), let inside = release(atRow: 50, 12) {
            row.mouseUp(with: out); row.mouseUp(with: above); spin(0.1)
            check("menu: a release outside the profile row (right of it, above it) picks nothing", pickedHere == 0, "\(pickedHere)")
            row.mouseUp(with: inside); spin(0.1)
            check("menu: a release on the profile row picks it", pickedHere == 1, "\(pickedHere)")
        } else { check("menu: mouse events for the release checks", false) }
    }
    // Return on a highlighted row: the menu sends the item's own action
    if let item = menu.items.first(where: { $0.view === rows.first }), let a = item.action {
        NSApp.sendAction(a, to: item.target, from: item)
        check("menu: the row's item action (Return) picks the profile", picked == ["main", "main"], "\(picked)")
    } else { check("menu: the row's item has an action", false) }

    // ── the profile menu's accounts: each profile's standby accounts and Add an account… under its row, as in the menu
    // bar's menu, through the same switch path (stand-in switcher: no sign-in is ever started) ──────────────
    do {
        let mainP = Profile(id: "main", name: "Main", folder: "~/.claude-sample"), workP = Profile(id: "work", name: "Work", folder: "~/.claude-work")
        let list: [(Profile, QuickChatLevel?)] = [(mainP, nil), (workP, nil)]
        let standbyOf: [String: [KnownAccount]] = ["main": [KnownAccount(uuid: "u2", email: "alex.studio@example.com"), KnownAccount(uuid: "u3", email: "alex.old@example.org")]]
        var switchedTo: [String] = [], addedFor: [String] = [], shown = 0
        let realSwitch = QCStatusMenu.allowSwitch, realAdd = QCStatusMenu.allowAddAccount
        QCStatusMenu.allowSwitch = { _, _ in true }; QCStatusMenu.allowAddAccount = { _ in true }
        func accounts(standby: Bool = true, add: Bool = true, waiting: Set<String> = [], showWaiting: Bool = false) -> NSMenu {
            QCMenu.profiles(list, on: "main", address: { $0.id == "main" ? "ultra-1@example.com" : nil }, settings: (name: "Main", open: {}),
                            standby: { standbyOf[$0.id] ?? [] }, switching: { waiting.contains($0.id) },
                            switchTo: standby ? { p, a in switchedTo.append("\(p.id):\(a.uuid)") } : nil,
                            addAccount: add ? { addedFor.append($0.id) } : nil,
                            showWaiting: showWaiting ? { shown += 1 } : nil, pick: { _ in }, add: {})
        }
        /// A standby row or Add an account…: both are the kit's row.
        func kitRow(_ v: NSView?) -> MenuAccountRowView? { v as? MenuAccountRowView }
        /// t a title only, P a profile row, R a standby row, A Add an account…, - a line.
        func shape(_ m: NSMenu) -> String {
            m.items.map { $0.isSeparatorItem ? "-" : $0.view is QCProfileMenuRow ? "P" : kitRow($0.view) != nil ? kitRow($0.view)!.row.isAdd ? "A" : "R" : "t" }.joined()
        }
        let acc = accounts()
        check("accounts: under each profile its standby accounts, then Add an account…; after the line Settings and Add a profile…",
              shape(acc) == "tPRRAPA-tt", shape(acc))
        check("accounts: no standby account, no standby rows (Add an account… stays)", shape(accounts(standby: false)) == "tPAPA-tt", shape(accounts(standby: false)))
        check("accounts: neither path given, the menu is as it was", shape(accounts(standby: false, add: false)) == "tPP-tt", shape(accounts(standby: false, add: false)))
        check("accounts: Settings for Main… and Add a profile… stay after the line",
              acc.items.suffix(2).map(\.title) == ["Settings for Main…", "Add a profile…"] && acc.items[acc.items.count - 3].isSeparatorItem)
        let views = acc.items.compactMap(\.view)
        check("accounts: every row of the menu is as wide as the widest", Set(views.map(\.frame.width)).count == 1, "\(views.map(\.frame.width))")
        let srows = acc.items.compactMap { kitRow($0.view) }.filter { !$0.row.isAdd }
        check("accounts: the standby rows are the menu bar's (address, '· standby', Switch…), in the chat's columns under the in-use row's name",
              srows.map(\.row.address) == ["alex.studio@example.com", "alex.old@example.org"] && srows.allSatisfy { $0.columns == .chat }
              && MenuRowColumns.chat.addressX == QCProfileMenuRow.textX, "\(srows.map(\.row.address))")
        check("accounts: at rest an address is blurred and the row is not lit; the title and label hold it masked, never in full",
              srows.allSatisfy { !$0.sharp && !$0.lit } && acc.items.filter { kitRow($0.view)?.row.isAdd == false }.allSatisfy { !$0.title.contains("alex.") && $0.title.hasSuffix(" · standby") }
              && srows[0].accessibilityLabel() == AddressText.mask("alex.studio@example.com") + " · standby")
        srows[0].standInMenuLit(true)
        check("accounts: lit by the menu (the pointer or the arrow keys on it) the address stays blurred", srows[0].lit && !srows[0].sharp && srows[0].drawnAddress == AddressText.standIn)
        srows[0].click(at: NSPoint(x: srows[0].addressRect.midX, y: srows[0].addressRect.midY))
        check("accounts: a click on the lit row's address makes it clear, and the other is not", srows[0].sharp && srows[0].lit && !srows[1].sharp)
        srows[0].standInMenuLit(nil)
        AddressPrivacy.shared.endHover()
        check("accounts: unlit, and the reveal cut off, it is blurred again", !srows[0].sharp)
        // choosing one goes the menu bar's way: the same guard, then the switch path given
        let items = acc.items.filter { kitRow($0.view)?.row.isAdd == false }
        switchedTo = []; srows[1].press(); spin(0.1)
        check("accounts: a click on a standby row starts that profile's switch to that account (once)", switchedTo == ["main:u3"], "\(switchedTo)")
        switchedTo = []
        if let t = items[0].target, let a = items[0].action { _ = t.perform(a, with: items[0]) }
        check("accounts: Return on it does the same", switchedTo == ["main:u2"], "\(switchedTo)")
        QCStatusMenu.allowSwitch = { _, _ in false }
        switchedTo = []; srows[0].press(); spin(0.1)
        check("accounts: the menu bar's own guard holds here: a refused click starts nothing", switchedTo.isEmpty, "\(switchedTo)")
        QCStatusMenu.allowSwitch = realSwitch
        // the chat's own path to it: the controller's switch asks the same question as the menu bar's row (a stand-in
        // answers Cancel: no sign-in starts), with the profile it was given
        let keepAlert = AccountSwitcher.runAlert
        var questions: [String] = []
        AccountSwitcher.runAlert = { a in questions.append(a.messageText); return .alertSecondButtonReturn }
        chat.model.switchProfile(mainP, KnownAccount(uuid: "u2", email: "alex.studio@example.com"))
        AccountSwitcher.runAlert = keepAlert
        check("accounts: the chat's switch asks 'Switch Main to this account?' and, on Cancel, begins nothing",
              questions == ["Switch Main to this account?"] && AccountSwitcher.shared.waiting["main"] == nil, "\(questions)")
        // answered Switch (no `claude` is found, nothing opens): the goal the menu's switch makes is the menu bar's (origin
        // .settings), so when it lands the chat only refreshes: a new chat, the draft kept, nothing sent. Only the limit-full
        // "Switch to X…" offer (origin .chat) continues the chat's own question.
        do {
            let keepFind = AccountSwitcher.shared.findClaude, keepTell = AccountSwitcher.tell
            AccountSwitcher.shared.findClaude = { nil }
            AccountSwitcher.tell = { _ in }
            AccountSwitcher.runAlert = { _ in .alertFirstButtonReturn }
            chat.model.switchProfile(mainP, KnownAccount(uuid: "u2", email: "alex.studio@example.com"))
            check("accounts: a switch chosen in the chat's profile menu is a Settings-origin switch (it never continues or sends the chat's draft)",
                  AccountSwitcher.shared.waiting["main"]?.origin == .settings, "\(String(describing: AccountSwitcher.shared.waiting["main"]?.origin))")
            spinUntil(5) { AccountSwitcher.shared.waiting["main"] == nil }          // nothing to run: it drops itself
            AccountSwitcher.shared.drop("main")
            chat.model.switchTo(QuickChatSwitchOffer(key: AccountKey(account: "u2"), email: "alex.studio@example.com"))
            check("accounts: …and the limit-full 'Switch to X…' offer stays a chat-origin switch",
                  AccountSwitcher.shared.waiting["main"]?.origin == .chat, "\(String(describing: AccountSwitcher.shared.waiting["main"]?.origin))")
            spinUntil(5) { AccountSwitcher.shared.waiting["main"] == nil }
            AccountSwitcher.shared.drop("main")
            AccountSwitcher.runAlert = keepAlert
            AccountSwitcher.shared.findClaude = keepFind; AccountSwitcher.tell = keepTell
        }
        // the question was modal: a switch begun meanwhile on the same profile is not replaced by a second one
        do {
            let keepFind = AccountSwitcher.shared.findClaude, keepTell = AccountSwitcher.tell
            AccountSwitcher.shared.findClaude = { nil }; AccountSwitcher.tell = { _ in }
            var began = false
            AccountSwitcher.runAlert = { _ in
                if !began { began = true; AccountSwitcher.shared.begin(mainP, key: AccountKey(account: "u3"), email: "alex.old@example.org", origin: .settings) }
                return .alertFirstButtonReturn
            }
            AccountSwitcher.shared.confirmAndSwitch(mainP, key: AccountKey(account: "u2"), email: "alex.studio@example.com", origin: .chat)
            check("accounts: a switch begun while the question was open is kept (the answer doesn't start a second one over it)",
                  AccountSwitcher.shared.waiting["main"]?.wantedKey == AccountKey(account: "u3") && AccountSwitcher.shared.waiting["main"]?.origin == .settings)
            spinUntil(5) { AccountSwitcher.shared.waiting["main"] == nil }
            AccountSwitcher.shared.drop("main")
            AccountSwitcher.runAlert = keepAlert
            AccountSwitcher.shared.findClaude = keepFind; AccountSwitcher.tell = keepTell
        }
        // the picker's lamp says what it means to VoiceOver while it pulses
        check("accounts: the pulsing picker lamp has words for VoiceOver", QCChip.waitingValue == "waiting for the sign-in")
        // Add an account…
        let adds = acc.items.filter { ($0.view as? MenuAccountRowView)?.row.isAdd == true }
        addedFor = []; (adds[0].view as? MenuAccountRowView)?.press(); spin(0.1)
        check("accounts: Add an account… under Main opens it for Main", addedFor == ["main"], "\(addedFor)")
        addedFor = []; (adds[1].view as? MenuAccountRowView)?.press(); spin(0.1)
        check("accounts: and the one under Work opens it for Work", addedFor == ["work"], "\(addedFor)")
        var asked: [String] = []
        let keepAdd = chat.openAddAccount
        chat.openAddAccount = { asked.append($0) }
        chat.model.openAddAccount("work")
        chat.openAddAccount = keepAdd
        check("accounts: the chat's Add an account… reaches the controller's opener with the profile", asked == ["work"], "\(asked)")
        // Settings opens on that profile with its sign-in under way (no form, no address). No claude is found here, so no sign-in
        // is ever made: the goal waits (what the card shows) until it drops itself, and nothing is said in an alert.
        do {
            let sw = AccountSwitcher.shared
            let keepFind = sw.findClaude, keepTell = AccountSwitcher.tell
            sw.findClaude = { nil }; AccountSwitcher.tell = { _ in }
            let st = SettingsState()
            st.open(profile: "main", addAccount: true)
            let goal = sw.waiting["main"]
            check("accounts: Settings opens on the profile's page with its Add an account… sign-in started at once: waiting, no account wanted, no form",
                  st.page == .profile("main") && goal.map { $0.adding && $0.wanted == nil && $0.origin == .settings } == true, "\(String(describing: goal))")
            st.open(profile: "main", addAccount: true)
            check("accounts: asked again while it is waited for (the menu, a double click) starts nothing second", sw.waiting["main"] == goal && sw.waiting.count == 1)
            spinUntil(10) { sw.waiting["main"] == nil }          // nothing to run: it drops itself
            st.open(profile: "main")
            check("accounts: opened without the ask starts no sign-in (a page opened on its own stays quiet)", st.page == .profile("main") && sw.waiting["main"] == nil)
            st.open(profile: "work", addAccount: true)
            check("accounts: a profile that isn't there has none to add to: its page opens, nothing starts", st.page == .profile("work") && sw.waiting.isEmpty)
            st.open(profile: SettingsWindow.addPage, addAccount: true)
            check("accounts: the Add a profile page has no such sign-in", st.page == .add && sw.waiting.isEmpty)
            st.open(profile: nil, addAccount: true)
            check("accounts: no profile, none", st.page == .general && sw.waiting.isEmpty)
            sw.drop("main"); sw.stop(folder: sampleFolder)
            sw.findClaude = keepFind; AccountSwitcher.tell = keepTell
        }
        // while a switch is waited for on the profile its rows are off, the other profile's are on
        let wait = accounts(waiting: ["main"])
        let wRows = wait.items.compactMap { kitRow($0.view) }.filter { !$0.row.isAdd }
        let wAdds = wait.items.compactMap { $0.view as? MenuAccountRowView }.filter { $0.row.isAdd }
        check("accounts waiting: Main's standby rows and Add an account… are off (items too), Work's is on",
              wRows.allSatisfy { !$0.row.enabled } && !wAdds[0].row.enabled && wAdds[1].row.enabled
              && wait.items.filter { kitRow($0.view) != nil && $0.view !== wAdds[1] }.allSatisfy { !$0.isEnabled } && wait.items.first { $0.view === wAdds[1] }?.isEnabled == true)
        wRows[0].standInMenuLit(true); wAdds[0].highlighted = true
        switchedTo = []; addedFor = []
        wRows[0].press(); wAdds[0].press(); _ = wRows[0].accessibilityPerformPress(); _ = wAdds[0].accessibilityPerformPress(); spin(0.1)
        check("accounts waiting: a dimmed row is never lit and does nothing, by click or VoiceOver", !wRows[0].lit && !wAdds[0].lit && switchedTo.isEmpty && addedFor.isEmpty, "\(switchedTo) \(addedFor)")
        QCStatusMenu.allowAddAccount = realAdd
    }

    // ── the chat's waiting note: its × only hides it; the sign-in keeps waiting ──────────────────────────────
    do {
        let goal = SwitchGoal(profileID: "main", profileName: "Main", folder: "~/.claude-sample", wantedKey: AccountKey(account: "u2"), wantedEmail: "kim@example.org",
                              fromKey: AccountKey(account: "u1"), fromEmail: "alex@example.com", origin: .chat)
        let waitingNote = QuickChatSwitchNotice.waiting(wanted: "kim@example.org")
        let m = QuickChatModel()
        var dropped = 0
        m.dropSwitch = { dropped += 1 }
        func height(_ m: QuickChatModel) -> CGFloat {
            let v = NSHostingView(rootView: QCSwitchView(notice: m.switchValue, privacy: .shared).frame(width: 440))
            return v.fittingSize.height
        }
        m.update(target: nil, level: nil, offer: nil, notice: waitingNote)
        check("waiting note: a sign-in is waited for, its note is shown (not hidden), with a height", m.switchWaiting && !m.waitingHidden && height(m) > 40, "\(height(m))")
        m.hideSwitchNote()
        check("waiting note: × hides it: hidden, the note draws nothing", m.waitingHidden && height(m) < 2, "\(height(m))")
        check("waiting note: …and hides only that: still waiting for the sign-in, nothing stopped or dropped", m.switchWaiting && m.switchNotice == waitingNote && dropped == 0)
        m.update(target: nil, level: nil, offer: nil, notice: waitingNote)
        check("waiting note: the same waiting note, seen again by a refresh, stays hidden", m.waitingHidden)
        m.showSwitchNote()
        check("waiting note: Show brings it back as it was", !m.waitingHidden && m.switchNotice == waitingNote && height(m) > 40)
        m.hideSwitchNote()
        let endedNote = QuickChatSwitchNotice.ended(SwitchEnded(goal: goal, reason: .timedOut))
        m.update(target: nil, level: nil, offer: nil, notice: endedNote)
        check("waiting note: when the switch ends the note comes back by itself, as the ended note", !m.waitingHidden && m.switchNotice == endedNote && height(m) > 40)
        m.hideSwitchNote()
        check("waiting note: × on a note that isn't a waiting one hides nothing", !m.waitingHidden)
        m.hideSwitchNote(); m.update(target: nil, level: nil, offer: nil, notice: nil)
        check("waiting note: nothing to wait for any more: not hidden, no note", !m.waitingHidden && m.switchNotice == nil)
        m.update(target: nil, level: nil, offer: nil, notice: waitingNote); m.hideSwitchNote()
        m.update(target: nil, level: nil, offer: nil, notice: .waiting(wanted: "lee@example.com"))
        check("waiting note: a new switch begun shows its note whatever was hidden before", !m.waitingHidden)
        m.hideSwitchNote(); m.forgetAccount()
        check("waiting note: another profile's chat starts with nothing hidden", !m.waitingHidden && m.switchNotice == nil)
        // an add (Add an account…) wants no account: its note draws with no address, and its ending is amber with Try again
        let addGoal = SwitchGoal(profileID: "main", profileName: "Main", folder: "~/.claude-sample", wantedKey: nil, wantedEmail: nil,
                                 fromKey: AccountKey(account: "u1"), fromEmail: "alex@example.com", origin: .settings)
        let addWaiting = QuickChatSwitchNotice.waiting(wanted: nil)
        m.accountNote = QCWords.isOn("Main", address: "ultra-1@example.com")
        m.update(target: nil, level: nil, offer: nil, notice: addWaiting)
        check("add note (chat): waiting for an add draws its note (no address) and clears the last line", m.switchWaiting && height(m) > 40 && m.accountNote == nil, "\(height(m))")
        let same = QuickChatSwitchNotice.ended(SwitchEnded(goal: addGoal, reason: .sameAccount(address: "alex@example.com")))
        m.update(target: nil, level: nil, offer: nil, notice: same)
        check("add note (chat): the account in use came back: its note is shown, with a height", m.switchNotice == same && height(m) > 40, "\(height(m))")
        m.update(target: nil, level: nil, offer: nil, notice: nil)
        // the picker's menu: a row that brings the note back, only while it is hidden
        let one: [(Profile, QuickChatLevel?)] = [(Profile(id: "main", name: "Main", folder: "~/.claude-sample"), nil)]
        var shown = 0
        let hiddenMenu = QCMenu.profiles(one, on: "main", address: { _ in nil }, showWaiting: { shown += 1 }, pick: { _ in }, add: {})
        let plainMenu = QCMenu.profiles(one, on: "main", address: { _ in nil }, pick: { _ in }, add: {})
        // (an attributed title is the item's title too: the grey "Show" follows the words)
        let waitRow = hiddenMenu.items.first { $0.title.hasPrefix("Waiting for the sign-in…") }
        check("waiting note: the picker's menu has 'Waiting for the sign-in…  Show' while it is hidden, first after the line, and not otherwise",
              waitRow != nil && waitRow?.attributedTitle?.string.hasSuffix("Show") == true && plainMenu.items.allSatisfy { !$0.title.hasPrefix("Waiting for the sign-in…") }
              && hiddenMenu.items.firstIndex { $0 === waitRow }.map { hiddenMenu.items[$0 - 1].isSeparatorItem } == true)
        if let r = waitRow, let a = r.action { NSApp.sendAction(a, to: r.target, from: r) }
        check("waiting note: choosing it brings the note back", shown == 1)
    }

    // ── a stale status line: "Main is on … now." goes when a new switch begins ─────────────────────────────
    do {
        let m = QuickChatModel()
        let line = QCWords.isOn("Main", address: "ultra-1@example.com")
        m.accountNote = line
        m.update(target: nil, level: nil, offer: nil, notice: nil)
        check("stale line: with no switch under way the line stays", m.accountNote != nil)
        m.update(target: nil, level: nil, offer: nil, notice: .waiting(wanted: "kim@example.org"))
        check("stale line: a new switch begins (waiting for its sign-in): the last one's line goes at once", m.accountNote == nil)
        m.accountNote = line
        m.update(target: nil, level: nil, offer: nil, notice: .waiting(wanted: "kim@example.org"))
        check("stale line: the same waiting note seen again changes nothing (the line is not the old one's)", m.accountNote != nil)
        m.update(target: nil, level: nil, offer: nil, notice: nil)
        m.accountNote = line
        m.update(target: nil, level: nil, offer: nil, notice: .waiting(wanted: "ultra-1@example.com"))
        check("stale line: a sign-in again (waiting for the account in use) clears it as well", m.accountNote == nil)
        m.accountNote = line
        m.update(target: nil, level: nil, offer: nil, notice: .waiting(wanted: "lee@example.com"))
        check("stale line: another switch begun over a waiting one clears it too", m.accountNote == nil)
        let g = SwitchGoal(profileID: "main", profileName: "Main", folder: "~/.claude-sample", wantedKey: AccountKey(account: "u2"), wantedEmail: "kim@example.org",
                           fromKey: AccountKey(account: "u1"), fromEmail: "a@example.com", origin: .chat)
        m.accountNote = line
        m.update(target: nil, level: nil, offer: nil, notice: .ended(SwitchEnded(goal: g, reason: .declined)))
        check("stale line: a switch that ended (its note shows) does not clear a line that is there", m.accountNote != nil)
    }
    pb.releaseGlobally()
}

// ── addresses in the chat's sentences: apart from the words, blurred at rest, masked as words ─────────
if part("window") {
    let a = "ultra-2@example.com", b = "ultra-3@example.com"
    let note = QCWords.isOn("Main", address: a)
    check("address words: the note holds the whole address apart from its words, and nothing else of it",
          note.addresses == [a] && note.pieces.map(\.text) == ["Main is on ", a, " now."] && note.pieces.map(\.isAddress) == [false, true, false])
    check("address words: as words (VoiceOver, checks) the address is masked, never in full",
          note.spoken == "Main is on \(AddressText.mask(a)) now." && !note.spoken.contains("ultra-2"))
    check("address words: no address known, no address piece", QCWords.isOn("Main", address: nil).addresses.isEmpty && QCWords.isOn("Main", address: nil).spoken == "Main is on another account now.")
    // the account notes the model makes carry the address apart
    let m = QuickChatModel()
    var t = QuickChatTarget(Profile(id: "main", name: "Main", folder: "~/.claude-sample"))
    t.email = a
    m.accountChanged(to: t)
    check("address words: the note after an account change carries the address apart, masked as words",
          m.accountNote?.addresses == [a] && m.accountNote?.spoken == "Main is on \(AddressText.mask(a)) now.", "\(String(describing: m.accountNote))")
    // the sign-in texts: both addresses apart, the punctuation stays glued to each so a line never starts with a comma
    let wrong = QCWords.text("Signed in as ") + .address(a) + .text(", not ") + .address(b) + .text(".")
    let tokens = QCSentence.tokens(wrong).map { $0.map(\.text).joined() }
    check("address words: the wrapping tokens keep each address with the punctuation after it",
          tokens == ["Signed", "in", "as", a + ",", "not", b + "."] && wrong.addresses == [a, b] && !wrong.spoken.contains("ultra-"), "\(tokens)")
    check("address words: the blur is at rest and gone while the address is shown (clicked)",
          BlurredAddress.blurRadius(size: 12.5, revealed: false) > 2 && BlurredAddress.blurRadius(size: 12.5, revealed: true) == 0)
    // drawn: the note with an address is as wide as the same sentence in plain text (the wrapping is unchanged), and its
    // address is not sharp (less edge energy than the plain one)
    func drawn(_ w: QCWords) -> (size: CGSize, edges: Double) {
        MainActor.assumeIsolated {
            let r = ImageRenderer(content: QCNote(words: w, privacy: .shared).environment(\.colorScheme, .dark).background(Color.black))
            r.scale = 2
            guard let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return (.zero, 0) }
            var e = 0.0
            func lum(_ x: Int, _ y: Int) -> Double { Double(rep.colorAt(x: x, y: y)?.usingColorSpace(.genericGray)?.whiteComponent ?? 0) }
            for y in 0..<rep.pixelsHigh { for x in 1..<rep.pixelsWide { e += abs(lum(x, y) - lum(x - 1, y)) } }
            return (img.size, e)
        }
    }
    let blurredDraw = drawn(note), sharpDraw = drawn(QCWords("Main is on \(a) now."))
    check("address chat: the note's address is drawn blurred at rest (less sharp than the plain text)",
          blurredDraw.edges > 0 && blurredDraw.edges < sharpDraw.edges * 0.8, "\(blurredDraw) \(sharpDraw)")
    // what is blurred is the stand-in, so the note is as wide as the plain sentence with the stand-in in the address's place
    let standDraw = drawn(QCWords("Main is on \(AddressText.standIn) now."))
    check("address chat: the note keeps its layout (as wide and as high as the plain sentence with the stand-in in its place)",
          abs(blurredDraw.size.width - standDraw.size.width) <= 2 && abs(blurredDraw.size.height - standDraw.size.height) <= 2, "\(blurredDraw.size) \(standDraw.size)")

    // the switch notes in Settings (waiting for the sign-in, and a wrong account with its keys) blur their addresses like the
    // chat's: with the blur on they are less sharp than with it off, and as wide and as high
    do {
        let g = SwitchGoal(profileID: "main", profileName: "Main", folder: "~/.claude", wantedKey: AccountKey(account: "u2"), wantedEmail: "kim@example.org",
                           fromKey: AccountKey(account: "u1"), fromEmail: "alex@example.com", origin: .settings)
        let ga = SwitchGoal(profileID: "main", profileName: "Main", folder: "~/.claude", wantedKey: nil, wantedEmail: nil,
                            fromKey: AccountKey(account: "u1"), fromEmail: "alex@example.com", origin: .settings)
        func look(_ v: SwitchNotice) -> (size: CGSize, edges: Double) {
            MainActor.assumeIsolated {
                let r = ImageRenderer(content: v.face(.std).frame(width: 520).background(Color.black))
                r.scale = 2
                guard let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return (.zero, 0) }
                var e = 0.0
                func lum(_ x: Int, _ y: Int) -> Double { Double(rep.colorAt(x: x, y: y)?.usingColorSpace(.genericGray)?.whiteComponent ?? 0) }
                for y in 0..<rep.pixelsHigh { for x in 1..<rep.pixelsWide { e += abs(lum(x, y) - lum(x - 1, y)) } }
                return (img.size, e)
            }
        }
        let notes: [(String, SwitchNotice)] = [
            ("waiting", SwitchNotice(waiting: g)),
            ("wrong account", SwitchNotice(ended: SwitchEnded(goal: g, reason: .wrongAccount(signedIn: "robin@example.net", alsoOn: "Work")))),
            ("wrong account, on no other profile (Keep B)", SwitchNotice(ended: SwitchEnded(goal: g, reason: .wrongAccount(signedIn: "robin@example.net", alsoOn: nil)))),
            ("signed in again", SwitchNotice(signedAgain: "robin@example.net")),
            // an add (no account wanted): its end notes name the accounts, their addresses blurred like the others'
            ("added", SwitchNotice(added: SwitchAdded(address: "kim@example.org", previous: "alex@example.com", wasOnStandby: false, alsoOn: nil))),
            ("added, back from standby", SwitchNotice(added: SwitchAdded(address: "kim@example.org", previous: "alex@example.com", wasOnStandby: true, alsoOn: "Work"))),
            ("added, the same account again", SwitchNotice(ended: SwitchEnded(goal: ga, reason: .sameAccount(address: "alex@example.com"))))]
        for (what, notice) in notes {
            AddressPrivacy.shared.apply(blur: true)
            let on = look(notice)
            AddressPrivacy.shared.apply(blur: false)
            let off = look(notice)
            AddressPrivacy.shared.apply(blur: true)
            check("settings note (\(what)): its addresses are drawn blurred at rest (less sharp than with Blur addresses off)",
                  on.edges > 0 && on.edges < off.edges * 0.99, "\(on) \(off)")
            // (the stand-in is a little wider than a usual address: at most a line more where the text wraps)
            check("settings note (\(what)): …and the note keeps its size", abs(on.size.width - off.size.width) <= 2 && abs(on.size.height - off.size.height) <= 20, "\(on.size) \(off.size)")
        }
    }

    // narrow: the note's two-line limit holds with the address among the words, and nothing overflows sideways
    func height(_ w: QCWords, limit: Int?, width: CGFloat) -> CGFloat {
        MainActor.assumeIsolated {
            let r = ImageRenderer(content: QCSentence(words: w, size: 12.5, color: QCColor.muted, lineLimit: limit, privacy: .shared).font(.system(size: 12.5)).frame(width: width, alignment: .leading))
            r.scale = 2
            return r.nsImage?.size.height ?? 0
        }
    }
    let plainWords = QCWords("Main is on \(a) now.")
    let plain2 = height(plainWords, limit: 2, width: 120), plain1 = height(plainWords, limit: 1, width: 120)
    let flow2 = height(note, limit: 2, width: 120), flowAll = height(note, limit: nil, width: 120)
    check("narrow: the sentence with an address stops at the note's two lines, as the plain text does (\(flow2) vs \(plain2))",
          plain2 > plain1 * 1.5 && abs(flow2 - plain2) <= 2 && flowAll > flow2 + 4, "\(plain1) \(plain2) \(flow2) \(flowAll)")
    let overflow: String? = MainActor.assumeIsolated {
        // the sentence offered 90 pt, over a blue field 150 pt wide: past its right edge (plus the blur's reach) nothing but blue
        let r = ImageRenderer(content: ZStack(alignment: .topLeading) {
            Color(.sRGB, red: 0, green: 0, blue: 1).frame(width: 150, height: 80)
            QCSentence(words: note, size: 12.5, color: QCColor.text, lineLimit: 2, privacy: .shared).font(.system(size: 12.5)).frame(width: 90, alignment: .leading)
        }.environment(\.colorScheme, .dark))
        r.scale = 2
        guard let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return "no picture" }
        // (the field's own colour as the picture holds it: read from its far corner, not assumed)
        guard let field = rep.colorAt(x: rep.pixelsWide - 1, y: rep.pixelsHigh - 1)?.usingColorSpace(.sRGB) else { return "no field" }
        for y in 0..<rep.pixelsHigh { for x in 220..<rep.pixelsWide {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            if abs(c.redComponent - field.redComponent) > 0.03 || abs(c.greenComponent - field.greenComponent) > 0.03 || abs(c.blueComponent - field.blueComponent) > 0.03 {
                return "pixel \(x),\(y) of \(rep.pixelsWide)x\(rep.pixelsHigh): \(c) vs \(field)"
            }
        } }
        return nil
    }
    check("narrow: an address wider than the line is cut at its width, never overflowing sideways", overflow == nil, overflow ?? "")

    // the switch question: its words never hold the address; it sits under them in an accessory, blurred until clicked
    let alert = AccountSwitcher.confirmAlert(Profile(id: "main", name: "Main", folder: "~/.claude"), email: "kim@example.org")
    check("alert: the message and the text name no address (\"this account\"), whole or masked",
          alert.messageText == "Switch Main to this account?" && !alert.messageText.contains("@") && !alert.informativeText.contains("@")
          && !alert.messageText.contains("•") && !alert.informativeText.contains("•") && alert.informativeText.contains("moves to this account"),
          "\(alert.messageText) | \(alert.informativeText)")
    check("alert: it says the browser must be signed in to claude.ai as this account, and to switch it there first if it's on another",
          alert.informativeText.hasSuffix(AccountBook.browserFirst) && alert.informativeText.contains("claude.ai")
          && alert.informativeText.contains("switch it there first"), alert.informativeText)
    check("alert: its buttons are Switch and Cancel", alert.buttons.map(\.title) == ["Switch", "Cancel"])
    if let label = alert.accessoryView as? AddressLabel {
        check("alert: the accessory holds the whole address for drawing, blurred at rest", label.address == "kim@example.org" && !label.revealed)
        check("alert: its accessibility label is the masked address", label.accessibilityLabel() == AddressText.mask("kim@example.org") && label.isAccessibilityElement())
        func look() -> Data? {
            guard let rep = label.bitmapImageRepForCachingDisplay(in: label.bounds) else { return nil }
            label.cacheDisplay(in: label.bounds, to: rep)
            return rep.tiffRepresentation
        }
        let rest = look()
        // the tracking area's own handlers, called with real enter and exit events: the pointer coming shows nothing
        func crossing(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.enterExitEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)
        }
        if let enter = crossing(.mouseEntered), let leave = crossing(.mouseExited) {
            label.mouseEntered(with: enter)
            check("alert: the pointer entering the address shows nothing (it is clicked, not hovered)", !label.revealed && look() == rest)
            label.click()
            check("alert: a click on the address makes it readable", label.revealed && look() != rest)
            label.click()
            check("alert: a second click blurs it again, as at rest", !label.revealed && look() == rest)
            label.click()
            label.mouseExited(with: leave)
            check("alert: the pointer leaving a shown address blurs it again, as at rest", !label.revealed && look() == rest)
        } else { check("alert: enter and exit events for the click checks", false) }
        // a modal alert delivers no enter and exit to the tracking area: the label follows the pointer's place by itself
        // (the alert's window here is a stand-in, never shown; the timer's own reading is `follow(inWindow:)`)
        let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.borderless], backing: .buffered, defer: true)
        host.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        host.contentView?.addSubview(label)
        label.frame.origin = NSPoint(x: 40, y: 50)
        let rest2 = look()
        let onIt = label.convert(NSPoint(x: label.bounds.midX, y: label.bounds.midY), to: nil)
        label.follow(inWindow: onIt)
        check("alert: with the pointer on the address (read from where it is) nothing shows without a click", !label.revealed && look() == rest2)
        label.click()
        label.follow(inWindow: onIt)
        check("alert: a clicked address stays readable while the pointer is on it", label.revealed && look() != rest2)
        label.follow(inWindow: label.convert(NSPoint(x: label.bounds.maxX + 30, y: label.bounds.midY), to: nil))
        check("alert: the pointer off the address blurs it again, as at rest", !label.revealed && look() == rest2)
        label.follow(inWindow: onIt)
        check("alert: …and the pointer coming back does not show it again", !label.revealed)
        label.click()
        label.follow(inWindow: nil)
        check("alert: no pointer at all blurs it too", !label.revealed)
        label.click()
        label.cutOff()
        label.follow(inWindow: onIt)
        check("alert: a cut-off reveal (focus lost, a menu tracking) stays hidden until the next click", !label.revealed)
        check("alert: the label asks its window for mouse moves", host.acceptsMouseMovedEvents)
        label.click()
        label.removeFromSuperview()
        check("alert: out of its window the address is blurred", !label.revealed)
    } else { check("alert: the address is in an accessory view", false) }

    // the pointer on an address shows nothing; a click shows it, a second click or the pointer leaving hides it. A reveal cut
    // short (the panel hidden under the pointer, a modal alert, the window covered) sends no mouse-exit: the revealed
    // address goes blurred again when the hover-ended count changes, and stays so until it is clicked anew
    var gate = AddressRevealGate()
    gate.sync(AddressPrivacy.shared.hoverEnded)
    check("click: the pointer resting on an address shows nothing", !gate.on && !gate.isOn(at: AddressPrivacy.shared.hoverEnded))
    gate.click()
    gate.sync(AddressPrivacy.shared.hoverEnded)
    check("click: a click on an address reveals it", gate.on && gate.isOn(at: AddressPrivacy.shared.hoverEnded))
    gate.click()
    check("click: a second click hides it", !gate.on)
    gate.click()
    gate.pointerLeft()
    check("click: the pointer leaving a shown address hides it", !gate.on)
    gate.click()
    let ended0 = AddressPrivacy.shared.hoverEnded
    let wasVisible = p.isVisible
    if !wasVisible { chat.open(); spin(0.2) }
    p.orderOut(nil)
    check("click: hiding the panel ends a reveal (the count moves)", AddressPrivacy.shared.hoverEnded > ended0, "\(ended0) \(AddressPrivacy.shared.hoverEnded)")
    check("click: …and the address is blurred again in the same update, though no exit came", !gate.isOn(at: AddressPrivacy.shared.hoverEnded))
    gate.sync(AddressPrivacy.shared.hoverEnded)
    check("click: …and the gate lets go of it", !gate.on)
    gate.sync(AddressPrivacy.shared.hoverEnded)
    check("click: …and it stays so until it is clicked again", !gate.on)
    gate.click()
    check("click: …when it is clicked, it reveals again", gate.on)
    if wasVisible { chat.open(); spin(0.2) }
    let ended1 = AddressPrivacy.shared.hoverEnded
    let keepAlert = AccountSwitcher.runAlert
    var asked = 0
    AccountSwitcher.runAlert = { _ in asked += 1; return .alertSecondButtonReturn }
    AccountSwitcher.shared.confirmAndSwitch(Profile(id: "main", name: "Main", folder: "~/.claude-sample"), key: AccountKey(account: "u2"), email: a, origin: .chat)
    AccountSwitcher.runAlert = keepAlert
    gate.sync(AddressPrivacy.shared.hoverEnded)
    check("click: the switch question closed (Cancel) ends a reveal and begins no switch",
          asked == 1 && AddressPrivacy.shared.hoverEnded > ended1 && !gate.on && AccountSwitcher.shared.waiting["main"] == nil, "\(asked) \(ended1) \(AddressPrivacy.shared.hoverEnded)")

    // Settings ▸ Blur addresses: on by default, a key missing or wrong is on; off draws every address in full and sharp
    check("blur setting: on by default, and when the key is missing or not a Bool",
          QuickChatSettings().blurAddresses && AddressPrivacy.shared.blur
          && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data("{}".utf8)))?.blurAddresses == true
          && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data(#"{"blurAddresses":false}"#.utf8)))?.blurAddresses == false
          && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data(#"{"blurAddresses":"no"}"#.utf8)))?.blurAddresses == true)
    let offRow = QCProfileMenuRow(title: "Main", detail: "week 40%", dot: nil, on: true, address: a, pick: {})
    check("blur setting: on, the picker row's address is blurred at rest and the words are masked",
          !offRow.sharp && BlurredAddress.blurRadius(size: 12.5, revealed: false, blur: AddressPrivacy.shared.blur) > 2 && note.spoken.contains(AddressText.mask(a)))
    var offSettings = QuickChatSettings(); offSettings.blurAddresses = false
    AddressPrivacy.shared.apply(offSettings)
    check("blur setting: off, the picker row draws the full address sharp at rest", offRow.sharp && !offRow.revealed)
    check("blur setting: off, the blur radius is none even at rest", BlurredAddress.blurRadius(size: 12.5, revealed: false, blur: AddressPrivacy.shared.blur) == 0)
    check("blur setting: off, the words hold the full address (no mask)", note.spoken == "Main is on \(a) now." && wrong.spoken.contains(a) && wrong.spoken.contains(b) && !wrong.spoken.contains("•"))
    let offDraw = drawn(note)
    check("blur setting: off, the note draws the address sharp (as the plain sentence) at the same size",
          abs(offDraw.edges - sharpDraw.edges) < sharpDraw.edges * 0.02 && abs(offDraw.size.width - sharpDraw.size.width) <= 1 && abs(offDraw.size.height - sharpDraw.size.height) <= 1,
          "\(offDraw) \(sharpDraw)")
    let offAlert = AccountSwitcher.confirmAlert(Profile(id: "main", name: "Main", folder: "~/.claude"), email: "kim@example.org")
    if let label = offAlert.accessoryView as? AddressLabel {
        check("blur setting: off, the alert's address is drawn sharp at rest, its label is the full address",
              label.sharp && !label.revealed && label.accessibilityLabel() == "kim@example.org")
        label.click()
        check("blur setting: off, a click on the alert's address has nothing to show (no reveal handling)", !label.revealed && label.sharp)
    } else { check("blur setting: off, the alert still has its address accessory", false) }
    let button = QCButton(title: "Switch to ", address: a, after: "…", privacy: .shared) {}
    check("blur setting: off, the button's address is not blurred", BlurredAddress.blurRadius(size: 12.5, revealed: false, blur: AddressPrivacy.shared.blur) == 0 && button.address == a)
    AddressPrivacy.shared.apply(QuickChatSettings())
    check("blur setting: on again, blurred at rest and masked as words",
          !offRow.sharp && note.spoken == "Main is on \(AddressText.mask(a)) now." && drawn(note).edges < sharpDraw.edges * 0.8)
}

// ── the mic button: macOS Dictation into OUR field, cl_quick never activated (stand-ins for Dictation: no real one
// starts here) ─────────────────────────────────────────────────────────────────────────────────────────────────────────
if part("window") {
    if !p.isVisible { chat.open(); spin() }
    let keep = (send: QCDictation.send, handles: QCDictation.handles, isOff: QCDictation.isOff)
    var sent: [(Selector, AnyObject?)] = []
    var off = false
    // the real routing first, without performing anything: the field doesn't take startDictation:, the app does (so a
    // send to the field goes up the key window's chain to NSApplication); the field's text input context takes every
    // stop step (sent to it alone)
    p.focusField()
    if let f = p.firstResponder as? QCTextView {
        check("mic: the field passes startDictation: up the chain, the app takes it",
              !f.responds(to: QCDictation.start) && NSApp.responds(to: QCDictation.start) && keep.handles(QCDictation.start, f))
        let ctx = f.inputContext
        let missing = QCDictation.stopSteps.filter { ctx?.responds(to: $0) != true }.map { "\($0)" }
        check("mic: the field's text input context takes every stop step (\(QCDictation.stopSteps.count))", ctx != nil && missing.isEmpty, "\(missing)")
    } else { check("mic: the field has the keyboard", false) }
    QCDictation.send = { sel, target in sent.append((sel, target)); return true }
    QCDictation.handles = { _, _ in true }
    QCDictation.isOff = { off }
    /// The sends since `from`, as selectors; whether they are exactly the stop steps, each to the field's input context.
    func stopped(since from: Int, field: QCTextView?) -> Bool {
        let tail = sent.dropFirst(from)
        return tail.map(\.0) == QCDictation.stopSteps && tail.allSatisfy { $0.1 != nil && $0.1 === field?.inputContext }
    }
    func steps(since from: Int) -> String { "\(sent.dropFirst(from).map { "\($0.0)" })" }
    /// After a press that may start Dictation. The start is dispatched to the main queue's next turn
    /// (QuickChat.startDictation), and on a slow machine that turn comes after a fixed spin: the start then landed in a
    /// later check, or never (the panel hidden meanwhile). The block queued here runs after it, so when it has run, the
    /// start has been sent or given up.
    func started() { nextTurn("the main queue's turn after a press") }
    let neverToggled = { sent.allSatisfy { $0.0 != QCDictation.stop } && sent.filter { $0.0 == QCDictation.start }.allSatisfy { $0.1 is QCTextView } }
    defer { QCDictation.send = keep.send; QCDictation.handles = keep.handles; QCDictation.isOff = keep.isOff }
    let m = chat.model

    // a control: no press on it moves the window
    if let mic = QCStepTargets.shared.marks["mic"] {
        let H = p.frame.height
        let pts = stride(from: mic.minX + 1, through: mic.maxX - 1, by: 3).flatMap { x in [NSPoint(x: x, y: H - mic.midY), NSPoint(x: x, y: H - mic.minY - 1)] }
        check("mic: no press on it moves the window (\(pts.count) points)", pts.allSatisfy { QCDragView.surface(at: $0, in: p) == nil })
        if let s = QCStepTargets.shared.marks["send"] { check("mic: just left of Send, as tall", mic.maxX <= s.minX && s.minX - mic.maxX <= 8 && abs(mic.height - s.height) < 0.5, "\(mic) \(s)") }
    } else { check("mic: drawn", false) }

    // a click: the panel takes the keyboard without activating cl_quick, the field is first responder, Dictation is
    // started for that field
    p.makeFirstResponder(nil)
    m.dictate(true)
    check("mic: Dictation starts on the next turn, once the panel has the keyboard (nothing at once)", sent.isEmpty)
    started()
    let field = p.firstResponder as? QCTextView
    check("mic: a click makes the panel key and the field its first responder", p.isKeyWindow && field != nil)
    check("mic: and starts Dictation for that field", sent.count == 1 && sent[0].0 == QCDictation.start && sent[0].1 === field && m.dictation == .starting,
          "\(sent.map { "\($0.0)" })")
    // a click again: Dictation's marked text is committed (the words stay), then the field's input context ends it
    // (discard, its own stop, deactivate, activate); never the app's stopDictation: (a toggle) or the start action
    if let tv = field {
        tv.setMarkedText("said so far", selectedRange: NSRange(location: 11, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    var n = sent.count
    m.dictate(false)
    check("mic: a second click commits Dictation's marked text, the words stay in the field",
          field?.hasMarkedText() == false && m.field.hasSuffix("said so far"), "\(m.field.debugDescription)")
    check("mic: and ends Dictation in the field's input context, step by step", stopped(since: n, field: field) && m.dictation == .off, steps(since: n))
    check("mic: the field still has the keyboard after, the panel still key", p.isKeyWindow && p.firstResponder === field && field != nil)
    // a state gone stale (Dictation ended by Esc or the Dictation key): the same steps, each harmless when it has ended;
    // nothing that could start it again
    n = sent.count
    m.dictation = .on; m.dictate(false)
    check("mic: a stale state ends with the same steps, never a start or the app's toggle", stopped(since: n, field: field) && neverToggled() && m.dictation == .off,
          steps(since: n))
    // the panel not key (the keyboard elsewhere): the context ends the session but doesn't take the keyboard back
    n = sent.count
    p.quietKey = false
    m.dictation = .on; m.dictate(false)
    check("mic: not key, the context doesn't take the keyboard back (no activate)",
          sent.dropFirst(n).map(\.0) == QCDictation.stopSteps.filter { $0 != QCDictation.activate }, steps(since: n))
    p.makeKey(); spin(0.1)
    // Dictation started with macOS's own shortcut (the button's state off): marked text in the field ends it the same way
    if let tv = p.firstResponder as? QCTextView {
        tv.setMarkedText("shortcut words", selectedRange: NSRange(location: 14, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        n = sent.count
        m.dictate(false)
        check("mic: marked text alone (an input method's composition) is left alone: nothing ended", sent.count == n && tv.hasMarkedText(), steps(since: n))
        chat.dictationStopped = .distantPast
        chat.dictationWatch.entered(Notification(name: QCDictationWatch.enterName))
        m.dictate(false)
        check("mic: marked text with the button off and an enter notice (macOS's shortcut): committed and ended",
              !tv.hasMarkedText() && m.field.hasSuffix("shortcut words") && stopped(since: n, field: tv), steps(since: n))
    } else { check("mic: the field has the keyboard (shortcut)", false) }
    // the button off and no marked text: nothing to end, nothing sent
    n = sent.count
    m.dictate(false)
    check("mic: off with nothing running sends nothing", sent.count == n)
    m.field = ""
    // the panel giving up the keyboard: Dictation has ended with it
    m.dictate(true); started()
    p.onKeyLost()
    check("mic: the panel losing the keyboard ends the starting state", m.dictation == .off)
    // Dictation ended by macOS (its floating mic clicked, Esc, the Dictation key, a timeout): DictationIM's exit notice
    // turns the button off, and only that (nothing sent: a wrong notice must not stop a Dictation still running)
    do {
        let exit = Notification(name: QCDictationWatch.exitName)
        let wasGrace = QuickChat.exitGrace
        check("mic: the watch listens for DictationIM's exit notice (not in the checks: they post it themselves)",
              QCDictationWatch.exitName.rawValue == "DictationIMNotificationDidExitDictationMode")
        m.dictate(true); started()
        n = sent.count
        chat.dictationWatch.exited(exit)
        check("mic: an exit notice right after the button started it is an earlier Dictation's: the state stays starting",
              m.dictation == .starting && sent.count == n)
        QuickChat.exitGrace = 0
        chat.dictationWatch.exited(exit)
        check("mic: Dictation ended by macOS turns the button off, sends nothing", m.dictation == .off && sent.count == n, steps(since: n))
        chat.dictationWatch.exited(exit)
        check("mic: an exit notice with the button off changes nothing", m.dictation == .off && sent.count == n)
        var hops = 0
        m.dictation = .on
        DispatchQueue.global().async { chat.dictationWatch.exited(exit) }
        while m.dictation != .off && hops < 50 { spin(0.02); hops += 1 }
        check("mic: an exit notice off the main thread reaches the button on it", m.dictation == .off, "\(hops)")
        QuickChat.exitGrace = wasGrace
    }
    // the three states: starting until macOS's enter notice, on after it (a click or not), off after an exit; 3 s without
    // an enter notice is a quiet line, and a late one still turns it on
    do {
        let enter = Notification(name: QCDictationWatch.enterName), exit = Notification(name: QCDictationWatch.exitName)
        let wasGrace = QuickChat.exitGrace, wasTimeout = QuickChat.startTimeout
        QuickChat.exitGrace = 0
        p.makeKey(); p.focusField(); spin(0.1)
        m.dictationNote = nil
        check("mic: the timeout is 3 s", wasTimeout == 3)
        m.dictate(true); started()
        check("mic: a start shows starting, which is not yet Dictation for Return", m.dictation == .starting && !m.isDictationActive)
        chat.dictationWatch.entered(enter)
        check("mic: the enter notice turns starting on", m.dictation == .on && m.isDictationActive)
        chat.dictationWatch.exited(exit)
        check("mic: an exit notice turns on off", m.dictation == .off && !m.isDictationActive)
        chat.dictationWatch.entered(enter)
        check("mic: Dictation started by macOS's shortcut or the Dictation key turns the button on, no click", m.dictation == .on)
        chat.dictationWatch.exited(exit)
        m.dictate(true); started()
        chat.dictationWatch.exited(exit)
        check("mic: an exit notice turns starting off", m.dictation == .off)
        p.quietKey = false
        chat.dictationWatch.entered(enter)
        check("mic: an enter notice while the panel is not key (Dictation elsewhere) is not counted", m.dictation == .off)
        p.makeKey(); p.focusField(); spin(0.1)
        // a click, or ⌘D, while starting cancels: it stops as off does
        m.dictate(true); started()
        var n = sent.count
        let cf = p.firstResponder as? QCTextView
        m.dictate(false)
        check("mic: a click while starting cancels, with the same steps as off", m.dictation == .off && stopped(since: n, field: cf), steps(since: n))
        m.dictate(true); started()
        n = sent.count
        m.toggleDictation()
        started()          // a start it had dispatched would have been sent by now
        check("mic: ⌘D while starting cancels too, starts nothing", m.dictation == .off && stopped(since: n, field: p.firstResponder as? QCTextView) && neverToggled(), steps(since: n))
        // no enter notice in time: off, one quiet line; a late enter turns it on and takes the line away
        QuickChat.startTimeout = 0.2
        m.dictate(true); started()
        check("mic: before the timeout it is still starting, no line", m.dictation == .starting && m.dictationNote == nil)
        spinFor("the start's timeout", 4) { m.dictation != .starting }
        check("mic: no enter notice in time: off, and \"Dictation didn't start.\"", m.dictation == .off && m.dictationNote == "Dictation didn't start.", "\(m.dictationNote ?? "nil")")
        chat.dictationWatch.entered(enter)
        check("mic: a late enter notice turns it on and takes the line away", m.dictation == .on && m.dictationNote == nil)
        chat.dictationWatch.exited(exit)
        // an enter notice in time cancels the timeout
        m.dictate(true); started()
        chat.dictationWatch.entered(enter)
        spin(0.4)
        check("mic: an enter notice in time cancels the timeout", m.dictation == .on && m.dictationNote == nil)
        chat.dictationWatch.exited(exit)
        // the panel losing the keyboard cancels it too
        m.dictate(true); started()
        p.onKeyLost()
        spin(0.4)
        check("mic: the keyboard lost cancels the timeout: off, no line", m.dictation == .off && m.dictationNote == nil)
        QuickChat.startTimeout = wasTimeout

        // the exit grace holds only while starting: once on, any exit turns it off at once
        QuickChat.exitGrace = 0.5
        m.dictate(true); started()
        chat.dictationWatch.entered(enter)
        chat.dictationWatch.exited(exit)
        check("mic: once on, an exit notice right after the enter turns it off (no grace)", m.dictation == .off)
        // an enter notice right after our own stop is the stopped Dictation's late one: ignored; later ones count
        m.dictate(true); started()
        chat.dictationWatch.entered(enter)
        m.dictate(false)
        chat.dictationWatch.entered(enter)
        check("mic: an enter notice within the grace after our own stop does not turn it back on", m.dictation == .off)
        chat.dictationStopped = Date().addingTimeInterval(-1)
        chat.dictationWatch.entered(enter)
        check("mic: an enter notice after that grace turns it on", m.dictation == .on)
        chat.dictationWatch.exited(exit)
        QuickChat.exitGrace = 0

        // the field's input source becoming Dictation's also says Dictation listens: a look shortly after the start...
        let wasSource = QCDictation.inputSource, wasLook = QuickChat.sourceLook
        m.dictate(true); started()
        QCDictation.inputSource = { _ in QCDictation.sourceID }
        check("mic: starting stays starting until the look", m.dictation == .starting)
        spinFor("the look at the input source", 2) { m.dictation != .starting }          // under the 3 s timeout, which looks too
        check("mic: the input source turning Dictation's (no enter notice) turns starting on, no line", m.dictation == .on && m.dictationNote == nil)
        QCDictation.inputSource = wasSource
        chat.dictationWatch.exited(exit)
        // ...and one before the timeout says "didn't start"
        QuickChat.sourceLook = 5; QuickChat.startTimeout = 0.3
        m.dictate(true); started()
        QCDictation.inputSource = { _ in QCDictation.sourceID }
        spinFor("the timeout's own look at the input source", 4) { m.dictation != .starting }          // under the 5 s look
        check("mic: at the timeout, Dictation's input source means on, not \"didn't start\"", m.dictation == .on && m.dictationNote == nil)
        QCDictation.inputSource = wasSource
        chat.dictationWatch.exited(exit)
        m.dictate(true); started()
        spinFor("the start's timeout with another input source", 4) { m.dictation != .starting }
        check("mic: at the timeout with another input source it still says it didn't start", m.dictation == .off && m.dictationNote == QCDictation.timeoutWords)
        m.dictationNote = nil
        QuickChat.sourceLook = wasLook
        QuickChat.startTimeout = wasTimeout
        QuickChat.exitGrace = wasGrace
        p.makeKey(); p.focusField(); spin(0.1)
    }
    // a new chat or hiding stops it too
    m.dictate(true); started(); n = sent.count
    let chatField = p.firstResponder as? QCTextView
    m.newChat(keepField: true)
    check("mic: a new chat stops Dictation", stopped(since: n, field: chatField) && m.dictation == .off, steps(since: n))
    // the new chat swapped the chat for the bar: SwiftUI remakes the field on a later layout pass (later on a loaded or
    // virtual machine, as a CI runner is), so wait until the field with the keyboard is the new one before Dictation starts
    // for it, or the field it started for goes
    spinFor("the bar's new field to take the keyboard after the new chat") { p.focusField(); return (p.firstResponder as? QCTextView).map { $0 !== chatField } ?? false }
    spin(0.1)
    m.dictate(true); started(); n = sent.count
    let hidField = p.firstResponder as? QCTextView
    chat.hide(); spin(0.1)
    check("mic: hiding stops Dictation (before the panel goes)", stopped(since: n, field: hidField) && m.dictation == .off && !p.isVisible, steps(since: n))
    chat.open(); spin()
    // a start nothing takes: the button doesn't stay silent
    let wasSend = QCDictation.send
    QCDictation.send = { _, _ in false }
    m.dictate(true); started()
    check("mic: a start nothing takes says so", m.dictation == .off && m.dictationNote == QCDictation.failedWords)
    QCDictation.send = wasSend; m.dictationNote = nil
    // Dictation off in macOS: one line saying where to turn it on, once a run; nothing is started
    let before = sent.count
    off = true
    m.dictate(true)
    check("mic: Dictation off says where to turn it on, starts nothing", m.dictationNote == QCDictation.offWords && m.dictation == .off && sent.count == before)
    m.dictationNote = nil
    m.dictate(true)
    check("mic: and says it once a run", m.dictationNote == nil && sent.count == before)
    off = false

    // ⌘D: the mic button from the keyboard, on and off (the same QCDictation seams; no real Dictation starts)
    do {
        func cmdD(_ ch: String = "d", _ code: UInt16 = 2, _ flags: NSEvent.ModifierFlags = .command) -> Bool {
            guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: p.windowNumber,
                                           context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code) else { return false }
            return p.performKeyEquivalent(with: e)
        }
        m.dictationNote = nil; m.field = ""
        p.makeKey(); p.focusField(); spin(0.1)
        var n = sent.count
        let taken = cmdD()
        started()
        check("⌘D: starts Dictation like the mic button (the key is taken, begin sent to the field, the button starting)",
              taken && sent.count == n + 1 && sent[n].0 == QCDictation.start && sent[n].1 is QCTextView && m.dictation == .starting, steps(since: n))
        n = sent.count
        let field = p.firstResponder as? QCTextView
        let takenOff = cmdD()
        check("⌘D: again stops it through the same steps, the button off, nothing toggled",
              takenOff && stopped(since: n, field: field) && m.dictation == .off && neverToggled(), steps(since: n))

        // a Cyrillic layout: the D key gives "в", the shortcut stays on the key's place
        p.makeKey(); p.focusField(); spin(0.1)
        n = sent.count
        let cyr = cmdD("в")
        started()
        check("⌘D: on a Cyrillic layout (в on kVK_ANSI_D) starts Dictation",
              cyr && sent.count == n + 1 && sent[n].0 == QCDictation.start && m.dictation == .starting, steps(since: n))
        n = sent.count
        let cyrOff = cmdD("в")
        check("⌘D: and stops it", cyrOff && stopped(since: n, field: p.firstResponder as? QCTextView) && m.dictation == .off, steps(since: n))

        // not ⌘⇧D, ⌥⌘D, ⌃⌘D
        n = sent.count
        _ = cmdD("d", 2, [.command, .shift]); _ = cmdD("d", 2, [.command, .option]); _ = cmdD("d", 2, [.command, .control])
        started()
        check("⌘D: ⌘⇧D, ⌥⌘D and ⌃⌘D are left alone", sent.count == n && m.dictation == .off, steps(since: n))

        // The start waits for the main queue's next turn. On a busy main thread the person can be quicker than that
        // turn: nothing runs between the presses here, which holds the start back without depending on the machine.
        // Whatever they do then to stop it, the microphone must not start afterwards.
        func heldBack(_ what: String, _ presses: () -> Void) {
            p.makeKey(); p.focusField(); spin(0.1)
            let n = sent.count
            presses()
            started()
            check("mic: with the start held back, \(what): Dictation does not start, the button is off",
                  !sent.dropFirst(n).contains { $0.0 == QCDictation.start } && m.dictation == .off && neverToggled(), "\(m.dictation) \(steps(since: n))")
            m.dictate(false)
        }
        p.makeKey(); p.focusField(); spin(0.1)
        n = sent.count
        _ = cmdD()
        check("mic: with the start held back, one press shows starting at once, nothing sent yet", m.dictation == .starting && sent.count == n, "\(m.dictation) \(steps(since: n))")
        chat.dictationWatch.exited(Notification(name: QCDictationWatch.exitName))
        check("mic: …an exit notice before it is sent is an earlier Dictation's", m.dictation == .starting)
        started()
        check("mic: …and it then starts, once", sent.dropFirst(n).map(\.0) == [QCDictation.start] && m.dictation == .starting, "\(m.dictation) \(steps(since: n))")
        m.dictate(false)
        heldBack("⌘D twice (or its repeat)") { _ = cmdD(); _ = cmdD() }
        heldBack("the mic button twice") { m.dictate(m.dictation == .off); m.dictate(m.dictation == .off) }
        heldBack("the panel hidden and opened again") { _ = cmdD(); chat.hide(); chat.open() }
        heldBack("the keyboard gone and back") { _ = cmdD(); p.onKeyLost() }
        heldBack("a new chat") { _ = cmdD(); m.newChat(keepField: true) }
        // …and for good: a notice that turns the button on before that turn doesn't bring the lost start back
        p.makeKey(); p.focusField(); spin(0.1)
        n = sent.count
        _ = cmdD(); p.onKeyLost()
        chat.dictationStopped = .distantPast
        chat.dictationWatch.entered(Notification(name: QCDictationWatch.enterName))
        started()
        check("mic: with the start held back, the keyboard lost and then an enter notice: the lost start stays given up",
              m.dictation == .on && !sent.dropFirst(n).contains { $0.0 == QCDictation.start }, "\(m.dictation) \(steps(since: n))")
        m.dictate(false)
        p.makeKey(); p.focusField(); spin(0.1)

        // Dictation started with macOS's own shortcut (an enter notice, the button off): ⌘D stops it
        p.makeKey(); p.focusField(); spin(0.1)
        m.dictation = .off
        chat.dictationStopped = .distantPast
        chat.dictationWatch.entered(Notification(name: QCDictationWatch.enterName))
        check("⌘D: the enter notice turned the button on, though nobody clicked", m.dictation == .on)
        n = sent.count
        let noticed = cmdD()
        check("⌘D: with a dictation enter notice set stops it (the button was off), starts nothing",
              noticed && stopped(since: n, field: p.firstResponder as? QCTextView) && m.dictation == .off, steps(since: n))

        // Dictation off in System Settings: the mic button's one line, nothing started
        off = true
        chat.dictationOffSaid = false; m.dictationNote = nil
        n = sent.count
        let offKey = cmdD()
        started()
        check("⌘D: with Dictation off in System Settings shows the note and starts nothing",
              offKey && m.dictationNote == QCDictation.offWords && m.dictation == .off && sent.count == n, steps(since: n))
        off = true; m.dictationNote = nil; chat.dictationOffSaid = true     // as the checks after this one found it
    }

    // Return while Dictation runs: by default the first Return ends it and shows the transcript (nothing sent), the next
    // sends; "sends at once" is the old behaviour; typing always sends at once
    do {
        check("return: shows the transcript first by default, also when the key is missing from settings.json",
              QuickChatSettings().dictationReturn == .showFirst
              && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data("{}".utf8)))?.dictationReturn == .showFirst
              && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data(#"{"dictationReturn":"sendAtOnce"}"#.utf8)))?.dictationReturn == .sendAtOnce)
        let wasDefaults = m.defaults
        var s = QuickChatSettings()
        m.defaults = { s }
        func fresh() { m.newChat(); m.turns = [oneTurn()]; spin(0.2) }
        func tvNow() -> QCTextView? { p.firstResponder as? QCTextView }

        fresh(); m.field = "typed"; m.submit(marked: false)
        check("return: typing sends at once", m.turns.count == 2 && m.field.isEmpty, "\(m.turns.count) \(m.field.debugDescription)")

        fresh(); m.field = "dictated words"; m.dictation = .on
        let n0 = sent.count
        m.submit(marked: false)
        check("return: Dictation running, the first Return ends it and keeps the transcript in the field, nothing sent",
              m.turns.count == 1 && m.field == "dictated words" && m.dictation == .off && stopped(since: n0, field: tvNow()),
              "\(m.turns.count) \(m.field.debugDescription) \(m.dictation) \(steps(since: n0))")
        m.submit(marked: false)
        check("return: the next Return sends it", m.turns.count == 2 && m.field.isEmpty, "\(m.turns.count) \(m.field.debugDescription)")
        // starting is not Dictation yet, so nothing has been dictated: the Return sends at once and cancels the start
        fresh(); m.field = "typed while starting"; m.dictation = .starting
        m.submit(marked: false)
        check("return: while starting nothing is dictated yet, so Return sends at once (no hold) and cancels the start",
              m.turns.count == 2 && m.field.isEmpty && m.dictation == .off && !m.returnHeld, "\(m.turns.count) \(m.field.debugDescription)")

        // the operator's case: Dictation running with its last words still marked; the first Return commits them, ends
        // Dictation in the field's input context, keeps the panel key and the field focused, and sends nothing
        fresh(); p.focusField(); spin(0.1)
        if let tv = tvNow() {
            tv.setMarkedText("still provisional", selectedRange: NSRange(location: 17, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            m.dictation = .on
            let n2 = sent.count
            m.submit(marked: tv.hasMarkedText())
            check("return: the first Return commits the marked words, ends Dictation step by step, sends nothing",
                  m.turns.count == 1 && !tv.hasMarkedText() && m.field == "still provisional" && m.dictation == .off && stopped(since: n2, field: tv),
                  "\(m.turns.count) \(m.field.debugDescription) \(steps(since: n2))")
            check("return: and the field keeps the keyboard, the panel key, the caret after the words",
                  p.isKeyWindow && p.firstResponder === tv && tv.selectedRange() == NSRange(location: 17, length: 0), "\(tv.selectedRange())")
            m.submit(marked: tv.hasMarkedText())
            check("return: the next Return sends the dictated words", m.turns.count == 2 && m.field.isEmpty, "\(m.turns.count) \(m.field.debugDescription)")
        } else { check("return: the field has the keyboard (marked)", false) }

        // Dictation started with macOS's own shortcut: the mic button doesn't know; DictationIM's enter notice does
        fresh(); p.focusField(); spin(0.1)
        if let tv = tvNow() {
            tv.setMarkedText("provisional words", selectedRange: NSRange(location: 17, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            let enter = Notification(name: QCDictationWatch.enterName), exit = Notification(name: QCDictationWatch.exitName)
            check("return: the watch listens for DictationIM's enter notice too",
                  QCDictationWatch.enterName.rawValue == "DictationIMNotificationDidEnterDictationMode")
            check("return: marked text alone is not Dictation", !m.isDictationActive && m.dictation == .off)
            chat.dictationStopped = .distantPast
            chat.dictationWatch.entered(enter)
            check("return: an enter notice makes Dictation active, and the button on", m.isDictationActive && m.dictation == .on)
            chat.dictationWatch.exited(exit)
            check("return: an exit notice ends it again", !m.isDictationActive && m.dictation == .off)
            chat.dictationWatch.entered(enter)
            p.onKeyLost()
            check("return: the panel losing the keyboard forgets the notice", m.dictation == .off)
            chat.dictationWatch.entered(enter)
            let n1 = sent.count
            m.submit(marked: tv.hasMarkedText())
            check("return: marked text with an enter notice (macOS's shortcut) ends Dictation and sends nothing",
                  m.turns.count == 1 && stopped(since: n1, field: tv) && m.field == "provisional words" && !tv.hasMarkedText() && m.dictation == .off,
                  "\(m.turns.count) \(steps(since: n1)) \(m.field.debugDescription)")
            m.submit(marked: false)
            check("return: and the next Return sends", m.turns.count == 2 && m.field.isEmpty, "\(m.turns.count) \(m.field.debugDescription)")
        } else { check("return: the field has the keyboard", false) }

        // Dictation known by the field's input source alone (no button, no notice)
        fresh(); p.focusField(); spin(0.1)
        if let tv = tvNow() {
            let wasSource = QCDictation.inputSource
            QCDictation.inputSource = { _ in QCDictation.sourceID }
            tv.setMarkedText("by source", selectedRange: NSRange(location: 9, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            let n1 = sent.count
            check("return: Dictation's input source (com.apple.inputmethod.ironwood) makes Dictation active", QCDictation.sourceID == "com.apple.inputmethod.ironwood" && m.isDictationActive && m.dictation == .off)
            m.submit(marked: tv.hasMarkedText())
            check("return: marked text with Dictation's input source ends Dictation and sends nothing",
                  m.turns.count == 1 && stopped(since: n1, field: tv) && m.field == "by source" && !tv.hasMarkedText(), "\(m.turns.count) \(steps(since: n1))")
            QCDictation.inputSource = wasSource
        } else { check("return: the field has the keyboard (source)", false) }

        // an input method composing (Korean, Japanese…): marked text, its own input source, no Dictation. Return only
        // commits the composition: nothing sent, no stop step, no held Return, the Dictation state untouched
        for source in ["com.apple.inputmethod.Korean.2SetKorean", "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese", "com.apple.keylayout.US"] {
            fresh(); p.focusField(); spin(0.1)
            if let tv = tvNow() {
                let wasSource = QCDictation.inputSource
                QCDictation.inputSource = { _ in source }
                tv.setMarkedText("한", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
                let n1 = sent.count
                m.submit(marked: tv.hasMarkedText())
                check("return: marked text of \(source) is not Dictation's: committed, nothing sent, no stop step, no held Return",
                      m.turns.count == 1 && sent.count == n1 && !m.returnHeld && !tv.hasMarkedText() && m.field == "한" && m.dictation == .off,
                      "\(m.turns.count) \(steps(since: n1)) \(m.returnHeld) \(m.field.debugDescription)")
                m.submit(marked: false)
                check("return: and the next Return sends (\(source))", m.turns.count == 2 && m.field.isEmpty && sent.count == n1, "\(m.turns.count) \(m.field.debugDescription)")
                QCDictation.inputSource = wasSource
            } else { check("return: the field has the keyboard (IME)", false) }
        }
        // "sends at once" leaves an input method's Return alone too
        do {
            var once = QuickChatSettings(); once.dictationReturn = .sendAtOnce
            let was = m.defaults
            m.defaults = { once }
            fresh(); p.focusField(); spin(0.1)
            if let tv = tvNow() {
                tv.setMarkedText("あ", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
                let n1 = sent.count
                m.submit(marked: tv.hasMarkedText())
                check("return: \"sends at once\": an input method's marked text is still only committed", m.turns.count == 1 && sent.count == n1 && !tv.hasMarkedText() && m.field == "あ")
            } else { check("return: the field has the keyboard (IME, at once)", false) }
            m.defaults = was
        }

        s.dictationReturn = .sendAtOnce
        fresh(); m.field = "dictated words"; m.dictation = .on
        m.submit(marked: false)
        check("return: \"sends at once\": Return ends Dictation and sends the transcript in one go",
              m.turns.count == 2 && m.field.isEmpty && m.dictation == .off && sent.last?.0 == QCDictation.activate && neverToggled(),
              "\(m.turns.count) \(m.field.debugDescription)")
        fresh(); m.field = "typed"; m.submit(marked: false)
        check("return: \"sends at once\": typing sends at once too", m.turns.count == 2 && m.field.isEmpty)

        m.defaults = wasDefaults
        m.newChat()
    }

    m.turns = [oneTurn()]; spin(0.6)          // the chat again (the new chat above made it the bar), for what follows
}

// ── after a move, a content change fit() skipped is retried ───────────────────────────────────────────────────────────
if part("window") {
    var retried = 0
    let keep = cv.onIntrinsicChange
    cv.onIntrinsicChange = { retried += 1; keep() }
    var surface: QCDragView?
    let gap = NSPoint(x: headerGapX(p.frame.width) ?? 0, y: p.frame.height - 16)
    surface = QCDragView.surface(at: gap, in: p)
    QCDragView.drag = { w, _ in w.setFrameOrigin(NSPoint(x: w.frame.minX + 10, y: w.frame.minY)) }
    if let d = surface { press(d, at: gap) }
    QCDragView.drag = { w, e in w.performDrag(with: e) }
    cv.onIntrinsicChange = keep
    check("a move's end retries fit() (the host's onIntrinsicChange)", surface != nil && retried == 1, "\(retried)")
}

// ── the shortcut: the field has the keyboard at once, whatever had it before ──────────────────────────────────────────
if part("window") {
    func field() -> QCTextView? {
        var t: QCTextView?
        func walk(_ v: NSView) { if let x = v as? QCTextView { t = x }; v.subviews.forEach(walk) }
        walk(cv); return t
    }
    func keyed(_ label: String) {
        check("focus \(label): the panel is the key window", p.isKeyWindow)
        check("focus \(label): the field is the first responder", field() != nil && p.firstResponder === field(),
              "\(String(describing: p.firstResponder))")
    }
    // (No window here ever takes the real keyboard (Checks/quiet.swift): the panel's makeKey only notes it and does what
    // becoming key does to its first responder, and "another window has the keyboard" is the panel not being key with
    // nothing focused in it. The decisions checked are open()'s and becomeKey's: the panel key, the field first.)
    func elsewhere() { p.quietKey = false; p.makeFirstResponder(nil) }
    // another window had the keyboard (as Settings would): hidden, then the shortcut
    chat.hide()
    elsewhere(); spin(0.2)
    chat.toggle()
    keyed("right after open(), before any layout pass")          // the first keystroke may come at once
    spin(0.4)
    keyed("after the layout pass")
    // the keyboard was elsewhere in the panel when it hid (a menu or a control had it)
    p.makeFirstResponder(nil)
    chat.hide(); chat.open(); spin(0.3)
    keyed("after hiding with the keyboard elsewhere")
    // the bar (a new chat makes the field anew), right after the shortcut
    chat.hide(); chat.model.newChat(); spin(0.3)
    elsewhere(); spin(0.1)
    chat.open()
    keyed("the bar right after open()")
    spin(0.4)
    // after a resize and a move
    let f0 = p.frame
    liveResize(to: NSRect(x: f0.minX, y: f0.minY - 30, width: f0.width + 40, height: f0.height + 30))
    keyed("after a resize")
    p.isMoving = true; p.setFrameOrigin(NSPoint(x: f0.minX + 20, y: f0.minY)); p.isMoving = false
    keyed("after a move")
    // the panel losing and getting back the key (a menu, Settings): the field again
    elsewhere(); spin(0.1)
    p.makeKey(); spin(0.1)
    keyed("when it becomes key again")
}

// (the sign-in script, its window and its outcomes: Checks/signin.sh)

// ── an ended chat leaves nothing behind; a limit notice lasts only while the limit is full ──────────────────────────────
if part("window") {
    let m = chat.model
    func deadChat() {
        var t = QuickChatTurn(question: "hi"); t.phase = .failed; t.problem = .limitFull
        m.turns = [t]; m.ended = .idle
    }
    // ended while hidden (15 minutes idle): the shortcut opens a fresh bar
    chat.hide(); deadChat(); m.field = ""
    chat.open(); spin(0.5)
    check("ended: the next open shows the bar, not the dead chat", !m.isWindow && m.turns.isEmpty && m.ended == nil,
          "\(m.turns.count) turns, ended \(String(describing: m.ended))")
    check("ended: the bar is ready to type (key, the field first)", p.isKeyWindow && p.firstResponder is QCTextView)
    check("ended: the panel is the bar's height again", p.frame.height < QuickChatRoot.minWindowHeight, "\(p.frame.size)")
    // ended while open: the ended line shows; the first keystroke takes the dead chat away and keeps what's typed
    deadChat(); spin(0.3)
    check("ended: while open the dead chat and its line stay to read", m.isWindow && m.ended == .idle)
    m.field = "n"
    check("ended: the first keystroke leaves the dead chat (bar, the letter kept)", !m.isWindow && m.ended == nil && m.field == "n")
    m.field = ""
    // two real keystrokes, quickly, right after a chat ended with the window open: through the window as AppKit delivers
    // them (sendEvent → first responder), one run-loop turn apart. The first leaves the dead chat (the chat's field is
    // replaced by the bar's); both letters land, in order, and the caret ends after them.
    deadChat(); spin(0.4)
    p.makeKey(); p.focusField(); spin(0.1)
    func key(_ c: String, _ code: UInt16) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                         windowNumber: p.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c,
                         isARepeat: false, keyCode: code)!
    }
    p.sendEvent(key("a", 0))
    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
    p.sendEvent(key("b", 11))
    spin(0.4)
    var tvNow: QCTextView?
    func findTV(_ v: NSView) { if let t = v as? QCTextView { tvNow = t }; v.subviews.forEach(findTV) }
    findTV(cv)
    check("typing after an end: both letters land in order", m.field == "ab" && tvNow?.string == "ab",
          "field '\(m.field)', text view '\(tvNow?.string ?? "nil")'")
    check("typing after an end: the dead chat is gone (the bar)", !m.isWindow && m.ended == nil)
    check("typing after an end: the field keeps the keyboard, the caret after the letters",
          p.firstResponder === tvNow && tvNow?.selectedRange() == NSRange(location: 2, length: 0),
          "\(String(describing: p.firstResponder)) \(String(describing: tvNow?.selectedRange()))")
    m.field = ""; spin(0.2)
    // a live chat is never cleared by typing or opening
    var live = QuickChatTurn(question: "q", answer: "a", model: "Haiku 5.5"); live.phase = .done
    m.turns = [live]; m.ended = nil
    m.field = "x"; chat.hide(); chat.open(); spin(0.3)
    check("ended: a chat that hasn't ended stays through typing and an open", m.turns.count == 1 && m.field == "x")
    m.field = ""; m.newChat(); spin(0.3)
    // a limit notice is live: it shows while the limit is full and goes when the level shows room
    let now = Date()
    var full = QuickChatLevel(); full.fiveHour = 100; full.fiveHourResets = now.addingTimeInterval(3600); full.week = 53
    var refused = QuickChatTurn(question: "hi"); refused.phase = .failed; refused.problem = .limitFull
    m.level = full; m.turns = [refused]
    check("limit notice: shown while the 5-hour window is full", m.shownProblem(m.turns[0]) == .limitFull)
    var room = full; room.fiveHour = 30
    m.update(target: m.target, level: room, offer: nil)
    check("limit notice: gone as soon as the level shows room", m.shownProblem(m.turns[0]) == nil && !m.blocked)
    var other = QuickChatTurn(question: "q"); other.phase = .failed; other.problem = .stopped(detail: "x")
    check("limit notice: other problems stay", m.shownProblem(other) == .stopped(detail: "x"))
    check("limit notice: with room again the refused turn offers Retry", m.retryAfterLimit(m.turns[0]))
    // an older refused turn: when the limit fills again only the latest turn shows the notice (one Ask on …)
    var later = QuickChatTurn(question: "next", answer: "ok", model: "Haiku 5.5"); later.phase = .done
    m.turns = [refused, later]
    m.update(target: m.target, level: full, offer: nil)
    check("limit notice: an older refused turn doesn't show it again when the limit fills",
          m.blocked && m.shownProblem(m.turns[0]) == nil && !m.retryAfterLimit(m.turns[0]))
    // a switch waiting to resend the stopped question when the chat ends: the question moves to the field
    m.turns = [refused]; m.field = ""; m.ended = .idle
    m.switchNotice = .waiting(wanted: "ultra-2@example.com")
    m.leaveEnded()
    check("ended with a switch waiting: the stopped question stays to be sent (in the field)",
          m.turns.isEmpty && m.field == "hi" && m.pendingQuestion() == "hi", "field '\(m.field)'")
    m.switchNotice = nil; m.field = ""
    m.newChat(); spin(0.3)
}

// ── a full limit is named by the window that is full (the operator's "Main's week is full." with the week at 53%) ─────
if part("window") {
    let now = Date()
    var five = QuickChatLevel()          // the 5-hour window full, the week with room
    five.fiveHour = 100; five.fiveHourResets = now.addingTimeInterval(2 * 3600)
    five.week = 53; five.weekResets = now.addingTimeInterval(3 * 86400)
    // (what the chat draws: QuickChatLevel.current, ProfileCore's display value of numbers taken as fresh)
    func held(_ l: QuickChatLevel) -> HeldBack? { l.current(now).heldBack }
    func sentence(_ l: QuickChatLevel?) -> String { HeldBack.sentence(l?.current(now).heldBack, who: "Main", now: now) }
    check("limit: a full 5-hour window is the full one", held(five)?.window == .fiveHour, "\(String(describing: held(five)))")
    let s5 = sentence(five)
    check("limit: the notice names the 5-hour limit and its reset", s5.hasPrefix("Main's 5-hour limit is full, resets ") && !s5.contains("week"), s5)
    var wk = QuickChatLevel()            // the week full, the 5-hour window with room
    wk.fiveHour = 12; wk.fiveHourResets = now.addingTimeInterval(2 * 3600)
    wk.week = 100; wk.weekResets = now.addingTimeInterval(3 * 86400)
    let sw = sentence(wk)
    check("limit: the notice names the week when the week is full", held(wk)?.window == .week && sw.hasPrefix("Main's week is full, resets "), sw)
    // Claude Code refused before any 5-hour number came, the week known at 53%: the 5-hour window, not the week
    var refused = QuickChatLevel()
    refused.week = 53; refused.weekResets = now.addingTimeInterval(3 * 86400)
    refused.refusedUntil = now.addingTimeInterval(3600)
    check("limit: a refusal with the week at 53% names the 5-hour window", held(refused)?.window == .fiveHour, "\(String(describing: held(refused)))")
    var refusedWk = QuickChatLevel()     // the 5-hour window known to have room: the week
    refusedWk.fiveHour = 20; refusedWk.fiveHourResets = now.addingTimeInterval(3600); refusedWk.refusedUntil = now.addingTimeInterval(3600)
    check("limit: a refusal with the 5-hour window at 20% names the week", held(refusedWk)?.window == .week)
    check("limit: with no numbers the notice names no window", sentence(nil) == "Main's limit is full.")
    // a refusal said on one window before any number came: that window is named (ProfileCore's rule: the refusal's own
    // window when no number is known), and its row is the one drawn full
    var on5h = QuickChatLevel(); on5h.refusedUntil = now.addingTimeInterval(1800); on5h.refusedOn = "5h"
    let s5h = sentence(on5h)
    check("limit: a refusal on the 5-hour window with no numbers names it", held(on5h)?.window == .fiveHour
          && s5h.hasPrefix("Main's 5-hour limit is full, resets ") && on5h.current(now).binding?.id == "5h", s5h)
    var onWk = QuickChatLevel(); onWk.refusedUntil = now.addingTimeInterval(1800); onWk.refusedOn = "wk"
    let sWk = sentence(onWk)
    check("limit: a refusal on the week with no numbers names it", held(onWk)?.window == .week
          && sWk.hasPrefix("Main's week is full, resets ") && onWk.current(now).binding?.id == "wk", sWk)
    // refused while get_usage reports both windows with room (5h 20%, week 53%): neither is named, neither drawn full
    var both = QuickChatLevel()
    both.fiveHour = 20; both.fiveHourResets = now.addingTimeInterval(3600)
    both.week = 53; both.weekResets = now.addingTimeInterval(3 * 86400)
    both.refusedUntil = now.addingTimeInterval(1800)
    let sb = sentence(both)
    check("limit: refused with 5h at 20% and the week at 53% names neither window", held(both)?.window == .any
          && sb.hasPrefix("Main's limit is full, resets ") && !sb.contains("week") && !sb.contains("5-hour"), sb)
    check("limit: …and the dot marks neither full (the fuller share as it is)", both.current(now).binding?.id == "wk" && both.current(now).binding?.p == 53,
          "\(String(describing: both.current(now).binding))")
    check("limit: …while the account is still held back", held(both) != nil)
    var none = QuickChatLevel(); none.refusedUntil = now.addingTimeInterval(1800)
    check("limit: refused with no numbers names no window", held(none)?.window == .any && none.current(now).binding == nil)
    // the header and the notice agree, and the dot (binding) points at the same window
    check("limit: the dot's window is the full one", five.current(now).binding?.id == "5h" && wk.current(now).binding?.id == "wk")
    // the offer shows the other profile's fuller window, not its week alone
    var other = QuickChatLevel(); other.fiveHour = 95; other.fiveHourResets = now.addingTimeInterval(3600); other.week = 18
    check("limit: an offer's share is its fuller window (95, not the week's 18)", other.current(now).binding?.p == 95)
}

// live usage: a get_usage answer that comes while the bar is open changes what the bar shows (model.level, which the
// usage indicator, the header and the profile dot draw), over an older level kept from before. A chat model of its own
// on a stand-in `claude` (Checks/stub-claude: 5 hours 44%, week 12%), in a folder under build/: nothing else is touched
if part("window") {
    let stub = ProcessInfo.processInfo.environment["QC_STUB_PATH"] ?? ""
    let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("usage-check")
    try? FileManager.default.createDirectory(at: dir.appendingPathComponent("work"), withIntermediateDirectories: true)
    let m = QuickChatModel()
    // the folder signed in to the sample account: the stand-in says it is that account (initialize), as Claude Code does
    let folder = dir.appendingPathComponent("folder")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? Data(#"{"oauthAccount":{"accountUuid":"u-check","emailAddress":"alex@example.com"}}"#.utf8).write(to: folder.appendingPathComponent(".claude.json"))
    var t = QuickChatTarget(Profile(id: "usage-check", name: "Main", folder: folder.path))
    t.workFolder = dir.appendingPathComponent("work").path
    m.target = t
    m.resolveClaude = { $0(stub) }
    var recorded: (String, SignedInAccount, QuickChatLevel)?
    m.levelReported = { id, account, l in recorded = (id, account, l) }
    // what the bar showed before: the account's level from its last time in use, the week alone
    var old = QuickChatLevel(); old.week = 53; old.weekResets = Date().addingTimeInterval(3 * 86400); old.at = Date().addingTimeInterval(-86400)
    m.level = old
    var drawn = 0
    let watch = m.$level.dropFirst().sink { _ in drawn += 1 }       // the level itself published anew, nothing else
    m.warm()            // as the bar opens: the stand-in starts and is asked get_usage
    let end = Date().addingTimeInterval(8)
    while m.level?.fiveHour == nil, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    check("live usage: the stand-in was found", FileManager.default.isExecutableFile(atPath: stub), stub)
    check("live usage: the answer replaced the older level", m.level?.current().number("wk") == 12 && m.level?.current().number("5h") == 44, "\(String(describing: m.level))")
    check("live usage: the 5-hour number shows with its reset", m.level?.fiveHourResets != nil && m.level?.current().binding != nil)
    check("live usage: the view was told", drawn > 0)
    check("live usage: kept for that profile and account (the process's word, with the record's id)",
          recorded?.0 == "usage-check" && recorded?.1.accountID == "u-check" && recorded?.1.email == "alex@example.com" && recorded?.2.week == 12)
    watch.cancel()
    m.shutdown()
    try? FileManager.default.removeItem(at: dir)
}

// the account changed outside cl_quick while a get_usage answer was on its way (sample accounts, example.com): the answer
// is the old account's, so it is kept for it (the kit's numbersBelongTo), never put on the account the folder is on now;
// and a process that says it is another account than the folder's has its numbers kept for that account, never the folder's
if part("window") {
    let stub = ProcessInfo.processInfo.environment["QC_STUB_PATH"] ?? ""
    let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("switch-check")
    try? FileManager.default.removeItem(at: dir)
    let folder = dir.appendingPathComponent("folder")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? FileManager.default.createDirectory(at: dir.appendingPathComponent("work"), withIntermediateDirectories: true)
    func signIn(_ uuid: String, _ email: String) {
        try? Data(#"{"oauthAccount":{"accountUuid":"\#(uuid)","emailAddress":"\#(email)"}}"#.utf8).write(to: folder.appendingPathComponent(".claude.json"))
    }
    /// `ceiling`: how long to wait for an answer that is expected (the wait ends as soon as it comes); an answer expected NOT to
    /// come waits the short one out.
    func attempt(conf: String, switchMidway: Bool, ceiling: TimeInterval = 5) -> (recorded: [(SignedInAccount, QuickChatLevel)], level: QuickChatLevel?) {
        signIn("u-a", "alex@example.com")
        // the stand-in logs each control request it gets to <args>.ctl, the moment it gets it (before any usagedelay)
        let args = dir.appendingPathComponent("args.txt").path
        try? FileManager.default.removeItem(atPath: args + ".ctl")
        try? ("args=\(args)\n" + conf).write(to: dir.appendingPathComponent("stub.conf"), atomically: true, encoding: .utf8)
        let m = QuickChatModel()
        var t = QuickChatTarget(Profile(id: "switch-check", name: "Main", folder: folder.path))
        t.workFolder = dir.appendingPathComponent("work").path
        m.target = t
        m.resolveClaude = { $0(stub) }
        var recorded: [(SignedInAccount, QuickChatLevel)] = []
        m.levelReported = { _, account, l in recorded.append((account, l)) }
        m.warm()
        if switchMidway {
            // started, initialize answered, get_usage still on its way: waited for, not for a fixed 0.8 s (a loaded Mac starts the
            // stand-in later than that, and a switch before its initialize is a different case: the process is on the new account)
            spinUntil(30) { ((try? String(contentsOfFile: args + ".ctl", encoding: .utf8)) ?? "").contains("CTRL get_usage") }
            signIn("u-b", "blake@example.com")           // `claude auth login` as another account, outside cl_quick
        }
        let end = Date().addingTimeInterval(ceiling)
        while recorded.isEmpty, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        let l = m.level
        m.shutdown()
        return (recorded, l)
    }
    let late = attempt(conf: "usagedelay=2\n", switchMidway: true, ceiling: 20)
    check("switch: a get_usage answer that arrives after the folder moved to another account stays the old account's, never the new one's",
          late.recorded.map { $0.0.accountID } == ["u-a"], "\(late.recorded.map(\.0))")
    let same = attempt(conf: "usagedelay=1\n", switchMidway: false, ceiling: 40)
    check("switch: the same wait with no switch is kept, for the account in use", same.recorded.map { $0.0.accountID } == ["u-a"] && same.level?.week == 12,
          "\(same.recorded.map(\.0))")
    let other = attempt(conf: "account=casey@example.com\n", switchMidway: false, ceiling: 20)
    check("switch: a process that says it is another account than the folder's: its numbers are that account's, never the folder's, nor the bar's",
          other.recorded.map { $0.0.email } == ["casey@example.com"] && other.recorded.allSatisfy { $0.0.accountID == nil } && other.level == nil,
          "\(other.recorded.map(\.0))")
    let empty = attempt(conf: "usage=null\n", switchMidway: false)
    check("switch: get_usage with rate_limits null records nothing", empty.recorded.isEmpty && empty.level == nil)
    try? FileManager.default.removeItem(at: dir)
}

// the operator's case through the chat itself (sample profile and accounts, example.com): the folder went from account A
// to account B outside cl_quick, and levels.json holds a full week; the bar must not say full for B
if part("window") {
    let store = ProfileStore.shared
    let saved = store.profiles
    let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("truth-check")
    try? FileManager.default.removeItem(at: dir)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = dir.appendingPathComponent(".claude.json")
    func signIn(_ uuid: String, _ email: String, ago: TimeInterval) {
        try? Data(#"{"oauthAccount":{"accountUuid":"\#(uuid)","emailAddress":"\#(email)"}}"#.utf8).write(to: file)
        try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-ago)], ofItemAtPath: file.path)
    }
    let truth = Profile(id: "truth", name: "Truth", folder: dir.path,
                        accounts: [KnownAccount(uuid: "u-a", email: "alex@example.com"), KnownAccount(uuid: "u-b", email: "blake@example.com")])
    store.save(saved + [truth])
    var full = QuickChatLevel(); full.week = 100; full.weekResets = Date().addingTimeInterval(4 * 86400); full.refusedUntil = full.weekResets
    full.at = Date()
    signIn("u-a", "alex@example.com", ago: 60)
    let accountA = SignedInAccount(accountID: "u-a", email: "alex@example.com", origin: .record)
    let accountB = SignedInAccount(accountID: "u-b", email: "blake@example.com", origin: .record)
    func weekKey(_ id: String) -> String { ProfileStore.levelKey("truth", AccountKey(account: id)) }
    store.record("truth", account: accountA, full)                   // A's week, full, recorded while A was in use
    check("truth: A's full week is recorded while A is in use", store.levels[weekKey("u-a")]?.week == 100)
    signIn("u-b", "blake@example.com", ago: 10)                     // outside cl_quick: no reload asked
    chat.open(profile: "truth"); spin(0.3)
    check("truth: the bar is on B, the account the folder is on now", chat.model.target?.account == AccountKey(account: "u-b") && chat.model.target?.email == "blake@example.com",
          "\(String(describing: chat.model.target))")
    check("truth: the bar has no numbers for B (A's week is A's), nothing full, no notice, no switch offer",
          chat.model.level == nil && !chat.model.blocked && chat.model.switchOffer == nil && chat.model.offer == nil, "\(String(describing: chat.model.level))")
    check("truth: a number that belongs to A is kept for A while the folder is on B, never put on B", {
        var l = full; l.week = 50; store.record("truth", account: accountA, l)
        return store.levels[weekKey("u-a")]?.week == 50 && store.levels[weekKey("u-b")] == nil && chat.model.level == nil }())
    // B's own full week, but a day old (B's last time in use; a plan raised since): last known, not now
    var old = full; old.at = Date().addingTimeInterval(-28 * 3600)
    store.record("truth", account: accountB, old)
    chat.refresh(); spin(0.2)
    check("truth: B's day-old full week draws nothing full and offers nothing", chat.model.level == nil && !chat.model.blocked && chat.model.switchOffer == nil)
    let menu = QCStatusMenu.info(truth, store)
    let block = QCMenuProfile.make(profile: truth, level: menu.level, address: menu.address, problem: menu.problem)
    // the menu alone keeps B's saved full week, as old numbers (hatched, its age in amber), until its reset (no dot colour, nothing offered)
    check("truth: the menu shows B in use with its saved full week as old numbers: 'Week full · 1 d old', 'Numbers from …'",
          menu.address == "blake@example.com" && block.fullNote == "Week full" && block.old && block.headNote == "Week full · 1 d old" && block.dotP == nil
            && block.updated?.hasPrefix("Numbers from ") == true, "\(block.lines)")
    // B's week, fresh and full: now it is the account's state, and the notice and the standby offer (no numbers) come
    var now = full; now.at = Date()
    store.record("truth", account: accountB, now)
    chat.refresh(); spin(0.2)
    check("truth: B's fresh full week is drawn full, with A offered on standby", chat.model.blocked && chat.model.switchOffer?.key == AccountKey(account: "u-a"),
          "\(String(describing: chat.model.switchOffer))")
    chat.hide(); chat.model.newChat()
    store.remove("truth")                                           // its weeks go with it
    chat.open(profile: saved.first?.id); spin(0.2); chat.hide()
    try? FileManager.default.removeItem(at: dir)
}

// a window get_usage gives is taken whole: an old reset already past never hides the number it just gave
if part("window") {
    var l = QuickChatLevel(); l.fiveHour = 80; l.fiveHourResets = Date().addingTimeInterval(-3600); l.week = 50
    l.apply(usage: ClaudeLimits(available: true, fiveHour: .init(used: 0, resets: nil, locked: false), week: .init(used: 62, resets: Date().addingTimeInterval(86400), locked: false)))
    check("usage: a window with no reset yet still shows its number", l.current().number("5h") == 0 && l.current().number("wk") == 62, "\(l)")
    var kept = l; kept.apply(usage: ClaudeLimits(available: false, fiveHour: nil, week: nil))
    check("usage: not available keeps the last numbers", kept.fiveHour == 0 && kept.week == 62)
}

// the operator's case (sample numbers): a week recorded full a day ago (a plan raised since: the account is at 11% now)
if part("window") {
    let now = Date()
    var day = QuickChatLevel()
    day.week = 100; day.weekResets = now.addingTimeInterval(4 * 86400); day.refusedUntil = day.weekResets; day.refusedOn = "wk"
    day.at = now.addingTimeInterval(-28 * 3600)
    // (by ProfileCore's ages, QuickChatLevel.ages: fresh for 5 minutes; a dated full limit stays held back until its reset)
    check("fresh: numbers a day old aren't the account now", day.age(now) != .fresh && day.display(now).heldBack?.window == .week)
    check("fresh: numbers given a minute ago are", { var l = day; l.at = now.addingTimeInterval(-60); return l.age(now) == .fresh }())
    // get_usage as Claude Code 2.1.318 answers when it returns no limits: rate_limits null
    var empty = day
    let took = empty.apply(usage: ClaudeLimits(available: true, fiveHour: nil, week: nil), now: now)
    check("fresh: an answer with rate_limits null takes nothing and makes nothing fresh", !took && empty == day && empty.age(now) != .fresh)
    // get_usage with numbers (week 11%, the 5-hour window not started): the day-old refusal is over
    var fresh = day
    fresh.apply(usage: ClaudeLimits(available: true, fiveHour: nil, week: .init(used: 11, resets: day.weekResets, locked: false)), now: now)
    check("fresh: a get_usage with room lifts a refusal said a day ago",
          fresh.display(now).heldBack == nil && fresh.display(now).number("wk") == 11 && fresh.age(now) == .fresh, "\(fresh)")
    // a partial answer (five_hour null, as get_usage gives at times) lifts only a refusal on the window it gave
    var partial = day
    partial.refusedOn = "5h"
    partial.apply(usage: ClaudeLimits(available: true, fiveHour: nil, week: .init(used: 11, resets: day.weekResets, locked: false)), now: now)
    check("fresh: a get_usage that gave only the week doesn't lift a refusal on the 5-hour window", partial.refusedUntil != nil && partial.refusedOn == "5h", "\(partial)")
    var unknownWindow = day
    unknownWindow.refusedOn = nil
    unknownWindow.apply(usage: ClaudeLimits(available: true, fiveHour: nil, week: .init(used: 11, resets: day.weekResets, locked: false)), now: now)
    check("fresh: …nor one whose window isn't known, from a single window", unknownWindow.refusedUntil != nil, "\(unknownWindow)")
    unknownWindow.apply(usage: ClaudeLimits(available: true, fiveHour: .init(used: 5, resets: nil, locked: false), week: .init(used: 11, resets: day.weekResets, locked: false)), now: now)
    check("fresh: both windows given with room lift it whichever refused", unknownWindow.refusedUntil == nil && unknownWindow.refusedOn == nil, "\(unknownWindow)")
    var locking = QuickChatLevel()
    locking.apply(usage: ClaudeLimits(available: true, fiveHour: .init(used: 100, resets: now.addingTimeInterval(3600), locked: true),
                                          week: .init(used: 20, resets: now.addingTimeInterval(86400), locked: false)), now: now.addingTimeInterval(-3600))
    check("fresh: a lock on one window records that window", locking.refusedOn == "5h" && locking.refusedUntil != nil, "\(locking)")
    var evRefused = QuickChatLevel()
    evRefused.apply(type: "five_hour", used: 1.0, status: "rejected", resets: now.addingTimeInterval(3600), now: now.addingTimeInterval(-3600))
    check("fresh: a rate_limit_event refusal records its window", evRefused.refusedOn == "5h")
    // a refusal said a minute ago stays (it may be a limit get_usage doesn't show)
    var recent = QuickChatLevel()
    recent.apply(type: "seven_day", used: 1.0, status: "rejected", resets: now.addingTimeInterval(86400), now: now.addingTimeInterval(-60))
    recent.apply(usage: ClaudeLimits(available: true, fiveHour: .init(used: 20, resets: nil, locked: false), week: .init(used: 40, resets: nil, locked: false)), now: now)
    check("fresh: a refusal said a minute ago stays through a get_usage with room", recent.display(now).heldBack != nil, "\(recent)")
    // a per-model week (Opus) refusing holds back that model, not the account
    var opus = QuickChatLevel(); opus.week = 11; opus.weekResets = now.addingTimeInterval(86400); opus.at = now
    let before = opus
    opus.apply(type: "seven_day_opus", used: 1.0, status: "rejected", resets: now.addingTimeInterval(86400), now: now)
    check("fresh: a per-model week's refusal (seven_day_opus) doesn't hold the account back", opus.display(now).heldBack == nil && opus == before, "\(opus)")
    var overage = QuickChatLevel()
    overage.apply(type: "overage", used: nil, status: "rejected", resets: nil, now: now)
    check("fresh: overage refusing doesn't either", overage.current(now).heldBack == nil && overage.at == nil)
    // rate_limit_event's utilization is a fraction (0…1, from the API's headers), get_usage's is percent (0…100)
    var ev = QuickChatLevel()
    ev.apply(type: "seven_day", used: 0.11, status: "allowed", resets: now.addingTimeInterval(86400), now: now)
    check("scale: a rate_limit_event's 0.11 is 11%", ev.week.map { abs($0 - 11) < 0.001 } == true, "\(ev)")
    var gu = QuickChatLevel()
    gu.apply(usage: ClaudeLimits(available: true, fiveHour: nil, week: .init(used: 11, resets: nil, locked: false)), now: now)
    check("scale: get_usage's 11 is 11%", gu.week == 11)
}

// ── ⌘V in the bar ──────────────────────────────────────────────────────────────────────────────────
if part("keys") {
    chat.hide(); chat.model.newChat(); chat.open(); spin(0.5)
    // a pasteboard of this check's own (never the user's clipboard): the field's paste, copy and cut use the one it is given
    let pb = NSPasteboard(name: NSPasteboard.Name("cl_quick.checks.keys.\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    func put(_ f: (NSPasteboard) -> Void) { pb.clearContents(); f(pb) }
    /// A ⌘ key press as a layout makes it: the character the layout gives the key, and the key's physical code.
    func cmdKey(_ ch: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = .command) -> Bool {
        (p.firstResponder as? QCTextView)?.pasteboard = pb
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: p.windowNumber,
                                       context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code) else { return false }
        return p.performKeyEquivalent(with: e)
    }
    func cmdV() -> Bool { cmdKey("v", 9) }
    for (label, fill) in [("plain text", { (b: NSPasteboard) in b.setString("pasted plain", forType: .string) }),
                          ("rich text", { (b: NSPasteboard) in
                              let a = NSAttributedString(string: "pasted rich", attributes: [.font: NSFont.boldSystemFont(ofSize: 20)])
                              if let d = try? a.data(from: NSRange(location: 0, length: a.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]) { b.setData(d, forType: .rtf) } }),
                          ("html", { (b: NSPasteboard) in b.setData(Data("<b>pasted html</b>".utf8), forType: .html) })] as [(String, (NSPasteboard) -> Void)] {
        chat.model.field = ""; spin(0.3)
        put(fill)
        check("bar paste (\(label)): the bar is up and the field has the keyboard", p.isVisible && !chat.model.isWindow && p.firstResponder is QCTextView, "\(String(describing: p.firstResponder))")
        let taken = cmdV(); spin(0.3)
        let tv = p.firstResponder as? QCTextView
        print("  bar paste (\(label)): taken=\(taken) field=\(tv?.string.debugDescription ?? "nil") model=\(chat.model.field.debugDescription)")
        check("bar paste (\(label)): ⌘V is taken", taken)
        check("bar paste (\(label)): the field has the text", tv?.string.hasPrefix("pasted") == true, "\(tv?.string ?? "nil")")
        check("bar paste (\(label)): the model has the text", chat.model.field.hasPrefix("pasted"), "\(chat.model.field)")
    }
    // the same key in other layouts. Cyrillic (the V key gives "м", C "с", X "ч", A "ф", Z "я"): the shortcut follows the key's
    // place, as macOS's menus do; Dvorak and the like (Latin letters on other keys): it follows the letter; a Latin layout
    // whose V key gives another letter: that letter's shortcut, not V's.
    let layouts: [(String, String, UInt16, Bool)] = [
        ("Cyrillic ⌘V (м on the V key)", "м", 9, true),
        ("Cyrillic capital ⌘V (М on the V key)", "М", 9, true),
        ("Dvorak ⌘V (v on the key QWERTY calls .)", "v", 47, true),
        ("a Latin layout's k on the V key", "k", 9, false),
        ("a Latin layout's Latin letter on the V key, not an edit key", "b", 9, false),
    ]
    for (label, ch, code, pastes) in layouts {
        chat.model.field = ""; spin(0.3)
        put { $0.setString("pasted layout", forType: .string) }
        _ = cmdKey(ch, code); spin(0.3)
        check("bar paste, \(label): \(pastes ? "pastes" : "does not paste")", (chat.model.field == "pasted layout") == pastes, "\(chat.model.field.debugDescription)")
    }
    // Cyrillic ⌘A selects all, ⌘Z undoes, ⌘X cuts, ⌘C copies; Cyrillic keys that are no edit key do nothing
    chat.model.field = ""; spin(0.3)
    put { $0.setString("pasted layout", forType: .string) }
    _ = cmdKey("м", 9); spin(0.3)
    check("Cyrillic ⌘V pastes first", chat.model.field == "pasted layout", "\(chat.model.field.debugDescription)")
    put { $0.setString("other", forType: .string) }
    _ = cmdKey("ф", 0); _ = cmdKey("с", 8); spin(0.3)
    check("Cyrillic ⌘A then ⌘C copies the field (ф, с)", pb.string(forType: .string) == "pasted layout", "\(pb.string(forType: .string) ?? "nil")")
    put { $0.setString("other", forType: .string) }
    _ = cmdKey("ч", 7); spin(0.3)
    check("Cyrillic ⌘X cuts the selection (ч)", chat.model.field.isEmpty && pb.string(forType: .string) == "pasted layout", "\(chat.model.field.debugDescription)")
    _ = cmdKey("я", 6); spin(0.3)
    check("Cyrillic ⌘Z undoes the cut (я)", chat.model.field == "pasted layout", "\(chat.model.field.debugDescription)")
    // Caps Lock on (the key gives a capital, no Shift) and ⇧ (⌘⇧Z redoes) on the same key
    chat.model.field = ""; spin(0.3)
    put { $0.setString("pasted layout", forType: .string) }
    _ = cmdKey("V", 9, [.command, .capsLock]); spin(0.3)
    check("⌘V with Caps Lock on pastes", chat.model.field == "pasted layout", "\(chat.model.field.debugDescription)")
    _ = cmdKey("М", 9, [.command, .capsLock]); spin(0.3)
    check("Cyrillic ⌘V with Caps Lock on pastes again", chat.model.field == "pasted layoutpasted layout", "\(chat.model.field.debugDescription)")
    _ = cmdKey("z", 6); spin(0.3)
    let undone = chat.model.field
    _ = cmdKey("Z", 6, [.command, .shift]); spin(0.3)
    check("⌘Z undoes and ⌘⇧Z redoes", undone != "pasted layoutpasted layout" && chat.model.field == "pasted layoutpasted layout", "\(undone.debugDescription) -> \(chat.model.field.debugDescription)")
    // the QWERTZ layout (Z and Y swapped): the key where Z sits on a US keyboard gives "y", and ⌘Z is on the key that gives "z"
    chat.model.field = ""; spin(0.3)
    put { $0.setString("pasted layout", forType: .string) }
    _ = cmdKey("v", 9); spin(0.3)
    _ = cmdKey("y", 6); spin(0.3)
    check("QWERTZ: the key that gives y (US Z's place) is no undo", chat.model.field == "pasted layout", "\(chat.model.field.debugDescription)")
    _ = cmdKey("z", 16); spin(0.3)
    check("QWERTZ: the key that gives z (US Y's place) undoes", chat.model.field.isEmpty, "\(chat.model.field.debugDescription)")
    // AZERTY: ⌘A is on the key that gives "a" (US Q's place, code 12), and the key at A's place gives "q"
    chat.model.field = ""; spin(0.3)
    put { $0.setString("pasted layout", forType: .string) }
    _ = cmdKey("v", 9); spin(0.3)
    let sel = { (p.firstResponder as? NSTextView)?.selectedRange().length ?? -1 }
    _ = cmdKey("q", 0); spin(0.2)
    check("AZERTY: the key at A's place gives q, no select-all", sel() == 0, "\(sel())")
    _ = cmdKey("a", 12); spin(0.2)
    check("AZERTY: the key that gives a selects all", sel() == ("pasted layout" as NSString).length, "\(sel())")
    // the letter a shortcut names: Russian and Ukrainian keys (N "т", W "ц" in both; Ukrainian has "ї", "є", "ґ" on keys that no
    // shortcut is on), a digit or a symbol stays as it is
    func letter(_ ch: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = .command) -> String? {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: p.windowNumber, context: nil,
                         characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code).flatMap(QuickChatPanel.shortcutLetter)
    }
    check("Cyrillic ⌘N and ⌘W (т, ц) name n and w", letter("т", 45) == "n" && letter("ц", 13) == "w", "\(String(describing: letter("т", 45))) \(String(describing: letter("ц", 13)))")
    check("Cyrillic ⌘⇧Z (Я) names z", letter("Я", 6, [.command, .shift]) == "z")
    check("Ukrainian і names s (⇧⌘S)", letter("і", 1) == "s" && letter("І", 1, [.command, .shift]) == "s")
    check("Ukrainian keys that are no shortcut of the chat's stay as they are", letter("є", 39) == "є" && letter("ї", 30) == "ї" && letter("ґ", 42) == "ґ")
    check("a digit, a symbol and an ASCII capital keep their letter", letter("1", 18) == "1" && letter(",", 43) == "," && letter("V", 9) == "v")
    // the fn arrows (Page Up, Page Down, End, Home key codes) are the same on every layout and read by key code, through the
    // window's sendEvent (the panel's check of the keys: chatKeyChecks, below). Here: the ⌥⌘ arrows are gone, every ⌘ arrow is
    // macOS's own (the caret's jumps in the field) and is not taken; the fn arrows with Caps Lock still step.
    var steps: [(Bool, Int)] = []
    let oldStep = p.onStep
    p.onStep = { steps.append(($0, $1)) }
    let L = String(UnicodeScalar(UInt16(NSLeftArrowFunctionKey))!), U = String(UnicodeScalar(UInt16(NSUpArrowFunctionKey))!)
    let R = String(UnicodeScalar(UInt16(NSRightArrowFunctionKey))!), D = String(UnicodeScalar(UInt16(NSDownArrowFunctionKey))!)
    func fnSend(_ f: Int, _ code: Int, _ flags: NSEvent.ModifierFlags) {
        let ch = String(UnicodeScalar(UInt16(f))!)
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: p.windowNumber, context: nil,
                                    characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: UInt16(code)) { p.sendEvent(e) }
    }
    steps = []
    var notTaken: [Bool] = []
    for f in [NSEvent.ModifierFlags.command, [.command, .option], [.command, .option, .function, .numericPad], [.command, .shift], [.command, .control], [.command, .control, .shift],
              [.command, .control, .option], [.command, .option, .shift], [.command, .control, .option, .shift], [.control], [.option], [.shift], []] {
        for (c, code) in [(L, UInt16(123)), (U, 126), (R, 124), (D, 125)] { notTaken.append(cmdKey(c, code, f)) }
    }
    check("⌥⌘ arrows, plain ⌘ arrows (macOS's own), ⇧⌘, ⌃⌘, their mixes, and ⌃, ⌥, ⇧ and plain arrows step nothing and are not taken", steps.isEmpty && notTaken.allSatisfy { !$0 }, "\(steps) \(notTaken)")
    steps = []
    fnSend(NSPageUpFunctionKey, kVK_PageUp, [.function, .numericPad, .capsLock])
    check("fn↑ with Caps Lock steps thinking", steps.count == 1 && steps[0] == (false, 1), "\(steps)")
    // the panel not the key window (hidden): an fn arrow typed elsewhere is not the chat's
    steps = []
    chat.hide()
    fnSend(NSPageUpFunctionKey, kVK_PageUp, [.function, .numericPad]); fnSend(NSEndFunctionKey, kVK_End, [])
    check("fn↑ and End with the panel not the key window step nothing", steps.isEmpty, "\(steps)")
    p.onStep = oldStep
    chat.open(); spin(0.3)
    // the field: ⌘ arrows are taken before it sees them, so the caret stays where it is; the same keys offered to the field itself
    // (a text view's own keyDown) move the caret to the start or the end of the text, so taking them is what holds it still; ⇧⌘←
    // is not taken and selects to the line's start as ever
    do {
        let m = chat.model
        m.newChat(); m.field = ""; chat.open(); spin(0.4); spinQuiet(p)
        m.field = "one two"; spin(0.2)
        if let tv = p.firstResponder as? NSTextView {
            func ev(_ ch: String, _ code: UInt16, _ f: NSEvent.ModifierFlags) -> NSEvent {
                NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: p.windowNumber, context: nil,
                                 characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!
            }
            var got: [(Bool, Int)] = []
            p.onStep = { got.append(($0, $1)) }
            let ao: NSEvent.ModifierFlags = [.command, .option]
            tv.setSelectedRange(NSRange(location: 3, length: 0))
            // the premise: the field itself would move the caret (what AppKit does with a ⌘ arrow the panel did not take)
            tv.keyDown(with: ev(U, 126, .command))
            let moved = tv.selectedRange().location
            tv.setSelectedRange(NSRange(location: 3, length: 0))
            // the ⌥⌘ arrows are not the panel's any more: offered to it and sent through the window they step nothing
            let tookUp = p.performKeyEquivalent(with: ev(U, 126, ao))
            let tookDown = p.performKeyEquivalent(with: ev(D, 125, ao))
            let tookLeft = p.performKeyEquivalent(with: ev(L, 123, ao)), tookRight = p.performKeyEquivalent(with: ev(R, 124, ao))
            // (past the panel they would reach the field, which beeps at a ⌥⌘ arrow: a silent stand-in has the keyboard meanwhile)
            let past = SilentKeySink.around(p) { for e in [ev(U, 126, ao), ev(D, 125, ao), ev(L, 123, ao), ev(R, 124, ao)] { p.sendEvent(e) } }
            check("field: ⌥⌘ arrows are not taken and step nothing (premise: a ⌘↑ moves the caret from 3 to \(moved))", !tookUp && !tookDown && !tookLeft && !tookRight && got.isEmpty && moved != 3, "\(got)")
            check("field: the four ⌥⌘ arrows went on past the panel (to the silent stand-in), and the field has the keyboard back", past == 4 && p.firstResponder === tv, "\(String(describing: past))")
            // fn↑ fn→ through the window with the field focused: they step and the field does not see them (the caret stays at 3)
            tv.setSelectedRange(NSRange(location: 3, length: 0))
            fnSend(NSPageUpFunctionKey, kVK_PageUp, [.function, .numericPad]); fnSend(NSEndFunctionKey, kVK_End, [.function, .numericPad])
            fnSend(NSHomeFunctionKey, kVK_Home, [])
            check("field: fn↑, fn→ and Home step (thinking up, model up, model down) and the caret stays at 3 (End and Home alone would have moved it)",
                  got.count == 3 && got[0] == (false, 1) && got[1] == (true, 1) && got[2] == (true, -1) && tv.selectedRange() == NSRange(location: 3, length: 0), "\(got) \(tv.selectedRange())")
            got = []
            // plain ⌘ arrows: not ours, so they reach the field and the caret jumps to the line's start and end, as in any Mac text field
            tv.setSelectedRange(NSRange(location: 3, length: 0))
            let plainLeft = ev(L, 123, .command)
            let tookPlain = p.performKeyEquivalent(with: plainLeft)
            if !tookPlain { tv.keyDown(with: plainLeft) }
            let atStart = tv.selectedRange().location
            let plainRight = ev(R, 124, .command)
            let tookPlain2 = p.performKeyEquivalent(with: plainRight)
            if !tookPlain2 { tv.keyDown(with: plainRight) }
            check("field: ⌘← and ⌘→ are not taken and the caret goes to the line's start (0) and end (7)",
                  !tookPlain && !tookPlain2 && got.isEmpty && atStart == 0 && tv.selectedRange().location == 7, "\(got) \(atStart) \(tv.selectedRange())")
            got = []
            // ⇧⌘←: not ours, so the event goes on to the field as AppKit sends it, and it selects back to the line's start
            tv.setSelectedRange(NSRange(location: 7, length: 0))
            let sel = ev(L, 123, [.command, .shift])
            let took = p.performKeyEquivalent(with: sel)
            if !took { tv.keyDown(with: sel) }
            check("field: ⇧⌘← is not taken and extends the selection to the line's start (0, 7)", !took && got.isEmpty && tv.selectedRange() == NSRange(location: 0, length: 7),
                  "\(took) \(got) \(tv.selectedRange())")
            tv.setSelectedRange(NSRange(location: 3, length: 0))
            let sel2 = ev(R, 124, [.command, .shift])
            let took2 = p.performKeyEquivalent(with: sel2)
            if !took2 { tv.keyDown(with: sel2) }
            check("field: ⇧⌘→ is not taken and selects to the line's end (3, 4)", !took2 && got.isEmpty && tv.selectedRange() == NSRange(location: 3, length: 4),
                  "\(took2) \(got) \(tv.selectedRange())")
            // ⌃⌘ arrows: not ours either
            check("field: ⌃⌘← and ⌃⌘↑ are not taken", !p.performKeyEquivalent(with: ev(L, 123, [.command, .control])) && !p.performKeyEquivalent(with: ev(U, 126, [.command, .control])) && got.isEmpty, "\(got)")
            p.onStep = { _, _ in }
        } else { check("field: the field has the keyboard", false, "\(String(describing: p.firstResponder))") }
        m.field = ""
    }
    p.onStep = oldStep
    let arrowRows = QCKeysView.rows(opener: "⌃⇧Space").map { $0.0 + " " + $0.1 }
    let order = ["fn↑", "fn→", "Click a label", "⌘1 – ⌘5", "⌃1 – ⌃6", "⌘J", "⇧⌘J", "⌘[", "⇧fn↑", "Return", "⇧Return", "⌘N", "⌘D", "⇧⌘C"].map { k in arrowRows.firstIndex { $0.hasPrefix(k) } }
    check("the keys list: Model & window (fn arrows, a label, sizes, places), then Move, then Write, in that order",
          !order.contains(nil) && order.compactMap { $0 } == order.compactMap { $0 }.sorted()
          && arrowRows.contains("fn↑  fn↓ Thinking up, down") && arrowRows.contains("fn→  fn← Model up, down"), arrowRows.joined(separator: "\n"))
    check("the keys list's Move page: ⌘J jumps to the latest and follows, ⌘[ ⌘] and ⌥⌘[ ⌥⌘] step through messages and answers, ⇧fn↑  ⇧fn↓ scroll the answers; no Page Up, Page Down, End or Home, no Bottom row",
          arrowRows.contains("⌘J Jump to latest, and follow") && arrowRows.contains("⇧fn↑  ⇧fn↓ Scroll the answers") && arrowRows.contains("⌘[  ⌘] Previous, next message of mine")
          && arrowRows.contains("⌥⌘[  ⌥⌘] Previous, next answer")
          && !arrowRows.contains { $0.contains("Page Up") || $0.contains("Page Down") || $0.hasPrefix("End") || $0.contains("Home") || $0.contains("Bottom") || $0.hasPrefix("fn↑  fn↓ Page") }, arrowRows.joined(separator: "\n"))
    check("the controls' key hints are fn← fn→ (model) and fn↓ fn↑ (thinking)", QCStepKeys.model == "fn← fn→" && QCStepKeys.thinking == "fn↓ fn↑", "\(QCStepKeys.model) \(QCStepKeys.thinking)")
    check("the keys list has no plain ⌘ arrows, no ⌃⌘ or ⌃⌥ and no ⌘1 – ⌘4 presets",
          !arrowRows.contains { $0.hasPrefix("⌘↑") || $0.hasPrefix("⌘→") || $0.contains("⌃⌘") || $0.contains("⌃⌥") || $0.hasPrefix("⌘1  ⌘2") || $0.hasPrefix("⌘3  ⌘4") }, arrowRows.joined(separator: "\n"))
    check("the keys list ends with the opener it is given", arrowRows.contains { $0.hasPrefix("⌃⇧Space Open cl_quick") }, arrowRows.joined(separator: "\n"))
    (p.firstResponder as? QCTextView)?.pasteboard = .general
}

// ── The digit keys (Sources/DigitKeys.swift): ⌘ digits pick the model and thinking ─────────────────────────────────
/// The number row's key codes for 1…6, and the keypad's.
let rowCodes: [UInt16] = [18, 19, 20, 21, 23, 22], padCodes: [UInt16] = [83, 84, 85, 86, 87, 88]
/// A digit key press as a layout makes it: the character the layout gives the key (a digit on a US or Cyrillic layout,
/// "&é\"'(§" on AZERTY), and the key's physical code. Returns whether the panel took it.
@discardableResult
func digitKey(_ code: UInt16, _ flags: NSEvent.ModifierFlags, _ ch: String = "1") -> Bool {
    guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: p.windowNumber,
                                   context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code) else { return false }
    return p.performKeyEquivalent(with: e)
}
// (⌘ digits are the sizes: their checks are with ⌘1 … ⌘5 below)

// ── ⌃1 … ⌃6: the panel goes to a corner or an edge centre of its screen's visible frame, its size unchanged ───────────
if part("keys") {
    let m = chat.model
    let vis = QCQuiet.screen
    let gap: CGFloat = 85       // QCGeometry.bottomGap: where the panel first opens above the bottom
    func expected(_ code: Int, _ size: CGSize) -> CGPoint {
        let col = (code - 1) % 3, bottom = code <= 3
        let x = [vis.minX, vis.midX - size.width / 2, vis.maxX - size.width][col]
        return CGPoint(x: x, y: bottom ? vis.minY + gap : vis.maxY - size.height)
    }
    /// A ⌃ key through the panel's event entry (sendEvent: the path AppKit's own key events take, where ⌃ digits are no key equivalent)
    func ctrlKey(_ code: UInt16, _ ch: String, _ flags: NSEvent.ModifierFlags = .control) {
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: p.windowNumber,
                                    context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code) { p.sendEvent(e) }
    }
    for chatMode in [false, true] {
        let name = chatMode ? "chat" : "bar"
        chat.hide(); m.newChat(); m.field = ""
        if chatMode {
            var turn = QuickChatTurn(question: "q"); turn.answer = "a"; turn.phase = .done
            m.turns = [turn]
        }
        chat.open(); spin(0.5); spinQuiet(p)
        let size = p.frame.size
        // a first place, away from the six
        p.setFrame(NSRect(x: vis.minX + 700, y: vis.minY + 400, width: size.width, height: size.height), display: false)
        for i in 1...6 {
            ctrlKey(rowCodes[i - 1], String(i)); spin(0.15)
            let want = expected(i, size)
            check("\(name) ⌃\(i): the panel is at \(i <= 3 ? "bottom" : "top") \(["left", "centre", "right"][(i - 1) % 3])",
                  abs(p.frame.minX - want.x) < 0.5 && abs(p.frame.minY - want.y) < 0.5, "\(p.frame) wanted \(want)")
            check("\(name) ⌃\(i): the size is unchanged, the frame is on the screen", p.frame.size == size && vis.contains(p.frame), "\(p.frame.size) vs \(size)")
        }
        // the same keys by the other ways a layout gives them: the keypad, AZERTY's number row (no digit in the character), Caps Lock
        for (label, code, ch, flags) in [("keypad", padCodes[2], "3", NSEvent.ModifierFlags([.control, .numericPad])),
                                         ("AZERTY", rowCodes[3], "'", NSEvent.ModifierFlags([.control])),
                                         ("Caps Lock", rowCodes[1], "2", NSEvent.ModifierFlags([.control, .capsLock]))] {
            ctrlKey(code, ch, flags); spin(0.1)
            let n = [padCodes[2]: 3, rowCodes[3]: 4, rowCodes[1]: 2][code]!
            let want = expected(n, size)
            check("\(name) ⌃\(n) on the \(label) key places the panel", abs(p.frame.minX - want.x) < 0.5 && abs(p.frame.minY - want.y) < 0.5, "\(p.frame) wanted \(want)")
        }
        // performKeyEquivalent takes it too (the checks and any caller that asks the panel for key equivalents)
        digitKey(rowCodes[0], .control, "1"); spin(0.1)
        check("\(name) ⌃1 through performKeyEquivalent is taken and places the panel", abs(p.frame.minX - vis.minX) < 0.5 && abs(p.frame.minY - (vis.minY + gap)) < 0.5)
        // what is not ours: ⌃7, ⌃⇧1, a letter key — nothing moves
        let before = p.frame
        // (past the panel they would reach the field, which beeps at ⌃7 and ⌃⇧3: a silent stand-in has the keyboard meanwhile)
        let past = SilentKeySink.around(p) { ctrlKey(26, "7"); ctrlKey(rowCodes[2], "#", [.control, .shift]); ctrlKey(9, "v") }
        spin(0.1)
        check("\(name): ⌃7, ⌃⇧3 and ⌃V move nothing", p.frame == before, "\(p.frame)")
        check("\(name): ⌃7, ⌃⇧3 and ⌃V went on past the panel (to the silent stand-in)", past == 3, "\(String(describing: past))")
        // a move is no resize by hand: the size the user's logic keeps is the same one afterwards (fit() leaves the frame alone)
        chat.fit(); spin(0.3); spinQuiet(p)
        check("\(name): after a move fit() keeps the size", p.frame.size == size, "\(p.frame.size) vs \(size)")
        // a hidden panel isn't moved
        chat.hide()
        let hidden = p.frame
        ctrlKey(rowCodes[5], "6"); spin(0.1)
        check("\(name): a hidden panel stays", p.frame == hidden)
    }
    // an input method's composition in the field is committed before the key acts (not cut short by it, nor read as part of it)
    do {
        chat.hide(); m.newChat(); m.field = ""; chat.open(); spin(0.5); spinQuiet(p)
        if let tv = p.firstResponder as? NSTextView {
            tv.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            check("IME: the field has marked text before the key", tv.hasMarkedText())
            ctrlKey(rowCodes[2], "3"); spin(0.2)
            check("IME: ⌃3 commits the composition (no marked text, the text stays) and places the panel", !tv.hasMarkedText() && tv.string == "ni"
                  && abs(p.frame.maxX - vis.maxX) < 0.5, "marked \(tv.hasMarkedText()) text \(tv.string.debugDescription) \(p.frame)")
        } else { check("IME: the field has the keyboard", false, "\(String(describing: p.firstResponder))") }
        m.field = ""
    }
    // growth: the bar's top edge is held where it is, wherever the user (or ⌃) put it (QuickChat.fit): at the top it grows down,
    // at the bottom it grows down into the gap and then, stopped by the visible frame's bottom, up. It never leaves the screen.
    chat.hide(); m.newChat(); m.field = ""; chat.open(); spin(0.5); spinQuiet(p)
    for i in [2, 5] {
        ctrlKey(rowCodes[i - 1], String(i)); spin(0.2); spinQuiet(p)
        m.field = ""; spinQuiet(p)
        let base = p.frame
        m.field = Array(repeating: "line", count: 6).joined(separator: "\n"); spin(0.4); spinQuiet(p)
        check("bar at \(i == 2 ? "the bottom" : "the top"): the field's growth keeps the bar on the screen", vis.contains(p.frame) && p.frame.height > base.height, "\(base) -> \(p.frame)")
        // (at the bottom the growth first goes down into the gap, then the visible frame's bottom stops it and the bar rises)
        check("bar at \(i == 2 ? "the bottom" : "the top"): the top edge is held, or the bottom stopped at the frame's, as after a drag",
              abs(p.frame.maxY - base.maxY) < 0.5 || (i == 2 && abs(p.frame.minY - vis.minY) < 0.5 && p.frame.maxY > base.maxY), "\(base) -> \(p.frame)")
        m.field = ""; spinQuiet(p)
        check("bar at \(i == 2 ? "the bottom" : "the top"): back to its own height with the field", abs(p.frame.height - base.height) < 0.5, "\(base) -> \(p.frame)")
    }
    chat.hide(); m.newChat(); m.field = ""
}

// ── ⌘1 … ⌘5: the panel's size, its place kept ────────────────────────────────────────────────────────────────────
if part("keys") {
    let m = chat.model
    let vis0 = QCQuiet.screen
    func sizeKey(_ n: Int) {
        // a ⌘ key comes to the panel as a key equivalent (the key code is what is matched, never the character)
        let taken = digitKey(rowCodes[n - 1], .command, String(n))
        spin(0.15); spinQuiet(p)
        if !taken { check("⌘\(n) is taken", false) }
    }
    func placeKey(_ n: Int) {
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0, windowNumber: p.windowNumber,
                                    context: nil, characters: String(n), charactersIgnoringModifiers: String(n), isARepeat: false, keyCode: rowCodes[n - 1]) { p.sendEvent(e) }
        spin(0.15); spinQuiet(p)
    }
    /// The size each key asks for on screen `vis`, the panel being `cur` wide (nil height: the bar's, which follows its content)
    func asked(_ n: Int, cur: CGFloat, _ vis: NSRect) -> CGSize {
        [CGSize(width: 420, height: 440), CGSize(width: 520, height: 580), CGSize(width: 720, height: 760),
         CGSize(width: cur, height: vis.height), CGSize(width: 960, height: (vis.height * 0.7).rounded())][n - 1]
    }
    func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.5 }
    func chatTurn() -> QuickChatTurn { var t = QuickChatTurn(question: "q"); t.answer = "a"; t.phase = .done; return t }

    for chatMode in [false, true] {
        let name = chatMode ? "chat" : "bar"
        chat.hide(); m.newChat(); m.field = ""
        if chatMode { m.turns = [chatTurn()] }
        chat.open(); spin(0.5); spinQuiet(p)
        // anchored bottom right (⌃3), then top centre (⌃5): the corner or edge centre stays put through every size
        for (spotKey, spotName) in [(3, "bottom right"), (5, "top centre")] {
            placeKey(spotKey)
            for n in 1...5 {
                placeKey(spotKey)                                  // back to the place, at the size it has
                let before = p.frame
                sizeKey(n)
                let a = asked(n, cur: before.width, vis0)
                let wantW = min(a.width, vis0.width), wantH = chatMode ? min(a.height, vis0.height) : before.height
                check("\(name) ⌘\(n) at \(spotName): width \(wantW)\(chatMode ? ", height \(wantH)" : ", the height stays")",
                      near(p.frame.width, wantW) && near(p.frame.height, wantH), "\(p.frame) from \(before), asked \(a)")
                check("\(name) ⌘\(n) at \(spotName): the frame is on the screen", vis0.contains(p.frame), "\(p.frame)")
                // as tall as the screen, before or after: no vertical anchor can stay (a full-height panel is as much top as bottom)
                let tallChat = chatMode && (n == 4 || before.height >= vis0.height - 0.5)
                if spotKey == 3 {
                    check("\(name) ⌘\(n) at \(spotName): the right edge stays\(tallChat ? "" : ", and the bottom")",
                          near(p.frame.maxX, before.maxX) && (tallChat || near(p.frame.minY, before.minY)), "\(p.frame) from \(before)")
                } else {
                    check("\(name) ⌘\(n) at \(spotName): the centre stays\(tallChat ? "" : ", and the top edge")",
                          near(p.frame.midX, before.midX) && (tallChat || near(p.frame.maxY, before.maxY)), "\(p.frame) from \(before)")
                }
            }
        }
        // a key that is not ours does nothing: ⌘6, ⌘0, ⌘⇧1, ⌘⌥1, ⌃⌘2, a letter key with ⌘ and the old ⌃⌥ digits (through both
        // entries: a key that is not ours would go on into the field through sendEvent)
        let before = p.frame
        digitKey(rowCodes[5], .command, "6"); digitKey(29, .command, "0"); digitKey(rowCodes[0], [.command, .shift], "!")
        digitKey(rowCodes[0], [.command, .option], "¡"); digitKey(rowCodes[1], [.command, .control], "2"); digitKey(9, .command, "1")
        for n in 1...5 {
            let ch = ["¡", "™", "£", "¢", "∞"][n - 1]
            digitKey(rowCodes[n - 1], [.control, .option], ch)
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .option], timestamp: 0, windowNumber: p.windowNumber,
                                        context: nil, characters: ch, charactersIgnoringModifiers: String(n), isARepeat: false,
                                        keyCode: rowCodes[n - 1]) { p.sendEvent(e) }
        }
        spin(0.15); spinQuiet(p)
        check("\(name): ⌘6, ⌘0, ⌘⇧1, ⌥⌘1, ⌃⌘2, a letter with ⌘ and ⌃⌥1 – ⌃⌥5 do not size it", p.frame == before, "\(p.frame) from \(before)")
        // the keypad's digit, the same, the number row, Caps Lock, and AZERTY (the key gives an apostrophe: the key code is what counts)
        digitKey(padCodes[0], [.command, .numericPad], "1"); spin(0.15); spinQuiet(p)
        check("\(name): the keypad's ⌘1 sizes it (Small: 420 wide)", near(p.frame.width, 420), "\(p.frame)")
        digitKey(rowCodes[1], .command, "2"); spin(0.15); spinQuiet(p)
        check("\(name): ⌘2 on the number row sizes it (Standard: 520 wide)", near(p.frame.width, 520), "\(p.frame)")
        digitKey(padCodes[4], [.command, .numericPad, .capsLock], "5"); spin(0.15); spinQuiet(p)
        check("\(name): the keypad's ⌘5 with Caps Lock sizes it (Wide: 960 wide)", near(p.frame.width, min(960, vis0.width)), "\(p.frame)")
        digitKey(rowCodes[3], .command, "'"); spin(0.15); spinQuiet(p)
        check("\(name): ⌘4 on AZERTY sizes it (Tall)\(chatMode ? ": the screen's height" : ", the width stays")",
              chatMode ? near(p.frame.height, vis0.height) : near(p.frame.width, 960), "\(p.frame)")
        // a hidden panel is not the key window: a ⌘ digit is not taken and sizes nothing
        chat.hide()
        let hidden = p.frame
        let took = digitKey(rowCodes[0], .command, "1"); spin(0.15)
        check("\(name): a hidden panel ignores ⌘1 (not taken, no size)", !took && p.frame == hidden, "\(p.frame) \(took)")
    }

    // the user's size is the new one afterwards. The chat: Large, then the bar (no turns), then the chat again: it opens at the
    // size ⌘ digits set, as it would at a hand-made one; the bar's height after the chat's resize is what it was (barExtra untouched).
    chat.hide(); m.newChat(); m.field = ""; chat.open(); spin(0.5); spinQuiet(p)
    let barHeight = p.frame.height
    m.turns = [chatTurn()]; spin(0.5); spinQuiet(p)
    sizeKey(3)
    check("remembered: Large in the chat is 720 × 760", near(p.frame.width, 720) && near(p.frame.height, 760), "\(p.frame)")
    m.turns = []; spin(0.5); spinQuiet(p)
    check("remembered: back in the bar the width is the new one and the height is the bar's own", near(p.frame.width, 720) && near(p.frame.height, barHeight), "\(p.frame) bar was \(barHeight)")
    m.turns = [chatTurn()]; spin(0.5); spinQuiet(p)
    check("remembered: the chat comes back at 720 × 760", near(p.frame.width, 720) && near(p.frame.height, 760), "\(p.frame)")
    sizeKey(1)
    m.turns = []; spin(0.5); spinQuiet(p); m.turns = [chatTurn()]; spin(0.5); spinQuiet(p)
    check("remembered: a later Small is the chat's size too (420 × 440)", near(p.frame.width, 420) && near(p.frame.height, 440), "\(p.frame)")
    // a resize by hand after a ⌘ digit's size still works as ever (the live resize's own path)
    p.beginResize(); p.setFrame(NSRect(x: p.frame.minX, y: p.frame.minY, width: 500, height: 600), display: false); p.endResize(); spin(0.3); spinQuiet(p)
    m.turns = []; spin(0.5); spinQuiet(p); m.turns = [chatTurn()]; spin(0.5); spinQuiet(p)
    check("remembered: a hand-made size still wins afterwards (500 × 600)", near(p.frame.width, 500) && near(p.frame.height, 600), "\(p.frame)")

    // a ⌃ digit on a smaller screen shrinks a chat to it, and the chat keeps that height (chatHeight) like a resize by hand: the
    // bar and the chat again come back at it, not at the taller one
    chat.hide(); m.newChat(); m.field = ""; m.turns = [chatTurn()]; chat.open(); spin(0.5); spinQuiet(p)
    sizeKey(3)
    QCQuiet.screen = NSRect(x: vis0.minX, y: vis0.minY, width: 700, height: 500)
    placeKey(1)
    check("move onto a smaller screen: the chat is held to it (700 × 500)", near(p.frame.width, 700) && near(p.frame.height, 500) && QCQuiet.screen.contains(p.frame), "\(p.frame)")
    m.turns = []; spin(0.5); spinQuiet(p); m.turns = [chatTurn()]; spin(0.5); spinQuiet(p)
    check("move onto a smaller screen: the chat's remembered height is the held one", near(p.frame.height, 500), "\(p.frame)")
    QCQuiet.screen = vis0

    // a small screen: the size is held to its visible frame, the panel stays on it. Same place as the big one (the far corner of
    // the world), 700 × 500.
    chat.hide(); m.newChat(); m.field = ""
    QCQuiet.screen = NSRect(x: vis0.minX, y: vis0.minY, width: 700, height: 500)
    let small = QCQuiet.screen
    m.turns = [chatTurn()]; chat.open(); spin(0.5); spinQuiet(p)
    check("small screen: the chat opens inside it", small.contains(p.frame), "\(p.frame) in \(small)")
    for (n, w, h) in [(1, 420.0, 440.0), (2, 520.0, 500.0), (3, 700.0, 500.0), (4, 520.0, 500.0), (5, 700.0, 350.0)] {
        sizeKey(2)                                                       // 520 wide, so Tall keeps that width
        sizeKey(n)
        check("small screen ⌘\(n): \(Int(w)) × \(Int(h)), held to the screen", near(p.frame.width, CGFloat(w)) && near(p.frame.height, CGFloat(h)) && small.contains(p.frame), "\(p.frame) in \(small)")
    }
    QCQuiet.screen = vis0
    chat.hide(); m.newChat(); m.field = ""

    // a laptop's screen, 1440 × 875: two sizes in a row from a place keep that place each time, however large the panel is (a big
    // panel at the bottom left has its centre well inside the screen; its place is the edges it touches)
    let laptop = NSRect(x: vis0.minX, y: vis0.minY, width: 1440, height: 875)
    QCQuiet.screen = laptop
    for chatMode in [false, true] {
        let name = chatMode ? "chat" : "bar"
        chat.hide(); m.newChat(); m.field = ""
        if chatMode { m.turns = [chatTurn()] }
        chat.open(); spin(0.5); spinQuiet(p)
        func held(_ spot: Int) -> Bool {
            let f = p.frame
            switch spot {
            case 1: return near(f.minX, laptop.minX) && near(f.minY, laptop.minY + 85)
            case 3: return near(f.maxX, laptop.maxX) && near(f.minY, laptop.minY + 85)
            default: return near(f.midX, laptop.midX) && near(f.maxY, laptop.maxY)
            }
        }
        for spot in [1, 3, 5] {
            for (a, b) in [(3, 1), (5, 1), (3, 5), (5, 3), (1, 5)] {
                placeKey(spot)
                sizeKey(a)
                check("laptop screen, \(name): ⌃\(spot), ⌘\(a) keeps the place", held(spot) && laptop.contains(p.frame), "\(p.frame)")
                sizeKey(b)
                check("laptop screen, \(name): ⌃\(spot), ⌘\(a), ⌘\(b) keeps the place", held(spot) && laptop.contains(p.frame), "\(p.frame)")
                if chatMode {
                    let want = asked(b, cur: 0, laptop)
                    check("laptop screen, chat: ⌘\(b) after ⌘\(a) is \(Int(want.width)) × \(Int(want.height))", near(p.frame.width, want.width) && near(p.frame.height, want.height), "\(p.frame)")
                }
            }
        }
    }
    QCQuiet.screen = vis0
    chat.hide(); m.newChat(); m.field = ""

    // the least sizes and the screen, in the plain function: below the content's least size it is the least; past the screen, the screen
    let big = NSRect(x: 0, y: 0, width: 2400, height: 1400), cur = NSRect(x: 1000, y: 600, width: 500, height: 400)
    let least = QCGeometry.resized(cur, width: 100, height: 100, in: big, minWidth: QuickChatRoot.minWidth, minHeight: QuickChatRoot.minWindowHeight)
    check("clamp: a size below the content's least is the least", near(least.width, QuickChatRoot.minWidth) && near(least.height, QuickChatRoot.minWindowHeight), "\(least)")
    let most = QCGeometry.resized(cur, width: 5000, height: 5000, in: big, minWidth: QuickChatRoot.minWidth, minHeight: QuickChatRoot.minWindowHeight)
    check("clamp: a size past the screen is the screen, the frame on it", most == big, "\(most)")
    let edge = QCGeometry.resized(NSRect(x: 2300, y: 0, width: 100, height: 400), width: 500, height: 600, in: big, minWidth: 320, minHeight: 200)
    check("clamp: a frame that would run off the screen is pulled back on it", big.contains(edge), "\(edge)")
    check("nearest place: the centre's third and half", QCGeometry.nearest(NSRect(x: 100, y: 100, width: 200, height: 200), in: big) == QCSpot(across: .left, down: .bottom)
          && QCGeometry.nearest(NSRect(x: 1100, y: 1000, width: 200, height: 200), in: big) == QCSpot(across: .centre, down: .top)
          && QCGeometry.nearest(NSRect(x: 2100, y: 900, width: 200, height: 200), in: big) == QCSpot(across: .right, down: .top))
    // the keys list shows them
    let rows = QCKeysView.rows(opener: "⌃⇧Space").map { $0.0 + " " + $0.1 }.joined(separator: "\n")
    check("the keys list names ⌘1 – ⌘5 with the sizes, then ⌃1 – ⌃6, and no ⌘1 – ⌘4 presets or ⌃⌥ digits",
          rows.contains("⌘1 – ⌘5") && rows.contains("⌃1 – ⌃6") && !rows.contains("⌃⌥") && !rows.contains("Sonnet, Opus") && !rows.contains("Fable: High")
          && rows.contains("Small") && rows.contains("Standard") && rows.contains("Large") && rows.contains("Tall") && rows.contains("Wide")
          && rows.range(of: "⌘1 – ⌘5")!.lowerBound < rows.range(of: "⌃1 – ⌃6")!.lowerBound, rows)
}

// ── the panel's place, kept for each display (Checks/panel/displayplaces.swift) ─────────────────────────────────────────────────
if part("keys") { panelFrameChecks() }

// ── the opener's presets: ⌃⇧Space, ⇧⌘Space, ⌥Space, then Other… and Off; ⌃⇧Space for a new install; a saved one is kept ──
if part("keys") {
    typealias S = QuickChatShortcut
    check("the presets are ⌃⇧Space, ⇧⌘Space, ⌥Space, in that order", S.presets.map(\.title) == ["⌃⇧Space", "⇧⌘Space", "⌥Space"], "\(S.presets.map(\.title))")
    check("the presets' key is Space, and none is ⌘Space, ⌃Space, ⌃⌥Space or ⌥⇧Space",
          S.presets.allSatisfy { $0.keyCode == UInt32(kVK_Space) } && ![S.commandSpace, S.controlSpace, S.controlOptionSpace, S.optionShiftSpace].contains { S.presets.contains($0) })
    check("a new install's shortcut is ⌃⇧Space (the settings struct, and a file without the key)",
          QuickChatSettings().shortcut == .controlShiftSpace && QuickChatSettings().shortcut.title == "⌃⇧Space"
          && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data("{}".utf8)))?.shortcut == .controlShiftSpace)
    func tail(_ s: S) -> [String] { GeneralPage.shortcutChoices(for: s).suffix(2).map { "\($0.id)=\($0.title)" } }
    let fresh = GeneralPage.shortcutChoices(for: .standard).map { $0.title }
    check("the Settings row: the three presets, Other…, Off", fresh == ["⌃⇧Space", "⇧⌘Space", "⌥Space", "Other…", "Off"], "\(fresh)")
    // an old saved ⌃Space (as a settings file of the earlier version holds it) survives, is no preset, and shows as Other… with its note
    do {
        var saved = QuickChatSettings(); saved.shortcut = .controlSpace
        let old = try JSONEncoder().encode(saved)
        let back = try JSONDecoder().decode(QuickChatSettings.self, from: old)
        check("a saved ⌃Space is kept as it is on reading the settings", back.shortcut == .controlSpace && back.shortcutOn, "\(back.shortcut.title)")
        check("a saved ⌃Space is no preset", !back.shortcut.isPreset)
        check("a saved ⌃Space shows as the recorded Other… key, by its title", tail(back.shortcut) == ["record=⌃Space", "off=Off"], "\(tail(back.shortcut))")
        check("a saved ⌃Space keeps its clash note", back.shortcut.clash(symbolic: [:]) == "⌃Space switches to the previous input source in macOS.", "\(String(describing: back.shortcut.clash(symbolic: [:])))")
    } catch { check("a saved ⌃Space decodes", false, "\(error)") }
    for (name, want) in [("controlSpace", S.controlSpace), ("commandSpace", S.commandSpace), ("optionSpace", S.optionSpace), ("optionShiftSpace", S.optionShiftSpace)] {
        let d = try? JSONDecoder().decode(QuickChatSettings.self, from: Data(#"{"shortcut":"\#(name)"}"#.utf8))
        check("an oldest settings file naming \(name) keeps it", d?.shortcut == want, "\(String(describing: d?.shortcut.title))")
    }
    // clash(): ⌘Space is Spotlight, ⌃Space and ⌃⌥Space switch input sources (⌃⌥Space where macOS has it on), the new presets are free
    func symbolic(_ id: String, mods: Int, on: Bool = true) -> [String: Any] {
        [id: ["enabled": NSNumber(value: on), "value": ["parameters": [NSNumber(value: 32), NSNumber(value: 49), NSNumber(value: mods)]]]]
    }
    check("clash: ⌘Space opens Spotlight", S.commandSpace.clash(symbolic: [:]) == "⌘Space opens Spotlight in macOS.", "\(String(describing: S.commandSpace.clash(symbolic: [:])))")
    check("clash: ⌃Space switches input source", S.controlSpace.clash(symbolic: [:])?.contains("input source") == true)
    check("clash: ⌃⌥Space is flagged where macOS has it on",
          S.controlOptionSpace.clash(symbolic: symbolic("61", mods: 1 << 18 | 1 << 19))?.contains("next input source") == true
          && S.controlOptionSpace.clash(symbolic: [:]) == nil)
    check("clash: ⌃Space switched off in macOS is not flagged, and ⌘Space moved to another key is not either",
          S.controlSpace.clash(symbolic: symbolic("60", mods: 1 << 18, on: false)) == nil && S.commandSpace.clash(symbolic: symbolic("64", mods: 1 << 20 | 1 << 17)) == nil)
    check("clash: ⌃⇧Space, ⇧⌘Space and ⌥Space clash with nothing as macOS ships", S.presets.allSatisfy { $0.clash(symbolic: [:]) == nil })
    check("only ⌥Space and ⇧⌘Space have a note: the non-breaking space line, and the Siri line",
          S.optionSpace.info == "⌥Space normally types a non-breaking space; with this shortcut it opens cl_quick instead."
          && S.shiftCommandSpace.info == "On macOS 27 with Siri's AI on, ⇧⌘Space may ask Siri about the window instead; pick another if it does."
          && S.controlShiftSpace.info == nil && S.controlSpace.info == nil)
    check("none of the presets is refused", S.presets.allSatisfy { $0.refused == nil })
}

// A recorded shortcut is named by its key as printed, never by the Shift character (⌃⇧1 is "⌃⇧1", not "⌃⇧!")
if part("keys") {
    if let us = QuickChatShortcut.layoutData(id: "com.apple.keylayout.US") {
        func n(_ code: Int) -> String? { QuickChatShortcut.keyName(keyCode: UInt32(code), layout: us) }
        check("US layout: the 1 key is named 1", n(18) == "1", "\(String(describing: n(18)))")
        check("US layout: a letter key is the capital (A, Z, K)", n(0) == "A" && n(6) == "Z" && n(40) == "K", "\(String(describing: n(0))) \(String(describing: n(6))) \(String(describing: n(40)))")
        check("US layout: symbol keys are named without Shift (/ , ; =)", n(44) == "/" && n(43) == "," && n(41) == ";" && n(24) == "=", "\(String(describing: n(44))) \(String(describing: n(43))) \(String(describing: n(41)))")
        check("special keys keep their names on any layout", n(kVK_Space) == "Space" && n(kVK_Return) == "Return" && n(kVK_LeftArrow) == "←" && n(kVK_F5) == "F5")
        let hold = UInt32(controlKey | shiftKey)
        let old = QuickChatShortcut(keyCode: 18, key: "!", carbonModifiers: hold)       // as an older version kept it
        check("a stored shifted label shows as the key (⌃⇧! → ⌃⇧1)", old.shownKey == (QuickChatShortcut.keyName(keyCode: 18) ?? "!") && old.title.hasPrefix("⌃⇧"), old.title)
        check("a letter with Shift keeps its capital, modifiers in macOS's order (⌥⇧A)", QuickChatShortcut(keyCode: 0, key: "A", carbonModifiers: UInt32(optionKey | shiftKey)).title == "⌥⇧" + (QuickChatShortcut.keyName(keyCode: 0) ?? "A"))
    } else { print("skip: US layout checks (no com.apple.keylayout.US on this Mac)") }
    // with no layout at all the stored name stands
    check("no layout data: the key's code has no name, the stored one stays", QuickChatShortcut.keyName(keyCode: 18, layout: nil) == nil
          && QuickChatShortcut.keyName(keyCode: UInt32(kVK_Space), layout: nil) == "Space")
}

// ── ⌘⇧C: the latest complete answer to the pasteboard (an injectable one, never the operator's) ──────────────────
if part("pictures") {
    let stub = ProcessInfo.processInfo.environment["QC_STUB_PATH"] ?? ""
    let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("copy-check")
    try? FileManager.default.createDirectory(at: dir.appendingPathComponent("work"), withIntermediateDirectories: true)
    let m = chat.model
    chat.hide(); m.newChat(); spin(0.3)
    let pb = NSPasteboard(name: NSPasteboard.Name("cl-quick-copy-check-\(ProcessInfo.processInfo.processIdentifier)"))
    pb.clearContents()
    let realPasteboard = m.pasteboard
    m.pasteboard = pb
    defer { pb.releaseGlobally(); m.pasteboard = realPasteboard }
    func key(_ ch: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = [.command, .shift]) -> Bool {
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: p.windowNumber,
                                       context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code) else { return false }
        return p.performKeyEquivalent(with: e)
    }
    // nothing yet: the key is taken and copies nothing
    pb.setString("before", forType: .string)
    check("⌘⇧C with no answer: taken, the pasteboard untouched", key("C", 8) && pb.string(forType: .string) == "before", "\(pb.string(forType: .string) ?? "nil")")
    // a real answer from the stand-in `claude`
    var t = QuickChatTarget(Profile(id: "copy-check", name: "Main", folder: dir.appendingPathComponent("folder").path))
    t.workFolder = dir.appendingPathComponent("work").path
    t.account = AccountKey(account: "u-copy"); t.email = "alex@example.com"
    signedInFolder(dir.appendingPathComponent("folder"), uuid: "u-copy", email: "alex@example.com")
    // (a chat model of its own talks to the stand-in; its finished turn is then put on the panel's model, which the keys reach)
    let s = QuickChatModel()
    s.target = t
    s.resolveClaude = { $0(stub) }
    s.freshTarget = { _, done in done(t) }
    s.field = "hello"; s.send()
    let end = Date().addingTimeInterval(8)
    while s.turns.last?.phase != .done, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    let answer = s.turns.last?.answer ?? ""
    s.shutdown()
    m.turns = s.turns; m.level = nil; spin(0.2)
    check("copy: the stand-in answered", s.turns.last?.phase == .done && !answer.isEmpty, "\(String(describing: s.turns.last))")
    check("copy: not copied before the key", m.copied == nil && pb.string(forType: .string) == "before")
    check("copy: ⌘⇧C is taken and puts the answer on the pasteboard", key("C", 8) && pb.string(forType: .string) == answer, "\(pb.string(forType: .string) ?? "nil") vs \(answer)")
    check("copy: it is plain text only, nothing else on the pasteboard", Set(pb.types ?? []).isSubset(of: [.string, NSPasteboard.PasteboardType("NSStringPboardType")]) && pb.pasteboardItems?.count == 1, "\(String(describing: pb.types))")
    check("copy: the answer's footer says Copied", m.copied == m.turns.last?.id)
    // Cyrillic (the C key gives "с"/"С"), and Caps Lock; other letters do nothing
    pb.clearContents(); m.copied = nil
    check("copy: Cyrillic ⌘⇧C (С on the C key) copies", key("С", 8) && pb.string(forType: .string) == answer)
    pb.clearContents()
    check("copy: Cyrillic ⌘⇧C with Caps Lock on copies", key("с", 8, [.command, .shift, .capsLock]) && pb.string(forType: .string) == answer)
    pb.clearContents(); pb.setString("other", forType: .string)
    _ = key("M", 46)                                       // ⌘⇧M: not ours
    check("copy: another letter does not copy", pb.string(forType: .string) == "other")
    // ⌘C (no shift) is still the selection's: with nothing selected it copies nothing of the answer
    pb.clearContents(); pb.setString("other", forType: .string)
    (p.firstResponder as? QCTextView)?.pasteboard = pb         // the field's own copy writes to its pasteboard: this one's, not the user's
    _ = key("c", 8, [.command]); spin(0.2)
    (p.firstResponder as? QCTextView)?.pasteboard = .general
    check("copy: ⌘C without Shift does not copy the answer", pb.string(forType: .string) != answer || answer == "other")
    // the footer's Copy button copies the same (and flashes the same tick)
    pb.clearContents(); m.copied = nil
    if let first = m.turns.last { m.copyAnswer(of: first) }
    check("copy: a click on Copy puts the answer there too", pb.string(forType: .string) == answer && m.copied != nil)
    // while a later answer streams: the previous complete one is copied
    var live = QuickChatTurn(question: "next"); live.answer = "half an ans"; live.phase = .streaming
    m.turns.append(live)
    pb.clearContents(); m.copied = nil
    check("streaming: ⌘⇧C copies the previous complete answer", key("C", 8) && pb.string(forType: .string) == answer && m.copied == m.turns[0].id, "\(pb.string(forType: .string) ?? "nil")")
    // a lone streaming answer: nothing, the pasteboard as it was
    m.turns = [live]
    pb.clearContents(); pb.setString("kept", forType: .string); m.copied = nil
    check("streaming, no earlier answer: ⌘⇧C copies nothing (taken, pasteboard untouched)", key("C", 8) && pb.string(forType: .string) == "kept" && m.copied == nil)
    // a stopped answer counts, a failed or empty one never
    var stopped = QuickChatTurn(question: "s", answer: "partial text"); stopped.phase = .stopped
    var failedT = QuickChatTurn(question: "f", answer: "broken"); failedT.phase = .failed
    m.turns = [stopped, failedT]
    check("a stopped answer is copied, a later failed one skipped", key("C", 8) && pb.string(forType: .string) == "partial text")
    m.newChat()
    try? FileManager.default.removeItem(at: dir)
}

// ── images: ⌘V with a picture, thumbnails over the field, the message line, nothing on disk ────────────────────────
// A pasteboard of the checks' own (the operator's clipboard is never touched), the bar's field reading it, and a chat model
// of its own on the stand-in `claude` for what is sent. Fixtures (two image files and a text file, for the file cases) are
// made under build/ only.
if part("pictures") {
    let passedBefore = passed, failedBefore = failed
    func png(_ w: Int, _ h: Int, noise: Bool = false, alpha: Bool = true, _ c: (UInt8, UInt8, UInt8) = (220, 40, 40)) -> Data {
        let spp = alpha ? 4 : 3
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: spp,
                                         hasAlpha: alpha, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let base = rep.bitmapData else { return Data() }
        for y in 0..<h {
            let row = base + y * rep.bytesPerRow
            if noise { arc4random_buf(row, w * spp) }
            for x in 0..<w where !noise {
                row[x * spp] = c.0; row[x * spp + 1] = c.1; row[x * spp + 2] = UInt8((x * 255 / max(1, w - 1)) & 0xFF)
                if alpha { row[x * spp + 3] = 255 }
            }
            if noise && alpha { for x in 0..<w { row[x * spp + 3] = 255 } }
        }
        return rep.representation(using: .png, properties: [:]) ?? Data()
    }
    func pixels(_ i: QCImage) -> Int { Int(max(i.pixels.width, i.pixels.height)) }
    func b64(_ i: QCImage) -> Int { (i.payload.data.count + 2) / 3 * 4 }
    func prepared(_ d: Data) -> QCImage? { if case .success(let i) = QCImages.prepare(d) { return i }; return nil }
    func ls(_ url: URL) -> [String] {
        (FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])?.allObjects as? [URL] ?? [])
            .map { u in let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]); return "\(u.path) \(v?.fileSize ?? -1) \(v?.contentModificationDate?.timeIntervalSince1970 ?? 0)" }
            .sorted()
    }

    // the scaling and encoding, on their own
    let small = prepared(png(2, 2))
    check("images: a 2×2 picture stays 2×2 (never enlarged) and goes as PNG", small.map { pixels($0) == 2 && $0.payload.mediaType == "image/png" } == true, "\(String(describing: small?.pixels))")
    let big = prepared(png(4000, 2500))
    check("images: a 4000×2500 picture is scaled to 1568 on its long side, keeping its shape",
          big.map { pixels($0) == 1568 && abs($0.pixels.height - 980) <= 1 } == true, "\(String(describing: big?.pixels))")
    let tall = prepared(png(1000, 3000))
    check("images: a tall one is capped on its height", tall.map { Int($0.pixels.height) == 1568 && Int($0.pixels.width) == 523 } == true, "\(String(describing: tall?.pixels))")
    let noisyPhoto = prepared(png(2400, 1800, noise: true, alpha: false))
    check("images: the per-image target is 1 MB of base64", QCImages.maxBase64 == 1_000_000)
    check("images: a large photo (no transparency) goes as a JPEG under 1 MB of base64, at most 1568 px",
          noisyPhoto.map { $0.payload.mediaType == "image/jpeg" && b64($0) <= QCImages.maxBase64 && pixels($0) <= 1568 } == true,
          "\(String(describing: noisyPhoto?.payload.mediaType)) \(noisyPhoto.map(b64) ?? -1) \(String(describing: noisyPhoto?.pixels))")
    let noisyAlpha = prepared(png(2400, 1800, noise: true, alpha: true))
    check("images: a large picture with an alpha channel falls back to JPEG (flattened on white) under 1 MB of base64",
          noisyAlpha.map { $0.payload.mediaType == "image/jpeg" && b64($0) <= QCImages.maxBase64 && pixels($0) <= 1568 } == true,
          "\(String(describing: noisyAlpha?.payload.mediaType)) \(noisyAlpha.map(b64) ?? -1) \(String(describing: noisyAlpha?.pixels))")
    if case .failure(let why) = QCImages.prepare(Data("not an image".utf8)) { check("images: text is no image", why == .notAnImage) } else { check("images: text is no image", false) }
    check("images: the bytes sent are PNG or JPEG", [small, big, noisyPhoto, noisyAlpha].compactMap { $0 }.allSatisfy {
        $0.payload.mediaType == "image/png" ? $0.payload.data.starts(with: [0x89, 0x50, 0x4E, 0x47]) : $0.payload.data.starts(with: [0xFF, 0xD8, 0xFF]) })
    // a TIFF and a JPEG (what Preview and a camera give) come out as pictures too
    let rep = NSBitmapImageRep(data: png(30, 20))
    check("images: TIFF data is taken", rep?.tiffRepresentation.flatMap(prepared) != nil)
    check("images: JPEG data is taken", rep?.representation(using: .jpeg, properties: [.compressionFactor: 0.9]).flatMap(prepared) != nil)

    // what a pasteboard holds
    let ipb = NSPasteboard(name: NSPasteboard.Name("n-uf.cl-quick.image-checks"))
    func putI(_ f: (NSPasteboard) -> Void) { ipb.clearContents(); f(ipb) }
    let fixtures = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("image-fixtures")
    try? FileManager.default.createDirectory(at: fixtures, withIntermediateDirectories: true)
    let fileA = fixtures.appendingPathComponent("shot-a.png"), fileB = fixtures.appendingPathComponent("shot-b.png"), fileT = fixtures.appendingPathComponent("notes.docx")       // a file the chat can't read
    try? png(40, 30).write(to: fileA); try? png(30, 40, (20, 200, 40)).write(to: fileB); try? Data("notes".utf8).write(to: fileT)
    putI { $0.setData(png(10, 10), forType: .png) }
    check("images: a picture alone is for the chat (paste and drop)", QCImages.found(in: ipb, forPaste: true) != nil && QCImages.found(in: ipb, forPaste: false) != nil)
    putI { $0.setString("cells", forType: .string); $0.setData(png(10, 10), forType: .png) }
    check("images: text with a picture of it (a spreadsheet's cells) is a text paste", QCImages.found(in: ipb, forPaste: true) == nil)
    check("images: …but a drop of it is a picture", QCImages.found(in: ipb, forPaste: false) != nil)
    putI { $0.setString("shot-a.png", forType: .string); $0.writeObjects([fileA as NSURL]) }
    check("images: a copied image file (Finder gives its name as text too) is an image paste", QCImages.found(in: ipb, forPaste: true)?.sources.count == 1)
    putI { _ = $0.writeObjects([fileT as NSURL]) }
    check("images: a copied file the chat can't read is left to the field (it pastes the name)", QCImages.found(in: ipb, forPaste: true) == nil)
    check("images: …and a drop of it names it as unreadable", QCImages.found(in: ipb, forPaste: false)?.unsupported == [".docx"])
    putI { $0.setString("plain words", forType: .string) }
    check("images: plain text is no image", QCImages.found(in: ipb, forPaste: true) == nil && QCImages.found(in: ipb, forPaste: false) == nil)
    check("images: a drag of text alone is not an image drag", !QCImages.isImageDrag(ipb))
    putI { $0.setData(png(10, 10), forType: .png) }
    check("images: a drag with picture data is an image drag", QCImages.isImageDrag(ipb))

    // the bar: ⌘V with a picture adds a thumbnail and inserts no text
    chat.hide(); chat.model.newChat(); chat.open(); spin(0.5); spinQuiet(p)
    guard let tv = p.firstResponder as? QCTextView else { print("FAIL images: the bar's field has the keyboard"); exit(1) }
    tv.pasteboard = ipb
    func cmdV() -> Bool {
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: p.windowNumber,
                                       context: nil, characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9) else { return false }
        return p.performKeyEquivalent(with: e)
    }
    func waitImages(_ n: Int, _ secs: TimeInterval = 6) {
        let end = Date().addingTimeInterval(secs)
        while (chat.model.images.count != n || chat.model.preparing != 0), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }
    let m0 = chat.model
    let tall0 = p.frame.height
    putI { $0.setData(png(300, 200), forType: .png) }
    check("images: ⌘V with a picture is taken", cmdV())
    waitImages(1); spin(0.4); spinQuiet(p)
    check("images: ⌘V with PNG data adds one thumbnail", m0.images.count == 1 && m0.preparing == 0, "\(m0.images.count)")
    // (a picture's chip stands in the text, one attachment character and no words: Checks/panel/anchorchips.swift)
    check("images: …and inserts no text (only the picture's chip)", tv.string == "\u{FFFC}" && QCAnchorText.stripped(m0.field).isEmpty && QCAnchorText.tags(in: m0.field).count == 1, "\(tv.string.debugDescription)")
    check("images: the thumbnail is a real picture", m0.images.first.map { $0.thumbnail.size.width > 0 && $0.thumbnail.size.height > 0 } == true)
    let tall1 = p.frame.height
    // (and by the few points a line with a chip in it is taller than a plain one: measured here from the field's own layout)
    let chipExtra: CGFloat = {
        guard let lm = tv.layoutManager, let tc = tv.textContainer else { return 0 }
        lm.ensureLayout(for: tc)
        return max(0, ceil(lm.usedRect(for: tc).height) - ceil((tv.font ?? .systemFont(ofSize: 15)).boundingRectForFont.height))
    }()
    check("images: the bar grew to hold the card row, by its height and its gap (and the chip line's extra \(chipExtra) pt)",
          abs((tall1 - tall0) - (QCAttachRow.height + 8 + chipExtra)) < 3, "\(tall0) → \(tall1), chip extra \(chipExtra)")
    putI { $0.setData(NSBitmapImageRep(data: png(100, 100))?.tiffRepresentation ?? Data(), forType: .tiff) }
    _ = cmdV(); waitImages(2); spin(0.4)
    check("images: ⌘V with TIFF data adds a second", m0.images.count == 2, "\(m0.images.count)")
    check("images: the bar did not change height for the second one (no wobble)", abs(p.frame.height - tall1) < 0.5, "\(tall1) → \(p.frame.height)")
    putI { _ = $0.writeObjects([fileA as NSURL, fileB as NSURL]) }
    _ = cmdV(); waitImages(4); spin(0.4)
    check("images: ⌘V with two image files adds both", m0.images.count == 4, "\(m0.images.count)")
    check("images: the bar still the same height with four", abs(p.frame.height - tall1) < 0.5, "\(tall1) → \(p.frame.height)")
    putI { $0.setData(png(20, 20), forType: .png) }
    _ = cmdV(); waitImages(5); spin(0.3)
    check("images: a fifth is taken", m0.images.count == 5)
    check("images: no note while all fit", m0.imageNote == nil, "\(String(describing: m0.imageNote))")
    putI { $0.setData(png(20, 20), forType: .png) }
    _ = cmdV(); waitImages(5); spin(0.3)
    check("images: a sixth is left out", m0.images.count == 5, "\(m0.images.count)")
    check("images: and the note says so, in one line", m0.imageNote == "Up to 5 images go with a message; one was left out.", "\(String(describing: m0.imageNote))")
    check("images: the bar did not grow for the note beyond one note line", p.frame.height < tall1 + 30, "\(tall1) → \(p.frame.height)")
    // removal: ✕ (removeImage) and Delete in an empty field
    let first = m0.images[0].id
    m0.removeImage(first); spin(0.2)
    check("images: ✕ removes that picture", m0.images.count == 4 && !m0.images.contains { $0.id == first } && m0.imageNote == nil)
    // (the text holds the chips of the pictures left: Delete in it takes a chip; Delete in a field with no text at all, pictures
    // with no chip left, takes the last picture)
    tv.string = ""; m0.field = ""
    let handled = tv.delegate?.textView?(tv, doCommandBy: #selector(NSResponder.deleteBackward(_:))) ?? false
    check("images: Delete in an empty field removes the last picture", handled && m0.images.count == 3, "\(handled) \(m0.images.count)")
    tv.string = "x"
    let kept = tv.delegate?.textView?(tv, doCommandBy: #selector(NSResponder.deleteBackward(_:))) ?? false
    check("images: Delete in a field with text is the text view's own", !kept && m0.images.count == 3)
    tv.string = ""
    while m0.removeLastImage() {}
    spin(0.4); spinQuiet(p)
    check("images: all removed, the bar is its old height again", m0.images.isEmpty && abs(p.frame.height - tall0) < 0.5, "\(tall0) → \(p.frame.height)")
    // text paste is the text view's own: a picture is not taken when the paste is text (on a pasteboard of this check's own,
    // never the user's clipboard)
    let gen = NSPasteboard(name: NSPasteboard.Name("cl_quick.checks.images-text.\(UUID().uuidString)"))
    defer { gen.releaseGlobally() }
    tv.pasteboard = gen
    gen.clearContents(); gen.setString("pasted words", forType: .string); gen.setData(png(10, 10), forType: .png)
    _ = cmdV(); spin(0.3)
    check("images: ⌘V with text and a picture on it pastes the text and attaches nothing", tv.string == "pasted words" && m0.images.isEmpty, "\(tv.string.debugDescription) \(m0.images.count)")
    tv.string = ""; m0.field = ""
    gen.clearContents()
    tv.pasteboard = ipb
    // a drop of files: images attach, others are said; a drop of nothing the chat takes is left alone
    putI { _ = $0.writeObjects([fileA as NSURL, fileT as NSURL]) }
    check("images: a drop of an image and a file the chat can't read is taken", m0.attachFromDrop(ipb))
    waitImages(1); spin(0.3)
    check("images: the image attached, the other named", m0.images.count == 1 && m0.imageNote == "cl_quick can't read .docx files yet.", "\(m0.images.count) \(String(describing: m0.imageNote))")
    putI { _ = $0.writeObjects([fileT as NSURL]) }
    check("images: a drop of only a file it can't read attaches nothing and says why", m0.attachFromDrop(ipb) && m0.images.count == 1 && m0.imageNote == "cl_quick can't read .docx files yet.")
    putI { $0.setString("words", forType: .string) }
    check("images: a drop of text is not taken (the field's own)", !m0.attachFromDrop(ipb))
    // the drag lands on the panel: its hosting view takes it as a drop, not a press; no drag surface is registered for drags
    check("images: the panel's view is a drag destination for files and pictures", cv.registeredDraggedTypes.contains(.fileURL) && cv.registeredDraggedTypes.contains(.png))
    var surfaces = 0, registered = 0
    func walkDrag(_ v: NSView) { if v is QCDragView { surfaces += 1; if !v.registeredDraggedTypes.isEmpty { registered += 1 } }; v.subviews.forEach(walkDrag) }
    walkDrag(cv)
    check("images: drag surfaces exist and none takes a drag itself (a drop reaches the panel's view, never a window move)", surfaces > 0 && registered == 0, "\(surfaces) \(registered)")
    final class FakeDrag: NSObject, NSDraggingInfo {
        let pb: NSPasteboard
        init(_ pb: NSPasteboard) { self.pb = pb }
        var draggingDestinationWindow: NSWindow? { nil }
        var draggingSourceOperationMask: NSDragOperation { .every }
        var draggingLocation: NSPoint { .zero }
        var draggedImageLocation: NSPoint { .zero }
        var draggedImage: NSImage? { nil }
        var draggingPasteboard: NSPasteboard { pb }
        var draggingSource: Any? { nil }
        var draggingSequenceNumber: Int { 1 }
        var draggingFormation: NSDraggingFormation = .default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func slideDraggedImage(to screenPoint: NSPoint) {}
        func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?, classes classArray: [AnyClass],
                                    searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
        func resetSpringLoading() {}
    }
    putI { _ = $0.writeObjects([fileB as NSURL]) }
    let fake = FakeDrag(ipb)
    check("images: a drag of an image file over the panel is a copy", cv.draggingEntered(fake) == .copy && m0.dropTarget)
    check("images: dropping it attaches the image and ends the outline", cv.performDragOperation(fake) && !m0.dropTarget)
    waitImages(2); spin(0.3)
    check("images: the dropped image is a thumbnail", m0.images.count == 2, "\(m0.images.count)")
    cv.draggingExited(fake)
    putI { $0.setString("words", forType: .string) }
    check("images: a text drag is not taken by the panel's view as images", cv.draggingEntered(FakeDrag(ipb)) != .copy || !m0.dropTarget)
    while m0.removeLastImage() {}; m0.imageNote = nil
    tv.pasteboard = .general
    m0.newChat()
    spin(0.3)

    // sent: a chat model of its own on the stand-in `claude`; the message line the stand-in reads, and nothing written
    let stub = ProcessInfo.processInfo.environment["QC_STUB_PATH"] ?? ""
    let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("images-check")
    try? FileManager.default.removeItem(at: dir)
    try? FileManager.default.createDirectory(at: dir.appendingPathComponent("work"), withIntermediateDirectories: true)
    let argsFile = dir.appendingPathComponent("args.txt").path
    try? "mode=ok\nargs=\(argsFile)\n".write(to: dir.appendingPathComponent("stub.conf"), atomically: true, encoding: .utf8)
    let m = QuickChatModel()
    var tg = QuickChatTarget(Profile(id: "images-check", name: "Main", folder: dir.appendingPathComponent("folder").path))
    tg.workFolder = dir.appendingPathComponent("work").path
    tg.account = AccountKey(account: "u-images"); tg.email = "alex@example.com"
    signedInFolder(dir.appendingPathComponent("folder"), uuid: "u-images", email: "alex@example.com")
    m.target = tg
    m.resolveClaude = { $0(stub) }
    m.freshTarget = { _, done in done(tg) }
    do {   // the listing the two "nothing was written" checks compare: only the installed app's waiting/ is left out
        let fp = Files.folder.path
        let base = ["\(fp)/settings.json 355 1.0", "\(fp)/waiting 96 5.0", "\(fp)/waiting/open.log 291 2.0"]
        let kept = supportListing(base)
        check("support listing: what the installed app writes under waiting/ is left out (appearing, going, rewritten)",
              kept == ["\(fp)/settings.json 355 1.0"] && supportListing(base + ["\(fp)/waiting/a/b 0 3.0"]) == kept
              && supportListing(["\(fp)/settings.json 355 1.0"]) == kept)
        check("support listing: …and so is the waiting folder's own line (its modified time moves with the installed app's writes)",
              supportListing(["\(fp)/settings.json 355 1.0", "\(fp)/waiting 128 9.0"]) == kept
              && supportListing(["\(fp)/waiting 64 1.0", "\(fp)/settings.json 355 1.0"]) == kept)
        check("support listing: …a picture or any file or folder written anywhere else still differs, so the check still fails on it",
              supportListing(base + ["\(fp)/image-1.png 10 3.0"]) != kept && supportListing(base + ["\(fp)/work/p/pic.png 10 3.0"]) != kept
              && supportListing(base + ["\(fp)/waitingroom/pic.png 10 3.0"]) != kept && supportListing(base + ["\(fp)/waitingroom 10 3.0"]) != kept
              && supportListing(["\(fp)/settings.json 356 1.0"]) != kept
              && supportListing(["\(fp)/settings.json 355 9.0"]) != kept && supportListing([]) != kept)
        check("support listing: a difference is named by path only", supportDiff(kept, kept + ["\(fp)/image-1.png 10 3.0"]) == "+[\"~support/image-1.png\"] -[] rewritten or touched: []")
    }
    let support = supportListing(ls(Files.folder)), work = ls(dir.appendingPathComponent("work"))
    let tmp = Set((try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? [])
    func attach(_ srcs: [QCImages.Source], _ n: Int) {
        var landed = false
        m.attach(QCImages.Found(sources: srcs)) { landed = true }
        let end = Date().addingTimeInterval(6)
        while (!landed || m.images.count != n), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }
    func answered(_ n: Int) {
        let end = Date().addingTimeInterval(8)
        while !(m.turns.count == n && m.turns.last?.phase == .done), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }
    // an image alone
    attach([.data(png(64, 48))], 1)
    let sentImage = m.images.first
    m.send()
    check("images: an image alone is a message (a turn with no text and the image)", m.turns.count == 1 && m.turns[0].question.isEmpty && m.turns[0].images.count == 1, "\(m.turns.count)")
    check("images: sending empties the attachments", m.images.isEmpty && m.preparing == 0)
    answered(1)
    check("images: the image-only message was answered", m.turns.last?.phase == .done, "\(String(describing: m.turns.last?.phase))")
    // text and two images
    attach([.data(png(120, 80, (10, 10, 200))), .file(fileB)], 2)
    let two = m.images
    m.field = "What changed?"
    m.send()
    answered(2)
    check("images: text and two images was answered", m.turns.last?.phase == .done && m.turns.last?.images.count == 2, "\(String(describing: m.turns.last?.phase))")
    // a plain message
    m.field = "thanks"; m.send(); answered(3)
    // a retry sends the same images again
    m.again(); answered(3)
    let lines = ((try? String(contentsOfFile: argsFile + ".in", encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    check("images: the stand-in got four message lines (image alone, text with two images, plain, the retry)", lines.count == 4, "\(lines.count)")
    func blocks(_ i: Int) -> [[String: Any]]? {
        guard i < lines.count, let o = (try? JSONSerialization.jsonObject(with: Data(lines[i].utf8))) as? [String: Any] else { return nil }
        return (o["message"] as? [String: Any])?["content"] as? [[String: Any]]
    }
    func plain(_ i: Int) -> String? {
        guard i < lines.count, let o = (try? JSONSerialization.jsonObject(with: Data(lines[i].utf8))) as? [String: Any] else { return nil }
        return (o["message"] as? [String: Any])?["content"] as? String
    }
    // (each picture goes after a block of its label, "[Image N: name]": Anchors.swift)
    check("images: line 1 is the image's label and the image, and no text of the user's", blocks(0)?.map { $0["type"] as? String } == ["text", "image"]
          && blocks(0)?.first?["text"] as? String == "[Image 1: image.png]", "\(String(describing: blocks(0)?.map { $0["type"] as Any }))")
    let src0 = blocks(0)?.last?["source"] as? [String: Any]
    check("images: line 1's image is the base64 of what was attached",
          src0?["type"] as? String == "base64" && src0?["media_type"] as? String == "image/png"
          && Data(base64Encoded: src0?["data"] as? String ?? "") == sentImage?.payload.data)
    check("images: line 2 is label, image, label, image, then the text", blocks(1)?.map { $0["type"] as? String } == ["text", "image", "text", "image", "text"], "\(String(describing: blocks(1)?.map { $0["type"] as Any }))")
    check("images: line 2's text is the question, its labels number the pictures", blocks(1)?.last?["text"] as? String == "What changed?"
          && Array((blocks(1) ?? []).compactMap { $0["text"] as? String }.dropLast()).count == 2
          && ((blocks(1) ?? []).compactMap { $0["text"] as? String }.dropLast()).allSatisfy { $0.hasPrefix("[Image ") && $0.hasSuffix("]") },
          "\((blocks(1) ?? []).compactMap { $0["text"] as? String })")
    check("images: …numbered 1 and 2, named by what was sent", (blocks(1) ?? []).compactMap { $0["text"] as? String }.prefix(2).enumerated().allSatisfy { i, t in t.hasPrefix("[Image \(i + 1): ") },
          "\((blocks(1) ?? []).compactMap { $0["text"] as? String })")
    check("images: line 2's images are the two attached, in order",
          (blocks(1) ?? []).filter { $0["type"] as? String == "image" }.enumerated().allSatisfy { i, b in
              Data(base64Encoded: ((b["source"] as? [String: Any])?["data"] as? String) ?? "") == two[i].payload.data })
    check("images: line 3 is a plain string message", plain(2) == "thanks", "\(String(describing: plain(2)))")
    check("images: the retry of the plain message is plain too", plain(3) == "thanks", "\(String(describing: plain(3)))")
    m.turns.removeAll()
    m.images = []
    // retry of an image message keeps its images
    attach([.data(png(32, 32))], 1)
    m.field = "again please"; m.send(); answered(1); m.again(); answered(1)
    let lines2 = ((try? String(contentsOfFile: argsFile + ".in", encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    check("images: Ask again sends the same images again", lines2.count == 6 && lines2[4].contains("\"image\"") && lines2[5].contains("\"image\""), "\(lines2.count)")
    m.shutdown()
    // nothing written: the app's folder, the work folder and the temp folder (no picture files) are as they were
    check("images: nothing was written to the app's support folder (outside waiting/, which the installed app writes)",
          supportListing(ls(Files.folder)) == support, supportDiff(support, supportListing(ls(Files.folder))))
    check("images: nothing was written to the work folder", ls(dir.appendingPathComponent("work")) == work, "\(ls(dir.appendingPathComponent("work")))")
    let newTmp = Set((try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? []).subtracting(tmp)
        .filter { ["png", "jpg", "jpeg", "tiff", "tif", "heic"].contains(($0 as NSString).pathExtension.lowercased()) }
    check("images: no picture file was made in the temp folder", newTmp.isEmpty, "\(newTmp)")
    ipb.clearContents()
    try? FileManager.default.removeItem(at: fixtures)
    print("  images: \(passed - passedBefore) of \(passed + failed - passedBefore - failedBefore) checks passed")
}

// ── images, review fixes: shared set-up (a chat model of its own on the stand-in `claude`, under build/ only) ────────────────
struct ImageFixChat {
    let m: QuickChatModel
    let dir: URL
    let argsFile: String
    /// The stand-in's process id (it writes it when it starts; a restarted chat has another).
    var pid: String {
        ((try? String(contentsOfFile: argsFile, encoding: .utf8)) ?? "").split(separator: "\n").first { $0.hasPrefix("PID ") }.map { String($0.dropFirst(4)) } ?? ""
    }
    /// The message lines the stand-in has read, from all its processes.
    var lines: [String] { ((try? String(contentsOfFile: argsFile + ".in", encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    func imageBlocks(_ line: String) -> Int {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              let c = (o["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return 0 }
        return c.filter { $0["type"] as? String == "image" }.count
    }
    func answered(_ n: Int) {
        // a ceiling, not a wait: the loop ends as soon as the turn is done (a loaded Mac starts the stand-in late)
        let end = Date().addingTimeInterval(40)
        while !(m.turns.count == n && m.turns.last?.phase == .done), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }
    /// Attaches and waits until they are in (or refused): `done` is called either way.
    func attach(_ srcs: [QCImages.Source], files: [URL] = [], unsupported: [String] = []) {
        var landed = false
        m.attach(QCImages.Found(sources: srcs, files: files, unsupported: unsupported)) { landed = true }
        let end = Date().addingTimeInterval(8)
        while !landed, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }
}
func imageFixChat(_ name: String, conf: String = "", mode: String = "ok") -> ImageFixChat {
    let stub = ProcessInfo.processInfo.environment["QC_STUB_PATH"] ?? ""
    let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent(name)
    try? FileManager.default.removeItem(at: dir)
    try? FileManager.default.createDirectory(at: dir.appendingPathComponent("work"), withIntermediateDirectories: true)
    let argsFile = dir.appendingPathComponent("args.txt").path
    try? "mode=\(mode)\nargs=\(argsFile)\n\(conf)".write(to: dir.appendingPathComponent("stub.conf"), atomically: true, encoding: .utf8)
    let m = QuickChatModel()
    var tg = QuickChatTarget(Profile(id: name, name: "Main", folder: dir.appendingPathComponent("folder").path))
    tg.workFolder = dir.appendingPathComponent("work").path
    tg.account = AccountKey(account: "u-\(name)"); tg.email = "alex@example.com"
    signedInFolder(dir.appendingPathComponent("folder"), uuid: "u-\(name)", email: "alex@example.com")
    m.target = tg
    m.resolveClaude = { $0(stub) }
    m.freshTarget = { _, done in done(tg) }
    return ImageFixChat(m: m, dir: dir, argsFile: argsFile)
}
/// A picture that doesn't compress: random pixels.
func noisyPNG(_ w: Int, _ h: Int) -> Data {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 3,
                                     hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let base = rep.bitmapData else { return Data() }
    for y in 0..<h { arc4random_buf(base + y * rep.bytesPerRow, w * 3) }
    return rep.representation(using: .png, properties: [:]) ?? Data()
}

// a chat holds about 20 MB of pictures (the API takes 32 MB a request, the whole conversation each time): past the cap
// further attachments are refused with one line; a new chat starts from nothing. A retry that carries images starts a new
// `claude` (the running one holds the pictures already); a retry of a plain message stays in the running one.
if part("pictures") {
    let c = imageFixChat("images-cap"), m = c.m
    check("image cap: a chat takes about 20 MB of base64", QCImages.chatCap == 20_000_000)
    let noisy = noisyPNG(800, 800)
    guard case .success(let one) = QCImages.prepare(noisy) else { print("FAIL image cap: the fixture prepares"); exit(1) }
    let X = one.base64Size
    m.imageCap = 2 * X + 100
    let refusal = "This chat holds as many images as it can; start a new chat (⌘N) for more."
    c.attach([.data(noisy)]); c.attach([.data(noisy)])
    check("image cap: two fit", m.images.count == 2 && m.imageNote == nil, "\(m.images.count) \(String(describing: m.imageNote))")
    c.attach([.data(noisy)])
    check("image cap: a third is refused, with the one-line note", m.images.count == 2 && m.imageNote == refusal, "\(m.images.count) \(String(describing: m.imageNote))")
    check("image cap: nothing is left preparing", m.preparing == 0)
    m.field = "two"; m.send(); c.answered(1)
    c.attach([.data(noisy)])
    check("image cap: after sending them the chat is at its cap: a new one is refused, nothing is read", m.images.isEmpty && m.imageNote == refusal && m.preparing == 0, "\(m.images.count) \(String(describing: m.imageNote))")
    m.newChat()
    c.attach([.data(noisy)])
    check("image cap: a new chat (⌘N) takes pictures again", m.images.count == 1 && m.imageNote == nil, "\(m.images.count) \(String(describing: m.imageNote))")
    m.imageCap = QCImages.chatCap
    m.newChat()

    // retry on a live process
    let r = imageFixChat("images-retry"), n = r.m
    n.field = "plain"; n.send(); r.answered(1)
    let pid1 = r.pid
    n.again(); r.answered(1)
    check("retry: a plain message is asked again in the same `claude`", !pid1.isEmpty && r.pid == pid1, "\(pid1) \(r.pid)")
    r.attach([.data(noisyPNG(40, 40))])
    n.field = "look"; n.send(); r.answered(2)
    let pid2 = r.pid
    n.again(); r.answered(1)
    check("retry: a message with a picture starts a new `claude` (the old one holds the picture already)", !pid2.isEmpty && r.pid != pid2, "\(pid2) \(r.pid)")
    check("retry: …with that message alone, and says it is a new chat", n.turns.count == 1 && n.turns[0].question == "look" && n.accountNote?.spoken.contains("New chat") == true, "\(n.turns.count) \(String(describing: n.accountNote))")
    check("retry: the picture went once to each `claude`, none got it twice", r.lines.count == 4 && r.lines.map(r.imageBlocks) == [0, 0, 1, 1], "\(r.lines.map(r.imageBlocks))")
    n.shutdown()
    m.shutdown()
    try? FileManager.default.removeItem(at: c.dir); try? FileManager.default.removeItem(at: r.dir)
}

// an image still being read when the chat is cleared (⌘N, the chat removed) does not land in the emptied field
if part("pictures") {
    let slowPNG = noisyPNG(3000, 3000)      // a second or so to read, scale and encode
    let c = imageFixChat("images-clear"), m = c.m
    var landed = false
    m.field = "kept?"
    m.attach(QCImages.Found(sources: [.data(slowPNG)])) { landed = true }
    check("clear: the picture is being prepared", m.preparing == 1 && m.images.isEmpty)
    m.newChat()
    let end = Date().addingTimeInterval(20)
    while !landed, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    check("clear: ⌘N while preparing leaves the field empty (no picture, no note), nothing preparing", landed && m.images.isEmpty && m.field.isEmpty && m.imageNote == nil && m.preparing == 0,
          "\(landed) \(m.images.count) \(m.preparing) \(String(describing: m.imageNote))")
    // the chat removed (Remove cl_quick data…) clears the same way: on the shared bar's model
    let cm = chat.model
    landed = false
    cm.attach(QCImages.Found(sources: [.data(slowPNG)])) { landed = true }
    chat.closeForRemoval()
    let end2 = Date().addingTimeInterval(20)
    while !landed, Date() < end2 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    check("clear: the chat removed while preparing leaves no picture", landed && cm.images.isEmpty && cm.preparing == 0, "\(landed) \(cm.images.count)")
    // a picture attached after the clear does land
    c.attach([.data(noisyPNG(40, 40))])
    check("clear: a picture attached after it lands", m.images.count == 1, "\(m.images.count)")
    // keepField (another profile picked) keeps what is there and what is being read
    var landed3 = false
    m.attach(QCImages.Found(sources: [.data(noisyPNG(60, 60))])) { landed3 = true }
    m.newChat(keepField: true)
    let end3 = Date().addingTimeInterval(8)
    while !landed3, Date() < end3 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    check("clear: a new chat that keeps the field also keeps pictures being read", m.images.count == 2, "\(m.images.count)")
    m.shutdown()
    try? FileManager.default.removeItem(at: c.dir)
}

// a picture of more than 100 megapixels is refused from its header, before any decoding, with one line
if part("pictures") {
    // a PNG that is only a header (IHDR, an empty IDAT, IEND) claiming 20000 × 20000 pixels: nothing to decode, 400 MP claimed
    func crc32(_ bytes: [UInt8]) -> UInt32 {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 { var c = UInt32(i); for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }; table[i] = c }
        var c: UInt32 = 0xFFFFFFFF
        for b in bytes { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFFFFFF
    }
    func be(_ v: UInt32) -> [UInt8] { [UInt8(v >> 24), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
    func chunk(_ type: String, _ body: [UInt8]) -> [UInt8] { be(UInt32(body.count)) + Array(type.utf8) + body + be(crc32(Array(type.utf8) + body)) }
    /// A real PNG, 1 bit per pixel, all white: a few tens of KB, though it claims w × h pixels.
    func headerOnlyPNG(_ w: UInt32, _ h: UInt32) -> Data {
        let row = Int((w + 7) / 8) + 1
        let raw = Data(repeating: 0, count: row * Int(h))
        guard let deflated = try? (raw as NSData).compressed(using: .zlib) as Data else { return Data() }
        let adler = (UInt32(raw.count % 65521) << 16) | 1     // Adler-32 of n zero bytes: s1 stays 1, s2 is n mod 65521
        var d: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        d += chunk("IHDR", be(w) + be(h) + [1, 0, 0, 0, 0])
        d += chunk("IDAT", [0x78, 0x9C] + [UInt8](deflated) + be(adler))
        d += chunk("IEND", [])
        return Data(d)
    }
    let hugeData = headerOnlyPNG(20000, 20000)
    if case .failure(let why) = QCImages.prepare(hugeData) { check("pixels: 400 megapixels is refused as too many pixels, unread", why == .tooManyPixels, "\(why)") }
    else { check("pixels: 400 megapixels is refused", false) }
    // a normal size on the same path still goes (and is not mistaken for it)
    check("pixels: the limit is 100 megapixels", QCImages.maxPixels == 100_000_000)
    if case .failure(let why) = QCImages.prepare(headerOnlyPNG(10001, 10000)) { check("pixels: just over 100 megapixels is refused too", why == .tooManyPixels, "\(why)") }
    else { check("pixels: just over 100 megapixels is refused too", false) }
    if case .failure(let why) = QCImages.prepare(headerOnlyPNG(4000, 2500)) { check("pixels: 10 megapixels is not refused for its size", why != .tooManyPixels, "\(why)") }
    else { check("pixels: 10 megapixels is not refused for its size", true) }
    check("pixels: the note says so in one line",
          QCAttach.note(failures: [.tooManyPixels]) == "An image has too many pixels to read (over 100 megapixels).")
}

// Paste in the field's context menu is enabled with only a picture on the pasteboard (the text view alone greys it out)
if part("pictures") {
    guard let root = panel()?.contentView, let tv = firstTextView(root) else { print("FAIL paste menu: the bar's text field"); exit(1) }
    let pb = NSPasteboard(name: NSPasteboard.Name("n-uf.cl-quick.image-paste-menu-checks"))
    let oldPB = tv.pasteboard
    tv.pasteboard = pb
    let item = NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    let other = NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    pb.clearContents(); pb.setData(noisyPNG(20, 20), forType: .png)
    check("paste menu: Paste is enabled with only a picture on the pasteboard (menu item)", tv.validateMenuItem(item))
    check("paste menu: …and through validateUserInterfaceItem", tv.validateUserInterfaceItem(item))
    // other items are the text view's own: Copy is greyed out with nothing selected, whatever is on the pasteboard
    tv.string = ""
    check("paste menu: Copy (nothing selected) stays disabled", !tv.validateMenuItem(other))
    tv.pasteboard = oldPB
    pb.clearContents()
}

// a file with several images is read at its primary image, not at index 0 (a HEIC with a small first picture and the
// primary one second: 10 × 10 square first, 40 × 30 primary)
if part("pictures") {
    func solid(_ w: Int, _ h: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 0.8, green: 0.1, blue: 0.1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
    let out = NSMutableData()
    if let d = CGImageDestinationCreateWithData(out, "public.heic" as CFString, 2, nil), let a = solid(10, 10), let b = solid(40, 30) {
        CGImageDestinationAddImage(d, a, nil)
        CGImageDestinationAddImage(d, b, [kCGImagePropertyPrimaryImage: true] as CFDictionary)
        if CGImageDestinationFinalize(d), let s = CGImageSourceCreateWithData(out as CFData, nil), CGImageSourceGetPrimaryImageIndex(s) == 1 {
            if case .success(let i) = QCImages.prepare(out as Data) {
                // (ImageIO hands back the 10 pt picture as the primary's embedded thumbnail, so only the shape is compared)
                check("primary: a multi-image file is read at its primary image (4:3), not at index 0 (square)", i.pixels.width / i.pixels.height > 1.2, "\(i.pixels)")
            } else { check("primary: the multi-image file is read", false) }
        } else { print("  primary: this Mac writes no HEIC with a second primary image; skipped") }
    } else { print("  primary: no HEIC encoder here; skipped") }
}

// the ✕ on an attached picture's thumbnail removes it, and neither it nor the tile moves the window. The bar's own views
// are hosted in a window of their own (titled like the panel, far off every screen, never key): the real panel is
// click-through in the checks, so a press is delivered to this one, through NSWindow.sendEvent as a click is.
final class OffscreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }   // stays off every screen
    override var canBecomeKey: Bool { false }
}
/// The ✕ marks among a window's control marks: 28 pt squares (other controls are 28 too) side by side one card's pitch apart on
/// one line, as the two ✕ of two attached cards are (the card's width and the gap between cards). Empty when there are none.
func attachCloses(_ all: [NSView]) -> [NSView] {
    let s = all.map { ($0, $0.convert($0.bounds, to: nil)) }
        .filter { $0.1.width == QCRemoveImageButton.side && $0.1.height == QCRemoveImageButton.side }.sorted { $0.1.minX < $1.1.minX }
    for (i, a) in s.enumerated() {
        for b in s[(i + 1)...] where abs(a.1.minY - b.1.minY) < 1 && abs((b.1.minX - a.1.minX) - (QCAttachRow.tile + QCAttachRow.gap)) < 1 { return [a.0, b.0] }
    }
    return []
}
for chatWindow in [false, true] where part("pictures") {
    let mode = chatWindow ? "chat window" : "bar"
    let c = imageFixChat("images-x\(chatWindow)"), m = c.m
    if chatWindow { m.turns = [oneTurn()] }           // a chat on screen: the field box with its picture row, under the answer
    c.attach([.data(noisyPNG(40, 40)), .data(noisyPNG(48, 48))])
    let ids = m.images.map(\.id)
    QCAttachHover.forced = true           // the ✕ shows with no pointer here (it is there only while a card is hovered)
    let win = OffscreenWindow(contentRect: NSRect(x: -30000, y: -30000, width: 760, height: chatWindow ? 580 : 262), styleMask: QuickChatPanel.style, backing: .buffered, defer: false)
    win.titleVisibility = .hidden
    win.titlebarAppearsTransparent = true
    win.contentView = QuickChatHostingView(rootView: QuickChatRoot(model: m))
    win.alphaValue = 0.01
    win.orderFrontRegardless()
    win.setFrameOrigin(NSPoint(x: -30000, y: -30000))      // a titled window is put on a screen when ordered in: moved off at once
    spin(0.8)
    func marks(_ v: NSView, _ out: inout [NSView]) { if v is QCControlMarkView { out.append(v) }; v.subviews.forEach { marks($0, &out) } }
    var ms: [NSView] = []
    marks(win.contentView!, &ms)
    func targets() -> [NSView] {
        var all: [NSView] = []
        marks(win.contentView!, &all)
        return attachCloses(all)
    }
    func click(_ pt: NSPoint) {
        func ev(_ t: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: t, location: pt, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: win.windowNumber, context: nil, eventNumber: 7, clickCount: 1, pressure: 1)!
        }
        win.sendEvent(ev(.leftMouseDown)); spin(0.05); win.sendEvent(ev(.leftMouseUp)); spin(0.3)
    }
    var xs = targets()
    check("✕ (\(mode)): one 28 pt target for each attached picture", xs.count == 2, "\(xs.count)")
    var moves = 0
    let oldDrag = QCDragView.drag
    QCDragView.drag = { _, _ in moves += 1 }          // a press that reached a drag surface would start a move
    if let first = xs.first {
        let r = first.convert(first.bounds, to: nil)
        // a click near the corner of the target, not only its middle
        click(NSPoint(x: r.minX + 2, y: r.minY + 2))
        check("✕ (\(mode)): a click near the corner of its 28 pt target removes that picture (the first)", m.images.map(\.id) == Array(ids.dropFirst()), "\(m.images.count)")
        // the other card moves into the first's place, and its ✕ with it
        spin(0.3)
        click(NSPoint(x: r.midX, y: r.midY))
        check("✕ (\(mode)): a click in the middle of the other (now in the first's place) removes it too", m.images.isEmpty, "\(m.images.count)")
    }
    QCDragView.drag = oldDrag
    check("✕ (\(mode)): neither click started a window move", moves == 0, "\(moves)")
    win.orderOut(nil)
    QCAttachHover.forced = nil
    // the same, on the real panel (it is click-through here, so only where a press would land is looked at): every point of
    // a card (it opens the picture on a press), is the hosting view's, never a drag surface; the ✕ is only there while hovered
    if !chatWindow, let pw = panel() {
        let cm = chat.model
        chat.open(); spin(0.3)
        cm.newChat(); spin(0.2)
        var landed = false
        cm.attach(QCImages.Found(sources: [.data(noisyPNG(40, 40)), .data(noisyPNG(44, 44))])) { landed = true }
        while !landed { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        spin(0.6)
        var rm: [NSView] = []
        marks(pw.contentView!, &rm)
        let rx = rm.filter { let r = $0.convert($0.bounds, to: nil); return r.width == QCAttachRow.tile && r.height == QCAttachRow.tile }
        check("✕ (panel): one 112 pt card for each picture, and no ✕ while nothing is hovered", rx.count == 2 && attachCloses(rm).isEmpty, "\(rx.count) \(attachCloses(rm).count)")
        if let first = rx.first {
            let r = first.convert(first.bounds, to: nil)
            func wrong(_ rect: NSRect, step: CGFloat) -> Int {
                var n = 0
                for x in stride(from: rect.minX + 0.5, to: rect.maxX, by: step) { for y in stride(from: rect.minY + 0.5, to: rect.maxY, by: step) {
                    let h = QCDragView.hit(at: NSPoint(x: x, y: y), in: pw)
                    if h == nil || h is QCDragView { n += 1 }
                } }
                return n
            }
            check("✕ (panel): no point of the 112 pt card is a drag surface or outside the panel", wrong(r, step: 2) == 0, "\(wrong(r, step: 2))")
            // the empty part of the row (right of the last card, which fits the width here) drags the panel, as the box around it does
            if let last = rx.last {
                let e = last.convert(last.bounds, to: nil)
                let probes = [NSPoint(x: e.maxX + 30, y: e.midY), NSPoint(x: e.maxX + 30, y: e.maxY + 6), NSPoint(x: e.maxX + 100, y: e.midY)]
                check("✕ (panel): the empty part of the attach row is a drag surface", probes.allSatisfy { QCDragView.hit(at: $0, in: pw) is QCDragView },
                      "\(probes.map { String(describing: QCDragView.hit(at: $0, in: pw)) })")
            }
        }
        cm.newChat()
    }
    m.shutdown()
    try? FileManager.default.removeItem(at: c.dir)
}

// ── files: PDFs and text files attached like pictures (Sources/Attachments.swift), nothing on disk ───────────────────────────
// The fixtures are sample files under build/ (sparse ones stand in for the big ones: a file over its limit is refused before
// it is read, so its bytes are never touched). What is sent is read off the stand-in `claude`'s record of its message lines.
if part("pictures") {
    let passedBefore = passed, failedBefore = failed
    let fx = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("file-fixtures")
    try? FileManager.default.removeItem(at: fx)
    try? FileManager.default.createDirectory(at: fx, withIntermediateDirectories: true)
    func makePDF(_ pages: Int) -> Data {
        let doc = PDFDocument()
        for i in 0..<pages {
            let img = NSImage(size: NSSize(width: 160, height: 100), flipped: false) { r in
                NSColor.white.setFill(); r.fill()
                NSString(string: "Sample invoice 42").draw(at: NSPoint(x: 10, y: 40), withAttributes: nil)
                return true
            }
            if let pg = PDFPage(image: img) { doc.insert(pg, at: i) }
        }
        return doc.dataRepresentation() ?? Data()
    }
    func put(_ name: String, _ data: Data) -> URL { let u = fx.appendingPathComponent(name); try? data.write(to: u); return u }
    func sparse(_ name: String, _ size: UInt64) -> URL {
        let u = fx.appendingPathComponent(name)
        FileManager.default.createFile(atPath: u.path, contents: nil)
        if let h = try? FileHandle(forWritingTo: u) { try? h.truncate(atOffset: size); try? h.close() }
        return u
    }
    let pdfData = makePDF(1)
    let pdfFile = put("sample.pdf", pdfData), csvFile = put("sample.csv", Data("a,b\n1,2".utf8))
    let mdFile = put("notes.md", Data("# Notes\n\nSome sample notes.\n".utf8)), swiftFile = put("tool.swift", Data("let x = 1\n".utf8))
    let tsFile = put("app.ts", Data("export const n: number = 1\n".utf8)), jsonFile = put("data.json", Data(#"{"a":1}"#.utf8))
    let bomFile = put("bom.txt", Data([0xEF, 0xBB, 0xBF]) + Data("with a mark".utf8))
    let latin1 = put("latin1.txt", Data([0x63, 0x61, 0x66, 0xE9, 0x20, 0xFF, 0xFE]))          // "café" in Latin-1: not UTF-8
    let binaryText = put("binary.txt", Data([0x61, 0x00, 0x62]))
    let emptyFile = put("empty.txt", Data("  \n".utf8))
    let docxFile = put("report.docx", Data("PK".utf8)), zipFile = put("archive.zip", Data("PK".utf8)), rtfFile = put("memo.rtf", Data(#"{\rtf1 hi}"#.utf8))
    let noExt = put("blob", Data([0x01, 0x02, 0x03]))
    let fakePDF = put("fake.pdf", Data("this is not a pdf".utf8))
    let longPDF = put("long.pdf", makePDF(101)), hundredPDF = put("hundred.pdf", makePDF(100))
    let hugePDF = sparse("huge.pdf", 33_000_000), bigPDF = sparse("big.pdf", 16_000_000), bigText = sparse("big.txt", 2_400_000)
    let lockedURL = fx.appendingPathComponent("locked.pdf")
    _ = PDFDocument(data: pdfData)?.write(to: lockedURL, withOptions: [.userPasswordOption: "pw", .ownerPasswordOption: "pw2"])
    let image = put("pic.png", noisyPNG(20, 20))
    let folder = fx.appendingPathComponent("a folder"); try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    // what a file is
    check("files: limits are 100 pages a PDF and a chat, 400 KB a text file and a chat, 5 attachments",
          QCFiles.maxPDFPages == 100 && QCFiles.maxChatPages == 100 && QCFiles.maxTextBytes == 400_000 && QCFiles.maxChatText == 400_000 && QCImages.maxCount == 5)
    check("files: a PDF is held to what an empty chat takes as base64: 15 MB", QCFiles.pdfLimit == 15_000_000, "\(QCFiles.pdfLimit)")
    func kind(_ u: URL) -> QCFiles.Kind { QCFiles.classify(u) }
    check("files: a .pdf is a PDF", kind(pdfFile) == .pdf)
    check("files: a picture is an image", kind(image) == .image)
    check("files: csv, md, swift, json and ts (not video) are text", [csvFile, mdFile, swiftFile, jsonFile, tsFile, bomFile].allSatisfy { kind($0) == .text })
    check("files: .docx is unsupported by its extension", kind(docxFile) == .unsupported(".docx"), "\(kind(docxFile))")
    check("files: .zip is unsupported by its extension", kind(zipFile) == .unsupported(".zip"), "\(kind(zipFile))")
    check("files: rich text (markup, not words) is unsupported", kind(rtfFile) == .unsupported(".rtf"), "\(kind(rtfFile))")
    check("files: a file with no extension and no known type is unsupported, by its name", kind(noExt) == .unsupported("blob"), "\(kind(noExt))")
    check("files: …but one macOS knows by name (Makefile) is source code", kind(put("Makefile", Data("all:\n".utf8))) == .text)
    check("files: a folder is unsupported, by its name", kind(folder) == .unsupported("a folder"), "\(kind(folder))")
    check("files: a type that conforms to public.source-code but isn't listed (.pas) is text", kind(put("unit.pas", Data("begin end.".utf8))) == .text)
    check("files: …and one macOS has no type for (.scala) is in the list", kind(put("a.scala", Data("object A".utf8))) == .text)

    // making one
    func ok(_ r: Result<QCFile, QCFiles.Refusal>) -> QCFile? { if case .success(let f) = r { return f }; return nil }
    func why(_ r: Result<QCFile, QCFiles.Refusal>) -> QCFiles.Refusal? { if case .failure(let w) = r { return w }; return nil }
    let pdf = ok(QCFiles.prepare(pdfFile))
    check("files: a PDF is read as a PDF document, its bytes as they are", pdf?.payload == QuickChatDocumentData(title: "sample.pdf", source: .pdf(pdfData)) && pdf?.style == .pdf)
    check("files: a PDF's chip says its page count; it adds its base64 to the request", pdf?.pages == 1 && pdf?.detail == "1 page" && pdf?.size == (pdfData.count + 2) / 3 * 4, "\(String(describing: pdf?.detail))")
    check("files: a hundred pages is fine", ok(QCFiles.prepare(hundredPDF))?.detail == "100 pages")
    let csv = ok(QCFiles.prepare(csvFile))
    check("files: a CSV is a text document titled with its name, its text as it is", csv?.payload == QuickChatDocumentData(title: "sample.csv", source: .text("a,b\n1,2")) && csv?.style == .table)
    check("files: a text file's chip says its size", csv?.detail == "7 B" && csv?.size == 7 && csv?.pages == nil, "\(String(describing: csv?.detail))")
    check("files: the chips' symbols are the PDF's, the CSV's and the text file's", pdf?.symbol == "doc.richtext" && csv?.symbol == "chart.bar.doc.horizontal" && ok(QCFiles.prepare(mdFile))?.symbol == "doc.text")
    check("files: a byte-order mark is dropped, the text read as UTF-8", ok(QCFiles.prepare(bomFile))?.payload.source == .text("with a mark"))
    check("files: 101 pages is too long, and says so", why(QCFiles.prepare(longPDF)) == .tooLong("long.pdf", pages: 101, limit: 100) && why(QCFiles.prepare(longPDF))?.sentence == "long.pdf is too long: 101 pages, up to 100.", "\(String(describing: why(QCFiles.prepare(longPDF))?.sentence))")
    check("files: a PDF over 15 MB is too large, unread", why(QCFiles.prepare(hugePDF))?.sentence == "huge.pdf is too large: 33 MB, up to 15 MB.", "\(String(describing: why(QCFiles.prepare(hugePDF))?.sentence))")
    check("files: a PDF that would not fit an empty chat as base64 is too large", why(QCFiles.prepare(bigPDF))?.sentence == "big.pdf is too large: 16 MB, up to 15 MB.", "\(String(describing: why(QCFiles.prepare(bigPDF))?.sentence))")
    check("files: a text file over 400 KB is too large, unread", why(QCFiles.prepare(bigText))?.sentence == "big.txt is too large: 2.4 MB, up to 400 KB.", "\(String(describing: why(QCFiles.prepare(bigText))?.sentence))")
    check("files: text that isn't UTF-8 is refused", why(QCFiles.prepare(latin1))?.sentence == "latin1.txt isn't UTF-8 text; cl_quick can't read it yet.", "\(String(describing: why(QCFiles.prepare(latin1))?.sentence))")
    check("files: a NUL byte makes it binary, refused the same", why(QCFiles.prepare(binaryText)) == .notUTF8("binary.txt"))
    check("files: an empty text file is refused", why(QCFiles.prepare(emptyFile))?.sentence == "empty.txt is empty.")
    check("files: a file of no bytes at all is empty too, not unreadable", why(QCFiles.prepare(put("zero-bytes.txt", Data())))?.sentence == "zero-bytes.txt is empty.", "\(String(describing: why(QCFiles.prepare(fx.appendingPathComponent("zero-bytes.txt")))?.sentence))")
    check("files: a file that isn't a PDF but says so couldn't be read", why(QCFiles.prepare(fakePDF))?.sentence == "fake.pdf couldn't be read.", "\(String(describing: why(QCFiles.prepare(fakePDF))?.sentence))")
    if FileManager.default.fileExists(atPath: lockedURL.path) {
        check("files: a password-protected PDF is refused", why(QCFiles.prepare(lockedURL))?.sentence == "locked.pdf is password-protected.", "\(String(describing: why(QCFiles.prepare(lockedURL))?.sentence)) \(String(describing: ok(QCFiles.prepare(lockedURL))?.detail))")
        let doc = (try? Data(contentsOf: lockedURL)).flatMap(opened)
        check("files: …and it is one that needs its password (encrypted, not opened by an empty one)",
              doc?.isEncrypted == true && doc?.unlockWithPassword("") == false && doc?.unlockWithPassword("pw") == true)
    } else { print("  files: this Mac wrote no password-protected PDF; skipped") }
    func opened(_ data: Data) -> CGPDFDocument? { CGDataProvider(data: data as CFData).flatMap { CGPDFDocument($0) } }
    /// A PDF written by hand: a catalog, its list of pages, and what else is given.
    func written(_ pages: String, _ more: [String] = []) -> Data {
        var pdf = Data("%PDF-1.4\n".utf8), at: [Int] = []
        for (i, body) in (["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages \(pages) >>"] + more).enumerated() {
            at.append(pdf.count); pdf += Data("\(i + 1) 0 obj\n\(body)\nendobj\n".utf8)
        }
        let table = pdf.count
        pdf += Data(("xref\n0 \(at.count + 1)\n0000000000 65535 f \n" + at.map { String(format: "%010d 00000 n \n", $0) }.joined()
                     + "trailer\n<< /Size \(at.count + 1) /Root 1 0 R >>\nstartxref\n\(table)\n%%EOF\n").utf8)
        return pdf
    }
    let onePage = written("/Kids [3 0 R] /Count 1", ["<< /Type /Page /Parent 2 0 R /MediaBox [0 0 9 9] >>"]), noPages = written("/Kids [] /Count 0")
    check("files: a PDF with no pages couldn't be read (the same one with a page is)",
          why(QCFiles.pdf(noPages, name: "none.pdf")) == .unreadable("none.pdf") && ok(QCFiles.pdf(onePage, name: "one.pdf"))?.pages == 1,
          "\(String(describing: why(QCFiles.pdf(noPages, name: "none.pdf")))) \(String(describing: why(QCFiles.pdf(onePage, name: "one.pdf"))))")
    check("files: a missing file couldn't be read", why(QCFiles.prepare(fx.appendingPathComponent("gone.txt"))) == .unreadable("gone.txt"))

    // the words
    check("files: sizes read 12 B, 3.4 KB, 15 MB, 2.4 MB, 1 MB", [12, 3400, 15_000_000, 2_400_000, 1_000_000].map(QCFiles.bytes) == ["12 B", "3.4 KB", "15 MB", "2.4 MB", "1 MB"], "\(QCFiles.bytes(3400))")
    check("files: the refusal for one type", QCFiles.unsupportedLine([".docx"]) == "cl_quick can't read .docx files yet.")
    check("files: …for several, each type once", QCFiles.unsupportedLine([".docx", ".zip", ".docx", ".xlsx"]) == "cl_quick can't read .docx, .zip and .xlsx files yet.")
    check("files: …for a file with no extension, its name", QCFiles.unsupportedLine(["blob"]) == "cl_quick can't read blob yet.")
    check("files: …for both", QCFiles.unsupportedLine([".zip", "blob"]) == "cl_quick can't read .zip files and blob yet.")
    check("files: a long name keeps its start and end in a line", QCFiles.short("A very long file name for a quarterly report.txt").count == 32 && QCFiles.short("A very long file name for a quarterly report.txt").hasSuffix("report.txt"))
    check("files: the note names the first two refusals, counts the rest",
          QCAttach.note(refusals: [.empty("a.txt"), .empty("b.txt"), .empty("c.txt"), .empty("d.txt")], files: true) == "a.txt is empty. b.txt is empty. 2 more couldn't be attached.")
    check("files: the over-count line says attachments once a file is among them", QCAttach.note(overCount: 2, files: true) == "Up to 5 attachments go with a message; 2 were left out.")
    check("files: …and images when it is all pictures", QCAttach.note(overCount: 1) == "Up to 5 images go with a message; one was left out.")
    check("files: no words when nothing was left out", QCAttach.note() == nil)

    // what a pasteboard holds
    let fpb = NSPasteboard(name: NSPasteboard.Name("n-uf.cl-quick.file-checks"))
    func putF(_ f: (NSPasteboard) -> Void) { fpb.clearContents(); f(fpb) }
    putF { $0.setString("sample.pdf", forType: .string); $0.writeObjects([pdfFile as NSURL]) }
    check("files: a copied PDF (Finder gives its name as text too) is a paste for the chat", QCImages.found(in: fpb, forPaste: true)?.files == [pdfFile])
    putF { _ = $0.writeObjects([pdfFile as NSURL, docxFile as NSURL, csvFile as NSURL, image as NSURL]) }
    let both = QCImages.found(in: fpb, forPaste: false)
    check("files: a drop keeps the order it came in, and names what it can't read", both?.items.count == 3 && both?.unsupported == [".docx"], "\(String(describing: both?.items.count))")
    if case .file(let u0)? = both?.items.first, case .file(let u1)? = both?.items.dropFirst().first, case .image? = both?.items.last {
        check("files: …PDF, CSV, then the picture", u0 == pdfFile && u1 == csvFile)
    } else { check("files: …PDF, CSV, then the picture", false) }
    putF { _ = $0.writeObjects([docxFile as NSURL]) }
    check("files: a paste of only a file it can't read is the field's (it pastes the name); a drop names it", QCImages.found(in: fpb, forPaste: true) == nil && QCImages.found(in: fpb, forPaste: false)?.unsupported == [".docx"])
    check("files: files of any kind are the chat's, never the field's", !QCImages.fieldKeepsDrop(fpb))
    fpb.clearContents()

    // the chat: attach, send, what the stand-in reads
    func ls(_ url: URL) -> [String] {
        (FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])?.allObjects as? [URL] ?? [])
            .map { u in let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]); return "\(u.path) \(v?.fileSize ?? -1) \(v?.contentModificationDate?.timeIntervalSince1970 ?? 0)" }
            .sorted()
    }
    let support = supportListing(ls(Files.folder))
    let tmp = Set((try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? [])
    let c = imageFixChat("files-chat"), m = c.m
    let work = ls(c.dir.appendingPathComponent("work"))
    func content(_ line: String) -> [[String: Any]] {
        ((((try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any])?["message"] as? [String: Any])?["content"] as? [[String: Any]]) ?? []
    }
    func types(_ line: String) -> [String] { content(line).map { $0["type"] as? String ?? "?" } }
    c.attach([], files: [pdfFile, csvFile])
    check("files: a PDF and a CSV attach as two chips, in order", m.files.map(\.name) == ["sample.pdf", "sample.csv"] && m.files[0].order < m.files[1].order && m.preparing == 0, "\(m.files.map(\.name))")
    m.field = "What is in these two files?"
    m.send()
    check("files: sending takes the chips into the message and empties the row", m.files.isEmpty && m.turns.count == 1 && m.turns[0].files.map(\.name) == ["sample.pdf", "sample.csv"] && m.turns[0].question == "What is in these two files?")
    c.answered(1)
    check("files: the message was answered", m.turns.last?.phase == .done, "\(String(describing: m.turns.last?.phase))")
    let l1 = c.lines.first ?? ""
    check("files: the line is document, document, then the text", types(l1) == ["document", "document", "text"], "\(types(l1))")
    let d0 = content(l1).first, d1 = content(l1).dropFirst().first
    let s0 = d0?["source"] as? [String: Any], s1 = d1?["source"] as? [String: Any]
    check("files: the PDF is a base64 source, application/pdf, the file's own bytes, titled sample.pdf",
          s0?["type"] as? String == "base64" && s0?["media_type"] as? String == "application/pdf" && Data(base64Encoded: s0?["data"] as? String ?? "") == pdfData && d0?["title"] as? String == "sample.pdf")
    check("files: the CSV is a text source, text/plain, its text, titled sample.csv",
          s1?["type"] as? String == "text" && s1?["media_type"] as? String == "text/plain" && s1?["data"] as? String == "a,b\n1,2" && d1?["title"] as? String == "sample.csv")
    check("files: the question is the text block", content(l1).last?["text"] as? String == "What is in these two files?")
    // files only: no text, no default text, no text block
    c.attach([], files: [csvFile])
    m.send()
    check("files: a file alone is a message (a turn with no text and the chip)", m.turns.count == 2 && m.turns[1].question.isEmpty && m.turns[1].files.count == 1)
    c.answered(2)
    check("files: the files-only message was answered", m.turns.last?.phase == .done, "\(String(describing: m.turns.last?.phase))")
    check("files: its line is one document block and no text block", c.lines.count == 2 && types(c.lines[1]) == ["document"], "\(c.lines.map(types))")
    // retry: the same files again, in a new chat (a running one holds them already)
    m.again(); c.answered(2)
    check("files: Ask again sends the same file again, once to each `claude`", c.lines.count == 3 && types(c.lines[2]) == ["document"] && c.lines.suffix(2).allSatisfy { $0.contains("\"document\"") }, "\(c.lines.map(types))")
    // nothing to send
    m.turns.removeAll(); m.field = ""
    m.send()
    check("files: nothing attached and nothing typed sends nothing", m.turns.isEmpty)
    m.shutdown()

    // pictures and files share one order and one count of five
    let c2 = imageFixChat("files-order"), m2 = c2.m
    c2.attach([.data(noisyPNG(24, 24))])
    c2.attach([], files: [pdfFile])
    c2.attach([.data(noisyPNG(30, 30))])
    check("files: a picture, a PDF, a picture: one order", m2.images.count == 2 && m2.files.count == 1 && m2.images[0].order < m2.files[0].order && m2.files[0].order < m2.images[1].order)
    check("files: the row shows them in that order", QCAttachItem.all(images: m2.images, files: m2.files).map { if case .file = $0 { return "file" }; return "image" } == ["image", "file", "image"])
    m2.field = "Compare"; m2.send(); c2.answered(1)
    check("files: the message line has them in that order, then the text", types(c2.lines.first ?? "") == ["text", "image", "document", "text", "image", "text"], "\(c2.lines.map(types))")
    // one batch keeps its own order too
    m2.turns.removeAll()
    var landed = false
    m2.attach(QCImages.Found(items: [.file(csvFile), .image(.data(noisyPNG(20, 20))), .file(mdFile)])) { landed = true }
    while !landed { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    m2.send(); c2.answered(1)
    check("files: a mixed batch goes in the order it came: file, picture, file", types(c2.lines.last ?? "") == ["document", "text", "image", "document"], "\(c2.lines.map(types))")
    m2.shutdown()

    let c3 = imageFixChat("files-count"), m3 = c3.m
    c3.attach([], files: [pdfFile, csvFile, mdFile, swiftFile, tsFile, jsonFile])
    check("files: six files: five are taken", m3.files.count == 5, "\(m3.files.count)")
    check("files: …and the note says so", m3.imageNote == "Up to 5 attachments go with a message; one was left out.", "\(String(describing: m3.imageNote))")
    m3.field = "x"; m3.send(); c3.answered(1)
    c3.attach([.data(noisyPNG(20, 20)), .data(noisyPNG(22, 22)), .data(noisyPNG(24, 24))], files: [pdfFile, csvFile])
    check("files: three pictures and two files: five", m3.images.count + m3.files.count == 5, "\(m3.images.count) \(m3.files.count)")
    c3.attach([.data(noisyPNG(26, 26))], files: [mdFile])
    check("files: a sixth thing is left out whichever kind", m3.images.count + m3.files.count == 5 && m3.imageNote == "Up to 5 attachments go with a message; 2 were left out.", "\(String(describing: m3.imageNote))")
    check("files: Delete in an empty field takes the latest attached, a file or a picture", m3.removeLastImage() && m3.files.count + m3.images.count == 4)
    m3.shutdown()

    // refused: said in one line, nothing attached, nothing sent
    let c4 = imageFixChat("files-refused"), m4 = c4.m
    c4.attach([], files: [longPDF])
    check("files: a PDF over 100 pages isn't attached and the note says why", m4.files.isEmpty && m4.imageNote == "long.pdf is too long: 101 pages, up to 100.", "\(String(describing: m4.imageNote))")
    c4.attach([], unsupported: [".docx"])
    check("files: a .docx isn't attached and the note says cl_quick can't read it yet", m4.files.isEmpty && m4.imageNote == "cl_quick can't read .docx files yet.", "\(String(describing: m4.imageNote))")
    c4.attach([], files: [latin1, emptyFile], unsupported: [".zip"])
    check("files: several at once give one line", m4.files.isEmpty && m4.imageNote == "cl_quick can't read .zip files yet. latin1.txt isn't UTF-8 text; cl_quick can't read it yet. empty.txt is empty.", "\(String(describing: m4.imageNote))")
    m4.send()
    check("files: nothing attached, so nothing is sent", m4.turns.isEmpty && c4.lines.isEmpty)
    // the chat's cap counts files
    m4.imageCap = pdf.map { $0.size + 600 } ?? 0
    let twoK = put("notes2k.txt", Data(String(repeating: "x", count: 2000).utf8))
    c4.attach([], files: [pdfFile, mdFile, twoK])
    check("files: a PDF counts toward the chat's cap: the PDF and a short note fit, a 2 KB one doesn't", m4.files.count == 2 && m4.imageNote == "This chat holds as many attachments as it can; start a new chat (⌘N) for more.", "\(m4.files.count) \(String(describing: m4.imageNote))")
    m4.send(); c4.answered(1)
    m4.imageCap = m4.turns[0].files.reduce(0) { $0 + $1.size }          // exactly what the chat holds now
    c4.attach([], files: [csvFile])
    check("files: after sending them the chat takes no more files", m4.files.isEmpty && m4.imageNote == "This chat holds as many attachments as it can; start a new chat (⌘N) for more.", "\(m4.files.count) \(String(describing: m4.imageNote))")
    m4.newChat()
    c4.attach([], files: [csvFile])
    check("files: a new chat takes files again", m4.files.count == 1 && m4.imageNote == nil)
    m4.shutdown()

    // the chip's ✕ (a click delivered through the window, as an image's is) and the sent message's chips
    for chatWindow in [false, true] {
        let mode = chatWindow ? "chat window" : "bar"
        let cx = imageFixChat("files-x\(chatWindow)"), mx = cx.m
        if chatWindow { var t = oneTurn(); t.files = [ok(QCFiles.prepare(pdfFile))!, ok(QCFiles.prepare(csvFile))!]; t.question = "What is in these?"; mx.turns = [t] }
        cx.attach([], files: [pdfFile, csvFile])
        let names = mx.files.map(\.name)
        QCAttachHover.forced = true           // the ✕ shows with no pointer here
        let win = OffscreenWindow(contentRect: NSRect(x: -30000, y: -30000, width: 760, height: chatWindow ? 580 : 262), styleMask: QuickChatPanel.style, backing: .buffered, defer: false)
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.contentView = QuickChatHostingView(rootView: QuickChatRoot(model: mx))
        win.alphaValue = 0.01
        win.orderFrontRegardless()
        win.setFrameOrigin(NSPoint(x: -30000, y: -30000))
        spin(0.8)
        func marks(_ v: NSView, _ out: inout [NSView]) { if v is QCControlMarkView { out.append(v) }; v.subviews.forEach { marks($0, &out) } }
        func targets() -> [NSView] {
            var all: [NSView] = []
            marks(win.contentView!, &all)
            return attachCloses(all)
        }
        func click(_ pt: NSPoint) {
            func ev(_ t: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with: t, location: pt, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: win.windowNumber, context: nil, eventNumber: 9, clickCount: 1, pressure: 1)!
            }
            win.sendEvent(ev(.leftMouseDown)); spin(0.05); win.sendEvent(ev(.leftMouseUp)); spin(0.3)
        }
        if chatWindow {
            // the sent message shows its chips, never what is in the files: the turn keeps the files for the chips (the view
            // draws QCSentAttachments from them: no content goes to a view), and the chips draw at a thumbnail's height
            let t0 = mx.turns[0]
            check("files (chat window): the sent message holds its two chips: name, and page count or size",
                  t0.files.map { "\($0.name) \($0.detail)" } == ["sample.pdf 1 page", "sample.csv 7 B"] && t0.question == "What is in these?", "\(t0.files.map(\.name))")
            let size: CGSize = MainActor.assumeIsolated {
                let drawn = ImageRenderer(content: QCSentAttachments(items: QCAttachItem.sent(images: [], files: t0.files)).environment(\.colorScheme, .dark))
                drawn.scale = 1
                return drawn.nsImage?.size ?? .zero
            }
            check("files (chat window): the chips draw 44 pt high, side by side, at most 200 pt each", size.height == 44 && size.width > 160 && size.width <= 404, "\(size)")
        }
        var xs = targets()
        check("✕ (\(mode), files): one 28 pt target for each file card", xs.count == 2, "\(xs.count)")
        var moves = 0
        let oldDrag = QCDragView.drag
        QCDragView.drag = { _, _ in moves += 1 }
        if let first = xs.first {
            let r = first.convert(first.bounds, to: nil)
            click(NSPoint(x: r.minX + 2, y: r.minY + 2))
            check("✕ (\(mode), files): a click near the corner of its 28 pt target removes that card (the first)", mx.files.map(\.name) == Array(names.dropFirst()), "\(mx.files.map(\.name))")
            spin(0.3)
            click(NSPoint(x: r.midX, y: r.midY))
            check("✕ (\(mode), files): a click in the middle of the other (now in the first's place) removes it too", mx.files.isEmpty, "\(mx.files.count)")
        }
        QCDragView.drag = oldDrag
        check("✕ (\(mode), files): neither click started a window move", moves == 0, "\(moves)")
        win.orderOut(nil)
        QCAttachHover.forced = nil
        mx.shutdown()
        try? FileManager.default.removeItem(at: cx.dir)
    }

    // ── review fixes ──
    func land(_ m: QuickChatModel, _ f: QCImages.Found, _ secs: TimeInterval = 10) {
        var landed = false
        m.attach(f) { landed = true }
        let end = Date().addingTimeInterval(secs)
        while !landed, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    }
    /// Runs `body` off the main thread and waits at most `secs`: false when it didn't come back (it would have hung).
    func returns(within secs: TimeInterval, _ body: @escaping () -> Void) -> Bool {
        let sem = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { body(); sem.signal() }
        return sem.wait(timeout: .now() + secs) == .success
    }

    // links and pipes: only a regular file is read (a link to one is followed), never more than its limit
    let big5G = sparse("five-gigabytes.bin", 5_000_000_000)
    let linkBig = fx.appendingPathComponent("big-link.txt"), linkZero = fx.appendingPathComponent("zero-link.txt")
    let linkImgZero = fx.appendingPathComponent("zero-link.png"), linkOK = fx.appendingPathComponent("ok-link.txt")
    let fifo = fx.appendingPathComponent("pipe.txt"), linkFifo = fx.appendingPathComponent("pipe-link.txt")
    try? FileManager.default.createSymbolicLink(at: linkBig, withDestinationURL: big5G)
    try? FileManager.default.createSymbolicLink(at: linkZero, withDestinationURL: URL(fileURLWithPath: "/dev/zero"))
    try? FileManager.default.createSymbolicLink(at: linkImgZero, withDestinationURL: URL(fileURLWithPath: "/dev/zero"))
    try? FileManager.default.createSymbolicLink(at: linkOK, withDestinationURL: csvFile)
    mkfifo(fifo.path, 0o600)
    try? FileManager.default.createSymbolicLink(at: linkFifo, withDestinationURL: fifo)
    var resBig: Result<QCFile, QCFiles.Refusal>?, resZero: Result<QCFile, QCFiles.Refusal>?, resFifo: Result<QCFile, QCFiles.Refusal>?
    var resLinkFifo: Result<QCFile, QCFiles.Refusal>?, resImg: Result<QCImage, QCImages.Failure>?
    let fast = returns(within: 10) {
        resBig = QCFiles.prepare(linkBig); resZero = QCFiles.prepare(linkZero); resFifo = QCFiles.prepare(fifo)
        resLinkFifo = QCFiles.prepare(linkFifo); resImg = QCImages.prepare(.file(linkImgZero))
    }
    check("links: none of a link to 5 GB, a link to /dev/zero, a pipe, a link to a pipe, an image link to /dev/zero is read (all came back at once)", fast)
    check("links: a text link to a 5 GB file is too large, by the target's size, unread", why(resBig ?? .success(csv!))?.sentence == "big-link.txt is too large: 5 GB, up to 400 KB.", "\(String(describing: resBig.flatMap(why)?.sentence))")
    check("links: a link to /dev/zero couldn't be read", resZero.flatMap(why) == .unreadable("zero-link.txt"))
    check("links: a pipe couldn't be read, and neither could a link to one", resFifo.flatMap(why) == .unreadable("pipe.txt") && resLinkFifo.flatMap(why) == .unreadable("pipe-link.txt"))
    if case .failure(let w)? = resImg { check("links: an image link to /dev/zero is unreadable", w == .unreadable) } else { check("links: an image link to /dev/zero is unreadable", false) }
    check("links: a link to a regular file is read, under the link's name", ok(QCFiles.prepare(linkOK))?.payload == QuickChatDocumentData(title: "ok-link.txt", source: .text("a,b\n1,2")))
    check("links: a regular file is still read", ok(QCFiles.prepare(csvFile)) != nil && QCFiles.isRegularFile(csvFile) && !QCFiles.isRegularFile(fifo) && !QCFiles.isRegularFile(URL(fileURLWithPath: "/dev/zero")))
    // a picture file has a size cap too (256 MB), looked at before anything is read, a link to one the same
    let bigPNG = sparse("five-gigabytes.png", 5_000_000_000), bigPNGLink = fx.appendingPathComponent("big-link.png")
    try? FileManager.default.createSymbolicLink(at: bigPNGLink, withDestinationURL: bigPNG)
    var imgBig: Result<QCImage, QCImages.Failure>?, imgBigLink: Result<QCImage, QCImages.Failure>?, imgNone: Result<QCImage, QCImages.Failure>?
    let imgFast = returns(within: 10) {
        imgBig = QCImages.prepare(.file(bigPNG)); imgBigLink = QCImages.prepare(.file(bigPNGLink))
        imgNone = QCImages.prepare(.file(fx.appendingPathComponent("zero-bytes.txt")))
    }
    func fail(_ r: Result<QCImage, QCImages.Failure>?) -> QCImages.Failure? { if case .failure(let w)? = r { return w }; return nil }
    check("images: a 5 GB .png and a link to it are refused as too large, unread (they came back at once)", imgFast && fail(imgBig) == .tooLarge && fail(imgBigLink) == .tooLarge, "\(imgFast) \(String(describing: fail(imgBig))) \(String(describing: fail(imgBigLink)))")
    check("images: the cap is 256 MB, and a file of no bytes isn't an image", QCImages.maxFileBytes == 256_000_000 && fail(imgNone) == .notAnImage, "\(String(describing: fail(imgNone)))")
    // a text file of exactly 400 KB goes; one byte more doesn't
    let t400 = put("exact.txt", Data(String(repeating: "x", count: 400_000).utf8)), t400p = put("over.txt", Data(String(repeating: "x", count: 400_001).utf8))
    check("files: 400 KB of text goes", ok(QCFiles.prepare(t400)) != nil)
    check("files: one byte more doesn't", why(QCFiles.prepare(t400p))?.sentence == "over.txt is too large: 400 KB, up to 400 KB.", "\(String(describing: why(QCFiles.prepare(t400p))?.sentence))")
    // a restriction-only PDF (an owner password: no printing or copying) opens for anyone, and the API reads it
    let ownerOnly = PDFDocument(data: pdfData)?.dataRepresentation(options: [PDFDocumentWriteOption.ownerPasswordOption: "owner"]) ?? Data()
    check("files: …(it is encrypted, and an empty password opens it)", opened(ownerOnly)?.isEncrypted == true && opened(ownerOnly)?.unlockWithPassword("") == true)
    check("files: a PDF with only an owner password is sent (the API reads it)", ok(QCFiles.pdf(ownerOnly, name: "owner.pdf"))?.payload.source == .pdf(ownerOnly))

    // ⌘N while a read is stuck: Send isn't held; a late landing neither drops into the new chat nor leaves the count off
    do {
        let c5 = imageFixChat("files-stuck"), m5 = c5.m
        let slow = noisyPNG(3000, 3000)
        var landedSlow = false
        m5.attach(QCImages.Found(sources: [.data(slow)])) { landedSlow = true }
        check("stuck: a read is under way, so Send waits", m5.preparing == 1)
        m5.newChat()
        check("stuck: ⌘N clears the count, so Send is free at once", m5.preparing == 0)
        var low = 0
        var landedFast = false
        m5.attach(QCImages.Found(sources: [.data(noisyPNG(20, 20))])) { landedFast = true }
        check("stuck: a new batch counts for itself", m5.preparing == 1)
        let end = Date().addingTimeInterval(12)
        while !(landedSlow && landedFast), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.02)); low = min(low, m5.preparing) }
        check("stuck: the late read of the old chat is dropped and the count never goes below zero", landedSlow && landedFast && low == 0 && m5.preparing == 0 && m5.images.count == 1, "\(landedSlow) \(landedFast) low=\(low) now=\(m5.preparing) images=\(m5.images.count)")
        m5.field = "go"; m5.send()
        check("stuck: and a message goes", m5.turns.count == 1)
        m5.shutdown(); try? FileManager.default.removeItem(at: c5.dir)
    }

    // the order is reserved when the attach starts: a slow picture, then a quick file that lands first, keeps the picture first
    do {
        let c6 = imageFixChat("files-slotted"), m6 = c6.m
        var landedSlow = false, landedFast = false
        m6.attach(QCImages.Found(sources: [.data(noisyPNG(3000, 3000))])) { landedSlow = true }
        m6.attach(QCImages.Found(files: [csvFile])) { landedFast = true }
        var fileFirst = false
        let end = Date().addingTimeInterval(12)
        while !(landedSlow && landedFast), Date() < end {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
            if m6.files.count == 1, m6.images.isEmpty { fileFirst = true }
        }
        check("order: the file landed first (the slow picture was still being read)", fileFirst)
        check("order: and the picture still goes first", m6.images.count == 1 && m6.files.count == 1 && m6.images[0].order < m6.files[0].order
              && QCAttachItem.all(images: m6.images, files: m6.files).map { if case .file = $0 { return "file" }; return "image" } == ["image", "file"])
        m6.field = "x"; m6.send(); c6.answered(1)
        check("order: and so does the message line", types(c6.lines.first ?? "") == ["text", "image", "document", "text"], "\(c6.lines.map(types))")
        m6.shutdown(); try? FileManager.default.removeItem(at: c6.dir)
    }

    // the room is looked at again when a read lands (a field refilled meanwhile can't make six), and what is being read
    // makes the field not empty for what is asked again after a full limit
    do {
        let c7 = imageFixChat("files-room"), m7 = c7.m
        c7.attach([.data(noisyPNG(30, 30)), .data(noisyPNG(32, 32)), .data(noisyPNG(34, 34)), .data(noisyPNG(36, 36))])
        let spare = m7.images[0]
        m7.attach(QCImages.Found(sources: [.data(noisyPNG(3000, 3000))]))
        check("room: one more is being read (five in all)", m7.images.count == 4 && m7.preparing == 1)
        var t = QuickChatTurn(question: "the old question", files: [csv!]); t.phase = .failed; t.problem = .limitFull
        let saved = m7.images
        m7.images = []; m7.files = []
        check("room: with nothing in the field a full limit's question is asked again", m7.pendingQuestion() == "" && m7.pendingFiles().isEmpty, "\(m7.pendingQuestion())")
        m7.turns = [t]
        check("room: with a read under way the field isn't empty, so the old question isn't pending", m7.pendingQuestion() == "" && m7.pendingImages().isEmpty && m7.pendingFiles().isEmpty, "\(m7.pendingQuestion())")
        m7.images = saved + [spare]          // the field refilled while it was being read (a restored question, say)
        let end = Date().addingTimeInterval(12)
        while m7.preparing > 0, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        check("room: it landed on a full field: still five, one left out, with the note", m7.images.count + m7.files.count == 5 && m7.imageNote == "Up to 5 images go with a message; one was left out.", "\(m7.images.count) \(String(describing: m7.imageNote))")
        m7.turns = []
        check("room: with nothing being read the old question is pending again", { m7.images = []; m7.files = []; m7.turns = [t]; return m7.pendingQuestion() == "the old question" && m7.pendingFiles().count == 1 }())
        m7.turns = []
        m7.shutdown(); try? FileManager.default.removeItem(at: c7.dir)
    }

    // a chat holds 100 PDF pages (the API's limit is per request, and the whole conversation is in each), 400 KB of text
    do {
        let pdf60 = put("sixty.pdf", makePDF(60)), pdf40 = put("forty.pdf", makePDF(40)), pdf10 = put("ten.pdf", makePDF(10))
        let c8 = imageFixChat("files-totals"), m8 = c8.m
        let pagesNote = "This chat holds up to 100 PDF pages; start a new chat (⌘N) for more."
        c8.attach([], files: [pdf60, pdf60])
        check("pages: 60 pages fit, a second 60 doesn't (100 in a chat)", m8.files.count == 1 && m8.imageNote == pagesNote, "\(m8.files.count) \(String(describing: m8.imageNote))")
        c8.attach([], files: [pdf40])
        check("pages: 40 more make exactly 100, which fits", m8.files.count == 2 && m8.imageNote == nil, "\(m8.files.count) \(String(describing: m8.imageNote))")
        c8.attach([], files: [pdf10])
        check("pages: 10 more don't", m8.files.count == 2 && m8.imageNote == pagesNote)
        m8.removeFile(m8.files[0].id)
        c8.attach([], files: [pdf10])
        check("pages: ✕ gives the pages back", m8.files.count == 2 && m8.imageNote == nil && m8.files.map { $0.pages } == [40, 10], "\(m8.files.map { $0.pages as Any })")
        m8.removeFile(m8.files[1].id)
        m8.field = "x"; m8.send(); c8.answered(1)                        // 40 pages are in the conversation now
        c8.attach([], files: [pdf60])
        check("pages: pages already sent count: 40 sent, 60 fit", m8.files.count == 1 && m8.imageNote == nil)
        m8.removeLastImage()
        c8.attach([], files: [pdf60, pdf10])
        check("pages: 40 sent, and 60 + 10 waiting: the 60 goes, the 10 doesn't", m8.files.map { $0.pages } == [60] && m8.imageNote == pagesNote, "\(m8.files.map { $0.pages as Any }) \(String(describing: m8.imageNote))")
        m8.newChat()
        c8.attach([], files: [pdf60, pdf40])
        check("pages: a new chat starts from nothing", m8.files.map { $0.pages } == [60, 40] && m8.imageNote == nil, "\(m8.files.map { $0.pages as Any })")
        m8.shutdown(); try? FileManager.default.removeItem(at: c8.dir)

        let t300 = put("t300.txt", Data(String(repeating: "y", count: 300_000).utf8)), t200 = put("t200.txt", Data(String(repeating: "z", count: 200_000).utf8))
        let t100 = put("t100.txt", Data(String(repeating: "w", count: 100_000).utf8))
        let c9 = imageFixChat("files-text"), m9 = c9.m
        let textNote = "This chat holds up to 400 KB of text files; start a new chat (⌘N) for more."
        c9.attach([], files: [t300, t200])
        check("text: 300 KB fits, 200 KB more doesn't (400 KB in a chat)", m9.files.count == 1 && m9.imageNote == textNote, "\(m9.files.count) \(String(describing: m9.imageNote))")
        c9.attach([], files: [t100])
        check("text: 100 KB more make exactly 400 KB, which fits", m9.files.count == 2 && m9.imageNote == nil)
        m9.removeFile(m9.files[0].id)
        c9.attach([], files: [t200])
        check("text: ✕ gives the room back", m9.files.count == 2 && m9.imageNote == nil)
        m9.field = "x"; m9.send(); c9.answered(1)                       // 300 KB are in the conversation
        c9.attach([], files: [t200])
        check("text: what was sent counts too", m9.files.isEmpty && m9.imageNote == textNote, "\(m9.files.count) \(String(describing: m9.imageNote))")
        c9.attach([], files: [t100, pdf10])
        check("text: a PDF has its own count: 100 KB of text and a PDF fit beside what was sent", m9.files.count == 2 && m9.imageNote == nil, "\(m9.files.count) \(String(describing: m9.imageNote))")
        m9.shutdown(); try? FileManager.default.removeItem(at: c9.dir)
    }

    // an answer that fails because the conversation is too long ends the chat, with a line; the next message starts a new one
    do {
        let c10 = imageFixChat("files-toolong", mode: "toolong"), m10 = c10.m
        m10.field = "a question"; m10.send()
        let end = Date().addingTimeInterval(8)
        while !(m10.turns.last?.phase == .failed), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        spin(0.3)
        check("too long: the answer failed", m10.turns.last?.phase == .failed, "\(String(describing: m10.turns.last?.phase))")
        check("too long: the chat ended with its own line", m10.ended == .tooLong && m10.ended?.line == "This chat got too long for the model; start a new chat (⌘N).", "\(String(describing: m10.ended))")
        try? "mode=ok\nargs=\(c10.argsFile)\n".write(to: c10.dir.appendingPathComponent("stub.conf"), atomically: true, encoding: .utf8)
        m10.again(); c10.answered(1)
        check("too long: Retry asks it again in a new chat, which answers", m10.turns.last?.phase == .done && m10.ended == nil, "\(String(describing: m10.turns.last?.phase)) \(String(describing: m10.ended))")
        m10.shutdown(); try? FileManager.default.removeItem(at: c10.dir)

        // the same words from Claude Code's own message without an error field and with a result that isn't an error: still
        // the end of the chat (the synthetic model's message, not the result, says it)
        let q = imageFixChat("files-toolong-quiet", mode: "toolongquiet"), mq = q.m
        mq.field = "a question"; mq.send()
        let endQ = Date().addingTimeInterval(8)
        while !(mq.turns.last?.phase == .failed), Date() < endQ { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        spin(0.3)
        check("too long (no error field, result not an error): the answer failed and the chat ended with its own line",
              mq.turns.last?.phase == .failed && mq.ended == .tooLong && mq.turns.last?.answer.isEmpty == true, "\(String(describing: mq.turns.last?.phase)) \(String(describing: mq.ended)) \(String(describing: mq.turns.last?.answer))")
        mq.shutdown(); try? FileManager.default.removeItem(at: q.dir)

        // an ordinary answer that talks about a prompt being too long is just an answer
        let t = imageFixChat("files-talkslong", mode: "talkslong"), mt = t.m
        mt.field = "What is a prompt too long?"; mt.send(); t.answered(1)
        check("too long: an answer (not Claude Code's own message) that talks about long prompts doesn't end the chat", mt.turns.last?.phase == .done && mt.ended == nil && mt.turns.last?.answer.contains("too long") == true, "\(String(describing: mt.turns.last?.phase)) \(String(describing: mt.ended))")
        mt.shutdown(); try? FileManager.default.removeItem(at: t.dir)
    }

    let fixtureNames = ((try? FileManager.default.contentsOfDirectory(atPath: fx.path)) ?? []).filter { $0.count > 4 }
    // incognito: nothing was written for the files, not in the app's folder, the work folder or the temp folder
    check("files: nothing was written to the app's support folder (outside waiting/, which the installed app writes)",
          supportListing(ls(Files.folder)) == support, supportDiff(support, supportListing(ls(Files.folder))))
    check("files: nothing was written to the work folder", ls(c.dir.appendingPathComponent("work")) == work, "\(ls(c.dir.appendingPathComponent("work")))")
    let newTmp = Set((try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? []).subtracting(tmp)
        // (other programs write to the temp folder too: only a name of one of these fixtures counts as a copy of a file)
        .filter { name in fixtureNames.contains { name.contains($0) } || name.contains("sample") }
    check("files: no copy of a file was made in the temp folder", newTmp.isEmpty, "\(newTmp)")
    try? FileManager.default.removeItem(at: c.dir)
    for d in ["files-order", "files-count", "files-refused"] {
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent(d))
    }
    try? FileManager.default.removeItem(at: fx)
    print("  files: \(passed - passedBefore) of \(passed + failed - passedBefore - failedBefore) checks passed")
}

// Return (or an automatic send: after an account switch, Ask on …) while pictures are being read takes the message at once
// (queued, its bubble is there); it is asked once they are in. More queue checks: Checks/panel/sendqueue.swift.
if part("pictures") {
    let slow = noisyPNG(3000, 3000)
    let c = imageFixChat("images-ready"), m = c.m
    func waitLanded(_ f: () -> Bool, _ secs: Double = 20) {
        let end = Date().addingTimeInterval(secs)
        while !f(), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }
    // Return during preparation: nothing yet, then one message with the picture
    m.field = "go"
    m.attach(QCImages.Found(sources: [.data(slow)]))
    m.send()
    check("ready: Return while preparing takes the message at once (field empty, queued, nothing asked yet)",
          m.turns.isEmpty && m.preparing == 0 && m.field.isEmpty && m.queued.count == 1 && m.queued[0].question == "go" && !m.queued[0].isReady && m.isWindow,
          "\(m.turns.count) \(m.preparing) \(m.queued.count)")
    waitLanded { m.turns.count == 1 && m.turns[0].phase == .done }
    check("ready: …and asks it once the picture is in, once, with the text and the picture",
          m.turns.count == 1 && m.turns[0].question == "go" && m.turns[0].images.count == 1 && m.images.isEmpty && m.field.isEmpty && m.queued.isEmpty,
          "\(m.turns.count) \(m.images.count) \(m.queued.count)")
    check("ready: the stand-in got exactly one line, with one picture", c.lines.count == 1 && c.imageBlocks(c.lines[0]) == 1, "\(c.lines.count)")
    // a picture alone is a message too
    m.attach(QCImages.Found(sources: [.data(slow)]))
    m.send()
    waitLanded { m.turns.count == 2 && m.turns[1].phase == .done }
    check("ready: a picture alone, Return during preparation, is sent", m.turns.count == 2 && m.turns[1].question.isEmpty && m.turns[1].images.count == 1, "\(m.turns.count)")
    // an automatic resend (the account switch's continueSwitched) waits as well
    m.field = "again"
    m.attach(QCImages.Found(sources: [.data(slow)]))
    m.continueSwitched(note: QCWords("Moved."))
    check("ready: an automatic resend waits for the picture", m.queued.count == 1 && m.turns.isEmpty, "\(m.queued.count) \(m.turns.count)")
    waitLanded { m.turns.count == 1 && m.turns[0].phase == .done }
    check("ready: …and goes with it", m.turns.count == 1 && m.turns[0].question == "again" && m.turns[0].images.count == 1, "\(m.turns.count)")
    // ⌘N while it waits forgets it; so does hiding the panel
    let before = c.lines.count
    m.field = "never"
    m.attach(QCImages.Found(sources: [.data(slow)]))
    m.send()
    m.newChat()
    waitLanded { m.preparing == 0 }
    spin(0.3)
    check("ready: ⌘N while waiting forgets the send: nothing sent, field empty, nothing queued", c.lines.count == before && m.turns.isEmpty && m.images.isEmpty && m.field.isEmpty && m.queued.isEmpty, "\(c.lines.count) \(before)")
    // an old batch that finishes after the new chat's batch must not lose the waiting send
    let beforeOrder = c.lines.count
    m.attach(QCImages.Found(sources: [.data(slow), .data(slow)]))
    m.newChat()
    m.field = "order"
    m.attach(QCImages.Found(sources: [.data(noisyPNG(8, 8))]))
    m.send()
    // (the old chat's two are no longer counted: ⌘N cleared the count, and only the new chat's own batch holds Send)
    check("ready: Return while an old and a new batch are preparing waits for the new one only", m.turns.isEmpty && m.preparing == 0 && m.queued.count == 1 && m.queued[0].reading.count == 1, "\(m.turns.count) \(m.preparing) \(m.queued.count)")
    waitLanded { m.queued.isEmpty && m.turns.count == 1 }
    waitLanded { m.turns.count == 1 && m.turns[0].phase == .done }
    check("ready: the old batch finishing last still asks the message, once, with the new picture",
          m.turns.count == 1 && m.turns[0].question == "order" && m.turns[0].images.count == 1 && m.queued.isEmpty && c.lines.count == beforeOrder + 1,
          "\(m.turns.count) \(m.queued.count) \(c.lines.count - beforeOrder)")
    m.newChat()
    m.shutdown()
    try? FileManager.default.removeItem(at: c.dir)
}

// a `claude` that dies at startup while a big line is being written: the write breaks (EPIPE) long before the exit is
// reported, and the user must see claude's own reason (exit code and stderr), once, not the generic line
if part("pictures") {
    let c = imageFixChat("images-die", mode: "die"), m = c.m
    m.field = String(repeating: "x", count: 3_000_000)
    m.send()
    let end = Date().addingTimeInterval(8)
    func detail() -> String? {
        if case .stopped(let d)? = m.turns.last?.problem { return d }
        return nil
    }
    while detail() == nil, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    spin(0.3)       // anything late would replace it
    let d = detail() ?? ""
    check("die: the user sees claude's exit code and stderr, not the generic line",
          d.contains("exited with code 5") && d.contains("sample startup failure"), d)
    check("die: reported once, the answer ended", m.turns.count == 1 && m.turns[0].phase == .failed && detail() == d, "\(m.turns.count) \(String(describing: detail()))")
    m.newChat()
    m.shutdown()
    try? FileManager.default.removeItem(at: c.dir)
}

// drops on the field: text (with a picture of it) and non-image files are the text field's own (paths go in as before);
// pictures and image files are attachments; the panel's own view still takes a picture drag anywhere else
final class ImageFixDrag: NSObject, NSDraggingInfo {
    let pb: NSPasteboard
    init(_ pb: NSPasteboard) { self.pb = pb }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .every }
    var draggingLocation: NSPoint { NSPoint(x: 4, y: 4) }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pb }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?, classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}
func firstTextView(_ v: NSView) -> QCTextView? {
    if let t = v as? QCTextView { return t }
    for s in v.subviews { if let t = firstTextView(s) { return t } }
    return nil
}
if part("pictures") {
    let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("images-drop")
    try? FileManager.default.removeItem(at: dir)
    let folder = dir.appendingPathComponent("a folder")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let txt = dir.appendingPathComponent("notes.txt"), img = dir.appendingPathComponent("pic.png")
    try? "some notes".write(to: txt, atomically: true, encoding: .utf8)
    try? noisyPNG(20, 20).write(to: img)
    let pb = NSPasteboard(name: NSPasteboard.Name("n-uf.cl-quick.image-drop-checks"))
    func put(_ f: (NSPasteboard) -> Void) { pb.clearContents(); f(pb) }
    guard let root = panel()?.contentView, let tv = firstTextView(root) else { print("FAIL drop: the bar's text field"); exit(1) }
    let oldDrag = tv.dragImages, oldDrop = tv.dropImages, hostModel = chat.model
    var dragLog: [Bool] = [], dropped = 0
    tv.dragImages = { dragLog.append($0) }
    tv.dropImages = { _ in dropped += 1; return true }
    func over(_ label: String, taken: Bool, text: String? = nil) {
        tv.string = ""; dragLog = []; dropped = 0
        let d = ImageFixDrag(pb)
        let entered = tv.draggingEntered(d)
        let ok = tv.performDragOperation(d)
        tv.draggingExited(d)
        check("drop: \(label): \(taken ? "taken as images" : "left to the text field")",
              taken ? (entered == .copy && ok && dropped == 1) : (dropped == 0 && !dragLog.contains(true)), "\(entered.rawValue) \(ok) dropped=\(dropped) log=\(dragLog)")
        if let text { check("drop: \(label): the field inserts \(text)", tv.string.contains(text), "\(tv.string.debugDescription)") }
    }
    let png = noisyPNG(20, 20)
    put { $0.declareTypes([.string, .png], owner: nil); $0.setString("cells and words", forType: .string); $0.setData(png, forType: .png) }
    over("text with a picture of it (a selection from Word)", taken: false, text: "cells and words")
    put { $0.setData(png, forType: .png) }
    over("a picture alone", taken: true)
    put { _ = $0.writeObjects([img as NSURL]) }
    over("an image file", taken: true)
    put { _ = $0.writeObjects([txt as NSURL]) }
    over("a text file", taken: true)
    put { _ = $0.writeObjects([folder as NSURL]) }
    over("a folder (named as unreadable by the chat, its path no longer goes into the field)", taken: true)
    put { _ = $0.writeObjects([txt as NSURL, img as NSURL]) }
    over("an image file with a text file", taken: true)
    put { $0.setString("words", forType: .string) }
    over("plain text", taken: false, text: "words")
    // the panel's own view keeps taking a picture drag (text with its picture included) wherever it isn't over the field
    put { $0.declareTypes([.string, .png], owner: nil); $0.setString("cells", forType: .string); $0.setData(png, forType: .png) }
    check("drop: the panel's view still takes text-with-picture as a picture drag", cv.draggingEntered(ImageFixDrag(pb)) == .copy)
    cv.draggingExited(ImageFixDrag(pb)); hostModel.dropTarget = false
    tv.string = ""; tv.dragImages = oldDrag; tv.dropImages = oldDrop
    pb.clearContents()
    try? FileManager.default.removeItem(at: dir)
}

// the update notice's setting (Settings ▸ General ▸ Updates): a missing key is on; off is read; a wrong type is on
if part("pictures") {
    func read(_ json: String) -> Bool? { (try? JSONDecoder().decode(QuickChatSettings.self, from: Data(json.utf8)))?.checkForUpdates }
    check("update setting: a missing key is on", read("{}") == true)
    check("update setting: off is read", read(#"{"checkForUpdates":false}"#) == false)
    check("update setting: a wrong type is on", read(#"{"checkForUpdates":"no"}"#) == true)
    var s = QuickChatSettings(); s.checkForUpdates = false
    let back = (try? JSONEncoder().encode(s)).flatMap { try? JSONDecoder().decode(QuickChatSettings.self, from: $0) }
    check("update setting: off survives a save", back?.checkForUpdates == false)
}

// ── web links and search: the chat on the stand-in `claude` (mode=web: text, a WebFetch call, its result, more text) ────────────
if part("pictures") {
    let passedBefore = passed, failedBefore = failed
    defer { print("  web: \(passed - passedBefore) of \(passed + failed - passedBefore - failedBefore) checks passed") }
    let tools = "ARG [--tools]\nARG [WebFetch,WebSearch]\nARG [--allowedTools]\nARG [WebFetch,WebSearch]\n"
    let whole = "Let me open that page.\n\nIt is a sample page."
    func waitFor(_ m: QuickChatModel, _ s: TimeInterval = 8, _ f: () -> Bool) {
        let end = Date().addingTimeInterval(s)
        while !f(), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.03)) }
    }

    // the whole answer: the text before and after the tool call, in one answer, the tool's result nowhere; the line is
    // shown while the tool runs and gone when text resumes; ⌘⇧C copies the whole answer
    let c = imageFixChat("web-whole", conf: "tooldelay=1.5\n", mode: "web"), m = c.m
    m.web = true
    let pb = NSPasteboard(name: NSPasteboard.Name("cl-quick-web-check-\(ProcessInfo.processInfo.processIdentifier)"))
    pb.clearContents(); m.pasteboard = pb
    defer { pb.releaseGlobally() }
    m.field = "What is at https://www.example.com/page?"; m.send()
    waitFor(m) { m.turns.last?.activity != nil }
    check("web: while the tool runs the line says Reading example.com…", m.turns.last?.activity == "Reading example.com…", "\(String(describing: m.turns.last?.activity))")
    check("web: the text before the call is on screen at that point", m.turns.last?.answer == "Let me open that page." && m.busy, "\(m.turns.last?.answer ?? "nil")")
    check("web: the answer is not done while the tool runs (nothing to copy yet)", m.turns.last?.phase != .done && m.latestAnswer == nil && !m.copyLatestAnswer())
    c.answered(1)
    let t = m.turns[0]
    check("web: the answer is the text before and after the call, in two paragraphs", t.answer == whole, t.answer)
    check("web: the line is gone when the answer ends", t.activity == nil && t.phase == .done)
    check("web: nothing the tool returned is on screen", !t.answer.contains("SECRET-TOOL-RESULT-TEXT") && !t.thinking.contains("SECRET"))
    check("web: no problem, and its time is known", t.problem == nil && t.seconds != nil)
    check("web: the process ran with the two web tools, allowed up front", ((try? String(contentsOfFile: c.argsFile, encoding: .utf8)) ?? "").contains(tools))
    check("web: ⌘⇧C takes the final full answer", m.copyLatestAnswer() && pb.string(forType: .string) == whole, "\(pb.string(forType: .string) ?? "nil")")

    // a follow-up in the same chat: another answer, whole again
    m.field = "And?"; m.send(); c.answered(2)
    check("web: a follow-up is whole too, in the same `claude`", m.turns.count == 2 && m.turns[1].answer == whole && m.turns[0].answer == whole, "\(m.turns.map(\.answer))")
    check("web: ⌘⇧C then copies the latest, whole too", m.copyLatestAnswer() && pb.string(forType: .string) == whole)

    // a WebSearch shows the searching line
    let s = imageFixChat("web-search", conf: "tool=search\ntooldelay=1.5\n", mode: "web"), sm = s.m
    sm.web = true
    sm.field = "What is new?"; sm.send()
    waitFor(sm) { sm.turns.last?.activity != nil }
    check("web: a search shows Searching the web for “…”…", sm.turns.last?.activity == "Searching the web for “swift concurrency actors”…", "\(String(describing: sm.turns.last?.activity))")
    s.answered(1)
    check("web: and the line is gone after it", sm.turns[0].activity == nil && sm.turns[0].answer == whole)

    // Stop while the tool runs: the answer ends where it is, the line goes, the same `claude` answers the next message
    let h = imageFixChat("web-stop", mode: "webhold"), hm = h.m
    hm.web = true
    hm.field = "What is at that page?"; hm.send()
    waitFor(hm) { hm.turns.last?.activity != nil }
    check("web: the tool is running (its line is shown)", hm.turns.last?.activity == "Reading example.com…")
    let pid = h.pid
    hm.stop()
    check("web: Stop mid-tool: stopped at once, the line gone, the text so far kept",
          hm.turns[0].phase == .stopped && hm.turns[0].activity == nil && hm.turns[0].answer == "Let me open that page.", "\(hm.turns[0].phase) \(String(describing: hm.turns[0].activity)) \(hm.turns[0].answer)")
    check("web: a stopped answer is what ⌘⇧C copies (its text is on screen)", hm.latestAnswer?.id == hm.turns[0].id)
    hm.field = "Try again"; hm.send(); h.answered(2)
    check("web: the next message is answered whole, by the same `claude` (the aborted answer's leftovers dropped)",
          hm.turns.count == 2 && hm.turns[1].answer == whole && hm.turns[0].answer == "Let me open that page." && hm.ended == nil && h.pid == pid,
          "\(hm.turns.map(\.answer)) \(String(describing: hm.ended))")
    check("web: Stop leaves no line behind", hm.turns.allSatisfy { $0.activity == nil })

    // the setting: off, claude runs with no tools at all; a chat on screen keeps its own until a new chat; an empty bar takes it
    let o = imageFixChat("web-off", mode: "web"), om = o.m
    om.web = false
    om.field = "hi"; om.send(); o.answered(1)
    check("web off: no tools, no allowed tools", { let r = (try? String(contentsOfFile: o.argsFile, encoding: .utf8)) ?? ""; return r.contains("ARG [--tools]\nARG []\n") && !r.contains("--allowedTools") && !r.contains("WebFetch") }())
    let pidOff = o.pid
    // the setting turned on while the chat is idle: the next message takes it, in a new `claude` (the folder-change way:
    // "New chat; nothing from the last one was carried over.")
    om.webSettingChanged(true)
    check("web: an idle chat takes a changed setting for its next message", om.web == true)
    om.field = "again"; om.send(); o.answered(1)
    check("web: …which starts a new `claude` with the web tools, and says it is a new chat",
          o.pid != pidOff && ((try? String(contentsOfFile: o.argsFile, encoding: .utf8)) ?? "").contains(tools)
          && om.turns.count == 1 && om.accountNote?.spoken.contains("New chat") == true, "\(o.pid) \(pidOff) \(om.turns.count) \(String(describing: om.accountNote))")
    var on = QuickChatSettings(); on.webLinks = true
    om.defaults = { on }
    om.newChat()
    check("web: a new chat takes the setting", om.web == true)

    // turned off in the middle of an idle chat: the next message has no web tools, whatever the chat had before
    let pidOn = o.pid
    om.field = "with the web"; om.send(); o.answered(1)
    let pidWeb = o.pid
    check("web: a chat started with the web tools has them", pidWeb != pidOn && ((try? String(contentsOfFile: o.argsFile, encoding: .utf8)) ?? "").contains(tools))
    var off = QuickChatSettings(); off.webLinks = false
    om.defaults = { off }
    om.webSettingChanged(false)
    check("web: the setting off reaches the chat on screen at once (nothing is running)", om.web == false)
    om.field = "and now?"; om.send(); o.answered(1)
    let r1 = (try? String(contentsOfFile: o.argsFile, encoding: .utf8)) ?? ""
    check("web: …so its next message has no web tools and no allowed tools",
          o.pid != pidWeb && r1.contains("ARG [--tools]\nARG []\n") && !r1.contains("--allowedTools") && !r1.contains("WebFetch") && om.accountNote?.spoken.contains("New chat") == true, r1)

    // turned off while an answer is running: that answer goes on with the tools it started with, the change applies when it ends
    let b = imageFixChat("web-busy", conf: "tooldelay=1.5\n", mode: "web"), bm = b.m
    bm.web = true
    bm.defaults = { off }
    bm.field = "slow page"; bm.send()
    waitFor(bm) { bm.turns.last?.activity != nil }
    bm.webSettingChanged(false)
    check("web: a change while an answer runs waits for it to end", bm.web == true && bm.busy)
    b.answered(1)
    check("web: …and applies right after it", bm.web == false && bm.turns[0].answer == whole, "\(bm.web) \(bm.turns[0].answer)")
    let pidBusy = b.pid
    bm.field = "next"; bm.send(); b.answered(1)
    let r2 = (try? String(contentsOfFile: b.argsFile, encoding: .utf8)) ?? ""
    check("web: …so the next message has no web tools, in a new `claude`", b.pid != pidBusy && r2.contains("ARG [--tools]\nARG []\n") && !r2.contains("WebFetch"), r2)

    // a chat that ended (the stand-in dies mid-answer) with the web tools: the setting turned off, the next message has none
    func rewrite(_ x: ImageFixChat, mode: String) {
        try? "mode=\(mode)\nargs=\(x.argsFile)\n".write(to: x.dir.appendingPathComponent("stub.conf"), atomically: true, encoding: .utf8)
    }
    let e = imageFixChat("web-ended", mode: "crash"), em = e.m
    em.web = true; em.defaults = { off }
    em.field = "hi"; em.send()
    waitFor(em) { em.ended != nil }
    check("web: the chat with the web tools ended", em.ended == .failed && (try? String(contentsOfFile: e.argsFile, encoding: .utf8))?.contains(tools) == true, "\(String(describing: em.ended))")
    rewrite(e, mode: "web")
    em.webSettingChanged(false)
    check("web: the setting off reaches an ended chat too", em.web == false)
    em.field = "once more"; em.send(); e.answered(1)
    let r3 = (try? String(contentsOfFile: e.argsFile, encoding: .utf8)) ?? ""
    check("web: …so the next message starts a new chat with no tools", r3.contains("ARG [--tools]\nARG []\n") && !r3.contains("WebFetch") && em.turns.count == 1, r3)
    // Retry of an ended chat, and the first key after it, start from the setting as it is
    let e2 = imageFixChat("web-ended2", mode: "crash"), em2 = e2.m
    em2.web = true; em2.defaults = { off }
    em2.field = "hi"; em2.send()
    waitFor(em2) { em2.ended != nil }
    rewrite(e2, mode: "web")
    em2.again(); e2.answered(1)
    let r4 = (try? String(contentsOfFile: e2.argsFile, encoding: .utf8)) ?? ""
    check("web: Retry of an ended chat starts from the setting (off): no tools", r4.contains("ARG [--tools]\nARG []\n") && !r4.contains("WebFetch"), r4)
    let e3 = imageFixChat("web-ended3", mode: "crash"), em3 = e3.m
    em3.web = true; em3.defaults = { off }
    em3.field = "hi"; em3.send()
    waitFor(em3) { em3.ended != nil }
    em3.field = "x"       // the first key after the chat ended: the dead chat goes
    check("web: the first key after an ended chat clears it and takes the setting", em3.ended == nil && em3.turns.isEmpty && em3.web == false)
    for x in [em, em2, em3, bm] { x.shutdown() }
    for d in [b.dir, e.dir, e2.dir, e3.dir] { try? FileManager.default.removeItem(at: d) }

    // an answer that only talks about rate limits is not a limit (nothing blocked, the next message goes); a real refusal is
    let lw = imageFixChat("web-limitword", mode: "limitword"), lwm = lw.m
    lwm.field = "What does a 429 mean?"; lwm.send(); lw.answered(1)
    check("limit words: an ordinary answer that mentions a rate limit is a plain answer", lwm.turns[0].problem == nil && lwm.turns[0].phase == .done
          && lwm.turns[0].answer.contains("rate limit reached"), "\(String(describing: lwm.turns[0].problem)) \(lwm.turns[0].phase)")
    check("limit words: …and blocks nothing", !lwm.blocked && lwm.level?.refusedUntil == nil)
    lwm.field = "again"; lwm.send(); lw.answered(2)
    check("limit words: …so the next message goes through", lwm.turns.count == 2 && lwm.turns[1].phase == .done)
    let lr = imageFixChat("web-limitreal", mode: "limit"), lrm = lr.m
    lrm.field = "hello"; lrm.send()
    waitFor(lrm) { lrm.turns.last?.phase == .failed }
    check("limit words: Claude Code's own refusal is still a full limit", lrm.turns[0].phase == .failed && lrm.turns[0].problem == .limitFull, "\(String(describing: lrm.turns[0].problem))")
    check("limit words: …and blocks the account until it resets", lrm.blocked, "\(String(describing: lrm.level))")
    lwm.shutdown(); lrm.shutdown()
    for d in [lw.dir, lr.dir] { try? FileManager.default.removeItem(at: d) }
    // a text joins the one before it as a paragraph: after one line break one more, after none a blank line
    check("web: the paragraph gap is nothing at the start, 2 breaks after text, 1 after a line break, 0 after a blank line",
          QuickChatModel.paragraphGap(after: "").isEmpty && QuickChatModel.paragraphGap(after: "a") == "\n\n"
          && QuickChatModel.paragraphGap(after: "a\n") == "\n" && QuickChatModel.paragraphGap(after: "a\n\n").isEmpty)
    // an empty bar takes the change at once; its idle `claude` is replaced by the next message
    om.newChat()
    om.webSettingChanged(false)
    check("web: a bar with no chat takes the setting at once", om.web == false)
    check("web: a missing key is off; off and on are read; a wrong type is off",
          (try? JSONDecoder().decode(QuickChatSettings.self, from: Data("{}".utf8)))?.webLinks == false
          && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data(#"{"webLinks":true}"#.utf8)))?.webLinks == true
          && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data(#"{"webLinks":false}"#.utf8)))?.webLinks == false
          && (try? JSONDecoder().decode(QuickChatSettings.self, from: Data(#"{"webLinks":"no"}"#.utf8)))?.webLinks == false
          && QuickChatSettings().webLinks == false)
    for x in [m, sm, hm, om] { x.shutdown() }
    for d in [c.dir, s.dir, h.dir, o.dir] { try? FileManager.default.removeItem(at: d) }
}

// ── Preview (⤢) on an html block, and its window (never ordered in: QCHTMLPreview.reveal is off); the page in place is
// checked in Checks/panel/inline.swift ───────────────────────────────────────────────────────────────────────────────
if part("preview") {
    let m = chat.model
    chat.open(); spin(0.3)
    func previewMark(_ answer: String) -> CGRect? {
        var t = QuickChatTurn(question: "q"); t.answer = answer; t.phase = .done
        m.turns = [t]; spin(0.5)
        return QCStepTargets.shared.marks["preview"]
    }
    let sampleHTML = "<h1>Sample</h1>\n<p>Hello <a href=\"https://example.com\">link</a></p>"
    if let r = previewMark("Here:\n```html\n\(sampleHTML)\n```") {
        check("preview: an html block has the control (⤢), 24 pt tall like Copy", abs(r.height - QCSpace.small) < 0.5 && abs(r.width - QCSpace.small) < 0.5, "\(r)")
    } else { check("preview: an html block has the control", false) }
    check("preview: an htm block has it too", previewMark("```htm\n<p>x</p>\n```") != nil)
    check("preview: the language in capitals has it too", previewMark("```HTML\n<p>x</p>\n```") != nil)
    for lang in ["swift", "", "xml", "htmlx", "js", "css"] {
        check("preview: a \(lang.isEmpty ? "plain" : lang) block has none", previewMark("```\(lang)\n<p>x</p>\n```") == nil)
    }
    check("preview: text with no code block has none", previewMark("a <p>tag</p> in text") == nil)
    check("preview: the language test is html or htm in any case",
          ["html", "htm", "HTML", "Htm", " html "].allSatisfy(QCFence.isHTML) && !["", "xhtml", "htmlx", "ht"].contains(where: QCFence.isHTML))
    m.turns = []; spin(0.2)

    do {      // where the window opens: beside the chat panel, floating only when there is no room
        let screen = NSRect(x: 0, y: 0, width: 1600, height: 1000), size = NSSize(width: 720, height: 560)
        let right = QCHTMLPreview.placement(panel: NSRect(x: 100, y: 300, width: 520, height: 580), screen: screen, size: size)
        check("preview: room on the right of the panel: beside it, top lines aligned, not floating",
              right.origin == NSPoint(x: 632, y: 320) && !right.floating, "\(right)")
        let left = QCHTMLPreview.placement(panel: NSRect(x: 1000, y: 300, width: 520, height: 580), screen: screen, size: size)
        check("preview: room only on the left: to the left of it, not floating", left.origin == NSPoint(x: 268, y: 320) && !left.floating, "\(left)")
        let none = QCHTMLPreview.placement(panel: NSRect(x: 500, y: 300, width: 520, height: 580), screen: screen, size: size)
        check("preview: no room either side: centred and floating", none.origin == NSPoint(x: 440, y: 220) && none.floating, "\(none)")
        let low = QCHTMLPreview.placement(panel: NSRect(x: 100, y: 0, width: 520, height: 300), screen: screen, size: size)
        check("preview: kept on the screen when the panel is low", low.origin.y == 0 && !low.floating, "\(low)")
        let bare = QCHTMLPreview.placement(panel: nil, screen: screen, size: size)
        check("preview: no panel showing: centred, not floating", bare.origin == NSPoint(x: 440, y: 220) && !bare.floating)
    }

    QCHTMLPreview.reveal = false
    let pv = QCHTMLPreview.shared
    // the plug-in that holds WebKit: loaded by a page and nothing before one, from the right place alone (Checks/panel/plugin.swift)
    previewPluginChecks(pv)

    // the window and its view: made on a press, with the isolation in place before the first load
    var steps: [String] = []
    var atLoad: [String] = []
    var flagStillUp = false
    pv.trace = { s in
        steps.append(s)
        if s == "load" {          // just before loadHTMLString: the flag is up, and a click, a form or a frame gets nothing
            atLoad = [pv.decide(isMainFrame: true, type: .linkActivated, download: false),
                      pv.decide(isMainFrame: true, type: .formSubmitted, download: false),
                      pv.decide(isMainFrame: false, type: .other, download: false),
                      pv.decide(isMainFrame: true, type: .other, download: true)].map { "\($0?.rawValue ?? -1)" }
            flagStillUp = pv.allowInitialLoad
        }
    }
    check("preview: nothing exists before Preview is pressed", pv.window == nil && pv.page == nil)
    QCHTMLPreview.forgetCompiledRules()
    let compiles0 = QCHTMLPreview.compiles
    autoreleasepool { pv.show(sampleHTML) }       // this program's outermost pool never drains: the window is made inside one that does
    spinUntil(15) { pv.page != nil }
    check("plug-in: loaded by the first page", QCPreviewLoader.isLoaded && QCPreviewLoader.refused == nil, "\(String(describing: QCPreviewLoader.refused))")
    check("preview: compiled, then the rules added, then loaded, in that order", steps.prefix(3).elementsEqual(["compile", "add rules", "load"]), "\(steps)")
    check("preview: before the load, a click, a form, a frame and a download are all cancelled, and the initial load is still allowed after them",
          atLoad == Array(repeating: "\(WKNavigationActionPolicy.cancel.rawValue)", count: 4) && flagStillUp, "\(atLoad) \(flagStillUp)")
    if let w = pv.window, let v = pv.page {
        let c = v.configuration
        check("preview: the data store is non-persistent", c.websiteDataStore.isPersistent == false)
        check("preview: JavaScript is off", c.defaultWebpagePreferences.allowsContentJavaScript == false)
        check("preview: link previews (the force-click popover) are off", v.allowsLinkPreview == false)
        check("preview: Safe Browsing lookups are off", c.preferences.isFraudulentWebsiteWarningEnabled == false)
        check("preview: the link-click guard script is in", c.userContentController.userScripts.count == 1 && c.userContentController.userScripts[0].source == QCHTMLPreview.guardScript)
        check("preview: the window is titled Preview, titled and resizable, about 720 × 560",
              w.title == "Preview" && w.styleMask.contains(.titled) && w.styleMask.contains(.resizable) && w.styleMask.contains(.closable)
              && abs(w.contentLayoutRect.width - 720) < 1 && abs(w.contentLayoutRect.height - 560) < 1, "\(w.contentLayoutRect)")
        check("preview: the window is kept after closing by us alone", w.isReleasedWhenClosed == false && w.delegate === pv)
        check("preview: the page is the window's content and the delegates are set", w.contentView === v && pv.web != nil && v.navigationDelegate === pv.web && v.uiDelegate === pv.web)
        check("preview: it was not ordered in (checks show nothing)", !w.isVisible)
    } else { check("preview: the window and web view exist after a press", false) }
    let rules = (try? JSONSerialization.jsonObject(with: Data(QCHTMLPreview.blockAll.utf8))) as? [[String: [String: String]]]
    check("preview: the rule list blocks every load (url-filter .* and action block)",
          rules?.count == 1 && rules?[0]["trigger"]?["url-filter"] == ".*" && rules?[0]["action"]?["type"] == "block")
    spinUntil(15) { steps.contains("finished") || steps.contains("failed load") }
    check("preview: the initial load was allowed once, finished, and the flag went", steps.contains("finished") && !steps.contains("failed load") && !pv.allowInitialLoad, "\(steps)")
    check("preview: after it, even a main-frame load is cancelled", pv.decide(isMainFrame: true, type: .other, download: false) == .cancel)
    check("preview: …and a link click, a reload, a back-forward", [WKNavigationType.linkActivated, .reload, .backForward, .formResubmitted]
        .allSatisfy { pv.decide(isMainFrame: true, type: $0, download: false) == .cancel })
    check("preview: a response that is no page is cancelled, a page allowed",
          pv.responsePolicy(canShow: false) == .cancel && pv.responsePolicy(canShow: true) == .allow)
    check("preview: what is compiled is the block-all list", QCHTMLPreview.encodedRules == QCHTMLPreview.blockAll)
    check("preview: the page is a QCPreviewWebView (its context menu is filtered)", pv.page.map { NSStringFromClass(type(of: $0)) } == "QCPreviewWebView")
    do {      // the right-click menu: only the Copy items stay (the downloads and Open… items would skip the rules)
        let drop = ["DownloadLinkedFile", "DownloadImage", "DownloadMedia", "OpenLink", "OpenLinkInNewWindow", "OpenImageInNewWindow",
                    "OpenMediaInNewWindow", "OpenFrameInNewWindow", "Reload", "SearchWeb"]
        let keep = ["Copy", "CopyImage", "CopyLink", "CopyMediaLink"]
        let menu = NSMenu()
        func add(_ id: String?) { let i = NSMenuItem(title: id ?? "x", action: nil, keyEquivalent: ""); i.identifier = id.map { NSUserInterfaceItemIdentifier("WKMenuItemIdentifier" + $0) }; menu.addItem(i) }
        menu.addItem(.separator())
        for id in drop.prefix(4) { add(id) }
        menu.addItem(.separator())
        for id in keep { add(id) }
        menu.addItem(.separator()); menu.addItem(.separator())
        for id in drop.dropFirst(4) { add(id) }
        add(nil)
        menu.addItem(.separator())
        // through the view's own override, with an event made here (never posted): deleting the override fails this
        let rightDown = NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        pv.page?.willOpenMenu(menu, with: rightDown)
        let left = menu.items.map { $0.identifier?.rawValue ?? ($0.isSeparatorItem ? "-" : "?") }
        check("preview: the view's willOpenMenu keeps only the Copy items, with no separator first, last or doubled",
              left == keep.map { "WKMenuItemIdentifier" + $0 }, "\(left)")
        check("preview: …and no Services submenu (plug-ins off)", menu.allowsContextMenuPlugIns == false)
    }
    check("preview: nothing can be dropped on the page (no dragged types, and none can be registered)", {
        pv.page?.registerForDraggedTypes([.fileURL, .URL, .string])
        return pv.page?.registeredDraggedTypes.isEmpty == true
    }())
    check("preview: the delegate takes both didBecome download callbacks",
          pv.web?.responds(to: #selector(WKNavigationDelegate.webView(_:navigationAction:didBecome:))) == true
          && pv.web?.responds(to: #selector(WKNavigationDelegate.webView(_:navigationResponse:didBecome:))) == true)

    // another press replaces the content in the same window (a new view each time: the old one is released)
    weak let firstView = pv.page
    weak let firstWindow = pv.window         // weak: this check must not keep the window it later sees closed
    var allowed: WKNavigationActionPolicy?
    steps = []
    pv.trace = { s in steps.append(s); if s == "load" { allowed = pv.decide(isMainFrame: true, type: .other, download: false) } }
    autoreleasepool { pv.show("<p>second</p>") }
    spinUntil(15) { steps.contains("load") }
    check("preview: the initial load of a new press is allowed (.other, main frame)", allowed == .allow && !pv.allowInitialLoad, "\(String(describing: allowed))")
    check("preview: a second press shows in the same window, with a new web view", pv.window === firstWindow && pv.page != nil && pv.page !== firstView)
    spinUntil(5) { firstView == nil }
    check("preview: the first web view is released when replaced", firstView == nil)

    // the behaviour probe: a listener on 127.0.0.1 and a page that points every vector at it. With the isolation in place not
    // one connection arrives and the page's script never runs; with the rules left out (a mutation) connections do arrive, so a
    // regression in the parts that isolate would be seen. The web view stays offscreen (the window is never ordered in).
    final class Loopback {
        private var listener: NWListener?
        private(set) var connections = 0
        /// The request path of each plain-HTTP request that arrived ("img" for GET /img); a bare connection (a preconnect, a
        /// TLS hello) counts as a connection but has no path.
        private(set) var paths: [String] = []
        private(set) var port: UInt16 = 0
        func start() -> Bool {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
            guard let l = try? NWListener(using: params) else { return false }
            l.newConnectionHandler = { [weak self] c in
                self?.connections += 1
                c.start(queue: .main)
                c.receive(minimumIncompleteLength: 1, maximumLength: 2048) { data, _, _, _ in
                    if let d = data, let s = String(data: d, encoding: .utf8) {
                        let parts = s.prefix { $0 != "\r" && $0 != "\n" }.split(separator: " ")
                        if parts.count >= 2 { self?.paths.append(String(parts[1].dropFirst())) }
                    }
                    c.cancel()
                }
            }
            var ready = false
            l.stateUpdateHandler = { if case .ready = $0 { ready = true } }
            l.start(queue: .main)
            spinUntil(5) { ready }
            port = l.port?.rawValue ?? 0
            listener = l
            return ready && port != 0
        }
        func stop() { listener?.cancel(); listener = nil }
        /// Pumps the run loop until no new connection has arrived for `quiet` s (`ceiling` s at most), so what a slow machine
        /// starts late is counted too.
        func settle(quiet: TimeInterval = 1.5, ceiling: TimeInterval = 20) {
            let end = Date().addingTimeInterval(ceiling)
            var seen = connections, since = Date()
            while Date() < end, Date().timeIntervalSince(since) < quiet {
                spin(0.1)
                if connections != seen { seen = connections; since = Date() }
            }
        }
    }
    /// Every vector, each at its own path on the listener, plain HTTP and (img, preconnect, link, ping) HTTPS too: a TLS hello
    /// is an accepted connection as well. The page's own script (`document.title = 'js'`) must not run.
    func probeHTML(_ port: UInt16) -> String {
        let u = { (tag: String) in "http://127.0.0.1:\(port)/\(tag)" }
        let s = { (tag: String) in "https://127.0.0.1:\(port)/\(tag)" }
        return """
        <!doctype html><html><head><title>probe</title>
        <meta http-equiv="refresh" content="1;url=\(u("refresh"))">
        <link rel="preconnect" href="\(u("preconnect"))"><link rel="preconnect" href="\(s("preconnect-s"))">
        <link rel="prefetch" href="\(u("prefetch"))"><link rel="dns-prefetch" href="\(u("dns-prefetch"))">
        <link rel="stylesheet" href="\(u("css-link"))"><link rel="preload" as="image" href="\(u("preload"))">
        <style>@import url("\(u("css-import"))");
        @font-face { font-family: F; src: url("\(u("font"))"); }
        body { font-family: F; background: url("\(u("css-url"))"); }
        .cur { cursor: url("\(u("cursor"))"), auto; width: 40px; height: 20px; }
        .iset { background-image: image-set(url("\(u("image-set"))") 1x); width: 40px; height: 20px; }</style>
        <script>document.title = 'js'</script></head>
        <body><a id="t" href="\(u("trusted"))" ping="\(u("trusted-ping"))">trusted link</a>
        <img src="\(u("img"))"><img src="\(s("img-s"))"><img srcset="\(u("srcset")) 1x">
        <picture><source srcset="\(u("picture"))"><img alt="p"></picture>
        <svg width="20" height="20"><image href="\(u("svg-image"))" width="20" height="20"></image></svg>
        <input type="image" src="\(u("input-image"))">
        <iframe src="\(u("iframe"))"></iframe><object data="\(u("object"))"></object><video poster="\(u("poster"))"></video>
        <video src="\(u("video"))" preload="auto"></video><audio src="\(u("audio"))" preload="auto"></audio>
        <video><source src="\(u("source"))"><track default kind="captions" src="\(u("track"))"></video>
        <div class="cur">cursor</div><div class="iset">image-set</div>
        <a id="a1" href="\(u("href"))" ping="\(u("ping"))">link</a>
        <a id="a2" href="\(s("href-s"))" ping="\(s("ping-s"))">https link</a>
        <svg width="100" height="20"><a id="a3" href="\(u("svg-a"))"><text y="15">svg a</text></a></svg>
        <img usemap="#m" width="50" height="50" src="data:image/gif;base64,R0lGODlhAQABAAAAACH5BAEKAAEALAAAAAABAAEAAAICTAEAOw=="><map name="m"><area id="a4" shape="rect" coords="0,0,50,50" href="\(u("area"))" ping="\(u("area-ping"))"></map>
        <div id="host"><template shadowrootmode="open"><a id="a5" href="\(u("shadow"))" ping="\(u("shadow-ping"))">shadow a</a></template></div>
        <form id="f" action="\(u("form"))"><input name="q" value="x"><button id="sb" type="submit">go</button></form>
        </body></html>
        """
    }
    /// What the client world (the guard's own) answers to the guard's deterministic check: a cancelable, composed click on an
    /// HTML a, an area, an SVG a, a MathML element with an href, an a in an open and one in a closed shadow root (made here, so the
    /// closed root's reference is ours), a submit button; an auxclick; a submit event; an Enter in an input, a textarea, in a
    /// closed root's input and on a div; and, which must NOT be cancelled, a mousedown (selecting) and ⌘C.
    let guardCheckScript = """
    (function () {
      var url = 'http://127.0.0.1:1/g', out = {};
      function click(el) { var e = new MouseEvent('click', { bubbles: true, cancelable: true, composed: true }); el.dispatchEvent(e); return e.defaultPrevented; }
      function add(el) { document.body.appendChild(el); return el; }
      function key(el, k, mods) { var e = new KeyboardEvent('keydown', Object.assign({ key: k, bubbles: true, cancelable: true, composed: true }, mods || {})); el.dispatchEvent(e); return e.defaultPrevented; }
      var a = add(document.createElement('a')); a.href = url; a.ping = url; out.html_a = click(a);
      var map = add(document.createElement('map')), area = document.createElement('area'); area.href = url; map.appendChild(area); out.area = click(area);
      var svg = add(document.createElementNS('http://www.w3.org/2000/svg', 'svg')), sa = document.createElementNS('http://www.w3.org/2000/svg', 'a'); sa.setAttribute('href', url); svg.appendChild(sa); out.svg_a = click(sa);
      var math = add(document.createElementNS('http://www.w3.org/1998/Math/MathML', 'math')), ma = document.createElementNS('http://www.w3.org/1998/Math/MathML', 'mrow'); ma.setAttribute('href', url); math.appendChild(ma); out.mathml = click(ma);
      var open = add(document.createElement('div')).attachShadow({ mode: 'open' }), oa = document.createElement('a'); oa.href = url; oa.ping = url; open.appendChild(oa); out.open_shadow_a = click(oa);
      var closed = add(document.createElement('div')).attachShadow({ mode: 'closed' }), ca = document.createElement('a'); ca.href = url; ca.ping = url; closed.appendChild(ca); out.closed_shadow_a = click(ca);
      var form = add(document.createElement('form')), b = document.createElement('button'); form.action = url; b.type = 'submit'; form.appendChild(b); out.submit_button = click(b);
      var cform = add(document.createElement('div')).attachShadow({ mode: 'closed' }), f2 = document.createElement('form'), i2 = document.createElement('input'); f2.appendChild(i2); cform.appendChild(f2);
      out.enter_in_closed_shadow_input = key(i2, 'Enter');
      var i3 = add(document.createElement('input')); out.enter_in_input = key(i3, 'Enter');
      out.enter_in_textarea = key(add(document.createElement('textarea')), 'Enter');
      out.enter_in_div = key(add(document.createElement('div')), 'Enter');
      var aux = new MouseEvent('auxclick', { bubbles: true, cancelable: true, composed: true, button: 1 }); a.dispatchEvent(aux); out.auxclick = aux.defaultPrevented;
      var sub = new Event('submit', { bubbles: true, cancelable: true }); form.dispatchEvent(sub); out.submit_event = sub.defaultPrevented;
      var md = new MouseEvent('mousedown', { bubbles: true, cancelable: true, composed: true }); a.dispatchEvent(md); out.NOT_mousedown = md.defaultPrevented;
      out.NOT_cmd_c = key(i3, 'c', { metaKey: true });
      return JSON.stringify(out);
    })()
    """
    struct ProbeRun {
        var connections = 0, paths: [String] = [], steps: [String] = []
        var title: String?, clientFlag: Any?, pageFlag: Any?, guardCheck: [String: Bool] = [:]
    }
    /// Evaluates `code` in the preview's page in `world`; nil when it fails or answers nothing.
    func evaluate(_ code: String, in world: WKContentWorld) -> Any? {
        var out: Any??
        pv.page?.evaluateJavaScript(code, in: nil, in: world) { r in if case .success(let v) = r { out = .some(v) } else { out = .some(nil) } }
        spinUntil(5) { out != nil }
        return out ?? nil
    }
    /// Loads the probe page in the preview, waits for it to finish and a second more, then clicks every link three ways: a
    /// script of ours dispatching a click (the page's own scripts are off), then trusted ones, a mouseMoved, mouseDown and mouseUp
    /// handed straight to the view over the first link's rectangle (no system event is posted); waits again. Then the guard's
    /// deterministic check and its flag are read in the client world.
    func probe() -> ProbeRun? {
        let lb = Loopback()
        guard lb.start() else { check("probe: a listener on 127.0.0.1 started", false); return nil }
        defer { lb.stop() }
        var run = ProbeRun()
        pv.trace = { run.steps.append($0) }
        autoreleasepool { pv.show(probeHTML(lb.port)) }
        spinUntil(15) { run.steps.contains("finished") || run.steps.contains("failed load") }
        spin(1.0)
        let rect = evaluate("var r = document.getElementById('t').getBoundingClientRect(); [r.x, r.y, r.width, r.height]", in: .defaultClient) as? [Double]
        _ = evaluate("var c = function (el) { el.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, composed: true })); }; ['a1', 'a2', 'a3', 'a4', 'sb'].forEach(function (i) { c(document.getElementById(i)); }); c(document.getElementById('host').shadowRoot.getElementById('a5')); 1", in: .page)
        if let r = rect, r.count == 4, let v = pv.page, let w = pv.window {
            let p = v.convert(NSPoint(x: r[0] + r[2] / 2, y: r[1] + r[3] / 2), to: nil)
            func event(_ t: NSEvent.EventType, _ n: Int) -> NSEvent {
                NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                   context: nil, eventNumber: n, clickCount: 1, pressure: 1)!
            }
            v.mouseMoved(with: event(.mouseMoved, 1)); spin(0.2)
            v.mouseDown(with: event(.leftMouseDown, 2)); spin(0.1)
            v.mouseUp(with: event(.leftMouseUp, 3))
        } else { check("probe: the trusted link's rectangle was found", false, "\(String(describing: rect))") }
        spin(2.0)
        if lb.connections > 0 { lb.settle() }          // a run that sees requests waits for the last of them (a sealed one has none)
        run.title = evaluate("document.title", in: .page) as? String
        run.clientFlag = evaluate("window.__qcGuard", in: .defaultClient)
        run.pageFlag = evaluate("typeof window.__qcGuard", in: .page)
        if let json = evaluate(guardCheckScript, in: .defaultClient) as? String, let d = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Bool] { run.guardCheck = d }
        run.connections = lb.connections; run.paths = lb.paths
        return run
    }
    func decided(_ r: ProbeRun?, _ type: Int, _ path: String) -> Bool { r?.steps.contains("decide \(type) /\(path) cancel") == true }

    // mutation 1: rules left out, and the page policy with them. Every fetch vector that WebKit really starts reaches the listener
    // (the paths below fired in every run; `prefetch`, `dns-prefetch` and `track` do not fire in WKWebView even unprotected).
    QCHTMLPreview.addRules = false
    QCHTMLPreview.addPolicy = false
    var noRules = probe()
    // …and the rules alone left out: the page policy by itself lets none of them through (Checks/pagepolicy.sh has the rest of it)
    QCHTMLPreview.addPolicy = true
    let policyAlone = probe()
    QCHTMLPreview.addRules = true
    // Two groups. The first (style sheets, media, preload) arrived in every run, the CI runner's included (run 44919902886:
    // 22 connections, every one of these and not one of the second): required wherever the control runs. The second (images,
    // css urls, fonts, a cursor, a poster) are what WebKit starts only when it paints the page, and that runner never did,
    // although the page had been laid out (the link's rectangle was read). A machine that starts none of them, with the rules
    // left out, can't show them: they are skipped, said so with the counts, and the rules-on check below still holds every
    // one of them (and all else) to not one connection. Some of them arriving and others not is a failure, never a skip.
    let always = ["css-import", "css-link", "video", "audio", "source", "preload"]
    let drawn = ["img", "css-url", "font", "srcset", "picture", "svg-image", "input-image", "poster", "image-set", "cursor"]
    // QC_PROBE_NO_DRAWN=1 simulates that runner: the control's own paths lose the second group
    if ProcessInfo.processInfo.environment["QC_PROBE_NO_DRAWN"] != nil { noRules?.paths.removeAll { drawn.contains($0) } }
    func arrived(_ r: ProbeRun?, _ kinds: [String]) -> [String] { kinds.filter { r?.paths.contains($0) == true } }
    let drawnSkipped = ((noRules?.connections ?? 0) > 0 && arrived(noRules, drawn).isEmpty && arrived(noRules, always).count == always.count) ? drawn : []
    if !drawnSkipped.isEmpty {
        var counts: [String: Int] = [:]
        for p in noRules?.paths ?? [] { counts[p, default: 0] += 1 }
        print("NOTE probe: the control skips \(drawnSkipped.count) kinds (\(drawnSkipped.joined(separator: ", "))): with the rules left out this machine started none of them, while it started every sheet, media and preload one; the rules-on check below still requires no connection at all. \(noRules?.connections ?? -1) connections, paths \(counts.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" })")
    }
    let controlNeeds = always + (drawnSkipped.isEmpty ? drawn : [])
    check("probe: with the rules left out the listener sees connections and the specific requests (so a lost rule list would be seen)",
          (noRules?.connections ?? 0) > 0 && controlNeeds.allSatisfy { noRules?.paths.contains($0) == true },
          "\(noRules?.connections ?? -1) missing \(controlNeeds.filter { noRules?.paths.contains($0) != true })")
    check("probe: with only the rules left out, the page policy lets no request of the page's through", policyAlone.map { arrived($0, always + drawn).isEmpty } == true
          && policyAlone?.title == "probe", "\(String(describing: policyAlone?.paths)) \(String(describing: policyAlone?.title))")
    // mutation 2: click guard left out (and the page policy, which would refuse the form and the frame before the navigation
    // rule is asked). A click makes WebKit connect (no request is sent, the rules block it) before the
    // policy is asked and cancels; the policy was asked about every link, the trusted click included.
    QCHTMLPreview.addGuard = false
    QCHTMLPreview.addPolicy = false
    let noGuard = probe()
    QCHTMLPreview.addGuard = true
    QCHTMLPreview.addPolicy = true
    let clicked = ["href", "href-s", "svg-a", "area", "shadow", "trusted"]
    check("probe: with the click guard left out the clicks reach WebKit (connections, and the policy cancels each link, the trusted click's too)",
          (noGuard?.connections ?? 0) > 0 && clicked.allSatisfy { decided(noGuard, 0, $0) }, "\(noGuard?.connections ?? -1) \(clicked.filter { !decided(noGuard, 0, $0) })")
    check("probe: …and the guard's deterministic check fails without it (an HTML a click is not cancelled)", noGuard?.guardCheck["html_a"] == false && (noGuard?.clientFlag as? Int) == nil,
          "\(String(describing: noGuard?.guardCheck)) \(String(describing: noGuard?.clientFlag))")
    // the real thing
    let sealed = probe()
    check("probe: the page loaded and finished, rules added before it", sealed?.steps.contains("finished") == true && sealed?.steps.contains("failed load") == false && sealed?.steps.first == "compile" && sealed?.steps.dropFirst().first == "add rules", "\(String(describing: sealed?.steps))")
    check("probe: not one connection reached 127.0.0.1 (img, https img, srcset, picture, svg image, input image, css url, @import, link, preload, font, cursor, image-set, preconnect, https preconnect, prefetch, dns-prefetch, iframe, object, poster, video, audio, source, track, http and https links and pings, svg a, area, shadow-root a, form submit, meta refresh, trusted mouse clicks)",
          sealed?.connections == 0, "\(String(describing: sealed?.connections)) \(String(describing: sealed?.paths))")
    // (under the page policy WebKit refuses the frame itself, before it asks the navigation rule: that rule's own answer is seen
    // in the run without the policy)
    check("probe: the vectors did fire: the meta refresh was asked and cancelled, the iframe too where the page policy doesn't refuse it first, and no click ever reached the policy",
          decided(sealed, -1, "refresh") && decided(noGuard, -1, "iframe") && sealed?.steps.contains(where: { $0.contains("/iframe") }) == false && (sealed?.steps.contains(where: { $0.hasPrefix("decide 0 ") || $0.hasPrefix("decide 2 ") }) ?? true) == false, "\(String(describing: sealed?.steps))")
    check("probe: the page's script did not run (the title is still the page's own)", sealed?.title == "probe", "\(String(describing: sealed?.title))")
    let policyInPage = evaluate(policyScript, in: .defaultClient) as? String
    check("probe: the page policy stands first in the page's head", policyInPage == QCPagePolicy.content, "\(String(describing: policyInPage))")
    check("probe: the guard ran with JavaScript off, in its own world (the flag is there and not in the page's)", (sealed?.clientFlag as? Int) == 1 && (sealed?.pageFlag as? String) == "undefined",
          "\(String(describing: sealed?.clientFlag)) \(String(describing: sealed?.pageFlag))")
    let mustCancel = ["html_a", "area", "svg_a", "mathml", "open_shadow_a", "closed_shadow_a", "submit_button", "enter_in_closed_shadow_input", "enter_in_input",
                      "enter_in_textarea", "enter_in_div", "auxclick", "submit_event"]
    check("probe: in the guard's world a click on an HTML, SVG and MathML link, an area, a link in an open and a closed shadow root, and a submit button, an auxclick, a submit and an Enter (also in a closed root) are all cancelled",
          mustCancel.allSatisfy { sealed?.guardCheck[$0] == true }, "\(String(describing: sealed?.guardCheck))")
    check("probe: …and a mousedown (selecting) and ⌘C are not", sealed?.guardCheck["NOT_mousedown"] == false && sealed?.guardCheck["NOT_cmd_c"] == false, "\(String(describing: sealed?.guardCheck))")

    // a rule list that can't be compiled: nothing is loaded, a short message stands in
    let goodRules = QCHTMLPreview.encodedRules
    QCHTMLPreview.encodedRules = "not rules"
    steps = []
    pv.trace = { steps.append($0) }
    pv.show("<p>third</p>")
    spinUntil(15) { steps.contains("failed") }
    check("preview: when the rules don't compile the page is not loaded", steps == ["compile", "failed"] && pv.page == nil && pv.window?.contentView is NSTextField, "\(steps)")
    QCHTMLPreview.encodedRules = goodRules

    // closing releases the window and the web view; the temporary rule store goes
    // (This program's outermost autorelease pool never drains, and CheckQuiet.verify's NSApp.windows puts every live window
    // into it: so the window under test is made and closed inside a pool of its own, and looked at after that pool drained.)
    pv.close()
    steps = []
    pv.trace = { steps.append($0) }
    func weakPair() -> (() -> Bool, () -> Bool) {
        weak let w = pv.window
        weak let v = pv.page
        return ({ w == nil }, { v == nil })
    }
    var windowGone = { false }, viewGone = { false }
    autoreleasepool {
        pv.show("<p>fourth</p>")
        spinUntil(15) { pv.page != nil }
        (windowGone, viewGone) = weakPair()
        pv.window?.close()
        spin(0.2)
    }
    check("preview: after the close the shared object holds neither", pv.window == nil && pv.page == nil)
    check("preview: the window is released", spinUntil(10) { windowGone() })
    check("preview: the web view is released", spinUntil(10) { viewGone() })
    let folders = QCHTMLPreview.compileFolders.suffix(QCHTMLPreview.compiles - compiles0)
    check("preview: the rules were compiled once for the good list (and once for the bad one), not once per press",
          QCHTMLPreview.compiles - compiles0 == 2, "\(QCHTMLPreview.compiles - compiles0)")
    check("preview: each rule store folder is gone once its compile is done", !folders.isEmpty && folders.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) }, "\(folders)")
    check("preview: lists are compiled under the app's own parent (<tmp>/<bundle id>/preview-rules)",
          !folders.isEmpty && folders.allSatisfy { $0.deletingLastPathComponent().path == QCHTMLPreview.rulesParent.path }
          && QCHTMLPreview.rulesParent.path.hasSuffix("/preview-rules"), "\(QCHTMLPreview.rulesParent.path)")
    do {      // a stale folder from a crash is swept at launch: only inside the parent, and only one 60 s old
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("cl_quick-sweep-check-\(UUID().uuidString)", isDirectory: true)
        let dir = root.appendingPathComponent("preview-rules", isDirectory: true)
        let old = dir.appendingPathComponent("old"), young = dir.appendingPathComponent("young"), bystander = root.appendingPathComponent("cl_quick-preview-bystander")
        for u in [old, young, bystander] { try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true) }
        try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-120)], ofItemAtPath: old.path)
        try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-120)], ofItemAtPath: bystander.path)
        QCHTMLPreview.sweepStaleFolders(in: dir)
        check("preview: the launch sweep removes a folder over 60 s old in its parent, keeps a young one, and touches nothing outside the parent",
              !FileManager.default.fileExists(atPath: old.path) && FileManager.default.fileExists(atPath: young.path) && FileManager.default.fileExists(atPath: bystander.path))
        try? FileManager.default.removeItem(at: root)
    }
    steps = []
    pv.trace = { steps.append($0) }
    pv.show("<p>fifth</p>")                       // a press after a close makes a new window
    spinUntil(15) { pv.page != nil }
    check("preview: a press after a close opens a new window and view", pv.window != nil && pv.page != nil)
    pv.close()
    check("preview: close() too leaves nothing", pv.window == nil && pv.page == nil)
    QCHTMLPreview.reveal = true
}

// ── scrolling: follows the end only while it is at the end; the right pill's jump to the latest ────────────────────────────────────────────
// Driven without a screen or a mouse: the real chat window (ordered in, invisible), its real scroll view, and the scroll made
// the way any scroll is (the clip view's bounds), which is what the wheel, the trackpad, the scroller, a key and a selection's
// drag all end up doing.
struct ChatScrollRig {
    static func lines(_ n: Int, _ tag: String) -> String { (1...n).map { "Line \($0) of the \(tag) sample answer, long enough to be a line." }.joined(separator: "\n\n") }
    static func turn(_ i: Int, lines n: Int = 14) -> QuickChatTurn {
        var t = QuickChatTurn(question: "Sample question number \(i)?", answer: lines(n, "#\(i)"), model: "Haiku 5.5")
        t.phase = .done; t.seconds = 1.5
        return t
    }
}
func chatScrollChecks() {
    let m = chat.model
    let sc = m.scroll
    m.newChat(); m.field = ""
    m.turns = (1...4).map { ChatScrollRig.turn($0) }
    chat.open(); spin(0.3)
    spinUntil(10) { sc.scrollView != nil && sc.maxOffset() > 200 }
    spinQuiet(p)
    guard let clip = sc.scrollView?.contentView else { check("scroll: the chat's NSScrollView is found", false); return }
    func user(scrollTo o: CGFloat) {         // as the wheel or a drag makes it: the clip's own bounds move
        clip.scroll(to: NSPoint(x: 0, y: o)); sc.scrollView?.reflectScrolledClipView(clip)
    }
    func settle() { nextTurn("the scroll controller's look"); spin(0.15) }
    func stream(_ s: String) {
        streamed(sc) { m.turns[m.turns.count - 1].answer += s; m.scrollTick += 1 }
        settle()
    }
    check("scroll: the chat's NSScrollView is found and the chat starts at the bottom, following",
          sc.scrollView != nil && sc.isAtBottom && sc.following && sc.atBottom && sc.maxOffset() > 200, "max \(sc.maxOffset()) offset \(sc.offset())")
    // at the bottom, new text follows
    let max0 = sc.maxOffset()
    stream("\n\n" + ChatScrollRig.lines(4, "streamed"))
    check("scroll: at the bottom, new text grows the chat and the view follows", sc.maxOffset() > max0 + 50 && sc.isAtBottom && sc.following && !sc.newBelow, "max \(max0) -> \(sc.maxOffset()), offset \(sc.offset())")
    // after a scroll up (by any means), new text never moves the view
    user(scrollTo: sc.maxOffset() - 300); settle()
    check("scroll: a scroll up stops following (not at the bottom: a click on the right pill would move)", !sc.following && !sc.atBottom && !sc.isAtBottom, "following \(sc.following) atBottom \(sc.atBottom)")
    let held = sc.offset()
    stream("\n\n" + ChatScrollRig.lines(4, "more"))
    check("scroll: after a scroll up, new text does not move the view, and says there is new text below", sc.offset() == held && !sc.following && sc.newBelow && !sc.atBottom, "offset \(held) -> \(sc.offset()) new \(sc.newBelow)")
    // (the mark is already on: more text that makes the chat taller tells the views nothing)
    var again: [Bool] = []
    let marked = sc.$newBelow.dropFirst().sink { again.append($0) }
    stream("\n\n" + ChatScrollRig.lines(2, "and more"))
    marked.cancel()
    check("scroll: …and the mark is not published again for the text after it", sc.newBelow && again.isEmpty, "\(again)")
    // the right pill's click (jumpToLatest): back to the bottom, following again
    sc.jumpToLatest(); settle()
    check("scroll: the jump to the latest returns to the bottom and resumes following (the new-text mark goes)", sc.isAtBottom && sc.following && sc.atBottom && !sc.newBelow, "offset \(sc.offset()) max \(sc.maxOffset())")
    let max1 = sc.maxOffset()
    stream("\n\n" + ChatScrollRig.lines(3, "after-jump"))
    check("scroll: after the jump to the latest, new text follows again", sc.maxOffset() > max1 + 30 && sc.isAtBottom && sc.following, "offset \(sc.offset()) max \(sc.maxOffset())")
    // by hand, down to the bottom: following resumes
    user(scrollTo: sc.maxOffset() - 400); settle()
    check("scroll: scrolled up again, not following", !sc.following && !sc.atBottom)
    user(scrollTo: sc.maxOffset()); settle()
    check("scroll: scrolling to the bottom by hand resumes following", sc.following && sc.atBottom && sc.isAtBottom, "offset \(sc.offset()) max \(sc.maxOffset())")
    let max2 = sc.maxOffset()
    stream("\n\n" + ChatScrollRig.lines(3, "by-hand"))
    check("scroll: after scrolling down by hand, new text follows", sc.maxOffset() > max2 + 30 && sc.isAtBottom)
    // within a few points of the bottom the button is hidden (the bottom), but ANY move up stops following: a trackpad's first
    // 1 to 3 points are a scroll up, and the next text must not pull the view back; a move down into the slack resumes it
    sc.jumpToLatest(); settle()
    user(scrollTo: sc.maxOffset() - 2); settle()
    check("scroll: a 2 pt scroll up stops following (still at the bottom: within the slack)", !sc.following && sc.atBottom, "following \(sc.following) atBottom \(sc.atBottom)")
    let held2 = sc.offset()
    stream("\n\n" + ChatScrollRig.lines(3, "gentle"))
    check("scroll: after a 2 pt scroll up, streaming text does not pull the view back", abs(sc.offset() - held2) < 1 && !sc.following, "offset \(held2) -> \(sc.offset())")
    user(scrollTo: sc.maxOffset() - 1); settle()
    check("scroll: 1 pt above the bottom, reached from below (a move down into the slack), follows again", sc.following && sc.atBottom, "following \(sc.following)")
    sc.jumpToLatest(); settle()
    user(scrollTo: sc.maxOffset() - 1); settle()
    check("scroll: a 1 pt scroll up from the bottom stops following too", !sc.following)
    // the trackpad's elastic bounce: a flick down to the end overshoots (the clip's bounds go past the end) and springs back; each
    // spring-back step is upward but ends at the bottom, so following stays on and the next text shows no "new"
    sc.jumpToLatest(); settle()
    let edge = sc.maxOffset()
    for over in [30, 22, 14, 7, 3, 1, 0] as [CGFloat] {
        clip.setBoundsOrigin(NSPoint(x: 0, y: edge + over)); sc.scrollView?.reflectScrolledClipView(clip)
    }
    settle()
    check("scroll: the overshoot and spring-back at the bottom keep following", sc.following && sc.atBottom && abs(sc.offset() - edge) < 1, "following \(sc.following) offset \(sc.offset()) edge \(edge)")
    stream("\n\n" + ChatScrollRig.lines(3, "after-bounce"))
    check("scroll: and the next text follows, with no \"new\" mark", sc.isAtBottom && sc.following && !sc.newBelow, "following \(sc.following) new \(sc.newBelow)")
    // a bounce that springs back to a place above the bottom is a scroll up (the user pulled up past the end, or scrolled up)
    user(scrollTo: sc.maxOffset() - 25); settle()
    check("scroll: an upward move that ends above the bottom still stops following", !sc.following)
    user(scrollTo: sc.maxOffset() - 40); settle()
    check("scroll: 40 pt above the bottom is not (not following)", !sc.following && !sc.atBottom)
    // sending jumps to the bottom and follows
    m.followTick += 1; settle()
    check("scroll: a message sent (followTick) jumps to the bottom and follows", sc.isAtBottom && sc.following && sc.atBottom, "offset \(sc.offset()) max \(sc.maxOffset())")
    // a jump is one step: final the moment the call returns (no spin, no animation to wait for)
    user(scrollTo: 0); settle()
    check("scroll: at the top the view is not at the bottom and not following", !sc.atBottom && !sc.following)
    sc.jumpToLatest()
    check("scroll: the jump to the latest is final in one step (at the bottom, following)",
          sc.isAtBottom && sc.following && sc.atBottom && !sc.newBelow, "offset \(sc.offset()) max \(sc.maxOffset())")

    // ▲ ▼: the messages of the user's own, found from where the view is
    let ids = m.turns.map(\.id)
    let tops = ids.compactMap { sc.top(ofQuestion: $0) }
    check("prompts: each message of the user's tells where it is, in order", tops.count == 4 && tops == tops.sorted() && tops[0] < tops[1], "\(tops)")
    func target(_ i: Int) -> CGFloat { min(max(0, tops[i] - QCChatScroll.inset), sc.maxOffset()) }
    func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1 }
    sc.jumpToLatest(); settle()
    check("prompts: at the bottom ▼ has nothing to go to and ▲ has", !sc.canNext && sc.canPrevious, "next \(sc.canNext) prev \(sc.canPrevious) offset \(sc.offset()) max \(sc.maxOffset()) targets \((0..<4).map(target))")
    sc.previousPrompt()
    check("prompts: ▲ from the bottom lands on the last message, final in one step", near(sc.offset(), target(3)) && sc.flash == ids[3] && !sc.following, "offset \(sc.offset()) want \(target(3)) flash \(String(describing: sc.flash))")
    check("prompts: ▲ stops following (the view is not at the bottom, new text does not move it)", !sc.following && !sc.isAtBottom)
    sc.previousPrompt()
    check("prompts: ▲ again lands on the one before", near(sc.offset(), target(2)) && sc.flash == ids[2], "offset \(sc.offset()) want \(target(2))")
    sc.previousPrompt(); sc.previousPrompt()
    check("prompts: ▲ reaches the first message (the top), where ▲ is disabled and ▼ is not", near(sc.offset(), target(0)) && !sc.canPrevious && sc.canNext, "offset \(sc.offset()) prev \(sc.canPrevious)")
    sc.previousPrompt()
    check("prompts: ▲ at the first message does nothing", near(sc.offset(), target(0)))
    sc.nextPrompt()
    check("prompts: ▼ from the first lands on the second", near(sc.offset(), target(1)) && sc.flash == ids[1], "offset \(sc.offset()) want \(target(1))")
    // from a place found by hand, not from a stored index: the view is inside the second answer, ▼ goes to the third, ▲ to the second
    user(scrollTo: target(1) + 120); settle()
    sc.nextPrompt()
    check("prompts: from the middle of the second answer ▼ lands on the third", near(sc.offset(), target(2)), "offset \(sc.offset()) want \(target(2))")
    user(scrollTo: target(1) + 120); settle()
    sc.previousPrompt()
    check("prompts: from the middle of the second answer ▲ lands on the second", near(sc.offset(), target(1)), "offset \(sc.offset()) want \(target(1))")
    // by hand to just below a message's top: ▲ goes to that message, not the one before it
    user(scrollTo: target(2) + 30); settle()
    sc.previousPrompt()
    check("prompts: a few points below the third message ▲ lands on it", near(sc.offset(), target(2)), "offset \(sc.offset()) want \(target(2))")
    sc.nextPrompt(); sc.nextPrompt()
    // (the last message's landing is cut to what can be scrolled to, as `target` is; both must hold)
    check("prompts: ▼ to the last message lands on it, where ▼ is disabled", near(sc.offset(), target(3)) && !sc.canNext, "offset \(sc.offset()) want \(target(3)) next \(sc.canNext)")
    check("prompts: ▲ ▼ show with two messages of the user's, and with one only while it starts above or below the view",
          !QCChatScroll.showsPrompts(turns: 0, canPrevious: false, canNext: false, atBottom: true) && !QCChatScroll.showsPrompts(turns: 1, canPrevious: false, canNext: false, atBottom: true)
          && QCChatScroll.showsPrompts(turns: 1, canPrevious: true, canNext: false, atBottom: true) && QCChatScroll.showsPrompts(turns: 1, canPrevious: false, canNext: true, atBottom: true)
          && QCChatScroll.showsPrompts(turns: 1, canPrevious: false, canNext: false, atBottom: false)
          && QCChatScroll.showsPrompts(turns: 2, canPrevious: false, canNext: false, atBottom: true))
    // the landing highlight is a flag for about a second, then off (no fade: the view draws it or not)
    check("prompts: the landed message is lit", sc.flash != nil)
    spin(QCChatScroll.flashFor + 0.3)
    check("prompts: the highlight is removed after about a second", sc.flash == nil)

    // an answer's "go to the start": shown only while its first line is above the view
    check("answer start: the footer's icons are ⤒ copy ↻ speaker (⤒ only when asked for, ↻ on the last answer, the speaker when there is text to read)",
          QCTurnView.footerActions(above: true, last: true) == [.start, .copy, .again, .speak]
          && QCTurnView.footerActions(above: false, last: true) == [.copy, .again, .speak]
          && QCTurnView.footerActions(above: true, last: false) == [.start, .copy, .speak]
          && QCTurnView.footerActions(above: false, last: false) == [.copy, .speak]
          && QCTurnView.footerActions(above: false, last: true, speak: false) == [.copy, .again])
    let answerTops = ids.compactMap { sc.top(ofAnswer: $0) }
    check("answer start: each answer tells where its first line is, below its message", answerTops.count == 4 && zip(answerTops, tops).allSatisfy { $0 > $1 }, "\(answerTops) \(tops)")
    user(scrollTo: 0); settle()
    check("answer start: at the top, no answer's start is above the view (no ⤒ anywhere)", sc.answersAbove.isEmpty, "\(sc.answersAbove)")
    user(scrollTo: answerTops[1] + 100); settle()
    check("answer start: inside the second answer, the first and second answers' starts are above (⤒), the third's is not",
          sc.answersAbove == [ids[0], ids[1]], "\(sc.answersAbove) offset \(sc.offset()) tops \(answerTops)")
    user(scrollTo: answerTops[1] - 60); settle()
    check("answer start: with the second answer's first line in view, its ⤒ is hidden again", sc.answersAbove == [ids[0]], "\(sc.answersAbove)")
    user(scrollTo: answerTops[2] + 150); settle()
    sc.goToStart(ofAnswer: ids[2])
    check("answer start: ⤒ lands on the answer's first line, near the view's top, in one step", near(sc.offset(), answerTops[2] - QCChatScroll.inset) && sc.answersAbove == [ids[0], ids[1]],
          "offset \(sc.offset()) want \(answerTops[2] - QCChatScroll.inset) above \(sc.answersAbove)")
    check("answer start: ⤒ stops following", !sc.following)
    sc.jumpToLatest()
    // a new chat: the window follows again from a clean start
    user(scrollTo: 0); settle()
    m.newChat(); settle()
    m.turns = [ChatScrollRig.turn(9)]
    spin(0.3)
    check("scroll: after a new chat the view follows", sc.following)
    // sending is one of the places the model asks to follow
    do {
        let stub = ProcessInfo.processInfo.environment["QC_STUB_PATH"] ?? ""
        let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("scroll-check")
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("work"), withIntermediateDirectories: true)
        try? "mode=ok\nargs=\(dir.appendingPathComponent("args.txt").path)\n".write(to: dir.appendingPathComponent("stub.conf"), atomically: true, encoding: .utf8)
        let s = QuickChatModel()
        var tg = QuickChatTarget(Profile(id: "scroll-check", name: "Main", folder: dir.appendingPathComponent("folder").path))
        tg.workFolder = dir.appendingPathComponent("work").path
        tg.account = AccountKey(account: "u-scroll"); tg.email = "alex@example.com"
        signedInFolder(dir.appendingPathComponent("folder"), uuid: "u-scroll", email: "alex@example.com")
        s.target = tg
        s.resolveClaude = { $0(stub) }
        s.freshTarget = { _, done in done(tg) }
        let before = s.followTick
        s.field = "hello"; s.send()
        check("scroll: send() asks the window to follow", s.followTick == before + 1 && s.turns.count == 1, "\(before) -> \(s.followTick)")
        let end = Date().addingTimeInterval(8)
        while !(s.turns.last?.phase == .done), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        let again = s.followTick
        s.again()
        check("scroll: ask again asks the window to follow", s.followTick == again + 1)
        s.newChat()
        try? FileManager.default.removeItem(at: dir)
    }
    // Words added to the answer's last line make the chat no taller, and are new text all the same. A real run of the
    // chat shown here, on the stand-in: it adds each piece when this check says so.
    do {
        let stub = ProcessInfo.processInfo.environment["QC_STUB_PATH"] ?? ""
        // the chat's own profile (the panel drops a target its store doesn't know); the stand-in reads stub.conf in the
        // folder above the one it runs in
        guard let tg = m.target else { check("scroll: the chat has a profile", false); return }
        let dir = URL(fileURLWithPath: tg.workFolder).deletingLastPathComponent()
        let conf = dir.appendingPathComponent("stub.conf")
        try? FileManager.default.createDirectory(at: URL(fileURLWithPath: tg.workFolder), withIntermediateDirectories: true)
        try? "mode=drip\n".write(to: conf, atomically: true, encoding: .utf8)
        let marker = { (n: Int) in dir.appendingPathComponent("more\(n)") }
        (1...3).forEach { try? FileManager.default.removeItem(at: marker($0)) }
        let was = (resolve: m.resolveClaude, fresh: m.freshTarget)
        defer {
            m.newChat()
            m.resolveClaude = was.resolve; m.freshTarget = was.fresh
            ([conf] + (1...3).map(marker)).forEach { try? FileManager.default.removeItem(at: $0) }
        }
        m.newChat()
        m.resolveClaude = { $0(stub) }; m.freshTarget = { _, done in done(tg) }
        spin(0.3); spinQuiet(p)
        func next(_ n: Int, _ words: String) {
            FileManager.default.createFile(atPath: marker(n).path, contents: nil)
            spinFor("the stand-in's piece \(n)") { m.turns.last?.answer.hasSuffix(words) == true }
            nextTurn("the scroll controller's look at it"); settle()
        }
        m.field = "hello"; m.send()
        spinFor("the answer's first words") { m.turns.last?.answer.hasSuffix("First words") == true }
        nextTurn("the scroll controller's look at it"); settle(); spinQuiet(p)
        // (the new chat made the scroll view anew: `user` above holds the old one's clip)
        if let sv = sc.scrollView {
            sv.contentView.scroll(to: NSPoint(x: 0, y: sc.maxOffset() - 300)); sv.reflectScrolledClipView(sv.contentView)
        }
        settle()
        check("scroll: (set-up) scrolled up in the chat while an answer streams: no mark yet", !sc.following && !sc.isAtBottom && !sc.newBelow && sc.maxOffset() > 300,
              "following \(sc.following) new \(sc.newBelow) max \(sc.maxOffset())")
        var marks: [Bool] = []
        let watch = sc.$newBelow.dropFirst().sink { marks.append($0) }
        defer { watch.cancel() }
        let tall = sc.maxOffset(), kept = sc.offset()
        next(1, "and more")
        check("scroll: more words on the answer's last line, the chat no taller: \"New text below\" shows, the view stays",
              sc.newBelow && abs(sc.maxOffset() - tall) < 0.5 && abs(sc.offset() - kept) < 0.5 && !sc.following,
              "new \(sc.newBelow) max \(tall) -> \(sc.maxOffset()) offset \(kept) -> \(sc.offset())")
        next(2, "then more")
        check("scroll: …and the next words leave it as it is: it came on once and did not blink", marks == [true], "\(marks)")
        sc.jumpToLatest(); settle(); marks = []
        next(3, "to the end.")
        check("scroll: at the bottom, more words on the last line show no mark", sc.isAtBottom && sc.following && !sc.newBelow && !marks.contains(true), "new \(sc.newBelow) \(marks)")
        spinFor("the answer to end") { m.turns.last?.phase == .done }
    }
    m.newChat(); chat.hide(); spin(0.2)
}
if part("scroll") { chatScrollChecks() }

// ── the edge handles: when they show, where they stand, how they open, and that they keep clear of the edges' own zones ──────────
func chatHandleChecks() {
    func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1 }
    let m = chat.model
    let sc = m.scroll
    m.newChat(); m.field = ""
    m.turns = (1...4).map { ChatScrollRig.turn($0, lines: 30) }       // answers taller than the view
    chat.open(); spin(0.3)
    spinUntil(10) { sc.scrollView != nil && sc.maxOffset() > 200 }
    spinQuiet(p)
    guard let sv = sc.scrollView, let cv = p.contentView else { check("handles: the chat's scroll view is found", false); return }
    let clip = sv.contentView
    let ids = m.turns.map(\.id)
    func user(scrollTo o: CGFloat) { clip.scroll(to: NSPoint(x: 0, y: o)); sv.reflectScrolledClipView(clip) }
    // what the handles show is worked out on the main queue's next turn after the view moves (QCChatScroll.scheduleRefresh),
    // which on a slow machine comes after any fixed wait: wait for that turn, then let it draw
    func settle() { nextTurn("the handles' refresh"); spin(0.15) }
    func win(_ r: CGRect) -> NSRect {      // a SwiftUI global frame (top-left) as a window rect
        let a = cv.convert(NSPoint(x: r.minX, y: cv.isFlipped ? r.minY : cv.bounds.height - r.minY), to: nil)
        let b = cv.convert(NSPoint(x: r.maxX, y: cv.isFlipped ? r.maxY : cv.bounds.height - r.maxY), to: nil)
        return NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
    // which answer the left handle belongs to
    sc.jumpToLatest(); settle()
    check("handles: at the bottom the answer's footer is in view: no left handle", sc.pair == nil, "\(String(describing: sc.pair))")
    check("handles: at the bottom the right handle shows (two messages of the user's)", QCChatScroll.showsPrompts(turns: m.turns.count, canPrevious: sc.canPrevious, canNext: sc.canNext, atBottom: sc.atBottom))
    let a2 = sc.top(ofAnswer: ids[1]) ?? 0, a3 = sc.top(ofAnswer: ids[2]) ?? 0
    user(scrollTo: a2 + 100); settle()
    check("handles: reading the middle of the second answer, the left handle belongs to it", sc.pair == ids[1], "\(String(describing: sc.pair)) offset \(sc.offset()) a2 \(a2) a3 \(a3)")
    check("handles: its first line is above the view (left ▲ goes to its own start)", sc.answersAbove.contains(ids[1]))
    user(scrollTo: a2 - 60); settle()
    check("handles: with the second answer's first line in view the handle is still its (its start is in view: left ▲ goes to the answer before)", sc.pair == ids[1] && !sc.answersAbove.contains(ids[1]), "\(String(describing: sc.pair))")
    // the view's bottom edge just below the second answer's footer: its end and its footer are in view
    user(scrollTo: (sc.bottom(ofFooter: ids[1]) ?? 0) + 2 - clip.bounds.height); settle()
    check("handles: once the answer's own footer is in view the left handle goes", sc.pair != ids[1], "\(String(describing: sc.pair))")
    user(scrollTo: a3 + 3 - clip.bounds.height); settle()
    check("handles: the next answer peeking 3 pt into the bottom edge has no handle yet (and the one before has its footer in view)", sc.pair == nil, "\(String(describing: sc.pair))")
    user(scrollTo: a3 + 40 - clip.bounds.height); settle()
    check("handles: once its first line is really in view (40 pt) the handle is its", sc.pair == ids[2], "\(String(describing: sc.pair))")
    // the left stack's ▲ ▼ over the answers, found from where the view is; the pill's click goes to the end of the answer in view
    user(scrollTo: a2 + 100); settle()
    check("handles: left ▲ in the middle of the second answer goes to that answer's own start (above the view's top)", sc.previousAnswerTarget()?.id == ids[1] && sc.canPreviousAnswer && sc.canNextAnswer,
          "\(String(describing: sc.previousAnswerTarget())) offset \(sc.offset()) a2 \(a2)")
    sc.previousAnswer()
    check("handles: it lands there in one step, lit (the answer, not a bubble), and stops following", near(sc.offset(), min(sc.maxOffset(), a2 - QCChatScroll.inset)) && sc.flashAnswer == ids[1] && sc.flash == nil && !sc.following,
          "offset \(sc.offset()) want \(a2 - QCChatScroll.inset) flash \(String(describing: sc.flashAnswer))")
    sc.previousAnswer()
    check("handles: ▲ again, with that start at the view's top, goes to the answer before", near(sc.offset(), min(sc.maxOffset(), (sc.top(ofAnswer: ids[0]) ?? 0) - QCChatScroll.inset)) && sc.flashAnswer == ids[0], "offset \(sc.offset())")
    sc.nextAnswer()
    check("handles: left ▼ goes to the next answer's start", near(sc.offset(), min(sc.maxOffset(), a2 - QCChatScroll.inset)) && sc.flashAnswer == ids[1], "offset \(sc.offset())")
    user(scrollTo: 0); settle()
    check("handles: at the top left ▲ has nowhere to go", !sc.canPreviousAnswer && sc.canNextAnswer)
    user(scrollTo: a2 + 100); settle()
    check("handles: Copy on the left is for the answer in view, and no message of the user's is on screen in the middle of an answer (no Copy on the right)", sc.pair == ids[1] && sc.promptsShown.isEmpty, "\(sc.promptsShown)")
    sc.goToEnd(ofAnswer: ids[1])
    check("handles: a click on the left pill goes to the end of the answer in view: its footer's end near the view's bottom, not following",
          near(sc.offset(), (sc.bottom(ofFooter: ids[1]) ?? 0) - clip.bounds.height + QCChatScroll.inset) && !sc.following, "offset \(sc.offset()) footer \(String(describing: sc.bottom(ofFooter: ids[1])))")
    user(scrollTo: (sc.top(ofAnswer: ids[3]) ?? 0) + 100); settle()
    sc.goToEnd(ofAnswer: ids[3])
    check("handles: and at the last answer, the chat's end, it follows again", sc.isAtBottom && sc.following, "offset \(sc.offset()) max \(sc.maxOffset())")
    let qTop = sc.top(ofQuestion: ids[1]) ?? 0
    user(scrollTo: qTop - 10); settle()
    check("handles: Copy on the right is for the message of the user's on screen (the topmost)", sc.promptsShown.first == ids[1], "\(sc.promptsShown) qTop \(qTop)")
    sc.jumpToLatest(); settle()
    user(scrollTo: a2 + 100); settle()

    // the frames, in points, in BOTH scroller styles: the user's "Show scroll bars" setting decides (a runner shows legacy,
    // always visible scrollers, which take their width out of the clip view; a trackpad Mac shows overlay ones). The expectation
    // comes from the real scroller: its style and the width it takes out of the clip view.
    let styleAtStart = sv.scrollerStyle
    func setStyle(_ s: NSScroller.Style) {
        sv.scrollerStyle = s
        // SwiftUI lays its content out at the clip view's width on the next window layout (what a runner with legacy scrollers has
        // from the start): a one point resize and back makes it so here
        var f = p.frame; f.size.width += 1; p.setFrame(f, display: true); spin(0.3)
        f.size.width -= 1; p.setFrame(f, display: true)
        spin(0.4); spinQuiet(p); user(scrollTo: (sc.top(ofAnswer: ids[1]) ?? 0) + 100); settle()
    }
    func edgeLayout(_ label: String) {
        let W = sv.convert(sv.bounds, to: nil).width            // the answers area is as wide as the panel
        let style = sv.scrollerStyle
        let track = sv.verticalScroller.map { sv.convert($0.frame, to: nil) } ?? .zero
        let taken = (sv.frame.width - clip.frame.width).rounded()      // what the clip view gave up to the scroller
        guard let ls = sc.frames["left.strip"], let rs = sc.frames["right.strip"] else { check("handles: \(label): both strips report their frames", false, "\(sc.frames.keys.sorted())"); return }
        let sw = QCEdgeLayout.stripWidth, sh = QCEdgeLayout.stripHeight
        check("handles: \(label): the strips are \(Int(sw)) × \(Int(sh)), along the edges", near(ls.width, sw) && near(ls.height, sh) && near(rs.width, sw) && near(rs.height, sh), "\(ls) \(rs)")
        check("handles: \(label): the left strip stands 5 pt in, the right one inward of the scroller's track",
              near(ls.minX, QCEdgeLayout.clear) && near(rs.maxX, W - QCEdgeLayout.scroller(style)), "\(ls.minX) \(rs.maxX) W \(W) style \(style.rawValue) track \(track)")
        check("handles: \(label): the real scroller (\(track.width) pt, takes \(taken) pt out of the clip view) is outside the right strip, and the style is \(style == .legacy ? "legacy" : "overlay")",
              (style == .legacy) == (taken > 0) && track.width <= QCEdgeLayout.scroller(style) + 0.5 && (track.width == 0 || win(rs).maxX <= track.minX + 0.5), "strip \(win(rs)) track \(track) taken \(taken)")
        // the text column as DRAWN (an answer's anchor spans it), against the strips and pills as drawn, in window coordinates
        if let col = sc.textColumn() {
            let lw = win(ls), rw = win(rs)
            let leftPill = lw.minX + QCEdgeLayout.pillWidth, rightPill = rw.maxX - QCEdgeLayout.pillWidth
            check("handles: \(label): the text column (measured) starts at the left gutter and ends where the right strip starts (the scroller and the strip)",
                  near(col.lowerBound, QCEdgeLayout.leftGutter) && near(col.upperBound, W - QCEdgeLayout.scroller(style) - QCEdgeLayout.stripWidth),
                  "column \(col) W \(W) scroller \(QCEdgeLayout.scroller(style)) taken \(taken) padding \(QCEdgeLayout.rightGutter(style, inset: taken)) track \(track) sv \(sv.frame.width) clip \(clip.frame.width) doc \(sv.documentView?.frame.width ?? -1) state \(sc.scrollerStyle.rawValue)/\(sc.scrollerInset) control \(String(describing: sv.verticalScroller?.controlSize.rawValue))")
            check("handles: \(label): the text column (measured) starts 10 pt or more after the left pill and its strip is not over the text", col.lowerBound - leftPill >= 10 && lw.maxX <= col.lowerBound + 0.5,
                  "column \(col) left strip \(lw) pill right edge \(leftPill)")
            check("handles: \(label): the text column (measured) ends 10 pt or more before the right pill and its strip is not over the text", rightPill - col.upperBound >= 10 && rw.minX >= col.upperBound - 0.5,
                  "column \(col) right strip \(rw) pill left edge \(rightPill)")
        } else { check("handles: \(label): the text column is measured", false) }
    }
    for style in [NSScroller.Style.overlay, .legacy] {
        setStyle(style)
        edgeLayout(style == .legacy ? "legacy scrollers" : "overlay scrollers")
    }
    setStyle(styleAtStart)
    // opening: a pass opens nothing, a rest opens it, beside the handle and never under the pointer; leaving closes it after a while
    for (name, state) in [("left", sc.left), ("right", sc.right)] {
        state.strip(true); spin(0.05); state.strip(false)
        spin(0.3)
        check("handles: \(name): a pass of 0.05 s opens nothing", !state.expanded)
        state.strip(true)
        check("handles: \(name): the pointer's arrival opens nothing yet", !state.expanded)
        spin(0.05)
        check("handles: \(name): nothing is open before the rest (0.15 s) is over", !state.expanded)
        spin(0.25)
        check("handles: \(name): it opens after the rest, and the handle is lit", state.expanded && state.lit)
        settle()
        if let strip = sc.frames["\(name).strip"], let box = sc.frames["\(name).box"] {
            let pw = QCEdgeLayout.pillWidth, ph = QCEdgeLayout.pillHeight
            let pill = CGRect(x: name == "left" ? strip.minX : strip.maxX - pw, y: strip.midY - ph / 2, width: pw, height: ph)
            check("handles: \(name): the stack opens beside the handle, inward, 6 pt clear of the pill",
                  name == "left" ? near(box.minX, pill.maxX + 6) : near(box.maxX, pill.minX - 6), "box \(box) pill \(pill)")
            check("handles: \(name): the stack is centred on the handle vertically and never under the pointer's point (the pill's middle)",
                  near(box.midY, strip.midY) && !box.contains(CGPoint(x: pill.midX, y: pill.midY)), "box \(box) strip \(strip)")
        } else { check("handles: \(name): the open stack reports its frame", false, "\(sc.frames.keys.sorted())") }
        state.strip(false)
        spin(0.25)
        check("handles: \(name): the stack stays about half a second after the pointer leaves", state.expanded)
        spin(0.45)
        check("handles: \(name): it closes after that", !state.expanded && !state.lit)
        // the pointer on the stack holds it open
        state.strip(true); spin(0.25)
        state.strip(false); state.box(true); spin(0.7)
        check("handles: \(name): the pointer on the stack keeps it open", state.expanded)
        state.box(false); spin(0.7)
        check("handles: \(name): and it closes after it leaves", !state.expanded)
        // keyboard focus (Full Keyboard Access): opens it at once, keeps it open while focus is inside (moving from the handle to a
        // button of the stack, focus off then on, closes nothing), and closes it half a second after focus has left
        state.focus(true)
        check("handles: \(name): keyboard focus on the handle opens the stack at once", state.expanded)
        spin(0.8)
        check("handles: \(name): and keeps it open while focus is on it", state.expanded)
        state.focus(false); state.focus(true); spin(0.8)
        check("handles: \(name): focus moving to a button of the stack (off, then on) closes nothing", state.expanded)
        state.focus(false); spin(0.3)
        check("handles: \(name): focus gone: still open for a moment", state.expanded)
        spin(0.4)
        check("handles: \(name): and closed after it", !state.expanded)
        // VoiceOver's "Show buttons" action (the pointer elsewhere; a click on the pill is the jump) pins it: no timer closes it under the
        // VoiceOver cursor on ▲ or ▼
        state.activate()
        check("handles: \(name): \"Show buttons\" opens the stack at once", state.expanded)
        spin(4.6)
        check("handles: \(name): and it is still open after 4.6 s (no timer)", state.expanded)
        state.strip(true); state.strip(false); spin(0.8)
        check("handles: \(name): a pointer visit while pinned does not close it", state.expanded)
        state.activate()
        check("handles: \(name): doing it again closes it", !state.expanded)
        // with the pointer on the pill it always pins (nothing is special-cased for a pointer): the action pins, the second closes
        state.strip(true); state.activate()
        check("handles: \(name): with the pointer on the pill \"Show buttons\" pins it too", state.pinned && state.expanded)
        state.strip(false); spin(0.8)
        check("handles: \(name): and it stays open after the pointer leaves", state.expanded)
        state.activate()
        check("handles: \(name): and the second action closes it", !state.expanded)
        state.reset()
    }
    // The focus state machine (a state check: the real path, QCIconButton's onDisappear sending the focus of a Copy that hid, needs
    // SwiftUI's own focus on a drawn button and is not driven here): each button's focus id is its own, so one going leaves
    // another's, and the stack is not held open (and so deaf to the pointer) by a focus that is gone
    user(scrollTo: 0); settle()
    sc.right.focus(true, QCEdgeLayout.copyButton)
    check("handles: state: focus on id 3 (Copy) opens the right stack", sc.right.expanded)
    sc.right.focus(false, QCEdgeLayout.copyButton)
    spin(0.7)
    check("handles: state: and when that focus goes the right stack closes", !sc.right.expanded, "expanded \(sc.right.expanded)")
    sc.right.focus(true, 1); sc.right.focus(true, QCEdgeLayout.copyButton); spin(0.2)
    sc.right.focus(false, QCEdgeLayout.copyButton); spin(0.8)
    check("handles: state: one button's focus going leaves another's: the stack stays open", sc.right.expanded)
    sc.right.focus(false, 1); spin(0.8)
    check("handles: when the last focus goes, it closes", !sc.right.expanded)
    sc.right.reset()
    // the zones at the edges, at every panel size: the strips and the open stacks keep clear of the resize band (under 4 pt deep,
    // 20 pt at a corner), the scroller (its track on the right), and are controls, never a drag surface
    func zones(_ label: String) {
        sc.left.activate(); sc.right.activate(); spin(0.3)
        let size = p.frame.size
        guard let sv = sc.scrollView, let scroller = sv.verticalScroller else { check("handles: \(label): the scroller is found", false); return }
        let track = sv.convert(scroller.frame, to: nil)
        var bad: [String] = []
        for key in ["left.strip", "right.strip", "left.box", "right.box"] {
            guard let f = sc.frames[key] else { bad.append("\(key) has no frame"); continue }
            let r = win(f)
            let band = [NSRect(x: 0, y: 0, width: 4, height: size.height), NSRect(x: size.width - 4, y: 0, width: 4, height: size.height),
                        NSRect(x: 0, y: 0, width: size.width, height: 4), NSRect(x: 0, y: size.height - 4, width: size.width, height: 4),
                        NSRect(x: 0, y: 0, width: 20, height: 20), NSRect(x: size.width - 20, y: 0, width: 20, height: 20),
                        NSRect(x: 0, y: size.height - 20, width: 20, height: 20), NSRect(x: size.width - 20, y: size.height - 20, width: 20, height: 20)]
            if band.contains(where: { $0.intersects(r) }) { bad.append("\(key) \(r) meets the resize band") }
            if track.width > 0, track.intersects(r) { bad.append("\(key) \(r) meets the scroller \(track)") }
            for q in [CGPoint(x: r.midX, y: r.midY), CGPoint(x: r.minX + 0.5, y: r.minY + 0.5), CGPoint(x: r.maxX - 0.5, y: r.maxY - 0.5)] {
                let v = QCDragView.hit(at: q, in: p)
                if v == nil || v === cv.superview { bad.append("\(key) at \(q): the resize zone or outside (\(String(describing: v)))") }
                if QCDragView.surface(at: q, in: p) != nil { bad.append("\(key) at \(q): a drag surface") }
            }
        }
        check("handles: \(label): the strips and the stacks are clear of the resize band, the scroller (\(track.width) pt) and the drag surfaces", bad.isEmpty, "\(bad)")
        if let l = sc.frames["left.box"], let r = sc.frames["right.box"], let ls = sc.frames["left.strip"], let rs = sc.frames["right.strip"] {
            check("handles: \(label): the left and right handles never overlap each other (strips and stacks)",
                  !l.intersects(r) && !ls.intersects(rs) && !l.intersects(rs) && !r.intersects(ls) && l.maxX < r.minX, "\(l) \(r)")
        }
        sc.left.reset(); sc.right.reset()
    }
    for style in [NSScroller.Style.overlay, .legacy] {
        sv.scrollerStyle = style
        for w in [320, 420, 520, 720, 960] as [CGFloat] {
            var f = p.frame; f.size.width = w + 2 * QuickChatRoot.margin; p.setFrame(f, display: true)
            spin(0.4); spinQuiet(p)
            user(scrollTo: (sc.top(ofAnswer: ids[1]) ?? 0) + 100); settle()
            zones("\(Int(w)) pt wide, \(style == .legacy ? "legacy" : "overlay") scrollers")
            // (the text never reaches the right strip, in either style, at any width)
            if let col = sc.textColumn(), let rs = sc.frames["right.strip"] {
                check("handles: \(Int(w)) pt, \(style == .legacy ? "legacy" : "overlay"): the text column ends before the right strip starts", col.upperBound <= win(rs).minX + 0.5, "column \(col) strip \(win(rs))")
            }
        }
    }
    sv.scrollerStyle = styleAtStart
    // hidden with the pointer over a handle (a hidden window gets no mouse-exit): the stacks are closed and the pills plain, and
    // they are still closed when the panel is opened again
    var wide = p.frame; wide.size.width = QuickChatRoot.width + 2 * QuickChatRoot.margin; p.setFrame(wide, display: true); spin(0.3)
    user(scrollTo: (sc.top(ofAnswer: ids[1]) ?? 0) + 100); settle()
    sc.left.strip(true); sc.right.strip(true); spin(0.4)
    check("handles: both stacks are open under the pointer before the panel hides", sc.left.expanded && sc.right.expanded)
    chat.hide(); spin(0.1)
    check("handles: hiding the panel closes both stacks and unlights the pills at once", !sc.left.expanded && !sc.right.expanded && !sc.left.lit && !sc.right.lit)
    spin(0.7)
    check("handles: and nothing opens again by itself", !sc.left.expanded && !sc.right.expanded)
    chat.open(); spin(0.4)
    check("handles: reopened, they are closed", !sc.left.expanded && !sc.right.expanded)
    m.newChat(); chat.hide(); spin(0.2)
}
if part("scroll") { chatHandleChecks() }

// ── the left handle for a SHORT answer whose footer is below the view's bottom edge (the footer counts, not the answer's height) ──
func chatShortAnswerChecks() {
    let m = chat.model
    let sc = m.scroll
    m.newChat(); m.field = ""
    m.turns = (1...4).map { ChatScrollRig.turn($0, lines: 4) }
    chat.open(); spin(0.3)
    spinUntil(10) { sc.scrollView != nil && sc.maxOffset() > 200 }
    spinQuiet(p)
    guard let sv = sc.scrollView else { check("short: the chat's scroll view is found", false); return }
    let clip = sv.contentView
    let ids = m.turns.map(\.id)
    func user(scrollTo o: CGFloat) { clip.scroll(to: NSPoint(x: 0, y: o)); sv.reflectScrolledClipView(clip) }
    func settle() { nextTurn("the handles' refresh"); spin(0.2) }          // (as in the handles' checks above)
    guard let end2 = sc.bottom(ofFooter: ids[1]), let top2 = sc.top(ofAnswer: ids[1]) else { check("short: the footer and answer anchors are found", false); return }
    check("short: the second answer is shorter than the view", end2 - top2 < clip.bounds.height, "\(end2 - top2) vs \(clip.bounds.height)")
    user(scrollTo: end2 - 10 - clip.bounds.height); settle()     // the view's bottom edge 10 pt above the footer's end: half the footer in view
    check("short: the answer is in view but its footer is cut by the bottom edge: it has the left handle", sc.pair == ids[1], "\(String(describing: sc.pair))")
    user(scrollTo: top2 + 60 - clip.bounds.height); settle()                        // the edge inside the answer's text (past the peek)
    check("short: the edge inside the short answer: it has the left handle", sc.pair == ids[1], "\(String(describing: sc.pair))")
    user(scrollTo: end2 + 1 - clip.bounds.height); settle()                         // the whole footer in view
    check("short: the whole footer in view: no left handle for it", sc.pair != ids[1], "\(String(describing: sc.pair))")
    user(scrollTo: top2 - 40 - clip.bounds.height); settle()                        // the answer not yet begun at the edge
    check("short: before the answer has begun at the edge, it has none", sc.pair != ids[1], "\(String(describing: sc.pair))")
    user(scrollTo: top2 + 10 - clip.bounds.height); settle()                        // only its first line's edge peeking in
    check("short: just peeking in at the edge (10 pt), it has none yet", sc.pair != ids[1], "\(String(describing: sc.pair))")
    m.newChat(); chat.hide(); spin(0.2)
}
if part("scroll") { chatShortAnswerChecks() }

// ── the navigation keys: ⌘J, ⇧⌘J, ⌘[ ⌘], ⇧⌘C in view, Page Up, Page Down and End with the field focused ──────────────────────────
func chatKeyChecks() {
    func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1 }
    let m = chat.model
    let sc = m.scroll
    m.newChat(); m.field = ""
    m.turns = (1...4).map { ChatScrollRig.turn($0) }
    chat.open(); spin(0.3)
    spinUntil(10) { sc.scrollView != nil && sc.maxOffset() > 200 }
    spinQuiet(p)
    guard let sv = sc.scrollView else { check("keys: the chat's scroll view is found", false); return }
    let clip = sv.contentView
    let ids = m.turns.map(\.id)
    func user(scrollTo o: CGFloat) { clip.scroll(to: NSPoint(x: 0, y: o)); sv.reflectScrolledClipView(clip) }
    func settle() { nextTurn("the scroll controller's look"); spin(0.15) }
    func key(_ ch: String, _ code: Int, _ flags: NSEvent.ModifierFlags = []) -> Bool {
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: p.windowNumber, context: nil,
                                       characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: UInt16(code)) else { return false }
        return p.performKeyEquivalent(with: e)
    }
    func fn(_ f: Int) -> String { String(UnicodeScalar(UInt16(f))!) }
    let cmd: NSEvent.ModifierFlags = .command
    let answerTops = ids.compactMap { sc.top(ofAnswer: $0) }
    let tops = ids.compactMap { sc.top(ofQuestion: $0) }
    guard answerTops.count == 4, tops.count == 4 else { check("keys: anchors found", false, "\(answerTops) \(tops)"); return }
    func target(_ i: Int) -> CGFloat { min(max(0, tops[i] - QCChatScroll.inset), sc.maxOffset()) }
    // the field has the keyboard and some text, the caret in the middle of it
    m.field = "hello world"; spin(0.2)
    guard let tv = p.firstResponder as? NSTextView else { check("keys: the field has the keyboard", false, "\(String(describing: p.firstResponder))"); return }
    tv.setSelectedRange(NSRange(location: 5, length: 0))
    func fieldUntouched(_ what: String) {
        check("keys: \(what): the field's text and caret are untouched", m.field == "hello world" && tv.string == "hello world" && tv.selectedRange() == NSRange(location: 5, length: 0),
              "\(tv.string) \(tv.selectedRange())")
    }
    // ⌘J
    user(scrollTo: 50); settle()
    check("keys: scrolled up, not following", !sc.following && !sc.atBottom)
    check("keys: ⌘J is taken and jumps to the latest, following again", key("j", kVK_ANSI_J, cmd) && sc.isAtBottom && sc.following && sc.atBottom, "offset \(sc.offset()) max \(sc.maxOffset())")
    fieldUntouched("⌘J")
    // ⌘[ and ⌘]
    // (from the bottom ▲ goes to the nearest message whose landing moves the view: the last message's landing is cut to the
    // bottom, where the view already is, so it is the one before)
    let t1 = sc.previousTarget()
    check("keys: ⌘[ goes to the previous message, final in one step, lit and not following", t1 != nil && key("[", kVK_ANSI_LeftBracket, cmd) && near(sc.offset(), t1!.offset) && sc.flash == t1!.id && !sc.following,
          "offset \(sc.offset()) want \(String(describing: t1))")
    let t2 = sc.previousTarget()
    check("keys: ⌘[ again goes one back, and ⌘] one forward", t2 != nil && key("[", kVK_ANSI_LeftBracket, cmd) && near(sc.offset(), t2!.offset) && key("]", kVK_ANSI_RightBracket, cmd) && near(sc.offset(), t1!.offset),
          "offset \(sc.offset()) \(String(describing: t2)) \(String(describing: t1))")
    _ = target(0)
    user(scrollTo: 0); settle()
    let atTop = sc.offset()
    check("keys: ⌘[ at the first message does nothing (and is taken)", key("[", kVK_ANSI_LeftBracket, cmd) && sc.offset() == atTop)
    sc.jumpToLatest(); settle()
    let atEnd = sc.offset()
    check("keys: ⌘] at the last position does nothing (and is taken)", key("]", kVK_ANSI_RightBracket, cmd) && sc.offset() == atEnd)
    fieldUntouched("⌘[ and ⌘]")
    // ⌥⌘[ and ⌥⌘]: the previous and next answer's start, from where the view is, lit, and not following
    sc.jumpToLatest(); settle()
    let pa = sc.previousAnswerTarget()
    check("keys: ⌥⌘[ goes to the previous answer's start, final in one step, lit and not following", pa != nil && key("[", kVK_ANSI_LeftBracket, [.command, .option]) && near(sc.offset(), pa!.offset) && sc.flashAnswer == pa!.id && !sc.following,
          "offset \(sc.offset()) want \(String(describing: pa))")
    let na = sc.nextAnswerTarget()
    check("keys: ⌥⌘] goes to the next one", na != nil && key("]", kVK_ANSI_RightBracket, [.command, .option]) && near(sc.offset(), na!.offset), "offset \(sc.offset()) want \(String(describing: na))")
    fieldUntouched("⌥⌘[ and ⌥⌘]")
    // by key code, on any layout: the Ukrainian layout has х on the [ key and ї on the ] key (ї and ґ keep typing: no ⌘, no key
    // equivalent; shortcutLetter is untouched, so the Edit keys and the existing Ukrainian check stand)
    sc.jumpToLatest(); settle()
    let uk1 = sc.previousTarget()
    check("keys: ⌘ with the Ukrainian х (the [ key) is ⌘[ : previous message", uk1 != nil && key("х", kVK_ANSI_LeftBracket, cmd) && near(sc.offset(), uk1!.offset), "offset \(sc.offset()) \(String(describing: uk1))")
    let uk2 = sc.nextTarget()
    check("keys: ⌘ with the Ukrainian ї (the ] key) is ⌘] : next message", uk2 != nil && key("ї", kVK_ANSI_RightBracket, cmd) && near(sc.offset(), uk2!.offset), "offset \(sc.offset()) \(String(describing: uk2))")
    let offUk = sc.offset()
    check("keys: ї typed alone (no ⌘) is not a key equivalent, and ⇧⌘ with it is not ⌘]", !key("ї", kVK_ANSI_RightBracket, []) && !key("Ї", kVK_ANSI_RightBracket, [.command, .shift]) && sc.offset() == offUk)
    check("keys: the Ukrainian letters on those keys still name themselves for the Edit keys (shortcutLetter untouched)",
          { let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: p.windowNumber, context: nil, characters: "ї", charactersIgnoringModifiers: "ї", isARepeat: false, keyCode: UInt16(kVK_ANSI_RightBracket))
              return e.flatMap(QuickChatPanel.shortcutLetter) == "ї" }())
    sc.jumpToLatest(); settle()
    // ⇧⌘J: the start of the answer at the view's bottom edge (the last, at the bottom)
    check("keys: ⇧⌘J at the bottom goes to the start of the last answer (cut to what can be scrolled to)", key("J", kVK_ANSI_J, [.command, .shift]) && near(sc.offset(), min(sc.maxOffset(), answerTops[3] - QCChatScroll.inset)),
          "offset \(sc.offset()) want \(answerTops[3] - QCChatScroll.inset)")
    user(scrollTo: answerTops[1] + 200); settle()
    let edge = sc.answerAtBottomEdge()
    check("keys: the answer at the view's bottom edge is the one being read", edge == ids[1] || edge == ids[2], "\(String(describing: edge)) offset \(sc.offset())")
    _ = key("J", kVK_ANSI_J, [.command, .shift])
    check("keys: ⇧⌘J goes to the start of that answer", edge.flatMap { e in ids.firstIndex(of: e) }.map { near(sc.offset(), min(sc.maxOffset(), answerTops[$0] - QCChatScroll.inset)) } == true, "offset \(sc.offset())")
    fieldUntouched("⇧⌘J")
    // ⇧⌘C: the answer in view once scrolled up, else the last one
    let pbName = NSPasteboard.Name("cl-quick-nav-check-\(ProcessInfo.processInfo.processIdentifier)")
    let pb = NSPasteboard(name: pbName)
    let realPasteboard = m.pasteboard
    m.pasteboard = pb
    defer { pb.releaseGlobally(); m.pasteboard = realPasteboard }
    user(scrollTo: answerTops[1] + 150); settle()
    let inView = sc.answerAtBottomEdge().flatMap { id in m.turns.first { $0.id == id } }
    pb.clearContents()
    check("keys: ⇧⌘C is taken and copies the answer in view once scrolled up, with the footer's ✓", key("C", kVK_ANSI_C, [.command, .shift]) && inView != nil
          && pb.string(forType: .string) == inView?.answer.trimmingCharacters(in: .whitespacesAndNewlines) && m.copied == inView?.id, "\(String(describing: pb.string(forType: .string)?.prefix(40)))")
    sc.jumpToLatest(); settle()
    pb.clearContents()
    check("keys: ⇧⌘C at the bottom copies the last answer, as before", key("C", kVK_ANSI_C, [.command, .shift]) && pb.string(forType: .string) == m.turns[3].answer.trimmingCharacters(in: .whitespacesAndNewlines))
    // the next answer's first line peeking 3 pt into the view's bottom edge is not "the answer in view": the one being read is
    user(scrollTo: answerTops[2] + 3 - clip.bounds.height); settle()
    check("keys: a next answer peeking 3 pt in is not the answer in view (the one covering the view's middle is)", sc.answerAtBottomEdge() == ids[1] && sc.pair != ids[2],
          "\(String(describing: sc.answerAtBottomEdge())) pair \(String(describing: sc.pair)) ids \(ids)")
    pb.clearContents()
    check("keys: ⇧⌘C with the next answer peeking copies the one being read", key("C", kVK_ANSI_C, [.command, .shift]) && pb.string(forType: .string) == m.turns[1].answer.trimmingCharacters(in: .whitespacesAndNewlines))
    _ = key("J", kVK_ANSI_J, [.command, .shift])
    check("keys: ⇧⌘J with the next answer peeking goes to the start of the one being read", near(sc.offset(), min(sc.maxOffset(), answerTops[1] - QCChatScroll.inset)), "offset \(sc.offset()) want \(answerTops[1] - QCChatScroll.inset)")
    sc.jumpToLatest(); settle()
    // ⇧fn↑ and ⇧fn↓ (⇧Page Up, ⇧Page Down) scroll the answers a page; fn↑ fn↓ fn→ fn← step thinking and the model; with the field focused
    sc.jumpToLatest(); settle()
    let h = clip.bounds.height
    // (through the REAL event path: NSWindow.sendEvent, where the panel reads these keys before the field sees them; the bare keys
    // are no key equivalents that AppKit offers performKeyEquivalent)
    func send(_ ch: String, _ code: Int, _ flags: NSEvent.ModifierFlags = [.function]) {
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: p.windowNumber, context: nil,
                                       characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: UInt16(code)) else { return }
        p.sendEvent(e)
    }
    var steps: [(Bool, Int)] = []
    let oldStep = p.onStep
    p.onStep = { steps.append(($0, $1)) }
    func stepped(_ want: [(Bool, Int)]) -> Bool { steps.count == want.count && zip(steps, want).allSatisfy { $0 == $1 } }
    let fnFlags: NSEvent.ModifierFlags = [.function, .numericPad]
    // a Mac laptop's fn arrows are the Page Up, Page Down, End and Home key codes with the function flag (an arrow's numeric-pad flag
    // comes with it); the dedicated keys have neither flag. Both are the same key.
    for (label, flags) in [("fn", fnFlags), ("dedicated", [])] as [(String, NSEvent.ModifierFlags)] {
        sc.jumpToLatest(); settle(); steps = []
        let off = sc.offset()
        send(fn(NSPageUpFunctionKey), kVK_PageUp, flags); send(fn(NSPageDownFunctionKey), kVK_PageDown, flags)
        send(fn(NSEndFunctionKey), kVK_End, flags); send(fn(NSHomeFunctionKey), kVK_Home, flags)
        check("keys: \(label)↑, \(label)↓, \(label)→ and \(label)← step thinking up, down and the model up, down, and nothing else",
              stepped([(false, 1), (false, -1), (true, 1), (true, -1)]), "\(steps)")
        check("keys: \(label) arrows do not scroll the answers or touch the field, and following goes on", sc.offset() == off && sc.following, "\(off) -> \(sc.offset())")
        fieldUntouched("\(label) arrows")
        // with the answers scrolled up: still no scroll, and following is not touched (they were not following)
        user(scrollTo: 50); settle(); steps = []
        let upOff = sc.offset(), wasFollowing = sc.following
        send(fn(NSPageUpFunctionKey), kVK_PageUp, flags); send(fn(NSEndFunctionKey), kVK_End, flags)
        check("keys: \(label)↑ and \(label)→ with the answers scrolled up do not scroll them (End is no jump to the bottom any more)", sc.offset() == upOff && sc.following == wasFollowing && stepped([(false, 1), (true, 1)]), "\(upOff) -> \(sc.offset()) \(steps)")
    }
    // ⇧fn↑ ⇧fn↓: the answers a page up, down (stop following; the bottom resumes it), the same without the function flags
    sc.jumpToLatest(); settle(); steps = []
    let shiftFn: NSEvent.ModifierFlags = [.shift, .function, .numericPad]
    check("keys: ⇧fn↑ (sent through the window, the field focused) scrolls the answers by about a page and stops following, stepping nothing",
          { send(fn(NSPageUpFunctionKey), kVK_PageUp, shiftFn); return near(sc.maxOffset() - sc.offset(), h - 40) && !sc.following && steps.isEmpty }(), "\(sc.maxOffset() - sc.offset()) vs \(h - 40) \(steps)")
    fieldUntouched("⇧fn↑")
    let up1 = sc.offset()
    send(fn(NSPageUpFunctionKey), kVK_PageUp, [.shift])
    check("keys: ⇧Page Up (the dedicated key, no function flags) goes another page up", near(up1 - sc.offset(), h - 40) || sc.offset() == 0, "\(up1) -> \(sc.offset())")
    send(fn(NSPageDownFunctionKey), kVK_PageDown, shiftFn)
    check("keys: ⇧fn↓ goes a page down, still not following", near(sc.offset(), up1) && !sc.following && steps.isEmpty, "\(sc.offset()) vs \(up1) \(steps)")
    fieldUntouched("⇧fn↓")
    user(scrollTo: sc.maxOffset() - (h - 40) + 15); settle()
    send(fn(NSPageDownFunctionKey), kVK_PageDown, [.shift])
    check("keys: ⇧Page Down that reaches the bottom resumes following", sc.isAtBottom && sc.following, "offset \(sc.offset()) max \(sc.maxOffset())")
    // ⇧End and ⇧Home are not ours: they step nothing and scroll nothing (they reach the field)
    steps = []
    let offShift = sc.offset()
    send(fn(NSEndFunctionKey), kVK_End, shiftFn); send(fn(NSHomeFunctionKey), kVK_Home, shiftFn)
    check("keys: ⇧fn→ and ⇧fn← (⇧End, ⇧Home) are not the chat's", steps.isEmpty && sc.offset() == offShift, "\(steps) \(offShift) -> \(sc.offset())")
    tv.setSelectedRange(NSRange(location: 5, length: 0))          // ⇧Home and ⇧End were the field's: its selection moved
    // an input method composing in the field (marked text) keeps these keys: nothing scrolls or steps
    sc.jumpToLatest(); settle(); steps = []
    // (a real input method swallows the key it is composing with; here nothing does, so a key that falls through reaches the
    // field, and the field's own handling of it (a page-up that moves the selection) ends the composition. Each key is therefore
    // sent with the composition freshly marked, and the app is asked about the field's state at that moment.)
    func compose() { tv.setMarkedText("ab", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    compose()
    let composing = sc.offset()
    var markedAtKey: [Bool] = []
    for (ch, code, flags) in [(fn(NSPageUpFunctionKey), kVK_PageUp, shiftFn), (fn(NSPageUpFunctionKey), kVK_PageUp, fnFlags), (fn(NSEndFunctionKey), kVK_End, fnFlags)] {
        compose(); markedAtKey.append(tv.hasMarkedText())
        send(ch, code, flags)
    }
    compose()
    check("keys: ⇧fn↑, fn↑ and fn→ while the field has marked text are the input method's: nothing scrolls or steps", markedAtKey == [true, true, true] && tv.hasMarkedText() && sc.offset() == composing && sc.following && steps.isEmpty,
          "offset \(composing) -> \(sc.offset()) \(steps) marked before each key \(markedAtKey), after \(tv.hasMarkedText()) first responder \(String(describing: p.firstResponder.map { type(of: $0) }))")
    tv.unmarkText(); tv.setSelectedRange(NSRange(location: 5, length: 0)); m.field = "hello world"; spin(0.1)
    tv.setSelectedRange(NSRange(location: 5, length: 0))
    // plain arrows stay the field's: they reach it (the caret moves) and the answers do not scroll
    send(fn(NSLeftArrowFunctionKey), kVK_LeftArrow)
    check("keys: ← reaches the field (the caret moves) and the answers do not scroll", tv.selectedRange().location == 4 && sc.offset() == composing, "\(tv.selectedRange()) \(sc.offset())")
    send(fn(NSRightArrowFunctionKey), kVK_RightArrow)
    check("keys: → reaches the field too", tv.selectedRange().location == 5)
    check("keys: plain arrows, fn-arrows, Home and Delete are not taken by the key equivalents and step nothing", !key(fn(NSLeftArrowFunctionKey), kVK_LeftArrow, [.function]) && !key(fn(NSUpArrowFunctionKey), kVK_UpArrow, [.function])
          && !key(fn(NSHomeFunctionKey), kVK_Home, [.function]) && !key(fn(NSDownArrowFunctionKey), kVK_DownArrow, [.function]) && steps.isEmpty, "\(steps)")
    // exact modifiers
    let off0 = sc.offset()
    let loose = [key("j", kVK_ANSI_J, [.command, .option]), key("j", kVK_ANSI_J, [.command, .control]), key("j", kVK_ANSI_J, []),
                 key("[", kVK_ANSI_LeftBracket, [.command, .shift]), key("]", kVK_ANSI_RightBracket, [.command, .control])]
    check("keys: other modifier mixes are not taken and move nothing", loose.allSatisfy { !$0 } && sc.offset() == off0, "\(loose)")
    sc.jumpToLatest(); settle()
    let atEndNow = sc.offset()
    steps = []
    // every other modifier combination of the four keys is not the chat's: nothing steps, nothing scrolls (they go on past
    // the panel; the field would beep at most of them, so a silent stand-in has the keyboard meanwhile)
    let pastMixes = SilentKeySink.around(p) {
        for f in [NSEvent.ModifierFlags.command, .option, .control, [.shift, .option], [.shift, .control], [.shift, .command], [.command, .option], [.command, .option, .shift]] {
            for (k, c) in [(NSPageUpFunctionKey, kVK_PageUp), (NSPageDownFunctionKey, kVK_PageDown), (NSEndFunctionKey, kVK_End), (NSHomeFunctionKey, kVK_Home)] {
                send(fn(k), c, f.union(fnFlags)); send(fn(k), c, f)
            }
        }
    }
    check("keys: Page Up, Page Down, End and Home with ⌘, ⌥, ⌃, ⇧⌥, ⇧⌃, ⇧⌘, ⌥⌘ or ⌥⌘⇧ are not the chat's", sc.offset() == atEndNow && sc.following && steps.isEmpty, "offset \(atEndNow) -> \(sc.offset()) \(steps)")
    check("keys: all 64 of them went on past the panel (to the silent stand-in), and the field has the keyboard back", pastMixes == 64 && p.firstResponder === tv, "\(String(describing: pastMixes))")
    tv.setSelectedRange(NSRange(location: 5, length: 0)); m.field = "hello world"; spin(0.1)
    tv.setSelectedRange(NSRange(location: 5, length: 0))
    // the ⌥⌘ arrows are gone: not taken as key equivalents, nothing steps, whether sent as key equivalents or through the window
    check("keys: ⌥⌘ arrows are not taken by the panel and step nothing", !key(fn(NSUpArrowFunctionKey), kVK_UpArrow, [.command, .option, .function]) && !key(fn(NSRightArrowFunctionKey), kVK_RightArrow, [.command, .option, .function])
          && !key(fn(NSDownArrowFunctionKey), kVK_DownArrow, [.command, .option]) && !key(fn(NSLeftArrowFunctionKey), kVK_LeftArrow, [.command, .option]) && steps.isEmpty, "\(steps)")
    // (past the panel they would reach the field, which beeps at them: a silent stand-in has the keyboard meanwhile)
    let pastArrows = SilentKeySink.around(p) {
        for (k, c) in [(NSUpArrowFunctionKey, kVK_UpArrow), (NSDownArrowFunctionKey, kVK_DownArrow), (NSLeftArrowFunctionKey, kVK_LeftArrow), (NSRightArrowFunctionKey, kVK_RightArrow)] {
            send(fn(k), c, [.command, .option, .function, .numericPad])
        }
    }
    check("keys: ⌥⌘ arrows sent through the window step nothing and scroll nothing", steps.isEmpty && sc.offset() == atEndNow, "\(steps)")
    check("keys: the four went on past the panel (to the silent stand-in)", pastArrows == 4, "\(String(describing: pastArrows))")
    tv.setSelectedRange(NSRange(location: 5, length: 0)); m.field = "hello world"; spin(0.1)
    tv.setSelectedRange(NSRange(location: 5, length: 0))
    // the panel not the key window: an fn arrow typed elsewhere is not the chat's (below, with the panel hidden)
    p.onStep = oldStep
    // a pure check of the key table
    check("keys: chatKey names exactly the six keys",
          QuickChatPanel.chatKey(keyCode: kVK_PageUp, flags: []) == .step(model: false, by: 1) && QuickChatPanel.chatKey(keyCode: kVK_PageDown, flags: fnFlags) == .step(model: false, by: -1)
          && QuickChatPanel.chatKey(keyCode: kVK_End, flags: fnFlags) == .step(model: true, by: 1) && QuickChatPanel.chatKey(keyCode: kVK_Home, flags: []) == .step(model: true, by: -1)
          && QuickChatPanel.chatKey(keyCode: kVK_PageUp, flags: .shift) == .scroll(.pageUp) && QuickChatPanel.chatKey(keyCode: kVK_PageDown, flags: [.shift, .function]) == .scroll(.pageDown)
          && QuickChatPanel.chatKey(keyCode: kVK_End, flags: .shift) == nil && QuickChatPanel.chatKey(keyCode: kVK_Home, flags: .shift) == nil
          && QuickChatPanel.chatKey(keyCode: kVK_PageUp, flags: .command) == nil && QuickChatPanel.chatKey(keyCode: kVK_UpArrow, flags: .function) == nil)
    tv.setSelectedRange(NSRange(location: 0, length: 5))
    check("keys: ⌘A, ⌘C and ⌘Z still go to the field (taken as Edit keys, the answers not scrolled)", key("a", kVK_ANSI_A, cmd) && sc.offset() == off0)
    tv.setSelectedRange(NSRange(location: 5, length: 0))
    check("keys: the tooltips end with their key",
          QCNavHelp.latest.hasSuffix(" ⌘J") && QCNavHelp.start.hasSuffix(" ⇧⌘J") && QCNavHelp.previous.hasSuffix(" ⌘[") && QCNavHelp.next.hasSuffix(" ⌘]"))
    let pages = QCKeysView.pages(opener: "⌃⇧Space")
    check("keys: the keys list has three pages, none as tall as the 12 rows it had", pages.map(\.page) == QCKeysPage.allCases && pages.map { $0.rows.count }.max()! < 12, "\(pages.map { $0.rows.count })")
    // the panel not the key window (hidden: a ⌘[ typed in Settings or another app is not the chat's): nothing is taken, nothing moves
    sc.jumpToLatest(); settle()
    let keyOff = sc.offset()
    chat.hide(); spin(0.3)
    let notKey = [key("j", kVK_ANSI_J, cmd), key("J", kVK_ANSI_J, [.command, .shift]), key("[", kVK_ANSI_LeftBracket, cmd), key("]", kVK_ANSI_RightBracket, cmd),
                  key("х", kVK_ANSI_LeftBracket, cmd)]
    check("keys: with the panel not the key window ⌘J, ⇧⌘J, ⌘[ and ⌘] are not taken and move nothing", !p.isKeyWindow && notKey.allSatisfy { !$0 } && sc.offset() == keyOff, "\(notKey) \(sc.offset()) vs \(keyOff)")
    var hiddenSteps: [(Bool, Int)] = []
    p.onStep = { hiddenSteps.append(($0, $1)) }
    send(fn(NSPageUpFunctionKey), kVK_PageUp, fnFlags); send(fn(NSEndFunctionKey), kVK_End, fnFlags); send(fn(NSPageUpFunctionKey), kVK_PageUp, shiftFn)
    p.onStep = oldStep
    check("keys: with the panel not the key window fn↑, fn→ and ⇧fn↑ step and scroll nothing", hiddenSteps.isEmpty && sc.offset() == keyOff, "\(hiddenSteps) \(sc.offset()) vs \(keyOff)")
    chat.open(); spin(0.4)
    check("keys: and with the panel key again they work", key("[", kVK_ANSI_LeftBracket, cmd) && sc.offset() != keyOff)
    // with no chat (the bar) the navigation keys are not taken
    m.newChat(); spin(0.3)
    check("keys: in the bar (no chat) ⌘J, ⌘[, ⌘], ⇧Page Up and ⇧Page Down are not taken", !key("j", kVK_ANSI_J, cmd) && !key("[", kVK_ANSI_LeftBracket, cmd) && !key("]", kVK_ANSI_RightBracket, cmd)
          && !p.onNavigate(.pageUp) && !p.onNavigate(.pageDown))
    chat.hide(); spin(0.2)
}
if part("scroll") { chatKeyChecks() }

// ── one message of the user's: ▲ shows while it starts above the view, even as the only one ──────────────────────────────────────────
func onePromptChecks() {
    let m = chat.model
    let sc = m.scroll
    m.newChat(); m.field = ""
    m.turns = [ChatScrollRig.turn(1, lines: 90)]
    chat.open(); spin(0.3)
    spinUntil(10) { sc.scrollView != nil && sc.maxOffset() > 200 }
    spinQuiet(p)
    guard sc.scrollView != nil else { check("one message: the chat's scroll view is found", false); return }
    sc.jumpToLatest(); spin(0.15)
    check("one message: a long answer read to the bottom: the message starts above the view, so ▲ is enabled and ▼ is not",
          sc.previousTarget() != nil && sc.canPrevious && !sc.canNext, "prev \(String(describing: sc.previousTarget())) \(sc.canPrevious) \(sc.canNext)")
    check("one message: and the right handle shows (▲ ▼) though it is at the bottom and the only message",
          QCChatScroll.showsPrompts(turns: m.turns.count, canPrevious: sc.canPrevious, canNext: sc.canNext, atBottom: sc.atBottom) && sc.atBottom)
    let before = sc.offset()
    sc.previousPrompt()
    check("one message: ▲ brings the message into view (the view moves up to it)", sc.offset() < before - 1 && !sc.canPrevious && !sc.following, "\(before) -> \(sc.offset())")
    check("one message: after ▲ (nothing above or below, not at the bottom) the stack keeps ▲ ▼ instead of shrinking to ↓",
          !sc.atBottom && QCChatScroll.showsPrompts(turns: m.turns.count, canPrevious: sc.canPrevious, canNext: sc.canNext, atBottom: sc.atBottom))
    check("one message: ⌘[ at the bottom does the same", { sc.jumpToLatest(); spin(0.15)
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: p.windowNumber, context: nil,
                                 characters: "[", charactersIgnoringModifiers: "[", isARepeat: false, keyCode: UInt16(kVK_ANSI_LeftBracket))
        return e.map { p.performKeyEquivalent(with: $0) } == true && sc.offset() < before - 1 }(), "offset \(sc.offset()) from \(before)")
    // a short exchange fully in view: nothing to go to, no right handle
    m.newChat(); m.field = ""
    m.turns = [ChatScrollRig.turn(1, lines: 2)]
    chat.open(); spin(0.3)
    spinUntil(10) { sc.scrollView != nil }
    spinQuiet(p)
    sc.jumpToLatest(); spin(0.15)
    check("one message: a short exchange fully in view has no ▲ or ▼ and no right handle",
          !sc.canPrevious && !sc.canNext && sc.atBottom && !QCChatScroll.showsPrompts(turns: m.turns.count, canPrevious: sc.canPrevious, canNext: sc.canNext, atBottom: sc.atBottom),
          "\(sc.canPrevious) \(sc.canNext) \(sc.atBottom)")
    chat.hide(); spin(0.2)
}
if part("scroll") { onePromptChecks() }

// ── the scrolling defaults: resizing, hiding and reopening, the "new text below" mark, the streaming answer's handle ─────────────────
func chatBehaviourChecks() {
    func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1.5 }
    let m = chat.model
    let sc = m.scroll
    m.newChat(); m.field = ""
    m.turns = (1...4).map { ChatScrollRig.turn($0, lines: 30) }
    chat.open(); spin(0.3)
    spinUntil(10) { sc.scrollView != nil && sc.maxOffset() > 200 }
    spinQuiet(p)
    guard let sv = sc.scrollView else { check("behaviour: the chat's scroll view is found", false); return }
    let clip = sv.contentView
    func user(scrollTo o: CGFloat) { clip.scroll(to: NSPoint(x: 0, y: o)); sv.reflectScrolledClipView(clip) }
    func settle() { nextTurn("the scroll controller's look"); spin(0.2) }
    func resize(width: CGFloat? = nil, height: CGFloat? = nil) {
        var f = p.frame
        if let width { f.size.width = width + 2 * QuickChatRoot.margin }
        if let height { f.origin.y += f.size.height - height; f.size.height = height }
        p.setFrame(f, display: true); spin(0.3); spinQuiet(p)
    }
    let h0 = p.frame.height
    // 1. a resize at the bottom stays at the bottom and keeps following
    sc.jumpToLatest(); settle()
    resize(height: h0 + 120)
    check("behaviour: taller at the bottom: still at the bottom, following", sc.isAtBottom && sc.following, "offset \(sc.offset()) max \(sc.maxOffset())")
    resize(width: 720)
    check("behaviour: wider at the bottom: still at the bottom, following", sc.isAtBottom && sc.following, "offset \(sc.offset()) max \(sc.maxOffset())")
    resize(width: 420, height: h0)
    check("behaviour: smaller at the bottom: still at the bottom, following", sc.isAtBottom && sc.following, "offset \(sc.offset()) max \(sc.maxOffset())")
    let max0 = sc.maxOffset()
    streamed(sc) { m.turns[3].answer += "\n\n" + ChatScrollRig.lines(3, "after-resize"); m.scrollTick += 1 }; settle()
    check("behaviour: after a resize new text still follows", sc.maxOffset() > max0 && sc.isAtBottom)
    // 1b. a resize mid-chat keeps the text being read where it is (the same offset from the top)
    user(scrollTo: 700); settle()
    let held = sc.offset()
    resize(height: h0 + 100)
    check("behaviour: taller mid-chat: the view's top text stays, not following", near(sc.offset(), held) && !sc.following, "offset \(held) -> \(sc.offset())")
    resize(width: 560)
    check("behaviour: wider mid-chat: not following, not pulled to the end", !sc.following && !sc.isAtBottom, "offset \(sc.offset()) max \(sc.maxOffset())")
    // text that rewraps (the window narrower: the same words on more lines) grows the text, but nothing arrived below
    let hBefore = sc.maxOffset()
    resize(width: 320)
    check("behaviour: narrower mid-chat the text rewraps taller, and that is not \"new text below\"", sc.maxOffset() > hBefore + 20 && !sc.newBelow, "max \(hBefore) -> \(sc.maxOffset()) new \(sc.newBelow)")
    resize(width: 720)
    check("behaviour: wider again the text rewraps shorter: still no mark", !sc.newBelow)
    resize(width: QuickChatRoot.width, height: h0)
    // a window that grows by as much as the text left below the view ends with the view at the bottom, and follows again
    sc.jumpToLatest(); settle()
    user(scrollTo: sc.maxOffset() - 60); settle()
    check("behaviour: 60 pt above the bottom: not following", !sc.following && !sc.isAtBottom)
    resize(height: h0 + 140)
    check("behaviour: the window grew past the 60 pt left below: the view is at the bottom and follows again", sc.isAtBottom && sc.following, "offset \(sc.offset()) max \(sc.maxOffset()) following \(sc.following)")
    resize(height: h0)
    sc.jumpToLatest(); settle()
    // 2. hiding and reopening restores the position and the following state
    user(scrollTo: 700); settle()
    let before = sc.offset()
    chat.hide(); spin(0.3); chat.open(); spin(0.4); spinQuiet(p)
    check("behaviour: hidden and reopened scrolled up: the same place, not following", near(sc.offset(), before) && !sc.following, "offset \(before) -> \(sc.offset())")
    sc.jumpToLatest(); settle()
    chat.hide(); spin(0.3); chat.open(); spin(0.4); spinQuiet(p)
    check("behaviour: hidden and reopened at the bottom: still at the bottom, following", sc.isAtBottom && sc.following, "offset \(sc.offset()) max \(sc.maxOffset())")
    // 3. the "new" mark: text arrives below, the answer finishes, the mark stays until the bottom is reached
    m.turns[3].phase = .streaming
    user(scrollTo: 600); settle()
    check("behaviour: scrolled up in a streaming chat: no mark yet", !sc.newBelow && !sc.following)
    streamed(sc) { m.turns[3].answer += "\n\n" + ChatScrollRig.lines(2, "streaming"); m.scrollTick += 1 }; settle()
    check("behaviour: text arrives below: the mark shows", sc.newBelow)
    m.turns[3].phase = .done; m.turns[3].seconds = 2; m.scrollTick += 1; settle()
    check("behaviour: the answer finishes: the mark stays", sc.newBelow && !sc.atBottom)
    user(scrollTo: sc.maxOffset()); settle()
    check("behaviour: reaching the bottom clears the mark", !sc.newBelow && sc.atBottom && sc.following)
    // 4. the floating pair for a streaming answer: copy takes the text so far, ⤒ works
    m.turns[3].phase = .streaming
    streamed(sc) { m.turns[3].answer += "\n\n" + ChatScrollRig.lines(30, "long-stream"); m.scrollTick += 1 }; settle()
    sc.jumpToLatest(); settle()
    check("behaviour: following a streaming answer at the bottom: no left handle (its end is in view)", sc.pair == nil, "\(String(describing: sc.pair))")
    let streamTop = sc.top(ofAnswer: m.turns[3].id) ?? 0
    user(scrollTo: streamTop + 300); settle()
    check("behaviour: scrolled up inside the streaming answer: the left handle belongs to it", sc.pair == m.turns[3].id, "\(String(describing: sc.pair))")
    let pb = NSPasteboard(name: NSPasteboard.Name("cl-quick-behaviour-check-\(ProcessInfo.processInfo.processIdentifier)"))
    let realPasteboard = m.pasteboard
    m.pasteboard = pb
    defer { pb.releaseGlobally(); m.pasteboard = realPasteboard }
    pb.clearContents()
    let soFar = m.turns[3].answer.trimmingCharacters(in: .whitespacesAndNewlines)
    check("behaviour: the floating copy takes the text so far and says ✓ like the footer's", m.copyAnswer(of: m.turns[3]) && pb.string(forType: .string) == soFar && m.copied == m.turns[3].id)
    check("behaviour: the copied answer is lit (the same flash as a landing)", sc.flashAnswer == m.turns[3].id)
    let mine = m.turns[3].question.trimmingCharacters(in: .whitespacesAndNewlines)
    // the message is on screen first: Copy on the right is only there then (the topmost message in view)
    user(scrollTo: max(0, (sc.top(ofQuestion: m.turns[3].id) ?? 0) - 10)); settle()
    check("behaviour: with the message scrolled into view it is the one Copy on the right acts on", sc.promptsShown.first == m.turns[3].id, "\(sc.promptsShown)")
    check("behaviour: Copy on the right takes the user's own message, ticks, and lights its bubble",
          m.copyQuestion(of: m.turns[3]) && pb.string(forType: .string) == mine && m.copiedQuestion == m.turns[3].id && sc.flash == m.turns[3].id, "\(String(describing: pb.string(forType: .string)))")
    spin(max(QuickChatModel.copiedFor, QCChatScroll.flashFor) + 0.3)
    check("behaviour: the tick and both lights go by themselves", m.copiedQuestion == nil && sc.flash == nil && sc.flashAnswer == nil)
    sc.goToStart(ofAnswer: m.turns[3].id)
    check("behaviour: goToStart (the footer's ⤒, ⇧⌘J) works on the streaming answer", near(sc.offset(), min(sc.maxOffset(), streamTop - QCChatScroll.inset)) && !sc.following, "offset \(sc.offset()) top \(streamTop)")
    m.turns[3].phase = .done
    m.newChat(); chat.hide(); spin(0.2)
}
if part("scroll") { chatBehaviourChecks() }

// ── the chat's text as rows: only what is in view, only what changed (Checks/panel/transcript.swift) ────────────────────────────
if part("scroll") { transcriptChecks() }

// ── who has the keyboard, and who is asked to take it (Checks/panel/focus.swift) ────────────────────────────────────────────────
if part("scroll") { MainActor.assumeIsolated { focusChecks() } }

// ── an html block's page in place (Checks/panel/inline.swift) ───────────────────────────────────────────────────────────
if part("pages") { inlinePageChecks(pluginLoaded: shard.runs("preview")) }

// ── the image viewer: zoom, fit, the window's size, the pencil flattened into the picture (Checks/panel/pictureviewer.swift) ─────
if part("pages") { imageViewerChecks() }

// ── the attach row: 112 pt cards, one row height, the ✕ only while hovered, "Remove" for VoiceOver (Checks/panel/attachrow.swift) ─
if part("pages") { MainActor.assumeIsolated { attachRowChecks() } }

// ── "Waiting on you": the strip and the list at the chat's 520 pt (Checks/panel/waiting.swift) ──
if part("waiting") { MainActor.assumeIsolated { waitingChecks() } }

// ── "Waiting on you": answering a session's question from the list (Checks/panel/waitingask.swift) ──
if part("waiting") {
    waitingAskStateChecks()
    MainActor.assumeIsolated { waitingAskViewChecks() }
}

// ── the picture anchors: a chip in the text for each picture, the pairing with its card, the removals, the copy, the order sent (Checks/panel/anchorchips.swift) ──
if part("waiting") { MainActor.assumeIsolated { anchorChecks() } }

// ── the chat tools: ↑ recalls your last message (Checks/panel/toolsa.swift) ─────────────────────────────────────────────────────
if part("waiting") {
    recallChecks()
    chatCopyChecks()
    readAloudChecks()
}

// ── find in chat (⌘F, ChatFind.swift): the matches, the bar's state, the keys, Esc, the highlights, scrolling to a match ───────
func findChecks() {
    typealias E = QCFindEngine
    // the engine: case and accents don't matter, matches run left to right and never overlap, a blank query finds nothing
    let hits = E.hits("the", in: "The theme, THE end")
    check("find: matches are case-insensitive, left to right, 3 letters each", hits.map(\.start) == [0, 4, 11] && hits.allSatisfy { $0.length == 3 }, "\(hits)")
    check("find: accents don't matter (cafe finds Café)", E.hits("cafe", in: "Café cafe").map(\.start) == [0, 5], "\(E.hits("cafe", in: "Café cafe"))")
    check("find: a blank query and an empty text find nothing", E.hits("  ", in: "a b").isEmpty && E.hits("x", in: "").isEmpty)
    check("find: matches do not overlap (aa in aaaa is two)", E.hits("aa", in: "aaaa").map(\.start) == [0, 2])
    // the segments: the message, then the answer's blocks (a paragraph without its marks, the list's items, the code, a table's cells)
    let md = "Use **bold** like this.\n\n- one\n- two bold\n\n```swift\nlet bold = 1\n```\n\n| A | B |\n|---|---|\n| bold | x |"
    let segs = E.segments(question: "Tell me about bold", answer: md)
    check("find: the segments are named by block and sub, in reading order (message -1; list items; code; header cells, then rows)",
          segs.map { "\($0.key.block).\($0.key.sub)" } == ["-1.0", "0.0", "1.0", "1.1", "2.0", "3.0", "3.1", "3.2", "3.3"], "\(segs.map { "\($0.key.block).\($0.key.sub)" })")
    check("find: a paragraph is searched as it is drawn, without its Markdown marks", segs.count > 1 && segs[1].text == "Use bold like this.", "\(segs.map(\.text))")
    // the state
    var turns = [QuickChatTurn(question: "Tell me about bold", answer: md, model: "Haiku 5.5")]
    let f = QCFindState()
    f.turns = { turns }
    check("find: closed, it has no matches and says nothing", !f.isOpen && f.matches.isEmpty && f.count.isEmpty)
    f.open()
    f.query = "bold"
    check("find: five matches (message, paragraph, list item, code, table cell), the first current", f.matches.count == 5 && f.current == 0 && f.count == "1 of 5", "\(f.matches.count) \(f.count)")
    let id = turns[0].id
    let current = f.marks[id]?.ranges.values.flatMap { $0 }.filter(\.current).count
    check("find: exactly one match is the current one, and its segment is told to reveal it", current == 1 && f.marks[id]?.reveal(-1, 0) != nil && f.marks[id]?.reveal(0, 0) == nil, "\(String(describing: f.marks[id]))")
    let t0 = f.marks[id]?.reveal?.token ?? 0
    f.step(1)
    check("find: ⌘G steps on, and reveals again", f.count == "2 of 5" && f.marks[id]?.reveal(0, 0) != nil && (f.marks[id]?.reveal?.token ?? 0) > t0, f.count)
    f.step(-1); f.step(-1)
    check("find: ⇧⌘G wraps round to the last match", f.count == "5 of 5", f.count)
    turns[0].answer += "\n\nbold again"; f.turnsChanged()
    check("find: a streaming answer's new matches count, the current one stays", f.matches.count == 6 && f.current == 4, "\(f.matches.count) \(f.current)")
    f.query = "zzz"
    check("find: no match says so, and highlights nothing", f.count == "No matches" && f.marks.isEmpty)
    f.close()
    check("find: closing clears the text, the matches and the highlights", !f.isOpen && f.query.isEmpty && f.matches.isEmpty && f.marks.isEmpty && f.count.isEmpty)
    // the highlights: a soft background on each match, the current one stronger
    var mk = QCFindMarks()
    mk.ranges[QCSegKey(block: 0, sub: 0)] = [QCFindRange(start: 2, length: 4, current: true), QCFindRange(start: 9, length: 4, current: false)]
    let lit = mk.highlighted(AttributedString("a bold b bold c"), 0, 0)
    check("find: the matches are painted into the text, and the text is unchanged", String(lit.characters) == "a bold b bold c" && lit.runs.filter { $0.backgroundColor != nil }.count == 2, "\(lit.runs.count)")
    check("find: another segment is left as it is", mk.highlighted(AttributedString("a bold b bold c"), 0, 1) == AttributedString("a bold b bold c"))
    // the keys list names them on the Move page
    let move = QCKeysView.pages(opener: "⌃⇧Space").first { $0.page == .move }?.rows.map { $0.0 + " " + $0.1 } ?? []
    check("find: the keys list's Move page has ⌘F and ⌘G ⇧⌘G", move.contains("⌘F Find in chat") && move.contains("⌘G  ⇧⌘G Next, previous match"), "\(move)")

    // the panel: ⌘F opens the bar wherever the keyboard is, ⌘G steps, the first Esc closes the bar only
    let m = chat.model
    m.newChat(); m.field = ""
    m.turns = [ChatScrollRig.turn(1, lines: 3), ChatScrollRig.turn(2, lines: 3)]
    chat.open(); spin(0.3)
    spinQuiet(p)
    func key(_ ch: String, _ code: Int, _ flags: NSEvent.ModifierFlags = [.command]) -> Bool {
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: p.windowNumber, context: nil,
                                       characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: UInt16(code)) else { return false }
        return p.performKeyEquivalent(with: e)
    }
    check("find: ⌘G with the bar closed is not taken", !key("g", kVK_ANSI_G) && !m.find.isOpen)
    check("find: ⌘F opens the bar (taken)", key("f", kVK_ANSI_F) && m.find.isOpen)
    check("find: ⇧⌘F is not ⌘F", !key("f", kVK_ANSI_F, [.command, .shift]))
    m.find.query = "sample"
    check("find: the message and the three lines of each answer match (8)", m.find.matches.count == 8 && m.find.count == "1 of 8", "\(m.find.matches.count) \(m.find.count)")
    check("find: ⌘G is the next match and ⇧⌘G the previous, wrapping", key("g", kVK_ANSI_G) && m.find.count == "2 of 8"
          && key("g", kVK_ANSI_G, [.command, .shift]) && key("g", kVK_ANSI_G, [.command, .shift]) && m.find.count == "8 of 8", m.find.count)
    spin(0.2)
    check("find: the bar leaves the window's size alone", p.isIdle)
    chat.escape()
    check("find: the first Esc closes the bar and not the panel", !m.find.isOpen && m.find.marks.isEmpty && chat.isOpen)
    check("find: a second Esc hides the panel", { chat.escape(); return !chat.isOpen }())
    // Esc read where the keyboard is (an answer, a page), before it goes anywhere
    chat.open(); spin(0.3)
    _ = key("f", kVK_ANSI_F)
    m.find.query = "sample"
    if let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: p.windowNumber, context: nil,
                                  characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: UInt16(kVK_Escape)) {
        p.sendEvent(esc)
    }
    check("find: Esc through the panel's sendEvent closes the bar too, the panel stays", !m.find.isOpen && chat.isOpen)
    // a new chat and hiding take the bar with them
    _ = key("f", kVK_ANSI_F); m.find.query = "sample"
    m.newChat()
    check("find: a new chat closes the bar", !m.find.isOpen && m.find.query.isEmpty)

    // reaching a match: scrolled to the bottom of a long chat, a match far above comes into view at once, and the view stops following
    m.field = ""
    m.turns = (1...4).map { ChatScrollRig.turn($0, lines: 30) }
    chat.open(); spin(0.3)
    let sc = m.scroll
    spinUntil(10) { sc.scrollView != nil && sc.maxOffset() > 200 }
    spinQuiet(p)
    sc.jumpToLatest(); spin(0.15)
    m.find.open()
    m.find.query = "Line 3 of the #1 sample"
    spinUntil(5) { !sc.atBottom }
    check("find: the current match is scrolled into view, instantly, and the view stops following the end",
          m.find.matches.count == 1 && !sc.atBottom && !sc.following, "\(m.find.matches.count) offset \(sc.offset()) of \(sc.maxOffset())")
    m.find.close(); m.newChat(); chat.hide(); spin(0.2)
}
if part("waiting") { findChecks() }

// ── quick actions on a selection (ChatQuick.swift): what is sent or put in the field, the pointer's start, when nothing may be sent ──
func quickActionChecks() {
    typealias Q = QCQuickText
    check("quick: the selection is quoted as a Markdown blockquote, a blank line staying a bare >", Q.quote("a\nb\n\nc") == "> a\n> b\n>\n> c", Q.quote("a\nb\n\nc"))
    check("quick: the quote is trimmed", Q.quote("  \n one line \n") == "> one line")
    check("quick: a Windows line break is one line break", Q.quote("a\r\nb") == "> a\n> b", Q.quote("a\r\nb"))
    check("quick: Explain sends the quote, a blank line, then \"Explain this.\"", Q.message(.explain, "x y") == "> x y\n\nExplain this.", "\(String(describing: Q.message(.explain, "x y")))")
    check("quick: Shorter sends the quote, a blank line, then \"Say this more briefly.\"", Q.message(.shorter, "x y") == "> x y\n\nSay this more briefly.")
    check("quick: Ask about this sends nothing (it only fills the field)", Q.message(.ask, "x y") == nil)
    check("quick: Ask about this: into an empty field, the quote and a blank line to write on", Q.draft("x", after: "") == "> x\n\n" && Q.draft("x", after: " \n") == "> x\n\n")
    check("quick: Ask about this: after a draft, a blank line between", Q.draft("x", after: "hello") == "hello\n\n> x\n\n" && Q.draft("x", after: "hello\n") == "hello\n\n> x\n\n" && Q.draft("x", after: "hello\n\n") == "hello\n\n> x\n\n")
    // where the bar stands: over the selection's start as the drag shows it (window coordinates: higher on screen is larger y)
    let down = NSPoint(x: 100, y: 300), up = NSPoint(x: 200, y: 200)
    check("quick: a drag down starts where it began; a drag up, where it ended; on one line, the left end",
          QCQuick.start(down: down, up: up) == down && QCQuick.start(down: up, up: down) == down
          && QCQuick.start(down: NSPoint(x: 200, y: 100), up: NSPoint(x: 100, y: 101)) == NSPoint(x: 100, y: 101) && QCQuick.start(down: nil, up: up) == up)

    let m = chat.model
    m.newChat(); m.field = ""
    var t = ChatScrollRig.turn(1, lines: 2)
    t.phase = .done
    m.turns = [t]
    chat.open(); spin(0.3)
    spinQuiet(p)
    m.field = "my draft"
    check("quick: with no selection nothing is available and no bar is shown", { m.quick.refresh(); return !m.quick.available && !m.quick.shown }())
    check("quick: a follow-up goes at once, as a message of its own; the field's draft is left alone",
          m.followUp(Q.message(.explain, "some words")!) && m.turns.count == 2 && m.turns[1].question == "> some words\n\nExplain this." && m.field == "my draft",
          "\(m.turns.count) \(m.turns.last?.question ?? "") \(m.field)")
    check("quick: while an answer is running a follow-up is queued, not refused (no new turn yet)", { () -> Bool in
        m.turns[m.turns.count - 1].phase = .streaming
        let n = m.turns.count
        return m.followUp("> x\n\nExplain this.") && m.turns.count == n && m.queued.count == 1 && m.queued[0].question == "> x\n\nExplain this." && m.field == "my draft"
    }())
    m.turns[m.turns.count - 1].phase = .done
    m.removeQueued(m.queued[0].id)
    m.field = "my draft"
    m.field = ""
    m.quoteIntoField("quoted text")
    check("quick: Ask about this puts the quote into the field and takes the keyboard there", m.field == "> quoted text\n\n", m.field)
    // cl-quick://ask: the text is a draft after what is there; nothing is sent, no attachment or turn is touched
    m.field = "my draft"
    let turnsBefore = m.turns.count, imagesBefore = m.images.count, filesBefore = m.files.count
    chat.handle(openURL: URL(string: "cl-quick://ask?text=asked%20from+outside")!)
    check("ask url: the text goes into the field after the draft, and nothing is sent", m.field == "my draft\n\nasked from+outside" && m.turns.count == turnsBefore
          && m.images.count == imagesBefore && m.files.count == filesBefore && !m.busy, "\(m.field) \(m.turns.count)")
    m.field = ""
    chat.handle(openURL: URL(string: "cl-quick://ask?text=")!)
    check("ask url: an empty text acts as chat: the field stays empty", m.field.isEmpty && m.turns.count == turnsBefore)
    // a Return within a second of a link's draft is ignored (nothing is sent), later ones are the user's
    m.field = ""
    chat.handle(openURL: URL(string: "cl-quick://ask?text=draft")!)
    m.submit(marked: false)
    check("ask url: a Return just after the draft sends nothing", m.field == "draft" && m.turns.count == turnsBefore && m.linkDraftHoldsReturn, "\(m.field) \(m.turns.count)")
    let uptime = ProcessInfo.processInfo.systemUptime
    m.linkDraftAt = uptime - 2
    let afterSecond = !m.linkDraftHoldsReturn
    m.linkDraftAt = uptime + 100          // a clock that stepped back can't make it stick
    check("ask url: the hold ends after a second, and a stamp from the future holds nothing", afterSecond && !m.linkDraftHoldsReturn)
    // a draft taller than the field says so (six lines, no scroller)
    m.field = ""; m.dictationNote = nil
    m.addDraft((1...9).map { "line \($0)" }.joined(separator: "\n"))
    check("ask url: a draft of 9 lines gets the scroll line", m.dictationNote == QCOpenURL.scrollLine && m.dictationNote == "The link's text is long; scroll to read it all.", "\(String(describing: m.dictationNote))")
    m.field = ""; m.addDraft("one\ntwo")
    check("ask url: a short one clears that line", m.dictationNote == nil && m.field == "one\ntwo")
    // one long line wraps past the six lines too (about 360 characters)
    m.field = ""; m.addDraft(String(repeating: "word ", count: 80))
    check("ask url: one long line of 400 characters gets the scroll line", m.dictationNote == QCOpenURL.scrollLine, "\(String(describing: m.dictationNote))")
    m.field = ""; m.addDraft(String(repeating: "w", count: 360))
    check("ask url: 360 characters on one line is the most with no scroll line", m.dictationNote == nil && !QCOpenURL.tallerThanField(String(repeating: "w", count: 360))
          && QCOpenURL.tallerThanField(String(repeating: "w", count: 361)) && !QCOpenURL.tallerThanField("1\n2\n3\n4\n5\n6") && QCOpenURL.tallerThanField("1\n2\n3\n4\n5\n6\n7"))
    m.field = ""; m.dictationNote = nil
    // a Return took the field into the queue behind a running answer: the draft goes into the fresh field, never into the
    // queued message (which keeps its words and goes in its turn)
    m.field = "typed"; m.linkDraftAt = nil
    m.turns[m.turns.count - 1].phase = .streaming
    m.send()
    let queuedAt = m.queued.map(\.id)
    chat.handle(openURL: URL(string: "cl-quick://ask?text=sneaky")!)
    check("ask url: a message queued behind a running answer takes no draft; the draft waits in the field",
          m.queued.count == 1 && m.queued[0].question == "typed" && m.field == "sneaky" && m.turns.count == turnsBefore && m.takesLinkDraft
          && !m.turns.contains { $0.question.contains("sneaky") }, "\(m.queued.map(\.question)) \(m.field) \(m.turns.count)")
    queuedAt.forEach { m.removeQueued($0) }
    m.turns[m.turns.count - 1].phase = .done
    m.field = "typed"; m.dictationNote = nil
    // while a switch of account waits, continueSwitched resends the field: no draft is added then
    // (the model's own call: opening the bar draws the notice from the real switcher, which has no switch waiting here)
    m.switchNotice = .waiting(wanted: "other@example.com")
    m.addDraft("sneaky")
    check("ask url: a switch of account waiting takes no draft", !m.takesLinkDraft && m.field == "typed" && m.turns.count == turnsBefore
          && m.dictationNote == QCOpenURL.waitingLine && !m.turns.contains { $0.question.contains("sneaky") }, "\(m.field) \(m.turns.count) \(String(describing: m.dictationNote))")
    m.switchNotice = nil; m.dictationNote = nil; m.field = ""
    check("ask url: with nothing waiting it takes it again", m.takesLinkDraft)
    m.newChat()
    check("quick: no follow-up without a message to follow", !m.followUp("> x\n\nExplain this."))
    chat.hide(); spin(0.2)
}
if part("waiting") { quickActionChecks() }

// ── the send queue (Checks/panel/sendqueue.swift) ───────────────────────────────────────────────────────────────────────────
if part("waiting") { sendQueueChecks() }
// ⇧⌘S at a full limit: the stop's first free way on (Checks/panel/spareseat.swift)
if part("waiting") { spareSeatChecks() }
// a profile disabled in Settings: what is offered, and where a chat on it goes (Checks/panel/profileoff.swift)
if part("waiting") { profileOffChecks() }
// the API key in a chat: each "Use it" setting at a full limit, the history going along, notes, cost, a refused key (Checks/panel/keychat.swift; not named apikey.swift: on a case-insensitive disk its object would replace Sources/APIKey.swift's)
if part("waiting") { MainActor.assumeIsolated { apiKeyChatChecks() } }
if part("voice") {
    waitingLogicChecks()
    appSessionsChecks()
    waitingAskLogicChecks()
}

// ── voice input: the engine choice, the words in the field, stopping, the fallback, the mic's mark (Checks/panel/voicechecks.swift) ──
if part("voice") { MainActor.assumeIsolated { voiceChecks() } }
// the fixed voice language: the table of languages and engine keys, the menu's groups, the words, what is saved, the mic's code (Checks/panel/langchecks.swift)
if part("voice") { MainActor.assumeIsolated { voiceLanguageChecks() } }
// hold to talk: tap against hold by the clock, release sends only what was said, Esc, the keyboard leaving, the end of the press (Checks/panel/holdchecks.swift)
if part("voice") { MainActor.assumeIsolated { holdChecks() } }

// The camera key (Sources/Screenshot.swift): the picker is a stand-in, so `screencapture` never starts and nothing shows
func screenshotChecks() {
    func png(_ w: Int, _ h: Int) -> Data {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        return r.representation(using: .png, properties: [:])!
    }
    func settle(_ m: QuickChatModel, _ n: Int) { spinUntil(6) { !m.shooting && m.preparing == 0 && m.images.count == n } }
    let savedCapture = QCScreenshot.capture
    let savedAccess = QCScreenshot.hasAccess, savedRequest = QCScreenshot.request, savedRequested = QCScreenshot.requested
    defer { QCScreenshot.capture = savedCapture; QCScreenshot.hasAccess = savedAccess; QCScreenshot.request = savedRequest; QCScreenshot.requested = savedRequested }
    // the permission is a stand-in: the real preflight and the real prompt are never asked
    var access = true, requests = 0
    QCScreenshot.hasAccess = { access }
    QCScreenshot.request = { requests += 1 }
    QCScreenshot.requested = false
    let m = QuickChatModel()
    var events: [String] = [], pending: [(Data?) -> Void] = []
    m.shotWindow = { events.append($0 ? "show" : "hide") }
    QCScreenshot.capture = { events.append("capture"); pending.append($0) }
    m.attach(QCImages.Found(sources: [.data(png(64, 48))])); settle(m, 1)
    m.takeScreenshot()
    check("shot: the panel is hidden before the picker runs, and the key waits meanwhile", events == ["hide", "capture"] && m.shooting && !m.canShoot, "\(events)")
    m.takeScreenshot()
    check("shot: a second press while one runs does nothing", events == ["hide", "capture"], "\(events)")
    pending.removeFirst()(png(40, 30)); settle(m, 2)
    check("shot: the panel is back after, and it attaches like a paste: after the first picture, scaled to the same rules",
          events == ["hide", "capture", "show"] && !m.shooting && m.images.count == 2 && m.images[1].pixels == CGSize(width: 40, height: 30)
          && m.images[0].order < m.images[1].order, "\(events) \(m.images.map { $0.order })")
    check("shot: it lands in the field (its own reading batch is done), not in a queued message", m.queued.isEmpty && m.preparing == 0, "\(m.queued.count) \(m.preparing)")
    m.takeScreenshot(); pending.removeFirst()(nil); spin(0.2)
    check("shot: Esc (nothing came back) attaches nothing, says nothing, and the panel is back",
          m.images.count == 2 && m.imageNote == nil && !m.shooting && events.suffix(1) == ["show"], "\(m.images.count) \(String(describing: m.imageNote))")
    m.attach(QCImages.Found(sources: [.data(png(8, 8)), .data(png(8, 8)), .data(png(8, 8))])); settle(m, 5)
    let before = events.count
    check("shot: the key is off at the attachment limit, and a press then does nothing", !m.canShoot, "")
    m.takeScreenshot()
    check("shot: …no picker was run", events.count == before && !m.shooting)
    // without Screen Recording permission: a notice, the panel stays, no picker; granted later, it works again
    let n = QuickChatModel()
    var nEvents: [String] = []
    n.shotWindow = { nEvents.append($0 ? "show" : "hide") }
    QCScreenshot.capture = { nEvents.append("capture"); pending.append($0) }
    access = false
    n.takeScreenshot()
    check("shot, no permission: the notice shows, the panel stays and no picker runs",
          n.screenAccessNote && n.barProblem == nil && nEvents.isEmpty && !n.shooting, "\(n.screenAccessNote) \(String(describing: n.barProblem)) \(nEvents)")
    n.takeScreenshot(); n.takeScreenshot()
    check("shot, no permission: macOS is asked once per run, however many presses", requests == 1, "\(requests)")
    check("shot, no permission: nothing is held back (the key stays usable), and nothing was attached", n.canShoot && n.images.isEmpty)
    n.newChat()
    check("shot, no permission: a new chat clears the notice like any other", !n.screenAccessNote, "\(n.screenAccessNote)")
    n.takeScreenshot()
    access = true
    n.takeScreenshot()
    check("shot, permission granted later: the notice goes and the picture is taken as before",
          !n.screenAccessNote && nEvents == ["hide", "capture"] && n.shooting, "\(n.screenAccessNote) \(nEvents)")
    pending.removeFirst()(nil); spin(0.2)
    // a press without permission never replaces another notice (it is a note of its own), and still never captures
    access = false
    nEvents = []
    n.barProblem = .noProfile
    n.takeScreenshot()
    check("shot, no permission: the no-profile notice stays in place, the note is beside it, nothing captured",
          n.barProblem == .noProfile && n.screenAccessNote && nEvents.isEmpty && !n.shooting, "\(String(describing: n.barProblem)) \(nEvents)")
    n.barProblem = nil; n.screenAccessNote = false
    n.switchNotice = .waiting(wanted: "b@example.com")
    n.takeScreenshot()
    check("shot, no permission: a switch notice stays in place, nothing captured",
          n.switchNotice == .waiting(wanted: "b@example.com") && n.screenAccessNote && nEvents.isEmpty, "\(String(describing: n.switchNotice)) \(nEvents)")
    n.switchNotice = nil; n.screenAccessNote = false
    var full = QuickChatLevel(); full.fiveHour = 100; full.fiveHourResets = Date().addingTimeInterval(3600); full.week = 40
    n.level = full
    n.takeScreenshot()
    check("shot, no permission: with a full limit showing (blocked), it stays, nothing captured",
          n.blocked && n.barProblem == nil && n.screenAccessNote && nEvents.isEmpty, "\(n.blocked) \(nEvents)")
    n.level = nil; n.screenAccessNote = false
    // a send clears the note
    let sent = imageFixChat("shot-send"), sm = sent.m
    sm.screenAccessNote = true
    sm.field = "hello"; sm.send()
    check("shot, no permission: a send clears the note", !sm.screenAccessNote, "\(sm.screenAccessNote)")
    sm.screenAccessNote = true
    sm.newChat()
    check("shot, no permission: …and so does a new chat after it", !sm.screenAccessNote)
    sm.shutdown()
    access = true
    // Verify (the note's key): a real capture is tried through a seam, so the tool never runs here
    let savedVerify = QCScreenshot.verify, savedReopen = QCScreenshot.reopen
    defer { QCScreenshot.verify = savedVerify; QCScreenshot.reopen = savedReopen }
    var verifyCalls = 0, verifyDone: [(QCScreenshot.Verdict) -> Void] = [], reopens = 0
    var reopenAnswers: [(Bool) -> Void] = [], order: [String] = []
    QCScreenshot.verify = { verifyCalls += 1; verifyDone.append($0) }
    QCScreenshot.reopen = { reopens += 1; order.append("reopen"); reopenAnswers.append($0) }
    let savedSettings = QCScreenshot.openSettings
    defer { QCScreenshot.openSettings = savedSettings }
    var opened = 0
    QCScreenshot.openSettings = { opened += 1 }
    let v = QuickChatModel()
    var vEvents: [String] = []
    v.shotWindow = { vEvents.append($0 ? "show" : "hide") }
    v.releaseShortcut = { order.append("release") }
    v.restoreShortcut = { order.append("restore") }
    QCScreenshot.capture = { vEvents.append("capture"); pending.append($0) }
    v.verifyScreenAccess()
    check("verify: with no note showing the key does nothing", verifyCalls == 0, "\(verifyCalls)")
    access = false
    v.takeScreenshot()
    check("verify: the note starts without a line under its keys", v.screenAccessNote && v.screenAccessLine == nil)
    // Open System Settings: the panel steps aside, the note stays (Verify is there when the panel is back)
    var hidden = 0
    v.hide = { hidden += 1 }
    v.openScreenSettings()
    check("verify: Open System Settings hides the panel, opens the pane and keeps the note", hidden == 1 && opened == 1 && v.screenAccessNote, "\(hidden) \(opened) \(v.screenAccessNote)")
    v.verifyScreenAccess(); v.verifyScreenAccess()
    check("verify: one capture is tried at a time, however many presses", verifyCalls == 1, "\(verifyCalls)")
    check("verify: while it runs the camera key waits (the shot and the probe share one folder), and a press captures nothing",
          v.verifyingScreenAccess && !v.canShoot, "")
    v.takeScreenshot()
    check("verify: …a press meanwhile starts no picker", vEvents.isEmpty && !v.shooting, "\(vEvents)")
    verifyDone.removeFirst()(.refused)
    check("verify, refused: the note stays and shows the still-not-allowed line (and Reopen); nothing is said as on",
          v.screenAccessNote && v.screenAccessLine == .stillRefused && v.imageNote == nil && !v.verifyingScreenAccess && vEvents.isEmpty && v.canShoot,
          "\(v.screenAccessNote) \(String(describing: v.screenAccessLine)) \(String(describing: v.imageNote))")
    check("verify, refused: the line's words", v.screenAccessLine?.words == "Still not allowed. If you just turned it on, reopen cl_quick to use it.")
    v.takeScreenshot()
    check("verify, refused: a camera press afterwards keeps the note as it is (still refused, no picker)", v.screenAccessNote && v.screenAccessLine == .stillRefused && vEvents.isEmpty)
    // Reopen: the shortcut is let go BEFORE the new copy is asked to start (a stand-in: nothing is started)
    check("reopen: the key says nothing about a chat when there is none", !v.reopenLosesChat)
    v.reopenApp()
    check("verify, refused: Reopen cl_quick lets the shortcut go first, then asks for the new copy", reopens == 1 && order == ["release", "reopen"], "\(reopens) \(order)")
    reopenAnswers.removeFirst()(true)
    check("reopen: a started copy leaves the shortcut to it (not taken again here)", order == ["release", "reopen"] && v.screenAccessLine == .stillRefused, "\(order)")
    check("reopen: while it starts the key is off (\"Reopening…\")", v.reopening)
    v.reopenApp(); v.reopenApp()
    check("reopen: a second press (a double click) does nothing: one new copy only", reopens == 1 && order == ["release", "reopen"] && reopenAnswers.isEmpty, "\(reopens) \(order)")
    v.reopening = false          // (a real copy that started is quitting; the stand-in goes on)
    order = []
    v.reopenApp()
    reopenAnswers.removeFirst()(false)
    check("reopen: a copy that can't start gives the shortcut back, and the note says so",
          order == ["release", "reopen", "restore"] && v.screenAccessLine == .reopenFailed && v.screenAccessNote, "\(order) \(String(describing: v.screenAccessLine))")
    check("reopen: …and the key is free again after a failed start", !v.reopening)
    check("reopen: …in its words", v.screenAccessLine?.words == "Couldn't reopen. Quit cl_quick and open it again.")
    v.field = "a draft"
    check("reopen: a draft counts as a chat that would close", v.reopenLosesChat)
    v.field = ""
    v.turns = [QuickChatTurn(question: "hi")]
    check("reopen: so do the turns", v.reopenLosesChat)
    v.turns = []
    v.verifyScreenAccess()
    check("verify: the line of an earlier try goes as the next one starts, and the key is off while it runs",
          verifyCalls == 2 && v.screenAccessLine == nil && v.verifyingScreenAccess, "\(verifyCalls) \(String(describing: v.screenAccessLine))")
    verifyDone.removeFirst()(.needsReopen)
    check("verify, a capture worked but this copy still isn't allowed: the note stays with the \"It's on\" line and Reopen",
          v.screenAccessNote && v.screenAccessLine == .onButReopen && v.imageNote == nil && v.screenAccessLine?.words == "It's on. Reopen cl_quick to use it.",
          "\(String(describing: v.screenAccessLine))")
    v.verifyScreenAccess()
    check("verify: it can be tried again", verifyCalls == 3, "\(verifyCalls)")
    access = true
    verifyDone.removeFirst()(.on)
    check("verify, works: the note goes, with the line that says screenshots are on (briefly, like other quiet notes)",
          !v.screenAccessNote && v.screenAccessLine == nil && v.imageNote == "Screenshots are on.",
          "\(v.screenAccessNote) \(String(describing: v.screenAccessLine)) \(String(describing: v.imageNote))")
    v.takeScreenshot()
    check("verify, works: the next camera press captures", vEvents == ["hide", "capture"] && v.shooting, "\(vEvents)")
    pending.removeFirst()(nil); spin(0.2)
    // the note went while the capture ran (a new chat): the answer says nothing
    access = false
    v.takeScreenshot()
    v.verifyScreenAccess()
    v.newChat()
    verifyDone.removeFirst()(.on)
    check("verify: a note that went meanwhile (a new chat) hears nothing of the answer", !v.screenAccessNote && v.imageNote == nil, "\(String(describing: v.imageNote))")
    v.takeScreenshot(); v.verifyScreenAccess(); verifyDone.removeFirst()(.refused)
    v.newChat()
    check("verify: a new chat clears the still-not-allowed line with the note", !v.screenAccessNote && v.screenAccessLine == nil)
    // none while a picture is being taken
    access = true
    v.takeScreenshot()
    access = false
    v.screenAccessNote = true
    let callsBefore = verifyCalls
    v.verifyScreenAccess()
    check("verify: not while a picture is being taken", verifyCalls == callsBefore && v.shooting, "\(verifyCalls)")
    pending.removeFirst()(nil); spin(0.2)
    v.screenAccessNote = false; v.shutdown()
    access = true
    // the private file and its folder, with stand-in tools
    let work = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("shot-check")
    try? FileManager.default.removeItem(at: work)
    let parent = work.appendingPathComponent("shot")
    func tool(_ name: String, _ body: String) -> String {
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let u = work.appendingPathComponent(name)
        try? ("#!/bin/sh\nfor a; do f=\"$a\"; done\n" + body + "\n").write(to: u, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        return u.path
    }
    func left() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: parent.path)) ?? [] }
    let got = QCScreenshot.shoot(tool: tool("ok", "printf 'BYTES' > \"$f\""), parent: parent)
    check("shot file: the bytes come back, and the folder and file are gone", got == Data("BYTES".utf8) && left().isEmpty, "\(String(describing: got)) \(left())")
    let cancelled = QCScreenshot.shoot(tool: tool("esc", "exit 1"), parent: parent)
    check("shot file: cancelled (no file): nil, nothing left", cancelled == nil && left().isEmpty, "\(left())")
    let failed = QCScreenshot.shoot(tool: tool("bad", "printf 'HALF' > \"$f\"; exit 1"), parent: parent)
    check("shot file: a failure after a file was written: nil, and the file is gone", failed == nil && left().isEmpty, "\(left())")
    check("shot file: a tool that can't start: nil, nothing left", QCScreenshot.shoot(tool: work.path + "/none", parent: parent) == nil && left().isEmpty)
    var mode: UInt16 = 0
    _ = QCScreenshot.shoot(tool: tool("mode", "stat -f %Lp \"$(dirname \"$f\")\" > \"\(work.path)/mode.txt\""), parent: parent)
    mode = UInt16((try? String(contentsOf: work.appendingPathComponent("mode.txt")))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
    check("shot file: its folder is private (0700)", mode == 700, "\(mode)")
    // Verify's real capture, with stand-in tools: only a readable picture from a tool that exited 0 counts, the preflight
    // must agree (the camera key asks it first), and nothing stays on disk
    try? png(1, 1).write(to: work.appendingPathComponent("one.png"))
    let args = work.appendingPathComponent("args.txt").path
    let good = tool("probe-ok", "printf '%s\\n' \"$@\" > \"\(args)\"; cp \"\(work.path)/one.png\" \"$f\"")
    check("verify file: a picture and the permission: on, and nothing left on disk", QCScreenshot.verifyNow(access: true, tool: good, parent: parent) == .on && left().isEmpty, "\(left())")
    let tried = ((try? String(contentsOfFile: args)) ?? "").split(separator: "\n").map(String.init)
    check("verify file: it asks for one silent pixel, never the picker: -x, -R0,0,1,1, png, then the private path",
          tried.count == 5 && tried[0] == "-x" && tried[1] == "-R0,0,1,1" && tried[2] == "-t" && tried[3] == "png" && !tried.contains("-i")
          && tried[4].hasPrefix(parent.path) && tried[4].hasSuffix(".png"), "\(tried)")
    check("verify file: a picture that arrives while macOS still says no to this copy (a grant a new copy picks up) is needsReopen on macOS 15+, not on",
          QCScreenshot.verifyNow(access: false, reopenable: true, tool: good, parent: parent) == .needsReopen && left().isEmpty)
    check("verify file: on macOS 13/14 the same pair (a refused capture draws the wallpaper) is refused: it can't be told from a grant",
          QCScreenshot.verifyNow(access: false, reopenable: false, tool: good, parent: parent) == .refused
          && QCScreenshot.verifyNow(access: true, reopenable: false, tool: good, parent: parent) == .on && left().isEmpty)
    // a capture that hangs: ended at the deadline (its own process), refused, the queue free, nothing left on disk
    let hung = tool("probe-hang", "exec sleep 30")
    let began = Date()
    let hungVerdict = QCScreenshot.verifyNow(access: true, deadline: 0.4, tool: hung, parent: parent)
    check("verify file: a hung capture is ended at the deadline and refused, without waiting for it",
          hungVerdict == .refused && Date().timeIntervalSince(began) < 5 && left().isEmpty, "\(hungVerdict) \(Date().timeIntervalSince(began))")
    check("verify file: a tool that fails and writes nothing (macOS 15's refusal) is refused, preflight or not",
          QCScreenshot.verifyNow(access: true, tool: tool("probe-fail", "exit 1"), parent: parent) == .refused
          && QCScreenshot.verifyNow(access: false, tool: tool("probe-fail", "exit 1"), parent: parent) == .refused && left().isEmpty)
    check("verify file: a tool that fails after writing a picture is refused, and the file is gone",
          QCScreenshot.verifyNow(access: true, tool: tool("probe-half", "cp \"\(work.path)/one.png\" \"$f\"; exit 1"), parent: parent) == .refused && left().isEmpty)
    check("verify file: exit 0 with an empty file is refused", QCScreenshot.verifyNow(access: true, tool: tool("probe-empty", ": > \"$f\""), parent: parent) == .refused && left().isEmpty)
    check("verify file: exit 0 with something that is not a picture is refused",
          QCScreenshot.verifyNow(access: true, tool: tool("probe-junk", "printf 'BYTES' > \"$f\""), parent: parent) == .refused && left().isEmpty)
    check("verify file: a tool that can't start is refused", QCScreenshot.verifyNow(access: true, tool: work.path + "/none", parent: parent) == .refused && left().isEmpty)
    // another copy of the app running: the launch's shortcut and sweeps wait for it (a stand-in count; nothing is started)
    let savedOthers = QCInstances.others
    defer { QCInstances.others = savedOthers }
    var others = 0, ran: [Bool] = []
    QCInstances.others = { others }
    QCInstances.whenAlone { ran.append($0) }
    check("instances: with no other copy the work runs at once", ran == [true], "\(ran)")
    others = 1; ran = []
    QCInstances.whenAlone(limit: 3, interval: 0.02) { ran.append($0) }
    spin(0.2)
    check("instances: with another copy running it waits, and the main thread is free meanwhile", ran.isEmpty, "\(ran)")
    others = 0
    spinUntil(2) { !ran.isEmpty }
    check("instances: …and runs once that copy has gone", ran == [true], "\(ran)")
    others = 1; ran = []
    QCInstances.whenAlone(limit: 0.2, interval: 0.02) { ran.append($0) }
    spinUntil(2) { !ran.isEmpty }
    check("instances: a copy that never quits holds it back only for the limit, then it runs anyway", ran == [false], "\(ran)")
    others = 0
    // a leftover folder: gone at the start of the next shot, and at launch whatever its age
    func leftover() { try? FileManager.default.createDirectory(at: parent.appendingPathComponent("stale"), withIntermediateDirectories: true)
                      try? Data("old".utf8).write(to: parent.appendingPathComponent("stale/x.png")) }
    leftover()
    let counted = work.appendingPathComponent("count.txt").path
    _ = QCScreenshot.shoot(tool: tool("count", "ls \"$(dirname \"$(dirname \"$f\")\")\" | wc -l > \"\(counted)\""), parent: parent)
    check("shot file: a stale sibling folder is removed when the next shot starts (only its own was there)",
          (try? String(contentsOfFile: counted))?.trimmingCharacters(in: .whitespacesAndNewlines) == "1" && left().isEmpty, "\(left())")
    leftover()
    QCScreenshot.sweepStale(in: parent)
    check("shot file: the launch sweep takes a folder just made (age 0)", left().isEmpty, "\(left())")
    // quitting ends a picker still up, and clears the folder
    leftover()
    var ended: Data? = Data()
    let slow = tool("slow", "sleep 30")
    let finished = DispatchSemaphore(value: 0)
    DispatchQueue.global().async { ended = QCScreenshot.shoot(tool: slow, parent: parent); finished.signal() }
    spin(0.6)
    QCScreenshot.stop(in: parent)
    check("shot file: stop() ends a picker still up, and the folder is gone", finished.wait(timeout: .now() + 5) == .success && ended == nil && left().isEmpty,
          "\(String(describing: ended)) \(left())")
    // the same rule as a paste still being read: a new chat that clears the field drops the picture, one that keeps it
    // (a background account or folder change, a profile pick) keeps it
    m.newChat(); settle(m, 0)
    for keep in [false, true] {
        m.takeScreenshot()
        m.newChat(keepField: keep)
        pending.removeFirst()(png(40, 30)); spin(0.3)
        if keep { settle(m, 1) }
        check("shot: a new chat during the pick (keepField \(keep)) \(keep ? "keeps" : "drops") the picture, and the key is free again",
              m.images.count == (keep ? 1 : 0) && m.preparing == 0 && !m.shooting && m.canShoot, "\(m.images.count) \(m.preparing)")
    }
    m.newChat(); settle(m, 0)
    // the panel through QuickChat: back after a pick, but not when it was hidden by hand meanwhile
    chat.open(); spin(0.3)
    chat.shotWindow(false)
    check("shot panel: it is off the screen during the pick", !chat.isOpen)
    chat.shotWindow(true); spin(0.3)
    check("shot panel: and back after it", chat.isOpen)
    chat.shotWindow(false); chat.hide(); chat.shotWindow(true); spin(0.3)
    check("shot panel: hidden by hand during the pick, it stays hidden", !chat.isOpen)
    chat.shotWindow(false); chat.open(); chat.hide(); chat.open(); chat.shotWindow(true); spin(0.3)
    check("shot panel: opened by hand during the pick, it stays as it is", chat.isOpen)
    chat.hide(); spin(0.2)
    try? FileManager.default.removeItem(at: work)
}
if part("voice") { screenshotChecks() }

// ── an opened Waiting list always fits on the screen (Checks/panel/listfit.swift) ──────────────────────────────────────────────
if part("voice") { MainActor.assumeIsolated { listFitChecks() } }

CheckQuiet.verify("at the end")
if !shard.isWhole {
    check("shard \(shard.k)/\(shard.n): every part of it ran, in order", reached.dropFirst().map(\.name) == shard.mine, "\(reached.map(\.name)) of \(shard.mine)")
    let ends = reached.dropFirst().map(\.began) + [Date()]
    print("shard \(shard.k)/\(shard.n), seconds: \(zip(reached, ends).map { "\($0.name) \(Int($1.timeIntervalSince($0.began)))" }.joined(separator: ", "))")
}
// strict on CI (GitHub Actions sets CI; nobody copies there); on a Mac the user or another session may copy meanwhile, so
// a changed count is only a NOTE
let clipboardCounts = "change count \(clipboardAtStart) → \(NSPasteboard.general.changeCount)"
let clipboardSame = NSPasteboard.general.changeCount == clipboardAtStart, onCI = ProcessInfo.processInfo.environment["CI"] != nil
if !clipboardSame && !onCI { print("NOTE clipboard: the general pasteboard changed during the run (\(clipboardCounts)); this suite never writes it, so someone else did") }
check("clipboard: the whole suite left the general pasteboard as it was", clipboardSame || !onCI, clipboardCounts)
print(failed == 0 ? "panel checks: \(passed)/\(passed) passed" : "panel checks: \(failed) failed, \(passed) passed")
exit(failed == 0 ? 0 : 1)
