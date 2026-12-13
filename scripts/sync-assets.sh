#!/usr/bin/env bash
# Sync user assets (Fonts, Textures, Brushes, Patterns, Gradients, Styles, Actions,
# Swatches, Shapes, Curves, LUTs, Scripts, Plug-ins) 1:1 from ~/Documents/Photoshop
# into the linux-photoshop-cl Wine prefix and Photoshop preset/plugin folders.
#
# - Tracks synced files in a manifest so deletions in ~/Documents/Photoshop also remove
#   those user-added files from Photoshop without ever touching built-in Adobe/Windows files.
#   Manifest paths are relative to the prefix, so a copied or moved prefix only ever
#   changes its own files.
# - Fonts (.ttf/.otf/.ttc/.fon) go to C:\Program Files\Common Files\Adobe\Fonts, which
#   Photoshop reads directly and Wine does not scan at every process start (about 1 s faster
#   startup with ~900 fonts). A font whose PostScript name matches a *different* host font is
#   also installed in C:\windows\Fonts and registered, so the same copy wins as before.
#   PSCL_FONTS_SYSTEMWIDE=1 installs every font that way (for non-Adobe programs).
# - Fast path: if nothing changed, does zero Wine calls and exits in milliseconds.
set -euo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
source "$ROOT/bin/env.sh"

QUIET=0
ASSETS_DIR="${PSCL_ASSETS_DIR:-$HOME/Documents/Photoshop}"

while [ $# -gt 0 ]; do
  case "$1" in
    -q|--quiet) QUIET=1; shift ;;
    --dir)      ASSETS_DIR="$2"; shift 2 ;;
    -h|--help)
      cat <<'EOF'
Usage: sync-assets.sh [--quiet] [--dir DIR]

Mirrors user assets 1:1 from ~/Documents/Photoshop (or --dir DIR) into Photoshop:
  Fonts/      -> Adobe Common Fonts (all apps in the prefix with PSCL_FONTS_SYSTEMWIDE=1)
  Textures/   -> Photoshop Presets/Textures (and directly browsable in Documents\Photoshop\Textures)
  Brushes/    -> Presets/Brushes (.abr)
  Patterns/   -> Presets/Patterns (.pat)
  Gradients/  -> Presets/Gradients (.grd)
  Styles/     -> Presets/Styles (.asl)
  Actions/    -> Presets/Actions (.atn)
  Swatches/   -> Presets/Color Swatches (.aco, .ase)
  Shapes/     -> Presets/Custom Shapes (.csh)
  Curves/     -> Presets/Curves (.acv)
  LUTs/       -> Presets/3DLUTs (.cube, .3dl, .look)
  Scripts/    -> Presets/Scripts (.jsx, .js)
  Plug-ins/   -> Plug-ins (.8bf, plugin folders)
EOF
      exit 0 ;;
    *) echo "error: unknown option: $1" >&2; exit 1 ;;
  esac
done

export PSCL_ASSETS_DIR="$ASSETS_DIR"
export PSCL_SYNC_QUIET="$QUIET"

python3 -B - <<'PY'
import filecmp
from functools import lru_cache
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

quiet = os.environ.get("PSCL_SYNC_QUIET") == "1"
assets_dir = Path(os.environ["PSCL_ASSETS_DIR"]).expanduser()
prefix = Path(os.environ["WINEPREFIX"]).expanduser()
manifest_path = prefix / ".pscl-synced-assets.json"

def log(msg: str) -> None:
    if not quiet:
        print(msg)

SUBFOLDERS = [
    "Fonts",
    "Textures",
    "Brushes",
    "Patterns",
    "Gradients",
    "Styles",
    "Actions",
    "Swatches",
    "Shapes",
    "Curves",
    "LUTs",
    "Scripts",
    "Plug-ins",
]

FONT_EXTS = {".ttf", ".otf", ".ttc", ".fon"}

