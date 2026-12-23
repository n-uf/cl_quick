// SettingsWindow: cl_quick's settings, in cl_audit's look (Faces, Style, Parts): General, a tile per profile with its
// lamp, and the + tile to add one. A profile's page in three layers: its name and folder; its accounts (the one in use
// with its 5 hours and week, standby ones with their week as last reported, Add an account…); how the chat uses it
// (the default, the picker); then Remove. General has three sub-pages, chosen on a track (APP | CHAT | SPEECH) under the
// tiles in the same tray: APP, one grid for the shortcut, Blur addresses, Open at login and Updates (the daily look for a
// newer release); CHAT, what new chats start with (the model and thinking, Links and search, Instructions); SPEECH, how
// you talk to the chat (Dictation, Hold to talk, Voice input and its language); then, under all three, one strip for
// cl_quick's own data. No (i): a plain line where something needs saying.

import AddressPrivacy
import AppKit
import Carbon.HIToolbox
import ClaudeAuth
import ProfileCore
import Runs
import ServiceManagement
import SwiftUI
import cl_speech
import cl_ui
import quick_ui

enum SettingsPage: Hashable {
    case general, profile(String), add
}

/// General's three sub-pages: the app's own settings, what new chats start with, and how you talk to the chat.
enum GeneralTab: String, CaseIterable {
    case app, chat, speech
    var title: String {
        switch self {
        case .app: return "App"
        case .chat: return "Chat"
        case .speech: return "Speech"
        }
    }
}
final class SettingsState: ObservableObject {
    @Published var page: SettingsPage = .general
    @Published var settings = QuickChat.shared.settings
    /// The sub-page of General last shown (APP first; the window remembers it while cl_quick runs). Leaving the shortcut's
    /// page ends a recording.
    @Published var generalTab: GeneralTab = .app { didSet { if generalTab != oldValue { stopRecording() } } }
    /// Folders being signed in (Sign in another account…): the box says so until their sign-in (ClaudeSignIn) has ended.
    @Published var signingIn: Set<String> = []
    @Published var tick = 0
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

/// The settings window: the Edit keys reach the text field or box that has the keyboard (the Instructions box takes ⌘A, ⌘C,
/// ⌘V, ⌘X, ⌘Z and ⇧⌘Z).
final class SettingsNSWindow: NSWindow {
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if let action = QCEditKeys.action(for: e), firstResponder?.tryToPerform(action, with: self) == true { return true }
        return super.performKeyEquivalent(with: e)
    }
}

final class SettingsWindow {
    static let shared = SettingsWindow()
    let state = SettingsState()
    private var window: NSWindow?

    /// What `show(profile:)` takes for Add a profile (the chat's profile menu offers it).
    static let addPage = "+add"

    /// Opens the window (and brings cl_quick forward, as a settings window should) on a profile's card, Add a profile
    /// (`addPage`), or General. `addAccount`: the profile's Add an account… sign-in starts at once (the menus' Add an account…).
    func show(profile: String?, addAccount: Bool = false, firstRun: Bool = false) {
        state.settings = QuickChat.shared.settings
        ProfileStore.shared.noteAccounts()
        ProfileStore.shared.reload()
        let first = ProfileStore.shared.profiles.first?.id
        state.open(profile: profile, addAccount: addAccount, firstProfile: first, firstRun: firstRun)
        if window == nil {
            let w = SettingsNSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 660), styleMask: [.titled, .closable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "cl_quick Settings"
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = NSHostingView(rootView: SettingsRoot(state: state, store: ProfileStore.shared).face(.std))
            w.center()
            window = w
            state.window = w
            // closed or left mid-recording: the old shortcut is back and nothing listens any more
            for name in [NSWindow.willCloseNotification, NSWindow.didResignKeyNotification] {
                NotificationCenter.default.addObserver(forName: name, object: w, queue: .main) { [weak self] _ in
                    self?.state.stopRecording()
                }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsRoot: View {
    @ObservedObject var state: SettingsState
    @ObservedObject var store: ProfileStore
    @Environment(\.face) private var face

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                let _ = state.tick           // a switch or a sign-in moved: the lamps are drawn again
                SettingsTiles(profiles: store.profiles.map { tile(for: $0) }, page: state.page, tab: $state.generalTab) { state.page = $0 }
                switch state.page {
                case .general: GeneralPage(state: state, store: store)
                case .add: AddPage(state: state, store: store)
                case .profile(let id):
                    if let p = store.profile(id) { ProfilePage(state: state, store: store, profile: p) }
                    else { GeneralPage(state: state, store: store) }
                }
            }
            .padding(18)
        }
        .frame(minWidth: 600, minHeight: 460)          // the shortcut's seven choices in one row
        .background(RaisedShape(finish: face.chassis, radius: 0))
    }

    private var defaultID: String? { state.settings.defaultProfile ?? store.profiles.first?.id }

    /// A profile's tile: its lamp (signed in, waiting for a sign-in, or broken), its name, and the account in use.
    private func tile(for p: Profile) -> SettingsTiles.Item {
        let waiting = AccountSwitcher.shared.waiting[p.id] != nil || state.signingIn.contains(p.path)
        let problem = store.signInProblem(p)
        let lamp: Lamp = waiting ? .waiting : problem != nil ? .broken : .ok
        let adding = AccountSwitcher.shared.waiting[p.id]?.adding == true
        let who = adding ? "adding…" : waiting ? "switching…" : problem == .signedOut ? "signed out" : store.inUse(p)?.email ?? tilde(p.path)
        return .init(id: p.id, name: p.name, sub: (p.id == defaultID ? "default · " : "") + who, lamp: lamp)
    }
}

/// A profile's health, the same lamp wherever the profile is drawn: green signed in, amber waiting for a sign-in, red
/// when its sign-in is broken.
enum Lamp { case ok, waiting, broken
    func color(_ face: FaceTheme) -> Color { self == .ok ? face.ok : self == .waiting ? face.caution : face.danger }
}

/// The strip: General, a tile per profile with its lamp, and + for Add a profile.
struct SettingsTiles: View {
    struct Item: Identifiable { let id: String; let name: String; let sub: String; let lamp: Lamp }
    let profiles: [Item]
    let page: SettingsPage
    /// General's sub-page (APP | CHAT | SPEECH), under the tiles while General is the page.
    var tab: Binding<GeneralTab> = .constant(.app)
    var pick: (SettingsPage) -> Void = { _ in }
    @Environment(\.face) private var face

    /// The sub-pages as the Card style selector of cl_audit is drawn (PillPicker, compact): small capitals on a recessed
    /// track, the chosen one a raised key, the others muted; the segments the same width. On a profile's page the row is
    /// not shown but keeps its room, so the tray never changes height.
    static let tabSize: CGFloat = 10.5
    /// The track's height: the key (20) and the track's padding (3 each side).
    static let trackHeight: CGFloat = 26
    @ViewBuilder private var subPages: some View {
        if page == .general {
            PillPicker(options: GeneralTab.allCases, selection: tab, compact: true, size: Self.tabSize,
                       segmentWidth: PillPicker<GeneralTab>.equalWidth(GeneralTab.allCases.map(\.title), size: Self.tabSize, padding: 16),
                       title: { $0.title })
        } else {
            // not drawn (so not in the key loop or VoiceOver either), with its room kept
            Color.clear.frame(width: 1, height: Self.trackHeight)
        }
    }

    var body: some View {
        // the strip spans the page's width (as cl_audit's does); the tiles keep their own width, on the left
        VStack(alignment: .leading, spacing: 8) { tiles; subPages }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(9)
            .background(SurfaceShape(surface: face.strip, radius: 8))
    }

    private var tiles: some View {
        FlowTiles {
            TileKey(selected: page == .general) { TileText(title: "General", sub: "shortcut · new chats") }
                .onTapGesture { pick(.general) }
            ForEach(profiles) { p in
                TileKey(selected: page == .profile(p.id), leading: 10) {
                    HStack(spacing: 8) {
                        LED(color: p.lamp.color(face), size: 7)
                        TileText(title: p.name, sub: p.sub)
                    }
                }
                .onTapGesture { pick(.profile(p.id)) }
            }
            TileKey(selected: page == .add) { Text("+").font(.system(size: 20, weight: .light)).frame(minWidth: 14) }
                .onTapGesture { pick(.add) }
                .help("Add a profile")
        }
    }
}

/// The tiles in rows that wrap.
struct FlowTiles<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        if #available(macOS 13, *) { WrapLayout(spacing: 8) { content } } else { HStack(spacing: 8) { content } }
    }
}

struct WrapLayout: Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let d = s.sizeThatFits(.unspecified)
            if x > 0, x + d.width > width { y += row + spacing; x = 0; row = 0 }
            x += d.width + spacing; row = max(row, d.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let d = s.sizeThatFits(.unspecified)
            if x > bounds.minX, x + d.width > bounds.maxX { y += row + spacing; x = bounds.minX; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(d))
            x += d.width + spacing; row = max(row, d.height)
        }
    }
}

// MARK: - Pages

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
}

