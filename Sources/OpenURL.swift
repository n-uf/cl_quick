// Opening cl_quick from other apps: cl-quick://chat?folder=<percent-encoded absolute Claude Code folder> (or just
// cl-quick://chat), and cl-quick://ask?text=<percent-encoded text>[&folder=…], which is the same plus the text as a draft in
// the field. A URL can come from any web page or app, so it can only pick among the existing profiles, open the bar and
// (ask) add a draft after what is in the field: it never sends a message (no draft is added while a send waits, and a
// Return just after one is ignored), touches an attachment, changes a profile's settings or a setting, starts a sign-in,
// or reads the folder it names. The folder is matched on strings alone, after canonicalising;
// nothing of it is logged.

import Foundation
import quick_ui

enum QCOpenURL {
    /// `nil`: not for cl_quick (another scheme, host or path), do nothing. Otherwise the profile to open the chat on
    /// (`id` nil: no profile asked for, so what `open()` picks) and whether a folder was named that no profile uses.
    static func profileID(for url: URL, profiles: [Profile], home: String) -> (id: String?, unmatched: Bool)? {
        guard url.scheme?.lowercased() == "cl-quick",
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = c.host?.lowercased(), host == "chat" || host == "ask", c.path.isEmpty || c.path == "/" else { return nil }
        // only `folder` counts; any other query item is ignored. An empty one is none.
        guard let named = c.queryItems?.first(where: { $0.name == "folder" })?.value, !named.isEmpty else { return (nil, false) }
        guard let wanted = standard(expanded(named, home: home)) else { return (nil, true) }
        for p in profiles {
            let own = expanded(p.folder, home: home)
            // the profile's own folder is trusted, so it is also looked at with its symlinks resolved; the folder in the
            // URL is never touched (no stat, no read): it is compared as written, with . and .. and a trailing / removed
            if standard(own) == wanted || resolved(own) == wanted { return (p.id, false) }
        }
        return (nil, true)
    }

    /// The text of an ask URL, cleaned for the field (nil: not an ask URL, or no text worth a draft, which then acts as
    /// `chat`). The first `text` item wins when there are several. See `clean` for what is dropped; at most `maxScalars`
    /// scalars are looked at. `+` stays a plus: only percent-encoding is read. The cut to `maxDraft` is `draft`'s.
    static func draftText(for url: URL) -> String? {
        guard url.scheme?.lowercased() == "cl-quick", let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.host?.lowercased() == "ask", c.path.isEmpty || c.path == "/",
              let raw = c.queryItems?.first(where: { $0.name == "text" })?.value else { return nil }
        let text = clean(raw)
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }
    /// The most Characters a link may put into the field, in all (what is there counts).
    static let maxDraft = 10_000
    /// The most unicode scalars of a text that are looked at (a Character can be many).
    static let maxScalars = 4 * maxDraft
    /// The most combining marks kept on one base scalar.
    static let maxMarks = 8
    static let capNote = "The link's text was cut to fit 10,000 characters."
    static let waitingLine = "A message is about to go; the link's text wasn't added."
    /// The lines the field shows (quick_ui's ChatField: its height stops at six).
    static let fieldLines = 6
    /// About what six lines of the field hold (a few characters over 60 a line), for one long line that wraps.
    static let fieldChars = 360
    static let scrollLine = "The link's text is long; scroll to read it all."
    /// The draft is taller than the field: more than six lines, or one that wraps past them (about 360 characters).
    static func tallerThanField(_ text: String) -> Bool {
        text.count > fieldChars || text.split(separator: "\n", omittingEmptySubsequences: false).count > fieldLines
    }

