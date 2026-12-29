# Sourced by build.sh and Checks/*.sh (needs $repo): the shared modules cl_quick compiles from source, each by its library's own
# recipe, from the tagged releases vendored in Vendor/ (scripts/vendor.sh copies a tag; Vendor/CL_KIT, Vendor/CL_UI and
# Vendor/AGENT_USAGE are the pins).
#
# From n-uf/cl_kit (its scripts/modules.sh):
#
#   ProfileCore, SafeFS, Runs, ClaudeAuth (with ClaudeSignIn), ClaudeHooks, SafeNet, AppLifecycle
#                        the seven layers (kit_build): one stamp, `kit`
#   AddressPrivacy       on its own (Apple's UI frameworks, no other module of ours): an address hidden on screen
#   MenuRows             on top of AddressPrivacy: the menu bar menu's account rows
#   AgentUsageExchange   on top of the layers: the usage readings this user's programs share, over agent-usage's minimal library
#                        (Sources/SharedUsage.swift is its one user)
#
# Its AgentUsageDirect, which reads with a token, is never built here: build_modules refuses a folder that holds one, and
# scripts/check-binary.sh a program that does. cl_quick reads nothing from Claude Code's Keychain items (its only Keychain entry is its
# own API key: Sources/APIKeyStore.swift, one file, linted in Checks/signin.sh), and the kit has no Keychain file at all.
#
# From n-uf/cl_ui (its scripts/modules.sh: ui_build, ui_link, ui_sources), the look shared with cl_audit: CLUITokens, the values
# without SwiftUI, and CLUI, the views over them, which its recipe builds under the name the apps import, cl_ui.
#
# agent-usage's library comes built and is pinned by its sha256: scripts/agent-usage.sh. build_modules sees that it is there, and that
# the header the kit's module is compiled against is the library's own; modules_link links it.
#
# For a try before a tag exists, each can come from elsewhere: CL_KIT_LOCAL=<a cl_kit worktree>, CL_UI_LOCAL=<a cl_ui worktree>,
# AGENT_USAGE_LOCAL=<an agent-usage dist folder>. One loud line says so (cl_kit: LOCAL <path> <git describe --dirty>), the stamp counts
# the path and the commit, and nothing that gets committed changes. build.sh then refuses to install, scripts/release.sh to
# release, and `vendor.sh --check` leaves that vendored copy out meanwhile.
#
#   build_modules OUT [swiftc flags...]               builds all of these, cl_speech (Modules/cl_speech/), then the UI module
#                                                     (Modules/quick_ui/), into OUT, each only when its content stamp changed (below)
#   build_address_privacy OUT [swiftc flags...]       builds AddressPrivacy alone into OUT (its own suite)
#   modules_link OUT                                  prints the flags that link them
#   module_sources FOLDER [left-out names...]         a kit module's sources, one path per line; kit_folders lists the folders built
#   modules_kit, modules_tag, kit_ident               the folder the kit is built from, its tag (or "local"), and what the stamp
#                                                     counts ("vendored <tag>", or "local <path> <commit> <describe>")
#   ui_root, ui_tag, ui_ident                         the same for cl_ui

# _local_source NAME PATH MUST_HAVE...: a worktree to build instead of the vendored copy; gives local_root, local_describe, local_ident
_local_source() {
  local name="$1" path="$2" need; shift 2
  local_root="$(cd "$path" 2>/dev/null && pwd)" || { echo "$name: LOCAL $path is not a folder" >&2; return 1; }
  for need in "$@"; do
    [ -e "$local_root/$need" ] || { echo "$name: LOCAL $local_root is not a $name worktree (no $need)" >&2; return 1; }
  done
  local_describe="$(git -C "$local_root" describe --tags --always --dirty 2>/dev/null || echo no-git)"
  local_ident="local $local_root $(git -C "$local_root" rev-parse HEAD 2>/dev/null || echo no-git) $local_describe"
}

# cl_kit: its recipe from the vendored copy, or from CL_KIT_LOCAL's worktree (which is then what is built)
if [ -n "${CL_KIT_LOCAL:-}" ]; then
  _local_source cl_kit "$CL_KIT_LOCAL" scripts/modules.sh Exchange || return 1
  modules_kit="$local_root"; modules_tag=local; kit_describe="$local_describe"; kit_ident="$local_ident"
  # said once, though a script sources this file in more than one shell (the checks do)
  if [ -z "${CL_KIT_LOCAL_SAID:-}" ]; then echo "cl_kit: LOCAL $modules_kit $kit_describe" >&2; export CL_KIT_LOCAL_SAID=1; fi
