// The page policy's checks (Checks/pagepolicy.sh says what they are). The web views here have none of the app's other isolation
// on purpose: what is seen is the policy alone. The app's own pages, with all of it, are checked in Checks/panel.

import AppKit
import Network
import WebKit

CheckHome.require()          // the throwaway home (Checks/pagepolicy.sh)
setvbuf(stdout, nil, _IOLBF, 0)
_ = NSApplication.shared
NSApplication.shared.setActivationPolicy(.prohibited)

var failed = 0, passed = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    if ok { passed += 1 } else { failed += 1; print("FAIL \(name) \(detail())") }
}
@discardableResult
func spinUntil(_ ceiling: TimeInterval, _ done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(ceiling)
    while !done(), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    return done()
}

// ── what it says ──
let policy = Dictionary(uniqueKeysWithValues: QCPagePolicy.content.components(separatedBy: "; ").map { d -> (String, String) in
    let words = d.split(separator: " ", maxSplits: 1).map(String.init)
    return (words[0], words.count > 1 ? words[1] : "")
})
check("policy: everything is refused unless named", policy["default-src"] == "'none'", QCPagePolicy.content)
for d in ["script-src", "object-src", "frame-src", "base-uri", "form-action"] { check("policy: \(d) is 'none'", policy[d] == "'none'", QCPagePolicy.content) }
check("policy: the two things let through are inline styles and data: images",
      policy.filter { $0.value != "'none'" } == ["style-src": "'unsafe-inline'", "img-src": "data:"], QCPagePolicy.content)
for w in ["http", "ws:", "wss:", "*", "'self'", "unsafe-eval", "blob:", "file:"] { check("policy: no \(w) in it", !QCPagePolicy.content.contains(w), QCPagePolicy.content) }

// ── where it stands: before anything of the page, whatever the page begins with ──
let doc = "<html><head><title>t</title></head><body><p>x</p></body></html>"
let samples: [(String, String, String)] = [          // what, the html, the doctype expected before the policy
    ("a whole document", "<!doctype html>" + doc, "<!doctype html>"),
    ("capitals and blank lines first", "\n\r\n  <!DOCTYPE HTML>\n" + doc, "<!DOCTYPE HTML>"),
    ("a byte order mark first", "\u{FEFF}<!doctype html>" + doc, "<!doctype html>"),
    ("a comment first", "<!-- made here --><!doctype html>" + doc, "<!doctype html>"),
    ("an XML line first", "<?xml version=\"1.0\"?>\n<!DOCTYPE html PUBLIC \"-//W3C//DTD XHTML 1.0 Strict//EN\" \"x.dtd\">" + doc,
     "<!DOCTYPE html PUBLIC \"-//W3C//DTD XHTML 1.0 Strict//EN\" \"x.dtd\">"),
    ("no doctype", doc, ""),
    ("a fragment", "<p>Only a paragraph</p>", ""),
    ("plain words", "Only words", ""),
    ("nothing", "", ""),
    ("a comment that never ends", "<!-- <!doctype html>" + doc, ""),
    ("a comment that ends at once", "<!--><img src=\"http://127.0.0.1:1/x\"><!-- --><!doctype html>", "<!doctype html>"),
    ("a doctype cut short", "<!doctype html", ""),
    ("a > inside the doctype's name", "<!doctype html PUBLIC \"a>b\"><p>x", "<!doctype html PUBLIC \"a>"),
    // (one character to Swift, a > and a mark to the page's parser: what follows must not get in before the policy)
    ("a mark joined to the doctype's >", "<!doctype html>\u{301}<img src=\"http://127.0.0.1:1/x\">", "<!doctype html>"),
]
for (what, html, doctype) in samples {
    let sealed = QCPagePolicy.sealed(html)
    check("place: \(what): the doctype, then the policy, then the page", sealed.unicodeScalars.starts(with: (doctype + QCPagePolicy.meta).unicodeScalars), String(sealed.prefix(260)))
    check("place: \(what): the page's own text is all there, unchanged", sealed.unicodeScalars.count >= html.unicodeScalars.filter { $0 != "\u{FEFF}" }.count
          && sealed.utf8.reversed().starts(with: html.drop { $0 == "\u{FEFF}" }.utf8.reversed()))
}