/// The 5-hour limit and the week in cl_audit's twelve segments, each with its number and when it resets, as Claude
/// Code reported them after the last answer.
struct LimitBars: View {
    let level: QuickChatLevel
    var now = Date()
    @Environment(\.face) private var face

    /// Drawn without its colours: the numbers are old, more than 15 minutes (the menu's rule, QuickChatLevel.ages' greyAfter).
    /// Up to then they show as they were read, in colour; the caption says when.
    static func greyed(_ level: QuickChatLevel, now: Date = Date()) -> Bool { level.display(now).tier == .stale }

    var body: some View {
        // numbers older than a few minutes are shown as reported (the caption says when), never as a full limit now
        let d = level.display(now)
        let fresh = d.tier == .fresh
        VStack(alignment: .leading, spacing: 8) {
            if d.hasFiveHour { bar("5 hours", "5h", d, fresh: fresh) }
            bar("Week", "wk", d, fresh: fresh)
        }
    }

    /// A window's bar: what holds the account back only while the numbers are fresh, else the number as reported.
    private func bar(_ name: String, _ id: String, _ d: ProfileDisplay, fresh: Bool) -> some View {
        let full = fresh && d.held(id) != nil
        let own = id == "5h" ? d.usage?.fiveHourResets : d.usage?.weeklyResets
        return bar(name, full ? 100 : d.number(id), full ? d.resets(id) : own, full: full)
    }

    private func bar(_ name: String, _ p: Double?, _ resets: Date?, full: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(name).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(face.text)
                if let resets, resets > now { Text("· resets \(TimeWords.when(resets, now: now))").font(.system(size: 11)).foregroundStyle(face.muted) }
                Spacer()
                Text(full ? "full" : QuickChatLevel.pct(p)).font(.system(size: 12, weight: .bold).monospacedDigit())
                    .foregroundStyle(p == nil ? face.muted : QuickChatLevel.color(p))
            }
            HStack(spacing: 2) {
                let lit = (p ?? 0) > 0 ? max(1, Int(((p ?? 0) / 100 * 12).rounded())) : 0
                ForEach(0..<12, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(i < lit ? Color(nsColor: LevelInk.segment(i)) : face.segOff)
                        .frame(height: 7)
                }
            }
        }
    }
}

/// A sentence in a tinted box, with its keys: what went wrong or what's under way, and what to do about it.
struct NoticeBox<Keys: View>: View {
    enum Tone { case ok, waiting, bad }
    let tone: Tone
    var title: String = ""
    var text: String = ""
    /// A sentence with an account address in it, instead of `title` and `text`: the address is blurred until it is
    /// clicked (Blur addresses), like everywhere but the account rows.
    var words: QCWords? = nil
    /// Short lines under it, numbered.
    var steps: [QCWords] = []
    @ViewBuilder let keys: Keys
    @Environment(\.face) private var face