else
  [ -f "$repo/Vendor/CL_KIT" ] || { echo "no Vendor/CL_KIT: run scripts/vendor.sh kit <tag>" >&2; return 1; }
  read -r modules_tag _ < "$repo/Vendor/CL_KIT"
  modules_kit="$repo/Vendor/cl_kit-$modules_tag"
  [ -f "$modules_kit/scripts/modules.sh" ] || { echo "no $modules_kit: run scripts/vendor.sh kit $modules_tag" >&2; return 1; }
  kit_ident="vendored $modules_tag"
fi
kit_root="$modules_kit"
. "$modules_kit/scripts/modules.sh"
# the kit's folders that are built here (never Direct)
kit_layers=(Core SafeFS Run Auth Hooks Net Lifecycle)
kit_folders=("${kit_layers[@]}" Privacy MenuRows Exchange)

# cl_ui: the same, from the vendored copy or from CL_UI_LOCAL's worktree
if [ -n "${CL_UI_LOCAL:-}" ]; then
  _local_source cl_ui "$CL_UI_LOCAL" scripts/modules.sh Sources || return 1
  ui_root="$local_root"; ui_tag=local; ui_describe="$local_describe"; ui_ident="$local_ident"
  if [ -z "${CL_UI_LOCAL_SAID:-}" ]; then echo "cl_ui: LOCAL $ui_root $ui_describe" >&2; export CL_UI_LOCAL_SAID=1; fi
else
  [ -f "$repo/Vendor/CL_UI" ] || { echo "no Vendor/CL_UI: run scripts/vendor.sh ui <tag>" >&2; return 1; }
  read -r ui_tag _ < "$repo/Vendor/CL_UI"
  ui_root="$repo/Vendor/cl_ui-$ui_tag"
  [ -f "$ui_root/scripts/modules.sh" ] || { echo "no $ui_root: run scripts/vendor.sh ui $ui_tag" >&2; return 1; }
  ui_ident="vendored $ui_tag"
fi
. "$ui_root/scripts/modules.sh"

. "$repo/scripts/agent-usage.sh"

module_sources() { kit_sources "$@"; }

# build_address_privacy OUT [swiftc flags...]: AddressPrivacy as a static library (macOS 13, imports nothing of ours), from the kit's Privacy/
build_address_privacy() { kit_build_privacy "$@"; }

# and the app's UI module, cl_quick's own (Modules/quick_ui/, not vendored; its name is one variable, scripts/ui-module.sh):
# the app's UI as a module of this repo, the start of the shared library. build_module is the generic recipe for a module
# of ours, in the shape of the kit's own. The UI module is built last, after the kit's modules it may import, and linked
# with them, so every script that builds the modules (build.sh and each Checks/*.sh that compiles Sources/) builds and links
# it with no line of its own.
#
# Content stamps: a module is compiled only when its stamp, $OUT/<name>.stamp, no longer matches. The stamp is a hash of the
# module's sorted sources (names and contents), the swiftc flags, `swiftc --version`, the SDK version and the stamps of the
# modules it imports; it is written after a good build and deleted before a compile. The kit's build functions are
# wrapped the same way from here (its seven layers are one stamp, as its recipe builds them together); Vendor/ is
# never edited. modules_clean=1 (build.sh --clean) ignores the stamps.
#
#   build_module NAME SOURCE_DIR OUT [swiftc flags...]   lints (scripts/module-lint.sh), then compiles <SOURCE_DIR>/*.swift into
#                                                        OUT/lib<NAME>.a and OUT/<NAME>.swiftmodule, unless the stamp holds;
#                                                        MODULE_DEPS="kit AddressPrivacy" names the stamps it imports;
#                                                        MODULE_LINT=speech picks scripts/module-lint.sh's second rule set (default ui)
#   ui_module_link OUT                                   prints the flags that link the UI module (with its frameworks);
#                                                        cl_ui's own ui_link is the library's, and keeps its name
#   speech_module_link OUT                               prints the flags that link cl_speech (with its frameworks)
#
# and the speech module, cl_quick's own too (Modules/cl_speech/, not vendored): the voice engines, listen (speech to
# text) and speak (text to speech), with no UI and no app state (its import rule is scripts/module-lint.sh speech). It imports
# only Apple's frameworks, so it depends on no other stamp; the UI module and the app import it.
#
# ship_flags: how the program that ships compiles the app and its UI module (build.sh, scripts/build-render.sh, Checks/markdown.sh):
# optimised for size and each as a whole, which keeps it well under its ceiling (scripts/check-binary.sh); Checks/markdown.sh's
# times are the same as with -O. The other modules compile with -Osize file by file (no -wmo): a library in one piece is linked
# in whole, whereas file-by-file lets -dead_strip drop unused object files.
ship_flags=(-Osize -wmo)
speech_module_name="cl_speech"
speech_module_dir="Modules/$speech_module_name"
. "$repo/scripts/ui-module.sh"

