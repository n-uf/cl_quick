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
/// list or a row), asks `onKey` for ↑ ↓ Return Space Esc and lets every other key, and every key while the list is closed, go on to
/// the responder chain (the chat's field). It draws nothing and takes no click.
struct WaitingKeyCatcher: NSViewRepresentable {
    let active: Bool
    let focusTick: Int
    let onKey: (WaitingKey) -> Bool

    func makeNSView(context: Context) -> CatcherView { CatcherView() }
    func updateNSView(_ view: CatcherView, context: Context) {
        view.active = active
        view.onKey = onKey
        if view.tick != focusTick {
            view.tick = focusTick
            if active { DispatchQueue.main.async { [weak view] in if let v = view { v.window?.makeFirstResponder(v) } } }
        }
    }

    final class CatcherView: NSView {
        var active = false
        var onKey: (WaitingKey) -> Bool = { _ in false }
        var tick = 0
        override var acceptsFirstResponder: Bool { active }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func keyDown(with event: NSEvent) {
            if active, event.modifierFlags.intersection([.command, .option, .control]).isEmpty, let key = Self.key(event.keyCode), onKey(key) { return }
            super.keyDown(with: event)
        }
        /// The key codes (kVK_UpArrow 126, kVK_DownArrow 125, kVK_Return 36, the keypad's Enter 76, kVK_Space 49, kVK_Escape 53).
        static func key(_ code: UInt16) -> WaitingKey? {
            switch code {
            case 126: return .up
            case 125: return .down
            case 36, 76: return .open
            case 49: return .toggle
            case 53: return .escape
            default: return nil
            }
        }
    }
}

/// The key codes the list reads, for the checks (the same table the catcher uses).
public func waitingKey(forKeyCode code: UInt16) -> WaitingKey? { WaitingKeyCatcher.CatcherView.key(code) }
