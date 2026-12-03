#!/usr/bin/env bash
# The UI guard: new UI goes in the UI module (Modules/quick_ui/), not in Sources/. Run by build.sh before it compiles, and by
# Checks/panel.sh; Checks/uiguard.sh proves it. It lists every view type in Sources/*.swift (a SwiftUI View, ViewModifier,
# ButtonStyle, Shape or NSViewRepresentable; an AppKit NSView, NSPanel, NSWindow, NSButton, NSTextView ... subclass,
# declared or in an extension) and every file that imports SwiftUI, and compares them with the committed baseline,
# scripts/ui-legacy.txt, which holds today's. Anything not in the baseline fails the build. A type moved out of Sources/
# simply drops off, and the baseline only ever shrinks.
#   scripts/ui-guard.sh                    check the tree; exit 1 on a view type or SwiftUI file not in the baseline
#   scripts/ui-guard.sh --update-baseline  drop baseline entries that are gone from Sources/; never adds one (a new view
#                                          type still fails, so the baseline cannot be a way in)
#   scripts/ui-guard.sh --root DIR         a tree other than this repo (the check's planted copy)
#   scripts/ui-guard.sh --list             print what the tree holds now, in the baseline's form (for a review, never to commit blindly)
# Baseline lines: `type Sources/File.swift TypeName` and `file Sources/File.swift` (a file that imports SwiftUI).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
update=0 list=0
while [ $# -gt 0 ]; do
  case "$1" in
    --update-baseline) update=1 ;;
    --list) list=1 ;;
    --root) root="$(cd "$2" && pwd)"; shift ;;
    *) echo "usage: ui-guard.sh [--update-baseline] [--root DIR]" >&2; exit 64 ;;
  esac
  shift
done
. "$here/ui-module.sh"
baseline="$root/scripts/ui-legacy.txt"
export LC_ALL=C

# every view type and SwiftUI-importing file of Sources/*.swift, as baseline lines, sorted
found() {
  local f rel
  for f in "$root"/Sources/*.swift; do
    [ -e "$f" ] || continue
    rel="Sources/$(basename "$f")"
    sed -e 's://.*$::' "$f" | awk -v rel="$rel" '
      /^[[:space:]]*(@[A-Za-z]+(\([^)]*\))?[[:space:]]+)*import[[:space:]]+SwiftUI([[:space:]]|$)/ { print "file " rel }
      {
        line = $0
        # leading attributes and modifiers
        while (match(line, /^[[:space:]]*@[A-Za-z]+(\([^)]*\))?[[:space:]]+/)) line = substr(line, RLENGTH + 1)
        sub(/^[[:space:]]+/, "", line)
        while (match(line, /^(public|private|fileprivate|internal|open|final|indirect)[[:space:]]+/)) line = substr(line, RLENGTH + 1)
        if (!match(line, /^(struct|class|enum|extension|actor)[[:space:]]+/)) next
        kind = substr(line, 1, RLENGTH); sub(/[[:space:]]+$/, "", kind)
        line = substr(line, RLENGTH + 1)
        if (!match(line, /^[A-Za-z_][A-Za-z0-9_.]*/)) next
        name = substr(line, 1, RLENGTH); line = substr(line, RLENGTH + 1)
        while (sub(/<[^<>]*>/, "", line)) {}            # generic parameters: Foo<Content: View>
        sub(/[[:space:]]+where[[:space:]].*$/, "", line); sub(/\{.*$/, "", line)
        if (line !~ /^[[:space:]]*:/) next
        sub(/^[[:space:]]*:/, "", line)
        n = split(line, parts, ",")
        for (i = 1; i <= n; i++) {
          p = parts[i]; gsub(/[[:space:]]/, "", p); sub(/^SwiftUI\./, "", p); sub(/^AppKit\./, "", p)
          sub(/<.*$/, "", p)
          if (p ~ /^(View|ViewModifier|ButtonStyle|ToggleStyle|Shape|NSViewRepresentable|NSViewControllerRepresentable|NSHostingView|NSHostingController)$/ ||
              p ~ /^NS[A-Za-z]*(View|Panel|Window|Button|Control|TextField|Cell|ViewController|WindowController)$/) {
            print "type " rel " " name; break
          }
        }
      }'
  done | sort -u
}

current="$(found)"
[ "$list" = 1 ] && { printf '%s\n' "$current"; exit 0; }
base_body() { grep -v '^[[:space:]]*#' "$baseline" 2>/dev/null | grep -v '^[[:space:]]*$' | sort -u || true; }
legacy="$(base_body)"

new="$(comm -13 <(printf '%s\n' "$legacy") <(printf '%s\n' "$current") | grep -v '^$' || true)"
gone="$(comm -23 <(printf '%s\n' "$legacy") <(printf '%s\n' "$current") | grep -v '^$' || true)"

if [ "$update" = 1 ]; then
  if [ -n "$gone" ]; then
    { grep '^[[:space:]]*#' "$baseline"; comm -12 <(printf '%s\n' "$legacy") <(printf '%s\n' "$current") | grep -v '^$'; } > "$baseline.tmp" || true
    mv "$baseline.tmp" "$baseline"
    echo "ui-guard: dropped $(printf '%s\n' "$gone" | wc -l | tr -d ' ') entries that are gone from Sources/:"
    printf '%s\n' "$gone" | sed 's/^/  /'
  else
    echo "ui-guard: nothing to drop; the baseline is as small as Sources/ allows"
  fi
fi

if [ -n "$new" ]; then
  echo "ui-guard: New UI goes in $ui_module_dir/ (module $ui_module_name), not Sources/. See CLAUDE.md." >&2
  while IFS= read -r l; do
    case "$l" in
      "type "*) set -- $l; echo "  view type $3 in $2 is not in scripts/ui-legacy.txt" >&2 ;;
      "file "*) set -- $l; echo "  $2 imports SwiftUI and is not in scripts/ui-legacy.txt (SwiftUI belongs in $ui_module_dir/)" >&2 ;;
    esac
  done <<< "$new"
  echo "  (the baseline only shrinks: do not add to it; put the view in $ui_module_dir/ and take it in with import $ui_module_name)" >&2
  exit 1
fi
[ "$update" = 1 ] || echo "ui-guard: ok ($(printf '%s\n' "$current" | grep -c '^type ') legacy view types, $(printf '%s\n' "$current" | grep -c '^file ') SwiftUI files, none new)"
