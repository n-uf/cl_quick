#!/usr/bin/env bash
# Runs one check suite of this worktree while reading the system sound server's log. If a line there says that the
# suite's own check binary (build/checks/<name>, the one its Checks/<suite>.sh builds) asked for a sound, that process is
# killed at once, by its pid, and the run is reported as BEEPED. It guards sound only, and only of that binary: the
# suites have their own guards (Checks/quiet.swift, Checks/silence/), and this is a second, outside one. A suite that
# builds no binary there is refused.
#   scripts/quiet-suite.sh <suite>        e.g. scripts/quiet-suite.sh panel
# The status is the suite's own; it is not 0 when the suite's binary made a sound or when the guard did not run (the
# log's reader must be seen delivering before the suite starts and again after it ends). The suite's whole output is in
# build/checks/quiet-<suite>.log. Checks/quietsuite.sh checks this script, with stand-ins for the three variables below.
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
case "$suite" in ''|*[!a-z0-9_-]*) usage ;; esac
[ -f "$wt/Checks/$suite.sh" ] || usage
name="$(binary_of "$wt/Checks/$suite.sh")"
if [ -z "$name" ]; then
  echo "quiet-suite.sh can't watch $suite: Checks/$suite.sh builds no binary of its own in build/checks, so a sound of it would go unseen. Run it without this wrapper." >&2
  usage
fi

bin="$wt/build/checks/$name"
output="$wt/build/checks/quiet-$suite.log"
mkdir -p "$wt/build/checks" || exit 1

tmp="" reader="" watcher=""
# whether this pid is still a live child of this script (a reaped one's pid may be another process's by now)
ours() {
  local p
  for p in $(jobs -pr; jobs -ps); do [ "$p" = "$1" ] && return 0; done
  return 1
}
# up to 2 s for a child to end by itself
grace() {
  local n=0
  while ours "$1" && [ "$n" -lt 20 ]; do sleep 0.1; n=$((n + 1)); done
}
# ends a child and reaps it: asked first, then killed
stop() {
  [ -n "$1" ] || return 0
  ours "$1" && kill "$1" 2>/dev/null
  grace "$1"
  ours "$1" && kill -KILL "$1" 2>/dev/null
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
  stop_guard
  [ -n "$tmp" ] && rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
tmp="$(mktemp -d "${TMPDIR:-/tmp}/quiet-suite.XXXXXX")" || exit 1
mkfifo "$tmp/fifo" || exit 1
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
