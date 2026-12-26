// PreviewLoader: finds, checks and loads QuickHTMLPreview.bundle, the plug-in that holds everything of WebKit (PlugIns/QuickHTMLPreview/).
// It is loaded once in a run, at the first page that is shown (QCHTMLPreview.withRules, the one place that asks), never at launch:
// most runs of cl_quick show no page, and WebKit brings a good many libraries with it.
//
// It fails closed: no bundle, one that isn't what it should be, or one that doesn't load gives nil, and then no page is made: the
// Preview window says so and a block in the chat stays code.
//   - WHERE: the app takes its own Contents/PlugIns and nothing else. build.sh compiles it with QC_APP_BUILD, and then the code that
//     looks anywhere else isn't in it, wherever its program was copied or linked to. Only a program built without that (the checks,
//     cl_quick_render), and outside any app, may be told by QC_PREVIEW_BUNDLE, or finds the bundle beside itself.
//   - WHAT: before a byte of it is loaded, the bundle's folders and files, and the app's folders around it, are the real ones (no
//     links), writable by nobody but their owner, and owned by root or by whom the app itself belongs to: on a Mac several people
//     use, the app is often another's than who runs it. (A program that is no app has no owner to go by: there it is this user.) Its
//     Info.plist says it is the preview's plug-in, of the very build the app is.

import Foundation

enum QCPreviewLoader {
    static let bundleName = "QuickHTMLPreview.bundle"
    static let programName = "QuickHTMLPreview"
    static let principalClass = "QCQuickHTMLPreviewPlugin"
    static let identifier = "local.n-uf.cl-quick.html-preview"

    /// The app the plug-in must be a part of.
    struct App {
        let url: URL
        let program: URL?
        /// What its Info.plist says.
        let info: [String: Any]
    }

    private static var plugin: QCPreviewPlugin?
    /// Whether the plug-in is loaded.
    static var isLoaded: Bool { plugin != nil }
    /// Why the last try gave nothing.
    private(set) static var refused: String?
    /// Where the bundle is, and the app it must be a part of (nil: this program is no app). Checks set others, to see them refused.
    static var find: () -> URL? = { place() }
    static var app: () -> App? = { own }

    /// The plug-in, loaded now when it isn't yet; nil when it can't be. Main thread.
    static func load() -> QCPreviewPlugin? {
        if let plugin { return plugin }
        guard let url = find() else { refused = "no place for the bundle"; return nil }
        plugin = open(url, app: app())
        return plugin
    }

    /// Checks: the next page asks for the plug-in again (its code stays in the process).
    static func forget() { plugin = nil }

    #if QC_APP_BUILD
    private static var own: App? { App(.main) }

    /// Where the app's bundle is.
    static func place() -> URL? { Bundle.main.builtInPlugInsURL?.appendingPathComponent(bundleName, isDirectory: true) }
    #else
    private static var own: App? { isApp(Bundle.main.bundleURL, info: Bundle.main.infoDictionary) ? App(.main) : nil }

    /// Where the bundle of the program at hand is (the arguments are that program's; a check gives others).
    static func place(main: URL = Bundle.main.bundleURL, plugIns: URL? = Bundle.main.builtInPlugInsURL, program: URL? = Bundle.main.executableURL,
                      info: [String: Any]? = Bundle.main.infoDictionary,
                      argument: String = CommandLine.arguments.first ?? "", environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        if isApp(main, info: info) { return plugIns?.appendingPathComponent(bundleName, isDirectory: true) }
        // the app's program started by a link from elsewhere is still the app's: nothing is taken from outside for it
        if let real = program?.resolvingSymlinksInPath() {
            let contents = real.deletingLastPathComponent().deletingLastPathComponent()
            if contents.lastPathComponent == "Contents", isApp(contents.deletingLastPathComponent()) { return nil }
        }
        if let named = environment["QC_PREVIEW_BUNDLE"], !named.isEmpty { return URL(fileURLWithPath: named, isDirectory: true) }
        guard !argument.isEmpty else { return nil }
        return URL(fileURLWithPath: argument).deletingLastPathComponent().appendingPathComponent(bundleName, isDirectory: true)
    }
    /// By its folder's name or by what its Info.plist says: either is enough.
    private static func isApp(_ url: URL, info: [String: Any]? = nil) -> Bool {
        url.pathExtension.lowercased() == "app" || info?["CFBundlePackageType"] as? String == "APPL"
    }
    #endif

