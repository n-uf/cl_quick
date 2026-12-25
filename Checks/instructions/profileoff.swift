// Settings ▸ a profile ▸ Enabled, as it is drawn (Checks/instructions.sh): the line with the switch and the strip's tiles, enabled and
// disabled, on every face, in both contrasts, from 460 pt down to 320 (the window itself is never narrower than 600): no label is cut, and
// nothing moves by more than half a point as the switch is really turned; what a screen reader says of both; the page as tall either way.
// In a window that is never shown (Checks/quiet.swift watches).

import AddressPrivacy
import AppKit
import SwiftUI
import cl_ui
@testable import quick_ui

/// Views in a window that is never shown, and what is found in them.
@MainActor private final class Bench {
    let window: NSWindow, host: NSHostingView<AnyView>
    private(set) var cut: [CutLabel] = []
    private(set) var frames: [LabelFrame] = []
    /// (SwiftUI builds what a screen reader sees only once one has asked for it: this is how VoiceOver asks)
    private static let wake: Void = { NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber, with: "AXEnhancedUserInterface") }()

    init<V: View>(_ view: V, width: CGFloat, face: Face = .std, highContrast: Bool = false) {
        Self.wake
        host = NSHostingView(rootView: AnyView(EmptyView()))
        window = NSWindow(contentRect: NSRect(x: -24000, y: -24000, width: width, height: 100), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.rootView = AnyView(view.frame(width: width, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            .collectingCutLabels(edges: true) { [weak self] in self?.cut = $0 }.collectingLabelFrames { [weak self] in self?.frames = $0 }
            .face(face, highContrast: highContrast))
        host.setFrameSize(NSSize(width: width, height: max(host.fittingSize.height, 10)))
        window.setContentSize(host.frame.size)
        settle(0.03)
    }
    func settle(_ s: TimeInterval) { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(s)); host.layoutSubtreeIfNeeded() }

    struct Element { let object: NSObject, role: String, label: String, value: String }
    var elements: [Element] {
        var out: [Element] = []
        func read(_ o: NSObject, _ name: String) -> Any? { o.responds(to: NSSelectorFromString(name)) ? o.value(forKey: name) : nil }
        func text(_ v: Any?) -> String { (v as? String) ?? (v as? NSNumber)?.stringValue ?? "" }
        func walk(_ x: Any) {
            guard let o = x as? NSObject else { return }
            let label = text(read(o, "accessibilityLabel")), title = text(read(o, "accessibilityTitle"))
            out.append(Element(object: o, role: text(read(o, "accessibilityRole")), label: label.isEmpty ? title : label, value: text(read(o, "accessibilityValue"))))
            for c in (read(o, "accessibilityChildren") as? [Any]) ?? [] { walk(c) }
        }
        walk(host)
        return out
    }
    var enabledSwitch: Element? { elements.first { $0.role == "AXCheckBox" && $0.label == ProfileEnabledLine.label } }
    /// The tile of the profile "Studio", as it is read out.
    var tile: Element? { elements.first { $0.role == "AXButton" && $0.label.localizedCaseInsensitiveContains("studio") } }
    @discardableResult func press(_ e: Element?) -> Bool {
        let press = NSSelectorFromString("accessibilityPerformPress")
        guard let o = e?.object, o.responds(to: press) else { return false }
        o.perform(press)
        return true
    }
    /// What went from where it was in `start` by more than half a point.
    func moved(since start: [LabelFrame]) -> [String] {
        guard frames.map(\.label) == start.map(\.label) else { return ["other labels: \(frames.map(\.label))"] }
        return zip(start, frames).compactMap { a, b in
            let d = [a.frame.minX - b.frame.minX, a.frame.minY - b.frame.minY, a.frame.width - b.frame.width, a.frame.height - b.frame.height].map(abs).max()!
            return d > 0.501 ? "\(a.label) went from \(a.frame) to \(b.frame)" : nil
        }
    }
}

/// The strip and a profile's page, its switch really turning; `page` false: the line with the switch alone, with a mark under it.
private struct Turning: View {
    @State var enabled = true
    var page = false
    var path = "~/.claude-studio"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // (an account narrower than "Disabled" and one wider, both turned, with a tile after them that must stay where it is)
            SettingsTiles(profiles: [.init(id: "s", name: "Studio", sub: "a@b.co", lamp: .ok, enabled: enabled), .init(id: "g", name: "Garden", sub: "bea@example.com", lamp: .waiting, enabled: enabled),
                                     .init(id: "q", name: "Q", sub: "q@b.co", lamp: .ok)],
                          page: .profile("s"))
            if page {
                var actions = ProfilePageActions()
                let _ = actions.setEnabled = { enabled = $0 }
                ProfileContent(value: value, actions: actions, privacy: .shared) { Text("Studio").frame(width: 240, height: 29, alignment: .leading) }
            } else {
                ProfileEnabledLine(path: path, enabled: enabled) { enabled = $0 }
            }
            Text("·").labelEdgeWatch("[under]")
        }
    }

    private var value: ProfileValue {
        let row = WaitingSwitchValue(title: "Waiting on you", sub: "Sessions that wait for you.", lit: true, busy: false, asking: nil, problem: nil)
        return ProfileValue(id: "s", name: "Studio", path: path, moves: "Claude Code", accounts: [AccountValue(id: "1", email: "ann@example.com", inUse: true, detail: "Max"),
                                                                                                AccountValue(id: "2", email: "kim@example.com", inUse: false, detail: "On standby")],
                            folderSignedOut: false, folderSigning: false, switching: false, busy: false, notice: nil, isDefault: false, inPicker: true, waitOnYou: row, apiKey: nil, enabled: enabled)
    }
}

