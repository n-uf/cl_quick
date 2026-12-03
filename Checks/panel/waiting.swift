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
        WaitingStripValue(needYou: rows.filter { $0.kind == .permission || $0.kind == .question }.count, waiting: rows.count)
    }

    // ── the strip's words, the path, the key codes ───────────────────────────────────────────────────────────────────
    func words(_ n: Int, _ w: Int) -> String { waitingStripText(WaitingStripValue(needYou: n, waiting: w)).map { $0.lead + $0.rest } ?? "nothing" }
    check("waiting strip: \"3 need you · 4 waiting\"", words(3, 4) == "3 need you · 4 waiting", words(3, 4))
    check("waiting strip: one waits, \"1 waiting on you\"; one needs you of several, \"1 needs you · 4 waiting\"; none needs you, \"4 waiting\"",
          words(1, 1) == "1 waiting on you" && words(1, 4) == "1 needs you · 4 waiting" && words(0, 4) == "4 waiting", "\(words(1, 1)) | \(words(1, 4)) | \(words(0, 4))")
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
    check("waiting list: four rows need no footer: one page, every row, \"All 4\"", WaitingListState(open: true).visible(mixed).count == 4 && WaitingListState().range(mixed) == "All 4")

    var kb = WaitingListState(open: true)
    check("waiting keyboard: a closed list takes no key", { var c = WaitingListState(); return c.handle(.down, mixed) == nil && c.selected == nil && c.handle(.open, mixed) == nil }())
    check("waiting keyboard: ↓ chooses the first row, ↓ the next, ↑ back", { _ = kb.handle(.down, mixed); let a = kb.selected; _ = kb.handle(.down, mixed); let b = kb.selected; _ = kb.handle(.up, mixed); return a == "w1" && b == "a1" && kb.selected == "w1" }(), "\(String(describing: kb.selected))")
    check("waiting keyboard: ↑ with nothing chosen chooses the last row", { var c = WaitingListState(open: true); _ = c.handle(.up, mixed); return c.selected == "m1" }())
    check("waiting keyboard: Return is Open, for the chosen row (never Allow, never anything else)", kb.handle(.open, mixed) == .open("w1"))
    check("waiting keyboard: Return with nothing chosen does nothing", { var c = WaitingListState(open: true); return c.handle(.open, mixed) == nil }())
    check("waiting keyboard: Space opens the chosen row's detail and again closes it", { let a = kb.handle(.toggle, mixed); let e1 = kb.expanded; _ = kb.handle(.toggle, mixed); return a == .toggled("w1") && e1 == "w1" && kb.expanded == nil }())
    check("waiting keyboard: Space on a row that can't be opened (no detail) does nothing", { var c = WaitingListState(open: true, selected: "m1"); return c.handle(.toggle, mixed) == nil && c.expanded == nil }())
    check("waiting keyboard: ↓ at the end of a page goes on to the next page, ↑ at its start back", {
        var c = WaitingListState(open: true, selected: "p4"); _ = c.handle(.down, seven); let a = (c.page, c.selected)
        _ = c.handle(.up, seven); return a == (1, "p5") && c.page == 0 && c.selected == "p4"
    }())
    check("waiting keyboard: Esc closes the list and lets go of the opened row", { var c = WaitingListState(open: true, selected: "w1", expanded: "w1"); let e = c.handle(.escape, mixed); return e == .closed && !c.open && c.expanded == nil }())
    var gone = WaitingListState(open: true, selected: "a1", expanded: "a1", fullShown: ["a1"], clicked: ["a1"])
    gone.reconcile([npm])
    check("waiting list: a row that leaves takes its choice, its opened detail and its click mark with it", gone.selected == nil && gone.expanded == nil && gone.fullShown.isEmpty && gone.clicked.isEmpty)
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
    func section(_ rows: [Row], _ state: WaitingListState, stripValue: WaitingStripValue? = nil) -> some View {
        WaitingSectionView(strip: stripValue ?? strip(rows), rows: rows, state: state,
                           onOpen: { _ in }, onAllow: { _ in }, onDeny: { _ in }, onAsk: { _ in }, onToggle: { _ in }, onShowAll: {})
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(width: width).fixedSize(horizontal: false, vertical: true)
            .background(QCColor.window)
            .environment(\.qcRendering, true).environment(\.colorScheme, .dark)
    }
    func draw(_ rows: [Row], _ state: WaitingListState, stripValue: WaitingStripValue? = nil) -> NSBitmapImageRep? {
        let r = ImageRenderer(content: section(rows, state, stripValue: stripValue)); r.scale = scale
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

    /// What a drawn state tells: the Open keys' rows, the small keys found under them, and how far a key's fill stands from the strip's own
    /// (0.12 white on Open, 0.18 on a lit Allow, 0.07 on Deny and a quiet Allow, the picture's own colour space aside).
    struct Looked { var rep: NSBitmapImageRep; var opens: [(CGFloat, CGFloat)]; var smalls: [(y0: CGFloat, y1: CGFloat, lift: Double)]; var openLift: Double }

    /// Draws a state, saves its picture, and checks the key positions of every row that shows keys.
    @discardableResult
    func look(_ name: String, _ rows: [Row], _ state: WaitingListState, openRows: Int, keyRows: Int, stripValue: WaitingStripValue? = nil) -> Looked? {
        guard let rep = draw(rows, state, stripValue: stripValue) else { check("waiting \(name): drawn offscreen", false); return nil }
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
        // Deny and Allow: a key of the small height at the right edge, starting just under Open, inside the row's second line
        var smalls: [(y0: CGFloat, y1: CGFloat, lift: Double)] = []
        // a small key stands out from the row's own fill, just right of the key (the opened and chosen rows are a little lighter)
        var cands: [(CGFloat, CGFloat)] = [], from: Int? = nil
        for y in 0..<rep.pixelsHigh {
            let on = { () -> Bool in
                guard let k = px(rep, Int((rightEdge - 3) * scale), y), let bg = px(rep, Int((rightEdge + 5) * scale), y) else { return false }
                return dist(k, bg) > 4
            }()
            if on, from == nil { from = y }
            if !on, let f = from { cands.append((CGFloat(f) / scale, CGFloat(y) / scale)); from = nil }
        }
        for o in opens {
            guard let s = cands.first(where: { $0.0 >= o.1 && $0.0 <= o.1 + 8 && abs(($0.1 - $0.0) - WaitingMetrics.smallKeyHeight) <= 3 }) else { continue }
            smalls.append((s.0, s.1, lift(Int((rightEdge - 3) * scale), Int(((s.0 + s.1) / 2) * scale)) ?? 0))
            check("waiting \(name): the keys of the row at y \(Int(o.0)) are below Open (\(s.0) ≥ \(o.1)) and inside the row's second line", s.0 >= o.1 && s.1 <= o.1 + 2 + WaitingMetrics.line2 + 1, "open \(o) keys \(s)")
            let ym = Int(((s.0 + s.1) / 2) * scale), bgk = px(rep, Int((rightEdge + 5) * scale), ym) ?? base
            let r = (0..<Int(508 * scale)).reversed().first { x in px(rep, x, ym).map { dist($0, bgk) > 4 } ?? false } ?? -1
            check("waiting \(name): …and end at Open's right edge", abs(CGFloat(r + 1) / scale - rightEdge) <= 1, "\(r)")
        }
        check("waiting \(name): \(keyRows) row\(keyRows == 1 ? "" : "s") show Deny and Allow, small keys at the right edge", smalls.count == keyRows, "\(smalls)")
        return Looked(rep: rep, opens: opens, smalls: smalls, openLift: openStep)
    }

    // one permission
    look("1-one-permission", [npm], WaitingListState(open: true), openRows: 1, keyRows: 1)
    // the strip closed: nothing but the strip
    if let closed = draw(mixed, WaitingListState()), let open = draw(mixed, WaitingListState(open: true)) {
        png(closed, "0-strip-closed")
        check("waiting strip: closed, it is one 30 pt row (and the 8 pt above and below)", abs(CGFloat(closed.pixelsHigh) / scale - 46) <= 1, "\(closed.pixelsHigh)")
        check("waiting strip: opened, the list sits right under it", open.pixelsHigh > closed.pixelsHigh * 4, "\(open.pixelsHigh)")
    }
    if let none = draw([], WaitingListState(open: true), stripValue: WaitingStripValue(needYou: 0, waiting: 0)) {
        check("waiting strip: nothing waiting draws nothing (no strip, no room)", none.pixelsHigh <= Int(2 * 8 * scale) + 1, "\(none.pixelsHigh)")
    } else { check("waiting strip: nothing waiting draws nothing (no strip, no room)", true) }
    // the mixed list: two permissions, a question, a finished one
    if let m = look("2-mixed", mixed, WaitingListState(open: true), openRows: 4, keyRows: 2), m.smalls.count == 2 {
        check("waiting mixed: on closed rows Allow is dimmed (under Open's own lift) until the row is opened and read", m.smalls[0].lift < m.openLift && m.smalls[1].lift < m.openLift, "\(m.smalls) open \(m.openLift)")
        check("waiting mixed: rows have one height whatever they carry (permission and finished rows are 62 pt apart)",
              zip(m.opens, m.opens.dropFirst()).allSatisfy { abs(($1.0 - $0.0) - 62) <= 1 }, "\(m.opens)")
    }
    // expanded with a long script: Allow off until the full view is open
    let long = perm("w3", "website", "cat > scripts/release.sh …  34 lines", "12 min", detail: scriptDetail, full: true)
    let capped = look("3a-script-capped", [long, edit], WaitingListState(open: true, selected: "w3", expanded: "w3"), openRows: 2, keyRows: 2)
    let whole = look("3b-script-whole", [long, edit], WaitingListState(open: true, selected: "w3", expanded: "w3", fullShown: ["w3"]), openRows: 2, keyRows: 2)
    if let c = capped, let w = whole, c.smalls.count == 2, w.smalls.count == 2 {
        check("waiting script: the box is capped at six lines of the 34, Allow is dimmed (under Open's own lift)", c.smalls[0].lift < c.openLift && c.smalls[0].lift > 1, "\(c.smalls[0].lift) open \(c.openLift)")
        check("waiting script: with the whole request on screen Allow is the lit key", w.smalls[0].lift > w.openLift + 3, "\(w.smalls[0].lift) \(w.smalls[1].lift)")
        check("waiting script: the whole box is taller than the capped one by the 10 lines past the sixth (up to the sixteen-line cap)", CGFloat(w.rep.pixelsHigh - c.rep.pixelsHigh) / scale >= 10 * 17 - 4, "\(w.rep.pixelsHigh) \(c.rep.pixelsHigh)")
        check("waiting script: another, closed row's Allow is dimmed too (only the row opened and read has a live Allow)", c.smalls[1].lift < c.openLift, "\(c.smalls[1].lift)")
    }
    // a warned row: the tag, Allow quiet
    if let w = look("4-warned", [force, delete, npm], WaitingListState(open: true), openRows: 3, keyRows: 3), w.smalls.count == 3 {
        check("waiting warned: Allow is under Open's lift on all three closed rows (quiet on the warned ones, dimmed on the third)",
              w.smalls.allSatisfy { $0.lift < w.openLift }, "\(w.smalls) open \(w.openLift)")
    }
    look("4b-warned-open", [force], WaitingListState(open: true, selected: "w2", expanded: "w2"), openRows: 1, keyRows: 1)
    // sending, then sent: the keys are replaced, Open stays where it was
    let sending = Row(id: "w1", folder: "website", profile: "Main", place: .terminal, kind: .permission, waitingFor: "12 min", summary: "npm test", detail: shortDetail, actions: .sending)
    let sent = Row(id: "w1", folder: "website", profile: "Main", place: .terminal, kind: .permission, waitingFor: "12 min", summary: "npm test", detail: shortDetail, actions: .sent)
    look("5a-sending", [sending, edit, question, finished], WaitingListState(open: true), openRows: 4, keyRows: 1)
    look("5b-sent", [sent, edit, question, finished], WaitingListState(open: true), openRows: 4, keyRows: 1, stripValue: WaitingStripValue(needYou: 3, waiting: 4))
    look("5c-click-guard", [npm, edit], WaitingListState(open: true, clicked: ["w1"]), openRows: 2, keyRows: 1)
    // six or more rows, paged
    look("6a-paged-first", seven, WaitingListState(open: true), openRows: 5, keyRows: 5)
    look("6b-paged-second", seven, WaitingListState(open: true, page: 1), openRows: 2, keyRows: 2)
    look("6c-show-all", seven, WaitingListState(open: true, showAll: true), openRows: 7, keyRows: 7)
    // an "Answered there" row: Open only
    look("7-answered-there", [npm, there], WaitingListState(open: true), openRows: 2, keyRows: 1)
    // the worst case for the first line: a long folder, a warning, two profiles, the longest wait
    let worst = perm("x1", "dashboard-frontend-service", "docker run --rm -e API_TOKEN= •••••••• -v \"$PWD\":/app -w /app node:20 sh -c \"npm ci && npm run build\"", "12 min",
                     profile: "Work", place: .claudeApp, warning: "Deletes files")
    look("8-worst-line", [worst, question], WaitingListState(open: true), openRows: 2, keyRows: 1)
    // a question and a finished row opened
    let qopen = Row(id: "d1", folder: "dashboard", profile: "Work", place: .claudeApp, kind: .question, waitingFor: "3 min", summary: "Which database should the API use?",
                    detail: WaitingDetailValue(claudeSaid: "I need one choice before I wire the data layer.", fullText: "Which database should the API use?\nPostgres, SQLite or MySQL", lineCount: 2, folderPath: "/Users/sample/work/dashboard", mode: "asks before changes"), actions: .none)
    look("9-question-open", [qopen, finished], WaitingListState(open: true, selected: "d1", expanded: "d1"), openRows: 2, keyRows: 0)
    print("waiting checks: pictures \(dir ?? "(QC_WAITING_PNG_DIR not set)")")
}