# Installed by setup-prefix.sh; never delete these from C:\windows\Fonts.
PREFIX_CORE_FONTS = {
    "andalemo.ttf", "arial.ttf", "arialbd.ttf", "arialbi.ttf", "ariali.ttf", "ariblk.ttf",
    "comic.ttf", "comicbd.ttf", "cour.ttf", "courbd.ttf", "courbi.ttf", "couri.ttf",
    "georgia.ttf", "georgiab.ttf", "georgiai.ttf", "georgiaz.ttf", "impact.ttf",
    "segoeui.ttf", "segoeuib.ttf", "segoeuil.ttf", "segoeuisl.ttf", "seguisb.ttf",
    "tahoma.ttf", "tahomabd.ttf", "times.ttf", "timesbd.ttf", "timesbi.ttf", "timesi.ttf",
    "trebuc.ttf", "trebucbd.ttf", "trebucbi.ttf", "trebucit.ttf",
    "verdana.ttf", "verdanab.ttf", "verdanai.ttf", "verdanaz.ttf", "webdings.ttf",
}
fonts_systemwide = os.environ.get("PSCL_FONTS_SYSTEMWIDE") == "1"

def fc_faces(tool: str, files=()):
    """(PostScript name, file) pairs from fc-list or fc-scan; empty if fontconfig is unavailable."""
    try:
        out = subprocess.check_output(
            [tool, "--format", "%{postscriptname}\\t%{file}\\n", *files],
            stderr=subprocess.DEVNULL, text=True,
        )
    except (OSError, subprocess.CalledProcessError):
        return []
    return [line.split("\t", 1) for line in out.splitlines() if "\t" in line]

def prefix_rel(key: str):
    """Manifest key -> path relative to the prefix, or None if it is not safely inside it.
    Older manifests stored absolute paths; those are re-rooted onto this prefix."""
    if os.path.isabs(key):
        if "/drive_c/" not in key:
            return None
        key = "drive_c/" + key.split("/drive_c/", 1)[1]
    parts = Path(key).parts
    if len(parts) < 2 or parts[0] != "drive_c" or ".." in parts:
        return None
    return Path(*parts).as_posix()

ROOT_EXT_MAP = {
    ".ttf": "Fonts",
    ".otf": "Fonts",
    ".ttc": "Fonts",
    ".fon": "Fonts",
    ".abr": "Brushes",
    ".pat": "Patterns",
    ".grd": "Gradients",
    ".asl": "Styles",
    ".atn": "Actions",
    ".aco": "Swatches",
    ".ase": "Swatches",
    ".csh": "Shapes",
    ".acv": "Curves",
    ".cube": "LUTs",
    ".3dl": "LUTs",
    ".look": "LUTs",
    ".jsx": "Scripts",
    ".js": "Scripts",
    ".8bf": "Plug-ins",
    ".8bi": "Plug-ins",
    ".8li": "Plug-ins",
}

README_TEXT = """\
Photoshop Assets Folder (1:1 Auto-Sync)
=======================================

Drop files into any folder below and they will automatically sync into Adobe Photoshop
every time you launch Photoshop (or run `photoshop-cl sync-assets` to sync immediately).
Removing a file from here also removes the synced copy from Photoshop, without touching
any built-in Adobe or Windows files.

Folders:
  Fonts/      TrueType/OpenType fonts (.ttf, .otf, .ttc) — subfolders supported!
              Installed into Adobe's shared font folder, which Photoshop reads directly.
  Textures/   Texture images & PSDs (.psd, .png, .jpg, .tif) — synced to Presets/Textures
              for Filter Gallery/Texturizer, and directly accessible from File > Place Embedded
              at Documents\\Photoshop\\Textures.
  Brushes/    Photoshop brushes (.abr)
  Patterns/   Patterns (.pat)
  Gradients/  Gradients (.grd)
  Styles/     Layer styles (.asl)
  Actions/    Actions (.atn)
  Swatches/   Color swatches (.aco, .ase)
  Shapes/     Custom shapes (.csh)
  Curves/     Curves presets (.acv)
  LUTs/       3D LUTs (.cube, .3dl, .look)
  Scripts/    Photoshop scripts (.jsx, .js)
  Plug-ins/   Photoshop plug-ins (.8bf or plug-in subfolders)

Tip: You can also drop known file types (.ttf, .otf, .abr, .pat, .grd, .asl, .atn, .cube, etc.)
directly into this root folder and they will be routed automatically.
"""

