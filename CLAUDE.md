cl_quick: a macOS menu bar app with a floating quick chat. Swift, AppKit and SwiftUI, built with plain `swiftc`
(`build.sh`); no Xcode project. `Package.swift` is for editors and quick typechecks only and ships nothing. The shared kit
and the shared look are vendored in `Vendor/cl_kit-<tag>/` and `Vendor/cl_ui-<tag>/` and never edited.

## UI: the UI library way (operator's standing rule, 2026-12-02)

All UI is built "the UI library way": first as an internal module inside this repo, later extracted to a shared library
(cl_quick and cl_audit). The shared library comes from the design council's design; `Modules/quick_ui/` is where it starts.

- All UI is in `Modules/quick_ui/` and none in `Sources/`: a Swift module named `quick_ui` (internal modules take plain names, a later chat
  module would be `quick_chat`; only a proto-library is `cl_*`, as `cl_ui`). The name is the one variable `ui_module_name` in
  `scripts/ui-module.sh`, and a rename is that line, the folder's `git mv` and the `import` lines. Never a view, panel,
  window, button style or AppKit view in `Sources/`, and no file there that imports SwiftUI.
- A view in the module takes values and closures, never a `.shared` singleton and never `QuickChatModel` whole: the app
  passes in what it shows and what to do. The module may import SwiftUI, AppKit, Foundation and the kit's ProfileCore,
  AddressPrivacy and MenuRows only; no Runs, ClaudeAuth, UserDefaults, FileManager, Process, NSWorkspace, open/save panels,
  `DispatchQueue.global`, `NSApp`, `@SceneStorage`, `.shared` (only `NSFontManager.shared` and `NSColorPanel.shared` are
  allowed); `scripts/module-lint.sh` refuses them before the module compiles.
- The chat is one view, `QuickChatRoot`: `Sources/ChatWiring.swift` reads the model into one `QCChatValue` each time it is drawn (through
  one `QCLive` at the root, the only thing that observes) and does what the views ask, one closure that takes a `QCChatAct`. A new
  thing shown is a field of a value, a new key a case of `QCChatAct`. The panel (`QuickChatPanel`) calls the app back by its hooks.
- The keyboard is asked for by name: `model.focus(.input)` (`FocusRouter`, `ChatFocusTarget`), again too; never a counter a view watches.
- To add a type: put it in `Modules/quick_ui/<File>.swift`, mark only what the app itself uses `public` (a check takes the rest by
  `@testable import quick_ui`), put `import quick_ui` in each Sources/ or Checks/ file that uses it.
