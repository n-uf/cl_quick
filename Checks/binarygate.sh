#!/usr/bin/env bash
# The checks of the gate on the shipped program (scripts/check-binary.sh): a small made-up program that is what it should be
# passes, and one with each thing it must refuse fails for that thing: a byte over the ceiling, agent-usage's sign-in calls, a call of
# Security's beyond APIKeyStore.swift's four, a constant of Security's it doesn't use, a type of cl_quick_render's, no symbols at
# all. The same for agent-usage's library: the pinned one passes, wherever it lies; one with a sign-in call is refused, by whatever of its
# bytes says so, in AGENT_USAGE_LOCAL's folder, in Vendor/ and also with a pin that names it. Nothing is run; clang and ar only.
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
  clang -w -arch arm64 -mmacosx-version-min=13.0 -o "$work/$1" "$work/$1.c" -framework Security -framework CoreFoundation || fail "$1: no program built"
}
gate() { out="$("$repo/scripts/check-binary.sh" "$work/$1" 2>&1)"; rc=$?; }
refused() { # name, words of the refusal
  gate "$1"
  if [ "$rc" = 1 ] && grep -qF -- "$2" <<<"$out" && [ "$(grep -c '^FAIL' <<<"$out")" = 1 ]; then pass "refused: $1"; else fail "$1: ended $rc: $out"; fi
}
# (with all that the app's own file uses)
planted good 'long store(void) { return SecItemUpdate(0, 0) + SecItemCopyMatching(0, 0) + (long)kSecAttrAccessible + (long)kSecAttrAccessibleWhenUnlockedThisDeviceOnly
  + (long)kSecAttrAccount + (long)kSecAttrComment + (long)kSecAttrLabel + (long)kSecAttrService + (long)kSecClass + (long)kSecClassGenericPassword + (long)kSecMatchLimit
  + (long)kSecMatchLimitOne + (long)kSecReturnAttributes + (long)kSecReturnData + (long)kSecValueData; }'
gate good
if [ "$rc" = 0 ] && grep -q '^size: .* bytes left' <<<"$out"; then pass "a program with none of it passes"; else fail "good: ended $rc: $out"; fi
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
cp "$work/good" "$work/stripped"; strip "$work/stripped" 2> /dev/null
refused stripped "nm shows no _au_v2_peek"
# exactly the ceiling passes, one byte more doesn't
ceiling="$(sed -n 's/^ceiling=//p' "$repo/scripts/check-binary.sh")"
size="$(($(wc -c < "$work/good")))"
for more in 0 1; do
  { cat "$work/good"; head -c "$((ceiling - size + more))" /dev/zero; } > "$work/plus-$more"
done
gate plus-0
if grep -q "^size: $ceiling bytes, .*: 0 bytes left" <<<"$out" && ! grep -q "over its ceiling" <<<"$out"; then pass "exactly the ceiling is let through"; else fail "at the ceiling: $out"; fi
gate plus-1
if [ "$rc" = 1 ] && grep -q "1 bytes over its ceiling" <<<"$out"; then pass "refused: one byte over the ceiling"; else fail "over the ceiling: ended $rc: $out"; fi

