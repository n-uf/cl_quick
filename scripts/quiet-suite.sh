#!/usr/bin/env bash
# Runs one check suite of this worktree while reading the system sound server's log. If a line there says that the
# suite's own check binary (build/checks/<name>, the one its Checks/<suite>.sh builds) asked for a sound, that process is
# killed at once, by its pid, and the run is reported as BEEPED. It guards sound only, and only of that binary: the
# suites have their own guards (Checks/quiet.swift, Checks/silence/), and this is a second, outside one. A suite that
# builds no binary there is refused.
#   scripts/quiet-suite.sh <suite>        e.g. scripts/quiet-suite.sh panel
# The status is the suite's own; it is not 0 when the suite's binary made a sound or when the guard did not run (the
# log's reader must be seen delivering before the suite starts and again after it ends). The suite's whole output is in
# build/checks/quiet-<suite>.log. Stopped (Ctrl-C, TERM, even KILL), it takes the suite, the reader, the watcher and its
# temporary files with it. Checks/quietsuite.sh checks this script, with stand-ins for the three variables below.
set -u
log_tool="${QUIET_SUITE_LOG:-/usr/bin/log}"              # run as `log stream …`
logger_tool="${QUIET_SUITE_LOGGER:-/usr/bin/logger}"     # writes the marker lines the reader has to deliver
tries="${QUIET_SUITE_TRIES:-50}"                         # how often a marker is sent, 0.2 s apart, before giving up

# the worktree's physical path: the suites start their binaries by it (Checks/home.sh), and a process is known by the
# command it was started with
wt="$(cd "$(dirname "$0")/.." && pwd -P)" || exit 1
# the name of the binary Checks/<suite>.sh builds: its one `swiftc … -o "$out/<name>"` line. Nothing: none to watch
binary_of() {
  local found
  found="$(sed -n 's/^swiftc .* -o "\$out\/\([a-z0-9_-]*\)".*/\1/p' "$1")"
  case "$found" in *$'\n'*) ;; *) printf '%s' "$found" ;; esac
}
usage() {
  local f names=""
  for f in "$wt"/Checks/*.sh; do
    [ -n "$(binary_of "$f")" ] || continue
    f="${f##*/}"; names="$names ${f%.sh}"
  done
  echo "usage: scripts/quiet-suite.sh <suite>   (one of:$names)" >&2
  exit 2
}
[ $# -eq 1 ] || usage
suite="$1"
case "$suite" in ''|*[!abcdefghijklmnopqrstuvwxyz0123456789_-]*) usage ;; esac
[ -f "$wt/Checks/$suite.sh" ] || usage
name="$(binary_of "$wt/Checks/$suite.sh")"
if [ -z "$name" ]; then
  echo "quiet-suite.sh can't watch $suite: Checks/$suite.sh builds no binary of its own in build/checks, so a sound of it would go unseen. Run it without this wrapper." >&2
  usage
fi

bin="$wt/build/checks/$name"
output="$wt/build/checks/quiet-$suite.log"
mkdir -p "$wt/build/checks" || exit 1

