#!/usr/bin/env bash
# Package the committed project, patched Wine, and GPU sources with submodules.
# Run from the same checkout and PSCL_HOME that produced the runtime.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/bin/env.sh"
cd "$ROOT"
version="${1:-v$(<VERSION)}"
[[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Expected vX.Y.Z" >&2; exit 1; }
name="linux-photoshop-cl-$version-source"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
stage="$tmp/$name"
mkdir -p "$stage/wine" dist
git diff --quiet HEAD || { echo "Commit project changes first" >&2; exit 1; }
git archive HEAD | tar -x -C "$stage"

# prepare-wine.sh stages the entire series. A developer checkout may instead
# have committed it. In either case export the index, excluding build output.
[[ -e wine/.git ]] || { echo "Expected a Wine checkout in wine/" >&2; exit 1; }
git -C wine diff --quiet || { echo "Unstaged Wine changes" >&2; exit 1; }
git -C wine checkout-index --all --prefix="$stage/wine/"
printf 'project %s\nwine-tree %s\n' "$(git rev-parse HEAD)" "$(git -C wine write-tree)" > "$stage/SOURCES"

for project in dxvk vkd3d-proton nvcuda; do
  repo="$PSCL_HOME/deps/src/$project-pscl"
  dest="$stage/build-home/deps/src/$project-pscl"
  mkdir -p "$dest"
  # Export pristine revisions. build-gpu-deps.sh applies patches/deps on build.
  git -C "$repo" archive HEAD | tar -x -C "$dest"
  printf '%s %s\n' "$project" "$(git -C "$repo" rev-parse HEAD)" >> "$stage/SOURCES"
  modules="$(git -C "$repo" submodule status --recursive)"
  if [[ -n "$modules" ]]; then
    if grep -q '^[^ ]' <<< "$modules"; then
      echo "Missing or mismatched submodule in $project" >&2
      exit 1
    fi
    printf '%s\n' "$modules" >> "$stage/SOURCES"
    while read -r commit path _; do
      mkdir -p "$dest/$path"
      git -C "$repo/$path" archive "$commit" | tar -x -C "$dest/$path"
    done <<< "$modules"
  fi
done

tar --owner=0 --group=0 --numeric-owner -C "$tmp" -cJf "dist/$name.tar.xz" "$name"
(cd dist && sha256sum "$name.tar.xz" > "$name.tar.xz.sha256")
echo "==> Packaged dist/$name.tar.xz"
