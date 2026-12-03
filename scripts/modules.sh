# Sourced by build.sh and Checks/*.sh (needs $repo): the shared modules cl_quick compiles from source, ProfileCore <- Runs
# <- ClaudeAuth (with ClaudeSignIn), from the tagged release of n-uf/cl_kit vendored in Vendor/cl_kit-<tag>/ (Vendor/CL_KIT
# names it; scripts/vendor.sh copies a tag). The build recipe is cl_kit's own (its scripts/modules.sh); this file only
# points it at the vendored copy. cl_quick never reads the Keychain, and since cl_kit 26.11.10 the kit has no Keychain
# file at all (the Keychain reader and the desktop app's session readers went to cl_audit): there is no build mode to pick.
#
# and AddressPrivacy, a fourth, standalone one (cl_kit's Privacy/, vendored: Apple's UI frameworks, no other module of ours;
# cl_audit uses it too): the blurred stand-in of an address, its views and the plain text API. Built by the copy's own
# kit_build_privacy; the names below stay as cl_quick's scripts know them.
#
# and MenuRows, a fifth, on top of AddressPrivacy (cl_kit's MenuRows/, vendored): the menu bar menu's account
# rows. Built by the copy's own kit_build_menurows, after the two it imports, into the same OUT.
#
#   build_modules OUT [swiftc flags...]               builds the five, then cl_quick_ui (UI/), into OUT
#   build_address_privacy OUT [swiftc flags...]       builds AddressPrivacy alone into OUT (its own suite)
#   modules_link OUT                                  prints the flags that link them
#   module_sources Core|Run|Auth|Privacy|MenuRows [left-out names...]  a module's vendored sources, one path per line
#   modules_kit, modules_tag                          the vendored copy's folder and its tag

[ -f "$repo/Vendor/CL_KIT" ] || { echo "no Vendor/CL_KIT: run scripts/vendor.sh <tag>" >&2; return 1; }
read -r modules_tag _ < "$repo/Vendor/CL_KIT"
modules_kit="$repo/Vendor/cl_kit-$modules_tag"
[ -f "$modules_kit/scripts/modules.sh" ] || { echo "no $modules_kit: run scripts/vendor.sh $modules_tag" >&2; return 1; }
kit_root="$modules_kit"
. "$modules_kit/scripts/modules.sh"

module_sources() { kit_sources "$@"; }

# build_address_privacy OUT [swiftc flags...]: AddressPrivacy as a static library (Swift 5 mode, macOS 13, imports nothing of
# ours), from the vendored copy's Privacy/
build_address_privacy() { kit_build_privacy "$@"; }

# and cl_quick_ui, a sixth, cl_quick's own (UI/, not vendored; scripts/ui.sh): the app's UI as a module of this repo, the start
# of the shared library. It is built last, after the kit's modules it may import, and linked with them, so every script that
# builds the modules (build.sh and each Checks/*.sh that compiles Sources/) builds and links it with no line of its own.
. "$repo/scripts/ui.sh"

build_modules() {
  local out="$1"; shift
  kit_build "$out" "$@" || return 1
  build_address_privacy "$out" "$@" || return 1
  kit_build_menurows "$out" "$@" || return 1
  build_ui "$out" "$@"
}

# MenuRows' flags come BEFORE ProfileCore's and AddressPrivacy's (a static library comes before the ones it needs); MenuRows
# needs AddressPrivacy only; cl_quick_ui needs none of them today
modules_link() { kit_menurows_link "$1"; kit_link "$1"; printf '%s\n' -lAddressPrivacy; ui_link "$1"; }
