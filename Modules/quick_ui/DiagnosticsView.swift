// The UI module (Modules/quick_ui): Diagnostics: what cl_quick found out about itself, in sections, each finding with whether it is fine; looked
// at again, copied or saved with everything that names a person taken out. cl_audit's sheet, on this window's face. What is looked at, the
// redaction and where the file goes are the app's (Sources/Doctor.swift). Settings ▸ General ▸ App opens it.

import SwiftUI
import cl_ui

public enum DiagnosticsStatus: CaseIterable, Sendable {
    case ok, note, warning, failed

    var word: String {
        switch self {
        case .ok: return "OK"
        case .note: return "Note"
        case .warning: return "Check"
        case .failed: return "Failed"
        }
    }
    var symbol: String {
        switch self {
        case .ok: return "checkmark"
        case .note: return "info"
        case .warning: return "exclamationmark"
        case .failed: return "xmark"
        }
    }
    func color(_ face: FaceTheme) -> Color {
        switch self {
        case .ok: return face.ok
        case .note: return face.muted
        case .warning: return face.caution
        case .failed: return face.danger
        }
    }
}

public struct DiagnosticsValue: Equatable, Sendable {
    public struct Finding: Equatable, Sendable {
        public var name: String, status: DiagnosticsStatus, detail: String
        public init(name: String, status: DiagnosticsStatus, detail: String) { self.name = name; self.status = status; self.detail = detail }
    }
    public struct Section: Equatable, Sendable {
        public var title: String, findings: [Finding]
        public init(title: String, findings: [Finding]) { self.title = title; self.findings = findings }
    }
    /// None until the first look is done.
    public var sections: [Section]
    /// When: "14:02".
    public var checked: String?
    public var running: Bool
    /// Why the file wasn't saved.
    public var problem: String?

    public init(sections: [Section], checked: String?, running: Bool, problem: String?) {
        self.sections = sections; self.checked = checked; self.running = running; self.problem = problem
    }

    /// The worst of it in a few words, and its colour's status.
    var summary: (words: String, status: DiagnosticsStatus) {
        let all = sections.flatMap(\.findings).map(\.status)
        func n(_ s: DiagnosticsStatus) -> Int { all.filter { $0 == s }.count }
        if all.isEmpty { return ("Looking…", .note) }
        if n(.failed) > 0 { return ("\(n(.failed)) failed" + (n(.warning) > 0 ? ", \(n(.warning)) to check" : ""), .failed) }
        if n(.warning) > 0 { return ("\(n(.warning)) to check", .warning) }
        return ("Nothing wrong", .ok)
    }
}

public struct DiagnosticsActions {
    public var run: () -> Void = {}
    /// Whether it is on the clipboard.
    public var copy: () -> Bool = { false }
    public var save: () -> Void = {}
    public var close: () -> Void = {}
    /// The sheet has gone from the screen.
    public var gone: () -> Void = {}
    public init() {}
}

