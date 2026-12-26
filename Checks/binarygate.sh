#!/usr/bin/env bash
# The checks of the gate on the shipped program (scripts/check-binary.sh): a small made-up program that is what it should be
# passes, and one with each thing it must refuse fails for that thing.
#   stage A   agent-usage's sign-in calls, a call of Security's beyond APIKeyStore.swift's four, a constant of Security's it doesn't use, a
#             type of cl_quick_render's, WebKit or PDFKit linked, the name of QC_PREVIEW_BUNDLE, no symbols at all; and in the preview
#             plug-in a call of Security's, a sign-in call, a picture's type. The same for agent-usage's library: the pinned one passes, wherever it
#             lies; one with a sign-in call is refused, by whatever of its bytes says so, in AGENT_USAGE_LOCAL's folder, in Vendor/ and also
#             with a pin that names it
#   stage B   a byte over the ceiling, a stripped program without the one stage A reads, another link than that one, the same LC_UUID
#             written into another, one that isn't stripped, one that exports symbols, an app changed after it was signed; an app with no
#             preview plug-in, with a link in its place, on the way to it or in it, or with one that isn't stage A's, isn't stripped, exports,
#             was changed or is of another version
# Of all that nothing is run; clang, ar, strip and codesign only. Then one program that is (Checks/binarygate/main.swift): the
# app's plug-in loader as the app is compiled, which takes the app's own plug-in alone, whatever QC_PREVIEW_BUNDLE says.
#   Checks/binarygate.sh
set -uo pipefail
unset AGENT_USAGE_LOCAL                                                # the pinned library, but where a check below names another
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
work="$repo/build/checks/binarygate-work"
rm -rf "$work"; mkdir -p "$work"
"$repo/scripts/vendor.sh" --check usage > /dev/null || exit 1          # the gate reads the pinned library too
fails=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; fails=$((fails + 1)); }
planted() { # name, C lines
  { printf '#include <Security/Security.h>\nvoid au_v2_peek(void) {}\nint main(void) { return SecItemAdd(0, 0) + SecItemDelete(0); }\n'; printf '%s\n' "$2"; } > "$work/$1.c"
  clang -w -arch arm64 -mmacosx-version-min=13.0 -Wl,"${exports:--no_exported_symbols}" -o "$work/$1" "$work/$1.c" -framework Security -framework CoreFoundation \
    || fail "$1: no program built"
}
gate() { out="$("$repo/scripts/check-binary.sh" --stage-a "$work/$1" 2>&1)"; rc=$?; }
refusal() { # what it is, words of the one refusal the last run must have ended with
  if [ "$rc" = 1 ] && grep -qF -- "$2" <<<"$out" && [ "$(grep -c '^FAIL' <<<"$out")" = 1 ]; then pass "refused: $1"; else fail "$1: ended $rc: $out"; fi
}
refused() { gate "$1"; refusal "$1" "$2"; }     # name, words of the refusal

# ── stage A: the program with its symbols ──
# (with all that the app's own file uses)
uses='long store(void) { return SecItemUpdate(0, 0) + SecItemCopyMatching(0, 0) + (long)kSecAttrAccessible + (long)kSecAttrAccessibleWhenUnlockedThisDeviceOnly
  + (long)kSecAttrAccount + (long)kSecAttrComment + (long)kSecAttrLabel + (long)kSecAttrService + (long)kSecClass + (long)kSecClassGenericPassword + (long)kSecMatchLimit
  + (long)kSecMatchLimitOne + (long)kSecReturnAttributes + (long)kSecReturnData + (long)kSecValueData; }'
