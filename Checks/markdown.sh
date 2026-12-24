#!/usr/bin/env bash
# An answer's Markdown while it streams (Sources/StreamMarkdown.swift): read piece by piece it gives, at every moment, the blocks that
# reading the whole text gives (thousands of random texts cut into pieces of 1 to 64 bytes, against the reading it replaced,
# Checks/markdown/reference.swift), and what is read for a piece doesn't grow with the answer. Then the times, printed and not judged: 20 KB
# streamed into the last of 50 turns in the real panel (p50, p95, max of an update). The whole app but its main.swift, built as it ships
# (ship_flags), and Checks/markdown/main.swift in its place. No `claude`, no account, nothing on any screen, nothing outside build/ written.
#   Checks/markdown.sh                 QC_SEED=<n>: other random texts; QC_NO_BENCH=1: without the times
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/home.sh"                     # the suite's binary runs in a throwaway home, sample data only
. "$repo/scripts/modules.sh"          # the shared modules the app imports, built first
build_modules "$out/modules-markdown" -O
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules-markdown")
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
sources=()
for f in "$repo"/Sources/*.swift; do [ "$(basename "$f")" = main.swift ] || sources+=("$f"); done
swiftc "${ship_flags[@]}" -swift-version 5 -target arm64-apple-macos13.0 -o "$out/markdown" "${sources[@]}" "$here/quiet.swift" "$here/home.swift" "$here/homeapp.swift" "$here/markdown/reference.swift" "$here/markdown/main.swift" "${link[@]}" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework WebKit
check_home "$out/markdown"
check_run "$out/markdown"
