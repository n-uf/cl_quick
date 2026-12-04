// The UI module (Modules/quick_ui): "Waiting on you", what an opened question row shows in place of the text box: each question with its
// choices (round marks for one answer, square for several), the session's own numbers 1 to 4 while the keys work, "Or type your own
// answer…" always, an answered question folded to one line with a tick, and the line under the choices that says exactly what goes and
// that it is final. Send itself is the opened row's last key (WaitingRow.swift). A form that can't be answered here (a Claude app session,
// a wait that ran out) is the same list with no marks and no field. Nothing is sent by picking. Values and closures only.
// Sketch: docs/design/next-features-sketch.html, 2A to 2E.

import AppKit
import SwiftUI

/// What the form tells the list.
struct WaitingFormActions {
    var pick: (Int, Int) -> Void = { _, _ in }
    var typed: (Int, String) -> Void = { _, _ in }
    var focus: (Int, Bool) -> Void = { _, _ in }
    var open: (Int) -> Void = { _ in }
    var send: () -> Void = {}
    var leave: () -> Void = {}
    var tab: () -> Void = {}
}

/// A round (one answer) or square (several) mark, filled when chosen.
struct WaitingMark: View {
    let square: Bool
    let on: Bool
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: square ? 3 : 6.5, style: .continuous)
        ZStack {
            shape.strokeBorder(Color.white.opacity(on ? 0 : 0.35), lineWidth: 1.2)
            if on {
                shape.fill(QCColor.accent)
                if square { Image(systemName: "checkmark").font(.system(size: 7.5, weight: .bold)).foregroundColor(QCColor.text) }
                else { Circle().fill(QCColor.text).frame(width: 5, height: 5) }
            }
        }
        .frame(width: 13, height: 13)
        .accessibilityHidden(true)
    }
}

struct WaitingFormView: View {
    let row: WaitingRowValue
    let questions: [WaitingQuestionValue]
    let form: WaitingForm
    /// The choices and the field are live (Send can answer this row).
    let live: Bool
    /// The row is being answered: the choices stay drawn, nothing can change.
    let frozen: Bool
    let hints: WaitingKeyHints
    /// Each question's answer in words (nil: none yet).
    let answers: [String?]
    let actions: WaitingFormActions
    @Environment(\.qcRendering) private var rendering

    private var showMarks: Bool { live || frozen }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(questions.enumerated()), id: \.offset) { i, q in
                if questions.count > 1 && i != min(form.current, questions.count - 1) { folded(i, q) } else { opened(i, q) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: one line, for a question that is not the open one

    private func folded(_ i: Int, _ q: WaitingQuestionValue) -> some View {
        let words = answers.indices.contains(i) ? answers[i] : nil
        return Button { actions.open(i) } label: {
            HStack(spacing: 7) {
                if words != nil { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundColor(WaitingStyle.green).frame(width: 13) }
                else { Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 1.2).frame(width: 9, height: 9).frame(width: 13) }
                if !q.header.isEmpty { tag(q.header) }
                Group {
                    if let words { Text("Answered: ").foregroundColor(QCColor.muted) + Text(words).fontWeight(.semibold).foregroundColor(QCColor.soft) }
                    else { Text(q.text).foregroundColor(QCColor.soft) + Text("  not answered yet").foregroundColor(QCColor.muted) }
                }
                .font(.system(size: 12.5)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 3).padding(.horizontal, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(WaitingStyle.tint))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!live)
        .accessibilityLabel(words.map { "\(q.text), answered: \($0)" } ?? "\(q.text), not answered yet")
        .accessibilityHint(live ? "Opens this question" : "")
    }

    // MARK: the open question

    private func opened(_ i: Int, _ q: WaitingQuestionValue) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if !q.header.isEmpty { tag(q.header) }
                Text(q.text).font(.system(size: 12.5)).foregroundColor(QCColor.text)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if !q.options.isEmpty { Text(q.multiple ? "pick several" : "pick one").font(.system(size: 11)).foregroundColor(QCColor.muted).fixedSize() }
            }
            .padding(.bottom, 2)
            if q.options.isEmpty && live {
                Text("Claude asks no options: type an answer").font(.system(size: 11)).foregroundColor(QCColor.muted)
            }
            ForEach(Array(q.options.enumerated()), id: \.offset) { o, option in choice(i, q, o, option) }
            if live || (frozen && form.typedOn.contains(i)) { typedField(i, q) }
        }
        .padding(.horizontal, 7).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(QCColor.code))
        .accessibilityElement(children: .contain)
    }

    private func choice(_ i: Int, _ q: WaitingQuestionValue, _ o: Int, _ option: WaitingQuestionValue.Option) -> some View {
        let on = (form.chosen[i] ?? []).contains(o) && !form.typedOn.contains(i)
        let words = Text(option.label).fontWeight(.semibold).foregroundColor(QCColor.text)
            + (option.detail.isEmpty ? Text("") : Text(" · " + option.detail).foregroundColor(QCColor.muted))
        let content = HStack(alignment: .firstTextBaseline, spacing: 8) {
            if showMarks { WaitingMark(square: q.multiple, on: on).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 } }
            if showMarks {
                Text(o < hints.pick ? "\(o + 1)" : "").font(.system(size: 11, design: .monospaced)).foregroundColor(QCColor.muted).frame(width: 9, alignment: .trailing)
            }
            words.font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 3).padding(.horizontal, 5)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? Color.white.opacity(0.09) : .clear))
        .contentShape(Rectangle())
        return Group {
            if live {
                Button { actions.pick(i, o) } label: { content }.buttonStyle(.plain).qcControl()
                    .accessibilityAddTraits(on ? .isSelected : [])
            } else { content }
        }
        .accessibilityLabel(option.label + (option.detail.isEmpty ? "" : ", " + option.detail))
        .accessibilityValue(showMarks ? (on ? "Chosen" : "Not chosen") : "")
        .accessibilityHint(live ? (q.multiple ? "Ticks or unticks it. Nothing is sent until you press Send." : "Chooses it. Nothing is sent until you press Send.") : "")
    }

    private func typedField(_ i: Int, _ q: WaitingQuestionValue) -> some View {
        let text = form.typed[i] ?? ""
        let placeholder = q.options.isEmpty ? "Type your answer…" : "Or type your own answer…"
        let active = form.typedOn.contains(i)
        return Group {
            if rendering || !live {
                Text(text.isEmpty ? placeholder : text).font(.system(size: 12.5))
                    .foregroundColor(text.isEmpty ? QCColor.muted : QCColor.text)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            } else {
                ZStack(alignment: .topLeading) {
                    if text.isEmpty { Text(placeholder).font(.system(size: 12.5)).foregroundColor(QCColor.muted).padding(.top, 3).allowsHitTesting(false) }
                    WaitingAnswerField(text: text, wantsFocus: form.focus == i, focusTick: form.focusTick,
                                       onChange: { actions.typed(i, $0) }, onFocus: { actions.focus(i, $0) },
                                       onSend: actions.send, onLeave: actions.leave, onTab: actions.tab)
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .frame(minHeight: 28, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(active ? QCColor.accent.opacity(0.75) : Color.white.opacity(form.focus == i ? 0.35 : 0.12), lineWidth: 1))
        .padding(.top, 3)
        .accessibilityLabel(placeholder)
        .accessibilityHint("Return makes a new line. Command Return sends. Escape goes back to the list.")
    }

    private func tag(_ s: String) -> some View {
        Text(s).font(.system(size: 11)).foregroundColor(QCColor.soft).lineLimit(1).fixedSize()
            .padding(.horizontal, 6).frame(height: 17)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.08)))
    }
}
