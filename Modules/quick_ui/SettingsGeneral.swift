// The UI module (Modules/quick_ui): Settings ▸ General. Three sub-pages, chosen on the strip's track: APP, one grid for the shortcut, Blur
// addresses, Open at login, Updates and Diagnostics (its sheet: DiagnosticsView.swift); CHAT, what new chats start with (the model and
// thinking, Links and search, Instructions); SPEECH, how you talk to the chat (Dictation, Hold to talk, Voice input and its language); then,
// under all three, one strip for cl_quick's own data. Values and closures: each choice applies at once, by the app.

import AppKit
import SwiftUI
import cl_ui

// MARK: - What it shows

/// The App sub-page.
public struct GeneralAppValue {
    /// One of a row of keys: its id and its words.
    public typealias Key = KeySegments.Choice
    /// A shortcut being recorded.
    public struct Recorder {
        /// What was pressed; nil: listening.
        public var keys: String?
        /// Why it can't be used.
        public var refused: String?
        /// A shortcut of macOS's own that uses it.
        public var clash: String?
        public init(keys: String?, refused: String?, clash: String?) { self.keys = keys; self.refused = refused; self.clash = clash }
    }
    /// What needs saying about the shortcut (in red when macOS refused it, else amber), and a preset to pick instead.
    public struct Note {
        public var words: String
        public var refused: Bool
        public var instead: KeySegments.Choice?
        public init(words: String, refused: Bool, instead: KeySegments.Choice?) { self.words = words; self.refused = refused; self.instead = instead }
    }
    public var shortcuts: [KeySegments.Choice]
    public var shortcut: String
    /// While one is recorded, in place of the choices.
    public var recorder: Recorder?
    public var note: Note?
    public var blurAddresses: Bool
    public var openAtLogin: Bool
    public var checkForUpdates: Bool
    /// The settings window's face.
    public var face: Face = .std
    public init(shortcuts: [KeySegments.Choice], shortcut: String, recorder: Recorder?, note: Note?, blurAddresses: Bool, openAtLogin: Bool, checkForUpdates: Bool,
                face: Face = .std) {
        self.shortcuts = shortcuts; self.shortcut = shortcut; self.recorder = recorder; self.note = note
        self.blurAddresses = blurAddresses; self.openAtLogin = openAtLogin; self.checkForUpdates = checkForUpdates
        self.face = face
    }
}

/// The Chat sub-page.
public struct GeneralChatValue {
    public var models: [KeySegments.Choice]
    public var model: String
    /// The thinking steps the model takes.
    public var steps: [KeySegments.Choice]
    public var step: String
    public var webLinks: Bool
    /// The user's own instructions, read as they are, and the fixed ones in force (the web or the no-web one).
    public var instructions: () -> String
    public var builtIn: String
    /// A picture draws the Instructions box scrolled to this part; nil: a window.
    public var part: QuickChatInstructions.Part?
    public init(models: [KeySegments.Choice], model: String, steps: [KeySegments.Choice], step: String, webLinks: Bool, instructions: @escaping () -> String,
                builtIn: String, part: QuickChatInstructions.Part?) {
        self.models = models; self.model = model; self.steps = steps; self.step = step; self.webLinks = webLinks
        self.instructions = instructions; self.builtIn = builtIn; self.part = part
    }
}

/// The Speech sub-page.
public struct GeneralSpeechValue {
    /// Return after dictation: "Shows text first" and "Sends at once", and whether the first is on.
    public var returns: [KeySegments.Choice]
    public var `return`: String
    public var showsFirst: Bool
    /// Hold to talk: the row's label, the switch's line and the note under it.
    public var holdLabel: String
    public var holdLine: String
    public var holdNote: String
    public var holdToTalk: Bool
    public var voice: QCVoiceInputChoice
    public var availability: QCVoiceInputAvailability
    public var language: QCVoiceInputLanguage
    public init(returns: [KeySegments.Choice], return chosen: String, showsFirst: Bool, holdLabel: String, holdLine: String, holdNote: String, holdToTalk: Bool,
                voice: QCVoiceInputChoice, availability: QCVoiceInputAvailability, language: QCVoiceInputLanguage) {
        self.returns = returns; self.return = chosen; self.showsFirst = showsFirst
        self.holdLabel = holdLabel; self.holdLine = holdLine; self.holdNote = holdNote; self.holdToTalk = holdToTalk
        self.voice = voice; self.availability = availability; self.language = language
    }
}

