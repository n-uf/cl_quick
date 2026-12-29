// cl_quick: a floating Claude chat on a shortcut, answered by your own Claude Code on the profile you pick, on that
// profile's account in use, counting against its limits. A small menu bar app with no Dock icon (LSUIElement), its own
// login item, and one `claude` at a time.
//
// Command line: --version. The pictures of the app with sample data (--render-…) are drawn by cl_quick_render, a program of its
// own that never ships (Tools/render/, built by scripts/build-render.sh); here they are refused, so a script that still asks the
// app for one gets a word and a status instead of a second cl_quick starting.

import AppKit
import Combine
import SafeNet

let args = CommandLine.arguments

if args.count >= 2, args[1] == "--version" {
    print(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")
    exit(0)
}

if args.count >= 2, args[1].hasPrefix("--render-") {
    FileHandle.standardError.write(Data("cl_quick draws no pictures: build cl_quick_render (scripts/build-render.sh) and ask that.\n".utf8))
    exit(64)
}

// Before AppKit starts: the system's shared URL cache keeps nothing, and the request database an earlier version may have left
// under either bundle id goes.
SafeNet.hardenProcessCaches(bundleIDs: Array(Set([Bundle.main.bundleIdentifier, "local.n-uf.cl-quick"].compactMap { $0 })))

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem?
    /// The icon's fill: the default profile's usage (StatusIcon.swift).
    private var icon: QCStatusIcon?
    private let chat = QuickChat.shared
    /// The profiles changing: "Waiting on you" follows them (WaitingModel).
    private var waitingWatch: AnyCancellable?
    /// An account changed: the shared readings are looked at again.
    private var accountWatch: NSObjectProtocol?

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
        WaitingModel.shared.start(profiles: store.profiles.map { WaitingProfile($0) })
        waitingWatch = store.$profiles.dropFirst().sink { WaitingModel.shared.profilesChanged($0.map { WaitingProfile($0) }) }
        let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // the bubble fills with the default profile's fuller limit (amber from 80%, crimson when full)
        // the readings this Mac's usage programs share are looked at again when one of them wrote some, when an account changes and
        // with the icon
        let shared = SharedUsage.shared
        let look = { shared.look(store); QCBackgroundReader.shared.reschedule() }
        shared.follow(store)
        accountWatch = NotificationCenter.default.addObserver(forName: AccountSwitcher.changed, object: nil, queue: .main) { _ in look() }
        icon = QCStatusIcon(button: it.button, look: look) { [chat] in store.profiles.inUse(chat.settings.defaultProfile) }
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        it.menu = menu
        item = it
        AppUpdates.shared.start()    // a newer release: a line in the menu (nothing at all while Updates is off)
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
        SharedUsage.shared.look(store)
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
        if let all = QCStatusMenu.allDisabledItem(store.profiles, open: { SettingsWindow.shared.show(profile: $0) }) { menu.addItem(all) }
        if !store.profiles.isEmpty { menu.addItem(.separator()) }
        if let u = AppUpdates.shared.available {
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
