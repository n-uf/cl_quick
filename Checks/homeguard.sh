#!/usr/bin/env bash
# The check of the check suites' own guard (Checks/home.sh, Checks/home.swift): a binary with the whole app in it refuses
# to run with the real home, or with any one part of the throwaway one missing; started through the helper, every home and
# support path the app derives is under the throwaway home and what can't be redirected is closed. The sandbox denies all
# it must, each of its denials is one this check needs, and the ways to another program are tried on stand-ins of our own.
# The lint that holds the suites to it is proved on probe suites. No window, no `claude`; nothing of the person's is read,
# and no name or full path is printed. Run it before any suite that runs the app.
#   Checks/homeguard.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"          # -P: the database names the stand-ins by their real path
repo="$(cd "$here/.." && pwd -P)"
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
# two tools of this check, with no code of the app in them: policy asks the sandbox what it would deny; standin is "another
# program", and the caller that tries to reach it
clang -arch arm64 -mmacosx-version-min=13.0 -Wall -Wextra -Werror -o "$out/policy" "$here/homeguard/policy.c" \
  -L"$out" -Wl,-needed-lqcsilence
clang -arch arm64 -mmacosx-version-min=13.0 -fobjc-arc -Wall -Werror -o "$out/standin" "$here/homeguard/standin.m" \
  -L"$out" -Wl,-needed-lqcsilence -framework AppKit -framework CoreServices -framework ServiceManagement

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

# ── what the sandbox must deny, asked of the sandbox itself (nothing is read, opened or signalled) ──
# The list is this check's own, not read from the profile: a denial taken out of Checks/home.sh shows here.
let_through() { # under check_sandbox: prints each of them that it would let through
  row() { local what="$1"; shift; [ "$("${check_sandbox[@]}" "$out/policy" "$@" 2>&1)" = denied ] || echo "$what"; }
  # of a path that isn't there the sandbox says "denied" whatever its rules, so it must be there
  path_row() { [ -e "$3" ] || { echo "$1 (nothing there to ask about)"; return; }; row "$1" "$2" path "$3"; }
  path_row "reading the person's home"                   file-read-data  "$check_persons_home"
  path_row "writing to it"                               file-write-data "$check_persons_home"
  path_row "reading the installed app's temporary files" file-read-data  "$check_app_temp"
  path_row "reading managed preferences"                 file-read-data  "$check_managed_preferences"
  path_row "reading managed Claude Code settings"        file-read-data  "$check_managed_claude"
  local service
  for service in com.apple.cfprefsd.daemon com.apple.cfprefsd.agent com.apple.SecurityServer com.apple.secd \
                 com.apple.securityd.xpc com.apple.security.agent com.apple.xpc.smd com.apple.lsd.modifydb; do
    row "reaching $service" mach-lookup name "$service"
  done
  row "sending an Apple event"                      appleevent-send
  row "opening an app"                              lsopen
  row "signalling a process that isn't its own"     signal $$
  path_row "running launchctl"                      'process-exec*' /bin/launchctl
  unset -f row path_row
}
# the sandbox is told the real places; then folders of our own stand in for those that may not be on this machine
if [ "$check_app_temp" = "$(cd "$(getconf DARWIN_USER_TEMP_DIR)" && pwd -P)/local.n-uf.cl-quick" ] \
   && [ "$check_managed_preferences" = "/Library/Managed Preferences" ] \
   && [ "$check_managed_claude" = "/Library/Application Support/ClaudeCode" ]
then ok "the sandbox is told where the app's temporary files and the managed settings are"
else no "the sandbox is told other places for the app's temporary files or the managed settings"; fi
places=("$check_app_temp" "$check_managed_preferences" "$check_managed_claude")
there="$checks_tmp/denial-probe"
rm -rf "$there"; mkdir -p "$there/app-temp" "$there/managed-preferences" "$there/claude-code"
check_app_temp="$there/app-temp" check_managed_preferences="$there/managed-preferences" check_managed_claude="$there/claude-code"
check_prepare "$out/homeguard"
rules=("${check_denials[@]}")
said="$(let_through)"
if [ -z "$said" ]; then ok "the sandbox denies all it must"; else no "the sandbox lets through: ${said//$'\n'/; }"; fi
if "${check_sandbox[@]}" /bin/sh -c 'sleep 5 & "$1" signal $!; rc=$?; kill $!; exit $rc' sh "$out/policy" | grep -q '^allowed'
then ok "a suite can still signal a process of its own"; else no "a suite can't signal its own child"; fi
# …and each denial of the profile is one that something above depends on: without it, this check is red
for rule in "${rules[@]}"; do
  check_left_out="$rule"; check_prepare "$out/homeguard"
  said="$(let_through)"
  if [ -n "$said" ]; then ok "without the denial '$rule' it is red (${said//$'\n'/; })"; else no "nothing here depends on the denial '$rule'"; fi
