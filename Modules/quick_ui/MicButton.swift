// The UI module (Modules/quick_ui): the mic button just left of Send, Send's size. It takes the state the app shows and what a
// click does, nothing else: no model, no Dictation, no microphone.

import SwiftUI

/// What the mic button shows of voice input: `off`; `starting` (asked for, not listening yet); `on` (listening).
public enum QCMicState: Equatable { case off, starting, on }

/// The mic button. At rest a soft `mic`; after a click, until listening starts, a still `mic` in a paler clay on a paler
/// warm fill ("Starting Dictation…": a click cancels); once it listens a `mic.fill` in Claude's clay on a warm fill, "Stop
/// dictation". A control: a press never moves the window.
public struct QCMicButton: View {
    let state: QCMicState
    let action: () -> Void
    @State private var hover = false

    public init(state: QCMicState, action: @escaping () -> Void) {
        self.state = state
        self.action = action
    }

    public var body: some View {
        let on = state == .on, starting = state == .starting
        Button(action: action) {
            Image(systemName: on ? "mic.fill" : "mic").font(.system(size: 13, weight: .medium))
                .frame(width: QCSpace.row, height: QCSpace.row)
                .foregroundColor(on ? QCColor.accent : starting ? QCColor.accent.opacity(0.55) : hover ? QCColor.text : QCColor.muted)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(on ? QCColor.accent.opacity(0.18) : starting ? QCColor.accent.opacity(0.08) : hover ? QCColor.hover : .clear))
                .qcControl()
        }
        .buttonStyle(.plain)
        .help(on ? "Stop dictation (⌘D)" : starting ? "Starting Dictation…" : "Dictate (⌘D)")
        .onHover { hover = $0 }
        .accessibilityLabel(on ? "Stop dictation" : starting ? "Starting dictation" : "Dictate")
    }
}
