// Waiting on you, Settings ▸ a profile: the words of its one switch and of the one-time Allow, in plain words (never "hook",
// the settings file or JSON), and the switch's state as the page draws it. Pure, so Checks/panel/waitinglogic.swift checks them.

import Foundation
import quick_ui

/// What a profile's page shows for "Waiting on you".
struct WaitingProfileRow: Equatable {
    var title: String
    var sub: String
    /// The switch is lit: on, or on while the Allow box is open (the person flipped it and has not answered).
    var lit: Bool
    /// A change is under way: the switch waits.
    var busy: Bool
    var asking: Bool
    var problem: String?
    var dialog: WaitingAllowValue
}

enum WaitingSettingsWords {
    static let title = "Waiting on you"

    static func sub(profile: String) -> String {
        "Shows the Claude Code sessions on \(profile) that wait for you in the chat, and lets you allow or deny a permission, or answer a question, there."
    }

    static func dialog(profile: String) -> WaitingAllowValue {
        var details = [
            "A copy of your Claude Code settings for this profile's folder is kept first, in cl_quick's own folder.",
            "One entry notes when a session waits, finishes or stops on an error. It writes a short line (the session and its folder, never what was said) to a small file in cl_quick's folder.",
            "One entry hands a permission request, or a question Claude asks you, to cl_quick while it runs, and waits for your answer. The request is kept in a private file only until it ends.",
            "Both do nothing once cl_quick is gone from this Mac. Claude Code 2.1.326 or later is needed; Allow, Deny and answering a question work for sessions in Terminal.",
        ]
        details.append(WaitingSetup.removesSharedOnOff
                       ? "Turning it off removes both entries."
                       : "Turning it off removes the entry that hands over permission requests and questions; the other one only writes that small file.")
        return WaitingAllowValue(
            title: "Let cl_quick see what waits for you on \(profile)?",
            lines: ["cl_quick adds two small entries to Claude Code's settings for this profile, so it can tell when a session needs a permission, asks a question or finishes, and so you can allow or deny a request, answer a session's question when you press Send, and read what it asks, from the chat.",
                    "Nothing is allowed or answered on its own. If cl_quick isn't running, or you don't answer here, Claude Code asks you in the session as usual."],
            details: details)
    }

    static func row(profile: String, setup s: WaitingSetupValue) -> WaitingProfileRow {
        WaitingProfileRow(title: title, sub: sub(profile: profile), lit: s.isOn || s.asking || s.phase == .turningOn,
                          busy: s.phase == .turningOn || s.phase == .turningOff, asking: s.asking, problem: s.problem,
                          dialog: dialog(profile: profile))
    }
}
