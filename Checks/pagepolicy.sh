#!/usr/bin/env bash
# The page policy's checks (Sources/PagePolicy.swift, the Content-Security-Policy every html block's page is loaded under, in the
# chat and in the Preview window): what it says, that it always comes before anything of the page, and, in a web view that has
# nothing else of the app's isolation (no rule list, JavaScript on), that WebKit holds a page to it: inline styles and data:
# images work, no script runs, nothing is fetched (a listener on 127.0.0.1 counts), and the page looks as it did without it.
# Only that file, no other part of the app. No window, no mouse, nothing outside build/ written.
#   Checks/pagepolicy.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/home.sh"                     # the suite's binary runs in a throwaway home, sample data only
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
link=(); while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/pagepolicy" "$repo/Sources/PagePolicy.swift" "$here/home.swift" "$here/pagepolicy/main.swift" "${link[@]}" \
  -framework AppKit -framework WebKit
check_home "$out/pagepolicy"
check_run "$out/pagepolicy"
