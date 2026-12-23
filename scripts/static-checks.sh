#!/usr/bin/env bash
# The checks that only read the repository: no compiler, no app, nothing of macOS, a few seconds. They run the same on a Mac and
# on Linux (nuf.yaml's steps and a job of .github/workflows/checks.yml), so they say no before any Mac is asked to build.
#   scripts/static-checks.sh              all of them
#   scripts/static-checks.sh STEP...      some: shell ui baseline modules sources yaml secrets
# Needs bash, git, awk, sed, python3, and to read YAML either a python3 on the PATH that has yaml (python3-yaml, PyYAML) or ruby.
set -uo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo" || exit 1
. scripts/ui-module.sh
steps=("$@"); [ $# -gt 0 ] || steps=(shell ui baseline modules sources yaml secrets)
status=0
fail() { echo "FAIL $*"; status=1; }

# every script bash runs here parses (the vendored copies are their libraries' to check)
shell_step() {
  local f n=0 said
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    case "$(head -n 1 "$f")" in *bash*) ;; *) case "$f" in *.sh) ;; *) continue ;; esac ;; esac
    n=$((n + 1))
    said="$(bash -n "$f" 2>&1)" || fail "shell: $f doesn't parse: $said"
  done < <(git ls-files --cached --others --exclude-standard | grep -v '^Vendor/' | grep -E '\.sh$|^Checks/[^.]*$')
  [ "$n" -ge 20 ] || fail "shell: only $n scripts found to read"
  echo "shell: $n scripts read"
}
# new UI goes in the UI module, and the baseline equals the tree
ui_step() { scripts/ui-guard.sh || fail "ui: the guard refuses the tree"; }
# the baseline only shrinks: no line that the main branch's copy lacks
baseline_step() {
  local ref="" r added
  for r in origin/main main; do git rev-parse --verify -q "$r^{commit}" > /dev/null 2>&1 && { ref="$r"; break; }; done
  if [ -z "$ref" ]; then echo "baseline: note: no origin/main here to compare with (a shallow checkout); the Mac's Checks/uiguard.sh does"; return; fi
  added="$(git show "$ref:scripts/ui-legacy.txt" | awk 'NR == FNR { had[$0] = 1; next } !/^[[:space:]]*(#|$)/ && !($0 in had)' - scripts/ui-legacy.txt)"
  if [ -z "$added" ]; then echo "baseline: no line that $ref's copy lacks"; else fail "baseline: scripts/ui-legacy.txt has lines $ref lacks (it only shrinks): $added"; fi
}
# what the app's own modules may import and reach
modules_step() {
  if scripts/module-lint.sh "$repo/$ui_module_dir" ui; then echo "modules: $ui_module_name ok"; else fail "modules: $ui_module_name"; fi
  if scripts/module-lint.sh "$repo/Modules/cl_speech" speech; then echo "modules: cl_speech ok"; else fail "modules: cl_speech"; fi
}
# the waiting keys, the voice code, the sign-in's calls
sources_step() { scripts/source-lint.sh || fail "sources: the lines above"; }
# the YAML files are YAML, with whichever reader is here (each python3 on the PATH is asked: the first may be one without yaml).
# No reader is a fail, never a pass: Python's own library has none, and half a parser of our own would call bad files good
yaml_step() {
  local f p n=0 reader=()
  while IFS= read -r p; do
    "$p" -c 'import yaml' 2> /dev/null || continue
    reader=("$p" -c 'import sys, yaml; d = yaml.safe_load(open(sys.argv[1], encoding="utf-8")); sys.exit(not isinstance(d, dict))'); break
  done < <(type -ap python3)
  if [ "${#reader[@]}" = 0 ]; then
    if ruby -ryaml -e '' 2> /dev/null; then reader=(ruby -ryaml -e 'exit YAML.load_file(ARGV[0]).is_a?(Hash)')
    else fail "yaml: nothing here reads it: no python3 on the PATH ($PATH) has yaml (install python3-yaml), and there is no ruby"; return; fi
  fi
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    n=$((n + 1))
    "${reader[@]}" "$f" || fail "yaml: $f isn't a YAML file with keys at its top"
  done < <(git ls-files --cached --others --exclude-standard | grep -v '^Vendor/' | grep -E '\.ya?ml$')
  [ "$n" -gt 0 ] || fail "yaml: no file found"
  echo "yaml: $n files read with ${reader[0]}"
}
# nothing secret in a public repository
secrets_step() {
  python3 scripts/secret-scan.py --selftest || fail "secrets: the scan's own check"
  python3 scripts/secret-scan.py || fail "secrets: the lines above"
}

for s in "${steps[@]}"; do
  case "$s" in
    shell|ui|baseline|modules|sources|yaml|secrets) "${s}_step" ;;
    *) echo "no static check named $s" >&2; exit 64 ;;
  esac
done
[ "$status" = 0 ] && echo "static checks: ok (${steps[*]})"
exit "$status"
