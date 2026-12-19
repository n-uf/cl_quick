// The UI module (Modules/quick_ui): Settings ▸ a profile ▸ the "API key" card, directly under Accounts (the picked layout A of
// docs/design/api-key-sketch.html). With no key: a paste field and "Add key". With a key: its masked stand-in (the start every
// key has and its last 4 characters, never more), what is known of it, Remove, the "Use it" choice, and what has been spent on it
// through cl_quick this month. The pasted text lives in this card's field until Add; it is never drawn again in full, never
// logged and never kept. Values and closures only: the app keeps the key (APIKeyStore.swift) and hands in the words' inputs.

import cl_ui
import SwiftUI

/// When a profile's chats use its key.
public enum QCKeyUse: String, CaseIterable, Equatable {
    case never, whenFull, always

    public var title: String {
        switch self {
        case .never: return "Never"
        case .whenFull: return "When the plan's limit is full"
        case .always: return "Always"
        }
    }

    /// The line under the choice: what the current choice means.
    public func line(profile: String) -> String {
        switch self {
        case .never: return "Chats on \(profile) don't use the key by themselves. A full limit offers \"Use the API key\" for the chat it stops."
        case .whenFull:
            return "The default. When the 5-hour or week limit has no room left and no other profile or standby account can take the chat, it goes on with the key. If one can, the stop offers Ask on … or Switch to … first, with \"Use the API key\" beside it."
        case .always: return "Every chat on \(profile) uses the key, from its first message."
        }
    }
}

/// What is known of the key.
public enum QCKeyStatus: Equatable {
    case notChecked, works, failed

    public var words: String {
        switch self {
        case .notChecked: return "Not checked yet · it's checked with the first chat that uses it"
        case .works: return "Checked: works"
        case .failed: return "The key didn't work"
        }
    }
}

/// What the card shows.
public struct QCAPIKeyValue: Equatable {
    /// The profile's name ("Work").
    public var profile: String
    /// The masked stand-in of the key ("sk-ant-…4f2a"); nil: there is no key yet.
    public var mask: String?
    public var status: QCKeyStatus
    public var use: QCKeyUse
    /// "$12.40": what the key has cost through cl_quick this month.
    public var spent: String
    /// A plain remark under the paste field (the last Add didn't take): nil when there is none.
    public var problem: String?
    /// With no key, the paste field is open from the start (a render of that state; in the app Add key opens it).
    public var fieldOpen: Bool

    public init(profile: String, mask: String?, status: QCKeyStatus = .notChecked, use: QCKeyUse = .whenFull, spent: String = "$0.00", problem: String? = nil,
                fieldOpen: Bool = false) {
        self.profile = profile; self.mask = mask; self.status = status; self.use = use; self.spent = spent; self.problem = problem; self.fieldOpen = fieldOpen
    }
}

/// The words of the card, apart from the key's own states.
public enum QCAPIKeyWords {
    public static func intro(profile: String, hasKey: Bool) -> String {
        "Lets chats on \(profile) run on the API credit when the plan can't." + (hasKey ? "" : " Paste a key from the Console.")
    }
    /// The compact row's line, with no key.
    public static let short = "Lets chats go on the API credit when the plan can't."
    public static let kept = "The key is kept in cl_quick's own Keychain entry, never in a file."
    public static let spentTitle = "Spent on this key through cl_quick"
    public static let spentNote = "cl_quick can only add up what its own chats cost. Use of the same key elsewhere (other tools, the Console) isn't counted here, so the Console's figure can be higher."
}

/// Whether the card's paste field is open while there is no key: Add key opens it, Cancel closes it, a key that appears closes
/// it for good (so after Remove the card is the compact row again), and a refused paste (a remark under it) keeps it open.
public struct QCAPIKeyFieldState: Equatable {
    public var opened = false
    public init() {}
    public mutating func keyChanged(hasKey: Bool) { if hasKey { opened = false } }
    public func shows(_ value: QCAPIKeyValue) -> Bool { value.mask == nil && (opened || value.problem != nil || value.fieldOpen) }
}

