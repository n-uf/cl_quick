// ImageViews: a message's pictures and files handed to the views that show them (quick_ui's QCAttachRow over the field, QCSentAttachments
// in the chat): in the order they were attached, with the viewer a press on a picture opens and what the ✕ takes away.

import AppKit
import quick_ui

/// A picture or a file of a message, in the order they were attached.
enum QCAttachItem: Identifiable {
    case image(QCImage)
    case file(QCFile)
    var id: UUID { switch self { case .image(let i): return i.id; case .file(let f): return f.id } }
    var order: Int { switch self { case .image(let i): return i.order; case .file(let f): return f.order } }

    static func all(images: [QCImage], files: [QCFile]) -> [QCAttachItem] {
        let items = images.map { QCAttachItem.image($0) } + files.map { QCAttachItem.file($0) }
        return items.enumerated().sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }.map(\.element)
    }

    /// As a view shows it. A press on a picture opens it big (QCImageViewer): `edit` is told the picture drawn on when the viewer leaves
    /// it with strokes (nil: a sent picture, which can't be drawn on). `card`: a card over the field, which draws the larger picture it
    /// holds while it is in the field (QCImage.card); otherwise a small tile, which draws the small thumbnail.
    func shown(card: Bool = false, edit: ((UUID, QCImage?) -> QCEditResult)? = nil) -> QCAttachment {
        switch self {
        case .image(let img):
            let drawn = edit.map { edit in { (new: QCImage?) in edit(img.id, new) } }
            return QCAttachment(id: id, kind: .picture(QCPictureValue(image: { card ? img.card : img.thumbnail },
                                                                      open: { QCImageViewer.shared.show(img, edit: drawn) })))
        case .file(let f): return QCAttachment(id: id, kind: .file(QCFileValue(name: f.name, detail: f.detail, symbol: f.symbol)))
        }
    }
}

extension QCSentAttachments {
    /// A sent (or queued) message's pictures and files.
    init(images: [QCImage], files: [QCFile]) { self.init(items: QCAttachItem.all(images: images, files: files).map { $0.shown() }) }
}

extension QCAttachRow {
    /// The row on the message being written: it follows the model and the pictures' chips in the text (QCFieldAnchors), whose hover the
    /// cards share. `hovered`: the card the pointer starts on (a check's own: no pointer can be driven there).
    init(model: QuickChatModel, hovered: UUID? = nil) {
        let anchors = model.anchors
        let live = QCLive {
            QCAttachRowValue(items: QCAttachItem.all(images: model.images, files: model.files).map { $0.shown(card: true) { model.receiveDrawing($0, $1) } },
                             preparing: model.preparing, lit: anchors.lit)
        }
        self.init(live: live.follow(model).follow(anchors), hovered: hovered,
                  onHover: { if anchors.rowHover != $0 { anchors.rowHover = $0 } },
                  onRemove: { id in if model.images.contains(where: { $0.id == id }) { model.removeImage(id) } else { model.removeFile(id) } })
    }
}
