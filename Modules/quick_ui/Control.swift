// The UI module (Modules/quick_ui): what a control needs from its surroundings, so the capsule keys (CornerKey.swift) can live here. `qcRendering`
// is the environment flag a picture sets while drawing; `qcControl()` marks a view as a control. No state, no app types: the
// drag surface that sits behind a control stays in the app (Sources/DragSurface.swift) and finds a control by its mark view.

import AppKit
import SwiftUI

/// Set while drawing to a picture (`--render-quick-chat`): the field is drawn as text, the chat without a scroll view.
private struct QCRenderingKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    public var qcRendering: Bool {
        get { self[QCRenderingKey.self] }
        set { self[QCRenderingKey.self] = newValue }
    }
}

/// A control (a button, a picker, the address's hover zone): its whole frame takes the press, so no part of it, its
/// clear padding, the gaps between its glyphs and its rounded corners included, is left to the drag surface behind it
/// (a plain-style button otherwise takes the press only where it draws). An inert AppKit marker of its frame goes with
/// it (never hit, no tracking), so Checks/panel can prove no point of a control starts a move.
private struct QCControl: ViewModifier {
    @Environment(\.qcRendering) private var rendering
    func body(content: Content) -> some View {
        let shaped = content.contentShape(Rectangle())
        if rendering { shaped } else { shaped.background(QCControlMarkView.Mark()) }
    }
}

public final class QCControlMarkView: NSView {
    struct Mark: NSViewRepresentable {
        func makeNSView(context: Context) -> NSView { QCControlMarkView() }
        func updateNSView(_ view: NSView, context: Context) {}
    }
    public override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

extension View {
    /// This view is a control: all of its frame takes the press, never the drag surface behind it.
    public func qcControl() -> some View { modifier(QCControl()) }
}
