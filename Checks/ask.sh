#!/usr/bin/env bash
# The real-claude check of the short ask (Sources/ShortAsk.swift), the one cl_quick's usage refresher and sign-in word run: the
# installed `claude`, asked `initialize` and `get_usage` only (never a model message), in a fresh throwaway folder (not
# signed in: no account, a clean stop) and, only for a folder you name, once more in that folder. It never looks for an
# account of its own. It prints pass or fail, how each ask ended and the stop step that ended `claude`; an address shows
# only as "<address>". Its work folders are in the throwaway home under build/checks/ and removed after. Never the
# Keychain (Claude Code reads its own sign-in as it always does; in the throwaway home it can't reach it).
#   Checks/ask.sh                          the throwaway folder only, in a throwaway home (Checks/home.sh)
#   QC_CONFIG=~/.claude-x Checks/ask.sh    that folder too: your real account, with your real home
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/home.sh"
. "$repo/scripts/modules.sh"
build_modules "$out/modules-ask" -Onone -enable-testing
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules-ask")
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/ask" "$repo/Sources/ClaudeFinder.swift" "$repo/Sources/ClaudeLimits.swift" "$repo/Sources/ShortAsk.swift" "$here/home.swift" "$here/ask/main.swift" "${link[@]}"

claude="${QC_CLAUDE:-$(command -v claude || true)}"       # found here: the throwaway home has none of the person's places
unset QC_ASK_PROFILE QC_ASK_WORK                           # set below, never taken from the environment
check_home "$out/ask"
work="$CHECK_HOME/work"
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT
if [ -n "${QC_CONFIG:-}" ]; then
  [ -d "$QC_CONFIG" ] || { echo "FAIL ask: QC_CONFIG names no folder; name one that exists" >&2; exit 1; }
  check_run_named_account "$QC_CONFIG" "$out/ask" QC_CLAUDE="$claude" QC_ASK_WORK="$work" QC_ASK_PROFILE="$QC_CONFIG"
else
  check_allow_program "$claude"
  check_run "$out/ask" QC_CLAUDE="$claude" QC_ASK_WORK="$work"
fi
