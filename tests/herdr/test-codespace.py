#!/usr/bin/env python3
"""Exercise the public CLI without connecting to a Codespace or Herdr."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


CLI = Path(__file__).resolve().parents[2] / 'dot_local/bin/executable_herdr-codespace'
NAME = 'portable-demo-a12b'
CWD = "/workspaces/another team's repo"
HOME = '/home/remote'
STUB = r'''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path

name = Path(sys.argv[0]).name
args = sys.argv[1:]
root = Path(os.environ['HOME'])
s = json.loads((root / 'scenario').read_text())
with (root / 'calls').open('a') as log:
    log.write(json.dumps([name, *args]) + '\n')

def emit(value):
    print(json.dumps(value))

if name == 'gh' and args[:2] == ['codespace', 'view']:
    emit({'name': args[3], 'state': s.get('state', 'Available')})
elif name == 'gh' and args[:2] == ['codespace', 'ssh']:
    space = args[3]
    print(f'Host cs.{space}.topic-branch\n  User remote\n  ProxyCommand gh cs ssh -c {space} --stdio -- -i /tmp/example\n  UserKnownHostsFile=/dev/null\n  StrictHostKeyChecking no\n  IdentityFile /tmp/example')
elif name == 'gh' and args[:2] == ['release', 'download']:
    sys.stdout.buffer.write(b'not the pinned Pi archive')
elif name == 'ssh':
    assert '-T' in args
    if args[-1] == 'uname -sm':
        if s.get('changed_host_key'):
            print('REMOTE HOST IDENTIFICATION HAS CHANGED', file=sys.stderr)
            sys.exit(255)
        print('Linux x86_64')
    else:
        raise AssertionError('unexpected SSH action')
elif name == 'herdr-core' and args[:2] == ['machine', 'ls']:
    machine = root / 'machine'
    emit({'machines': [json.loads(machine.read_text())] if machine.exists() else []})
elif name == 'herdr-core' and args[:2] == ['machine', 'add']:
    m = {'name': args[args.index('--name') + 1], 'target': args[args.index('--via') + 1],
         'temporary': False, 'via': True, 'state': 'connected'}
    (root / 'machine').write_text(json.dumps(m))
    emit(m)
elif name == 'herdr-core' and args[:2] == ['machine', 'rm']:
    (root / 'machine').unlink()
    emit({'removed': args[2]})
elif name == 'herdr-core' and args[0] == 'exec':
    if args[-2:] == ['/bin/pwd', '-P']:
        print(s.get('cwd', args[args.index('--cwd') + 1]))
    elif args[-1] == 'printf "%s\\n" "$HOME"':
        print('/home/remote')
    elif args[-1] == '--version':
        print('1.3.0')
    elif 'test -e' in args[-1]:
        print('missing' if s.get('missing_pi') else 'present')
    else:
        raise AssertionError('unexpected Core exec')
elif name == 'herdr-core' and args[0] == 'ls':
    space = json.loads((root / 'space').read_text())
    emit({'terminals': [{'address': pane['terminal'], 'state': 'live'}
                        for tab in space['tabs'] for pane in tab['terminals']]})
elif name == 'herdr-core' and args[0] == 'get':
    space = json.loads((root / 'space').read_text())
    program = '/bin/bash' if s.get('recovered_shell') else space['binary']
    emit({'state': 'live', 'foreground': {'cwd': space['folder'], 'argv': [program]}})
elif name == 'herdr-app' and args == ['ls']:
    space = root / 'space'
    emit({'spaces': [json.loads(space.read_text())] if space.exists() else []})
elif name == 'herdr-app' and args[:2] == ['do', 'space.new']:
    payload = json.loads(args[2])
    if s.get('app_error'):
        emit({'error': 'ambiguous App failure'})
        sys.exit(1)
    m = payload['machine']
    binary = next(arg for arg in payload['argv'] if arg.endswith('/pi'))
    space = {'id': m + '/sp1', 'name': payload['name'], 'folder': payload['folder'], 'machine': m,
             'tabs': [{'id': m + '/tb1', 'terminals': [{'terminal': m + '/t1'}]}], 'binary': binary}
    (root / 'space').write_text(json.dumps(space))
    emit({'space': space['id'], 'terminal': m + '/t1'})
elif name == 'herdr-app' and args[:2] == ['do', 'tab.new']:
    space = json.loads((root / 'space').read_text())
    assert json.loads(args[2])['space'] == space['id']
    emit({'space': space['id'], 'terminal': space['machine'] + '/t2'})
elif name == 'herdr-app' and args[:2] in (['do', 'space.select'], ['do', 'tab.select']):
    emit({'ok': True})
else:
    raise AssertionError((name, args))
'''


class CodespaceTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        for name in ('gh', 'ssh', 'herdr-core', 'herdr-app'):
            path = self.root / name
            path.write_text(STUB)
            path.chmod(0o755)
        self.env = dict(os.environ, HOME=str(self.root), PATH=f'{self.root}:{os.environ["PATH"]}')
        self.scenario = {}

    def run_cli(self, command='connect', *, ok=True, cwd=CWD):
        (self.root / 'scenario').write_text(json.dumps(self.scenario))
        log = self.root / 'calls'
        log.write_text('')
        args = [command, NAME, '--cwd', cwd] if command == 'connect' else [command, NAME]
        result = subprocess.run([sys.executable, str(CLI), *args], env=self.env,
                                capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode == 0, ok, result.stderr)
        self.calls = [json.loads(line) for line in log.read_text().splitlines()]
        return result

    def test_connects_arbitrary_checkout_with_isolated_config_and_pi(self):
        self.run_cli()
        add = next(call for call in self.calls if call[:3] == ['herdr-core', 'machine', 'add'])
        self.assertNotIn('--temp', add)
        ssh = next(call for call in self.calls if call[0] == 'ssh')
        config = Path(ssh[ssh.index('-F') + 1]).read_text()
        self.assertIn('StrictHostKeyChecking accept-new', config)
        self.assertNotIn('/dev/null', config)
        self.assertIn('ForwardAgent no', config)
        self.assertNotIn('topic-branch', config)
        # Exercise real OpenSSH config parsing without making a network connection.
        effective = subprocess.run(['ssh', '-G', '-F', ssh[ssh.index('-F') + 1], ssh[-2]],
                                   check=True, capture_output=True, text=True, timeout=5).stdout
        self.assertIn('stricthostkeychecking accept-new\n', effective)
        self.assertIn('--stdio -- -i /tmp/example', effective)
        app = next(call for call in self.calls if call[:3] == ['herdr-app', 'do', 'space.new'])
        payload = json.loads(app[3])
        self.assertEqual(payload['folder'], CWD)
        self.assertIn('--no-approve', payload['argv'])
        self.assertTrue(any(arg.startswith(f'PI_CODING_AGENT_DIR={HOME}/') for arg in payload['argv']))
        self.assertFalse(any(call[:3] == ['gh', 'release', 'download'] for call in self.calls))
        self.assertFalse((self.root / '.ssh').exists())

    def test_repeat_selects_existing_space_and_does_not_duplicate(self):
        self.run_cli()
        self.run_cli()
        self.assertIn(['herdr-app', 'do', 'tab.select'], [call[:3] for call in self.calls])
        self.assertNotIn(['herdr-app', 'do', 'space.new'], [call[:3] for call in self.calls])
        self.assertNotIn(['herdr-app', 'do', 'tab.new'], [call[:3] for call in self.calls])
        self.assertNotIn(['herdr-core', 'machine', 'add'], [call[:3] for call in self.calls])

    def test_restart_reuses_space_but_opens_pi_beside_recovery_shell(self):
        first = json.loads(self.run_cli().stdout)
        self.run_cli('disconnect')
        self.scenario['recovered_shell'] = True
        after = json.loads(self.run_cli().stdout)
        self.assertEqual(after['space'], first['space'])
        self.assertNotEqual(after['terminal'], first['terminal'])
        self.assertIn(['herdr-app', 'do', 'tab.new'], [call[:3] for call in self.calls])
        self.assertNotIn(['herdr-app', 'do', 'space.new'], [call[:3] for call in self.calls])

    def test_changed_host_key_is_not_reset_or_registered(self):
        self.scenario['changed_host_key'] = True
        result = self.run_cli(ok=False)
        self.assertIn('verify it before resetting', result.stderr)
        self.assertIn(f'{NAME}/known_hosts', result.stderr)
        self.assertNotIn(['herdr-core', 'machine', 'add'], [call[:3] for call in self.calls])

    def test_stopped_codespace_is_not_contacted(self):
        self.scenario['state'] = 'Shutdown'
        result = self.run_cli(ok=False)
        self.assertIn('Shutdown', result.stderr)
        self.assertEqual([call[:3] for call in self.calls], [['gh', 'codespace', 'view']])

    def test_disconnect_only_forgets_the_helper_machine(self):
        self.run_cli()
        self.run_cli('disconnect')
        self.assertEqual([call[:3] for call in self.calls],
                         [['herdr-core', 'machine', 'ls'], ['herdr-core', 'machine', 'rm']])
        self.run_cli('disconnect')
        self.assertEqual([call[:3] for call in self.calls], [['herdr-core', 'machine', 'ls']])

    def test_refuses_to_remove_a_foreign_machine_with_the_same_label(self):
        self.run_cli()
        path = self.root / 'machine'
        machine = json.loads(path.read_text())
        machine['target'] = 'other@example.com'
        path.write_text(json.dumps(machine))
        self.run_cli('disconnect', ok=False)
        self.assertEqual([call[:3] for call in self.calls], [['herdr-core', 'machine', 'ls']])

    def test_app_failure_does_not_duplicate_the_space_or_hide_recovery(self):
        self.scenario['app_error'] = True
        result = self.run_cli(ok=False)
        self.assertIn(f'disconnect {NAME}', result.stderr)
        self.assertEqual([call[:3] for call in self.calls].count(['herdr-app', 'do', 'space.new']), 1)

    def test_archive_checksum_mismatch_never_runs_an_install(self):
        self.scenario['missing_pi'] = True
        result = self.run_cli(ok=False)
        self.assertIn('SHA-256', result.stderr)
        self.assertEqual([call[0] for call in self.calls].count('ssh'), 1)
        self.assertNotIn(['herdr-app', 'do', 'space.new'], [call[:3] for call in self.calls])


if __name__ == '__main__':
    unittest.main(verbosity=2)
