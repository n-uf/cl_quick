#!/usr/bin/env bash
# The checks of the gate on the shipped program (scripts/check-binary.sh): a small made-up program that is what it should be
# passes, and one with each thing it must refuse fails for that thing: a byte over the ceiling, agent-usage's sign-in calls, a call of
# Security's beyond APIKeyStore.swift's four, a type of cl_quick_render's, no symbols at all. Nothing is run; clang only.
#   Checks/binarygate.sh
set -uo pipefail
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
planted good ""
gate good
if [ "$rc" = 0 ] && grep -q '^size: .* bytes left' <<<"$out"; then pass "a program with none of it passes"; else fail "good: ended $rc: $out"; fi
planted reads-usage 'char *au_claude_read(void) { return 0; }'
refused reads-usage "takes a sign-in's token"
planted hands-token 'void au_credential_provide(void) {}'
refused hands-token "takes a sign-in's token"
planted other-security 'long other(void) { return (long)SecCopyErrorMessageString(0, 0); }'
refused other-security "beyond what APIKeyStore.swift does: SecCopyErrorMessageString"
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
rm -rf "$work"
[ "$fails" = 0 ] && echo "binary gate checks: passed" || echo "binary gate checks: $fails failed"
[ "$fails" = 0 ]
