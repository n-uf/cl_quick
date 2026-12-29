// SettingsWindow: cl_quick's settings: what the pages show and what their keys do. The window and its pages are drawn by quick_ui
// (SettingsTiles, SettingsProfile, SettingsAdd and SettingsGeneral there), in cl_audit's look, from the values made here:
// General, a tile per profile with its lamp, and the + tile to add one. A profile's page in three layers: its name and folder; its
// accounts (the one in use with its 5 hours and week, standby ones with when they were last in use, Add an account…); how the chat uses it
// (the default, the picker); then Remove. General has three sub-pages, chosen on a track (APP | CHAT | SPEECH) under the
// tiles in the same tray: APP, one grid for the shortcut, Blur addresses, Open at login, Updates (the daily look for a
// newer release) and Diagnostics… (Doctor.swift); CHAT, what new chats start with (the model and thinking, Links and search,
// Instructions); SPEECH, how you talk to the chat (Dictation, Hold to talk, Voice input and its language); then, under all three,
// one strip for cl_quick's own data.

import AddressPrivacy
import AppKit
import Carbon.HIToolbox
import ClaudeAuth
import Combine
import ProfileCore
import Runs
import ServiceManagement
import cl_speech
import cl_ui
import quick_ui

final class SettingsState: ObservableObject {
    @Published var page: SettingsPage = .general {
        // (a remark about a key belongs to the profiles' pages: gone with them)
        didSet { if case .profile = page {} else if keyProblem != nil { keyProblem = nil } }
    }
    @Published var settings = QuickChat.shared.settings
    /// The sub-page of General last shown (APP first; the window remembers it while cl_quick runs). Leaving the shortcut's
    /// page ends a recording.
    @Published var generalTab: GeneralTab = .app { didSet { if generalTab != oldValue { stopRecording() } } }
    /// Folders being signed in (Sign in another account…): the box says so until their sign-in (ClaudeSignIn) has ended.
    @Published var signingIn: Set<String> = []
    @Published var tick = 0
    /// The last Add of an API key that didn't take, in words (kept until the next Add or another page).
    @Published var keyProblem: String?
    /// What General shows of this Mac.
    let facts = GeneralFacts()
    private var switchWatch: NSObjectProtocol?

    init() {
        // a switch of account began, ended or was dropped (the chat's or this window's): the cards are drawn again
        switchWatch = NotificationCenter.default.addObserver(forName: AccountSwitcher.changed, object: nil, queue: .main) { [weak self] _ in
            self?.tick += 1
        }
    }
    deinit { if let switchWatch { NotificationCenter.default.removeObserver(switchWatch) } }

    /// The page a `show` lands on: a profile's card, Add a profile (`SettingsWindow.addPage`) or General; the first run
    /// goes to the first profile found, or Add a profile when none was. `addAccount` starts the profile's Add an account…
    /// sign-in at once (only for a profile that is there to have one): the card shows it under way.
    func open(profile: String?, addAccount: Bool = false, firstProfile: String? = nil, firstRun: Bool = false) {
        page = profile == SettingsWindow.addPage ? .add
            : profile.map(SettingsPage.profile) ?? (firstRun ? (firstProfile.map(SettingsPage.profile) ?? .add) : .general)
        if addAccount, let profile, profile != SettingsWindow.addPage, let p = ProfileStore.shared.profile(profile) { self.addAccount(to: p) }
    }

    /// Add an account…: Claude Code's sign-in at once, no form and no address: whoever signs in in the browser is the account
    /// added, a folder with nobody signed in too (the note says who came in). Nothing while a sign-in is waited for or
    /// starting on the profile (a second click, a start from the menu meanwhile): it would end that one.
    func addAccount(to p: Profile) {
        let switcher = AccountSwitcher.shared
        guard switcher.waiting[p.id] == nil, !switcher.isSigningIn(folder: p.path), !signingIn.contains(expand(p.path)) else { return }
        switcher.addAccount(p, origin: .settings)
    }

    // MARK: Record another…

    /// nil: not recording; .some(nil): listening; .some(keys): what was pressed.
    @Published var recording: QuickChatShortcut?? = nil
    private var monitor: Any?
    /// The settings window: only its own key presses are recorded.
    weak var window: NSWindow?

    func startRecording() {
        stopListening()
        recording = .some(nil)
        QuickChat.shared.pauseShortcut(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, let w = self.window, e.window === w else { return e }
            let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
            if e.keyCode == UInt16(kVK_Escape), mods.isEmpty { self.stopRecording(); return nil }
            self.recording = .some(QuickChatShortcut(event: e))
            return nil
        }
    }

    /// Ends recording, keeping the keys pressed or the old shortcut; the shortcut is registered again either way.
    func stopRecording(keep s: QuickChatShortcut? = nil) {
        guard recording != nil else { return }
        stopListening()
        recording = nil
        if let s { settings.shortcut = s; save() }
        QuickChat.shared.pauseShortcut(false)
    }

    private func stopListening() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Claude Code's sign-in on a folder that has no account to wait for (a signed-out folder, a folder found, a new one):
    /// the folder is "signing in" from when its window opens until the sign-in ends, however it ends (ClaudeSignIn
    /// follows it, 10 minutes at most). `opened` and `couldNotStart` as AccountSwitcher.signIn has them.
    func signIn(folder: String, opened: @escaping () -> Void = {}, couldNotStart: ((String) -> Void)? = nil) {
        let key = expand(folder)
        // the folder's latest sign-in: an earlier one's end (it comes later, after a reload) never takes the newer one's
        // "signing in" away
        let ticket = UUID()
        signInTickets[key] = ticket
        AccountSwitcher.shared.signIn(folder: folder, opened: { [weak self] in
            self?.signingIn.insert(key)
            opened()
        }, couldNotStart: couldNotStart ?? { AccountSwitcher.tell($0) }, ended: { [weak self] _ in
            ProfileStore.shared.noteAccounts()
            guard let self, self.signInTickets[key] == ticket else { return }
            self.signInTickets[key] = nil
            self.signingIn.remove(key)
            self.tick += 1
        })
    }
    private var signInTickets: [String: UUID] = [:]

    // MARK: Diagnostics…

    /// Its sheet is up. The look at this Mac behind it is kept until the sheet has gone from the screen, so it goes with what it showed; then
    /// it goes too, and ends whatever it was still looking at (DiagnosticsRun).
    @Published private(set) var showsDiagnostics = false
    private(set) var diagnostics: DiagnosticsRun?
    private var diagnosticsWatch: AnyCancellable?