/// The sheet. It keeps its size, and its keys their places, whatever is found: the findings scroll.
public struct DiagnosticsSheet: View {
    let value: DiagnosticsValue
    let actions: DiagnosticsActions
    @State private var copied = false
    @Environment(\.face) private var face
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.qcRendering) private var rendering
    static let width: CGFloat = 540, listHeight: CGFloat = 340

    /// Told where each key is (a check: they never move).
    var noted: ((String, CGRect) -> Void)?

    public init(value: DiagnosticsValue, actions: DiagnosticsActions) { self.value = value; self.actions = actions }

    @ViewBuilder private func place(_ key: String) -> some View {
        if let noted { GeometryReader { g in Color.clear.onAppear { noted(key, g.frame(in: .global)) } } }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            head
            findings
                .frame(height: Self.listHeight, alignment: .top)
                .overlay { if value.sections.isEmpty { ProgressView().controlSize(.small).transition(.opacity) } }
                .opacity(value.running && !value.sections.isEmpty ? 0.55 : 1)
            // (what is wrong stands where what leaves with the report is said: two lines of room, whichever it is)
            Text(value.problem ?? "A copy or a file of this leaves out addresses, account ids, keys, folders of yours, your name and your profiles' names.")
                .font(.system(size: 11)).foregroundStyle(value.problem == nil ? face.muted : face.danger).lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28, alignment: .topLeading)
                .help(value.problem ?? "")
            HStack(spacing: 8) {
                Button(action: actions.run) { Text(value.running ? "Looking…" : "Run Again").frame(width: 62) }.disabled(value.running).background(place("run"))
                Button { if actions.copy() { copied = true } } label: { Text(copied ? "Copied" : "Copy Report").frame(width: 76) }
                    .disabled(value.checked == nil).background(place("copy"))
                Button(action: actions.save) { Text("Save Report…").frame(width: 84) }.disabled(value.checked == nil).background(place("save"))
                Spacer(minLength: 8)
                Button("Done", action: actions.close).buttonStyle(.sentenceKey(next: true)).keyboardShortcut(.cancelAction).background(place("done"))
            }
            .buttonStyle(.sentenceKey())
        }
        .animation(face.animation(.standard, reduceMotion: still), value: value)
        .animation(face.animation(.standard, reduceMotion: still), value: copied)
        .padding(16).frame(width: Self.width)
        .background(RaisedShape(finish: face.chassis, radius: 0))
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            copied = false
        }
    }

    /// The title, and the outcome at a glance.
    private var head: some View {
        let s = value.summary
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Diagnostics").font(.system(size: 15, weight: .semibold)).foregroundStyle(face.text)
                Text("cl_quick looks at itself and at your profiles' setup. It only reads, and changes nothing.")
                    .font(.system(size: 11.5)).foregroundStyle(face.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 6) {
                    Circle().fill(s.status.color(face)).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(s.words).font(.system(size: 12, weight: .semibold)).foregroundStyle(face.text)
                }
                Text(value.checked.map { "checked \($0)" } ?? " ").font(.system(size: 11)).monospacedDigit().foregroundStyle(face.muted)
            }
            // (as wide as its longest words, so the line beside it never wraps anew)
            .lineLimit(1).frame(width: 128, alignment: .trailing)
        }
    }

    /// Every section, a card each.
    @ViewBuilder private var findings: some View {
        let cards = VStack(alignment: .leading, spacing: 12) {
            ForEach(value.sections, id: \.title) { s in
                SCard(title: s.title) {
                    ForEach(Array(s.findings.enumerated()), id: \.element.name) { i, f in DiagnosticsRow(finding: f, first: i == 0) }
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // (a picture can't draw a scroll view)
        if rendering { cards.fixedSize(horizontal: false, vertical: true).frame(height: Self.listHeight, alignment: .top).clipped() }
        // (a little wider than what is around it: the cards' edges and shadows aren't cut, and the cards line up with the rest)
        else { ScrollView { cards.padding(.vertical, 3).padding(.horizontal, 4) }.padding(.horizontal, -4) }
    }
}

/// A finding: its badge and name in columns of their own, and what was found beside them, on as many lines as it takes.
private struct DiagnosticsRow: View {
    let finding: DiagnosticsValue.Finding
    let first: Bool
    @Environment(\.face) private var face

    var body: some View {
        VStack(spacing: 0) {
            if !first { Rectangle().fill(face.hairline).frame(height: 1) }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                badge
                Text(finding.name).font(.system(size: 12)).foregroundStyle(face.soft).frame(width: 132, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                Text(finding.detail).font(.system(size: 12)).foregroundStyle(face.text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(finding.name), \(finding.status.word): \(finding.detail)")
    }

    /// Whether it is fine, as a sign, a word and a colour.
    private var badge: some View {
        let c = finding.status.color(face)
        return HStack(spacing: 4) {
            Image(systemName: finding.status.symbol).font(.system(size: 8, weight: .bold)).frame(width: 9)
            Text(finding.status.word).font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(c).lineLimit(1)
        .frame(width: 58, height: 17)
        .background(Capsule().fill(c.opacity(0.16)))
    }
}
