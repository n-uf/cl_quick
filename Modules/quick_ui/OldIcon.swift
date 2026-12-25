// The UI module (Modules/quick_ui): the age beside the menu bar icon when the numbers are old (docs/design/usage-pace-harmonize-sketch.html).
// The icon itself, the amber warning triangle, is cl_ui's StaleIcon.

import AppKit

@preconcurrency @MainActor public enum QCOldIcon {
    /// The age beside the icon, three characters wide (a no-break space pads "3h"), in a monospaced font so the menu bar does not shift
    /// as the age steps from "59m" to "1h" to "1d".
    public static func ageTitle(_ age: String) -> String { " " + age + String(repeating: "\u{00A0}", count: max(0, 3 - age.count)) }
    public static let ageFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)
}
