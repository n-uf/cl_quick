#!/usr/bin/env bash
# The panel's checks (a move never changes the size; fit() stays out during a move or a live resize): the whole app but its
# main.swift, and Checks/panel/main.swift in its place. No mouse, no event posting, nothing outside build/ written.
#   Checks/panel.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/home.sh"                     # the suite's binary runs in a throwaway home, sample data only
"$repo/scripts/ui-guard.sh"           # new UI goes in Modules/quick_ui/, not Sources/ (the baseline is scripts/ui-legacy.txt)
# ⌘↩ (Allow) and ⌘⌫ (Deny) belong to the Waiting list while it has the keyboard (Modules/quick_ui/WaitingKeys.swift): nothing in
# Sources/ binds the Return or Delete key (the only hit allowed is the shortcut recorder's name table, Shortcut.swift), so the chat
# can't answer the same chord (comments cut off).
if for f in "$repo"/Sources/*.swift; do [ "$(basename "$f")" = Shortcut.swift ] || sed -e 's://.*$::' "$f" | grep -nE 'kVK_Return|kVK_Delete|kVK_ANSI_KeypadEnter|keyCode == (36|51|76)\b|case (36|51|76)[,:]' | sed "s|^|$(basename "$f"):|"; done | grep .; then
  echo "FAIL waiting keys lint: Sources/ binds the Return or Delete key (the lines above); ⌘↩ and ⌘⌫ are the Waiting list's"
  exit 1
fi
# Voice input keeps audio and text in memory only (Incognito): the speech module (Modules/cl_speech/) and Sources/Voice.swift and
# VoiceInsert.swift name no file, no audio file or writer, no temporary folder (comments cut off).
voice_files=("$repo"/Modules/cl_speech/*.swift "$repo/Sources/Voice.swift" "$repo/Sources/VoiceInsert.swift")
voice_scan() {   # voice_scan EXTENDED-REGEX: the matching lines of the voice files, comments cut off, as file:line:text
  local f; for f in "${voice_files[@]}"; do sed -e 's://.*$::' "$f" | { grep -nE "$1" || true; } | sed "s|^|$(basename "$f"):|"; done
}
voice_hits="$(voice_scan 'AVAudioFile|AVAssetWriter|AVAssetExportSession|FileHandle|FileManager|NSTemporaryDirectory|createFile|\.write\(|writeToFile|URL\(fileURLWithPath|outputFileURL|SFSpeechURLRecognitionRequest')"
if [ -n "$voice_hits" ]; then
  echo "$voice_hits"
  echo "FAIL voice lint: the voice code (Modules/cl_speech, Sources/Voice.swift) touches a file (the lines above): audio and text stay in memory"
  exit 1
fi
# The voice engine is chosen in Settings ▸ Speech ▸ Voice input, never by a hidden defaults key: no `voiceEngine` key name, no
# `defaults write` advice, and no UserDefaults in the speech module or Voice.swift (comments cut off).
if grep -rnE '"voiceEngine"|forKey: *"voice|defaults write' "$repo/Sources" "$repo/Modules" \
   || { voice_hits="$(voice_scan 'UserDefaults')"; [ -n "$voice_hits" ] && echo "$voice_hits"; }; then
  echo "FAIL voice lint: a defaults key or a defaults command for voice input (the lines above); it is a Settings row"
  exit 1
fi
# …and so does the voice part of Sources/Chat.swift (from `dictate(_ on:` to `dictationEntered`: the engine choice, the run's
# wiring, the fallback)
if awk '/func dictate\(_ on: Bool/ { on = 1 } /func dictationEntered/ { on = 0 } on' "$repo/Sources/Chat.swift" | sed -e 's://.*$::' \
    | grep -nE 'AVAudioFile|AVAssetWriter|AVAssetExportSession|FileHandle|FileManager|NSTemporaryDirectory|createFile|\.write\(|writeToFile|URL\(fileURLWithPath|outputFileURL|SFSpeechURLRecognitionRequest'; then
  echo "FAIL voice lint: the voice part of Sources/Chat.swift touches a file (the lines above): audio and text stay in memory"
  exit 1
fi
. "$repo/scripts/modules.sh"          # the shared modules the app imports (ClaudeAuth and below), built first
build_modules "$out/modules-panel" -Onone -enable-testing
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules-panel")
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
sources=()
for f in "$repo"/Sources/*.swift; do [ "$(basename "$f")" = main.swift ] || sources+=("$f"); done
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/panel" "${sources[@]}" "$here/quiet.swift" "$here/panel/inline.swift" "$here/panel/toolsa.swift" "$here/panel/pictureviewer.swift" "$here/panel/sendqueue.swift" "$here/panel/keychat.swift" "$here/panel/attachrow.swift" "$here/panel/anchorchips.swift" "$here/panel/voicechecks.swift" "$here/panel/langchecks.swift" "$here/panel/holdchecks.swift" "$here/panel/waiting.swift" "$here/panel/waitingask.swift" "$here/panel/waitinglogic.swift" "$here/panel/listfit.swift" "$here/panel/appsessionchecks.swift" "$here/home.swift" "$here/homeapp.swift" "$here/panel/main.swift" "${link[@]}" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework WebKit
chmod +x "$here/stub-claude"
check_home "$out/panel"
# sample files where the app keeps its own: a settings file with every setting at its default (the suite saves its sample
# profile itself, and compares the support folder's listing before and after)
support="$CHECK_HOME/Library/Application Support/cl_quick"
mkdir -p "$support"
printf '{}\n' > "$support/settings.json"
check_run "$out/panel" QC_STUB_PATH="$here/stub-claude" QC_SAMPLE_DIR="$CHECK_HOME/sample-claude"