planted good "$uses"
gate good
if [ "$rc" = 0 ] && grep -q '^stage A: ok' <<<"$out" && ! grep -q '^stage B' <<<"$out"; then pass "a program with none of it passes"; else fail "good: ended $rc: $out"; fi
planted reads-usage 'char *au_claude_read(void) { return 0; }'
refused reads-usage "takes a sign-in's token"
planted hands-token 'void au_credential_provide(void) {}'
refused hands-token "takes a sign-in's token"
planted reads-with-kit 'void AgentUsageDirectReader(void) {}'
refused reads-with-kit "takes a sign-in's token"
planted other-security 'long other(void) { return (long)SecCopyErrorMessageString(0, 0); }'
refused other-security "beyond what APIKeyStore.swift does: SecCopyErrorMessageString"
planted syncs 'long syncs(void) { return (long)kSecAttrSynchronizable; }'
refused syncs "beyond what APIKeyStore.swift does: kSecAttrSynchronizable"
# (a great many of them, as the real tool has: the gate still says its word and goes on)
planted pictures "$(for i in $(seq 3000); do echo "void cl_quick15QuickChatRenderO$i(void) {}"; done)"
refused pictures "cl_quick_render's pictures"
# the program links WebKit or PDFKit: it calls something of theirs, as code would
links() { # name, framework, class
  printf '#import <%s/%s.h>\nvoid au_v2_peek(void) {}\nint main(void) { return [%s class] == nil; }\n' "$2" "$2" "$3" > "$work/$1.m"
  clang -w -arch arm64 -mmacosx-version-min=13.0 -Wl,-no_exported_symbols -Wl,-dead_strip_dylibs -o "$work/$1" "$work/$1.m" -framework Foundation -framework "$2" \
    || fail "$1: no program built"
}
links links-webkit WebKit WKWebView
refused links-webkit "links WebKit.framework"
links links-pdfkit PDFKit PDFDocument
refused links-pdfkit "links PDFKit.framework"
planted told 'const char *told = "QC_PREVIEW_BUNDLE";'
refused told "the program knows QC_PREVIEW_BUNDLE"
stripped() { cp "$work/$1" "$work/$2"; strip -x "$work/$2" 2> /dev/null || fail "$2: not stripped"; }     # name, the stripped copy's
stripped good good-stripped
refused good-stripped "nm shows no _au_v2_peek"

# ── stage B: the stripped one, beside the one stage A reads ──
both() { out="$("$repo/scripts/check-binary.sh" "$work/$1" "$work/$2" 2>&1)"; rc=$?; }     # the program that ships, the one with its symbols
uuid_of() { otool -l "$1" | awk '$1 == "uuid" { print $2 }'; }
both good-stripped good
if [ "$rc" = 0 ] && grep -q '^stage A: ok' <<<"$out" && grep -q '^size: .* bytes left' <<<"$out" && grep -q '^binary: ok' <<<"$out"; then pass "the same program, stripped, passes both stages"
else fail "good, both stages: ended $rc: $out"; fi
# a clean stripped program says nothing of itself: alone it is refused, also with itself in the other's place
both good-stripped no-such-program
refusal "a stripped program without the one stage A reads" "without stage A nothing is known"
both good-stripped good-stripped
refusal "a stripped program in the place of the one stage A reads" "nm shows no _au_v2_peek"
# what stage A refuses stays refused, stripped or not: stage B alone would pass it
stripped reads-usage reads-usage-stripped
both reads-usage-stripped reads-usage
refusal "a stripped program with a sign-in call" "takes a sign-in's token"
# another link: its LC_UUID says so; with stage A's LC_UUID written into it, its sections do (it imports what the good one does)
planted more-code "$uses int more(int n) { return n * 7 + 1; }"
stripped more-code more-code-stripped
both reads-usage-stripped good
if [ "$rc" = 1 ] && grep -qF "isn't $(uuid_of "$work/good"), stage A's" <<<"$out"; then pass "refused: another link than the one stage A read"; else fail "another link: ended $rc: $out"; fi
python3 - "$work/more-code-stripped" "$(uuid_of "$work/more-code")" "$(uuid_of "$work/good")" "$work/forged" <<'PY' || fail "no LC_UUID written"
import sys, uuid
path, old, new, to = sys.argv[1:]
data, old, new = open(path, "rb").read(), uuid.UUID(old).bytes, uuid.UUID(new).bytes
assert data.count(old) == 1
open(to, "wb").write(data.replace(old, new))
PY
[ "$(uuid_of "$work/forged")" = "$(uuid_of "$work/good")" ] || fail "the forged program hasn't the good one's LC_UUID"
both forged good
refusal "another program with stage A's LC_UUID written into it" "the sections of the program aren't those"
both good good
refusal "a program that isn't stripped" "the program isn't stripped"
exports=-export_dynamic planted exporting ''
stripped exporting exporting-stripped
both exporting-stripped exporting
refusal "a program that exports symbols" "the program exports 3 symbols"
# (stage A finds WebKit in both, so both say so)
stripped links-webkit links-webkit-stripped
both links-webkit-stripped links-webkit
if [ "$rc" = 1 ] && [ "$(grep -c '^FAIL.*links WebKit.framework' <<<"$out")" = 2 ]; then pass "refused: a stripped program that links WebKit, by both stages"; else fail "links WebKit, both stages: ended $rc: $out"; fi
# exactly the ceiling passes, one byte more doesn't
ceiling="$(sed -n 's/^ceiling=//p' "$repo/scripts/check-binary.sh")"
[ "$ceiling" = 6815744 ] || fail "the ceiling is $ceiling, not 6.5 MB"
size="$(($(wc -c < "$work/good-stripped")))"
for more in 0 1; do
  { cat "$work/good-stripped"; head -c "$((ceiling - size + more))" /dev/zero; } > "$work/plus-$more"
