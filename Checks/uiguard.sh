#!/usr/bin/env bash
# The UI guard's checks (scripts/ui-guard.sh, scripts/module-lint.sh): the real tree passes with no view type and no SwiftUI file in
# Sources/; in a temporary copy each planted SwiftUI view, AppKit view, panel or menu, extension conformance, subclass of one of the
# UI module's own classes, alias in between and SwiftUI import fails with the plain message, whichever file it lands in; what is no
# view passes; a list of allowed views can't come back; and the UI module's import lint refuses a planted UserDefaults, FileManager,
# `.shared`, `import Runs` and an unlisted import, and accepts the real module; the speech module's lint (cl_speech: Apple's audio and
# speech frameworks only, no UI, no UserDefaults, no file) does the same; and the sources' lint (scripts/source-lint.sh) refuses a
# planted shared or default URL session and shared URL cache. No compile, no app, nothing outside build/.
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

fresh() {   # a copy of what the guard reads: Sources/, the UI module and the scripts
  rm -rf "$work"; mkdir -p "$work/scripts" "$work/$(dirname "$ui_module_dir")"
  cp -R "$repo/Sources" "$work/Sources"
  cp -R "$repo/$ui_module_dir" "$work/$ui_module_dir"
  cp "$repo"/scripts/ui-guard.sh "$repo"/scripts/ui-module.sh "$repo"/scripts/swift-scan.awk "$work/scripts/"
}
guard() { "$work/scripts/ui-guard.sh" --root "$work" "$@"; }
message="New UI goes in $ui_module_dir/ (module $ui_module_name), not Sources/. See CLAUDE.md."
# planted NAME FILE TYPE...: the guard fails with the message and names every TYPE in FILE
planted() {
  local name="$1" file="$2" out rc ok=1 t; shift 2
  out="$(guard 2>&1)"; rc=$?
  grep -qF "$message" <<< "$out" || { ok=0; echo "  no message"; }
  for t in "$@"; do grep -qxF "  view type $t in $file" <<< "$out" || { ok=0; echo "  missed $t"; }; done
  if [ "$rc" != 0 ] && [ "$ok" = 1 ]; then pass "$name"; else fail "$name: rc=$rc out=$out"; fi
}
# quiet NAME: the guard passes
quiet() { local out; if out="$(guard 2>&1)"; then pass "$1"; else fail "$1: $out"; fi; }
# an app file the checks plant in (any would do: none has a view)
app_file="Sources/ChatWiring.swift"
[ -f "$repo/$app_file" ] || { echo "FAIL no $app_file to try the guard on"; exit 1; }

# 1. the real tree passes, and holds nothing
real="$("$repo/scripts/ui-guard.sh" 2>&1)"; rc=$?
if [ "$rc" = 0 ] && grep -qF "0 view types, 0 SwiftUI files" <<< "$real"; then pass "the real tree passes ($real)"; else fail "the real tree fails the guard: $real"; fi
if [ -z "$("$repo/scripts/ui-guard.sh" --list)" ]; then pass "--list prints nothing for the real tree"; else fail "--list: $("$repo/scripts/ui-guard.sh" --list)"; fi
if [ ! -e "$repo/scripts/ui-legacy.txt" ]; then pass "no list of allowed views (scripts/ui-legacy.txt is gone)"; else fail "scripts/ui-legacy.txt is still here"; fi
# (and the scanner does see views: the module's own, so that a reader that sees nothing can't pass for an empty Sources/)
n="$(awk -v mode=scan -f "$repo/scripts/swift-scan.awk" "$repo/$ui_module_dir"/*.swift | grep -c '^type ')"
if [ "$n" -gt 100 ]; then pass "the scanner sees the UI module's views ($n)"; else fail "the scanner sees only $n view types in $ui_module_dir"; fi
fresh; rm -rf "${work:?}/$ui_module_dir"
out="$(guard 2>&1)"; rc=$?
if [ "$rc" != 0 ] && grep -q "no view type found" <<< "$out"; then pass "with no UI module to read the guard fails, it doesn't pass unseeing"; else fail "no UI module: rc=$rc out=$out"; fi

# 2. SwiftUI views: in a new file, in an app file that imports no SwiftUI, in a folder below Sources/
fresh
cat > "$work/Sources/PlantedView.swift" <<'PLANT'
import SwiftUI
struct PlantedBadge: View { var body: some View { Text("x") } }
PLANT
planted "a planted SwiftUI view in a new file fails with the message" Sources/PlantedView.swift PlantedBadge
out="$(guard --list)"
if [ "$out" = $'Sources/PlantedView.swift\nSources/PlantedView.swift PlantedBadge' ]; then pass "--list names it and its file"; else fail "--list on a planted view: $out"; fi
fresh
cat >> "$work/$app_file" <<'PLANT'

