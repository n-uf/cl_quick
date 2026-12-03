// SCRATCH, REMOVED AT THE MERGE: an identical copy of the value types the UI module (Modules/quick_ui/WaitingTypes.swift, the UI
// builder's branch `waitui`) defines for "Waiting on you". The model (WaitingModel.swift) maps to these; the views take them. When
// the UI branch lands, delete this file and add `import quick_ui` to the Sources/ and Checks/ files that use them.

import Foundation

public struct WaitingRowValue: Identifiable, Equatable {
    public enum Kind: Equatable { case permission, question, finished, paused, failed }
    public enum Place: Equatable { case terminal, claudeApp, elsewhere }
    public enum ActionState: Equatable { case none, ready, sending, sent }

    public var id: String
    public var folder: String
    public var profile: String?
    public var place: Place
    public var kind: Kind
    public var waitingFor: String
    public var summary: String
    public var detail: WaitingDetailValue?
    public var actions: ActionState
    public var needsFullView: Bool
    public var warning: String?

    public init(id: String, folder: String, profile: String? = nil, place: Place, kind: Kind, waitingFor: String, summary: String,
                detail: WaitingDetailValue? = nil, actions: ActionState = .none, needsFullView: Bool = false, warning: String? = nil) {
        self.id = id; self.folder = folder; self.profile = profile; self.place = place; self.kind = kind; self.waitingFor = waitingFor
        self.summary = summary; self.detail = detail; self.actions = actions; self.needsFullView = needsFullView; self.warning = warning
    }
}

public struct WaitingDetailValue: Equatable {
    public var claudeSaid: String?
    public var fullText: String
    public var claudeSaysItDoes: String?
    public var lineCount: Int
    public var folderPath: String?
    public var mode: String?

    public init(claudeSaid: String? = nil, fullText: String, claudeSaysItDoes: String? = nil, lineCount: Int, folderPath: String? = nil, mode: String? = nil) {
        self.claudeSaid = claudeSaid; self.fullText = fullText; self.claudeSaysItDoes = claudeSaysItDoes
        self.lineCount = lineCount; self.folderPath = folderPath; self.mode = mode
    }
}

public struct WaitingStripValue: Equatable {
    public var needYou: Int
    public var waiting: Int
    public init(needYou: Int, waiting: Int) { self.needYou = needYou; self.waiting = waiting }
}
