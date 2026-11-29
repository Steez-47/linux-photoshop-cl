#!/usr/bin/env bash
# Create or refresh the linux-photoshop-cl Wine prefix with full GPU acceleration,
# DirectML/Sensei shim, NVIDIA CUDA/NVAPI/NVENC/OptiX, core fonts, and Segoe UI.
# Safe to run repeatedly.
#
# Usage: scripts/setup-prefix.sh [--windows-fonts DIR] [--dpi N] [--display x11|wayland]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/bin/env.sh"

WINFONTS=""
DPI=""
DISPLAY_PREF=""

while [ $# -gt 0 ]; do
  case "$1" in
    --windows-fonts) WINFONTS="$2"; shift 2 ;;
    --dpi) DPI="$2"; shift 2 ;;
    --display) DISPLAY_PREF="$2"; shift 2 ;;
    *) echo "Usage: $0 [--windows-fonts DIR] [--dpi N] [--display x11|wayland]" >&2; exit 1 ;;
  esac
done

[ -x "$PSCL_RUNTIME/bin/wine" ] || {
  echo "error: Wine runtime not found at $PSCL_RUNTIME (run scripts/build-wine.sh first)" >&2
  exit 1
}
for t in winetricks cabextract curl; do
  command -v "$t" >/dev/null 2>&1 || { echo "error: $t is required" >&2; exit 1; }
done

DEPS="$PSCL_HOME/deps"
if [ ! -d "$DEPS/dxvk-3.1.1" ] || [ ! -d "$DEPS/vkd3d-proton-3.0.1" ] || [ ! -d "$DEPS/nvidia-libs-v1.0.2" ]; then
  "$ROOT/scripts/fetch-deps.sh"
fi
DXVK_DIR="$DEPS/dxvk-3.1.1"
VKD3D_DIR="$DEPS/vkd3d-proton-3.0.1"
NVLIBS_DIR="$DEPS/nvidia-libs-v1.0.2"

SYS="$WINEPREFIX/drive_c/windows/system32"
SYS32="$WINEPREFIX/drive_c/windows/syswow64"
SHARE="$PSCL_HOME/cache"
WINECACHE="${XDG_CACHE_HOME:-$HOME/.cache}/wine"
mkdir -p "$SHARE/gecko" "$SHARE/mono" "$WINECACHE"

get() {
  [ -f "$1" ] && echo "$3  $1" | sha256sum -c --quiet 2>/dev/null && return
  curl -fsSL --retry 3 -o "$1.part" "$2" && echo "$3  $1.part" | sha256sum -c --quiet && mv "$1.part" "$1"
}

echo "==> Ensuring wine-gecko & wine-mono caches..."
get "$SHARE/gecko/wine-gecko-2.47.4-x86.msi" \
    https://dl.winehq.org/wine/wine-gecko/2.47.4/wine-gecko-2.47.4-x86.msi \
    26cecc47706b091908f7f814bddb074c61beb8063318e9efc5a7f789857793d6
get "$SHARE/gecko/wine-gecko-2.47.4-x86_64.msi" \
    https://dl.winehq.org/wine/wine-gecko/2.47.4/wine-gecko-2.47.4-x86_64.msi \
    e590b7d988a32d6aa4cf1d8aa3aa3d33766fdd4cf4c89c2dcc2095ecb28d066f
get "$SHARE/mono/wine-mono-11.3.0-x86.msi" \
    https://dl.winehq.org/wine/wine-mono/11.3.0/wine-mono-11.3.0-x86.msi \
    df2dfc1665c2511882e7cabd56eafd0c0a3d94e5a7e86f969277f6c189d418d3
for f in "$SHARE"/gecko/*.msi "$SHARE"/mono/*.msi; do
  [ -e "$WINECACHE/${f##*/}" ] || ln -s "$f" "$WINECACHE/"
done

echo "==> Initializing 64-bit Wine prefix at $WINEPREFIX..."
[ -f "$WINEPREFIX/system.reg" ] || wineboot -i
wineserver -w

