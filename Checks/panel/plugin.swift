// The preview's plug-in, QuickHTMLPreview.bundle (Sources/PreviewLoader.swift), which holds everything of WebKit: nothing loads it before
// a page is shown; the app takes its own copy and no other, whatever the environment says; a bundle that is a link, that others could
// write to, that isn't whole or doesn't load is refused, and then no page is made. The checks look at a page the way they did when the
// web view was the app's own: the views below. The suite itself links WebKit, so what the app links is scripts/check-binary.sh's.
//   (called from Checks/panel/main.swift)

import AppKit
import WebKit

extension QCPreviewPage {
    /// The plain view the app has, as the web view it is (in a pool of its own: the suite's outermost one never drains).
    var webView: WKWebView? { autoreleasepool { view as? WKWebView } }
}

/// The Preview window's page, asked in WebKit's own words. Nil answers: there is no page.
extension QCHTMLPreview {
    var page: WKWebView? { web?.webView }
    var allowInitialLoad: Bool { web?.initialLoadAllowed ?? false }
    func decide(isMainFrame: Bool, type: WKNavigationType, download: Bool) -> WKNavigationActionPolicy? {
        web.map { $0.allows(mainFrame: isMainFrame, type: type.rawValue, download: download) ? .allow : .cancel }
    }
    func responsePolicy(canShow: Bool) -> WKNavigationResponsePolicy? { web.map { $0.allowsResponse(canShow: canShow) ? .allow : .cancel } }
}