public struct GeneralValue {
    public enum Tab { case app(GeneralAppValue), chat(GeneralChatValue), speech(GeneralSpeechValue) }
    public var tab: Tab
    /// The strip's words about cl_quick's own data.
    public var data: String
    public init(tab: Tab, data: String) { self.tab = tab; self.data = data }
}

/// What General's controls do. A choice is named by its id.
public struct GeneralActions {
    public var appeared: () -> Void = {}
    public var disappeared: () -> Void = {}
    public var pickShortcut: (String) -> Void = { _ in }
    /// The recorder's keys: keep what was pressed, record again, leave the old shortcut.
    public var keepShortcut: () -> Void = {}
    public var recordAgain: () -> Void = {}
    public var cancelRecording: () -> Void = {}
    public var setBlur: (Bool) -> Void = { _ in }
    public var setLogin: (Bool) -> Void = { _ in }
    public var setUpdates: (Bool) -> Void = { _ in }
    public var setFace: (Face) -> Void = { _ in }
    public var openDiagnostics: () -> Void = {}
    public var pickModel: (String) -> Void = { _ in }
    public var pickThinking: (String) -> Void = { _ in }
    public var setWebLinks: (Bool) -> Void = { _ in }
    public var setInstructions: (String) -> Void = { _ in }
    public var pickReturn: (String) -> Void = { _ in }
    public var setHold: (Bool) -> Void = { _ in }
    public var pickVoice: (QCVoiceInputChoice) -> Void = { _ in }
    public var openVoiceSettings: (QCVoiceInputFix) -> Void = { _ in }
    /// The Speech sub-page came on screen, or went: what this Mac can do for voice input is looked at while it is there.
    public var speechShown: (Bool) -> Void = { _ in }
    public var revealData: () -> Void = {}
    public var removeData: () -> Void = {}
    public init() {}
}

// MARK: - The page

/// General on its own, following the app (the settings' pictures; the window draws the same cards: SettingsRoot).
public struct GeneralPage: View {
    @ObservedObject var live: QCLive<GeneralValue>
    let actions: GeneralActions
    public init(live: QCLive<GeneralValue>, actions: GeneralActions) { self.live = live; self.actions = actions }
    public var body: some View { GeneralCards(value: live.value, actions: actions) }
}

/// General: the sub-page the strip's track chose, then one quiet strip for cl_quick's own data.
struct GeneralCards: View {
    let value: GeneralValue
    let actions: GeneralActions

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // (no page title: the tile and the APP | CHAT | SPEECH track in the strip say where this is)
            switch value.tab {
            case .app(let v): AppCard(value: v, actions: actions)
            case .chat(let v): ChatCard(value: v, actions: actions)
            case .speech(let v): SpeechCard(value: v, actions: actions)
            }
            DataStrip(words: value.data, reveal: actions.revealData, remove: actions.removeData)
        }
        .onAppear(perform: actions.appeared)
        .onDisappear(perform: actions.disappeared)
    }
}

