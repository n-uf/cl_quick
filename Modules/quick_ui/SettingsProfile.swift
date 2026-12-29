// The UI module (Modules/quick_ui): Settings ▸ a profile. Its page in three layers: its name and folder; its accounts (the one in use with
// its 5 hours and week, standby ones with when they were last in use, Add an account…); how the chat uses it (the default, the picker,
// "Waiting on you"); then Remove. Values and closures: who is signed in, what a switch came to and its words are the app's.

import AddressPrivacy
import AppKit
import ProfileCore
import SwiftUI
import cl_ui

// MARK: - What it shows

/// One account of a profile, as its card draws it.
public struct AccountValue: Identifiable {
    public var id: String
    public var email: String
    /// The one signed in to the folder now; the others are standby.
    public var inUse: Bool
    /// The line under the address: the plan, when the numbers were read; on standby, when it was last in use.
    public var detail: String
    /// The account in use only: its limits as they show now; nil: none yet.
    public var limits: ProfileDisplay?
    /// A sign-in for it is being waited for.
    public var signing: Bool
    /// The account in use, when its sign-in is broken: said in a line, with Sign in again…. Nil: it works, no button.
    public var problem: String?
    public init(id: String, email: String, inUse: Bool, detail: String, limits: ProfileDisplay? = nil, signing: Bool = false, problem: String? = nil) {
        self.id = id; self.email = email; self.inUse = inUse; self.detail = detail; self.limits = limits; self.signing = signing; self.problem = problem
    }
}

/// One notice at the top of a profile's accounts: a sign-in being waited for, or what one came to. Addresses in it are blurred until
/// they are clicked.
public struct SwitchNoticeValue {
    public struct Key {
        /// The words, and an address after them ("Try again as ", the address).
        let title: String
        let address: String?
        let press: () -> Void
        public init(_ title: String, address: String? = nil, press: @escaping () -> Void) { self.title = title; self.address = address; self.press = press }
    }
    let tone: SettingsTone
    let words: QCWords
    /// What to do in the browser, in order.
    let steps: [QCWords]
    let keys: [Key]
    public init(tone: SettingsTone, words: QCWords, steps: [QCWords] = [], keys: [Key]) { self.tone = tone; self.words = words; self.steps = steps; self.keys = keys }
}

/// "Waiting on you" for a profile: the row, its one-time Allow while it is asked, and what went wrong.
public struct WaitingSwitchValue {
    public var title: String
    public var sub: String
    /// The switch is lit: on, or on while the Allow box is open.
    public var lit: Bool
    /// A change is under way: the switch waits.
    public var busy: Bool
    /// The Allow box is open under the row; nil: it isn't.
    public var asking: WaitingAllowValue?
    public var problem: String?
    public init(title: String, sub: String, lit: Bool, busy: Bool, asking: WaitingAllowValue?, problem: String?) {
        self.title = title; self.sub = sub; self.lit = lit; self.busy = busy; self.asking = asking; self.problem = problem
    }
}

/// What a profile's page shows.
public struct ProfileValue {
    public var id: String
    public var name: String
    /// Its folder as it is written ("~/.claude"), and what a switch moves there ("Claude Code in Terminal and editors").
    public var path: String
    public var moves: String
    /// The account in use first (none when the folder is signed out), then the standby ones.
    public var accounts: [AccountValue]
    /// No account signed in to the folder; `folderSigning`: its sign-in (Sign in again… or a new folder) is waited for.
    public var folderSignedOut: Bool
    public var folderSigning: Bool
    /// A switch or an add is waited for; `busy`: that, or the folder's sign-in (switching and adding wait).
    public var switching: Bool
    public var busy: Bool
    public var notice: SwitchNoticeValue?
    public var isDefault: Bool
    public var inPicker: Bool
    /// "Waiting on you" for this profile; nil: the page has no such row (pictures).
    public var waitOnYou: WaitingSwitchValue?
    /// The "API key" card under Accounts; nil: the page has no such card (pictures that don't show it).
    public var apiKey: QCAPIKeyValue?
    /// Off: cl_quick leaves the profile alone. Its page stays whole; how the chat uses it is dimmed, as it was left.
    public var enabled: Bool

