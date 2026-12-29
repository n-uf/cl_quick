// The UI module (Modules/quick_ui): the Send key's face, and the lit outline of the field box while a key is held to talk. Values only.

import SwiftUI

enum QCSendKeyWords {
    /// What the Send key says while ⌘D is held to talk: letting go will send.
    static let releasing = "Release to send"
}

/// The face of the Send key. At rest the arrow, in Send's size (dimmed with nothing to send); while a key is held to talk a light
/// key that says Release to send, so the person sees that letting go will fire it.
struct QCSendKey: View {
    let empty: Bool
    let releasing: Bool

    init(empty: Bool, releasing: Bool) {
        self.empty = empty
        self.releasing = releasing
    }

    @Environment(\.qc) private var qc

    var body: some View {
        if releasing {
            Text(QCSendKeyWords.releasing).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                .foregroundColor(qc.bubble)
                .padding(.horizontal, 10)
                .frame(height: QCSpace.row)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(qc.text))
                .qcControl()
        } else {
            Image(systemName: "arrow.up").font(.system(size: 13, weight: .semibold))
                .frame(width: QCSpace.row, height: QCSpace.row)
                .foregroundColor(empty ? qc.text.opacity(0.38) : .white)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(empty ? qc.text.opacity(0.1) : qc.send))
                .qcControl()
        }
    }
}

/// An accent outline round a card, `opacity` strong (0: none); it takes no press.
struct QCAccentOutline: View {
    let corner: CGFloat
    let width: CGFloat
    let opacity: Double
    @Environment(\.qc) private var qc
    var body: some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(qc.accent.opacity(opacity), lineWidth: width).allowsHitTesting(false)
    }
}

extension View {
    /// A lit hairline round the field box while a key is held to talk (it takes no press).
    func qcHoldLit(_ on: Bool, corner: CGFloat) -> some View {
        overlay(QCAccentOutline(corner: corner, width: 1, opacity: on ? 0.75 : 0))
    }
}
