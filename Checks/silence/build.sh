# Sourced by Checks/*.sh (needs $repo): the check-only alert-sound silencer (Checks/silence/silence.c), linked into every
# check binary so no check can make the alert sound or flash the screen. Never part of the app.
#   build_silence OUT     builds OUT/libqcsilence.dylib when it is missing or older than its source or this file
#   silence_link OUT      prints the swiftc flags that link it as a needed library (loaded at launch, where dyld
#                         interposing applies), one per line
# Suites share OUT, and one may be running on the library while another builds: the new one is built under its own
# temporary name and renamed into place (atomic; a running program keeps the file it loaded), and only when needed.
build_silence() {
  local dst="$1/libqcsilence.dylib" src="$repo/Checks/silence/silence.c" tmp
  if [ -f "$dst" ] && [ "$dst" -nt "$src" ] && [ "$dst" -nt "$repo/Checks/silence/build.sh" ]; then return 0; fi
  tmp="$(mktemp "$1/libqcsilence.XXXXXX")" || return 1
  if clang -dynamiclib -arch arm64 -mmacosx-version-min=13.0 -Wall -Wextra -Werror -o "$tmp" \
       -install_name @executable_path/libqcsilence.dylib "$src" \
       -framework AudioToolbox -framework CoreFoundation -framework CoreGraphics -lobjc; then
    mv -f "$tmp" "$dst"
  else
    rm -f "$tmp"; return 1
  fi
}
silence_link() { printf '%s\n' "-L$1" -Xlinker -needed-lqcsilence; }