private struct DataStrip: View {
    let words: String
    let reveal: () -> Void
    let remove: () -> Void
    @Environment(\.face) private var face
    var body: some View {
        HStack(spacing: 10) {
            Text(words).font(.system(size: 11)).foregroundStyle(face.muted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Show in Finder", action: reveal)
            Button("Remove…", action: remove)
        }
        .buttonStyle(.sentenceKey())
        .padding(.horizontal, 12).padding(.vertical, 9)
        // (a light plate takes a fainter tint: the muted words still reach 4.5:1 on it)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(face.light ? 0.04 : 0.14)))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(face.light ? face.rule : Color.white.opacity(0.05), lineWidth: 1))
    }
}

/// A quiet line under a control.
private struct RowNote: View {
    let text: String
    var color: Color? = nil
    var lamp = false
    @Environment(\.face) private var face
    var body: some View {
        let c = color ?? face.muted
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if lamp { LED(color: c, size: 6).alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 1 } }
            Text(text).font(.system(size: 11)).foregroundStyle(c == face.muted ? c : c.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - App

/// App: one card, one grid (the shortcut, Blur addresses, Open at login, Updates, Diagnostics): every label on the left, every control in the
/// column beside them.
private struct AppCard: View {
    let value: GeneralAppValue
    let actions: GeneralActions
    @Environment(\.face) private var face

    var body: some View {
        SCard(title: "") {
            GridLine(label: "Shortcut", first: true) {
                VStack(alignment: .leading, spacing: 7) {
                    if let r = value.recorder { recorderRow(r) }
                    else {
                        KeySegments(choices: value.shortcuts, selected: value.shortcut, pick: actions.pickShortcut)
                        if let n = value.note { wayOut(n) }
                    }
                }
            }
            GridLine(label: "Blur addresses") {
                VStack(alignment: .leading, spacing: 7) {
                    SSwitch(isOn: Binding(get: { value.blurAddresses }, set: { actions.setBlur($0) }), on: "", off: "")
                    RowNote(text: value.blurAddresses
                            ? "Account addresses stay blurred until you click one."
                            : "Account addresses show in full.")
                }
            }
            GridLine(label: "Open at login") {
                SSwitch(isOn: Binding(get: { value.openAtLogin }, set: { actions.setLogin($0) }), on: "", off: "")
            }
            GridLine(label: "Updates") {
                VStack(alignment: .leading, spacing: 7) {
                    SSwitch(isOn: Binding(get: { value.checkForUpdates }, set: { actions.setUpdates($0) }), on: "", off: "")
                    RowNote(text: value.checkForUpdates
                            ? "About once a day, asks GitHub for a newer version; the menu says so. Nothing is downloaded."
                            : "No check: cl_quick makes no request to GitHub.")
                }
            }
            GridLine(label: "Face") {
                // (a width of its own: the pictures over the keys would else share the row with the space beside them)
                FacePicker(chosen: Binding(get: { value.face }, set: { actions.setFace($0) })).frame(width: 300)
            }
            GridLine(label: "Diagnostics") {
                VStack(alignment: .leading, spacing: 7) {
                    Button("Diagnostics…", action: actions.openDiagnostics).buttonStyle(.sentenceKey())
                    RowNote(text: "What cl_quick finds on this Mac, and a report to send that names nobody.")
                }
            }
        }
    }

    @ViewBuilder private func recorderRow(_ r: GeneralAppValue.Recorder) -> some View {
        HStack(spacing: 6) {
            DisplayWindow(text: r.keys ?? "Press the shortcut…", tone: r.keys == nil ? .amber : .normal, height: 22, size: 10)
            if r.keys != nil, r.refused == nil {
                Button(r.clash == nil ? "Keep" : "Keep anyway", action: actions.keepShortcut)
                    .buttonStyle(.sentenceKey(next: true))
            }
            if r.keys != nil { Button("Record again", action: actions.recordAgain) }
            Button("Cancel", action: actions.cancelRecording)
        }
        .buttonStyle(.sentenceKey())
        if r.keys != nil {
            if let why = r.refused { RowNote(text: why, color: face.danger, lamp: true) }
            else if let c = r.clash { RowNote(text: c + " Keep it anyway, or record another.", color: face.caution, lamp: true) }
        } else {
            RowNote(text: "Hold ⌘, ⌃ or ⌥ and press a key. Esc cancels.")
        }
    }

    /// A line under the shortcut and, under it, a preset to take instead.
    private func wayOut(_ n: GeneralAppValue.Note) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            RowNote(text: n.words, color: n.refused ? face.danger : face.caution, lamp: true)
            if let free = n.instead {
                Button("Pick \(free.title) instead") { actions.pickShortcut(free.id) }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(face.light ? face.link : Color.hex(0x9cc7ff))
                    .padding(.leading, 12)
            }
        }
    }
}

// MARK: - Speech

/// Speech: how you talk to the chat. One card: what Return does after dictation, the hold-to-talk key, and Voice input with
/// its language. Each applies at once; the app looks at this Mac (macOS, the keyboard's language, the microphone, Dictation) while this
/// page is on screen.
private struct SpeechCard: View {
    let value: GeneralSpeechValue
    let actions: GeneralActions
    @Environment(\.face) private var face

