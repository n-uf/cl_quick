#!/usr/bin/env bash
# The UI guard's checks (scripts/ui-guard.sh, scripts/module-lint.sh): the real tree passes; in a temporary copy a planted
# SwiftUI view, a planted AppKit view, a planted extension conformance, and a new file that imports SwiftUI each fail with
# the plain message; --update-baseline never adds the planted entries; a type removed from the copy drops off by
# --update-baseline and the copy passes again; and the UI module's import lint refuses a planted UserDefaults, FileManager,
# `.shared`, `import Runs` and an unlisted import, and accepts the real module; the speech module's lint (cl_speech: Apple's audio and
# speech frameworks only, no UI, no UserDefaults, no file) does the same. No compile, no app, nothing outside build/.
#   Checks/uiguard.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
work="$repo/build/checks/uiguard-work"
. "$repo/scripts/ui-module.sh"        # ui_module_name, ui_module_dir: the message names them
mkdir -p "$repo/build/checks"
fails=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; fails=$((fails + 1)); }

fresh() {   # a copy of what the guard reads: Sources/, the baseline and the scripts
  rm -rf "$work"; mkdir -p "$work/scripts"
  cp -R "$repo/Sources" "$work/Sources"
  cp "$repo"/scripts/ui-guard.sh "$repo"/scripts/ui-module.sh "$repo"/scripts/ui-legacy.txt "$repo"/scripts/swift-scan.awk "$work/scripts/"
}
guard() { "$work/scripts/ui-guard.sh" --root "$work" "$@"; }

# 1. the real tree passes
if "$repo/scripts/ui-guard.sh" > "$work.real.txt" 2>&1; then pass "the real tree passes ($(cat "$work.real.txt"))"; else fail "the real tree fails the guard: $(cat "$work.real.txt")"; fi
rm -f "$work.real.txt"

# 2. a planted SwiftUI view in a new file
fresh
cat > "$work/Sources/PlantedView.swift" <<'EOF'
import SwiftUI
struct PlantedBadge: View { var body: some View { Text("x") } }
EOF
out="$(guard 2>&1)"; rc=$?
if [ "$rc" != 0 ] && grep -q "New UI goes in $ui_module_dir/ (module $ui_module_name), not Sources/. See CLAUDE.md." <<< "$out" && grep -q PlantedBadge <<< "$out"; then
  pass "a planted SwiftUI view in a new file fails with the message"; else fail "planted SwiftUI view: rc=$rc out=$out"; fi

# 3. a planted SwiftUI view in a legacy file, and a planted AppKit view and panel
fresh
cat >> "$work/Sources/ChatViews.swift" <<'EOF'

struct PlantedRow: View { var body: some View { Text("y") } }
final class PlantedNSView: NSView {}
class PlantedPanel: NSPanel {}
extension Int: View { public var body: some View { Text("z") } }
public struct PlantedGeneric<Content: View>: View { let c: Content; public var body: some View { c } }
EOF
out="$(guard 2>&1)"; rc=$?
ok=1; for t in PlantedRow PlantedNSView PlantedPanel Int PlantedGeneric; do grep -q "view type $t " <<< "$out" || { ok=0; echo "  missed $t"; }; done
if [ "$rc" != 0 ] && [ "$ok" = 1 ]; then pass "planted views in a legacy file (SwiftUI, NSView, NSPanel, an extension, a generic) all fail"; else fail "planted legacy-file views: rc=$rc out=$out"; fi

# 4. a delegate and a plain class are not views
fresh
cat >> "$work/Sources/ChatViews.swift" <<'EOF'

final class PlantedModel: ObservableObject {}
final class PlantedDelegate: NSObject, NSWindowDelegate, NSTextViewDelegate {}
enum PlantedEnum: String { case a }
EOF
if guard > /dev/null 2>&1; then pass "a model, a delegate and an enum are not view types"; else fail "the guard flagged a non-view type"; fi

# 5. a new file that imports SwiftUI but declares no view
fresh
printf 'import SwiftUI\nlet plantedValue = 1\n' > "$work/Sources/PlantedImport.swift"
out="$(guard 2>&1)"; rc=$?
if [ "$rc" != 0 ] && grep -q "PlantedImport.swift imports SwiftUI" <<< "$out"; then pass "a new file importing SwiftUI fails"; else fail "new SwiftUI import: rc=$rc out=$out"; fi

