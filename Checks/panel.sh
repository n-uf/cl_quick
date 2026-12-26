#!/usr/bin/env bash
# The panel's checks (a move never changes the size; fit() stays out during a move or a live resize): the whole app but its
# main.swift, and Checks/panel/main.swift in its place. No mouse, no event posting, nothing outside build/ written.
#   Checks/panel.sh                      all of it (about 20 minutes on GitHub's machines)
#   Checks/panel.sh --shard k/N          one of N shares of it, each about as long (Checks/panel/parts.swift); all N are the whole
#                                        suite. QC_SHARD=k/N says the same, also through scripts/quiet-suite.sh
#   Checks/panel.sh --prebuilt [...]     compiles nothing: runs the binary QC_COMPILE_ONLY=1 Checks/panel.sh built, and refuses one
#                                        of other sources (CI builds it once and runs the shares side by side)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
prebuilt=0
while [ $# -gt 0 ]; do
  case "$1" in
    --shard) export QC_SHARD="${2:?--shard k/N}"; shift ;;
    --prebuilt) prebuilt=1 ;;
    *) echo "usage: Checks/panel.sh [--shard k/N] [--prebuilt]" >&2; exit 64 ;;
  esac
  shift
done
. "$here/home.sh"                     # the suite's binary runs in a throwaway home, sample data only
"$repo/scripts/ui-guard.sh"           # all UI is in Modules/quick_ui/ and none in Sources/
"$repo/scripts/source-lint.sh"        # the waiting keys, the voice code, the sign-in: what the sources may not say
. "$repo/scripts/modules.sh"          # the shared modules the app imports (ClaudeAuth and below), built first
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
. "$repo/scripts/preview-bundle.sh"   # the preview's plug-in, as the app carries it: the suite loads it as the app does
# what the binary is made of, as one hash: a prebuilt one is only run on the sources it was built from. The vendored copies count by
# their pins; a folder that CL_KIT_LOCAL, CL_UI_LOCAL or AGENT_USAGE_LOCAL names has none and may be edited meanwhile, so its files count
hashes() { while IFS= read -r f; do shasum -a 256 "$f"; done; }
inputs() {
  { cat "$repo"/Sources/*.swift "$repo"/Modules/*/*.swift "$repo"/PlugIns/QuickHTMLPreview/*.swift "$repo/scripts/preview-bundle.sh" "$repo/Vendor/AGENT_USAGE" "$repo/Vendor/CL_KIT" "$repo/Vendor/CL_UI" "$here"/*.swift "$here"/panel/*.swift "$here/silence/silence.c" "$here/panel.sh"
    echo "${CL_KIT_LOCAL:-} ${CL_UI_LOCAL:-} ${AGENT_USAGE_LOCAL:-}"
    [ -z "${CL_KIT_LOCAL:-}" ] || { echo "$modules_kit/scripts/modules.sh"; for f in "${kit_folders[@]}"; do module_sources "$f"; done; } | hashes
    [ -z "${CL_UI_LOCAL:-}" ] || { echo "$ui_root/scripts/modules.sh"; ui_sources; } | hashes
    [ -z "${AGENT_USAGE_LOCAL:-}" ] || shasum -a 256 "$usage_dir"/{libagent_usage.a,agent_usage.h,module.modulemap}
  } | shasum -a 256 | cut -d' ' -f1
}
stamp="$out/panel.inputs"
if [ "$prebuilt" = 1 ]; then
  [ -f "$out/libqcsilence.dylib" ] \
    || { echo "FAIL --prebuilt: build/checks lacks libqcsilence.dylib (QC_COMPILE_ONLY=1 Checks/panel.sh builds it)"; exit 1; }
  [ -f "$out/$preview_name.bundle/Contents/MacOS/$preview_name" ] \
    || { echo "FAIL --prebuilt: build/checks lacks $preview_name.bundle (QC_COMPILE_ONLY=1 Checks/panel.sh builds it)"; exit 1; }
  [ "$(cat "$stamp" 2>/dev/null)" = "$(inputs)" ] || { echo "FAIL --prebuilt: build/checks holds no panel binary of these sources (QC_COMPILE_ONLY=1 Checks/panel.sh builds it)"; exit 1; }
else
rm -f "$stamp"
build_modules "$out/modules-panel" -Onone -enable-testing
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules-panel")
build_silence "$out"
while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
sources=()
for f in "$repo"/Sources/*.swift; do [ "$(basename "$f")" = main.swift ] || sources+=("$f"); done
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/panel" "${sources[@]}" "$here/quiet.swift" "$here/shard.swift" "$here/panel/parts.swift" "$here/panel/plugin.swift" "$here/panel/inline.swift" "$here/panel/transcript.swift" "$here/panel/focus.swift" "$here/panel/displayplaces.swift" "$here/panel/toolsa.swift" "$here/panel/pictureviewer.swift" "$here/panel/sendqueue.swift" "$here/panel/spareseat.swift" "$here/panel/profileoff.swift" "$here/panel/keychat.swift" "$here/panel/attachrow.swift" "$here/panel/anchorchips.swift" "$here/panel/voicechecks.swift" "$here/panel/langchecks.swift" "$here/panel/holdchecks.swift" "$here/panel/waiting.swift" "$here/panel/waitingask.swift" "$here/panel/waitinglogic.swift" "$here/panel/listfit.swift" "$here/panel/appsessionchecks.swift" "$here/home.swift" "$here/homeapp.swift" "$here/panel/main.swift" "${link[@]}" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework WebKit
build_preview_bundle "$out"
inputs > "$stamp"
fi
chmod +x "$here/stub-claude"
check_home "$out/panel"
# sample files where the app keeps its own: a settings file with every setting at its default (the suite saves its sample
# profile itself, and compares the support folder's listing before and after)
support="$CHECK_HOME/Library/Application Support/cl_quick"
mkdir -p "$support"
printf '{}\n' > "$support/settings.json"
check_run "$out/panel" QC_STUB_PATH="$here/stub-claude" QC_SAMPLE_DIR="$CHECK_HOME/sample-claude" QC_PREVIEW_BUNDLE="$out/$preview_name.bundle"
