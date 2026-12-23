#!/usr/bin/env bash
# The sound wrapper's checks (scripts/quiet-suite.sh), with stand-ins only: a copy of the script in a made-up worktree
# under build/ (with a space in its path), stand-in suites there, a stand-in for `log stream` and for `logger` (they talk
# through a file), and sleeping processes under the suite binary's name. Covered: which suites it takes; quiet and passing
# or failing; beeped (only its own binary is killed), also a line logged just after the suite; a binary started the way
# the suites start theirs (the real Checks/home.sh: a throwaway home, sandbox-exec), also with the worktree reached
# through a link; a reader that never starts, never delivers, dies or goes deaf midway, or won't end; the heavy queue;
# stopped while the suite runs: Ctrl-C, HUP, TERM (also with SIGINT ignored, as heavy.sh leaves it) and KILL, with a reader and
# a suite that won't end when asked. Every run is started with SIGINT set as the check wants it, so all of this passes under
# heavy.sh too. After every run: no temporary file, no reader, no watcher and no suite left.
# No compile, no app, no sound, no system log; nothing written outside build/ but the checks' own temporary folder.
#   Checks/quietsuite.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
work="$repo/build/checks/quietsuite-work"
wt="$work/a worktree"
rm -rf "$work"; mkdir -p "$wt/scripts" "$wt/Checks" "$work/bin" "$work/home" "$work/tmp" "$work/bystander"
cp "$repo/scripts/quiet-suite.sh" "$wt/scripts/"
fails=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; fails=$((fails + 1)); }
# Anything this script itself writes to its error output is a fault of its own (a mistyped command once left a stand-in
# empty, and its check proved nothing): kept aside, then shown and counted at the end. What the wrapper says is captured
# with each run and is not this.
errs="$repo/build/checks/quietsuite.errors"
exec 3>&2 2> "$errs"
trap 'cat "$errs" >&3' EXIT          # an early end still shows them

# the stand-ins: `logger` appends its line to the channel, `log stream` prints what appears there
cat > "$work/bin/log" <<'EOF'
#!/usr/bin/env bash
[ "$QS_READER" = nostart ] && { echo "log: stand-in cannot run" >&2; exit 1; }
[ "$QS_READER" = stubborn ] && trap '' TERM
echo "$$" > "$QS_WORK/reader.pid"
# something that keeps the reader's pipe open after the reader has gone
[ "$QS_READER" = holder ] && { sleep 30 & echo $! > "$QS_WORK/holder.pid"; }
echo "Filtering the log data using: $*"
exec 3< "$QS_WORK/channel"
deaf=""
[ "$QS_READER" = deaf ] && deaf=1
while :; do
  if IFS= read -r line <&3; then
    [ "$line" = DIE ] && exit 1
    [ "$line" = DEAF ] && deaf=1
    [ -n "$deaf" ] || echo "stand-in $line"
  else
    sleep 0.05
  fi
done
EOF
cat > "$work/bin/logger" <<'EOF'
#!/usr/bin/env bash
echo "logger: $*" >> "$QS_WORK/channel"
EOF