# ── the teardown ──
# No part of it counts on SIGINT: a script started with SIGINT ignored (what heavy.sh, or any `… &`, leaves its command) can't
# take it back, and neither can what it starts. The reader, the watcher and the suite each run in a process group of their own,
# and a group is ended by TERM, a deadline, then KILL. The wrapper does that whenever it ends by itself or by HUP, INT or TERM
# (129, 130, 143). When it can't (KILL), the keeper does: it reads a pipe that only the wrapper holds open, so the end of the
# pipe is the end of the wrapper, however that came.
tmp="" reader="" watcher="" run="" keeper=""
# the suite's deadline, in whole seconds: heavy.sh gives its own command 10 s to end, then kills it and gives its slot back, and is
# not to be killed before it has
run_deadline=14
# whether this pid is still a live child of this script (a reaped one's pid may be another process's by now)
ours() {
  local p
  for p in $(jobs -pr; jobs -ps); do [ "$p" = "$1" ] && return 0; done
  return 1
}
# up to ~3 s for a child to end by itself
grace() {
  local until=$((SECONDS + 3))
  while ours "$1" && [ "$SECONDS" -lt "$until" ]; do sleep 0.2; done
}
# ends process groups: asked first (TERM), killed when any of them is still there after the deadline (in whole seconds)
end_groups() {
  local deadline="$1" until g left; shift
  [ "$#" -gt 0 ] || return 0
  for g in "$@"; do kill -TERM -- "-$g" 2>/dev/null; done
  until=$((SECONDS + deadline))
  while [ "$SECONDS" -lt "$until" ]; do
    left=""
    for g in "$@"; do kill -0 -- "-$g" 2>/dev/null && left=1; done
    [ -n "$left" ] || return 0
    sleep 0.2
  done
  for g in "$@"; do kill -KILL -- "-$g" 2>/dev/null; done
}
# ends a child with its whole group, and reaps it
stop() { # pid, deadline (3 s)
  [ -n "$1" ] || return 0
  ours "$1" && end_groups "${2:-3}" "$1"
  wait "$1" 2>/dev/null
}
# the reader first; then the watcher, which ends by itself at the end of what the reader wrote, unless something else
# still holds that pipe open
stop_guard() {
  stop "$reader"; reader=""
  [ -n "$watcher" ] && grace "$watcher"
  stop "$watcher"; watcher=""
}
cleanup() {
  trap '' HUP INT TERM                 # once, and whole: a second Ctrl-C doesn't cut it short
  stop "$run" "$run_deadline"; run=""  # (heavy.sh gives its slot back when it is asked to end)
  stop_guard
  [ -n "$tmp" ] && rm -rf "$tmp"
  exec 9>&-                            # the keeper finds the folder gone, and ends
  stop "$keeper"; keeper=""
}
# a process's start time, one space between its words: with it, a pid that came to be another process's is told apart
born() {
  # shellcheck disable=SC2046
  set -- $(LC_ALL=C /bin/ps -o lstart= -p "$1" 2>/dev/null); printf '%s' "$*"
}
# the group `pid` leads is the keeper's to end, should the wrapper not get to it
keep() { printf '%s %s\n' "$1" "$(born "$1")" >> "$tmp/groups"; }
keep_watch() {
  local pid when groups=()
  trap '' HUP INT TERM                 # only the end of the pipe ends it
  read -r _ < "$tmp/life"
  [ -d "$tmp" ] || return 0            # the wrapper did its own teardown
  while read -r pid when; do
    [ -n "$when" ] && [ "$(born "$pid")" = "$when" ] && groups+=("$pid")
  done < "$tmp/groups"
  end_groups "$run_deadline" ${groups[@]+"${groups[@]}"}
  rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
tmp="$(mktemp -d "${TMPDIR:-/tmp}/quiet-suite.XXXXXX")" || exit 1
mkfifo "$tmp/fifo" "$tmp/life" || exit 1
: > "$tmp/groups"
marker="quiet-suite-$$-$RANDOM$RANDOM"

# kills the process only if its command is this worktree's suite binary, compared as text
kill_if_binary() {
  local command
  command="$(/bin/ps -ww -p "$1" -o command= 2>/dev/null)"
  case "$command" in "$bin"|"$bin "*) kill -KILL "$1" 2>/dev/null ;; esac
}
watch_log() {
  # as the sound server logs a request: `… Incoming Request : actionID 1393, inClientPID 62819(screencapture), …`
  local line request="inClientPID ([0-9]+)\\($name\\)"
  while IFS= read -r line; do
    case "$line" in
      *"$marker-before"*) : > "$tmp/before" ;;
      *"$marker-after"*) : > "$tmp/after" ;;
      *)
        if [[ $line =~ $request ]]; then
          printf '%s\n' "$line" >> "$tmp/beeped"
          kill_if_binary "${BASH_REMATCH[1]}"
        fi ;;
    esac
  done < "$tmp/fifo"
}
# sends the marker `before` or `after` until the watcher has seen it come back through the reader, which is alive
delivered() {
  local n=0
  while [ "$n" -lt "$tries" ]; do
    ours "$reader" || return 1
    "$logger_tool" "$marker-$1"
    sleep 0.2
    if [ -e "$tmp/$1" ]; then ours "$reader"; return; fi
    n=$((n + 1))
  done
  return 1
}
no_guard() {
  echo "guard did not run: $1"
  [ -s "$tmp/reader.err" ] && head -3 "$tmp/reader.err"
}

# `set -m`: each of these is started in a process group of its own; `9>&-`: none of them holds the keeper's pipe
exec 9<> "$tmp/life"
set -m
keep_watch < /dev/null > /dev/null 2>&1 9>&- &
keeper=$!
watch_log < /dev/null 9>&- &
watcher=$!
"$log_tool" stream --style compact \
  --predicate "process == \"systemsoundserverd\" OR (process == \"logger\" AND eventMessage CONTAINS \"$marker\")" \
  < /dev/null > "$tmp/fifo" 2> "$tmp/reader.err" 9>&- &
reader=$!
set +m
keep "$watcher"; keep "$reader"
if ! delivered before; then
  no_guard "the log reader is not listening, so $suite was not started"
  exit 1
fi

# the suite too: waited for with `wait`, which a signal interrupts at once (a command in the foreground would hold the trap back
# until it ended)
heavy="$HOME/.claude/bin/heavy.sh"
command=("Checks/$suite.sh")
[ -x "$heavy" ] && command=("$heavy" --label "quiet-$suite" --local-only-why="macOS app check" -- "${command[@]}")
set -m
(cd "$wt" && exec "${command[@]}") < /dev/null > "$output" 2>&1 9>&- &
run=$!
set +m
keep "$run"
wait "$run"
status=$?
run=""

# a sound may be logged a moment after the suite has ended: a short wait, then the second marker, which comes after every
# line logged before it, so those have all been read when it is seen
sleep 1
guarded=1
delivered after || guarded=0
stop_guard

tail -25 "$output"
failed=0
if [ -s "$tmp/beeped" ]; then
  echo "BEEPED: $(wc -l < "$tmp/beeped" | tr -d ' ') sound-server lines name $name; first:"
  head -3 "$tmp/beeped"
  failed=1
fi
if [ "$guarded" = 0 ]; then
  no_guard "the log reader was not delivering when $suite ended"
  failed=1
fi
[ "$failed" = 0 ] && echo "QUIET: no plays from $name"
echo "exit $status (whole output: build/checks/quiet-$suite.log)"
[ "$status" = 0 ] && status="$failed"
exit "$status"
