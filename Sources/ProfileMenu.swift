// ProfileMenu: the profile picker's menu (the bar's and the window's row, quick_ui's QCControls, asks for it). Its rows are quick_ui's
// (QCProfileMenuRow) and cl_kit's (MenuRows), the same as the menu bar's menu.

import AppKit
import ClaudeAuth
import ProfileCore
import cl_ui
import quick_ui

/// The profile menu: macOS's own, at the pointer. A heading, the profiles (a dot in the level's colour, the week and its
/// reset in grey under the name, and the address of its account in use, blurred until a click on it: a row of
/// its own, QCProfileMenuRow), under each its standby accounts (cl_kit's MenuAccountRowView, "<address> · standby", Switch… at the
/// right) and Add an account… (MenuAccountRow.add), the same rows and flow as the menu bar's menu (QCStatusMenu); then a
/// line and Settings for the chat's profile, Add a profile…. No footer: what it used to say is the picker's tooltip.
enum QCMenu {
    struct Item {
        let title: String
        let detail: String
        var dot: NSColor? = nil
        var on = false
        /// A profile's row (QCProfileMenuRow), with the address of its account in use, if one is known.
        var profileRow = false
        var address: String? = nil
        let action: () -> Void
        /// Items of the profile's group, after its row: its standby accounts and Add an account….
        var after: [NSMenuItem] = []
        /// A grey word after the title of an item after the line ("Show").
        var hint: String? = nil
    }

    /// The words of the row that brings a hidden waiting note back.
    static let waitingTitle = "Waiting for the sign-in…", showHint = "Show"

