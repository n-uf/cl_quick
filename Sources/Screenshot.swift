// Screenshot: the camera key in the chat bar. A press hides the panel (it isn't in the shot), runs macOS's own
// `screencapture -i` (drag an area, Space for a window, Esc cancels) off the main thread, shows the panel again and attaches
// the picture the way a paste does (QCImages.Source.data: the same scaling, encoding, counts and caps). Esc attaches
// nothing and says nothing. Without Screen Recording permission (macOS would refuse the picker and the key would do
// nothing) the press instead asks macOS once per run and shows a note in the panel (`screenAccessNote`, beside any other
// notice, never in place of one) with a key to System Settings, which hides the panel first; the panel stays on a press.
//
// Incognito: the picture lives only in memory, but `screencapture` can only write a file (its manual documents no pipe as
// an output, and `-c` would overwrite the clipboard, which is not ours to touch). So it writes into a private folder (0700,
// under our own temporary folder, a random name), the bytes are read into memory, and the file and its folder are
// deleted at once, whatever happened (a picture, Esc, a failure). A crash can leave one: the launch sweeps the stale ones.
// (Holding ⌃ makes macOS send the picture to the clipboard instead and write no file: that counts as cancelled.)

import AppKit
import CoreGraphics

enum QCScreenshot {
    /// Takes one picture: its bytes, or nil (cancelled or failed). `done` runs on the main thread. A seam: checks put a
    /// stand-in here, so they never start `screencapture`.
    static var capture: (@escaping (Data?) -> Void) -> Void = system

    /// Whether macOS lets cl_quick capture the screen (Screen Recording). A seam: checks put a stand-in here, so the real
    /// answer never matters and nothing is asked of macOS.
    static var hasAccess: () -> Bool = { CGPreflightScreenCaptureAccess() }

    /// Asks macOS for the permission: it shows its own prompt only the first time ever, later it just answers no. A seam too.
    static var request: () -> Void = { _ = CGRequestScreenCaptureAccess() }

    /// Opens System Settings at Screen & System Audio Recording. A seam too.
    static var openSettings: () -> Void = {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(url) }
    }

    /// The permission was asked for in this run (once per run is enough: macOS asks only the first time ever).
    static var requested = false

    /// Our own folder for the pictures that are being taken.
    static var parent: URL {
        URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.n-uf.cl-quick", isDirectory: true)
            .appendingPathComponent("shot", isDirectory: true)
    }

    /// At launch: whatever is there is a crash's leftover (nothing of ours is in flight yet), so all of it goes.
    static func sweepStale(in dir: URL = parent) { QCHTMLPreview.sweepStaleFolders(in: dir, olderThan: 0) }

    private static let lock = NSLock()
    private static var running: Process?

    /// At quit: a picker still up is ended, and the folder goes with whatever is in it.
    static func stop(in dir: URL = parent) {
        lock.lock(); let p = running; lock.unlock()
        if let p, p.isRunning { p.terminate() }
        try? FileManager.default.removeItem(at: dir)
    }

    private static func system(_ done: @escaping (Data?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            Thread.sleep(forTimeInterval: 0.15)          // the panel is off the screen before the picker comes up
            let data = shoot()
            DispatchQueue.main.async { done(data) }
        }
    }

    /// Runs `tool` (a stand-in in checks) with the picture's private path as its last argument; the bytes, or nil. The
    /// folder is gone when this returns.
    static func shoot(tool: String = "/usr/sbin/screencapture", parent: URL = QCScreenshot.parent) -> Data? {
        let fm = FileManager.default
        // one picture at a time: a folder already here is an earlier run's leftover
        for n in (try? fm.contentsOfDirectory(atPath: parent.path)) ?? [] { try? fm.removeItem(at: parent.appendingPathComponent(n)) }
        let folder = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        do { try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        catch { return nil }
        let file = folder.appendingPathComponent(UUID().uuidString + ".png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = ["-i", "-x", "-t", "png", file.path]       // -x: no shutter sound
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        lock.lock(); running = p; lock.unlock()
        p.waitUntilExit()
        lock.lock(); running = nil; lock.unlock()
        guard p.terminationStatus == 0, let data = try? Data(contentsOf: file), !data.isEmpty else { return nil }
        return data
    }
}

extension QuickChatModel {
    /// The key works: no picture is being taken, and one more attachment would fit.
    var canShoot: Bool { !shooting && images.count + files.count + preparing < QCImages.maxCount }

    /// The camera key.
    func takeScreenshot() {
        guard canShoot else { return }
        // without Screen Recording permission macOS refuses the picker and nothing would happen: say so instead, and leave
        // the panel where it is
        guard QCScreenshot.hasAccess() else {
            if !QCScreenshot.requested { QCScreenshot.requested = true; QCScreenshot.request() }
            screenAccessNote = true          // a note of its own: no other notice is replaced
            return
        }
        screenAccessNote = false
        shooting = true
        let chat = chatGeneration
        shotWindow(false)
        QCScreenshot.capture { [weak self] data in
            guard let self else { return }
            self.shotWindow(true)
            self.shooting = false
            // a new chat or a profile switch during the pick: the picture was for the one before
            if let data, chat == self.chatGeneration { self.attach(QCImages.Found(sources: [.data(data)])) }
        }
    }
}
