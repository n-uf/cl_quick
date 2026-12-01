# Sourced by Checks/*.sh (needs $repo): the check-only alert-sound silencer (Checks/silence/silence.c), linked into every
# check binary so no check can make the alert sound or flash the screen. Never part of the app.
#   build_silence OUT     builds OUT/libqcsilence.dylib
#   silence_link OUT      prints the swiftc flags that link it as a needed library (loaded at launch, where dyld
#                         interposing applies), one per line
build_silence() {
  clang -dynamiclib -arch arm64 -mmacosx-version-min=13.0 -Wall -Wextra -Werror -o "$1/libqcsilence.dylib" \
    -install_name @executable_path/libqcsilence.dylib "$repo/Checks/silence/silence.c" \
    -framework AudioToolbox -framework CoreFoundation -framework CoreGraphics -lobjc
}
silence_link() { printf '%s\n' "-L$1" -Xlinker -needed-lqcsilence; }
