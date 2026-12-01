// The silencer's own checks (Checks/silence/silence.c): this program links it as every check binary does, proves the guard
// holds before anything that could sound is called, and then calls each way to the alert sound once and sees it counted
// instead of heard: NSBeep (AppKit's own path through the shared cache), a key nobody handles (-noResponderFor:), the
// AudioToolbox calls from this program, and NSSound. A second run of this program that beeps and doesn't reset must fail
// with the silencer's own report (exit 5). No window is shown, nothing is written.
//   Checks/silence.sh

import AppKit
import AudioToolbox

typealias IntFn = @convention(c) () -> Int32
typealias VoidFn = @convention(c) () -> Void
let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
func cfn<T>(_ name: String, _ type: T.Type) -> T? { dlsym(rtldDefault, name).map { unsafeBitCast($0, to: type) } }

guard let armed = cfn("qc_silence_armed", IntFn.self), let count = cfn("qc_silence_count", IntFn.self),
      let reset = cfn("qc_silence_reset", VoidFn.self) else {
    print("FAIL silence: the silencer isn't linked into this program"); exit(1)
}
// the guard first: nothing below may run unless every way to the alert sound already ends in a stub
guard armed() == 1 else { print("FAIL silence: the silencer is linked but not armed; nothing that sounds was called"); exit(1) }

NSApplication.shared.setActivationPolicy(.prohibited)

if CommandLine.arguments.dropFirst().first == "leave" {
    NSSound.beep()          // swallowed, left counted: the silencer's exit report must fail this run
    exit(0)
}

var failed = 0, passed = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    if ok { passed += 1 } else { failed += 1; print("FAIL \(name) \(detail())") }
}
/// What `body` adds to the count.
func swallowed(_ body: () -> Void) -> Int32 { let before = count(); body(); return count() - before }

reset()
check("guard: armed before anything sounds", armed() == 1)
let beep = swallowed { NSSound.beep() }
// one alert sound, and one screen flash more when "Flash the screen when an alert sound occurs" is on
check("NSBeep: swallowed (AppKit -> AudioServicesPlayAlertSound)", beep == 1 || beep == 2, "\(beep)")
let key = swallowed {
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: true)
    w.noResponder(for: #selector(NSResponder.keyDown(with:)))
    NSResponder().noResponder(for: #selector(NSResponder.keyDown(with:)))
    NSResponder().noResponder(for: #selector(NSResponder.mouseDown(with:)))   // not a key: AppKit never beeps for it
}
check("noResponder(for: keyDown): counted, not beeped (window and responder); other events ignored", key == 2, "\(key)")
check("AudioServicesPlayAlertSound from this program: swallowed", swallowed { AudioServicesPlayAlertSound(kSystemSoundID_UserPreferredAlert) } == 1)
check("AudioServicesPlaySystemSound from this program: swallowed", swallowed { AudioServicesPlaySystemSound(1000) } == 1)
var completed = false
check("AudioServicesPlayAlertSoundWithCompletion: swallowed", swallowed {
    AudioServicesPlayAlertSoundWithCompletion(kSystemSoundID_UserPreferredAlert) { completed = true }
} == 1)
RunLoop.current.run(until: Date().addingTimeInterval(0.1))
check("…and its completion still runs", completed)
check("NSSound -play: swallowed", swallowed { _ = NSSound(named: "Tink")?.play() } == 1)
reset()

// the exit report: a run that beeps fails, and says what and where
let me = Process()
me.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
me.arguments = ["leave"]
let pipe = Pipe()
me.standardOutput = pipe
try! me.run()
me.waitUntilExit()
let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
check("exit report: a run that beeped fails (exit 5)", me.terminationStatus == 5, "\(me.terminationStatus)")
check("exit report: it names the call", said.contains("FAIL silence") && said.contains("AudioServicesPlayAlertSound"), said)

print("silence: \(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