public struct QCAPIKeyCard: View {
    let value: QCAPIKeyValue
    let add: (String) -> Void
    let remove: () -> Void
    let setUse: (QCKeyUse) -> Void
    @State private var pasted = ""
    /// Whether the paste field is open (Add key in the compact row opens it).
    @State private var field = QCAPIKeyFieldState()
    @Environment(\.face) private var face

    public init(value: QCAPIKeyValue, add: @escaping (String) -> Void, remove: @escaping () -> Void, setUse: @escaping (QCKeyUse) -> Void) {
        self.value = value; self.add = add; self.remove = remove; self.setUse = setUse
    }

    public var body: some View {
        Group {
            if let mask = value.mask {
                SCard(title: "API key", line: QCAPIKeyWords.intro(profile: value.profile, hasKey: true)) { keyed(mask) }
            } else if field.shows(value) {
                SCard(title: "API key", line: QCAPIKeyWords.intro(profile: value.profile, hasKey: false)) { empty }
            } else {
                // no key: one compact row (the page keeps the height it has without a key's card); Add key opens the paste field in place
                SCard(title: "") { compact }
            }
        }
        // a key that appears closes the paste field for good: after Remove the card is the compact row again
        .onChange(of: value.mask != nil) { hasKey in field.keyChanged(hasKey: hasKey) }
    }

    /// No key yet, the paste field closed: "API key", a short line, and Add key.
    private var compact: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("API key").font(.system(size: 12.5)).foregroundStyle(face.text)
                Text(QCAPIKeyWords.short).font(.system(size: 11)).foregroundStyle(face.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Add key") { field.opened = true }.buttonStyle(.sentenceKey()).fixedSize()          // never squeezed by the line beside it
        }
        .padding(.vertical, 2)
    }

    /// The paste field, opened in place: Add key, Cancel (it closes again, the field empty), and where the key will be kept.
    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SWellField(placeholder: APIKeyPlaceholder.text, text: $pasted, secure: true, onCommit: commit)
                Button("Add key", action: commit).buttonStyle(.sentenceKey(next: true))
                    .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel") { pasted = ""; field.opened = false }.buttonStyle(.sentenceKey())
            }
            if let p = value.problem {
                Text(p).font(.system(size: 11)).foregroundStyle(face.caution).fixedSize(horizontal: false, vertical: true)
            }
            Text(QCAPIKeyWords.kept).font(.system(size: 11)).foregroundStyle(face.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 2)
    }

    private func commit() {
        let text = pasted
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        pasted = ""           // what was pasted is gone from the field at once: never shown again, never kept here
        add(text)
    }

    /// A key: its stand-in, what is known of it, Remove; Use it; what it has cost.
    private func keyed(_ mask: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(mask).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(face.text)
                    Text(value.status.words).font(.system(size: 11)).foregroundStyle(value.status == .failed ? face.caution : face.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    // what went wrong with the last Remove (the key is still kept)
                    if let p = value.problem {
                        Text(p).font(.system(size: 11)).foregroundStyle(face.caution).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Button("Remove", action: remove).buttonStyle(.sentenceKey())
            }
            .padding(.vertical, 6)
            SRow(label: "Use it", stacked: true) {
                SSegments(options: QCKeyUse.allCases, selection: Binding(get: { value.use }, set: setUse), title: \.title)
            }
            SRowLine(text: value.use.line(profile: value.profile))
            VStack(alignment: .leading, spacing: 3) {
                EngravedRule().padding(.bottom, 4)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(QCAPIKeyWords.spentTitle + ":").font(.system(size: 12.5)).foregroundStyle(face.soft)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(value.spent + " this month").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(face.text)
                }
                Text(QCAPIKeyWords.spentNote).font(.system(size: 10.5)).foregroundStyle(face.muted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 2).padding(.bottom, 2)
        }
    }
}

/// What the empty paste field says (the start every key has).
enum APIKeyPlaceholder { static let text = "sk-ant-" }
