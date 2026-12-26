// One isolated page: its web view, and the delegate that decides everything the web view asks. It tells its owner, the app, what
// happened, by plain values (Sources/PreviewBridge.swift).

import AppKit
import WebKit

final class QCWebPage: NSObject, QCPreviewPage, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    /// Let go by `end`: WebKit leaves holds on its delegate, this page, in the autorelease pool, and those must not keep the web view and its
    /// process alive with it.
    private var web: QCPreviewWebView?
    private weak var owner: QCPreviewOwner?
    /// Set just before `loadHTMLString`, taken down by the one navigation it lets through.
    private(set) var initialLoadAllowed = false

    init(_ web: QCPreviewWebView, owner: QCPreviewOwner) {
        self.web = web
        self.owner = owner
        super.init()
        // on by default on macOS: a force-click on a link would open a Quick Look popover that loads the real page, outside
        // every rule
        web.allowsLinkPreview = false
        web.navigationDelegate = self
        web.uiDelegate = self
        web.wheel = { [weak self] in self?.owner?.pageWheel($0) ?? false }
        web.key = { [weak self] in self?.owner?.pageKey($0) ?? false }
        web.clicked = { [weak self] in self?.owner?.pageClicked() }
    }

    var view: NSView? { web }

    func load(_ html: String) {
        guard let web else { return }
        initialLoadAllowed = true
        owner?.pageStep("load")
        web.loadHTMLString(html, baseURL: nil)
    }

    func ask(_ script: String, done: @escaping (Any?) -> Void) {
        guard let web else { return done(nil) }
        web.evaluateJavaScript(script, in: nil, in: .defaultClient) { done(try? $0.get()) }
    }

    func picture(_ done: @escaping (NSImage?) -> Void) {
        guard let web else { return done(nil) }
        let whole = WKSnapshotConfiguration()
        whole.rect = web.bounds
        web.takeSnapshot(with: whole) { image, _ in done(image) }
    }

    func end() {
        initialLoadAllowed = false
        owner = nil
        guard let web else { return }
        self.web = nil
        web.stopLoading()
        web.navigationDelegate = nil
        web.uiDelegate = nil
        web.wheel = nil; web.key = nil; web.clicked = nil
        web.configuration.userContentController.removeAllScriptMessageHandlers()
    }

    // MARK: navigation

    /// A click on a link, a redirect, a frame, a form, a script's navigation, a download: all refused.
    func allows(mainFrame: Bool, type: Int, download: Bool) -> Bool {
        guard initialLoadAllowed, mainFrame, type == WKNavigationType.other.rawValue, !download else { return false }
        initialLoadAllowed = false
        return true
    }

    /// Never a download, and nothing that isn't a page.
    func allowsResponse(canShow: Bool) -> Bool { canShow }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        preferences.allowsContentJavaScript = false
        let allowed = allows(mainFrame: action.targetFrame?.isMainFrame ?? false, type: action.navigationType.rawValue, download: action.shouldPerformDownload)
        owner?.pageStep("decide \(action.navigationType.rawValue) \(action.request.url?.path ?? "-") \(allowed ? "allow" : "cancel")")
        decisionHandler(allowed ? .allow : .cancel, preferences)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(allowsResponse(canShow: response.canShowMIMEType) ? .allow : .cancel)
    }

    /// A download that was begun anyway (never by our rule, which refuses what asks for one): stopped at once.
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { stop(download) }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { stop(download) }
    private func stop(_ download: WKDownload) {
        download.delegate = nil
        download.cancel(nil)
        owner?.pageStep("download cancelled")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { owner?.pageFinished() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { owner?.pageFailed() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { owner?.pageFailed() }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { owner?.pageCrashed() }

    /// No new windows, whatever asks (target=_blank, window.open).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? { nil }

    // MARK: the script's word on the scroll (our world only: the page's own scripts are off and can't reach it)

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let ends = message.body as? String, message.webView === web else { return }
        owner?.pageEdges(ends)
    }
}

/// Holds the page weakly: the content controller keeps its handlers.
final class QCWeakScriptHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(c, didReceive: message)
    }
}