# Always ensure the user's Documents/Photoshop folder structure exists.
assets_dir.mkdir(parents=True, exist_ok=True)
for sub in SUBFOLDERS:
    (assets_dir / sub).mkdir(exist_ok=True)
readme_file = assets_dir / "README.txt"
if not readme_file.exists():
    readme_file.write_text(README_TEXT, encoding="utf-8")

if not (prefix / "system.reg").is_file():
    log(f"==> Prefix not initialized yet ({prefix}); created folder layout at {assets_dir}")
    sys.exit(0)

# Keep the full set even when launching a single version. Otherwise the
# manifest would treat other installations' assets as deleted.
sys.path.insert(0, os.path.join(os.environ["PSCL_SRC"], "scripts"))
from photoshop import installations
ps_versions = sorted({exe.parent for exe in installations(prefix)})

# Discover Wine user profile directories (excluding Public).
users_root = prefix / "drive_c" / "users"
user_dirs = []
if users_root.is_dir():
    for u in sorted(users_root.iterdir()):
        if u.is_dir() and u.name.lower() != "public":
            user_dirs.append(u)

win_fonts_dir = prefix / "drive_c" / "windows" / "Fonts"
adobe_fonts_dir = prefix / "drive_c" / "Program Files" / "Common Files" / "Adobe" / "Fonts"

def target_dirs_for(category: str):
    targets = []
    if category == "Fonts":
        return [adobe_fonts_dir]

    user_preset_map = {
        "Brushes": "Brushes",
        "Patterns": "Patterns",
        "Gradients": "Gradients",
        "Styles": "Styles",
        "Actions": "Actions",
        "Swatches": "Color Swatches",
        "Shapes": "Custom Shapes",
        "Curves": "Curves",
    }
    prog_preset_map = {
        "Textures": "Textures",
        "LUTs": "3DLUTs",
        "Scripts": "Scripts",
    }

    for ps_dir in ps_versions:
        ver_name = ps_dir.name
        if category in user_preset_map:
            sub = user_preset_map[category]
            for u in user_dirs:
                targets.append(u / "AppData" / "Roaming" / "Adobe" / ver_name / "Presets" / sub)
            # Also mirror into Program Files Presets for types Photoshop scans there too
            prog_sub = ps_dir / "Presets" / sub
            if prog_sub.is_dir():
                targets.append(prog_sub)
        elif category in prog_preset_map:
            targets.append(ps_dir / "Presets" / prog_preset_map[category])
        elif category == "Plug-ins":
            targets.append(ps_dir / "Plug-ins")
    return targets

def is_ignored(p: Path) -> bool:
    name = p.name
    return name.startswith(".") or name in ("README.txt", "Thumbs.db", "desktop.ini")

def font_registry_name(font_path: Path) -> str:
    ext = font_path.suffix.lower()
    kind = "OpenType" if ext == ".otf" else "TrueType"
    name = ""
    try:
        out = subprocess.check_output(
            ["fc-scan", "--format", "%{fullname[0]}\n", str(font_path)],
            stderr=subprocess.DEVNULL,
            text=True,
        )
        name = out.splitlines()[0].strip() if out.splitlines() else ""
    except Exception:
        pass
    if not name:
        name = font_path.stem
    name = name.replace('"', "").replace("\\", "")
    return f"{name} ({kind})"

# Load previous manifest:
# {
#   "files": { "<dest_path>": {"src": "<src_path>", "size": int, "mtime_ns": int} },
#   "fonts": { "<font_basename_lower>": {"reg_name": "...", "filename": "..."} }
# }
if manifest_path.is_file():
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except Exception:
        manifest = {"files": {}, "fonts": {}}
else:
    manifest = {"files": {}, "fonts": {}}

old_files = {}
for k, v in manifest.get("files", {}).items():
    rel_key = prefix_rel(k)
    if rel_key:
        old_files[rel_key] = v
old_fonts = manifest.get("fonts", {})

# Wine also shows the host's fonts to programs in the prefix. A host font with the same
# PostScript name but different contents would shadow the user's copy in Adobe's folder, so
# those user fonts are installed system-wide as well.
host_faces = {}  # PostScript name -> host files
for ps_name, file in fc_faces("fc-list"):
    if ps_name and not file.startswith((str(assets_dir) + os.sep, str(prefix) + os.sep)):
        host_faces.setdefault(ps_name, []).append(file)

