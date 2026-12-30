import hashlib
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest


class SurelyInstall(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name) / 'test home'
        self.bin = self.home / '.local/bin'
        self.bin.mkdir(parents=True)
        self.link = self.bin / 'surely'
        self.pair = self.home / '.local/share/surely/v0.3.1'
        source = (Path(__file__).resolve().parents[1] / 'dot_local/bin/executable_install-surely').read_text()
        for name in ['binary', 'adapter']:
            digest = hashlib.sha256(name.encode()).hexdigest()
            source, n = re.subn(name + '_sha=[a-f0-9]{64}', name + '_sha=' + digest, source)
            self.assertEqual(n, 2 if name == 'binary' else 1)
        self.script = self.home / 'installer'
        self.script.write_text(source)
        self.gh = self.bin / 'gh'
        self.gh.write_text("""#!/bin/bash
set -eu
[[ $GH_PROMPT_DISABLED == 1 && $3 == v0.3.1 && $5 == github.com/Attamusc/surely ]]
[[ $9 == capture.bash && ${10} == --dir ]]
printf %s "$BINARY" > "${11}/$7"
printf %s "$ADAPTER" > "${11}/$9"
""")
        self.gh.chmod(0o755)

    def install(self, *args, binary='binary', adapter='adapter'):
        result = subprocess.run(['/bin/bash', self.script, *args], capture_output=True,
                                env=dict(os.environ, HOME=str(self.home), PATH=f'{self.bin}:{os.defpath}',
                                         BINARY=binary, ADAPTER=adapter))
        self.assertEqual(list(self.pair.parent.glob('.install.*')), [])
        return result.returncode

    def test_offline_recheck(self):
        self.assertNotEqual(self.install('--verify'), 0)
        self.assertFalse(self.pair.exists())
        self.assertEqual(self.install(), 0)
        self.assertEqual(self.link.resolve(), (self.pair / 'surely').resolve())
        self.assertEqual(self.link.read_text(), 'binary')
        self.gh.unlink()
        self.assertEqual(self.install('--verify'), 0)
        self.assertEqual(self.install(), 0)
        (self.pair / 'capture.bash').write_text('modified')
        self.assertNotEqual(self.install('--verify'), 0)

    def test_tamper_keeps_previous_link(self):
        previous = self.pair.parent / 'v0.1.0/surely'
        self.link.symlink_to(previous)
        for key in ('binary', 'adapter'):
            self.assertNotEqual(self.install(**{key: 'bad'}), 0)
            self.assertFalse(self.pair.exists())
            self.assertEqual(self.link.readlink(), previous)

    def test_unmanaged_destination(self):
        self.link.write_text('keep')
        self.assertNotEqual(self.install(), 0)
        self.assertEqual(self.link.read_text(), 'keep')
        self.link.unlink()
        self.link.symlink_to(self.script)
        self.assertNotEqual(self.install(), 0)
        self.assertEqual(self.link.readlink(), self.script)

    def test_symlinked_parent(self):
        share = self.home / '.local/share'
        share.symlink_to(self.home)
        self.assertNotEqual(self.install(), 0)
        self.assertFalse((self.home / 'surely').exists())

    def test_managed_upgrade_and_corrupt_pair(self):
        self.link.symlink_to(self.pair.parent / 'v0.2.0/surely')
        self.assertEqual(self.install(), 0)
        self.assertEqual(self.link.readlink(), self.pair / 'surely')
        self.link.write_text('corrupt')
        self.assertNotEqual(self.install(), 0)
        self.assertEqual(self.link.read_text(), 'corrupt')
