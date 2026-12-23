# Sourced by scripts/modules.sh (needs $repo), so by build.sh and every Checks/*.sh that builds the modules: agent-usage's minimal
# library (https://github.com/n-uf/agent-usage: Claude alone, no other provider, no token, no Keychain), through which cl_quick
# shares usage readings with cl_audit on this Mac (Sources/UsageCore.swift is its one caller). A built library, not source:
# Vendor/AGENT_USAGE is its pin, `<tag> <sha256 of libagent_usage.a> <sha256 of agent_usage.h> <sha256 of module.modulemap>`.
# The header and the module map are committed in Vendor/agent-usage-<tag>/; the library is git-ignored, and
# scripts/vendor.sh fetches it when it is missing and checks its sha256. Gives:
#
#   usage_dir        the folder holding libagent_usage.a, agent_usage.h and module.modulemap
#   usage_describe   what it is: "vendored <tag>", or "<path> <first 12 of the library's sha256>[, the pinned library]"
#   usage_import     the swiftc flags that find `import AgentUsage`
#   usage_link       what links it into a program: the library and -lresolv (no framework: it reads no credential, links no TLS)
#   usage_ready      the library is there and is the pinned one (fetched when missing); nothing to do for a local one
#
# While AGENT_USAGE_LOCAL=<a dist folder of an agent-usage worktree, e.g. .../dist/mac-minimal> is set, that folder's library is
# built in instead of the pinned one, for a try before a release exists: one loud line says so (agent-usage: LOCAL <path>
# <sha256>), build.sh then refuses to install, scripts/release.sh to release, and `vendor.sh --check` leaves the pin out.

if [ -n "${AGENT_USAGE_LOCAL:-}" ]; then
  usage_dir="$(cd "$AGENT_USAGE_LOCAL" 2>/dev/null && pwd)" || { echo "AGENT_USAGE_LOCAL=$AGENT_USAGE_LOCAL is not a folder" >&2; return 1; }
  for usage_file in libagent_usage.a agent_usage.h module.modulemap; do
    [ -f "$usage_dir/$usage_file" ] || { echo "AGENT_USAGE_LOCAL=$usage_dir holds no $usage_file" >&2; return 1; }
  done
  usage_sha="$(shasum -a 256 "$usage_dir/libagent_usage.a" | cut -d' ' -f1)"
  usage_describe="$usage_dir ${usage_sha:0:12}"
  usage_pinned=""; [ ! -f "$repo/Vendor/AGENT_USAGE" ] || read -r _ usage_pinned _ < "$repo/Vendor/AGENT_USAGE"
  if [ "$usage_sha" = "$usage_pinned" ]; then usage_describe="$usage_describe, the pinned library"; fi
  # said once, though a script sources this file in more than one shell (the checks do)
  if [ -z "${AGENT_USAGE_LOCAL_SAID:-}" ]; then echo "agent-usage: LOCAL $usage_describe" >&2; export AGENT_USAGE_LOCAL_SAID=1; fi
  usage_ready() { return 0; }
else
  [ -f "$repo/Vendor/AGENT_USAGE" ] || { echo "no Vendor/AGENT_USAGE" >&2; return 1; }
  read -r usage_tag _ < "$repo/Vendor/AGENT_USAGE"
  usage_dir="$repo/Vendor/agent-usage-$usage_tag"
  usage_describe="vendored $usage_tag"
  usage_ready() { "$repo/scripts/vendor.sh" --check usage; }
fi
usage_import=(-I "$usage_dir")
usage_link=("$usage_dir/libagent_usage.a" -lresolv)