old_scan = manifest.get("scan", {})
new_scan = {}  # source font -> {"size", "mtime_ns", "faces"}

def scan_fonts(sources):
    """Fill new_scan with each font's PostScript names, reading only new or changed files."""
    pending = []
    for src in sources:
        st = src.stat()
        prev = old_scan.get(str(src))
        if prev and prev.get("size") == st.st_size and prev.get("mtime_ns") == st.st_mtime_ns:
            new_scan[str(src)] = prev
        else:
            new_scan[str(src)] = {"size": st.st_size, "mtime_ns": st.st_mtime_ns, "faces": []}
            pending.append(str(src))
    for i in range(0, len(pending), 200):
        for ps_name, file in fc_faces("fc-scan", pending[i:i + 200]):
            if ps_name and file in new_scan:
                new_scan[file]["faces"].append(ps_name)

def needs_system_copy(src: Path) -> bool:
    if fonts_systemwide:
        return True
    others = {f for face in new_scan.get(str(src), {}).get("faces", []) for f in host_faces.get(face, [])}
    return any(os.path.isfile(f) and not filecmp.cmp(src, f, shallow=False) for f in others)

# Build desired file mapping: prefix-relative dest path -> (src_path, category)
desired = {}
desired_fonts = {}  # lower_basename -> (src_path, actual_filename)

def add_category_files(category: str, base_dir: Path, files_iter):
    targets = target_dirs_for(category)
    if not targets:
        return
    files_iter = list(files_iter)
    if category == "Fonts":
        scan_fonts([f for f in files_iter if f.is_file() and f.suffix.lower() in FONT_EXTS])
    for src in files_iter:
        if not src.is_file() or is_ignored(src):
            continue
        if category == "Fonts":
            if src.suffix.lower() not in FONT_EXTS:
                continue
            # Flatten nested font folders into Windows/Adobe Fonts while avoiding collisions.
            rel = src.relative_to(base_dir)
            fname = src.name
            key = fname.lower()
            if key in desired_fonts and desired_fonts[key][0] != src:
                stem = "_".join(rel.with_suffix("").parts)
                fname = f"{stem}{src.suffix}"
                key = fname.lower()
            system_copy = needs_system_copy(src)
            desired_fonts[key] = (src, fname, system_copy)
            for tdir in targets + ([win_fonts_dir] if system_copy else []):
                desired[(tdir / fname).relative_to(prefix).as_posix()] = (src, category)
        else:
            rel = src.relative_to(base_dir)
            for tdir in targets:
                desired[(tdir / rel).relative_to(prefix).as_posix()] = (src, category)

# 1. Structured subfolders
for sub in SUBFOLDERS:
    sub_dir = assets_dir / sub
    if not sub_dir.is_dir():
        continue
    all_files = sorted(p for p in sub_dir.rglob("*") if p.is_file())
    add_category_files(sub, sub_dir, all_files)

# 2. Loose files directly in ~/Documents/Photoshop/
for entry in sorted(assets_dir.iterdir()):
    if entry.is_file() and not is_ignored(entry):
        cat = ROOT_EXT_MAP.get(entry.suffix.lower())
        if cat:
            add_category_files(cat, assets_dir, [entry])

copied = 0
removed = 0
new_files = {}

prefix_root = prefix.resolve()

@lru_cache(maxsize=None)
def inside_prefix(directory):
    return prefix_root in directory.resolve().parents

# Copy new or updated files
for dest_str, (src, category) in desired.items():
    st = src.stat()
    meta = {"src": str(src), "size": st.st_size, "mtime_ns": st.st_mtime_ns}
    dest = prefix / dest_str
    prev = old_files.get(dest_str)
    # A new installation may already ship a preset or plug-in of the same name.
    # Never take ownership of it or follow a link outside the prefix.
    if dest.is_symlink() or not inside_prefix(dest.parent):
        continue
    if prev is None and dest.exists():
        continue
    if (
        prev is not None
        and prev.get("size") == meta["size"]
        and prev.get("mtime_ns") == meta["mtime_ns"]
        and prev.get("src") == meta["src"]
        and dest.is_file()
    ):
        new_files[dest_str] = meta
        continue
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dest)
    new_files[dest_str] = meta
    copied += 1

