// The UI module (Modules/quick_ui): an html block's page in place, inside its code block (QCCodeBlock): the host that stands in the chat (its
// height, its clip, its still picture, where it is and whether it is in view) and the block's Code | Page switch. The page itself, its web
// view and everything of WebKit, is the app's (Sources/InlinePage.swift): a QCPageRunner puts a plain view into the host while the page
// is live and takes it out again.

import AppKit
import SwiftUI

public enum QCInlinePageLayout {
    /// The most a page shows before it scrolls inside its block: about half the chat panel's height (and 160 at least).
    public static func cap(panelHeight h: CGFloat) -> CGFloat { max(160, (h / 2).rounded()) }
    /// A page not measured yet (its first load is under way).
    public static let placeholder: CGFloat = 120
    /// The least height of a page: an empty one still shows as a page.
    public static let least: CGFloat = 24
}

/// What the views of a page read and make: the app's pages.
public struct QCPageSource {
    /// What is kept of a page between its live turns: the height it showed at, and its last still picture. nil: nothing yet.
    let kept: (String) -> (shown: CGFloat, still: NSImage?)?
    /// The host of a page in the chat, with what runs it (`QCInlinePageView.runner`).
    let host: (String) -> QCInlinePageView
    /// A picture is being drawn and the page's block is this wide in it.
    let drawn: (String, CGFloat) -> Void
    public init(kept: @escaping (String) -> (shown: CGFloat, still: NSImage?)?, host: @escaping (String) -> QCInlinePageView,
                drawn: @escaping (String, CGFloat) -> Void) {
        self.kept = kept; self.host = host; self.drawn = drawn
    }
}

/// What runs a page in its host: told what happens to the host.
public protocol QCPageRunner: AnyObject {
    /// The host came to a window, or left it (nil).
    func moved(to window: NSWindow?)
    /// The host has another size; `wider`: another width.
    func resized(wider: Bool)
    /// The pointer came onto the host.
    func pointed()
    /// The block shows another text now.
    func replace(_ html: String)
    /// The host went: the page is let go at once.
    func drop()
}

/// The page's host in the chat: the app's live view of it (`live`), its still picture otherwise (or the block's own fill before
/// the first one), clipped to its bounds with the block's bottom corners rounded. A control: no press here moves the panel.
public final class QCInlinePageView: NSView {
    public var runner: QCPageRunner?
    /// Told the height the block should be (content, capped); main thread, never inside a SwiftUI update.
    var report: (CGFloat) -> Void = { _ in }
    /// The page can't be made safe: the block shows its code.
    public var onFail: () -> Void = {}
    weak var scroll: QCChatScroll?
    /// Renders: the cap to measure against (else half the window's height).
    public var capOverride: CGFloat?
    private let still = NSImageView()
    private var tracking: NSTrackingArea?

    public init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerRadius = 7
        // the block's bottom corners (a plain, unflipped view: min Y is the bottom); the top edge meets the header's line
        layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        still.imageScaling = .scaleNone
        still.imageAlignment = .alignTopLeft
        still.isEditable = false
        still.setAccessibilityLabel("The page, as it last looked")
        still.autoresizingMask = [.width, .height]
        still.frame = bounds
        addSubview(still)
    }
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    public override var mouseDownCanMoveWindow: Bool { false }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: where it is

    /// Shown in a window that is on show and not covered, with some of it inside the chat's visible area.
    public var inView: Bool {
        guard let w = window, w.isVisible, Self.uncovered(w) else { return false }
        let r = visibleRect
        return r.height >= 1 && r.width >= 1
    }

    /// Whether any of the window can be seen (a check stands in for the window server: its panel is off every screen).
    static var uncovered: (NSWindow) -> Bool = { $0.occlusionState.contains(.visible) }

    public var cap: CGFloat { capOverride ?? QCInlinePageLayout.cap(panelHeight: window?.frame.height ?? QuickChatRoot.windowHeight) }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        runner?.moved(to: window)
    }

    public override func setFrameSize(_ newSize: NSSize) {
        let wider = abs(newSize.width - frame.width) > 0.5
        super.setFrameSize(newSize)
        still.frame = bounds
        placeLive()
        runner?.resized(wider: wider)
    }

    // MARK: the live page and the still one

    /// The app's view of the page while it is live; under the still picture until `showLive`.
    public private(set) var live: NSView?
    /// Being measured (the first load, or again after the width changed): the live view is as tall as the cap.
    public var measuring = false { didSet { placeLive() } }

    public func put(_ view: NSView) {
        live = view
        view.alphaValue = 0                      // under the picture, not on show, until it is measured
        addSubview(view, positioned: .below, relativeTo: still)
        placeLive()
    }
    /// The live view goes (it is the app's to end first).
    public func takeOut() { live?.removeFromSuperview(); live = nil }
    /// Measured: the page in place of its picture.
    public func showLive() { live?.alphaValue = 1; still.isHidden = true }
    public func show(still image: NSImage?) { still.image = image; still.isHidden = false }

    /// The live view: as wide as the host, its top at the host's top; as tall as the host once measured, the cap while it is
    /// being measured (the part below the host clipped off).
    private func placeLive() {
        guard let v = live else { return }
        let h = measuring ? max(cap, bounds.height) : bounds.height
        v.frame = NSRect(x: 0, y: bounds.height - h, width: bounds.width, height: h)
    }

    /// The block's height changes to `h`: the chat is told first, so a change above the view doesn't pull the reader.
    public func setShown(_ h: CGFloat) {
        let current = frame.height
        if abs(h - current) > 0.5, current > 0 { scroll?.heightWillChange(of: self, by: h - current) }
        report(h)
    }

    // MARK: the pointer

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }
    public override func mouseEntered(with event: NSEvent) { runner?.pointed() }
}

