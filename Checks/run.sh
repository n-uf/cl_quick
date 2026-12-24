#!/usr/bin/env bash
# The quick chat's checks: the stream-json parser, the `claude` command and its environment, the Markdown blocks, the
# kept-alive process against a stand-in `claude` (stub-claude), and a profile's accounts on cl_kit's account rule (the
# seat keys, the stored keys' move and backup, whose numbers a running claude's are). No account, no network, nothing
# outside the repo but the checks' own temporary folder; it runs in a throwaway home (Checks/home.sh).
#   Checks/run.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/home.sh"                     # the suite's binary runs in a throwaway home, sample data only
. "$repo/scripts/modules.sh"          # Accounts.swift imports ClaudeAuth and ProfileCore: the shared modules, built first
build_modules "$out/modules-run" -Onone -enable-testing
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules-run")
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
chmod +x "$here/stub-claude"
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/checks" \
  "$repo/Sources/Engine.swift" "$repo/Sources/ClaudeLimits.swift" "$repo/Sources/ShortAsk.swift" "$repo/Sources/Markdown.swift" "$repo/Sources/StreamMarkdown.swift" "$repo/Sources/Accounts.swift" \
  "$repo/Sources/AccountKey.swift" "$repo/Sources/Trail.swift" "$repo/Sources/Updates.swift" \
  "$repo/Sources/ClaudeFinder.swift" "$repo/Sources/AddressKeyLabel.swift" "$repo/Sources/APIKey.swift" "$here/kitmoved.swift" \
  "$here/apikeychecks.swift" "$here/updatechecks.swift" "$here/home.swift" "$here/main.swift" \
  "${link[@]}" -framework AppKit -framework SwiftUI
check_home "$out/checks"
check_run "$out/checks" QC_STUB_PATH="$here/stub-claude" QC_WORK="$CHECK_HOME/work"
