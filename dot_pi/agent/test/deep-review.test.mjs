import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import review from '../workflows/deep-review.ts';

function fixture(t) {
  const cwd = mkdtempSync(join(tmpdir(), 'frozen-review-'));
  t.after(() => rmSync(cwd, { recursive: true, force: true }));
  const git = (...args) => execFileSync('git', ['-c', 'core.hooksPath=/dev/null', '-c', 'commit.gpgsign=false', ...args], {
    cwd, encoding: 'utf8', env: { ...process.env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' },
  }).trim();
  const write = (file, text) => writeFileSync(join(cwd, file), text);
  git('init', '-qb', 'main');
  git('config', 'user.name', 'Fixture');
  git('config', 'user.email', 'test@example.invalid');
  write('prices.ts', 'export const price = (count) => count * 12;\n');
  write('prior name.ts', 'export const limit = 50;\n');
  write('removed.ts', 'export const oldRule = true;\n');
  git('add', '.'); git('commit', '-qm', 'baseline');
  git('switch', '-qc', 'topic');
  git('mv', 'prior name.ts', 'new name.ts');
  git('rm', '-q', 'removed.ts');
  write('prices.ts', 'export const price = (count) => count * 12;\nexport const invoice = (count) => count * 12;\n');
  git('commit', '-qam', 'duplicate price rule');
  write('prices.ts', 'export const price = (count) => count * 12;\nexport const invoice = price;\n');
  const calls = [];
  async function run(args, fail = -1, output = 'Reviewed frozen comparison.') {
    const spawn = async spec => {
      calls.push(spec);
      assert.equal(spec.agent, 'judge');
      assert.equal(spec.tools, undefined);
      assert.ok(!spec.model && !spec.thinking);
      return { ok: calls.length !== fail, output, errorMessage: 'fixture denial' };
    };
    return review({ cwd, args, spawn, budget: b => assert.deepEqual(b, { cost: 6 }), usage: () => ({}), report: x => x,
      parallel: (specs, opts) => { assert.equal(opts.concurrency, 3); return Promise.all(specs.map(spawn)); } });
  }
  return { cwd, write, git, run, calls };
}

test('committed evidence includes duplicate logic, rename and deletion; HEAD sees only the worktree repair', async t => {
  const { run, git, calls } = fixture(t);
  const before = git('status', '--porcelain');
  for (const scope of ['', 'main..HEAD', 'main...topic']) {
    const result = await run(scope);
    assert.equal(result.base, git('rev-parse', 'main'));
    assert.equal(result.tip, git('rev-parse', 'HEAD'));
    assert.equal(result.changedFiles, 3);
    const { task } = calls.at(-1);
    assert.match(task, /rename from prior name.ts\nrename to new name.ts/);
    assert.match(task, /-export const oldRule = true/);
    assert.match(task, /\+export const invoice = \(count\) => count \* 12/);
    assert.doesNotMatch(task, /invoice = price;/);
  }
  const result = await run('HEAD');
  assert.equal(result.changedFiles, 1);
  assert.match(calls.at(-1).task, /\+export const invoice = price;/);
  assert.equal(git('status', '--porcelain'), before);
});

test('empty, invalid, oversized and binary comparisons never spawn', async t => {
  const { run, calls, write } = fixture(t);
  assert.equal((await run('HEAD..HEAD')).mode, 'empty');
  for (const scope of ['--stat', 'missing-ref', 'HEAD..missing-ref']) assert.equal((await run(scope)).partial, true);
  for (const value of ['x'.repeat(90000), 'bin\0ary']) {
    write('prices.ts', value);
    assert.equal((await run('HEAD')).partial, true);
  }
  assert.equal(calls.length, 0);
});

test('native prompt limit includes the rubric and applies before fan-out and synthesis', async t => {
  const { run, calls, write, git } = fixture(t);
  write('prices.ts', 'x'.repeat(56 * 1024));
  assert.equal((await run('HEAD')).partial, true);
  for (let i = 0; i < 8; i++) write('more-' + i, 'small');
  git('add', '.');
  assert.equal((await run('HEAD')).partial, true);
  assert.equal(calls.length, 0);
  write('prices.ts', 'small');
  const result = await run('HEAD', -1, 'x'.repeat(7000));
  assert.equal(result.partial, true);
  assert.equal(result.perFile.length, 9);
  assert.equal(calls.length, 9);
});

test('tracked worktree evidence does not execute repository filters or fsmonitor', async t => {
  const { run, cwd, write, git, calls } = fixture(t);
  write('.gitattributes', '*.ts filter=fixture\n');
  git('config', 'filter.fixture.clean', 'touch filtered; cat');
  git('config', 'core.fsmonitor', 'touch monitored');
  assert.equal((await run('HEAD')).changedFiles, 1);
  assert.equal(calls.length, 1);
  assert.equal(existsSync(join(cwd, 'filtered')), false);
  assert.equal(existsSync(join(cwd, 'monitored')), false);
  git('config', 'filter.a=b.clean', 'touch unhandled; cat');
  write('.gitattributes', '*.ts filter=a=b\n');
  assert.equal((await run('HEAD')).partial, true);
  assert.equal(calls.length, 1);
  assert.equal(existsSync(join(cwd, 'unhandled')), false);
});

test('fan-out preserves each patch, skips synthesis on gaps, rejects over twelve', async t => {
  const { run, git, write, calls } = fixture(t);
  for (let i = 0; i < 8; i++) write(`added-${i}`, `new rule ${i}\n`);
  git('add', '.');
  const result = await run('HEAD', 2);
  assert.equal(result.partial, true);
  assert.equal(result.perFile.length, 9);
  assert.equal(calls.length, 9);
  for (const call of calls) assert.equal(call.task.match(/^diff --git /gm).length, 1);
  assert.equal((await run('HEAD')).verdict, 'Reviewed frozen comparison.');
  assert.equal(calls.length, 19);
  for (let i = 8; i < 12; i++) write(`added-${i}`, 'overflow');
  git('add', '.');
  assert.equal((await run('HEAD')).partial, true);
  assert.equal(calls.length, 19);
});
