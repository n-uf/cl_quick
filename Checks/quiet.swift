// The checks that run the app's views (Checks/panel, bars, instructions, service, menu, signin) run beside the
// operator's own work, so they must never show anything or take the keyboard. `CheckQuiet.start()` makes this program an accessory app (no Dock icon, no menu
// bar) and turns on QCQuiet (quick_ui's ChatPanel.swift: the panel lives against a stand-in screen far off every real one,
// ordered in invisible and click-through, and never becomes the key window). The guard then watches, every 20 ms of
// run-loop time and at every `CheckQuiet.verify` call: a visible window of this program whose frame touches any real
// screen, a key window, or this program becoming the active app stops the run at once (exit 3, everything ordered out),
// so a check that would disturb the session fails loudly instead.
//
// Nor may it make a sound: every check binary links the alert-sound silencer (Checks/silence/silence.c), which turns
// NSBeep's alert sound and screen flash into a count and fails the run at its exit if anything was swallowed. `start()`
// stops at once if the silencer isn't linked and armed; `region(_:)` names the check that just ran, for its report.

import AddressPrivacy
import AppKit
import quick_ui

extension QCWords {
    /// The words as VoiceOver has them with cl_quick's own blur setting.
    var spoken: String { spoken(blur: AddressPrivacy.shared.blur) }
}

/// Takes the keyboard while a check sends keys the panel must leave alone, and does nothing with them: a key nobody
/// takes would reach the field, which beeps at any key without a text binding (the silencer counts every beep and fails
/// the run). Counts what it was sent.
final class SilentKeySink: NSView {
    var keys = 0
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { keys += 1 }

    /// Sends `body`'s keys with a stand-in holding `window`'s keyboard, then gives it back to what had it. Returns how many
    /// keys reached the stand-in, or nil if it couldn't take the keyboard or give it back.
    static func around(_ window: NSWindow, _ body: () -> Void) -> Int? {
        let had = window.firstResponder
        let sink = SilentKeySink(frame: .zero)
        window.contentView?.addSubview(sink)
        defer { sink.removeFromSuperview() }
        guard window.makeFirstResponder(sink), window.firstResponder === sink else { return nil }
        body()
        guard window.makeFirstResponder(had), window.firstResponder === had else { return nil }
        return sink.keys
    }
}

enum CheckQuiet {
    private static var timer: Timer?
    private typealias Armed = @convention(c) () -> Int32
    private typealias Region = @convention(c) (UnsafePointer<CChar>) -> Void
    private static let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
    private static let regionFn = dlsym(rtldDefault, "qc_silence_region").map { unsafeBitCast($0, to: Region.self) }

    /// The check that just ran: a beep the silencer swallows after it is reported as "after check: <name>".
    static func region(_ name: String) { name.withCString { regionFn?($0) } }

    static func start() {
        let armed = dlsym(rtldDefault, "qc_silence_armed").map { unsafeBitCast($0, to: Armed.self) }
        guard let armed else { stop("the alert-sound silencer isn't linked (Checks/silence/build.sh)") }
        if armed() != 1, ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true" {
            stop("the alert-sound silencer isn't armed")
        }
        QCQuiet.on = true
        NSApplication.shared.setActivationPolicy(.accessory)
        let t = Timer(timeInterval: 0.02, repeats: true) { _ in verify("while running") }
        RunLoop.main.add(t, forMode: .common)
        RunLoop.main.add(t, forMode: .eventTracking)
        timer = t
    }

    /// Stops the run if anything of this program could be seen or could take the keyboard.
    static func verify(_ when: String) {
        if NSApp.isActive { stop("the check program became the active app (\(when))") }
        if let k = NSApp.keyWindow { stop("a window took the keyboard: \(type(of: k)) \(k.frame) (\(when))") }
        let screens = NSScreen.screens.map(\.frame)
        for w in NSApp.windows where w.isVisible {
            if let s = screens.first(where: { $0.intersects(w.frame) }) {
                stop("a visible window is on a screen: \(type(of: w)) \(w.frame) on \(s) (\(when))")
            }
            if w is QuickChatPanel, w.alphaValue > 0 {
                stop("the panel is ordered in visible: alpha \(w.alphaValue) (\(when))")
            }
        }
    }

    /// macOS's text input makes a window of its own in our process, at a moment of its choosing (TUINSWindow, from the
    /// private TextInputUIMacHelper, when a text view takes the keyboard). It is none of ours, so a check that no window was
    /// made leaves out windows of exactly that class. Every other window counts.
    static let textInputWindow = "TUINSWindow"
    static func windows(_ list: [NSWindow] = NSApp.windows, leavingOut: String = textInputWindow) -> [NSWindow] {
        list.filter { NSStringFromClass(type(of: $0)) != leavingOut }
    }
    /// The classes of the windows there now that weren't in `before`. The caller holds `before` (so none of its windows'
    /// addresses is taken by a new one). `leavingOut` is given only by the check of this: the system's class may not be
    /// loaded, and a stand-in's name then shows the exclusion.
    static func windowsMade(since before: [NSWindow], in list: [NSWindow] = NSApp.windows, leavingOut: String = textInputWindow) -> [String] {
        windows(list, leavingOut: leavingOut).filter { w in !before.contains { $0 === w } }.map { NSStringFromClass(type(of: $0)) }
    }

    private static func stop(_ why: String) -> Never {
        NSApp.windows.forEach { $0.orderOut(nil) }
        FileHandle.standardError.write("GUARD FAIL: \(why)\n".data(using: .utf8)!)
        print("GUARD FAIL: \(why)")
        exit(3)
    }
}
