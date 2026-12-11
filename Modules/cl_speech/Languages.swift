// The speech module (Modules/cl_speech): the plain values the app, the engines and the UI module share. A language the person fixed
// for voice input, and why macOS Dictation can't run. Values only: no UI, no setting is read here.

import Foundation

/// The language the person fixed for voice input (saved with the other Chat settings; nil there means Follow keyboard). Which
/// group of the menu it was picked from decides the engine it asks for: On this Mac's, or macOS Dictation's.
public struct QCVoiceLanguage: Codable, Equatable, Hashable, Sendable {
    public enum Group: String, Codable, Sendable {
        /// Picked from the "On this Mac" group.
        case onThisMac
        /// Picked from the "macOS Dictation" group.
        case dictation
    }

    /// A locale identifier: a language with its region ("en-GB") or a bare language code ("uk"; with no region, the Mac's
    /// preferred language's region is used when it is the same language, else the recognizer's own first).
    public var id: String
    public var group: Group

    public init(id: String, group: Group) {
        self.id = id
        self.group = group
    }

    /// The language's own code, lower case: "en" for "en-GB", "yue" for "yue-CN".
    public var code: String {
        String(id.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "").lowercased()
    }
}

/// Why macOS Dictation can't work for now.
public enum QCDictationUnavailable: Equatable, Sendable {
    /// Turned off in System Settings ▸ Keyboard ▸ Dictation.
    case off
    /// Turned off by the Mac's administrator.
    case blocked
}
