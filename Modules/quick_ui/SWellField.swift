// The UI module (Modules/quick_ui): the settings window's text field in a recessed well. Moved from Sources/Style.swift as it was
// (renamed from SField: cl_ui's SField is a different field, a line that commits on Return). Values and bindings only.

import SwiftUI
import cl_ui

/// A text field in a recessed well. Offscreen pictures (`--render-settings`) can't draw macOS's field, so they get its
/// text or placeholder printed in the same well. (cl_ui's `SField` and `WellField` are another thing: they commit on Return alone. This one
/// commits also when the typing leaves it, so a profile renamed and clicked away from keeps its new name.)
public struct SWellField: View {
    let placeholder: String
    @Binding var text: String
    var width: CGFloat? = nil
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    /// What is typed is drawn as dots (a key being pasted).
    var secure = false
    var onCommit: () -> Void = {}
    @Environment(\.face) private var face
    /// Set while a picture of the settings is drawn.
    public static var drawing = false

    public init(placeholder: String, text: Binding<String>, width: CGFloat? = nil, size: CGFloat = 13,
                weight: Font.Weight = .regular, secure: Bool = false, onCommit: @escaping () -> Void = {}) {
        self.placeholder = placeholder; self._text = text; self.width = width; self.size = size; self.weight = weight
        self.secure = secure; self.onCommit = onCommit
    }

    public var body: some View {
        Group {
            if Self.drawing {
                Text(text.isEmpty ? placeholder : secure ? String(repeating: "•", count: text.count) : text)
                    .foregroundStyle(text.isEmpty ? face.muted : face.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if secure {
                SecureField(placeholder, text: $text, onCommit: onCommit).textFieldStyle(.plain)
            } else {
                TextField(placeholder, text: $text, onCommit: onCommit).textFieldStyle(.plain)
            }
        }
        .font(.system(size: size, weight: weight))
        .padding(.horizontal, 7).frame(height: size + 13)
        .frame(width: width)
        .background(WellShape(well: face.win, radius: 4))
    }
}
