// The UI module (Modules/quick_ui): the Send key's face, and the lit outline of the field box while a key is held to talk. Values only.

import SwiftUI

public enum QCSendKeyWords {
    /// What the Send key says while ⌘D is held to talk: letting go will send.
    public static let releasing = "Release to send"
}

/// The face of the Send key. At rest the arrow, in Send's size (dimmed with nothing to send); while a key is held to talk a light
/// key that says Release to send, so the person sees that letting go will fire it.
public struct QCSendKey: View {
    let empty: Bool
    let releasing: Bool

    public init(empty: Bool, releasing: Bool) {
        self.empty = empty
        self.releasing = releasing
    }

    public var body: some View {
        if releasing {
            Text(QCSendKeyWords.releasing).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                .foregroundColor(QCColor.bubble)
                .padding(.horizontal, 10)
                .frame(height: QCSpace.row)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(QCColor.text))
                .qcControl()
        } else {
            Image(systemName: "arrow.up").font(.system(size: 13, weight: .semibold))
                .frame(width: QCSpace.row, height: QCSpace.row)
                .foregroundColor(empty ? QCColor.text.opacity(0.38) : .white)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(empty ? QCColor.text.opacity(0.1) : QCColor.send))
                .qcControl()
        }
    }
}

extension View {
    /// A lit hairline round the field box while a key is held to talk (it takes no press).
    public func qcHoldLit(_ on: Bool, corner: CGFloat) -> some View {
        overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(QCColor.accent.opacity(on ? 0.75 : 0), lineWidth: 1)
            .allowsHitTesting(false))
    }
}
