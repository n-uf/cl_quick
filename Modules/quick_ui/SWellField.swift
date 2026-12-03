// The UI module (Modules/quick_ui): the settings window's text field in a recessed well. Moved from Sources/Style.swift as it was
// (renamed from SField: cl_ui's SField is a different field, a line that commits on Return). Values and bindings only.

import SwiftUI
import cl_ui

/// A text field in a recessed well. Offscreen pictures (`--render-settings`) can't draw macOS's field, so they get its
/// text or placeholder printed in the same well. (cl_ui's `SField` is another thing: a line field that commits on Return.)
public struct SWellField: View {
    let placeholder: String
    @Binding var text: String
    var width: CGFloat? = nil
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    var onCommit: () -> Void = {}
    @Environment(\.face) private var face
    /// Set while a picture of the settings is drawn.
    public static var drawing = false

    public init(placeholder: String, text: Binding<String>, width: CGFloat? = nil, size: CGFloat = 13,
                weight: Font.Weight = .regular, onCommit: @escaping () -> Void = {}) {
        self.placeholder = placeholder; self._text = text; self.width = width; self.size = size; self.weight = weight
        self.onCommit = onCommit
    }

    public var body: some View {
        Group {
            if Self.drawing {
                Text(text.isEmpty ? placeholder : text).foregroundStyle(text.isEmpty ? face.muted : face.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
