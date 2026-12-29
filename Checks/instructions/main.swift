// The Custom instructions' checks that need the app (Checks/instructions.sh). Sample text only; a chat on the stand-in
// `claude` (Checks/stub-claude, under build/ only), nothing on any screen, nothing of this Mac's own written.
//   - stored with the other settings, read back, cut at 1,000 characters, an old file without the key reads as none;
//   - typing and pasting in the real text view stop at 1,000;
//   - the prompt a chat's `claude` is started with: an empty box leaves it as it was, the text comes after the fixed text
//     (web and no web);
//   - which chat takes which text: a new chat the current one, an open chat its own, and an open chat is never restarted
//     for it (same process, no "New chat" line); an empty bar takes it at once and replaces its idle `claude` silently;
//   - Remove cl_quick data… clears it everywhere it is held (the file goes to the Trash with the rest).

import AppKit
import ClaudeAuth
import SwiftUI
import cl_ui
@testable import quick_ui

CheckHome.require(app: CheckHomeApp.folders)          // the throwaway home (Checks/instructions.sh), before anything of the app
Files.readOnly = true
let app = NSApplication.shared
CheckQuiet.start()          // nothing on any screen, never the keyboard, never active (Checks/quiet.swift)
/// The user's clipboard: this suite never reads or writes it, and the last check says so.
let clipboardAtStart = NSPasteboard.general.changeCount

var failed = 0, passed = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    CheckQuiet.region(name)
    if ok { passed += 1 } else { failed += 1; print("FAIL \(name) \(detail())") }
}

// Nothing of this Mac's own: one sample profile in memory (readOnly keeps the store out of the file) on a sample folder.
let sampleFolder = ProcessInfo.processInfo.environment["QC_SAMPLE_DIR"] ?? NSTemporaryDirectory() + "cl_quick-instructions-checks-sample"
try? FileManager.default.createDirectory(atPath: sampleFolder, withIntermediateDirectories: true)
ProfileStore.shared.save([Profile(id: "main", name: "Main", folder: sampleFolder)])

let own = "Answer in Ukrainian unless I write in another language.\nPrefer tables when comparing things."
let lead = "\n\nThe user's own instructions:\n"

// MARK: what is stored

func decode(_ json: String) -> QuickChatSettings? { try? JSONDecoder().decode(QuickChatSettings.self, from: Data(json.utf8)) }
func json(_ o: [String: Any]) -> String { String(decoding: (try? JSONSerialization.data(withJSONObject: o)) ?? Data(), as: UTF8.self) }
check("stored: the box starts empty, and a file without the key reads as none",
      QuickChatSettings().instructions.isEmpty && decode("{}")?.instructions == "")
