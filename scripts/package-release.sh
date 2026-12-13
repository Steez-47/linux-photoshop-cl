#!/usr/bin/env bash
# Package a portable linux-photoshop-cl runtime tarball (Wine fork + patched GPU stack + CLI).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/bin/env.sh"

VER="${1:-linux-photoshop-cl-v$(<"$ROOT/VERSION")}"
case "$VER" in
  ''|*[!A-Za-z0-9._-]*|.*|.. )
    echo "error: invalid release version '$VER' (must match [A-Za-z0-9._-]+)" >&2
    exit 1 ;;
esac
OUT_DIR="$ROOT/dist"
STAGE_PARENT="$(mktemp -d "${TMPDIR:-/tmp}/pscl-stage.XXXXXX")"
trap 'rm -rf "$STAGE_PARENT"' EXIT
STAGE="$STAGE_PARENT/$VER"

[ -x "$PSCL_RUNTIME/bin/wine" ] || { echo "error: build Wine first (scripts/build-wine.sh)" >&2; exit 1; }
gpu="$PSCL_HOME/deps/pscl-gpu/x64"
for binary in d3d11.dll d3d12.dll d3d12core.dll nvcuda.dll d3d12fl.exe gpu_probe.exe; do
  [ -s "$gpu/$binary" ] || { echo "error: missing $binary (run scripts/build-gpu-deps.sh)" >&2; exit 1; }
done

mkdir -p "$STAGE/lib/pscl-gpu/x64" "$STAGE/licenses/wine" "$OUT_DIR"

cp "$ROOT"/wine/{AUTHORS,COPYING.LIB,LICENSE,NOTICES.md} "$STAGE/licenses/wine/"
sources="$PSCL_HOME/deps/src"
for project in dxvk nvcuda vkd3d-proton; do
  mkdir -p "$STAGE/licenses/$project"
  (
    cd "$sources/$project-pscl"
    if [[ "$project" == nvcuda ]]; then
      cp LICENSE.md "$STAGE/licenses/$project/"
    else
      cp LICENSE "$STAGE/licenses/$project/"
    fi
    # Preserve notices from bundled libraries, including nested submodules.
    find . -type d \( -name .git -o -name build -o -name build.w64 \) -prune -o \
      -type f \( -iname 'LICENSE*' -o -iname 'COPYING*' -o -name AUTHORS -o -name NOTICE \) \
      -exec cp --parents -t "$STAGE/licenses/$project" {} +
  )
done
cp -a "$PSCL_RUNTIME" "$STAGE/runtime"
mkdir -p "$STAGE"/{assets,bin,config,scripts,tools}
cp "$ROOT/assets/icon.svg" "$STAGE/assets/"
cp "$ROOT/bin"/{env.sh,photoshop-cl} "$STAGE/bin/"
cp "$ROOT/config"/{adobewine.xml,apps.txt,dxvk.conf,fonts.conf} "$STAGE/config/"
cp "$ROOT/tools/photoshop-smoke.jsx" "$STAGE/tools/"
cp "$ROOT"/{README.md,VERSION} "$STAGE/"
cp -a "$ROOT/scripts/fetch-deps.sh" "$ROOT/scripts/setup-prefix.sh" \
      "$ROOT/scripts/register-fonts.sh" "$ROOT/scripts/selawik-as-segoe.py" \
      "$ROOT/scripts/photoshop.py" "$ROOT/scripts/sync-assets.sh" "$STAGE/scripts/"
cp "$gpu"/{d3d11.dll,d3d12.dll,d3d12core.dll,nvcuda.dll,d3d12fl.exe,gpu_probe.exe} "$STAGE/lib/pscl-gpu/x64/"

# Wine embeds compile-time source paths in generated headers and binaries.
if LC_ALL=C grep -rqF -- "$HOME/" "$STAGE/runtime" "$STAGE/lib"; then
  echo "error: local home paths embedded in this build. Rebuild in a neutral directory before publishing." >&2
  exit 1
fi

TAR_NAME="$VER-linux-x86_64.tar.xz"
TAR="$OUT_DIR/$TAR_NAME"
tar --owner=0 --group=0 --numeric-owner -C "$STAGE_PARENT" -cJf "$TAR" "$VER"
( cd "$OUT_DIR" && sha256sum "$TAR_NAME" > "$TAR_NAME.sha256" )
echo "==> Packaged: $TAR ($(du -sh "$TAR" | cut -f1))"
