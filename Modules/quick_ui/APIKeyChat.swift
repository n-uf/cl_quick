// The UI module (Modules/quick_ui): what the chat window shows of the API key. The small "API key" tag on the header while a
// chat runs on the key, and the one quiet line a chat says about it ("This chat runs on the API key, as set for Work in
// Settings.", "Your plan's 5-hour limit is full. This chat goes on with the API key."). Values only.

import SwiftUI

/// The tag on the chat's header while the chat runs on the profile's API key.
struct QCKeyTag: View {
    let text: String

    init(text: String = "API key") { self.text = text }

    @Environment(\.qc) private var qc

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(qc.inlineCode)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 8).frame(height: 18)
            .background(Capsule().fill(qc.accent.opacity(qc.light ? 0.12 : 0.2)))
            .overlay(Capsule().strokeBorder(qc.accent.opacity(0.35)))
            .accessibilityLabel(text)
    }
}

/// A quiet line in the chat about the key: a small dot and plain words, in a faint box. It says what happened once and is not a
/// problem (the stop for a full limit is the other thing).
struct QCKeyNote: View {
    let text: String

    init(text: String) { self.text = text }

    @Environment(\.qc) private var qc

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(qc.accent).frame(width: 7, height: 7).padding(.top, 5)
            Text(text).font(.system(size: 12.5)).foregroundColor(qc.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(qc.wash(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(qc.wash(0.06)))
        .frame(maxWidth: .infinity)
    }
}