    private final class Handler: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func fire() { run() }
    }

    /// The profile menu for the profiles the picker offers; `address` gives a profile's account in use (never a standby
    /// one's). Under a profile's row, in its group: a row for each of its `standby` accounts (when `switchTo` is given:
    /// QCStatusMenu.standbyItem, so the click goes through the menu bar's guard) and Add an account… (when `addAccount`
    /// is given: QCStatusMenu.addAccountItem); both off while a switch is waited for on the profile (`switching`).
    /// After the line: Settings for the chat's profile (`settings`: its name and what opens it), then Add a profile….
    static func profiles(_ list: [(Profile, QuickChatLevel?)], on: String?, address: (Profile) -> String?,
                         settings: (name: String, open: () -> Void)? = nil,
                         standby: (Profile) -> [KnownAccount] = { _ in [] }, switching: (Profile) -> Bool = { _ in false },
                         switchTo: ((Profile, KnownAccount) -> Void)? = nil, addAccount: ((Profile) -> Void)? = nil,
                         showWaiting: (() -> Void)? = nil,
                         pick: @escaping (String) -> Void, add: @escaping () -> Void) -> NSMenu {
        var actions: [Item] = []
        // the chat's waiting note is hidden: a row that brings it back (`showWaiting`), first after the line
        if let show = showWaiting { actions.append(Item(title: waitingTitle, detail: "", action: show, hint: showHint)) }
        if let s = settings { actions.append(Item(title: "Settings for \(s.name)…", detail: "", action: s.open)) }
        actions.append(Item(title: "Add a profile…", detail: "", action: add))
        return build(header: "Profile", items: list.map { p, l in
            var it = Item(title: p.name, detail: weekWords(l), dot: LevelInk.color(l?.current().binding?.p, stale: false),
                          on: p.id == on, profileRow: true, address: address(p)) { pick(p.id) }
            let waiting = switching(p)
            if let switchTo {
                it.after += standby(p).map { QCStatusMenu.standbyItem(p, $0, waiting: waiting, columns: .chat, switchTo: switchTo).0 }
            }
            if let addAccount { it.after.append(QCStatusMenu.addAccountItem(p, waiting: waiting, columns: .chat, add: addAccount).0) }
            return it
        }, actions: actions)
    }

    /// "week 67%, resets Sun 13:00", "week full until Thu 09:00", "no numbers yet".
    static func weekWords(_ l: QuickChatLevel?) -> String {
        guard let d = l?.current() else { return "no numbers yet" }
        if let f = d.heldBack { return "\(f.name) full" + (f.resets.map { " until \(TimeWords.when($0))" } ?? "") }
        guard let w = d.number("wk") else { return "no numbers yet" }
        return "week \(Int(w.rounded()))%" + (d.usage?.weeklyResets.map { ", resets \(TimeWords.when($0))" } ?? "")
    }

    static func build(header: String, items: [Item], actions: [Item]) -> NSMenu {
        let m = NSMenu(); m.autoenablesItems = false
        if #available(macOS 14, *) { m.addItem(.sectionHeader(title: header)) }
        else { let h = NSMenuItem(title: header, action: nil, keyEquivalent: ""); h.isEnabled = false; m.addItem(h) }
        for it in items {
            let i = item(it)
            i.state = it.on ? .on : .off
            if let c = it.dot { i.image = dot(c) }
            if #available(macOS 15, *) {
                i.subtitle = it.detail         // under the name: the menu stays narrow
            } else {
                // the subtitle shows from macOS 15 on (14.4 has the property but doesn't show it with an attributed title,
                // and 13 lacks it): before that, the words in grey after the name
                let s = NSMutableAttributedString(string: it.title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
                s.append(NSAttributedString(string: "   " + it.detail, attributes: [
                    .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor]))
                i.attributedTitle = s
            }
            if it.profileRow {
                // the row draws itself (the title, dot and state above stay for VoiceOver and the menu's type-ahead)
                i.view = QCProfileMenuRow(title: it.title, detail: it.detail, dot: it.dot, on: it.on, address: it.address, pick: it.action)
            }
            m.addItem(i)
            it.after.forEach(m.addItem)
        }
        // the profile rows, and the standby and Add an account… rows under them, all as wide as the widest (the menu then
        // widens them with itself)
        let views = m.items.compactMap(\.view)
        let w = views.map(\.frame.width).max() ?? 0
        for v in views { v.setFrameSize(NSSize(width: w, height: v is QCProfileMenuRow ? QCProfileMenuRow.height : v.frame.height)) }
        if !actions.isEmpty { m.addItem(.separator()) }
        for a in actions {
            let i = item(a)
            if let h = a.hint {
                let s = NSMutableAttributedString(string: a.title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
                s.append(NSAttributedString(string: "   " + h, attributes: [.font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor]))
                i.attributedTitle = s
            }
            m.addItem(i)
        }
        return m
    }

    /// The chat's own: the profiles with their weeks and in-use addresses, each with its standby accounts and Add an account… under it
    /// (as in the menu bar's menu: the same switch, the same question), then Settings for the chat's profile (Settings opens on it and
    /// the chat steps aside: hidden, not closed, the shortcut brings it back as it was) and Add a profile… (so a single profile still
    /// has something to offer).
    static func popProfiles(_ model: QuickChatModel) {
        pop(profiles(model.pickable(), on: model.target?.profileID,
                     address: { ProfileStore.shared.inUse($0)?.email }, settings: settingsItem(model),
                     standby: { ProfileStore.shared.standby($0) },
                     switching: { AccountSwitcher.shared.waiting[$0.id] != nil },
                     switchTo: { [weak model] p, a in model?.switchProfile(p, a) },
                     addAccount: { [weak model] p in model?.openAddAccount(p.id); model?.hide() },
                     showWaiting: model.waitingHidden ? { [weak model] in model?.showSwitchNote() } : nil,
                     pick: { model.pickProfile($0) }, add: { model.openSettings(SettingsWindow.addPage); model.hide() }))
    }

    /// The menu's "Settings for Main…": Settings on the chat's profile, and the chat hidden. None without a profile.
    static func settingsItem(_ model: QuickChatModel) -> (name: String, open: () -> Void)? {
        model.target.map { t in (name: t.name, open: { [weak model] in model?.openSettings(t.profileID); model?.hide() }) }
    }

    static func pop(_ m: NSMenu) { m.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }

    private static func item(_ it: Item) -> NSMenuItem {
        let handler = Handler(it.action)
        let i = NSMenuItem(title: it.title, action: #selector(Handler.fire), keyEquivalent: "")
        i.target = handler
        i.representedObject = handler      // the menu item keeps its handler alive
        return i
    }

    /// An 8 pt dot in a 12 pt square, drawn once per menu.
    private static func dot(_ c: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
            c.setFill()
            NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: 8, height: 8)).fill()
            return true
        }
    }
}
