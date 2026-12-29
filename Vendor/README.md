# Vendored: cl_kit, cl_ui and agent-usage, shared with cl_audit

Two libraries, cl_kit and cl_ui, are copied in as source, each as a tag exactly as the library has it (without its own `.github/`), and each named by a one-line
pin file: `<tag> <commit> <hash>` (the hash is of every file in the copy, which `scripts/vendor.sh --check` compares).
`scripts/modules.sh` builds from the folders the pins name. A third, agent-usage, comes built (below).

## cl_kit, the modules (logic)

`cl_kit-<tag>/` is a tagged release of [n-uf/cl_kit](https://github.com/n-uf/cl_kit). `CL_KIT` is its pin.

| Folder | Module | Layer |
| --- | --- | --- |
| `Core/` | ProfileCore | Foundation only; imports nothing of ours |
| `SafeFS/` | SafeFS | Foundation only: files read without surprises and written whole, sizes |
| `Run/` | Runs | Foundation only; the one runner, the cleaned environment, the process table |
| `Auth/` | ClaudeAuth | imports ProfileCore and Runs: one folder's Claude Code sign-in, ClaudeSignIn, and WeekReset (the week reset's gate, threshold, command and script; since 26.11.11) |
| `Hooks/` | ClaudeHooks | imports ClaudeAuth, Runs and SafeFS: Claude Code's settings file, Waiting on you and its ask |
| `Net/` | SafeNet | Foundation, os and Darwin; imports nothing of ours: HTTPS requests that keep nothing, capped, with no redirect elsewhere; the update check goes through it |
| `Lifecycle/` | AppLifecycle | imports SafeFS and SafeNet: the update check and Diagnostics' doctor and redactor |
| `Privacy/` | AddressPrivacy | apart from the layers (Apple's UI frameworks, nothing of ours): an address hidden on screen |
| `MenuRows/` | MenuRows | on top of AddressPrivacy (Foundation, AppKit): one account row of a menu; cl_quick's standby rows |
| `Exchange/` | AgentUsageExchange | on top of the layers, over agent-usage's library (below): the usage readings this user's programs share |
| `Direct/` | AgentUsageDirect | **never built here**: it reads with a token, which is cl_audit's |

## cl_ui, the look

`cl_ui-<tag>/` is a tagged release of [n-uf/cl_ui](https://github.com/n-uf/cl_ui). `CL_UI` is its pin.

| Folder | Module | What it holds |
| --- | --- | --- |
| `Sources/CLUITokens/` | CLUITokens | the look as values: the faces, scales, level colours, stripes. No SwiftUI |
| `Sources/CLUI/` | cl_ui | the look as views over them (it hands CLUITokens on): the shapes, lights, keys, wells and displays, the pickers, the settings parts, the meters. SwiftUI, AppKit and Foundation only; imports nothing of ours; names no app. SwiftPM calls it CLUI; its own `scripts/modules.sh` builds it under the name the apps import |
| `Gallery/` | | a program that draws every main control in every face (cl_ui's own `scripts/gallery.sh`) |

The app builds it with cl_ui's own recipe (`scripts/modules.sh` in the copy: `ui_build`, `ui_link`), linted first, as the module `cl_ui`
(`import cl_ui`), below `quick_ui`, which imports it. Until stage L5 of the shared UI design cl_quick had its own copies of it
(`Faces.swift`, `Parts.swift`, the shared types of `Style.swift`); they are gone.

## agent-usage, the shared usage readings

[n-uf/agent-usage](https://github.com/n-uf/agent-usage) is Rust, so it is vendored as a built library, not as source: its `minimal` macOS variant
(Claude alone; no other provider, no token, no Keychain, no network; since v0.3.0 it doesn't hold the calls that would take a token at all,
and `scripts/check-binary.sh` refuses any that does). `AGENT_USAGE` is its pin: `<tag> <sha256 of libagent_usage.a> <sha256 of
agent_usage.h> <sha256 of module.modulemap>`. The header and the module map are committed in `agent-usage-<tag>/`; the library is git-ignored,
and `scripts/vendor.sh --check` (every build runs it) fetches it from the release's asset `libagent_usage-mac-minimal.a` when it is missing and
checks its sha256 either way. A new version is a new pin line and those two files. `scripts/agent-usage.sh` says where it is;
`scripts/modules.sh` links it, so every script that builds the modules does. To try an unreleased one:
`AGENT_USAGE_LOCAL=<agent-usage worktree>/dist/mac-minimal`, with the same refusals as `CL_UI_LOCAL` below.

## The rule

**Never edit these files here.** A change is a pull request to cl_kit or cl_ui, then a new tag there, then here:

```bash
scripts/vendor.sh kit v26.12.0   # copies the tag, removes the old folder, rewrites CL_KIT; then commit Vendor/ (`vendor.sh v26.12.0` is the same)
scripts/vendor.sh ui v26.12.0    # the same for cl_ui and CL_UI
scripts/vendor.sh --check        # each copy is exactly what its pin recorded (a hash; offline, under a second); every build runs it
scripts/vendor.sh --check-remote # and each tag still names the recorded commit and is exactly the copy (network; CI and the release run it)
```

To try a cl_ui or cl_kit change before it has a tag, point the build at a worktree instead of the copy:
`CL_UI_LOCAL=<worktree> ~/.claude/bin/heavy.sh -- ./build.sh --no-install` (or the checks), `CL_KIT_LOCAL=<worktree>` for the kit. It prints
`cl_ui: LOCAL <path> <describe>`;
`./build.sh` won't install and `scripts/release.sh` won't release while it is set, and `--check` leaves the copy out meanwhile.
Nothing that gets committed changes, so a path can't be committed by accident.

## What cl_quick builds

`scripts/modules.sh` sources the kit copy's own `scripts/modules.sh` (cl_kit's build recipe: static libraries in their layers,
the seven layers, then AddressPrivacy, MenuRows and AgentUsageExchange) and cl_ui's (`ui_build`, `ui_link`, `ui_sources`). There is no build mode to pick: since
cl_kit 26.11.10 the kit has no
`Auth/Keychain.swift` and no `Auth/DiscoveryApp.swift` (they went to cl_audit), and ClaudeAuth reaches a stored sign-in
only through `StoredSignInReader`, which cl_quick never passes (cl_quick never reads the Keychain: a standing rule).
`Checks/signin.sh` holds it: its lint reads every file of the vendored modules and cl_quick's own sources. What only
cl_quick uses is cl_quick's own source, not the kit's: `ClaudeFinder`, `AccountKey`, `ProcessTrail`, get_usage's `ClaudeLimits`, `ShortAsk`
and `AddressKeyLabel` (`Sources/`). AddressPrivacy (`Privacy/`) is built beside
them by the copy's `kit_build_privacy`, under cl_quick's old name `build_address_privacy`, then MenuRows (`MenuRows/`) by
`kit_build_menurows` into the same folder; its link flags come before the others'. cl_ui is built after them and before
`quick_ui`, each module under its own content stamp.

`Checks/vendor.sh` runs cl_kit's own suites on the copy (`cl_kit-<tag>/Checks/run.sh`): core, runs, auth,
claudesignin, nokeychain, addressprivacy and menurows. The checks of what moved here from the kit are cl_quick's own
(`Checks/kitmoved.swift`, run by `Checks/run.sh`).
