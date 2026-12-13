"""Check what the runtime ships using small stand-ins for build outputs."""
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class Package(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / "project"
        for directory in ("assets", "bin", "scripts", "config", "tools"):
            shutil.copytree(ROOT / directory, self.root / directory)
        for name in ("README.md", "VERSION"):
            shutil.copy(ROOT / name, self.root)
        self.home = Path(temp.name) / "home"
        self.data = self.home / "data"
        self.env = dict(os.environ, HOME=str(self.home), PSCL_HOME=str(self.data))
        self.wine = self.data / "runtime/bin/wine"
        self.wine.parent.mkdir(parents=True)
        self.wine.write_text("#!/bin/sh\necho wine-11.20\n")
        self.wine.chmod(0o755)
        for name in ("AUTHORS", "COPYING.LIB", "LICENSE", "NOTICES.md"):
            (self.root / "wine").mkdir(exist_ok=True)
            (self.root / "wine" / name).touch()
        for name in ("dxvk-pscl/LICENSE", "nvcuda-pscl/LICENSE.md", "vkd3d-proton-pscl/LICENSE",
                     "dxvk-pscl/subprojects/example/LICENSE.MIT"):
            path = self.data / "deps/src" / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("example notice")
        gpu = self.data / "deps/pscl-gpu/x64"
        gpu.mkdir(parents=True)
        for name in ("d3d11.dll", "d3d12.dll", "d3d12core.dll", "nvcuda.dll", "d3d12fl.exe", "gpu_probe.exe"):
            (gpu / name).write_bytes(b"test")

    def package(self):
        return subprocess.run([self.root / "scripts/package-release.sh"], env=self.env,
                              capture_output=True, text=True)

    def test_contents_and_checksum(self):
        (self.root / "tools/private.log").touch()
        result = self.package()
        self.assertEqual(result.returncode, 0, result.stderr)
        name = "linux-photoshop-cl-v" + (self.root / "VERSION").read_text().strip()
        archive = self.root / "dist" / (name + "-linux-x86_64.tar.xz")
        subprocess.run(["sha256sum", "-c", archive.name + ".sha256"], cwd=archive.parent, check=True)
        with tarfile.open(archive) as package:
            for path in ("VERSION", "bin/photoshop-cl", "runtime/bin/wine", "scripts/photoshop.py",
                         "tools/photoshop-smoke.jsx", "lib/pscl-gpu/x64/gpu_probe.exe",
                         "licenses/dxvk/subprojects/example/LICENSE.MIT"):
                self.assertIn(name + "/" + path, package.getnames())
            self.assertNotIn(name + "/tools/private.log", package.getnames())

    def test_refuse_embedded_home(self):
        self.wine.write_text(str(self.home / "src"))
        self.assertIn("home paths", self.package().stderr)
        self.assertFalse(list((self.root / "dist").glob("*.tar.xz")))

    def test_require_gpu_license(self):
        (self.data / "deps/src/nvcuda-pscl/LICENSE.md").unlink()
        self.assertNotEqual(self.package().returncode, 0)
        self.assertFalse(list((self.root / "dist").glob("*.tar.xz")))
