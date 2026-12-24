// The UI module (Modules/quick_ui): the attached images' cards over the field (each with a ✕ that shows while the pointer is over it),
// and a sent message's images in the chat. The row is one fixed height whatever it holds (one card or five, or the cards of images
// still being read): a card (112 pt) and the room above and beside it for the ✕ that sits half outside, so the bar grows
// once, when the first attachment comes, and never again as more are added; more cards than the width holds scroll sideways.

import AppKit
import SwiftUI

/// A picture to show: asked for as it is drawn (a card's larger picture is made only then), and what a press on it does.
public struct QCPictureValue {
    let image: () -> NSImage
    let open: () -> Void
    public init(image: @escaping () -> NSImage, open: @escaping () -> Void) { self.image = image; self.open = open }
}

/// A picture or a file of a message, as its card or chip shows it.
public struct QCAttachment: Identifiable {
    public enum Kind { case picture(QCPictureValue), file(QCFileValue) }
    public let id: UUID
    public let kind: Kind
    public init(id: UUID, kind: Kind) { self.id = id; self.kind = kind }
}

/// One picture: it is filled into a rounded square. A press opens the picture big (the app's viewer). A card over the field and a small
/// tile are the same view at another size (the app hands the card the larger picture).
struct QCImageTile: View {
    let picture: QCPictureValue
    var side: CGFloat = QCSentAttachments.side
    var corner: CGFloat = 8
    var body: some View {
        let tile = Image(nsImage: picture.image()).interpolation(.high).resizable().scaledToFill()
            .frame(width: side, height: side).clipped()
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(QCColor.line))
        Button(action: picture.open) { tile.qcControl() }
            .buttonStyle(.plain)
            .qcPointingHand()
            .help("Open")
            .accessibilityLabel("Open attached image")
    }
}

/// What the row shows now.
public struct QCAttachRowValue {
    /// The pictures and files, in the order they were attached.
    public var items: [QCAttachment]
    /// How many are still being read (a card each, with a spinner).
    public var preparing: Int
    /// The attachment that is lit: the pointer is on its card or on its chip in the text.
    public var lit: UUID?
    public init(items: [QCAttachment], preparing: Int, lit: UUID?) { self.items = items; self.preparing = preparing; self.lit = lit }
}

/// The pictures and files attached to the message being written, in a row of cards over the field; each can be removed
/// (the ✕ shows while the pointer is over its card, or the card has the keyboard; VoiceOver has the action "Remove" on the card
/// at any time). The row is the one place that knows which card is hovered, so a card that slides into a removed one's place
/// keeps the ✕ (the pointer has not moved).
public struct QCAttachRow: View {
    @ObservedObject private var live: QCLive<QCAttachRowValue>
    /// Told which card the pointer is on (nil: none): a card lights its picture's chip in the text, as the chip lights the card.
    private let onHover: (UUID?) -> Void
    private let onRemove: (UUID) -> Void
    @Environment(\.qcRendering) private var rendering
    /// The card the pointer is over, or its ✕ is.
    @State private var hovered: UUID?
    /// How many cards the scrolling row has seen (a card added is scrolled into view).
    @State private var seen = 0
    /// A view behind the row, in its space (top left origin): the window the row is in (its occlusion ends a hover) and, with
    /// the window's pointer, where the pointer is in the row.
    @State private var probe: NSView?
    /// Each card's frame in the row's space (QCAttachCard reports it): where a hover is looked for when the cards move under a
    /// pointer that did not.
    @State private var frames: [UUID: CGRect] = [:]
    /// A card's side: a picture's square, a file's card.
    static let tile: CGFloat = 112
    static let corner: CGFloat = 12
    static let gap: CGFloat = 8
    /// The ✕ sits on a card's top-right corner, half outside it: this much of it is above the card and to its right.
    static let overhang = QCRemoveImageButton.side / 2
    /// The row's one height: a card and the ✕'s upper half above it.
    static let height: CGFloat = tile + overhang

