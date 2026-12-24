// "Waiting on you" checks (Modules/quick_ui/Waiting*.swift, docs/design/waiting-on-you-actions-sketch.html, round 2 and the operator's
// corrections): the strip and the list drawn offscreen at the chat's 520 pt width (ImageRenderer, nothing shown, no mouse, no key, no
// clipboard) in the sketch's states, and what can be said of them from the drawn pixels: Open at one x on every row and on every
// line 1; Deny and Allow on line 2, under Open, ending at its edge; Allow quiet on a warned row and off until the whole request is
// on screen; "Sending…" and "Sent" instead of the keys; the page's rows; and the list's state (paging, ↑ ↓ Return Space Esc, the
// click guard) as plain values. With QC_WAITING_PNG_DIR set it also writes a picture of each state. Sample data only.
//   (called from Checks/panel/main.swift)

import AppKit
import SwiftUI
@testable import quick_ui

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
        Row(id: id, folder: folder, profile: profile, place: place, kind: .permission, waitingFor: wait, summary: sum, detail: detail, actions: actions, needsFullView: full, warning: warning, digest: "d-" + id)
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
          defaultView.filtered(mixed).map(\.id) == ["w1", "a1", "d1"] && defaultView.showsOnlyNeedYou,
          "\(defaultView.filtered(mixed).map(\.id))")
    check("waiting filter: a view that shows only asks and questions, with none left, says \"Nothing needs you\"; the strip still has its chips",
          defaultView.visible(fin2).isEmpty && defaultView.emptyLine == "Nothing needs you" && chips(0, 2) == ["Finished 2"])
    var chip = WaitingListState()
    chip.toggleChip(.finished, fin2)
    check("waiting filter: a chip on a closed list opens it on that kind alone (a paused turn is a finished one)", chip.open && chip.effective == [.finished] && chip.visible(fin2).count == 2 && !chip.showsOnlyNeedYou)
    var more = WaitingListState(open: true)
    more.toggleChip(.finished, mixed)
    check("waiting filter: on the open list a chip adds its kind to what shows", more.effective == [.ok, .question, .finished] && more.visible(mixed).count == 4)
    more.toggleChip(.ok, mixed); more.toggleChip(.question, mixed)
    check("waiting filter: and turns it off again", more.effective == [.finished] && more.visible(mixed).map(\.id) == ["m1"])
    more.toggleChip(.finished, mixed)
    check("waiting filter: the last kind turned off leaves nothing shown (the click wins; the chips are still there to turn one on)",
          more.chosen == Set<WaitingGroup>() && more.visible(mixed).isEmpty && more.emptyLine == "Nothing in this view")
    var back = WaitingListState(open: true)
    back.toggleChip(.finished, mixed); back.toggleChip(.finished, mixed)
    check("waiting filter: the default set chosen by hand shows what the default shows", back.effective == WaitingGroup.needYou && back.visible(mixed).count == 3)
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

    // ── nothing needs the person: the open list shows what finished instead of looking empty (sketch A) ─────────────
    func opened(_ rows: [Row]) -> WaitingListState { var s = WaitingListState(); s.open = true; s.opened(rows); return s }
    let ended = fin2 + [failedRow]
    let a1 = opened(ended)
    check("waiting empty list A1: nothing needs you: the finished, paused and failed rows are listed, their chips lit, a quiet line on top, Clear all shown",
          a1.visible(ended).map(\.id) == ["f1", "f2", "x9"] && a1.isOn(.finished) && a1.isOn(.failed) && a1.topLine(ended) == "Nothing needs you" && a1.canClearAll(ended),
          "\(a1.visible(ended).map(\.id)) \(a1.effective) \(String(describing: a1.topLine(ended)))")
    let a2 = opened(fin2 + [npm])
    check("waiting empty list A2: an ask and finished rows: only the ask, Finished off (as the default has always been), no quiet line, nothing for Clear all to hide",
          a2.visible(fin2 + [npm]).map(\.id) == ["w1"] && !a2.isOn(.finished) && a2.isOn(.ok) && a2.topLine(fin2 + [npm]) == nil && !a2.canClearAll(fin2 + [npm]))
    var a2b = a2
    a2b.toggleChip(.finished, fin2 + [npm])
    check("waiting empty list A2: the Finished chip turns them on under the ask; Clear all is back", a2b.visible(fin2 + [npm]).count == 3 && a2b.canClearAll(fin2 + [npm]))
    // an ask or a question arriving while the finished rows show goes on top; nothing is taken away
    var arr = opened(fin2)
    arr.selected = "f2"
    arr.reconcile(fin2 + [npm])
    check("waiting empty list: an ask arriving while the finished rows show is listed (its chip on) and the finished rows stay; the row under the pointer stays chosen",
          Set(arr.visible(fin2 + [npm]).map(\.id)) == ["w1", "f1", "f2"] && arr.isOn(.ok) && arr.isOn(.finished) && arr.selected == "f2" && arr.topLine(fin2 + [npm]) == nil,
          "\(arr.visible(fin2 + [npm]).map(\.id)) \(arr.effective)")
    arr.reconcile(fin2 + [npm, question])
    check("waiting empty list: …and a question arriving too", Set(arr.visible(fin2 + [npm, question]).map(\.id)) == ["w1", "d1", "f1", "f2"] && arr.isOn(.question))
    arr.reconcile(fin2 + [question])
    check("waiting empty list: …the ask answered while the question waits: the same view, no jump", Set(arr.visible(fin2 + [question]).map(\.id)) == ["d1", "f1", "f2"])
    // the reverse: the last ask or question goes while the list is on the default
    var lastAsk = opened(fin2 + [npm])
    lastAsk.reconcile(fin2 + [npm, question])
    check("waiting empty list: on the default, a question arriving beside the ask changes nothing: still only what needs you", Set(lastAsk.visible(fin2 + [npm, question]).map(\.id)) == ["w1", "d1"])
    lastAsk.reconcile(fin2)
    check("waiting empty list: on the default, the last ask and question gone: the list switches to the finished rows under \"Nothing needs you\" (it never goes empty)",
          lastAsk.visible(fin2).map(\.id) == ["f1", "f2"] && lastAsk.isOn(.finished) && lastAsk.topLine(fin2) == "Nothing needs you" && lastAsk.open,
          "\(lastAsk.visible(fin2).map(\.id)) \(lastAsk.effective)")
    // a chip the person clicks wins until the list closes
    var off = opened(fin2)
    off.toggleChip(.finished, fin2)
    check("waiting empty list: Finished turned off: nothing shows, and the line says \"Nothing in this view\"", off.visible(fin2).isEmpty && !off.isOn(.finished) && off.emptyLine == "Nothing in this view" && off.topLine(fin2) == nil && !off.canClearAll(fin2))
    off.reconcile(fin2); off.reconcile(fin2 + [failedRow])
    check("waiting empty list: …and stays off while the rows change (a row of a kind the person turned off arriving shows nothing new)", off.visible(fin2 + [failedRow]).isEmpty && off.chosen == Set<WaitingGroup>())
    off.reconcile(fin2 + [failedRow, npm])
    check("waiting empty list: …but an ask arriving is never hidden", off.visible(fin2 + [failedRow, npm]).map(\.id) == ["w1"])
    var offAsk = opened(fin2 + [npm])
    offAsk.toggleChip(.finished, fin2 + [npm]); offAsk.toggleChip(.finished, fin2 + [npm])
    offAsk.reconcile(fin2)
    check("waiting empty list: Finished turned off beside an ask, the ask gone: it stays off (the default does not come back by itself)", offAsk.visible(fin2).isEmpty && offAsk.chosen == Set<WaitingGroup>() && !offAsk.isOn(.finished), "\(String(describing: offAsk.chosen))")
    off.open = false
    check("waiting empty list: closing the list forgets the click", off.chosen == nil && off.effective == WaitingGroup.needYou)
    off.open = true; off.opened(fin2)
    check("waiting empty list: …and the next opening starts on the default again (the finished rows, nothing needs you)", off.visible(fin2).map(\.id) == ["f1", "f2"] && off.isOn(.finished))
    var reopen = opened(fin2 + [npm])
    reopen.open = false; reopen.open = true; reopen.opened(fin2 + [npm])
    check("waiting empty list: reopened with an ask waiting: only what needs you", reopen.visible(fin2 + [npm]).map(\.id) == ["w1"])
    var reopenEsc = opened(fin2)
    _ = reopenEsc.handle(.escape, fin2); reopenEsc.open = true; reopenEsc.opened(fin2 + [npm])
    check("waiting empty list: a list closed with Esc while it showed the finished rows opens on the default of the rows then", reopenEsc.visible(fin2 + [npm]).map(\.id) == ["w1"])
    // Clear all is there only while a listed row is one it clears
    check("waiting clear all: not with asks and questions alone, not with nothing listed, yes with a finished, paused or failed row listed",
          !WaitingListState(open: true).canClearAll([npm, edit, question]) && !WaitingListState(open: true).canClearAll([]) && !WaitingListState(open: true).canClearAll(fin2)
          && WaitingListState(open: true, chosen: everyKind).canClearAll(mixed) && opened(fin2).canClearAll(fin2) && opened([failedRow]).canClearAll([failedRow]))
    check("waiting empty list: the keys, paging and range work on the rows listed (↑ chooses the last finished row)",
          { var c = opened(ended); _ = c.handle(.up, ended); return c.selected == "x9" && c.range(ended) == "All 3" }()
          && { var c = opened(ended); _ = c.handle(.down, ended); _ = c.handle(.clear, ended); return c.selected == "f2" }())
    // what the person turned off still depends on what is shown, not on the clicks' history: OK off and on again is the default view
    let fin4 = fin2 + [Row(id: "f3", folder: "web", place: .terminal, kind: .finished, waitingFor: "8 min", summary: "Done.", actions: .none),
                       Row(id: "f4", folder: "cli", place: .terminal, kind: .finished, waitingFor: "9 min", summary: "Done.", actions: .none)]
    var flip = opened(fin4 + [npm])
    flip.toggleChip(.ok, fin4 + [npm])
    check("waiting empty list: OK turned off beside finished rows: nothing shows (the click wins)", flip.visible(fin4 + [npm]).isEmpty && flip.emptyLine == "Nothing in this view")
    flip.toggleChip(.ok, fin4 + [npm])
    flip.reconcile(fin4)
    check("waiting empty list: OK off and on again, then the ask answered: the finished rows and \"Nothing needs you\" (the same view as without the clicks)",
          flip.visible(fin4).map(\.id) == ["f1", "f2", "f3", "f4"] && flip.topLine(fin4) == "Nothing needs you" && flip.isOn(.finished),
          "\(flip.visible(fin4).map(\.id)) \(String(describing: flip.chosen))")
    // an opening starts fresh: the first page, not "Show all", the chosen row only if it is still listed
    let fin7 = (0..<7).map { Row(id: "g\($0)", folder: "f\($0)", place: .terminal, kind: .finished, waitingFor: "\($0 + 1) min", summary: "Done.", actions: .none) }
    var fresh = opened(fin7)
    fresh.showPage(1, fin7); fresh.selected = "g6"; fresh.showAll = true
    fresh.open = false
    fresh.reconcile(seven + fin7)
    fresh.open = true; fresh.opened(seven + fin7)
    check("waiting empty list: closed on page 2 of the finished rows, then seven asks arrive: the next opening is on the first page (\"1–5 of 7\"), not \"Show all\", the chosen row let go of",
          fresh.page == 0 && !fresh.showAll && fresh.range(seven + fin7) == "1–5 of 7" && fresh.selected == nil, "\(fresh.page) \(fresh.range(seven + fin7)) \(String(describing: fresh.selected))")
    var keep = opened(seven + fin7)
    keep.selected = "p1"; keep.opened(seven + fin7)
    check("waiting empty list: an opening keeps the chosen row while it is still listed", keep.selected == "p1")
    // Clear all hides only the finished, paused and failed rows listed, never an ask that is listed with them
    var withAsk = opened(fin2)
    withAsk.reconcile(fin2 + [npm])
    check("waiting clear all: an ask that landed on top of the finished rows is listed but never in Clear all's rows",
          withAsk.visible(fin2 + [npm]).map(\.id).contains("w1") && withAsk.clearAllIDs(fin2 + [npm]) == ["f1", "f2"] && withAsk.canClearAll(fin2 + [npm]),
          "\(withAsk.clearAllIDs(fin2 + [npm]))")
    check("waiting clear all: with only asks listed it has nothing to clear; the failed row is cleared too",
          opened(fin2 + [npm]).clearAllIDs(fin2 + [npm]).isEmpty && opened(ended).clearAllIDs(ended) == ["f1", "f2", "x9"])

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
          && waitingKey(forKeyCode: 49) == .toggle && waitingKey(forKeyCode: 53) == .escape && waitingKey(forKeyCode: 0) == nil
          && waitingKey(forKeyCode: 1) == .showAll && waitingKey(forKeyCode: 51) == .clear)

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

    // ── the answer keys (⌘↩ Allow, ⌘⌫ Deny, S, ⌫), as plain values and the checks' own clock: no key event, no window ────────
    do {
        func dperm(_ id: String, _ digest: String?, detail: WaitingDetailValue? = shortDetail, warning: String? = nil, actions: Row.ActionState = .ready, note: String? = nil) -> Row {
            Row(id: id, folder: "website", profile: "Main", place: .terminal, kind: .permission, waitingFor: "1 min", summary: "npm test", detail: detail, actions: actions,
                warning: warning, digest: digest, note: note)
        }
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)          // (the checks' own clock: a small epoch keeps the sums exact)
        let cmd: NSEvent.ModifierFlags = .command
        // the key table: exactly ⌘ for the chords; no bare key and no letter allows or denies
        check("waiting answer keys: ⌘↩ (and the keypad's ⌘Enter) is Allow, ⌘⌫ is Deny, by key code",
              waitingKey(forKeyCode: 36, flags: cmd) == .allow && waitingKey(forKeyCode: 76, flags: cmd) == .allow && waitingKey(forKeyCode: 51, flags: cmd) == .deny)
        check("waiting answer keys: ⌥⌘↩, ⇧⌘↩, ⌃⌘↩, ⌥⌘⌫ and ⇧⌘⌫ are not the chords; ⌘ and another key (S, A, D, space) is no key of the list",
              [NSEvent.ModifierFlags]([[.command, .option], [.command, .shift], [.command, .control]]).allSatisfy { waitingKey(forKeyCode: 36, flags: $0) == nil && waitingKey(forKeyCode: 51, flags: $0) == nil }
              && waitingKey(forKeyCode: 1, flags: cmd) == nil && waitingKey(forKeyCode: 0, flags: cmd) == nil && waitingKey(forKeyCode: 2, flags: cmd) == nil && waitingKey(forKeyCode: 49, flags: cmd) == nil)
        let bare: [NSEvent.ModifierFlags] = [[], .shift]
        check("waiting answer keys: with no ⌘, no key code from 0 to 127 is Allow or Deny (Return is Open, a letter is nothing: A and D included)",
              (0..<128).allSatisfy { c in bare.allSatisfy { f in let k = waitingKey(forKeyCode: UInt16(c), flags: f); return k != .allow && k != .deny } }
              && waitingKey(forKeyCode: 36) == .open && waitingKey(forKeyCode: 0) == nil && waitingKey(forKeyCode: 2) == nil)
        check("waiting answer keys: S and ⌫ take no modifier", waitingKey(forKeyCode: 1, flags: .shift) == nil && waitingKey(forKeyCode: 51, flags: .shift) == nil && waitingKey(forKeyCode: 1, flags: .option) == nil)
        check("waiting answer keys: a held key does not repeat (only ↑ ↓ do): Return, Space, S, ⌫, Allow, Deny, Esc act once",
              WaitingKey.allCases.allSatisfy { waitingKeyActs($0, isRepeat: false) } && waitingKeyActs(.up, isRepeat: true) && waitingKeyActs(.down, isRepeat: true)
              && [WaitingKey.open, .toggle, .escape, .allow, .deny, .showAll, .clear].allSatisfy { !waitingKeyActs($0, isRepeat: true) })

        // a request of 34 lines, shown 6: the chord does nothing but say why
        let big = dperm("w3", "dig-big", detail: scriptDetail)
        var closed = WaitingListState(open: true, selected: "w3")
        check("waiting answer keys: on a closed row ⌘↩ and ⌘⌫ do nothing (no answer, no click mark, no line)",
              closed.handle(.allow, [big], now: t0) == nil && closed.handle(.deny, [big], now: t0) == nil && closed.clicked.isEmpty && closed.quiet == nil && closed.hold == nil)
        var capped = WaitingListState(open: true, selected: "w3", expanded: "w3")
        check("waiting answer keys: on an opened row with lines still hidden ⌘↩ does nothing but set the quiet line (\"Read it all first…\")",
              capped.handle(.allow, [big], now: t0) == nil && capped.clicked.isEmpty && capped.hold == nil && capped.quiet == WaitingMetrics.readFirst
              && WaitingMetrics.readFirst == "Read it all first. Allow and Deny work once every line is shown.", capped.quiet ?? "nil")
        check("waiting answer keys: …⌘⌫ the same, and any other key clears the line",
              capped.handle(.deny, [big], now: t0) == nil && capped.clicked.isEmpty && capped.quiet == WaitingMetrics.readFirst
              && { _ = capped.handle(.up, [big], now: t0); return capped.quiet == nil }())
        check("waiting answer keys: …a warned 34-line request starts no hold before every line is shown", { var c = WaitingListState(open: true, selected: "w3", expanded: "w3"); let w = dperm("w3", "d", detail: scriptDetail, warning: "Force push"); return c.handle(.allow, [w], now: t0) == nil && c.hold == nil && c.quiet != nil }())
        check("waiting answer keys: S shows all the lines of the opened row, and then the line is gone and the chord answers",
              { _ = capped.handle(.allow, [big], now: t0); let a = capped.handle(.showAll, [big], now: t0); return a == nil && capped.fullShown.contains("w3") && capped.quiet == nil && capped.fullVisible(big) }()
              && capped.handle(.allow, [big], now: t0) == .allow("w3", "dig-big") && capped.clicked == ["w3"])
        check("waiting answer keys: S on a closed row, or on a request that is whole already, does nothing",
              { var c = WaitingListState(open: true, selected: "w3"); _ = c.handle(.showAll, [big], now: t0); var d = WaitingListState(open: true, selected: "w1", expanded: "w1"); _ = d.handle(.showAll, [dperm("w1", "d")], now: t0); return c.fullShown.isEmpty && d.fullShown.isEmpty }())

        // a whole request: Allow and Deny are one chord each; Return is Open
        let one = dperm("w1", "dig-one"), two = dperm("w2", "dig-two")
        var open1 = WaitingListState(open: true, selected: "w1", expanded: "w1")
        check("waiting answer keys: Return is Open for the chosen row, never Allow, even on an opened row with its whole request on screen",
              open1.handle(.open, [one, two], now: t0) == .open("w1") && open1.clicked.isEmpty && open1.hold == nil)
        check("waiting answer keys: ⌘↩ on the opened row with the whole request on screen is Allow for that row with the digest it was drawn with; the row says Sending… and the ring moves to the next row",
              open1.handle(.allow, [one, two], now: t0) == .allow("w1", "dig-one") && open1.clicked == ["w1"] && open1.effectiveActions(one) == .sending && open1.selected == "w2")
        check("waiting answer keys: a second ⌘↩ answers nothing (one answer per row: the ring is elsewhere, and the row has been clicked)",
              open1.handle(.allow, [one, two], now: t0) == nil && { var c = WaitingListState(open: true, selected: "w1", expanded: "w1", clicked: ["w1"]); return c.handle(.allow, [one, two], now: t0) == nil && c.handle(.deny, [one, two], now: t0) == nil }())
        var den = WaitingListState(open: true, selected: "w1", expanded: "w1")
        check("waiting answer keys: ⌘⌫ is Deny for that row with its digest, one chord, and the ring moves on", den.handle(.deny, [one, two], now: t0) == .deny("w1", "dig-one") && den.selected == "w2" && den.clicked == ["w1"])
        check("waiting answer keys: ⌘⌫ on a warned request is one chord too (no hold for Deny)", { var c = WaitingListState(open: true, selected: "w1", expanded: "w1"); return c.handle(.deny, [dperm("w1", "dig-w", warning: "Force push")], now: t0) == .deny("w1", "dig-w") }())
        // the ring on another row than the opened one: the key is for the chosen row, and that one is not opened
        check("waiting answer keys: the chord is for the chosen row only, and only if it is the opened one (an opened row elsewhere takes nothing)",
              { var c = WaitingListState(open: true, selected: "w2", expanded: "w1"); return c.handle(.allow, [one, two], now: t0) == nil && c.handle(.deny, [one, two], now: t0) == nil && c.clicked.isEmpty }())
        check("waiting answer keys: a question, a finished row, an ask answered elsewhere, a row with a note and a row without a digest take no chord",
              { () -> Bool in
                  let q = Row(id: "q1", folder: "d", place: .claudeApp, kind: .question, waitingFor: "1", summary: "?", detail: shortDetail, actions: .none, digest: "dq")
                  let f = Row(id: "f1", folder: "d", place: .terminal, kind: .finished, waitingFor: "1", summary: "done", detail: shortDetail, actions: .none, digest: "df")
                  let el = Row(id: "e1", folder: "d", place: .elsewhere, kind: .permission, waitingFor: "1", summary: "x", detail: shortDetail, actions: .ready, digest: "de")
                  let nt = dperm("n1", "dn", note: "Couldn't open that window"), nd = dperm("n2", nil), sent = dperm("n3", "d3", actions: .sent)
                  return [q, f, el, nt, nd, sent].allSatisfy { r in var c = WaitingListState(open: true, selected: r.id, expanded: r.id); return c.handle(.allow, [r], now: t0) == nil && c.handle(.deny, [r], now: t0) == nil && c.clicked.isEmpty && c.hold == nil }
              }())
        check("waiting answer keys: a closed list takes no chord", { var c = WaitingListState(selected: "w1", expanded: "w1"); return c.handle(.allow, [one], now: t0) == nil && c.handle(.deny, [one], now: t0) == nil && c.clicked.isEmpty }())

        // the digest: a request that changed under the row is never answered by a key meant for the old one
        let warned = dperm("w9", "dig-a", warning: "Force push")
        var hold = WaitingListState(open: true, selected: "w9", expanded: "w9")
        check("waiting hold: ⌘↩ on a warned request does not allow at once: it starts a hold on the digest drawn", hold.handle(.allow, [warned], now: t0) == nil && hold.hold == WaitingHold(id: "w9", digest: "dig-a", since: t0) && hold.clicked.isEmpty)
        check("waiting hold: the fill runs with the clock: 0 at the press, half at 0.3 s, full at 0.6 s", hold.holdFill(now: t0) == 0 && abs((hold.holdFill(now: t0.addingTimeInterval(0.3)) ?? -1) - 0.5) < 1e-6 && hold.holdFill(now: t0.addingTimeInterval(0.6)) == 1 && hold.holdFill(now: t0.addingTimeInterval(5)) == 1)
        check("waiting hold: held for less than 0.6 s it allows nothing (0, 0.3 and 0.599 s)", [0.0, 0.3, 0.599].allSatisfy { hold.tick([warned], now: t0.addingTimeInterval($0), held: true) == nil } && hold.hold != nil && hold.clicked.isEmpty)
        check("waiting hold: a new press (a release was missed) starts the hold afresh: it allows nothing at once, and not 0.6 s after the old start",
              hold.handle(.allow, [warned], now: t0.addingTimeInterval(0.4)) == nil && hold.hold?.since == t0.addingTimeInterval(0.4)
              && hold.tick([warned], now: t0.addingTimeInterval(0.4), held: true) == nil && hold.tick([warned], now: t0.addingTimeInterval(0.9), held: true) == nil)
        check("waiting hold: held to 0.6 s on the same request it allows, with the digest it started on; the ring moves on, the row says Sending…",
              hold.tick([warned], now: t0.addingTimeInterval(1.0), held: true) == .allow("w9", "dig-a") && hold.hold == nil && hold.clicked == ["w9"] && hold.effectiveActions(warned) == .sending)
        check("waiting hold: after it allowed, a late tick allows nothing again", hold.tick([warned], now: t0.addingTimeInterval(1.1), held: true) == nil)
        var early = WaitingListState(open: true, selected: "w9", expanded: "w9")
        _ = early.handle(.allow, [warned], now: t0)
        check("waiting hold: letting go early cancels it, and a later tick, even past 0.6 s, allows nothing", early.tick([warned], now: t0.addingTimeInterval(0.3), held: false) == nil && early.hold == nil
              && early.tick([warned], now: t0.addingTimeInterval(1), held: true) == nil && early.clicked.isEmpty)
        var changedMid = WaitingListState(open: true, selected: "w9", expanded: "w9")
        _ = changedMid.handle(.allow, [warned], now: t0)
        let swapped = dperm("w9", "dig-b", warning: "Force push")
        check("waiting hold: a request that changed while ⌘↩ was held (another digest) is refused; nothing is answered",
              changedMid.tick([swapped], now: t0.addingTimeInterval(0.7), held: true) == nil && changedMid.hold == nil && changedMid.clicked.isEmpty)
        var changedRec = WaitingListState(open: true, selected: "w9", expanded: "w9")
        _ = changedRec.handle(.allow, [warned], now: t0)
        changedRec.reconcile([swapped])
        check("waiting hold: the list's own look at changed rows lets go of the hold too, and a row that left does as well", changedRec.hold == nil && { var c = WaitingListState(open: true, selected: "w9", expanded: "w9"); _ = c.handle(.allow, [warned], now: t0); c.reconcile([one]); return c.hold == nil }())
        for (name, move) in [("another row chosen", { (c: inout WaitingListState) in c.selected = "w2" }), ("the row closed", { (c: inout WaitingListState) in c.expanded = nil }),
                             ("↓", { (c: inout WaitingListState) in _ = c.handle(.down, [warned, two], now: t0.addingTimeInterval(0.1)) }), ("Esc", { (c: inout WaitingListState) in _ = c.handle(.escape, [warned, two], now: t0.addingTimeInterval(0.1)) })] {
            var c = WaitingListState(open: true, selected: "w9", expanded: "w9")
            _ = c.handle(.allow, [warned, two], now: t0); move(&c)
            check("waiting hold: \(name) cancels the hold, and 0.6 s later nothing is allowed", c.hold == nil && c.tick([warned, two], now: t0.addingTimeInterval(0.7), held: true) == nil && c.clicked.isEmpty)
        }
        // a new request in the same row (the same id, another digest) is a request nobody has read: the row closes and its lines hide again
        var fresh = WaitingListState(open: true, selected: "w3", expanded: "w3", fullShown: ["w3"])
        fresh.reconcile([dperm("w3", "dig-old", detail: scriptDetail)])
        fresh.reconcile([dperm("w3", "dig-new", detail: scriptDetail)])
        check("waiting answer keys: a request replaced in an opened row (the same id, another digest) is closed and its lines hidden again, so no chord takes it unread",
              fresh.expanded == nil && !fresh.fullShown.contains("w3") && fresh.handle(.allow, [dperm("w3", "dig-new", detail: scriptDetail)], now: t0) == nil)
        var same = WaitingListState(open: true, selected: "w3", expanded: "w3", fullShown: ["w3"])
        same.reconcile([dperm("w3", "dig-old", detail: scriptDetail)]); same.reconcile([dperm("w3", "dig-old", detail: scriptDetail)])
        check("waiting answer keys: …a look at the same request again leaves the row opened", same.expanded == "w3" && same.fullShown.contains("w3"))

        // ⌫ clears a finished or failed row, never a permission or a question
        let fin = Row(id: "f1", folder: "docs", place: .terminal, kind: .finished, waitingFor: "5 min", summary: "Done.", detail: shortDetail, actions: .none)
        let fail = Row(id: "x1", folder: "api", place: .terminal, kind: .failed, waitingFor: "6 min", summary: "Stopped.", actions: .none)
        let ques = Row(id: "d1", folder: "dashboard", place: .claudeApp, kind: .question, waitingFor: "3 min", summary: "Which?", detail: shortDetail, actions: .none)
        let every = WaitingGroup.every
        check("waiting clear key: ⌫ clears the chosen finished or failed row (and a paused one) and the ring moves to the next row",
              { var c = WaitingListState(open: true, selected: "f1", chosen: every); let a = c.handle(.clear, [fin, fail, one], now: t0); return a == .clear("f1") && c.selected == "x1" }()
              && { var c = WaitingListState(open: true, selected: "x1", chosen: every); return c.handle(.clear, [fin, fail], now: t0) == .clear("x1") && c.selected == "f1" }())
        check("waiting clear key: ⌫ never clears a permission row or a question, closed or opened",
              { var c = WaitingListState(open: true, selected: "w1", chosen: every); var d = WaitingListState(open: true, selected: "w1", expanded: "w1", chosen: every); var e = WaitingListState(open: true, selected: "d1", expanded: "d1", chosen: every)
                return c.handle(.clear, [one, ques], now: t0) == nil && d.handle(.clear, [one, ques], now: t0) == nil && e.handle(.clear, [one, ques], now: t0) == nil && c.selected == "w1" }())
        check("waiting clear key: with no row chosen, ⌫ does nothing", { var c = WaitingListState(open: true, chosen: every); return c.handle(.clear, [fin], now: t0) == nil }())

        // the hints: the chosen row only, only for keys that work now
        let hs = WaitingListState(open: true, selected: "w1", expanded: "w1")
        check("waiting hints: the chosen opened row with its whole request shows ⌘↩ and ⌘⌫ and ↩ on Open; another row shows nothing",
              hs.hints(for: one) == { var h = WaitingKeyHints(); h.open = true; h.allow = .chord; h.deny = true; return h }() && hs.hints(for: two) == .none)
        check("waiting hints: a request with lines still hidden shows ↩ only (Allow and Deny have no hint); a closed chosen row too",
              WaitingListState(open: true, selected: "w3", expanded: "w3").hints(for: big) == { var h = WaitingKeyHints(); h.open = true; return h }()
              && WaitingListState(open: true, selected: "w1").hints(for: one) == { var h = WaitingKeyHints(); h.open = true; return h }())
        check("waiting hints: a warned request says hold ⌘↩, and shows its fill while held",
              { var c = WaitingListState(open: true, selected: "w9", expanded: "w9"); let a = c.hints(for: warned).allow; _ = c.handle(.allow, [warned], now: t0); return a == .hold && abs((c.hints(for: warned, now: t0.addingTimeInterval(0.3)).fill ?? -1) - 0.5) < 1e-6 }())
        check("waiting hints: a row clicked (Sending…) or a question shows no Allow or Deny hint; a closed list shows none at all",
              { let c = WaitingListState(open: true, selected: "w1", expanded: "w1", clicked: ["w1"]); return c.hints(for: one).allow == .none && !c.hints(for: one).deny }()
              && WaitingListState(open: true, selected: "d1", expanded: "d1").hints(for: ques).allow == .none && WaitingListState(selected: "w1", expanded: "w1").hints(for: one) == .none)
        func line(_ c: WaitingListState, _ rows: [Row], clear: Bool = true) -> String { c.hintLine(rows, canClear: clear).map { "\($0.key) \($0.words)" }.joined(separator: " | ") }
        check("waiting hint line 1A: a closed chosen row: ↑↓ choose, Space read the request, ↩ Open session, Esc close list",
              line(WaitingListState(open: true, selected: "w1"), [one]) == "↑↓ choose | Space read the request | ↩ Open session | Esc close list", line(WaitingListState(open: true, selected: "w1"), [one]))
        check("waiting hint line 1B: opened, all on screen: ⌘↩ Allow, ⌘⌫ Deny, ↩ Open session, Space close request, Esc close list",
              line(hs, [one]) == "⌘↩ Allow | ⌘⌫ Deny | ↩ Open session | Space close request | Esc close list", line(hs, [one]))
        check("waiting hint line 1C: opened, lines hidden: S Show all 34 lines first, no Allow or Deny",
              line(WaitingListState(open: true, selected: "w3", expanded: "w3"), [big]) == "S Show all 34 lines | ↩ Open session | Space close request | Esc close list", line(WaitingListState(open: true, selected: "w3", expanded: "w3"), [big]))
        check("waiting hint line 1D: a warned request: hold ⌘↩ Allow, ⌘⌫ Deny",
              line(WaitingListState(open: true, selected: "w9", expanded: "w9"), [warned]).hasPrefix("hold ⌘↩ Allow | ⌘⌫ Deny | ↩ Open session"))
        check("waiting hint line: a finished row adds ⌫ Clear only where the host has Clear; a permission row never",
              line(WaitingListState(open: true, selected: "f1", chosen: every), [fin]) == "↑↓ choose | Space open the row | ↩ Open session | ⌫ Clear | Esc close list"
              && !line(WaitingListState(open: true, selected: "f1", chosen: every), [fin], clear: false).contains("Clear") && !line(hs, [one]).contains("Clear"))
        check("waiting hint line: nothing chosen: ↑↓ choose and Esc only; a closed list or an empty one: no line",
              line(WaitingListState(open: true), [one]) == "↑↓ choose | Esc close list" && line(WaitingListState(), [one]).isEmpty && line(WaitingListState(open: true), []).isEmpty)
        // while the field has the keyboard the list has none: the chord never reaches the state (the catcher is not first responder);
        // and no ⌘↩ or ⌘⌫ is bound anywhere else in the chat (the panel's own key tables take neither)
        check("waiting answer keys: no chat key table binds ⌘↩ or ⌘⌫ (the digit keys and the function-arrow keys have no such code)",
              [UInt16(36), 76, 51].allSatisfy { QCDigitKeys.digit(keyCode: $0) == nil }
              && [36, 76, 51].allSatisfy { QuickChatPanel.chatKey(keyCode: $0, flags: .command) == nil && QuickChatPanel.chatKey(keyCode: $0, flags: []) == nil })

        // S by the layout's letter: "s" on any key, the S key's place on a layout without Latin letters, never another Latin letter's key
        check("waiting answer keys: S is the letter s (any key code), or the S key on a layout without Latin letters (ы); not the S key's place when it types another letter (Dvorak's o); never with a modifier",
              waitingKey(forKeyCode: 1, chars: "s") == .showAll && waitingKey(forKeyCode: 39, chars: "s") == .showAll && waitingKey(forKeyCode: 1, chars: "ы") == .showAll
              && waitingKey(forKeyCode: 1, chars: "o") == nil && waitingKey(forKeyCode: 2, chars: "ы") == nil && waitingKey(forKeyCode: 1, flags: .command, chars: "s") == nil
              && waitingKey(forKeyCode: 1, flags: .shift, chars: "s") == nil)

        // ── the catcher's own event path, offscreen: a window that is never shown, events built here (nothing is posted to the system, the
        // keyboard and the screen are not touched; the D key's state and the window notifications are the checks' own) ───────────────────
        final class Other: NSView { override var acceptsFirstResponder: Bool { true } }
        func ev(_ type: NSEvent.EventType, _ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = [], rep: Bool = false) -> NSEvent {
            NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: rep, keyCode: code)!
        }
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless], backing: .buffered, defer: true)
        let kv = WaitingKeyView(frame: NSRect(x: 0, y: 0, width: 50, height: 20)), other = Other(frame: NSRect(x: 60, y: 0, width: 50, height: 20))
        win.contentView?.addSubview(kv); win.contentView?.addSubview(other)
        var got: [WaitingKey] = [], released = 0, focus: [Bool] = []
        kv.active = true; kv.dIsDown = { false }
        kv.onKey = { got.append($0); return true }; kv.onRelease = { released += 1 }; kv.onFocus = { focus.append($0) }
        let cmdRet = ev(.keyDown, 36, "\r", .command), cmdBack = ev(.keyDown, 51, "\u{7F}", .command)
        // the list isn't first responder (the field is): the chords are the field's, the catcher lets them go on
        _ = win.makeFirstResponder(other)
        check("waiting catcher: while another view has the keyboard (the field), ⌘⌫ and ⌘↩ fall through (not taken, nothing acted on)",
              kv.performKeyEquivalent(with: cmdBack) == false && kv.performKeyEquivalent(with: cmdRet) == false && got.isEmpty && !kv.isLive)
        check("waiting catcher: a list that is closed (not active) takes no chord even as first responder", { kv.active = false; defer { kv.active = true }; return kv.performKeyEquivalent(with: cmdRet) == false && got.isEmpty }())
        check("waiting catcher: taking the keyboard tells the section (focus true)", win.makeFirstResponder(kv) && win.firstResponder === kv && focus.last == true)
        check("waiting catcher: as first responder it takes ⌘↩ and ⌘⌫ as key equivalents: Allow, Deny", kv.performKeyEquivalent(with: cmdRet) == true && kv.performKeyEquivalent(with: cmdBack) == true && got == [.allow, .deny], "\(got)")
        got = []
        check("waiting catcher: a repeat of ⌘↩ or ⌘⌫ is taken and does nothing", kv.performKeyEquivalent(with: ev(.keyDown, 36, "\r", .command, rep: true)) == true && kv.performKeyEquivalent(with: ev(.keyDown, 51, "\u{7F}", .command, rep: true)) == true && got.isEmpty)
        kv.keyDown(with: ev(.keyDown, 36, "\r", .command, rep: true)); kv.keyDown(with: ev(.keyDown, 36, "\r", [], rep: true)); kv.keyDown(with: ev(.keyDown, 1, "s", [], rep: true)); kv.keyDown(with: ev(.keyDown, 51, "\u{7F}", [], rep: true))
        check("waiting catcher: …and a repeat of Return, S, ⌫ or the chord through keyDown too; only ↑ ↓ repeat", got.isEmpty && { kv.keyDown(with: ev(.keyDown, 125, "", [], rep: true)); kv.keyDown(with: ev(.keyDown, 126, "", [], rep: true)); return got == [.down, .up] }())
        got = []
        kv.keyDown(with: ev(.keyDown, 36, "\r")); kv.keyDown(with: ev(.keyDown, 1, "s")); kv.keyDown(with: ev(.keyDown, 51, "\u{7F}")); kv.keyDown(with: ev(.keyDown, 36, "\r", .command))
        check("waiting catcher: keyDown: Return is Open (never Allow), S shows all, ⌫ clears; the chord's keyDown is Allow too, if no one took it as a key equivalent", got == [.open, .showAll, .clear, .allow], "\(got)")
        got = []
        kv.dIsDown = { true }
        check("waiting catcher: while the D key is down (⌘D hold to talk) ⌘↩ and ⌘⌫ are refused, through the key equivalent and through keyDown; Return alone still opens",
              kv.performKeyEquivalent(with: cmdRet) == true && kv.performKeyEquivalent(with: cmdBack) == true && { kv.keyDown(with: cmdRet); kv.keyDown(with: cmdBack); return got.isEmpty }()
              && { kv.keyDown(with: ev(.keyDown, 36, "\r")); return got == [.open] }())
        kv.dIsDown = { false }; got = []
        // a held chord ends: ↩ up, ⌘ up
        released = 0
        kv.keyUp(with: ev(.keyUp, 36, "\r", .command)); let afterReturnUp = released
        kv.keyUp(with: ev(.keyUp, 0, "a")); let afterOther = released
        kv.flagsChanged(with: ev(.flagsChanged, 55, "", .command)); let afterCmdDown = released
        kv.flagsChanged(with: ev(.flagsChanged, 55, "", []))
        check("waiting catcher: ↩ coming up and ⌘ coming up each end a held chord (onRelease); another key up or ⌘ going down do not", afterReturnUp == 1 && afterOther == 1 && afterCmdDown == 1 && released == 2, "\(afterReturnUp) \(afterOther) \(afterCmdDown) \(released)")
        // MUST: focus lost, window not key
        released = 0
        check("waiting catcher: the list losing the keyboard to another view (a ⌘-click on the field) says so (focus false) and ends a held chord", win.makeFirstResponder(other) && focus.last == false && released == 1, "\(focus) \(released)")
        _ = win.makeFirstResponder(kv); released = 0
        for (name, n) in [("the window stopped being key (another app, a click elsewhere, ⌘W hiding it)", NSWindow.didResignKeyNotification), ("the window was minimised", NSWindow.didMiniaturizeNotification),
                          ("the window was closed", NSWindow.willCloseNotification), ("the window was covered or hidden (occlusion)", NSWindow.didChangeOcclusionStateNotification)] {
            let before = released
            NotificationCenter.default.post(name: n, object: win)
            check("waiting catcher: \(name): a held chord ends (the first responder doesn't change then)", released == before + 1, "\(released) vs \(before)")
        }
        check("waiting catcher: a window that is not key and on screen is not live (a held chord's tick asks it), whoever is first responder", !kv.isLive && win.firstResponder === kv && !win.isKeyWindow)
        // a notice of another window is not this list's
        let before = released
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true))
        check("waiting catcher: another window losing key does not end this list's chord", released == before)
        kv.removeFromSuperview()
        let before2 = released
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: win)
        check("waiting catcher: a view taken out of its window has let go of its notices", released == before2)
    }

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
        let quietTop: CGFloat = state.topLine(rows) != nil ? 34 : 0          // ("Nothing needs you" on top of the rows: they start 34 pt lower)
        let openStep = lift(Int((openX + 3) * scale), Int((58 + quietTop) * scale)) ?? 0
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
            guard CGFloat(Int((rightEdge - 1) * scale) - x) / scale < 130 else { continue }          // (Allow with "hold ⌘↩" on it is about 100 pt; the box runs across the row)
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
    // nothing needs the person, ended turns wait: the strip's chips, and the open list shows the ended rows under one quiet line
    // (a view the person emptied with the chips is the quiet line alone)
    if let empty = draw(fin2, WaitingListState(open: true, chosen: Set<WaitingGroup>())), let full = draw(fin2, WaitingListState(open: true, chosen: [.finished])),
       let closedStrip = draw(fin2, WaitingListState()), let shown = draw(fin2, WaitingListState(open: true)) {
        png(empty, "0b-nothing-in-this-view"); png(shown, "0b-nothing-needs-you")
        check("waiting filter: a view the person emptied is one quiet line (shorter than the rows), under the strip",
              empty.pixelsHigh > closedStrip.pixelsHigh && empty.pixelsHigh < full.pixelsHigh, "\(closedStrip.pixelsHigh) \(empty.pixelsHigh) \(full.pixelsHigh)")
        check("waiting empty list: nothing needs the person: the open list is the quiet line on top of the two finished rows (the same as the Finished chip's view)",
              shown.pixelsHigh == full.pixelsHigh && shown.pixelsHigh > empty.pixelsHigh + Int(2 * 60 * scale), "\(empty.pixelsHigh) \(full.pixelsHigh) \(shown.pixelsHigh)")
    } else { check("waiting filter: the empty list draws offscreen", false) }
    if let none = draw([], WaitingListState(open: true), stripValue: WaitingStripValue(needYou: 0, waiting: 0)) {
        check("waiting strip: nothing waiting draws nothing (no strip, no room)", none.pixelsHigh <= Int(2 * 8 * scale) + 1, "\(none.pixelsHigh)")
    } else { check("waiting strip: nothing waiting draws nothing (no strip, no room)", true) }
    // the mixed list: two permissions, a question (read here only: Copy question is its one quiet key, as quiet as Review), a finished one
    if let m = look("2-mixed", mixed, WaitingListState(open: true, chosen: everyKind), openRows: 4, reviewRows: 3), m.reviews.count == 3 {
        check("waiting mixed: a closed permission row has one quiet key, Review (under Open's own lift), and no Deny or a dead Allow; the question that can only be read has Copy question the same way",
              m.reviews.allSatisfy { $0.lift < m.openLift }, "\(m.reviews) open \(m.openLift)")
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
    // the keys of the sketch's 1B–1D, drawn: the chosen row's Open ↩, ⌘⌫ and ⌘↩ on its keys, the hint line, the quiet line, the held fill
    look("10a-keys-opened", [npm, edit], WaitingListState(open: true, selected: "w1", expanded: "w1"), openRows: 2, reviewRows: 1, answerRows: 1)
    var quietState = WaitingListState(open: true, selected: "w3", expanded: "w3"); quietState.quiet = WaitingMetrics.readFirst
    look("10b-keys-capped-quiet", [long, edit], quietState, openRows: 2, reviewRows: 1, answerRows: 1)
    var heldState = WaitingListState(open: true, selected: "w2", expanded: "w2"); heldState.hold = WaitingHold(id: "w2", digest: "d-w2", since: Date().addingTimeInterval(-0.3))
    look("10c-keys-warned-held", [force], heldState, openRows: 1, reviewRows: 0, answerRows: 1)
    // sending, then sent: the keys are replaced, Open stays where it was
    let sending = Row(id: "w1", folder: "website", profile: "Main", place: .terminal, kind: .permission, waitingFor: "12 min", summary: "npm test", detail: shortDetail, actions: .sending)
    let sent = Row(id: "w1", folder: "website", profile: "Main", place: .terminal, kind: .permission, waitingFor: "12 min", summary: "npm test", detail: shortDetail, actions: .sent)
    look("5a-sending", [sending, edit, question, finished], WaitingListState(open: true, chosen: everyKind), openRows: 4, reviewRows: 2)          // (the edit's Review and the question's Copy question)
    look("5b-sent", [sent, edit, question, finished], WaitingListState(open: true, chosen: everyKind), openRows: 4, reviewRows: 2, stripValue: WaitingStripValue(needYou: 3, waiting: 4))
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
    look("8-worst-line", [worst, question], WaitingListState(open: true), openRows: 2, reviewRows: 2)          // (the permission's Review and the question's Copy question)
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
    look("9-question-open", [qopen, finished], WaitingListState(open: true, selected: "d1", expanded: "d1", chosen: everyKind), openRows: 2, reviewRows: 1)          // (a question that can only be read keeps Open and has Copy question)
    print("waiting checks: pictures \(dir ?? "(QC_WAITING_PNG_DIR not set)")")
}