struct PlantedRow: View { var body: some View { Text("y") } }
public struct PlantedGeneric<Content: View>: View { let c: Content; public var body: some View { c } }
PLANT
planted "planted SwiftUI views in an app file fail (plain, generic)" "$app_file" PlantedRow PlantedGeneric
fresh
mkdir -p "$work/Sources/Deeper"
printf 'import SwiftUI\nstruct PlantedDeep: View { var body: some View { Text("x") } }\n' > "$work/Sources/Deeper/Planted.swift"
planted "a view in a folder below Sources/ fails" Sources/Deeper/Planted.swift PlantedDeep

# 3. AppKit: a subclass of a view, panel, window, menu, control or layer; of one of the module's own classes; by an alias, or by a chain
fresh
cat >> "$work/$app_file" <<'PLANT'

final class PlantedNSView: NSView {}
class PlantedPanel: NSPanel {}
final class PlantedMenu: NSMenu {}
final class PlantedWindow: NSWindow, NSWindowDelegate {}
final class PlantedController: NSViewController {}
final class PlantedHost: NSHostingView<PlantedRoot> {}
final class PlantedButton: AppKit.NSButton {}
final class PlantedText: NSTextView {}
final class PlantedSearch: NSSearchField {}
final class PlantedLayer: CAShapeLayer {}
PLANT
planted "planted AppKit subclasses fail (a view, panel, menu, window, controller, hosting view, button, text view, search field, layer)" "$app_file" \
  PlantedNSView PlantedPanel PlantedMenu PlantedWindow PlantedController PlantedHost PlantedButton PlantedText PlantedSearch PlantedLayer
fresh
cat > "$work/Sources/PlantedAliases.swift" <<'PLANT'
import AppKit
typealias PlantedAlias = NSPanel
typealias PlantedChain = PlantedAlias
typealias PlantedLong
    = PlantedChain
fileprivate typealias PlantedHosting<T> =
    NSHostingView<T>
final class PlantedByAlias: PlantedAlias {}
final class PlantedByChain: PlantedChain {}
final class PlantedByLong: PlantedLong {}
final class PlantedByGeneric: PlantedHosting<Int> {}
enum PlantedSpace { typealias Base = NSView; final class PlantedInside: Base {} }
final class PlantedByScope: PlantedSpace.Base {}
PLANT
planted "a subclass by a typealias fails: one, a chain, over two lines, a generic one, a nested one" Sources/PlantedAliases.swift \
  PlantedByAlias PlantedByChain PlantedByLong PlantedByGeneric PlantedInside PlantedByScope
out="$(guard 2>&1)"
if grep -qE 'view type Planted(Alias|Chain|Long|Hosting) ' <<< "$out"; then fail "an alias itself was named: $out"; else pass "…and the alias itself is no view type"; fi
fresh
printf 'import AppKit\npublic class PlantedModuleBase: NSView {}\npublic typealias PlantedModuleAlias = PlantedModuleBase\n' > "$work/$ui_module_dir/PlantedModuleBase.swift"
cat > "$work/Sources/PlantedOfModule.swift" <<PLANT
import $ui_module_name
final class PlantedOfModule: PlantedModuleBase {}
final class PlantedOfModuleAlias: PlantedModuleAlias {}
final class PlantedOfModuleNamed: $ui_module_name.PlantedModuleBase {}
typealias PlantedOwn = PlantedModuleAlias
final class PlantedOfOwnAlias: PlantedOwn {}
PLANT
planted "a subclass of one of the UI module's own classes fails: by its name, the module's alias, the module named in front, an alias of the alias" \
  Sources/PlantedOfModule.swift PlantedOfModule PlantedOfModuleAlias PlantedOfModuleNamed PlantedOfOwnAlias
fresh
printf 'import %s\nfinal class PlantedPanelToo: QuickChatPanel {}\nfinal class PlantedFieldToo: QCTextView {}\n' "$ui_module_name" > "$work/Sources/PlantedReal.swift"
planted "…and of the real ones (the chat's panel, the field's text view)" Sources/PlantedReal.swift PlantedPanelToo PlantedFieldToo