done
both plus-0 good
if [ "$rc" = 0 ] && grep -q "^size: $ceiling bytes, .*: 0 bytes left" <<<"$out"; then pass "exactly the ceiling is let through"; else fail "at the ceiling: ended $rc: $out"; fi
both plus-1 good
refusal "one byte over the ceiling" "1 bytes over its ceiling"
# an app: signed after the strip it passes, changed after the signing it doesn't. The plug-in with its symbols lies beside the
# program with its symbols, as build.sh leaves the two
plugin=QuickHTMLPreview
in_app="Contents/PlugIns/$plugin.bundle"
planted_plugin() { # Objective-C lines: the plug-in with its symbols
  { printf '#import <WebKit/WebKit.h>\n#include <Security/Security.h>\n@interface QCQuickHTMLPreviewPlugin : NSObject\n@end\n@implementation QCQuickHTMLPreviewPlugin\n- (id)web { return [WKWebView class]; }\n@end\n'
    printf '%s\n' "$1"; } > "$work/$plugin.m"
  clang -w -arch arm64 -mmacosx-version-min=13.0 -bundle -Wl,"${exports:--no_exported_symbols}" -Wl,-dead_strip_dylibs -o "$work/$plugin.unstripped" "$work/$plugin.m" \
    -framework Foundation -framework WebKit -framework Security || fail "no plug-in built"
}
signed_app() { # name, the plug-in's program in it, the plug-in's version and build number (the app's: 1.2 and 3): signed inside out
  local app="$work/$1.app" version="${3:-1.2}" build="${4:-3}"
  rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/$in_app/Contents/MacOS"
  printf '<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>sample.binarygate</string><key>CFBundleExecutable</key><string>cl_quick</string><key>CFBundleShortVersionString</key><string>1.2</string><key>CFBundleVersion</key><string>3</string></dict></plist>\n' > "$app/Contents/Info.plist"
  printf '<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>sample.binarygate.plugin</string><key>CFBundleExecutable</key><string>%s</string><key>CFBundlePackageType</key><string>BNDL</string><key>CFBundleShortVersionString</key><string>%s</string><key>CFBundleVersion</key><string>%s</string></dict></plist>\n' "$plugin" "$version" "$build" > "$app/$in_app/Contents/Info.plist"
  cp "$work/good-stripped" "$app/Contents/MacOS/cl_quick"
  cp "$work/$2" "$app/$in_app/Contents/MacOS/$plugin"
  sign_sample "$app/$in_app" && sign_sample "$app" || fail "the sample app isn't signed"
}
sign_sample() { codesign --force --sign - "$1" 2> /dev/null; }
planted_plugin ''
stripped "$plugin.unstripped" plugin-stripped
signed_app good plugin-stripped
both good.app good
if [ "$rc" = 0 ] && grep -q '^plug-in: ' <<<"$out" && grep -q '^binary: ok' <<<"$out"; then pass "an app signed after the strip, with its preview plug-in, passes"; else fail "a signed app: ended $rc: $out"; fi
printf '<!-- changed -->\n' >> "$work/good.app/Contents/Info.plist"
both good.app good
refusal "an app changed after it was signed" "signature doesn't hold: good.app"
signed_app good plugin-stripped
printf '<!-- changed -->\n' >> "$work/good.app/$in_app/Contents/Info.plist"
both good.app good
refusal "an app whose preview plug-in was changed after it was signed" "signature doesn't hold: $plugin.bundle"
signed_app good plugin-stripped
rm -rf "$work/good.app/Contents/PlugIns"; sign_sample "$work/good.app"
both good.app good
refusal "an app without its preview plug-in" "holds no preview plug-in"
# a link in the place of the plug-in, of a folder on the way to it or of a part of it, to the very same thing elsewhere (the signature
# may not hold either: that is said beside it)
for part in Contents Contents/PlugIns "$in_app" "$in_app/Contents" "$in_app/Contents/MacOS" "$in_app/Contents/MacOS/$plugin" "$in_app/Contents/Info.plist"; do
  signed_app good plugin-stripped
  rm -rf "$work/elsewhere"; mv "$work/good.app/$part" "$work/elsewhere"; ln -s "$work/elsewhere" "$work/good.app/$part"
  both good.app good
  if [ "$rc" = 1 ] && grep -qxF "FAIL binary: the app's preview plug-in is reached through a link: $part" <<<"$out"; then pass "refused: an app with a link in the place of $part"
  else fail "a link in the place of $part: ended $rc: $out"; fi
