#!/usr/bin/env bash
# The gate on the program that ships (after ./build.sh --no-install; CI runs it on every push), read from the program itself:
#   size       no more than 15,487,840 bytes (2 MB over what it was before agent-usage's library)
#   sign-in    none of agent-usage's code that reads usage with a sign-in's token, and no way to hand it one
#   Keychain   only the four item calls of Sources/APIKeyStore.swift and the constants it hands them, both listed here by name, and
#              no other source or library that could be making them
#   pictures   nothing of cl_quick_render's (Tools/render/)
# and agent-usage's library itself, the file the build links (AGENT_USAGE_LOCAL's while that is set, scripts/agent-usage.sh): the
# pinned one by its own sha256 when it is the vendored one, nothing of Security in it, and no sign-in call (one old library is let off).
#   scripts/check-binary.sh [PROGRAM]    default: build/cl_quick.app/Contents/MacOS/cl_quick
# Checks/binarygate.sh proves it on planted programs and planted libraries.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
ceiling=15487840
bin="${1:-$repo/build/cl_quick.app/Contents/MacOS/cl_quick}"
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
no 'au_claude_read|claude_read_with|au_credential_provide' "$tmp/app" "it holds agent-usage's code that takes a sign-in's token"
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
others="$(grep -lE 'SecItem|SecKeychain|kSecClass|^ *import +Security' "$repo"/Sources/*.swift "$repo"/Modules/*/*.swift "$repo"/Vendor/cl_*/*/*.swift 2> /dev/null \
  | grep -v -e "^$store\$" -e '/Checks/' || true)"
[ -z "$others" ] || fail "Security's Keychain is named outside APIKeyStore.swift: $others"
libraries=0
for a in "$repo"/build/modules/*.a; do
  [ -f "$a" ] || continue
  libraries=$((libraries + 1))
  nm "$a" > "$tmp/module" 2> /dev/null || true
  no '_SecItem|_SecKeychain|_kSec' "$tmp/module" "${a##*/} calls the Keychain"
done

# ── agent-usage's library ──
# v0.2.0's minimal library still defines the sign-in calls (nothing here names them, and -dead_strip leaves them out of the program,
# as seen above). That one file is let off, by the sha256 of its bytes; any other must come without them, whatever a pin says
let_off=4d5388387f75fd572485f3e1cc59f610813e7cdc49e5d835c04c89a87518f31b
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
  if LC_ALL=C grep -aqE 'au_claude_read|claude_read_with|au_credential_provide' "$lib"; then
    if [ "$sha" = "$let_off" ]; then
      echo "note: agent-usage's library ($usage_describe) is v0.2.0's, which holds au_claude_read and au_credential_provide; neither is in the program"
    else fail "agent-usage's library ($usage_describe) holds au_claude_read or au_credential_provide, and its sha256 $sha isn't the one let off"; fi
  fi
else fail "no $lib (scripts/vendor.sh --check fetches it)"; fi

[ "$status" = 0 ] && echo "binary: ok (no sign-in code, no picture code; Security: $(grep -v '^k' "$tmp/imports" | tr '\n' ' ')in APIKeyStore.swift alone; $libraries module libraries and agent-usage's read)"
exit "$status"
