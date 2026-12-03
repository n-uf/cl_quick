#!/usr/bin/env bash
# The UI guard's checks (scripts/ui-guard.sh, scripts/module-lint.sh): the real tree passes; in a temporary copy a planted
# SwiftUI view, a planted AppKit view, a planted extension conformance, and a new file that imports SwiftUI each fail with
# the plain message; --update-baseline never adds the planted entries; a type removed from the copy drops off by
# --update-baseline and the copy passes again; and the UI module's import lint refuses a planted UserDefaults, FileManager,
# `.shared`, `import Runs` and an unlisted import, and accepts the real module. No compile, no app, nothing outside build/.
#   Checks/uiguard.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
work="$repo/build/checks/uiguard-work"
. "$repo/scripts/ui-module.sh"        # ui_module_name, ui_module_dir: the message names them
mkdir -p "$repo/build/checks"
fails=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; fails=$((fails + 1)); }

fresh() {   # a copy of what the guard reads: Sources/, the baseline and the scripts
  rm -rf "$work"; mkdir -p "$work/scripts"
  cp -R "$repo/Sources" "$work/Sources"
  cp "$repo"/scripts/ui-guard.sh "$repo"/scripts/ui-module.sh "$repo"/scripts/ui-legacy.txt "$work/scripts/"
}
guard() { "$work/scripts/ui-guard.sh" --root "$work" "$@"; }

# 1. the real tree passes
if "$repo/scripts/ui-guard.sh" > "$work.real.txt" 2>&1; then pass "the real tree passes ($(cat "$work.real.txt"))"; else fail "the real tree fails the guard: $(cat "$work.real.txt")"; fi
rm -f "$work.real.txt"

# 2. a planted SwiftUI view in a new file
fresh
cat > "$work/Sources/PlantedView.swift" <<'EOF'
import SwiftUI
struct PlantedBadge: View { var body: some View { Text("x") } }
EOF
out="$(guard 2>&1)"; rc=$?
if [ "$rc" != 0 ] && grep -q "New UI goes in $ui_module_dir/ (module $ui_module_name), not Sources/. See CLAUDE.md." <<< "$out" && grep -q PlantedBadge <<< "$out"; then
  pass "a planted SwiftUI view in a new file fails with the message"; else fail "planted SwiftUI view: rc=$rc out=$out"; fi

# 3. a planted SwiftUI view in a legacy file, and a planted AppKit view and panel
fresh
cat >> "$work/Sources/ChatViews.swift" <<'EOF'

struct PlantedRow: View { var body: some View { Text("y") } }
final class PlantedNSView: NSView {}
class PlantedPanel: NSPanel {}
extension Int: View { public var body: some View { Text("z") } }
public struct PlantedGeneric<Content: View>: View { let c: Content; public var body: some View { c } }
EOF
out="$(guard 2>&1)"; rc=$?
ok=1; for t in PlantedRow PlantedNSView PlantedPanel Int PlantedGeneric; do grep -q "view type $t " <<< "$out" || { ok=0; echo "  missed $t"; }; done
if [ "$rc" != 0 ] && [ "$ok" = 1 ]; then pass "planted views in a legacy file (SwiftUI, NSView, NSPanel, an extension, a generic) all fail"; else fail "planted legacy-file views: rc=$rc out=$out"; fi

# 4. a delegate and a plain class are not views
fresh
cat >> "$work/Sources/ChatViews.swift" <<'EOF'

final class PlantedModel: ObservableObject {}
final class PlantedDelegate: NSObject, NSWindowDelegate, NSTextViewDelegate {}
enum PlantedEnum: String { case a }
EOF
if guard > /dev/null 2>&1; then pass "a model, a delegate and an enum are not view types"; else fail "the guard flagged a non-view type"; fi

# 5. a new file that imports SwiftUI but declares no view
fresh
printf 'import SwiftUI\nlet plantedValue = 1\n' > "$work/Sources/PlantedImport.swift"
out="$(guard 2>&1)"; rc=$?
if [ "$rc" != 0 ] && grep -q "PlantedImport.swift imports SwiftUI" <<< "$out"; then pass "a new file importing SwiftUI fails"; else fail "new SwiftUI import: rc=$rc out=$out"; fi

# 6. --update-baseline never adds
fresh
cp "$work/scripts/ui-legacy.txt" "$work/before.txt"
printf 'import SwiftUI\nstruct PlantedAgain: View { var body: some View { Text("x") } }\n' > "$work/Sources/PlantedAgain.swift"
guard --update-baseline > /dev/null 2>&1; rc=$?
if [ "$rc" != 0 ] && cmp -s "$work/before.txt" "$work/scripts/ui-legacy.txt" && ! grep -q PlantedAgain "$work/scripts/ui-legacy.txt"; then
  pass "--update-baseline adds nothing and the planted view still fails"; else fail "--update-baseline added or passed: rc=$rc"; fi

# 7. a type removed from Sources/ drops off by --update-baseline, and the copy passes
fresh
rm "$work/Sources/TableView.swift"
if guard > /dev/null 2>&1; then pass "a removed file leaves nothing to fail (the baseline only needs to shrink)"; else fail "a removed file made the guard fail"; fi
guard --update-baseline > "$work/update.txt" 2>&1; rc=$?
if [ "$rc" = 0 ] && ! grep -q TableView "$work/scripts/ui-legacy.txt" && grep -q QCTableView "$work/update.txt"; then
  pass "--update-baseline drops the removed file's entries"; else fail "--update-baseline did not drop TableView: rc=$rc $(cat "$work/update.txt")"; fi
if guard > /dev/null 2>&1; then pass "the shrunk baseline passes"; else fail "the shrunk baseline fails"; fi

# 8. the import lint (scripts/module-lint.sh): the real module passes; each planted rule fails
lint="$repo/scripts/module-lint.sh"
if "$lint" "$repo/$ui_module_dir" > /dev/null 2>&1; then pass "the UI module passes its import lint"; else fail "the real UI module fails its import lint"; fi
for rule in 'import Runs' 'import ClaudeAuth' 'import Combine' 'let d = UserDefaults.standard' '@AppStorage("k") var k = 1' 'let m = FileManager.default' 'let p = Process()' \
            'let w = NSWorkspace.shared' 'let n = DistributedNotificationCenter.default()' 'let o = NSOpenPanel()' 'let s = NSSavePanel()' \
            'let q = DispatchQueue.global()' 'let m = QuickChatModel.shared'; do
  rm -rf "$work/mod"; mkdir -p "$work/mod"
  printf 'import SwiftUI\n// import Runs in a comment is fine\n%s\n' "$rule" > "$work/mod/Planted.swift"
  if "$lint" "$work/mod" > /dev/null 2>&1; then fail "the import lint accepted: $rule"; else pass "the import lint refuses: $rule"; fi
done
rm -rf "$work/mod"; mkdir -p "$work/mod"
printf 'import SwiftUI\nimport AppKit\nimport Foundation\nimport ProfileCore\nimport AddressPrivacy\nimport MenuRows\n// UserDefaults in a comment is fine\nlet ok = 1\n' > "$work/mod/Ok.swift"
if "$lint" "$work/mod" > /dev/null 2>&1; then pass "the import lint accepts the allowed imports"; else fail "the import lint refused the allowed imports"; fi

rm -rf "$work"
[ "$fails" = 0 ] && echo "uiguard: all passed" || echo "uiguard: $fails FAILED"
exit "$fails"