done
signed_app good plugin-stripped 1.1 3
both good.app good
refusal "a preview plug-in of another version than the app" "the preview plug-in's CFBundleShortVersionString is '1.1', the app's '1.2'"
signed_app good plugin-stripped 1.2 4
both good.app good
refusal "a preview plug-in of another build than the app" "the preview plug-in's CFBundleVersion is '4', the app's '3'"
signed_app good "$plugin.unstripped"
both good.app good
refusal "a preview plug-in that isn't stripped" "the preview plug-in isn't stripped"
signed_app good plugin-stripped
mv "$work/$plugin.unstripped" "$work/kept"
both good.app good
refusal "a preview plug-in without the one that has its symbols" "no preview plug-in with its symbols"
planted_plugin 'int more(int n) { return n * 7 + 1; } int (*keep)(int) = more;'
both good.app good
if [ "$rc" = 1 ] && grep -qF "the LC_UUID of the preview plug-in" <<<"$out"; then pass "refused: another preview plug-in than the one stage A read"; else fail "another plug-in: ended $rc: $out"; fi
exports=-export_dynamic planted_plugin ''
stripped "$plugin.unstripped" plugin-stripped
signed_app good plugin-stripped
both good.app good
refusal "a preview plug-in that exports symbols" "the preview plug-in exports"
# what stage A looks for in it
bad_plugin() { planted_plugin "$2"; gate good; refusal "a preview plug-in $1" "$3"; }     # what it does, lines, words
bad_plugin "that calls the Keychain" 'long reads(void) { return SecItemCopyMatching(0, 0) + (long)kSecClass; } long (*keep)(void) = reads;' "the preview plug-in uses Security: SecItemCopyMatching kSecClass"
bad_plugin "with a sign-in call" 'char *au_claude_read(void) { return 0; } char *(*keep)(void) = au_claude_read;' "the preview plug-in holds code that takes a sign-in's token"
bad_plugin "with a picture's type" 'void cl_quick15QuickChatRenderO(void) {} void (*keep)(void) = cl_quick15QuickChatRenderO;' "the preview plug-in holds cl_quick_render's pictures"
stripped "$plugin.unstripped" plugin-stripped; mv "$work/plugin-stripped" "$work/$plugin.unstripped"
gate good
refusal "a stripped preview plug-in in the place of the one with its symbols" "nm shows no QCQuickHTMLPreviewPlugin"
rm "$work/$plugin.unstripped"

