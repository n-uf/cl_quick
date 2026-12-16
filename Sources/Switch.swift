// Switch: changing which account a profile is on. A profile is one Claude Code folder and the folder holds one signed-in
// account at a time, so switching is signing in again in the same folder, as another account: Claude Code's own
// `claude auth login`, in Terminal, finished in the browser, through ClaudeAuth's ClaudeSignIn (shared with cl_audit in
// cl_kit, Vendor/). It opens the window, follows the folder every 2 s for at most 10 minutes, decides which
// account signed in, and closes the window after it. Every other sign-in (a signed-out folder, a folder found, a new one)
// goes through it too, one at a time. cl_quick never sees a password or a token, and never reads the Keychain: the
// account is confirmed by a short `claude` on the folder (its `initialize` answer, SignInWord), and until then the
// folder's .claude.json is only a guess.

import AddressPrivacy
import AppKit
import ClaudeAuth
import Runs

/// A switch under way: which profile, the account wanted, and the account it was on when it began.
struct SwitchGoal: Equatable {
    enum Origin { case chat, settings }
    var profileID: String
    var profileName: String
    var folder: String
    /// The standby seat's key (AccountKey: account id and organisation); nil for an add (no account wanted).
    var wantedKey: AccountKey?
    /// The address of the account wanted; nil for an add (Add an account…): whoever signs in in the browser is the account.
    var wantedEmail: String?
    /// The seat the folder was on as it began.
    var fromKey: AccountKey?
    var fromEmail: String?
    var origin: Origin
    /// The folder's account as its record named it as the sign-in began, with its ids and its organisation: an add judges "the
    /// same account came back" against it, by seat, not against the end's list, and when another seat signs in it is the seat
    /// the earlier entry is stamped with (AccountBook.splitSeat). `knownBefore`: the profile's list of accounts then (which
    /// of them were on standby); only an add reads it.
    var fromAccount: SignedInAccount? = nil
    var knownBefore: [KnownAccount] = []
    var started = Date()

    /// Add an account…: no account wanted, so Claude Code's login page is not pre-filled and whoever signs in is the account.
    var adding: Bool { wantedEmail == nil }

    /// Signing in again on the account already in use (Sign in again…): the folder's account is the same before and after,
    /// so only Claude Code's login ending well says it's done (ClaudeSignIn follows it).
    var again: Bool { fromKey != nil && wantedKey == fromKey }

    /// The seat wanted, for ClaudeSignIn: by its account id when cl_quick knows one (not an address placeholder), its
    /// organisation when it knows the seat (then a sign-in that lands on another seat of the account is the wrong one),
    /// and its address. nil for an add.
    var wanted: SignedInAccount? {
        guard let wantedEmail else { return nil }
        var a = (wantedKey ?? AccountKey(account: AccountKey.addressPrefix + wantedEmail)).identity
        a.email = wantedEmail
        return a
    }
}

/// What an add (Add an account…) came to when someone signed in: the account that signed in, the one that was in use
/// before (now on standby), and how it came.
struct SwitchAdded: Equatable {
    /// The address of the account now in use.
    var address: String
    /// The address of the account that was in use (on standby now).
    var previous: String?
    /// The account was already on this profile's standby list: no second row.
    var wasOnStandby: Bool
    /// The name of another profile the account is also in use on, if there is one.
    var alsoOn: String?
}

enum SwitchOutcome: Equatable {
    /// The folder is on the account wanted (Claude Code confirmed it).
    case reached
    /// An add: someone signed in and is the account in use now.
    case added(SwitchAdded)
    /// It ended without the account wanted, and why.
    case ended(SwitchEndReason)
}

/// Why a switch ended without reaching the account wanted. Each has its own note.
enum SwitchEndReason: Equatable {
    /// The folder changed account, but to another one (the browser was signed in as someone else): the address it is on now,
    /// and the name of another profile that account is also in use on, if there is one.
    case wrongAccount(signedIn: String, alsoOn: String?)
    /// An add: the browser signed in as the account already in use (the same seat), the address of it. Nothing went wrong,
    /// so the note is amber.
    case sameAccount(address: String)
    /// No sign-in came in ten minutes.
    case timedOut
    /// The person declined in the browser.
    case declined
    /// The login ended well, but Claude Code didn't confirm which account it is: the folder may have changed.
    case unverified
    /// Another sign-in (another profile's, or this one asked for again) ended it.
    case replaced
    /// Claude Code's login failed, ended on nobody, or lost its window.
    case failed(ClaudeSignIn.Failure)
}

