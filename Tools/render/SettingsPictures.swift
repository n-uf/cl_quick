// The settings window's pictures (`cl_quick_render --render-settings OUT.png PAGE`, main.swift lists the pages): the real pages
// with sample profiles, drawn to a PNG. Part of cl_quick_render (scripts/build-render.sh) and of Checks/instructions.sh, which
// measures them; never of the app.

import AddressPrivacy
import AppKit
import ProfileCore
import SwiftUI
import cl_speech
import cl_ui
import quick_ui

enum SettingsRender {
    @MainActor static func write(to path: String, page: String) {
        // "<page>-narrow": the window at its least width, 600 pt less a scroll bar's 15 (SettingsRoot's minWidth)
        // "<page>-black", "<page>-silver": in that face; "-contrast" after it: as with Increase contrast on; "-narrow" comes last
        var page = page
        func took(_ suffix: String) -> Bool {
            guard page.hasSuffix(suffix) else { return false }
            page = String(page.dropLast(suffix.count))
            return true
        }
        let narrow = took("-narrow")
        let contrast = took("-contrast")
        let face: Face = took("-silver") ? .silver : took("-black") ? .black : .std
        let theme = FaceTheme.of(face, highContrast: contrast)
        let st = SettingsState()
        st.settings.face = face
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
                    .background(WellShape(well: theme.win, radius: 4))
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
        case "profile-disabled", "profile-disabled-nocard":
            // Main disabled in cl_quick: its tile and its page keep their places (with and without its API key card)
            var off = main; off.enabled = false
            if page == "profile-disabled-nocard" { off.apiKey = nil }
            tiles[0] = .init(id: "main", name: "Main", sub: "default · alex@example.com", lamp: .ok, enabled: false)
            view = profile(off)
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
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: face.isLight ? 0.9 : 0.2)))
                .frame(maxWidth: .infinity)
            })
        case "diagnostics", "diagnostics-looking", "diagnostics-end":
            // Settings ▸ General ▸ App ▸ Diagnostics…: the sheet over nothing (its window can't be drawn), found or on its first look; -end:
            // the sections a scroll to the end shows, and a file that couldn't be saved
            typealias F = DiagnosticsValue.Finding
            let all: [DiagnosticsValue.Section] = [
                .init(title: "This cl_quick", findings: [F(name: "Version", status: .ok, detail: "26.12.1, build 1100"), F(name: "macOS", status: .ok, detail: "Version 26.2 (Build 25C56)"),
                                                         F(name: "Data folder", status: .ok, detail: "in its place"), F(name: "Shortcut", status: .ok, detail: "on"),
                                                         F(name: "Open at login", status: .note, detail: "off")]),
                .init(title: "Claude Code", findings: [F(name: "Program and version", status: .ok, detail: "2.1.400, in ~/.local")]),
                .init(title: "Profiles", findings: [F(name: "Profile list", status: .ok, detail: "2 profiles"), F(name: "Sign-ins", status: .warning, detail: "“Work” is signed out"),
                                                    F(name: "Usage numbers", status: .note, detail: "read: “Main” 3 min ago, “Work” 2 days ago")]),
                .init(title: "Waiting on you", findings: [F(name: "Helper", status: .failed, detail: "“Main” has it on, but Claude Code's settings there don't run all of it. Turn it off and on again")]),
                .init(title: "Voice", findings: [F(name: "Voice input", status: .ok, detail: "Automatic: On this Mac"), F(name: "Microphone", status: .ok, detail: "allowed")])]
            let looking = page == "diagnostics-looking", end = page == "diagnostics-end"
            let sheet = DiagnosticsSheet(value: DiagnosticsValue(sections: looking ? [] : end ? Array(all.suffix(3)) : all, checked: looking ? nil : "14:02", running: looking,
                                                                 problem: end ? "The report couldn't be saved: cl_quick may not write there." : nil), actions: DiagnosticsActions())
            let r = ImageRenderer(content: sheet.environment(\.qcRendering, true).face(face, highContrast: contrast ? true : nil))
            r.scale = 2
            if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            return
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
            st.settings.webLinks = !page.hasSuffix("noweb")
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
        let r = ImageRenderer(content: whole.padding(18).frame(width: narrow ? 585 : 640).face(face, highContrast: contrast ? true : nil)
            .background(RaisedShape(finish: theme.chassis, radius: 0)))
        r.scale = 2
        if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}
