#!/usr/bin/env bash
# The root Package.swift: the parts of cl_quick that stand on their own, for an editor and for a quick typecheck. build.sh builds the app.
#   scripts/package.sh            what the file names holds (--check), then `swift build` of both modules, for macOS 13. Into .build/
#                                 (git-ignored)
#   scripts/package.sh --check    only the names: no compiler, any machine with bash. Its targets are the modules of Modules/, in the Swift mode
#                                 scripts/modules.sh builds them in; each names every module of ours its sources import; the pins' tags are
#                                 there; and no target has a flag that would keep the package from being built on. scripts/static-checks.sh
#                                 package runs it
# CL_KIT_LOCAL and CL_UI_LOCAL are followed, as everywhere (scripts/modules.sh).
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$repo"
. scripts/ui-module.sh          # ui_module_name, ui_module_dir

check() {
  local bad=0 code target name dir want have mod tag
  fail() { echo "FAIL package: $1" >&2; bad=1; }
  # (a word in a comment is fine)
  code="$(sed 's|//.*$||' Package.swift)"
  # target NAME: the lines of its `.target(name: "NAME", …)`, to the next one's
  target() { awk -v at=".target(name: \"$1\"" 'index($0, ".target(name: \"") { on = index($0, at) } on { print }' <<< "$code"; }
  for dir in Modules/*/; do
    dir="${dir%/}"; name="${dir##*/}"; target="$(target "$name")"
    [ -n "$target" ] || { fail "Package.swift has no target $name ($dir)"; continue; }
    grep -qF "path: \"$dir\"" <<< "$target" || fail "Package.swift's $name isn't $dir"
    # what its sources import, Apple's frameworks aside: each is among the target's dependencies
    want="$(cat "$dir"/*.swift | sed -nE 's/^(@[A-Za-z]+ +)*import +((struct|class|enum|func|protocol) +)?([A-Za-z_][A-Za-z0-9_]*).*/\4/p' \
      | grep -vxE 'AppKit|SwiftUI|Foundation|AVFoundation|Speech|NaturalLanguage' | LC_ALL=C sort -u || true)"
    for mod in $want; do grep -qF "\"$mod\"" <<< "$target" || fail "Package.swift's $name lacks $mod, which $dir imports"; done
    grep -q 'swiftSettings: strict' <<< "$target" || fail "Package.swift's $name isn't in the Swift 6 mode"
  done
  want="$(for dir in Modules/*/; do basename "$dir"; done | LC_ALL=C sort)"
  have="$(grep -oE '\.(executableT|t)arget\(name: "[^"]+"' <<< "$code" | cut -d'"' -f2 | LC_ALL=C sort)"
  [ "$want" = "$have" ] || fail "Package.swift's targets aren't the folders of Modules/ (want <, have >):"$'\n'"$(diff <(echo "$want") <(echo "$have") || true)"
  [ -d "$ui_module_dir" ] || fail "no $ui_module_dir (scripts/ui-module.sh)"
  grep -qE '^_bm_swiftc\(\)' scripts/modules.sh && awk '/^_bm_swiftc\(\)/ { on = 1 } on { print } on && /^}/ { exit }' scripts/modules.sh | grep -q -- '-swift-version 6 ' \
    || fail "scripts/modules.sh doesn't build Modules/ in the Swift 6 mode, as Package.swift does"
  read -r tag _ < Vendor/CL_KIT; [ -f "Vendor/cl_kit-$tag/Package.swift" ] || fail "Vendor/cl_kit-$tag has no Package.swift"
  read -r tag _ < Vendor/CL_UI; [ -f "Vendor/cl_ui-$tag/Package.swift" ] || fail "Vendor/cl_ui-$tag has no Package.swift"
  if grep -n 'unsafeFlags' <<< "$code" >&2; then fail "Package.swift has unsafeFlags"; fi
  if grep -nE 'url:' <<< "$code" >&2; then fail "Package.swift depends on something that isn't in Vendor/"; fi
  [ "$bad" = 0 ] || return 1
  echo "package: ok (Package.swift names the modules of Modules/ and what they import:$(tr '\n' ' ' <<< " $have"))"
}

case "${1:-}" in
  --check) check; exit 0 ;;
  "") ;;
  *) sed -n '2,/^set -/p' "$0" | sed '$d' >&2; exit 64 ;;
esac
check
swift build
echo "package: every target builds"
