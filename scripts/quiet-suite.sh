#!/usr/bin/env bash
# Runs one check suite of this worktree while reading the system sound server's log. If a line there names the suite's
# own check binary (build/checks/<suite>; Checks/run.sh's is build/checks/checks), that binary is killed at once, by pid,
# and the run is reported as BEEPED. It guards sound only, and only of that binary: the suites have their own guards
# (Checks/quiet.swift, Checks/silence/), and this is a second, outside one.
#   scripts/quiet-suite.sh <suite>        e.g. scripts/quiet-suite.sh panel
# The status is the suite's own; it is not 0 when the suite's binary made a sound or when the guard did not run (the
# log's reader must be seen delivering before the suite starts and again after it ends). The suite's whole output is in
# build/checks/quiet-<suite>.log. Checks/quietsuite.sh checks this script, with stand-ins for the three variables below.
set -u
log_tool="${QUIET_SUITE_LOG:-/usr/bin/log}"              # run as `log stream …`
logger_tool="${QUIET_SUITE_LOGGER:-/usr/bin/logger}"     # writes the marker lines the reader has to deliver
tries="${QUIET_SUITE_TRIES:-50}"                         # how often a marker is sent, 0.2 s apart, before giving up

wt="$(cd "$(dirname "$0")/.." && pwd)" || exit 1
usage() {
  local f names=""
  for f in "$wt"/Checks/*.sh; do f="${f##*/}"; names="$names ${f%.sh}"; done
  echo "usage: scripts/quiet-suite.sh <suite>   (one of:$names)" >&2
  exit 2
}
[ $# -eq 1 ] || usage
suite="$1"
case "$suite" in ''|*[!a-z0-9_-]*) usage ;; esac
[ -f "$wt/Checks/$suite.sh" ] || usage

name="$suite"; [ "$suite" = run ] && name=checks         # the binary's name, as the sound server logs it
bin="$wt/build/checks/$name"
output="$wt/build/checks/quiet-$suite.log"
mkdir -p "$wt/build/checks" || exit 1

tmp="" reader="" watcher=""
cleanup() {
  [ -n "$reader" ] && kill "$reader" 2>/dev/null
  [ -n "$watcher" ] && kill "$watcher" 2>/dev/null
  [ -n "$tmp" ] && rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
tmp="$(mktemp -d "${TMPDIR:-/tmp}/quiet-suite.XXXXXX")" || exit 1
mkfifo "$tmp/fifo" || exit 1
marker="quiet-suite-$$-$RANDOM$RANDOM"

# only a process whose command is this worktree's suite binary, compared as text
kill_binary() {
  local pid command
  /bin/ps -axww -o pid=,command= | while read -r pid command; do
    case "$command" in "$bin"|"$bin "*) kill -KILL "$pid" 2>/dev/null ;; esac
  done
}
watch_log() {
  local line
  while IFS= read -r line; do
    case "$line" in
      *"$marker-before"*) : > "$tmp/before" ;;
      *"$marker-after"*) : > "$tmp/after" ;;
      *"($name)"*) printf '%s\n' "$line" >> "$tmp/beeped"; kill_binary ;;
    esac
  done < "$tmp/fifo"
}
# sends the marker `before` or `after` until the watcher has seen it come back through the reader, which is alive
delivered() {
  local n=0
  while [ "$n" -lt "$tries" ]; do
    kill -0 "$reader" 2>/dev/null || return 1
    "$logger_tool" "$marker-$1"
    sleep 0.2
    if [ -e "$tmp/$1" ]; then kill -0 "$reader" 2>/dev/null; return; fi
    n=$((n + 1))
  done
  return 1
}
no_guard() {
  echo "guard did not run: $1"
  [ -s "$tmp/reader.err" ] && head -3 "$tmp/reader.err"
}

watch_log &
watcher=$!
"$log_tool" stream --style compact \
  --predicate "process == \"systemsoundserverd\" OR (process == \"logger\" AND eventMessage CONTAINS \"$marker\")" \
  > "$tmp/fifo" 2> "$tmp/reader.err" &
reader=$!
if ! delivered before; then
  no_guard "the log reader is not listening, so $suite was not started"
  exit 1
fi

heavy="$HOME/.claude/bin/heavy.sh"
if [ -x "$heavy" ]; then
  (cd "$wt" && "$heavy" --label "quiet-$suite" -- "Checks/$suite.sh") > "$output" 2>&1
else
  (cd "$wt" && "Checks/$suite.sh") > "$output" 2>&1
fi
status=$?

# the second marker comes after every line the suite caused, so those have all been read when it is seen
guarded=1
delivered after || guarded=0
kill "$reader" 2>/dev/null
[ "$guarded" = 1 ] && kill "$watcher" 2>/dev/null        # else it ends by itself, at the end of what the reader wrote
wait "$watcher" 2>/dev/null
watcher=""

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
