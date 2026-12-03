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
# one file's part of the lint (a function, so the self-checks below can run it on probe files)
lint_file() {
  local f="$1" args=() p hit
  [ "$(basename "$f")" = Keychain.swift ] && fail "$f is compiled into cl_quick"
  [ "$(basename "$f")" = DiscoveryApp.swift ] && fail "$f is compiled into cl_quick"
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
for f in "${compiled[@]}"; do
  lintn=$((lintn + 1))
  lint_file "$f"
done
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
  otool -L "$app" | grep -q 'Security.framework' && fail "the app links Security.framework"
  nm -u "$app" | grep -q -E '_Sec[A-Z]' && fail "the app calls the Security API: $(nm -u "$app" | grep -E '_Sec[A-Z]' | head -3)"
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
