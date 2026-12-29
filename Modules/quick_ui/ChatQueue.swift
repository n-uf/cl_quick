// The UI module (Modules/quick_ui): a message sent while an answer runs (or a limit holds the account, or its pictures are still being
// read): it is in the chat at once as the user's bubble, tagged "Queued", with a ✕ to take it back out. The app asks it in its turn
// (QuickChatModel.pumpQueue); it is a normal turn from then on.

import SwiftUI

/// A queued message: the user's bubble as a turn shows it, and under it a muted "Queued" (what it waits for) and the ✕. No animation.
struct QCQueuedView: View {
    let message: QCQueuedValue
    let first: Bool
    let act: QCChatActions
    @Environment(\.qc) private var qc

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            VStack(alignment: .trailing, spacing: 6) {
                if !message.attachments.isEmpty { QCSentAttachments(items: message.attachments) }
                if !message.words.isEmpty {
                    QCSentLine.text(message.words, palette: qc)
                        .font(.system(size: 14))
                        .lineSpacing(3)
                        .foregroundColor(qc.text)
                        .qcSelectable(message.selectable)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(qc.bubble))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(qc.light || qc.highContrast ? qc.line : .clear))
                }
                HStack(spacing: 0) {
                    Text(message.note)
                        .font(.system(size: 11.5)).foregroundColor(qc.muted).lineLimit(1)
                    QCIconButton(symbol: "xmark", help: "Take it back out", small: true, size: 20, label: "Remove this queued message") {
                        act(.unqueue(message.id))
                    }
                }
            }
        }
        .padding(.top, first ? 0 : 12)
    }
}
