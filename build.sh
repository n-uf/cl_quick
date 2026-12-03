#!/bin/bash
# Build cl_quick and install it into /Applications.
#   ./build.sh               build, install, open it
#   ./build.sh --no-install  build into ./build only
#   ./build.sh --clean       (with either) wipe ./build and rebuild every module, ignoring the content stamps
#   ./build.sh --check-signing  the code signing plan (identity, notary profile, what it would sign), nothing is built
# One small program: a menu bar app (no Dock icon), signed ad hoc, as released too (scripts/release.sh packages the app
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

# New UI goes in Modules/quick_ui/, not Sources/ (scripts/ui-guard.sh; the baseline is scripts/ui-legacy.txt): fails the build here
"$here/scripts/ui-guard.sh"
# build/modules keeps its libraries between builds: a module whose content stamp holds is not compiled again
[ "$modules_clean" = 1 ] && rm -rf "$out"
mkdir -p "$out"; rm -rf "$out/$name" "$out/$name.app"
# The shared modules (ProfileCore, Runs, ClaudeAuth with ClaudeSignIn, and AddressPrivacy) from the vendored cl_kit tag
# (Vendor/CL_KIT), built first as static libraries (scripts/modules.sh); never the Keychain read. Then cl_quick's own UI
# module, quick_ui (Modules/quick_ui/, scripts/modules.sh), the same way, before Sources/ and linked with it.
repo="$here"
. "$here/scripts/modules.sh"
echo "compiling the shared modules and the UI module…"
build_modules "$out/modules" -O
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules")
echo "compiling…"
swiftc -O -swift-version 5 -target arm64-apple-macos13.0 -o "$out/$name" "$here"/Sources/*.swift "${link[@]}" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework WebKit

app="$out/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$out/$name" "$app/Contents/MacOS/$name"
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
# The app is the one thing to sign (no helper, plug-in, framework or dylib inside it: the shared modules are static
# libraries linked into the program), so sign_plan in scripts/signing.sh has one line. Ad hoc: the command this file always ran.
sign_app "$app"
echo "built $name $version ($build), $(du -sh "$app" | cut -f1)"

if [ "$install" = 1 ]; then
  pkill -f "$dest/$name.app/Contents/MacOS/$name" 2>/dev/null || true
  sleep 0.5
  rm -rf "$dest/$name.app"
  ditto "$app" "$dest/$name.app"
  echo "installed $dest/$name.app"
  open "$dest/$name.app"
fi