/// A switch that ended without reaching the account wanted.
struct SwitchEnded: Equatable {
    var goal: SwitchGoal
    var reason: SwitchEndReason

    /// The address that signed in instead, when another account did.
    var signedIn: String? { if case .wrongAccount(let a, _) = reason { return a } else { return nil } }

    /// Nothing went wrong (the same account came back): its note is amber, not red.
    var isCaution: Bool { if case .sameAccount = reason { return true } else { return false } }
}

final class AccountSwitcher {
    static let shared = AccountSwitcher()
    /// Posted (main thread) whenever a switch begins, ends or is dropped, or the account signed in to a folder changed:
    /// the chat and Settings draw again. (The folder's change is posted by FolderRecords itself, whoever parsed the file.)
    static let changed = FolderRecords.accountChanged

    /// By profile id: the sign-ins being waited for.
    private(set) var waiting: [String: SwitchGoal] = [:]
    /// By profile id: the last switch that ended on another account or timed out, until it's tried again or dismissed.
    private(set) var ended: [String: SwitchEnded] = [:]
    /// By profile id: the address a sign-in again just ended on, the same account, until dismissed or something new begins.
    private(set) var signedAgain: [String: String] = [:]
    /// By profile id: what an add came to, until dismissed or something new begins.
    private(set) var added: [String: SwitchAdded] = [:]
    /// A switch ended (the chat carries on with it).
    var onOutcome: (SwitchGoal, SwitchOutcome) -> Void = { _, _ in }
    /// The sign-in under way (one at a time: ClaudeSignIn ends the earlier one when another starts), and its folder.
    private(set) var active: (folder: String, signIn: ClaudeSignIn)?
    /// A sign-in asked for while claude is looked for: its folder, its ticket, and how it ends if another one is asked for
    /// meanwhile (stopped, as when a new sign-in ends the one under way).
    private var pending: (folder: String, ticket: UUID, superseded: () -> Void)?

    /// Where `claude` is (off the main thread), and how a sign-in is made: the checks put stand-ins here (no Terminal, a
    /// stand-in claude, folders under build/).
    var findClaude: () -> String? = { ClaudeFinder.find()?.path }
    var makeSignIn: (_ folder: String, _ wanted: SignedInAccount?, _ claude: String) -> ClaudeSignIn = AccountSwitcher.realSignIn

    /// Made once, as cl_quick starts (the chat holds it): a sign-in script an older version left behind goes, and so do the
    /// profiles Terminal kept of earlier sign-ins (off the main thread; not while only checking or drawing).
    private init() {
        if !Files.readOnly {
            try? FileManager.default.removeItem(at: Files.folder.appendingPathComponent("sign-in.command"))
            // once this copy is alone (a copy that "Reopen cl_quick" replaces may still be quitting): at once with no other;
            // never while another copy runs (the next launch that is alone sweeps)
            QCInstances.whenAlone { alone in
                guard alone else { return }
                DispatchQueue.global(qos: .utility).async { Self.sweepLeftovers() }
            }
        }
    }

    /// Sweeps Terminal's kept profiles of cl_quick's sign-ins that nothing sweeps by itself any more: a declined or failed
    /// window left open and closed by hand later, with no sign-in after it. At start (above) and at quit (`stopForQuit`).
    /// Nothing while only checking or drawing; the checks put a stand-in here (never this Mac's Terminal preferences).
    static var sweepLeftovers: () -> Void = { if !Files.readOnly { sweepWork(signInWork) } }

