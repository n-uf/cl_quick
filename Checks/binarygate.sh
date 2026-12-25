#!/usr/bin/env bash
# The checks of the gate on the shipped program (scripts/check-binary.sh): a small made-up program that is what it should be
# passes, and one with each thing it must refuse fails for that thing.
#   stage A   agent-usage's sign-in calls, a call of Security's beyond APIKeyStore.swift's four, a constant of Security's it doesn't use, a
#             type of cl_quick_render's, no symbols at all. The same for agent-usage's library: the pinned one passes, wherever it
#             lies; one with a sign-in call is refused, by whatever of its bytes says so, in AGENT_USAGE_LOCAL's folder, in Vendor/ and also
#             with a pin that names it
#   stage B   a byte over the ceiling, a stripped program without the one stage A reads, another link than that one, the same LC_UUID
#             written into another, one that isn't stripped, one that exports symbols, an app changed after it was signed
# Nothing is run; clang, ar, strip and codesign only.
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
refusal "another program with stage A's LC_UUID written into it" "its sections aren't those"
both good good
refusal "a program that isn't stripped" "it isn't stripped"
exports=-export_dynamic planted exporting ''
stripped exporting exporting-stripped
both exporting-stripped exporting
refusal "a program that exports symbols" "it exports 3 symbols"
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
# an app: signed after the strip it passes, changed after the signing it doesn't
mkdir -p "$work/good.app/Contents/MacOS"
printf '<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>sample.binarygate</string><key>CFBundleExecutable</key><string>cl_quick</string></dict></plist>\n' > "$work/good.app/Contents/Info.plist"
cp "$work/good-stripped" "$work/good.app/Contents/MacOS/cl_quick"
codesign --force --sign - "$work/good.app" 2> /dev/null || fail "the sample app isn't signed"
both good.app good
if [ "$rc" = 0 ] && grep -q '^binary: ok' <<<"$out"; then pass "an app signed after the strip passes"; else fail "a signed app: ended $rc: $out"; fi
printf '<!-- changed -->\n' >> "$work/good.app/Contents/Info.plist"
both good.app good
refusal "an app changed after it was signed" "signature doesn't hold"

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
rm -rf "$work"
[ "$fails" = 0 ] && echo "binary gate checks: passed" || echo "binary gate checks: $fails failed"
[ "$fails" = 0 ]