    /// `hovered`: the card the pointer starts on (a check's own: no pointer can be driven there).
    public init(live: QCLive<QCAttachRowValue>, hovered: UUID? = nil, onHover: @escaping (UUID?) -> Void, onRemove: @escaping (UUID) -> Void) {
        _live = ObservedObject(wrappedValue: live)
        self.onHover = onHover; self.onRemove = onRemove
        _hovered = State(initialValue: hovered)
    }

    private var items: [QCAttachment] { live.value.items }

    public var body: some View {
        if !live.value.items.isEmpty || live.value.preparing > 0 {
            Group {
                // a picture can't draw a scroll view (`--render-quick-chat`): its cards from the left
                if rendering { cards.frame(maxWidth: .infinity, alignment: .leading) }
                else {
                    // the cards as they are while they fit (the empty part of the row drags the panel, as the rest of the
                    // field box does), a sideways scroll when they don't
                    ViewThatFits(in: .horizontal) {
                        cards
                        scrolling
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(height: Self.height)
            .coordinateSpace(name: "qcAttachRow")
            .background { if !rendering { QCWindowProbe(view: $probe) } }          // (a picture can't draw an AppKit view)
            // the cards moved (a removal, a scroll, a card added) under a pointer that did not: the card under it is hovered now
            .onPreferenceChange(QCAttachFramesKey.self) { frames = $0; if hovered != nil { rehover() } }
            // the pointer on a card lights its chip in the text (the chip's own pointer is the field's: QCTextView.hoverChip)
            .onChange(of: hovered) { onHover($0) }
            .onAppear { if hovered != nil { onHover(hovered) } }
            .onDisappear { onHover(nil) }
            // the panel hidden or covered sends no mouse exit: no card stays hovered
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { note in
                if let w = probe?.window, (note.object as? NSWindow) === w { hovered = nil }
            }
        }
    }

    /// Where the pointer is in the row's space (top left origin); nil when it can't be told.
    private func pointerInRow() -> CGPoint? {
        if let p = QCAttachHover.pointer { return p }
        guard let p = probe, let w = p.window else { return nil }
        return p.convert(w.mouseLocationOutsideOfEventStream, from: nil)
    }

    /// The card under the pointer is the hovered one (none when it is over none), looked for on the next turn of the run
    /// loop, when the cards have their new places.
    private func rehover() {
        DispatchQueue.main.async {
            guard hovered != nil else { return }
            let pt = pointerInRow()
            hovered = pt.flatMap { p in items.first { item in frames[item.id].map { Self.hit(p, $0) } ?? false }?.id }
        }
    }

    /// Whether `p` is on the card whose frame (the card and the room of the ✕ above and beside it) is `f`: on the card, or on
    /// the ✕ on its corner.
    static func hit(_ p: CGPoint, _ f: CGRect) -> Bool {
        let o = overhang
        return CGRect(x: f.minX, y: f.minY + o, width: f.width - o, height: f.height - o).contains(p)
            || CGRect(x: f.maxX - 2 * o, y: f.minY, width: 2 * o, height: 2 * o).contains(p)
    }

    /// The hovered card after `id` is removed: the card behind it when the pointer was on it (it slides into its place, and
    /// rehover checks that), none when it was the last; nobody's hover is given on when the removal came from somewhere else
    /// (the keyboard, VoiceOver).
    static func hoverAfterRemoving(_ id: UUID, hovered: UUID?, order: [UUID]) -> UUID? {
        guard hovered == id else { return hovered }
        guard let i = order.firstIndex(of: id), i + 1 < order.count else { return nil }
        return order[i + 1]
    }

    private var scrolling: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) { cards }
            .onChange(of: items.count) { n in
                let before = seen; seen = n
                if n > before, let last = items.last?.id { proxy.scrollTo(last, anchor: .trailing) }
            }
            .onAppear {
                seen = items.count
                if let last = items.last?.id { DispatchQueue.main.async { proxy.scrollTo(last, anchor: .trailing) } }
            }
        }
    }

