// cl_quick: a floating Claude chat on a shortcut, answered by your own Claude Code on the profile you pick, on that
// profile's account in use, counting against its limits. A small menu bar app with no Dock icon (LSUIElement), its own
// login item, and one `claude` at a time.
//
// Command line, for checking:
//   --render-quick-chat OUT.png STATE   the bar or the chat window with sample data (bar, typing, notinstalled,
//                                       streaming, reading, searching (the line while a web tool runs), answer, failed,
//                                       page, page-tall, page-code, page-still (an html block's page in place, drawn
//                                       from still pictures made off screen; a tall one scrolled; ```html code),
//                                       notsigned, thinking, full, level95; with accounts:
//                                       switch (a full week with Switch to…), switching (waiting for the sign-in),
//                                       wrong, wrong-also (another account signed in; also in use on Work),
//                                       timedout (no sign-in in 10 minutes), declined, unverified,
//                                       switched (the new chat's first line); incognito: ended-idle, ended-stopped,
//                                       ended-failed, ended-closed (the line under a chat that ended)); the model and
//                                       thinking controls: models3, models2 (three or two families), haiku (levels it
//                                       doesn't take), tint-fable, tint-extra, tint-max, tint-fablemax, hover-m0…m3 and
//                                       hover-t0…t5 (the pointer on a bar), hover-mprev, hover-mnext, hover-tprev,
//                                       hover-tnext (on a label's half), keys (the keys list open); the bar's usage:
//                                       usage-5h, usage-wk, usage-full, usage-no5h, and the indicator alone at twice
//                                       the size: indicator-5h, indicator-wk, indicator-no5h, indicator-full.
//                                       QC_RENDER_BUSY=1 draws it over a busy page of text; the profile menu:
//                                       profilemenu (addresses blurred), profilemenu-address (the pointer on Main's),
//                                       profilemenu-copied, profilemenu-highlight, and with each profile's standby
//                                       accounts and Add an account…: profilemenu-accounts, -accounts-lit,
//                                       -accounts-waiting (a switch waited for, the hidden note's Show row); the waiting
//                                       note: switching, switching-hidden (its × pressed: the picker's lamp waits),
//                                       switching-stale; the mic button: dictating, dictation-starting, dictation-off;
//                                       the camera key without Screen Recording permission: noscreenaccess (in the bar),
//                                       noscreenaccess-chat (over a chat window's field), noscreenaccess-profile (beside
//                                       the no-profile notice), noscreenaccess-stillrefused (Verify found it refused:
//                                       the muted line and Reopen cl_quick), noscreenaccess-onreopen, noscreenaccess-reopenchat (a chat under way),
//                                       noscreenaccess-reopenfailed, noscreenaccess-checking, noscreenaccess-reopening, noscreenaccess-on (Verify
//                                       found it on)
//   --render-settings OUT.png PAGE      the settings window with sample profiles: a profile (profile, accounts-one,
//                                       accounts-two, accounts-switching, accounts-wrong, accounts-wrong-also,
//                                       accounts-timedout, accounts-declined, accounts-unverified, accounts-failed,
//                                       accounts-again, accounts-stopped, accounts-signedout, accounts-signing,
//                                       accounts-other, accounts-forget; Add an account…, no address: accounts-adding (the
//                                       sign-in under way), accounts-added (a new account), accounts-back (one that was on
//                                       standby), accounts-added-also (one in use on another profile too), accounts-same
//                                       (the browser signed in as the account in use)), a profile's API key card (api-key, api-key-refused,
//                                       api-key-set, api-key-always, api-key-failed, api-key-remove-failed), Add a profile (add, first, add-refused,
//                                       add-empty) and General (general, general-clash, general-off,
//                                       general-recording, general-taken, general-nbsp (⌥Space and its note), general-kept
//                                       (a ⌃Space kept from an older version, as Other…), general-fable, general-haiku,
//                                       general-nolist, general-noweb: the APP sub-page), and General ▸ CHAT with the
//                                       Instructions box in sample text (chat: the empty box;
//                                       chat-custom: the example text, the box scrolled to Custom; chat-builtin: scrolled
//                                       to Built in; chat-noweb, chat-builtin-noweb: the same with Links and search off,
//                                       so the other built-in text; chat-near: 962 characters; chat-limit: 1,000), and
//                                       General ▸ SPEECH (speech; speech-voice-off, speech-voice-ru, speech-voice-mic,
//                                       speech-voice-none, speech-voice-uk, speech-voice-gb, and speech-voice-uk-narrow /
//                                       speech-voice-gb-narrow)
//   --render-menu OUT.png STATE [dark]  the menu bar menu's profile blocks in a drawn menu, light or dark (STATE: menu,
//                                       address (a click on the first profile's address), full, one, signedout,
//                                       reading, lastknown (3 h old numbers, hatched, while read again / after), recent
//                                       (12 min old), old43 (43 min old), oldday (a day old), oldfull (a full week 2 h old);
//                                       with standby rows: standby, standby-lit, standby-clicked, standby-waiting, standby2; with Add an
//                                       account… after them: add, add-lit, add-waiting, add2; reset: the week at 88% with
//                                       Use a week reset… under the bars)
//   --render-icon OUT.png               the menu bar icon at each fill (none, 12%, 46%, 68%, 88%, full with its
//                                       countdown) on a dark and a light menu bar, twice the size
//   --version

