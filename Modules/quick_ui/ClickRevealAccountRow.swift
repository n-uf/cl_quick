// ClickRevealAccountRow: cl_kit's account row (MenuAccountRowView: the look, the words, the lamp, the hint, the highlight)
// as a menu item's view that follows the click rule for a hidden address (AddressClickReveal): the pointer on the row, or
// the arrow keys lighting it, show nothing; a click on the blurred address shows it and the menu stays open; a click on a
// readable address or anywhere else on the row, Return and VoiceOver's press do the row's action as before.
//
// The kit's row reveals while the menu lights it and the pointer is on it, and the kit is vendored and never edited. So this
// view holds the kit's row as its one subview, takes every mouse event itself, and gives the kit's row what it needs through
// the stand-ins the kit offers for tests (`pointer(_:)` for the mouse and `standInMenuLit(_:)` for the menu's light): the
// light is the menu's own highlight of this item, and the "pointer" is the click's reveal, so the kit's row draws the address
// only while the menu lights it AND a click has shown it. Nothing else of the kit's row is changed: its size, text, lamp,
// hint, highlight and disabled or waiting look are the kit's.

import AddressPrivacy
import AppKit
import MenuRows

public final class ClickRevealAccountRow: NSView {
    /// The kit's row: drawn as the one subview, with its accessibility off (this view speaks for it).
    public let inner: MenuAccountRowView
    private var reveal: AddressClickReveal
    /// A picture's or a check's stand-in for the menu's highlight (nil: the item's own).
    public var litStandIn: Bool? { didSet { sync(); needsDisplay = true } }
    private var menuEnd: NSObjectProtocol?

    public var row: MenuAccountRow { inner.row }
    public var columns: MenuRowColumns { inner.columns }
    public var addressFont: NSFont { inner.addressFont }