    /// The sweep itself, nothing when the sign-in work folder isn't there: whoever never signed in has left nothing, and
    /// Terminal's preferences aren't read for them.
    static func sweepWork(_ work: URL, terminalProfiles: TerminalProfiles = .system) {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: work.path, isDirectory: &isFolder), isFolder.boolValue else { return }
        ClaudeSignIn.sweep(work: work, terminalProfiles: terminalProfiles)
    }

    /// cl_quick's folder for its sign-ins' files (never the Claude Code folder).
    static var signInWork: URL { Files.folder.appendingPathComponent("sign-in") }

    /// cl_quick's ClaudeSignIn: the real Mac's tools (Terminal, the folder's own guard; no Keychain reader), its files in
    /// cl_quick's folder (sign-in/), the account confirmed by a short `claude` on the folder.
    static func realSignIn(folder: String, wanted: SignedInAccount?, claude: String) -> ClaudeSignIn {
        let f = AuthFolder(path: expand(folder), isDefault: ClaudeFolder.isDefault(folder))
        return ClaudeSignIn(folder: f, wanted: wanted, tools: .system, claude: claude,
                            confirm: SignInWord.confirm(claude: claude, workFolder: Files.work.appendingPathComponent("sign-in").path),
                            work: signInWork, title: "cl_quick", shown: tilde(f.path))
    }

    /// "Switch to …": asks first, in plain words, then opens Claude Code's sign-in and watches the folder.
    func confirmAndSwitch(_ p: Profile, key: AccountKey?, email: String, origin: SwitchGoal.Origin) {
        let answer = Self.runAlert(Self.confirmAlert(p, email: email))
        // the alert took the pointer: whatever was under it (the Switch to … button) got no exit, so its address goes blurred
        AddressPrivacy.shared.endHover()
        guard answer == .alertFirstButtonReturn else { return }
        // the question was modal: a switch may have begun on the profile meanwhile (its sign-in is waited for), and a second
        // one would replace it
        guard waiting[p.id] == nil else { return }
        begin(p, key: key, email: email, origin: origin)
    }

    /// Shows a question modally (the checks replace it: nothing is shown, cl_quick is never activated).
    static var runAlert: (NSAlert) -> NSApplication.ModalResponse = { alert in
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }

    /// The switch question. An alert's text can't blur, so the address is not in it: the words say "this account" and the
    /// address sits under them in an accessory view, blurred until it is clicked.
    static func confirmAlert(_ p: Profile, email: String) -> NSAlert {
        let a = NSAlert()
        a.messageText = "Switch \(p.name) to this account?"
        a.informativeText = AccountBook.switchWords(folder: tilde(p.path), isDefault: ClaudeFolder.isDefault(p.path))
        a.accessoryView = AddressLabel(address: email)
        a.addButton(withTitle: "Switch"); a.addButton(withTitle: "Cancel")
        return a
    }

    /// Opens the sign-in for `email` on the profile's folder and waits for ClaudeSignIn's outcome. No `email`: an add, no
    /// account wanted (Claude Code's login page isn't pre-filled; whoever signs in is the account), the account in use
    /// and the profile's list as they are now kept to judge it by.
    func begin(_ p: Profile, key: AccountKey?, email: String?, origin: SwitchGoal.Origin) {
        // the folder's account is in the list first (Terminal may have moved it since Settings looked), so what the note calls
        // the account before is one the list holds
        ProfileStore.shared.noteAccount(of: p.id)
        // the seat the folder is on, as the profile's list knows it (its key is the one a sign-in again wants)
        let record = ClaudeFolder.account(p.path)
        let accounts = (ProfileStore.shared.profile(p.id) ?? p).accounts
        let now = AccountBook.inUse(record, in: accounts)
        let adding = email == nil
        let goal = SwitchGoal(profileID: p.id, profileName: p.name, folder: p.path, wantedKey: key, wantedEmail: email,
                              fromKey: now?.key, fromEmail: now?.email, origin: origin,
                              fromAccount: record, knownBefore: adding ? accounts : [])
        waiting[p.id] = goal
        ended[p.id] = nil; signedAgain[p.id] = nil; added[p.id] = nil
        changed()
        signIn(folder: p.path, wanted: goal.wanted, couldNotStart: { [weak self] why in
            guard self?.waiting[p.id] == goal else { return }
            self?.drop(p.id)
            Self.tell(why)
        }, ended: { [weak self] outcome in self?.finished(goal, outcome) })
    }

    /// Signs in again on the account in use: asks nothing (it changes nothing), opens Claude Code's sign-in in Terminal
    /// and follows it like a switch: the same account is "Signed in again", another one is the wrong account, and no
    /// sign-in is the timeout's note.
    func signInAgain(_ p: Profile, origin: SwitchGoal.Origin) {
        // the folder's account is noted first: `begin` does it too, and a placeholder key it upgrades would no longer be the
        // key taken here, so the sign-in again would count as a switch
        if waiting[p.id] == nil { ProfileStore.shared.noteAccount(of: p.id) }
        guard waiting[p.id] == nil,
              let now = AccountBook.inUse(ClaudeFolder.account(p.path), in: (ProfileStore.shared.profile(p.id) ?? p).accounts) else {
            // not signed in at all: no account to wait for; Claude Code's own sign-in on the folder
            signIn(folder: p.path)
            return
        }
        begin(p, key: now.key, email: now.email, origin: origin)
    }

    /// Add an account…: Claude Code's sign-in in Terminal at once, no address. Whoever signs in in the
    /// browser is the account added (the browser decides, never cl_quick), and the note says which it was. Nothing while a
    /// sign-in is waited for on the profile (a second click, or a start from another place meanwhile); a folder with nobody
    /// signed in goes the same way (nobody before, so the note says who came in). One click, except when another profile's
    /// sign-in is waited for: one sign-in runs at a time, so this would end that one, and the question says so first.
    func addAccount(_ p: Profile, origin: SwitchGoal.Origin) {
        guard waiting[p.id] == nil, mayStopOthers(for: p) else { return }
        begin(p, key: nil, email: nil, origin: origin)
    }

    /// The question an add asks when another profile's sign-in is waited for (Add an account…, and Try again on an add): yes
    /// to stop it. The question is modal, so another sign-in may have begun meanwhile: it is looked for again after each
    /// yes, and one the question never named is asked about too, never stopped silently. False when the answer was no, or
    /// a sign-in began on this profile meanwhile.
    private func mayStopOthers(for p: Profile) -> Bool {
        // what was asked is kept by id (two profiles may share a name), the name is for the question's words only
        var named: Set<String> = []
        while let other = otherSignIns(besides: p).first(where: { !named.contains($0.id) }) {
            guard Self.runAlert(Self.stopsOtherAlert(p, other: other.name)) == .alertFirstButtonReturn, waiting[p.id] == nil else { return false }
            named.insert(other.id)
        }
        return true
    }

    /// The profiles (or folders) whose sign-ins are waited for or starting, when they aren't `p`'s: starting one on `p`
    /// would end them. A profile is told apart by its id, never its name (two may share one, and a rename while its sign-in
    /// waits leaves the goal with the old name): each is listed once, by the name it has now. A folder no profile has is its
    /// own id and name (the tilde path). Waiting ones first, by name; then a sign-in only starting.
    func otherSignIns(besides p: Profile) -> [(id: String, name: String)] {
        var ids: Set<String> = []
        var waited: [(id: String, name: String)] = []
        for g in waiting.values where g.profileID != p.id && ids.insert(g.profileID).inserted {
            waited.append((g.profileID, ProfileStore.shared.profile(g.profileID)?.name ?? g.profileName))
        }
        var found = waited.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        for folder in [pending?.folder, active?.folder].compactMap({ $0 }) where !Self.sameFolder(folder, p.path) {
            if let other = ProfileStore.shared.profiles.first(where: { Self.sameFolder($0.path, folder) }) {
                if other.id != p.id, ids.insert(other.id).inserted { found.append((other.id, other.name)) }
            } else if ids.insert(tilde(folder)).inserted {
                found.append((tilde(folder), tilde(folder)))
            }
        }
        return found
    }

    /// The question an add asks when another profile's sign-in is waited for: it stops that one.
    static func stopsOtherAlert(_ p: Profile, other: String) -> NSAlert {
        let a = NSAlert()
        a.messageText = "Add an account to \(p.name)?"
        a.informativeText = "\(other)'s sign-in is still waiting in the browser. Starting this one stops it."
        a.addButton(withTitle: "Add an account"); a.addButton(withTitle: "Cancel")
        return a
    }

    /// Whether a sign-in on this folder is starting or open (not one that ended): a second start waits.
    func isSigningIn(folder: String) -> Bool {
        if let p = pending, Self.sameFolder(p.folder, folder) { return true }
        if let a = active, Self.sameFolder(a.folder, folder) { return true }
        return false
    }

    /// "Try again as A" / "Sign in again" / "Try again" (an add) on a switch that ended: the same account wanted, begun from
    /// the folder as it is now (after a wrong account the folder is on B, so this is a switch to A, not a sign-in again; an
    /// add has no account wanted and begins again the same). Nothing while a sign-in is waited for on that profile, or when
    /// none ended (the note it was asked from is gone).
    func tryAgain(_ p: Profile, origin: SwitchGoal.Origin) {
        guard waiting[p.id] == nil, let m = ended[p.id] else { return }
        // an add asks the same question Add an account… does (the note it is asked from may be dismissed meanwhile)
        if m.goal.adding { guard mayStopOthers(for: p), ended[p.id] != nil else { return } }
        begin(p, key: m.goal.wantedKey, email: m.goal.wantedEmail, origin: origin)
    }

    /// Claude Code's sign-in on a folder, for an account (a switch) or for whoever signs in (a signed-out folder, a folder
    /// found, a new one, made by the caller first). `opened`: its window is open. `couldNotStart`: it never opened, and why
    /// (said in an alert unless the caller says it itself). `ended`: its outcome once it opened; the folders are read again
    /// first. Ends the sign-in under way, if any (one at a time).
    func signIn(folder: String, wanted: SignedInAccount? = nil, opened: @escaping () -> Void = {},
                couldNotStart: @escaping (String) -> Void = { AccountSwitcher.tell($0) },
                ended: @escaping (ClaudeSignIn.Outcome) -> Void = { _ in }) {
        // claude is looked for first, off the main thread; a drop or a stop meanwhile (or another sign-in asked for) takes
        // the ticket away, and nothing starts
        let ticket = UUID()
        let earlier = pending
        pending = (folder, ticket, { ended(.stopped) })
        earlier?.superseded()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let claude = findClaude()
            DispatchQueue.main.async { [self] in
                guard pending?.ticket == ticket else { return }
                pending = nil
                guard let claude else { return couldNotStart(ClaudeInstall.missing + ".") }
                let s = makeSignIn(folder, wanted, claude)
                active = (folder, s)
                var open = false
                s.start(onState: { state in
                    if state == .waitingForBrowser { open = true; opened() }
                }, onEnd: { [weak self] outcome in
                    if let a = self?.active, a.signIn === s { self?.active = nil }
                    // never opened, or opened but never started (Terminal ran nothing): the "couldn't start" alert, not a
                    // note on an account that "hasn't changed". The one that was open is also ended for the caller.
                    if case .failed(let f) = outcome, let why = Self.why(f, folder: folder) {
                        couldNotStart(why)
                        if !open { return }
                    }
                    ClaudeFolder.reload([folder]) { _ in
                        ProfileStore.shared.reload()
                        // a sign-in landed: the reset feature cache in the folder's config file is the earlier account's
                        // until Claude Code fetches again (QCResetGate)
                        switch outcome {
                        case .signedIn, .wrongAccount, .unverified: QCResetGate.noteSwitch(folder: folder)
                        default: break
                        }
                        ended(outcome)
                    }
                })
            }
        }
    }

    /// A sign-in that didn't start, said plainly (the "couldn't start" alert); nil for a failure that only comes after the
    /// sign-in was under way (a login that failed, ended on nobody, or lost its window), which is a note on the account.
    static func why(_ f: ClaudeSignIn.Failure, folder: String) -> String? {
        switch f {
        case .folderNotReady, .locked, .alreadySigningIn, .windowStillOpen, .processesUnreadable, .notOpened:
            let w = SignInWords.failure(f, folder: folder)
            return w.lead + " " + w.rest
        case .loginFailed, .noAccount, .windowClosed: return nil
        }
    }

    /// A switch's sign-in ended: the account wanted (only when Claude Code confirmed it), another one (and whether that one
    /// is also in use on another profile), or none, each with its own note (SwitchWords.ended): no sign-in in 10 minutes,
    /// declined in the browser, signed in but not confirmed, a login that failed, ended on nobody or lost its window, or one
    /// ended by another sign-in. Stop (`drop`) has already taken its note.
    private func finished(_ goal: SwitchGoal, _ outcome: ClaudeSignIn.Outcome) {
        guard waiting[goal.profileID] == goal else { return }           // dropped, or begun again, meanwhile
        switch outcome {
        case .signedIn(let a) where goal.adding: endAdd(goal, signedIn: a)       // (an add wants no account: the kit never says "wrong")
        case .signedIn(let a): end(goal.profileID, goal, .reached, signedIn: a.email)
        case .wrongAccount(let a, _):
            // the folder was read again before this: it is on the account that signed in (its record, with its ids, when it
            // is maybe that one; else the word as it is)
            let who = ClaudeFolder.account(goal.folder).flatMap { $0.maybeSame(a) ? $0 : nil } ?? a
            let email = a.email ?? who.email ?? ""
            let also = Self.profileAlsoUsing(who, besides: goal.profileID, profiles: ProfileStore.shared.profiles,
                                             account: { ClaudeFolder.account($0.path) })
            end(goal.profileID, goal, .ended(.wrongAccount(signedIn: email, alsoOn: also)))
        case .timedOut: end(goal.profileID, goal, .ended(.timedOut))
        case .declined: end(goal.profileID, goal, .ended(.declined))
        case .unverified: end(goal.profileID, goal, .ended(.unverified))
        case .stopped: end(goal.profileID, goal, .ended(.replaced))
        case .failed(let f): end(goal.profileID, goal, .ended(.failed(f)))
        }
    }

    /// An add's sign-in landed: the folder was read again, so it is on the account that signed in (its record, with its ids,
    /// when it is maybe that one; else the word as it is).
    private func endAdd(_ goal: SwitchGoal, signedIn a: SignedInAccount) {
        let who = ClaudeFolder.account(goal.folder).flatMap { $0.maybeSame(a) ? $0 : nil } ?? a
        let also = Self.profileAlsoUsing(who, besides: goal.profileID, profiles: ProfileStore.shared.profiles,
                                         account: { ClaudeFolder.account($0.path) })
        // both seats are in the list before the note is written, and the note names only what the list really holds
        ProfileStore.shared.noteAdded(to: goal.profileID, from: goal.fromAccount, who: who)
        let now = ProfileStore.shared.profile(goal.profileID)?.accounts ?? []
        end(goal.profileID, goal, Self.addOutcome(goal, signedIn: who, alsoOn: also, resulting: now))
    }

    /// What an add came to, judged against the folder as it was when the add began (the goal's `fromAccount` and
    /// `knownBefore`, never the end's list, which already holds the account that signed in):
    /// - the same seat as before (the account id and the organisation, SignedInAccount.match; the address where ids are
    ///   missing; an organisation only one side names counts as the same, nothing changed in the record): the browser
    ///   signed in as the account already in use, `.sameAccount`;
    /// - an account that was on this profile's standby list: in use again, no second row (`wasOnStandby`);
    /// - any other: a new account. Either way `alsoOn` names another profile it is in use on too.
    /// The earlier account is named as on standby only when `resulting`, the profile's list once the new account is noted,
    /// really holds it as a standby account (an account the list never had, or one the new seat took the place of, is
    /// not named).
    static func addOutcome(_ goal: SwitchGoal, signedIn who: SignedInAccount, alsoOn: String?,
                           resulting: [KnownAccount]) -> SwitchOutcome {
        let address = who.email ?? ""
        if let from = goal.fromAccount, from.match(who) != .different {
            return .ended(.sameAccount(address: from.email ?? address))
        }
        let before = AccountBook.standby(goal.knownBefore, inUse: goal.fromAccount)
        let previous = goal.fromAccount.flatMap { from in
            AccountBook.entryIndex(for: from, in: AccountBook.standby(resulting, inUse: who)) == nil ? nil : from.email
        }
        return .added(SwitchAdded(address: address, previous: previous,
                                  wasOnStandby: AccountBook.entryIndex(for: who, in: before) != nil, alsoOn: alsoOn))
    }

    /// The name of another profile (not `besides`) whose folder is signed in to this account (maybe the same seat) now, if
    /// one is: the account the browser signed in is then in use there too (one seat never makes two profiles).
    static func profileAlsoUsing(_ account: SignedInAccount, besides id: String, profiles: [Profile],
                                 account of: (Profile) -> SignedInAccount?) -> String? {
        AccountBook.profileUsing(account, among: profiles.filter { $0.id != id }.map { ($0.name, of($0)) })
    }

    /// Stops waiting for a profile's sign-in (and ends it: its `claude auth login` and its window), and dismisses a switch
    /// that ended on another account or timed out, or the "Signed in again" or "Added" line.
    func drop(_ id: String) {
        if let goal = waiting[id] { stop(folder: goal.folder) }
        guard waiting[id] != nil || ended[id] != nil || signedAgain[id] != nil || added[id] != nil else { return }
        waiting[id] = nil; ended[id] = nil; signedAgain[id] = nil; added[id] = nil
        changed()
    }

    /// Ends the sign-in under way on a folder, or the one about to start (a profile removed while it signs in, Stop).
    func stop(folder: String) {
        if let p = pending, Self.sameFolder(p.folder, folder) { pending = nil }
        if let a = active, Self.sameFolder(a.folder, folder) { a.signIn.stop(); active = nil }
    }

    /// cl_quick is quitting: the sign-in under way ends now, its login and window with it (nothing waits for an outcome).
    /// Then Terminal's kept profiles are swept whether one was under way or not: an ended sign-in's window, left open to be
    /// read and closed by hand since, keeps its profile until something sweeps it.
    func stopForQuit() {
        pending = nil
        active?.signIn.stopNow()
        active = nil
        Self.sweepLeftovers()
    }

    /// Two spellings of one folder (~ or the full path, a trailing slash, a link to it).
    static func sameFolder(_ a: String, _ b: String) -> Bool {
        func key(_ s: String) -> String { URL(fileURLWithPath: expand(s)).standardizedFileURL.resolvingSymlinksInPath().path }
        return key(a) == key(b)
    }

    private func end(_ id: String, _ goal: SwitchGoal, _ outcome: SwitchOutcome, signedIn: String? = nil) {
        waiting[id] = nil
        // a sign-in landed (the account wanted, or another one): an earlier failure is behind it
        switch outcome {
        case .reached, .added, .ended(.wrongAccount), .ended(.sameAccount): ProfileStore.shared.signedIn(id)
        case .ended: break
        }
        switch outcome {
        case .ended(let reason): ended[id] = SwitchEnded(goal: goal, reason: reason)
        case .added(let a): ended[id] = nil; added[id] = a
        case .reached:
            ended[id] = nil
            if goal.again { signedAgain[id] = signedIn ?? goal.wantedEmail }
        }
        // a switch lands another seat the way an add does: the seat the folder was on keeps its own entry first. A sign-in
        // Claude Code couldn't confirm (.unverified) may have landed on another seat of the same address too (a Team seat
        // beside a personal plan), so the plan the folder began on stays on the list then as well
        if let who = ClaudeFolder.account(goal.folder) {
            switch outcome {
            case .reached, .ended(.wrongAccount), .ended(.unverified): ProfileStore.shared.noteAdded(to: id, from: goal.fromAccount, who: who)
            default: break
            }
        }
        ProfileStore.shared.noteAccount(of: id)          // the account now signed in is remembered
        changed()
        onOutcome(goal, outcome)
    }

    private func changed() { NotificationCenter.default.post(name: Self.changed, object: nil) }

    /// A sign-in that couldn't start: said plainly (the checks replace it: nothing is shown).
    static var tell: (String) -> Void = { why in
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "The sign-in couldn't start"
        a.informativeText = why
        a.addButton(withTitle: "OK")
        a.runModal()
    }
}

