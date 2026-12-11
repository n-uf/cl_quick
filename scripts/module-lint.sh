#!/usr/bin/env bash
# The import lint of cl_quick's own modules: a short grep over <dir>/*.swift (comments cut off), run by build_module
# (scripts/modules.sh) before the module compiles. Fails with a plain message naming file, line and the rule. Comments and
# string literals are not read (scripts/swift-scan.awk empties them first), so a word in a comment or a string is no violation.
#   scripts/module-lint.sh <dir> [ui|speech]       (ui is the default)
#
# ui (Modules/quick_ui): a module that only draws takes values and closures; it reaches no app state, no file, no process,
# no other window.
#   May import: SwiftUI, AppKit, Foundation, the vendored cl_ui (the look), cl_speech (its plain value types), and the vendored
#   ProfileCore, AddressPrivacy and MenuRows.
#   Must not contain: import Runs, import ClaudeAuth, UserDefaults, @AppStorage, @SceneStorage, FileManager, Process,
#   NSWorkspace, NSApp, DistributedNotificationCenter, NSOpenPanel, NSSavePanel, DispatchQueue.global, or .shared; and no
#   use of cl_speech's engines (QCTranscriberRun, QCVoice.*, QCAppleVoice, QCVoiceSystem, QCVoiceRecognizing, QCVoiceSpeaking,
#   QCDictationWatch, QCDictation.*, AVAudioEngine, AVSpeechSynthesizer, SpeechAnalyzer, SpeechTranscriber, startDictation,
#   stopDictation): the UI imports cl_speech for its plain value types only, and the app starts and stops engines. The
#   AppKit singletons that are pure UI (NSFontManager.shared, NSColorPanel.shared) are allowed; so is the kit's BlurredAddress,
#   which uses AddressPrivacy.shared inside the kit: name it, never `.shared`.
#
# speech (Modules/cl_speech): the speech engines, listen and speak, with no UI and no app state: the app tells them which engine
# and which language to use.
#   May import: Foundation, AVFoundation, Speech, NaturalLanguage.
#   Must not contain: an import of anything else (SwiftUI, AppKit, cl_ui, quick_ui, Runs, ClaudeAuth, ...), UserDefaults,
#   @AppStorage, @SceneStorage, a write of a preference (CFPreferencesSet, kCFPreferencesCurrentApplication: reading another
#   domain's flag with CFPreferencesCopyAppValue is fine), a process or a network session (Process, URLSession), or a file for
#   audio or text (audio stays in memory: AVAudioFile, AVAssetWriter, AVAssetExportSession, FileManager, FileHandle,
#   NSTemporaryDirectory, .write(, writeToFile, URL(fileURLWithPath).
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
dir="${1:?usage: module-lint.sh <dir> [ui|speech]}"
kind="${2:-ui}"
case "$kind" in
  ui)
    allowed='SwiftUI AppKit Foundation cl_ui cl_speech ProfileCore AddressPrivacy MenuRows'
    banned='import (Runs|ClaudeAuth)\b|UserDefaults|@AppStorage|@SceneStorage|FileManager|\bProcess\b|NSWorkspace|\bNSApp\b|DistributedNotificationCenter|NSOpenPanel|NSSavePanel|DispatchQueue\.global|\.shared\b|\bQCTranscriberRun\b|\bQCVoice\.|\bQCAppleVoice\b|\bQCVoiceSystem\b|\bQCVoiceRecognizing\b|\bQCVoiceSpeaking\b|\bQCDictationWatch\b|\bQCDictation\.|\bAVAudioEngine\b|\bAVSpeechSynthesizer\b|\bSpeechAnalyzer\b|\bSpeechTranscriber\b|startDictation|stopDictation'
    why="It draws from values and closures only; the app passes in what it shows. cl_speech's plain value types are fine here, its engines are the app's to start and stop." ;;
  speech)
    allowed='Foundation AVFoundation Speech NaturalLanguage'
    banned='UserDefaults|@AppStorage|@SceneStorage|AVAudioFile|AVAssetWriter|AVAssetExportSession|FileManager|FileHandle|NSTemporaryDirectory|CFPreferencesSet|kCFPreferencesCurrentApplication|\bProcess\b|URLSession|\.write\(|writeToFile|URL\(fileURLWithPath'
    why="It has no UI, no app state and no file: the app tells it which engine and language to use, and audio stays in memory." ;;
  *) echo "module-lint.sh: unknown kind $kind (ui or speech)" >&2; exit 2 ;;
esac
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
      echo "module lint: $f:$n uses something this module must not reach (${line//[[:space:]]/ }). $why"
      fail=1
    fi
  done < <(awk -v mode=clean -f "$here/swift-scan.awk" "$f" | awk '{ print NR "\t" $0 }')
done
exit "$fail"
