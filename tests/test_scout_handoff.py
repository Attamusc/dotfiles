from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class ScoutTest(unittest.TestCase):
    def test_inline_tools(self):
        profile = (ROOT / "dot_pi/agent/agents/scout.md.tmpl").read_text()
        self.assertIn("\ntools: read, grep, find, ls\n", profile)
        self.assertNotIn("\noutput:", profile)
        self.assertNotIn("context.md", profile)
        self.assertIn("mcp__*", profile)

    def test_exclusive_scoped_handoff(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            sentinel = root / "context.md"
            sentinel.write_text("existing")
            def send(key, run="run"):
                return subprocess.run([sys.executable, ROOT / "dot_local/bin/executable_pi-scout-save", run, key],
                                      input=key, text=True, cwd=root, capture_output=True,
                                      env={**os.environ, "HOME": folder})
            with ThreadPoolExecutor(4) as pool:
                results = list(pool.map(send, ["a", "b", "race", "race"]))
            self.assertEqual(sorted(result.returncode for result in results), [0, 0, 0, 1])
            location = root / ".local/state/pi-scout/run"
            for key in ("a", "b", "race"):
                path = location / f"{key}.md"
                self.assertEqual(path.read_text(), key)
                self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            (location / "trap.md").symlink_to(sentinel)
            (location.parent / "alias").symlink_to(root)
            self.assertNotEqual(send("trap").returncode, 0)
            self.assertNotEqual(send("context", "alias").returncode, 0)
            self.assertNotEqual(send("../context").returncode, 0)
            self.assertEqual(sentinel.read_text(), "existing")