    public init(id: String, name: String, path: String, moves: String, accounts: [AccountValue], folderSignedOut: Bool, folderSigning: Bool, switching: Bool,
                busy: Bool, notice: SwitchNoticeValue?, isDefault: Bool, inPicker: Bool, waitOnYou: WaitingSwitchValue?, apiKey: QCAPIKeyValue?, enabled: Bool = true) {
        self.enabled = enabled
        self.id = id; self.name = name; self.path = path; self.moves = moves; self.accounts = accounts; self.folderSignedOut = folderSignedOut
        self.folderSigning = folderSigning; self.switching = switching; self.busy = busy; self.notice = notice; self.isDefault = isDefault; self.inPicker = inPicker
        self.waitOnYou = waitOnYou; self.apiKey = apiKey
    }
}

/// What a profile's page does (nothing, in a picture). An account is named by its id.
public struct ProfilePageActions {
    /// The page came on screen.
    public var appeared: () -> Void = {}
    public var rename: (String) -> Void = { _ in }
    /// Enabled in cl_quick, or disabled: nothing of the profile is lost either way.
    public var setEnabled: (Bool) -> Void = { _ in }
    public var reveal: () -> Void = {}
    public var showTerminal: () -> Void = {}
    public var switchTo: (String) -> Void = { _ in }
    public var forget: (String) -> Void = { _ in }
    public var signInAgain: () -> Void = {}
    /// Add an account…: Claude Code's sign-in at once, whoever signs in is the account added.
    public var addAccount: () -> Void = {}
    public var signInSignedOut: () -> Void = {}
    public var makeDefault: () -> Void = {}
    public var setInPicker: (Bool) -> Void = { _ in }
    /// The "Waiting on you" switch: on opens the one-time Allow (nothing is added yet), off removes it; Cancel and Allow answer the box.
    public var setWaiting: (Bool) -> Void = { _ in }
    public var cancelWaiting: () -> Void = {}
    public var allowWaiting: () -> Void = {}
    /// The API key card: Add key (the pasted text, handed over once), Remove, and the "Use it" choice.
    public var addKey: (String) -> Void = { _ in }
    public var removeKey: () -> Void = {}
    public var setKeyUse: (QCKeyUse) -> Void = { _ in }
    public var remove: () -> Void = {}
    public init() {}
}

// MARK: - The page

/// A profile's page in the window: its content, with the name in a field that renames it.
struct ProfileForm: View {
    let value: ProfileValue
    let actions: ProfilePageActions
    let privacy: AddressPrivacy
    @State private var name = ""

    var body: some View {
        ProfileContent(value: value, actions: actions, privacy: privacy) {
            SWellField(placeholder: "Name", text: $name, width: 240, size: 16, weight: .semibold, onCommit: rename)
                .onAppear { name = value.name; actions.appeared() }
                .onChange(of: value.id) { _ in name = value.name }
        }
    }

    private func rename() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n != value.name else { name = value.name; return }
        actions.rename(n)
    }
}

/// The line under a profile's name: its folder, and whether cl_quick uses the profile. The switch keeps its size and place whatever it says.
struct ProfileEnabledLine: View {
    let path: String
    let enabled: Bool
    let set: (Bool) -> Void
    static let label = "Enabled", on = "active in cl_quick", off = "disabled"
    @Environment(\.face) private var face

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(path).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(face.muted).padding(.leading, 2)
                .fixedSize(horizontal: false, vertical: true).labelEdgeWatch(path)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Text(Self.label).font(.system(size: 12.5)).foregroundStyle(face.text).cutLabelWatch(Self.label, font: .system(size: 12.5)).accessibilityHidden(true)
                SSwitch(isOn: Binding(get: { enabled }, set: { set($0) }), on: Self.on, off: Self.off)
                    .environment(\.settingsRowLabel, Self.label).labelEdgeWatch("[enabled switch]")
            }
            .fixedSize()
            .padding(.vertical, -4)          // (the key's 22 pt round the folder's one line of 14: the page is as tall as it was without it)
            .help("Off: not in the menus or the chat, no Waiting on you, no usage read. Its folder, accounts, key and settings stay as they are.")
        }
    }
}

/// A profile's page in three layers: who it is (its name and folder, and whether it is enabled), its accounts, and how the chat uses it; then
/// Remove, alone and quiet, with what it leaves behind.
public struct ProfileContent<Name: View>: View {
    let value: ProfileValue
    let actions: ProfilePageActions
    let privacy: AddressPrivacy
    let nameField: Name
    @Environment(\.face) private var face
    @Environment(\.accessibilityReduceMotion) private var still

