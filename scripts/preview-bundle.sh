# Sourced by build.sh, scripts/build-render.sh and Checks/panel.sh (needs $repo, and ship_flags from scripts/modules.sh): builds the
# preview's plug-in, everything of WebKit that cl_quick has (PlugIns/QuickHTMLPreview/), with the one file it shares with the app
# (Sources/PreviewBridge.swift). The app carries it in Contents/PlugIns and loads it at the first page shown (Sources/PreviewLoader.swift).
#
#   build_preview_bundle OUT [UNSTRIPPED]
#                                 OUT/QuickHTMLPreview.bundle, stripped (whoever ships it signs it), and UNSTRIPPED (without it
#                                 OUT/QuickHTMLPreview.unstripped), the same program with its symbols (scripts/check-binary.sh reads both)
#
# It is a bundle (MH_BUNDLE, for loading at run time), not a library: nothing can link it. It exports nothing: its principal class is
# found by its Objective-C name. The app loads it only when nobody but its owner can write to it, so its modes are set here, and only
# with the version and build number of its own Info.plist: the two below are build.sh's.
preview_name="QuickHTMLPreview"
build_preview_bundle() {
  local bundle="$1/$preview_name.bundle" unstripped="${2:-$1/$preview_name.unstripped}" version build
  version="$(tr -d '[:space:]' < "$repo/VERSION")"
  build="$(git -C "$repo" rev-list --count HEAD 2>/dev/null || echo 1)"
  rm -rf "$bundle" "$unstripped"
  mkdir -p "$bundle/Contents/MacOS"
  swiftc "${ship_flags[@]}" -swift-version 5 -parse-as-library -target arm64-apple-macos13.0 -module-name "$preview_name" \
    -emit-library -Xlinker -bundle -o "$unstripped" "$repo"/PlugIns/$preview_name/*.swift "$repo/Sources/PreviewBridge.swift" \
    -Xlinker -dead_strip -Xlinker -dead_strip_dylibs -Xlinker -no_exported_symbols -framework AppKit -framework WebKit || return 1
  cp "$unstripped" "$bundle/Contents/MacOS/$preview_name"
  strip -x "$bundle/Contents/MacOS/$preview_name" || return 1
  cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.n-uf.cl-quick.html-preview</string>
  <key>CFBundleName</key><string>$preview_name</string>
  <key>CFBundleExecutable</key><string>$preview_name</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSPrincipalClass</key><string>QCQuickHTMLPreviewPlugin</string>
</dict>
</plist>
PLIST
  chmod 755 "$bundle" "$bundle/Contents" "$bundle/Contents/MacOS" "$bundle/Contents/MacOS/$preview_name"
  chmod 644 "$bundle/Contents/Info.plist"
}
