# Linux Photoshop Compatibility Layer (`linux-photoshop-cl`)

A custom **Wine 11.20 fork** and full GPU translation stack engineered to install and run **Adobe Photoshop (2025 v26.11 / 2026 v27.10)** and other Adobe Creative Cloud apps fast on Linux with hardware acceleration (Direct3D 12, Direct3D 11, DirectML / Adobe Sensei, OpenCL, CUDA, NVAPI, NVENC, OptiX), native kernel `ntsync`, and both Wayland (`winewayland.drv`) and X11/XWayland (`winex11.drv`) support.

## What's Inside

- **`wine/`** — Full git fork of **`wine-11.20`** (`photoshop-cl` branch) carrying **199 patches** consolidated and improved from `PhialsBasement/wine-adobe-installers`, `stardazed/wine-patches`, `le-birnes/LinDobe`, and `Nico-LaFoucate/neutron-wine`, plus our own Fedora 45 / binutils 2.45+ preloader fix:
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

### 1. Build the Wine fork and patched GPU stack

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
# Interactive GUI installer:
./bin/photoshop-cl install /path/to/Set-up.exe

# Or unattended silent install:
./bin/photoshop-cl install --silent /path/to/Set-up.exe
```

### 4. Launch Photoshop & Verify Hardware Acceleration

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

`photoshop-cl desktop` puts a `Photoshop` folder on your Desktop (a link to `~/Documents/Photoshop`). Drop plug-ins in `Plug-ins/`, brushes in `Brushes/`, and so on; the folder's `README.txt` lists them all. They are copied into every installed Photoshop version at the next launch, or immediately with `photoshop-cl sync-assets`. Removing a file there removes the copy. `.zxp`, `.ccx` and `.zip` packages and `.exe` installers are not handled by the sync.

### What the launcher does for speed

Photoshop 2026 on XWayland reached the splash screen in **3.82 s** (previously 5.70 s) and mapped its main window in **10.21 s** (previously 13.43 s). These are medians from three alternating launches per build on the same cloned prefix with Wine stopped between runs. Window appearance does not measure when every tool is ready.

The shared DirectWrite factory now reuses font collections. The launcher starts Wine and printer discovery during asset sync. Set `PSCL_PRIME_PRINT=0` to run discovery at the usual time. The Layers panel popup also respects Photoshop’s exclusion rectangle so releasing the opening click leaves the adjustment menu open.

Earlier launcher measurements, against the previous build (six alternating launches each, medians): first window `6.3 → 5.1 s`, usable `16.7 → 15.3 s`, idle CPU `9.2% → 3.1%` of one core, processes left after quitting `13 → 0`.

`photoshop-cl photoshop` applies these automatically. Each has an environment variable to turn it off.

| Behaviour | Effect measured (Ryzen 5 7600, RTX 4070 SUPER, 899 synced fonts) | Opt out |
|---|---|---|
| Synced fonts live in Adobe's shared font folder, which Wine does not scan in every process. Fonts that clash with a different host font are also installed system-wide. | Usable window `15.4 → 14.6 s`; all 1,785 font styles render pixel-identically | `PSCL_FONTS_SYSTEMWIDE=1` |
| Game controller and raw HID input are off. Pen tablets use XInput and are unaffected. | Removes Wine's idle input polling (about 5% of one core with a DualSense connected) | `PSCL_GAMEPADS=1` |
| 10 s after Photoshop closes, leftover Adobe helpers and Wine services are stopped, unless something else is open in the prefix. | Frees about 560 MB and 13 processes | `PSCL_KEEP_BACKGROUND=1` (`PSCL_EXIT_GRACE=seconds` changes the delay) |

### 5. Package a Portable Release Tarball

```bash
./scripts/package-release.sh
# Outputs dist/wine-11.20-pscl-<date>-linux-x86_64.tar.xz (+ .sha256)
```

## Verified Test Results (Fedora 45 KDE, NVIDIA GeForce GTX 1660 SUPER)

| Component / Check | Result |
|---|---|
| `Set-up.exe` GUI & `--silent=1` | Pixel-perfect Adobe installer UI; full install completes cleanly |
| Direct3D 12 (`vkd3d-proton 3.0.1` + `d3d12shim`) | Feature Level `12_1` / API `12.2`, SM `6.8`, DXR enabled, `VK_EXT_descriptor_buffer` |
| DirectML / Adobe Sensei (`D3D_FEATURE_LEVEL_1_0_CORE`) | `PASS (hr=0x00000000)` |
| OpenCL 3.0 CUDA (`sniffer.exe`) | `277 GB/s`, Compute Score `2,532.85`, `Exit code kExitNormal` |
| CUDA (`nvcuda.dll` + D3D11 interop) | `PASS`, `D3D11Interop=YES` |
| Kernel Sync (`ntsync`) | Active (`/dev/ntsync`) |
| Large-Heap Cache (400 × 4 MB = 1.6 GB) | **`5.7 ms` (`283.12 GB/s`)** vs stock Wine `718.1 ms` (`2.23 GB/s`) (**126× faster**) |
| Display Backends | Both **X11/XWayland** (`winex11.drv`) and **Native Wayland** (`winewayland.drv`) verified with live NVIDIA VRAM allocation |

## License

The Wine fork (`wine/`) and Wine patches (`patches/wine/`) are licensed under **LGPL-2.1-or-later**, matching upstream Wine. Dependency patches (`patches/deps/`) carry the license of their respective upstream projects (DXVK: zlib, vkd3d-proton / nvcuda: LGPL-2.1).
