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
  assert.ok(instructions.indexOf('references/surely.md') > instructions.indexOf('### 4.'));
  assert.ok(instructions.indexOf('references/surely.md') < instructions.indexOf('### 6.'));
  for (const term of ['explicit pilot', 'canonical definition validator', 'command-safety',
    'shortest required', 'byte for byte', 'independent review', 'canonical verification report']) {
    assert.ok(pilot.includes(term), term);
  }
});

const source = process.env.SURELY_TEST_SOURCE;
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
