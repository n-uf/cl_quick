#!/usr/bin/env bash
# The import lint of cl_quick's UI module: a short grep over <dir>/*.swift (comments cut off), run by build_module
# (scripts/modules.sh) before the module compiles. A module that only draws takes values and closures; it reaches no
# app state, no file, no process, no other window. Fails with a plain message naming file, line and the rule.
#   scripts/module-lint.sh <dir>
# May import: SwiftUI, AppKit, Foundation, the vendored cl_ui (the look), and the vendored ProfileCore, AddressPrivacy and MenuRows.
# Must not contain: import Runs, import ClaudeAuth, UserDefaults, @AppStorage, @SceneStorage, FileManager, Process,
# NSWorkspace, NSApp, DistributedNotificationCenter, NSOpenPanel, NSSavePanel, DispatchQueue.global, or .shared. The
# AppKit singletons that are pure UI (NSFontManager.shared, NSColorPanel.shared) are allowed; so is the kit's BlurredAddress,
# which uses AddressPrivacy.shared inside the kit: name it, never `.shared`. Comments and string literals are not read
# (scripts/swift-scan.awk empties them first), so a word in a comment or a string is no violation.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
dir="${1:?usage: module-lint.sh <dir>}"
allowed='SwiftUI AppKit Foundation cl_ui ProfileCore AddressPrivacy MenuRows'
banned='import (Runs|ClaudeAuth)\b|UserDefaults|@AppStorage|@SceneStorage|FileManager|\bProcess\b|NSWorkspace|\bNSApp\b|DistributedNotificationCenter|NSOpenPanel|NSSavePanel|DispatchQueue\.global|\.shared\b'
fail=0
for f in "$dir"/*.swift; do
  [ -e "$f" ] || continue
  while IFS=$'\t' read -r n line; do
    [ -n "$n" ] || continue
    if [[ "$line" =~ (^|[;{])[[:space:]]*(@[A-Za-z_][A-Za-z0-9_]*[[:space:]]+)*import[[:space:]]+([A-Za-z_]+[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*) ]]; then
      mod="${BASH_REMATCH[4]}"
      # `import struct Foo.Bar`: the module is the word before the first dot
      case " $allowed " in *" $mod "*) ;; *) echo "module lint: $f:$n imports $mod; this module may import only: $allowed"; fail=1 ;; esac
    fi
    seen="$(printf '%s\n' "$line" | sed -E 's/NS(FontManager|ColorPanel)\.shared//g')"
    if printf '%s\n' "$seen" | grep -Eq "$banned"; then
      echo "module lint: $f:$n uses something this module must not reach (${line//[[:space:]]/ }). It draws from values and closures only; the app passes in what it shows."
      fail=1
    fi
  done < <(awk -v mode=clean -f "$here/swift-scan.awk" "$f" | awk '{ print NR "\t" $0 }')
done
exit "$fail"