    var body: some View {
        let c = tone == .ok ? face.ok : tone == .waiting ? face.caution : face.danger
        VStack(alignment: .leading, spacing: 8) {
            if let words {
                HStack(alignment: .top, spacing: 8) {
                    LED(color: c, size: 7).padding(.top, 4)
                    VStack(alignment: .leading, spacing: 4) {
                        QCSentence(words: words, size: 12, color: face.soft, strongColor: face.text)
                            .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                        ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                            HStack(alignment: .top, spacing: 6) {
                                Text("\(i + 1).").foregroundColor(face.muted).frame(width: 14, alignment: .trailing)
                                QCSentence(words: step, size: 12, color: face.soft, strongColor: face.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .font(.system(size: 12))
                        }
                    }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    LED(color: c, size: 7).alignmentGuide(.firstTextBaseline) { d in d[.bottom] }
                    (Text(title).fontWeight(.semibold).foregroundColor(face.text) + Text(text.isEmpty ? "" : " " + text).foregroundColor(face.soft))
                        .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 6) { keys }.buttonStyle(.sentenceKey()).padding(.leading, 15)
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(c.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(c.opacity(0.4), lineWidth: 1))
    }
}

/// The account in use: the big one, first, on the same dark well as the standby rows; its lamp, address, plan, the
/// "In use" tag and both limits. Sign in again… is here only while its sign-in is broken.
struct InUseBox: View {
    let entry: AccountEntry
    let profileName: String
    var busy = false
    var signInAgain: () -> Void = {}
    @Environment(\.face) private var face

    var body: some View {
        let broken = entry.problem != nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                LED(color: broken ? face.danger : entry.signing ? face.caution : face.ok, size: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.email).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(face.text).lineLimit(1).truncationMode(.middle)
                    Text(detail).font(.system(size: 11)).foregroundStyle(face.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                DisplayWindow(text: entry.signing ? "Signing in" : broken ? "Sign-in broken" : "In use",
                              tone: entry.signing ? .amber : broken ? .warn : .ok, height: 18, size: 9)
            }
            if broken, !entry.signing {
                NoticeBox(tone: .bad, title: entry.problem?.words ?? "", text: "The chat can't answer on \(profileName) until you sign in again.") {
                    Button("Sign in again…", action: signInAgain).buttonStyle(.sentenceKey(next: true)).disabled(busy)
                }
            }
            if let level = entry.level, level.at != nil {
                // what Claude Code said last (the caption says when): in colour until the numbers are old (15 minutes, as in the menu),
                // then without its colours
                LimitBars(level: level).saturation(broken || LimitBars.greyed(level) ? 0 : 1).opacity(broken ? 0.6 : 1)
            } else {
                Text("No limits yet: Claude Code reports them with the first answer.").font(.system(size: 11)).foregroundStyle(face.muted)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(WellShape(well: face.win, radius: 7))
    }

    private var detail: String {
        let at = entry.level?.at.map { "as Claude Code reported after the last answer, \(TimeWords.when($0))" }
        return ([entry.plan, at].compactMap { $0 }).joined(separator: " · ")
    }
}

/// A folder with no account signed in: said plainly, with Sign in again… (or the sign-in being waited for).
struct SignedOutBox: View {
    let path: String
    let profileName: String
    var signing = false
    var busy = false
    var signIn: () -> Void = {}
    var showTerminal: () -> Void = {}
    @Environment(\.face) private var face

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                LED(color: signing ? face.caution : face.danger, size: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text("No account signed in").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(face.text)
                    Text(tilde(path)).font(.system(size: 11, design: .monospaced)).foregroundStyle(face.muted)
                }
                Spacer(minLength: 8)
                DisplayWindow(text: signing ? "Signing in" : "Signed out", tone: signing ? .amber : .warn, height: 18, size: 9)
            }
            if signing {
                NoticeBox(tone: .waiting, title: "Waiting for the sign-in.", text: "Finish it in Terminal and the browser.") {
                    Button("Show Terminal", action: showTerminal)
                }
            } else {
                NoticeBox(tone: .bad, title: "Signed out.", text: "Claude Code on this folder isn't signed in, so the chat can't answer on \(profileName).") {
                    Button("Sign in again…", action: signIn).buttonStyle(.sentenceKey(next: true)).disabled(busy)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(WellShape(well: face.win, radius: 7))
    }
}

/// An account on standby: a slim row on the same dark well, when it was last in use, and Switch… and Forget…. No usage:
/// one folder holds one sign-in, so a standby account's limits aren't known here, and an old week isn't shown.
struct StandbyRow: View {
    let entry: AccountEntry
    var busy = false
    var switchTo: () -> Void = {}
    var forget: () -> Void = {}
    var now = Date()
    @Environment(\.face) private var face

    var body: some View {
        HStack(spacing: 9) {
            LED(color: face.caution, lit: entry.signing, size: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.email).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(face.text).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.system(size: 11)).foregroundStyle(entry.signing ? face.caution : face.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            if !entry.signing {
                HStack(spacing: 6) {
                    Button("Switch…", action: switchTo)
                    Button("Forget…", action: forget)
                }
                .buttonStyle(.sentenceKey()).disabled(busy)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(WellShape(well: face.win, radius: 7))
    }

    private var detail: String {
        if entry.signing { return "Waiting for its sign-in…" }
        return (["On standby", entry.plan, entry.lastSeen.map { "last in use " + AccountBook.ago($0, now: now) }]
            .compactMap { $0 }).joined(separator: " · ")
    }
}

/// What the Forget… question says (the alert and its picture for checking).
enum ForgetWords {
    static func title(_ email: String) -> String { "Forget \(email)?" }
    static func detail(profile: String) -> String {
        "cl_quick drops this account from \(profile)'s list, with its week. Nothing is signed out and no session is touched; it comes back if it's signed in on this folder again."
    }
}

/// At the top of a profile's accounts, one notice at a time: a sign-in being waited for (Show Terminal, Stop), a switch
/// that ended without the account wanted, each way with its own words (SwitchWords.ended; Try again as …, and Keep … or
/// OK; an add whose browser came back on the account in use is amber, not red), a sign-in again that worked (OK), or an
/// add that worked (SwitchWords.added; OK). Addresses in the notes are blurred until they are clicked.
struct SwitchNotice: View {
    var waiting: SwitchGoal?
    var ended: SwitchEnded?
    /// The address a sign-in again just ended on: the same account.
    var signedAgain: String?
    /// What an add came to (an account added, or one back from standby).
    var added: SwitchAdded?
    var showTerminal: () -> Void = {}
    var drop: () -> Void = {}
    var retry: (SwitchGoal) -> Void = { _ in }

    var body: some View {
        if let waiting {
            // the lead, then what to do in the browser in order (the address blurred in both); an add names no address
            NoticeBox(tone: .waiting,
                      words: lead(waiting) + .text(" " + SwitchWords.foot),
                      steps: SwitchWords.steps(wanted: waiting.wantedEmail)) {
                Button("Show Terminal", action: showTerminal)
                Button("Stop", action: drop)
            }
        } else if let m = ended {
            let words = SwitchWords.ended(m)
            NoticeBox(tone: m.isCaution ? .waiting : .bad, words: words.lead.strong + words.rest) {
                // the same switch again, named after the account it was for, so it doesn't read as the in-use account's own
                // Sign in again…; after a wrong account, Keep the one it is on now
                let again = SwitchWords.retry(m)
                Button { retry(m.goal) } label: {
                    if let a = again.address { AddressKeyLabel(title: again.title, address: a) } else { Text(again.title + (again.opens ? "…" : "")) }
                }
                if let keep = SwitchWords.keep(m) {
                    Button(action: drop) { AddressKeyLabel(title: keep.title, address: keep.address) }
                } else {
                    Button("OK", action: drop)
                }
            }
        } else if let signedAgain {
            // the address a piece of its own (blurred until it is clicked, and in the accessibility text), like the others
            NoticeBox(tone: .ok, words: (QCWords.text("Signed in again as ") + .address(signedAgain) + .text(".")).strong) {
                Button("OK", action: drop)
            }
        } else if let added {
            let words = SwitchWords.added(added)
            NoticeBox(tone: .ok, words: words.lead.strong + words.rest) {
                Button("OK", action: drop)
            }
        }
    }

    /// The bold lead of the waiting note: "Adding an account to Main." (an add), "Signing in again as <address>." or
    /// "Switching to <address>.".
    private func lead(_ g: SwitchGoal) -> QCWords {
        guard let wanted = g.wantedEmail else { return QCWords.text("Adding an account to \(g.profileName).").strong }
        return (g.again ? QCWords.text("Signing in again as ") : .text("Switching to ")).strong
            + QCWords.address(wanted).strong + QCWords.text(".").strong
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
    /// A sign-in is being waited for: switching and adding wait.
    var busy: Bool { waiting != nil || folderSigning }
}

/// What a profile's page does: the page's own actions, handed in so its pictures can draw it with none.
struct ProfileActions {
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

/// A profile's page in three layers: who it is (its name and folder), its accounts, and how the chat uses it; then
/// Remove, alone and quiet, with what it leaves behind.
struct ProfileContent<Name: View>: View {
    let model: ProfileModel
    var actions = ProfileActions()
    @ViewBuilder let nameField: Name
    @Environment(\.face) private var face

    var body: some View {
        // (10 pt between its blocks, not 14: the strip's track row, which every page keeps, takes 34 pt, and a profile's
        // page must stay no taller than General was: 666 pt in its picture)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    nameField
                    Text(tilde(model.path)).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(face.muted).padding(.leading, 2)
                }
                Spacer(minLength: 8)
                Button("Show in Finder", action: actions.reveal).buttonStyle(.sentenceKey())
            }
            SCard(title: "Accounts", line: "One account is signed in to this folder at a time. Switching moves "
                  + (ClaudeFolder.isDefault(model.path) ? "Claude Code in Terminal and editors" : "Claude Code pointed at \(tilde(model.path))")
                  + " to the other account, sessions running now included; the Claude app keeps its own sign-in.") {
                VStack(alignment: .leading, spacing: 8) {
                    SwitchNotice(waiting: model.waiting, ended: model.ended, signedAgain: model.signedAgain, added: model.added,
                                 showTerminal: actions.showTerminal, drop: actions.drop, retry: actions.retry)
                    if model.folderSignedOut {
                        SignedOutBox(path: model.path, profileName: model.name, signing: model.folderSigning, busy: model.waiting != nil,
                                     signIn: actions.signInSignedOut, showTerminal: actions.showTerminal)
                    }
                    ForEach(model.entries) { e in
                        if e.inUse { InUseBox(entry: e, profileName: model.name, busy: model.busy, signInAgain: actions.signInAgain) }
                        else { StandbyRow(entry: e, busy: model.busy, switchTo: { actions.switchTo(e) }, forget: { actions.forget(e) }) }
                    }
                    if model.entries.allSatisfy(\.inUse), !model.folderSignedOut {
                        Text("No other account on this folder yet. Add one to switch between them here.")
                            .font(.system(size: 11.5)).foregroundStyle(face.muted)
                    }
                    // (dimmed while a sign-in is waited for: nothing may start a second one)
                    Button("Add an account…", action: actions.addAccount).buttonStyle(.sentenceKey()).disabled(model.busy)
                }
                .padding(.bottom, 4)
            }
            if let k = model.apiKey { QCAPIKeyCard(value: k, add: actions.addKey, remove: actions.removeKey, setUse: actions.setKeyUse) }
            SCard(title: "In the chat") {
                LineRow(title: "The shortcut opens on \(model.name)", sub: "One profile is the default; the chat can change it for one chat.", first: true) {
                    if model.isDefault { DisplayWindow(text: "Default", tone: .ok, height: 20, size: 9) }
                    else { Button("Make default", action: actions.makeDefault).buttonStyle(.sentenceKey()) }
                }
                LineRow(title: "Offered in the chat's picker", sub: "And suggested when another profile's week is full.") {
                    SSwitch(isOn: Binding(get: { model.inPicker }, set: actions.setInPicker), on: "", off: "")
                }
                if let w = model.waitOnYou {
                    LineRow(title: w.title, sub: w.sub) {
                        SSwitch(isOn: Binding(get: { w.lit }, set: actions.setWaiting), on: "", off: "").disabled(w.busy)
                    }
                    if w.asking {
                        WaitingAllowDialog(value: w.dialog, ink: WaitingSettingsInk(text: face.text, muted: face.muted, line: Color.white.opacity(0.08), caution: face.caution)) {
                            Button("Cancel", action: actions.cancelWaiting).buttonStyle(.sentenceKey())
                            Button("Allow", action: actions.allowWaiting).buttonStyle(.sentenceKey(next: true))
                        }
                        .padding(.bottom, 8)
                    }
                    if let p = w.problem { WaitingSettingsNote(text: p, ink: WaitingSettingsInk(text: face.text, muted: face.muted, line: face.muted, caution: face.caution)) }
                }
            }
            HStack(spacing: 12) {
                Text("Removing leaves the folder, its sign-in and its sessions as they are.").font(.system(size: 11)).foregroundStyle(face.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Remove from cl_quick…", action: actions.remove).buttonStyle(.sentenceKey())
            }
            .padding(.horizontal, 2)
        }
    }
}

/// A row with its words on the left (a title and a short line under it) and its control on the right.
struct LineRow<Control: View>: View {
    let title: String
    var sub: String? = nil
    var first = false
    @ViewBuilder let control: Control
    @Environment(\.face) private var face

    var body: some View {
        VStack(spacing: 0) {
            if !first { EngravedRule() }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 12.5)).foregroundStyle(face.text)
                    if let sub { Text(sub).font(.system(size: 11)).foregroundStyle(face.muted).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 8)
                control
            }
            .padding(.vertical, 7)
        }
    }
}

/// A row of General's grid: the label in a fixed column, the control right beside it, every row the same.
struct GridLine<Control: View>: View {
    let label: String
    var first = false
    /// A wide control (a text box) takes the rest of the row instead of its own width.
    var fill = false
    @ViewBuilder let control: Control
    @Environment(\.face) private var face
    static var labelWidth: CGFloat { 104 }

    var body: some View {
        VStack(spacing: 0) {
            if !first { EngravedRule() }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(label).font(.system(size: 12.5)).foregroundStyle(face.text).frame(width: Self.labelWidth, alignment: .leading)
                    .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.center] }
                control.alignmentGuide(.firstTextBaseline) { _ in 14 }      // the middle of the first control's 28 pt
                if !fill { Spacer(minLength: 0) }
            }
            .padding(.vertical, 8)
        }
    }
}

struct ProfilePage: View {
    @ObservedObject var state: SettingsState
    @ObservedObject var store: ProfileStore
    @ObservedObject private var waitingModel = WaitingModel.shared
    /// The profile's API key (the card shows its stand-in, its status and what it has cost; never the key).
    @ObservedObject private var keys = APIKeys.shared
    /// The last Add that didn't take, in words (kept until the next Add or another page).
    @State private var keyProblem: String?
    let profile: Profile
    @State private var name = ""
    @Environment(\.face) private var face

    private var switcher: AccountSwitcher { .shared }

