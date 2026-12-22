#!/usr/bin/env bash
# The sound wrapper's checks (scripts/quiet-suite.sh), with stand-ins only: a copy of the script in a made-up worktree
# under build/, stand-in suites there, a stand-in for `log stream` and for `logger` (they talk through a file), and
# sleeping processes under the suite binary's name. Covered: quiet and passing or failing; beeped (the binary is killed,
# no other one); a reader that never starts, never delivers or dies midway; the heavy queue; Ctrl-C; a name that is no
# suite. No compile, no app, no sound, no system log, nothing outside build/.
#   Checks/quietsuite.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
work="$repo/build/checks/quietsuite-work"
wt="$work/wt"
rm -rf "$work"; mkdir -p "$wt/scripts" "$wt/Checks" "$work/bin" "$work/home" "$work/tmp"
cp "$repo/scripts/quiet-suite.sh" "$wt/scripts/"
fails=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; fails=$((fails + 1)); }

# the stand-ins: `logger` appends its line to the channel, `log stream` prints what appears there
cat > "$work/bin/log" <<'EOF'
#!/usr/bin/env bash
[ "$QS_READER" = nostart ] && { echo "log: stand-in cannot run" >&2; exit 1; }
echo "$$" > "$QS_WORK/reader.pid"
echo "Filtering the log data using: $*"
exec 3< "$QS_WORK/channel"
while :; do
  if IFS= read -r line <&3; then
    [ "$line" = DIE ] && exit 1
    [ "$QS_READER" = deaf ] || echo "stand-in $line"
  else
    sleep 0.05
  fi
done
EOF
cat > "$work/bin/logger" <<'EOF'
#!/usr/bin/env bash
echo "logger: $*" >> "$QS_WORK/channel"
EOF

