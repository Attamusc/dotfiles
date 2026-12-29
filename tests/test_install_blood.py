import hashlib
import os
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile
import unittest


class BloodInstaller(unittest.TestCase):
    def test_pinned_kit(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp) / 'home with spaces'
            home.mkdir()
            payload = home / 'dummy'
            payload.write_text('#!/bin/bash\necho fixture\n')
            payload.chmod(0o755)
            archive = home / 'fixture.tar.gz'
            with tarfile.open(archive, 'w:gz') as kit:
                kit.add(payload, arcname='blood')
                kit.add(payload, arcname='std-store/example')
            digest = hashlib.sha256(archive.read_bytes()).hexdigest()
            script = home / 'install'
            source = (Path(__file__).resolve().parents[1] / 'dot_local/bin/executable_install-blood').read_text()
            patched, n = re.subn(r' sha=[0-9a-f]{64}', ' sha=' + digest, source)
            self.assertEqual(n, 2)
            script.write_text(patched)
            link = home / '.local/bin/blood'
            env = dict(os.environ, HOME=str(home))

            def install(*args):
                return subprocess.run(['bash', script, *args], env=env, capture_output=True).returncode

            self.assertNotEqual(install('--archive', payload), 0)
            self.assertFalse(link.exists())
            link.write_text('preserve')
            self.assertNotEqual(install('--archive', archive), 0)
            self.assertEqual(link.read_text(), 'preserve')
            link.unlink()
            self.assertEqual(install('--archive', archive), 0)
            self.assertEqual(install('--verify'), 0)
            self.assertEqual(subprocess.check_output([link], env=env), b'fixture\n')
            self.assertNotEqual(install('--archive', payload), 0)
            other = home / 'other'
            other.mkdir()
            for entry in (link, link.resolve()):
                self.assertEqual(subprocess.check_output([entry], cwd=other, env=dict(env, HOME=str(other))),
                                 b'fixture\n')
            (link.resolve().parent / 'std-store/example').write_text('damaged')
            self.assertNotEqual(install('--verify'), 0)
