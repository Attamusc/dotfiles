import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { join, isAbsolute } from 'node:path';
import test from 'node:test';
import { validateDefinition } from '../../../dot_agents/skills/verify-this/scripts/validate-verification.mjs';

const skill = new URL('../../../dot_agents/skills/verify-this/', import.meta.url);
const load = path => readFileSync(new URL(path, skill), 'utf8');

test('Surely pilot retains canonical checks, host control and judgment', () => {
  const instructions = load('SKILL.md');
  const pilot = load('references/surely.md').replace(/\s+/g, ' ');
  const preparation = instructions.split('### 2.')[1].split('### 3.')[0];
  const execution = instructions.split('### 5.')[1].split('### 6.')[0];
  assert.match(preparation, /optional local discovery or drafting, follow `references\/surely\.md`/);
  assert.match(execution, /If the user requested Surely capture, apply `references\/surely\.md` before launching anything/);
  assert.match(pilot, /Neither discovery, a draft, nor validation makes a check eligible for legacy gate\/record or capture/);
  for (const term of ['explicit pilot', 'canonical definition validator', 'command-safety',
    'shortest required', 'byte for byte', 'independent review', 'canonical verification report']) {
    assert.ok(pilot.includes(term), term);
  }
});

test('temporary manifests require scoped coverage even without a committed skill', () => {
  const instructions = load('SKILL.md');
  assert.match(instructions, /No committed definition or new skill is required/);
  assert.match(instructions, /Do not bypass the stop by redrafting/);
  assert.match(instructions, /Required coverage gaps prevent `PASS`/);
});

const source = process.env.SURELY_TEST_SOURCE;

test('Surely drafts validate but require review and explicit approval',
  { skip: !source && 'set SURELY_TEST_SOURCE to a trusted local v0.3.1 build' }, () => {
    assert.ok(isAbsolute(source));
    const result = spawnSync('./surely', ['draft', '.', 'make-check'],
      { cwd: source, encoding: 'utf8', timeout: 5000, maxBuffer: 8192 });
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(validateDefinition(result.stdout), []);
    assert.match(result.stdout, /Command: `make check`/);
    assert.match(result.stdout, /Safety: mutating/);
    assert.match(result.stdout, /explicit user approval required before execution/);
  });
test('trusted standalone demo passes both contracts and exercises the documented leaves',
  { skip: !source && 'set SURELY_TEST_SOURCE to a trusted local Surely build' }, () => {
    assert.ok(isAbsolute(source));
    const example = readFileSync(join(source, 'examples/verify-demo.md'), 'utf8');
    assert.deepEqual(validateDefinition(example), []);
    const result = spawnSync('python3', ['-B', 'tests/pilot.py', './surely'],
      { cwd: source, encoding: 'utf8', timeout: 30000, maxBuffer: 8192 });
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stdout, /Adapter matched all 10 manual fixture snapshots/);
  });
