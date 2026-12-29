// The UI module (Modules/quick_ui): the chat window's top line. The session and week meters of the account in use, as much of them as the
// width holds, a card with what the line left out while the pointer is on them, and New chat and Hide in the corner.

import ProfileCore
import SwiftUI

/// The chat's top line: the session and week meters, then New chat and Hide. The profile is only the field row's key
/// ("● Main ⌄"), whose menu has the account's address and Settings for the profile.
public struct QCHeader: View {
    let value: QCHeaderValue
    let act: QCChatActions
    let targets: QCStepTargets
    /// The pointer is on the meters: their card shows what the line had to leave out.
    @State private var meterHover = false
    @State private var line = QCLineState()
    @Environment(\.qcHover) private var pictureHover
    @Environment(\.qc) private var qc

    public init(value: QCHeaderValue, act: QCChatActions, targets: QCStepTargets) { self.value = value; self.act = act; self.targets = targets }

    public var body: some View {
        let on = meterHover || pictureHover
        // the meters on the left, on the window's 10 pt line (where the answers and the field box start), the empty
        // middle the window's to move, and in the corner New chat and Hide together in one darker capsule, 9 pt in from
        // the top and the right, its corners following the window's; 46 pt high, all centred on one line
        HStack(spacing: 8) {
            // the chat runs on the profile's API key: the meters beside it are the plan's, which this chat isn't using
            if let tag = value.keyTag { QCKeyTag(text: tag) }
            QCHeaderInfo(level: value.level?(), targets: targets, meterHover: $meterHover, state: $line)
            HStack(spacing: 2) {
                QCCornerButton(symbol: "plus", help: "New chat (⌘N)", key: "new") { act(.newChat) }
                QCCornerButton(symbol: "xmark", help: "Hide (Esc)", key: "close") { act(.hide) }
            }
            .background(RoundedRectangle(cornerRadius: QCCornerButton.radius, style: .continuous).fill(qc.capsule))
            .qcControl()          // the gap between the two as well: a press anywhere on the capsule never moves the window
            .qcMark("header-buttons", targets)
        }
        .padding(.leading, QCSpace.gap).padding(.trailing, QCSpace.cornerInset)
        .frame(height: QCSpace.header)
        .qcDraggable()
        .overlay(alignment: .topLeading) {
            // a card under the meters, on the same 10 pt line, only for what the line had to leave out: while the
            // pointer is on the meters, their dropped parts
            let rows = on ? QCHeaderCard.rows(value.level?(), shown: line.detail) : []
            if !rows.isEmpty {
                QCHeaderCard(rows: rows)
                    .padding(.leading, QCSpace.gap).offset(y: QCSpace.header - 2).allowsHitTesting(false)
            }
        }
    }
}

/// What the header line left out, under the header: for each window only the parts of its meter the line dropped (its
/// share, when it resets, its label when none is left). The bar and anything the line shows are not repeated; the
/// window's label ("5h", "wk") is the row's key.
struct QCHeaderCard: View {
    struct Row: Identifiable {
        let id: String
        let label: String
        /// The share's words, and the number that colours them.
        var share: (text: String, of: Double?)?
        var resets: String?
    }

    let rows: [Row]
    @Environment(\.qc) private var qc

    /// The rows for the dropped parts of the meters the line shows (`shown`); none when the line has them all.
    static func rows(_ level: ProfileDisplay?, shown: QCHeaderDetail) -> [Row] {
        guard let d = level else { return [] }
        func row(_ id: String) -> Row? {
            let f = d.held(id)
            guard f != nil || d.number(id) != nil else { return nil }
            let share = d.share(id)
            var r = Row(id: id, label: id)
            if f == nil, !shown.pct { r.share = (QCShareLook.pct(share), share) }
            if shown.resets == .none, let when = d.resets(id) { r.resets = "resets \(TimeWords.when(when))" }
            // a label that is gone is a loss: the row says which window it is
            return r.share == nil && r.resets == nil && shown.labels ? nil : r
        }
        return [d.hasFiveHour ? row("5h") : nil, row("wk")].compactMap { $0 }
    }

    var body: some View {
        // a grid, so the labels and numbers of the rows line up
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
            ForEach(rows) { r in
                GridRow {
                    Text(r.label).foregroundColor(qc.muted)
                    if let share = r.share { Text(share.text).fontWeight(.semibold).foregroundColor(qc.shareText(share.of)) }
                    if let when = r.resets { Text(when).foregroundColor(qc.muted) }
                }
                .font(.system(size: 12).monospacedDigit()).lineLimit(1)
            }
        }
        .fixedSize()
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(qc.surface))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(qc.line))
        .shadow(color: .black.opacity(qc.light ? 0.18 : 0.35), radius: 8, y: 3)
    }
}

/// Set while drawing a picture: the header as if the pointer were over it (the meters' card).
private struct QCHoverKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    public var qcHover: Bool {
        get { self[QCHoverKey.self] }
        set { self[QCHoverKey.self] = newValue }
    }
}

