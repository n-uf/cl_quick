# Sourced by every Checks/*.sh that runs an app binary: the binary runs in a throwaway home, so no check can read what is
# the person's own (profiles, settings, Claude Code folders, preferences). Checks/home.swift is the other half: the binary
# refuses to run anywhere else. Only the suite's binary gets this; swiftc and the script itself keep the real home.
#
#   check_home BIN              empties and makes BIN's home, build/checks/home/<name of BIN>, and sets CHECK_HOME to it
#                               (for the suite's sample files and work folders)
#   check_run BIN [VAR=value…]  runs BIN there: HOME and CFFIXED_USER_HOME are that home; the environment is only what is
#                               listed below (and the caller's QC_* variables); TMPDIR and NSTemporaryDirectory() are the
#                               checks' own folder, not the installed app's; and a sandbox denies reading or writing the
#                               real home (the repository excepted), the installed app's temporary pictures, the
#                               machine's managed Claude Code settings and the preferences service (UserDefaults, which
#                               no home variable redirects)
#   check_allow_program PATH    lets the sandbox run a program kept under the real home (ask.sh, real.sh: `claude`)
#   check_run_named_account FOLDER BIN [VAR=value…]
#                               ask.sh and real.sh only, and only for a folder the person named on the command line: the
#                               real-account run, outside all of the above
#   home_lint CHECKS_DIR        every suite there that builds an app binary goes through this file (Checks/silence.sh runs
#                               it beside the silencer's lint; Checks/homeguard.sh proves it catches a suite that doesn't)
#
# QC_COMPILE_ONLY=1 builds a suite and does not run it (it ends with 75, never green).

check_tmp_name="clq-checks"          # Checks/home.swift names the same folder
check_allowed_programs=()

check_home() {
  local dir name
  dir="$(cd "$(dirname "$1")" && pwd -P)"; name="$(basename "$1")"
  case "$dir" in */build/checks) ;; *) echo "refusing: $name is not built into a build/checks folder" >&2; exit 2 ;; esac
  [ -n "$name" ] || { echo "refusing: no binary named" >&2; exit 2; }
  CHECK_HOME="$dir/home/$name"
  rm -rf "$CHECK_HOME"
  mkdir -p "$CHECK_HOME/Library/Application Support" "$CHECK_HOME/Library/Caches" "$CHECK_HOME/Library/Preferences"
}

check_allow_program() {
  [ -n "$1" ] && [ -e "$1" ] || return 0
  check_allowed_programs+=("$1" "$(readlink -f "$1")")
}

# check_prepare BIN: sets check_bin, check_env (VAR=value…) and check_sandbox (the command BIN runs under)
check_prepare() {
  local dir name home repo real tmp darwin_tmp v p n
  dir="$(cd "$(dirname "$1")" && pwd -P)"; name="$(basename "$1")"; home="$dir/home/$name"
  [ -d "$home" ] || { echo "refusing: check_home was not called for $name" >&2; return 2; }
  repo="${dir%/build/checks}"
  real="$(cd "$(eval "printf %s ~$(id -un)")" && pwd -P)"
  darwin_tmp="$(cd "$(getconf DARWIN_USER_TEMP_DIR)" && pwd -P)"
  tmp="$(DIRHELPER_USER_DIR_SUFFIX="$check_tmp_name" getconf DARWIN_USER_TEMP_DIR)"
  check_bin="$dir/$name"
  check_env=(PATH=/usr/bin:/bin:/usr/sbin:/sbin SHELL=/bin/zsh "USER=$(id -un)" "LOGNAME=$(id -un)" "LANG=${LANG:-en_US.UTF-8}"
             "HOME=$home" "CFFIXED_USER_HOME=$home" "DIRHELPER_USER_DIR_SUFFIX=$check_tmp_name" "TMPDIR=$tmp")
  for v in CI GITHUB_ACTIONS "${!QC_@}"; do
    case "$v" in QC_REAL_ACCOUNT|QC_COMPILE_ONLY) continue ;; esac
    [ -z "${!v+x}" ] || check_env+=("$v=${!v}")
  done

  # reading and writing: none of the real home but the repository; then the exceptions, later rules winning
  local profile='(version 1)
(allow default)
(deny file-read-data file-write*
  (subpath (param "REAL_HOME"))
  (subpath (param "APP_TEMP"))
  (subpath "/Library/Managed Preferences")
  (subpath "/Library/Application Support/ClaudeCode"))