    /// A card's frame holds the room of the ✕ above and beside it (so it isn't cut off by the row or the scroll view); the
    /// spacing is the gap between cards less that room.
    private var cards: some View {
        let now = live.value
        return HStack(alignment: .bottom, spacing: Self.gap - Self.overhang) {
            ForEach(now.items) { item in
                switch item.kind {
                case .picture(let picture):
                    // a press on the card opens it big; the ✕ only removes
                    QCAttachCard(id: item.id, hovered: hovered == item.id, lit: hovered == item.id || now.lit == item.id,
                                 onHover: { hover(item.id, $0) }, removeLabel: "Remove image", remove: { remove(item.id) }) {
                        QCImageTile(picture: picture, side: Self.tile, corner: Self.corner)
                    }
                case .file(let file):
                    QCAttachCard(id: item.id, hovered: hovered == item.id, onHover: { hover(item.id, $0) },
                                 removeLabel: "Remove file", remove: { remove(item.id) }) {
                        QCFileChip(file: file, card: true)
                    }
                }
            }
            ForEach(0..<now.preparing, id: \.self) { _ in
                RoundedRectangle(cornerRadius: Self.corner, style: .continuous).fill(QCColor.hover)
                    .frame(width: Self.tile, height: Self.tile)
                    .overlay(Group { if #available(macOS 13, *) { ProgressView().controlSize(.small) } })
                    .padding(.top, Self.overhang).padding(.trailing, Self.overhang)
            }
        }
    }

    private func hover(_ id: UUID, _ on: Bool) {
        if on { hovered = id } else if hovered == id { hovered = nil }
    }

    /// The ✕ pressed (or the keyboard's or VoiceOver's "Remove"): when the pointer was on this card the one behind it is
    /// taken to slide into its place under the pointer (a first guess: the frames that follow say which card is there).
    private func remove(_ id: UUID) {
        hovered = Self.hoverAfterRemoving(id, hovered: hovered, order: items.map(\.id))
        onRemove(id)
    }
}

/// Hands over a view behind the row (an inert one: never hit, no tracking) whose space is the row's own, top left origin, so
/// the pointer's place in it, and the window it is in, can be told.
private struct QCWindowProbe: NSViewRepresentable {
    @Binding var view: NSView?
    final class Probe: NSView {
        var onWindow: ((NSView?) -> Void)?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let me: NSView? = window == nil ? nil : self
            DispatchQueue.main.async { [weak self] in self?.onWindow?(me) }
        }
    }
    func makeNSView(context: Context) -> Probe { let p = Probe(); p.onWindow = { view = $0 }; return p }
    func updateNSView(_ probe: Probe, context: Context) { probe.onWindow = { view = $0 } }
}

/// Each card's frame in the row's space, by the card's id.
private struct QCAttachFramesKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) { value.merge(nextValue()) { _, new in new } }
}

/// What a check sets, before it builds its views, to drive the row with no pointer: `forced` shows (true) or hides (false)
/// every card's ✕; `pointer` is where the pointer is, in the row's space (top left origin). nil (always, in the app): the
/// pointer decides.
enum QCAttachHover {
    static var forced: Bool?
    static var pointer: CGPoint?
}

/// One attachment's card with the ✕ on its top-right corner, which is there only while the row says the pointer is over the
/// card (`hovered`, or over the ✕ itself, which sticks out of it) or the card has the keyboard, and takes no animation. The
/// card's own press is its own (the viewer); the ✕'s only removes. Without the pointer, "Remove" is an accessibility action of
/// the card, so VoiceOver can remove it.
struct QCAttachCard<Content: View>: View {
    /// The attachment's id: the card reports its frame in the row's space under it.
    let id: UUID
    let hovered: Bool
    /// The card is lit with the sketch's ring: the pointer is on it or on its chip in the text (the ✕ shows only for the
    /// pointer on the card).
    var lit = false
    let onHover: (Bool) -> Void
    let removeLabel: String
    let remove: () -> Void
    @ViewBuilder let content: Content
    private enum Focus { case card, close }
    /// Which part has the keyboard: the ✕ is there while either does (so Tab can reach it).
    @FocusState private var focus: Focus?

