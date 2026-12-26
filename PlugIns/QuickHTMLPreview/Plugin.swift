// QuickHTMLPreview.bundle: everything of WebKit that cl_quick has, in a plug-in of its own, so that the app links none of it and loads it
// only when a page is first shown (Sources/PreviewLoader.swift). Sources/PreviewBridge.swift, compiled in here too, is all the two
// know of each other: the app hands over the text, sealed under the page policy, the rules and the scripts; this makes the web
// view. scripts/preview-bundle.sh builds it.
//
// The isolation, all of it in place before the first load (Sources/HTMLPreview.swift says what the app adds to it):
//   - a non-persistent website data store (nothing is stored on the Mac);
//   - JavaScript off (`allowsContentJavaScript`, also set again in every navigation's preferences);
//   - Safe Browsing off (`isFraudulentWebsiteWarningEnabled`): it asks a service about a URL before the delegate is asked;
//   - link previews off (`allowsLinkPreview`): a force-click would open a Quick Look popover loading the real page;
//   - the block-all rule list the app had compiled, without which no page is made;
//   - the app's click guard, a user script in our own world, not switched off with the page's JavaScript;
//   - one load, the app's text with no address of its own; every other navigation, new window and download refused (Page.swift);
//   - no item but Copy in the right-click menu, no Quick Look, nothing dropped on the page (WebView.swift).

import AppKit
import WebKit

@objc(QCQuickHTMLPreviewPlugin) final class QCQuickHTMLPreviewPlugin: NSObject, QCPreviewPlugin {
    let contract = qcPreviewContract

    func compile(rules: String, named: String, in folder: URL, done: @escaping (NSObject?) -> Void) {
        guard let store = WKContentRuleListStore(url: folder) else { return done(nil) }
        store.compileContentRuleList(forIdentifier: named, encodedContentRuleList: rules) { list, error in
            DispatchQueue.main.async { done(error == nil ? list : nil) }
        }
    }

    func page(rules: NSObject, addRules: Bool, clickGuard: String?, edges: String?, owner: QCPreviewOwner) -> QCPreviewPage? {
        guard let rules = rules as? WKContentRuleList else { return nil }
        let config = WKWebViewConfiguration(), content = config.userContentController
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        // Safe Browsing asks Google/Apple about a navigation's URL before the delegate is asked: no lookups
        config.preferences.isFraudulentWebsiteWarningEnabled = false
        if addRules {
            content.add(rules)
            owner.pageStep("add rules")
        }
        // a click on a link (or an <area>) is stopped before WebKit acts on it: WebKit opens a connection to the link's host
        // ahead of asking the delegate, and sends an <a ping> beforehand, whatever the rules and the policy then say. This
        // runs in a world of our own, which the JavaScript switch above (the page's scripts) doesn't turn off.
        if let clickGuard {
            content.addUserScript(WKUserScript(source: clickGuard, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient))
        }
        if let edges {
            content.addUserScript(WKUserScript(source: edges, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        }
        let page = QCWebPage(QCPreviewWebView(frame: .zero, configuration: config), owner: owner)
        if edges != nil { content.add(QCWeakScriptHandler(page), contentWorld: .defaultClient, name: "qcPage") }
        return page
    }
}
