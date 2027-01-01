import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import investigate from '../workflows/investigate.ts';
import classify from '../workflows/jungle-book.ts';
import resume from '../workflows/resume-status.ts';

function fixture(t) {
  const cwd = mkdtempSync(join(tmpdir(), 'workflow-evidence-'));
  t.after(() => rmSync(cwd, { recursive: true, force: true }));
  writeFileSync(join(cwd, 'rule.ts'), 'export const limit = 3;\n');
  return { cwd, args: '', usage: () => ({}), budget() {}, checkpoint() {}, log() {}, report: x => x };
}

for (const [response, complete] of [
  ['REFUTED rule.ts:1 sets the limit to 3, not 5.', true],
  ['Looks good.', false],
  ['SUPPORTED other/rule.ts:1', false],
  ['SUPPORTED rule.ts:999', false],
  ['SUPPORTED rule.ts:1\nREFUTED ghost.ts:10', false],
  ['UNVERIFIABLE no runtime evidence.', false],
]) {
  test(`independent investigation checks: ${response}`, async t => {
    const wf = fixture(t);
    const artifact = { id: 'fixture', bytes: 5000, truncated: false };
    const calls = [];
    wf.parallel = async specs => specs.map(spec => {
      assert.equal(spec.agent, 'scout');
      assert.deepEqual(spec.tools, ['read']);
      return { ok: true, output: 'rule.ts:1 limit=3' };
    });
    wf.spawn = async spec => {
      calls.push(spec);
      if (spec.agent === 'worker') return { ok: true, output: 'The limit is 5.', artifact };
      assert.equal(spec.agent, 'judge');
      assert.deepEqual(spec.inputs, [artifact]);
      assert.doesNotMatch(spec.task, /The limit is 5/);
      for (const key of ['tools', 'model', 'thinking', 'taskOutcome']) assert.ok(!(key in spec));
      return { ok: true, output: response };
    };
    const report = await investigate(wf);
    assert.equal(calls.length, 2);
    assert.equal(report.deliverable, 'The limit is 5.');
    assert.equal(report.verification, response);
    assert.equal(!report.partial, complete);
  });
}

test('a deleted tracked path cannot replace Git exclusions with a filesystem scan', async t => {
  const wf = fixture(t);
  const git = (...args) => execFileSync('git', args, { cwd: wf.cwd });
  git('init', '-q');
  writeFileSync(join(wf.cwd, '.gitignore'), '.env\n');
  writeFileSync(join(wf.cwd, '.env'), 'synthetic ignored sentinel');
  git('add', 'rule.ts');
  rmSync(join(wf.cwd, 'rule.ts'));
  wf.parallel = async specs => assert.fail('unexpected manifest: ' + specs[0].task.split('MANIFEST ---').at(-1));
  const result = await investigate(wf);
  assert.match(result.error, /missing|unavailable/i);
  symlinkSync('.env', join(wf.cwd, 'rule.ts'));
  assert.match((await investigate(wf)).error, /symlink/i);
});

for (const [name, workflow] of [['investigate', investigate], ['jungle-book', classify]]) {
  test(`${name} honors Git exclusions through a symlinked cwd and refuses a broken Git listing`, async t => {
    const wf = fixture(t);
    const repo = join(wf.cwd, 'repo');
    const subdir = join(repo, 'subdir');
    mkdirSync(subdir, { recursive: true });
    execFileSync('git', ['init', '-q', repo]);
    writeFileSync(join(repo, '.gitignore'), '.env\n');
    writeFileSync(join(subdir, '.env'), 'ignored synthetic sentinel');
    writeFileSync(join(subdir, 'rule.ts'), 'export const limit = 3;');
    const alias = join(wf.cwd, 'alias');
    symlinkSync(subdir, alias);
    let seen = 0;
    const inspect = async spec => {
      seen++;
      assert.match(spec.task, /rule\.ts/);
      assert.doesNotMatch(spec.task, /\.env/);
      return { ok: false, errorMessage: 'fixture stop' };
    };
    wf.spawn = inspect;
    wf.parallel = specs => Promise.all(specs.map(inspect));
    await workflow({ ...wf, cwd: alias });
    assert.ok(seen > 0);
    seen = 0;
    writeFileSync(join(repo, '.git', 'index'), 'corrupt fixture index');
    const result = await workflow({ ...wf, cwd: subdir });
    assert.equal(seen, 0);
    assert.match(result.error, /Git manifest unavailable/);
  });
}

test('oversized classification preserves scout evidence without dispatching the judge', async t => {
  const wf = fixture(t);
  wf.spawn = async spec => {
    assert.equal(spec.agent, 'scout');
    return { ok: true, output: 'SLICE 1: pricing' };
  };
  wf.parallel = async () => [{ ok: true, output: 'é'.repeat(28000) }];
  const result = await classify(wf);
  assert.equal(result.partial, true);
  assert.match(result.reason, /56 KiB/);
  assert.ok(result.observations.endsWith('é'.repeat(28000)));
});

test('status consumes only an explicit handoff and a VCS snapshot; no tracker discovery', async t => {
  const wf = fixture(t);
  const prior = process.env.PI_TODO_PATH;
  process.env.PI_TODO_PATH = join(wf.cwd, 'never-open-this');
  t.after(() => { if (prior === undefined) delete process.env.PI_TODO_PATH; else process.env.PI_TODO_PATH = prior; });
  writeFileSync(join(wf.cwd, 'plan.md'), 'Recorded test: 12 passed.');
  symlinkSync('plan.md', join(wf.cwd, 'link.md'));
  let calls = 0;
  wf.spawn = async spec => {
    calls++;
    assert.equal(spec.agent, 'scout');
    assert.deepEqual(spec.tools, []);
    assert.doesNotMatch(spec.task, /never-open-this/);
    assert.match(spec.task, /Recorded test: 12 passed/);
    return { ok: true, output: 'Recorded result only.' };
  };
  for (const args of ['link.md', '../outside.md', 'rule.ts']) assert.equal((await resume({ ...wf, args })).partial, true);
  const result = await resume({ ...wf, args: 'plan.md' });
  assert.equal(result.todoRecordsConsidered, 0);
  assert.equal(result.safeFrontier, 'Recorded result only.');
  assert.equal(calls, 1);
});
