// The UI module (Modules/quick_ui): the settings window, in cl_audit's look. The window itself, the strip of tiles (General, a tile per
// profile with its lamp, and the + tile), and the page under it: General (SettingsGeneral.swift), a profile (SettingsProfile.swift) or Add
// a profile (SettingsAdd.swift). A page shows a value and calls closures: the app reads the profiles, the accounts and the settings, and
// does what a key says (Sources/SettingsWindow.swift). No (i): a plain line where something needs saying.

import AddressPrivacy
import AppKit
import SwiftUI
import cl_ui

public enum SettingsPage: Hashable {
    case general, profile(String), add
}

/// General's three sub-pages: the app's own settings, what new chats start with, and how you talk to the chat.
public enum GeneralTab: String, CaseIterable {
    case app, chat, speech
    public var title: String {
        switch self {
        case .app: return "App"
        case .chat: return "Chat"
        case .speech: return "Speech"
        }
    }
}

// MARK: - The window

/// The settings window: cl_quick has no menu bar of its own, so the Edit keys reach the text field or box that has the keyboard from here
/// (the Instructions box takes ⌘A, ⌘C, ⌘V, ⌘X, ⌘Z and ⇧⌘Z).
public final class SettingsNSWindow: NSWindow {
    /// The edit action a key stands for, or nil: not an edit key.
    public var editAction: (NSEvent) -> Selector? = { _ in nil }
    public override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if let action = editAction(e), firstResponder?.tryToPerform(action, with: self) == true { return true }
        return super.performKeyEquivalent(with: e)
    }
}

/// What the window shows now.
public struct SettingsValue {
    /// The page under the strip.
    public enum Content { case general(GeneralValue), add(AddValue), profile(ProfileValue) }
    public var tiles: [SettingsTiles.Item]
    public var page: SettingsPage
    public var content: Content
    /// What the Diagnostics sheet shows, until it has gone from the screen; and whether it is up.
    public var diagnostics: DiagnosticsValue?
    public var showsDiagnostics: Bool
    /// The window's face, the sheet's too.
    public var face: Face = .std
    public init(tiles: [SettingsTiles.Item], page: SettingsPage, content: Content, diagnostics: DiagnosticsValue? = nil, showsDiagnostics: Bool = false,
                face: Face = .std) {
        self.tiles = tiles; self.page = page; self.content = content; self.diagnostics = diagnostics; self.showsDiagnostics = showsDiagnostics
        self.face = face
    }
}

/// What the window's pages do. `profile`: the actions of a profile's page, by its id.
public struct SettingsActions {
    let open: (SettingsPage) -> Void
    let general: GeneralActions
    let add: AddActions
    let profile: (String) -> ProfilePageActions
    let diagnostics: DiagnosticsActions
    public init(open: @escaping (SettingsPage) -> Void, general: GeneralActions, add: AddActions, profile: @escaping (String) -> ProfilePageActions,
                diagnostics: DiagnosticsActions = DiagnosticsActions()) {
        self.open = open; self.general = general; self.add = add; self.profile = profile; self.diagnostics = diagnostics
    }
}

public struct SettingsRoot: View {
    @ObservedObject private var live: QCLive<SettingsValue>
    private let tab: Binding<GeneralTab>
    private let actions: SettingsActions
    private let privacy: AddressPrivacy

    /// `tab` and `setTab`: General's sub-page.
    public init(live: QCLive<SettingsValue>, tab: @escaping () -> GeneralTab, setTab: @escaping (GeneralTab) -> Void, actions: SettingsActions, privacy: AddressPrivacy) {
        self.live = live; self.tab = Binding(get: { tab() }, set: { setTab($0) }); self.actions = actions; self.privacy = privacy
    }

    public var body: some View {
        let now = live.value
        // (the face is put round the pages, not in them: they read it from the environment, the plate under them too)
        SettingsPages(now: now, tab: tab, actions: actions, privacy: privacy)
            .face(now.face)
    }

    /// The pages as a window's content.
    public func hosted() -> NSView { NSHostingView(rootView: self) }
}

/// The strip and the page under it, on the face's plate.
private struct SettingsPages: View {
    let now: SettingsValue
    let tab: Binding<GeneralTab>
    let actions: SettingsActions
    let privacy: AddressPrivacy
    @Environment(\.face) private var face
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SettingsTiles(profiles: now.tiles, page: now.page, tab: tab, pick: actions.open)
                switch now.content {
                case .general(let g): GeneralCards(value: g, actions: actions.general)
                case .add(let a): AddForm(value: a, actions: actions.add)
                case .profile(let p): ProfileForm(value: p, actions: actions.profile(p.id), privacy: privacy)
                }
            }
            .padding(18)
        }
        .frame(minWidth: 600, minHeight: 460)          // the shortcut's seven choices in one row
        .background(RaisedShape(finish: face.chassis, radius: 0))
        // one face fades into the next (at once with Reduce motion)
        .animation(face.animation(.standard, reduceMotion: still), value: face.face)
        .sheet(isPresented: Binding(get: { now.showsDiagnostics }, set: { if !$0 { actions.diagnostics.close() } }), onDismiss: actions.diagnostics.gone) {
            if let d = now.diagnostics { DiagnosticsSheet(value: d, actions: actions.diagnostics).face(now.face) }
        }
    }
}

// MARK: - The strip

