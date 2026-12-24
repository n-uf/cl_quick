// The UI module (Modules/quick_ui): an attached file's card over the field next to the pictures' cards (the same size and corners, so a
// row of pictures and files is one height whatever it holds), and its small chip in a sent message in the chat (44 pt high).

import SwiftUI

/// What a file's card and chip say.
public struct QCFileValue: Equatable {
    /// The file's name, as Finder has it.
    public var name: String
    /// Its page count or size.
    public var detail: String
    /// The SF Symbol of its kind.
    public var symbol: String
    public init(name: String, detail: String, symbol: String) { self.name = name; self.detail = detail; self.symbol = symbol }
}

/// One file: its symbol, its name (cut in the middle when long, so the extension stays) and under it its page count or
/// size. `card`: a square card of a picture's size over the field (symbol on top, the name on up to two lines, the
/// detail at the foot); otherwise a chip, narrower when the name is short, several sharing the row down to `minWidth`.
struct QCFileChip: View {
    let file: QCFileValue
    var card = false
    static let minWidth: CGFloat = 84
    static let maxWidth: CGFloat = 200

    var body: some View {
        if card { fileCard } else { chip }
    }

    private var fileCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: file.symbol).font(.system(size: 26, weight: .regular)).foregroundColor(QCColor.soft)
            Spacer(minLength: 6)
            Text(file.name).font(.system(size: 12, weight: .medium)).foregroundColor(QCColor.text)
                .lineLimit(2).truncationMode(.middle).multilineTextAlignment(.leading)
            Text(file.detail).font(.system(size: 11)).foregroundColor(QCColor.muted).lineLimit(1).padding(.top, 2)
        }
        .padding(12)
        .frame(width: QCAttachRow.tile, height: QCAttachRow.tile, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: QCAttachRow.corner, style: .continuous).fill(QCColor.hover))
        .overlay(RoundedRectangle(cornerRadius: QCAttachRow.corner, style: .continuous).strokeBorder(QCColor.line))
        .help(file.name)                      // the name is cut in the middle: the whole of it on hover
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Attached file \(file.name), \(file.detail)")
    }

    private var chip: some View {
        HStack(spacing: 8) {
            Image(systemName: file.symbol).font(.system(size: 17, weight: .regular)).foregroundColor(QCColor.soft).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name).font(.system(size: 12, weight: .medium)).foregroundColor(QCColor.text)
                    .lineLimit(1).truncationMode(.middle)
                Text(file.detail).font(.system(size: 11)).foregroundColor(QCColor.muted).lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .frame(minWidth: Self.minWidth, maxWidth: Self.maxWidth, minHeight: QCSentAttachments.side, maxHeight: QCSentAttachments.side, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(QCColor.hover))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(QCColor.line))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Attached file \(file.name), \(file.detail)")
    }
}
