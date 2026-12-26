#!/usr/bin/env bash
# The sign-in's checks: ClaudeAuth's ClaudeSignIn (cl_kit's Auth/ClaudeSignIn.swift, vendored) as cl_quick builds it, and cl_quick's switch on
# it, against a stand-in Terminal and a stand-in `claude auth login` (Checks/signin/bin/claude): each outcome, a wrong account
# by id and by address and organisation, stop and a second start ending the login, the lock and the process guard, a folder
# that isn't ready, cl_quick's own word (a short claude's `initialize`). First, the Keychain lint: nothing cl_quick compiles
# can read the Keychain (no Keychain reader, no `security`, no Security framework), in the sources (what the app ships: cl_quick's
# own Sources, including what moved in from the kit, and every file of the vendored kit's modules, which since 26.11.10 holds
# no Keychain reader at all; the lint is proved on probe files too) and in the app built (./build.sh --no-install first, for the app's part). The whole app but its main.swift, and Checks/signin/main.swift in its
# place. No window, no real Terminal or claude, nothing outside build/ written; only its own processes are signalled.
#   Checks/signin.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/home.sh"                     # the suite's binary runs in a throwaway home, sample data only
. "$repo/scripts/modules.sh"

# ── the Keychain lint ──
lint=0; lintn=0
fail() { echo "FAIL keychain lint: $*"; lint=1; }
# since cl_kit 26.11.10 the kit has no Keychain reader and no desktop-session reader left to leave out (Auth/Keychain.swift
# and Auth/DiscoveryApp.swift went to cl_audit), so nothing is excluded: the lint reads every file of every module. The
# kit's own seam stays closed: its real tools carry no stored sign-in reader (`stored: nil`), and the kit builds with no mode
lintn=$((lintn + 1))
grep -qF 'AuthTools(stored: nil' "$modules_kit/Auth/Authenticator.swift" \
  || fail "the vendored kit's real tools (AuthTools.system) may carry a stored sign-in reader"
lintn=$((lintn + 1))
for gone in Auth/Keychain.swift Auth/DiscoveryApp.swift; do
  [ -e "$modules_kit/$gone" ] && fail "the vendored kit holds $gone (it went to cl_audit in 26.11.10)"
done
# What no compiled file may hold, as plain text (grep -F): the Keychain's names and calls, then the places a sign-in's token
# is kept or named (the credentials file, its fields). There is no exception: the token parser (Core/Login.swift) left the
# kit in 26.11.11 (it is cl_audit's now). The kit's deny-list of variables it strips from a run's environment
# (Run/Environment.swift: ANTHROPIC_API_KEY, CLAUDE_CODE_OAUTH_TOKEN…) names tokens only to remove them, so the variable
# names are not in this list.
keychain_names=('KeychainSignIn' '/usr/bin/security' 'find-generic-password' 'SecItem' 'SecKeychain' 'kSecClass' 'import Security')
token_names=('credentials.json' 'claudeAiOauth' 'accessToken' 'access_token' 'refreshToken' 'refresh_token'
             # agent-usage's one call that reads usage with a sign-in, and the callback types that would hand it one
             'au_claude_read' 'au_credential_provide' 'AuCredential' 'AuHost' 'AuHttp')
