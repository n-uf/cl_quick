// The UI module (Modules/quick_ui): Settings ▸ a profile ▸ "Waiting on you", the one-time Allow and what goes wrong with it. The
// switch itself and the row (LineRow, SSwitch) are the settings window's own parts, so this file draws only what is new: the
// Allow box under the row (Cancel / Allow, a collapsed Details) and a quiet note for a problem. Values and closures only: the app
// fills the words (Sources/WaitingWords.swift) and passes the keys in, drawn as the settings window draws its keys.

import SwiftUI

/// The Allow box's words: plain, no file names and no settings files.
public struct WaitingAllowValue: Equatable {
    /// "Let cl_quick see what waits for you on Main?"
    public var title: String
    /// What it does, one short paragraph each.
    public var lines: [String]
    /// "Details"
    public var detailsTitle: String
    /// What is added and what is kept, one line each (shown only when Details is open).
    public var details: [String]

    public init(title: String, lines: [String], detailsTitle: String = "Details", details: [String] = []) {
        self.title = title; self.lines = lines; self.detailsTitle = detailsTitle; self.details = details
    }
}

/// The colours of the surface the box sits on (the settings window's, not the chat's).
public struct WaitingSettingsInk: Equatable {
    public var text: Color
    public var muted: Color
    public var line: Color
    public var caution: Color
    public init(text: Color = QCColor.text, muted: Color = QCColor.muted, line: Color = QCColor.line, caution: Color = QCColor.accent) {
        self.text = text; self.muted = muted; self.line = line; self.caution = caution
    }
}

/// The one-time Allow under the "Waiting on you" row: what cl_quick adds, in plain words, with Details collapsed and the two keys
/// (the app's own, as the window draws its keys: Cancel and Allow) in the slot. Nothing is added before Allow.
public struct WaitingAllowDialog<Keys: View>: View {
    let value: WaitingAllowValue
    let ink: WaitingSettingsInk
    let keys: Keys
    @State private var detailsOpen = false

    public init(value: WaitingAllowValue, ink: WaitingSettingsInk = WaitingSettingsInk(), @ViewBuilder keys: () -> Keys) {
        self.value = value; self.ink = ink; self.keys = keys()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(value.title).font(.system(size: 12.5, weight: .semibold)).foregroundColor(ink.text)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(value.lines.enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: 11.5)).foregroundColor(ink.muted).fixedSize(horizontal: false, vertical: true)
            }
            if !value.details.isEmpty {
                Button { detailsOpen.toggle() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
                            .rotationEffect(.degrees(detailsOpen ? 90 : 0)).frame(width: 10)
                        Text(value.detailsTitle).font(.system(size: 11.5))
                    }
                    .foregroundColor(ink.muted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(value.detailsTitle))
                .accessibilityValue(Text(detailsOpen ? "shown" : "hidden"))
                if detailsOpen {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(value.details.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.system(size: 11)).foregroundColor(ink.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.leading, 15)
                }
            }
            HStack(spacing: 8) { Spacer(minLength: 0); keys }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).strokeBorder(ink.line, lineWidth: 1))
    }
}

/// Why the switch didn't change, under the row: one muted line in the caution colour.
public struct WaitingSettingsNote: View {
    let text: String
    let ink: WaitingSettingsInk

    public init(text: String, ink: WaitingSettingsInk = WaitingSettingsInk()) { self.text = text; self.ink = ink }

    public var body: some View {
        Text(text).font(.system(size: 11)).foregroundColor(ink.caution)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 6)
    }
}
