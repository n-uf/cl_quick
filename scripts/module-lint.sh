#!/usr/bin/env bash
# The import lint of cl_quick's UI module: a short grep over <dir>/*.swift (comments cut off), run by build_module
# (scripts/modules.sh) before the module compiles. A module that only draws takes values and closures; it reaches no
# app state, no file, no process, no other window. Fails with a plain message naming file, line and the rule.
#   scripts/module-lint.sh <dir>
# May import: SwiftUI, AppKit, Foundation, and the vendored ProfileCore, AddressPrivacy and MenuRows.
# Must not contain: import Runs, import ClaudeAuth, UserDefaults, @AppStorage, FileManager, Process, NSWorkspace,
# DistributedNotificationCenter, NSOpenPanel, NSSavePanel, DispatchQueue.global, or .shared (the kit's BlurredAddress,
# which uses AddressPrivacy.shared inside the kit, is the one thing of that kind a view may use: name it, never `.shared`).
set -uo pipefail
dir="${1:?usage: module-lint.sh <dir>}"
allowed='SwiftUI AppKit Foundation ProfileCore AddressPrivacy MenuRows'
banned='import (Runs|ClaudeAuth)\b|UserDefaults|@AppStorage|FileManager|\bProcess\b|NSWorkspace|DistributedNotificationCenter|NSOpenPanel|NSSavePanel|DispatchQueue\.global|\.shared\b'
fail=0
for f in "$dir"/*.swift; do
  [ -e "$f" ] || continue
  while IFS=$'\t' read -r n line; do
    [ -n "$n" ] || continue
    if [[ "$line" =~ ^[[:space:]]*(@[A-Za-z]+[[:space:]]+)*import[[:space:]]+([A-Za-z_]+[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*) ]]; then
      mod="${BASH_REMATCH[3]}"
      # `import struct Foo.Bar`: the module is the word before the first dot
      case " $allowed " in *" $mod "*) ;; *) echo "module lint: $f:$n imports $mod; this module may import only: $allowed"; fail=1 ;; esac
    fi
    if printf '%s\n' "$line" | grep -Eq "$banned"; then
      echo "module lint: $f:$n uses something this module must not reach (${line//[[:space:]]/ }). It draws from values and closures only; the app passes in what it shows."
      fail=1
    fi
  done < <(sed -e 's://.*$::' "$f" | awk '{ print NR "\t" $0 }')
done
exit "$fail"
