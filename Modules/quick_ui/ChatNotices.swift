// The UI module (Modules/quick_ui): what the chat says besides its answers: why an answer didn't come and what to do about it, a switch of
// account under way, one-line notes, and the line under a chat that ended. Their words and what their keys do come in as values
// (Sources/ChatWiring.swift makes them).

import AddressPrivacy
import SwiftUI
import cl_ui

struct QCProblemView: View {
    let problem: QCProblemValue
    let privacy: AddressPrivacy
    @Environment(\.qc) private var qc

    var body: some View {
        let tint = problem.calm ? qc.muted : qc.danger
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(tint).frame(width: 8, height: 8).padding(.top, 5)
            VStack(alignment: .leading, spacing: 7) {
                QCSentence(words: problem.words, size: 13, color: qc.soft, privacy: privacy)
                    .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                if let d = problem.detail {
                    Text(d).font(.system(size: 11.5, design: .monospaced)).foregroundColor(qc.muted)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                QCNoticeKeys(keys: problem.keys, privacy: privacy)
                // what Verify (or Reopen) found
                if let line = problem.found {
                    Text(line)
                        .font(.system(size: 12)).foregroundColor(qc.muted).fixedSize(horizontal: false, vertical: true)
                    // a chat under way closes with the old copy: the key says so
                    if let key = problem.reopen { QCNoticeKeys.button(key, privacy) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tint.opacity(0.38)))
    }
}

/// A notice's keys, side by side; where one of them says its shortcut and a narrow window has no room for all of their words, one under the
/// other.
struct QCNoticeKeys: View {
    let keys: [QCNoticeKey]
    let privacy: AddressPrivacy

    var body: some View {
        if keys.contains(where: { $0.shortcut != nil }) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { row }
                VStack(alignment: .leading, spacing: 6) { row }
            }
        } else { HStack(spacing: 8) { row } }
    }
    private var row: some View { ForEach(keys.indices, id: \.self) { Self.button(keys[$0], privacy) } }

    static func button(_ key: QCNoticeKey, _ privacy: AddressPrivacy) -> some View {
        QCButton(title: key.title, address: key.address, after: key.after, ghost: key.ghost, shortcut: key.shortcut, privacy: privacy, action: key.press)
            .disabled(key.waits).opacity(key.waits ? 0.55 : 1)
    }
}

/// The × at a note's top right: a small, soft key that only hides the note.
struct QCNoteClose: View {
    let help: String
    let action: () -> Void
    @State private var hover = false
    @Environment(\.qc) private var qc

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                .frame(width: 20, height: 20)
                .foregroundColor(hover ? qc.text : qc.muted)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? qc.hover : .clear))
                .contentShape(Rectangle())
                .qcControl()
        }
        .buttonStyle(.plain).help(help).onHover { hover = $0 }
        .padding(.top, -3).padding(.trailing, -5)          // the corner's own air: the note's padding is 10 and 12
        .accessibilityLabel("Hide this note")
    }
}

/// A switch of the profile to another account: while Claude Code's sign-in is open, and when it ended without the account
/// wanted (the browser signed in as someone else, no sign-in in 10 minutes, declined, not confirmed, failed: each says
/// what happened; they can be dismissed). Drawn in place of the full limit's notice.
struct QCSwitchView: View {
    /// nil: a waiting note hidden by its × draws nothing (the sign-in goes on; the picker's lamp and menu say so).
    let notice: QCSwitchValue?
    let privacy: AddressPrivacy
    @Environment(\.qc) private var qc

    var body: some View {
        if let n = notice {
            // amber while it waits, and for an add that came back on the account in use (nothing went wrong); red otherwise
            let tint = n.waiting || n.caution ? qc.accent : qc.danger
            HStack(alignment: .top, spacing: 10) {
                if n.waiting { QCPulse().padding(.top, 3) } else { Circle().fill(tint).frame(width: 8, height: 8).padding(.top, 5) }
                VStack(alignment: .leading, spacing: 7) {
                    QCSentence(words: n.words, size: 13, color: qc.soft, privacy: privacy)
                        .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    // while it waits: what to do in the browser, in order (the address blurred)
                    if n.waiting {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(n.steps.enumerated()), id: \.offset) { i, step in
                                HStack(alignment: .top, spacing: 6) {
                                    Text("\(i + 1).").foregroundColor(qc.muted).frame(width: 14, alignment: .trailing)
                                    QCSentence(words: step, size: 13, color: qc.soft, privacy: privacy).fixedSize(horizontal: false, vertical: true)
                                }
                                .font(.system(size: 13))
                            }
                        }
                    }
                    QCNoticeKeys(keys: n.keys, privacy: privacy)
                }
                Spacer(minLength: 0)
                // × at the top right: hides the note only, the sign-in keeps waiting
                if n.waiting { QCNoteClose(help: "Hide this note (the sign-in keeps waiting)", action: n.hide) }
            }
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tint.opacity(0.38)))
        }
    }
}

/// One line at the top of a chat: where it is now ("Main is on <address> now.", the address blurred until it is
/// clicked).
struct QCNote: View {
    let words: QCWords
    let privacy: AddressPrivacy
    init(text: String, privacy: AddressPrivacy) { self.init(words: QCWords(text), privacy: privacy) }
    init(words: QCWords, privacy: AddressPrivacy) { self.words = words; self.privacy = privacy }
    @Environment(\.qc) private var qc
    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(qc.level(.green)).frame(width: 7, height: 7)
            QCSentence(words: words, size: 12.5, color: qc.muted, lineLimit: 2, privacy: privacy).font(.system(size: 12.5))
            Spacer(minLength: 0)
        }
    }
}

/// The plain line under a chat that ended ("This chat ended after 15 minutes idle. Nothing was saved."): the turns above
/// stay to read, and the next message starts a new chat.
struct QCEndNote: View {
    let text: String
    @Environment(\.qc) private var qc
    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Circle().fill(qc.muted).frame(width: 7, height: 7).padding(.top, 5)
            Text(text).font(.system(size: 12.5)).foregroundColor(qc.muted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

struct QCButton: View {
    let title: String
    /// An address between `title` and `after` ("Switch to ", the address, "…"): blurred until it is clicked (a click on the
    /// address only shows it; a click beside it fires the button), and masked in the button's accessibility label.
    var address: String? = nil
    var after = ""
    var ghost = false
    /// The key that does the same, quieter, after the words.
    var shortcut: String? = nil
    @ObservedObject var privacy: AddressPrivacy
    let action: () -> Void
    @Environment(\.qc) private var qc
    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Text(title)
                if let address {
                    // the app's own pointing hand over the address (the panel's drag surfaces set the arrow on every move)
                    BlurredAddress(address: address, privacy: privacy).qcPointingHand(privacy.blur)
                    Text(after)
                }
                if let shortcut { Text(shortcut).font(.system(size: 11, weight: .medium)).opacity(0.66).fixedSize().padding(.leading, 7) }
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundColor(ghost ? qc.text : qc.bubble)
            .padding(.horizontal, 12).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(ghost ? qc.hover : qc.text))
            .qcControl()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(address.map { title + AddressText.words($0, blur: privacy.blur) + after } ?? title)
        .accessibilityHint(shortcut ?? "")
    }
}
