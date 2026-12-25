#!/usr/bin/env bash
# The gate on the program that ships, read from the program itself, in two stages, for the program ships stripped and a stripped one
# can't say what is in it. build.sh runs stage A before it strips and both once the app is signed; CI runs both again after a build.
#
# Stage A, the program as linked, with its symbols (build/cl_quick.unstripped):
#   sign-in    none of agent-usage's code that reads usage with a sign-in's token, and no way to hand it one
#   Keychain   only the four item calls of Sources/APIKeyStore.swift and the constants it hands them, both listed here by name, and
#              no other source or library that could be making them
#   pictures   nothing of cl_quick_render's (Tools/render/)
# and agent-usage's library itself, the file the build links (AGENT_USAGE_LOCAL's while that is set, scripts/agent-usage.sh): the
# pinned one by its own sha256 when it is the vendored one, nothing of Security in it, and not one byte of a call that takes a
# sign-in, whatever the library, whatever its pin.
#
# Stage B, the program that ships (stripped and signed), never without stage A in the same run:
#   same link  its LC_UUID is the one of stage A's program and every section has the same size (strip changes neither), so what
#              stage A said holds for it
#   stripped   no symbol of its own left, none exported
#   Keychain   it imports of Security what stage A's program does, no more and no less
#   size       no more than the ceiling below (6.5 MB)
#   signature  an app's still holds (a strip after the signing breaks it)
#
#   scripts/check-binary.sh                          both stages: build/cl_quick.unstripped, then build/cl_quick.app
#   scripts/check-binary.sh PROGRAM [UNSTRIPPED]     both, for another program, or an app that holds it
#   scripts/check-binary.sh --stage-a [UNSTRIPPED]   stage A alone
# Checks/binarygate.sh proves both on planted programs and planted libraries.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
ceiling=6815744
stage_b=1
if [ "${1:-}" = --stage-a ]; then
  stage_b=0; linked="${2:-$repo/build/cl_quick.unstripped}"; bin=""
else
  bin="${1:-$repo/build/cl_quick.app}"; linked="${2:-$repo/build/cl_quick.unstripped}"
fi
app=""
case "$bin" in *.app|*.app/) app="${bin%/}"; bin="$app/Contents/MacOS/cl_quick" ;; esac
status=0
# (to stderr, so that a release build, which drops what the build prints, still shows why it stopped)
fail() { echo "FAIL binary: $*" >&2; status=1; }
[ -f "$linked" ] || { fail "no program with its symbols at $linked (./build.sh --no-install leaves it): without stage A nothing is known of a stripped one"; exit 1; }
[ "$stage_b" = 0 ] || [ -f "$bin" ] || { fail "no program at $bin (./build.sh --no-install builds it)"; exit 1; }

# (into files, not pipes: a reader that ends early would end nm with a broken pipe)
tmp="$(mktemp -d "${TMPDIR:-/tmp}/check-binary.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
no() { # regex, file, words
  if grep -m 3 -E "$1" "$2" > "$tmp/hits"; then sed 's/^/  /' "$tmp/hits" >&2; fail "$3"; fi
}
# what a program says of itself: NAME.nm its symbols, NAME.uuid its LC_UUID, NAME.sections each section's size, NAME.text its __TEXT
# in bytes, NAME.imports what it imports of Security
read_program() { # file, NAME
  nm "$1" > "$tmp/$2.nm" 2> /dev/null || true
  otool -l "$1" > "$tmp/$2.load" 2> /dev/null || true
  awk '$1 == "cmd" { u = $2 == "LC_UUID" } u && $1 == "uuid" { print $2 }' "$tmp/$2.load" > "$tmp/$2.uuid"
  awk '$1 == "sectname" { s = $2 } $1 == "segname" && s != "" { g = $2 } $1 == "size" && s != "" { print g, s, $2; s = "" }' "$tmp/$2.load" > "$tmp/$2.sections"
  awk '$1 == "cmd" { g = "" } $1 == "sectname" { exit } $1 == "segname" { g = $2 } $1 == "filesize" && g == "__TEXT" { print $2 }' "$tmp/$2.load" > "$tmp/$2.text"
  grep -E '^ +U _k?(Sec|SSL)' "$tmp/$2.nm" | sed 's/.* _//' | LC_ALL=C sort -u > "$tmp/$2.imports" || true
}
bytes() { echo "$(($(wc -c < "$1")))"; }

# ══ stage A ══
read_program "$linked" linked
echo "stage A: $(bytes "$linked") bytes with its symbols, __TEXT $(cat "$tmp/linked.text"), LC_UUID $(cat "$tmp/linked.uuid")"

# ── its symbols ──
# a stripped or unreadable program would pass for a clean one: the library's calls that cl_quick does make must be seen
grep -q ' _au_v2_peek$' "$tmp/linked.nm" || fail "nm shows no _au_v2_peek in it (stripped, or not cl_quick): nothing below can be told"
# agent-usage's direct half (its consumer library's alone: a read with a token, the callbacks that hand one over, its own reader and
# transport) and cl_kit's module over it
direct='au_claude_read|claude_read_with|au_credential_provide|au_http_respond|au_http_fail|au_reader_|au_claude_ask|au_cache_read|AgentUsageDirect'
no "$direct" "$tmp/linked.nm" "it holds agent-usage's code that takes a sign-in's token"
no 'QuickChatRender|SettingsRender|QCMenuRender|QCStatusIconRender|QCTableRender|QCInlinePageSamples' "$tmp/linked.nm" "it holds cl_quick_render's pictures (Tools/render/)"

