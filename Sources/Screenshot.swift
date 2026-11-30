// Screenshot: the camera key in the chat bar. A press hides the panel (it isn't in the shot), runs macOS's own
// `screencapture -i` (drag an area, Space for a window, Esc cancels) off the main thread, shows the panel again and attaches
// the picture the way a paste does (QCImages.Source.data: the same scaling, encoding, counts and caps). Esc attaches
// nothing and says nothing.
//
// Incognito: the picture lives only in memory, but `screencapture` can only write a file (its manual documents no pipe as
// an output, and `-c` would overwrite the clipboard, which is not ours to touch). So it writes into a private folder (0700,
// under our own temporary folder, a random name), the bytes are read into memory, and the file and its folder are
// deleted at once, whatever happened (a picture, Esc, a failure). A crash can leave one: the launch sweeps the stale ones.
// (Holding ⌃ makes macOS send the picture to the clipboard instead and write no file: that counts as cancelled.)

import AppKit

enum QCScreenshot {
    /// Takes one picture: its bytes, or nil (cancelled or failed). `done` runs on the main thread. A seam: checks put a
    /// stand-in here, so they never start `screencapture`.
    static var capture: (@escaping (Data?) -> Void) -> Void = system

    /// Our own folder for the pictures that are being taken.
    static var parent: URL {
        URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.n-uf.cl-quick", isDirectory: true)
            .appendingPathComponent("shot", isDirectory: true)
    }

    /// At launch: what a crash left (an interactive picture can take a while, hence the age).
    static func sweepStale() { QCHTMLPreview.sweepStaleFolders(in: parent, olderThan: 600) }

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
        let folder = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        do { try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        catch { return nil }
        let file = folder.appendingPathComponent(UUID().uuidString + ".png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = ["-i", "-t", "png", file.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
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
        shooting = true
        shotWindow(false)
        QCScreenshot.capture { [weak self] data in
            guard let self else { return }
            self.shotWindow(true)
            self.shooting = false
            if let data { self.attach(QCImages.Found(sources: [.data(data)])) }
        }
    }
}
