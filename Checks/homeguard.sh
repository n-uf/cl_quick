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

# the checks' own temporary folder, outside the repository: the probe trees below stand there
checks_tmp="$(cd "$(getconf DARWIN_USER_TEMP_DIR)" && pwd -P)/clq-checks"
mkdir -p -m 700 "$checks_tmp"
ok() { echo "PASS $1"; }
no() { echo "FAIL $1"; status=1; }

# ── names: nothing outside its own folder is ever emptied ──
names="$out/name-probe"
rm -rf "$names"
mkdir -p "$names/build/checks/home"
touch "$names/build/checks/keep" "$names/build/checks/home/keep"
for bad in "" . .. "a b" 'x;y' 'x$y' 'x*'; do
  rc=0; said="$( (check_home "$names/build/checks/$bad") 2>&1 )" || rc=$?
  if [ "$rc" = 2 ] && grep -q '^refusing' <<<"$said" && [ -e "$names/build/checks/keep" ] && [ -e "$names/build/checks/home/keep" ]
  then ok "check_home refuses the name '$bad'"; else no "check_home took the name '$bad' (ended $rc)"; fi
done
rm -rf "$names"
outside="$checks_tmp/selftest-outside"
mkdir -p "$outside"; touch "$outside/keep"
rc=0; said="$( (home_lint_selftest "$outside") 2>&1 )" || rc=$?
if [ "$rc" = 2 ] && grep -q '^refusing' <<<"$said" && [ -e "$outside/keep" ]
then ok "the lint's selftest deletes nothing outside build/checks"; else no "the lint's selftest took a folder outside build/checks (ended $rc)"; fi
rm -rf "$outside"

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
refuses "TMPDIR is the person's own temporary folder" with "TMPDIR=$(getconf DARWIN_USER_TEMP_DIR)"
refuses "no sandbox" /usr/bin/env -i "${check_env[@]}" "$check_bin"
rmdir "$out/home/homeguard-other"

# ── a program kept under the home (ask.sh, real.sh: `claude`): it runs, and nothing beside it can be read ──
# A stand-in home of our own, outside the repository, takes the person's place in the sandbox.
probe="$checks_tmp/allow-probe"
rm -rf "$probe"
h="$probe/home"
mkdir -p "$h/.local/bin" "$h/.local/share/claude/versions" "$h/.claude/local" "$h/.nvm/v/bin" "$h/.nvm/v/lib/node_modules/pkg"
program() { cp "$1" "$2"; codesign -f -s - "$2" 2> /dev/null; }       # program FROM TO: a stand-in binary
program /bin/echo "$h/.local/share/claude/versions/1.0"
ln -s ../share/claude/versions/1.0 "$h/.local/bin/claude"
program /bin/echo "$h/.claude/local/claude"
program /bin/echo "$h/claude"
program /bin/cat "$h/.nvm/v/bin/node"
printf '#!/usr/bin/env node\n' > "$h/.nvm/v/lib/node_modules/pkg/cli.js"; chmod +x "$h/.nvm/v/lib/node_modules/pkg/cli.js"
ln -s ../lib/node_modules/pkg/cli.js "$h/.nvm/v/bin/claude"
secrets=("$h/secret" "$h/.claude/secret" "$h/.claude/local/secret" "$h/.local/share/claude/versions/secret" "$h/.nvm/v/secret" "$h/.nvm/v/lib/secret")
for s in "${secrets[@]}"; do echo sample > "$s"; done

closed() { # under check_sandbox: no secret is read, sized or listed
  local s
  for s in "${secrets[@]}"; do
    if "${check_sandbox[@]}" /bin/cat "$s" > /dev/null 2>&1; then echo "read ${s#"$h"/}"; return 1; fi
    if "${check_sandbox[@]}" /usr/bin/stat -f %z "$s" > /dev/null 2>&1; then echo "sized ${s#"$h"/}"; return 1; fi
  done
  if "${check_sandbox[@]}" /bin/ls "$h/.claude" > /dev/null 2>&1; then echo "listed .claude"; return 1; fi
}
allowed() { # allowed NAME PROGRAM
  local rc=0 said
  said="$( (
    check_persons_home="$h"
    check_allow_program "$2" || exit 3
    check_prepare "$out/homeguard" || exit 4
    "${check_sandbox[@]}" /usr/bin/env "PATH=$(dirname "$2"):/usr/bin:/bin" "$2" > /dev/null || { echo "it didn't run"; exit 5; }
    closed || exit 6
  ) 2>&1 )" || rc=$?
  if [ "$rc" = 0 ]; then ok "allowed program: $1 runs, nothing beside it is read"; else no "allowed program: $1 (ended $rc: $(sed "s|$probe|<probe>|g" <<<"$said" | tail -2))"; fi
}
refused_program() { # refused_program NAME PROGRAM
  local rc=0 said
  said="$( (check_persons_home="$h"; check_allow_program "$2") 2>&1 )" || rc=$?
  if [ "$rc" = 2 ] && grep -q '^refusing' <<<"$said"; then ok "allowed program: $1 is refused"; else no "allowed program: $1 was not refused (ended $rc)"; fi
}
allowed "a binary behind a link into a versions folder" "$h/.local/bin/claude"
allowed "a binary in ~/.claude/local" "$h/.claude/local/claude"
allowed "a binary in the home itself" "$h/claude"
allowed "a node script with its node, from a package folder" "$h/.nvm/v/bin/claude"
rm "$h/.claude/local/claude" "$h/claude"
printf '#!/bin/sh\nexit 0\n' > "$h/.claude/local/claude"; printf '#!/bin/sh\nexit 0\n' > "$h/claude"
chmod +x "$h/.claude/local/claude" "$h/claude"
refused_program "a script in ~/.claude/local" "$h/.claude/local/claude"
refused_program "a script in the home itself" "$h/claude"
rm -rf "$probe"

# the right start, on a sample profile with its sample Claude Code folder
support="$CHECK_HOME/Library/Application Support/cl_quick"
mkdir -p "$support" "$CHECK_HOME/.claude-sample"
printf '%s\n' '[{"id":"sample","name":"Sample Person","folder":"~/.claude-sample"}]' > "$support/profiles.json"
printf '%s\n' '{"oauthAccount":{"accountUuid":"00000000-0000-4000-8000-0000000000a1","emailAddress":"sample@example.com"}}' \
  > "$CHECK_HOME/.claude-sample/.claude.json"
check_run "$out/homeguard" QC_HOMEGUARD_LOAD=1 || status=1
[ "$status" = 0 ] && echo "homeguard: the guard holds" || echo "homeguard: FAILED"
exit "$status"
