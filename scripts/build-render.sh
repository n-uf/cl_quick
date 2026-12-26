#!/usr/bin/env bash
# Build cl_quick_render, the program that draws cl_quick's views to PNG files with sample data (Tools/render/main.swift says
# which): the whole app but its main.swift, with Tools/render/ in its place, into build/cl_quick_render. It is a tool of this
# repo only: never in build/cl_quick.app, never installed, signed or released (scripts/check-binary.sh fails an app that holds
# any of it). The modules are the app's own, under the same content stamps, so after ./build.sh only the program is compiled.
#   scripts/build-render.sh       (through the heavy queue, like ./build.sh: see CLAUDE.md)
#   build/cl_quick_render --render-quick-chat out.png answer
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
out="$repo/build"
name="cl_quick_render"
mkdir -p "$out"; rm -f "$out/$name"
"$repo/scripts/vendor.sh" --check
. "$repo/scripts/modules.sh"
echo "compiling the shared modules, cl_ui and the UI module…"
build_modules "$out/modules" -O
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules")
sources=()
for f in "$repo"/Sources/*.swift; do [ "$(basename "$f")" = main.swift ] || sources+=("$f"); done
echo "compiling ${name}…"
swiftc "${ship_flags[@]}" -swift-version 5 -target arm64-apple-macos13.0 -o "$out/$name" "${sources[@]}" "$repo"/Tools/render/*.swift "${link[@]}" \
  -Xlinker -dead_strip -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement
# the pages in its pictures come from the app's own preview plug-in, which it finds beside itself (Sources/PreviewLoader.swift). The
# one with its symbols goes elsewhere than build.sh's: that stays the one scripts/check-binary.sh reads for build/cl_quick.app
. "$repo/scripts/preview-bundle.sh"
build_preview_bundle "$out" "$out/$preview_name-render.unstripped"
echo "built build/$name ($(stat -f%z "$out/$name") bytes), a tool of this repo: never shipped"
