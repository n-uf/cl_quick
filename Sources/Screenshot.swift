// Screenshot: the camera key in the chat bar. A press hides the panel (it isn't in the shot), runs macOS's own
// `screencapture -i` (drag an area, Space for a window, Esc cancels) off the main thread, shows the panel again and attaches
// the picture the way a paste does (QCImages.Source.data: the same scaling, encoding, counts and caps). Esc attaches
// nothing and says nothing. Without Screen Recording permission (macOS would refuse the picker and the key would do
// nothing) the press instead asks macOS once per run and shows a note in the panel (`screenAccessNote`, beside any other
// notice, never in place of one) with a key to System Settings, which hides the panel first; the panel stays on a press.
// The note's Verify key tries a one-pixel capture for real (see `probe`): it works, and the note goes with a short "on"
// line; it doesn't, and the note says so and offers Reopen cl_quick (a new instance, then this one quits normally).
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

    /// The line that shows briefly when Verify finds the permission on.
    static let onWords = "Screenshots are on."

    /// Opens System Settings at Screen & System Audio Recording. A seam too.
    static var openSettings: () -> Void = {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(url) }
    }

    /// Whether a capture works right now, for the Verify key: it runs for real, off the main thread, without any UI.
    /// `done` runs on the main thread. A seam: checks put a stand-in here, so the real tool never starts in them.
    static var verify: (@escaping (Verdict) -> Void) -> Void = systemVerify

    /// What Verify found.
    enum Verdict: Equatable {
        /// A capture works and macOS says this copy may.
        case on
        /// The capture itself failed.
        case refused
        /// The capture worked, but macOS still answers no to this copy's own question (the grant is picked up by a new copy).
        case needsReopen
    }

    /// Starts a new instance of this app and ends this one the way a quit does (the Reopen key); `done(false)`: it could not
    /// be started and this one stays. A seam too.
    static var reopen: (@escaping (Bool) -> Void) -> Void = { done in
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, error in
            DispatchQueue.main.async {
                // only once the new one is up: a failed start leaves this one (and its note) where it is
                guard error == nil else { done(false); return }
                done(true)
                NSApp.terminate(nil)          // applicationWillTerminate: the chat shuts down as on a quit
            }
        }
    }

    /// One queue for the picture and the probe: one never deletes the other's folder (a run clears its leftovers first).
    private static let queue = DispatchQueue(label: "local.n-uf.cl-quick.screenshot", qos: .userInitiated)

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
        queue.async {
            Thread.sleep(forTimeInterval: 0.15)          // the panel is off the screen before the picker comes up
            let data = shoot()
            DispatchQueue.main.async { done(data) }
        }
    }

    /// Runs `tool` (a stand-in in checks) with the picture's private path as its last argument; the bytes, or nil. The
    /// folder is gone when this returns.
    static func shoot(tool: String = "/usr/sbin/screencapture", parent: URL = QCScreenshot.parent) -> Data? {
        run(tool: tool, arguments: ["-i", "-x", "-t", "png"], parent: parent)       // -x: no shutter sound
    }

    // Verify: does a capture work now, with no relaunch? One pixel at the screen's corner, silent (-x), non-interactive (-R
    // takes the area from the arguments: no picker), into the same private folder, deleted at once like a real picture.
    //
    // How a refusal shows (not run while this was written; `screencapture`'s manual lists no exit statuses, and which of
    // these happens depends on the macOS version):
    //   - macOS 15 and later: the tool fails ("could not create image from rect", a non-zero exit) and writes no file;
    //     the system log has "The user declined TCCs for application, window, display capture" (tccd, for cl_quick as
    //     the responsible app, since the tool runs as our child).
    //   - older macOS: the tool exits 0 and writes a picture of the desktop wallpaper only (other apps' windows left out).
    // One pixel can't tell a wallpaper pixel from a real one, so the tool's result alone is not enough. The deciding
    // signal is the pair: the tool made a readable picture (exit 0, a non-empty file that decodes) AND
    // CGPreflightScreenCaptureAccess() says yes. That is also exactly what the camera key itself needs on the next press
    // (it asks `hasAccess` first), so a Verify that says "on" never leaves the key refused. A tool that works while
    // preflight still says no is the "reopen" case (macOS keeps what an app was allowed at launch for its own calls):
    // `.needsReopen`, "It's on. Reopen cl_quick to use it."
    // macOS 13 and 14: with the permission OFF the tool still exits 0 and writes a (wallpaper-only) picture, and preflight
    // says no, which is the same pair as "on, but this copy needs a reopen". The two can't be told apart there, so there a
    // working tool with preflight no is `.refused` ("Still not allowed ... reopen cl_quick to use it", true in both cases);
    // `.needsReopen` is only said on macOS 15 and later, where a refusal fails the tool itself.
    // A tool that hangs is ended after `deadline` seconds (its own process, by its own handle) and counts as refused.
    static func probe(tool: String = "/usr/sbin/screencapture", deadline: TimeInterval = 5, parent: URL = QCScreenshot.parent) -> Bool {
        guard let data = run(tool: tool, arguments: ["-x", "-R0,0,1,1", "-t", "png"], deadline: deadline, parent: parent),
              let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width > 0, image.height > 0 else { return false }
        return true
    }

    /// The whole answer: the tool's picture and the preflight (`access`, asked on the main thread by the caller), with a
    /// stand-in tool in checks.
    static func verifyNow(access: Bool, reopenable: Bool = ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)),
                          deadline: TimeInterval = 5, tool: String = "/usr/sbin/screencapture", parent: URL = QCScreenshot.parent) -> Verdict {
        guard probe(tool: tool, deadline: deadline, parent: parent) else { return .refused }
        return access ? .on : (reopenable ? .needsReopen : .refused)
    }

    private static func systemVerify(_ done: @escaping (Verdict) -> Void) {
        let access = hasAccess()          // asked here, on the main thread, before the capture goes off it
        queue.async {
            let verdict = verifyNow(access: access)
            DispatchQueue.main.async { done(verdict) }
        }
    }

    /// `deadline`: the tool is ended after that many seconds (SIGTERM, and SIGKILL a second later if it is still there) and
    /// the answer is nil; nil: no limit (the picker waits for the user). The queue is free when this returns.
    private static func run(tool: String, arguments: [String], deadline: TimeInterval? = nil, parent: URL) -> Data? {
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
        p.arguments = arguments + [file.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        lock.lock(); running = p; lock.unlock()
        // the deadline ends this very process (the handle `p`, never a pid looked up later)
        let timeout = DispatchWorkItem {
            guard p.isRunning else { return }
            p.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        }
        if let deadline { DispatchQueue.global().asyncAfter(deadline: .now() + deadline, execute: timeout) }
        p.waitUntilExit()
        timeout.cancel()
        lock.lock(); if running === p { running = nil }; lock.unlock()
        guard p.terminationStatus == 0, let data = try? Data(contentsOf: file), !data.isEmpty else { return nil }
        return data
    }
}

