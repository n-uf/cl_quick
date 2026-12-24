#!/usr/bin/env bash
# Copy a tagged release of one of the n-uf libraries cl_quick builds in from source into Vendor/<repo>-<tag>/ and point the build
# at it (Vendor/CL_KIT, Vendor/CL_UI: the tag, its commit and a hash of the copy). The copy is never edited here: a change is a
# pull request to the library, then a new tag, then this script again.
#   scripts/vendor.sh kit v26.12.0         n-uf/cl_kit (the modules shared with cl_audit: logic) -> Vendor/cl_kit-<tag>/, Vendor/CL_KIT
#   scripts/vendor.sh ui v26.12.0          n-uf/cl_ui (the look shared with cl_audit) -> Vendor/cl_ui-<tag>/, Vendor/CL_UI
#   scripts/vendor.sh v26.12.0             the same as `kit v26.12.0` (the form from before cl_ui)
#                                          (any other Vendor/<repo>-* folder is removed; then commit Vendor/)
#   scripts/vendor.sh --check [kit] [ui]   each vendored copy is exactly what its pin recorded (a hash of every file, compared
#                                          here, no network: a build runs it every time, in well under a second); both when none
#                                          is named. A cl_kit or cl_ui that CL_KIT_LOCAL or CL_UI_LOCAL points elsewhere
#                                          (scripts/modules.sh) is left out and said so: the build isn't using the vendored copy then
#   scripts/vendor.sh --check-remote [kit] [ui]   what --check was before: fetch the tag, the tag still names the recorded commit,
#                                          and the copy is exactly the tag (network; for CI, a release, a review or a doubt)
#   CL_KIT_REPO=<url or path> ...          another source than https://github.com/n-uf/cl_kit.git (a local clone, for a try)
#   CL_UI_REPO=<url or path> ...           the same for https://github.com/n-uf/cl_ui.git
# The pin is one line: <tag> <commit> <hash>. A pin with no hash (Vendor/CL_KIT before cl_ui) is made whole by vendoring its tag
# again (the copy comes out the same; only the pin changes).
#
# agent-usage (https://github.com/n-uf/agent-usage, its minimal library: scripts/agent-usage.sh) is a third piece, vendored as a
# built library, not as source: Vendor/AGENT_USAGE is one line, <tag> <sha256 of libagent_usage.a> <sha256 of agent_usage.h>
# <sha256 of module.modulemap>; the header and the module map are committed in Vendor/agent-usage-<tag>/, the library is
# git-ignored, fetched from the release's asset when it is missing, and checked against its sha256 either way.
#   scripts/vendor.sh --check [usage]      those three are the pinned ones (the library fetched when missing, so builds after the
#                                          first need no network). Named or not, as kit and ui. While AGENT_USAGE_LOCAL points the
#                                          build at another folder the pin is left out, and said so
#   AGENT_USAGE_LIB=<path> ...             take the library from this file, not from the release (its sha256 is still checked)
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"

tmp="$(mktemp -d -t cl_vendor)"
trap 'rm -rf "$tmp"' EXIT

usage() { sed -n '2,28p' "$0" >&2; exit 64; }