import AppKit
import Combine
import SwiftUI

let args = CommandLine.arguments

if args.count >= 2, args[1] == "--version" {
    print(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")
    exit(0)
}

if args.count >= 4, args[1] == "--render-quick-chat" {
    Files.readOnly = true
    if #available(macOS 14, *) { MainActor.assumeIsolated { QuickChatRender.write(to: args[2], state: args[3]) } }
    exit(0)
}

if args.count >= 4, args[1] == "--render-settings" {
    Files.readOnly = true
    if #available(macOS 14, *) { MainActor.assumeIsolated { SettingsRender.write(to: args[2], page: args[3]) } }
    exit(0)
}

if args.count >= 4, args[1] == "--render-menu" {
    Files.readOnly = true
    QCMenuRender.write(to: args[2], state: args[3], dark: args.count >= 5 && args[4] == "dark")
    exit(0)
}

if args.count >= 3, args[1] == "--render-icon" {
    Files.readOnly = true
    QCStatusIconRender.write(to: args[2])
    exit(0)
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem?
    /// The icon's fill: the default profile's usage (StatusIcon.swift).
    private var icon: QCStatusIcon?
    private let chat = QuickChat.shared
    /// The profiles changing: "Waiting on you" follows them (WaitingModel).
    private var waitingWatch: AnyCancellable?
    /// Another usage program wrote a reading; an account changed: the shared readings are looked at again.
    private var sharedWatch: NSObjectProtocol?, accountWatch: NSObjectProtocol?

    /// Before launch ends, so a Services request that launched the app finds its provider (Sources/Service.swift).
    func applicationWillFinishLaunching(_ note: Notification) {
        QCServiceProvider.register()
        // cl-quick:// URLs (Sources/OpenURL.swift): the Apple event is what a launch by URL delivers first, so it is
        // handled from here, and one that comes before chat.start() has run waits in `pendingURLs`
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURLEvent(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    /// URLs that arrived before the chat started; handled, in order, once it has.
    private var pendingURLs: [URL] = []
    private var chatStarted = false

    @objc private func handleURLEvent(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let s = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue, let url = URL(string: s) else { return }
        if chatStarted { chat.handle(openURL: url) } else { pendingURLs = [url] }      // before launch ends only the latest counts
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // the private folders' leftovers go once this copy is alone: after "Reopen cl_quick" the old copy may still be quitting
        // with a picture's folder in use (at once when there is no other copy). Not alone after the wait: no sweep this time
        // (the next launch that is alone does it)
        QCInstances.whenAlone { alone in
            guard alone else { return }
            QCHTMLPreview.sweepStaleFolders()
            QCScreenshot.sweepStale()
        }
        // the first run: the Claude Code folders found become profiles, and cl_audit's quick chat settings come along
        let store = ProfileStore.shared
        var s = chat.settings
        let firstRun = !store.hasProfiles && !FileManager.default.fileExists(atPath: Files.profiles.path)
        if firstRun { store.adoptFound() }
        if !s.importedFromAudit {
            s.importFromAuditOnce()
            chat.settingsChanged(s)
        }
        chat.openSettings = { id in SettingsWindow.shared.show(profile: id) }
        chat.openAddAccount = { id in SettingsWindow.shared.show(profile: id, addAccount: true) }
        // the API keys' own Keychain entry (APIKeyStore.swift): only the running app installs it, so no check ever reaches
        // the Keychain; what it looks at here is which profiles have a key (the masked stand-in, never a key)
        APIKeys.shared.use(KeychainAPIKeyStore(), forProfiles: store.profiles.map(\.id))
        chat.start()
        // "Waiting on you": for each profile that has it on, the sessions that wait for you and the permission requests (the
        // listener runs only while a profile's switch is on, and the app runs)
        func waitingProfiles(_ list: [Profile]) -> [WaitingProfile] {
            list.map { WaitingProfile(id: $0.id, name: $0.name, folder: $0.path, isDefault: $0.isDefaultFolder) }
        }
        WaitingModel.shared.start(profiles: waitingProfiles(store.profiles))
        waitingWatch = store.$profiles.dropFirst().sink { WaitingModel.shared.profilesChanged(waitingProfiles($0)) }
        let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // the bubble fills with the default profile's fuller limit (amber from 80%, crimson when full)
        // the readings this Mac's usage programs share: cl_quick tells the others when it wrote one (only the running app does), and
        // looks again when one of them did, when an account changes and with the icon
        let exchange = UsageExchange.shared
        exchange.tell = UsageExchange.post
        let look = { exchange.look(store) }
        sharedWatch = DistributedNotificationCenter.default().addObserver(forName: UsageExchange.changed, object: nil, queue: .main) { _ in look() }
        accountWatch = NotificationCenter.default.addObserver(forName: AccountSwitcher.changed, object: nil, queue: .main) { _ in look() }
        icon = QCStatusIcon(button: it.button, look: look) { [chat] in store.profile(chat.settings.defaultProfile) ?? store.profiles.first }
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        it.menu = menu
        item = it
        UpdateChecker.shared.start()    // a newer release: a line in the menu (nothing at all while Updates is off)
        // usage read in the background every 13 minutes (first look a minute from now), so the icon's numbers stay under 15
        // minutes old; only here: no picture and no check starts it (BackgroundReads.swift)
        QCBackgroundReader.shared.start()
        if firstRun { SettingsWindow.shared.show(profile: nil, firstRun: true) }
        chatStarted = true              // the cl-quick:// URLs that launched the app, now the chat is ready for them
        let waiting = pendingURLs
        pendingURLs = []
        waiting.forEach { chat.handle(openURL: $0) }
    }

    func applicationWillTerminate(_ note: Notification) {
        QCBackgroundReader.shared.stop()               // no new read; one under way ends as a menu-started one does when the app quits
        AccountSwitcher.shared.stopForQuit()          // a sign-in under way: its login and its window end with cl_quick
        WaitingModel.shared.stop()          // no one listens from here on: Claude Code's own prompt stays
        chat.shutdown()
    }

    /// The menu: Quick chat with its shortcut, each profile's week as last reported, Settings… and Quit.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let open = NSMenuItem(title: "Quick chat", action: #selector(openChat), keyEquivalent: "")
        open.target = self
        if chat.settings.shortcutOn, chat.shortcutState == "on" {
            open.attributedTitle = NSAttributedString(string: "Quick chat   \(chat.settings.shortcut.title)")
        }
        menu.addItem(open)
        menu.addItem(.separator())
        let store = ProfileStore.shared
        store.noteAccounts()
        store.reload()          // off the main thread; the next look at the menu has what changed
        // numbers older than a few minutes are asked for, in the background: first, so their blocks say "Reading now…"
        // (cl_audit's numbers of the same account, where newer, are what the store has already or has a moment later)
        UsageExchange.shared.look(store)
        let refresher = QCMenuUsageRefresher.shared
        refresher.refresh(store: store)
        icon?.update()
        // each profile: its name, the account in use, and that account's two limits (MenuUsage.swift); a click opens the chat on it
        // (a profile's standby accounts are rows under its block: a click asks the same question and sign-in as Settings' Switch…;
        // after them Add an account…, which opens Settings on the profile with its sign-in under way)
        QCStatusMenu.items(QCStatusMenu.infos(store), live: { QCStatusMenu.info($0, store) }, reading: { refresher.reading($0.id) },
                           failed: { refresher.failure(of: $0, store: store)?.at },
                           why: { refresher.failure(of: $0, store: store)?.why ?? .other },
                           switching: { AccountSwitcher.shared.waiting[$0.id] != nil },
                           switchTo: { p, a in AccountSwitcher.shared.confirmAndSwitch(p, key: a.key, email: a.email, origin: .settings) },
                           addAccount: { p in SettingsWindow.shared.show(profile: p.id, addAccount: true) },
                           useReset: { p in QCLimitReset.open(p) },
                           pick: { [chat = self.chat] id in chat.open(profile: id) })
            .forEach(menu.addItem)
        if !store.profiles.isEmpty { menu.addItem(.separator()) }
        if let u = UpdateChecker.shared.available {
            let up = NSMenuItem(title: "Update available: \(u.version)", action: #selector(openUpdate(_:)), keyEquivalent: "")
            up.target = self; up.representedObject = u.page
            menu.addItem(up)
        }
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(NSMenuItem(title: "Quit cl_quick", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func openChat() { chat.open() }
    @objc private func openUpdate(_ sender: NSMenuItem) { if let u = sender.representedObject as? URL { NSWorkspace.shared.open(u) } }
    @objc private func openSettings() { SettingsWindow.shared.show(profile: nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
