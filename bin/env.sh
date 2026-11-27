#!/usr/bin/env bash
# shellcheck shell=bash
# Linux Photoshop Compatibility Layer (linux-photoshop-cl) environment.
# Source this file; it never touches a system-wide Wine installation.
#
# Key environment variables:
#   PSCL_HOME        Data, runtime, deps, cache, and default prefix location
#                    (default: ${XDG_DATA_HOME:-~/.local/share}/photoshop-cl)
#   WINEPREFIX       Windows prefix (default: $PSCL_HOME/prefix)
#   PSCL_DISPLAY     Display driver mode: auto | x11 | wayland (default: x11)
#                    (x11/XWayland has the broadest compatibility for installers & CEF;
#                     set PSCL_DISPLAY=wayland to run native winewayland.drv)

if [ -n "${BASH_SOURCE[0]:-}" ]; then _pscl_env="${BASH_SOURCE[0]}"
elif [ -n "${ZSH_VERSION:-}" ]; then eval '_pscl_env="${(%):-%x}"'
else _pscl_env="$0"; fi

PSCL_SRC="$(cd "$(dirname "$_pscl_env")/.." && pwd)"
unset _pscl_env

PSCL_HOME="${PSCL_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/photoshop-cl}"
export PSCL_SRC PSCL_HOME
# Compatibility aliases for helper scripts
export ADOBEWINE_SRC="$PSCL_SRC"
export ADOBEWINE_HOME="$PSCL_HOME"

export WINEPREFIX="${WINEPREFIX:-$PSCL_HOME/prefix}"

if [ -x "$PSCL_SRC/runtime/bin/wine" ]; then
  PSCL_RUNTIME="$PSCL_SRC/runtime"
else
  PSCL_RUNTIME="$PSCL_HOME/runtime"
fi
export PSCL_RUNTIME
export ADOBEWINE_RUNTIME="$PSCL_RUNTIME"

export PATH="$PSCL_RUNTIME/bin:$PATH"
export WINEARCH=win64
export WINEDEBUG="${WINEDEBUG:--all,+err}"
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-winemenubuilder.exe=d}"
export FONTCONFIG_FILE="${FONTCONFIG_FILE:-$PSCL_SRC/config/fonts.conf}"

mkdir -p "$PSCL_HOME/logs" "$PSCL_HOME/cache/shaders"
export DXVK_LOG_PATH="$PSCL_HOME/logs"
export DXVK_CONFIG_FILE="${DXVK_CONFIG_FILE:-$PSCL_SRC/config/dxvk.conf}"
export VKD3D_SHADER_CACHE_PATH="${VKD3D_SHADER_CACHE_PATH:-$PSCL_HOME/cache/shaders}"
export DXVK_SHADER_CACHE_PATH="${DXVK_SHADER_CACHE_PATH:-$PSCL_HOME/cache/shaders}"
export DXVK_STATE_CACHE_PATH="${DXVK_STATE_CACHE_PATH:-$PSCL_HOME/cache/shaders}"

# Performance tuning from our Wine fork patches:
# - Warm-page large heap block cache (>= 1 MiB) eliminates millions of Linux page faults
#   during Photoshop canvas zoom/pan and large scratch allocations.
export NEUTRON_HEAP_LARGE_CACHE="${NEUTRON_HEAP_LARGE_CACHE:-1}"
# - Native kernel ntsync is automatically used by Wine 11.20 when /dev/ntsync is readable.

# Display driver selection:
# When PSCL_DISPLAY=wayland, unset DISPLAY so Wine's native winewayland.drv is selected.
# When PSCL_DISPLAY=x11 (or unset/auto with DISPLAY present), Wine uses winex11.drv (or XWayland).
case "${PSCL_DISPLAY:-auto}" in
  wayland)
    unset DISPLAY
    ;;
  x11)
    unset WAYLAND_DISPLAY
    ;;
  auto)
    ;;
esac

# Hybrid laptops (Intel/AMD iGPU + NVIDIA dGPU): render on the NVIDIA GPU.
if [ "${PSCL_NVIDIA_OFFLOAD:-auto}" = 1 ] || {
     [ "${PSCL_NVIDIA_OFFLOAD:-auto}" = auto ] &&
     [ -e /proc/driver/nvidia/version ] &&
     [ "$(ls -d /sys/class/drm/card[0-9] 2>/dev/null | wc -l)" -gt 1 ]; }; then
  export __NV_PRIME_RENDER_OFFLOAD=1
  export __GLX_VENDOR_LIBRARY_NAME=nvidia
  export __VK_LAYER_NV_optimus=NVIDIA_only
fi

if [ -e /proc/driver/nvidia/version ]; then
  export DXVK_ENABLE_NVAPI="${DXVK_ENABLE_NVAPI:-1}"
fi

# AMD OpenCL compiler compatibility for Adobe GPU kernels
export AMD_OCL_BUILD_OPTIONS_APPEND="${AMD_OCL_BUILD_OPTIONS_APPEND--Wf,-Wno-error=incompatible-pointer-types}"

# Creative Cloud and Adobe background helpers exhibit use-after-free on heap blocks;
# our heap quarantine patch isolates freed blocks in these processes.
export WINE_HEAP_QUARANTINE="${WINE_HEAP_QUARANTINE-Creative Cloud.exe;Creative Cloud Helper.exe;Creative Cloud UI Helper.exe;Adobe Desktop Service.exe;node.exe;CCXProcess.exe;CoreSync.exe;CRLogTransport.exe;HDHelper.exe;AdobeIPCBroker.exe;AdobeUpdateService.exe;Set-up.exe}"
