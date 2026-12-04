// The UI module (Modules/quick_ui): "Waiting on you", the list's keys and its keyboard. The keys are the corner capsule's look in
// small: a soft fill at rest, the corner key's hover and press fills (QCCornerButton), the same rounded corner. Open is one size
// everywhere; Deny and Allow are smaller. The keyboard is one inert AppKit view that takes the arrow keys, Return, Space and Esc
// while the list is open.

import AppKit
import SwiftUI

enum WaitingKeyRole { case open, deny, allow, allowQuiet, review, text }

/// A key on a row. Open is the plain fill, Deny a little softer, Allow the primary one (the accent's tint, the brighter words), and
/// quiet (a warned row) the same as Deny; Review (a closed permission row's one key) is as quiet as Deny. `text` is a words-only
/// key (Show all, Show fewer lines).
struct WaitingKeyStyle: ButtonStyle {
    let role: WaitingKeyRole
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        KeyFace(role: role, enabled: enabled, label: configuration.label, pressed: configuration.isPressed)
    }

    struct KeyFace<L: View>: View {
        let role: WaitingKeyRole
        let enabled: Bool
        let label: L
        let pressed: Bool
        @State private var hover = false

        private var fill: Color {
            if pressed { return QCCornerButton.pressFill }
            if hover && enabled { return QCCornerButton.hoverFill }
            switch role {
            case .open: return Color.white.opacity(0.12)
            case .allow: return QCColor.accent.opacity(0.30)             // the primary key: the accent's tint, the same as the mic's lit fill
            case .deny, .allowQuiet, .review: return Color.white.opacity(0.07)
            case .text: return .clear
            }
        }
        private var ink: Color {
            switch role {
            case .allow, .open: return QCColor.text
            case .deny, .allowQuiet, .review, .text: return QCColor.soft
            }
        }
        var body: some View {
            label
                .font(.system(size: role == .open ? 12 : 11.5, weight: role == .open || role == .allow ? .semibold : .medium))
                .foregroundColor(ink)
                .lineLimit(1)
                .frame(height: role == .text ? WaitingMetrics.smallKeyHeight : WaitingMetrics.openHeight)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill))
                .opacity(enabled ? 1 : 0.35)
                .contentShape(Rectangle())
                .qcControl()
                .onHover { hover = $0 }
        }
    }
}

/// The list's keyboard: an AppKit view that is first responder while the list is open (it takes the focus when a click opens the
/// list or a row), asks `onKey` for ↑ ↓ Return Space Esc, S, ⌫, ⌘↩ and ⌘⌫ and lets every other key, and every key while the list is
/// closed, go on to the responder chain (the chat's field). Only the arrows repeat: a held Return, S, ⌫ or chord acts once (a repeat
/// is taken and does nothing). It draws nothing and takes no click.
struct WaitingKeyCatcher: NSViewRepresentable {
    let active: Bool
    let focusTick: Int
    let onKey: (WaitingKey) -> Bool
    /// ⌘ or ↩ came up: a held chord is over.
    let onRelease: () -> Void
    /// The list took the keyboard or lost it (to the field, say): the key hints show only while it has it.
    let onFocus: (Bool) -> Void
    /// Where the section reaches the catcher's view (to ask whether the list still has the keyboard while a chord is held).
    let link: WaitingKeyLink

    func makeNSView(context: Context) -> WaitingKeyView { let v = WaitingKeyView(); link.view = v; return v }
    func updateNSView(_ view: WaitingKeyView, context: Context) {
        link.view = view
        view.active = active
        view.onKey = onKey
        view.onRelease = onRelease
        view.onFocus = onFocus
        if view.tick != focusTick {
            view.tick = focusTick
            if active { DispatchQueue.main.async { [weak view] in if let v = view { v.window?.makeFirstResponder(v) } } }
        }
    }
}

/// The section's way to the catcher's view (a reference, so it is the same across redraws).
final class WaitingKeyLink {
    weak var view: WaitingKeyView?
    /// The list has the keyboard right now: the view is first responder in a window that is key and on screen.
    var live: Bool { view?.isLive == true }
}

/// The catcher's AppKit view (public only so the checks can drive it offscreen with events they build themselves, in a window that is
/// never shown). It draws nothing and takes no click.
public final class WaitingKeyView: NSView {
    public var active = false
    public var onKey: (WaitingKey) -> Bool = { _ in false }
    /// ⌘ or ↩ came up, the list lost the keyboard, or its window stopped being key or visible: a held chord is over.
    public var onRelease: () -> Void = {}
    public var onFocus: (Bool) -> Void = { _ in }
    /// Whether the D key is down (the system's state; a check passes its own).
    public var dIsDown: () -> Bool = waitingDIsDown
    var tick = 0
    private var observers: [Any] = []