# The one exception (the API key, 2026-12): Sources/APIKeyStore.swift may touch the Keychain, for cl_quick's own entry and
# nothing else: a generic password with the service "cl_quick API key", one per profile, found by its exact service and account.
# It may name the five calls below and must name that service; it may not hold the security tool, a search of the Keychain
# (kSecMatchLimitAll, SecKeychain…), another kind of item, another service, Claude Code's own item or any token's name. Every
# other file keeps the full lint above (no Keychain name at all), so a second file that imports Security fails it.
keychain_file=APIKeyStore.swift
keychain_service='cl_quick API key'
keychain_allowed=('import Security' 'SecItemAdd' 'SecItemCopyMatching' 'SecItemUpdate' 'SecItemDelete' 'kSecClassGenericPassword')
keychain_forbidden=('KeychainSignIn' '/usr/bin/security' 'find-generic-password' 'SecKeychain' 'kSecMatchLimitAll' 'Claude Code-credentials')
# the allowed file's part of the lint (a function too: the probes below run it on altered copies)
lint_keychain_file() {
  local f="$1" args=() p hit bad body total inside code
  grep -qF "static let service = \"$keychain_service\"" "$f" || fail "$f doesn't name its one service, \"$keychain_service\""
  for p in "${keychain_forbidden[@]}" "${token_names[@]}"; do args+=(-e "$p"); done
  hit="$(grep -n -F "${args[@]}" "$f" | head -3 || true)"
  [ -z "$hit" ] || fail "$f holds what even the Keychain file may not: $hit"
  # only the four calls and the generic password class; no other kind of item (internet password, key, certificate, identity)
  bad="$(grep -o -w -E 'SecItem[A-Za-z]*' "$f" | grep -v -x -E 'SecItemAdd|SecItemCopyMatching|SecItemUpdate|SecItemDelete' | head -3 || true)"
  [ -z "$bad" ] || fail "$f calls a Keychain function beyond the four it may: $bad"
  bad="$(grep -o -w -E 'kSecClass[A-Za-z]*' "$f" | grep -v -x -E 'kSecClass|kSecClassGenericPassword' | head -3 || true)"
  [ -z "$bad" ] || fail "$f asks for another kind of Keychain item: $bad"
  # the service is only ever its constant: no other service named in a query
  bad="$(grep -n 'kSecAttrService' "$f" | grep -v -F 'kSecAttrService as String: Self.service' | head -3 || true)"
  [ -z "$bad" ] || fail "$f asks for a service other than its own: $bad"
  # one place makes a query: item(_:). Exactly one kSecClass key, one generic password class and one kSecAttrService in the whole
  # file, all inside item(_:), so no query is made without its class and its one service
  body="$(awk '/func item\(/ { on = 1 } on { print } on && /^    }/ { exit }' "$f")"
  [ -n "$body" ] || fail "$f has no item(_:), the one place a query is made"
  for p in kSecClass kSecClassGenericPassword kSecAttrService; do
    total="$(grep -o -w "$p" "$f" | wc -l | tr -d ' ')"; inside="$(printf '%s\n' "$body" | grep -o -w "$p" | wc -l | tr -d ' ')"
    [ "$total" = 1 ] && [ "$inside" = 1 ] || fail "$f names $p $total times ($inside in item(_:)): exactly once, inside item(_:)"
  done
  # a match limit is only ever "one", the one line that sets it
  bad="$(grep -n -w -E 'kSecMatchLimit[A-Za-z]*' "$f" | grep -v -E '^[0-9]+: *q\[kSecMatchLimit as String\] = kSecMatchLimitOne$' | head -3 || true)"
  [ -z "$bad" ] || fail "$f sets a match limit other than kSecMatchLimitOne: $bad"
  # every call takes a query made by item(_:) (the update's changes aside): item(profile) itself, or q and new, which start from it
  bad="$(grep -n -E 'SecItem(Add|CopyMatching|Update|Delete)\(' "$f" | grep -v -E 'SecItem(Add|CopyMatching|Update|Delete)\((item\(profile\)|q|new) as CFDictionary' | head -3 || true)"
  [ -z "$bad" ] || fail "$f calls the Keychain with a query that doesn't come from item(profile): $bad"
  bad="$(grep -n -E '(var|let) (q|new)\b' "$f" | grep -v -E '= item\(profile\)$' | head -3 || true)"
  [ -z "$bad" ] || fail "$f makes the query q or new from something other than item(profile): $bad"
  [ "$(grep -c -E 'SecItem(Add|CopyMatching|Update|Delete)\(' "$f" || true)" -ge 1 ] || fail "$f makes no Keychain call (the lint has nothing to read)"
  # a query is only ever item(profile) with constants added by subscript: never reassigned (q = q.filter {…} could drop its
  # class, service or limit after every line above has been satisfied), never changed by a method (filter, merge, removeValue,
  # removeAll…), and never keyed by a string literal (a key's name written out is not one of the kSec constants checked above)
  code="$(grep -v -E '^[[:space:]]*//' "$f" || true)"
  bad="$(printf '%s\n' "$code" | grep -n -E '^[[:space:]]*(q|new)[[:space:]]*=' | head -3 || true)"
  [ -z "$bad" ] || fail "$f reassigns the query q or new (only item(profile) and subscripts may make it): $bad"
  bad="$(printf '%s\n' "$code" | grep -n -E '(^|[^A-Za-z0-9_])(q|new)\.[A-Za-z]' | head -3 || true)"
  [ -z "$bad" ] || fail "$f changes the query q or new by a method (filter, merge, removeValue…): $bad"
  bad="$(printf '%s\n' "$code" | grep -n -E '"[A-Za-z_]+"' | head -3 || true)"
  [ -z "$bad" ] || fail "$f writes a Keychain key's name as a string literal (only the kSec constants name them): $bad"
  return 0
}
# one file's part of the lint (a function, so the self-checks below can run it on probe files); `allowed`: it is the one file
# that may touch the Keychain (only the real Sources/APIKeyStore.swift, or the probes that stand in for it)
lint_file() {
  local f="$1" allowed="${2:-}" args=() p hit
  [ "$(basename "$f")" = Keychain.swift ] && fail "$f is compiled into cl_quick"
  [ "$(basename "$f")" = DiscoveryApp.swift ] && fail "$f is compiled into cl_quick"
  if [ "$allowed" = allowed ]; then
    lint_keychain_file "$f"
    return 0
  fi
  for p in "${keychain_names[@]}"; do args+=(-e "$p"); done
  hit="$(grep -n -F "${args[@]}" "$f" | head -3 || true)"
  [ -z "$hit" ] || fail "$f names the Keychain: $hit"
  args=(); for p in "${token_names[@]}"; do args+=(-e "$p"); done
  hit="$(grep -n -F "${args[@]}" "$f" | head -3 || true)"
  [ -z "$hit" ] || fail "$f names where a sign-in's token is kept: $hit"
  return 0
}
compiled=("$repo"/Sources/*.swift)
# every module must yield files: an empty listing would lint nothing
for m in "${kit_folders[@]}"; do
  lintn=$((lintn + 1))
  n=0
  while IFS= read -r f; do compiled+=("$f"); n=$((n + 1)); done < <(module_sources $m)
  [ "$n" -gt 0 ] || fail "the vendored kit's $m yields no source files (the lint would read nothing of it)"
done
# the app's own modules and the vendored cl_ui are compiled into it too (the UI module, the voice module, the look): the same
# lint, with no exception, so a second Security importer can't hide there
for m in "$repo"/Modules/*/; do          # every module there is (a new one is read without a line here)
  m="${m%/}"
  lintn=$((lintn + 1))
  n=0
  for f in "$m"/*.swift; do [ -e "$f" ] || continue; compiled+=("$f"); n=$((n + 1)); done
  [ "$n" -gt 0 ] || fail "$m yields no source files (the lint would read nothing of it)"
done
# …and the lint reads every Swift file under Modules/, whatever its depth (a module with a subfolder, a file the glob missed)
lintn=$((lintn + 1))
modules_seen=0
while IFS= read -r f; do
  modules_seen=$((modules_seen + 1))
  case " ${compiled[*]} " in *" $f "*) ;; *) fail "the lint doesn't read $f (it is under Modules/)";; esac
done < <(find "$repo/Modules" -name '*.swift' -type f | LC_ALL=C sort)
[ "$modules_seen" -ge 2 ] || fail "Modules/ yields too few Swift files ($modules_seen): the lint would read nothing of them"
# the preview's plug-in runs in the app's process: the same lint, with no exception
lintn=$((lintn + 1))
n=0
while IFS= read -r f; do compiled+=("$f"); n=$((n + 1)); done < <(find "$repo/PlugIns" -name '*.swift' -type f | LC_ALL=C sort)
[ "$n" -gt 0 ] || fail "PlugIns/ yields no Swift files (the lint would read nothing of them)"
lintn=$((lintn + 1))
n=0
while IFS= read -r f; do compiled+=("$f"); n=$((n + 1)); done < <(ui_sources)
[ "$n" -gt 0 ] || fail "the vendored cl_ui yields no source files (the lint would read nothing of it)"
# and every Swift file of the checks themselves, with no exception: no check can import Security or call a Keychain function
# (every check uses the in-memory stand-in), whatever folder under Checks/ it is in; nor can a picture (Tools/render/)
lintn=$((lintn + 1))
n=0
while IFS= read -r f; do compiled+=("$f"); n=$((n + 1)); done < <(find "$here" "$repo/Tools" -name '*.swift' -type f | LC_ALL=C sort)
[ "$n" -gt 0 ] || fail "Checks/ and Tools/ yield no Swift files (the lint would read nothing of them)"
for f in "$repo/Tools/render/main.swift" "$here/apikeychecks.swift" "$here/main.swift" "$here/signin/main.swift" "$here/panel/keychat.swift" "$here/instructions/main.swift"; do
  lintn=$((lintn + 1))
  case " ${compiled[*]} " in *" $f "*) ;; *) fail "the lint doesn't read $f (a check could name the Keychain there)";; esac
done
keychain_seen=0
for f in "${compiled[@]}"; do
  lintn=$((lintn + 1))
  if [ "$f" = "$repo/Sources/$keychain_file" ]; then keychain_seen=1; lint_file "$f" allowed; else lint_file "$f"; fi
done
lintn=$((lintn + 1))
[ "$keychain_seen" = 1 ] || fail "Sources/$keychain_file (the one file that may touch the Keychain) is not among the compiled files"
# only that file and main.swift (which installs it for the app) name its class: no check and no other file reaches it
lintn=$((lintn + 1))
hit="$(grep -l -F 'KeychainAPIKeyStore' "$repo"/Sources/*.swift "$here"/*.swift "$here"/*/*.swift 2>/dev/null | grep -v -E "/(Sources/$keychain_file|Sources/main.swift)\$" || true)"
[ -z "$hit" ] || fail "KeychainAPIKeyStore is named outside APIKeyStore.swift and main.swift (a check must never reach the real Keychain): $hit"
# agent-usage's library, built elsewhere, is linked in: the app reaches it through cl_kit's AgentUsageExchange alone, never by itself and
# never through AgentUsageDirect, which reads with a token; one file of the app makes an exchange; and nothing in the library reaches the
# Keychain (no Security call left to link, the security tool not named)
usage_reached() { grep -n -E '^[^/]*import +(struct +|enum +|class +|func +)?(C?AgentUsage(V2|Direct)?)([^A-Za-z]|$)' "$@" || true; }
lintn=$((lintn + 2))
hit="$(usage_reached "$repo"/Sources/*.swift "$repo"/Modules/*/*.swift "$repo"/Tools/*/*.swift | head -3)"
[ -z "$hit" ] || fail "agent-usage's library is reached past cl_kit's AgentUsageExchange: $hit"
makes_exchange() { grep -l -E '(^|[^A-Za-z0-9_])UsageExchange\(' "$@" || true; }
hit="$(makes_exchange "$repo"/Sources/*.swift "$repo"/Modules/*/*.swift | grep -v '/Sources/SharedUsage.swift$' || true)"
[ -z "$hit" ] || fail "a file beside Sources/SharedUsage.swift makes an exchange: $hit"
lintn=$((lintn + 1))
[ ! -e "$repo/build/modules/libAgentUsageDirect.a" ] || fail "build/modules holds AgentUsageDirect, which reads with a token"
usage_ready || fail "agent-usage's library isn't there"
usage_symbols="$(nm --no-llvm-bc "$usage_dir/libagent_usage.a" 2>/dev/null || true)"
lintn=$((lintn + 2))
grep -q '_au_v2_peek' <<<"$usage_symbols" || fail "no symbols read from agent-usage's library (the lint would read nothing of it)"
hit="$(grep -E '_Sec(Item|Keychain)|_kSec' <<<"$usage_symbols" | head -3 || true)"
[ -z "$hit" ] || fail "agent-usage's library calls the Keychain: $hit"
lintn=$((lintn + 1))
hit="$(strings -a "$usage_dir/libagent_usage.a" | grep -F -e /usr/bin/security -e find-generic-password | head -3 || true)"
[ -z "$hit" ] || fail "agent-usage's library names the security tool: $hit"
# the lint still fails on each of its patterns: one probe file (a neutral name) per pattern, holding that pattern alone; and
# on the old reader's file names (the kit no longer has Keychain.swift or DiscoveryApp.swift)
probe="$out/lint-probe"; rm -rf "$probe"; mkdir -p "$probe"
printf 'import Foundation\n' > "$probe/Keychain.swift"
printf 'import Foundation\n' > "$probe/DiscoveryApp.swift"
for p in 'import AgentUsage' 'import CAgentUsageV2' 'import AgentUsageDirect' '@_exported import CAgentUsageDirect' 'internal import AgentUsageDirect'; do
  lintn=$((lintn + 1))
  printf '%s\n' "$p" > "$probe/usage.swift"
  [ -n "$(usage_reached "$probe/usage.swift")" ] || fail "the lint would not catch '$p'"