    private var shown: Bool { QCAttachHover.forced ?? (hovered || focus != nil) }

    var body: some View {
        content
            // the ring: 1.5 pt of the soft grey just outside the card's edge
            .overlay {
                if lit {
                    RoundedRectangle(cornerRadius: QCAttachRow.corner + 0.75, style: .continuous)
                        .stroke(QCColor.soft, lineWidth: 1.5).padding(-0.75).allowsHitTesting(false)
                }
            }
            .focused($focus, equals: .card)
            .accessibilityAction(named: "Remove") { remove() }
            .padding(.top, QCAttachRow.overhang).padding(.trailing, QCAttachRow.overhang)
            .background(GeometryReader { g in
                Color.clear.preference(key: QCAttachFramesKey.self, value: [id: g.frame(in: .named("qcAttachRow"))])
            })
            .overlay(alignment: .topTrailing) {
                if shown { QCRemoveImageButton(label: removeLabel, action: remove).focused($focus, equals: .close) }
            }
            .contentShape(QCCardHover(overhang: QCAttachRow.overhang))
            .onHover { onHover($0) }
            .zIndex(shown ? 1 : 0)            // the ✕ reaches over the next card's edge: above it
    }
}

/// Where the pointer counts as on a card: the card and the ✕ on its corner, so the ✕ doesn't go as the pointer moves onto it.
private struct QCCardHover: Shape {
    let overhang: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addRect(CGRect(x: r.minX, y: r.minY + overhang, width: r.width - overhang, height: r.height - overhang))
        p.addRect(CGRect(x: r.maxX - 2 * overhang, y: r.minY, width: 2 * overhang, height: 2 * overhang))
        return p
    }
}

/// The ✕ on a card: a dark grey disc with a light outline and the cross, 28 pt (the whole of it takes the press, never the
/// window's drag), and the pointing hand. Built like the other icon buttons (QCIconButton: the control marker in the label,
/// the hand and the hover on the button).
struct QCRemoveImageButton: View {
    static let side: CGFloat = 28
    var label = "Remove image"
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundColor(QCColor.text)
                .frame(width: Self.side, height: Self.side)
                .background(Circle().fill(hover ? QCColor.bubble : QCColor.lit))
                .overlay(Circle().strokeBorder(QCColor.soft.opacity(0.7), lineWidth: 1))
                .qcControl()
        }
        .buttonStyle(.plain)
        .qcPointingHand()
        .onHover { hover = $0 }
        .help("Remove")
        .accessibilityLabel(label)
    }
}

/// A sent message's pictures and files in the chat, small, right-aligned above its bubble like the bubble itself (their
/// chips, never what is in them).
public struct QCSentAttachments: View {
    let items: [QCAttachment]
    static let side: CGFloat = 44
    public init(items: [QCAttachment]) { self.items = items }
    public var body: some View {
        HStack(spacing: 4) {
            ForEach(items) { item in
                switch item.kind {
                case .picture(let picture): QCImageTile(picture: picture, side: Self.side)
                case .file(let file): QCFileChip(file: file)
                }
            }
        }
    }
}

extension View {
    /// The card outlined in Claude's clay while a drag with images is over the panel (it takes no press).
    public func qcDropOutline(_ on: Bool, corner: CGFloat) -> some View {
        overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(QCColor.accent, lineWidth: 2)
            .opacity(on ? 1 : 0).allowsHitTesting(false))
    }
}