    public override var acceptsFirstResponder: Bool { active }
    public override func becomeFirstResponder() -> Bool { onFocus(true); return super.becomeFirstResponder() }
    public override func resignFirstResponder() -> Bool { onFocus(false); onRelease(); return super.resignFirstResponder() }
    public override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The list has the keyboard for a held chord: open, first responder, and its window key and on screen.
    public var isLive: Bool { active && window?.firstResponder === self && window?.isKeyWindow == true && window?.isVisible == true }

    /// A window that stops being key (another app, a click elsewhere, ⌘W hiding it), is minimised, closed or covered ends a held chord: the
    /// first responder doesn't change then, so resignFirstResponder isn't called.
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
        guard let w = window else { return }
        let center = NotificationCenter.default
        for name in [NSWindow.didResignKeyNotification, NSWindow.didMiniaturizeNotification, NSWindow.willCloseNotification] {
            observers.append(center.addObserver(forName: name, object: w, queue: nil) { [weak self] _ in self?.onRelease() })
        }
        observers.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: w, queue: nil) { [weak self, weak w] _ in
            if w?.occlusionState.contains(.visible) != true { self?.onRelease() }
        })
    }
    deinit { for o in observers { NotificationCenter.default.removeObserver(o) } }

    public override func keyDown(with event: NSEvent) {
        if active, let key = Self.key(event.keyCode, flags: event.modifierFlags, chars: event.charactersIgnoringModifiers) {
            // a held key does nothing again: only ↑ ↓ repeat (a held chord is timed by the clock, never by repeats)
            if !waitingKeyActs(key, isRepeat: event.isARepeat) { return }
            // ⌘D (hold to talk) is down: this Return is that chord's, never an Allow
            if (key == .allow || key == .deny) && dIsDown() { return }
            if onKey(key) { return }
        }
        super.keyDown(with: event)
    }
    /// ⌘↩ and ⌘⌫ are key equivalents: AppKit offers them to every view first, so the catcher takes them here, and only while it
    /// is the first responder (the field never gives them up to a list that does not have the keyboard).
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard active, event.type == .keyDown, window?.firstResponder === self,
              let key = Self.key(event.keyCode, flags: event.modifierFlags, chars: event.charactersIgnoringModifiers),
              key == .allow || key == .deny else { return super.performKeyEquivalent(with: event) }
        if waitingKeyActs(key, isRepeat: event.isARepeat), !dIsDown() { _ = onKey(key) }
        return true
    }
    public override func keyUp(with event: NSEvent) {
        if Self.returnCodes.contains(event.keyCode) { onRelease() }
        super.keyUp(with: event)
    }
    public override func flagsChanged(with event: NSEvent) {
        if !event.modifierFlags.contains(.command) { onRelease() }
        super.flagsChanged(with: event)
    }
    static let returnCodes: Set<UInt16> = [36, 76]

    /// Whether a key is S (Show all lines), by the layout's own letter, as the chat's shortcuts are: the character "s" on whatever key
    /// has it; on a layout without Latin letters (Cyrillic, say) the S key's place, code 1. With no character given, code 1.
    static func isShowAll(_ code: UInt16, _ chars: String?) -> Bool { isLetter("s", at: 1, code, chars) }
    /// Whether a key is C (Copy question), the same way: the letter c on any key, or the C key's place (code 8) on a layout without Latin letters.
    static func isCopy(_ code: UInt16, _ chars: String?) -> Bool { isLetter("c", at: 8, code, chars) }
    private static func isLetter(_ letter: String, at place: UInt16, _ code: UInt16, _ chars: String?) -> Bool {
        guard let c = chars?.lowercased(), c.unicodeScalars.count == 1, let u = c.unicodeScalars.first else { return code == place }
        if c == letter { return true }
        return !u.isASCII && u.properties.isAlphabetic && code == place
    }
    /// The digit 1 to 4 a key code is: the number row (18 19 20 21) and the keypad (83 84 85 86), by key code on every layout. The chat's own
    /// digits are ⌘ and ⌃ digits (Sources/DigitKeys.swift); a bare digit is nothing of the chat's, and with any modifier it is not this.
    static func digit(_ code: UInt16) -> Int? {
        switch code { case 18, 83: return 1; case 19, 84: return 2; case 20, 85: return 3; case 21, 86: return 4; default: return nil }
    }
    /// The key codes (kVK_UpArrow 126, kVK_DownArrow 125, kVK_Return 36, the keypad's Enter 76, kVK_Space 49, kVK_Escape 53,
    /// kVK_Delete 51 the backspace key); S by `isShowAll`. Return, Space, the arrows and Esc keep ⇧ allowed as before; S and ⌫ take no
    /// modifier; ⌘↩ Allow and ⌘⌫ Deny take exactly ⌘ (not ⌥ ⌃ ⇧).
    static func key(_ code: UInt16, flags: NSEvent.ModifierFlags = [], chars: String? = nil) -> WaitingKey? {
        let mods = flags.intersection([.command, .option, .control, .shift])
        if mods == [.command] {
            switch code {
            case 36, 76: return .allow
            case 51: return .deny
            default: return nil
            }
        }
        if !mods.intersection([.command, .option, .control]).isEmpty { return nil }
        if mods.isEmpty && isShowAll(code, chars) { return .showAll }
        // a session's question: 1 to 4, Tab and C, with no modifier at all (⇧1 is "!", ⌘1 and ⌃1 are the chat's)
        if mods.isEmpty {
            if let d = digit(code) { return .pick(d) }
            if code == 48 { return .nextQuestion }
            if isCopy(code, chars) { return .copy }
        }
        switch code {
        case 126: return .up
        case 125: return .down
        case 36, 76: return .open
        case 49: return .toggle
        case 53: return .escape
        case 51: return mods.isEmpty ? .clear : nil
        default: return nil
        }
    }
}