# the stand-in suites. Each has a compile line for the wrapper to read the binary's name from (never run), and leaves
# `ran` behind, to tell whether it was started
suite() { # name, binary's name, body
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nif false; then\nswiftc -swift-version 5 -o "$out/%s" x.swift\nfi\ntouch "$QS_WORK/ran"\n%s\n' "$2" "$3" > "$wt/Checks/$1.sh"
}
# a sound server's line for one request, in the form it logs
say='say() { echo "SSServerImp.cpp:740 -> Incoming Request : actionID 1, inClientPID $1($2), inBehavior 0" >> "$QS_WORK/channel"; }'
suite good good 'echo "the suite ran"'
suite bad bad 'echo "the suite failed"; exit 7'
# its own stand-in binary, one of another worktree and one with a longer name; then the server's line about its own
beeping="$say"'
bin() { exec -a "$1" /bin/sleep "$2"; }
bin "$PWD/build/checks/$me" 20 & own=$!
bin "$QS_WORK/elsewhere/build/checks/$me" 20 & other=$!
bin "$PWD/build/checks/$me-more" 20 & longer=$!
sleep 0.3
say "$own" "$me"
wait "$own"; echo "own binary ended with $?"
kill "$other" 2>/dev/null && echo "other worktree alive"
kill "$longer" 2>/dev/null && echo "longer name alive"'
suite beep beep "me=beep
$beeping"
suite run checks "me=checks
$beeping"
# a line about a process that is not this worktree's binary: counted (it can't be told once it is gone), never killed
suite foreign foreign "$say"'
(exec -a "$QS_WORK/elsewhere/build/checks/foreign" /bin/sleep 20) & other=$!
sleep 0.3
say "$other" foreign
sleep 0.5
kill "$other" 2>/dev/null && echo "other worktree alive"'
# lines that are no request of this binary
suite other other "$say"'
say 1 other-more
echo "connection (other) closed" >> "$QS_WORK/channel"'
suite late late "$say"'
( sleep 0.5; say 999999 late ) > /dev/null 2>&1 &'
suite dies dies 'echo DIE >> "$QS_WORK/channel"; sleep 0.5; echo "the suite ran"'
suite diesbad diesbad 'echo DIE >> "$QS_WORK/channel"; sleep 0.5; exit 7'
suite deafens deafens 'echo DEAF >> "$QS_WORK/channel"; sleep 0.3; echo "the suite ran"'
# one that is stopped while it runs, with a child of its own; and one that won't end when it is asked to
suite long long 'echo $$ > "$QS_WORK/suite.pid"; sleep 20 & echo $! > "$QS_WORK/suite-child.pid"; touch "$QS_WORK/running"; wait'
suite stuck stuck 'trap "" TERM; echo $$ > "$QS_WORK/suite.pid"; touch "$QS_WORK/running"; n=0; while [ $n -lt 200 ]; do sleep 0.1; n=$((n + 1)); done'
# the real helper (Checks/home.sh) starting a binary as the suites do, through env and sandbox-exec: a copy of `cat` that
# waits on an input nothing writes to. The server's line names it, so the wrapper has to know that process by its command
cp "$repo/Checks/home.sh" "$work/home.sh"; mkdir -p "$wt/build/checks"
cp /bin/cat "$wt/build/checks/boxed"; codesign -f -s - "$wt/build/checks/boxed" 2> /dev/null
suite boxed boxed "$say"'
. "$QS_WORK/home.sh"
check_home "$PWD/build/checks/boxed"
check_run "$PWD/build/checks/boxed" < <(exec sleep 10 2> /dev/null) > /dev/null 2>&1 &
job=$!
own="$(cd build/checks && pwd -P)/boxed"
pid=0; for n in $(seq 100); do pid="$(pgrep -f "^$own\$")" && break; sleep 0.1; done
say "$pid" boxed
wait "$job"; echo "boxed binary ended with $?"'
printf '#!/usr/bin/env bash\ntouch "$QS_WORK/ran"\n' > "$wt/Checks/nobinary.sh"
chmod +x "$work/bin/log" "$work/bin/logger" "$wt"/Checks/*.sh

# another reader of the same kind, not the wrapper's: it has to live through every run
: > "$work/bystander/channel"
QS_WORK="$work/bystander" QS_READER=ok "$work/bin/log" stream > /dev/null 2>&1 &
bystander=$!

prepare() {
  rm -f "$work/channel" "$work/ran" "$work/running" "$work"/*.pid; : > "$work/channel"
}
# the copied wrapper in place of this (background) shell, so its pid is the job's, with SIGINT at its default or, with
# int=IGNORE, ignored. A shell can't undo an ignored signal it was started with (heavy.sh starts this script so); perl can
wrapper() {
  exec env QS_WORK="$work" HOME="$work/home" TMPDIR="$work/tmp" QUIET_SUITE_LOG="$work/bin/log" \
    QUIET_SUITE_LOGGER="$work/bin/logger" QUIET_SUITE_TRIES=15 \
    /usr/bin/perl -e '$SIG{INT} = shift; exec { $ARGV[0] } @ARGV or die "no wrapper: $!"' "${int:-DEFAULT}" "${from:-$wt}/scripts/quiet-suite.sh" "$@"
}
# one run of the copied wrapper in a process group of its own; sets out, rc, took. A run over 40 s is killed (rc 137),
# so a wrapper that hangs fails here and doesn't hang this check
start() { # reader's mode, arguments
  local mode="$1"; shift
  prepare
  began=$SECONDS
  set -m
  QS_READER="$mode" wrapper "$@" > "$work/out.txt" 2>&1 &
  job=$!
  set +m
}
finish() {
  local n=0
  while [ -n "$(jobs -pr | grep -x "$job")" ] && [ "$n" -lt 400 ]; do sleep 0.1; n=$((n + 1)); done
  [ "$n" -lt 400 ] || kill -KILL -- "-$job" 2>/dev/null
  wait "$job" 2>/dev/null; rc=$?
  took=$((SECONDS - began))
  out="$(cat "$work/out.txt")"
  [ ! -f "$work/holder.pid" ] || kill "$(cat "$work/holder.pid")" 2>/dev/null
}
run() { start "$@"; finish; }
# nothing left behind: no temporary file, no watcher or keeper (each a copy of the wrapper's own process), no reader and nothing it
# started, no suite and nothing it started
clean() {
  local f
  [ -z "$(ls -A "$work/tmp")" ] || return 1
  ! ps -axww -o command= | grep -F "$work/" | grep -F "/scripts/quiet-suite.sh" | grep -v grep > /dev/null || return 1
  for f in "$work"/*.pid; do
    [ -f "$f" ] || continue
    ! kill -0 "$(cat "$f")" 2>/dev/null || return 1
  done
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
  clean || wrong="$wrong; left a temporary file, its reader or its watcher"
  if [ -z "$wrong" ]; then pass "$title (status $rc, ${took}s)"; else fail "$title: $wrong"; printf '%s\n' "$out"; fi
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
run ok boxed
expect "a binary started through Checks/home.sh is known and killed" 1 "BEEPED: 1 " "boxed binary ended with 137" "exit 0" '!QUIET'
ln -s "$wt" "$work/linked worktree"
from="$work/linked worktree"
run ok boxed
expect "…also with the worktree reached through a link" 1 "BEEPED: 1 " "boxed binary ended with 137" "exit 0" '!QUIET'
from=""
run ok foreign
expect "a request from another worktree's binary: counted, not killed" 1 "BEEPED: 1 " "other worktree alive" '!QUIET'
run ok other
expect "lines that are no request of the suite's binary are not counted" 0 "QUIET" '!BEEPED'
run ok late
expect "a request logged just after the suite ends is seen" 1 "BEEPED: 1 " "exit 0" '!QUIET'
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
run ok deafens
expect "the reader goes deaf midway" 1 "guard did not run" "the suite ran" '!QUIET'
[ "$took" -lt 20 ] && pass "…and the run ends within 20 s" || fail "a deaf reader: the run took ${took}s"
run stubborn deafens
expect "a deaf reader that ignores TERM is killed" 1 "guard did not run" '!QUIET'
[ "$took" -lt 25 ] && pass "…within 25 s" || fail "a stubborn reader: the run took ${took}s"
run holder deafens
expect "a pipe held open after the reader has gone: the watcher is stopped" 1 "guard did not run" '!QUIET'
[ "$took" -lt 25 ] && pass "…within 25 s" || fail "a held pipe: the run took ${took}s"

# the heavy queue: used when it is there
mkdir -p "$work/home/.claude/bin"
cat > "$work/home/.claude/bin/heavy.sh" <<'EOF'
#!/usr/bin/env bash
echo "heavy: $*"
while [ "$1" != -- ]; do shift; done
shift
exec "$@"
EOF
chmod +x "$work/home/.claude/bin/heavy.sh"
run ok bad
expect "with heavy.sh: run through it, the status comes back" 7 "heavy: --label quiet-bad --local-only-why=macOS app check -- Checks/bad.sh" "QUIET"
rm -rf "$work/home/.claude"

# stopped while the suite is running (it would go on for 20 s): the status says how, the suite and what it started are gone
stopped() { # reader's mode, suite, signal, its target (the wrapper alone, or - before it for its process group)
  local n=0
  start "$1" "$2"
  while [ ! -e "$work/running" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
  sleep 0.2
  began=$SECONDS
  kill "-$3" -- "$4$job"
  finish
}
within() { [ "$took" -lt "$1" ] && pass "…within $1 s" || fail "$2: it took ${took}s"; }
# Ctrl-C: an interrupt to the wrapper's whole process group, as a terminal sends it
stopped ok long INT -
expect "Ctrl-C while the suite runs" 130 '!QUIET'
within 10 "Ctrl-C"
stopped ok long TERM ""
expect "TERM to the wrapper alone while the suite runs" 143 '!QUIET'
within 10 "TERM"
stopped ok long HUP ""
expect "HUP to the wrapper alone while the suite runs" 129 '!QUIET'
# with SIGINT ignored from the start (a command of heavy.sh's): Ctrl-C can't end it, TERM does all the same
int=IGNORE
stopped ok long TERM -
expect "TERM with SIGINT ignored, as under heavy.sh" 143 '!QUIET'
within 10 "TERM with SIGINT ignored"
int=""
stopped stubborn long TERM ""
expect "TERM with a reader that ignores TERM" 143 '!QUIET'
stopped holder long TERM ""
expect "TERM with something else holding the reader's pipe" 143 '!QUIET'
stopped ok stuck TERM ""
expect "TERM with a suite that ignores TERM: killed after the deadline" 143 '!QUIET'
within 20 "a stuck suite"
# KILL: the wrapper can do nothing any more; the end of the pipe it held open tells its keeper, which does the teardown
for mode in ok stubborn; do
  stopped "$mode" long KILL "" 2> /dev/null          # (bash's own word about a killed job is no error of this script)
  n=0; while ! clean && [ "$n" -lt 200 ]; do sleep 0.1; n=$((n + 1)); done
  expect "KILL to the wrapper alone (reader: $mode): the keeper ends the rest and removes the temporary files" 137 '!QUIET'
done
# through the heavy queue, with a suite that won't end when asked: heavy.sh waits 10 s for it, kills it and only then gives its slot
# back. The stand-in takes 11.5 s over that (the real one looks at its processes too), and must get to its end both ways
mkdir -p "$work/home/.claude/bin"
cat > "$work/home/.claude/bin/heavy.sh" <<'EOF'
#!/usr/bin/env bash
while [ "$1" != -- ]; do shift; done
shift
"$@" & child=$!
trap 'trap "" TERM; sleep 11.5; kill -9 "$child"; touch "$QS_WORK/slot-back"; exit 143' TERM
wait "$child"
EOF
chmod +x "$work/home/.claude/bin/heavy.sh"
for how in TERM:143 KILL:137; do
  rm -f "$work/slot-back"
  stopped ok stuck "${how%:*}" "" 2> /dev/null
  n=0; while ! clean && [ "$n" -lt 200 ]; do sleep 0.1; n=$((n + 1)); done
  expect "${how%:*} with heavy.sh waiting for a stuck suite" "${how#*:}" '!QUIET'
  [ -e "$work/slot-back" ] && pass "…and heavy.sh got to give its slot back" || fail "${how%:*}: heavy.sh was killed before it gave its slot back"
done
rm -rf "$work/home/.claude"

# which suites it takes
for bad in "" nosuch Good "../Checks/good" "good.sh"; do
  run ok "$bad"
  expect "refused: '$bad'" 2 "usage: scripts/quiet-suite.sh <suite>" " good" '!nobinary'
  [ -e "$work/reader.pid" ] && fail "a reader was started for '$bad'"
done
run ok nobinary
expect "refused: a suite with no binary of its own" 2 "can't watch nobinary" "usage:"
[ -e "$work/ran" ] && fail "a suite with no binary was started" || pass "a suite with no binary is not started"
run ok
expect "refused: no argument" 2 "usage:"
run ok good bad
expect "refused: two arguments" 2 "usage:"
# this repo's own suites: the usage line lists exactly those that compile a binary (a new one with a compile line the
# wrapper can't read fails here)
want=""
for f in "$repo"/Checks/*.sh; do
  grep -q '^ *swiftc ' "$f" || continue
  f="${f##*/}"; want="$want ${f%.sh}"
done
got="$("$repo/scripts/quiet-suite.sh" 2>&1)"
[ "$got" = "usage: scripts/quiet-suite.sh <suite>   (one of:$want)" ] \
  && pass "this repo's suites that build a binary are the ones listed:$want" || fail "listed: $got; suites that compile:$want"

kill -0 "$bystander" 2>/dev/null && pass "another log stand-in lived through every run" || fail "the bystander log stand-in is gone"
kill "$bystander" 2>/dev/null; wait "$bystander" 2>/dev/null

rm -rf "$work"
exec 2>&3; trap - EXIT
if [ -s "$errs" ]; then fail "the script's own errors: $(head -5 "$errs")"; else pass "the script itself reported no error"; fi
rm -f "$errs"
[ "$fails" = 0 ] && echo "quiet-suite checks: passed" || echo "quiet-suite checks: $fails failed"
[ "$fails" = 0 ]