# _module_hash NAME OUT "DEPS" BUILD_FUNCTION [flags...] < source paths, one per line. The recipe is part of it: the build
# function's own text, the target, and this file and the kit's (the kit's functions come from there).
_module_hash() {
  local name="$1" out="$2" deps="$3" fn="$4" f d; shift 4
  {
    echo "$name"
    LC_ALL=C sort | while IFS= read -r f; do [ -n "$f" ] || continue; echo "${f#"$repo"/}"; shasum -a 256 < "$f"; done
    printf 'flag %s\n' "$@"
    declare -f "$fn"
    echo "target $kit_target"
    shasum -a 256 < "$repo/scripts/modules.sh"
    echo "kit $kit_ident"
    shasum -a 256 < "$modules_kit/scripts/modules.sh"
    # cl_ui's own recipe and where it comes from count for cl_ui and for the module that imports it, not for the kit's
    case "$name" in cl_ui|"$ui_module_name") echo "ui $ui_ident"; shasum -a 256 < "$ui_root/scripts/modules.sh" ;; esac
    swiftc --version 2>&1
    xcrun --sdk macosx --show-sdk-version 2>&1
    for d in $deps; do echo "dep $d $(cat "$out/$d.stamp" 2>/dev/null || echo none)"; done
  } | shasum -a 256 | cut -d' ' -f1
}

# _stamped NAME OUT "DEPS" "ARTIFACTS" "SOURCES (one path per line)" BUILD_FUNCTION [flags...]: runs BUILD_FUNCTION OUT [flags...]
# unless NAME's stamp matches and its artifacts are all in OUT
_stamped() {
  local name="$1" out="$2" deps="$3" arts="$4" srcs="$5" fn="$6" a ok=1 want have; shift 6
  mkdir -p "$out"
  want="$(printf '%s\n' "$srcs" | _module_hash "$name" "$out" "$deps" "$fn" "$@")"
  have="$(cat "$out/$name.stamp" 2>/dev/null || true)"
  for a in $arts; do [ -e "$out/$a" ] || ok=0; done
  if [ "${modules_clean:-0}" != 1 ] && [ "$ok" = 1 ] && [ "$want" = "$have" ]; then echo "  $name: unchanged"; return 0; fi
  rm -f "$out/$name.stamp"
  "$fn" "$out" "$@" || return 1
  printf '%s\n' "$want" > "$out/$name.stamp"
}

# what a module leaves in OUT, for each name: its library and its module file
_built() { local n; for n in "$@"; do printf '%s ' "lib$n.a" "$n.swiftmodule"; done; }

