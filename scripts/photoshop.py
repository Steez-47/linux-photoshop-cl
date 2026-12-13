"""Shared Photoshop discovery for the launcher, diagnostics and asset sync."""
import mmap
import os
import re
import struct
import sys
from pathlib import Path


def installations(prefix):
    # Include older WoW64 installs and one extra directory for suite bundles.
    for program_files in ("Program Files", "Program Files (x86)"):
        adobe = prefix / "drive_c" / program_files / "Adobe"
        for pattern in ("*", "*/*", "*/*/*"):
            for path in adobe.glob(pattern):
                if path.name.lower() == "photoshop.exe" and path.is_file():
                    yield path


def file_version(exe):
    """Read VS_FIXEDFILEINFO from .rsrc without starting Wine or loading the EXE."""
    try:
        with exe.open("rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
            pe, = struct.unpack_from("<I", data, 60)
            if data[pe:pe+4] != b"PE\0\0":
                return ()
            count, optional = struct.unpack_from("<H12xH", data, pe + 6)
            start = pe + 24 + optional
            for offset in range(start, start + 40 * count, 40):
                name, size, raw = struct.unpack_from("<8s8xII", data, offset)
                if name.rstrip(b"\0") != b".rsrc":
                    continue
                signature = "VS_VERSION_INFO\0".encode("utf-16-le") + b"\0\0\xbd\x04\xef\xfe"
                pos = data.find(signature, raw, raw + size)
                if pos >= 0:
                    minor, major, build, patch = struct.unpack_from("<4H", data, pos + len(signature) + 4)
                    return major, minor, patch, build
    except (OSError, ValueError, struct.error):
        pass
    return ()


def label(exe):
    name = re.sub(r"^(?:Adobe )?Photoshop\s*", "", exe.parent.name, flags=re.I)
    return re.sub(r"\s*\((?:32|64)[ -]?bit\)$", "", name, flags=re.I)


def rank(item):
    exe, version = item
    name = label(exe).lower()
    year = re.search(r"\b(20\d\d)\b", name)
    cs = re.search(r"\bcs(\d+(?:\.\d+)?)?", name)
    # Marketing years and file versions aren't interchangeable. Use folder
    # families for legacy releases and file versions to order point updates.
    if year:
        release = (4, int(year[1]))
    elif name.startswith("cc"):
        release = (3, 0)
    elif cs:
        release = (2, float(cs[1] or 1))
    else:
        release = (1, 0)
    return ("beta" not in name, release, version, "Program Files (x86)" not in exe.parts, str(exe))


def main():
    mode, selector = sys.argv[1:]
    prefix = Path(os.environ["WINEPREFIX"])
    entries = sorted(((p, file_version(p)) for p in installations(prefix)), key=rank, reverse=True)
    matches = []
    for exe, version in entries:
        path = str(exe.relative_to(prefix / "drive_c"))
        name = label(exe)
        names = [path, exe.parent.name, name]
        if re.fullmatch(r"CC 20\d\d", name, re.I):
            names.append(name[3:])
        if version:
            names.extend(".".join(map(str, version[:n])) for n in range(1, 5))
        if selector and selector.casefold() in (s.casefold() for s in names):
            matches.append(exe)

    if selector and len(matches) != 1:
        reason = "ambiguous" if matches else "not found"
        sys.exit(f"error: Photoshop {selector!r} {reason}. Run versions and select a unique path.")
    selected = entries[0][0] if entries else None
    if selector:
        selected = matches[0]
    if mode == "list":
        if not entries:
            print("No Photoshop installations found.")
        for exe, version in entries:
            number = ".".join(map(str, version)) or "unknown"
            print(f"{'*' if exe == selected else ' '} {number:15} {exe.relative_to(prefix / 'drive_c')}")
    elif selected:
        print(selected)


if __name__ == "__main__":
    main()
