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
#                               home variable redirects), the Keychain's services, and every way to reach another program:
#                               Apple events, opening an app, signalling a process not its own, login items, the app
#                               registry and launchctl. Not closed: the pasteboard, distributed notifications, the network
#   check_allow_program PATH    lets the sandbox run a program kept under the real home (ask.sh, real.sh: `claude`): that
#                               program, not what lies beside it
#   check_run_named_account FOLDER BIN [VAR=value…]
#                               ask.sh and real.sh only, and only for a folder the person named on the command line: the
#                               real-account run, outside all of the above
#   home_lint CHECKS_DIR        every suite there that compiles Swift goes through this file (Checks/silence.sh runs it
#                               beside the silencer's lint; Checks/homeguard.sh proves it catches a suite that doesn't)
#
# QC_COMPILE_ONLY=1 builds a suite and does not run it (it ends with 75, never green).

check_tmp_name="clq-checks"          # Checks/home.swift names the same folder
# The person's home as the user database says it (no variable moves it). Checks/homeguard.sh puts a stand-in here for its
# probes, after sourcing this file; nothing in the environment can.
check_persons_home="$(cd "$(eval "printf %s ~$(id -un)")" && pwd -P)"
# The other places the sandbox closes: the installed app's temporary pictures, the machine's managed settings. Not from the
# environment either; homeguard stands its own folders in, to ask about ones that may not be there.
check_app_temp="$(cd "$(getconf DARWIN_USER_TEMP_DIR)" && pwd -P)/local.n-uf.cl-quick"
check_managed_preferences="/Library/Managed Preferences"
check_managed_claude="/Library/Application Support/ClaudeCode"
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
  local dir at
  dir="$(cd "$(dirname "$1")" 2> /dev/null && pwd -P)" || return 0       # on its own: basename's status would hide this one
  at="$dir/$(basename "$1")"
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

