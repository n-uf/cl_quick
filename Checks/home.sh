# Sourced by every Checks/*.sh that runs an app binary: the binary runs in a throwaway home, so no check can read what is
# the person's own (profiles, settings, Claude Code folders, preferences). Checks/home.swift is the other half: the binary
# refuses to run anywhere else. Only the suite's binary gets this; swiftc and the script itself keep the real home.
#
#   check_home BIN              empties and makes BIN's home, build/checks/home/<name of BIN>, and sets CHECK_HOME to it
#                               (for the suite's sample files and work folders)
#   check_run BIN [VAR=value…]  runs BIN there: HOME and CFFIXED_USER_HOME are that home; the environment is only what is
#                               listed below (and the caller's QC_* variables); TMPDIR and NSTemporaryDirectory() are the
#                               checks' own folder, not the installed app's; and a sandbox denies the real home, names and
#                               sizes included (the repository excepted), the installed app's temporary pictures, the
#                               machine's managed Claude Code settings, the preferences service (UserDefaults, which no
#                               home variable redirects), the Keychain's services and Apple events to other apps
#   check_allow_program PATH    lets the sandbox run a program kept under the real home (ask.sh, real.sh: `claude`): that
#                               program, not what lies beside it
#   check_run_named_account FOLDER BIN [VAR=value…]
#                               ask.sh and real.sh only, and only for a folder the person named on the command line: the
#                               real-account run, outside all of the above
#   home_lint CHECKS_DIR        every suite there that builds an app binary goes through this file (Checks/silence.sh runs
#                               it beside the silencer's lint; Checks/homeguard.sh proves it catches a suite that doesn't)
#
# QC_COMPILE_ONLY=1 builds a suite and does not run it (it ends with 75, never green).

check_tmp_name="clq-checks"          # Checks/home.swift names the same folder
# The person's home as the user database says it (no variable moves it). Checks/homeguard.sh puts a stand-in here for its
# probes, after sourcing this file; nothing in the environment can.
check_persons_home="$(cd "$(eval "printf %s ~$(id -un)")" && pwd -P)"
check_allowed_files=()
check_allowed_folders=()

# check_named BIN: sets check_dir and check_name; refuses a name that could reach outside build/checks/home/
check_named() {
  check_name="${1##*/}"
  case "$check_name" in
    ""|.|..|*[!A-Za-z0-9_.-]*)
      echo "refusing: '$check_name' is no name for a check binary (letters, digits, _ . - only)" >&2; return 2 ;;
  esac
  check_dir="$(cd "$(dirname "$1")" 2> /dev/null && pwd -P)" || { echo "refusing: $check_name has no folder" >&2; return 2; }
  case "$check_dir" in */build/checks) ;; *) echo "refusing: $check_name is not built into a build/checks folder" >&2; return 2 ;; esac
}

check_home() {
  check_named "$1" || exit 2
  CHECK_HOME="$check_dir/home/$check_name"
  rm -rf "$CHECK_HOME"
  mkdir -p "$CHECK_HOME/Library/Application Support" "$CHECK_HOME/Library/Caches" "$CHECK_HOME/Library/Preferences"
}