    func openDiagnostics(_ run: DiagnosticsRun = DiagnosticsRun()) {
        guard diagnostics == nil else { return }
        diagnostics = run
        diagnosticsWatch = run.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        showsDiagnostics = true
        run.start()
    }
    func closeDiagnostics() { showsDiagnostics = false }
    func diagnosticsGone() { guard !showsDiagnostics else { return }; diagnosticsWatch = nil; diagnostics = nil }

    var diagnosticsActions: DiagnosticsActions {
        var a = DiagnosticsActions()
        a.run = { [weak self] in self?.diagnostics?.start() }
        a.copy = { [weak self] in self?.diagnostics?.copy() ?? false }
        a.save = { [weak self] in self?.diagnostics?.export() }
        a.close = { [weak self] in self?.closeDiagnostics() }
        a.gone = { [weak self] in self?.diagnosticsGone() }
        return a
    }

    func save() { QuickChat.shared.settingsChanged(settings) }

    /// Remove cl_quick data…: the custom instructions this window holds go too. Nothing is saved on the way: the settings
    /// file is moved to the Trash with the rest, and a save would write it again.
    func dataRemoved() { settings.instructions = "" }
}

/// cl_quick has no menu bar of its own, so a window's Edit keys have to be handled by the window, as the chat panel does
/// (QuickChatPanel.performKeyEquivalent): cut, copy, paste, select all, undo and redo go to whatever has the keyboard.
enum QCEditKeys {
    /// The edit action a ⌘ key stands for (⌘X, ⌘C, ⌘V, ⌘A, ⌘Z and ⇧⌘Z), or nil: not an edit key.
    static func action(for e: NSEvent) -> Selector? {
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command), !flags.contains(.control), !flags.contains(.option),
              let key = QuickChatPanel.shortcutLetter(e) else { return nil }
        let shift = flags.contains(.shift)
        switch key {
        case "x" where !shift: return #selector(NSText.cut(_:))
        case "c" where !shift: return #selector(NSText.copy(_:))
        case "v" where !shift: return #selector(NSText.paste(_:))
        case "a" where !shift: return #selector(NSText.selectAll(_:))
        case "z": return shift ? Selector(("redo:")) : Selector(("undo:"))
        default: return nil
        }
    }
}

final class SettingsWindow {
    static let shared = SettingsWindow()
    let state = SettingsState()
    private var window: NSWindow?
    private var lastFrame: NSRect?
    private var windowObservers: [NSObjectProtocol] = []
    /// While a window is open: its chrome follows the face.
    private var faceWatch: AnyCancellable?

    /// What `show(profile:)` takes for Add a profile (the chat's profile menu offers it).
    static let addPage = "+add"

    /// Whether the settings window is currently alive.
    var isOpen: Bool { window != nil }
    /// How many window notification observers are currently registered (0 while closed, 2 while open).
    var observerCount: Int { windowObservers.count }
    /// The last window frame remembered on close so reopening restores its position and size.
    var rememberedFrame: NSRect? { lastFrame }
    /// The live window, if open (nil after close).
    var currentWindow: NSWindow? { window }

    deinit { clearWindowObservers() }

    /// Opens the window (and brings cl_quick forward, as a settings window should) on a profile's card, Add a profile
    /// (`addPage`), or General. `addAccount`: the profile's Add an account… sign-in starts at once (the menus' Add an account…).
    func show(profile: String?, addAccount: Bool = false, firstRun: Bool = false) {
        state.settings = QuickChat.shared.settings
        ProfileStore.shared.noteAccounts()
        ProfileStore.shared.reload()
        let first = ProfileStore.shared.profiles.first?.id
        state.open(profile: profile, addAccount: addAccount, firstProfile: first, firstRun: firstRun)
        let w = ensureWindow(store: ProfileStore.shared)
        if !QCQuiet.on {
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
        }
    }

    /// Returns `frame` only if it intersects at least one display's visible frame; otherwise nil (caller falls back to `center()`).
    static func restorableFrame(_ frame: NSRect?, screens: [NSRect]) -> NSRect? {
        guard let frame, !frame.isEmpty else { return nil }
        return screens.contains { let hit = $0.intersection(frame); return !hit.isNull && !hit.isEmpty } ? frame : nil
    }

    /// Lazily builds the settings `NSWindow` + hosted SwiftUI root (restoring `lastFrame` if on a visible screen, else centering).
    @discardableResult
    func ensureWindow(store: ProfileStore = .shared, screens: [NSRect]? = nil) -> NSWindow {
        if let w = window { return w }
        let w = SettingsNSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 660), styleMask: [.titled, .closable, .resizable],
                         backing: .buffered, defer: false)
        w.editAction = QCEditKeys.action(for:)
        w.title = "cl_quick Settings"
        w.isReleasedWhenClosed = false
        // Silver is a light window, the others dark: now, and whenever the face changes
        faceWatch = state.$settings.map(\.face).removeDuplicates().sink { [weak w] face in w?.appearance = face.appearance }
        w.contentView = SettingsRoot(state: state, store: store).hosted()
        let visibleScreens = screens ?? NSScreen.screens.map(\.visibleFrame)
        if let frame = Self.restorableFrame(lastFrame, screens: visibleScreens) {
            w.setFrame(frame, display: false)
        } else {
            w.center()
        }
        window = w
        state.window = w
        // closed: tear down the hosted SwiftUI view tree, store observers and window reference; left mid-recording: end recording
        let nc = NotificationCenter.default
        windowObservers = [
            nc.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] note in
                guard let self, let closing = note.object as? NSWindow else { return }
                self.handleWillClose(closing)
            },
            nc.addObserver(forName: NSWindow.didResignKeyNotification, object: w, queue: .main) { [weak self] _ in
                self?.state.stopRecording()
            },
        ]
        return w
    }

    private func handleWillClose(_ closing: NSWindow) {
        state.stopRecording()
        state.closeDiagnostics()
        state.diagnosticsGone()
        state.facts.forget()
        guard window === closing else { return }
        lastFrame = closing.frame
        clearWindowObservers()
        faceWatch = nil
        closing.contentView = nil
        state.window = nil
        window = nil
    }

    private func clearWindowObservers() {
        for token in windowObservers { NotificationCenter.default.removeObserver(token) }
        windowObservers = []
    }
}

// MARK: - The window's value

