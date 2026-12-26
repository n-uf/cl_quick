// A fenced `html` block in an answer can be looked at: once its fence has closed it shows as its page in place, inside the
// code block (InlinePage.swift: Code | Page, one live web view at most), and its ⤢ opens the block's text as a web page in
// one reusable window. The answer's own text never draws HTML (it stays Markdown and text); each page is a separate,
// isolated document, as Claude Code treats HTML, and every web view of both is made by `makePage` below. The web view itself is
// in a plug-in, QuickHTMLPreview.bundle (PlugIns/QuickHTMLPreview/), loaded when a page is first shown (PreviewLoader.swift):
// nothing in Sources/ imports WebKit. Without the plug-in nothing is loaded and the window says so. Every setting
// that isolates a page, all in place before the first load (and the loopback probe in Checks/panel sees whether the whole
// still keeps every vector off the network, in the window and in the chat):
//   - in the plug-in: a non-persistent website data store, JavaScript off, Safe Browsing off, link previews off, a right-click
//     menu with only its Copy items, no Quick Look, nothing to be dropped on the page, one load and no other navigation (a
//     clicked link, a redirect, a meta refresh, a frame opens nothing), no new windows, no downloads;
//   - a content rule list that blocks every load (url-filter ".*"), compiled once per run in a temporary folder that is
//     removed at once (stale ones are swept at launch) and added before the page is loaded; when it can't be compiled
//     nothing is loaded and the window says so;
//   - a Content-Security-Policy before anything of the page (PagePolicy.swift): inline styles and data: images, and nothing
//     else, whatever the page itself says; both views load through `load(_:in:)` below, the one place that does, so a page is
//     sealed before the plug-in sees it;
//   - a user script of ours (in its own world, not switched off with the page's JavaScript) that cancels every click,
//     auxclick, submit and Enter, with no test of the target: WebKit connects to a link's host, and sends an <a ping>,
//     before the delegate is asked (HTML, SVG and MathML links and links in shadow roots alike); a page in the chat adds
//     one more in the same world, which only tells the app which ends its document is scrolled to (InlinePage.swift).
// The window opens beside the chat panel (floating when there is no room, so the floating panel can't hide it; it then
// hides when cl_quick isn't the active app). Rule lists compile under `<tmp>/<bundle id>/preview-rules`. The web
// view exists only from a press on Preview to the window's closing; closing releases the window and the view.

import AppKit
import quick_ui

extension QCPreviewPage {
    /// The page's web view, as a plain view: how the app asks for it everywhere (`view` itself leaves one more hold on it in the pool).
    var shown: NSView? { autoreleasepool { view } }
}

final class QCHTMLPreview: NSObject, QCPreviewOwner, NSWindowDelegate {
    static let shared = QCHTMLPreview()
    /// Checks turn it off: the window is built and loaded but never ordered in, and cl_quick isn't activated.
    static var reveal = true
    /// Checks: each step of a load, in order ("compile", "add rules", "load"), and when it finished or failed.
    var trace: (String) -> Void = { _ in }

    private(set) var window: NSWindow?
    /// The page on show, with its web view.
    private(set) var web: QCPreviewPage?
    private var generation = 0

    /// Blocks every load: images, styles, scripts, frames, fonts, anything with a URL.
    static let blockAll = #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}}]"#
    static let ruleListName = "cl_quick.preview.block-all"
    /// What gets compiled: `blockAll`. A check sets another to see a rule list that can't be compiled.
    static var encodedRules = blockAll
    /// Checks only: false leaves the rules out, to see that the network probe notices (never false in the app).
    static var addRules = true
    /// Checks only: false leaves the click guard out (never false in the app).
    static var addGuard = true
    /// Checks only: false loads the page without its policy, to see what the other walls hold by themselves (never false in the app).
    static var addPolicy = true
    /// Capturing listeners on the window that cancel EVERY click and auxclick, with no test of the target (an HTML, SVG or
    /// MathML link, or one inside a shadow root, which retargets the event to its host, all have the click as their
    /// default action: the link's ping and WebKit's preconnect start from it), every form submit, and every Enter key (an
    /// input's implicit submit: a submit inside a shadow root never reaches the window, and a closed root hides its input
    /// from the event's path, so the key can't be told by its target). Selecting and copying text are neither. It sets
    /// `window.__qcGuard` in its own world, which a check reads.
    static let guardScript = """
    (function () {
      window.__qcGuard = 1;
      var stop = function (e) { e.preventDefault(); e.stopImmediatePropagation(); };
      window.addEventListener('click', stop, true);
      window.addEventListener('auxclick', stop, true);
      window.addEventListener('submit', stop, true);
      ['keydown', 'keypress'].forEach(function (k) {
        window.addEventListener(k, function (e) { if (e.key === 'Enter') stop(e); }, true);
      });
    })();
    """

