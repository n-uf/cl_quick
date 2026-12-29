// The UI module (Modules/quick_ui): the keys list: cl_quick's keys on three pages, in a small window over the row, and the button that opens it.

import AppKit
import SwiftUI
import cl_ui

/// The keys list, opened by the keys button at the end of the controls: a small window of its own above the row (the
/// row never moves for it). A click anywhere else, in cl_quick or another app, or Esc closes it; so does the panel
/// hiding. Main thread.
@preconcurrency @MainActor public final class QCKeys: ObservableObject {
    @Published public private(set) var shown = false
    /// The page shown: Model & window the first time, then the last one shown (kept while cl_quick runs).
    @Published public var page = QCKeysPage.modelWindow
    private var monitors: [Any] = []
    /// The list's own window (the usage card never replaces it), where its button is, and the shortcut that opens cl_quick, as set in
    /// Settings ▸ General ▸ App.
    let float: QCFloat
    private let targets: QCStepTargets
    private let opener: () -> String

    public init(float: QCFloat, targets: QCStepTargets, opener: @escaping () -> String) {
        self.float = float; self.targets = targets; self.opener = opener
    }

    /// `face`: the chat's, as the keys button that opens the list is drawn (the list floats in a window of its own).
    func toggle(_ face: FaceTheme = .std) { shown ? close() : open(face) }

    /// Opens the list above the keys button; nothing (still closed) when there's no panel on screen to show it above.
    func open(_ face: FaceTheme = .std) {
        let list = QCKeysView(opener: opener(), keys: self).qcFace(face.face)          // Increase contrast it reads live
        guard let f = targets.marks["keys"], float.show(list, above: f, interactive: true) else { return }
        shown = true
        guard monitors.isEmpty else { return }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] e in
            self?.mouseDown(e)
            return e
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in self?.close() }) {
            monitors.append(m)
        }
    }

    /// A press in cl_quick (the local monitor; the event then goes on as usual): on the keys button it is the button's
    /// (its tap toggles), anywhere else, in the panel or another of cl_quick's windows, it closes the list.
    func mouseDown(_ e: NSEvent) {
        guard shown else { return }
        if float.owns(e.window) { return }          // a press on the list itself (its track) is the list's
        if let w = e.window as? QuickChatPanel, let cv = w.contentView {
            var p = cv.convert(e.locationInWindow, from: nil)
            if !cv.isFlipped { p.y = cv.bounds.height - p.y }
            pressed(at: p)
        } else { close() }
    }

    /// A press in the panel at a point of its hosting view: anywhere but the keys button closes the list.
    func pressed(at p: CGPoint) {
        if targets.marks["keys"]?.contains(p) != true { close() }
    }

    public func close() {
        float.hide()
        if shown { shown = false }
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }
}

/// The keys button: a keyboard glyph at the end of the controls' outline; a click opens or closes the keys list. A
/// control (a press never moves the window), as wide whatever the list does.
struct QCKeysButton: View {
    @ObservedObject var keys: QCKeys
    let targets: QCStepTargets
    @State private var hover = false
    @Environment(\.qcRendering) private var rendering
    @Environment(\.qcStepHover) private var pictureHover
    @Environment(\.face) private var face
    static let width: CGFloat = 20

