// The UI module (Modules/quick_ui): where the parts of the panel are while they are drawn. The scroll wheel finds the step control under the
// pointer here; the keys list its button; and the checks press and measure through it.

import AppKit
import SwiftUI

/// A part of the row the checks look at: its frame under `key` in QCStepTargets.marks while it is drawn (not in a
/// picture), taken away with it.
private struct QCMark: ViewModifier {
    let key: String
    let targets: QCStepTargets
    @State private var token = UUID()
    @Environment(\.qcRendering) private var rendering
    func body(content: Content) -> some View {
        content.background(rendering ? nil : GeometryReader { g in
            Color.clear
                .onAppear { targets.mark(key, g.frame(in: .global), owner: token) }
                .onChange(of: g.frame(in: .global)) { targets.mark(key, $0, owner: token) }
                .onDisappear { targets.unmark(key, owner: token) }
        })
    }
}
extension View {
    func qcMark(_ key: String, _ targets: QCStepTargets) -> some View { modifier(QCMark(key: key, targets: targets)) }
}

/// Where the step controls and their bars are in the panel (the hosting view's top-left coordinates), kept as SwiftUI
/// lays them out (no polling): the scroll wheel finds the control under the pointer here, and Checks/bars.sh clicks each
/// bar's centre through it. Only the row on screen reports (ViewThatFits draws one candidate); each key is overwritten
/// by whichever row is drawn. Main thread.
@preconcurrency @MainActor public final class QCStepTargets {
    public init() {}
    private(set) var controls: [String: (frame: CGRect, step: (Int) -> Bool)] = [:]
    private(set) var bars: [String: (frame: CGRect, pick: () -> Void)] = [:]
    /// Which drawn control (its token) owns each key: a row that went (the bar became the window, another width picked
    /// another row) can't overwrite or remove the one on screen.
    private var owners: [String: UUID] = [:]
    private var monitor: Any?
    private var scrolled: (key: String, sum: CGFloat)?

    /// Whether drawn control `token` may write `key`'s entries: one appearing takes the key, whichever of its parts
    /// appears first (a row that replaces another may lay out its bars before the control itself); a later report
    /// (a frame changing) only from the owner, so a row going can't take the key back and then drop the new one's.
    private func owns(_ key: String, _ token: UUID, appear: Bool) -> Bool {
        if appear || owners[key] == nil { owners[key] = token }
        return owners[key] == token
    }

    /// A control laid out: its frame, and how many bars it has now (a profile with fewer families leaves none behind).
    func control(_ key: String, _ frame: CGRect, bars count: Int, token: UUID, appear: Bool = false, step: @escaping (Int) -> Bool) {
        guard owns(key, token, appear: appear) else { return }
        controls[key] = (frame, step)
        for k in bars.keys where k.hasPrefix(key) && (Int(k.dropFirst(key.count)) ?? 0) >= count { bars[k] = nil }
        if monitor == nil { watchScrolls() }
    }
    /// Other parts of the row the checks look at (the usage indicator, its rows, label and share, Send), by name
    /// (`qcMark`). Each goes with the view that marked it, unless another view has marked the name since.
    private(set) var marks: [String: CGRect] = [:]
    private var markOwners: [String: UUID] = [:]
    func mark(_ key: String, _ frame: CGRect, owner: UUID) { markOwners[key] = owner; marks[key] = frame }
    func unmark(_ key: String, owner: UUID) {
        guard markOwners[key] == owner else { return }
        markOwners[key] = nil; marks[key] = nil
    }

    /// A bar laid out (see `owns`).
    func bar(_ control: String, _ j: Int, _ frame: CGRect, token: UUID, appear: Bool = false, pick: @escaping () -> Void) {
        guard owns(control, token, appear: appear) else { return }
        bars["\(control)\(j)"] = (frame, pick)
    }
    /// A control label's halves: "m<" and "m>" (a click on the left half steps back, on the right half forward).
    private(set) var halves: [String: (frame: CGRect, press: () -> Void)] = [:]
    func half(_ control: String, _ side: Int, _ frame: CGRect, token: UUID, appear: Bool = false, press: @escaping () -> Void) {
        guard owns(control, token, appear: appear) else { return }
        halves[control + (side < 0 ? "<" : ">")] = (frame, press)
    }
    /// The control went: its entries go, unless another drawn one has taken its key since.
    func drop(_ key: String, token: UUID) {
        guard owners[key] == token else { return }
        owners[key] = nil
        controls[key] = nil
        for k in bars.keys where k.hasPrefix(key) { bars[k] = nil }
        for k in halves.keys where k.hasPrefix(key) { halves[k] = nil }
    }

    /// The scroll wheel (or two fingers) over a step control steps it: up or right is a step up. One local monitor (an
    /// event handler, not a timer), set up with the first control.
    private func watchScrolls() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self, let w = e.window as? QuickChatPanel, w.isVisible, let cv = w.contentView else { return e }
            if QCViewerOverlay.up?.window === w { return e }          // the picture viewer's lightbox is over the controls: its canvas pans
            var p = cv.convert(e.locationInWindow, from: nil)
            if !cv.isFlipped { p.y = cv.bounds.height - p.y }
            let inverted: CGFloat = e.isDirectionInvertedFromDevice ? -1 : 1
            let d = (abs(e.scrollingDeltaY) >= abs(e.scrollingDeltaX) ? e.scrollingDeltaY : -e.scrollingDeltaX) * inverted
            return self.scroll(at: p, by: d, precise: e.hasPreciseScrollingDeltas,
                               began: e.phase.contains(.began) || e.phase.contains(.mayBegin),
                               momentum: e.momentumPhase != []) ? nil : e
        }
    }

    /// A scroll of `d` (up or right positive) at a point of the hosting view: whether a step control took it. A wheel's
    /// notch over a control is a step. A trackpad gesture belongs to the control it began over: its deltas add up to
    /// 24 pt a step and its momentum is taken and steps nothing; a gesture that began anywhere else (the chat scrolling
    /// onto the row) passes through whole, momentum too.
    @discardableResult func scroll(at p: CGPoint, by d: CGFloat, precise: Bool, began: Bool, momentum: Bool = false) -> Bool {
        let over = controls.first(where: { $0.value.frame.contains(p) })?.key
        let key: String
        if precise {
            if began && !momentum { scrolled = over.map { ($0, 0) } }
            guard let owner = scrolled?.key else { return false }
            if momentum { return true }
            key = owner
        } else {
            guard let over else { return false }
            if scrolled?.key != over { scrolled = (over, 0) }
            key = over
        }
        guard let step = controls[key]?.step else { return false }
        let threshold: CGFloat = precise ? 24 : 0.9
        var sum = (scrolled?.sum ?? 0) + d
        while abs(sum) >= threshold {
            _ = step(sum > 0 ? 1 : -1)
            sum -= sum > 0 ? threshold : -threshold
        }
        scrolled = (key, sum)
        return true
    }
}
