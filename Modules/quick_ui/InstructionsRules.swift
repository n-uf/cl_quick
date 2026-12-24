// The UI module (Modules/quick_ui): the rules of the Custom instructions box (InstructionsBox.swift) as plain functions, checked in
// Checks/run.sh: how much the user may write, what an edit may change, the box's two parts, where it scrolls to and what the counter
// says. (What a chat's `claude` is told with them is the app's: QuickChatInstructions.appended, Sources/Engine.swift.)

import Foundation

public enum QuickChatInstructions {
    /// The box takes this many characters (about 150 words, roughly 250 tokens in every chat).
    public static let limit = 1000
    /// The counter turns amber from here, and red at the limit.
    static let nearLimit = 900

    /// At most `limit` characters (typing and pasting never get past it; a settings file edited by hand is cut too).
    public static func clamp(_ s: String) -> String { s.count <= limit ? s : String(s.prefix(limit)) }

    /// What a typed or pasted `replacement` may be, so that replacing `range` of `current` leaves at most `limit`
    /// characters: all of it while it fits, else its first characters that do, and nothing when the box is full (a
    /// replacement that only deletes always goes through).
    static func fit(_ replacement: String, replacing range: NSRange, in current: String, limit: Int = QuickChatInstructions.limit) -> String {
        let whole = current as NSString
        guard range.location != NSNotFound, NSMaxRange(range) <= whole.length else { return "" }
        let room = max(0, limit - (current.count - whole.substring(with: range).count))
        return replacement.count <= room ? replacement : String(replacement.prefix(room))
    }

    /// What an edit of the box does when its first `protected` characters are the built-in text (read-only, shown above
    /// the user's own): the edit as it is, a changed one, or nothing. An edit never changes the built-in part; one that
    /// reaches into it from the user's part (select all, then type) only replaces the user's part; the 1,000-character
    /// limit counts the user's part alone, a paste included. `full` is the box's whole text.
    enum Edit: Equatable {
        case allow
        case reject
        /// Replace this range (of the whole text, all of it in the user's part) with this text instead.
        case replace(NSRange, String)
    }
    static func edit(_ replacement: String, replacing range: NSRange, in full: String, protected: Int,
                     limit: Int = QuickChatInstructions.limit) -> Edit {
        let whole = full as NSString
        guard protected >= 0, protected <= whole.length, range.location != NSNotFound, NSMaxRange(range) <= whole.length else { return .reject }
        // wholly inside the built-in part, or ending where the user's begins (a backspace at its start): nothing
        if range.location < protected, NSMaxRange(range) <= protected { return .reject }
        let aimed = range.location < protected ? NSRange(location: protected, length: NSMaxRange(range) - protected) : range
        let user = whole.substring(from: protected)
        let fit = Self.fit(replacement, replacing: NSRange(location: aimed.location - protected, length: aimed.length), in: user, limit: limit)
        if aimed == range, fit == replacement { return .allow }
        if fit.isEmpty, aimed.length == 0 { return .reject }
        return .replace(aimed, fit)
    }

    /// The box's two parts, as its jump links name them: the built-in text first, then the user's own ("Custom").
    public enum Part: Equatable { case builtIn, custom }

    /// The part in view (the one whose link is lit while scrolling): Custom once the hairline between the parts has come
    /// into the top quarter of the viewport (or past it), Built in before that. `offset` is how far the box is scrolled,
    /// `viewport` its height, `divider` where the hairline is in the text.
    static func part(offset: CGFloat, viewport: CGFloat, divider: CGFloat) -> Part {
        offset + viewport / 4 >= divider ? .custom : .builtIn
    }

    /// Where the box scrolls to for a part: the top for Built in, the hairline (just above it) for Custom, never past
    /// `most` (how far the text can scroll).
    static func scrollTarget(_ part: Part, divider: CGFloat, most: CGFloat) -> CGFloat {
        part == .builtIn ? 0 : min(max(0, divider - 4), max(0, most))
    }

    /// Where a caret may be: not in the built-in part (a selection that only covers it, to copy, is fine).
    static func caret(_ new: NSRange, protected: Int) -> NSRange {
        new.length == 0 && new.location < protected ? NSRange(location: protected, length: 0) : new
    }

    /// The live counter: "0 / 1,000"; at the limit it says so.
    static func counter(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US")
        func shown(_ k: Int) -> String { f.string(from: NSNumber(value: k)) ?? "\(k)" }
        return shown(n) + " / " + shown(limit) + (n >= limit ? " · limit" : "")
    }

    enum Level { case plain, near, full }
    static func level(_ n: Int) -> Level { n >= limit ? .full : n >= nearLimit ? .near : .plain }
}