# 3b. a framework's own view (WebKit, PDFKit): none is let through, whatever its name and its file; the page's web view,
#     QCPreviewWebView, is the preview plug-in's (PlugIns/QuickHTMLPreview/WebView.swift) and fails like any other in Sources/
preview="Sources/HTMLPreview.swift" plugin_view="PlugIns/QuickHTMLPreview/WebView.swift"
fresh
printf 'import WebKit\nfinal class PlantedWeb: WKWebView {}\n' > "$work/Sources/PlantedWebFile.swift"
planted "a planted WKWebView subclass in another file fails" Sources/PlantedWebFile.swift PlantedWeb
fresh
printf '\nfinal class PlantedWeb: WKWebView {}\n' >> "$work/$preview"
planted "…and in Sources/HTMLPreview.swift itself" "$preview" PlantedWeb
fresh
printf 'import WebKit\ntypealias PlantedWebAlias = WKWebView\nfinal class PlantedWebByAlias: PlantedWebAlias {}\n' > "$work/Sources/PlantedWebFile.swift"
planted "…and by a typealias of WKWebView" Sources/PlantedWebFile.swift PlantedWebByAlias
fresh
printf 'import WebKit\nfinal class QCPreviewWebView: WKWebView {}\nclass PlantedWebSub: QCPreviewWebView {}\ntypealias PlantedPreviewAlias = QCPreviewWebView\nclass PlantedWebSubAlias: PlantedPreviewAlias {}\n' > "$work/Sources/PlantedWebFile.swift"
planted "a QCPreviewWebView: WKWebView fails, and so do its subclasses, direct and by a typealias" Sources/PlantedWebFile.swift QCPreviewWebView PlantedWebSub PlantedWebSubAlias
fresh
printf '\nfinal class QCPreviewWebView: WKWebView {}\n' >> "$work/$preview"
planted "a QCPreviewWebView: WKWebView in $preview, where one was once allowed, fails" "$preview" QCPreviewWebView
fresh
printf '\nfinal class QCPreviewWebView: WebKit.WKWebView {}\n' >> "$work/$preview"
planted "…and with its module named in front" "$preview" QCPreviewWebView
fresh
printf '\nfinal class QCPreviewWebView: NSView {}\n' >> "$work/$preview"
planted "…and one that inherits from NSView" "$preview" QCPreviewWebView
fresh
printf '\nenum PlantedNest { final class QCPreviewWebView: WKWebView {} }\n' >> "$work/$preview"
planted "…and a nested one" "$preview" QCPreviewWebView
fresh
cp "$repo/$plugin_view" "$work/Sources/PlantedWebFile.swift"
planted "the plug-in's own web view, moved back into Sources/, fails" Sources/PlantedWebFile.swift QCPreviewWebView
fresh
printf 'import PDFKit\nfinal class PlantedPDF: PDFView {}\nfinal class PlantedPDFThumb: PDFThumbnailView {}\n' > "$work/Sources/PlantedPDFFile.swift"
planted "planted PDFKit views fail" Sources/PlantedPDFFile.swift PlantedPDF PlantedPDFThumb

# 3c. it fails closed: a Sources/ with no Swift file, or one that can't be read in full, is no pass
fresh
find "$work/Sources" -type f -name '*.swift' -delete
out="$(guard 2>&1)"; rc=$?
if [ "$rc" != 0 ] && grep -q "no .swift file in" <<< "$out"; then pass "a Sources/ with no Swift file fails"; else fail "empty Sources/: rc=$rc out=$out"; fi
fresh
mkdir "$work/Sources/Locked" && chmod 000 "$work/Sources/Locked"
out="$(guard 2>&1)"; rc=$?
chmod 755 "$work/Sources/Locked"
if [ "$rc" != 0 ] && grep -q "find failed" <<< "$out"; then pass "a folder below Sources/ that can't be read fails"; else fail "unreadable folder: rc=$rc out=$out"; fi

# 4. a conformance given in an extension
fresh
cat >> "$work/$app_file" <<'PLANT'

extension Int: View { public var body: some View { Text("z") } }
extension PlantedElsewhere: @MainActor NSViewRepresentable {}
extension PlantedOther
    : Equatable, ViewModifier {}
struct PlantedBefore {} ; extension PlantedInline: ButtonStyle {}
typealias PlantedLook = View
extension PlantedByLook: PlantedLook {}
PLANT
planted "conformances given in extensions fail (View, NSViewRepresentable, over two lines, after a semicolon, by an alias)" "$app_file" \
  Int PlantedElsewhere PlantedOther PlantedInline PlantedByLook

