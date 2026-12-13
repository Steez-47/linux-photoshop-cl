# Linux Photoshop Compatibility Layer (`linux-photoshop-cl`)

An experimental Wine 11.20 build and launcher for **Windows Photoshop on x86-64 Linux**. Bring your own licensed installer and Adobe account. This project is independent of Adobe and does not include Photoshop.

## Download v0.1.0

Get the **[Linux x86-64 runtime and SHA-256 checksum](https://github.com/Steez-47/linux-photoshop-cl/releases/tag/v0.1.0)**. This build targets Fedora 45. Other distributions may need a source build if their system libraries differ. Keep the extracted directory in a permanent location if you create desktop shortcuts.

Setup downloads third-party dependencies. Install Bash, Python 3, Winetricks, cabextract, curl, tar, zstd, xz, unzip, fontconfig and a Vulkan-capable graphics driver first. Run these commands as your regular user from the download directory.

```bash
sha256sum -c linux-photoshop-cl-v0.1.0-linux-x86_64.tar.xz.sha256
tar -xf linux-photoshop-cl-v0.1.0-linux-x86_64.tar.xz
cd linux-photoshop-cl-v0.1.0
./bin/photoshop-cl doctor
./bin/photoshop-cl setup
./bin/photoshop-cl install /path/to/Set-up.exe
./bin/photoshop-cl versions
./bin/photoshop-cl photoshop
```

Use a dedicated Wine prefix. The default is `~/.local/share/photoshop-cl/prefix`. An existing `WINEPREFIX` overrides it. To isolate a test, pass `--prefix "$HOME/ps-test"` before each command, including `setup`. Install and launch rename Adobe’s CEF sign-in helper to `.disabled` to request a browser fallback. This affects other Adobe apps in the same prefix. Sign-in may still fail.

## Compatibility

Tests on Fedora 45 KDE with an NVIDIA RTX 4070 SUPER (driver 615.78.08) used a copy of an existing prefix. The GPU checks ran on XWayland. New installations and sign-in need separate testing.

| Photoshop | GPU probe and Adobe sniffer | Editing and file I/O |
|---|---|---|
| 2026, file version 27.10.0.26 | Passed | Passed on XWayland and native Wayland. Created and filled a layer, saved and reopened a two-layer PSD, exported a PNG and verified all 4,096 pixels. |
| 2025, file version 26.11.2.31 | Passed | Incomplete. The app opened, but Adobe error 12000 and a clipboard warning appeared on XWayland. The editing test did not finish on either display backend. |
| Other releases, including CC, CS and 32-bit editions | Untested | Untested. The launcher can discover additional layouts. |

A passing GPU probe checks a subset of APIs. It does not verify sign-in, every tool, Camera Raw, AI services, plug-ins or tablet support. Use copies of important work. For incompatible plug-ins, use separate prefixes and set `PSCL_ASSETS_DIR` to a different assets folder for each.

### Choose a release

```bash
./bin/photoshop-cl versions
./bin/photoshop-cl --version 2025 photoshop
./bin/photoshop-cl --version 27.10 gpu-test
./bin/photoshop-cl --version 2026 desktop
```

The star marks the selected installation. The launcher scans the Adobe folders under both `Program Files` and `Program Files (x86)`. It prefers stable dated releases, then older CC and CS layouts, and leaves beta builds last. You can also select a folder name such as `"Adobe Photoshop CS6"` or the complete path printed after the version number. Missing and ambiguous selections stop with an error. A desktop shortcut remembers the prefix and any explicit selection.

### Help verify a version

1. Use a fresh prefix for an isolated install. Pass the same `--prefix "$HOME/ps-test"` before each command in Quick Start. Record installation, sign-in, launch and relaunch separately.
2. Run `versions`, then `--version ID doctor` and `--version ID gpu-test`. Check the sniffer result for that installation. Older releases may lack a sniffer.
3. In Photoshop, choose **File → Scripts → Browse** and select [the smoke test](tools/photoshop-smoke.jsx). It creates a small layered PSD and a PNG in a new temporary folder. It closes only its test document and reports the result and folder. Check that the PNG is a solid blue 64 × 64 image (`#336699`).
4. Report your results using the [compatibility issue template](https://github.com/Steez-47/linux-photoshop-cl/issues/new?template=compatibility.md). Remove personal information, document names, tokens and local paths from logs first.

Run `python3 -B -m unittest discover -s tests -v` to check the launcher without Adobe software. These tests use simulated installations.

## What's inside

- **`wine/`** — Separate checkout of **`wine-11.20`** (`photoshop-cl` branch) carrying **202 patches** consolidated and improved from `PhialsBasement/wine-adobe-installers`, `stardazed/wine-patches`, `le-birnes/LinDobe`, and `Nico-LaFoucate/neutron-wine`, plus our own Fedora 45 / binutils 2.45+ preloader fix:
  - **Adobe Installer & XML/MSHTML fixes**: Embedded XML declaration tolerance (`libxml2`/`msxml3`), MSHTML `FEATURE_BROWSER_EMULATION` / `queryCommandSupported` / `MutationObserver` / `atob`/`btoa` / `createTreeWalker`, JScript `Object.entries`/`values`/`assign` & surrogate pairs, `msvcrt` `_FindAndUnlinkFrame` NULL guard, MSI rollback/patch fixes, `appxdeploymentclient`.
  - **Direct3D 12, DirectComposition, DXGI, DXCore & OpenCL**: DXGI composition swapchains & DirectComposition visual/target bridge, `dxcore` adapter properties (`IsHardware`, `IsDetachable`, `IsIntegrated`), D3DKMT vblank & host-fd shared handle escapes, Vulkan Win32 memory handles, OpenCL `clCreateCommandQueueWithProperties` & OpenCL/D3D11 buffer sharing, non-fatal `winevulkan` thunk asserts.
  - **Direct2D, DirectWrite & GDI+**: `DrawGeometryRealization` on bitmap targets, analytic curve coverage, multisampled targets, command list playback, shader compile-once-per-process, `IDWriteTextLayout::HitTestPoint`, quarter-pixel glyph positioning, fast 32bpp ARGB alpha-blending, Bézier subdivision & ear-clip fallback.
  - **High-Throughput Performance**:
    - Native kernel **`ntsync`** (`/dev/ntsync`, built into Wine 11.20).
    - **Warm-page large heap cache** (`NEUTRON_HEAP_LARGE_CACHE=1`, default on): retains freed ≥1 MiB allocations (dropping ones that go unused) to eliminate millions of Linux zero-page faults during canvas zoom/pan (**126× faster** in 400×4 MB allocation benchmarks: `5.7 ms` vs `718.1 ms`).
    - **Lock-free SRWLock / ConditionVariable wake fastpath** (`dlls/ntdll/sync.c`) for 300+ thread Adobe/CEF workloads.
    - **Cheap case-insensitive string compares**: `_wcsicmp` no longer reference-counts the locale on every call (`60 → 17 ns`; with 6 threads `710 → 18 ns`).
    - **Single-call TLS initialization**, fast PE datafile version queries (`GetFileVersionInfo`), and raised MSVCRT `FILE*` stream table cap (`512 → 8192`).
  - **Wayland (`winewayland.drv`) & Desktop Polish**: Layered alpha sanitization, no-activate floating tool/palette windows, managed tool popups, DnD non-blocking read timeout, high-resolution scroll wheel notch accumulator, CapsLock/NumLock sync, initial client viewport destination, persistent cursor across cross-process CEF handles, custom Wayland `app_id`, XInput2 WinTab pen/tablet support, and XDG Desktop Portal native file dialogs.
- **Patched GPU Stack (`patches/deps/`, `shims/d3d12/`, `scripts/build-gpu-deps.sh`)**:
  - **DXVK 3.1.1** (patched: NVIDIA swapchain cap release past 192 live swapchains, Intel device info counter, WinRT surface interop).
  - **vkd3d-proton 3.0.1** (patched: export shared committed buffers for D3D12/CUDA interop).
  - **`d3d12shim`** (`shims/d3d12/`): transparently retries `D3D_FEATURE_LEVEL_1_0_CORE` / `1_0_GENERIC` at `11_0` so **DirectML / Adobe Sensei** AI features initialize on vkd3d-proton.
  - **SveSop `nvidia-libs` 1.0.2 + patched `nvcuda.dll`**: CUDA + D3D11/D3DKMT interop, NVAPI, NVENC (`nvencodeapi64`, `nvcuvid`), and OptiX (`nvoptix`).
  - **Automatic Segoe UI synthesis**: downloads Microsoft's open-source Selawik font and synthesizes the `Segoe UI` family (`scripts/selawik-as-segoe.py`) so DirectWrite and Photoshop's menu bar work out of the box without copying Windows fonts.

## Quick Start

If you downloaded the runtime, skip to step 2.

### 1. Build the Wine fork and patched GPU stack from source

Install Git, GCC/G++, Make, Flex, Bison, the i686 and x86_64 MinGW-w64 toolchains (including C++ and binutils), Meson, Ninja, glslang and Wine's build dependencies for your distribution. Include development headers for Vulkan, X11, Wayland, FreeType, fontconfig, OpenCL and CUPS. Review the Wine configure output for missing features.

The [full source archive](https://github.com/Steez-47/linux-photoshop-cl/releases/download/v0.1.0/linux-photoshop-cl-v0.1.0-source.tar.xz) includes patched Wine, GPU sources and their submodules. Extract it, enter its directory and run `export PSCL_HOME="$PWD/build-home"` before building. Keep that setting for subsequent commands. The `SOURCES` file records the revisions. The build applies the GPU patches and downloads setup dependencies.

On a fresh Git clone or with GitHub’s automatic source archives, the build downloads the pinned Wine 11.20 source and applies the patch series. Run `./scripts/prepare-wine.sh` to do just this step. An existing developer checkout under `wine/` is left intact. When updating a generated checkout, move it aside before rebuilding with `build --clean` if the patch series changed.

```bash
./bin/photoshop-cl build
```

(Or build individual stages with `./scripts/build-wine.sh`, `./scripts/fetch-deps.sh`, and `./scripts/build-gpu-deps.sh`.)

Enable kernel `ntsync` for maximum synchronization performance:

```bash
sudo modprobe ntsync
```

### 2. Initialize the Wine prefix

```bash
./bin/photoshop-cl setup
# Optional: supply Windows fonts or custom HiDPI scaling
./bin/photoshop-cl setup --windows-fonts /mnt/windows/Windows/Fonts --dpi 144
```

### 3. Install Adobe Photoshop

```bash
# Interactive installer from your own Adobe distribution:
./bin/photoshop-cl install /path/to/Set-up.exe

# For installers that accept --silent=1:
./bin/photoshop-cl install --silent /path/to/Set-up.exe
```

### 4. Launch Photoshop and check hardware acceleration

```bash
# Launch Photoshop (X11/XWayland default):
./bin/photoshop-cl photoshop

# Launch using native Wayland (winewayland.drv):
./bin/photoshop-cl --wayland photoshop

# Verify ntsync, Vulkan, D3D12 12_1, DirectML 1_0_CORE, CUDA, OpenCL, and Photoshop sniffer.exe:
./bin/photoshop-cl doctor
./bin/photoshop-cl gpu-test

# Install the application menu entry, Desktop shortcut, and Desktop "Photoshop" folder:
./bin/photoshop-cl desktop
```

### Fonts, plug-ins and other assets

Fonts installed on your Linux system (anything `fc-list` shows) are available in Photoshop without copying.

Run `photoshop-cl desktop` to create a Desktop link to `~/Documents/Photoshop`. Drop plug-ins in `Plug-ins/`, brushes in `Brushes/` and other assets in the folders listed in `README.txt`. The next launch syncs all detected versions, even when you select just one. Run `photoshop-cl sync-assets` to sync immediately.

Sync skips existing files it does not manage. Removing a source file also removes its synced copies. Only use plug-ins and scripts you trust. Extract packages or install them separately.

### What the launcher does for speed

Photoshop 2026 on XWayland reached the splash screen in **3.82 s** (previously 5.70 s) and mapped its main window in **10.21 s** (previously 13.43 s). These are medians from three alternating launches per build on the same cloned prefix with Wine stopped between runs. Window appearance does not measure when every tool is ready.

The shared DirectWrite factory now reuses font collections. The launcher starts Wine and printer discovery during asset sync. Set `PSCL_PRIME_PRINT=0` to run discovery at the usual time. On native Wayland, Wine now waits until the desktop exists to start its desktop clipboard thread. The Layers panel popup also respects Photoshop’s exclusion rectangle so releasing the opening click leaves the adjustment menu open.

Earlier launcher measurements, against the previous build (six alternating launches each, medians): first window `6.3 → 5.1 s`, usable `16.7 → 15.3 s`, idle CPU `9.2% → 3.1%` of one core, processes left after quitting `13 → 0`.

`photoshop-cl photoshop` applies these automatically. Each has an environment variable to turn it off.

| Behaviour | Effect measured (Ryzen 5 7600, RTX 4070 SUPER, 899 synced fonts) | Opt out |
|---|---|---|
| Synced fonts live in Adobe's shared font folder, which Wine does not scan in every process. Fonts that clash with a different host font are also installed system-wide. | Usable window `15.4 → 14.6 s`; all 1,785 font styles render pixel-identically | `PSCL_FONTS_SYSTEMWIDE=1` |
| Game controller and raw HID input are off. Pen tablets use XInput and are unaffected. | Removes Wine's idle input polling (about 5% of one core with a DualSense connected) | `PSCL_GAMEPADS=1` |
| 10 s after Photoshop closes, leftover Adobe helpers and Wine services are stopped, unless something else is open in the prefix. | Frees about 560 MB and 13 processes | `PSCL_KEEP_BACKGROUND=1` (`PSCL_EXIT_GRACE=seconds` changes the delay) |

### 5. Package a release from a Git checkout

```bash
./scripts/package-release.sh
./scripts/package-source.sh
```

Run both scripts from the same clean checkout after building Wine and the GPU libraries in a neutral path outside your home directory. Each script writes a tarball and a SHA-256 checksum to `dist/`.

## Earlier results on a different test system (Fedora 45 KDE, NVIDIA GeForce GTX 1660 SUPER)

| Component / Check | Result |
|---|---|
| `Set-up.exe` GUI & `--silent=1` | Installation completed on the tested setup |
| Direct3D 12 (`vkd3d-proton 3.0.1` + `d3d12shim`) | Feature Level `12_1` / API `12.2`, SM `6.8`, DXR enabled, `VK_EXT_descriptor_buffer` |
| DirectML / Adobe Sensei (`D3D_FEATURE_LEVEL_1_0_CORE`) | `PASS (hr=0x00000000)` |
| OpenCL 3.0 CUDA (`sniffer.exe`) | `277 GB/s`, Compute Score `2,532.85`, `Exit code kExitNormal` |
| CUDA (`nvcuda.dll` + D3D11 interop) | `PASS`, `D3D11Interop=YES` |
| Kernel Sync (`ntsync`) | Active (`/dev/ntsync`) |
| Large-Heap Cache (400 × 4 MB = 1.6 GB) | **`5.7 ms` (`283.12 GB/s`)** vs stock Wine `718.1 ms` (`2.23 GB/s`) (**126× faster**) |
| Display Backends | Both **X11/XWayland** (`winex11.drv`) and **Native Wayland** (`winewayland.drv`) verified with live NVIDIA VRAM allocation |

## Component licenses

The Wine fork (`wine/`) and Wine patches (`patches/wine/`) are licensed under **LGPL-2.1-or-later**, matching upstream Wine. Dependency patches (`patches/deps/`) carry the license of their respective upstream projects (DXVK: zlib, vkd3d-proton / nvcuda: LGPL-2.1).

The runtime ships third-party notices in `licenses/`. The corresponding source archive is available alongside it on the [release page](https://github.com/Steez-47/linux-photoshop-cl/releases/tag/v0.1.0). Adobe and Photoshop are trademarks of Adobe. No Adobe software, credentials or Wine prefix are included.