# one denial of the sandbox (in check_prepare's `profile`), under a name of its own: Checks/homeguard.sh leaves each out in
# turn, after sourcing this file, and must see itself turn red
check_left_out=""
_check_deny() {
  check_denials+=("$1")
  [ "$1" = "$check_left_out" ] || profile="$profile
$2"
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
(allow default)'
  check_denials=()
  # what is the person's, by file and by service
  _check_deny home                '(deny file-read* file-write* (subpath (param "REAL_HOME")))'
  _check_deny app-temp            '(deny file-read* file-write* (subpath (param "APP_TEMP")))'
  _check_deny managed-preferences '(deny file-read* file-write* (subpath (param "MANAGED_PREFERENCES")))'
  _check_deny managed-claude-code '(deny file-read* file-write* (subpath (param "MANAGED_CLAUDE")))'
  _check_deny preferences-daemon  '(deny mach-lookup (global-name "com.apple.cfprefsd.daemon"))'
  _check_deny preferences-agent   '(deny mach-lookup (global-name "com.apple.cfprefsd.agent"))'
  _check_deny keychain-server     '(deny mach-lookup (global-name "com.apple.SecurityServer"))'
  _check_deny keychain-secd       '(deny mach-lookup (global-name "com.apple.secd"))'
  _check_deny keychain-securityd  '(deny mach-lookup (global-name "com.apple.securityd.xpc"))'
  _check_deny keychain-prompt     '(deny mach-lookup (global-name "com.apple.security.agent"))'
  # other programs: the app's own code must not reach them through a system service either
  _check_deny apple-events        '(deny appleevent-send)'
  _check_deny open-apps           '(deny lsopen)'                  # NSWorkspace open, /usr/bin/open
  _check_deny signals             '(deny signal)'                  # NSRunningApplication.forceTerminate, kill
  _check_deny login-items         '(deny mach-lookup (global-name "com.apple.xpc.smd"))'          # SMAppService
  # LSRegisterURL, lsregister. (Never com.apple.lsd.mapdb: AppKit hangs without it.)
  _check_deny app-registry        '(deny mach-lookup (global-name "com.apple.lsd.modifydb"))'
  _check_deny launchctl           '(deny process-exec (literal "/bin/launchctl"))'
  # later rules win: the repository, the suite's own children, and ps (below)
  profile="$profile
(allow file-read* file-write* (subpath (param \"REPO\")))
(allow signal (target same-sandbox))
(allow process-exec (literal \"/bin/ps\") (with no-sandbox))"
  local params=(-D "REAL_HOME=$check_persons_home" -D "REPO=$repo" -D "APP_TEMP=$check_app_temp"
                -D "MANAGED_PREFERENCES=$check_managed_preferences" -D "MANAGED_CLAUDE=$check_managed_claude")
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

# the files of Checks/ that home_lint lets off, each with why; every other one that compiles Swift is held to it
check_lint_exempt() {
  case "$1" in
    home.sh) echo "this file: it is sourced, and only writes probe suites" ;;
    silence.sh) echo "the silencer's own check: no code of the app, the kit or a module is in its binary" ;;
    quietsuite.sh) echo "the sound wrapper's own check: it writes stand-in suites and builds nothing" ;;
    *) return 1 ;;
  esac
}

# A suite that compiles Swift must: source this file; compile Checks/home.swift with it (and homeapp.swift when it takes the
# whole app); make the home; run the binary only through check_run; and have the refusal as the first line of code of each
# main.swift it compiles. Commented lines count for nothing.
# (no pipe here ends early, head or grep -q: under pipefail that would end the caller or read a match as none)
home_lint() {
  local checks="$1" f n why code compile line mains main path first text bin others whole want bad=0 count=0
  _lint_fail() { echo "FAIL home lint: $1"; bad=1; }
  for f in "$checks"/*.sh; do
    n="$(basename "$f")"
    # the script without its comments, its continued lines joined
    code="$(sed -e 's/^[[:space:]]*#.*$//' -e 's/[[:space:]]#[[:space:]].*$//' "$f" \
            | sed -e ':a' -e '/\\$/{' -e 'N' -e 's/\\\n//' -e 'ba' -e '}')"
    compile="$(grep -E '(^|[^A-Za-z0-9_])swiftc([^A-Za-z0-9_]|$)' <<<"$code" || true)"
    [ -n "$compile" ] || continue
    if why="$(check_lint_exempt "$n")"; then echo "home lint: $n is let off: $why"; continue; fi
    count=$((count + 1))
    grep -q -E '^[[:space:]]*(\.|source) "\$here/home\.sh"' <<<"$code" || _lint_fail "$n doesn't source Checks/home.sh"
    whole=0; grep -q -E 'Sources"?/"?\*\.swift' <<<"$code" && whole=1
    want='CheckHome.require('
    [ "$whole" = 0 ] || want='CheckHome.require(app: CheckHomeApp.folders'
    case "$n" in ask.sh|real.sh) ;; *)
      grep -q 'check_run_named_account' <<<"$code" && _lint_fail "$n: check_run_named_account is for ask.sh and real.sh only" ;;
    esac
    while IFS= read -r line; do          # each compile command
      grep -q -E '\$\{?here\}?/home\.swift' <<<"$line" || _lint_fail "$n doesn't compile Checks/home.swift"
      if [ "$whole" = 1 ]; then
        grep -q -E '\$\{?here\}?/homeapp\.swift' <<<"$line" || _lint_fail "$n takes the whole app and doesn't compile Checks/homeapp.swift"
      fi
      mains="$(grep -o -E '[^[:space:]]*main\.swift"?' <<<"$line" || true)"
      [ -n "$mains" ] || _lint_fail "$n: a compile command with no main.swift of its own"
      while IFS= read -r main; do          # every main.swift it compiles
        [ -n "$main" ] || continue
        path="${main//\"/}"
        case "$path" in
          '$here/'*|'${here}/'*) path="$checks/${path#*/}" ;;
          '$repo/Checks/'*|'${repo}/Checks/'*) path="$checks/${path#*/Checks/}" ;;
          *) path="" ;;
        esac
        [ -n "$path" ] && [ -f "$path" ] || { _lint_fail "$n: $main is no main.swift under Checks/"; continue; }
        first="$(grep -m 1 -v -E '^[[:space:]]*($|//|import |@testable import )' "$path" || true)"
        case "$first" in "$want"*) ;; *) _lint_fail "$n: the first line of code of ${path#"$checks"/} isn't ${want}…)" ;; esac
        case "$n" in ask.sh|real.sh) ;; *)
          text="$(grep -v -E '^[[:space:]]*//' "$path" || true)"
          grep -q 'namedAccount' <<<"$text" && _lint_fail "$n: only ask.sh and real.sh may take a named account" ;;
        esac
      done <<<"$mains"
      # the guard's own check also starts its binary the wrong ways, to see it refuse
      [ "$n" = homeguard.sh ] && continue
      bin="$(grep -o -E -- '-o "\$out/[A-Za-z0-9_.-]+"' <<<"$line" | sed -e 's/^-o "\$out\///' -e 's/"$//' || true)"
      [ -n "$bin" ] || { _lint_fail "$n: a binary it builds isn't -o \"\$out/<name>\""; continue; }
      grep -q -E "check_home \"\\\$out/$bin\"" <<<"$code" || _lint_fail "$n doesn't call check_home \"\$out/$bin\""
      grep -q -E "check_run \"\\\$out/$bin\"" <<<"$code" || _lint_fail "$n doesn't run $bin through check_run"
      # any other mention of the binary (a way to start it beside the helper), once the allowed ones are taken out
      others="$(sed -E -e "s#-o \"\\\$out/$bin\"##g" -e "s#check_home \"\\\$out/$bin\"##g" -e "s#check_run \"\\\$out/$bin\"##g" \
                       -e "s#check_run_named_account \"[^\"]*\" \"\\\$out/$bin\"##g" <<<"$code")"
      if grep -q -E "(\\\$out\"?|\\\$\{out\}\"?|build/checks)/$bin([^A-Za-z0-9_.-]|\$)" <<<"$others"; then
        _lint_fail "$n names $bin outside check_home and check_run"
      fi
    done <<<"$compile"
  done
  [ "$count" -gt 0 ] || _lint_fail "no suite found that compiles Swift"
  [ "$bad" = 0 ] && echo "home lint: all $count suites that compile Swift run it in a throwaway home and refuse first"
  return "$bad"
}