# 6. --update-baseline never adds
fresh
cp "$work/scripts/ui-legacy.txt" "$work/before.txt"
printf 'import SwiftUI\nstruct PlantedAgain: View { var body: some View { Text("x") } }\n' > "$work/Sources/PlantedAgain.swift"
guard --update-baseline > /dev/null 2>&1; rc=$?
if [ "$rc" != 0 ] && cmp -s "$work/before.txt" "$work/scripts/ui-legacy.txt" && ! grep -q PlantedAgain "$work/scripts/ui-legacy.txt"; then
  pass "--update-baseline adds nothing and the planted view still fails"; else fail "--update-baseline added or passed: rc=$rc"; fi

# 7. a type removed from Sources/ leaves a stale baseline entry, which fails (a freed slot) until --update-baseline drops it;
#    then the same name added again is new and fails
fresh
rm "$work/Sources/InlinePage.swift"          # (a file still in the baseline; when it is drained too, another one takes its place here)
out="$(guard 2>&1)"; rc=$?
if [ "$rc" != 0 ] && grep -q "no longer in Sources/: run scripts/ui-guard.sh --update-baseline" <<< "$out" && grep -q QCBottomRounded <<< "$out"; then
  pass "a baseline entry that is gone from Sources/ fails, naming --update-baseline"; else fail "a stale entry passed or lacks the message: rc=$rc out=$out"; fi
guard --update-baseline > "$work/update.txt" 2>&1; rc=$?
if [ "$rc" = 0 ] && ! grep -q InlinePage "$work/scripts/ui-legacy.txt" && grep -q QCBottomRounded "$work/update.txt"; then
  pass "--update-baseline drops the removed file's entries"; else fail "--update-baseline did not drop InlinePage: rc=$rc $(cat "$work/update.txt")"; fi
if guard > /dev/null 2>&1; then pass "the shrunk baseline passes"; else fail "the shrunk baseline fails"; fi
printf 'import SwiftUI\nstruct QCBottomRounded: View { var body: some View { Text("x") } }\n' > "$work/Sources/InlinePage.swift"
out="$(guard 2>&1)"; rc=$?
if [ "$rc" != 0 ] && grep -q "view type QCBottomRounded in Sources/InlinePage.swift" <<< "$out"; then
  pass "a freed name added again fails (the slot is gone with the entry)"; else fail "a re-added name passed: rc=$rc out=$out"; fi
# and the freed slot itself: the type is deleted but its entry stays, a new view takes the name: the stale entry alone fails
fresh
printf 'import SwiftUI\nstruct QCBottomRounded: View { var body: some View { Text("new") } }\n' > "$work/Sources/InlinePage.swift"
out="$(guard 2>&1)"; rc=$?
if [ "$rc" != 0 ] && grep -q "no longer in Sources/" <<< "$out"; then
  pass "a stale entry cannot be reused by a new view: the guard fails on the stale entries first"; else fail "a stale slot was reused: rc=$rc out=$out"; fi