extension SettingsRoot {
    /// The window on cl_quick's own state: it follows the settings, the profiles, "Waiting on you", the API keys and what is looked up
    /// about this Mac (and `state.tick`: a switch or a sign-in moved).
    init(state: SettingsState, store: ProfileStore) {
        let general = GeneralWiring(state: state, store: store, sample: nil)
        let live = QCLive { () -> SettingsValue in
            // (only the page on show is worked out: General asks macOS for the login item and Claude Code's list of models, Add a profile
            // looks for folders; a profile that is gone shows General)
            let content: SettingsValue.Content
            switch state.page {
            case .general: content = .general(general.value)
            case .add: content = .add(AddValue(found: AddPage(state: state, store: store).found))
            case .profile(let id):
                if let p = store.profile(id) { content = .profile(ProfilePage(state: state, store: store, profile: p).value) }
                else { content = .general(general.value) }
            }
            return SettingsValue(tiles: store.profiles.map { Self.tile(for: $0, state, store) }, page: state.page, content: content,
                                 diagnostics: state.diagnostics?.value, showsDiagnostics: state.showsDiagnostics, face: state.settings.face)
        }
        live.follow(state).follow(store).follow(state.facts).follow(WaitingModel.shared).follow(APIKeys.shared)
        self.init(live: live, tab: { state.generalTab }, setTab: { state.generalTab = $0 },
                  actions: SettingsActions(open: { state.page = $0 }, general: general.actions, add: AddPage(state: state, store: store).actions,
                                           profile: { id in store.profile(id).map { ProfilePage(state: state, store: store, profile: $0).pageActions } ?? ProfilePageActions() },
                                           diagnostics: state.diagnosticsActions),
                  privacy: .shared)
    }

    /// A profile's tile: its lamp (signed in, waiting for a sign-in, or broken), its name, and the account in use.
    private static func tile(for p: Profile, _ state: SettingsState, _ store: ProfileStore) -> SettingsTiles.Item {
        let defaultID = state.settings.defaultProfile ?? store.profiles.first?.id
        let waiting = AccountSwitcher.shared.waiting[p.id] != nil || state.signingIn.contains(p.path)
        let problem = store.signInProblem(p)
        let lamp: Lamp = waiting ? .waiting : problem != nil ? .broken : .ok
        let adding = AccountSwitcher.shared.waiting[p.id]?.adding == true
        let who = adding ? "adding…" : waiting ? "switching…" : problem == .signedOut ? "signed out" : store.inUse(p)?.email ?? tilde(p.path)
        return .init(id: p.id, name: p.name, sub: (p.id == defaultID ? "default · " : "") + who, lamp: lamp, enabled: p.enabled)
    }
}

// MARK: - A profile's page

/// One account of a profile, as its card draws it.
struct AccountEntry: Identifiable, Equatable {
    var id: String
    var email: String
    /// The plan, for the account in use (read from the folder's file).
    var plan: String? = nil
    /// The one signed in to the folder now; the others are standby.
    var inUse: Bool
    /// The account in use only: its limits as Claude Code last reported them. A standby account shows none.
    var level: QuickChatLevel?
    /// A standby account: when cl_quick last saw it signed in to the folder.
    var lastSeen: Date? = nil
    /// A sign-in for it is being waited for.
    var signing = false
    /// The account in use, when its sign-in is broken: said in a line, with Sign in again…. Nil: it works, no button.
    var problem: SignInProblem? = nil

    /// As its card shows it (no limits: Claude Code hasn't reported any).
    var value: AccountValue {
        AccountValue(id: id, email: email, inUse: inUse, detail: detail, limits: level.flatMap { $0.at == nil ? nil : $0.display() }, signing: signing,
                     problem: problem?.words)
    }

    private var detail: String {
        if inUse {
            let at = level?.at.map { "as Claude Code reported after the last answer, \(TimeWords.when($0))" }
            return ([plan, at].compactMap { $0 }).joined(separator: " · ")
        }
        if signing { return "Waiting for its sign-in…" }
        return (["On standby", plan, lastSeen.map { "last in use " + AccountBook.ago($0) }].compactMap { $0 }).joined(separator: " · ")
    }
}

extension LimitBars {
    /// Whether the settings draw these numbers without their colours: they are more than 15 minutes old (QuickChatLevel.ages' greyAfter).
    static func greyed(_ level: QuickChatLevel, now: Date = Date()) -> Bool { greyed(level.display(now)) }
}

/// What the Forget… question says (the alert and its picture for checking).
enum ForgetWords {
    static func title(_ email: String) -> String { "Forget \(email)?" }
    static func detail(profile: String) -> String {
        "cl_quick drops this account from \(profile)'s list, with its week. Nothing is signed out and no session is touched; it comes back if it's signed in on this folder again."
    }
}

extension SwitchNoticeValue {
    /// At the top of a profile's accounts, one notice at a time: a sign-in being waited for (Show Terminal, Stop), a switch
    /// that ended without the account wanted, each way with its own words (SwitchWords.ended; Try again as …, and Keep … or
    /// OK; an add whose browser came back on the account in use is amber, not red), a sign-in again that worked (OK), or an
    /// add that worked (SwitchWords.added; OK). nil: nothing to say.
    /// `signedAgain`: the address a sign-in again just ended on, the same account. `added`: what an add came to (an account added, or one
    /// back from standby).
    init?(waiting: SwitchGoal?, ended: SwitchEnded?, signedAgain: String?, added: SwitchAdded?,
          showTerminal: @escaping () -> Void, drop: @escaping () -> Void, retry: @escaping (SwitchGoal) -> Void) {
        if let waiting {
            // the lead, then what to do in the browser in order (the address blurred in both); an add names no address
            self.init(tone: .waiting, words: Self.lead(waiting) + .text(" " + SwitchWords.foot), steps: SwitchWords.steps(wanted: waiting.wantedEmail),
                      keys: [Key("Show Terminal", press: showTerminal), Key("Stop", press: drop)])
        } else if let m = ended {
            let words = SwitchWords.ended(m)
            // the same switch again, named after the account it was for, so it doesn't read as the in-use account's own
            // Sign in again…; after a wrong account, Keep the one it is on now
            let again = SwitchWords.retry(m)
            let key = again.address.map { a in Key(again.title, address: a) { retry(m.goal) } } ?? Key(again.title + (again.opens ? "…" : "")) { retry(m.goal) }
            let keep = SwitchWords.keep(m).map { Key($0.title, address: $0.address, press: drop) } ?? Key("OK", press: drop)
            self.init(tone: m.isCaution ? .waiting : .bad, words: words.lead.strong + words.rest, keys: [key, keep])
        } else if let signedAgain {
            // the address a piece of its own (blurred until it is clicked, and in the accessibility text), like the others
            self.init(tone: .ok, words: (QCWords.text("Signed in again as ") + .address(signedAgain) + .text(".")).strong, keys: [Key("OK", press: drop)])
        } else if let added {
            let words = SwitchWords.added(added)
            self.init(tone: .ok, words: words.lead.strong + words.rest, keys: [Key("OK", press: drop)])
        } else { return nil }
    }