/// Before the first page of the run; leaves the plug-in as it was, not loaded.
func previewPluginChecks(_ pv: QCHTMLPreview) {
    let fm = FileManager.default
    QCHTMLPreview.sweepStaleFolders()
    check("plug-in: not loaded before a page is shown (the launch sweep, the window's place and html blocks in the chat load nothing)",
          !QCPreviewLoader.isLoaded && NSClassFromString("QCPreviewWebView") == nil && NSClassFromString(QCPreviewLoader.principalClass) == nil)

    // ── where: the app's own, or for a program outside any app the one it is told, else the one beside it ──
    let work = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("preview-plugin", isDirectory: true)
    try? fm.removeItem(at: work)
    defer { try? fm.removeItem(at: work) }
    let app = work.appendingPathComponent("Sample.app", isDirectory: true), program = app.appendingPathComponent("Contents/MacOS/sample")
    let plugIns = app.appendingPathComponent("Contents/PlugIns", isDirectory: true)
    try? fm.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
    fm.createFile(atPath: program.path, contents: Data())
    let elsewhere = work.appendingPathComponent("elsewhere/QuickHTMLPreview.bundle", isDirectory: true)
    let told = ["QC_PREVIEW_BUNDLE": elsewhere.path], beside = work.appendingPathComponent("tool").path
    func place(_ main: URL, _ plugIns: URL?, _ program: URL, _ environment: [String: String], info: [String: Any]? = nil) -> String? {
        QCPreviewLoader.place(main: main, plugIns: plugIns, program: program, info: info, argument: beside, environment: environment)?.path
    }
    let own = plugIns.appendingPathComponent("QuickHTMLPreview.bundle").path
    check("plug-in: the app takes the one in its own Contents/PlugIns, and QC_PREVIEW_BUNDLE changes nothing",
          place(app, plugIns, program, [:]) == own && place(app, plugIns, program, told) == own, "\(String(describing: place(app, plugIns, program, told)))")
    check("plug-in: …with no PlugIns folder to name it takes none", place(app, nil, program, told) == nil)
    let applInfo = ["CFBundlePackageType": "APPL"]
    check("plug-in: …and so does one whose folder isn't called .app but whose Info.plist says it is an app",
          place(work, plugIns, program, told, info: applInfo) == own && place(work, nil, program, told, info: applInfo) == nil)
    let link = work.appendingPathComponent("linked-sample")
    try? fm.createSymbolicLink(at: link, withDestinationURL: program)
    check("plug-in: the app's program started by a link from outside the app takes none, whatever the environment says", place(work, nil, link, told) == nil)
    let tool = work.appendingPathComponent("tool")
    check("plug-in: a program outside any app takes the one QC_PREVIEW_BUNDLE names, else the one beside it",
          place(work, nil, tool, told) == elsewhere.path && place(work, nil, tool, [:]) == work.appendingPathComponent("QuickHTMLPreview.bundle").path)

    // ── what: the real one is let through, each thing wrong with a copy of it is refused ──
    guard let real = QCPreviewLoader.place(), QCPreviewLoader.fault(real) == nil else {
        return check("plug-in: the suite's own is there and in order", false, "\(QCPreviewLoader.place().flatMap { QCPreviewLoader.fault($0) } ?? "nowhere")")
    }
    /// A copy of the real one, changed; what is wrong with it.
    func changed(_ name: String, _ change: (URL) -> Void) -> URL {
        let at = work.appendingPathComponent(name, isDirectory: true).appendingPathComponent("QuickHTMLPreview.bundle", isDirectory: true)
        try? fm.createDirectory(at: at.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: real, to: at)
        change(at)
        return at
    }
    /// `part` of the bundle moved out of it, a link to it left in its place.
    func linked(_ part: String) -> (URL) -> Void {
        { at in
            let from = part.isEmpty ? at : at.appendingPathComponent(part), to = at.deletingLastPathComponent().appendingPathComponent("moved")
            try? fm.moveItem(at: from, to: to)
            try? fm.createSymbolicLink(at: from, withDestinationURL: to)
        }
    }
    func mode(_ part: String, _ mode: Int) -> (URL) -> Void {
        { try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: part.isEmpty ? $0.path : $0.appendingPathComponent(part).path) }
    }
    let main = "Contents/MacOS/QuickHTMLPreview"
    check("plug-in: a copy of the real one is in order", QCPreviewLoader.fault(changed("copy") { _ in }) == nil)
    for part in ["", "Contents", "Contents/Info.plist", "Contents/MacOS", main] {
        let name = part.isEmpty ? "the bundle" : part
        let fault = QCPreviewLoader.fault(changed("link-\(part.replacingOccurrences(of: "/", with: "-"))", linked(part)))
        check("plug-in: refused when \(name) is a link", fault?.contains("is a link") == true, "\(String(describing: fault))")
        for (who, bits) in [("its group", 0o775), ("everyone", 0o757)] {
            let open = QCPreviewLoader.fault(changed("open-\(bits)-\(part.replacingOccurrences(of: "/", with: "-"))", mode(part, bits)))
            check("plug-in: refused when \(who) can write to \(name)", open?.contains("written by others") == true, "\(String(describing: open))")
        }
    }
    let gone = QCPreviewLoader.fault(changed("gone") { try? fm.removeItem(at: $0.appendingPathComponent(main)) })
    check("plug-in: refused without its program", gone?.contains("isn't there") == true, "\(String(describing: gone))")

    // ── whose: root's, or the owner's of the app it is in, whoever runs it ──
    func of(_ uid: uid_t, _ mode: mode_t = 0o755) -> String? { QCPreviewLoader.fault(uid: uid, mode: S_IFDIR | mode, kind: S_IFDIR, owner: 501) }
    check("plug-in: a part that is the app's owner's, or root's, is let through", of(501) == nil && of(0) == nil)
    check("plug-in: …another user's is refused, also that of the one who runs the app", of(502) == "is another user's" && of(99) == "is another user's")
    check("plug-in: …and one its group or everyone can write to, whoever's it is",
          [501, 0].allSatisfy { uid in [0o775, 0o757, 0o777].allSatisfy { of(uid, $0) == "can be written by others" } })
    /// An app with a copy of the real one in it, both of one build, changed.
    typealias InApp = (url: URL, app: QCPreviewLoader.App)
    let plist = NSDictionary(contentsOf: real.appendingPathComponent("Contents/Info.plist")) as? [String: Any] ?? [:]
    let build = plist.filter { ["CFBundleVersion", "CFBundleShortVersionString"].contains($0.key) }
    func inApp(_ name: String, program: URL? = nil, info: [String: Any]? = nil, _ change: (URL) -> Void = { _ in }) -> InApp {
        let app = work.appendingPathComponent(name, isDirectory: true).appendingPathComponent("Sample.app", isDirectory: true)
        let own = app.appendingPathComponent("Contents/MacOS/sample"), plugIns = app.appendingPathComponent("Contents/PlugIns", isDirectory: true)
        for folder in [own.deletingLastPathComponent(), plugIns] { try? fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        fm.createFile(atPath: own.path, contents: Data())
        for part in ["Contents", "Contents/PlugIns"] { mode(part, 0o755)(app) }
        let url = plugIns.appendingPathComponent("QuickHTMLPreview.bundle", isDirectory: true)
        try? fm.copyItem(at: real, to: url)
        change(app)
        return (url, .init(url: app, program: program ?? own, info: info ?? build))
    }
    func wrong(_ it: InApp) -> String? { QCPreviewLoader.fault(it.url, app: it.app) }
    let whole = inApp("whole")
    check("plug-in: in an app of its owner's it is in order, and of the app's build",
          build.count == 2 && wrong(whole) == nil && Bundle(url: whole.url).map { QCPreviewLoader.mismatch($0, app: whole.app) == nil } == true, "\(build) \(String(describing: wrong(whole)))")
    let theirs = wrong(inApp("theirs", program: URL(fileURLWithPath: "/usr/bin/true")))       // root's: then only root's will do, not this user's
    check("plug-in: it goes by the owner of the app's program, not by who runs it", theirs?.contains("another user's") == true, "\(String(describing: theirs))")
    let headless = wrong(inApp("headless", program: work.appendingPathComponent("nowhere")))
    check("plug-in: refused when the app's program can't be looked at", headless == "the app's own program isn't there", "\(String(describing: headless))")

    // ── in the app: its own folders are looked at like the bundle's, and nothing outside it will do ──
    for part in ["Contents", "Contents/PlugIns"] {
        let name = part.replacingOccurrences(of: "/", with: "-")
        let fault = wrong(inApp("app-link-\(name)", linked(part)))
        check("plug-in: refused when the app's \(part) is a link", fault?.hasPrefix("the app's \(part) is a link") == true, "\(String(describing: fault))")
        for bits in [0o775, 0o757] {
            let open = wrong(inApp("app-open-\(bits)-\(name)", mode(part, bits)))
            check("plug-in: refused when others can write to the app's \(part) (\(String(bits, radix: 8)))", open == "the app's \(part) can be written by others", "\(String(describing: open))")
        }
    }
    let outside = QCPreviewLoader.fault(changed("outside") { _ in }, app: whole.app)
    // (a folder beside the app whose name only begins as the app's does)
    let sibling = whole.app.url.deletingLastPathComponent().appendingPathComponent("Sample.app-2/Contents/PlugIns/QuickHTMLPreview.bundle", isDirectory: true)
    try? fm.createDirectory(at: sibling.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? fm.copyItem(at: real, to: sibling)
    let next = QCPreviewLoader.fault(sibling, app: whole.app)
    check("plug-in: one outside the app is refused, also one beside it under a name that begins as the app's",
          outside == "QuickHTMLPreview.bundle isn't inside the app" && next == outside, "\(String(describing: outside)) \(String(describing: next))")
    let borrowed = wrong(inApp("borrowed", program: whole.app.program))
    check("plug-in: refused when the program is another app's", borrowed == "the app's own program isn't inside it", "\(String(describing: borrowed))")

    // ── fails closed: a press on Preview with such a bundle loads nothing and says so ──
    let find = QCPreviewLoader.find, host = QCPreviewLoader.app, trace = pv.trace
    defer { QCPreviewLoader.find = find; QCPreviewLoader.app = host; pv.trace = trace }
    /// Its Info.plist says something else under `key`.
    func says(_ key: String, _ value: String) -> (URL) -> Void {
        { at in
            let file = at.appendingPathComponent("Contents/Info.plist")
            guard let plist = NSMutableDictionary(contentsOf: file) else { return }
            plist[key] = value
            plist.write(to: file, atomically: true)
            mode("Contents/Info.plist", 0o644)(at)
        }
    }
    let garbage = changed("garbage") { try? Data("no program".utf8).write(to: $0.appendingPathComponent(main)) }
    let other = changed("other") { at in       // its Info.plist names another program than the one that was looked at
        says("CFBundleExecutable", "Other")(at)
        try? fm.copyItem(at: at.appendingPathComponent(main), to: at.appendingPathComponent("Contents/MacOS/Other"))
    }
    let linkedPlugIns = inApp("press-plugins", linked("Contents/PlugIns"))
    let version = inApp("press-version", info: build.merging(["CFBundleShortVersionString": "0.0.0"]) { $1 })
    let number = inApp("press-number", info: build.merging(["CFBundleVersion": "0"]) { $1 }), silent = inApp("press-silent", info: [:])
    let bad: [(what: String, url: URL?, app: QCPreviewLoader.App?, why: String)] = [
        ("no bundle anywhere", nil, nil, "no place"), ("a missing one", elsewhere, nil, "isn't there"), ("a link to the real one", changed("press-link", linked("")), nil, "is a link"),
        ("one everyone can write to", changed("press-open", mode("", 0o777)), nil, "written by others"), ("one that names another program", other, nil, "no bundle of ours"),
        ("one that is no program", garbage, nil, "doesn't load"),
        ("one of another identifier", changed("press-identifier", says("CFBundleIdentifier", "sample.other")), nil, "its identifier"),
        ("one that names another principal class", changed("press-class", says("NSPrincipalClass", "NSObject")), nil, "its principal class"),
        ("a link in the place of the app's PlugIns", linkedPlugIns.url, linkedPlugIns.app, "Contents/PlugIns is a link"),
        ("one of another version than the app", version.url, version.app, "its CFBundleShortVersionString"), ("one of another build than the app", number.url, number.app, "its CFBundleVersion"),
        ("an app that says no version", silent.url, silent.app, "its CFBundleVersion")]
    for (what, url, app, why) in bad {
        var steps: [String] = []
        pv.trace = { steps.append($0) }
        QCPreviewLoader.find = { url }
        QCPreviewLoader.app = { app }
        autoreleasepool { pv.show("<p>sample</p>") }
        let words = (pv.window?.contentView as? NSTextField)?.stringValue
        check("plug-in: with \(what) the Preview window says it can't be made safe, and nothing is loaded",
              steps == ["compile", "failed"] && pv.web == nil && words == "The preview can't be made safe, so it isn't shown." && !QCPreviewLoader.isLoaded
              && QCPreviewLoader.refused?.contains(why) == true && NSClassFromString("QCPreviewWebView") == nil, "\(steps) \(String(describing: words)) \(String(describing: QCPreviewLoader.refused))")
        pv.close()
    }
}
