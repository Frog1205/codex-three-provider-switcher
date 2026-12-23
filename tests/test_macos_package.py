"""Check that a macOS release ZIP still works after it is unpacked on a Mac.

Usage: python tests/test_macos_package.py <package.zip>
On macOS it also unpacks the ZIP with ditto and checks the real file mode.
"""
import os
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

COMMAND = "macos/Start-Token-Model-Switch.command"
REQUIRED = {COMMAND, "macos/TokenModelSwitch.py", "macos/README.md", "src/providers.json",
            "src/deepseek-model-catalog.json", "README.md", "LICENSE"}


def check(path):
    with zipfile.ZipFile(path) as zf:
        assert zf.testzip() is None, "corrupt entry"
        files = {}
        for info in zf.infolist():
            assert "\\" not in info.orig_filename, f"backslash in entry name: {info.orig_filename}"
            assert info.create_system == 3, f"not marked as Unix: {info.filename}"
            files[info.filename.split("/", 1)[1]] = info
        assert set(files) == REQUIRED, f"unexpected contents: {sorted(set(files) ^ REQUIRED)}"
        for name, info in files.items():
            expected = 0o100755 if name == COMMAND else 0o100644
            assert info.external_attr >> 16 == expected, f"wrong mode on {name}: {info.external_attr >> 16:o}"
        script = zf.read(files[COMMAND])
        assert script.startswith(b"#!") and b"\r" not in script, "bad shebang or CRLF line endings"

    if sys.platform == "darwin":
        with tempfile.TemporaryDirectory() as tmp:
            subprocess.run(["ditto", "-x", "-k", path, tmp], check=True)
            script = next(Path(tmp).glob("*/" + COMMAND))
            assert os.access(script, os.X_OK), "not executable after ditto"
            print("ditto: executable after unpacking")


check(sys.argv[1])
print("PASS: macOS package")
