#!/usr/bin/env bash
# Diagnostics (Settings ▸ General ▸ App ▸ Diagnostics…; Sources/Doctor.swift): what cl_quick finds out about itself, in good order and with
# everything wrong that can be, that a look changes nothing on the disk, and that the report that can be sent holds no token, address, id,
# name, path or word of a chat. The whole app but its main.swift, and Checks/doctor/main.swift in its place. No window on any screen, no real
# `claude`, no account: sample names and example.com addresses in a throwaway home under build/ (Checks/home.sh), whose sandbox closes the
# Keychain.
#   Checks/doctor.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
out="$repo/build/checks"
mkdir -p "$out"
. "$here/home.sh"                     # the suite's binary runs in a throwaway home, sample data only
. "$repo/scripts/modules.sh"          # the shared modules the app imports (ClaudeAuth and below), built first
build_modules "$out/modules-doctor" -Onone -enable-testing
link=(); while IFS= read -r f; do link+=("$f"); done < <(modules_link "$out/modules-doctor")
. "$here/silence/build.sh"            # the alert-sound silencer every check binary links (Checks/silence/silence.c)
build_silence "$out"
while IFS= read -r f; do link+=("$f"); done < <(silence_link "$out")
sources=()
for f in "$repo"/Sources/*.swift; do [ "$(basename "$f")" = main.swift ] || sources+=("$f"); done
swiftc -swift-version 5 -target arm64-apple-macos13.0 -o "$out/doctor" "${sources[@]}" "$here/quiet.swift" "$here/home.swift" "$here/homeapp.swift" "$here/doctor/main.swift" "${link[@]}" \
  -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework WebKit
check_home "$out/doctor"
check_run "$out/doctor" QC_DOCTOR_SOURCE="$repo/Sources/Doctor.swift"