    /// What the page draws: the profile's account list and the switcher's goal and notes for it (internal so the checks read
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
            apiKey: APIKeyWords.card(profile: profile, keys: keys, problem: keyProblem))
    }

    var body: some View {
        ProfileContent(model: model, actions: actions) {
            SWellField(placeholder: "Name", text: $name, width: 240, size: 16, weight: .semibold, onCommit: rename)
                .onAppear { name = profile.name; store.noteAccount(of: profile.id); WaitingModel.shared.reload() }
                .onChange(of: profile.id) { _ in name = profile.name }
        }
    }

    /// What the page's keys do (internal so the checks press them as they are wired, with the page's real store and switcher).
    var actions: ProfileActions {
        ProfileActions(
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
                case .added: keyProblem = nil
                case .notAKey: keyProblem = APIKeyWords.notAKey
                case .couldNotKeep: keyProblem = APIKeyWords.couldNotKeep
                }
            },
            removeKey: { keyProblem = keys.remove(profile: profile.id) ? nil : APIKeyWords.couldNotRemove },
            setKeyUse: { use in var p = profile; p.apiKeyUse = use.use; store.update(p) },
            remove: { confirmRemove() })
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

    private func rename() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n != profile.name else { name = profile.name; return }
        var p = profile; p.name = n; store.update(p)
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

/// A Claude Code folder found on this Mac and not a profile yet: the account signed in there, and the profile already
/// using that account, if one is (then it can't be added: one account, one profile).
struct FoundFolder: Identifiable {
    var path: String
    var email: String?
    var plan: String?
    var takenBy: String?
    var id: String { path }
}