# ── agent-usage's library ── (the program is the good one each time)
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
  out="$(env "$@" "$work/good" 2>&1)"; rc=$?
  if [ "$rc" = "$want" ] && grep -qF -- "$words" <<<"$out" && ! grep -qF -- "$not" <<<"$out"; then pass "$title"; else fail "$title: ended $rc: $out"; fi
}
here_gate="$repo/scripts/check-binary.sh"
member sign-in 'void au_v2_peek(void) {} char *au_claude_read(void) { return 0; } void au_credential_provide(void) {}'
member clean 'void au_v2_peek(void) {}'
holds="holds calls that take a sign-in"
folder same
library "the pinned library passes, named by AGENT_USAGE_LOCAL" 0 "binary: ok" FAIL AGENT_USAGE_LOCAL="$work/same" "$here_gate"
folder tampered; ar -q "$work/tampered/libagent_usage.a" "$work/sign-in.o" 2> /dev/null
[ "$(sha_of "$work/tampered/libagent_usage.a")" != "$pinned" ] || fail "the tampered library is the pinned one"
library "refused: the pinned library with the sign-in calls added" 1 "$holds: au_claude_read au_credential_provide" "binary: ok" AGENT_USAGE_LOCAL="$work/tampered" "$here_gate"
folder other; rm "$work/other/libagent_usage.a"; ar -rcs "$work/other/libagent_usage.a" "$work/sign-in.o"
library "refused: another library with the sign-in calls" 1 "$holds" "binary: ok" AGENT_USAGE_LOCAL="$work/other" "$here_gate"
# each word of the direct half by itself, in a member that is no object file: nm reads nothing of it, the file's bytes say it (-S: no
# new table of contents, whose maker would leave such a member out)
for word in au_claude_read claude_read_with au_credential_provide au_http_respond au_http_fail au_reader_new au_claude_ask au_cache_read AgentUsageDirect; do
  folder raw; printf 'x %s x\n' "$word" > "$work/raw-member"; ar -qS "$work/raw/libagent_usage.a" "$work/raw-member" 2> /dev/null
  library "refused: $word in the library's bytes alone" 1 "$holds" "binary: ok" AGENT_USAGE_LOCAL="$work/raw" "$here_gate"
done
# an unreadable or empty library tells nothing, so it doesn't pass
folder empty; : > "$work/empty/libagent_usage.a"
library "refused: a library with no symbols to read" 1 "no symbols read from" "binary: ok" AGENT_USAGE_LOCAL="$work/empty" "$here_gate"
folder without; rm "$work/without/libagent_usage.a"; ar -rcs "$work/without/libagent_usage.a" "$work/clean.o"
library "another library without them passes" 0 "binary: ok" FAIL AGENT_USAGE_LOCAL="$work/without" "$here_gate"
library "refused: AGENT_USAGE_LOCAL names no folder" 1 "no agent-usage library to read" "binary: ok" AGENT_USAGE_LOCAL="$work/nowhere" "$here_gate"
# in Vendor/: a stand-in repository, for the real one's library stays as it is
stand="$work/stand-in"
mkdir -p "$stand/scripts" "$stand/Sources" "$stand/Vendor"
cp "$repo"/scripts/{check-binary,agent-usage}.sh "$stand/scripts/"; cp "$repo/Sources/APIKeyStore.swift" "$stand/Sources/"
cp "$repo/Vendor/AGENT_USAGE" "$stand/Vendor/"; cp -R "$vendored" "$stand/Vendor/"
library "the pinned library passes in Vendor/" 0 "binary: ok" FAIL "$stand/scripts/check-binary.sh"
cp "$work/tampered/libagent_usage.a" "$stand/Vendor/agent-usage-$tag/"
library "refused: a library in Vendor/ that isn't the pin's" 1 "isn't the library Vendor/AGENT_USAGE names" "binary: ok" "$stand/scripts/check-binary.sh"
printf '%s %s %s %s\n' "$tag" "$(sha_of "$work/tampered/libagent_usage.a")" "$hsha" "$msha" > "$stand/Vendor/AGENT_USAGE"
library "refused: the same with a pin that names it" 1 "$holds" "isn't the library Vendor/AGENT_USAGE names" "$stand/scripts/check-binary.sh"
cp "$work/without/libagent_usage.a" "$stand/Vendor/agent-usage-$tag/"
printf '%s %s %s %s\n' "$tag" "$pinned" "$hsha" "$msha" > "$stand/Vendor/AGENT_USAGE"
library "refused: one without the calls that isn't the pin's either" 1 "isn't the library Vendor/AGENT_USAGE names" "binary: ok" "$stand/scripts/check-binary.sh"
rm -rf "$work"
[ "$fails" = 0 ] && echo "binary gate checks: passed" || echo "binary gate checks: $fails failed"
[ "$fails" = 0 ]
