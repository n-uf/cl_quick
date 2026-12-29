// The UI module (Modules/quick_ui): "Waiting on you", the strip's filter chips. The words of the strip ("2 need your OK · 4 finished")
// are chips, one per kind of wait that is there ("Needs your OK 2", "Question 1", "Finished 4", "Failed 1"); a chip is a toggle on the
// list under it (WaitingListState.toggleChip). By default only what needs the person shows; when nothing does, the list shows the
// finished, paused and failed rows and their chips are lit (a chip says what is on screen). Values and closures only.

import SwiftUI

/// The chips in the strip's line. A chip that is on is lit like the list's Open key; one that is off is an outline. When the line is too
/// narrow for the words, the short ones take their place (OK, Ask, Done, Failed).
struct WaitingChipsView: View {
    let chips: [WaitingChip]
    let isOn: (WaitingGroup) -> Bool
    let onTap: (WaitingGroup) -> Void
    @Environment(\.qc) private var qc

    var body: some View {
        ViewThatFits(in: .horizontal) { row(short: false); row(short: true) }
    }

    private func row(short: Bool) -> some View {
        HStack(spacing: 5) { ForEach(chips) { chip(for: $0, short: short) } }
    }

    private func chip(for c: WaitingChip, short: Bool) -> some View {
        let on = isOn(c.group)
        return Button { onTap(c.group) } label: {
            HStack(spacing: 4) {
                Text(short ? c.group.shortLabel : c.group.label).font(.system(size: 11.5, weight: on ? .semibold : .regular))
                Text("\(c.count)").font(.system(size: 11.5)).monospacedDigit()
            }
            .foregroundColor(on ? qc.text : qc.muted)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 7).frame(height: 20)
            .background(Capsule().fill(on ? qc.shine(0.12) : Color.clear))
            .overlay(Capsule().strokeBorder(qc.shine(on ? 0 : 0.22), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .qcControl()
        .accessibilityLabel("\(c.group.label), \(c.count)")
        .accessibilityValue(on ? "Shown" : "Hidden")
        .accessibilityHint(on ? "Hides these in the list" : "Shows these in the list")
    }
}
