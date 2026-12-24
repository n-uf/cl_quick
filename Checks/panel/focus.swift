// Who has the keyboard in the panel (Modules/quick_ui/FocusRouter.swift): a request is served each time it is made, by the place it names.
//   (called from Checks/panel/main.swift)

import AppKit
@testable import quick_ui

@MainActor func focusChecks() {
    guard let p = panel() else { check("focus: the panel is there", false); return }
    let r = FocusRouter()
    check("focus: nothing asked, no place has a request", ChatFocusTarget.allCases.allSatisfy { !r.request(for: $0).isAsked } && r.current == nil)
    r.focus(.input)
    let first = r.request(for: .input)
    r.focus(.input)
    check("focus: asked again it is another request, for that place alone", first.isAsked && r.request(for: .input) != first && !r.request(for: .find).isAsked)
    check("focus: a request read twice is the same one", r.request(for: .input) == r.request(for: .input))

    let m = chat.model
    m.newChat(); m.field = ""
    m.turns = (1...2).map { ChatScrollRig.turn($0, lines: 3) }
    chat.open(); spin(0.4); spinQuiet(p)
    check("focus: the panel open, the field has the keyboard", m.focusRouter.current == .input && p.firstResponder is QCTextView)
    p.makeFirstResponder(nil)
    check("focus: the keyboard elsewhere is no place's", m.focusRouter.current == nil)
    m.choose(.opus); spinUntil(5) { m.focusRouter.current == .input }
    check("focus: a model picked gives it back to the field", m.focusRouter.current == .input)
    p.makeFirstResponder(nil); m.choose(.opus); spinUntil(5) { m.focusRouter.current == .input }
    check("focus: …and picked again, again", m.focusRouter.current == .input)
    m.find.open(); spinUntil(5) { m.focusRouter.current == .find }
    check("focus: ⌘F gives it to the find bar's field, made for it", m.focusRouter.current == .find)
    p.focusField(); m.find.open(); spinUntil(5) { m.focusRouter.current == .find }
    check("focus: ⌘F with the bar open takes it back there", m.focusRouter.current == .find)
    m.find.close(); spin(0.2)
    check("focus: the bar closed, the field has it", m.focusRouter.current == .input)
    m.focusRouter.focus(.question); m.focusRouter.focus(.imageViewer); m.focusRouter.focus(.inlinePage)
    check("focus: a place that isn't there takes nothing", m.focusRouter.current == .input && p.focus(.input) && !p.focus(.question))
    m.newChat(); chat.hide(); spin(0.2)
}
