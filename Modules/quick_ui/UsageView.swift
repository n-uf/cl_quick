// The UI module (Modules/quick_ui): the account's limits in the bar's row, and the card over them while the pointer is there. What holds (the
// numbers, what is full, the week-only rule) comes in as ProfileCore's ProfileDisplay; the little window the card is shown in is the app's.

import AppKit
import ProfileCore
import SwiftUI

/// The small window over the panel that a part of the row shows a card in (the app's QCFloat).
public struct QCHoverCard {
    let show: (AnyView, CGRect) -> Void
    let hide: () -> Void
    /// `show`: a view, above this frame of the panel, its right edge on the frame's.
    public init(show: @escaping (AnyView, CGRect) -> Void, hide: @escaping () -> Void) { self.show = show; self.hide = hide }
}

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
    /// What VoiceOver reads, at the time asked.
    let spoken: () -> String
    var says = Says.all
    let card: QCHoverCard
    let marks: QCMarks
    @State private var frame: CGRect = .zero
    @State private var hovering = false
    @Environment(\.qcRendering) private var rendering

    public init(display: @escaping () -> ProfileDisplay, spoken: @escaping () -> String, says: Says = .all, card: QCHoverCard, marks: QCMarks) {
        self.display = display; self.spoken = spoken; self.says = says; self.card = card; self.marks = marks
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
        .qcMarked("usage", marks)
        .onHover { inside in
            hovering = inside
            if inside { showCard(display()) } else { card.hide() }
        }
        // new numbers while the card is up: the card says them
        .onChange(of: d) { now in if hovering { showCard(now) } }
        .onDisappear { if hovering { hovering = false; card.hide() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken())
    }

    private func showCard(_ d: ProfileDisplay) { card.show(AnyView(QCUsageCard(display: d, rowShowsShare: says == .all)), frame) }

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
        ZStack(alignment: .leading) {
            Capsule().fill(QCColor.text.opacity(p == nil ? 0 : 0.13))
            Capsule().fill(QCShareLook.color(p)).frame(width: Self.bar * CGFloat(min(100, p ?? 0)) / 100)
            Capsule().strokeBorder(QCColor.text.opacity(p == nil ? 0.16 : 0), lineWidth: 0.75)
        }
        .frame(width: Self.bar, height: Self.track)
        .qcMarked("usage-\(id)", marks)
    }

    /// A fixed-width slot: the words in the level's colour, centred on its cell (they stand out of it above and below,
    /// beside the tracks), or nothing.
    @ViewBuilder private func slot(_ words: String?, width: CGFloat, align: Alignment, colour p: Double?, mark: String) -> some View {
        Group {
            if let words {
                Text(words).font(Font(Self.font)).lineLimit(1).fixedSize().foregroundColor(QCShareLook.color(p)).qcMarked(mark, marks)
            } else {
                Color.clear
            }
        }
        .frame(width: width, alignment: align)
    }
}

/// Both windows under the pointer, in the header's words: each with its bar, share and reset; the share the row
/// already shows is left out (with no share on the row, both shares are given).
public struct QCUsageCard: View {
    let display: ProfileDisplay
    var rowShowsShare = true
    /// The window whose share the row already shows, left out of the card: none when the row has the bars alone.
    public static func leftOut(_ d: ProfileDisplay, rowShowsShare: Bool) -> String? { rowShowsShare ? d.binding?.id : nil }
    public var body: some View {
        let d = display
        let b = Self.leftOut(d, rowShowsShare: rowShowsShare)
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
            if d.hasFiveHour {
                line("5h", d.share("5h"), d.resets("5h"), shown: b == "5h")
            }
            line("wk", d.share("wk"), d.resets("wk"), shown: b == "wk")
        }
        .font(.system(size: 12)).foregroundColor(QCColor.muted)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(QCColor.hex(0x2B2B29)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(QCColor.line))
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private func line(_ id: String, _ p: Double?, _ resets: Date?, shown: Bool) -> some View {
        GridRow {
            Text(id)
            ZStack(alignment: .leading) {
                Capsule().fill(QCColor.text.opacity(0.13))
                Capsule().fill(QCShareLook.color(p)).frame(width: 40 * CGFloat(min(100, p ?? 0)) / 100)
            }
            .frame(width: 40, height: 4)
            Text(shown || p == nil ? "" : QCShareLook.pct(p)).fontWeight(.semibold).monospacedDigit().foregroundColor(QCShareLook.color(p))
            Text(p == nil ? "no numbers yet" : resets.map { "resets \(TimeWords.when($0))" } ?? "")
        }
    }
}