/// The host in SwiftUI.
struct QCInlinePage: NSViewRepresentable {
    let html: String
    let pages: QCPageSource
    @Binding var shown: CGFloat?
    @Binding var failed: Bool
    let scroll: QCChatScroll?

    func makeNSView(context: Context) -> QCInlinePageView {
        let v = pages.host(html)
        wire(v)
        return v
    }
    func updateNSView(_ v: QCInlinePageView, context: Context) {
        wire(v)
        v.runner?.replace(html)
    }
    static func dismantleNSView(_ v: QCInlinePageView, coordinator: ()) { v.runner?.drop() }

    private func wire(_ v: QCInlinePageView) {
        let shown = $shown, failed = $failed
        v.report = { h in if shown.wrappedValue != h { shown.wrappedValue = h } }
        v.onFail = { failed.wrappedValue = true }
        v.scroll = scroll
    }
}

/// The page part of an html block: the host at the page's height (as it is kept, until measured), inside the block's outline.
struct QCInlinePageBlock: View {
    let html: String
    let pages: QCPageSource
    let targets: QCStepTargets
    @Binding var failed: Bool
    @State private var shown: CGFloat?
    @Environment(\.qcRendering) private var rendering
    @Environment(\.qcChatScroll) private var scroll

    var body: some View {
        let kept = pages.kept(html)
        let h = shown ?? kept?.shown ?? QCInlinePageLayout.placeholder
        Group {
            if rendering {
                // a picture can't draw a web view: the page's still picture (made off screen by the tool that draws), its width noted for it
                GeometryReader { g in
                    let _ = pages.drawn(html, g.size.width)
                    if let img = kept?.still {
                        Image(nsImage: img).frame(width: g.size.width, height: g.size.height, alignment: .topLeading).clipped()
                    }
                }
                .clipShape(QCBottomRounded(radius: 7))
            } else {
                QCInlinePage(html: html, pages: pages, shown: $shown, failed: $failed, scroll: scroll)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: h)
        .padding([.horizontal, .bottom], 1)          // inside the block's outline
        .qcControl()
        .qcMark("inline-page", targets)
    }
}

/// A rectangle with its bottom corners rounded (macOS 13 has no uneven rounded rectangle): a picture's page, as the host
/// clips it.
struct QCBottomRounded: Shape {
    let radius: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        let k = min(radius, r.width / 2, r.height / 2)
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - k))
        p.addArc(center: CGPoint(x: r.maxX - k, y: r.maxY - k), radius: k, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX + k, y: r.maxY))
        p.addArc(center: CGPoint(x: r.minX + k, y: r.maxY - k), radius: k, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// Code | Page in an html block's top row: the side on show is marked (a raised fill), the other muted; a click on either
/// picks it for that block.
struct QCCodePageSwitch: View {
    @Binding var page: Bool
    /// What the block's Copy does: for the checks' hook below.
    let copy: () -> Void
    let targets: QCStepTargets
    @Environment(\.qc) private var qc

    var body: some View {
        HStack(spacing: 0) {
            side("Code", on: !page) { page = false }
            side("Page", on: page) { page = true }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(qc.hover))
        .qcMark("page-switch", targets)
        .onAppear {
            // checks only (no pointer can press a SwiftUI button there): this block's Code, Page and Copy
            if QCQuiet.on {
                QCBlockActions.last = ["code": { page = false }, "page": { page = true }, "copy": copy]
                QCBlockActions.pageMarked = page
            }
        }
        .onChange(of: page) { if QCQuiet.on { QCBlockActions.pageMarked = $0 } }
    }

    private func side(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        QCSwitchSide(title: title, on: on, action: action)
    }
}

private struct QCSwitchSide: View {
    let title: String
    let on: Bool
    let action: () -> Void
    @State private var hover = false
    @Environment(\.qc) private var qc
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: on ? .semibold : .medium))
                .padding(.horizontal, 7)
                .frame(height: QCSpace.small - 4)
                .foregroundColor(on || hover ? qc.text : qc.muted)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? qc.selected : .clear))
                .qcControl()
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(title == "Code" ? "Show the code" : "Show the page")
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Checks (QCQuiet) only: the top-row actions of the html block drawn last, by name ("code", "page", "copy").
@preconcurrency @MainActor enum QCBlockActions {
    static var last: [String: () -> Void] = [:]
    /// Whether that block's switch marks Page (else Code).
    static var pageMarked: Bool?
}

/// The chat's scroll controller, for a page that changes height (it tells it first).
private struct QCChatScrollKey: EnvironmentKey { static var defaultValue: QCChatScroll? { nil } }
extension EnvironmentValues {
    var qcChatScroll: QCChatScroll? {
        get { self[QCChatScrollKey.self] }
        set { self[QCChatScrollKey.self] = newValue }
    }
}