# 7b. the baseline never has a line the main branch's copy has not (a hand-added line is a way in)
grown() { # FILE REFFILE: the lines (no comments) of FILE that REFFILE lacks
  comm -23 <(grep -v '^[[:space:]]*#' "$1" | grep -v '^[[:space:]]*$' | sort -u) <(grep -v '^[[:space:]]*#' "$2" | grep -v '^[[:space:]]*$' | sort -u)
}
fresh
cp "$work/scripts/ui-legacy.txt" "$work.standin.txt"
printf 'type Sources/ChatViews.swift PlantedByHand\n' >> "$work/scripts/ui-legacy.txt"
if [ -n "$(grown "$work/scripts/ui-legacy.txt" "$work.standin.txt")" ]; then pass "a hand-added baseline line is seen as growth over the reference copy"; else fail "a hand-added baseline line was not seen"; fi
fresh
if [ -z "$(grown "$work/scripts/ui-legacy.txt" "$work.standin.txt")" ]; then pass "an unchanged baseline is not growth"; else fail "an unchanged baseline reads as growth"; fi
printf 'type Sources/ChatViews.swift PlantedByHand\n' >> "$work/scripts/ui-legacy.txt"
if guard > /dev/null 2>&1; then fail "the guard accepted a baseline line for a type that is not in Sources/"; else pass "the guard fails on a hand-added baseline line (no such type in Sources/)"; fi
# the real baseline against main (origin/main, else main): this branch's own copy may only be smaller
ref=""
for r in origin/main main; do git -C "$repo" rev-parse --verify -q "$r^{commit}" > /dev/null 2>&1 && { ref="$r"; break; }; done
if [ -z "$ref" ]; then pass "baseline vs main: no origin/main or main ref here, nothing to compare"
elif ! git -C "$repo" cat-file -e "$ref:scripts/ui-legacy.txt" 2> /dev/null; then pass "baseline vs $ref: $ref has no scripts/ui-legacy.txt yet (the branch that adds it), nothing to compare"
else
  git -C "$repo" show "$ref:scripts/ui-legacy.txt" > "$work.ref.txt"
  added="$(grown "$repo/scripts/ui-legacy.txt" "$work.ref.txt")"
  if [ -z "$added" ]; then pass "scripts/ui-legacy.txt has no line that $ref's copy lacks"; else fail "scripts/ui-legacy.txt has lines $ref lacks (the baseline only shrinks): $added"; fi
  rm -f "$work.ref.txt"
fi

# 7c. what the guard used to miss
fresh
cat > "$work/Sources/PlantedMisses.swift" <<'EOF'
import SwiftUI
final class PlantedSub: QCFieldAreaView {}
final class PlantedSub2: PlantedSub {}
struct PlantedWrapped:
    View { var body: some View { Text("x") } }
struct PlantedStyle: LabelStyle {}
struct PlantedLayout: Layout {}
protocol PlantedProto: View {}
struct PlantedConformer: PlantedProto { var body: some View { Text("x") } }
final class PlantedSlider: NSSlider {}
final class PlantedLayer: CAShapeLayer {}
package struct PlantedPackage: View { var body: some View { Text("x") } }
nonisolated struct PlantedNonisolated: View { var body: some View { Text("x") } }
struct PlantedAfterString: View { static let u = "http://x"; var body: some View { Text("x") } }
enum PlantedA { struct Item: View { var body: some View { Text("a") } } }
enum PlantedB { struct Item: View { var body: some View { Text("b") } } }
/* struct PlantedInBlock: View {} */
let plantedString = "struct PlantedInString: View {}"
struct PlantedNotAView: ShapeStyle {}
enum PlantedKind: Anchor {}
class PlantedContainer { final class PlantedBase: NSView {}; final class PlantedSubN: PlantedBase {} }
extension PlantedContainer { final class PlantedExtSub: PlantedBase {} }
enum PlantedOther { final class PlantedBad: PlantedBase {} }
struct PlantedBrace { } struct PlantedAfterBrace: View { var body: some View { Text("x") } }
EOF
out="$(guard 2>&1)"; rc=$?
ok=1
for t in PlantedSub PlantedSub2 PlantedWrapped PlantedStyle PlantedLayout PlantedProto PlantedConformer PlantedSlider PlantedLayer PlantedPackage PlantedNonisolated PlantedAfterString 'Item' 'Item#2'; do
  grep -q "view type $t in Sources/PlantedMisses.swift" <<< "$out" || { ok=0; echo "  missed $t"; }
done
for t in PlantedBase PlantedSubN PlantedExtSub PlantedAfterBrace; do
  grep -q "view type $t in Sources/PlantedMisses.swift" <<< "$out" || { ok=0; echo "  missed $t (a nested view and its sibling subclasses, a declaration after a })"; }