    public init(value: ProfileValue, actions: ProfilePageActions = ProfilePageActions(), privacy: AddressPrivacy, @ViewBuilder nameField: () -> Name) {
        self.value = value; self.actions = actions; self.privacy = privacy; self.nameField = nameField()
    }

    public var body: some View {
        // (10 pt between its blocks, not 14: the strip's track row, which every page keeps, takes 34 pt, and a profile's
        // page must stay no taller than General was: 666 pt in its picture)
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 12) {
                    nameField
                    Spacer(minLength: 8)
                    Button("Show in Finder", action: actions.reveal).buttonStyle(.sentenceKey())
                }
                ProfileEnabledLine(path: value.path, enabled: value.enabled, set: actions.setEnabled)
            }
            SCard(title: "Accounts", line: "One account is signed in to this folder at a time. Switching moves " + value.moves
                  + " to the other account, sessions running now included; the Claude app keeps its own sign-in.") {
                VStack(alignment: .leading, spacing: 8) {
                    SwitchNotice(value: value.notice, privacy: privacy)
                    if value.folderSignedOut {
                        SignedOutBox(path: value.path, profileName: value.name, signing: value.folderSigning, busy: value.switching,
                                     signIn: actions.signInSignedOut, showTerminal: actions.showTerminal)
                    }
                    ForEach(value.accounts) { a in
                        if a.inUse { InUseBox(account: a, profileName: value.name, busy: value.busy, signInAgain: actions.signInAgain) }
                        else { StandbyRow(account: a, busy: value.busy, switchTo: { actions.switchTo(a.id) }, forget: { actions.forget(a.id) }) }
                    }
                    if value.accounts.allSatisfy(\.inUse), !value.folderSignedOut {
                        Text("No other account on this folder yet. Add one to switch between them here.")
                            .font(.system(size: 11.5)).foregroundStyle(face.muted)
                    }
                    // (dimmed while a sign-in is waited for: nothing may start a second one)
                    Button("Add an account…", action: actions.addAccount).buttonStyle(.sentenceKey()).disabled(value.busy)
                }
                .padding(.bottom, 4)
            }
            if let k = value.apiKey { QCAPIKeyCard(value: k, add: actions.addKey, remove: actions.removeKey, setUse: actions.setKeyUse) }
            SCard(title: "In the chat") {
                LineRow(title: "The shortcut opens on \(value.name)", sub: "One profile is the default; the chat can change it for one chat.", first: true) {
                    if value.isDefault { DisplayWindow(text: "Default", tone: .ok, height: 20, size: 9) }
                    else { Button("Make default", action: actions.makeDefault).buttonStyle(.sentenceKey()) }
                }
                LineRow(title: "Offered in the chat's picker", sub: "And suggested when another profile's week is full.") {
                    SSwitch(isOn: Binding(get: { value.inPicker }, set: { actions.setInPicker($0) }), on: "", off: "")
                }
                if let w = value.waitOnYou {
                    LineRow(title: w.title, sub: w.sub) {
                        SSwitch(isOn: Binding(get: { w.lit }, set: { actions.setWaiting($0) }), on: "", off: "").disabled(w.busy)
                    }
                    if let dialog = w.asking {
                        WaitingAllowDialog(value: dialog, ink: WaitingSettingsInk(text: face.text, muted: face.muted, line: face.light ? face.rule : Color.white.opacity(0.08), caution: face.caution)) {
                            Button("Cancel", action: actions.cancelWaiting).buttonStyle(.sentenceKey())
                            Button("Allow", action: actions.allowWaiting).buttonStyle(.sentenceKey(next: true))
                        }
                        .padding(.bottom, 8)
                    }
                    if let p = w.problem { WaitingSettingsNote(text: p, ink: WaitingSettingsInk(text: face.text, muted: face.muted, line: face.muted, caution: face.caution)) }
                }
            }
            // (as it was left, and in its place: it counts again once the profile is enabled)
            .disabled(!value.enabled)
            .opacity(value.enabled ? 1 : face.highContrast ? 0.85 : 0.7)
            .animation(face.animation(.standard, reduceMotion: still), value: value.enabled)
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

// MARK: - The accounts