/// Add a profile, in two parts: the folders found on this Mac (Add, Sign in… for one that isn't signed in, or why it
/// can't be added), and somewhere else (Choose a folder…, or a new account in a new folder you name).
struct AddContent<NewName: View>: View {
    let found: [FoundFolder]
    var problem: String? = nil
    var newFolder = "~/.claude-<name>"
    var canSignIn = false
    var add: (String) -> Void = { _ in }
    var signInFound: (String) -> Void = { _ in }
    var choose: () -> Void = {}
    var signInNew: () -> Void = {}
    var dismiss: () -> Void = {}
    @ViewBuilder let newName: NewName
    @Environment(\.face) private var face

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Add a profile").font(.system(size: 16, weight: .semibold)).foregroundStyle(face.text)
                Text("A profile is one Claude Code folder, with the account signed in there.").font(.system(size: 11.5)).foregroundStyle(face.muted)
            }
            .padding(.horizontal, 2)
            SCard(title: "Found on this Mac") {
                VStack(alignment: .leading, spacing: 8) {
                    if found.isEmpty {
                        Text("Every Claude Code folder on this Mac is a profile already.").font(.system(size: 11.5)).foregroundStyle(face.muted)
                    }
                    ForEach(found) { f in row(f) }
                }
                .padding(.bottom, 4)
            }
            SCard(title: "Somewhere else") {
                LineRow(title: "A folder Claude Code uses elsewhere", sub: "One set with CLAUDE_CONFIG_DIR, say.", first: true) {
                    Button("Choose a folder…", action: choose).buttonStyle(.sentenceKey())
                }
                if let problem {
                    NoticeBox(tone: .bad, title: problem) { Button("OK", action: dismiss) }.padding(.bottom, 6)
                }
                EngravedRule()
                VStack(alignment: .leading, spacing: 7) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("A new account, in a new folder").font(.system(size: 12.5)).foregroundStyle(face.text)
                        Text("Makes the folder and opens Claude Code's sign-in in Terminal.").font(.system(size: 11)).foregroundStyle(face.muted)
                    }
                    HStack(spacing: 8) {
                        newName
                        Text(newFolder).font(.system(size: 11, design: .monospaced)).foregroundStyle(face.muted).lineLimit(1)
                        Spacer(minLength: 8)
                        Button("Sign in…", action: signInNew).buttonStyle(.sentenceKey()).disabled(!canSignIn)
                    }
                }
                .padding(.vertical, 7)
            }
        }
    }

    private func row(_ f: FoundFolder) -> some View {
        HStack(spacing: 9) {
            LED(color: face.ok, lit: f.email != nil && f.takenBy == nil, size: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(tilde(f.path)).font(.system(size: 12.5, weight: .semibold, design: .monospaced)).foregroundStyle(face.text).lineLimit(1)
                Text(detail(f)).font(.system(size: 11)).foregroundStyle(face.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if f.takenBy == nil {
                if f.email != nil { Button("Add") { add(f.path) }.buttonStyle(.sentenceKey(next: true)) }
                else { Button("Sign in…") { signInFound(f.path) }.buttonStyle(.sentenceKey()) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(WellShape(well: face.win, radius: 7))
        .opacity(f.takenBy == nil ? 1 : 0.6)
    }

    private func detail(_ f: FoundFolder) -> String {
        guard let email = f.email else { return "Not signed in" }
        if let other = f.takenBy { return "\(email) is already on \(other): one account, one profile" }
        return ([email, f.plan].compactMap { $0 }).joined(separator: " · ")
    }
}

/// The + tile: the Claude Code folders found and not used yet, Choose a folder…, and a new account in a new folder.
struct AddPage: View {
    @ObservedObject var state: SettingsState
    @ObservedObject var store: ProfileStore
    @State private var newName = ""
    @State private var problem: String?
    @Environment(\.face) private var face

    var body: some View {
        let found = ClaudeFolder.found().filter { !store.uses($0) }.map { f -> FoundFolder in
            let a = ClaudeFolder.account(f)
            return FoundFolder(path: f, email: a?.email, plan: ClaudeFolder.plan(f), takenBy: a.flatMap { store.nameUsing($0) })
        }
        AddContent(found: found, problem: problem, newFolder: AddPage.folder(for: newName),
                   canSignIn: !newName.trimmingCharacters(in: .whitespaces).isEmpty,
                   add: { add($0) }, signInFound: signInFound, choose: choose, signInNew: signIn, dismiss: { problem = nil }) {
            SWellField(placeholder: "Name, e.g. Personal", text: $newName, width: 150, onCommit: { if !newName.trimmingCharacters(in: .whitespaces).isEmpty { signIn() } })
        }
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
    private func signInFound(_ f: String) {
        state.signIn(folder: f, opened: { add(f) }, couldNotStart: { problem = $0 })
    }

    private func add(_ folder: String, name: String? = nil) {
        guard !store.uses(folder) else { problem = "\(tilde(expand(folder))) is a profile already."; return }
        // one account, one profile: the folder's file is read as it is now, not as it was when the list was drawn
        if let a = ClaudeFolder.account(folder), let other = store.nameUsing(a) {
            problem = AddPage.refusedWords(folder: folder, email: a.email ?? "this account", profile: other)
            return
        }
        let p = Profile(id: ProfileStore.newID(folder, taken: store.profiles.map(\.id)), name: name ?? ClaudeFolder.suggestedName(folder), folder: tilde(expand(folder)))
        store.add(p)
        problem = nil
        state.page = .profile(p.id)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.showsHiddenFiles = true
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        panel.message = "Choose a Claude Code folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // only a Claude Code folder that is signed in: any other would get Claude Code's files written into it
        guard ClaudeFolder.usable(url.path) else {
            problem = "\(tilde(url.path)) isn't a signed-in Claude Code folder. Choose one that is signed in, or sign a new account in, below."
            return
        }
        add(url.path)
    }

    /// A new folder, and Claude Code in Terminal on it to sign in. The profile is there at once, "signing in".
    private func signIn() {
        let n = newName.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        let folder = AddPage.folder(for: n)
        guard !FileManager.default.fileExists(atPath: expand(folder)) else { problem = "\(folder) is there already: add it with Choose a folder…."; return }
        // the full look for claude can take a few seconds (the login shell): off the main thread
        DispatchQueue.global(qos: .userInitiated).async {
            let claude = ClaudeFinder.find()?.path
            DispatchQueue.main.async { startSignIn(name: n, folder: folder, claude: claude) }
        }
    }

    private func startSignIn(name n: String, folder: String, claude: String?) {
        // no claude: no folder made for nothing
        guard claude != nil else { problem = ClaudeInstall.missing + "."; return }
        // the new profile's one folder, made here first (ClaudeSignIn never makes one)
        do { try FileManager.default.createDirectory(atPath: expand(folder), withIntermediateDirectories: true) } catch {
            problem = "\(folder) can't be made: \(error.localizedDescription)"; return
        }
        state.signIn(folder: folder, opened: {
            add(folder, name: n)
            newName = ""
        }, couldNotStart: { problem = $0 })
    }
}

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

/// General: the sub-page the strip's track chose, APP (one card, one grid: every label on the left, every control in the
/// column beside them), CHAT (ChatCard) or SPEECH (speechCard, below), then one quiet strip for cl_quick's own data.
struct GeneralPage: View {
    @ObservedObject var state: SettingsState
    @ObservedObject var store: ProfileStore
    var sample: GeneralSample? = nil
    @State private var loginOn = SMAppService.mainApp.status == .enabled
    @State private var chats: [(Profile, Int, Int64)] = []
    @State private var own: Int64 = 0
    /// Remove… was confirmed: it is at work, and once is enough.
    @State private var removing = false
    /// Which Voice input choices can work here, once looked at (everything can until then, and in pictures and checks).
    @State private var voiceAvailability = QCVoiceInputAvailability()
    /// The voice languages each engine has on this Mac, and the language Dictation itself is set to, looked at the same time.
    @State private var voiceLists = QCVoiceLanguageLists()
    @Environment(\.face) private var face

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // (no page title: the tile and the APP | CHAT | SPEECH track in the strip say where this is)
            switch state.generalTab {
            case .app: appCard
            case .chat: ChatCard(state: state, store: store, sample: sample)
            case .speech: speechCard
            }
            HStack(spacing: 10) {
                Text(dataWords).font(.system(size: 11)).foregroundStyle(face.muted).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Show in Finder") { Files.reveal(Files.folder) }
                Button("Remove…") { confirmRemove() }
            }
            .buttonStyle(.sentenceKey())
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.white.opacity(0.05), lineWidth: 1))
        }
        .onAppear(perform: count)
        .onDisappear { state.stopRecording() }
    }

    /// App: one card, one grid (the shortcut, Blur addresses, Open at login, Updates).
    private var appCard: some View {
        SCard(title: "") {
            GridLine(label: "Shortcut", first: true) {
                VStack(alignment: .leading, spacing: 7) {
                    if let r = state.recording { recorderRow(r) }
                    else {
                        KeySegments(choices: shortcutChoices, selected: shortcutSelected, pick: pick)
                        shortcutNote
                    }
                }
            }
            GridLine(label: "Blur addresses") {
                VStack(alignment: .leading, spacing: 7) {
                    SSwitch(isOn: Binding(get: { state.settings.blurAddresses },
                                          set: { state.settings.blurAddresses = $0; state.save() }), on: "", off: "")
                    note(state.settings.blurAddresses
                         ? "Account addresses stay blurred until you click one."
                         : "Account addresses show in full.", face.muted)
                }
            }
            GridLine(label: "Open at login") {
                SSwitch(isOn: Binding(get: { sample?.login ?? loginOn }, set: { setLogin($0) }), on: "", off: "")
            }
            GridLine(label: "Updates") {
                VStack(alignment: .leading, spacing: 7) {
                    SSwitch(isOn: Binding(get: { state.settings.checkForUpdates },
                                          set: { state.settings.checkForUpdates = $0; state.save() }), on: "", off: "")
                    note(state.settings.checkForUpdates
                         ? "About once a day, asks GitHub for a newer version; the menu says so. Nothing is downloaded."
                         : "No check: cl_quick makes no request to GitHub.", face.muted)
                }
            }
        }
    }

    /// Speech: how you talk to the chat. One card: what Return does after dictation, the hold-to-talk key, and Voice input with
    /// its language. Each applies at once; the Voice input row looks at this Mac (macOS, the keyboard's language, the
    /// microphone, Dictation) while this page is on screen.
    private var speechCard: some View {
        SCard(title: "", line: "How you talk to the chat.") {
            GridLine(label: "Dictation", first: true) {
                VStack(alignment: .leading, spacing: 7) {
                    KeySegments(choices: [.init(id: QuickChatDictationReturn.showFirst.rawValue, title: "Shows text first"),
                                          .init(id: QuickChatDictationReturn.sendAtOnce.rawValue, title: "Sends at once")],
                                selected: state.settings.dictationReturn.rawValue) { id in
                        if let r = QuickChatDictationReturn(rawValue: id) { state.settings.dictationReturn = r; state.save() }
                    }
                    note(state.settings.dictationReturn == .showFirst
                         ? "Return after dictation shows the text; Return again sends it."
                         : "Return after dictation sends the text at once.", face.muted)
                }
            }
            // the second line of the Dictation row: one switch, off until chosen (a key that sends is a change in behaviour)
            GridLine(label: QCHoldWords.label) {
                VStack(alignment: .leading, spacing: 7) {
                    SSwitch(isOn: Binding(get: { state.settings.holdToTalk },
                                          set: { state.settings.holdToTalk = $0; state.save() }),
                            on: QCHoldWords.line, off: QCHoldWords.line)
                    note(QCHoldWords.note, face.muted)
                }
            }
            // the row is quick_ui's (QCVoiceInputRow): the choices drawn like the rows above (this page's track and key), a choice
            // that can't work here dimmed, and a quiet line under them
            GridLine(label: "Voice input") {
                QCVoiceInputRow(choice: state.settings.voiceInput, availability: voiceNow,
                                look: QCVoiceInputLook(legend: face.legend, trackLegend: face.trackLegend, legendShadow: face.legendShadow,
                                                       legendShadowY: face.legendShadowY, note: face.muted, link: face.soft),
                                language: voiceLanguage,
                                track: { WellShape(well: face.track, radius: 5) },
                                key: { RaisedShape(finish: face.key, radius: 3) },
                                pick: { c in state.settings.voiceInput = c; state.save() },
                                open: { QCVoice.openSettings($0) })
            }
        }
        .task { await lookAtVoice() }
        // the keyboard's language is what "On this Mac" works for: a change of input source while the page is open looks again
        .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String))) { _ in
            Task { await lookAtVoice() }
        }
        // Dictation or the microphone switched on in System Settings (the row's link opens it): coming back looks again
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await lookAtVoice() }
        }
    }

    /// Which Voice input choices can work here, looked at when the page opens (macOS, the language, the microphone's permission,
    /// whether Dictation is on): a choice that can't is dimmed and its reason is in the row. Not in a picture of the settings or
    /// in a check (they hold no Mac's facts).
    private func lookAtVoice() async {
        guard sample == nil, !QCQuiet.on else { return }
        voiceAvailability = await QCVoice.availability(QuickChat.voiceSystem, fixed: state.settings.voiceLanguage)
        voiceLists = await QCVoiceLanguageLists.look(QuickChat.voiceSystem)
    }

    /// What the row shows: a picture's own sample, else what was looked at.
    private var voiceNow: QCVoiceInputAvailability { sample?.voice ?? voiceAvailability }

    /// The language pop-up beside the engine keys: the list of each engine's languages, the choice, and the note when Dictation
    /// speaks another language than the one chosen. A picture holds its own sample lists.
    private var voiceLanguage: QCVoiceInputLanguage {
        let lists = sample?.voiceLists ?? voiceLists
        let engine = state.settings.voiceInput, current = state.settings.voiceLanguage
        let list = QCVoiceLanguages.list(supported: lists.supported, installed: lists.installed, dictation: lists.dictation, engine: engine)
        let usesDictation = current.map { QCVoiceLanguages.usesDictation($0, engine: engine) } ?? false
        return QCVoiceInputLanguage(
            shown: current.map { QCVoiceLanguages.shown($0, dictation: usesDictation) }, current: current, list: list,
            note: QCVoiceLanguages.dictationNote(current, engine: engine, own: lists.dictationOwn, availability: voiceNow), asPicture: sample != nil,
            pick: { l in
                state.settings.voiceLanguage = l; state.save()
                Task { await lookAtVoice() }          // what On this Mac can do for the new language
            },
            openDictation: { QCVoice.openSettings(.dictation) })
    }

    /// Incognito in one sentence, the size of cl_quick's own files, and old chats from earlier versions while any are left.
    private var dataWords: String {
        let n = chats.reduce(0) { $0 + $1.1 }, b = chats.reduce(Int64(0)) { $0 + $1.2 }
        return "Quick chats are incognito: nothing is saved on this Mac. cl_quick's own settings, \(Files.size(sample?.own ?? own))."
            + (n == 0 ? "" : " Old quick chats from earlier versions: \(n), \(Files.size(b)).")
    }

    // MARK: The shortcut (Record another…'s listening is SettingsState's, so closing the window ends it)

    /// The three Space shortcuts, Other… (the recorded one, when it's none of them: a ⌃Space kept from an older version shows
    /// as itself there) and Off.
    private var shortcutChoices: [KeySegments.Choice] { Self.shortcutChoices(for: state.settings.shortcut) }
    /// (a check reads them)
    static func shortcutChoices(for s: QuickChatShortcut) -> [KeySegments.Choice] {
        QuickChatShortcut.presets.map { .init(id: $0.id, title: $0.title) }
            + [.init(id: "record", title: s.isPreset ? "Other…" : s.title), .init(id: "off", title: "Off")]
    }

    private var shortcutSelected: String {
        !state.settings.shortcutOn ? "off" : state.settings.shortcut.isPreset ? state.settings.shortcut.id : "record"
    }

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

    @ViewBuilder private func recorderRow(_ r: QuickChatShortcut?) -> some View {
        HStack(spacing: 6) {
            DisplayWindow(text: r?.title ?? "Press the shortcut…", tone: r == nil ? .amber : .normal, height: 22, size: 10)
            if let r, r.refused == nil {
                Button(r.clash() == nil ? "Keep" : "Keep anyway") { state.settings.shortcutOn = true; state.stopRecording(keep: r) }
                    .buttonStyle(.sentenceKey(next: true))
            }
            if r != nil { Button("Record again") { state.recording = .some(nil) } }
            Button("Cancel") { state.stopRecording() }
        }
        .buttonStyle(.sentenceKey())
        if let r {
            if let why = r.refused { note(why, face.danger, lamp: true) }
            else if let c = r.clash() { note(c + " Keep it anyway, or record another.", face.caution, lamp: true) }
        } else {
            note("Hold ⌘, ⌃ or ⌥ and press a key. Esc cancels.", face.muted)
        }
    }

    /// Only what needs saying, with a one-click way out: macOS refused the key when it was registered (what it said, as
    /// it is), or one of macOS's own shortcuts uses it. Other apps' shortcuts can't be read, so nothing is guessed.
    @ViewBuilder private var shortcutNote: some View {
        let s = state.settings.shortcut
        if state.settings.shortcutOn {
            if let st = sample != nil ? sample?.registered : QuickChat.shared.shortcutState, st != "on" {
                wayOut(st, face.danger, from: s)
            } else if let c = sample != nil ? sample?.clash : s.clash() {
                wayOut(c, face.caution, from: s)
            } else if let i = s.info {
                wayOut(i, face.caution, from: s)
            }
        }
    }

    /// A line under the shortcut and, under it, the first preset none of macOS's own shortcuts uses (another app may
    /// still use it: those can't be read).
    private func wayOut(_ words: String, _ color: Color, from s: QuickChatShortcut) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            note(words, color, lamp: true)
            if let free = QuickChatShortcut.presets.first(where: { $0 != s && $0.clash() == nil }) {
                Button("Pick \(free.title) instead") { pick(free.id) }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.hex(0x9cc7ff))
                    .padding(.leading, 12)
            }
        }
    }

    private func note(_ t: String, _ c: Color, lamp: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if lamp { LED(color: c, size: 6).alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 1 } }
            Text(t).font(.system(size: 11)).foregroundStyle(c == face.muted ? c : c.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func setLogin(_ on: Bool) {
        guard sample == nil else { return }
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
        loginOn = SMAppService.mainApp.status == .enabled
    }

    private func count() {
        guard sample == nil else { return }
        let list = store.profiles
        DispatchQueue.global(qos: .utility).async {
            let c = list.map { p -> (Profile, Int, Int64) in let x = Files.chats(p); return (p, x.count, x.bytes) }
            let o = Files.ownBytes()
            DispatchQueue.main.async { chats = c.filter { $0.1 > 0 }; own = o }
        }
    }

    private func confirmRemove() {
        let n = chats.reduce(0) { $0 + $1.1 }
        let a = NSAlert()
        a.messageText = "Move cl_quick's data to the Trash?"
        let old = n == 0 ? "" : "\(n == 1 ? "1 old quick chat" : "\(n) old quick chats") saved by earlier versions and "
        a.informativeText = "This moves \(old)cl_quick's profiles, settings (your custom instructions too), usage readings and work folders to the Trash. Waiting on you and Open at login turn off, and cl_quick quits. cl_audit, your Claude Code folders, their sign-ins and their other sessions stay; you can bring these back from the Trash."
            + (store.profiles.contains { APIKeys.shared.has($0.id) } ? " API keys added here are deleted from the Keychain, not moved, so they can't be brought back." : "")
        a.addButton(withTitle: "Move to Trash"); a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn, !removing else { return }
        removing = true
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

/// General ▸ CHAT: what new chats start with. One card: the model and thinking, links and search, and the user's own
/// instructions. Each applies to a new chat; an open chat keeps what it started with. It never changes the window's
/// height with what is typed: the box has a fixed height and scrolls inside itself, with the built-in text above the user's.
struct ChatCard: View {
    @ObservedObject var state: SettingsState
    @ObservedObject var store: ProfileStore
    var sample: GeneralSample? = nil
    /// Claude Code gave a new list of models: drawn again.
    @State private var modelsTick = 0
    /// The part of the Instructions box in view (it opens on Custom), which link is lit; and the last jump asked for.
    @State private var active: QuickChatInstructions.Part = .custom
    @State private var jump: SJump?
    @State private var jumpID = 0
    @Environment(\.face) private var face

    var body: some View {
        SCard(title: "", line: "What new chats start with. Changes apply to new chats; open chats keep theirs.") {
            // the newest of each family the default profile's account has, by name; its model's thinking steps
            let list = models, family = QuickChatModels.resolve(state.settings.model, in: list).family
            let think = ModelCatalog.thinking(state.settings.thinking, family: family, list: list)
            GridLine(label: "Model", first: true) {
                KeySegments(choices: ModelCatalog.choices(list).map { .init(id: $0.choice.rawValue, title: $0.title) },
                            selected: family.rawValue) { id in
                    if let m = QuickChatModelChoice(rawValue: id) { state.settings.model = m; state.save() }
                }
            }
            GridLine(label: "Thinking") {
                KeySegments(choices: think.steps.map { .init(id: $0.rawValue, title: $0.title) },
                            selected: think.now.rawValue) { id in
                    if let t = QuickChatThinking(rawValue: id) { state.settings.thinking = t; state.save() }
                }
            }
            GridLine(label: "Links and search") {
                SSwitch(isOn: Binding(get: { state.settings.webLinks },
                                      set: { state.settings.webLinks = $0; state.save() }),
                        on: "Claude can open links and search; pages count toward usage.",
                        off: "Claude can't open links or search; links stay text.")
            }
            GridLine(label: "Instructions", fill: true) { instructionsField }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelCatalog.changed)) { _ in modelsTick += 1 }
    }

    /// Claude Code's list for the default profile's account in use (new chats start there), as last given; nil before
    /// a chat on it has started once.
    private var models: [QuickChatModelEntry]? {
        _ = modelsTick
        if let sample { return sample.models }
        guard let p = store.profile(state.settings.defaultProfile) ?? store.profiles.first else { return nil }
        return ModelCatalog.shared.list(profile: p.id, account: AccountBook.processAccount(store.inUse(p)?.key))
    }

    /// The user's own lines, added after the fixed instructions of a new chat: saved as they are typed, in a box of about
    /// seven lines that scrolls and shows the built-in text read-only above them (the web or the no-web one, by Links and
    /// search, swapped live); at most 1,000 characters of their own, with a live counter.
    private var instructionsField: some View {
        let n = state.settings.instructions.count
        let counter: Color = { switch QuickChatInstructions.level(n) {
            case .plain: return face.muted
            case .near: return Color.hex(0xffb24a)
            case .full: return Color.hex(0xff7b7b) } }()
        // a picture draws the box scrolled to the part its page names (chat-custom: Custom; chat-builtin: Built in)
        let shownPart = sample?.part ?? active
        return VStack(alignment: .leading, spacing: 7) {
            SJumpLinks(active: shownPart) { part in jumpID += 1; jump = SJump(part: part, id: jumpID) }
                .frame(height: 28, alignment: .center)
            SInstructionsBox(placeholder: "For example: “Answer in Ukrainian.” “Prefer tables for comparisons.”",
                             text: Binding(get: { state.settings.instructions },
                                           set: { state.settings.instructions = QuickChatInstructions.clamp($0); state.save() }),
                             builtIn: QuickChatCommand.fixedPrompt(web: state.settings.webLinks),
                             active: $active, jump: jump, limit: QuickChatInstructions.limit, label: "Instructions",
                             drawnAt: shownPart)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                // one line always (the counter's words change at the limit, and nothing here may change the page's height)
                Text("Built-in text is sent first, then yours. Applies to new chats.").font(.system(size: 11)).foregroundStyle(face.muted)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Text(QuickChatInstructions.counter(n)).font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(counter).fixedSize()
                    .accessibilityLabel("\(n) of \(QuickChatInstructions.limit) characters")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - A picture of it, for checking (`--render-settings OUT.png PAGE`)

enum SettingsRender {
    @MainActor static func write(to path: String, page: String) {
        // "<page>-narrow": the window at its least width, 600 pt less a scroll bar's 15 (SettingsRoot's minWidth)
        let narrow = page.hasSuffix("-narrow")
        let page = narrow ? String(page.dropLast("-narrow".count)) : page
        let st = SettingsState()
        SWellField.drawing = true
        let view: AnyView
        let now = Date()
        var lvl = QuickChatLevel(); lvl.week = 62; lvl.weekResets = now.addingTimeInterval(3 * 86400); lvl.at = now
        // sample accounts only: the one in use with both limits, standby ones with their week as last reported
        func level(_ five: Double?, _ week: Double, ago: TimeInterval = 0) -> QuickChatLevel {
            var l = QuickChatLevel()
            l.fiveHour = five; l.fiveHourResets = five == nil ? nil : now.addingTimeInterval(2.5 * 3600)
            l.week = week; l.weekResets = now.addingTimeInterval(3 * 86400 - ago); l.at = now.addingTimeInterval(-ago)
            return l
        }
        let alex = AccountEntry(id: "u1", email: "alex@example.com", plan: "Max", inUse: true, level: level(34, 62, ago: 600))
        let kim = AccountEntry(id: "u2", email: "kim@example.org", inUse: false, level: nil, lastSeen: now.addingTimeInterval(-2 * 86400 - 600))
        let lee = AccountEntry(id: "u3", email: "lee@example.com", inUse: false, level: nil, lastSeen: now.addingTimeInterval(-9 * 86400))
        let goal = SwitchGoal(profileID: "main", profileName: "Main", folder: "~/.claude", wantedKey: AccountKey(account: "u2"),
                              wantedEmail: "kim@example.org", fromKey: AccountKey(account: "u1"), fromEmail: "alex@example.com", origin: .settings)
        var tiles: [SettingsTiles.Item] = [.init(id: "main", name: "Main", sub: "default · alex@example.com", lamp: .ok),
                                           .init(id: "work", name: "Work", sub: "sam@work.example", lamp: .ok)]
        var at: SettingsPage = .profile("main")
        func profile(_ m: ProfileModel) -> AnyView {
            AnyView(ProfileContent(model: m) {
                Text(m.name).font(.system(size: 16, weight: .semibold)).padding(.horizontal, 7).frame(width: 240, height: 29, alignment: .leading)
                    .background(WellShape(well: FaceTheme.std.win, radius: 4))
            })
        }
        // an add: no account wanted (no address), the folder on alex as it began
        let adding = SwitchGoal(profileID: "main", profileName: "Main", folder: "~/.claude", wantedKey: nil, wantedEmail: nil,
                                fromKey: AccountKey(account: "u1"), fromEmail: "alex@example.com", origin: .settings)
        /// kim (Pro) in use now with alex on standby: what an add that landed on a new account, or on one that was on standby, looks like
        func kimInUse() -> (entries: [AccountEntry], tile: SettingsTiles.Item) {
            var k = kim; k.inUse = true; k.plan = "Pro"; k.lastSeen = now
            var a = alex; a.inUse = false; a.plan = nil; a.level = nil; a.lastSeen = now.addingTimeInterval(-30)
            return ([k, a], .init(id: "main", name: "Main", sub: "default · kim@example.org", lamp: .ok))
        }
        // (the profile's page as the app draws it: with its API key card, the compact row while there is no key)
        let main = ProfileModel(name: "Main", path: "~/.claude", entries: [alex, kim], isDefault: true,
                                apiKey: QCAPIKeyValue(profile: "Main", mask: nil))
        switch page {
        case "profile", "accounts":
            view = profile(main)
        case "profile-nocard":
            // the same page with no API key card at all (what the page was before the key: the height rule's baseline)
            var bare = main; bare.apiKey = nil
            view = profile(bare)
        case "api-key", "api-key-open", "api-key-set", "api-key-failed", "api-key-refused", "api-key-always", "api-key-remove-failed":
            // the API key card under Accounts (the key is a made-up sample; the card never has more than its stand-in):
            // none yet, one added and not yet used, one that works (spent this month), one that didn't, a paste that wasn't a key
            let mask = "sk-ant-…4f2a"
            let value: QCAPIKeyValue
            switch page {
            case "api-key": value = QCAPIKeyValue(profile: "Main", mask: nil)          // the compact row
            case "api-key-open": value = QCAPIKeyValue(profile: "Main", mask: nil, fieldOpen: true)          // Add key clicked: the paste field
            case "api-key-refused": value = QCAPIKeyValue(profile: "Main", mask: nil, problem: APIKeyWords.notAKey)
            case "api-key-set": value = QCAPIKeyValue(profile: "Main", mask: mask, status: .works, use: .whenFull, spent: APIKeyWords.money(12.4))
            case "api-key-always": value = QCAPIKeyValue(profile: "Main", mask: mask, status: .notChecked, use: .always, spent: APIKeyWords.money(0))
            case "api-key-remove-failed":
                // Remove was clicked and the Keychain wouldn't delete the key: it is still there, and the card says so
                value = QCAPIKeyValue(profile: "Main", mask: mask, status: .works, use: .whenFull, spent: APIKeyWords.money(12.4), problem: APIKeyWords.couldNotRemove)
            default: value = QCAPIKeyValue(profile: "Main", mask: mask, status: .failed, use: .never, spent: APIKeyWords.money(3.5))
            }
            view = profile(ProfileModel(name: "Main", path: "~/.claude", entries: [alex], isDefault: true, apiKey: value))
        case "accounts-one":
            // one account only
            view = profile(ProfileModel(name: "Main", path: "~/.claude", entries: [alex], isDefault: true))
        case "accounts-adding":
            // Add an account… clicked: the sign-in is open in Terminal, no address asked (the key is dimmed while it is waited for)
            tiles[0] = .init(id: "main", name: "Main", sub: "default · adding…", lamp: .waiting)
            view = profile(ProfileModel(name: "Main", path: "~/.claude", entries: [alex], waiting: adding, isDefault: true))
        case "accounts-added", "accounts-back", "accounts-added-also":
            // the browser signed in as another account: a new one (kim), kim who was on standby here (no second row), or sam,
            // who is in use on Work too (the line for a shared account)
            var (entries, tile) = kimInUse()
            var added = SwitchAdded(address: "kim@example.org", previous: "alex@example.com", wasOnStandby: false, alsoOn: nil)
            if page == "accounts-back" { added.wasOnStandby = true }
            if page == "accounts-added-also" {
                entries[0] = AccountEntry(id: "u5", email: "sam@work.example", plan: "Team", inUse: true, level: nil)
                added = SwitchAdded(address: "sam@work.example", previous: "alex@example.com", wasOnStandby: false, alsoOn: "Work")
                tile = .init(id: "main", name: "Main", sub: "default · sam@work.example", lamp: .ok)
            }
            tiles[0] = tile
            view = profile(ProfileModel(name: "Main", path: "~/.claude", entries: entries, added: added, isDefault: true))
        case "accounts-same":
            // the browser signed in as the account already in use: amber, with Try again and OK
            view = profile(ProfileModel(name: "Main", path: "~/.claude", entries: [alex],
                                        ended: SwitchEnded(goal: adding, reason: .sameAccount(address: "alex@example.com")), isDefault: true))
        case "accounts-two":
            view = profile(ProfileModel(name: "Main", path: "~/.claude", entries: [alex, kim, lee], isDefault: true))
        case "accounts-switching":
            var k = kim; k.signing = true
            tiles[0] = .init(id: "main", name: "Main", sub: "default · switching…", lamp: .waiting)
            view = profile(ProfileModel(name: "Main", path: "~/.claude", entries: [alex, k], waiting: goal, isDefault: true))
        case "accounts-wrong", "accounts-wrong-also":
            // the browser signed in someone else: robin is in use now, alex went to standby (and robin is also in use on Work)
            let robin = AccountEntry(id: "u4", email: "robin@example.net", plan: "Pro", inUse: true, level: nil)
            var a = alex; a.inUse = false; a.plan = nil; a.level = nil; a.lastSeen = now.addingTimeInterval(-30)
            tiles[0] = .init(id: "main", name: "Main", sub: "default · robin@example.net", lamp: .ok)
            let also: String? = page == "accounts-wrong-also" ? "Work" : nil
            view = profile(ProfileModel(name: "Main", path: "~/.claude", entries: [robin, a, kim],
                                        ended: SwitchEnded(goal: goal, reason: .wrongAccount(signedIn: "robin@example.net", alsoOn: also)), isDefault: true))
        case "accounts-timedout", "accounts-declined", "accounts-unverified", "accounts-failed":
            // no sign-in in 10 minutes; declined in the browser; signed in but not confirmed; Claude Code's login failed
            let reason: SwitchEndReason = page == "accounts-declined" ? .declined : page == "accounts-unverified" ? .unverified
                : page == "accounts-failed" ? .failed(.loginFailed(status: 1)) : .timedOut
            view = profile(ProfileModel(name: "Main", path: "~/.claude", entries: [alex, kim], ended: SwitchEnded(goal: goal, reason: reason), isDefault: true))
        case "accounts-again":
            view = profile(ProfileModel(name: "Main", path: "~/.claude", entries: [alex, kim], signedAgain: "alex@example.com", isDefault: true))
        case "accounts-stopped":
            var a = alex; a.problem = .stopped
            tiles[0] = .init(id: "main", name: "Main", sub: "default · alex@example.com", lamp: .broken)
            view = profile(ProfileModel(name: "Main", path: "~/.claude", entries: [a, kim], isDefault: true))
        case "accounts-signedout", "accounts-signing":
            // a folder with no account signed in (its earlier account on standby), or its sign-in being waited for
            var a = alex; a.inUse = false; a.plan = nil; a.level = nil; a.lastSeen = now.addingTimeInterval(-3 * 3600)
            let signing = page == "accounts-signing"
            tiles[0] = .init(id: "main", name: "Main", sub: "default · " + (signing ? "switching…" : "signed out"), lamp: signing ? .waiting : .broken)
            view = profile(ProfileModel(name: "Main", path: "~/.claude", entries: [a], folderSignedOut: true, folderSigning: signing, isDefault: true))
        case "accounts-other":
            // a profile that isn't the default
            at = .profile("work")
            let sam = AccountEntry(id: "u5", email: "sam@work.example", plan: "Team", inUse: true, level: level(8, 18, ago: 3 * 3600))
            view = profile(ProfileModel(name: "Work", path: "~/.claude-work", entries: [sam], inPicker: false))
        case "accounts-forget", "accounts-confirm":
            // Forget…'s question, or Switch…'s (what a switch affects): alerts, so drawn here from their words
            let confirm = page == "accounts-confirm"
            view = AnyView(VStack(alignment: .leading, spacing: 14) {
                profile(main)
                VStack(alignment: .leading, spacing: 8) {
                    Text(confirm ? "Switch Main to this account?" : ForgetWords.title("kim@example.org")).font(.system(size: 13, weight: .bold))
                    Text(confirm ? AccountBook.switchWords(folder: "~/.claude", isDefault: true)
                                 : ForgetWords.detail(profile: "Main")).font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
                    // the switch question's address sits under its words, blurred until it is clicked (the real alert's accessory)
                    if confirm { BlurredAddress(address: "kim@example.org", size: 13) }
                    HStack(spacing: 8) {
                        Spacer()
                        Button("Cancel") {}
                        Button(confirm ? "Switch" : "Forget") {}
                    }.buttonStyle(.sentenceKey())
                }
                .padding(16).frame(width: 340)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.2)))
                .frame(maxWidth: .infinity)
            })
        case "add", "first", "add-refused", "add-empty":
            // the + tile: folders found (one to add, one not signed in, one whose account is on Work); after a chosen
            // folder was refused; with nothing left to add; the first run (no profiles yet)
            at = .add
            if page == "first" { tiles = [] }
            let found: [FoundFolder] = page == "add-empty" ? [] : [
                FoundFolder(path: "~/.claude-lab", email: "lee@example.com", plan: "Pro"),
                FoundFolder(path: "~/.claude-test", email: nil),
                FoundFolder(path: "~/.claude-old", email: "sam@work.example", takenBy: "Work")]
            view = AnyView(AddContent(found: page == "first" ? [FoundFolder(path: "~/.claude", email: "alex@example.com", plan: "Max")] + found.dropLast() : found,
                                      problem: page == "add-refused" ? AddPage.refusedWords(folder: "~/Projects/.claude-x", email: "sam@work.example", profile: "Work") : nil,
                                      newFolder: AddPage.folder(for: "Personal"), canSignIn: true) {
                SWellField(placeholder: "Name, e.g. Personal", text: .constant("Personal"), width: 150)
            })
        default:
            // General with sample settings: ⌃⇧Space with nothing to say, ⌘Space clashing with macOS's Spotlight (general-clash),
            // a ⌃Space kept from an older version, shown as Other… with its note (general-kept), ⌥Space with its
            // non-breaking-space line (general-nbsp), the shortcut off, Other… listening for keys, and ⌥Space refused by macOS
            // when registered
            at = .general
            st.generalTab = page.hasPrefix("speech") ? .speech : page.hasPrefix("chat") ? .chat : .app
            st.settings.shortcut = page == "general-clash" ? .commandSpace : page == "general-taken" || page == "general-nbsp" ? .optionSpace
                : page == "general-kept" ? .controlSpace : .standard
            st.settings.shortcutOn = page != "general-off"
            st.settings.model = .haiku
            st.settings.thinking = .off
            if page == "general-recording" { st.recording = .some(nil) }
            // the words as clash() and registering put them
            // Claude Code's list as an account might give it: "default", an alias that isn't the newest (fable is 5.1,
            // 5.2 exists), older versions; general-nolist is a first run, before any list; general-fable picks Fable at
            // Max, general-haiku Haiku, whose model takes fewer steps (Max is clamped to High)
            let models: [QuickChatModelEntry] = [
                .init(value: "default", displayName: "Opus 5.5", efforts: ["low", "medium", "high", "xhigh", "max"]),
                .init(value: "opus", displayName: "Opus 5.5", description: "For the hardest work", efforts: ["low", "medium", "high", "xhigh", "max"]),
                .init(value: "claude-fable-5-2", displayName: "Fable 5.2", description: "Newest Fable", efforts: ["low", "medium", "high", "xhigh", "max"]),
                .init(value: "sonnet", displayName: "Sonnet 5.5", description: "For everyday work", efforts: ["low", "medium", "high", "xhigh"]),
                .init(value: "haiku", displayName: "Haiku 5.5", description: "Fastest", efforts: ["low", "medium", "high"]),
                .init(value: "fable", displayName: "Fable 5.1", efforts: ["low", "medium", "high", "xhigh", "max"]),
                .init(value: "claude-opus-4-8", displayName: "Opus 4.8", efforts: ["low", "medium", "high"])]
            if page == "general-fable" { st.settings.model = .fable; st.settings.thinking = .max }
            // General ▸ Speech: speech (the defaults); the Voice input row's cases (speech-voice-off: Automatic with macOS
            // Dictation turned off and its link, speech-voice-ru: On this Mac chosen with Russian on the keyboard,
            // speech-voice-mic: its microphone refused, with its link, speech-voice-none: Russian and Dictation off too)
            // (a picture holds the choice with the longest note, macOS Dictation's two lines, not the one saved on this Mac)
            var voice = QCVoiceInputAvailability()
            st.settings.voiceInput = .dictation
            if page == "speech-voice-off" { st.settings.voiceInput = .automatic; voice.dictation = .off }
            if page == "speech-voice-mic" { st.settings.voiceInput = .onThisMac; voice.onThisMac = .microphone }
            if page == "speech-voice-ru" || page == "speech-voice-none" { st.settings.voiceInput = .onThisMac; voice.onThisMac = .language("Russian") }
            if page == "speech-voice-none" { voice.dictation = .off }
            // the fixed voice language: speech-voice-uk (Ukrainian from the Dictation group under Automatic, which Dictation speaks
            // as English (UK): the reason and the note together, the longest the line gets), speech-voice-gb (Portuguese (BR) fixed
            // with macOS Dictation chosen: the pop-up's longest key, with the note that Dictation speaks English (UK))
            let voiceLists = QCVoiceLanguageLists(dictationOwn: ["en_GB"])
            if page == "speech-voice-uk" {
                st.settings.voiceInput = .automatic; st.settings.voiceLanguage = QCVoiceLanguage(id: "uk", group: .dictation)
                voice.onThisMac = .language("Ukrainian")
            }
            if page == "speech-voice-gb" {
                st.settings.voiceInput = .dictation; st.settings.voiceLanguage = QCVoiceLanguage(id: "pt-BR", group: .onThisMac)
            }
            if page == "general-haiku" { st.settings.thinking = .max }
            if page.hasSuffix("noweb") { st.settings.webLinks = false }
            // General ▸ Chat, with Custom instructions in sample text only: chat (empty box), chat-custom (the example),
            // chat-noweb (the same, Links and search off: the other built-in text), chat-builtin (the box scrolled to Built in),
            // chat-builtin-noweb, chat-near (962 characters: the counter amber), chat-limit (1,000: red)
            if page.hasPrefix("chat-") {
                let lines = ["Answer in Ukrainian unless I write in another language.", "Prefer tables when comparing things.",
                             "Keep code comments short and in English.", "Use metric units and 24-hour times.",
                             "When I ask for a command, give the command first and one line of explanation.", "Don't repeat my question back to me.",
                             "If a request is ambiguous, ask one short question before answering.", "Write dates as 21 Nov 2026.",
                             "Avoid emoji and exclamation marks.", "Show file paths and commands in code formatting.",
                             "Keep answers under ten lines unless I ask for more.", "Give the short answer first, then the reasoning.",
                             "When you are unsure, say so and say what would settle it.", "Use the second person and a friendly, plain tone.",
                             "Never end with an offer to help further.", "Use numbered steps for anything I have to do in order.",
                             "Name the tool or setting exactly as it appears on screen.",
                             "Put a short summary at the top of any answer longer than a paragraph.",
                             "Keep names, numbers and quotes exactly as I wrote them.", "Use a table only when there are three or more things to compare."]
                let long = lines.joined(separator: "\n")
                switch page {
                case "chat-near": st.settings.instructions = String(long.prefix(962))
                case "chat-limit":
                    st.settings.instructions = String((long + "\nSpell out acronyms the first time you use them in an answer, then use the short form.").prefix(1000))
                default: st.settings.instructions = lines.prefix(2).joined(separator: "\n") + "\nKeep code comments short."
                }
            }
            let sample = GeneralSample(clash: page == "general-clash" ? QuickChatShortcut.commandSpace.title + " opens Spotlight in macOS."
                                           : page == "general-kept" ? QuickChatShortcut.controlSpace.title + " switches to the previous input source in macOS." : nil,
                                       registered: page == "general-taken" ? QuickChatShortcut.optionSpace.title + " is taken by another app." : nil,
                                       models: page == "general-nolist" ? nil : models,
                                       part: page.contains("builtin") ? .builtIn : .custom,
                                       voice: voice, voiceLists: voiceLists)
            view = AnyView(GeneralPage(state: st, store: ProfileStore.shared, sample: sample))
        }
        let whole = VStack(alignment: .leading, spacing: 14) {
            SettingsTiles(profiles: tiles, page: at, tab: .constant(st.generalTab))
            view
        }
        let r = ImageRenderer(content: whole.padding(18).frame(width: narrow ? 585 : 640).face(.std)
            .background(RaisedShape(finish: FaceTheme.std.chassis, radius: 0)))
        r.scale = 2
        if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}
