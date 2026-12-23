#!/usr/bin/env bash
# The menu bar menu's checks: each profile's block (its words, colours, the address blurred until the pointer is on it,
# no usage for a standby account, "No usage yet"), the items the menu is built from, and the background refresh of old
# numbers against a stand-in `claude` (stub-claude; one at a time, throttled, only `get_usage`), the readings shared with
# cl_audit through agent-usage's library and Remove cl_quick data… (Checks/menu/exchange.swift). The whole app but its
# main.swift, and Checks/menu/main.swift in its place. No window, no mouse, no real `claude`, no account: sample names
# and example.com addresses; a throwaway home under build/ (Checks/home.sh), nothing of the user's read or written.
#   Checks/menu.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/home.sh"                     # the suite's binary runs in a throwaway home, sample data only
. "$repo/scripts/modules.sh"          # the shared modules the app imports (ClaudeAuth and below), built first
build_modules "$out/modules-menu" -Onone -enable-testing
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules-menu")
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
sources=()
for f in "$repo"/Sources/*.swift; do [ "$(basename "$f")" = main.swift ] || sources+=("$f"); done
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/menu" "${sources[@]}" "$here/quiet.swift" "$here/home.swift" "$here/homeapp.swift" "$here/menu/exchange.swift" "$here/menu/main.swift" "${link[@]}" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework WebKit
chmod +x "$here/stub-claude"
check_home "$out/menu"
check_run "$out/menu" QC_STUB_PATH="$here/stub-claude" QC_WORK="$CHECK_HOME/menu-work" QC_IDENTITY_CASES="$here/menu/identity.json"