check("stored: webLinks defaults to off; missing or malformed decodes off; explicit true decodes true",
      QuickChatSettings().webLinks == false
      && decode("{}")?.webLinks == false
      && decode(#"{"webLinks":"no"}"#)?.webLinks == false
      && decode(#"{"webLinks":null}"#)?.webLinks == false
      && decode(#"{"webLinks":false}"#)?.webLinks == false
      && decode(#"{"webLinks":true}"#)?.webLinks == true)
check("stored: an old settings file keeps its other settings and reads no instructions",
      decode(#"{"webLinks":false,"blurAddresses":false}"#).map { !$0.webLinks && !$0.blurAddresses && $0.instructions.isEmpty } == true
      && decode(#"{"webLinks":true,"blurAddresses":false}"#).map { $0.webLinks && !$0.blurAddresses && $0.instructions.isEmpty } == true)
check("stored: the face is Std by default, and a file without the key, or with something that isn't a face, reads as Std",
      QuickChatSettings().face == .std
      && decode("{}")?.face == .std
      && decode(#"{"blurAddresses":false}"#).map { $0.face == .std && !$0.blurAddresses } == true
      && decode(#"{"face":"gold"}"#)?.face == .std
      && decode(#"{"face":5}"#)?.face == .std
      && decode(#"{"face":null}"#)?.face == .std)
for face in ["std", "black", "silver"] {
    var chosen = QuickChatSettings(); chosen.face = decode(json(["face": face]))?.face ?? .std
    let written = (try? JSONEncoder().encode(chosen)) ?? Data()
    check("stored: the face \(face) is written under its name and read back",
          chosen.face.rawValue == face
          && ((try? JSONSerialization.jsonObject(with: written)) as? [String: Any])?["face"] as? String == face
          && (try? JSONDecoder().decode(QuickChatSettings.self, from: written)) == chosen)
}
check("stored: the text is read as written, lines and all", decode(json(["instructions": own]))?.instructions == own)
check("stored: a wrong type is none", decode(#"{"instructions":5}"#)?.instructions == "" && decode(#"{"instructions":null}"#)?.instructions == "")
check("stored: a file edited by hand past the cap is cut to 1,000",
      decode(json(["instructions": String(repeating: "a", count: 1500)]))?.instructions.count == 1000)
var saved = QuickChatSettings(); saved.instructions = own
let enc = (try? JSONEncoder().encode(saved)) ?? Data()
check("stored: it is written under its own key and read back whole",
      ((try? JSONSerialization.jsonObject(with: enc)) as? [String: Any])?["instructions"] as? String == own
      && (try? JSONDecoder().decode(QuickChatSettings.self, from: enc)) == saved)
check("stored: for the app, not per profile (a profile holds no instructions)",
      !String(decoding: (try? JSONEncoder().encode(Profile(id: "p", name: "P", folder: "~/.claude-sample"))) ?? Data(), as: UTF8.self).contains("instructions"))
check("stored: in settings.json, inside the folder Remove… moves to the Trash",
      Files.settings.lastPathComponent == "settings.json"
      // Paths, not URLs: a URL made for a folder that is not there yet (a fresh machine, the CI runner) has no trailing
      // slash, while the one cut from the file's URL has, and the two URLs then differ for the same folder.
      && Files.settings.deletingLastPathComponent().standardizedFileURL.path == Files.folder.standardizedFileURL.path,
      "\(Files.settings.deletingLastPathComponent().standardizedFileURL.path) vs \(Files.folder.standardizedFileURL.path)")

// MARK: the box, in the real text view: the built-in part above the user's, protected; the cap on the user's part

do {
    var bound = ""                      // what the box hands to Settings, and Settings stores: the user's part only
    var spied = QuickChatInstructions.Part.custom       // the link lit (what scroll-spy hands to the page)
    func parent(web: Bool, jump: SJump? = nil) -> SInstructionsTextView {
        SInstructionsTextView(text: Binding(get: { bound }, set: { bound = $0 }), active: Binding(get: { spied }, set: { spied = $0 }), jump: jump,
                              builtIn: QuickChatCommand.fixedPrompt(web: web),
                              placeholder: "For example: “Answer in Ukrainian.”", limit: 1000, label: "Instructions",
                              ink: .white, dim: .gray)
    }
    let coord = parent(web: false).makeCoordinator()
    let (scroll, tv) = SProtectedTextView.make(delegate: coord, label: "Instructions")
    scroll.frame = NSRect(x: 0, y: 0, width: 420, height: 108)
    coord.attach(scroll, tv)
    coord.apply()
    scroll.layoutSubtreeIfNeeded()
    func whole() -> NSString { tv.string as NSString }
    func built() -> String { whole().substring(to: tv.protectedLength) }
    func user() -> String { whole().substring(from: tv.protectedLength) }
    func put(_ s: String, at range: NSRange) { tv.insertText(s, replacementRange: range) }
    let pl = tv.protectedLength, builtFirst = built()

    check("box: the built-in text (after a lock) is the box's first lines, then the hairline's line, and the user's part is empty",
          builtFirst.contains(QuickChatCommand.systemPrompt) && builtFirst.hasSuffix("\n\n") && tv.dividerLocation == pl - 1 && user().isEmpty && bound.isEmpty,
          builtFirst)
    check("box: it is one scroll view of a fixed height of about seven lines", scroll.frame.height == SInstructionsBox.height && SInstructionsBox.height >= 100 && SInstructionsBox.height <= 120)
    let lm = tv.layoutManager!
    lm.ensureLayout(for: tv.textContainer!)
    func hairlineY() -> CGFloat { lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: tv.dividerLocation), effectiveRange: nil).minY }
    func top() -> CGFloat { scroll.contentView.bounds.origin.y }
    /// Runs the main run loop until `done` holds, or `s` seconds are up.
    func spin(_ s: TimeInterval = 2, until done: () -> Bool) {
        let end = Date().addingTimeInterval(s)
        while !done(), Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
    }
    func atCustom() -> Bool { abs(top() - (hairlineY() - 4)) < 2 }
    check("box: it opens scrolled to Custom: the hairline is at the top, with the box able to scroll that far however little is written",
          hairlineY() > 20 && atCustom(), "scrolled to \(top()), the hairline is at \(hairlineY())")
    check("box: …and Custom is the part in view (its link lit)", coord.partInView == .custom && spied == .custom)
    // jump links and scroll-spy
    coord.scrollTo(.builtIn)
    check("box: Built in is at the top the moment the call returns (one step)", top() == 0 && coord.partInView == .builtIn, "\(top())")
    spin { spied == .builtIn }
    check("box: Built in scrolls to the top, and its link is the one lit", top() == 0 && coord.partInView == .builtIn && spied == .builtIn, "\(top()) \(spied)")
    coord.scrollTo(.custom)
    check("box: Custom is at the hairline the moment the call returns (one step)", atCustom(), "\(top())")
    spin { spied == .custom }
    check("box: Custom scrolls back to the hairline, and its link is lit again", atCustom() && spied == .custom, "\(top()) \(spied)")
    // part way: the link follows the middle of the view
    scroll.contentView.setBoundsOrigin(NSPoint(x: 0, y: 10)); scroll.reflectScrolledClipView(scroll.contentView)
    spin { spied == .builtIn }
    check("box: scrolling by hand lights the link of the part in view", spied == .builtIn && coord.partInView == .builtIn, "\(top()) \(spied)")
    // a link's request (a new id each time): instant, the final position right after the click, whatever Reduce Motion says
    coord.parent = parent(web: false, jump: SJump(part: .custom, id: 1)); coord.apply()
    check("box: a link's request is at its part right after the click (no animation)", atCustom(), "\(top())")
    spin { spied == .custom }
    check("box: …and the spy follows", atCustom() && spied == .custom, "\(top()) \(spied)")
    scroll.contentView.setBoundsOrigin(NSPoint(x: 0, y: 0)); scroll.reflectScrolledClipView(scroll.contentView)
    coord.apply()
    spin(0.3) { false }
    check("box: the same request is not run twice", top() == 0, "\(top())")
    coord.parent = parent(web: false, jump: SJump(part: .custom, id: 2)); coord.apply()
    check("box: …a new one is, at once", atCustom(), "\(top())")
    coord.parent = parent(web: false, jump: SJump(part: .builtIn, id: 3)); coord.apply()
    check("box: …and Built in's request goes to the top at once", top() == 0, "\(top())")
    spin { spied == .builtIn }
    check("box: …and its link is lit", spied == .builtIn, "\(spied)")
    coord.scrollTo(.custom)
    // the links' hit areas
    check("box: a jump link's hit area is at least 44 × 22 pt", SJumpLink.hit.width >= 44 && SJumpLink.hit.height >= 22)

    put("Keep it short.", at: NSRange(location: pl, length: 0))
    check("box: typing at the start of the user's part works, and the field's text is the user's part alone",
          user() == "Keep it short." && bound == "Keep it short." && built() == builtFirst, "\(user()) | \(bound)")
    // edits and pastes never change the built-in part
    put("XX", at: NSRange(location: 3, length: 0))
    put(String(repeating: "v", count: 200), at: NSRange(location: 0, length: 0))
    put("", at: NSRange(location: 0, length: 30))
    put("", at: NSRange(location: pl - 1, length: 1))
    put("z", at: NSRange(location: pl - 5, length: 5))
    check("box: edits and pastes in the built-in part, and a backspace at the start of the user's, change nothing",
          built() == builtFirst && user() == "Keep it short." && bound == "Keep it short.", "\(built().prefix(40)) | \(user())")
    put("New.", at: NSRange(location: 0, length: whole().length))
    check("box: select all and type replaces the user's part only", built() == builtFirst && user() == "New." && bound == "New.", user())
    put("", at: NSRange(location: 0, length: whole().length))
    check("box: select all and delete clears the user's part only", built() == builtFirst && user().isEmpty && bound.isEmpty)
    // the caret and selections
    tv.setSelectedRange(NSRange(location: 2, length: 0))
    check("box: the caret can't be put in the built-in part", tv.selectedRange() == NSRange(location: pl, length: 0), "\(tv.selectedRange())")
    tv.setSelectedRange(NSRange(location: 0, length: 20))
    check("box: a selection over the built-in part (to copy it) is allowed", tv.selectedRange() == NSRange(location: 0, length: 20), "\(tv.selectedRange())")
    // the cap counts the user's part alone, a paste included
    put(String(repeating: "x", count: 900), at: NSRange(location: pl, length: 0))
    put(String(repeating: "p", count: 500), at: NSRange(location: pl + 900, length: 0))
    check("box: a paste past 1,000 of the user's part gives what fits (the built-in part isn't counted)",
          user().count == 1000 && user().hasSuffix(String(repeating: "p", count: 100)) && bound == user() && whole().length > 1000 && built() == builtFirst, "\(user().count)")
    put("a", at: NSRange(location: whole().length, length: 0))
    check("box: a key typed in a full box does nothing", user().count == 1000 && !user().hasSuffix("a"))
    put(String(repeating: "q", count: 40), at: NSRange(location: pl, length: 0))
    check("box: a paste into a full box does nothing", user().count == 1000 && !user().contains("q") && built() == builtFirst)
    put(String(repeating: "r", count: 30), at: NSRange(location: pl, length: 10))
    check("box: a paste over a selection takes the room the selection frees", user().count == 1000 && user().hasPrefix(String(repeating: "r", count: 10) + "x"), String(user().prefix(14)))
    put("", at: NSRange(location: pl, length: 50))
    put("b", at: NSRange(location: pl + 950, length: 0))
    check("box: deleting works in a full box, and typing then works again, one character at a time up to the limit", user().count == 951 && bound.hasSuffix("b"))
    put("", at: NSRange(location: 0, length: whole().length))
    put(String(repeating: "z", count: 5000), at: NSRange(location: pl, length: 0))
    check("box: a long paste into an empty box is cut to 1,000", user().count == 1000 && bound.count == 1000 && built() == builtFirst)
    // what is stored holds only the user's text
    let st = SettingsState()
    st.settings.instructions = QuickChatInstructions.clamp(bound)
    let stored = String(decoding: (try? JSONEncoder().encode(st.settings)) ?? Data(), as: UTF8.self)
    check("box: the stored setting holds the user's text only, never the built-in part",
          st.settings.instructions == bound && !stored.contains("Built in") && !stored.contains("Yours") && !stored.contains(QuickChatCommand.systemPrompt)
          && !stored.contains("floating chat window"))
    // Links and search swaps the built-in part live; the user's text and the rules stay
    put("", at: NSRange(location: 0, length: whole().length))
    put("My text.", at: NSRange(location: pl, length: 0))
    coord.parent = parent(web: true)
    coord.apply()
    check("box: Links and search swaps the built-in text live: the web one, the user's text where it was",
          built().contains(QuickChatCommand.webSystemPrompt) && !built().contains("You have no tools here.") && user() == "My text." && bound == "My text.", built())
    let pl2 = tv.protectedLength, builtWeb = built()
    check("box: …and the swap doesn't count as the user's text", pl2 != pl && bound == "My text.")
    put("YY", at: NSRange(location: 4, length: 0))
    put("!", at: NSRange(location: pl2, length: 0))
    check("box: …the new built-in part is protected too, and typing still goes into the user's part", built() == builtWeb && user() == "!My text.", "\(user())")
    coord.parent = parent(web: false)
    coord.apply()
    check("box: …and back to the no-web text", built() == builtFirst && user() == "!My text.")
    // a change from outside (the text cleared) reaches the box
    bound = ""
    coord.apply()
    check("box: a text cleared from outside empties the user's part and leaves the built-in part", user().isEmpty && built() == builtFirst)
    // the same through Settings' own binding: whatever gets to the stored text is within the cap
    st.settings.instructions = QuickChatInstructions.clamp(String(repeating: "m", count: 2000))
    check("cap: the stored text never goes past 1,000", st.settings.instructions.count == 1000)
}

// MARK: the chat on the stand-in `claude`

struct Fix {
    let m: QuickChatModel
    let dir: URL
    let argsFile: String
    /// The stand-in's process id (it writes it when it starts; a restarted chat has another).
    var pid: String {
        ((try? String(contentsOfFile: argsFile, encoding: .utf8)) ?? "").split(separator: "\n").first { $0.hasPrefix("PID ") }.map { String($0.dropFirst(4)) } ?? ""
    }
    /// The system prompt the stand-in was started with (its argument after --system-prompt).
    var prompt: String? {
        let r = (try? String(contentsOfFile: argsFile, encoding: .utf8)) ?? ""
        guard let a = r.range(of: "ARG [--system-prompt]\nARG [") else { return nil }
        guard let b = r.range(of: "]\nARG [--", range: a.upperBound..<r.endIndex) else { return nil }
        return String(r[a.upperBound..<b.lowerBound])
    }
    func answered(_ n: Int) {
        let end = Date().addingTimeInterval(40)
        while !(m.turns.count == n && m.turns.last?.phase == .done), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        CheckQuiet.verify("after an answer")
    }
    func say(_ text: String, answers n: Int) { m.field = text; m.send(); answered(n) }
    func waitFor(_ s: TimeInterval = 20, _ f: () -> Bool) {
        let end = Date().addingTimeInterval(s)
        while !f(), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.03)) }
    }
}
func signedInFolder(_ folder: URL, uuid: String, email: String) {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? Data(#"{"oauthAccount":{"accountUuid":"\#(uuid)","emailAddress":"\#(email)"}}"#.utf8).write(to: folder.appendingPathComponent(".claude.json"))
}
func fixture(_ name: String) -> Fix {
    let stub = ProcessInfo.processInfo.environment["QC_STUB_PATH"] ?? ""
    let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("ins-" + name)
    try? FileManager.default.removeItem(at: dir)
    try? FileManager.default.createDirectory(at: dir.appendingPathComponent("work"), withIntermediateDirectories: true)
    let argsFile = dir.appendingPathComponent("args.txt").path
    try? "mode=ok\nargs=\(argsFile)\n".write(to: dir.appendingPathComponent("stub.conf"), atomically: true, encoding: .utf8)
    let m = QuickChatModel()
    var tg = QuickChatTarget(Profile(id: name, name: "Main", folder: dir.appendingPathComponent("folder").path))
    tg.workFolder = dir.appendingPathComponent("work").path
    tg.account = AccountKey(account: "u-\(name)"); tg.email = "alex@example.com"
    signedInFolder(dir.appendingPathComponent("folder"), uuid: "u-\(name)", email: "alex@example.com")
    m.target = tg
    m.resolveClaude = { $0(stub) }
    m.freshTarget = { _, done in done(tg) }
    return Fix(m: m, dir: dir, argsFile: argsFile)
}
func settings(_ text: String, web: Bool) -> QuickChatSettings { var s = QuickChatSettings(); s.instructions = text; s.webLinks = web; return s }

// an empty box leaves the prompt as it was, web and no web
do {
    let f = fixture("empty"), m = f.m
    m.defaults = { settings("", web: false) }; m.newChat()
    f.say("hi", answers: 1)
    check("chat: an empty box starts claude with the fixed text alone (no web)", f.prompt == QuickChatCommand.systemPrompt, f.prompt ?? "nil")
    m.defaults = { settings("  \n ", web: true) }; m.newChat()
    f.say("hi", answers: 1)
    check("chat: a box of blanks adds nothing either (web)", f.prompt == QuickChatCommand.webSystemPrompt, f.prompt ?? "nil")
    m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
}

// the text comes after the fixed text, web and no web
do {
    let f = fixture("after"), m = f.m
    m.defaults = { settings(own, web: false) }; m.newChat()
    f.say("hi", answers: 1)
    check("chat: the text follows the fixed text, lead-in between (no web)", f.prompt == QuickChatCommand.systemPrompt + lead + own, f.prompt ?? "nil")
    m.defaults = { settings("\n" + own + "\n", web: true) }; m.newChat()
    f.say("hi", answers: 1)
    check("chat: the text follows the web text, trimmed (web)", f.prompt == QuickChatCommand.webSystemPrompt + lead + own, f.prompt ?? "nil")
    m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
}

// which chat takes which text
do {
    let f = fixture("keeps"), m = f.m
    m.defaults = { settings(own, web: false) }; m.newChat()
    check("chat: a new chat takes the current text", m.instructions == own)
    f.say("first", answers: 1)
    let pid = f.pid
    check("chat: the chat started with that text", !pid.isEmpty && f.prompt == QuickChatCommand.systemPrompt + lead + own)
    // the text changes in Settings while the chat is open
    m.defaults = { settings("Keep it short.", web: false) }; m.instructionsSettingChanged("Keep it short.")
    check("chat: an open chat keeps the text it started with", m.instructions == own, m.instructions)
    f.say("second", answers: 2)
    check("chat: …and is not restarted for it: the same claude answers, with no \"New chat\" line",
          f.pid == pid && m.turns.count == 2 && m.accountNote == nil && f.prompt == QuickChatCommand.systemPrompt + lead + own,
          "\(f.pid) \(pid) \(m.turns.count) \(String(describing: m.accountNote))")
    m.defaults = { settings("", web: false) }; m.instructionsSettingChanged("")
    f.say("third", answers: 3)
    check("chat: …not even when the box is emptied", f.pid == pid && m.turns.count == 3 && m.instructions == own)
    // a new chat takes what is there now
    m.defaults = { settings("Keep it short.", web: false) }
    m.newChat()
    check("chat: a new chat takes the text as it is now", m.instructions == "Keep it short." && m.turns.isEmpty)
    f.say("fourth", answers: 1)
    check("chat: …and its claude is started with it, a new process",
          f.pid != pid && f.prompt == QuickChatCommand.systemPrompt + lead + "Keep it short.", "\(f.pid) \(pid) \(f.prompt ?? "nil")")
    m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
}

// an empty bar (no chat on screen) takes the text at once; the claude it had warm is replaced, silently
do {
    let f = fixture("bar"), m = f.m
    m.defaults = { settings("Old text.", web: false) }; m.newChat()
    m.warm()
    f.waitFor { !f.pid.isEmpty }
    let warm = f.pid
    check("bar: a claude is warm for the empty bar, with the old text", !warm.isEmpty && f.prompt == QuickChatCommand.systemPrompt + lead + "Old text.", f.prompt ?? "nil")
    m.defaults = { settings(own, web: false) }; m.instructionsSettingChanged(own)
    check("bar: an empty bar takes a changed text at once", m.instructions == own)
    f.say("hello", answers: 1)
    check("bar: …its warm claude is replaced by one with the new text, and nothing says so (no chat was lost)",
          f.pid != warm && f.prompt == QuickChatCommand.systemPrompt + lead + own && m.accountNote == nil, "\(f.pid) \(warm) \(f.prompt ?? "nil")")
    m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
}

// MARK: Settings saves as it is typed; Remove… clears it

do {
    let chat = QuickChat.shared
    chat.model.defaults = { chat.settings }
    let st = SettingsState()
    st.settings.instructions = "Keep it short."
    st.save()
    check("save: a change in the box reaches the app's settings as it is made (no Save key)",
          chat.settings.instructions == "Keep it short." && chat.model.instructions == "Keep it short.", chat.settings.instructions)
    st.settings.instructions = "Keep it short and plain."
    st.save()
    check("save: …key after key", chat.settings.instructions == "Keep it short and plain." && chat.model.instructions == "Keep it short and plain.")
    chat.closeForRemoval()
    check("Remove…: the app's settings and the chat hold none afterwards", chat.settings.instructions.isEmpty && chat.model.instructions.isEmpty,
          "\(chat.settings.instructions) | \(chat.model.instructions)")
    st.dataRemoved()
    check("Remove…: the settings window's own copy is cleared too (and nothing is saved on the way)",
          st.settings.instructions.isEmpty && chat.settings.instructions.isEmpty)
    check("Remove…: a new chat afterwards starts with the fixed text alone",
          QuickChatCommand(claude: "/opt/sample/bin/claude", configDir: sampleFolder, isDefaultDir: false, workFolder: sampleFolder, model: "haiku",
                           instructions: chat.model.instructions).prompt == QuickChatCommand.systemPrompt)
}

// MARK: the box's other ways in: transformations, undo and redo, paste, the Edit keys, the user's own scrolling

do {
    var bound = ""
    var spied = QuickChatInstructions.Part.custom
    // each box sits in a window of its own that is never shown (a text view has an undo manager only in a window)
    var windows: [NSWindow] = []
    func fixture() -> (coord: SInstructionsTextView.Coordinator, scroll: SScrollView, tv: SProtectedTextView, win: SettingsNSWindow) {
        let parent = SInstructionsTextView(text: Binding(get: { bound }, set: { bound = $0 }), active: Binding(get: { spied }, set: { spied = $0 }),
                                           jump: nil, builtIn: QuickChatCommand.fixedPrompt(web: false), placeholder: "Example", limit: 1000,
                                           label: "Instructions", ink: .white, dim: .gray)
        let coord = parent.makeCoordinator()
        let (scroll, tv) = SProtectedTextView.make(delegate: coord, label: "Instructions")
        let win = SettingsNSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 108), styleMask: [.titled], backing: .buffered, defer: true)
        win.isReleasedWhenClosed = false
        win.editAction = QCEditKeys.action(for:)          // (as SettingsWindow.show gives it)
        windows.append(win)
        win.contentView = scroll
        scroll.frame = NSRect(x: 0, y: 0, width: 420, height: 108)
        coord.attach(scroll, tv)
        coord.apply()
        scroll.layoutSubtreeIfNeeded()
        return (coord, scroll, tv, win)
    }
    func spin(_ s: TimeInterval = 2, until done: () -> Bool) {
        let end = Date().addingTimeInterval(s)
        while !done(), Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
    }
    let (coord, scroll, tv, _) = fixture()
    func whole() -> NSString { tv.string as NSString }
    func built() -> String { whole().substring(to: tv.protectedLength) }
    func user() -> String { whole().substring(from: tv.protectedLength) }
    func put(_ s: String, at range: NSRange) { tv.insertText(s, replacementRange: range) }
    func selectAll() { tv.setSelectedRange(NSRange(location: 0, length: whole().length)) }
    let pl = tv.protectedLength, builtFirst = built()

    // what an edit may change (rangesForUserTextChange): cut to the user's part
    put("Mine", at: NSRange(location: pl, length: 0))
    selectAll()
    check("clip: select all offers the user's part alone", tv.rangesForUserTextChange == [NSValue(range: NSRange(location: pl, length: 4))], "\(String(describing: tv.rangesForUserTextChange))")
    tv.setSelectedRange(NSRange(location: 3, length: 12))
    check("clip: a selection inside the built-in part offers nothing", tv.rangesForUserTextChange == nil, "\(String(describing: tv.rangesForUserTextChange))")
    tv.setSelectedRange(NSRange(location: pl - 5, length: 8))
    check("clip: a selection reaching into the user's part offers the part of it that is there", tv.rangesForUserTextChange == [NSValue(range: NSRange(location: pl, length: 3))])
    tv.setSelectedRange(NSRange(location: pl + 2, length: 0))
    check("clip: a caret in the user's part is as it is", tv.rangesForUserTextChange == [NSValue(range: NSRange(location: pl + 2, length: 0))])

    // transformations over a select-all (right-click ▸ Transformations): the built-in text is never carried into the user's
    selectAll(); tv.uppercaseWord(nil)
    check("transform: Make Upper Case after select all changes the user's part only", built() == builtFirst && user() == "MINE" && bound == "MINE", "\(user()) | \(bound)")
    selectAll(); tv.lowercaseWord(nil)
    check("transform: Make Lower Case", built() == builtFirst && user() == "mine" && bound == "mine", "\(user()) | \(bound)")
    selectAll(); tv.capitalizeWord(nil)
    check("transform: Capitalize", built() == builtFirst && user() == "Mine" && bound == "Mine", "\(user()) | \(bound)")
    check("transform: what is stored is the user's text, with none of the built-in text in it", !bound.contains("floating chat window") && !bound.contains("You are Claude"))

    // undo and redo reach the page
    guard let um = tv.undoManager else { check("undo: the box has an undo manager", false); exit(1) }
    um.groupsByEvent = false
    um.removeAllActions()
    selectAll()
    um.beginUndoGrouping(); put("", at: NSRange(location: 0, length: whole().length)); um.endUndoGrouping()
    um.beginUndoGrouping(); put("mine", at: NSRange(location: pl, length: 0)); um.endUndoGrouping()
    um.beginUndoGrouping(); put("x", at: NSRange(location: pl + 4, length: 0)); um.endUndoGrouping()
    check("undo: typed text is on the page", user() == "minex" && bound == "minex", "\(user()) | \(bound)")
    um.undo()
    check("undo: undo takes the typed key off the box and off the page (the stored text, the counter)", user() == "mine" && bound == "mine" && built() == builtFirst, "\(user()) | \(bound)")
    um.redo()
    check("undo: redo puts it back, on the page too", user() == "minex" && bound == "minex" && built() == builtFirst, "\(user()) | \(bound)")
    um.undo(); um.undo()
    check("undo: undoing the typing leaves the user's part empty and the built-in part whole", user().isEmpty && bound.isEmpty && built() == builtFirst, "\(user()) | \(bound)")
    check("undo: undo never reaches into the built-in part", !um.canUndo || { um.undo(); return built() == builtFirst }())
    um.groupsByEvent = true      // as in the app: an edit outside a group opens one
    // an outside clear leaves nothing to undo (and an undo then can't act on text that is gone)
    um.beginUndoGrouping(); put("abc", at: NSRange(location: pl, length: 0)); um.endUndoGrouping()
    bound = ""
    coord.apply()
    check("undo: a text cleared from outside empties the box and leaves no undo to reach it", user().isEmpty && !um.canUndo && !um.canRedo)
    um.undo()
    check("undo: …and an undo then does nothing (no exception)", user().isEmpty && built() == builtFirst)

    // paste: the real path (paste: reads the pasteboard and inserts through the same checks); a private pasteboard here
    let pb = NSPasteboard(name: NSPasteboard.Name("cl-quick-instructions-check-\(ProcessInfo.processInfo.processIdentifier)"))
    pb.clearContents(); pb.setString(String(repeating: "p", count: 5000), forType: .string)
    tv.setSelectedRange(NSRange(location: pl, length: 0))
    let pasted = tv.readSelection(from: pb, type: .string)
    check("paste: a long paste at the user's start is cut to 1,000 of the user's part", pasted && user().count == 1000 && bound.count == 1000 && built() == builtFirst, "\(pasted) \(user().count)")
    selectAll(); _ = tv.readSelection(from: pb, type: .string)
    check("paste: a paste over a select-all replaces the user's part only", user().count == 1000 && built() == builtFirst && !bound.contains("Claude"))
    tv.setSelectedRange(NSRange(location: 4, length: 0))
    pb.clearContents(); pb.setString("zz", forType: .string)
    _ = tv.readSelection(from: pb, type: .string)
    check("paste: with the caret put in the built-in part, the paste is refused or lands in the user's part, never in the built-in text",
          built() == builtFirst && (user().count == 1000), "\(user().count)")
    pb.releaseGlobally()

    // the Edit keys in the settings window (the app has no Edit menu): they reach the box
    func key(_ ch: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags, window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                         characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!
    }
    let (coord2, scroll2, tv2, win) = fixture()
    _ = scroll2
    win.makeFirstResponder(tv2)
    bound = ""; coord2.apply()
    let sels: [(String, UInt16, NSEvent.ModifierFlags, Selector?)] = [("x", 7, [.command], #selector(NSText.cut(_:))), ("c", 8, [.command], #selector(NSText.copy(_:))),
        ("v", 9, [.command], #selector(NSText.paste(_:))), ("a", 0, [.command], #selector(NSText.selectAll(_:))), ("z", 6, [.command], Selector(("undo:"))),
        ("z", 6, [.command, .shift], Selector(("redo:"))), ("v", 9, [.command, .option], nil), ("v", 9, [.command, .control], nil), ("v", 9, [], nil),
        ("c", 8, [.command, .shift], nil), ("q", 12, [.command], nil)]
    check("keys: ⌘X ⌘C ⌘V ⌘A ⌘Z and ⇧⌘Z stand for cut, copy, paste, select all, undo and redo; no other key does",
          sels.allSatisfy { QCEditKeys.action(for: key($0.0, $0.1, $0.2, window: win)) == $0.3 })
    tv2.insertText("hello", replacementRange: NSRange(location: tv2.protectedLength, length: 0))
    check("keys: the box is the window's first responder", win.firstResponder === tv2)
    let didA = win.performKeyEquivalent(with: key("a", 0, [.command], window: win))
    check("keys: ⌘A in the settings window selects all of the box", didA && tv2.selectedRange() == NSRange(location: 0, length: (tv2.string as NSString).length), "\(didA) \(tv2.selectedRange())")
    let um2 = tv2.undoManager!
    um2.groupsByEvent = false; um2.removeAllActions()
    tv2.setSelectedRange(NSRange(location: (tv2.string as NSString).length, length: 0))
    um2.beginUndoGrouping(); tv2.insertText("!", replacementRange: NSRange(location: (tv2.string as NSString).length, length: 0)); um2.endUndoGrouping()
    let didZ = win.performKeyEquivalent(with: key("z", 6, [.command], window: win))
    check("keys: ⌘Z in the settings window undoes the last typing, and the page follows", didZ && bound == "hello", "\(didZ) \(bound)")
    let didR = win.performKeyEquivalent(with: key("z", 6, [.command, .shift], window: win))
    check("keys: ⇧⌘Z redoes it", didR && bound == "hello!", "\(didR) \(bound)")
    check("keys: a key that is no edit key is left alone", !win.performKeyEquivalent(with: key("q", 12, [], window: win)))

    // scrolled by the user (the wheel): the box is not put back on Custom when it is resized afterwards
    bound = ""
    let (coord3, scroll3, tv3, _) = fixture()
    _ = coord3; _ = tv3
    scroll3.contentView.setBoundsOrigin(NSPoint(x: 0, y: 0)); scroll3.reflectScrolledClipView(scroll3.contentView)
    if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0), let ev = NSEvent(cgEvent: cg) {
        scroll3.scrollWheel(with: ev)
    } else { check("wheel: a scroll event can be made", false) }
    scroll3.setFrameSize(NSSize(width: 380, height: 108))
    spin(0.5) { false }
    let (_, scroll4, _, _) = fixture()
    let custom = scroll4.contentView.bounds.origin.y
    check("wheel: after the user scrolled, a resize doesn't snap the box back to Custom", custom > 30 && scroll3.contentView.bounds.origin.y < custom - 10,
          "\(scroll3.contentView.bounds.origin.y) against Custom at \(custom)")
    let y4 = custom
    scroll4.setFrameSize(NSSize(width: 380, height: 108))
    spin(0.3) { false }
    check("wheel: untouched, it stays on Custom through a resize", y4 > 20 && scroll4.contentView.bounds.origin.y > 20, "\(y4) \(scroll4.contentView.bounds.origin.y)")
    _ = scroll; _ = coord; _ = spin
}

// the track keeps the tray's height on a profile's page, and is not there to be reached
do {
    func tray(_ page: SettingsPage) -> NSSize {
        let host = NSHostingView(rootView: SettingsTiles(profiles: [.init(id: "main", name: "Main", sub: "default · alex@example.com", lamp: .ok)], page: page).face(.std))
        return host.fittingSize
    }
    check("tabs: the tray is as tall on a profile's page as on General's (the track's room is kept)", tray(.general).height == tray(.profile("main")).height,
          "\(tray(.general)) \(tray(.profile("main")))")
    check("tabs: the track is 26 pt high", SettingsTiles.trackHeight == 26)
}

// a profile disabled: its tile and its page (Checks/instructions/profileoff.swift)
MainActor.assumeIsolated { profileOffPageChecks() }

// General ▸ APP | CHAT | SPEECH: the state, the pages Settings opens on, the track's metrics
do {
    let st = SettingsState()
    check("tabs: General opens on APP", st.page == .general && st.generalTab == .app)
    check("tabs: the track reads APP | CHAT | SPEECH, in that order", GeneralTab.allCases.map(\.title) == ["App", "Chat", "Speech"], "\(GeneralTab.allCases.map(\.title))")
    // picking a segment is setting the track's binding: the state follows, and is remembered
    let pick = Binding(get: { st.generalTab }, set: { st.generalTab = $0 })
    pick.wrappedValue = .chat
    check("tabs: picking CHAT selects it, and it is remembered across pages", st.generalTab == .chat)
    // (Add an account… starts a sign-in: no claude is found, so none starts, and nothing is said in an alert)
    let keepFind = AccountSwitcher.shared.findClaude, keepTell = AccountSwitcher.tell
    AccountSwitcher.shared.findClaude = { nil }; AccountSwitcher.tell = { _ in }
    st.open(profile: "main", addAccount: true)
    check("tabs: Add an account… still lands on the profile's page, on the sub-page last shown", st.page == .profile("main") && st.generalTab == .chat)
    AccountSwitcher.shared.drop("main"); AccountSwitcher.shared.stop(folder: sampleFolder)      // nothing may start after this
    AccountSwitcher.shared.findClaude = keepFind; AccountSwitcher.tell = keepTell
    st.open(profile: SettingsWindow.addPage)
    check("tabs: Add a profile still lands on its page", st.page == .add)
    st.open(profile: nil)
    check("tabs: no profile lands on General, on the sub-page last shown", st.page == .general && st.generalTab == .chat)
    st.open(profile: nil, firstProfile: "main", firstRun: true)
    check("tabs: the first run lands on the first profile", st.page == .profile("main"))
    st.generalTab = .app; st.recording = .some(nil); st.generalTab = .chat
    check("tabs: leaving APP ends a shortcut recording", st.recording == nil)
    st.generalTab = .app; st.recording = .some(nil); st.generalTab = .speech
    check("tabs: leaving APP for SPEECH ends a shortcut recording too", st.recording == nil && st.generalTab == .speech)
    // the track as cl_audit's Card style selector draws it (compact PillPicker), at the sizes the operator set
    let w = PillPicker<GeneralTab>.equalWidth(GeneralTab.allCases.map(\.title), size: SettingsTiles.tabSize, padding: 16)
    let one = PillPicker<GeneralTab>.equalWidth(["SPEECH"], size: SettingsTiles.tabSize, padding: 16)
    check("tabs: label 10.5 pt; the segments are all one width: the widest label plus 16 pt each side", SettingsTiles.tabSize >= 10.5 && SettingsTiles.tabSize <= 11
          && w >= one && w - one < 16, "\(w) \(one)")
}

// the window's height: the three sub-pages (and a profile's) are no taller than General was at eaed019. Drawn as cl_quick_render
// draws them (--render-settings, Tools/render/SettingsPictures.swift): the picture is 2 pixels to the point, the old General 666 pt (its render, 1332 px).
if #available(macOS 14, *) {
    let oldGeneralHeight: CGFloat = 666
    let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("ins-renders")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var heights: [String: CGFloat] = [:]
    // ("profile" is the real page, with its API key card (the compact row while there is no key); "profile-nocard" is the page as it
    // was before the key, the page the 666 pt rule was set on)
    let pages = ["general", "profile-nocard", "profile-disabled-nocard", "chat-custom", "chat-builtin", "chat-limit", "chat-noweb", "speech", "speech-voice-off", "speech-voice-ru",
                 "speech-voice-mic", "speech-voice-none", "speech-voice-uk", "speech-voice-gb", "speech-voice-uk-narrow", "speech-voice-gb-narrow"]
    for page in pages {
        let path = dir.appendingPathComponent(page + ".png").path
        MainActor.assumeIsolated { SettingsRender.write(to: path, page: page) }
        if let rep = NSBitmapImageRep(data: (try? Data(contentsOf: URL(fileURLWithPath: path))) ?? Data()) { heights[page] = CGFloat(rep.pixelsHigh) / 2 }
    }
    // (a profile's page too: the track's row, which every page keeps, is paid for by that page's tighter spacing)
    let subPages = pages.compactMap { heights[$0] }
    check("height: APP, CHAT (scrolled to Custom or to Built in, at the limit, Links and search off), SPEECH (the Voice input row with its second line or two, a fixed voice language with its pop-up and note) and a profile's page are each no taller than General's 666 pt",
          heights.count == pages.count && subPages.count == pages.count && subPages.allSatisfy { $0 <= oldGeneralHeight }, "\(heights)")
    // (the pop-up sits on the engine line, so the page is as tall as it was: the numbers, for the record)
    print("NOTE heights (pt): \(heights.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))")
    check("height: what is typed never changes it: CHAT is as tall with no text, with some and at the limit, and with the other built-in text",
          Set(["chat-custom", "chat-builtin", "chat-limit", "chat-noweb"].compactMap { heights[$0] }).count == 1, "\(heights)")
    // a face changes colours only: each page is as tall in Black and Silver, and with Increase contrast, as in Std
    var faced: [String: CGFloat] = [:]
    let facedPages = ["general", "chat-custom", "speech", "profile-nocard"]
    let faces = ["-black", "-silver", "-contrast", "-silver-contrast"]
    for page in facedPages {
        for face in faces {
            let path = dir.appendingPathComponent(page + face + ".png").path
            MainActor.assumeIsolated { SettingsRender.write(to: path, page: page + face) }
            if let rep = NSBitmapImageRep(data: (try? Data(contentsOf: URL(fileURLWithPath: path))) ?? Data()) { faced[page + face] = CGFloat(rep.pixelsHigh) / 2 }
        }
    }
    check("height: a face moves nothing: each page is as tall in Black, Silver and with Increase contrast as in Std",
          facedPages.allSatisfy { page in heights[page] != nil && faces.allSatisfy { faced[page + $0] == heights[page] } }, "\(faced) \(heights)")
    // a profile's page with the API key card (none yet, a paste that wasn't a key, a key that works, one not yet used, one that
    // didn't work; the last two at the window's least width): each draws, and the card makes the page taller than the page
    // without it (the window scrolls, as General's long pages do; the 666 pt rule above is for the page without a key's card)
    var keyHeights: [String: CGFloat] = [:]
    // the real page, with the card as it is with no key: it grows by the compact row only (a page with nothing else changed)
    do {
        let path = dir.appendingPathComponent("profile.png").path
        MainActor.assumeIsolated { SettingsRender.write(to: path, page: "profile") }
        if let rep = NSBitmapImageRep(data: (try? Data(contentsOf: URL(fileURLWithPath: path))) ?? Data()) { heights["profile"] = CGFloat(rep.pixelsHigh) / 2 }
        let real = heights["profile"] ?? .infinity, bare = heights["profile-nocard"] ?? 0
        check("height: the real profile page (two accounts, the compact API key row with no key) is the page without the card plus the row, at most 70 pt",
              real > bare && real - bare <= 70, "\(real) \(bare)")
        print("NOTE profile page: \(real) pt with the compact API key row, \(bare) pt without (General's rule: \(oldGeneralHeight) pt)")
    }
    let keyPages = ["accounts-one", "api-key", "api-key-narrow", "api-key-open", "api-key-open-narrow", "api-key-refused", "api-key-set", "api-key-always",
                    "api-key-failed", "api-key-set-narrow", "api-key-failed-narrow", "api-key-remove-failed"]
    for page in keyPages {
        let path = dir.appendingPathComponent(page + ".png").path
        MainActor.assumeIsolated { SettingsRender.write(to: path, page: page) }
        if let rep = NSBitmapImageRep(data: (try? Data(contentsOf: URL(fileURLWithPath: path))) ?? Data()) { keyHeights[page] = CGFloat(rep.pixelsHigh) / 2 }
    }
    // (accounts-one is the same one-account page with no card at all: the baseline for what each state of the card adds)
    let base = keyHeights["accounts-one"] ?? .infinity
    check("api key card: every state draws; with no key it is one compact row, and only a profile with a key (or the paste field open) is taller than that",
          keyHeights.count == keyPages.count && keyHeights["api-key"] ?? 0 > base
          && ["api-key-open", "api-key-refused", "api-key-set", "api-key-always", "api-key-failed"].allSatisfy { (keyHeights[$0] ?? 0) > (keyHeights["api-key"] ?? .infinity) }
          && keyHeights["api-key-set"] ?? 0 > keyHeights["api-key-open"] ?? .infinity, "\(keyHeights)")
    // the compact row adds what one row of the card does: a title, one short line and the key (about 50 pt with its card's padding)
    check("api key card: the row with no key adds at most 70 pt to the page (the page without a card is the baseline)",
          (keyHeights["api-key"] ?? .infinity) - base <= 70, "\((keyHeights["api-key"] ?? 0) - base) pt")
    // nothing is cut off at the window's least width: every line wraps and grows its card (a clipped one would leave the page as
    // tall as the wide one), and the row with no key is no more than one extra line taller there
    check("api key card: at the least width each state wraps rather than cuts: no page is shorter than its wide twin, and the compact row grows by at most two lines",
          (keyHeights["api-key-narrow"] ?? 0) >= (keyHeights["api-key"] ?? .infinity) && (keyHeights["api-key-narrow"] ?? .infinity) - (keyHeights["api-key"] ?? 0) <= 30
          && (keyHeights["api-key-open-narrow"] ?? 0) >= (keyHeights["api-key-open"] ?? .infinity)
          && (keyHeights["api-key-set-narrow"] ?? 0) >= (keyHeights["api-key-set"] ?? .infinity)
          && (keyHeights["api-key-failed-narrow"] ?? 0) >= (keyHeights["api-key-failed"] ?? .infinity), "\(keyHeights)")
    check("api key card: a key that couldn't be removed says so, on a line of its own, so its page is taller than the same page without it",
          (keyHeights["api-key-remove-failed"] ?? 0) > (keyHeights["api-key-set"] ?? .infinity), "\(keyHeights["api-key-remove-failed"] ?? 0) \(keyHeights["api-key-set"] ?? 0)")
    print("NOTE heights with the API key card (pt): \(keyHeights.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))")
    try? FileManager.default.removeItem(at: dir)
}

// MARK: monotonic web-tool session taint (WebToolPolicy + QuickChatModel + composer paste + stub-claude)

do {
    // 1x1 valid PNG in memory (for image/screenshot attachment & pasteboard checks; never writes to disk)
    let samplePNG: Data = {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.setColor(NSColor(calibratedRed: 1, green: 0, blue: 0, alpha: 1), atX: 0, y: 0)
        return rep.representation(using: .png, properties: [:])!
    }()
    func sampleImage(name: String? = nil) -> QCImage {
        let img = QCImage(payload: QuickChatImageData(mediaType: "image/png", data: samplePNG),
                          thumbnail: NSImage(size: NSSize(width: 1, height: 1)), pixels: CGSize(width: 1, height: 1))
        img.name = name
        return img
    }
    func sampleFile(name: String = "notes.txt", text: String = "local context") -> QCFile {
        QCFile(name: name, style: .text, payload: QuickChatDocumentData(title: name, source: .text(text)),
               pages: nil, size: text.utf8.count, detail: "\(text.utf8.count) B")
    }

    // Pure WebToolPolicy truth table & multiline detection
    check("taint policy: effectiveWeb truth table (requested && !hasLocalContext)",
          WebToolPolicy.effectiveWeb(requested: false, hasLocalContext: false) == false
          && WebToolPolicy.effectiveWeb(requested: true, hasLocalContext: false) == true
          && WebToolPolicy.effectiveWeb(requested: false, hasLocalContext: true) == false
          && WebToolPolicy.effectiveWeb(requested: true, hasLocalContext: true) == false)
    let lineBreaks = ["\n", "\r", "\r\n", "\u{0B}", "\u{0C}", "\u{85}", "\u{2028}", "\u{2029}"]
    check("taint policy: a line break of any kind between two lines is a multi-line paste; a single line isn't",
          !WebToolPolicy.isMultilinePaste("") && !WebToolPolicy.isMultilinePaste("https://example.com/page") && !WebToolPolicy.isMultilinePaste("a\tb c")
          && lineBreaks.allSatisfy { WebToolPolicy.isMultilinePaste("line1\($0)line2") && WebToolPolicy.isMultilinePaste("\($0)line2") },
          "\(lineBreaks.map { WebToolPolicy.isMultilinePaste("line1\($0)line2") })")
    check("taint policy: one line break at the very end is still a single line (a copied cell or link); a second one, or one before it, is not",
          lineBreaks.allSatisfy { !WebToolPolicy.isMultilinePaste("https://example.com/page\($0)") && !WebToolPolicy.isMultilinePaste($0) }
          && lineBreaks.allSatisfy { WebToolPolicy.isMultilinePaste("cell\($0)\($0)") && WebToolPolicy.isMultilinePaste("a\($0)b\($0)") },
          "\(lineBreaks.map { WebToolPolicy.isMultilinePaste("cell\($0)") })")
    check("taint recall: a repeat left out of the recall keeps its mark, and each message has its own",
          QCRecall.start(["a", "a", "", "b", "c"], localContext: [true, false, true, false, true])
          == QCRecall(messages: ["a", "b", "c"], hadLocalContext: [true, false, true], index: 2)
          && QCRecall.start(["a", "b"])?.hadLocalContext == [false, false])

    // Property-based test over 400 deterministic generated event sequences (30 events each = 12,000 transitions)
    // plus adversarial edge sequences: proves single-function taint invariant & monotonicity hold everywhere, also when a chat
    // ends or moves. Two oracles: inside a chat the taint is exactly what the events say; whatever happens, content that came from
    // outside (told by its marker, or by being an attachment) and is in the field, the queue or the chat means `--tools ""`.
    struct SplitMix64 {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9e3779b97f4a7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
            z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
            return z ^ (z >> 31)
        }
        mutating func int(below n: Int) -> Int { Int(next() % UInt64(n)) }
    }
    enum TaintEvent: CaseIterable {
        case defaultWebOff, defaultWebOn, newChat, plainText
        case attachFile, attachImage, attachScreenshot
        case pasteSingleLine, pasteMultilineLF, pasteMultilineCR, pasteMultilineCRLF
        case removeAttachment, queuePlain, queueTainted, sendField
        case toggleWebOn, toggleWebOff, finishBusy
        // the chat moves or ends, and what is typed, queued or was asked goes on in a new one
        case refuseBusy, moveKeepingField, switchAccount, accountMoved, folderMoved, endChat, leaveWhileSwitching, askAgain
        // text that comes back into the field, or in from a link
        case clearField, recallOlder, recallNewer, removeQueued, queuePasteWithFile, addDraftSingle, addDraftMultiline
    }
    /// In every multi-line text that comes in from outside, so it is known wherever it ends up.
    let marker = "LOCAL_PASTE"
    func isLocal(_ q: String, _ images: [QCImage], _ files: [QCFile]) -> Bool { q.contains(marker) || !images.isEmpty || !files.isEmpty }
    /// Something of the user's own is in the field, the queue or a question of the chat.
    func holdsLocal(_ m: QuickChatModel) -> Bool {
        isLocal(m.field, m.images, m.files) || m.queued.contains { isLocal($0.question, $0.images, $0.files) }
            || m.turns.contains { isLocal($0.question, $0.images, $0.files) }
    }

    var rng = SplitMix64(state: 0xC105_CAFE_2026_0001)
    let allEvents = TaintEvent.allCases
    var sequences: [[TaintEvent]] = [
        // Adversarial sequences: attach-then-remove, toggle web ON after taint, queued tainted while busy, newChat reset
        [.defaultWebOn, .newChat, .attachFile, .removeAttachment, .plainText, .toggleWebOn, .newChat],
        [.defaultWebOn, .newChat, .pasteSingleLine, .pasteMultilineLF, .toggleWebOff, .toggleWebOn, .plainText, .newChat],
        [.defaultWebOn, .newChat, .queuePlain, .queueTainted, .toggleWebOn, .finishBusy, .plainText, .newChat],
        [.defaultWebOff, .newChat, .toggleWebOn, .attachScreenshot, .removeAttachment, .toggleWebOn, .newChat, .defaultWebOn, .newChat],
        [.defaultWebOn, .newChat, .pasteMultilineCR, .plainText, .toggleWebOn, .newChat, .pasteSingleLine],
        // a refused paste goes to another account (sent there), to a changed account or folder (into the field), and out of an ended chat
        [.defaultWebOn, .newChat, .pasteMultilineLF, .sendField, .refuseBusy, .switchAccount],
        [.defaultWebOn, .newChat, .pasteMultilineLF, .sendField, .refuseBusy, .accountMoved, .sendField],
        [.defaultWebOn, .newChat, .pasteMultilineLF, .sendField, .refuseBusy, .folderMoved, .moveKeepingField, .sendField],
        [.defaultWebOn, .newChat, .pasteMultilineLF, .sendField, .refuseBusy, .endChat, .leaveWhileSwitching, .switchAccount],
        [.defaultWebOn, .newChat, .pasteMultilineLF, .sendField, .refuseBusy, .queuePlain, .refuseBusy, .accountMoved, .sendField],
        // a paste under way when the chat moves; one asked again after its chat ended
        [.defaultWebOn, .newChat, .pasteMultilineLF, .sendField, .moveKeepingField, .sendField],
        [.defaultWebOn, .newChat, .pasteMultilineLF, .sendField, .finishBusy, .endChat, .askAgain],
        // ↑: in an ended chat, further back in it, and then on another profile
        [.defaultWebOn, .newChat, .pasteMultilineLF, .sendField, .finishBusy, .endChat, .recallOlder, .sendField],
        [.defaultWebOn, .newChat, .pasteMultilineLF, .sendField, .finishBusy, .queuePlain, .finishBusy, .endChat, .recallOlder, .recallOlder, .moveKeepingField, .sendField],
        [.defaultWebOn, .newChat, .pasteMultilineLF, .sendField, .finishBusy, .recallOlder, .moveKeepingField, .switchAccount],
        // a queued paste with a file, taken back, the file removed, then another profile
        [.defaultWebOn, .newChat, .queuePlain, .queuePasteWithFile, .removeQueued, .removeAttachment, .moveKeepingField, .sendField],
        // a link's draft, in a chat, in an ended one, and on another profile
        [.defaultWebOn, .newChat, .addDraftSingle, .addDraftMultiline, .moveKeepingField, .sendField],
        [.defaultWebOn, .newChat, .queuePlain, .finishBusy, .endChat, .addDraftMultiline, .sendField],
    ]
    for _ in 0..<400 {
        var seq: [TaintEvent] = []
        seq.reserveCapacity(30)
        for _ in 0..<30 { seq.append(allEvents[rng.int(below: allEvents.count)]) }
        sequences.append(seq)
    }

    var propOK = true
    var propFailure = ""
    var totalSteps = 0
    var resentTainted = 0, seen = Set<String>()          // how much of it was reached: questions with local context in a new chat, events that did something
    for (seqIdx, seq) in sequences.enumerated() where propOK {
        var curDefaults = QuickChatSettings()
        let m = QuickChatModel()
        var tg = QuickChatTarget(Profile(id: "prop", name: "Main", folder: sampleFolder))
        tg.workFolder = sampleFolder
        m.target = tg
        m.defaults = { curDefaults }
        m.resolveClaude = { _ in }          // keep sends in-flight/queued without launching subprocesses
        m.newChat()

        var oracleDefaultWeb = false
        var oracleWeb = false
        var oracleWantedWeb: Bool? = nil
        var oracleTainted = false
        var everLocal = false          // local context came in since the last new chat that kept nothing

        for (stepIdx, ev) in seq.enumerated() {
            totalSteps += 1
            let wasTainted = oracleTainted, wasEnded = m.ended != nil
            var moved = false              // the event starts another chat, with what is kept from this one
            var recalled = false           // a message came back: it may bring its mark into a chat that hadn't it
            switch ev {
            case .defaultWebOff:
                oracleDefaultWeb = false; curDefaults.webLinks = false
            case .defaultWebOn:
                oracleDefaultWeb = true; curDefaults.webLinks = true
            case .newChat:
                m.newChat()
                oracleWeb = oracleDefaultWeb; oracleWantedWeb = nil; oracleTainted = false; everLocal = false
            case .plainText:
                m.field = "plain question \(stepIdx)"
            case .attachFile:
                m.files.append(sampleFile(name: "doc\(stepIdx).txt"))
                oracleTainted = true
            case .attachImage:
                m.images.append(sampleImage())
                oracleTainted = true
            case .attachScreenshot:
                m.images.append(sampleImage(name: "screenshot.png"))
                oracleTainted = true
            case .pasteSingleLine:
                m.noteTextPaste("https://example.com/item/\(stepIdx)")
                m.field = "https://example.com/item/\(stepIdx)"
            case .pasteMultilineLF:
                m.noteTextPaste("\(marker)\nsecond line \(stepIdx)")
                m.field = "\(marker)\nsecond line \(stepIdx)"
                oracleTainted = true
            case .pasteMultilineCR:
                m.noteTextPaste("\(marker)\rbeta \(stepIdx)")
                m.field = "\(marker)\rbeta \(stepIdx)"
                oracleTainted = true
            case .pasteMultilineCRLF:
                m.noteTextPaste("\(marker)\r\nwin2 \(stepIdx)")
                m.field = "\(marker)\r\nwin2 \(stepIdx)"
                oracleTainted = true
            case .removeAttachment:
                _ = m.removeLastImage()
            case .queuePlain:
                m.field = "queued plain \(stepIdx)"
                m.send()
            case .queueTainted:
                m.files.append(sampleFile(name: "queued\(stepIdx).txt"))
                m.field = "queued with file \(stepIdx)"
                m.send()
                oracleTainted = true
            case .toggleWebOn:
                m.webSettingChanged(true)
                if m.busy { oracleWantedWeb = true } else { oracleWeb = true; oracleWantedWeb = nil }
            case .toggleWebOff:
                m.webSettingChanged(false)
                if m.busy { oracleWantedWeb = false } else { oracleWeb = false; oracleWantedWeb = nil }
            case .finishBusy:
                if let i = m.turns.indices.last, m.turns[i].busy {
                    m.turns[i].phase = .done
                    if let w = oracleWantedWeb { oracleWeb = w; oracleWantedWeb = nil }
                }
            case .sendField:
                m.send()
            case .refuseBusy:          // the plan's limit is full
                if let i = m.turns.indices.last, m.turns[i].busy {
                    m.turns[i].problem = .limitFull; m.turns[i].phase = .failed
                    if let w = oracleWantedWeb { oracleWeb = w; oracleWantedWeb = nil }
                }
            case .moveKeepingField:
                m.newChat(keepField: true); moved = true
            case .switchAccount:
                m.continueSwitched(note: QCWords("Moved.")); moved = true
            case .accountMoved:
                m.accountChanged(to: tg); moved = true
            case .folderMoved:
                m.folderChanged(to: tg); moved = true
            case .endChat:
                if !m.turns.isEmpty, !m.busy { m.ended = .idle }
            case .leaveWhileSwitching:
                m.switchNotice = .waiting(wanted: nil)
                m.leaveEnded()
                m.switchNotice = nil
            case .askAgain:
                m.again()
            case .clearField:
                m.field = ""
            case .recallOlder:
                recalled = m.recallMessage(older: true)
            case .recallNewer:
                recalled = m.recallMessage(older: false)
            case .removeQueued:
                if let q = m.queued.last {
                    m.removeQueued(q.id)
                    if m.field == q.question { seen.insert("queued message back in the field") }
                }
            case .queuePasteWithFile:
                m.files.append(sampleFile(name: "beside\(stepIdx).txt"))
                m.noteTextPaste("\(marker)\nwith a file \(stepIdx)")
                m.field = "\(marker)\nwith a file \(stepIdx)"
                m.send()
                oracleTainted = true
            case .addDraftSingle:
                m.addDraft("a link's line \(stepIdx)")
            case .addDraftMultiline:
                m.addDraft("\(marker)\nfrom a link \(stepIdx)")
                oracleTainted = true
            }
            if oracleTainted { everLocal = true }
            if recalled { seen.insert("recall") }
            // (an ended chat goes with the first text in the field, a message or a retry: another chat too)
            if wasEnded, m.ended == nil, ev != .newChat { moved = true; seen.insert("ended chat left") }
            if moved { oracleWeb = oracleDefaultWeb; oracleWantedWeb = nil }

            // whatever happened: what came from outside is never with the web tools, and nothing that came from nowhere is held against a chat
            let local = holdsLocal(m)
            let boundsOK = (!local || m.sessionHasLocalContext) && (everLocal || !m.sessionHasLocalContext)
            if moved, m.turns.contains(where: { isLocal($0.question, $0.images, $0.files) }) { resentTainted += 1 }
            // the new chat's own taint: from here on it is what the events say again
            if moved || recalled { oracleTainted = m.sessionHasLocalContext }

            let expectedEffective = WebToolPolicy.effectiveWeb(requested: oracleWeb, hasLocalContext: oracleTainted)
            let cmd = QuickChatCommand(claude: "/opt/sample/bin/claude", configDir: sampleFolder, isDefaultDir: false,
                                       workFolder: sampleFolder, model: "haiku", web: m.effectiveWeb, instructions: m.instructions)
            let cmdHasWeb = cmd.arguments.contains("WebFetch,WebSearch") || cmd.arguments.contains("--allowedTools")
            let toolsArg = cmd.arguments.firstIndex(of: "--tools").map { cmd.arguments[$0 + 1] }
            let noToolsOK = !(local || oracleTainted) || (toolsArg == "" && !cmdHasWeb)
            let monotoneOK = (ev == .newChat) || moved || !wasTainted || m.sessionHasLocalContext
            let resetOK = (ev != .newChat) || (!m.sessionHasLocalContext && m.effectiveWeb == oracleDefaultWeb)
            if m.sessionHasLocalContext != oracleTainted
                || m.web != oracleWeb
                || m.effectiveWeb != expectedEffective
                || (oracleTainted && m.effectiveWeb)
                || cmdHasWeb != m.effectiveWeb
                || !boundsOK
                || !noToolsOK
                || !monotoneOK
                || !resetOK {
                propOK = false
                propFailure = "seq=\(seqIdx) \(seq.prefix(stepIdx + 1).map { "\($0)" }.joined(separator: " ")) local=\(local) everLocal=\(everLocal) taint=\(m.sessionHasLocalContext)/\(oracleTainted) web=\(m.web)/\(oracleWeb) eff=\(m.effectiveWeb)/\(expectedEffective) cmdHasWeb=\(cmdHasWeb)"
                break
            }
        }
    }
    check("taint property: single-function monotonic taint invariant holds across all \(sequences.count) sequences (\(totalSteps) transitions)",
          propOK, propFailure)
    check("taint property: the sequences reach what they are for (messages with local context sent again in another chat, ended chats left, recalls, queued messages taken back)",
          resentTainted > 100 && seen.count == 3, "\(resentTainted) \(seen.sorted())")

    // Composer QCTextView paste path (private pasteboard, never touches NSPasteboard.general)
    do {
        let m = QuickChatModel()
        m.defaults = { settings("", web: true) }
        m.newChat()
        let tv = QCTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 60))
        let pb = NSPasteboard(name: NSPasteboard.Name("cl-quick-taint-paste-\(ProcessInfo.processInfo.processIdentifier)"))
        defer { pb.releaseGlobally() }
        tv.pasteboard = pb
        tv.pasteImages = { m.act(.paste($0)) }
        tv.onPasteText = { _ = m.act(.pastedText($0)) }

        pb.clearContents(); pb.setString("https://example.com/single-line", forType: .string)
        tv.paste(nil)
        check("composer paste: single-line text paste leaves chat untainted and effectiveWeb on",
              !m.sessionHasLocalContext && m.effectiveWeb && tv.string == "https://example.com/single-line",
              "taint=\(m.sessionHasLocalContext) eff=\(m.effectiveWeb) text=\(tv.string)")

        pb.clearContents(); pb.setString("local line 1\nlocal line 2", forType: .string)
        tv.paste(nil)
        check("composer paste: multi-line LF paste taints chat monotonically and disables effectiveWeb",
              m.sessionHasLocalContext && !m.effectiveWeb, "taint=\(m.sessionHasLocalContext) eff=\(m.effectiveWeb)")

        m.newChat()
        tv.string = ""
        pb.clearContents(); pb.setString("cr line 1\rcr line 2", forType: .string)
        tv.pasteAsPlainText(nil)
        check("composer paste: multi-line CR pasteAsPlainText taints chat and disables effectiveWeb",
              m.sessionHasLocalContext && !m.effectiveWeb, "taint=\(m.sessionHasLocalContext) eff=\(m.effectiveWeb)")

        m.newChat()
        tv.string = ""
        pb.clearContents(); pb.setData(samplePNG, forType: .png)
        tv.paste(nil)
        let end = Date().addingTimeInterval(5)
        while m.images.isEmpty && Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        check("composer paste: pasted image attaches and taints chat",
              m.images.count == 1 && m.sessionHasLocalContext && !m.effectiveWeb,
              "images=\(m.images.count) taint=\(m.sessionHasLocalContext) eff=\(m.effectiveWeb)")
        _ = m.removeLastImage()
        check("composer paste: removing attached image before sending does NOT untaint chat",
              m.images.isEmpty && m.sessionHasLocalContext && !m.effectiveWeb)
    }

    // End-to-end stub-claude mid-chat & queued-message taint safety tests
    let webToolsMarker = "ARG [--tools]\nARG [WebFetch,WebSearch]\nARG [--allowedTools]\nARG [WebFetch,WebSearch]\n"
    let noToolsMarker = "ARG [--tools]\nARG []\n"
    func argsText(_ f: Fix) -> String { (try? String(contentsOfFile: f.argsFile, encoding: .utf8)) ?? "" }
    func inText(_ f: Fix) -> String { (try? String(contentsOfFile: f.argsFile + ".in", encoding: .utf8)) ?? "" }
    /// The last message a stand-in was given, as it came.
    func lastIn(_ f: Fix) -> String { inText(f).split(separator: "\n").last.map(String.init) ?? "" }
    /// The running stand-in has no tools at all.
    func noTools(_ f: Fix) -> Bool {
        let r = argsText(f)
        return r.contains(noToolsMarker) && !r.contains("--allowedTools") && !r.contains("WebFetch") && !r.contains("WebSearch")
    }
    /// The last message took the chat so far along: `earlier` (a question of it) and its answer, before the new message.
    func carried(_ f: Fix, _ earlier: String) -> Bool {
        let l = lastIn(f)
        return l.contains("This chat moved to another run.") && l.contains(earlier) && l.contains("Your answer:") && l.contains("Answer 1") && l.contains("My new message follows.")
    }
    func mode(_ f: Fix, _ m: String) {
        try? "mode=\(m)\nargs=\(f.argsFile)\n".write(to: f.dir.appendingPathComponent("stub.conf"), atomically: true, encoding: .utf8)
    }

    // Mid-chat file attachment stops web:true process, launches web:false process, stays tainted through toggle & plain turns, resets on newChat
    do {
        let f = fixture("taint-file"), m = f.m
        m.defaults = { settings("", web: true) }; m.newChat()
        f.say("plain web question", answers: 1)
        let pid1 = f.pid, r1 = argsText(f)
        check("taint mid-chat (file): initial untainted turn runs with WebFetch/WebSearch when webLinks is on",
              !pid1.isEmpty && r1.contains(webToolsMarker) && !m.sessionHasLocalContext && m.effectiveWeb, r1)

        m.files = [sampleFile(name: "secret.txt", text: "PRIVATE_LOCAL_DOC")]
        check("taint mid-chat (file): attaching file flips effectiveWeb off BEFORE dispatch",
              m.sessionHasLocalContext && !m.effectiveWeb)
        m.field = "summarize attached file"; m.send(); f.answered(2)
        let pid2 = f.pid, r2 = argsText(f)
        check("taint mid-chat (file): the chat goes on: its earlier turn is still on screen, nothing says \"New chat\", and the new process was given it",
              m.turns.map(\.question) == ["plain web question", "summarize attached file"] && m.turns.first?.answer.contains("Answer 1") == true
              && m.accountNote == nil && m.ended == nil && carried(f, "plain web question") && lastIn(f).contains("PRIVATE_LOCAL_DOC"),
              "\(m.turns.map(\.question)) \(String(describing: m.accountNote)) \(lastIn(f))")
        check("taint mid-chat (file): tainted turn replaces web:true process with web:false (no WebFetch/WebSearch)",
              !pid2.isEmpty && pid2 != pid1 && r2.contains(noToolsMarker) && !r2.contains("--allowedTools")
              && !r2.contains("WebFetch") && !r2.contains("WebSearch"), "pid1=\(pid1) pid2=\(pid2) \(r2)")

        // Later plain turn and toggling webLinks ON mid-chat MUST NOT untaint
        m.webSettingChanged(false); m.webSettingChanged(true)
        check("taint mid-chat (file): toggling webLinks ON mid-chat keeps effectiveWeb false",
              m.web == true && m.sessionHasLocalContext && !m.effectiveWeb)
        f.say("follow-up plain text", answers: 3)
        check("taint mid-chat (file): later plain turn stays on web:false process, which is not told the chat again",
              f.pid == pid2 && noTools(f) && m.turns.count == 3 && !lastIn(f).contains("plain web question"))

        // Starting a new chat resets taint
        m.newChat()
        check("taint mid-chat (file): newChat() resets taint and restores effectiveWeb",
              !m.sessionHasLocalContext && m.effectiveWeb)
        f.say("fresh chat web question", answers: 1)
        check("taint mid-chat (file): fresh chat after newChat() runs with WebFetch/WebSearch again",
              f.pid != pid2 && argsText(f).contains(webToolsMarker), argsText(f))
        m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
    }

    // Mid-chat image/screenshot attachment removed before sending still taints and replaces web:true process
    do {
        let f = fixture("taint-img"), m = f.m
        m.defaults = { settings("", web: true) }; m.newChat()
        f.say("first plain turn", answers: 1)
        let pid1 = f.pid
        m.images = [sampleImage(name: "screenshot.png")]
        _ = m.removeLastImage()
        check("taint mid-chat (image): removing screenshot before send keeps taint active",
              m.images.isEmpty && m.sessionHasLocalContext && !m.effectiveWeb)
        f.say("plain turn after removed screenshot", answers: 2)
        check("taint mid-chat (image): next turn replaces web:true process with web:false",
              f.pid != pid1 && noTools(f), argsText(f))
        check("taint mid-chat (image): attaching a picture and taking it out again wipes nothing: the earlier turn stays and goes along",
              m.turns.map(\.question) == ["first plain turn", "plain turn after removed screenshot"] && m.accountNote == nil && carried(f, "first plain turn"),
              "\(m.turns.map(\.question)) \(String(describing: m.accountNote)) \(lastIn(f))")
        m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
    }

    // Mid-chat multi-line paste (vs single-line paste) replaces web:true process with web:false
    do {
        let f = fixture("taint-paste"), m = f.m
        m.defaults = { settings("", web: true) }; m.newChat()
        f.say("first plain turn", answers: 1)
        let pid1 = f.pid
        m.noteTextPaste("https://example.com/article")
        f.say("https://example.com/article", answers: 2)
        check("taint mid-chat (paste): single-line paste keeps same web:true process",
              f.pid == pid1 && !m.sessionHasLocalContext && m.effectiveWeb)
        m.noteTextPaste("line one\nline two")
        check("taint mid-chat (paste): multi-line paste flips effectiveWeb false before dispatch",
              m.sessionHasLocalContext && !m.effectiveWeb)
        f.say("line one\nline two", answers: 3)
        check("taint mid-chat (paste): multi-line pasted turn replaces web:true process with web:false",
              f.pid != pid1 && noTools(f), argsText(f))
        check("taint mid-chat (paste): …and both earlier turns stay and go along",
              m.turns.count == 3 && m.accountNote == nil && carried(f, "first plain turn") && lastIn(f).contains("article") && lastIn(f).contains("Answer 2"),
              "\(m.turns.map(\.question)) \(lastIn(f))")
        m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
    }

    // A paste while the message before it still waits for its folder to be read: that message goes without the tools, the chat stays
    do {
        let f = fixture("taint-folder-read"), m = f.m
        m.defaults = { settings("", web: true) }; m.newChat()
        f.say("first plain turn", answers: 1)
        let pid1 = f.pid, tg = m.target
        var read: ((QuickChatTarget?) -> Void)?
        m.freshTarget = { _, done in read = done }
        m.field = "second plain turn"; m.send()
        check("taint (folder read): the second message waits for its folder", m.busy && read != nil && m.effectiveWeb)
        m.field = "pasted a\npasted b"; m.noteTextPaste("pasted a\npasted b")
        read?(tg)
        f.answered(2)
        check("taint (folder read): a paste meanwhile wipes no turn, and the message waiting goes to a claude with no tools",
              f.pid != pid1 && noTools(f) && m.turns.map(\.question) == ["first plain turn", "second plain turn"] && m.accountNote == nil
              && carried(f, "first plain turn") && m.field == "pasted a\npasted b" && !inText(f).contains("pasted a"),
              "\(m.turns.map(\.question)) \(String(describing: m.accountNote)) \(lastIn(f))")
        m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
    }

    // The other reasons for a new `claude` still start a new chat, with local context in it or not
    do {
        let f = fixture("taint-deliberate"), m = f.m
        m.defaults = { settings("", web: true) }; m.newChat()
        f.say("with the tools", answers: 1)
        m.webSettingChanged(false)
        f.say("without them", answers: 1)
        check("taint (not that): the setting turned off starts a new chat, as before",
              noTools(f) && m.turns.count == 1 && m.accountNote?.spoken.contains("New chat") == true && !lastIn(f).contains("with the tools"), "\(m.turns.map(\.question))")
        m.newChat()
        f.say("on this account", answers: 1)
        var other = m.target!
        other.account = AccountKey(account: "u-other"); other.email = "bob@example.com"
        m.freshTarget = { _, done in done(other) }
        m.noteTextPaste("ACCOUNT_A\nACCOUNT_B")
        f.say("ACCOUNT_A\nACCOUNT_B", answers: 1)
        check("taint (not that): another account gets nothing of the chat, also when the message is a paste",
              noTools(f) && m.turns.count == 1 && m.accountNote?.spoken.contains("New chat") == true && !lastIn(f).contains("on this account"),
              "\(m.turns.map(\.question)) \(lastIn(f))")
        m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
    }

    // A pasted question a full limit refused: "Switch to …" (⇧⌘S) sends it again on the other account, in a new chat
    do {
        let f = fixture("taint-switch"), m = f.m
        m.defaults = { settings("", web: true) }; m.newChat()
        mode(f, "limit")
        m.noteTextPaste("REFUSED_A\nREFUSED_B"); m.field = "REFUSED_A\nREFUSED_B"; m.send()
        f.waitFor { m.turns.last?.problem == .limitFull && !m.busy }
        let pid1 = f.pid
        check("taint switch: the plan's limit refuses the pasted question", m.turns.last?.problem == .limitFull && !pid1.isEmpty)
        mode(f, "ok")
        m.forgetAccount()          // (as the controller does before it goes on)
        m.continueSwitched(note: QCWords("Moved."))
        f.answered(1)
        check("taint switch: …and it goes to a claude with no tools on the other account",
              f.pid != pid1 && noTools(f) && lastIn(f).contains("REFUSED_A") && m.sessionHasLocalContext && !m.effectiveWeb, argsText(f))
        m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
    }

    // What is brought back into the field keeps its mark: ↑ in an ended chat, then another profile; a chat that couldn't start
    do {
        let f = fixture("taint-recall"), m = f.m
        m.defaults = { settings("", web: true) }; m.newChat()
        m.noteTextPaste("RECALL_A\nRECALL_B")
        f.say("RECALL_A\nRECALL_B", answers: 1)
        m.ended = .idle
        check("taint recall: ↑ in an ended chat brings the paste back, and the new chat has no web tools",
              m.recallMessage(older: true) && m.field == "RECALL_A\nRECALL_B" && m.ended == nil && m.turns.isEmpty && m.sessionHasLocalContext && !m.effectiveWeb)
        m.newChat(keepField: true)
        check("taint recall: …nor has the chat it moves to", m.field == "RECALL_A\nRECALL_B" && m.sessionHasLocalContext && !m.effectiveWeb)
        m.send(); f.answered(1)
        check("taint recall: …and it goes to a claude with no tools", noTools(f) && lastIn(f).contains("RECALL_A"), argsText(f))
        m.newChat()
        f.say("typed", answers: 1)
        m.ended = .idle
        check("taint recall: a typed message brought back leaves a new chat its web tools", m.recallMessage(older: true) && !m.sessionHasLocalContext && m.effectiveWeb)
        m.shutdown()
        m.resolveClaude = { $0(nil) }          // Claude Code isn't there: the bar keeps the question
        m.newChat()
        m.noteTextPaste("KEPT_A\nKEPT_B"); m.field = "KEPT_A\nKEPT_B"; m.send()
        check("taint recall: (set-up) the question is back in the bar", m.barProblem == .notInstalled && m.field == "KEPT_A\nKEPT_B" && m.turns.isEmpty)
        m.newChat(keepField: true)
        check("taint recall: a paste the bar kept is one on another profile too", m.sessionHasLocalContext && !m.effectiveWeb)
        m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
    }

    // A queued message with a paste and a file, taken back: the paste is still one once the file is out
    do {
        let f = fixture("taint-unqueue"), m = f.m
        m.defaults = { settings("", web: true) }; m.newChat()
        f.say("first plain turn", answers: 1)
        m.holdQueue()
        let resolve = m.resolveClaude
        m.resolveClaude = { _ in }          // the turn before it never ends, so it stays queued
        m.field = "still running"; m.send()
        m.files = [sampleFile()]
        m.noteTextPaste("UNQUEUED_A\nUNQUEUED_B"); m.field = "UNQUEUED_A\nUNQUEUED_B"; m.send()
        guard let q = m.queued.last else { check("taint unqueue: the message is queued", false); exit(1) }
        check("taint unqueue: a queued message says that it holds a paste, whatever is attached", q.hadMultilinePaste && q.files.count == 1 && q.hasLocalContext)
        m.removeQueued(q.id)
        check("taint unqueue: ✕ puts it back in the field", m.field == "UNQUEUED_A\nUNQUEUED_B" && m.files.count == 1 && m.queued.isEmpty)
        if let file = m.files.first { m.removeFile(file.id) }
        m.stop()
        m.newChat(keepField: true)
        check("taint unqueue: with its file removed and on another profile it is still a paste",
              m.files.isEmpty && m.field == "UNQUEUED_A\nUNQUEUED_B" && m.sessionHasLocalContext && !m.effectiveWeb)
        m.resolveClaude = resolve
        m.send(); f.answered(1)
        check("taint unqueue: …and it goes to a claude with no tools", noTools(f) && lastIn(f).contains("UNQUEUED_A"), argsText(f))
        m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
    }

    // A link's draft (cl-quick://ask?text=…): several lines are local context, as a paste of them is; one line isn't
    do {
        let f = fixture("taint-link"), m = f.m
        m.defaults = { settings("", web: true) }; m.newChat()
        f.say("first plain turn", answers: 1)
        let pid1 = f.pid
        func link(_ s: String) { if let u = URL(string: "cl-quick://ask?text=" + s), let t = QCOpenURL.draftText(for: u) { m.addDraft(t) } }
        link("one%20line")
        check("taint link: a link's single line leaves the web tools", m.field == "one line" && !m.sessionHasLocalContext && m.effectiveWeb, m.field)
        m.field = ""
        link("LINK_A%0ALINK_B")
        check("taint link: a link's lines turn them off", m.field == "LINK_A\nLINK_B" && m.sessionHasLocalContext && !m.effectiveWeb, m.field)
        m.send(); f.answered(2)
        check("taint link: …the message goes to a claude with no tools, and the chat goes on",
              f.pid != pid1 && noTools(f) && carried(f, "first plain turn") && m.accountNote == nil, argsText(f))
        m.ended = .idle
        link("LATER_A%0ALATER_B")
        check("taint link: …also as the first text after a chat ended", m.ended == nil && m.turns.isEmpty && m.sessionHasLocalContext && !m.effectiveWeb)
        m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
    }

    // Queued tainted turn submitted mid-stream NEVER reaches the running web:true claude process
    do {
        let f = fixture("taint-queue"), m = f.m
        try? "mode=web\ntooldelay=0.8\nargs=\(f.argsFile)\n".write(to: f.dir.appendingPathComponent("stub.conf"), atomically: true, encoding: .utf8)
        m.defaults = { settings("", web: true) }; m.newChat()
        m.field = "read https://example.com"; m.send()
        f.waitFor { m.turns.last?.activity != nil }
        let pid1 = f.pid, r1 = argsText(f)
        check("taint queue: first untainted turn is actively running on a web:true process",
              m.busy && !pid1.isEmpty && r1.contains(webToolsMarker), r1)

        // Queue a tainted message (file + multi-line paste) while Turn 1 is still streaming on pid1
        m.files = [sampleFile(name: "local.txt", text: "LOCAL_QUEUE_DATA")]
        m.noteTextPaste("LOCAL_QUEUE_LINE1\nLOCAL_QUEUE_LINE2")
        m.field = "LOCAL_QUEUE_LINE1\nLOCAL_QUEUE_LINE2"
        m.send()
        check("taint queue: queued tainted turn flips effectiveWeb false while Turn 1 still streams and does not hit pid1",
              m.queued.count == 1 && m.sessionHasLocalContext && !m.effectiveWeb && !inText(f).contains("LOCAL_QUEUE_LINE1"))

        f.waitFor(20) { m.queued.isEmpty && !m.busy && m.turns.last?.phase == .done && m.turns.last?.question.contains("LOCAL_QUEUE_LINE1") == true }
        let pid2 = f.pid, r2 = argsText(f)
        check("taint queue: queued tainted turn stopped web:true pid1 and ran on web:false pid2 (zero WebFetch/WebSearch)",
              !pid2.isEmpty && pid2 != pid1 && r2.contains(noToolsMarker) && !r2.contains("--allowedTools")
              && !r2.contains("WebFetch") && !r2.contains("WebSearch") && m.sessionHasLocalContext && !m.effectiveWeb,
              "pid1=\(pid1) pid2=\(pid2) \(r2)")
        check("taint queue: …with the turn before it still there, and told to it",
              m.turns.count == 2 && m.accountNote == nil && lastIn(f).contains("read https:") && lastIn(f).contains("It is a sample page."),
              "\(m.turns.map(\.question)) \(lastIn(f))")
        m.shutdown(); try? FileManager.default.removeItem(at: f.dir)
    }
}

CheckQuiet.verify("at the end")
// strict on CI (GitHub Actions sets CI; nobody copies there); on a Mac the user or another session may copy meanwhile, so
// a changed count is only a NOTE
let clipboardCounts = "change count \(clipboardAtStart) → \(NSPasteboard.general.changeCount)"
let clipboardSame = NSPasteboard.general.changeCount == clipboardAtStart, onCI = ProcessInfo.processInfo.environment["CI"] != nil
if !clipboardSame && !onCI { print("NOTE clipboard: the general pasteboard changed during the run (\(clipboardCounts)); this suite never writes it, so someone else did") }
check("clipboard: the whole suite left the general pasteboard as it was", clipboardSame || !onCI, clipboardCounts)
print(failed == 0 ? "instructions checks: \(passed)/\(passed) passed" : "instructions checks: \(failed) failed, \(passed) passed")
exit(failed == 0 ? 0 : 1)
