// The UI module (Modules/quick_ui): Settings ▸ Add a profile (the + tile). Two parts: the Claude Code folders found on this Mac, and
// somewhere else (a folder you choose, or a new account in a new folder you name). What is found, and what a key does, is the app's.

import SwiftUI
import cl_ui

/// A Claude Code folder found on this Mac and not a profile yet: the account signed in there, and the profile already
/// using that account, if one is (then it can't be added: one account, one profile).
public struct FoundFolder: Identifiable {
    public var path: String
    /// The path as it is written ("~/.claude-work").
    public var shown: String
    public var email: String?
    public var plan: String?
    public var takenBy: String?
    public var id: String { path }
    public init(path: String, shown: String, email: String?, plan: String?, takenBy: String?) {
        self.path = path; self.shown = shown; self.email = email; self.plan = plan; self.takenBy = takenBy
    }
}

public struct AddValue {
    public var found: [FoundFolder]
    public init(found: [FoundFolder]) { self.found = found }
}

/// What the page's keys do. `say` puts what went wrong on the page (nil: nothing any more).
public struct AddActions {
    /// The folder a new account's name makes.
    let folder: (String) -> String
    let add: (_ path: String, _ say: @escaping (String?) -> Void) -> Void
    let signInFound: (_ path: String, _ say: @escaping (String?) -> Void) -> Void
    let choose: (_ say: @escaping (String?) -> Void) -> Void
    /// A new account in a new folder: `opened` when its sign-in is open.
    let signInNew: (_ name: String, _ say: @escaping (String?) -> Void, _ opened: @escaping () -> Void) -> Void
    public init(folder: @escaping (String) -> String, add: @escaping (String, @escaping (String?) -> Void) -> Void,
                signInFound: @escaping (String, @escaping (String?) -> Void) -> Void, choose: @escaping (@escaping (String?) -> Void) -> Void,
                signInNew: @escaping (String, @escaping (String?) -> Void, @escaping () -> Void) -> Void) {
        self.folder = folder; self.add = add; self.signInFound = signInFound; self.choose = choose; self.signInNew = signInNew
    }
}

/// The page in the window: its content, with the new account's name in a field.
struct AddForm: View {
    let value: AddValue
    let actions: AddActions
    @State private var newName = ""
    @State private var problem: String?

    private var named: Bool { !newName.trimmingCharacters(in: .whitespaces).isEmpty }
    private func signIn() { actions.signInNew(newName, { problem = $0 }, { newName = "" }) }

    var body: some View {
        AddContent(found: value.found, problem: problem, newFolder: actions.folder(newName), canSignIn: named,
                   add: { actions.add($0) { problem = $0 } }, signInFound: { actions.signInFound($0) { problem = $0 } },
                   choose: { actions.choose { problem = $0 } }, signInNew: signIn, dismiss: { problem = nil }) {
            SWellField(placeholder: "Name, e.g. Personal", text: $newName, width: 150, onCommit: { if named { signIn() } })
        }
    }
}

/// Add a profile, in two parts: the folders found on this Mac (Add, Sign in… for one that isn't signed in, or why it
/// can't be added), and somewhere else (Choose a folder…, or a new account in a new folder you name).
public struct AddContent<NewName: View>: View {
    let found: [FoundFolder]
    let problem: String?
    let newFolder: String
    let canSignIn: Bool
    let add: (String) -> Void
    let signInFound: (String) -> Void
    let choose: () -> Void
    let signInNew: () -> Void
    let dismiss: () -> Void
    let newName: NewName
    @Environment(\.face) private var face

    public init(found: [FoundFolder], problem: String? = nil, newFolder: String = "~/.claude-<name>", canSignIn: Bool = false,
                add: @escaping (String) -> Void = { _ in }, signInFound: @escaping (String) -> Void = { _ in }, choose: @escaping () -> Void = {},
                signInNew: @escaping () -> Void = {}, dismiss: @escaping () -> Void = {}, @ViewBuilder newName: () -> NewName) {
        self.found = found; self.problem = problem; self.newFolder = newFolder; self.canSignIn = canSignIn; self.add = add
        self.signInFound = signInFound; self.choose = choose; self.signInNew = signInNew; self.dismiss = dismiss; self.newName = newName()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Add a profile").font(.system(size: 16, weight: .semibold)).foregroundStyle(face.text)
                Text("A profile is one Claude Code folder, with the account signed in there.").font(.system(size: 11.5)).foregroundStyle(face.muted)
            }
            .padding(.horizontal, 2)
            SCard(title: "Found on this Mac") {
                VStack(alignment: .leading, spacing: 8) {
                    if found.isEmpty {
                        Text("Every Claude Code folder on this Mac is a profile already.").font(.system(size: 11.5)).foregroundStyle(face.muted)
                    }
                    ForEach(found) { f in row(f) }
                }
                .padding(.bottom, 4)
            }
            SCard(title: "Somewhere else") {
                LineRow(title: "A folder Claude Code uses elsewhere", sub: "One set with CLAUDE_CONFIG_DIR, say.", first: true) {
                    Button("Choose a folder…", action: choose).buttonStyle(.sentenceKey())
                }
                if let problem {
                    NoticeBox(tone: .bad, title: problem) { Button("OK", action: dismiss) }.padding(.bottom, 6)
                }
                EngravedRule()
                VStack(alignment: .leading, spacing: 7) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("A new account, in a new folder").font(.system(size: 12.5)).foregroundStyle(face.text)
                        Text("Makes the folder and opens Claude Code's sign-in in Terminal.").font(.system(size: 11)).foregroundStyle(face.muted)
                    }
                    HStack(spacing: 8) {
                        newName
                        Text(newFolder).font(.system(size: 11, design: .monospaced)).foregroundStyle(face.muted).lineLimit(1)
                        Spacer(minLength: 8)
                        Button("Sign in…", action: signInNew).buttonStyle(.sentenceKey()).disabled(!canSignIn)
                    }
                }
                .padding(.vertical, 7)
            }
        }
    }

    private func row(_ f: FoundFolder) -> some View {
        HStack(spacing: 9) {
            LED(color: face.ok, lit: f.email != nil && f.takenBy == nil, size: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.shown).font(.system(size: 12.5, weight: .semibold, design: .monospaced)).foregroundStyle(face.text).lineLimit(1)
                Text(detail(f)).font(.system(size: 11)).foregroundStyle(face.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if f.takenBy == nil {
                if f.email != nil { Button("Add") { add(f.path) }.buttonStyle(.sentenceKey(next: true)) }
                else { Button("Sign in…") { signInFound(f.path) }.buttonStyle(.sentenceKey()) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(WellShape(well: face.win, radius: 7))
        .opacity(f.takenBy == nil ? 1 : 0.6)
    }

    private func detail(_ f: FoundFolder) -> String {
        guard let email = f.email else { return "Not signed in" }
        if let other = f.takenBy { return "\(email) is already on \(other): one account, one profile" }
        return ([email, f.plan].compactMap { $0 }).joined(separator: " · ")
    }
}