    var body: some View {
        SCard(title: "", line: "How you talk to the chat.") {
            GridLine(label: "Dictation", first: true) {
                VStack(alignment: .leading, spacing: 7) {
                    KeySegments(choices: value.returns, selected: value.return, pick: actions.pickReturn)
                    RowNote(text: value.showsFirst
                            ? "Return after dictation shows the text; Return again sends it."
                            : "Return after dictation sends the text at once.")
                }
            }
            // the second line of the Dictation row: one switch, off until chosen (a key that sends is a change in behaviour)
            GridLine(label: value.holdLabel) {
                VStack(alignment: .leading, spacing: 7) {
                    SSwitch(isOn: Binding(get: { value.holdToTalk }, set: { actions.setHold($0) }), on: value.holdLine, off: value.holdLine)
                    RowNote(text: value.holdNote)
                }
            }
            // the row is QCVoiceInputRow: the choices drawn like the rows above (this page's track and key), a choice
            // that can't work here dimmed, and a quiet line under them
            GridLine(label: "Voice input") {
                QCVoiceInputRow(choice: value.voice, availability: value.availability,
                                look: QCVoiceInputLook(legend: face.legend, trackLegend: face.trackLegend, legendShadow: face.legendShadow,
                                                       legendShadowY: face.legendShadowY, note: face.muted, link: face.soft),
                                language: value.language,
                                track: { WellShape(well: face.track, radius: 5) },
                                key: { RaisedShape(finish: face.key, radius: 3) },
                                pick: actions.pickVoice,
                                open: actions.openVoiceSettings)
            }
        }
        .onAppear { actions.speechShown(true) }
        .onDisappear { actions.speechShown(false) }
    }
}

// MARK: - Chat

/// General ▸ CHAT: what new chats start with. One card: the model and thinking, links and search, and the user's own
/// instructions. Each applies to a new chat; an open chat keeps what it started with. It never changes the window's
/// height with what is typed: the box has a fixed height and scrolls inside itself, with the built-in text above the user's.
private struct ChatCard: View {
    let value: GeneralChatValue
    let actions: GeneralActions
    /// The part of the Instructions box in view (it opens on Custom), which link is lit; and the last jump asked for.
    @State private var active: QuickChatInstructions.Part = .custom
    @State private var jump: SJump?
    @State private var jumpID = 0
    @Environment(\.face) private var face

    var body: some View {
        SCard(title: "", line: "What new chats start with. Changes apply to new chats; open chats keep theirs.") {
            // the newest of each family the default profile's account has, by name; its model's thinking steps
            GridLine(label: "Model", first: true) {
                KeySegments(choices: value.models, selected: value.model, pick: actions.pickModel)
            }
            GridLine(label: "Thinking") {
                KeySegments(choices: value.steps, selected: value.step, pick: actions.pickThinking)
            }
            GridLine(label: "Links and search") {
                SSwitch(isOn: Binding(get: { value.webLinks }, set: { actions.setWebLinks($0) }),
                        on: "Claude can open links and search; pages count toward usage.",
                        off: "Claude can't open links or search; links stay text.")
            }
            GridLine(label: "Instructions", fill: true) { instructionsField }
        }
    }

    /// The user's own lines, added after the fixed instructions of a new chat: saved as they are typed, in a box of about
    /// seven lines that scrolls and shows the built-in text read-only above them (the web or the no-web one, by Links and
    /// search, swapped live); at most 1,000 characters of their own, with a live counter.
    private var instructionsField: some View {
        let n = value.instructions().count
        let counter: Color = { switch QuickChatInstructions.level(n) {
            case .plain: return face.muted
            case .near: return face.light ? face.caution : Color.hex(0xffb24a)
            case .full: return face.light ? face.danger : Color.hex(0xff7b7b) } }()
        // a picture draws the box scrolled to the part its page names (chat-custom: Custom; chat-builtin: Built in)
        let shownPart = value.part ?? active
        return VStack(alignment: .leading, spacing: 7) {
            SJumpLinks(active: shownPart) { part in jumpID += 1; jump = SJump(part: part, id: jumpID) }
                .frame(height: 28, alignment: .center)
            SInstructionsBox(placeholder: "For example: “Answer in Ukrainian.” “Prefer tables for comparisons.”",
                             text: Binding(get: { value.instructions() }, set: { actions.setInstructions(QuickChatInstructions.clamp($0)) }),
                             builtIn: value.builtIn,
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
