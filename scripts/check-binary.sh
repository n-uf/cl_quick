#!/usr/bin/env bash
# The gate on the program that ships, read from the program itself, in two stages, for the program ships stripped and a stripped one
# can't say what is in it. build.sh runs stage A before it strips and both once the app is signed; CI runs both again after a build.
#
# Stage A, the program as linked, with its symbols (build/cl_quick.unstripped):
#   sign-in    none of agent-usage's code that reads usage with a sign-in's token, and no way to hand it one
#   Keychain   only the four item calls of Sources/APIKeyStore.swift and the constants it hands them, both listed here by name, and
#              no other source or library that could be making them
#   pictures   nothing of cl_quick_render's (Tools/render/)
#   web, PDF   it links neither WebKit nor PDFKit: a page is the preview plug-in's, loaded when one is first shown
#   override   it doesn't know QC_PREVIEW_BUNDLE, by which the checks' programs are told of another plug-in (Sources/PreviewLoader.swift)
# the preview plug-in with its symbols beside it, when it is there (build/QuickHTMLPreview.unstripped): nothing of Security, no sign-in
# code, no picture code;
# and agent-usage's library itself, the file the build links (AGENT_USAGE_LOCAL's while that is set, scripts/agent-usage.sh): the
# pinned one by its own sha256 when it is the vendored one, nothing of Security in it, and not one byte of a call that takes a
# sign-in, whatever the library, whatever its pin.
#
# Stage B, the program that ships (stripped and signed), never without stage A in the same run:
#   same link  its LC_UUID is the one of stage A's program and every section has the same size (strip changes neither), so what
#              stage A said holds for it
#   stripped   no symbol of its own left, none exported
#   Keychain   it imports of Security what stage A's program does, no more and no less
#   web, PDF   it links neither WebKit nor PDFKit
#   override   it doesn't know QC_PREVIEW_BUNDLE
#   size       no more than the ceiling below (6.5 MB)
# and, of an app:
#   plug-in    Contents/PlugIns/QuickHTMLPreview.bundle is there, with no link on the way to it or in it; its program is stripped, exports
#              nothing, imports nothing of Security, and is the same link as the one with its symbols that stage A read; its Info.plist
#              has the app's version and build number (the app loads no other)
#   signature  the plug-in's and the app's still hold (a strip after the signing breaks them)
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
plugin_name=QuickHTMLPreview
plugin_linked="$(dirname "$linked")/$plugin_name.unstripped"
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
# in bytes, NAME.imports what it imports of Security, NAME.links the libraries it links
read_program() { # file, NAME
  otool -L "$1" > "$tmp/$2.links" 2> /dev/null || true
  nm "$1" > "$tmp/$2.nm" 2> /dev/null || true
  otool -l "$1" > "$tmp/$2.load" 2> /dev/null || true
  awk '$1 == "cmd" { u = $2 == "LC_UUID" } u && $1 == "uuid" { print $2 }' "$tmp/$2.load" > "$tmp/$2.uuid"
  awk '$1 == "sectname" { s = $2 } $1 == "segname" && s != "" { g = $2 } $1 == "size" && s != "" { print g, s, $2; s = "" }' "$tmp/$2.load" > "$tmp/$2.sections"
  awk '$1 == "cmd" { g = "" } $1 == "sectname" { exit } $1 == "segname" { g = $2 } $1 == "filesize" && g == "__TEXT" { print $2 }' "$tmp/$2.load" > "$tmp/$2.text"
  grep -E '^ +U _k?(Sec|SSL)' "$tmp/$2.nm" | sed 's/.* _//' | LC_ALL=C sort -u > "$tmp/$2.imports" || true
}
bytes() { echo "$(($(wc -c < "$1")))"; }
# Every launch pays for what the program links, and WebKit and PDFKit bring many libraries with them (Swift's own halves of them count too)
no_web() { # NAME, what it is
  local web
  grep -q '/usr/lib/' "$tmp/$1.links" || { fail "otool reads no libraries from $2"; return 0; }
  web="$(grep -oE '(WebKit|PDFKit)\.framework|libswift(WebKit|PDFKit)\.dylib' "$tmp/$1.links" | LC_ALL=C sort -u | tr '\n' ' ' || true)"
  [ -z "$web" ] || fail "$2 links ${web% }: pages belong in PlugIns/$plugin_name/, PDFs are read with CoreGraphics"
}
# (looked for in the file's bytes, as its strings are)
no_override() { # file, what it is
  if LC_ALL=C grep -aqF QC_PREVIEW_BUNDLE "$1"; then fail "$2 knows QC_PREVIEW_BUNDLE, so it could be told to load another plug-in (build.sh compiles it with -DQC_APP_BUILD)"; fi
}
same_link() { # NAME with its symbols, NAME stripped, what it is
  if [ ! -s "$tmp/$1.uuid" ] || [ ! -s "$tmp/$2.uuid" ]; then fail "no LC_UUID to compare: nothing says that stage A read $3"
  elif ! cmp -s "$tmp/$1.uuid" "$tmp/$2.uuid"; then fail "the LC_UUID of $3, $(cat "$tmp/$2.uuid"), isn't $(cat "$tmp/$1.uuid"), stage A's: it is another link, which stage A never read"
  fi
  if [ ! -s "$tmp/$2.sections" ] || ! cmp -s "$tmp/$1.sections" "$tmp/$2.sections"; then fail "the sections of $3 aren't those of the one stage A read: more than its symbols was changed"; fi
}
# stripped, and nothing exported: by its symbol table and by the list dyld reads (the second stays when the first is gone)
bare() { # file, NAME, what it is
  local own
  own="$(LC_ALL=C awk '$2 ~ /^[a-z]$/ && $2 != "u"' "$tmp/$2.nm" | wc -l | tr -d ' ')"
  [ "$own" = 0 ] || fail "$3 isn't stripped: $own symbols of its own are left (strip -x)"
  xcrun dyld_info -exports "$1" > "$tmp/trie" 2> /dev/null || true
  if grep -q -- '-exports:' "$tmp/trie"; then
    { LC_ALL=C awk '$2 ~ /^[A-TV-Z]$/ { print $3 }' "$tmp/$2.nm"; awk '$1 ~ /^0x/ { print $2 }' "$tmp/trie"; } | LC_ALL=C sort -u > "$tmp/exports"
    [ ! -s "$tmp/exports" ] || fail "$3 exports $(($(wc -l < "$tmp/exports"))) symbols (-no_exported_symbols leaves none): $(head -n 3 "$tmp/exports" | tr '\n' ' ')"
  else fail "dyld_info reads no list of exports from $3"; fi
}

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
pictures='QuickChatRender|SettingsRender|QCMenuRender|QCStatusIconRender|QCTableRender|QCInlinePageSamples'
no "$pictures" "$tmp/linked.nm" "it holds cl_quick_render's pictures (Tools/render/)"

