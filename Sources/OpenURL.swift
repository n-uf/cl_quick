// Opening cl_quick from other apps: cl-quick://chat?folder=<percent-encoded absolute Claude Code folder> (or just
// cl-quick://chat), and cl-quick://ask?text=<percent-encoded text>[&folder=…], which is the same plus the text as a draft in
// the field. A URL can come from any web page or app, so it can only pick among the existing profiles, open the bar and
// (ask) add a draft after what is in the field: it never sends a message (no draft is added while a send waits, and a
// Return just after one is ignored), touches an attachment, changes a profile's settings or a setting, starts a sign-in,
// or reads the folder it names. The folder is matched on strings alone, after canonicalising;
// nothing of it is logged.

import Foundation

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

    /// A text the field can show as it is. Kept: newline and tab, the zero width joiner and non-joiner (emoji and some
    /// scripts need them), one variation selector right after a base scalar. A return (alone or before its newline) and
    /// U+2028/2029 become a newline. Dropped: other control characters, the other format characters (bidi overrides, zero
    /// width spaces, tags U+E0000–E007F), variation selectors U+E0100–E01EF, private use and unassigned scalars, marks past
    /// `maxMarks` on one base.
    static func clean(_ raw: String) -> String {
        var out = String.UnicodeScalarView()
        var n = 0, marks = 0
        var prev: Unicode.Scalar?, selector = false, skipLF = false
        for s in raw.unicodeScalars {
            if n >= maxScalars { break }
            if skipLF { skipLF = false; if s == "\n" { continue } }
            var u = s
            if s == "\r" { u = "\n"; skipLF = true } else if s.value == 0x2028 || s.value == 0x2029 { u = "\n" }
            if u == "\n" || u == "\t" { out.append(u); n += 1; marks = 0; selector = false; prev = nil; continue }
            let cat = u.properties.generalCategory
            switch cat {
            case .control, .privateUse, .unassigned: continue
            case .format where u.value != 0x200C && u.value != 0x200D: continue
            default: break
            }
            if (0xE0000...0xE007F).contains(u.value) || (0xE0100...0xE01EF).contains(u.value) { continue }
            if (0xFE00...0xFE0F).contains(u.value) {
                guard let p = prev, !selector, isBase(p) else { continue }
                selector = true; out.append(u); n += 1
                continue
            }
            selector = false
            if cat == .nonspacingMark || cat == .spacingMark || cat == .enclosingMark {
                marks += 1
                if marks > maxMarks { continue }
            } else { marks = 0 }
            out.append(u); n += 1; prev = u
        }
        return String(out)
    }

    /// A scalar a variation selector may follow: a letter, number, punctuation or symbol.
    private static func isBase(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber,
             .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation, .finalPunctuation, .otherPunctuation,
             .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol: return true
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

    static func action(_ r: (id: String?, unmatched: Bool), current: String?, underway: Bool) -> Action {
        if r.unmatched { return .openSaying(unmatchedLine) }
        guard let id = r.id else { return .open(profile: nil) }
        return !underway || id == current ? .open(profile: id) : .openSaying(underwayLine)
    }
}

extension QuickChatModel {
    /// No send is waiting that a draft would ride on: one for attachments still being read (`sendWhenReady`) or one for
    /// an account switch (it resends what the field holds).
    var takesLinkDraft: Bool { !sendWhenReady && !switchWaiting }

    /// A Return just after a link's draft is ignored, so a page can't ride the user's typing into a send.
    var linkDraftHoldsReturn: Bool { linkDraftAt.map { Date().timeIntervalSince($0) < 1 } ?? false }

    /// An ask URL's text: Dictation stops, then the text goes into the field after what is there, the keyboard on it. With
    /// a send waiting it isn't added, and a line says so. Never sends.
    func addDraft(_ text: String) {
        if dictation != .off { dictate(false) }
        guard takesLinkDraft else { dictationNote = QCOpenURL.waitingLine; return }
        let r = QCOpenURL.draft(text, after: field)
        if r.cut { dictationNote = QCOpenURL.capNote }
        else if dictationNote == QCOpenURL.capNote || dictationNote == QCOpenURL.waitingLine { dictationNote = nil }
        guard r.field != field else { return }
        field = r.field
        linkDraftAt = Date()
        focusTick += 1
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
        switch QCOpenURL.action(r, current: model.target?.profileID, underway: underway) {
        case .open(let id): open(profile: id ?? keep)
        case .openSaying(let line):
            open(profile: keep)
            if let name = model.target?.name { model.say(String(format: line, name)) }
        }
        if let text = QCOpenURL.draftText(for: url) { model.addDraft(text) }
    }
}
