// ChatWiring: the chat's views that live in quick_ui, handed what they show and do. They take values and closures; this is where the
// app's model, its icon button and the marks its checks look at become those. (Each larger part wires its own view where its state is:
// ChatFind, ChatQuick, ImageViews, ImageViewer, Level.) No view is declared here.

import AddressPrivacy
import AppKit
import quick_ui

extension QCIconKeys {
    /// The app's icon button (QCIconButton).
    static let app = QCIconKeys { k in
        QCIconButton(symbol: k.symbol, help: k.help, small: k.small, size: k.size, label: k.label, enabled: k.enabled, action: k.action)
    }
}

extension QCMarks {
    /// The parts of the row the checks look at (QCStepTargets, as `qcMark` tells it).
    static let app = QCMarks(put: { QCStepTargets.shared.mark($0, $1, owner: $2) }, drop: { QCStepTargets.shared.unmark($0, owner: $1) })
}

extension QCQueuedView {
    /// A message waiting its turn in the chat's queue; its ✕ takes it out.
    init(message: QCQueuedMessage, first: Bool, model: QuickChatModel) {
        self.init(attachments: message.images.isEmpty && message.files.isEmpty ? nil : QCSentAttachments(images: message.images, files: message.files),
                  words: message.hasText ? QCSentText.text(message.question, images: message.images) : nil,
                  selectable: QCSentText.selectable(message.question),
                  note: model.queueHeld ? "Held · send or Retry to go on" : message.isReady ? "Queued" : "Queued · reading pictures",
                  first: first, keys: .app, remove: { model.removeQueued(message.id) })
    }
}

extension QCTableView {
    /// A table of an answer (QuickChatBlock.table), its cells read as every text of an answer is.
    init(header: [String], align: [QuickChatAlign], rows: [[String]], block: Int = 0, marks: QCFindMarks = QCFindMarks()) {
        self.init(header: header, align: align.map { $0 == .right ? Align.right : $0 == .center ? .center : .left }, rows: rows, block: block, marks: marks,
                  inline: { QCAnswer.inline($0) })
    }
}

// MARK: - The panel

extension QuickChatPanel: QCPanelWindow {
    /// (fit() stays out while the panel moves: what it skipped is retried.)
    func moveEnded() { (contentView as? QuickChatHostingView)?.onIntrinsicChange() }
    func pointerCutOff() { AddressPrivacy.shared.endHover() }
    func revealMatch(in anchor: NSView, utf16: Int, length: Int) { QuickChat.shared.model.scroll.revealMatch(in: anchor, utf16: utf16, length: length) }
}
extension QCFieldAreaView: QCIBeamView {}
extension QCTextView: QCIBeamView {}