    /// Preview pressed: the window (made on the first press) shows `html` as a page, replacing what it showed.
    func show(_ html: String) {
        generation += 1
        let mine = generation
        let w = window ?? makeWindow()
        window = w
        if Self.reveal {
            if !w.isVisible { place(w) }
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
        }
        dropWebView()
        trace("compile")
        Self.withRules { [weak self] list in
            guard let self, self.generation == mine, let w = self.window else { return }     // closed or replaced meanwhile
            guard let list, let page = Self.makePage(rules: list, owner: self), let view = page.shown else {
                return self.failed(w, "The preview can't be made safe, so it isn't shown.")
            }
            self.web = page
            view.frame = NSRect(origin: .zero, size: w.contentLayoutRect.size)
            view.autoresizingMask = [.width, .height]
            w.contentView = view
            Self.load(html, in: page)
        }
    }

    /// The one way a page gets into a web view, the window's and the chat's (InlinePage.swift): under the page policy, with no
    /// address of its own.
    static func load(_ html: String, in page: QCPreviewPage) {
        page.load(addPolicy ? QCPagePolicy.sealed(html) : html)
    }

    // MARK: the rule list

    /// The compiled list, kept for the run: compiled once, for the encoded rules it was made from.
    private static var compiled: (rules: String, list: NSObject)?
    private static var compiling = false
    private static var waiting: [(NSObject?) -> Void] = []
    /// Checks: how many lists were compiled, and the folders they were compiled in (each removed as soon as it was done).
    private(set) static var compiles = 0
    private(set) static var compileFolders: [URL] = []
    /// Where lists are compiled: a parent of our own under the temporary folder (`<tmp>/<bundle id>/preview-rules`), one
    /// folder per compile. Nothing outside it is ever touched.
    static var rulesParent: URL {
        URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.n-uf.cl-quick", isDirectory: true)
            .appendingPathComponent("preview-rules", isDirectory: true)
    }

    /// The block-all list: the one compiled before, or a new one (main thread; `done` gets nil when it can't be compiled, or when
    /// the plug-in isn't there or isn't to be trusted). Every page asks for it first, so this is where the plug-in is loaded.
    static func withRules(_ done: @escaping (NSObject?) -> Void) {
        guard let plugin = QCPreviewLoader.load() else { return done(nil) }
        let encoded = encodedRules
        if let c = compiled, c.rules == encoded { return done(c.list) }
        waiting.append(done)
        guard !compiling else { return }
        compiling = true
        compiles += 1
        try? FileManager.default.createDirectory(at: rulesParent, withIntermediateDirectories: true)
        let folder = rulesParent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        compileFolders.append(folder)
        plugin.compile(rules: encoded, named: ruleListName, in: folder) { list in
            try? FileManager.default.removeItem(at: folder)          // the compiled list is in memory: nothing stays on disk
            if let list { compiled = (encoded, list) }
            compiling = false
            let all = waiting
            waiting = []
            for d in all { d(list) }
        }
    }

    /// Checks: the next press compiles again.
    static func forgetCompiledRules() { compiled = nil }

