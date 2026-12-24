// The UI module (Modules/quick_ui): a message sent while an answer runs (or a limit holds the account, or its pictures are still being
// read): it is in the chat at once as the user's bubble, tagged "Queued", with a ✕ to take it back out. The app asks it in its turn
// (QuickChatModel.pumpQueue); it is a normal turn from then on.

import SwiftUI

/// A queued message: the user's bubble as a turn shows it, and under it a muted "Queued" and the ✕. No animation.
public struct QCQueuedView: View {
    let attachments: QCSentAttachments?
    let words: Text?
    let selectable: Bool
    let note: String
    let first: Bool
    let keys: QCIconKeys
    let remove: () -> Void

    /// `attachments` and `words`: nil when it has none. `note`: what it waits for.
    public init(attachments: QCSentAttachments?, words: Text?, selectable: Bool, note: String, first: Bool, keys: QCIconKeys, remove: @escaping () -> Void) {
        self.attachments = attachments; self.words = words; self.selectable = selectable; self.note = note; self.first = first
        self.keys = keys; self.remove = remove
    }

    public var body: some View {
        HStack {
            Spacer(minLength: 56)
            VStack(alignment: .trailing, spacing: 6) {
                if let attachments { attachments }
                if let words {
                    words
                        .font(.system(size: 14))
                        .lineSpacing(3)
                        .foregroundColor(QCColor.text)
                        .qcSelectable(selectable)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(QCColor.bubble))
                }
                HStack(spacing: 0) {
                    Text(note)
                        .font(.system(size: 11.5)).foregroundColor(QCColor.muted).lineLimit(1)
                    keys.key(QCIconKey(symbol: "xmark", help: "Take it back out", small: true, size: 20,
                                       label: "Remove this queued message", action: remove))
                }
            }
        }
        .padding(.top, first ? 0 : 12)
    }
}
