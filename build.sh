#!/bin/bash
# Build cl_quick and install it into /Applications.
#   ./build.sh               build, install, open it
#   ./build.sh --no-install  build into ./build only
#   ./build.sh --clean       (with either) wipe ./build and rebuild every module, ignoring the content stamps
#   ./build.sh --check-signing  the code signing plan (identity, notary profile, what it would sign), nothing is built
# Every build first checks that the vendored cl_kit and cl_ui are exactly their tags (scripts/vendor.sh --check: a hash compare,
# no network). CL_KIT_LOCAL=<a cl_kit worktree> or CL_UI_LOCAL=<a cl_ui worktree> builds against that checkout instead of the tag
# (for a try: scripts/modules.sh); such a build is never installed: ./build.sh refuses, only --no-install builds. AGENT_USAGE_LOCAL=<an agent-usage dist folder>
# does the same for the usage library (scripts/agent-usage.sh), with the same refusal.
# One small program and its preview plug-in: a menu bar app (no Dock icon), signed ad hoc, as released too (scripts/release.sh packages the app
# this builds), unless CL_SIGN_ID names a Developer ID identity (scripts/signing.sh, docs/signing.md).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
out="$here/build"
name="cl_quick"
dest="/Applications"
install=1
modules_clean=0          # --clean: wipe build/ and rebuild every module, ignoring the content stamps (scripts/modules.sh)
for a in "$@"; do
  case "$a" in
    --no-install) install=0 ;;
    --clean) modules_clean=1 ;;
  esac
done
if [ "${1:-}" = "--check-signing" ]; then . "$here/scripts/signing.sh"; check_signing; exit 0; fi
# sign(): ad hoc, or the Developer ID with the hardened runtime when CL_SIGN_ID is set; inside out, in sign_plan's order
. "$here/scripts/signing.sh"
# YY.M.R from VERSION; the build number counts commits, so it only grows.
version="$(tr -d '[:space:]' < "$here/VERSION")"
build="$(git -C "$here" rev-list --count HEAD 2>/dev/null || echo 1)"

# An install carries what a tag has, never a try: with CL_KIT_LOCAL or CL_UI_LOCAL set the build would hold a cl_kit or a cl_ui no
# tag names. Found out now, not after the build.
if [ "$install" = 1 ] && [ -n "${CL_KIT_LOCAL:-}" ]; then
  echo "refusing to install: CL_KIT_LOCAL is set ($CL_KIT_LOCAL), so this build would carry a cl_kit that no tag has. Unset it, or build with --no-install." >&2
  exit 1
fi
if [ "$install" = 1 ] && [ -n "${CL_UI_LOCAL:-}" ]; then
  echo "refusing to install: CL_UI_LOCAL is set ($CL_UI_LOCAL), so this build would carry a cl_ui that no tag has. Unset it, or build with --no-install." >&2
  exit 1
fi
if [ "$install" = 1 ] && [ -n "${AGENT_USAGE_LOCAL:-}" ]; then
  echo "refusing to install: AGENT_USAGE_LOCAL is set ($AGENT_USAGE_LOCAL), so this build would carry a usage library that no release has. Unset it, or build with --no-install." >&2
  exit 1
fi
# The vendored copies are exactly their tags (one that is LOCAL is left out), so code that needs an
# unreleased cl_kit, cl_ui or agent-usage fails here, in any normal build, and never ships.
"$here/scripts/vendor.sh" --check