done
printf 'import AgentUsageExchange\n// import AgentUsageDirect\n' > "$probe/usage.swift"
lintn=$((lintn + 1))
[ -z "$(usage_reached "$probe/usage.swift")" ] || fail "the lint takes AgentUsageExchange for what is under it"
# an exchange made at the very start of a line, or after anything that isn't part of a name; a longer name's end is none
for p in 'UsageExchange(folder: f)' 'let x = UsageExchange(folder: f)'; do
  lintn=$((lintn + 1))
  printf '%s\n' "$p" > "$probe/exchange.swift"
  [ -n "$(makes_exchange "$probe/exchange.swift")" ] || fail "the lint would not catch '$p'"
done
printf 'let x = MyUsageExchange(folder: f)\n' > "$probe/exchange.swift"
lintn=$((lintn + 1))
[ -z "$(makes_exchange "$probe/exchange.swift")" ] || fail "the lint takes MyUsageExchange( for UsageExchange("
for p in Keychain.swift DiscoveryApp.swift; do
  lintn=$((lintn + 1))
  if [ -z "$(lint_file "$probe/$p" 2>&1)" ]; then fail "the lint would not catch a $p compiled in"; fi
done
i=0
for p in "${keychain_names[@]}" "${token_names[@]}"; do
  i=$((i + 1))
  printf 'let x = "%s"\n' "$p" > "$probe/x$i.swift"
  lintn=$((lintn + 1))
  if [ -z "$(lint_file "$probe/x$i.swift" 2>&1)" ]; then fail "the lint would not catch '$p' alone in a file"; fi