    /// What is wrong with the bundle at `url`, as a part of `app`, looked at without following a link; nil when nothing is.
    static func fault(_ url: URL, app: App? = nil) -> String? {
        var parts: [(name: String, path: String, kind: mode_t)] = []
        var owner = geteuid()
        if let app {
            var st = stat()
            guard let program = app.program, stat(program.path, &st) == 0 else { return "the app's own program isn't there" }
            owner = st.st_uid
            for name in ["Contents", "Contents/PlugIns"] { parts.append(("the app's " + name, app.url.appendingPathComponent(name).path, S_IFDIR)) }
        }
        parts.append((bundleName, url.path, S_IFDIR))
        for (name, kind) in [("Contents", S_IFDIR), ("Contents/Info.plist", S_IFREG), ("Contents/MacOS", S_IFDIR), ("Contents/MacOS/" + programName, S_IFREG)] {
            parts.append((name, url.appendingPathComponent(name).path, kind))
        }
        for (name, path, kind) in parts {
            var st = stat()
            guard lstat(path, &st) == 0 else { return "\(name) isn't there" }
            if let wrong = fault(uid: st.st_uid, mode: st.st_mode, kind: kind, owner: owner) { return "\(name) \(wrong)" }
        }
        // and both programs are inside the app, with every link on the way followed
        if let app {
            let root = app.url.resolvingSymlinksInPath().path
            guard app.program?.resolvingSymlinksInPath().path.hasPrefix(root + "/") == true else { return "the app's own program isn't inside it" }
            guard program(of: url).hasPrefix(root + "/Contents/PlugIns/") else { return "\(bundleName) isn't inside the app" }
        }
        return nil
    }
    /// The same of one file or folder, by what lstat says of it, when all must be root's or `owner`'s.
    static func fault(uid: uid_t, mode: mode_t, kind: mode_t, owner: uid_t) -> String? {
        guard mode & S_IFMT == kind else { return "is a link, or no plain \(kind == S_IFDIR ? "folder" : "file")" }
        guard uid == 0 || uid == owner else { return "is another user's" }
        guard mode & 0o022 == 0 else { return "can be written by others" }
        return nil
    }
    private static func program(of url: URL) -> String { url.appendingPathComponent("Contents/MacOS/" + programName).resolvingSymlinksInPath().path }

    /// What the bundle's Info.plist says that the preview's plug-in, as a part of `app`, wouldn't; nil when nothing. Loads nothing.
    static func mismatch(_ bundle: Bundle, app: App? = nil) -> String? {
        guard bundle.bundleIdentifier == identifier else { return "its identifier isn't the preview plug-in's" }
        let info = bundle.infoDictionary ?? [:]
        guard info["NSPrincipalClass"] as? String == principalClass else { return "its principal class isn't the preview plug-in's" }
        guard let app else { return nil }
        for key in ["CFBundleVersion", "CFBundleShortVersionString"] {
            guard let its = info[key] as? String, let ours = app.info[key] as? String, its == ours else { return "its \(key) isn't the app's" }
        }
        return nil
    }

    private static func open(_ url: URL, app: App?) -> QCPreviewPlugin? {
        refused = fault(url, app: app)
        guard refused == nil else { return nil }
        // (the program its Info.plist names is the one looked at above)
        guard let bundle = Bundle(url: url), bundle.executableURL?.resolvingSymlinksInPath().path == program(of: url)
        else { refused = "it is no bundle of ours"; return nil }
        refused = mismatch(bundle, app: app)
        guard refused == nil else { return nil }
        guard bundle.load() else { refused = "it doesn't load"; return nil }
        guard let made = bundle.principalClass as? NSObject.Type, NSStringFromClass(made) == principalClass,
              let plugin = made.init() as? QCPreviewPlugin, plugin.contract == qcPreviewContract
        else { refused = "it is of another version"; return nil }
        return plugin
    }
}

extension QCPreviewLoader.App {
    init(_ bundle: Bundle) { self.init(url: bundle.bundleURL, program: bundle.executableURL, info: bundle.infoDictionary ?? [:]) }
}
