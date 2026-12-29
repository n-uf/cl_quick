// The UI module (Modules/quick_ui): how a share of a limit looks, wherever one is drawn (the bar's indicator and its card, the menu's block,
// the settings' bars): ProfileCore says what holds (its Level and ProfileDisplay), cl_ui has the colours (LevelInk). Values only.

import AppKit
import ProfileCore
import SwiftUI
import cl_ui

extension LevelTone {
    /// ProfileCore's level as the look draws it: none (no number, or old numbers) is grey.
    public init(_ level: Level) {
        switch level {
        case .none: self = .grey
        case .green: self = .green
        case .amber: self = .amber
        case .red: self = .red
        case .crimson: self = .crimson
        }
    }
    /// The tone of one of twelve segments (0 = first): six green, three amber, two red, the last crimson.
    static func segment(_ i: Int) -> LevelTone { i < 6 ? .green : i < 9 ? .amber : i < 11 ? .red : .crimson }
}

/// The level colours are cl_ui's `LevelInk`; which one a share takes is ProfileCore's one level rule (Level.of).
extension LevelInk {
    /// A level's colour: grey for none (no number, or old numbers).
    public static func color(_ level: Level) -> NSColor { color(LevelTone(level)) }
    public static func color(_ p: Double?, stale: Bool) -> NSColor { color(Level.of(p, stale: stale)) }
    /// One of twelve segments (0 = first): six green, three amber, two red, the last crimson.
    public static func segment(_ i: Int) -> NSColor { color(LevelTone.segment(i)) }
}

/// A share as it is drawn and said.
public enum QCShareLook {
    /// A share's colour (never grey: for numbers that are the account's now).
    public static func color(_ p: Double?) -> Color { Color(nsColor: LevelInk.color(p, stale: false)) }
    /// "62%", or "–" for one that isn't known.
    public static func pct(_ p: Double?) -> String { p.map { "\(Int($0.rounded()))%" } ?? "–" }
}

extension HeldBack.Window {
    /// The window's id as the views and their marks name it: "5h", "wk"; "any" when Claude Code refused but neither
    /// window is known to be the full one (both reported below 100%, or no numbers): then no window is drawn full, only
    /// the account is held back.
    public var id: String {
        switch self {
        case .fiveHour: return "5h"
        case .week: return "wk"
        case .any: return "any"
        }
    }
}

extension ProfileDisplay {
    /// A window's number as it shows now ("5h", "wk"; nil: not known, or not shown).
    public func number(_ id: String) -> Double? { id == "5h" ? usage?.fiveHour : usage?.weekly }

    /// What holds the account back, when it is this window.
    public func held(_ id: String) -> HeldBack? { heldBack.flatMap { $0.window.id == id ? $0 : nil } }

    /// A window's share as drawn: 100 for the one that holds the account back, else its number.
    public func share(_ id: String) -> Double? { held(id) != nil ? 100 : number(id) }

    /// When a window resets: the end of what holds it back, else its number's reset.
    public func resets(_ id: String) -> Date? { held(id)?.resets ?? (id == "5h" ? usage?.fiveHourResets : usage?.weeklyResets) }

    /// The window closest to full: the one that holds the account back, else the higher share, the 5-hour window on a
    /// tie; nil while neither is known. What the bar's indicator and the profile's dot show, so neither reads as "plenty
    /// left" while the other window is nearly full. A refusal that names no window marks none full (the fuller share
    /// shows as it is).
    public var binding: (id: String, p: Double)? {
        if let h = heldBack, h.window != .any { return (h.window.id, 100) }
        switch (usage?.fiveHour, usage?.weekly) {
        case let (a?, b?): return a >= b ? ("5h", a) : ("wk", b)
        case let (a?, nil): return ("5h", a)
        case let (nil, b?): return ("wk", b)
        default: return nil
        }
    }
}
