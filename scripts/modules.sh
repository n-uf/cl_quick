# Sourced by build.sh and Checks/*.sh (needs $repo): the shared modules cl_quick compiles from source, ProfileCore <- Runs
# <- ClaudeAuth (with ClaudeSignIn), from the tagged release of n-uf/cl_kit vendored in Vendor/cl_kit-<tag>/ (Vendor/CL_KIT
# names it; scripts/vendor.sh copies a tag). The build recipe is cl_kit's own (its scripts/modules.sh); this file only
# points it at the vendored copy. cl_quick reads nothing from Claude Code's Keychain items (its only Keychain entry is its own
# API key: Sources/APIKeyStore.swift, one file, linted in Checks/signin.sh), and since cl_kit 26.11.10 the kit has no Keychain
# file at all (the Keychain reader and the desktop app's session readers went to cl_audit): there is no build mode to pick.
#
# and AddressPrivacy, a fourth, standalone one (cl_kit's Privacy/, vendored: Apple's UI frameworks, no other module of ours;
# cl_audit uses it too): the blurred stand-in of an address, its views and the plain text API. Built by the copy's own
# kit_build_privacy; the names below stay as cl_quick's scripts know them.
#
# and MenuRows, a fifth, on top of AddressPrivacy (cl_kit's MenuRows/, vendored): the menu bar menu's account
# rows. Built by the copy's own kit_build_menurows, after the two it imports, into the same OUT.
#
# and cl_ui, the look shared with cl_audit (n-uf/cl_ui: SwiftUI and AppKit only), vendored the same way: the tag Vendor/CL_UI
# names, copied into Vendor/cl_ui-<tag>/ by scripts/vendor.sh ui <tag>, built by cl_ui's own recipe (its scripts/modules.sh:
# ui_build, ui_link, ui_sources), stamped from here. While CL_UI_LOCAL=<a cl_ui worktree> is set, that checkout is built instead
# of the tag, for a try before a tag exists: one loud line says so (cl_ui: LOCAL <path> <git describe --dirty>), the stamp
# counts the path and the commit, and nothing that gets committed changes. build.sh then refuses to install, scripts/release.sh
# to release, and `vendor.sh --check` leaves the vendored copy out meanwhile.
#
# and agent-usage's minimal library (`import AgentUsage`: Sources/UsageCore.swift), built elsewhere and pinned by its sha256, or
# AGENT_USAGE_LOCAL's: scripts/agent-usage.sh. build_modules sees that it is there, modules_link links it, so every script that
# builds the modules links it with no line of its own.
#
#   build_modules OUT [swiftc flags...]               builds the five, cl_ui, cl_speech (Modules/cl_speech/), then the UI module
#                                                     (Modules/quick_ui/), into OUT, each only when its content stamp changed (below)
#   build_address_privacy OUT [swiftc flags...]       builds AddressPrivacy alone into OUT (its own suite)
#   modules_link OUT                                  prints the flags that link them
#   module_sources Core|Run|Auth|Privacy|MenuRows [left-out names...]  a module's vendored sources, one path per line
#   modules_kit, modules_tag                          the vendored kit copy's folder and its tag
#   ui_root, ui_tag, ui_ident                         the folder cl_ui is built from, its tag (vendored), what the stamp counts
#                                                     ("vendored <tag>", or "local <path> <commit> <describe>")

[ -f "$repo/Vendor/CL_KIT" ] || { echo "no Vendor/CL_KIT: run scripts/vendor.sh kit <tag>" >&2; return 1; }
read -r modules_tag _ < "$repo/Vendor/CL_KIT"
modules_kit="$repo/Vendor/cl_kit-$modules_tag"
[ -f "$modules_kit/scripts/modules.sh" ] || { echo "no $modules_kit: run scripts/vendor.sh kit $modules_tag" >&2; return 1; }
kit_root="$modules_kit"
. "$modules_kit/scripts/modules.sh"

# cl_ui: its recipe from the vendored copy, or from CL_UI_LOCAL's worktree (which is then what is built)
if [ -n "${CL_UI_LOCAL:-}" ]; then
  ui_local="$(cd "$CL_UI_LOCAL" 2>/dev/null && pwd)" || { echo "CL_UI_LOCAL=$CL_UI_LOCAL is not a folder" >&2; return 1; }
  [ -f "$ui_local/scripts/modules.sh" ] && [ -d "$ui_local/Sources" ] \
    || { echo "CL_UI_LOCAL=$ui_local is not a cl_ui worktree (no scripts/modules.sh or Sources/)" >&2; return 1; }
  ui_root="$ui_local"; ui_tag=local
  ui_describe="$(git -C "$ui_local" describe --tags --always --dirty 2>/dev/null || echo no-git)"
  ui_ident="local $ui_local $(git -C "$ui_local" rev-parse HEAD 2>/dev/null || echo no-git) $ui_describe"
  # said once, though a script sources this file in more than one shell (the checks do)
  if [ -z "${CL_UI_LOCAL_SAID:-}" ]; then echo "cl_ui: LOCAL $ui_local $ui_describe" >&2; export CL_UI_LOCAL_SAID=1; fi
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

# build_address_privacy OUT [swiftc flags...]: AddressPrivacy as a static library (Swift 5 mode, macOS 13, imports nothing of
# ours), from the vendored copy's Privacy/
build_address_privacy() { kit_build_privacy "$@"; }

