// The UI module (Modules/quick_ui): "Waiting on you", one row, collapsed and opened. Two lines. The first: a dot, the folder, what
// kind of wait, a warning tag if there is one, who and where and how long, and Open at the right edge. The second: what is asked,
// and under Open the small Deny and Allow keys (or "Sending…", or "Sent"). Open is on every row, the same width, at the same edge, on
// the same line, so the eye finds it. Values and closures only.

import AppKit
import SwiftUI

/// The words and the colours the list's rows share.
enum WaitingStyle {
    static let tint = Color(.sRGB, red: 250 / 255, green: 249 / 255, blue: 245 / 255, opacity: 0.06)
    static let rule = Color(.sRGB, red: 222 / 255, green: 220 / 255, blue: 209 / 255, opacity: 0.10)
    static let amber = QCColor.hex(0xFFB84D)
    static let attention = QCColor.hex(0xFF9F0A)
    static let green = QCColor.hex(0x30D158)

    static func kindLabel(_ k: WaitingRowValue.Kind) -> String {
        switch k {
        case .permission: return "Needs permission"
        case .question: return "Question"
        case .finished: return "Finished"
        case .paused: return "Paused"
        case .failed: return "Failed"
        }
    }
    static func placeLabel(_ p: WaitingRowValue.Place) -> String {
        switch p { case .terminal: return "Terminal"; case .claudeApp: return "Claude app"; case .elsewhere: return "Elsewhere" }
    }
    static func meta(_ r: WaitingRowValue) -> String {
        [r.profile, placeLabel(r.place), r.waitingFor].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    static func dot(_ k: WaitingRowValue.Kind) -> Color {
        switch k {
        case .permission, .question: return attention
        case .finished: return green
        case .paused: return QCColor.muted
        case .failed: return QCColor.crimson
        }
    }
    /// A request that is answered where the session runs: cl_quick can't see it, so the row says so and keeps Open.
    static func answeredThere(_ r: WaitingRowValue) -> Bool { r.kind == .permission && r.place == .elsewhere }
    /// What the request box is called, by what is asked.
    static func boxLabel(_ k: WaitingRowValue.Kind) -> String {
        switch k { case .permission: return "Request"; case .question: return "Question"; case .finished: return "Last answer"; case .paused: return "Paused at"; case .failed: return "What happened" }
    }
    static func voice(_ r: WaitingRowValue) -> String {
        "\(r.folder), \(kindLabel(r.kind).lowercased()), waiting \(r.waitingFor)" + (r.profile.map { ", \($0)" } ?? "") + ", \(placeLabel(r.place)). " + r.summary
    }
}

/// One row of the list.
struct WaitingRowView: View {
    let row: WaitingRowValue
    let expanded: Bool
    let selected: Bool
    let actions: WaitingRowValue.ActionState
    let allowEnabled: Bool
    let fullShown: Bool
    let onOpen: (String) -> Void
    let onAllow: (String) -> Void
    let onDeny: (String) -> Void
    let onAsk: (String) -> Void
    let onToggle: (String) -> Void
    let onShowFull: (String) -> Void
    @State private var hover = false

