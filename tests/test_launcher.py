"""Exercise the actual CLI using isolated prefixes and a recording Wine stub."""
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class Launcher(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.root = self.home / "source tree"
        for directory in ("bin", "scripts", "config"):
            shutil.copytree(ROOT / directory, self.root / directory)
        shutil.copy(ROOT / "VERSION", self.root)
        self.prefix = self.home / "test prefix"
        self.assets = self.home / "assets"
        self.log = self.home / "calls"
        self.env = dict(os.environ, HOME=str(self.home), XDG_DATA_HOME=str(self.home),
                        PSCL_HOME=str(self.home), WINEPREFIX=str(self.prefix),
                        PSCL_ASSETS_DIR=str(self.assets), PSCL_KEEP_BACKGROUND="1", DISPLAY="")
        runtime = self.home / "runtime/bin"
        runtime.mkdir(parents=True)
        wine = runtime / "wine"
        wine.write_text('#!/bin/sh\n[ "$1" = --version ] && exit 0\nprintf "%s\\n" "$@" >> "$HOME/calls"\nexit "${FAKE_RC:-0}"\n')
        wine.chmod(0o755)

    def cli(self, *args, rc=0):
        result = subprocess.run([self.root / "bin/photoshop-cl", *args], env=self.env,
                                text=True, capture_output=True)
        self.assertEqual(result.returncode, rc, result.stderr + result.stdout)
        return result.stdout + result.stderr

    def install(self, name, x86=False, filename="Photoshop.exe", version=None):
        base = "Program Files (x86)" if x86 else "Program Files"
        exe = self.prefix / "drive_c" / base / "Adobe" / name / filename
        exe.parent.mkdir(parents=True)
        exe.touch()
        if version:
            # Minimal PE section table and VS_FIXEDFILEINFO.
            data = bytearray(512)
            struct.pack_into("<I", data, 60, 64)
            struct.pack_into("<4sHH", data, 64, b"PE\0\0", 0x8664, 1)
            struct.pack_into("<8s8xII", data, 88, b".rsrc", 256, 256)
            major, minor, patch, build = version
            struct.pack_into("<32s2xII4H", data, 262, "VS_VERSION_INFO".encode("utf-16-le"),
                             0xFEEF04BD, 0x10000, minor, major, build, patch)
            exe.write_bytes(data)
        return exe

    def test_default_order(self):
        self.install("Adobe Photoshop CS6")
        self.install("Adobe Photoshop CC 2019")
        self.install("Adobe Photoshop 2031 (Beta)")
        stable = self.install("Adobe Photoshop 2030")
        self.cli("photoshop", "untouched argument")
        self.assertEqual(self.log.read_text().splitlines(), [str(stable), "untouched argument"])

    def test_version_number(self):
        old = self.install("Adobe Photoshop 2025", version=(26, 11, 2, 31))
        self.install("Adobe Photoshop 2026", version=(27, 10, 0, 26))
        self.assertIn("* 26.11.2.31", self.cli("--version", "2025", "doctor"))
        self.env["FAKE_RC"] = "17"
        self.cli("--version", "26.11", "ps", rc=17)
        self.assertEqual(self.log.read_text().strip(), str(old))

    def test_legacy_only(self):
        old = self.install("Suite/Photoshop CS5.1 (32 Bit)", x86=True, filename="PHOTOSHOP.EXE")
        self.cli("--version", "cs5.1", "ps")
        self.assertEqual(self.log.read_text().strip(), str(old))

    def test_cc_year(self):
        old = self.install("Adobe Photoshop CC 2019")
        self.install("Adobe Photoshop 2026")
        self.cli("photoshop", "--version", "2019")
        self.assertEqual(self.log.read_text().strip(), str(old))

    def test_no_fallback_to_system_wine(self):
        self.install("Adobe Photoshop 2026")
        (self.home / "runtime/bin/wine").unlink()
        self.assertIn("missing Wine runtime", self.cli("ps", rc=1))
        report = self.cli("doctor")
        self.assertIn("NOT BUILT", report)
        self.assertIn("v" + (ROOT / "VERSION").read_text().strip(), report)

    def test_ambiguous(self):
        name = "Adobe Photoshop CS6"
        self.install(name)
        other = self.install(name, x86=True)
        self.assertIn("ambiguous", self.cli("--version", "CS6", "ps", rc=1))
        self.assertFalse(self.log.exists())
        self.cli("--version", str(other.relative_to(self.prefix / "drive_c")), "ps")
        self.assertEqual(self.log.read_text().strip(), str(other))

    def test_absent(self):
        self.assertIn("No Photoshop", self.cli("versions"))
        self.assertIn("not found", self.cli("ps", rc=1))
        self.install("Adobe Photoshop 2026")
        for cmd in ("ps", "desktop", "gpu-test", "doctor"):
            self.assertIn("not found", self.cli("--version", "202", cmd, rc=1))
        self.assertFalse(self.log.exists())

    def test_gpu_selection(self):
        old = self.install("Photoshop CC 2018")
        self.install("Photoshop 2026")
        probe = self.home / "deps/pscl-gpu/x64/gpu_probe.exe"
        probe.parent.mkdir(parents=True)
        probe.touch()
        old.with_name("Sniffer.EXE").touch()
        self.cli("--version", "CC 2018", "gpu-test")
        self.assertEqual(self.log.read_text().splitlines(), [str(probe), "Sniffer.EXE"])
        self.assertIn("SKIP", self.cli("--version", "2026", "gpu-test"))

    def test_shortcut(self):
        self.install("Adobe Photoshop 2025")
        self.cli("--prefix", str(self.prefix), "--version", "2025", "desktop", "--no-desktop-icon")
        entry = self.home / "applications/photoshop-cl.desktop"
        self.assertIn(f'"--prefix" "{self.prefix}" "--version" "2025" photoshop %F', entry.read_text())
        if shutil.which("desktop-file-validate"):
            subprocess.run(["desktop-file-validate", entry], check=True)

    def test_assets(self):
        old = self.install("Photoshop CS6", True, "photoshop.exe")
        new = self.install("Adobe Photoshop 2026")
        builtin = new.parent / "Plug-ins/filter.8bf"
        builtin.parent.mkdir()
        builtin.write_bytes(b"original")
        (self.prefix / "system.reg").touch()
        (self.prefix / ".pscl-controllers").write_text("1")
        self.assets.mkdir()
        source = self.assets / "filter.8bf"
        source.write_bytes(b"user")
        self.cli("--version", "2026", "ps")
        target = old.parent / "Plug-ins/filter.8bf"
        self.assertEqual(target.read_bytes(), b"user")
        self.assertEqual(builtin.read_bytes(), b"original")
        source.unlink()
        self.cli("sync-assets")
        self.assertFalse(target.exists())
        self.assertEqual(builtin.read_bytes(), b"original")


if __name__ == "__main__":
    unittest.main()
