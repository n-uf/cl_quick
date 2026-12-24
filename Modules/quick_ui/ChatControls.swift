// The UI module (Modules/quick_ui): the row under the field: the profile picker, the model and thinking controls, the usage indicator, and
// the camera, mic and Send keys. What each shows is a value (QCControlsValue); what each does is asked of the app (QCChatAct).

import AppKit
import ProfileCore
import SwiftUI

/// The row under the field: the profile picker, the model and thinking controls, in the bar the profile's week, then the
/// send (or stop) key.
struct QCControls: View {
    let value: QCControlsValue
    var inBar: Bool
    let parts: QCChatParts

    /// The row on one line, whatever the width (ViewThatFits, richest first). The profile's name stays from the bar's
    /// first width (440) up: short of room there, the usage indicator gives up its share first ("5h ▬"). Narrower, the
    /// profile key keeps just its dot, then the model and thinking labels shorten to a letter ("O", "H"), then the usage
    /// indicator keeps its bars alone. The model and thinking bars and the usage indicator are always there (the last
    /// row fits from well under the panel's least width), and every part is as wide for every value it can show, so
    /// which row is drawn depends on the width alone: picking a model or a level, or the limits changing, never moves
    /// anything. (The window has no usage indicator: its header has the limits.)
    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(usage: .all, profileWords: true, letters: false)
            row(usage: .label, profileWords: true, letters: false)
            row(usage: .all, profileWords: false, letters: false)
            row(usage: .all, profileWords: false, letters: true)
            row(usage: .bars, profileWords: false, letters: true)
        }
    }

    private func row(usage: QCUsageView.Says, profileWords: Bool, letters: Bool) -> some View {
        let act = parts.act, targets = parts.targets
        return HStack(spacing: 2) {
            if let p = value.profile {
                // the dot takes the colour of the limit closest to full, as the usage indicator and the header do
                QCChip(title: profileWords ? p.name : "", dot: QCShareLook.color(p.share),
                       waiting: p.waiting, help: "Profile: \(p.name). For this chat; a new chat starts on the default.") { act(.pickProfile) }
                    .qcMark("profile", targets)
            }
            // the model and thinking bars, always shown, in one outline, and at its end the keys button (tight: each
            // control's label has its own small padding)
            HStack(spacing: 3) {
                steps(.model, letters)
                Rectangle().fill(QCColor.line).frame(width: 1, height: 18)
                steps(.thinking, letters)
                QCKeysButton(keys: parts.keys, targets: targets).padding(.leading, -2)
            }
            .padding(.leading, 2).padding(.trailing, 1)
            .background(RoundedRectangle(cornerRadius: QCSpace.keyCorner + 2, style: .continuous).fill(QCColor.hex(0x2B2B29)))
            .overlay(RoundedRectangle(cornerRadius: QCSpace.keyCorner + 2, style: .continuous).strokeBorder(QCColor.line))
            .padding(.leading, 2)
            Spacer(minLength: 0)
            // the usage indicator, the camera, the mic and Send sit 2 pt apart (the row's spacing): their 28 pt keys have air
            // of their own around the glyph, and the camera key's width is what the profile's name has to keep room for at 440
            if inBar {
                if let numbers = value.usage {
                    QCUsageView(display: numbers, says: usage, card: parts.card, targets: targets)
                } else {
                    Color.clear.frame(width: QCUsageView.width(usage), height: 4)
                }
            }
            QCIconButton(symbol: "camera", help: "Screenshot", enabled: value.canShoot) { act(.screenshot) }
                .qcPointingHand()
            QCMicButton(state: value.mic, engine: value.micEngine, language: value.micLanguage, holdToTalk: value.holdToTalk) { act(.dictate) }
                .qcMark("mic", targets)
            // Send is always there to press (a message is queued while an answer runs or a limit holds the account); while an
            // answer runs and nothing is typed, Stop is alone, and once something is typed Send sits beside it, Stop
            // staying where it was
            if !value.busy || !value.empty {
                // (while ⌘D is held to talk the key says Release to send: QCSendKey)
                Button { act(.send) } label: { QCSendKey(empty: value.empty, releasing: value.holding) }
                .buttonStyle(.plain).disabled(value.empty).help("Send (Return)")
                .qcMark("send", targets)
            }
            if value.busy {
                Button { act(.stop) } label: {
                    Image(systemName: "stop.fill").font(.system(size: 10, weight: .bold))
                        .frame(width: QCSpace.row, height: QCSpace.row).foregroundColor(QCColor.bubble)
                        .background(Circle().fill(QCColor.text))
                        .qcControl()
                }
                .buttonStyle(.plain).help("Stop")
            }
        }
        // the first control's text sits on the box's padding, its hover fill reaching past it
        .padding(.leading, -QCSpace.keyPadding)
    }

    /// The model: a bar per family the account has, Haiku → Sonnet → Opus → Fable; a click on one picks it. The label is the family
    /// ("Opus"), or its letter ("O") in a narrow row; VoiceOver has the version ("Opus 5.5"). Thinking: Off (a dash), then a bar per level
    /// Low … Max; the levels the model doesn't take stay in their place, faint and inert, so changing the model never changes the
    /// control's width.
    private func steps(_ which: QCStepper, _ letters: Bool) -> some View {
        let model = which == .model
        let v = model ? value.model : value.thinking
        let act = parts.act
        return QCStepControl(what: model ? "Model" : "Thinking", key: model ? "m" : "t", keys: model ? QCStepKeys.model : QCStepKeys.thinking,
                             steps: v.steps, letters: letters, index: v.index, offSlot: !model, tint: v.tint, targets: parts.targets,
                             pick: { act(.pick(which, $0)) }, step: { act(.step(which, by: $0)) }, cycle: { act(.cycle(which, by: $0)) })
    }
}