(allow file-read-data file-write* (subpath (param "REPO")))
(deny mach-lookup (global-name "com.apple.cfprefsd.daemon") (global-name "com.apple.cfprefsd.agent"))
(allow process-exec (literal "/bin/ps") (with no-sandbox))'          # setuid: a sandbox refuses it otherwise
  local params=(-D "REAL_HOME=$real" -D "REPO=$repo" -D "APP_TEMP=$darwin_tmp/local.n-uf.cl-quick")
  n=0
  for p in ${check_allowed_programs[@]+"${check_allowed_programs[@]}"}; do
    n=$((n + 1))
    params+=(-D "PROGRAM$n=$p" -D "PROGRAM_DIR$n=$(dirname "$p")")
    profile="$profile
(allow file-read-data (literal (param \"PROGRAM$n\")) (subpath (param \"PROGRAM_DIR$n\")))"
  done
  # pictures a suite draws where the person asked for them
  for v in QC_PNG_DIR QC_OVERLAY_PNG_DIR QC_WAITING_PNG_DIR; do
    [ -n "${!v:-}" ] || continue
    mkdir -p "${!v}"
    params+=(-D "$v=$(cd "${!v}" && pwd -P)")
    profile="$profile
(allow file-read-data file-write* (subpath (param \"$v\")))"
  done
  check_sandbox=(/usr/bin/sandbox-exec "${params[@]}" -p "$profile")
}

check_run() {
  local bin="$1"; shift
  check_prepare "$bin" || return
  if [ -n "${QC_COMPILE_ONLY:-}" ]; then echo "$(basename "$bin"): compiled, NOT RUN (QC_COMPILE_ONLY)"; return 75; fi
  /usr/bin/env -i "${check_env[@]}" "$@" "${check_sandbox[@]}" "$check_bin"
}

check_run_named_account() {
  local folder="$1" bin="$2"; shift 2
  [ -n "$folder" ] || { echo "refusing: no account folder named" >&2; return 2; }
  if [ -n "${QC_COMPILE_ONLY:-}" ]; then echo "$(basename "$bin"): compiled, NOT RUN (QC_COMPILE_ONLY)"; return 75; fi
  echo "note: this run uses the account of the folder you named, with your real home (not a throwaway one)"
  env "$@" "QC_REAL_ACCOUNT=$folder" "$bin"
}

# A suite that builds an app binary (it compiles files of Sources/) must: source this file, compile Checks/home.swift (and
# homeapp.swift when it takes the whole app), make the home, run the binary only through check_run, and have the refusal as
# the first line of code of its main.swift.
# (no pipe here ends early, head or grep -q: under pipefail that would end the caller or read a match as none)
home_lint() {
  local checks="$1" f n main first out bin bad=0 count=0 whole want compile others
  _lint_fail() { echo "FAIL home lint: $1"; bad=1; }
  for f in "$checks"/*.sh; do
    n="$(basename "$f")"
    grep -q '^ *swiftc ' "$f" || continue
    grep -q 'Sources' "$f" || continue          # no app code in the binary: nothing of the app to keep from the real home
    count=$((count + 1))
    grep -q '^\. "\$here/home\.sh"' "$f" || _lint_fail "$n doesn't source Checks/home.sh"
    grep -q '"\$here/home\.swift"' "$f" || _lint_fail "$n doesn't compile Checks/home.swift"
    whole=0; grep -q '"\$repo"/Sources/\*\.swift' "$f" && whole=1
    want='CheckHome.require('
    if [ "$whole" = 1 ]; then
      want='CheckHome.require(app: CheckHomeApp.folders'
      grep -q '"\$here/homeapp\.swift"' "$f" || _lint_fail "$n takes the whole app and doesn't compile Checks/homeapp.swift"
    fi
    # the swiftc command whole (its continued lines joined): the main.swift it compiles
    compile="$(sed -e ':a' -e '/\\$/{' -e 'N' -e 's/\\\n//' -e 'ba' -e '}' "$f" | grep '^ *swiftc ' || true)"
    main="$(grep -o -E '"\$here/([A-Za-z0-9_]+/)?main\.swift"' <<<"$compile" | sed -n -e '1{' -e 's/^"\$here\///' -e 's/"$//' -e 'p' -e '}' || true)"
    if [ -z "$main" ] || [ ! -f "$checks/$main" ]; then
      _lint_fail "$n: no main.swift of its own found"
    else
      first="$(grep -m 1 -v -E '^[[:space:]]*($|//|import |@testable import )' "$checks/$main" || true)"
      case "$first" in "$want"*) ;; *) _lint_fail "$n: the first line of code of $main isn't ${want}…)" ;; esac
      case "$n" in ask.sh|real.sh) ;; *)
        grep -q 'namedAccount' "$checks/$main" && _lint_fail "$n: only ask.sh and real.sh may take a named account ($main)" ;;
      esac
    fi
    case "$n" in ask.sh|real.sh) ;; *)
      grep -q 'check_run_named_account' "$f" && _lint_fail "$n: check_run_named_account is for ask.sh and real.sh only" ;;
    esac
    # the guard's own check also starts its binary the wrong ways, to see it refuse
    [ "$n" = homeguard.sh ] && continue
    out="$(grep -o -E -- '-o "\$out/[A-Za-z0-9_-]+"' "$f" | sed -e 's/^-o "\$out\///' -e 's/"$//')"
    [ -n "$out" ] || _lint_fail "$n: the binary it builds isn't -o \"\$out/<name>\""
    for bin in $out; do
      grep -q -E "(^|[;&|] *)[[:space:]]*check_home \"\\\$out/$bin\"" "$f" || _lint_fail "$n doesn't call check_home \"\$out/$bin\""
      grep -q -E "check_run \"\\\$out/$bin\"" "$f" || _lint_fail "$n doesn't run $bin through check_run"
      # any other mention of the binary (a way to start it beside the helper)
      others="$(grep -v -E -e "^[[:space:]]*#" -e "-o \"\\\$out/$bin\"" -e "check_home \"\\\$out/$bin\"" -e "check_run \"\\\$out/$bin\"" \
                          -e "check_run_named_account \"[^\"]*\" \"\\\$out/$bin\"" "$f" || true)"
      if grep -q -E "(\\\$out|\\\$\{out\}|build/checks)/$bin([^A-Za-z0-9_.-]|\$)" <<<"$others"; then
        _lint_fail "$n names $bin outside check_home and check_run"
      fi
    done
  done
  [ "$count" -gt 0 ] || _lint_fail "no suite found that builds an app binary"
  [ "$bad" = 0 ] && echo "home lint: all $count suites that build an app binary run it in a throwaway home and refuse first"
  return "$bad"
}

# home_lint_selftest DIR: the lint passes a suite that does it right and fails each way of forgetting, on probe suites
# written under DIR (Checks/homeguard.sh; emptied first and removed after)
home_lint_selftest() {
  local dir="$1" bad=0
  local q='"' d='$'
  local out_bin="${q}${d}out/probe${q}" main_arg="${q}${d}here/probe/main.swift${q}" home_arg="${q}${d}here/home.swift${q}"
  local app_one="${q}${d}repo/Sources/Files.swift${q}" app_all="${q}${d}repo${q}/Sources/*.swift"
  local source_line=". ${q}${d}here/home.sh${q}"
  # _probe NAME EXPECT SOURCE_LINE APP_SOURCES HOME_LINE RUN_LINES MAIN_FIRST_LINE
  _probe() {
    rm -rf "$dir"; mkdir -p "$dir/probe"
    { printf '%s\n' "$3"; printf 'swiftc -o %s %s %s %s\n' "$out_bin" "$4" "$home_arg" "$main_arg"; printf '%s\n' "$5" "$6"; } > "$dir/probe.sh"
    printf '// a probe\nimport Foundation\n%s\n' "$7" > "$dir/probe/main.swift"
    local got=pass
    home_lint "$dir" > /dev/null 2>&1 || got=fail
    if [ "$got" = "$2" ]; then echo "PASS home lint: $1"; else echo "FAIL home lint: $1 (the lint said $got)"; bad=1; fi
  }
  local h="check_home $out_bin" r="check_run $out_bin" m="CheckHome.require()"
  _probe "a suite that does it right passes"              pass "$source_line" "$app_one" "$h" "$r" "$m"
  _probe "a suite without the helper fails"               fail ""             "$app_one" "$h" "$r" "$m"
  _probe "a suite that starts its binary itself fails"    fail "$source_line" "$app_one" "$h" "$out_bin" "$m"
  _probe "…also beside a run through the helper"          fail "$source_line" "$app_one" "$h" "$r
QC_X=1 $out_bin" "$m"
  _probe "a suite that makes no throwaway home fails"     fail "$source_line" "$app_one" ""   "$r" "$m"
  _probe "a main that doesn't refuse fails"               fail "$source_line" "$app_one" "$h" "$r" "print(1)"
  _probe "a main that refuses only later fails"           fail "$source_line" "$app_one" "$h" "$r" "print(1)
$m"
  _probe "the whole app without its folders fails"        fail "$source_line" "$app_all" "$h" "$r" "$m"
  _probe "a named account outside ask and real fails"     fail "$source_line" "$app_one" "$h" "$r" "CheckHome.require(namedAccount: true)"
  _probe "a named-account run outside ask and real fails" fail "$source_line" "$app_one" "$h" "$r
check_run_named_account x $out_bin" "$m"
  unset -f _probe
  rm -rf "$dir"
  return "$bad"
}