# usage_ensure: the committed header and module map are the ones Vendor/AGENT_USAGE names, and beside them is the library it
# names (fetched, or taken from $AGENT_USAGE_LIB, when it is missing or is another one). Says what it did.
usage_ensure() {
  local pin="$repo/Vendor/AGENT_USAGE" tag libsha hsha msha dir lib got src f want
  [ -f "$pin" ] || { echo "FAIL: no Vendor/AGENT_USAGE" >&2; return 1; }
  read -r tag libsha hsha msha _ < "$pin"
  [ -n "${msha:-}" ] || { echo "FAIL: Vendor/AGENT_USAGE is <tag> <library sha256> <header sha256> <module map sha256>" >&2; return 1; }
  dir="$repo/Vendor/agent-usage-$tag"
  for f in agent_usage.h module.modulemap; do
    want="$hsha"; [ "$f" = agent_usage.h ] || want="$msha"
    [ "$(sha_of "$dir/$f")" = "$want" ] \
      || { echo "FAIL: Vendor/agent-usage-$tag/$f isn't what Vendor/AGENT_USAGE recorded (it is never edited here)" >&2; return 1; }
  done
  lib="$dir/libagent_usage.a"
  if [ "$(sha_of "$lib")" = "$libsha" ]; then
    echo "vendor: Vendor/agent-usage-$tag matches its pin (library, header, module map)"; return 0
  fi
  got="$tmp/libagent_usage.a"
  src="${AGENT_USAGE_LIB:-}"
  if [ -n "$src" ]; then
    cp "$src" "$got" || { echo "FAIL: AGENT_USAGE_LIB=$src can't be read" >&2; return 1; }
  else
    src="https://github.com/n-uf/agent-usage/releases/download/$tag/libagent_usage-mac-minimal.a"
    echo "vendor: fetching $src"
    curl -fsSL --retry 2 -o "$got" "$src" \
      || { echo "FAIL: could not fetch $src (AGENT_USAGE_LIB=<path> takes a local copy, AGENT_USAGE_LOCAL=<dist folder> tries another)" >&2; return 1; }
  fi
  [ "$(sha_of "$got")" = "$libsha" ] \
    || { echo "FAIL: the library from $src isn't the pinned one (sha256 $(sha_of "$got"), Vendor/AGENT_USAGE says $libsha)" >&2; return 1; }
  mv -f "$got" "$lib" || { echo "FAIL: could not put the library at $lib" >&2; return 1; }
  echo "vendor: Vendor/agent-usage-$tag/libagent_usage.a from $src, sha256 checked"
}
sha_of() { [ -f "$1" ] && shasum -a 256 "$1" | cut -d' ' -f1; }

# side SIDE: what one library is called here (lib), where its pin and copies are, where it comes from, what a tag must hold
side() {
  case "$1" in
    kit) lib=cl_kit; pin="$repo/Vendor/CL_KIT"; src="${CL_KIT_REPO:-https://github.com/n-uf/cl_kit.git}"
         required=(scripts/modules.sh Checks/run.sh) ;;
    ui)  lib=cl_ui;  pin="$repo/Vendor/CL_UI";  src="${CL_UI_REPO:-https://github.com/n-uf/cl_ui.git}"
         required=(scripts/modules.sh Sources) ;;
    *) echo "not a library here: $1 (kit, ui, usage)" >&2; exit 64 ;;
  esac
}

# fetch TAG: the tag's tree into $tmp/tree (without .github: the library's own CI), its commit into $commit
fetch() {
  local tag="$1"
  [[ "$tag" =~ ^v[0-9]{2}\.[0-9]{1,2}\.[0-9]+$ ]] || { echo "not a $lib tag (vYY.M.R): $tag" >&2; exit 64; }
  rm -rf "$tmp/git" "$tmp/tree"
  git init -q "$tmp/git"
  git -C "$tmp/git" fetch -q --depth 1 "$src" "refs/tags/$tag:refs/tags/$tag" || { echo "no tag $tag in $src" >&2; exit 1; }
  commit="$(git -C "$tmp/git" rev-parse "refs/tags/$tag^{commit}")"
  mkdir -p "$tmp/tree"
  git -C "$tmp/git" archive "refs/tags/$tag" | tar -x -C "$tmp/tree"
  rm -rf "$tmp/tree/.github"
  local r; for r in "${required[@]}"; do [ -e "$tmp/tree/$r" ] || { echo "$tag has no $r" >&2; exit 1; }; done
}

# tree_hash DIR: one hash of every file under DIR (its path, its content and its mode; a link by what it points at). Left out:
# the folders a run makes at the copy's top (./build, ./.work, ./Checks/.work: only there, so a folder of the library's own
# with such a name counts) and .DS_Store anywhere. shasum takes the files in a few batches, so this is the fast way to compare
# a copy with its tag. Of a file's mode only "executable or not" counts. --check and --check-remote both compare by it.
tree_hash() {
  local skip=( \( -path ./build -o -path ./.work -o -path ./Checks/.work -o -name .DS_Store \) -prune -o )
  ( cd "$1" && {
      find . "${skip[@]}" -type f -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256
      # (only whether a file is executable counts, not its other permission bits: a umask of 002 must not look like drift)
      find . "${skip[@]}" -type f -perm -u+x -print0 | LC_ALL=C sort -z | xargs -0 printf 'X %s\n'
      find . "${skip[@]}" -type l -print0 | LC_ALL=C sort -z | while IFS= read -r -d '' l; do printf 'L %s %s\n' "$(readlink "$l")" "$l"; done
    } | shasum -a 256 | cut -d' ' -f1 )
}

