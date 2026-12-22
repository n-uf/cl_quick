#!/usr/bin/env bash
# The model and thinking controls' checks (a bar per family; picking any value moves nothing; a click on a bar's centre
# picks it; the scroll wheel steps): the whole app but its main.swift, and Checks/bars/main.swift in its place. No mouse,
# no event posting, nothing outside build/ written.
#   Checks/bars.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/home.sh"                     # the suite's binary runs in a throwaway home, sample data only
. "$repo/scripts/modules.sh"          # the shared modules the app imports (ClaudeAuth and below), built first
build_modules "$out/modules-bars" -Onone -enable-testing
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules-bars")
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
sources=()
for f in "$repo"/Sources/*.swift; do [ "$(basename "$f")" = main.swift ] || sources+=("$f"); done
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/bars" "${sources[@]}" "$here/quiet.swift" "$here/home.swift" "$here/homeapp.swift" "$here/bars/main.swift" "${link[@]}" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework WebKit
check_home "$out/bars"
check_run "$out/bars"
