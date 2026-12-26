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
    func place(_ main: URL, _ plugIns: URL?, _ program: URL, _ environment: [String: String]) -> String? {
        QCPreviewLoader.place(main: main, plugIns: plugIns, program: program, argument: beside, environment: environment)?.path
    }
    let own = plugIns.appendingPathComponent("QuickHTMLPreview.bundle").path
    check("plug-in: the app takes the one in its own Contents/PlugIns, and QC_PREVIEW_BUNDLE changes nothing",
          place(app, plugIns, program, [:]) == own && place(app, plugIns, program, told) == own, "\(String(describing: place(app, plugIns, program, told)))")
    check("plug-in: …with no PlugIns folder to name it takes none", place(app, nil, program, told) == nil)
    let link = work.appendingPathComponent("linked-sample")
    try? fm.createSymbolicLink(at: link, withDestinationURL: program)
    check("plug-in: the app's program started by a link from outside the app takes none, whatever the environment says", place(work, nil, link, told) == nil)
    let tool = work.appendingPathComponent("tool")
    check("plug-in: a program outside any app takes the one QC_PREVIEW_BUNDLE names, else the one beside it",
          place(work, nil, tool, told) == elsewhere.path && place(work, nil, tool, [:]) == work.appendingPathComponent("QuickHTMLPreview.bundle").path)

    // ── what: the real one is let through, each thing wrong with a copy of it is refused ──
    guard let real = QCPreviewLoader.place(), QCPreviewLoader.fault(real) == nil else {
        return check("plug-in: the suite's own is there and in order", false, "\(QCPreviewLoader.place().flatMap(QCPreviewLoader.fault) ?? "nowhere")")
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

    // ── fails closed: a press on Preview with such a bundle loads nothing and says so ──
    let find = QCPreviewLoader.find, trace = pv.trace
    defer { QCPreviewLoader.find = find; pv.trace = trace }
    let garbage = changed("garbage") { try? Data("no program".utf8).write(to: $0.appendingPathComponent(main)) }
    let other = changed("other") { at in       // its Info.plist names another program than the one that was looked at
        let plist = at.appendingPathComponent("Contents/Info.plist")
        let text = (try? String(contentsOf: plist, encoding: .utf8)) ?? ""
        try? Data(text.replacingOccurrences(of: "<key>CFBundleExecutable</key><string>QuickHTMLPreview<", with: "<key>CFBundleExecutable</key><string>Other<").utf8).write(to: plist)
        try? fm.copyItem(at: at.appendingPathComponent(main), to: at.appendingPathComponent("Contents/MacOS/Other"))
    }
    let bad: [(what: String, url: URL?)] = [("no bundle anywhere", nil), ("a missing one", elsewhere), ("a link to the real one", changed("press-link", linked(""))),
                                            ("one everyone can write to", changed("press-open", mode("", 0o777))), ("one that names another program", other), ("one that is no program", garbage)]
    for (what, url) in bad {
        var steps: [String] = []
        pv.trace = { steps.append($0) }
        QCPreviewLoader.find = { url }
        autoreleasepool { pv.show("<p>sample</p>") }
        let words = (pv.window?.contentView as? NSTextField)?.stringValue
        check("plug-in: with \(what) the Preview window says it can't be made safe, and nothing is loaded",
              steps == ["compile", "failed"] && pv.web == nil && words == "The preview can't be made safe, so it isn't shown." && !QCPreviewLoader.isLoaded
              && QCPreviewLoader.refused != nil && NSClassFromString("QCPreviewWebView") == nil, "\(steps) \(String(describing: words)) \(String(describing: QCPreviewLoader.refused))")
        pv.close()
    }
}
