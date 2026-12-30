"""Compare focused contracts with the CI entry point. Run outside the aggregate."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
RUNNER = ROOT / "scripts/check-portability.sh"
CONTRACTS = "inputs bootstrap tools agents integrations docs packages platforms".split()


def run(*args, runner=RUNNER):
    return subprocess.run([runner, *args], cwd=runner.parents[1], capture_output=True,
                          text=True, timeout=180)


class Selection(unittest.TestCase):
    def test_focused_checks_cover_aggregate_in_order(self):
        listing = run("--list")
        self.assertEqual(listing.returncode, 0, listing.stderr)
        self.assertEqual(listing.stdout.splitlines(), CONTRACTS)
        focused = []
        for name in CONTRACTS:
            result = run(name)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotIn("command not found", result.stderr)
            lines = result.stdout.splitlines()
            self.assertEqual(lines.pop(), f"ok: portability contract passed: {name}")
            self.assertTrue(lines, name)
            focused.extend(lines)
        aggregate = run()
        self.assertEqual(aggregate.returncode, 0, aggregate.stderr)
        self.assertEqual(aggregate.stdout.splitlines(), focused + ["ok: portability checks passed"])

    def test_rejects_invalid_selection(self):
        for args in [("",), ("*",), ("../check-portability",), ("inputs", "docs"), ("--list", "inputs")]:
            result = run(*args)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("error:", result.stderr)
            self.assertEqual(result.stdout, "")

    def test_runtime_scans_run_without_inputs_contract(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for directory in [".chezmoiscripts", ".chezmoitemplates", "scripts/portability", "docs/adr"]:
                shutil.copytree(ROOT / directory, root / directory, symlinks=True)
            for file in ["scripts/check-portability.sh", "tests/portability/known-user-paths.txt",
                         ".data/pi/agent/settings.json", ".data/pi/agent/mcp.json",
                         "dot_config/opencode/private_opencode.jsonc.tmpl", "dot_pi/agent/AGENTS.md"]:
                (root / file).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ROOT / file, root / file)
            (root / ".chezmoi.toml.tmpl").write_text("")
            (root / "dot_probe").write_text("/home/linuxbrew\n### Use cmux\nsystemctl start herdr\n")
            for name, reason in [("bootstrap", "retired Linuxbrew"), ("agents", "cmux remains"),
                                 ("integrations", "a second managed Herdr")]:
                with self.subTest(name=name):
                    result = run(name, runner=root / "scripts/check-portability.sh")
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("error: " + reason, result.stderr[-500:])

    def test_failure_stops_focused_and_aggregate(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            script = root / "scripts/check-portability.sh"
            modules = script.parent / "portability"
            modules.mkdir(parents=True)
            script.write_bytes(RUNNER.read_bytes())
            script.chmod(0o700)
            baseline = root / "tests/portability/known-user-paths.txt"
            baseline.parent.mkdir(parents=True)
            baseline.touch()
            (modules / "inputs.sh").write_text("printf 'entered\\n'\nfalse\nprintf 'continued\\n'\n")
            for args in [(), ("inputs",)]:
                result = run(*args, runner=script)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout, "entered\n")


if __name__ == "__main__":
    unittest.main()
