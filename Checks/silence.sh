#!/usr/bin/env bash
# The alert-sound silencer's checks (Checks/silence/silence.c, linked into every check binary): a lint that every check
# binary Checks/*.sh builds links it, then Checks/silence/main.swift, which proves the guard holds and only then calls
# each way to the alert sound once, seeing each counted and none heard. Nothing outside build/ written.
# Beside it, the lint of the throwaway home (Checks/home.sh): every suite that builds an app binary runs it there and
# refuses first anywhere else.
#   Checks/silence.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/silence/build.sh"

# ── the lint: every Checks/*.sh that builds a check binary builds the silencer and links it (silence_link into the
# flags its swiftc takes; Checks/vendor.sh runs the vendored cl_kit's own suites and builds nothing here) ──
lint=0
for f in "$here"/*.sh; do
  grep -q '^ *swiftc ' "$f" || continue
  if ! grep -q '^build_silence "\$out"' "$f" || ! grep -q '< <(silence_link "\$out")' "$f"; then
    echo "FAIL silence lint: $(basename "$f") builds a check binary without the silencer (build_silence, silence_link)"
    lint=1
  fi
done
[ "$lint" = 0 ] && echo "silence lint: every check binary links the silencer"

# ── and beside it: every suite that builds an app binary runs it in a throwaway home, and its main refuses first ──
. "$here/home.sh"
home_lint "$here" || lint=1

build_silence "$out"
link=(); while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/silence" "$here/silence/main.swift" "${link[@]}" -framework AppKit -framework AudioToolbox
status=0
"$out/silence" || status=$?
[ "$lint" = 0 ] || status=1
exit "$status"
