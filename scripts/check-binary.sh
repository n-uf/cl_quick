#!/usr/bin/env bash
# The gate on the program that ships (after ./build.sh --no-install; CI runs it on every push), read from the program itself:
#   size       no more than 15,487,840 bytes (2 MB over what it was before agent-usage's library)
#   sign-in    none of agent-usage's code that reads usage with a sign-in's token, and no way to hand it one
#   Keychain   only the four item calls of Sources/APIKeyStore.swift and the constants it hands them, both listed here by name, and
#              no other source or library that could be making them
#   pictures   nothing of cl_quick_render's (Tools/render/)
# and agent-usage's library itself, the file the build links (AGENT_USAGE_LOCAL's while that is set, scripts/agent-usage.sh): the
# pinned one by its own sha256 when it is the vendored one, nothing of Security in it, and not one byte of a call that takes a
# sign-in, whatever the library, whatever its pin.
#   scripts/check-binary.sh [PROGRAM]    the program, or an app that holds it; default: build/cl_quick.app
# Checks/binarygate.sh proves it on planted programs and planted libraries.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
ceiling=15487840
bin="${1:-$repo/build/cl_quick.app}"
case "$bin" in *.app|*.app/) bin="${bin%/}/Contents/MacOS/cl_quick" ;; esac
[ -f "$bin" ] || { echo "FAIL binary: no program at $bin (./build.sh --no-install builds it)" >&2; exit 1; }
status=0
fail() { echo "FAIL binary: $*"; status=1; }

# ── size ──
size="$(($(wc -c < "$bin")))"
left=$((ceiling - size))
room="$(awk -v l="$left" -v c="$ceiling" 'BEGIN { printf "%.2f", 100 * l / c }')"
echo "size: $size bytes, ceiling $ceiling: $left bytes left ($room% headroom)"
[ "$left" -ge 0 ] || fail "the program is $((-left)) bytes over its ceiling of $ceiling"

# ── its symbols ──
# (into files, not pipes: a reader that ends early would end nm with a broken pipe)
tmp="$(mktemp -d "${TMPDIR:-/tmp}/check-binary.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
nm "$bin" > "$tmp/app" 2> /dev/null || true
# a stripped or unreadable program would pass for a clean one: the library's calls that cl_quick does make must be seen
grep -q ' _au_v2_peek$' "$tmp/app" || fail "nm shows no _au_v2_peek in it (stripped, or not cl_quick): nothing below can be told"
no() { # regex, file, words
  if grep -m 3 -E "$1" "$2" > "$tmp/hits"; then sed 's/^/  /' "$tmp/hits"; fail "$3"; fi
}
# agent-usage's direct half (its consumer library's alone: a read with a token, the callbacks that hand one over, its own reader and
# transport) and cl_kit's module over it
direct='au_claude_read|claude_read_with|au_credential_provide|au_http_respond|au_http_fail|au_reader_|au_claude_ask|au_cache_read|AgentUsageDirect'
no "$direct" "$tmp/app" "it holds agent-usage's code that takes a sign-in's token"
no 'QuickChatRender|SettingsRender|QCMenuRender|QCStatusIconRender|QCTableRender|QCInlinePageSamples' "$tmp/app" "it holds cl_quick_render's pictures (Tools/render/)"

# ── the Keychain ──
# An import has no name of the file that makes it, so three things together say it: the program imports no more of Security than
# the one file uses, no other source names any of it, and none of the libraries linked in does. What it uses is written out here,
# not read from the file: a new call or a new kind of item there (one that syncs, an internet password) is let in on purpose
store="$repo/Sources/APIKeyStore.swift"
calls=(SecItemAdd SecItemCopyMatching SecItemDelete SecItemUpdate)
constants=(kSecAttrAccessible kSecAttrAccessibleWhenUnlockedThisDeviceOnly kSecAttrAccount kSecAttrComment kSecAttrLabel kSecAttrService
  kSecClass kSecClassGenericPassword kSecMatchLimit kSecMatchLimitOne kSecReturnAttributes kSecReturnData kSecValueData)
grep -E '^ +U _k?(Sec|SSL)' "$tmp/app" | sed 's/.* _//' | LC_ALL=C sort -u > "$tmp/imports" || true
printf '%s\n' "${calls[@]}" "${constants[@]}" | LC_ALL=C sort -u > "$tmp/allowed"
more="$(LC_ALL=C comm -23 "$tmp/imports" "$tmp/allowed" | tr '\n' ' ')"
[ -z "$more" ] || fail "it uses Security beyond what APIKeyStore.swift does: $more"
others="$(find "$repo/Sources" "$repo/Modules" "$repo"/Vendor/cl_* -name '*.swift' -type f -not -path '*/Checks/*' -not -path '*/Tests/*' -print0 2> /dev/null \
  | xargs -0 grep -lE 'SecItem|SecKeychain|kSecClass|^ *import +Security' | grep -vF "$store" || true)"
[ -z "$others" ] || fail "Security's Keychain is named outside APIKeyStore.swift: $others"
libraries=0
for a in "$repo"/build/modules/*.a; do
  [ -f "$a" ] || continue
  libraries=$((libraries + 1))
  nm "$a" > "$tmp/module" 2> /dev/null || true
  no '_SecItem|_SecKeychain|_kSec' "$tmp/module" "${a##*/} calls the Keychain"
  no "$direct" "$tmp/module" "${a##*/} holds code that takes a sign-in's token"
done

# ── agent-usage's library ──
# (that -dead_strip leaves a call out of the program is no excuse: the library itself comes without them, or isn't linked)
. "$repo/scripts/agent-usage.sh" || { echo "FAIL binary: no agent-usage library to read (the line above)"; exit 1; }
lib="$usage_dir/libagent_usage.a"
if [ -f "$lib" ]; then
  sha="$(shasum -a 256 "$lib" | cut -d' ' -f1)"
  if [ -z "${AGENT_USAGE_LOCAL:-}" ]; then
    read -r _ pinned _ < "$repo/Vendor/AGENT_USAGE"
    [ "$sha" = "$pinned" ] || fail "$lib isn't the library Vendor/AGENT_USAGE names: its sha256 is $sha, the pin's $pinned"
  fi
  nm "$lib" > "$tmp/usage" 2> /dev/null || true
  grep -q '_au_v2_peek' "$tmp/usage" || fail "no symbols read from $lib"
  no ' U _(Sec|kSec|SSL)' "$tmp/usage" "agent-usage's library calls Security"
  strings -a "$lib" > "$tmp/words"
  no 'Security\.framework|/usr/bin/security|SecItem|SecKeychain|find-generic-password' "$tmp/words" "agent-usage's library names Security or its tool"
  # (looked for in the file's bytes, not in what nm makes of it: a member nm can't read hides nothing)
  held="$(LC_ALL=C grep -aoE "$direct" "$lib" | LC_ALL=C sort -u | tr '\n' ' ' || true)"
  [ -z "$held" ] || fail "agent-usage's library ($usage_describe) holds calls that take a sign-in: $held"
else fail "no $lib (scripts/vendor.sh --check fetches it)"; fi

[ "$status" = 0 ] && echo "binary: ok (no sign-in code, no picture code; Security: $(grep -v '^k' "$tmp/imports" | tr '\n' ' ')in APIKeyStore.swift alone; $libraries module libraries and agent-usage's read)"
exit "$status"
