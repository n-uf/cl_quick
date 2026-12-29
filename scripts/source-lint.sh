#!/usr/bin/env bash
# What the app's own sources may not say, read as text (comments cut off), in a second and with no compiler, on macOS and Linux:
#   waiting keys   nothing in Sources/ binds the Return or Delete key
#   voice          the voice code touches no file, and its engine is never picked by a defaults key
#   sign-in        nothing names agent-usage's calls that take a sign-in's token
#   network        nothing uses Foundation's shared or default URL session, or the shared URL cache
# Run by Checks/panel.sh before it compiles and by scripts/static-checks.sh.
#   scripts/source-lint.sh [ROOT]        (ROOT: another tree than this repo, for a planted copy)
set -euo pipefail
repo="$(cd "${1:-"$(dirname "$0")/.."}" && pwd)"
status=0
fail() { echo "FAIL $*"; status=1; }
# scan REGEX FILE...: the matching lines of the files, comments cut off, as file:line:text (nothing found is no error)
scan() {
  local regex="$1" f; shift
  for f in "$@"; do sed -e 's://.*$::' "$f" | { grep -nE "$regex" || true; } | sed "s|^|${f##*/}:|"; done
}
# none REGEX WORDS FILE...: fails, with the lines and the words, when any file matches; and when there is no file to read
none() {
  local regex="$1" words="$2" hits f; shift 2
  for f in "$@"; do [ -f "$f" ] || { fail "$words (no $f to read)"; return 0; }; done
  hits="$(scan "$regex" "$@")"
  [ -z "$hits" ] || { printf '%s\n' "$hits"; fail "$words"; }
}

# ⌘↩ (Allow) and ⌘⌫ (Deny) belong to the Waiting list while it has the keyboard (Modules/quick_ui/WaitingKeys.swift): nothing in
# Sources/ binds the Return or Delete key (the only hit allowed is the shortcut recorder's name table, Shortcut.swift), so the chat
# can't answer the same chord.
sources=()
for f in "$repo"/Sources/*.swift; do [ "${f##*/}" = Shortcut.swift ] || sources+=("$f"); done
none 'kVK_Return|kVK_Delete|kVK_ANSI_KeypadEnter|keyCode == (36|51|76)([^0-9]|$)|case (36|51|76)[,:]' \
  "waiting keys lint: Sources/ binds the Return or Delete key (the lines above); ⌘↩ and ⌘⌫ are the Waiting list's" "${sources[@]}"

# Voice input keeps audio and text in memory only (Incognito): the speech module (Modules/cl_speech/) and Sources/Voice.swift and
# VoiceInsert.swift name no file, no audio file or writer, no temporary folder…
files='AVAudioFile|AVAssetWriter|AVAssetExportSession|FileHandle|FileManager|NSTemporaryDirectory|createFile|\.write\(|writeToFile|URL\(fileURLWithPath|outputFileURL|SFSpeechURLRecognitionRequest'
voice=("$repo"/Modules/cl_speech/*.swift "$repo/Sources/Voice.swift" "$repo/Sources/VoiceInsert.swift")
none "$files" "voice lint: the voice code (Modules/cl_speech, Sources/Voice.swift) touches a file (the lines above): audio and text stay in memory" "${voice[@]}"
# …and neither does the voice part of Sources/Chat.swift (from `dictate(_ on:` to `dictationEntered`: the engine choice, the run's
# wiring, the fallback)
part="$(awk '/func dictate\(_ on: Bool/ { on = 1 } /func dictationEntered/ { on = 0 } on' "$repo/Sources/Chat.swift" | sed -e 's://.*$::')"
if [ -z "$part" ]; then fail "voice lint: Sources/Chat.swift has no dictate(_ on:) … dictationEntered to read"
elif grep -nE "$files" <<<"$part"; then fail "voice lint: the voice part of Sources/Chat.swift touches a file (the lines above): audio and text stay in memory"; fi
# The voice engine is chosen in Settings ▸ Speech ▸ Voice input, never by a hidden defaults key: no `voiceEngine` key name, no
# `defaults write` advice (comments too), and no UserDefaults in the speech module or Voice.swift.
defaults="voice lint: a defaults key or a defaults command for voice input (the lines above); it is a Settings row"
if grep -rnE '"voiceEngine"|forKey: *"voice|defaults write' "$repo/Sources" "$repo/Modules"; then fail "$defaults"; fi
none 'UserDefaults' "$defaults" "${voice[@]}"

# A sign-in is Claude Code's alone: agent-usage's calls that read usage with one, and the types that hand a token over, are never
# named (Checks/signin.sh has the whole lint, the Keychain's too; scripts/check-binary.sh looks at the program itself).
every=("$repo"/Sources/*.swift "$repo"/Modules/*/*.swift "$repo"/PlugIns/*/*.swift "$repo"/Tools/*/*.swift)
none 'au_claude_read|au_credential_provide|AuCredential|AuHost|AuHttp|AgentUsageDirect' "sign-in lint: a call, a type or a module of agent-usage's that takes a sign-in's token is named (the lines above)" "${every[@]}"

# The network goes through cl_kit's SafeNet, whose sessions are ephemeral and keep nothing: Foundation's shared and default
# sessions and its shared cache write requests, with their headers, to the disk. (The one place that turns that cache off is
# SafeNet's own, in Vendor/.)
none 'URLSession\.shared|URLSessionConfiguration\.default|URLCache\.shared' "network lint: the shared or default URL session or the shared URL cache is used (the lines above): go through SafeNet" "${every[@]}"

[ "$status" = 0 ] && echo "source lint: ok (waiting keys, voice, sign-in, network; ${#every[@]} files)"
exit "$status"