    /// The bold lead of the waiting note: "Adding an account to Main." (an add), "Signing in again as <address>." or
    /// "Switching to <address>.".
    private static func lead(_ g: SwitchGoal) -> QCWords {
        guard let wanted = g.wantedEmail else { return QCWords.text("Adding an account to \(g.profileName).").strong }
        return (g.again ? QCWords.text("Signing in again as ") : .text("Switching to ")).strong
            + QCWords.address(wanted).strong + QCWords.text(".").strong
    }
}

extension SwitchNotice {
    init(waiting: SwitchGoal? = nil, ended: SwitchEnded? = nil, signedAgain: String? = nil, added: SwitchAdded? = nil,
         showTerminal: @escaping () -> Void = {}, drop: @escaping () -> Void = {}, retry: @escaping (SwitchGoal) -> Void = { _ in }) {
        self.init(value: SwitchNoticeValue(waiting: waiting, ended: ended, signedAgain: signedAgain, added: added, showTerminal: showTerminal, drop: drop, retry: retry),
                  privacy: .shared)
    }
}

/// What a profile's page shows, apart from its own controls: everything the page and its pictures draw from.
struct ProfileModel {
    var name: String
    var path: String
    /// The account in use first (none when the folder is signed out), then the standby ones.
    var entries: [AccountEntry]
    /// No account signed in to the folder; `folderSigning`: its sign-in (Sign in again… or a new folder) is waited for.
    var folderSignedOut = false
    var folderSigning = false
    var waiting: SwitchGoal? = nil
    var ended: SwitchEnded? = nil
    var signedAgain: String? = nil
    var added: SwitchAdded? = nil
    var isDefault = false
    var inPicker = true
    /// "Waiting on you" for this profile (WaitingModel); nil: the page has no such row (pictures, the checks' sample pages).
    var waitOnYou: WaitingProfileRow? = nil
    /// The "API key" card under Accounts (APIKeys); nil: the page has no such card (pictures that don't show it).
    var apiKey: QCAPIKeyValue? = nil
    var enabled = true
    /// A sign-in is being waited for: switching and adding wait.
    var busy: Bool { waiting != nil || folderSigning }

    /// As quick_ui's page takes it; the notice's keys do what `actions` say.
    func value(id: String = "", actions: ProfileActions) -> ProfileValue {
        ProfileValue(id: id, name: name, path: tilde(path),
                     moves: ClaudeFolder.isDefault(path) ? "Claude Code in Terminal and editors" : "Claude Code pointed at \(tilde(path))",
                     accounts: entries.map(\.value), folderSignedOut: folderSignedOut, folderSigning: folderSigning, switching: waiting != nil, busy: busy,
                     notice: SwitchNoticeValue(waiting: waiting, ended: ended, signedAgain: signedAgain, added: added,
                                               showTerminal: actions.showTerminal, drop: actions.drop, retry: actions.retry),
                     isDefault: isDefault, inPicker: inPicker,
                     waitOnYou: waitOnYou.map { WaitingSwitchValue(title: $0.title, sub: $0.sub, lit: $0.lit, busy: $0.busy, asking: $0.asking ? $0.dialog : nil, problem: $0.problem) },
                     apiKey: apiKey, enabled: enabled)
    }
}

/// What a profile's page does: the page's own actions, handed in so its pictures can draw it with none.
struct ProfileActions {
    /// Disabled, the profile keeps all it has (its folder, accounts, key, numbers and choices); only cl_quick's use of it stops.
    var setEnabled: (Bool) -> Void = { _ in }
    var reveal: () -> Void = {}
    var showTerminal: () -> Void = {}
    var switchTo: (AccountEntry) -> Void = { _ in }
    var forget: (AccountEntry) -> Void = { _ in }
    var signInAgain: () -> Void = {}
    /// Add an account…: Claude Code's sign-in at once, whoever signs in is the account added.
    var addAccount: () -> Void = {}
    var signInSignedOut: () -> Void = {}
    var drop: () -> Void = {}
    var retry: (SwitchGoal) -> Void = { _ in }
    var makeDefault: () -> Void = {}
    var setInPicker: (Bool) -> Void = { _ in }
    /// The "Waiting on you" switch: on opens the one-time Allow (nothing is added yet), off removes it; Cancel and Allow answer the box.
    var setWaiting: (Bool) -> Void = { _ in }
    var cancelWaiting: () -> Void = {}
    var allowWaiting: () -> Void = {}
    /// The API key card: Add key (the pasted text, handed over once), Remove, and the "Use it" choice.
    var addKey: (String) -> Void = { _ in }
    var removeKey: () -> Void = {}
    var setKeyUse: (QCKeyUse) -> Void = { _ in }
    var remove: () -> Void = {}
}

extension ProfileContent {
    /// A page of sample or real state that does nothing (pictures).
    init(model: ProfileModel, nameField: () -> Name) {
        self.init(value: model.value(actions: ProfileActions()), privacy: .shared, nameField: nameField)
    }
}

/// A profile's page wired up: what it shows (`model`) and what its keys do (`actions`), with the real store and switcher. (quick_ui draws it.)
struct ProfilePage {
    let state: SettingsState
    let store: ProfileStore
    let profile: Profile

    private var waitingModel: WaitingModel { .shared }
    /// The profile's API key (the card shows its stand-in, its status and what it has cost; never the key).
    private var keys: APIKeys { .shared }
    private var switcher: AccountSwitcher { .shared }

    /// What the page draws: the profile's account list and the switcher's goal and notes for it (the checks read
    /// what the page is handed).
    var model: ProfileModel {
        let waiting = switcher.waiting[profile.id]
        return ProfileModel(
            name: profile.name, path: profile.path, entries: entries(waiting),
            folderSignedOut: store.inUse(profile) == nil, folderSigning: state.signingIn.contains(profile.path),
            waiting: waiting, ended: switcher.ended[profile.id], signedAgain: switcher.signedAgain[profile.id],
            added: switcher.added[profile.id],
            isDefault: (state.settings.defaultProfile ?? store.profiles.first?.id) == profile.id, inPicker: profile.inPicker,
            waitOnYou: WaitingSettingsWords.row(profile: profile.name, setup: waitingModel.setup[profile.id] ?? WaitingSetupValue()),
            apiKey: APIKeyWords.card(profile: profile, keys: keys, problem: state.keyProblem), enabled: profile.enabled)
    }
    var value: ProfileValue { model.value(id: profile.id, actions: actions) }