# home_lint_selftest DIR: the lint passes a suite that does it right and fails each way of forgetting, on probe suites
# written under DIR (Checks/homeguard.sh; emptied first and removed after). DIR must be inside a build/checks folder. Each
# probe stands beside a good suite, and the lint runs as a script of its own with `set -euo pipefail`, so ending without a
# word doesn't count as catching it.
home_lint_selftest() {
  local dir="$1" bad=0 self="${BASH_SOURCE[0]}" parent name
  name="${dir##*/}"
  parent="$(cd "$(dirname "$dir")" 2> /dev/null && pwd -P)" || parent=""
  case "$name" in ""|.|..|*[!A-Za-z0-9_.-]*) parent="" ;; esac
  case "$parent" in
    */build/checks|*/build/checks/*) ;;
    *) echo "refusing: the lint's selftest writes and deletes only inside a build/checks folder" >&2; return 2 ;;
  esac
  dir="$parent/$name"
  # the probe suites' lines (the compiler's name through $cc: Checks/silence.sh reads this file too)
  local cc=swiftc
  local source_line='. "$here/home.sh"'
  local build="$cc"' -o "$out/probe" "$repo/Sources/Files.swift" "$here/home.swift" "$here/probe/main.swift"'
  local build_second="$cc"' -o "$out/probe" "$repo/Sources/Files.swift" "$here/home.swift" "$here/second/main.swift"'
  local build_elsewhere="$cc"' -o "$repo/build/x" "$repo/Sources/Files.swift" "$here/home.swift" "$here/probe/main.swift"'
  local run='check_home "$out/probe"
check_run "$out/probe"'
  local good="$source_line
$build
$run"
  local m='CheckHome.require()'
  local whole='CheckHome.require(app: CheckHomeApp.folders)'
  # _probe NAME pass|fail SCRIPT [MAIN [SECOND_MAIN [FILE]]]
  _probe() {
    rm -rf "$dir"; mkdir -p "$dir/good" "$dir/probe" "$dir/second"
    local file="${6:-probe.sh}" said rc=0 ok=0
    printf '%s\n' "${good//probe/good}" > "$dir/good.sh"
    printf 'import Foundation\n%s\n' "$m" > "$dir/good/main.swift"
    printf '%s\n' "$3" > "$dir/$file"
    printf '// a probe\nimport Foundation\n%s\n' "${4:-$m}" > "$dir/probe/main.swift"
    printf 'import Foundation\n%s\n' "${5:-$m}" > "$dir/second/main.swift"
    said="$(/bin/bash -c 'set -euo pipefail; . "$1"; home_lint "$2"' lint "$self" "$dir" 2>&1)" || rc=$?
    if [ "$2" = pass ]; then [ "$rc" = 0 ] && ok=1
    else [ "$rc" != 0 ] && grep -q "FAIL home lint: $file" <<<"$said" && ok=1; fi
    if [ "$ok" = 1 ]; then echo "PASS home lint: $1"; else echo "FAIL home lint: $1 (ended $rc: ${said:-no word})"; bad=1; fi
  }
  _probe "a suite that does it right passes"                pass "$good"
  _probe "a suite without the helper fails"                 fail "$build
$run"
  _probe "a suite that starts its binary itself fails"      fail "$source_line
$build
check_home \"\$out/probe\"
\"\$out/probe\""
  _probe "…also beside a run through the helper"            fail "$good
QC_X=1 \"\$out/probe\""
  _probe "…also on the same line as that run"               fail "$source_line
$build
check_home \"\$out/probe\"
check_run \"\$out/probe\"; \"\$out/probe\""
  _probe "a suite that makes no throwaway home fails"       fail "$source_line
$build
check_run \"\$out/probe\""
  _probe "a run through the helper only in a comment fails" fail "$source_line
$build
check_home \"\$out/probe\"
# check_run \"\$out/probe\""
  _probe "a helper sourced only in a comment fails"         fail "# $source_line
$build
$run"
  _probe "a comment that names the binary passes"           pass "$good
# \"\$out/probe\" is never started by hand"
  _probe "a main that doesn't refuse fails"                 fail "$good" "print(1)"
  _probe "a main that refuses only later fails"             fail "$good" "print(1)
$m"
  _probe "a second binary's main that doesn't refuse fails" fail "$good
$build_second" "" "print(1)"
  _probe "a second main that refuses passes"                pass "$good
$build_second"
  _probe "a suite of a module only, without the helper"     fail "$cc"' -o "$out/probe" "$repo/Modules/quick_ui/Parts.swift" "$here/probe/main.swift"
"$out/probe"'
  _probe "a suite of the vendored kit only, bare"           fail "locked xcrun $cc"' -o "$out/probe" "$kit/Core/Limits.swift" "$here/probe/main.swift"
"$out/probe"'
  _probe "a binary built elsewhere is reported"             fail "$source_line
$build_elsewhere"
  local form
  for form in '"$repo"/Sources/*.swift' '"$repo/Sources/"*.swift' '"${repo}/Sources"/*.swift'; do
    _probe "the whole app as $form without its folders"     fail "${good/\"\$repo\/Sources\/Files.swift\"/$form}" "$whole"
  done
  _probe "a named account outside ask and real fails"       fail "$good" "CheckHome.require(namedAccount: true)"
  _probe "a named-account run outside ask and real fails"   fail "$good
check_run_named_account x \"\$out/probe\""
  _probe "a file that is let off is left alone"             pass "$build
\"\$out/probe\"" "print(1)" "" silence.sh
  unset -f _probe
  rm -rf "$dir"
  return "$bad"
}
