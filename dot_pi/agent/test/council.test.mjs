import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { grade, prepare, seats } from '../skills/council/scripts/council.mjs';

const packet = (overrides, files) => prepare(JSON.stringify({
  target: 'Review the banner', criteria: ['Must display Ready'], evidence: [{ id: 'banner', text: 'Line 1: Ready' }],
  checks: [{ name: 'banner test', status: 'passed', proof: 'exit 0' }], floor: 9.5, ...overrides,
}), files === undefined ? undefined : JSON.stringify(files));
const claim = { severity: 'material', evidenceId: 'banner', claim: 'Line 1 can render empty', consequence: 'Users cannot see readiness' };
const file = { path: 'src/banner.txt', text: 'Ready' };
const runIds = { sol: '11111111', opus: '22222222', neon: '33333333' };
function receipt(p, seat, vote = {}) {
  const runId = runIds[seat];
  const hashes = { briefSha256: p.briefSha256, ...(p.files ? { filesSha256: p.filesSha256 } : {}) };
  const text = JSON.stringify({ snapshot: p.snapshot, score: 9.5, missing: [], findings: [], ...vote });
  return { launch: { runId, ...hashes }, result: { runId, status: 'completed', exitConfirmed: true,
    reply: { provider: 'github-copilot', model: seats[seat], ...hashes, text } } };
}
const trio = p => Object.fromEntries(Object.keys(seats).map(seat => [seat, receipt(p, seat)]));

test('9.5 is inclusive and per seat; never average or round up', () => {
  const p = packet();
  assert.equal(grade(p, trio(p)).verdict, 'pass');
  const report = grade(p, { sol: receipt(p, 'sol', { score: 10 }), opus: receipt(p, 'opus', { score: 9.6 }), neon: receipt(p, 'neon', { score: 9.4 }) });
  assert.equal(report.verdict, 'below-bar');
  assert.deepEqual(report.below, ['neon: 9.4 < 9.5']);
  assert.equal(grade(p, { ...trio(p), neon: receipt(p, 'neon', { score: 9.49 }) }).verdict, 'incomplete');
});

test('floor is blind and omitting a score passes only when scores are advisory', () => {
  const p = packet({}, [file]);
  const advisory = packet({ floor: null }, [file]);
  assert.equal(p.snapshot, advisory.snapshot);
  assert.equal(p.prompt, advisory.prompt);
  assert.doesNotMatch(p.prompt, /9\.5/);
  const votes = { ...trio(p), sol: receipt(p, 'sol', { score: null }), neon: receipt(p, 'neon', { score: 8 }) };
  assert.equal(grade(p, votes).verdict, 'incomplete');
  assert.equal(grade(advisory, votes).verdict, 'pass');
});

test('failed checks or material claims block high scores; nits alone do not', () => {
  const p = packet();
  const open = grade(p, { ...trio(p), sol: receipt(p, 'sol', { score: 10, findings: [claim] }) });
  assert.equal(open.verdict, 'needs-work');
  assert.match(open.open[0], /sol: banner/);
  assert.equal(grade(p, { ...trio(p), sol: receipt(p, 'sol', { findings: [{ ...claim, severity: 'nit' }] }) }).verdict, 'pass');
  const failed = packet({ checks: [{ name: 'actual test', status: 'failed', proof: 'exit 1' }] });
  const report = grade(failed, trio(failed));
  assert.deepEqual(report.open, ['Failed check: actual test']);
  assert.equal(report.verdict, 'needs-work');
});

test('incomplete preserves other ballots and known open items, with no fallback', () => {
  const p = packet({ checks: [{ name: 'required test', status: 'missing', proof: 'Unavailable' }] });
  const neon = receipt(p, 'neon');
  neon.result.status = 'timed-out';
  neon.result.exitConfirmed = false;
  const report = grade(p, { sol: receipt(p, 'sol', { score: 9.8, findings: [claim] }), opus: receipt(p, 'opus', { missing: ['Caller context not provided'] }), neon });
  assert.equal(report.verdict, 'incomplete');
  assert.equal(report.open.length, 1);
  assert.equal(report.seats[0].score, 9.8);
  assert.deepEqual(report.missing, ['Missing check: required test', 'opus: Caller context not provided', 'neon: Seat timed out; exit unconfirmed.']);
});

test('an explicit non-blocking seat cannot score or silently replace a required seat', () => {
  const p = packet();
  const { neon: unused, ...votes } = trio(p);
  assert.equal(grade(p, votes).verdict, 'incomplete');
  const omitted = grade(p, votes, 'neon');
  assert.equal(omitted.verdict, 'pass');
  assert.deepEqual(omitted.seats.map(v => v.seat), ['sol', 'opus']);
  assert.match(omitted.nonBlocking.error, /No correlated/);
  const neon = receipt(p, 'neon', { score: 1, findings: [claim], missing: ['Optional context'] });
  const reported = grade(p, { ...votes, neon }, 'neon');
  assert.equal(reported.verdict, 'pass');
  assert.deepEqual(reported.nonBlocking.findings, [claim]);
  assert.deepEqual([reported.missing, reported.open, reported.below], [[], [], []]);
  assert.equal(Object.hasOwn(reported.nonBlocking, 'score'), false);
  neon.launch.runId = neon.result.runId = runIds.sol;
  const replay = grade(p, { ...votes, neon }, 'neon');
  assert.equal(replay.verdict, 'pass');
  assert.match(replay.nonBlocking.error, /reused/);
  assert.equal(grade(p, { opus: votes.opus, neon }, 'neon').verdict, 'incomplete');
  assert.throws(() => grade(p, votes, 'toString'), /Non-blocking seat/);
  assert.throws(() => grade(p, votes, ['opus', 'neon']), /Non-blocking seat/);
});