    /// A text the field can show as it is (the field is six lines tall with no scroller, so nothing hides in it). Kept:
    /// newline and tab; U+200D only after an emoji scalar or modifier and never twice in a row; U+200C only between two
    /// letters or marks; FE0E and FE0F only, once, right after an emoji scalar (keycaps: 1 FE0F 20E3). A return (alone or
    /// before its newline) and U+2028/2029 become a newline. Dropped: other control characters, the other format
    /// characters (bidi overrides, zero width spaces, tags U+E0000–E007F), the other variation selectors, private use and
    /// unassigned scalars, marks past `maxMarks` on one base, runs of spaces and tabs past `maxSpaces`, and blank lines
    /// past one in a row (a line of only spaces is blank).
    static func clean(_ raw: String) -> String {
        var out = String.UnicodeScalarView()
        var n = 0, marks = 0, spaces = 0
        var prev: Unicode.Scalar?, selector = false, skipLF = false, zwnj = false
        for s in raw.unicodeScalars {
            if n >= maxScalars { break }
            if skipLF { skipLF = false; if s == "\n" { continue } }
            var u = s
            if s == "\r" { u = "\n"; skipLF = true } else if s.value == 0x2028 || s.value == 0x2029 { u = "\n" }
            let wasZWNJ = zwnj
            zwnj = false
            if u == "\n" { out.append(u); n += 1; marks = 0; spaces = 0; selector = false; prev = nil; continue }
            let cat = u.properties.generalCategory
            if u == "\t" || cat == .spaceSeparator {
                spaces += 1
                if spaces > maxSpaces { zwnj = wasZWNJ; continue }
                out.append(u); n += 1; marks = 0; selector = false; prev = nil
                continue
            }
            spaces = 0
            switch cat {
            case .control, .privateUse, .unassigned: zwnj = wasZWNJ; continue
            case .format where u.value != 0x200C && u.value != 0x200D: zwnj = wasZWNJ; continue
            default: break
            }
            if (0xE0000...0xE007F).contains(u.value) || (0xE0100...0xE01EF).contains(u.value) { zwnj = wasZWNJ; continue }
            if (0xFE00...0xFE0F).contains(u.value) {
                guard u.value >= 0xFE0E, let p = prev, !selector, p.properties.isEmoji else { zwnj = wasZWNJ; continue }
                selector = true; out.append(u); n += 1; zwnj = false
                continue
            }
            if u.value == 0x200D {              // joins an emoji sequence: only after an emoji, and not after another joiner
                guard let p = prev, p.properties.isEmoji || p.properties.isEmojiModifier else { continue }
                out.append(u); n += 1; prev = u; selector = false
                continue
            }
            if u.value == 0x200C {              // keeps two letters apart: only between two letters or marks (the next one decides)
                if let p = prev, isLetterOrMark(p) { zwnj = true }       // (a run of them is one)
                continue
            }
            selector = false
            if cat == .nonspacingMark || cat == .spacingMark || cat == .enclosingMark {
                marks += 1
                if marks > maxMarks { continue }
            } else { marks = 0 }
            if wasZWNJ, isLetterOrMark(u) { out.append("\u{200C}"); n += 1 }
            out.append(u); n += 1; prev = u
        }
        // blank lines: a line of only spaces and tabs is empty, and a run of empty lines is one
        var lines: [Substring] = []
        var blank = false
        for line in String(out).split(separator: "\n", omittingEmptySubsequences: false) {
            if line.unicodeScalars.allSatisfy({ $0 == "\t" || $0.properties.generalCategory == .spaceSeparator }) {
                if !blank { lines.append("") }
                blank = true
            } else { lines.append(line); blank = false }
        }
        return lines.joined(separator: "\n")
    }
    /// The most spaces and tabs kept in a row.
    static let maxSpaces = 8

    private static func isLetterOrMark(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .enclosingMark: return true
        default: return false
        }
    }

    /// The field after an ask: what was there, a blank line when it isn't empty, then the text, the caret at its end. A
    /// link never takes the field past `maxDraft` Characters in all: the text is cut to what room is left (`cut`), and
    /// when none is, the field stays as it is.
    static func draft(_ text: String, after field: String) -> (field: String, cut: Bool) {
        let base = QCQuickText.joined(field, "")
        let room = maxDraft - base.count
        guard room > 0 else { return (field, true) }
        let cut = text.count > room
        return (base + (cut ? String(text.prefix(room)) : text), cut)
    }

    /// `~` and `~/…` as the home folder.
    private static func expanded(_ path: String, home: String) -> String {
        path == "~" ? home : path.hasPrefix("~/") ? home + path.dropFirst(1) : path
    }

    /// An absolute path with . and .. and a trailing / removed, by string work alone (URL(fileURLWithPath:) is given
    /// isDirectory so it doesn't stat); nil for anything not absolute.
    private static func standard(_ path: String) -> String? {
        guard path.hasPrefix("/"), !path.contains("\0") else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true).standardized.path
    }

    /// A profile's folder with its symlinks resolved (trusted: it is one the user added).
    private static func resolved(_ path: String) -> String? {
        guard path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath().path
    }
}