# Remove files that were previously synced by us but deleted from ~/Documents/Photoshop
for dest_str in list(old_files.keys()):
    if dest_str not in desired:
        dest = prefix / dest_str
        if not inside_prefix(dest.parent):
            continue
        if dest.parent == win_fonts_dir and dest.name.lower() in PREFIX_CORE_FONTS:
            continue
        if dest.is_file() or dest.is_symlink():
            try:
                dest.unlink()
                removed += 1
            except OSError:
                pass
        # Clean up empty subdirectories we may have created (stop at preset/plugin root)
        parent = dest.parent
        while parent != prefix / "drive_c" and parent.is_dir():
            try:
                parent.rmdir()
                parent = parent.parent
            except OSError:
                break

# Sync font registry entries (only invokes Wine when fonts were added/changed/removed!)
reg_adds = []
reg_dels = []
new_fonts = {}

# Only fonts installed in C:\windows\Fonts are registered.
for key, (src, fname, system_copy) in desired_fonts.items():
    if not system_copy:
        continue
    prev = old_fonts.get(key)
    win_font_dest = win_fonts_dir / fname
    if win_font_dest.relative_to(prefix).as_posix() not in new_files:
        continue
    st = src.stat()
    if (
        prev is not None
        and prev.get("filename") == fname
        and prev.get("size") == st.st_size
        and prev.get("mtime_ns") == st.st_mtime_ns
        and win_font_dest.is_file()
    ):
        new_fonts[key] = prev
    else:
        rname = font_registry_name(win_font_dest if win_font_dest.is_file() else src)
        if prev and prev.get("reg_name") and prev["reg_name"] != rname:
            reg_dels.append(prev["reg_name"])
        reg_adds.append((rname, fname))
        new_fonts[key] = {
            "reg_name": rname,
            "filename": fname,
            "size": st.st_size,
            "mtime_ns": st.st_mtime_ns,
        }

for key, prev in old_fonts.items():
    if key not in new_fonts:
        rname = prev.get("reg_name")
        if rname:
            reg_dels.append(rname)

if reg_adds or reg_dels:
    reg_lines = [
        "Windows Registry Editor Version 5.00",
        "",
        r"[HKEY_LOCAL_MACHINE\Software\Microsoft\Windows NT\CurrentVersion\Fonts]",
    ]
    for rname in reg_dels:
        esc = rname.replace("\\", "\\\\").replace('"', '\\"')
        reg_lines.append(f'"{esc}"=-')
    for rname, fname in reg_adds:
        esc_n = rname.replace("\\", "\\\\").replace('"', '\\"')
        esc_f = fname.replace("\\", "\\\\").replace('"', '\\"')
        reg_lines.append(f'"{esc_n}"="{esc_f}"')
    reg_content = "\r\n".join(reg_lines) + "\r\n"

    with tempfile.NamedTemporaryFile("w", suffix=".reg", delete=False, encoding="utf-8") as tf:
        tf.write(reg_content)
        reg_tmp = tf.name
    try:
        win_reg = subprocess.check_output(["winepath", "-w", reg_tmp], text=True).strip()
        imported = subprocess.run(
            ["wine", "reg", "import", win_reg],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        ).returncode == 0
        if not imported:
            print("warning: could not update the font registry; will retry next time", file=sys.stderr)
            new_fonts = old_fonts
    finally:
        try:
            os.unlink(reg_tmp)
        except OSError:
            pass

# Save manifest only if changed or missing
new_manifest = {"files": new_files, "fonts": new_fonts, "scan": new_scan}
if new_manifest != manifest or not manifest_path.is_file():
    manifest_path.write_text(json.dumps(new_manifest, indent=2, sort_keys=True), encoding="utf-8")

if copied or removed or reg_adds or reg_dels:
    log(
        f"==> Synced Photoshop assets from {assets_dir}: "
        f"{copied} copied, {removed} removed, {len(reg_adds)} fonts registered, {len(reg_dels)} fonts unregistered"
    )
else:
    log(f"==> Photoshop assets up to date ({assets_dir})")
PY