/// A step control (the model, thinking): a short label and a bar per step, rising. The bars up to and including the one
/// in use are filled bright (the text colour, or ember when the step in use costs more); the bars above it are a faint
/// fill, never tinted, so only what is in use looks lit (nothing else marks the step in use). Each bar is a target of its
/// own (5 pt drawn in an 8 × 28 pt column; the columns touch, a control: a press there never moves the window): a click
/// picks that step. Thinking's Off is a dash before the bars. The pointer on a bar lights it and the label shows its
/// short name; nothing pops up (the keys are under the row's keys button, VoiceOver has the full names); the scroll
/// wheel and the fn arrows step it. A click on the label's right half picks the next value it takes, on its left half
/// the one before, going round past either end; the pointer on a half lights it. The control is as wide for every
/// step: its label is sized for the longest short name, so nothing in it or the row moves when the value changes. While the step in use costs more
/// (Fable, Extra, Max) the control is warm (warmer when both controls are).
struct QCStepControl: View {
    typealias Step = QCControlsValue.Step

    let what: String
    /// "m" or "t": its name in QCStepTargets and in a picture's hover (`--render-quick-chat hover-m2`).
    let key: String
    /// The keys that step it, for VoiceOver.
    let keys: String
    let steps: [Step]
    /// A narrow row: the label is the step's letter.
    let letters: Bool
    /// The step in use (nil: none of them).
    let index: Int?
    /// The first step is Off, drawn as a dash rather than a bar.
    let offSlot: Bool
    /// 0 plain, 1 warm, 2 warmer.
    let tint: Int
    let targets: QCStepTargets
    let pick: (Int) -> Void
    /// A step up (1) or down (-1), for the scroll wheel.
    let step: (Int) -> Bool
    /// The next (1) or previous (-1) value it takes, going round, for a click on the label's right or left half.
    let cycle: (Int) -> Bool
    @State private var hover: Int?
    /// The pointer on the label's left (-1) or right (1) half.
    @State private var half: Int?
    /// This drawn control, in QCStepTargets.
    @State private var token = UUID()
    @Environment(\.qcStepHover) private var pictureHover
    @Environment(\.qcRendering) private var rendering

