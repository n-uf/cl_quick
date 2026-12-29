// The UI module (Modules/quick_ui): the account's limits in the bar's row, and the card over them while the pointer is there. What holds (the
// numbers, what is full, the week-only rule) comes in as ProfileCore's ProfileDisplay; the card is shown in a little window of its own (QCFloat).

import AppKit
import ProfileCore
import SwiftUI
import cl_ui

/// The account's limits in the bar's row, small: two thin bars, the 5-hour window over the week, each in its level's
/// colour, and on the row of the higher one its label before the bars and its share after them, both in that level's
/// colour ("5h ▬ 78%", "wk ▬ 85%", "5h ▬ full"). The label and share each keep one width, so a change never shifts
/// anything. A row short of room drops the share first (`says` .label: "5h ▬"), a narrow one keeps the bars alone
/// (.bars). The pointer on it shows both windows with their resets above it (`card`, a window of its own), only what
/// the row doesn't say. (The chat's header has both with their reset times.)
public struct QCUsageView: View {
    /// What it says beside its bars: the label and share, the label alone, or nothing.
    public enum Says { case all, label, bars }
    /// The numbers as they show at the time asked.
    let display: () -> ProfileDisplay
    var says = Says.all
    let card: QCFloat
    let targets: QCStepTargets
    @State private var frame: CGRect = .zero
    @State private var hovering = false
    @Environment(\.qcRendering) private var rendering
    @Environment(\.face) private var face

    public init(display: @escaping () -> ProfileDisplay, says: Says = .all, card: QCFloat, targets: QCStepTargets) {
        self.display = display; self.says = says; self.card = card; self.targets = targets
    }

    static let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
    private static func widest(_ words: [String]) -> CGFloat {
        ceil(words.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0) + 1
    }
    /// As wide whatever they say: the label ("5h", "wk") and the share ("9%", "100%", "full").
    static let labelWidth = widest(["5h", "wk"]), shareWidth = widest(["100%", "full"])
    /// The tracks: 24 × 3 pt, the 5-hour window's 3 pt above the week's, the pair centred on the row.
    static let bar: CGFloat = 24, track: CGFloat = 3, trackGap: CGFloat = 3, gap: CGFloat = 3
    public static func width(_ says: Says) -> CGFloat {
        switch says {
        case .all: return labelWidth + gap + bar + gap + shareWidth
        case .label: return labelWidth + gap + bar
        case .bars: return bar
        }
    }

