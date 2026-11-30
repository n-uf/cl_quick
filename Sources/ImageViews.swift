// ImageViews: the attached images' cards over the field (each with a ✕ that shows while the pointer is over it), and a sent
// message's images in the chat. The row is one fixed height whatever it holds (one card or five, or the cards of images
// still being read): a card (112 pt) and the room above and beside it for the ✕ that sits half outside, so the bar grows
// once, when the first attachment comes, and never again as more are added; more cards than the width holds scroll sideways.

import AppKit
import SwiftUI

/// One picture: it is filled into a rounded square. A press opens the picture big (QCImageViewer): `edit` is told
/// the picture drawn on when the viewer leaves it with strokes (nil: a sent picture, which can't be drawn on). `card`: a
/// card over the field, which draws the larger picture it holds while it is in the field (QCImage.card); otherwise a small
/// tile, which draws the small thumbnail.
struct QCImageTile: View {
    let image: QCImage
    var side: CGFloat = QCSentAttachments.side
    var corner: CGFloat = 8
    var card = false
    var edit: ((QCImage?) -> QCEditResult)? = nil
    var body: some View {
        let tile = Image(nsImage: card ? image.card : image.thumbnail).interpolation(.high).resizable().scaledToFill()
            .frame(width: side, height: side).clipped()
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(QCColor.line))
        Button { QCImageViewer.shared.show(image, edit: edit) } label: { tile.qcControl() }
            .buttonStyle(.plain)
            .qcPointingHand()
            .help("Open")
            .accessibilityLabel("Open attached image")
    }
}

/// A picture or a file of a message, in the order they were attached.
enum QCAttachItem: Identifiable {
    case image(QCImage)
    case file(QCFile)
    var id: UUID { switch self { case .image(let i): return i.id; case .file(let f): return f.id } }
    var order: Int { switch self { case .image(let i): return i.order; case .file(let f): return f.order } }

    static func all(images: [QCImage], files: [QCFile]) -> [QCAttachItem] {
        let items = images.map { QCAttachItem.image($0) } + files.map { QCAttachItem.file($0) }
        return items.enumerated().sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }.map(\.element)
    }
}

/// The pictures and files attached to the message being written, in a row of cards over the field; each can be removed
/// (the ✕ shows while the pointer is over its card, or the card has the keyboard; VoiceOver has the action "Remove" on the card
/// at any time). The row is the one place that knows which card is hovered, so a card that slides into a removed one's place
/// keeps the ✕ (the pointer has not moved).
struct QCAttachRow: View {
    @ObservedObject var model: QuickChatModel
    @Environment(\.qcRendering) private var rendering
    /// The card the pointer is over, or its ✕ is.
    @State private var hovered: UUID?
    /// How many cards the scrolling row has seen (a card added is scrolled into view).
    @State private var seen = 0
    /// The window the row is in (its occlusion ends a hover).
    @State private var window: NSWindow?
    /// A card's side: a picture's square, a file's card.
    static let tile: CGFloat = 112
    static let corner: CGFloat = 12
    static let gap: CGFloat = 8
    /// The ✕ sits on a card's top-right corner, half outside it: this much of it is above the card and to its right.
    static let overhang = QCRemoveImageButton.side / 2
    /// The row's one height: a card and the ✕'s upper half above it.
    static let height: CGFloat = tile + overhang

    /// `hovered`: the card the pointer starts on (a check's own: no pointer can be driven there).
    init(model: QuickChatModel, hovered: UUID? = nil) {
        _model = ObservedObject(wrappedValue: model)
        _hovered = State(initialValue: hovered)
    }

    private var items: [QCAttachItem] { QCAttachItem.all(images: model.images, files: model.files) }

    var body: some View {
        if !model.images.isEmpty || !model.files.isEmpty || model.preparing > 0 {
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
            // the panel hidden or covered sends no mouse exit: no card stays hovered
            .background { if !rendering { QCWindowProbe(window: $window) } }          // (a picture can't draw an AppKit view)
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { note in
                if let w = window, (note.object as? NSWindow) === w { hovered = nil }
            }
        }
    }