/// The key codes the list reads, for the checks (the same table the catcher uses); `chars` is the key's character without modifiers.
public func waitingKey(forKeyCode code: UInt16, flags: NSEvent.ModifierFlags = [], chars: String? = nil) -> WaitingKey? { WaitingKeyView.key(code, flags: flags, chars: chars) }

/// Whether ⌘ and ↩ are both still down right now (the system's own state, read without an event): the held chord's clock asks it, since
/// a key-up with ⌘ down is not always delivered. A check passes its own answer instead.
public func waitingChordIsDown() -> Bool {
    NSEvent.modifierFlags.contains(.command) && !waitingDIsDown()
        && (CGEventSource.keyState(.combinedSessionState, key: 36) || CGEventSource.keyState(.combinedSessionState, key: 76))
}

/// Whether the D key is down (key code 2, the US layout's place of D): ⌘D held is hold-to-talk, and a Return pressed meanwhile arrives
/// as ⌘↩, which must never Allow. The chat's own hold-to-talk hook, which runs before any view, is the guard on every layout; this is
/// a second one where the D key is where the US layout has it.
func waitingDIsDown() -> Bool { CGEventSource.keyState(.combinedSessionState, key: 2) }

/// The held Allow's clock: it exists only while ⌘↩ is held on a warned request, and calls `step` about thirty times a second.
struct WaitingHoldClock: View {
    let step: (Date) -> Void
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            Color.clear.frame(width: 0, height: 0).onChange(of: context.date) { step($0) }
        }
    }
}

/// A key's label with its hint: "Allow ⌘↩", "Open ↩" (the hint a little smaller and quieter than the words).
struct WaitingKeyLabel: View {
    let title: String
    var hint: String?
    var body: some View {
        HStack(spacing: hint == nil ? 0 : 3) {
            Text(title)
            if let hint { Text(hint).font(.system(size: 10, weight: .medium)).opacity(0.65) }
        }
        .fixedSize()
    }
}

/// The hint line under the list: only the keys that work now ("⌘↩ Allow  ⌘⌫ Deny  ↩ Open session  Space close request  Esc close list").
struct WaitingHintLine: View {
    let items: [WaitingHintItem]
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(WaitingStyle.rule).frame(height: 1)
            // (in an overlay: the line never asks for more width than the list has; what doesn't fit is cut at the edge)
            Color.clear.frame(maxWidth: .infinity).frame(height: 30)
                .overlay(alignment: .leading) {
                    HStack(spacing: 11) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(spacing: 5) {
                                Text(item.key).font(.system(size: 11, design: .monospaced)).foregroundColor(QCColor.soft)
                                    .padding(.horizontal, 4).background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.10)))
                                Text(item.words).font(.system(size: 11.5)).foregroundColor(QCColor.muted)
                            }
                            .lineLimit(1).fixedSize()
                        }
                    }
                    .padding(.horizontal, WaitingMetrics.rowInset)
                }
                .clipped()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Keys: " + items.map { "\($0.key) \($0.words)" }.joined(separator: ", "))
        }
    }
}

/// The fill that runs across a held Allow, left to right, in the key's own shape.
struct WaitingHoldFill: View {
    let fraction: Double
    var body: some View {
        GeometryReader { g in
            Rectangle().fill(Color.white.opacity(0.22)).frame(width: g.size.width * CGFloat(min(1, max(0, fraction))))
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
