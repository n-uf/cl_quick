// The chat's text as rows of a table (Modules/quick_ui/Transcript.swift, TranscriptRows.swift): only what is in view is in the window, only
// the row that grows is drawn again, what is out of view is found all the same, and a selection outlives a scroll away from it. In the
// real panel, ordered in invisible, off every screen.
//   (called from Checks/panel/main.swift)

import AppKit
import SwiftUI
@testable import quick_ui

func transcriptChecks() {
    guard let p = panel() else { check("rows: the panel is there", false); return }
    // how an answer is cut
    let blocks = (0..<40).map { QuickChatBlock.paragraph("Paragraph \($0)") }
    let cut = QCTurnPiece.cut(blocks)
    check("rows: an answer is cut into rows of 12 blocks at most, none left out, in order",
          cut.map(\.count) == [12, 12, 12, 4] && cut.first?.lowerBound == 0 && zip(cut, cut.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound } && cut.last?.upperBound == 40, "\(cut)")
    check("rows: a row of long blocks goes on to the next once it has 2,400 bytes", QCTurnPiece.cut((0..<4).map { _ in .paragraph(String(repeating: "a", count: 1300)) }).map(\.count) == [2, 2])
    check("rows: a cut stays where it is as the answer grows", (1...40).allSatisfy { n in
        let c = QCTurnPiece.cut(Array(blocks.prefix(n)))
        return Array(c.dropLast()) == Array(cut.prefix(c.count - 1)) && c.last?.lowerBound == cut[c.count - 1].lowerBound
    })
    check("rows: an answer without words has none, a short one has one", QCTurnPiece.cut([]).isEmpty && QCTurnPiece.cut([.rule]) == [0..<1])
    // a code block that is still coming, or long, in pieces
    let code = (1...130).map { "let line\($0) = \($0)" }.joined(separator: "\n")
    let pieces = QCCodePiece.cut(code)
    check("rows: long code is cut after every 40 lines, and is the same code", pieces.count == 4 && pieces.joined(separator: "\n") == code && pieces.dropLast().allSatisfy { $0.split(separator: "\n").count == 40 }, "\(pieces.map { $0.split(separator: "\n").count })")
    check("rows: code of a few lines is one piece, as it is", QCCodePiece.cut("a\n\nb") == ["a\n\nb"] && QCCodePiece.cut("") == [""])
    func tall<V: View>(_ v: V) -> CGFloat { NSHostingView(rootView: v).fittingSize.height }
    let whole = tall(QCCodePiece.styled(Text(code))), inPieces = tall(VStack(alignment: .leading, spacing: QCCodePiece.lineSpacing) { ForEach(pieces.indices, id: \.self) { QCCodePiece(text: pieces[$0]) } })
    check("rows: …and as tall in pieces as in one (2 pt at most between them over 130 lines)", abs(whole - inPieces) <= 2 && whole > 1500, "\(whole) \(inPieces)")
    // its colours (Checks/codehighlight.sh has what they are): they change no line's height or width, in one text or in pieces
    if let swift = QCCodeLanguage.named("swift") {
        let tint = QCCodeTint(), small = QCCodePiece.cut(code, every: tint.lines(closed: false, colours: true)), places = tint.places(small, swift)
        func size<V: View>(_ v: V) -> CGSize { NSHostingView(rootView: v).fittingSize }
        let plain = size(QCCodePiece.styled(Text(code))), coloured = size(QCCodePiece.styled(Text(tint.whole(code, swift))))
        let growing = tall(VStack(alignment: .leading, spacing: QCCodePiece.lineSpacing) { ForEach(small.indices, id: \.self) { QCCodePiece(text: small[$0], language: swift, place: places[$0]) } })
        check("rows: code with colours is as large as without", abs(plain.height - coloured.height) < 0.6 && abs(plain.width - coloured.width) < 0.6, "\(plain) \(coloured)")
        check("rows: …and as tall while it comes, in smaller pieces (half a point a piece at most)", small.count > pieces.count && abs(growing - whole) <= CGFloat(small.count) / 2, "\(growing) \(whole) \(small.count)")
        check("rows: a block that came here keeps its small pieces once it is done; one made done has large ones, and so has plain code",
              tint.lines(closed: true, colours: true) < 40 && QCCodeTint().lines(closed: true, colours: true) == 40 && QCCodeTint().lines(closed: false, colours: false) == 40)
    } else { check("rows: Swift is a language with colours", false) }

    // (a scope of its own, so that nothing here holds the text afterwards)
    autoreleasepool { transcriptPanelChecks(p) }
    weak var gone = chat.model.scroll.transcript
    chat.model.newChat(); spin(0.2)
    chat.hide(); spin(0.3)
    check("rows: a new chat lets the text and its rows go", spinUntil(5) { gone == nil })
}

