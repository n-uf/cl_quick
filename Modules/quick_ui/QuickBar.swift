// The UI module (Modules/quick_ui): the small bar over a selection in an answer (Explain, Shorter, Ask about this), and ⤢ in an html block's
// top row. What the actions do and where the bar goes are the app's (Sources/ChatQuick.swift, HTMLPreview.swift).

import SwiftUI

public enum QCQuickAction { case explain, shorter, ask }

/// The bar: three words, side by side, in one small outline. (QCFloat.show(bar:above:) puts it over the panel.)
public struct QCQuickBar: View {
    let run: (QCQuickAction) -> Void
    public static let height: CGFloat = 28

    public init(run: @escaping (QCQuickAction) -> Void) { self.run = run }

    public var body: some View {
        HStack(spacing: 0) {
            QCQuickPart(title: "Explain", help: "Explain this selection") { run(.explain) }
            Rectangle().fill(QCColor.line).frame(width: 1, height: 14)
            QCQuickPart(title: "Shorter", help: "Say this more briefly") { run(.shorter) }
            Rectangle().fill(QCColor.line).frame(width: 1, height: 14)
            QCQuickPart(title: "Ask about this", help: "Quote this in the field and ask") { run(.ask) }
        }
        .frame(height: Self.height)
        .fixedSize()
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(QCColor.hex(0x2B2B29)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(QCColor.line))
        .environment(\.colorScheme, .dark)
    }
}

private struct QCQuickPart: View {
    let title: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12.5, weight: .medium)).foregroundColor(hover ? QCColor.text : QCColor.soft).lineLimit(1)
                .padding(.horizontal, 10).frame(height: QCQuickBar.height)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? QCColor.hover : .clear).padding(2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .qcPointingHand()
        .help(help)
        .onHover { hover = $0 }
    }
}

/// ⤢ in an html block's top row, beside Copy (Copy's 24 pt target and hover): the block's page in the Preview window.
struct QCPreviewButton: View {
    let targets: QCStepTargets
    let open: () -> Void
    var body: some View {
        QCIconButton(symbol: "arrow.up.left.and.arrow.down.right", help: "Open the page in a window", small: true,
                     label: "Open the page in a window", action: open)
            .qcMark("preview", targets)
    }
}