done
for t in PlantedInBlock PlantedInString PlantedNotAView PlantedKind PlantedBad; do grep -q "$t" <<< "$out" && { ok=0; echo "  wrongly flagged $t"; }; done
if [ "$rc" != 0 ] && [ "$ok" = 1 ]; then pass "the guard sees view-parent subclasses (to a fixed point), wrapped headers, *Style, Layout, a local view protocol and its conformers, NSSlider, CALayer, package/nonisolated, same-named nested types; it ignores comments and strings; a nested view type is a parent for the types beside it and in it (class C { class Base: NSView; class Sub: Base }) but not at top level (enum Kind: Anchor is not a view); a type declared after a }"
else fail "planted misses: rc=$rc ok=$ok out=$out"; fi

# 7e. raw strings: #"..."# closes only on a quote and its hashes, and a backslash is an escape only with the hashes
fresh
cat > "$work/Sources/PlantedRaw.swift" <<'EOF'
import SwiftUI
let rawOne = #"a \"# ; struct PlantedAfterRaw: View { var body: some View { Text("x") } }
let rawTwo = #"say "hi" struct PlantedInRaw: View"#
let rawThree = ##"a "# b \##(rawTwo) struct PlantedInRaw2: View"##
let rawFour = #"""
struct PlantedInRawMulti: View {}
"""#
let rawFive = #"a \#" struct PlantedInRawEscape: View"#
let rawSix = #"\#(rawOne) struct PlantedInRawInterp: View"#
struct PlantedAfterRawStrings: View { var body: some View { Text("y") } }
EOF
out="$(guard 2>&1)"; rc=$?
ok=1
for t in PlantedAfterRaw PlantedAfterRawStrings; do grep -q "view type $t in Sources/PlantedRaw.swift" <<< "$out" || { ok=0; echo "  missed $t"; }; done
for t in PlantedInRaw PlantedInRaw2 PlantedInRawMulti PlantedInRawEscape PlantedInRawInterp; do grep -q "view type $t in" <<< "$out" && { ok=0; echo "  wrongly flagged $t"; }; done
if [ "$rc" != 0 ] && [ "$ok" = 1 ]; then pass "raw strings: a view declared after a raw string that ends in \\\" is seen, text inside raw strings is not"
else fail "raw strings: rc=$rc ok=$ok out=$out"; fi
for form in 'import SwiftUI;' 'import struct SwiftUI.Text' '@_exported import SwiftUI'; do
  fresh
  printf '%s\nlet plantedValue = 1\n' "$form" > "$work/Sources/PlantedForm.swift"
  out="$(guard 2>&1)"; rc=$?
  if [ "$rc" != 0 ] && grep -q "PlantedForm.swift imports SwiftUI" <<< "$out"; then pass "a new file with \`$form\` fails"; else fail "SwiftUI import form not seen: $form (rc=$rc)"; fi
done
fresh
printf 'import AppKit\n// import SwiftUI in a comment\nlet plantedText = "import SwiftUI"\n' > "$work/Sources/PlantedQuiet.swift"
if guard > /dev/null 2>&1; then pass "AppKit alone, and SwiftUI named in a comment or a string, are no SwiftUI import"; else fail "a comment or string was read as an import"; fi

# 7d. the stamp holds the recipe: a changed target, or a changed build function, is a different stamp
hashes="$( . "$repo/scripts/modules.sh" || exit 1
  srcs="$(ls "$repo/$ui_module_dir"/*.swift)"
  hash() { printf '%s\n' "$srcs" | _module_hash probe "$repo/build/checks/uiguard-stamp" "" _bm_swiftc -Onone; }
  a="$(hash)"; a2="$(hash)"
  kit_target="arm64-apple-macos14.0"; b="$(hash)"
  kit_target="arm64-apple-macos13.0"
  _bm_swiftc() { echo changed; }; c="$(hash)"
  echo "$a $a2 $b $c" )"
set -- $hashes
if [ "$#" = 4 ] && [ "$1" = "$2" ] && [ "$1" != "$3" ] && [ "$1" != "$4" ]; then pass "the stamp is steady, and changes with -target and with the build function's text"; else fail "stamp recipe check: $hashes"; fi

# 8. the import lint (scripts/module-lint.sh): the real module passes; each planted rule fails
lint="$repo/scripts/module-lint.sh"
if "$lint" "$repo/$ui_module_dir" > /dev/null 2>&1; then pass "the UI module passes its import lint"; else fail "the real UI module fails its import lint"; fi
for rule in 'import Runs' 'import ClaudeAuth' 'import Combine' 'let d = UserDefaults.standard' '@AppStorage("k") var k = 1' 'let m = FileManager.default' 'let p = Process()' \
            'let w = NSWorkspace.shared' 'let n = DistributedNotificationCenter.default()' 'let o = NSOpenPanel()' 'let s = NSSavePanel()' \
            'let q = DispatchQueue.global()' 'let m = QuickChatModel.shared' 'NSApp.terminate(nil)' '@SceneStorage("k") var k = 1' \
            'import SwiftUI; import Runs' 'import struct Runs.Thing' 'let w = NSApplication.shared' 'let s = "\(UserDefaults.standard)"' \
            'let r = #"a \"# ; let d = UserDefaults.standard' 'let r = ##"a "# b"## ; let d = FileManager.default' 'let r = #"\#(UserDefaults.standard)"#' \
            'let r = QCTranscriberRun(locale: l, installFirst: false)' 'let e = await QCVoice.choose(s, mode: .auto)' 'let v = QCAppleVoice()' \
            'let s = QCVoiceSystem.make(keyboardLanguage: { nil })' 'var r: QCVoiceRecognizing?' 'var v: QCVoiceSpeaking?' 'let w = QCDictationWatch(listen: true)' \
            'let u = QCDictation.systemState()' 'let e = AVAudioEngine()' 'let s = AVSpeechSynthesizer()' 'let t = SpeechTranscriber.isAvailable' \
            'let a = SpeechAnalyzer(modules: [])' 'let ok = NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil)'; do
  rm -rf "$work/mod"; mkdir -p "$work/mod"
  printf 'import SwiftUI\n// import Runs in a comment is fine\n%s\n' "$rule" > "$work/mod/Planted.swift"
  if "$lint" "$work/mod" > /dev/null 2>&1; then fail "the import lint accepted: $rule"; else pass "the import lint refuses: $rule"; fi
done
rm -rf "$work/mod"; mkdir -p "$work/mod"
cat > "$work/mod/Ok.swift" <<'EOF'
import SwiftUI
import AppKit
import Foundation
import cl_ui
import ProfileCore
import AddressPrivacy
import MenuRows
import cl_speech
import struct SwiftUI.Text
// UserDefaults in a comment is fine, and so is QCTranscriberRun
let language = QCVoiceLanguage(id: "uk", group: .dictation)
let unavailable: QCDictationUnavailable? = nil
let engineWord = "QCVoice.choose and QCAppleVoice are only words here"
/* and FileManager in a block comment,
   /* nested */ and Process() after it */
let ok = 1
let word = "FileManager.default, UserDefaults, NSApp.x and .shared are only words here"
let rawWord = #"say "UserDefaults" and \"Process()" here"#
let rawTwo = ##"a "# FileManager \#(x) is still a string"##
let multi = """
  Process() NSWorkspace.shared
  """
let fonts = NSFontManager.shared
let colours = NSColorPanel.shared
EOF
if "$lint" "$work/mod" > /dev/null 2>&1; then pass "the import lint accepts the allowed imports (cl_ui among them), words in comments and strings, and NSFontManager/NSColorPanel .shared"; else fail "the import lint refused allowed code: $("$lint" "$work/mod" 2>&1)"; fi

# 8b. the speech module's import lint (scripts/module-lint.sh <dir> speech): the real module passes; no UI, no app state, no file
speech_dir="$repo/Modules/cl_speech"
if "$lint" "$speech_dir" speech > /dev/null 2>&1; then pass "cl_speech passes its import lint"; else fail "the real cl_speech module fails its import lint: $("$lint" "$speech_dir" speech 2>&1)"; fi
for rule in 'import SwiftUI' 'import AppKit' 'import cl_ui' 'import quick_ui' 'import Runs' 'import ClaudeAuth' 'import ProfileCore' 'import Carbon.HIToolbox' \
            'import struct SwiftUI.Text' 'import SwiftUI; import Foundation' 'let d = UserDefaults.standard' '@AppStorage("k") var k = 1' \
            'let m = FileManager.default' 'let f = try AVAudioFile(forWriting: u, settings: [:])' 'let h = FileHandle.nullDevice' \
            'let t = NSTemporaryDirectory()' 'let s = "\(UserDefaults.standard)"' 'CFPreferencesSetAppValue(k as CFString, v, d as CFString)' \
            'CFPreferencesSetValue(k as CFString, v, d as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)' \
            'let d = kCFPreferencesCurrentApplication' 'let p = Process()' 'let s = URLSession.shared' 'try data.write(to: u)' \
            'try text.write(toFile: p, atomically: true, encoding: .utf8)' 'let u = URL(fileURLWithPath: "/tmp/x")'; do
  rm -rf "$work/mod"; mkdir -p "$work/mod"
  printf 'import Foundation\n// import SwiftUI in a comment is fine\n%s\n' "$rule" > "$work/mod/Planted.swift"
  if "$lint" "$work/mod" speech > /dev/null 2>&1; then fail "the speech lint accepted: $rule"; else pass "the speech lint refuses: $rule"; fi
done
rm -rf "$work/mod"; mkdir -p "$work/mod"
cat > "$work/mod/Ok.swift" <<'EOF'
import AVFoundation
import Foundation
import NaturalLanguage
import Speech
// import SwiftUI and UserDefaults in a comment are fine
let center = DistributedNotificationCenter.default()
let engine = AVAudioEngine.self
let flag = CFPreferencesCopyAppValue("Dictation Enabled" as CFString, "com.apple.assistant.support" as CFString)
let cores = ProcessInfo.processInfo.activeProcessorCount
let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
let word = "import AppKit, UserDefaults and FileManager are only words here"
EOF
if "$lint" "$work/mod" speech > /dev/null 2>&1; then pass "the speech lint accepts Apple's audio and speech frameworks, DistributedNotificationCenter, reading a system preference (CFPreferencesCopyAppValue), ProcessInfo, and words in comments and strings"; else fail "the speech lint refused allowed code: $("$lint" "$work/mod" speech 2>&1)"; fi
if "$lint" "$work/mod" nonsense > /dev/null 2>&1; then fail "the lint accepted an unknown kind"; else pass "the lint refuses an unknown kind"; fi

# 9. no type of ours takes a cl_ui name (CLAUDE.md): a type of the app's own with a cl_ui public type's name would shadow the
# import without a word. The names are the top-level public types of the vendored copy; Sources/ and Modules/ (any nesting)
# declare none of them. A planted `struct LED` is found.
shadow() {   # shadow DIR...: prints "file:line: declaration" for each declaration of a cl_ui public type's name under DIR...
  local names n
  names="$(grep -hoE '^public[[:space:]]+(final[[:space:]]+)?(struct|enum|class|protocol|typealias)[[:space:]]+[A-Za-z_][A-Za-z0-9_]*' -r --include='*.swift' "$repo"/Vendor/cl_ui-*/Sources | awk '{print $NF}' | sort -u)"
  [ -n "$names" ] || { echo "no public type names found in Vendor/cl_ui-*/Sources"; return 0; }
  for n in $names; do
    grep -rnE "^[[:space:]]*((public|internal|private|fileprivate|final)[[:space:]]+)*(struct|enum|class|protocol|typealias)[[:space:]]+$n([^A-Za-z0-9_]|$)" --include='*.swift' "$@" 2>/dev/null
  done
}
hits="$(shadow "$repo/Sources" "$repo/Modules")"
if [ -z "$hits" ]; then pass "no type in Sources/ or Modules/ takes a cl_ui public type's name"; else fail "a type takes a cl_ui name (it would shadow the import): $hits"; fi
rm -rf "$work/shadow"; mkdir -p "$work/shadow"
printf 'import SwiftUI\nstruct LED: View { var body: some View { EmptyView() } }\n' > "$work/shadow/Planted.swift"
if [ -n "$(shadow "$work/shadow")" ]; then pass "a planted struct LED is seen as a cl_ui name"; else fail "a planted struct named like a cl_ui type was not seen"; fi

rm -rf "$work" "$work.standin.txt" "$repo/build/checks/uiguard-stamp"
[ "$fails" = 0 ] && echo "uiguard: all passed" || echo "uiguard: $fails FAILED"
exit "$fails"
