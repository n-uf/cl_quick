// InlinePage: an html block's page shown in place, inside its code block (QCCodeBlock in quick_ui), once the block
// is complete (its fence closed: never while it streams, never reloaded per token). ```html shows the page first,
// ```html code the code first; the block's Code | Page switch decides after that, and Copy copies the code either way.
//
// The views are quick_ui's (Modules/quick_ui/InlinePage.swift: the host in the chat, its still picture, the switch), which know nothing of
// WebKit. This is the page itself: QCLivePage runs one host, makes the web view, loads, measures and photographs it, and puts it into
// the host as a plain view; QCInlinePages keeps them all and says which one is live.
//
// The page is the Preview window's isolated document (HTMLPreview.swift: `makeWebView`, the same block-all rule list
// compiled once per run, the same page policy, the same navigation rule), in a host of its own:
//   - HEIGHT: the page shows at its content's height, capped at about half the panel's; a taller one scrolls inside the
//     block. It is measured after the load in our own content world (`.defaultClient`, the click guard's: the page's
//     JavaScript stays off), with the web view laid out at the cap, so a page that fills its viewport shows at the cap.
//     A height that changes while the block's top is above the view moves the chat by as much (QCChatScroll
//     `heightWillChange`), so a page never pulls the reader; while following, the end stays in view as always.
//   - ONE LIVE VIEWER: only one page in the whole run has a web view. The page that goes live is the one in view, chosen
//     when the chat has been still for a moment (QCInlinePageLayout.settle): a page never shown before first, then the
//     live one if it is still in view, else the one most in view; the pointer resting on a still picture wakes that one
//     at once. The page that stops being live is photographed (`takeSnapshot`, with its scroll position) and its web
//     view released; the picture stands in its place (memory only, dropped with the chat) until it is live again, so
//     nothing animates off screen. A rule list that can't be compiled leaves the block as code, and it says so.
//   - THE WHEEL: a gesture latches where it starts. Over a page it scrolls the page; one that starts with the page at its
//     end in that direction (or with nothing to scroll), and one begun over the chat, goes to the chat. Our script reports
//     which ends the page is at; a still picture never takes the wheel.
//   - THE KEYBOARD: a click in a page may give it the keyboard (to select and ⌘C); typing goes on to the chat's field, and
//     a click that selects nothing gives the keyboard back to the field.
//   - CLIPPED: the page is a subview of its host and drawn inside it (rounded at the block's bottom corners); the block's
//     top row stays above it.
// Nothing about a page is written anywhere: the memos (height, still picture, scroll position) are in memory only.

import AppKit
import quick_ui
import WebKit

extension QCInlinePageLayout {
    /// The chat still for this long after a scroll (or a change) before the page in view goes live.
    static var settle: TimeInterval = 0.2
    /// A load, a measure or a snapshot that hasn't answered in this long is given up (the web process is gone).
    static let giveUp: TimeInterval = 8

    /// Our measure of the page's content, in our own world (the page's JavaScript is off): the bottom of everything in the
    /// body (text and elements alike, by a range over it) plus the body's own bottom padding, border and margin and the
    /// last element's margin; and the document's scroll height when it overflows the viewport (which is the cap while
    /// measuring). A page that fills its viewport (height: 100vh) measures at the cap.
    static let measureScript = """
    (function () {
      var d = document.documentElement, b = document.body, y = window.scrollY || 0, h = 0;
      if (b) {
        var r = document.createRange(); r.selectNodeContents(b);
        var bs = getComputedStyle(b), last = b.lastElementChild;
        h = r.getBoundingClientRect().bottom + y + (parseFloat(bs.paddingBottom) || 0) + (parseFloat(bs.borderBottomWidth) || 0)
          + (parseFloat(bs.marginBottom) || 0) + (last ? (parseFloat(getComputedStyle(last).marginBottom) || 0) : 0);
      }
      if (d.scrollHeight > window.innerHeight + 1) h = Math.max(h, d.scrollHeight);
      return Math.ceil(h);
    })()
    """
    /// A number one of our scripts answered: finite and not negative, else nil (a NaN or an infinity never becomes a height
    /// or a scroll position).
    static func number(_ r: Result<Any, Error>) -> CGFloat? {
        guard let d = (try? r.get()) as? Double, d.isFinite, d >= 0 else { return nil }
        return CGFloat(d)
    }

