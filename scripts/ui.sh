# Sourced by scripts/modules.sh (so by build.sh and every Checks/*.sh that compiles Sources/; needs $repo): cl_quick's own
# UI module, cl_quick_ui, built from UI/*.swift as a static library the way the vendored cl_kit modules are (-emit-module,
# -parse-as-library, Swift 5 mode, macOS 13, arm64). It imports Apple's UI frameworks only (SwiftUI, AppKit; scripts/ui-guard.sh
# holds that list) and never the app. Today it uses no cl_kit module; if one is ever needed, the build already finds it,
# because build_modules builds the UI after the kit's modules into the same OUT.
#
#   build_ui OUT [swiftc flags...]       builds libcl_quick_ui.a and cl_quick_ui.swiftmodule into OUT
#   ui_link OUT                          prints the flags that link it (with its frameworks), one per line

build_ui() {
  local out="$1"; shift
  local srcs=() f
  for f in "$repo"/UI/*.swift; do [ -e "$f" ] && srcs+=("$f"); done
  mkdir -p "$out"
  rm -f "$out"/libcl_quick_ui.a
  swiftc -swift-version 5 -parse-as-library -target arm64-apple-macos13.0 "$@" -module-name cl_quick_ui -I "$out" \
    -emit-module -emit-module-path "$out/cl_quick_ui.swiftmodule" -emit-library -static -o "$out/libcl_quick_ui.a" \
    "${srcs[@]}" || return 1
}

ui_link() { printf '%s\n' -I "$1" -L "$1" -lcl_quick_ui -framework AppKit -framework SwiftUI; }