[ -d "$SYS/gecko/2.47.4" ] || {
  wine msiexec /i "$SHARE/gecko/wine-gecko-2.47.4-x86_64.msi" /qn || true
  wine msiexec /i "$SHARE/gecko/wine-gecko-2.47.4-x86.msi" /qn || true
}
[ -d "$WINEPREFIX/drive_c/windows/mono" ] || {
  wine msiexec /i "$SHARE/mono/wine-mono-11.3.0-x86.msi" /qn || true
}
wineserver -w

# Hardlink duplicate MSI caches to save ~184 MB per prefix
for c in "$WINEPREFIX"/drive_c/windows/Installer/*.msi; do
  [ -f "$c" ] || continue
  for f in "$SHARE"/gecko/*.msi "$SHARE"/mono/*.msi; do
    [ "$c" -ef "$f" ] || { [ "$(stat -c %s "$c")" = "$(stat -c %s "$f")" ] && cmp -s "$c" "$f" && ln -f "$f" "$c"; } || true
  done
done

echo "==> Installing d3dcompiler_47 & core Windows fonts..."
if [ ! -f "$WINEPREFIX/.pscl-d3dcompiler" ]; then
  winetricks -q d3dcompiler_47
  touch "$WINEPREFIX/.pscl-d3dcompiler"
fi

if [ ! -f "$WINEPREFIX/drive_c/windows/Fonts/arial.ttf" ]; then
  wtc="${XDG_CACHE_HOME:-$HOME/.cache}/winetricks"
  t="$(mktemp -d)"
  while read -r dir url sum; do
    mkdir -p "$wtc/$dir"
    get "$wtc/$dir/${url##*/}" "$url" "$sum"
    cabextract -q -L -d "$t" "$wtc/$dir/${url##*/}"
  done <<'EOF'
