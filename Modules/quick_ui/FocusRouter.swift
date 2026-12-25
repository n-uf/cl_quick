// The UI module (Modules/quick_ui): who has the keyboard in the chat's panel, and who is to have it. A place that can take it is a
// `ChatFocusTarget`; the app asks for one by name (`FocusRouter.focus`), and asks again by asking again: every asking is a request of
// its own, so the field takes the keyboard back after a menu or a model's bar took it, without a number kept and counted up anywhere.
//
// A request reaches its view in one of two ways. The field and the find bar's field may be made only by the drawing that follows the
// asking (the bar turns into the chat, ⌘F opens the bar), so they are handed the request as a value and serve each one once. The other
// places are there when they are asked for, so the panel hands them the keyboard at once.

import AppKit

/// A place in the panel that can have the keyboard.
public enum ChatFocusTarget: Hashable, CaseIterable, Sendable {
    /// The message field.
    case input
    /// The find bar's field.
    case find
    /// The live page of an html block.
    case inlinePage
    /// The typed answer to a session's question, in the list of what waits.
    case question
    /// The picture viewer's lightbox.
    case imageViewer
}

/// One asking for the keyboard. A view serves a request it has not served yet; `renew` makes the next one.
public struct ChatFocusRequest: Equatable, Sendable {
    private var turn: UInt = 0
    public init() {}
    mutating func renew() { turn &+= 1 }
    /// Something was asked for at all (a check reads it).
    var isAsked: Bool { turn > 0 }
}

/// The one way to the keyboard in the chat's panel.
@MainActor
public final class FocusRouter: ObservableObject {
    /// The latest request for each place.
    @Published private var requests: [ChatFocusTarget: ChatFocusRequest] = [:]
    /// The panel whose keyboard it is (none yet: a request waits for the view that serves it).
    public weak var panel: QuickChatPanel?

    public nonisolated init() {}

    /// Asks for the keyboard to go to a place, again too: the place that had it and lost it takes it back.
    public func focus(_ target: ChatFocusTarget) {
        requests[target, default: ChatFocusRequest()].renew()
        switch target {
        case .input, .find: break          // (served by the view, once it is drawn)
        case .inlinePage, .question, .imageViewer: panel?.focus(target)
        }
    }

    /// The latest request for a place, as its view is handed it.
    public func request(for target: ChatFocusTarget) -> ChatFocusRequest { requests[target] ?? ChatFocusRequest() }

    /// Which place has the keyboard now; nil: none of them (an answer's selected text, a button).
    public var current: ChatFocusTarget? { panel?.focusTarget }
}

extension QuickChatPanel {
    /// The place that has the keyboard, by the first responder itself.
    var focusTarget: ChatFocusTarget? { ChatFocusTarget.allCases.first { t in firstResponder.map { t.has($0) } ?? false } }

    /// Hands the keyboard to a place at once; false when it isn't in the panel. A place that has it keeps it as it is (its selection too).
    @discardableResult
    func focus(_ target: ChatFocusTarget) -> Bool {
        func find(_ v: NSView) -> NSView? { target.view(in: v) ?? v.subviews.lazy.compactMap(find).first }
        guard let v = contentView.flatMap(find) else { return false }
        if let r = firstResponder as? NSView, r === v || r.isDescendant(of: v) { return true }
        return makeFirstResponder(v)
    }
}

@MainActor private extension ChatFocusTarget {
    /// The view that takes the keyboard for this place, when `v` is it (or holds it).
    func view(in v: NSView) -> NSView? {
        switch self {
        case .input: return v as? QCTextView
        case .find: return (v as? NSTextField).flatMap { $0.delegate is QCFindField.Coordinator ? $0 : nil }
        case .inlinePage: return (v as? QCInlinePageView)?.live
        case .question: return v as? WaitingAnswerTextView
        case .imageViewer: return v as? QCViewerOverlay
        }
    }

    /// Whether a first responder is this place, or inside it (a text field's own editor, a view of the lightbox).
    func has(_ responder: NSResponder) -> Bool {
        var v = responder as? NSView
        while let x = v {
            if view(in: x) != nil { return self != .inlinePage || x !== responder }
            v = x.superview
        }
        return false
    }
}