    private var expandable: Bool { row.detail != nil }
    private var lit: Bool { hover || selected }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 9) {
                Circle().fill(WaitingStyle.dot(row.kind)).frame(width: 7, height: 7).padding(.top, 9.5)
                VStack(alignment: .leading, spacing: 0) { first; second }
            }
            if expanded, let d = row.detail {
                WaitingDetailView(row: row, detail: d, fullShown: fullShown, onAsk: onAsk, onShowFull: onShowFull).padding(.leading, 16)
            }
        }
        .padding(.horizontal, WaitingMetrics.rowInset).padding(.top, 6).padding(.bottom, 7)
        .background(Rectangle().fill(lit || expanded ? Color(.sRGB, red: 250 / 255, green: 249 / 255, blue: 245 / 255, opacity: 0.06) : .clear))
        .overlay(Group { if selected { Rectangle().strokeBorder(Color.white.opacity(0.24), lineWidth: 1) } })
        .contentShape(Rectangle())
        .onTapGesture { if expandable { onToggle(row.id) } }
        .onHover { hover = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WaitingStyle.voice(row))
        .accessibilityValue(expandable ? (expanded ? "Opened" : "Closed") : "")
        .accessibilityAction(named: expanded ? "Hide details" : "Show details") { if expandable { onToggle(row.id) } }
    }

    /// Line 1: the folder, the kind of wait, a warning, then who, where and how long; the chevron; Open at the edge.
    private var first: some View {
        // the kind of wait goes first when the line is too full (a long folder, a warning, two profiles); the dot and the summary say it too
        ViewThatFits(in: .horizontal) { line1(showKind: true); line1(showKind: false) }
            .frame(height: WaitingMetrics.line1)
    }

    private func line1(showKind: Bool) -> some View {
        HStack(spacing: 8) {
            Text(row.folder).font(.system(size: 13, weight: .medium)).foregroundColor(QCColor.text).lineLimit(1).truncationMode(.middle).layoutPriority(2)
            if showKind { Text(WaitingStyle.kindLabel(row.kind)).font(.system(size: 11.5)).foregroundColor(QCColor.muted).lineLimit(1).fixedSize() }
            if let w = row.warning {
                Text(w).font(.system(size: 11.5)).foregroundColor(WaitingStyle.amber).lineLimit(1).fixedSize()
                    .padding(.horizontal, 6).frame(height: 17)
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(WaitingStyle.amber.opacity(0.65), lineWidth: 1))
                    .accessibilityLabel("Warning: \(w)")
            }
            Spacer(minLength: 6)
            Text(WaitingStyle.meta(row)).font(.system(size: 11.5)).foregroundColor(QCColor.muted).lineLimit(1).fixedSize().layoutPriority(3)
            if expandable {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundColor(QCColor.muted)
                    .rotationEffect(.degrees(expanded ? 180 : 0)).frame(width: 14, height: 14)
                    .accessibilityHidden(true)
            }
            Button { onOpen(row.id) } label: { Text("Open").frame(width: WaitingMetrics.openWidth) }
                .buttonStyle(WaitingKeyStyle(role: .open))
                .help(row.place == .elsewhere ? "Bring forward the window that holds this session" : "Bring this session's window forward")
                .accessibilityLabel("Open \(row.folder)")
                .accessibilityHint(row.place == .claudeApp ? "Brings the Claude app forward" : row.place == .terminal ? "Brings the Terminal forward" : "Brings the window that holds the session forward")
        }
    }

    /// Line 2: what is asked, and at the right edge, under Open, Deny and Allow, or what became of the click.
    private var second: some View {
        HStack(spacing: 10) {
            Group {
                if WaitingStyle.answeredThere(row) {
                    Text("Answered there. cl_quick can't see this request.").font(.system(size: 12)).foregroundColor(QCColor.muted)
                } else {
                    Text(row.summary)
                        .font(row.kind == .permission ? .system(size: 12, design: .monospaced) : .system(size: 12))
                        .foregroundColor(row.kind == .permission ? QCColor.soft : QCColor.muted)
                }
            }
            .lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .frame(height: WaitingMetrics.line2)
    }

    @ViewBuilder private var trailing: some View {
        switch actions {
        case .ready:
            HStack(spacing: 6) {
                Button { onDeny(row.id) } label: { Text("Deny").padding(.horizontal, 9) }
                    .buttonStyle(WaitingKeyStyle(role: .deny))
                    .accessibilityLabel("Deny the request in \(row.folder)")
                    .help("Says no to this request")
                Button { onAllow(row.id) } label: { Text("Allow").padding(.horizontal, 9) }
                    .buttonStyle(WaitingKeyStyle(role: row.warning == nil ? .allow : .allowQuiet))
                    .disabled(!allowEnabled)
                    .accessibilityLabel("Allow the request in \(row.folder)")
                    .accessibilityHint(allowEnabled ? "" : "Open the row and read the whole request first")
                    .help(allowEnabled ? "Says yes to this request" : "Open the row and read the whole request first")
            }
        case .sending:
            Text("Sending…").font(.system(size: 12)).foregroundColor(QCColor.muted).accessibilityLabel("Sending the answer")
        case .sent:
            Text("Sent").font(.system(size: 12)).foregroundColor(QCColor.soft).accessibilityLabel("Answer sent")
        case .none:
            EmptyView()
        }
    }
}