/// The words of a switch after it ended without the account wanted: a lead and the rest, in pieces so the addresses in them
/// blur (QCWords), the same in the chat and in Settings. Each way it ended has its own: only a timeout says no sign-in came.
enum SwitchWords {
    static func ended(_ e: SwitchEnded) -> (lead: QCWords, rest: QCWords) {
        switch e.reason {
        case .wrongAccount(let signedIn, let also):
            // the browser was signed in as B, not A, and the profile is on B now (and B is in use elsewhere too, if it is)
            let b: QCWords = signedIn.isEmpty ? .text("someone else") : .address(signedIn)
            var rest = QCWords(" ") + QCWords.isOn(e.goal.profileName, address: signedIn.isEmpty ? nil : signedIn)
            if let also, !signedIn.isEmpty { rest = rest + .text(" ") + .address(signedIn) + .text(" is also in use on \(also).") }
            let not: QCWords = e.goal.wantedEmail.map { QCWords.text(", not ") + QCWords.address($0) } ?? QCWords()   // (a switch names A)
            return (.text("The browser was signed in as ") + b + not + .text("."), rest)
        case .sameAccount(let address):
            // an add on which the browser signed in as the account already in use: nothing went wrong, so it says what to do
            return (.text("Still ") + .address(address) + .text(":"),
                    .text(" the browser signed in as the account already in use. Switch accounts on claude.ai, then try again."))
        case .timedOut: return (QCWords("No sign-in in 10 minutes."), QCWords(" The account in use hasn't changed."))
        case .declined: return (QCWords("The sign-in was declined in the browser."), QCWords(" The account in use hasn't changed."))
        case .unverified:
            return (QCWords("Signed in, but Claude Code didn't confirm which account."), QCWords(" Check the account line in the menu."))
        case .replaced: return (QCWords("Another sign-in started, so this one ended."), QCWords(" The account in use hasn't changed."))
        case .failed(let f):
            let w = SignInWords.failure(f, folder: e.goal.folder)
            return (QCWords(w.lead), QCWords(" " + w.rest))
        }
    }