# 5. a file that imports SwiftUI but declares no view, in every form of the import
for form in 'import SwiftUI' 'import SwiftUI;' 'import struct SwiftUI.Text' '@_exported import SwiftUI' '@preconcurrency import SwiftUI' 'internal import SwiftUI' \
            '@_spi(Private) import SwiftUI' 'import AppKit; import SwiftUI' 'import SwiftUICore'; do
  fresh
  printf '%s\nlet plantedValue = 1\n' "$form" > "$work/Sources/PlantedForm.swift"
  out="$(guard 2>&1)"; rc=$?
  if [ "$rc" != 0 ] && grep -qF "$message" <<< "$out" && grep -q "Sources/PlantedForm.swift imports SwiftUI" <<< "$out"; then pass "a file with \`$form\` fails"; else fail "SwiftUI import form not seen: $form (rc=$rc)"; fi
done

# 6. what is no view: an app's own types, hosting a view of the module, an init or a constant added to one, words in comments and strings
fresh
cat >> "$work/$app_file" <<'PLANT'

final class PlantedModel: ObservableObject {}
final class PlantedDelegate: NSObject, NSWindowDelegate, NSTextViewDelegate, NSMenuDelegate {}
enum PlantedEnum: String { case a }
extension QuickChatRoot { static let plantedWidth = 1 }
func plantedPanel() -> NSPanel { let p = NSPanel(); p.contentView = QuickChatHostingView(rootView: plantedRoot); return p }
typealias PlantedMenuType = NSMenu
typealias PlantedDone = (String?) -> Void
enum PlantedKind: Anchor {}
PLANT
quiet "a model, a delegate, an enum, an extension with no conformance, a hosted view, a type's other name and a name that only a nested view has are no view types"
fresh
printf 'import AppKit\n// import SwiftUI in a comment\nlet plantedText = "import SwiftUI"\nlet plantedOther = "struct PlantedInString: View {}"\n/* struct PlantedInBlock: View {} */\n' > "$work/Sources/PlantedQuiet.swift"
quiet "AppKit alone, and SwiftUI or a view named in a comment or a string, pass"
fresh
cat > "$work/Sources/PlantedFormat.swift" <<'PLANT'
import Foundation
struct PlantedFormat: FormatStyle {
    func format(_ value: Int) -> String { "x" }
}
struct PlantedStyleNotView: ParseableFormatStyle, ShapeStyle {}
PLANT
quiet "a Foundation FormatStyle (and a ShapeStyle) is no view type"

# 7. there is no way to list a view as allowed: the old list fails the guard by its presence, empty or naming the view, and so does
#    the old key that rewrote it
fresh
printf 'import SwiftUI\nstruct PlantedListed: View { var body: some View { Text("x") } }\n' > "$work/Sources/PlantedListed.swift"
printf 'file Sources/PlantedListed.swift\ntype Sources/PlantedListed.swift PlantedListed\n' > "$work/scripts/ui-legacy.txt"
planted "a view named in a scripts/ui-legacy.txt fails all the same" Sources/PlantedListed.swift PlantedListed
rm "$work/Sources/PlantedListed.swift"; : > "$work/scripts/ui-legacy.txt"
out="$(guard 2>&1)"; rc=$?
if [ "$rc" != 0 ] && grep -q "ui-legacy.txt is back" <<< "$out"; then pass "a scripts/ui-legacy.txt that comes back fails, empty too"; else fail "a list came back: rc=$rc out=$out"; fi
rm "$work/scripts/ui-legacy.txt"
guard --update-baseline > /dev/null 2>&1; rc=$?
if [ "$rc" = 64 ] && [ ! -e "$work/scripts/ui-legacy.txt" ]; then pass "--update-baseline is no option any more and writes nothing"; else fail "--update-baseline: rc=$rc"; fi

# 7c. the parents the scanner reads
fresh
cat > "$work/Sources/PlantedMisses.swift" <<'PLANT'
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
PLANT
planted "view-parent subclasses (to a fixed point), wrapped headers, *Style, Layout, a local view protocol and its conformers, NSSlider, CALayer, package/nonisolated, same-named nested types, a nested view and its sibling subclasses and a type after a } all fail" \
  Sources/PlantedMisses.swift PlantedSub PlantedSub2 PlantedWrapped PlantedStyle PlantedLayout PlantedProto PlantedConformer PlantedSlider PlantedLayer PlantedPackage \
  PlantedNonisolated PlantedAfterString Item 'Item#2' PlantedBase PlantedSubN PlantedExtSub PlantedAfterBrace
