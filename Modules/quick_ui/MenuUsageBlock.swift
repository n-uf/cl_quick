// The UI module (Modules/quick_ui): a profile's usage in the menu bar item's menu, drawn as cl_audit's menu draws it: the profile's name
// and a dot in the colour of its fuller limit, the account in use with a green lamp (its address blurred until a click shows it, as
// in the profile menu: ProfileMenuRow.swift), two bars ("5-hour", "Week") with their share and the time to the reset, a thin time bar
// above each used bar (how much of the limit's window has gone), right after the limit's name a pace chip (QCPaceBar and QCPaceBadge),
// and how old the numbers are (QCOldNumbers, QCOldLook). What the block says is a value, QCMenuProfile: the app makes it from what it
// keeps (QCMenuProfile.make, Sources/MenuUsage.swift), says when it may have changed and has the click.

import AddressPrivacy
import AppKit
import ProfileCore
import cl_ui

// MARK: - What a profile's block says

/// One profile's block in the menu, as words and numbers (the view draws it; the checks read it).
public struct QCMenuProfile: Equatable {
    public enum Account: Equatable {
        /// The account in use, by its address (drawn blurred until a click on it).
        case inUse(address: String)
        /// No account is signed in to the folder, or its sign-in stopped working: the line says so, no lamp, no usage.
        case problem(words: String)
    }

    public struct Row: Equatable {
        /// "5h" or "wk".
        public let id: String
        /// "5-hour" or "Week".
        public let label: String
        /// The share used, 0…100; nil: not known now.
        public let p: Double?
        /// "13%", "100%", "–".
        public let share: String
        /// "in 1h 5m", "back at 15:28", or "".
        public let resets: String
        /// Old numbers (more than 15 minutes: QuickChatLevel.ages' greyAfter): the bar is hatched and the share dimmed, with no time
        /// bar and no chip.
        public var stale = false
        /// How much of the limit's window has gone (0–100, Pace.elapsed) when the menu was built; nil: no reset time known,
        /// old numbers, or no number now. The time bar is drawn from it and the pace said from it.
        public var elapsed: Double? = nil

        public init(id: String, label: String, p: Double?, share: String, resets: String, stale: Bool = false, elapsed: Double? = nil) {
            self.id = id; self.label = label; self.p = p; self.share = share; self.resets = resets; self.stale = stale; self.elapsed = elapsed
        }

        /// The level's colour (cl_audit's: green, amber from 50%, red from 80%, crimson from 95%); grey when stale (drawn dimmed).
        var colour: NSColor { LevelInk.color(p, stale: stale) }
        /// The pace the chip after the limit's name shows (Pace.shown); nil: no chip.
        var pace: Pace.Verdict? { Pace.shown(used: p, elapsed: elapsed, stale: stale) }
        private var base: String { [label, share, resets].filter { !$0.isEmpty }.joined(separator: " ") }
        /// The row's words in the order they are drawn: the name, the chip's words, the share, the time to the reset.
        var text: String { [label, pace?.words ?? "", share, resets].filter { !$0.isEmpty }.joined(separator: " ") }
        /// What VoiceOver reads: the words, and how much of the window has gone with the pace ("Week 38% in 4d 3h, 41% of the
        /// window gone, on pace").
        var spoken: String {
            [base, Pace.spoken(used: p, elapsed: elapsed, stale: stale)].compactMap { $0 }.joined(separator: ", ")
        }
    }