    /// What an add came to, as a note: "Added X." and who is on standby now, "X is in use again." for an account that was on
    /// standby here (no second row), and, for an account in use on another profile too, the line the app uses for a shared
    /// account. Addresses are pieces (QCWords), blurred by whoever draws them.
    static func added(_ a: SwitchAdded) -> (lead: QCWords, rest: QCWords) {
        let shared: QCWords? = a.alsoOn.map { QCWords.text(" It's also in use on \($0): both show the same numbers.") }
        // the account that was in use, on standby now (nobody, when the folder was signed out: not said)
        let was: QCWords? = a.previous.map { QCWords.address($0) + QCWords.text(" is on standby") }
        let t = { (s: String) in QCWords.text(s) }
        let who = QCWords.address(a.address)
        if a.wasOnStandby {
            var rest = t(" It was here on standby")
            if let was { rest = rest + t("; ") + was + t(" now.") } else { rest = rest + t(".") }
            return (who + t(" is in use again."), rest + (shared ?? QCWords()))
        }
        var rest = t(" It's in use now")
        if let was { rest = rest + t("; ") + was }
        rest = rest + t(".")
        return (t("Added ") + who + t("."), shared ?? rest)
    }

    /// While the sign-in is open: what to do in the browser, in order. For an add (no account wanted) the browser's account
    /// is the one added; for a switch to `wanted` it must be that one.
    static func steps(wanted: String?) -> [QCWords] {
        guard let wanted else {
            return [.text("Finish the sign-in in the browser."),
                    .text("“Logged in as” at the bottom of the page is the account that gets added."),
                    .text("To add another one, use Switch account there first.")]
        }
        return [.text("Finish the sign-in in the browser."),
                .text("Before you press Authorize, check that “Logged in as” at the bottom of the page shows ") + .address(wanted) + .text("."),
                .text("If it doesn't, use Switch account there.")]
    }
    static let foot = "cl_quick looks for it for 10 minutes."