    /// A bar's target (the columns touch, so the targets tile) and the bar drawn in it.
    static let column: CGFloat = 8
    static let bar: CGFloat = 5
    static let labelFont = NSFont.systemFont(ofSize: 13, weight: .medium)

    private func label(_ s: Step) -> String { letters ? s.letter : s.label }

    private var hovered: Int? {
        if let p = pictureHover, p.hasPrefix(key) { return Int(p.dropFirst()) }
        return hover
    }
    /// The label's half under the pointer (a picture's "mprev", "tnext").
    private var hoveredHalf: Int? {
        if let p = pictureHover, p.hasPrefix(key) { let r = p.dropFirst(key.count); return r == "prev" ? -1 : r == "next" ? 1 : nil }
        return half
    }
    /// Where a click on a half goes: the value it takes `side` steps round from the one in use (as `cycle` does).
    private func cycled(_ side: Int) -> Int? {
        QCSteps.cycle(steps.indices.filter { steps[$0].takes }, from: index, by: side)
    }
    /// A half of the label: a click steps round (left back, right forward); the pointer lights the half. Its frame goes
    /// to QCStepTargets (Checks/bars.sh presses it).
    private func halfTarget(_ side: Int) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture { _ = cycle(side) }
            .onHover { inside in
                // only a half a click changes something on lights up (a model with one level: neither)
                if inside, cycled(side).map({ $0 != index }) == true { half = side } else if half == side { half = nil }
            }
            .modifier(QCHandIf(on: cycled(side).map { $0 != index } ?? false))
            .background(rendering ? nil : GeometryReader { g in
                Color.clear
                    .onAppear { targets.half(key, side, g.frame(in: .global), token: token, appear: true) { _ = cycle(side) } }
                    .onChange(of: g.frame(in: .global)) { f in targets.half(key, side, f, token: token) { _ = cycle(side) } }
            })
    }
    /// As wide as the longest label it can show.
    private var labelWidth: CGFloat {
        ceil(steps.map { (label($0) as NSString).size(withAttributes: [.font: Self.labelFont]).width }.max() ?? 0) + 1
    }

    var body: some View {
        let inUse = index.flatMap { steps.indices.contains($0) ? steps[$0] : nil }
        // what is in use: bright, or ember when it costs more; only the bars up to it take this colour
        let lit = inUse?.costly == true ? QCColor.ember : QCColor.text
        let fg = tint == 2 ? QCColor.hex(0xFFDCCB) : tint == 1 ? QCColor.hex(0xF1C3AE) : QCColor.soft
        HStack(spacing: 0) {
            let h = hovered.flatMap { steps.indices.contains($0) ? steps[$0] : nil }
            Text((h ?? inUse).map(label) ?? "")
                .font(.system(size: 13, weight: .medium)).lineLimit(1)
                .foregroundColor(h == nil ? fg : !h!.takes ? QCColor.muted : QCColor.text)
                .frame(width: labelWidth, alignment: .leading)
                .padding(.leading, 6).padding(.trailing, 2)
                .frame(height: QCSpace.row)
                // the pointer on a half lights that half; the label itself never changes for it
                .background(HStack(spacing: 0) {
                    ForEach([-1, 1], id: \.self) { side in
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(hoveredHalf == side ? QCColor.hover : .clear)
                            .padding(.vertical, 2)
                    }
                })
                .overlay(HStack(spacing: 0) { halfTarget(-1); halfTarget(1) })
            ForEach(steps.indices, id: \.self) { j in column(j, lit: lit) }
        }
        .frame(height: QCSpace.row)
        .background(RoundedRectangle(cornerRadius: QCSpace.keyCorner, style: .continuous).fill(fill))
        .overlay(RoundedRectangle(cornerRadius: QCSpace.keyCorner, style: .continuous).strokeBorder(tint == 2 ? QCColor.ember.opacity(0.4) : .clear))
        .qcControl()      // the label too: a press anywhere on the control never moves the window
        .background(rendering ? nil : GeometryReader { g in
            Color.clear
                .onAppear { targets.control(key, g.frame(in: .global), bars: steps.count, token: token, appear: true, step: step) }
                .onChange(of: g.frame(in: .global)) { targets.control(key, $0, bars: steps.count, token: token, step: step) }
                .onChange(of: steps.count) { targets.control(key, g.frame(in: .global), bars: $0, token: token, step: step) }
                .onDisappear { targets.drop(key, token: token) }
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(what)
        .accessibilityValue(inUse.map { $0.title + ($0.costly ? ", uses limits faster" : "") } ?? "")
        .accessibilityHint("Steps with \(keys)")
        .accessibilityAdjustableAction { d in _ = step(d == .increment ? 1 : -1) }
    }

    /// One step's target: an 8 × 28 column with its bar (or Off's dash) standing on the line that centres the tallest bar (15 pt)
    /// in the column.
    @ViewBuilder private func column(_ j: Int, lit litColour: Color) -> some View {
        let s = steps[j]
        let isOff = offSlot && j == 0
        let bars = steps.count - (offSlot ? 1 : 0)
        let nth = j - (offSlot ? 1 : 0)
        let height: CGFloat = isOff ? 2 : bars <= 1 ? 15 : 6 + 9 * CGFloat(nth) / CGFloat(bars - 1)
        // filled: Off when it is in use; a bar when it is at or below the one in use (and the one in use isn't Off)
        let on = index.map { isOff ? $0 == 0 : (j <= $0 && !(offSlot && $0 == 0)) } ?? false
        let pointed = hovered == j && s.takes
        let color: Color = !s.takes ? QCColor.text.opacity(0.06)
            : on ? litColour
            : QCColor.text.opacity(pointed ? 0.45 : 0.16)
        ZStack(alignment: .bottom) {
            if pointed { RoundedRectangle(cornerRadius: 3, style: .continuous).fill(QCColor.hover).frame(width: Self.column, height: 24).padding(.bottom, 2) }
            RoundedRectangle(cornerRadius: 1).fill(color)
                .frame(width: isOff ? 6 : Self.bar, height: height)
                .padding(.bottom, (QCSpace.row - 15) / 2)
        }
        .frame(width: Self.column, height: QCSpace.row, alignment: .bottom)
        .qcControl()
        .onTapGesture { if s.takes { pick(j) } }
        .onHover { inside in
            if inside { hover = j } else if hover == j { hover = nil }
        }
        .modifier(QCHandIf(on: s.takes))      // a level the model doesn't take does nothing: no pointing hand
        .background(rendering ? nil : GeometryReader { g in
            Color.clear
                .onAppear { targets.bar(key, j, g.frame(in: .global), token: token, appear: true) { if s.takes { pick(j) } } }
                .onChange(of: g.frame(in: .global)) { f in targets.bar(key, j, f, token: token) { if s.takes { pick(j) } } }
        })
    }

    private var fill: Color {
        let warm = tint == 2 ? 0.27 : tint == 1 ? 0.13 : 0
        return warm > 0 ? QCColor.accent.opacity(warm) : .clear
    }
}

public enum QCSteps {
    /// The entry `by` steps from `now`, going round: past the end it starts again from the first, before the start from
    /// the last (a click on a control's label). A `now` that isn't in the list: a step up is the first entry, a step
    /// down the last. Nil only for an empty list.
    public static func cycle<T: Equatable>(_ list: [T], from now: T?, by: Int) -> T? {
        guard !list.isEmpty else { return nil }
        guard let i = now.flatMap({ list.firstIndex(of: $0) }) else { return by > 0 ? list.first : list.last }
        let n = list.count
        return list[((i + by) % n + n) % n]
    }
}

/// The keys each step control names in its VoiceOver hint (the panel's chatKey: fn← fn→ the model, fn↓ fn↑ thinking).
enum QCStepKeys {
    static let model = "fn← fn→"
    static let thinking = "fn↓ fn↑"
}

/// The pointing hand only where a click does something.
private struct QCHandIf: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.qcPointingHand() } else { content }
    }
}

