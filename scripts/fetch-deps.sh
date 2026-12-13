#!/usr/bin/env bash
# Fetch pinned GPU translation layers (DXVK 3.1.1, vkd3d-proton 3.0.1, nvidia-libs 1.0.2)
# and Microsoft Selawik (for automatic Segoe UI synthesis on Linux).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/bin/env.sh"

D="$PSCL_HOME/deps"
mkdir -p "$D"
cd "$D"

fetch_tar() {
  local url="$1" sum="$2"
  local f="${url##*/}"
  if [[ -d "${f%.tar.*}" && "$(cat "$f.ok" 2>/dev/null || true)" = "$sum" ]]; then
    return
  fi
  if [ ! -f "$f" ]; then
    curl -fL --retry 3 -o "$f.part" "$url"
    mv "$f.part" "$f"
  fi
  echo "$sum  $f" | sha256sum -c --quiet || { echo "checksum mismatch: $f" >&2; rm -f "$f"; exit 1; }
  tar --no-same-owner -xf "$f"
  echo "$sum" > "$f.ok"
  rm -f "$f"
}

# DXVK 3.1.1: Direct3D 8-11 -> Vulkan
fetch_tar \
  https://github.com/doitsujin/dxvk/releases/download/v3.1.1/dxvk-3.1.1.tar.gz \
  40565b4a724aadc4433fa4e010b4b23916d9b1f1baeee64e17186db94f54e608

# vkd3d-proton 3.0.1: Direct3D 12 -> Vulkan
fetch_tar \
  https://github.com/HansKristian-Work/vkd3d-proton/releases/download/v3.0.1/vkd3d-proton-3.0.1.tar.zst \
  3cf2315522af5e43605ef6d3c41dad91387040bf97199934f3f7ab76caaa2f0c

# SveSop nvidia-libs 1.0.2: CUDA / NVENC / NVAPI / OptiX bridges for NVIDIA GPUs
fetch_tar \
  https://github.com/SveSop/nvidia-libs/releases/download/v1.0.2/nvidia-libs-v1.0.2.tar.xz \
  01e8bb6368d088e22d8e8f1d02497214e8db436476021725ef0c0707b7cb1738

# Microsoft Selawik 1.01 (open metric-compatible substitute for Segoe UI)
if [ ! -d "$D/selawik" ] || [ -z "$(ls "$D/selawik"/*.ttf 2>/dev/null || true)" ]; then
  mkdir -p "$D/selawik"
  curl -fL --retry 3 -o "$D/Selawik_Release.zip.part" \
    https://github.com/microsoft/Selawik/releases/download/1.01/Selawik_Release.zip
  echo "3f62c51e05e3b5a1e6241cf92a371f0be2ea1183aa87b30718bbd40832a8d423  Selawik_Release.zip.part" | sha256sum -c --quiet
  mv "$D/Selawik_Release.zip.part" "$D/Selawik_Release.zip"
  unzip -qo -j "$D/Selawik_Release.zip" '*.ttf' -d "$D/selawik"
  rm -f "$D/Selawik_Release.zip"
fi

echo "dependencies ready in $D"