extension QCOpenURL {
    /// What a URL does once its folder is matched. A URL never ends or replaces a chat: it moves to another profile only
    /// while nothing is under way (no answers, no running one, no draft, no attachment being read).
    enum Action: Equatable {
        case open(profile: String?)         // open(profile:); nil: open(), which keeps a chat under way as it is
        case openSaying(String)             // open(), with a quiet line over the field; `%@` is the profile's name
    }

    static let unmatchedLine = "No profile uses that folder; on %@."
    static let underwayLine = "A chat is under way on %@."

    static let disabledLine = "That folder's profile is disabled; on %@."

    static func action(_ r: (id: String?, unmatched: Bool), current: String?, underway: Bool, isDisabled: (String) -> Bool = { _ in false }) -> Action {
        if r.unmatched { return .openSaying(unmatchedLine) }
        guard let id = r.id else { return .open(profile: nil) }
        if isDisabled(id), id != current { return .openSaying(disabledLine) }
        return !underway || id == current ? .open(profile: id) : .openSaying(underwayLine)
    }
}

extension QuickChatModel {
    /// No send is waiting that a draft would ride on. A Return takes the field at once (into the queue, whatever is still
    /// being read goes along with it), so the field never holds a waiting send; the one auto-send that reads it is the
    /// resend after an account switch (`continueSwitched`, while `switchWaiting`). Ask on … and a new chat's resend run
    /// inside one call, with no point for a link to arrive in between.
    var takesLinkDraft: Bool { !switchWaiting }

    /// A Return just after a link's draft is ignored, so a page can't ride the user's typing into a send.
    /// (`linkDraftAt` is the system uptime, so a clock step can't stick it: the hold lasts while 0 ≤ elapsed < 1.)
    var linkDraftHoldsReturn: Bool {
        guard let t = linkDraftAt else { return false }
        let elapsed = ProcessInfo.processInfo.systemUptime - t
        return elapsed >= 0 && elapsed < 1
    }

    /// An ask URL's text: Dictation stops, then the text goes into the field after what is there, the keyboard on it. With
    /// a send waiting it isn't added, and a line says so. Never sends.
    func addDraft(_ text: String) {
        let text = QCAnchorText.scrubbed(text)          // (no chip character comes in from outside)
        if dictation != .off { dictate(false) }
        guard takesLinkDraft else { dictationNote = QCOpenURL.waitingLine; return }
        let r = QCOpenURL.draft(text, after: field)
        // the field is six lines tall with no scroller and the caret ends the draft, so a longer one's start is out of sight
        if r.cut { dictationNote = QCOpenURL.capNote }
        else if QCOpenURL.tallerThanField(text) { dictationNote = QCOpenURL.scrollLine }
        else if let note = dictationNote, note == QCOpenURL.capNote || note == QCOpenURL.waitingLine || note == QCOpenURL.scrollLine { dictationNote = nil }
        guard r.field != field else { return }
        noteTextPaste(text)          // (several lines from outside are local context, as a paste of them is)
        field = r.field
        linkDraftAt = ProcessInfo.processInfo.systemUptime
        focus(.input)
    }
}

extension QuickChat {
    /// Opens the bar for a cl-quick:// URL: on the matched profile when no chat is under way (as a click on it in the menu
    /// bar menu does), else as it is, with a quiet line if the URL named another profile. A folder no profile uses opens
    /// the default profile (or the chat under way), with a quiet line over the field. An ask URL then adds its text to the
    /// field as a draft. Nothing else comes of a URL.
    func handle(openURL url: URL) {
        guard let r = QCOpenURL.profileID(for: url, profiles: store.profiles, home: NSHomeDirectory()) else { return }
        model.leaveEnded()          // a chat that ended is gone (open() does the same), so it is not "under way"
        let underway = model.isWindow || model.busy || !model.field.isEmpty || !model.images.isEmpty || !model.files.isEmpty || model.preparing != 0
        // with something under way the bar opens on the chat's own profile (a bare open() would go to the default one and
        // start a new chat there, dropping a draft); with nothing under way a bare open() is the default profile
        let keep = underway ? model.target?.profileID : nil
        switch QCOpenURL.action(r, current: model.target?.profileID, underway: underway, isDisabled: model.isDisabled) {
        case .open(let id): open(profile: id ?? keep)
        case .openSaying(let line):
            open(profile: keep)
            if let name = model.target?.name { model.say(String(format: line, name)) }
        }
        if let text = QCOpenURL.draftText(for: url) { model.addDraft(text) }
    }
}
