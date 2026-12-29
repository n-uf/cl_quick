// The UI module (Modules/quick_ui): find in chat as it is drawn. The bar over the top of the answers (a search field, "n of m", ▲ ▼, ✕),
// the matches painted into the texts (a soft background, the current one stronger), and the empty view behind the text with the
// current match, which asks the panel to bring its line into view. What is searched, and which match is the current one, is the app's
// (Sources/ChatFind.swift): it hands the marks down as values.

import AppKit
import SwiftUI

/// One piece of text in a turn: the message (block -1) or the sub-th text of an answer's block.
public struct QCSegKey: Hashable, Sendable {
    public var block: Int
    public var sub: Int
    public init(block: Int, sub: Int) { self.block = block; self.sub = sub }
}

/// What the view paints: a match, and whether it is the current one.
public struct QCFindRange: Equatable, Sendable {
    public var start: Int
    public var length: Int
    public var current: Bool
    public init(start: Int, length: Int, current: Bool) { self.start = start; self.length = length; self.current = current }
}

/// The current match is in this segment: it scrolls it into view once per token.
public struct QCFindReveal: Equatable, Sendable {
    public var key: QCSegKey
    public var utf16: Int
    public var token: Int
    public init(key: QCSegKey, utf16: Int, token: Int) { self.key = key; self.utf16 = utf16; self.token = token }
}

/// A turn's matches, as its views read them.
public struct QCFindMarks: Equatable, Sendable {
    public var ranges: [QCSegKey: [QCFindRange]] = [:]
    public var reveal: QCFindReveal? = nil
    public init() {}

    public func ranges(_ block: Int, _ sub: Int) -> [QCFindRange] { ranges[QCSegKey(block: block, sub: sub)] ?? [] }

    /// The reveal, for the segment that holds the current match (else nil).
    func reveal(_ block: Int, _ sub: Int) -> QCFindReveal? {
        guard let r = reveal, r.key == QCSegKey(block: block, sub: sub) else { return nil }
        return r
    }

    /// The utf16 length of a segment's text, for the segment that holds the current match (0 for the others: not worked out).
    func length(_ text: AttributedString, _ block: Int, _ sub: Int) -> Int {
        reveal(block, sub) == nil ? 0 : (String(text.characters) as NSString).length
    }

    /// The segment's text with its matches painted: a soft background, a stronger one (and dark text) for the current match.
    public func highlighted(_ text: AttributedString, _ block: Int, _ sub: Int) -> AttributedString {
        let rs = ranges(block, sub)
        guard !rs.isEmpty else { return text }
        var a = text
        let n = a.characters.count
        for r in rs where r.start >= 0 && r.length > 0 && r.start + r.length <= n {
            let s = a.characters.index(a.characters.startIndex, offsetBy: r.start)
            let e = a.characters.index(s, offsetBy: r.length)
            a[s..<e].backgroundColor = r.current ? QCFindColor.current : QCFindColor.match
            if r.current { a[s..<e].foregroundColor = QCFindColor.ink }
        }
        return a
    }
}

/// The painted matches read the same on every face: a clay wash, and dark words on the current one's salmon.
enum QCFindColor {
    static let match = QCColor.accent.opacity(0.30)
    static let current = QCColor.hex(0xE8A27F)
    static let ink = QCColor.bubble
}

// MARK: - The bar

/// What the bar shows now.
public struct QCFindValue {
    /// What is typed: as this value was read, and as it is when asked.
    let query: String
    let now: () -> String
    /// "3 of 12", "No matches", or nothing.
    let count: String
    /// There are matches to step through.
    let steps: Bool
    /// The latest request for the field to take the keyboard and select what it holds (FocusRouter).
    let focus: ChatFocusRequest
    public init(now: @escaping () -> String, count: String, steps: Bool, focus: ChatFocusRequest) {
        query = now(); self.now = now; self.count = count; self.steps = steps; self.focus = focus
    }
}

