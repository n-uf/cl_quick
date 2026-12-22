#!/usr/bin/env bash
# The check of the check suites' own guard (Checks/home.sh, Checks/home.swift): a binary with the whole app in it refuses
# to run with the real home, or with any one part of the throwaway one missing; started through the helper, every home and
# support path the app derives is under the throwaway home and what can't be redirected is closed. The lint that holds the
# suites to it is proved on probe suites. No window, no `claude`; nothing of the person's is read, and no name or full path
# is printed. Run it before any suite that runs the app.
#   Checks/homeguard.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/home.sh"
. "$repo/scripts/modules.sh"          # the shared modules the app imports (ClaudeAuth and below), built first
build_modules "$out/modules-homeguard" -Onone -enable-testing
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules-homeguard")
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
sources=()
for f in "$repo"/Sources/*.swift; do [ "$(basename "$f")" = main.swift ] || sources+=("$f"); done
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/homeguard" "${sources[@]}" "$here/home.swift" "$here/homeapp.swift" "$here/homeguard/main.swift" "${link[@]}" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework WebKit

status=0
home_lint "$here" || status=1
home_lint_selftest "$out/home-lint-probe" || status=1

check_home "$out/homeguard"
if [ -n "${QC_COMPILE_ONLY:-}" ]; then echo "homeguard: compiled, NOT RUN (QC_COMPILE_ONLY)"; exit 75; fi

# the wrong starts: each must end with 4 and say why, naming no path
refuses() { # name, command…
  local name="$1" said rc=0; shift
  said="$("$@" 2>&1)" || rc=$?
  if [ "$rc" = 4 ] && grep -q '^refusing to run: ' <<<"$said" && ! grep -q '/Users/' <<<"$said"; then
    echo "PASS refuses: $name ($(sed -n 's/^refusing to run: \([^.]*\)\..*/\1/p' <<<"$said"))"
  else
    echo "FAIL $name: ended with $rc, not a refusal"; status=1
  fi
}
check_prepare "$out/homeguard"
theirs="$(eval "printf %s ~$(id -un)")"
mkdir -p "$out/home/homeguard-other"
with() { /usr/bin/env -i "${check_env[@]}" "$@" "${check_sandbox[@]}" "$check_bin"; }      # a helper run, one thing changed
refuses "started as a person would, with the real home" env -u CFFIXED_USER_HOME -u QC_HOMEGUARD_LOAD "$check_bin"
refuses "HOME is the real home" with "HOME=$theirs"
refuses "CFFIXED_USER_HOME is the real home" with "CFFIXED_USER_HOME=$theirs"
refuses "both are another folder than its own throwaway home" with "HOME=$out/home/homeguard-other" "CFFIXED_USER_HOME=$out/home/homeguard-other"
refuses "a named account does not open a suite that takes none" with "HOME=$theirs" "QC_REAL_ACCOUNT=$theirs/.claude-sample"
refuses "the temporary folder is the person's own" with "DIRHELPER_USER_DIR_SUFFIX="
refuses "no sandbox" /usr/bin/env -i "${check_env[@]}" "$check_bin"
rmdir "$out/home/homeguard-other"

# the right start, on a sample profile with its sample Claude Code folder
support="$CHECK_HOME/Library/Application Support/cl_quick"
mkdir -p "$support" "$CHECK_HOME/.claude-sample"
printf '%s\n' '[{"id":"sample","name":"Sample Person","folder":"~/.claude-sample"}]' > "$support/profiles.json"
printf '%s\n' '{"oauthAccount":{"accountUuid":"00000000-0000-4000-8000-0000000000a1","emailAddress":"sample@example.com"}}' \
  > "$CHECK_HOME/.claude-sample/.claude.json"
check_run "$out/homeguard" QC_HOMEGUARD_LOAD=1 || status=1
[ "$status" = 0 ] && echo "homeguard: the guard holds" || echo "homeguard: FAILED"
exit "$status"
