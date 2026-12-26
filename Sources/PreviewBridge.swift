// PreviewBridge: what the app and its preview plug-in say to each other. This one file is compiled into both: into cl_quick with the
// rest of Sources/, and into Contents/PlugIns/QuickHTMLPreview.bundle with PlugIns/QuickHTMLPreview/, which holds everything of
// WebKit. Objective-C protocols only, each under a fixed name: the two programs share no Swift symbol (cl_quick exports none, the
// plug-in needs none of its) and no class, and nothing here names WebKit, so cl_quick links none of it.
//
// The app decides what is shown and under which rules (the page policy, the block-all list, the guard script: PagePolicy.swift,
// HTMLPreview.swift) and hands it over as plain values; the plug-in makes the web view, isolates it, and tells its owner what
// happened. The app finds, checks and loads the plug-in in PreviewLoader.swift.

import AppKit

/// Raised with every change of this file: an app that is still running while a newer one is put in its place must not take the newer
/// one's plug-in for its own.
let qcPreviewContract = 1

/// The plug-in's principal class. Main thread.
@objc(QCPreviewPlugin) protocol QCPreviewPlugin: NSObjectProtocol {
    /// `qcPreviewContract`, as the plug-in was built with it.
    var contract: Int { get }
    /// Compiles a content rule list in `folder` (the caller's to make and to remove); `done` on the main thread, with nil when it can't be.
    func compile(rules: String, named: String, in folder: URL, done: @escaping (NSObject?) -> Void)
    /// A page with all of the isolation set, nothing loaded yet; nil when `rules` is no compiled rule list. `clickGuard` runs in our own
    /// world in every frame; `edges` (a page in the chat) reports the scroll's ends to the owner.
    /// Checks only: `addRules` false, or no `clickGuard`, to see what the other walls hold by themselves (never so in the app).
    func page(rules: NSObject, addRules: Bool, clickGuard: String?, edges: String?, owner: QCPreviewOwner) -> QCPreviewPage?
}

/// One isolated web page. Main thread.
@objc(QCPreviewPage) protocol QCPreviewPage: NSObjectProtocol {
    /// The web view, as the plain view it is to the app; nil once the page has ended.
    var view: NSView? { get }
    /// The next main-frame navigation is the initial load of our own HTML.
    var initialLoadAllowed: Bool { get }
    /// Loads `html` with no address of its own: the one load the navigation rule lets through. The text is loaded as it is, so
    /// it is sealed (QCPagePolicy) before it comes here.
    func load(_ html: String)
    /// The navigation rule, by plain values (the very one the web view's delegate asks): the initial load once (main frame, type
    /// "other", no download), which takes the flag down; everything else is refused.
    func allows(mainFrame: Bool, type: Int, download: Bool) -> Bool
    /// The response rule: only what a page can show.
    func allowsResponse(canShow: Bool) -> Bool
    /// Runs a script of ours in our own world (the page's scripts are off); nil when it fails.
    func ask(_ script: String, done: @escaping (Any?) -> Void)
    /// A picture of the page as it stands; nil when there is none to be had.
    func picture(_ done: @escaping (NSImage?) -> Void)
    /// Stops it for good: no load, no delegate, no handler, no view any more, and its owner hears nothing more. The view it had is the
    /// app's to take out of its window.
    func end()
}

/// Who shows a page: told what happens to it. Held weakly by the page.
@objc(QCPreviewOwner) protocol QCPreviewOwner: NSObjectProtocol {
    /// A step of the load ("add rules", "load", "decide <navigation type> <path> allow|cancel", "download cancelled"), for the checks.
    func pageStep(_ step: String)
    func pageFinished()
    func pageFailed()
    /// Its web content process ended.
    func pageCrashed()
    /// Which ends of its document the page is scrolled to: "t", "b", "tb" or "".
    func pageEdges(_ ends: String)
    /// A wheel event over the page: true when it went on elsewhere, so the page leaves it.
    func pageWheel(_ event: NSEvent) -> Bool
    /// A key while the page has the keyboard: true when it went elsewhere.
    func pageKey(_ event: NSEvent) -> Bool
    /// A click in the page has ended.
    func pageClicked()
}
