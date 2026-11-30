#!/usr/bin/env bash
# cl_kit's own checks of the shared modules, run here on the copy cl_quick builds: the vendored tag's Checks/run.sh (core,
# runs, auth, claudesignin, nokeychain, addressprivacy and menurows), on Vendor/cl_kit-<tag>/ itself. Since cl_kit 26.11.10
# there is one build of the kit, the one cl_quick makes: it has no Keychain reader, and the nokeychain suite checks that its
# libraries name no Security API and no `security` tool. Each suite runs with HOME at its own Checks/.work/<suite>/home inside
# the vendored copy (git-ignored); nothing else is written.
#   Checks/vendor.sh [suite...]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
. "$repo/scripts/modules.sh"
echo "cl_kit $modules_tag (Vendor/cl_kit-$modules_tag)"
exec "$modules_kit/Checks/run.sh" "$@"