# ── agent-usage's library ── (stage A's too; the program is the good one each time)
read -r tag pinned hsha msha < "$repo/Vendor/AGENT_USAGE"
vendored="$repo/Vendor/agent-usage-$tag"
sha_of() { shasum -a 256 "$1" | cut -d' ' -f1; }
member() { # name, C lines: an object file
  printf '%s\n' "$2" > "$work/$1.c"
  clang -w -arch arm64 -mmacosx-version-min=13.0 -c -o "$work/$1.o" "$work/$1.c" || fail "$1: no object built"
}
folder() { rm -rf "$work/$1"; mkdir -p "$work/$1"; cp "$vendored"/{agent_usage.h,module.modulemap,libagent_usage.a} "$work/$1/"; }  # a copy of the pinned one
library() { # what it is, expected status, words, a word it must not say, then the gate to run and its variables
  local title="$1" want="$2" words="$3" not="$4"; shift 4
  out="$(env "$@" --stage-a "$work/good" 2>&1)"; rc=$?
  if [ "$rc" = "$want" ] && grep -qF -- "$words" <<<"$out" && ! grep -qF -- "$not" <<<"$out"; then pass "$title"; else fail "$title: ended $rc: $out"; fi
}
here_gate="$repo/scripts/check-binary.sh"
member sign-in 'void au_v2_peek(void) {} char *au_claude_read(void) { return 0; } void au_credential_provide(void) {}'
member clean 'void au_v2_peek(void) {}'
holds="holds calls that take a sign-in"
folder same
library "the pinned library passes, named by AGENT_USAGE_LOCAL" 0 "stage A: ok" FAIL AGENT_USAGE_LOCAL="$work/same" "$here_gate"
folder tampered; ar -q "$work/tampered/libagent_usage.a" "$work/sign-in.o" 2> /dev/null
[ "$(sha_of "$work/tampered/libagent_usage.a")" != "$pinned" ] || fail "the tampered library is the pinned one"
library "refused: the pinned library with the sign-in calls added" 1 "$holds: au_claude_read au_credential_provide" "stage A: ok" AGENT_USAGE_LOCAL="$work/tampered" "$here_gate"
folder other; rm "$work/other/libagent_usage.a"; ar -rcs "$work/other/libagent_usage.a" "$work/sign-in.o"
library "refused: another library with the sign-in calls" 1 "$holds" "stage A: ok" AGENT_USAGE_LOCAL="$work/other" "$here_gate"
# each word of the direct half by itself, in a member that is no object file: nm reads nothing of it, the file's bytes say it (-S: no
# new table of contents, whose maker would leave such a member out)
for word in au_claude_read claude_read_with au_credential_provide au_http_respond au_http_fail au_reader_new au_claude_ask au_cache_read AgentUsageDirect; do
  folder raw; printf 'x %s x\n' "$word" > "$work/raw-member"; ar -qS "$work/raw/libagent_usage.a" "$work/raw-member" 2> /dev/null
  library "refused: $word in the library's bytes alone" 1 "$holds" "stage A: ok" AGENT_USAGE_LOCAL="$work/raw" "$here_gate"
done
# an unreadable or empty library tells nothing, so it doesn't pass
folder empty; : > "$work/empty/libagent_usage.a"
library "refused: a library with no symbols to read" 1 "no symbols read from" "stage A: ok" AGENT_USAGE_LOCAL="$work/empty" "$here_gate"
folder without; rm "$work/without/libagent_usage.a"; ar -rcs "$work/without/libagent_usage.a" "$work/clean.o"
library "another library without them passes" 0 "stage A: ok" FAIL AGENT_USAGE_LOCAL="$work/without" "$here_gate"
library "refused: AGENT_USAGE_LOCAL names no folder" 1 "no agent-usage library to read" "stage A: ok" AGENT_USAGE_LOCAL="$work/nowhere" "$here_gate"
# in Vendor/: a stand-in repository, for the real one's library stays as it is
stand="$work/stand-in"
mkdir -p "$stand/scripts" "$stand/Sources" "$stand/Vendor"
cp "$repo"/scripts/{check-binary,agent-usage}.sh "$stand/scripts/"; cp "$repo/Sources/APIKeyStore.swift" "$stand/Sources/"
cp "$repo/Vendor/AGENT_USAGE" "$stand/Vendor/"; cp -R "$vendored" "$stand/Vendor/"
library "the pinned library passes in Vendor/" 0 "stage A: ok" FAIL "$stand/scripts/check-binary.sh"
cp "$work/tampered/libagent_usage.a" "$stand/Vendor/agent-usage-$tag/"
library "refused: a library in Vendor/ that isn't the pin's" 1 "isn't the library Vendor/AGENT_USAGE names" "stage A: ok" "$stand/scripts/check-binary.sh"
printf '%s %s %s %s\n' "$tag" "$(sha_of "$work/tampered/libagent_usage.a")" "$hsha" "$msha" > "$stand/Vendor/AGENT_USAGE"
library "refused: the same with a pin that names it" 1 "$holds" "isn't the library Vendor/AGENT_USAGE names" "$stand/scripts/check-binary.sh"
cp "$work/without/libagent_usage.a" "$stand/Vendor/agent-usage-$tag/"
printf '%s %s %s %s\n' "$tag" "$pinned" "$hsha" "$msha" > "$stand/Vendor/AGENT_USAGE"
library "refused: one without the calls that isn't the pin's either" 1 "isn't the library Vendor/AGENT_USAGE names" "stage A: ok" "$stand/scripts/check-binary.sh"