done
check_left_out=""
check_app_temp="${places[0]}" check_managed_preferences="${places[1]}" check_managed_claude="${places[2]}"
rm -rf "$there"

# ── and by doing it: the app's ways to another program, on stand-ins of our own, under the whole sandbox ──
# Each is first shown to work from outside where it can, so that "nothing happened" means something.
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
standins="$out/.standins"          # hidden: the system's indexing leaves it alone, so only a call of ours registers these
target="$standins/Target.app"
target_id=local.n-uf.cl-quick-checks.target
caller="$standins/Caller.app/Contents/MacOS/standin"
bundle() { # bundle NAME ID
  mkdir -p "$standins/$1.app/Contents/MacOS"
  printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0"><dict>' \
    "<key>CFBundleIdentifier</key><string>$2</string>" '<key>CFBundleVersion</key><string>1</string>' \
    '<key>CFBundleExecutable</key><string>standin</string><key>CFBundlePackageType</key><string>APPL</string>' \
    '<key>LSUIElement</key><true/></dict></plist>' > "$standins/$1.app/Contents/Info.plist"
  cp "$out/standin" "$out/libqcsilence.dylib" "$standins/$1.app/Contents/MacOS/"
}
stop_standins() { # by the process ids they wrote
  local mark
  for mark in "$standins"/started.*; do
    [ -e "$mark" ] || continue
    kill "${mark##*.}" 2> /dev/null || true
    rm -f "$mark"
  done
}
forget_standins() {
  stop_standins
  "$lsregister" -u "$target" > /dev/null 2>&1 || true
  "$lsregister" -u "$standins/Caller.app" > /dev/null 2>&1 || true
}
a_standin_started() { # within N tenths of a second
  local i
  for ((i = 0; i < $1; i++)); do
    ! compgen -G "$standins/started.*" > /dev/null || return 0
    sleep 0.1
  done
  return 1
}

rm -rf "$standins"
bundle Target "$target_id"
bundle Caller local.n-uf.cl-quick-checks.caller
# the traps are taken off at the end of this section, so they run only when the script stops early: red, then. (Without the
# exit in the EXIT trap, bash 3.2 ends 0 after a syntax error, with the status of the trap's last command.)
trap 'rc=$?; forget_standins; echo "homeguard: FAILED (it stopped before its end)"; [ "$rc" != 0 ] || rc=1; exit "$rc"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
check_prepare "$out/homeguard"
inside() { "${check_sandbox[@]}" "$@" 2>&1 || true; }

# The app registry. "Is it known?" proves nothing: the system can find a new app by itself, without being told. So
# the stand-in is registered by hand first, then changed, and each call from inside must be refused and leave the
# database's record of it exactly as it was: a registration that got through would change the version, the sequence
# number and the date in it. The record is read from outside, from the database's own dump.
record() {
  { "$lsregister" -dump Bundle 2> /dev/null || true; } | awk -v at="$target (0x" '
    /^-----/ { if (index(block, at)) printf "%s", block; block = ""; next }
    { block = block $0 "\n" }
    END { if (index(block, at)) printf "%s", block }' | sed 's/, 𝛥[^)]*)/)/g'      # (𝛥: how long ago, which only time changes)
}
version() { sed "s|<key>CFBundleVersion</key><string>[0-9]*</string>|<key>CFBundleVersion</key><string>$1</string>|" \
              "$target/Contents/Info.plist" > "$standins/plist" && cp "$standins/plist" "$target/Contents/Info.plist"; }