    /// What the page's keys do (the checks press them as they are wired, with the page's real store and switcher).
    var actions: ProfileActions {
        ProfileActions(
            setEnabled: { on in
                if !on { WaitingModel.shared.cancelTurnOn(profile.id) }          // its open Allow closes, nothing is added
                store.enable(profile.id, on)
            },
            reveal: { Files.reveal(URL(fileURLWithPath: profile.path)) },
            showTerminal: { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")) },
            switchTo: { e in switcher.confirmAndSwitch(profile, key: AccountKey(text: e.id), email: e.email, origin: .settings) },
            forget: { e in confirmForget(e) },
            signInAgain: { switcher.signInAgain(profile, origin: .settings) },
            addAccount: { state.addAccount(to: profile) },
            signInSignedOut: { signInSignedOut() },
            drop: { switcher.drop(profile.id) },
            retry: { _ in switcher.tryAgain(profile, origin: .settings) },
            makeDefault: { state.settings.defaultProfile = profile.id; state.save() },
            setInPicker: { on in var p = profile; p.inPicker = on; store.update(p) },
            setWaiting: { on in WaitingModel.shared.setSwitch(on, profile.id) },
            cancelWaiting: { WaitingModel.shared.cancelTurnOn(profile.id) },
            allowWaiting: { WaitingModel.shared.allowTurnOn(profile.id) },
            addKey: { text in
                switch keys.add(text, profile: profile.id) {
                case .added: state.keyProblem = nil
                case .notAKey: state.keyProblem = APIKeyWords.notAKey
                case .couldNotKeep: state.keyProblem = APIKeyWords.couldNotKeep
                }
            },
            removeKey: { state.keyProblem = keys.remove(profile: profile.id) ? nil : APIKeyWords.couldNotRemove },
            setKeyUse: { use in var p = profile; p.apiKeyUse = use.use; store.update(p) },
            remove: { confirmRemove() })
    }

    /// The same as quick_ui's page takes them, an account named by its id.
    var pageActions: ProfilePageActions {
        let a = actions
        func entry(_ id: String, _ then: @escaping (AccountEntry) -> Void) { if let e = model.entries.first(where: { $0.id == id }) { then(e) } }
        var p = ProfilePageActions()
        p.appeared = { store.noteAccount(of: profile.id); WaitingModel.shared.reload() }
        p.rename = { n in var p = profile; p.name = n; store.update(p) }
        p.setEnabled = a.setEnabled
        p.reveal = a.reveal; p.showTerminal = a.showTerminal
        p.switchTo = { entry($0, a.switchTo) }; p.forget = { entry($0, a.forget) }
        p.signInAgain = a.signInAgain; p.addAccount = a.addAccount; p.signInSignedOut = a.signInSignedOut
        p.makeDefault = a.makeDefault; p.setInPicker = a.setInPicker
        p.setWaiting = a.setWaiting; p.cancelWaiting = a.cancelWaiting; p.allowWaiting = a.allowWaiting
        p.addKey = a.addKey; p.removeKey = a.removeKey; p.setKeyUse = a.setKeyUse
        p.remove = a.remove
        return p
    }

    /// Sign in again… on a folder with no account: Claude Code's sign-in in Terminal, "signing in" until it ends (the same
    /// as a new folder), 10 minutes at most.
    private func signInSignedOut() {
        state.signIn(folder: profile.path)
    }

    /// The account in use first, then the standby ones.
    private func entries(_ waiting: SwitchGoal?) -> [AccountEntry] {
        var out: [AccountEntry] = []
        if let u = store.inUse(profile) {
            out.append(AccountEntry(id: u.id, email: u.email, plan: ClaudeFolder.plan(profile.path),
                                    inUse: true, level: store.level(of: profile, account: u.key), signing: waiting?.again == true,
                                    problem: store.signInProblem(profile)))
        }
        // one row per seat: a personal plan and a Team seat on one address are two
        for a in store.standby(profile) {
            // (an add wants none: no standby row is "signing")
            let signing = waiting.map { w in w.wantedKey.map { $0 == a.key } ?? (w.wantedEmail.map { $0.lowercased() == a.email.lowercased() } ?? false) } ?? false
            // no level: a standby account shows no usage (an old week stays in levels.json, unshown)
            out.append(AccountEntry(id: a.id, email: a.email, inUse: false, level: nil, lastSeen: a.lastSeen, signing: signing))
        }
        return out
    }

    /// Forget… on a standby account: asks first.
    private func confirmForget(_ e: AccountEntry) {
        guard !e.inUse else { return }
        let a = NSAlert()
        a.messageText = ForgetWords.title(e.email)
        a.informativeText = ForgetWords.detail(profile: profile.name)
        a.addButton(withTitle: "Forget"); a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if let key = AccountKey(text: e.id), store.forget(account: key, of: profile.id) {
            NotificationCenter.default.post(name: AccountSwitcher.changed, object: nil)      // the chat's switch offer too
        }
    }

    private func confirmRemove() {
        let a = NSAlert()
        a.messageText = "Remove \(profile.name) from cl_quick?"
        a.informativeText = "cl_quick forgets it. The folder \(tilde(profile.path)), its sign-in and its sessions stay as they are."
        a.addButton(withTitle: "Remove"); a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        switcher.drop(profile.id)
        switcher.stop(folder: profile.path)          // a sign-in of the signed-out folder too
        WaitingModel.shared.turnOff(profile.id)          // Waiting on you first (it is queued before the profile list changes); another profile on the same folder keeps its own
        let keyGone = APIKeys.shared.remove(profile: profile.id)          // the profile's API key goes with it (cl_quick's own Keychain entry)
        store.remove(profile.id)
        QuickChat.shared.refresh()          // a chat on the removed profile ends with its claude
        state.signingIn.remove(profile.path)
        if state.settings.defaultProfile == profile.id { state.settings.defaultProfile = nil; state.save() }
        state.page = .general
        if !keyGone {          // the profile is gone, its card with it: the key that stayed is said plainly
            let b = NSAlert(); b.messageText = APIKeyWords.couldNotRemove
            b.informativeText = APIKeyWords.leftInKeychain(profile: profile.name); b.runModal()
        }
    }
}

// MARK: - Add a profile

extension FoundFolder {
    init(path: String, email: String?, plan: String? = nil, takenBy: String? = nil) {
        self.init(path: path, shown: tilde(path), email: email, plan: plan, takenBy: takenBy)
    }
}

/// The + tile wired up: the Claude Code folders found and not used yet, Choose a folder…, and a new account in a new folder. (quick_ui
/// draws it, and holds the name typed and what went wrong: `say`.)
struct AddPage {
    let state: SettingsState
    let store: ProfileStore
    typealias Say = (String?) -> Void

