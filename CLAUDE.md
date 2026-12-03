cl_quick: a macOS menu bar app with a floating quick chat. Swift, AppKit and SwiftUI, built with plain `swiftc`
(`build.sh`); no Xcode project, no SwiftPM. The shared kit is vendored in `Vendor/cl_kit-<tag>/` and never edited.

## UI: the UI library way (operator's standing rule, 2026-12-02)

All UI is built "the UI library way": first as an internal module inside this repo, later extracted to a shared library
(cl_quick and cl_audit). The shared library comes from the design council's design; `Modules/quick_ui/` is where it starts.

- New UI goes in `Modules/quick_ui/`, a Swift module named `quick_ui` (internal modules take plain names, a later chat
  module would be `quick_chat`; only a proto-library is `cl_*`, as `cl_ui`). The name is the one variable `ui_module_name` in
  `scripts/ui-module.sh`, and a rename is that line, the folder's `git mv` and the `import` lines. Never a new view, panel,
  window, button style or AppKit view in `Sources/`, and no new file there that imports SwiftUI.
- A view in the module takes values and closures, never a `.shared` singleton and never `QuickChatModel` whole: the app
  passes in what it shows and what to do. The module may import SwiftUI, AppKit, Foundation and the kit's ProfileCore,
  AddressPrivacy and MenuRows only; no Runs, ClaudeAuth, UserDefaults, FileManager, Process, NSWorkspace, open/save panels,
  `DispatchQueue.global`, `NSApp`, `@SceneStorage`, `.shared` (only `NSFontManager.shared` and `NSColorPanel.shared` are
  allowed); `scripts/module-lint.sh` refuses them before the module compiles.
- To add a type: put it in `Modules/quick_ui/<File>.swift`, mark what the app uses `public` (the type, its `init`, `body`,
  static members), put `import quick_ui` in each Sources/ or Checks/ file that uses it. Keep its names and pixels: moving is not
  redesigning. A type already in `Sources/` that you touch for UI reasons moves in first, in its own commit.
- The guard enforces it: `scripts/ui-guard.sh` (run by `build.sh` and `Checks/panel.sh`) fails the build for a view type or a
  SwiftUI-importing file in `Sources/` that is not in `scripts/ui-legacy.txt` (a subclass of a view type, a `*Style`, a
  `Layout`, a CALayer count too). That baseline only shrinks: never add a line (`Checks/uiguard.sh` fails when it has a line
  main's copy lacks). It always equals the tree: when a type leaves `Sources/`, the guard fails on the stale entry until
  `scripts/ui-guard.sh --update-baseline` drops it. `Checks/uiguard.sh` proves the guard.
- The shared pieces (`Faces.swift`, `Parts.swift`, the shared types in `Style.swift`) are frozen for the shared library's
  migration: do not edit them.
- The `--render-*` hooks in `main.swift` and their harnesses stay in the release binary (the site's render script uses them).

## Building and checking

- Build only through the heavy queue: `~/.claude/bin/heavy.sh -- ./build.sh --no-install` (`--clean` wipes `build/` and ignores
  the module stamps; a module whose sources, flags and imports are unchanged is not compiled again). Never plain `./build.sh`.
- Suites: `/opt/projects/claude/scripts/quiet-suite.sh <worktree> <suite>` (panel, bars, menu, ...); each must print QUIET.
  Checks never touch the screen, keyboard, clipboard or sound. `Checks/uiguard.sh` needs no compile.
- Edit tracked files with the editor tool, not sed or scripted rewrites.