    public let id: String
    /// "Claude Main".
    public let title: String
    /// The share the profile's dot shows (the fuller window); nil: grey, no numbers.
    public let dotP: Double?
    /// "5-hour full · in 1h 5m", in crimson at the header's right, while a limit holds the account back (numbers that are not old
    /// look the same); for old numbers just "Week full" (`headNote` adds their age in amber).
    public let fullNote: String?
    public let account: Account
    /// The two windows; empty with no numbers.
    public let rows: [Row]
    /// The account in use has no numbers yet (or none that still say anything): one muted line instead of the bars.
    public let noUsage: Bool
    /// The line under the bars, always there with numbers: the muted "Updated 14:02 · 12 min ago"; for old numbers the amber
    /// "Numbers from 14:02 · the last read failed", "· reading now…" while a read runs, or the time alone when it isn't known
    /// whether the last try failed (QCOldNumbers).
    public var updated: String?
    /// The muted line when `noUsage`: "No usage yet", or "Reading now…" while numbers are being asked for.
    public var noUsageText: String
    /// The numbers are old (more than 15 minutes): hatched bars, dimmed shares, the age in amber at the header's right, the
    /// amber line under the bars; no time bar and no chip.
    public var old: Bool
    /// "43 min old": at the header's right in amber while the numbers are old (nil: not old, or no read time was kept).
    public var oldAge: String?
    /// The time inside `updated`'s amber line ("14:02"), drawn a little brighter.
    public var updatedTime: String?
    /// "Last refresh failed": under `updated` while the numbers are still recent and the last try ended with no answer.
    public var failedLine: String?
    /// `updated` says a read is under way ("· reading now…"); `idleUpdated` is what it says otherwise.
    public var reading: Bool
    public var idleUpdated: String?
    /// When the numbers shown were read, and whether the last try to read them ended with no answer after that: what
    /// `idleUpdated` is made from (`readEnded` makes it again).
    public var readAt: Date?
    public var failed: Bool
    /// Why the last try failed, when it did (QCReadFailure): the amber line and "Last refresh failed" say it in its words.
    public var why: QCReadFailure
    /// The menu gives this profile "Use a week reset…" under its bars: the account in use is signed in and the numbers
    /// shown (last known ones too) say what the kit's WeekReset.wanted says: the week at 95% or more (as shown, rounded), or
    /// a limit on the week (or one that names no window) holds the account back; a 5-hour limit alone doesn't count (a weekly
    /// reset doesn't clear it). Never with no numbers, signed out or a sign-in problem. cl_quick knows no count of resets:
    /// Claude Code does (the app's QCLimitReset).
    public var offersReset: Bool
    /// "API key · $12.40 this month": the last line of the block, only while the profile has an API key (nil: none).
    public var keyLine: String?

    public init(id: String, title: String, dotP: Double?, fullNote: String?, account: Account, rows: [Row], noUsage: Bool, updated: String?,
                noUsageText: String = QCMenuProfile.noUsageWords, old: Bool = false, oldAge: String? = nil, updatedTime: String? = nil,
                failedLine: String? = nil, reading: Bool = false, idleUpdated: String? = nil, readAt: Date? = nil, failed: Bool = false,
                why: QCReadFailure = .other, offersReset: Bool = false, keyLine: String? = nil) {
        self.id = id; self.title = title; self.dotP = dotP; self.fullNote = fullNote; self.account = account; self.rows = rows
        self.noUsage = noUsage; self.updated = updated; self.noUsageText = noUsageText; self.old = old; self.oldAge = oldAge
        self.updatedTime = updatedTime; self.failedLine = failedLine; self.reading = reading; self.idleUpdated = idleUpdated
        self.readAt = readAt; self.failed = failed; self.why = why; self.offersReset = offersReset; self.keyLine = keyLine
    }

    public static let noUsageWords = "No usage yet"
    /// Said while the app asks Claude Code for this profile's numbers (it starts as the menu opens).
    public static let readingWords = "Reading now…"

    /// "Claude Main"; a name that starts with Claude as it is.
    public static func title(_ name: String) -> String { name.lowercased().hasPrefix("claude") ? name : "Claude " + name }

    /// The address as words (VoiceOver, the checks): masked while addresses are blurred (`blur`). On screen it is blurred everywhere,
    /// masked only as words.
    func accountWords(blur: Bool) -> String {
        switch account {
        case .inUse(let a): return AddressText.sentence(address: a, blur: blur) + " · in use"
        case .problem(let w): return w
        }
    }