out="$(guard 2>&1)"; ok=1
for t in PlantedInBlock PlantedInString PlantedNotAView PlantedKind PlantedBad; do grep -q "$t" <<< "$out" && { ok=0; echo "  wrongly flagged $t"; }; done
if [ "$ok" = 1 ]; then pass "beside them, a comment, a string, a ShapeStyle and a nested view's name used where it isn't seen are not named"; else fail "the guard named what is no view: $out"; fi
fresh
cat > "$work/Sources/PlantedParents.swift" <<'PLANT'
import SwiftUI
struct PlantedActorView: @MainActor View { var body: some View { Text("x") } }
struct PlantedEquatableView: View & Equatable { var body: some View { Text("x") } }
struct PlantedSendable: Equatable & View { var body: some View { Text("x") } }
struct PlantedEffect: GeometryEffect { var animatableData: Double = 0; func effectValue(size: CGSize) -> ProjectionTransform { .init() } }
struct PlantedTransition: Transition { func body(content: Content, phase: TransitionPhase) -> some View { content } }
struct PlantedScene: Scene { var body: some Scene { WindowGroup { Text("x") } } }
struct PlantedCommands: Commands { var body: some Commands { EmptyCommands() } }
struct PlantedToolbar: ToolbarContent { var body: some ToolbarContent { ToolbarItem { Text("x") } } }
struct PlantedPreview: PreviewProvider { static var previews: some View { Text("x") } }
struct PlantedToggle: ToggleStyle { func makeBody(configuration: Configuration) -> some View { Text("x") } }
struct PlantedQualified: SwiftUI.View { var body: some View { Text("x") } }
PLANT
planted "an attribute before a parent (@MainActor View), a composition (View & Equatable), GeometryEffect, Transition, Scene, Commands, ToolbarContent, PreviewProvider, a SwiftUI style and SwiftUI.View all fail" \
  Sources/PlantedParents.swift PlantedActorView PlantedEquatableView PlantedSendable PlantedEffect PlantedTransition PlantedScene PlantedCommands PlantedToolbar PlantedPreview PlantedToggle PlantedQualified

# 7e. raw strings: #"..."# closes only on a quote and its hashes, and a backslash is an escape only with the hashes
fresh
cat > "$work/Sources/PlantedRaw.swift" <<'PLANT'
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
PLANT
planted "raw strings: a view declared after a raw string that ends in \\\" is seen" Sources/PlantedRaw.swift PlantedAfterRaw PlantedAfterRawStrings
out="$(guard 2>&1)"; ok=1
for t in PlantedInRaw PlantedInRaw2 PlantedInRawMulti PlantedInRawEscape PlantedInRawInterp; do grep -q "view type $t in" <<< "$out" && { ok=0; echo "  wrongly flagged $t"; }; done
if [ "$ok" = 1 ]; then pass "…and text inside raw strings is not"; else fail "raw strings: $out"; fi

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

# 10. the sources' network rule (scripts/source-lint.sh ROOT): a copy of what it reads passes; Foundation's shared or default URL
# session and its shared URL cache are refused in the app, a module, the plug-in and a tool; words in a comment are fine
lint_tree() {
  rm -rf "$work"; mkdir -p "$work"
  cp -R "$repo/Sources" "$repo/Modules" "$repo/PlugIns" "$repo/Tools" "$work/"
}
network="network lint: the shared or default URL session or the shared URL cache is used"
lint_tree
if out="$("$repo/scripts/source-lint.sh" "$work" 2>&1)"; then pass "a copy of the sources passes the source lint"; else fail "a copy of the sources fails the source lint: $out"; fi
for planted_file in Sources/Planted.swift "$ui_module_dir/Planted.swift" PlugIns/QuickHTMLPreview/Planted.swift Tools/render/Planted.swift; do
  for use in 'let s = URLSession.shared' 'let c = URLSessionConfiguration.default' 'URLCache.shared.removeAllCachedResponses()'; do
    lint_tree
    printf 'import Foundation\n%s\n' "$use" > "$work/$planted_file"
    out="$("$repo/scripts/source-lint.sh" "$work" 2>&1)"; rc=$?
    if [ "$rc" != 0 ] && grep -qF "$network" <<< "$out" && grep -qF "Planted.swift:2:$use" <<< "$out"; then pass "the source lint refuses in $planted_file: $use"
    else fail "the source lint accepted in $planted_file: $use (rc=$rc out=$out)"; fi
  done
done
lint_tree
printf 'import Foundation\n// URLSession.shared, URLSessionConfiguration.default and URLCache.shared in a comment are fine\nlet c = URLSessionConfiguration.ephemeral\n' > "$work/Sources/Planted.swift"
if out="$("$repo/scripts/source-lint.sh" "$work" 2>&1)"; then pass "the source lint accepts an ephemeral session, and the names in a comment"; else fail "the source lint refused allowed code: $out"; fi

rm -rf "$work" "$repo/build/checks/uiguard-stamp"
[ "$fails" = 0 ] && echo "uiguard: all passed" || echo "uiguard: $fails FAILED"
exit "$fails"