done
# a probe with none of them passes (the probes fail for their pattern, not for being a probe)
printf 'let x = "nothing here"\n' > "$probe/clean.swift"
lintn=$((lintn + 1))
[ -z "$(lint_file "$probe/clean.swift" 2>&1)" ] || fail "the lint fails a file that holds none of its patterns"
# the one exception, proved the same way. The real file passes as the allowed file; the same text under any other claim (a
# second file) fails the full lint; and the allowed file, with one more line each, still fails for: another service, Claude
# Code's own item, a search of the whole Keychain, the security tool, the old Keychain API, another kind of item, another
# call, a token's name; and without its service it fails too
real="$repo/Sources/$keychain_file"
cp "$real" "$probe/APIKeyStore.swift"
lintn=$((lintn + 1))
[ -z "$(lint_file "$probe/APIKeyStore.swift" allowed 2>&1)" ] || fail "the lint fails the real Keychain file: $(lint_file "$probe/APIKeyStore.swift" allowed 2>&1 | head -2)"
cp "$real" "$probe/SecondFile.swift"
lintn=$((lintn + 1))
[ -n "$(lint_file "$probe/SecondFile.swift" 2>&1)" ] || fail "the lint would not catch a second file importing Security (the allowed file's text under another name)"
printf 'import Security\n' > "$probe/Second2.swift"
lintn=$((lintn + 1))
[ -n "$(lint_file "$probe/Second2.swift" 2>&1)" ] || fail "the lint would not catch a second file that only imports Security"
printf 'let x = SecItemCopyMatching\n' > "$probe/Second3.swift"
lintn=$((lintn + 1))
[ -n "$(lint_file "$probe/Second3.swift" 2>&1)" ] || fail "the lint would not catch a second file calling SecItemCopyMatching"
# (a probe of the allowed file: its text and one more line)
allowed_probe() { # name, extra line
  { cat "$real"; printf '\n%s\n' "$2"; } > "$probe/$1.swift"
  lintn=$((lintn + 1))
  [ -n "$(lint_file "$probe/$1.swift" allowed 2>&1)" ] || fail "the lint would not catch the allowed file: $3"
}
allowed_probe other-service 'let more = [kSecAttrService as String: "Some Other Tool"]' "reading another service"
allowed_probe claude-item 'let more = "Claude Code-credentials"' "naming Claude Code's own item"
allowed_probe match-all 'let more = [kSecMatchLimit as String: kSecMatchLimitAll]' "searching with kSecMatchLimitAll"
allowed_probe security-tool 'let more = "/usr/bin/security"' "naming the security tool"
allowed_probe find-password 'let more = "find-generic-password"' "naming find-generic-password"
allowed_probe old-api 'let more = SecKeychainCopyDefault' "using the old Keychain API"
allowed_probe internet-item 'let more = kSecClassInternetPassword' "asking for another kind of item"
allowed_probe other-call 'let more = SecItemCopyAll' "calling another Keychain function"
allowed_probe token-name 'let more = "claudeAiOauth"' "naming a sign-in's token"
# the reviewer's reproduction: a query that lists every generic password with a numeric match limit and no service
allowed_probe numeric-limit 'func grabAll() -> Int { let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecMatchLimit as String: 500, kSecReturnAttributes as String: true]; var out: CFTypeRef?; _ = SecItemCopyMatching(q as CFDictionary, &out); return 0 }' "a query with a numeric match limit and no service"
allowed_probe no-service-query 'func peek() { var q = [String: Any](); q[kSecReturnData as String] = true; var out: CFTypeRef?; _ = SecItemCopyMatching(q as CFDictionary, &out) }' "a query with no service"
allowed_probe account-only-query 'func peek2(_ p: String) { var out: CFTypeRef?; _ = SecItemCopyMatching([kSecAttrAccount as String: p] as CFDictionary, &out) }' "a query keyed only by account"
allowed_probe own-query-from-item 'func peek3() { var out: CFTypeRef?; let q = [kSecAttrAccount as String: "x"]; _ = SecItemCopyMatching(q as CFDictionary, &out) }' "a query that doesn't come from item(profile)"
allowed_probe second-class-key 'func peek4(_ p: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: p] }' "a second query beside item(_:)"
# the reviewer's second reproduction: the query is cut down after the lines above are satisfied (it keeps a class, a data flag and a limit)
allowed_probe filter-reassign '        q = q.filter { $0.key == "class" || $0.key == "r_Data" || $0.key == "m_Limit" }' "reassigning the query through a filter"
allowed_probe reassign-plain '        q = [:]' "reassigning the query"
allowed_probe new-reassign '    func edit() { var new = item("x"); new = new }' "reassigning a query"
allowed_probe merge-method 'func edit2() { var q = item("x"); q.merge(["svce": "Other"]) { a, _ in a } }' "changing the query by a method"
allowed_probe remove-method 'func edit3() { var q = item("x"); q.removeValue(forKey: "svce" as String) }' "removing a part of the query"
allowed_probe literal-key 'func edit4() { var q = item("x"); q["svce"] = "Other" }' "a key named by a string literal"
allowed_probe limit-all-var 'func peek5() -> [String: Any] { [kSecMatchLimit as String: kSecMatchLimitOne, kSecMatchLimit as String: 10] }' "a second match limit"
# a second Security importer in the app's own UI module (a file there is compiled into the app and linted like any other:
# the list of compiled files holds the UI module's, the voice module's and the vendored cl_ui's files)
for m in "$repo/Modules/quick_ui/APIKeyCard.swift" "$repo/Modules/cl_speech/Listen.swift" "$ui_root/Sources/CLUITokens/FaceTheme.swift" "$ui_root/Sources/CLUI/Theme.swift"; do
  lintn=$((lintn + 1))
  case " ${compiled[*]} " in *" $m "*) ;; *) fail "the lint doesn't read $m (the app compiles it)";; esac