    /// At launch: folders a crash left behind (one is made only while a list compiles) go. Only inside `dir` (our own
    /// parent), and not the ones younger than `age` seconds: a second instance may be compiling in one right now.
    static func sweepStaleFolders(in dir: URL = rulesParent, olderThan age: TimeInterval = 60) {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        for n in names {
            let url = dir.appendingPathComponent(n)
            let made = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date ?? .distantPast
            if Date().timeIntervalSince(made) >= age { try? fm.removeItem(at: url) }
        }
    }

    /// A page with the isolation set and the block-all rules added; nothing is loaded yet. `edges`: a page in the chat's own
    /// script. Nil when the plug-in can't make one.
    /// (In a pool of its own, as `shown` above: what the plug-in hands over is autoreleased, and a page that was let go would else live, web
    /// process and all, until the app's own pool drains, which with no event coming can be long.)
    static func makePage(rules: NSObject, edges: String? = nil, owner: QCPreviewOwner) -> QCPreviewPage? {
        autoreleasepool {
            QCPreviewLoader.load()?.page(rules: rules, addRules: addRules, clickGuard: addGuard ? guardScript : nil, edges: edges, owner: owner)
        }
    }

    /// Where a window `size` big goes beside the chat panel on the screen's visible frame: to its right, else to its left,
    /// top lines aligned (kept on the screen), `gap` apart. With no room on either side it is centred and `floating`, so the
    /// floating chat panel never hides it; with no panel showing it is just centred.
    static func placement(panel: NSRect?, screen: NSRect, size: NSSize, gap: CGFloat = 12) -> (origin: NSPoint, floating: Bool) {
        let centred = NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
        guard let p = panel else { return (centred, false) }
        let y = min(max(p.maxY - size.height, screen.minY), max(screen.maxY - size.height, screen.minY))
        if p.maxX + gap + size.width <= screen.maxX { return (NSPoint(x: p.maxX + gap, y: y), false) }
        if p.minX - gap - size.width >= screen.minX { return (NSPoint(x: p.minX - gap - size.width, y: y), false) }
        return (centred, true)
    }

    /// The window opens beside the chat panel, not behind it.
    private func place(_ w: NSWindow) {
        let panel = NSApp.windows.compactMap { $0 as? QuickChatPanel }.first { $0.isVisible }
        guard let screen = (panel?.screen ?? NSScreen.main)?.visibleFrame else { return }
        let r = Self.placement(panel: panel?.frame, screen: screen, size: w.frame.size)
        w.setFrameOrigin(r.origin)
        w.level = r.floating ? .floating : .normal
        w.hidesOnDeactivate = r.floating          // floating over every app would stay on top of the one in use
    }

    private func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = "Preview"
        w.isReleasedWhenClosed = false          // we own it: closing must not free it under a call still on the stack
        w.delegate = self
        w.minSize = NSSize(width: 320, height: 240)
        w.center()
        return w
    }

    private func failed(_ w: NSWindow, _ text: String) {
        trace("failed")
        let label = NSTextField(wrappingLabelWithString: text)
        label.alignment = .center
        label.textColor = .secondaryLabelColor
        w.contentView = label
    }

    /// The page and its view let go: no navigation, no delegate, nothing left running.
    private func dropWebView() {
        if let page = web {
            let view = page.shown
            page.end()
            view?.removeFromSuperview()
        }
        web = nil
        window?.contentView = nil
    }

    func windowWillClose(_ notification: Notification) { close() }

    /// The window closed (or a check closes it): the web view, then the window, are released.
    func close() {
        generation += 1                              // a rule list still compiling finds nobody to show it
        dropWebView()
        let w = window
        window = nil
        w?.delegate = nil
        w?.orderOut(nil)
    }

    // MARK: what the page says (QCPreviewOwner): the window's page keeps its wheel, its keys and its clicks

    func pageStep(_ step: String) { trace(step) }
    func pageFinished() { trace("finished") }
    func pageFailed() { trace("failed load") }
    func pageCrashed() {}
    func pageEdges(_ ends: String) {}
    func pageWheel(_ event: NSEvent) -> Bool { false }
    func pageKey(_ event: NSEvent) -> Bool { false }
    func pageClicked() {}
}