/// The find bar: a field, "n of m", ▲ ▼ and ✕, over the top of the answers (it never changes the window's size).
public struct QCFindBar: View {
    let find: QCFindValue
    let act: QCChatActions
    public static let height: CGFloat = 32
    @Environment(\.qc) private var qc

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundColor(qc.muted)
            // (the text is read as it is, not as it was when the bar was drawn: a key typed and deleted at once is both)
            QCFindField(text: Binding(get: { find.now() }, set: { [act] in act(.findType($0)) }), focus: find.focus,
                        onNext: { act(.findStep(1)) }, onPrevious: { act(.findStep(-1)) }, onClose: { act(.findEscape) })
                .frame(maxWidth: .infinity, minHeight: 20, maxHeight: 20)
            Text(find.count).font(.system(size: 11.5).monospacedDigit()).foregroundColor(qc.muted).lineLimit(1).fixedSize()
            QCIconButton(symbol: "chevron.up", help: "Previous match ⇧⌘G", small: true, label: "Previous match", enabled: find.steps) { act(.findStep(-1)) }
            QCIconButton(symbol: "chevron.down", help: "Next match ⌘G", small: true, label: "Next match", enabled: find.steps) { act(.findStep(1)) }
            QCIconButton(symbol: "xmark", help: "Close Esc", small: true, label: "Close find") { act(.findClose) }
        }
        .padding(.leading, 10).padding(.trailing, 4)
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(qc.raised))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(qc.line))
        .qcControl()
        .padding(.top, 6).padding(.horizontal, QCSpace.gap)
    }
}

/// The bar's search field: Return is the next match, ⇧Return the previous, Esc closes. (⌘G, ⇧⌘G and ⌘F are the panel's.)
struct QCFindField: NSViewRepresentable {
    @Binding var text: String
    let focus: ChatFocusRequest
    let onNext: () -> Void
    let onPrevious: () -> Void
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField()
        let font = NSFont.systemFont(ofSize: 13)
        f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = font
        tint(f, context.environment.qc)
        f.usesSingleLineMode = true
        f.lineBreakMode = .byClipping
        f.cell?.isScrollable = true
        f.delegate = context.coordinator
        f.stringValue = text
        return f
    }

    /// The field's words, placeholder and caret in the face's colours.
    private func tint(_ f: NSTextField, _ palette: QCPalette) {
        let ink = palette.ink
        f.textColor = ink.text.nsColor
        let font = f.font ?? .systemFont(ofSize: 13)
        f.placeholderAttributedString = NSAttributedString(string: "Find in chat", attributes: [.font: font, .foregroundColor: ink.muted.nsColor])
        (f.currentEditor() as? NSTextView)?.insertionPointColor = ink.accent.nsColor
    }

    func updateNSView(_ f: NSTextField, context: Context) {
        context.coordinator.parent = self
        let palette = context.environment.qc
        if context.coordinator.palette != palette { context.coordinator.palette = palette; tint(f, palette) }
        if f.stringValue != text { f.stringValue = text }
        if context.coordinator.served != focus {
            context.coordinator.served = focus
            DispatchQueue.main.async {
                guard let w = f.window else { return }
                w.makeFirstResponder(f)
                f.currentEditor()?.selectAll(nil)
                (f.currentEditor() as? NSTextView)?.insertionPointColor = palette.ink.accent.nsColor
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: QCFindField
        var served: ChatFocusRequest?
        /// The colours the field has now.
        var palette: QCPalette?
        init(_ p: QCFindField) { parent = p }

        func controlTextDidChange(_ n: Notification) {
            guard let f = n.object as? NSTextField, parent.text != f.stringValue else { return }
            parent.text = f.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            switch sel {
            case #selector(NSResponder.insertNewline(_:)):
                if textView.hasMarkedText() { return false }
                if control.window?.currentEvent?.modifierFlags.contains(.shift) == true { parent.onPrevious() } else { parent.onNext() }
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onClose()
                return true
            default:
                return false
            }
        }
    }
}

// MARK: - Reaching a match

/// Behind a text that holds the current match: once per token it asks the panel it is in to bring the match's line into view. An empty
/// view that takes no press.
struct QCFindAnchor: NSViewRepresentable {
    let reveal: QCFindReveal
    /// The text's length in utf16 units (the line lookup's own).
    let length: Int

    final class Marker: NSView {
        var done = 0
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Marker { Marker() }

    func updateNSView(_ v: Marker, context: Context) {
        guard reveal.token != v.done else { return }
        v.done = reveal.token
        let utf16 = reveal.utf16, length = length
        // after this pass's layout: the views have their places
        DispatchQueue.main.async { [weak v] in
            if let v { (v.window as? QuickChatPanel)?.onReveal(v, utf16, length) }
        }
    }
}

extension View {
    /// A text that may hold the current match: it tells the chat where it is when it does.
    func qcFindAnchor(_ reveal: QCFindReveal?, length: Int) -> some View {
        background {
            if let reveal { QCFindAnchor(reveal: reveal, length: length) }
        }
    }
}