# ── WebKit and PDFKit ──
no_web linked "the program"

# ── no other plug-in than the app's own ──
no_override "$linked" "the program"

# ── the preview plug-in, with its symbols ──
# (it runs in the app's process, so it may do no more there than the program itself; nothing of Security at all)
secrets='_SecItem|_SecKeychain|_kSec|_SSL'
if [ -f "$plugin_linked" ]; then
  read_program "$plugin_linked" plugin-linked
  grep -q 'OBJC_CLASS_\$_QCQuickHTMLPreviewPlugin$' "$tmp/plugin-linked.nm" || fail "nm shows no QCQuickHTMLPreviewPlugin in $plugin_linked (stripped, or not the preview plug-in)"
  no "$direct" "$tmp/plugin-linked.nm" "the preview plug-in holds code that takes a sign-in's token"
  no "$pictures" "$tmp/plugin-linked.nm" "the preview plug-in holds cl_quick_render's pictures"
  if [ -s "$tmp/plugin-linked.imports" ] || grep -qE "$secrets" "$tmp/plugin-linked.nm"; then fail "the preview plug-in uses Security: $(tr '\n' ' ' < "$tmp/plugin-linked.imports")"; fi
fi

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
others="$(find "$repo/Sources" "$repo/Modules" "$repo/PlugIns" "$repo"/Vendor/cl_* -name '*.swift' -type f -not -path '*/Checks/*' -not -path '*/Tests/*' -print0 2> /dev/null \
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

