// The UI module (Modules/quick_ui): the capsule key. The header's New chat and Hide, and the picture viewer's keys, share one look: a glyph, soft
// at rest, a lighter fill under the pointer, a darker one pressed. Values and closures only; nothing of the app.

import SwiftUI

/// A button in the header's corner capsule (New chat "+", Hide "✕"): 28 × 28, both glyphs at one size and weight, soft
/// at rest, a lighter fill on hover and a darker one, slightly pressed in, while pressed. Its corners are the capsule's
/// (concentric with the window's).
struct QCCornerButton: View {
    let symbol: String
    let help: String
    /// "new" or "close": its name in a picture's hover ("header-hover-close", "header-press-new").
    let key: String
    /// A word in place of the symbol, `width` wide (the picture viewer's Cancel): the same height, text size and fills; its
    /// VoiceOver name is the word and the help is its hint.
    var title: String? = nil
    var width: CGFloat = QCSpace.row
    let action: () -> Void
    @State private var hover = false
    @Environment(\.qcCornerHover) private var picture

    init(symbol: String, help: String, key: String, title: String? = nil, width: CGFloat = QCSpace.row,
                action: @escaping () -> Void) {
        self.symbol = symbol; self.help = help; self.key = key; self.title = title; self.width = width; self.action = action
    }

    static let radius = QCSpace.corner - QCSpace.cornerInset
    /// The fills on Std (each face has its own: QCPalette.keyHover, keyPress).
    static let hoverFill = QCColor.hex(0x4A4944), pressFill = QCColor.hex(0x3A3935)
    /// The darker capsule the corner buttons sit in (the chat's header, and the picture viewer's ✕ in its strip), on Std: its corner is
    /// `radius`, the window's own less the inset.
    static let capsuleFill = QCColor.hex(0x1C1C1A)

    var body: some View {
        Button(action: action) {
            Group {
                if let title { Text(title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1) }
                else { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
            }
            .frame(width: width, height: QCSpace.row)
        }
        .buttonStyle(QCCornerKeyStyle(hover: hover || picture == "hover-" + key, pressed: picture == "press-" + key))
        .help(help)
        .onHover { hover = $0 }
        // VoiceOver: the name alone ("New chat"), the shortcut as the hint (a word key: the word, and the help as the hint)
        .accessibilityLabel(title ?? help.components(separatedBy: " (").first ?? help)
        .accessibilityHint(title != nil ? help : help.components(separatedBy: " (").dropFirst().first.map { String($0.dropLast()) } ?? "")
    }

}

/// The look of a corner key, shared by the chat's New chat and Hide (QCCornerButton) and the picture viewer's keys: the glyph
/// soft at rest and in the text colour under the pointer or pressed, the hover and press fills (QCCornerButton.hoverFill,
/// pressFill) in the key's rounded square (QCCornerButton.radius), pressed in to 92 %, the whole frame a control. `lit`: the
/// viewer's chosen tool, a white 14 % fill and a white glyph; `accent`: the viewer's drawing toggle while it is on, its glyph
/// in the accent colour and no fill at rest.
struct QCCornerKeyStyle: ButtonStyle {
    let hover: Bool
    let pressed: Bool
    var lit = false
    var accent = false

    init(hover: Bool, pressed: Bool, lit: Bool = false, accent: Bool = false) {
        self.hover = hover; self.pressed = pressed; self.lit = lit; self.accent = accent
    }

    @Environment(\.qc) private var qc

    /// The chosen tool's highlight: neutral white at 14 % (the picture viewer's dark stage).
    nonisolated static let litFill = Color.white.opacity(0.14)
    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed || pressed
        configuration.label
            .foregroundColor(accent ? qc.accent : lit ? Color.white : down || hover ? qc.text : qc.soft)
            .background(RoundedRectangle(cornerRadius: QCCornerButton.radius, style: .continuous)
                .fill(lit ? Self.litFill : down ? qc.keyPress : hover ? qc.keyHover : .clear))
            .scaleEffect(down ? 0.92 : 1)          // the glyph and its fill together, pressed in
            .contentShape(Rectangle())
            .qcControl()
    }
}

/// Set while drawing a picture: the pointer on a corner button ("hover-new", "hover-close") or pressing one
/// ("press-new", "press-close").
private struct QCCornerHoverKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    public var qcCornerHover: String? {
        get { self[QCCornerHoverKey.self] }
        set { self[QCCornerHoverKey.self] = newValue }
    }
}
