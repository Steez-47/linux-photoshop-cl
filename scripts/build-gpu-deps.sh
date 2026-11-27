#!/usr/bin/env bash
# Build patched GPU translation layers & shims into $PSCL_HOME/deps/pscl-gpu/x64:
#   - vkd3d-proton 3.0.1 (patched: export shared buffers for Adobe D3D12/CUDA interop)
#   - DXVK 3.1.1 d3d11.dll (patched: NVIDIA swapchain cap release, Intel dev info, WinRT interop)
#   - nvcuda.dll (patched: D3D11 interop and Wine D3DKMT handles)
#   - d3d12.dll shim (retries D3D_FEATURE_LEVEL_1_0_CORE/GENERIC at 11_0 for DirectML / Adobe Sensei)
#   - d3d12fl.exe (feature-level probe for sniffer.exe)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/bin/env.sh"

DEPS="${1:-$PSCL_HOME/deps}"
SRC="$DEPS/src"
OUT="$DEPS/pscl-gpu/x64"
mkdir -p "$SRC" "$OUT"

if ! command -v meson >/dev/null || ! command -v ninja >/dev/null; then
  [ -x "$DEPS/venv/bin/meson" ] || { python3 -m venv "$DEPS/venv"; "$DEPS/venv/bin/pip" -q install meson ninja; }
  export PATH="$DEPS/venv/bin:$PATH"
fi

apply_patch_strict() {
  local repo="$1" p="$2"
  if git -C "$repo" apply --reverse --check "$p" 2>/dev/null; then
    return 0
  fi
  git -C "$repo" apply --check "$p" || { echo "error: patch failed to apply cleanly: $p" >&2; exit 1; }
  git -C "$repo" apply "$p"
}

echo "==> Building patched vkd3d-proton 3.0.1 (d3d12core.dll)..."
V="$SRC/vkd3d-proton-pscl"
if [ ! -d "$V" ]; then
  git clone -q --branch v3.0.1 --depth 1 https://github.com/HansKristian-Work/vkd3d-proton.git "$V"
  git -C "$V" submodule update -q --init --recursive --depth 1
fi
for p in "$ROOT"/patches/deps/vkd3d-proton-3.0.1-*.patch; do
  apply_patch_strict "$V" "$p"
done
meson setup --reconfigure --cross-file "$V/build-win64.txt" --buildtype release --strip -Denable_tests=false \
  "$V/build" "$V" >/dev/null 2>&1 || \
  meson setup --cross-file "$V/build-win64.txt" --buildtype release --strip -Denable_tests=false \
  "$V/build" "$V" >/dev/null
ninja -C "$V/build" >/dev/null
cp "$V/build/libs/d3d12core/d3d12core.dll" "$OUT/"
x86_64-w64-mingw32-strip "$OUT/d3d12core.dll"

echo "==> Building patched DXVK 3.1.1 (d3d11.dll)..."
D="$SRC/dxvk-pscl"
if [ ! -d "$D" ]; then
  git clone -q --branch v3.1.1 --depth 1 https://github.com/doitsujin/dxvk.git "$D"
  git -C "$D" submodule update -q --init --recursive --depth 1
fi
for p in "$ROOT"/patches/deps/dxvk-3.1.1-*.patch; do
  apply_patch_strict "$D" "$p"
done
[ -d "$D/build.w64" ] || meson setup --cross-file "$D/build-win64.txt" --buildtype release --strip "$D/build.w64" "$D" >/dev/null
ninja -C "$D/build.w64" src/d3d11/d3d11.dll >/dev/null
x86_64-w64-mingw32-strip -o "$OUT/d3d11.dll" "$D/build.w64/src/d3d11/d3d11.dll"

echo "==> Building patched nvcuda.dll (CUDA + D3D11/D3DKMT interop)..."
N="$SRC/nvcuda-pscl"
if [ ! -d "$N" ]; then
  git clone -q https://github.com/SveSop/nvcuda.git "$N"
  git -C "$N" checkout -q d4c0fca9c570fa47fcf16a527e292d1e64772af6
fi
for p in "$ROOT"/patches/deps/nvcuda-d4c0fca-*.patch; do
  apply_patch_strict "$N" "$p"
done
(
  cd "$N"
  winegcc -m64 --no-gnu-unique -D__WINESRC__ -mwindows -shared -Iinclude -Idlls/nvcuda -O2 \
    -o "$OUT/nvcuda.dll" dlls/nvcuda/internal.c dlls/nvcuda/nvcuda.c dlls/nvcuda/function_mappings.c \
    dlls/nvcuda/encryption.c dlls/nvcuda/d3d.c dlls/nvcuda/nvcuda.spec -ldl -lpthread -lgdi32
)
mv "$OUT/nvcuda.dll.so" "$OUT/nvcuda.dll" 2>/dev/null || true
strip "$OUT/nvcuda.dll"

echo "==> Building d3d12shim (DirectML / Adobe Sensei 1_0_CORE -> 11_0) and d3d12fl.exe..."
x86_64-w64-mingw32-gcc -O2 -shared -o "$OUT/d3d12.dll" \
  "$ROOT/shims/d3d12/d3d12shim.c" "$ROOT/shims/d3d12/d3d12.def" -Wl,--enable-stdcall-fixup
x86_64-w64-mingw32-strip "$OUT/d3d12.dll"

x86_64-w64-mingw32-gcc -O2 -o "$OUT/d3d12fl.exe" "$ROOT/tools/d3d12fl/d3d12fl.c"
x86_64-w64-mingw32-strip "$OUT/d3d12fl.exe"

if [ -f "$ROOT/tools/gpu_probe/gpu_probe.c" ]; then
  x86_64-w64-mingw32-gcc -O2 -o "$OUT/gpu_probe.exe" "$ROOT/tools/gpu_probe/gpu_probe.c" -ldxguid -luuid
  x86_64-w64-mingw32-strip "$OUT/gpu_probe.exe"
fi

ls -lh "$OUT"
