#!/usr/bin/env bash
# Package a portable linux-photoshop-cl runtime tarball (Wine fork + patched GPU stack + CLI).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/bin/env.sh"

VER="${1:-wine-11.20-pscl-$(date +%Y%m%d)}"
OUT_DIR="$ROOT/dist"
STAGE="$PSCL_HOME/build/stage/$VER"

[ -x "$PSCL_RUNTIME/bin/wine" ] || { echo "error: build Wine first (scripts/build-wine.sh)" >&2; exit 1; }

rm -rf "$STAGE"
mkdir -p "$STAGE/lib/pscl-gpu/x64" "$OUT_DIR"

cp -a "$PSCL_RUNTIME" "$STAGE/runtime"
cp -a "$ROOT/bin" "$ROOT/config" "$ROOT/shims" "$ROOT/tools" "$STAGE/"
mkdir -p "$STAGE/scripts"
cp -a "$ROOT/scripts/fetch-deps.sh" "$ROOT/scripts/setup-prefix.sh" \
      "$ROOT/scripts/register-fonts.sh" "$ROOT/scripts/selawik-as-segoe.py" "$STAGE/scripts/"
if [ -d "$PSCL_HOME/deps/pscl-gpu/x64" ]; then
  cp -a "$PSCL_HOME/deps/pscl-gpu/x64/"* "$STAGE/lib/pscl-gpu/x64/"
fi

TAR="$OUT_DIR/$VER-linux-x86_64.tar.xz"
tar -C "$(dirname "$STAGE")" -cJf "$TAR" "$VER"
sha256sum "$TAR" > "$TAR.sha256"
echo "==> Packaged: $TAR ($(du -sh "$TAR" | cut -f1))"
