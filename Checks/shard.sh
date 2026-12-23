#!/usr/bin/env bash
# The checks of a suite's shares (Checks/shard.swift): for the panel suite's own parts and for made-up ones, every way to cut
# them gives each part to exactly one share, in order and none empty, the same each time, and a wrong k/N is refused. And the
# parts' list (Checks/panel/parts.swift) against Checks/panel/main.swift: every part named there is in the list and in its
# order, so no block can fall between the shares. No code of the app, no window; a few seconds.
#   Checks/shard.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/home.sh"                     # the suite's binary runs in a throwaway home, sample data only
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
link=(); while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/shard" "$here/shard.swift" "$here/panel/parts.swift" "$here/home.swift" "$here/shard/main.swift" "${link[@]}"
check_home "$out/shard"
check_run "$out/shard" QC_PANEL_MAIN="$here/panel/main.swift"