# and the app's UI module, a sixth, cl_quick's own (Modules/quick_ui/, not vendored; its name is one variable, scripts/ui-module.sh):
# the app's UI as a module of this repo, the start of the shared library. build_module is the generic recipe for a module
# of ours, in the shape of the kit's own. The UI module is built last, after the kit's modules it may import, and linked
# with them, so every script that builds the modules (build.sh and each Checks/*.sh that compiles Sources/) builds and links
# it with no line of its own.
#
# Content stamps: a module is compiled only when its stamp, $OUT/<name>.stamp, no longer matches. The stamp is a hash of the
# module's sorted sources (names and contents), the swiftc flags, `swiftc --version`, the SDK version and the stamps of the
# modules it imports; it is written after a good build and deleted before a compile. The vendored kit's build functions are
# wrapped the same way from here (the kit's three layers are one stamp, as its recipe builds them together); Vendor/ is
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
# and the speech module, a seventh, cl_quick's own too (Modules/cl_speech/, not vendored): the voice engines, listen (speech to
# text) and speak (text to speech), with no UI and no app state (its import rule is scripts/module-lint.sh speech). It imports
# only Apple's frameworks, so it depends on no other stamp; the UI module and the app import it.
speech_module_name="cl_speech"
speech_module_dir="Modules/$speech_module_name"
. "$repo/scripts/ui-module.sh"

# _module_hash NAME OUT "DEPS" BUILD_FUNCTION [flags...] < source paths, one per line. The recipe is part of it: the build
# function's own text, the target, and this file and the vendored kit's (the kit's functions come from there).
_module_hash() {
  local name="$1" out="$2" deps="$3" fn="$4" f d; shift 4
  {
    echo "$name"
    LC_ALL=C sort | while IFS= read -r f; do [ -n "$f" ] || continue; echo "${f#"$repo"/}"; shasum -a 256 < "$f"; done
    printf 'flag %s\n' "$@"
    declare -f "$fn"
    echo "target $kit_target"
    shasum -a 256 < "$repo/scripts/modules.sh"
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

_bm_name="" _bm_dir=""
_bm_swiftc() {
  local out="$1"; shift
  local srcs=() f
  for f in "$repo/$_bm_dir"/*.swift; do [ -e "$f" ] && srcs+=("$f"); done
  rm -f "$out/lib$_bm_name.a"
  swiftc -swift-version 5 -parse-as-library -target "$kit_target" "$@" -module-name "$_bm_name" -I "$out" \
    -emit-module -emit-module-path "$out/$_bm_name.swiftmodule" -emit-library -static -o "$out/lib$_bm_name.a" "${srcs[@]}"
}

# SOURCE_DIR is relative to the repo (Modules/quick_ui)
build_module() {
  local name="$1" dir="$2" out="$3"; shift 3
  "$repo/scripts/module-lint.sh" "$repo/$dir" "${MODULE_LINT:-ui}" || { echo "the $name module breaks its import rules (scripts/module-lint.sh): fix the lines above" >&2; return 1; }
  _bm_name="$name"; _bm_dir="$dir"
  _stamped "$name" "$out" "${MODULE_DEPS:-}" "lib$name.a $name.swiftmodule" "$(ls "$repo/$dir"/*.swift 2>/dev/null)" _bm_swiftc "$@"
}

build_modules() {
  local out="$1"; shift
  local srcs
  usage_ready || return 1
  srcs="$(kit_sources Core; kit_sources Run; kit_sources Auth)"
  _stamped kit "$out" "" "libProfileCore.a libRuns.a libClaudeAuth.a ProfileCore.swiftmodule Runs.swiftmodule ClaudeAuth.swiftmodule" "$srcs" kit_build "$@" || return 1
  _stamped AddressPrivacy "$out" "" "libAddressPrivacy.a AddressPrivacy.swiftmodule" "$(kit_sources Privacy)" kit_build_privacy "$@" || return 1
  _stamped MenuRows "$out" "AddressPrivacy" "libMenuRows.a MenuRows.swiftmodule" "$(kit_sources MenuRows)" kit_build_menurows "$@" || return 1
  # cl_ui, the look (the vendored tag, or CL_UI_LOCAL's worktree): its own recipe, ui_build, which lints first. It imports
  # SwiftUI and AppKit only, so it depends on no other stamp; the UI module and the app import it
  _stamped cl_ui "$out" "" "libcl_ui.a cl_ui.swiftmodule" "$(ui_sources)" ui_build "$@" || return 1
  # cl_speech, the voice engines: Apple's frameworks only (its own import lint), so no other stamp; before the UI module, which
  # imports its plain value types
  MODULE_LINT=speech MODULE_DEPS="" build_module "$speech_module_name" "$speech_module_dir" "$out" "$@" || return 1
  MODULE_DEPS="kit AddressPrivacy MenuRows cl_ui $speech_module_name" build_module "$ui_module_name" "$ui_module_dir" "$out" "$@"
}

ui_module_link() { printf '%s\n' -I "$1" -L "$1" "-l$ui_module_name" -framework AppKit -framework SwiftUI; }
speech_module_link() { printf '%s\n' -I "$1" -L "$1" "-l$speech_module_name" -framework AVFoundation -framework Speech -framework NaturalLanguage; }

# The UI module's flags come first (a static library comes before the ones it needs: it may import any of the kit's, cl_ui and
# cl_speech, and nothing imports it but the app), then cl_speech's (the app imports it too), then cl_ui's, then MenuRows', which
# come BEFORE ProfileCore's and AddressPrivacy's (MenuRows needs AddressPrivacy only). agent-usage's needs none of them
modules_link() {
  ui_module_link "$1"; speech_module_link "$1"; ui_link "$1"; kit_menurows_link "$1"; kit_link "$1"; printf '%s\n' -lAddressPrivacy
  printf '%s\n' "${usage_import[@]}" "${usage_link[@]}"
}