/// Set while drawing a picture: a step control as if the pointer were on one of its bars ("m2": the model's third,
/// "t0": thinking's Off).
private struct QCStepHoverKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    public var qcStepHover: String? {
        get { self[QCStepHoverKey.self] }
        set { self[QCStepHoverKey.self] = newValue }
    }
}

/// The profile picker's key: a dot, then its title and a chevron (a narrow row: the dot alone); it opens a menu.
struct QCChip: View {
    let title: String
    /// A small dot before the title (the profile's level colour).
    var dot: Color? = nil
    /// A sign-in is waited for and its note is hidden: the lamp is the waiting one (the note's pulsing dot) instead.
    var waiting = false
    var help = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if waiting { QCPulse(size: 7) }
                else if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
                // with no title (a narrow row) the dot alone, without its chevron, so the step controls keep their labels
                if !title.isEmpty {
                    Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).opacity(0.7)
                }
            }
            .foregroundColor(hover ? QCColor.text : QCColor.soft)
            .padding(.horizontal, QCSpace.keyPadding).frame(height: QCSpace.row)
            .background(RoundedRectangle(cornerRadius: QCSpace.keyCorner, style: .continuous).fill(hover ? QCColor.hover : .clear))
            .qcControl()     // its gaps and padding too, never a move
        }
        .buttonStyle(.plain).help(help).onHover { hover = $0 }
        // the pulsing lamp is no words to VoiceOver: it says what it means
        .accessibilityValue(waiting ? QCChip.waitingValue : "")
    }

    /// What VoiceOver reads while the lamp pulses.
    static let waitingValue = "waiting for the sign-in"
}

