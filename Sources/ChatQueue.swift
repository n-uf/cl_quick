import SwiftUI
import cl_quick_ui

// A message sent while an answer runs (or a limit holds the account, or its pictures are still being read): it is in the
// chat at once as the user's bubble, tagged "Queued", with a ✕ to take it back out. The model asks it in its turn
// (QuickChatModel.pumpQueue); it is a normal turn from then on. Memory only.

/// A queued message: the user's bubble as a turn shows it, and under it a muted "Queued" and the ✕. No animation.
struct QCQueuedView: View {
    let message: QCQueuedMessage
    let first: Bool
    @ObservedObject var model: QuickChatModel

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            VStack(alignment: .trailing, spacing: 6) {
                if !message.images.isEmpty || !message.files.isEmpty { QCSentAttachments(images: message.images, files: message.files) }
                if message.hasText {
                    QCSentText.text(message.question, images: message.images)
                        .font(.system(size: 14))
                        .lineSpacing(3)
                        .foregroundColor(QCColor.text)
                        .qcSelectable(QCSentText.selectable(message.question))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(QCColor.bubble))
                }
                HStack(spacing: 0) {
                    Text(model.queueHeld ? "Held · send or Retry to go on" : message.isReady ? "Queued" : "Queued · reading pictures")
                        .font(.system(size: 11.5)).foregroundColor(QCColor.muted).lineLimit(1)
                    QCIconButton(symbol: "xmark", help: "Take it back out", small: true, size: 20,
                                 label: "Remove this queued message") { model.removeQueued(message.id) }
                }
            }
        }
        .padding(.top, first ? 0 : 12)
    }
}