test('CLI accepts native receipts and one explicit optional-seat flag', t => {
  const dir = mkdtempSync(join(tmpdir(), 'council-test-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const p = packet({}, [file]);
  const packetPath = join(dir, 'packet.json'), filesPath = join(dir, 'files.json'), receiptsPath = join(dir, 'receipts.json');
  writeFileSync(packetPath, JSON.stringify(p.packet));
  writeFileSync(filesPath, JSON.stringify([file]));
  writeFileSync(receiptsPath, JSON.stringify({ sol: receipt(p, 'sol'), opus: receipt(p, 'opus') }));
  const cli = fileURLToPath(new URL('../skills/council/scripts/council.mjs', import.meta.url));
  const run = (...flags) => spawnSync(process.execPath, [cli, 'grade', packetPath, receiptsPath, '--files', filesPath, ...flags], { encoding: 'utf8', timeout: 5_000 });
  assert.equal(JSON.parse(run().stdout).verdict, 'incomplete');
  const optIn = run('--non-blocking', 'neon');
  assert.equal(optIn.status, 0);
  assert.equal(JSON.parse(optIn.stdout).verdict, 'pass');
  assert.equal(run('--non-blocking', 'unknown').status, 1);
  assert.equal(run('--non-blocking', 'neon', '--non-blocking', 'opus').status, 1);
});

test('fail closed on mismatch, stale packet, replay, pending exit, or malformed ballot', () => {
  const p = packet({}, [file]);
  const other = packet({}, [{ ...file, text: 'Ready.' }]);
  const only = mutation => { const r = receipt(p, 'neon'); mutation(r); return r; };
  const invalid = [
    receipt(other, 'neon', { snapshot: p.snapshot }), receipt(p, 'neon', { snapshot: other.snapshot }),
    receipt(p, 'sol'), only(r => { r.result.reply.provider = 'google'; }),
    only(r => { r.launch.runId = r.result.runId = '11111111'; }), only(r => { r.result.runId = 'ff'; }),
    only(r => { r.launch.filesSha256 = undefined; }), only(r => { r.result.reply.filesSha256 = other.filesSha256; }),
    only(r => { r.launch.briefSha256 = other.briefSha256; }), only(r => { r.result.reply.briefSha256 = other.briefSha256; }),
    only(r => { r.result.exitConfirmed = false; }), only(r => { r.result.status = 'failed'; }),
    only(r => { r.result.reply.text = 'Looks good.'; }), only(r => { r.result.reply.text = 'é'.repeat(4097); }),
    receipt(p, 'neon', { findings: [{ ...claim, evidenceId: 'not-in-packet' }] }),
    { launch: receipt(p, 'neon').launch },
  ];
  for (const neon of invalid) assert.equal(grade(p, { ...trio(p), neon }).verdict, 'incomplete', JSON.stringify(neon).slice(0, 120));
});

test('a new revision needs fresh ballots, and frozen file paths are valid citations', () => {
  const r1 = packet({}, [{ ...file, text: 'Broken' }]);
  const votes = { ...trio(r1), sol: receipt(r1, 'sol', { findings: [{ ...claim, evidenceId: file.path }] }) };
  assert.equal(grade(r1, votes).verdict, 'needs-work');
  const r2 = packet({}, [file]);
  assert.notEqual(r1.snapshot, r2.snapshot);
  assert.equal(grade(r2, votes).verdict, 'incomplete');
  assert.equal(grade(r2, trio(r2)).verdict, 'pass');
  assert.match(r2.prompt, /Use review_read/);
  assert.doesNotMatch(packet().prompt, /Use review_read/);
  const lower = { path: 'src/a.ts', text: 'a' }, upper = { path: 'src/A.ts', text: 'A' };
  assert.deepEqual(packet({}, [lower, upper]).files, [upper, lower]);
  assert.equal(packet({}, [lower, upper]).filesSha256, packet({}, [upper, lower]).filesSha256);
});

test('packet rejects ambiguous floors, duplicate evidence and invalid frozen files', () => {
  for (const floor of ['9.5', 9.55, 11, -1]) assert.throws(() => packet({ floor }));
  assert.throws(() => packet({ criteria: [] }));
  assert.throws(() => packet({ evidence: [{ id: 'same', text: 'A' }, { id: 'same', text: 'B' }] }), /unique/);
  assert.throws(() => prepare('x'.repeat(32769)), /32 KiB/);
  assert.throws(() => packet({ checks: [{ name: 'test', status: 'pass', proof: 'ok' }] }));
  for (const files of [[], [file, file], [{ ...file, path: '../banner' }], [{ path: 'banner', text: 'conflict' }], [{ ...file, text: 'x'.repeat(12289) }]]) {
    assert.throws(() => packet({}, files));
  }
  const evidence = ['diff-a', 'diff-b'].map(id => ({ id, text: 'z'.repeat(16000) }));
  const files = Array.from({ length: 24 }, (_, i) => ({ path: `${'x'.repeat(234)}${i}.ts`, text: '' }));
  assert.throws(() => packet({ evidence }, files), /native 36 KiB limit/);
});