# ── the Keychain ──
# An import has no name of the file that makes it, so three things together say it: the program imports no more of Security than
# the one file uses, no other source names any of it, and none of the libraries linked in does. What it uses is written out here,
# not read from the file: a new call or a new kind of item there (one that syncs, an internet password) is let in on purpose
store="$repo/Sources/APIKeyStore.swift"
calls=(SecItemAdd SecItemCopyMatching SecItemDelete SecItemUpdate)
constants=(kSecAttrAccessible kSecAttrAccessibleWhenUnlockedThisDeviceOnly kSecAttrAccount kSecAttrComment kSecAttrLabel kSecAttrService
  kSecClass kSecClassGenericPassword kSecMatchLimit kSecMatchLimitOne kSecReturnAttributes kSecReturnData kSecValueData)
printf '%s\n' "${calls[@]}" "${constants[@]}" | LC_ALL=C sort -u > "$tmp/allowed"
beyond() { LC_ALL=C comm -23 "$tmp/$1.imports" "$tmp/$2" | tr '\n' ' '; }     # NAME, the list it may not go beyond
more="$(beyond linked allowed)"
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
. "$repo/scripts/agent-usage.sh" || { fail "no agent-usage library to read (the line above)"; exit 1; }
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

[ "$status" = 0 ] && echo "stage A: ok (no sign-in code, no picture code; Security: $(grep -v '^k' "$tmp/linked.imports" | tr '\n' ' ')in APIKeyStore.swift alone; $libraries module libraries and agent-usage's read)"
[ "$stage_b" = 1 ] || exit "$status"

# ══ stage B ══
read_program "$bin" shipped
size="$(bytes "$bin")"
left=$((ceiling - size))
room="$(awk -v l="$left" -v c="$ceiling" 'BEGIN { printf "%.2f", 100 * l / c }')"
echo "stage B: $size bytes stripped, __TEXT $(cat "$tmp/shipped.text"), LC_UUID $(cat "$tmp/shipped.uuid")"
echo "size: $size bytes, ceiling $ceiling: $left bytes left ($room% headroom)"
[ "$left" -ge 0 ] || fail "the program is $((-left)) bytes over its ceiling of $ceiling"

# ── the same link ──
if [ ! -s "$tmp/linked.uuid" ] || [ ! -s "$tmp/shipped.uuid" ]; then fail "no LC_UUID to compare: nothing says that stage A read this program"
elif ! cmp -s "$tmp/linked.uuid" "$tmp/shipped.uuid"; then fail "its LC_UUID $(cat "$tmp/shipped.uuid") isn't $(cat "$tmp/linked.uuid"), stage A's: it is another link, which stage A never read"
fi
if [ ! -s "$tmp/shipped.sections" ] || ! cmp -s "$tmp/linked.sections" "$tmp/shipped.sections"; then fail "its sections aren't those of the program stage A read: more than its symbols was changed"; fi

# ── stripped ──
own="$(LC_ALL=C awk '$2 ~ /^[a-z]$/ && $2 != "u"' "$tmp/shipped.nm" | wc -l | tr -d ' ')"
[ "$own" = 0 ] || fail "it isn't stripped: $own symbols of its own are left (strip -x)"
# what it exports, by its symbol table and by the list dyld reads (the second stays when the first is gone)
xcrun dyld_info -exports "$bin" > "$tmp/trie" 2> /dev/null || true
if grep -q -- '-exports:' "$tmp/trie"; then
  { LC_ALL=C awk '$2 ~ /^[A-TV-Z]$/ { print $3 }' "$tmp/shipped.nm"; awk '$1 ~ /^0x/ { print $2 }' "$tmp/trie"; } | LC_ALL=C sort -u > "$tmp/exports"
  [ ! -s "$tmp/exports" ] || fail "it exports $(($(wc -l < "$tmp/exports"))) symbols (-no_exported_symbols leaves none): $(head -n 3 "$tmp/exports" | tr '\n' ' ')"
else fail "dyld_info reads no list of exports from it"; fi

# ── the Keychain ──
more="$(beyond shipped allowed)"
[ -z "$more" ] || fail "stripped, it uses Security beyond what APIKeyStore.swift does: $more"
cmp -s "$tmp/linked.imports" "$tmp/shipped.imports" || fail "it doesn't import of Security what stage A's program does"

# ── the signature ──
if [ -n "$app" ]; then codesign --verify --strict "$app" 2> "$tmp/signature" || { sed 's/^/  /' "$tmp/signature" >&2; fail "the app's signature doesn't hold"; }; fi

[ "$status" = 0 ] && echo "binary: ok (stage A's program, stripped; nothing exported)"
exit "$status"
