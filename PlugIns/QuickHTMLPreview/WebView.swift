// The web view of a page. Its right-click menu has "Download Linked File", "Download Image" and "Download Media", which start a
// download inside WebKit without asking the navigation delegate or the content rules, and the "Open …" items, which navigate or
// open windows: only the Copy items stay.

import AppKit
import WebKit

@objc(QCPreviewWebView) final class QCPreviewWebView: WKWebView {
    /// The identifiers (WebKit's WKMenuItemIdentifier…) of the items that stay.
    static let keptMenuItems: Set<String> = ["WKMenuItemIdentifierCopy", "WKMenuItemIdentifierCopyImage",
                                             "WKMenuItemIdentifierCopyLink", "WKMenuItemIdentifierCopyMediaLink"]

    override init(frame: NSRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        unregisterDraggedTypes()          // nothing is dropped on the page (a dropped link or file would navigate to it)
    }
    required init?(coder: NSCoder) { fatalError("not from a nib") }
    override func registerForDraggedTypes(_ newTypes: [NSPasteboard.PasteboardType]) {}

    /// The owner decides each wheel event: true, it went on to the chat (the page is at its end, or has nothing to scroll);
    /// false, the page scrolls.
    var wheel: ((NSEvent) -> Bool)?
    override func scrollWheel(with event: NSEvent) {
        if wheel?(event) == true { return }
        super.scrollWheel(with: event)
    }

    /// A key while the page has the keyboard (true: it went to the chat's field instead).
    var key: ((NSEvent) -> Bool)?
    override func keyDown(with event: NSEvent) {
        if key?(event) == true { return }
        super.keyDown(with: event)
    }

    /// Told when a click in the page has ended.
    var clicked: (() -> Void)?
    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        clicked?()
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        Self.filter(menu)
    }

    /// Quick Look on a force-click (or the three-finger tap) is a link preview by another route: nothing.
    override func quickLook(with event: NSEvent) {}

    /// Takes every item but the kept ones out, then the separators left first, last or doubled; no Services submenu.
    static func filter(_ menu: NSMenu) {
        menu.allowsContextMenuPlugIns = false
        for item in menu.items where !item.isSeparatorItem {
            if !(item.identifier.map { keptMenuItems.contains($0.rawValue) } ?? false) { menu.removeItem(item) }
        }
        var i = 0
        while i < menu.items.count {
            let sep = menu.items[i].isSeparatorItem
            if sep && (i == 0 || menu.items[i - 1].isSeparatorItem) { menu.removeItem(at: i) } else { i += 1 }
        }
        while let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
    }
}