corefonts https://github.com/pushcx/corefonts/raw/master/andale32.exe 0524fe42951adc3a7eb870e32f0920313c71f170c859b5f770d82b4ee111e970
corefonts https://github.com/pushcx/corefonts/raw/master/arial32.exe 85297a4d146e9c87ac6f74822734bdee5f4b2a722d7eaa584b7f2cbf76f478f6
corefonts https://github.com/pushcx/corefonts/raw/master/arialb32.exe a425f0ffb6a1a5ede5b979ed6177f4f4f4fdef6ae7c302a7b7720ef332fec0a8
corefonts https://github.com/pushcx/corefonts/raw/master/comic32.exe 9c6df3feefde26d4e41d4a4fe5db2a89f9123a772594d7f59afd062625cd204e
corefonts https://github.com/pushcx/corefonts/raw/master/courie32.exe bb511d861655dde879ae552eb86b134d6fae67cb58502e6ff73ec5d9151f3384
corefonts https://github.com/pushcx/corefonts/raw/master/georgi32.exe 2c2c7dcda6606ea5cf08918fb7cd3f3359e9e84338dc690013f20cd42e930301
corefonts https://github.com/pushcx/corefonts/raw/master/impact32.exe 6061ef3b7401d9642f5dfdb5f2b376aa14663f6275e60a51207ad4facf2fccfb
corefonts https://github.com/pushcx/corefonts/raw/master/times32.exe db56595ec6ef5d3de5c24994f001f03b2a13e37cee27bc25c58f6f43e8f807ab
corefonts https://github.com/pushcx/corefonts/raw/master/trebuc32.exe 5a690d9bb8510be1b8b4fe49f1f2319651fe51bbe54775ddddd8ef0bd07fdac9
corefonts https://github.com/pushcx/corefonts/raw/master/verdan32.exe c1cb61255e363166794e47664e2f21af8e3a26cb6346eb8d2ae2fa85dd5aad96
corefonts https://github.com/pushcx/corefonts/raw/master/webdin32.exe 64595b5abc1080fba8610c5c34fab5863408e806aafe84653ca8575bed17d75a
tahoma https://downloads.sourceforge.net/corefonts/OldFiles/IELPKTH.CAB c1be3fb8f0042570be76ec6daa03a99142c88367c1bc810240b85827c715961a
EOF
  cp "$t"/*.ttf "$WINEPREFIX/drive_c/windows/Fonts/"
  rm -rf "$t"
fi

# Register patched WinRT classes (ToastNotificationManager, etc.)
wine regsvr32 /s windows.ui.dll || true

override() {
  wine reg add 'HKCU\Software\Wine\DllOverrides' /v "$1" /d native,builtin /f >/dev/null
}

echo "==> Installing DXVK 3.1.1, vkd3d-proton 3.0.1, d3d12shim, and GPU acceleration..."
for d in d3d8 d3d9 d3d10core d3d11 dxgi; do
  cp "$DXVK_DIR/x64/$d.dll" "$SYS/"
  cp "$DXVK_DIR/x32/$d.dll" "$SYS32/"
  override "$d"
done

for d in d3d12 d3d12core; do
  cp "$VKD3D_DIR/x64/$d.dll" "$SYS/"
  cp "$VKD3D_DIR/x86/$d.dll" "$SYS32/"
  override "$d"
done

# Overlay our custom patched GPU binaries if built via scripts/build-gpu-deps.sh
GPU="$DEPS/pscl-gpu/x64"
[ -d "$GPU" ] || GPU="$ROOT/lib/pscl-gpu/x64"
[ -f "$GPU/d3d12core.dll" ] && cp "$GPU/d3d12core.dll" "$SYS/"
[ -f "$GPU/d3d11.dll" ] && cp "$GPU/d3d11.dll" "$SYS/"

# DirectML / Adobe Sensei d3d12 shim (retries 1_0_CORE/GENERIC at 11_0)
if [ -f "$GPU/d3d12.dll" ]; then
  mv -f "$SYS/d3d12.dll" "$SYS/d3d12_vkd3d.dll"
  cp "$GPU/d3d12.dll" "$SYS/d3d12.dll"
elif command -v x86_64-w64-mingw32-gcc >/dev/null 2>&1; then
  mv -f "$SYS/d3d12.dll" "$SYS/d3d12_vkd3d.dll"
  x86_64-w64-mingw32-gcc -O2 -shared -o "$SYS/d3d12.dll" \
    "$ROOT/shims/d3d12/d3d12shim.c" "$ROOT/shims/d3d12/d3d12.def" -Wl,--enable-stdcall-fixup
fi

# Probe D3D12 feature level for Photoshop sniffer.exe
ENVKEY='HKCU\Environment'
wine reg delete "$ENVKEY" /v VKD3D_FEATURE_LEVEL /f >/dev/null 2>&1 || true
FL="$GPU/d3d12fl.exe"
[ -f "$FL" ] || FL="$PSCL_HOME/d3d12fl.exe"
if [ ! -f "$FL" ] && command -v x86_64-w64-mingw32-gcc >/dev/null 2>&1; then
  x86_64-w64-mingw32-gcc -O2 -o "$FL" "$ROOT/tools/d3d12fl/d3d12fl.c"
fi
if [ -f "$FL" ]; then
  levels="$(env -u VKD3D_FEATURE_LEVEL wine "$FL" 2>/dev/null | tr -d '\r')" && rc=0 || rc=$?
  echo "    D3D12 feature level probe: ${levels:-unknown} (rc=$rc)"
  if [ "$rc" = 2 ]; then
    wine reg add "$ENVKEY" /v VKD3D_FEATURE_LEVEL /d "${levels##* }" /f >/dev/null
    echo "    Set VKD3D_FEATURE_LEVEL=${levels##* } for Photoshop/Camera Raw GPU compatibility"
  fi
fi

# NVIDIA CUDA / NVENC / NVAPI / OptiX bridges
if [ -e /proc/driver/nvidia/version ]; then
  echo "==> Installing NVIDIA CUDA/NVAPI/NVENC/OptiX bridges..."
  printf '1\n' | "$NVLIBS_DIR/setup_nvlibs.sh" install
  [ -f "$GPU/nvcuda.dll" ] && cp --remove-destination "$GPU/nvcuda.dll" "$SYS/nvcuda.dll"
fi

echo "==> Applying Adobe compatibility registry settings..."
# Windows 11 (24H2 build 26100) globally; Photoshop.exe uses win10 to avoid PS 27 div-by-zero
wine winecfg /v win11 >/dev/null 2>&1
wine reg add 'HKCU\Software\Wine\AppDefaults\Photoshop.exe' /v Version /d win10 /f >/dev/null

# Acrobat Protected Mode off (AppContainer not implemented in Wine)
for v in bProtectedMode bEnableProtectedModeAppContainer; do
  wine reg add 'HKCU\Software\Adobe\Adobe Acrobat\DC\Privileged' /v "$v" /t REG_DWORD /d 0 /f >/dev/null
done

# WebView2 / CEF panels (Home screen, UXP/CEP panels, licensing) present through DirectComposition
# swapchains; only our patched Wine builtin dxgi/d3d11 implement composition swapchains.
for cef_app in msedgewebview2.exe CEPHtmlEngine.exe adobe_licensing_wf.exe adobe_licensing_wf_helper.exe; do
  wine reg add "HKCU\\Software\\Wine\\AppDefaults\\$cef_app\\DllOverrides" /v dxgi /d builtin /f >/dev/null
  wine reg add "HKCU\\Software\\Wine\\AppDefaults\\$cef_app\\DllOverrides" /v d3d11 /d builtin /f >/dev/null
done

# Graphics driver: allow both x11 and wayland (x11 first by default; wayland first if --display wayland)
if [ "$DISPLAY_PREF" = "wayland" ]; then
  wine reg add 'HKCU\Software\Wine\Drivers' /v Graphics /d wayland,x11 /f >/dev/null
else
  wine reg add 'HKCU\Software\Wine\Drivers' /v Graphics /d x11,wayland /f >/dev/null
fi
wine reg add 'HKCU\Software\Wine\X11 Driver' /v Decorated /d owned /f >/dev/null
wine reg add 'HKCU\Software\Wine\WineDbg' /v ShowCrashDialog /t REG_DWORD /d 0 /f >/dev/null

# HiDPI scaling
if [ -z "$DPI" ]; then
  DPI=$(xrdb -query 2>/dev/null | awk '/^Xft\.dpi:/ {printf "%d", $2}') || true
fi
case "$DPI" in ''|*[!0-9]*) DPI=96 ;; esac
[ "$DPI" -lt 96 ] && DPI=96
[ "$DPI" -gt 288 ] && DPI=288
wine reg add 'HKCU\Control Panel\Desktop' /v LogPixels /t REG_DWORD /d "$DPI" /f >/dev/null
wine reg add 'HKLM\System\CurrentControlSet\Hardware Profiles\Current\Software\Fonts' /v LogPixels /t REG_DWORD /d "$DPI" /f >/dev/null
echo "    UI scaling: $DPI DPI ($(( DPI * 100 / 96 ))%)"

# Segoe UI font (required by DirectWrite / Photoshop menu bar!)
if [ -n "$WINFONTS" ]; then
  [ -d "$WINFONTS" ] || { echo "error: not a folder: $WINFONTS" >&2; exit 1; }
  cp -n "$WINFONTS"/*.[tToO][tT][fFcC] "$WINEPREFIX/drive_c/windows/Fonts/" 2>/dev/null || true
elif [ ! -f "$WINEPREFIX/drive_c/windows/Fonts/segoeui.ttf" ]; then
  selawik=()
  if [ -d "$DEPS/selawik" ]; then
    mapfile -t selawik < <(ls "$DEPS"/selawik/*.ttf 2>/dev/null || true)
  fi
  if [ "${#selawik[@]}" -eq 0 ]; then
    mapfile -t selawik < <(fc-list -f '%{file}\n' :family=Selawik 2>/dev/null || true)
  fi
  if [ "${#selawik[@]}" -gt 0 ]; then
    python3 "$ROOT/scripts/selawik-as-segoe.py" "$WINEPREFIX/drive_c/windows/Fonts" "${selawik[@]}" >/dev/null
    echo "    Synthesized Segoe UI family from Microsoft Selawik."
  else
    echo "    warning: Segoe UI missing (pass --windows-fonts DIR or run scripts/fetch-deps.sh)" >&2
  fi
fi

"$ROOT/scripts/register-fonts.sh"
wineserver -w
echo "==> Prefix ready: $WINEPREFIX ($(wine --version))"