# All UI is in Modules/quick_ui/ and none in Sources/ (scripts/ui-guard.sh): fails the build here
"$here/scripts/ui-guard.sh"
# build/modules keeps its libraries between builds: a module whose content stamp holds is not compiled again
[ "$modules_clean" = 1 ] && rm -rf "$out"
mkdir -p "$out"; rm -rf "$out/$name" "$out/$name.app" "$out/$name.unstripped" "$out/$name.linkmap" "$out"/QuickHTMLPreview.{bundle,unstripped}
# The shared modules (the kit's seven layers, AddressPrivacy, MenuRows and AgentUsageExchange; never its AgentUsageDirect) from the
# vendored cl_kit tag (Vendor/CL_KIT), built first as static libraries (scripts/modules.sh). Then cl_ui, the look (the
# vendored tag Vendor/CL_UI names, or CL_UI_LOCAL's worktree), and cl_quick's own UI module, quick_ui (Modules/quick_ui/,
# scripts/modules.sh), the same way, before Sources/ and linked with it. agent-usage's library comes built (modules_link adds it);
# -dead_strip leaves out what nothing here calls, most of all of that library, and -dead_strip_dylibs the system libraries nothing of
# which is used; -no_exported_symbols, for no other program loads this one. The program as linked stays, with its symbols and the
# linker's map of it, as build/cl_quick.unstripped and build/cl_quick.linkmap (what a crash report's addresses and the size are read
# with); the app gets it stripped.
repo="$here"
. "$here/scripts/modules.sh"
echo "compiling the shared modules, cl_ui and the UI module…"
build_modules "$out/modules" -O
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules")
# (QC_APP_BUILD: the app takes its preview plug-in from its own Contents/PlugIns alone, Sources/PreviewLoader.swift. Nothing but this is
# built with it)
echo "compiling…"
swiftc "${ship_flags[@]}" -DQC_APP_BUILD -swift-version 5 -target arm64-apple-macos13.0 -o "$out/$name.unstripped" "$here"/Sources/*.swift "${link[@]}" \
  -Xlinker -dead_strip -Xlinker -dead_strip_dylibs -Xlinker -no_exported_symbols -Xlinker -map -Xlinker "$out/$name.linkmap" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement
# the preview's plug-in, with all of WebKit in it: the program itself links none (build/QuickHTMLPreview.bundle and .unstripped)
echo "compiling the preview plug-in…"
. "$here/scripts/preview-bundle.sh"
build_preview_bundle "$out"
# what the program and the plug-in may not hold, read while they still have the symbols that say it (scripts/check-binary.sh, stage A)
"$here/scripts/check-binary.sh" --stage-a "$out/$name.unstripped"

app="$out/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/PlugIns"
# whatever the umask is: the app takes no plug-in from folders others can write to
chmod 755 "$app/Contents" "$app/Contents/PlugIns"
ditto "$out/$preview_name.bundle" "$app/Contents/PlugIns/$preview_name.bundle"
cp "$out/$name.unstripped" "$app/Contents/MacOS/$name"
# before it is signed; -x takes the symbols alone, never a section (SwiftUI reads the types' fields from __swift5_fieldmd and
# __swift5_reflstr as the app runs)
strip -x "$app/Contents/MacOS/$name"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.n-uf.cl-quick</string>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundleDisplayName</key><string>$name</string>
  <key>CFBundleExecutable</key><string>$name</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>cl_quick brings the Terminal or iTerm window of a Claude Code session forward when you press Open on a session that waits for you.</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>cl_quick listens only while the mic button is on, to turn your words into text on this Mac.</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>local.n-uf.cl-quick</string>
      <key>CFBundleURLSchemes</key>
      <array><string>cl-quick</string></array>
    </dict>
  </array>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Ask cl_quick</string></dict>
      <key>NSMessage</key><string>askAboutSelection</string>
      <key>NSPortName</key><string>$name</string>
      <key>NSSendTypes</key>
      <array><string>NSStringPboardType</string><string>public.utf8-plain-text</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST
# Two things to sign, inside out, in sign_plan's order (scripts/signing.sh): the preview's plug-in, then the app that seals it (no
# helper, framework or dylib beside them: the shared modules are static libraries linked into the program).
sign "$app/Contents/PlugIns/$preview_name.bundle"
sign_app "$app"
# the app holds the program stage A read, stripped, and is within its size (both stages)
"$here/scripts/check-binary.sh" "$app" "$out/$name.unstripped"
echo "built $name $version ($build), $(du -sh "$app" | cut -f1)"
[ -z "${CL_KIT_LOCAL:-}" ] || echo "cl_kit: LOCAL $modules_kit $kit_describe: this build is a try, not installable"
[ -z "${CL_UI_LOCAL:-}" ] || echo "cl_ui: LOCAL $ui_root $ui_describe: this build is a try, not installable"
[ -z "${AGENT_USAGE_LOCAL:-}" ] || echo "agent-usage: LOCAL $usage_describe: this build is a try, not installable"

if [ "$install" = 1 ]; then
  pkill -f "$dest/$name.app/Contents/MacOS/$name" 2>/dev/null || true
  sleep 0.5
  rm -rf "$dest/$name.app"
  ditto "$app" "$dest/$name.app"
  echo "installed $dest/$name.app"
  open "$dest/$name.app"
fi