    /// Ours too: tells the host which ends of the page the document's scroll is at ("t", "b", "tb" or ""), whenever that
    /// changes, and turns the root's overscroll off (no rubber band inside the block to swallow a wheel meant for the chat).
    static let edgeScript = """
    (function () {
      var last = null;
      function edge() {
        var s = document.scrollingElement || document.documentElement;
        var v = (s.scrollTop <= 0 ? 't' : '') + (s.scrollTop + window.innerHeight >= s.scrollHeight - 1 ? 'b' : '');
        if (v !== last) { last = v; window.webkit.messageHandlers.qcPage.postMessage(v); }
      }
      window.addEventListener('scroll', edge, { capture: true, passive: true });
      window.addEventListener('resize', edge);
      document.addEventListener('DOMContentLoaded', function () { document.documentElement.style.overscrollBehavior = 'none'; edge(); });
    })();
    """
}

/// Every page host of the run, and the one live web view.
final class QCInlinePages {
    static let shared = QCInlinePages()

    /// What is kept of a page between its live turns (memory only): its content's height (at `width`), the height it showed
    /// at, its last still picture and where it was scrolled to.
    struct Memo {
        var content: CGFloat
        var shown: CGFloat
        var width: CGFloat
        var still: NSImage?
        var scrollY: CGFloat = 0
    }
    /// By the page's text (two identical blocks share a memo: they look the same).
    private(set) var memos: [String: Memo] = [:]
    private struct Weak { weak var page: QCLivePage? }
    private var registered: [Weak] = []
    /// The page whose web view is live (or loading to be): one at most.
    private(set) weak var live: QCLivePage?
    /// Checks: every step ("live", "still", "dropped", "failed"), with the page's first characters.
    var trace: (String) -> Void = { _ in }
    /// Checks: web views of pages alive now, the most alive at once, and the loads started, in this run.
    private(set) var alive = 0, mostAlive = 0, loads = 0
    private var pending: DispatchWorkItem?
    private var switching = false, again = false
    private weak var wanted: QCLivePage?

    var pages: [QCLivePage] { registered.compactMap(\.page) }

    func register(_ p: QCLivePage) {
        registered.removeAll { $0.page == nil || $0.page === p }
        registered.append(Weak(page: p))
        scheduleUpdate()
    }
    func unregister(_ p: QCLivePage) {
        registered.removeAll { $0.page == nil || $0.page === p }
        if live === p { live = nil }
        scheduleUpdate()
    }

    /// A page let its web view go outside a switch (a crash, its text replaced, a load given up): it is no longer the live
    /// one, so the next update can make a page live again.
    func lost(_ p: QCLivePage) { if live === p { live = nil } }

    func memo(_ html: String) -> Memo? { memos[html] }
    func setMemo(_ html: String, _ m: Memo) { memos[html] = m }
    func edit(_ html: String, _ change: (inout Memo) -> Void) {
        guard var m = memos[html] else { return }
        change(&m)
        memos[html] = m
    }

    /// The chat has no turns any more (a new chat, an ended chat left, a send after it ended): every height, still picture
    /// and scroll position goes at once, with the chat.
    func forgetAll() { memos = [:] }

    func madeWebView() { alive += 1; loads += 1; mostAlive = max(mostAlive, alive) }
    func releasedWebView() { alive -= 1 }
    /// Checks: the most-alive count starts again from what is alive now.
    func resetMost() { mostAlive = alive }