    /// The key that starts the same switch again: "Sign in again" when it was a sign-in again on the account in use and
    /// nobody else signed in, "Try again" for an add (no address to name), else "Try again as <address wanted>" (the address
    /// blurred by whoever draws it). `opens`: Settings' key ends with "…" (Sign in again… opens Terminal).
    static func retry(_ e: SwitchEnded) -> (title: String, address: String?, opens: Bool) {
        if e.goal.adding { return ("Try again", nil, false) }
        return e.goal.again && e.signedIn == nil ? ("Sign in again", nil, true) : ("Try again as ", e.goal.wantedEmail, false)
    }
    /// The key that keeps what happened: "Keep <the address it is on>" after a wrong account on an account no other profile
    /// uses; nil otherwise (the caller's plain dismiss: Dismiss in the chat, OK in Settings). When that account is also in use
    /// on another profile there is nothing to keep: the note still says so, and Try again as A is the one key that acts.
    static func keep(_ e: SwitchEnded) -> (title: String, address: String)? {
        guard case .wrongAccount(let b, let also) = e.reason, !b.isEmpty, also == nil else { return nil }
        return ("Keep ", b)
    }
}

/// What every way a sign-in can fail says, in plain words: what happened, then what to do. One line each, never the
/// generic "hasn't changed": the ones that stop a sign-in from starting are said in the "couldn't start" alert, the others
/// in the note on the profile.
enum SignInWords {
    static func failure(_ f: ClaudeSignIn.Failure, folder: String) -> (lead: String, rest: String) {
        let path = tilde(expand(folder))
        switch f {
        case .folderNotReady: return ("\(path) isn't there as a plain folder.", "cl_quick didn't open a sign-in.")
        case .locked: return ("Another sign-in for \(path) is starting.", "Wait a moment, then try again.")
        case .alreadySigningIn: return ("Claude Code's sign-in is already open for \(path).", "Finish it, or close its Terminal window, then try again.")
        // the stuck window may be another profile's: no folder named
        case .windowStillOpen: return ("An earlier Claude Code sign-in window is still open.", "Close it, then try again.")
        case .processesUnreadable: return ("cl_quick couldn't tell whether Claude Code's sign-in is already open for \(path).", "It didn't open one. Try again.")
        case .notOpened: return ("Terminal didn't open the sign-in.", "Try again.")
        case .loginFailed(let status): return ("Claude Code's sign-in failed.", "It ended with an error (status \(status)); its Terminal window shows why.")
        case .noAccount: return ("The sign-in ended, but no account is signed in to this folder.", "Try again.")
        case .windowClosed: return ("The Terminal window was closed before the sign-in ended.", "Try again.")
        }
    }
}

/// cl_quick's verified word on a folder's account, for ClaudeSignIn: cl_kit's short ask (ClaudeAsk: a `claude` on the
/// folder with nothing kept or loaded, in the work folder), asked `initialize` only (nothing goes to a model), and its
/// answer's `account` (SignedInAccount.process); then stopped. nil when it says nobody or doesn't answer in 20 seconds.
/// Never the Keychain. Blocks: ClaudeSignIn calls it off the main thread.
enum SignInWord {
    static func confirm(claude: String, workFolder: String, wait: TimeInterval = 20) -> ClaudeSignIn.Confirm {
        return { folder in
            guard (try? FileManager.default.createDirectory(atPath: workFolder, withIntermediateDirectories: true)) != nil else { return nil }
            let env = ClaudeEnvironment.make(ProcessInfo.processInfo.environment, claude: claude,
                                             configDir: folder.isDefault ? nil : folder.path, traceless: true)
            let answer = ClaudeAsk.ask(claude: claude, environment: env, folder: workFolder, timeout: wait)
            return SignedInAccount.process(answer.account.map { $0 as [String: Any] })
        }
    }
}