/// What an opened row shows: why Claude asks, the request in a box capped at six lines, what Claude says it does, the folder and mode,
/// and Ask Claude.
struct WaitingDetailView: View {
    let row: WaitingRowValue
    let detail: WaitingDetailValue
    let fullShown: Bool
    let onAsk: (String) -> Void
    let onShowFull: (String) -> Void
    @Environment(\.qcRendering) private var rendering

    private var lines: [Substring] { detail.fullText.split(separator: "\n", omittingEmptySubsequences: false) }
    private var capped: Bool { detail.lineCount > WaitingMetrics.boxLines }
    private var shown: String {
        let l = (capped && !fullShown) ? Array(lines.prefix(WaitingMetrics.boxLines)) : lines
        return l.joined(separator: "\n")
    }
    private var mono: Bool { row.kind == .permission }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let said = detail.claudeSaid, !said.isEmpty {
                label("Claude said, just before this")
                Text(said).font(.system(size: 12.5)).foregroundColor(QCColor.soft).lineLimit(5)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 9).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(WaitingStyle.tint))
            }
            HStack(spacing: 6) {
                label(WaitingStyle.boxLabel(row.kind))
                if detail.lineCount > 1 { Text("\(detail.lineCount) lines").font(.system(size: 11)).foregroundColor(QCColor.muted).padding(.top, 8) }
            }
            box
            if detail.hidden && row.kind == .permission {
                Text("Some of this is hidden (it looks like a password or key). Answer it in the session if you need to see it.")
                    .font(.system(size: 11.5)).foregroundColor(WaitingStyle.attention).padding(.top, 8).fixedSize(horizontal: false, vertical: true)
            }
            if let does = detail.claudeSaysItDoes, !does.isEmpty {
                (Text("Claude says it does: ").foregroundColor(QCColor.muted) + Text(does).foregroundColor(QCColor.soft))
                    .font(.system(size: 11.5)).padding(.top, 8).fixedSize(horizontal: false, vertical: true)
            }
            facts
            if row.kind == .permission && row.place != .elsewhere { ask }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 2)
    }

    private func label(_ s: String) -> some View {
        Text(s).font(.system(size: 11, weight: .semibold)).foregroundColor(QCColor.muted).padding(.top, 8).padding(.bottom, 3)
    }

    private var box: some View {
        VStack(alignment: .leading, spacing: 0) {
            let text = Text(shown).font(mono ? .system(size: 12, design: .monospaced) : .system(size: 12.5)).foregroundColor(QCColor.soft)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 9).padding(.vertical, 6)
            if fullShown && lines.count > WaitingMetrics.boxMaxLines && !rendering {
                ScrollView(.vertical) { text }.frame(maxHeight: CGFloat(WaitingMetrics.boxMaxLines) * 17 + 12)
            } else {
                text
            }
            if capped {
                Rectangle().fill(WaitingStyle.rule).frame(height: 1)
                Button { onShowFull(row.id) } label: {
                    Text(fullShown ? "Show fewer lines" : "Show all \(detail.lineCount) lines").padding(.horizontal, 9).frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(WaitingKeyStyle(role: .text))
                .accessibilityLabel(fullShown ? "Show fewer lines of the request" : "Show all \(detail.lineCount) lines of the request")
            }
        }
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(QCColor.code))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var facts: some View {
        let parts = [detail.folderPath.map { "Folder \(waitingShortPath($0))" }, detail.mode.map { "Mode: \($0)" }].compactMap { $0 }
        if !parts.isEmpty {
            Text(parts.joined(separator: " · ")).font(.system(size: 11.5)).foregroundColor(QCColor.muted).lineLimit(1).truncationMode(.middle).padding(.top, 8)
        }
    }

    /// Ask Claude: it puts the request into the chat with a ready question; that sends the text to Claude through the chat's own
    /// account, and the row says so in one line.
    private var ask: some View {
        HStack(alignment: .center, spacing: 10) {
            Button { onAsk(row.id) } label: { Text("Ask Claude").padding(.horizontal, 10) }
                .buttonStyle(WaitingKeyStyle(role: .open))
                .accessibilityLabel("Ask Claude about this request")
                .accessibilityHint("Sends this request to Claude through your chat")
            Text("Asks “What does this do? Is it safe?” and sends this text to Claude through your chat" + (row.profile.map { " (\($0))." } ?? "."))
                .font(.system(size: 11.5)).foregroundColor(QCColor.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }
}