    private var scrolling: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                cards.background(GeometryReader { g in
                    Color.clear.preference(key: QCAttachScrollKey.self, value: g.frame(in: .named("qcAttachScroll")).minX)
                })
            }
            .coordinateSpace(name: "qcAttachScroll")
            .onPreferenceChange(QCAttachScrollKey.self) { _ in hovered = nil }        // the cards move under a still pointer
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
        HStack(alignment: .bottom, spacing: Self.gap - Self.overhang) {
            ForEach(items) { item in
                switch item {
                case .image(let img):
                    // a press on the card opens it big; the ✕ only removes
                    QCAttachCard(hovered: hovered == item.id, onHover: { hover(item.id, $0) },
                                 removeLabel: "Remove image", remove: { remove(item) }) {
                        QCImageTile(image: img, side: Self.tile, corner: Self.corner, card: true, edit: { model.receiveDrawing(img.id, $0) })
                    }
                case .file(let file):
                    QCAttachCard(hovered: hovered == item.id, onHover: { hover(item.id, $0) },
                                 removeLabel: "Remove file", remove: { remove(item) }) {
                        QCFileChip(file: file, card: true)
                    }
                }
            }
            ForEach(0..<model.preparing, id: \.self) { _ in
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

    /// The ✕ pressed: the card behind this one slides into its place under the pointer, so it is the hovered one now (none
    /// when this was the last).
    private func remove(_ item: QCAttachItem) {
        let all = items
        if let i = all.firstIndex(where: { $0.id == item.id }) { hovered = i + 1 < all.count ? all[i + 1].id : nil }
        switch item {
        case .image(let img): model.removeImage(img.id)
        case .file(let file): model.removeFile(file.id)
        }
    }
}

/// Tells the window its view is in (an inert view behind the row: never hit, no tracking).
private struct QCWindowProbe: NSViewRepresentable {
    @Binding var window: NSWindow?
    final class Probe: NSView {
        var onWindow: ((NSWindow?) -> Void)?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); let w = window; DispatchQueue.main.async { [weak self] in self?.onWindow?(w) } }
    }
    func makeNSView(context: Context) -> Probe { let p = Probe(); p.onWindow = { window = $0 }; return p }
    func updateNSView(_ view: Probe, context: Context) { view.onWindow = { window = $0 } }
}

private struct QCAttachScrollKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Set by a check, before it builds its views, to show (true) or hide (false) every card's ✕ with no pointer; nil (always,
/// in the app): the pointer decides.
enum QCAttachHover { static var forced: Bool? }

/// One attachment's card with the ✕ on its top-right corner, which is there only while the row says the pointer is over the
/// card (`hovered`, or over the ✕ itself, which sticks out of it) or the card has the keyboard, and takes no animation. The
/// card's own press is its own (the viewer); the ✕'s only removes. Without the pointer, "Remove" is an accessibility action of
/// the card, so VoiceOver can remove it.
struct QCAttachCard<Content: View>: View {
    let hovered: Bool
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
            .focused($focus, equals: .card)
            .accessibilityAction(named: "Remove") { remove() }
            .padding(.top, QCAttachRow.overhang).padding(.trailing, QCAttachRow.overhang)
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
struct QCSentAttachments: View {
    let images: [QCImage]
    let files: [QCFile]
    static let side: CGFloat = 44
    var body: some View {
        HStack(spacing: 4) {
            ForEach(QCAttachItem.all(images: images, files: files)) { item in
                switch item {
                case .image(let img): QCImageTile(image: img, side: Self.side)
                case .file(let file): QCFileChip(file: file)
                }
            }
        }
    }
}

extension View {
    /// The card outlined in Claude's clay while a drag with images is over the panel (it takes no press).
    func qcDropOutline(_ on: Bool, corner: CGFloat) -> some View {
        overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(QCColor.accent, lineWidth: 2)
            .opacity(on ? 1 : 0).allowsHitTesting(false))
    }
}
