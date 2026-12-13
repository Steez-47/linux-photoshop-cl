#!/usr/bin/env bash
# Build our Wine fork (in ./wine) and install it into $PSCL_RUNTIME.
# Usage: scripts/build-wine.sh [--clean] [--jobs N] [--prefix DIR] [--debug-symbols]
# Installed binaries are stripped (about 1.3 GB smaller, in the runtime and again in each
# prefix); the build tree keeps its symbols. --debug-symbols installs them unstripped.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/bin/env.sh"

JOBS="$(nproc)"
CLEAN=0
STRIP_FLAGS="-s"
PREFIX="$PSCL_RUNTIME"

while [ $# -gt 0 ]; do
  case "$1" in
    --clean) CLEAN=1; shift ;;
    --jobs|-j) JOBS="$2"; shift 2 ;;
    --prefix) PREFIX="$2"; shift 2 ;;
    --debug-symbols) STRIP_FLAGS=""; shift ;;
    [0-9]*) JOBS="$1"; shift ;;
    *) echo "Usage: $0 [--clean] [--jobs N] [--prefix DIR] [--debug-symbols]" >&2; exit 1 ;;
  esac
done

for tool in git make gcc flex bison i686-w64-mingw32-gcc x86_64-w64-mingw32-gcc; do
  command -v "$tool" >/dev/null || { echo "error: Wine build requires $tool" >&2; exit 1; }
done

SRC="$ROOT/wine"
BUILD="$PSCL_HOME/build/wine"
mkdir -p "$PSCL_HOME/build" "$PREFIX"

"$ROOT/scripts/prepare-wine.sh"

# Ensure OpenCL headers are available for our OpenCL/D3D11 sharing patches.
if [ -d /usr/include/CL ]; then
  OCL_INC=""
else
  OCL_DIR="$PSCL_HOME/build/OpenCL-Headers"
  [ -d "$OCL_DIR" ] || git clone --depth 1 https://github.com/KhronosGroup/OpenCL-Headers.git "$OCL_DIR"
  OCL_INC="-I$OCL_DIR"
fi

if [ -n "$OCL_INC" ]; then
  export CPPFLAGS="$OCL_INC ${CPPFLAGS:-}"
fi

if command -v ccache >/dev/null 2>&1; then
  export CC="ccache gcc"
  export x86_64_CC="ccache x86_64-w64-mingw32-gcc"
  export i386_CC="ccache i686-w64-mingw32-gcc"
fi

if [ "$CLEAN" = 1 ]; then
  rm -rf "$BUILD"
fi
mkdir -p "$BUILD"
cd "$BUILD"

if [ ! -f Makefile ]; then
  echo "==> Configuring Wine fork (WoW64 i386+x86_64, ntsync, Wayland + X11, Vulkan, OpenCL)..."
  "$SRC/configure" \
    --prefix="$PREFIX" \
    --enable-archs=i386,x86_64 \
    --disable-tests
fi

echo "==> Building Wine fork with $JOBS jobs..."
make -j"$JOBS"

echo "==> Installing Wine fork to $PREFIX..."
make install -j"$JOBS" INSTALL_PROGRAM_FLAGS="$STRIP_FLAGS"
[ -e "$PREFIX/bin/wine64" ] || ln -s wine "$PREFIX/bin/wine64"

# The launcher can overlap Wine startup and CUPS discovery with asset sync.
x86_64-w64-mingw32-gcc -Os -s -mwindows -nostdlib -Wl,-e,start \
  "$ROOT/tools/prime-print.c" -lkernel32 -o "$PREFIX/bin/pscl-prime-print.exe"

echo "==> Built: $("$PREFIX/bin/wine" --version)"