/// How much of the header's account line is drawn. Never an ellipsis: the line takes the first step that fits the width it
/// has (ViewThatFits: measured, no fixed thresholds), richest first, so the numbers show whenever there is room for them.
/// With room, the line shows everything: "5h ▬ 41% · resets 23:20   wk ▬ 58% · resets Thu 19:00" (the labels always
/// short: "5h", "wk"; VoiceOver has the words). As the window narrows it drops parts in this order:
///   1. the reset times go;
///   2. the percentages go (bars only; "full" stays);
///   3. the labels go, both.
/// While the pointer is on the meters, a card under them shows only what the line dropped (a window's share, reset or
/// label), nothing it already shows, and no card at all when it dropped nothing.
struct QCHeaderDetail: Equatable {
    enum Resets { case words, none }
    var resets: Resets = .none
    var pct: Bool
    /// The labels ("5h", "wk") are on the line.
    var labels = true

    static let steps: [QCHeaderDetail] = [
        .init(resets: .words, pct: true),
        .init(pct: true),
        .init(pct: false),
        .init(pct: false, labels: false),
    ]
}

/// What the line on screen shows (told by the step that is shown): the hover card adds the rest.
struct QCLineState: Equatable {
    var detail = QCHeaderDetail.steps[0]
}

/// The session and week meters.
struct QCHeaderInfo: View {
    let level: ProfileDisplay?
    let targets: QCStepTargets
    /// The pointer is on the meters. Kept by the header (the candidates replace each other).
    @Binding var meterHover: Bool
    /// What the line on screen shows: told by the step that is shown.
    @Binding var state: QCLineState

    var body: some View {
        let steps = QCHeaderDetail.steps
        // each candidate is measured at its ideal width (its spacer at its least) and, once picked, spreads to the width
        // the header gives it, the meters on the left; the last (the bars alone) fits from well under the least width
        ViewThatFits(in: .horizontal) {
            ForEach(steps.indices, id: \.self) { i in
                QCHeaderLine(level: level, detail: steps[i], targets: targets, meterHover: $meterHover)
                    .onAppear { state = QCLineState(detail: steps[i]) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(QCHeaderLine.spoken(level))
    }
}

struct QCHeaderLine: View {
    let level: ProfileDisplay?
    let detail: QCHeaderDetail
    let targets: QCStepTargets
    @Binding var meterHover: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let d = level {
                HStack(spacing: 12) {
                    if d.hasFiveHour {
                        QCLevelGroup(label: "5h", p: d.number("5h"), full: d.held("5h"), resets: d.resets("5h"), detail: detail)
                    }
                    QCLevelGroup(label: "wk", p: d.number("wk"), full: d.held("wk"), resets: d.resets("wk"), detail: detail)
                }
                .fixedSize()
                // a drag that starts on the meters moves the panel; the card shows what the line dropped, so no tooltip
                .qcDraggable(hover: $meterHover)
                .qcMark("header-meters", targets)
                .onDisappear { meterHover = false }
            }
            Spacer(minLength: 0)
        }
    }

    /// The numbers as words, for VoiceOver (the header's meters, the bar's indicator): both windows with their share and reset. No
    /// profile, no address: those are the profile key's.
    static func spoken(_ level: ProfileDisplay?) -> String {
        guard let d = level else { return "" }
        func line(_ name: String, _ id: String) -> String? {
            let f = d.held(id), p = d.number(id)
            guard f != nil || p != nil else { return nil }
            let when = d.resets(id).map { ", resets \(TimeWords.when($0))" } ?? ""
            return f != nil ? "\(name): full\(when)" : "\(name): \(QCShareLook.pct(p)) used\(when)"
        }
        return [line("Session (5-hour window)", "5h"), line("Week", "wk")].compactMap { $0 }.joined(separator: ". ")
    }
}

/// One window's meter: its label, a thin bar in the level's colour, then the share and when it resets (as far as the
/// detail says). A full limit says "full" whatever the detail. Nothing at all while the window isn't known.
struct QCLevelGroup: View {
    /// "5h" or "wk".
    let label: String
    let p: Double?
    /// What holds the account back, when it is this window.
    let full: HeldBack?
    let resets: Date?
    let detail: QCHeaderDetail
    @Environment(\.qc) private var qc

    var body: some View {
        if full != nil || p != nil {
            HStack(spacing: 5) { parts }
        }
    }

    @ViewBuilder private var parts: some View {
        let share = full != nil ? 100 : p
        let color = qc.share(share)
        let when = (full?.resets ?? resets)
        let size: CGFloat = 11.5
        let bar: CGFloat = 24
        if detail.labels {
            Text(label).font(.system(size: size)).foregroundColor(qc.muted).lineLimit(1)
        }
        ZStack(alignment: .leading) {
            Capsule().fill(qc.text.opacity(0.13))
            Capsule().fill(color).frame(width: bar * CGFloat(min(100, share ?? 0)) / 100)
        }
        .frame(width: bar, height: 4)
        if full != nil || detail.pct {
            Text(full != nil ? "full" : QCShareLook.pct(share))
                .font(.system(size: size, weight: .semibold).monospacedDigit()).foregroundColor(qc.shareText(share)).lineLimit(1)
        }
        if let when, detail.resets != .none {
            Text("· resets \(TimeWords.when(when))")
                .font(.system(size: size)).foregroundColor(qc.muted).lineLimit(1)
        }
    }
}