extension QuickChatModel {
    /// The key works: no picture is being taken, and one more attachment would fit.
    /// (and no Verify capture is running: the two share one folder.)
    var canShoot: Bool { !shooting && !verifyingScreenAccess && images.count + files.count + preparing < QCImages.maxCount }

    /// The note's Verify key: a real one-pixel capture (off the main thread, no UI). Works: the note goes and a short line
    /// says so; the next camera press captures. Refused: the note stays, with what was found under its keys. The line of
    /// an earlier try goes as this one starts.
    func verifyScreenAccess() {
        guard screenAccessNote, !verifyingScreenAccess, !shooting else { return }
        verifyingScreenAccess = true
        screenAccessLine = nil
        let chat = chatGeneration
        QCScreenshot.verify { [weak self] verdict in
            guard let self else { return }
            self.verifyingScreenAccess = false
            // the note went meanwhile (a send, a new chat, a profile switch): nothing more to say about it
            guard self.screenAccessNote, chat == self.chatGeneration else { return }
            switch verdict {
            case .on: self.screenAccessNote = false; self.say(QCScreenshot.onWords)
            case .refused: self.screenAccessLine = .stillRefused
            case .needsReopen: self.screenAccessLine = .onButReopen
            }
        }
    }

    /// The note's Open System Settings key: the panel steps aside (it would cover the switch) and the note stays, so Verify
    /// is right there when the panel comes back.
    func openScreenSettings() { hide(); QCScreenshot.openSettings() }

    /// The note's Reopen cl_quick key: the shortcut is let go first (the new copy takes it), then a new copy is asked to
    /// start; this one quits as it starts. If it can't be started, the shortcut is taken again and the note says so.
    func reopenApp() {
        guard !reopening else { return }          // a double click would start two new copies
        reopening = true
        releaseShortcut()
        QCScreenshot.reopen { [weak self] started in
            guard !started, let self else { return }
            self.reopening = false
            self.restoreShortcut()
            if self.screenAccessNote { self.screenAccessLine = .reopenFailed }
        }
    }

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
            if let data, chat == self.chatGeneration {
                var found = QCImages.Found(sources: [.data(data)])
                found.dataName = "screenshot.png"
                self.attach(found)
            }
        }
    }
}