    var found: [FoundFolder] {
        ClaudeFolder.found().filter { !store.uses($0) }.map { f -> FoundFolder in
            let a = ClaudeFolder.account(f)
            return FoundFolder(path: f, email: a?.email, plan: ClaudeFolder.plan(f), takenBy: a.flatMap { store.nameUsing($0) })
        }
    }

    var actions: AddActions {
        AddActions(folder: AddPage.folder(for:), add: { add($0, say: $1) }, signInFound: signInFound, choose: choose, signInNew: signIn)
    }

    /// A folder refused because its account is already on another profile: why, and what to do instead.
    static func refusedWords(folder: String, email: String, profile: String) -> String {
        "\(tilde(expand(folder))) is signed in as \(email), which is already on \(profile). Switch \(profile)'s account instead, or sign this folder in as someone else."
    }

    /// The folder a new account's name makes: ~/.claude-<name>, in small letters, anything else a dash.
    static func folder(for name: String) -> String {
        let n = name.trimmingCharacters(in: .whitespaces)
        return "~/.claude-" + (n.isEmpty ? "<name>" : String(n.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }))
    }

    /// A folder found that isn't signed in: Claude Code's sign-in on it in Terminal, then it's a profile, "signing in",
    /// until an account is in it (10 minutes at most).
    private func signInFound(_ f: String, say: @escaping Say) {
        state.signIn(folder: f, opened: { add(f, say: say) }, couldNotStart: { say($0) })
    }

    private func add(_ folder: String, name: String? = nil, say: Say) {
        guard !store.uses(folder) else { say("\(tilde(expand(folder))) is a profile already."); return }
        // one account, one profile: the folder's file is read as it is now, not as it was when the list was drawn
        if let a = ClaudeFolder.account(folder), let other = store.nameUsing(a) {
            say(AddPage.refusedWords(folder: folder, email: a.email ?? "this account", profile: other))
            return
        }
        let p = Profile(id: ProfileStore.newID(folder, taken: store.profiles.map(\.id)), name: name ?? ClaudeFolder.suggestedName(folder), folder: tilde(expand(folder)))
        store.add(p)
        say(nil)
        state.page = .profile(p.id)
    }

    private func choose(say: @escaping Say) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.showsHiddenFiles = true
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        panel.message = "Choose a Claude Code folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // only a Claude Code folder that is signed in: any other would get Claude Code's files written into it
        guard ClaudeFolder.usable(url.path) else {
            say("\(tilde(url.path)) isn't a signed-in Claude Code folder. Choose one that is signed in, or sign a new account in, below.")
            return
        }
        add(url.path, say: say)
    }

    /// A new folder, and Claude Code in Terminal on it to sign in. The profile is there at once, "signing in".
    private func signIn(name: String, say: @escaping Say, opened: @escaping () -> Void) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        let folder = AddPage.folder(for: n)
        guard !FileManager.default.fileExists(atPath: expand(folder)) else { say("\(folder) is there already: add it with Choose a folder…."); return }
        // the full look for claude can take a few seconds (the login shell): off the main thread
        DispatchQueue.global(qos: .userInitiated).async {
            let claude = ClaudeFinder.find()?.path
            DispatchQueue.main.async { startSignIn(name: n, folder: folder, claude: claude, say: say, opened: opened) }
        }
    }

    private func startSignIn(name n: String, folder: String, claude: String?, say: @escaping Say, opened: @escaping () -> Void) {
        // no claude: no folder made for nothing
        guard claude != nil else { say(ClaudeInstall.missing + "."); return }
        // the new profile's one folder, made here first (ClaudeSignIn never makes one)
        do { try FileManager.default.createDirectory(atPath: expand(folder), withIntermediateDirectories: true) } catch {
            say("\(folder) can't be made: \(error.localizedDescription)"); return
        }
        state.signIn(folder: folder, opened: {
            add(folder, name: n, say: say)
            opened()
        }, couldNotStart: { say($0) })
    }
}

// MARK: - General

/// What a picture of General draws in place of this Mac's own state.
struct GeneralSample {
    var own: Int64 = 625
    var clash: String? = nil
    var login = true
    var registered: String? = nil
    /// Claude Code's list of models for the default profile's account; nil: none known yet.
    var models: [QuickChatModelEntry]? = nil
    /// The part of the Instructions box a picture shows (scrolled to).
    var part: QuickChatInstructions.Part = .custom
    /// What the Voice input row finds about this Mac (a picture holds no Mac's facts: everything works unless it says so).
    var voice = QCVoiceInputAvailability()
    /// The languages the voice language pop-up lists in a picture (sample: Apple's, as on a Mac with the English ones installed).
    var voiceLists: QCVoiceLanguageLists?
}

/// What General shows of this Mac, looked up while it is on screen and forgotten when it goes.
final class GeneralFacts: ObservableObject {
    /// What the login item came to after the switch was flicked here; nil: as macOS has it.
    @Published fileprivate(set) var login: Bool?
    /// The profiles with old chats of earlier versions (how many, how many bytes), and the size of cl_quick's own files.
    @Published fileprivate(set) var chats: [(Profile, Int, Int64)] = []
    @Published fileprivate(set) var own: Int64 = 0
    /// Remove… was confirmed: it is at work, and once is enough (never reset on close so a second removal cannot start).
    var removing = false
    /// Which Voice input choices can work here, once looked at (everything can until then, and in pictures and checks).
    @Published fileprivate(set) var voice = QCVoiceInputAvailability()
    /// The voice languages each engine has on this Mac, and the language Dictation itself is set to, looked at the same time.
    @Published fileprivate(set) var voiceLists = QCVoiceLanguageLists()
    /// Claude Code gave a new list of models: drawn again.
    @Published private var modelsTick = 0
    private var models: NSObjectProtocol?
    /// While the Speech page is on screen: the keyboard's language (what "On this Mac" works for) and cl_quick coming forward (Dictation or
    /// the microphone switched on in System Settings: the row's link opens it) look again.
    fileprivate var speech: [AnyCancellable] = []