// ── WebKit holds a page to it ──
final class Host: NSObject, WKNavigationDelegate {
    let view: WKWebView
    var done = false, first = true, asked: [String] = []
    init(js: Bool) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = js
        config.preferences.isFraudulentWebsiteWarningEnabled = false
        view = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 400), configuration: config)
        super.init()
        view.navigationDelegate = self
    }
    func webView(_ v: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let allow = first && a.targetFrame?.isMainFrame == true
        first = false
        if !allow { asked.append(a.request.url?.path ?? "-") }
        decisionHandler(allow ? .allow : .cancel)
    }
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) { done = true }
    func webView(_ v: WKWebView, didFail n: WKNavigation!, withError e: Error) { done = true }
    func load(_ html: String) { view.loadHTMLString(html, baseURL: nil); check("web: a page loads", spinUntil(20) { done }) }
    /// The answer to `code`, asked in the app's own world, as the app asks for a page's height (or in the page's, as checks do).
    func ask(_ code: String, in world: WKContentWorld = .defaultClient) -> Any? {
        var out: Any??
        view.evaluateJavaScript(code, in: nil, in: world) { out = .some(try? $0.get()) }
        spinUntil(5) { out != nil }
        return out ?? nil
    }
}
func hosted<T>(_ html: String, js: Bool = false, _ body: (Host) -> T) -> T {
    let h = Host(js: js)
    h.load(html)
    defer { h.view.navigationDelegate = nil; h.view.stopLoading() }
    return body(h)
}

// the page looks as it did: the same mode (a doctype keeps its page out of quirks), the same content, the same height
let styled = """
<!doctype html>
<html lang="en"><head><style>body { margin: 0; padding: 18px; font: 14px -apple-system } .c { width: 50%; color: rgb(1, 2, 3) }</style></head>
<body class="b"><div class="c" style="border: 3px solid rgb(4, 5, 6)">A card</div><table><tr><td>1</td></tr></table></body></html>
"""
let shape = """
(function () {
  var b = document.body, r = document.createRange(); r.selectNodeContents(b);
  return JSON.stringify([document.compatMode, document.documentElement.lang, b.className, b.innerHTML.trim(), Math.ceil(r.getBoundingClientRect().bottom)]);
})()
"""
for (what, html) in [("a styled document", styled), ("a fragment", "<h1>Sample</h1>\n<p>Hello</p>"), ("a comment, then a doctype", "<!-- c -->" + styled),
                     ("an old doctype (quirks)", "<!DOCTYPE HTML PUBLIC \"-//W3C//DTD HTML 3.2 Final//EN\"><p style=\"width:10\">x</p>"), ("words", "Only words")] {
    let bare = hosted(html) { $0.ask(shape) as? String }, sealed = hosted(QCPagePolicy.sealed(html)) { $0.ask(shape) as? String }
    check("web: \(what) is drawn the same with the policy as without", bare != nil && bare == sealed, "\(bare ?? "nil") / \(sealed ?? "nil")")
}
let gif = "data:image/gif;base64,R0lGODlhAQABAAAAACH5BAEKAAEALAAAAAABAAEAAAICTAEAOw=="
let allowed = hosted(QCPagePolicy.sealed("<style>#a { color: rgb(1, 2, 3) }</style><p id=a style=\"margin-top: 7px\">x</p><img id=i src=\"\(gif)\"><div id=d style=\"background: url('\(gif)')\">y</div>")) { h -> String? in
    spinUntil(5) { (h.ask("document.getElementById('i').naturalWidth") as? Int) == 1 }
    return h.ask("var s = getComputedStyle(document.getElementById('a')); [s.color, s.marginTop, document.getElementById('i').naturalWidth].join('|')") as? String
}
check("web: a <style>, a style attribute and a data: image work", allowed == "rgb(1, 2, 3)|7px|1", "\(allowed ?? "nil")")