# ── the app's plug-in loader, as build.sh compiles it ── (run in a throwaway home, as every check binary that holds code of the app)
out="$repo/build/checks"
. "$here/home.sh"
. "$here/silence/build.sh"
build_silence "$out"
link=(); while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
grep -qE -- ' -DQC_APP_BUILD .*/Sources/' "$repo/build.sh" && pass "build.sh compiles the app with QC_APP_BUILD" || fail "build.sh doesn't compile the app with QC_APP_BUILD"
# a made-up app with a plug-in the loader has nothing against, which says so (in the environment) as soon as it is loaded. As code of
# it is loaded, macOS looks at all of it: its program is its own (never a copy of one of Apple's: Gatekeeper takes that for a damaged
# app and puts it in the Trash) and both are signed, and it isn't called .app, which the loader as the app has it doesn't ask for
sample="$work/sample-app"
mkdir -p "$sample/Contents/MacOS" "$sample/$in_app/Contents/MacOS"
printf 'int main(void) { return 0; }\n' > "$work/sample.c"
clang -arch arm64 -mmacosx-version-min=13.0 -o "$sample/Contents/MacOS/sample" "$work/sample.c" || fail "no sample program built"
printf '<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>sample.binarygate</string><key>CFBundleExecutable</key><string>sample</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1.2</string><key>CFBundleVersion</key><string>3</string></dict></plist>\n' > "$sample/Contents/Info.plist"
printf '<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.n-uf.cl-quick.html-preview</string><key>CFBundleExecutable</key><string>%s</string><key>CFBundlePackageType</key><string>BNDL</string><key>NSPrincipalClass</key><string>QCQuickHTMLPreviewPlugin</string><key>CFBundleShortVersionString</key><string>1.2</string><key>CFBundleVersion</key><string>3</string></dict></plist>\n' "$plugin" > "$sample/$in_app/Contents/Info.plist"
contract="$(sed -n 's/^let qcPreviewContract = //p' "$repo/Sources/PreviewBridge.swift")"
cat > "$work/loadable.m" <<OBJC
#import <Foundation/Foundation.h>
#include <stdlib.h>
@protocol QCPreviewPlugin <NSObject>
@property (readonly) NSInteger contract;
@end
@interface QCQuickHTMLPreviewPlugin : NSObject <QCPreviewPlugin>
@end
@implementation QCQuickHTMLPreviewPlugin
- (NSInteger)contract { return $contract; }
@end
__attribute__((constructor)) static void loaded(void) { setenv("QC_PLANTED_LOADED", "1", 1); }
OBJC
clang -arch arm64 -mmacosx-version-min=13.0 -bundle -o "$sample/$in_app/Contents/MacOS/$plugin" "$work/loadable.m" -framework Foundation || fail "no loadable plug-in built"
chmod -R go-w "$sample"
sign_sample "$sample/$in_app" && sign_sample "$sample" && codesign --verify --strict "$sample" || fail "the made-up app isn't signed"
swiftc -DQC_APP_BUILD -swift-version 5 -target arm64-apple-macos13.0 -o "$out/pluginloader" "$repo/Sources/PreviewLoader.swift" "$repo/Sources/PreviewBridge.swift" "$here/home.swift" "$here/binarygate/main.swift" "${link[@]}" \
  -framework AppKit || fail "no loader built"
check_home "$out/pluginloader"
check_run "$out/pluginloader" QC_PREVIEW_BUNDLE="$sample/$in_app" QC_SAMPLE_APP="$sample" QC_BUILT_APP="$repo/build/cl_quick.app" || fail "the loader as the app has it (the lines above): ended $?"
rm -rf "$work"
[ "$fails" = 0 ] && echo "binary gate checks: passed" || echo "binary gate checks: $fails failed"
[ "$fails" = 0 ]