private func transcriptPanelChecks(_ p: QuickChatPanel) {
    let m = chat.model, sc = m.scroll
    m.newChat(); m.field = ""
    m.turns = (1...50).map { ChatScrollRig.turn($0, lines: 8) }
    chat.open(); spin(0.3)
    spinUntil(10) { sc.maxOffset() > 5000 }
    spinQuiet(p)
    guard let t = sc.transcript, let sv = sc.scrollView else { check("rows: the chat's text is there", false); return }
    func settle() { nextTurn("the scroll controller's look"); spin(0.15) }
    func user(scrollTo o: CGFloat) { sv.contentView.scroll(to: NSPoint(x: 0, y: o)); sv.reflectScrolledClipView(sv.contentView) }
    let ids = m.turns.map(\.id)
    sc.jumpToLatest(); settle()

    // what is in the window
    check("rows: the text is a table in a scroll view of its own, both the transcript's", sv === t.scrollView && sv.documentView is NSTableView && t.rowCount == 52, "\(t.rowCount)")
    check("rows: of 50 turns only the last few are in the window", !t.held.isEmpty && t.held.count <= 8 && t.held.last == .turn(ids[49], 0) && !t.held.contains(.turn(ids[0], 0)), "\(t.held.count) held")
    let places = t.places
    check("rows: every message, answer and footer has its place all the same, in order", places.map(\.id) == ids && places.allSatisfy { $0.question != nil && $0.answer != nil && $0.footer != nil }
          && zip(places, places.dropFirst()).allSatisfy { $0.end! < $1.question!.top } && places.allSatisfy { $0.question!.end < $0.answer!.top && $0.answer!.end < $0.footer!.top })
    check("rows: the text is as tall as its rows, the last footer 13 pt over its end", abs((sv.documentView?.frame.height ?? 0) - places[49].end! - 13) < 0.6, "\(sv.documentView?.frame.height ?? 0) \(places[49].end!)")
    // to a row that was never in view, and back
    let last = t.host(.turn(ids[49], 0))
    user(scrollTo: (sc.top(ofQuestion: ids[10]) ?? 0) + 5); settle()
    check("rows: scrolled to a turn far above, that one is in the window and the last is not", t.held.contains(.turn(ids[10], 0)) && !t.held.contains(.turn(ids[49], 0)) && t.held.count <= 8, "\(t.held.count)")
    check("rows: a row's place is where its view is", t.host(.turn(ids[10], 0)).map { h in abs(h.convert(h.bounds, to: sv.documentView).minY - (sc.top(ofQuestion: ids[10]) ?? 0) + 4) < 0.6 } == true)
    let before = t.drawn
    sc.goToStart(ofAnswer: ids[30]); settle()
    check("rows: a jump to an answer out of view lands on it", abs(sc.offset() - ((sc.top(ofAnswer: ids[30]) ?? 0) - QCChatScroll.inset)) < 1 && t.held.contains(.turn(ids[30], 0)))
    check("rows: …and draws only what came into view, though twenty more answers have their first line above it now", t.drawn - before <= 12, "\(t.drawn - before)")
    sc.jumpToLatest(); settle()
    check("rows: a row that comes back is the same view, with what was opened or picked in it", last != nil && t.host(.turn(ids[49], 0)) === last && t.held.contains(.turn(ids[49], 0)))
    func surface(_ x: CGFloat, _ y: CGFloat) -> Bool { sv.documentView.map { QCDragView.surface(at: $0.convert(NSPoint(x: x, y: y), to: nil), in: p) != nil } ?? false }
    check("rows: a press on empty room in the text (beside a message, under the last footer) finds the panel's drag surface, one on the message doesn't",
          surface(40, (sc.top(ofQuestion: ids[49]) ?? 0) + 10) && surface(60, sc.maxOffset() + sv.contentView.bounds.height - 4)
          && !surface(t.column.upperBound - 30, (sc.top(ofQuestion: ids[49]) ?? 0) + 15))

    // the pointer: on a row its keys show; a row that goes out of the window under it is told no exit
    func hovered(_ id: QCRowID) -> Bool { if case .turn(let r)? = t.host(id)?.content { return r.hovered } else { return false } }
    let under = QCRowID.turn(ids[48], 0)
    t.host(under)?.onHover(true)
    check("rows: the pointer on a turn, its row knows", hovered(under) && !hovered(.turn(ids[49], 0)))
    sc.goToStart(ofAnswer: ids[5]); settle()
    check("rows: …scrolled out of the window under the pointer, it is off it", t.host(under)?.window == nil && !hovered(under))

    // a selection, and a scroll away from it
    sc.jumpToLatest(); settle()
    func selectableTexts(_ v: NSView) -> [NSView] {
        QCTextLines.isInteraction(v) || v is NSTextView ? [v] : v.subviews.flatMap(selectableTexts)
    }
    func subviewClasses(_ v: NSView) -> [String] {
        [String(describing: type(of: v))] + v.subviews.flatMap(subviewClasses)
    }
    func selectedText(_ v: NSView) -> String? {
        if let tv = v as? NSTextView {
            let r = tv.selectedRange()
            return r.length > 0 ? (tv.string as NSString).substring(with: r) : nil
        }
        return v.accessibilitySelectedText()
    }
    func selectFour(_ v: NSView) -> String? {
        if let tv = v as? NSTextView {
            tv.setSelectedRange(NSRange(location: 0, length: 4))
            return selectedText(tv)
        }
        v.setAccessibilitySelectedTextRange(NSRange(location: 0, length: 4)); spin(0.1)
        return v.accessibilitySelectedText()
    }
    var checkedControl = false, controlHasText = false
    func selectionTarget(in h: QCRowHost) -> (view: NSView, cleanup: () -> Void)? {
        if let text = selectableTexts(h).last { return (text, {}) }
        if !checkedControl {
            let control = NSHostingView(rootView: Text("Sample selectable text").textSelection(.enabled))
            control.sizingOptions = []
            control.frame = NSRect(x: 0, y: 0, width: 200, height: 40)
            p.contentView?.addSubview(control)
            control.layoutSubtreeIfNeeded()
            controlHasText = !selectableTexts(control).isEmpty
            let classes = subviewClasses(control)
            control.removeFromSuperview()
            checkedControl = true
            if !controlHasText {
                print("NOTE rows: SwiftUI selectable Text exposes no interaction/NSTextView subview on this macOS (\(classes.joined(separator: ", "))); exercising keepSelection with a selectable NSTextView probe")
            }
        }
        guard !controlHasText else { return nil }
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 120, height: 20))
        tv.string = "Sample selectable text"
        tv.isEditable = false
        tv.isSelectable = true
        h.addSubview(tv)
        return (tv, { tv.removeFromSuperview() })
    }
    if let h = t.host(.turn(ids[49], 0)), let target = selectionTarget(in: h) {
        defer { target.cleanup() }
        let text = target.view
        p.makeFirstResponder(text)
        let words = selectFour(text)
        check("rows: (set-up) a text of an answer has the keyboard and a selection", p.firstResponder === text && words?.count == 4, "\(String(describing: words)) \(String(describing: p.firstResponder))")
        user(scrollTo: 200); settle()
        check("rows: scrolled far away from a selection, its text keeps the keyboard and the selection", p.firstResponder === text && text.window === p && selectedText(text) == words && h.stays == .selection,
              "\(String(describing: p.firstResponder)) \(String(describing: selectedText(text)))")
        check("rows: …out of view, at its row's place", abs(h.convert(h.bounds, to: sv.documentView).minY - (sc.top(ofQuestion: ids[49]) ?? 0) + 4) < 0.6 && !h.convert(h.bounds, to: sv.documentView).intersects(sv.contentView.bounds))
        sc.jumpToLatest(); settle()
        check("rows: …and there it is again after the way back", p.firstResponder === text && selectedText(text) == words && h.window === p)
        p.focusField(); user(scrollTo: 200); settle()
        check("rows: the keyboard back in the field, the row is let go like any other", h.stays == nil && h.window == nil, "\(String(describing: h.stays))")
        sc.jumpToLatest(); settle()
        check("rows: …and comes back into its cell", h.window === p && h.superview is QCRowCell)
    } else { check("rows: the last answer has a text", false, t.host(.turn(ids[49], 0)).map { "\(subviewClasses($0))" } ?? "no host") }

    // an answer that streams in
    var told = 0
    let watch = m.objectWillChange.sink { told += 1 }
    var turn = QuickChatTurn(question: "And the long one?", model: "Haiku 5.5"); turn.phase = .streaming
    m.turns.append(turn); m.scrollTick += 1; settle()
    m.turns[50].append(answer: "First"); m.scrollTick += 1; settle()
    let toldBefore = told, drawnBefore = t.drawn, shownBefore = sc.maxOffset()
    for i in 0..<30 { m.turns[50].append(answer: " word\(i)"); m.scrollTick += 1; p.contentView?.layoutSubtreeIfNeeded(); nextTurn("the piece") }
    check("rows: 30 pieces of an answer draw its row 30 times and no other row once", t.drawn - drawnBefore == 30, "\(t.drawn - drawnBefore)")
    check("rows: …and nothing around the text is told of them", told == toldBefore, "\(told - toldBefore)")
    check("rows: …the text grew and the view followed", sc.maxOffset() > shownBefore && sc.isAtBottom && sc.following)
    for i in 0..<30 { m.turns[50].append(answer: "\n\nParagraph \(i) of the answer."); m.scrollTick += 1; p.contentView?.layoutSubtreeIfNeeded(); nextTurn("the piece") }
    settle()
    let id = m.turns[50].id
    let row0 = t.host(.turn(id, 0)), row1 = t.host(.turn(id, 1))
    check("rows: an answer past 12 blocks goes on in a next row, with the row of its keys under it", row0 != nil && row1 != nil && t.host(.turn(id, 2)) != nil && t.host(.turn(id, 3)) == nil && t.host(.foot(id)) != nil)
    let drawn1 = row1?.places.parts[.answer]
    m.turns[50].append(answer: " More."); m.scrollTick += 1; settle()
    check("rows: …a finished row stays as it is", t.host(.turn(id, 1)) === row1 && row1?.places.parts[.answer] == drawn1)
    let one = NSHostingView(rootView: QCTurnView(turn: m.shown.turns[50], first: false, last: true, parts: m.parts).frame(width: t.column.upperBound - t.column.lowerBound).environment(\.colorScheme, .dark))
    let cutTall = (sc.maxOffset() + sv.contentView.bounds.height) - 13 - (sc.top(ofQuestion: id) ?? 0) + 4
    check("rows: in rows a turn is as tall as in one piece", abs(one.fittingSize.height - cutTall) < 1.5, "\(one.fittingSize.height) \(cutTall)")
    m.turns[50].phase = .done; m.turns[50].seconds = 3; m.scrollTick += 1; settle()
    check("rows: the answer done, the window is told, and its rows are the same ones", told > toldBefore && t.host(.turn(id, 0)) === row0 && t.host(.turn(id, 1)) === row1 && sc.bottom(ofFooter: id) != nil)
    check("rows: a long answer's place is one stretch over all of its rows", t.places.last.map { $0.answer!.height > row0!.tall && $0.footer!.top > $0.answer!.end } == true)
    // the light behind an answer in several rows: the row of its keys draws its end, and takes it away again with the others
    func lit(_ id: QCRowID) -> Bool? { if case .turn(let r)? = t.host(id)?.content { return r.answerFlashing } else { return nil } }
    if case .turn(let foot)? = t.host(.foot(id))?.content {
        var on = foot; on.answerFlashing.toggle()
        check("rows: an answer lit, or not any more, is a new look for the row of its keys", foot.piece == .foot && on.change(from: foot) == .look && foot.change(from: on) == .look && foot.change(from: foot) == .none)
        sc.jumpToLatest(); settle()
        sc.lightAnswer(id); settle()
        check("rows: a long answer is lit in all of its rows, the one of its keys too", lit(.turn(id, 0)) == true && lit(.turn(id, 2)) == true && lit(.foot(id)) == true)
        spinFor("the light to go") { sc.flashAnswer == nil }
        settle()
        check("rows: …and in none of them afterwards", lit(.turn(id, 0)) == false && lit(.turn(id, 2)) == false && lit(.foot(id)) == false)
    } else { check("rows: the row of the long answer's keys is there", false) }
    // the window drawn again for something else has the words that came meanwhile
    m.turns[50].phase = .streaming; settle()
    m.turns[50].append(answer: " Latest words."); m.imageNote = "A note"; settle()
    check("rows: drawn again for a note, the text has the newest words", t.lastWords.hasSuffix(" Latest words."), String(t.lastWords.suffix(30)))
    m.imageNote = nil; m.turns[50].phase = .done
    watch.cancel()

    // an answer with an html page, asked again: without its page the row is one like any other, in a cell, with room to grow
    var paged = QuickChatTurn(question: "A page?", answer: "Here:\n```html\n<p style=\"margin:0;padding:8px\">Sample page</p>\n```", model: "Haiku 5.5")
    paged.phase = .done; paged.seconds = 1
    m.turns.append(paged); m.scrollTick += 1; m.followTick += 1; settle()
    let pagedRow = t.host(.turn(paged.id, 0))
    check("rows: (set-up) a row with a page lies in the table itself, as tall as it is", pagedRow?.stays == .page && pagedRow?.superview === sv.documentView && pagedRow.map { abs($0.frame.height - $0.tall) < 0.6 } == true)
    m.turns[51].answer = ""; m.turns[51].phase = .waiting; m.turns[51].seconds = nil; m.scrollTick += 1; m.followTick += 1; settle()
    check("rows: asked again, its page gone, it is the same row in a cell, with room to grow", pagedRow != nil && t.host(.turn(paged.id, 0)) === pagedRow && pagedRow?.stays == nil
          && pagedRow?.superview is QCRowCell && pagedRow?.window === p && (pagedRow?.frame.height ?? 0) >= 1024, "\(String(describing: pagedRow?.stays)) \(String(describing: pagedRow?.superview)) \(String(describing: pagedRow?.frame))")
    m.turns[51].phase = .streaming; m.turns[51].append(answer: "First"); m.scrollTick += 1; settle()
    let drawnAgain = t.drawn
    for i in 0..<10 { m.turns[51].append(answer: " word\(i)"); m.scrollTick += 1; p.contentView?.layoutSubtreeIfNeeded(); nextTurn("the piece") }
    check("rows: …the new answer's pieces draw it once each, and the view follows", t.drawn - drawnAgain == 10 && sc.isAtBottom && pagedRow?.superview is QCRowCell, "\(t.drawn - drawnAgain)")
    m.turns[51].append(answer: "\n```html\n<p style=\"margin:0;padding:8px\">Another page</p>\n```"); m.turns[51].phase = .done; m.scrollTick += 1; settle()
    check("rows: …and a page in the new answer keeps it in the window again", t.host(.turn(paged.id, 0))?.stays == .page)

    // the chat gets shorter at its end while a row far above stayed in the window for a selection the keyboard has left since
    func pin(_ id: UUID) -> (host: QCRowHost, cleanup: () -> Void)? {
        sc.goToStart(ofAnswer: id); settle()
        guard let h = t.host(.turn(id, 0)), let target = selectionTarget(in: h) else { return nil }
        let text = target.view
        p.makeFirstResponder(text)
        sc.jumpToLatest(); settle()
        let stayed = p.firstResponder === text && h.stays == .selection
        p.focusField()
        guard stayed && h.stays == .selection && sc.isAtBottom else { target.cleanup(); return nil }
        return (h, target.cleanup)
    }
    if let pinned = pin(ids[10]) {
        let h = pinned.host
        defer { pinned.cleanup() }
        m.turns = Array(m.turns.prefix(30)); m.scrollTick += 1; settle()
        check("rows: the chat shorter under a row that stayed for a selection: no row is asked for anew in the middle of the change", h.stays == nil && (sv.documentView as? QCTranscriptTable)?.reloadsInside == 0,
              "\(String(describing: h.stays)) \(String(describing: (sv.documentView as? QCTranscriptTable)?.reloadsInside))")
        spinUntil(5) { h.window == nil }          // (AppKit lets go of the row's cell in its own time)
        check("rows: …and that row is let go like any other", h.stays == nil && h.window == nil && t.rowCount == 32 && t.places.map(\.id) == Array(ids.prefix(30)),
              "\(String(describing: h.stays)) \(t.rowCount) rows, \(t.held.count) held, in \(String(describing: h.superview))")
        check("rows: …the view is at the new end, with its rows in it", abs(sc.offset() - sc.maxOffset()) < 1 && t.held.contains(.turn(ids[29], 0)), "\(sc.offset()) \(sc.maxOffset())")
        sc.goToStart(ofAnswer: ids[10]); settle()
        check("rows: …and the row comes back into its cell", h.window === p && h.superview is QCRowCell && t.host(.turn(ids[10], 0)) === h)
    } else { check("rows: (set-up) a row stays for a selection, and until the view moves", false) }
    if let pinned = pin(ids[20]) {
        let h = pinned.host
        defer { pinned.cleanup() }
        m.turns = Array(m.turns.prefix(12)); m.scrollTick += 1; settle()
        check("rows: shorter than that row, it goes with its turn", h.window == nil && (sv.documentView as? QCTranscriptTable)?.reloadsInside == 0 && t.host(.turn(ids[20], 0)) == nil && t.rowCount == 14 && t.held.contains(.turn(ids[11], 0)), "\(t.rowCount)")
    } else { check("rows: (set-up) another row stays for a selection", false) }
}