    /// What the header says at its right: a limit's words ("Week full · in 2d 3h", crimson); for old numbers their age in amber after
    /// it ("Week full · 2 h 10 min old", or "43 min old" alone).
    var headNote: String? {
        guard old else { return fullNote }
        let parts = [fullNote, oldAge].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Every line the block shows, top to bottom, with the address masked.
    func lines(blur: Bool) -> [String] { words(rows.map(\.text), blur) }

    private func words(_ rowWords: [String], _ blur: Bool) -> [String] {
        var l = [title + (headNote.map { "  " + $0 } ?? ""), accountWords(blur: blur)]
        if noUsage { l.append(noUsageText) }
        l += rowWords
        if let updated { l.append(updated) }
        if let failedLine { l.append(failedLine) }
        if let keyLine { l.append(keyLine) }
        return l
    }

    /// The same words for VoiceOver, each row with how much of its window has gone and the pace.
    func spoken(blur: Bool) -> String { words(rows.map(\.spoken), blur).joined(separator: ". ") }

    /// What sets the block's height (see QCMenuUsageBlock.height): a live update that changes it waits for the next time
    /// the menu opens (but for the reading words: `notReading`; and a failed-try line that goes: `fits`). The header note doesn't
    /// (but its width does: QCMenuUsageBlock.reload).
    /// (the API key's line, when there is one, adds a last entry: a key added or removed while the menu is open waits too)
    var shape: [Int] { [rows.count, noUsage ? 1 : 0, updated == nil ? 0 : 1, failedLine == nil ? 0 : 1] + (keyLine == nil ? [] : [1]) }

    /// Whether this block can take the place of `current` in an open menu, which can't change a row's height: the same shape, or
    /// the same but for the failed-try line, which went (a fresh answer): the block then keeps its height, with the line's room
    /// left blank.
    func fits(in current: QCMenuProfile) -> Bool {
        shape == current.shape || ((keyLine == nil) == (current.keyLine == nil) && Array(shape.prefix(3)) == Array(current.shape.prefix(3))
                                   && failedLine == nil && current.failedLine != nil)
    }

    /// Whether it says fresh numbers are being read.
    var isReading: Bool { noUsageText == Self.readingWords || reading }

    /// The same block, no longer saying a read is under way: "Reading now…" back to "No usage yet", "Numbers from 14:02 · reading
    /// now…" back to what it says otherwise. What an open menu shows when the read ended with an answer that changes the block's
    /// height (the numbers then wait for the next time it opens; the words mustn't say it is still reading).
    var notReading: QCMenuProfile { readEnded(failed: failed, why: why) }

    /// `notReading`, saying of the last try what is known now (`failed`: it ended with no answer, `why` for what reason): the
    /// amber line is made again from the time the numbers were read, so a read that ended with an answer doesn't leave "the last
    /// read failed" showing from the try before.
    func readEnded(failed now: Bool, why reason: QCReadFailure = .other) -> QCMenuProfile {
        var m = self
        if m.noUsageText == Self.readingWords { m.noUsageText = Self.noUsageWords }
        if m.reading {
            m.reading = false
            m.failed = now
            m.why = reason
            m.updated = QCOldNumbers.line(from: m.readAt, failed: now, why: reason, reading: false)
            m.idleUpdated = m.updated
        }
        return m
    }
}

extension Pace.Verdict {
    /// The badge's colours for the pace.
    var tone: QCPaceTone { self == .ahead ? .ahead : self == .spare ? .spare : .even }
}

// MARK: - The view

/// A profile's block in the menu: drawn by hand (like the profile menu's row, QCProfileMenuRow), so the address can be
/// blurred until a click on it (the pointer on it shows nothing). A click anywhere else, or on the address once it reads, opens the
/// quick chat on that profile (what the profile's line in this menu always did). While the menu is open the numbers follow the app's (a
/// refresh that finishes), when that doesn't change the block's height.
public final class QCMenuUsageBlock: NSView {
    public private(set) var model: QCMenuProfile
    /// Reads the block again (the app's numbers now); nil: it never changes.
    public var provider: (() -> QCMenuProfile)?
    let pick: () -> Void
    /// The app's blur setting, and its count of cut-off pointers (the module names no singleton).
    private let privacy: AddressPrivacy
    /// Told what to call when the numbers may have changed; what it gives back keeps that going.
    private let follow: (@escaping () -> Void) -> Any?
    /// A click has shown the address (it blurs again when the pointer leaves it, the menu closes or the pointer is cut off).
    public var revealed: Bool { reveal.on }
    private var reveal: AddressClickReveal
    /// The address is drawn readable: a click has shown it, or addresses are not blurred (AddressPrivacy).
    public var sharp: Bool { revealed || !privacy.blur }
    private var watch: Any?

