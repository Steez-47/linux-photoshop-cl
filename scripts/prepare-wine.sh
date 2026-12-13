#!/usr/bin/env bash
# Recreate the separate Wine source tree on a fresh clone. Never modify an
# existing checkout, which may have its own branch and local development work.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export LC_ALL=C
tag=wine-11.20
base=7298a818b79446bae153b8d5aa27235ab3703bf9
upstream=https://github.com/wine-mirror/wine.git
patches=(patches/wine/*.patch)
digest=$(sha256sum "${patches[@]}" | sha256sum | cut -d' ' -f1)
if [[ -e wine || -L wine ]]; then
    if [[ ! -x wine/configure ]]; then
        echo "error: incomplete Wine source in $ROOT/wine. Move it aside and retry." >&2
        exit 1
    fi
    if [[ -f wine/.git/pscl-series && $(<wine/.git/pscl-series) != "$digest" ]]; then
        echo "error: Wine patches have changed. Move $ROOT/wine aside and rerun build --clean." >&2
        exit 1
    fi
    exit 0
fi

tmp=$(mktemp -d "$ROOT/.wine-build.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
echo "==> Preparing $tag with ${#patches[@]} patches..."
git clone --quiet --depth 1 --branch "$tag" "$upstream" "$tmp"
[[ $(git -C "$tmp" rev-parse HEAD) == "$base" ]] || {
    echo "error: unexpected commit for $tag" >&2
    exit 1
}
git -C "$tmp" switch -q -c photoshop-cl
for patch in "${patches[@]}"; do
    git -C "$tmp" apply --index --whitespace=nowarn "$ROOT/$patch" || {
        echo "error: cannot apply $patch" >&2
        exit 1
    }
done
echo "$digest" > "$tmp/.git/pscl-series"
mv -T "$tmp" wine
