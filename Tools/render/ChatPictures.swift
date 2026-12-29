// The quick chat's pictures (`cl_quick_render --render-quick-chat OUT.png STATE`, main.swift lists the states): the real views
// with sample data, drawn to a PNG. Part of cl_quick_render only (scripts/build-render.sh), never of the app.

import AddressPrivacy
import AppKit
import ClaudeAuth
import MenuRows
import PDFKit
import ProfileCore
import SwiftUI
import cl_speech
import cl_ui
import quick_ui

/// A picture's busy backdrop: lines of dark text on a light page, as a browser window behind the panel would be.
private struct QCBusyBackdrop: View {
    var body: some View {
        let words = "that the site loaded fine on the second try, and the left column showed every result as expected. "
        VStack(alignment: .leading, spacing: 3) {
            ForEach(0..<60, id: \.self) { i in
                Text(String(repeating: words, count: 3)).font(.system(size: i % 7 == 0 ? 15 : 12, weight: i % 7 == 0 ? .bold : .regular))
                    .foregroundColor(i % 5 == 0 ? Color(red: 0.1, green: 0.3, blue: 0.8) : .black).lineLimit(1).fixedSize()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
        .background(Color(white: 0.97))
    }
}

enum QuickChatRender {
    @MainActor static func write(to path: String, state: String) {
        // "<state>-black", "<state>-silver": the chat in that face; "-contrast" after it: as with Increase contrast on (the
        // menus are the system's, and have no face)
        var state = state
        func took(_ suffix: String) -> Bool {
            guard state.hasSuffix(suffix) else { return false }
            state = String(state.dropLast(suffix.count))
            return true
        }
        let contrast = took("-contrast")
        let face: Face = took("-silver") ? .silver : took("-black") ? .black : .std
        let palette = QCPalette.of(face, highContrast: contrast)
        // the profile menu can't be drawn to a picture: menu-one and menu-several write what it holds, as text
        if state.hasPrefix("menu") {
            var main = QuickChatLevel(); main.week = 67; main.weekResets = Date().addingTimeInterval(4 * 86400)
            var work = QuickChatLevel(); work.week = 12
            var spare = QuickChatLevel(); spare.week = 100; spare.weekResets = Date().addingTimeInterval(2 * 86400)
            var list: [(Profile, QuickChatLevel?)] = [(Profile(id: "main", name: "Main", folder: "~/.claude-sample"), main)]
            if state == "menu-several" {
                list += [(Profile(id: "work", name: "Work", folder: "~/.claude-work"), work),
                         (Profile(id: "spare", name: "Spare", folder: "~/.claude-spare"), spare),
                         (Profile(id: "lab", name: "Lab", folder: "~/.claude-lab"), nil)]
            }
            let menu = QCMenu.profiles(list, on: "main", address: { $0.id == "main" ? "ultra-1@example.com" : nil }, pick: { _ in }, add: {})
            let lines = menu.items.map { i -> String in
                if i.isSeparatorItem { return "———" }
                var sub = ""
                if #available(macOS 15, *) { sub = i.subtitle.map { "  /  " + $0 } ?? "" }
                let title = i.attributedTitle?.string ?? i.title
                return (i.state == .on ? "✓ " : "  ") + (i.image != nil ? "● " : "") + title + sub + (i.isEnabled ? "" : "  (heading)")
            }
            try? (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
            return
        }
        // the profile menu as drawn by its rows (the menu's own window can't be drawn to a picture: its frame, heading,
        // line and Add a profile… are drawn here like it): profilemenu (at rest, the addresses blurred),
        // profilemenu-address (a click on Main's address: readable, the copy glyph beside it), profilemenu-copied
        // (just after a click on the copy glyph), profilemenu-highlight (Main highlighted, the pointer elsewhere on it)
        if state.hasPrefix("profilemenu") {
            var main = QuickChatLevel(); main.week = 35; main.weekResets = Date().addingTimeInterval(3 * 86400)
            var work = QuickChatLevel(); work.week = 12; work.weekResets = Date().addingTimeInterval(5 * 86400)
            let list: [(Profile, QuickChatLevel?)] = [(Profile(id: "main", name: "Main", folder: "~/.claude-sample"), main),
                                                     (Profile(id: "work", name: "Work", folder: "~/.claude-work"), work)]
            let mails = ["main": "ultra-1@example.com", "work": "kim.sample@example.org"]
            // profilemenu-accounts: with each profile's standby accounts and Add an account… (Main two standby accounts, Work
            // none); -lit: the first standby row highlighted (the address still blurred, Switch…); -clicked: the same after a click on
            // its address (readable); -waiting: a switch waited for on Main
            // (its rows dimmed) and the waiting note hidden (the row that brings it back)
            let accounts = state.contains("accounts")
            let standbyOf: [String: [KnownAccount]] = ["main": [KnownAccount(uuid: "u2", email: "alex.studio@example.com"),
                                                               KnownAccount(uuid: "u3", email: "alex.old@example.org")]]
            let menu = QCMenu.profiles(list, on: "main", address: { mails[$0.id] }, settings: (name: "Main", open: {}),
                                       standby: { standbyOf[$0.id] ?? [] }, switching: { _ in state.contains("waiting") },
                                       switchTo: accounts ? { _, _ in } : nil, addAccount: accounts ? { _ in } : nil,
                                       showWaiting: state.contains("waiting") ? {} : nil, pick: { _ in }, add: {})
            final class Flipped: NSView { override var isFlipped: Bool { true } }
            // fresh rows like the menu's (a view an item holds stays the item's)
            let rows = menu.items.compactMap { $0.view as? QCProfileMenuRow }
                .map { QCProfileMenuRow(title: $0.title, detail: $0.detail, dot: $0.dot, on: $0.on, address: $0.address, pick: {}) }
            var nextRow = rows.makeIterator()
            let w = max(220, menu.items.compactMap(\.view).map(\.frame.width).max() ?? 0)
            let page = Flipped(frame: NSRect(x: 0, y: 0, width: w + 40, height: 400))
            page.appearance = NSAppearance(named: .darkAqua)
            page.wantsLayer = true
            page.layer?.backgroundColor = NSColor(white: 0.1, alpha: 1).cgColor
            let box = Flipped(frame: NSRect(x: 20, y: 20, width: w, height: 0))
            box.autoresizesSubviews = false; page.autoresizesSubviews = false      // sized after its rows are placed
            box.wantsLayer = true
            box.layer?.backgroundColor = NSColor(srgbRed: 0.2, green: 0.2, blue: 0.19, alpha: 1).cgColor
            box.layer?.cornerRadius = 8
            box.layer?.borderWidth = 0.5
            box.layer?.borderColor = NSColor(white: 1, alpha: 0.15).cgColor
            page.addSubview(box)
            var y: CGFloat = 5
            func words(_ s: String, _ font: NSFont, _ color: NSColor, x: CGFloat, attributed: NSAttributedString? = nil) {
                let l = NSTextField(labelWithString: s); l.font = font; l.textColor = color
                if let attributed { l.attributedStringValue = attributed }
                l.sizeToFit()
                l.frame.origin = NSPoint(x: x, y: y + (22 - l.frame.height) / 2); box.addSubview(l); y += 22
            }
            var standbyRows: [MenuAccountRowView] = []
            for it in menu.items {
                if it.view is QCProfileMenuRow, let r = nextRow.next() {
                    r.frame = NSRect(x: 0, y: y, width: w, height: QCProfileMenuRow.height); box.addSubview(r); y += QCProfileMenuRow.height
                } else if let s = it.view as? MenuAccountRowView {
                    // a standby row or Add an account…, fresh like the profile rows (a view an item holds is kept in place by the item)
                    let c = MenuAccountRowView(row: s.row, columns: s.columns, addressFont: s.addressFont, revealTrigger: s.revealTrigger, pick: {})
                    c.frame = NSRect(x: 0, y: y, width: w, height: c.height); box.addSubview(c); y += c.height
                    if !s.row.isAdd { standbyRows.append(c) }
                } else if it.isSeparatorItem {
                    let line = NSBox(frame: NSRect(x: 14, y: y + 5, width: w - 28, height: 1)); line.boxType = .separator; box.addSubview(line); y += 11
                } else if !it.isEnabled || it.title == "Profile" {
                    words(it.title, .systemFont(ofSize: 11, weight: .semibold), .secondaryLabelColor, x: 14)
                } else {
                    words(it.title, NSFont.menuFont(ofSize: 0), .labelColor, x: QCProfileMenuRow.textX, attributed: it.attributedTitle)
                }
            }
            if state.contains("lit") || state.contains("clicked") { standbyRows.first?.standInMenuLit(true) }
            if state.contains("clicked"), let s = standbyRows.first { s.click(at: NSPoint(x: s.addressRect.midX, y: s.addressRect.midY)) }
            box.frame.size.height = y + 5
            page.frame.size.height = y + 50
            if let r = rows.first {
                // (a click on the address shows it; the pointer on it shows nothing)
                if state.contains("address") { r.press(at: NSPoint(x: r.addressRect.midX, y: r.addressRect.midY)) }
                if state.contains("copied") { r.hover(at: NSPoint(x: r.copyRect.midX, y: r.copyRect.midY)); r.showCopiedForPicture() }
                if state.contains("highlight") { r.highlighted = true; r.hover(at: NSPoint(x: QCProfileMenuRow.textX + 4, y: 20)) }
            }
            page.layoutSubtreeIfNeeded()
            if let rep = page.bitmapImageRepForCachingDisplay(in: page.bounds) {
                page.cacheDisplay(in: page.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            return
        }
        // the keys list alone, on each of its pages: keys-model (the first page, as it first opens), keys-move, keys-write
        if state.hasPrefix("keys-") {
            QCKeys.shared.page = state == "keys-move" ? .move : state == "keys-write" ? .write : .modelWindow
            let v = QCKeysView(opener: "⌃⇧Space", keys: .shared).fixedSize().qcFace(face, highContrast: contrast).padding(20).background(Color(white: 0.1))
                .environment(\.qcRendering, true)          // a picture has no pointer (and draws no AppKit marker)
            let r = ImageRenderer(content: v)
            r.scale = 3
            if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            return
        }
        // the bar's usage indicator alone on the bar's fill, twice the size of the other pictures: indicator-5h (the
        // 5-hour window higher), indicator-wk (the week higher), indicator-no5h (no 5-hour number yet), indicator-full
        if state.hasPrefix("indicator-") {
            var l = QuickChatLevel(); l.week = 21; l.weekResets = Date().addingTimeInterval(3 * 86400)
            switch state {
            case "indicator-5h": l.fiveHour = 78; l.fiveHourResets = Date().addingTimeInterval(7200)
            case "indicator-wk": l.fiveHour = 30; l.fiveHourResets = Date().addingTimeInterval(7200); l.week = 85
            case "indicator-full": l.fiveHour = 100; l.fiveHourResets = Date().addingTimeInterval(7200); l.week = 64
            default: break
            }
            let v = QCUsageView(display: { l.current() }, card: .shared, targets: .shared).padding(.horizontal, 12).padding(.vertical, 4).background(palette.surface)
                .environment(\.qcRendering, true).qcFace(face, highContrast: contrast)
            let r = ImageRenderer(content: v)
            r.scale = 4
            if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            return
        }
        let m = QuickChatModel()
        var target = QuickChatTarget(Profile(id: "main", name: "Main", folder: "~/.claude-sample"))
        target.email = "ultra-1@example.com"
        m.target = target
        m.knownModels[.haiku] = "Haiku 5.5"
        // Claude Code's list as an account with all four families gives it: each by name alone, the version in its
        // description (models3: no Fable; models2: Haiku and Sonnet)
        let efforts = ["low", "medium", "high", "xhigh", "max"]
        var list: [QuickChatModelEntry] = [
            .init(value: "haiku", displayName: "Haiku", description: "Haiku 5.5 · Fastest for quick answers", efforts: ["low", "medium", "high"]),
            .init(value: "sonnet", displayName: "Sonnet", description: "Sonnet 5.5 · Efficient for routine tasks", efforts: Array(efforts.prefix(4))),
            .init(value: "opus", displayName: "Opus", description: "Opus 5.5 · Best for everyday, complex tasks", efforts: efforts),
            .init(value: "claude-fable-5-1[1m]", displayName: "Fable", description: "Fable 5.1 · Most capable", efforts: efforts),
        ]
        if state.hasPrefix("models3") { list.removeLast() }
        if state.hasPrefix("models2") { list.removeLast(2) }
        ModelCatalog.shared.set(list, profile: target.profileID, account: AccountBook.processAccount(target.account))
        var level = QuickChatLevel()
        level.week = 62; level.weekResets = Date().addingTimeInterval(3 * 86400)
        m.level = level
        let q1 = "How do I find which process is using port 3000 on macOS?"
        let a1 = "Use `lsof`:\n```zsh\nlsof -nP -iTCP:3000 -sTCP:LISTEN\n```\nThe **PID** column is the process. Stop it with `kill <PID>`.\n- `-nP` keeps addresses and ports as numbers, which is faster.\n- `-sTCP:LISTEN` shows only the server, not its clients."
        var t1 = QuickChatTurn(question: q1, answer: a1, model: "Haiku 5.5"); t1.phase = .done; t1.seconds = 2.4
        switch state {
        case "typing": m.field = q1
        // attached images: two thumbnails over the field (images, images-note: with a line about what was left out),
        // one alone with no text (images-one), and a sent message with its images in the chat (images-chat, images-chat-alone)
        case "images", "images-note", "images-one", "images-chat", "images-chat-alone":
            func sample(_ r: Double, _ g: Double, _ b: Double, _ w: Int, _ h: Int) -> QCImage? {
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                      let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
                NSGradient(colors: [NSColor(deviceRed: r, green: g, blue: b, alpha: 1), NSColor(deviceRed: b, green: r, blue: g, alpha: 1)])?
                    .draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: 35)
                NSColor.white.withAlphaComponent(0.85).setFill()
                NSBezierPath(roundedRect: NSRect(x: w / 8, y: h / 2, width: w * 3 / 4, height: h / 6), xRadius: 6, yRadius: 6).fill()
                NSGraphicsContext.restoreGraphicsState()
                guard let png = rep.representation(using: .png, properties: [:]), case .success(let img) = QCImages.prepare(png) else { return nil }
                return img
            }
            let shots = [sample(0.85, 0.45, 0.30, 1600, 1000), sample(0.25, 0.55, 0.85, 900, 900)].compactMap { $0 }
            switch state {
            case "images": m.images = shots; m.field = "What is different between these two?"
            case "images-note": m.images = shots; m.imageNote = QCAttach.note(unsupported: [".docx"])
            case "images-one": m.images = Array(shots.prefix(1))
            case "images-chat":
                var t = QuickChatTurn(question: "What is different between these two?", images: shots, answer: "The second one is cooler: its blues replace the first one's oranges. The layout is the same.", model: "Haiku 5.5")
                t.phase = .done; t.seconds = 2.1; m.turns = [t]; m.images = Array(shots.prefix(1))
            default:
                var t = QuickChatTurn(question: "", images: shots, answer: "Two gradients, one warm and one cool, each with a white label bar.", model: "Haiku 5.5")
                t.phase = .done; t.seconds = 1.8; m.turns = [t]
            }
        // attached files (sample data): a PDF, a CSV and a text file as chips over the field (files; files-note: with a line
        // about what was refused; files-mixed: pictures among them; files-long: names that don't fit; files-five: the
        // most a message takes), and a sent message with them in the chat (files-chat, files-only-chat)
        case "files", "files-note", "files-mixed", "files-long", "files-five", "files-chat", "files-only-chat":
            func pdf(_ pages: Int, _ name: String) -> QCFile? {
                let doc = PDFDocument()
                for i in 0..<pages {
                    let img = NSImage(size: NSSize(width: 200, height: 260), flipped: false) { r in
                        NSColor.white.setFill(); r.fill()
                        NSString(string: "Sample invoice \(42 + i)").draw(at: NSPoint(x: 20, y: 120), withAttributes: [.font: NSFont.systemFont(ofSize: 18)])
                        return true
                    }
                    if let page = PDFPage(image: img) { doc.insert(page, at: i) }
                }
                guard let data = doc.dataRepresentation(), case .success(let f) = QCFiles.pdf(data, name: name) else { return nil }
                return f
            }
            func text(_ s: String, _ name: String) -> QCFile? {
                guard case .success(let f) = QCFiles.text(Data(s.utf8), name: name) else { return nil }
                return f
            }
            let invoice = pdf(12, "Sample invoice 42.pdf"), sheet = text("a,b\n1,2\n3,4\n", "sample.csv")
            let notes = text(String(repeating: "A line of sample notes.\n", count: 120), "notes.md")
            let chips = [invoice, sheet, notes].compactMap { $0 }
            for (i, c) in chips.enumerated() { c.order = i }
            switch state {
            case "files": m.files = Array(chips.prefix(2)); m.field = "What is in these two files?"
            case "files-note":
                m.files = Array(chips.prefix(1))
                m.imageNote = QCAttach.note(unsupported: [".docx", ".zip"], refusals: [.tooLong("Annual report 2025 final.pdf", pages: 140, limit: 100)], files: true)
            case "files-mixed":
                func shot() -> QCImage? {
                    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600, pixelsHigh: 400, bitsPerSample: 8, samplesPerPixel: 4,
                                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                          let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
                    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
                    NSGradient(colors: [NSColor(deviceRed: 0.85, green: 0.45, blue: 0.3, alpha: 1), NSColor(deviceRed: 0.3, green: 0.85, blue: 0.45, alpha: 1)])?
                        .draw(in: NSRect(x: 0, y: 0, width: 600, height: 400), angle: 35)
                    NSGraphicsContext.restoreGraphicsState()
                    guard let png = rep.representation(using: .png, properties: [:]), case .success(let img) = QCImages.prepare(png) else { return nil }
                    return img
                }
                // the invoice first, then the picture, then the sheet: the row follows the order they came in
                let picture = shot()
                picture?.order = 1
                chips[0].order = 0; chips[1].order = 2
                m.images = [picture].compactMap { $0 }; m.files = Array(chips.prefix(2)); m.field = "Compare the picture with the invoice."
            case "files-long":
                let long = text("sample\n", "A very long file name for a quarterly report that goes on and on.txt")
                let long2 = pdf(3, "Quarterly-financial-statements-2025-final-reviewed.pdf")
                m.files = [long, long2, sheet].compactMap { $0 }
                for (i, f) in m.files.enumerated() { f.order = i }
            case "files-five":
                let more = (1...5).compactMap { text("x\n", "file-\($0)-with-a-longer-name.txt") }
                m.files = more
                for (i, f) in m.files.enumerated() { f.order = i }
            case "files-chat":
                var t = QuickChatTurn(question: "What is in these two files? One line each.", files: Array(chips.prefix(2)),
                                      answer: "- **Sample invoice 42.pdf:** a 12-page sample invoice.\n- **sample.csv:** a table with columns a and b and two rows of numbers.", model: "Haiku 5.5")
                t.phase = .done; t.seconds = 2.6; m.turns = [t]; m.files = Array(chips.suffix(1))
            default:
                var t = QuickChatTurn(question: "", files: Array(chips.prefix(2)), answer: "A sample invoice (12 pages) and a small table with two columns.", model: "Haiku 5.5")
                t.phase = .done; t.seconds = 2.0; m.turns = [t]
            }
        // the bar's usage indicator: the 5-hour window higher, the week higher, the 5-hour window full
        case "usage-5h": level.fiveHour = 78; level.fiveHourResets = Date().addingTimeInterval(2 * 3600); level.week = 20; m.level = level
        case "usage-wk": level.fiveHour = 30; level.fiveHourResets = Date().addingTimeInterval(2 * 3600); level.week = 85; m.level = level
        case "usage-full": level.fiveHour = 100; level.fiveHourResets = Date().addingTimeInterval(2 * 3600); level.week = 64; m.level = level
        case "usage-no5h": level.week = 21; m.level = level           // no 5-hour number yet: its track an outline
        // the mic button: dictating (mic.fill in clay), dictation-starting (a paler still mic, until macOS says it listens),
        // dictation-off (macOS has Dictation off: the one line)
        case "dictating": m.dictation = .on; m.field = "How do I find which process"
        case "dictation-starting": m.dictation = .starting; m.field = "How do I find which process"
        case "dictation-off": m.dictationNote = QCDictation.offWords
        case "notinstalled": m.field = q1; m.barProblem = .notInstalled
        // the camera key without Screen Recording permission: in the bar, and over the field of a chat window
        case "noscreenaccess": m.screenAccessNote = true
        case "noscreenaccess-chat": m.turns = [t1]; m.screenAccessNote = true
        case "noscreenaccess-profile": m.barProblem = .noProfile; m.screenAccessNote = true          // beside another notice
        case "noscreenaccess-stillrefused": m.screenAccessNote = true; m.screenAccessLine = .stillRefused  // after Verify found it refused
        case "noscreenaccess-onreopen": m.screenAccessNote = true; m.screenAccessLine = .onButReopen      // a capture worked, preflight says no
        case "noscreenaccess-reopenchat": m.turns = [t1]; m.screenAccessNote = true; m.screenAccessLine = .stillRefused  // Reopen would close this chat
        case "noscreenaccess-reopenfailed": m.screenAccessNote = true; m.screenAccessLine = .reopenFailed
        case "noscreenaccess-checking": m.screenAccessNote = true; m.verifyingScreenAccess = true
        case "noscreenaccess-reopening": m.screenAccessNote = true; m.screenAccessLine = .stillRefused; m.reopening = true
        case "noscreenaccess-on": m.say(QCScreenshot.onWords)                                        // after Verify found it on
        case "streaming": var t = t1; t.answer = String(a1.prefix(90)); t.phase = .streaming; m.turns = [t]
        case "reading": var t = t1; t.answer = "I'll open the page."; t.phase = .streaming; t.activity = "Reading example.com…"; m.turns = [t]
        case "searching": var t = t1; t.answer = ""; t.phase = .waiting; t.activity = "Searching the web for “swift concurrency actors”…"; m.turns = [t]
        case "answer": m.turns = [t1]
        // an html block's page in place (page), a tall one scrolled inside its block (page-tall), a ```html code block
        // (page-code), and a page that went out of view and came back, drawn by its still picture (page-still)
        case "page", "page-tall", "page-code", "page-still": m.turns = QCInlinePageSamples.turns(state)
        case _ where state.hasPrefix("table"): m.turns = [QCTableRender.turn(state)]       // SamplePictures.swift
        case "code", "code-more", "code-diff": m.turns = [QCCodeRender.turn(state)]
        case "copied": m.turns = [t1]; m.copied = t1.id          // after ⌘⇧C or a click on Copy: the tick and "Copied"
        case "failed": var t = t1; t.answer = String(a1.prefix(60)); t.phase = .failed
            t.problem = .stopped(detail: "claude exited with code 1: API Error: Connection error."); m.turns = [t]
        case "notsigned": var t = QuickChatTurn(question: q1); t.phase = .failed; t.problem = .notSignedIn(profile: "Main", id: "main"); m.turns = [t]
        case "thinking", "short", "haiku", "tint-fable", "tint-extra", "tint-max", "tint-fablemax", "models3", "models2", "keys",
             "keys-model", "keys-move", "keys-write",
             "nav-rest", "nav-lit", "nav-open", "nav-new", "nav-new-open", "answer-start",
             _ where state.hasPrefix("hover-"):
            var t2 = QuickChatTurn(question: "And only the PID, for a script?",
                                   answer: "Add `-t`, which prints bare PIDs:\n```zsh\nkill $(lsof -t -iTCP:3000 -sTCP:LISTEN)\n```",
                                   thinking: "They want only the PIDs.", model: "Sonnet 5.5", thinkingTitle: "High")
            t2.phase = .done; t2.seconds = 7.8; t2.thinkingSeconds = 5
            m.choice = .sonnet; m.knownModels[.sonnet] = "Sonnet 5.5"; m.thinking = .high; m.turns = [t1, t2]
            // the model and thinking controls: which family and level each picture shows (hover-…: the pointer on a bar)
            switch state {
            case "haiku": m.choice = .haiku; m.thinking = .medium       // Haiku takes Low to High: Extra and Max are faint
            case "tint-fable": m.choice = .fable; m.thinking = .high
            case "tint-extra", "models3": m.choice = .opus; m.thinking = .xhigh
            case "tint-max": m.choice = .opus; m.thinking = .max
            case "tint-fablemax": m.choice = .fable; m.thinking = .max
            case "models2": m.choice = .sonnet; m.thinking = .medium
            case _ where state.hasPrefix("hover-"): m.choice = .opus; m.thinking = .high
            // the edge handles, with the view scrolled up inside the second answer (nav-rest: both handles at rest; nav-lit: the
            // pointer on each; nav-open: both stacks open; nav-new: text arrived below, the right handle in the accent;
            // nav-new-open: and its stack open) and an answer's footer with ⤒ (answer-start)
            case "nav-rest", "nav-lit", "nav-open", "nav-new", "nav-new-open":
                let fresh = state.hasPrefix("nav-new")
                // a long second answer, its footer below the picture's bottom edge (qcFooterBelow): the view is inside it
                m.turns[1].answer += "\n\nA few more notes:\n- `-t` prints nothing else, so `kill` gets a clean list.\n- Without `-t` the first line is a header.\n- Add `-a` to `lsof` to AND the filters together.\n- Use `sudo` when the process belongs to another user."
                m.scroll.showForPicture(atBottom: false, newBelow: fresh, canPrevious: true, canNext: true, answersAbove: [t2.id], pair: t2.id)
                m.scroll.left.showForPicture(lit: state == "nav-lit", expanded: state == "nav-open")
                m.scroll.right.showForPicture(lit: state == "nav-lit", expanded: state == "nav-open" || state == "nav-new-open")
            case "answer-start":
                m.scroll.showForPicture(atBottom: true, newBelow: false, answersAbove: [t2.id])
            default: break
            }
        case "full":
            m.field = q1
            level.week = 100; level.weekResets = Date().addingTimeInterval(26 * 3600); m.level = level
            m.offer = QuickChatOffer(profileID: "work", name: "Work", used: 18)
        case "full-5h":
            // the 5-hour window full, the week with room (53%): the notice names the 5-hour limit, as the header does
            level.week = 53; level.weekResets = Date().addingTimeInterval(3 * 86400)
            level.fiveHour = 100; level.fiveHourResets = Date().addingTimeInterval(2 * 3600); m.level = level
            var t = QuickChatTurn(question: "hi"); t.phase = .failed; t.problem = .limitFull; m.turns = [t]
            m.offer = QuickChatOffer(profileID: "work", name: "Work", used: 18)
        case "ended-reopen":
            // the operator's stale chat (a refused "hi", the idle end) and then the shortcut: what the open shows
            level.fiveHour = 100; level.fiveHourResets = Date().addingTimeInterval(2 * 3600); m.level = level
            var t = QuickChatTurn(question: "hi"); t.phase = .failed; t.problem = .limitFull; m.turns = [t]; m.ended = .idle
            m.leaveEnded()
            level.fiveHour = 20; m.level = level          // the open asked for the limits anew: room again
        case "full-wk":
            level.week = 100; level.weekResets = Date().addingTimeInterval(3 * 86400)
            level.fiveHour = 12; level.fiveHourResets = Date().addingTimeInterval(2 * 3600); m.level = level
            var t = QuickChatTurn(question: "hi"); t.phase = .failed; t.problem = .limitFull; m.turns = [t]
        case "switch", "switching", "switching-hidden", "switching-stale", "wrong", "wrong-also", "timedout", "declined", "unverified":
            // a full week, with the profile's standby account offered besides Ask on …
            m.field = q1
            level.week = 100; level.weekResets = Date().addingTimeInterval(26 * 3600); m.level = level
            m.offer = QuickChatOffer(profileID: "work", name: "Work", used: 18)
            m.switchOffer = QuickChatSwitchOffer(key: AccountKey(account: "u2"), email: "ultra-2@example.com")
            let goal = SwitchGoal(profileID: "main", profileName: "Main", folder: "~/.claude", wantedKey: AccountKey(account: "u2"),
                                  wantedEmail: "ultra-2@example.com", fromKey: AccountKey(account: "u1"), fromEmail: "ultra-1@example.com", origin: .chat)
            func ended(_ r: SwitchEndReason) -> QuickChatSwitchNotice { .ended(SwitchEnded(goal: goal, reason: r)) }
            if state == "switching" { m.switchNotice = .waiting(wanted: "ultra-2@example.com") }
            // the note hidden by its ×: the picker's lamp is the waiting one, the sign-in goes on
            if state == "switching-hidden" { m.switchNotice = .waiting(wanted: "ultra-2@example.com"); m.hideSwitchNote() }
            // the last switch's line ("Main is on … now.") was still there when a new one began: it goes at once
            if state == "switching-stale" {
                m.accountNote = .isOn("Main", address: "ultra-1@example.com")
                m.update(target: m.target, level: m.level, offer: m.offer, switchOffer: m.switchOffer,
                         notice: .waiting(wanted: "ultra-2@example.com"))
            }
            if state == "wrong" { m.switchNotice = ended(.wrongAccount(signedIn: "ultra-3@example.com", alsoOn: nil)) }
            if state == "wrong-also" { m.switchNotice = ended(.wrongAccount(signedIn: "ultra-3@example.com", alsoOn: "Work")) }
            if state == "timedout" { m.switchNotice = ended(.timedOut) }
            if state == "declined" { m.switchNotice = ended(.declined) }
            if state == "unverified" { m.switchNotice = ended(.unverified) }
        case "switched":
            // after a switch: a new chat on the same profile, the typed question sent, one line on where it is
            var t = QuickChatTurn(question: q1); t.phase = .waiting
            target.email = "ultra-2@example.com"; m.target = target
            m.level = nil
            m.accountNote = .isOn("Main", address: "ultra-2@example.com")
            m.turns = [t]
        case "ended-idle": m.turns = [t1]; m.ended = .idle
        case "ended-disabled": m.turns = [t1]; m.ended = .disabled(profile: "Main", next: "Work")          // its profile was disabled in Settings
        case "disabled-all", "disabled-all-chat":
            ProfileStore.shared.save([Profile(id: "main", name: "Main", folder: "~/.claude", enabled: false)]); m.target = nil; m.level = nil
            if state == "disabled-all-chat" { m.turns = [t1]; m.ended = .disabled(profile: "Main", next: nil) }
        case "ended-stopped": var t = t1; t.answer = String(a1.prefix(60)); t.phase = .stopped; m.turns = [t]; m.ended = .stopped
        case "ended-failed": var t = t1; t.answer = String(a1.prefix(60)); t.phase = .failed
            t.problem = .stopped(detail: "claude exited with code 1: API Error: Connection error."); m.turns = [t]; m.ended = .failed
        case "ended-closed": m.turns = [t1]; m.ended = .closed
        case "level95": level.week = 96; m.level = level; m.turns = [t1]
        default: break
        }
        // the chat's top line alone, at a width (QC_RENDER_WIDTH, 520): header, header-nosession (no 5-hour number
        // reported), header-full, each also with -hover-meter (the pointer on the meters: their card), -hover-new,
        // -hover-close (the pointer on a corner button) or -press-new, -press-close (pressing one)
        if state.hasPrefix("header") {
            var l = QuickChatLevel()
            l.week = 58; l.weekResets = Date().addingTimeInterval(3 * 86400)
            if !state.contains("nosession") { l.fiveHour = 41; l.fiveHourResets = Date().addingTimeInterval(2 * 3600 + 600) }
            if state.contains("full") { l.week = 100; l.weekResets = Date().addingTimeInterval(26 * 3600) }
            m.level = l
            let width = ProcessInfo.processInfo.environment["QC_RENDER_WIDTH"].flatMap { Double($0) }.map { CGFloat($0) } ?? QuickChatRoot.width
            let header = QCHeader(value: m.headerValue, act: m.actions, targets: .shared).environment(\.qcRendering, true).environment(\.qcHover, state.contains("hover-meter"))
                .environment(\.qcCornerHover, ["hover-new", "hover-close", "press-new", "press-close"].first { state.contains($0) })
                .frame(width: width).background(palette.window).padding(.bottom, 80)       // room for the meters' card under it
                .qcFace(face, highContrast: contrast).padding(20).background(Color(white: 0.1))
            let r = ImageRenderer(content: header)
            r.scale = 2
            if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            return
        }
        // the panel gives the root its size: the first width, and for the chat the first height (bar-tall: a bar dragged
        // taller, 72 pt above its content's; short: the smallest window); QC_RENDER_WIDTH and QC_RENDER_HEIGHT set others
        let env = ProcessInfo.processInfo.environment
        let width = env["QC_RENDER_WIDTH"].flatMap { Double($0) }.map { CGFloat($0) } ?? QuickChatRoot.width
        let height = env["QC_RENDER_HEIGHT"].flatMap { Double($0) }.map { CGFloat($0) }
            ?? (state == "short" ? QuickChatRoot.minWindowHeight : QuickChatRoot.windowHeight)
        // hover-m2: the pointer on the model's third bar; hover-t0: on thinking's Off
        // keys: the list on its first page; keys-model, keys-move, keys-write: each page
        if state.hasPrefix("keys") {
            QCKeys.shared.page = state == "keys-move" ? .move : state == "keys-write" ? .write : .modelWindow
        }
        let stepHover: String? = state.hasPrefix("keys") ? "keys" : state.hasPrefix("hover-") ? String(state.dropFirst("hover-".count)) : nil
        // QC_RENDER_BUSY=1: over a busy page of text instead of a plain grey, to show nothing of it comes through the card
        let busy = env["QC_RENDER_BUSY"] == "1"
        let shown = QCLive<QCChatValue> { var v = m.shown; v.face = face; v.highContrast = contrast; return v }
        let view = QuickChatRoot(live: shown, parts: m.parts).environment(\.qcRendering, true).environment(\.qcStepHover, stepHover)
            .environment(\.qcFooterBelow, state.hasPrefix("nav-"))
            .frame(width: width, height: m.isWindow ? height : state == "bar-tall" ? 170 : nil)
            .padding(30).background(busy ? AnyView(QCBusyBackdrop()) : AnyView(Color(white: 0.1)))
        if state.hasPrefix("page") {
            // a picture can't draw a web view: a first pass lays the pages out (their widths), then each is loaded off screen
            // and photographed, as on leaving view, and the picture draws those
            _ = ImageRenderer(content: view).nsImage
            QCInlinePageSamples.prime(state, cap: QCInlinePageLayout.cap(panelHeight: height))
        }
        let r = ImageRenderer(content: view)
        r.scale = 2
        if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}