[ "$status" = 0 ] && echo "stage A: ok (no sign-in code, no picture code, no WebKit or PDFKit; Security: $(grep -v '^k' "$tmp/linked.imports" | tr '\n' ' ')in APIKeyStore.swift alone; $libraries module libraries and agent-usage's read)"
[ "$stage_b" = 1 ] || exit "$status"

# ══ stage B ══
read_program "$bin" shipped
size="$(bytes "$bin")"
left=$((ceiling - size))
room="$(awk -v l="$left" -v c="$ceiling" 'BEGIN { printf "%.2f", 100 * l / c }')"
echo "stage B: $size bytes stripped, __TEXT $(cat "$tmp/shipped.text"), LC_UUID $(cat "$tmp/shipped.uuid")"
echo "size: $size bytes, ceiling $ceiling: $left bytes left ($room% headroom)"
[ "$left" -ge 0 ] || fail "the program is $((-left)) bytes over its ceiling of $ceiling"

# ── the same link, stripped; no WebKit, no PDFKit, no other plug-in ──
same_link linked shipped "the program"
bare "$bin" shipped "the program"
no_web shipped "the stripped program"
no_override "$bin" "the stripped program"

# ── the Keychain ──
more="$(beyond shipped allowed)"
[ -z "$more" ] || fail "stripped, it uses Security beyond what APIKeyStore.swift does: $more"
cmp -s "$tmp/linked.imports" "$tmp/shipped.imports" || fail "it doesn't import of Security what stage A's program does"

also=""
if [ -n "$app" ]; then
  # ── the preview plug-in ──
  bundle="$app/Contents/PlugIns/$plugin_name.bundle"
  plugin="$bundle/Contents/MacOS/$plugin_name"
  signed=("$app")
  # (-f below follows links, and the app takes no plug-in through one)
  through=""
  for f in "$app/Contents" "$app/Contents/PlugIns" "$bundle" "$bundle/Contents" "$bundle/Contents/MacOS" "$bundle/Contents/Info.plist" "$plugin"; do
    [ ! -L "$f" ] || through="$through ${f#"$app/"}"
  done
  if [ -n "$through" ]; then fail "the app's preview plug-in is reached through a link:$through"
  elif [ ! -f "$plugin" ]; then fail "the app holds no preview plug-in at Contents/PlugIns/$plugin_name.bundle: no page could be shown"
  elif [ ! -f "$plugin_linked" ]; then fail "no preview plug-in with its symbols at $plugin_linked: without it nothing is known of the app's stripped one"
  else
    signed=("$bundle" "$app")
    read_program "$plugin" plugin
    echo "plug-in: $(bytes "$plugin") bytes stripped ($(bytes "$plugin_linked") with its symbols), LC_UUID $(cat "$tmp/plugin.uuid")"
    same_link plugin-linked plugin "the preview plug-in"
    bare "$plugin" plugin "the preview plug-in"
    [ ! -s "$tmp/plugin.imports" ] || cmp -s "$tmp/plugin-linked.imports" "$tmp/plugin.imports" || fail "stripped, the preview plug-in uses Security: $(tr '\n' ' ' < "$tmp/plugin.imports")"
    for key in CFBundleShortVersionString CFBundleVersion; do
      ours="$(plutil -extract "$key" raw -o - "$app/Contents/Info.plist" 2> /dev/null)" || ours=""
      its="$(plutil -extract "$key" raw -o - "$bundle/Contents/Info.plist" 2> /dev/null)" || its=""
      if [ -z "$ours" ] || [ "$its" != "$ours" ]; then fail "the preview plug-in's $key is '$its', the app's '$ours': the app would refuse it"; fi
    done
    also=" and its preview plug-in"
  fi

  # ── the signatures ── (each by itself: the app's seals the plug-in, but doesn't look inside it)
  broken=""
  for f in "${signed[@]}"; do codesign --verify --strict "$f" 2>> "$tmp/signature" || broken="$broken ${f##*/}"; done
  [ -z "$broken" ] || { sed 's/^/  /' "$tmp/signature" >&2; fail "the signature doesn't hold:$broken"; }
fi

[ "$status" = 0 ] && echo "binary: ok (stage A's program$also, stripped; nothing exported; no WebKit or PDFKit linked)"
exit "$status"
