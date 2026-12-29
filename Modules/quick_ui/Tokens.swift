// The UI module (Modules/quick_ui): the quick chat's colour and size tokens. Claude's own dark colours, and the spacing the bar and the chat
// window keep (diagrams/cl-quick-chat-design.html in the design notes). Values only: no state, no app types.
// What a view draws with is the face's palette (Palette.swift); this file needs no other module (Checks/codehighlight.sh reads it alone).

import SwiftUI

/// Claude's warm dark numbers, as 0xRRGGBB: the Std face's palette, and `QCColor`.
enum QCHex {
    static let window: UInt32 = 0x262624, surface: UInt32 = 0x30302E, bubble: UInt32 = 0x141413, code: UInt32 = 0x1F1E1D
    static let text: UInt32 = 0xFAF9F5, muted: UInt32 = 0x9C9A92, accent: UInt32 = 0xD97757, codeText: UInt32 = 0xE8E6DC
}

/// The Std face's colours by name, where no face is at hand (the checks).
public enum QCColor {
    public static func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
    }
    public static let window = hex(QCHex.window)
    public static let surface = hex(QCHex.surface)
    public static let bubble = hex(QCHex.bubble)
    public static let code = hex(QCHex.code)
    public static let text = hex(QCHex.text)
    public static let muted = hex(QCHex.muted)
    public static let accent = hex(QCHex.accent)
    public static let codeText = hex(QCHex.codeText)
}

/// The quick chat's spacing (diagrams/cl-quick-chat-design.html in the design notes): one outer gap that the header's
/// name, the answers and the field box all keep from the window's edges, and rows on a 4 pt grid.
enum QCSpace {
    /// The window's edge to the field box (left, right, bottom), to the header's meters and to the answers.
    static let gap: CGFloat = 10
    /// The window's corners, and the bar's (the bar is the field box on its own).
    static let corner: CGFloat = 20
    /// The field box inside the window: its corners and its padding (the field text and the controls start 12 in).
    static let boxCorner: CGFloat = 12
    static let boxPadding = EdgeInsets(top: 10, leading: 12, bottom: 8, trailing: 12)
    static let barPadding = EdgeInsets(top: 12, leading: 12, bottom: 10, trailing: 12)
    /// The header's height; its content is centred in it: its buttons' capsule (a row high) `cornerInset` from the top
    /// and from the right, the meters level with it.
    static let header: CGFloat = 46
    /// The header buttons' capsule in from the window's top and right edges, its corners concentric with the window's.
    static let cornerInset: CGFloat = 9
    /// A control (profile, model, thinking), Send, Stop and the header's buttons.
    static let row: CGFloat = 28
    /// A control's padding at either side; its text sits on the box's own padding, the hover fill reaches past it.
    static let keyPadding: CGFloat = 8
    static let keyCorner: CGFloat = 7
    /// The small buttons: an answer's Copy and Ask again, a code block's Copy.
    static let small: CGFloat = 24
}
