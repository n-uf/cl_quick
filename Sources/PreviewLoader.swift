// PreviewLoader: finds, checks and loads QuickHTMLPreview.bundle, the plug-in that holds everything of WebKit (PlugIns/QuickHTMLPreview/).
// It is loaded once in a run, at the first page that is shown (QCHTMLPreview.withRules, the one place that asks), never at launch:
// most runs of cl_quick show no page, and WebKit brings a good many libraries with it.
//
// It fails closed: no bundle, one that isn't what it should be, or one that doesn't load gives nil, and then no page is made: the
// Preview window says so and a block in the chat stays code.
//   - WHERE: the app takes its own Contents/PlugIns and nothing else; no variable and no file beside it is looked at. Only a
//     program outside any app (the checks, cl_quick_render) may be told by QC_PREVIEW_BUNDLE, or finds the bundle beside itself.
//   - WHAT: before a byte of it is loaded, the bundle's folders and files are the real ones (no links), owned by this user or root,
//     and writable by nobody else.

import Foundation

enum QCPreviewLoader {
    static let bundleName = "QuickHTMLPreview.bundle"
    static let programName = "QuickHTMLPreview"
    static let principalClass = "QCQuickHTMLPreviewPlugin"

    private static var plugin: QCPreviewPlugin?
    /// Whether the plug-in is loaded.
    static var isLoaded: Bool { plugin != nil }
    /// Why the last try gave nothing.
    private(set) static var refused: String?
    /// Where the bundle is. Checks set another, to see that it is refused.
    static var find: () -> URL? = { place() }

    /// The plug-in, loaded now when it isn't yet; nil when it can't be. Main thread.
    static func load() -> QCPreviewPlugin? {
        if let plugin { return plugin }
        guard let url = find() else { refused = "no place for the bundle"; return nil }
        plugin = open(url)
        return plugin
    }

    /// Checks: the next page asks for the plug-in again (its code stays in the process).
    static func forget() { plugin = nil }

    /// Where the bundle of the program at hand is (the arguments are that program's; a check gives others).
    static func place(main: URL = Bundle.main.bundleURL, plugIns: URL? = Bundle.main.builtInPlugInsURL, program: URL? = Bundle.main.executableURL,
                      argument: String = CommandLine.arguments.first ?? "", environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        if isApp(main) { return plugIns?.appendingPathComponent(bundleName, isDirectory: true) }
        // the app's program started by a link from elsewhere is still the app's: nothing is taken from outside for it
        if let real = program?.resolvingSymlinksInPath() {
            let contents = real.deletingLastPathComponent().deletingLastPathComponent()
            if contents.lastPathComponent == "Contents", isApp(contents.deletingLastPathComponent()) { return nil }
        }
        if let named = environment["QC_PREVIEW_BUNDLE"], !named.isEmpty { return URL(fileURLWithPath: named, isDirectory: true) }
        guard !argument.isEmpty else { return nil }
        return URL(fileURLWithPath: argument).deletingLastPathComponent().appendingPathComponent(bundleName, isDirectory: true)
    }
    private static func isApp(_ url: URL) -> Bool { url.pathExtension.lowercased() == "app" }

    /// What is wrong with the bundle at `url`, looked at without following a link; nil when nothing is.
    static func fault(_ url: URL) -> String? {
        let parts: [(path: String, kind: mode_t)] = [("", S_IFDIR), ("Contents", S_IFDIR), ("Contents/Info.plist", S_IFREG),
                                                     ("Contents/MacOS", S_IFDIR), ("Contents/MacOS/" + programName, S_IFREG)]
        for (path, kind) in parts {
            let name = path.isEmpty ? bundleName : path
            var st = stat()
            guard lstat(path.isEmpty ? url.path : url.appendingPathComponent(path).path, &st) == 0 else { return "\(name) isn't there" }
            guard st.st_mode & S_IFMT == kind else { return "\(name) is a link, or no plain \(kind == S_IFDIR ? "folder" : "file")" }
            guard st.st_uid == geteuid() || st.st_uid == 0 else { return "\(name) is another user's" }
            guard st.st_mode & 0o022 == 0 else { return "\(name) can be written by others" }
        }
        return nil
    }

    private static func open(_ url: URL) -> QCPreviewPlugin? {
        refused = fault(url)
        guard refused == nil else { return nil }
        // (the program its Info.plist names is the one looked at above)
        guard let bundle = Bundle(url: url),
              bundle.executableURL?.resolvingSymlinksInPath().path == url.appendingPathComponent("Contents/MacOS/" + programName).resolvingSymlinksInPath().path
        else { refused = "it is no bundle of ours"; return nil }
        guard bundle.load() else { refused = "it doesn't load"; return nil }
        guard let made = bundle.principalClass as? NSObject.Type, NSStringFromClass(made) == principalClass,
              let plugin = made.init() as? QCPreviewPlugin, plugin.contract == qcPreviewContract
        else { refused = "it is of another version"; return nil }
        return plugin
    }
}