@MainActor func profileOffPageChecks() {
    var cut: [String] = [], moved: [String] = [], unturned: [String] = [], watched = Int.max
    /// The switch turned as a screen reader turns it, off and on again, looked at all the while.
    func turn(_ b: Bench, _ name: String) {
        let start = b.frames
        watched = min(watched, start.count)
        for off in [true, false] {
            cut += b.cut.map { "\(name): \($0)" }
            if !b.press(b.enabledSwitch) { unturned.append("\(name): can't be pressed") }
            for _ in 0..<12 { b.settle(0.07); moved += b.moved(since: start).map { "\(name), \(off ? "off" : "on"): \($0)" } }
            cut += b.cut.map { "\(name), \(off ? "off" : "on"): \($0)" }
            if b.enabledSwitch?.value != (off ? "0" : "1") { unturned.append("\(name): says \(b.enabledSwitch?.value ?? "nothing")") }
        }
    }
    for face in Face.allCases {
        for contrast in [false, true] {
            for width in [320, 340, 372, 460] as [CGFloat] {
                turn(Bench(Turning(), width: width, face: face, highContrast: contrast), "\(face.rawValue)\(contrast ? ", high contrast" : ""), \(Int(width)) pt")
            }
        }
    }
    let line = "profile off: the switch and the tiles on every face, in both contrasts, at 320, 340, 372 and 460 pt"
    check("\(line): the switch turns off and on", unturned.isEmpty, unturned.prefix(4).joined(separator: "; "))
    check("\(line): no label is cut (at least \(watched) watched)", cut.isEmpty && watched >= 10, Array(Set(cut)).prefix(4).joined(separator: "; "))
    check("\(line): nothing moves by more than half a point, while it turns or after", moved.isEmpty, Array(Set(moved)).prefix(4).joined(separator: "; "))

    // a long folder wraps beside the switch, which stays whole
    let long = Bench(Turning(path: "~/Library/Mobile Documents/Code/.claude-studio-and-garden"), width: 320)
    check("profile off: a long folder wraps beside the switch", long.cut.isEmpty && (long.frames.first { $0.label.hasPrefix("~/") }?.frame.height ?? 0) > 20, "\(long.cut) \(long.frames)")

    // the whole page at the window's least width and at its first
    cut = []; moved = []; unturned = []
    for width in [549, 604] as [CGFloat] {
        let b = Bench(Turning(page: true), width: width), height = b.host.fittingSize.height
        turn(b, "the page at \(Int(width)) pt")
        b.press(b.enabledSwitch); b.settle(0.9)
        if b.host.fittingSize.height != height { moved.append("\(Int(width)) pt: \(height) pt tall, disabled \(b.host.fittingSize.height)") }
        // what the chat does with it is out of reach and as it was left; the accounts and Remove are not
        let all = b.elements, picker = all.filter { $0.role == "AXCheckBox" && $0.label != ProfileEnabledLine.label }
        func enabled(_ e: Bench.Element?) -> Bool? { (e?.object.value(forKey: "isAccessibilityEnabled") as? NSNumber)?.boolValue }
        check("profile off: disabled at \(Int(width)) pt, the page's other switches keep their state and take no click, and its accounts still do",
              picker.count == 2 && picker.allSatisfy { $0.value == "1" && enabled($0) == false } && enabled(all.first { $0.role == "AXButton" && $0.label == "Make default" }) == false
              && ["Switch…", "Add an account…", "Remove from cl_quick…", "Show in Finder"].allSatisfy { n in enabled(all.first { $0.role == "AXButton" && $0.label == n }) == true },
              "\(all.filter { !$0.label.isEmpty }.map { "\($0.role) \($0.label) \($0.value) \(String(describing: enabled($0)))" })")
    }
    check("profile off: the whole page: the switch turns, no label is cut", unturned.isEmpty && cut.isEmpty, (unturned + cut).prefix(4).joined(separator: "; "))
    check("profile off: the whole page: nothing moves, and it is as tall", moved.isEmpty, moved.prefix(4).joined(separator: "; "))

    // a screen reader
    let b = Bench(Turning(), width: 460)
    let on = (b.enabledSwitch?.value, b.tile?.label ?? "")
    b.press(b.enabledSwitch); b.settle(0.9)
    let off = (b.enabledSwitch?.value, b.tile?.label ?? "")
    check("profile off: a screen reader hears \"Enabled\", on or off, and the tile's account or \"Disabled\", never both", on.0 == "1" && off.0 == "0" && on.1.contains("a@b.co") && !on.1.contains("Disabled")
          && off.1.contains("Disabled") && !off.1.contains("a@b.co"), "\(on) \(off)")
}