    public static let padX: CGFloat = 14, textGap: CGFloat = 13
    static let top: CGFloat = 7, bottom: CGFloat = 8, joinedBottom: CGFloat = 1
    static let headH: CGFloat = 18, accountH: CGFloat = 17, rowH: CGFloat = 16, rowGap: CGFloat = 3, noteH: CGFloat = 15
    static let dotSize: CGFloat = 7
    static let barW: CGFloat = 110, barH: CGFloat = 5, shareW: CGFloat = 36, colGap: CGFloat = 8
    /// Where the used bar's top is in its 16 pt row: the time bar takes the row's top 3 pt, then a 3 pt gap (0–3, gap, 6–11).
    static let barTop: CGFloat = QCPaceBar.height + QCPaceBar.gap
    static let titleFont = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
    static let noteFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    static let accountFont = NSFont.systemFont(ofSize: 11)
    /// The time inside the amber line ("14:02") is drawn in this, a little brighter than the words around it.
    static let timeFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    static let rowFont = NSFont.systemFont(ofSize: 11)
    static let shareFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
    static let resetFont = NSFont.systemFont(ofSize: 10.5)
    static let minWidth: CGFloat = 300

    /// `joined`: rows follow the block in its group. `follow`: as the property says; the numbers are read again (`provider`) a turn later.
    public init(_ model: QCMenuProfile, joined: Bool = false, privacy: AddressPrivacy, follow: @escaping (@escaping () -> Void) -> Any?, pick: @escaping () -> Void) {
        self.model = model; self.privacy = privacy; self.follow = follow; self.pick = pick
        reveal = AddressClickReveal(counter: { privacy.hoverEnded })
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width(model, blur: privacy.blur), height: Self.height(model, joined: joined)))
        autoresizingMask = [.width]
        toolTip = "Open the quick chat on \(model.title.replacingOccurrences(of: "Claude ", with: ""))"
        setAccessibilityElement(true)
        setAccessibilityRole(.menuItem)
    }
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// What VoiceOver reads, worked out on each call (so a change of the Blur addresses setting reaches it).
    public override func accessibilityLabel() -> String? { model.spoken(blur: privacy.blur) }

    public override var isFlipped: Bool { true }

    // MARK: size

    private static func w(_ s: String, _ f: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f]).width) }
    /// Measures the room an address is given: the stand-in's while the blur is on, whatever the address (nothing moves when it is revealed).
    private static let sizer = AddressInk(font: QCProfileMenuRow.addressFont)
    /// Draws the address (its own text while it is readable, else the stand-in blurred).
    private let ink = AddressInk(font: QCProfileMenuRow.addressFont)

    /// The room the times to the resets take: the longest, at least 64.
    static func resetColumn(_ m: QCMenuProfile) -> CGFloat { max(m.rows.map { w($0.resets, resetFont) }.max() ?? 0, 64) }
    /// The name column: the widest name ("5-hour"), 6 pt, and the widest of the three chips. It is reserved in every row and every
    /// state (a chip shows or not), so the bars line up and a block is as wide with the numbers fresh, old, with no reset time or
    /// just reset: a fresh answer that brings chips is taken in place in an open menu and the menu never changes width as the
    /// numbers do (docs/design/usage-pace-harmonize-sketch.html, H: 36 + 6 + 86 = 128 pt).
    static let labelW = max(w("5-hour", rowFont), w("Week", rowFont))
    static let widestChip = [Pace.Verdict.ahead, .onPace, .spare].map { QCPaceBadge.width($0.words) }.max() ?? 0
    static let nameColumn = labelW + QCPaceBadge.nameGap + widestChip
    /// Where the chips start: right after the name, one x for every row.
    static let chipX = padX + labelW + QCPaceBadge.nameGap
    /// Where the bars start: after the name column.
    static let barX = padX + nameColumn + colGap

    /// The amber line's pieces as they are drawn: the words before the time, the time (semibold), the words after it.
    static func amberPieces(_ m: QCMenuProfile) -> [(text: String, font: NSFont, isTime: Bool)] {
        guard let updated = m.updated else { return [] }
        guard let t = m.updatedTime, let r = updated.range(of: t) else { return [(updated, accountFont, false)] }
        return [(String(updated[..<r.lowerBound]), accountFont, false), (t, timeFont, true), (String(updated[r.upperBound...]), accountFont, false)]
    }

    /// The least width that shows it all (nothing is cut): the widest of the header, the account line, the rows, the note.
    /// `blur`: the addresses are blurred (the address then takes the stand-in's room).
    public static func width(_ m: QCMenuProfile, blur: Bool) -> CGFloat {
        let head = padX + textGap + w(m.title, titleFont) + (m.headNote.map { 16 + w($0, noteFont) } ?? 0) + padX
        let account: CGFloat
        switch m.account {
        case .inUse(let a): account = padX + textGap + sizer.room(for: a, blur: blur) + w(" · in use", accountFont) + padX
        case .problem(let words): account = padX + textGap + w(words, accountFont) + padX
        }
        let rows = m.rows.isEmpty ? 0 : barX + barW + colGap + shareW + colGap + resetColumn(m) + padX
        // (the amber line has a dot before it, as the account line has its lamp, and the account line's size of type, its time semibold)
        let amber = amberPieces(m).reduce(CGFloat(0)) { $0 + w($1.text, $1.font) }
        // (one value per line of the note: as one expression, CI's Swift 6.3.3 gives up type-checking it)
        let updatedLine: CGFloat = m.updated.map { (text: String) -> CGFloat in
            m.old ? padX + textGap + amber + padX : padX + w(text, resetFont) + padX
        } ?? 0
        let failedLine: CGFloat = m.failedLine.map { (text: String) -> CGFloat in padX + w(text, resetFont) + padX } ?? 0
        let keyLine: CGFloat = m.keyLine.map { (text: String) -> CGFloat in padX + w(text, resetFont) + padX } ?? 0
        let noUsageLine: CGFloat = m.noUsage ? padX + w(m.noUsageText, accountFont) + padX : 0
        let note: CGFloat = max(updatedLine, failedLine, keyLine, noUsageLine)
        return max(minWidth, head, account, rows, note)
    }

    /// `joined`: standby rows follow the block in its group, which then ends a little closer to them.
    static func height(_ m: QCMenuProfile, joined: Bool = false) -> CGFloat {
        content(m) + (joined ? joinedBottom : bottom)
    }

    /// The block's height without its bottom margin: where its last line ends.
    private static func content(_ m: QCMenuProfile) -> CGFloat {
        var h = top + headH + accountH
        if m.noUsage { h += rowGap + rowH }
        if !m.rows.isEmpty { h += 4 + CGFloat(m.rows.count) * rowH + CGFloat(m.rows.count - 1) * rowGap }
        if m.updated != nil { h += 3 + noteH }
        if m.failedLine != nil { h += noteH }
        if m.keyLine != nil { h += (m.updated == nil && m.rows.isEmpty ? rowGap : 0) + noteH }
        return h
    }

    // MARK: where things are

    private var accountY: CGFloat { Self.top + Self.headH }
    private func rowY(_ i: Int) -> CGFloat { accountY + Self.accountH + 4 + CGFloat(i) * (Self.rowH + Self.rowGap) }
    private var addressWidth: CGFloat {
        if case .inUse(let a) = model.account { return Self.sizer.room(for: a, blur: privacy.blur) }
        return 0
    }
    /// The text drawn for the account's address now: its own while it is readable, else the stand-in.
    public var drawnAddress: String? {
        if case .inUse(let a) = model.account { return AddressText.drawn(address: a, revealed: sharp, blur: true) }
        return nil
    }
    /// Where the address is drawn: after the lamp, on the account line.
    public var addressRect: NSRect {
        NSRect(x: Self.padX + Self.textGap, y: accountY, width: addressWidth, height: Self.accountH)
    }

    // MARK: the pointer

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    public override func mouseEntered(with e: NSEvent) { hover(at: convert(e.locationInWindow, from: nil)) }
    public override func mouseMoved(with e: NSEvent) { hover(at: convert(e.locationInWindow, from: nil)) }
    public override func mouseExited(with e: NSEvent) { hover(at: nil) }

    /// Whether a point is on the address (with a 3 pt margin).
    func onAddress(_ p: NSPoint) -> Bool { addressWidth > 0 && addressRect.insetBy(dx: -3, dy: -3).contains(p) }

    /// The pointer at a point of the block (nil: it left). Resting on the address shows nothing but the pointing hand;
    /// leaving the address ends a click's reveal.
    public func hover(at p: NSPoint?) {
        let over = p.map(onAddress) ?? false
        let ended = reveal.pointer(over: over)
        reveal.hand(over && privacy.blur && !revealed)
        if ended { needsDisplay = true }
    }

    /// A click is a release on the block: one released outside it (the press was on it) does nothing.
    public override func mouseUp(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if bounds.contains(p) { click(at: p) }
    }

    /// A click at a point of the block: on a blurred address that is not shown yet it shows it (the menu stays open);
    /// anywhere else, or on the address once it reads, it is the block's click (`press`).
    public func click(at p: NSPoint) {
        if reveal.click(onAddress: onAddress(p), blurred: privacy.blur) {
            reveal.hand(false)
            needsDisplay = true
            return
        }
        press()
    }

    /// A click: the menu closes and the quick chat opens on the profile.
    func press() { closeMenuThen(pick) }

    public override func accessibilityPerformPress() -> Bool { press(); return true }

    // MARK: live numbers

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // the menu closed (a menu item's view has a window only while the menu shows): a click's reveal ends
        if window == nil { reveal.reset(); reveal.hand(false); needsDisplay = true }
        guard window != nil, let provider else { watch = nil; return }
        // the app says its numbers will change before they have: read them once they have. A read that ends with no answer changes no
        // numbers, only "Reading now…" / "· reading now…" back to what the block said before, and perhaps "the last read failed": the
        // app says so then too.
        watch = follow { [weak self] in
            DispatchQueue.main.async { guard let self else { return }; self.reload(provider()) }
        }
    }

    /// New numbers for the block, in place: only when its height stays (a menu doesn't take a row that changes size)
    /// and it still fits the width the menu gave it (a header note that grew would be cut). A fresh answer that takes a
    /// "Last refresh failed" line away is taken too: the block keeps its height, the line's room blank (QCMenuProfile.fits).
    /// An answer that changes the height waits for the next time the menu opens, but once the read is over the block
    /// stops saying "Reading now…" (QCMenuProfile.readEnded), and says of the last try what the new numbers' block says: an
    /// answer that arrived clears "the last read failed". The same when the new block is too wide for the menu.
    func reload(_ m: QCMenuProfile) {
        let takes = m.fits(in: model) && Self.width(m, blur: privacy.blur) <= frame.width
        let next = takes ? m : m.isReading ? model : model.readEnded(failed: m.failed, why: m.why)
        guard next != model, Self.width(next, blur: privacy.blur) <= frame.width else { return }
        model = next
        needsDisplay = true
    }

    // MARK: drawing

    /// A line of text with its middle at `midY` (the standby rows draw theirs the same way).
    static func drawText(_ s: String, _ font: NSFont, _ color: NSColor, x: CGFloat, midY: CGFloat) {
        let size = (s as NSString).size(withAttributes: [.font: font])
        (s as NSString).draw(at: NSPoint(x: x, y: midY - size.height / 2), withAttributes: [.font: font, .foregroundColor: color])
    }
    private func text(_ s: String, _ font: NSFont, _ color: NSColor, x: CGFloat, midY: CGFloat) { Self.drawText(s, font, color, x: x, midY: midY) }
    private func textRight(_ s: String, _ font: NSFont, _ color: NSColor, right: CGFloat, midY: CGFloat) {
        text(s, font, color, x: right - Self.w(s, font), midY: midY)
    }

    /// The account in use's lamp in the lamp column (a standby row's hollow one is MenuRows': `.hollowLamp`).
    static func drawLamp(_ color: NSColor, glow: Bool = false, midY: CGFloat) {
        let r = NSRect(x: padX, y: midY - dotSize / 2, width: dotSize, height: dotSize)
        NSGraphicsContext.saveGraphicsState()
        if glow {
            let s = NSShadow()
            s.shadowColor = color.withAlphaComponent(0.7); s.shadowBlurRadius = 3; s.shadowOffset = .zero
            s.set()
        }
        color.setFill()
        NSBezierPath(ovalIn: r).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
    private func lamp(_ color: NSColor, glow: Bool, midY: CGFloat) { Self.drawLamp(color, glow: glow, midY: midY) }

    /// A limit's bar: a faint track and the share in its level's colour, fading in from 70% at its left end (crimson whole); for old
    /// numbers (`stale`) the share hatched, as cl_audit's old bars are (QCOldLook).
    private func bar(_ r: NSRect, p: Double?, stale: Bool) {
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
        guard let p, p > 0 else { return }
        let w = max(r.height, r.width * CGFloat(min(100, p)) / 100)
        let fill = NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.minY, width: w, height: r.height), xRadius: r.height / 2, yRadius: r.height / 2)
        if stale { QCOldLook.hatch(fill, dark: QCMenuLook.dark); return }
        let c = LevelInk.color(p, stale: false)
        NSGradient(starting: c.withAlphaComponent(c == LevelInk.crimson ? 1 : 0.7), ending: c)?.draw(in: fill, angle: 0)
    }

    /// The amber line under old numbers: a dot, then the words in amber with the time a little brighter.
    private func oldLine(_ m: QCMenuProfile, midY: CGFloat) {
        let c = QCOldLook.line(dark: QCMenuLook.dark)
        lamp(c.dot, glow: true, midY: midY)
        var x = Self.padX + Self.textGap
        for piece in Self.amberPieces(m) where !piece.text.isEmpty {
            Self.drawText(piece.text, piece.font, piece.isTime ? c.time : c.text, x: x, midY: midY)
            x += (piece.text as NSString).size(withAttributes: [.font: piece.font]).width
        }
    }

    public override func draw(_ dirty: NSRect) {
        let m = model
        let x0 = Self.padX
        // the header: the profile's dot (the colour of its fuller limit), its name, and a full limit at the right
        let headMid = Self.top + Self.headH / 2
        lamp(LevelInk.color(m.dotP, stale: false), glow: false, midY: headMid)
        text(m.title, Self.titleFont, .labelColor, x: x0 + Self.textGap, midY: headMid)
        if let note = m.headNote {
            textRight(note, Self.noteFont, m.old ? QCOldLook.amber(dark: QCMenuLook.dark) : LevelInk.crimson, right: bounds.width - Self.padX, midY: headMid)
        }
        // the account in use: a green lamp, the address (blurred until a click on it), "· in use"
        let accMid = accountY + Self.accountH / 2
        switch m.account {
        case .inUse(let address):
            lamp(.systemGreen, glow: true, midY: accMid)
            let a = addressRect
            ink.draw(address: address, readable: sharp, color: .secondaryLabelColor, x: a.minX, midY: accMid, blur: privacy.blur)
            text(" · in use", Self.accountFont, .secondaryLabelColor, x: a.maxX, midY: accMid)
        case .problem(let words):
            lamp(.tertiaryLabelColor, glow: false, midY: accMid)
            text(words, Self.accountFont, .secondaryLabelColor, x: x0 + Self.textGap, midY: accMid)
        }
        if m.noUsage {
            text(m.noUsageText, Self.accountFont, .tertiaryLabelColor, x: x0, midY: accountY + Self.accountH + Self.rowGap + Self.rowH / 2)
        }
        // the two bars: name, the pace chip right after it, bar (with the thin time bar above it), share (in its level's colour) and
        // the time to the reset
        for (i, r) in m.rows.enumerated() {
            let y = rowY(i), mid = y + Self.rowH / 2
            text(r.label, Self.rowFont, .labelColor, x: x0, midY: mid)
            // the chip, left-aligned after the name so the chips line up (its column is reserved whether one shows or not)
            if let pace = r.pace {
                QCPaceBadge.draw(pace.words, tone: pace.tone, x: Self.chipX, midY: mid)
            }
            // the time bar takes the row's top 3 pt (0–3) and the used bar sits 3 pt below it (6–11): inside the row's 16 pt
            let used = NSRect(x: Self.barX, y: y + Self.barTop, width: Self.barW, height: Self.barH)
            if let e = r.elapsed { QCPaceBar.draw(in: QCPaceBar.rect(above: used), elapsed: e) }
            bar(used, p: r.p, stale: r.stale)
            let sx = Self.barX + Self.barW + Self.colGap
            // (old numbers' share is dimmed, whatever its level)
            let shareColour = r.stale ? QCOldLook.dim(dark: QCMenuLook.dark) : r.p == nil ? NSColor.secondaryLabelColor : r.colour
            textRight(r.share, Self.shareFont, shareColour, right: sx + Self.shareW, midY: mid)
            let rx = sx + Self.shareW + Self.colGap
            text(r.resets, Self.resetFont, .secondaryLabelColor, x: rx, midY: mid)
        }
        // under the bars: the muted "Updated 14:02 · 12 min ago" (and "Last refresh failed" under it), or for old numbers the one
        // amber line; always there with numbers, so the block's height does not change when an answer arrives
        if let updated = m.updated {
            let y = rowY(max(0, m.rows.count - 1)) + Self.rowH + 3
            let mid = y + Self.noteH / 2
            if m.old { oldLine(m, midY: mid) }
            else { text(updated, Self.resetFont, NSColor.labelColor.withAlphaComponent(0.4), x: x0, midY: mid) }
            if let failed = m.failedLine { text(failed, Self.resetFont, NSColor.labelColor.withAlphaComponent(0.62), x: x0, midY: mid + Self.noteH) }
        }
        // the last line: what the profile's API key has cost through cl_quick this month (only while the profile has a key)
        if let key = m.keyLine {
            text(key, Self.resetFont, NSColor.labelColor.withAlphaComponent(0.4), x: x0, midY: Self.content(m) - Self.noteH / 2)
        }
    }

    // (the blurred stand-in is made once per colour by `ink`, and made again if the appearance changes: its colour is the system's)
    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        ink.reset()
        needsDisplay = true
    }
}
