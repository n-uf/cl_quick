// Waiting on you, "Ask Claude" on a row: the row's context goes into the quick chat as a quoted block (secrets masked, in memory
// only) with a ready question, and is sent as the next message of the chat, through the chat's own model API (the field and
// send(), as Return does). It goes through the chat's own account and profile, not the row's session's: the chat says what it
// sends.

import Foundation
import quick_ui

enum WaitingAskOutcome: Equatable {
    /// Sent as a message of the chat.
    case sent
    /// The field held a draft, pictures or files: the block went into it after what was there, nothing was sent.
    case putInField
    /// Nothing to quote.
    case nothing
}

extension QuickChatModel {
    /// The row's context and its ready question, as the chat's next message. A draft in the field is never sent by this: the block
    /// is added to it and the person sends.
    @discardableResult
    func askAboutWaiting(_ row: WaitingRowValue) -> WaitingAskOutcome {
        guard let context = WaitingAskText.context(row) else { return .nothing }
        let question = WaitingAskText.question(for: row.kind)
        let draft = field.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.isEmpty, images.isEmpty, files.isEmpty, preparing == 0 {
            field = QCQuickText.quote(context) + "\n\n" + question
            send()
            return .sent
        }
        field = QCQuickText.draft(context, after: field) + question
        focusTick += 1
        return .putInField
    }
}