/// Counts what reaches 127.0.0.1, and the path of each plain request.
final class Listener {
    private var l: NWListener?
    private(set) var paths: [String] = [], port: UInt16 = 0
    func start() -> Bool {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        guard let l = try? NWListener(using: params) else { return false }
        l.newConnectionHandler = { [weak self] c in
            c.start(queue: .main)
            c.receive(minimumIncompleteLength: 1, maximumLength: 2048) { d, _, _, _ in
                if let d, let s = String(data: d, encoding: .utf8) {
                    let parts = s.prefix { $0 != "\r" && $0 != "\n" && $0 != "\r\n" }.split(separator: " ")
                    if parts.count >= 2 { self?.paths.append(String(parts[1].dropFirst())) }
                }
                c.cancel()
            }
        }
        var ready = false
        l.stateUpdateHandler = { if case .ready = $0 { ready = true } }
        l.start(queue: .main)
        spinUntil(5) { ready }
        port = l.port?.rawValue ?? 0
        self.l = l
        return ready && port != 0
    }
    func stop() { l?.cancel(); l = nil }
}
func probe(_ port: UInt16) -> String {
    let u = { (t: String) in "http://127.0.0.1:\(port)/\(t)" }
    return """
    <!doctype html><html><head><title>probe</title><base href="\(u("base/"))">
    <meta http-equiv="Content-Security-Policy" content="default-src * 'unsafe-inline' 'unsafe-eval' data:">
    <meta http-equiv="refresh" content="1;url=\(u("refresh"))">
    <link rel="stylesheet" href="\(u("css-link"))"><link rel="preload" as="image" href="\(u("preload"))"><link rel="icon" href="\(u("icon"))">
    <style>@import url("\(u("css-import"))"); @font-face { font-family: F; src: url("\(u("font"))"); } body { font-family: F; background: url("\(u("css-url"))") }</style>
    <script>document.title = 'script'; fetch("\(u("fetch"))"); new WebSocket("ws://127.0.0.1:\(port)/socket"); new Image().src = "\(u("script-img"))"</script>
    <script src="\(u("script-src"))"></script></head>
    <body onload="document.title = 'handler'"><p>probe page</p><img src="\(u("img"))" onerror="document.title = 'handler'"><img src="relative">
    <iframe src="\(u("iframe"))"></iframe><object data="\(u("object"))"></object><embed src="\(u("embed"))">
    <video src="\(u("video"))" preload="auto"></video><audio src="\(u("audio"))" preload="auto"></audio>
    <form id="f" action="\(u("form"))"><input name="q" value="x"></form></body></html>
    """
}
func run(_ seal: (String) -> String) -> (paths: Set<String>, title: String?, asked: [String]) {
    let lb = Listener()
    guard lb.start() else { check("probe: a listener on 127.0.0.1 started", false); return ([], nil, []) }
    defer { lb.stop() }
    return hosted(seal(probe(lb.port)), js: true) { h in
        spinUntil(1.5) { false }
        _ = h.ask("document.getElementById('f').submit(); 1")
        spinUntil(1.5) { false }
        check("probe: the app can still ask the page things, in the page's world too", (h.ask("document.title", in: .page) as? String) == (h.ask("document.title") as? String))
        return (Set(lb.paths), h.ask("document.title") as? String, h.asked)
    }
}
let open = run { $0 }, sealed = run(QCPagePolicy.sealed)
check("probe: without the policy the same page does fetch and run (so a lost policy would be seen)",
      ["css-link", "css-import", "img", "script-src", "fetch"].allSatisfy(open.paths.contains) && open.title != "probe", "\(open.paths.sorted()) \(open.title ?? "nil")")
check("probe: with it nothing is fetched: no style sheet, font, image, media, script, frame, object, fetch or socket", sealed.paths.isEmpty, "\(sealed.paths.sorted())")
check("probe: …and no script of the page's runs, inline, linked or in a handler, with JavaScript on", sealed.title == "probe", "\(sealed.title ?? "nil")")
// (a frame, an object, a form's submit are refused before the app is asked about them; a refresh is no load of the page's, no
// policy speaks of it, and the app's navigation rule is what stops it)
check("probe: …and of all it points at only the refresh is left for the app to refuse", open.asked.contains("/iframe") && Set(sealed.asked) == ["/refresh"],
      "without the policy \(open.asked.sorted()), with it \(sealed.asked.sorted())")

print(failed == 0 ? "page policy checks: \(passed)/\(passed) passed" : "page policy checks: \(failed) failed, \(passed) passed")
exit(failed == 0 ? 0 : 1)
