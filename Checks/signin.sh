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
token_names=('credentials.json' 'claudeAiOauth' 'accessToken' 'access_token' 'refreshToken' 'refresh_token')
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
  local f="$1" args=() p hit bad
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
for m in Core Run Auth Privacy MenuRows; do
  lintn=$((lintn + 1))
  n=0
  while IFS= read -r f; do compiled+=("$f"); n=$((n + 1)); done < <(module_sources $m)
  [ "$n" -gt 0 ] || fail "the vendored kit's $m yields no source files (the lint would read nothing of it)"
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
# the lint still fails on each of its patterns: one probe file (a neutral name) per pattern, holding that pattern alone; and
# on the old reader's file names (the kit no longer has Keychain.swift or DiscoveryApp.swift)
probe="$out/lint-probe"; rm -rf "$probe"; mkdir -p "$probe"
printf 'import Foundation\n' > "$probe/Keychain.swift"
printf 'import Foundation\n' > "$probe/DiscoveryApp.swift"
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
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/signin" "${sources[@]}" "$here/signin/main.swift" "${link[@]}" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement
chmod +x "$here/signin/bin/claude" "$here/stub-claude"
# the ad-hoc stand-in for the environment branch (bash, a platform binary, shows the kernel no environment)
mkdir -p "$out/signin-adhoc"
clang -O0 -o "$out/signin-adhoc/claude" "$here/signin/adhoc.c"
status=0
QC_SIGNIN_CLAUDE="$here/signin/bin/claude" QC_SIGNIN_ADHOC="$out/signin-adhoc/claude" QC_SIGNIN_WORK="$out/signin-work" "$out/signin" || status=$?
[ "$lint" = 0 ] || status=1
exit "$status"
