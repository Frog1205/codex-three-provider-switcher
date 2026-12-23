"""Tests for Start-Token-Model-Switch.command. Needs zsh; no GUI is opened."""
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("Start-Token-Model-Switch.command")
GOOD = "3, 12"
OLD = "3, 9"


class LauncherTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.bin = self.tmp / "bin"
        self.app = self.tmp / "folder with space"
        self.app.mkdir()
        # Point the fixed search locations at the temporary folder.
        text = SCRIPT.read_text(encoding="utf-8")
        for path in ("/Library/Frameworks", "/opt/homebrew", "/usr/local", "/usr/bin/python3"):
            self.assertIn(path, text)
            text = text.replace(path, f"{self.tmp}{path}")
        self.script = self.app / SCRIPT.name
        self.script.write_text(text, encoding="utf-8")
        self.script.chmod(0o755)
        self.stub(self.bin / "osascript", 'echo "$@" > "%s/dialog"; echo "$ANSWER"' % self.tmp)
        self.stub(self.bin / "open", 'echo "$1" > "%s/opened"' % self.tmp)
        self.stub(self.bin / "xcode-select", 'exit "${CLT_MISSING:-0}"')

    def stub(self, path, body):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("#!/bin/sh\n" + body + "\n", encoding="utf-8")
        path.chmod(0o755)

    def python(self, path, version=GOOD, tk=True):
        """A fake python3 that answers the launcher's two probes."""
        ok = version == GOOD and tk
        status = "版本太旧" if version == OLD else "缺少图形界面组件 tkinter"
        self.stub(path, f'touch "{path}.used"\ncase "$2" in *assert*) exit {0 if ok else 1};; *print*) echo "{status}"; exit 0;; esac\necho "START {path} $1"')

    def run_it(self, **env):
        tools = os.pathsep.join([str(self.bin), "/usr/bin", "/bin"])
        # Hide the machine's own python3 behind an old one unless the test adds its own.
        if not (self.bin / "python3").exists():
            self.python(self.bin / "python3", version=OLD)
        return subprocess.run([shutil.which("zsh"), str(self.script)], text=True, encoding="utf-8",
                              capture_output=True, env={"PATH": tools, "HOME": str(self.tmp), "LC_ALL": "en_US.UTF-8", **env})

    def test_python_on_path_is_used(self):
        self.python(self.bin / "python3")
        r = self.run_it()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn(f"START {self.bin}/python3 {self.app.resolve()}/TokenModelSwitch.py", r.stdout.replace(str(self.app), str(self.app.resolve())))
        self.assertFalse((self.tmp / "dialog").exists())

    def test_falls_back_to_newest_python_org(self):
        self.python(self.bin / "python3", tk=False)
        for v in ("3.9", "3.12", "3.13"):
            self.python(self.tmp / f"Library/Frameworks/Python.framework/Versions/{v}/bin/python3")
        r = self.run_it()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("Versions/3.13/bin/python3", r.stdout)

    def test_missing_tkinter_is_explained(self):
        self.python(self.bin / "python3", tk=False)
        r = self.run_it(ANSWER="打开下载页")
        self.assertEqual(r.returncode, 1)
        self.assertIn("缺少图形界面组件 tkinter", r.stdout)
        self.assertIn("python.org", (self.tmp / "dialog").read_text(encoding="utf-8"))
        self.assertIn("python.org/downloads/macos", (self.tmp / "opened").read_text())
        self.assertNotIn("Traceback", r.stdout + r.stderr)

    def test_same_python_is_listed_once(self):
        brew = self.tmp / "usr/local/bin/python3"
        self.python(brew, tk=False)
        r = subprocess.run([shutil.which("zsh"), str(self.script)], text=True, encoding="utf-8", capture_output=True,
                           env={"PATH": f"{brew.parent}:{self.bin}:/usr/bin:/bin", "HOME": str(self.tmp), "LC_ALL": "en_US.UTF-8"})
        self.assertEqual(r.returncode, 1)
        self.assertEqual(r.stdout.count(str(brew)), 1)

    def test_old_python_and_close_button(self):
        r = self.run_it(ANSWER="关闭")
        self.assertEqual(r.returncode, 1)
        self.assertIn("版本太旧", r.stdout)
        self.assertFalse((self.tmp / "opened").exists())

    def test_apple_python_stub_is_not_started(self):
        apple = self.tmp / "usr/bin/python3"
        self.python(apple)
        r = subprocess.run([shutil.which("zsh"), str(self.script)], text=True, encoding="utf-8", capture_output=True,
                           env={"PATH": f"{apple.parent}:{self.bin}:/usr/bin:/bin", "HOME": str(self.tmp), "LC_ALL": "en_US.UTF-8", "CLT_MISSING": "1"})
        self.assertEqual(r.returncode, 1)
        self.assertIn("没有找到 Python", r.stdout)
        self.assertFalse(Path(f"{apple}.used").exists())


if __name__ == "__main__":
    unittest.main()