done
printf 'import SwiftUI\nimport Security\n' > "$probe/quick_ui_second.swift"
lintn=$((lintn + 1))
[ -n "$(lint_file "$probe/quick_ui_second.swift" 2>&1)" ] || fail "the lint would not catch a second Security importer in Modules/quick_ui"
printf 'import Security\nimport Foundation\n' > "$probe/noservice.swift"
lintn=$((lintn + 1))
[ -n "$(lint_file "$probe/noservice.swift" allowed 2>&1)" ] || fail "the lint would not catch an allowed file with no service of its own"
rm -rf "$probe"
lintn=$((lintn + 1))
grep -q -- '-framework Security' "$repo/build.sh" && fail "build.sh links the Security framework"
lintn=$((lintn + 1))
grep -q 'build_modules "$out/modules" -O' "$repo/build.sh" || fail "build.sh doesn't build the modules through scripts/modules.sh (the vendored kit's own recipe)"
lintn=$((lintn + 1))
grep -n -E 'stored: *[A-Za-z]|\.stored *=|systemWithKeychain|KeychainSignInReader' "$repo"/Sources/*.swift >/dev/null && fail "cl_quick passes a stored sign-in reader"
app="$repo/build/cl_quick.app/Contents/MacOS/cl_quick"
if [ -x "$app" ]; then
  lintn=$((lintn + 3))
  # the Security framework is linked (the one file imports it) but only its four item calls are used
  extra="$(nm -u "$app" | grep -E '_Sec[A-Z]' | grep -v -E '_SecItem(Add|CopyMatching|Update|Delete)$' | head -3 || true)"
  [ -z "$extra" ] || fail "the app calls the Security API beyond its four item calls: $extra"
  nm -u "$app" | grep -q -E '_SecKeychain' && fail "the app calls the old Keychain API"
  strings "$app" | grep -q -E '/usr/bin/security|find-generic-password' && fail "the app holds the security tool's path or command"
else
  echo "note: no built app at $app (./build.sh --no-install): its part of the lint skipped"
fi
[ "$lint" = 0 ] && echo "keychain lint: $lintn/$lintn passed"

# ── the Terminal lint: this suite never touches Terminal's real preferences ──
# every ClaudeSignIn the suite makes is handed a stand-in for them (a sign-in sweeps Terminal's kept profiles at its start
# and its end; the real ones are only for the app)
made="$(grep -c 'ClaudeSignIn(' "$here/signin/main.swift" || true)"
handed="$(grep -c 'terminalProfiles: prefs.tool' "$here/signin/main.swift" || true)"
if [ "$made" != "$handed" ] || [ "$made" = 0 ]; then
  echo "FAIL terminal lint: $made ClaudeSignIn(...) in Checks/signin/main.swift, $handed with a stand-in for Terminal's preferences"
  lint=1
elif grep -n -E 'com\.apple\.Terminal|TerminalProfiles\.system|\.system\b.*terminalProfiles' "$here/signin/main.swift" | grep -v '^[0-9]*: *//' >/dev/null; then
  echo "FAIL terminal lint: Checks/signin/main.swift names Terminal's real preferences"
  lint=1
else
  echo "terminal lint: $made/$made sign-ins in the suite are handed Terminal-preferences stand-ins"
fi

# ── the suite ──
build_modules "$out/modules-signin" -Onone -enable-testing
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules-signin")
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
sources=()
for f in "$repo"/Sources/*.swift; do [ "$(basename "$f")" = main.swift ] || sources+=("$f"); done
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/signin" "${sources[@]}" "$here/quiet.swift" "$here/home.swift" "$here/homeapp.swift" "$here/signin/main.swift" "${link[@]}" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement
chmod +x "$here/signin/bin/claude" "$here/stub-claude"
# the ad-hoc stand-in for the environment branch (bash, a platform binary, shows the kernel no environment)
mkdir -p "$out/signin-adhoc"
clang -O0 -o "$out/signin-adhoc/claude" "$here/signin/adhoc.c"
status=0
check_home "$out/signin"
check_run "$out/signin" QC_SIGNIN_CLAUDE="$here/signin/bin/claude" QC_SIGNIN_ADHOC="$out/signin-adhoc/claude" QC_SIGNIN_WORK="$CHECK_HOME/signin-work" || status=$?
[ "$lint" = 0 ] || status=1
exit "$status"