# the sides --check and --check-remote look at: the ones named, or all
sides_of() { if [ "$#" -gt 0 ]; then printf '%s\n' "$@"; else printf '%s\n' kit ui usage; fi; }

mode="${1:-}"
case "$mode" in
  --check)
    shift
    bad=0
    for s in $(sides_of "$@"); do
      if [ "$s" = usage ]; then
        if [ -n "${AGENT_USAGE_LOCAL:-}" ]; then
          echo "vendor: agent-usage is LOCAL (AGENT_USAGE_LOCAL=$AGENT_USAGE_LOCAL): the pinned library isn't checked, and isn't what is built"
        else usage_ensure || bad=1
        fi
        continue
      fi
      side "$s"
      local_name=CL_UI_LOCAL; [ "$s" = ui ] || local_name=CL_KIT_LOCAL
      if [ -n "${!local_name:-}" ]; then
        echo "vendor: $lib is LOCAL ($local_name=${!local_name}): its vendored copy isn't checked, and isn't what is built"; continue
      fi
      [ -f "$pin" ] || { echo "FAIL: no ${pin#"$repo"/}: run scripts/vendor.sh $s <tag>" >&2; bad=1; continue; }
      read -r tag want hash _ < "$pin"
      [ -n "${hash:-}" ] || { echo "FAIL: ${pin#"$repo"/} names no hash: run scripts/vendor.sh $s $tag (the copy comes out the same)" >&2; bad=1; continue; }
      dir="$repo/Vendor/$lib-$tag"
      [ -d "$dir" ] || { echo "FAIL: no Vendor/$lib-$tag: run scripts/vendor.sh $s $tag" >&2; bad=1; continue; }
      if [ "$(tree_hash "$dir")" = "$hash" ]; then
        echo "vendor: Vendor/$lib-$tag matches its pin (${want:0:12})"
      else
        echo "FAIL: Vendor/$lib-$tag differs from what ${pin#"$repo"/} recorded (it is never edited here: take the change to $lib, tag it, vendor the tag)" >&2; bad=1
      fi
    done
    exit $bad ;;
  --check-remote)
    shift
    bad=0
    for s in $(sides_of "$@"); do
      # (a built asset, not a tag's tree: the sha256 its pin holds is the check, which --check makes)
      if [ "$s" = usage ]; then echo "vendor: agent-usage is a release's built library: --check compares its sha256"; continue; fi
      side "$s"
      [ -f "$pin" ] || { echo "FAIL: no ${pin#"$repo"/}" >&2; bad=1; continue; }
      read -r tag want _ < "$pin"
      fetch "$tag"
      [ "$commit" = "$want" ] || { echo "FAIL: $tag is $commit in $src, ${pin#"$repo"/} says $want" >&2; bad=1; continue; }
      [ -z "${CL_UI_REPO:-}${CL_KIT_REPO:-}" ] || echo "vendor: note: a source other than GitHub is named in the environment (CL_KIT_REPO / CL_UI_REPO): $lib comes from $src" >&2
      [ -d "$repo/Vendor/$lib-$tag" ] || { echo "FAIL: no Vendor/$lib-$tag (the tag was fetched from $src)" >&2; bad=1; continue; }
      if [ "$(tree_hash "$tmp/tree")" = "$(tree_hash "$repo/Vendor/$lib-$tag")" ]; then
        echo "vendor: Vendor/$lib-$tag is exactly $tag ($commit), fetched from $src"
      else
        echo "FAIL: Vendor/$lib-$tag differs from $tag as fetched from $src (it is never edited here)" >&2; bad=1
      fi
    done
    exit $bad ;;
  "" | -*) usage ;;
  kit | ui) side "$mode"; shift; tag="${1:?usage: scripts/vendor.sh $mode <tag>}" ;;
  *) side kit; tag="$mode" ;;      # the old form: scripts/vendor.sh <tag> is cl_kit's
esac

fetch "$tag"
hash="$(tree_hash "$tmp/tree")"
for old in "$repo"/Vendor/"$lib"-*; do [ -e "$old" ] && rm -rf "$old"; done
mkdir -p "$repo/Vendor"
mv "$tmp/tree" "$repo/Vendor/$lib-$tag"
printf '%s %s %s\n' "$tag" "$commit" "$hash" > "$pin"
echo "vendored $lib $tag ($commit) into Vendor/$lib-$tag; commit Vendor/ (git add -A Vendor)"