    /// Something moved or changed: the page in view is decided once the chat has been still for a moment, or once it has
    /// waited three such moments (an answer streaming on below a page that has just closed moves the view at every token:
    /// the page must not wait for the stream to pause).
    func scheduleUpdate() {
        if pending != nil, let since = pendingSince, Date().timeIntervalSince(since) > 3 * QCInlinePageLayout.settle { return }
        if pending == nil { pendingSince = Date() }
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.update() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + QCInlinePageLayout.settle, execute: w)
    }
    private var pendingSince: Date?

    /// The pointer came to a still picture: that page goes live now.
    func wake(_ p: QCLivePage) {
        guard p !== live, p.inView else { return }
        wanted = p
        update()
    }

    /// The page that should be live: one never shown before, first; else the live one while it is in view; else the one
    /// most in view (or the one the pointer woke). None in view: none.
    func pick() -> QCLivePage? {
        let shown = pages.filter { $0.inView && !$0.failed && $0.crashes < 2 }
        if let w = wanted, shown.contains(where: { $0 === w }) { return w }
        if let fresh = shown.first(where: { memos[$0.html] == nil && $0.tries == 0 }) { return fresh }
        if let l = live, shown.contains(where: { $0 === l }) { return l }
        return shown.max { $0.areaInView < $1.areaInView }
    }

    /// Makes the picked page live: the live one is photographed and let go first, so there is never a second web view.
    func update() {
        pending?.cancel(); pending = nil; pendingSince = nil
        guard !switching else { again = true; return }
        let next = pick()
        wanted = nil
        guard next !== live else { return }
        switching = true
        let start = { [weak self] in
            guard let self else { return }
            guard let n = next, n.window != nil else { return self.finish() }
            self.live = n
            n.goLive { [weak self] in self?.finish() }
        }
        if let l = live {
            live = nil
            l.retire(then: start)
        } else { start() }
    }

    private func finish() {
        switching = false
        if live?.hasWebView == false { live = nil }       // its load failed or it went away meanwhile
        if again || wanted != nil { again = false; update() }
    }

    /// Checks: whether a switch is under way.
    var busy: Bool { switching || pending != nil }

    /// Pictures (cl_quick_render): a picture can't draw a web view, so it draws the still pictures its own tool makes off screen
    /// (Tools/render/SamplePictures.swift); the width each page's block had in the picture's layout pass is noted here for it.
    var renderWidths: [String: CGFloat] = [:]

    /// What quick_ui's views of a page ask.
    var source: QCPageSource {
        QCPageSource(kept: { [unowned self] in memo($0).map { ($0.shown, $0.still) } }, host: { QCLivePage.host($0) },
                     drawn: { [unowned self] in renderWidths[$0] = $1 })
    }
}