_check_short() { case "$1" in "$check_persons_home"|"$check_persons_home"/*) printf '~%s' "${1#"$check_persons_home"}" ;; *) printf '%s' "$1" ;; esac; }

# one file the sandbox must let be read (only what is under the person's home is denied in the first place)
_check_allow_file() {
  local at
  at="$(cd "$(dirname "$1")" 2> /dev/null && pwd -P)/$(basename "$1")" || return 0
  case "$at" in "$check_persons_home"/*) check_allowed_files+=("$at") ;; esac
}

# a file, and every link met on the way to it (a folder on the way may be one)
_check_allow_path() {
  local path="$1" part next hops=0
  while [ "$hops" -lt 20 ]; do
    part="$path"
    while [ "$part" != / ] && [ "$part" != . ]; do
      if [ -L "$part" ]; then _check_allow_file "$part"; fi
      part="$(dirname "$part")"
    done
    _check_allow_file "$path"
    [ -L "$path" ] || break
    next="$(readlink "$path")"
    case "$next" in /*) path="$next" ;; *) path="$(dirname "$path")/$next" ;; esac
    hops=$((hops + 1))
  done
}

# may all of FOLDER be read? Not the home or what holds it, no Claude Code folder, not where the apps keep theirs
_check_folder_ok() {
  local folder="$1" h="$check_persons_home"
  case "$h/" in "${folder%/}/"*) return 1 ;; esac
  case "$folder/" in
    "$h"/.claude*|"$h/Library/"|"$h/Library/Application Support/") return 1 ;;
    "$h/Library/Application Support/Claude"*|"$h/Library/Application Support/cl_"*) return 1 ;;
  esac
}

# check_allow_program PROGRAM: what PROGRAM needs to run and no more. A binary needs itself (and the links to it). A script
# needs its interpreter too and its package's folder; that folder is refused (2) when _check_folder_ok says so.
check_allow_program() {
  local program="$1" target first words folder i
  check_allowed_files=(); check_allowed_folders=()
  [ -n "$program" ] && [ -e "$program" ] || return 0
  case "$program" in /*) ;; *) program="$PWD/$program" ;; esac
  _check_allow_path "$program"
  target="$(readlink -f "$program")"
  [ "$(head -c 2 "$target")" = '#!' ] || return 0
  first="$(head -n 1 "$target")"
  read -r -a words <<< "${first#\#!}"
  if [ "${words[0]##*/}" = env ]; then
    for ((i = 1; i < ${#words[@]}; i++)); do
      case "${words[i]}" in -*|*=*) continue ;; esac
      # beside the program first, as the PATH a chat gives its `claude` has it
      if [ -e "$(dirname "$program")/${words[i]}" ]; then _check_allow_path "$(dirname "$program")/${words[i]}"; fi
      break
    done
  else
    _check_allow_path "${words[0]}"
  fi
  folder="$(cd "$(dirname "$target")" && pwd -P)"
  if ! _check_folder_ok "$folder"; then
    echo "refusing: $(_check_short "$program") is a script in $(_check_short "$folder"), and reading that folder would open the home or a Claude Code folder. Point QC_CLAUDE at a claude that is one program, or name the account with QC_CONFIG." >&2
    return 2
  fi
  case "$folder" in "$check_persons_home"/*) check_allowed_folders+=("$folder") ;; esac
}

# check_prepare BIN: sets check_bin, check_env (VAR=value…) and check_sandbox (the command BIN runs under)
check_prepare() {
  local home repo darwin_tmp tmp v p n
  check_named "$1" || return
  home="$check_dir/home/$check_name"
  [ -d "$home" ] || { echo "refusing: check_home was not called for $check_name" >&2; return 2; }
  repo="${check_dir%/build/checks}"
  darwin_tmp="$(cd "$(getconf DARWIN_USER_TEMP_DIR)" && pwd -P)"
  # The checks' temporary folder, made here: getconf is a restricted program, so DIRHELPER_USER_DIR_SUFFIX never reaches
  # it. A program of ours only rewrites an inherited TMPDIR once it asks for its temporary folder; the rest never do.
  tmp="$darwin_tmp/$check_tmp_name"
  [ -d "$tmp" ] || mkdir -m 700 "$tmp"
  [ ! -L "$tmp" ] && [ -O "$tmp" ] || { echo "refusing: the checks' temporary folder is not a folder of yours" >&2; return 2; }
  [ "$(stat -f %Lp "$tmp")" = 700 ] || chmod 700 "$tmp" || return 2
  check_bin="$check_dir/$check_name"
  check_env=(PATH=/usr/bin:/bin:/usr/sbin:/sbin SHELL=/bin/zsh "USER=$(id -un)" "LOGNAME=$(id -un)" "LANG=${LANG:-en_US.UTF-8}"
             "HOME=$home" "CFFIXED_USER_HOME=$home" "DIRHELPER_USER_DIR_SUFFIX=$check_tmp_name" "TMPDIR=$tmp/")
  for v in CI GITHUB_ACTIONS "${!QC_@}"; do
    case "$v" in QC_REAL_ACCOUNT|QC_COMPILE_ONLY) continue ;; esac
    [ -z "${!v+x}" ] || check_env+=("$v=${!v}")
  done

  # /bin/ps is setuid, which a sandbox refuses to run unless it is told to run it outside. It is needed: the kit's waiting
  # helper, which the panel suite runs, looks up its own parents with it (Vendor/cl_kit-<tag>/Auth/WaitingAsk.swift). Run
  # so, ps still lets a suite see the person's other processes and their command lines (with -E, their environments).
  local profile='(version 1)
(allow default)
(deny file-read* file-write*
  (subpath (param "REAL_HOME"))
  (subpath (param "APP_TEMP"))
  (subpath "/Library/Managed Preferences")
  (subpath "/Library/Application Support/ClaudeCode"))
(allow file-read* file-write* (subpath (param "REPO")))
(deny mach-lookup
  (global-name "com.apple.cfprefsd.daemon") (global-name "com.apple.cfprefsd.agent")
  (global-name "com.apple.SecurityServer") (global-name "com.apple.secd")
  (global-name "com.apple.securityd.xpc") (global-name "com.apple.security.agent"))
(deny appleevent-send)
(allow process-exec (literal "/bin/ps") (with no-sandbox))'
  local params=(-D "REAL_HOME=$check_persons_home" -D "REPO=$repo" -D "APP_TEMP=$darwin_tmp/local.n-uf.cl-quick")
  local reach=("$repo")          # everything let through: the folders on the way to each must be walkable
  # later rules win: the allowed program's files, and its package's folder
  n=0
  for p in ${check_allowed_files[@]+"${check_allowed_files[@]}"}; do
    n=$((n + 1)); params+=(-D "FILE$n=$p"); reach+=("$p")
    profile="$profile
(allow file-read* (literal (param \"FILE$n\")))"
  done
  n=0
  for p in ${check_allowed_folders[@]+"${check_allowed_folders[@]}"}; do
    n=$((n + 1)); params+=(-D "FOLDER$n=$p"); reach+=("$p")
    profile="$profile
(allow file-read* (subpath (param \"FOLDER$n\")))"
  done
  # pictures a suite draws where the person asked for them
  for v in QC_PNG_DIR QC_OVERLAY_PNG_DIR QC_WAITING_PNG_DIR; do
    [ -n "${!v:-}" ] || continue
    mkdir -p "${!v}"
    p="$(cd "${!v}" && pwd -P)"; params+=(-D "$v=$p"); reach+=("$p")
    profile="$profile
(allow file-read* file-write* (subpath (param \"$v\")))"
  done
  # the folders in the home that lead to those: each may be looked up (that it is there), none listed
  n=0
  for p in "${reach[@]}"; do
    while p="$(dirname "$p")"; [ "$p" != / ]; do
      case "$p/" in "$check_persons_home"/*) ;; *) continue ;; esac
      n=$((n + 1)); params+=(-D "UP$n=$p")
      profile="$profile
(allow file-read-metadata (literal (param \"UP$n\")))"
    done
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