- The guard enforces it for good: `scripts/ui-guard.sh` (run by `build.sh`, `Checks/panel.sh` and `scripts/static-checks.sh`) fails for any
  view type in `Sources/` (a SwiftUI view, style, shape or layout; a subclass of an AppKit view, window, menu or layer or of one of the
  module's own; by an alias or in an extension too) and any file there that imports SwiftUI. There is no list of exceptions: a
  `scripts/ui-legacy.txt` that comes back fails too. `Checks/uiguard.sh` proves the guard.
- WebKit is in the plug-in alone, `PlugIns/QuickHTMLPreview/` (`QuickHTMLPreview.bundle`): it makes the web view (`QCPreviewWebView`, a
  `WKWebView` that drops the menu's downloads). `Sources/PreviewLoader.swift` loads it when a page is first shown, for
  `Sources/InlinePage.swift` (which puts the view into the module's host, `QCInlinePageView`, as a plain `NSView`) and
  `HTMLPreview.swift`. The `cl_quick` program links neither WebKit nor PDFKit, and nothing in `Sources/` or the module imports them.
- The shared look is [cl_ui](https://github.com/n-uf/cl_ui) (`CLUITokens` for SwiftUI-free tokens/painters and `CLUI`, re-exported as `cl_ui`), vendored by tag like cl_kit (`scripts/vendor.sh ui <tag>`;
  `Vendor/CL_UI` is its pin) and built as its own module, `import cl_ui`: the faces and tokens, shapes, lights, keys, wells,
  displays, `PillPicker`, `KeySegments`, `SegTabs`, `SCard`, `SRow`, `SSwitch` and the other settings parts, and the level colours
  (`LevelInk`, `LevelTone`). cl_quick no longer has copies (`Faces.swift`, `Parts.swift` and `Style.swift` are gone): a change to
  the look is a pull request to cl_ui and a new tag, then `vendor.sh ui <tag>` here. To try one first, build against a cl_ui
  worktree: `CL_UI_LOCAL=<worktree> ~/.claude/bin/heavy.sh -- ./build.sh --no-install` (it says so loudly; install and release
  refuse while it is set). A type of cl_quick's own never takes a cl_ui name (it would shadow the import without a word): the
  settings window's text field in a well is `SWellField` (it commits when the typing leaves it too), cl_ui's `SField` and `WellField`
  commit on Return alone. What cl_ui doesn't have stays in
  `Modules/quick_ui/` (`SWellField`). Higher shared tiers (`cl_shell` as an opt-in UI bridge with `0 B` in headless workers/extensions, and `cl_devkit` for shared gates/toolchain) are planned and not yet active on `main`.
- Pictures (`--render-*`) are drawn by `cl_quick_render` (`Tools/render/`, built by `scripts/build-render.sh` into
  `build/cl_quick_render`), a tool of this repo that never ships: samples, drawn menus and off-screen page loads go there, never in
  `Sources/`. The app refuses `--render-*`. The site's render script takes this program's path as its argument.

## Disabled profiles

- `Profile.enabled` (profiles.json only, never a shared reading) says whether cl_quick uses a profile. Whatever offers a profile, watches it or
  asks for its numbers goes over `store.profiles.enabled`; what is about the disk or about whose account is whose (`SharedUsage.folders`,
  the redactor, `uses`, `nameUsing`, Remove) goes over all of them. Which one is in use, and where a chat on a disabled one goes, is
  `[Profile].inUse` and `chatMove` (Sources/Profiles.swift). Only `ProfileStore.enable` changes it.
- A chat never moves while it answers. Disabling writes nothing in a Claude Code folder and removes nothing (keys, readings, `waiting/on`).
- A profile can be disabled or removed while something is under way for it: whatever comes back later (a `claude` found, an answer, a turn in
  a queue) looks again before it starts, keeps or writes anything, on the main thread by `store.profile(id)?.enabled == true`, off it by
  `store.isEnabled(id)`. That is never a failed read: the try counts as not made.

## Usage readings shared with cl_audit

- cl_quick links `agent-usage`'s tokenless `AgentUsageMinimal` library (Claude alone), pinned in `Vendor/AGENT_USAGE` by its sha256, and reaches it only through
  cl_kit's provider-neutral `AgentUsageExchange` (zero `ClaudeAuth` import; what may be written, an account proven three ways; one ask for every program; the notices). cl_kit's
  `AgentUsageDirect` and `agent-usage`'s `AgentUsageConsumer` variant, which read with a token, never come here: `scripts/modules.sh`,
  `Checks/signin.sh` and `scripts/check-binary.sh` each refuse them. `Sources/SharedUsage.swift` is the one file that makes an exchange:
  what is looked at, when, and what the store is told (and Diagnostics' look at each program's records, `SharedUsage.accounts`).
  Freshness and compact 2-slot (`5-hour`, `Week`) limit projection align with `FreshnessPolicy` and `PrimaryLimits` (legacy `ProfileCore` calculators and `ClaudeAsk` are deprecated; add no new rules there).
  cl_quick must work the same with cl_audit absent, and never names a missing one.
- `Sources/ShortAsk.swift` asks a `claude` by cl_quick alone, only for a sign-in's confirmation and for an account the exchange can't be
  sure of. The kit's own `ClaudeAsk` is going away: never use it.
- `ProfileStore.level` is for showing (cl_audit's numbers may be in it); `shownLevel` is what a chat acts on, cl_quick's own only. Another
  program's number never goes into `levels.json`.
- To try an unreleased library: `AGENT_USAGE_LOCAL=<agent-usage worktree>/dist/mac-minimal ~/.claude/bin/heavy.sh -- ./build.sh --no-install`
  (and the suites the same way), and `CL_KIT_LOCAL=<cl_kit worktree>` for the kit: a library with another header needs both. It says so
  loudly; install and release refuse while either is set.
- **Two-stage `LC_UUID` stripped Mach-O gate (`scripts/check-binary.sh`, proved by `Checks/binarygate.sh`):** `build.sh` links with `-dead_strip` and `-no_exported_symbols`, compiles the app and `quick_ui` with `ship_flags` (`scripts/modules.sh`: `-Osize -wmo`), and strips the shipped binary (`strip -x`) before signing.
  - **Stage A** (`build/cl_quick.unstripped` + linked module libraries and `libagent_usage.a`): proves `_au_v2_peek` is present, zero forbidden direct-auth/sign-in symbols (`AgentUsageDirect`, token-taking `agent-usage` calls) or `Tools/render/` symbols, `SecItem*` / Security imports restricted strictly to `Sources/APIKeyStore.swift`, and the vendored `libagent_usage.a` matches `Vendor/AGENT_USAGE` with zero Security references.
  - **Stage B** (stripped, signed shipped binary in `build/cl_quick.app`, bound to Stage A by matching `LC_UUID` and identical section sizes): `<= 6,815,744` bytes (`6.5 MB`) ceiling, `0` own symbols left and `0` exported symbols (`dyld_info -exports`), identical Security imports, and valid `codesign --verify --strict` signature.

## An answer as it streams

- `Sources/Engine.swift` reads `claude`'s stdout through `QuickChatLines` with a hard **4 MB** per-line cap (`QuickChatLines.most = 4 * 1024 * 1024`): a line exceeding the cap emits `.tooLong(head:)` once, drops the remainder up to the next newline, and keeps subsequent lines flowing without unbounded memory growth.
- `Sources/StreamMarkdown.swift` reads each piece of an answer once (`StreamMarkdownAccumulator`), and `QuickChatMarkdown.blocks` is the same
  reading of a whole text: a new kind of block goes there, and into `Checks/markdown/reference.swift`, which says what the blocks are.
  Pieces reach a turn by `QuickChatTurn.append(answer:)`; setting `answer` reads it anew. Drawings come 45 times a second at most
  (`StreamPace`), less often in a chat that takes long to draw. `Checks/markdown.sh` proves the reading and prints what an update costs.
- The chat's text is a table of rows (`Modules/quick_ui/Transcript.swift`, one `NSHostingView` a row; what a row shows is
  `TranscriptRows.swift`): only the rows in view are in the window, and only a row that changed is drawn and measured again. What a row shows
  and what makes it another (`QCRowContent.change`) go together: a new field of `QCTurnValue` that is drawn must be compared there too, as
  `.shape` when it can change the height. Where things are comes from the rows (`QCTranscriptView.places`), never from views in them.
- More words of the last answer don't go through the window's root: `QuickChatModel.turns` tells `feed` (`QCTextFeed`) and the transcript reads
  the last turn; every other change is `objectWillChange` as ever. A picture (`qcRendering`) draws the same turns in one piece.
- A code block's colours are `Modules/quick_ui/CodeHighlight.swift`, by a table of languages (`CodeLanguages.swift`), no library. A line hands
  the next only its `QCCodePlace`, so that a block is read in pieces and a growing one only at its end; `Checks/codehighlight.sh` holds pieces and whole to
  each other. Coloured text costs SwiftUI three times what plain text does to lay out: look at the third time `Checks/markdown.sh` prints
  before changing the pieces' sizes (`QCCodeTint.lines`).

## Building and checking

- Build only through the heavy queue: `~/.claude/bin/heavy.sh -- ./build.sh --no-install` (`--clean` wipes `build/` and ignores
  the module stamps; a module whose sources, flags and imports are unchanged is not compiled again). Never plain `./build.sh`.
  Since `nuf.yaml` is here the queue refuses a long local job without a reason: this app builds and runs on a Mac only, so give it,
  `heavy.sh --local-only-why="macOS build" -- …` (`quiet-suite.sh` gives its own).
- `Modules/quick_ui/` and `Modules/cl_speech/` are built in the Swift 6 mode, with no warning of it and no `nonisolated(unsafe)`; `Sources/`
  and the checks are still in the Swift 5 mode, so what they reach on the main actor is `@preconcurrency @MainActor`. Notifications a view
  listens to go through `QCObservers`, which ends with it. Quick typecheck of the two: `scripts/package.sh` through the queue
  (`Package.swift`; a new module or import goes there too: `scripts/static-checks.sh package` says what is missing).
- `scripts/static-checks.sh` reads the repository only (`shell`, `ui`, `modules`, `package`, `sources`, `yaml`, `secrets` — scripts parse, the UI guard, the modules' and the sources'
  lints, Package.swift's names, YAML, a scan for secrets): seconds, no compiler, the same on macOS and Linux. `nuf.yaml` declares it as `full` for a free Linux
  runner (`nuf-run`), and CI has a job for it. A private word list for the scan is never committed (`scripts/secret-scan.py` says why).
- Remote `$0` free-only macOS offload (`nuf-run --macos`): `nuf.yaml` declares the macOS build, binary gate, and sharded suite sets (`mac-build`, `mac-app-signin`, `mac-app-service`, `mac-bars`, `mac-bars-guards`, `mac-menu`, `mac-menu-render`, `mac-kit`, `mac-homeguard`, `mac-parts`, `mac-panel-1`, `mac-panel-2`, `mac-panel-3`, `mac-panel-4`), each sized `<= 19m`.
- CI (`.github/workflows/checks.yml`) runs everything side by side. The panel suite is built once and run in four shares,
  `Checks/panel.sh --shard k/4`: `Checks/panel/parts.swift` lists its parts, every block of `Checks/panel/main.swift` after the opening
  belongs to one (`part("…")`), and `Checks/shard.sh` fails when one doesn't. Without `--shard` it is the whole suite.
- Suites: `scripts/quiet-suite.sh <suite>` (panel, bars, menu, ...; it runs the worktree it is in); each must print QUIET.
  The wrapper guards sound only, from outside: it kills the suite's own binary if the sound server logs a request from it,
  fails when its log reader was not delivering, and refuses a suite that builds no binary in `build/checks`
  (`Checks/quietsuite.sh` checks it, under `heavy.sh` too). Every binary a
  `Checks/*.sh` here builds links the alert-sound silencer (`Checks/silence/`). `vendor` and `addressprivacy` run
  cl_kit's binaries, which have neither the silencer nor `CheckQuiet`. panel, bars, instructions, service, menu, markdown, doctor and
  signin run `CheckQuiet` (`Checks/quiet.swift`: it stops the run on a visible window on a screen, a key window or an
  active app); ask, real, run, silence, homeguard, pagepolicy, codehighlight and shard open no window and don't. No guard stops a clipboard write: a check
  passes its own pasteboard or writer.
  Checks never touch the screen, keyboard, clipboard or sound. `Checks/uiguard.sh` needs no compile.
- Checks use sample data only: a suite runs app code through `Checks/home.sh` (`check_home`, `check_run`: a throwaway home
  and a sandbox), and its `main.swift` starts with `CheckHome.require(…)`; `Checks/silence.sh` fails one that doesn't. Run
  `Checks/homeguard.sh` before any suite that runs the app. `ask` and `real` use a real account only for a folder named
  with `QC_CONFIG`. `QC_COMPILE_ONLY=1` builds a suite without running it.
- Edit tracked files with the editor tool, not sed or scripted rewrites.