_bm_name="" _bm_dir=""
_bm_swiftc() {
  local out="$1"; shift
  local srcs=() f
  for f in "$repo/$_bm_dir"/*.swift; do [ -e "$f" ] && srcs+=("$f"); done
  rm -f "$out/lib$_bm_name.a"
  swiftc -swift-version 6 -parse-as-library -target "$kit_target" "$@" -module-name "$_bm_name" -I "$out" \
    -emit-module -emit-module-path "$out/$_bm_name.swiftmodule" -emit-library -static -o "$out/lib$_bm_name.a" "${srcs[@]}"
}

# SOURCE_DIR is relative to the repo (Modules/quick_ui)
build_module() {
  local name="$1" dir="$2" out="$3"; shift 3
  "$repo/scripts/module-lint.sh" "$repo/$dir" "${MODULE_LINT:-ui}" || { echo "the $name module breaks its import rules (scripts/module-lint.sh): fix the lines above" >&2; return 1; }
  _bm_name="$name"; _bm_dir="$dir"
  _stamped "$name" "$out" "${MODULE_DEPS:-}" "lib$name.a $name.swiftmodule" "$(ls "$repo/$dir"/*.swift 2>/dev/null)" _bm_swiftc "$@"
}

# the kit's exchange is compiled against a copy of the library's header: only the very header of the library linked here will do
_usage_header() {
  cmp -s "$modules_kit/CAgentUsageV2/agent_usage.h" "$usage_dir/agent_usage.h" \
    || { echo "agent-usage: the header cl_kit ($kit_ident) is compiled against isn't the one of the library linked here ($usage_describe): take the two releases together" >&2; return 1; }
}

build_modules() {
  local out="$1" d mod_flags=() ui_flags=(); shift
  usage_ready || return 1
  _usage_header || return 1
  [ ! -e "$out/libAgentUsageDirect.a" ] || { echo "$out holds AgentUsageDirect, which reads with a token: never in cl_quick" >&2; return 1; }
  # an optimised build (-O) compiles the shared modules with -Osize file by file (no -wmo, preserving -dead_strip) and the UI
  # module as the app itself is compiled (ship_flags: -Osize -wmo); the suites' -Onone builds pass through unchanged
  for d; do
    if [ "$d" = -O ]; then
      mod_flags+=(-Osize)
      ui_flags+=("${ship_flags[@]}")
    else
      mod_flags+=("$d")
      ui_flags+=("$d")
    fi
  done
  _stamped kit "$out" "" "$(_built ProfileCore SafeFS Runs ClaudeAuth ClaudeHooks SafeNet AppLifecycle)" \
    "$(for d in "${kit_layers[@]}"; do kit_sources "$d"; done)" kit_build ${mod_flags[@]+"${mod_flags[@]}"} || return 1
  _stamped AddressPrivacy "$out" "" "$(_built AddressPrivacy)" "$(kit_sources Privacy)" kit_build_privacy ${mod_flags[@]+"${mod_flags[@]}"} || return 1
  _stamped MenuRows "$out" "AddressPrivacy" "$(_built MenuRows)" "$(kit_sources MenuRows)" kit_build_menurows ${mod_flags[@]+"${mod_flags[@]}"} || return 1
  _stamped AgentUsageExchange "$out" "kit" "$(_built AgentUsageExchange) CAgentUsageV2/module.modulemap" \
    "$(kit_sources Exchange; ls "$modules_kit"/CAgentUsageV2/*)" kit_build_exchange ${mod_flags[@]+"${mod_flags[@]}"} || return 1
  # cl_ui, the look (CLUITokens and CLUI): its own recipe, ui_build, which lints first. It imports
  # SwiftUI and AppKit only, so it depends on no other stamp; the UI module and the app import it
  _stamped cl_ui "$out" "" "$(_built CLUITokens cl_ui)" "$(ui_sources)" ui_build ${mod_flags[@]+"${mod_flags[@]}"} || return 1
  # cl_speech, the voice engines: Apple's frameworks only (its own import lint), so no other stamp; before the UI module, which
  # imports its plain value types
  MODULE_LINT=speech MODULE_DEPS="" build_module "$speech_module_name" "$speech_module_dir" "$out" ${mod_flags[@]+"${mod_flags[@]}"} || return 1
  # the UI module uses ui_flags (ship_flags: -Osize -wmo when called with -O; unchanged for -Onone)
  MODULE_DEPS="kit AddressPrivacy MenuRows cl_ui $speech_module_name" \
    build_module "$ui_module_name" "$ui_module_dir" "$out" ${ui_flags[@]+"${ui_flags[@]}"}
}

ui_module_link() { printf '%s\n' -I "$1" -L "$1" "-l$ui_module_name" -framework AppKit -framework SwiftUI; }
speech_module_link() { printf '%s\n' -I "$1" -L "$1" "-l$speech_module_name" -framework AVFoundation -framework Speech -framework NaturalLanguage; }

# The UI module's flags come first (a static library comes before the ones it needs: it may import any of the kit's, cl_ui and
# cl_speech, and nothing imports it but the app), then cl_speech's (the app imports it too), then cl_ui's, then MenuRows' and
# AddressPrivacy's, then the exchange's with agent-usage's library, which come BEFORE the layers' (it needs four of them)
modules_link() {
  ui_module_link "$1"; speech_module_link "$1"; ui_link "$1"; kit_menurows_link "$1"; kit_privacy_link "$1"
  kit_exchange_link "$1" "$usage_library"; printf '%s\n' "${usage_link[@]}"; kit_link "$1"
}
