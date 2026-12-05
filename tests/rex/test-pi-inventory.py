#!/usr/bin/env python3
import hashlib
from datetime import datetime, timezone
import importlib.machinery
import importlib.util
import json
from pathlib import Path
import socket
import tempfile
import unittest
from unittest.mock import patch
from urllib.parse import quote

SOURCE = Path(__file__).resolve().parents[2] / "dot_local/bin/executable_rex-pi-inventory"
loader = importlib.machinery.SourceFileLoader("inventory", str(SOURCE))
spec = importlib.util.spec_from_loader(loader.name, loader)
inventory = importlib.util.module_from_spec(spec)
loader.exec_module(inventory)

UUID = "00000000-0000-0000-0000-000000000001"
SESSION, WINDOW, BLOCK = [f"{kind}:{UUID}" for kind in ("session", "window", "block")]
PI = "/trusted/pi"
REF = "/secret/profile/private.jsonl"
START = datetime(2025, 1, 1, tzinfo=timezone.utc)


class InventoryTest(unittest.TestCase):
    def run_fixture(self, mode="good"):
        with tempfile.TemporaryDirectory() as directory, socket.socket(socket.AF_UNIX) as listener:
            root = Path(directory)
            address = str(root / "rex space.sock")
            listener.bind(address)
            Path(address).chmod(0o600)
            endpoint = "unix://" + quote(address, safe="/")
            rex = root / "rex"
            log = root / "calls.jsonl"
            rex.write_text(f"""#!{inventory.sys.executable}
import json, os, sys
mode = {mode!r}
log = {str(log)!r}
args = sys.argv[1:]
with open(log, 'a+') as f:
    f.seek(0)
    prior = [json.loads(line) for line in f]
    f.write(json.dumps(args) + '\\n')
assert args[:5] == ['--autostart=false', '--server', {endpoint!r}, '--timeout', '2s']
assert 'REX_SERVER' not in os.environ
args = args[5:]
if args == ['whoami', '--json']:
    result = dict(endpoint={endpoint!r}, pid=123, instance_id={UUID!r}, host_id={UUID!r},
                  started_at='2024-01-01T00:00:00Z', principal=dict(kind='peer', transport='unix', uid=os.getuid()))
    if mode == 'instance' and prior:
        result['pid'] += 1
    if mode == 'remote':
        result['principal']['transport'] = 'tcp'
elif args == ['ls', '--json']:
    result = dict(sessions=[dict(session_id={SESSION!r})])
elif args == ['block', 'ls', '-s', {SESSION!r}, '--json']:
    block = dict(block_id={BLOCK!r}, window_id={WINDOW!r}, host_id={UUID!r},
                 creator_name='com.superlogical.terminal', placement='placed', label='secret-token')
    if mode == 'moved' and any('call' in cmd for cmd in prior):
        block['placement'] = 'detached'
    if mode == 'foreign-pane':
        block['host_id'] = 'not-local'
    result = dict(blocks=[block, block] if mode == 'duplicate' else [block])
else:
    assert args[:6] == ['block', 'call', '-s', {SESSION!r}, '-b', {BLOCK!r}]
    local_method = args[6]
    if local_method == 'process':
        pi = dict(pid=333, user_id=os.getuid(), path={PI!r}, name='pi')
        result = dict(foreground=dict(pi, cwd='/secret/profile'), child=dict(pi), last_exit=None)
        if mode == 'wrapper':
            result['child']['pid'] = 999
        if mode == 'wrong-binary':
            result['foreground']['path'] = '/untrusted/pi'
    elif local_method == 'program_status':
        record = dict(app='pi', state='idle', owner=dict(pid=333, name='pi'),
                      updated_at='2025-01-01T00:00:01Z', msg='secret-prompt')
        if mode in ('blocked', 'working', 'unknown'):
            record['state'] = mode
        if mode == 'owner':
            record['owner']['pid'] += 1
        if mode == 'stale':
            record['updated_at'] = '2024-01-01T00:00:01Z'
        result = dict(records=[record, record] if mode == 'ambiguous' else [record])
    else:
        assert local_method == 'program_resume_records'
        ref = 'partial-uuid' if mode == 'bad-ref' else {REF!r}
        command = ['pi', '--session', ref]
        if mode == 'extra-args': command += ['--agent-dir', '/secret/profile']
        record = dict(program='pi', chosen=True, trusted=mode != 'untrusted-resume', cwd='/secret/profile',
                      owner=dict(pid=333, name='pi'), reported_at='2025-01-01T00:00:01Z', command=command)
        if mode == 'resume-owner': record['owner']['pid'] += 1
        if mode == 'resume-cwd': record['cwd'] = '/wrong'
        if mode == 'stale-resume': record['reported_at'] = '2024-01-01T00:00:01Z'
        result = dict(records=[] if mode == 'missing-resume' else [record, record] if mode == 'ambiguous-resume' else [record])
print(json.dumps(result))
""")
            rex.chmod(0o700)
            with patch.object(inventory, "process_started", return_value=START):
                if mode in ("instance", "remote"):
                    with self.assertRaises(ValueError):
                        inventory.inventory(str(rex), address, PI, None)
                    rows = []
                else:
                    rows = inventory.inventory(str(rex), address, PI, BLOCK if mode == "caller" else None)
            return rows, [json.loads(line)[5:] for line in log.read_text().splitlines()]

    def test_exact_read_only_commands_and_redaction(self):
        rows, calls = self.run_fixture()
        who = ["whoami", "--json"]
        sessions = ["ls", "--json"]
        blocks = ["block", "ls", "-s", SESSION, "--json"]
        sample = [["block", "call", "-s", SESSION, "-b", BLOCK, method]
                  for method in ("process", "program_status", "program_resume_records")]
        self.assertEqual(calls, [who, sessions, blocks, *sample, *sample, blocks, who])
        self.assertEqual(rows, [{"server_instance": UUID, "session_id": SESSION, "window_id": WINDOW, "block_id": BLOCK,
                                "foreground_pid": 333, "osc_owner_pid": 333, "osc_state": "idle",
                                "session_ref": hashlib.sha256(REF.encode()).hexdigest(),
                                "observation_only": True, "safe_to_operate": False,
                                "draft_state": "unverified"}])

    def test_exclusions(self):
        for mode in ("remote", "caller", "foreign-pane", "duplicate", "wrapper", "wrong-binary",
                     "blocked", "working", "unknown", "owner", "stale", "ambiguous", "bad-ref",
                     "extra-args", "missing-resume", "untrusted-resume", "resume-owner", "resume-cwd",
                     "stale-resume", "ambiguous-resume", "moved", "instance"):
            with self.subTest(mode=mode):
                rows, calls = self.run_fixture(mode)
                self.assertEqual(rows, [])
                if mode in ("caller", "remote", "foreign-pane", "duplicate"):
                    self.assertFalse(any(call[:2] == ["block", "call"] for call in calls))
                if mode == "remote":
                    self.assertEqual(calls, [["whoami", "--json"]])


if __name__ == "__main__":
    unittest.main()