    var body: some View {
        let open = keys.shown || pictureHover == "keys"
        let qc = QCPalette.of(face)
        Image(systemName: "keyboard")
            .font(.system(size: 11.5, weight: .medium))
            .foregroundColor(open || hover ? qc.text : qc.muted)
            .frame(width: Self.width, height: QCSpace.row)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(open || hover ? qc.hover : .clear).padding(.vertical, 3))
            .contentShape(Rectangle())
            .qcControl()
            .qcPointingHand()
            .onTapGesture { keys.toggle(face) }
            .onHover { hover = $0 }
            .qcMark("keys", targets)
            // a picture can't show the list's own window: it draws the list where the window would be
            .overlay(alignment: .top) {
                if rendering, pictureHover == "keys" {
                    // a sample opener, not this Mac's setting
                    QCKeysView(opener: "⌃⇧Space", keys: keys).fixedSize().frame(width: 0, height: 0, alignment: .bottom).offset(y: -4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Keys")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { keys.toggle(face) }
    }
}

/// The keys list's pages, in order (the track at its top): the first one shows the first time it opens, then the last one shown.
public enum QCKeysPage: String, CaseIterable, Hashable {
    case modelWindow, move, write
    var title: String {
        switch self {
        case .modelWindow: return "Model & window"
        case .move: return "Move"
        case .write: return "Write"
        }
    }
}

/// The keys list's look: cl_quick's keys, each with what it does, on three pages under tabs in the look of the cl_audit
/// site's (SegTabs, as wide as the list). The pages are laid over each other, so the list is as tall and wide as the
/// tallest and widest, and switching never resizes it. A page switches at once, with no animation.
public struct QCKeysView: View {
    let opener: String
    @ObservedObject private var keys: QCKeys
    @Environment(\.qc) private var qc

    public init(opener: String, keys: QCKeys) { self.opener = opener; self.keys = keys }

    /// The key of a full limit's first free way on (QuickChatPanel.onSpareSeat), as it stands here and on the stop's own key.
    public nonisolated static let spareSeat = "⇧⌘S"

    /// The rows of each page, key and what it does (a check reads them).
    static func pages(opener: String) -> [(page: QCKeysPage, rows: [(String, String)])] {
        [(.modelWindow, [("fn↑  fn↓", "Thinking up, down"),
                         ("fn→  fn←", "Model up, down"),
                         ("Click a label", "Right half: up; left half: down")] + QCDigitKeys.rows
                         + [(spareSeat, "Limit full: go on with a spare seat")]),
         (.move, [("⌘J", "Jump to latest, and follow"),
                  ("⇧⌘J", "Start of the answer in view"),
                  ("⌘[  ⌘]", "Previous, next message of mine"),
                  ("⌥⌘[  ⌥⌘]", "Previous, next answer"),
                  ("⇧fn↑  ⇧fn↓", "Scroll the answers"),    // a Mac keyboard's ⇧Page Up and ⇧Page Down
                  ("⌘F", "Find in chat"),
                  ("⌘G  ⇧⌘G", "Next, previous match")]),
         (.write, [("Return", "Send"),
                   ("⇧Return", "New line"),
                   ("⌘N", "New chat"),
                   ("⌘D", "Dictation on/off"),
                   ("⇧⌘C", "Copy the answer in view"),
                   ("Esc  ⌘W", "Hide"),
                   (opener, "Open cl_quick"),
                   ("↑ (empty field)", "Your earlier messages"),
                   ("⌥⇧⌘C", "Copy the chat as Markdown")])]
    }
    /// All the rows, page by page.
    static func rows(opener: String) -> [(String, String)] { pages(opener: opener).flatMap(\.rows) }

    public var body: some View {
        let pages = Self.pages(opener: opener)
        VStack(alignment: .leading, spacing: 8) {
            SegTabs(options: QCKeysPage.allCases, selection: $keys.page, title: \.title, decorate: { AnyView($0.qcPointingHand()) })
            ZStack(alignment: .topLeading) {
                ForEach(Array(pages.enumerated()), id: \.offset) { _, p in
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                        ForEach(p.rows.indices, id: \.self) { i in
                            GridRow {
                                Text(p.rows[i].0).fontWeight(.semibold).foregroundColor(qc.text)
                                Text(p.rows[i].1).foregroundColor(qc.muted)
                            }
                        }
                    }
                    .font(.system(size: 11.5))
                    .opacity(keys.page == p.page ? 1 : 0)
                    .accessibilityHidden(keys.page != p.page)
                }
            }
        }
        .lineLimit(1).fixedSize()
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(qc.raised))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(qc.line))
        .environment(\.colorScheme, qc.light ? .light : .dark)          // (dark too where no face is around it: a check's)
    }
}
