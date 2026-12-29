// The UI module (Modules/quick_ui): the chat's colours on each face (Settings ▸ General ▸ Face). Std is Claude's warm dark, Black the same
// print on deep black, Silver dark print on light silver; with Increase contrast each takes stronger outlines and print. A view reads the
// palette from the environment (`qc`, from cl_ui's face), an AppKit view is handed it by the SwiftUI view around it.
// Checks/bars holds every printed colour to 4.5 : 1 on the grounds it is printed on.

import AppKit
import ProfileCore
import SwiftUI
import cl_ui

/// The chat's colours on one face. `qc.text` is a SwiftUI colour; `qc.ink.text` the same as a value (AppKit, contrast).
/// A class, made once per face and contrast, so that a view holds a reference: held inline, the values would be copied field by
/// field into every view's code (as cl_ui's FaceTheme says of its own).
public final class QCPalette: Equatable, Sendable {
    public struct Ink: Sendable {
        // grounds (opaque)
        /// The chat window, and behind it: the field box and the bar; the control group, the small cards and bars.
        public var window, surface, raised: TokenColor
        /// A message of the person's; the same while it is lit (scrolled to), and an answer that is.
        public var bubble, lit: TokenColor
        /// A code block, and an opened request.
        public var code: TokenColor
        /// The header's capsule of keys, and a key in it under the pointer and pressed.
        public var capsule, keyHover, keyPress: TokenColor
        // print
        public var text, soft, muted, codeText, inlineCode: TokenColor
        /// The accent where it is words.
        public var accentText: TokenColor
        /// A step control that uses the limits faster, and faster still.
        public var warm, warmer: TokenColor
        // lights, fills and lines
        public var line, accent, ember, send, hover, danger, amber, attention, green: TokenColor
        /// A mark on an accent fill.
        public var onAccent: TokenColor
        /// A quiet box's fill and a thin rule in the Waiting list.
        public var tint, rule: TokenColor
        /// What a see-through wash is made of, and what an outline that is white on the dark faces is made of.
        public var washInk, shineInk: TokenColor
        /// The fill behind the chosen side of a two-way switch: its words stay clear on it, with Increase contrast too.
        public var selected: TokenColor
        /// Quiet print on the Waiting list, whose rows lie under two washes (the list's tint and a lit row's).
        public var quiet: TokenColor
        /// The outline of an unchosen radio or checkbox mark.
        public var markLine: TokenColor
    }

    /// How strong a lit or opened row of the Waiting list is washed.
    public static let rowWash = 0.06

    public let ink: Ink
    private let theme: FaceTheme
    public var face: Face { theme.face }
    public var highContrast: Bool { theme.highContrast }
    public var light: Bool { theme.face.isLight }

    // the inks as SwiftUI reads them (each one's meaning is in Ink)
    public let window, surface: Color
    let raised, bubble, lit, code, capsule, keyHover, keyPress: Color
    let text, soft, muted, codeText, inlineCode, accentText, warm, warmer: Color
    let line, accent, ember, send, hover, danger, amber, attention, green, onAccent, tint, rule: Color
    let selected, quiet, markLine: Color

    public static func == (a: QCPalette, b: QCPalette) -> Bool { a.face == b.face && a.highContrast == b.highContrast }

    /// A see-through fill behind words (a lit row, a quiet box): as faint with Increase contrast, so that the words on it stay clear.
    public func wash(_ a: Double) -> Color { ink.washInk.opacity(a).color }
    /// An outline or a key's plate, white on the dark faces and black on Silver: twice as strong with Increase contrast.
    public func shine(_ a: Double) -> Color { ink.shineInk.opacity(highContrast ? min(1, a * 2) : a).color }

    /// A level as words and bars show it: the level colours as they are on the dark faces, the face's own inks where those would be faint.
    public func level(_ tone: LevelTone) -> Color {
        light || highContrast ? theme.ink.level(tone).color : Color(nsColor: LevelInk.color(tone))
    }
    /// A share's colour (ProfileCore's level rule), for numbers that are the account's now.
    public func share(_ p: Double?) -> Color { level(LevelTone(Level.of(p, stale: false))) }