    init() {
        models = NotificationCenter.default.addObserver(forName: ModelCatalog.changed, object: nil, queue: .main) { [weak self] _ in self?.modelsTick += 1 }
    }
    deinit { if let models { NotificationCenter.default.removeObserver(models) } }

    fileprivate func forget() {
        login = nil; chats = []; own = 0
        voice = QCVoiceInputAvailability(); voiceLists = QCVoiceLanguageLists()
        speech = []
    }
}

/// General wired up: what the chosen sub-page shows and what its controls do. (quick_ui draws it: SettingsGeneral.swift.)
struct GeneralWiring {
    let state: SettingsState
    let store: ProfileStore
    var sample: GeneralSample? = nil
    private var facts: GeneralFacts { state.facts }

    var value: GeneralValue {
        let tab: GeneralValue.Tab
        switch state.generalTab {
        case .app: tab = .app(app)
        case .chat: tab = .chat(chat)
        case .speech: tab = .speech(speech)
        }
        return GeneralValue(tab: tab, data: dataWords)
    }

    var actions: GeneralActions {
        var a = GeneralActions()
        a.appeared = count
        a.disappeared = { state.stopRecording(); facts.forget() }
        a.pickShortcut = pick
        a.keepShortcut = { if let r = state.recording, let keys = r { state.settings.shortcutOn = true; state.stopRecording(keep: keys) } }
        a.recordAgain = { state.recording = .some(nil) }
        a.cancelRecording = { state.stopRecording() }
        a.setBlur = { state.settings.blurAddresses = $0; state.save() }
        a.setLogin = setLogin
        a.setUpdates = { state.settings.checkForUpdates = $0; state.save() }
        a.setFace = { state.settings.face = $0; state.save() }
        a.openDiagnostics = { state.openDiagnostics() }
        a.pickModel = { if let m = QuickChatModelChoice(rawValue: $0) { state.settings.model = m; state.save() } }
        a.pickThinking = { if let t = QuickChatThinking(rawValue: $0) { state.settings.thinking = t; state.save() } }
        a.setWebLinks = { state.settings.webLinks = $0; state.save() }
        a.setInstructions = { state.settings.instructions = $0; state.save() }
        a.pickReturn = { if let r = QuickChatDictationReturn(rawValue: $0) { state.settings.dictationReturn = r; state.save() } }
        a.setHold = { state.settings.holdToTalk = $0; state.save() }
        a.pickVoice = { state.settings.voiceInput = $0; state.save() }
        a.openVoiceSettings = { QCVoice.openSettings($0) }
        a.speechShown = watchVoice
        a.revealData = { Files.reveal(Files.folder) }
        a.removeData = confirmRemove
        return a
    }

    // MARK: App

    private var app: GeneralAppValue {
        let s = state.settings
        let login = sample?.login ?? facts.login ?? (SMAppService.mainApp.status == .enabled)
        return GeneralAppValue(shortcuts: GeneralPage.shortcutChoices(for: s.shortcut), shortcut: shortcutSelected,
                               recorder: state.recording.map { r in .init(keys: r?.title, refused: r?.refused, clash: r?.refused == nil ? r?.clash() : nil) },
                               note: state.recording == nil ? shortcutNote : nil,
                               blurAddresses: s.blurAddresses, openAtLogin: login, checkForUpdates: s.checkForUpdates, face: s.face)
    }

    private var shortcutSelected: String {
        !state.settings.shortcutOn ? "off" : state.settings.shortcut.isPreset ? state.settings.shortcut.id : "record"
    }

    // (Record another…'s listening is SettingsState's, so closing the window ends it)
    private func pick(_ id: String) {
        if id == "off" { state.settings.shortcutOn = false; state.save(); return }
        // a recorded shortcut that is off comes back on with one click, as the old on/off switch did; on, it records again
        if id == "record", !state.settings.shortcutOn, !state.settings.shortcut.isPreset {
            state.settings.shortcutOn = true; state.save(); return
        }
        if id == "record" { state.startRecording(); return }
        guard let s = QuickChatShortcut.presets.first(where: { $0.id == id }) else { return }
        state.settings.shortcut = s; state.settings.shortcutOn = true; state.save()
    }

    /// Only what needs saying, with a one-click way out: macOS refused the key when it was registered (what it said, as
    /// it is), or one of macOS's own shortcuts uses it. Other apps' shortcuts can't be read, so nothing is guessed. The way out is the
    /// first preset none of macOS's own shortcuts uses (another app may still use it: those can't be read).
    private var shortcutNote: GeneralAppValue.Note? {
        let s = state.settings.shortcut
        guard state.settings.shortcutOn else { return nil }
        func note(_ words: String, refused: Bool = false) -> GeneralAppValue.Note {
            let free = QuickChatShortcut.presets.first { $0 != s && $0.clash() == nil }
            return .init(words: words, refused: refused, instead: free.map { .init(id: $0.id, title: $0.title) })
        }
        if let st = sample != nil ? sample?.registered : QuickChat.shared.shortcutState, st != "on" { return note(st, refused: true) }
        if let c = sample != nil ? sample?.clash : s.clash() { return note(c) }
        return s.info.map { note($0) }
    }

    private func setLogin(_ on: Bool) {
        guard sample == nil else { return }
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
        facts.login = SMAppService.mainApp.status == .enabled
    }

    // MARK: Chat

    private var chat: GeneralChatValue {
        let s = state.settings
        // the newest of each family the default profile's account has, by name; its model's thinking steps
        let list = models, family = QuickChatModels.resolve(s.model, in: list).family
        let think = ModelCatalog.thinking(s.thinking, family: family, list: list)
        return GeneralChatValue(models: ModelCatalog.choices(list).map { .init(id: $0.choice.rawValue, title: $0.title) }, model: family.rawValue,
                                steps: think.steps.map { .init(id: $0.rawValue, title: $0.title) }, step: think.now.rawValue, webLinks: s.webLinks,
                                instructions: { state.settings.instructions }, builtIn: QuickChatCommand.fixedPrompt(web: s.webLinks), part: sample?.part)
    }

