#!/usr/bin/env bash
# The panel's checks (a move never changes the size; fit() stays out during a move or a live resize): the whole app but its
# main.swift, and Checks/panel/main.swift in its place. No mouse, no event posting, nothing outside build/ written.
#   Checks/panel.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
"$repo/scripts/ui-guard.sh"           # new UI goes in Modules/quick_ui/, not Sources/ (the baseline is scripts/ui-legacy.txt)
. "$repo/scripts/modules.sh"          # the shared modules the app imports (ClaudeAuth and below), built first
build_modules "$out/modules-panel" -Onone -enable-testing
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules-panel")
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
sources=()
for f in "$repo"/Sources/*.swift; do [ "$(basename "$f")" = main.swift ] || sources+=("$f"); done
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/panel" "${sources[@]}" "$here/quiet.swift" "$here/panel/inline.swift" "$here/panel/toolsa.swift" "$here/panel/pictureviewer.swift" "$here/panel/sendqueue.swift" "$here/panel/attachrow.swift" "$here/panel/anchorchips.swift" "$here/panel/waiting.swift" "$here/panel/waitinglogic.swift" "$here/panel/main.swift" "${link[@]}" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework WebKit
chmod +x "$here/stub-claude"
QC_STUB_PATH="$here/stub-claude" QC_SAMPLE_DIR="$out/sample-claude" "$out/panel"
