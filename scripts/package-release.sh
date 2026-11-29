#!/usr/bin/env bash
# Package a portable linux-photoshop-cl runtime tarball (Wine fork + patched GPU stack + CLI).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/bin/env.sh"

VER="${1:-wine-11.20-pscl-$(date +%Y%m%d)}"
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

mkdir -p "$STAGE/lib/pscl-gpu/x64" "$OUT_DIR"

cp -a "$PSCL_RUNTIME" "$STAGE/runtime"
cp -a "$ROOT/bin" "$ROOT/config" "$ROOT/shims" "$ROOT/tools" "$STAGE/"
mkdir -p "$STAGE/scripts"
cp -a "$ROOT/scripts/fetch-deps.sh" "$ROOT/scripts/setup-prefix.sh" \
      "$ROOT/scripts/register-fonts.sh" "$ROOT/scripts/selawik-as-segoe.py" \
      "$ROOT/scripts/sync-assets.sh" "$STAGE/scripts/"
if [ -d "$PSCL_HOME/deps/pscl-gpu/x64" ]; then
  cp -a "$PSCL_HOME/deps/pscl-gpu/x64/"* "$STAGE/lib/pscl-gpu/x64/"
fi

TAR_NAME="$VER-linux-x86_64.tar.xz"
TAR="$OUT_DIR/$TAR_NAME"
tar -C "$STAGE_PARENT" -cJf "$TAR" "$VER"
( cd "$OUT_DIR" && sha256sum "$TAR_NAME" > "$TAR_NAME.sha256" )
echo "==> Packaged: $TAR ($(du -sh "$TAR" | cut -f1))"
