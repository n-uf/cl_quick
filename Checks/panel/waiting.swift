// "Waiting on you" checks (Modules/quick_ui/Waiting*.swift, docs/design/waiting-on-you-actions-sketch.html, round 2 and the operator's
// corrections): the strip and the list drawn offscreen at the chat's 520 pt width (ImageRenderer, nothing shown, no mouse, no key, no
// clipboard) in the sketch's states, and what can be said of them from the drawn pixels: Open at one x on every row and on every
// line 1; Deny and Allow on line 2, under Open, ending at its edge; Allow quiet on a warned row and off until the whole request is
// on screen; "Sending…" and "Sent" instead of the keys; the page's rows; and the list's state (paging, ↑ ↓ Return Space Esc, the
// click guard) as plain values. With QC_WAITING_PNG_DIR set it also writes a picture of each state. Sample data only.
//   (called from Checks/panel/main.swift)

import AppKit
import SwiftUI
import quick_ui

@MainActor func waitingChecks() {
    typealias Row = WaitingRowValue
    let script = (["#!/usr/bin/env bash", "set -euo pipefail", "VERSION=\"${1:?usage: release.sh <version>}\"", "cd \"$(dirname \"$0\")/..\"",
                   "echo \"Checking the working tree\""] + (1...29).map { "step_\($0) --version \"$VERSION\"" }).joined(separator: "\n")
    let scriptDetail = WaitingDetailValue(
        claudeSaid: "The build passes locally. I’ll add a release script so the steps are the same every time, then run it for 2.4.0.",
        fullText: script, claudeSaysItDoes: "Create the release script and run it for 2.4.0.", lineCount: 34, folderPath: "/Users/sample/work/website", mode: "asks before changes")
    let shortDetail = WaitingDetailValue(claudeSaid: "The tests run in a minute.", fullText: "npm test", claudeSaysItDoes: "Run the project's tests.", lineCount: 1,
                                         folderPath: "/Users/sample/work/website", mode: "asks before changes")
    func perm(_ id: String, _ folder: String, _ sum: String, _ wait: String, profile: String? = "Main", place: Row.Place = .terminal,
              detail: WaitingDetailValue? = shortDetail, actions: Row.ActionState = .ready, full: Bool = false, warning: String? = nil) -> Row {
        Row(id: id, folder: folder, profile: profile, place: place, kind: .permission, waitingFor: wait, summary: sum, detail: detail, actions: actions, needsFullView: full, warning: warning)
    }
    let npm = perm("w1", "website", "npm test", "12 min")
    let edit = perm("a1", "api", "Edit src/app.ts  +24 −16", "7 min")
    let question = Row(id: "d1", folder: "dashboard", profile: "Work", place: .claudeApp, kind: .question, waitingFor: "3 min", summary: "Which database should the API use?",
                       detail: WaitingDetailValue(fullText: "Which database should the API use?", lineCount: 1), actions: .none)
    let finished = Row(id: "m1", folder: "mobile", profile: "Main", place: .terminal, kind: .finished, waitingFor: "1 min", summary: "Added the sign-in screen and its tests.", actions: .none)
    let mixed = [npm, edit, question, finished]
    let force = perm("w2", "website", "git push --force origin main", "9 min", warning: "Force push")
    let delete = perm("a2", "api", "rm -rf node_modules dist .cache && rm -rf ../old-build", "8 min", warning: "Deletes files")
    let there = perm("c1", "mobile", "npm test", "2 min", place: .elsewhere, detail: nil, actions: .none)
    let seven = (0..<7).map { i in
        perm("p\(i)", ["website", "api", "mobile", "docs", "dashboard", "scripts", "backend"][i], ["npm test", "Edit src/app.ts", "git status", "npm run build", "ls -la", "cat notes.md", "make"][i], "\(12 - i) min",
             profile: i % 2 == 0 ? "Main" : "Work")
    }
    func strip(_ rows: [Row]) -> WaitingStripValue {
        WaitingStripValue(needYou: rows.filter { $0.kind == .permission || $0.kind == .question }.count, waiting: rows.count,
                          questions: rows.filter { $0.kind == .question }.count, failed: rows.filter { $0.kind == .failed }.count)
    }

    let everyKind = WaitingGroup.every

    // ── the strip's chips and the list's filter ──────────────────────────────────────────────────────────────────────
    func chips(_ n: Int, _ w: Int, q: Int = 0, f: Int = 0) -> [String] { waitingChips(WaitingStripValue(needYou: n, waiting: w, questions: q, failed: f)).map { "\($0.group.label) \($0.count)" } }
    check("waiting chips: one per kind that is there, what needs the person first, with its count",
          chips(3, 7, q: 1, f: 1) == ["Needs your OK 2", "Question 1", "Finished 3", "Failed 1"] && chips(1, 5) == ["Needs your OK 1", "Finished 4"] && chips(0, 4, f: 1) == ["Finished 3", "Failed 1"]
          && chips(0, 0).isEmpty && chips(2, 2, q: 2) == ["Question 2"], "\(chips(3, 7, q: 1, f: 1)) \(chips(1, 5)) \(chips(0, 4, f: 1))")
    let fin2 = [Row(id: "f1", folder: "docs", place: .terminal, kind: .finished, waitingFor: "5 min", summary: "Done.", actions: .none),
                Row(id: "f2", folder: "api", place: .terminal, kind: .paused, waitingFor: "6 min", summary: "Paused.", actions: .none)]
    let failedRow = Row(id: "x9", folder: "mobile", place: .terminal, kind: .failed, waitingFor: "7 min", summary: "Stopped.", actions: .none)
    let defaultView = WaitingListState(open: true)
    check("waiting filter: by default only what needs the person shows (asks and questions), whatever else waits",
          defaultView.filtered(mixed).map(\.id) == ["w1", "a1", "d1"] && defaultView.isDefaultFilter,
          "\(defaultView.filtered(mixed).map(\.id))")
    check("waiting filter: nothing needs the person: the open list is empty and says \"Nothing needs you\"; the strip still has its chips",
          defaultView.visible(fin2).isEmpty && defaultView.emptyLine == "Nothing needs you" && chips(0, 2) == ["Finished 2"])
    var chip = WaitingListState()
    chip.toggleChip(.finished, fin2)
    check("waiting filter: a chip on a closed list opens it on that kind alone (a paused turn is a finished one)", chip.open && chip.effective == [.finished] && chip.visible(fin2).count == 2 && !chip.isDefaultFilter)
    var more = WaitingListState(open: true)
    more.toggleChip(.finished, mixed)
    check("waiting filter: on the open list a chip adds its kind to what shows", more.effective == [.ok, .question, .finished] && more.visible(mixed).count == 4)
    more.toggleChip(.ok, mixed); more.toggleChip(.question, mixed)
    check("waiting filter: and turns it off again", more.effective == [.finished] && more.visible(mixed).map(\.id) == ["m1"])
    more.toggleChip(.finished, mixed)
    check("waiting filter: the last kind turned off puts the default back (never a dead end)", more.chosen == nil && more.isDefaultFilter)
    var back = WaitingListState(open: true)
    back.toggleChip(.finished, mixed); back.toggleChip(.finished, mixed)
    check("waiting filter: the default set chosen by hand is the default (nothing remembered)", back.chosen == nil)
    var reset = WaitingListState(open: true, selected: "m1", chosen: [.finished])
    reset.open = false
    check("waiting filter: closing the list puts the filter back to the default (every opening starts on what needs you)", reset.chosen == nil)
    var esc = WaitingListState(open: true, chosen: everyKind)
    _ = esc.handle(.escape, mixed)
    check("waiting filter: Esc, which closes the list, does the same", !esc.open && esc.chosen == nil)
    let tenRows = seven + fin2 + [failedRow]
    check("waiting filter: the paging counts the filtered rows (seven asks: \"1–5 of 7\"; with every kind: \"1–5 of 10\")",
          defaultView.range(tenRows) == "1–5 of 7" && WaitingListState(open: true, chosen: everyKind).range(tenRows) == "1–5 of 10", "\(defaultView.range(tenRows)) \(WaitingListState(open: true, chosen: everyKind).range(tenRows))")
    var pageTwo = WaitingListState(open: true)
    pageTwo.showPage(5, tenRows)
    check("waiting filter: the last page is the filtered rows' last (page 2 of 2, two asks)", pageTwo.page == 1 && pageTwo.visible(tenRows).map(\.id) == ["p5", "p6"], "\(pageTwo.page) \(pageTwo.visible(tenRows).map(\.id))")
    var paged = WaitingListState(open: true, page: 1)
    paged.toggleChip(.finished, tenRows)
    check("waiting filter: a chip click starts again on the first page, with the opened row let go of", paged.page == 0 && paged.expanded == nil)
    var keys = WaitingListState(open: true)
    _ = keys.handle(.up, tenRows)
    check("waiting filter: the keys move through what shows (↑ with nothing chosen: the last ask on the page, never a finished row)", keys.selected == "p4", "\(String(describing: keys.selected))")
    var held = WaitingListState(open: true, chosen: [.failed, .finished])
    held.reconcile(fin2)
    check("waiting filter: a chosen kind that no row has any more is let go of (its chip is gone)", held.chosen == [.finished])
    var none = WaitingListState(open: true, chosen: [.failed])
    none.reconcile(fin2)
    check("waiting filter: …all of them gone: the default; rows the filter hides don't close the list (only an empty one does)", none.chosen == nil && none.open && { var c = WaitingListState(open: true); c.reconcile([]); return !c.open }())

    // a new ask must not arrive hidden: with the filter on other kinds it is added to them
    var arrive = WaitingListState(open: true)
    arrive.toggleChip(.finished, fin2)
    arrive.reconcile(fin2 + [failedRow])
    check("waiting filter: a chip click drops the default's kinds that no row has (no asks here), and other rows arriving change nothing", arrive.chosen == [.finished], "\(String(describing: arrive.chosen))")
    var onlyDone = WaitingListState()
    onlyDone.toggleChip(.finished, fin2)                           // finished alone
    onlyDone.reconcile(fin2)
    check("waiting filter: with the filter on finished alone, nothing changes while no ask arrives", onlyDone.chosen == [.finished])
    onlyDone.reconcile(fin2 + [npm])
    check("waiting filter: a new ask appearing adds the OK kind to what shows (it never arrives hidden)", onlyDone.chosen == [.finished, .ok] && onlyDone.visible(fin2 + [npm]).contains { $0.id == "w1" }, "\(String(describing: onlyDone.chosen))")
    onlyDone.reconcile(fin2 + [npm, edit])
    check("waiting filter: …and the choice stays what it is for the next ones", onlyDone.chosen == [.finished, .ok])
    var swept = WaitingListState(open: true)
    swept.toggleChip(.failed, [failedRow, npm])
    swept.reconcile([failedRow, npm]); swept.toggleChip(.finished, [failedRow, npm])
    check("waiting filter: a chip click drops chosen kinds that no row has (no question, no finished row here)", swept.chosen == [.ok, .failed], "\(String(describing: swept.chosen))")

    // ── the strip's words, the path, the key codes ───────────────────────────────────────────────────────────────────
    func words(_ n: Int, _ w: Int, q: Int = 0, f: Int = 0) -> String { waitingStripText(WaitingStripValue(needYou: n, waiting: w, questions: q, failed: f)).map { $0.lead + $0.rest } ?? "nothing" }
    check("waiting strip: names what waits: permission asks \"need your OK\", ended turns \"finished\"",
          words(2, 2) == "2 need your OK" && words(1, 1) == "1 needs your OK" && words(0, 4) == "4 sessions finished" && words(0, 1) == "1 session finished"
          && words(1, 5) == "1 needs your OK · 4 finished" && words(3, 7) == "3 need your OK · 4 finished",
          "\(words(2, 2)) | \(words(1, 1)) | \(words(0, 4)) | \(words(0, 1)) | \(words(1, 5)) | \(words(3, 7))")
    check("waiting strip: a question \"has a question\", a failed turn \"failed\"",
          words(1, 1, q: 1) == "1 has a question" && words(2, 2, q: 2) == "2 have questions" && words(2, 6, q: 1) == "1 needs your OK · 1 has a question · 4 finished"
          && words(0, 4, f: 1) == "3 finished · 1 failed" && words(1, 4, f: 1) == "1 needs your OK · 2 finished · 1 failed" && words(0, 1, f: 1) == "1 failed",
          "\(words(1, 1, q: 1)) | \(words(2, 6, q: 1)) | \(words(0, 4, f: 1)) | \(words(1, 4, f: 1)) | \(words(0, 1, f: 1))")
    check("waiting strip: nothing waits, nothing is drawn", waitingStripText(WaitingStripValue(needYou: 0, waiting: 0)) == nil)
    check("waiting: a folder path is shortened to its last two folders", waitingShortPath("/Users/sample/work/website") == "…/work/website" && waitingShortPath("website") == "website",
          waitingShortPath("/Users/sample/work/website"))
    check("waiting keys: ↑ ↓ Return Space Esc, the keypad's Enter too, nothing else",
          waitingKey(forKeyCode: 126) == .up && waitingKey(forKeyCode: 125) == .down && waitingKey(forKeyCode: 36) == .open && waitingKey(forKeyCode: 76) == .open
          && waitingKey(forKeyCode: 49) == .toggle && waitingKey(forKeyCode: 53) == .escape && waitingKey(forKeyCode: 0) == nil && waitingKey(forKeyCode: 51) == nil)

    // ── the list's state: paging, the keyboard, the click guard ──────────────────────────────────────────────────────
    var st = WaitingListState(open: true)
    check("waiting list: seven rows are two pages, the first of five (\"1–5 of 7\")", WaitingListState.pageCount(7) == 2 && st.visible(seven).count == 5 && st.range(seven) == "1–5 of 7", st.range(seven))
    st.showPage(1, seven)
    check("waiting list: ▼ shows the last two (\"6–7 of 7\"), and the page never runs past the ends", st.visible(seven).map(\.id) == ["p5", "p6"] && st.range(seven) == "6–7 of 7", st.range(seven))
    st.showPage(1, seven); st.showPage(1, seven)
    check("waiting list: ▼ at the end stays on the last page", st.page == 1)
    st.showPage(-3, seven)
    check("waiting list: ▲ at the top stays on the first page", st.page == 0)
    st.toggleShowAll()
    check("waiting list: Show all shows every row (\"All 7\"), Show fewer goes back to the first page", st.visible(seven).count == 7 && st.range(seven) == "All 7")
    st.toggleShowAll()
    check("waiting list: …back to five rows", st.visible(seven).count == 5 && !st.showAll)
    check("waiting list: four rows need no footer: one page, every row, \"All 4\"", WaitingListState(open: true, chosen: everyKind).visible(mixed).count == 4 && WaitingListState(chosen: everyKind).range(mixed) == "All 4")

    var kb = WaitingListState(open: true, chosen: everyKind)
    check("waiting keyboard: a closed list takes no key", { var c = WaitingListState(); return c.handle(.down, mixed) == nil && c.selected == nil && c.handle(.open, mixed) == nil }())
    check("waiting keyboard: ↓ chooses the first row, ↓ the next, ↑ back", { _ = kb.handle(.down, mixed); let a = kb.selected; _ = kb.handle(.down, mixed); let b = kb.selected; _ = kb.handle(.up, mixed); return a == "w1" && b == "a1" && kb.selected == "w1" }(), "\(String(describing: kb.selected))")
    check("waiting keyboard: ↑ with nothing chosen chooses the last row", { var c = WaitingListState(open: true, chosen: everyKind); _ = c.handle(.up, mixed); return c.selected == "m1" }())
    check("waiting keyboard: Return is Open, for the chosen row (never Allow, never anything else)", kb.handle(.open, mixed) == .open("w1"))
    check("waiting keyboard: Return with nothing chosen does nothing", { var c = WaitingListState(open: true); return c.handle(.open, mixed) == nil }())
    check("waiting keyboard: Space opens the chosen row's detail and again closes it", { let a = kb.handle(.toggle, mixed); let e1 = kb.expanded; _ = kb.handle(.toggle, mixed); return a == .toggled("w1") && e1 == "w1" && kb.expanded == nil }())
    check("waiting keyboard: Space on a row that can't be opened (no detail) does nothing", { var c = WaitingListState(open: true, selected: "m1", chosen: everyKind); return c.handle(.toggle, mixed) == nil && c.expanded == nil }())
    check("waiting keyboard: ↓ at the end of a page goes on to the next page, ↑ at its start back", {
        var c = WaitingListState(open: true, selected: "p4"); _ = c.handle(.down, seven); let a = (c.page, c.selected)
        _ = c.handle(.up, seven); return a == (1, "p5") && c.page == 0 && c.selected == "p4"
    }())
    check("waiting keyboard: Esc closes the list and lets go of the opened row", { var c = WaitingListState(open: true, selected: "w1", expanded: "w1"); let e = c.handle(.escape, mixed); return e == .closed && !c.open && c.expanded == nil }())
    var gone = WaitingListState(open: true, selected: "a1", expanded: "a1", fullShown: ["a1"], clicked: ["a1"])
    gone.reconcile([npm])
    check("waiting list: a row that leaves takes its choice, its opened detail and its click mark with it", gone.selected == nil && gone.expanded == nil && gone.fullShown.isEmpty && gone.clicked.isEmpty)
    // rows that arrive or leave: the opened row stays on the page on screen; nothing left closes the list
    var pg = WaitingListState(open: true, expanded: "p4")
    let withNew = [perm("n0", "new", "ls", "now")] + seven       // a new ask sorts first and pushes p4 from index 4 to 5
    pg.reconcile(withNew)
    check("waiting list: a new row sorting first moves the page to the one that holds the opened row", pg.page == 1 && pg.visible(withNew).contains { $0.id == "p4" }, "\(pg.page)")
    var emptied = WaitingListState(open: true, selected: "p1", expanded: "p1", fullShown: ["p1"], page: 1, showAll: true)
    emptied.reconcile([])
    check("waiting list: with no row left the list closes and lets go of everything (a later row finds it closed)", !emptied.open && emptied.expanded == nil && emptied.selected == nil && emptied.page == 0 && !emptied.showAll)
    var guardSt = WaitingListState(open: true, clicked: ["w1"])
    check("waiting click: after Allow or Deny the row says Sending… at once; another row is not touched", guardSt.effectiveActions(npm) == .sending && guardSt.effectiveActions(edit) == .ready)
    guardSt.reconcile([Row(id: "w1", folder: "website", profile: "Main", place: .terminal, kind: .permission, waitingFor: "12 min", summary: "npm test", actions: .sent)])
    check("waiting click: …and when the logic's value has moved on (sent), the click mark goes and the logic's word shows", guardSt.clicked.isEmpty && guardSt.effectiveActions(Row(id: "w1", folder: "", place: .terminal, kind: .permission, waitingFor: "", summary: "", actions: .sent)) == .sent)
    let ask = WaitingListState(open: true, expanded: "w3")
    let bigRow = perm("w3", "website", "cat > scripts/release.sh …  34 lines", "12 min", detail: scriptDetail, full: true)
    check("waiting allow: with needsFullView, Allow is off while the row is closed, off while the box is capped, on once Show all is pressed",
          !WaitingListState(open: true).allowEnabled(bigRow) && !ask.allowEnabled(bigRow)
          && WaitingListState(open: true, expanded: "w3", fullShown: ["w3"]).allowEnabled(bigRow))
    check("waiting allow: a request of six lines or fewer is whole as soon as the row is open; a closed row never is",
          WaitingListState(open: true, expanded: "w1").allowEnabled(perm("w1", "website", "npm test", "1 min", full: true)) && !WaitingListState(open: true).allowEnabled(perm("w1", "website", "npm test", "1 min", full: true)))
    check("waiting allow: whatever needsFullView says, a closed row's Allow is off (its line is cut at about 45 characters): the row must be opened and shown whole",
          !WaitingListState(open: true).allowEnabled(npm) && WaitingListState(open: true, expanded: "w1").allowEnabled(npm))
    check("waiting list: opening another row lets go of the first one's full box", { var c = WaitingListState(open: true, expanded: "w3", fullShown: ["w3"]); c.toggleExpanded("w1"); return c.expanded == "w1" && c.fullShown.isEmpty }())

    // ── drawn offscreen at the chat's 520 pt ─────────────────────────────────────────────────────────────────────────
    let width: CGFloat = 520, scale: CGFloat = 2
    func section(_ rows: [Row], _ state: WaitingListState, stripValue: WaitingStripValue? = nil, clear: Bool = false) -> some View {
        WaitingSectionView(strip: stripValue ?? strip(rows), rows: rows, state: state,
                           onOpen: { _ in }, onAllow: { _, _ in }, onDeny: { _, _ in }, onAsk: { _ in }, onToggle: { _ in }, onShowAll: {},
                           onClear: clear ? { _ in } : nil, onClearAll: clear ? { _ in } : nil)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(width: width).fixedSize(horizontal: false, vertical: true)
            .background(QCColor.window)
            .environment(\.qcRendering, true).environment(\.colorScheme, .dark)
    }
    func draw(_ rows: [Row], _ state: WaitingListState, stripValue: WaitingStripValue? = nil, clear: Bool = false) -> NSBitmapImageRep? {
        let r = ImageRenderer(content: section(rows, state, stripValue: stripValue, clear: clear)); r.scale = scale
        guard let cg = r.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg)
    }
    typealias RGB = (r: Double, g: Double, b: Double)
    func px(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> RGB? {      // pixels
        guard x >= 0, y >= 0, x < rep.pixelsWide, y < rep.pixelsHigh, let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return nil }
        return (Double(c.redComponent) * 255, Double(c.greenComponent) * 255, Double(c.blueComponent) * 255)
    }
    func dist(_ a: RGB, _ b: RGB) -> Double { max(abs(a.r - b.r), abs(a.g - b.g), abs(a.b - b.b)) }
    func over(_ base: RGB, _ a: Double) -> RGB { (base.r + (255 - base.r) * a, base.g + (255 - base.g) * a, base.b + (255 - base.b) * a) }
    /// A vertical run of pixels at column x (points) where `isKey(pixel x, pixel y)` holds: [start, end) in points.
    func runs(_ rep: NSBitmapImageRep, atX x: CGFloat, _ isKey: (Int, Int) -> Bool) -> [(CGFloat, CGFloat)] {
        var out: [(CGFloat, CGFloat)] = [], start: Int? = nil
        for y in 0..<rep.pixelsHigh {
            let on = isKey(Int(x * scale), y)
            if on, start == nil { start = y }
            if !on, let s = start { out.append((CGFloat(s) / scale, CGFloat(y) / scale)); start = nil }
        }
        return out
    }
    let openX = width - 10 - WaitingMetrics.rowInset - WaitingMetrics.openWidth          // the left edge of every Open key
    let rightEdge = width - 10 - WaitingMetrics.rowInset                                 // the right edge of Open, Deny and Allow
    let dir = ProcessInfo.processInfo.environment["QC_WAITING_PNG_DIR"]
    func png(_ rep: NSBitmapImageRep?, _ name: String) {
        guard let dir, let rep else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name + ".png"))
    }

    /// What a drawn state tells: the Open keys' rows, the Review keys found under them (a closed permission row's one key), the answer keys
    /// found elsewhere (Deny and Allow at the end of an opened row: the run through Allow's middle), how far a key's fill stands from the
    /// row's own (0.12 white on Open, 0.07 on Review, Deny and a quiet Allow), and how tinted a key is (red over blue: Allow's accent).
    struct Looked {
        var rep: NSBitmapImageRep; var opens: [(CGFloat, CGFloat)]; var reviews: [(y0: CGFloat, y1: CGFloat, lift: Double)]
        var answers: [(y0: CGFloat, y1: CGFloat, tint: Double)]; var openLift: Double
    }

    /// Draws a state, saves its picture, and checks the key positions: Open on every row, Review on `reviewRows` closed permission rows
    /// (under Open, inside the row's second line), Allow (with Deny left of it) at the end of `answerRows` opened rows.
    @discardableResult
    func look(_ name: String, _ rows: [Row], _ state: WaitingListState, openRows: Int, reviewRows: Int, answerRows: Int = 0, stripValue: WaitingStripValue? = nil, clear: Bool = false) -> Looked? {
        guard let rep = draw(rows, state, stripValue: stripValue, clear: clear) else { check("waiting \(name): drawn offscreen", false); return nil }
        png(rep, name)
        let base = px(rep, Int(15 * scale), Int(20 * scale)) ?? (0, 0, 0)           // the strip's own fill, left of its dot
        // the first row's Open key is always at the same place: its fill is the reference for every Open key
                // an Open key is the row's own fill lifted by the same step (an opened or chosen row's fill is a little lighter than the others')
        func lift(_ x: Int, _ y: Int) -> Double? {
            guard let k = px(rep, x, y), let bg = px(rep, Int((rightEdge + 5) * scale), y) else { return nil }
            return dist(k, bg)
        }
        let openStep = lift(Int((openX + 3) * scale), Int(58 * scale)) ?? 0
        func isOpen(_ x: Int, _ y: Int) -> Bool { lift(x, y).map { abs($0 - openStep) <= 5 } ?? false }
        let opens = runs(rep, atX: openX + 3, isOpen).filter { $0.1 - $0.0 >= 18 }
        check("waiting \(name): Open is on \(openRows) row\(openRows == 1 ? "" : "s"), a key \(Int(WaitingMetrics.openHeight)) pt high each", opens.count == openRows && opens.allSatisfy { abs(($0.1 - $0.0) - WaitingMetrics.openHeight) <= 3 }, "\(opens)")   // the run is cut by the key's rounded corners at x + 3
        // the same left edge on every row (the first pixel of the key's fill along its middle line) and the same right edge
        func edge(_ o: (CGFloat, CGFloat), _ fromRight: Bool) -> Int {
            let xs = Array(Int(446 * scale)..<Int(508 * scale)), y = Int((o.0 + WaitingMetrics.openHeight / 2) * scale)
            return (fromRight ? xs.reversed() : xs).first { x in isOpen(x, y) } ?? -1
        }
        let lefts = opens.map { edge($0, false) }, rights = opens.map { edge($0, true) }
        check("waiting \(name): Open has the same x on every row (left \(openX), right \(rightEdge))",
              !lefts.isEmpty && Set(lefts).count == 1 && abs(CGFloat(lefts[0]) / scale - openX) <= 1 && Set(rights).count == 1 && abs(CGFloat(rights[0] + 1) / scale - rightEdge) <= 1, "\(lefts) \(rights)")
        // Review (a closed permission row) and Allow (an opened one): a key of Open's height at the right edge, Review starting just under
        // Open inside the row's second line, Allow at the end of its row
        var reviews: [(y0: CGFloat, y1: CGFloat, lift: Double)] = [], answers: [(y0: CGFloat, y1: CGFloat, tint: Double)] = []
        // a key stands out from the row's own fill, just right of the key (the opened and chosen rows are a little lighter)
        var cands: [(CGFloat, CGFloat)] = [], from: Int? = nil
        for y in 0..<rep.pixelsHigh {
            let on = { () -> Bool in
                guard let k = px(rep, Int((rightEdge - 3) * scale), y), let bg = px(rep, Int((rightEdge + 5) * scale), y) else { return false }
                return dist(k, bg) > 4
            }()
            if on, from == nil { from = y }
            if !on, let f = from { cands.append((CGFloat(f) / scale, CGFloat(y) / scale)); from = nil }
        }
        let keyHigh: (CGFloat, CGFloat) -> Bool = { abs(($1 - $0) - WaitingMetrics.openHeight) <= 3 }
        for o in opens {
            guard let s = cands.first(where: { $0.0 >= o.1 && $0.0 <= o.1 + 8 && keyHigh($0.0, $0.1) }) else { continue }
            reviews.append((s.0, s.1, lift(Int((rightEdge - 3) * scale), Int(((s.0 + s.1) / 2) * scale)) ?? 0))
            check("waiting \(name): the Review key of the row at y \(Int(o.0)) is below Open (\(s.0) ≥ \(o.1)) and inside the row's second line", s.0 >= o.1 && s.1 <= o.1 + 2 + WaitingMetrics.line2 + 1, "open \(o) key \(s)")
            let ym = Int(((s.0 + s.1) / 2) * scale), bgk = px(rep, Int((rightEdge + 5) * scale), ym) ?? base
            let r = (0..<Int(508 * scale)).reversed().first { x in px(rep, x, ym).map { dist($0, bgk) > 4 } ?? false } ?? -1
            check("waiting \(name): …and ends at Open's right edge", abs(CGFloat(r + 1) / scale - rightEdge) <= 1, "\(r)")
        }
        check("waiting \(name): \(reviewRows) row\(reviewRows == 1 ? "" : "s") show Review under Open, none shows a dead Allow or a Deny", reviews.count == reviewRows, "\(reviews)")
        // Allow at the end of an opened row: Open's height, ending at its right edge, not under any Open key
        // (not Open itself, not Review under it, and not a wide box: a key is a short run at its middle line, the box runs across the row)
        for s in cands where keyHigh(s.0, s.1) && !opens.contains(where: { s.0 >= $0.0 - 3 && s.0 <= $0.1 + 8 }) {
            let ym = Int(((s.0 + s.1) / 2) * scale)
            guard let k = px(rep, Int((rightEdge - 3) * scale), ym), let bgk = px(rep, Int((rightEdge + 5) * scale), ym) else { continue }
            var x = Int((rightEdge - 1) * scale)
            while x > 0, let c = px(rep, x, ym), dist(c, bgk) > 4 { x -= 1 }
            guard CGFloat(Int((rightEdge - 1) * scale) - x) / scale < 90 else { continue }
            answers.append((s.0, s.1, k.r - k.b))
        }
        check("waiting \(name): \(answerRows) opened row\(answerRows == 1 ? "" : "s") show Allow (and Deny) at the end, Open's height, at Open's right edge", answers.count == answerRows, "\(answers)")
        return Looked(rep: rep, opens: opens, reviews: reviews, answers: answers, openLift: openStep)
    }

    // one permission
    look("1-one-permission", [npm], WaitingListState(open: true), openRows: 1, reviewRows: 1)
    // the strip closed: nothing but the strip
    if let closed = draw(mixed, WaitingListState()), let open = draw(mixed, WaitingListState(open: true, chosen: everyKind)) {
        png(closed, "0-strip-closed")
        check("waiting strip: closed, it is one 30 pt row (and the 8 pt above and below)", abs(CGFloat(closed.pixelsHigh) / scale - 46) <= 1, "\(closed.pixelsHigh)")
        check("waiting strip: opened, the list sits right under it", open.pixelsHigh > closed.pixelsHigh * 4, "\(open.pixelsHigh)")
    }
    // nothing needs the person, ended turns wait: the strip's chips, and the open list says so in one line until a chip is chosen
    if let empty = draw(fin2, WaitingListState(open: true)), let full = draw(fin2, WaitingListState(open: true, chosen: [.finished])), let closedStrip = draw(fin2, WaitingListState()) {
        png(empty, "0b-nothing-needs-you")
        check("waiting filter: with nothing needing the person the open list is one quiet line (shorter than the rows), under the strip",
              empty.pixelsHigh > closedStrip.pixelsHigh && empty.pixelsHigh < full.pixelsHigh, "\(closedStrip.pixelsHigh) \(empty.pixelsHigh) \(full.pixelsHigh)")
    } else { check("waiting filter: the empty list draws offscreen", false) }
    if let none = draw([], WaitingListState(open: true), stripValue: WaitingStripValue(needYou: 0, waiting: 0)) {
        check("waiting strip: nothing waiting draws nothing (no strip, no room)", none.pixelsHigh <= Int(2 * 8 * scale) + 1, "\(none.pixelsHigh)")
    } else { check("waiting strip: nothing waiting draws nothing (no strip, no room)", true) }
    // the mixed list: two permissions, a question, a finished one
    if let m = look("2-mixed", mixed, WaitingListState(open: true, chosen: everyKind), openRows: 4, reviewRows: 2), m.reviews.count == 2 {
        check("waiting mixed: a closed permission row has one quiet key, Review (under Open's own lift), and no Deny or a dead Allow", m.reviews[0].lift < m.openLift && m.reviews[1].lift < m.openLift, "\(m.reviews) open \(m.openLift)")
        check("waiting mixed: closed rows have one height whatever they carry (name, facts, preview: 80 pt apart)",
              zip(m.opens, m.opens.dropFirst()).allSatisfy { abs(($1.0 - $0.0) - 80) <= 1 }, "\(m.opens)")
    }
    // expanded with a long script: Allow off until the full view is open
    let long = perm("w3", "website", "cat > scripts/release.sh …  34 lines", "12 min", detail: scriptDetail, full: true)
    let capped = look("3a-script-capped", [long, edit], WaitingListState(open: true, selected: "w3", expanded: "w3"), openRows: 2, reviewRows: 1, answerRows: 1)
    let whole = look("3b-script-whole", [long, edit], WaitingListState(open: true, selected: "w3", expanded: "w3", fullShown: ["w3"]), openRows: 2, reviewRows: 1, answerRows: 1)
    if let c = capped, let w = whole, c.answers.count == 1, w.answers.count == 1 {
        check("waiting script: the request is held to six lines of the 34 and Allow is dimmed (its tint weaker than when lit)", c.answers[0].tint < w.answers[0].tint - 8, "\(c.answers[0].tint) \(w.answers[0].tint)")
        check("waiting script: with the whole request on screen Allow is the primary key (the accent's tint: red well over blue)", w.answers[0].tint > 25, "\(w.answers[0].tint)")
        check("waiting script: the whole text has no box of its own height: it is 28 lines taller than the held one", CGFloat(w.rep.pixelsHigh - c.rep.pixelsHigh) / scale >= 28 * 14, "\(w.rep.pixelsHigh) \(c.rep.pixelsHigh)")
        check("waiting script: the other, closed row has Review, not Allow", c.reviews.count == 1)
    }
    // a warned row: the tag, Allow quiet
    if let w = look("4-warned", [force, delete, npm], WaitingListState(open: true), openRows: 3, reviewRows: 3), w.reviews.count == 3 {
        check("waiting warned: closed warned rows show Review like any other", w.reviews.allSatisfy { $0.lift < w.openLift }, "\(w.reviews) open \(w.openLift)")
    }
    if let wo = look("4b-warned-open", [force], WaitingListState(open: true, selected: "w2", expanded: "w2"), openRows: 1, reviewRows: 0, answerRows: 1), wo.answers.count == 1 {
        check("waiting warned: opened, Allow is quiet (no accent tint)", wo.answers[0].tint < 15, "\(wo.answers[0].tint)")
    }
    // sending, then sent: the keys are replaced, Open stays where it was
    let sending = Row(id: "w1", folder: "website", profile: "Main", place: .terminal, kind: .permission, waitingFor: "12 min", summary: "npm test", detail: shortDetail, actions: .sending)
    let sent = Row(id: "w1", folder: "website", profile: "Main", place: .terminal, kind: .permission, waitingFor: "12 min", summary: "npm test", detail: shortDetail, actions: .sent)
    look("5a-sending", [sending, edit, question, finished], WaitingListState(open: true, chosen: everyKind), openRows: 4, reviewRows: 1)
    look("5b-sent", [sent, edit, question, finished], WaitingListState(open: true, chosen: everyKind), openRows: 4, reviewRows: 1, stripValue: WaitingStripValue(needYou: 3, waiting: 4))
    look("5c-click-guard", [npm, edit], WaitingListState(open: true, clicked: ["w1"]), openRows: 2, reviewRows: 1)
    // the same, opened: the text stands where the keys were, the row keeps its height
    if let a = look("5d-ready-open", [npm], WaitingListState(open: true, expanded: "w1"), openRows: 1, reviewRows: 0, answerRows: 1),
       let b = look("5e-sending-open", [sending], WaitingListState(open: true, expanded: "w1"), openRows: 1, reviewRows: 0, answerRows: 0) {
        check("waiting sending: opened, \"Sending…\" takes the keys' place and the row does not change height", a.rep.pixelsHigh == b.rep.pixelsHigh, "\(a.rep.pixelsHigh) \(b.rep.pixelsHigh)")
    }
    // six or more rows, paged
    look("6a-paged-first", seven, WaitingListState(open: true), openRows: 5, reviewRows: 5)
    look("6b-paged-second", seven, WaitingListState(open: true, page: 1), openRows: 2, reviewRows: 2)
    look("6c-show-all", seven, WaitingListState(open: true, showAll: true), openRows: 7, reviewRows: 7)
    // an "Answered there" row: Open only
    look("7-answered-there", [npm, there], WaitingListState(open: true), openRows: 2, reviewRows: 1)
    // the worst case for the first line: a long folder, a warning, two profiles, the longest wait
    let worst = perm("x1", "dashboard-frontend-service", "docker run --rm -e API_TOKEN= •••••••• -v \"$PWD\":/app -w /app node:20 sh -c \"npm ci && npm run build\"", "12 min",
                     profile: "Work", place: .claudeApp, warning: "Deletes files")
    look("8-worst-line", [worst, question], WaitingListState(open: true), openRows: 2, reviewRows: 1)
    // a note on a permission row (Open failed, the time to answer ran out): Open only, the note under the facts
    var noted = npm; noted.note = "Couldn't open that window"
    look("8b-note", [noted, edit], WaitingListState(open: true), openRows: 2, reviewRows: 1)
    look("8c-note-open", [noted], WaitingListState(open: true, expanded: "w1"), openRows: 1, reviewRows: 0, answerRows: 0)
    // a session's title as its name, the folder after it; two rows of one name told apart by a hint
    var titled = finished; titled.title = "pdf1 design from scratch"; titled.folder = "claude"
    var twin = finished; twin.id = "m2"; twin.folder = "claude"; twin.hint = "9 min"
    var twin1 = finished; twin1.id = "m3"; twin1.folder = "claude"; twin1.hint = "2 min"
    look("8d-titled", [titled, twin, twin1], WaitingListState(open: true, chosen: everyKind), openRows: 3, reviewRows: 0)
    // Clear (a ×) and Clear all (in the open strip's header): Open stays at one x on every row
    look("8e-clear", [noted, edit, finished], WaitingListState(open: true, expanded: "w1", chosen: everyKind), openRows: 3, reviewRows: 1, clear: true)
    // a question and a finished row opened
    let qopen = Row(id: "d1", folder: "dashboard", profile: "Work", place: .claudeApp, kind: .question, waitingFor: "3 min", summary: "Which database should the API use?",
                    detail: WaitingDetailValue(claudeSaid: "I need one choice before I wire the data layer.", fullText: "Which database should the API use?\nPostgres, SQLite or MySQL", lineCount: 2, folderPath: "/Users/sample/work/dashboard", mode: "asks before changes"), actions: .none)
    look("9-question-open", [qopen, finished], WaitingListState(open: true, selected: "d1", expanded: "d1", chosen: everyKind), openRows: 2, reviewRows: 0)
    print("waiting checks: pictures \(dir ?? "(QC_WAITING_PNG_DIR not set)")")
}