    /// Claude Code's list for the default profile's account in use (new chats start there), as last given; nil before
    /// a chat on it has started once.
    private var models: [QuickChatModelEntry]? {
        if let sample { return sample.models }
        guard let p = store.profiles.inUse(state.settings.defaultProfile) ?? store.profiles.first else { return nil }
        return ModelCatalog.shared.list(profile: p.id, account: AccountBook.processAccount(store.inUse(p)?.key))
    }

    // MARK: Speech

    private var speech: GeneralSpeechValue {
        let s = state.settings
        return GeneralSpeechValue(returns: [.init(id: QuickChatDictationReturn.showFirst.rawValue, title: "Shows text first"),
                                            .init(id: QuickChatDictationReturn.sendAtOnce.rawValue, title: "Sends at once")],
                                  return: s.dictationReturn.rawValue, showsFirst: s.dictationReturn == .showFirst,
                                  holdLabel: QCHoldWords.label, holdLine: QCHoldWords.line, holdNote: QCHoldWords.note, holdToTalk: s.holdToTalk,
                                  voice: s.voiceInput, availability: voiceNow, language: voiceLanguage)
    }

    /// What the row shows: a picture's own sample, else what was looked at.
    private var voiceNow: QCVoiceInputAvailability { sample?.voice ?? facts.voice }

    /// The Speech page came on screen: this Mac is looked at, and again when the keyboard's language changes or cl_quick comes forward.
    private func watchVoice(_ on: Bool) {
        facts.speech = []
        guard on else { return }
        look()
        // (`state` holds these through its facts: they hold it weakly)
        let again = { [weak state, store, sample] in
            if let state { GeneralWiring(state: state, store: store, sample: sample).look() }
        }
        facts.speech = [
            DistributedNotificationCenter.default().publisher(for: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)).sink { _ in again() },
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification).sink { _ in again() }]
    }
    private func look() { Task { await lookAtVoice() } }

    /// Which Voice input choices can work here (macOS, the language, the microphone's permission,
    /// whether Dictation is on): a choice that can't is dimmed and its reason is in the row. Not in a picture of the settings or
    /// in a check (they hold no Mac's facts).
    @MainActor private func lookAtVoice() async {
        guard sample == nil, !QCQuiet.on else { return }
        facts.voice = await QCVoice.availability(QuickChat.voiceSystem, fixed: state.settings.voiceLanguage)
        facts.voiceLists = await QCVoiceLanguageLists.look(QuickChat.voiceSystem)
    }

    /// The language pop-up beside the engine keys: the list of each engine's languages, the choice, and the note when Dictation
    /// speaks another language than the one chosen. A picture holds its own sample lists.
    private var voiceLanguage: QCVoiceInputLanguage {
        let lists = sample?.voiceLists ?? facts.voiceLists
        let engine = state.settings.voiceInput, current = state.settings.voiceLanguage
        let list = QCVoiceLanguages.list(supported: lists.supported, installed: lists.installed, dictation: lists.dictation, engine: engine)
        let usesDictation = current.map { QCVoiceLanguages.usesDictation($0, engine: engine) } ?? false
        return QCVoiceInputLanguage(
            shown: current.map { QCVoiceLanguages.shown($0, dictation: usesDictation) }, current: current, list: list,
            note: QCVoiceLanguages.dictationNote(current, engine: engine, own: lists.dictationOwn, availability: voiceNow), asPicture: sample != nil,
            pick: { l in
                state.settings.voiceLanguage = l; state.save()
                look()          // what On this Mac can do for the new language
            },
            openDictation: { QCVoice.openSettings(.dictation) })
    }

    // MARK: cl_quick's own data

    /// Incognito in one sentence, the size of cl_quick's own files, and old chats from earlier versions while any are left.
    private var dataWords: String {
        let n = facts.chats.reduce(0) { $0 + $1.1 }, b = facts.chats.reduce(Int64(0)) { $0 + $1.2 }
        return "Quick chats are incognito: nothing is saved on this Mac. cl_quick's own settings, \(Files.size(sample?.own ?? facts.own))."
            + (n == 0 ? "" : " Old quick chats from earlier versions: \(n), \(Files.size(b)).")
    }

    private func count() {
        guard sample == nil else { return }
        let list = store.profiles, facts = facts
        DispatchQueue.global(qos: .utility).async {
            let c = list.map { p -> (Profile, Int, Int64) in let x = Files.chats(p); return (p, x.count, x.bytes) }
            let o = Files.ownBytes()
            DispatchQueue.main.async { facts.chats = c.filter { $0.1 > 0 }; facts.own = o }
        }
    }

    private func confirmRemove() {
        let n = facts.chats.reduce(0) { $0 + $1.1 }
        let a = NSAlert()
        a.messageText = "Move cl_quick's data to the Trash?"
        a.informativeText = DataRemoval.question(oldChats: n, keys: store.profiles.contains { APIKeys.shared.has($0.id) })
        a.addButton(withTitle: "Move to Trash"); a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn, !facts.removing else { return }
        facts.removing = true
        state.dataRemoved()         // the custom instructions go with the rest (the window's own copy, never saved again)
        remove(DataRemoval.app(store))
    }

    /// Does it (a few seconds at most, while a `claude` under way ends), says what stayed and offers to try that again; then quits.
    private func remove(_ removal: DataRemoval) {
        removal.run {
            if !removal.left.isEmpty {
                let b = NSAlert()
                b.messageText = "Some of cl_quick's data couldn't be removed"
                b.informativeText = removal.words.joined(separator: "\n")
                b.addButton(withTitle: "Try Again"); b.addButton(withTitle: "Quit")
                if b.runModal() == .alertFirstButtonReturn { remove(removal); return }
            }
            NSApp.terminate(nil)
        }
    }
}

extension GeneralPage {
    /// General on its own (a picture of it, with `sample` in place of this Mac's state).
    init(state: SettingsState, store: ProfileStore, sample: GeneralSample? = nil) {
        let wiring = GeneralWiring(state: state, store: store, sample: sample)
        self.init(live: QCLive { wiring.value }.follow(state).follow(store).follow(state.facts), actions: wiring.actions)
    }

    /// The three Space shortcuts, Other… (the recorded one, when it's none of them: a ⌃Space kept from an older version shows
    /// as itself there) and Off.
    static func shortcutChoices(for s: QuickChatShortcut) -> [GeneralAppValue.Key] {
        QuickChatShortcut.presets.map { .init(id: $0.id, title: $0.title) }
            + [.init(id: "record", title: s.isPreset ? "Other…" : s.title), .init(id: "off", title: "Off")]
    }
}
