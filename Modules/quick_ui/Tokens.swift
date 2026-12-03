// The UI module (Modules/quick_ui): the quick chat's colour and size tokens. Claude's own dark colours, and the spacing the bar and the chat
// window keep (diagrams/cl-quick-chat-design.html in the design notes). Values only: no state, no app types.

import SwiftUI

/// Claude's dark colours.
public enum QCColor {
    public static func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
    }
    public static let window = hex(0x262624)
    public static let surface = hex(0x30302E)
    public static let bubble = hex(0x141413)
    /// A message's bubble while it is lit (scrolled to with ▲ ▼): lighter than the window behind it.
    public static let lit = hex(0x4A4945)
    public static let code = hex(0x1F1E1D)
    public static let line = hex(0xDEDCD1, 0.16)
    public static let text = hex(0xFAF9F5)
    public static let soft = hex(0xC2C0B6)
    public static let muted = hex(0x9C9A92)
    public static let accent = hex(0xD97757)
    /// The steps that use the limits faster (Fable, Extra, Max): their bars, and the warm control's edge.
    public static let ember = hex(0xE8875F)
    public static let send = hex(0xC6613F)
    public static let hover = hex(0xFAF9F5, 0.07)
    public static let inlineCode = hex(0xF0B39A)
    public static let codeText = hex(0xE8E6DC)
    public static let crimson = hex(0xEB445B)
}

/// The quick chat's spacing (diagrams/cl-quick-chat-design.html in the design notes): one outer gap that the header's
/// name, the answers and the field box all keep from the window's edges, and rows on a 4 pt grid.
public enum QCSpace {
    /// The window's edge to the field box (left, right, bottom), to the header's meters and to the answers.
    public static let gap: CGFloat = 10
    /// The window's corners, and the bar's (the bar is the field box on its own).
    public static let corner: CGFloat = 20
    /// The field box inside the window: its corners and its padding (the field text and the controls start 12 in).
    public static let boxCorner: CGFloat = 12
    public static let boxPadding = EdgeInsets(top: 10, leading: 12, bottom: 8, trailing: 12)
    public static let barPadding = EdgeInsets(top: 12, leading: 12, bottom: 10, trailing: 12)
    /// The header's height; its content is centred in it: its buttons' capsule (a row high) `cornerInset` from the top
    /// and from the right, the meters level with it.
    public static let header: CGFloat = 46
    /// The header buttons' capsule in from the window's top and right edges, its corners concentric with the window's.
    public static let cornerInset: CGFloat = 9
    /// A control (profile, model, thinking), Send, Stop and the header's buttons.
    public static let row: CGFloat = 28
    /// A control's padding at either side; its text sits on the box's own padding, the hover fill reaches past it.
    public static let keyPadding: CGFloat = 8
    public static let keyCorner: CGFloat = 7
    /// The small buttons: an answer's Copy and Ask again, a code block's Copy.
    public static let small: CGFloat = 24
}