/// One page in the chat: it runs its host (quick_ui's QCInlinePageView, which holds it), whose web view it makes while the page is the live
/// one and whose still picture it leaves there otherwise.
final class QCLivePage: NSObject, QCPageRunner, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private(set) var html: String
    private(set) weak var host: QCInlinePageView?
    /// False for a render's page: it is driven by hand, never picked.
    var managed = true
    /// Loads begun (a page whose load failed isn't put first again as "never shown").
    private(set) var tries = 0
    /// Its web content process ended under it this many times: made again after the first, never after the second.
    private(set) var crashes = 0

    enum State { case idle, starting, live, retiring }
    private(set) var state = State.idle
    private(set) var failed = false
    private(set) var page: QCPreviewWebView?
    private var allowInitialLoad = false
    private var ready: (() -> Void)?
    private var generation = 0
    /// Which ends of its document the page is scrolled to (our script says, whenever it changes).
    private(set) var atTop = true, atBottom = true
    /// Who takes the rest of the wheel gesture under way: the chat (true) or the page (false); nil between gestures.
    private var wheelToChat: Bool?
    private var observers: [NSObjectProtocol] = []
    private var remeasure: DispatchWorkItem?

    var hasWebView: Bool { page != nil }

    private init(html: String, host: QCInlinePageView) { self.html = html; self.host = host }

    /// A host in the chat for a page, with what runs it.
    static func host(_ html: String) -> QCInlinePageView {
        let v = QCInlinePageView()
        let page = QCLivePage(html: html, host: v)
        v.runner = page
        page.showStill()
        return v
    }

    // MARK: where it is

    var window: NSWindow? { host?.window }
    private var cap: CGFloat { host?.cap ?? 0 }
    private var width: CGFloat { host?.bounds.width ?? 0 }
    private var height: CGFloat { host?.frame.height ?? 0 }
    var inView: Bool { host?.inView ?? false }
    /// How much of it is in view.
    var areaInView: CGFloat { host.map { $0.visibleRect.height * $0.visibleRect.width } ?? 0 }

    func moved(to window: NSWindow?) {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        let pages = QCInlinePages.shared
        guard let w = window else {
            drop()
            pages.unregister(self)
            return
        }
        guard managed else { return }
        let nc = NotificationCenter.default
        let changed: (Notification) -> Void = { _ in pages.scheduleUpdate() }
        observers.append(nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: w, queue: .main, using: changed))
        observers.append(nc.addObserver(forName: NSWindow.didResizeNotification, object: w, queue: .main) { [weak self] _ in self?.capChanged() })
        if let clip = host?.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            observers.append(nc.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main, using: changed))
        }
        pages.register(self)
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func resized(wider: Bool) {
        if wider, state == .live { scheduleRemeasure() }
        if managed { QCInlinePages.shared.scheduleUpdate() }
    }

    /// A still picture under the pointer wakes its page.
    func pointed() { if managed, state == .idle, !failed { QCInlinePages.shared.wake(self) } }

    // MARK: live and still

    /// The block now shows another text (a reused view): back to its picture, and decided again.
    func replace(_ text: String) {
        guard text != html else { return }
        drop()
        html = text
        failed = false
        tries = 0; crashes = 0           // another page: never shown yet
        showStill()
        QCInlinePages.shared.scheduleUpdate()
    }

    /// Makes the web view and loads the page under its still picture (or the block's fill); `done` once it is measured and
    /// on show, or given up.
    func goLive(_ done: @escaping () -> Void) {
        guard state == .idle, !failed else { return done() }
        state = .starting
        tries += 1
        generation += 1
        let mine = generation
        ready = done
        DispatchQueue.main.asyncAfter(deadline: .now() + QCInlinePageLayout.giveUp) { [weak self] in
            guard let self, self.generation == mine, self.state == .starting else { return }
            self.drop()
        }
        QCHTMLPreview.withRules { [weak self] list in
            guard let self, self.generation == mine, self.state == .starting, self.window != nil else { return }
            guard let list else { return self.fail() }
            let view = QCHTMLPreview.makeWebView(rules: list)
            let content = view.configuration.userContentController
            content.addUserScript(WKUserScript(source: QCInlinePageLayout.edgeScript, injectionTime: .atDocumentStart,
                                               forMainFrameOnly: true, in: .defaultClient))
            content.add(QCWeakScriptHandler(self), contentWorld: .defaultClient, name: "qcPage")
            view.navigationDelegate = self
            view.uiDelegate = self
            view.wheel = { [weak self] e in self?.wheel(e) ?? false }
            view.key = { [weak self] e in self?.typed(e) ?? false }
            view.clicked = { [weak self] in self?.clickEnded() }
            self.page = view
            QCInlinePages.shared.madeWebView()
            self.host?.measuring = true
            self.host?.put(view)                     // under the picture, not on show, until it is measured
            self.atTop = true; self.atBottom = true; self.wheelToChat = nil
            self.allowInitialLoad = true
            QCInlinePages.shared.trace("load \(self.traceName)")
            QCHTMLPreview.load(self.html, in: view)
        }
    }

    /// Measured: the block takes its height, the page its scroll position, and the page shows in place of the picture.
    private func measured(_ content: CGFloat) {
        guard let p = page, state == .starting else { return }
        let pages = QCInlinePages.shared
        let before = pages.memo(html)
        let shown = min(max(content, QCInlinePageLayout.least), cap)
        pages.setMemo(html, .init(content: content, shown: shown, width: width, still: before?.still, scrollY: before?.scrollY ?? 0))
        host?.setShown(shown)
        state = .live
        DispatchQueue.main.async { [weak self] in          // after the block has its height: the page, then no picture
            guard let self, self.page === p else { return }
            self.host?.measuring = false
            if let y = before?.scrollY, y > 0 { self.scrollPage(to: y) }
            self.host?.showLive()
        }
        pages.trace("live \(traceName)")
        let r = ready; ready = nil
        r?()
    }

    /// No longer the page in view: photographed (with its scroll position), then the web view goes; the picture stays.
    func retire(then done: @escaping () -> Void) {
        guard let p = page, state == .live else { drop(); return done() }
        state = .retiring
        let key = html                     // the page photographed, whatever the block shows by the time the picture comes
        var once = false
        let finish: (NSImage?, CGFloat?) -> Void = { [weak self] image, y in
            guard !once else { return }
            once = true
            QCInlinePages.shared.edit(key) { m in
                if let image { m.still = image }
                if let y { m.scrollY = y }
            }
            if let self, self.page === p {
                self.drop()
                QCInlinePages.shared.trace("still \(self.traceName)")
            }
            done()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + QCInlinePageLayout.giveUp) { finish(nil, nil) }
        p.evaluateJavaScript("(document.scrollingElement || document.documentElement).scrollTop", in: nil, in: .defaultClient) { r in
            let y = QCInlinePageLayout.number(r)
            let cfg = WKSnapshotConfiguration()
            cfg.rect = p.bounds
            p.takeSnapshot(with: cfg) { image, _ in finish(image, y) }
        }
    }

    /// The web view goes, at once: no navigation, no delegate, no handler; the picture (or the block's fill) shows.
    func drop() {
        generation += 1
        allowInitialLoad = false
        remeasure?.cancel(); remeasure = nil
        if let p = page {
            p.stopLoading()
            p.navigationDelegate = nil
            p.uiDelegate = nil
            p.wheel = nil; p.key = nil; p.clicked = nil
            if let w = window as? QuickChatPanel, w.firstResponder === p { w.focusField() }      // the keyboard isn't lost with it
            p.configuration.userContentController.removeAllScriptMessageHandlers()
            host?.takeOut()
            page = nil
            QCInlinePages.shared.releasedWebView()
            QCInlinePages.shared.trace("dropped \(traceName)")
        }
        state = .idle
        showStill()
        QCInlinePages.shared.lost(self)       // never left as the live one with no web view
        let r = ready; ready = nil
        r?()
    }

    private func fail() {
        failed = true
        state = .idle
        QCInlinePages.shared.trace("failed \(traceName)")
        let r = ready; ready = nil
        r?()
        host?.onFail()
    }

    private func showStill() { host?.show(still: QCInlinePages.shared.memo(html)?.still) }

    /// Checks and renders: the page's document scrolled to `y` (our world; the page's JavaScript stays off).
    func scrollPage(to y: CGFloat) {
        page?.evaluateJavaScript("window.scrollTo(0, \(Double(y))); 1", in: nil, in: .defaultClient) { _ in }
    }

    /// The panel's height changed (the cap with it) or the column's width: measured again while live; else the memo's height
    /// is capped again.
    private func capChanged() {
        if state == .live { return scheduleRemeasure() }
        guard let m = QCInlinePages.shared.memo(html) else { return }
        let shown = min(max(m.content, QCInlinePageLayout.least), cap)
        if abs(shown - height) > 0.5 { host?.setShown(shown) }
    }

    private func scheduleRemeasure() {
        remeasure?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.measureAgain() }
        remeasure = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }

    private func measureAgain() {
        guard let p = page, state == .live else { return }
        host?.measuring = true
        p.evaluateJavaScript(QCInlinePageLayout.measureScript, in: nil, in: .defaultClient) { [weak self] r in
            guard let self, self.page === p else { return }
            let content = QCInlinePageLayout.number(r) ?? self.height
            let shown = min(max(content, QCInlinePageLayout.least), self.cap)
            QCInlinePages.shared.edit(self.html) { m in m.content = content; m.shown = shown; m.width = self.width }
            self.host?.setShown(shown)
            DispatchQueue.main.async { [weak self] in self?.host?.measuring = false }
        }
    }

    /// The page's first characters, for a check's trace.
    var traceName: String { String(html.prefix(24)).replacingOccurrences(of: "\n", with: " ") }

    // MARK: the wheel

    /// Whether the page has more than it shows (its content taller than the block).
    var scrollable: Bool { (QCInlinePages.shared.memo(html)?.content ?? 0) > height + 1 }

    /// When the trackpad gesture this view saw ended (its momentum may follow, at once).
    private var gestureEnded: Date?

    /// One wheel event over the live page: true when it went on to the chat. A gesture LATCHES, as AppKit's nested scroll
    /// views and Safari do: its first event over the page decides who takes all of it, its momentum included. The page takes
    /// it unless it has nothing to scroll or is already at its end in that direction; then the chat does. So a page scrolled
    /// to its end stops there, and the next swipe goes on to the chat: no gesture is split, so the chat never gets the middle
    /// of one without its start, and the page never loses one without its end. A gesture begun elsewhere (the chat's flick or
    /// its momentum passing over the page) stays the chat's. A wheel with no phases (a mouse) decides each event.
    func wheel(_ e: NSEvent) -> Bool {
        let dy = e.scrollingDeltaY, dx = e.scrollingDeltaX
        func chatTakes() -> Bool {
            guard scrollable else { return true }
            if abs(dx) > abs(dy) { return false }            // sideways is the page's
            if dy > 0 { return atTop }
            if dy < 0 { return atBottom }
            return false
        }
        let plain = e.phase.isEmpty && e.momentumPhase.isEmpty
        if plain || e.phase.contains(.began) || e.phase.contains(.mayBegin) {
            wheelToChat = chatTakes(); gestureEnded = nil
        } else if let end = gestureEnded {
            // the gesture seen here has ended: only its own momentum, starting at once, goes on with the same owner
            if !(e.momentumPhase.contains(.began) && Date().timeIntervalSince(end) < 0.25) { wheelToChat = nil }
            gestureEnded = nil
        }
        if wheelToChat == nil { wheelToChat = true }             // its start was never seen here: begun over the chat
        let toChat = wheelToChat ?? true
        if plain || e.phase.contains(.cancelled) || e.momentumPhase.contains(.ended) || e.momentumPhase.contains(.cancelled) {
            wheelToChat = nil; gestureEnded = nil
        } else if e.phase.contains(.ended) { gestureEnded = Date() }
        guard toChat, let chat = host?.enclosingScrollView else { return false }
        Self.handOn(chat, e)
        return true
    }

    /// How a wheel event goes on to the chat: its scroll view's own handling (a check records it instead: an event made in a
    /// check has no window, and AppKit's scroll view doesn't act on it).
    static var handOn: (NSScrollView, NSEvent) -> Void = { $0.scrollWheel(with: $1) }

    // MARK: WKScriptMessageHandler (our world only: the page's own scripts are off and can't reach it)

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let s = message.body as? String, message.webView === page else { return }
        atTop = s.contains("t"); atBottom = s.contains("b")
    }

    // MARK: navigation: the Preview window's rule (HTMLPreview.swift)

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        preferences.allowsContentJavaScript = false
        let policy = QCHTMLPreview.policy(allowInitial: &allowInitialLoad, isMainFrame: navigationAction.targetFrame?.isMainFrame ?? false,
                                          type: navigationAction.navigationType, download: navigationAction.shouldPerformDownload)
        QCInlinePages.shared.trace("decide \(navigationAction.navigationType.rawValue) \(navigationAction.request.url?.path ?? "-") \(policy == .allow ? "allow" : "cancel")")
        decisionHandler(policy, preferences)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(QCHTMLPreview.responsePolicy(canShow: navigationResponse.canShowMIMEType))
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = nil
        download.cancel(nil)
    }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = nil
        download.cancel(nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === page, state == .starting else { return }
        QCInlinePages.shared.trace("finished \(traceName)")
        webView.evaluateJavaScript(QCInlinePageLayout.measureScript, in: nil, in: .defaultClient) { [weak self] r in
            guard let self, self.page === webView else { return }
            self.measured(QCInlinePageLayout.number(r) ?? QCInlinePageLayout.placeholder)
        }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { loadFailed(webView) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { loadFailed(webView) }

    /// The initial load itself failed (a later, cancelled navigation is no failure of the page on show).
    private func loadFailed(_ webView: WKWebView) {
        guard webView === page, state == .starting else { return }
        QCInlinePages.shared.trace("failed load \(traceName)")
        drop()
    }

    /// The web content process went away: the page is let go and made again while it is in view, once; a page whose
    /// process ends a second time stays its still picture (no crash loop).
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === page else { return }
        crashes += 1
        QCInlinePages.shared.trace("crashed \(traceName)")
        drop()
        QCInlinePages.shared.scheduleUpdate()
    }

    // MARK: the keyboard: typing belongs to the chat's field

    /// A key while the page has the keyboard (a click put it there): ⌘ keys stay the page's (⌘C copies its selection, ⌘A
    /// selects it all); anything else is typing meant for the chat, so the field takes the keyboard and gets the key.
    func typed(_ e: NSEvent) -> Bool {
        guard !e.modifierFlags.contains(.command), let w = window as? QuickChatPanel else { return false }
        w.focusField()
        guard let f = w.firstResponder, f !== page else { return false }
        w.sendEvent(e)
        return true
    }

    /// A click in the page ended: with nothing selected the keyboard goes back to the field; a selection keeps it (to copy).
    func clickEnded() {
        guard let p = page else { return }
        p.evaluateJavaScript("String(window.getSelection() || '')", in: nil, in: .defaultClient) { [weak self] r in
            guard let self, self.page === p, let w = self.window as? QuickChatPanel, w.firstResponder === p else { return }
            if ((try? r.get()) as? String ?? "").isEmpty { w.focusField() }
        }
    }
}

/// Holds the host weakly: the content controller keeps its handlers.
final class QCWeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(c, didReceive: message)
    }
}