/// A profile's health, the same lamp wherever the profile is drawn: green signed in, amber waiting for a sign-in, red
/// when its sign-in is broken.
public enum Lamp { case ok, waiting, broken
    func color(_ face: FaceTheme) -> Color { self == .ok ? face.ok : self == .waiting ? face.caution : face.danger }
}

/// The strip: General, a tile per profile with its lamp, and + for Add a profile.
public struct SettingsTiles: View {
    public struct Item: Identifiable {
        public let id: String
        public let name: String
        public let sub: String
        public let lamp: Lamp
        /// Off: the tile is dimmed, its lamp out, and "Disabled" stands where the account is. It opens its page as ever.
        public let enabled: Bool
        public init(id: String, name: String, sub: String, lamp: Lamp, enabled: Bool = true) {
            self.id = id; self.name = name; self.sub = sub; self.lamp = lamp; self.enabled = enabled
        }
    }
    let profiles: [Item]
    let page: SettingsPage
    /// General's sub-page (APP | CHAT | SPEECH), under the tiles while General is the page.
    var tab: Binding<GeneralTab> = .constant(.app)
    var pick: (SettingsPage) -> Void = { _ in }
    @Environment(\.face) private var face

    public init(profiles: [Item], page: SettingsPage, tab: Binding<GeneralTab> = .constant(.app), pick: @escaping (SettingsPage) -> Void = { _ in }) {
        self.profiles = profiles; self.page = page; self.tab = tab; self.pick = pick
    }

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

    public var body: some View {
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
                    ProfileTileFace(item: p)
                }
                .onTapGesture { pick(.profile(p.id)) }
            }
            TileKey(selected: page == .add) { Text("+").font(.system(size: 20, weight: .light)).frame(minWidth: 14) }
                .onTapGesture { pick(.add) }
                .help("Add a profile")
        }
    }
}

/// A profile's tile: its lamp, its name and its account, or "Disabled" there. As wide as the wider of the two either way, so the tiles after
/// it stay where they are.
private struct ProfileTileFace: View {
    let item: SettingsTiles.Item
    @Environment(\.face) private var face
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                LED(color: item.lamp.color(face), size: 7).opacity(item.enabled ? 1 : 0)
                LED(color: face.muted, lit: false, size: 7).opacity(item.enabled ? 0 : 1)
            }
            ZStack(alignment: .leading) {
                TileText(title: item.name, sub: item.sub).opacity(item.enabled ? 1 : 0).accessibilityHidden(!item.enabled)
                TileText(title: item.name, sub: "Disabled").opacity(item.enabled ? 0 : face.highContrast ? 0.9 : 0.8).accessibilityHidden(item.enabled)
            }
        }
        .animation(face.animation(.standard, reduceMotion: still), value: item.enabled)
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

// MARK: - Rows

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

/// What a notice box says by its colour: it went well, something is under way, something went wrong.
public enum SettingsTone { case ok, waiting, bad }

/// A sentence in a tinted box, with its keys: what went wrong or what's under way, and what to do about it.
struct NoticeBox<Keys: View>: View {
    let tone: SettingsTone
    var title: String = ""
    var text: String = ""
    @ViewBuilder let keys: Keys
    @Environment(\.face) private var face

    var body: some View {
        NoticeFrame(tone: tone) { c in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                LED(color: c, size: 7).alignmentGuide(.firstTextBaseline) { d in d[.bottom] }
                (Text(title).fontWeight(.semibold).foregroundColor(face.text) + Text(text.isEmpty ? "" : " " + text).foregroundColor(face.soft))
                    .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
        } keys: { keys }
    }
}

/// The same box with a sentence that may hold an account address: the address is blurred until it is clicked (Blur addresses),
/// like everywhere but the account rows. Short lines under it, numbered.
struct WordsNoticeBox<Keys: View>: View {
    let tone: SettingsTone
    let words: QCWords
    var steps: [QCWords] = []
    let privacy: AddressPrivacy
    @ViewBuilder let keys: Keys
    @Environment(\.face) private var face

    var body: some View {
        NoticeFrame(tone: tone) { c in
            HStack(alignment: .top, spacing: 8) {
                LED(color: c, size: 7).padding(.top, 4)
                VStack(alignment: .leading, spacing: 4) {
                    QCSentence(words: words, size: 12, color: face.soft, strongColor: face.text, privacy: privacy)
                        .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .top, spacing: 6) {
                            Text("\(i + 1).").foregroundColor(face.muted).frame(width: 14, alignment: .trailing)
                            QCSentence(words: step, size: 12, color: face.soft, strongColor: face.text, privacy: privacy)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.system(size: 12))
                    }
                }
            }
        } keys: { keys }
    }
}

/// The tinted box of both, its lamp's colour handed to the words.
private struct NoticeFrame<Words: View, Keys: View>: View {
    let tone: SettingsTone
    @ViewBuilder let words: (Color) -> Words
    @ViewBuilder let keys: Keys
    @Environment(\.face) private var face

    var body: some View {
        let c = tone == .ok ? face.ok : tone == .waiting ? face.caution : face.danger
        VStack(alignment: .leading, spacing: 8) {
            words(c)
            HStack(spacing: 6) { keys }.buttonStyle(.sentenceKey()).padding(.leading, 15)
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(c.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(c.opacity(0.4), lineWidth: 1))
    }
}
