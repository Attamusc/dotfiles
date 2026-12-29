import hashlib
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
INSTALLER = Path('dot_local/bin/executable_install-pi-session')
HOOK = Path('.chezmoiscripts/run_onchange_after_19-install-pi-session.sh.tmpl')
PLATFORMS = {
    ('Linux', 'x86_64'): 'pi-session-linux-amd64',
    ('Darwin', 'arm64'): 'pi-session-darwin-arm64',
}
PAYLOAD = b'#!/bin/sh\nprintf "fixture pi-session\\n"\n'


class InstallerTest(unittest.TestCase):
    def setUp(self):
        host = (platform.system(), platform.machine())
        if host not in PLATFORMS:
            self.skipTest('installer has no asset for this test host')
        self.asset = PLATFORMS[host]
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.home = self.root / 'home with space'
        self.bin = self.home / '.local/bin'
        self.bin.mkdir(parents=True)
        self.dest = self.bin / 'pi-session'
        self.tools = self.root / 'tools'
        self.tools.mkdir()
        self.log = self.root / 'gh.log'
        self.payload = self.root / 'asset'
        self.payload.write_bytes(PAYLOAD)
        self.env = dict(os.environ, HOME=str(self.home), PATH=f'{self.tools}:{os.defpath}:{os.environ["PATH"]}',
                        GH_LOG=str(self.log), MOCK_PAYLOAD=str(self.payload))
        self.stub('gh', '''#!/bin/bash
set -euo pipefail
printf '%s\\n' "$@" >> "$GH_LOG"
[[ "$GH_PROMPT_DISABLED" == 1 && $# == 9 && "$8" == --dir ]]
cp -- "$MOCK_PAYLOAD" "$9/$7"
''')
        self.script = self.root / 'install-pi-session'
        self.installer = (ROOT / INSTALLER).read_text()
        pin_line = rf'(asset={self.asset}\n    sha256=)[^\n]+'
        self.unpublished, count = re.subn(pin_line, r'\g<1>PENDING_TEST', self.installer)
        self.assertEqual(count, 1)
        self.pinned = self.unpublished.replace('PENDING_TEST', hashlib.sha256(PAYLOAD).hexdigest())

    def stub(self, name, body):
        tool = self.tools / name
        tool.write_text(body)
        tool.chmod(0o755)

    def run_installer(self, *, published=True):
        self.script.write_text(self.pinned if published else self.unpublished)
        result = subprocess.run(['/bin/bash', self.script], env=self.env, capture_output=True, text=True)
        self.assertEqual(list(self.bin.glob('.pi-session.*')), [])
        return result

    def test_installs_verified_asset_and_skips_download_when_current(self):
        self.dest.write_bytes(b'old binary')
        result = self.run_installer()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.dest.read_bytes(), PAYLOAD)
        self.assertEqual(self.dest.stat().st_mode & 0o777, 0o755)
        argv = self.log.read_text().splitlines()
        self.assertEqual(argv[:-1], ['release', 'download', 'v0.4.0', '--repo',
                                     'github.com/Attamusc/pi-session', '--pattern', self.asset, '--dir'])
        self.assertEqual(Path(argv[-1]).parent, self.bin)
        self.log.unlink()
        result = self.run_installer()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('already installed and verified', result.stdout)
        self.assertFalse(self.log.exists())

    def test_tampered_download_preserves_existing_executable(self):
        self.dest.write_bytes(b'keep this')
        self.dest.chmod(0o700)
        original = self.dest.stat()
        self.payload.write_bytes(b'tampered')
        result = self.run_installer()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('SHA256 verification failed', result.stderr)
        self.assertTrue(self.log.exists())
        self.assertEqual(self.dest.read_bytes(), b'keep this')
        self.assertEqual(self.dest.stat().st_ino, original.st_ino)
        self.assertEqual(self.dest.stat().st_mode, original.st_mode)

    def test_unpublished_pin_fails_before_gh(self):
        result = self.run_installer(published=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('no published SHA256 pin', result.stderr)
        self.assertFalse(self.log.exists())
        self.assertFalse(self.dest.exists())

    def test_destination_symlink_is_rejected_before_gh(self):
        self.dest.symlink_to(self.payload)
        result = self.run_installer()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('unsafe install destination', result.stderr)
        self.assertTrue(self.dest.is_symlink())
        self.assertEqual(self.payload.read_bytes(), PAYLOAD)
        self.assertFalse(self.log.exists())

    def test_hook_platform_gating_and_pin_invalidation(self):
        source = self.root / 'source'
        (source / INSTALLER).parent.mkdir(parents=True)
        (source / INSTALLER).write_text(self.installer)
        hook = (ROOT / HOOK).read_text()

        def render(os_name, arch, os_id='', version=''):
            context = {'chezmoi': {'os': os_name, 'arch': arch,
                                   'osRelease': {'id': os_id, 'versionID': version}}}
            template = ('{{ define "hook" }}' + hook + '{{ end }}'
                        '{{ template "hook" (fromJson `' + json.dumps(context) + '`) }}')
            result = subprocess.run(['chezmoi', '--source', source, 'execute-template', template],
                                    env=self.env, capture_output=True, text=True, check=True)
            return result.stdout

        linux = render('linux', 'amd64', 'fedora', '44')
        self.assertIn('exec "$HOME/.local/bin/install-pi-session"', linux)
        self.assertIn(hashlib.sha256(self.installer.encode()).hexdigest(), linux)
        self.assertIn('/opt/homebrew/bin', render('darwin', 'arm64'))
        self.assertEqual(render('darwin', 'amd64'), '')
        self.assertEqual(render('linux', 'amd64', 'fedora', '43'), '')
        (source / INSTALLER).write_text(self.pinned)
        self.assertIn(hashlib.sha256(self.pinned.encode()).hexdigest(), render('linux', 'amd64', 'fedora', '44'))


if __name__ == '__main__':
    unittest.main()
