// The UI module (Modules/quick_ui): the key codes the panel and its digit keys are matched by. A key code is the key's place on the keyboard,
// whatever the layout. They are Carbon's kVK_ constants (HIToolbox/Events.h), written out: the module imports no Carbon.

enum QCKeyCode {
    static let a = 0x00, d = 0x02, f = 0x03, g = 0x05, z = 0x06, x = 0x07, c = 0x08, v = 0x09, w = 0x0D, j = 0x26, n = 0x2D
    static let leftBracket = 0x21, rightBracket = 0x1E
    static let escape = 0x35, home = 0x73, pageUp = 0x74, end = 0x77, pageDown = 0x79
    /// The number row and the keypad, 0 to 9.
    static let row = [0x1D, 0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A, 0x1C, 0x19]
    static let keypad = [0x52, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5B, 0x5C]
}