/// The 5-hour limit and the week in cl_audit's twelve segments, each with its number and when it resets, as Claude
/// Code reported them after the last answer.
public struct LimitBars: View {
    let display: ProfileDisplay
    var now = Date()
    @Environment(\.face) private var face
    /// The level colours as they are would be faint here (a light plate, or Increase contrast): the face's own inks then.
    private var faint: Bool { face.light || face.highContrast }

    /// Drawn without its colours: the numbers are old, more than 15 minutes (the menu's rule, the app's ages' greyAfter).
    /// Up to then they show as they were read, in colour; the caption says when.
    public static func greyed(_ d: ProfileDisplay) -> Bool { d.tier == .stale }

    public var body: some View {
        // numbers older than a few minutes are shown as reported (the caption says when), never as a full limit now
        let d = display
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
                Text(full ? "full" : QCShareLook.pct(p)).font(.system(size: 12, weight: .bold).monospacedDigit())
                    .foregroundStyle(p == nil ? face.muted : faint ? face.levelColor(LevelTone(Level.of(p, stale: false))) : QCShareLook.color(p))
            }
            HStack(spacing: 2) {
                let lit = (p ?? 0) > 0 ? max(1, Int(((p ?? 0) / 100 * 12).rounded())) : 0
                ForEach(0..<12, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(i < lit ? (faint ? face.levelColor(.segment(i)) : Color(nsColor: LevelInk.segment(i))) : face.segOff)
                        .frame(height: 7)
                }
            }
        }
    }
}

/// The account in use: the big one, first, on the same dark well as the standby rows; its lamp, address, plan, the
/// "In use" tag and both limits. Sign in again… is here only while its sign-in is broken.
struct InUseBox: View {
    let account: AccountValue
    let profileName: String
    var busy = false
    var signInAgain: () -> Void = {}
    @Environment(\.face) private var face

    var body: some View {
        let broken = account.problem != nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                LED(color: broken ? face.danger : account.signing ? face.caution : face.ok, size: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.email).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(face.text).lineLimit(1).truncationMode(.middle)
                    Text(account.detail).font(.system(size: 11)).foregroundStyle(face.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                DisplayWindow(text: account.signing ? "Signing in" : broken ? "Sign-in broken" : "In use",
                              tone: account.signing ? .amber : broken ? .warn : .ok, height: 18, size: 9)
            }
            if broken, !account.signing {
                NoticeBox(tone: .bad, title: account.problem ?? "", text: "The chat can't answer on \(profileName) until you sign in again.") {
                    Button("Sign in again…", action: signInAgain).buttonStyle(.sentenceKey(next: true)).disabled(busy)
                }
            }
            if let limits = account.limits {
                // what Claude Code said last (the caption says when): in colour until the numbers are old (15 minutes, as in the menu),
                // then without its colours
                LimitBars(display: limits).saturation(broken || LimitBars.greyed(limits) ? 0 : 1).opacity(broken ? 0.6 : 1)
            } else {
                Text("No limits yet: Claude Code reports them with the first answer.").font(.system(size: 11)).foregroundStyle(face.muted)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(WellShape(well: face.win, radius: 7))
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
                    Text(path).font(.system(size: 11, design: .monospaced)).foregroundStyle(face.muted)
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
    let account: AccountValue
    var busy = false
    var switchTo: () -> Void = {}
    var forget: () -> Void = {}
    @Environment(\.face) private var face

    var body: some View {
        HStack(spacing: 9) {
            LED(color: face.caution, lit: account.signing, size: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.email).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(face.text).lineLimit(1).truncationMode(.middle)
                Text(account.detail).font(.system(size: 11)).foregroundStyle(account.signing ? face.caution : face.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            if !account.signing {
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
}

/// The notice at the top of a profile's accounts, when there is one.
public struct SwitchNotice: View {
    let value: SwitchNoticeValue?
    let privacy: AddressPrivacy
    public init(value: SwitchNoticeValue?, privacy: AddressPrivacy) { self.value = value; self.privacy = privacy }

    public var body: some View {
        if let value {
            WordsNoticeBox(tone: value.tone, words: value.words, steps: value.steps, privacy: privacy) {
                ForEach(Array(value.keys.enumerated()), id: \.offset) { _, key in
                    Button(action: key.press) {
                        if let a = key.address { AddressKeyLabel(title: key.title, address: a, privacy: privacy) } else { Text(key.title) }
                    }
                }
            }
        }
    }
}