    /// A level as words print it: on the dark faces the grey and the reds are lightened, as the bars' own are faint as print.
    public func levelText(_ tone: LevelTone) -> TokenColor {
        if light || highContrast { return theme.ink.level(tone) }
        switch tone {
        case .grey: return .hex(0x9CA3AF)
        case .red: return .hex(0xF87171)
        case .crimson: return .hex(0xF77186)
        case .green, .amber: return LevelPalette.color(tone)
        }
    }
    /// A share's colour where it is words.
    public func shareText(_ p: Double?) -> Color { levelText(LevelTone(Level.of(p, stale: false))).color }

    // MARK: the faces

    private static let all: [QCPalette] = Face.allCases.flatMap { f in [false, true].map { QCPalette(FaceTheme.of(f, highContrast: $0)) } }
    public static func of(_ face: Face, highContrast: Bool = false) -> QCPalette {
        all.first { $0.face == face && $0.highContrast == highContrast }!     // (one of each, made once)
    }
    public static func of(_ theme: FaceTheme) -> QCPalette { of(theme.face, highContrast: theme.highContrast) }
    public static let std = of(.std)
    /// The picture viewer's lightbox is a dark stage on every face (a picture is judged against dark): Black's on Black, else Std's.
    public static func stage(_ face: Face, highContrast: Bool = false) -> QCPalette { of(face == .black ? .black : .std, highContrast: highContrast) }

    public init(_ theme: FaceTheme) {
        self.theme = theme
        let i: Ink
        switch theme.face {
        case .std, .black: i = Self.dark(theme)
        case .silver: i = Self.silver(theme)
        }
        ink = i
        window = i.window.color; surface = i.surface.color; raised = i.raised.color; bubble = i.bubble.color; lit = i.lit.color
        code = i.code.color; capsule = i.capsule.color; keyHover = i.keyHover.color; keyPress = i.keyPress.color
        text = i.text.color; soft = i.soft.color; muted = i.muted.color; codeText = i.codeText.color; inlineCode = i.inlineCode.color
        accentText = i.accentText.color; warm = i.warm.color; warmer = i.warmer.color
        line = i.line.color; accent = i.accent.color; ember = i.ember.color; send = i.send.color; hover = i.hover.color
        danger = i.danger.color; amber = i.amber.color; attention = i.attention.color; green = i.green.color
        onAccent = i.onAccent.color; tint = i.tint.color; rule = i.rule.color
        selected = i.selected.color; quiet = i.quiet.color; markLine = i.markLine.color
    }

    private static func dark(_ theme: FaceTheme) -> Ink {
        let black = theme.face == .black, f = theme.ink
        func h(_ v: UInt32, _ a: Double = 1) -> TokenColor { .hex(v, a) }
        var i = Ink(
            window: h(QCHex.window), surface: h(QCHex.surface), raised: h(0x2B2B29), bubble: h(QCHex.bubble), lit: h(0x4A4945),
            code: h(QCHex.code), capsule: h(0x1C1C1A), keyHover: h(0x4A4944), keyPress: h(0x3A3935),
            text: h(QCHex.text), soft: h(0xC2C0B6), muted: h(QCHex.muted), codeText: h(QCHex.codeText), inlineCode: h(0xF0B39A),
            accentText: h(0xE08464), warm: h(0xF1C3AE), warmer: h(0xFFDCCB),
            line: h(0xDEDCD1, 0.16), accent: h(QCHex.accent), ember: h(0xE8875F), send: h(0xC6613F), hover: h(0xFAF9F5, 0.07),
            danger: h(0xEB445B), amber: h(0xFFB84D), attention: h(0xFF9F0A), green: h(0x30D158), onAccent: .white,
            tint: h(0xFAF9F5, 0.06), rule: h(0xDEDCD1, 0.10), washInk: h(0xFAF9F5), shineInk: .white,
            selected: h(0xDEDCD1, 0.16), quiet: h(0xB8B6AD), markLine: .white(theme.highContrast ? 0.70 : 0.35))
        if black {
            i.window = h(0x09090A); i.surface = h(0x141415); i.raised = h(0x19191B); i.bubble = h(0x1E1E20); i.lit = h(0x3A3936)
            i.code = h(0x0F0F10); i.capsule = h(0x000000); i.keyHover = h(0x343437); i.keyPress = h(0x27272A); i.line = h(0xDEDCD1, 0.18)
            i.selected = i.line; i.quiet = i.muted
        }
        guard theme.highContrast else { return i }
        i.window = h(black ? 0x000000 : 0x1B1B1A); i.surface = h(black ? 0x0C0C0D : 0x242423); i.raised = h(black ? 0x0C0C0D : 0x1E1E1D)
        i.bubble = h(black ? 0x171718 : 0x000000); i.code = h(black ? 0x050506 : 0x0F0F0E); i.capsule = h(0x000000)
        i.text = f.text; i.soft = f.soft; i.muted = f.muted; i.codeText = f.text; i.inlineCode = h(0xFFC8AD); i.accentText = f.link
        i.warm = h(0xFFD0BC); i.warmer = h(0xFFE6DB); i.line = f.hairline; i.accent = h(0xE8875F); i.ember = h(0xFFA274)
        i.send = h(0xB4532F); i.hover = h(0xFAF9F5, 0.14); i.danger = f.danger; i.amber = f.caution; i.attention = h(0xFFB340)
        i.green = f.ok; i.onAccent = .black; i.rule = .white(0.35)
        i.selected = h(black ? 0x4A4944 : 0x55544F); i.quiet = f.muted
        return i
    }

