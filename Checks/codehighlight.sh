#!/usr/bin/env bash
# The colours of a code block (Modules/quick_ui/CodeHighlight.swift): what is a comment, a string, a keyword, a diff's added line… in every
# language it reads, a block read in pieces against the same one read whole (random texts), the colours' contrast, and how long a huge block
# takes. That file, its table (CodeLanguages.swift) and the colour tokens alone, compiled as they ship, with Checks/codehighlight/main.swift: no module, no app, no window;
# a few seconds.
#   Checks/codehighlight.sh            QC_SEED=<n>: other random texts
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/home.sh"                     # the suite's binary runs in a throwaway home, sample data only
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
link=(); while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
swiftc -Osize -wmo -swift-version 5 -target arm64-apple-macos13.0 -o "$out/codehighlight" "$repo/Modules/quick_ui/CodeHighlight.swift" "$repo/Modules/quick_ui/CodeLanguages.swift" "$repo/Modules/quick_ui/Tokens.swift" \
  "$here/home.swift" "$here/codehighlight/main.swift" "${link[@]}" -framework AppKit -framework SwiftUI
check_home "$out/codehighlight"
check_run "$out/codehighlight"