# the stand-in suites; each leaves `ran` behind, to tell whether it was started
suite() { # name, body
  printf '#!/usr/bin/env bash\ntouch "$QS_WORK/ran"\n%s\n' "$2" > "$wt/Checks/$1.sh"
}
suite good 'echo "the suite ran"'
suite bad 'echo "the suite failed"; exit 7'
# $1 (in the body): the binary's name. Its own stand-in binary, one of another worktree and one with a longer name; then
# the sound server's line
beeping='bin() { exec -a "$1" /bin/sleep "$2"; }
bin "$PWD/build/checks/$me" 20 & own=$!
bin "$QS_WORK/elsewhere/build/checks/$me" 20 & other=$!
bin "$PWD/build/checks/$me-more" 20 & longer=$!
sleep 0.3
echo "systemsoundserverd: play requested by pid $own($me)" >> "$QS_WORK/channel"
wait "$own"; echo "own binary ended with $?"
kill "$other" 2>/dev/null && echo "other worktree alive"
kill "$longer" 2>/dev/null && echo "longer name alive"'
suite beep "me=beep
$beeping"
suite run "me=checks
$beeping"
suite dies 'echo DIE >> "$QS_WORK/channel"; sleep 0.5; echo "the suite ran"'
suite diesbad 'echo DIE >> "$QS_WORK/channel"; sleep 0.5; exit 7'
suite long 'sleep 20'
chmod +x "$work/bin/log" "$work/bin/logger" "$wt"/Checks/*.sh

# one run of the copied wrapper; sets out, rc
prepare() {
  rm -f "$work/channel" "$work/ran" "$work/reader.pid"; : > "$work/channel"
}
wrapper() {
  QS_WORK="$work" HOME="$work/home" TMPDIR="$work/tmp" QUIET_SUITE_LOG="$work/bin/log" \
    QUIET_SUITE_LOGGER="$work/bin/logger" QUIET_SUITE_TRIES=15 "$wt/scripts/quiet-suite.sh" "$@"
}
run() { # reader's mode, arguments
  local mode="$1"; shift
  prepare
  out="$(QS_READER="$mode" wrapper "$@" 2>&1)"; rc=$?
}
# nothing left behind: no temporary file, no reader
clean() {
  [ -z "$(ls -A "$work/tmp")" ] || return 1
  [ ! -f "$work/reader.pid" ] || ! kill -0 "$(cat "$work/reader.pid")" 2>/dev/null
}
has() { case "$out" in *"$1"*) return 0 ;; *) return 1 ;; esac; }
expect() { # title, status, then words the output must hold; a word after `!` must be absent
  local title="$1" want="$2" w wrong=""
  shift 2
  [ "$rc" = "$want" ] || wrong="status $rc, not $want"
  for w in "$@"; do
    case "$w" in
      '!'*) has "${w#!}" && wrong="$wrong; says '${w#!}'" ;;
      *) has "$w" || wrong="$wrong; lacks '$w'" ;;
    esac
  done
  clean || wrong="$wrong; left a temporary file or its reader"
  if [ -z "$wrong" ]; then pass "$title (status $rc)"; else fail "$title: $wrong"; printf '%s\n' "$out"; fi
}

run ok good
expect "quiet and passing" 0 "the suite ran" "QUIET: no plays from good" '!BEEPED' '!guard did not run'
run ok bad
expect "quiet and failing: the suite's status comes back" 7 "QUIET" "exit 7"
for s in beep:beep run:checks; do
  run ok "${s%:*}"
  expect "beeped and passing (${s%:*}): fails, and only its own binary is killed" 1 "BEEPED: 1 " "own binary ended with 137" \
    "other worktree alive" "longer name alive" "exit 0" '!QUIET'
done
run nostart good
expect "the reader never starts" 1 "guard did not run" "stand-in cannot run" '!QUIET'
[ -e "$work/ran" ] && fail "the suite was started without a reader" || pass "without a reader the suite is not started"
run deaf good
expect "the reader starts and never delivers" 1 "guard did not run" '!QUIET'
[ -e "$work/ran" ] && fail "the suite was started with a deaf reader" || pass "with a deaf reader the suite is not started"
run ok dies
expect "the reader dies midway, the suite passes" 1 "guard did not run" "the suite ran" '!QUIET'
run ok diesbad
expect "the reader dies midway, the suite fails: its status" 7 "guard did not run" '!QUIET'

# the heavy queue: used when it is there
mkdir -p "$work/home/.claude/bin"
cat > "$work/home/.claude/bin/heavy.sh" <<'EOF'
#!/usr/bin/env bash
echo "heavy: $*"
shift 3
exec "$@"
EOF
chmod +x "$work/home/.claude/bin/heavy.sh"
run ok bad
expect "with heavy.sh: run through it, the status comes back" 7 "heavy: --label quiet-bad -- Checks/bad.sh" "QUIET"
rm -rf "$work/home/.claude"

# Ctrl-C: an interrupt to the wrapper's whole process group, once the suite is running
prepare
set -m
QS_READER=ok wrapper long > "$work/interrupted.txt" 2>&1 &
job=$!
set +m
n=0
while [ ! -e "$work/ran" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
sleep 0.2
kill -INT -- "-$job"
wait "$job"; rc=$?
out="$(cat "$work/interrupted.txt")"
expect "Ctrl-C while the suite runs" 130 '!QUIET'

for bad in "" nosuch Good "../Checks/good" "good.sh"; do
  run ok "$bad"
  expect "refused: '$bad'" 2 "usage: scripts/quiet-suite.sh <suite>" " good"
  [ -e "$work/reader.pid" ] && fail "a reader was started for '$bad'"
done
run ok
expect "refused: no argument" 2 "usage:"
run ok good bad
expect "refused: two arguments" 2 "usage:"

rm -rf "$work"
[ "$fails" = 0 ] && echo "quiet-suite checks: passed" || echo "quiet-suite checks: $fails failed"
[ "$fails" = 0 ]
