# Vendored: cl_kit, the modules shared with cl_audit

`cl_kit-<tag>/` is a tagged release of [n-uf/cl_kit](https://github.com/n-uf/cl_kit), exactly as the tag has it (without
cl_kit's own `.github/`). `CL_KIT` names the tag and its commit; `scripts/modules.sh` builds from the folder it names.

| Folder | Module | Layer |
| --- | --- | --- |
| `Core/` | ProfileCore | Foundation only; imports nothing of ours |
| `Run/` | Runs | Foundation only; the one runner, the cleaned environment, the process table |
| `Auth/` | ClaudeAuth | imports ProfileCore and Runs: one folder's Claude Code sign-in, ClaudeSignIn, and WeekReset (the week reset's gate, threshold, command and script; since 26.11.11) |
| `Privacy/` | AddressPrivacy | apart from the layers (Apple's UI frameworks, nothing of ours): an address hidden on screen |
| `MenuRows/` | MenuRows | on top of AddressPrivacy (Foundation, AppKit): one account row of a menu; cl_quick's standby rows |

## The rule

**Never edit these files here.** A change is a pull request to cl_kit, then a new tag there, then here:

```bash
scripts/vendor.sh v26.11.4   # copies the tag, removes the old folder, rewrites CL_KIT; then commit Vendor/
```

`scripts/vendor.sh --check` (run in CI) confirms the copy is exactly its tag and the tag still names the recorded commit.

## What cl_quick builds

`scripts/modules.sh` sources the copy's own `scripts/modules.sh` (cl_kit's build recipe: static libraries in their layers,
ProfileCore, then Runs, then ClaudeAuth). There is no build mode to pick: since cl_kit 26.11.10 the kit has no
`Auth/Keychain.swift` and no `Auth/DiscoveryApp.swift` (they went to cl_audit), and ClaudeAuth reaches a stored sign-in
only through `StoredSignInReader`, which cl_quick never passes (cl_quick never reads the Keychain: a standing rule).
`Checks/signin.sh` holds it: its lint reads every file of the vendored modules and cl_quick's own sources. What only
cl_quick uses is cl_quick's own source, not the kit's: `ClaudeFinder`, `AccountKey`, `ProcessTrail`, get_usage's `Limits`
and `AddressKeyLabel` (`Sources/`, each with a header naming where it came from). AddressPrivacy (`Privacy/`) is built beside
them by the copy's `kit_build_privacy`, under cl_quick's old name `build_address_privacy`, then MenuRows (`MenuRows/`) by
`kit_build_menurows` into the same folder; its link flags come before the others'.

`Checks/vendor.sh` runs cl_kit's own suites on the copy (`cl_kit-<tag>/Checks/run.sh`): core, runs, auth,
claudesignin, nokeychain, addressprivacy and menurows. The checks of what moved here from the kit are cl_quick's own
(`Checks/kitmoved.swift`, run by `Checks/run.sh`).