    public init(row: MenuAccountRow, columns: MenuRowColumns = .standard, addressFont: NSFont = MenuAccountRowView.font,
                blur: Bool? = nil, counter: @escaping () -> Int, pick: @escaping () -> Void) {
        inner = MenuAccountRowView(row: row, columns: columns, addressFont: addressFont, pick: pick)
        inner.blur = blur
        reveal = AddressClickReveal(counter: counter)
        super.init(frame: inner.frame)
        autoresizingMask = [.width]
        inner.frame = bounds
        addSubview(inner)
        // this view speaks for the row (one menu item, not two)
        inner.setAccessibilityElement(false)
        setAccessibilityElement(true)
        setAccessibilityRole(.menuItem)
        setAccessibilityEnabled(row.enabled)
        setAccessibilitySelected(row.inUse)
        // the row's menu closed: the reveal ends
        menuEnd = NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) {
            [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let menu = note.object as? NSMenu, menu === self.enclosingMenuItem?.menu else { return }
                self.menuClosed()
            }
        }
    }
    required init?(coder: NSCoder) { fatalError("not from a nib") }
    deinit { if let menuEnd { NotificationCenter.default.removeObserver(menuEnd) } }

    /// The menu item for a row: this view as its view, a title and an action for the menu's type-ahead and Return (the
    /// title says "hidden address" while addresses are hidden), the account in use ticked. A disabled row has no action.
    public static func item(_ row: MenuAccountRow, columns: MenuRowColumns = .standard,
                            addressFont: NSFont = MenuAccountRowView.font, blur: Bool? = nil, counter: @escaping () -> Int,
                            pick: @escaping () -> Void) -> NSMenuItem {
        let view = ClickRevealAccountRow(row: row, columns: columns, addressFont: addressFont, blur: blur, counter: counter, pick: pick)
        let item = NSMenuItem(title: view.inner.title, action: row.enabled ? #selector(ClickRevealAccountRow.fire) : nil, keyEquivalent: "")
        item.target = view                       // (the item keeps its view, so its target lives as long as it does)
        item.isEnabled = row.enabled
        item.state = row.inUse ? .on : .off
        item.view = view
        return item
    }

    public override var isFlipped: Bool { true }
    /// Every mouse event is this view's, never the kit's row's (which would reveal and press as the kit does).
    public override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    public override var intrinsicContentSize: NSSize { inner.intrinsicContentSize }

    /// After the setting changed: the title, the size, the picture.
    public func refresh() {
        inner.refresh()
        frame.size = NSSize(width: max(frame.width, inner.frame.width), height: inner.frame.height)
        inner.frame = bounds
    }

    // MARK: where the address is

    /// Where the blurred address is: its room, on the row's first line (the hit area has a 3 pt margin).
    public var addressRect: NSRect { NSRect(x: inner.addressX, y: 0, width: inner.room, height: inner.lineH) }
    private func onAddress(_ p: NSPoint) -> Bool { !row.isAdd && addressRect.insetBy(dx: -3, dy: -3).contains(p) }

    // MARK: lit, and sharp only by a click

    /// The menu lights this row now (the pointer or the arrow keys): its own highlight, or the stand-in.
    public var lit: Bool { row.enabled && (litStandIn ?? (enclosingMenuItem?.isHighlighted == true)) }
    /// A click has shown the address (and it is blurred by the setting): what the kit's row is told.
    public var revealed: Bool { inner.blurred && reveal.on }
    /// The address is drawn readable now: the blur is off, or the row is lit and a click has shown it.
    public var sharp: Bool { sync(); return inner.sharp }
    /// The text drawn for the address now: its own while sharp, else the stand-in (never any part of it).
    public var drawnAddress: String { sync(); return inner.drawnAddress }
    /// The pointing hand is over the address.
    public var handShown: Bool { reveal.handShown }

    /// Gives the kit's row the menu's light and the click's reveal (nothing is asked of the real mouse or the real highlight).
    private func sync() {
        let l = lit, r = revealed
        if inner.menuLit != l { inner.standInMenuLit(l) }
        if inner.pointerStandIn != r { inner.pointer(r) }
    }
    public override func viewWillDraw() { sync(); super.viewWillDraw() }
    public override func draw(_ dirty: NSRect) { sync(); super.draw(dirty) }

    // MARK: the pointer

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    public override func mouseEntered(with e: NSEvent) { hover(at: convert(e.locationInWindow, from: nil)); needsDisplay = true }
    public override func mouseMoved(with e: NSEvent) { hover(at: convert(e.locationInWindow, from: nil)) }
    public override func mouseExited(with e: NSEvent) { hover(at: nil); needsDisplay = true }
    public override func cursorUpdate(with e: NSEvent) { hover(at: convert(e.locationInWindow, from: nil)) }

    /// The pointer at a point of the row (nil: it left). Resting on the address shows nothing but the pointing hand;
    /// leaving the address ends a click's reveal.
    public func hover(at p: NSPoint?) {
        let over = p.map(onAddress) ?? false
        let ended = reveal.pointer(over: over)
        reveal.hand(over && row.enabled && inner.blurred && !reveal.on)
        if ended { sync(); needsDisplay = true }
    }

    // MARK: acting

    /// A click is a release on the row: one released outside it (the press was on it) does nothing.
    public override func mouseUp(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if bounds.contains(p) { click(at: p) }
    }

    /// A click at a point of the row. On a blurred address it shows it and the menu stays open; anywhere else, or on an
    /// address that reads already, it is the row's click: the menu closes, then the row's action runs.
    public func click(at p: NSPoint) {
        guard row.enabled else { return }
        if reveal.click(onAddress: onAddress(p), blurred: inner.blurred) {
            reveal.hand(false)
            sync()
            needsDisplay = true
            return
        }
        press()
    }

    /// The row's action, as a click beside the address does it (nothing while disabled).
    public func press() { inner.press() }
    /// Return on the lit row (the item's action).
    @objc public func fire() { inner.fire() }

    // MARK: the menu closed

    private func menuClosed() {
        reveal.reset(); reveal.hand(false)
        inner.standInMenuLit(nil); inner.pointer(nil)
        needsDisplay = true
    }
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { menuClosed() }
    }

    // MARK: VoiceOver (the kit's words; a press does what a click beside the address does)

    public override func accessibilityLabel() -> String? { inner.accessibilityLabel() }
    public override func accessibilityValue() -> Any? { inner.accessibilityValue() }
    public override func accessibilityHelp() -> String? { inner.accessibilityHelp() }
    public override func accessibilityPerformPress() -> Bool { inner.accessibilityPerformPress() }
}