differs() { diff <(printf '%s' "$1") <(printf '%s' "$2") | grep -E '^[<>] (version|sequenceNum|reg date|path):' | tr -s ' ' | tr '\n' ' ' | sed "s|$standins|<stand-ins>|g"; }
refused_and_unchanged() { # NAME COMMAND…: from inside the sandbox
  local name="$1" before after said; shift
  before="$(record)"
  said="$(inside "$@")"; sleep 2
  after="$(record)"
  # -10822 and no other: "the server can't be reached", from LSRegisterURL (`status`) or from lsregister (after the path)
  if grep -qE '(^status |: )-10822$' <<<"$said" && [ -n "$before" ] && [ "$after" = "$before" ]
  then ok "stand-ins: $name is refused and changes nothing"
  else no "stand-ins: $name from inside ($(tail -1 <<<"$said" | sed "s|$standins|<stand-ins>|g"); record: ${#before} then ${#after} characters; $(differs "$before" "$after"))"; fi
}
forget_standins; sleep 2
"$lsregister" -f "$target" > /dev/null 2>&1 || true; sleep 2
first="$(record)"
if [ -n "$first" ]; then ok "stand-ins: (registered by hand, the database has a record of it)"
else no "stand-ins: no record of the stand-in in the database's dump, so the three below prove nothing"; fi
version 2
refused_and_unchanged "LSRegisterURL" "$caller" register "$target"
refused_and_unchanged "lsregister -f" "$lsregister" -f "$target"
refused_and_unchanged "lsregister -u" "$lsregister" -u "$target"
before="$(record)"          # taken right before each control, so only the control can be what changes it
"$lsregister" -f "$target" > /dev/null 2>&1 || true; sleep 2
after="$(record)"
if [ -n "$after" ] && [ "$after" != "$before" ]; then ok "stand-ins: (from outside it changes the record)"
else no "stand-ins: the control didn't change the record, so the three above prove nothing"; fi
before="$after"
"$lsregister" -u "$target" > /dev/null 2>&1 || true; sleep 2
if [ -n "$before" ] && [ -z "$(record)" ]; then ok "stand-ins: (from outside it unregisters)"
else no "stand-ins: the control didn't unregister it, so 'lsregister -u changes nothing' proves nothing"; fi

# opening an app
stop_standins
said="$(inside "$caller" open "$target")"
if ! a_standin_started 30 && grep -q '^openURL 0' <<<"$said" && grep -q '^openApplication 0' <<<"$said"
then ok "stand-ins: NSWorkspace opens nothing"; else no "stand-ins: NSWorkspace from inside (${said//$'\n'/, })"; fi
stop_standins
inside /usr/bin/open -g "$target" > /dev/null
if ! a_standin_started 30; then ok "stand-ins: /usr/bin/open opens nothing"; else no "stand-ins: /usr/bin/open from inside started it"; fi
stop_standins
"$caller" open "$target" > /dev/null 2>&1 || true
if a_standin_started 100; then ok "stand-ins: (from outside it starts)"; else no "stand-ins: the control didn't start it, so the two above prove nothing"; fi
sleep 1; stop_standins

# ending a running app: NSRunningApplication terminate, then forceTerminate
"$target/Contents/MacOS/standin" > /dev/null 2>&1 &
running=$!
a_standin_started 100 || true
sleep 1
said="$(inside "$caller" terminate "$target_id")"
if grep -q '^seen [1-9]' <<<"$said" && kill -0 "$running" 2> /dev/null
then ok "stand-ins: terminate and forceTerminate end nothing"; else no "stand-ins: terminate from inside (${said//$'\n'/, })"; fi
"$caller" terminate "$target_id" > /dev/null 2>&1 || true
if ! kill -0 "$running" 2> /dev/null; then ok "stand-ins: (from outside it ends)"; else no "stand-ins: the control didn't end it, so the one above proves nothing"; fi
stop_standins
wait "$running" 2> /dev/null || true

# login items (SMAppService) and launchctl
said="$(inside "$caller" login)"
control="$("$caller" login 2>&1 || true)"
if grep -q '^unregister 0 ' <<<"$said" && [ "$said" != "$control" ]
then ok "stand-ins: SMAppService's service is not reached"; else no "stand-ins: SMAppService from inside answers as from outside ($said, $control)"; fi
if ! "${check_sandbox[@]}" /bin/launchctl version > /dev/null 2>&1 && /bin/launchctl version > /dev/null 2>&1
then ok "stand-ins: launchctl doesn't run"; else no "stand-ins: launchctl from inside"; fi

forget_standins
trap - EXIT HUP INT TERM
rm -rf "$standins"

# the right start, on a sample profile with its sample Claude Code folder
support="$CHECK_HOME/Library/Application Support/cl_quick"
mkdir -p "$support" "$CHECK_HOME/.claude-sample"
printf '%s\n' '[{"id":"sample","name":"Sample Person","folder":"~/.claude-sample"}]' > "$support/profiles.json"
printf '%s\n' '{"oauthAccount":{"accountUuid":"00000000-0000-4000-8000-0000000000a1","emailAddress":"sample@example.com"}}' \
  > "$CHECK_HOME/.claude-sample/.claude.json"
check_run "$out/homeguard" QC_HOMEGUARD_LOAD=1 || status=1
[ "$status" = 0 ] && echo "homeguard: the guard holds" || echo "homeguard: FAILED"
exit "$status"
