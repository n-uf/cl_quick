// The update notice (Sources/Updates.swift) over cl_kit's UpdateChecker: a stand-in for GitHub's answer, a clock of its own, no network.
// Which tags are versions, GitHub's answers and the day's rule are the kit's own suite's; here is what the app adds to them.

import AppLifecycle
import Foundation
import os

private struct Fake: Sendable {
    struct State: Sendable { var answer = UpdateChecker.Answer.none, requests = 0, clock = Date(timeIntervalSince1970: 1_800_000_000), asked: [UpdateChecker.Repository] = [] }
    let state = OSAllocatedUnfairLock(initialState: State())
    var requests: Int { state.withLock { $0.requests } }
    func make(current: String = "26.11.0", file: URL? = nil, isOn: Bool = true) -> AppUpdates {
        AppUpdates(current: current, file: file, isOn: isOn,
                   ask: { [state] r in state.withLock { $0.requests += 1; $0.asked.append(r); return $0.answer } }, now: { [state] in state.withLock { $0.clock } })
    }
}

func updateChecks(work: String) {
    let rel = "https://github.com/n-uf/cl_quick/releases/tag/v26.11.3"
    check("updates: asked of cl_quick's own repository, whose releases page is opened when no other is given",
          AppUpdates.repository.owner == "n-uf" && AppUpdates.repository.name == "cl_quick" && AppUpdates.repository.page.absoluteString == "https://github.com/n-uf/cl_quick/releases/latest")
    check("updates: a version is compared part by part", ReleaseVersion.isNewer("v26.11.10", than: "26.11.9") && !ReleaseVersion.isNewer("v26.11.9", than: "26.11.10")
          && !ReleaseVersion.isNewer("v26.11.3", than: "26.11.3") && !ReleaseVersion.isNewer("v26.11.4-rc1", than: "26.11.3") && !ReleaseVersion.isNewer("v26.11.4", than: "dev"))

    let folder = URL(fileURLWithPath: work + "-updates"), file = folder.appendingPathComponent("updates.json")
    try? FileManager.default.removeItem(at: folder)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    let a = Fake(); a.state.withLock { $0.answer = .release(tag: "v26.11.3", page: rel) }
    let ua = a.make(file: file)
    check("updates: nothing known, and nothing asked, before it starts", ua.available == nil && a.requests == 0)
    ua.start(firstAfter: 0)
    wait(5) { ua.available != nil }
    check("updates: a newer release is there for the menu, with its own page", ua.available?.version == "26.11.3" && ua.available?.page.absoluteString == rel, ua.available as Any)
    check("updates: one request, to cl_quick's repository", a.requests == 1 && a.state.withLock { $0.asked } == [AppUpdates.repository], a.requests)
    ua.isOn = false
    check("updates: turned off, a known newer release is no longer shown", ua.available == nil)
    ua.isOn = true
    wait(5) { ua.available != nil }
    check("updates: turned on again it shows at once, with no request before the day is over", ua.available?.version == "26.11.3" && a.requests == 1, a.requests)
    ua.stop()

    // what is kept: the last check and the latest seen, read back by the next launch, which doesn't ask again
    let again = a.make(file: file)
    again.start(firstAfter: 0)
    wait(5) { again.available != nil }
    wait(0.2) { false }
    check("updates: kept across launches, and a restart doesn't ask again", again.available?.version == "26.11.3" && a.requests == 1, a.requests)
    again.stop()
    let keys = ((try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: Any])?.keys.sorted() ?? []
    check("updates: only the last check, the version and its page are kept", keys == ["lastCheck", "latest", "page"], keys)
    // the file an older cl_quick wrote is read as it is
    try? Data(#"{"lastCheck":"2027-01-15T07:00:00Z","latest":"26.11.5","page":null}"#.utf8).write(to: file)
    let older = a.make(file: file)
    older.start(firstAfter: 60)
    wait(5) { older.available != nil }
    check("updates: updates.json from before is read; no page given is the releases page", older.available?.version == "26.11.5" && older.available?.page == AppUpdates.repository.page && a.requests == 1)
    older.stop()
    let updated = a.make(current: "26.11.5", file: file)
    updated.start(firstAfter: 60); wait(0.2) { false }
    check("updates: after updating the notice goes by itself", updated.available == nil)
    updated.stop()

    let off = Fake(); off.state.withLock { $0.answer = .release(tag: "v26.11.3", page: rel) }
    let uo = off.make(isOn: false)
    uo.start(firstAfter: 0); wait(0.3) { false }
    check("updates: off makes no request and shows nothing", off.requests == 0 && uo.available == nil, off.requests)
    uo.stop()

    // let go without `stop`: its waiting task doesn't keep it
    weak var letGo: AppUpdates?
    do { let u = Fake().make(); u.start(firstAfter: 60); wait(0.1) { false }; letGo = u }
    wait(5) { letGo == nil }
    check("updates: one that was started goes when nothing holds it", letGo == nil)

    // Remove cl_quick data…: stopped, and the folder gone, nothing brings it back
    try? FileManager.default.removeItem(at: folder)
    let late = Fake()
    let ul = late.make(file: file)
    ul.start(firstAfter: 0)
    wait(5) { late.requests == 1 }
    wait(0.1) { false }
    ul.stop()
    check("updates: a check that ends late never makes the removed folder again", late.requests == 1 && !FileManager.default.fileExists(atPath: folder.path))
}