    public var body: some View {
        let d = display()
        let b = d.binding
        let full = d.heldBack
        // three columns (label, tracks, share), each two cells as tall as a track: a word sits exactly level with the
        // track it describes, and the tracks stay one tight pair whatever is known
        HStack(spacing: Self.gap) {
            if says != .bars {
                column(d) { id in
                    slot(b?.id == id ? id : nil, width: Self.labelWidth, align: .trailing, colour: b?.p, mark: "usage-label")
                }
            }
            column(d) { id in track(id, d.share(id)) }
            if says == .all {
                column(d) { id in
                    slot(b.flatMap { $0.id == id ? ($0.p.rounded() >= 100 && full != nil ? "full" : QCShareLook.pct($0.p)) : nil },
                         width: Self.shareWidth, align: .leading, colour: b?.p, mark: "usage-share")
                }
            }
        }
        .frame(width: Self.width(says), height: QCSpace.row)
        .contentShape(Rectangle())
        .qcControl()
        .background(rendering ? nil : GeometryReader { g in
            Color.clear
                .onAppear { frame = g.frame(in: .global) }
                .onChange(of: g.frame(in: .global)) { frame = $0 }
        })
        .qcMark("usage", targets)
        .onHover { inside in
            hovering = inside
            if inside { showCard(display()) } else { card.hide() }
        }
        // new numbers while the card is up: the card says them
        .onChange(of: d) { now in if hovering { showCard(now) } }
        .onDisappear { if hovering { hovering = false; card.hide() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(QCHeaderLine.spoken(d))
    }

    private func showCard(_ d: ProfileDisplay) {
        let over = QCUsageCard(display: d, rowShowsShare: says == .all).qcFace(face.face)
        card.show(over, above: frame, align: .trailing)          // (in a window of its own: told the face; Increase contrast it reads live)
    }

    /// A column's two cells, the 5-hour window's over the week's, each a track tall; the week's alone, centred, for an
    /// account with no 5-hour window (ProfileDisplay.hasFiveHour, the week-only rule).
    private func column<V: View>(_ d: ProfileDisplay, @ViewBuilder _ cell: @escaping (String) -> V) -> some View {
        VStack(spacing: Self.trackGap) {
            if d.hasFiveHour { cell("5h").frame(height: Self.track) }
            cell("wk").frame(height: Self.track)
        }
    }

    /// A window's track: its share in its level's colour on a faint fill, or, with no number yet, a faint outline in
    /// the same place.
    /// (One view whatever is known, only its colours change: the track never goes and comes back.)
    private func track(_ id: String, _ p: Double?) -> some View {
        let qc = QCPalette.of(face)
        return ZStack(alignment: .leading) {
            Capsule().fill(qc.text.opacity(p == nil ? 0 : 0.13))
            Capsule().fill(qc.share(p)).frame(width: Self.bar * CGFloat(min(100, p ?? 0)) / 100)
            Capsule().strokeBorder(qc.text.opacity(p == nil ? 0.16 : 0), lineWidth: 0.75)
        }
        .frame(width: Self.bar, height: Self.track)
        .qcMark("usage-\(id)", targets)
    }

    /// A fixed-width slot: the words in the level's colour, centred on its cell (they stand out of it above and below,
    /// beside the tracks), or nothing.
    @ViewBuilder private func slot(_ words: String?, width: CGFloat, align: Alignment, colour p: Double?, mark: String) -> some View {
        Group {
            if let words {
                Text(words).font(Font(Self.font)).lineLimit(1).fixedSize().foregroundColor(QCPalette.of(face).shareText(p)).qcMark(mark, targets)
            } else {
                Color.clear
            }
        }
        .frame(width: width, alignment: align)
    }
}

/// Both windows under the pointer, in the header's words: each with its bar, share and reset; the share the row
/// already shows is left out (with no share on the row, both shares are given).
struct QCUsageCard: View {
    let display: ProfileDisplay
    var rowShowsShare = true
    /// The window whose share the row already shows, left out of the card: none when the row has the bars alone.
    static func leftOut(_ d: ProfileDisplay, rowShowsShare: Bool) -> String? { rowShowsShare ? d.binding?.id : nil }
    @Environment(\.qc) private var qc
    var body: some View {
        let d = display
        let b = Self.leftOut(d, rowShowsShare: rowShowsShare)
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
            if d.hasFiveHour {
                line("5h", d.share("5h"), d.resets("5h"), shown: b == "5h")
            }
            line("wk", d.share("wk"), d.resets("wk"), shown: b == "wk")
        }
        .font(.system(size: 12)).foregroundColor(qc.muted)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(qc.raised))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(qc.line))
        .environment(\.colorScheme, qc.light ? .light : .dark)
    }

    @ViewBuilder private func line(_ id: String, _ p: Double?, _ resets: Date?, shown: Bool) -> some View {
        GridRow {
            Text(id)
            ZStack(alignment: .leading) {
                Capsule().fill(qc.text.opacity(0.13))
                Capsule().fill(qc.share(p)).frame(width: 40 * CGFloat(min(100, p ?? 0)) / 100)
            }
            .frame(width: 40, height: 4)
            Text(shown || p == nil ? "" : QCShareLook.pct(p)).fontWeight(.semibold).monospacedDigit().foregroundColor(qc.shareText(p))
            Text(p == nil ? "no numbers yet" : resets.map { "resets \(TimeWords.when($0))" } ?? "")
        }
    }
}