struct QCIconButton: View {
    let symbol: String
    let help: String
    /// A 24 pt target with a smaller glyph (an answer's actions, a code block's Copy); else 28.
    var small = false
    var size: CGFloat? = nil
    /// What VoiceOver says, when it should say more than the symbol's name (the tooltip is `help`).
    var label: String? = nil
    /// False: dimmed and inert (▲ at the first message).
    var enabled = true
    /// A toggle that is on (the image viewer's pencil): Claude's clay on a faint warm fill.
    var on = false
    /// Told when keyboard focus (Full Keyboard Access) comes to the button or leaves it (the edge handles' stacks stay open
    /// while focus is inside them).
    var onFocus: ((Bool) -> Void)? = nil
    /// A bolder, larger glyph, as bright as text at rest (the image viewer's column, on its dim).
    var strong = false
    let action: () -> Void
    @State private var hover = false
    @FocusState private var focused: Bool
    var body: some View {
        let side = size ?? (small ? QCSpace.small : QCSpace.row)
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: strong ? 14 : small ? 12 : 13.5, weight: strong ? .semibold : .medium))
                .frame(width: side, height: side)
                .foregroundColor(!enabled ? QCColor.muted.opacity(0.35) : on ? QCColor.accent : hover || strong ? QCColor.text : QCColor.muted)
                .background(RoundedRectangle(cornerRadius: small ? 6 : QCSpace.keyCorner, style: .continuous)
                    .fill(on ? QCColor.accent.opacity(0.18) : hover && enabled ? QCColor.hover : .clear))
                .qcControl()     // the whole target
        }
        .buttonStyle(.plain).help(help).onHover { hover = $0 }
        .disabled(!enabled)
        .focused($focused)
        .onChange(of: focused) { onFocus?($0) }
        .onDisappear { if focused { onFocus?(false) } }        // a button that goes with focus on it takes the focus with it
        .accessibilityLabel(Text(label ?? help))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