    private static func silver(_ theme: FaceTheme) -> Ink {
        let f = theme.ink, strong = theme.highContrast
        func h(_ v: UInt32) -> TokenColor { .hex(v) }
        return Ink(
            window: h(strong ? 0xECEDEE : 0xE4E5E7), surface: h(strong ? 0xFFFFFF : 0xF4F5F6), raised: h(0xFFFFFF), bubble: h(0xFFFFFF),
            lit: h(strong ? 0xFFE0CC : 0xFFE6D6), code: h(strong ? 0xFFFFFF : 0xFBFCFC), capsule: h(strong ? 0xDCDDDF : 0xD3D5D7),
            keyHover: h(strong ? 0xFFFFFF : 0xF4F5F6), keyPress: h(strong ? 0xC6C6C8 : 0xBEC0C3),
            text: f.text, soft: f.soft, muted: f.muted, codeText: f.text, inlineCode: f.link,
            accentText: h(strong ? 0x6E2A0A : 0x8F3714), warm: h(strong ? 0x6E2A0A : 0x7C3210), warmer: h(strong ? 0x4A1A00 : 0x5E2208),
            line: strong ? f.hairline : .black(0.17), accent: h(strong ? 0x8A3416 : 0xB0542F), ember: h(strong ? 0x8A3416 : 0xA4441F),
            send: h(strong ? 0x8F3A1A : 0xB0542F), hover: .black(strong ? 0.10 : 0.06), danger: f.danger, amber: f.caution,
            attention: h(strong ? 0x7A4000 : 0x864600), green: f.ok, onAccent: .white,
            tint: .black(0.04), rule: .black(strong ? 0.45 : 0.12), washInk: .black, shineInk: .black,
            selected: .black(strong ? 0.22 : 0.17), quiet: f.muted, markLine: .black(strong ? 0.84 : 0.42))
    }
}

extension EnvironmentValues {
    /// The chat's palette, by the face the view is in (Std outside one).
    var qc: QCPalette { QCPalette.of(face) }
}

/// One face fades into the next (at once with Reduce motion).
private struct QCFaceMotion: ViewModifier {
    @Environment(\.face) private var face
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View { content.animation(face.animation(.standard, reduceMotion: still), value: face.face) }
}

extension View {
    /// The chat's face for everything inside, with its light or dark scheme. `highContrast` nil: the person's Increase contrast setting
    /// (a picture or a check says it).
    public func qcFace(_ face: Face, highContrast: Bool? = nil) -> some View { modifier(QCFaceMotion()).face(face, highContrast: highContrast) }
}
